# UniCampus — Master Architecture & Canonical Project Memory

> **Status:** Monorepo Active • Web Portal Complete • Mobile App Complete (`50` `*_screen.dart` Files • Live Supabase + Demo Fallback) • Supabase Schema Live  
> **Master Router:** [`AGENTS.md`](./AGENTS.md) • **Task Tracker:** [`PROGRESS.md`](./PROGRESS.md) • **Bug Tracker:** [`BUGS_AND_DEBT.md`](./BUGS_AND_DEBT.md)

---

## 1. Monorepo Architecture Overview

UniCampus is architected as an integrated cross-platform campus management and student lifecycle platform:

```mermaid
graph TD
    ClientWeb["unicampus-web<br/>(Next.js 16.4.6 • React 19.2.8 • Tailwind v4 • 47 pages, 18 APIs)"]
    ClientMobile["unicampus-mobile<br/>(Flutter 3.50.3 • Dart 3.14.3 • 50 *_screen.dart)"]
    BackendDB["unicampus-supabase<br/>(PostgreSQL • 19 Migrations • 34+ Tables • RLS • Edge Functions)"]

    ClientWeb -->|Data Access / RPC| BackendDB
    ClientMobile -->|Data Access / RPC| BackendDB
```

- **[`unicampus-web`](./unicampus-web/)**: Web portal for Students, Faculty, Guardians, and Institutional Administrators. Built with Next.js 16.4.6 App Router, React 19.2.8, Tailwind CSS v4, and Framer Motion (`47` pages, `18` API routes).
- **[`unicampus-mobile`](./unicampus-mobile/)**: Cross-platform mobile client for Android, iOS, Windows, and Linux. Built with Flutter 3.50.3 / Dart 3.14.3 (`50` `*_screen.dart` files) and Google Fonts Inter.
- **[`unicampus-supabase`](./unicampus-supabase/)**: Relational Postgres database (`19` SQL migrations [`17` tracked + `2` pre-existing untracked Dec 7–8], `34+` tables, 6 Storage buckets), authentication, scalar-subquery RLS security policies, and `2` tracked Edge Functions (`mark-overdue-invoices`, `cleanup-ephemeral-tokens`; plus pre-existing untracked `send-push/`).

---

## 2. Canonical Design Tokens & Design System

Both Web and Mobile clients strictly conform to these shared Calm Campus design tokens:

### Brand Color Palette
| Token Name | Hex Code | Semantic Role |
|---|---|---|
| **Brand Primary Indigo** | `#605BFF` | Primary action buttons, active states, progress arcs |
| **Brand Indigo Hover / Dark**| `#4F46E5` / `#7C78FF` | Focus rings, hover states, dark mode accent |
| **Light Canvas Base** | `#F5F5FA` | Web background, mobile light background base |
| **Light Card Surface** | `#FFFFFF` | Elevated cards, modals, navigation drawers |
| **Light Hairline Border** | `#E7E7F0` | Light mode card borders, hairline list dividers |
| **Dark Canvas Base** | `#0B0B10` | Web & mobile dark canvas background |
| **Dark Card Surface** | `#15151D` | Web & mobile dark elevated cards & panels |
| **Dark Border Default** | `#262630` | Dark mode dividers, borders, input outlines |
| **Success Emerald** | `#10B981` | Paid status, lecture in-progress, passing grades |
| **Warning Amber** | `#F59E0B` | Pending approvals, lab course indicator, alerts |
| **Danger Rose** | `#EF4444` | Rejected status, overdue balances, errors |

### Typography & Geometry
- **Font Family**: Google Fonts `Inter` (across both Web and Mobile). Minimum 12px anywhere; 15px standard body; 13px subtext.
- **Corner Radii**: Standard cards `rounded-[20px]`; modals `rounded-[24px]`; pills `rounded-full`.
- **Card Aesthetics**: Solid surfaces, 1px subtle border, zero glassmorphism, zero floating glow or ambient radial effects.
- **Touch Target Minimum**: 44px × 44px with 8px+ touch margins on all interactive controls.
- **Motion Easings**: Subtle `framer-motion` transitions with cubic-bezier `[0.16, 1, 0.3, 1]` with instant snap on completion. Zero dead Tailwind v4 classes.
- **Unified Portal Shell**: Single responsive `PortalShell` for Student, Teacher, and Admin portals featuring desktop `SideNav`, sticky `TopBar`, and mobile `BottomTabs`.

---

## 3. Database Schema Reference (`unicampus-supabase`)

Defined across `19` SQL migrations in [`unicampus-supabase/migrations/`](./unicampus-supabase/migrations/) (`34+` `public.*` tables + 6 Storage buckets: `avatars`, `academic-documents`, `assignment-submissions`, `notices`, `course-materials`, `chat-attachments`; **read-only reference**):

```mermaid
erDiagram
    ACADEMIC_PROGRAMS ||--o{ DEPARTMENTS : configures
    DEPARTMENTS ||--o{ SEMESTERS : contains
    DEPARTMENTS ||--o{ PROFILES : belongs_to
    SEMESTERS ||--o{ PROFILES : enrolled_in
    DEPARTMENTS ||--o{ SUBJECTS : offers
    SEMESTERS ||--o{ SUBJECTS : schedules
    PROFILES ||--o{ CLASS_ROUTINES : instructs
    SUBJECTS ||--o{ CLASS_ROUTINES : teaches
    EXAM_TERMS ||--o{ STUDENT_GRADES : scopes
    PROFILES ||--o{ PAYMENTS : pays
    PROFILES ||--o{ TEACHER_WAGES : earns
    PROFILES ||--o{ NOTICES : publishes
```

