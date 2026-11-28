import '../models/api_exception.dart';
import '../models/api_response.dart';
import '../models/auth_session.dart';
import '../models/registration_details.dart';
import '../storage/session_store.dart';
import 'api_client.dart';
import 'api_endpoints.dart';
import 'api_error_mapper.dart';

/// Everything the app does about being signed in.
///
/// The backend's contract, read from `AuthController` and `DriverController`:
///
/// * `POST /api/auth/login` is public and returns the JWT plus the driver's
///   id, name and email.
/// * `POST /api/driver/register` is public and creates the account, but
///   returns the **driver record, not a token** - so registering is followed
///   by a login to obtain one.
/// * Both are `ApiResponse`-wrapped, so a success is still checked for the
///   payload it is supposed to carry.
///
/// Failures are left as [ApiException] for the caller to present; this class
/// does not decide what the UI says.
class AuthService {
  AuthService({required this.apiClient, required this.sessionStore});

  /// The app's HTTP entry point.
  final ApiClient apiClient;

  /// Where the session is kept between launches.
  final SessionStore sessionStore;

  /// The signed-in driver, or null when signed out.
  ///
  /// Reflects the in-memory session, so it is only meaningful after
  /// [restoreSession] or a successful [login]/[register].
  AuthSession? get currentSession => sessionStore.current;

  /// Loads any session saved by a previous launch.
  ///
  /// Returns null when there is none, when the stored record is unreadable, or
  /// when the token has already expired - [SessionStore] erases the record in
  /// those cases, so an expired login never survives a restart.
  Future<AuthSession?> restoreSession() => sessionStore.restore();

  /// Signs in and stores the session.
  ///
  /// Throws [ApiException] with kind `unauthorized` when the backend rejects
  /// the credentials.
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final ApiResponse response = await apiClient.post(
      ApiEndpoints.login,
      body: <String, dynamic>{'email': email.trim(), 'password': password},
      // The two public endpoints must not try to attach a token; there is
      // none yet, and the backend does not want one.
      authenticated: false,
    );

    final AuthSession session = _sessionFrom(response);

    // Stored only after the response parsed successfully, so a malformed reply
    // can never leave a half-usable session behind.
    await sessionStore.save(session);
    return session;
  }

  /// Creates the account, then signs in with the credentials just used.
  ///
  /// The two calls are deliberately not merged into one "sign up and sign in":
  /// the backend's register endpoint does not issue a token, so the login is a
  /// real second step, and a failure in it (a backend that creates the account
  /// but rejects the password, say) should surface rather than be hidden.
  Future<AuthSession> register(RegistrationDetails details) async {
    final ApiResponse response = await apiClient.post(
      ApiEndpoints.register,
      body: details.toJson(),
      authenticated: false,
    );

    _requireDriverPayload(response);

    return login(email: details.email, password: details.password);
  }

  /// Forgets the session, on the device and in memory.
  ///
  /// Purely local: the backend's JWTs are stateless, so there is no server-side
  /// session to end and nothing to call. The token simply stops being used. It
  /// stays valid until it expires, which is why it is deleted rather than kept.
  Future<void> logout() => sessionStore.clear();

  /// Pulls the session out of a login response, or fails if it is not there.
  AuthSession _sessionFrom(ApiResponse response) {
    final Map<String, dynamic>? data = response.objectData;

    if (data == null) {
      throw ApiErrorMapper.unreadableResponse;
    }

    try {
      return AuthSession.fromLoginData(data);
    } on FormatException {
      // The envelope was valid but the fields inside it were not what
      // `AuthResponse` is supposed to contain.
      throw ApiErrorMapper.unreadableResponse;
    }
  }

  /// Confirms a register response carries the created driver record.
  ///
  /// The record itself is not kept: everything the app displays after signing
  /// up comes from the login response, and holding a duplicate copy would just
  /// be a second thing to keep in step.
  void _requireDriverPayload(ApiResponse response) {
    if (response.objectData == null) {
      throw ApiErrorMapper.unreadableResponse;
    }
  }
}
