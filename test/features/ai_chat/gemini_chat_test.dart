import 'dart:async';
import 'dart:convert';

import 'package:ai_personal_productivity_assistant/features/ai_chat/data/services/gemini_service.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/data/repositories/chat_history_repository.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_message.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_session.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/pages/chat_screen.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/pages/chat_history_sheet.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/providers/chat_history_provider.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/providers/gemini_provider.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/widgets/thinking_indicator.dart';
import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ai_personal_productivity_assistant/models/user.dart' as app;
import 'support/memory_chat_history_repository.dart';

const _chatTestUserId = 'chat-test-user';

class _Harness {
  _Harness(
    Future<http.Response> Function(http.Request request) handler, {
    Future<String?> Function()? accessToken,
  }) {
    transport = MockClient(handler);
    client = SupabaseClient(
      'https://supabase.test',
      'test-anon-key',
      accessToken: accessToken,
      httpClient: transport,
    );
    service = GeminiService(client: client);
  }

  late final MockClient transport;
  late final SupabaseClient client;
  late final GeminiService service;

  Future<void> dispose() async {
    await client.dispose();
    transport.close();
  }
}

http.Response _jsonResponse(Object body, {int statusCode = 200}) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}

class _FakeGeminiChatService implements GeminiChatService {
  _FakeGeminiChatService(this.onSendMessage);

  final Future<String> Function(String message) onSendMessage;

  @override
  Future<String> sendMessage(String message) => onSendMessage(message);
}

Widget _buildChat(
  GeminiChatService service, {
  MemoryChatHistoryRepository? repository,
  String userId = _chatTestUserId,
}) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(
        (ref) =>
            Stream.value(app.User(uid: userId, email: '$userId@example.test')),
      ),
      geminiServiceProvider.overrideWithValue(service),
      chatHistoryRepositoryProvider(
        userId,
      ).overrideWithValue(repository ?? MemoryChatHistoryRepository()),
    ],
    child: const MaterialApp(home: ChatScreen()),
  );
}

Finder _retryButton() => find.byWidgetPredicate(
  (widget) =>
      widget is TextButton &&
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith('retry-'),
);

