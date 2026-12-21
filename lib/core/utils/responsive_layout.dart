import 'package:flutter/material.dart';

/// Breakpoint values used for responsive layout decisions.
abstract final class Breakpoints {
  static const double mobile = 600;
  static const double tablet = 1024;
}

/// Screen-size categories supported by the application layout system.
enum ScreenType {
  mobile,
  tablet,
  desktop,
}

/// Utility methods for building responsive layouts.
abstract final class ResponsiveLayout {
  /// Returns the [ScreenType] for the given [width].
  static ScreenType screenTypeForWidth(double width) {
    if (width < Breakpoints.mobile) {
      return ScreenType.mobile;
    }
    if (width < Breakpoints.tablet) {
      return ScreenType.tablet;
    }
    return ScreenType.desktop;
  }

  /// Returns the [ScreenType] for the current [context].
  static ScreenType screenTypeOf(BuildContext context) {
    return screenTypeForWidth(MediaQuery.sizeOf(context).width);
  }

  /// Returns `true` when the current layout is mobile-sized.
  static bool isMobile(BuildContext context) {
    return screenTypeOf(context) == ScreenType.mobile;
  }

  /// Returns `true` when the current layout is tablet-sized.
  static bool isTablet(BuildContext context) {
    return screenTypeOf(context) == ScreenType.tablet;
  }

  /// Returns `true` when the current layout is desktop-sized.
  static bool isDesktop(BuildContext context) {
    return screenTypeOf(context) == ScreenType.desktop;
  }

  /// Returns a value based on the current screen type.
  static T value<T>({
    required BuildContext context,
    required T mobile,
    T? tablet,
    T? desktop,
  }) {
    return switch (screenTypeOf(context)) {
      ScreenType.mobile => mobile,
      ScreenType.tablet => tablet ?? mobile,
      ScreenType.desktop => desktop ?? tablet ?? mobile,
    };
  }

  /// Returns the number of grid columns for dashboard layouts.
  static int dashboardColumns(BuildContext context) {
    return value(
      context: context,
      mobile: 2,
      tablet: 3,
      desktop: 4,
    );
  }

  /// Returns horizontal padding appropriate for the current screen size.
  static double horizontalPadding(BuildContext context) {
    return value(
      context: context,
      mobile: 16,
      tablet: 32,
      desktop: 48,
    );
  }

  /// Returns the maximum content width for centered layouts.
  static double maxContentWidth(BuildContext context) {
    return value(
      context: context,
      mobile: double.infinity,
      tablet: 720,
      desktop: 1200,
    );
  }
}
