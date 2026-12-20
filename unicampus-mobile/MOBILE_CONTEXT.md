# UniCampus Mobile — Screen Inventory, Architecture & Theme Context

> **Framework:** Flutter 3.50.3 • Dart 3.14.3 (`sdk: ^3.12.2`)  
> **Directives:** [`AGENTS.md`](./AGENTS.md) • **Master Router:** [`../AGENTS.md`](../AGENTS.md)

---

## 1. Architecture, Routing & Live Supabase Integration

- **Entry & Routes (`lib/main.dart`)**: Initializes `SupabaseService.initializeFromEnvironment()`, `await AppLocale.init()` (`AppLocale.localeNotifier`), `AppTheme.themeModeNotifier`, and `AuthController.instance.restoreSession()`. Named routes: `/`, `/splash`, `/splash-dark`, `/onboarding`, `/login`, `/register`, `/forgot-password`, `/reset-password`, `/guardian`, `/portal` (`AdaptivePortalShell`). Starts at `/portal` in Demo Mode or `/login` when Live Mode is unauthenticated.
- **Live Mode & Demo Fallback (`lib/src/core/services/supabase_service.dart`)**: Reads `--dart-define=SUPABASE_URL`, `--dart-define=SUPABASE_ANON_KEY` (or `SUPABASE_PUBLISHABLE_KEY`), and `--dart-define=UNICAMPUS_API_BASE_URL`. Persists sessions in `FlutterSecureStorage` (`sb_unicampus_session`), invokes RPCs (`get_campus_directory`, `submit_attendance_checkin`, `increment_material_download`, `generate_academic_id`), subscribes to Realtime (`notices`, `direct_messages`, `attendance_sessions`, `student_grades`), uploads via `FilePicker`, and falls back to offline Demo Mode when `--dart-define` keys are omitted.
- **Core Modules & Engines (`lib/src/core/`)**: `i18n.dart` (`AppLocale`), `models/{academic_programs,advising_engine,bd_calendar,grading_engine,mock_data,schema_normalizer,system_config,user_role}.dart`, `services/{push_notification_service,supabase_service}.dart`, `utils/external_link_helper.dart`.
- **Shell & Shared Primitives (`lib/src/widgets/`)**:
  - `shell/`: `AdaptivePortalShell` (5-tab `BottomNavBar` <600dp, compact/extended `NavigationRail` >=600dp, `maintenance_mode` lockdown for all non-`super_admin` roles, dept-scoped `pending_users` badge, category-routed push badges), `TopAppBar`, `MoreSheet` (Bento 2-col overflow + Demo role switcher + theme toggle).
  - `common/` & `brand_logo.dart`: `BrandLogo`, `UcAnimatedCounter`, `UcAvatar`, `UcBadge`, `UcButton`, `UcCard`, `UcChipBar`, `UcEmptyState`, `UcFormScreen` (`pushFormScreen` / `_FormDisposeHost`), `UcLoadingIndicator`, `UcSearchInput`, `UcSegmentedTabs`, `UcViewfinderScanner`.
- **Dependencies (`pubspec.yaml`)**: `supabase_flutter: ^2.18.3`, `flutter_secure_storage: ^11.2.0`, `flutter_dotenv: ^6.0.2`, `flutter_local_notifications: ^23.0.4`, `flutter_webrtc: ^1.7.0`, `mobile_scanner: ^7.5.0`, `qr_flutter: ^4.1.0`, `file_picker: ^13.4.1`, `url_launcher: ^6.3.3`, `material_ui: ^1.11.1`, `lottie: ^3.5.1`, `animations: ^3.0.0`, `google_fonts: ^8.2.1`, `cupertino_icons: ^1.0.8`.

---

## 2. Complete Screen Inventory (`50` `*_screen.dart` Files: `49` Feature Screens + `uc_form_screen.dart`)

