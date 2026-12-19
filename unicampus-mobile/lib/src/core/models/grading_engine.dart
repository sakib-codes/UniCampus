import 'dart:math' as math;

// Pure Bangladesh Board GPA 5.00 & UGC CGPA 4.00 Grading Engine.
// Mirrors unicampus-web/src/lib/gradingEngine.ts with strict .isFinite sanitization.

class GradeBand {
  final double minMarks;
  final double maxMarks;
  final String letterGrade;
  final double gpa;
  final String remarks;

  const GradeBand({
    required this.minMarks,
    required this.maxMarks,
    required this.letterGrade,
    required this.gpa,
    required this.remarks,
  });
}

class GradeCalcResult {
  final String letterGrade;
  final double gpa;
  final String scale;
  final double maxGpa;
  final bool isPass;
  final String remarks;

  const GradeCalcResult({
    required this.letterGrade,
    required this.gpa,
    required this.scale,
    required this.maxGpa,
    required this.isPass,
    required this.remarks,
  });
}

class AssessmentComponent {
  final String key;
  final String label;
  final String shortLabel;
  final double maxMarks;

  const AssessmentComponent({
    required this.key,
    required this.label,
    required this.shortLabel,
    required this.maxMarks,
  });
}

class BdSubjectPassEval {
  final double total;
  final bool cqPassed;
  final bool mcqPassed;
  final bool practicalPassed;
  final bool passedAllComponents;
  final double gpa;
  final String letterGrade;

  const BdSubjectPassEval({
    required this.total,
    required this.cqPassed,
    required this.mcqPassed,
    required this.practicalPassed,
    required this.passedAllComponents,
    required this.gpa,
    required this.letterGrade,
  });
}

class BdSubjectScoreEntry {
  final String courseCode;
  final String courseTitle;
  final double totalMarks;
  final double gpa;
  final String letterGrade;
  final bool isOptionalSubject;
  final bool passedComponents;
  final bool isGraded;
  final double credits;

  const BdSubjectScoreEntry({
    required this.courseCode,
    required this.courseTitle,
    required this.totalMarks,
    required this.gpa,
    required this.letterGrade,
    this.isOptionalSubject = false,
    this.passedComponents = true,
    this.isGraded = true,
    this.credits = 3.0,
  });
}

class BdCombinedGpaSummary {
  final double finalGpa;
  final double gpaWithoutOptional;
  final double optionalBonusPoints;
  final String letterGrade;
  final bool isPass;
  final int failedCompulsoryCount;
  final double totalMarks;
  final int compulsoryCount;
  final String? optionalSubjectCode;

  const BdCombinedGpaSummary({
    required this.finalGpa,
    required this.gpaWithoutOptional,
    required this.optionalBonusPoints,
    required this.letterGrade,
    required this.isPass,
    required this.failedCompulsoryCount,
    required this.totalMarks,
    required this.compulsoryCount,
    this.optionalSubjectCode,
  });
}

const List<GradeBand> bdBoardGpa5Legend = [
  GradeBand(minMarks: 80, maxMarks: 100, letterGrade: 'A+', gpa: 5.0, remarks: 'Outstanding'),
  GradeBand(minMarks: 70, maxMarks: 79, letterGrade: 'A', gpa: 4.0, remarks: 'Excellent'),
  GradeBand(minMarks: 60, maxMarks: 69, letterGrade: 'A-', gpa: 3.5, remarks: 'Very Good'),
  GradeBand(minMarks: 50, maxMarks: 59, letterGrade: 'B', gpa: 3.0, remarks: 'Good'),
  GradeBand(minMarks: 40, maxMarks: 49, letterGrade: 'C', gpa: 2.0, remarks: 'Satisfactory'),
  GradeBand(minMarks: 33, maxMarks: 39, letterGrade: 'D', gpa: 1.0, remarks: 'Pass'),
  GradeBand(minMarks: 0, maxMarks: 32, letterGrade: 'F', gpa: 0.0, remarks: 'Fail'),
];

