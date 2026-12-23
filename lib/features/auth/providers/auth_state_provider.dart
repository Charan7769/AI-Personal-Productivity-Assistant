import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../models/user.dart';
import '../data/repositories/auth_repository.dart';
import '../domain/registration_result.dart';
import '../services/auth_service.dart';

/// Riverpod state provider for the current auth session.
class AuthStateNotifier extends StateNotifier<AsyncValue<User?>> {
  AuthStateNotifier(this._ref) : super(const AsyncValue.data(null)) {
    _initialize();
  }

  final Ref _ref;
  int _authOperationGeneration = 0;

  Future<void> _initialize() async {
    state = const AsyncValue.loading();
    final currentUser = _ref.read(authRepositoryProvider).getCurrentUser();
    state = AsyncValue.data(currentUser);
  }

  Future<User> signIn({required String email, required String password}) async {
    final operationGeneration = ++_authOperationGeneration;
    state = const AsyncValue.loading();
    try {
      final user = await _ref
          .read(authRepositoryProvider)
          .signInWithEmailAndPassword(email: email, password: password);
      if (operationGeneration == _authOperationGeneration) {
        state = AsyncValue.data(user);
      }
      return user;
    } catch (error, stackTrace) {
      if (operationGeneration == _authOperationGeneration) {
        state = AsyncValue.error(error, stackTrace);
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<RegistrationResult<User>> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final operationGeneration = ++_authOperationGeneration;
    state = const AsyncValue.loading();
    try {
      final result = await _ref
          .read(authRepositoryProvider)
          .registerWithEmailAndPassword(
            name: name,
            email: email,
            password: password,
          );
      if (operationGeneration == _authOperationGeneration) {
        state = AsyncValue.data(switch (result) {
          RegistrationAuthenticated<User>(:final user) => user,
          RegistrationPendingEmailConfirmation<User>() => null,
        });
      }
      return result;
    } catch (error, stackTrace) {
      if (operationGeneration == _authOperationGeneration) {
        state = AsyncValue.error(error, stackTrace);
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _ref.read(authRepositoryProvider).sendPasswordResetEmail(email);
  }

  Future<void> signOut() async {
    final operationGeneration = ++_authOperationGeneration;
    state = const AsyncValue.loading();
    try {
      await _ref.read(authRepositoryProvider).signOut();
      if (operationGeneration == _authOperationGeneration) {
        state = const AsyncValue.data(null);
      }
    } catch (error, stackTrace) {
      if (operationGeneration == _authOperationGeneration) {
        if (error is LocalSignOutCompletedException) {
          state = const AsyncValue.data(null);
          Error.throwWithStackTrace(error, stackTrace);
        }
        state = AsyncValue.error(error, stackTrace);
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
}

final authStateNotifierProvider =
    StateNotifierProvider<AuthStateNotifier, AsyncValue<User?>>((ref) {
      return AuthStateNotifier(ref);
    });
