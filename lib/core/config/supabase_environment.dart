class SupabaseEnvironment {
  const SupabaseEnvironment({required this.url, required this.anonKey});

  final String url;
  final String anonKey;

  factory SupabaseEnvironment.from(Map<String, String> values) {
    final url = values['SUPABASE_URL']?.trim();
    if (url == null || url.isEmpty) {
      throw const SupabaseEnvironmentException(
        'SUPABASE_URL is missing from assets/.env. Set it to your Supabase '
        'project URL; see the Local Development Setup section in README.md.',
      );
    }
    if (url.contains('YOUR_PROJECT_REF')) {
      throw const SupabaseEnvironmentException(
        'SUPABASE_URL still contains the example placeholder. Replace it with '
        'your Supabase project URL; see the Local Development Setup section '
        'in README.md.',
      );
    }

    final anonKey = values['SUPABASE_ANON_KEY']?.trim();
    if (anonKey == null || anonKey.isEmpty) {
      throw const SupabaseEnvironmentException(
        'SUPABASE_ANON_KEY is missing from assets/.env. Set it to your '
        'Supabase anon/publishable key; see the Local Development Setup '
        'section in README.md.',
      );
    }
    if (anonKey == 'YOUR_SUPABASE_ANON_KEY') {
      throw const SupabaseEnvironmentException(
        'SUPABASE_ANON_KEY still contains the example placeholder. Replace it '
        'with your Supabase anon/publishable key; see the Local Development '
        'Setup section in README.md.',
      );
    }

    return SupabaseEnvironment(url: url, anonKey: anonKey);
  }
}

class SupabaseEnvironmentException implements Exception {
  const SupabaseEnvironmentException(this.message);

  final String message;

  @override
  String toString() => message;
}
