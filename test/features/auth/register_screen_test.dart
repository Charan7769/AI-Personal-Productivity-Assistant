import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:ai_personal_productivity_assistant/features/auth/domain/registration_result.dart';
import 'package:ai_personal_productivity_assistant/features/auth/presentation/auth_error_messages.dart';
import 'package:ai_personal_productivity_assistant/features/auth/presentation/screens/register_screen.dart';
import 'package:ai_personal_productivity_assistant/models/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class _RegistrationRepository extends AuthRepository {
  _RegistrationRepository(super.ref, {required this.result, this.error});

  final RegistrationResult<User> result;
  final Object? error;

  @override
  User? getCurrentUser() => null;

  @override
  Future<RegistrationResult<User>> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    if (error != null) {
      throw error!;
    }
    return result;
  }
}

Future<GoRouter> _pumpRegistrationScreen(
  WidgetTester tester, {
  required RegistrationResult<User> result,
  Object? error,
}) async {
  tester.view
    ..physicalSize = const Size(1000, 1400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final router = GoRouter(
    initialLocation: '/register',
    routes: [
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const Scaffold(body: Text('Login page')),
      ),
      GoRoute(
        path: '/dashboard',
        builder: (context, state) =>
            const Scaffold(body: Text('Dashboard page')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWith(
          (ref) => _RegistrationRepository(ref, result: result, error: error),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  return router;
}

Future<void> _submitRegistration(WidgetTester tester) async {
  await _enterRegistration(tester, 'valid-password');
}

Future<void> _enterRegistration(WidgetTester tester, String password) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), 'Test User');
  await tester.enterText(fields.at(1), 'registration@example.test');
  await tester.enterText(fields.at(2), password);
  await tester.enterText(fields.at(3), password);
  await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('registration requires at least eight characters', (
    tester,
  ) async {
    final router = await _pumpRegistrationScreen(
      tester,
      result: const RegistrationAuthenticated<User>(
        User(uid: 'registered', email: 'registration@example.test'),
      ),
    );
    addTearDown(router.dispose);

    await _enterRegistration(tester, 'short77');

    expect(
      find.text('Password must be at least 8 characters.'),
      findsOneWidget,
    );
    expect(find.text('Dashboard page'), findsNothing);
  });

  testWidgets('authenticated signup continues to the dashboard', (
    tester,
  ) async {
    final router = await _pumpRegistrationScreen(
      tester,
      result: const RegistrationAuthenticated<User>(
        User(uid: 'registered', email: 'registration@example.test'),
      ),
    );
    addTearDown(router.dispose);

    await _submitRegistration(tester);

    expect(find.text('Dashboard page'), findsOneWidget);
    expect(find.text('Account created successfully.'), findsOneWidget);
  });

  testWidgets(
    'pending email confirmation routes to login with neutral guidance',
    (tester) async {
      final router = await _pumpRegistrationScreen(
        tester,
        result: const RegistrationPendingEmailConfirmation<User>(),
      );
      addTearDown(router.dispose);

      await _submitRegistration(tester);

      expect(find.text('Login page'), findsOneWidget);
      expect(
        find.text(
          'If an account was created, check your email for a verification link before signing in.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('duplicate-email errors do not disclose account existence', (
    tester,
  ) async {
    final router = await _pumpRegistrationScreen(
      tester,
      result: const RegistrationPendingEmailConfirmation<User>(),
      error: const supabase.AuthApiException(
        'Email already registered',
        statusCode: '422',
        code: 'email_exists',
      ),
    );
    addTearDown(router.dispose);

    await _submitRegistration(tester);

    expect(
      find.text(
        'Unable to create account. If you already have an account, sign in or reset your password.',
      ),
      findsOneWidget,
    );
    expect(find.text('Email already registered'), findsNothing);
  });

  testWidgets('generic signup errors do not expose exception details', (
    tester,
  ) async {
    final router = await _pumpRegistrationScreen(
      tester,
      result: const RegistrationPendingEmailConfirmation<User>(),
      error: StateError('internal auth detail'),
    );
    addTearDown(router.dispose);

    await _submitRegistration(tester);

    expect(find.text(AuthErrorMessages.registration), findsOneWidget);
    expect(find.textContaining('internal auth detail'), findsNothing);
  });
}
