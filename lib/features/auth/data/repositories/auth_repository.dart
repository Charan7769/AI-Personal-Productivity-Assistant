import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/storage_keys.dart';
import '../../../../core/di/providers.dart';
import '../../../../core/services/shared_preferences_service.dart';
import '../../../../models/user.dart';
import '../../domain/auth_user.dart' as domain;
import '../../domain/registration_result.dart';
import '../../services/auth_service.dart';

/// Repository that bridges the auth domain with Supabase and local persistence.
class AuthRepository {
  AuthRepository(this._ref);

  final Ref _ref;

  AuthService get _service => _ref.read(authServiceProvider);
  SharedPreferencesService get _prefs =>
      _ref.read(sharedPreferencesServiceProvider);

  Stream<User?> authStateChanges() async* {
    await for (final authUser in _service.authStateChanges()) {
      if (authUser == null) {
        yield null;
        await _clearPersistedUser();
        continue;
      }

      await _persistUser(authUser);
      yield _toDomainUser(authUser);
    }
  }

  User? getCurrentUser() {
    final uid = _prefs.getString(StorageKeys.authUserUid);
    final email = _prefs.getString(StorageKeys.authUserEmail);

    if (uid == null || uid.isEmpty || email == null || email.isEmpty) {
      return null;
    }

    return User(
      uid: uid,
      email: email,
      displayName: _prefs.getString(StorageKeys.authUserDisplayName),
      photoUrl: _prefs.getString(StorageKeys.authUserPhotoUrl),
      provider: _prefs.getString(StorageKeys.authUserProvider) ?? 'email',
      createdAt: _prefs.getString(StorageKeys.authUserCreatedAt) != null
          ? DateTime.tryParse(_prefs.getString(StorageKeys.authUserCreatedAt)!)
          : null,
    );
  }

  Future<User> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final authUser = await _service.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    await _persistUser(authUser);
    return _toDomainUser(authUser);
  }

  Future<RegistrationResult<User>> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    final result = await _service.registerWithEmailAndPassword(
      name: name,
      email: email,
      password: password,
    );
    switch (result) {
      case RegistrationAuthenticated<domain.AuthUser>(:final user):
        await _persistUser(user);
        return RegistrationAuthenticated(_toDomainUser(user));
      case RegistrationPendingEmailConfirmation<domain.AuthUser>():
        await _clearPersistedUser();
        return const RegistrationPendingEmailConfirmation();
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _service.sendPasswordResetEmail(email);
  }

  Stream<PasswordRecoveryEvent> passwordRecoveryEvents() {
    return _service.passwordRecoveryEvents();
  }

  Future<void> updatePassword(
    String password, {
    required String expectedUserId,
  }) async {
    await _service.updatePassword(password, expectedUserId: expectedUserId);
  }

  Future<void> signOut() async {
    RemoteSignOutFailureAfterLocalSignOut? remoteSignOutFailure;
    try {
      await _service.signOut();
    } on RemoteSignOutFailureAfterLocalSignOut catch (error) {
      remoteSignOutFailure = error;
    }

    try {
      await _clearPersistedUser();
    } on _ProfileCacheCleanupFailure catch (error, stackTrace) {
      Error.throwWithStackTrace(
        LocalSignOutCacheCleanupFailure(
          cleanupError: error,
          stackTrace: stackTrace,
          remoteSignOutFailure: remoteSignOutFailure,
        ),
        stackTrace,
      );
    }

    if (remoteSignOutFailure != null) {
      Error.throwWithStackTrace(
        remoteSignOutFailure,
        remoteSignOutFailure.stackTrace,
      );
    }
  }

  Future<void> _persistUser(domain.AuthUser authUser) async {
    await _prefs.setString(StorageKeys.authUserUid, authUser.uid);
    await _prefs.setString(StorageKeys.authUserEmail, authUser.email);
    await _persistOptionalString(
      StorageKeys.authUserDisplayName,
      authUser.displayName,
    );
    await _persistOptionalString(
      StorageKeys.authUserPhotoUrl,
      authUser.photoUrl,
    );
    await _prefs.setString(StorageKeys.authUserProvider, authUser.provider);
    await _prefs.setString(
      StorageKeys.authUserCreatedAt,
      authUser.createdAt.toIso8601String(),
    );
  }

  Future<void> _persistOptionalString(String key, String? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }

  Future<void> _clearPersistedUser() async {
    final failures = <({Object error, StackTrace stackTrace})>[];
    for (final key in [
      StorageKeys.authUserUid,
      StorageKeys.authUserEmail,
      StorageKeys.authUserDisplayName,
      StorageKeys.authUserPhotoUrl,
      StorageKeys.authUserProvider,
      StorageKeys.authUserCreatedAt,
    ]) {
      try {
        await _prefs.remove(key);
      } catch (error, stackTrace) {
        failures.add((error: error, stackTrace: stackTrace));
      }
    }
    if (failures.isNotEmpty) {
      Error.throwWithStackTrace(
        _ProfileCacheCleanupFailure(failures),
        failures.first.stackTrace,
      );
    }
  }

  User _toDomainUser(domain.AuthUser authUser) {
    return User(
      uid: authUser.uid,
      email: authUser.email,
      displayName: authUser.displayName,
      photoUrl: authUser.photoUrl,
      provider: authUser.provider,
      createdAt: authUser.createdAt,
    );
  }
}

class _ProfileCacheCleanupFailure implements Exception {
  const _ProfileCacheCleanupFailure(this.failures);

  final List<({Object error, StackTrace stackTrace})> failures;

  @override
  String toString() =>
      'One or more cached profile fields could not be removed.';
}

final authServiceProvider = Provider<AuthService>((ref) {
  return SupabaseAuthService();
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref);
});

final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

final currentUserProvider = Provider<User?>((ref) {
  return ref.watch(authStateProvider).valueOrNull;
});
