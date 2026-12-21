/// Application-wide constant values.
abstract final class AppConstants {
  /// Display name of the application.
  static const String appName = 'AI Personal Productivity Assistant';

  /// Current semantic version of the application.
  static const String appVersion = '1.0.0';

  /// Duration the splash screen remains visible before navigating.
  static const Duration splashDuration = Duration(seconds: 2);

  /// Minimum password length enforced on the login form.
  static const int minPasswordLength = 6;

  /// Default user display name shown on the dashboard.
  static const String defaultUserName = 'User';
}
