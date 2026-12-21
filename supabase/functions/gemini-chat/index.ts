const GEMINI_MODELS_ENDPOINT =
  "https://generativelanguage.googleapis.com/v1beta/models";
const DEFAULT_GEMINI_MODEL = "gemini-3.8-flash";
const MAX_MESSAGE_LENGTH = 4_000;
const MAX_REQUEST_BYTES = 32 * 1024;
const MAX_OUTPUT_TOKENS = 2_048;
const AUTH_TIMEOUT_MS = 10_000;
const GEMINI_TIMEOUT_MS = 90_000;
const MAX_GEMINI_ATTEMPTS = 3;
const RETRY_BASE_DELAY_MS = 500;
const RETRY_MAX_DELAY_MS = 10_000;

type JsonBodyResult =
  | { kind: "ok"; value: unknown }
  | { kind: "invalid" }
  | { kind: "too-large" };

type MessageResult =
  | { kind: "ok"; message: string }
  | { kind: "invalid" }
  | { kind: "empty" }
  | { kind: "too-long" };

type UserVerificationResult =
  | "valid"
  | "invalid"
  | "rate-limited"
  | "unavailable";

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isLocalDevelopmentOrigin(origin: string): boolean {
  try {
    const url = new URL(origin);
    const localHosts = new Set(["localhost", "127.0.0.1", "::1", "[::1]"]);
    return (
      (url.protocol === "http:" || url.protocol === "https:") &&
      localHosts.has(url.hostname.toLowerCase()) &&
      url.pathname === "/" &&
      url.username === "" &&
      url.password === "" &&
      url.search === "" &&
      url.hash === ""
    );
  } catch {
    return false;
  }
}

function corsHeaders(origin: string | null): Headers {
  const headers = new Headers({
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers":
      "authorization, apikey, x-client-info, content-type",
    "Access-Control-Max-Age": "600",
    "Vary": "Origin",
  });

  if (origin && isLocalDevelopmentOrigin(origin)) {
    headers.set("Access-Control-Allow-Origin", origin);
  }

  return headers;
}

function jsonResponse(
  body: Record<string, unknown>,
  status: number,
  headers: Headers,
): Response {
  headers.set("Content-Type", "application/json; charset=utf-8");
  return new Response(JSON.stringify(body), { status, headers });
}

function errorResponse(
  code: string,
  message: string,
  status: number,
  headers: Headers,
): Response {
  return jsonResponse({ error: { code, message } }, status, headers);
}

async function readJsonBody(request: Request): Promise<JsonBodyResult> {
  const contentLength = request.headers.get("content-length");
  if (contentLength !== null) {
    if (!/^\d+$/.test(contentLength)) {
      return { kind: "invalid" };
    }

    if (Number(contentLength) > MAX_REQUEST_BYTES) {
      return { kind: "too-large" };
    }
  }

  const reader = request.body?.getReader();
  if (!reader) {
    return { kind: "invalid" };
  }

  const chunks: Uint8Array[] = [];
  let totalBytes = 0;

  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) {
        break;
      }

      totalBytes += value.byteLength;
      if (totalBytes > MAX_REQUEST_BYTES) {
        return { kind: "too-large" };
      }

      chunks.push(value);
    }
  } catch {
    return { kind: "invalid" };
  } finally {
    reader.releaseLock();
  }

  const bytes = new Uint8Array(totalBytes);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }

  try {
    const text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    return { kind: "ok", value: JSON.parse(text) };
  } catch {
    return { kind: "invalid" };
  }
}

function validateMessage(value: unknown): MessageResult {
  if (!isRecord(value) || typeof value.message !== "string") {
    return { kind: "invalid" };
  }

  const message = value.message.trim();
  if (!message) {
    return { kind: "empty" };
  }

  if (message.length > MAX_MESSAGE_LENGTH) {
    return { kind: "too-long" };
  }

  return { kind: "ok", message };
}

