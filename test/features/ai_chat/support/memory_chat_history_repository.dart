import 'package:ai_personal_productivity_assistant/features/ai_chat/data/repositories/chat_history_repository.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_message.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_session.dart';

class MemoryChatHistoryRepository implements ChatHistoryRepository {
  MemoryChatHistoryRepository({
    List<ChatSession> initialSessions = const [],
    Map<String, List<ChatMessage>> initialMessages = const {},
  }) : _sessions = [...initialSessions],
       _messages = {
         for (final entry in initialMessages.entries)
           entry.key: [...entry.value],
       };

  final List<ChatSession> _sessions;
  final Map<String, List<ChatMessage>> _messages;
  final List<({String expectedUserId, String sessionId, ChatMessage message})>
  savedMessages = [];
  final List<String> loadedMessageSessionIds = [];

  Object? loadSessionsError;
  Object? createSessionError;
  Object? loadMessagesError;
  Object? saveMessageError;
  Object? renameSessionError;
  Object? deleteSessionError;
  int createCount = 0;

  List<ChatSession> get sessions => List.unmodifiable(_sessions);

  List<ChatMessage> messagesFor(String sessionId) =>
      List.unmodifiable(_messages[sessionId] ?? const []);

  @override
  Future<List<ChatSession>> loadSessions({
    required String expectedUserId,
    required int offset,
    required int limit,
  }) async {
    if (loadSessionsError case final error?) throw error;
    final sorted = [..._sessions]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (offset >= sorted.length) return const [];
    final requestedEnd = offset + limit;
    final end = requestedEnd < sorted.length ? requestedEnd : sorted.length;
    return sorted.sublist(offset, end);
  }

  @override
  Future<ChatSession> createSession({
    required String expectedUserId,
    String title = 'New Chat',
  }) async {
    if (createSessionError case final error?) throw error;
    createCount++;
    final now = DateTime.now().toUtc();
    final session = ChatSession(
      id: ChatMessage.generateId(),
      title: title,
      createdAt: now,
      updatedAt: now,
    );
    _sessions.add(session);
    _messages[session.id] = [];
    return session;
  }

  @override
  Future<List<ChatMessage>> loadMessages({
    required String expectedUserId,
    required String sessionId,
  }) async {
    loadedMessageSessionIds.add(sessionId);
    if (loadMessagesError case final error?) throw error;
    final messages = [...?_messages[sessionId]]
      ..sort((a, b) {
        final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final byTime = aTime.compareTo(bTime);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    return List.unmodifiable(messages);
  }

  @override
  Future<void> saveMessage({
    required String expectedUserId,
    required String sessionId,
    required ChatMessage message,
  }) async {
    if (saveMessageError case final error?) throw error;
    final messages = _messages.putIfAbsent(sessionId, () => []);
    final existingIndex = messages.indexWhere((item) => item.id == message.id);
    if (existingIndex == -1) {
      messages.add(message);
    } else {
      messages[existingIndex] = message;
    }
    savedMessages.add((
      expectedUserId: expectedUserId,
      sessionId: sessionId,
      message: message,
    ));
  }

  @override
  Future<ChatSession> renameSession({
    required String expectedUserId,
    required String sessionId,
    required String title,
  }) async {
    if (renameSessionError case final error?) throw error;
    final index = _sessions.indexWhere((session) => session.id == sessionId);
    if (index == -1) throw StateError('Session not found.');
    final renamed = _sessions[index].copyWith(title: title.trim());
    _sessions[index] = renamed;
    return renamed;
  }

  @override
  Future<void> deleteSession({
    required String expectedUserId,
    required String sessionId,
  }) async {
    if (deleteSessionError case final error?) throw error;
    _sessions.removeWhere((session) => session.id == sessionId);
    _messages.remove(sessionId);
  }
}
