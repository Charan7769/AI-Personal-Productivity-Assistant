abstract final class PasswordValidation {
  static const minimumLength = 8;

  static String? validateNewPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required.';
    }
    if (value.length < minimumLength) {
      return 'Password must be at least $minimumLength characters.';
    }
    return null;
  }
}
