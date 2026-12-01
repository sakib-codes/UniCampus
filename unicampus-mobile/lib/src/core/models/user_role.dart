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
    String? waiverType,
    double? waiverPercent,
    String? boardRoll,
    String? boardRegistrationNo,
    bool? testExamEligible,
    int? classRoll,
    String? religion,
    String? academicYear,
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
      waiverType: waiverType ?? this.waiverType,
      waiverPercent: waiverPercent ?? this.waiverPercent,
      boardRoll: boardRoll ?? this.boardRoll,
      boardRegistrationNo: boardRegistrationNo ?? this.boardRegistrationNo,
      testExamEligible: testExamEligible ?? this.testExamEligible,
      classRoll: classRoll ?? this.classRoll,
      religion: religion ?? this.religion,
      academicYear: academicYear ?? this.academicYear,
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
    );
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
    id: 'usr_std_001',
    name: 'Tanvir Hossain',
    email: 'tanvir.cse@citycollege.edu.bd',
    role: UserRole.student,
    department: 'Computer Science & Engineering',
    departmentCode: 'CSE',
    semesterName: '6th Semester',
    sectionName: 'Section A',
    campusId: '2023-1-60-042',
    studentId: '2023-1-60-042',
    avatarUrl: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=150',
    batch: 'Batch 2023',
    cgpa: 3.84,
    bloodGroup: 'O+',
    emergencyPhone: '+880 1711-223344',
  );

  static const teacherDefault = UserProfile(
    id: 'usr_fac_001',
    name: 'Dr. Rafiqul Islam',
    email: 'rafiqul.cse@citycollege.edu.bd',
    role: UserRole.teacher,
    department: 'Computer Science & Engineering',
    departmentCode: 'CSE',
    campusId: 'T-CSE-104',
    teacherCode: 'T-CSE-104',
    avatarUrl: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=150',
    designation: 'Associate Professor & Head of CSE',
    phone: '+880 1711-234567',
    availabilityStatus: 'In Office',
    officeRoom: 'Room 501, Academic Bldg 1',
    officeHours: 'Sun, Tue, Thu: 2:00 PM - 4:00 PM',
    bio:
        'Associate Professor & Head of CSE specializing in distributed consensus, fault-tolerant systems, and network algorithms.',
    baseSalary: 78000.0,
    bloodGroup: 'A+',
    emergencyPhone: '+880 1711-889900',
    payoutPreferences: {
      'channel': 'bank',
      'bankName': 'Dutch-Bangla Bank PLC (DBBL)',
      'accountHolder': 'Dr. Rafiqul Islam',
      'accountNumber': '115.120.••••4821',
      'branchName': 'Dhanmondi Branch, Dhaka',
      'routingNumber': '090271345',
      'bkashNumber': '+880 1712-••••78',
      'bkashWalletType': 'Faculty Payroll Direct',
      'sslPayoutId': 'SSL-PAY-FAC-104',
      'sslLinkedCard': 'Visa Debit •••• 9942',
    },
    socialLinks: {
      'scholarUrl': 'https://scholar.google.com',
      'orcidUrl': 'https://orcid.org',
      'researchGateUrl': 'https://www.researchgate.net',
      'researchInterests': [
        'Distributed Systems',
        'Raft Consensus',
        'Algorithm Design',
        'Cloud Computing',
      ],
    },
  );

  static const adminDefault = UserProfile(
    id: 'usr_adm_001',
    name: 'Syed Muniruzzaman',
    email: 'admin.office@citycollege.edu.bd',
    role: UserRole.admin,
    department: 'Office of the Registrar',
    campusId: 'ADM-001',
    avatarUrl: 'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=150',
    designation: 'SuperAdmin & Registrar',
  );
}
