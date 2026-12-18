import 'package:material_ui/material_ui.dart';
import '../../core/models/user_role.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme.dart';

/// Authentic Portrait CR80 Academic ID Card matching Web `AcademicIdCard.tsx`.
class UcAcademicIdCard extends StatelessWidget {
  final UserProfile user;
  final bool showFront;
  final String? validThroughOverride;
  final String? issueDateLabel;
  final String? expiryDateLabel;
  final VoidCallback? onAvatarTap;

  const UcAcademicIdCard({
    super.key,
    required this.user,
    this.showFront = true,
    this.validThroughOverride,
    this.issueDateLabel,
    this.expiryDateLabel,
    this.onAvatarTap,
  });

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'UC';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String? _extractRoll(String campusId) {
    final parts = campusId.split('-');
    if (parts.length >= 3 && RegExp(r'^\d+$').hasMatch(parts.last)) {
      return parts.last;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final institutionName = SupabaseService.instance.institutionName.isNotEmpty
        ? SupabaseService.instance.institutionName
        : 'UniCampus';
    final isStudent = user.role == UserRole.student;
    final academicId = user.campusId.isNotEmpty ? user.campusId : '—';
    final fullName = user.name.isNotEmpty ? user.name : 'Campus Member';
    final deptName = user.department.isNotEmpty
        ? user.department
        : (user.departmentCode ?? 'General');
    final semester = user.semesterName?.trim().isNotEmpty == true
        ? user.semesterName!.trim()
        : (isStudent ? 'Current Term' : (user.designation ?? 'Faculty Member'));
    final section = user.sectionName?.trim();
    final roll = isStudent ? _extractRoll(academicId) : null;
    final validity = validThroughOverride ?? '2026 – 2030';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 310),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(color: colors.line, width: 1.0),
            boxShadow: AppShadows.subtle(context),
          ),
          clipBehavior: Clip.antiAlias,
          child: showFront
              ? _buildFront(
                  context: context,
                  colors: colors,
                  institutionName: institutionName,
                  isStudent: isStudent,
                  fullName: fullName,
                  deptName: deptName,
                  academicId: academicId,
                  semester: semester,
                  section: section,
                  roll: roll,
                  validity: validity,
                )
              : _buildBack(
                  context: context,
                  colors: colors,
                  institutionName: institutionName,
                  isStudent: isStudent,
                  academicId: academicId,
                ),
        ),
      ),
    );
  }

  Widget _buildFront({
    required BuildContext context,
    required AppColors colors,
    required String institutionName,
    required bool isStudent,
    required String fullName,
    required String deptName,
    required String academicId,
    required String semester,
    required String? section,
    required String? roll,
    required String validity,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            // Top Institutional Brand Band + Lanyard Slot
            Container(
              width: double.infinity,
              color: colors.brand,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 6,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      borderRadius: AppRadius.roundedPill,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.school_outlined,
                        size: 16,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          institutionName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: AppRadius.roundedPill,
                    ),
                    child: Text(
                      isStudent
                          ? 'OFFICIAL STUDENT ID'
                          : 'OFFICIAL ${user.role.badgeLabel.toUpperCase()} ID',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Overlapping Circular Avatar
            Positioned(
              bottom: -36,
              child: GestureDetector(
                onTap: onAvatarTap,
                child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.surface, width: 4),
                  boxShadow: AppShadows.subtle(context),
                ),
                clipBehavior: Clip.antiAlias,
                child: user.avatarUrl.trim().isNotEmpty
                    ? Image.network(
                        user.avatarUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Center(
                          child: Text(
                            _initials(fullName),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: colors.brand,
                            ),
                          ),
                        ),
                      )
                    : Center(
                        child: Text(
                          _initials(fullName),
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: colors.brand,
                          ),
                        ),
                      ),
              ),
              ),
            ),
          ],
        ),

        // Identity Core & Metadata
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 44, 16, 16),
          child: Column(
            children: [
              Text(
                fullName,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                deptName,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.fgMuted,
                ),
              ),
              const SizedBox(height: 8),

              // ID / Roll No. Pill
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: AppRadius.roundedPill,
                  border: Border.all(
                    color: colors.brand.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isStudent ? 'ID / Roll No.' : 'Code',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: colors.fgMuted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        academicId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.monospace(
                          context,
                          color: colors.brand,
                        ).copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Structured Portrait Metadata Table
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: AppRadius.roundedMd,
                  border: Border.all(color: colors.line),
                ),
                child: Column(
                  children: [
                    _metaRow(
                      colors,
                      isStudent ? 'Class / Semester' : 'Designation',
                      semester,
                    ),
                    if (section != null && section.isNotEmpty) ...[
                      _divider(colors),
                      _metaRow(colors, 'Section', section),
                    ],
                    if (roll != null) ...[
                      _divider(colors),
                      _metaRow(colors, 'Roll', roll, mono: true),
                    ],
                    if (user.phone?.trim().isNotEmpty == true) ...[
                      _divider(colors),
                      _metaRow(
                        colors,
                        'Phone',
                        user.phone!.trim(),
                        leadingIcon: Icons.phone_outlined,
                      ),
                    ],
                    _divider(colors),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Icon(
                                  Icons.water_drop_outlined,
                                  size: 14,
                                  color: colors.danger,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Blood:',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    user.bloodGroup?.trim().isNotEmpty == true
                                        ? user.bloodGroup!.trim()
                                        : 'N/A',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.fg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.calendar_today_outlined,
                                size: 13,
                                color: colors.brand,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                validity,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.fg,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (user.emergencyPhone?.trim().isNotEmpty == true) ...[
                      _divider(colors),
                      _metaRow(
                        colors,
                        'Emergency',
                        user.emergencyPhone!.trim(),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Barcode & Registrar Verification Footer
              Container(
                padding: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.line)),
                ),
                child: Column(
                  children: [
                    SizedBox(
                      height: 28,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _BarcodePainter(
                          value: academicId,
                          color: colors.fg,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            academicId,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.monospace(
                              context,
                              color: colors.fgMuted,
                            ).copyWith(fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              size: 14,
                              color: colors.success,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Registrar Verified',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.success,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBack({
    required BuildContext context,
    required AppColors colors,
    required String institutionName,
    required bool isStudent,
    required String academicId,
  }) {
    final resolvedIssueDate = issueDateLabel ?? '12 Jan 2026';
    final resolvedExpiryDate =
        expiryDateLabel ?? (isStudent ? '31 Dec 2030' : 'Active Tenure');
    final emergency = user.emergencyPhone?.trim().isNotEmpty == true
        ? user.emergencyPhone!.trim()
        : (user.phone?.trim().isNotEmpty == true
            ? user.phone!.trim()
            : 'Not provided');
    final bloodGroup = user.bloodGroup?.trim().isNotEmpty == true
        ? user.bloodGroup!.trim()
        : 'N/A';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 10),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: AppRadius.roundedPill,
                  border: Border.all(color: colors.line),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                height: 28,
                width: double.infinity,
                color: colors.fg.withValues(alpha: 0.88),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Issue & Expiry Dates
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: AppRadius.roundedMd,
                  border: Border.all(color: colors.line),
                ),
                child: Column(
                  children: [
                    _metaRow(colors, 'Issue Date', resolvedIssueDate),
                    _divider(colors),
                    _metaRow(colors, 'Expiry Date', resolvedExpiryDate),
                    _divider(colors),
                    _metaRow(colors, 'Emergency', emergency),
                    _divider(colors),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Blood Group',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.fgMuted,
                            ),
                          ),
                          Text(
                            bloodGroup,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Lost / Stolen Return Notice
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.canvas,
                  borderRadius: AppRadius.roundedMd,
                  border: Border.all(color: colors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'LOST OR STOLEN NOTICE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'This card is the property of $institutionName and is non-transferable. If found, please return it to the Office of the Registrar or nearest Campus Security Desk.',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        color: colors.fgMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Campus Address & Registrar Contact
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      institutionName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Unified Academic & Campus Management System',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.3,
                        color: colors.fgMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Office of the Registrar · Academic Registry',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.fgMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Registrar Signature & Barcode
              Container(
                padding: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.line)),
                ),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Registrar',
                              style: TextStyle(
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w600,
                                color: colors.fg.withValues(alpha: 0.8),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              padding: const EdgeInsets.only(top: 2),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: colors.line),
                                ),
                              ),
                              child: Text(
                                'Authorized Registrar Signature',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: colors.fgMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          academicId,
                          style: AppTypography.monospace(
                            context,
                            color: colors.fgMuted,
                          ).copyWith(fontSize: 11),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 28,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _BarcodePainter(
                          value: 'REG-$academicId',
                          color: colors.fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _divider(AppColors colors) =>
      Divider(height: 1, thickness: 1, color: colors.line);

  Widget _metaRow(
    AppColors colors,
    String label,
    String value, {
    bool mono = false,
    IconData? leadingIcon,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leadingIcon != null) ...[
                Icon(leadingIcon, size: 13, color: colors.fgSubtle),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(fontSize: 12, color: colors.fgMuted),
              ),
            ],
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.fg,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarcodePainter extends CustomPainter {
  final String value;
  final Color color;

  _BarcodePainter({required this.value, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final seed = value.isEmpty ? 'UC-ID' : value;
    final paint = Paint()..style = PaintingStyle.fill;
    const barCount = 42;
    final step = size.width / barCount;

    for (var i = 0; i < barCount; i++) {
      final code = seed.codeUnitAt(i % seed.length);
      final isThick = (code + i * 7) % 3 == 0;
      final isGap = (code + i * 3) % 5 == 0;
      if (isGap && i > 2 && i < barCount - 3) continue;

      paint.color = color.withValues(alpha: isThick ? 0.90 : 0.60);
      final barWidth = isThick ? step * 0.68 : step * 0.40;
      canvas.drawRect(
        Rect.fromLTWH(i * step, 0, barWidth, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarcodePainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.color != color;
}
