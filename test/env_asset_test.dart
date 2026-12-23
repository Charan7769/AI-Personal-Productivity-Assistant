import 'package:ai_personal_productivity_assistant/core/config/supabase_environment.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('dotenv loads the bundled environment asset', (tester) async {
    await dotenv.load(fileName: 'assets/.env');

    expect(dotenv.env['SUPABASE_URL'], isNotEmpty);
    expect(dotenv.env['SUPABASE_ANON_KEY'], isNotEmpty);
    expect(dotenv.env.containsKey('GEMINI_API_KEY'), isFalse);
  });

  test('example placeholders are rejected with actionable errors', () {
    expect(
      () => SupabaseEnvironment.from({
        'SUPABASE_URL': 'https://YOUR_PROJECT_REF.supabase.co',
        'SUPABASE_ANON_KEY': 'YOUR_SUPABASE_ANON_KEY',
      }),
      throwsA(isA<SupabaseEnvironmentException>()),
    );
    expect(
      () => SupabaseEnvironment.from({
        'SUPABASE_URL': 'https://example.supabase.co',
        'SUPABASE_ANON_KEY': 'YOUR_SUPABASE_ANON_KEY',
      }),
      throwsA(isA<SupabaseEnvironmentException>()),
    );
  });

  test('configured values are trimmed before Supabase initialization', () {
    final configuration = SupabaseEnvironment.from({
      'SUPABASE_URL': ' https://example.supabase.co ',
      'SUPABASE_ANON_KEY': ' example-publishable-key ',
    });

    expect(configuration.url, 'https://example.supabase.co');
    expect(configuration.anonKey, 'example-publishable-key');
  });
}
