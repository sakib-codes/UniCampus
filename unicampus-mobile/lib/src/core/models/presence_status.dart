import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import 'user_role.dart';

/// Microsoft Teams–style availability presence persisted in
/// `public.profiles.availability_status`.
enum PresenceStatus {
  active,
  inOffice,
  inClassroom,
  away,
  doNotDisturb,
  offline;

  String toDbValue() => switch (this) {
        PresenceStatus.active => 'Active',
        PresenceStatus.inOffice => 'In Office',
        PresenceStatus.inClassroom => 'In Classroom',
        PresenceStatus.away => 'Away',
        PresenceStatus.doNotDisturb => 'Do Not Disturb',
        PresenceStatus.offline => 'Offline',
      };

  static List<PresenceStatus> optionsForRole(UserRole role) => switch (role) {
        UserRole.student => const [
            PresenceStatus.active,
            PresenceStatus.inClassroom,
            PresenceStatus.away,
            PresenceStatus.doNotDisturb,
            PresenceStatus.offline,
          ],
        UserRole.teacher => const [
            PresenceStatus.active,
            PresenceStatus.inOffice,
            PresenceStatus.inClassroom,
            PresenceStatus.away,
            PresenceStatus.doNotDisturb,
            PresenceStatus.offline,
          ],
        UserRole.admin => const [
            PresenceStatus.active,
            PresenceStatus.inOffice,
            PresenceStatus.away,
            PresenceStatus.doNotDisturb,
            PresenceStatus.offline,
          ],
      };

  static PresenceStatus fromRaw(String? raw, {UserRole? role}) {
    final normalized = (raw ?? '').trim().toLowerCase();
    PresenceStatus status = PresenceStatus.active;
    if (normalized.isEmpty ||
        normalized == 'active' ||
        normalized == 'online' ||
        normalized == 'available') {
      status = PresenceStatus.active;
    } else if (normalized == 'in office' ||
        normalized == 'in_office' ||
        normalized == 'office') {
      status = PresenceStatus.inOffice;
    } else if (normalized == 'in classroom' ||
        normalized == 'in_classroom' ||
        normalized == 'in class' ||
        normalized == 'classroom') {
      status = PresenceStatus.inClassroom;
    } else if (normalized == 'away' ||
        normalized == 'advising' ||
        normalized == 'busy') {
      status = PresenceStatus.away;
    } else if (normalized == 'do not disturb' ||
        normalized == 'do_not_disturb' ||
        normalized == 'dnd') {
      status = PresenceStatus.doNotDisturb;
    } else if (normalized == 'offline' || normalized == 'invisible') {
      status = PresenceStatus.offline;
    }

    // Legacy DB default is 'In Office'; keep student & admin statuses logical.
    if (role == UserRole.student && status == PresenceStatus.inOffice) {
      return PresenceStatus.active;
    }
    if (role == UserRole.admin && status == PresenceStatus.inClassroom) {
      return PresenceStatus.inOffice;
    }
    return status;
  }

  /// Resolves a peer's effective presence by combining Supabase Realtime socket
  /// presence with their manual `availability_status`. Disconnected users MUST
  /// appear [PresenceStatus.offline] rather than falling back to the legacy
  /// Postgres default `'In Office'` / `'Active'`.
  static PresenceStatus resolveEffective({
    required String? rawStatus,
    UserRole? role,
    required bool isRealtimeOnline,
  }) {
    if (!isRealtimeOnline) return PresenceStatus.offline;
    return fromRaw(rawStatus, role: role);
  }

  String get label => switch (this) {
        PresenceStatus.active => AppLocale.pick('Active', 'সক্রিয়'),
        PresenceStatus.inOffice => AppLocale.pick('In Office', 'অফিসে আছেন'),
        PresenceStatus.inClassroom =>
          AppLocale.pick('In Classroom', 'ক্লাসরুমে আছেন'),
        PresenceStatus.away => AppLocale.pick('Away', 'বাইরে আছেন'),
        PresenceStatus.doNotDisturb =>
          AppLocale.pick('Do Not Disturb', 'বিরক্ত করবেন না'),
        PresenceStatus.offline => AppLocale.pick('Offline', 'অফলাইন'),
      };

  String get description => switch (this) {
        PresenceStatus.active => AppLocale.pick(
            'Available for messages and calls',
            'মেসেজ ও কলের জন্য প্রস্তুত',
          ),
        PresenceStatus.inOffice => AppLocale.pick(
            'Working on campus and reachable',
            'ক্যাম্পাসে আছেন ও যোগাযোগযোগ্য',
          ),
        PresenceStatus.inClassroom => AppLocale.pick(
            'Currently in a lecture or lab session',
            'বর্তমানে ক্লাস বা ল্যাবে আছেন',
          ),
        PresenceStatus.away => AppLocale.pick(
            'Temporarily stepped away from desk',
            'সাময়িকভাবে বাইরে আছেন',
          ),
        PresenceStatus.doNotDisturb => AppLocale.pick(
            'Silences notifications and incoming calls',
            'বিজ্ঞপ্তি ও ইনকামিং কল বন্ধ থাকবে',
          ),
        PresenceStatus.offline => AppLocale.pick(
            'Appear offline to campus members',
            'অন্যদের কাছে অফলাইন দেখাবে',
          ),
      };

  bool get isDnd => this == PresenceStatus.doNotDisturb;

  bool get isOnline =>
      this == PresenceStatus.active ||
      this == PresenceStatus.inOffice ||
      this == PresenceStatus.inClassroom;

  Color dotColor(AppColors colors) => switch (this) {
        PresenceStatus.active => colors.success,
        PresenceStatus.inOffice => colors.brand,
        PresenceStatus.inClassroom => const Color(0xFF0284C7),
        PresenceStatus.away => colors.warning,
        PresenceStatus.doNotDisturb => colors.danger,
        PresenceStatus.offline => colors.fgSubtle,
      };
}

/// Compact Teams-style presence dot with a crisp ring and DND minus bar.
class PresenceDot extends StatelessWidget {
  final PresenceStatus status;
  final double size;
  final Color? borderColor;
  final double borderWidth;

  const PresenceDot({
    super.key,
    required this.status,
    this.size = 11,
    this.borderColor,
    this.borderWidth = 2,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final color = status.dotColor(colors);
    final isOffline = status == PresenceStatus.offline;
    final isDnd = status == PresenceStatus.doNotDisturb;

    return Container(
      width: size + borderWidth * 2,
      height: size + borderWidth * 2,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: borderColor ?? colors.surface,
        shape: BoxShape.circle,
      ),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isOffline ? (borderColor ?? colors.surface) : color,
          shape: BoxShape.circle,
          border: isOffline
              ? Border.all(color: colors.fgSubtle, width: 1.8)
              : null,
        ),
        child: isDnd
            ? Container(
                width: (size * 0.56).clamp(4.0, 8.0),
                height: 1.8,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(1),
                ),
              )
            : null,
      ),
    );
  }
}