const List<GradeBand> ugcCgpa4Legend = [
  GradeBand(minMarks: 80, maxMarks: 100, letterGrade: 'A+', gpa: 4.0, remarks: 'Outstanding'),
  GradeBand(minMarks: 75, maxMarks: 79, letterGrade: 'A', gpa: 3.75, remarks: 'Excellent'),
  GradeBand(minMarks: 70, maxMarks: 74, letterGrade: 'A-', gpa: 3.5, remarks: 'Very Good'),
  GradeBand(minMarks: 65, maxMarks: 69, letterGrade: 'B+', gpa: 3.25, remarks: 'Good'),
  GradeBand(minMarks: 60, maxMarks: 64, letterGrade: 'B', gpa: 3.0, remarks: 'Satisfactory'),
  GradeBand(minMarks: 55, maxMarks: 59, letterGrade: 'B-', gpa: 2.75, remarks: 'Above Average'),
  GradeBand(minMarks: 50, maxMarks: 54, letterGrade: 'C+', gpa: 2.5, remarks: 'Average'),
  GradeBand(minMarks: 45, maxMarks: 49, letterGrade: 'C', gpa: 2.25, remarks: 'Below Average'),
  GradeBand(minMarks: 40, maxMarks: 44, letterGrade: 'D', gpa: 2.0, remarks: 'Pass'),
  GradeBand(minMarks: 0, maxMarks: 39, letterGrade: 'F', gpa: 0.0, remarks: 'Fail'),
];

const List<AssessmentComponent> bdSchoolAssessmentSchema = [
  AssessmentComponent(key: 'classTest', label: 'Class Test', shortLabel: 'CT', maxMarks: 10),
  AssessmentComponent(key: 'mcq', label: 'MCQ', shortLabel: 'MCQ', maxMarks: 30),
  AssessmentComponent(key: 'cq', label: 'CQ / Written', shortLabel: 'CQ', maxMarks: 50),
  AssessmentComponent(key: 'practical', label: 'Practical', shortLabel: 'Prac', maxMarks: 10),
];

const List<AssessmentComponent> ugcUniversityAssessmentSchema = [
  AssessmentComponent(key: 'attendance', label: 'Attendance', shortLabel: 'Att', maxMarks: 10),
  AssessmentComponent(key: 'quiz', label: 'Quiz', shortLabel: 'Quiz', maxMarks: 10),
  AssessmentComponent(key: 'midterm', label: 'Midterm', shortLabel: 'Mid', maxMarks: 25),
  AssessmentComponent(key: 'lab', label: 'Lab / Assignment', shortLabel: 'Lab', maxMarks: 15),
  AssessmentComponent(key: 'finalExam', label: 'Final Exam', shortLabel: 'Final', maxMarks: 40),
];

class GradingEngine {
  const GradingEngine._();

  static double sanitizeFinite(double value, {double fallback = 0.0}) {
    return value.isFinite ? value : fallback;
  }

  static double getMaxGpaForScale(String scale) {
    return scale == 'gpa_5' ? 5.0 : 4.0;
  }

  static double getHonorThresholdForScale(String scale) {
    return scale == 'gpa_5' ? 4.50 : 3.75;
  }

  static List<GradeBand> getLegendForScale(String scale) {
    return scale == 'gpa_5' ? bdBoardGpa5Legend : ugcCgpa4Legend;
  }

  static List<AssessmentComponent> getAssessmentSchema(String scale) {
    return scale == 'gpa_5'
        ? bdSchoolAssessmentSchema
        : ugcUniversityAssessmentSchema;
  }

  static GradeCalcResult calculateGradeByScale(
    double total, {
    String scale = 'cgpa_4',
  }) {
    final safeScale = scale == 'gpa_5' ? 'gpa_5' : 'cgpa_4';
    final clamped = sanitizeFinite(total).clamp(0.0, 100.0);
    final legend = getLegendForScale(safeScale);
    final maxGpa = getMaxGpaForScale(safeScale);

    for (final band in legend) {
      if (clamped >= band.minMarks) {
        return GradeCalcResult(
          letterGrade: band.letterGrade,
          gpa: band.gpa,
          scale: safeScale,
          maxGpa: maxGpa,
          isPass: band.gpa > 0,
          remarks: band.remarks,
        );
      }
    }

    return GradeCalcResult(
      letterGrade: 'F',
      gpa: 0.0,
      scale: safeScale,
      maxGpa: maxGpa,
      isPass: false,
      remarks: 'Fail',
    );
  }

