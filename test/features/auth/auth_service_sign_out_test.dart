import 'dart:convert';

import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

Map<String, dynamic> _userJson() => {
  'id': 'logout-user',
  'email': 'logout@example.test',
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
  'aud': 'authenticated',
  'role': 'authenticated',
  'created_at': '2025-01-01T00:00:00.000Z',
};

Future<(SupabaseAuthService, supabase.SupabaseClient)> _createService({
  required int logoutStatusCode,
}) async {
  final client = supabase.SupabaseClient(
    'https://example.supabase.co',
    'test-publishable-key',
    authOptions: const supabase.AuthClientOptions(
      authFlowType: supabase.AuthFlowType.implicit,
    ),
    httpClient: MockClient((request) async {
      if (request.url.path.endsWith('/signup')) {
        return http.Response(
          jsonEncode({
            'access_token': 'test-access-token',
            'expires_in': 3600,
            'refresh_token': 'test-refresh-token',
            'token_type': 'bearer',
            'user': _userJson(),
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/logout')) {
        return http.Response(
          logoutStatusCode == 200
              ? ''
              : jsonEncode({'message': 'Remote revocation unavailable'}),
          logoutStatusCode,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    }),
  );
  await client.auth.signUp(
    email: 'logout@example.test',
    password: 'test-password',
  );
  return (SupabaseAuthService(client: client), client);
}

void main() {
  group('SupabaseAuthService sign-out', () {
    test('successful sign-out ends the local session', () async {
      final (service, client) = await _createService(logoutStatusCode: 200);
      addTearDown(client.dispose);
      expect(client.auth.currentSession, isNotNull);

      await service.signOut();

      expect(client.auth.currentSession, isNull);
      expect(client.auth.currentUser, isNull);
    });

    test(
      'remote failure is distinguished after local session removal',
      () async {
        final (service, client) = await _createService(logoutStatusCode: 500);
        addTearDown(client.dispose);
        expect(client.auth.currentSession, isNotNull);

        await expectLater(
          service.signOut(),
          throwsA(isA<RemoteSignOutFailureAfterLocalSignOut>()),
        );

        expect(client.auth.currentSession, isNull);
        expect(client.auth.currentUser, isNull);
      },
    );
  });
}
