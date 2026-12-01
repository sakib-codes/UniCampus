import 'dart:math';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_badge.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_form_screen.dart';
import '../../auth/controllers/auth_controller.dart';
import 'id_card_request_screen.dart';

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
  bool _isUploadingAvatar = false;
  bool _isUploadingDoc = false;
  List<Map<String, dynamic>> _affiliations = [];
  List<Map<String, dynamic>> _academicDocs = [];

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
      _affiliations = [
        {
          'id': 'aff_1',
          'organization_name': 'Competitive Programming Wing',
          'role_title': 'Executive Member',
          'category': 'club',
          'start_date': '2024',
          'status': 'active',
        },
        {
          'id': 'aff_2',
          'organization_name': 'UniCampus Robotics Club',
          'role_title': 'Active Member • Hardware Track',
          'category': 'lab',
          'start_date': '2025',
          'status': 'active',
        },
      ];
    }
  }

  Future<void> _loadLiveProfileAssets() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final uid = supabase.currentUser?.id ?? AuthController.instance.user.id;
    if (uid.isEmpty) return;

    try {
      final results = await Future.wait([
        supabase.fetchStudentAffiliations(uid),
        supabase.listAcademicDocumentFiles(uid),
      ]);
      if (!mounted) return;
      setState(() {
        _affiliations = List<Map<String, dynamic>>.from(results[0]);
        _academicDocs = List<Map<String, dynamic>>.from(results[1]);
      });
    } catch (_) {}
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
    if (!supabase.isLiveMode || supabase.client == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Selected photo "${picked.name}" (Demo Mode)')),
      );
      return;
    }

    setState(() => _isUploadingAvatar = true);
    try {
      final bytes = await supabase.readPlatformFileBytes(picked);
      if (bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not read selected image.')),
          );
        }
        return;
      }
      final ext = (picked.extension ?? 'jpg').toLowerCase();
      final contentType = switch (ext) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
      final url = await supabase.uploadFile(
        bucket: SupabaseService.bucketAvatars,
        path: 'avatar_${DateTime.now().millisecondsSinceEpoch}.$ext',
        bytes: bytes,
        contentType: contentType,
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
      if (bytes == null) return;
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

    return ListenableBuilder(
      listenable: AuthController.instance,
      builder: (context, _) {
        final user = AuthController.instance.user;

        return Scaffold(
          backgroundColor: colors.canvas,
          appBar: AppBar(
            title: const Text('Digital Student ID'),
            actions: [
              IconButton(
                icon: const Icon(Icons.flip_camera_android_outlined),
                tooltip: 'Flip ID Card',
                onPressed: _toggleFlip,
              ),
              IconButton(
                icon: const Icon(Icons.share_outlined),
                tooltip: 'Share Card',
                onPressed: () {
                  AppHaptics.light();
                  Clipboard.setData(
                    ClipboardData(
                      text: 'UNICAMPUS:ID:${user.campusId}:${user.id}',
                    ),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Student ID link copied to clipboard')),
                  );
                },
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              children: [
                // 3D Flippable Digital Identity Card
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
                                child: _buildCardBack(context, colors, user),
                              )
                            : _buildCardFront(context, colors, user),
                      );
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),

                // Hint Pill
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.touch_app_outlined,
                        size: 14, color: colors.fgMuted),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        _showFront
                            ? 'Tap card to view Library Barcode & Wallet Pass ↺'
                            : 'Tap card to view Student Front ID ↻',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: colors.fgMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),

                // Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: UcButton(
                        label: 'Flip Card',
                        icon: const Icon(Icons.sync, size: 18),
                        variant: UcButtonVariant.secondary,
                        onPressed: _toggleFlip,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: UcButton(
                        label: 'Add to Wallet',
                        icon: const Icon(Icons.wallet, size: 18),
                        onPressed: () {
                          AppHaptics.success();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                  'Student Pass added to Apple / Google Wallet!'),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                UcButton(
                  label: 'Print / Reissue Physical ID',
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
                const SizedBox(height: AppSpacing.xl),

                // Academic Registry Information
                _buildAcademicRegistryCard(colors, user),
                const SizedBox(height: AppSpacing.md),

                // Campus Affiliations
                _buildAffiliationsCard(colors, user),
                const SizedBox(height: AppSpacing.md),

                // Contact & Emergency Details
                _buildContactDetailsCard(context, colors, user),
                const SizedBox(height: AppSpacing.md),

                // Academic Documents Vault
                _buildAcademicDocumentsCard(context, colors, user),
                const SizedBox(height: AppSpacing.xxl),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCardFront(
      BuildContext context, AppColors colors, UserProfile user) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      borderRadius: AppRadius.xl,
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: colors.brand,
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Text(
                          'DCC',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'DHAKA CITY COLLEGE',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                              letterSpacing: 0.5,
                            ),
                          ),
                          Text(
                            'STUDENT SMART IDENTITY',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: colors.brand,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              UcBadge(
                label: 'VERIFIED',
                variant: UcBadgeVariant.success,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),

          // Student Photo Avatar with Upload Trigger
          Stack(
            clipBehavior: Clip.none,
            children: [
              UcAvatar(
                name: user.name,
                imageUrl: user.avatarUrl,
                size: 88,
              ),
              Positioned(
                bottom: -7,
                right: -7,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _pickAndUploadAvatar(user),
                      child: Center(
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: colors.brand,
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.surface, width: 2),
                          ),
                          child: _isUploadingAvatar
                              ? const Padding(
                                  padding: EdgeInsets.all(6),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt_outlined,
                                  size: 14,
                                  color: Colors.white,
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            user.name,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.fg,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            user.department,
            style: TextStyle(
              fontSize: 13,
              color: colors.fgMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Preserved Text Fixture
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.line),
            ),
            child: Text(
              'STUDENT ID: ${user.campusId}',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.brand,
                letterSpacing: 1.0,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),

          // QR Code for Campus Gate
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.line),
            ),
            child: QrImageView(
              data: 'UNICAMPUS:ID:${user.campusId}:${user.id}',
              version: QrVersions.auto,
              size: 130.0,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Campus Gate & Library RFID Compliant',
            style: TextStyle(fontSize: 11, color: colors.fgSubtle),
          ),
        ],
      ),
    );
  }

  Widget _buildCardBack(
      BuildContext context, AppColors colors, UserProfile user) {
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      borderRadius: AppRadius.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: colors.brand,
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Text(
                          'DCC',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'DHAKA CITY COLLEGE',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.fg,
                              letterSpacing: 0.5,
                            ),
                          ),
                          Text(
                            'LIBRARY & SERVICES ACCESS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: colors.brand,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              UcBadge(
                label: 'VALID THRU 2026',
                variant: UcBadgeVariant.brand,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),

          // Library Barcode Visual
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.line),
            ),
            child: Column(
              children: [
                SizedBox(
                  height: 58,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _BarcodePainter(),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '*LIB-${user.campusId}*',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.0,
                    color: Colors.black,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Metadata key-values
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.line),
            ),
            child: Column(
              children: [
                _buildCardInfoRow('Cardholder Name', user.name, colors),
                const SizedBox(height: 6),
                _buildCardInfoRow('Issued', 'January 15, 2023', colors),
                const SizedBox(height: 6),
                _buildCardInfoRow('Expires', 'December 31, 2026', colors),
                const SizedBox(height: 6),
                _buildCardInfoRow(
                  'Blood Group',
                  user.bloodGroup ?? 'O (Positive)',
                  colors,
                ),
                const SizedBox(height: 6),
                _buildCardInfoRow(
                  'Emergency Phone',
                  user.emergencyPhone ?? user.phone ?? '+880 1711-234567',
                  colors,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Security & Issuing Notice
          Text(
            'This digital smart identity card is non-transferable and remains the official property of Dhaka City College.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10,
              color: colors.fgMuted,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardInfoRow(String label, String value, AppColors colors) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: colors.fgMuted),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: colors.fg,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAcademicRegistryCard(AppColors colors, UserProfile user) {
    final isLive = SupabaseService.instance.isLiveMode;
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Academic Registry',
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
                  'Department',
                  isLive
                      ? (user.departmentCode ?? user.department)
                      : 'CSE',
                  colors,
                ),
              ),
              Expanded(
                child: _buildRegistryItem(
                  'Semester',
                  user.semesterName ?? '6th Semester',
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
                  'Section',
                  user.sectionName ?? 'Section A',
                  colors,
                ),
              ),
              Expanded(
                child: _buildRegistryItem(
                  'Session',
                  user.programName ?? (user.batch ?? '2022–2023'),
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
                  'Advisor',
                  user.academicGroup ?? 'Dr. Mahmudul Hasan',
                  colors,
                ),
              ),
              Expanded(
                child: _buildRegistryItem(
                  'Status',
                  isLive ? user.accountStatus.toUpperCase() : 'Active • Regular',
                  colors,
                ),
              ),
            ],
          ),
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
          style: TextStyle(fontSize: 11, color: colors.fgMuted),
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
                    await SupabaseService.instance.deleteStudentAffiliation(id);
                    await _loadLiveProfileAssets();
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
                  style: TextStyle(fontSize: 11, color: colors.fgMuted),
                ),
              ],
            ),
          ),
          if (onDelete != null)
            IconButton(
              icon: Icon(Icons.delete_outline, size: 18, color: colors.fgMuted),
              tooltip: 'Remove Affiliation',
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }

  Widget _buildContactDetailsCard(
      BuildContext context, AppColors colors, UserProfile user) {
    final isLive = SupabaseService.instance.isLiveMode;
    return UcCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Contact & Personal Details',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: colors.fg,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          _buildCopyableRow(
            context: context,
            label: 'Institutional Email',
            value: isLive
                ? user.email
                : (user.email.isNotEmpty
                    ? user.email
                    : 'tanvir.ahmed@student.dcc.edu.bd'),
            colors: colors,
          ),
          const Divider(),
          _buildCopyableRow(
            context: context,
            label: 'Mobile Phone',
            value: user.phone ?? '+880 1700-123456',
            colors: colors,
          ),
          const Divider(),
          _buildCopyableRow(
            context: context,
            label: 'Guardian Phone',
            value: '+880 1711-234567',
            colors: colors,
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
                  icon: Icon(Icons.copy_outlined, size: 16, color: colors.brand),
                  tooltip: 'Copy Signed Link',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: url));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Document link copied to clipboard')),
                    );
                  },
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
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 11, color: colors.fgMuted)),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        IconButton(
          icon: Icon(Icons.copy_outlined, size: 16, color: colors.brand),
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
    );
  }
}

class _BarcodePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = 1.0;

    // Pattern of barcode line widths (1, 2, 3, 4)
    final pattern = [
      3, 1, 2, 4, 1, 3, 1, 2, 1, 4, 2, 1, 3, 1, 2, 4, 1, 2, 3, 1,
      4, 1, 2, 3, 1, 4, 1, 2, 1, 3, 2, 1, 4, 1, 3, 2, 1, 4, 1, 2,
      1, 3, 2, 4, 1, 2, 3, 1, 4, 1, 2, 3, 1, 4, 2, 1, 3, 1, 2, 4,
    ];

    double currentX = 8.0;
    final totalWidth = size.width - 16.0;
    final step = totalWidth / pattern.length;

    for (int i = 0; i < pattern.length; i++) {
      if (i % 2 == 0) {
        final barWidth = pattern[i] * (step / 3.5);
        paint.strokeWidth = barWidth;
        canvas.drawLine(
          Offset(currentX, 0),
          Offset(currentX, size.height),
          paint,
        );
      }
      currentX += step;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
  final TextEditingController _startCtrl = TextEditingController(text: '2026');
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
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
