import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_sathi/app/hisab_sathi_app.dart';
import 'package:hisab_sathi/app/router.dart';
import 'package:hisab_sathi/core/database/app_database.dart';
import 'package:hisab_sathi/core/database/database_opener.dart';
import 'package:hisab_sathi/core/database/seed_data.dart';
import 'package:hisab_sathi/core/providers/app_providers.dart';
import 'package:hisab_sathi/core/security/encryption_key_service.dart';
import 'package:hisab_sathi/core/theme/app_theme.dart';
import 'package:hisab_sathi/core/utils/npr_formatter.dart';
import 'package:hisab_sathi/features/splash/presentation/splash_screen.dart';

Future<({AppDatabase db, InMemorySecretStore store})> _createSeededTestEnv() async {
  final store = InMemorySecretStore();
  final db = DatabaseOpener.openInMemoryDatabase();
  await LocalSeedData.seedIfEmpty(db);
  return (db: db, store: store);
}

void main() {
  group('NprFormatter (integer paisa)', () {
    test('formats amounts using Nepali lakh-crore comma grouping', () {
      expect(NprFormatter.format(12545000), 'रू 1,25,450');
      expect(NprFormatter.format(8500000), 'रू 85,000');
      expect(NprFormatter.format(120000), 'रू 1,200');
      expect(NprFormatter.format(500), 'रू 5');
      expect(NprFormatter.format(0), 'रू 0');
    });

    test('includes paisa when non-zero or requested', () {
      expect(NprFormatter.format(12545050), 'रू 1,25,450.50');
      expect(NprFormatter.format(120005), 'रू 1,200.05');
      expect(
        NprFormatter.format(50000, includePaisaIfZero: true),
        'रू 500.00',
      );
    });

    test('formats signed income and expense values accurately', () {
      expect(NprFormatter.format(-120000, showSign: true), '- रू 1,200');
      expect(NprFormatter.format(3500000, showSign: true), '+ रू 35,000');
    });
  });

  group('Phase 1 & Phase 2 UI Integration', () {
    testWidgets('Splash screen displays brand title and tagline', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const SplashScreen(autoNavigateDelay: null),
        ),
      );
      await tester.pump();

      expect(find.text('Hisab Sathi'), findsOneWidget);
      expect(
        find.text('Speak naturally.\nRecord accurately.\nUnderstand your money.'),
        findsOneWidget,
      );
    });

    testWidgets('Onboarding advances slides and skips to Auth', (tester) async {
      final env = await _createSeededTestEnv();
      addTearDown(env.db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secretStoreProvider.overrideWithValue(env.store),
            appDatabaseProvider.overrideWithValue(env.db),
          ],
          child: const HisabSathiApp(initialRoute: AppRoutes.onboarding),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your Personal\nFinance Companion'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Manage Your Shop\n& Udhaar Easily'), findsOneWidget);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.text('Welcome Back!'), findsOneWidget);
    });

    testWidgets('Auth screen toggles Login/Register and enters local dashboard', (
      tester,
    ) async {
      final env = await _createSeededTestEnv();
      addTearDown(env.db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secretStoreProvider.overrideWithValue(env.store),
            appDatabaseProvider.overrideWithValue(env.db),
          ],
          child: const HisabSathiApp(initialRoute: AppRoutes.auth),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Welcome Back!'), findsOneWidget);
      expect(find.text('Full Name'), findsNothing);

      await tester.tap(find.text('Register').first);
      await tester.pumpAndSettle();

      expect(find.text('Create Account'), findsWidgets);
      expect(find.text('Full Name'), findsOneWidget);

      await tester.tap(find.text('Login').first);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email or Phone Number'),
        'ram@gmail.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'secret123',
      );
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Login'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
      await tester.pumpAndSettle();

      expect(find.text('Hi, Ram Kumar 👋'), findsOneWidget);
      expect(find.text('Total Balance'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
      'Main Dashboard reads SQLite data, switches workspaces, and adds transaction',
      (tester) async {
        final env = await _createSeededTestEnv();
        addTearDown(env.db.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secretStoreProvider.overrideWithValue(env.store),
              appDatabaseProvider.overrideWithValue(env.db),
            ],
            child: const HisabSathiApp(initialRoute: AppRoutes.dashboard),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hi, Ram Kumar 👋'), findsOneWidget);
        expect(find.text('Total Balance'), findsOneWidget);
        expect(find.text('रू 1,25,450'), findsOneWidget);
        expect(find.text('रू 85,000'), findsOneWidget);
        expect(find.text('रू 32,500'), findsOneWidget);
        expect(find.text('Expense Alert'), findsOneWidget);
        expect(
          find.text("You've spent 72% of your monthly budget!"),
          findsOneWidget,
        );
        expect(find.text('Grocery Shopping'), findsOneWidget);
        expect(find.text('Personal'), findsOneWidget);

        // Toggle balance visibility
        await tester.tap(find.byIcon(Icons.visibility_outlined));
        await tester.pumpAndSettle();
        expect(find.text('रू ••••••'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.visibility_off_outlined));
        await tester.pumpAndSettle();

        // Record a real expense via TransactionFormScreen and verify SQLite balance updates
        await tester.ensureVisible(find.text('Add\nExpense'));
        await tester.tap(find.text('Add\nExpense'));
        await tester.pumpAndSettle();

        expect(find.text('Add Expense'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('tx_form_amount')),
          '500',
        );
        await tester.enterText(
          find.byKey(const ValueKey('tx_form_description')),
          'Momo Lunch',
        );
        await tester.ensureVisible(
          find.widgetWithText(ElevatedButton, 'Save Expense'),
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save Expense'));
        await tester.pumpAndSettle();

        expect(find.text('रू 1,24,950'), findsOneWidget);
        expect(find.text('Momo Lunch'), findsOneWidget);

        // Switch workspace to Business ("Small Shop")
        await tester.ensureVisible(find.text('Personal'));
        await tester.tap(find.text('Personal'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Small Shop'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        expect(find.text('रू 2,50,000'), findsOneWidget);
        expect(find.text('Sale to Customer'), findsOneWidget);
        expect(find.text('Momo Lunch'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );
  });
}
