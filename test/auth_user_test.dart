import 'package:ai_personal_productivity_assistant/features/authentication/domain/auth_user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthUser', () {
    test('uses the display name when it is available', () {
      final user = AuthUser(
        uid: 'uid',
        email: 'person@example.com',
        displayName: 'Ada Lovelace',
        createdAt: DateTime(2024),
      );

      expect(user.greetingName, 'Ada Lovelace');
    });

    test('falls back to a formatted email local part', () {
      final user = AuthUser(
        uid: 'uid',
        email: 'grace@example.com',
        createdAt: DateTime(2024),
      );

      expect(user.greetingName, 'Grace');
    });
  });
}
