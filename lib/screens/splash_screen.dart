import 'package:flutter/material.dart';

import '../app_services.dart';
import '../models/auth_session.dart';
import '../widgets/app_logo.dart';
import '../widgets/startup_error_view.dart';
import 'home_screen.dart';
import 'login_screen.dart';

/// First screen shown on launch, and the owner of startup work.
///
/// It does two things before handing over:
///
/// 1. Reads (or creates) this installation's device id.
/// 2. Restores any saved session, which is what makes the login survive a
///    restart. `SessionStore` erases a token that has already expired, so a
///    dead session arrives here as null and the driver simply signs in again.
///
/// Routing on the result is the whole point: a driver who is already signed in
/// never sees the login form.
///
/// The screen has three states - working, ready, and failed. A failure is shown
/// to the user with a retry, rather than leaving them on a spinner forever.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.services});

  /// How long the splash stays visible even when startup finishes sooner.
  ///
  /// Startup is a couple of fast storage reads, so without a floor the branded
  /// screen would flicker for a few milliseconds and effectively never be
  /// seen. This gives the app identity a moment without making launches feel
  /// slow.
  static const Duration minimumDisplayTime = Duration(milliseconds: 1200);

  /// Shared app objects, built once by `main`.
  final AppServices services;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // Startup runs from initState because the splash is the entry point.
    // Nothing is stored on the splash itself, so there is nothing to dispose.
    _bootstrap();
  }

  /// Runs startup, then hands over to the next screen.
  Future<void> _bootstrap() async {
    try {
      // Started before the storage reads so the two overlap: the splash is
      // shown for the longer of "startup finished" and "minimum display time".
      final Future<void> minimumDisplay = Future<void>.delayed(
        SplashScreen.minimumDisplayTime,
      );

      final String deviceId = await widget.services.deviceIdProvider
          .getOrCreate();
      final AuthSession? session = await widget.services.authService
          .restoreSession();

      await minimumDisplay;

      // The widget may have been removed while we were awaiting.
      if (!mounted) {
        return;
      }

      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => _nextScreen(deviceId, session)),
      );
    } catch (_) {
      // The underlying platform error is deliberately not shown or logged: it
      // contains details the driver cannot act on. Retrying is what helps.
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
        _errorMessage =
            'The app could not read its secure storage on this device, so it '
            'cannot start up.';
      });
    }
  }

  /// A restored session skips the login form entirely.
  Widget _nextScreen(String deviceId, AuthSession? session) {
    if (session == null) {
      return LoginScreen(services: widget.services, deviceId: deviceId);
    }

    return HomeScreen(
      services: widget.services,
      deviceId: deviceId,
      session: session,
    );
  }

  void _retry() {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    _bootstrap();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: _buildContent(context),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final String? errorMessage = _errorMessage;

    if (errorMessage != null) {
      return StartupErrorView(
        title: 'Startup problem',
        message: errorMessage,
        onRetry: _retry,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppLogo(),
        const SizedBox(height: 44),
        if (_isLoading) const _SplashLoader(),
      ],
    );
  }
}

/// The spinner and caption shown while startup work is running.
class _SplashLoader extends StatelessWidget {
  const _SplashLoader();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        const SizedBox(height: 20),
        Text(
          'Starting up...',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
