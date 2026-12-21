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
}
