# UniCampus Supabase — Schema Map, Tables & RLS Policies

> **Database:** PostgreSQL on Supabase  
> **Directives:** [`AGENTS.md`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/AGENTS.md) • **Master Router:** [`../AGENTS.md`](file:///home/sakib360/Documents/GitHub/UniCampus/AGENTS.md)  
> **Migration Sources (15 files):** [`20261017_admin_portal_schema.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261017_admin_portal_schema.sql), [`20261122_production_erp_scale.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261122_production_erp_scale.sql), [`20261123_id_card_requests.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261123_id_card_requests.sql), [`20261124_admin_panel_full_sync.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261124_admin_panel_full_sync.sql), [`20261124_department_semester_count.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261124_department_semester_count.sql), [`20261124_expand_semester_and_payment_checks.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261124_expand_semester_and_payment_checks.sql), [`20261124_wave_b_academic_lms_sync.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261124_wave_b_academic_lms_sync.sql), [`20261124_wave_c_messaging_and_profiles_sync.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261124_wave_c_messaging_and_profiles_sync.sql), [`20261125_modular_programs_and_credit_modes.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261125_modular_programs_and_credit_modes.sql), [`20261126_bd_education_erp_extensions.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261126_bd_education_erp_extensions.sql), [`20261126_seed_bd_school_college_demo_data.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261126_seed_bd_school_college_demo_data.sql), [`20261127_production_hardening_and_missing_sync.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261127_production_hardening_and_missing_sync.sql), [`pending_drop_migration.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/pending_drop_migration.sql), [`20261128_wave5_web_completeness.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261128_wave5_web_completeness.sql), [`20261128_wave6_edge_function_cron_schedules.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/20261128_wave6_edge_function_cron_schedules.sql)

---

## 1. Relational Schema Map

```mermaid
erDiagram
    departments ||--o{ semesters : "has (1..8)"
    departments ||--o{ profiles : "faculty/students"
    departments ||--o{ subjects : "curriculum"
    semesters ||--o{ subjects : "semester syllabus"
    profiles ||--o{ class_routines : "instructor"
    subjects ||--o{ class_routines : "lecture subject"
    profiles ||--o{ payments : "fee payer"
    profiles ||--o{ teacher_wages : "wage recipient"
```

---

## 2. Table Specifications

### 1. `public.departments`
- `id` (UUID, PK, `uuid_generate_v4()`)
- `name` (TEXT, NOT NULL) — e.g. "Computer Science & Engineering"
- `code` (TEXT, NOT NULL, UNIQUE) — e.g. "CSE"
- `head_teacher_id` (UUID, FK `profiles.id`, ON DELETE SET NULL)
- `faculty` (TEXT) — e.g. "Faculty of Science & Information Technology"
- `created_at` (TIMESTAMPTZ, DEFAULT `NOW()`)

### 2. `public.semesters`
- `id` (UUID, PK, `uuid_generate_v4()`)
- `department_id` (UUID, FK `departments.id`, ON DELETE CASCADE)
- `name` (TEXT, NOT NULL, CHECK in `'1st Semester'` through `'8th Semester'`)
- `order_index` (INT, 1–8, CHECK between 1 AND 8)
- **Constraint**: `UNIQUE(department_id, order_index)`

### 3. `public.profiles`
- `id` (UUID, PK, FK `auth.users.id`, ON DELETE CASCADE)
- `full_name` (TEXT, NOT NULL)
- `email` (TEXT, NOT NULL, UNIQUE)
- `role` (TEXT, NOT NULL, CHECK in `'student'`, `'teacher'`, `'admin'`)
- `department_id` (UUID, FK `departments.id`, ON DELETE SET NULL)
- `semester_id` (UUID, FK `semesters.id`, ON DELETE SET NULL)
- `teacher_code` (TEXT) — e.g. "T-CSE-104"
- `student_id` (TEXT) — e.g. "2023-1-60-042"
- `avatar_url` (TEXT)
- `is_approved` (BOOLEAN, DEFAULT FALSE)
- `created_at` (TIMESTAMPTZ, DEFAULT `NOW()`)

### 4. `public.user_roles`
- `id` (UUID, PK, `uuid_generate_v4()`)
- `user_id` (UUID, FK `profiles.id`, ON DELETE CASCADE)
- `role` (TEXT, NOT NULL)
- `is_primary` (BOOLEAN, DEFAULT FALSE)

### 5. `public.subjects`
- `id` (UUID, PK, `uuid_generate_v4()`)
- `department_id` (UUID, FK `departments.id`, ON DELETE CASCADE)
- `semester_id` (UUID, FK `semesters.id`, ON DELETE CASCADE)
- `code` (TEXT, NOT NULL) — e.g. "CSE-311"
- `title` (TEXT, NOT NULL) — e.g. "Database Management Systems"
- `credit` (NUMERIC(3,1), DEFAULT 3.0)
- `type` (TEXT, CHECK in `'Theory'`, `'Lab'`)
- **Constraint**: `UNIQUE(department_id, code)`

### 6. `public.class_routines`
- `id` (UUID, PK, `uuid_generate_v4()`)
- `subject_code` (TEXT, NOT NULL)
- `subject_title` (TEXT, NOT NULL)
- `day_of_week` (INT, CHECK 0–6: 0=Sun..6=Sat)
- `start_time` (TEXT, 'HH:mm')
- `end_time` (TEXT, 'HH:mm')
- `room` (TEXT, NOT NULL) — e.g. "Lab 402", "Room 601"
- `section` (TEXT, DEFAULT 'A')
- `teacher_name` (TEXT, NOT NULL)
- `teacher_id` (UUID, FK `profiles.id`, ON DELETE SET NULL)
- `department_name` (TEXT, NOT NULL)
- `semester_name` (TEXT, NULLABLE, CHECK non-empty when non-null)

### 7. `public.notices`
- `id` (UUID, PK, `uuid_generate_v4()`)
- `title` (TEXT, NOT NULL)
- `body` (TEXT, NOT NULL)
- `category` (TEXT, DEFAULT 'Academics')
- `target_role` (TEXT, DEFAULT 'all', CHECK in `'all'`, `'student'`, `'teacher'`, `'admin'`)
- `department_id` (UUID, FK `departments.id`, ON DELETE SET NULL)
- `department_name` (TEXT, DEFAULT 'Campus Wide')
- `attachments` (JSONB, DEFAULT `'[]'`)
- `pinned` (BOOLEAN, DEFAULT FALSE)
- `author_name` (TEXT, DEFAULT 'University Registrar')
- `views` (INT, DEFAULT 0)

### 8. `public.payments`
- `id` (UUID, PK, `uuid_generate_v4()`)
- `transaction_id` (TEXT, UNIQUE, format `'TXN-YYYYMMDD-XXXX'`)
- `user_name` (TEXT, NOT NULL)
- `student_id` (TEXT)
- `user_id` (UUID, FK `profiles.id`, ON DELETE SET NULL)
- `department_name` (TEXT, NOT NULL)
- `semester_name` (TEXT, NULLABLE, CHECK non-empty when non-null)
- `type` (TEXT, CHECK in `'student_fee'`, `'teacher_wage'`, `'late_fine'`)
- `amount` (NUMERIC(10,2), NOT NULL)
- `payment_method` (TEXT, CHECK in `'bKash'`, `'Nagad'`, `'Bank Transfer'`, `'Card'`)
- `status` (TEXT, DEFAULT 'Paid', CHECK in `'Paid'`, `'Pending'`, `'Overdue'`)
- `receipt_number` (TEXT, UNIQUE, format `'REC-XXXXXX'`)

### 9. `public.teacher_wages`
- `id` (UUID, PK, `uuid_generate_v4()`)
- `teacher_name` (TEXT, NOT NULL)
- `teacher_code` (TEXT, NOT NULL)
- `teacher_id` (UUID, FK `profiles.id`, ON DELETE SET NULL)
- `department_name` (TEXT, NOT NULL)
- `month` (TEXT, NOT NULL) — e.g. "October 2026"
- `base_amount` (NUMERIC(10,2), NOT NULL)
- `allowances` (NUMERIC(10,2), DEFAULT 0)
- `deductions` (NUMERIC(10,2), DEFAULT 0)
- `net_amount` (NUMERIC(10,2), NOT NULL)
- `status` (TEXT, DEFAULT 'Pending', CHECK in `'Disbursed'`, `'Pending'`)
- `payment_method` (TEXT, DEFAULT 'Bank Transfer')
- `disbursed_at` (TIMESTAMPTZ)
- `transaction_id` (TEXT, FK `payments.transaction_id`, ON DELETE SET NULL)

---

## 3. High-Performance Indices
```sql
CREATE INDEX idx_routines_schedule ON public.class_routines (day_of_week, start_time, end_time, room);
CREATE INDEX idx_routines_teacher ON public.class_routines (day_of_week, start_time, end_time, teacher_id);
CREATE INDEX idx_payments_status ON public.payments (status, type, department_name);
CREATE INDEX idx_wages_month_status ON public.teacher_wages (month, status);
```

---

## 4. Row Level Security (RLS) Rules
- **Admin Access**: Verified admins (`role = 'admin' AND is_approved = TRUE`) have full `ALL` CRUD access via `public.is_verified_admin()` scalar helper.
- **Authenticated Read Access**: Authenticated users have read (`SELECT`) access to public university resources: `notices`, `departments`, `semesters`, `subjects`, `class_routines`, and `assignments`.
- **Profiles Isolation**: Users can read and update only their own profile unless granted admin role.
- **High-Scale Additions (`20261122_production_erp_scale.sql`)**:
  - Extended `profiles` with Bangladeshi admission fields (`board_exams`, `teacher_qualifications`, `nid_or_birth_cert`, `rejection_reason`, `account_status`, `academic_hold`, `financial_hold`).
  - Added `academic_id_counters` + `public.generate_academic_id()` atomic RPC for collision-free Academic ID generation under concurrent spikes.
  - Added `advising_submissions`, `assignments`, `assignment_submissions`, `gradebook_policies`, `audit_logs`, and `idempotency_keys`.
  - Configured Supabase Storage buckets: `avatars` (public, 5MB), `academic-documents` (private, 10MB), `assignment-submissions` (private, 25MB).
- **Modular Programs & Credit ERP (`20261125_modular_programs_and_credit_modes.sql`)**:
  - Added `public.academic_programs` with 5 built-in Bangladesh tiers (`primary`, `secondary_ssc`, `hsc` disabled by default; `undergraduate`, `postgraduate` enabled by default), public `SELECT` RLS (`anon, authenticated`), admin-only `INSERT/UPDATE/DELETE` RLS via `(SELECT public.is_verified_admin())`, and Realtime publication.
  - Extended `departments` (`program_id`, `credit_mode`, `min_credits`, `max_credits`, `billing_model`, `monthly_tuition_fee`, `per_credit_rate`, `base_term_fee` + `idx_departments_program_id`), `subjects` (`credit_mode`, `is_optional_subject` + `idx_subjects_dept_sem_credit_mode`), `profiles` (`program_id`, `academic_group`, `section_name`, `shift_name`, `undergrad_dossier` + `idx_profiles_program_id`), `student_grades` (`grading_scale`, `cq_marks`, `mcq_marks`, `practical_marks`, `class_test_marks`), `payments` (`billing_period`, `enrolled_credits`, `per_credit_rate`), and `system_settings` (white-label branding + academic ID formats).
  - Relaxed rigid `'1st..12th Semester'` CHECK constraints on `semesters`, `class_routines`, `payments`, and `advising_submissions` to non-empty trimmed text checks and expanded `semesters.order_index` to `1..20`.
- **Bangladesh Education ERP Extensions (`20261126_bd_education_erp_extensions.sql`)**:
  - Added `public.academic_sections`, `public.exam_terms`, `public.promotion_history`, `public.issued_certificates`, and `public.absent_alerts`.
  - Extended `student_grades` (`exam_term_id`, `exam_term_name`, `is_optional_subject`, `cq_passed`, `mcq_passed`, `practical_passed`) and `profiles` (`version_medium`, `class_roll`, `board_roll`, `board_registration_no`, `board_exam_center`, `test_exam_eligible`, `waiver_type`, `waiver_percent`).
- **Production Hardening & Live-Sync Remediation (`20261127_production_hardening_and_missing_sync.sql`)**:
  - **Extended Columns**: Added 6 `profiles` columns (`bio`, `availability_status`, `office_room`, `office_hours`, `social_links`, `payout_preferences`), `notices.author_id` (`DEFAULT auth.uid()`), and `payments.invoice_id` (`payments.semester_name DROP NOT NULL` applied live in §5).
  - **5 New Tables (30 `public` tables pre-Wave 5; 34 unique `public.*` tables total post-Wave 5)**:
    - `public.course_materials`: LMS files (`Slides|Lab Manual|Syllabus|Assignment`, `PDF|ZIP|PPTX|SQL`), `downloads` counter.
    - `public.attendance_sessions`: Live QR/PIN sessions (`id TEXT PRIMARY KEY DEFAULT 'active'`, supports `${courseCode}::${section}`).
    - `public.attendance_records`: Normalized per-student check-in ledger (`UNIQUE (session_id, student_profile_id)`).
    - `public.direct_messages`: Thread-keyed direct messaging (`sender_id`/`recipient_id` RLS).
    - `public.student_invoices`: Per-student billing ledger (`invoice_type`, `billing_model`, `line_items` JSONB, `payment_id`).
  - **Constraints & Indexes**: Widened `class_routines.day_of_week` to `0..6` (legacy constraint dropped live in §5), added per-term unique index `idx_student_grades_course_student_term`, and added 42 covering/operational indexes (23 previously unindexed FKs + 2 new-column FKs + 17 new-table indexes) live on `oafekkcbcauhsgtkudke`.
  - **Security Hardening & RPCs**:
    - Added `trg_guard_profile_privileged_columns` (`BEFORE INSERT OR UPDATE ON public.profiles`) via `public.guard_profile_privileged_columns()` blocking non-admin escalation of `role`, `admin_role`, `is_approved`, `account_status`, holds, waivers, and exam eligibility.
    - Revoked `PUBLIC`/`anon`/`authenticated` `EXECUTE` on `public.rls_auto_enable()`; applied live `ALTER POLICY` hardening on `absent_alerts`, `student_grades`, `notices` (teacher own/same-dept non-`Campus Wide` scope), `payments` (admin/service-role write only), and `id_card_requests`.
    - Added `authenticated`-only `SECURITY DEFINER` RPCs: `public.get_campus_directory()`, `public.increment_material_download(UUID)`, and `public.submit_attendance_checkin(TEXT, TEXT, TEXT)`.
  - **Storage & Realtime**: Added `notices` (public, 10MB) and `course-materials` (public, 25MB) buckets; kept `academic-documents` & `assignment-submissions` private with owner `INSERT/UPDATE/DELETE`; added `avatars` `branding/%` admin policy; published all 26 core/LMS/messaging `public` tables to `supabase_realtime`.

---

## 5. Applied DROP & Policy-Split Cleanup (`pending_drop_migration.sql`)

All additive DDL from `20261127_production_hardening_and_missing_sync.sql` AND all `DROP`-dependent constraint/policy cleanup statements from [`migrations/pending_drop_migration.sql`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/migrations/pending_drop_migration.sql) (atomic `BEGIN; ... COMMIT;`, idempotent) are **applied live and verified** on project `oafekkcbcauhsgtkudke`.

### Scope Applied by `pending_drop_migration.sql`
| Area | Statements & Verified Live Effect |
|---|---|
| `public.class_routines` | Dropped legacy `class_routines_day_of_week_check` (`0..4`) and applied `CHECK (day_of_week BETWEEN 0 AND 6)` (Sun–Sat). |
| `public.student_grades` | Dropped legacy 2-column unique constraint `student_grades_course_code_student_id_key` (retained per-term `idx_student_grades_course_student_term`). |
| `public.payments` | Applied `ALTER COLUMN semester_name DROP NOT NULL` (retaining non-empty check when non-null). |
| `public` RLS Splits | Dropped legacy/overlapping policies and split all `FOR ALL` policies across 16 tables (`profiles`, `absent_alerts`, `student_grades`, `notices`, `payments`, `id_card_requests`, `advising_submissions`, `assignment_submissions`, `assignments`, `class_routines`, `departments`, `gradebook_policies`, `semesters`, `subjects`, `teacher_wages`, `user_roles`) — eliminated all 22 `multiple_permissive_policies` warnings. |
| `storage.objects` | Dropped duplicate/legacy policies (`avatars_branding_admin_insert`, `avatars_owner_write`, legacy read/upload rules) and unified all 5 buckets (`avatars`, `academic-documents`, `assignment-submissions`, `notices`, `course-materials`) to 20 clean per-action policies. |

### Verified Live Status (`oafekkcbcauhsgtkudke`)
- **Advisors:** `0` `multiple_permissive_policies` warnings, `0` `unindexed_foreign_keys` warnings, `0` critical security warnings.
- **Storage Policies:** `20` policies on `storage.objects` (`avatars_owner_or_branding_insert` only for `avatars` `INSERT`).
- **Constraints / Nullability:** `class_routines_day_of_week_check` = `BETWEEN 0 AND 6`, `student_grades_course_code_student_id_key` absent, `payments.semester_name` `is_nullable = 'YES'`.

---

## 6. Wave 5 Schema Extensions, Edge Functions & Cron Schedules

Applied live to `oafekkcbcauhsgtkudke` (`20261127170315_wave5_web_completeness` & `20261127170729_wave6_edge_function_cron_schedules`):

### Wave 5 Tables & Columns (`20261128_wave5_web_completeness.sql`)
- **`public.student_inquiries`**: Student-to-teacher inquiries/medical slips (`inquiry_type`: `'general'|'medical'|'advising'`, `status`: `'open'|'replied'|'approved'|'closed'`, `reply_text`, `replied_at`). Split per-command RLS (`SELECT`/`INSERT`/`UPDATE`/`DELETE`) with `(SELECT auth.uid())`, `(SELECT public.is_verified_teacher())`, `(SELECT public.is_verified_admin())`; FK indexes on `student_profile_id`, `teacher_profile_id`; published to `supabase_realtime`.
- **`public.section_swap_requests`**: Routine swap requests (`current_section`, `requested_slot`, `reason`, `status`: `'pending'|'approved'|'rejected'`, `reviewed_by`, `reviewer_note`, `reviewed_at`). Split per-command RLS (students insert pending only; verified teacher/admin update); FK indexes on `student_profile_id`, `department_id`, `reviewed_by`; published to `supabase_realtime`.
- **`public.student_affiliations`**: Student club/society/lab memberships (`organization_name`, `role_title`, `category`, `start_date`, `status`: `'active'|'alumni'`). Split per-command RLS; FK index on `student_profile_id`; published to `supabase_realtime`.
- **`public.verification_otps`**: Local migration parity (`id`, `channel`, `target`, `code_hash`, `attempts`, `max_attempts`, `expires_at`, `verified_at`, `created_at`), added `idx_verification_otps_expires`, and hardened `verification_otps_admin_read` to `(SELECT public.is_verified_admin())`.
- **Extended Columns**:
  - `public.class_routines.meeting_url` (`TEXT`)
  - `public.subjects.prerequisites` (`TEXT[] NOT NULL DEFAULT '{}'::text[]`)
  - `public.profiles.notification_preferences` (`JSONB NOT NULL DEFAULT '{}'::jsonb`, owner-editable)
  - `public.profiles.base_salary` (`NUMERIC(10,2)`, `CHECK (base_salary IS NULL OR base_salary >= 0)`, guarded against non-admin `INSERT`/`UPDATE` in `public.guard_profile_privileged_columns()`)
  - `public.direct_messages.reactions` (`JSONB NOT NULL DEFAULT '{}'::jsonb`) & `is_pinned` (`BOOLEAN NOT NULL DEFAULT FALSE`, partial index `idx_direct_messages_thread_pinned`)

### Edge Functions & Scheduled Execution (`config.toml`, `functions/`, `20261128_wave6_edge_function_cron_schedules.sql`)
- **`unicampus-supabase/config.toml`**: Configures `project_id = "oafekkcbcauhsgtkudke"` and `verify_jwt = false` for both Edge Functions (enforcing strict in-function auth: `401` unauthenticated, `403` non-admin JWT, `200` for `service_role`/secret/`CRON_SECRET`/verified admin JWT).
- **`mark-overdue-invoices`**: Marks `public.student_invoices` with `status = 'Pending' AND due_amount > 0` and `due_date < today (Asia/Dhaka)` as `'Overdue'`, writing a summary entry to `public.audit_logs`. Scheduled daily via `pg_cron` (`unicampus-mark-overdue-invoices-daily`, `5 18 * * *` UTC = `00:05 Asia/Dhaka`).
- **`cleanup-ephemeral-tokens`**: Purges expired `public.idempotency_keys` and `public.verification_otps` (`expires_at < NOW()`). Scheduled hourly via `pg_cron` (`unicampus-cleanup-ephemeral-tokens-hourly`, `15 * * * *`).
- **Vault & `pg_net`:** Both cron jobs read `unicampus_project_url` and `unicampus_edge_service_key` from `vault.decrypted_secrets` with explicit `IS NOT NULL` null-guards (zero hardcoded secrets in SQL; provisioned out-of-band in Supabase Vault so cron execution skips safely if unconfigured).
- **Schema Summary:** `15` SQL migrations defining `34` unique `public.*` tables (`30` pre-Wave 5 + `student_inquiries`, `section_swap_requests`, `student_affiliations`, `verification_otps`).
- **Post-Wave 5 Advisors:** Target state `0` critical security errors, `0` `unindexed_foreign_keys`, `0` `multiple_permissive_policies`, `0` `auth_rls_initplan` warnings (re-verified in Final E2E Advisors check on `oafekkcbcauhsgtkudke`).
