import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import '../../../core/constants/app_routes.dart';
import '../domain/auth_user.dart' as domain;
import '../domain/registration_result.dart';

enum PasswordRecoveryEventType {
  recoverySessionReady,
  invalidLink,
  recoverableStreamError,
  sessionEnded,
  sessionChanged,
}

class PasswordRecoverySessionChangedException implements Exception {
  const PasswordRecoverySessionChangedException();

  @override
  String toString() => 'The password recovery session is no longer valid.';
}

abstract interface class LocalSignOutCompletedException implements Exception {
  String get userMessage;
}

class RemoteSignOutFailureAfterLocalSignOut
    implements LocalSignOutCompletedException {
  const RemoteSignOutFailureAfterLocalSignOut(this.cause, this.stackTrace);

  final Object cause;
  final StackTrace stackTrace;

  @override
  String get userMessage =>
      'You are signed out on this device, but remote sign-out '
      'could not be confirmed.';

  @override
  String toString() =>
      'Local sign-out completed, but remote sign-out could not be confirmed.';
}

class LocalSignOutCacheCleanupFailure
    implements LocalSignOutCompletedException {
  const LocalSignOutCacheCleanupFailure({
    required this.cleanupError,
    required this.stackTrace,
    this.remoteSignOutFailure,
  });

  final Object cleanupError;
  final StackTrace stackTrace;
  final RemoteSignOutFailureAfterLocalSignOut? remoteSignOutFailure;

  @override
  String get userMessage => remoteSignOutFailure == null
      ? 'You are signed out on this device, but saved profile details could '
            'not be cleared.'
      : 'You are signed out on this device, but remote sign-out could not be '
            'confirmed and saved profile details could not be cleared.';

  @override
  String toString() => 'Local sign-out completed, but profile cleanup failed.';
}

class PasswordRecoveryEvent {
  const PasswordRecoveryEvent.recoverySessionReady({required this.userId})
    : type = PasswordRecoveryEventType.recoverySessionReady;

  const PasswordRecoveryEvent.invalidLink()
    : type = PasswordRecoveryEventType.invalidLink,
      userId = null;

  const PasswordRecoveryEvent.recoverableStreamError()
    : type = PasswordRecoveryEventType.recoverableStreamError,
      userId = null;

  const PasswordRecoveryEvent.sessionEnded()
    : type = PasswordRecoveryEventType.sessionEnded,
      userId = null;

  const PasswordRecoveryEvent.sessionChanged({required this.userId})
    : type = PasswordRecoveryEventType.sessionChanged;

  final PasswordRecoveryEventType type;
  final String? userId;
}

PasswordRecoveryEvent? passwordRecoveryEventFromAuthState(
  supabase.AuthState authState,
) {
  switch (authState.event) {
    case supabase.AuthChangeEvent.passwordRecovery:
      final userId = authState.session?.user.id;
      return userId == null
          ? const PasswordRecoveryEvent.invalidLink()
          : PasswordRecoveryEvent.recoverySessionReady(userId: userId);
    case supabase.AuthChangeEvent.signedOut:
      return const PasswordRecoveryEvent.sessionEnded();
    case supabase.AuthChangeEvent.signedIn:
    case supabase.AuthChangeEvent.userUpdated:
      final userId = authState.session?.user.id;
      return userId == null
          ? null
          : PasswordRecoveryEvent.sessionChanged(userId: userId);
    default:
      return null;
  }
}

PasswordRecoveryEvent passwordRecoveryEventFromAuthStreamError(Object error) {
  if (_isInvalidRecoveryCallbackError(error)) {
    return const PasswordRecoveryEvent.invalidLink();
  }
  return const PasswordRecoveryEvent.recoverableStreamError();
}

bool _isInvalidRecoveryCallbackError(Object error) {
  if (error is supabase.AuthPKCEGrantCodeExchangeError) {
    return true;
  }
  if (error is! supabase.AuthException) {
    return false;
  }

  const recoveryErrorCodes = {
    'bad_code_verifier',
    'flow_state_expired',
    'flow_state_not_found',
    'otp_expired',
  };
  return recoveryErrorCodes.contains(error.code) ||
      recoveryErrorCodes.contains(error.statusCode) ||
      error.message == 'Code verifier could not be found in local storage.';
}

