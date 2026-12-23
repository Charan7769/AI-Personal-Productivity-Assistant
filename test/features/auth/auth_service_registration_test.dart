import 'dart:convert';

import 'package:ai_personal_productivity_assistant/features/auth/domain/auth_user.dart';
import 'package:ai_personal_productivity_assistant/features/auth/domain/registration_result.dart';
import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

Map<String, dynamic> _userJson() => {
  'id': 'registration-user',
  'email': 'registration@example.test',
  'app_metadata': <String, dynamic>{},
  'user_metadata': {'full_name': 'Test User'},
  'aud': 'authenticated',
  'role': 'authenticated',
  'created_at': '2025-01-01T00:00:00.000Z',
};

Future<(SupabaseAuthService, supabase.SupabaseClient)> _createService({
  required bool withSession,
}) async {
  final user = _userJson();
  final response = withSession
      ? {
          'access_token': 'test-access-token',
          'expires_in': 3600,
          'refresh_token': 'test-refresh-token',
          'token_type': 'bearer',
          'user': user,
        }
      : user;
  final client = supabase.SupabaseClient(
    'https://example.supabase.co',
    'test-publishable-key',
    authOptions: const supabase.AuthClientOptions(
      authFlowType: supabase.AuthFlowType.implicit,
    ),
    httpClient: MockClient(
      (request) async => http.Response(
        jsonEncode(response),
        200,
        headers: {'content-type': 'application/json'},
      ),
    ),
  );
  return (SupabaseAuthService(client: client), client);
}

void main() {
  group('SupabaseAuthService registration', () {
    test(
      'returns authenticated outcome when signup includes a session',
      () async {
        final (service, client) = await _createService(withSession: true);
        addTearDown(client.dispose);

        final result = await service.registerWithEmailAndPassword(
          name: 'Test User',
          email: 'registration@example.test',
          password: 'valid-password',
        );

        expect(result, isA<RegistrationAuthenticated<AuthUser>>());
        if (result case RegistrationAuthenticated<AuthUser>(:final user)) {
          expect(user.uid, 'registration-user');
        } else {
          fail('Expected an authenticated registration result.');
        }
        expect(client.auth.currentUser?.id, 'registration-user');
      },
    );

    test(
      'returns confirmation-pending outcome when signup has no session',
      () async {
        final (service, client) = await _createService(withSession: false);
        addTearDown(client.dispose);

        final result = await service.registerWithEmailAndPassword(
          name: 'Test User',
          email: 'registration@example.test',
          password: 'valid-password',
        );

        expect(result, isA<RegistrationPendingEmailConfirmation<AuthUser>>());
        expect(client.auth.currentSession, isNull);
        expect(client.auth.currentUser, isNull);
      },
    );
  });
}
