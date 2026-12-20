import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/presence_status.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/presence_realtime_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/supabase_service.dart';
import '../../messages/services/call_push_service.dart';
import '../../messages/services/call_signaling_service.dart';
import '../../../widgets/shell/adaptive_portal_shell.dart';

enum AuthGateState {
  authenticated,
  pendingApproval,
  rejected,
  notFound,
  suspended,
  unauthenticated,
}

class AuthController extends ChangeNotifier {
  static final AuthController instance = AuthController._internal();
  AuthController._internal();

  static const FlutterSecureStorage _demoStorage = FlutterSecureStorage();
  static const String _demoRoleKey = 'uc_demo_role';
  static const String _demoEmailKey = 'uc_demo_email';

  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  UserRole _currentRole = UserRole.student;
  UserProfile _user = UserProfile.studentDefault;
  bool _isAuthenticated = true;
  bool _isLoading = false;
  String? _errorMessage;
  AuthGateState _gateState = AuthGateState.unauthenticated;
  UserProfile? _pendingOrRejectedProfile;
  String? _oauthUnregisteredEmail;
  String? _oauthUnregisteredName;

  UserRole get currentRole => _currentRole;
  UserProfile get user => _user;
  PresenceStatus get presenceStatus =>
      PresenceStatus.fromRaw(_user.availabilityStatus, role: _currentRole);

  /// Updates the user's Microsoft Teams–style presence status optimistically,
  /// immediately syncing Do Not Disturb into PushNotificationService & Supabase.
  Future<void> setPresenceStatus(PresenceStatus status) async {
    final nextValue = status.toDbValue();
    _user = _user.copyWith(availabilityStatus: nextValue);
    PushNotificationService.instance.setDoNotDisturb(status.isDnd);
    PresenceRealtimeService.instance.updateMyStatus(status);
    notifyListeners();

    final supabase = SupabaseService.instance;
    if (!isLiveMode || supabase.client == null) return;
    final uid = supabase.currentUser?.id ?? _user.id;
    if (uid.trim().isEmpty) return;
    try {
      await supabase.updateProfile(
        uid,
        <String, dynamic>{'availability_status': nextValue},
      );
    } catch (_) {
      // Keep optimistic status locally; server sync will reconcile on refresh.
    }
  }
  bool get isAuthenticated => _isAuthenticated;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  AuthGateState get gateState => _gateState;
  UserProfile? get pendingOrRejectedProfile => _pendingOrRejectedProfile;
  String? get oauthUnregisteredEmail => _oauthUnregisteredEmail;
  String? get oauthUnregisteredName => _oauthUnregisteredName;
  bool get isLiveMode => SupabaseService.instance.isLiveMode;

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  Future<void> _persistDemoSession(UserRole role, String email) async {
    if (_isFlutterTest) return;
    try {
      await _demoStorage.write(key: _demoRoleKey, value: role.dbValue);
      await _demoStorage.write(key: _demoEmailKey, value: email);
    } catch (_) {
      // Ignore storage errors in headless/widget-test environments.
    }
  }

  Future<void> _clearDemoSession() async {
    if (_isFlutterTest) return;
    try {
      await _demoStorage.delete(key: _demoRoleKey);
      await _demoStorage.delete(key: _demoEmailKey);
    } catch (_) {}
  }

