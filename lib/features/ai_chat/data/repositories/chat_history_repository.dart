import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/chat_message.dart';
import '../../domain/models/chat_session.dart';

abstract interface class ChatHistoryRepository {
  Future<List<ChatSession>> loadSessions({
    required int offset,
    required int limit,
  });

  Future<ChatSession> createSession({String title = 'New Chat'});

  Future<List<ChatMessage>> loadMessages(String sessionId);

  Future<void> saveMessage({
    required String sessionId,
    required ChatMessage message,
  });

  Future<ChatSession> renameSession({
    required String sessionId,
    required String title,
  });

  Future<void> deleteSession(String sessionId);
}

class ChatHistoryException implements Exception {
  const ChatHistoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SupabaseChatHistoryRepository implements ChatHistoryRepository {
  SupabaseChatHistoryRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  static const _sessionColumns = 'id,title,created_at,updated_at';
  static const _messageColumns = 'id,session_id,role,message,created_at';

  final SupabaseClient _client;

  @override
  Future<List<ChatSession>> loadSessions({
    required int offset,
    required int limit,
  }) async {
    final userId = _requireUserId();
    return _run('Could not load your saved conversations.', () async {
      final rows = await _client
          .from('chat_sessions')
          .select(_sessionColumns)
          .eq('user_id', userId)
          .order('updated_at', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + limit - 1);
      return rows
          .map(
            (row) => ChatSession.fromDatabase(Map<String, dynamic>.from(row)),
          )
          .toList(growable: false);
    });
  }

  @override
  Future<ChatSession> createSession({String title = 'New Chat'}) async {
    final userId = _requireUserId();
    return _run('Could not create a conversation. Please try again.', () async {
      final row = await _client
          .from('chat_sessions')
          .insert({'user_id': userId, 'title': title})
          .select(_sessionColumns)
          .single();
      return ChatSession.fromDatabase(row);
    });
  }

  @override
  Future<List<ChatMessage>> loadMessages(String sessionId) async {
    _requireUserId();
    return _run('Could not load messages for this conversation.', () async {
      final rows = await _client
          .from('chat_messages')
          .select(_messageColumns)
          .eq('session_id', sessionId)
          .order('created_at', ascending: true)
          .order('id', ascending: true);
      return rows
          .map(
            (row) => ChatMessage.fromDatabase(Map<String, dynamic>.from(row)),
          )
          .toList(growable: false);
    });
  }

  @override
  Future<void> saveMessage({
    required String sessionId,
    required ChatMessage message,
  }) async {
    _requireUserId();
    if (message.isError) {
      throw ArgumentError.value(message, 'message', 'Cannot save an error.');
    }

    await _run(
      'Could not save this message to chat history. Please retry.',
      () async {
        await _client.from('chat_messages').upsert({
          'id': message.id,
          'session_id': sessionId,
          'role': message.isUser ? 'user' : 'assistant',
          'message': message.text,
          if (message.createdAt != null)
            'created_at': message.createdAt!.toUtc().toIso8601String(),
        }, onConflict: 'id');
      },
    );
  }

  @override
  Future<ChatSession> renameSession({
    required String sessionId,
    required String title,
  }) async {
    final userId = _requireUserId();
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const ChatHistoryException('A conversation title is required.');
    }

    return _run(
      'Could not rename this conversation. Please try again.',
      () async {
        final row = await _client
            .from('chat_sessions')
            .update({'title': trimmedTitle})
            .eq('id', sessionId)
            .eq('user_id', userId)
            .select(_sessionColumns)
            .single();
        return ChatSession.fromDatabase(row);
      },
    );
  }

  @override
  Future<void> deleteSession(String sessionId) async {
    final userId = _requireUserId();
    await _run(
      'Could not delete this conversation. Please try again.',
      () async {
        await _client
            .from('chat_sessions')
            .delete()
            .eq('id', sessionId)
            .eq('user_id', userId);
      },
    );
  }

  String _requireUserId() {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const ChatHistoryException('Please sign in to use chat history.');
    }
    return user.id;
  }

  Future<T> _run<T>(
    String failureMessage,
    Future<T> Function() operation,
  ) async {
    try {
      return await operation();
    } on PostgrestException {
      throw ChatHistoryException(failureMessage);
    } on AuthException {
      throw const ChatHistoryException(
        'Your session has expired. Please sign in again.',
      );
    } on http.ClientException {
      throw const ChatHistoryException(
        'Could not reach chat history. Check your connection and try again.',
      );
    } on TimeoutException {
      throw const ChatHistoryException(
        'Chat history took too long to respond. Please try again.',
      );
    } on FormatException {
      throw const ChatHistoryException(
        'Chat history returned an invalid record.',
      );
    }
  }
}
