import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/academic_programs.dart';
import '../models/advising_engine.dart';
import '../models/bd_calendar.dart';
import '../models/schema_normalizer.dart';
import '../models/system_config.dart';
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

  static int _idCounter = 0;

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
  String? _cachedInstitutionName;
  String? _cachedInstitutionShortName;

  // Lightweight in-memory TTL read cache + singleflight request coalescing
  // to cut redundant Supabase API hits, Log Ingestion, and Egress.
  final Map<String, ({Object? data, DateTime expiresAt})> _readCache = {};
  final Map<String, Future<Object?>> _inFlightReads = {};

  /// Clears cached read entries matching [prefix] (or all entries if omitted).
  void invalidateReadCache([String? prefix]) {
    if (prefix == null || prefix.isEmpty) {
      _readCache.clear();
      return;
    }
    _readCache.removeWhere((key, _) => key.startsWith(prefix));
  }

  /// Returns the number of cached entries currently held in memory.
  int get readCacheEntryCount => _readCache.length;

  Future<T> cachedRead<T>(
    String key,
    Duration ttl,
    Future<T> Function() fetcher,
  ) async {
    final now = DateTime.now();
    final cached = _readCache[key];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      return cached.data as T;
    }
    final inFlight = _inFlightReads[key];
    if (inFlight != null) {
      return (await inFlight) as T;
    }
    final future = fetcher().then<Object?>((value) {
      _readCache[key] = (data: value, expiresAt: DateTime.now().add(ttl));
      return value;
    }).whenComplete(() {
      _inFlightReads.remove(key);
    });
    _inFlightReads[key] = future;
    return (await future) as T;
  }

  /// Warms high-frequency read caches in parallel once on shell mount so
  /// subsequent tab switches feel instant without duplicating requests.
  Future<void> warmupPortalCache() async {
    if (!isLiveMode || client == null) return;
    await Future.wait<void>([
      fetchSystemSettings().then((_) {}).catchError((_) {}),
      fetchDepartments().then((_) {}).catchError((_) {}),
      fetchAcademicPrograms().then((_) {}).catchError((_) {}),
      fetchNotices().then((_) {}).catchError((_) {}),
      fetchClassRoutines().then((_) {}).catchError((_) {}),
    ]);
  }

  /// Reactive system settings state shared across Shell, Routine, and Admin screens.
  final ValueNotifier<AdminSystemSettingsData> systemSettingsNotifier =
      ValueNotifier<AdminSystemSettingsData>(AdminSystemSettingsData.defaults());
  final ValueNotifier<bool> advisingEnabledNotifier = ValueNotifier<bool>(true);

  bool get isAdvisingEnabledForCurrentUser =>
      !isLiveMode || advisingEnabledNotifier.value;

  Future<bool> refreshAdvisingAvailability(UserProfile user) async {
    if (!isLiveMode || client == null) {
      advisingEnabledNotifier.value = true;
      return true;
    }
    try {
      final results = await Future.wait([
        fetchDepartments(),
        fetchAcademicPrograms(activeOnly: false),
        fetchSubjects(),
        fetchSemesters(),
      ]);
      final enabled = AdvisingEngine.isAdvisingEnabledForUser(
        user: user,
        departments: results[0],
        programs: results[1],
        subjects: results[2],
        semesters: results[3],
      );
      advisingEnabledNotifier.value = enabled;
      return enabled;
    } catch (_) {
      return advisingEnabledNotifier.value;
    }
  }

  bool get maintenanceMode => systemSettingsNotifier.value.maintenanceMode;
  String get maintenanceReason =>
      systemSettingsNotifier.value.maintenanceReason;
  List<String> get weeklyHolidays =>
      systemSettingsNotifier.value.weeklyHolidays;
  int get classSlotDurationMinutes =>
      systemSettingsNotifier.value.classSlotDurationMinutes;
  List<int> get activeWorkingDayIndices =>
      BdCalendar.getActiveWorkingDayIndices(weeklyHolidays);

  String get institutionName => (_cachedInstitutionName?.trim().isNotEmpty == true)
      ? _cachedInstitutionName!.trim()
      : systemSettingsNotifier.value.institutionName;

  String get institutionShortName =>
      (_cachedInstitutionShortName?.trim().isNotEmpty == true)
          ? _cachedInstitutionShortName!.trim()
          : systemSettingsNotifier.value.institutionShortName;

  void updateLocalSystemSettings(AdminSystemSettingsData settings) {
    final normalized = settings.copyWith(
      weeklyHolidays:
          BdCalendar.normalizeWeeklyHolidays(settings.weeklyHolidays),
    );
    systemSettingsNotifier.value = normalized;
    _cachedInstitutionName = normalized.institutionName;
    _cachedInstitutionShortName = normalized.institutionShortName;
  }

  void applyLocalSystemSettings(Map<String, dynamic> raw) {
    final currentMap = systemSettingsNotifier.value.toSupabasePayload(
      actorName: systemSettingsNotifier.value.updatedBy ?? '',
    );
    final merged = <String, dynamic>{...currentMap, ...raw};
    updateLocalSystemSettings(AdminSystemSettingsData.fromSupabase(merged));
  }

  Future<Map<String, dynamic>?> refreshSystemConfig() async {
    if (client == null) {
      return systemSettingsNotifier.value.toSupabasePayload(
        actorName: systemSettingsNotifier.value.updatedBy ?? 'System',
      );
    }
    return fetchSystemSettings();
  }

  Stream<Map<String, dynamic>?> streamSystemSettings() {
    final c = client;
    if (c == null) return const Stream<Map<String, dynamic>?>.empty();
    return c
        .from('system_settings')
        .stream(primaryKey: const ['id'])
        .eq('id', 'global')
        .map((rows) {
          if (rows.isEmpty) return null;
          final row = Map<String, dynamic>.from(rows.first);
          applyLocalSystemSettings(row);
          return row;
        });
  }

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
    final bool isFlutterTest =
        !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
    if (!isFlutterTest && !dotenv.isInitialized) {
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

  static const String oauthRedirectUrl = 'io.unicampus.app://login-callback';

  Future<bool> signInWithGoogleOAuth() async {
    final c = _requireClient();
    return c.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: oauthRedirectUrl,
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
  }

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
    await c.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: oauthRedirectUrl,
    );
  }

  Future<UserResponse> updatePassword(String newPassword) async {
    final c = _requireClient();
    return c.auth.updateUser(UserAttributes(password: newPassword));
  }

  Future<void> signOut() async {
    _cachedInstitutionName = null;
    _cachedInstitutionShortName = null;
    invalidateReadCache();
    systemSettingsNotifier.value = AdminSystemSettingsData.defaults();
    advisingEnabledNotifier.value = true;
    final c = client;
    if (c == null) return;
    try {
      await c.removeAllChannels();
    } catch (_) {
      // ignore offline channel cleanup error
    }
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
    String? programId,
    String? programName,
    String? phone,
    String? academicGroup,
    String? sectionName,
    String? shiftName,
    String? idDocumentType,
    String? nidOrBirthCert,
    int? classRoll,
    String? academicYear,
    List<Map<String, dynamic>>? boardExams,
    Map<String, dynamic>? teacherQualifications,
    Map<String, dynamic>? admissionPayment,
    bool? emailVerified,
    bool? phoneVerified,
  }) {
    final safeRole = role == UserRole.teacher ? 'teacher' : 'student';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return <String, dynamic>{
      'id': uid,
      'full_name': fullName.trim(),
      'email': email.trim(),
      'role': safeRole,
      'is_approved': false,
      'account_status': 'pending',
      if (isValidUuid(departmentId)) 'department_id': departmentId!.trim(),
      if (isValidUuid(semesterId)) 'semester_id': semesterId!.trim(),
      if (isValidUuid(programId)) 'program_id': programId!.trim(),
      if (programName != null && programName.trim().isNotEmpty)
        'program_name': programName.trim(),
      if (studentId != null && studentId.trim().isNotEmpty)
        'student_id': studentId.trim(),
      if (teacherCode != null && teacherCode.trim().isNotEmpty)
        'teacher_code': teacherCode.trim(),
      if (designation != null && designation.trim().isNotEmpty)
        'designation': designation.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (academicGroup != null && academicGroup.trim().isNotEmpty)
        'academic_group': academicGroup.trim(),
      if (sectionName != null && sectionName.trim().isNotEmpty)
        'section_name': sectionName.trim(),
      if (shiftName != null && shiftName.trim().isNotEmpty)
        'shift_name': shiftName.trim(),
      if (idDocumentType == 'NID' || idDocumentType == 'Birth Certificate')
        'id_document_type': idDocumentType,
      if (nidOrBirthCert != null && nidOrBirthCert.trim().isNotEmpty)
        'nid_or_birth_cert': nidOrBirthCert.trim(),
      if (classRoll != null && classRoll > 0 && classRoll <= 2147483647)
        'class_roll': classRoll,
      if (academicYear != null && academicYear.trim().isNotEmpty)
        'academic_year': academicYear.trim(),
      if (boardExams != null && boardExams.isNotEmpty)
        'board_exams': boardExams,
      if (teacherQualifications != null && teacherQualifications.isNotEmpty)
        'teacher_qualifications': teacherQualifications,
      if (admissionPayment != null && admissionPayment.isNotEmpty)
        'admission_payment': admissionPayment,
      if (emailVerified == true) ...{
        'email_verified': true,
        'email_verified_at': nowIso,
      },
      if (phoneVerified == true) ...{
        'phone_verified': true,
        'phone_verified_at': nowIso,
      },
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
    String? programId,
    String? programName,
    String? phone,
    String? academicGroup,
    String? sectionName,
    String? shiftName,
    String? idDocumentType,
    String? nidOrBirthCert,
    int? classRoll,
    String? academicYear,
    List<Map<String, dynamic>>? boardExams,
    Map<String, dynamic>? undergradDossier,
    Map<String, dynamic>? teacherQualifications,
    Map<String, dynamic>? admissionPayment,
    Map<String, dynamic>? verificationDocuments,
    String? dateOfBirth,
    String? gender,
    String? bloodGroup,
    String? religion,
    String? nationality,
    String? fatherName,
    String? fatherPhone,
    String? motherName,
    String? motherPhone,
    String? emergencyPhone,
    String? presentAddress,
    String? permanentAddress,
    String? versionMedium,
    bool? emailVerified,
    bool? phoneVerified,
  }) async {
    final c = _requireClient();
    final payload = Map<String, dynamic>.from(
      buildPendingProfilePayload(
        uid: uid,
        fullName: fullName,
        email: email,
        role: role,
        departmentId: departmentId,
        semesterId: semesterId,
        studentId: studentId,
        teacherCode: teacherCode,
        designation: designation,
        programId: programId,
        programName: programName,
        phone: phone,
        academicGroup: academicGroup,
        sectionName: sectionName,
        shiftName: shiftName,
        idDocumentType: idDocumentType,
        nidOrBirthCert: nidOrBirthCert,
        classRoll: classRoll,
        academicYear: academicYear,
        boardExams: boardExams,
        teacherQualifications: teacherQualifications,
        admissionPayment: admissionPayment,
        emailVerified: emailVerified,
        phoneVerified: phoneVerified,
      ),
    );
    if (dateOfBirth != null && dateOfBirth.trim().isNotEmpty) {
      payload['date_of_birth'] = dateOfBirth.trim();
    }
    if (gender != null && gender.trim().isNotEmpty) {
      payload['gender'] = gender.trim();
    }
    if (bloodGroup != null && bloodGroup.trim().isNotEmpty) {
      payload['blood_group'] = bloodGroup.trim();
    }
    if (religion != null && religion.trim().isNotEmpty) {
      payload['religion'] = religion.trim();
    }
    if (nationality != null && nationality.trim().isNotEmpty) {
      payload['nationality'] = nationality.trim();
    }
    if (fatherName != null && fatherName.trim().isNotEmpty) {
      payload['father_name'] = fatherName.trim();
    }
    if (fatherPhone != null && fatherPhone.trim().isNotEmpty) {
      payload['father_phone'] = fatherPhone.trim();
    }
    if (motherName != null && motherName.trim().isNotEmpty) {
      payload['mother_name'] = motherName.trim();
    }
    if (motherPhone != null && motherPhone.trim().isNotEmpty) {
      payload['mother_phone'] = motherPhone.trim();
    }
    if (emergencyPhone != null && emergencyPhone.trim().isNotEmpty) {
      payload['emergency_phone'] = emergencyPhone.trim();
    }
    if (presentAddress != null && presentAddress.trim().isNotEmpty) {
      payload['present_address'] = presentAddress.trim();
    }
    if (permanentAddress != null && permanentAddress.trim().isNotEmpty) {
      payload['permanent_address'] = permanentAddress.trim();
    }
    if (versionMedium != null && versionMedium.trim().isNotEmpty) {
      payload['version_medium'] = versionMedium.trim();
    }
    if (undergradDossier != null && undergradDossier.isNotEmpty) {
      payload['undergrad_dossier'] = undergradDossier;
    }
    if (verificationDocuments != null && verificationDocuments.isNotEmpty) {
      payload['verification_documents'] = verificationDocuments;
    }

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
    return cachedRead<List<Map<String, dynamic>>>(
      'departments:all',
      const Duration(minutes: 2),
      () async {
        final rows = await c.from('departments').select().order('name');
        return List<Map<String, dynamic>>.from(rows);
      },
    );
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

  static int clampProgramTermCount(int count) {
    return count.clamp(1, 20);
  }

  Future<Map<String, dynamic>> createDepartmentWithSemesters({
    required String code,
    required String name,
    String? faculty,
    String? office,
    String? headTeacherName,
    String? headTeacherId,
    int totalSemesters = 8,
    String? programId,
    String? creditMode,
    String? billingModel,
    double? minCredits,
    double? maxCredits,
    double? perCreditRate,
    double? monthlyTuitionFee,
    double? baseTermFee,
    String? deptAdminEmail,
    List<String>? termLabels,
  }) async {
    final c = _requireClient();
    final cleanLabels = termLabels
        ?.map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final requestedTotal =
        (cleanLabels != null && cleanLabels.isNotEmpty)
            ? cleanLabels.length
            : totalSemesters;
    final safeTotal = clampDepartmentSemesters(requestedTotal);
    final inserted = await c
        .from('departments')
        .insert({
          'code': code.trim().toUpperCase(),
          'name': name.trim(),
          if (isValidUuid(programId)) 'program_id': programId!.trim(),
          if (faculty != null && faculty.trim().isNotEmpty)
            'faculty': faculty.trim(),
          if (office != null && office.trim().isNotEmpty)
            'office': office.trim(),
          if (headTeacherName != null && headTeacherName.trim().isNotEmpty)
            'head_teacher_name': headTeacherName.trim(),
          if (isValidUuid(headTeacherId))
            'head_teacher_id': headTeacherId!.trim(),
          if (creditMode != null && creditMode.trim().isNotEmpty)
            'credit_mode': creditMode.trim(),
          if (billingModel != null && billingModel.trim().isNotEmpty)
            'billing_model': billingModel.trim(),
          if (minCredits != null && minCredits.isFinite && minCredits >= 0)
            'min_credits': minCredits,
          if (maxCredits != null && maxCredits.isFinite && maxCredits >= 0)
            'max_credits': maxCredits,
          if (perCreditRate != null &&
              perCreditRate.isFinite &&
              perCreditRate >= 0)
            'per_credit_rate': perCreditRate,
          if (monthlyTuitionFee != null &&
              monthlyTuitionFee.isFinite &&
              monthlyTuitionFee >= 0)
            'monthly_tuition_fee': monthlyTuitionFee,
          if (baseTermFee != null && baseTermFee.isFinite && baseTermFee >= 0)
            'base_term_fee': baseTermFee,
          if (deptAdminEmail != null && deptAdminEmail.trim().isNotEmpty)
            'dept_admin_email': deptAdminEmail.trim(),
          'total_semesters': safeTotal,
          'status': 'Active',
        })
        .select()
        .single();
    final dept = Map<String, dynamic>.from(inserted);
    final deptId = (dept['id'] ?? '').toString();
    if (isValidUuid(deptId)) {
      final semRows = (cleanLabels != null && cleanLabels.isNotEmpty)
          ? List.generate(clampProgramTermCount(cleanLabels.length), (i) {
              return {
                'department_id': deptId,
                'name': cleanLabels[i],
                'order_index': i + 1,
              };
            })
          : List.generate(clampProgramTermCount(requestedTotal), (i) {
              final order = i + 1;
              return {
                'department_id': deptId,
                'name': _ordinalSemesterName(order),
                'order_index': order,
              };
            });
      await c.from('semesters').insert(semRows);
      invalidateReadCache('semesters:');
    }
    invalidateReadCache('departments:');
    return dept;
  }

  Future<void> updateDepartment(
    String id,
    Map<String, dynamic> updates,
  ) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('departments').update(updates).eq('id', id.trim());
    invalidateReadCache('departments:');
  }

  Future<void> deleteDepartment(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('departments').delete().eq('id', id.trim());
    invalidateReadCache('departments:');
    invalidateReadCache('semesters:');
  }

  Future<List<Map<String, dynamic>>> fetchSemesters({
    String? departmentId,
  }) async {
    final c = client;
    if (c == null) return const [];
    final key = 'semesters:${departmentId ?? "all"}';
    return cachedRead<List<Map<String, dynamic>>>(
      key,
      const Duration(minutes: 2),
      () async {
        var query = c.from('semesters').select();
        if (departmentId != null && departmentId.isNotEmpty) {
          query = query.eq('department_id', departmentId);
        }
        final rows = await query.order('order_index');
        return List<Map<String, dynamic>>.from(rows);
      },
    );
  }

  Future<List<Map<String, dynamic>>> fetchAcademicPrograms({
    bool activeOnly = true,
  }) async {
    final c = client;
    if (c == null) return const [];
    return cachedRead<List<Map<String, dynamic>>>(
      'programs:$activeOnly',
      const Duration(minutes: 2),
      () async {
        var query = c.from('academic_programs').select();
        if (activeOnly) {
          query = query.eq('is_enabled', true);
        }
        final rows = await query.order('sort_order');
        return List<Map<String, dynamic>>.from(rows);
      },
    );
  }

  static bool isNoticeTargetedToUser(
    Map<String, dynamic> row,
    UserProfile user,
  ) {
    final targetRole =
        (row['target_role'] ?? 'all').toString().trim().toLowerCase();
    if (targetRole.isNotEmpty && targetRole != 'all') {
      if (targetRole == 'student' && user.role != UserRole.student) {
        return false;
      }
      if ((targetRole == 'teacher' || targetRole == 'faculty') &&
          user.role != UserRole.teacher) {
        return false;
      }
      if (targetRole == 'admin' && user.role != UserRole.admin) {
        return false;
      }
    }

    final isSuperAdmin = user.role == UserRole.admin &&
        (user.adminRole == null ||
            user.adminRole!.trim().isEmpty ||
            user.adminRole!.trim().toLowerCase() == 'super_admin');
    if (isSuperAdmin) return true;

    final deptId = (row['department_id'] ?? '').toString().trim();
    final deptName =
        (row['department_name'] ?? '').toString().trim().toLowerCase();
    const campusWide = {
      '',
      'all',
      'all departments',
      'all depts',
      'campus wide',
      'campus-wide',
      'university-wide',
      'central',
      'central administration',
      'general',
    };
    if (deptId.isEmpty && campusWide.contains(deptName)) return true;

    if (deptId.isNotEmpty &&
        user.departmentId != null &&
        user.departmentId!.trim().isNotEmpty) {
      return deptId == user.departmentId!.trim();
    }
    if (deptId.isEmpty && deptName.isNotEmpty) {
      final userDept = user.department.trim().toLowerCase();
      final userDeptCode = (user.departmentCode ?? '').trim().toLowerCase();
      return (userDept.isNotEmpty && deptName == userDept) ||
          (userDeptCode.isNotEmpty && deptName == userDeptCode);
    }
    return false;
  }

  Future<List<Map<String, dynamic>>> fetchNotices({
    String? category,
    String? search,
    String? targetRole,
    String? departmentId,
  }) async {
    final c = client;
    if (c == null) return const [];

    final key =
        'notices:${category ?? "All"}:${targetRole?.trim().toLowerCase() ?? "all"}:${departmentId?.trim() ?? "all"}:${search?.trim().toLowerCase() ?? ""}';
    return cachedRead<List<Map<String, dynamic>>>(
      key,
      const Duration(seconds: 45),
      () async {
        var query = c.from('notices').select();
        if (category != null && category.isNotEmpty && category != 'All') {
          query = query.eq('category', category);
        }
        if (targetRole != null &&
            targetRole.trim().isNotEmpty &&
            targetRole.trim().toLowerCase() != 'all') {
          final safeRole = targetRole.trim().toLowerCase();
          query = query.eq('target_role', safeRole);
        }
        if (isValidUuid(departmentId)) {
          query = query.eq('department_id', departmentId!.trim());
        }
        if (search != null && search.trim().isNotEmpty) {
          query = query.ilike('title', '%${search.trim()}%');
        }
        final rows = await query
            .order('pinned', ascending: false)
            .order('created_at', ascending: false);
        return List<Map<String, dynamic>>.from(rows);
      },
    );
  }

  Future<void> createNotice(Map<String, dynamic> data) async {
    final c = _requireClient();
    final clean = Map<String, dynamic>.from(data);
    if (!isValidUuid(clean['author_id']?.toString())) {
      final uid = currentUser?.id;
      if (uid != null && isValidUuid(uid)) {
        clean['author_id'] = uid;
      } else {
        clean.remove('author_id');
      }
    }
    if (!isValidUuid(clean['department_id']?.toString())) {
      clean.remove('department_id');
    }
    await c.from('notices').insert(clean);
    invalidateReadCache('notices:');
  }

  Future<void> updateNotice(String id, Map<String, dynamic> updates) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('notices').update(updates).eq('id', id.trim());
    invalidateReadCache('notices:');
  }

  Future<void> deleteNotice(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('notices').delete().eq('id', id.trim());
    invalidateReadCache('notices:');
  }

  Future<List<Map<String, dynamic>>> fetchClassRoutines({
    String? departmentName,
    String? semesterName,
    String? teacherId,
    String? section,
    int? dayOfWeek,
  }) async {
    final c = client;
    if (c == null) return const [];

    final key =
        'routines:${departmentName ?? "all"}:${semesterName ?? "all"}:${teacherId ?? "all"}:${section?.trim() ?? "all"}:${dayOfWeek ?? -1}';
    return cachedRead<List<Map<String, dynamic>>>(
      key,
      const Duration(minutes: 1),
      () async {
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
        if (section != null && section.trim().isNotEmpty) {
          query = query.eq('section', section.trim());
        }
        if (dayOfWeek != null && dayOfWeek >= 0 && dayOfWeek <= 6) {
          query = query.eq('day_of_week', dayOfWeek);
        }
        final rows = await query
            .order('day_of_week', ascending: true)
            .order('start_time', ascending: true);
        return List<Map<String, dynamic>>.from(rows);
      },
    );
  }

  Future<void> upsertClassRoutine(Map<String, dynamic> data) async {
    final c = _requireClient();
    final clean = Map<String, dynamic>.from(data);
    final code = SchemaNormalizer.subjectCode(clean, normalize: false);
    if (code.isNotEmpty) {
      clean['subject_code'] = code;
    }
    final title = SchemaNormalizer.subjectTitle(clean);
    if (title.isNotEmpty) {
      clean['subject_title'] = title;
    }
    if (clean.containsKey('day_of_week') || clean.containsKey('day')) {
      clean['day_of_week'] = BdCalendar.normalizeDayIndex(
        clean['day_of_week'] ?? clean['day'],
      );
    }
    clean.remove('course_code');
    clean.remove('course_title');
    clean.remove('day');
    clean.remove('department_id');

    final rawId = clean['id']?.toString();
    if (isValidUuid(rawId)) {
      await c.from('class_routines').upsert(clean, onConflict: 'id');
    } else {
      clean.remove('id');
      await c.from('class_routines').insert(clean);
    }
    invalidateReadCache('routines:');
  }

  Future<void> deleteClassRoutine(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('class_routines').delete().eq('id', id.trim());
    invalidateReadCache('routines:');
  }

  Future<List<Map<String, dynamic>>> fetchStudentGrades({
    String? studentProfileId,
    String? courseCode,
    String? examTermId,
    String? departmentId,
    bool isSubmittedOnly = false,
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
    if (isSubmittedOnly) {
      query = query.eq('is_submitted', true);
    }
    final rows = await query.order('updated_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Exact allowlisted columns in `public.student_grades`.
  /// Prevents PGRST204 schema cache errors from UI-only fields such as
  /// `passed_components` or joined `exam_terms` payloads.
  static const Set<String> _studentGradesAllowedColumns = <String>{
    'id',
    'student_id',
    'student_profile_id',
    'student_name',
    'department_id',
    'semester_name',
    'course_code',
    'course_title',
    'credits',
    'section',
    'instructor_name',
    'grading_scale',
    'attendance',
    'quiz',
    'midterm',
    'lab',
    'final_exam',
    'cq_marks',
    'mcq_marks',
    'practical_marks',
    'class_test_marks',
    'total',
    'gpa',
    'letter_grade',
    'is_submitted',
    'exam_term_id',
    'exam_term_name',
    'is_optional_subject',
    'cq_passed',
    'mcq_passed',
    'practical_passed',
    'updated_at',
  };

  @visibleForTesting
  static Map<String, dynamic> sanitizeStudentGradePayload(
    Map<String, dynamic> raw, {
    String? courseCode,
    String? examTermId,
    bool keepId = true,
  }) {
    final payload = Map<String, dynamic>.from(raw);
    if (courseCode != null && courseCode.isNotEmpty) {
      payload['course_code'] = courseCode;
    }
    final existingTitle = (payload['course_title'] ?? '').toString().trim();
    if (existingTitle.isEmpty) {
      final resolvedTitle = SchemaNormalizer.subjectTitle(payload);
      if (resolvedTitle.isNotEmpty) {
        payload['course_title'] = resolvedTitle;
      }
    }
    if (payload.containsKey('credits') || payload.containsKey('credit')) {
      payload['credits'] = SchemaNormalizer.credit(payload);
    }
    if (examTermId != null && isValidUuid(examTermId)) {
      payload['exam_term_id'] = examTermId;
    } else if (!isValidUuid(payload['exam_term_id']?.toString())) {
      payload.remove('exam_term_id');
    }
    if (!isValidUuid(payload['department_id']?.toString())) {
      payload.remove('department_id');
    }
    if (!isValidUuid(payload['student_profile_id']?.toString())) {
      payload.remove('student_profile_id');
    }
    if (!keepId || !isValidUuid(payload['id']?.toString())) {
      payload.remove('id');
    }
    payload['updated_at'] ??= DateTime.now().toIso8601String();
    payload.removeWhere((key, _) => !_studentGradesAllowedColumns.contains(key));
    return payload;
  }

  /// Safely inserts or updates `student_grades` rows respecting the
  /// expression unique index `idx_student_grades_course_student_term` on
  /// `(course_code, student_id, COALESCE(exam_term_id, '00000000-...'))`.
  Future<void> upsertStudentGradesBatch(List<Map<String, dynamic>> rows) async {
    final c = _requireClient();
    if (rows.isEmpty) return;

    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final courseCode = SchemaNormalizer.subjectCode(row, normalize: false);
      final studentId = (row['student_id'] ?? '').toString().trim();
      if (courseCode.isEmpty || studentId.isEmpty) continue;
      final termId = SchemaNormalizer.normalizeExamTermId(row) ?? '';
      final key = '$courseCode::$termId';
      grouped.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(row);
    }

    for (final entry in grouped.entries) {
      final batch = entry.value;
      final courseCode =
          SchemaNormalizer.subjectCode(batch.first, normalize: false);
      final rawTermId = SchemaNormalizer.normalizeExamTermId(batch.first);
      final hasTerm = isValidUuid(rawTermId);

      var query = c
          .from('student_grades')
          .select('id, student_id, student_profile_id')
          .eq('course_code', courseCode);
      if (hasTerm) {
        query = query.eq('exam_term_id', rawTermId!);
      } else {
        query = query.isFilter('exam_term_id', null);
      }

      final existingRows = List<Map<String, dynamic>>.from(await query);
      final existingByProfile = <String, String>{};
      final existingByStudent = <String, String>{};
      for (final ex in existingRows) {
        final pid = (ex['student_profile_id'] ?? '').toString().trim();
        final sid = (ex['student_id'] ?? '').toString().trim();
        final id = (ex['id'] ?? '').toString().trim();
        if (id.isNotEmpty) {
          if (pid.isNotEmpty) existingByProfile[pid] = id;
          if (sid.isNotEmpty) existingByStudent[sid] = id;
        }
      }

      final toInsert = <Map<String, dynamic>>[];
      for (final item in batch) {
        final pid = (item['student_profile_id'] ?? '').toString().trim();
        final sid = (item['student_id'] ?? '').toString().trim();
        final existingId =
            (pid.isNotEmpty ? existingByProfile[pid] : null) ??
            existingByStudent[sid];
        final payload = sanitizeStudentGradePayload(
          item,
          courseCode: courseCode,
          examTermId: hasTerm ? rawTermId : null,
          keepId: existingId == null,
        );
        if (existingId != null) {
          await c.from('student_grades').update(payload).eq('id', existingId);
        } else {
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
    String? departmentId,
    String? instructorId,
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
    if (isValidUuid(departmentId)) {
      query = query.eq('department_id', departmentId!.trim());
    }
    if (isValidUuid(instructorId)) {
      query = query.eq('instructor_id', instructorId!.trim());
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

  Future<List<Map<String, dynamic>>> fetchCourseLessons({
    String? departmentId,
    String? courseCode,
    String? section,
    String? teacherId,
  }) async {
    final c = client;
    if (c == null) return const [];
    try {
      var query = c.from('course_lessons').select();
      if (isValidUuid(departmentId)) {
        query = query.eq('department_id', departmentId!.trim());
      }
      if (courseCode != null && courseCode.trim().isNotEmpty) {
        query = query.eq('course_code', courseCode.trim().toUpperCase());
      }
      if (section != null && section.trim().isNotEmpty) {
        query = query.eq('section', section.trim());
      }
      if (isValidUuid(teacherId)) {
        query = query.eq('teacher_id', teacherId!.trim());
      }
      final rows = await query
          .order('lesson_number', ascending: true)
          .order('scheduled_date', ascending: true);
      return List<Map<String, dynamic>>.from(rows);
    } catch (e) {
      debugPrint('fetchCourseLessons fallback (table may be pending migration): $e');
      return const [];
    }
  }

  Future<Map<String, dynamic>?> upsertCourseLesson(
    Map<String, dynamic> data,
  ) async {
    final c = _requireClient();
    final payload = Map<String, dynamic>.from(data);
    if (!isValidUuid(payload['id']?.toString())) {
      payload.remove('id');
    }
    if (!isValidUuid(payload['department_id']?.toString())) {
      payload.remove('department_id');
    }
    if (!isValidUuid(payload['teacher_id']?.toString())) {
      payload.remove('teacher_id');
    }
    if (!isValidUuid(payload['routine_id']?.toString())) {
      payload.remove('routine_id');
    }
    payload['updated_at'] = DateTime.now().toIso8601String();
    final row = await c
        .from('course_lessons')
        .upsert(payload)
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  }

  Future<void> deleteCourseLesson(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c.from('course_lessons').delete().eq('id', id.trim());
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

  Future<void> endAttendanceSession(String sessionId) async {
    final c = client;
    if (c == null || sessionId.trim().isEmpty) return;
    try {
      await c
          .from('attendance_sessions')
          .update(<String, dynamic>{
            'is_live': false,
            'is_rotating': false,
            'expires_at': 0,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', sessionId.trim());
    } catch (_) {
      // ignore offline/transient error
    }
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
    String? courseCode,
    String? dateStr,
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
    if (courseCode != null && courseCode.trim().isNotEmpty) {
      query = query.eq('course_code', courseCode.trim());
    }
    if (dateStr != null && dateStr.trim().isNotEmpty) {
      query = query.eq('date_str', dateStr.trim());
    }
    final rows = await query.order('checked_in_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> fetchAbsentAlerts({
    String? studentProfileId,
    String? departmentId,
    String? courseCode,
    String? dateStr,
  }) async {
    final c = client;
    if (c == null) return const [];
    var query = c.from('absent_alerts').select();
    if (isValidUuid(studentProfileId)) {
      query = query.eq('student_profile_id', studentProfileId!.trim());
    }
    if (isValidUuid(departmentId)) {
      query = query.eq('department_id', departmentId!.trim());
    }
    if (courseCode != null && courseCode.trim().isNotEmpty) {
      query = query.eq('course_code', courseCode.trim());
    }
    if (dateStr != null && dateStr.trim().isNotEmpty) {
      query = query.eq('date_str', dateStr.trim());
    }
    final rows = await query.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> createAbsentAlerts(List<Map<String, dynamic>> rows) async {
    final c = _requireClient();
    if (rows.isEmpty) return;
    final cleanRows = <Map<String, dynamic>>[];
    for (final row in rows) {
      final studentName = (row['student_name'] ?? '').toString().trim();
      final studentId = (row['student_id'] ?? '').toString().trim();
      if (studentName.isEmpty && studentId.isEmpty) continue;
      final copy = Map<String, dynamic>.from(row);
      if (!isValidUuid(copy['id']?.toString())) {
        copy.remove('id');
      }
      if (!isValidUuid(copy['student_profile_id']?.toString())) {
        copy.remove('student_profile_id');
      }
      if (!isValidUuid(copy['department_id']?.toString())) {
        copy.remove('department_id');
      }
      copy['is_acknowledged'] ??= false;
      cleanRows.add(copy);
    }
    if (cleanRows.isEmpty) return;
    await c.from('absent_alerts').insert(cleanRows);
  }

  Future<void> acknowledgeAbsentAlert(String id) async {
    final c = client;
    if (c == null || !isValidUuid(id)) return;
    await c
        .from('absent_alerts')
        .update({'is_acknowledged': true}).eq('id', id.trim());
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

  static String? extractStoragePathFromUrl(String? url, String bucket) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty || bucket.isEmpty) return null;
    final escapedBucket = RegExp.escape(bucket);
    final match = RegExp(
      '/storage/v1/object/(?:public|sign|authenticated)/$escapedBucket/([^?#]+)',
    ).firstMatch(trimmed);
    final rawPath = match?.group(1);
    if (rawPath == null || rawPath.isEmpty) return null;
    try {
      return Uri.decodeComponent(rawPath);
    } catch (_) {
      return rawPath;
    }
  }

  Future<bool> editDirectMessage(
    String messageId,
    String newBody,
  ) async {
    final c = _requireClient();
    final uid = currentUser?.id;
    if (uid == null || uid.isEmpty) {
      throw StateError('You must be signed in to edit a message.');
    }
    final cleanBody = newBody.trim();
    if (cleanBody.isEmpty) {
      throw ArgumentError('Message cannot be empty.');
    }
    final nowIso = DateTime.now().toUtc().toIso8601String();
    try {
      final rows = await c
          .from('direct_messages')
          .update({'body': cleanBody, 'edited_at': nowIso})
          .eq('id', messageId)
          .eq('sender_id', uid)
          .select('id');
      return rows.isNotEmpty;
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('edited_at')) {
        final rows = await c
            .from('direct_messages')
            .update({'body': cleanBody})
            .eq('id', messageId)
            .eq('sender_id', uid)
            .select('id');
        return rows.isNotEmpty;
      }
      rethrow;
    }
  }

  Future<void> deleteDirectMessage(
    String messageId, {
    String? attachmentUrl,
  }) async {
    final c = _requireClient();
    final rows = await c
        .from('direct_messages')
        .delete()
        .eq('id', messageId)
        .select('id, attachment_url');
    if (rows.isEmpty) {
      throw StateError(
        'Message could not be deleted on server (not found or permission denied).',
      );
    }
    final dbAttachmentUrl = rows.first['attachment_url']?.toString();
    final targetUrl = (dbAttachmentUrl != null && dbAttachmentUrl.isNotEmpty)
        ? dbAttachmentUrl
        : attachmentUrl;
    final storagePath = extractStoragePathFromUrl(
      targetUrl,
      bucketChatAttachments,
    );
    if (storagePath != null) {
      try {
        await c.storage.from(bucketChatAttachments).remove([storagePath]);
      } catch (_) {
        // DB row is already deleted; ignore transient storage cleanup errors.
      }
    }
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

  static const Set<String> allowedPaymentTypes = {
    'student_fee',
    'teacher_wage',
    'late_fine',
  };

  static const Set<String> allowedPaymentMethods = {
    'Moneybag',
    'bKash',
    'SSLCommerz',
    'Nagad',
    'Bank Transfer',
    'Card',
  };

  static const Set<String> allowedPaymentStatuses = {
    'Paid',
    'Pending',
    'Overdue',
  };

  @visibleForTesting
  static Map<String, dynamic> normalizeAndValidatePaymentPayload(
    Map<String, dynamic> data,
  ) {
    final clean = Map<String, dynamic>.from(data);

    final rawUserName = (clean['user_name'] ?? '').toString().trim();
    if (rawUserName.isEmpty) {
      final fallbackName = (clean['student_name'] ?? '').toString().trim();
      if (fallbackName.isNotEmpty) {
        clean['user_name'] = fallbackName;
      }
    }
    clean.remove('student_name');
    clean.remove('title');

    final userName = (clean['user_name'] ?? '').toString().trim();
    if (userName.isEmpty) {
      throw ArgumentError('Payment user_name is required.');
    }
    clean['user_name'] = userName;

    final deptName = (clean['department_name'] ?? '').toString().trim();
    if (deptName.isEmpty) {
      throw ArgumentError('Payment department_name is required.');
    }
    clean['department_name'] = deptName;

    final rawType = (clean['type'] ?? 'student_fee').toString().trim();
    if (!allowedPaymentTypes.contains(rawType)) {
      throw ArgumentError('Invalid payment type: $rawType');
    }
    clean['type'] = rawType;

    final rawMethod = (clean['payment_method'] ?? '').toString().trim();
    final lowerMethod = rawMethod.toLowerCase();
    String normalizedMethod = rawMethod;
    if (lowerMethod == 'treasury counter' ||
        lowerMethod == 'cash' ||
        lowerMethod == 'bank' ||
        lowerMethod == 'bank transfer' ||
        lowerMethod == 'bank_transfer' ||
        lowerMethod == 'counter') {
      normalizedMethod = 'Bank Transfer';
    } else if (lowerMethod == 'moneybag') {
      normalizedMethod = 'Moneybag';
    } else if (lowerMethod == 'bkash') {
      normalizedMethod = 'bKash';
    } else if (lowerMethod == 'sslcommerz' ||
        lowerMethod == 'ssl commerz' ||
        lowerMethod == 'ssl') {
      normalizedMethod = 'SSLCommerz';
    } else if (lowerMethod == 'nagad') {
      normalizedMethod = 'Nagad';
    } else if (lowerMethod == 'card' ||
        lowerMethod == 'credit card' ||
        lowerMethod == 'debit card') {
      normalizedMethod = 'Card';
    }
    if (!allowedPaymentMethods.contains(normalizedMethod)) {
      throw ArgumentError('Invalid payment_method: $rawMethod');
    }
    clean['payment_method'] = normalizedMethod;

    final rawStatus = (clean['status'] ?? 'Paid').toString().trim();
    final lowerStatus = rawStatus.toLowerCase();
    final normalizedStatus = lowerStatus == 'paid'
        ? 'Paid'
        : (lowerStatus == 'pending'
            ? 'Pending'
            : (lowerStatus == 'overdue' ? 'Overdue' : rawStatus));
    if (!allowedPaymentStatuses.contains(normalizedStatus)) {
      throw ArgumentError('Invalid payment status: $rawStatus');
    }
    clean['status'] = normalizedStatus;

    final amount = SchemaNormalizer.finiteDouble(clean['amount'], fallback: -1);
    if (amount < 0) {
      throw ArgumentError('Payment amount must be a finite non-negative number.');
    }
    clean['amount'] = amount;

    final semName = (clean['semester_name'] ?? '').toString().trim();
    if (semName.isEmpty) {
      clean.remove('semester_name');
    } else {
      clean['semester_name'] = semName;
    }

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final txnId = (clean['transaction_id'] ?? '').toString().trim();
    clean['transaction_id'] =
        txnId.isEmpty ? 'TXN-$stamp-${_idCounter++}' : txnId;

    final receiptNo = (clean['receipt_number'] ?? '').toString().trim();
    clean['receipt_number'] =
        receiptNo.isEmpty ? 'REC-$stamp-${_idCounter++}' : receiptNo;

    if (clean.containsKey('user_id') &&
        !isValidUuid(clean['user_id']?.toString())) {
      clean.remove('user_id');
    }
    if (clean.containsKey('invoice_id') &&
        !isValidUuid(clean['invoice_id']?.toString())) {
      clean.remove('invoice_id');
    }

    return clean;
  }

  Future<Map<String, dynamic>> createPayment(Map<String, dynamic> data) async {
    final c = _requireClient();
    final clean = normalizeAndValidatePaymentPayload(data);
    final inserted =
        await c.from('payments').insert(clean).select().single();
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
    if (_resolvedUrl.isEmpty || _effectiveKey.isEmpty) {
      throw StateError('Supabase environment keys are not configured.');
    }

    final safeRole =
        role == UserRole.teacher ? UserRole.teacher : UserRole.student;
    final resolvedDeptCode =
        (departmentCode != null && departmentCode.trim().isNotEmpty)
            ? departmentCode.trim().toUpperCase()
            : 'CSE';

    final ephemeral = SupabaseClient(
      _resolvedUrl,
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
      final fmt = systemSettingsNotifier.value
          .resolveActiveAcademicIdFormat(safeRole.dbValue);
      final seq = fmt.startSeq + (DateTime.now().millisecondsSinceEpoch % 900);
      academicId = AcademicIdFormatItem.renderAcademicIdFromPattern(
        fmt.pattern,
        resolvedDeptCode,
        seq,
      );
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
    return cachedRead<Map<String, dynamic>?>(
      'system_settings:global',
      const Duration(minutes: 2),
      () async {
        final row = await c.from('system_settings').select().maybeSingle();
        if (row != null) {
          applyLocalSystemSettings(Map<String, dynamic>.from(row));
        }
        return row;
      },
    );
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
    String? departmentId,
  }) async {
    final c = client;
    if (c == null) return const [];
    try {
      var query = c.from('section_swap_requests').select();
      if (studentProfileId != null && studentProfileId.isNotEmpty) {
        query = query.eq('student_profile_id', studentProfileId);
      }
      if (isValidUuid(departmentId)) {
        query = query.eq('department_id', departmentId!.trim());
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
    String? semesterId,
  }) async {
    final c = client;
    if (c == null) return const [];
    final key = 'subjects:${departmentId ?? "all"}:${semesterId ?? "all"}';
    return cachedRead<List<Map<String, dynamic>>>(
      key,
      const Duration(minutes: 2),
      () async {
        var query = c.from('subjects').select();
        if (isValidUuid(departmentId)) {
          query = query.eq('department_id', departmentId!.trim());
        }
        if (isValidUuid(semesterId)) {
          query = query.eq('semester_id', semesterId!.trim());
        }
        final rows = await query.order('code');
        return List<Map<String, dynamic>>.from(rows);
      },
    );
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
    final safeRole =
        role.trim().toLowerCase() == 'teacher' ? 'teacher' : 'student';
    final safeDept =
        deptCode.trim().isEmpty ? 'GEN' : deptCode.trim().toUpperCase();
    final year = admissionYear ?? DateTime.now().year;

    AdminSystemSettingsData settings = systemSettingsNotifier.value;
    try {
      final settingsRow = await c
          .from('system_settings')
          .select(
            'academic_id_formats, active_student_id_format_id, active_teacher_id_format_id',
          )
          .eq('id', 'global')
          .maybeSingle();
      if (settingsRow != null) {
        settings = AdminSystemSettingsData.fromSupabase(
          Map<String, dynamic>.from(settingsRow),
        );
      }
    } catch (_) {
      // Fall back to cached notifier settings if table read fails
    }

    final activeFormat = settings.resolveActiveAcademicIdFormat(safeRole);
    final res = await c.rpc(
      'generate_academic_id',
      params: <String, dynamic>{
        'p_role': safeRole,
        'p_dept_code': safeDept,
        'p_admission_year': year,
      },
    );

    final rawAtomic = res.toString();
    final match = RegExp(r'(\d+)$').firstMatch(rawAtomic);
    final parsedAtomicSeq = match != null ? int.tryParse(match.group(1)!) : null;
    var seq = parsedAtomicSeq != null && parsedAtomicSeq >= activeFormat.startSeq
        ? parsedAtomicSeq
        : activeFormat.startSeq;
    var candidate = AcademicIdFormatItem.renderAcademicIdFromPattern(
      activeFormat.pattern,
      safeDept,
      seq,
      year: year,
    );

    final idCol = safeRole == 'teacher' ? 'teacher_code' : 'student_id';
    try {
      for (var attempt = 0; attempt < 20; attempt++) {
        final taken = await c
            .from('profiles')
            .select('id')
            .eq(idCol, candidate)
            .maybeSingle();
        if (taken == null) break;
        seq += 1;
        candidate = AcademicIdFormatItem.renderAcademicIdFromPattern(
          activeFormat.pattern,
          safeDept,
          seq,
          year: year,
        );
      }
    } catch (_) {
      // Newly registering users may not have broad SELECT access on profiles
    }

    return candidate;
  }

  /// Re-formats all existing student or teacher Academic IDs using [format]
  /// and persists them to `public.profiles`.
  Future<({int updated, int failed, String? sample})>
      reformatExistingAcademicIds(
    String role,
    AcademicIdFormatItem format,
  ) async {
    _requireClient();
    final safeRole =
        role.trim().toLowerCase() == 'teacher' ? 'teacher' : 'student';
    final depts = await fetchDepartments();
    final deptCodeById = <String, String>{
      for (final d in depts)
        if ((d['id'] ?? '').toString().isNotEmpty)
          d['id'].toString(): (d['code'] ?? 'GEN').toString(),
    };

    final allProfiles = await fetchAllProfiles();
    final usedIds = <String>{};
    for (final p in allProfiles) {
      if ((p['role'] ?? '').toString().toLowerCase() != safeRole) {
        final sid = (p['student_id'] ?? '').toString().trim().toUpperCase();
        final tc = (p['teacher_code'] ?? '').toString().trim().toUpperCase();
        if (sid.isNotEmpty) usedIds.add(sid);
        if (tc.isNotEmpty) usedIds.add(tc);
      }
    }

    final year = DateTime.now().year;
    var seq = format.startSeq < 1 ? 1 : format.startSeq;
    var updated = 0;
    var failed = 0;
    String? sample;

    for (final p in allProfiles) {
      if ((p['role'] ?? '').toString().toLowerCase() != safeRole) continue;
      final uid = (p['id'] ?? '').toString().trim();
      if (uid.isEmpty) continue;
      final deptId = (p['department_id'] ?? '').toString();
      final deptRel = p['departments'];
      final deptCode = deptCodeById[deptId] ??
          (deptRel is Map ? (deptRel['code'] ?? 'GEN').toString() : 'GEN');

      var candidate = AcademicIdFormatItem.renderAcademicIdFromPattern(
        format.pattern,
        deptCode,
        seq,
        year: year,
      );
      while (usedIds.contains(candidate.toUpperCase())) {
        seq += 1;
        candidate = AcademicIdFormatItem.renderAcademicIdFromPattern(
          format.pattern,
          deptCode,
          seq,
          year: year,
        );
      }
      usedIds.add(candidate.toUpperCase());
      seq += 1;
      sample ??= candidate;

      try {
        await updateProfile(
          uid,
          safeRole == 'teacher'
              ? <String, dynamic>{'teacher_code': candidate}
              : <String, dynamic>{'student_id': candidate},
          isAdmin: true,
        );
        if (safeRole == 'student') {
          final db = client;
          if (db != null) {
            const cascadeTables = [
              'student_grades',
              'attendance_records',
              'promotion_history',
              'advising_submissions',
              'student_invoices',
              'absent_alerts',
            ];
            for (final table in cascadeTables) {
              try {
                await db
                    .from(table)
                    .update(<String, dynamic>{'student_id': candidate})
                    .eq('student_profile_id', uid);
              } catch (_) {
                // Best-effort cascade per table (e.g. if table/RLS differs)
              }
            }
          }
        }
        updated += 1;
      } catch (_) {
        failed += 1;
      }
    }

    invalidateReadCache('profiles');
    return (updated: updated, failed: failed, sample: sample);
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
            cacheControl: bucket == bucketChatAttachments ? '31536000' : '86400',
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
    String? departmentId,
  }) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base =
        c.from('section_swap_requests').stream(primaryKey: const ['id']);
    if (isValidUuid(studentProfileId)) {
      final stream = base
          .eq('student_profile_id', studentProfileId!.trim())
          .order('created_at', ascending: false);
      if (isValidUuid(departmentId)) {
        final dept = departmentId!.trim();
        return stream.map(
          (rows) => rows.where((r) => r['department_id'] == dept).toList(),
        );
      }
      return stream;
    }
    if (isValidUuid(departmentId)) {
      return base
          .eq('department_id', departmentId!.trim())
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
    if (clean.containsKey('items') && !clean.containsKey('selected_courses')) {
      clean['selected_courses'] = clean['items'];
    }
    clean.remove('items');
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

  Future<String?> resolveAcademicDocumentUrl(
    String? rawUrl, {
    int expiresInSeconds = 3600,
  }) async {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (client == null) return trimmed;

    if (trimmed.startsWith('storage://academic-documents/')) {
      final objectPath =
          trimmed.substring('storage://academic-documents/'.length);
      return createSignedUrl(
        bucketAcademicDocuments,
        objectPath,
        expiresInSeconds: expiresInSeconds,
      );
    }

    final match = RegExp(
      r'/storage/v1/object/(?:authenticated|sign|public)/academic-documents/([^?]+)',
    ).firstMatch(trimmed);
    if (match != null && match.group(1) != null) {
      return createSignedUrl(
        bucketAcademicDocuments,
        Uri.decodeComponent(match.group(1)!),
        expiresInSeconds: expiresInSeconds,
      );
    }

    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return createSignedUrl(
        bucketAcademicDocuments,
        trimmed,
        expiresInSeconds: expiresInSeconds,
      );
    }

    return trimmed;
  }

  Stream<List<Map<String, dynamic>>> streamAssignmentSubmissions({
    String? studentProfileId,
    Set<String>? assignmentIds,
  }) {
    final c = client;
    if (c == null) return const Stream<List<Map<String, dynamic>>>.empty();
    final base =
        c.from('assignment_submissions').stream(primaryKey: const ['id']);
    final stream = isValidUuid(studentProfileId)
        ? base
            .eq('student_profile_id', studentProfileId!.trim())
            .order('submitted_at', ascending: false)
        : base.order('submitted_at', ascending: false);
    if (assignmentIds != null && assignmentIds.isNotEmpty) {
      return stream.map(
        (rows) => rows
            .where(
              (r) => assignmentIds.contains((r['assignment_id'] ?? '').toString()),
            )
            .toList(),
      );
    }
    return stream;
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

  @visibleForTesting
  static Map<String, dynamic> normalizeIdCardRequestPayload(
    Map<String, dynamic> payload, {
    bool isAdmin = false,
    String? currentUserId,
  }) {
    final reqType = (payload['request_type'] ?? '').toString().trim();
    if (reqType != 'initial' && reqType != 'reissue') {
      throw ArgumentError('request_type must be initial or reissue.');
    }

    final clean = Map<String, dynamic>.from(payload);
    clean['request_type'] = reqType;

    final rawId = (clean['id'] ?? '').toString().trim();
    clean['id'] = rawId.isEmpty
        ? 'idc_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}'
        : rawId;

    if (!isAdmin) {
      if (isValidUuid(currentUserId)) {
        clean['user_id'] = currentUserId!.trim();
      } else if (!isValidUuid(clean['user_id']?.toString())) {
        clean.remove('user_id');
      }
      clean.remove('handled_by');
      if (reqType == 'reissue') {
        clean['fee_amount'] = 500;
        clean['payment_trx_id'] = null;
        clean['payment_status'] = 'pending';
        clean['status'] = 'payment_pending';
      } else {
        clean['fee_amount'] = 0;
        clean['payment_status'] = 'free';
        clean['status'] = 'queued_for_print';
      }
    } else {
      final rawUid = clean['user_id']?.toString();
      if (!isValidUuid(rawUid)) {
        if (isValidUuid(currentUserId)) {
          clean['user_id'] = currentUserId!.trim();
        } else {
          clean.remove('user_id');
        }
      }
      final status = (clean['status'] ?? 'queued_for_print').toString().trim();
      if (!allowedIdCardStatuses.contains(status)) {
        throw ArgumentError('Invalid id_card_requests status: $status');
      }
      clean['status'] = status;
    }

    final finalStatus = (clean['status'] ?? '').toString();
    if (!allowedIdCardStatuses.contains(finalStatus)) {
      throw ArgumentError('Invalid id_card_requests status: $finalStatus');
    }

    return clean;
  }

  Future<Map<String, dynamic>> createIdCardRequest(
    Map<String, dynamic> payload, {
    bool isAdmin = false,
  }) async {
    final c = _requireClient();
    final clean = normalizeIdCardRequestPayload(
      payload,
      isAdmin: isAdmin,
      currentUserId: currentUser?.id,
    );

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
          await httpClient.postUrl(uri).timeout(const Duration(seconds: 20));
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.add(utf8.encode(jsonEncode(body)));
      final response =
          await request.close().timeout(const Duration(seconds: 20));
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
    } on TimeoutException {
      throw StateError(
        'Server took too long to respond. Please check your internet connection and try again.',
      );
    } on SocketException {
      throw StateError(
        'Unable to reach the UniCampus server. Please check your internet connection.',
      );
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

  Future<Map<String, dynamic>> sendRegistrationOtp({
    required String channel,
    required String target,
    String? baseUrlOverride,
  }) async {
    return _postPortalJson(
      '/api/auth/otp/send',
      <String, dynamic>{
        'channel': channel,
        'target': target.trim(),
      },
      overrideBaseUrl: baseUrlOverride,
    );
  }

  Future<Map<String, dynamic>> verifyRegistrationOtp({
    required String channel,
    required String target,
    required String code,
    String? baseUrlOverride,
  }) async {
    return _postPortalJson(
      '/api/auth/otp/verify',
      <String, dynamic>{
        'channel': channel,
        'target': target.trim(),
        'code': code.trim(),
      },
      overrideBaseUrl: baseUrlOverride,
    );
  }

  Future<Map<String, dynamic>> _postPortalMultipart(
    String path,
    Map<String, String> fields,
    Map<String, PlatformFile> files, {
    String? overrideBaseUrl,
  }) async {
    if (testHttpPostOverride != null) {
      return testHttpPostOverride!(path, fields);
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

    final boundary =
        '----UniCampusBoundary${DateTime.now().millisecondsSinceEpoch}';
    final httpClient = HttpClient();
    try {
      final request =
          await httpClient.postUrl(uri).timeout(const Duration(seconds: 25));
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );

      for (final entry in fields.entries) {
        request.add(
          utf8.encode(
            '--$boundary\r\n'
            'Content-Disposition: form-data; name="${entry.key}"\r\n\r\n'
            '${entry.value}\r\n',
          ),
        );
      }

      for (final entry in files.entries) {
        final file = entry.value;
        if (file.path == null || !File(file.path!).existsSync()) continue;
        final bytes = await File(file.path!).readAsBytes();
        if (bytes.isEmpty) continue;

        final safeName = file.name.replaceAll('"', '_');
        final lower = safeName.toLowerCase();
        final contentType = lower.endsWith('.pdf')
            ? 'application/pdf'
            : (lower.endsWith('.jpg') || lower.endsWith('.jpeg'))
                ? 'image/jpeg'
                : 'image/png';

        request.add(
          utf8.encode(
            '--$boundary\r\n'
            'Content-Disposition: form-data; name="${entry.key}"; filename="$safeName"\r\n'
            'Content-Type: $contentType\r\n\r\n',
          ),
        );
        request.add(bytes);
        request.add(utf8.encode('\r\n'));
      }

      request.add(utf8.encode('--$boundary--\r\n'));

      final response =
          await request.close().timeout(const Duration(seconds: 25));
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

  Future<Map<String, dynamic>> completeRegistration({
    required String userId,
    required String email,
    required String deptCode,
    required Map<String, dynamic> payload,
    Map<String, PlatformFile>? files,
    String? baseUrlOverride,
  }) async {
    if (files != null && files.isNotEmpty) {
      return _postPortalMultipart(
        '/api/register/complete',
        <String, String>{
          'userId': userId.trim(),
          'email': email.trim(),
          'deptCode': deptCode.trim(),
          'payload': jsonEncode(payload),
        },
        files,
        overrideBaseUrl: baseUrlOverride,
      );
    }
    return _postPortalJson(
      '/api/register/complete',
      <String, dynamic>{
        'userId': userId.trim(),
        'email': email.trim(),
        'deptCode': deptCode.trim(),
        'payload': payload,
      },
      overrideBaseUrl: baseUrlOverride,
    );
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

  static const Map<String, String> canonicalExamTypeLabels = {
    'half_yearly': 'Half-Yearly Exam',
    'annual': 'Annual Exam',
    'pre_test': 'Pre-Test Exam',
    'test': 'Test Exam',
    'midterm': 'Midterm Exam',
    'semester_final': 'Semester Final',
  };

  static String canonicalExamTermName(String examType, String academicYear) {
    final label = canonicalExamTypeLabels[examType.trim()] ?? 'Annual Exam';
    final safeYear = academicYear.trim().isEmpty
        ? DateTime.now().year.toString()
        : academicYear.trim();
    return '$label $safeYear';
  }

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
    invalidateReadCache('programs:');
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
    invalidateReadCache('programs:');
  }

  Future<void> updateSystemInstitutionPreset(String presetKey) async {
    final c = client;
    if (c == null || presetKey.trim().isEmpty) return;
    final cleanKey = presetKey.trim();
    await c
        .from('system_settings')
        .update(<String, dynamic>{
          'institution_preset': cleanKey,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', 'global');
    invalidateReadCache('system_settings:');
    applyLocalSystemSettings(<String, dynamic>{'institution_preset': cleanKey});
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
    if (clean.containsKey('credit') || clean.containsKey('credits')) {
      clean['credit'] = SchemaNormalizer.credit(clean, fallback: 3.0);
    }
    clean.remove('credits');
    clean.remove('category');
    if (clean.containsKey('department_id') &&
        !isValidUuid(clean['department_id']?.toString())) {
      clean.remove('department_id');
    }
    if (clean.containsKey('semester_id') &&
        !isValidUuid(clean['semester_id']?.toString())) {
      clean.remove('semester_id');
    }
    if (clean.containsKey('assigned_teacher_id') &&
        !isValidUuid(clean['assigned_teacher_id']?.toString())) {
      clean.remove('assigned_teacher_id');
    }
    final res = await c.from('subjects').insert(clean).select().single();
    invalidateReadCache('subjects:');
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
              'total_semesters':
                  clampDepartmentSemesters(unit.termLabels.length),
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
    String? name,
    required String examType,
    double weightPercent = 100,
  }) async {
    final cleanType = examType.trim();
    if (!allowedExamTypes.contains(cleanType)) {
      throw ArgumentError('Invalid exam_type: $examType');
    }
    final cleanYear = academicYear.trim().isEmpty
        ? DateTime.now().year.toString()
        : academicYear.trim();
    final cleanSlug = (programSlug ?? 'undergraduate').trim().isEmpty
        ? 'undergraduate'
        : programSlug!.trim();
    final canonicalName = canonicalExamTermName(cleanType, cleanYear);
    final canonicalLower = canonicalName.toLowerCase();
    final safeWeight = weightPercent.isFinite ? weightPercent.clamp(0.0, 100.0) : 100.0;

    final c = _requireClient();
    final existingRows = await c
        .from('exam_terms')
        .select()
        .eq('program_slug', cleanSlug)
        .eq('academic_year', cleanYear);
    for (final raw in existingRows) {
      final row = Map<String, dynamic>.from(raw);
      final rowType = (row['exam_type'] ?? '').toString().trim();
      final rowName = (row['name'] ?? '').toString().trim().toLowerCase();
      if (rowType == cleanType || rowName == canonicalLower) {
        return row;
      }
    }

    final res = await c
        .from('exam_terms')
        .insert(<String, dynamic>{
          if (isValidUuid(programId)) 'program_id': programId!.trim(),
          'program_slug': cleanSlug,
          'academic_year': cleanYear,
          'name': canonicalName,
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

  Future<Map<String, dynamic>> toggleExamTermLock({
    required String termId,
    required bool isLocked,
  }) async {
    if (!isValidUuid(termId)) {
      throw ArgumentError('Valid exam_terms UUID is required.');
    }
    final c = _requireClient();
    final res = await c
        .from('exam_terms')
        .update(<String, dynamic>{
          'is_locked': isLocked,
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
    bool markPaid = false,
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
      if (markPaid) 'payment_status': 'paid',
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
    List<String>? normalizedHolidays;
    if (holidays is List) {
      final normIndices = holidays
          .map(BdCalendar.tryNormalizeDayIndex)
          .whereType<int>()
          .toSet();
      if (normIndices.length >= 7) {
        throw ArgumentError('At least 1 working day must remain active.');
      }
      normalizedHolidays = BdCalendar.normalizeWeeklyHolidays(holidays);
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
    if (clean.containsKey('class_slot_duration_minutes')) {
      final rawSlot = clean['class_slot_duration_minutes'];
      final parsedSlot = rawSlot is int
          ? rawSlot
          : int.tryParse(rawSlot?.toString() ?? '') ??
              AdminSystemSettingsData.defaultClassSlotDurationMinutes;
      clean['class_slot_duration_minutes'] =
          AdminSystemSettingsData.clampClassSlotDuration(parsedSlot);
    }
    if (normalizedHolidays != null) {
      clean['weekly_holidays'] = normalizedHolidays;
    }
    clean['updated_at'] = DateTime.now().toUtc().toIso8601String();

    Map<String, dynamic> res;
    try {
      res = await c
          .from('system_settings')
          .upsert(clean, onConflict: 'id')
          .select()
          .single();
    } on PostgrestException catch (e) {
      final msg = '${e.code} ${e.message}';
      if (msg.contains('PGRST204') &&
          msg.contains('class_slot_duration_minutes')) {
        final fallback = Map<String, dynamic>.from(clean)
          ..remove('class_slot_duration_minutes');
        res = await c
            .from('system_settings')
            .upsert(fallback, onConflict: 'id')
            .select()
            .single();
      } else {
        rethrow;
      }
    }
    final map = Map<String, dynamic>.from(res);
    invalidateReadCache('system_settings:');
    applyLocalSystemSettings(map);
    return map;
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

  /// Initializes a server-side Moneybag hosted checkout session via the
  /// UniCampus Portal API (`POST /api/payments/moneybag/init`).
  Future<Map<String, dynamic>> initMoneybagCheckout({
    required double amount,
    required String invoiceNo,
    String? invoiceUuid,
    String? idCardRequestId,
    String? studentProfileId,
    String? studentId,
    String? studentName,
    String? studentEmail,
    String? departmentName,
    String? semesterName,
    String? baseUrlOverride,
  }) async {
    final rawBase = (baseUrlOverride ?? '').trim().isNotEmpty
        ? baseUrlOverride!.trim().replaceAll(RegExp(r'/+$'), '')
        : apiBaseUrl;
    if (rawBase.isEmpty) {
      throw StateError(
        'Portal API base URL (UNICAMPUS_API_BASE_URL) is not configured.',
      );
    }

    final uri = Uri.tryParse('$rawBase/api/payments/moneybag/init');
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError(
        'Invalid Portal API URL: $rawBase/api/payments/moneybag/init',
      );
    }

    final httpClient = HttpClient();
    try {
      final request =
          await httpClient.postUrl(uri).timeout(const Duration(seconds: 15));
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final token = currentSession?.accessToken;
      if (token != null && token.isNotEmpty) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }

      request.add(
        utf8.encode(
          jsonEncode({
            'amount': amount,
            'invoiceId': invoiceNo,
            'source': 'mobile',
            if (invoiceUuid != null && invoiceUuid.isNotEmpty)
              'invoiceUuid': invoiceUuid,
            if (idCardRequestId != null && idCardRequestId.isNotEmpty)
              'idCardRequestId': idCardRequestId,
            if (studentProfileId != null && studentProfileId.isNotEmpty)
              'studentProfileId': studentProfileId,
            if (studentId != null && studentId.isNotEmpty)
              'studentId': studentId,
            if (studentName != null && studentName.isNotEmpty)
              'studentName': studentName,
            if (studentEmail != null && studentEmail.isNotEmpty)
              'studentEmail': studentEmail,
            if (departmentName != null && departmentName.isNotEmpty)
              'departmentName': departmentName,
            if (semesterName != null && semesterName.isNotEmpty)
              'semesterName': semesterName,
          }),
        ),
      );

      final response =
          await request.close().timeout(const Duration(seconds: 15));
      final rawText = await utf8.decodeStream(response);
      final decoded = rawText.trim().isNotEmpty ? jsonDecode(rawText) : null;
      final map = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};

      if (response.statusCode >= 400) {
        throw StateError(
          (map['error'] ?? 'Moneybag init HTTP ${response.statusCode}').toString(),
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
