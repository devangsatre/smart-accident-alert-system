import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/models/api_exception.dart';
import 'package:accident_alert_app/services/api_error_mapper.dart';

import '../helpers/auth_test_data.dart';

void main() {
  group('status codes', () {
    test('401 becomes unauthorized and keeps the backend wording', () {
      // What `AuthController` throws for a wrong password, via
      // GlobalExceptionHandler.handleAuthError.
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 401,
        body: errorBody('Invalid email or password'),
      );

      expect(error.kind, ApiFailureKind.unauthorized);
      expect(error.message, 'Invalid email or password');
      expect(error.statusCode, 401);
      expect(error.requiresSignIn, isTrue);
      expect(error.isRetryable, isFalse);
    });

    test('403 counts as unauthorized too', () {
      // Spring Security answers a missing or rejected token with 403 and an
      // empty body, because the advice handler never runs for filter failures.
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 403,
        body: '',
      );

      expect(error.kind, ApiFailureKind.unauthorized);
      expect(error.message, isNotEmpty);
      expect(error.requiresSignIn, isTrue);
    });

    test('404 becomes notFound', () {
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 404,
        body: errorBody('Driver not found with ID: 999'),
      );

      expect(error.kind, ApiFailureKind.notFound);
      expect(error.message, 'Driver not found with ID: 999');
    });

    test('409 becomes duplicate', () {
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 409,
        body: errorBody('Email already registered: rahul@gmail.com'),
      );

      expect(error.kind, ApiFailureKind.duplicate);
      expect(error.isRetryable, isFalse);
    });

    test('an unhandled status is reported as unknown', () {
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 418,
        body: errorBody('teapot'),
      );

      expect(error.kind, ApiFailureKind.unknown);
    });
  });

  group('validation bodies', () {
    test('splits the flattened field-error map the backend sends', () {
      // Exactly the shape of GlobalExceptionHandler.handleValidation.
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 400,
        body: errorBody(
          'Validation failed: {email=Invalid email format, '
          'password=Password must be at least 6 characters}',
        ),
      );

      expect(error.kind, ApiFailureKind.validation);
      expect(error.fieldErrors, <String, String>{
        'email': 'Invalid email format',
        'password': 'Password must be at least 6 characters',
      });
      // Both field messages end up in the summary, so a screen that shows only
      // the banner still says something useful.
      expect(error.message, contains('Invalid email format'));
      expect(
        error.message,
        contains('Password must be at least 6 characters'),
      );
    });

    test('a 400 without the expected prefix still produces a message', () {
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 400,
        body: errorBody('Something the mapper has not seen'),
      );

      expect(error.kind, ApiFailureKind.validation);
      expect(error.fieldErrors, isEmpty);
      expect(error.message, 'Something the mapper has not seen');
    });
  });

  group('the duplicate-reported-as-500 workaround', () {
    test('a 500 naming an existing email is treated as a duplicate', () {
      // DriverService.registerDriver throws a bare RuntimeException, so the
      // 409 handler never runs (ANALYSIS.md F3). Without this the register
      // screen would tell the driver the server broke.
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 500,
        body: errorBody(
          'Internal server error: Email already registered: rahul@gmail.com',
        ),
      );

      expect(error.kind, ApiFailureKind.duplicate);
      expect(
        error.message,
        'Email already registered: rahul@gmail.com',
        reason: 'the internal-error wrapper is stripped for the driver',
      );
    });

    test('any other 500 stays a server failure', () {
      final ApiException error = ApiErrorMapper.fromResponse(
        statusCode: 500,
        body: errorBody(
          'Internal server error: could not initialize proxy [Driver#1]',
        ),
      );

      expect(error.kind, ApiFailureKind.server);
      expect(error.isRetryable, isTrue);
      expect(error.message, 'could not initialize proxy [Driver#1]');
    });
  });

  group('transport failures', () {
    test('a timeout suggests checking the connection', () {
      final ApiException error = ApiErrorMapper.fromTransportFailure(
        timedOut: true,
      );

      expect(error.kind, ApiFailureKind.timeout);
      expect(error.statusCode, isNull);
      expect(error.isRetryable, isTrue);
      expect(error.requiresSignIn, isFalse);
    });

    test('an unreachable host mentions the backend', () {
      final ApiException error = ApiErrorMapper.fromTransportFailure(
        timedOut: false,
      );

      expect(error.kind, ApiFailureKind.network);
      expect(error.message, contains('backend'));
      expect(error.isRetryable, isTrue);
    });
  });

  test('a body that is not JSON does not crash the mapper', () {
    final ApiException error = ApiErrorMapper.fromResponse(
      statusCode: 503,
      body: '<html><body>Bad Gateway</body></html>',
    );

    expect(error.kind, ApiFailureKind.server);
    expect(error.message, isNotEmpty);
  });

  test('an unreadable success body is reported as a server problem', () {
    expect(ApiErrorMapper.unreadableResponse.kind, ApiFailureKind.server);
  });
}