async function verifySupabaseUser(
  accessToken: string,
  supabaseUrl: string,
  supabaseApiKey: string,
): Promise<UserVerificationResult> {
  let userUrl: URL;
  try {
    userUrl = new URL("/auth/v1/user", supabaseUrl);
  } catch {
    return "unavailable";
  }

  if (userUrl.protocol !== "https:" && userUrl.protocol !== "http:") {
    return "unavailable";
  }

  let response: Response;
  try {
    response = await fetch(userUrl, {
      headers: {
        apikey: supabaseApiKey,
        Authorization: `Bearer ${accessToken}`,
      },
      signal: AbortSignal.timeout(AUTH_TIMEOUT_MS),
    });
  } catch {
    return "unavailable";
  }

  if (response.status === 429) {
    return "rate-limited";
  }

  if (response.status >= 500) {
    return "unavailable";
  }

  if (!response.ok) {
    return "invalid";
  }

  try {
    const user: unknown = await response.json();
    return isRecord(user) && typeof user.id === "string" && user.id.length > 0
      ? "valid"
      : "invalid";
  } catch {
    return "invalid";
  }
}

function extractGeneratedText(value: unknown): string | null {
  if (!isRecord(value) || !Array.isArray(value.candidates)) {
    return null;
  }

  const candidate = value.candidates[0];
  if (!isRecord(candidate) || !isRecord(candidate.content) ||
    !Array.isArray(candidate.content.parts)) {
    return null;
  }

  const textParts: string[] = [];
  for (const part of candidate.content.parts) {
    if (isRecord(part) && typeof part.text === "string") {
      textParts.push(part.text);
    }
  }

  const text = textParts.join("").trim();
  return text || null;
}

function safeFetchErrorClass(error: unknown): string {
  if (error instanceof DOMException) {
    if (error.name === "TimeoutError") return "TimeoutError";
    if (error.name === "AbortError") return "AbortError";
    return "DOMException";
  }
  if (error instanceof TypeError) return "TypeError";
  return "UnknownError";
}

function logGeminiDiagnostic(
  stage: "gemini_fetch_rejected" | "gemini_http_error",
  httpStatus: number | null,
  startedAt: number,
  errorClass: string,
  upstreamError?: { message: string | null; status: string | null },
): void {
  console.warn(JSON.stringify({
    stage,
    httpStatus,
    elapsedMs: Math.round(performance.now() - startedAt),
    errorClass,
    ...(upstreamError === undefined ? {} : {
      upstreamErrorMessage: upstreamError.message,
      upstreamErrorStatus: upstreamError.status,
    }),
  }));
}

async function readGeminiErrorDetails(
  response: Response,
  apiKey: string,
): Promise<{ message: string | null; status: string | null }> {
  try {
    const body: unknown = JSON.parse(await response.text());
    if (!isRecord(body) || !isRecord(body.error)) {
      return { message: null, status: null };
    }

    const message = body.error.message;
    const status = body.error.status;
    return {
      message: typeof message === "string"
        ? message.replaceAll(apiKey, "[REDACTED]").slice(0, 500)
        : null,
      status: typeof status === "string"
        ? status.replaceAll(apiKey, "[REDACTED]").slice(0, 100)
        : null,
    };
  } catch {
    return { message: null, status: null };
  }
}

function parseRetryAfterMs(value: string | null): number | null {
  if (value === null) return null;
  const trimmed = value.trim();
  if (/^\d+$/.test(trimmed)) {
    const seconds = Number(trimmed);
    return Number.isFinite(seconds) ? seconds * 1_000 : Number.POSITIVE_INFINITY;
  }
  const retryAt = Date.parse(trimmed);
  return Number.isNaN(retryAt) ? null : Math.max(0, retryAt - Date.now());
}

function exponentialBackoffDelayMs(retryNumber: number): number {
  const ceiling = Math.min(
    RETRY_MAX_DELAY_MS,
    RETRY_BASE_DELAY_MS * 2 ** (retryNumber - 1),
  );
  return Math.floor(Math.random() * (ceiling + 1));
}

