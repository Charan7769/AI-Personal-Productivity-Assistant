import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_environment.dart';
import 'core/di/providers.dart';

Future<void> _loadEnvironment() async {
  try {
    await dotenv.load(fileName: 'assets/.env');
    debugPrint('✅ Environment file loaded successfully.');
  } catch (_) {
    debugPrint(
      'Unable to load assets/.env. Check the local setup instructions.',
    );
    throw Exception(
      'Unable to load assets/.env. Create it from assets/.env.example, '
      'replace its placeholders with your Supabase project URL and anon key, '
      'then restart the app.',
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load environment variables
  await _loadEnvironment();

  // Initialize SharedPreferences
  final sharedPreferences = await SharedPreferences.getInstance();

  // Read Supabase credentials
  final supabaseEnvironment = SupabaseEnvironment.from(dotenv.env);

  // Initialize Supabase
  await Supabase.initialize(
    url: supabaseEnvironment.url,
    publishableKey: supabaseEnvironment.anonKey,
  );

  debugPrint('✅ Supabase initialized successfully.');

  runApp(
    ProviderScope(
      overrides: AppProviders.bootstrap(sharedPreferences),
      child: const App(),
    ),
  );
}
