import 'dart:convert';

import 'package:ai_personal_productivity_assistant/features/ai_chat/data/repositories/chat_history_repository.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/domain/models/chat_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _userId = '00000000-0000-4000-8000-000000000001';
const _sessionId = '00000000-0000-4000-8000-000000000002';
const _userMessageId = '00000000-0000-4000-8000-000000000003';
const _assistantMessageId = '00000000-0000-4000-8000-000000000004';
const _createdAt = '2025-01-02T03:04:05.000Z';
const _updatedAt = '2025-01-02T03:05:05.000Z';

http.Response _jsonResponse(Object body, {int statusCode = 200}) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}

class _Harness {
  _Harness(Future<http.Response> Function(http.Request) handler) {
    transport = MockClient((request) async {
      final response = await handler(request);
      return http.Response.bytes(
        response.bodyBytes,
        response.statusCode,
        request: request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    });
    client = SupabaseClient(
      'https://supabase.test',
      'test-anon-key',
      httpClient: transport,
    );
    repository = SupabaseChatHistoryRepository(client: client);
  }

  late final MockClient transport;
  late final SupabaseClient client;
  late final SupabaseChatHistoryRepository repository;

  Future<void> signIn() async {
    await client.auth.signInWithPassword(
      email: 'history@example.test',
      password: 'test-password',
    );
  }

  Future<void> dispose() async {
    await client.dispose();
    transport.close();
  }
}

void main() {
  group('SupabaseChatHistoryRepository', () {
    test('requires an authenticated Supabase session', () async {
      var requested = false;
      final transport = MockClient((_) async {
        requested = true;
        return _jsonResponse({});
      });
      final client = SupabaseClient(
        'https://supabase.test',
        'test-anon-key',
        httpClient: transport,
      );
      addTearDown(() async {
        await client.dispose();
        transport.close();
      });

      await expectLater(
        SupabaseChatHistoryRepository(
          client: client,
        ).loadSessions(expectedUserId: _userId, offset: 0, limit: 30),
        throwsA(
          isA<ChatHistoryException>().having(
            (error) => error.message,
            'message',
            contains('sign in'),
          ),
        ),
      );
      expect(requested, isFalse);
    });

    test(
      'filters session queries by the authenticated user and pages results',
      () async {
        final requests = <http.Request>[];
        final harness = _Harness((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/auth/v1/token')) {
            final expiry =
                DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 3600;
            final payload = base64Url
                .encode(utf8.encode(jsonEncode({'exp': expiry})))
                .replaceAll('=', '');
            return _jsonResponse({
              'access_token': 'header.$payload.signature',
              'token_type': 'bearer',
              'expires_in': 3600,
              'refresh_token': 'test-refresh-token',
              'user': {
                'id': _userId,
                'aud': 'authenticated',
                'role': 'authenticated',
                'email': 'history@example.test',
                'app_metadata': <String, dynamic>{},
                'user_metadata': <String, dynamic>{},
                'created_at': _createdAt,
              },
            });
          }
          return _jsonResponse([
            {
              'id': _sessionId,
              'title': 'Planning',
              'created_at': _createdAt,
              'updated_at': _updatedAt,
            },
          ]);
        });
        addTearDown(harness.dispose);
        await harness.signIn();

        final sessions = await harness.repository.loadSessions(
          expectedUserId: _userId,
          offset: 30,
          limit: 30,
        );

        final request = requests.last;
        expect(request.method, 'GET');
        expect(request.url.path, '/rest/v1/chat_sessions');
        expect(request.url.queryParameters['user_id'], 'eq.$_userId');
        expect(
          request.url.queryParameters['order'],
          'updated_at.desc.nullslast,id.desc.nullslast',
        );
        expect(request.url.queryParameters['offset'], '30');
        expect(request.url.queryParameters['limit'], '30');
        expect(sessions.single.title, 'Planning');
        expect(request.headers['authorization'], startsWith('Bearer header.'));
      },
    );

    test('creates a session owned by the current user', () async {
      http.Request? createRequest;
      final harness = _Harness((request) async {
        if (request.url.path.endsWith('/auth/v1/token')) {
          return _authenticatedResponse();
        }
        createRequest = request;
        return _jsonResponse({
          'id': _sessionId,
          'title': 'New Chat',
          'created_at': _createdAt,
          'updated_at': _updatedAt,
        }, statusCode: 201);
      });
      addTearDown(harness.dispose);
      await harness.signIn();

      final session = await harness.repository.createSession(
        expectedUserId: _userId,
      );

      expect(session.id, _sessionId);
      expect(createRequest?.method, 'POST');
      expect(jsonDecode(createRequest!.body), {
        'user_id': _userId,
        'title': 'New Chat',
      });
      expect(
        createRequest?.headers['authorization'],
        startsWith('Bearer header.'),
      );
    });

    test('loads messages in timestamp and id order', () async {
      http.Request? messageRequest;
      final harness = _Harness((request) async {
        if (request.url.path.endsWith('/auth/v1/token')) {
          return _authenticatedResponse();
        }
        messageRequest = request;
        return _jsonResponse([
          {
            'id': _userMessageId,
            'session_id': _sessionId,
            'role': 'user',
            'message': 'Plan my day',
            'created_at': _createdAt,
          },
          {
            'id': _assistantMessageId,
            'session_id': _sessionId,
            'role': 'assistant',
            'message': 'Start with your priorities.',
            'created_at': _updatedAt,
          },
        ]);
      });
      addTearDown(harness.dispose);
      await harness.signIn();

      final messages = await harness.repository.loadMessages(
        expectedUserId: _userId,
        sessionId: _sessionId,
      );

      expect(
        messageRequest?.url.queryParameters['session_id'],
        'eq.$_sessionId',
      );
      expect(
        messageRequest?.url.queryParameters['order'],
        'created_at.asc.nullslast,id.asc.nullslast',
      );
      expect(messages.map((message) => message.text), [
        'Plan my day',
        'Start with your priorities.',
      ]);
      expect(messages.map((message) => message.isUser), [true, false]);
    });

    test('upserts the stable message id for retry-safe persistence', () async {
      http.Request? saveRequest;
      final harness = _Harness((request) async {
        if (request.url.path.endsWith('/auth/v1/token')) {
          return _authenticatedResponse();
        }
        saveRequest = request;
        return http.Response('', 204);
      });
      addTearDown(harness.dispose);
      await harness.signIn();

      await harness.repository.saveMessage(
        expectedUserId: _userId,
        sessionId: _sessionId,
        message: ChatMessage(
          id: _userMessageId,
          text: 'Keep my request',
          isUser: true,
          createdAt: DateTime.parse(_createdAt),
        ),
      );

      expect(saveRequest?.method, 'POST');
      expect(saveRequest?.url.queryParameters['on_conflict'], 'id');
      expect(
        saveRequest?.headers['prefer'],
        contains('resolution=merge-duplicates'),
      );
      expect(jsonDecode(saveRequest!.body), {
        'id': _userMessageId,
        'session_id': _sessionId,
        'role': 'user',
        'message': 'Keep my request',
        'created_at': _createdAt,
      });
    });

    test('renames and deletes only the selected owned session', () async {
      final requests = <http.Request>[];
      final harness = _Harness((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/auth/v1/token')) {
          return _authenticatedResponse();
        }
        if (request.method == 'PATCH') {
          return _jsonResponse({
            'id': _sessionId,
            'title': 'Updated title',
            'created_at': _createdAt,
            'updated_at': _updatedAt,
          });
        }
        return http.Response('', 204);
      });
      addTearDown(harness.dispose);
      await harness.signIn();

      final session = await harness.repository.renameSession(
        expectedUserId: _userId,
        sessionId: _sessionId,
        title: '  Updated title  ',
      );
      await harness.repository.deleteSession(
        expectedUserId: _userId,
        sessionId: _sessionId,
      );

      final updateRequest = requests.firstWhere(
        (request) => request.method == 'PATCH',
      );
      final deleteRequest = requests.firstWhere(
        (request) => request.method == 'DELETE',
      );
      expect(session.title, 'Updated title');
      expect(jsonDecode(updateRequest.body), {'title': 'Updated title'});
      expect(updateRequest.url.queryParameters['id'], 'eq.$_sessionId');
      expect(updateRequest.url.queryParameters['user_id'], 'eq.$_userId');
      expect(deleteRequest.url.queryParameters['id'], 'eq.$_sessionId');
      expect(deleteRequest.url.queryParameters['user_id'], 'eq.$_userId');
    });

    test(
      'rejects an expected-user mismatch before issuing database requests',
      () async {
        final requests = <http.Request>[];
        final harness = _Harness((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/auth/v1/token')) {
            return _authenticatedResponse();
          }
          return _jsonResponse([]);
        });
        addTearDown(harness.dispose);
        await harness.signIn();
        final requestCountAfterSignIn = requests.length;

        await expectLater(
          harness.repository.loadMessages(
            expectedUserId: 'another-user',
            sessionId: _sessionId,
          ),
          throwsA(
            isA<ChatHistoryException>().having(
              (error) => error.message,
              'message',
              contains('account changed'),
            ),
          ),
        );

        expect(requests, hasLength(requestCountAfterSignIn));
      },
    );
  });
}

http.Response _authenticatedResponse() {
  final expiry = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 3600;
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'exp': expiry})))
      .replaceAll('=', '');
  return _jsonResponse({
    'access_token': 'header.$payload.signature',
    'token_type': 'bearer',
    'expires_in': 3600,
    'refresh_token': 'test-refresh-token',
    'user': {
      'id': _userId,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'history@example.test',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': _createdAt,
    },
  });
}
