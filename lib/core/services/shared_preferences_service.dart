import 'package:shared_preferences/shared_preferences.dart';

/// Thin wrapper around [SharedPreferences] for typed local storage access.
class SharedPreferencesService {
  SharedPreferencesService(this._preferences);

  final SharedPreferences _preferences;

  /// Reads a string value for [key], returning `null` when absent.
  String? getString(String key) => _preferences.getString(key);

  /// Persists a string [value] under [key].
  Future<bool> setString(String key, String value) {
    return _preferences.setString(key, value);
  }

  /// Reads a boolean value for [key], returning `null` when absent.
  bool? getBool(String key) => _preferences.getBool(key);

  /// Persists a boolean [value] under [key].
  Future<bool> setBool(String key, bool value) {
    return _preferences.setBool(key, value);
  }

  /// Removes the value stored under [key].
  Future<bool> remove(String key) => _preferences.remove(key);

  /// Clears all stored preferences.
  Future<bool> clear() => _preferences.clear();
}
