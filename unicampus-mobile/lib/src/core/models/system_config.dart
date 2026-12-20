import 'academic_programs.dart';
import 'bd_calendar.dart';

class AcademicIdFormatItem {
  final String id;
  final String name;
  final String role; // student | teacher
  final String pattern;
  final int startSeq;
  final bool isBuiltIn;

  const AcademicIdFormatItem({
    required this.id,
    required this.name,
    required this.role,
    required this.pattern,
    this.startSeq = 1,
    this.isBuiltIn = false,
  });

  static String renderAcademicIdFromPattern(
    String pattern,
    String deptCode,
    int seq, {
    int? year,
  }) {
    final y = year ?? DateTime.now().year;
    final yyyy = y.toString();
    final yy = yyyy.length >= 2 ? yyyy.substring(yyyy.length - 2) : yyyy;
    final cleanedDept = deptCode
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final dept = cleanedDept.isEmpty
        ? 'GEN'
        : (cleanedDept.length > 6 ? cleanedDept.substring(0, 6) : cleanedDept);
    final safeSeq = seq < 0 ? 0 : seq;
    final seq3 = safeSeq.toString().padLeft(3, '0');
    final seq4 = safeSeq.toString().padLeft(4, '0');
    final seq5 = safeSeq.toString().padLeft(5, '0');

    final trimmed = pattern.trim().isEmpty ? '{YY}-{DEPT}-{SEQ4}' : pattern.trim();
    final hasSeqToken = RegExp(r'\{SEQ[345]?\}', caseSensitive: false).hasMatch(trimmed);
    var result = trimmed
        .replaceAll(RegExp(r'\{YYYY\}', caseSensitive: false), yyyy)
        .replaceAll(RegExp(r'\{YY\}', caseSensitive: false), yy)
        .replaceAll(RegExp(r'\{DEPT\}', caseSensitive: false), dept)
        .replaceAll(RegExp(r'\{SEQ5\}', caseSensitive: false), seq5)
        .replaceAll(RegExp(r'\{SEQ4\}', caseSensitive: false), seq4)
        .replaceAll(RegExp(r'\{SEQ3\}', caseSensitive: false), seq3)
        .replaceAll(RegExp(r'\{SEQ\}', caseSensitive: false), safeSeq.toString());

    if (!hasSeqToken) {
      result = '$result-$seq4';
    }
    return result;
  }

  factory AcademicIdFormatItem.fromJson(Map<String, dynamic> json) {
    final rawStart = json['startSeq'] ?? json['start_seq'];
    final startSeq = rawStart is int
        ? rawStart
        : int.tryParse(rawStart?.toString() ?? '') ?? 1;
    final role = (json['role'] ?? 'student').toString().toLowerCase();
    return AcademicIdFormatItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Custom Format').toString(),
      role: role == 'teacher' ? 'teacher' : 'student',
      pattern: (json['pattern'] ?? '{YY}-{DEPT}-{SEQ4}').toString(),
      startSeq: startSeq < 1 ? 1 : startSeq,
      isBuiltIn: json['isBuiltIn'] == true || json['is_built_in'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'role': role,
        'pattern': pattern,
        'startSeq': startSeq,
        'isBuiltIn': isBuiltIn,
      };
}

class AdminSystemSettingsData {
  static const List<String> allWeekdays = BdCalendar.shortDayNames;

  static const List<AcademicIdFormatItem> defaultAcademicIdFormats = [
    AcademicIdFormatItem(
      id: 'std-yy-dept-seq4',
      name: 'Standard Institutional',
      role: 'student',
      pattern: '{YY}-{DEPT}-{SEQ4}',
      startSeq: 1001,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'std-yyyy-dept-seq3',
      name: 'Full Year Compact',
      role: 'student',
      pattern: '{YYYY}-{DEPT}-{SEQ3}',
      startSeq: 1,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'std-dept-yy-seq4',
      name: 'Department First',
      role: 'student',
      pattern: '{DEPT}-{YY}-{SEQ4}',
      startSeq: 1001,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'std-numeric-bd',
      name: 'Numeric Batch-Dept-Roll',
      role: 'student',
      pattern: '{YY}1-15-{SEQ4}',
      startSeq: 4401,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'tch-fac-dept-seq4',
      name: 'Standard Faculty Code',
      role: 'teacher',
      pattern: 'FAC-{DEPT}-{SEQ4}',
      startSeq: 1040,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'tch-t-dept-seq3',
      name: 'Compact Teacher Code',
      role: 'teacher',
      pattern: 'T-{DEPT}-{SEQ3}',
      startSeq: 1,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'tch-dept-fac-seq3',
      name: 'Department Faculty',
      role: 'teacher',
      pattern: '{DEPT}-FAC-{SEQ3}',
      startSeq: 101,
      isBuiltIn: true,
    ),
  ];

