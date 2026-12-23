import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/pages/chat_screen.dart';
import 'package:ai_personal_productivity_assistant/features/ai_chat/presentation/providers/chat_history_provider.dart';

import '../constants/app_routes.dart';
import '../l10n/generated/app_localizations.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/new_password_screen.dart';
import '../../features/auth/providers/password_recovery_provider.dart';
import '../../features/authentication/presentation/screens/profile_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/onboarding/onboarding_screen.dart';
import '../../features/placeholder/placeholder_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/splash/splash_screen.dart';
import '../../features/auth/data/repositories/auth_repository.dart';
import '../../features/auth/providers/auth_state_provider.dart';

/// Provides the application [GoRouter] configuration.
final appRouterProvider = Provider<GoRouter>((ref) {
  final authRefresh = ValueNotifier<int>(0);
  ref.listen(authStateProvider, (previous, next) {
    final previousUserId = previous?.valueOrNull?.uid;
    final nextUserId = next.valueOrNull?.uid;
    if (previousUserId != null && previousUserId != nextUserId) {
      ref.invalidate(chatHistoryControllerProvider(previousUserId));
    }
    authRefresh.value++;
    if (kDebugMode) {
      final status = next.isLoading
          ? 'loading'
          : next.hasError
          ? 'error'
          : next.valueOrNull == null
          ? 'signed-out'
          : 'signed-in';
      debugPrint('[AppRouter] auth state changed; status=$status');
    }
  });
  ref.listen(authStateNotifierProvider, (previous, next) {
    final previousUserId = previous?.valueOrNull?.uid;
    if (previousUserId != null && next.isLoading) {
      ref.invalidate(chatHistoryControllerProvider(previousUserId));
    }
  });
  ref.listen(passwordRecoveryControllerProvider, (previous, next) {
    authRefresh.value++;
  });

  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: authRefresh,
    debugLogDiagnostics: false,
    redirect: (context, state) {
      final isPasswordRecoveryRoute =
          state.matchedLocation == AppRoutes.passwordRecovery;
      if (isPasswordRecoveryRoute) {
        return null;
      }

      final recoveryStatus = ref.read(passwordRecoveryControllerProvider);
      final hasRecoverySession = ref
          .read(passwordRecoveryControllerProvider.notifier)
          .hasRecoverySession;
      if (recoveryStatus == PasswordRecoveryStatus.ready ||
          recoveryStatus == PasswordRecoveryStatus.updating ||
          (recoveryStatus == PasswordRecoveryStatus.recoverableError &&
              hasRecoverySession)) {
        return AppRoutes.passwordRecovery;
      }

      final authState = ref.read(authStateProvider);
      final authStatus = authState.isLoading
          ? 'loading'
          : authState.hasError
          ? 'error'
          : authState.valueOrNull == null
          ? 'signed-out'
          : 'signed-in';
      final isAuthenticated = authState.valueOrNull != null;
      final isAuthRoute = [
        AppRoutes.splash,
        AppRoutes.onboarding,
        AppRoutes.login,
        AppRoutes.register,
        AppRoutes.forgotPassword,
        AppRoutes.passwordRecovery,
      ].contains(state.matchedLocation);

      if (authState.isLoading) {
        if (kDebugMode) {
          debugPrint(
            '[AppRouter] redirect deferred; route=${state.matchedLocation}; '
            'auth=$authStatus',
          );
        }
        return null;
      }

      if (!isAuthenticated && !isAuthRoute) {
        if (kDebugMode) {
          debugPrint(
            '[AppRouter] redirecting to login; route=${state.matchedLocation}; '
            'auth=$authStatus',
          );
        }
        return AppRoutes.login;
      }

      if (isAuthenticated &&
          (state.matchedLocation == AppRoutes.login ||
              state.matchedLocation == AppRoutes.register ||
              state.matchedLocation == AppRoutes.forgotPassword)) {
        if (kDebugMode) {
          debugPrint(
            '[AppRouter] redirecting to dashboard; route=${state.matchedLocation}; '
            'auth=$authStatus',
          );
        }
        return AppRoutes.dashboard;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        name: 'onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.register,
        name: 'register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        name: 'forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: AppRoutes.passwordRecovery,
        name: 'password-recovery',
        builder: (context, state) {
          final recoveryStatus = ref.read(passwordRecoveryControllerProvider);
          return NewPasswordScreen(
            isInvalidLink:
                recoveryStatus == PasswordRecoveryStatus.waitingForLink &&
                hasInvalidPasswordRecoveryLink(state.uri),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.profile,
        name: 'profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: AppRoutes.dashboard,
        name: 'dashboard',
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: AppRoutes.settings,
        name: 'settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.aiChat,
        builder: (context, state) => const ChatScreen(),
      ),
      GoRoute(
        path: AppRoutes.voiceAssistant,
        name: 'voice-assistant',
        builder: (context, state) => PlaceholderScreen(
          featureName: AppLocalizations.of(context)!.featureVoiceAssistant,
        ),
      ),
      GoRoute(
        path: AppRoutes.emailSummary,
        name: 'email-summary',
        builder: (context, state) => PlaceholderScreen(
          featureName: AppLocalizations.of(context)!.featureEmailSummary,
        ),
      ),
      GoRoute(
        path: AppRoutes.calendar,
        name: 'calendar',
        builder: (context, state) => PlaceholderScreen(
          featureName: AppLocalizations.of(context)!.featureCalendar,
        ),
      ),
      GoRoute(
        path: AppRoutes.documents,
        name: 'documents',
        builder: (context, state) => PlaceholderScreen(
          featureName: AppLocalizations.of(context)!.featureDocuments,
        ),
      ),
      GoRoute(
        path: AppRoutes.tasks,
        name: 'tasks',
        builder: (context, state) => PlaceholderScreen(
          featureName: AppLocalizations.of(context)!.featureTasks,
        ),
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    authRefresh.dispose();
  });
  return router;
});
