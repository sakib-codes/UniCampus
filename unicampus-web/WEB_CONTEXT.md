# UniCampus Web — Route, Component & Architecture Context

> **Framework:** Next.js 16.4.6 (App Router) • React 19.2.8 • Tailwind CSS v4 • TypeScript 5  
> **Directives:** [`AGENTS.md`](./AGENTS.md) • **Master Router:** [`../AGENTS.md`](../AGENTS.md)

---

## 1. Route Inventory & Access Matrix (47 Pages + 18 APIs)

### Student, Public & Auth Routes (23 `page.tsx`)
| Route | Component File | Description & Key Features | Gate / Layout |
|---|---|---|---|
| `/` & `/splash` | `src/app/page.tsx`, `src/app/splash/page.tsx` | Landing page & animated database sync splash with `<CampusLottie />` | Full-screen (No Sidebar) |
| `/login` | `src/app/login/page.tsx` | Email/password & Google OAuth sign-in, role switcher; Microsoft 365 SSO gated in Live Mode | Standalone Shell |
| `/register` | `src/app/register/page.tsx` | Progressive BD Student/Faculty wizard, OTP, admission payment proof, status & re-apply | Standalone Shell |
| `/forgot-password` | `src/app/forgot-password/page.tsx` | Live Supabase Auth recovery (`resetPasswordForEmail`, `verifyOtp`, `updateUser`) | Standalone Shell |
| `/auth/callback` | `src/app/auth/callback/page.tsx` | OAuth callback handoff to portal or Google new-user registration | Standalone Shell |
| `/guardian` | `src/app/guardian/page.tsx` | Rate-limited public Parent/Guardian lookup, sibling switcher & absent alert ack | Standalone Shell |
| `/student` | `src/app/student/page.tsx` | Redirects to `/dashboard` | Redirect |
| `/dashboard` | `src/app/dashboard/page.tsx` | Live lecture hero, timetable, pinned notice, academic/financial hold banners | `AppShell` (Student) |
| `/dashboard/progress` | `src/app/dashboard/progress/page.tsx` | Live CGPA/BD GPA 5.00 radial gauge, credit audit, SGPA spline, GPA simulator | `AppShell` (Student) |
| `/profile` | `src/app/profile/page.tsx` | Student dossier, `AcademicIdCard`, `ExamAdmitCardModal`, `student_affiliations`, edit modal | `AppShell` (Student) |
| `/routine` | `src/app/routine/page.tsx` | Dual-view timetable, `meeting_url` links (materials fallback), `.ics` export, `SectionSwapRequestsPanel` | `AppShell` (Student) |
| `/notices` & `/notices/[id]` | `src/app/notices/page.tsx`, `src/app/notices/[id]/page.tsx` | Full-bleed 2-pane circular studio & detail reader with live attachments and bookmarks | `AppShell` (Student) |
| `/students` | `src/app/students/page.tsx` | Live student directory with batch/department filters, peer dossier modal & invite | `AppShell` (Student / Faculty) |
| `/teachers` & `/teachers/[id]` | `src/app/teachers/page.tsx`, `src/app/teachers/[id]/page.tsx` | Live faculty directory, office availability pills, consultation hours & courses taught | `AppShell` (Student / Faculty) |
| `/materials` | `src/app/materials/page.tsx` | Course materials vault with live download counter, preview modal & `.TXT` index export | `AppShell` (Student) |
| `/messages` | `src/app/messages/page.tsx` | Realtime `direct_messages` hub (reactions/pins; `ActiveCallModal` gated via `callsEnabled={isDemoMode}`) | `AppShell` (Student / Faculty) |
| `/payments` | `src/app/payments/page.tsx` | Live `student_invoices` & `payments` reconciliation, bKash/SSLCommerz/sandbox modals, receipts | `AppShell` (Student) |
| `/advising` | `src/app/advising/page.tsx` | Open/Closed/Hybrid advising studio, clash/prereq/hold checks & per-credit billing sync | `AppShell` (Student) |
| `/assignments` | `src/app/assignments/page.tsx` | Course assignment submission portal backed by `assignment-submissions` storage | `AppShell` (Student) |
| `/settings` | `src/app/settings/page.tsx` | Profile prefs, `notification_preferences`, real `supabase.auth.mfa` TOTP, sessions & password | `AppShell` (Student / Faculty) |

