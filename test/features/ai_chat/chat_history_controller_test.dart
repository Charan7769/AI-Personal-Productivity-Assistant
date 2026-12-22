import 'dart:async';

import 'package:ai_personal_productivity_assistant/features/ai_chat/data/repositories/chat_history_repository.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/data/services/gemini_service.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_message.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_session.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/providers/chat_history_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_chat_history_repository.dart';

class _FakeGeminiChatService implements GeminiChatService {
  _FakeGeminiChatService(this.onSend);

  final Future<String> Function(String text) onSend;

  @override
  Future<String> sendMessage(String message) => onSend(message);
}

ChatHistoryController _controller(
  ChatHistoryRepository repository,
  GeminiChatService gemini, {
  String userId = 'test-user',
}) => ChatHistoryController(repository, gemini, userId: userId);

ChatSession _session(String title, DateTime updatedAt) => ChatSession(
  id: ChatMessage.generateId(),
  title: title,
  createdAt: updatedAt.subtract(const Duration(minutes: 5)),
  updatedAt: updatedAt,
);

class _DelayedFirstMessagesRepository extends MemoryChatHistoryRepository {
  _DelayedFirstMessagesRepository({
    required super.initialSessions,
    required super.initialMessages,
  });

  final firstMessageLoad = Completer<List<ChatMessage>>();
  int _messageLoadCount = 0;

  @override
  Future<List<ChatMessage>> loadMessages({
    required String expectedUserId,
    required String sessionId,
  }) {
    _messageLoadCount++;
    if (_messageLoadCount == 1) {
      loadedMessageSessionIds.add(sessionId);
      return firstMessageLoad.future;
    }
    return super.loadMessages(
      expectedUserId: expectedUserId,
      sessionId: sessionId,
    );
  }
}

class _PendingSessionCreationRepository extends MemoryChatHistoryRepository {
  _PendingSessionCreationRepository()
    : super(initialSessions: const [], initialMessages: const {});

  final createStarted = Completer<void>();
  final createdSession = Completer<ChatSession>();
  final expectedUserIds = <String>[];

  @override
  Future<ChatSession> createSession({
    required String expectedUserId,
    String title = 'New Chat',
  }) {
    expectedUserIds.add(expectedUserId);
    if (!createStarted.isCompleted) createStarted.complete();
    return createdSession.future;
  }
}

class _PendingInitialSaveRepository extends MemoryChatHistoryRepository {
  _PendingInitialSaveRepository({
    required super.initialSessions,
    required super.initialMessages,
    required this.currentUserId,
  });

  final saveStarted = Completer<void>();
  final finishSave = Completer<void>();
  final expectedUserIds = <String>[];
  String currentUserId;

  @override
  Future<void> saveMessage({
    required String expectedUserId,
    required String sessionId,
    required ChatMessage message,
  }) async {
    if (message.isUser && !saveStarted.isCompleted) {
      expectedUserIds.add(expectedUserId);
      saveStarted.complete();
      await finishSave.future;
      if (expectedUserId != currentUserId) {
        throw const ChatHistoryException(
          'Your account changed. Please reload chat history.',
        );
      }
    }
    await super.saveMessage(
      expectedUserId: expectedUserId,
      sessionId: sessionId,
      message: message,
    );
  }
}

