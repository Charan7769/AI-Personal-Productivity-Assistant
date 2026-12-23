import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ai_personal_productivity_assistant/app.dart';
import 'package:ai_personal_productivity_assistant/core/constants/app_constants.dart';
import 'package:ai_personal_productivity_assistant/core/di/providers.dart';
import 'package:ai_personal_productivity_assistant/features/auth/data/repositories/auth_repository.dart';
import 'package:ai_personal_productivity_assistant/features/auth/services/auth_service.dart';
import 'package:ai_personal_productivity_assistant/models/user.dart';

class _WidgetAuthRepository extends AuthRepository {
  _WidgetAuthRepository(super.ref);

  @override
  Stream<PasswordRecoveryEvent> passwordRecoveryEvents() =>
      const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('App launches and shows splash screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final authEvents = StreamController<User?>.broadcast();
    addTearDown(authEvents.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...AppProviders.bootstrap(await SharedPreferences.getInstance()),
          authStateProvider.overrideWith((ref) => authEvents.stream),
          authRepositoryProvider.overrideWith(
            (ref) => _WidgetAuthRepository(ref),
          ),
        ],
        child: const App(),
      ),
    );

    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('AI Personal Productivity Assistant'), findsOneWidget);

    await tester.pump(AppConstants.splashDuration);
    await tester.pumpAndSettle();
  });
}
