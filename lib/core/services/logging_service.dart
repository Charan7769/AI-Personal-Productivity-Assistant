import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/environment.dart';

/// Application-wide logging service with environment-aware verbosity.
class LoggingService {
  /// Logs an informational message when running in development.
  void info(String message) {
    if (EnvironmentConfig.isDevelopment) {
      debugPrint('[INFO] $message');
    }
  }

  /// Logs a warning message.
  void warning(String message) {
    debugPrint('[WARN] $message');
  }

  /// Logs an error message with optional stack trace.
  void error(String message, [Object? error, StackTrace? stackTrace]) {
    debugPrint('[ERROR] $message');
    if (error != null) {
      debugPrint('Cause: $error');
    }
    if (stackTrace != null) {
      debugPrint('Stack trace: $stackTrace');
    }
  }
}

/// Provides a singleton [LoggingService] instance.
final loggingServiceProvider = Provider<LoggingService>((ref) {
  return LoggingService();
});
