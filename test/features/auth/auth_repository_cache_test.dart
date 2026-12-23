import 'dart:async';

import 'package:ai_personal_productivity_assistant/core/constants/storage_keys.dart';
import 'package:ai_personal_productivity_assistant/core/di/providers.dart';
import 'package:ai_personal_productivity_assistant/core/services/shared_preferences_service.dart';
import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:ai_personal_productivity_assistant/features/auth/domain/auth_user.dart';
import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SequenceAuthService implements AuthService {
  _SequenceAuthService(this.users, {this.signOutError, this.authEvents});

  final List<AuthUser> users;
  final Object? signOutError;
  final Stream<AuthUser?>? authEvents;
  int _nextUser = 0;
  bool localSessionEnded = false;

  @override
  Stream<AuthUser?> authStateChanges() =>
      authEvents ?? const Stream<AuthUser?>.empty();

  @override
  Future<AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    return users[_nextUser++];
  }

  @override
  Future<void> signOut() async {
    if (signOutError case final error?) {
      if (error is RemoteSignOutFailureAfterLocalSignOut) {
        localSessionEnded = true;
      }
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    localSessionEnded = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingRemovePreferencesService extends SharedPreferencesService {
  _FailingRemovePreferencesService(super.preferences, this.failedKey);

  final String failedKey;
  final List<String> attemptedKeys = [];

  @override
  Future<bool> remove(String key) async {
    attemptedKeys.add(key);
    if (key == failedKey) {
      throw StateError('Preference removal failed.');
    }
    return super.remove(key);
  }
}

void main() {
  test(
    'optional profile cache values are removed for the next account',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final service = _SequenceAuthService([
        AuthUser(
          uid: 'user-with-profile',
          email: 'profile@example.test',
          displayName: 'Profile User',
          photoUrl: 'https://example.test/avatar.png',
          createdAt: DateTime.utc(2025),
        ),
        AuthUser(
          uid: 'user-without-profile',
          email: 'plain@example.test',
          createdAt: DateTime.utc(2025),
        ),
      ]);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          authServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      final repository = container.read(authRepositoryProvider);

      await repository.signInWithEmailAndPassword(
        email: 'profile@example.test',
        password: 'test-password',
      );
      expect(
        preferences.getString(StorageKeys.authUserDisplayName),
        'Profile User',
      );
      expect(
        preferences.getString(StorageKeys.authUserPhotoUrl),
        'https://example.test/avatar.png',
      );

      await repository.signInWithEmailAndPassword(
        email: 'plain@example.test',
        password: 'test-password',
      );

      expect(preferences.getString(StorageKeys.authUserDisplayName), isNull);
      expect(preferences.getString(StorageKeys.authUserPhotoUrl), isNull);
      expect(repository.getCurrentUser()?.displayName, isNull);
      expect(repository.getCurrentUser()?.photoUrl, isNull);
    },
  );

  test('local sign-out clears cached profile after remote failure', () async {
    SharedPreferences.setMockInitialValues({
      StorageKeys.authUserUid: 'cached-user',
      StorageKeys.authUserEmail: 'cached@example.test',
      StorageKeys.authUserDisplayName: 'Cached User',
      StorageKeys.authUserPhotoUrl: 'https://example.test/avatar.png',
      StorageKeys.authUserProvider: 'email',
      StorageKeys.authUserCreatedAt: '2025-01-01T00:00:00.000Z',
    });
    final preferences = await SharedPreferences.getInstance();
    final remoteFailure = RemoteSignOutFailureAfterLocalSignOut(
      StateError('remote revocation failed'),
      StackTrace.current,
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        authServiceProvider.overrideWithValue(
          _SequenceAuthService(const [], signOutError: remoteFailure),
        ),
      ],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(authRepositoryProvider).signOut(),
      throwsA(same(remoteFailure)),
    );

    expect(preferences.getString(StorageKeys.authUserUid), isNull);
    expect(preferences.getString(StorageKeys.authUserDisplayName), isNull);
    expect(preferences.getString(StorageKeys.authUserPhotoUrl), isNull);
  });

  test(
    'local sign-out outcome survives profile-cache cleanup failure',
    () async {
      SharedPreferences.setMockInitialValues({
        StorageKeys.authUserUid: 'cached-user',
        StorageKeys.authUserEmail: 'cached@example.test',
        StorageKeys.authUserDisplayName: 'Cached User',
        StorageKeys.authUserPhotoUrl: 'https://example.test/avatar.png',
        StorageKeys.authUserProvider: 'email',
        StorageKeys.authUserCreatedAt: '2025-01-01T00:00:00.000Z',
      });
      final preferences = await SharedPreferences.getInstance();
      final cache = _FailingRemovePreferencesService(
        preferences,
        StorageKeys.authUserUid,
      );
      final service = _SequenceAuthService(const []);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesServiceProvider.overrideWithValue(cache),
          authServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      LocalSignOutCacheCleanupFailure? outcome;
      try {
        await container.read(authRepositoryProvider).signOut();
      } on LocalSignOutCacheCleanupFailure catch (error) {
        outcome = error;
      }

      expect(service.localSessionEnded, isTrue);
      expect(outcome, isNotNull);
      expect(outcome!.remoteSignOutFailure, isNull);
      expect(outcome.userMessage, contains('saved profile details'));
      expect(cache.attemptedKeys, [
        StorageKeys.authUserUid,
        StorageKeys.authUserEmail,
        StorageKeys.authUserDisplayName,
        StorageKeys.authUserPhotoUrl,
        StorageKeys.authUserProvider,
        StorageKeys.authUserCreatedAt,
      ]);
      expect(preferences.getString(StorageKeys.authUserUid), 'cached-user');
      expect(preferences.getString(StorageKeys.authUserEmail), isNull);
      expect(preferences.getString(StorageKeys.authUserDisplayName), isNull);
      expect(preferences.getString(StorageKeys.authUserPhotoUrl), isNull);
    },
  );

  test(
    'auth stream emits signed-out state before surfacing cache cleanup failure',
    () async {
      SharedPreferences.setMockInitialValues({
        StorageKeys.authUserUid: 'cached-user',
        StorageKeys.authUserEmail: 'cached@example.test',
      });
      final preferences = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesServiceProvider.overrideWithValue(
            _FailingRemovePreferencesService(
              preferences,
              StorageKeys.authUserUid,
            ),
          ),
          authServiceProvider.overrideWithValue(
            _SequenceAuthService(
              const [],
              authEvents: Stream<AuthUser?>.value(null),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final events = StreamIterator(
        container.read(authRepositoryProvider).authStateChanges(),
      );
      addTearDown(events.cancel);

      expect(await events.moveNext(), isTrue);
      expect(events.current, isNull);
      await expectLater(events.moveNext(), throwsA(isA<Exception>()));
    },
  );

  test('cache cleanup failure retains remote revocation uncertainty', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final remoteFailure = RemoteSignOutFailureAfterLocalSignOut(
      StateError('remote revocation failed'),
      StackTrace.current,
    );
    final service = _SequenceAuthService(const [], signOutError: remoteFailure);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesServiceProvider.overrideWithValue(
          _FailingRemovePreferencesService(
            preferences,
            StorageKeys.authUserUid,
          ),
        ),
        authServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);

    LocalSignOutCacheCleanupFailure? outcome;
    try {
      await container.read(authRepositoryProvider).signOut();
    } on LocalSignOutCacheCleanupFailure catch (error) {
      outcome = error;
    }

    expect(service.localSessionEnded, isTrue);
    expect(outcome?.remoteSignOutFailure, same(remoteFailure));
    expect(outcome?.userMessage, contains('remote sign-out could not be'));
    expect(outcome?.userMessage, contains('could not be cleared'));
  });

  test(
    'active-session sign-out failure preserves the cached profile',
    () async {
      SharedPreferences.setMockInitialValues({
        StorageKeys.authUserUid: 'active-user',
        StorageKeys.authUserEmail: 'active@example.test',
        StorageKeys.authUserDisplayName: 'Active User',
      });
      final preferences = await SharedPreferences.getInstance();
      final signOutError = StateError('local sign-out failed');
      final service = _SequenceAuthService(
        const [],
        signOutError: signOutError,
      );
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          authServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(authRepositoryProvider).signOut(),
        throwsA(same(signOutError)),
      );

      expect(service.localSessionEnded, isFalse);
      expect(preferences.getString(StorageKeys.authUserUid), 'active-user');
      expect(
        preferences.getString(StorageKeys.authUserDisplayName),
        'Active User',
      );
    },
  );
}
