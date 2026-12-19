import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_avatar_crop_screen.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../../widgets/common/uc_loading_indicator.dart';
import '../../../widgets/common/uc_profile_registration_sections.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../auth/reset_password_screen.dart';
import '../../student/screens/id_card_request_screen.dart';
import '../../student/screens/settings_screen.dart';
import '../../student/utils/external_link_helper.dart';
import 'teacher_payroll_screen.dart';

class TeacherProfileScreen extends StatefulWidget {
  final UserProfile? userOverride;

  const TeacherProfileScreen({super.key, this.userOverride});

  static List<Map<String, String>> extractEducationEntries(
    Map<String, dynamic> qual,
  ) {
    final entries = <Map<String, String>>[];
    final postgradDegree = (qual['postgrad_degree'] ?? '').toString().trim();
    if (postgradDegree.isNotEmpty) {
      final uni = (qual['postgrad_university'] ?? '').toString().trim();
      final year = (qual['postgrad_year'] ?? '').toString().trim();
      entries.add(<String, String>{
        'degree': postgradDegree,
        'institution': uni.isNotEmpty ? uni : 'Postgraduate Institution',
        'year': year.isNotEmpty ? year : '—',
      });
    }
    final undergradDegree = (qual['undergrad_degree'] ?? '').toString().trim();
    if (undergradDegree.isNotEmpty) {
      final uni = (qual['undergrad_university'] ?? '').toString().trim();
      final year = (qual['undergrad_year'] ?? '').toString().trim();
      final cgpa = (qual['undergrad_cgpa'] ?? '').toString().trim();
      entries.add(<String, String>{
        'degree':
            cgpa.isNotEmpty ? '$undergradDegree (CGPA $cgpa)' : undergradDegree,
        'institution': uni.isNotEmpty ? uni : 'Undergraduate Institution',
        'year': year.isNotEmpty ? year : '—',
      });
    }
    return entries;
  }

  @visibleForTesting
  static List<Map<String, dynamic>> buildCoursesTaught({
    required List<Map<String, dynamic>> subjects,
    required List<Map<String, dynamic>> routineRows,
  }) {
    final subjectsByCode = <String, Map<String, dynamic>>{};
    for (final s in subjects) {
      final rawCode = SchemaNormalizer.subjectCode(s, normalize: false);
      final norm = AdvisingEngine.normalizeCourseCode(rawCode);
      if (norm.isNotEmpty) {
        subjectsByCode[norm] = s;
      }
    }

    final courses = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final r in routineRows) {
      final rawCode = SchemaNormalizer.subjectCode(r, normalize: false);
      final normCode = AdvisingEngine.normalizeCourseCode(rawCode);
      if (normCode.isEmpty) continue;
      final sec = (r['section'] ?? 'Section A').toString().trim();
      final key = '$normCode|${sec.toLowerCase()}';
      if (!seen.add(key)) continue;

      final subj = subjectsByCode[normCode];
      final displayCode = rawCode.trim().isNotEmpty ? rawCode.trim() : normCode;
      final title = SchemaNormalizer.subjectTitle(
        r,
        fallback: SchemaNormalizer.subjectTitle(
          subj ?? const {},
          fallback: displayCode,
        ),
      );
      final credits = SchemaNormalizer.credit(subj ?? r, fallback: 3.0);
      final dayStr = BdCalendar.shortDayName(r['day_of_week'] ?? r['day']);
      final start = (r['start_time'] ?? '').toString().trim();
      final end = (r['end_time'] ?? '').toString().trim();
      final timePart = [start, end].where((t) => t.isNotEmpty).join(' - ');

      courses.add(<String, dynamic>{
        'code': displayCode,
        'title': title,
        'section': sec,
        'credits': credits,
        'room': (r['room'] ?? 'TBA').toString(),
        'schedule': timePart.isNotEmpty ? '$dayStr • $timePart' : dayStr,
      });
    }
    return courses;
  }

  @override
  State<TeacherProfileScreen> createState() => _TeacherProfileScreenState();
}

