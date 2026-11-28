import 'dart:convert';

import '../models/api_exception.dart';

/// Turns an HTTP failure from the backend into an [ApiException].
///
/// The backend's error shape is fixed by
/// `com.accident.alert.exception.GlobalExceptionHandler`, which always returns
/// the same envelope as a success response:
///
/// ```json
/// { "success": false, "message": "Invalid email or password", "data": null }
/// ```
///
/// so the mapper mainly has to pick a category from the status code and make
/// the backend's wording presentable. It deliberately does not invent messages
/// when the backend supplied one - the driver sees what the server actually
/// said.
class ApiErrorMapper {
  // Prevents this class from being instantiated - it only holds constants and
  // static helpers.
  ApiErrorMapper._();

  /// Wrapper `GlobalExceptionHandler.handleGeneral` puts around every
  /// unexpected exception. Removed so the driver reads the real reason
  /// (`Email already registered`) instead of `Internal server error: ...`.
  static const String _internalErrorPrefix = 'Internal server error: ';

  /// Prefix `GlobalExceptionHandler.handleValidation` puts in front of its
  /// flattened field-error map.
  static const String _validationPrefix = 'Validation failed: ';

  /// The backend reports "already registered" as a 500 rather than a 409,
  /// because the services throw plain `RuntimeException` instead of the
  /// `DuplicateResourceException` the handler already knows about
  /// (ANALYSIS.md finding F3).
  ///
  /// Recognising that one phrase lets the register screen give correct advice -
  /// "that email is taken" rather than "the server broke, try again" - without
  /// the app having to pretend 500s are generally duplicates. If the backend
  /// is ever fixed to return 409, the 409 branch takes over and this can go.
  static const String _duplicatePhrase = 'already registered';

  /// Maps a received HTTP error response.
  static ApiException fromResponse({
    required int statusCode,
    required String body,
  }) {
    final String backendMessage = _extractMessage(body);
    final Map<String, String> fieldErrors = statusCode == 400
        ? _parseFieldErrors(backendMessage)
        : const <String, String>{};

    final ApiFailureKind kind = _kindFor(statusCode, backendMessage);
    final String message = kind == ApiFailureKind.validation
        ? _validationMessage(backendMessage, fieldErrors)
        : _tidy(backendMessage, fallback: _fallbackFor(kind));

    return ApiException(
      kind: kind,
      message: message,
      statusCode: statusCode,
      fieldErrors: fieldErrors,
    );
  }

  /// Maps a transport failure: no HTTP response was received at all.
  ///
  /// [timedOut] separates the two cases the driver can act on differently:
  /// waiting longer (timeout) versus checking that the backend is actually
  /// running (unreachable). Neither the raw exception nor the request URL is
  /// shown, because neither helps the driver.
  static ApiException fromTransportFailure({required bool timedOut}) {
    return timedOut
        ? const ApiException(
            kind: ApiFailureKind.timeout,
            message:
                'The server took too long to answer. Check your connection '
                'and try again.',
          )
        : const ApiException(
            kind: ApiFailureKind.network,
            message:
                'Could not reach the server. Check your connection, and make '
                'sure the backend is running.',
          );
  }

  /// Maps a 2xx response whose body could not be understood as the expected
  /// envelope. Reported as a server problem, because the app did everything
  /// right and still could not proceed.
  static const ApiException unreadableResponse = ApiException(
    kind: ApiFailureKind.server,
    message: 'The server sent a response the app could not read.',
  );

  static ApiFailureKind _kindFor(int statusCode, String backendMessage) {
    switch (statusCode) {
      case 400:
        return ApiFailureKind.validation;
      case 401:
      case 403:
        // 403 is what Spring Security returns for a missing or rejected token
        // when no authentication entry point is configured, so it means the
        // same thing to the app as 401.
        return ApiFailureKind.unauthorized;
      case 404:
        return ApiFailureKind.notFound;
      case 409:
        return ApiFailureKind.duplicate;
      default:
        if (statusCode >= 500) {
          return backendMessage.toLowerCase().contains(_duplicatePhrase)
              ? ApiFailureKind.duplicate
              : ApiFailureKind.server;
        }
        return ApiFailureKind.unknown;
    }
  }

