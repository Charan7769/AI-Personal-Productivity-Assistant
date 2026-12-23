# AI Personal Productivity Assistant

An Android-first Flutter application focused on authenticated Gemini chat and persistent conversation management. Supabase provides authentication, PostgreSQL storage, and the Edge Function that securely calls Gemini. Several broader productivity features are planned and are not implemented yet.

## Features

### Implemented

- Email/password sign-in and account registration.
- Password recovery using Supabase's PKCE flow.
- Profile display and sign-out.
- Onboarding completion saved locally.
- Light, dark, and system theme selection saved locally.
- Gemini-powered chat through the `gemini-chat` Supabase Edge Function.
- Persistent chat sessions and messages stored in Supabase.
- Conversation creation, history loading, rename, delete, and paginated session loading.
- Retry for failed AI responses.
- Cross-account chat isolation through authenticated-user checks and database Row Level Security (RLS).

### Planned / Coming Soon

These are roadmap items, not currently implemented integrations or capabilities:

- Voice assistant.
- Gmail and email intelligence.
- Google Calendar integration.
- Document question answering and retrieval-augmented generation (RAG).
- Meeting summarization.
- Smart tasks.
- Workflow automation.
- Multi-agent AI.

The dashboard routes for voice, email summary, calendar, documents, and tasks currently show placeholder screens.

## Technology Stack

| Area | Technology |
|---|---|
| Mobile framework | Flutter |
| Language | Dart (`^3.12.2` SDK constraint) |
| UI | Material 3 |
| State management | Riverpod (`flutter_riverpod`) |
| Navigation | GoRouter (`go_router`) |
| Authentication and client | Supabase Flutter (`supabase_flutter`) |
| Database | Supabase PostgreSQL with RLS |
| Serverless backend | Supabase Edge Functions (Deno / TypeScript) |
| AI | Google Gemini API, called by the Edge Function |
| Local client configuration | `flutter_dotenv` |

## Architecture

The code is organized primarily by feature under `lib/features/`. Shared routing, dependency injection, themes, services, utilities, and widgets live under `lib/core/`. Authentication and chat each separate presentation/state from data access; onboarding and theme preferences use `SharedPreferences`.

```mermaid
flowchart LR
  subgraph Flutter["Flutter application"]
    UI["Feature screens"]
    Router["GoRouter"]
    State["Riverpod state"]
    AuthRepo["AuthRepository / AuthService"]
    ChatController["ChatHistoryController"]
    ChatRepo["SupabaseChatHistoryRepository"]
    GeminiService["GeminiService"]

    UI --> Router
    UI --> State
    State --> AuthRepo
    State --> ChatController
    ChatController --> ChatRepo
    ChatController --> GeminiService
  end

  AuthRepo --> Client["Supabase Flutter client"]
  ChatRepo --> Client
  GeminiService -->|"functions.invoke"| Client

  Client --> Auth["Supabase Auth"]
  Client --> DB[("PostgreSQL: chat_sessions / chat_messages")]
  Client --> Function["Edge Function: gemini-chat"]
  Function -->|"verify signed-in user"| Auth
  Function -->|"server-side API request"| Gemini["Gemini API"]
  Secret["GEMINI_API_KEY<br/>Supabase Function secret"] -.-> Function
  RLS["RLS policies use auth.uid()"] --- DB
```

The Flutter app sends chat requests to `gemini-chat` using the Supabase client; it does not call Gemini with a private key. The function verifies the user's bearer session and reads `GEMINI_API_KEY` from its server-side environment. The function configuration enables JWT verification. Chat history is accessed through `SupabaseChatHistoryRepository`; database ownership policies constrain access to each user's sessions and their messages.

The main source areas are:

```text
lib/
  app.dart
  core/                 Shared routing, theme, DI, services, and utilities
  features/
    auth/               Current authentication flows and data layer
    ai_chat/            Chat UI, state, models, and Supabase/Gemini services
    dashboard/
    onboarding/
    settings/
    placeholder/
    splash/
  models/
  repositories/         Onboarding persistence
supabase/
  functions/gemini-chat/
  migrations/
```

