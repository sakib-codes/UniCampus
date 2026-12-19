enum UserRole {
  student,
  teacher,
  admin;

  String get label {
    switch (this) {
      case UserRole.student:
        return 'Student';
      case UserRole.teacher:
        return 'Faculty';
      case UserRole.admin:
        return 'Admin';
    }
  }

  String get badgeLabel {
    switch (this) {
      case UserRole.student:
        return 'STUDENT';
      case UserRole.teacher:
        return 'FACULTY';
      case UserRole.admin:
        return 'CAMPUS ADMIN';
    }
  }

  String get dbValue => name;

  static UserRole fromString(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'teacher':
      case 'faculty':
        return UserRole.teacher;
      case 'admin':
        return UserRole.admin;
      case 'student':
      default:
        return UserRole.student;
    }
  }
}

class UserProfile {
  final String id;
  final String name;
  final String email;
  final UserRole role;
  final String department;
  final String campusId;
  final String avatarUrl;
  final String? designation;
  final String? batch;
  final double? cgpa;

  // Extended Supabase / Wave 5 fields
  final String? adminRole;
  final String? studentId;
  final String? teacherCode;
  final String? departmentId;
  final String? departmentCode;
  final String? semesterId;
  final String? semesterName;
  final String? programId;
  final String? programName;
  final String? academicGroup;
  final String? sectionName;
  final String? shiftName;
  final bool isApproved;
  final String accountStatus;
  final String? rejectionReason;
  final Map<String, dynamic>? verificationDocuments;
  final bool academicHold;
  final bool financialHold;
  final String? holdReason;
  final String? phone;
  final String? availabilityStatus;
  final String? officeRoom;
  final String? officeHours;
  final String? bio;
  final Map<String, dynamic> notificationPreferences;
  final double? baseSalary;
  final String? bloodGroup;
  final String? emergencyPhone;
  final Map<String, dynamic> payoutPreferences;
  final Map<String, dynamic> socialLinks;
  final Map<String, dynamic> teacherQualifications;
  final String? presentAddress;
  final String? waiverType;
  final double? waiverPercent;
  final String? boardRoll;
  final String? boardRegistrationNo;
  final bool testExamEligible;
  final int? classRoll;
  final String? religion;
  final String? academicYear;
  final bool emailVerified;
  final bool phoneVerified;
  final Map<String, dynamic>? admissionPayment;
  final String? versionMedium;
  final String? boardExamCenter;
  final Map<String, dynamic> undergradDossier;
  final String? dateOfBirth;
  final String? gender;
  final String? nationality;
  final String? idDocumentType;
  final String? nidOrBirthCert;
  final String? fatherName;
  final String? fatherPhone;
  final String? motherName;
  final String? motherPhone;
  final String? permanentAddress;
  final List<Map<String, dynamic>> boardExams;

  const UserProfile({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.department,
    required this.campusId,
    required this.avatarUrl,
    this.designation,
    this.batch,
    this.cgpa,
    this.adminRole,
    this.studentId,
    this.teacherCode,
    this.departmentId,
    this.departmentCode,
    this.semesterId,
    this.semesterName,
    this.programId,
    this.programName,
    this.academicGroup,
    this.sectionName,
    this.shiftName,
    this.isApproved = true,
    this.accountStatus = 'active',
    this.rejectionReason,
    this.verificationDocuments,
    this.academicHold = false,
    this.financialHold = false,
    this.holdReason,
    this.phone,
    this.availabilityStatus,
    this.officeRoom,
    this.officeHours,
    this.bio,
    this.notificationPreferences = const {},
    this.baseSalary,
    this.bloodGroup,
    this.emergencyPhone,
    this.payoutPreferences = const {},
    this.socialLinks = const {},
    this.teacherQualifications = const {},
    this.presentAddress,
    this.waiverType,
    this.waiverPercent,
    this.boardRoll,
    this.boardRegistrationNo,
    this.testExamEligible = false,
    this.classRoll,
    this.religion,
    this.academicYear,
    this.emailVerified = false,
    this.phoneVerified = false,
    this.admissionPayment,
    this.versionMedium,
    this.boardExamCenter,
    this.undergradDossier = const {},
    this.dateOfBirth,
    this.gender,
    this.nationality,
    this.idDocumentType,
    this.nidOrBirthCert,
    this.fatherName,
    this.fatherPhone,
    this.motherName,
    this.motherPhone,
    this.permanentAddress,
    this.boardExams = const [],
  });

