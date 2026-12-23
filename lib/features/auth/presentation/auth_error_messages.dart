import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

enum AuthErrorContext { signIn, registration, passwordReset }

abstract final class AuthErrorMessages {
  static const signIn =
      'Unable to sign in. Check your email and password, then try again.';
  static const registration =
      'Unable to create account. Please check your details and try again.';
  static const duplicateRegistration =
      'Unable to create account. If you already have an account, sign in or reset your password.';
  static const passwordReset =
      'Unable to process the password reset request right now. Please try again later.';

  static String forError(Object error, AuthErrorContext context) {
    if (context == AuthErrorContext.registration &&
        error is supabase.AuthException &&
        (error.code == 'email_exists' || error.code == 'user_already_exists')) {
      return duplicateRegistration;
    }

    return switch (context) {
      AuthErrorContext.signIn => signIn,
      AuthErrorContext.registration => registration,
      AuthErrorContext.passwordReset => passwordReset,
    };
  }
}