void main() {
  group('ChatHistoryController', () {
    test(
      'restores the most recent session and chronological messages',
      () async {
        final now = DateTime.utc(2025, 5, 1, 12);
        final older = _session(
          'Older chat',
          now.subtract(const Duration(days: 1)),
        );
        final recent = _session('Recent chat', now);
        final earlyMessage = ChatMessage(
          id: ChatMessage.generateId(),
          text: 'First',
          isUser: true,
          createdAt: now.subtract(const Duration(minutes: 2)),
        );
        final lateMessage = ChatMessage(
          id: ChatMessage.generateId(),
          text: 'Second',
          isUser: false,
          createdAt: now,
        );
        final repository = MemoryChatHistoryRepository(
          initialSessions: [older, recent],
          initialMessages: {
            recent.id: [lateMessage, earlyMessage],
          },
        );
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) async => 'unused'),
        );
        addTearDown(controller.dispose);

        await controller.initialize();

        expect(controller.state.activeSession?.id, recent.id);
        expect(controller.state.messages.map((message) => message.text), [
          'First',
          'Second',
        ]);
        expect(repository.createCount, 0);
        expect(controller.state.isInitializing, isFalse);
      },
    );

    test(
      'stale initialization cannot replace a conversation selected later',
      () async {
        final now = DateTime.utc(2025, 5, 1, 12);
        final older = _session(
          'Older chat',
          now.subtract(const Duration(days: 1)),
        );
        final recent = _session('Recent chat', now);
        final olderMessage = ChatMessage(
          id: ChatMessage.generateId(),
          text: 'Older-only message',
          isUser: true,
          createdAt: now,
        );
        final staleRecentMessage = ChatMessage(
          id: ChatMessage.generateId(),
          text: 'Recent-only message',
          isUser: true,
          createdAt: now,
        );
        final repository = _DelayedFirstMessagesRepository(
          initialSessions: [older, recent],
          initialMessages: {
            older.id: [olderMessage],
            recent.id: [staleRecentMessage],
          },
        );
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) async => 'unused'),
        );
        addTearDown(controller.dispose);

        final staleInitialization = controller.initialize();
        await Future<void>.delayed(Duration.zero);
        await controller.initialize(force: true);
        expect(controller.state.activeSession?.id, recent.id);

        expect(await controller.openConversation(older.id), isTrue);
        expect(controller.state.activeSession?.id, older.id);
        expect(controller.state.messages.map((message) => message.text), [
          'Older-only message',
        ]);

        repository.firstMessageLoad.complete([staleRecentMessage]);
        await staleInitialization;

        expect(controller.state.activeSession?.id, older.id);
        expect(controller.state.messages.map((message) => message.text), [
          'Older-only message',
        ]);
      },
    );

    test(
      'pending success from one account cannot persist or update another account',
      () async {
        final now = DateTime.utc(2025, 5, 1, 12);
        final sessionA = _session('Account A', now);
        final sessionB = _session('Account B', now);
        final repositoryA = MemoryChatHistoryRepository(
          initialSessions: [sessionA],
        );
        final geminiStarted = Completer<void>();
        final reply = Completer<String>();
        final controllerA = _controller(
          repositoryA,
          _FakeGeminiChatService((_) {
            geminiStarted.complete();
            return reply.future;
          }),
          userId: 'account-a',
        );
        addTearDown(controllerA.dispose);
        await controllerA.initialize();

        final send = controllerA.sendMessage('Account A private prompt');
        await geminiStarted.future;
        controllerA.handleAuthenticationUserChange('account-b');

        final repositoryB = MemoryChatHistoryRepository(
          initialSessions: [sessionB],
          initialMessages: {
            sessionB.id: [
              ChatMessage(
                id: ChatMessage.generateId(),
                text: 'Account B only',
                isUser: true,
                createdAt: now,
              ),
            ],
          },
        );
        final controllerB = _controller(
          repositoryB,
          _FakeGeminiChatService((_) async => 'unused'),
          userId: 'account-b',
        );
        addTearDown(controllerB.dispose);
        await controllerB.initialize();

        reply.complete('Account A stale answer');
        await send;

        expect(controllerA.state.messages, isEmpty);
        expect(controllerB.state.messages.map((message) => message.text), [
          'Account B only',
        ]);
        expect(
          repositoryA.messagesFor(sessionA.id).map((message) => message.text),
          ['Account A private prompt'],
        );
        expect(repositoryA.savedMessages, hasLength(1));
        expect(repositoryA.savedMessages.single.expectedUserId, 'account-a');
        expect(repositoryB.savedMessages, isEmpty);
      },
    );

    test(
      'account change during session creation prevents stale message persistence',
      () async {
        final now = DateTime.utc(2025, 5, 1, 12);
        final sessionB = _session('Account B', now);
        final repositoryA = _PendingSessionCreationRepository();
        var geminiCalls = 0;
        final controllerA = _controller(
          repositoryA,
          _FakeGeminiChatService((_) async {
            geminiCalls++;
            return 'Unused response';
          }),
          userId: 'account-a',
        );
        addTearDown(controllerA.dispose);
        await controllerA.initialize();

        final send = controllerA.sendMessage('Account A pending prompt');
        await repositoryA.createStarted.future;
        controllerA.handleAuthenticationUserChange('account-b');

        final repositoryB = MemoryChatHistoryRepository(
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
        final controllerB = _controller(
          repositoryB,
          _FakeGeminiChatService((_) async => 'Unused response'),
          userId: 'account-b',
        );
        addTearDown(controllerB.dispose);
        await controllerB.initialize();

        repositoryA.createdSession.complete(
          _session('Created for A', now.add(const Duration(minutes: 1))),
        );
        await send;

        expect(repositoryA.expectedUserIds, ['account-a']);
        expect(repositoryA.savedMessages, isEmpty);
        expect(geminiCalls, 0);
        expect(controllerA.state.messages, isEmpty);
        expect(controllerA.state.conversations, isEmpty);
        expect(controllerA.state.activeSession, isNull);
        expect(controllerB.state.activeSession?.id, sessionB.id);
        expect(controllerB.state.messages.map((message) => message.text), [
          'Account B private message',
        ]);
        expect(repositoryB.savedMessages, isEmpty);
      },
    );

    test(
      'account change during initial user-message persistence blocks stale continuation',
      () async {
        final now = DateTime.utc(2025, 5, 1, 12);
        final sessionA = _session('Account A', now);
        final sessionB = _session('Account B', now);
        final repositoryA = _PendingInitialSaveRepository(
          initialSessions: [sessionA],
          initialMessages: const {},
          currentUserId: 'account-a',
        );
        var geminiCalls = 0;
        final controllerA = _controller(
          repositoryA,
          _FakeGeminiChatService((_) async {
            geminiCalls++;
            return 'Stale response';
          }),
          userId: 'account-a',
        );
        addTearDown(controllerA.dispose);
        await controllerA.initialize();

        final send = controllerA.sendMessage('Account A pending save');
        await repositoryA.saveStarted.future;
        repositoryA.currentUserId = 'account-b';
        controllerA.handleAuthenticationUserChange('account-b');

        final repositoryB = MemoryChatHistoryRepository(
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
        final controllerB = _controller(
          repositoryB,
          _FakeGeminiChatService((_) async => 'Unused response'),
          userId: 'account-b',
        );
        addTearDown(controllerB.dispose);
        await controllerB.initialize();

        repositoryA.finishSave.complete();
        await send;

        expect(repositoryA.expectedUserIds, ['account-a']);
        expect(repositoryA.savedMessages, isEmpty);
        expect(repositoryA.messagesFor(sessionA.id), isEmpty);
        expect(geminiCalls, 0);
        expect(controllerA.state.messages, isEmpty);
        expect(controllerA.state.historyError, isNull);
        expect(controllerB.state.activeSession?.id, sessionB.id);
        expect(controllerB.state.messages.map((message) => message.text), [
          'Account B private message',
        ]);
        expect(repositoryB.savedMessages, isEmpty);
      },
    );

    test(
      'Completer-controlled successful new chat persists both messages',
      () async {
        final repository = MemoryChatHistoryRepository();
        final geminiStarted = Completer<void>();
        final reply = Completer<String>();
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) {
            geminiStarted.complete();
            return reply.future;
          }),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        final send = controller.sendMessage('Create and continue this chat');
        await geminiStarted.future;
        expect(repository.sessions, hasLength(1));
        expect(repository.savedMessages, hasLength(1));
        expect(
          repository.savedMessages.single.message.text,
          'Create and continue this chat',
        );

        reply.complete('The new chat is working.');
        await send;

        final session = repository.sessions.single;
        expect(controller.state.activeSession?.id, session.id);
        expect(
          repository.messagesFor(session.id).map((message) => message.text),
          ['Create and continue this chat', 'The new chat is working.'],
        );
        expect(controller.state.isSending, isFalse);
        expect(controller.state.messages.last.text, 'The new chat is working.');
      },
    );

    test(
      'stale Gemini failure cannot add an error to another account state',
      () async {
        final sessionA = _session('Account A', DateTime.utc(2025, 5, 1));
        final repositoryA = MemoryChatHistoryRepository(
          initialSessions: [sessionA],
        );
        final geminiStarted = Completer<void>();
        final reply = Completer<String>();
        final controllerA = _controller(
          repositoryA,
          _FakeGeminiChatService((_) {
            geminiStarted.complete();
            return reply.future;
          }),
          userId: 'account-a',
        );
        addTearDown(controllerA.dispose);
        await controllerA.initialize();

        final send = controllerA.sendMessage('Account A prompt');
        await geminiStarted.future;
        controllerA.handleAuthenticationUserChange('account-b');

        reply.completeError(const GeminiServiceException('A stale failure'));
        await send;

        expect(controllerA.state.messages, isEmpty);
        expect(
          repositoryA.messagesFor(sessionA.id).map((message) => message.text),
          ['Account A prompt'],
        );
      },
    );

    test(
      'forced reinitialization invalidates a pending Gemini completion',
      () async {
        final session = _session('Existing conversation', DateTime.utc(2025));
        final repository = MemoryChatHistoryRepository(
          initialSessions: [session],
        );
        final geminiStarted = Completer<void>();
        final reply = Completer<String>();
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) {
            geminiStarted.complete();
            return reply.future;
          }),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        final send = controller.sendMessage('Pending prompt');
        await geminiStarted.future;
        await controller.initialize(force: true);

        reply.complete('Stale answer');
        await send;

        expect(controller.state.activeSession?.id, session.id);
        expect(controller.state.messages.map((message) => message.text), [
          'Pending prompt',
        ]);
        expect(
          repository.messagesFor(session.id).map((message) => message.text),
          ['Pending prompt'],
        );
      },
    );

    test('saves user and assistant messages to the active session', () async {
      final before = DateTime.now().toUtc();
      final repository = MemoryChatHistoryRepository();
      final controller = _controller(
        repository,
        _FakeGeminiChatService((text) async {
          expect(text, 'Organize my day');
          return 'Start with the most important task.';
        }),
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      await controller.sendMessage('  Organize my day  ');

      expect(controller.state.isSending, isFalse);
      expect(repository.sessions, hasLength(1));
      expect(
        repository.messagesFor(repository.sessions.single.id),
        hasLength(2),
      );
      expect(
        repository
            .messagesFor(repository.sessions.single.id)
            .map((message) => (message.isUser, message.text)),
        [
          (true, 'Organize my day'),
          (false, 'Start with the most important task.'),
        ],
      );
      expect(
        repository.sessions.single.updatedAt.isAfter(before) ||
            repository.sessions.single.updatedAt.isAtSameMomentAs(before),
        isTrue,
      );
    });

    test('opens a past session and continues saving to that session', () async {
      final now = DateTime.utc(2025, 5, 2);
      final recent = _session('Recent', now);
      final older = _session(
        'Continue this chat',
        now.subtract(const Duration(days: 1)),
      );
      final repository = MemoryChatHistoryRepository(
        initialSessions: [recent, older],
        initialMessages: {
          older.id: [
            ChatMessage(
              id: ChatMessage.generateId(),
              text: 'Previous question',
              isUser: true,
              createdAt: now.subtract(const Duration(days: 1)),
            ),
          ],
        },
      );
      final controller = _controller(
        repository,
        _FakeGeminiChatService((_) async => 'Follow-up response'),
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      expect(await controller.openConversation(older.id), isTrue);
      await controller.sendMessage('Follow-up question');

      expect(repository.loadedMessageSessionIds.last, older.id);
      expect(controller.state.activeSession?.id, older.id);
      expect(repository.messagesFor(older.id).map((message) => message.text), [
        'Previous question',
        'Follow-up question',
        'Follow-up response',
      ]);
      expect(repository.messagesFor(recent.id), isEmpty);
    });

    test(
      'message load failures stay distinct from an empty conversation',
      () async {
        final now = DateTime.utc(2025, 5, 2);
        final session = _session('Saved conversation', now);
        final savedMessage = ChatMessage(
          id: ChatMessage.generateId(),
          text: 'Previously saved',
          isUser: true,
          createdAt: now,
        );
        final repository =
            MemoryChatHistoryRepository(
                initialSessions: [session],
                initialMessages: {
                  session.id: [savedMessage],
                },
              )
              ..loadMessagesError = const ChatHistoryException(
                'Could not load messages.',
              );
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) async => 'unused'),
        );
        addTearDown(controller.dispose);

        await controller.initialize();

        expect(controller.state.conversations.single.id, session.id);
        expect(controller.state.activeSession, isNull);
        expect(controller.state.messages, isEmpty);
        expect(controller.state.historyError, 'Could not load messages.');
        expect(controller.state.isInitializing, isFalse);

        repository.loadMessagesError = null;
        await controller.retryHistoryLoad();

        expect(controller.state.activeSession?.id, session.id);
        expect(controller.state.messages.single.text, 'Previously saved');
        expect(controller.state.historyError, isNull);
        expect(repository.loadedMessageSessionIds, [session.id, session.id]);
      },
    );

    test('retry succeeds without duplicating the user record', () async {
      var calls = 0;
      final repository = MemoryChatHistoryRepository();
      final controller = _controller(
        repository,
        _FakeGeminiChatService((text) async {
          calls++;
          expect(text, 'Keep this exact request');
          if (calls == 1) {
            throw const GeminiServiceException('Temporary failure.');
          }
          return 'Recovered answer.';
        }),
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      await controller.sendMessage('Keep this exact request');
      final failedResponse = controller.state.messages.singleWhere(
        (message) => message.isError,
      );
      final userId = failedResponse.retryMessageId!;
      final responseId = failedResponse.retryResponseId;

      await controller.retryMessage(userId);

      final persistedMessages = repository.messagesFor(
        repository.sessions.single.id,
      );
      expect(calls, 2);
      expect(persistedMessages, hasLength(2));
      expect(
        persistedMessages.where((message) => message.isUser),
        hasLength(1),
      );
      expect(
        controller.state.messages.where((message) => message.isUser),
        hasLength(1),
      );
      expect(controller.state.messages.last.id, responseId);
      expect(controller.state.messages.last.text, 'Recovered answer.');
      expect(controller.state.isSending, isFalse);
      expect(controller.state.isRetrying, isFalse);
    });

    test(
      'HTTP 503 failure remains retryable without duplicate persistence',
      () async {
        var calls = 0;
        final repository = MemoryChatHistoryRepository();
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) async {
            calls++;
            if (calls == 1) {
              throw const GeminiServiceException(
                'The Gemini service is temporarily unavailable '
                '(HTTP 503; UPSTREAM_UNAVAILABLE). Please try again.',
              );
            }
            return 'Recovered answer.';
          }),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        await controller.sendMessage('Retry this temporary outage');

        final sessionId = repository.sessions.single.id;
        final userMessage = controller.state.messages.singleWhere(
          (message) => message.isUser,
        );
        expect(controller.state.isSending, isFalse);
        expect(
          controller.state.messages
              .singleWhere((message) => message.isError)
              .text,
          contains('HTTP 503'),
        );
        expect(repository.messagesFor(sessionId), hasLength(1));

        await controller.retryMessage(userMessage.id);

        expect(calls, 2);
        expect(controller.state.isSending, isFalse);
        expect(controller.state.isRetrying, isFalse);
        expect(
          controller.state.messages.where((message) => message.isUser),
          hasLength(1),
        );
        expect(
          repository.messagesFor(sessionId).map((message) => message.text),
          ['Retry this temporary outage', 'Recovered answer.'],
        );
      },
    );

    test(
      'a repeated retry failure keeps the original message retryable',
      () async {
        var calls = 0;
        final repository = MemoryChatHistoryRepository();
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) async {
            calls++;
            throw const GeminiServiceException('Still unavailable.');
          }),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        await controller.sendMessage('Try again later');
        final userId = controller.state.messages
            .singleWhere((message) => message.isUser)
            .id;
        await controller.retryMessage(userId);

        expect(calls, 2);
        expect(controller.state.isSending, isFalse);
        expect(controller.state.isRetrying, isFalse);
        expect(
          controller.state.messages.where((message) => message.isUser),
          hasLength(1),
        );
        expect(
          controller.state.messages
              .singleWhere((message) => message.isError)
              .retryMessageId,
          userId,
        );
        expect(
          repository.messagesFor(repository.sessions.single.id),
          hasLength(1),
        );
      },
    );

    test('blocks duplicate retry while a retry is active', () async {
      final retryResponse = Completer<String>();
      var calls = 0;
      final controller = _controller(
        MemoryChatHistoryRepository(),
        _FakeGeminiChatService((_) {
          calls++;
          if (calls == 1) {
            return Future.error(
              const GeminiServiceException('First attempt failed.'),
            );
          }
          return retryResponse.future;
        }),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.sendMessage('Single retry at a time');

      final userId = controller.state.messages
          .singleWhere((message) => message.isUser)
          .id;
      final firstRetry = controller.retryMessage(userId);
      await Future<void>.delayed(Duration.zero);
      await controller.retryMessage(userId);

      expect(calls, 2);
      expect(controller.state.isSending, isTrue);
      expect(controller.state.isRetrying, isTrue);
      retryResponse.complete('Done');
      await firstRetry;
      expect(controller.state.isSending, isFalse);
      expect(controller.state.isRetrying, isFalse);
    });

    test(
      'creates a new chat without deleting, and supports rename and delete',
      () async {
        final oldSession = _session('Keep me', DateTime.utc(2025, 1, 1));
        final repository = MemoryChatHistoryRepository(
          initialSessions: [oldSession],
        );
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) async => 'unused'),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        expect(await controller.createNewConversation(), isTrue);
        final newSession = controller.state.activeSession!;
        expect(repository.sessions, hasLength(2));
        expect(
          repository.sessions.any((session) => session.id == oldSession.id),
          isTrue,
        );
        expect(
          await controller.renameConversation(
            sessionId: newSession.id,
            title: 'Renamed chat',
          ),
          isTrue,
        );
        expect(controller.state.activeSession?.title, 'Renamed chat');
        expect(await controller.deleteConversation(newSession.id), isTrue);
        expect(repository.sessions.map((session) => session.id), [
          oldSession.id,
        ]);
        expect(controller.state.activeSession?.id, oldSession.id);
      },
    );

    test(
      'blocks history mutations while a Gemini request is sending',
      () async {
        final session = _session('Keep me', DateTime.utc(2025, 1, 1));
        final otherSession = _session('Other chat', DateTime.utc(2025, 1, 2));
        final reply = Completer<String>();
        final repository = MemoryChatHistoryRepository(
          initialSessions: [session, otherSession],
          initialMessages: {
            session.id: [
              ChatMessage(
                id: ChatMessage.generateId(),
                text: 'Existing message',
                isUser: true,
                createdAt: DateTime.utc(2025, 1, 1),
              ),
            ],
          },
        );
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) => reply.future),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        final send = controller.sendMessage('Do not mutate history');
        expect(controller.state.isSending, isTrue);
        expect(
          await controller.renameConversation(
            sessionId: session.id,
            title: 'Blocked rename',
          ),
          isFalse,
        );
        expect(await controller.openConversation(otherSession.id), isFalse);
        expect(await controller.deleteConversation(session.id), isFalse);
        expect(
          repository.sessions.firstWhere((item) => item.id == session.id).title,
          'Keep me',
        );

        reply.complete('Stopped while sending');
        await send;
      },
    );

    test(
      'deleting the active chat loads the next remaining conversation',
      () async {
        final now = DateTime.utc(2025, 1, 2);
        final oldSession = _session(
          'Older',
          now.subtract(const Duration(days: 1)),
        );
        final activeSession = _session('Active', now);
        final repository = MemoryChatHistoryRepository(
          initialSessions: [oldSession, activeSession],
          initialMessages: {
            oldSession.id: [
              ChatMessage(
                id: ChatMessage.generateId(),
                text: 'Older saved message',
                isUser: true,
                createdAt: now.subtract(const Duration(days: 1)),
              ),
            ],
            activeSession.id: [
              ChatMessage(
                id: ChatMessage.generateId(),
                text: 'Active saved message',
                isUser: true,
                createdAt: now,
              ),
            ],
          },
        );
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) async => 'unused'),
        );
        addTearDown(controller.dispose);
        await controller.initialize();
        expect(controller.state.activeSession?.id, activeSession.id);

        expect(await controller.deleteConversation(activeSession.id), isTrue);

        expect(controller.state.activeSession?.id, oldSession.id);
        expect(controller.state.messages.single.text, 'Older saved message');
        expect(repository.sessions.map((session) => session.id), [
          oldSession.id,
        ]);
      },
    );

    test(
      'database save failure exposes retry and resets loading state',
      () async {
        var serviceCalls = 0;
        final repository = MemoryChatHistoryRepository()
          ..saveMessageError = const ChatHistoryException(
            'Could not save message.',
          );
        final controller = _controller(
          repository,
          _FakeGeminiChatService((_) async {
            serviceCalls++;
            return 'Saved response.';
          }),
        );
        addTearDown(controller.dispose);
        await controller.initialize();

        await controller.sendMessage('Keep this unsaved message');
        final userId = controller.state.messages
            .singleWhere((message) => message.isUser)
            .id;
        expect(controller.state.isSending, isFalse);
        expect(
          controller.state.messages
              .singleWhere((message) => message.isError)
              .text,
          'Could not save message.',
        );
        expect(serviceCalls, 0);

        repository.saveMessageError = null;
        await controller.retryMessage(userId);

        expect(serviceCalls, 1);
        expect(controller.state.isSending, isFalse);
        expect(
          repository.messagesFor(repository.sessions.single.id),
          hasLength(2),
        );
      },
    );

    test('loads conversation history in pages', () async {
      final now = DateTime.utc(2025, 6, 1);
      final sessions = List.generate(
        31,
        (index) => _session('Chat $index', now.add(Duration(minutes: index))),
      );
      final controller = _controller(
        MemoryChatHistoryRepository(initialSessions: sessions),
        _FakeGeminiChatService((_) async => 'unused'),
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      expect(controller.state.conversations, hasLength(30));
      expect(controller.state.hasMoreSessions, isTrue);
      await controller.loadMoreSessions();
      expect(controller.state.conversations, hasLength(31));
      expect(controller.state.hasMoreSessions, isFalse);
    });
  });
}
