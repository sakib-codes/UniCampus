import 'dart:async';
import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_academic_id_card.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_avatar_crop_screen.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_profile_registration_sections.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../../widgets/common/uc_sub_app_bar.dart';
import '../../auth/controllers/auth_controller.dart';
import '../utils/external_link_helper.dart';
import 'id_card_request_screen.dart';
import 'materials_screen.dart';
import 'student_attendance_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flipController;
  late final Animation<double> _flipAnimation;
  bool _showFront = true;
  int _profileTab = 0; // 0: Overview, 1: ID Card
  bool _isUploadingAvatar = false;
  bool _isUploadingDoc = false;
  List<Map<String, dynamic>> _affiliations = [];
  List<Map<String, dynamic>> _academicDocs = [];
  List<Map<String, dynamic>> _enrolledSubjects = [];
  String _gradingScale = 'cgpa_4';
  String? _liveAdvisorName;
  String? _assetsError;
  int _attPresentCount = 0;
  int _attTotalCount = 0;
  int _liveSessionCount = 0;

  @override
  void initState() {
    super.initState();
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );

    _flipAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _flipController, curve: Curves.easeInOutCubic),
    )..addListener(() {
        if (_flipAnimation.value >= 0.5 && _showFront) {
          setState(() => _showFront = false);
        } else if (_flipAnimation.value < 0.5 && !_showFront) {
          setState(() => _showFront = true);
        }
      });

    if (SupabaseService.instance.isLiveMode) {
      _loadLiveProfileAssets();
    } else {
      _affiliations = [];
    }
  }

  Future<void> _loadLiveProfileAssets() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    if (uid.isEmpty) return;

    if (mounted) {
      setState(() => _assetsError = null);
    }

    try {
      final results = await Future.wait([
        supabase.fetchStudentAffiliations(uid),
        supabase.listAcademicDocumentFiles(uid),
        supabase.fetchDepartments(),
        supabase.getCampusDirectory(),
        supabase.fetchSystemSettings(),
      ]);
      List<Map<String, dynamic>> attRecords = const [];
      List<Map<String, dynamic>> liveSessions = const [];
      List<Map<String, dynamic>> deptSubjects = const [];
      String resolvedScale = 'cgpa_4';
      if (user.role != UserRole.admin) {
        try {
          final attResults = await Future.wait<List<Map<String, dynamic>>>([
            supabase.fetchAttendanceRecords(studentProfileId: uid),
            supabase.fetchAttendanceSessions(activeOnly: true),
            supabase.fetchSubjects(departmentId: user.departmentId),
            supabase.fetchSemesters(),
            supabase.fetchAcademicPrograms(activeOnly: false),
          ]);
          attRecords = attResults[0];
          liveSessions = attResults[1];
          final allDeptSubjects = attResults[2];
          final semesters = attResults[3];
          final programs = attResults[4];
          final semNameById = <String, String>{
            for (final s in semesters)
              if (s['id'] != null && s['name'] != null)
                s['id'].toString(): s['name'].toString(),
          };
          final termFiltered = allDeptSubjects.where((s) {
            final sid = s['semester_id']?.toString() ?? '';
            if (user.semesterId != null &&
                user.semesterId!.isNotEmpty &&
                sid == user.semesterId) {
              return true;
            }
            final sName =
                (semNameById[sid] ?? s['semester_name']?.toString() ?? '')
                    .trim()
                    .toLowerCase();
            final targetSem = (user.semesterName ?? '').trim().toLowerCase();
            if (targetSem.isEmpty || sName.isEmpty) return true;
            if (sName == targetSem) return true;
            final tTok = targetSem.split(RegExp(r'\s+')).first;
            final sTok = sName.split(RegExp(r'\s+')).first;
            if (tTok == sTok && RegExp(r'\d').hasMatch(tTok)) return true;
            return sName.startsWith(targetSem) || targetSem.startsWith(sName);
          }).toList();
          deptSubjects = termFiltered.isNotEmpty ? termFiltered : allDeptSubjects;

          final deptsList = List<Map<String, dynamic>>.from(results[2] as List);
          Map<String, dynamic>? matchedDept;
          for (final d in deptsList) {
            if ((user.departmentId != null &&
                    d['id']?.toString() == user.departmentId) ||
                (user.departmentCode != null &&
                    d['code']?.toString() == user.departmentCode)) {
              matchedDept = d;
              break;
            }
          }
          final matchedProg = AdvisingEngine.resolveStudentProgram(
            programs,
            userProgramId: user.programId,
            department: matchedDept,
          );
          resolvedScale = resolveEffectiveGradingScaleFromMap(
            program: matchedProg,
            department: matchedDept,
          );
        } catch (_) {}
      }
      int attTotal = 0;
      int attPresent = 0;
      for (final r in attRecords) {
        final st = (r['status'] ?? '').toString().toLowerCase();
        if (st == 'unscanned' || st.isEmpty) continue;
        attTotal++;
        if (st == 'present' || st == 'late' || st == 'excused') {
          attPresent++;
        }
      }
      if (!mounted) return;
      final depts = List<Map<String, dynamic>>.from(results[2] as List);
      final directory = results[3] as List<UserProfile>;

      String? advisor;
      for (final d in depts) {
        final did = (d['id'] ?? '').toString();
        final dcode = (d['code'] ?? '').toString();
        if ((user.departmentId != null && did == user.departmentId) ||
            (user.departmentCode != null && dcode == user.departmentCode)) {
          final headName = (d['head_teacher_name'] ?? '').toString().trim();
          if (headName.isNotEmpty) {
            advisor = headName;
            break;
          }
        }
      }
      if (advisor == null || advisor.isEmpty) {
        for (final p in directory) {
          if (p.role == UserRole.teacher &&
              ((user.departmentId != null &&
                      p.departmentId == user.departmentId) ||
                  p.department.toLowerCase() ==
                      user.department.toLowerCase())) {
            advisor = p.name;
            break;
          }
        }
      }

      setState(() {
        _affiliations = List<Map<String, dynamic>>.from(results[0] as List);
        _academicDocs = List<Map<String, dynamic>>.from(results[1] as List);
        _enrolledSubjects = deptSubjects;
        _gradingScale = resolvedScale;
        _attPresentCount = attPresent;
        _attTotalCount = attTotal;
        _liveSessionCount = liveSessions.where((s) => s['is_live'] == true).length;
        _assetsError = null;
        if (advisor != null && advisor.isNotEmpty) {
          _liveAdvisorName = advisor;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _assetsError = 'Could not load profile records: $e');
    }
  }

  Future<void> _pickAndUploadAvatar(UserProfile user) async {
    if (_isUploadingAvatar) return;
    AppHaptics.light();
    final picked = await SupabaseService.instance.pickSingleFile(
      type: FileType.image,
      dialogTitle: 'Select Profile Photo',
    );
    if (picked == null || !mounted) return;

    final supabase = SupabaseService.instance;
    final rawBytes = await supabase.readPlatformFileBytes(picked);
    if (!mounted) return;
    if (rawBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not read selected image.')),
      );
      return;
    }

    final croppedBytes = await UcAvatarCropScreen.crop(context, rawBytes);
    if (croppedBytes == null || !mounted) return;

    if (!supabase.isLiveMode || supabase.client == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Adjusted photo "${picked.name}" (Demo Mode)'),
        ),
      );
      return;
    }

    setState(() => _isUploadingAvatar = true);
    try {
      final url = await supabase.uploadFile(
        bucket: SupabaseService.bucketAvatars,
        path: 'avatar_${DateTime.now().millisecondsSinceEpoch}.png',
        bytes: croppedBytes,
        contentType: 'image/png',
      );
      if (url != null) {
        await supabase.updateProfile(user.id, {'avatar_url': url});
        await AuthController.instance.refreshProfile();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile photo updated!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Avatar upload failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  Future<void> _pickAndUploadAcademicDoc(UserProfile user) async {
    if (_isUploadingDoc) return;
    AppHaptics.light();
    final picked = await SupabaseService.instance.pickSingleFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      dialogTitle: 'Upload Academic Document',
    );
    if (picked == null || !mounted) return;

    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _academicDocs.insert(0, {
          'name': picked.name,
          'url': picked.name,
        });
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Uploaded "${picked.name}" (Demo Mode)')),
      );
      return;
    }

    setState(() => _isUploadingDoc = true);
    try {
      final bytes = await supabase.readPlatformFileBytes(picked);
      if (bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not read selected file.')),
          );
        }
        return;
      }
      final ext = (picked.extension ?? 'pdf').toLowerCase();
      final contentType = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        _ => 'application/pdf',
      };
      await supabase.uploadFile(
        bucket: SupabaseService.bucketAcademicDocuments,
        path: '${DateTime.now().millisecondsSinceEpoch}_${picked.name}',
        bytes: bytes,
        contentType: contentType,
      );
      await _loadLiveProfileAssets();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Uploaded "${picked.name}" securely!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Document upload failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isUploadingDoc = false);
    }
  }

  @override
  void dispose() {
    _flipController.dispose();
    super.dispose();
  }

  void _toggleFlip() {
    AppHaptics.medium();
    if (_flipController.isCompleted) {
      _flipController.reverse();
    } else {
      _flipController.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => ListenableBuilder(
        listenable: AuthController.instance,
        builder: (context, _) {
          final user = AuthController.instance.user;
          final isAdmin = user.role == UserRole.admin;
          final isDeptAdmin =
              isAdmin && user.adminRole?.trim().toLowerCase() == 'dept_admin';

          return Scaffold(
            backgroundColor: colors.canvas,
            appBar: UcSubAppBar(
              title: AppLocale.pick('Profile', 'প্রোফাইল'),
              actions: [
                UcAppBarAction(
                  icon: Icons.share_outlined,
                  tooltip: 'Share ID',
                  onTap: () {
                    Clipboard.setData(
                      ClipboardData(
                        text: 'UNICAMPUS:ID:${user.campusId}:${user.id}',
                      ),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isAdmin
                              ? 'Admin ID link copied'
                              : 'Student ID link copied',
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            body: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                children: [
                  UcSegmentedTabs(
                    tabs: [
                      AppLocale.pick('Overview', 'তথ্য'),
                      AppLocale.pick('Digital ID', 'ডিজিটাল আইডি'),
                    ],
                    selectedIndex: _profileTab,
                    onSelected: (idx) => setState(() => _profileTab = idx),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  if (_profileTab == 0) ...[
                    // Clean Consumer Profile Header (Google / Instagram style)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                        border: Border.all(color: colors.line),
                      ),
                      child: Column(
                        children: [
                          GestureDetector(
                            onTap: () => _pickAndUploadAvatar(user),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                UcAvatar(
                                  name: user.name,
                                  imageUrl: user.avatarUrl,
                                  size: 76,
                                ),
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: colors.surface,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: colors.line),
                                    ),
                                    child: _isUploadingAvatar
                                        ? Padding(
                                            padding: const EdgeInsets.all(6),
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: colors.brand,
                                            ),
                                          )
                                        : Icon(
                                            Icons.camera_alt_outlined,
                                            size: 14,
                                            color: colors.fgMuted,
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            user.name.isNotEmpty ? user.name : 'Campus Member',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.3,
                              color: colors.fg,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${isAdmin ? (isDeptAdmin ? 'Department Admin' : 'Administrator') : (user.departmentCode?.isNotEmpty == true ? user.departmentCode! : user.department)} · ${user.campusId.isNotEmpty ? user.campusId : '—'}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.fgMuted,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Row(
                            children: [
                              Expanded(
                                child: UcButton(
                                  label: 'Digital ID',
                                  height: 44,
                                  icon: const Icon(
                                    Icons.badge_outlined,
                                    size: 18,
                                  ),
                                  onPressed: () =>
                                      setState(() => _profileTab = 1),
                                ),
                              ),
                              if (!isAdmin) ...[
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: UcButton(
                                    label: 'Physical ID',
                                    height: 44,
                                    variant: UcButtonVariant.secondary,
                                    icon: const Icon(
                                      Icons.credit_card_outlined,
                                      size: 18,
                                    ),
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const IdCardRequestScreen(),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    if (_assetsError != null) ...[
                      UcCard(
                        backgroundColor: colors.dangerSoft,
                        borderColor: colors.danger,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline,
                                size: 18, color: colors.danger),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                _assetsError!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.danger,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _loadLiveProfileAssets,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],

                    if (user.role == UserRole.student) ...[
                      _buildAttendanceQuickCard(context, colors),
                      const SizedBox(height: AppSpacing.md),
                    ],

                    // Academic / Administrative Registry Information
                    _buildAcademicRegistryCard(colors, user),
                    if (user.role == UserRole.student) ...[
                      const SizedBox(height: AppSpacing.md),
                      _buildEnrolledSubjectsCard(colors, user),
                    ],
                    UcPersonalIdentitySection(user: user),
                    if (!isAdmin) UcParentsGuardianSection(user: user),
                    const SizedBox(height: AppSpacing.md),
                    _buildContactDetailsCard(context, colors, user),
                    if (!isAdmin) ...[
                      UcPriorAcademicCredentialsSection(user: user),
                      UcAdmissionPaymentSection(user: user),
                      const SizedBox(height: AppSpacing.md),
                      _buildAffiliationsCard(colors, user),
                      const SizedBox(height: AppSpacing.md),
                      _buildAcademicDocumentsCard(context, colors, user),
                    ],
                  ] else ...[
                    // Focused CR80 Digital ID Studio (matching Web AcademicIdCard)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 310),
                      child: UcSegmentedTabs(
                        tabs: const ['Front Side', 'Back Side'],
                        selectedIndex: _showFront ? 0 : 1,
                        height: 40,
                        onSelected: (idx) {
                          if ((idx == 0) != _showFront) {
                            _toggleFlip();
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    GestureDetector(
                      onTap: _toggleFlip,
                      child: AnimatedBuilder(
                        animation: _flipAnimation,
                        builder: (context, child) {
                          final angle = _flipAnimation.value * pi;
                          final isUnder = _flipAnimation.value >= 0.5;

                          return Transform(
                            transform: Matrix4.identity()
                              ..setEntry(3, 2, 0.0012)
                              ..rotateY(angle),
                            alignment: Alignment.center,
                            child: isUnder
                                ? Transform(
                                    transform: Matrix4.identity()..rotateY(pi),
                                    alignment: Alignment.center,
                                    child: UcAcademicIdCard(
                                      user: user,
                                      showFront: false,
                                    ),
                                  )
                                : UcAcademicIdCard(
                                    user: user,
                                    showFront: true,
                                    onAvatarTap: () =>
                                        _pickAndUploadAvatar(user),
                                  ),
                          );
                        },
                      ),
                    ),
                    if (!isAdmin) ...[
                      const SizedBox(height: AppSpacing.lg),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 310),
                        child: UcButton(
                          label: 'Request Physical ID',
                          width: double.infinity,
                          height: 44,
                          variant: UcButtonVariant.secondary,
                          icon: const Icon(Icons.credit_card_outlined, size: 18),
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const IdCardRequestScreen(),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: AppSpacing.xxl),
                ],
              ),
            ),
          );
      },
    ),
    );
  }

  Widget _buildAttendanceQuickCard(BuildContext context, AppColors colors) {
    final hasData = _attTotalCount > 0;
    final pct = hasData ? ((_attPresentCount / _attTotalCount) * 100) : 0.0;
    final pctLabel = hasData ? '${pct.toStringAsFixed(pct % 1 == 0 ? 0 : 1)}%' : '—';
    final pctColor = !hasData
        ? colors.fgMuted
        : pct >= 75
            ? colors.success
            : pct >= 60
                ? colors.warning
                : colors.danger;

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(
                  Icons.qr_code_scanner_rounded,
                  size: 20,
                  color: colors.brand,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocale.pick('Attendance & Check-In', 'উপস্থিতি ও চেক-ইন'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasData
                          ? '$_attPresentCount / $_attTotalCount classes attended'
                          : (_liveSessionCount > 0
                              ? '$_liveSessionCount live session open now'
                              : 'No classes recorded yet'),
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                pctLabel,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: pctColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: UcButton(
                  label: AppLocale.pick('Scan Attendance QR', 'কিউআর স্ক্যান'),
                  height: 44,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                  onPressed: () async {
                    final ok = await AttendanceCheckInHelper.openQrScannerAndSubmit(
                      context: context,
                      onSuccess: _loadLiveProfileAssets,
                    );
                    if (ok && mounted) {
                      unawaited(_loadLiveProfileAssets());
                    }
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: UcButton(
                  label: AppLocale.pick('History & Requests', 'ইতিহাস ও আবেদন'),
                  height: 44,
                  variant: UcButtonVariant.secondary,
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const StudentAttendanceScreen(),
                      ),
                    ).then((_) {
                      if (mounted) _loadLiveProfileAssets();
                    });
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEnrolledSubjectsCard(AppColors colors, UserProfile user) {
    final isGpa5 = _gradingScale == 'gpa_5';
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                AppLocale.pick('My Enrolled Subjects', 'আমার বিষয়সমূহ'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                  color: colors.fg,
                ),
              ),
              UcBadge(
                label: isGpa5 ? 'BD GPA 5.00' : 'UGC CGPA 4.00',
                variant: UcBadgeVariant.brand,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_enrolledSubjects.isEmpty)
            Text(
              'No subjects are listed for your department and term yet. Newly added curriculum subjects appear here automatically.',
              style: TextStyle(fontSize: 12, color: colors.fgMuted),
            )
          else
            ..._enrolledSubjects.asMap().entries.map((entry) {
              final s = entry.value;
              final code = SchemaNormalizer.subjectCode(s, normalize: false);
              final rawTitle = SchemaNormalizer.subjectTitle(s, fallback: code);
              final title =
                  GradingEngine.resolveReligionSubjectTitle(rawTitle, user.religion);
              final isOptional = s['is_optional_subject'] == true;
              final teacher =
                  (s['assigned_teacher_name'] ?? 'Assigned Faculty').toString();
              final credit = SchemaNormalizer.credit(s, fallback: isGpa5 ? 0 : 3);
              return Container(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                decoration: BoxDecoration(
                  border: entry.key > 0
                      ? Border(top: BorderSide(color: colors.line))
                      : null,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          code,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.brand,
                          ),
                        ),
                        UcBadge(
                          label: isOptional ? 'Optional / 4th' : 'Compulsory',
                          variant: isOptional
                              ? UcBadgeVariant.warning
                              : UcBadgeVariant.neutral,
                        ),
                        if (!isGpa5 && credit > 0)
                          Text(
                            '${credit.toStringAsFixed(1)} Cr',
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            teacher,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: colors.fgMuted),
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => MaterialsScreen(
                                  initialCourseCode: code,
                                  initialTypeFilter: 'Syllabus',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.menu_book_outlined, size: 16),
                          label: const Text(
                            'Syllabus',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAcademicRegistryCard(AppColors colors, UserProfile user) {
    final isAdmin = user.role == UserRole.admin;
    final isDeptAdmin =
        isAdmin && user.adminRole?.trim().toLowerCase() == 'dept_admin';
    if (isAdmin) {
      return UcCard(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Administrative Governance Profile',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: _buildRegistryItem(
                    'Governance Role',
                    isDeptAdmin ? 'Department Admin' : 'Super Admin',
                    colors,
                  ),
                ),
                Expanded(
                  child: _buildRegistryItem(
                    'Scope',
                    isDeptAdmin
                        ? (user.department.isNotEmpty
                            ? user.department
                            : (user.departmentCode ?? 'Assigned Department'))
                        : 'Campus Wide',
                    colors,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: _buildRegistryItem(
                    'Email',
                    user.email.isNotEmpty ? user.email : 'Not provided',
                    colors,
                  ),
                ),
                Expanded(
                  child: _buildRegistryItem(
                    'Status',
                    user.accountStatus.isNotEmpty
                        ? user.accountStatus.toUpperCase()
                        : '—',
                    colors,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
    final items = <MapEntry<String, String>>[
      MapEntry(
        'Department',
        (user.departmentCode?.isNotEmpty == true)
            ? user.departmentCode!
            : (user.department.isNotEmpty ? user.department : '—'),
      ),
      MapEntry(
        AppLocale.pick('Class / Semester', 'শ্রেণি / সেমিস্টার'),
        (user.semesterName?.isNotEmpty == true) ? user.semesterName! : '—',
      ),
      MapEntry(
        'Section',
        (user.sectionName?.isNotEmpty == true) ? user.sectionName! : '—',
      ),
      MapEntry(
        'Session',
        user.academicYear ?? user.batch ?? user.programName ?? '—',
      ),
      if (user.programName != null && user.programName!.trim().isNotEmpty)
        MapEntry('Program', user.programName!.trim()),
      if (user.shiftName != null && user.shiftName!.trim().isNotEmpty)
        MapEntry('Shift', user.shiftName!.trim()),
      if (user.versionMedium != null && user.versionMedium!.trim().isNotEmpty)
        MapEntry('Version / Medium', user.versionMedium!.trim()),
      if (user.classRoll != null && user.classRoll! > 0)
        MapEntry('Class Roll', user.classRoll.toString()),
      if (user.academicGroup != null && user.academicGroup!.trim().isNotEmpty)
        MapEntry('Academic Group', user.academicGroup!.trim()),
      MapEntry(
        'Advisor',
        (_liveAdvisorName != null && _liveAdvisorName!.trim().isNotEmpty)
            ? _liveAdvisorName!
            : '—',
      ),
      MapEntry(
        'Status',
        user.accountStatus.isNotEmpty ? user.accountStatus.toUpperCase() : '—',
      ),
    ];

    final rows = <Widget>[];
    for (int i = 0; i < items.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: AppSpacing.sm));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _buildRegistryItem(items[i].key, items[i].value, colors),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: i + 1 < items.length
                  ? _buildRegistryItem(
                      items[i + 1].key,
                      items[i + 1].value,
                      colors,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Academic Registry',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ...rows,
        ],
      ),
    );
  }

  Widget _buildRegistryItem(String label, String value, AppColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: colors.fgMuted),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
      ],
    );
  }

  IconData _affiliationIcon(String category) {
    switch (category.toLowerCase()) {
      case 'lab':
        return Icons.precision_manufacturing_outlined;
      case 'sports':
        return Icons.sports_outlined;
      case 'society':
        return Icons.groups_outlined;
      case 'volunteer':
        return Icons.volunteer_activism_outlined;
      default:
        return Icons.code;
    }
  }

  void _showAddAffiliationSheet(AppColors colors, UserProfile user) {
    pushFormScreen<void>(
      context,
      title: 'Add Affiliation',
      builder: (ctx) {
        return _AddAffiliationSheet(
          colors: colors,
          user: user,
          onLocalInsert: (item) {
            setState(() => _affiliations.insert(0, item));
          },
          onReloadLive: _loadLiveProfileAssets,
        );
      },
    );
  }

  Widget _buildAffiliationsCard(AppColors colors, UserProfile user) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Campus Affiliations',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => _showAddAffiliationSheet(colors, user),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_affiliations.isEmpty)
            Text(
              'No campus clubs or society memberships added yet.',
              style: TextStyle(fontSize: 12, color: colors.fgMuted),
            )
          else
            for (int i = 0; i < _affiliations.length; i++) ...[
              if (i > 0) const Divider(),
              _buildAffiliationTile(
                title: (_affiliations[i]['organization_name'] ?? '').toString(),
                subtitle:
                    '${_affiliations[i]['role_title'] ?? 'Member'} • ${_affiliations[i]['start_date'] ?? 'Active'}',
                icon: _affiliationIcon(
                    (_affiliations[i]['category'] ?? 'club').toString()),
                colors: colors,
                onDelete: () async {
                  final id = (_affiliations[i]['id'] ?? '').toString();
                  if (SupabaseService.instance.isLiveMode &&
                      SupabaseService.isValidUuid(id)) {
                    try {
                      await SupabaseService.instance.deleteStudentAffiliation(id);
                      await _loadLiveProfileAssets();
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Could not remove affiliation: $e'),
                          ),
                        );
                      }
                    }
                  } else {
                    setState(() => _affiliations.removeAt(i));
                  }
                },
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildAffiliationTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required AppColors colors,
    VoidCallback? onDelete,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.brandSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(icon, size: 18, color: colors.brand),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
              ],
            ),
          ),
          if (onDelete != null)
            IconButton(
              style: ucDangerIconStyle(colors),
              icon: const Icon(Icons.delete_outline, size: 18),
              tooltip: 'Remove Affiliation',
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }

  Widget _buildContactDetailsCard(
      BuildContext context, AppColors colors, UserProfile user) {
    final presentAddress = user.presentAddress?.trim() ?? '';
    final permanentAddress = user.permanentAddress?.trim() ?? '';

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Contact & Address',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _buildCopyableRow(
            context: context,
            label: 'Institutional Email',
            value: user.email.isNotEmpty ? user.email : 'Not provided',
            verified: user.emailVerified,
            colors: colors,
          ),
          Divider(height: 1, color: colors.line),
          _buildCopyableRow(
            context: context,
            label: 'Mobile Phone',
            value: user.phone ?? 'Not provided',
            verified: user.phoneVerified,
            colors: colors,
          ),
          Divider(height: 1, color: colors.line),
          _buildCopyableRow(
            context: context,
            label: 'Emergency Contact',
            value: user.emergencyPhone ?? 'Not provided',
            colors: colors,
          ),
          if (presentAddress.isNotEmpty) ...[
            Divider(height: 1, color: colors.line),
            _buildStackedAddressRow('Present Address', presentAddress, colors),
          ],
          if (permanentAddress.isNotEmpty) ...[
            Divider(height: 1, color: colors.line),
            _buildStackedAddressRow(
              'Permanent Address',
              permanentAddress,
              colors,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStackedAddressRow(
    String label,
    String value,
    AppColors colors,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: colors.fgMuted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.4,
              color: colors.fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAcademicDocumentsCard(
      BuildContext context, AppColors colors, UserProfile user) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Academic Documents',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.fg,
                  ),
                ),
              ),
              UcButton(
                label: 'Upload Document',
                height: 34,
                isLoading: _isUploadingDoc,
                variant: UcButtonVariant.secondary,
                onPressed: () => _pickAndUploadAcademicDoc(user),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_academicDocs.isEmpty)
            Text(
              'Upload transcripts, admission letters, or verified ID scans (PDF/JPG/PNG).',
              style: TextStyle(fontSize: 12, color: colors.fgMuted),
            )
          else
            ..._academicDocs.map((doc) {
              final name = (doc['name'] ?? 'Document').toString();
              final url = (doc['url'] ?? name).toString();
              return ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(Icons.description_outlined, color: colors.brand),
                title: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
                trailing: IconButton(
                  icon: Icon(Icons.open_in_new, size: 18, color: colors.brand),
                  tooltip: 'Open or Copy Link',
                  onPressed: () => openExternalUrlOrCopy(
                    context,
                    rawUrl: url,
                    label: name,
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildCopyableRow({
    required BuildContext context,
    required String label,
    required String value,
    required AppColors colors,
    bool verified = false,
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        label,
                        style: TextStyle(fontSize: 12, color: colors.fgMuted),
                      ),
                      if (verified)
                        Text(
                          'Verified',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.success,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: colors.fg,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: Icon(Icons.copy_outlined, size: 16, color: colors.fgMuted),
              tooltip: 'Copy $label',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                AppHaptics.light();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('$label copied to clipboard')),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AddAffiliationSheet extends StatefulWidget {
  final AppColors colors;
  final UserProfile user;
  final ValueChanged<Map<String, dynamic>> onLocalInsert;
  final Future<void> Function() onReloadLive;

  const _AddAffiliationSheet({
    required this.colors,
    required this.user,
    required this.onLocalInsert,
    required this.onReloadLive,
  });

  @override
  State<_AddAffiliationSheet> createState() => _AddAffiliationSheetState();
}

class _AddAffiliationSheetState extends State<_AddAffiliationSheet> {
  final TextEditingController _orgCtrl = TextEditingController();
  final TextEditingController _roleCtrl = TextEditingController();
  final TextEditingController _startCtrl =
      TextEditingController(text: '${DateTime.now().year}');
  String _category = 'club';
  String _status = 'active';

  @override
  void dispose() {
    _orgCtrl.dispose();
    _roleCtrl.dispose();
    _startCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add Campus Affiliation',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _orgCtrl,
                decoration: InputDecoration(
                  labelText: 'Organization / Club Name',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _roleCtrl,
                decoration: InputDecoration(
                  labelText: 'Role / Position',
                  filled: true,
                  fillColor: colors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                children: [
                  'club',
                  'society',
                  'lab',
                  'sports',
                  'volunteer',
                ].map((cat) {
                  return ChoiceChip(
                    label: Text(cat.toUpperCase()),
                    selected: _category == cat,
                    onSelected: (v) {
                      if (v) setState(() => _category = cat);
                    },
                    selectedColor: colors.brandSoft,
                  );
                }).toList(),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _startCtrl,
                      decoration: InputDecoration(
                        labelText: 'Start Year',
                        filled: true,
                        fillColor: colors.surface2,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _status,
                      items: const [
                        DropdownMenuItem(
                          value: 'active',
                          child: Text('Active', overflow: TextOverflow.ellipsis),
                        ),
                        DropdownMenuItem(
                          value: 'alumni',
                          child: Text('Alumni', overflow: TextOverflow.ellipsis),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _status = v);
                      },
                      decoration: InputDecoration(
                        labelText: 'Status',
                        filled: true,
                        fillColor: colors.surface2,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: 'Save Affiliation',
                width: double.infinity,
                onPressed: () async {
                  final org = _orgCtrl.text.trim();
                  final role = _roleCtrl.text.trim();
                  if (org.isEmpty) return;
                  final supabase = SupabaseService.instance;
                  try {
                    if (supabase.isLiveMode && supabase.client != null) {
                      final uid = supabase.currentUser?.id ?? widget.user.id;
                      await supabase.upsertStudentAffiliation({
                        'student_profile_id': uid,
                        'organization_name': org,
                        'role_title': role.isEmpty ? 'Member' : role,
                        'category': _category,
                        'start_date': _startCtrl.text.trim(),
                        'status': _status,
                      });
                      await widget.onReloadLive();
                    } else {
                      widget.onLocalInsert({
                        'id': 'aff_${DateTime.now().millisecondsSinceEpoch}',
                        'organization_name': org,
                        'role_title': role.isEmpty ? 'Member' : role,
                        'category': _category,
                        'start_date': _startCtrl.text.trim(),
                        'status': _status,
                      });
                    }
                    if (mounted) Navigator.pop(this.context);
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(content: Text('Could not save affiliation: $e')),
                      );
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
