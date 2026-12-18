import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_segmented_tabs.dart';
import '../../../widgets/common/uc_empty_state.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_search_input.dart';
import '../../auth/controllers/auth_controller.dart';

class AdminCertificatesScreen extends StatefulWidget {
  final List<UserProfile>? initialStudentsOverride;
  final List<IssuedCertificateItem>? initialCertificatesOverride;

  const AdminCertificatesScreen({
    super.key,
    this.initialStudentsOverride,
    this.initialCertificatesOverride,
  });

  @override
  State<AdminCertificatesScreen> createState() =>
      _AdminCertificatesScreenState();
}

class _AdminCertificatesScreenState extends State<AdminCertificatesScreen> {
  final TextEditingController _remarksCtrl = TextEditingController();
  final TextEditingController _boardSearchCtrl = TextEditingController();

  int _activeTab = 0; // 0: Official Certificates, 1: Board Form Fill-Up
  List<UserProfile> _students = [];
  List<IssuedCertificateItem> _certificates = [];

  String _selectedStudentId = '';
  String _selectedType = 'tc';
  bool _markTransferred = false;
  String _boardSearch = '';
  bool _isLoading = false;
  bool _isSubmitting = false;

  StreamSubscription<List<Map<String, dynamic>>>? _certsSub;

  bool get _isDeptAdmin {
    final u = AuthController.instance.user;
    return u.adminRole?.trim().toLowerCase() == 'dept_admin' &&
        ((u.departmentId ?? '').isNotEmpty ||
            (u.departmentCode ?? '').trim().isNotEmpty ||
            u.department.trim().isNotEmpty);
  }

  bool _matchesDeptStudent(UserProfile s) {
    if (!_isDeptAdmin) return true;
    final u = AuthController.instance.user;
    final scopedId = (u.departmentId ?? '').trim();
    final scopedCode = (u.departmentCode ?? '').trim().toLowerCase();
    final scopedName = u.department.trim().toLowerCase();
    if (scopedId.isNotEmpty && (s.departmentId ?? '').trim().isNotEmpty) {
      return s.departmentId!.trim() == scopedId;
    }
    if (scopedCode.isNotEmpty &&
        (s.departmentCode ?? '').trim().toLowerCase() == scopedCode) {
      return true;
    }
    if (scopedName.isNotEmpty &&
        s.department.trim().toLowerCase() == scopedName) {
      return true;
    }
    return false;
  }

  bool _isCertInDeptScope(
    IssuedCertificateItem cert,
    List<UserProfile> scopedStudents,
  ) {
    if (!_isDeptAdmin) return true;
    final pid = (cert.studentProfileId ?? '').trim();
    final sid = cert.studentId.trim();
    return scopedStudents.any(
      (s) =>
          (pid.isNotEmpty && s.id == pid) ||
          (sid.isNotEmpty && (s.studentId ?? s.campusId) == sid),
    );
  }

  @override
  void initState() {
    super.initState();
    final supabase = SupabaseService.instance;
    if (widget.initialStudentsOverride != null ||
        widget.initialCertificatesOverride != null) {
      final rawStudents = widget.initialStudentsOverride ?? const [];
      _students = rawStudents.where(_matchesDeptStudent).toList();
      final rawCerts = widget.initialCertificatesOverride ?? const [];
      _certificates =
          rawCerts.where((c) => _isCertInDeptScope(c, _students)).toList();
    } else if (!supabase.isLiveMode) {
      _students = List<UserProfile>.from(MockData.adminStudentsDemo)
          .where(_matchesDeptStudent)
          .toList();
      _certificates =
          List<IssuedCertificateItem>.from(MockData.issuedCertificatesDemo)
              .where((c) => _isCertInDeptScope(c, _students))
              .toList();
    } else {
      _students = [];
      _certificates = [];
      _initLive();
    }

    if (_students.isNotEmpty) {
      _selectedStudentId = _students.first.id;
    }
  }

  Future<void> _initLive() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;

    _certsSub?.cancel();
    _certsSub = supabase.streamIssuedCertificates().listen((rows) {
      if (!mounted) return;
      final parsed = rows.map(IssuedCertificateItem.fromSupabase).toList();
      setState(() {
        _certificates =
            parsed.where((c) => _isCertInDeptScope(c, _students)).toList();
      });
    }, onError: (_) {});

