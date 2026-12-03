import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/driver_profile_controller.dart';
import '../models/driver_profile.dart';
import '../models/driver_profile_update.dart';
import '../utils/form_validators.dart';
import '../widgets/auth_submit_button.dart';
import '../widgets/form_error_banner.dart';

/// The edit form for the signed-in driver's own profile.
///
/// Pre-fills every editable field from the profile the display screen already
/// loaded, so "save" is a genuine replacement of the four values rather than a
/// patch that silently clears what was not typed. That matters because
/// `PUT /api/driver/me` is a full replacement: a field left out of the body
/// would be cleared on the server.
///
/// Only the four editable fields have controls here. `email`, `deviceId`, `id`
/// and `isActive` are shown as context but are not inputs, mirroring
/// `DriverProfileUpdateRequest` - the backend has no setter for them, so
/// offering a box that cannot possibly change anything would be a lie.
///
/// The save goes through [DriverProfileController], which the display screen
/// holds too. A successful save therefore updates the cards behind this form
/// with the record the *server* stored, before this route even pops.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.controller});

  /// The same controller the display screen is listening to.
  final DriverProfileController controller;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _vehicleController;

  /// The selected blood group, or null for "not set".
  String? _bloodGroup;

  /// Per-field rejections from the backend, keyed by the JSON names it uses
  /// (`name`, `phone`, `vehicleNumber`, `bloodGroup`).
  Map<String, String> _serverFieldErrors = const <String, String>{};

  /// True while the save is in flight, so the button cannot be pressed twice.
  bool _isSaving = false;

  /// The message shown above the fields, or null when there is nothing to say.
  String? _errorMessage;

  @override
  void initState() {
    super.initState();

    final DriverProfile? profile = widget.controller.profile;

    _nameController = TextEditingController(text: profile?.name ?? '');
    _phoneController = TextEditingController(text: profile?.phone ?? '');
    _vehicleController = TextEditingController(
      text: profile?.vehicleNumber ?? '',
    );
    _bloodGroup = profile?.bloodGroup;

    // A rejection from a previous attempt is about fields the driver has not
    // re-submitted yet, so it must not be shown against this fresh form.
    widget.controller.clearError();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _vehicleController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) {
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
      _isSaving = true;
      _errorMessage = null;
    });

    final DriverProfileUpdate update = DriverProfileUpdate(
      name: _nameController.text,
      phone: _phoneController.text,
      vehicleNumber: _vehicleController.text,
      bloodGroup: _bloodGroup ?? '',
    );

    final bool saved = await widget.controller.save(update);

    if (!mounted) {
      return;
    }

    if (saved) {
      // True tells the display screen to confirm the change. The controller
      // already holds the stored record, so nothing has to be passed back.
      Navigator.of(context).pop(true);
      return;
    }

    final Map<String, String> fieldErrors =
        widget.controller.error?.fieldErrors ?? const <String, String>{};

    setState(() {
      _isSaving = false;
      _serverFieldErrors = fieldErrors;
      // One or the other, never both: the same complaint shown twice on one
      // form reads like two separate problems.
      _errorMessage = fieldErrors.isEmpty
          ? (widget.controller.error?.message ?? 'Could not save your profile.')
          : null;
    });

    if (fieldErrors.isNotEmpty) {
      // Re-runs the validators, which now return the backend's wording.
      _formKey.currentState?.validate();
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
    final DriverProfile? profile = widget.controller.profile;

    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'These are the details the emergency alerts use to reach '
                  'you. Your email, device and account status cannot be '
                  'changed here.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                if (profile != null)
                  Text(
                    'Signed in as ${profile.email}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 18),

                FormErrorBanner(message: _errorMessage),

                TextFormField(
                  controller: _nameController,
                  enabled: !_isSaving,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const <String>[AutofillHints.name],
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  validator: _validatedBy('name', FormValidators.name),
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _phoneController,
                  enabled: !_isSaving,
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
                  validator: _validatedBy('phone', FormValidators.phone),
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _vehicleController,
                  enabled: !_isSaving,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  inputFormatters: <TextInputFormatter>[
                    LengthLimitingTextInputFormatter(
                      FormValidators.maximumVehicleNumberLength,
                    ),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Vehicle number (optional)',
                    helperText: 'Leave blank to remove it.',
                    prefixIcon: Icon(Icons.directions_car_outlined),
                  ),
                  validator: _validatedBy(
                    'vehicleNumber',
                    FormValidators.vehicleNumber,
                  ),
                  onFieldSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 16),

                DropdownButtonFormField<String?>(
                  initialValue: _bloodGroup,
                  decoration: const InputDecoration(
                    labelText: 'Blood group (optional)',
                    prefixIcon: Icon(Icons.bloodtype_outlined),
                  ),
                  items: <DropdownMenuItem<String?>>[
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Not set'),
                    ),
                    ...FormValidators.bloodGroups.map(
                      (String group) => DropdownMenuItem<String?>(
                        value: group,
                        child: Text(group),
                      ),
                    ),
                  ],
                  onChanged: _isSaving
                      ? null
                      : (String? value) => setState(() => _bloodGroup = value),
                  validator: _validatedBy(
                    'bloodGroup',
                    FormValidators.bloodGroup,
                  ),
                ),

                const SizedBox(height: 28),

                AuthSubmitButton(
                  label: 'Save changes',
                  isBusy: _isSaving,
                  onPressed: _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
