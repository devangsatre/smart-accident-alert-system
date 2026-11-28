/// The envelope every backend endpoint wraps its payload in.
///
/// Every Spring controller in `accidentAlertSystem` returns
/// `ApiResponse<T>` (`com.accident.alert.dto.ApiResponse`), which serialises
/// to:
///
/// ```json
/// {
///   "success": true,
///   "message": "Login successful",
///   "data": { ... },
///   "timestamp": "2026-09-19T10:30:00"
/// }
/// ```
///
/// Parsing it in one place means the feature code only ever deals with
/// [data] and [message], and a backend that adds a field to the envelope does
/// not break every caller.
class ApiResponse {
  const ApiResponse({required this.success, required this.message, this.data});

  /// Builds an [ApiResponse] from a decoded JSON object.
  ///
  /// Tolerates a missing `success` flag (treats it as false) and a missing
  /// `message`, because a malformed body should surface as a handled failure
  /// rather than an unhandled cast error.
  factory ApiResponse.fromJson(Map<String, dynamic> json) {
    return ApiResponse(
      success: json['success'] == true,
      message: json['message'] as String? ?? '',
      data: json['data'],
    );
  }

  /// Whether the backend considered the request successful.
  final bool success;

  /// Human-readable summary supplied by the backend, for example
  /// `Driver registered successfully` or `Invalid email or password`.
  final String message;

  /// The payload: a JSON object for single records, a list for collections,
  /// and `null` for operations that return nothing meaningful.
  final dynamic data;

  /// The payload as a JSON object, or null when it is absent or not a map.
  ///
  /// Used by endpoints that return a single record, such as login.
  Map<String, dynamic>? get objectData {
    final dynamic value = data;
    if (value is Map<String, dynamic>) {
      return value;
    }
    return null;
  }

  /// The payload as a list of JSON objects, or null when it is absent or is
  /// not a list.
  ///
  /// Used by endpoints that return a collection, such as a driver's emergency
  /// contacts. Elements that are not JSON objects are dropped rather than
  /// failing the whole response, because one odd row is not a reason to show
  /// the driver an error.
  List<Map<String, dynamic>>? get listData {
    final dynamic value = data;
    if (value is! List) {
      return null;
    }
    return value.whereType<Map<String, dynamic>>().toList();
  }
}