  static String formatGpaForScale(double gpa, String scale) {
    final maxGpa = getMaxGpaForScale(scale);
    final safe = sanitizeFinite(gpa).clamp(0.0, maxGpa);
    return '${safe.toStringAsFixed(2)} / ${maxGpa.toStringAsFixed(2)}';
  }

  static BdSubjectPassEval evaluateBdSubjectPass({
    required double cq,
    required double mcq,
    double practical = 0,
    double classTest = 0,
    double cqMax = 50,
    double mcqMax = 30,
    double practicalMax = 10,
    bool enforceSeparatePass = false,
  }) {
    final safeCq = sanitizeFinite(cq).clamp(0.0, 100.0);
    final safeMcq = sanitizeFinite(mcq).clamp(0.0, 100.0);
    final safePractical = sanitizeFinite(practical).clamp(0.0, 100.0);
    final safeCt = sanitizeFinite(classTest).clamp(0.0, 100.0);
    final total = double.parse(
      (safeCq + safeMcq + safePractical + safeCt)
          .clamp(0.0, 100.0)
          .toStringAsFixed(2),
    );

    final safeCqMax = sanitizeFinite(cqMax, fallback: 50).clamp(0.0, 100.0);
    final safeMcqMax = sanitizeFinite(mcqMax, fallback: 30).clamp(0.0, 100.0);
    final safePracMax =
        sanitizeFinite(practicalMax, fallback: 10).clamp(0.0, 100.0);

    final cqPassed = !enforceSeparatePass ||
        safeCqMax <= 0 ||
        safeCq >= (safeCqMax * 0.33).ceil();
    final mcqPassed = !enforceSeparatePass ||
        safeMcqMax <= 0 ||
        safeMcq >= (safeMcqMax * 0.33).ceil();
    final practicalPassed = !enforceSeparatePass ||
        safePracMax <= 0 ||
        safePractical >= (safePracMax * 0.33).ceil();
    final passedAllComponents = cqPassed && mcqPassed && practicalPassed;

    if (!passedAllComponents) {
      return BdSubjectPassEval(
        total: total,
        cqPassed: cqPassed,
        mcqPassed: mcqPassed,
        practicalPassed: practicalPassed,
        passedAllComponents: false,
        gpa: 0.0,
        letterGrade: 'F',
      );
    }

    final res = calculateGradeByScale(total, scale: 'gpa_5');
    return BdSubjectPassEval(
      total: total,
      cqPassed: cqPassed,
      mcqPassed: mcqPassed,
      practicalPassed: practicalPassed,
      passedAllComponents: res.isPass,
      gpa: res.gpa,
      letterGrade: res.letterGrade,
    );
  }

  static String _letterFromBdGpa(double gpa) {
    if (gpa >= 5.0) return 'A+';
    if (gpa >= 4.0) return 'A';
    if (gpa >= 3.5) return 'A-';
    if (gpa >= 3.0) return 'B';
    if (gpa >= 2.0) return 'C';
    if (gpa >= 1.0) return 'D';
    return 'F';
  }

  static String _letterFromUgcCgpa(double cgpa) {
    if (cgpa >= 4.0) return 'A+';
    if (cgpa >= 3.75) return 'A';
    if (cgpa >= 3.5) return 'A-';
    if (cgpa >= 3.25) return 'B+';
    if (cgpa >= 3.0) return 'B';
    if (cgpa >= 2.75) return 'B-';
    if (cgpa >= 2.5) return 'C+';
    if (cgpa >= 2.25) return 'C';
    if (cgpa >= 2.0) return 'D';
    return 'F';
  }

