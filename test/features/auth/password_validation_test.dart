import 'package:ai_personal_productivity_assistant/features/auth/presentation/validation/password_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('new passwords require at least eight characters', () {
    expect(
      PasswordValidation.validateNewPassword('short77'),
      'Password must be at least 8 characters.',
    );
    expect(PasswordValidation.validateNewPassword('12345678'), isNull);
  });
}
