import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Global EN / বাংলা (BN) localization state & structured dictionary.
///
/// Mirrors `unicampus-web` bilingual locale tokens (`'en'` | `'bn'`) and uses
/// `FlutterSecureStorage` with a headless `FLUTTER_TEST` guard matching
/// `AuthController` and `SupabaseService`.
class AppLocale {
  AppLocale._();

  static const String storageKey = 'uc_app_locale';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static final ValueNotifier<String> localeNotifier = ValueNotifier<String>('en');

  static String get current => localeNotifier.value;
  static bool get isBangla => current == 'bn';
  static String get displayName => isBangla ? 'বাংলা (BN)' : 'English (BD)';

  @visibleForTesting
  static Future<String?> Function(String key)? testStorageReadOverride;

  @visibleForTesting
  static Future<void> Function(String key, String value)?
      testStorageWriteOverride;

  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  static String normalize(String? raw) {
    final token = (raw ?? '').trim().toLowerCase();
    if (token == 'bn' ||
        token == 'bn_bd' ||
        token == 'bn-bd' ||
        token == 'বাংলা' ||
        token == 'bangla' ||
        token == 'bengali') {
      return 'bn';
    }
    return 'en';
  }

  static Future<void> init() async {
    String? stored;
    try {
      if (testStorageReadOverride != null) {
        stored = await testStorageReadOverride!(storageKey);
      } else if (!_isFlutterTest) {
        stored = await _storage.read(key: storageKey);
      }
    } catch (_) {
      stored = null;
    }
    if (stored != null && stored.trim().isNotEmpty) {
      localeNotifier.value = normalize(stored);
    }
  }

  static Future<void> setLocale(String locale) async {
    final next = normalize(locale);
    localeNotifier.value = next;
    try {
      if (testStorageWriteOverride != null) {
        await testStorageWriteOverride!(storageKey, next);
      } else if (!_isFlutterTest) {
        await _storage.write(key: storageKey, value: next);
      }
    } catch (_) {}
  }

  static String pick(String en, String bn, {String? localeOverride}) {
    final loc =
        localeOverride != null ? normalize(localeOverride) : current;
    return loc == 'bn' ? bn : en;
  }

  static String tr(
    String key, {
    String? localeOverride,
    Map<String, String>? params,
  }) {
    final loc =
        localeOverride != null ? normalize(localeOverride) : current;
    final entry = dictionary[key];
    var resolved = entry != null ? (entry[loc] ?? entry['en'] ?? key) : key;
    if (params != null && params.isNotEmpty) {
      params.forEach((k, v) {
        resolved = resolved.replaceAll('{$k}', v);
      });
    }
    return resolved;
  }

  @visibleForTesting
  static void resetForTesting() {
    localeNotifier.value = 'en';
    testStorageReadOverride = null;
    testStorageWriteOverride = null;
  }