### Core & ERP Tables Summary
1. `academic_programs` & `departments`: 5 built-in BD tiers (`Primary Play–5`, `Secondary/SSC 6–10`, `HSC 11–12`, `BSc/Honours`, `MSc/Masters`), `grading_scale` (`gpa_5` / `cgpa_4`), `credit_mode` (`open`/`closed`/`hybrid`), `billing_model` (`monthly`/`fixed_term`/`per_credit`), HOD & `dept_admin` bindings.
2. `semesters` & `academic_sections`: Ordinal terms (`Class 1`–`MSc` / `1st`–`8th Semester`), shift, version medium, section, room, and class teacher assignments.
3. `profiles`, `user_roles` & `verification_otps`: Auth-linked user profiles (`student`, `teacher`, `admin`), `admin_role` (`super_admin`, `dept_admin`), `is_approved`, `account_status`, `academic_hold`/`financial_hold`, BD registration dossiers, and OTP verification state.
4. `subjects` & `class_routines`: Curriculum courses (`credit` `NUMERIC(3,1)`, `credit_mode`, `prerequisites`, `is_optional_subject`) and weekly schedules (`day_of_week` `0..6`, default Sun–Thu working week via `system_settings.weekly_holidays`, `meeting_url`).
5. `exam_terms`, `student_grades`, `promotion_history` & `issued_certificates`: Exam term publication (`is_published`), term-scoped grades (`is_submitted`, CQ/MCQ/Practical pass flags), annual merit roll promotion history, and bilingual TC/Testimonial/Bonafide certificates.
6. `advising_submissions`, `assignments`, `assignment_submissions` & `course_materials`: Advising approval workflow, assignment builder/grader, and course materials vault.
7. `attendance_sessions`, `attendance_records`, `absent_alerts`, `student_inquiries` & `section_swap_requests`: Course-section QR/PIN attendance (`excused` preserved), morning absent alerts, faculty inquiries, and routine swaps.
8. `student_invoices`, `payments`, `teacher_wages` & `id_card_requests`: BDT (`৳`) invoicing/settlement (`bKash`, `SSLCommerz`, `Nagad`, `Bank Transfer`, `Card`), faculty payroll (`payout_preferences`), and tamper-protected ID card print queues.
9. `notices`, `direct_messages`, `call_signals`, `push_notifications`, `system_settings`, `audit_logs` & `idempotency_keys`: Role/dept-scoped circulars, Realtime DM/call signaling, Web Push subscriptions, white-label branding & `maintenance_mode`, and admin audit logs.

---

## 4. Platform Parity Status

For the granular task-by-task breakdown, see [`PROGRESS.md`](./PROGRESS.md).

```
Feature Area                           Web Status   Mobile Status   Backend Schema
--------------------------------------------------------------------------------------------
Splash, Onboarding & Auth/OTP          Completed    Completed       profiles, verification_otps
Student Dashboard & Progress           Completed    Completed       student_grades, exam_terms
BD Multi-Tier Grading & Promotion      Completed    Completed       academic_programs, promotion_history
Class Routine & Working-Week Matrix    Completed    Completed       class_routines, system_settings
Campus Noticeboard & Search            Completed    Completed       notices, push_notifications
Student & Faculty Directories          Completed    Completed       profiles, departments
Advising, Assignments & Materials      Completed    Completed       advising_submissions, assignments, course_materials
Teacher Attendance, Gradebook & Alerts Completed    Completed       attendance_sessions/records, absent_alerts
Finance, Invoices & Faculty Payroll    Completed    Completed       student_invoices, payments, teacher_wages
Guardian Portal & Certificates         Completed    Completed       absent_alerts, issued_certificates
Admin Console & Portal-Wide EN/BN i18n Completed    Completed       All tables, system_settings
```

---

## 5. Cross-Platform Contracts & Responsive Engineering Guidelines

- **Cross-Platform BD Domain Contracts**:
  - **Zero-Credit Preservation**: `credit === 0` is valid for NCTB Primary/School/College subjects and MUST be preserved (`??`, never `|| 3`). Note: `GradingEngine.calculateUgcCgpa` on Mobile intentionally retains a defensive unweighted `gpSum / subjects.length` fallback when `creditSum == 0` (locked by M3 unit contracts), whereas Web `tabulationUtils.ts` returns `0` for `cgpa_4` when `totalCredits === 0` (non-credit BD tiers use `gpa_5`).
  - **BD GPA 5.00 & UGC CGPA 4.00**: `gpa_5` fails overall GPA to `0.00` on any compulsory subject fail (`gpa === 0` / component fail) and applies 4th-subject optional bonus `(GP - 2.00)` when `GP > 2.00`; component pass thresholds use `ceil(max * 0.33)`.
  - **Term & Draft Isolation**: Grade evaluations group `exam_term_id`-first (with unambiguous `uniqueTermIdByName` coalescing) and strictly exclude `is_submitted !== true` drafts and `exam_terms.is_published === false` rows.
  - **Fail-Closed Scoping**: `dept_admin` and student/teacher queries fail closed on missing/mismatched `department_id`, `target_role`, and unmet prerequisites.
- **Zero Horizontal Overflow**: Never place static containers wider than 320px without viewport-relative constraints (`w-[calc(100vw-2rem)]` or `max-w-md`).
- **Dual View Layout Pattern**: Complex matrix views render as scrollable desktop tables (`>= 1024px`) and vertical cards/timelines on mobile (`< 1024px`).
- **Copy Protection Policy**: Never apply `select-none` to student IDs, transaction hashes, roll numbers, or emails. Users must always be able to highlight and copy academic data.