### Common / Shared (`2` screens + `1` form scaffold)
| Screen / Utility | File Path | Key Features | Status |
|---|---|---|---|
| **Campus Search** | `lib/src/features/common/screens/campus_search_screen.dart` | Role & dept-scoped search across subjects, `isNoticeTargetedToUser` notices & directory | `[x]` |
| **Notifications** | `lib/src/features/common/screens/notifications_screen.dart` | `isNoticeTargetedToUser`-scoped alerts & push notification feed | `[x]` |
| **Form Scaffold** | `lib/src/widgets/common/uc_form_screen.dart` | `pushFormScreen` / `_FormDisposeHost` safe `TextEditingController` disposal | `[x]` |

### Public, Auth & Guardian (`7` screens)
| Screen | File Path | Key Features | Status |
|---|---|---|---|
| **Splash** | `lib/src/features/splash/splash_screen.dart` | Light/dark Lottie splash & auto-navigation | `[x]` |
| **Onboarding** | `lib/src/features/onboarding/onboarding_screen.dart` | 3-step PageView tour (`onboarding_illustrations.dart`) | `[x]` |
| **Login** | `lib/src/features/auth/login_screen.dart` | Live/Demo sign-in, validation, guardian/register links | `[x]` |
| **Register** | `lib/src/features/auth/register_screen.dart` | Multi-step Student/Faculty onboarding & program picker | `[x]` |
| **Forgot Password** | `lib/src/features/auth/forgot_password_screen.dart` | Email recovery request via `AuthController` | `[x]` |
| **Reset Password** | `lib/src/features/auth/reset_password_screen.dart` | Strength meter (`Weak`/`Good`/`Strong`) & confirm check | `[x]` |
| **Guardian Portal** | `lib/src/features/guardian/screens/guardian_portal_screen.dart` | >=10-digit phone lookup, sibling summary, absent alert ack | `[x]` |

### Student Portal (`15` screens)
| Screen | File Path | Key Features | Status |
|---|---|---|---|
| **Dashboard** | `lib/src/features/dashboard/screens/student_dashboard_screen.dart` | `LIVE NOW` class card, 2x2 KPIs, routine/notices/chat previews | `[x]` |
| **Routine** | `lib/src/features/student/screens/routine_screen.dart` | Day pills, Classes & Peer Circles modes, room/meeting links | `[x]` |
| **Progress** | `lib/src/features/student/screens/progress_screen.dart` | CGPA/BD GPA 5.00 gauge, credit progress, GPA simulator | `[x]` |
| **Notices** | `lib/src/features/student/screens/notices_screen.dart` | Category chips, search, live Realtime notice feed | `[x]` |
| **Notice Detail** | `lib/src/features/student/screens/notice_detail_screen.dart` | Circular reader with attachments & bookmark/share | `[x]` |
| **Materials** | `lib/src/features/student/screens/materials_screen.dart` | Course filter chips, slide/PDF viewer & download RPC | `[x]` |
| **Students Directory** | `lib/src/features/student/screens/students_screen.dart` | Peer cards, dept/batch search, presence & chat CTA | `[x]` |
| **Teachers Directory** | `lib/src/features/student/screens/teachers_screen.dart` | Faculty cards, office status pills, consultation sheet | `[x]` |
| **Profile & Digital ID** | `lib/src/features/student/screens/profile_screen.dart` | Academic ID QR/barcode card, edit sheet & dossier | `[x]` |
| **Settings** | `lib/src/features/student/screens/settings_screen.dart` | Theme mode, EN/বাংলা (`AppLocale`) toggle, persisted biometric lock, notifications & password | `[x]` |
| **Payments** | `lib/src/features/student/screens/student_payments_screen.dart` | Invoices, billing badge, Demo sandbox settlement (Live gated), receipt modal & hold status | `[x]` |
| **Advising** | `lib/src/features/student/screens/student_advising_screen.dart` | Course advising with `gpa_5` scale, live seat counts, clash, prereq, hold & credit limits | `[x]` |
| **Assignments** | `lib/src/features/student/screens/student_assignments_screen.dart` | Assignment list, `FilePicker` upload & grading status | `[x]` |
| **Exam Admit Card** | `lib/src/features/student/screens/exam_admit_card_screen.dart` | Dues & >=75% attendance (`Pending` on 0-session, `excused` counted, closed-mode confirm) | `[x]` |
| **ID Card Request** | `lib/src/features/student/screens/id_card_request_screen.dart` | New/replacement student ID request & Live tamper-resistant `payment_pending` enforcement | `[x]` |