  static const Map<String, Map<String, String>> dictionary = {
    // Navigation / Shell
    'nav.dashboard': {'en': 'Dashboard', 'bn': 'ড্যাশবোর্ড'},
    'nav.routine': {'en': 'Routine', 'bn': 'রুটিন'},
    'nav.progress': {'en': 'Progress', 'bn': 'অগ্রগতি'},
    'nav.notices': {'en': 'Notices', 'bn': 'নোটিশ'},
    'nav.more': {'en': 'More', 'bn': 'আরও'},
    'nav.attendance': {'en': 'Attendance', 'bn': 'উপস্থিতি'},
    'nav.grades': {'en': 'Grades', 'bn': 'গ্রেড'},
    'nav.users': {'en': 'Users', 'bn': 'ব্যবহারকারী'},
    'nav.finance': {'en': 'Finance', 'bn': 'অর্থ ও ফি'},
    'nav.advising': {'en': 'Advising', 'bn': 'অ্যাডভাইজিং'},
    'nav.messages': {'en': 'Messages', 'bn': 'বার্তা'},
    'nav.settings': {'en': 'Settings', 'bn': 'সেটিংস'},

    // Common UI Actions
    'common.save': {'en': 'Save', 'bn': 'সংরক্ষণ করুন'},
    'common.cancel': {'en': 'Cancel', 'bn': 'বাতিল করুন'},
    'common.search': {'en': 'Search', 'bn': 'খুঁজুন'},
    'common.loading': {'en': 'Loading...', 'bn': 'লোড হচ্ছে...'},
    'common.published': {'en': 'Published', 'bn': 'প্রকাশিত'},
    'common.draft': {'en': 'Draft', 'bn': 'খসড়া'},
    'common.all': {'en': 'All', 'bn': 'সব'},
    'common.close': {'en': 'Close', 'bn': 'বন্ধ করুন'},
    'common.submit': {'en': 'Submit', 'bn': 'জমা দিন'},
    'common.approve': {'en': 'Approve', 'bn': 'অনুমোদন করুন'},
    'common.reject': {'en': 'Reject', 'bn': 'প্রত্যাখ্যান করুন'},
    'common.refresh': {'en': 'Refresh', 'bn': 'রিফ্রেশ'},
    'common.retry': {'en': 'Retry', 'bn': 'পুনরায় চেষ্টা করুন'},
    'common.confirm': {'en': 'Confirm', 'bn': 'নিশ্চিত করুন'},
    'common.edit': {'en': 'Edit', 'bn': 'সম্পাদনা'},
    'common.delete': {'en': 'Delete', 'bn': 'মুছুন'},

    // Settings & Maintenance
    'settings.title': {'en': 'Settings', 'bn': 'সেটিংস'},
    'settings.language': {'en': 'Language & Regional', 'bn': 'ভাষা ও অঞ্চল'},
    'settings.theme': {'en': 'Appearance & Theme', 'bn': 'থিম ও চেহারা'},
    'settings.maintenanceActive': {
      'en': 'Portal Under Scheduled Maintenance',
      'bn': 'পোর্টাল নির্ধারিত রক্ষণাবেক্ষণাধীন রয়েছে',
    },
    'settings.maintenanceReason': {
      'en': 'System maintenance is in progress. Please check back shortly.',
      'bn': 'সিস্টেম রক্ষণাবেক্ষণ চলছে। অনুগ্রহ করে কিছুক্ষণ পর আবার চেষ্টা করুন।',
    },
    'settings.biometric': {'en': 'Biometric Lock', 'bn': 'বায়োমেট্রিক লক'},
    'settings.notifications': {'en': 'Notifications', 'bn': 'বিজ্ঞপ্তি'},
    'settings.signOut': {'en': 'Sign Out', 'bn': 'সাইন আউট'},

    // BD Academic Terminology
    'bd.class': {'en': 'Class', 'bn': 'শ্রেণি'},
    'bd.year': {'en': 'Year', 'bn': 'বর্ষ'},
    'bd.semester': {'en': 'Semester', 'bn': 'সেমিস্টার'},
    'bd.subject': {'en': 'Subject', 'bn': 'বিষয়'},
    'bd.course': {'en': 'Course', 'bn': 'কোর্স'},
    'bd.rollNo': {'en': 'Roll No.', 'bn': 'রোল নম্বর'},
    'bd.studentId': {'en': 'Student ID', 'bn': 'শিক্ষার্থী আইডি'},
    'bd.gpa': {'en': 'GPA', 'bn': 'জিপিএ'},
    'bd.cgpa': {'en': 'CGPA', 'bn': 'সিজিপিএ'},
    'bd.admitCard': {'en': 'Admit Card', 'bn': 'প্রবেশপত্র'},
    'bd.fees': {'en': 'Tuition & Fees', 'bn': 'বেতন ও ফি'},
    'bd.guardian': {'en': 'Guardian Portal', 'bn': 'অভিভাবক পোর্টাল'},
    'bd.weeklyHolidays': {
      'en': 'Weekly Holidays',
      'bn': 'সাপ্তাহিক ছুটি',
    },
    'bd.absentAlert': {
      'en': 'Absent Alert',
      'bn': 'অনুপস্থিতি সতর্কতা',
    },
    'bd.boardRoll': {'en': 'Board Roll', 'bn': 'বোর্ড রোল'},
    'bd.regNo': {'en': 'Registration No.', 'bn': 'রেজিস্ট্রেশন নম্বর'},
  };
}
