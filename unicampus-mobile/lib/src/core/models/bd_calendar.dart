// Pure Bangladesh Working-Week & Holiday Calendar Engine.
// Mirrors unicampus-web/src/lib/adminSettings.ts & RoutineMatrix conventions
// with 0=Sun..6=Sat weekday indexing and default Fri-Sat weekly holidays.

class BdCalendar {
  const BdCalendar._();

  static const List<String> shortDayNames = [
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];

  static const List<String> fullDayNames = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  static const List<String> banglaDayNames = [
    'রবিবার',
    'সোমবার',
    'মঙ্গলবার',
    'বুধবার',
    'বৃহস্পতিবার',
    'শুক্রবার',
    'শনিবার',
  ];

  static const List<String> banglaShortDayNames = [
    'রবি',
    'সোম',
    'মঙ্গল',
    'বুধ',
    'বৃহঃ',
    'শুক্র',
    'শনি',
  ];

  static const List<String> defaultWeeklyHolidays = ['Fri', 'Sat'];
  static const List<int> defaultWorkingDayIndices = [0, 1, 2, 3, 4];

  static const Map<String, int> _dayAliasMap = {
    '0': 0,
    'sun': 0,
    'sunday': 0,
    'রবি': 0,
    'রবিবার': 0,
    '1': 1,
    'mon': 1,
    'monday': 1,
    'সোম': 1,
    'সোমবার': 1,
    '2': 2,
    'tue': 2,
    'tues': 2,
    'tuesday': 2,
    'মঙ্গল': 2,
    'মঙ্গলবার': 2,
    '3': 3,
    'wed': 3,
    'wednesday': 3,
    'বুধ': 3,
    'বুধবার': 3,
    '4': 4,
    'thu': 4,
    'thur': 4,
    'thurs': 4,
    'thursday': 4,
    'বৃহঃ': 4,
    'বৃহস্পতিবার': 4,
    '5': 5,
    'fri': 5,
    'friday': 5,
    'শুক্র': 5,
    'শুক্রবার': 5,
    '6': 6,
    'sat': 6,
    'saturday': 6,
    'শনি': 6,
    'শনিবার': 6,
  };

  /// Parses `0..6` int, `'0'..'6'`, `'Sun'`/`'Sunday'`..`'Sat'`/`'Saturday'`
  /// (case-insensitive) into canonical `0..6` (`0=Sun..6=Sat`).
  /// Returns `null` if unrecognized or out of range.
  static int? tryNormalizeDayIndex(dynamic raw) {
    if (raw == null) return null;
    if (raw is int) {
      return (raw >= 0 && raw <= 6) ? raw : null;
    }
    if (raw is num) {
      if (!raw.isFinite) return null;
      final asInt = raw.truncate();
      if (asInt.toDouble() == raw.toDouble() && asInt >= 0 && asInt <= 6) {
        return asInt;
      }
      return null;
    }
    final token = raw.toString().trim().toLowerCase();
    if (token.isEmpty) return null;
    return _dayAliasMap[token];
  }

  /// Normalizes any weekday token to `0..6`, returning [fallback] (clamped
  /// to `0..6`, default `0` = Sunday) when unrecognized.
  static int normalizeDayIndex(dynamic raw, {int fallback = 0}) {
    final safeFallback = fallback.clamp(0, 6);
    return tryNormalizeDayIndex(raw) ?? safeFallback;
  }

  /// Returns canonical 3-letter weekday name (`'Sun'..'Sat'`).
  static String shortDayName(dynamic day, {int fallbackIndex = 0}) {
    return shortDayNames[normalizeDayIndex(day, fallback: fallbackIndex)];
  }

  /// Returns full weekday name (`'Sunday'..'Saturday'`).
  static String fullDayName(dynamic day, {int fallbackIndex = 0}) {
    return fullDayNames[normalizeDayIndex(day, fallback: fallbackIndex)];
  }

  /// Normalizes `system_settings.weekly_holidays`:
  /// - Non-iterable (`null`, string, etc.) => `['Fri', 'Sat']`
  /// - Explicit empty `[]` => `[]` (all 7 days active)
  /// - Deduplicates and normalizes indices/full-names/case to `'Sun'..'Sat'`
  /// - `>= 7` distinct days or non-empty list with 0 valid tokens => `['Fri', 'Sat']`
  static List<String> normalizeWeeklyHolidays(dynamic raw) {
    if (raw is! Iterable) {
      return List<String>.from(defaultWeeklyHolidays);
    }
    final rawList = raw.toList();
    if (rawList.isEmpty) {
      return <String>[];
    }

    final seenIndices = <int>{};
    final normalized = <String>[];
    for (final item in rawList) {
      final idx = tryNormalizeDayIndex(item);
      if (idx != null && seenIndices.add(idx)) {
        normalized.add(shortDayNames[idx]);
      }
    }

    if (normalized.isEmpty || normalized.length >= shortDayNames.length) {
      return List<String>.from(defaultWeeklyHolidays);
    }
    return normalized;
  }

  /// Returns active working weekday indices (`0..6`) excluding [weeklyHolidays].
  /// Defaults to `[0, 1, 2, 3, 4]` (Sun–Thu) when [weeklyHolidays] is null.
  static List<int> getActiveWorkingDayIndices([dynamic weeklyHolidays]) {
    if (weeklyHolidays == null) {
      return List<int>.from(defaultWorkingDayIndices);
    }
    final normalized = normalizeWeeklyHolidays(weeklyHolidays);
    final holidayIndices = normalized
        .map(tryNormalizeDayIndex)
        .whereType<int>()
        .toSet();
    final active = <int>[
      for (var i = 0; i < 7; i++)
        if (!holidayIndices.contains(i)) i,
    ];
    return active.isEmpty ? List<int>.from(defaultWorkingDayIndices) : active;
  }

  /// Returns active working short weekday names (`'Sun'..'Thu'` by default).
  static List<String> getActiveWorkingDayShortNames([dynamic weeklyHolidays]) {
    return getActiveWorkingDayIndices(weeklyHolidays)
        .map((i) => shortDayNames[i])
        .toList();
  }

  /// Returns active working full weekday names (`'Sunday'..'Thursday'` by default).
  static List<String> getActiveWorkingDayFullNames([dynamic weeklyHolidays]) {
    return getActiveWorkingDayIndices(weeklyHolidays)
        .map((i) => fullDayNames[i])
        .toList();
  }

  /// Returns true when [day] falls on one of [weeklyHolidays] (default `['Fri', 'Sat']`).
  static bool isHoliday(dynamic day, [dynamic weeklyHolidays]) {
    final idx = tryNormalizeDayIndex(day);
    if (idx == null) return false;
    final holidays = weeklyHolidays == null
        ? defaultWeeklyHolidays
        : normalizeWeeklyHolidays(weeklyHolidays);
    return holidays.any((h) => tryNormalizeDayIndex(h) == idx);
  }
}
