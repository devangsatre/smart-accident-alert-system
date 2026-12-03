import 'package:flutter_test/flutter_test.dart';

import 'package:accident_alert_app/utils/date_time_format.dart';

/// The formatter the history list, the detail page and the accident cards all
/// share. It is hand-rolled, so it has to be pinned by tests: nothing else in
/// the app would catch a changed separator or a dropped zero.
void main() {
  group('dateAndTime', () {
    test('writes a day, a month abbreviation, a year and a 24-hour time', () {
      expect(
        DateTimeFormat.dateAndTime(DateTime(2026, 9, 19, 17, 4)),
        '19 Sep 2026, 17:04',
      );
    });

    test('pads a single-digit hour and minute', () {
      expect(
        DateTimeFormat.dateAndTime(DateTime(2026, 1, 5, 3, 7)),
        '5 Jan 2026, 03:07',
      );
    });

    test('expresses midnight and noon as 24-hour times, not 12/0', () {
      expect(
        DateTimeFormat.dateAndTime(DateTime(2026, 12, 31, 0, 0)),
        '31 Dec 2026, 00:00',
      );
      expect(
        DateTimeFormat.dateAndTime(DateTime(2026, 12, 31, 12, 0)),
        '31 Dec 2026, 12:00',
      );
    });
  });

  group('date', () {
    test('names every month the backend can send', () {
      const List<String> expected = <String>[
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];

      for (int month = 1; month <= 12; month++) {
        expect(
          DateTimeFormat.date(DateTime(2026, month, 1)),
          '1 ${expected[month - 1]} 2026',
        );
      }
    });
  });

  group('timeOfDay', () {
    test('is zero-padded on both halves', () {
      expect(DateTimeFormat.timeOfDay(DateTime(2026, 9, 19, 5, 6)), '05:06');
    });
  });

  group('duration', () {
    test('a gap under a minute is not rounded down to "0 min"', () {
      expect(
        DateTimeFormat.duration(const Duration(seconds: 40)),
        'less than a minute',
      );
    });

    test('a negative gap is reported as less than a minute, never with a minus '
        'sign', () {
      // The backend can write resolvedAt and detectedAt from the same clock
      // tick; "-0 min" would read as a bug in the app rather than the data.
      expect(
        DateTimeFormat.duration(const Duration(seconds: -30)),
        'less than a minute',
      );
    });

    test('minutes below an hour', () {
      expect(DateTimeFormat.duration(const Duration(minutes: 3)), '3 min');
      expect(DateTimeFormat.duration(const Duration(minutes: 59)), '59 min');
    });

    test('whole hours drop the minute half', () {
      expect(DateTimeFormat.duration(const Duration(hours: 2)), '2 h');
    });

    test('hours keep a non-zero remainder', () {
      expect(
        DateTimeFormat.duration(const Duration(hours: 1, minutes: 25)),
        '1 h 25 min',
      );
    });

    test('a day or more is written in days', () {
      expect(DateTimeFormat.duration(const Duration(days: 1)), '1 day');
      expect(
        DateTimeFormat.duration(const Duration(days: 4, hours: 5)),
        '4 days',
      );
    });
  });
}
