import 'dart:math';

import 'grading_engine.dart';
import 'user_role.dart';

class CourseSection {
  final String id;
  final String sectionName;
  final String instructor;
  final List<String> days;
  final String timeSlot;
  final int startMinutes;
  final int endMinutes;
  final String room;
  final int totalSeats;
  final int enrolledSeats;

  const CourseSection({
    required this.id,
    required this.sectionName,
    required this.instructor,
    required this.days,
    required this.timeSlot,
    required this.startMinutes,
    required this.endMinutes,
    required this.room,
    required this.totalSeats,
    required this.enrolledSeats,
  });

  bool get isFull => totalSeats > 0 && enrolledSeats >= totalSeats;
  int get availableSeats => max(0, totalSeats - enrolledSeats);
}

class AdvisingCourse {
  final String code;
  final String title;
  final double credits;
  final String type;
  final String category;
  final String department;
  final String creditMode;
  final bool isLocked;
  final bool isOptionalSubject;
  final List<String> prerequisites;
  final bool prereqMet;
  final List<String> missingPrerequisites;
  final String? prereqGrade;
  final String description;
  final List<CourseSection> sections;

  const AdvisingCourse({
    required this.code,
    required this.title,
    required this.credits,
    required this.type,
    required this.category,
    required this.department,
    this.creditMode = 'open',
    this.isLocked = false,
    this.isOptionalSubject = false,
    this.prerequisites = const [],
    this.prereqMet = true,
    this.missingPrerequisites = const [],
    this.prereqGrade,
    this.description = '',
    required this.sections,
  });

  AdvisingCourse copyWith({
    bool? isLocked,
    bool? prereqMet,
    List<String>? missingPrerequisites,
    String? prereqGrade,
    List<CourseSection>? sections,
  }) {
    return AdvisingCourse(
      code: code,
      title: title,
      credits: credits,
      type: type,
      category: category,
      department: department,
      creditMode: creditMode,
      isLocked: isLocked ?? this.isLocked,
      isOptionalSubject: isOptionalSubject,
      prerequisites: prerequisites,
      prereqMet: prereqMet ?? this.prereqMet,
      missingPrerequisites: missingPrerequisites ?? this.missingPrerequisites,
      prereqGrade: prereqGrade ?? this.prereqGrade,
      description: description,
      sections: sections ?? this.sections,
    );
  }
}

class SelectedRegistrationItem {
  final String courseCode;
  final String sectionId;
  final String addedAt;

  const SelectedRegistrationItem({
    required this.courseCode,
    required this.sectionId,
    required this.addedAt,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'courseCode': courseCode,
        'sectionId': sectionId,
        'addedAt': addedAt,
      };

  factory SelectedRegistrationItem.fromJson(Map<String, dynamic> json) {
    return SelectedRegistrationItem(
      courseCode:
          (json['courseCode'] ?? json['course_code'] ?? '').toString().trim(),
      sectionId:
          (json['sectionId'] ?? json['section_id'] ?? '').toString().trim(),
      addedAt: (json['addedAt'] ??
              json['added_at'] ??
              DateTime.now().toIso8601String())
          .toString(),
    );
  }
}

class AdvisingSubmission {
  final String id;
  final String studentProfileId;
  final String studentId;
  final String studentName;
  final String? departmentId;
  final String departmentCode;
  final String semesterName;
  final double cgpa;
  final double maxCredits;
  final List<SelectedRegistrationItem> items;
  final String status; // draft | submitted | approved | revision_requested
  final String? submittedAt;
  final String? reviewedAt;
  final String? reviewedBy;
  final String? advisorNote;

  const AdvisingSubmission({
    required this.id,
    this.studentProfileId = '',
    required this.studentId,
    required this.studentName,
    this.departmentId,
    required this.departmentCode,
    required this.semesterName,
    required this.cgpa,
    required this.maxCredits,
    required this.items,
    required this.status,
    this.submittedAt,
    this.reviewedAt,
    this.reviewedBy,
    this.advisorNote,
  });

