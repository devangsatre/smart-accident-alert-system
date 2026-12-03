/// Date and time formatting for the accident history screens.
///
/// Hand-rolled rather than pulled from `intl`, for the same reason
/// `HomeScreen` formats its session expiry by hand: the app needs one short,
/// fixed format, and `intl` would add a dependency, a locale-data question and
/// an initialisation step for it.
///
/// Deliberately **not** locale-aware, and deliberately not converting between
/// time zones. The backend stores a `LocalDateTime` with no zone, writes it
/// without an offset (`2026-09-19T17:00:00`), and `DateTime.parse` reads that
/// as local time. Formatting it as-is therefore shows the time the server
/// recorded - the time the crash happened on the driver's own clock.
/// Converting would move it, and printing a zone the backend never stated would
/// imply a precision it does not have.
class DateTimeFormat {
  // Prevents instantiation - this class only holds helpers.
  DateTimeFormat._();

  /// Month abbreviations, indexed by `DateTime.month - 1`.
  static const List<String> _months = <String>[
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

  /// `19 Sep 2026, 17:04` - the full stamp.
  static String dateAndTime(DateTime value) {
    return '${date(value)}, ${timeOfDay(value)}';
  }

  /// `19 Sep 2026`.
  static String date(DateTime value) {
    return '${value.day} ${_months[value.month - 1]} ${value.year}';
  }

  /// `17:04` - 24-hour, zero-padded.
  ///
  /// 24-hour rather than 12-hour because "17:04" cannot be misread as "7:04"
  /// by a driver glancing at a crash log, and because AM/PM would need a
  /// locale decision this app does not make anywhere else.
  static String timeOfDay(DateTime value) {
    final String hour = value.hour.toString().padLeft(2, '0');
    final String minute = value.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  /// `3 min`, `2 h`, `4 days` - a compact gap between two instants.
  ///
  /// Used on the detail screen to say how long an accident took to resolve.
  /// A negative gap returns `less than a minute` rather than a minus sign:
  /// the backend can write `resolvedAt` and `detectedAt` from the same clock
  /// tick, and "-0 min" would read as a fault in the app.
  static String duration(Duration gap) {
    if (gap.isNegative || gap.inMinutes < 1) {
      return 'less than a minute';
    }

    if (gap.inMinutes < 60) {
      return '${gap.inMinutes} min';
    }

    if (gap.inHours < 24) {
      final int minutes = gap.inMinutes % 60;
      return minutes == 0
          ? '${gap.inHours} h'
          : '${gap.inHours} h $minutes min';
    }

    final int days = gap.inDays;
    return days == 1 ? '1 day' : '$days days';
  }
}
