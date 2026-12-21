import 'package:equatable/equatable.dart';

/// Domain model for a Supabase-authenticated user.
class AuthUser extends Equatable {
  const AuthUser({
    required this.uid,
    required this.email,
    this.displayName,
    this.photoUrl,
    this.provider = 'email',
    required this.createdAt,
  });

  final String uid;
  final String email;
  final String? displayName;
  final String? photoUrl;
  final String provider;
  final DateTime createdAt;

  String get displayNameOrFallback {
    final value = displayName?.trim();
    if (value != null && value.isNotEmpty) {
      return value;
    }

    final localPart = email.split('@').first;
    if (localPart.isEmpty) {
      return 'User';
    }

    return localPart[0].toUpperCase() + localPart.substring(1);
  }

  @override
  List<Object?> get props => [uid, email, displayName, photoUrl, provider, createdAt];
}
