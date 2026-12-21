import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_routes.dart';
import '../../core/utils/extensions.dart';
import '../../core/widgets/responsive_scaffold.dart';

/// Generic placeholder screen for features not yet implemented.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({
    required this.featureName,
    super.key,
  });

  final String featureName;

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(
        title: Text(featureName),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go(AppRoutes.dashboard),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.construction_outlined,
                size: 72,
                color: context.colorScheme.primary,
              ),
              const SizedBox(height: 24),
              Text(
                context.l10n.comingSoonTitle,
                style: context.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                context.l10n.comingSoonMessage(featureName),
                style: context.textTheme.bodyLarge?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              FilledButton.icon(
                onPressed: () => context.go(AppRoutes.dashboard),
                icon: const Icon(Icons.dashboard_outlined),
                label: Text(context.l10n.backToDashboard),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