  static BdCombinedGpaSummary calculateBdCombinedGpa(
    List<BdSubjectScoreEntry> subjects,
  ) {
    final compulsory = subjects.where((s) => !s.isOptionalSubject).toList();
    final optionalList = subjects.where((s) => s.isOptionalSubject).toList();
    final optional = optionalList.isNotEmpty ? optionalList.first : null;

    final totalMarks = double.parse(
      subjects
          .fold<double>(0.0, (sum, s) => sum + sanitizeFinite(s.totalMarks))
          .toStringAsFixed(2),
    );

    if (compulsory.isEmpty) {
      return BdCombinedGpaSummary(
        finalGpa: 0.0,
        gpaWithoutOptional: 0.0,
        optionalBonusPoints: 0.0,
        letterGrade: 'F',
        isPass: false,
        failedCompulsoryCount: 0,
        totalMarks: totalMarks,
        compulsoryCount: 0,
        optionalSubjectCode: optional?.courseCode,
      );
    }

    final failedCompulsory = compulsory
        .where((s) =>
            sanitizeFinite(s.gpa) <= 0 ||
            s.letterGrade == 'F' ||
            !s.passedComponents)
        .toList();

    if (failedCompulsory.isNotEmpty) {
      return BdCombinedGpaSummary(
        finalGpa: 0.0,
        gpaWithoutOptional: 0.0,
        optionalBonusPoints: 0.0,
        letterGrade: 'F',
        isPass: false,
        failedCompulsoryCount: failedCompulsory.length,
        totalMarks: totalMarks,
        compulsoryCount: compulsory.length,
        optionalSubjectCode: optional?.courseCode,
      );
    }

    final sumCompulsoryGp = compulsory.fold<double>(
      0.0,
      (sum, s) => sum + sanitizeFinite(s.gpa).clamp(0.0, 5.0),
    );
    final gpaWithoutOptional = double.parse(
      math.min(5.0, sumCompulsoryGp / compulsory.length).toStringAsFixed(2),
    );

    final optGpa = optional != null
        ? sanitizeFinite(optional.gpa).clamp(0.0, 5.0)
        : 0.0;
    final optionalBonusPoints = (optional != null &&
            optGpa > 2.0 &&
            optional.passedComponents &&
            optional.letterGrade != 'F')
        ? double.parse((optGpa - 2.0).toStringAsFixed(2))
        : 0.0;

    final finalGpa = double.parse(
      math
          .min(5.0, (sumCompulsoryGp + optionalBonusPoints) / compulsory.length)
          .toStringAsFixed(2),
    );

    return BdCombinedGpaSummary(
      finalGpa: finalGpa,
      gpaWithoutOptional: gpaWithoutOptional,
      optionalBonusPoints: optionalBonusPoints,
      letterGrade: _letterFromBdGpa(finalGpa),
      isPass: true,
      failedCompulsoryCount: 0,
      totalMarks: totalMarks,
      compulsoryCount: compulsory.length,
      optionalSubjectCode: optional?.courseCode,
    );
  }

  static BdCombinedGpaSummary calculateUgcCgpa(
    List<BdSubjectScoreEntry> subjects,
  ) {
    final totalMarks = double.parse(
      subjects
          .fold<double>(0.0, (sum, s) => sum + sanitizeFinite(s.totalMarks))
          .toStringAsFixed(2),
    );

    if (subjects.isEmpty) {
      return BdCombinedGpaSummary(
        finalGpa: 0.0,
        gpaWithoutOptional: 0.0,
        optionalBonusPoints: 0.0,
        letterGrade: 'F',
        isPass: false,
        failedCompulsoryCount: 0,
        totalMarks: totalMarks,
        compulsoryCount: 0,
      );
    }

    var weightedSum = 0.0;
    var creditSum = 0.0;
    var gpSum = 0.0;
    var failedCount = 0;

    for (final s in subjects) {
      final rawGp = sanitizeFinite(s.gpa).clamp(0.0, 4.0);
      final gp = s.passedComponents ? rawGp : 0.0;
      final safeCr = sanitizeFinite(s.credits, fallback: 0.0);
      final cr = safeCr >= 0 ? safeCr : 0.0;
      weightedSum += gp * cr;
      creditSum += cr;
      gpSum += gp;
      if (cr > 0 && (gp <= 0 || s.letterGrade == 'F' || !s.passedComponents)) {
        failedCount++;
      }
    }

    final rawCgpa =
        creditSum > 0 ? weightedSum / creditSum : gpSum / subjects.length;
    final finalCgpa = double.parse(
      sanitizeFinite(rawCgpa).clamp(0.0, 4.0).toStringAsFixed(2),
    );
    final isPass = failedCount == 0 && finalCgpa >= 2.0;

    return BdCombinedGpaSummary(
      finalGpa: finalCgpa,
      gpaWithoutOptional: finalCgpa,
      optionalBonusPoints: 0.0,
      letterGrade: isPass ? _letterFromUgcCgpa(finalCgpa) : 'F',
      isPass: isPass,
      failedCompulsoryCount: failedCount,
      totalMarks: totalMarks,
      compulsoryCount: subjects.length,
    );
  }

