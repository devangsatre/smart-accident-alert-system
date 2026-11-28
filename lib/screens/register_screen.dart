import 'package:flutter/material.dart';

import '../app_services.dart';
import '../models/api_exception.dart';
import '../models/auth_session.dart';
import '../models/registration_details.dart';
import '../utils/form_validators.dart';
import '../widgets/auth_scaffold.dart';
import '../widgets/auth_submit_button.dart';
import '../widgets/form_error_banner.dart';
import '../widgets/password_field.dart';

/// Account creation screen.
///
/// The fields mirror `com.accident.alert.dto.DriverRegisterRequest` one for
/// one - including the two optional ones - so the form is exactly as capable
/// as the endpoint it posts to.
///
/// This screen does not navigate. On success it pops with the new
/// [AuthSession] and lets the login screen, which pushed it, put the
/// signed-in home screen on the stack. That keeps the back stack correct:
/// signing up must not leave a login form underneath.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({
    super.key,
    required this.services,
    required this.deviceId,
  });

  /// Shared app objects, supplied by the login screen.
  final AppServices services;

  /// This installation's device id. The backend stores it in a UNIQUE column,
  /// which is what binds the account to this phone.
  final String deviceId;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  /// The blood groups the form offers.
  ///
  /// The backend accepts any string here, so this is a UI convenience rather
  /// than a validation rule. A closed list beats free text because "B+" and
  /// "b positive" must not become two different values in the database.
  static const List<String> _bloodGroups = <String>[
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'O+',
    'O-',
  ];

  static const double _fieldSpacing = 16;

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  final TextEditingController _vehicleController = TextEditingController();

  String? _bloodGroup;
  bool _isSubmitting = false;
  String? _errorMessage;

  /// Per-field rejections from the backend, keyed by the names the backend
  /// uses (`name`, `email`, `phone`, `password`).
  ///
  /// These are shown on the fields themselves rather than in the banner: when
  /// the server names the field it disliked, that is more useful than a
  /// sentence listing everything.
  Map<String, String> _serverFieldErrors = const <String, String>{};

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _vehicleController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }

    // Field errors from the previous attempt are stale the moment the driver
    // tries again.
    setState(() => _serverFieldErrors = const <String, String>{});

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final AuthSession session = await widget.services.authService.register(
        RegistrationDetails(
          name: _nameController.text.trim(),
          email: _emailController.text.trim(),
          password: _passwordController.text,
          phone: _phoneController.text.trim(),
          deviceId: widget.deviceId,
          vehicleNumber: _vehicleController.text,
          bloodGroup: _bloodGroup,
        ),
      );

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop(session);
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isSubmitting = false;
        _serverFieldErrors = error.fieldErrors;
        // One or the other, never both: showing the same complaint twice on
        // one form reads like two separate problems.
        _errorMessage = error.fieldErrors.isEmpty ? error.message : null;
      });

      if (error.fieldErrors.isNotEmpty) {
        // Re-runs the validators, which now return the backend's messages.
        _formKey.currentState?.validate();
      }
    }
  }

  /// Wraps a local rule so a backend message for the same field wins.
  String? Function(String?) _validatedBy(
    String field,
    String? Function(String?) localRule,
  ) {
    return (String? value) => _serverFieldErrors[field] ?? localRule(value);
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Create your account',
      subtitle:
          'This phone becomes your registered device, so alerts can be tied '
          'to it.',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FormErrorBanner(message: _errorMessage),
            _buildNameField(),
            const SizedBox(height: _fieldSpacing),
            _buildEmailField(),
            const SizedBox(height: _fieldSpacing),
            _buildPhoneField(),
            const SizedBox(height: _fieldSpacing),
            _buildPasswordField(),
            const SizedBox(height: _fieldSpacing),
            _buildConfirmField(),
            const SizedBox(height: _fieldSpacing),
            _buildVehicleField(),
            const SizedBox(height: _fieldSpacing),
            _buildBloodGroupField(),
            const SizedBox(height: 28),
            AuthSubmitButton(
              label: 'Create account',
              isBusy: _isSubmitting,
              onPressed: _submit,
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _isSubmitting
                  ? null
                  : () => Navigator.of(context).pop(),
              child: const Text('Back to sign in'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNameField() {
    return TextFormField(
      controller: _nameController,
      enabled: !_isSubmitting,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      autofillHints: const <String>[AutofillHints.name],
      decoration: const InputDecoration(
        labelText: 'Full name',
        prefixIcon: Icon(Icons.person_outline),
      ),
      validator: _validatedBy('name', FormValidators.name),
    );
  }

  Widget _buildEmailField() {
    return TextFormField(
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
      validator: _validatedBy('email', FormValidators.email),
    );
  }

  Widget _buildPhoneField() {
    return TextFormField(
      controller: _phoneController,
      enabled: !_isSubmitting,
      keyboardType: TextInputType.phone,
      textInputAction: TextInputAction.next,
      autofillHints: const <String>[AutofillHints.telephoneNumber],
      decoration: const InputDecoration(
        labelText: 'Phone number',
        helperText: '10 digits, no country code.',
        prefixIcon: Icon(Icons.phone_outlined),
      ),
      validator: _validatedBy('phone', FormValidators.phone),
    );
  }

  Widget _buildPasswordField() {
    return PasswordField(
      controller: _passwordController,
      enabled: !_isSubmitting,
      label: 'Password',
      validator: _validatedBy('password', FormValidators.password),
    );
  }

  Widget _buildConfirmField() {
    return PasswordField(
      controller: _confirmController,
      enabled: !_isSubmitting,
      label: 'Confirm password',
      textInputAction: TextInputAction.done,
      validator: (String? value) => FormValidators.confirmPassword(
        value,
        _passwordController.text,
      ),
      onSubmitted: _submit,
    );
  }

  Widget _buildVehicleField() {
    return TextFormField(
      controller: _vehicleController,
      enabled: !_isSubmitting,
      textCapitalization: TextCapitalization.characters,
      textInputAction: TextInputAction.next,
      decoration: const InputDecoration(
        labelText: 'Vehicle number (optional)',
        prefixIcon: Icon(Icons.directions_car_outlined),
      ),
      // No local rule: the backend treats this as optional free text.
    );
  }

  Widget _buildBloodGroupField() {
    return DropdownButtonFormField<String>(
      initialValue: _bloodGroup,
      decoration: const InputDecoration(
        labelText: 'Blood group (optional)',
        prefixIcon: Icon(Icons.bloodtype_outlined),
      ),
      hint: const Text('Not specified'),
      items: _bloodGroups
          .map(
            (String group) =>
                DropdownMenuItem<String>(value: group, child: Text(group)),
          )
          .toList(),
      onChanged: _isSubmitting
          ? null
          : (String? value) => setState(() => _bloodGroup = value),
    );
  }
}
