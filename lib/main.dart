import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/di/providers.dart';

Future<void> _loadEnvironment() async {
  try {
    await dotenv.load(fileName: 'assets/.env');
    debugPrint('✅ Environment file loaded successfully.');
  } catch (e, stackTrace) {
    debugPrint('❌ Failed to load assets/.env');
    debugPrint('Error: $e');
    debugPrintStack(stackTrace: stackTrace);

    throw Exception(
      'Unable to load assets/.env.\n'
      'Make sure:\n'
      '1. The file exists at assets/.env\n'
      '2. pubspec.yaml contains:\n'
      '   flutter:\n'
      '     assets:\n'
      '       - assets/.env\n'
      '3. Run:\n'
      '   flutter clean\n'
      '   flutter pub get',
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
  final supabaseUrl = dotenv.env['SUPABASE_URL'];
  final supabaseAnonKey = dotenv.env['SUPABASE_ANON_KEY'];

  if (supabaseUrl == null || supabaseUrl.trim().isEmpty) {
    throw Exception('SUPABASE_URL is missing from assets/.env');
  }

  if (supabaseAnonKey == null || supabaseAnonKey.trim().isEmpty) {
    throw Exception('SUPABASE_ANON_KEY is missing from assets/.env');
  }

  // Initialize Supabase
  await Supabase.initialize(
    url: supabaseUrl.trim(),
    publishableKey: supabaseAnonKey.trim(),
  );

  debugPrint('✅ Supabase initialized successfully.');

  runApp(
    ProviderScope(
      overrides: AppProviders.bootstrap(sharedPreferences),
      child: const App(),
    ),
  );
}
