import 'dart:async';

import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:ai_personal_productivity_assistant/features/auth/domain/registration_result.dart';
import 'package:ai_personal_productivity_assistant/features/auth/providers/auth_state_provider.dart';
import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:ai_personal_productivity_assistant/models/user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(super.ref, {this.initialUser});

  final User? initialUser;
  final signInUser = const User(
    uid: 'signed-in',
    email: 'sign-in@example.test',
  );
  final registeredUser = const User(
    uid: 'registered',
    email: 'register@example.test',
  );
  RegistrationResult<User> registrationResult = RegistrationAuthenticated<User>(
    const User(uid: 'registered', email: 'register@example.test'),
  );

  Object? signInError;
  StackTrace? signInStackTrace;
  Object? registerError;
  StackTrace? registerStackTrace;
  Object? signOutError;
  StackTrace? signOutStackTrace;
  Completer<User>? signInCompleter;
  int signInCalls = 0;
  int registerCalls = 0;
  int signOutCalls = 0;

  @override
  User? getCurrentUser() => initialUser;

  @override
  Future<User> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    signInCalls++;
    if (signInCompleter case final completer?) {
      return completer.future;
    }
    if (signInError case final error?) {
      Error.throwWithStackTrace(error, signInStackTrace ?? StackTrace.current);
    }
    return signInUser;
  }

  @override
  Future<RegistrationResult<User>> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    registerCalls++;
    if (registerError case final error?) {
      Error.throwWithStackTrace(
        error,
        registerStackTrace ?? StackTrace.current,
      );
    }
    return registrationResult;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (signOutError case final error?) {
      Error.throwWithStackTrace(error, signOutStackTrace ?? StackTrace.current);
    }
  }
}

class _AuthHarness {
  _AuthHarness({User? initialUser}) {
    late _FakeAuthRepository fakeRepository;
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWith((ref) {
          fakeRepository = _FakeAuthRepository(ref, initialUser: initialUser);
          return fakeRepository;
        }),
      ],
    );
    notifier = container.read(authStateNotifierProvider.notifier);
    repository = fakeRepository;
  }

  late final ProviderContainer container;
  late final AuthStateNotifier notifier;
  late final _FakeAuthRepository repository;

  void dispose() => container.dispose();
}

void _expectErrorState(
  AuthStateNotifier notifier,
  Object error,
  StackTrace stackTrace,
) {
  expect(notifier.state.hasError, isTrue);
  expect(notifier.state.error, same(error));
  expect(notifier.state.stackTrace, same(stackTrace));
}

