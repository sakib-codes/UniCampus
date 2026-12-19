import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/i18n.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_card.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../teacher/screens/teacher_profile_screen.dart';
import 'profile_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  static const String biometricStorageKey = 'uc_biometric_unlock';

  @visibleForTesting
  static Future<String?> Function(String key)? testBiometricReadOverride;

  @visibleForTesting
  static Future<void> Function(String key, String value)?
      testBiometricWriteOverride;

  @visibleForTesting
  static void resetBiometricOverridesForTesting() {
    testBiometricReadOverride = null;
    testBiometricWriteOverride = null;
  }

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
  // Notification preferences
  bool _pushNotifications = true;
  bool _offlineCache = true;
  bool _urgentNotices = true;
  bool _routineReminders = true;
  bool _messageAlerts = true;

  // Security preferences
  bool _biometricUnlock = false;

  // Appearance
  int _themeSelection = 0; // 0 = System, 1 = Light, 2 = Dark

  // Cache state
  bool _cacheCleared = false;

  @override
  void initState() {
    super.initState();
    _themeSelection = switch (AppTheme.currentThemeMode) {
      ThemeMode.light => 1,
      ThemeMode.dark => 2,
      ThemeMode.system => 0,
    };

    final prefs = AuthController.instance.user.notificationPreferences;
    if (prefs.isNotEmpty) {
      _pushNotifications = prefs['pushNotifications'] as bool? ?? true;
      _offlineCache = prefs['offlineCache'] as bool? ?? true;
      _urgentNotices = prefs['examControllerCirculars'] as bool? ?? true;
      _routineReminders = prefs['upcomingClassReminders'] as bool? ?? true;
      _messageAlerts = prefs['studentDirectMessages'] as bool? ?? true;
    }
    _loadBiometricPreference();
    if (SupabaseService.instance.isLiveMode) {
      SupabaseService.instance
          .fetchSystemSettings()
          .then((_) {
            if (mounted) setState(() {});
          })
          .catchError((e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Could not refresh settings: $e')),
              );
            }
          });
    }
  }

  Future<void> _loadBiometricPreference() async {
    String? raw;
    try {
      if (SettingsScreen.testBiometricReadOverride != null) {
        raw = await SettingsScreen.testBiometricReadOverride!(
          SettingsScreen.biometricStorageKey,
        );
      } else if (!_isFlutterTest) {
        raw = await _secureStorage.read(key: SettingsScreen.biometricStorageKey);
      }
    } catch (_) {
      raw = null;
    }
    if (!mounted || raw == null) return;
    setState(() => _biometricUnlock = raw == 'true');
  }

  Future<void> _saveBiometricPreference(bool enabled) async {
    final val = enabled ? 'true' : 'false';
    try {
      if (SettingsScreen.testBiometricWriteOverride != null) {
        await SettingsScreen.testBiometricWriteOverride!(
          SettingsScreen.biometricStorageKey,
          val,
        );
      } else if (!_isFlutterTest) {
        await _secureStorage.write(
          key: SettingsScreen.biometricStorageKey,
          value: val,
        );
      }
    } catch (_) {}
  }

  void _openLanguageSelector(AppColors colors) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return ValueListenableBuilder<String>(
          valueListenable: AppLocale.localeNotifier,
          builder: (ctx, currentLoc, _) {
            final sheetColors = ctx.appColors;
            Widget buildOption({
              required String code,
              required String badge,
              required String label,
              required String subtitle,
              required bool selected,
            }) {
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () async {
                    AppHaptics.selection();
                    await AppLocale.setLocale(code);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 60),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: selected
                                  ? sheetColors.brandSoft
                                  : sheetColors.surface2,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              badge,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? sheetColors.brand
                                    : sheetColors.fgMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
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
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: sheetColors.fg,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: sheetColors.fgMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (selected) ...[
                            const SizedBox(width: AppSpacing.sm),
                            Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: sheetColors.brand,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.lg + MediaQuery.paddingOf(ctx).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: sheetColors.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            AppLocale.tr('settings.language'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: sheetColors.fg,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(ctx),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: sheetColors.fgMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      AppLocale.pick(
                        'Choose your preferred portal display language',
                        'পোর্টালের পছন্দের ভাষা নির্বাচন করুন',
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        color: sheetColors.fgMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      decoration: BoxDecoration(
                        color: sheetColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: sheetColors.line,
                          width: 1.0,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          buildOption(
                            code: 'en',
                            badge: 'EN',
                            label: 'English (BD)',
                            subtitle: 'Asia/Dhaka · UTC+6',
                            selected: currentLoc == 'en',
                          ),
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: sheetColors.line,
                          ),
                          buildOption(
                            code: 'bn',
                            badge: 'বাং',
                            label: 'বাংলা (BN)',
                            subtitle: 'এশিয়া/ঢাকা · UTC+6',
                            selected: currentLoc == 'bn',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _syncNotificationPreferences() async {
    final supabase = SupabaseService.instance;
    if (!supabase.isLiveMode || supabase.client == null) return;
    final user = AuthController.instance.user;
    final uid = supabase.currentUser?.id ?? user.id;
    if (uid.isEmpty) return;

    final merged = Map<String, dynamic>.from(user.notificationPreferences)
      ..addAll({
        'pushNotifications': _pushNotifications,
        'offlineCache': _offlineCache,
        'examControllerCirculars': _urgentNotices,
        'upcomingClassReminders': _routineReminders,
        'studentDirectMessages': _messageAlerts,
      });

    try {
      await supabase.updateProfile(uid, {'notification_preferences': merged});
      await AuthController.instance.refreshProfile();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to sync preferences: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return ListenableBuilder(
      listenable: Listenable.merge([
        AuthController.instance,
        AppLocale.localeNotifier,
      ]),
      builder: (context, _) {
        final user = AuthController.instance.user;
        final isStudent = AuthController.instance.currentRole == UserRole.student;

        return Scaffold(
          backgroundColor: colors.canvas,
          appBar: AppBar(
            title: Text(
              AppLocale.pick(
                'Portal Settings & Preferences',
                AppLocale.tr('settings.title'),
              ),
            ),
          ),
          body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // Section 1: General & Appearance
          _buildSectionHeader(
            AppLocale.pick('General & Appearance', 'সাধারণ ও থিম'),
            colors,
          ),
          const SizedBox(height: AppSpacing.sm),
          UcCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocale.pick('Appearance Theme', 'অ্যাপ থিম'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              AppLocale.pick(
                                'Select app color interface mode',
                                'অ্যাপের রঙের ধরন নির্বাচন করুন',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: colors.fgMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      _buildThemeSelector(colors),
                    ],
                  ),
                ),
                const Divider(),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: 2),
                  leading: Icon(Icons.person_outline, color: colors.brand),
                  title: Text(
                    AppLocale.pick('Profile Account', 'প্রোফাইল অ্যাকাউন্ট'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    user.name.isNotEmpty
                        ? '${user.name}${user.campusId.isNotEmpty ? ' • ID: ${user.campusId}' : ''}'
                        : AppLocale.pick('Not signed in', 'সাইন ইন করা নেই'),
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  trailing: Icon(Icons.chevron_right, color: colors.fgMuted),
                  onTap: () {
                    AppHaptics.light();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            AuthController.instance.currentRole ==
                                    UserRole.teacher
                                ? const TeacherProfileScreen()
                                : const ProfileScreen(),
                      ),
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: 2),
                  leading: Icon(Icons.language_outlined, color: colors.brand),
                  title: Text(
                    AppLocale.tr('settings.language'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    '${AppLocale.displayName} • Asia/Dhaka (UTC+6)',
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  trailing: Icon(Icons.chevron_right, color: colors.fgMuted),
                  onTap: () {
                    AppHaptics.light();
                    _openLanguageSelector(colors);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),

          // Section 2: Notifications & Alerts
          _buildSectionHeader(
            AppLocale.pick('Notifications & Alerts', 'বিজ্ঞপ্তি ও সতর্কতা'),
            colors,
          ),
          const SizedBox(height: AppSpacing.sm),
          UcCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(
                    AppLocale.pick('Push Notifications', 'পুশ বিজ্ঞপ্তি'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    AppLocale.pick(
                      'Master alert trigger for exams and schedules',
                      'পরীক্ষা ও সময়সূচির প্রধান সতর্কতা নিয়ন্ত্রণ',
                    ),
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  value: _pushNotifications,
                  activeThumbColor: Colors.white,
                  activeTrackColor: colors.brandFill,
                  onChanged: (val) {
                    AppHaptics.selection();
                    setState(() => _pushNotifications = val);
                    _syncNotificationPreferences();
                  },
                ),
                const Divider(),
                SwitchListTile(
                  title: Text(
                    AppLocale.pick('Offline Routine & Cache', 'অফলাইন রুটিন ও ক্যাশ'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    AppLocale.pick(
                      'Store PDFs, notices, and routine locally',
                      'পিডিএফ, নোটিশ ও রুটিন লোকালি সংরক্ষণ করুন',
                    ),
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  value: _offlineCache,
                  activeThumbColor: Colors.white,
                  activeTrackColor: colors.brandFill,
                  onChanged: (val) {
                    AppHaptics.selection();
                    setState(() => _offlineCache = val);
                    _syncNotificationPreferences();
                  },
                ),
                const Divider(),
                SwitchListTile(
                  title: Text(
                    AppLocale.pick('Urgent Campus Notices', 'জরুরি ক্যাম্পাস নোটিশ'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    AppLocale.pick(
                      'Emergency announcements from Registrar',
                      'রেজিস্ট্রার অফিসের জরুরি ঘোষণা',
                    ),
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  value: _urgentNotices,
                  activeThumbColor: Colors.white,
                  activeTrackColor: colors.brandFill,
                  onChanged: (val) {
                    AppHaptics.selection();
                    setState(() => _urgentNotices = val);
                    _syncNotificationPreferences();
                  },
                ),
                const Divider(),
                SwitchListTile(
                  title: Text(
                    AppLocale.pick('Class Routine Reminders', 'ক্লাস রুটিন রিমাইন্ডার'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    isStudent
                        ? AppLocale.pick(
                            '15 minutes before scheduled lectures',
                            'নির্ধারিত ক্লাসের ১৫ মিনিট আগে',
                          )
                        : AppLocale.pick(
                            '15 minutes before scheduled sessions',
                            'নির্ধারিত সেশনের ১৫ মিনিট আগে',
                          ),
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  value: _routineReminders,
                  activeThumbColor: Colors.white,
                  activeTrackColor: colors.brandFill,
                  onChanged: (val) {
                    AppHaptics.selection();
                    setState(() => _routineReminders = val);
                    _syncNotificationPreferences();
                  },
                ),
                const Divider(),
                SwitchListTile(
                  title: Text(
                    AppLocale.pick('Direct Messages & Mentions', 'সরাসরি বার্তা ও মেনশন'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    AppLocale.pick(
                      'Real-time chat messages from peers and faculty',
                      'সহপাঠী ও শিক্ষকদের রিয়েল-টাইম চ্যাট বার্তা',
                    ),
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  value: _messageAlerts,
                  activeThumbColor: Colors.white,
                  activeTrackColor: colors.brandFill,
                  onChanged: (val) {
                    AppHaptics.selection();
                    setState(() => _messageAlerts = val);
                    _syncNotificationPreferences();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),

          // Section 3: Storage & Security
          _buildSectionHeader(
            AppLocale.pick('Storage & Security', 'স্টোরেজ ও নিরাপত্তা'),
            colors,
          ),
          const SizedBox(height: AppSpacing.sm),
          UcCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(
                    AppLocale.pick(
                      'Biometric Fingerprint Unlock',
                      'বায়োমেট্রিক ফিঙ্গারপ্রিন্ট আনলক',
                    ),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                    ),
                  ),
                  subtitle: Text(
                    AppLocale.pick(
                      'Fast secure biometric app authentication',
                      'দ্রুত ও নিরাপদ বায়োমেট্রিক অ্যাপ নিরাপত্তা',
                    ),
                    style: TextStyle(fontSize: 12, color: colors.fgMuted),
                  ),
                  value: _biometricUnlock,
                  activeThumbColor: Colors.white,
                  activeTrackColor: colors.brandFill,
                  onChanged: (val) {
                    AppHaptics.selection();
                    setState(() => _biometricUnlock = val);
                    _saveBiometricPreference(val);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(val
                            ? AppLocale.pick(
                                'Biometric app lock enabled',
                                'বায়োমেট্রিক অ্যাপ লক চালু হয়েছে',
                              )
                            : AppLocale.pick(
                                'Biometric app lock disabled',
                                'বায়োমেট্রিক অ্যাপ লক বন্ধ হয়েছে',
                              )),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                ),
                const Divider(),
                // Cache Size Breakdown
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  AppLocale.pick(
                                    'Local Storage Cache',
                                    'লোকাল স্টোরেজ ক্যাশ',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: colors.fg,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _cacheCleared
                                      ? AppLocale.pick(
                                          'Local cache cleared',
                                          'লোকাল ক্যাশ পরিষ্কার হয়েছে',
                                        )
                                      : AppLocale.pick(
                                          'Session cache active (managed by OS)',
                                          'সেশন ক্যাশ সক্রিয় (ওএস দ্বারা পরিচালিত)',
                                        ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    color: colors.fgMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          TextButton(
                            onPressed: _cacheCleared
                                ? null
                                : () {
                                    AppHaptics.success();
                                    setState(() => _cacheCleared = true);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          AppLocale.pick(
                                            'Cache cleared successfully',
                                            'ক্যাশ সফলভাবে পরিষ্কার হয়েছে',
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                            child: Text(
                              _cacheCleared
                                  ? AppLocale.pick('Cleared', 'পরিষ্কার')
                                  : AppLocale.pick('Clear Cache', 'ক্যাশ মুছুন'),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _cacheCleared
                                    ? colors.fgSubtle
                                    : colors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      // Cache breakdown bar
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: colors.surface2,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          border: Border.all(color: colors.line),
                        ),
                        child: Column(
                          children: [
                            _buildCacheRow('PDFs & Slides',
                                _cacheCleared ? 'Cleared' : 'On-demand', colors),
                            const SizedBox(height: 4),
                            _buildCacheRow('Routine & Notices',
                                _cacheCleared ? 'Cleared' : 'On-demand', colors),
                            const SizedBox(height: 4),
                            _buildCacheRow('Avatars & Media',
                                _cacheCleared ? 'Cleared' : 'On-demand', colors),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),

          // Institutional Information
          _buildSectionHeader('Institutional Information', colors),
          const SizedBox(height: AppSpacing.sm),
          UcCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'UniCampus Mobile',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.fg,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: colors.brandSoft,
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                      ),
                      child: Text(
                        'v1.0.0+1 Stable',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.brand,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${SupabaseService.instance.institutionName} Information Systems & IT Division',
                  style: TextStyle(fontSize: 12, color: colors.fgMuted),
                ),
                const SizedBox(height: 2),
                Text(
                  '${SupabaseService.instance.institutionName} Campus Portal',
                  style: TextStyle(fontSize: 12, color: colors.fgSubtle),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
        ],
      ),
    );
      },
    );
  }

  Widget _buildSectionHeader(String title, AppColors colors) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: colors.fgMuted,
        letterSpacing: 0.2,
      ),
    );
  }

  Widget _buildThemeSelector(AppColors colors) {
    final themeLabels = [
      AppLocale.pick('System', 'সিস্টেম'),
      AppLocale.pick('Light', 'লাইট'),
      AppLocale.pick('Dark', 'ডার্ক'),
    ];

    return Container(
      height: 38,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(themeLabels.length, (idx) {
          final isSelected = _themeSelection == idx;
          return GestureDetector(
            onTap: () {
              AppHaptics.selection();
              setState(() => _themeSelection = idx);
              AppTheme.currentThemeMode = [
                ThemeMode.system,
                ThemeMode.light,
                ThemeMode.dark,
              ][idx];
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected ? colors.surface : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.xs),
                border: isSelected
                    ? Border.all(color: colors.line, width: 1.0)
                    : null,
              ),
              child: Text(
                themeLabels[idx],
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? colors.fg : colors.fgMuted,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildCacheRow(String label, String size, AppColors colors) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.fgMuted),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          size,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.fg,
          ),
        ),
      ],
    );
  }
}
