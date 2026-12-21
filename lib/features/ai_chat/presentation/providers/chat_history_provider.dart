import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/chat_history_repository.dart';
import '../../domain/models/chat_message.dart';
import '../../domain/models/chat_session.dart';
import '../../data/services/gemini_service.dart';
import 'gemini_provider.dart';

const _pageSize = 30;

final chatHistoryRepositoryProvider = Provider<ChatHistoryRepository>((ref) {
  return SupabaseChatHistoryRepository();
});

final chatHistoryControllerProvider =
    StateNotifierProvider<ChatHistoryController, ChatHistoryState>((ref) {
      return ChatHistoryController(
        ref.read(chatHistoryRepositoryProvider),
        ref.read(geminiServiceProvider),
      );
    });

class ChatHistoryState {
  const ChatHistoryState({
    this.conversations = const [],
    this.messages = const [],
    this.activeSession,
    this.activeRequestId,
    this.isInitializing = true,
    this.isLoadingSessions = false,
    this.isLoadingMoreSessions = false,
    this.isLoadingMessages = false,
    this.hasMoreSessions = false,
    this.nextSessionsOffset = 0,
    this.isRetrying = false,
    this.historyError,
    this.failedSessionId,
  });

  final List<ChatSession> conversations;
  final List<ChatMessage> messages;
  final ChatSession? activeSession;
  final String? activeRequestId;
  final bool isInitializing;
  final bool isLoadingSessions;
  final bool isLoadingMoreSessions;
  final bool isLoadingMessages;
  final bool hasMoreSessions;
  final int nextSessionsOffset;
  final bool isRetrying;
  final String? historyError;
  final String? failedSessionId;

  bool get isSending => activeRequestId != null;

  ChatHistoryState copyWith({
    List<ChatSession>? conversations,
    List<ChatMessage>? messages,
    ChatSession? activeSession,
    bool clearActiveSession = false,
    String? activeRequestId,
    bool clearActiveRequest = false,
    bool? isInitializing,
    bool? isLoadingSessions,
    bool? isLoadingMoreSessions,
    bool? isLoadingMessages,
    bool? hasMoreSessions,
    int? nextSessionsOffset,
    bool? isRetrying,
    String? historyError,
    bool clearHistoryError = false,
    String? failedSessionId,
    bool clearFailedSession = false,
  }) {
    return ChatHistoryState(
      conversations: conversations ?? this.conversations,
      messages: messages ?? this.messages,
      activeSession: clearActiveSession
          ? null
          : activeSession ?? this.activeSession,
      activeRequestId: clearActiveRequest
          ? null
          : activeRequestId ?? this.activeRequestId,
      isInitializing: isInitializing ?? this.isInitializing,
      isLoadingSessions: isLoadingSessions ?? this.isLoadingSessions,
      isLoadingMoreSessions:
          isLoadingMoreSessions ?? this.isLoadingMoreSessions,
      isLoadingMessages: isLoadingMessages ?? this.isLoadingMessages,
      hasMoreSessions: hasMoreSessions ?? this.hasMoreSessions,
      nextSessionsOffset: nextSessionsOffset ?? this.nextSessionsOffset,
      isRetrying: isRetrying ?? this.isRetrying,
      historyError: clearHistoryError
          ? null
          : historyError ?? this.historyError,
      failedSessionId: clearFailedSession
          ? null
          : failedSessionId ?? this.failedSessionId,
    );
  }
}

class ChatHistoryController extends StateNotifier<ChatHistoryState> {
  ChatHistoryController(this._repository, this._gemini)
    : super(const ChatHistoryState());

  final ChatHistoryRepository _repository;
  final GeminiChatService _gemini;

  Future<void>? _initialization;
  int _selectionGeneration = 0;
  bool _isCreatingSession = false;

  Future<void> initialize({bool force = false}) {
    if (force) {
      _selectionGeneration++;
      _initialization = null;
      state = const ChatHistoryState();
    }
    return _initialization ??= _initialize(_selectionGeneration);
  }

