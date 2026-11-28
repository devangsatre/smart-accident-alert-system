/// Why a backend call failed, in terms the UI can act on.
///
/// The backend returns a small, fixed set of status codes (see
/// `ANALYSIS.md` section 8 and the Spring `GlobalExceptionHandler`), so they
/// are mapped to a closed set of kinds here rather than being passed around
/// as raw integers. The login and register screens switch on [kind] to decide
/// what to tell the driver.
enum ApiFailureKind {
  /// The server could not be reached at all (wrong host, server not running,
  /// no network). Retrying later is worthwhile.
  network,

  /// The server was reached but did not answer within
  /// [AppConfig.apiTimeout]. Also worth retrying.
  timeout,

  /// 401/403 - the credentials were rejected, or a stored token is no longer
  /// accepted. The driver has to sign in again.
  unauthorized,

  /// 400 - the backend rejected the request body. [ApiException.fieldErrors]
  /// carries the per-field messages when the backend supplied them.
  validation,

  /// 409, or a duplicate reported by the backend another way - the email,
  /// phone or device id is already registered.
  duplicate,

  /// 404 - the requested record does not exist.
  notFound,

  /// 5xx - the backend failed. Not the driver's fault and usually worth a
  /// retry.
  server,

  /// Anything else, including a response the app could not parse.
  unknown,
}

/// A failed backend call.
///
/// Carries a message already written for a human, so screens can render
/// [message] directly instead of mapping error codes themselves.
class ApiException implements Exception {
  const ApiException({
    required this.kind,
    required this.message,
    this.statusCode,
    this.fieldErrors = const <String, String>{},
  });

  /// Category used for control flow (retry, sign out, highlight a field).
  final ApiFailureKind kind;

  /// Plain-language explanation, safe to show to the driver.
  final String message;

  /// HTTP status, when a response was actually received.
  final int? statusCode;

  /// Per-field validation messages, keyed by the JSON field name the backend
  /// reported (for example `email` or `password`).
  final Map<String, String> fieldErrors;

  /// True when the stored session is no longer usable and the app must send
  /// the driver back to the login screen.
  bool get requiresSignIn => kind == ApiFailureKind.unauthorized;

  /// True when the same request could reasonably succeed later, so the UI can
  /// offer a retry instead of only an explanation.
  bool get isRetryable =>
      kind == ApiFailureKind.network ||
      kind == ApiFailureKind.timeout ||
      kind == ApiFailureKind.server;

  @override
  String toString() => 'ApiException(${kind.name}, $message)';
}
