import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/storage_keys.dart';
import '../../../../core/di/providers.dart';
import '../../../../core/services/shared_preferences_service.dart';
import '../../../../models/user.dart';
import '../../domain/auth_user.dart' as domain;
import '../../services/auth_service.dart';

/// Repository that bridges the auth domain with Supabase and local persistence.
class AuthRepository {
  AuthRepository(this._ref);

  final Ref _ref;

  AuthService get _service => _ref.read(authServiceProvider);
  SharedPreferencesService get _prefs => _ref.read(sharedPreferencesServiceProvider);

  Stream<User?> authStateChanges() {
    return _service.authStateChanges().asyncMap((authUser) async {
      if (authUser == null) {
        await _clearPersistedUser();
        return null;
      }

      await _persistUser(authUser);
      return _toDomainUser(authUser);
    });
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

  Future<User> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    final authUser = await _service.registerWithEmailAndPassword(
      name: name,
      email: email,
      password: password,
    );
    await _persistUser(authUser);
    return _toDomainUser(authUser);
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _service.sendPasswordResetEmail(email);
  }

  Future<void> signOut() async {
    await _service.signOut();
    await _clearPersistedUser();
  }

  Future<void> _persistUser(domain.AuthUser authUser) async {
    await _prefs.setString(StorageKeys.authUserUid, authUser.uid);
    await _prefs.setString(StorageKeys.authUserEmail, authUser.email);
    if (authUser.displayName != null) {
      await _prefs.setString(StorageKeys.authUserDisplayName, authUser.displayName!);
    }
    if (authUser.photoUrl != null) {
      await _prefs.setString(StorageKeys.authUserPhotoUrl, authUser.photoUrl!);
    }
    await _prefs.setString(StorageKeys.authUserProvider, authUser.provider);
    await _prefs.setString(
      StorageKeys.authUserCreatedAt,
      authUser.createdAt.toIso8601String(),
    );
  }

  Future<void> _clearPersistedUser() async {
    await _prefs.remove(StorageKeys.authUserUid);
    await _prefs.remove(StorageKeys.authUserEmail);
    await _prefs.remove(StorageKeys.authUserDisplayName);
    await _prefs.remove(StorageKeys.authUserPhotoUrl);
    await _prefs.remove(StorageKeys.authUserProvider);
    await _prefs.remove(StorageKeys.authUserCreatedAt);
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