    await _loadLiveData();
  }

  Future<void> _loadLiveData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    if (mounted) setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        supabase.fetchAllProfiles(),
        supabase.fetchIssuedCertificates(),
      ]);
      if (!mounted) return;
      final students = results[0]
          .map(UserProfile.fromSupabase)
          .where(
            (u) =>
                u.role == UserRole.student &&
                u.isApproved &&
                _matchesDeptStudent(u),
          )
          .toList();
      final certs = results[1]
          .map(IssuedCertificateItem.fromSupabase)
          .where((c) => _isCertInDeptScope(c, students))
          .toList();
      setState(() {
        _students = students;
        _certificates = certs;
        if (_students.isNotEmpty &&
            !_students.any((s) => s.id == _selectedStudentId)) {
          _selectedStudentId = _students.first.id;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load certificates: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _remarksCtrl.dispose();
    _boardSearchCtrl.dispose();
    _certsSub?.cancel();
    super.dispose();
  }

  UserProfile? get _selectedStudent {
    for (final s in _students) {
      if (s.id == _selectedStudentId) return s;
    }
    return _students.isNotEmpty ? _students.first : null;
  }

  Future<void> _issueCertificate() async {
    final student = _selectedStudent;
    if (student == null || !_matchesDeptStudent(student)) return;
    final year = DateTime.now().year;
    final yearToken = '-$year-';
    var maxSeq = 0;
    for (final cert in _certificates) {
      final no = cert.certificateNo.trim();
      if (!no.contains(yearToken)) continue;
      final parts = no.split('-');
      if (parts.length < 3) continue;
      final parsedYear = int.tryParse(parts[parts.length - 2]);
      final parsedSeq = int.tryParse(parts.last);
      if (parsedYear == year && parsedSeq != null && parsedSeq > maxSeq) {
        maxSeq = parsedSeq;
      }
    }
    final nextSeq = maxSeq + 1;
    final certNo = SupabaseService.formatCertificateNo(
      type: _selectedType,
      year: year,
      sequence: nextSeq,
    );
    final issueDate = DateTime.now().toIso8601String().split('T').first;
    final actorName = AuthController.instance.user.name;
    final remarks = _remarksCtrl.text.trim();
    final markTransferred = _selectedType == 'tc' && _markTransferred;
    final supabase = SupabaseService.instance;

    if (!supabase.isLiveMode || supabase.client == null) {
      final item = IssuedCertificateItem(
        id: 'cert-demo-${DateTime.now().millisecondsSinceEpoch}',
        certificateNo: certNo,
        studentProfileId: student.id,
        studentId: student.studentId ?? student.campusId,
        studentName: student.name,
        type: _selectedType,
        issueDate: issueDate,
        remarks: remarks.isEmpty ? null : remarks,
        issuedBy: actorName,
        metadata: {'markTransferred': markTransferred},
        createdAt: DateTime.now().toUtc().toIso8601String(),
      );
      setState(() {
        _certificates = [item, ..._certificates];
        if (markTransferred) {
          _students = _students
              .map(
                (s) => s.id == student.id
                    ? s.copyWith(accountStatus: 'suspended', isApproved: false)
                    : s,
              )
              .toList();
        }
        _remarksCtrl.clear();
        _markTransferred = false;
      });
      _openPrintPreviewSheet(item);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final created = await supabase.issueCertificate({
        'certificate_no': certNo,
        'student_profile_id': student.id,
        'student_id': student.studentId ?? student.campusId,
        'student_name': student.name,
        'type': _selectedType,
        'issue_date': issueDate,
        'remarks': remarks.isEmpty ? null : remarks,
        'issued_by': actorName,
        'metadata': {'markTransferred': markTransferred},
      });
      if (markTransferred && SupabaseService.isValidUuid(student.id)) {
        await supabase.updateProfile(
          student.id,
          {'account_status': 'suspended', 'is_approved': false},
          isAdmin: true,
        );
      }
      await supabase.insertAuditLog({
        'category': 'Snapshot',
        'title': 'Certificate Issued ($certNo)',
        'description':
            'Issued ${_selectedType.toUpperCase()} for ${student.name} (${student.studentId ?? student.campusId}).',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': actorName,
      });
      final item = IssuedCertificateItem.fromSupabase(created);
      if (!mounted) return;
      setState(() {
        _certificates = [item, ..._certificates];
        _remarksCtrl.clear();
        _markTransferred = false;
      });
      _openPrintPreviewSheet(item);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to issue certificate: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _confirmRevoke(IssuedCertificateItem cert) async {
    if (!_isCertInDeptScope(cert, _students)) return;
    final colors = context.appColors;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Revoke Certificate ${cert.certificateNo}?',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'This permanently deletes the issued ${cert.typeLabel} record for ${cert.studentName}.',
                style: TextStyle(fontSize: 13, color: colors.fgMuted),
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: UcButton(
                      label: 'Cancel',
                      variant: UcButtonVariant.outline,
                      height: 44,
                      onPressed: () => Navigator.pop(ctx, false),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: UcButton(
                      label: 'Revoke',
                      variant: UcButtonVariant.danger,
                      height: 44,
                      onPressed: () => Navigator.pop(ctx, true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true) return;
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _certificates = _certificates.where((c) => c.id != cert.id).toList();
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Revoked ${cert.certificateNo}.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await supabase.revokeIssuedCertificate(cert.id);
      await supabase.insertAuditLog({
        'category': 'Snapshot',
        'title': 'Certificate Revoked (${cert.certificateNo})',
        'description': 'Revoked ${cert.typeLabel} for ${cert.studentName}.',
        if (SupabaseService.isValidUuid(supabase.currentUser?.id))
          'actor_id': supabase.currentUser!.id,
        'actor_name': AuthController.instance.user.name,
      });
      if (!mounted) return;
      setState(() {
        _certificates = _certificates.where((c) => c.id != cert.id).toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Revoked ${cert.certificateNo}.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Revocation failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _openPrintPreviewSheet(IssuedCertificateItem cert) {
    final colors = context.appColors;
    var isBn = false;

    pushFormScreen<void>(
      context,
      title: 'Certificate Preview',
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final title = isBn ? cert.typeLabelBn : cert.typeLabel;
            final bodyText = isBn
                ? 'এই মর্মে প্রত্যয়ন করা যাচ্ছে যে, ${cert.studentName} (আইডি: ${cert.studentId}) অত্র প্রতিষ্ঠানের একজন নিয়মিত শিক্ষার্থী। তাঁর একাডেমিক রেকর্ড ও চরিত্র সন্তোষজনক।'
                : 'This is to certify that ${cert.studentName} (ID: ${cert.studentId}) is a bona fide student of this institution with satisfactory academic standing and moral character.';

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.xl,
                  AppSpacing.xl,
                  MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.xl,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            isBn
                                ? 'অফিসিয়াল সনদ প্রিভিউ'
                                : 'Official Certificate Preview',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                            ),
                          ),
                          SizedBox(
                            height: 44,
                            child: SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(value: false, label: Text('EN')),
                                ButtonSegment(
                                  value: true,
                                  label: Text('বাংলা'),
                                ),
                              ],
                              selected: {isBn},
                              onSelectionChanged: (s) =>
                                  setSheetState(() => isBn = s.first),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        decoration: BoxDecoration(
                          color: colors.surface2,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          border: Border.all(color: colors.brand, width: 1.5),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: colors.brand,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Serial: ${cert.certificateNo} • Issue Date: ${cert.issueDate}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: colors.fgMuted,
                              ),
                            ),
                            const Divider(height: 20),
                            Text(
                              bodyText,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color: colors.fg,
                              ),
                            ),
                            if (cert.remarks != null &&
                                cert.remarks!.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                '${isBn ? 'মন্তব্য' : 'Remarks'}: ${cert.remarks}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    isBn ? 'অফিস সিল' : 'Official Seal',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.fgMuted,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    isBn
                                        ? 'অধ্যক্ষ / রেজিস্ট্রার'
                                        : 'Principal / Registrar',
                                    textAlign: TextAlign.end,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.fg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      UcButton(
                        label: 'Close Preview',
                        width: double.infinity,
                        height: 48,
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openEditBoardMetaSheet(UserProfile student) {
    final colors = context.appColors;
    final rollCtrl = TextEditingController(text: student.boardRoll ?? '');
    final regCtrl =
        TextEditingController(text: student.boardRegistrationNo ?? '');
    var eligible = student.testExamEligible;

    pushFormScreen<void>(
      context,
      title: 'Edit Board Registration',
      onDispose: () {
        rollCtrl.dispose();
        regCtrl.dispose();
      },
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.xl,
                  AppSpacing.xl,
                  MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.xl,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Board Form: ${student.name}',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: rollCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Board Roll'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: regCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Board Registration No.',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Test Exam Eligible',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        value: eligible,
                        onChanged: (v) => setSheetState(() => eligible = v),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      UcButton(
                        label: 'Save Board Info',
                        width: double.infinity,
                        height: 48,
                        onPressed: () async {
                          final nextRoll = rollCtrl.text.trim();
                          final nextReg = regCtrl.text.trim();
                          Navigator.pop(ctx);
                          await _saveBoardMeta(
                            student: student,
                            boardRoll: nextRoll,
                            boardRegNo: nextReg,
                            eligible: eligible,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _saveBoardMeta({
    required UserProfile student,
    required String boardRoll,
    required String boardRegNo,
    required bool eligible,
  }) async {
    if (!_matchesDeptStudent(student)) return;
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) {
      setState(() {
        _students = _students
            .map(
              (s) => s.id == student.id
                  ? s.copyWith(
                      boardRoll: boardRoll,
                      boardRegistrationNo: boardRegNo,
                      testExamEligible: eligible,
                    )
                  : s,
            )
            .toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Updated board info for ${student.name}.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await supabase.updateStudentBoardExamMeta(
        profileId: student.id,
        boardRoll: boardRoll,
        boardRegistrationNo: boardRegNo,
        testExamEligible: eligible,
      );
      await _loadLiveData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved board info for ${student.name}.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update board info: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final query = _boardSearch.trim().toLowerCase();
    final filteredStudents = _students.where((s) {
      if (query.isEmpty) return true;
      return s.name.toLowerCase().contains(query) ||
          (s.studentId ?? s.campusId).toLowerCase().contains(query) ||
          (s.boardRoll ?? '').toLowerCase().contains(query);
    }).toList();

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Certificates & Board Form'),
        actions: [
          IconButton(
            tooltip: 'Refresh Registry',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading
                ? null
                : () {
                    if (SupabaseService.instance.isLiveMode) {
                      _loadLiveData();
                    } else {
                      setState(() {});
                    }
                  },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_isLoading || _isSubmitting)
              const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: UcSegmentedTabs(
                tabs: const ['Official Certificates', 'Board Form Fill-Up'],
                selectedIndex: _activeTab,
                onSelected: (idx) => setState(() => _activeTab = idx),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: _activeTab == 0
                    ? ListView(
                      key: const ValueKey('certs_tab'),
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      children: [
                        UcCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Issue New Certificate',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: colors.fg,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              if (_students.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.sm,
                                  ),
                                  child: Text(
                                    'No approved students available in roster. Load or approve student profiles first.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colors.fgMuted,
                                    ),
                                  ),
                                )
                              else
                                DropdownButtonFormField<String>(
                                  isExpanded: true,
                                  initialValue: _students.any(
                                          (s) => s.id == _selectedStudentId)
                                      ? _selectedStudentId
                                      : _students.first.id,
                                  decoration: const InputDecoration(
                                    labelText: 'Select Student',
                                  ),
                                  items: _students
                                      .map(
                                        (s) => DropdownMenuItem<String>(
                                          value: s.id,
                                          child: Text(
                                            '${s.name} (${s.studentId ?? s.campusId})',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _selectedStudentId = v);
                                    }
                                  },
                                ),
                              const SizedBox(height: AppSpacing.sm),
                              DropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue: _selectedType,
                                decoration: const InputDecoration(
                                  labelText: 'Certificate Type',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'tc',
                                    child: Text('Transfer Certificate (TC)'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'testimonial',
                                    child: Text('Testimonial'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'bonafide',
                                    child: Text('Bonafide Certificate'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'character',
                                    child: Text('Character Certificate'),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _selectedType = v);
                                  }
                                },
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              TextField(
                                controller: _remarksCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Official Remarks (Optional)',
                                ),
                              ),
                              if (_selectedType == 'tc') ...[
                                const SizedBox(height: AppSpacing.xs),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text(
                                    'Mark Student as Transferred',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  value: _markTransferred,
                                  onChanged: (v) =>
                                      setState(() => _markTransferred = v),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              UcButton(
                                label: 'Issue & Preview Certificate',
                                width: double.infinity,
                                height: 48,
                                isLoading: _isSubmitting,
                                onPressed: _students.isEmpty
                                    ? null
                                    : _issueCertificate,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          'Issued Certificates Registry (${_certificates.length})',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colors.fg,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        if (_certificates.isEmpty)
                          const UcEmptyState(
                            icon: Icons.workspace_premium_outlined,
                            title: 'No certificates issued yet',
                            subtitle:
                                'Issued TC, Testimonial, Bonafide, and Character records appear here.',
                          )
                        else
                          ..._certificates.map(
                            (cert) => Padding(
                              padding:
                                  const EdgeInsets.only(bottom: AppSpacing.sm),
                              child: UcCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            cert.certificateNo,
                                            style: TextStyle(
                                              fontFamily: 'monospace',
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: colors.brand,
                                            ),
                                          ),
                                        ),
                                        UcBadge(
                                          label: cert.type.toUpperCase(),
                                          variant: UcBadgeVariant.brand,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${cert.studentName} (${cert.studentId})',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: colors.fg,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Issued ${cert.issueDate} by ${cert.issuedBy}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.fgMuted,
                                      ),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    Wrap(
                                      spacing: AppSpacing.sm,
                                      runSpacing: AppSpacing.sm,
                                      children: [
                                        UcButton(
                                          label: 'Print Preview',
                                          height: 44,
                                          variant: UcButtonVariant.outline,
                                          onPressed: () =>
                                              _openPrintPreviewSheet(cert),
                                        ),
                                        UcButton(
                                          label: 'Revoke',
                                          height: 44,
                                          variant: UcButtonVariant.dangerTonal,
                                          onPressed: () =>
                                              _confirmRevoke(cert),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    )
                  : ListView(
                      key: const ValueKey('board_tab'),
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      children: [
                        UcSearchInput(
                          controller: _boardSearchCtrl,
                          hintText: 'Search by name, ID, or board roll...',
                          onChanged: (v) => setState(() => _boardSearch = v),
                          onClear: () {
                            _boardSearchCtrl.clear();
                            setState(() => _boardSearch = '');
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (filteredStudents.isEmpty)
                          const UcEmptyState(
                            icon: Icons.assignment_ind_outlined,
                            title: 'No students found for Board Form Fill-Up',
                            subtitle:
                                'Approved students appear here to verify SSC/HSC board rolls and test eligibility.',
                          )
                        else
                          ...filteredStudents.map(
                            (s) => Padding(
                              padding:
                                  const EdgeInsets.only(bottom: AppSpacing.sm),
                              child: UcCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            s.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: colors.fg,
                                            ),
                                          ),
                                        ),
                                        UcBadge(
                                          label: s.testExamEligible
                                              ? 'Eligible'
                                              : 'Pending Test',
                                          variant: s.testExamEligible
                                              ? UcBadgeVariant.success
                                              : UcBadgeVariant.warning,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${s.studentId ?? s.campusId} • ${s.semesterName ?? 'Enrolled'} • ${s.department}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.fgMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Board Roll: ${(s.boardRoll ?? '').isEmpty ? '—' : s.boardRoll} • Reg: ${(s.boardRegistrationNo ?? '').isEmpty ? '—' : s.boardRegistrationNo}',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 12,
                                        color: colors.fg,
                                      ),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    SizedBox(
                                      width: double.infinity,
                                      child: Wrap(
                                        spacing: AppSpacing.sm,
                                        runSpacing: AppSpacing.sm,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        alignment: WrapAlignment.spaceBetween,
                                        children: [
                                          UcButton(
                                            label: 'Edit Board Info',
                                            height: 44,
                                            variant: UcButtonVariant.outline,
                                            onPressed: () =>
                                                _openEditBoardMetaSheet(s),
                                          ),
                                          SizedBox(
                                            height: 44,
                                            child: Switch.adaptive(
                                              value: s.testExamEligible,
                                              onChanged: (v) => _saveBoardMeta(
                                                student: s,
                                                boardRoll: s.boardRoll ?? '',
                                                boardRegNo:
                                                    s.boardRegistrationNo ?? '',
                                                eligible: v,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
