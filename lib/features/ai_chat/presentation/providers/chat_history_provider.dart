import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/data/repositories/auth_repository.dart';
import '../../data/repositories/chat_history_repository.dart';
import '../../domain/models/chat_message.dart';
import '../../domain/models/chat_session.dart';
import '../../data/services/gemini_service.dart';
import 'gemini_provider.dart';

const _pageSize = 30;

typedef _ChatRequestContext = ({
  String userId,
  String? sessionId,
  int userGeneration,
  int requestGeneration,
  String userMessageId,
});

final chatHistoryRepositoryProvider =
    Provider.family<ChatHistoryRepository, String>((ref, _) {
      return SupabaseChatHistoryRepository();
    });

final chatHistoryControllerProvider = StateNotifierProvider.autoDispose
    .family<ChatHistoryController, ChatHistoryState, String>((ref, userId) {
      final controller = ChatHistoryController(
        ref.read(chatHistoryRepositoryProvider(userId)),
        ref.read(geminiServiceProvider),
        userId: userId,
      );
      ref.listen(authStateProvider, (_, next) {
        controller.handleAuthenticationUserChange(next.valueOrNull?.uid);
      });
      ref.onDispose(controller.invalidatePendingRequests);
      unawaited(controller.initialize());
      return controller;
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
  ChatHistoryController(this._repository, this._gemini, {required this._userId})
    : super(const ChatHistoryState());

  final String _userId;
  final ChatHistoryRepository _repository;
  final GeminiChatService _gemini;

  Future<void>? _initialization;
  int _selectionGeneration = 0;
  int _requestGeneration = 0;
  int _userGeneration = 0;
  int? _creatingSessionGeneration;
  bool _identityInvalidated = false;

  void handleAuthenticationUserChange(String? nextUserId) {
    if (nextUserId != _userId) {
      invalidateForAuthenticationChange();
      return;
    }

    if (!_identityInvalidated) return;
    _identityInvalidated = false;
    _userGeneration++;
    _selectionGeneration++;
    _requestGeneration++;
    _initialization = null;
    _creatingSessionGeneration = null;
    state = const ChatHistoryState();
    unawaited(initialize());
  }

  void invalidateForAuthenticationChange() {
    if (_identityInvalidated) return;
    _identityInvalidated = true;
    invalidatePendingRequests();
    _userGeneration++;
    _initialization = null;
    _creatingSessionGeneration = null;
    if (mounted) state = const ChatHistoryState();
  }

  void invalidatePendingRequests() {
    _requestGeneration++;
    _selectionGeneration++;
    _initialization = null;
  }

  bool _isCurrentUserGeneration(int generation) =>
      mounted && !_identityInvalidated && generation == _userGeneration;

  bool _isCurrentOperation({
    required int userGeneration,
    required int selectionGeneration,
  }) =>
      _isCurrentUserGeneration(userGeneration) &&
      selectionGeneration == _selectionGeneration;

  bool _isCurrentRequest(_ChatRequestContext context) =>
      _isCurrentUserGeneration(context.userGeneration) &&
      context.userId == _userId &&
      context.requestGeneration == _requestGeneration &&
      state.activeRequestId == context.userMessageId &&
      (context.sessionId == null ||
          state.activeSession?.id == context.sessionId);

  Future<void> initialize({bool force = false}) {
    if (_identityInvalidated) return Future<void>.value();
    if (force) {
      invalidatePendingRequests();
      _initialization = null;
      state = const ChatHistoryState();
    }
    return _initialization ??= _initialize(
      _userGeneration,
      _selectionGeneration,
    );
  }

  Future<void> _initialize(int userGeneration, int selectionGeneration) async {
    if (kDebugMode) {
      debugPrint('[ChatHistory] initialization started');
    }
    try {
      final conversations = await _repository.loadSessions(
        expectedUserId: _userId,
        offset: 0,
        limit: _pageSize,
      );
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return;
      }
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
          : await _repository.loadMessages(
              expectedUserId: _userId,
              sessionId: conversations.first.id,
            );
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return;
      }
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
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return;
      }
      if (kDebugMode) {
        debugPrint(
          '[ChatHistory] initialization failed; type=${error.runtimeType}',
        );
      }
      state = state.copyWith(historyError: error.message);
    } finally {
      if (_isCurrentOperation(
            userGeneration: userGeneration,
            selectionGeneration: selectionGeneration,
          ) &&
          state.isInitializing) {
        state = state.copyWith(isInitializing: false);
      }
    }
  }

  Future<void> retryHistoryLoad() async {
    if (_identityInvalidated) return;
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
    if (_identityInvalidated || state.isLoadingSessions) return;
    final userGeneration = _userGeneration;
    final selectionGeneration = _selectionGeneration;
    state = state.copyWith(isLoadingSessions: true, clearHistoryError: true);
    try {
      final conversations = await _repository.loadSessions(
        expectedUserId: _userId,
        offset: 0,
        limit: _pageSize,
      );
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return;
      }
      state = state.copyWith(
        conversations: conversations,
        hasMoreSessions: conversations.length == _pageSize,
        nextSessionsOffset: conversations.length,
      );
    } on ChatHistoryException catch (error) {
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return;
      }
      state = state.copyWith(historyError: error.message);
    } finally {
      if (_isCurrentOperation(
            userGeneration: userGeneration,
            selectionGeneration: selectionGeneration,
          ) &&
          state.isLoadingSessions) {
        state = state.copyWith(isLoadingSessions: false);
      }
    }
  }

  Future<void> loadMoreSessions() async {
    if (_identityInvalidated ||
        !state.hasMoreSessions ||
        state.isLoadingMoreSessions) {
      return;
    }
    final userGeneration = _userGeneration;
    final selectionGeneration = _selectionGeneration;
    final offset = state.nextSessionsOffset;
    state = state.copyWith(
      isLoadingMoreSessions: true,
      clearHistoryError: true,
    );
    try {
      final nextPage = await _repository.loadSessions(
        expectedUserId: _userId,
        offset: offset,
        limit: _pageSize,
      );
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return;
      }
      state = state.copyWith(
        conversations: [...state.conversations, ...nextPage],
        hasMoreSessions: nextPage.length == _pageSize,
        nextSessionsOffset: offset + nextPage.length,
      );
    } on ChatHistoryException catch (error) {
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return;
      }
      state = state.copyWith(historyError: error.message);
    } finally {
      if (_isCurrentOperation(
            userGeneration: userGeneration,
            selectionGeneration: selectionGeneration,
          ) &&
          state.isLoadingMoreSessions) {
        state = state.copyWith(isLoadingMoreSessions: false);
      }
    }
  }

  Future<bool> createNewConversation() async {
    if (_identityInvalidated ||
        state.isSending ||
        state.isInitializing ||
        state.isLoadingMessages ||
        _creatingSessionGeneration != null) {
      return false;
    }
    final userGeneration = _userGeneration;
    final selectionGeneration = _selectionGeneration;
    _creatingSessionGeneration = userGeneration;
    state = state.copyWith(clearHistoryError: true);
    try {
      final session = await _repository.createSession(expectedUserId: _userId);
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return false;
      }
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
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return false;
      }
      state = state.copyWith(historyError: error.message);
      return false;
    } finally {
      if (_creatingSessionGeneration == userGeneration) {
        _creatingSessionGeneration = null;
      }
    }
  }

  Future<bool> openConversation(String sessionId) async {
    if (_identityInvalidated ||
        state.isSending ||
        state.isInitializing ||
        state.isLoadingMessages) {
      return false;
    }
    final session = _findSession(sessionId);
    if (session == null) return false;
    if (state.activeSession?.id == sessionId) return true;

    final userGeneration = _userGeneration;
    final selectionGeneration = ++_selectionGeneration;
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
      final messages = await _repository.loadMessages(
        expectedUserId: _userId,
        sessionId: sessionId,
      );
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return false;
      }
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
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return false;
      }
      if (kDebugMode) {
        debugPrint(
          '[ChatHistory] conversation load failed; type=${error.runtimeType}',
        );
      }
      state = state.copyWith(historyError: error.message);
      return false;
    } finally {
      if (_isCurrentOperation(
            userGeneration: userGeneration,
            selectionGeneration: selectionGeneration,
          ) &&
          state.isLoadingMessages) {
        state = state.copyWith(isLoadingMessages: false);
      }
    }
  }

  Future<bool> renameConversation({
    required String sessionId,
    required String title,
  }) async {
    if (_identityInvalidated ||
        state.isSending ||
        state.isInitializing ||
        state.isLoadingMessages) {
      return false;
    }
    if (title.trim().isEmpty) {
      state = state.copyWith(historyError: 'A conversation title is required.');
      return false;
    }

    final userGeneration = _userGeneration;
    final selectionGeneration = _selectionGeneration;
    try {
      final renamed = await _repository.renameSession(
        expectedUserId: _userId,
        sessionId: sessionId,
        title: title,
      );
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return false;
      }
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
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return false;
      }
      state = state.copyWith(historyError: error.message);
      return false;
    }
  }

  Future<bool> deleteConversation(String sessionId) async {
    if (_identityInvalidated ||
        state.isSending ||
        state.isInitializing ||
        state.isLoadingMessages) {
      return false;
    }
    final userGeneration = _userGeneration;
    final selectionGeneration = _selectionGeneration;
    try {
      await _repository.deleteSession(
        expectedUserId: _userId,
        sessionId: sessionId,
      );
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return false;
      }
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
          final messages = await _repository.loadMessages(
            expectedUserId: _userId,
            sessionId: nextSession.id,
          );
          if (!_isCurrentOperation(
            userGeneration: userGeneration,
            selectionGeneration: selectionGeneration,
          )) {
            return false;
          }
          state = state.copyWith(
            activeSession: nextSession,
            messages: messages,
            isLoadingMessages: false,
            clearHistoryError: true,
          );
        } on ChatHistoryException catch (error) {
          if (!_isCurrentOperation(
            userGeneration: userGeneration,
            selectionGeneration: selectionGeneration,
          )) {
            return false;
          }
          state = state.copyWith(
            clearActiveSession: true,
            isLoadingMessages: false,
            historyError: error.message,
          );
        }
      }
      return true;
    } on ChatHistoryException catch (error) {
      if (!_isCurrentOperation(
        userGeneration: userGeneration,
        selectionGeneration: selectionGeneration,
      )) {
        return false;
      }
      state = state.copyWith(historyError: error.message);
      return false;
    }
  }

  Future<void> sendMessage(String text) async {
    final trimmedText = text.trim();
    if (_identityInvalidated ||
        trimmedText.isEmpty ||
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
    final requestGeneration = ++_requestGeneration;
    state = state.copyWith(
      messages: [...state.messages, userMessage],
      activeRequestId: userMessage.id,
      isRetrying: false,
      clearHistoryError: true,
    );
    await _requestReply(
      userMessage,
      ChatMessage.generateId(),
      requestGeneration: requestGeneration,
    );
  }

  Future<void> retryMessage(String userMessageId) async {
    if (_identityInvalidated || state.isSending) return;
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

    final requestGeneration = ++_requestGeneration;
    state = state.copyWith(
      activeRequestId: userMessageId,
      isRetrying: true,
      clearHistoryError: true,
    );
    await _requestReply(
      userMessages.first,
      failedReply.first.retryResponseId!,
      requestGeneration: requestGeneration,
    );
  }

  Future<void> _requestReply(
    ChatMessage userMessage,
    String responseMessageId, {
    required int requestGeneration,
  }) async {
    var context = (
      userId: _userId,
      sessionId: state.activeSession?.id,
      userGeneration: _userGeneration,
      requestGeneration: requestGeneration,
      userMessageId: userMessage.id,
    );
    try {
      var session = state.activeSession;
      if (session == null) {
        if (!_isCurrentRequest(context)) return;
        session = await _repository.createSession(
          expectedUserId: context.userId,
        );
        if (!_isCurrentRequest(context)) return;
        context = (
          userId: context.userId,
          sessionId: session.id,
          userGeneration: context.userGeneration,
          requestGeneration: context.requestGeneration,
          userMessageId: context.userMessageId,
        );
        state = state.copyWith(
          activeSession: session,
          conversations: [
            session,
            ...state.conversations.where((item) => item.id != session!.id),
          ],
        );
      }

      if (!_isCurrentRequest(context)) return;
      await _repository.saveMessage(
        expectedUserId: context.userId,
        sessionId: session.id,
        message: userMessage,
      );
      if (!_isCurrentRequest(context)) return;
      _updateSessionActivity(session.id);

      final reply = await _gemini.sendMessage(userMessage.text);
      if (!_isCurrentRequest(context)) return;
      final assistantMessage = ChatMessage(
        id: responseMessageId,
        text: reply,
        isUser: false,
        createdAt: DateTime.now().toUtc(),
      );
      if (!_isCurrentRequest(context)) return;
      await _repository.saveMessage(
        expectedUserId: context.userId,
        sessionId: session.id,
        message: assistantMessage,
      );
      if (!_isCurrentRequest(context)) return;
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
      _recordFailure(context, responseMessageId, error.message);
    } on ChatHistoryException catch (error) {
      _recordFailure(context, responseMessageId, error.message);
    } finally {
      if (_isCurrentRequest(context)) {
        state = state.copyWith(clearActiveRequest: true, isRetrying: false);
      }
    }
  }

  void _recordFailure(
    _ChatRequestContext context,
    String responseMessageId,
    String message,
  ) {
    if (!_isCurrentRequest(context)) return;
    state = state.copyWith(
      messages: [
        ...state.messages.where(
          (item) => item.retryMessageId != context.userMessageId,
        ),
        ChatMessage(
          id: responseMessageId,
          text: message,
          isUser: false,
          isError: true,
          retryMessageId: context.userMessageId,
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
