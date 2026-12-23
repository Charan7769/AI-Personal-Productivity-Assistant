import 'package:ai_personal_productivity_assistant/features/auth/presentation/auth_error_messages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

void main() {
  test('generic auth failures do not expose exception details', () {
    final error = StateError('internal auth detail');

    expect(
      AuthErrorMessages.forError(error, AuthErrorContext.signIn),
      AuthErrorMessages.signIn,
    );
    expect(
      AuthErrorMessages.forError(error, AuthErrorContext.registration),
      AuthErrorMessages.registration,
    );
    expect(
      AuthErrorMessages.forError(error, AuthErrorContext.passwordReset),
      AuthErrorMessages.passwordReset,
    );
  });

  test('duplicate registration errors use neutral guidance', () {
    const error = supabase.AuthApiException(
      'Email already registered',
      statusCode: '422',
      code: 'email_exists',
    );

    expect(
      AuthErrorMessages.forError(error, AuthErrorContext.registration),
      AuthErrorMessages.duplicateRegistration,
    );
  });
}
