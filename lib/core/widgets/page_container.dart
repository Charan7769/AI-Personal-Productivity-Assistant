import 'package:flutter/material.dart';

import '../utils/responsive_layout.dart';

/// Constrains and pads page content for responsive layouts.
class PageContainer extends StatelessWidget {
  const PageContainer({
    required this.child,
    this.padding,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ??
          EdgeInsets.symmetric(
            horizontal: ResponsiveLayout.horizontalPadding(context),
            vertical: 24,
          ),
      child: child,
    );
  }
}
