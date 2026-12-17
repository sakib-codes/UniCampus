// Pure schema normalization helpers aligning Mobile queries/writes across
// public.class_routines, public.subjects, and public.student_grades.

class SchemaNormalizer {
  const SchemaNormalizer._();

  static const String zeroUuid = '00000000-0000-0000-0000-000000000000';

  /// Normalizes `exam_term_id` / `examTermId`.
  /// Returns `null` for null, empty strings, `'null'`, or [zeroUuid].
  static String? normalizeExamTermId(dynamic rowOrValue) {
    final dynamic raw = rowOrValue is Map
        ? (rowOrValue['exam_term_id'] ?? rowOrValue['examTermId'])
        : rowOrValue;
    if (raw == null) return null;
    final trimmed = raw.toString().trim();
    if (trimmed.isEmpty ||
        trimmed.toLowerCase() == 'null' ||
        trimmed == zeroUuid) {
      return null;
    }
    return trimmed;
  }

  /// Composite key matching `idx_student_grades_course_student_term` on
  /// `(course_code, student_id, COALESCE(exam_term_id, '00000000-0000-0000-0000-000000000000'))`.
  static String gradeTermKey(Map<String, dynamic> row) {
    final code = subjectCode(row, normalize: true);
    final studentId = (row['student_id'] ??
            row['studentId'] ??
            row['student_profile_id'] ??
            '')
        .toString()
        .trim();
    final termId = normalizeExamTermId(row) ?? zeroUuid;
    return '$code::$studentId::$termId';
  }

  /// Reads `subject_code ?? course_code ?? code ?? courseCode`.
  static String subjectCode(
    Map<String, dynamic> row, {
    bool normalize = true,
    String fallback = '',
  }) {
    final candidates = [
      row['subject_code'],
      row['course_code'],
      row['code'],
      row['courseCode'],
    ];
    for (final c in candidates) {
      if (c == null) continue;
      final trimmed = c.toString().trim();
      if (trimmed.isNotEmpty) {
        return normalize ? trimmed.toUpperCase() : trimmed;
      }
    }
    return fallback;
  }

  /// Reads `subject_title ?? course_title ?? title ?? name ?? courseTitle`.
  static String subjectTitle(
    Map<String, dynamic> row, {
    String fallback = '',
  }) {
    final candidates = [
      row['subject_title'],
      row['course_title'],
      row['title'],
      row['name'],
      row['courseTitle'],
    ];
    for (final c in candidates) {
      if (c == null) continue;
      final trimmed = c.toString().trim();
      if (trimmed.isNotEmpty) {
        return trimmed;
      }
    }
    return fallback;
  }

  static double? _tryParseNonNegativeCredit(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) {
      final d = raw.toDouble();
      return (d.isFinite && d >= 0) ? d : null;
    }
    final trimmed = raw.toString().trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed < 0) {
      return null;
    }
    return parsed;
  }

  /// Reads `credit ?? credits` (or a scalar value).
  /// **PRESERVES `0.0`** for non-credit NCTB school/college subjects!
  /// Only `null`, empty string, non-numeric text, `NaN`, `Infinity`, or `< 0`
  /// falls through to `credits` and then to [fallback] (default `3.0`).
  static double credit(dynamic rowOrValue, {double fallback = 3.0}) {
    if (rowOrValue is Map) {
      return _tryParseNonNegativeCredit(rowOrValue['credit']) ??
          _tryParseNonNegativeCredit(rowOrValue['credits']) ??
          fallback;
    }
    return _tryParseNonNegativeCredit(rowOrValue) ?? fallback;
  }

  /// Sanitizes any finite numeric value, returning [fallback] if null/NaN/Infinity.
  static double finiteDouble(dynamic raw, {double fallback = 0.0}) {
    if (raw == null) return fallback;
    if (raw is num) {
      final d = raw.toDouble();
      return d.isFinite ? d : fallback;
    }
    final parsed = double.tryParse(raw.toString().trim());
    if (parsed == null || !parsed.isFinite) return fallback;
    return parsed;
  }
}
