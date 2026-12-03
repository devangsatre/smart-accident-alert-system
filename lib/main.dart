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
  // Required before `AppServices()` is constructed, not merely before `runApp`.
  //
  // `AppServices` builds `TtsAlertAudio`, whose constructor creates a
  // `FlutterTts`, and `FlutterTts` registers a `MethodChannel` handler - which
  // reads `ServicesBinding.instance`. Without the binding already up, that read
  // throws `Null check operator used on a null value` inside `main`, `runApp` is
  // never reached, and the release app sits on the native launch screen forever:
  // no first frame, no error the driver can see, no dashboard.
  //
  // Widget tests never caught this because `testWidgets` initialises the binding
  // itself, so `AppServices()` was always constructed with a binding present -
  // the one difference between the test harness and a real cold start.
  WidgetsFlutterBinding.ensureInitialized();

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
