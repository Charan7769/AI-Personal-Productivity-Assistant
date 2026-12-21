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
  Future<List<ChatMessage>> loadMessages(String sessionId) {
    _messageLoadCount++;
    if (_messageLoadCount == 1) {
      loadedMessageSessionIds.add(sessionId);
      return firstMessageLoad.future;
    }
    return super.loadMessages(sessionId);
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
        final controller = ChatHistoryController(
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
        final controller = ChatHistoryController(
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

    test('saves user and assistant messages to the active session', () async {
      final before = DateTime.now().toUtc();
      final repository = MemoryChatHistoryRepository();
      final controller = ChatHistoryController(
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
      final controller = ChatHistoryController(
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
        final controller = ChatHistoryController(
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
      final controller = ChatHistoryController(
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
        final controller = ChatHistoryController(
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
        final controller = ChatHistoryController(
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
      final controller = ChatHistoryController(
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
        final controller = ChatHistoryController(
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
        final reply = Completer<String>();
        final repository = MemoryChatHistoryRepository(
          initialSessions: [session],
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
        final controller = ChatHistoryController(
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
        expect(await controller.deleteConversation(session.id), isFalse);
        expect(repository.sessions.single.title, 'Keep me');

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
        final controller = ChatHistoryController(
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
        final controller = ChatHistoryController(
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
      final controller = ChatHistoryController(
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
