/// Supported runtime environments for the application.
enum AppEnvironment {
  /// Local development with verbose logging.
  development,

  /// Pre-production staging environment.
  staging,

  /// Production environment.
  production,
}

/// Holds environment-specific configuration values.
abstract final class EnvironmentConfig {
  /// The active environment, resolved at startup from compile-time flags.
  static const AppEnvironment environment = AppEnvironment.development;

  /// Human-readable label for the active environment.
  static String get environmentName => environment.name;

  /// Whether debug features should be enabled.
  static bool get isDevelopment => environment == AppEnvironment.development;

  /// Base URL for future API integrations.
  static String get apiBaseUrl {
    return switch (environment) {
      AppEnvironment.development => 'https://dev-api.example.com',
      AppEnvironment.staging => 'https://staging-api.example.com',
      AppEnvironment.production => 'https://api.example.com',
    };
  }
}