  Future<void> _initialize(int generation) async {
    if (kDebugMode) {
      debugPrint('[ChatHistory] initialization started');
    }
    try {
      final conversations = await _repository.loadSessions(
        offset: 0,
        limit: _pageSize,
      );
      if (!mounted || generation != _selectionGeneration) return;
      if (kDebugMode) {
        debugPrint(
          '[ChatHistory] sessions loaded; count=${conversations.length}',
        );
      }
      state = state.copyWith(
        conversations: conversations,
        hasMoreSessions: conversations.length == _pageSize,
        nextSessionsOffset: conversations.length,
        failedSessionId: conversations.isEmpty ? null : conversations.first.id,
        clearFailedSession: conversations.isEmpty,
      );
      final messages = conversations.isEmpty
          ? const <ChatMessage>[]
          : await _repository.loadMessages(conversations.first.id);
      if (!mounted || generation != _selectionGeneration) return;
      if (kDebugMode && conversations.isNotEmpty) {
        debugPrint('[ChatHistory] messages loaded; count=${messages.length}');
      }

      state = state.copyWith(
        conversations: conversations,
        messages: messages,
        activeSession: conversations.isEmpty ? null : conversations.first,
        clearActiveSession: conversations.isEmpty,
        isInitializing: false,
        hasMoreSessions: conversations.length == _pageSize,
        nextSessionsOffset: conversations.length,
        clearHistoryError: true,
        clearFailedSession: true,
      );
    } on ChatHistoryException catch (error) {
      if (!mounted || generation != _selectionGeneration) return;
      if (kDebugMode) {
        debugPrint(
          '[ChatHistory] initialization failed; type=${error.runtimeType}',
        );
      }
      state = state.copyWith(historyError: error.message);
    } finally {
      if (mounted &&
          generation == _selectionGeneration &&
          state.isInitializing) {
        state = state.copyWith(isInitializing: false);
      }
    }
  }

  Future<void> retryHistoryLoad() async {
    final failedSessionId = state.failedSessionId;
    if (failedSessionId != null) {
      await openConversation(failedSessionId);
      return;
    }

    if (state.isInitializing) return;
    _initialization = null;
    state = state.copyWith(
      isInitializing: true,
      clearHistoryError: true,
      clearFailedSession: true,
    );
    await initialize();
  }

  Future<void> refreshSessions() async {
    if (state.isLoadingSessions) return;
    state = state.copyWith(isLoadingSessions: true, clearHistoryError: true);
    try {
      final conversations = await _repository.loadSessions(
        offset: 0,
        limit: _pageSize,
      );
      if (!mounted) return;
      state = state.copyWith(
        conversations: conversations,
        hasMoreSessions: conversations.length == _pageSize,
        nextSessionsOffset: conversations.length,
      );
    } on ChatHistoryException catch (error) {
      if (!mounted) return;
      state = state.copyWith(historyError: error.message);
    } finally {
      if (mounted && state.isLoadingSessions) {
        state = state.copyWith(isLoadingSessions: false);
      }
    }
  }

  Future<void> loadMoreSessions() async {
    if (!state.hasMoreSessions || state.isLoadingMoreSessions) return;
    state = state.copyWith(
      isLoadingMoreSessions: true,
      clearHistoryError: true,
    );
    try {
      final nextPage = await _repository.loadSessions(
        offset: state.nextSessionsOffset,
        limit: _pageSize,
      );
      if (!mounted) return;
      state = state.copyWith(
        conversations: [...state.conversations, ...nextPage],
        hasMoreSessions: nextPage.length == _pageSize,
        nextSessionsOffset: state.nextSessionsOffset + nextPage.length,
      );
    } on ChatHistoryException catch (error) {
      if (!mounted) return;
      state = state.copyWith(historyError: error.message);
    } finally {
      if (mounted && state.isLoadingMoreSessions) {
        state = state.copyWith(isLoadingMoreSessions: false);
      }
    }
  }

  Future<bool> createNewConversation() async {
    if (state.isSending ||
        state.isInitializing ||
        state.isLoadingMessages ||
        _isCreatingSession) {
      return false;
    }
    _isCreatingSession = true;
    state = state.copyWith(clearHistoryError: true);
    try {
      final session = await _repository.createSession();
      if (!mounted) return false;
      state = state.copyWith(
        conversations: [
          session,
          ...state.conversations.where((item) => item.id != session.id),
        ],
        messages: const [],
        activeSession: session,
        clearHistoryError: true,
        hasMoreSessions:
            state.hasMoreSessions || state.conversations.length >= _pageSize,
        nextSessionsOffset: state.nextSessionsOffset + 1,
      );
      return true;
    } on ChatHistoryException catch (error) {
      if (!mounted) return false;
      state = state.copyWith(historyError: error.message);
      return false;
    } finally {
      _isCreatingSession = false;
    }
  }

