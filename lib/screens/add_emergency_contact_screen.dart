import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_services.dart';
import '../models/api_exception.dart';
import '../models/emergency_contact.dart';
import '../models/emergency_contact_draft.dart';
import '../utils/form_validators.dart';
import '../widgets/auth_submit_button.dart';
import '../widgets/form_error_banner.dart';

/// Form for adding one emergency contact.
///
/// The fields mirror `com.accident.alert.dto.EmergencyContactRequest`, so the
/// client-side checks and the backend's `@NotBlank` / `@Pattern` / `@Email` /
/// `@Min(1) @Max(5)` agree. The driver id is not a field: it comes from the
/// session, which is what stops this form writing to another driver's account.
///
/// On success the created contact is popped back to the list screen, which
/// shows exactly what the backend stored - so the two can never disagree.
class AddEmergencyContactScreen extends StatefulWidget {
  const AddEmergencyContactScreen({
    super.key,
    required this.services,
    required this.driverId,
  });

  /// Shared app objects, supplied by the contacts screen.
  final AppServices services;

  /// The signed-in driver, taken from the session.
  final int driverId;

  @override
  State<AddEmergencyContactScreen> createState() =>
      _AddEmergencyContactScreenState();
}

class _AddEmergencyContactScreenState extends State<AddEmergencyContactScreen> {
  /// The priorities the backend accepts (`@Min(1) @Max(5)`).
  static const List<int> _priorities = <int>[1, 2, 3, 4, 5];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _relationshipController = TextEditingController();

  int _priority = 1;
  bool _isSubmitting = false;
  String? _errorMessage;

  /// Per-field rejections from the backend, keyed by the names the backend
  /// uses (`contactName`, `contactPhone`, `contactEmail`).
  Map<String, String> _serverFieldErrors = const <String, String>{};

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _relationshipController.dispose();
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
      final EmergencyContact created = await widget
          .services
          .emergencyContactService
          .add(
            widget.driverId,
            EmergencyContactDraft(
              contactName: _nameController.text,
              contactPhone: _phoneController.text,
              contactEmail: _emailController.text,
              relationship: _relationshipController.text,
              priority: _priority,
            ),
          );

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop(created);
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
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Add emergency contact')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'This person is told when an accident is detected and you '
                  'cannot respond.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 22),

                FormErrorBanner(message: _errorMessage),

                TextFormField(
                  controller: _nameController,
                  enabled: !_isSubmitting,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.name],
                  decoration: const InputDecoration(
                    labelText: 'Contact name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  validator: _validatedBy(
                    'contactName',
                    FormValidators.contactName,
                  ),
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _phoneController,
                  enabled: !_isSubmitting,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Phone number',
                    helperText: '10 digits, no country code.',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: _validatedBy(
                    'contactPhone',
                    FormValidators.contactPhone,
                  ),
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _emailController,
                  enabled: !_isSubmitting,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  autofillHints: const <String>[AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Email (optional)',
                    prefixIcon: Icon(Icons.alternate_email),
                  ),
                  validator: _validatedBy(
                    'contactEmail',
                    FormValidators.contactEmail,
                  ),
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _relationshipController,
                  enabled: !_isSubmitting,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Relationship (optional)',
                    helperText: 'For example wife, neighbour, doctor.',
                    prefixIcon: Icon(Icons.people_outline),
                  ),
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 16),

                DropdownButtonFormField<int>(
                  initialValue: _priority,
                  decoration: const InputDecoration(
                    labelText: 'Priority',
                    helperText: 'Lower is contacted sooner.',
                    prefixIcon: Icon(Icons.notifications_active_outlined),
                  ),
                  items: _priorities
                      .map(
                        (int value) => DropdownMenuItem<int>(
                          value: value,
                          child: Text(_priorityLabel(value)),
                        ),
                      )
                      .toList(),
                  onChanged: _isSubmitting
                      ? null
                      : (int? value) =>
                            setState(() => _priority = value ?? _priority),
                ),

                const SizedBox(height: 28),

                AuthSubmitButton(
                  label: 'Add contact',
                  isBusy: _isSubmitting,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Spells out what priority 1 means; the rest are just their number.
  static String _priorityLabel(int value) {
    return value == 1 ? '1 - first to be notified' : '$value';
  }
}
