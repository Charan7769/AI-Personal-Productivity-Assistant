import 'password_validation.dart';

abstract final class PasswordRecoveryValidation {
  static String? validatePassword(String? value) =>
      PasswordValidation.validateNewPassword(value);

  static String? validateConfirmation(String? value, String password) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password.';
    }
    if (value != password) {
      return 'Passwords do not match.';
    }
    return null;
  }
}