  /// Reads the human-readable reason out of the response body.
  ///
  /// Returns an empty string when the body is missing, not JSON, or carries no
  /// message - which happens for failures raised inside the Spring Security
  /// filter chain, where the advice handler never runs.
  static String _extractMessage(String body) {
    if (body.trim().isEmpty) {
      return '';
    }

    try {
      final dynamic decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return '';
      }

      final dynamic message = decoded['message'];
      if (message is String && message.trim().isNotEmpty) {
        return message.trim();
      }

      final dynamic error = decoded['error'];
      return error is String ? error.trim() : '';
    } on FormatException {
      // An HTML error page from a proxy, for example.
      return '';
    }
  }

  /// Turns `Validation failed: {email=Invalid email format, phone=Phone must
  /// be exactly 10 digits}` into a field-keyed map.
  ///
  /// Best-effort by nature: the backend flattens its field errors into a
  /// single string, so a message containing `, ` or `=` would split wrongly.
  /// When that happens the map is simply empty and the raw message is shown
  /// instead - no information is lost.
  static Map<String, String> _parseFieldErrors(String backendMessage) {
    if (!backendMessage.startsWith(_validationPrefix)) {
      return const <String, String>{};
    }

    final String inner = backendMessage
        .substring(_validationPrefix.length)
        .trim();

    if (!inner.startsWith('{') || !inner.endsWith('}')) {
      return const <String, String>{};
    }

    final Map<String, String> errors = <String, String>{};
    for (final String pair in inner.substring(1, inner.length - 1).split(',')) {
      final List<String> halves = pair.split('=');
      if (halves.length == 2) {
        final String field = halves[0].trim();
        final String message = halves[1].trim();
        if (field.isNotEmpty && message.isNotEmpty) {
          errors[field] = message;
        }
      }
    }

    return errors;
  }

  /// Message shown for a 400.
  ///
  /// Prefers the individual field messages, joined into one sentence, because
  /// `Validation failed: {email=...}` on its own tells the driver nothing about
  /// what to type differently.
  static String _validationMessage(
    String backendMessage,
    Map<String, String> fieldErrors,
  ) {
    if (fieldErrors.isNotEmpty) {
      return fieldErrors.values.join(' ');
    }

    final String tidied = backendMessage
        .replaceFirst(_validationPrefix, '')
        .trim();

    return tidied.isEmpty
        ? 'Some of the details were not accepted. Please check them.'
        : tidied;
  }

  /// Strips the backend's internal prefixes, falling back when nothing is left.
  static String _tidy(String backendMessage, {required String fallback}) {
    if (backendMessage.isEmpty) {
      return fallback;
    }

    final String tidied = backendMessage.startsWith(_internalErrorPrefix)
        ? backendMessage.substring(_internalErrorPrefix.length).trim()
        : backendMessage;

    return tidied.isEmpty ? fallback : tidied;
  }

  static String _fallbackFor(ApiFailureKind kind) {
    switch (kind) {
      case ApiFailureKind.network:
        return 'Could not reach the server.';
      case ApiFailureKind.timeout:
        return 'The server took too long to answer.';
      case ApiFailureKind.unauthorized:
        return 'Your session is no longer valid. Please sign in again.';
      case ApiFailureKind.validation:
        return 'Some of the details were not accepted. Please check them.';
      case ApiFailureKind.duplicate:
        return 'That account already exists.';
      case ApiFailureKind.notFound:
        return 'That record does not exist.';
      case ApiFailureKind.server:
        return 'The server ran into a problem. Please try again.';
      case ApiFailureKind.unknown:
        return 'Something went wrong. Please try again.';
    }
  }
}