  /// Restores an existing Supabase session in Live Mode, or restores the last
  /// selected Demo Mode role/user across app restarts.
  Future<void> restoreSession() async {
    if (!isLiveMode) {
      if (_isFlutterTest) {
        _isAuthenticated = true;
        notifyListeners();
        return;
      }
      try {
        final savedRole = await _demoStorage.read(key: _demoRoleKey);
        final savedEmail = await _demoStorage.read(key: _demoEmailKey);
        if (savedRole != null && savedRole.isNotEmpty) {
          final role = UserRole.fromString(savedRole);
          _currentRole = role;
          final base = switch (role) {
            UserRole.student => UserProfile.studentDefault,
            UserRole.teacher => UserProfile.teacherDefault,
            UserRole.admin => UserProfile.adminDefault,
          };
          _user = (savedEmail != null && savedEmail.isNotEmpty)
              ? base.copyWith(email: savedEmail)
              : base;
        }
      } catch (_) {}
      _isAuthenticated = true;
      notifyListeners();
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      var session = SupabaseService.instance.currentSession;
      var authUser = SupabaseService.instance.currentUser;
      if (session == null || authUser == null) {
        _isAuthenticated = false;
        _isLoading = false;
        notifyListeners();
        return;
      }

      // If the persisted access token has expired while the app was closed,
      // refresh it before querying the profile table.
      if (session.isExpired) {
        final refreshed =
            await SupabaseService.instance.client?.auth.refreshSession();
        session = refreshed?.session ?? SupabaseService.instance.currentSession;
        authUser = refreshed?.user ?? SupabaseService.instance.currentUser;
        if (session == null || authUser == null) {
          _isAuthenticated = false;
          _isLoading = false;
          notifyListeners();
          return;
        }
      }

      var profile = await SupabaseService.instance.fetchProfile(authUser.id);
      profile ??= await _provisionMissingProfileFromMetadata(authUser);

      if (profile == null || isIncompleteOAuthSkeletonProfile(profile)) {
        await SupabaseService.instance.signOut();
        _isAuthenticated = false;
        _errorMessage = profile == null
            ? 'Please complete your registration to continue.'
            : 'Please complete your registration to continue.';
      } else if (!profile.isApproved || profile.accountStatus != 'active') {
        await SupabaseService.instance.signOut();
        _isAuthenticated = false;
        _errorMessage = 'Your account is pending administrator approval.';
      } else {
        _user = profile;
        _currentRole = profile.role;
        PushNotificationService.instance.setDoNotDisturb(
          PresenceStatus.fromRaw(profile.availabilityStatus).isDnd,
        );
        _isAuthenticated = true;
      }
    } catch (e) {
      _isAuthenticated = false;
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> signInWithEmail(String email, String password) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || !trimmedEmail.contains('@')) {
      _errorMessage = 'Please enter a valid email address.';
      notifyListeners();
      return false;
    }
    if (password.isEmpty) {
      _errorMessage = 'Please enter your password.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (!isLiveMode) {
        final lower = trimmedEmail.toLowerCase();
        UserRole demoRole = UserRole.student;
        UserProfile demoProfile = UserProfile.studentDefault;
        if (lower.contains('admin')) {
          demoRole = UserRole.admin;
          demoProfile = UserProfile.adminDefault;
        } else if (lower.contains('teacher') ||
            lower.contains('faculty')) {
          demoRole = UserRole.teacher;
          demoProfile = UserProfile.teacherDefault;
        }
        _currentRole = demoRole;
        _user = demoProfile.copyWith(email: trimmedEmail);
        _isAuthenticated = true;
        _isLoading = false;
        await _persistDemoSession(_currentRole, _user.email);
        notifyListeners();
        return true;
      }

      final res = await SupabaseService.instance.signInWithPassword(
        email: trimmedEmail,
        password: password,
      );
      final authUser = res.user;
      if (authUser == null) {
        _errorMessage = 'Sign-in failed. Please verify your credentials.';
        _isAuthenticated = false;
        _gateState = AuthGateState.unauthenticated;
        _isLoading = false;
        notifyListeners();
        return false;
      }

      final state = await evaluateCurrentSession();
      return state == AuthGateState.authenticated;
    } on AuthException catch (e) {
      _errorMessage = e.message;
      _isAuthenticated = false;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString();
      _isAuthenticated = false;
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<AuthGateState> evaluateCurrentSession() async {
    if (!isLiveMode) {
      _gateState = AuthGateState.authenticated;
      return _gateState;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      var session = SupabaseService.instance.currentSession;
      var authUser = SupabaseService.instance.currentUser;
      if (authUser == null) {
        _isAuthenticated = false;
        _gateState = AuthGateState.unauthenticated;
        return _gateState;
      }

      if (session != null && session.isExpired) {
        try {
          final refreshed =
              await SupabaseService.instance.client?.auth.refreshSession();
          session = refreshed?.session ?? SupabaseService.instance.currentSession;
          authUser = refreshed?.user ?? SupabaseService.instance.currentUser;
        } catch (_) {}
        if (authUser == null) {
          _isAuthenticated = false;
          _gateState = AuthGateState.unauthenticated;
          return _gateState;
        }
      }

      var profile = await SupabaseService.instance.fetchProfile(authUser.id);
      profile ??= await _provisionMissingProfileFromMetadata(authUser);

      if (profile == null || isIncompleteOAuthSkeletonProfile(profile)) {
        final meta = authUser.userMetadata ?? const <String, dynamic>{};
        _oauthUnregisteredEmail =
            (profile?.email.isNotEmpty == true ? profile!.email : (authUser.email ?? ''))
                .trim()
                .toLowerCase();
        _oauthUnregisteredName =
            (profile?.name.isNotEmpty == true
                    ? profile!.name
                    : (meta['full_name'] ?? meta['name'] ?? '').toString())
                .trim();
        _pendingOrRejectedProfile = null;
        _isAuthenticated = false;
        _gateState = AuthGateState.notFound;
        return _gateState;
      }

      if (profile.accountStatus == 'suspended') {
        await SupabaseService.instance.signOut();
        _isAuthenticated = false;
        _pendingOrRejectedProfile = null;
        _errorMessage =
            'This account is currently suspended. Contact the Registrar office.';
        _gateState = AuthGateState.suspended;
        return _gateState;
      }

      if (profile.accountStatus == 'rejected') {
        _pendingOrRejectedProfile = profile;
        _isAuthenticated = false;
        _errorMessage = profile.rejectionReason ??
            'Your account registration was declined by the Registrar.';
        _gateState = AuthGateState.rejected;
        return _gateState;
      }

      if (!profile.isApproved || profile.accountStatus != 'active') {
        _pendingOrRejectedProfile = profile;
        _isAuthenticated = false;
        _errorMessage = 'Your account is pending administrator approval.';
        _gateState = AuthGateState.pendingApproval;
        return _gateState;
      }

      _user = profile;
      _currentRole = profile.role;
      PushNotificationService.instance.setDoNotDisturb(
        PresenceStatus.fromRaw(profile.availabilityStatus).isDnd,
      );
      _pendingOrRejectedProfile = null;
      _oauthUnregisteredEmail = null;
      _oauthUnregisteredName = null;
      _isAuthenticated = true;
      _gateState = AuthGateState.authenticated;
      return _gateState;
    } catch (e) {
      _errorMessage = e.toString();
      _isAuthenticated = false;
      _gateState = AuthGateState.unauthenticated;
      return _gateState;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> signInWithGoogle() async {
    _errorMessage = null;
    if (!isLiveMode) {
      _errorMessage = 'Google Sign-In is available in Live Mode only.';
      notifyListeners();
      return false;
    }
    try {
      return await SupabaseService.instance.signInWithGoogleOAuth();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<void> resetAndSignOut() async {
    await PresenceRealtimeService.instance.disconnect();
    final activeUid = SupabaseService.instance.currentUser?.id ?? _user.id;
    try {
      await CallPushService.instance.unregisterDeviceToken(activeUid);
      CallSignalingService.instance.stopListeningForIncomingCalls();
      await PushNotificationService.instance.stop();
      await PushNotificationService.instance.cancelClassReminders();
      await SupabaseService.instance.signOut();
    } catch (_) {}
    AdaptivePortalShell.resetStaticSessionCaches();
    PushNotificationService.instance.setDoNotDisturb(false);
    _isAuthenticated = false;
    _gateState = AuthGateState.unauthenticated;
    _pendingOrRejectedProfile = null;
    _oauthUnregisteredEmail = null;
    _oauthUnregisteredName = null;
    _errorMessage = null;
    notifyListeners();
  }

  Future<({bool success, bool requiresEmailVerification, String? message})>
      register({
    required String fullName,
    required String email,
    required String password,
    required UserRole role,
    String? departmentId,
    String? departmentName,
    String? departmentCode,
    String? semesterId,
    String? semesterName,
    String? rollNumber,
    String? designation,
    String? programId,
    String? programName,
    String? phone,
    String? academicGroup,
    String? sectionName,
    String? shiftName,
    String? versionMedium,
    String? idDocumentType,
    String? nidOrBirthCert,
    String? academicYear,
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
    bool emailVerified = false,
    bool phoneVerified = false,
    bool isOAuthRegistration = false,
    List<Map<String, dynamic>>? boardExams,
    Map<String, dynamic>? undergradDossier,
    Map<String, dynamic>? teacherQualifications,
    Map<String, dynamic>? admissionPayment,
    Map<String, dynamic>? verificationDocuments,
    Map<String, PlatformFile>? files,
  }) async {
    final trimmedName = fullName.trim();
    final trimmedEmail = email.trim();
    if (trimmedName.isEmpty ||
        trimmedEmail.isEmpty ||
        !trimmedEmail.contains('@')) {
      const msg = 'Please enter a valid full name and email address.';
      _errorMessage = msg;
      notifyListeners();
      return (success: false, requiresEmailVerification: false, message: msg);
    }
    if ((!isOAuthRegistration && password.length < 6) ||
        (isOAuthRegistration && password.isNotEmpty && password.length < 6)) {
      const msg = 'Password must be at least 6 characters.';
      _errorMessage = msg;
      notifyListeners();
      return (success: false, requiresEmailVerification: false, message: msg);
    }

    final safeRole =
        role == UserRole.teacher ? UserRole.teacher : UserRole.student;
    final trimmedRoll = rollNumber?.trim() ?? '';
    final parsedClassRoll = parseSafeClassRoll(trimmedRoll);
    final trimmedPhone = phone?.trim();
    final trimmedGroup = academicGroup?.trim();
    final trimmedSection = sectionName?.trim();
    final trimmedShift = shiftName?.trim();
    final trimmedYear = academicYear?.trim();
    final trimmedProgramName = programName?.trim();

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (!isLiveMode) {
        final demoBase = safeRole == UserRole.teacher
            ? UserProfile.teacherDefault
            : UserProfile.studentDefault;
        _currentRole = safeRole;
        _user = demoBase.copyWith(
          name: trimmedName,
          email: trimmedEmail,
          department: (departmentName != null && departmentName.isNotEmpty)
              ? departmentName
              : demoBase.department,
          campusId: trimmedRoll.isNotEmpty ? trimmedRoll : demoBase.campusId,
          semesterName: semesterName ?? demoBase.semesterName,
          designation: (designation != null && designation.isNotEmpty)
              ? designation
              : demoBase.designation,
          phone: (trimmedPhone != null && trimmedPhone.isNotEmpty)
              ? trimmedPhone
              : demoBase.phone,
          programId: (programId != null && programId.isNotEmpty)
              ? programId
              : demoBase.programId,
          programName:
              (trimmedProgramName != null && trimmedProgramName.isNotEmpty)
                  ? trimmedProgramName
                  : demoBase.programName,
          academicGroup: (trimmedGroup != null && trimmedGroup.isNotEmpty)
              ? trimmedGroup
              : demoBase.academicGroup,
          sectionName: (trimmedSection != null && trimmedSection.isNotEmpty)
              ? trimmedSection
              : demoBase.sectionName,
          shiftName: (trimmedShift != null && trimmedShift.isNotEmpty)
              ? trimmedShift
              : demoBase.shiftName,
          classRoll: parsedClassRoll ?? demoBase.classRoll,
          academicYear: (trimmedYear != null && trimmedYear.isNotEmpty)
              ? trimmedYear
              : demoBase.academicYear,
        );
        _isAuthenticated = true;
        _isLoading = false;
        notifyListeners();
        return (
          success: true,
          requiresEmailVerification: false,
          message: 'Account created successfully!',
        );
      }

      final metadata = <String, dynamic>{
        'full_name': trimmedName,
        'role': safeRole.dbValue,
        if (SupabaseService.isValidUuid(departmentId))
          'department_id': departmentId!.trim(),
        if (departmentCode != null && departmentCode.trim().isNotEmpty)
          'department_code': departmentCode.trim(),
        if (SupabaseService.isValidUuid(semesterId))
          'semester_id': semesterId!.trim(),
        if (SupabaseService.isValidUuid(programId))
          'program_id': programId!.trim(),
        if (trimmedProgramName != null && trimmedProgramName.isNotEmpty)
          'program_name': trimmedProgramName,
        if (trimmedRoll.isNotEmpty) 'roll_number': trimmedRoll,
        if (parsedClassRoll != null && parsedClassRoll > 0)
          'class_roll': parsedClassRoll,
        if (designation != null && designation.trim().isNotEmpty)
          'designation': designation.trim(),
        if (trimmedPhone != null && trimmedPhone.isNotEmpty)
          'phone': trimmedPhone,
        if (trimmedGroup != null && trimmedGroup.isNotEmpty)
          'academic_group': trimmedGroup,
        if (trimmedSection != null && trimmedSection.isNotEmpty)
          'section_name': trimmedSection,
        if (trimmedShift != null && trimmedShift.isNotEmpty)
          'shift_name': trimmedShift,
        if (versionMedium != null && versionMedium.trim().isNotEmpty)
          'version_medium': versionMedium.trim(),
        if (dateOfBirth != null && dateOfBirth.trim().isNotEmpty)
          'date_of_birth': dateOfBirth.trim(),
        if (gender != null && gender.trim().isNotEmpty) 'gender': gender.trim(),
        if (bloodGroup != null && bloodGroup.trim().isNotEmpty)
          'blood_group': bloodGroup.trim(),
        if (religion != null && religion.trim().isNotEmpty)
          'religion': religion.trim(),
        if (nationality != null && nationality.trim().isNotEmpty)
          'nationality': nationality.trim(),
        if (fatherName != null && fatherName.trim().isNotEmpty)
          'father_name': fatherName.trim(),
        if (fatherPhone != null && fatherPhone.trim().isNotEmpty)
          'father_phone': fatherPhone.trim(),
        if (motherName != null && motherName.trim().isNotEmpty)
          'mother_name': motherName.trim(),
        if (motherPhone != null && motherPhone.trim().isNotEmpty)
          'mother_phone': motherPhone.trim(),
        if (emergencyPhone != null && emergencyPhone.trim().isNotEmpty)
          'emergency_phone': emergencyPhone.trim(),
        if (presentAddress != null && presentAddress.trim().isNotEmpty)
          'present_address': presentAddress.trim(),
        if (permanentAddress != null && permanentAddress.trim().isNotEmpty)
          'permanent_address': permanentAddress.trim(),
        if (idDocumentType == 'NID' || idDocumentType == 'Birth Certificate')
          'id_document_type': idDocumentType,
        if (nidOrBirthCert != null && nidOrBirthCert.trim().isNotEmpty)
          'nid_or_birth_cert': nidOrBirthCert.trim(),
        if (trimmedYear != null && trimmedYear.isNotEmpty)
          'academic_year': trimmedYear,
        if (boardExams != null && boardExams.isNotEmpty)
          'board_exams': boardExams,
        if (undergradDossier != null && undergradDossier.isNotEmpty)
          'undergrad_dossier': undergradDossier,
        if (teacherQualifications != null && teacherQualifications.isNotEmpty)
          'teacher_qualifications': teacherQualifications,
        if (admissionPayment != null && admissionPayment.isNotEmpty)
          'admission_payment': admissionPayment,
        if (verificationDocuments != null && verificationDocuments.isNotEmpty)
          'verification_documents': verificationDocuments,
        'email_verified': emailVerified,
        'phone_verified': phoneVerified,
      };

      User? authUser;
      bool hasActiveSession = false;

      if (isOAuthRegistration) {
        authUser = SupabaseService.instance.currentUser;
        if (authUser == null) {
          const msg =
              'Google sign-in session expired. Please sign in with Google again.';
          _errorMessage = msg;
          _isLoading = false;
          notifyListeners();
          return (
            success: false,
            requiresEmailVerification: false,
            message: msg,
          );
        }
        hasActiveSession = true;
        if (password.isNotEmpty) {
          try {
            await SupabaseService.instance.updatePassword(password);
          } catch (_) {}
        }
      } else {
        final res = await SupabaseService.instance.signUp(
          email: trimmedEmail,
          password: password,
          data: metadata,
        );
        authUser = res.user;
        hasActiveSession = res.session != null;
        if (authUser == null || (authUser.identities?.isEmpty ?? false)) {
          const msg =
              'An account with this email already exists or could not be created.';
          _errorMessage = msg;
          _isLoading = false;
          notifyListeners();
          return (
            success: false,
            requiresEmailVerification: false,
            message: msg,
          );
        }
      }

      final deptCode =
          (departmentCode != null && departmentCode.trim().isNotEmpty)
              ? departmentCode.trim()
              : 'GEN';

      String? resolvedStudentId;
      String? resolvedTeacherCode;
      if (safeRole == UserRole.student) {
        if (trimmedRoll.isNotEmpty && parsedClassRoll == null) {
          resolvedStudentId = trimmedRoll;
        } else {
          try {
            resolvedStudentId =
                await SupabaseService.instance.generateAcademicId(
              role: safeRole.dbValue,
              deptCode: deptCode,
            );
          } catch (_) {
            resolvedStudentId = trimmedRoll.isNotEmpty
                ? trimmedRoll
                : 'PENDING-${DateTime.now().millisecondsSinceEpoch}';
          }
        }
      } else {
        try {
          resolvedTeacherCode =
              await SupabaseService.instance.generateAcademicId(
            role: safeRole.dbValue,
            deptCode: deptCode,
          );
        } catch (_) {
          resolvedTeacherCode =
              'PENDING-${DateTime.now().millisecondsSinceEpoch}';
        }
      }

      var completedViaServer = false;
      if (SupabaseService.instance.hasPortalLookupTransport) {
        try {
          await SupabaseService.instance.completeRegistration(
            userId: authUser.id,
            email: trimmedEmail,
            deptCode: deptCode,
            files: files,
            payload: <String, dynamic>{
              'full_name': trimmedName,
              'role': safeRole.dbValue,
              if (SupabaseService.isValidUuid(programId))
                'program_id': programId!.trim(),
              if (trimmedProgramName != null && trimmedProgramName.isNotEmpty)
                'program_name': trimmedProgramName,
              if (SupabaseService.isValidUuid(departmentId))
                'department_id': departmentId!.trim(),
              if (SupabaseService.isValidUuid(semesterId))
                'semester_id': semesterId!.trim(),
              if (semesterName != null && semesterName.trim().isNotEmpty)
                'semester_name': semesterName.trim(),
              if (trimmedPhone != null && trimmedPhone.isNotEmpty)
                'phone': trimmedPhone,
              if (trimmedGroup != null && trimmedGroup.isNotEmpty)
                'academic_group': trimmedGroup,
              if (trimmedSection != null && trimmedSection.isNotEmpty)
                'section_name': trimmedSection,
              if (trimmedShift != null && trimmedShift.isNotEmpty)
                'shift_name': trimmedShift,
              if (versionMedium != null && versionMedium.trim().isNotEmpty)
                'version_medium': versionMedium.trim(),
              if (dateOfBirth != null && dateOfBirth.trim().isNotEmpty)
                'date_of_birth': dateOfBirth.trim(),
              if (gender != null && gender.trim().isNotEmpty)
                'gender': gender.trim(),
              if (bloodGroup != null && bloodGroup.trim().isNotEmpty)
                'blood_group': bloodGroup.trim(),
              if (religion != null && religion.trim().isNotEmpty)
                'religion': religion.trim(),
              if (nationality != null && nationality.trim().isNotEmpty)
                'nationality': nationality.trim(),
              if (fatherName != null && fatherName.trim().isNotEmpty)
                'father_name': fatherName.trim(),
              if (fatherPhone != null && fatherPhone.trim().isNotEmpty)
                'father_phone': fatherPhone.trim(),
              if (motherName != null && motherName.trim().isNotEmpty)
                'mother_name': motherName.trim(),
              if (motherPhone != null && motherPhone.trim().isNotEmpty)
                'mother_phone': motherPhone.trim(),
              if (emergencyPhone != null && emergencyPhone.trim().isNotEmpty)
                'emergency_phone': emergencyPhone.trim(),
              if (presentAddress != null && presentAddress.trim().isNotEmpty)
                'present_address': presentAddress.trim(),
              if (permanentAddress != null &&
                  permanentAddress.trim().isNotEmpty)
                'permanent_address': permanentAddress.trim(),
              if (idDocumentType == 'NID' ||
                  idDocumentType == 'Birth Certificate')
                'id_document_type': idDocumentType,
              if (nidOrBirthCert != null && nidOrBirthCert.trim().isNotEmpty)
                'nid_or_birth_cert': nidOrBirthCert.trim(),
              if (trimmedYear != null && trimmedYear.isNotEmpty)
                'academic_year': trimmedYear,
              if (parsedClassRoll != null && parsedClassRoll > 0)
                'class_roll': parsedClassRoll,
              if (resolvedStudentId != null && resolvedStudentId.isNotEmpty)
                'student_id': resolvedStudentId,
              if (resolvedTeacherCode != null &&
                  resolvedTeacherCode.isNotEmpty)
                'teacher_code': resolvedTeacherCode,
              if (designation != null && designation.trim().isNotEmpty)
                'designation': designation.trim(),
              if (boardExams != null && boardExams.isNotEmpty)
                'board_exams': boardExams,
              if (undergradDossier != null && undergradDossier.isNotEmpty)
                'undergrad_dossier': undergradDossier,
              if (teacherQualifications != null &&
                  teacherQualifications.isNotEmpty)
                'teacher_qualifications': teacherQualifications,
              if (admissionPayment != null && admissionPayment.isNotEmpty)
                'admission_payment': admissionPayment,
              if (verificationDocuments != null &&
                  verificationDocuments.isNotEmpty)
                'verification_documents': verificationDocuments,
              'email_verified': emailVerified || isOAuthRegistration,
              'phone_verified': phoneVerified,
            },
          );
          completedViaServer = true;
        } catch (_) {}
      }

      if (!hasActiveSession) {
        _isLoading = false;
        notifyListeners();
        return (
          success: true,
          requiresEmailVerification: true,
          message:
              'Verification link sent! Please confirm your email, then sign in once approved by an administrator.',
        );
      }

      if (!completedViaServer) {
        await SupabaseService.instance.insertPendingProfile(
          uid: authUser.id,
          fullName: trimmedName,
          email: trimmedEmail,
          role: safeRole,
          departmentId: departmentId,
          semesterId: semesterId,
          studentId: safeRole == UserRole.student ? resolvedStudentId : null,
          teacherCode: safeRole == UserRole.teacher ? resolvedTeacherCode : null,
          designation: designation,
          programId: programId,
          programName: trimmedProgramName,
          phone: trimmedPhone,
          academicGroup: trimmedGroup,
          sectionName: trimmedSection,
          shiftName: trimmedShift,
          idDocumentType: idDocumentType,
          nidOrBirthCert: nidOrBirthCert,
          classRoll: parsedClassRoll,
          academicYear: trimmedYear,
          boardExams: boardExams,
          undergradDossier: undergradDossier,
          teacherQualifications: teacherQualifications,
          admissionPayment: admissionPayment,
          verificationDocuments: verificationDocuments,
          dateOfBirth: dateOfBirth,
          gender: gender,
          bloodGroup: bloodGroup,
          religion: religion,
          nationality: nationality,
          fatherName: fatherName,
          fatherPhone: fatherPhone,
          motherName: motherName,
          motherPhone: motherPhone,
          emergencyPhone: emergencyPhone,
          presentAddress: presentAddress,
          permanentAddress: permanentAddress,
          versionMedium: versionMedium,
          emailVerified: emailVerified || isOAuthRegistration,
          phoneVerified: phoneVerified,
        );
      }

      // Keep the Supabase session alive so AccountStatusScreen's "Refresh
      // Status" button can immediately re-check approval without forcing
      // the user to sign in again. restoreSession() keeps pending users out
      // of the portal on app restart.
      _pendingOrRejectedProfile =
          await SupabaseService.instance.fetchProfile(authUser.id);
      _oauthUnregisteredEmail = null;
      _oauthUnregisteredName = null;
      _gateState = AuthGateState.pendingApproval;

      _isAuthenticated = false;
      _isLoading = false;
      notifyListeners();
      return (
        success: true,
        requiresEmailVerification: false,
        message: 'Account registered! Awaiting administrator approval.',
      );
    } on AuthException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return (
        success: false,
        requiresEmailVerification: false,
        message: e.message,
      );
    } catch (e) {
      final msg = e.toString();
      _errorMessage = msg;
      _isLoading = false;
      notifyListeners();
      return (success: false, requiresEmailVerification: false, message: msg);
    }
  }

  Future<bool> sendPasswordResetEmail(String email) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty || !trimmed.contains('@')) {
      _errorMessage = 'Please enter a valid institutional email address.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (isLiveMode) {
        await SupabaseService.instance.sendPasswordResetEmail(trimmed);
      }
      _isLoading = false;
      notifyListeners();
      return true;
    } on AuthException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> updatePassword(String newPassword) async {
    if (newPassword.length < 6) {
      _errorMessage = 'Password must be at least 6 characters.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (isLiveMode) {
        await SupabaseService.instance.updatePassword(newPassword);
      }
      _isLoading = false;
      notifyListeners();
      return true;
    } on AuthException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Refreshes the active Live Mode user profile (no-op in Demo Mode).
  Future<void> refreshProfile() async {
    if (!isLiveMode) return;
    final profile = await SupabaseService.instance.fetchCurrentProfile();
    if (profile != null) {
      _user = profile;
      PushNotificationService.instance.setDoNotDisturb(
        PresenceStatus.fromRaw(profile.availabilityStatus).isDnd,
      );
      _currentRole = profile.role;
      notifyListeners();
    }
  }

  /// Updates local active [UserProfile] immediately (used after Demo/Live profile & payout edits).
  void applyLocalProfileUpdate(UserProfile updated) {
    _user = updated;
    _currentRole = updated.role;
    notifyListeners();
  }

  /// Switches Demo Mode perspective (strictly a no-op in Live Mode).
  void switchRole(UserRole role) {
    if (isLiveMode) return;
    if (_currentRole == role) return;
    _currentRole = role;
    switch (role) {
      case UserRole.student:
        _user = UserProfile.studentDefault;
        break;
      case UserRole.teacher:
        _user = UserProfile.teacherDefault;
        break;
      case UserRole.admin:
        _user = UserProfile.adminDefault;
        break;
    }
    _persistDemoSession(_currentRole, _user.email);
    notifyListeners();
  }

  /// Demo Mode quick login helper.
  void login(UserRole role) {
    if (isLiveMode) return;
    _isAuthenticated = true;
    switchRole(role);
    _persistDemoSession(_currentRole, _user.email);
    notifyListeners();
  }

  Future<void> logout() async {
    await PresenceRealtimeService.instance.disconnect();
    final activeUid = SupabaseService.instance.currentUser?.id ?? _user.id;
    try {
      await CallSignalingService.instance.endCall();
    } catch (_) {
      // ignore active call teardown errors during logout
    }
    try {
      await CallPushService.instance.unregisterDeviceToken(activeUid);
      CallSignalingService.instance.stopListeningForIncomingCalls();
      await PushNotificationService.instance.stop();
      await PushNotificationService.instance.cancelClassReminders();
      if (isLiveMode) {
        await SupabaseService.instance.signOut();
      } else {
        await _clearDemoSession();
      }
    } catch (_) {
      // Complete local sign-out even if network signOut fails.
    } finally {
      AdaptivePortalShell.resetStaticSessionCaches();
      _isAuthenticated = false;
      _isLoading = false;
      _gateState = AuthGateState.unauthenticated;
      _oauthUnregisteredEmail = null;
      _oauthUnregisteredName = null;
      _errorMessage = null;
      _currentRole = UserRole.student;
      _user = UserProfile.studentDefault;
      PushNotificationService.instance.setDoNotDisturb(false);
      notifyListeners();
    }
  }

  /// Parses a class roll strictly within PostgreSQL signed 32-bit INT4 bounds
  /// (1..2147483647) so long numeric IDs never trigger a 22003 overflow error.
  @visibleForTesting
  static int? parseSafeClassRoll(String? raw) {
    if (raw == null) return null;
    final parsed = int.tryParse(raw.trim());
    if (parsed == null || parsed <= 0 || parsed > 2147483647) return null;
    return parsed;
  }

  /// Returns true only when auth metadata actually contains UniCampus
  /// registration fields (so brand-new Google OAuth users are NOT silently
  /// auto-provisioned into an empty pending profile).
  @visibleForTesting
  static bool hasRegistrationMetadata(Map<String, dynamic> meta) {
    final rawRole = (meta['role'] ?? '').toString().trim().toLowerCase();
    return rawRole == 'student' || rawRole == 'teacher' || rawRole == 'faculty';
  }

  /// Detects a bare skeleton `profiles` row created automatically by a Supabase
  /// `auth.users` trigger on first Google OAuth login (zero submitted dossier
  /// fields). Such users must be routed to `RegisterScreen` instead of
  /// "Waiting for Approval".
  @visibleForTesting
  static bool isIncompleteOAuthSkeletonProfile(UserProfile profile) {
    if (profile.isApproved ||
        profile.accountStatus != 'pending' ||
        profile.role == UserRole.admin) {
      return false;
    }
    final hasDeptId = (profile.departmentId ?? '').trim().isNotEmpty;
    final hasStudentId = (profile.studentId ?? '').trim().isNotEmpty;
    final hasTeacherCode = (profile.teacherCode ?? '').trim().isNotEmpty;
    final hasDesignation = (profile.designation ?? '').trim().isNotEmpty;
    final hasDob = (profile.dateOfBirth ?? '').trim().isNotEmpty;
    final hasNid = (profile.nidOrBirthCert ?? '').trim().isNotEmpty;
    final hasAddress = (profile.presentAddress ?? '').trim().isNotEmpty;
    final hasFather = (profile.fatherName ?? '').trim().isNotEmpty;
    final hasBoardExams = profile.boardExams.isNotEmpty;
    final hasUndergrad = profile.undergradDossier.isNotEmpty;
    final hasTeacherQuals = profile.teacherQualifications.isNotEmpty;
    final hasAdmPayment = profile.admissionPayment != null &&
        profile.admissionPayment!.isNotEmpty;

    return !hasDeptId &&
        !hasStudentId &&
        !hasTeacherCode &&
        !hasDesignation &&
        !hasDob &&
        !hasNid &&
        !hasAddress &&
        !hasFather &&
        !hasBoardExams &&
        !hasUndergrad &&
        !hasTeacherQuals &&
        !hasAdmPayment;
  }

  Future<UserProfile?> _provisionMissingProfileFromMetadata(
    User authUser,
  ) async {
    final meta = authUser.userMetadata ?? const <String, dynamic>{};
    if (!hasRegistrationMetadata(meta)) {
      return null;
    }
    final role = UserRole.fromString(meta['role']?.toString());
    final safeRole =
        role == UserRole.teacher ? UserRole.teacher : UserRole.student;
    final fullName = (meta['full_name']?.toString().trim().isNotEmpty ?? false)
        ? meta['full_name'].toString().trim()
        : (authUser.email?.split('@').first ?? 'UniCampus Member');
    final deptCode = (meta['department_code']?.toString().trim().isNotEmpty ?? false)
        ? meta['department_code'].toString().trim()
        : 'GEN';

    final rawRoll = meta['roll_number']?.toString().trim() ?? '';
    final rawClassRoll = meta['class_roll'];
    final parsedClassRoll = parseSafeClassRoll(
      rawClassRoll?.toString() ?? rawRoll,
    );

    String? studentId;
    String? teacherCode;
    if (safeRole == UserRole.student) {
      if (rawRoll.isNotEmpty && int.tryParse(rawRoll) == null) {
        studentId = rawRoll;
      } else {
        try {
          studentId = await SupabaseService.instance.generateAcademicId(
            role: safeRole.dbValue,
            deptCode: deptCode,
          );
        } catch (_) {
          studentId = rawRoll.isNotEmpty
              ? rawRoll
              : 'PENDING-${authUser.id.substring(0, 6).toUpperCase()}';
        }
      }
    } else {
      try {
        teacherCode = await SupabaseService.instance.generateAcademicId(
          role: safeRole.dbValue,
          deptCode: deptCode,
        );
      } catch (_) {
        teacherCode = 'PENDING-${authUser.id.substring(0, 6).toUpperCase()}';
      }
    }

    final rawBoardExams = meta['board_exams'];
    final boardExams = rawBoardExams is List
        ? rawBoardExams
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : null;
    final rawUndergrad = meta['undergrad_dossier'];
    final undergradDossier =
        rawUndergrad is Map ? Map<String, dynamic>.from(rawUndergrad) : null;
    final rawQuals = meta['teacher_qualifications'];
    final teacherQualifications =
        rawQuals is Map ? Map<String, dynamic>.from(rawQuals) : null;
    final rawAdmPay = meta['admission_payment'];
    final admissionPayment =
        rawAdmPay is Map ? Map<String, dynamic>.from(rawAdmPay) : null;
    final rawVerifDocs = meta['verification_documents'];
    final verificationDocuments =
        rawVerifDocs is Map ? Map<String, dynamic>.from(rawVerifDocs) : null;

    return SupabaseService.instance.insertPendingProfile(
      uid: authUser.id,
      fullName: fullName,
      email: authUser.email ?? '',
      role: safeRole,
      departmentId: meta['department_id']?.toString(),
      semesterId: meta['semester_id']?.toString(),
      studentId: safeRole == UserRole.student ? studentId : null,
      teacherCode: safeRole == UserRole.teacher ? teacherCode : null,
      designation: meta['designation']?.toString(),
      programId: meta['program_id']?.toString(),
      programName: meta['program_name']?.toString(),
      phone: meta['phone']?.toString(),
      academicGroup: meta['academic_group']?.toString(),
      sectionName: meta['section_name']?.toString(),
      shiftName: meta['shift_name']?.toString(),
      versionMedium: meta['version_medium']?.toString(),
      dateOfBirth: meta['date_of_birth']?.toString(),
      gender: meta['gender']?.toString(),
      bloodGroup: meta['blood_group']?.toString(),
      religion: meta['religion']?.toString(),
      nationality: meta['nationality']?.toString(),
      fatherName: meta['father_name']?.toString(),
      fatherPhone: meta['father_phone']?.toString(),
      motherName: meta['mother_name']?.toString(),
      motherPhone: meta['mother_phone']?.toString(),
      emergencyPhone: meta['emergency_phone']?.toString(),
      presentAddress: meta['present_address']?.toString(),
      permanentAddress: meta['permanent_address']?.toString(),
      idDocumentType: meta['id_document_type']?.toString(),
      nidOrBirthCert: meta['nid_or_birth_cert']?.toString(),
      classRoll: parsedClassRoll,
      academicYear: meta['academic_year']?.toString(),
      boardExams: boardExams,
      undergradDossier: undergradDossier,
      teacherQualifications: teacherQualifications,
      admissionPayment: admissionPayment,
      verificationDocuments: verificationDocuments,
      emailVerified: meta['email_verified'] == true,
      phoneVerified: meta['phone_verified'] == true,
    );
  }
}
