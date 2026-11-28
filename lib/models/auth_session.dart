import '../utils/jwt_expiry.dart';

/// A signed-in driver, as stored on the device.
///
/// This is the app's copy of what `POST /api/auth/login` returned
/// (`com.accident.alert.dto.AuthResponse`):
///
/// ```json
/// {
///   "token": "eyJhbGciOiJIUzUxMiJ9...",
///   "tokenType": "Bearer",
///   "driverId": 1,
///   "name": "Rahul Sharma",
///   "email": "rahul@gmail.com"
/// }
/// ```
///
/// [expiresAt] is derived locally from the token's own `exp` claim (see
/// [readJwtExpiry]) so the app can notice a dead session at startup without a
/// network round trip. It is never sent anywhere.
class AuthSession {
  const AuthSession({
    required this.token,
    required this.tokenType,
    required this.driverId,
    required this.name,
    required this.email,
    this.expiresAt,
  });

  /// Builds a session from the `data` object of a successful login response.
  ///
  /// Throws [FormatException] when a field is missing or the wrong type: a
  /// login response the app cannot understand is not a usable session, and it
  /// is better to fail loudly here than to store a half-populated session.
  factory AuthSession.fromLoginData(Map<String, dynamic> data) {
    final dynamic token = data['token'];
    final dynamic driverId = data['driverId'];

    if (token is! String || token.isEmpty) {
      throw const FormatException('Login response contained no token');
    }
    if (driverId is! int) {
      throw const FormatException('Login response contained no driver id');
    }

    return AuthSession(
      token: token,
      tokenType: data['tokenType'] as String? ?? 'Bearer',
      driverId: driverId,
      name: data['name'] as String? ?? '',
      email: data['email'] as String? ?? '',
      expiresAt: readJwtExpiry(token),
    );
  }

  /// Rebuilds a session previously written by [toJson].
  ///
  /// Returns null for anything that is not a complete, usable session, so a
  /// corrupted or half-written record is treated as "not signed in" instead of
  /// crashing startup.
  static AuthSession? fromJson(Map<String, dynamic> json) {
    final dynamic token = json['token'];
    final dynamic driverId = json['driverId'];

    if (token is! String || token.isEmpty || driverId is! int) {
      return null;
    }

    final dynamic expiresAt = json['expiresAt'];

    return AuthSession(
      token: token,
      tokenType: json['tokenType'] as String? ?? 'Bearer',
      driverId: driverId,
      name: json['name'] as String? ?? '',
      email: json['email'] as String? ?? '',
      expiresAt: expiresAt is String ? DateTime.tryParse(expiresAt) : null,
    );
  }

  /// The JWT. Sent as `Authorization: Bearer <token>` on authenticated calls.
  final String token;

  /// Scheme reported by the backend. Always `Bearer` for this backend, but
  /// stored rather than assumed so the header is built from server data.
  final String tokenType;

  /// Primary key of the driver on the backend.
  final int driverId;

  /// Display name, used for the signed-in greeting.
  final String name;

  /// Login email.
  final String email;

  /// When the token stops being valid, or null if the token carried no `exp`.
  final DateTime? expiresAt;

  /// The `Authorization` header value for authenticated requests.
  String get authorizationHeader => '$tokenType $token';

  /// Whether the token's own expiry has already passed.
  ///
  /// A session with an unknown expiry is treated as *not* expired: the app
  /// cannot prove it is dead, and the backend rejects it on use if it is.
  bool get isExpired {
    final DateTime? deadline = expiresAt;
    return deadline != null && !DateTime.now().isBefore(deadline);
  }

  /// A copy safe to persist: nothing here is derived, so a round trip through
  /// [toJson]/[fromJson] preserves the session exactly.
  Map<String, dynamic> toJson() => <String, dynamic>{
    'token': token,
    'tokenType': tokenType,
    'driverId': driverId,
    'name': name,
    'email': email,
    'expiresAt': expiresAt?.toIso8601String(),
  };
}