  AdvisingSubmission copyWith({
    String? id,
    String? departmentId,
    List<SelectedRegistrationItem>? items,
    String? status,
    String? submittedAt,
    String? reviewedAt,
    String? reviewedBy,
    String? advisorNote,
    double? maxCredits,
  }) {
    return AdvisingSubmission(
      id: id ?? this.id,
      studentProfileId: studentProfileId,
      studentId: studentId,
      studentName: studentName,
      departmentId: departmentId ?? this.departmentId,
      departmentCode: departmentCode,
      semesterName: semesterName,
      cgpa: cgpa,
      maxCredits: maxCredits ?? this.maxCredits,
      items: items ?? this.items,
      status: status ?? this.status,
      submittedAt: submittedAt ?? this.submittedAt,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      advisorNote: advisorNote ?? this.advisorNote,
    );
  }

  factory AdvisingSubmission.fromSupabase(Map<String, dynamic> row) {
    final rawItems = row['selected_courses'] ?? row['items'];
    final parsedItems = <SelectedRegistrationItem>[];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is Map) {
          final parsed = SelectedRegistrationItem.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (parsed.courseCode.isNotEmpty) {
            parsedItems.add(parsed);
          }
        }
      }
    }

    final rawCgpa = row['cgpa'];
    final rawMaxCr = row['max_credits'] ?? row['maxCredits'];

    final rawDeptId = row['department_id']?.toString().trim();
    final rawDeptCode = (row['department_code'] ?? '').toString().trim();
    final rawSemName = (row['semester_name'] ?? '').toString().trim();

    return AdvisingSubmission(
      id: (row['id'] ?? '').toString(),
      studentProfileId: (row['student_profile_id'] ?? '').toString(),
      studentId: (row['student_id'] ?? '').toString(),
      studentName: (row['student_name'] ?? 'Student').toString(),
      departmentId: (rawDeptId != null && rawDeptId.isNotEmpty) ? rawDeptId : null,
      departmentCode: rawDeptCode.isEmpty ? 'GEN' : rawDeptCode,
      semesterName: rawSemName.isEmpty ? 'Current Term' : rawSemName,
      cgpa: rawCgpa is num
          ? rawCgpa.toDouble()
          : double.tryParse(rawCgpa?.toString() ?? '') ?? 0.0,
      maxCredits: rawMaxCr is num
          ? rawMaxCr.toDouble()
          : double.tryParse(rawMaxCr?.toString() ?? '') ?? 21.0,
      items: parsedItems,
      status: (row['status'] ?? 'draft').toString(),
      submittedAt: row['submitted_at']?.toString(),
      reviewedAt: row['reviewed_at']?.toString(),
      reviewedBy:
          (row['advisor_name'] ?? row['reviewed_by'])?.toString(),
      advisorNote: row['advisor_note']?.toString(),
    );
  }
}

class PrerequisiteEvaluation {
  final List<String> prerequisites;
  final bool prereqMet;
  final List<String> missingPrerequisites;
  final String? prereqGrade;

  const PrerequisiteEvaluation({
    required this.prerequisites,
    required this.prereqMet,
    required this.missingPrerequisites,
    this.prereqGrade,
  });
}

class AdvisingClash {
  final String courseA;
  final String sectionA;
  final String courseB;
  final String sectionB;
  final String day;
  final String timeSlot;

  const AdvisingClash({
    required this.courseA,
    required this.sectionA,
    required this.courseB,
    required this.sectionB,
    required this.day,
    required this.timeSlot,
  });
}

class EffectiveAdvisingState {
  final String effectiveMode; // 'closed' | 'open' | 'hybrid'
  final bool advisingEnabled;
  final List<String> lockedCourseCodes;
  final List<String> advisableCourseCodes;
  final double minCredits;
  final double maxCredits;
  final double honorMaxCredits;

  const EffectiveAdvisingState({
    required this.effectiveMode,
    required this.advisingEnabled,
    required this.lockedCourseCodes,
    required this.advisableCourseCodes,
    required this.minCredits,
    required this.maxCredits,
    required this.honorMaxCredits,
  });
}

