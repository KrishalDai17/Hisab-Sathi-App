import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import 'router.dart';

/// Root MaterialApp configuration for Hisab Sathi.
class HisabSathiApp extends StatelessWidget {
  const HisabSathiApp({
    super.key,
    this.initialRoute = AppRoutes.splash,
  });

  final String initialRoute;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hisab Sathi',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      initialRoute: initialRoute,
      onGenerateInitialRoutes: (routeName) => [
        AppRouter.onGenerateRoute(RouteSettings(name: routeName)),
      ],
      onGenerateRoute: AppRouter.onGenerateRoute,
    );
  }
}
