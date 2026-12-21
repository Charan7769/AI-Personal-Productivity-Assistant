import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supabase;

import '../domain/auth_user.dart' as domain;

/// Contract for Supabase-backed authentication operations.
abstract class AuthService {
  Stream<domain.AuthUser?> authStateChanges();

  Future<domain.AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  });

  Future<domain.AuthUser> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
  });

  Future<void> sendPasswordResetEmail(String email);

  Future<void> signOut();

  domain.AuthUser? getCurrentUser();
}

/// Production Supabase implementation of [AuthService].
class SupabaseAuthService implements AuthService {
  SupabaseAuthService({supabase.SupabaseClient? client})
    : _client = client ?? supabase.Supabase.instance.client;

  final supabase.SupabaseClient _client;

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
  Future<domain.AuthUser> registerWithEmailAndPassword({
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

    return _buildUser(user);
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    await _client.auth.resetPasswordForEmail(email.trim());
  }

  @override
  Future<void> signOut() async {
    await _client.auth.signOut();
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
