import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/shared_preferences_service.dart';

/// Provides the initialized [SharedPreferences] instance.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'SharedPreferences must be initialized in main() before use.',
  );
});

/// Provides a [SharedPreferencesService] backed by local storage.
final sharedPreferencesServiceProvider = Provider<SharedPreferencesService>(
  (ref) {
    final preferences = ref.watch(sharedPreferencesProvider);
    return SharedPreferencesService(preferences);
  },
);

/// Re-exports service providers for convenient dependency injection.
abstract final class AppProviders {
  static List<Override> bootstrap(SharedPreferences preferences) {
    return [
      sharedPreferencesProvider.overrideWithValue(preferences),
    ];
  }
}
