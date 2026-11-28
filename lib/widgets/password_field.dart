import 'package:flutter/material.dart';

/// A password input with a show/hide control.
///
/// Both the login and register screens need exactly this, so the obscure
/// state and the toggle live here instead of being repeated - and duplicated
/// twice more for the register screen's confirmation field.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.validator,
    this.label = 'Password',
    this.enabled = true,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
  });

  /// Owned by the screen, so it can read the typed value on submit.
  final TextEditingController controller;

  /// Field-level check, usually from `FormValidators`.
  final String? Function(String?) validator;

  /// Visible label, for example `Password` or `Confirm password`.
  final String label;

  /// False while the form is submitting.
  final bool enabled;

  /// Keyboard action button, e.g. "next" or "done".
  final TextInputAction textInputAction;

  /// Called when the keyboard action button is pressed.
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _isObscured = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: _isObscured,
      textInputAction: widget.textInputAction,
      // Tells the platform password manager what this field is, so it can
      // offer to save or fill the credential.
      autofillHints: const <String>[AutofillHints.password],
      decoration: InputDecoration(
        labelText: widget.label,
        prefixIcon: const Icon(Icons.lock_outline),
        suffixIcon: IconButton(
          icon: Icon(
            _isObscured
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
          ),
          tooltip: _isObscured ? 'Show password' : 'Hide password',
          onPressed: () => setState(() => _isObscured = !_isObscured),
        ),
      ),
      validator: widget.validator,
      onFieldSubmitted: (_) => widget.onSubmitted?.call(),
    );
  }
}
