import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';

/// Common extension methods for [BuildContext].
extension BuildContextX on BuildContext {
  /// Returns localized strings for the current locale.
  AppLocalizations get l10n => AppLocalizations.of(this)!;

  /// Returns the current [ThemeData].
  ThemeData get theme => Theme.of(this);

  /// Returns the current [ColorScheme].
  ColorScheme get colorScheme => theme.colorScheme;

  /// Returns the current [TextTheme].
  TextTheme get textTheme => theme.textTheme;
}

/// Extension methods for nullable [String] values.
extension StringX on String? {
  /// Returns `true` when the string is null or contains only whitespace.
  bool get isNullOrBlank => this == null || this!.trim().isEmpty;
}

/// Extension methods for [String] validation.
extension StringValidationX on String {
  /// Returns `true` when the string resembles an email address.
  bool get isValidEmail {
    final emailPattern = RegExp(r'^[^@]+@[^@]+\.[^@]+$');
    return emailPattern.hasMatch(trim());
  }
}