  UserProfile copyWith({
    String? id,
    String? name,
    String? email,
    UserRole? role,
    String? department,
    String? campusId,
    String? avatarUrl,
    String? designation,
    String? batch,
    double? cgpa,
    String? adminRole,
    String? studentId,
    String? teacherCode,
    String? departmentId,
    String? departmentCode,
    String? semesterId,
    String? semesterName,
    String? programId,
    String? programName,
    String? academicGroup,
    String? sectionName,
    String? shiftName,
    bool? isApproved,
    String? accountStatus,
    String? rejectionReason,
    Map<String, dynamic>? verificationDocuments,
    bool? academicHold,
    bool? financialHold,
    String? holdReason,
    String? phone,
    String? availabilityStatus,
    String? officeRoom,
    String? officeHours,
    String? bio,
    Map<String, dynamic>? notificationPreferences,
    double? baseSalary,
    String? bloodGroup,
    String? emergencyPhone,
    Map<String, dynamic>? payoutPreferences,
    Map<String, dynamic>? socialLinks,
    Map<String, dynamic>? teacherQualifications,
    String? presentAddress,
    String? waiverType,
    double? waiverPercent,
    String? boardRoll,
    String? boardRegistrationNo,
    bool? testExamEligible,
    int? classRoll,
    String? religion,
    String? academicYear,
    bool? emailVerified,
    bool? phoneVerified,
    Map<String, dynamic>? admissionPayment,
    String? versionMedium,
    String? boardExamCenter,
    Map<String, dynamic>? undergradDossier,
    String? dateOfBirth,
    String? gender,
    String? nationality,
    String? idDocumentType,
    String? nidOrBirthCert,
    String? fatherName,
    String? fatherPhone,
    String? motherName,
    String? motherPhone,
    String? permanentAddress,
    List<Map<String, dynamic>>? boardExams,
  }) {
    return UserProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      role: role ?? this.role,
      department: department ?? this.department,
      campusId: campusId ?? this.campusId,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      designation: designation ?? this.designation,
      batch: batch ?? this.batch,
      cgpa: cgpa ?? this.cgpa,
      adminRole: adminRole ?? this.adminRole,
      studentId: studentId ?? this.studentId,
      teacherCode: teacherCode ?? this.teacherCode,
      departmentId: departmentId ?? this.departmentId,
      departmentCode: departmentCode ?? this.departmentCode,
      semesterId: semesterId ?? this.semesterId,
      semesterName: semesterName ?? this.semesterName,
      programId: programId ?? this.programId,
      programName: programName ?? this.programName,
      academicGroup: academicGroup ?? this.academicGroup,
      sectionName: sectionName ?? this.sectionName,
      shiftName: shiftName ?? this.shiftName,
      isApproved: isApproved ?? this.isApproved,
      accountStatus: accountStatus ?? this.accountStatus,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      verificationDocuments:
          verificationDocuments ?? this.verificationDocuments,
      academicHold: academicHold ?? this.academicHold,
      financialHold: financialHold ?? this.financialHold,
      holdReason: holdReason ?? this.holdReason,
      phone: phone ?? this.phone,
      availabilityStatus: availabilityStatus ?? this.availabilityStatus,
      officeRoom: officeRoom ?? this.officeRoom,
      officeHours: officeHours ?? this.officeHours,
      bio: bio ?? this.bio,
      notificationPreferences:
          notificationPreferences ?? this.notificationPreferences,
      baseSalary: baseSalary ?? this.baseSalary,
      bloodGroup: bloodGroup ?? this.bloodGroup,
      emergencyPhone: emergencyPhone ?? this.emergencyPhone,
      payoutPreferences: payoutPreferences ?? this.payoutPreferences,
      socialLinks: socialLinks ?? this.socialLinks,
      teacherQualifications:
          teacherQualifications ?? this.teacherQualifications,
      presentAddress: presentAddress ?? this.presentAddress,
      waiverType: waiverType ?? this.waiverType,
      waiverPercent: waiverPercent ?? this.waiverPercent,
      boardRoll: boardRoll ?? this.boardRoll,
      boardRegistrationNo: boardRegistrationNo ?? this.boardRegistrationNo,
      testExamEligible: testExamEligible ?? this.testExamEligible,
      classRoll: classRoll ?? this.classRoll,
      religion: religion ?? this.religion,
      academicYear: academicYear ?? this.academicYear,
      emailVerified: emailVerified ?? this.emailVerified,
      phoneVerified: phoneVerified ?? this.phoneVerified,
      admissionPayment: admissionPayment ?? this.admissionPayment,
      versionMedium: versionMedium ?? this.versionMedium,
      boardExamCenter: boardExamCenter ?? this.boardExamCenter,
      undergradDossier: undergradDossier ?? this.undergradDossier,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      gender: gender ?? this.gender,
      nationality: nationality ?? this.nationality,
      idDocumentType: idDocumentType ?? this.idDocumentType,
      nidOrBirthCert: nidOrBirthCert ?? this.nidOrBirthCert,
      fatherName: fatherName ?? this.fatherName,
      fatherPhone: fatherPhone ?? this.fatherPhone,
      motherName: motherName ?? this.motherName,
      motherPhone: motherPhone ?? this.motherPhone,
      permanentAddress: permanentAddress ?? this.permanentAddress,
      boardExams: boardExams ?? this.boardExams,
    );
  }

  factory UserProfile.fromSupabase(Map<String, dynamic> row) {
    final deptMap = row['departments'] is Map<String, dynamic>
        ? row['departments'] as Map<String, dynamic>
        : (row['departments'] is Map
            ? Map<String, dynamic>.from(row['departments'] as Map)
            : null);
    final semMap = row['semesters'] is Map<String, dynamic>
        ? row['semesters'] as Map<String, dynamic>
        : (row['semesters'] is Map
            ? Map<String, dynamic>.from(row['semesters'] as Map)
            : null);
    final progMap = row['academic_programs'] is Map<String, dynamic>
        ? row['academic_programs'] as Map<String, dynamic>
        : (row['academic_programs'] is Map
            ? Map<String, dynamic>.from(row['academic_programs'] as Map)
            : null);

    final id = (row['id'] ?? '').toString();
    final studentId = _nullableText(row['student_id']);
    final teacherCode = _nullableText(row['teacher_code']);
    final role = UserRole.fromString(row['role']?.toString());

    final departmentName = _nullableText(deptMap?['name']) ??
        _nullableText(row['department_name']) ??
        _nullableText(row['department']) ??
        'General';
    final departmentCode =
        _nullableText(deptMap?['code']) ?? _nullableText(row['department_code']);
    final semesterName =
        _nullableText(semMap?['name']) ?? _nullableText(row['semester_name']);
    final programName =
        _nullableText(progMap?['name']) ?? _nullableText(row['program_name']);

    final prefs = _parseJsonMap(row['notification_preferences']);
    final payoutPrefs = _parseJsonMap(row['payout_preferences']);
    final social = _parseJsonMap(row['social_links']);
    final teacherQual = _parseJsonMap(row['teacher_qualifications']);

    return UserProfile(
      id: id,
      name: _nullableText(row['full_name']) ??
          _nullableText(row['name']) ??
          'UniCampus User',
      email: _nullableText(row['email']) ?? '',
      role: role,
      department: departmentName,
      campusId: studentId ?? teacherCode ?? id,
      avatarUrl: _nullableText(row['avatar_url']) ?? '',
      designation: _nullableText(row['designation']) ??
          _nullableText(teacherQual['designation']),
      batch: _nullableText(row['batch']) ?? semesterName,
      cgpa: _parseDouble(row['cgpa']),
      adminRole: _nullableText(row['admin_role']),
      studentId: studentId,
      teacherCode: teacherCode,
      departmentId:
          _nullableText(row['department_id']) ?? _nullableText(deptMap?['id']),
      departmentCode: departmentCode,
      semesterId:
          _nullableText(row['semester_id']) ?? _nullableText(semMap?['id']),
      semesterName: semesterName,
      programId:
          _nullableText(row['program_id']) ?? _nullableText(progMap?['id']),
      programName: programName,
      academicGroup: _nullableText(row['academic_group']),
      sectionName: _nullableText(row['section_name']),
      shiftName: _nullableText(row['shift_name']),
      isApproved: row['is_approved'] is bool ? row['is_approved'] as bool : false,
      accountStatus: _nullableText(row['account_status']) ?? 'pending',
      rejectionReason: _nullableText(row['rejection_reason']),
      verificationDocuments: row['verification_documents'] is Map
          ? Map<String, dynamic>.from(row['verification_documents'] as Map)
          : null,
      academicHold: row['academic_hold'] == true,
      financialHold: row['financial_hold'] == true,
      holdReason: _nullableText(row['hold_reason']),
      phone: _nullableText(row['phone']),
      availabilityStatus: _nullableText(row['availability_status']),
      officeRoom: _nullableText(row['office_room']),
      officeHours: _nullableText(row['office_hours']),
      bio: _nullableText(row['bio']),
      notificationPreferences: prefs,
      baseSalary: _parseDouble(row['base_salary']),
      bloodGroup: _nullableText(row['blood_group']),
      emergencyPhone: _nullableText(row['emergency_phone']),
      payoutPreferences: payoutPrefs,
      socialLinks: social,
      teacherQualifications: teacherQual,
      presentAddress: _nullableText(row['present_address']),
      waiverType: _nullableText(row['waiver_type']),
      waiverPercent: _parseDouble(row['waiver_percent']),
      boardRoll: _nullableText(row['board_roll']),
      boardRegistrationNo: _nullableText(row['board_registration_no']),
      testExamEligible: row['test_exam_eligible'] == true,
      classRoll: row['class_roll'] is int
          ? row['class_roll'] as int
          : int.tryParse(row['class_roll']?.toString() ?? ''),
      religion: _nullableText(row['religion']),
      academicYear: _nullableText(row['academic_year']),
      emailVerified: row['email_verified'] == true,
      phoneVerified: row['phone_verified'] == true,
      admissionPayment: row['admission_payment'] is Map
          ? Map<String, dynamic>.from(row['admission_payment'] as Map)
          : null,
      versionMedium: _nullableText(row['version_medium']),
      boardExamCenter: _nullableText(row['board_exam_center']),
      undergradDossier: _parseJsonMap(row['undergrad_dossier']),
      dateOfBirth: _nullableText(row['date_of_birth']),
      gender: _nullableText(row['gender']),
      nationality: _nullableText(row['nationality']),
      idDocumentType: _nullableText(row['id_document_type']),
      nidOrBirthCert: _nullableText(row['nid_or_birth_cert']),
      fatherName: _nullableText(row['father_name']),
      fatherPhone: _nullableText(row['father_phone']),
      motherName: _nullableText(row['mother_name']),
      motherPhone: _nullableText(row['mother_phone']),
      permanentAddress: _nullableText(row['permanent_address']),
      boardExams: _parseJsonList(row['board_exams']),
    );
  }

  static List<Map<String, dynamic>> _parseJsonList(dynamic raw) {
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    return const [];
  }

  static Map<String, dynamic> _parseJsonMap(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return const {};
  }

  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  static String? _nullableText(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static const studentDefault = UserProfile(
    id: '',
    name: '',
    email: '',
    role: UserRole.student,
    department: '',
    campusId: '',
    avatarUrl: '',
  );

  static const teacherDefault = UserProfile(
    id: '',
    name: '',
    email: '',
    role: UserRole.teacher,
    department: '',
    campusId: '',
    avatarUrl: '',
  );

  static const adminDefault = UserProfile(
    id: '',
    name: '',
    email: '',
    role: UserRole.admin,
    department: '',
    campusId: '',
    avatarUrl: '',
  );
}