void main() {
  group('AuthStateNotifier', () {
    test('signIn stores and returns the authenticated user', () async {
      final harness = _AuthHarness();
      addTearDown(harness.dispose);

      final user = await harness.notifier.signIn(
        email: 'sign-in@example.test',
        password: 'not-a-real-password',
      );

      expect(user, same(harness.repository.signInUser));
      expect(harness.notifier.state.valueOrNull, same(user));
      expect(harness.repository.signInCalls, 1);
    });

    test(
      'signIn exposes failure state and rethrows with its original trace',
      () async {
        final harness = _AuthHarness();
        addTearDown(harness.dispose);
        final error = StateError('sign-in failed');
        final stackTrace = StackTrace.current;
        harness.repository
          ..signInError = error
          ..signInStackTrace = stackTrace;

        await expectLater(
          harness.notifier.signIn(
            email: 'sign-in@example.test',
            password: 'not-a-real-password',
          ),
          throwsA(same(error)),
        );

        _expectErrorState(harness.notifier, error, stackTrace);
        expect(harness.repository.signInCalls, 1);
      },
    );

    test(
      'late signIn success does not replace a newer registration state',
      () async {
        final harness = _AuthHarness();
        addTearDown(harness.dispose);
        final signInCompleter = Completer<User>();
        harness.repository.signInCompleter = signInCompleter;

        final signIn = harness.notifier.signIn(
          email: 'sign-in@example.test',
          password: 'not-a-real-password',
        );
        final registration = await harness.notifier.register(
          name: 'Test User',
          email: 'register@example.test',
          password: 'not-a-real-password',
        );
        expect(registration, isA<RegistrationAuthenticated<User>>());

        signInCompleter.complete(harness.repository.signInUser);
        await signIn;

        expect(
          harness.notifier.state.valueOrNull,
          same(harness.repository.registeredUser),
        );
      },
    );

    test(
      'late signIn failure does not replace a newer registration state',
      () async {
        final harness = _AuthHarness();
        addTearDown(harness.dispose);
        final signInCompleter = Completer<User>();
        harness.repository.signInCompleter = signInCompleter;
        final signIn = harness.notifier.signIn(
          email: 'sign-in@example.test',
          password: 'not-a-real-password',
        );
        final registration = await harness.notifier.register(
          name: 'Test User',
          email: 'register@example.test',
          password: 'not-a-real-password',
        );
        expect(registration, isA<RegistrationAuthenticated<User>>());
        final error = StateError('stale sign-in failure');
        final stackTrace = StackTrace.current;

        signInCompleter.completeError(error, stackTrace);
        await expectLater(signIn, throwsA(same(error)));

        expect(
          harness.notifier.state.valueOrNull,
          same(harness.repository.registeredUser),
        );
      },
    );

    test('register stores and returns the created user', () async {
      final harness = _AuthHarness();
      addTearDown(harness.dispose);

      final result = await harness.notifier.register(
        name: 'Test User',
        email: 'register@example.test',
        password: 'not-a-real-password',
      );

      expect(result, isA<RegistrationAuthenticated<User>>());
      if (result case RegistrationAuthenticated<User>(:final user)) {
        expect(user, same(harness.repository.registeredUser));
      } else {
        fail('Expected an authenticated registration result.');
      }
      expect(
        harness.notifier.state.valueOrNull,
        same(harness.repository.registeredUser),
      );
      expect(harness.repository.registerCalls, 1);
    });

    test(
      'register leaves auth state signed out while confirmation is pending',
      () async {
        final harness = _AuthHarness();
        addTearDown(harness.dispose);
        harness.repository.registrationResult =
            const RegistrationPendingEmailConfirmation<User>();

        final result = await harness.notifier.register(
          name: 'Test User',
          email: 'register@example.test',
          password: 'not-a-real-password',
        );

        expect(result, isA<RegistrationPendingEmailConfirmation<User>>());
        expect(harness.notifier.state, const AsyncData<User?>(null));
        expect(harness.repository.registerCalls, 1);
      },
    );

    test(
      'register exposes failure state and rethrows with its original trace',
      () async {
        final harness = _AuthHarness();
        addTearDown(harness.dispose);
        final error = StateError('registration failed');
        final stackTrace = StackTrace.current;
        harness.repository
          ..registerError = error
          ..registerStackTrace = stackTrace;

        await expectLater(
          harness.notifier.register(
            name: 'Test User',
            email: 'register@example.test',
            password: 'not-a-real-password',
          ),
          throwsA(same(error)),
        );

        _expectErrorState(harness.notifier, error, stackTrace);
        expect(harness.repository.registerCalls, 1);
      },
    );

    test(
      'signOut clears the notifier state after repository success',
      () async {
        final user = const User(
          uid: 'signed-in',
          email: 'sign-in@example.test',
        );
        final harness = _AuthHarness(initialUser: user);
        addTearDown(harness.dispose);
        expect(harness.notifier.state.valueOrNull, same(user));

        await harness.notifier.signOut();

        expect(harness.notifier.state, const AsyncData<User?>(null));
        expect(harness.notifier.state.valueOrNull, isNull);
        expect(harness.repository.signOutCalls, 1);
      },
    );

    test(
      'signOut exposes failure state and rethrows with its original trace',
      () async {
        final user = const User(
          uid: 'signed-in',
          email: 'sign-in@example.test',
        );
        final harness = _AuthHarness(initialUser: user);
        addTearDown(harness.dispose);
        final error = StateError('sign-out failed');
        final stackTrace = StackTrace.current;
        harness.repository
          ..signOutError = error
          ..signOutStackTrace = stackTrace;

        await expectLater(harness.notifier.signOut(), throwsA(same(error)));

        _expectErrorState(harness.notifier, error, stackTrace);
        expect(harness.notifier.state.valueOrNull, isNull);
        expect(harness.repository.signOutCalls, 1);
      },
    );

    test(
      'signOut clears notifier state when local sign-out completed remotely uncertain',
      () async {
        final harness = _AuthHarness(
          initialUser: const User(
            uid: 'signed-in',
            email: 'sign-in@example.test',
          ),
        );
        addTearDown(harness.dispose);
        final error = RemoteSignOutFailureAfterLocalSignOut(
          StateError('remote revocation failed'),
          StackTrace.current,
        );
        harness.repository.signOutError = error;

        await expectLater(harness.notifier.signOut(), throwsA(same(error)));

        expect(harness.notifier.state, const AsyncData<User?>(null));
        expect(harness.repository.signOutCalls, 1);
      },
    );

    test(
      'signOut clears notifier state when profile-cache cleanup fails after local sign-out',
      () async {
        final harness = _AuthHarness(
          initialUser: const User(
            uid: 'signed-in',
            email: 'sign-in@example.test',
          ),
        );
        addTearDown(harness.dispose);
        final error = LocalSignOutCacheCleanupFailure(
          cleanupError: StateError('profile-cache cleanup failed'),
          stackTrace: StackTrace.current,
        );
        harness.repository.signOutError = error;

        await expectLater(harness.notifier.signOut(), throwsA(same(error)));

        expect(harness.notifier.state, const AsyncData<User?>(null));
        expect(harness.repository.signOutCalls, 1);
      },
    );
  });
}