void main() {
  group('GeminiService', () {
    test(
      'invokes the authenticated Supabase function and parses its reply',
      () async {
        http.Request? functionRequest;
        final harness = _Harness((request) async {
          if (request.url.path.endsWith('/auth/v1/token')) {
            final expiration =
                DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 3600;
            final payload = base64Url
                .encode(utf8.encode(jsonEncode({'exp': expiration})))
                .replaceAll('=', '');
            return _jsonResponse({
              'access_token': 'header.$payload.signature',
              'token_type': 'bearer',
              'expires_in': 3600,
              'refresh_token': 'test-refresh-token',
              'user': {
                'id': 'test-user',
                'aud': 'authenticated',
                'role': 'authenticated',
                'email': 'user@example.test',
                'app_metadata': <String, dynamic>{},
                'user_metadata': <String, dynamic>{},
                'created_at': DateTime.now().toUtc().toIso8601String(),
              },
            });
          }

          functionRequest = request;
          return _jsonResponse({'reply': 'Hello from Gemini'});
        });
        addTearDown(harness.dispose);

        await harness.client.auth.signInWithPassword(
          email: 'user@example.test',
          password: 'test-password',
        );
        final reply = await harness.service.sendMessage('  Hello?  ');

        expect(reply, 'Hello from Gemini');
        expect(functionRequest?.url.path, '/functions/v1/gemini-chat');
        expect(
          functionRequest?.headers['authorization'],
          startsWith('Bearer header.'),
        );
        expect(jsonDecode(functionRequest!.body), {'message': 'Hello?'});
      },
    );

    test('rejects a missing or empty reply', () async {
      final harness = _Harness((_) async => _jsonResponse({'reply': '  '}));
      addTearDown(harness.dispose);

      await expectLater(
        harness.service.sendMessage('Hello'),
        throwsA(
          isA<GeminiServiceException>().having(
            (error) => error.message,
            'message',
            contains('empty response'),
          ),
        ),
      );
    });

    test('maps unauthorized function responses to a sign-in message', () async {
      final harness = _Harness(
        (_) async => _jsonResponse({
          'error': {'code': 'UNAUTHENTICATED'},
        }, statusCode: 401),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.service.sendMessage('Hello'),
        throwsA(
          isA<GeminiServiceException>().having(
            (error) => error.message,
            'message',
            contains('sign in'),
          ),
        ),
      );
    });

    test('maps network failures to a useful message', () async {
      final harness = _Harness(
        (_) async => throw http.ClientException('offline'),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.service.sendMessage('Hello'),
        throwsA(
          isA<GeminiServiceException>().having(
            (error) => error.message,
            'message',
            contains('connection'),
          ),
        ),
      );
    });

    test('maps function errors without exposing raw server details', () async {
      final harness = _Harness(
        (_) async => _jsonResponse({
          'error': {'message': 'internal detail'},
        }, statusCode: 500),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.service.sendMessage('Hello'),
        throwsA(
          isA<GeminiServiceException>()
              .having((error) => error.message, 'message', contains('HTTP 500'))
              .having(
                (error) => error.message,
                'message',
                isNot(contains('internal detail')),
              ),
        ),
      );
    });

    test('maps a safe upstream category from an HTTP 503 response', () async {
      const privateDetail = 'provider diagnostic detail';
      final harness = _Harness(
        (_) async => _jsonResponse({
          'error': {'code': 'UPSTREAM_UNAVAILABLE', 'message': privateDetail},
        }, statusCode: 503),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.service.sendMessage('Hello'),
        throwsA(
          isA<GeminiServiceException>()
              .having(
                (error) => error.message,
                'message',
                contains('UPSTREAM_UNAVAILABLE'),
              )
              .having((error) => error.message, 'message', contains('HTTP 503'))
              .having(
                (error) => error.message,
                'message',
                isNot(contains(privateDetail)),
              ),
        ),
      );
    });

    test('logs only allowlisted function error diagnostics', () async {
      const cases = [
        (
          code: 'AUTH_SERVICE_UNAVAILABLE',
          status: 503,
          message: 'Supabase could not verify your session',
        ),
        (
          code: 'UPSTREAM_UNAVAILABLE',
          status: 503,
          message: 'Gemini service is temporarily unavailable',
        ),
        (
          code: 'UPSTREAM_TIMEOUT',
          status: 504,
          message: 'Gemini service timed out',
        ),
        (code: 'EDGE_FUNCTION_ERROR', status: 503, message: 'HTTP 503'),
      ];

      for (final testCase in cases) {
        final harness = _Harness(
          (_) async => _jsonResponse({
            'error': {
              'code': testCase.code,
              'message': 'do-not-log-response-detail',
            },
          }, statusCode: testCase.status),
        );
        addTearDown(harness.dispose);

        final logs = await _captureDebugLogs(
          () => expectLater(
            harness.service.sendMessage('do-not-log-prompt'),
            throwsA(
              isA<GeminiServiceException>().having(
                (error) => error.message,
                'message',
                contains(testCase.message),
              ),
            ),
          ),
        );

        expect(logs, hasLength(1));
        expect(logs.single, contains('status=${testCase.status}'));
        expect(logs.single, contains('code=${testCase.code}'));
        expect(logs.single, contains('structuredCodePresent=true'));
        expect(logs.single, isNot(contains('do-not-log-response-detail')));
        expect(logs.single, isNot(contains('do-not-log-prompt')));
      }
    });

    test(
      'logs absent structured error codes without response details',
      () async {
        final harness = _Harness(
          (_) async => _jsonResponse({
            'error': {'message': 'do-not-log-response-detail'},
          }, statusCode: 503),
        );
        addTearDown(harness.dispose);

        final logs = await _captureDebugLogs(
          () => expectLater(
            harness.service.sendMessage('do-not-log-prompt'),
            throwsA(isA<GeminiServiceException>()),
          ),
        );

        expect(logs, hasLength(1));
        expect(logs.single, contains('status=503'));
        expect(logs.single, contains('code=none'));
        expect(logs.single, contains('structuredCodePresent=false'));
        expect(logs.single, isNot(contains('do-not-log-response-detail')));
        expect(logs.single, isNot(contains('do-not-log-prompt')));
      },
    );

    test('does not recognize or log an unknown function error code', () async {
      final harness = _Harness(
        (_) async => _jsonResponse({
          'error': {
            'code': 'UNKNOWN_PRIVATE_CODE',
            'message': 'do-not-log-response-detail',
          },
        }, statusCode: 503),
      );
      addTearDown(harness.dispose);

      final logs = await _captureDebugLogs(
        () => expectLater(
          harness.service.sendMessage('do-not-log-prompt'),
          throwsA(
            isA<GeminiServiceException>().having(
              (error) => error.message,
              'message',
              contains('HTTP 503'),
            ),
          ),
        ),
      );

      expect(logs, hasLength(1));
      expect(logs.single, contains('status=503'));
      expect(logs.single, contains('code=none'));
      expect(logs.single, contains('structuredCodePresent=true'));
      expect(logs.single, isNot(contains('UNKNOWN_PRIVATE_CODE')));
      expect(logs.single, isNot(contains('do-not-log-response-detail')));
      expect(logs.single, isNot(contains('do-not-log-prompt')));
    });

    test(
      'handles malformed FunctionException details without logging them',
      () async {
        final harness = _Harness(
          (_) async => http.Response(
            '{malformed do-not-log-response-detail',
            503,
            headers: {'content-type': 'application/json'},
          ),
        );
        addTearDown(harness.dispose);

        final logs = await _captureDebugLogs(
          () => expectLater(
            harness.service.sendMessage('do-not-log-prompt'),
            throwsA(isA<GeminiServiceException>()),
          ),
        );

        expect(logs, hasLength(1));
        expect(logs.single, contains('status=503'));
        expect(logs.single, contains('code=none'));
        expect(logs.single, contains('structuredCodePresent=false'));
        expect(logs.single, isNot(contains('malformed')));
        expect(logs.single, isNot(contains('do-not-log-prompt')));
      },
    );

    test('does not invoke the function for an empty message', () async {
      var invoked = false;
      final harness = _Harness((_) async {
        invoked = true;
        return _jsonResponse({'reply': 'unexpected'});
      });
      addTearDown(harness.dispose);

      await expectLater(
        harness.service.sendMessage('  '),
        throwsA(isA<GeminiServiceException>()),
      );

      expect(invoked, isFalse);
    });
  });

  group('ChatScreen', () {
    testWidgets('shows messages and blocks duplicate sends while loading', (
      tester,
    ) async {
      final response = Completer<String>();
      final service = _FakeGeminiChatService((_) => response.future);

      await tester.pumpWidget(_buildChat(service));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('chat-composer')),
        'Plan my day',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump();

      expect(find.text('Plan my day'), findsOneWidget);
      expect(find.text('Thinking'), findsOneWidget);
      expect(find.byType(ThinkingIndicator), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('New Chat'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('Send message'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );

      response.complete('Start with your priorities.');
      await tester.pumpAndSettle();

      expect(find.text('Start with your priorities.'), findsOneWidget);
      expect(find.byType(ThinkingIndicator), findsNothing);
    });

    testWidgets('retry resends the exact text without duplicating the user', (
      tester,
    ) async {
      final sentMessages = <String>[];
      final service = _FakeGeminiChatService((message) async {
        sentMessages.add(message);
        if (sentMessages.length == 1) {
          throw const GeminiServiceException('Temporary service error.');
        }
        return 'Recovered response.';
      });

      await tester.pumpWidget(_buildChat(service));
      await _submitMessage(tester, 'Keep this request exactly.');
      await tester.pumpAndSettle();

      expect(find.text('Keep this request exactly.'), findsOneWidget);
      expect(find.text('Temporary service error.'), findsOneWidget);
      expect(_retryButton(), findsOneWidget);

      await tester.tap(_retryButton());
      await tester.pumpAndSettle();

      expect(sentMessages, [
        'Keep this request exactly.',
        'Keep this request exactly.',
      ]);
      expect(find.text('Keep this request exactly.'), findsOneWidget);
      expect(find.text('Temporary service error.'), findsNothing);
      expect(find.text('Recovered response.'), findsOneWidget);
      expect(find.byType(ThinkingIndicator), findsNothing);
    });

    testWidgets('failed retry remains available and cannot be duplicated', (
      tester,
    ) async {
      final retryResponse = Completer<String>();
      var calls = 0;
      final service = _FakeGeminiChatService((_) {
        calls++;
        if (calls == 1) {
          return Future.error(
            const GeminiServiceException('First attempt failed.'),
          );
        }
        return retryResponse.future;
      });

      await tester.pumpWidget(_buildChat(service));
      await _submitMessage(tester, 'Retry this request.');
      await tester.pumpAndSettle();
      expect(_retryButton(), findsOneWidget);

      await tester.tap(_retryButton());
      await tester.pump();

      final retryButton = tester.widget<TextButton>(_retryButton());
      expect(retryButton.onPressed, isNull);
      expect(find.text('Retrying with Gemini'), findsOneWidget);
      expect(find.text('Retry this request.'), findsOneWidget);
      expect(calls, 2);

      retryResponse.completeError(
        const GeminiServiceException('Second attempt failed.'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Second attempt failed.'), findsOneWidget);
      expect(find.text('Retry this request.'), findsOneWidget);
      expect(_retryButton(), findsOneWidget);
      expect(tester.widget<TextButton>(_retryButton()).onPressed, isNotNull);
      expect(find.byType(ThinkingIndicator), findsNothing);
      expect(calls, 2);
    });

    testWidgets('copy response writes assistant text to the clipboard', (
      tester,
    ) async {
      String? copiedText;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText =
              (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final service = _FakeGeminiChatService((_) async => 'Copy this answer.');
      await tester.pumpWidget(_buildChat(service));
      await _submitMessage(tester, 'Copy test');
      await tester.pumpAndSettle();

      expect(find.byTooltip('Copy response'), findsOneWidget);
      await tester.tap(find.byTooltip('Copy response'));
      await tester.pumpAndSettle();

      expect(copiedText, 'Copy this answer.');
      expect(find.text('Response copied'), findsOneWidget);
    });

    testWidgets('renders Markdown and horizontally scrollable code blocks', (
      tester,
    ) async {
      const markdown = '**Important**\n\n```dart\nprint("hello");\n```';
      final service = _FakeGeminiChatService((_) async => markdown);
      await tester.pumpWidget(_buildChat(service));
      await _submitMessage(tester, 'Show me formatted output');
      await tester.pumpAndSettle();

      expect(find.byType(MarkdownBody), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is SingleChildScrollView &&
              widget.scrollDirection == Axis.horizontal,
        ),
        findsOneWidget,
      );
      final renderedMarkdown = tester.widget<MarkdownBody>(
        find.byType(MarkdownBody),
      );
      expect(renderedMarkdown.data, markdown);
      final markdownNodes = md.Document().parseLines(markdown.split('\n'));
      expect(_containsTag(markdownNodes, 'strong'), isTrue);
      expect(_containsTag(markdownNodes, 'pre'), isTrue);
    });

    testWidgets(
      'empty messages are disabled and suggestions fill the composer',
      (tester) async {
        final service = _FakeGeminiChatService((_) async => 'A reply');
        await tester.pumpWidget(_buildChat(service));
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<IconButton>(
                find.ancestor(
                  of: find.byTooltip('Send message'),
                  matching: find.byType(IconButton),
                ),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.text('Help me organize my day.'));
        await tester.pump();
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('chat-composer')))
              .controller!
              .text,
          'Help me organize my day.',
        );
      },
    );

    testWidgets('keeps the empty state usable on a small screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        _buildChat(_FakeGeminiChatService((_) async => 'A reply')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('empty-chat')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-composer')), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const ValueKey('chat-composer'))).bottom,
        lessThanOrEqualTo(360),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'shows message-load failures instead of an empty conversation',
      (tester) async {
        final now = DateTime.now().toUtc();
        final session = ChatSession(
          id: ChatMessage.generateId(),
          title: 'Saved conversation',
          createdAt: now,
          updatedAt: now,
        );
        final repository =
            MemoryChatHistoryRepository(
                initialSessions: [session],
                initialMessages: {
                  session.id: [
                    ChatMessage(
                      id: ChatMessage.generateId(),
                      text: 'Saved message',
                      isUser: true,
                      createdAt: now,
                    ),
                  ],
                },
              )
              ..loadMessagesError = const ChatHistoryException(
                'Could not load messages for this conversation.',
              );

        await tester.pumpWidget(
          _buildChat(
            _FakeGeminiChatService((_) async => 'unused'),
            repository: repository,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('chat-history-error')),
          findsOneWidget,
        );
        expect(
          find.text('Could not load messages for this conversation.'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('empty-chat')), findsNothing);

        repository.loadMessagesError = null;
        await tester.tap(find.byKey(const ValueKey('chat-history-retry')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('chat-history-error')), findsNothing);
        expect(find.text('Saved message'), findsOneWidget);
        expect(repository.loadedMessageSessionIds, [session.id, session.id]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('New Chat clears messages without deleting old conversations', (
      tester,
    ) async {
      final repository = MemoryChatHistoryRepository();
      final service = _FakeGeminiChatService((_) async => 'A reply');
      await tester.pumpWidget(_buildChat(service, repository: repository));
      await _submitMessage(tester, 'New chat test');
      await tester.pumpAndSettle();
      expect(find.text('A reply'), findsOneWidget);

      await tester.tap(find.byTooltip('New Chat'));
      await tester.pumpAndSettle();

      expect(find.text('New chat test'), findsNothing);
      expect(find.text('A reply'), findsNothing);
      expect(find.byKey(const ValueKey('empty-chat')), findsOneWidget);
      expect(repository.sessions, hasLength(2));
      expect(repository.messagesFor(repository.sessions.last.id), isEmpty);
    });

    testWidgets('history allows opening, renaming, and confirmed deletion', (
      tester,
    ) async {
      final now = DateTime.now().toUtc();
      final session = ChatSession(
        id: ChatMessage.generateId(),
        title: 'Planning session',
        createdAt: now,
        updatedAt: now,
      );
      final repository = MemoryChatHistoryRepository(
        initialSessions: [session],
        initialMessages: {
          session.id: [
            ChatMessage(
              id: ChatMessage.generateId(),
              text: 'Saved earlier',
              isUser: true,
              createdAt: now,
            ),
          ],
        },
      );
      final service = _FakeGeminiChatService((_) async => 'A reply');

      await tester.pumpWidget(_buildChat(service, repository: repository));
      await tester.pumpAndSettle();
      expect(find.text('Saved earlier'), findsOneWidget);

      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      expect(find.text('Planning session'), findsOneWidget);

      await tester.tap(find.byTooltip('Rename Planning session'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('rename-title-field')),
        'Focused planning',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Focused planning'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete Focused planning'));
      await tester.pumpAndSettle();
      expect(find.text('Delete conversation?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm-delete')));
      await tester.pumpAndSettle();

      expect(repository.sessions, isEmpty);
      expect(find.text('No conversations yet'), findsOneWidget);
    });

    testWidgets(
      'switching history rows displays only the selected conversation messages',
      (tester) async {
        final now = DateTime.utc(2025, 6, 1, 12);
        final older = ChatSession(
          id: ChatMessage.generateId(),
          title: 'Older planning',
          createdAt: now.subtract(const Duration(days: 1)),
          updatedAt: now.subtract(const Duration(hours: 1)),
        );
        final recent = ChatSession(
          id: ChatMessage.generateId(),
          title: 'Recent planning',
          createdAt: now,
          updatedAt: now,
        );
        final repository = MemoryChatHistoryRepository(
          initialSessions: [older, recent],
          initialMessages: {
            older.id: [
              ChatMessage(
                id: ChatMessage.generateId(),
                text: 'Older conversation only',
                isUser: true,
                createdAt: now.subtract(const Duration(hours: 1)),
              ),
            ],
            recent.id: [
              ChatMessage(
                id: ChatMessage.generateId(),
                text: 'Recent conversation only',
                isUser: true,
                createdAt: now,
              ),
            ],
          },
        );

        await tester.pumpWidget(
          _buildChat(
            _FakeGeminiChatService((_) async => 'unused'),
            repository: repository,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Recent conversation only'), findsOneWidget);
        expect(find.text('Older conversation only'), findsNothing);

        await tester.tap(find.byTooltip('History'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Older planning'));
        await tester.pumpAndSettle();
        expect(find.text('Older conversation only'), findsOneWidget);
        expect(find.text('Recent conversation only'), findsNothing);

        await tester.tap(find.byTooltip('History'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Recent planning'));
        await tester.pumpAndSettle();
        expect(find.text('Recent conversation only'), findsOneWidget);
        expect(find.text('Older conversation only'), findsNothing);
        expect(repository.loadedMessageSessionIds, [
          recent.id,
          older.id,
          recent.id,
        ]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('history panel shows loading then the empty state', (
      tester,
    ) async {
      final repository = _PendingSessionsRepository();
      await tester.pumpWidget(_buildHistorySheet(repository));
      await tester.tap(find.byKey(const ValueKey('open-history')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Your conversations'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);

      repository.releaseSessions.complete();
      await tester.pumpAndSettle();

      expect(find.text('No conversations yet'), findsOneWidget);
      expect(find.byKey(const ValueKey('history-new-chat')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'history opened through the router renders loading then conversations',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.utc(2025, 6, 1, 12);
        final session = ChatSession(
          id: ChatMessage.generateId(),
          title: 'Router history session',
          createdAt: now,
          updatedAt: now,
        );
        final repository = _PendingSessionsRepository(
          initialSessions: [session],
        );
        final router = GoRouter(
          routes: [GoRoute(path: '/', builder: (_, _) => const ChatScreen())],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateProvider.overrideWith(
                (ref) => Stream.value(
                  app.User(
                    uid: _chatTestUserId,
                    email: '$_chatTestUserId@example.test',
                  ),
                ),
              ),
              chatHistoryRepositoryProvider(
                _chatTestUserId,
              ).overrideWithValue(repository),
              geminiServiceProvider.overrideWithValue(
                _FakeGeminiChatService((_) async => 'unused'),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('History'));
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Your conversations'), findsOneWidget);
        expect(find.byKey(const ValueKey('history-loading')), findsOneWidget);
        final sheetFinder = find.byType(ChatHistorySheet);
        expect(tester.getRect(sheetFinder).height, greaterThan(0));
        expect(tester.getRect(sheetFinder).width, greaterThan(0));
        final surfaceFinder = find
            .descendant(of: sheetFinder, matching: find.byType(Material))
            .first;
        expect(tester.getRect(surfaceFinder).height, greaterThan(0));
        expect(
          tester.widget<Material>(surfaceFinder).color,
          isNot(Colors.transparent),
        );

        repository.releaseSessions.complete();
        await tester.pumpAndSettle();

        expect(find.text('Router history session'), findsOneWidget);
        expect(find.textContaining('Last active'), findsOneWidget);
        expect(find.byTooltip('Close history'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byTooltip('Close history'));
        await tester.pumpAndSettle();
        expect(find.byType(ChatHistorySheet), findsNothing);

        await tester.tap(find.byTooltip('History'));
        await tester.pumpAndSettle();
        expect(find.text('Router history session'), findsOneWidget);
      },
    );

    testWidgets('history panel displays repository errors', (tester) async {
      final repository = MemoryChatHistoryRepository()
        ..loadSessionsError = const ChatHistoryException(
          'Could not load your saved conversations.',
        );
      await tester.pumpWidget(_buildHistorySheet(repository));
      await tester.tap(find.byKey(const ValueKey('open-history')));
      await tester.pumpAndSettle();

      expect(
        find.text('Could not load your saved conversations.'),
        findsOneWidget,
      );
      expect(find.text('No conversations yet'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'history sheet uses available constraints when route media height is zero',
      (tester) async {
        final now = DateTime.utc(2025, 6, 1, 12);
        final session = ChatSession(
          id: ChatMessage.generateId(),
          title: 'Saved planning chat',
          createdAt: now,
          updatedAt: now,
        );
        final repository = MemoryChatHistoryRepository(
          initialSessions: [session],
        );
        await tester.pumpWidget(_buildHistorySheet(repository));
        await tester.tap(find.byKey(const ValueKey('open-history')));
        await tester.pumpAndSettle();

        expect(find.text('Saved planning chat'), findsOneWidget);
        expect(find.textContaining('Last active'), findsOneWidget);
        expect(find.byTooltip('Rename Saved planning chat'), findsOneWidget);
        expect(find.byTooltip('Delete Saved planning chat'), findsOneWidget);
        expect(
          tester.getSize(find.byType(ChatHistorySheet)).height,
          greaterThan(0),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _PendingSessionsRepository extends MemoryChatHistoryRepository {
  _PendingSessionsRepository({super.initialSessions});

  final Completer<void> releaseSessions = Completer<void>();

  @override
  Future<List<ChatSession>> loadSessions({
    required String expectedUserId,
    required int offset,
    required int limit,
  }) async {
    await releaseSessions.future;
    return super.loadSessions(
      expectedUserId: expectedUserId,
      offset: offset,
      limit: limit,
    );
  }
}

bool _containsTag(Iterable<md.Node> nodes, String tag) {
  for (final node in nodes) {
    if (node is md.Element) {
      if (node.tag == tag ||
          _containsTag(node.children ?? const <md.Node>[], tag)) {
        return true;
      }
    }
  }
  return false;
}

Future<void> _submitMessage(WidgetTester tester, String message) async {
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('chat-composer')), message);
  await tester.pump();
  await tester.tap(find.byTooltip('Send message'));
  await tester.pump();
}

Future<List<String>> _captureDebugLogs(Future<void> Function() action) async {
  final previousDebugPrint = debugPrint;
  final logs = <String>[];
  debugPrint = (message, {wrapWidth}) {
    if (message != null) logs.add(message);
  };
  try {
    await action();
  } finally {
    debugPrint = previousDebugPrint;
  }
  return logs;
}

Widget _buildHistorySheet(
  MemoryChatHistoryRepository repository, {
  String userId = _chatTestUserId,
}) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith(
        (ref) =>
            Stream.value(app.User(uid: userId, email: '$userId@example.test')),
      ),
      chatHistoryRepositoryProvider(userId).overrideWithValue(repository),
      geminiServiceProvider.overrideWithValue(
        _FakeGeminiChatService((_) async => 'unused'),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Consumer(
          builder: (context, ref, _) => Center(
            child: FilledButton(
              key: const ValueKey('open-history'),
              onPressed: () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useRootNavigator: true,
                  useSafeArea: true,
                  constraints: BoxConstraints(
                    maxWidth: 640,
                    maxHeight: MediaQuery.sizeOf(context).height * 0.9,
                  ),
                  backgroundColor: Colors.transparent,
                  builder: (sheetContext) => MediaQuery(
                    data: MediaQuery.of(
                      sheetContext,
                    ).copyWith(size: const Size(360, 0)),
                    child: ChatHistorySheet(
                      height: MediaQuery.sizeOf(context).height * 0.82,
                      userId: userId,
                    ),
                  ),
                );
              },
              child: const Text('Open history'),
            ),
          ),
        ),
      ),
    ),
  );
}
