import 'dart:convert';

/// Reads the expiry time out of a JWT **without verifying it**.
///
/// Why this is safe and why it is not a security hole:
///
/// * A JWT is `header.payload.signature`, and the payload is plain
///   base64url-encoded JSON - readable by anyone, including this app. The
///   *secret* is what makes the signature, and that never leaves the backend
///   (`jwt.secret` in `application.properties`).
/// * This function only answers "when does this token stop being valid?" so
///   the app can avoid starting up into a signed-in state with a dead token.
///   It makes no claim that the token is genuine. The backend verifies the
///   signature on every request - see `JwtAuthenticationFilter` - and remains
///   the only authority on whether a token is accepted.
///
/// Returns null when the token is not a JWT or carries no `exp` claim, in
/// which case the caller should treat the session as "expiry unknown" rather
/// than "expired".
DateTime? readJwtExpiry(String token) {
  final List<String> parts = token.split('.');
  if (parts.length != 3) {
    return null;
  }

  try {
    final Map<String, dynamic> payload =
        jsonDecode(utf8.decode(base64Url.decode(_pad(parts[1]))))
            as Map<String, dynamic>;

    final dynamic exp = payload['exp'];
    if (exp is! num) {
      return null;
    }

    // `exp` is seconds since the Unix epoch (RFC 7519), in UTC.
    return DateTime.fromMillisecondsSinceEpoch(
      (exp * 1000).round(),
      isUtc: true,
    ).toLocal();
  } on FormatException {
    return null;
  }
}

/// `base64Url.decode` rejects unpadded input, and JWT payloads are usually
/// unpadded, so restore the missing `=` characters first.
String _pad(String base64UrlSegment) {
  final int remainder = base64UrlSegment.length % 4;
  if (remainder == 0) {
    return base64UrlSegment;
  }
  return base64UrlSegment + '=' * (4 - remainder);
}