### Unified Messaging (`2` screens)
| Screen | File Path | Key Features | Status |
|---|---|---|---|
| **Messages Hub** | `lib/src/features/messages/screens/messages_screen.dart` | Realtime `direct_messages`, online notes rail, unread badges | `[x]` |
| **Chat Thread** | `lib/src/features/messages/screens/chat_thread_screen.dart` | Direct chat stream, attachments & message composer | `[x]` |

### Teacher Portal (`10` screens)
| Screen | File Path | Key Features | Status |
|---|---|---|---|
| **Teacher Dashboard** | `lib/src/features/teacher/screens/teacher_dashboard_screen.dart` | Active lecture card, KPIs, inquiries & quick actions | `[x]` |
| **Attendance Hub** | `lib/src/features/teacher/screens/attendance_hub_screen.dart` | `QrImageView`, `MobileScanner`, scoped roster, `excused` preservation & `absent_alerts` | `[x]` |
| **Gradebook** | `lib/src/features/teacher/screens/gradebook_screen.dart` | `exam_term_id` selector, `academic_programs` scale, `resolveBdComponentLimits` & publish | `[x]` |
| **Teacher Routine** | `lib/src/features/teacher/screens/teacher_routine_screen.dart` | Weekly teaching schedule & classroom allocations | `[x]` |
| **Teacher Materials** | `lib/src/features/teacher/screens/teacher_materials_screen.dart` | `FilePicker` resource upload, edit & delete handlers | `[x]` |
| **Teacher Notices** | `lib/src/features/teacher/screens/teacher_notices_screen.dart` | Faculty broadcast composer & circular feed | `[x]` |
| **Teacher Advising** | `lib/src/features/teacher/screens/teacher_advising_screen.dart` | Student advising queue with `gpa_5`, live seat counts & missing-prereq approval block | `[x]` |
| **Teacher Assignments** | `lib/src/features/teacher/screens/teacher_assignments_screen.dart` | Assignment publisher & student submission grader | `[x]` |
| **Teacher Payroll** | `lib/src/features/teacher/screens/teacher_payroll_screen.dart` | Monthly salary slips, `teacher_wages` & payout preferences | `[x]` |
| **Teacher Profile** | `lib/src/features/teacher/screens/teacher_profile_screen.dart` | Faculty dossier, live availability & academic ID card | `[x]` |

### Admin Console (`13` screens)
| Screen | File Path | Key Features | Status |
|---|---|---|---|
| **Admin Dashboard** | `lib/src/features/admin/screens/admin_dashboard_screen.dart` | Executive KPIs, pending approvals triage & audit summary | `[x]` |
| **Admin Users** | `lib/src/features/admin/screens/admin_users_screen.dart` | Registration review (`AdminRegistrationReviewScreen` full dossier + signed-URL previews + reject w/ reason), `requestedFilterTab` deep-link, role/hold/suspend/delete | `[x]` |
| **Admin Departments** | `lib/src/features/admin/screens/admin_departments_screen.dart` | Department governance, HOD assignment & curriculum | `[x]` |
| **Admin Routine** | `lib/src/features/admin/screens/admin_routine_screen.dart` | Timetable allocator, conflict detector & swap approvals | `[x]` |
| **Admin Notices** | `lib/src/features/admin/screens/admin_notices_screen.dart` | Campus-wide broadcast notice publisher & CRUD | `[x]` |
| **Admin Finance** | `lib/src/features/admin/screens/admin_finance_screen.dart` | Tuition ledger, dues, waivers & faculty payroll | `[x]` |
| **Admin Analytics** | `lib/src/features/admin/screens/admin_analytics_screen.dart` | Campus attendance surveillance (`onTap` -> `AdminAttendanceLogsScreen`), dept metrics & audit timeline | `[x]` |
| **Admin Attendance Logs** | `lib/src/features/admin/screens/admin_attendance_logs_screen.dart` | Role-scoped subject-wise & chronological real `attendance_records` logs, student check-in history sheet | `[x]` |
| **Admin Programs** | `lib/src/features/admin/screens/admin_programs_screen.dart` | Super-admin Play–MSc tier toggles, presets & custom slugs | `[x]` |
| **Admin Results** | `lib/src/features/admin/screens/admin_results_screen.dart` | BD tabulation sheet, term selector & CSV export | `[x]` |
| **Admin Promotion** | `lib/src/features/admin/screens/admin_promotion_screen.dart` | Batch annual class promotion & merit list | `[x]` |
| **Admin Certificates** | `lib/src/features/admin/screens/admin_certificates_screen.dart` | TC/Testimonial/Bonafide issuer & Board Form Fill-Up | `[x]` |
| **Admin ID Cards** | `lib/src/features/admin/screens/admin_id_cards_screen.dart` | ID card request approvals & print queue | `[x]` |
| **Admin Settings** | `lib/src/features/admin/screens/admin_settings_screen.dart` | Branding, academic ID formats & maintenance toggle | `[x]` |

