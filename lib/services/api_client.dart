import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/api_exception.dart';
import '../models/api_response.dart';
import '../storage/session_store.dart';
import '../utils/app_config.dart';
import 'api_error_mapper.dart';

/// The single place in the app that talks HTTP to the Spring Boot backend.
///
/// Every request goes through [_send], so a few rules hold for all of them
/// without each caller repeating them:
///
/// * JSON in, JSON out, always UTF-8.
/// * Every failure becomes an [ApiException] - no `http.Response` and no
///   `SocketException` ever escapes this class.
/// * Authenticated requests carry `Authorization: Bearer <token>`, read from
///   [SessionStore]. The JWT signing secret is never part of this app; only
///   the token the backend issued is.
///
/// Kept small on purpose: it knows how to make a request and how to report
/// what went wrong, and nothing about drivers, accidents or screens.
class ApiClient {
  /// [sessionStore] supplies the token; [httpClient] and [baseUrl] exist so
  /// tests can run without a real server.
  ApiClient({
    required this.sessionStore,
    http.Client? httpClient,
    String? baseUrl,
  }) : _httpClient = httpClient ?? http.Client(),
       _baseUrl = _stripTrailingSlash(baseUrl ?? AppConfig.apiBaseUrl);

  /// Supplies the bearer token for authenticated requests.
  ///
  /// Read on every request rather than captured once, so a sign-out or a fresh
  /// login is picked up immediately.
  final SessionStore sessionStore;

  final http.Client _httpClient;
  final String _baseUrl;

  /// `GET [path]`.
  ///
  /// [authenticated] is true by default because every backend endpoint outside
  /// login and registration requires a token; pass false for the two public
  /// ones.
  Future<ApiResponse> get(String path, {bool authenticated = true}) {
    return _send(
      () => _httpClient.get(_uriFor(path), headers: _headers(authenticated)),
    );
  }

  /// `POST [path]` with an optional JSON [body].
  Future<ApiResponse> post(
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) {
    return _send(
      () => _httpClient.post(
        _uriFor(path),
        headers: _headers(authenticated),
        body: jsonEncode(body ?? const <String, dynamic>{}),
      ),
    );
  }

  /// `PUT [path]` with a JSON [body].
  ///
  /// Separate from [post] rather than a flag on it: the two answer different
  /// questions. A POST creates something that may not exist yet; a PUT states
  /// the complete new value of a record that already does. `PUT /api/driver/me`
  /// is the latter - it replaces every editable profile field, so a caller
  /// that omitted one would clear it.
  Future<ApiResponse> put(
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) {
    return _send(
      () => _httpClient.put(
        _uriFor(path),
        headers: _headers(authenticated),
        body: jsonEncode(body ?? const <String, dynamic>{}),
      ),
    );
  }

  /// `DELETE [path]`.
  ///
  /// No body: the backend identifies the record in the path and rejects a
  /// request that needs a body to be understood.
  Future<ApiResponse> delete(String path, {bool authenticated = true}) {
    return _send(
      () => _httpClient.delete(_uriFor(path), headers: _headers(authenticated)),
    );
  }

  /// Releases the underlying HTTP connections.
  ///
  /// Not called anywhere yet because the client lives for the whole process,
  /// but it has to exist for anything that creates a short-lived one
  /// (tests, and later background tasks).
  void close() => _httpClient.close();

  Uri _uriFor(String path) => Uri.parse('$_baseUrl$path');

  Map<String, String> _headers(bool authenticated) {
    final Map<String, String> headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
    };

    if (!authenticated) {
      return headers;
    }

    final String? authorisation = sessionStore.current?.authorizationHeader;

    if (authorisation == null) {
      // No point sending a request the backend is certain to reject. Reported
      // in the same shape as a rejected token so the caller's "session has
      // gone" path handles both.
      throw const ApiException(
        kind: ApiFailureKind.unauthorized,
        message: 'You are not signed in.',
      );
    }

    headers['Authorization'] = authorisation;
    return headers;
  }

  /// Runs [request], turning every outcome into either an [ApiResponse] or an
  /// [ApiException].
  Future<ApiResponse> _send(Future<http.Response> Function() request) async {
    final http.Response response;

    try {
      response = await request().timeout(AppConfig.apiTimeout);
    } on TimeoutException {
      throw ApiErrorMapper.fromTransportFailure(timedOut: true);
    } on ApiException {
      // Raised by `_headers` when an authenticated request has no session to
      // sign. It is already the answer the caller wants, so it must not be
      // relabelled as a transport failure - that would tell a signed-out
      // driver the backend was unreachable.
      rethrow;
    } on Exception {
      // SocketException, ClientException, HandshakeException: from the app's
      // point of view these are one thing - the server was not reached.
      throw ApiErrorMapper.fromTransportFailure(timedOut: false);
    }

    return _parse(response);
  }

  ApiResponse _parse(http.Response response) {
    // Decoded from raw bytes as UTF-8 rather than via `response.body`, which
    // falls back to latin-1 when the server omits a charset and would mangle
    // any non-ASCII name.
    final String body = utf8.decode(response.bodyBytes, allowMalformed: true);
    final int status = response.statusCode;

    if (status < 200 || status >= 300) {
      throw ApiErrorMapper.fromResponse(statusCode: status, body: body);
    }

    final dynamic decoded = _decodeJson(body);

    if (decoded is! Map<String, dynamic>) {
      throw ApiErrorMapper.unreadableResponse;
    }

    return ApiResponse.fromJson(decoded);
  }

  static dynamic _decodeJson(String body) {
    if (body.trim().isEmpty) {
      return null;
    }
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  static String _stripTrailingSlash(String value) {
    return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  }
}
