import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_sathi/app/hisab_sathi_app.dart';
import 'package:hisab_sathi/app/router.dart';
import 'package:hisab_sathi/core/theme/app_theme.dart';
import 'package:hisab_sathi/core/utils/npr_formatter.dart';
import 'package:hisab_sathi/features/splash/presentation/splash_screen.dart';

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

  group('Phase 1 UI Screens', () {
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
      await tester.pumpWidget(
        const HisabSathiApp(initialRoute: AppRoutes.onboarding),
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

    testWidgets('Auth screen toggles Login/Register and navigates on valid submit', (
      tester,
    ) async {
      await tester.pumpWidget(
        const HisabSathiApp(initialRoute: AppRoutes.auth),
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
    });

    testWidgets('Main Dashboard displays sample data and toggles balance mask', (
      tester,
    ) async {
      await tester.pumpWidget(
        const HisabSathiApp(initialRoute: AppRoutes.dashboard),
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
      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.text('Recent Transactions'), findsOneWidget);
      expect(find.text('Grocery Shopping'), findsOneWidget);
      expect(find.text('- रू 1,200'), findsOneWidget);

      // Toggle balance visibility
      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pumpAndSettle();

      expect(find.text('रू ••••••'), findsOneWidget);
      expect(find.text('रू 1,25,450'), findsNothing);

      // Switch bottom navigation tab to Business preview
      await tester.tap(find.text('Business'));
      await tester.pumpAndSettle();
      expect(find.text('Business Accounting'), findsOneWidget);
    });
  });
}
