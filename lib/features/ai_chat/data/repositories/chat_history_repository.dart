import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/chat_message.dart';
import '../../domain/models/chat_session.dart';

abstract interface class ChatHistoryRepository {
  Future<List<ChatSession>> loadSessions({
    required String expectedUserId,
    required int offset,
    required int limit,
  });

  Future<ChatSession> createSession({
    required String expectedUserId,
    String title = 'New Chat',
  });

  Future<List<ChatMessage>> loadMessages({
    required String expectedUserId,
    required String sessionId,
  });

  Future<void> saveMessage({
    required String expectedUserId,
    required String sessionId,
    required ChatMessage message,
  });

  Future<ChatSession> renameSession({
    required String expectedUserId,
    required String sessionId,
    required String title,
  });

  Future<void> deleteSession({
    required String expectedUserId,
    required String sessionId,
  });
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
    required String expectedUserId,
    required int offset,
    required int limit,
  }) async {
    _requireUserId(expectedUserId);
    return _run('Could not load your saved conversations.', () async {
      _requireUserId(expectedUserId);
      final rows = await _client
          .from('chat_sessions')
          .select(_sessionColumns)
          .eq('user_id', expectedUserId)
          .order('updated_at', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + limit - 1);
      _requireUserId(expectedUserId);
      return rows
          .map(
            (row) => ChatSession.fromDatabase(Map<String, dynamic>.from(row)),
          )
          .toList(growable: false);
    });
  }

  @override
  Future<ChatSession> createSession({
    required String expectedUserId,
    String title = 'New Chat',
  }) async {
    _requireUserId(expectedUserId);
    return _run('Could not create a conversation. Please try again.', () async {
      _requireUserId(expectedUserId);
      final row = await _client
          .from('chat_sessions')
          .insert({'user_id': expectedUserId, 'title': title})
          .select(_sessionColumns)
          .single();
      _requireUserId(expectedUserId);
      return ChatSession.fromDatabase(row);
    });
  }

  @override
  Future<List<ChatMessage>> loadMessages({
    required String expectedUserId,
    required String sessionId,
  }) async {
    _requireUserId(expectedUserId);
    return _run('Could not load messages for this conversation.', () async {
      _requireUserId(expectedUserId);
      final rows = await _client
          .from('chat_messages')
          .select(_messageColumns)
          .eq('session_id', sessionId)
          .order('created_at', ascending: true)
          .order('id', ascending: true);
      _requireUserId(expectedUserId);
      return rows
          .map(
            (row) => ChatMessage.fromDatabase(Map<String, dynamic>.from(row)),
          )
          .toList(growable: false);
    });
  }

  @override
  Future<void> saveMessage({
    required String expectedUserId,
    required String sessionId,
    required ChatMessage message,
  }) async {
    _requireUserId(expectedUserId);
    if (message.isError) {
      throw ArgumentError.value(message, 'message', 'Cannot save an error.');
    }

    await _run(
      'Could not save this message to chat history. Please retry.',
      () async {
        _requireUserId(expectedUserId);
        await _client.from('chat_messages').upsert({
          'id': message.id,
          'session_id': sessionId,
          'role': message.isUser ? 'user' : 'assistant',
          'message': message.text,
          if (message.createdAt != null)
            'created_at': message.createdAt!.toUtc().toIso8601String(),
        }, onConflict: 'id');
        _requireUserId(expectedUserId);
      },
    );
  }

  @override
  Future<ChatSession> renameSession({
    required String expectedUserId,
    required String sessionId,
    required String title,
  }) async {
    _requireUserId(expectedUserId);
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const ChatHistoryException('A conversation title is required.');
    }

    return _run(
      'Could not rename this conversation. Please try again.',
      () async {
        _requireUserId(expectedUserId);
        final row = await _client
            .from('chat_sessions')
            .update({'title': trimmedTitle})
            .eq('id', sessionId)
            .eq('user_id', expectedUserId)
            .select(_sessionColumns)
            .single();
        _requireUserId(expectedUserId);
        return ChatSession.fromDatabase(row);
      },
    );
  }

  @override
  Future<void> deleteSession({
    required String expectedUserId,
    required String sessionId,
  }) async {
    _requireUserId(expectedUserId);
    await _run(
      'Could not delete this conversation. Please try again.',
      () async {
        _requireUserId(expectedUserId);
        await _client
            .from('chat_sessions')
            .delete()
            .eq('id', sessionId)
            .eq('user_id', expectedUserId);
        _requireUserId(expectedUserId);
      },
    );
  }

  void _requireUserId(String expectedUserId) {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const ChatHistoryException(
        'Please sign in to access chat history.',
      );
    }
    if (user.id != expectedUserId) {
      throw const ChatHistoryException(
        'Your account changed. Please reload chat history.',
      );
    }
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
