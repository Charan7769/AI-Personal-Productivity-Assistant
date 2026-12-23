import 'dart:async';

import 'package:ai_personal_productivity_assistant/core/constants/app_routes.dart';
import 'package:ai_personal_productivity_assistant/core/di/providers.dart';
import 'package:ai_personal_productivity_assistant/core/l10n/generated/app_localizations.dart';
import 'package:ai_personal_productivity_assistant/core/router/app_router.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/data/services/gemini_service.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_message.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_session.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/pages/chat_screen.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/providers/chat_history_provider.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/providers/gemini_provider.dart';
import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:ai_personal_productivity_assistant/features/auth/presentation/screens/login_screen.dart';
import 'package:ai_personal_productivity_assistant/features/auth/presentation/screens/new_password_screen.dart';
import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:ai_personal_productivity_assistant/models/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/ai_chat/support/memory_chat_history_repository.dart';

class _FakeGeminiChatService implements GeminiChatService {
  @override
  Future<String> sendMessage(String message) async => 'unused';
}

void main() {
  testWidgets(
    'conversation selection preserves the router and auth state; expiry redirects to login',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final authEvents = StreamController<User?>.broadcast();
      final now = DateTime.utc(2025, 6, 1, 12);
      final newest = ChatSession(
        id: ChatMessage.generateId(),
        title: 'Newest empty',
        createdAt: now,
        updatedAt: now,
      );
      final older = ChatSession(
        id: ChatMessage.generateId(),
        title: 'Older saved',
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
      );
      final repository = MemoryChatHistoryRepository(
        initialSessions: [older, newest],
        initialMessages: {
          older.id: [
            ChatMessage(
              id: ChatMessage.generateId(),
              text: 'Older user message',
              isUser: true,
              createdAt: now.subtract(const Duration(days: 1)),
            ),
            ChatMessage(
              id: ChatMessage.generateId(),
              text: 'Older assistant reply',
              isUser: false,
              createdAt: now
                  .subtract(const Duration(days: 1))
                  .add(const Duration(seconds: 1)),
            ),
          ],
        },
      );
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => authEvents.stream),
          authRepositoryProvider.overrideWith(
            (ref) => _RouterAuthRepository(ref, const Stream.empty()),
          ),
          sharedPreferencesProvider.overrideWithValue(preferences),
          chatHistoryRepositoryProvider(
            'test-user',
          ).overrideWithValue(repository),
          geminiServiceProvider.overrideWithValue(_FakeGeminiChatService()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await authEvents.close();
      });

      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
          ),
        ),
      );
      await tester.pump();

      final signedInUser = User(uid: 'test-user', email: 'test@example.test');
      authEvents.add(signedInUser);
      await tester.pump();
      router.go(AppRoutes.aiChat);
      await tester.pumpAndSettle();

      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('empty-chat')), findsOneWidget);
      expect(container.read(authStateProvider).valueOrNull?.uid, 'test-user');

      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Older saved'));
      await tester.pumpAndSettle();

      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.text('Older user message'), findsOneWidget);
      expect(find.text('Older assistant reply'), findsOneWidget);
      expect(repository.loadedMessageSessionIds.last, older.id);
      expect(container.read(authStateProvider).valueOrNull?.uid, 'test-user');
      expect(identical(container.read(appRouterProvider), router), isTrue);

      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      expect(find.text('Older saved'), findsOneWidget);
      await tester.tap(find.byTooltip('Close history'));
      await tester.pumpAndSettle();

      authEvents.add(
        User(
          uid: 'test-user',
          email: 'test@example.test',
          displayName: 'Updated profile',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(identical(container.read(appRouterProvider), router), isTrue);

      authEvents.add(null);
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.login,
      );
    },
  );

  testWidgets(
    'Account B never renders Account A chat state on the first frame',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final authEvents = StreamController<User?>.broadcast();
      final now = DateTime.utc(2025, 6, 1, 12);
      final sessionA = ChatSession(
        id: ChatMessage.generateId(),
        title: 'A private session',
        createdAt: now,
        updatedAt: now,
      );
      final sessionB = ChatSession(
        id: ChatMessage.generateId(),
        title: 'B private session',
        createdAt: now,
        updatedAt: now,
      );
      final repositoryA = MemoryChatHistoryRepository(
        initialSessions: [sessionA],
        initialMessages: {
          sessionA.id: [
            ChatMessage(
              id: ChatMessage.generateId(),
              text: 'Account A private message',
              isUser: true,
              createdAt: now,
            ),
          ],
        },
      );
      final repositoryB = _PendingSessionsRepository(
        initialSessions: [sessionB],
        initialMessages: {
          sessionB.id: [
            ChatMessage(
              id: ChatMessage.generateId(),
              text: 'Account B private message',
              isUser: true,
              createdAt: now,
            ),
          ],
        },
      );
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => authEvents.stream),
          authRepositoryProvider.overrideWith(
            (ref) => _RouterAuthRepository(ref, const Stream.empty()),
          ),
          sharedPreferencesProvider.overrideWithValue(preferences),
          chatHistoryRepositoryProvider(
            'account-a',
          ).overrideWithValue(repositoryA),
          chatHistoryRepositoryProvider(
            'account-b',
          ).overrideWithValue(repositoryB),
          geminiServiceProvider.overrideWithValue(_FakeGeminiChatService()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await authEvents.close();
      });

      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
          ),
        ),
      );
      await tester.pump();

      authEvents.add(User(uid: 'account-a', email: 'a@example.test'));
      await tester.pumpAndSettle();
      router.go(AppRoutes.aiChat);
      await tester.pumpAndSettle();
      expect(find.text('Account A private message'), findsOneWidget);

      authEvents.add(null);
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      authEvents.add(User(uid: 'account-b', email: 'b@example.test'));
      await tester.pumpAndSettle();
      router.go(AppRoutes.aiChat);
      await tester.pump();
      await tester.pump();
      expect(find.text('Account A private message'), findsNothing);
      expect(
        find.byKey(const ValueKey('chat-history-loading')),
        findsOneWidget,
      );

      repositoryB.releaseSessions.complete();
      await tester.pumpAndSettle();
      expect(find.text('Account B private message'), findsOneWidget);
      expect(find.text('Account A private message'), findsNothing);
    },
  );

  testWidgets(
    'password recovery event routes signed-in users to the recovery screen',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final authEvents = StreamController<User?>.broadcast();
      final recoveryEvents =
          StreamController<PasswordRecoveryEvent>.broadcast();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => authEvents.stream),
          authRepositoryProvider.overrideWith(
            (ref) => _RouterAuthRepository(ref, recoveryEvents.stream),
          ),
          sharedPreferencesProvider.overrideWithValue(preferences),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await authEvents.close();
        await recoveryEvents.close();
      });

      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
          ),
        ),
      );
      await tester.pump();

      authEvents.add(User(uid: 'recovery-user', email: 'user@example.test'));
      await tester.pumpAndSettle();
      router.go(AppRoutes.dashboard);
      await tester.pumpAndSettle();

      recoveryEvents.add(
        const PasswordRecoveryEvent.recoverySessionReady(
          userId: 'recovery-user',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NewPasswordScreen), findsOneWidget);
      expect(find.text('Set a new password'), findsOneWidget);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.passwordRecovery,
      );

      recoveryEvents.add(const PasswordRecoveryEvent.invalidLink());
      await tester.pumpAndSettle();
      expect(find.text('Recovery link unavailable'), findsOneWidget);
    },
  );
}

class _PendingSessionsRepository extends MemoryChatHistoryRepository {
  _PendingSessionsRepository({
    required super.initialSessions,
    required super.initialMessages,
  });

  final releaseSessions = Completer<void>();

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

class _RouterAuthRepository extends AuthRepository {
  _RouterAuthRepository(super.ref, this._recoveryEvents);

  final Stream<PasswordRecoveryEvent> _recoveryEvents;

  @override
  Stream<PasswordRecoveryEvent> passwordRecoveryEvents() => _recoveryEvents;
}