  final bool highDensityTable;
  final bool pushNotifications;
  final int sessionTimeoutMinutes;
  final bool maintenanceMode;
  final String maintenanceReason;
  final List<String> weeklyHolidays;
  final String institutionName;
  final String institutionShortName;
  final String institutionTagline;
  final String? institutionLogoUrl;
  final String institutionPreset;
  final List<AcademicIdFormatItem> academicIdFormats;
  final String activeStudentIdFormatId;
  final String activeTeacherIdFormatId;
  final String? updatedBy;
  final String? updatedAt;

  const AdminSystemSettingsData({
    this.highDensityTable = false,
    this.pushNotifications = true,
    this.sessionTimeoutMinutes = 30,
    this.maintenanceMode = false,
    this.maintenanceReason = '',
    this.weeklyHolidays = BdCalendar.defaultWeeklyHolidays,
    this.institutionName = 'UniCampus',
    this.institutionShortName = 'UC',
    this.institutionTagline = 'Unified Campus ERP',
    this.institutionLogoUrl,
    this.institutionPreset = 'university',
    this.academicIdFormats = defaultAcademicIdFormats,
    this.activeStudentIdFormatId = 'std-yy-dept-seq4',
    this.activeTeacherIdFormatId = 'tch-fac-dept-seq4',
    this.updatedBy,
    this.updatedAt,
  });

  factory AdminSystemSettingsData.defaults() => const AdminSystemSettingsData();

  AcademicIdFormatItem resolveActiveAcademicIdFormat(String role) {
    final normalizedRole = role.trim().toLowerCase() == 'teacher'
        ? 'teacher'
        : 'student';
    final rawActiveId = normalizedRole == 'teacher'
        ? activeTeacherIdFormatId
        : activeStudentIdFormatId;
    final aliasedId = switch (rawActiveId) {
      'stu-bd-dash' => 'std-yy-dept-seq4',
      'fac-std' => 'tch-fac-dept-seq4',
      _ => rawActiveId,
    };

    for (final f in academicIdFormats) {
      if (f.role == normalizedRole &&
          (f.id == rawActiveId || f.id == aliasedId)) {
        return f;
      }
    }
    for (final f in academicIdFormats) {
      if (f.role == normalizedRole) return f;
    }
    for (final f in defaultAcademicIdFormats) {
      if (f.role == normalizedRole && f.id == aliasedId) return f;
    }
    return normalizedRole == 'teacher'
        ? defaultAcademicIdFormats[4]
        : defaultAcademicIdFormats[0];
  }

  List<int> get activeWorkingDayIndices =>
      BdCalendar.getActiveWorkingDayIndices(weeklyHolidays);

  factory AdminSystemSettingsData.fromSupabase(Map<String, dynamic> row) {
    final rawTimeout = row['session_timeout_minutes'];
    final parsedTimeout = rawTimeout is int
        ? rawTimeout
        : int.tryParse(rawTimeout?.toString() ?? '') ?? 30;
    final clampedTimeout = parsedTimeout.clamp(5, 1440);

    final rawHolidays = row['weekly_holidays'];
    final holidays = rawHolidays == null
        ? List<String>.from(BdCalendar.defaultWeeklyHolidays)
        : BdCalendar.normalizeWeeklyHolidays(rawHolidays);

    final rawFormats = row['academic_id_formats'];
    final formats = <AcademicIdFormatItem>[];
    if (rawFormats is List && rawFormats.isNotEmpty) {
      for (final f in rawFormats) {
        if (f is Map) {
          formats.add(
            AcademicIdFormatItem.fromJson(Map<String, dynamic>.from(f)),
          );
        }
      }
    }

    final preset = (row['institution_preset'] ?? 'university').toString();
    final safePreset =
        institutionPresets.containsKey(preset) ? preset : 'university';

    final rawInstName = row['institution_name']?.toString().trim();
    final instName = (rawInstName != null && rawInstName.isNotEmpty)
        ? rawInstName
        : 'UniCampus';
    final rawShort = row['institution_short_name']?.toString().trim();
    final shortName =
        (rawShort != null && rawShort.isNotEmpty) ? rawShort : 'UC';
    final rawTagline = row['institution_tagline']?.toString().trim();
    final tagline = (rawTagline != null && rawTagline.isNotEmpty)
        ? rawTagline
        : 'Unified Campus ERP';

    return AdminSystemSettingsData(
      highDensityTable: row['high_density_table'] == true,
      pushNotifications: row['push_notifications'] != false,
      sessionTimeoutMinutes: clampedTimeout,
      maintenanceMode: row['maintenance_mode'] == true,
      maintenanceReason: (row['maintenance_reason'] ?? '').toString(),
      weeklyHolidays: holidays,
      institutionName: instName,
      institutionShortName: shortName,
      institutionTagline: tagline,
      institutionLogoUrl: row['institution_logo_url']?.toString(),
      institutionPreset: safePreset,
      academicIdFormats:
          formats.isNotEmpty ? formats : defaultAcademicIdFormats,
      activeStudentIdFormatId:
          (row['active_student_id_format_id'] ?? 'std-yy-dept-seq4').toString(),
      activeTeacherIdFormatId:
          (row['active_teacher_id_format_id'] ?? 'tch-fac-dept-seq4').toString(),
      updatedBy: row['updated_by']?.toString(),
      updatedAt: row['updated_at']?.toString(),
    );
  }

