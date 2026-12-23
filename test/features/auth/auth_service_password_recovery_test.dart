import 'dart:convert';

import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

Map<String, dynamic> _userJson() => {
  'id': 'user-b',
  'email': 'user-b@example.test',
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
  'aud': 'authenticated',
  'role': 'authenticated',
  'created_at': '2025-01-01T00:00:00.000Z',
};

(SupabaseAuthService, supabase.SupabaseClient, List<String>) _createService() {
  final requestPaths = <String>[];
  final user = _userJson();
  final client = supabase.SupabaseClient(
    'https://example.supabase.co',
    'test-publishable-key',
    authOptions: const supabase.AuthClientOptions(
      authFlowType: supabase.AuthFlowType.implicit,
    ),
    httpClient: MockClient((request) async {
      requestPaths.add(request.url.path);
      final response = request.url.path.endsWith('/signup')
          ? {
              'access_token': 'test-access-token',
              'expires_in': 3600,
              'refresh_token': 'test-refresh-token',
              'token_type': 'bearer',
              'user': user,
            }
          : user;
      return http.Response(
        jsonEncode(response),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
  return (SupabaseAuthService(client: client), client, requestPaths);
}

void main() {
  group('SupabaseAuthService password recovery identity', () {
    test(
      'rejects a different user before sending the password update',
      () async {
        final (service, client, requestPaths) = _createService();
        addTearDown(client.dispose);
        await client.auth.signUp(
          email: 'user-b@example.test',
          password: 'valid-password',
        );

        await expectLater(
          service.updatePassword(
            'new-valid-password',
            expectedUserId: 'user-a',
          ),
          throwsA(isA<PasswordRecoverySessionChangedException>()),
        );

        expect(requestPaths, ['/auth/v1/signup']);
      },
    );

    test(
      'rejects a missing current user before sending the password update',
      () async {
        final (service, client, requestPaths) = _createService();
        addTearDown(client.dispose);

        await expectLater(
          service.updatePassword(
            'new-valid-password',
            expectedUserId: 'user-a',
          ),
          throwsA(isA<PasswordRecoverySessionChangedException>()),
        );

        expect(requestPaths, isEmpty);
      },
    );

    test('updates the password when the expected user is current', () async {
      final (service, client, requestPaths) = _createService();
      addTearDown(client.dispose);
      await client.auth.signUp(
        email: 'user-b@example.test',
        password: 'valid-password',
      );

      await service.updatePassword(
        'new-valid-password',
        expectedUserId: 'user-b',
      );

      expect(requestPaths, ['/auth/v1/signup', '/auth/v1/user']);
    });
  });
}
