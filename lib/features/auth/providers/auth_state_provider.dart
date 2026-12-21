import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../models/user.dart';
import '../data/repositories/auth_repository.dart';

/// Riverpod state provider for the current auth session.
class AuthStateNotifier extends StateNotifier<AsyncValue<User?>> {
  AuthStateNotifier(this._ref) : super(const AsyncValue.data(null)) {
    _initialize();
  }

  final Ref _ref;

  Future<void> _initialize() async {
    state = const AsyncValue.loading();
    final currentUser = _ref.read(authRepositoryProvider).getCurrentUser();
    state = AsyncValue.data(currentUser);
  }

  Future<User> signIn({required String email, required String password}) async {
    state = const AsyncValue.loading();
    final user = await _ref.read(authRepositoryProvider).signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    state = AsyncValue.data(user);
    return user;
  }

  Future<User> register({required String name, required String email, required String password}) async {
    state = const AsyncValue.loading();
    final user = await _ref.read(authRepositoryProvider).registerWithEmailAndPassword(
      name: name,
      email: email,
      password: password,
    );
    state = AsyncValue.data(user);
    return user;
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _ref.read(authRepositoryProvider).sendPasswordResetEmail(email);
  }

  Future<void> signOut() async {
    state = const AsyncValue.loading();
    await _ref.read(authRepositoryProvider).signOut();
    state = const AsyncValue.data(null);
  }
}

final authStateNotifierProvider = StateNotifierProvider<AuthStateNotifier, AsyncValue<User?>>((ref) {
  return AuthStateNotifier(ref);
});