function delay(milliseconds: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}

Deno.serve(async (request: Request): Promise<Response> => {
  const origin = request.headers.get("origin");
  const headers = corsHeaders(origin);

  if (origin !== null && !isLocalDevelopmentOrigin(origin)) {
    return errorResponse(
      "CORS_ORIGIN_DENIED",
      "This origin is not allowed.",
      403,
      headers,
    );
  }

  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers });
  }

  if (request.method !== "POST") {
    headers.set("Allow", "POST, OPTIONS");
    return errorResponse(
      "METHOD_NOT_ALLOWED",
      "Use POST for this endpoint.",
      405,
      headers,
    );
  }

  const authorization = request.headers.get("authorization");
  const bearerMatch = authorization?.match(/^Bearer\s+(\S+)$/i);
  if (!bearerMatch) {
    return errorResponse(
      "UNAUTHENTICATED",
      "A valid signed-in Supabase session is required.",
      401,
      headers,
    );
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")?.trim();
  const supabaseApiKey = Deno.env.get("SUPABASE_ANON_KEY")?.trim();
  if (!supabaseUrl || !supabaseApiKey) {
    return errorResponse(
      "SERVER_CONFIGURATION_ERROR",
      "The authentication service is not configured.",
      500,
      headers,
    );
  }

  const userVerification = await verifySupabaseUser(
    bearerMatch[1],
    supabaseUrl,
    supabaseApiKey,
  );
  if (userVerification === "invalid") {
    return errorResponse(
      "UNAUTHENTICATED",
      "The Supabase session is invalid or expired.",
      401,
      headers,
    );
  }
  if (userVerification === "rate-limited") {
    return errorResponse(
      "RATE_LIMITED",
      "Authentication requests are temporarily rate-limited.",
      429,
      headers,
    );
  }
  if (userVerification === "unavailable") {
    return errorResponse(
      "AUTH_SERVICE_UNAVAILABLE",
      "Authentication could not be verified right now.",
      503,
      headers,
    );
  }

  const contentType = request.headers.get("content-type")
    ?.split(";")[0]
    .trim()
    .toLowerCase();
  if (contentType !== "application/json") {
    return errorResponse(
      "UNSUPPORTED_MEDIA_TYPE",
      "Content-Type must be application/json.",
      415,
      headers,
    );
  }

  const body = await readJsonBody(request);
  if (body.kind === "too-large") {
    return errorResponse(
      "REQUEST_TOO_LARGE",
      `The request must be no larger than ${MAX_REQUEST_BYTES} bytes.`,
      413,
      headers,
    );
  }
  if (body.kind === "invalid") {
    return errorResponse(
      "INVALID_REQUEST",
      "The request body must be valid JSON.",
      400,
      headers,
    );
  }

  const messageResult = validateMessage(body.value);
  if (messageResult.kind === "invalid") {
    return errorResponse(
      "INVALID_MESSAGE",
      "A string message is required.",
      400,
      headers,
    );
  }
  if (messageResult.kind === "empty") {
    return errorResponse(
      "EMPTY_MESSAGE",
      "Message cannot be empty.",
      400,
      headers,
    );
  }
  if (messageResult.kind === "too-long") {
    return errorResponse(
      "MESSAGE_TOO_LONG",
      `Message must not exceed ${MAX_MESSAGE_LENGTH} characters.`,
      413,
      headers,
    );
  }

  const geminiApiKey = Deno.env.get("GEMINI_API_KEY")?.trim();
  const model = Deno.env.get("GEMINI_MODEL")?.trim() || DEFAULT_GEMINI_MODEL;
  if (!geminiApiKey || !/^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$/.test(model)) {
    return errorResponse(
      "SERVER_CONFIGURATION_ERROR",
      "The AI service is not configured.",
      500,
      headers,
    );
  }

  let geminiResponse: Response;
  let attempt = 0;
  do {
    attempt++;
    const attemptStartedAt = performance.now();
    try {
      geminiResponse = await fetch(
        `${GEMINI_MODELS_ENDPOINT}/${encodeURIComponent(model)}:generateContent`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": geminiApiKey,
          },
          body: JSON.stringify({
            model: `models/${model}`,
            contents: [{
              role: "user",
              parts: [{ text: messageResult.message }],
            }],
            generationConfig: { maxOutputTokens: MAX_OUTPUT_TOKENS },
          }),
          signal: AbortSignal.timeout(GEMINI_TIMEOUT_MS),
        },
      );
    } catch (error) {
      const timedOut = error instanceof DOMException &&
        error.name === "TimeoutError";
      logGeminiDiagnostic(
        "gemini_fetch_rejected",
        null,
        attemptStartedAt,
        safeFetchErrorClass(error),
      );
      return errorResponse(
        timedOut ? "UPSTREAM_TIMEOUT" : "UPSTREAM_UNAVAILABLE",
        timedOut
          ? "The AI service took too long to respond."
          : "The AI service is temporarily unavailable.",
        timedOut ? 504 : 503,
        headers,
      );
    }

    if (!geminiResponse.ok) {
      const upstreamError = await readGeminiErrorDetails(
        geminiResponse,
        geminiApiKey,
      );
      logGeminiDiagnostic(
        "gemini_http_error",
        geminiResponse.status,
        attemptStartedAt,
        "HttpResponse",
        upstreamError,
      );
    }

    if (geminiResponse.status !== 503 || attempt >= MAX_GEMINI_ATTEMPTS) {
      break;
    }

    const retryAfterMs = parseRetryAfterMs(
      geminiResponse.headers.get("retry-after"),
    );
    const retryDelayMs = retryAfterMs ?? exponentialBackoffDelayMs(attempt);
    if (retryDelayMs > RETRY_MAX_DELAY_MS) {
      break;
    }
    await delay(retryDelayMs);
  } while (attempt < MAX_GEMINI_ATTEMPTS);

  if (geminiResponse.status === 429) {
    const responseHeaders = new Headers(headers);
    const retryAfter = geminiResponse.headers.get("retry-after");
    if (retryAfter && /^\d{1,5}$/.test(retryAfter)) {
      responseHeaders.set("Retry-After", retryAfter);
    }

    return errorResponse(
      "RATE_LIMITED",
      "The AI service is temporarily rate-limited. Try again later.",
      429,
      responseHeaders,
    );
  }

  if (geminiResponse.status === 401 || geminiResponse.status === 403) {
    return errorResponse(
      "UPSTREAM_AUTH_FAILED",
      "The AI service could not authorize this request.",
      502,
      headers,
    );
  }

  if (geminiResponse.status === 404) {
    return errorResponse(
      "MODEL_UNAVAILABLE",
      "The configured Gemini model is unavailable.",
      502,
      headers,
    );
  }

  if (!geminiResponse.ok) {
    return errorResponse(
      geminiResponse.status >= 500
        ? "UPSTREAM_UNAVAILABLE"
        : "UPSTREAM_ERROR",
      "The AI service could not complete this request.",
      geminiResponse.status >= 500 ? 503 : 502,
      headers,
    );
  }

  let generateContentResponse: unknown;
  try {
    generateContentResponse = await geminiResponse.json();
  } catch {
    return errorResponse(
      "INVALID_UPSTREAM_RESPONSE",
      "The AI service returned an invalid response.",
      502,
      headers,
    );
  }

  const reply = extractGeneratedText(generateContentResponse);
  if (!reply) {
    return errorResponse(
      "EMPTY_UPSTREAM_RESPONSE",
      "The AI service did not return a text response.",
      502,
      headers,
    );
  }

  return jsonResponse({ reply }, 200, headers);
});
