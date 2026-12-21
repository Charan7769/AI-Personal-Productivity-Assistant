import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Displays the application logo from bundled SVG assets.
class AppLogo extends StatelessWidget {
  const AppLogo({
    this.size = 64,
    super.key,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/icons/app_logo.svg',
      width: size,
      height: size,
      semanticsLabel: 'Application logo',
    );
  }
}