class _TeacherProfileScreenState extends State<TeacherProfileScreen> {
  static const List<String> _availabilityOptions = [
    'In Office',
    'In Class',
    'Advising',
    'Online',
    'Away',
  ];

  bool _saving = false;
  bool _uploadingAvatar = false;
  UserProfile? _localOverrideUser;
  List<Map<String, dynamic>> _coursesTaught = const [];
  List<Map<String, String>> _officeSlots = const [];

  UserProfile get _user =>
      _localOverrideUser ?? widget.userOverride ?? AuthController.instance.user;

  @override
  void initState() {
    super.initState();
    _loadAcademicData();
  }

  @override
  void didUpdateWidget(covariant TeacherProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userOverride != oldWidget.userOverride) {
      _localOverrideUser = null;
      _loadAcademicData();
    }
  }

  Future<void> _loadAcademicData() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      setState(() {
        _coursesTaught =
            List<Map<String, dynamic>>.from(MockData.facultyCoursesDemo);
        _officeSlots = _parseOfficeSlots(
          _user.officeHours,
          fallback: MockData.facultyOfficeSlotsDemo,
        );
      });
      return;
    }

    try {
      final uid = supabase.currentUser?.id ?? _user.id;
      final results = await Future.wait([
        supabase.fetchSubjects(departmentId: _user.departmentId),
        supabase.fetchClassRoutines(
          teacherId: SupabaseService.isValidUuid(uid) ? uid : null,
        ),
      ]);
      if (!mounted) return;

      final courses = TeacherProfileScreen.buildCoursesTaught(
        subjects: results[0],
        routineRows: results[1],
      );

      setState(() {
        _coursesTaught = courses;
        _officeSlots = _parseOfficeSlots(_user.officeHours);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _officeSlots = _parseOfficeSlots(_user.officeHours);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load faculty profile: $e')),
      );
    }
  }

  List<Map<String, String>> _parseOfficeSlots(
    String? rawHours, {
    List<Map<String, String>> fallback = const [],
  }) {
    final trimmed = rawHours?.trim() ?? '';
    if (trimmed.isEmpty) return fallback;
    if (!trimmed.contains(';') && !trimmed.contains('|')) {
      return fallback.isNotEmpty
          ? fallback
          : [
              <String, String>{
                'day': 'Scheduled Hours',
                'time': trimmed,
                'type': 'Office Consultation',
                'room': _user.officeRoom ?? 'Faculty Office',
              },
            ];
    }
    return trimmed
        .split(RegExp(r'[;|]'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .map(
          (part) => <String, String>{
            'day': 'Consultation',
            'time': part,
            'type': 'Student Advising & Office Hours',
            'room': _user.officeRoom ?? 'Faculty Office',
          },
        )
        .toList();
  }

  Future<void> _updateAvailability(String nextStatus) async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode) {
      final updated = _user.copyWith(availabilityStatus: nextStatus);
      if (widget.userOverride != null) {
        setState(() => _localOverrideUser = updated);
      } else {
        AuthController.instance.applyLocalProfileUpdate(updated);
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Availability updated to "$nextStatus".')),
          );
      }
      return;
    }

    setState(() => _saving = true);
    try {
      final uid = supabase.currentUser?.id ?? _user.id;
      await supabase.updateFacultyProfile(
        uid: uid,
        updates: <String, dynamic>{'availability_status': nextStatus},
      );
      await AuthController.instance.refreshProfile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Availability updated to "$nextStatus".')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update availability: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _pickAndUploadAvatar() async {
    if (_uploadingAvatar || !mounted) return;
    setState(() => _uploadingAvatar = true);
    final supabase = SupabaseService.instance;
    try {
      final PlatformFile? picked;
      final Uint8List? bytes;
      try {
        picked = await supabase.pickSingleFile(
          type: FileType.image,
          dialogTitle: 'Select Faculty Profile Photo',
        );
        if (picked == null) return;
        bytes = await supabase.readPlatformFileBytes(picked);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Could not select image: $e')),
          );
        return;
      }

      if (bytes == null || bytes.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Selected image could not be read.')),
          );
        return;
      }
      if (bytes.length > 5242880) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Avatar image exceeds the 5 MB upload limit.'),
            ),
          );
        return;
      }

      final dotIdx = picked.name.lastIndexOf('.');
      final ext = (dotIdx > 0 && dotIdx < picked.name.length - 1)
          ? picked.name.substring(dotIdx + 1).toLowerCase()
          : '';
      if (!const {'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Please select a JPG, PNG, or WebP image.'),
            ),
          );
        return;
      }

      final rawBytes = await supabase.readPlatformFileBytes(picked);
      if (!mounted) return;
      if (rawBytes == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Could not read selected image.')),
          );
        return;
      }

      final croppedBytes = await UcAvatarCropScreen.crop(context, rawBytes);
      if (croppedBytes == null || !mounted) return;

      if (!supabase.isLiveMode) {
        final updated =
            _user.copyWith(avatarUrl: 'demo-avatar://${picked.name}');
        if (widget.userOverride != null) {
          setState(() => _localOverrideUser = updated);
        } else {
          AuthController.instance.applyLocalProfileUpdate(updated);
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content:
                  Text('Adjusted profile photo (${picked.name}) in Demo Mode.'),
            ),
          );
        return;
      }

      try {
        final url = await supabase.uploadFile(
          bucket: SupabaseService.bucketAvatars,
          path: 'avatar_${DateTime.now().millisecondsSinceEpoch}.png',
          bytes: croppedBytes,
          contentType: 'image/png',
        );
        if (url != null) {
          final uid = supabase.currentUser?.id ?? _user.id;
          await supabase.updateFacultyProfile(
            uid: uid,
            updates: <String, dynamic>{'avatar_url': url},
          );
          await AuthController.instance.refreshProfile();
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
                content: Text('Profile photo uploaded successfully.')),
          );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Avatar upload failed: $e')),
          );
      }
    } finally {
      if (mounted) {
        setState(() => _uploadingAvatar = false);
      }
    }
  }

  Future<void> _copyValue(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied to clipboard.')),
    );
  }

  void _openEditProfileSheet() {
    final user = _user;

    pushFormScreen<void>(
      context,
      title: 'Edit Faculty Profile',
      builder: (ctx) {
        return _EditFacultyProfileSheet(
          user: user,
          onSave: ({
            required String bio,
            required String phone,
            required String officeRoom,
            required String officeHours,
            required String bloodGroup,
            required String emergencyPhone,
            required Map<String, dynamic> socialLinks,
          }) async {
            final supabase = SupabaseService.instance;
            if (!supabase.isLiveMode) {
              final updated = user.copyWith(
                bio: bio,
                phone: phone,
                officeRoom: officeRoom,
                officeHours: officeHours,
                bloodGroup: bloodGroup,
                emergencyPhone: emergencyPhone,
                socialLinks: socialLinks,
              );
              if (widget.userOverride != null) {
                if (mounted) setState(() => _localOverrideUser = updated);
              } else {
                AuthController.instance.applyLocalProfileUpdate(updated);
              }
              if (mounted) {
                setState(() {
                  _officeSlots = _parseOfficeSlots(
                    updated.officeHours,
                    fallback: MockData.facultyOfficeSlotsDemo,
                  );
                });
              }
            } else {
              final uid = supabase.currentUser?.id ?? user.id;
              await supabase.updateFacultyProfile(
                uid: uid,
                updates: <String, dynamic>{
                  'bio': bio,
                  'phone': phone,
                  'office_room': officeRoom,
                  'office_hours': officeHours,
                  'blood_group': bloodGroup,
                  'emergency_phone': emergencyPhone,
                  'social_links': socialLinks,
                },
              );
              await AuthController.instance.refreshProfile();
              if (mounted) {
                setState(() {
                  _officeSlots = _parseOfficeSlots(
                    AuthController.instance.user.officeHours,
                  );
                });
              }
            }
            if (mounted) {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(content: Text('Faculty profile updated.')),
                );
            }
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return ListenableBuilder(
      listenable: AuthController.instance,
      builder: (context, _) {
        final user = _user;
        final currentAvailability =
            _availabilityOptions.contains(user.availabilityStatus)
                ? user.availabilityStatus!
                : _availabilityOptions.first;
        final social = user.socialLinks;
        final qual = user.teacherQualifications;
        final rawInterests = (social['researchInterests'] is List)
            ? (social['researchInterests'] as List)
                .map((e) => e.toString().trim())
                .where((s) => s.isNotEmpty)
                .toList()
            : const <String>[];
        final interests = rawInterests.isNotEmpty
            ? rawInterests
            : (qual['specialization'] ?? '')
                .toString()
                .split(',')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList();
        final scholarUrl = (social['scholarUrl'] ?? '').toString().trim();
        final orcidUrl = (social['orcidUrl'] ?? '').toString().trim();
        final rgUrl = (social['researchGateUrl'] ?? '').toString().trim();

        return Scaffold(
          backgroundColor: colors.canvas,
          appBar: AppBar(
            title: const Text('Faculty Profile'),
            actions: [
              IconButton(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                tooltip: 'Edit Profile',
                icon: const Icon(Icons.edit_outlined),
                onPressed: _openEditProfileSheet,
              ),
            ],
          ),
          body: SafeArea(
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Identity Header Card
                        UcCard(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 88,
                                    height: 88,
                                    child: Stack(
                                      children: [
                                        UcAvatar(
                                          name: user.name,
                                          imageUrl: user.avatarUrl,
                                          size: 76,
                                        ),
                                        Positioned(
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: colors.surface,
                                              shape: BoxShape.circle,
                                              border:
                                                  Border.all(color: colors.line),
                                            ),
                                            child: IconButton(
                                              constraints: const BoxConstraints(
                                                minWidth: 44,
                                                minHeight: 44,
                                              ),
                                              tooltip: 'Upload Profile Photo',
                                              icon: _uploadingAvatar
                                                  ? const UcLoadingIndicator.inline(
                                                      size: 16,
                                                      strokeWidth: 2,
                                                    )
                                                  : Icon(
                                                      Icons.camera_alt_outlined,
                                                      size: 18,
                                                      color: colors.brand,
                                                    ),
                                              onPressed: _uploadingAvatar
                                                  ? null
                                                  : _pickAndUploadAvatar,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          user.name,
                                          style:
                                              AppTypography.screenTitle(context),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          user.designation ?? 'Faculty Member',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: colors.brand,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          user.department,
                                          style: AppTypography.metadata(context),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            UcBadge(
                                              label: user.teacherCode ??
                                                  user.campusId,
                                              variant: UcBadgeVariant.brand,
                                            ),
                                            UcBadge(
                                              label: currentAvailability,
                                              variant: currentAvailability ==
                                                      'Away'
                                                  ? UcBadgeVariant.warning
                                                  : UcBadgeVariant.success,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              DropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue: currentAvailability,
                                decoration: InputDecoration(
                                  labelText: 'Live Availability Status',
                                  filled: true,
                                  fillColor: colors.surface2,
                                  border: OutlineInputBorder(
                                    borderRadius: AppRadius.roundedMd,
                                  ),
                                ),
                                items: _availabilityOptions
                                    .map(
                                      (status) => DropdownMenuItem<String>(
                                        value: status,
                                        child: Text(status),
                                      ),
                                    )
                                    .toList(),
                                onChanged: _saving
                                    ? null
                                    : (val) {
                                        if (val != null &&
                                            val != currentAvailability) {
                                          _updateAvailability(val);
                                        }
                                      },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // 2. Quick Links Card
                        UcCard(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.xs,
                          ),
                          child: Column(
                            children: [
                              _QuickNavTile(
                                icon: Icons.badge_outlined,
                                title: 'Digital Faculty ID & Print',
                                subtitle: 'Smart QR badge & print request',
                                colors: colors,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const IdCardRequestScreen(),
                                  ),
                                ),
                              ),
                              const Divider(),
                              _QuickNavTile(
                                icon: Icons.account_balance_wallet_outlined,
                                title: 'Payroll & Payslips',
                                subtitle: 'Monthly salary & payout account',
                                colors: colors,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const TeacherPayrollScreen(),
                                  ),
                                ),
                              ),
                              const Divider(),
                              _QuickNavTile(
                                icon: Icons.settings_outlined,
                                title: 'Portal Settings & Notifications',
                                subtitle: 'Theme, alerts & preferences',
                                colors: colors,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const SettingsScreen(),
                                  ),
                                ),
                              ),
                              const Divider(),
                              _QuickNavTile(
                                icon: Icons.lock_reset_outlined,
                                title: 'Change Password & Security',
                                subtitle: 'Update account credentials',
                                colors: colors,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const ResetPasswordScreen(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // 3. Contact & Office Card
                        UcCard(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Contact & Office Location',
                                style: AppTypography.sectionHeader(context),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              _CopyRow(
                                label: 'Direct Phone',
                                value: user.phone ?? 'Not provided',
                                colors: colors,
                                onCopy: user.phone != null &&
                                        user.phone!.trim().isNotEmpty
                                    ? () => _copyValue(
                                          'Direct Phone',
                                          user.phone!,
                                        )
                                    : null,
                              ),
                              _CopyRow(
                                label: 'Institutional Email',
                                value: user.email,
                                colors: colors,
                                onCopy: () => _copyValue(
                                  'Institutional Email',
                                  user.email,
                                ),
                              ),
                              _CopyRow(
                                label: 'Office Location',
                                value: user.officeRoom ?? 'Room TBA',
                                colors: colors,
                                onCopy: user.officeRoom != null &&
                                        user.officeRoom!.trim().isNotEmpty
                                    ? () => _copyValue(
                                          'Office Location',
                                          user.officeRoom!,
                                        )
                                    : null,
                              ),
                              _CopyRow(
                                label: 'Office Hours',
                                value: user.officeHours ?? 'By appointment',
                                colors: colors,
                                onCopy: user.officeHours != null &&
                                        user.officeHours!.trim().isNotEmpty
                                    ? () => _copyValue(
                                          'Office Hours',
                                          user.officeHours!,
                                        )
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // 4. Academic Biography, Education & Research Links
                        UcCard(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Academic Biography & Research',
                                style: AppTypography.sectionHeader(context),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                (user.bio != null && user.bio!.trim().isNotEmpty)
                                    ? user.bio!
                                    : 'No biography added yet.',
                                style: AppTypography.body(context),
                              ),
                              if (interests.isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.md),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: interests
                                      .map(
                                        (tag) => UcBadge(
                                          label: tag,
                                          variant: UcBadgeVariant.brand,
                                        ),
                                      )
                                      .toList(),
                                ),
                              ],
                              if (scholarUrl.isNotEmpty ||
                                  orcidUrl.isNotEmpty ||
                                  rgUrl.isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.md),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (scholarUrl.isNotEmpty)
                                      UcButton(
                                        label: 'Google Scholar',
                                        variant: UcButtonVariant.outline,
                                        height: 44,
                                        icon: const Icon(
                                          Icons.school_outlined,
                                          size: 16,
                                        ),
                                        onPressed: () => openExternalUrlOrCopy(
                                          context,
                                          rawUrl: scholarUrl,
                                          label: 'Google Scholar URL',
                                        ),
                                      ),
                                    if (orcidUrl.isNotEmpty)
                                      UcButton(
                                        label: 'ORCID',
                                        variant: UcButtonVariant.outline,
                                        height: 44,
                                        icon: const Icon(
                                          Icons.fingerprint,
                                          size: 16,
                                        ),
                                        onPressed: () => openExternalUrlOrCopy(
                                          context,
                                          rawUrl: orcidUrl,
                                          label: 'ORCID URL',
                                        ),
                                      ),
                                    if (rgUrl.isNotEmpty)
                                      UcButton(
                                        label: 'ResearchGate',
                                        variant: UcButtonVariant.outline,
                                        height: 44,
                                        icon: const Icon(
                                          Icons.science_outlined,
                                          size: 16,
                                        ),
                                        onPressed: () => openExternalUrlOrCopy(
                                          context,
                                          rawUrl: rgUrl,
                                          label: 'ResearchGate URL',
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              const Divider(),
                              const SizedBox(height: AppSpacing.sm),
                              Builder(
                                builder: (context) {
                                  final isLive =
                                      SupabaseService.instance.isLiveMode;
                                  final highestDegree =
                                      (qual['highest_degree'] ?? '')
                                          .toString()
                                          .trim();
                                  final expYears =
                                      (qual['experience_years'] ?? '')
                                          .toString()
                                          .trim();
                                  final empType =
                                      (qual['employment_type'] ?? '')
                                          .toString()
                                          .trim();
                                  final ntrcaNo =
                                      (user.verificationDocuments?['ntrca_or_index_no'] ??
                                              '')
                                          .toString()
                                          .trim();
                                  final qualEntries =
                                      TeacherProfileScreen
                                          .extractEducationEntries(qual);
                                  final educationEntries = qualEntries.isNotEmpty
                                      ? qualEntries
                                      : (!isLive
                                          ? MockData.facultyEducationDemo
                                          : const <Map<String, String>>[]);

                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            'Education & Fellowships',
                                            style:
                                                AppTypography.cardTitle(context),
                                          ),
                                          if (highestDegree.isNotEmpty)
                                            UcBadge(
                                              label: highestDegree,
                                              variant: UcBadgeVariant.brand,
                                            ),
                                          if (empType.isNotEmpty)
                                            UcBadge(
                                              label: empType,
                                              variant: UcBadgeVariant.neutral,
                                            ),
                                          if (expYears.isNotEmpty)
                                            UcBadge(
                                              label: '$expYears yrs exp',
                                              variant: UcBadgeVariant.neutral,
                                            ),
                                        ],
                                      ),
                                      if (ntrcaNo.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          'NTRCA / Index No.: $ntrcaNo',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontFamily: 'monospace',
                                            color: colors.fgMuted,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: AppSpacing.xs),
                                      if (educationEntries.isEmpty)
                                        Text(
                                          'No academic degrees recorded yet.',
                                          style:
                                              AppTypography.metadata(context),
                                        )
                                      else
                                        ...educationEntries.map((edu) {
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 6,
                                            ),
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                UcBadge(
                                                  label: edu['year'] ?? '',
                                                  variant:
                                                      UcBadgeVariant.neutral,
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        edu['degree'] ?? '',
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: colors.fg,
                                                        ),
                                                      ),
                                                      Text(
                                                        edu['institution'] ??
                                                            '',
                                                        style: AppTypography
                                                            .metadata(context),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                        ),

                        // 5. Personal & Identity + Emergency & Address (Registration Dossier)
                        UcPersonalIdentitySection(user: user),
                        UcTeacherAddressEmergencySection(user: user),
                        const SizedBox(height: AppSpacing.md),

                        // 6. Courses Taught
                        UcCard(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Courses Taught This Term',
                                style: AppTypography.sectionHeader(context),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              if (_coursesTaught.isEmpty)
                                Text(
                                  'No courses assigned for the active term.',
                                  style: AppTypography.metadata(context),
                                )
                              else
                                ..._coursesTaught.map((c) {
                                  return Container(
                                    margin: const EdgeInsets.only(
                                      bottom: AppSpacing.xs,
                                    ),
                                    padding: const EdgeInsets.all(
                                      AppSpacing.sm,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.surface2,
                                      borderRadius: AppRadius.roundedSm,
                                      border: Border.all(color: colors.line),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            UcBadge(
                                              label: (c['code'] ?? '').toString(),
                                              variant: UcBadgeVariant.brand,
                                            ),
                                            UcBadge(
                                              label:
                                                  (c['section'] ?? 'Section A')
                                                      .toString(),
                                              variant: UcBadgeVariant.neutral,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          (c['title'] ?? '').toString(),
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: colors.fg,
                                          ),
                                        ),
                                        Text(
                                          '${c['room'] ?? 'TBA'} • ${c['schedule'] ?? ''}',
                                          style: AppTypography.metadata(
                                            context,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // 7. Office & Advising Slots
                        UcCard(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Office & Advising Schedule',
                                style: AppTypography.sectionHeader(context),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              if (_officeSlots.isEmpty)
                                Text(
                                  'No consultation slots configured.',
                                  style: AppTypography.metadata(context),
                                )
                              else
                                ..._officeSlots.map((slot) {
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        UcBadge(
                                          label: slot['day'] ?? '',
                                          variant: UcBadgeVariant.neutral,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                slot['time'] ?? '',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.fg,
                                                ),
                                              ),
                                              Text(
                                                '${slot['type'] ?? ''} • ${slot['room'] ?? ''}',
                                                style: AppTypography.metadata(
                                                  context,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxl),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QuickNavTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final AppColors colors;
  final VoidCallback onTap;

  const _QuickNavTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minTileHeight: 48,
      leading: Icon(icon, color: colors.brand),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: colors.fg,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: AppTypography.metadata(context),
      ),
      trailing: Icon(Icons.chevron_right, color: colors.fgMuted),
      onTap: onTap,
    );
  }
}

class _CopyRow extends StatelessWidget {
  final String label;
  final String value;
  final AppColors colors;
  final VoidCallback? onCopy;

  const _CopyRow({
    required this.label,
    required this.value,
    required this.colors,
    this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppTypography.metadata(context)),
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
            ),
          ),
          if (onCopy != null)
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              tooltip: 'Copy $label',
              icon: Icon(Icons.copy_outlined, size: 18, color: colors.brand),
              onPressed: onCopy,
            ),
        ],
      ),
    );
  }
}

class _EditFacultyProfileSheet extends StatefulWidget {
  final UserProfile user;
  final Future<void> Function({
    required String bio,
    required String phone,
    required String officeRoom,
    required String officeHours,
    required String bloodGroup,
    required String emergencyPhone,
    required Map<String, dynamic> socialLinks,
  }) onSave;

  const _EditFacultyProfileSheet({
    required this.user,
    required this.onSave,
  });

  @override
  State<_EditFacultyProfileSheet> createState() =>
      _EditFacultyProfileSheetState();
}

class _EditFacultyProfileSheetState extends State<_EditFacultyProfileSheet> {
  late final TextEditingController _bioCtrl;
  late final TextEditingController _interestsCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _officeRoomCtrl;
  late final TextEditingController _officeHoursCtrl;
  late final TextEditingController _bloodCtrl;
  late final TextEditingController _emergencyCtrl;
  late final TextEditingController _scholarCtrl;
  late final TextEditingController _orcidCtrl;
  late final TextEditingController _rgCtrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    final social = u.socialLinks;
    final interests = (social['researchInterests'] is List)
        ? (social['researchInterests'] as List)
            .map((e) => e.toString())
            .join(', ')
        : '';
    _bioCtrl = TextEditingController(text: u.bio ?? '');
    _interestsCtrl = TextEditingController(text: interests);
    _phoneCtrl = TextEditingController(text: u.phone ?? '');
    _officeRoomCtrl = TextEditingController(text: u.officeRoom ?? '');
    _officeHoursCtrl = TextEditingController(text: u.officeHours ?? '');
    _bloodCtrl = TextEditingController(text: u.bloodGroup ?? '');
    _emergencyCtrl = TextEditingController(text: u.emergencyPhone ?? '');
    _scholarCtrl =
        TextEditingController(text: (social['scholarUrl'] ?? '').toString());
    _orcidCtrl =
        TextEditingController(text: (social['orcidUrl'] ?? '').toString());
    _rgCtrl = TextEditingController(
      text: (social['researchGateUrl'] ?? '').toString(),
    );
  }

  @override
  void dispose() {
    _bioCtrl.dispose();
    _interestsCtrl.dispose();
    _phoneCtrl.dispose();
    _officeRoomCtrl.dispose();
    _officeHoursCtrl.dispose();
    _bloodCtrl.dispose();
    _emergencyCtrl.dispose();
    _scholarCtrl.dispose();
    _orcidCtrl.dispose();
    _rgCtrl.dispose();
    super.dispose();
  }

  Widget _field(
    TextEditingController ctrl,
    String label,
    AppColors colors, {
    int maxLines = 1,
  }) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: colors.surface2,
        border: OutlineInputBorder(
          borderRadius: AppRadius.roundedMd,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Edit Faculty Profile',
                style: AppTypography.screenTitle(context),
              ),
              const SizedBox(height: AppSpacing.md),
              _field(_bioCtrl, 'Academic Biography', colors, maxLines: 3),
              const SizedBox(height: AppSpacing.sm),
              _field(
                _interestsCtrl,
                'Research Interests (comma-separated)',
                colors,
              ),
              const SizedBox(height: AppSpacing.sm),
              _field(_phoneCtrl, 'Direct Phone', colors),
              const SizedBox(height: AppSpacing.sm),
              _field(_officeRoomCtrl, 'Office Location', colors),
              const SizedBox(height: AppSpacing.sm),
              _field(_officeHoursCtrl, 'Office Hours', colors),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(child: _field(_bloodCtrl, 'Blood Group', colors)),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    flex: 2,
                    child: _field(_emergencyCtrl, 'Emergency Phone', colors),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              _field(_scholarCtrl, 'Google Scholar URL', colors),
              const SizedBox(height: AppSpacing.sm),
              _field(_orcidCtrl, 'ORCID URL', colors),
              const SizedBox(height: AppSpacing.sm),
              _field(_rgCtrl, 'ResearchGate URL', colors),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    UcButton(
                      label: 'Save Changes',
                      height: 44,
                      isLoading: _saving,
                      onPressed: () async {
                        final parsedInterests = _interestsCtrl.text
                            .split(',')
                            .map((e) => e.trim())
                            .where((e) => e.isNotEmpty)
                            .toList();
                        final nextSocial = <String, dynamic>{
                          'scholarUrl': _scholarCtrl.text.trim(),
                          'orcidUrl': _orcidCtrl.text.trim(),
                          'researchGateUrl': _rgCtrl.text.trim(),
                          'researchInterests': parsedInterests,
                        };
                        setState(() {
                          _saving = true;
                          _error = null;
                        });
                        try {
                          await widget.onSave(
                            bio: _bioCtrl.text.trim(),
                            phone: _phoneCtrl.text.trim(),
                            officeRoom: _officeRoomCtrl.text.trim(),
                            officeHours: _officeHoursCtrl.text.trim(),
                            bloodGroup: _bloodCtrl.text.trim(),
                            emergencyPhone: _emergencyCtrl.text.trim(),
                            socialLinks: nextSocial,
                          );
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          if (mounted) setState(() => _error = e.toString());
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
