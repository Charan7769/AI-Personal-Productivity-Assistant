import 'dart:async';

import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:ai_personal_productivity_assistant/features/auth/presentation/screens/new_password_screen.dart';
import 'package:ai_personal_productivity_assistant/features/auth/presentation/validation/password_recovery_validation.dart';
import 'package:ai_personal_productivity_assistant/features/auth/providers/password_recovery_provider.dart';
import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

class _FakeRecoveryRepository extends AuthRepository {
  _FakeRecoveryRepository(super.ref, this.events);

  final Stream<PasswordRecoveryEvent> events;
  final passwordUpdates = <String>[];
  Completer<void>? updateCompleter;
  Completer<void>? updateStartedCompleter;
  Completer<void>? beforePasswordValidation;
  Object? updateError;
  String? authenticatedUserId = 'user-a';

  @override
  Stream<PasswordRecoveryEvent> passwordRecoveryEvents() => events;

  @override
  Future<void> updatePassword(
    String password, {
    required String expectedUserId,
  }) async {
    await beforePasswordValidation?.future;
    if (authenticatedUserId != expectedUserId) {
      throw const PasswordRecoverySessionChangedException();
    }

    passwordUpdates.add(password);
    if (updateStartedCompleter case final completer?) {
      completer.complete();
    }
    final error = updateError;
    if (error != null) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    await updateCompleter?.future;
  }
}

class _RecoveryHarness {
  _RecoveryHarness() {
    late _FakeRecoveryRepository fakeRepository;
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWith((ref) {
          fakeRepository = _FakeRecoveryRepository(ref, events.stream);
          return fakeRepository;
        }),
      ],
    );
    controller = container.read(passwordRecoveryControllerProvider.notifier);
    repository = fakeRepository;
  }

  final events = StreamController<PasswordRecoveryEvent>.broadcast(sync: true);
  late final ProviderContainer container;
  late final PasswordRecoveryController controller;
  late final _FakeRecoveryRepository repository;

  Future<void> dispose() async {
    container.dispose();
    await events.close();
  }
}