### Admin Console Routes (`src/app/admin/*` — 13 `page.tsx`)
| Route | Component File | Description & Key Features | Gate / Layout |
|---|---|---|---|
| `/admin` | `src/app/admin/page.tsx` | Redirects to `/admin/dashboard` | `AdminRoleGate` |
| `/admin/dashboard` | `src/app/admin/dashboard/page.tsx` | Executive KPIs, pending approvals, at-risk attendance alerts, audit log, notice composer | `AdminRoleGate` |
| `/admin/users` | `src/app/admin/users/page.tsx` | Registration dossier review, approve/reject/suspend/delete, CSV import, ID print queue | `AdminRoleGate` |
| `/admin/notices` | `src/app/admin/notices/page.tsx` | Noticeboard CRUD, dept scoping, audience targeting, pinned toggle & attachments | `AdminRoleGate` |
| `/admin/routine` | `src/app/admin/routine/page.tsx` | 7-day timetable builder, `meeting_url`, conflict detection & `section_swap_requests` approval | `AdminRoleGate` |
| `/admin/departments` | `src/app/admin/departments/page.tsx` | Play–MSc curriculum CRUD, Open/Closed credit toggles, HOD assignment, sections manager | `AdminRoleGate` |
| `/admin/programs` | `src/app/admin/programs/page.tsx` | Modular Academic Programs ON/OFF, 6 institution presets, NCTB starter seeding | `SuperAdminGate` |
| `/admin/finance` | `src/app/admin/finance/page.tsx` | 5-tab finance hub, monthly batch fee/waivers, payroll vouchers & Live Mode gateway/IPN gate | `AdminRoleGate` |
| `/admin/results` | `src/app/admin/results/page.tsx` | BD Tabulation Sheet & Bilingual English/Bangla Report Card studio | `AdminRoleGate` |
| `/admin/promotion` | `src/app/admin/promotion/page.tsx` | Annual class promotion & merit roll generator | `AdminRoleGate` |
| `/admin/certificates` | `src/app/admin/certificates/page.tsx` | Bilingual TC/Testimonial/Bonafide issuer & SSC/HSC Board Form Fill-Up tracker | `AdminRoleGate` |
| `/admin/analytics` | `src/app/admin/analytics/page.tsx` | Time-windowed metrics, clickable Campus Attendance Average, at-risk alerts & CSV exports | `AdminRoleGate` |
| `/admin/analytics/attendance` | `src/app/admin/analytics/attendance/page.tsx` | Role-scoped subject-wise & chronological real `attendance_records` logs, student check-in history modal & CSV export | `AdminRoleGate` |
| `/admin/settings` | `src/app/admin/settings/page.tsx` | White-label branding, ID formats, live DB diagnostics & `maintenanceMode` lockdown | `AdminRoleGate` |

### Teacher Portal Routes (`src/app/teacher/*` — 11 `page.tsx`)
| Route | Component File | Description & Key Features | Gate / Layout |
|---|---|---|---|
| `/teacher` | `src/app/teacher/page.tsx` | Redirects to `/teacher/dashboard` | `TeacherRoleGate` |
| `/teacher/dashboard` | `src/app/teacher/dashboard/page.tsx` | Instructor schedule, dept stats, live `student_inquiries` replies & notice broadcast | `TeacherRoleGate` |
| `/teacher/attendance` | `src/app/teacher/attendance/page.tsx` | Concurrent `courseCode::section` QR/PIN attendance sessions & absent alert triggers | `TeacherRoleGate` |
| `/teacher/grades` | `src/app/teacher/grades/page.tsx` | Exam-term grade matrix, BD separate pass checks, CSV import & gradebook lock gate | `TeacherRoleGate` |
| `/teacher/materials` | `src/app/teacher/materials/page.tsx` | Course material repository & storage upload manager | `TeacherRoleGate` |
| `/teacher/notices` | `src/app/teacher/notices/page.tsx` | Faculty circular feed, scope filters & notice detail modal | `TeacherRoleGate` |
| `/teacher/profile` | `src/app/teacher/profile/page.tsx` | Faculty dossier, live availability switcher, avatar upload & course quick-links | `TeacherRoleGate` |
| `/teacher/routine` | `src/app/teacher/routine/page.tsx` | Weekly instructor timetable across departments | `TeacherRoleGate` |
| `/teacher/advising` | `src/app/teacher/advising/page.tsx` | Course advising approval queue synced with student `/advising` & per-credit billing | `TeacherRoleGate` |
| `/teacher/assignments` | `src/app/teacher/assignments/page.tsx` | Assignment builder, submission file review & grading studio | `TeacherRoleGate` |
| `/teacher/payroll` | `src/app/teacher/payroll/page.tsx` | Live `teacher_wages` & `base_salary` ledger, `SalarySlipModal` & `PayoutPreferencesForm` | `TeacherRoleGate` |