  Map<String, dynamic> toSupabasePayload({required String actorName}) =>
      <String, dynamic>{
        'id': 'global',
        'high_density_table': highDensityTable,
        'push_notifications': pushNotifications,
        'session_timeout_minutes': sessionTimeoutMinutes.clamp(5, 1440),
        'maintenance_mode': maintenanceMode,
        'maintenance_reason': maintenanceReason.trim(),
        'weekly_holidays': BdCalendar.normalizeWeeklyHolidays(weeklyHolidays),
        'institution_name': institutionName.trim().isEmpty
            ? 'UniCampus'
            : institutionName.trim(),
        'institution_short_name': institutionShortName.trim().isEmpty
            ? 'UC'
            : institutionShortName.trim().toUpperCase(),
        'institution_tagline': institutionTagline.trim().isEmpty
            ? 'Unified Campus ERP'
            : institutionTagline.trim(),
        if (institutionLogoUrl != null && institutionLogoUrl!.trim().isNotEmpty)
          'institution_logo_url': institutionLogoUrl!.trim(),
        'institution_preset': institutionPreset,
        'academic_id_formats':
            academicIdFormats.map((f) => f.toJson()).toList(),
        'active_student_id_format_id': activeStudentIdFormatId,
        'active_teacher_id_format_id': activeTeacherIdFormatId,
        'updated_by': actorName.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  AdminSystemSettingsData copyWith({
    bool? highDensityTable,
    bool? pushNotifications,
    int? sessionTimeoutMinutes,
    bool? maintenanceMode,
    String? maintenanceReason,
    List<String>? weeklyHolidays,
    String? institutionName,
    String? institutionShortName,
    String? institutionTagline,
    String? institutionLogoUrl,
    String? institutionPreset,
    List<AcademicIdFormatItem>? academicIdFormats,
    String? activeStudentIdFormatId,
    String? activeTeacherIdFormatId,
    String? updatedBy,
    String? updatedAt,
  }) {
    return AdminSystemSettingsData(
      highDensityTable: highDensityTable ?? this.highDensityTable,
      pushNotifications: pushNotifications ?? this.pushNotifications,
      sessionTimeoutMinutes:
          sessionTimeoutMinutes ?? this.sessionTimeoutMinutes,
      maintenanceMode: maintenanceMode ?? this.maintenanceMode,
      maintenanceReason: maintenanceReason ?? this.maintenanceReason,
      weeklyHolidays: weeklyHolidays ?? this.weeklyHolidays,
      institutionName: institutionName ?? this.institutionName,
      institutionShortName: institutionShortName ?? this.institutionShortName,
      institutionTagline: institutionTagline ?? this.institutionTagline,
      institutionLogoUrl: institutionLogoUrl ?? this.institutionLogoUrl,
      institutionPreset: institutionPreset ?? this.institutionPreset,
      academicIdFormats: academicIdFormats ?? this.academicIdFormats,
      activeStudentIdFormatId:
          activeStudentIdFormatId ?? this.activeStudentIdFormatId,
      activeTeacherIdFormatId:
          activeTeacherIdFormatId ?? this.activeTeacherIdFormatId,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