---

## 3. Theme & Design Tokens (`lib/src/core/theme.dart`)

```dart
class AppColors extends ThemeExtension<AppColors> {
  static const light = AppColors(
    canvas: Color(0xFFF5F5FA), surface: Color(0xFFFFFFFF), surface2: Color(0xFFF2F2F8),
    line: Color(0xFFE7E7F0), fg: Color(0xFF14141B), fgMuted: Color(0xFF6B6E80), fgSubtle: Color(0xFF9A9CAD),
    brand: Color(0xFF605BFF), brandHover: Color(0xFF4E49EB), brandSoft: Color(0xFFEFEEFF),
    success: Color(0xFF12A150), successSoft: Color(0xFFE7F7EE),
    warning: Color(0xFFB45309), warningSoft: Color(0xFFFEF3C7),
    danger: Color(0xFFE5484D), dangerSoft: Color(0xFFFEECEE),
  );
  static const dark = AppColors(
    canvas: Color(0xFF0B0B10), surface: Color(0xFF15151D), surface2: Color(0xFF1C1C26),
    line: Color(0xFF262630), fg: Color(0xFFEDEDF3), fgMuted: Color(0xFF9C9CAE), fgSubtle: Color(0xFF6E6E80),
    brand: Color(0xFF7C78FF), brandHover: Color(0xFF918EFF), brandSoft: Color(0x237C78FF),
    success: Color(0xFF34D399), successSoft: Color(0x2334D399),
    warning: Color(0xFFFBBF24), warningSoft: Color(0x23FBBF24),
    danger: Color(0xFFF87171), dangerSoft: Color(0x23F87171),
  );
}
```

---

## 4. Mobile Verification & Hygiene Baseline
- **Verified Disk Metrics:** `50` `*_screen.dart` files (`49` feature screens + `uc_form_screen.dart`), `258/258` non-E2E tests passing across `15` `test/*_test.dart` files (incl. `24/24` in `m5_admin_viewport_test.dart` at `320x568`/`640x360`) + `75/75` E2E tests across `8` `test/e2e/*_test.dart` files (`333` total tests), `0` `flutter analyze` issues, `0` empty `onPressed`/`onTap` callbacks, `0` `package:flutter/material.dart` imports (all use `package:material_ui/material_ui.dart`).
```bash
cd unicampus-mobile
flutter pub get
flutter analyze                                # Must report: No issues found!
flutter test test/*.dart                       # Offline unit/widget/viewport suite (15 files, 258/258)
flutter test test/e2e/                         # Opaque-box E2E suite (8 files, 75/75; note M6 label update on f9)
flutter test test/m5_admin_viewport_test.dart  # Admin/Portal viewport sweep (24/24)
# Optional Live Mode run:
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=... --dart-define=UNICAMPUS_API_BASE_URL=...
```
