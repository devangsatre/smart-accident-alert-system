/// Client-side field checks for the login and register forms.
///
/// These mirror the constraints on `LoginRequest`, `DriverRegisterRequest` and
/// `EmergencyContactRequest` in the backend:
///
/// | field                  | backend rule                   |
/// |------------------------|--------------------------------|
/// | name                   | `@NotBlank`                    |
/// | email                  | `@NotBlank` + `@Email`         |
/// | password               | `@NotBlank` + `@Size(min = 6)` |
/// | phone                  | `@NotBlank` + `^[0-9]{10}$`    |
/// | contactName            | `@NotBlank`                    |
/// | contactPhone           | `@NotBlank` + `^[0-9]{10}$`    |
/// | contactEmail           | `@Email`, optional             |
/// | relationship, priority | optional / `@Min(1) @Max(5)`   |
///
/// They exist to give instant feedback, not to be the authority: the backend
/// validates again on every request and its answer always wins. That is why
/// the email check is a pragmatic approximation rather than a full attempt to
/// reimplement RFC 5322 or Jakarta's `@Email`.
class FormValidators {
  // Prevents this class from being instantiated - it only holds helpers.
  FormValidators._();

  /// Matches `@Size(min = 6)` on `DriverRegisterRequest.password`.
  static const int minimumPasswordLength = 6;

  /// Matches `@Pattern(regexp = "^[0-9]{10}$")` on the backend's `phone`.
  static final RegExp _phonePattern = RegExp(r'^[0-9]{10}$');

  /// Deliberately loose: something, an `@`, something, a dot, something.
  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Full name. Required.
  static String? name(String? value) {
    if (_isBlank(value)) {
      return 'Enter your name.';
    }
    return null;
  }

  /// Email address. Required, and must look like an address.
  static String? email(String? value) {
    if (_isBlank(value)) {
      return 'Enter your email.';
    }
    if (!_emailPattern.hasMatch(value!.trim())) {
      return 'That does not look like an email address.';
    }
    return null;
  }

  /// Password. Required.
  ///
  /// Only the minimum length is checked here - login must accept whatever the
  /// driver already set, including passwords from before any rule changed.
  static String? password(String? value) {
    if (_isBlank(value)) {
      return 'Enter your password.';
    }
    if (value!.length < minimumPasswordLength) {
      return 'Use at least $minimumPasswordLength characters.';
    }
    return null;
  }

  /// Confirmation of a password being set. Required, and must match.
  static String? confirmPassword(String? value, String password) {
    if (_isBlank(value)) {
      return 'Re-enter your password.';
    }
    if (value != password) {
      return 'The two passwords do not match.';
    }
    return null;
  }

  /// 10-digit mobile number. Required.
  static String? phone(String? value) {
    if (_isBlank(value)) {
      return 'Enter your phone number.';
    }
    if (!_phonePattern.hasMatch(value!.trim())) {
      return 'Enter exactly 10 digits, for example 9876543210.';
    }
    return null;
  }

  /// Name of an emergency contact. Required.
  ///
  /// Separate from [name] only for the wording: "Enter the contact's name."
  /// says which name is wanted on a form that already has the driver's own.
  static String? contactName(String? value) {
    if (_isBlank(value)) {
      return "Enter the contact's name.";
    }
    return null;
  }

  /// 10-digit mobile number for an emergency contact. Required.
  static String? contactPhone(String? value) {
    if (_isBlank(value)) {
      return "Enter the contact's phone number.";
    }
    if (!_phonePattern.hasMatch(value!.trim())) {
      return 'Enter exactly 10 digits, for example 9876543210.';
    }
    return null;
  }

  /// Email of an emergency contact. Optional, but must look like an address.
  ///
  /// Optional because the backend's `contactEmail` carries `@Email` only - a
  /// contact with no email is still a contact, and the alerting path skips it.
  static String? contactEmail(String? value) {
    if (_isBlank(value)) {
      return null;
    }
    if (!_emailPattern.hasMatch(value!.trim())) {
      return 'That does not look like an email address.';
    }
    return null;
  }

  static bool _isBlank(String? value) => value == null || value.trim().isEmpty;
}