The repository also retains a `lib/features/authentication/` compatibility area; the current sign-in, registration, and recovery flows are primarily under `lib/features/auth/`.

## Screenshots and Demo

Product screenshots and a demo recording are not included yet. Add genuine captures to a dedicated screenshots folder and link them here when available. No public demo or deployed application URL is documented.

## Prerequisites

- Flutter SDK with a Dart SDK satisfying the `^3.12.2` constraint in [`pubspec.yaml`](pubspec.yaml).
- Android SDK and an Android emulator or device for Android development.
- VS Code, Android Studio, or another Flutter-compatible editor.
- A Supabase project for authentication, database, and Edge Functions.
- Supabase CLI for applying migrations or deploying the Edge Function; see the [CLI installation guide](https://supabase.com/docs/guides/local-development/cli/getting-started).
- A Gemini API key configured as a Supabase Edge Function secret, never in the Flutter app.

## Local Development Setup

### Clone and install dependencies

Run these commands in Windows PowerShell:

```powershell
git clone https://github.com/Charan7769/AI-Personal-Productivity-Assistant.git
cd AI-Personal-Productivity-Assistant
flutter pub get
```

### Create and configure the local environment file

The app loads `assets/.env`, which is ignored by Git and bundled into the client application. Create it from the committed placeholder template only if it does not already exist:

```powershell
if (-not (Test-Path assets/.env)) {
    Copy-Item assets/.env.example assets/.env
}
notepad assets/.env
```

Replace both placeholders with your own values from **Supabase Dashboard → Project Settings → API** (or **API Keys**):

```dotenv
SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY
```

`SUPABASE_ANON_KEY` may be labelled an anon or publishable key in the dashboard. It is public client configuration, not a substitute for authorization: configure RLS for database access. The app bundles `assets/.env`, so treat its contents as visible to users. Never put a Supabase service-role key, Gemini API key, OAuth secret, password, or signing credential in Flutter source or assets. [`assets/.env.example`](assets/.env.example) contains placeholders only and is not included in the Flutter asset bundle.

### Run the app

Connect an Android device or start an emulator, then run:

```powershell
flutter run
```

Running the Flutter app does not create, configure, or deploy the Supabase backend. See [Supabase Backend Setup](#supabase-backend-setup) for prerequisites.

## Supabase Backend Setup

The checked-in migrations create the chat schema, ownership policies, indexes, and activity trigger in chronological order:

1. [`20261219120000_baseline_chat_schema.sql`](supabase/migrations/20261219120000_baseline_chat_schema.sql)
2. [`20261220122652_add_chat_session_activity.sql`](supabase/migrations/20261220122652_add_chat_session_activity.sql)
3. [`20261220125234_reference_chat_sessions_to_auth_users.sql`](supabase/migrations/20261220125234_reference_chat_sessions_to_auth_users.sql)

To apply pending migrations to a hosted project, install the Supabase CLI, authenticate, and link this repository to the intended project:

```powershell
supabase login
supabase link --project-ref <PROJECT_REF>
```

Review the linked project and its pending migrations before applying them:

```powershell
supabase db push
```

`supabase db push` changes the linked database by applying pending migrations. Confirm the project reference and review the migration plan before running it; do not assume the repository is linked to the project you intend to change.

The Edge Function source is [`supabase/functions/gemini-chat/index.ts`](supabase/functions/gemini-chat/index.ts). Configure the required `GEMINI_API_KEY` in the Supabase Dashboard's Edge Function secrets, then deploy the function to the linked project:

```powershell
supabase functions deploy gemini-chat
```

The function can also use `GEMINI_MODEL` to select a model; if unset, it uses the default defined in the function source. Do not put either value in Flutter. JWT verification is enabled for this function in [`supabase/config.toml`](supabase/config.toml).

The CLI commands above are documented commands, not commands run by cloning this repository. They require the Supabase CLI, an authenticated CLI session, and a correctly linked project. See Supabase's [Edge Function deployment guide](https://supabase.com/docs/guides/functions/deploy). No database migration or function deployment happens automatically.

### Authentication redirect configuration

For mobile password recovery, add this exact URI under **Supabase Dashboard → Authentication → URL Configuration → Redirect URLs**:

```text
com.aiproductivity.aipersonalproductivityassistant://auth/reset-password
```

The Android and iOS projects register the matching callback scheme. If the callback scheme or app identifier changes, update [`AppRoutes`](lib/core/constants/app_routes.dart), [`AndroidManifest.xml`](android/app/src/main/AndroidManifest.xml), and [`Info.plist`](ios/Runner/Info.plist) together.

For web recovery, the redirect uses the current site origin followed by `/reset-password`; add each deployed origin's recovery URL to the Supabase redirect allowlist. Hosted Supabase settings are not changed by this repository.

## Testing and Validation

Run from the repository root:

```powershell
flutter analyze
flutter test
flutter build apk --debug
```

- `flutter analyze` runs Dart/Flutter static analysis.
- `flutter test` runs the unit and widget test suite. The latest verified local run passed 129 tests; the count may change as tests evolve.
- `flutter build apk --debug` builds a debug Android APK and does not require release-signing credentials.

The repository does not currently include an `integration_test/` suite or CI workflow. These commands do not verify a deployed Supabase project or Edge Function.

## Android Release Build

Release APKs and app bundles require a private keystore. Configure these environment variables in your local shell or a protected CI secret store:

- `ANDROID_RELEASE_STORE_FILE` — absolute path to an existing keystore file.
- `ANDROID_RELEASE_STORE_PASSWORD`
- `ANDROID_RELEASE_KEY_ALIAS`
- `ANDROID_RELEASE_KEY_PASSWORD`

Build an app bundle with:

```powershell
flutter build appbundle --release
```

For an APK, use `flutter build apk --release`. The Gradle configuration validates that all four values are present and that the keystore path is absolute and points to an existing file. Release builds fail when signing is not configured; there is no debug-signing fallback. Keep the keystore and credentials private and outside version control.

## Security Considerations

- The Supabase anon/publishable key is client-side configuration; RLS policies must enforce database access.
- The Gemini API key is held by the `gemini-chat` Edge Function and must never be embedded in the Flutter client.
- The Edge Function requires JWT verification and validates the signed-in Supabase user before calling Gemini.
- Keep `assets/.env`, Supabase function environment files, and Android signing credentials out of Git. The real Flutter environment file is ignored; the committed example contains placeholders only.
- Do not share release keystores or signing credentials. Release signing has no fallback to a debug key.

## Current Limitations

- Voice, email summary, calendar, documents, and tasks are placeholder screens. The planned features above are not implemented.
- The Edge Function currently allows browser origins only for local development. Production web chat for arbitrary deployed origins is not configured; add an explicit origin allowlist before supporting it.
- A signed Android release artifact has not been verified.
- A fresh checkout requires the developer's own Supabase URL/key and backend setup before the app can use authentication, chat persistence, or Gemini.
- No claim is made here that a particular hosted Supabase project or Edge Function is currently deployed.
- Product screenshots and a demo recording are not yet included.

## Roadmap

Planned work, subject to future implementation:

1. Voice assistant.
2. Gmail/email intelligence and Google Calendar integration.
3. Document search and RAG.
4. Meeting summaries and smart task management.
5. Workflow automation and multi-agent AI.
6. Add genuine product screenshots and end-to-end integration coverage.

## Contributions and License

This repository does not currently include a `LICENSE` file, so no open-source license or reuse permission is stated. For proposed changes, open an issue or pull request with a concise description and validation details.
