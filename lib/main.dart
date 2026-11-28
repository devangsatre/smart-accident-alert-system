import 'package:flutter/material.dart';

import 'app_services.dart';
import 'screens/splash_screen.dart';
import 'utils/app_config.dart';
import 'utils/app_theme.dart';

/// Entry point.
///
/// Builds the app's long-lived objects once, then gets out of the way. All
/// startup work - reading the device id and restoring any saved session -
/// happens in [SplashScreen], which keeps first-launch logic out of `main`.
void main() {
  runApp(AccidentAlertApp(services: AppServices()));
}

/// The root widget: theme for the whole app and the first screen to show.
class AccidentAlertApp extends StatelessWidget {
  const AccidentAlertApp({super.key, required this.services});

  /// Storage, HTTP and auth, passed down to every screen that needs them.
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,

      // Material 3 is the default in current Flutter, but the theme file sets
      // it explicitly so the intent is visible.
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,

      home: SplashScreen(services: services),
    );
  }
}