class AdvisingEngine {
  static String normalizeCourseCode(String code) {
    final cleaned = code
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'-+'), '-');
    final match = RegExp(r'^([A-Z]+)[-\s]*(\d+.*)$').firstMatch(cleaned);
    if (match != null) {
      return '${match.group(1)}-${match.group(2)}';
    }
    return cleaned;
  }

  static String deriveSectionSlug(String sectionName) {
    final stripped = sectionName
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ')
        .trim();
    final secMatch =
        RegExp(r'^sec(?:tion)?[\s_-]*(.+)$', caseSensitive: false)
            .firstMatch(stripped);
    final rawToken = (secMatch != null ? secMatch.group(1)! : stripped).trim();
    final slug = rawToken
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isNotEmpty ? slug : 'a';
  }

  static Map<String, dynamic>? resolveStudentProgram(
    List<Map<String, dynamic>> programs, {
    String? userProgramId,
    Map<String, dynamic>? department,
  }) {
    if (programs.isEmpty) return null;
    if (userProgramId != null && userProgramId.trim().isNotEmpty) {
      for (final p in programs) {
        if (p['id']?.toString() == userProgramId.trim()) return p;
      }
    }
    final deptProgramId = department?['program_id']?.toString().trim();
    if (deptProgramId != null && deptProgramId.isNotEmpty) {
      for (final p in programs) {
        if (p['id']?.toString() == deptProgramId) return p;
      }
    }
    final deptProgramSlug =
        department?['program_slug']?.toString().trim().toLowerCase();
    if (deptProgramSlug != null && deptProgramSlug.isNotEmpty) {
      for (final p in programs) {
        if ((p['slug'] ?? '').toString().trim().toLowerCase() ==
            deptProgramSlug) {
          return p;
        }
      }
    }
    final enabled = programs.where((p) => p['is_enabled'] == true).toList();
    if (enabled.isNotEmpty) {
      for (final p in enabled) {
        final tier = (p['tier_category'] ?? '').toString().toLowerCase();
        final slug = (p['slug'] ?? '').toString().toLowerCase();
        final id = (p['id'] ?? '').toString().toLowerCase();
        if (tier == 'undergraduate' ||
            slug == 'undergraduate' ||
            id == 'undergraduate') {
          return p;
        }
      }
      return enabled.first;
    }
    return programs.first;
  }

  static int parseTimeMinutes(String hhmm) {
    final raw = hhmm.trim();
    final match12 = RegExp(
      r'^(\d{1,2}):(\d{2})(?::\d{2})?\s*(AM|PM)$',
      caseSensitive: false,
    ).firstMatch(raw);
    if (match12 != null) {
      var hours = int.tryParse(match12.group(1)!) ?? 10;
      final minutes = (int.tryParse(match12.group(2)!) ?? 0).clamp(0, 59);
      final amPm = match12.group(3)!.toUpperCase();
      if (amPm == 'PM' && hours < 12) hours += 12;
      if (amPm == 'AM' && hours == 12) hours = 0;
      return hours.clamp(0, 23) * 60 + minutes;
    }
    final match24 = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?$').firstMatch(raw);
    if (match24 != null) {
      final hours = (int.tryParse(match24.group(1)!) ?? 10).clamp(0, 23);
      final minutes = (int.tryParse(match24.group(2)!) ?? 0).clamp(0, 59);
      return hours * 60 + minutes;
    }
    return 600;
  }

  static PrerequisiteEvaluation evaluatePrerequisites(
    List<String> prerequisites,
    List<Map<String, dynamic>> studentGrades,
  ) {
    final cleanPrereqs = prerequisites
        .map(normalizeCourseCode)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList();
    if (cleanPrereqs.isEmpty) {
      return const PrerequisiteEvaluation(
        prerequisites: [],
        prereqMet: true,
        missingPrerequisites: [],
      );
    }

    final missing = <String>[];
    String? bestGrade;
    var bestGpa = -1.0;

    for (final req in cleanPrereqs) {
      final matches = studentGrades.where((g) {
        final code = normalizeCourseCode(
          (g['course_code'] ?? g['courseCode'] ?? g['code'] ?? '').toString(),
        );
        if (code != req) return false;
        if (g['is_submitted'] != true && g['isSubmitted'] != true) {
          return false;
        }
        final rawGpa = g['gpa'] ?? g['grade_point'] ?? g['point'];
        final gpa = rawGpa is num
            ? rawGpa.toDouble()
            : double.tryParse(rawGpa?.toString() ?? '') ?? 0.0;
        final letter =
            (g['letter_grade'] ?? g['letterGrade'] ?? g['grade'] ?? '')
                .toString()
                .trim()
                .toUpperCase();
        return gpa > 0 && letter != 'F';
      }).toList();

      if (matches.isEmpty) {
        missing.add(req);
      } else {
        for (final m in matches) {
          final rawGpa = m['gpa'] ?? m['grade_point'] ?? m['point'];
          final gpa = rawGpa is num
              ? rawGpa.toDouble()
              : double.tryParse(rawGpa?.toString() ?? '') ?? 0.0;
          if (gpa > bestGpa) {
            bestGpa = gpa;
            bestGrade =
                (m['letter_grade'] ?? m['letterGrade'] ?? m['grade'])
                    ?.toString();
          }
        }
      }
    }

    return PrerequisiteEvaluation(
      prerequisites: cleanPrereqs,
      prereqMet: missing.isEmpty,
      missingPrerequisites: missing,
      prereqGrade: missing.isEmpty ? bestGrade : null,
    );
  }

  static List<AdvisingClash> detectAdvisingClashes(
    List<SelectedRegistrationItem> selectedItems,
    List<AdvisingCourse> offerings,
  ) {
    final resolved = <({AdvisingCourse course, CourseSection section})>[];
    for (final item in selectedItems) {
      final courseIdx = offerings.indexWhere(
        (c) => normalizeCourseCode(c.code) == normalizeCourseCode(item.courseCode),
      );
      if (courseIdx < 0) continue;
      final course = offerings[courseIdx];
      final secIdx =
          course.sections.indexWhere((s) => s.id == item.sectionId);
      if (secIdx < 0) continue;
      resolved.add((course: course, section: course.sections[secIdx]));
    }

    final clashes = <AdvisingClash>[];
    for (var i = 0; i < resolved.length; i++) {
      for (var j = i + 1; j < resolved.length; j++) {
        final a = resolved[i];
        final b = resolved[j];
        final commonDays =
            a.section.days.where((d) => b.section.days.contains(d)).toList();
        if (commonDays.isEmpty) continue;
        final overlaps = a.section.startMinutes < b.section.endMinutes &&
            a.section.endMinutes > b.section.startMinutes;
        if (overlaps) {
          clashes.add(
            AdvisingClash(
              courseA: '${a.course.code} (${a.section.sectionName})',
              sectionA: a.section.timeSlot,
              courseB: '${b.course.code} (${b.section.sectionName})',
              sectionB: b.section.timeSlot,
              day: commonDays.join(' & '),
              timeSlot: '${a.section.timeSlot} vs ${b.section.timeSlot}',
            ),
          );
        }
      }
    }
    return clashes;
  }

  static double resolveMaxCredits(
    double cgpa, {
    double? deptMax,
    double? programMax,
    double? honorMax,
    String gradingScale = 'cgpa_4',
  }) {
    final regularMax = (deptMax != null && deptMax > 0)
        ? deptMax
        : ((programMax != null && programMax > 0) ? programMax : 21.0);
    final effectiveHonorMax = (honorMax != null && honorMax > 0)
        ? (honorMax > regularMax ? honorMax : regularMax)
        : (regularMax >= 24.0 ? regularMax : 24.0);
    final threshold = GradingEngine.getHonorThresholdForScale(gradingScale);
    return cgpa >= threshold ? effectiveHonorMax : regularMax;
  }

  static double? _numOrNull(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  static EffectiveAdvisingState resolveEffectiveAdvisingState({
    Map<String, dynamic>? program,
    Map<String, dynamic>? department,
    List<Map<String, dynamic>> termSubjects = const [],
  }) {
    final allCodes = termSubjects
        .map((s) => normalizeCourseCode((s['code'] ?? '').toString()))
        .where((c) => c.isNotEmpty)
        .toList();

    if (program != null && program['is_enabled'] == false) {
      return EffectiveAdvisingState(
        effectiveMode: 'closed',
        advisingEnabled: false,
        lockedCourseCodes: allCodes,
        advisableCourseCodes: const [],
        minCredits: 0,
        maxCredits: 0,
        honorMaxCredits: 0,
      );
    }

    final deptMode = department?['credit_mode']?.toString().trim();
    final progMode = program?['default_credit_mode']?.toString().trim();
    final baseMode =
        (deptMode != null && deptMode.isNotEmpty && deptMode != 'inherit')
            ? deptMode
            : ((progMode != null && progMode.isNotEmpty) ? progMode : 'closed');

    final rawMin = _numOrNull(department?['min_credits']) ??
        _numOrNull(program?['min_credits']) ??
        (baseMode == 'closed' ? 0.0 : 9.0);
    final rawMax = _numOrNull(department?['max_credits']) ??
        _numOrNull(program?['max_credits']) ??
        (baseMode == 'closed' ? 0.0 : 18.0);
    final rawHonor = _numOrNull(program?['honor_max_credits']) ??
        (baseMode == 'closed' ? 0.0 : max(rawMax, 21.0));

    final openCodes = termSubjects
        .where((s) => s['credit_mode']?.toString() == 'open')
        .map((s) => normalizeCourseCode((s['code'] ?? '').toString()))
        .where((c) => c.isNotEmpty)
        .toList();
    final closedCodes = termSubjects
        .where((s) => s['credit_mode']?.toString() != 'open')
        .map((s) => normalizeCourseCode((s['code'] ?? '').toString()))
        .where((c) => c.isNotEmpty)
        .toList();

    if (baseMode == 'open') {
      return EffectiveAdvisingState(
        effectiveMode: 'open',
        advisingEnabled: true,
        lockedCourseCodes: const [],
        advisableCourseCodes: allCodes,
        minCredits: rawMin,
        maxCredits: rawMax,
        honorMaxCredits: rawHonor,
      );
    }

    if (baseMode == 'hybrid') {
      if (termSubjects.isNotEmpty && openCodes.isEmpty) {
        return EffectiveAdvisingState(
          effectiveMode: 'closed',
          advisingEnabled: false,
          lockedCourseCodes: allCodes,
          advisableCourseCodes: const [],
          minCredits: 0,
          maxCredits: 0,
          honorMaxCredits: 0,
        );
      }
      return EffectiveAdvisingState(
        effectiveMode: 'hybrid',
        advisingEnabled: true,
        lockedCourseCodes: closedCodes,
        advisableCourseCodes: openCodes,
        minCredits: rawMin > 0 ? rawMin : 9.0,
        maxCredits: rawMax > 0 ? rawMax : 18.0,
        honorMaxCredits: rawHonor > 0 ? rawHonor : 21.0,
      );
    }

    // baseMode == 'closed'
    if (openCodes.isNotEmpty) {
      return EffectiveAdvisingState(
        effectiveMode: 'hybrid',
        advisingEnabled: true,
        lockedCourseCodes: closedCodes,
        advisableCourseCodes: openCodes,
        minCredits: rawMin > 0 ? rawMin : 9.0,
        maxCredits: rawMax > 0 ? rawMax : 18.0,
        honorMaxCredits: rawHonor > 0 ? rawHonor : 21.0,
      );
    }

    return EffectiveAdvisingState(
      effectiveMode: 'closed',
      advisingEnabled: false,
      lockedCourseCodes: allCodes,
      advisableCourseCodes: const [],
      minCredits: 0,
      maxCredits: 0,
      honorMaxCredits: 0,
    );
  }

  static bool isAdvisingEnabledForUser({
    required UserProfile user,
    required List<Map<String, dynamic>> departments,
    required List<Map<String, dynamic>> programs,
    required List<Map<String, dynamic>> subjects,
    List<Map<String, dynamic>> semesters = const [],
  }) {
    if (user.role == UserRole.admin) {
      for (final d in departments) {
        final prog = resolveStudentProgram(programs, department: d);
        if (prog != null && prog['is_enabled'] == false) continue;
        final deptId = d['id']?.toString();
        final deptSubjects = subjects
            .where((s) => deptId != null && s['department_id']?.toString() == deptId)
            .toList();
        if (resolveEffectiveAdvisingState(
          program: prog,
          department: d,
          termSubjects: deptSubjects,
        ).advisingEnabled) {
          return true;
        }
      }
      return departments.isEmpty;
    }

    final rawDeptId = (user.departmentId ?? '').trim();
    final rawDeptCode = (user.departmentCode ?? '').trim().toLowerCase();
    final rawDeptName = user.department.trim().toLowerCase();
    Map<String, dynamic>? dept;
    for (final d in departments) {
      final dId = (d['id'] ?? '').toString().trim();
      final dCode = (d['code'] ?? '').toString().trim().toLowerCase();
      final dName = (d['name'] ?? '').toString().trim().toLowerCase();
      if ((rawDeptId.isNotEmpty && dId == rawDeptId) ||
          (rawDeptCode.isNotEmpty && dCode == rawDeptCode) ||
          (rawDeptName.isNotEmpty &&
              (dName == rawDeptName || dCode == rawDeptName))) {
        dept = d;
        break;
      }
    }

    final prog = resolveStudentProgram(
      programs,
      userProgramId: user.programId,
      department: dept,
    );
    if (prog != null && prog['is_enabled'] == false) return false;

    final deptId = (dept?['id'] ?? user.departmentId ?? '').toString().trim();
    final deptSubjects = deptId.isNotEmpty
        ? subjects
            .where((s) => (s['department_id'] ?? '').toString().trim() == deptId)
            .toList()
        : subjects;

    List<Map<String, dynamic>> scopedSubjects = deptSubjects;
    if (user.role == UserRole.student && deptSubjects.isNotEmpty) {
      final semNameById = <String, String>{
        for (final s in semesters)
          if (s['id'] != null && s['name'] != null)
            s['id'].toString(): s['name'].toString(),
      };
      final targetSemId = (user.semesterId ?? '').trim();
      final targetSemName = (user.semesterName ??
              (targetSemId.isNotEmpty ? semNameById[targetSemId] : null) ??
              '')
          .trim()
          .toLowerCase();
      final semMatches = deptSubjects.where((s) {
        final sid = (s['semester_id'] ?? '').toString().trim();
        if (targetSemId.isNotEmpty && sid == targetSemId) return true;
        final sName =
            ((sid.isNotEmpty ? semNameById[sid] : null) ??
                    (s['semester_name'] ?? '').toString())
                .trim()
                .toLowerCase();
        if (targetSemName.isEmpty || sName.isEmpty) return false;
        return sName == targetSemName ||
            sName.startsWith(targetSemName) ||
            targetSemName.startsWith(sName);
      }).toList();
      if (semMatches.isNotEmpty) {
        scopedSubjects = semMatches;
      }
    }

    return resolveEffectiveAdvisingState(
      program: prog,
      department: dept,
      termSubjects: scopedSubjects,
    ).advisingEnabled;
  }

  static bool hasAdvisingHold(UserProfile user) =>
      user.academicHold || user.financialHold;

  static String advisingHoldLabel(UserProfile user) {
    if (user.academicHold && user.financialHold) {
      return 'Academic & Financial Hold';
    }
    if (user.academicHold) return 'Academic Hold';
    if (user.financialHold) return 'Financial Hold';
    return 'Active Hold';
  }
}