  /// Maps a numeric GPA back to its canonical BD letter grade (`A+`, `A`, ...).
  static String letterGradeFromGpa(double gp, {required bool isGpa5}) {
    final val = sanitizeFinite(gp);
    if (isGpa5) {
      if (val >= 5.0) return 'A+';
      if (val >= 4.0) return 'A';
      if (val >= 3.5) return 'A-';
      if (val >= 3.0) return 'B';
      if (val >= 2.0) return 'C';
      if (val >= 1.0) return 'D';
      return 'F';
    }
    if (val >= 4.0) return 'A+';
    if (val >= 3.75) return 'A';
    if (val >= 3.50) return 'A-';
    if (val >= 3.25) return 'B+';
    if (val >= 3.00) return 'B';
    if (val >= 2.75) return 'B-';
    if (val >= 2.50) return 'C+';
    if (val >= 2.25) return 'C';
    if (val >= 2.00) return 'D';
    return 'F';
  }

  static BdCombinedGpaSummary calculateSummaryByScale(
    List<BdSubjectScoreEntry> subjects, {
    String scale = 'cgpa_4',
    bool excludeUngraded = false,
  }) {
    final target = excludeUngraded
        ? subjects.where((s) => s.isGraded).toList()
        : subjects;
    if (scale == 'gpa_5') {
      return calculateBdCombinedGpa(target);
    }
    return calculateUgcCgpa(target);
  }

  static bool hasIncompleteCoverage(List<BdSubjectScoreEntry> subjects) {
    return subjects.any((s) => !s.isGraded);
  }

  static List<T> rankTabulationStudents<T>(
    List<T> rows, {
    required bool Function(T) isPass,
    required double Function(T) finalGpa,
    required double Function(T) totalMarks,
    required String Function(T) studentId,
    required T Function(T, int? meritPosition) copyWithRank,
  }) {
    final sorted = List<T>.from(rows);
    sorted.sort((a, b) {
      final passA = isPass(a);
      final passB = isPass(b);
      if (passA != passB) return passA ? -1 : 1;
      final gpaA = sanitizeFinite(finalGpa(a));
      final gpaB = sanitizeFinite(finalGpa(b));
      if (gpaB != gpaA) return gpaB.compareTo(gpaA);
      final marksA = sanitizeFinite(totalMarks(a));
      final marksB = sanitizeFinite(totalMarks(b));
      if (marksB != marksA) return marksB.compareTo(marksA);
      return studentId(a).compareTo(studentId(b));
    });

    var rank = 1;
    return sorted
        .map((row) => copyWithRank(row, isPass(row) ? rank++ : null))
        .toList();
  }

  static String resolveReligionSubjectTitle(
    String subjectTitle,
    String? studentReligion,
  ) {
    if (!RegExp(r'religion\s*(&|and)\s*moral', caseSensitive: false)
        .hasMatch(subjectTitle)) {
      return subjectTitle;
    }
    final rel = (studentReligion ?? '').trim().toLowerCase();
    if (rel.isEmpty || rel == 'other') return subjectTitle;

    String prefix;
    if (rel.contains('hindu')) {
      prefix = 'Hinduism';
    } else if (rel.contains('christ')) {
      prefix = 'Christianity';
    } else if (rel.contains('buddh')) {
      prefix = 'Buddhism';
    } else if (rel.contains('islam')) {
      prefix = 'Islam';
    } else {
      return subjectTitle;
    }

    return subjectTitle.replaceFirst(
      RegExp(r'religion', caseSensitive: false),
      prefix,
    );
  }
}
