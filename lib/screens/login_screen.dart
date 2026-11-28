import 'package:flutter/material.dart';

import '../app_services.dart';
import '../models/api_exception.dart';
import '../models/auth_session.dart';
import '../widgets/auth_scaffold.dart';
import '../widgets/auth_submit_button.dart';
import '../widgets/form_error_banner.dart';
import '../widgets/password_field.dart';
import '../utils/form_validators.dart';
import 'home_screen.dart';
import 'register_screen.dart';

/// Sign-in screen.
///
/// Talks to `POST /api/auth/login` through [AuthService]. On success the
/// session is already stored by the service, so this screen only has to move
/// the driver on to the home screen.
///
/// On failure the backend's own reason is shown in a [FormErrorBanner]. The
/// common case - a wrong password - comes back as HTTP 401 with
/// `Invalid email or password`, which is exactly what the driver should read.
/// Nothing is retried automatically: a rejected password is not a transient
/// error, and silently retrying it would just burn through attempts.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.services,
    required this.deviceId,
  });

  /// Shared app objects, supplied by the splash screen.
  final AppServices services;

  /// This installation's device id, carried through to the home screen.
  final String deviceId;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    // Guards against a double tap arriving before the first frame that shows
    // the button as busy.
    if (_isSubmitting) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final AuthSession session = await widget.services.authService.login(
        email: _emailController.text,
        password: _passwordController.text,
      );

      if (!mounted) {
        return;
      }

      _goHome(session);
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSubmitting = false;
        _errorMessage = error.message;
      });
    }
  }

  /// Opens the register screen and signs in if it succeeds.
  ///
  /// The register screen pops with the new session rather than navigating
  /// itself, so the stack never ends up with a login screen underneath the
  /// signed-in home screen.
  Future<void> _openRegister() async {
    final AuthSession? session = await Navigator.of(context).push<AuthSession>(
      MaterialPageRoute<AuthSession>(
        builder: (_) => RegisterScreen(
          services: widget.services,
          deviceId: widget.deviceId,
        ),
      ),
    );

    if (!mounted || session == null) {
      return;
    }

    _goHome(session);
  }

  /// Moves to the signed-in screen.
  ///
  /// Replaced, not pushed: signing in must not leave a back route to the login
  /// form. Both the direct sign-in and the register hand-off end here.
  void _goHome(AuthSession session) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => HomeScreen(
          services: widget.services,
          deviceId: widget.deviceId,
          session: session,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      // Deliberately not "Sign in": that is the button's label, and a heading
      // that repeats the action beneath it reads as two controls.
      title: 'Welcome back',
      subtitle: 'Use the account you registered on this phone.',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FormErrorBanner(message: _errorMessage),

            TextFormField(
              controller: _emailController,
              enabled: !_isSubmitting,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              autofillHints: const <String>[AutofillHints.email],
              decoration: const InputDecoration(
                labelText: 'Email',
                prefixIcon: Icon(Icons.alternate_email),
              ),
              validator: FormValidators.email,
            ),

            const SizedBox(height: 16),

            PasswordField(
              controller: _passwordController,
              enabled: !_isSubmitting,
              textInputAction: TextInputAction.done,
              validator: FormValidators.password,
              onSubmitted: _submit,
            ),

            const SizedBox(height: 28),

            AuthSubmitButton(
              label: 'Sign in',
              isBusy: _isSubmitting,
              onPressed: _submit,
            ),

            const SizedBox(height: 12),

            OutlinedButton(
              onPressed: _isSubmitting ? null : _openRegister,
              child: const Text('Create an account'),
            ),
          ],
        ),
      ),
    );
  }
}