void _useLargeTestViewport(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1000, 1400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('password recovery Supabase event mapping', () {
    test('recovery event binds the active user identity', () {
      final event = passwordRecoveryEventFromAuthState(
        supabase.AuthState(
          supabase.AuthChangeEvent.passwordRecovery,
          _session('user-a'),
        ),
      );

      expect(event?.type, PasswordRecoveryEventType.recoverySessionReady);
      expect(event?.userId, 'user-a');
    });

    test('recovery without a session is invalid and sign-out is terminal', () {
      final missingSession = passwordRecoveryEventFromAuthState(
        const supabase.AuthState(
          supabase.AuthChangeEvent.passwordRecovery,
          null,
        ),
      );
      final signedOut = passwordRecoveryEventFromAuthState(
        const supabase.AuthState(supabase.AuthChangeEvent.signedOut, null),
      );

      expect(missingSession?.type, PasswordRecoveryEventType.invalidLink);
      expect(signedOut?.type, PasswordRecoveryEventType.sessionEnded);
    });

    test('sign-in and user updates report session identity changes', () {
      for (final authEvent in [
        supabase.AuthChangeEvent.signedIn,
        supabase.AuthChangeEvent.userUpdated,
      ]) {
        final event = passwordRecoveryEventFromAuthState(
          supabase.AuthState(authEvent, _session('user-b')),
        );

        expect(event?.type, PasswordRecoveryEventType.sessionChanged);
        expect(event?.userId, 'user-b');
      }
    });

    test('PKCE callback failures are invalid recovery links', () {
      final missingCode = passwordRecoveryEventFromAuthStreamError(
        const supabase.AuthPKCEGrantCodeExchangeError(
          'No code detected in query parameters.',
        ),
      );
      final expiredOtp = passwordRecoveryEventFromAuthStreamError(
        const supabase.AuthException(
          'Recovery link expired.',
          statusCode: 'otp_expired',
          code: 'access_denied',
        ),
      );

      expect(missingCode.type, PasswordRecoveryEventType.invalidLink);
      expect(expiredOtp.type, PasswordRecoveryEventType.invalidLink);
    });

    test('unrelated auth stream errors are recoverable, not invalid links', () {
      final transportError = passwordRecoveryEventFromAuthStreamError(
        StateError('temporary auth stream failure'),
      );
      final sessionError = passwordRecoveryEventFromAuthStreamError(
        const supabase.AuthException(
          'Authentication session expired.',
          code: 'session_expired',
        ),
      );

      expect(
        transportError.type,
        PasswordRecoveryEventType.recoverableStreamError,
      );
      expect(
        sessionError.type,
        PasswordRecoveryEventType.recoverableStreamError,
      );
    });
  });

  group('PasswordRecoveryController', () {
    test('recovery events update the controller status', () async {
      final harness = _RecoveryHarness();
      addTearDown(harness.dispose);

      expect(harness.controller.state, PasswordRecoveryStatus.waitingForLink);
      harness.events.add(
        const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
      );
      expect(harness.controller.state, PasswordRecoveryStatus.ready);

      harness.events.add(const PasswordRecoveryEvent.invalidLink());
      expect(harness.controller.state, PasswordRecoveryStatus.invalid);
    });

    test('sign-out invalidates an active recovery session', () async {
      final harness = _RecoveryHarness();
      addTearDown(harness.dispose);

      harness.events.add(
        const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
      );
      harness.events.add(const PasswordRecoveryEvent.sessionEnded());

      expect(harness.controller.state, PasswordRecoveryStatus.invalid);
    });

    test('sign-out clears completed recovery state', () async {
      final harness = _RecoveryHarness();
      addTearDown(harness.dispose);
      harness.events.add(
        const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
      );
      await harness.controller.updatePassword('valid-password-123');
      expect(harness.controller.state, PasswordRecoveryStatus.completed);

      harness.repository.authenticatedUserId = null;
      harness.events.add(const PasswordRecoveryEvent.sessionEnded());

      expect(harness.controller.state, PasswordRecoveryStatus.invalid);
    });

    test(
      'a different signed-in user invalidates the recovery session',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);

        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );
        harness.events.add(
          const PasswordRecoveryEvent.sessionChanged(userId: 'user-b'),
        );

        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
        await expectLater(
          harness.controller.updatePassword('valid-password-123'),
          throwsStateError,
        );
        expect(harness.repository.passwordUpdates, isEmpty);
      },
    );

    test('callback errors invalidate recovery state', () async {
      final harness = _RecoveryHarness();
      addTearDown(harness.dispose);
      harness.events.addError(
        const supabase.AuthPKCEGrantCodeExchangeError(
          'No code detected in query parameters.',
        ),
      );

      expect(harness.controller.state, PasswordRecoveryStatus.invalid);
    });

    test('unrelated stream errors are recoverable without a session', () async {
      final harness = _RecoveryHarness();
      addTearDown(harness.dispose);
      harness.events.addError(StateError('temporary auth stream failure'));

      expect(harness.controller.state, PasswordRecoveryStatus.recoverableError);
      expect(harness.controller.hasRecoverySession, isFalse);
      await expectLater(
        harness.controller.updatePassword('valid-password-123'),
        throwsStateError,
      );
      expect(harness.repository.passwordUpdates, isEmpty);
    });

    test(
      'valid recovery remains usable after an unrelated stream error',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );
        harness.events.addError(StateError('temporary auth stream failure'));

        expect(
          harness.controller.state,
          PasswordRecoveryStatus.recoverableError,
        );
        expect(harness.controller.hasRecoverySession, isTrue);

        await harness.controller.updatePassword('valid-password-123');

        expect(harness.repository.passwordUpdates, ['valid-password-123']);
        expect(harness.controller.state, PasswordRecoveryStatus.completed);
      },
    );

    test(
      'sign-out after a stream error invalidates the recovery session',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );
        harness.events.addError(StateError('temporary auth stream failure'));

        harness.events.add(const PasswordRecoveryEvent.sessionEnded());

        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
        expect(harness.controller.hasRecoverySession, isFalse);
      },
    );

    test(
      'account switch after a stream error invalidates the recovery session',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );
        harness.events.addError(StateError('temporary auth stream failure'));

        harness.events.add(
          const PasswordRecoveryEvent.sessionChanged(userId: 'user-b'),
        );

        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
        expect(harness.controller.hasRecoverySession, isFalse);
        await expectLater(
          harness.controller.updatePassword('valid-password-123'),
          throwsStateError,
        );
        expect(harness.repository.passwordUpdates, isEmpty);
      },
    );

    test(
      'password update succeeds only in a verified recovery session',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);

        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );
        await harness.controller.updatePassword('valid-password-123');

        expect(harness.repository.passwordUpdates, ['valid-password-123']);
        expect(harness.controller.state, PasswordRecoveryStatus.completed);
      },
    );

    test('failed password update preserves the recovery session', () async {
      final harness = _RecoveryHarness();
      addTearDown(harness.dispose);
      final error = StateError('password update failed');
      harness.repository.updateError = error;
      harness.events.add(
        const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
      );

      await expectLater(
        harness.controller.updatePassword('valid-password-123'),
        throwsA(same(error)),
      );

      expect(harness.controller.state, PasswordRecoveryStatus.ready);
    });

    test(
      'user switch immediately before the password write rejects the update',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);
        final beforeValidation = Completer<void>();
        harness.repository.beforePasswordValidation = beforeValidation;
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );

        final update = harness.controller.updatePassword('valid-password-123');
        expect(harness.controller.state, PasswordRecoveryStatus.updating);

        harness.repository.authenticatedUserId = 'user-b';
        harness.events.add(
          const PasswordRecoveryEvent.sessionChanged(userId: 'user-b'),
        );
        beforeValidation.complete();

        await expectLater(
          update,
          throwsA(isA<PasswordRecoverySessionChangedException>()),
        );
        expect(harness.repository.passwordUpdates, isEmpty);
        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
      },
    );

    test(
      'missing current user at the write boundary rejects the update',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);
        final beforeValidation = Completer<void>();
        harness.repository
          ..beforePasswordValidation = beforeValidation
          ..authenticatedUserId = null;
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );

        final update = harness.controller.updatePassword('valid-password-123');
        beforeValidation.complete();

        await expectLater(
          update,
          throwsA(isA<PasswordRecoverySessionChangedException>()),
        );
        expect(harness.repository.passwordUpdates, isEmpty);
        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
      },
    );

    test(
      'session end during an update prevents stale completion state',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);
        final updateCompleter = Completer<void>();
        final updateStarted = Completer<void>();
        harness.repository
          ..updateCompleter = updateCompleter
          ..updateStartedCompleter = updateStarted;
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );

        final update = harness.controller.updatePassword('valid-password-123');
        expect(harness.controller.state, PasswordRecoveryStatus.updating);
        await updateStarted.future;
        harness.events.add(const PasswordRecoveryEvent.sessionEnded());
        updateCompleter.complete();
        await update;

        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
      },
    );

    test(
      'stale update success after an account switch cannot restore recovery state',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);
        final updateCompleter = Completer<void>();
        final updateStarted = Completer<void>();
        harness.repository
          ..updateCompleter = updateCompleter
          ..updateStartedCompleter = updateStarted;
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );

        final update = harness.controller.updatePassword('valid-password-123');
        expect(harness.controller.state, PasswordRecoveryStatus.updating);
        await updateStarted.future;
        expect(harness.repository.passwordUpdates, ['valid-password-123']);

        harness.repository.authenticatedUserId = 'user-b';
        harness.events.add(
          const PasswordRecoveryEvent.sessionChanged(userId: 'user-b'),
        );
        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
        updateCompleter.complete();
        await update;

        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
      },
    );

    test(
      'stale update failure after an account switch cannot restore recovery state',
      () async {
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);
        final updateCompleter = Completer<void>();
        final updateStarted = Completer<void>();
        harness.repository
          ..updateCompleter = updateCompleter
          ..updateStartedCompleter = updateStarted;
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );

        final update = harness.controller.updatePassword('valid-password-123');
        await updateStarted.future;
        harness.repository.authenticatedUserId = 'user-b';
        harness.events.add(
          const PasswordRecoveryEvent.sessionChanged(userId: 'user-b'),
        );
        final error = StateError('stale update failed');
        updateCompleter.completeError(error);

        await expectLater(update, throwsA(same(error)));
        expect(harness.controller.state, PasswordRecoveryStatus.invalid);
      },
    );
  });

  group('NewPasswordScreen recoverable stream errors', () {
    testWidgets('shows safe recovery guidance without a verified session', (
      tester,
    ) async {
      _useLargeTestViewport(tester);
      final harness = _RecoveryHarness();
      addTearDown(harness.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: const MaterialApp(
            home: NewPasswordScreen(isInvalidLink: false),
          ),
        ),
      );
      harness.events.addError(StateError('temporary auth stream failure'));
      await tester.pumpAndSettle();

      expect(find.text('Unable to verify right now'), findsOneWidget);
      expect(find.text('Request a new link'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
    });

    testWidgets(
      'preserves the form and explains a transient issue when verified',
      (tester) async {
        _useLargeTestViewport(tester);
        final harness = _RecoveryHarness();
        addTearDown(harness.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: harness.container,
            child: const MaterialApp(
              home: NewPasswordScreen(isInvalidLink: false),
            ),
          ),
        );
        harness.events.add(
          const PasswordRecoveryEvent.recoverySessionReady(userId: 'user-a'),
        );
        harness.events.addError(StateError('temporary auth stream failure'));
        await tester.pumpAndSettle();

        expect(find.byType(TextFormField), findsNWidgets(2));
        expect(
          find.textContaining('A temporary authentication issue occurred.'),
          findsOneWidget,
        );
      },
    );
  });

  group('PasswordRecoveryValidation', () {
    test('requires a password of at least eight characters', () {
      expect(
        PasswordRecoveryValidation.validatePassword(null),
        'Password is required.',
      );
      expect(
        PasswordRecoveryValidation.validatePassword('short7'),
        'Password must be at least 8 characters.',
      );
      expect(PasswordRecoveryValidation.validatePassword('12345678'), isNull);
    });

    test('requires a matching confirmation', () {
      expect(
        PasswordRecoveryValidation.validateConfirmation('', 'new-password'),
        'Please confirm your password.',
      );
      expect(
        PasswordRecoveryValidation.validateConfirmation(
          'different-password',
          'new-password',
        ),
        'Passwords do not match.',
      );
      expect(
        PasswordRecoveryValidation.validateConfirmation(
          'new-password',
          'new-password',
        ),
        isNull,
      );
    });
  });

  group('password recovery link validation', () {
    test('accepts a PKCE code and rejects expired or incomplete links', () {
      expect(
        hasInvalidPasswordRecoveryLink(
          Uri.parse('app://auth/reset-password?code=one-time-code'),
        ),
        isFalse,
      );
      expect(
        hasInvalidPasswordRecoveryLink(
          Uri.parse('app://auth/reset-password?error_code=otp_expired'),
        ),
        isTrue,
      );
      expect(
        hasInvalidPasswordRecoveryLink(Uri.parse('app://auth/reset-password')),
        isTrue,
      );
    });
  });
}

supabase.Session _session(String userId) {
  return supabase.Session(
    accessToken: '',
    tokenType: 'bearer',
    user: supabase.User(
      id: userId,
      appMetadata: const {},
      userMetadata: null,
      aud: 'authenticated',
      createdAt: '2025-01-01T00:00:00Z',
    ),
  );
}
