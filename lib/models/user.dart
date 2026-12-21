import 'package:equatable/equatable.dart';

/// Lightweight user model used by authentication UI flows.
class User extends Equatable {
  const User({
    required this.email,
    this.uid,
    this.displayName,
    this.photoUrl,
    this.provider = 'email',
    this.createdAt,
  });

  final String email;
  final String? uid;
  final String? displayName;
  final String? photoUrl;
  final String provider;
  final DateTime? createdAt;

  /// Returns the best available display name for greetings.
  String get greetingName {
    if (displayName != null && displayName!.trim().isNotEmpty) {
      return displayName!.trim();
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
