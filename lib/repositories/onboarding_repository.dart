import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/storage_keys.dart';
import '../core/di/providers.dart';

/// Persists and reads onboarding completion state from local storage.
class OnboardingRepository {
  OnboardingRepository(this._ref);

  final Ref _ref;

  /// Returns `true` when the user has completed onboarding.
  bool isOnboardingCompleted() {
    return _ref
            .read(sharedPreferencesServiceProvider)
            .getBool(StorageKeys.onboardingCompleted) ??
        false;
  }

  /// Marks onboarding as completed in local storage.
  Future<void> completeOnboarding() async {
    await _ref
        .read(sharedPreferencesServiceProvider)
        .setBool(StorageKeys.onboardingCompleted, true);
  }
}

/// Provides an [OnboardingRepository] instance.
final onboardingRepositoryProvider = Provider<OnboardingRepository>((ref) {
  return OnboardingRepository(ref);
});