/// Contract for Supabase-backed authentication operations.
abstract class AuthService {
  Stream<domain.AuthUser?> authStateChanges();

  Stream<PasswordRecoveryEvent> passwordRecoveryEvents();

  Future<domain.AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  });

  Future<RegistrationResult<domain.AuthUser>> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
  });

  Future<void> sendPasswordResetEmail(String email);

  Future<void> updatePassword(
    String password, {
    required String expectedUserId,
  });

  Future<void> signOut();

  domain.AuthUser? getCurrentUser();
}

/// Production Supabase implementation of [AuthService].
class SupabaseAuthService implements AuthService {
  SupabaseAuthService({supabase.SupabaseClient? client})
    : _client = client ?? supabase.Supabase.instance.client;

  final supabase.SupabaseClient _client;

  @override
  Stream<PasswordRecoveryEvent> passwordRecoveryEvents() {
    return _client.auth.onAuthStateChange.transform(
      StreamTransformer<supabase.AuthState, PasswordRecoveryEvent>.fromHandlers(
        handleData: (authState, sink) {
          final recoveryEvent = passwordRecoveryEventFromAuthState(authState);
          if (recoveryEvent != null) {
            sink.add(recoveryEvent);
          }
        },
        handleError: (Object error, StackTrace stackTrace, sink) {
          sink.add(passwordRecoveryEventFromAuthStreamError(error));
        },
      ),
    );
  }

  @override
  Stream<domain.AuthUser?> authStateChanges() {
    return _client.auth.onAuthStateChange.map((event) {
      if (kDebugMode) {
        debugPrint(
          '[SupabaseAuth] event=${event.event}; '
          'hasSession=${event.session != null}',
        );
      }
      final user = event.session?.user;
      if (user == null) {
        return null;
      }

      final metadata = user.userMetadata ?? <String, dynamic>{};
      final createdAt = DateTime.parse(user.createdAt);

      return domain.AuthUser(
        uid: user.id,
        email: user.email ?? '',
        displayName: metadata['full_name']?.toString(),
        photoUrl: metadata['avatar_url']?.toString(),
        provider: 'email',
        createdAt: createdAt,
      );
    });
  }

  @override
  Future<domain.AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final response = await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );

    final user = response.user;
    if (user == null) {
      throw supabase.AuthException('Unable to sign in.');
    }

    return _buildUser(user);
  }

  @override
  Future<RegistrationResult<domain.AuthUser>> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    final response = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'full_name': name.trim()},
    );

    final user = response.user;
    if (user == null) {
      throw supabase.AuthException('Unable to create account.');
    }

    if (response.session == null) {
      return const RegistrationPendingEmailConfirmation();
    }

    return RegistrationAuthenticated(_buildUser(user));
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    final redirectTo = kIsWeb
        ? Uri.base.resolve(AppRoutes.passwordRecovery).toString()
        : AppRoutes.passwordRecoveryRedirectUri;
    await _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: redirectTo,
    );
  }

  @override
  Future<void> updatePassword(
    String password, {
    required String expectedUserId,
  }) async {
    if (_client.auth.currentUser?.id != expectedUserId) {
      throw const PasswordRecoverySessionChangedException();
    }

    await _client.auth.updateUser(supabase.UserAttributes(password: password));
  }

  @override
  Future<void> signOut() async {
    final hadLocalSession = _client.auth.currentSession != null;
    try {
      await _client.auth.signOut();
    } catch (error, stackTrace) {
      if (hadLocalSession && _client.auth.currentSession == null) {
        Error.throwWithStackTrace(
          RemoteSignOutFailureAfterLocalSignOut(error, stackTrace),
          stackTrace,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  @override
  domain.AuthUser? getCurrentUser() {
    final user = _client.auth.currentUser;
    if (user == null) {
      return null;
    }

    return _buildUser(user);
  }

  domain.AuthUser _buildUser(supabase.User user) {
    final metadata = user.userMetadata ?? <String, dynamic>{};
    final createdAt = DateTime.parse(user.createdAt);

    return domain.AuthUser(
      uid: user.id,
      email: user.email ?? '',
      displayName: metadata['full_name']?.toString(),
      photoUrl: metadata['avatar_url']?.toString(),
      provider: 'email',
      createdAt: createdAt,
    );
  }
}