  Future<bool> openConversation(String sessionId) async {
    if (state.isSending || state.isInitializing || state.isLoadingMessages) {
      return false;
    }
    final session = _findSession(sessionId);
    if (session == null) return false;
    if (state.activeSession?.id == sessionId) return true;

    final generation = ++_selectionGeneration;
    if (kDebugMode) {
      debugPrint(
        '[ChatHistory] opening conversation; sessionFound=true; '
        'sessionIdPresent=${sessionId.isNotEmpty}',
      );
    }
    state = state.copyWith(
      isLoadingMessages: true,
      clearHistoryError: true,
      failedSessionId: sessionId,
    );
    try {
      final messages = await _repository.loadMessages(sessionId);
      if (!mounted || generation != _selectionGeneration) return false;
      if (kDebugMode) {
        debugPrint(
          '[ChatHistory] conversation opened; messageCount=${messages.length}',
        );
      }
      state = state.copyWith(
        activeSession: session,
        messages: messages,
        isLoadingMessages: false,
        clearHistoryError: true,
        clearFailedSession: true,
      );
      return true;
    } on ChatHistoryException catch (error) {
      if (!mounted || generation != _selectionGeneration) return false;
      if (kDebugMode) {
        debugPrint(
          '[ChatHistory] conversation load failed; type=${error.runtimeType}',
        );
      }
      state = state.copyWith(historyError: error.message);
      return false;
    } finally {
      if (mounted &&
          generation == _selectionGeneration &&
          state.isLoadingMessages) {
        state = state.copyWith(isLoadingMessages: false);
      }
    }
  }

  Future<bool> renameConversation({
    required String sessionId,
    required String title,
  }) async {
    if (state.isSending || state.isInitializing || state.isLoadingMessages) {
      return false;
    }
    if (title.trim().isEmpty) {
      state = state.copyWith(historyError: 'A conversation title is required.');
      return false;
    }

    try {
      final renamed = await _repository.renameSession(
        sessionId: sessionId,
        title: title,
      );
      if (!mounted) return false;
      state = state.copyWith(
        conversations: [
          for (final item in state.conversations)
            if (item.id == sessionId) renamed else item,
        ],
        activeSession: state.activeSession?.id == sessionId
            ? renamed
            : state.activeSession,
        clearHistoryError: true,
      );
      return true;
    } on ChatHistoryException catch (error) {
      if (!mounted) return false;
      state = state.copyWith(historyError: error.message);
      return false;
    }
  }

  Future<bool> deleteConversation(String sessionId) async {
    if (state.isSending || state.isInitializing || state.isLoadingMessages) {
      return false;
    }
    try {
      await _repository.deleteSession(sessionId);
      if (!mounted) return false;
      final deletingActive = state.activeSession?.id == sessionId;
      final sessionWasLoaded = state.conversations.any(
        (item) => item.id == sessionId,
      );
      final remainingSessions = state.conversations
          .where((item) => item.id != sessionId)
          .toList(growable: false);

      state = state.copyWith(
        conversations: remainingSessions,
        messages: deletingActive ? const [] : state.messages,
        clearActiveSession: deletingActive && remainingSessions.isEmpty,
        nextSessionsOffset: sessionWasLoaded
            ? state.nextSessionsOffset > 0
                  ? state.nextSessionsOffset - 1
                  : 0
            : state.nextSessionsOffset,
        clearHistoryError: true,
      );

      if (deletingActive && remainingSessions.isNotEmpty) {
        final nextSession = remainingSessions.first;
        state = state.copyWith(isLoadingMessages: true);
        try {
          final messages = await _repository.loadMessages(nextSession.id);
          if (!mounted) return false;
          state = state.copyWith(
            activeSession: nextSession,
            messages: messages,
            isLoadingMessages: false,
            clearHistoryError: true,
          );
        } on ChatHistoryException catch (error) {
          if (!mounted) return false;
          state = state.copyWith(
            clearActiveSession: true,
            isLoadingMessages: false,
            historyError: error.message,
          );
        }
      }
      return true;
    } on ChatHistoryException catch (error) {
      if (!mounted) return false;
      state = state.copyWith(historyError: error.message);
      return false;
    }
  }