### API Endpoints (`src/app/api/*` — 18 `route.ts`)
| Endpoint | Purpose & Auth / Gate |
|---|---|
| `/api/health` | Runtime readiness probe (`supabase-live` vs `local-sandbox` mode & Redis/DB checks) |
| `/api/admin/finance/gateway-status` | Admin-only (`401`/`403`) masked bKash & SSLCommerz env readiness status |
| `/api/admin/users/reset-password` | Verified-admin password reset endpoint (`service_role`, `evaluateAdminApiAccess` + `canAdminResetTargetPassword`) |
| `/api/auth/otp/send`, `/api/auth/otp/verify` | Rate-limited 6-digit email/phone OTP dispatch (Resend / SMS; `503` unconfigured in prod) & verification |
| `/api/guardian/lookup`, `/api/guardian/ack-alert` | Public rate-limited guardian phone lookup & absent-alert acknowledgement (`service_role`) |
| `/api/push/send`, `/api/push/subscribe` | Web Push subscription & role/department notification dispatch |
| `/api/register/complete`, `/api/register/status`, `/api/register/resubmit` | Server-side registration completion, status lookup & dossier resubmission (`service_role`) |
| `/api/payments/bkash/create`, `/api/payments/bkash/execute`, `/api/payments/bkash/callback` | bKash Tokenized Checkout create/execute/callback verification (`503` unconfigured in prod) |
| `/api/payments/sslcommerz/init`, `/api/payments/sslcommerz/callback` | SSLCommerz init & `validatorserverAPI.php` callback settlement (`503` unconfigured in prod) |
| `/api/payments/sandbox/complete` | Demo/sandbox settlement endpoint (`403` in production; ownership verified) |

---

## 2. Component Hierarchy & Modular Directory

- **`src/components/shell/`**: `PortalShell.tsx` wraps `<LanguageProvider>`, enforces 3 container tiers (**Tier 1** `w-full p-0` edge-to-edge when `isMessages` on `/messages` or `isFullBleed` on `/notices`, **Tier 2** `max-w-[1600px]` for `pathname.startsWith("/admin")` + `19` `WIDE_WORKSPACE_ROUTES`, **Tier 3** `max-w-[1240px]` for standard routes), and wires `liveCounts` (`pendingApprovals`, `unreadMessages`, `unreadNotices`, `hasLiveAttendance`) to `SideNav`/`BottomTabs`. Also `SideNav.tsx`, `TopBar.tsx` (with `<BilingualToggle>`), `BottomTabs.tsx`, `NotificationsMenu.tsx`, `AccountMenu.tsx`, `MoreSheet.tsx`.
- **`src/components/ui/`**: `Avatar`, `Badge`, `BilingualToggle`, `Button` (`buttonVariants`), `Card`, `Chip`, `cn`, `Collapse`, `DataTable`, `EmptyState`, `ListRow`, `Modal`, `MotionSection`, `PageHeader`, `Select`, `Sheet`, `Skeleton`, `Stat`, `Tabs`, `Toast`.
- **`src/components/layout/` & `src/components/common/`**: `AppShell.tsx`, `StudentRoleGate.tsx`, `TeacherRoleGate.tsx`, `AdminRoleGate.tsx` (`rejected` + `rejection_reason` + `suspended` + `pending` states), `AcademicIdCard.tsx`, `CampusLottie.tsx`, `ExamAdmitCardModal.tsx`, `IdCardStatusWidget.tsx`, `CommandPalette.tsx`, `KeyboardShortcutsModal.tsx`, `MessagingDrawer.tsx`, `ThemeToggle.tsx`, `SystemNotificationViewport.tsx`.
- **Feature Modules (`src/components/`)**: `admin/{departments,finance,notices,programs,routine,settings,users}/`, `advising/`, `attendance/`, `bits/`, `icons/`, `inquiries/` (`StudentInquiryModal.tsx`), `landing/`, `materials/`, `messages/` (`ActiveCallModal.tsx`, `ChatHeader.tsx`, `MessageStream.tsx`, `ThreadInfoDrawer.tsx`, etc.), `notices/` (`NoticeboardContent.tsx`, `NoticeInboxRow.tsx`, `NoticeCircularCanvas.tsx`), `payments/`, `profile/` (`StudentEditProfileModal.tsx`), `progress/` (incl. `progressHelpers.ts` scale-aware published grade evaluator), `register/`, `routine/` (incl. `SectionSwapRequestsPanel.tsx`, `WeeklyMatrixView.tsx` Sun–Thu), `settings/`, `splash/`, `students/`, `teacher/{attendance,dashboard,grades,payroll}/`.

