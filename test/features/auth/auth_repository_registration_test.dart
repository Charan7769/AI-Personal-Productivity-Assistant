import 'package:ai_personal_productivity_assistant/core/constants/storage_keys.dart';
import 'package:ai_personal_productivity_assistant/core/di/providers.dart';
import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:ai_personal_productivity_assistant/features/auth/domain/auth_user.dart';
import 'package:ai_personal_productivity_assistant/features/auth/domain/registration_result.dart';
import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:ai_personal_productivity_assistant/models/user.dart' as model;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PendingRegistrationService implements AuthService {
  @override
  Future<RegistrationResult<AuthUser>> registerWithEmailAndPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    return const RegistrationPendingEmailConfirmation<AuthUser>();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('pending registration does not cache the unverified user', () async {
    SharedPreferences.setMockInitialValues({
      StorageKeys.authUserUid: 'previous-user',
      StorageKeys.authUserEmail: 'previous@example.test',
      StorageKeys.authUserDisplayName: 'Previous User',
      StorageKeys.authUserPhotoUrl: 'https://example.test/avatar.png',
      StorageKeys.authUserProvider: 'email',
      StorageKeys.authUserCreatedAt: '2024-01-01T00:00:00.000Z',
    });
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        authServiceProvider.overrideWithValue(_PendingRegistrationService()),
      ],
    );
    addTearDown(container.dispose);

    final result = await container
        .read(authRepositoryProvider)
        .registerWithEmailAndPassword(
          name: 'Test User',
          email: 'registration@example.test',
          password: 'valid-password',
        );

    expect(result, isA<RegistrationPendingEmailConfirmation<model.User>>());
    expect(container.read(authRepositoryProvider).getCurrentUser(), isNull);
    expect(preferences.getString(StorageKeys.authUserUid), isNull);
    expect(preferences.getString(StorageKeys.authUserEmail), isNull);
  });
}