  Future<void> sendMessage(String text) async {
    final trimmedText = text.trim();
    if (trimmedText.isEmpty ||
        state.isSending ||
        state.isInitializing ||
        state.isLoadingMessages) {
      return;
    }

    final userMessage = ChatMessage(
      id: ChatMessage.generateId(),
      text: trimmedText,
      isUser: true,
      createdAt: DateTime.now().toUtc(),
    );
    state = state.copyWith(
      messages: [...state.messages, userMessage],
      activeRequestId: userMessage.id,
      isRetrying: false,
      clearHistoryError: true,
    );
    await _requestReply(userMessage, ChatMessage.generateId());
  }

  Future<void> retryMessage(String userMessageId) async {
    if (state.isSending) return;
    final userMessages = state.messages.where(
      (message) => message.id == userMessageId && message.isUser,
    );
    final failedReply = state.messages.where(
      (message) =>
          message.isError &&
          message.retryMessageId == userMessageId &&
          message.retryResponseId != null,
    );
    if (userMessages.isEmpty || failedReply.isEmpty) return;

    state = state.copyWith(
      activeRequestId: userMessageId,
      isRetrying: true,
      clearHistoryError: true,
    );
    await _requestReply(userMessages.first, failedReply.first.retryResponseId!);
  }

  Future<void> _requestReply(
    ChatMessage userMessage,
    String responseMessageId,
  ) async {
    try {
      var session = state.activeSession;
      if (session == null) {
        session = await _repository.createSession();
        if (!mounted) return;
        state = state.copyWith(
          activeSession: session,
          conversations: [
            session,
            ...state.conversations.where((item) => item.id != session!.id),
          ],
        );
      }

      await _repository.saveMessage(
        sessionId: session.id,
        message: userMessage,
      );
      if (!mounted) return;
      _updateSessionActivity(session.id);

      final reply = await _gemini.sendMessage(userMessage.text);
      final assistantMessage = ChatMessage(
        id: responseMessageId,
        text: reply,
        isUser: false,
        createdAt: DateTime.now().toUtc(),
      );
      await _repository.saveMessage(
        sessionId: session.id,
        message: assistantMessage,
      );
      if (!mounted) return;
      _updateSessionActivity(session.id);
      state = state.copyWith(
        messages: [
          ...state.messages.where(
            (message) => message.retryMessageId != userMessage.id,
          ),
          assistantMessage,
        ],
      );
    } on GeminiServiceException catch (error) {
      _recordFailure(userMessage.id, responseMessageId, error.message);
    } on ChatHistoryException catch (error) {
      _recordFailure(userMessage.id, responseMessageId, error.message);
    } finally {
      if (mounted && state.activeRequestId == userMessage.id) {
        state = state.copyWith(clearActiveRequest: true, isRetrying: false);
      }
    }
  }

  void _recordFailure(
    String userMessageId,
    String responseMessageId,
    String message,
  ) {
    if (!mounted) return;
    state = state.copyWith(
      messages: [
        ...state.messages.where((item) => item.retryMessageId != userMessageId),
        ChatMessage(
          id: responseMessageId,
          text: message,
          isUser: false,
          isError: true,
          retryMessageId: userMessageId,
          retryResponseId: responseMessageId,
          createdAt: DateTime.now().toUtc(),
        ),
      ],
    );
  }

  ChatSession? _findSession(String sessionId) {
    for (final session in state.conversations) {
      if (session.id == sessionId) return session;
    }
    return null;
  }

  void _updateSessionActivity(String sessionId) {
    final activity = DateTime.now().toUtc();
    final conversations = [
      for (final session in state.conversations)
        if (session.id == sessionId)
          session.copyWith(updatedAt: activity)
        else
          session,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final activeSession = state.activeSession?.id == sessionId
        ? state.activeSession!.copyWith(updatedAt: activity)
        : state.activeSession;
    state = state.copyWith(
      conversations: conversations,
      activeSession: activeSession,
    );
  }
}
