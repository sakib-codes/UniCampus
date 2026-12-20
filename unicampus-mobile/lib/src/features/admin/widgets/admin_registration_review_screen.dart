import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';

const List<String> _kStudentRejectionPresets = [
  'Admission payment TrxID or pay slip could not be verified.',
  'Submitted academic roll or registration number does not match records.',
  'Uploaded marksheet or transcript is unclear or missing.',
  'Father/Mother NID scan is missing or unreadable.',
  'Birth Certificate / NID number is invalid or incomplete.',
];

const List<String> _kFacultyRejectionPresets = [
  'Degree certificate or official transcript is missing or unreadable.',
  'Academic CV is incomplete. Please include teaching history.',
  'National ID (NID) scan or number verification failed.',
  'Requested designation requires verified academic credentials.',
];

class AdminRegistrationReviewScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  final bool canManage;
  final Future<bool> Function() onApprove;
  final Future<bool> Function(String reason) onReject;

  const AdminRegistrationReviewScreen({
    super.key,
    required this.user,
    required this.canManage,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<AdminRegistrationReviewScreen> createState() =>
      _AdminRegistrationReviewScreenState();
}

class _AdminRegistrationReviewScreenState
    extends State<AdminRegistrationReviewScreen> {
  int _activeTab = 0;
  bool _submitting = false;
  String? _openingDocKey;

  Map<String, dynamic> get _raw {
    final r = widget.user['raw'];
    if (r is Map<String, dynamic>) return r;
    if (r is Map) return Map<String, dynamic>.from(r);
    return widget.user;
  }

  String _str(dynamic value) => value == null ? '' : value.toString().trim();

  String _orNA(dynamic value, [String fallback = 'Not provided']) {
    final s = _str(value);
    return s.isEmpty ? fallback : s;
  }

  bool get _isStudent {
    final role = (widget.user['role'] ?? _raw['role'] ?? 'STUDENT')
        .toString()
        .toUpperCase();
    return role == 'STUDENT';
  }

  String get _status {
    return (widget.user['status'] ?? _raw['account_status'] ?? 'PENDING')
        .toString()
        .toUpperCase();
  }

  List<Map<String, dynamic>> get _boardExams {
    final rawList = _raw['board_exams'];
    if (rawList is! List) return const [];
    return rawList
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((ex) =>
            _str(ex['roll_number']).isNotEmpty ||
            _str(ex['registration_number']).isNotEmpty ||
            (_str(ex['gpa']).isNotEmpty && _str(ex['gpa']) != 'N/A'))
        .toList();
  }

  Map<String, dynamic>? get _undergradDossier {
    final v = _raw['undergrad_dossier'];
    if (v is! Map) return null;
    final map = Map<String, dynamic>.from(v);
    if (_str(map['degree']).isEmpty && _str(map['university']).isEmpty) {
      return null;
    }
    return map;
  }

  Map<String, dynamic>? get _teacherQualifications {
    final v = _raw['teacher_qualifications'];
    if (v is! Map) return null;
    final map = Map<String, dynamic>.from(v);
    if (map.isEmpty) return null;
    return map;
  }

  Map<String, dynamic>? get _admissionPayment {
    final v = _raw['admission_payment'];
    if (v is! Map) return null;
    final map = Map<String, dynamic>.from(v);
    if (_str(map['trx_id']).isEmpty &&
        _str(map['slip_preview_url']).isEmpty &&
        _str(map['slip_filename']).isEmpty) {
      return null;
    }
    return map;
  }

  Map<String, dynamic>? get _verificationDocs {
    final v = _raw['verification_documents'];
    if (v is! Map) return null;
    final map = Map<String, dynamic>.from(v);
    if (map.isEmpty) return null;
    return map;
  }

  bool get _hasGuardianDetails {
    return _str(_raw['father_name']).isNotEmpty ||
        _str(_raw['mother_name']).isNotEmpty ||
        _str(_raw['father_phone']).isNotEmpty ||
        _str(_raw['mother_phone']).isNotEmpty;
  }

  bool _isPdf(String? url, String? filename) {
    final target = '${url ?? ''} ${filename ?? ''}'.toLowerCase();
    return target.contains('.pdf');
  }

  String _formatDate(dynamic value) {
    final s = _str(value);
    if (s.isEmpty) return 'Not provided';
    final parsed = DateTime.tryParse(s);
    if (parsed == null) return s;
    final d = parsed.day.toString().padLeft(2, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    return '$d/$m/${parsed.year}';
  }

  Future<void> _openDocument({
    required String keyId,
    required String label,
    String? rawUrl,
    String? filename,
  }) async {
    final trimmed = _str(rawUrl);
    if (trimmed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$label has a filename only — no file URL attached.')),
      );
      return;
    }

    setState(() => _openingDocKey = keyId);
    try {
      final resolved = await SupabaseService.instance
          .resolveAcademicDocumentUrl(trimmed);
      if (!mounted) return;
      if (resolved == null || resolved.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not access $label right now.')),
        );
        return;
      }

      if (_isPdf(resolved, filename)) {
        final uri = Uri.tryParse(resolved);
        if (uri == null ||
            !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not open PDF for $label.')),
          );
        }
        return;
      }

      await showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.88),
        builder: (dialogCtx) {
          return Dialog.fullscreen(
            backgroundColor: Colors.black,
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Close preview',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => Navigator.of(dialogCtx).pop(),
                        ),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Open externally',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: const Icon(
                            Icons.open_in_new,
                            color: Colors.white,
                          ),
                          onPressed: () async {
                            final uri = Uri.tryParse(resolved);
                            if (uri != null) {
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4.0,
                      child: Center(
                        child: Image.network(
                          resolved,
                          fit: BoxFit.contain,
                          loadingBuilder: (context, child, progress) {
                            if (progress == null) return child;
                            return const Center(
                              child: CircularProgressIndicator(
                                color: Colors.white,
                              ),
                            );
                          },
                          errorBuilder: (context, error, stackTrace) {
                            return Padding(
                              padding: const EdgeInsets.all(AppSpacing.xl),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.broken_image_outlined,
                                    color: Colors.white70,
                                    size: 48,
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  Text(
                                    'Unable to preview $label.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to load $label. Check your connection.')),
      );
    } finally {
      if (mounted) setState(() => _openingDocKey = null);
    }
  }

  Future<void> _handleApprove() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final ok = await widget.onApprove();
      if (ok && mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openRejectSheet() async {
    final presets = _isStudent
        ? _kStudentRejectionPresets
        : _kFacultyRejectionPresets;
    final noteCtrl = TextEditingController();
    String? errorText;

    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final colors = sheetCtx.appColors;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.xl),
                ),
                border: Border(top: BorderSide(color: colors.line)),
              ),
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.lg,
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: AppSpacing.md),
                          decoration: BoxDecoration(
                            color: colors.line,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Text(
                        'Reject Application',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: colors.fg,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Select a reason or write a clear note so the applicant knows what to fix before re-applying.',
                        style: TextStyle(fontSize: 13, color: colors.fgMuted),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: presets.map((preset) {
                          final selected = noteCtrl.text.trim() == preset;
                          return ChoiceChip(
                            label: Text(
                              preset,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: selected ? colors.danger : colors.fg,
                              ),
                            ),
                            selected: selected,
                            selectedColor: colors.dangerSoft,
                            backgroundColor: colors.surface2,
                            side: BorderSide(
                              color: selected
                                  ? colors.danger.withValues(alpha: 0.4)
                                  : colors.line,
                            ),
                            onSelected: (_) {
                              setSheetState(() {
                                noteCtrl.text = preset;
                                errorText = null;
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: noteCtrl,
                        minLines: 3,
                        maxLines: 5,
                        onChanged: (_) {
                          if (errorText != null) {
                            setSheetState(() => errorText = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Correction note',
                          hintText:
                              'e.g., Re-upload a clear SSC marksheet scan.',
                          errorText: errorText,
                          border: OutlineInputBorder(
                            borderRadius: AppRadius.roundedMd,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Expanded(
                            child: UcButton(
                              label: 'Cancel',
                              variant: UcButtonVariant.secondary,
                              height: 48,
                              onPressed: () => Navigator.of(sheetCtx).pop(),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: UcButton(
                              label: 'Confirm Rejection',
                              variant: UcButtonVariant.danger,
                              height: 48,
                              onPressed: () {
                                final text = noteCtrl.text.trim();
                                if (text.isEmpty) {
                                  setSheetState(() {
                                    errorText =
                                        'Enter a clear correction note so the applicant knows what to fix.';
                                  });
                                  return;
                                }
                                Navigator.of(sheetCtx).pop(text);
                              },
                            ),
                          ),
                        ],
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

    noteCtrl.dispose();
    if (reason == null || reason.isEmpty || !mounted) return;

    setState(() => _submitting = true);
    try {
      final ok = await widget.onReject(reason);
      if (ok && mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final status = _status;
    final showActionBar =
        widget.canManage && (status == 'PENDING' || status == 'REJECTED');

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeaderCard(colors),
                if (_str(_raw['rejection_reason']).isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  _buildRejectionBanner(colors),
                ],
                const SizedBox(height: AppSpacing.lg),
                _buildSegmentedTabs(colors),
                const SizedBox(height: AppSpacing.md),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: KeyedSubtree(
                    key: ValueKey(_activeTab),
                    child: _activeTab == 0
                        ? _buildOverviewTab(colors)
                        : _activeTab == 1
                            ? _buildAcademicTab(colors)
                            : _buildDocumentsTab(colors),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
              ],
            ),
          ),
        ),
        if (showActionBar) _buildStickyActionBar(colors),
      ],
    );
  }

  Widget _buildHeaderCard(AppColors colors) {
    final name = _orNA(widget.user['name'] ?? _raw['full_name'], 'Applicant');
    final avatarUrl = _str(widget.user['avatar_url'] ?? _raw['avatar_url']);
    final email = _orNA(widget.user['email'] ?? _raw['email'], 'No email');
    final deptCode = _str(widget.user['dept']);
    final deptName = _str(widget.user['department_name']);
    final deptDisplay = deptName.isNotEmpty
        ? (deptCode.isNotEmpty ? '$deptName ($deptCode)' : deptName)
        : (deptCode.isNotEmpty ? deptCode : 'Department pending');
    final programName = _str(widget.user['program_name']);
    final semesterName = _str(widget.user['semester_name']);
    final academicGroup = _str(_raw['academic_group']);
    final academicId = _orNA(
      widget.user['academic_id'] ?? _raw['student_id'] ?? _raw['teacher_code'],
      'PENDING',
    );
    final status = _status;

    UcBadgeVariant statusVariant = UcBadgeVariant.warning;
    String statusLabel = 'Pending Review';
    if (status == 'ACTIVE') {
      statusVariant = UcBadgeVariant.success;
      statusLabel = 'Approved';
    } else if (status == 'REJECTED') {
      statusVariant = UcBadgeVariant.danger;
      statusLabel = 'Rejected';
    } else if (status == 'SUSPENDED') {
      statusVariant = UcBadgeVariant.danger;
      statusLabel = 'Suspended';
    }

    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ApplicantAvatar(
                name: name,
                avatarUrl: avatarUrl,
                radius: 28,
                colors: colors,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: colors.fgMuted),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        UcBadge(
                          label: _isStudent ? 'Student' : 'Faculty',
                          variant: _isStudent
                              ? UcBadgeVariant.neutral
                              : UcBadgeVariant.brand,
                        ),
                        UcBadge(label: statusLabel, variant: statusVariant),
                        if (programName.isNotEmpty)
                          UcBadge(
                            label: programName,
                            variant: UcBadgeVariant.brand,
                          ),
                        if (_raw['email_verified'] == true)
                          const UcBadge(
                            label: 'Email Verified',
                            variant: UcBadgeVariant.success,
                          ),
                        if (_raw['phone_verified'] == true)
                          const UcBadge(
                            label: 'Phone Verified',
                            variant: UcBadgeVariant.success,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(height: 1, color: colors.line),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: AppRadius.roundedSm,
                  border: Border.all(
                    color: colors.brand.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.badge_outlined, size: 14, color: colors.brand),
                    const SizedBox(width: 6),
                    Text(
                      'ID: $academicId',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.brand,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                deptDisplay,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.fg,
                ),
              ),
              if (_isStudent && semesterName.isNotEmpty)
                Text(
                  '• $semesterName',
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
              if (_isStudent && academicGroup.isNotEmpty)
                Text(
                  '• Group: $academicGroup',
                  style: TextStyle(fontSize: 13, color: colors.fgMuted),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRejectionBanner(AppColors colors) {
    final reason = _str(_raw['rejection_reason']);
    final reviewedAt = _formatDate(_raw['reviewed_at']);
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: colors.dangerSoft,
      borderColor: colors.danger.withValues(alpha: 0.3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.report_gmailerrorred_outlined, color: colors.danger, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Previous Rejection Note',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.danger,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  reason,
                  style: TextStyle(fontSize: 13, color: colors.fg),
                ),
                if (reviewedAt != 'Not provided') ...[
                  const SizedBox(height: 4),
                  Text(
                    'Reviewed on $reviewedAt',
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedTabs(AppColors colors) {
    const labels = ['Overview', 'Academic', 'Docs & Fee'];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: AppRadius.roundedMd,
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: List.generate(labels.length, (idx) {
          final isActive = _activeTab == idx;
          return Expanded(
            child: Material(
              color: isActive ? colors.surface : Colors.transparent,
              borderRadius: AppRadius.roundedSm,
              child: InkWell(
                borderRadius: AppRadius.roundedSm,
                onTap: () => setState(() => _activeTab = idx),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: isActive
                      ? BoxDecoration(
                          borderRadius: AppRadius.roundedSm,
                          border: Border.all(color: colors.line),
                        )
                      : null,
                  child: Text(
                    labels[idx],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      color: isActive ? colors.brand : colors.fgMuted,
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildOverviewTab(AppColors colors) {
    final idDocType = _orNA(_raw['id_document_type'], 'NID / Birth Cert');
    final blood = _str(_raw['blood_group']);
    final gender = _str(_raw['gender']);
    final bloodGender = [
      if (blood.isNotEmpty) blood,
      if (gender.isNotEmpty) gender,
    ].join(' • ');
    final nationality = _orNA(_raw['nationality'], 'Bangladeshi');
    final religion = _str(_raw['religion']);
    final natRel = religion.isNotEmpty ? '$nationality • $religion' : nationality;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionCard(
          colors: colors,
          icon: Icons.person_outline,
          title: 'Personal & National Identity',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoGrid(
                items: [
                  _InfoItem(
                    label: 'Mobile Phone',
                    value: _orNA(_raw['phone']),
                    mono: true,
                  ),
                  _InfoItem(
                    label: 'Date of Birth',
                    value: _formatDate(_raw['date_of_birth']),
                  ),
                  _InfoItem(
                    label: 'Blood Group / Gender',
                    value: bloodGender.isEmpty ? 'Not provided' : bloodGender,
                  ),
                  _InfoItem(
                    label: 'Nationality / Religion',
                    value: natRel,
                  ),
                  _InfoItem(
                    label: '$idDocType No.',
                    value: _orNA(_raw['nid_or_birth_cert']),
                    mono: true,
                  ),
                ],
                colors: colors,
              ),
              const SizedBox(height: AppSpacing.md),
              Divider(height: 1, color: colors.line),
              const SizedBox(height: AppSpacing.md),
              _InfoRowBlock(
                label: 'Present Address',
                value: _orNA(_raw['present_address']),
                colors: colors,
              ),
              if (_str(_raw['permanent_address']).isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                _InfoRowBlock(
                  label: 'Permanent Address',
                  value: _str(_raw['permanent_address']),
                  colors: colors,
                ),
              ],
            ],
          ),
        ),
        if (_isStudent && _hasGuardianDetails) ...[
          const SizedBox(height: AppSpacing.md),
          _SectionCard(
            colors: colors,
            icon: Icons.family_restroom_outlined,
            title: 'Parents & Guardian Contacts',
            child: Column(
              children: [
                _GuardianTile(
                  role: "Father's Details",
                  name: _orNA(_raw['father_name']),
                  phone: _orNA(_raw['father_phone'], '—'),
                  colors: colors,
                ),
                const SizedBox(height: AppSpacing.sm),
                _GuardianTile(
                  role: "Mother's Details",
                  name: _orNA(_raw['mother_name']),
                  phone: _orNA(_raw['mother_phone'], '—'),
                  colors: colors,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAcademicTab(AppColors colors) {
    if (_isStudent) {
      final exams = _boardExams;
      final ug = _undergradDossier;
      if (exams.isEmpty && ug == null) {
        return _EmptySectionCard(
          colors: colors,
          icon: Icons.school_outlined,
          title: 'No academic records submitted',
          message:
              'This student did not include board examination records or an undergraduate dossier.',
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (exams.isNotEmpty)
            _SectionCard(
              colors: colors,
              icon: Icons.school_outlined,
              title: 'Board Examination Records',
              child: Column(
                children: List.generate(exams.length, (i) {
                  final ex = exams[i];
                  final examName = _orNA(ex['exam'], 'Board Exam');
                  final board = _orNA(ex['board'], '—');
                  final group = _str(ex['group']);
                  final institution = _str(ex['institution']);
                  final year = _orNA(ex['passing_year'], '—');
                  final roll = _orNA(ex['roll_number'], '—');
                  final reg = _str(ex['registration_number']);
                  final gpa = _orNA(ex['gpa'], '—');
                  final marksheetUrl = _str(ex['marksheet_url']);
                  final marksheetFile = _str(ex['marksheet_filename']);

                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: i == exams.length - 1 ? 0 : AppSpacing.md,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colors.surface2,
                        borderRadius: AppRadius.roundedMd,
                        border: Border.all(color: colors.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              UcBadge(
                                label: examName,
                                variant: UcBadgeVariant.brand,
                              ),
                              const Spacer(),
                              Text(
                                'GPA $gpa',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.success,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            group.isNotEmpty ? '$board ($group)' : board,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          if (institution.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              institution,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.fgMuted,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Year: $year',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: colors.fgMuted,
                                ),
                              ),
                              Text(
                                'Roll: $roll',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: colors.fgMuted,
                                ),
                              ),
                              if (reg.isNotEmpty)
                                Text(
                                  'Reg: $reg',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                            ],
                          ),
                          if (marksheetUrl.isNotEmpty ||
                              marksheetFile.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.sm),
                            _DocumentTile(
                              label: '$examName Marksheet',
                              filename: marksheetFile,
                              hasUrl: marksheetUrl.isNotEmpty,
                              isPdf: _isPdf(marksheetUrl, marksheetFile),
                              isLoading: _openingDocKey == 'exam-$i',
                              colors: colors,
                              onTap: () => _openDocument(
                                keyId: 'exam-$i',
                                label: '$examName Marksheet',
                                rawUrl: marksheetUrl,
                                filename: marksheetFile,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
          if (ug != null) ...[
            if (exams.isNotEmpty) const SizedBox(height: AppSpacing.md),
            _SectionCard(
              colors: colors,
              icon: Icons.workspace_premium_outlined,
              title: 'Undergraduate Degree Dossier',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _InfoGrid(
                    items: [
                      _InfoItem(
                        label: 'Degree',
                        value: _orNA(ug['degree']),
                      ),
                      _InfoItem(
                        label: 'University / Institution',
                        value: _orNA(ug['university']),
                      ),
                      _InfoItem(
                        label: 'Passing Year',
                        value: _orNA(ug['passing_year'], '—'),
                        mono: true,
                      ),
                      _InfoItem(
                        label: 'CGPA (Out of 4.00)',
                        value: _orNA(ug['cgpa'], '—'),
                        mono: true,
                      ),
                      if (_str(ug['department']).isNotEmpty)
                        _InfoItem(
                          label: 'Department / Major',
                          value: _str(ug['department']),
                        ),
                    ],
                    colors: colors,
                  ),
                  if (_str(ug['transcript_url']).isNotEmpty ||
                      _str(ug['transcript_filename']).isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    _DocumentTile(
                      label: 'Undergrad Transcript',
                      filename: _str(ug['transcript_filename']),
                      hasUrl: _str(ug['transcript_url']).isNotEmpty,
                      isPdf: _isPdf(
                        _str(ug['transcript_url']),
                        _str(ug['transcript_filename']),
                      ),
                      isLoading: _openingDocKey == 'ug-transcript',
                      colors: colors,
                      onTap: () => _openDocument(
                        keyId: 'ug-transcript',
                        label: 'Undergrad Transcript',
                        rawUrl: _str(ug['transcript_url']),
                        filename: _str(ug['transcript_filename']),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    }

    // Faculty / Teacher qualifications
    final tq = _teacherQualifications;
    if (tq == null) {
      return _EmptySectionCard(
        colors: colors,
        icon: Icons.school_outlined,
        title: 'No qualification details submitted',
        message:
            'This faculty applicant did not submit academic qualifications or a CV.',
      );
    }

    final ugDegree = _str(tq['undergrad_degree']);
    final ugUni = _str(tq['undergrad_university']);
    final ugYear = _str(tq['undergrad_year']);
    final ugCgpa = _str(tq['undergrad_cgpa']);
    final pgDegree = _str(tq['postgrad_degree']);
    final pgUni = _str(tq['postgrad_university']);
    final pgYear = _str(tq['postgrad_year']);
    final empType = _str(tq['employment_type']);
    final expYears = _str(tq['experience_years']);
    final empSummary = [
      if (empType.isNotEmpty) empType,
      if (expYears.isNotEmpty) '$expYears yrs',
    ].join(' • ');

    return _SectionCard(
      colors: colors,
      icon: Icons.school_outlined,
      title: 'Appointment & Qualifications',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InfoGrid(
            items: [
              _InfoItem(
                label: 'Designation',
                value: _orNA(tq['designation']),
              ),
              _InfoItem(
                label: 'Employment / Exp.',
                value: empSummary.isEmpty ? 'Not provided' : empSummary,
              ),
              _InfoItem(
                label: 'Highest Degree',
                value: _orNA(tq['highest_degree']),
              ),
              _InfoItem(
                label: 'Specialization',
                value: _orNA(tq['specialization']),
              ),
            ],
            colors: colors,
          ),
          if (ugDegree.isNotEmpty || pgDegree.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: AppRadius.roundedMd,
                border: Border.all(color: colors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (ugDegree.isNotEmpty) ...[
                    Text(
                      'Undergraduate',
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$ugDegree${ugUni.isNotEmpty ? ' — $ugUni' : ''}'
                      '${ugYear.isNotEmpty || ugCgpa.isNotEmpty ? ' (${[if (ugYear.isNotEmpty) ugYear, if (ugCgpa.isNotEmpty) 'CGPA $ugCgpa'].join(', ')})' : ''}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                  ],
                  if (pgDegree.isNotEmpty) ...[
                    if (ugDegree.isNotEmpty)
                      const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Postgraduate',
                      style: TextStyle(fontSize: 12, color: colors.fgMuted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$pgDegree${pgUni.isNotEmpty ? ' — $pgUni' : ''}'
                      '${pgYear.isNotEmpty ? ' ($pgYear)' : ''}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (_str(tq['cv_url']).isNotEmpty ||
              _str(tq['cv_filename']).isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _DocumentTile(
              label: 'Academic CV',
              filename: _str(tq['cv_filename']),
              hasUrl: _str(tq['cv_url']).isNotEmpty,
              isPdf: _isPdf(_str(tq['cv_url']), _str(tq['cv_filename'])),
              isLoading: _openingDocKey == 'teacher-cv',
              colors: colors,
              onTap: () => _openDocument(
                keyId: 'teacher-cv',
                label: 'Academic CV',
                rawUrl: _str(tq['cv_url']),
                filename: _str(tq['cv_filename']),
              ),
            ),
          ],
          if (_str(tq['certificate_url']).isNotEmpty ||
              _str(tq['certificate_filename']).isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            _DocumentTile(
              label: 'Degree Certificate',
              filename: _str(tq['certificate_filename']),
              hasUrl: _str(tq['certificate_url']).isNotEmpty,
              isPdf: _isPdf(
                _str(tq['certificate_url']),
                _str(tq['certificate_filename']),
              ),
              isLoading: _openingDocKey == 'teacher-cert',
              colors: colors,
              onTap: () => _openDocument(
                keyId: 'teacher-cert',
                label: 'Degree Certificate',
                rawUrl: _str(tq['certificate_url']),
                filename: _str(tq['certificate_filename']),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDocumentsTab(AppColors colors) {
    final payment = _admissionPayment;
    final docs = _verificationDocs;

    final docEntries = <({String key, String label, String url, String filename})>[];
    if (docs != null) {
      const mapping = <String, String>{
        'student_id_doc': 'Student ID / Birth Cert',
        'father_nid_doc': "Father's NID",
        'mother_nid_doc': "Mother's NID",
        'transfer_cert_doc': 'Transfer Certificate',
        'ssc_reg_card_doc': 'SSC Reg Card',
        'hsc_reg_card_doc': 'HSC Reg Card',
        'undergrad_certificate_doc': 'Undergrad Certificate',
        'teacher_nid_doc': 'Teacher NID',
        'bed_med_doc': 'B.Ed / M.Ed',
        'experience_letter_doc': 'Experience Letter',
        'blood_group_proof_doc': 'Blood Group Proof',
      };
      mapping.forEach((field, label) {
        final item = docs[field];
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final url = _str(map['url']);
          final filename = _str(map['filename']);
          if (url.isNotEmpty || filename.isNotEmpty) {
            docEntries.add((
              key: 'vdoc-$field',
              label: label,
              url: url,
              filename: filename,
            ));
          }
        }
      });
    }

    final hasLegalMeta = docs != null &&
        (_str(docs['father_nid_no']).isNotEmpty ||
            _str(docs['mother_nid_no']).isNotEmpty ||
            _str(docs['previous_school']).isNotEmpty ||
            _str(docs['ntrca_or_index_no']).isNotEmpty);

    if (payment == null && !hasLegalMeta && docEntries.isEmpty) {
      return _EmptySectionCard(
        colors: colors,
        icon: Icons.folder_open_outlined,
        title: 'No documents or payment proof attached',
        message:
            'No admission fee slip or supporting verification files were submitted with this registration.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (payment != null) ...[
          _SectionCard(
            colors: colors,
            icon: Icons.receipt_long_outlined,
            title: 'Admission Fee Payment Proof',
            trailing: _str(payment['method']).isNotEmpty
                ? UcBadge(
                    label: _str(payment['method']),
                    variant: UcBadgeVariant.brand,
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InfoGrid(
                  items: [
                    _InfoItem(
                      label: 'Transaction ID / Slip No.',
                      value: _orNA(payment['trx_id'], '—'),
                      mono: true,
                    ),
                    _InfoItem(
                      label: 'Amount Paid',
                      value: payment['amount'] != null
                          ? '৳${payment['amount']}'
                          : '—',
                      mono: true,
                    ),
                    _InfoItem(
                      label: 'Paid Date',
                      value: _formatDate(payment['paid_date']),
                    ),
                  ],
                  colors: colors,
                ),
                if (_str(payment['slip_preview_url']).isNotEmpty ||
                    _str(payment['slip_filename']).isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  _DocumentTile(
                    label: 'Payment Slip / Receipt',
                    filename: _str(payment['slip_filename']),
                    hasUrl: _str(payment['slip_preview_url']).isNotEmpty,
                    isPdf: _isPdf(
                      _str(payment['slip_preview_url']),
                      _str(payment['slip_filename']),
                    ),
                    isLoading: _openingDocKey == 'payment-slip',
                    colors: colors,
                    onTap: () => _openDocument(
                      keyId: 'payment-slip',
                      label: 'Payment Slip / Receipt',
                      rawUrl: _str(payment['slip_preview_url']),
                      filename: _str(payment['slip_filename']),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (hasLegalMeta || docEntries.isNotEmpty)
            const SizedBox(height: AppSpacing.md),
        ],
        if (hasLegalMeta || docEntries.isNotEmpty)
          _SectionCard(
            colors: colors,
            icon: Icons.verified_outlined,
            title: 'Supporting Verification Documents',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasLegalMeta) ...[
                  _InfoGrid(
                    items: [
                      if (_str(docs['father_nid_no']).isNotEmpty)
                        _InfoItem(
                          label: "Father's NID",
                          value: _str(docs['father_nid_no']),
                          mono: true,
                        ),
                      if (_str(docs['mother_nid_no']).isNotEmpty)
                        _InfoItem(
                          label: "Mother's NID",
                          value: _str(docs['mother_nid_no']),
                          mono: true,
                        ),
                      if (_str(docs['previous_school']).isNotEmpty)
                        _InfoItem(
                          label: 'Previous School',
                          value: _str(docs['previous_class']).isNotEmpty
                              ? '${_str(docs['previous_school'])} (${_str(docs['previous_class'])})'
                              : _str(docs['previous_school']),
                        ),
                      if (_str(docs['ntrca_or_index_no']).isNotEmpty)
                        _InfoItem(
                          label: 'NTRCA / MPO Index',
                          value: _str(docs['ntrca_or_index_no']),
                          mono: true,
                        ),
                    ],
                    colors: colors,
                  ),
                  if (docEntries.isNotEmpty)
                    const SizedBox(height: AppSpacing.md),
                ],
                ...List.generate(docEntries.length, (i) {
                  final entry = docEntries[i];
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: i == docEntries.length - 1 ? 0 : AppSpacing.sm,
                    ),
                    child: _DocumentTile(
                      label: entry.label,
                      filename: entry.filename,
                      hasUrl: entry.url.isNotEmpty,
                      isPdf: _isPdf(entry.url, entry.filename),
                      isLoading: _openingDocKey == entry.key,
                      colors: colors,
                      onTap: () => _openDocument(
                        keyId: entry.key,
                        label: entry.label,
                        rawUrl: entry.url,
                        filename: entry.filename,
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStickyActionBar(AppColors colors) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: UcButton(
              label: 'Reject',
              variant: UcButtonVariant.dangerTonal,
              height: 48,
              onPressed: _submitting ? null : _openRejectSheet,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: UcButton(
              label: 'Approve',
              variant: UcButtonVariant.primary,
              height: 48,
              isLoading: _submitting,
              onPressed: _submitting ? null : _handleApprove,
            ),
          ),
        ],
      ),
    );
  }
}

class _ApplicantAvatar extends StatelessWidget {
  final String name;
  final String avatarUrl;
  final double radius;
  final AppColors colors;

  const _ApplicantAvatar({
    required this.name,
    required this.avatarUrl,
    required this.radius,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';
    final size = radius * 2;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.surface2,
        shape: BoxShape.circle,
        border: Border.all(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: avatarUrl.isNotEmpty
          ? Image.network(
              avatarUrl,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Center(
                child: Text(
                  initial,
                  style: TextStyle(
                    fontSize: radius * 0.72,
                    fontWeight: FontWeight.w600,
                    color: colors.brand,
                  ),
                ),
              ),
            )
          : Center(
              child: Text(
                initial,
                style: TextStyle(
                  fontSize: radius * 0.72,
                  fontWeight: FontWeight.w600,
                  color: colors.brand,
                ),
              ),
            ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final AppColors colors;
  final IconData icon;
  final String title;
  final Widget? trailing;
  final Widget child;

  const _SectionCard({
    required this.colors,
    required this.icon,
    required this.title,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: colors.brand),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.sm),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Divider(height: 1, color: colors.line),
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    );
  }
}

class _EmptySectionCard extends StatelessWidget {
  final AppColors colors;
  final IconData icon;
  final String title;
  final String message;

  const _EmptySectionCard({
    required this.colors,
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        children: [
          Icon(icon, size: 36, color: colors.fgMuted),
          const SizedBox(height: AppSpacing.sm),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: colors.fgMuted),
          ),
        ],
      ),
    );
  }
}

class _InfoItem {
  final String label;
  final String value;
  final bool mono;

  const _InfoItem({
    required this.label,
    required this.value,
    this.mono = false,
  });
}

class _InfoGrid extends StatelessWidget {
  final List<_InfoItem> items;
  final AppColors colors;

  const _InfoGrid({required this.items, required this.colors});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final colWidth = constraints.maxWidth >= 320
            ? (constraints.maxWidth - AppSpacing.md) / 2
            : constraints.maxWidth;
        return Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          children: items.map((item) {
            return SizedBox(
              width: colWidth,
              child: _InfoRowBlock(
                label: item.label,
                value: item.value,
                mono: item.mono,
                colors: colors,
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

class _InfoRowBlock extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;
  final AppColors colors;

  const _InfoRowBlock({
    required this.label,
    required this.value,
    this.mono = false,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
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
            fontFamily: mono ? 'monospace' : null,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
      ],
    );
  }
}

class _GuardianTile extends StatelessWidget {
  final String role;
  final String name;
  final String phone;
  final AppColors colors;

  const _GuardianTile({
    required this.role,
    required this.name,
    required this.phone,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: AppRadius.roundedMd,
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          Icon(Icons.call_outlined, size: 18, color: colors.fgMuted),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  role,
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
                const SizedBox(height: 2),
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.fg,
                  ),
                ),
                Text(
                  phone,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: colors.fgMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  final String label;
  final String filename;
  final bool hasUrl;
  final bool isPdf;
  final bool isLoading;
  final AppColors colors;
  final VoidCallback onTap;

  const _DocumentTile({
    required this.label,
    required this.filename,
    required this.hasUrl,
    required this.isPdf,
    required this.isLoading,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.brandSoft,
      borderRadius: AppRadius.roundedMd,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isLoading ? null : onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.roundedMd,
            border: Border.all(
              color: colors.brand.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              Icon(
                isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
                size: 20,
                color: colors.brand,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.brand,
                      ),
                    ),
                    if (filename.isNotEmpty)
                      Text(
                        filename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.fgMuted,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (isLoading)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.brand,
                  ),
                )
              else
                Icon(
                  hasUrl
                      ? (isPdf
                          ? Icons.open_in_new
                          : Icons.visibility_outlined)
                      : Icons.info_outline,
                  size: 18,
                  color: colors.brand,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