---

## 3. State, Services, Proxy & 3P Live Mode Gating

- **`src/proxy.ts`**: Next.js 16 Proxy enforcing Token Bucket / Upstash Redis API rate limits and `@supabase/ssr` `getUser()` + `public.profiles` role/approval checks in Live Mode.
- **`src/lib/i18n/` & `src/context/LanguageContext.tsx`**: Portal-wide EN / বাংলা (`bn`) localization dictionaries (`dictionaries.ts`, `index.ts`) and `<LanguageProvider>`.
- **`src/lib/supabase/`**: `client.ts`, `server.ts`, `syncBridge.ts`, `invoiceSync.ts`, `paymentSettlement.ts`, `registrationServerHelpers.ts`.
- **`src/lib/scalability/`**: `rateLimiter.ts`, `queryCache.ts` (SWR + singleflight), `resilience.ts` (jitter backoff, circuit breaker, idempotency).
- **`src/lib/services/`**: `adminService.ts`, `advisingService.ts`, `assignmentService.ts`, `bdEducationService.ts`, `idCardService.ts`, `materialsService.ts`, `messagesService.ts`, `studentPaymentService.ts`, `teacherService.ts`.
- **Core Engines (`src/lib/`)**: `academicPrograms.ts`, `academicIdGenerator.ts`, `activeIdentity.ts`, `adminSettings.ts`, `attendanceService.ts`, `canonicalCampus.ts`, `financeUtils.ts`, `gradingEngine.ts`, `navigation.ts`, `noticeData.ts`, `programTerminology.ts`, `pushNotifications.ts`, `routeAccess.ts`, `systemNotifications.ts`, `tabulationUtils.ts`, `themeTransition.ts`.
- **3P Live Mode Gating**: `ActiveCallModal` WebRTC triggers hidden via `callsEnabled={isDemoMode}` on `/messages`; unconfigured Microsoft 365 SSO hidden/blocked in Live Mode on `/login`; `GatewayConfigPanel` fetches `/api/admin/finance/gateway-status` and disables `stu-sandbox-*` mock IPN writes in Live Mode; unconfigured payment/OTP routes return HTTP `503`.

---

## 4. Web Verification, Testing & CI Protocol
```bash
cd unicampus-web
npx tsc --noEmit                               # Typecheck (0 errors)
npm run lint                                   # ESLint (0 errors)
npm run test                                   # Vitest: 19 files / 162 tests in src/__tests__/
npm run build                                  # Next.js 16 production build
npx playwright install --with-deps chromium
npm run test:e2e                               # Playwright E2E suite: e2e/ (22 files incl. f1–f8, tier3, tier4, smoke.spec.ts)
```
CI workflow `.github/workflows/ci.yml` (`web` job on Node `24`) runs `npm ci`, `npx tsc --noEmit`, `npm run lint`, `npm run test`, `npm run build`, and `npm run test:e2e`. Default `supabase-live` smoke gate: `6 passed, 91 skipped, 0 failed`; `local-sandbox` baseline (`68 passed, 2 skipped, 27 failed`) targets 6/7 Demo-Mode `src/` files in M6 Phase 1.
