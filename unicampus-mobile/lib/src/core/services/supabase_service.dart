import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/academic_programs.dart';
import '../models/user_role.dart';

class _SecureLocalStorage extends LocalStorage {
  const _SecureLocalStorage();

  static const String _sessionKey = 'sb_unicampus_session';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async {
    try {
      final token = await _storage.read(key: _sessionKey);
      return token != null && token.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> accessToken() async {
    try {
      return await _storage.read(key: _sessionKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    try {
      await _storage.write(key: _sessionKey, value: persistSessionString);
    } catch (_) {}
  }

  @override
  Future<void> removePersistedSession() async {
    try {
      await _storage.delete(key: _sessionKey);
    } catch (_) {}
  }
}

class _InMemoryGotrueStorage extends GotrueAsyncStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _store[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    _store[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    _store.remove(key);
  }
}

/// Central Supabase client gateway for UniCampus Mobile.
///
/// Automatically enables Live Mode when `SUPABASE_URL` and `SUPABASE_ANON_KEY`
/// (or `SUPABASE_PUBLISHABLE_KEY`) are supplied via `--dart-define`.
/// Falls back cleanly to offline Demo Mode (`isLiveMode == false`) when omitted,
/// without touching `FlutterSecureStorage` so widget tests stay green.
class SupabaseService {
  static final SupabaseService instance = SupabaseService._internal();
  SupabaseService._internal();

  static const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');
  static const String _supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const String _apiBaseUrl =
      String.fromEnvironment('UNICAMPUS_API_BASE_URL');

  static String _dotenvValue(String key) {
    if (!dotenv.isInitialized) return '';
    return (dotenv.env[key] ?? '').trim();
  }

  static String get _resolvedUrl {
    if (_supabaseUrl.isNotEmpty) return _supabaseUrl;
    final fromEnv = _dotenvValue('SUPABASE_URL');
    if (fromEnv.isNotEmpty) return fromEnv;
    return _dotenvValue('NEXT_PUBLIC_SUPABASE_URL');
  }

  static String get _effectiveKey {
    if (_supabasePublishableKey.isNotEmpty) return _supabasePublishableKey;
    if (_supabaseAnonKey.isNotEmpty) return _supabaseAnonKey;
    final pubKey = _dotenvValue('SUPABASE_PUBLISHABLE_KEY');
    if (pubKey.isNotEmpty) return pubKey;
    final anonKey = _dotenvValue('SUPABASE_ANON_KEY');
    if (anonKey.isNotEmpty) return anonKey;
    return _dotenvValue('NEXT_PUBLIC_SUPABASE_ANON_KEY');
  }

  String get apiBaseUrl {
    final raw = _apiBaseUrl.isNotEmpty
        ? _apiBaseUrl
        : _dotenvValue('UNICAMPUS_API_BASE_URL');
    return raw.trim().replaceAll(RegExp(r'/+$'), '');
  }

  bool get hasApiBaseUrl => apiBaseUrl.isNotEmpty;

  bool get hasPortalLookupTransport =>
      hasApiBaseUrl || testHttpPostOverride != null;

  // Storage bucket identifiers
  static const String bucketAvatars = 'avatars';
  static const String bucketNotices = 'notices';
  static const String bucketCourseMaterials = 'course-materials';
  static const String bucketAcademicDocuments = 'academic-documents';
  static const String bucketAssignmentSubmissions = 'assignment-submissions';
  static const String bucketChatAttachments = 'chat-attachments';

  static const Set<String> _ownerScopedBuckets = {
    bucketAvatars,
    bucketAcademicDocuments,
    bucketAssignmentSubmissions,
    bucketChatAttachments,
  };

  static const Set<String> _privateBuckets = {
    bucketAcademicDocuments,
    bucketAssignmentSubmissions,
  };

  static const Set<String> _privilegedProfileColumns = {
    'role',
    'admin_role',
    'is_approved',
    'account_status',
    'academic_hold',
    'financial_hold',
    'hold_reason',
    'waiver_type',
    'waiver_percent',
    'test_exam_eligible',
    'reviewed_at',
    'reviewed_by',
    'base_salary',
  };

  static const String _profileSelect =
      '*, departments!profiles_department_id_fkey(id, name, code), semesters(id, name, order_index), academic_programs(id, name)';

  bool _isInitialized = false;
  bool? _testLiveModeOverride;

  @visibleForTesting
  Future<PlatformFile?> Function()? testFilePickerOverride;

  @visibleForTesting
  Future<Map<String, dynamic>> Function(
      String path, Map<String, dynamic> body)? testHttpPostOverride;

  @visibleForTesting
  Future<Map<String, dynamic>> Function(String path)? testHttpGetOverride;

  bool get hasGatewayProbeTransport =>
      hasApiBaseUrl || testHttpGetOverride != null;

  @visibleForTesting
  void setLiveModeForTesting(bool? value) {
    _testLiveModeOverride = value;
  }

  /// True when Supabase credentials were provided (via `--dart-define` or `.env`)
  /// and Supabase initialized.
  bool get isLiveMode =>
      _testLiveModeOverride ??
      (_isInitialized && _resolvedUrl.isNotEmpty && _effectiveKey.isNotEmpty);

  /// Active Supabase client in Live Mode, or null in offline Demo Mode.
  SupabaseClient? get client =>
      (_isInitialized && _resolvedUrl.isNotEmpty && _effectiveKey.isNotEmpty)
          ? Supabase.instance.client
          : null;

  /// Initializes Supabase from `--dart-define` values or the bundled `.env` file.
  static Future<void> initializeFromEnvironment() async {
    await instance._initialize();
  }

  Future<void> _initialize() async {
    if (_isInitialized) return;
    if (!dotenv.isInitialized) {
      try {
        await dotenv.load(fileName: '.env');
      } catch (_) {
        // Allow running without a .env file (e.g. widget tests or CI with --dart-define).
      }
    }

    final url = _resolvedUrl;
    final key = _effectiveKey;
    if (url.isEmpty || key.isEmpty) {
      _isInitialized = false;
      return;
    }

    await Supabase.initialize(
      url: url,
      publishableKey: key,
      authOptions: const FlutterAuthClientOptions(
        localStorage: _SecureLocalStorage(),
      ),
    );
    _isInitialized = true;
  }

  // ---------------------------------------------------------------------------
  // Auth
  // ---------------------------------------------------------------------------

  User? get currentUser => client?.auth.currentUser;
  Session? get currentSession => client?.auth.currentSession;

  Stream<AuthState> get onAuthStateChange =>
      client?.auth.onAuthStateChange ?? const Stream<AuthState>.empty();

  Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final c = _requireClient();
    return c.auth.signInWithPassword(email: email.trim(), password: password);
  }

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    Map<String, dynamic>? data,
  }) async {
    final c = _requireClient();
    return c.auth.signUp(
      email: email.trim(),
      password: password,
      data: data,
    );
  }

  Future<void> sendPasswordResetEmail(String email) async {
    final c = _requireClient();
    await c.auth.resetPasswordForEmail(email.trim());
  }

  Future<UserResponse> updatePassword(String newPassword) async {
    final c = _requireClient();
    return c.auth.updateUser(UserAttributes(password: newPassword));
  }

  Future<void> signOut() async {
    final c = client;
    if (c == null) return;
    await c.auth.signOut();
  }

  // ---------------------------------------------------------------------------
  // Profiles (joined with departments, semesters, academic_programs)
  // ---------------------------------------------------------------------------

  Future<UserProfile?> fetchProfile(String uid) async {
    final c = client;
    if (c == null) return null;

    final row = await c
        .from('profiles')
        .select(_profileSelect)
        .eq('id', uid)
        .maybeSingle();

    if (row == null) return null;
    return UserProfile.fromSupabase(row);
  }

  Future<UserProfile?> fetchCurrentProfile() async {
    final uid = currentUser?.id;
    if (uid == null) return null;
    return fetchProfile(uid);
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Returns true when [value] is a non-null RFC-4122 UUID string.
  static bool isValidUuid(String? value) =>
      value != null && _uuidRegex.hasMatch(value.trim());

  /// Builds a pending profile payload respecting `guard_profile_privileged_columns()`
  /// and omitting non-UUID fallback IDs (e.g. `'dept_cse'`, `'sem_1'`).
  static Map<String, dynamic> buildPendingProfilePayload({
    required String uid,
    required String fullName,
    required String email,
    required UserRole role,
    String? departmentId,
    String? semesterId,
    String? studentId,
    String? teacherCode,
    String? designation,
  }) {
    final safeRole = role == UserRole.teacher ? 'teacher' : 'student';
    return <String, dynamic>{
      'id': uid,
      'full_name': fullName.trim(),
      'email': email.trim(),
      'role': safeRole,
      'is_approved': false,
      'account_status': 'pending',
      if (isValidUuid(departmentId)) 'department_id': departmentId!.trim(),
      if (isValidUuid(semesterId)) 'semester_id': semesterId!.trim(),
      if (studentId != null && studentId.isNotEmpty) 'student_id': studentId,
      if (teacherCode != null && teacherCode.isNotEmpty)
        'teacher_code': teacherCode,
      if (designation != null && designation.isNotEmpty)
        'designation': designation,
    };
  }

  /// Inserts a pending student/teacher profile respecting `guard_profile_privileged_columns()`.
  Future<UserProfile?> insertPendingProfile({
    required String uid,
    required String fullName,
    required String email,
    required UserRole role,
    String? departmentId,
    String? semesterId,
    String? studentId,
    String? teacherCode,
    String? designation,
  }) async {
    final c = _requireClient();
    final payload = buildPendingProfilePayload(
      uid: uid,
      fullName: fullName,
      email: email,
      role: role,
      departmentId: departmentId,
      semesterId: semesterId,
      studentId: studentId,
      teacherCode: teacherCode,
      designation: designation,
    );

    await c.from('profiles').upsert(payload, onConflict: 'id');
    return fetchProfile(uid);
  }

  /// Updates a profile while stripping privileged columns for non-admin callers
  /// so `guard_profile_privileged_columns()` never throws 42501.
  Future<UserProfile?> updateProfile(
    String uid,
    Map<String, dynamic> updates, {
    bool isAdmin = false,
  }) async {
    final c = _requireClient();
    final sanitized = Map<String, dynamic>.from(updates);
    if (!isAdmin) {
      sanitized.removeWhere((key, _) => _privilegedProfileColumns.contains(key));
    }
    if (sanitized.isEmpty) {
      return fetchProfile(uid);
    }

    await c.from('profiles').update(sanitized).eq('id', uid);
    return fetchProfile(uid);
  }

  Future<List<Map<String, dynamic>>> fetchAllProfiles({
    String? accountStatus,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('profiles').select(_profileSelect);
    if (accountStatus != null && accountStatus.isNotEmpty) {
      query = query.eq('account_status', accountStatus);
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  // ---------------------------------------------------------------------------
  // Academic Metadata & Core ERP Tables
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchDepartments() async {
    final c = client;
    if (c == null) return const [];
    final rows = await c.from('departments').select().order('name');
    return List<Map<String, dynamic>>.from(rows);
  }

  static String _ordinalSemesterName(int index) {
    if (index % 100 >= 11 && index % 100 <= 13) {
      return '${index}th Semester';
    }
    switch (index % 10) {
      case 1:
        return '${index}st Semester';
      case 2:
        return '${index}nd Semester';
      case 3:
        return '${index}rd Semester';
      default:
        return '${index}th Semester';
    }
  }

  static int clampDepartmentSemesters(int totalSemesters) {
    return totalSemesters.clamp(2, 12);
  }

  Future<Map<String, dynamic>> createDepartmentWithSemesters({
    required String code,
    required String name,
    String? faculty,
    String? office,
    String? headTeacherName,
    String? headTeacherId,
    int totalSemesters = 8,
  }) async {
    final c = _requireClient();
    final safeTotal = clampDepartmentSemesters(totalSemesters);
    final inserted = await c
        .from('departments')
        .insert({
          'code': code.trim().toUpperCase(),
          'name': name.trim(),
          if (faculty != null && faculty.trim().isNotEmpty)
            'faculty': faculty.trim(),
          if (office != null && office.trim().isNotEmpty)
            'office': office.trim(),
          if (headTeacherName != null && headTeacherName.trim().isNotEmpty)
            'head_teacher_name': headTeacherName.trim(),
          if (isValidUuid(headTeacherId))
            'head_teacher_id': headTeacherId!.trim(),
          'total_semesters': safeTotal,
          'status': 'Active',
        })
        .select()
        .single();
    final dept = Map<String, dynamic>.from(inserted);
    final deptId = (dept['id'] ?? '').toString();
    if (isValidUuid(deptId)) {
      final semRows = List.generate(safeTotal, (i) {
        final order = i + 1;
        return {
          'department_id': deptId,
          'name': _ordinalSemesterName(order),
          'order_index': order,
        };
      });
      await c.from('semesters').insert(semRows);
    }
    return dept;
  }

  Future<void> updateDepartment(
    String id,
    Map<String, dynamic> updates,
  ) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('departments').update(updates).eq('id', id.trim());
  }

  Future<void> deleteDepartment(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('departments').delete().eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchSemesters({
    String? departmentId,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('semesters').select();
    if (departmentId != null && departmentId.isNotEmpty) {
      query = query.eq('department_id', departmentId);
    }
    final rows = await query.order('order_index');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchAcademicPrograms({
    bool activeOnly = true,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('academic_programs').select();
    if (activeOnly) {
      query = query.eq('is_enabled', true);
    }
    final rows = await query.order('sort_order');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchNotices({
    String? category,
    String? search,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('notices').select();
    if (category != null && category.isNotEmpty && category != 'All') {
      query = query.eq('category', category);
    }
    if (search != null && search.trim().isNotEmpty) {
      query = query.ilike('title', '%${search.trim()}%');
    }
    final rows = await query
        .order('pinned', ascending: false)
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> createNotice(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('notices').insert(data);
  }

  Future<void> updateNotice(String id, Map<String, dynamic> updates) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('notices').update(updates).eq('id', id.trim());
  }

  Future<void> deleteNotice(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('notices').delete().eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchClassRoutines({
    String? departmentName,
    String? semesterName,
    String? teacherId,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('class_routines').select();
    if (departmentName != null && departmentName.isNotEmpty) {
      query = query.eq('department_name', departmentName);
    }
    if (semesterName != null && semesterName.isNotEmpty) {
      query = query.eq('semester_name', semesterName);
    }
    if (teacherId != null && teacherId.isNotEmpty) {
      query = query.eq('teacher_id', teacherId);
    }
    final rows = await query
        .order('day_of_week', ascending: true)
        .order('start_time', ascending: true);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> upsertClassRoutine(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('class_routines').upsert(data);
  }

  Future<void> deleteClassRoutine(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('class_routines').delete().eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchStudentGrades({
    String? studentProfileId,
    String? courseCode,
    String? examTermId,
    String? departmentId,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('student_grades').select();
    if (studentProfileId != null && studentProfileId.isNotEmpty) {
      query = query.eq('student_profile_id', studentProfileId);
    }
    if (courseCode != null && courseCode.isNotEmpty) {
      query = query.eq('course_code', courseCode);
    }
    if (isValidUuid(examTermId)) {
      query = query.eq('exam_term_id', examTermId!.trim());
    }
    if (isValidUuid(departmentId)) {
      query = query.eq('department_id', departmentId!.trim());
    }
    final rows = await query.order('updated_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> upsertStudentGrade(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('student_grades').upsert(data);
  }

  /// Safely inserts or updates `student_grades` rows respecting the
  /// expression unique index `idx_student_grades_course_student_term` on
  /// `(course_code, student_id, COALESCE(exam_term_id, '00000000-...'))`.
  Future<void> upsertStudentGradesBatch(List<Map<String, dynamic>> rows) async {
    final c = _requireClient();
    if (rows.isEmpty) return;

    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final courseCode = (row['course_code'] ?? '').toString().trim();
      final studentId = (row['student_id'] ?? '').toString().trim();
      if (courseCode.isEmpty || studentId.isEmpty) continue;
      final termId = row['exam_term_id']?.toString().trim() ?? '';
      final key = '$courseCode::$termId';
      grouped.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(row);
    }

    for (final entry in grouped.entries) {
      final batch = entry.value;
      final courseCode = (batch.first['course_code'] ?? '').toString().trim();
      final rawTermId = batch.first['exam_term_id']?.toString().trim();
      final hasTerm = isValidUuid(rawTermId);

      var query = c
          .from('student_grades')
          .select('id, student_id')
          .eq('course_code', courseCode);
      if (hasTerm) {
        query = query.eq('exam_term_id', rawTermId!);
      } else {
        query = query.isFilter('exam_term_id', null);
      }

      final existingRows = List<Map<String, dynamic>>.from(await query);
      final existingByStudent = <String, String>{};
      for (final ex in existingRows) {
        final sid = (ex['student_id'] ?? '').toString().trim();
        final id = (ex['id'] ?? '').toString().trim();
        if (sid.isNotEmpty && id.isNotEmpty) {
          existingByStudent[sid] = id;
        }
      }

      final toInsert = <Map<String, dynamic>>[];
      for (final item in batch) {
        final sid = (item['student_id'] ?? '').toString().trim();
        final payload = Map<String, dynamic>.from(item);
        payload['updated_at'] ??= DateTime.now().toIso8601String();
        if (!hasTerm) {
          payload.remove('exam_term_id');
        }
        final existingId = existingByStudent[sid];
        if (existingId != null) {
          payload.remove('id');
          await c.from('student_grades').update(payload).eq('id', existingId);
        } else {
          final idVal = payload['id']?.toString();
          if (!isValidUuid(idVal)) {
            payload.remove('id');
          }
          toInsert.add(payload);
        }
      }
      if (toInsert.isNotEmpty) {
        await c.from('student_grades').insert(toInsert);
      }
    }
  }

  Future<List<Map<String, dynamic>>> fetchGradebookPolicies({
    String? courseCode,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('gradebook_policies').select();
    if (courseCode != null && courseCode.trim().isNotEmpty) {
      query = query.eq('course_code', courseCode.trim());
    }
    final rows = await query.order('course_code');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> upsertGradebookPolicy(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('gradebook_policies').upsert(data, onConflict: 'course_code');
  }

  Future<List<Map<String, dynamic>>> fetchCourseMaterials({
    String? courseCode,
    String? type,
    String? category,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('course_materials').select();
    if (courseCode != null &&
        courseCode.isNotEmpty &&
        courseCode != 'All Courses') {
      query = query.eq('course_code', courseCode);
    }
    final effectiveType = (type != null && type.isNotEmpty) ? type : category;
    if (effectiveType != null &&
        effectiveType.isNotEmpty &&
        effectiveType != 'All' &&
        effectiveType != 'All Types') {
      query = query.eq('type', effectiveType);
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> insertCourseMaterial(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('course_materials').insert(data);
  }

  Future<void> deleteCourseMaterial(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('course_materials').delete().eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchAttendanceSessions({
    bool activeOnly = false,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('attendance_sessions').select();
    if (activeOnly) {
      query = query.eq('is_live', true);
    }
    final rows = await query.order('updated_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> upsertAttendanceSession(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('attendance_sessions').upsert(data);
  }

  static List<Map<String, dynamic>> normalizeAttendanceRecordRows(
    List<Map<String, dynamic>> rows, {
    DateTime? now,
  }) {
    final todayStr = (now ?? DateTime.now()).toIso8601String().split('T').first;
    return rows.where((r) {
      final sid = (r['session_id'] ?? '').toString().trim();
      final pid = r['student_profile_id']?.toString();
      return sid.isNotEmpty && isValidUuid(pid);
    }).map((r) {
      final copy = Map<String, dynamic>.from(r);
      final existingDate = (copy['date_str'] ?? '').toString().trim();
      if (existingDate.isEmpty) {
        copy['date_str'] = todayStr;
      }
      return copy;
    }).toList();
  }

  Future<void> upsertAttendanceRecords(List<Map<String, dynamic>> rows) async {
    final c = _requireClient();
    final valid = normalizeAttendanceRecordRows(rows);
    if (valid.isEmpty) return;
    await c
        .from('attendance_records')
        .upsert(valid, onConflict: 'session_id,student_profile_id');
  }

  Future<List<Map<String, dynamic>>> fetchAttendanceRecords({
    String? sessionId,
    String? studentProfileId,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('attendance_records').select();
    if (sessionId != null && sessionId.isNotEmpty) {
      query = query.eq('session_id', sessionId);
    }
    if (studentProfileId != null && studentProfileId.isNotEmpty) {
      query = query.eq('student_profile_id', studentProfileId);
    }
    final rows = await query.order('checked_in_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  static String buildCanonicalThreadId(String userA, String userB) {
    final pair = [userA.trim(), userB.trim()]..sort();
    return pair.join('::');
  }

  static Map<String, List<String>> normalizeReactionsMap(dynamic raw) {
    if (raw is! Map) return const {};
    final result = <String, List<String>>{};
    raw.forEach((key, value) {
      final emoji = key.toString();
      if (emoji.isEmpty) return;
      if (value is Iterable) {
        final users = value
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList();
        if (users.isNotEmpty) {
          result[emoji] = users;
        }
      }
    });
    return result;
  }

  static Map<String, List<String>> toggleReactionMap(
    Map<String, List<String>> current,
    String emoji,
    String userId,
  ) {
    final next = <String, List<String>>{
      for (final entry in current.entries)
        entry.key: List<String>.from(entry.value),
    };
    final list = next[emoji] ?? <String>[];
    if (list.contains(userId)) {
      list.remove(userId);
    } else {
      list.add(userId);
    }
    if (list.isEmpty) {
      next.remove(emoji);
    } else {
      next[emoji] = list;
    }
    return next;
  }

  Future<List<Map<String, dynamic>>> fetchDirectMessages(
    String userId, {
    String? threadId,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c
        .from('direct_messages')
        .select()
        .or('sender_id.eq.$userId,recipient_id.eq.$userId');
    if (threadId != null && threadId.isNotEmpty) {
      query = query.eq('thread_id', threadId);
    }
    final rows = await query.order('created_at', ascending: true);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> sendDirectMessage({
    required String senderId,
    required String senderName,
    required String recipientId,
    required String recipientName,
    required String body,
    String? threadId,
    String? attachmentUrl,
  }) async {
    final c = _requireClient();
    final resolvedThreadId = (threadId != null && threadId.isNotEmpty)
        ? threadId
        : buildCanonicalThreadId(senderId, recipientId);
    final row = await c
        .from('direct_messages')
        .insert({
          'thread_id': resolvedThreadId,
          'sender_id': senderId,
          'sender_name': senderName,
          'recipient_id': recipientId,
          'recipient_name': recipientName,
          'body': body,
          if (attachmentUrl != null && attachmentUrl.isNotEmpty)
            'attachment_url': attachmentUrl,
        })
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  }

  Future<void> markDirectMessagesRead({
    required String threadId,
    required String recipientId,
  }) async {
    final c = client;
    if (c == null || !isValidUuid(recipientId) || threadId.isEmpty) return;
    await c
        .from('direct_messages')
        .update({'is_read': true})
        .eq('thread_id', threadId)
        .eq('recipient_id', recipientId)
        .eq('is_read', false);
  }

  Future<void> updateDirectMessageReactions({
    required String messageId,
    required Map<String, List<String>> reactions,
  }) async {
    final c = client;
    if (c == null || !isValidUuid(messageId)) return;
    await c
        .from('direct_messages')
        .update({'reactions': reactions})
        .eq('id', messageId);
  }

  Future<void> toggleDirectMessagePin({
    required String threadId,
    required String messageId,
    required bool isPinned,
  }) async {
    final c = client;
    if (c == null || !isValidUuid(messageId) || threadId.isEmpty) return;
    if (isPinned) {
      await c
          .from('direct_messages')
          .update({'is_pinned': false})
          .eq('thread_id', threadId)
          .eq('is_pinned', true)
          .neq('id', messageId);
    }
    await c
        .from('direct_messages')
        .update({'is_pinned': isPinned})
        .eq('id', messageId);
  }

  Future<void> updateDirectMessage(
    String messageId,
    Map<String, dynamic> updates,
  ) async {
    final c = _requireClient();
    await c.from('direct_messages').update(updates).eq('id', messageId);
  }

  Future<List<Map<String, dynamic>>> fetchStudentInvoices({
    String? studentProfileId,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('student_invoices').select();
    if (studentProfileId != null && studentProfileId.isNotEmpty) {
      query = query.eq('student_profile_id', studentProfileId);
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> updateStudentInvoice(
    String id,
    Map<String, dynamic> updates,
  ) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('student_invoices').update(updates).eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchPayments({String? userId}) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('payments').select();
    if (userId != null && userId.isNotEmpty) {
      query = query.eq('user_id', userId);
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> createPayment(Map<String, dynamic> data) async {
    final c = _requireClient();
    final inserted =
        await c.from('payments').insert(data).select().single();
    return Map<String, dynamic>.from(inserted);
  }

  Future<void> updatePayment(String id, Map<String, dynamic> updates) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('payments').update(updates).eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchTeacherWages({
    String? teacherId,
  }) async {
    final c = client;
    if (c == null) return const [];

    var query = c.from('teacher_wages').select();
    if (teacherId != null && teacherId.isNotEmpty) {
      query = query.eq('teacher_id', teacherId);
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> createTeacherWagesBatch(List<Map<String, dynamic>> rows) async {
    final c = _requireClient();
    if (rows.isEmpty) return;
    await c.from('teacher_wages').insert(rows);
  }

  Future<void> updateTeacherWage(
    String id,
    Map<String, dynamic> updates,
  ) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('teacher_wages').update(updates).eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchAuditLogs({int limit = 50}) async {
    final c = client;
    if (c == null) return const [];
    final rows = await c
        .from('audit_logs')
        .select()
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> insertAuditLog(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('audit_logs').insert(data);
  }

  /// Provisions a campus user via an ephemeral `SupabaseClient` using
  /// in-memory `GotrueAsyncStorage` so the active Admin session in
  /// `_SecureLocalStorage` is never overwritten.
  Future<UserProfile?> provisionInvitedUser({
    required String fullName,
    required String email,
    required String password,
    required UserRole role,
    String? departmentId,
    String? departmentCode,
    String? designation,
    double? baseSalary,
  }) async {
    final c = _requireClient();
    if (_supabaseUrl.isEmpty || _effectiveKey.isEmpty) {
      throw StateError('Supabase environment keys are not configured.');
    }

    final safeRole =
        role == UserRole.teacher ? UserRole.teacher : UserRole.student;
    final resolvedDeptCode =
        (departmentCode != null && departmentCode.trim().isNotEmpty)
            ? departmentCode.trim().toUpperCase()
            : 'CSE';

    final ephemeral = SupabaseClient(
      _supabaseUrl,
      _effectiveKey,
      authOptions: AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: _InMemoryGotrueStorage(),
      ),
    );

    String createdUid;
    try {
      final res = await ephemeral.auth.signUp(
        email: email.trim(),
        password: password,
        data: <String, dynamic>{
          'full_name': fullName.trim(),
          'role': safeRole.dbValue,
          if (isValidUuid(departmentId)) 'department_id': departmentId!.trim(),
          'department_code': resolvedDeptCode,
          if (designation != null && designation.trim().isNotEmpty)
            'designation': designation.trim(),
        },
      );
      final user = res.user;
      if (user == null) {
        throw StateError('User provisioning failed: auth user ID missing.');
      }
      createdUid = user.id;
    } finally {
      await ephemeral.dispose();
    }

    String academicId;
    try {
      academicId = await generateAcademicId(
        role: safeRole.dbValue,
        deptCode: resolvedDeptCode,
      );
    } catch (_) {
      academicId = safeRole == UserRole.teacher
          ? 'FAC-$resolvedDeptCode-${DateTime.now().millisecondsSinceEpoch % 10000}'
          : '${DateTime.now().year.toString().substring(2)}-$resolvedDeptCode-${DateTime.now().millisecondsSinceEpoch % 10000}';
    }

    final payload = <String, dynamic>{
      'id': createdUid,
      'full_name': fullName.trim(),
      'email': email.trim(),
      'role': safeRole.dbValue,
      'is_approved': true,
      'account_status': 'active',
      'reviewed_at': DateTime.now().toIso8601String(),
      if (currentUser?.id != null) 'reviewed_by': currentUser!.id,
      if (isValidUuid(departmentId)) 'department_id': departmentId!.trim(),
      if (safeRole == UserRole.student) 'student_id': academicId,
      if (safeRole == UserRole.teacher) 'teacher_code': academicId,
      if (designation != null && designation.trim().isNotEmpty)
        'designation': designation.trim(),
      if (safeRole == UserRole.teacher && baseSalary != null && baseSalary >= 0)
        'base_salary': baseSalary,
    };

    await c.from('profiles').upsert(payload, onConflict: 'id');
    return fetchProfile(createdUid);
  }

  Future<Map<String, dynamic>?> fetchSystemSettings() async {
    final c = client;
    if (c == null) return null;
    final row = await c.from('system_settings').select().maybeSingle();
    return row;
  }

  // ---------------------------------------------------------------------------
  // Wave 5 Optional Tables (guarded for pre/post-migration compatibility)
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchStudentInquiries({
    String? studentProfileId,
    String? teacherProfileId,
  }) async {
    final c = client;
    if (c == null) return const [];
    try {
      var query = c.from('student_inquiries').select();
      if (studentProfileId != null && studentProfileId.isNotEmpty) {
        query = query.eq('student_profile_id', studentProfileId);
      }
      if (teacherProfileId != null && teacherProfileId.isNotEmpty) {
        if (isValidUuid(teacherProfileId)) {
          final tid = teacherProfileId.trim();
          query = query.or(
            'teacher_profile_id.eq.$tid,teacher_profile_id.is.null',
          );
        } else {
          query = query.eq('teacher_profile_id', teacherProfileId);
        }
      }
      final rows = await query.order('created_at', ascending: false);
      return List<Map<String, dynamic>>.from(rows);
    } catch (_) {
      return const [];
    }
  }

  Future<void> createStudentInquiry(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('student_inquiries').insert(data);
  }

  Future<void> replyToStudentInquiry(
    String id,
    String replyText, {
    String status = 'replied',
  }) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    final now = DateTime.now().toIso8601String();
    await c.from('student_inquiries').update({
      'reply_text': replyText.trim(),
      'replied_at': now,
      'status': status,
      'updated_at': now,
    }).eq('id', id.trim());
  }

  Future<void> approveStudentInquiry(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('student_inquiries').update({
      'status': 'approved',
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', id.trim());
  }

  Future<void> closeStudentInquiry(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('student_inquiries').update({
      'status': 'closed',
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchSectionSwapRequests({
    String? studentProfileId,
  }) async {
    final c = client;
    if (c == null) return const [];
    try {
      var query = c.from('section_swap_requests').select();
      if (studentProfileId != null && studentProfileId.isNotEmpty) {
        query = query.eq('student_profile_id', studentProfileId);
      }
      final rows = await query.order('created_at', ascending: false);
      return List<Map<String, dynamic>>.from(rows);
    } catch (_) {
      return const [];
    }
  }

  Future<void> createSectionSwapRequest(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('section_swap_requests').insert(data);
  }

  Future<void> deleteSectionSwapRequest(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('section_swap_requests').delete().eq('id', id.trim());
  }

  Future<void> updateSectionSwapRequestStatus({
    required String id,
    required String status,
    String? reviewedBy,
    String? reviewerNote,
  }) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    final now = DateTime.now().toIso8601String();
    await c.from('section_swap_requests').update({
      'status': status,
      if (isValidUuid(reviewedBy)) 'reviewed_by': reviewedBy!.trim(),
      if (reviewerNote != null && reviewerNote.trim().isNotEmpty)
        'reviewer_note': reviewerNote.trim(),
      'reviewed_at': now,
      'updated_at': now,
    }).eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchStudentAffiliations(
    String studentProfileId,
  ) async {
    final c = client;
    if (c == null) return const [];
    try {
      final rows = await c
          .from('student_affiliations')
          .select()
          .eq('student_profile_id', studentProfileId)
          .order('created_at', ascending: false);
      return List<Map<String, dynamic>>.from(rows);
    } catch (_) {
      return const [];
    }
  }

  Future<void> upsertStudentAffiliation(Map<String, dynamic> data) async {
    final c = _requireClient();
    await c.from('student_affiliations').upsert(data);
  }

  Future<void> deleteStudentAffiliation(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('student_affiliations').delete().eq('id', id.trim());
  }

  Future<List<Map<String, dynamic>>> fetchSubjects({
    String? departmentId,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('subjects').select();
    if (isValidUuid(departmentId)) {
      query = query.eq('department_id', departmentId!.trim());
    }
    final rows = await query.order('code');
    return List<Map<String, dynamic>>.from(rows);
  }

  // ---------------------------------------------------------------------------
  // 4 RPCs
  // ---------------------------------------------------------------------------

  Future<List<UserProfile>> getCampusDirectory() async {
    final c = client;
    if (c == null) return const [];

    final res = await c.rpc('get_campus_directory');
    if (res is! List) return const [];
    return res
        .whereType<Map>()
        .map((row) => UserProfile.fromSupabase(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<Map<String, dynamic>> submitAttendanceCheckIn({
    required String sessionId,
    String? token,
    String? pin,
  }) async {
    final c = _requireClient();
    final res = await c.rpc(
      'submit_attendance_checkin',
      params: <String, dynamic>{
        'p_session_id': sessionId,
        'p_token': token,
        'p_pin': pin,
      },
    );
    if (res is Map<String, dynamic>) return res;
    if (res is Map) return Map<String, dynamic>.from(res);
    return <String, dynamic>{'success': true};
  }

  Future<int> incrementMaterialDownload(String materialId) async {
    final c = client;
    if (c == null || !isValidUuid(materialId)) return 0;
    final res = await c.rpc(
      'increment_material_download',
      params: <String, dynamic>{'p_material_id': materialId.trim()},
    );
    if (res is int) return res;
    return int.tryParse(res?.toString() ?? '') ?? 0;
  }

  Future<String> generateAcademicId({
    required String role,
    required String deptCode,
    int? admissionYear,
  }) async {
    final c = _requireClient();
    final res = await c.rpc(
      'generate_academic_id',
      params: <String, dynamic>{
        'p_role': role,
        'p_dept_code': deptCode,
        'p_admission_year': ?admissionYear,
      },
    );
    return res.toString();
  }

  // ---------------------------------------------------------------------------
  // 5 Storage Buckets & FilePicker Helper
  // ---------------------------------------------------------------------------

  Future<String?> uploadFile({
    required String bucket,
    required String path,
    required Uint8List bytes,
    String? contentType,
    bool upsert = true,
    int expiresInSeconds = 3600,
  }) async {
    final c = _requireClient();
    final uid = c.auth.currentUser?.id;

    var resolvedPath = path.replaceAll(RegExp(r'^/+'), '');
    if (_ownerScopedBuckets.contains(bucket) && uid != null) {
      final isAdminBranding =
          bucket == bucketAvatars && resolvedPath.startsWith('branding/');
      if (!isAdminBranding && !resolvedPath.startsWith('$uid/')) {
        resolvedPath = '$uid/$resolvedPath';
      }
    }

    await c.storage.from(bucket).uploadBinary(
          resolvedPath,
          bytes,
          fileOptions: FileOptions(
            upsert: upsert,
            contentType: contentType,
          ),
        );

    if (_privateBuckets.contains(bucket)) {
      return createSignedUrl(
        bucket,
        resolvedPath,
        expiresInSeconds: expiresInSeconds,
      );
    }
    return getPublicUrl(bucket, resolvedPath);
  }

  Future<List<Map<String, dynamic>>> listAcademicDocumentFiles(
    String uid,
  ) async {
    final c = client;
    if (c == null || !isValidUuid(uid)) return const [];
    try {
      final files = await c.storage
          .from(bucketAcademicDocuments)
          .list(path: uid.trim());
      final results = <Map<String, dynamic>>[];
      for (final f in files) {
        if (f.name.isEmpty || f.name.startsWith('.')) continue;
        final path = '${uid.trim()}/${f.name}';
        final url = await createSignedUrl(
          bucketAcademicDocuments,
          path,
          expiresInSeconds: 3600,
        );
        results.add(<String, dynamic>{
          'name': f.name,
          'path': path,
          'url': url,
          'updated_at': f.updatedAt,
          'size': f.metadata?['size'],
        });
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  String? getPublicUrl(String bucket, String path) {
    final c = client;
    if (c == null) return null;
    return c.storage.from(bucket).getPublicUrl(path);
  }

  Future<String?> createSignedUrl(
    String bucket,
    String path, {
    int expiresInSeconds = 3600,
  }) async {
    final c = client;
    if (c == null) return null;
    return c.storage.from(bucket).createSignedUrl(path, expiresInSeconds);
  }

  Future<Uint8List?> readPlatformFileBytes(PlatformFile file) async {
    try {
      return await file.readAsBytes();
    } catch (_) {
      if (!kIsWeb && file.path != null && file.path!.isNotEmpty) {
        final ioFile = File(file.path!);
        if (await ioFile.exists()) {
          return ioFile.readAsBytes();
        }
      }
      return null;
    }
  }

  /// Picks a single file using `file_picker` v13 static API (`FilePicker.pickFile`).
  Future<PlatformFile?> pickSingleFile({
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    String? dialogTitle,
  }) async {
    if (testFilePickerOverride != null) {
      return testFilePickerOverride!();
    }
    return FilePicker.pickFile(
      dialogTitle: dialogTitle,
      type: type,
      allowedExtensions: allowedExtensions,
    );
  }

  /// Picks multiple files using `file_picker` v13 static API (`FilePicker.pickFiles`).
  Future<List<PlatformFile>> pickMultipleFiles({
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    String? dialogTitle,
  }) {
    return FilePicker.pickFiles(
      dialogTitle: dialogTitle,
      type: type,
      allowedExtensions: allowedExtensions,
    );
  }

  // ---------------------------------------------------------------------------
  // 4 Realtime Streams (empty in Demo Mode)
  // ---------------------------------------------------------------------------

  Stream<List<Map<String, dynamic>>> streamNotices() {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('notices')
        .stream(primaryKey: const ['id'])
        .order('created_at', ascending: false);
  }

  Stream<List<Map<String, dynamic>>> streamDirectMessages(String userId) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('direct_messages')
        .stream(primaryKey: const ['id'])
        .order('created_at', ascending: true)
        .map(
          (rows) => rows
              .where((r) =>
                  r['sender_id'] == userId || r['recipient_id'] == userId)
              .toList(),
        );
  }

  Stream<List<Map<String, dynamic>>> streamAttendanceSessions() {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('attendance_sessions')
        .stream(primaryKey: const ['id'])
        .order('updated_at', ascending: false);
  }

  Stream<List<Map<String, dynamic>>> streamStudentGrades({
    String? studentProfileId,
  }) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base = c.from('student_grades').stream(primaryKey: const ['id']);
    if (isValidUuid(studentProfileId)) {
      return base
          .eq('student_profile_id', studentProfileId!.trim())
          .order('updated_at', ascending: false);
    }
    return base.order('updated_at', ascending: false);
  }

  Stream<List<Map<String, dynamic>>> streamStudentInquiries({
    String? studentProfileId,
  }) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base = c.from('student_inquiries').stream(primaryKey: const ['id']);
    if (isValidUuid(studentProfileId)) {
      return base
          .eq('student_profile_id', studentProfileId!.trim())
          .order('created_at', ascending: false);
    }
    return base.order('created_at', ascending: false);
  }

  Stream<List<Map<String, dynamic>>> streamSectionSwapRequests({
    String? studentProfileId,
  }) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base =
        c.from('section_swap_requests').stream(primaryKey: const ['id']);
    if (isValidUuid(studentProfileId)) {
      return base
          .eq('student_profile_id', studentProfileId!.trim())
          .order('created_at', ascending: false);
    }
    return base.order('created_at', ascending: false);
  }

  Stream<List<Map<String, dynamic>>> streamAllProfiles() {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('profiles')
        .stream(primaryKey: const ['id'])
        .order('created_at', ascending: false);
  }

  Stream<List<Map<String, dynamic>>> streamTeacherWages({String? teacherId}) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base = c.from('teacher_wages').stream(primaryKey: const ['id']);
    if (isValidUuid(teacherId)) {
      return base
          .eq('teacher_id', teacherId!.trim())
          .order('created_at', ascending: false);
    }
    return base.order('created_at', ascending: false);
  }

  Stream<List<Map<String, dynamic>>> streamPayments() {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('payments')
        .stream(primaryKey: const ['id'])
        .order('created_at', ascending: false);
  }

  // ---------------------------------------------------------------------------
  // M5.1 Advising, Assignments, ID Card Requests & Guardian Portal API
  // ---------------------------------------------------------------------------

  static const Set<String> allowedIdCardStatuses = {
    'payment_pending',
    'queued_for_print',
    'printing',
    'ready_for_pickup',
    'collected',
  };

  Future<List<Map<String, dynamic>>> fetchAdvisingSubmissions({
    String? studentProfileId,
    String? studentId,
    String? departmentCode,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('advising_submissions').select();
    if (isValidUuid(studentProfileId)) {
      query = query.eq('student_profile_id', studentProfileId!.trim());
    }
    if (studentId != null && studentId.trim().isNotEmpty) {
      query = query.eq('student_id', studentId.trim());
    }
    if (departmentCode != null && departmentCode.trim().isNotEmpty) {
      query = query.eq('department_code', departmentCode.trim());
    }
    final rows = await query.order('submitted_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> upsertAdvisingSubmission(
    Map<String, dynamic> payload,
  ) async {
    final c = _requireClient();
    final clean = Map<String, dynamic>.from(payload);
    final rawUid = clean['student_profile_id']?.toString();
    if (!isValidUuid(rawUid)) {
      final uid = currentUser?.id;
      if (uid != null && isValidUuid(uid)) {
        clean['student_profile_id'] = uid;
      } else {
        clean.remove('student_profile_id');
      }
    }

    final rawId = clean['id']?.toString();
    if (isValidUuid(rawId)) {
      final res = await c
          .from('advising_submissions')
          .upsert(clean, onConflict: 'id')
          .select()
          .single();
      return Map<String, dynamic>.from(res);
    }

    clean.remove('id');
    final res = await c
        .from('advising_submissions')
        .insert(clean)
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Stream<List<Map<String, dynamic>>> streamAdvisingSubmissions({
    String? studentProfileId,
  }) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base = c.from('advising_submissions').stream(primaryKey: const ['id']);
    if (isValidUuid(studentProfileId)) {
      return base
          .eq('student_profile_id', studentProfileId!.trim())
          .order('submitted_at', ascending: false);
    }
    return base.order('submitted_at', ascending: false);
  }

  Future<List<Map<String, dynamic>>> fetchAssignments({
    String? departmentId,
    String? courseCode,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('assignments').select();
    if (isValidUuid(departmentId)) {
      query = query.eq('department_id', departmentId!.trim());
    }
    if (courseCode != null && courseCode.trim().isNotEmpty) {
      query = query.eq('course_code', courseCode.trim());
    }
    final rows = await query.order('due_date', ascending: true);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchAssignmentSubmissions({
    String? assignmentId,
    String? studentProfileId,
    String? studentId,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('assignment_submissions').select();
    if (isValidUuid(assignmentId)) {
      query = query.eq('assignment_id', assignmentId!.trim());
    }
    if (isValidUuid(studentProfileId)) {
      query = query.eq('student_profile_id', studentProfileId!.trim());
    }
    if (studentId != null && studentId.trim().isNotEmpty) {
      query = query.eq('student_id', studentId.trim());
    }
    final rows = await query.order('submitted_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  static String? _assignmentMimeType(String ext) {
    switch (ext.toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'zip':
        return 'application/zip';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      default:
        return null;
    }
  }

  Future<String?> uploadAssignmentSubmissionFile({
    required PlatformFile file,
    required String assignmentId,
    int expiresInSeconds = 604800,
  }) async {
    _requireClient();
    final bytes = await readPlatformFileBytes(file);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Selected file could not be read or is empty.');
    }
    if (bytes.length > 26214400) {
      throw StateError('Assignment file exceeds the 25 MB upload limit.');
    }

    final dotIdx = file.name.lastIndexOf('.');
    final ext = (dotIdx > 0 && dotIdx < file.name.length - 1)
        ? file.name.substring(dotIdx + 1).toLowerCase()
        : 'pdf';
    final contentType = _assignmentMimeType(ext);
    if (contentType == null) {
      throw ArgumentError(
        'Unsupported file type .$ext. Allowed: pdf, zip, docx, png, jpg.',
      );
    }

    final rawBase = dotIdx > 0 ? file.name.substring(0, dotIdx) : file.name;
    final safeBase = rawBase.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final trimmedBase =
        safeBase.length > 40 ? safeBase.substring(0, 40) : safeBase;
    final safeAsg = assignmentId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final objectPath =
        '$safeAsg/${DateTime.now().millisecondsSinceEpoch}_$trimmedBase.$ext';

    return uploadFile(
      bucket: bucketAssignmentSubmissions,
      path: objectPath,
      bytes: bytes,
      contentType: contentType,
      expiresInSeconds: expiresInSeconds,
    );
  }

  Future<Map<String, dynamic>> upsertAssignmentSubmission(
    Map<String, dynamic> payload,
  ) async {
    final c = _requireClient();
    final assignmentId = payload['assignment_id']?.toString();
    if (!isValidUuid(assignmentId)) {
      throw ArgumentError('Valid assignment_id UUID is required.');
    }
    final clean = Map<String, dynamic>.from(payload);
    final rawUid = clean['student_profile_id']?.toString();
    if (!isValidUuid(rawUid)) {
      final uid = currentUser?.id;
      if (uid != null && isValidUuid(uid)) {
        clean['student_profile_id'] = uid;
      } else {
        clean.remove('student_profile_id');
      }
    }
    if (!isValidUuid(clean['id']?.toString())) {
      clean.remove('id');
    }

    final res = await c
        .from('assignment_submissions')
        .upsert(clean, onConflict: 'assignment_id,student_id')
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Future<String?> resolveAssignmentStorageUrl(
    String? rawUrl, {
    int expiresInSeconds = 3600,
  }) async {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (client == null) return trimmed;

    if (trimmed.startsWith('storage://assignment-submissions/')) {
      final objectPath =
          trimmed.substring('storage://assignment-submissions/'.length);
      return createSignedUrl(
        bucketAssignmentSubmissions,
        objectPath,
        expiresInSeconds: expiresInSeconds,
      );
    }

    final match = RegExp(
      r'/storage/v1/object/(?:authenticated|sign|public)/assignment-submissions/([^?]+)',
    ).firstMatch(trimmed);
    if (match != null && match.group(1) != null) {
      return createSignedUrl(
        bucketAssignmentSubmissions,
        Uri.decodeComponent(match.group(1)!),
        expiresInSeconds: expiresInSeconds,
      );
    }

    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return createSignedUrl(
        bucketAssignmentSubmissions,
        trimmed,
        expiresInSeconds: expiresInSeconds,
      );
    }

    return trimmed;
  }

  Stream<List<Map<String, dynamic>>> streamAssignmentSubmissions({
    String? studentProfileId,
  }) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base =
        c.from('assignment_submissions').stream(primaryKey: const ['id']);
    if (isValidUuid(studentProfileId)) {
      return base
          .eq('student_profile_id', studentProfileId!.trim())
          .order('submitted_at', ascending: false);
    }
    return base.order('submitted_at', ascending: false);
  }

  Future<List<Map<String, dynamic>>> fetchIdCardRequests({
    String? userId,
    String? academicId,
    String? departmentCode,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('id_card_requests').select();
    if (isValidUuid(userId)) {
      query = query.eq('user_id', userId!.trim());
    }
    if (academicId != null && academicId.trim().isNotEmpty) {
      query = query.eq('academic_id', academicId.trim());
    }
    if (departmentCode != null && departmentCode.trim().isNotEmpty) {
      query = query.eq('department_code', departmentCode.trim());
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> createIdCardRequest(
    Map<String, dynamic> payload,
  ) async {
    final c = _requireClient();
    final reqType = (payload['request_type'] ?? '').toString();
    if (reqType != 'initial' && reqType != 'reissue') {
      throw ArgumentError('request_type must be initial or reissue.');
    }
    final status = (payload['status'] ?? 'queued_for_print').toString();
    if (!allowedIdCardStatuses.contains(status)) {
      throw ArgumentError('Invalid id_card_requests status: $status');
    }

    final clean = Map<String, dynamic>.from(payload);
    final rawUid = clean['user_id']?.toString();
    if (!isValidUuid(rawUid)) {
      final uid = currentUser?.id;
      if (uid != null && isValidUuid(uid)) {
        clean['user_id'] = uid;
      }
    }

    final res = await c
        .from('id_card_requests')
        .insert(clean)
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Stream<List<Map<String, dynamic>>> streamIdCardRequests({
    String? userId,
  }) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base = c.from('id_card_requests').stream(primaryKey: const ['id']);
    if (isValidUuid(userId)) {
      return base
          .eq('user_id', userId!.trim())
          .order('created_at', ascending: false);
    }
    return base.order('created_at', ascending: false);
  }

  Future<Map<String, dynamic>> _postPortalJson(
    String path,
    Map<String, dynamic> body, {
    String? overrideBaseUrl,
  }) async {
    if (testHttpPostOverride != null) {
      return testHttpPostOverride!(path, body);
    }

    final rawBase = (overrideBaseUrl != null && overrideBaseUrl.trim().isNotEmpty)
        ? overrideBaseUrl.trim().replaceAll(RegExp(r'/+$'), '')
        : apiBaseUrl;
    if (rawBase.isEmpty) {
      throw StateError(
        'Portal API base URL (UNICAMPUS_API_BASE_URL) is not configured.',
      );
    }

    final uri = Uri.tryParse('$rawBase$path');
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError('Invalid Portal API URL: $rawBase$path');
    }

    final httpClient = HttpClient();
    try {
      final request =
          await httpClient.postUrl(uri).timeout(const Duration(seconds: 12));
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.add(utf8.encode(jsonEncode(body)));
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      final rawText = await utf8.decodeStream(response);
      final decoded = rawText.trim().isNotEmpty ? jsonDecode(rawText) : null;
      final map = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};

      if (response.statusCode >= 400) {
        throw StateError(
          (map['error'] ?? 'Portal API HTTP ${response.statusCode}').toString(),
        );
      }
      return map;
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<Map<String, dynamic>> lookupGuardianPortal({
    required String phone,
    String? baseUrlOverride,
  }) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) {
      throw ArgumentError('Please enter a valid 10+ digit guardian phone number.');
    }
    return _postPortalJson(
      '/api/guardian/lookup',
      <String, dynamic>{'phone': phone.trim()},
      overrideBaseUrl: baseUrlOverride,
    );
  }

  Future<bool> acknowledgeGuardianAlert({
    required String alertId,
    required String phone,
    String? baseUrlOverride,
  }) async {
    if (!isValidUuid(alertId)) {
      throw ArgumentError('Valid alert UUID is required.');
    }
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) {
      throw ArgumentError('Please enter a valid 10+ digit guardian phone number.');
    }
    final res = await _postPortalJson(
      '/api/guardian/ack-alert',
      <String, dynamic>{
        'alertId': alertId.trim(),
        'phone': phone.trim(),
      },
      overrideBaseUrl: baseUrlOverride,
    );
    return res['ok'] == true;
  }

  // ---------------------------------------------------------------------------
  // M5.2 Faculty Assignments, Advising Review, Payroll & Profile API
  // ---------------------------------------------------------------------------

  static const Set<String> allowedAssignmentTypes = {
    'Assignment',
    'Lab Report',
    'Project Milestone',
  };

  Future<Map<String, dynamic>> createAssignment(
    Map<String, dynamic> payload,
  ) async {
    if (payload['max_marks'] != null) {
      final rawMax = payload['max_marks'];
      final parsedMax = rawMax is num
          ? rawMax.toDouble()
          : double.tryParse(rawMax.toString());
      if (parsedMax == null || !parsedMax.isFinite || parsedMax <= 0) {
        throw ArgumentError(
          'Assignment max_marks must be a finite positive number.',
        );
      }
    }
    final c = _requireClient();
    final type = (payload['type'] ?? 'Assignment').toString().trim();
    if (!allowedAssignmentTypes.contains(type)) {
      throw ArgumentError('Invalid assignment type: $type');
    }

    final title = (payload['title'] ?? '').toString().trim();
    if (title.isEmpty) {
      throw ArgumentError('Assignment title is required.');
    }

    final dueDate = (payload['due_date'] ?? '').toString().trim();
    if (dueDate.isEmpty) {
      throw ArgumentError('Assignment due_date (YYYY-MM-DD) is required.');
    }

    final clean = Map<String, dynamic>.from(payload);
    clean.remove('id');
    clean['type'] = type;
    clean['title'] = title;
    clean['due_date'] = dueDate;
    if ((clean['description'] ?? '').toString().trim().isEmpty) {
      clean['description'] =
          'Complete and upload your solution before the deadline.';
    }

    if (!isValidUuid(clean['department_id']?.toString())) {
      clean.remove('department_id');
    }

    final rawInstructorId = clean['instructor_id']?.toString();
    if (!isValidUuid(rawInstructorId)) {
      final uid = currentUser?.id;
      if (uid != null && isValidUuid(uid)) {
        clean['instructor_id'] = uid;
      } else {
        clean.remove('instructor_id');
      }
    }

    final res =
        await c.from('assignments').insert(clean).select().single();
    return Map<String, dynamic>.from(res);
  }

  Future<void> deleteAssignment(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('assignments').delete().eq('id', id.trim());
  }

  Future<Map<String, dynamic>> gradeAssignmentSubmission({
    required String submissionId,
    required double marks,
    required String feedback,
  }) async {
    if (!isValidUuid(submissionId)) {
      throw ArgumentError('Valid submissionId UUID is required.');
    }
    if (!marks.isFinite || marks < 0) {
      throw ArgumentError('Marks must be a finite non-negative number.');
    }
    final c = _requireClient();
    final finalFeedback =
        feedback.trim().isEmpty ? 'Evaluated.' : feedback.trim();
    final res = await c
        .from('assignment_submissions')
        .update(<String, dynamic>{
          'status': 'Graded',
          'marks': marks,
          'feedback': finalFeedback,
          'graded_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', submissionId.trim())
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Stream<List<Map<String, dynamic>>> streamAssignments({String? departmentId}) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base = c.from('assignments').stream(primaryKey: const ['id']);
    if (isValidUuid(departmentId)) {
      return base
          .eq('department_id', departmentId!.trim())
          .order('due_date', ascending: true);
    }
    return base.order('due_date', ascending: true);
  }

  Future<Map<String, dynamic>> reviewAdvisingSubmission({
    required String submissionId,
    required String status,
    required String advisorName,
    required String advisorNote,
    String? advisorId,
  }) async {
    final c = _requireClient();
    if (!isValidUuid(submissionId)) {
      throw ArgumentError('Valid advising submission UUID is required.');
    }
    if (status != 'approved' && status != 'revision_requested') {
      throw ArgumentError('Invalid advising review status: $status');
    }
    if (status == 'revision_requested' && advisorNote.trim().isEmpty) {
      throw ArgumentError(
        'Advisor note is required when requesting revision.',
      );
    }

    final resolvedAdvisorId = isValidUuid(advisorId)
        ? advisorId!.trim()
        : (isValidUuid(currentUser?.id) ? currentUser!.id : null);

    final updates = <String, dynamic>{
      'status': status,
      'advisor_name': advisorName.trim().isEmpty ? 'Faculty Advisor' : advisorName.trim(),
      'advisor_note': advisorNote.trim(),
      'advisor_id': ?resolvedAdvisorId,
      'reviewed_at': DateTime.now().toUtc().toIso8601String(),
    };

    final res = await c
        .from('advising_submissions')
        .update(updates)
        .eq('id', submissionId.trim())
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  /// Upserts an unpaid `per_credit` invoice for an approved advisee while
  /// strictly honoring `student_invoices` teacher RLS (`invoice_type = 'per_credit'`,
  /// `billing_model = 'per_credit'`, `paid_amount = 0`, `status IN ('Pending','Overdue')`,
  /// `payment_id IS NULL`). Skips safely without throwing if any guard fails.
  Future<Map<String, dynamic>?> syncPerCreditInvoiceIfApplicable({
    required String studentId,
    required String studentName,
    required String departmentName,
    required String semesterName,
    required double enrolledCredits,
    required double perCreditRate,
    double baseTermFee = 0,
    String? studentProfileId,
    String? dueDate,
  }) async {
    final c = client;
    if (c == null) return null;

    final creditFee = (enrolledCredits * perCreditRate).round();
    final baseFee = baseTermFee.round();
    final totalAmount = creditFee + baseFee;
    if (totalAmount <= 0) return null;

    String? resolvedProfileId =
        isValidUuid(studentProfileId) ? studentProfileId!.trim() : null;
    if (resolvedProfileId == null && studentId.trim().isNotEmpty) {
      try {
        final prof = await c
            .from('profiles')
            .select('id')
            .eq('student_id', studentId.trim())
            .maybeSingle();
        final pid = prof?['id']?.toString();
        if (isValidUuid(pid)) {
          resolvedProfileId = pid!.trim();
        }
      } catch (_) {}
    }
    if (resolvedProfileId == null) return null;

    try {
      final existingRows = await c
          .from('student_invoices')
          .select()
          .eq('student_profile_id', resolvedProfileId)
          .eq('semester_name', semesterName.trim());

      final matching = List<Map<String, dynamic>>.from(existingRows);
      for (final row in matching) {
        final paidAmt = row['paid_amount'] is num
            ? (row['paid_amount'] as num).toDouble()
            : double.tryParse(row['paid_amount']?.toString() ?? '') ?? 0.0;
        final status = (row['status'] ?? '').toString();
        final paymentId = row['payment_id'];
        final invType = (row['invoice_type'] ?? '').toString();
        final billingModel = (row['billing_model'] ?? '').toString();

        if (paidAmt > 0 ||
            status == 'Paid' ||
            paymentId != null ||
            invType != 'per_credit' ||
            billingModel != 'per_credit') {
          return null;
        }
      }

      final lineItems = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'li-credits',
          'label':
              'Per-Credit Tuition (${enrolledCredits.toStringAsFixed(1)} Cr × BDT ${perCreditRate.round()})',
          'category': 'tuition',
          'amount': creditFee,
        },
        if (baseFee > 0)
          <String, dynamic>{
            'id': 'li-base-term',
            'label': 'Semester Registration & Campus Fee',
            'category': 'registration',
            'amount': baseFee,
          },
      ];

      final resolvedDueDate = (dueDate != null && dueDate.trim().isNotEmpty)
          ? dueDate.trim()
          : DateTime.now()
              .toUtc()
              .add(const Duration(days: 21))
              .toIso8601String()
              .split('T')
              .first;

      if (matching.isNotEmpty && isValidUuid(matching.first['id']?.toString())) {
        final existingId = matching.first['id'].toString().trim();
        final existingStatus = (matching.first['status'] ?? 'Pending').toString();
        final safeStatus =
            existingStatus == 'Overdue' ? 'Overdue' : 'Pending';
        final updated = await c
            .from('student_invoices')
            .update(<String, dynamic>{
              'enrolled_credits': enrolledCredits,
              'per_credit_rate': perCreditRate,
              'base_term_fee': baseFee,
              'total_amount': totalAmount,
              'paid_amount': 0,
              'due_amount': totalAmount,
              'status': safeStatus,
              'line_items': lineItems,
              'due_date': resolvedDueDate,
            })
            .eq('id', existingId)
            .select()
            .single();
        return Map<String, dynamic>.from(updated);
      }

      final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
      final invoiceNo =
          'INV-${DateTime.now().year}-${stamp.toString().padLeft(5, '0')}';

      final inserted = await c
          .from('student_invoices')
          .insert(<String, dynamic>{
            'invoice_no': invoiceNo,
            'student_profile_id': resolvedProfileId,
            'student_id': studentId.trim(),
            'student_name': studentName.trim(),
            'department_name': departmentName.trim(),
            'semester_name': semesterName.trim(),
            'term_label': '${semesterName.trim()} Per-Credit Tuition',
            'invoice_type': 'per_credit',
            'billing_model': 'per_credit',
            'billing_period': semesterName.trim(),
            'enrolled_credits': enrolledCredits,
            'per_credit_rate': perCreditRate,
            'base_term_fee': baseFee,
            'due_date': resolvedDueDate,
            'line_items': lineItems,
            'total_amount': totalAmount,
            'paid_amount': 0,
            'due_amount': totalAmount,
            'status': 'Pending',
          })
          .select()
          .single();
      return Map<String, dynamic>.from(inserted);
    } catch (_) {
      return null;
    }
  }

  static String? _avatarMimeType(String ext) {
    switch (ext.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return null;
    }
  }

  Future<String?> uploadAvatarFromFile(PlatformFile file) async {
    _requireClient();
    final bytes = await readPlatformFileBytes(file);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Selected avatar image could not be read or is empty.');
    }
    if (bytes.length > 5242880) {
      throw StateError('Avatar image exceeds the 5 MB upload limit.');
    }

    final dotIdx = file.name.lastIndexOf('.');
    final ext = (dotIdx > 0 && dotIdx < file.name.length - 1)
        ? file.name.substring(dotIdx + 1).toLowerCase()
        : '';
    final contentType = _avatarMimeType(ext);
    if (contentType == null) {
      throw ArgumentError(
        'Unsupported avatar format .$ext. Allowed: jpg, jpeg, png, webp.',
      );
    }

    return uploadFile(
      bucket: bucketAvatars,
      path: 'avatar_${DateTime.now().millisecondsSinceEpoch}.$ext',
      bytes: bytes,
      contentType: contentType,
      upsert: true,
    );
  }

  Future<UserProfile?> updateFacultyProfile({
    required String uid,
    required Map<String, dynamic> updates,
  }) {
    return updateProfile(uid, updates);
  }

  // ---------------------------------------------------------------------------
  // M5.3 Admin Programs, Results/Exam Terms, Promotion, Certificates, ID & Settings API
  // ---------------------------------------------------------------------------

  static const Set<String> allowedExamTypes = {
    'half_yearly',
    'annual',
    'pre_test',
    'test',
    'midterm',
    'semester_final',
  };

  static const Set<String> allowedPromotionStatuses = {
    'promoted',
    'retained',
    'graduated',
    'transferred',
  };

  static const Set<String> allowedCertificateTypes = {
    'tc',
    'testimonial',
    'bonafide',
    'character',
  };

  static const Map<String, String> certificatePrefixMap = {
    'tc': 'TC',
    'testimonial': 'TST',
    'bonafide': 'BNF',
    'character': 'CHR',
  };

  static String formatCertificateNo({
    required String type,
    required int year,
    required int sequence,
  }) {
    final normalizedType = type.trim().toLowerCase();
    if (!allowedCertificateTypes.contains(normalizedType)) {
      throw ArgumentError('Invalid certificate type: $type');
    }
    final prefix = certificatePrefixMap[normalizedType]!;
    final safeSeq = sequence.clamp(1, 999999);
    return '$prefix-$year-${safeSeq.toString().padLeft(4, '0')}';
  }

  static int clampSessionTimeout(int minutes) => minutes.clamp(5, 1440);

  Future<Map<String, dynamic>> upsertAcademicProgram(
    Map<String, dynamic> payload,
  ) async {
    final tier = (payload['tier_category'] ?? 'custom').toString().trim();
    if (!AcademicProgramItem.allowedTierCategories.contains(tier)) {
      throw ArgumentError('Invalid tier_category: $tier');
    }
    final termType = (payload['term_type'] ?? 'semester').toString().trim();
    if (!AcademicProgramItem.allowedTermTypes.contains(termType)) {
      throw ArgumentError('Invalid term_type: $termType');
    }
    final creditMode =
        (payload['default_credit_mode'] ?? 'closed').toString().trim();
    if (!AcademicProgramItem.allowedCreditModes.contains(creditMode)) {
      throw ArgumentError('Invalid default_credit_mode: $creditMode');
    }
    final scale = (payload['grading_scale'] ?? 'cgpa_4').toString().trim();
    if (!AcademicProgramItem.allowedGradingScales.contains(scale)) {
      throw ArgumentError('Invalid grading_scale: $scale');
    }
    final billing = (payload['billing_model'] ?? 'fixed_term').toString().trim();
    if (!AcademicProgramItem.allowedBillingModels.contains(billing)) {
      throw ArgumentError('Invalid billing_model: $billing');
    }

    final c = _requireClient();
    final clean = Map<String, dynamic>.from(payload);
    if (!isValidUuid(clean['id']?.toString())) {
      clean.remove('id');
    }
    clean['tier_category'] = tier;
    clean['term_type'] = termType;
    clean['default_credit_mode'] = creditMode;
    clean['grading_scale'] = scale;
    clean['billing_model'] = billing;
    clean['updated_at'] = DateTime.now().toUtc().toIso8601String();

    final res = await c
        .from('academic_programs')
        .upsert(clean, onConflict: 'slug')
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Future<void> updateAcademicProgram(
    String idOrSlug,
    Map<String, dynamic> updates,
  ) async {
    final c = client;
    if (c == null || idOrSlug.trim().isEmpty) return;
    final clean = Map<String, dynamic>.from(updates);
    clean['updated_at'] = DateTime.now().toUtc().toIso8601String();
    final key = idOrSlug.trim();
    if (isValidUuid(key)) {
      await c.from('academic_programs').update(clean).eq('id', key);
    } else {
      await c.from('academic_programs').update(clean).eq('slug', key);
    }
  }

  Future<void> updateSystemInstitutionPreset(String presetKey) async {
    final c = client;
    if (c == null || presetKey.trim().isEmpty) return;
    await c
        .from('system_settings')
        .update(<String, dynamic>{
          'institution_preset': presetKey.trim(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', 'global');
  }

  Stream<List<Map<String, dynamic>>> streamAcademicPrograms() {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('academic_programs')
        .stream(primaryKey: const ['id'])
        .order('sort_order');
  }

  Future<String?> resolveOrEnsureSemesterUuid({
    required String departmentId,
    required String semesterName,
    List<String>? termLabels,
  }) async {
    final c = client;
    if (c == null ||
        !isValidUuid(departmentId) ||
        semesterName.trim().isEmpty) {
      return null;
    }
    final cleanDept = departmentId.trim();
    final cleanSem = semesterName.trim();
    final existing = await fetchSemesters(departmentId: cleanDept);
    for (final s in existing) {
      if ((s['name'] ?? '').toString().trim().toLowerCase() ==
          cleanSem.toLowerCase()) {
        final sid = s['id']?.toString();
        if (isValidUuid(sid)) return sid!.trim();
      }
    }

    final usedOrders = existing
        .map((s) => int.tryParse((s['order_index'] ?? '').toString()) ?? 0)
        .toSet();
    final labelIdx =
        termLabels?.indexWhere((t) => t.toLowerCase() == cleanSem.toLowerCase()) ??
            -1;
    var orderIndex = labelIdx >= 0 ? labelIdx + 1 : existing.length + 1;
    orderIndex = orderIndex.clamp(1, 20);
    while (usedOrders.contains(orderIndex) && orderIndex < 20) {
      orderIndex++;
    }

    final inserted = await c
        .from('semesters')
        .insert(<String, dynamic>{
          'department_id': cleanDept,
          'name': cleanSem,
          'order_index': orderIndex,
        })
        .select('id')
        .single();
    return inserted['id']?.toString();
  }

  Future<Map<String, dynamic>> createSubject(
    Map<String, dynamic> payload,
  ) async {
    final c = _requireClient();
    final clean = Map<String, dynamic>.from(payload);
    clean.remove('id');
    clean['code'] = (clean['code'] ?? '').toString().trim().toUpperCase();
    clean['title'] = (clean['title'] ?? '').toString().trim();
    final res = await c.from('subjects').insert(clean).select().single();
    return Map<String, dynamic>.from(res);
  }

  Future<({int createdUnits, int createdSubjects})>
      seedBangladeshProgramTemplate({
    required BangladeshProgramSeedTemplate template,
    String? programId,
    bool includeSubjects = true,
  }) async {
    final c = _requireClient();
    final existingDepts = await fetchDepartments();
    final deptByCode = <String, Map<String, dynamic>>{
      for (final d in existingDepts)
        if ((d['code'] ?? '').toString().trim().isNotEmpty)
          (d['code'] ?? '').toString().trim().toUpperCase(): d,
    };

    var createdUnits = 0;
    var createdSubjects = 0;

    for (final unit in template.units) {
      final upperCode = unit.code.trim().toUpperCase();
      var deptRow = deptByCode[upperCode];
      var deptId = (deptRow?['id'] ?? '').toString();

      if (deptRow == null || !isValidUuid(deptId)) {
        final insertedDept = await c
            .from('departments')
            .insert(<String, dynamic>{
              if (isValidUuid(programId)) 'program_id': programId!.trim(),
              'code': upperCode,
              'name': unit.name,
              'faculty': unit.faculty,
              'office': unit.office,
              'credit_mode': unit.creditMode,
              'billing_model': unit.billingModel,
              'monthly_tuition_fee': unit.monthlyTuitionFee,
              'total_semesters': unit.termLabels.length.clamp(1, 20),
              'status': 'Active',
            })
            .select()
            .single();
        deptRow = Map<String, dynamic>.from(insertedDept);
        deptId = (deptRow['id'] ?? '').toString();
        deptByCode[upperCode] = deptRow;
        createdUnits++;

        if (isValidUuid(deptId) && unit.termLabels.isNotEmpty) {
          final semRows = <Map<String, dynamic>>[];
          for (var i = 0; i < unit.termLabels.length && i < 20; i++) {
            semRows.add(<String, dynamic>{
              'department_id': deptId,
              'name': unit.termLabels[i],
              'order_index': i + 1,
            });
          }
          await c.from('semesters').insert(semRows);
        }
      }

      if (includeSubjects && isValidUuid(deptId)) {
        final semesters = await fetchSemesters(departmentId: deptId);
        final semIdByName = <String, String>{
          for (final s in semesters)
            if ((s['name'] ?? '').toString().trim().isNotEmpty &&
                isValidUuid(s['id']?.toString()))
              (s['name'] ?? '').toString().trim().toLowerCase():
                  s['id'].toString().trim(),
        };

        final existingSubjects = await fetchSubjects(departmentId: deptId);
        final existingCodes = existingSubjects
            .map((s) => (s['code'] ?? '').toString().trim().toUpperCase())
            .toSet();

        for (final sub in unit.subjects) {
          final subCode = sub.code.trim().toUpperCase();
          if (existingCodes.contains(subCode)) continue;

          var semId = semIdByName[sub.termName.trim().toLowerCase()];
          semId ??= await resolveOrEnsureSemesterUuid(
            departmentId: deptId,
            semesterName: sub.termName,
            termLabels: unit.termLabels,
          );
          if (semId != null) {
            semIdByName[sub.termName.trim().toLowerCase()] = semId;
          }

          await createSubject(<String, dynamic>{
            'department_id': deptId,
            if (isValidUuid(semId)) 'semester_id': semId,
            'code': subCode,
            'title': sub.title,
            'credit': sub.credit,
            'type': sub.type,
            'credit_mode': sub.creditMode,
            'is_optional_subject': sub.isOptionalSubject,
          });
          existingCodes.add(subCode);
          createdSubjects++;
        }
      }
    }

    return (createdUnits: createdUnits, createdSubjects: createdSubjects);
  }

  Future<List<Map<String, dynamic>>> fetchExamTerms({
    String? programSlug,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('exam_terms').select();
    if (programSlug != null && programSlug.trim().isNotEmpty) {
      query = query.eq('program_slug', programSlug.trim());
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> createExamTerm({
    String? programId,
    String? programSlug,
    required String academicYear,
    required String name,
    required String examType,
    double weightPercent = 100,
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Exam term name is required.');
    }
    final cleanType = examType.trim();
    if (!allowedExamTypes.contains(cleanType)) {
      throw ArgumentError('Invalid exam_type: $examType');
    }
    final safeWeight = weightPercent.isFinite ? weightPercent.clamp(0.0, 100.0) : 100.0;

    final c = _requireClient();
    final res = await c
        .from('exam_terms')
        .insert(<String, dynamic>{
          if (isValidUuid(programId)) 'program_id': programId!.trim(),
          'program_slug':
              (programSlug ?? 'undergraduate').trim().isEmpty ? 'undergraduate' : programSlug!.trim(),
          'academic_year':
              academicYear.trim().isEmpty ? DateTime.now().year.toString() : academicYear.trim(),
          'name': name.trim(),
          'exam_type': cleanType,
          'weight_percent': safeWeight,
          'is_published': false,
          'is_locked': false,
        })
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Future<Map<String, dynamic>> toggleExamTermPublish({
    required String termId,
    required bool isPublished,
  }) async {
    if (!isValidUuid(termId)) {
      throw ArgumentError('Valid exam_terms UUID is required.');
    }
    final c = _requireClient();
    final res = await c
        .from('exam_terms')
        .update(<String, dynamic>{
          'is_published': isPublished,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', termId.trim())
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Stream<List<Map<String, dynamic>>> streamExamTerms() {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('exam_terms')
        .stream(primaryKey: const ['id'])
        .order('created_at', ascending: false);
  }

  Future<List<Map<String, dynamic>>> fetchPromotionHistory({
    String? departmentId,
    int limit = 200,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('promotion_history').select();
    if (isValidUuid(departmentId)) {
      query = query.eq('department_id', departmentId!.trim());
    }
    final rows = await query.order('created_at', ascending: false).limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  Stream<List<Map<String, dynamic>>> streamPromotionHistory() {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('promotion_history')
        .stream(primaryKey: const ['id'])
        .order('created_at', ascending: false);
  }

  Future<List<Map<String, dynamic>>> executeBatchPromotion({
    required List<Map<String, dynamic>> entries,
    required String academicYear,
    required String actorName,
    List<String>? termLabels,
  }) async {
    for (final entry in entries) {
      final st = (entry['status'] ?? '').toString().trim().toLowerCase();
      if (!allowedPromotionStatuses.contains(st)) {
        throw ArgumentError('Invalid promotion status: $st');
      }
    }

    final c = _requireClient();
    if (entries.isEmpty) return const [];

    final cleanYear = academicYear.trim().isEmpty
        ? DateTime.now().year.toString()
        : academicYear.trim();
    final historyPayloads = <Map<String, dynamic>>[];
    final semCache = <String, String?>{};

    for (final entry in entries) {
      final status = (entry['status'] ?? 'promoted').toString().trim().toLowerCase();
      final profileId = (entry['student_profile_id'] ?? '').toString().trim();
      final deptId = (entry['department_id'] ?? '').toString().trim();
      final fromTerm = (entry['from_term'] ?? '').toString().trim();
      final toTerm = (entry['to_term'] ?? '').toString().trim();
      final toRoll = entry['to_roll'];

      if (isValidUuid(profileId)) {
        if (status == 'promoted') {
          String? targetSemId;
          if (isValidUuid(deptId) && toTerm.isNotEmpty) {
            final cacheKey = '$deptId::$toTerm';
            if (semCache.containsKey(cacheKey)) {
              targetSemId = semCache[cacheKey];
            } else {
              targetSemId = await resolveOrEnsureSemesterUuid(
                departmentId: deptId,
                semesterName: toTerm,
                termLabels: termLabels,
              );
              semCache[cacheKey] = targetSemId;
            }
          }
          await updateProfile(
            profileId,
            <String, dynamic>{
              'class_roll': ?toRoll,
              'academic_year': cleanYear,
              if (isValidUuid(targetSemId)) 'semester_id': targetSemId,
            },
            isAdmin: true,
          );
        } else if (status == 'graduated') {
          await updateProfile(
            profileId,
            <String, dynamic>{
              'semester_id': null,
              'class_roll': ?toRoll,
              'academic_year': 'Graduated · $cleanYear',
            },
            isAdmin: true,
          );
        }
      }

      final rawGpa = entry['gpa'];
      final safeGpa = rawGpa is num && rawGpa.isFinite ? rawGpa.toDouble() : 0.0;
      final rawTotal = entry['total_marks'];
      final safeTotal =
          rawTotal is num && rawTotal.isFinite ? rawTotal.toDouble() : 0.0;

      historyPayloads.add(<String, dynamic>{
        if (isValidUuid(profileId)) 'student_profile_id': profileId,
        'student_id': (entry['student_id'] ?? '').toString().trim(),
        'student_name': (entry['student_name'] ?? 'Student').toString().trim(),
        if (isValidUuid(deptId)) 'department_id': deptId,
        'academic_year': cleanYear,
        'from_term': fromTerm,
        'to_term': toTerm,
        'from_roll': entry['from_roll'],
        'to_roll': toRoll,
        'merit_position': entry['merit_position'],
        'gpa': safeGpa,
        'total_marks': safeTotal,
        'status': status,
        'promoted_by':
            actorName.trim().isEmpty ? 'Administration' : actorName.trim(),
      });
    }

    final inserted = await c
        .from('promotion_history')
        .insert(historyPayloads)
        .select();

    final adminUid = currentUser?.id;
    await insertAuditLog(<String, dynamic>{
      'category': 'Snapshot',
      'title': 'Batch Class Promotion Executed',
      'description':
          'Processed ${historyPayloads.length} student promotion record(s) for $cleanYear.',
      if (isValidUuid(adminUid)) 'actor_id': adminUid,
      'actor_name':
          actorName.trim().isEmpty ? 'Administration' : actorName.trim(),
    });

    return List<Map<String, dynamic>>.from(inserted);
  }

  Future<List<Map<String, dynamic>>> fetchIssuedCertificates({
    String? studentProfileId,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('issued_certificates').select();
    if (isValidUuid(studentProfileId)) {
      query = query.eq('student_profile_id', studentProfileId!.trim());
    }
    final rows = await query.order('created_at', ascending: false).limit(200);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> issueCertificate(
    Map<String, dynamic> payload,
  ) async {
    final type = (payload['type'] ?? '').toString().trim().toLowerCase();
    if (!allowedCertificateTypes.contains(type)) {
      throw ArgumentError('Invalid certificate type: $type');
    }
    final certNo = (payload['certificate_no'] ?? '').toString().trim();
    if (certNo.isEmpty) {
      throw ArgumentError('certificate_no is required.');
    }
    final studentId = (payload['student_id'] ?? '').toString().trim();
    if (studentId.isEmpty) {
      throw ArgumentError('student_id is required.');
    }
    final studentName = (payload['student_name'] ?? '').toString().trim();
    if (studentName.isEmpty) {
      throw ArgumentError('student_name is required.');
    }

    final c = _requireClient();
    final clean = Map<String, dynamic>.from(payload);
    if (!isValidUuid(clean['id']?.toString())) {
      clean.remove('id');
    }
    final rawProfileId = clean['student_profile_id']?.toString();
    if (isValidUuid(rawProfileId)) {
      clean['student_profile_id'] = rawProfileId!.trim();
    } else {
      clean['student_profile_id'] = null;
    }
    clean['type'] = type;
    clean['certificate_no'] = certNo;
    clean['student_id'] = studentId;
    clean['student_name'] = studentName;

    final res = await c
        .from('issued_certificates')
        .insert(clean)
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Future<void> revokeIssuedCertificate(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('issued_certificates').delete().eq('id', id.trim());
  }

  Stream<List<Map<String, dynamic>>> streamIssuedCertificates() {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    return c
        .from('issued_certificates')
        .stream(primaryKey: const ['id'])
        .order('created_at', ascending: false);
  }

  Future<void> updateStudentBoardExamMeta({
    required String profileId,
    String? boardRoll,
    String? boardRegistrationNo,
    String? boardExamCenter,
    bool? testExamEligible,
  }) async {
    final c = client;
    if (c == null || !isValidUuid(profileId)) return;
    final updates = <String, dynamic>{};
    if (boardRoll != null) {
      updates['board_roll'] =
          boardRoll.trim().isEmpty ? null : boardRoll.trim();
    }
    if (boardRegistrationNo != null) {
      updates['board_registration_no'] =
          boardRegistrationNo.trim().isEmpty ? null : boardRegistrationNo.trim();
    }
    if (boardExamCenter != null) {
      updates['board_exam_center'] =
          boardExamCenter.trim().isEmpty ? null : boardExamCenter.trim();
    }
    if (testExamEligible != null) {
      updates['test_exam_eligible'] = testExamEligible;
    }
    if (updates.isEmpty) return;
    await updateProfile(profileId.trim(), updates, isAdmin: true);
  }

  Future<Map<String, dynamic>> updateIdCardRequestStatus({
    required String requestId,
    required String status,
    String? handledBy,
  }) async {
    final cleanStatus = status.trim();
    if (!allowedIdCardStatuses.contains(cleanStatus)) {
      throw ArgumentError('Invalid id_card_requests status: $status');
    }
    final cleanId = requestId.trim();
    if (cleanId.isEmpty) {
      throw ArgumentError('requestId cannot be empty.');
    }

    final c = _requireClient();
    final updates = <String, dynamic>{
      'status': cleanStatus,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      if (handledBy != null && handledBy.trim().isNotEmpty)
        'handled_by': handledBy.trim(),
    };
    final res = await c
        .from('id_card_requests')
        .update(updates)
        .eq('id', cleanId)
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Future<Map<String, dynamic>> upsertSystemSettings(
    Map<String, dynamic> payload,
  ) async {
    final holidays = payload['weekly_holidays'];
    if (holidays is List) {
      final distinct = holidays
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toSet();
      if (distinct.length >= 7) {
        throw ArgumentError('At least 1 working day must remain active.');
      }
    }

    final rawTimeout = payload['session_timeout_minutes'];
    final parsedTimeout = rawTimeout is int
        ? rawTimeout
        : int.tryParse(rawTimeout?.toString() ?? '') ?? 30;
    final clampedTimeout = clampSessionTimeout(parsedTimeout);

    final c = _requireClient();
    final clean = Map<String, dynamic>.from(payload);
    clean['id'] = 'global';
    clean['session_timeout_minutes'] = clampedTimeout;
    clean['updated_at'] = DateTime.now().toUtc().toIso8601String();

    final res = await c
        .from('system_settings')
        .upsert(clean, onConflict: 'id')
        .select()
        .single();
    return Map<String, dynamic>.from(res);
  }

  Future<Map<String, dynamic>> fetchFinanceGatewayStatus({
    String? baseUrlOverride,
  }) async {
    if (testHttpGetOverride != null) {
      return testHttpGetOverride!('/api/admin/finance/gateway-status');
    }

    final rawBase = (baseUrlOverride != null && baseUrlOverride.trim().isNotEmpty)
        ? baseUrlOverride.trim().replaceAll(RegExp(r'/+$'), '')
        : apiBaseUrl;
    if (rawBase.isEmpty) {
      throw StateError(
        'Portal API base URL (UNICAMPUS_API_BASE_URL) is not configured.',
      );
    }

    final uri = Uri.tryParse('$rawBase/api/admin/finance/gateway-status');
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError(
        'Invalid Portal API URL: $rawBase/api/admin/finance/gateway-status',
      );
    }

    final httpClient = HttpClient();
    try {
      final request =
          await httpClient.getUrl(uri).timeout(const Duration(seconds: 12));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final token = currentSession?.accessToken;
      if (token != null && token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      final rawText = await utf8.decodeStream(response);
      final decoded = rawText.trim().isNotEmpty ? jsonDecode(rawText) : null;
      final map = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};

      if (response.statusCode >= 400) {
        throw StateError(
          (map['error'] ?? 'Portal API HTTP ${response.statusCode}').toString(),
        );
      }
      return map;
    } finally {
      httpClient.close(force: true);
    }
  }

  SupabaseClient _requireClient() {
    final c = client;
    if (c == null) {
      throw StateError(
        'SupabaseService is in offline Demo Mode (no SUPABASE_URL / SUPABASE_ANON_KEY configured).',
      );
    }
    return c;
  }
}
