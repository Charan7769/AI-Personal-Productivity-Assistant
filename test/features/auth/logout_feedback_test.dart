import 'package:ai_personal_productivity_assistant/core/l10n/generated/app_localizations.dart';
import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:ai_personal_productivity_assistant/features/authentication/presentation/screens/profile_screen.dart';
import 'package:ai_personal_productivity_assistant/features/dashboard/dashboard_screen.dart';
import 'package:ai_personal_productivity_assistant/models/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _testUser = User(
  uid: 'active-user',
  email: 'active@example.test',
  displayName: 'Active User',
);
const _remoteFailureMessage =
    'You are signed out on this device, but remote sign-out could not be '
    'confirmed.';
const _cacheFailureMessage =
    'You are signed out on this device, but saved profile details could not '
    'be cleared.';

class _LogoutRepository extends AuthRepository {
  _LogoutRepository(super.ref, this.signOutError);

  final Object? signOutError;

  @override
  User? getCurrentUser() => _testUser;

  @override
  Future<void> signOut() async {
    if (signOutError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }
}

Future<GoRouter> _pumpLogoutScreen(
  WidgetTester tester, {
  required String location,
  required Object? signOutError,
}) async {
  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWith(
        (ref) => _LogoutRepository(ref, signOutError),
      ),
      authStateProvider.overrideWith((ref) => Stream.value(_testUser)),
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/dashboard',
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Login destination'))),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _tapLogout(WidgetTester tester, String location) async {
  if (location == '/dashboard') {
    await tester.tap(find.byIcon(Icons.logout_outlined));
  } else {
    await tester.tap(find.byType(FilledButton));
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'dashboard routes to login and explains remote uncertainty after local sign-out',
    (tester) async {
      final router = await _pumpLogoutScreen(
        tester,
        location: '/dashboard',
        signOutError: RemoteSignOutFailureAfterLocalSignOut(
          StateError('remote failure'),
          StackTrace.current,
        ),
      );

      await _tapLogout(tester, '/dashboard');

      expect(router.routeInformationProvider.value.uri.path, '/login');
      expect(find.text('Login destination'), findsOneWidget);
      expect(find.text(_remoteFailureMessage), findsOneWidget);
    },
  );

  testWidgets(
    'profile routes to login and explains remote uncertainty after local sign-out',
    (tester) async {
      final router = await _pumpLogoutScreen(
        tester,
        location: '/profile',
        signOutError: RemoteSignOutFailureAfterLocalSignOut(
          StateError('remote failure'),
          StackTrace.current,
        ),
      );

      await _tapLogout(tester, '/profile');

      expect(router.routeInformationProvider.value.uri.path, '/login');
      expect(find.text('Login destination'), findsOneWidget);
      expect(find.text(_remoteFailureMessage), findsOneWidget);
    },
  );

  testWidgets(
    'dashboard routes to login and reports cache cleanup failure as signed out',
    (tester) async {
      final router = await _pumpLogoutScreen(
        tester,
        location: '/dashboard',
        signOutError: LocalSignOutCacheCleanupFailure(
          cleanupError: StateError('cache cleanup failed'),
          stackTrace: StackTrace.current,
        ),
      );

      await _tapLogout(tester, '/dashboard');

      expect(router.routeInformationProvider.value.uri.path, '/login');
      expect(find.text('Login destination'), findsOneWidget);
      expect(find.text(_cacheFailureMessage), findsOneWidget);
      expect(find.text('Could not sign out. Please try again.'), findsNothing);
    },
  );

  testWidgets(
    'profile routes to login and reports cache cleanup failure as signed out',
    (tester) async {
      final router = await _pumpLogoutScreen(
        tester,
        location: '/profile',
        signOutError: LocalSignOutCacheCleanupFailure(
          cleanupError: StateError('cache cleanup failed'),
          stackTrace: StackTrace.current,
        ),
      );

      await _tapLogout(tester, '/profile');

      expect(router.routeInformationProvider.value.uri.path, '/login');
      expect(find.text('Login destination'), findsOneWidget);
      expect(find.text(_cacheFailureMessage), findsOneWidget);
      expect(find.text('Could not sign out. Please try again.'), findsNothing);
    },
  );

  testWidgets('dashboard routes to login after successful sign-out', (
    tester,
  ) async {
    final router = await _pumpLogoutScreen(
      tester,
      location: '/dashboard',
      signOutError: null,
    );

    await _tapLogout(tester, '/dashboard');

    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(find.text('Login destination'), findsOneWidget);
    expect(find.text(_remoteFailureMessage), findsNothing);
    expect(find.text('Could not sign out. Please try again.'), findsNothing);
  });

  testWidgets('profile routes to login after successful sign-out', (
    tester,
  ) async {
    final router = await _pumpLogoutScreen(
      tester,
      location: '/profile',
      signOutError: null,
    );

    await _tapLogout(tester, '/profile');

    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(find.text('Login destination'), findsOneWidget);
    expect(find.text(_remoteFailureMessage), findsNothing);
    expect(find.text('Could not sign out. Please try again.'), findsNothing);
  });

  testWidgets(
    'dashboard stays active and reports failure when sign-out did not complete locally',
    (tester) async {
      final router = await _pumpLogoutScreen(
        tester,
        location: '/dashboard',
        signOutError: StateError('sign-out failed before local removal'),
      );

      await _tapLogout(tester, '/dashboard');

      expect(router.routeInformationProvider.value.uri.path, '/dashboard');
      expect(
        find.text('Could not sign out. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Dashboard'), findsOneWidget);
    },
  );

  testWidgets(
    'profile stays active and reports failure when sign-out did not complete locally',
    (tester) async {
      final router = await _pumpLogoutScreen(
        tester,
        location: '/profile',
        signOutError: StateError('sign-out failed before local removal'),
      );

      await _tapLogout(tester, '/profile');

      expect(router.routeInformationProvider.value.uri.path, '/profile');
      expect(
        find.text('Could not sign out. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Active User'), findsOneWidget);
    },
  );
}
