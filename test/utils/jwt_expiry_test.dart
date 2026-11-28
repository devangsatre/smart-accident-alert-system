import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/utils/jwt_expiry.dart';

import '../helpers/auth_test_data.dart';

/// Builds a token with an arbitrary payload, for the cases the shared fixtures
/// do not cover.
String tokenWithPayload(Map<String, dynamic> payload, {bool pad = true}) {
  String encode(Map<String, dynamic> value) {
    final String encoded = base64Url.encode(utf8.encode(jsonEncode(value)));
    return pad ? encoded : encoded.replaceAll('=', '');
  }

  return '${encode(<String, dynamic>{'alg': 'HS512'})}.'
      '${encode(payload)}.signature';
}

void main() {
  test('reads the exp claim the backend puts in the token', () {
    // `JwtUtil` sets the expiration to issued-at plus `jwt.expiration-ms`, so
    // the claim is always present on a real token.
    final String token = sampleJwt(expiresIn: const Duration(hours: 3));
    final DateTime? expiry = readJwtExpiry(token);

    expect(expiry, isNotNull);
    // Whole seconds of precision, so allow a minute of slack either way.
    expect(expiry!.difference(DateTime.now()).inMinutes, closeTo(180, 1));
  });

  test('handles an unpadded payload segment', () {
    // Libraries commonly emit unpadded base64url; the app must not depend on
    // the padding being there.
    final String token = sampleJwt(
      expiresIn: const Duration(hours: 1),
      pad: false,
    );

    expect(readJwtExpiry(token), isNotNull);
  });

  test('returns a past time for an expired token', () {
    final DateTime? expiry = readJwtExpiry(
      sampleJwt(expiresIn: const Duration(hours: -2)),
    );

    expect(expiry, isNotNull);
    expect(expiry!.isBefore(DateTime.now()), isTrue);
  });

  test('returns null when there is no exp claim', () {
    expect(
      readJwtExpiry(tokenWithPayload(<String, dynamic>{'sub': 'a@b.com'})),
      isNull,
    );
  });

  test('returns null for something that is not a JWT', () {
    expect(readJwtExpiry('not-a-token'), isNull);
    expect(readJwtExpiry('only.two'), isNull);
    expect(readJwtExpiry(''), isNull);
  });

  test('returns null when the payload is not decodable JSON', () {
    // Three segments, but the middle one is not base64url JSON at all.
    expect(readJwtExpiry('header.!!!not-base64!!!.signature'), isNull);
  });
}
