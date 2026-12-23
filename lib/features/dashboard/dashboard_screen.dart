import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/pages/chat_screen.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/app_routes.dart';
import '../../core/utils/extensions.dart';
import '../../core/utils/responsive_layout.dart';
import '../../core/widgets/feature_card.dart';
import '../../core/widgets/responsive_scaffold.dart';
import '../../models/dashboard_feature.dart';
import '../../features/auth/data/repositories/auth_repository.dart';
import '../auth/providers/auth_state_provider.dart';
import '../auth/services/auth_service.dart';

/// Home dashboard with navigation placeholders for core features.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(authStateNotifierProvider.notifier).signOut();
    } on LocalSignOutCompletedException catch (error) {
      if (!context.mounted) return;
      context.go(AppRoutes.login);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.userMessage)));
      return;
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Could not sign out. Please try again.'),
          ),
        );
      return;
    }

    if (context.mounted) {
      context.go(AppRoutes.login);
    }
  }

  List<DashboardFeature> _features(BuildContext context) {
    return [
      DashboardFeature(
        id: 'ai_chat',
        title: context.l10n.featureAiChat,
        description: context.l10n.featureAiChatDescription,
        icon: Icons.chat_bubble_outline,
        route: AppRoutes.aiChat,
      ),
      DashboardFeature(
        id: 'voice_assistant',
        title: context.l10n.featureVoiceAssistant,
        description: context.l10n.featureVoiceAssistantDescription,
        icon: Icons.mic_none_outlined,
        route: AppRoutes.voiceAssistant,
      ),
      DashboardFeature(
        id: 'email_summary',
        title: context.l10n.featureEmailSummary,
        description: context.l10n.featureEmailSummaryDescription,
        icon: Icons.mail_outline,
        route: AppRoutes.emailSummary,
      ),
      DashboardFeature(
        id: 'calendar',
        title: context.l10n.featureCalendar,
        description: context.l10n.featureCalendarDescription,
        icon: Icons.calendar_month_outlined,
        route: AppRoutes.calendar,
      ),
      DashboardFeature(
        id: 'documents',
        title: context.l10n.featureDocuments,
        description: context.l10n.featureDocumentsDescription,
        icon: Icons.description_outlined,
        route: AppRoutes.documents,
      ),
      DashboardFeature(
        id: 'tasks',
        title: context.l10n.featureTasks,
        description: context.l10n.featureTasksDescription,
        icon: Icons.check_circle_outline,
        route: AppRoutes.tasks,
      ),
      DashboardFeature(
        id: 'settings',
        title: context.l10n.featureSettings,
        description: context.l10n.featureSettingsDescription,
        icon: Icons.settings_outlined,
        route: AppRoutes.settings,
      ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final greetingName = user?.greetingName ?? AppConstants.defaultUserName;
    final features = _features(context);
    final columnCount = ResponsiveLayout.dashboardColumns(context);

    return ResponsiveScaffold(
      appBar: AppBar(
        title: Text(context.l10n.dashboardTitle),
        actions: [
          IconButton(
            onPressed: () => context.push(AppRoutes.profile),
            icon: const Icon(Icons.person_outline),
          ),
          IconButton(
            onPressed: () => _signOut(context, ref),
            icon: const Icon(Icons.logout_outlined),
          ),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: ResponsiveLayout.horizontalPadding(context),
          vertical: 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.dashboardGreeting(greetingName),
              style: context.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.dashboardSubtitle,
              style: context.textTheme.bodyLarge?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: GridView.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columnCount,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                  childAspectRatio: ResponsiveLayout.value(
                    context: context,
                    mobile: 0.95,
                    tablet: 1.1,
                    desktop: 1.2,
                  ),
                ),
                itemCount: features.length,
                itemBuilder: (context, index) {
                  final feature = features[index];

                  return FeatureCard(
                    title: feature.title,
                    description: feature.description,
                    icon: feature.icon,
                    onTap: () {
                      if (feature.id == 'ai_chat') {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const ChatScreen(),
                          ),
                        );
                      } else {
                        context.push(feature.route);
                      }
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
