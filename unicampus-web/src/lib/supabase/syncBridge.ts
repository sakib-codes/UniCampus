import {
  createEphemeralAuthClient,
  getSupabaseClient,
  isSupabaseConfigured,
} from "@/lib/supabase/client";
import { queryWithSwr, invalidateQueryCache } from "@/lib/scalability/queryCache";
import { supabaseCircuitBreaker, withExponentialBackoff } from "@/lib/scalability/resilience";
import type {
  AcademicProgram,
  AuditLogItem,
  ClassRoutine,
  Department,
  DepartmentBillingModel,
  DepartmentCreditMode,
  GradebookPolicy,
  GradingScale,
  InstitutionPresetKey,
  Notice,
  PaymentMethod,
  PaymentTransaction,
  Profile,
  Semester,
  Subject,
  TeacherWage,
} from "@/types/admin";
import {
  SCHOOL_TERMINOLOGY,
  UNIVERSITY_TERMINOLOGY,
} from "@/lib/academicPrograms";
import {
  clampProgramSemesters,
  getOrdinalSemesterName,
  getSemesterIndex,
  getSemestersForCount,
} from "@/lib/canonicalCampus";

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export function isUuid(value: string | null | undefined): boolean {
  return Boolean(value && UUID_REGEX.test(value));
}

export function generateClientUuid(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0;
    const v = c === "x" ? r : (r & 0x3) | 0x8;
    return v.toString(16);
  });
}

function normalizeProfileRow(raw: Record<string, unknown>): Profile {
  const depts = raw.departments as { name?: string; code?: string } | null | undefined;
  const sems = raw.semesters as { name?: string } | null | undefined;
  const cleaned: Record<string, unknown> = { ...raw };
  delete cleaned.departments;
  delete cleaned.semesters;
  if (depts?.name && !cleaned.department_name) {
    cleaned.department_name = depts.name;
  }
  if (sems?.name && !cleaned.semester_name) {
    cleaned.semester_name = sems.name;
  }
  return cleaned as unknown as Profile;
}

export interface SyncAdvisingItem {
  courseCode: string;
  sectionId: string;
  addedAt: string;
}

export interface SyncAdvisingSubmission {
  id: string;
  studentId: string;
  studentName: string;
  departmentCode: string;
  semesterName: string;
  cgpa: number;
  maxCredits: number;
  items: SyncAdvisingItem[];
  status: "draft" | "submitted" | "approved" | "revision_requested";
  submittedAt: string;
  reviewedAt?: string | null;
  reviewedBy?: string | null;
  advisorNote?: string | null;
}

export interface SyncCourseAssignment {
  id: string;
  courseCode: string;
  courseTitle: string;
  title: string;
  description: string;
  type: "Assignment" | "Lab Report" | "Project Milestone";
  dueDate: string;
  maxMarks: number;
  instructorName: string;
  attachmentName?: string;
  createdAt: string;
}

export interface SyncAssignmentSubmission {
  id: string;
  assignmentId: string;
  studentId: string;
  studentName: string;
  fileName: string;
  submissionLink?: string;
  notes?: string;
  submittedAt: string;
  status: "Submitted" | "Graded";
  marks?: number | null;
  feedback?: string | null;
  gradedAt?: string | null;
}

export interface SupabaseAuthResult {
  profile: Profile | null;
  error: string | null;
  needsEmailConfirmation?: boolean;
}

export interface SyncSystemSettings {
  highDensityTable: boolean;
  pushNotifications: boolean;
  sessionTimeoutMinutes: number;
  maintenanceMode: boolean;
  maintenanceReason: string;
  weeklyHolidays: string[];
  institutionName?: string;
  institutionShortName?: string;
  institutionTagline?: string;
  institutionLogoUrl?: string | null;
  institutionPreset?: InstitutionPresetKey;
  academicIdFormats?: unknown[];
  activeStudentIdFormatId?: string;
  activeTeacherIdFormatId?: string;
}

export interface SyncCourseMaterial {
  id: string;
  departmentId?: string | null;
  courseCode: string;
  courseTitle: string;
  title: string;
  type: "Slides" | "Lab Manual" | "Syllabus" | "Assignment";
  format: "PDF" | "ZIP" | "PPTX" | "SQL";
  moduleTag: string;
  fileSize: string;
  fileUrl?: string | null;
  instructorId?: string | null;
  instructorName: string;
  downloads: number;
  createdAt: string;
}

export interface SyncStudentGradeRow {
  id?: string;
  studentId: string;
  studentProfileId?: string | null;
  studentName: string;
  departmentId?: string | null;
  semesterName: string;
  courseCode: string;
  courseTitle: string;
  credits: number;
  section: string;
  instructorName: string;
  gradingScale?: GradingScale;
  attendance: number;
  quiz: number;
  midterm: number;
  lab: number;
  finalExam: number;
  cqMarks?: number;
  mcqMarks?: number;
  practicalMarks?: number;
  classTestMarks?: number;
  total: number;
  gpa: number;
  letterGrade: string;
  isSubmitted: boolean;
}

/**
 * Production Supabase Live Auth & Data Sync Bridge
 *
 * Wraps live PostgreSQL queries & Supabase Auth with:
 *  - SWR caching + singleflight request coalescing (cuts read load by 80–90% during bursts)
 *  - Exponential backoff with full jitter on transient errors
 *  - Circuit breaker fail-fast to local fallback when offline or unconfigured
 */
export const supabaseSyncBridge = {
  isLive(): boolean {
    return isSupabaseConfigured();
  },

  // ============================================================================
  // LIVE SUPABASE AUTHENTICATION
  // ============================================================================

  async signInWithPassword(email: string, password: string): Promise<SupabaseAuthResult> {
    const client = getSupabaseClient();
    if (!client) {
      return { profile: null, error: "Supabase is not configured." };
    }

    try {
      const { data, error } = await client.auth.signInWithPassword({
        email: email.trim().toLowerCase(),
        password,
      });

      if (error || !data.user) {
        return { profile: null, error: error?.message || "Invalid email or password." };
      }

      const { data: profileRow, error: profileErr } = await client
        .from("profiles")
        .select("*, departments:department_id(name, code), semesters:semester_id(name)")
        .eq("id", data.user.id)
        .maybeSingle();

      if (profileErr) {
        return { profile: null, error: profileErr.message };
      }

      if (!profileRow) {
        return {
          profile: null,
          error: "Account authenticated, but no institutional profile dossier was found.",
        };
      }

      return { profile: normalizeProfileRow(profileRow as Record<string, unknown>), error: null };
    } catch (err) {
      return {
        profile: null,
        error: err instanceof Error ? err.message : "Unable to reach authentication server.",
      };
    }
  },

  async signUpWithProfile(
    email: string,
    password: string,
    payload: Omit<Profile, "id" | "created_at">,
    deptCode: string
  ): Promise<SupabaseAuthResult> {
    const client = getSupabaseClient();
    if (!client) {
      return { profile: null, error: "Supabase is not configured." };
    }

    try {
      const normalizedEmail = email.trim().toLowerCase();
      const { data: signUpData, error: signUpError } = await client.auth.signUp({
        email: normalizedEmail,
        password,
        options: {
          data: {
            full_name: payload.full_name,
            role: payload.role,
          },
        },
      });

      if (signUpError || !signUpData.user) {
        return {
          profile: null,
          error: signUpError?.message || "Registration failed on Supabase Auth.",
        };
      }

      const userId = signUpData.user.id;
      const hasActiveSession = Boolean(signUpData.session);

      // Resolve live Postgres department & semester UUIDs when registering
      let resolvedDeptId: string | null = isUuid(payload.department_id)
        ? payload.department_id
        : null;
      if (!resolvedDeptId) {
        const { data: deptRow } = await client
          .from("departments")
          .select("id")
          .ilike("code", deptCode)
          .maybeSingle();
        resolvedDeptId = deptRow?.id ?? null;
      }

      let resolvedSemId: string | null = isUuid(payload.semester_id)
        ? payload.semester_id
        : null;
      if (!resolvedSemId && resolvedDeptId && payload.semester_name) {
        const { data: semRow } = await client
          .from("semesters")
          .select("id")
          .eq("department_id", resolvedDeptId)
          .eq("name", payload.semester_name)
          .maybeSingle();
        resolvedSemId = semRow?.id ?? null;
      }

      let studentId = payload.student_id;
      let teacherCode = payload.teacher_code;

      if (hasActiveSession && (payload.role === "student" || payload.role === "teacher")) {
        const atomicId = await this.generateAtomicAcademicId(payload.role, deptCode, 2026);
        if (atomicId) {
          if (payload.role === "student") studentId = atomicId;
          if (payload.role === "teacher") teacherCode = atomicId;
        }
      }

      if (hasActiveSession) {
        const insertRow = {
          id: userId,
          full_name: payload.full_name,
          email: normalizedEmail,
          role: payload.role,
          program_id: isUuid(payload.program_id) ? payload.program_id : null,
          department_id: resolvedDeptId,
          program_name: payload.program_name || null,
          semester_id: resolvedSemId,
          academic_group: payload.academic_group || null,
          section_name: payload.section_name || "Section A",
          shift_name: payload.shift_name || "Morning",
          undergrad_dossier: payload.undergrad_dossier || null,
          student_id: studentId,
          teacher_code: teacherCode,
          avatar_url: payload.avatar_url || null,
          is_approved: false,
          account_status: "pending",
          phone: payload.phone || null,
          emergency_phone: payload.emergency_phone || null,
          date_of_birth: payload.date_of_birth || null,
          gender: payload.gender || null,
          blood_group: payload.blood_group || null,
          religion: payload.religion || null,
          nationality: payload.nationality || "Bangladeshi",
          id_document_type: payload.id_document_type || null,
          nid_or_birth_cert: payload.nid_or_birth_cert || null,
          father_name: payload.father_name || null,
          father_phone: payload.father_phone || null,
          mother_name: payload.mother_name || null,
          mother_phone: payload.mother_phone || null,
          present_address: payload.present_address || null,
          permanent_address: payload.permanent_address || null,
          academic_year: payload.academic_year || null,
          board_exams: payload.board_exams || [],
          teacher_qualifications: payload.teacher_qualifications || null,
          admission_payment: payload.admission_payment || null,
          email_verified: Boolean(payload.email_verified),
          email_verified_at: payload.email_verified ? new Date().toISOString() : null,
          phone_verified: Boolean(payload.phone_verified),
          phone_verified_at: payload.phone_verified ? new Date().toISOString() : null,
        };

        const { data: inserted, error: insertErr } = await client
          .from("profiles")
          .upsert(insertRow, { onConflict: "id" })
          .select("*")
          .maybeSingle();

        if (insertErr) {
          return {
            profile: null,
            error: insertErr.message,
            needsEmailConfirmation: false,
          };
        }

        invalidateQueryCache("profiles:");
        return {
          profile: (inserted as Profile) || {
            ...payload,
            id: userId,
            student_id: studentId,
            teacher_code: teacherCode,
            created_at: new Date().toISOString(),
          },
          error: null,
          needsEmailConfirmation: false,
        };
      }

      return {
        profile: {
          ...payload,
          id: userId,
          student_id: studentId,
          teacher_code: teacherCode,
          created_at: new Date().toISOString(),
        },
        error: null,
        needsEmailConfirmation: true,
      };
    } catch (err) {
      return {
        profile: null,
        error: err instanceof Error ? err.message : "Failed to complete Supabase registration.",
      };
    }
  },

  async signOut(): Promise<void> {
    const client = getSupabaseClient();
    if (!client) return;
    try {
      await client.auth.signOut();
    } catch {
      // ignore offline signout error
    }
  },

  async signInWithGoogle(): Promise<{ error: string | null }> {
    const client = getSupabaseClient();
    if (!client) {
      return { error: "Supabase is not configured." };
    }
    try {
      const origin = typeof window !== "undefined" ? window.location.origin : "";
      const { error } = await client.auth.signInWithOAuth({
        provider: "google",
        options: {
          redirectTo: `${origin}/auth/callback`,
          queryParams: {
            access_type: "offline",
            prompt: "select_account",
          },
        },
      });
      return { error: error ? error.message : null };
    } catch (err) {
      return {
        error: err instanceof Error ? err.message : "Could not start Google Sign-In.",
      };
    }
  },

  async getOAuthUserMeta(): Promise<{
    id: string;
    email: string;
    firstName: string;
    lastName: string;
    avatarUrl: string;
    provider: string;
  } | null> {
    const client = getSupabaseClient();
    if (!client) return null;
    try {
      const { data } = await client.auth.getSession();
      const user = data.session?.user;
      if (!user || !user.email) return null;
      const meta = (user.user_metadata || {}) as Record<string, string | undefined>;
      const fullName = meta.full_name || meta.name || "";
      const parts = fullName.trim().split(/\s+/).filter(Boolean);
      return {
        id: user.id,
        email: user.email.trim().toLowerCase(),
        firstName: meta.given_name || parts[0] || "",
        lastName: meta.family_name || parts.slice(1).join(" ") || "",
        avatarUrl: meta.avatar_url || meta.picture || "",
        provider: user.app_metadata?.provider || "google",
      };
    } catch {
      return null;
    }
  },

  async completeOAuthProfile(
    payload: Omit<Profile, "id" | "created_at">,
    deptCode: string
  ): Promise<SupabaseAuthResult> {
    const client = getSupabaseClient();
    if (!client) {
      return { profile: null, error: "Supabase is not configured." };
    }

    try {
      const { data: sessionData } = await client.auth.getSession();
      const user = sessionData.session?.user;
      if (!user) {
        return { profile: null, error: "No active Google session found. Please sign in with Google again." };
      }

      let resolvedDeptId: string | null = isUuid(payload.department_id)
        ? payload.department_id
        : null;
      if (!resolvedDeptId) {
        const { data: deptRow } = await client
          .from("departments")
          .select("id")
          .ilike("code", deptCode)
          .maybeSingle();
        resolvedDeptId = deptRow?.id ?? null;
      }

      let resolvedSemId: string | null = isUuid(payload.semester_id)
        ? payload.semester_id
        : null;
      if (!resolvedSemId && resolvedDeptId && payload.semester_name) {
        const { data: semRow } = await client
          .from("semesters")
          .select("id")
          .eq("department_id", resolvedDeptId)
          .eq("name", payload.semester_name)
          .maybeSingle();
        resolvedSemId = semRow?.id ?? null;
      }

      let studentId = payload.student_id;
      let teacherCode = payload.teacher_code;
      if (payload.role === "student" || payload.role === "teacher") {
        const atomicId = await this.generateAtomicAcademicId(payload.role, deptCode, 2026);
        if (atomicId) {
          if (payload.role === "student") studentId = atomicId;
          if (payload.role === "teacher") teacherCode = atomicId;
        }
      }

      const insertRow = {
        id: user.id,
        full_name: payload.full_name,
        email: (user.email || payload.email).trim().toLowerCase(),
        role: payload.role,
        program_id: isUuid(payload.program_id) ? payload.program_id : null,
        department_id: resolvedDeptId,
        program_name: payload.program_name || null,
        semester_id: resolvedSemId,
        academic_group: payload.academic_group || null,
        section_name: payload.section_name || "Section A",
        shift_name: payload.shift_name || "Morning",
        undergrad_dossier: payload.undergrad_dossier || null,
        student_id: studentId,
        teacher_code: teacherCode,
        avatar_url: payload.avatar_url || null,
        is_approved: false,
        account_status: "pending",
        phone: payload.phone || null,
        emergency_phone: payload.emergency_phone || null,
        date_of_birth: payload.date_of_birth || null,
        gender: payload.gender || null,
        blood_group: payload.blood_group || null,
        religion: payload.religion || null,
        nationality: payload.nationality || "Bangladeshi",
        id_document_type: payload.id_document_type || null,
        nid_or_birth_cert: payload.nid_or_birth_cert || null,
        father_name: payload.father_name || null,
        father_phone: payload.father_phone || null,
        mother_name: payload.mother_name || null,
        mother_phone: payload.mother_phone || null,
        present_address: payload.present_address || null,
        permanent_address: payload.permanent_address || null,
        academic_year: payload.academic_year || null,
        board_exams: payload.board_exams || [],
        teacher_qualifications: payload.teacher_qualifications || null,
        admission_payment: payload.admission_payment || null,
        email_verified: true,
        email_verified_at: new Date().toISOString(),
        phone_verified: Boolean(payload.phone_verified),
        phone_verified_at: payload.phone_verified ? new Date().toISOString() : null,
      };

      const { data: inserted, error: insertErr } = await client
        .from("profiles")
        .upsert(insertRow, { onConflict: "id" })
        .select("*")
        .maybeSingle();

      if (insertErr) {
        return { profile: null, error: insertErr.message };
      }

      invalidateQueryCache("profiles:");
      return {
        profile: (inserted as Profile) || {
          ...payload,
          id: user.id,
          student_id: studentId,
          teacher_code: teacherCode,
          created_at: new Date().toISOString(),
        },
        error: null,
      };
    } catch (err) {
      return {
        profile: null,
        error: err instanceof Error ? err.message : "Failed to save Google profile.",
      };
    }
  },

  async getCurrentSessionProfile(): Promise<Profile | null> {
    const client = getSupabaseClient();
    if (!client) return null;
    try {
      const { data: sessionData } = await client.auth.getSession();
      const userId = sessionData.session?.user?.id;
      if (!userId) return null;
      const { data } = await client
        .from("profiles")
        .select("*, departments:department_id(name, code), semesters:semester_id(name)")
        .eq("id", userId)
        .maybeSingle();
      return data ? normalizeProfileRow(data as Record<string, unknown>) : null;
    } catch {
      return null;
    }
  },

  // ============================================================================
  // ATOMIC RPC & SWR-CACHED READS
  // ============================================================================

  /** Calls Postgres atomic RPC `generate_academic_id` for collision-free IDs under concurrency */
  async generateAtomicAcademicId(
    role: "student" | "teacher",
    deptCode: string,
    admissionYear: number = 2026
  ): Promise<string | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          const { data, error } = await client.rpc("generate_academic_id", {
            p_role: role,
            p_dept_code: deptCode,
            p_admission_year: admissionYear,
          });
          if (error) throw error;
          return typeof data === "string" ? data : null;
        }),
      () => null
    );
  },

  /** SWR-cached academic_programs fetch (30s fresh, 5m stale-while-revalidate) */
  async fetchAcademicPrograms(
    fallback: () => AcademicProgram[]
  ): Promise<AcademicProgram[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "programs:all",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("academic_programs")
                .select("*")
                .order("sort_order", { ascending: true });
              if (error) throw error;
              const rows = (data as Record<string, unknown>[]) || [];
              if (rows.length === 0) return fallback();
              return rows.map((row): AcademicProgram => {
                const tier = String(row.tier_category || "undergraduate") as AcademicProgram["tier_category"];
                const defaultTerms =
                  tier === "primary" || tier === "secondary" || tier === "higher_secondary"
                    ? SCHOOL_TERMINOLOGY
                    : UNIVERSITY_TERMINOLOGY;
                return {
                  id: String(row.id),
                  slug: String(row.slug || ""),
                  name: String(row.name || ""),
                  short_label: String(row.short_label || row.name || ""),
                  tier_category: tier,
                  is_built_in: Boolean(row.is_built_in ?? false),
                  is_enabled: Boolean(row.is_enabled ?? false),
                  term_type: (row.term_type as AcademicProgram["term_type"]) || "semester",
                  term_labels: Array.isArray(row.term_labels)
                    ? (row.term_labels as string[])
                    : [],
                  default_credit_mode:
                    (row.default_credit_mode as AcademicProgram["default_credit_mode"]) ||
                    "closed",
                  min_credits: Number(row.min_credits ?? 0),
                  max_credits: Number(row.max_credits ?? 0),
                  honor_max_credits: Number(row.honor_max_credits ?? 0),
                  grading_scale:
                    (row.grading_scale as AcademicProgram["grading_scale"]) || "cgpa_4",
                  board_exam_name: row.board_exam_name ? String(row.board_exam_name) : null,
                  required_prior_exams: Array.isArray(row.required_prior_exams)
                    ? (row.required_prior_exams as AcademicProgram["required_prior_exams"])
                    : [],
                  billing_model:
                    (row.billing_model as AcademicProgram["billing_model"]) || "fixed_term",
                  default_tuition_amount: Number(row.default_tuition_amount ?? 0),
                  per_credit_rate: Number(row.per_credit_rate ?? 0),
                  base_term_fee: Number(row.base_term_fee ?? 0),
                  terminology: {
                    ...defaultTerms,
                    ...((row.terminology as Partial<AcademicProgram["terminology"]>) || {}),
                  },
                  sort_order: Number(row.sort_order ?? 10),
                  created_at: row.created_at ? String(row.created_at) : undefined,
                  updated_at: row.updated_at ? String(row.updated_at) : undefined,
                };
              });
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 300_000 }
    );
  },

  async upsertAcademicProgram(program: AcademicProgram): Promise<AcademicProgram | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          const payload = {
            ...(isUuid(program.id) ? { id: program.id } : {}),
            slug: program.slug,
            name: program.name,
            short_label: program.short_label,
            tier_category: program.tier_category,
            is_built_in: Boolean(program.is_built_in),
            is_enabled: Boolean(program.is_enabled),
            term_type: program.term_type,
            term_labels: program.term_labels,
            default_credit_mode: program.default_credit_mode,
            min_credits: program.min_credits,
            max_credits: program.max_credits,
            honor_max_credits: program.honor_max_credits,
            grading_scale: program.grading_scale,
            board_exam_name: program.board_exam_name ?? null,
            required_prior_exams: program.required_prior_exams,
            billing_model: program.billing_model,
            default_tuition_amount: program.default_tuition_amount,
            per_credit_rate: program.per_credit_rate,
            base_term_fee: program.base_term_fee,
            terminology: program.terminology,
            sort_order: program.sort_order,
            updated_at: new Date().toISOString(),
          };
          const { data, error } = await client
            .from("academic_programs")
            .upsert(payload, { onConflict: "slug" })
            .select("*")
            .single();
          if (error) throw error;
          invalidateQueryCache("programs:");
          return data as AcademicProgram;
        }),
      () => null
    );
  },

  async updateAcademicProgram(
    idOrSlug: string,
    updates: Partial<AcademicProgram>
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const payload: Record<string, unknown> = {
          updated_at: new Date().toISOString(),
        };
        if (updates.name !== undefined) payload.name = updates.name;
        if (updates.short_label !== undefined) payload.short_label = updates.short_label;
        if (updates.tier_category !== undefined) payload.tier_category = updates.tier_category;
        if (updates.is_enabled !== undefined) payload.is_enabled = updates.is_enabled;
        if (updates.term_type !== undefined) payload.term_type = updates.term_type;
        if (updates.term_labels !== undefined) payload.term_labels = updates.term_labels;
        if (updates.default_credit_mode !== undefined) {
          payload.default_credit_mode = updates.default_credit_mode;
        }
        if (updates.min_credits !== undefined) payload.min_credits = updates.min_credits;
        if (updates.max_credits !== undefined) payload.max_credits = updates.max_credits;
        if (updates.honor_max_credits !== undefined) {
          payload.honor_max_credits = updates.honor_max_credits;
        }
        if (updates.grading_scale !== undefined) payload.grading_scale = updates.grading_scale;
        if (updates.board_exam_name !== undefined) {
          payload.board_exam_name = updates.board_exam_name;
        }
        if (updates.required_prior_exams !== undefined) {
          payload.required_prior_exams = updates.required_prior_exams;
        }
        if (updates.billing_model !== undefined) payload.billing_model = updates.billing_model;
        if (updates.default_tuition_amount !== undefined) {
          payload.default_tuition_amount = updates.default_tuition_amount;
        }
        if (updates.per_credit_rate !== undefined) {
          payload.per_credit_rate = updates.per_credit_rate;
        }
        if (updates.base_term_fee !== undefined) payload.base_term_fee = updates.base_term_fee;
        if (updates.terminology !== undefined) payload.terminology = updates.terminology;
        if (updates.sort_order !== undefined) payload.sort_order = updates.sort_order;

        const query = isUuid(idOrSlug)
          ? client.from("academic_programs").update(payload).eq("id", idOrSlug)
          : client.from("academic_programs").update(payload).eq("slug", idOrSlug);
        const { error } = await query;
        if (error) throw error;
        invalidateQueryCache("programs:");
        return true;
      },
      () => false
    );
  },

  async deleteAcademicProgram(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("academic_programs")
          .delete()
          .eq("id", id)
          .eq("is_built_in", false);
        if (error) throw error;
        invalidateQueryCache("programs:");
        return true;
      },
      () => false
    );
  },

  async uploadInstitutionLogo(file: File): Promise<string | null> {
    const client = getSupabaseClient();
    if (!client) return null;
    try {
      const ext = file.name.split(".").pop() || "png";
      const path = `branding/institution-logo-${Date.now()}.${ext}`;
      const primary = await client.storage
        .from("avatars")
        .upload(path, file, { upsert: true, cacheControl: "3600" });

      if (!primary.error && primary.data) {
        const { data: pub } = client.storage
          .from("avatars")
          .getPublicUrl(primary.data.path);
        return pub.publicUrl;
      }

      const fallback = await client.storage
        .from("academic-documents")
        .upload(path, file, { upsert: true, cacheControl: "3600" });

      if (!fallback.error && fallback.data) {
        const signed = await client.storage
          .from("academic-documents")
          .createSignedUrl(fallback.data.path, 60 * 60 * 24 * 365);
        if (signed.data?.signedUrl) return signed.data.signedUrl;
        const { data: pub } = client.storage
          .from("academic-documents")
          .getPublicUrl(fallback.data.path);
        return pub.publicUrl;
      }
      return null;
    } catch {
      return null;
    }
  },

  /** SWR-cached departments fetch (30s fresh, 5m stale-while-revalidate) */
  async fetchDepartments(fallback: () => Department[]): Promise<Department[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "departments:all",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("departments")
                .select("*")
                .order("code", { ascending: true });
              if (error) throw error;
              return (data as Department[]) || [];
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 300_000 }
    );
  },

  /** SWR-cached semesters fetch */
  async fetchSemesters(fallback: () => Semester[]): Promise<Semester[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "semesters:all",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("semesters")
                .select("*")
                .order("order_index", { ascending: true });
              if (error) throw error;
              return (data as Semester[]) || [];
            }),
          fallback
        ),
      { ttlMs: 60_000, staleMs: 300_000 }
    );
  },

  /** SWR-cached subjects fetch per department */
  async fetchSubjects(
    departmentId: string | undefined,
    fallback: () => Subject[]
  ): Promise<Subject[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      `subjects:${departmentId || "all"}`,
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              let query = client.from("subjects").select("*").order("code", { ascending: true });
              if (departmentId && isUuid(departmentId)) {
                query = query.eq("department_id", departmentId);
              }
              const { data, error } = await query;
              if (error) throw error;
              return (data as Subject[]) || [];
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 300_000 }
    );
  },

  /** Cursor-paginated profiles query (O(log N) keyset pagination instead of OFFSET) */
  async fetchProfilesPage(
    options: { departmentId?: string; status?: string; cursorCreatedAt?: string; limit?: number },
    fallback: () => Profile[]
  ): Promise<{ items: Profile[]; nextCursor: string | null }> {
    const client = getSupabaseClient();
    const limit = options.limit ?? 50;
    if (!client) {
      return { items: fallback().slice(0, limit), nextCursor: null };
    }

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          let query = client
            .from("profiles")
            .select("*, departments:department_id(name, code), semesters:semester_id(name)")
            .order("created_at", { ascending: false })
            .limit(limit + 1);

          if (options.departmentId && options.departmentId !== "all" && isUuid(options.departmentId)) {
            query = query.eq("department_id", options.departmentId);
          }
          if (options.status && options.status !== "all") {
            query = query.eq("account_status", options.status);
          }
          if (options.cursorCreatedAt) {
            query = query.lt("created_at", options.cursorCreatedAt);
          }

          const { data, error } = await query;
          if (error) throw error;
          const rows = ((data as Record<string, unknown>[]) || []).map(normalizeProfileRow);
          const hasMore = rows.length > limit;
          const items = hasMore ? rows.slice(0, limit) : rows;
          const nextCursor = hasMore ? items[items.length - 1]?.created_at ?? null : null;
          return { items, nextCursor };
        }),
      () => ({ items: fallback().slice(0, limit), nextCursor: null })
    );
  },

  // ============================================================================
  // LIVE POSTGRES MUTATIONS (DEPARTMENTS, SUBJECTS, PROFILES)
  // ============================================================================

  async createDepartmentWithSemesters(
    data: Omit<Department, "id"> & {
      id?: string;
      semestersToSeed?: Semester[];
      termLabels?: string[];
    }
  ): Promise<Department | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    const customTermLabels =
      data.termLabels && data.termLabels.length > 0 ? data.termLabels : null;
    const totalSemesters = customTermLabels
      ? customTermLabels.length
      : clampProgramSemesters(data.total_semesters);

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          const basePayload: Record<string, unknown> = {
            ...(isUuid(data.id) ? { id: data.id } : {}),
            name: data.name,
            code: data.code.toUpperCase(),
            faculty: data.faculty || null,
            dept_admin_name: data.dept_admin_name || data.head_teacher_name || null,
            head_teacher_id: isUuid(data.head_teacher_id) ? data.head_teacher_id : null,
          };

          const richPayload: Record<string, unknown> = {
            ...basePayload,
            total_semesters: totalSemesters,
            head_teacher_name: data.head_teacher_name || null,
            office: data.office || "Academic Wing",
            status: data.status || "Accredited • Active",
            ...(isUuid(data.program_id) ? { program_id: data.program_id } : {}),
            ...(data.credit_mode ? { credit_mode: data.credit_mode } : {}),
            ...(data.min_credits !== undefined ? { min_credits: data.min_credits } : {}),
            ...(data.max_credits !== undefined ? { max_credits: data.max_credits } : {}),
            ...(data.billing_model ? { billing_model: data.billing_model } : {}),
            ...(data.monthly_tuition_fee !== undefined
              ? { monthly_tuition_fee: data.monthly_tuition_fee }
              : {}),
            ...(data.per_credit_rate !== undefined
              ? { per_credit_rate: data.per_credit_rate }
              : {}),
            ...(data.base_term_fee !== undefined
              ? { base_term_fee: data.base_term_fee }
              : {}),
          };

          let { data: inserted, error } = await client
            .from("departments")
            .insert(richPayload)
            .select("*")
            .single();

          if (error) {
            const fallbackRes = await client
              .from("departments")
              .insert(basePayload)
              .select("*")
              .single();
            inserted = fallbackRes.data;
            error = fallbackRes.error;
          }

          if (error || !inserted) throw error || new Error("Department insert failed");

          const labelsToInsert: string[] =
            customTermLabels ?? getSemestersForCount(totalSemesters);
          const semRows = labelsToInsert.map((name, idx) => {
            const seeded = data.semestersToSeed?.[idx];
            return {
              ...(seeded && isUuid(seeded.id) ? { id: seeded.id } : {}),
              department_id: inserted.id,
              name,
              order_index: idx + 1,
            };
          });
          await client.from("semesters").insert(semRows);

          invalidateQueryCache("departments:");
          invalidateQueryCache("semesters:");
          return { ...(inserted as Department), total_semesters: totalSemesters };
        }),
      () => null
    );
  },

  async updateDepartmentSemesterCount(
    deptIdOrCode: string,
    totalSemesters: number
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    const count = clampProgramSemesters(totalSemesters);

    return supabaseCircuitBreaker.execute(
      async () => {
        // Resolve department UUID if code/slug was passed
        let resolvedId = isUuid(deptIdOrCode) ? deptIdOrCode : null;
        if (!resolvedId) {
          const { data: deptRow } = await client
            .from("departments")
            .select("id")
            .ilike("code", deptIdOrCode.replace(/^dept-/i, ""))
            .maybeSingle();
          resolvedId = deptRow?.id ?? null;
        }
        if (!resolvedId) return false;

        // Best-effort update of total_semesters column (gracefully skipped if column not migrated yet)
        const { error: colErr } = await client
          .from("departments")
          .update({ total_semesters: count })
          .eq("id", resolvedId);
        if (colErr && !colErr.message?.toLowerCase().includes("total_semesters")) {
          throw colErr;
        }

        // Sync public.semesters rows for this department so count is authoritative even before column migration
        const { data: existingSems } = await client
          .from("semesters")
          .select("id, order_index")
          .eq("department_id", resolvedId);

        const existingIndices = new Set(
          (existingSems || []).map((s) => Number(s.order_index))
        );
        const targetNames = getSemestersForCount(count);
        const toInsert = targetNames
          .map((name, idx) => ({
            department_id: resolvedId!,
            name,
            order_index: idx + 1,
          }))
          .filter((row) => !existingIndices.has(row.order_index));

        if (toInsert.length > 0) {
          await client.from("semesters").insert(toInsert);
        }

        const toDeleteIds = (existingSems || [])
          .filter((s) => Number(s.order_index) > count)
          .map((s) => s.id);
        if (toDeleteIds.length > 0) {
          await client.from("semesters").delete().in("id", toDeleteIds);
        }

        invalidateQueryCache("departments:");
        invalidateQueryCache("semesters:");
        return true;
      },
      () => false
    );
  },

  async updateDepartmentHod(
    deptIdOrCode: string,
    headTeacherId: string | null,
    headTeacherName: string
  ): Promise<boolean> {
    return this.updateDepartmentDetails(deptIdOrCode, {
      head_teacher_id: headTeacherId,
      head_teacher_name: headTeacherName,
    });
  },

  async updateDepartmentDetails(
    deptIdOrCode: string,
    updates: {
      program_id?: string | null;
      credit_mode?: DepartmentCreditMode;
      min_credits?: number | null;
      max_credits?: number | null;
      billing_model?: DepartmentBillingModel;
      monthly_tuition_fee?: number | null;
      per_credit_rate?: number | null;
      base_term_fee?: number | null;
      head_teacher_id?: string | null;
      head_teacher_name?: string;
      dept_admin_name?: string | null;
      dept_admin_email?: string | null;
      office?: string | null;
      status?: "Accredited • Active" | "Pending Review";
    }
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const corePayload: Record<string, unknown> = {};
        if (updates.dept_admin_name !== undefined) {
          corePayload.dept_admin_name = updates.dept_admin_name;
        } else if (updates.head_teacher_name !== undefined) {
          corePayload.dept_admin_name = updates.head_teacher_name;
        }
        if (updates.head_teacher_id !== undefined) {
          corePayload.head_teacher_id = isUuid(updates.head_teacher_id)
            ? updates.head_teacher_id
            : null;
        }

        const richPayload: Record<string, unknown> = {
          ...corePayload,
          ...(updates.program_id !== undefined
            ? { program_id: isUuid(updates.program_id) ? updates.program_id : null }
            : {}),
          ...(updates.credit_mode !== undefined ? { credit_mode: updates.credit_mode } : {}),
          ...(updates.min_credits !== undefined ? { min_credits: updates.min_credits } : {}),
          ...(updates.max_credits !== undefined ? { max_credits: updates.max_credits } : {}),
          ...(updates.billing_model !== undefined
            ? { billing_model: updates.billing_model }
            : {}),
          ...(updates.monthly_tuition_fee !== undefined
            ? { monthly_tuition_fee: updates.monthly_tuition_fee }
            : {}),
          ...(updates.per_credit_rate !== undefined
            ? { per_credit_rate: updates.per_credit_rate }
            : {}),
          ...(updates.base_term_fee !== undefined
            ? { base_term_fee: updates.base_term_fee }
            : {}),
          ...(updates.head_teacher_name !== undefined
            ? { head_teacher_name: updates.head_teacher_name }
            : {}),
          ...(updates.dept_admin_email !== undefined
            ? { dept_admin_email: updates.dept_admin_email }
            : {}),
          ...(updates.office !== undefined ? { office: updates.office } : {}),
          ...(updates.status !== undefined ? { status: updates.status } : {}),
        };

        const runUpdate = async (payload: Record<string, unknown>) => {
          if (Object.keys(payload).length === 0) return { error: null };
          return isUuid(deptIdOrCode)
            ? client.from("departments").update(payload).eq("id", deptIdOrCode)
            : client
                .from("departments")
                .update(payload)
                .ilike("code", deptIdOrCode.replace(/^dept-/i, ""));
        };

        let { error } = await runUpdate(richPayload);
        if (error && Object.keys(corePayload).length > 0) {
          const retry = await runUpdate(corePayload);
          error = retry.error;
        }
        if (error) throw error;
        invalidateQueryCache("departments:");
        return true;
      },
      () => false
    );
  },

  async resolveOrEnsureSemesterUuid(
    departmentId: string,
    semesterIdOrName?: string | null,
    termLabels?: readonly string[]
  ): Promise<string | null> {
    const client = getSupabaseClient();
    if (!client || !isUuid(departmentId)) return null;
    if (isUuid(semesterIdOrName)) return semesterIdOrName!;

    let semName = "1st Semester";
    if (semesterIdOrName && semesterIdOrName.trim().length > 0) {
      const trimmed = semesterIdOrName.trim();
      const syntheticSlugMatch = trimmed.match(/^sem-[a-z0-9-]+-(\d+)$/i);
      if (syntheticSlugMatch) {
        const idx = parseInt(syntheticSlugMatch[1], 10);
        semName =
          termLabels && termLabels[idx - 1]
            ? termLabels[idx - 1]
            : getOrdinalSemesterName(idx);
      } else {
        semName = trimmed;
      }
    }

    const { data: existing } = await client
      .from("semesters")
      .select("id")
      .eq("department_id", departmentId)
      .eq("name", semName)
      .maybeSingle();

    if (existing?.id) return existing.id;

    const orderIndex = Math.min(20, Math.max(1, getSemesterIndex(semName, termLabels)));
    const { data: created } = await client
      .from("semesters")
      .insert({
        department_id: departmentId,
        name: semName,
        order_index: orderIndex,
      })
      .select("id")
      .maybeSingle();

    invalidateQueryCache("semesters:");
    return created?.id ?? null;
  },

  async createSubject(
    data: Omit<Subject, "id"> & { id?: string; semester_name?: string; termLabels?: readonly string[] }
  ): Promise<Subject | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          let resolvedDeptId = isUuid(data.department_id) ? data.department_id : null;
          if (!resolvedDeptId && data.department_id) {
            const { data: deptRow } = await client
              .from("departments")
              .select("id")
              .ilike("code", data.department_id.replace(/^dept-/i, ""))
              .maybeSingle();
            resolvedDeptId = deptRow?.id ?? null;
          }
          if (!resolvedDeptId) return null;

          const resolvedSemId = await this.resolveOrEnsureSemesterUuid(
            resolvedDeptId,
            data.semester_name || data.semester_id,
            data.termLabels
          );
          if (!resolvedSemId) return null;

          const corePayload = {
            ...(isUuid(data.id) ? { id: data.id } : {}),
            department_id: resolvedDeptId,
            semester_id: resolvedSemId,
            code: data.code.toUpperCase(),
            title: data.title,
            credit: data.credit,
            type: data.type || "Theory",
            assigned_teacher_id: isUuid(data.assigned_teacher_id)
              ? data.assigned_teacher_id
              : null,
            assigned_teacher_name: data.assigned_teacher_name || null,
          };

          const richPayload = {
            ...corePayload,
            credit_mode: data.credit_mode || "closed",
            is_optional_subject: Boolean(data.is_optional_subject ?? false),
          };

          let { data: inserted, error } = await client
            .from("subjects")
            .insert(richPayload)
            .select("*")
            .single();

          if (error) {
            const fallbackRes = await client
              .from("subjects")
              .insert(corePayload)
              .select("*")
              .single();
            inserted = fallbackRes.data;
            error = fallbackRes.error;
          }

          if (error) throw error;
          invalidateQueryCache("subjects:");
          return inserted as Subject;
        }),
      () => null
    );
  },

  async updateSubject(id: string, updates: Partial<Subject>): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("subjects")
          .update({
            ...(updates.title !== undefined ? { title: updates.title } : {}),
            ...(updates.code !== undefined ? { code: updates.code } : {}),
            ...(updates.credit !== undefined ? { credit: updates.credit } : {}),
            ...(updates.type !== undefined ? { type: updates.type } : {}),
            ...(updates.credit_mode !== undefined ? { credit_mode: updates.credit_mode } : {}),
            ...(updates.is_optional_subject !== undefined
              ? { is_optional_subject: updates.is_optional_subject }
              : {}),
            ...(updates.assigned_teacher_id !== undefined
              ? {
                  assigned_teacher_id: isUuid(updates.assigned_teacher_id)
                    ? updates.assigned_teacher_id
                    : null,
                }
              : {}),
            ...(updates.assigned_teacher_name !== undefined
              ? { assigned_teacher_name: updates.assigned_teacher_name }
              : {}),
          })
          .eq("id", id);
        if (error) throw error;
        invalidateQueryCache("subjects:");
        return true;
      },
      () => false
    );
  },

  async deleteSubject(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("subjects").delete().eq("id", id);
        if (error) throw error;
        invalidateQueryCache("subjects:");
        return true;
      },
      () => false
    );
  },

  async deleteDepartment(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("departments").delete().eq("id", id);
        if (error) throw error;
        invalidateQueryCache("departments:");
        invalidateQueryCache("semesters:");
        invalidateQueryCache("subjects:");
        return true;
      },
      () => false
    );
  },

  async deleteSemester(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("semesters").delete().eq("id", id);
        if (error) throw error;
        invalidateQueryCache("semesters:");
        invalidateQueryCache("subjects:");
        return true;
      },
      () => false
    );
  },

  async updateProfileStatus(
    id: string,
    updates: {
      is_approved?: boolean;
      account_status?: "active" | "pending" | "suspended" | "rejected";
      rejection_reason?: string | null;
      reviewed_at?: string | null;
      reviewed_by?: string | null;
    }
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("profiles").update(updates).eq("id", id);
        if (error) throw error;
        invalidateQueryCache("profiles:");
        return true;
      },
      () => false
    );
  },

  async deleteProfile(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("profiles").delete().eq("id", id);
        if (error) throw error;
        invalidateQueryCache("profiles:");
        return true;
      },
      () => false
    );
  },

  async updateProfileHolds(
    id: string,
    updates: { academic_hold?: boolean; financial_hold?: boolean; hold_reason?: string | null }
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("profiles").update(updates).eq("id", id);
        if (error) throw error;
        invalidateQueryCache("profiles:");
        return true;
      },
      () => false
    );
  },

  async updateProfileDetails(
    id: string,
    updates: Partial<Profile>
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const row: Record<string, unknown> = {};
        if (updates.full_name !== undefined) row.full_name = updates.full_name;
        if (updates.role !== undefined) row.role = updates.role;
        if (updates.admin_role !== undefined) row.admin_role = updates.admin_role;
        if (updates.program_id !== undefined) {
          row.program_id = isUuid(updates.program_id) ? updates.program_id : null;
        }
        if (updates.program_name !== undefined) row.program_name = updates.program_name;
        if (updates.academic_group !== undefined) row.academic_group = updates.academic_group;
        if (updates.section_name !== undefined) row.section_name = updates.section_name;
        if (updates.shift_name !== undefined) row.shift_name = updates.shift_name;
        if (updates.undergrad_dossier !== undefined) {
          row.undergrad_dossier = updates.undergrad_dossier;
        }
        if (updates.teacher_code !== undefined) row.teacher_code = updates.teacher_code;
        if (updates.student_id !== undefined) row.student_id = updates.student_id;
        if (updates.assigned_courses !== undefined) {
          row.assigned_courses = updates.assigned_courses;
        }

        let resolvedDeptId: string | null | undefined = undefined;
        if (updates.department_id !== undefined) {
          if (!updates.department_id || updates.department_id === "all") {
            resolvedDeptId = null;
          } else if (isUuid(updates.department_id)) {
            resolvedDeptId = updates.department_id;
          } else {
            const { data: deptRow } = await client
              .from("departments")
              .select("id")
              .ilike("code", updates.department_id.replace(/^dept-/i, ""))
              .maybeSingle();
            resolvedDeptId = deptRow?.id ?? null;
          }
          row.department_id = resolvedDeptId;
        }

        if (updates.semester_id !== undefined || updates.semester_name !== undefined) {
          if (updates.role && updates.role !== "student") {
            row.semester_id = null;
          } else if (isUuid(updates.semester_id)) {
            row.semester_id = updates.semester_id;
          } else {
            let deptUuid = resolvedDeptId;
            if (!deptUuid) {
              const { data: existingProf } = await client
                .from("profiles")
                .select("department_id")
                .eq("id", id)
                .maybeSingle();
              deptUuid = existingProf?.department_id ?? null;
            }
            if (deptUuid && isUuid(deptUuid)) {
              row.semester_id = await this.resolveOrEnsureSemesterUuid(
                deptUuid,
                updates.semester_name || updates.semester_id
              );
            }
          }
        }

        if (Object.keys(row).length === 0) return true;
        let { error } = await client.from("profiles").update(row).eq("id", id);
        if (error && (row.admin_role !== undefined || row.assigned_courses !== undefined)) {
          delete row.admin_role;
          delete row.assigned_courses;
          if (Object.keys(row).length > 0) {
            const retry = await client.from("profiles").update(row).eq("id", id);
            error = retry.error;
          } else {
            error = null;
          }
        }
        if (error) throw error;
        invalidateQueryCache("profiles:");
        return true;
      },
      () => false
    );
  },

  async sendPasswordReset(email: string): Promise<{ ok: boolean; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: true };
    try {
      const origin = typeof window !== "undefined" ? window.location.origin : "";
      const { error } = await client.auth.resetPasswordForEmail(
        email.trim().toLowerCase(),
        origin ? { redirectTo: `${origin}/forgot-password` } : undefined
      );
      if (error) return { ok: false, error: error.message };
      return { ok: true };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : "Failed to dispatch reset email.",
      };
    }
  },

  async setTemporaryPasswordForUser(params: {
    userId: string;
    email: string;
    tempPassword: string;
  }): Promise<{ ok: boolean; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: true };
    try {
      const { data: sessionData } = await client.auth.getSession();
      const accessToken = sessionData.session?.access_token;
      if (!accessToken) {
        return {
          ok: false,
          error: "Active Supabase admin session required. Please sign in as Admin first.",
        };
      }

      const res = await fetch("/api/admin/users/reset-password", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${accessToken}`,
        },
        body: JSON.stringify(params),
      });
      const json = (await res.json().catch(() => ({}))) as { ok?: boolean; error?: string };
      if (!res.ok || !json.ok) {
        return {
          ok: false,
          error: json.error || "Unable to set temporary password.",
        };
      }
      return { ok: true };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : "Network error while setting temporary password.",
      };
    }
  },

  async updateSelfProfile(
    id: string,
    updates: { full_name?: string; phone?: string; emergency_phone?: string }
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("profiles")
          .update({
            ...(updates.full_name !== undefined ? { full_name: updates.full_name } : {}),
            ...(updates.phone !== undefined ? { phone: updates.phone } : {}),
            ...(updates.emergency_phone !== undefined
              ? { emergency_phone: updates.emergency_phone }
              : {}),
          })
          .eq("id", id);
        if (error) throw error;
        invalidateQueryCache("profiles:");
        return true;
      },
      () => false
    );
  },

  async updateUserPassword(
    newPassword: string
  ): Promise<{ ok: boolean; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: true };
    try {
      const { error } = await client.auth.updateUser({ password: newPassword });
      if (error) return { ok: false, error: error.message };
      return { ok: true };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : "Could not update password.",
      };
    }
  },

  async provisionInvitedUser(
    payload: Omit<Profile, "id" | "created_at">,
    deptCode: string,
    tempPassword: string = "UniCampus#2026"
  ): Promise<{ profile: Profile | null; tempPassword: string; error: string | null }> {
    const adminClient = getSupabaseClient();
    const ephemeralAuth = createEphemeralAuthClient();
    if (!adminClient || !ephemeralAuth) {
      return { profile: null, tempPassword, error: "Supabase is not configured." };
    }

    try {
      const normalizedEmail = payload.email.trim().toLowerCase();
      const { data: signUpData, error: signUpErr } = await ephemeralAuth.auth.signUp({
        email: normalizedEmail,
        password: tempPassword,
        options: {
          data: {
            full_name: payload.full_name,
            role: payload.role,
          },
        },
      });

      if (signUpErr || !signUpData.user) {
        return {
          profile: null,
          tempPassword,
          error: signUpErr?.message || "Could not create Supabase Auth user.",
        };
      }

      const userId = signUpData.user.id;
      let resolvedDeptId: string | null = isUuid(payload.department_id)
        ? payload.department_id
        : null;
      if (!resolvedDeptId && deptCode && deptCode.toLowerCase() !== "it" && deptCode.toLowerCase() !== "all") {
        const { data: deptRow } = await adminClient
          .from("departments")
          .select("id")
          .ilike("code", deptCode)
          .maybeSingle();
        resolvedDeptId = deptRow?.id ?? null;
      }

      let resolvedSemId: string | null = null;
      if (payload.role === "student" && resolvedDeptId) {
        resolvedSemId = await this.resolveOrEnsureSemesterUuid(
          resolvedDeptId,
          payload.semester_name || payload.semester_id || "1st Semester"
        );
      }

      let studentId = payload.student_id;
      let teacherCode = payload.teacher_code;
      if (
        (payload.role === "student" && !studentId) ||
        (payload.role === "teacher" && !teacherCode)
      ) {
        const atomicId = await this.generateAtomicAcademicId(
          payload.role === "teacher" ? "teacher" : "student",
          deptCode || "GEN",
          2026
        );
        if (atomicId) {
          if (payload.role === "student") studentId = atomicId;
          if (payload.role === "teacher") teacherCode = atomicId;
        }
      }

      const insertRow = {
        id: userId,
        full_name: payload.full_name,
        email: normalizedEmail,
        role: payload.role,
        program_id: isUuid(payload.program_id) ? payload.program_id : null,
        department_id: resolvedDeptId,
        semester_id: resolvedSemId,
        academic_group: payload.academic_group || null,
        section_name: payload.section_name || "Section A",
        shift_name: payload.shift_name || "Morning",
        student_id: payload.role === "student" ? studentId : null,
        teacher_code: payload.role !== "student" ? teacherCode : null,
        avatar_url: payload.avatar_url || null,
        is_approved: true,
        account_status: "active",
      };

      // Try writing via verified Admin session first; fall back to newly created user's session if present
      let { data: inserted, error: insertErr } = await adminClient
        .from("profiles")
        .upsert(insertRow, { onConflict: "id" })
        .select("*, departments:department_id(name, code), semesters:semester_id(name)")
        .maybeSingle();

      if (insertErr && signUpData.session) {
        const fallbackUpsert = await ephemeralAuth
          .from("profiles")
          .upsert(insertRow, { onConflict: "id" })
          .select("*")
          .maybeSingle();
        inserted = fallbackUpsert.data;
        insertErr = fallbackUpsert.error;
      }

      invalidateQueryCache("profiles:");
      const constructed: Profile = inserted
        ? normalizeProfileRow(inserted as Record<string, unknown>)
        : {
            ...payload,
            id: userId,
            department_id: resolvedDeptId || payload.department_id,
            semester_id: resolvedSemId,
            student_id: payload.role === "student" ? studentId : null,
            teacher_code: payload.role !== "student" ? teacherCode : null,
            is_approved: true,
            account_status: "active",
            created_at: new Date().toISOString(),
          };

      return {
        profile: constructed,
        tempPassword,
        error: insertErr ? insertErr.message : null,
      };
    } catch (err) {
      return {
        profile: null,
        tempPassword,
        error: err instanceof Error ? err.message : "Failed to provision invited user.",
      };
    }
  },

  // ============================================================================
  // NOTICES (public.notices)
  // ============================================================================

  async fetchNotices<T = Notice>(fallback: () => T[]): Promise<T[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "notices:all",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("notices")
                .select("*")
                .order("pinned", { ascending: false })
                .order("created_at", { ascending: false })
                .limit(100);
              if (error) throw error;
              return (data ?? []) as T[];
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async createNotice(notice: Notice): Promise<Notice | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          const { data, error } = await client
            .from("notices")
            .insert({
              ...(isUuid(notice.id) ? { id: notice.id } : {}),
              title: notice.title,
              body: notice.body,
              category: notice.category || "Academics",
              target_role: notice.target_role || "all",
              department_id: isUuid(notice.department_id) ? notice.department_id : null,
              department_name: notice.department_name || "Campus Wide",
              attachments: notice.attachments || [],
              pinned: Boolean(notice.pinned),
              author_name: notice.author_name || "University Registrar",
              views: notice.views ?? 0,
            })
            .select("*")
            .single();
          if (error) throw error;
          invalidateQueryCache("notices:");
          return data as Notice;
        }),
      () => null
    );
  },

  async updateNotice(id: string, updates: Partial<Notice>): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("notices")
          .update({
            ...(updates.title !== undefined ? { title: updates.title } : {}),
            ...(updates.body !== undefined ? { body: updates.body } : {}),
            ...(updates.category !== undefined ? { category: updates.category } : {}),
            ...(updates.target_role !== undefined ? { target_role: updates.target_role } : {}),
            ...(updates.department_id !== undefined
              ? { department_id: isUuid(updates.department_id) ? updates.department_id : null }
              : {}),
            ...(updates.department_name !== undefined ? { department_name: updates.department_name } : {}),
            ...(updates.attachments !== undefined ? { attachments: updates.attachments } : {}),
            ...(updates.pinned !== undefined ? { pinned: updates.pinned } : {}),
            ...(updates.views !== undefined ? { views: updates.views } : {}),
          })
          .eq("id", id);
        if (error) throw error;
        invalidateQueryCache("notices:");
        return true;
      },
      () => false
    );
  },

  async deleteNotice(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("notices").delete().eq("id", id);
        if (error) throw error;
        invalidateQueryCache("notices:");
        return true;
      },
      () => false
    );
  },

  async bulkDeleteNotices(ids: string[]): Promise<boolean> {
    const client = getSupabaseClient();
    const validIds = ids.filter((id) => isUuid(id));
    if (!client || validIds.length === 0) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("notices").delete().in("id", validIds);
        if (error) throw error;
        invalidateQueryCache("notices:");
        return true;
      },
      () => false
    );
  },

  // ============================================================================
  // CLASS ROUTINES (public.class_routines)
  // ============================================================================

  async fetchRoutineSlots<T = ClassRoutine>(fallback: () => T[]): Promise<T[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "routine:all",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("class_routines")
                .select("*")
                .order("day_of_week", { ascending: true })
                .order("start_time", { ascending: true })
                .limit(200);
              if (error) throw error;
              return (data ?? []) as T[];
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async createRoutine(row: ClassRoutine): Promise<ClassRoutine | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          const dayNum = Math.min(6, Math.max(0, Number(row.day_of_week) || 0));
          const buildPayload = (day: number) => ({
            ...(isUuid(row.id) ? { id: row.id } : {}),
            subject_code: row.subject_code,
            subject_title: row.subject_title,
            day_of_week: day,
            start_time: row.start_time,
            end_time: row.end_time,
            room: row.room,
            section: row.section || "Section A",
            teacher_name: row.teacher_name,
            teacher_id: isUuid(row.teacher_id) ? row.teacher_id : null,
            department_name: row.department_name,
            semester_name: row.semester_name,
          });

          let { data, error } = await client
            .from("class_routines")
            .insert(buildPayload(dayNum))
            .select("*")
            .single();

          if (error && dayNum > 4) {
            const retry = await client
              .from("class_routines")
              .insert(buildPayload(4))
              .select("*")
              .single();
            data = retry.data;
            error = retry.error;
          }
          if (error) throw error;
          invalidateQueryCache("routine:");
          return data as ClassRoutine;
        }),
      () => null
    );
  },

  async updateRoutine(id: string, updates: Partial<ClassRoutine>): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("class_routines")
          .update({
            ...(updates.subject_code !== undefined ? { subject_code: updates.subject_code } : {}),
            ...(updates.subject_title !== undefined ? { subject_title: updates.subject_title } : {}),
            ...(updates.day_of_week !== undefined
              ? { day_of_week: Math.min(6, Math.max(0, Number(updates.day_of_week) || 0)) }
              : {}),
            ...(updates.start_time !== undefined ? { start_time: updates.start_time } : {}),
            ...(updates.end_time !== undefined ? { end_time: updates.end_time } : {}),
            ...(updates.room !== undefined ? { room: updates.room } : {}),
            ...(updates.section !== undefined ? { section: updates.section } : {}),
            ...(updates.teacher_name !== undefined ? { teacher_name: updates.teacher_name } : {}),
            ...(updates.teacher_id !== undefined
              ? { teacher_id: isUuid(updates.teacher_id) ? updates.teacher_id : null }
              : {}),
            ...(updates.department_name !== undefined ? { department_name: updates.department_name } : {}),
            ...(updates.semester_name !== undefined ? { semester_name: updates.semester_name } : {}),
          })
          .eq("id", id);
        if (error) throw error;
        invalidateQueryCache("routine:");
        return true;
      },
      () => false
    );
  },

  async deleteRoutine(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("class_routines").delete().eq("id", id);
        if (error) throw error;
        invalidateQueryCache("routine:");
        return true;
      },
      () => false
    );
  },

  async publishRoutines(routines: ClassRoutine[]): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || routines.length === 0) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const buildRows = (maxDay: number) =>
          routines.map((row) => ({
            id: isUuid(row.id) ? row.id : generateClientUuid(),
            subject_code: row.subject_code,
            subject_title: row.subject_title,
            day_of_week: Math.min(maxDay, Math.max(0, Number(row.day_of_week) || 0)),
            start_time: row.start_time,
            end_time: row.end_time,
            room: row.room,
            section: row.section || "Section A",
            teacher_name: row.teacher_name,
            teacher_id: isUuid(row.teacher_id) ? row.teacher_id : null,
            department_name: row.department_name,
            semester_name: row.semester_name,
          }));

        let { error } = await client
          .from("class_routines")
          .upsert(buildRows(6), { onConflict: "id" });

        if (error && routines.some((r) => Number(r.day_of_week) > 4)) {
          const retry = await client
            .from("class_routines")
            .upsert(buildRows(4), { onConflict: "id" });
          error = retry.error;
        }
        if (error) throw error;
        invalidateQueryCache("routine:");
        return true;
      },
      () => false
    );
  },

  // ============================================================================
  // PAYMENTS & TEACHER WAGES (public.payments, public.teacher_wages)
  // ============================================================================

  async fetchFinanceTransactions<T = PaymentTransaction>(fallback: () => T[]): Promise<T[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "finance:transactions",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("payments")
                .select("*")
                .order("created_at", { ascending: false })
                .limit(200);
              if (error) throw error;
              return ((data ?? []) as Record<string, unknown>[]).map((row) => ({
                ...row,
                amount: Number(row.amount || 0),
              })) as T[];
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async createPayment(txn: PaymentTransaction): Promise<PaymentTransaction | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          const buildRow = (method: PaymentMethod) => ({
            ...(isUuid(txn.id) ? { id: txn.id } : {}),
            transaction_id: txn.transaction_id,
            user_name: txn.user_name,
            student_id: txn.student_id || null,
            user_id: isUuid(txn.user_id) ? txn.user_id : null,
            department_name: txn.department_name,
            semester_name: txn.semester_name,
            ...(txn.billing_period !== undefined ? { billing_period: txn.billing_period } : {}),
            ...(txn.enrolled_credits !== undefined
              ? { enrolled_credits: txn.enrolled_credits }
              : {}),
            ...(txn.per_credit_rate !== undefined
              ? { per_credit_rate: txn.per_credit_rate }
              : {}),
            type: txn.type,
            amount: txn.amount,
            payment_method: method,
            status: txn.status,
            receipt_number: txn.receipt_number,
          });

          let { data, error } = await client
            .from("payments")
            .insert(buildRow(txn.payment_method))
            .select("*")
            .single();

          // Fallback to 'Card' if DB constraint predates adding 'SSLCommerz'
          if (error && txn.payment_method === "SSLCommerz") {
            const retry = await client
              .from("payments")
              .insert(buildRow("Card"))
              .select("*")
              .single();
            data = retry.data;
            error = retry.error;
          }

          if (error) throw error;
          invalidateQueryCache("finance:");
          return data as PaymentTransaction;
        }),
      () => null
    );
  },

  async updatePayment(
    id: string,
    updates: Partial<Pick<PaymentTransaction, "amount" | "status" | "payment_method">>
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("payments")
          .update({
            ...(updates.amount !== undefined ? { amount: updates.amount } : {}),
            ...(updates.status !== undefined ? { status: updates.status } : {}),
            ...(updates.payment_method !== undefined
              ? { payment_method: updates.payment_method }
              : {}),
          })
          .eq("id", id);
        if (error) throw error;
        invalidateQueryCache("finance:");
        return true;
      },
      () => false
    );
  },

  async fetchTeacherWages(fallback: () => TeacherWage[]): Promise<TeacherWage[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "finance:wages",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("teacher_wages")
                .select("*")
                .order("created_at", { ascending: false })
                .limit(200);
              if (error) throw error;
              return ((data ?? []) as Record<string, unknown>[]).map((w) => ({
                ...w,
                base_amount: Number(w.base_amount || 0),
                allowances: Number(w.allowances || 0),
                deductions: Number(w.deductions || 0),
                net_amount: Number(w.net_amount || 0),
              })) as TeacherWage[];
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async updateTeacherWage(
    id: string,
    updates: Partial<TeacherWage>
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("teacher_wages")
          .update({
            ...(updates.status !== undefined ? { status: updates.status } : {}),
            ...(updates.payment_method !== undefined ? { payment_method: updates.payment_method } : {}),
            ...(updates.disbursed_at !== undefined ? { disbursed_at: updates.disbursed_at } : {}),
            ...(updates.transaction_id !== undefined ? { transaction_id: updates.transaction_id } : {}),
          })
          .eq("id", id);
        if (error) throw error;
        invalidateQueryCache("finance:wages");
        return true;
      },
      () => false
    );
  },

  async createTeacherWagesBatch(wages: TeacherWage[]): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || wages.length === 0) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const rows = wages.map((w) => ({
          ...(isUuid(w.id) ? { id: w.id } : { id: generateClientUuid() }),
          teacher_name: w.teacher_name,
          teacher_code: w.teacher_code,
          teacher_id: isUuid(w.teacher_id) ? w.teacher_id : null,
          department_name: w.department_name,
          month: w.month,
          base_amount: w.base_amount,
          allowances: w.allowances,
          deductions: w.deductions,
          net_amount: w.net_amount,
          status: w.status,
          payment_method: w.payment_method,
          disbursed_at: w.disbursed_at,
          transaction_id: w.transaction_id,
        }));
        const { error } = await client
          .from("teacher_wages")
          .upsert(rows, { onConflict: "id" });
        if (error) throw error;
        invalidateQueryCache("finance:wages");
        return true;
      },
      () => false
    );
  },

  // ============================================================================
  // COURSE ADVISING SUBMISSIONS (public.advising_submissions)
  // ============================================================================

  async fetchAdvisingSubmissions(
    fallback: () => SyncAdvisingSubmission[]
  ): Promise<SyncAdvisingSubmission[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "advising:all",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("advising_submissions")
                .select("*")
                .order("submitted_at", { ascending: false })
                .limit(200);
              if (error) throw error;
              return ((data ?? []) as Record<string, unknown>[]).map((row) => ({
                id: String(row.id),
                studentId: String(row.student_id || ""),
                studentName: String(row.student_name || ""),
                departmentCode: String(row.department_code || "CSE"),
                semesterName: String(row.semester_name || "1st Semester"),
                cgpa: Number(row.cgpa || 0),
                maxCredits: Number(row.max_credits || 21),
                items: Array.isArray(row.selected_courses)
                  ? (row.selected_courses as SyncAdvisingItem[])
                  : [],
                status: (row.status as SyncAdvisingSubmission["status"]) || "draft",
                submittedAt: String(row.submitted_at || row.created_at || new Date().toISOString()),
                reviewedAt: row.reviewed_at ? String(row.reviewed_at) : null,
                reviewedBy: row.advisor_name ? String(row.advisor_name) : null,
                advisorNote: row.advisor_note ? String(row.advisor_note) : null,
              }));
            }),
          fallback
        ),
      { ttlMs: 20_000, staleMs: 120_000 }
    );
  },

  async upsertAdvisingSubmission(
    record: SyncAdvisingSubmission,
    studentProfileId?: string | null,
    departmentId?: string | null
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        let resolvedStudentUuid = isUuid(studentProfileId) ? studentProfileId : null;
        if (!resolvedStudentUuid) {
          const { data: sessionData } = await client.auth.getSession();
          if (sessionData.session?.user?.id) {
            resolvedStudentUuid = sessionData.session.user.id;
          }
        }
        const row = {
          ...(isUuid(record.id) ? { id: record.id } : {}),
          student_profile_id: resolvedStudentUuid,
          student_id: record.studentId,
          student_name: record.studentName,
          department_id: isUuid(departmentId) ? departmentId : null,
          department_code: record.departmentCode,
          semester_name: record.semesterName,
          cgpa: record.cgpa,
          max_credits: record.maxCredits,
          selected_courses: record.items,
          status: record.status,
          advisor_name: record.reviewedBy || null,
          advisor_note: record.advisorNote || null,
          submitted_at: record.submittedAt,
          reviewed_at: record.reviewedAt || null,
        };
        const { error } = await client
          .from("advising_submissions")
          .upsert(row, { onConflict: "id" });
        if (error) throw error;
        invalidateQueryCache("advising:");
        return true;
      },
      () => false
    );
  },

  async updateAdvisingDecision(
    id: string,
    status: "approved" | "revision_requested",
    advisorName: string,
    advisorNote: string,
    advisorId?: string | null
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("advising_submissions")
          .update({
            status,
            advisor_name: advisorName,
            advisor_note: advisorNote,
            ...(isUuid(advisorId) ? { advisor_id: advisorId } : {}),
            reviewed_at: new Date().toISOString(),
          })
          .eq("id", id);
        if (error) throw error;
        invalidateQueryCache("advising:");
        return true;
      },
      () => false
    );
  },

  // ============================================================================
  // ASSIGNMENTS & SUBMISSIONS (public.assignments, public.assignment_submissions)
  // ============================================================================

  async fetchAssignments(
    fallback: () => SyncCourseAssignment[]
  ): Promise<SyncCourseAssignment[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "assignments:all",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("assignments")
                .select("*")
                .order("due_date", { ascending: true })
                .limit(100);
              if (error) throw error;
              return ((data ?? []) as Record<string, unknown>[]).map((row) => ({
                id: String(row.id),
                courseCode: String(row.course_code || ""),
                courseTitle: String(row.course_title || ""),
                title: String(row.title || ""),
                description: String(row.description || ""),
                type: (row.type as SyncCourseAssignment["type"]) || "Assignment",
                dueDate: String(row.due_date || ""),
                maxMarks: Number(row.max_marks || 20),
                instructorName: String(row.instructor_name || ""),
                attachmentName: row.attachment_url ? String(row.attachment_url) : undefined,
                createdAt: String(row.created_at || new Date().toISOString()),
              }));
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async createAssignment(
    asg: SyncCourseAssignment,
    instructorId?: string | null,
    departmentId?: string | null
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("assignments").insert({
          ...(isUuid(asg.id) ? { id: asg.id } : {}),
          department_id: isUuid(departmentId) ? departmentId : null,
          course_code: asg.courseCode,
          course_title: asg.courseTitle,
          title: asg.title,
          description: asg.description,
          type: asg.type,
          due_date: asg.dueDate,
          max_marks: asg.maxMarks,
          instructor_id: isUuid(instructorId) ? instructorId : null,
          instructor_name: asg.instructorName,
          attachment_url: asg.attachmentName || null,
        });
        if (error) throw error;
        invalidateQueryCache("assignments:");
        return true;
      },
      () => false
    );
  },

  async deleteAssignment(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("assignments").delete().eq("id", id);
        if (error) throw error;
        invalidateQueryCache("assignments:");
        return true;
      },
      () => false
    );
  },

  async fetchAssignmentSubmissions(
    fallback: () => SyncAssignmentSubmission[]
  ): Promise<SyncAssignmentSubmission[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "assignments:submissions",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("assignment_submissions")
                .select("*")
                .order("submitted_at", { ascending: false })
                .limit(200);
              if (error) throw error;
              return ((data ?? []) as Record<string, unknown>[]).map((row) => ({
                id: String(row.id),
                assignmentId: String(row.assignment_id || ""),
                studentId: String(row.student_id || ""),
                studentName: String(row.student_name || ""),
                fileName: String(row.file_name || ""),
                submissionLink: row.submission_link ? String(row.submission_link) : undefined,
                notes: row.notes ? String(row.notes) : undefined,
                submittedAt: String(row.submitted_at || row.created_at || new Date().toISOString()),
                status: (row.status as "Submitted" | "Graded") || "Submitted",
                marks: row.marks != null ? Number(row.marks) : null,
                feedback: row.feedback ? String(row.feedback) : null,
                gradedAt: row.graded_at ? String(row.graded_at) : null,
              }));
            }),
          fallback
        ),
      { ttlMs: 20_000, staleMs: 120_000 }
    );
  },

  async upsertAssignmentSubmission(
    sub: SyncAssignmentSubmission,
    studentProfileId?: string | null
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(sub.assignmentId)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        let resolvedStudentUuid = isUuid(studentProfileId) ? studentProfileId : null;
        if (!resolvedStudentUuid) {
          const { data: sessionData } = await client.auth.getSession();
          if (sessionData.session?.user?.id) {
            resolvedStudentUuid = sessionData.session.user.id;
          }
        }
        const { error } = await client.from("assignment_submissions").upsert(
          {
            ...(isUuid(sub.id) ? { id: sub.id } : {}),
            assignment_id: sub.assignmentId,
            student_profile_id: resolvedStudentUuid,
            student_id: sub.studentId,
            student_name: sub.studentName,
            file_name: sub.fileName,
            submission_link: sub.submissionLink || null,
            notes: sub.notes || null,
            status: sub.status,
            marks: sub.marks ?? null,
            feedback: sub.feedback || null,
            submitted_at: sub.submittedAt,
          },
          { onConflict: "assignment_id,student_id" }
        );
        if (error) throw error;
        invalidateQueryCache("assignments:");
        return true;
      },
      () => false
    );
  },

  async gradeAssignmentSubmission(
    id: string,
    marks: number,
    feedback: string
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("assignment_submissions")
          .update({
            status: "Graded",
            marks,
            feedback,
            graded_at: new Date().toISOString(),
          })
          .eq("id", id);
        if (error) throw error;
        invalidateQueryCache("assignments:");
        return true;
      },
      () => false
    );
  },

  // ============================================================================
  // GRADEBOOK POLICIES & AUDIT LOGS
  // ============================================================================

  async fetchGradebookPolicies(
    fallback: () => Record<string, GradebookPolicy>
  ): Promise<Record<string, GradebookPolicy>> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "gradebook:policies",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client.from("gradebook_policies").select("*");
              if (error) throw error;
              const map: Record<string, GradebookPolicy> = {};
              ((data ?? []) as GradebookPolicy[]).forEach((p) => {
                if (p.course_code) map[p.course_code] = p;
              });
              return map;
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async upsertGradebookPolicy(policy: GradebookPolicy): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("gradebook_policies").upsert(
          {
            course_code: policy.course_code,
            course_title: policy.course_title || null,
            department_id: isUuid(policy.department_id) ? policy.department_id : null,
            is_locked: Boolean(policy.is_locked),
            locked_at: policy.locked_at || null,
            locked_by: policy.locked_by || null,
            status: policy.status || (policy.is_locked ? "Locked" : "Open"),
          },
          { onConflict: "course_code" }
        );
        if (error) throw error;
        invalidateQueryCache("gradebook:");
        return true;
      },
      () => false
    );
  },

  async fetchAuditLogs(fallback: () => AuditLogItem[]): Promise<AuditLogItem[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "audit:logs",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client
                .from("audit_logs")
                .select("*")
                .order("created_at", { ascending: false })
                .limit(50);
              if (error) throw error;
              return ((data ?? []) as Record<string, unknown>[]).map((row) => ({
                id: String(row.id),
                time: "Recorded",
                timestamp: String(row.created_at || new Date().toISOString()),
                category: (row.category as AuditLogItem["category"]) || "Access",
                title: String(row.title || ""),
                description: String(row.description || ""),
                actor_name: String(row.actor_name || "System"),
                department_id: row.department_id ? String(row.department_id) : null,
                department_name: row.department_name ? String(row.department_name) : undefined,
              })) as AuditLogItem[];
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async insertAuditLog(log: AuditLogItem, actorId?: string | null): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("audit_logs").insert({
          ...(isUuid(log.id) ? { id: log.id } : {}),
          category: log.category,
          title: log.title,
          description: log.description,
          actor_id: isUuid(actorId) ? actorId : null,
          actor_name: log.actor_name,
          department_id: isUuid(log.department_id) ? log.department_id : null,
          department_name: log.department_name || null,
        });
        if (error) throw error;
        invalidateQueryCache("audit:");
        return true;
      },
      () => false
    );
  },

  // ============================================================================
  // GLOBAL INSTITUTIONAL SETTINGS (public.system_settings)
  // ============================================================================

  async fetchSystemSettings(
    fallback: () => SyncSystemSettings | null
  ): Promise<SyncSystemSettings | null> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "system_settings:global",
      () =>
        supabaseCircuitBreaker.execute(
          async () => {
            const { data, error } = await client
              .from("system_settings")
              .select("*")
              .eq("id", "global")
              .maybeSingle();
            if (error || !data) return fallback();
            const row = data as Record<string, unknown>;
            return {
              highDensityTable: Boolean(row.high_density_table ?? true),
              pushNotifications: Boolean(row.push_notifications ?? true),
              sessionTimeoutMinutes: Number(row.session_timeout_minutes ?? 45),
              maintenanceMode: Boolean(row.maintenance_mode ?? false),
              maintenanceReason: String(
                row.maintenance_reason ??
                  "Scheduled term-end grade synchronization & maintenance"
              ),
              weeklyHolidays: Array.isArray(row.weekly_holidays)
                ? (row.weekly_holidays as string[])
                : ["Fri", "Sat"],
              institutionName: row.institution_name
                ? String(row.institution_name)
                : undefined,
              institutionShortName: row.institution_short_name
                ? String(row.institution_short_name)
                : undefined,
              institutionTagline: row.institution_tagline
                ? String(row.institution_tagline)
                : undefined,
              institutionLogoUrl:
                row.institution_logo_url !== undefined
                  ? (row.institution_logo_url as string | null)
                  : undefined,
              institutionPreset: row.institution_preset
                ? (String(row.institution_preset) as InstitutionPresetKey)
                : undefined,
              academicIdFormats: Array.isArray(row.academic_id_formats)
                ? (row.academic_id_formats as unknown[])
                : undefined,
              activeStudentIdFormatId: row.active_student_id_format_id
                ? String(row.active_student_id_format_id)
                : undefined,
              activeTeacherIdFormatId: row.active_teacher_id_format_id
                ? String(row.active_teacher_id_format_id)
                : undefined,
            };
          },
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async upsertSystemSettings(
    settings: SyncSystemSettings,
    actorName?: string
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const corePayload = {
          id: "global",
          high_density_table: settings.highDensityTable,
          push_notifications: settings.pushNotifications,
          session_timeout_minutes: settings.sessionTimeoutMinutes,
          maintenance_mode: settings.maintenanceMode,
          maintenance_reason: settings.maintenanceReason,
          weekly_holidays: settings.weeklyHolidays,
          updated_by: actorName || "Admin",
          updated_at: new Date().toISOString(),
        };

        const richPayload = {
          ...corePayload,
          ...(settings.institutionName !== undefined
            ? { institution_name: settings.institutionName }
            : {}),
          ...(settings.institutionShortName !== undefined
            ? { institution_short_name: settings.institutionShortName }
            : {}),
          ...(settings.institutionTagline !== undefined
            ? { institution_tagline: settings.institutionTagline }
            : {}),
          ...(settings.institutionLogoUrl !== undefined
            ? { institution_logo_url: settings.institutionLogoUrl }
            : {}),
          ...(settings.institutionPreset !== undefined
            ? { institution_preset: settings.institutionPreset }
            : {}),
          ...(settings.academicIdFormats !== undefined
            ? { academic_id_formats: settings.academicIdFormats }
            : {}),
          ...(settings.activeStudentIdFormatId !== undefined
            ? { active_student_id_format_id: settings.activeStudentIdFormatId }
            : {}),
          ...(settings.activeTeacherIdFormatId !== undefined
            ? { active_teacher_id_format_id: settings.activeTeacherIdFormatId }
            : {}),
        };

        let { error } = await client
          .from("system_settings")
          .upsert(richPayload, { onConflict: "id" });
        if (error) {
          const retry = await client
            .from("system_settings")
            .upsert(corePayload, { onConflict: "id" });
          error = retry.error;
        }
        if (error) return false;
        invalidateQueryCache("system_settings:");
        return true;
      },
      () => false
    );
  },

  invalidate(prefix?: string): void {
    invalidateQueryCache(prefix);
  },

  // ============================================================================
  // WAVE B: COURSE MATERIALS, LIVE ATTENDANCE SESSIONS & STUDENT GRADES
  // ============================================================================

  async fetchCourseMaterials(
    fallback: () => SyncCourseMaterial[]
  ): Promise<SyncCourseMaterial[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "materials:all",
      () =>
        supabaseCircuitBreaker.execute(
          async () => {
            const { data, error } = await client
              .from("course_materials")
              .select("*")
              .order("created_at", { ascending: false })
              .limit(200);
            if (error || !data) return fallback();
            return (data as Record<string, unknown>[]).map((row) => ({
              id: String(row.id),
              departmentId: row.department_id ? String(row.department_id) : null,
              courseCode: String(row.course_code || "CSE-3101"),
              courseTitle: String(row.course_title || row.course_code || "Course"),
              title: String(row.title || "Untitled Document"),
              type: (row.type as SyncCourseMaterial["type"]) || "Slides",
              format: (row.format as SyncCourseMaterial["format"]) || "PDF",
              moduleTag: String(row.module_tag || row.type || "Course Resource"),
              fileSize: String(row.file_size || "2.4 MB"),
              fileUrl: row.file_url ? String(row.file_url) : null,
              instructorId: row.instructor_id ? String(row.instructor_id) : null,
              instructorName: String(row.instructor_name || "Department Faculty"),
              downloads: Number(row.downloads ?? 0),
              createdAt: String(row.created_at || new Date().toISOString()),
            }));
          },
          fallback
        ),
      { ttlMs: 25_000, staleMs: 180_000 }
    );
  },

  async uploadCourseMaterialFile(file: File, courseCode: string): Promise<string | null> {
    const client = getSupabaseClient();
    if (!client) return null;
    try {
      const ext = file.name.split(".").pop() || "pdf";
      const safeName = file.name
        .replace(/\.[^/.]+$/, "")
        .replace(/[^a-zA-Z0-9_-]/g, "_")
        .slice(0, 45);
      const path = `${courseCode.toLowerCase()}/${Date.now()}-${safeName}.${ext}`;

      const primary = await client.storage
        .from("course-materials")
        .upload(path, file, { upsert: true, cacheControl: "3600" });

      if (!primary.error && primary.data) {
        const { data: pub } = client.storage
          .from("course-materials")
          .getPublicUrl(primary.data.path);
        return pub.publicUrl;
      }

      const fallback = await client.storage
        .from("academic-documents")
        .upload(`materials/${path}`, file, { upsert: true, cacheControl: "3600" });

      if (!fallback.error && fallback.data) {
        const signed = await client.storage
          .from("academic-documents")
          .createSignedUrl(fallback.data.path, 60 * 60 * 24 * 365);
        if (signed.data?.signedUrl) return signed.data.signedUrl;
        const { data: pub } = client.storage
          .from("academic-documents")
          .getPublicUrl(fallback.data.path);
        return pub.publicUrl;
      }
      return null;
    } catch {
      return null;
    }
  },

  async createCourseMaterial(item: SyncCourseMaterial): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("course_materials").upsert(
          {
            ...(isUuid(item.id) ? { id: item.id } : {}),
            department_id: isUuid(item.departmentId) ? item.departmentId : null,
            course_code: item.courseCode,
            course_title: item.courseTitle,
            title: item.title,
            type: item.type,
            format: item.format,
            module_tag: item.moduleTag,
            file_size: item.fileSize,
            file_url: item.fileUrl || null,
            instructor_id: isUuid(item.instructorId) ? item.instructorId : null,
            instructor_name: item.instructorName,
            downloads: item.downloads ?? 0,
          },
          { onConflict: "id" }
        );
        if (error) return false;
        invalidateQueryCache("materials:");
        return true;
      },
      () => false
    );
  },

  async deleteCourseMaterial(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("course_materials").delete().eq("id", id);
        if (error) return false;
        invalidateQueryCache("materials:");
        return true;
      },
      () => false
    );
  },

  async incrementCourseMaterialDownloads(id: string, nextCount: number): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("course_materials")
          .update({ downloads: nextCount })
          .eq("id", id);
        if (error) return false;
        invalidateQueryCache("materials:");
        return true;
      },
      () => false
    );
  },

  async fetchActiveAttendanceSession(): Promise<{
    session: Record<string, unknown>;
    roster: unknown[];
  } | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client
          .from("attendance_sessions")
          .select("*")
          .eq("id", "active")
          .maybeSingle();
        if (error || !data) return null;
        const row = data as Record<string, unknown>;
        return {
          session: {
            sessionId: String(row.session_id || "ATT-LIVE"),
            courseCode: String(row.course_code || "CSE-3101"),
            courseName: String(row.course_title || "Course"),
            section: String(row.section || "Section A"),
            room: String(row.room || "Room 402"),
            instructor: String(row.instructor_name || "Faculty"),
            topic: String(row.topic || "Live Lecture Session"),
            dateStr: String(row.date_str || "Today"),
            currentToken: String(row.current_token || ""),
            currentPin: String(row.current_pin || ""),
            validTokens: Array.isArray(row.valid_tokens)
              ? (row.valid_tokens as string[])
              : [],
            rotationCount: Number(row.rotation_count ?? 1),
            expiresAt: Number(row.expires_at ?? Date.now() + 15000),
            totalSeconds: Number(row.total_seconds ?? 15),
            isRotating: Boolean(row.is_rotating ?? true),
            isLive: Boolean(row.is_live ?? true),
            totalEnrolled: Number(row.total_enrolled ?? 0),
          },
          roster: Array.isArray(row.roster) ? row.roster : [],
        };
      },
      () => null
    );
  },

  async upsertActiveAttendanceSession(
    session: {
      sessionId: string;
      courseCode: string;
      courseName: string;
      section: string;
      room: string;
      instructor: string;
      topic: string;
      dateStr: string;
      currentToken: string;
      currentPin: string;
      validTokens: string[];
      rotationCount: number;
      expiresAt: number;
      totalSeconds: number;
      isRotating: boolean;
      isLive: boolean;
      totalEnrolled: number;
    },
    roster: unknown[]
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("attendance_sessions").upsert(
          {
            id: "active",
            session_id: session.sessionId,
            course_code: session.courseCode,
            course_title: session.courseName,
            section: session.section,
            room: session.room,
            instructor_name: session.instructor,
            topic: session.topic,
            date_str: session.dateStr,
            current_token: session.currentToken,
            current_pin: session.currentPin,
            valid_tokens: session.validTokens,
            rotation_count: session.rotationCount,
            expires_at: session.expiresAt,
            total_seconds: session.totalSeconds,
            is_rotating: session.isRotating,
            is_live: session.isLive,
            total_enrolled: session.totalEnrolled,
            roster,
            updated_at: new Date().toISOString(),
          },
          { onConflict: "id" }
        );
        return !error;
      },
      () => false
    );
  },

  async fetchStudentGrades(options?: {
    courseCode?: string;
    studentId?: string;
  }): Promise<SyncStudentGradeRow[]> {
    const client = getSupabaseClient();
    if (!client) return [];

    const cacheKey = `grades:${options?.courseCode || "all"}:${options?.studentId || "all"}`;
    return queryWithSwr(
      cacheKey,
      () =>
        supabaseCircuitBreaker.execute(
          async () => {
            let query = client
              .from("student_grades")
              .select("*")
              .order("course_code", { ascending: true });
            if (options?.courseCode) {
              query = query.eq("course_code", options.courseCode);
            }
            if (options?.studentId) {
              query = query.eq("student_id", options.studentId);
            }
            const { data, error } = await query;
            if (error || !data) return [];
            return (data as Record<string, unknown>[]).map((row) => ({
              id: String(row.id),
              studentId: String(row.student_id || ""),
              studentProfileId: row.student_profile_id ? String(row.student_profile_id) : null,
              studentName: String(row.student_name || ""),
              departmentId: row.department_id ? String(row.department_id) : null,
              semesterName: String(row.semester_name || "1st Semester"),
              courseCode: String(row.course_code || ""),
              courseTitle: String(row.course_title || ""),
              credits: Number(row.credits ?? 3),
              section: String(row.section || "Section A"),
              instructorName: String(row.instructor_name || "Department Faculty"),
              gradingScale: (row.grading_scale as GradingScale) || "cgpa_4",
              attendance: Number(row.attendance ?? 0),
              quiz: Number(row.quiz ?? 0),
              midterm: Number(row.midterm ?? 0),
              lab: Number(row.lab ?? 0),
              finalExam: Number(row.final_exam ?? 0),
              cqMarks: row.cq_marks != null ? Number(row.cq_marks) : undefined,
              mcqMarks: row.mcq_marks != null ? Number(row.mcq_marks) : undefined,
              practicalMarks:
                row.practical_marks != null ? Number(row.practical_marks) : undefined,
              classTestMarks:
                row.class_test_marks != null ? Number(row.class_test_marks) : undefined,
              total: Number(row.total ?? 0),
              gpa: Number(row.gpa ?? 0),
              letterGrade: String(row.letter_grade || "F"),
              isSubmitted: Boolean(row.is_submitted ?? false),
            }));
          },
          () => []
        ),
      { ttlMs: 20_000, staleMs: 120_000 }
    );
  },

  async upsertStudentGradesBatch(rows: SyncStudentGradeRow[]): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || rows.length === 0) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const payload = rows.map((r) => ({
          student_id: r.studentId,
          student_profile_id: isUuid(r.studentProfileId) ? r.studentProfileId : null,
          student_name: r.studentName,
          department_id: isUuid(r.departmentId) ? r.departmentId : null,
          semester_name: r.semesterName || "1st Semester",
          course_code: r.courseCode,
          course_title: r.courseTitle,
          credits: r.credits || 3.0,
          section: r.section || "Section A",
          instructor_name: r.instructorName || "Department Faculty",
          grading_scale: r.gradingScale || "cgpa_4",
          attendance: r.attendance,
          quiz: r.quiz,
          midterm: r.midterm,
          lab: r.lab,
          final_exam: r.finalExam,
          cq_marks: r.cqMarks ?? 0,
          mcq_marks: r.mcqMarks ?? 0,
          practical_marks: r.practicalMarks ?? 0,
          class_test_marks: r.classTestMarks ?? 0,
          total: r.total,
          gpa: r.gpa,
          letter_grade: r.letterGrade,
          is_submitted: r.isSubmitted,
          updated_at: new Date().toISOString(),
        }));
        const { error } = await client
          .from("student_grades")
          .upsert(payload, { onConflict: "course_code,student_id" });
        if (error) return false;
        invalidateQueryCache("grades:");
        return true;
      },
      () => false
    );
  },

  // ============================================================================
  // WAVE C: AVATARS, ASSIGNMENT SUBMISSIONS, EXTENDED PROFILE & DIRECT MESSAGES
  // ============================================================================

  async uploadAvatarFile(file: File, userId: string): Promise<string | null> {
    const client = getSupabaseClient();
    if (!client) return null;
    try {
      const ext = file.name.split(".").pop() || "png";
      const safeId = (userId || "user").replace(/[^a-zA-Z0-9_-]/g, "_");
      const path = `${safeId}/avatar-${Date.now()}.${ext}`;

      const primary = await client.storage
        .from("avatars")
        .upload(path, file, { upsert: true, cacheControl: "3600" });

      if (!primary.error && primary.data) {
        const { data: pub } = client.storage.from("avatars").getPublicUrl(primary.data.path);
        return pub.publicUrl;
      }

      const fallback = await client.storage
        .from("academic-documents")
        .upload(`avatars/${path}`, file, { upsert: true, cacheControl: "3600" });

      if (!fallback.error && fallback.data) {
        const signed = await client.storage
          .from("academic-documents")
          .createSignedUrl(fallback.data.path, 60 * 60 * 24 * 365);
        if (signed.data?.signedUrl) return signed.data.signedUrl;
        const { data: pub } = client.storage
          .from("academic-documents")
          .getPublicUrl(fallback.data.path);
        return pub.publicUrl;
      }
      return null;
    } catch {
      return null;
    }
  },

  async uploadAssignmentSubmissionFile(
    file: File,
    assignmentId: string,
    studentId: string
  ): Promise<string | null> {
    const client = getSupabaseClient();
    if (!client) return null;
    try {
      const ext = file.name.split(".").pop() || "pdf";
      const safeName = file.name
        .replace(/\.[^/.]+$/, "")
        .replace(/[^a-zA-Z0-9_-]/g, "_")
        .slice(0, 40);
      const safeAsg = assignmentId.replace(/[^a-zA-Z0-9_-]/g, "_");
      const safeStudent = studentId.replace(/[^a-zA-Z0-9_-]/g, "_");
      const path = `${safeAsg}/${safeStudent}-${Date.now()}-${safeName}.${ext}`;

      const primary = await client.storage
        .from("assignment-submissions")
        .upload(path, file, { upsert: true, cacheControl: "3600" });

      if (!primary.error && primary.data) {
        const { data: pub } = client.storage
          .from("assignment-submissions")
          .getPublicUrl(primary.data.path);
        return pub.publicUrl;
      }

      const fallback = await client.storage
        .from("academic-documents")
        .upload(`submissions/${path}`, file, { upsert: true, cacheControl: "3600" });

      if (!fallback.error && fallback.data) {
        const signed = await client.storage
          .from("academic-documents")
          .createSignedUrl(fallback.data.path, 60 * 60 * 24 * 365);
        if (signed.data?.signedUrl) return signed.data.signedUrl;
        const { data: pub } = client.storage
          .from("academic-documents")
          .getPublicUrl(fallback.data.path);
        return pub.publicUrl;
      }
      return null;
    } catch {
      return null;
    }
  },

  async updateExtendedProfile(
    userId: string,
    updates: {
      full_name?: string;
      phone?: string | null;
      emergency_phone?: string | null;
      avatar_url?: string | null;
      bio?: string | null;
      present_address?: string | null;
      blood_group?: string | null;
      availability_status?: string | null;
      office_room?: string | null;
      office_hours?: string | null;
      social_links?: Record<string, unknown> | null;
      payout_preferences?: Record<string, unknown> | null;
    }
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(userId)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("profiles")
          .update(updates)
          .eq("id", userId);

        if (!error) {
          invalidateQueryCache("profiles:");
          return true;
        }

        // Graceful fallback to core columns if extended columns migration hasn't run yet
        const corePayload: Record<string, unknown> = {};
        if (updates.full_name !== undefined) corePayload.full_name = updates.full_name;
        if (updates.phone !== undefined) corePayload.phone = updates.phone;
        if (updates.emergency_phone !== undefined) {
          corePayload.emergency_phone = updates.emergency_phone;
        }
        if (updates.avatar_url !== undefined) corePayload.avatar_url = updates.avatar_url;
        if (Object.keys(corePayload).length === 0) return false;

        const retry = await client
          .from("profiles")
          .update(corePayload)
          .eq("id", userId);
        if (!retry.error) {
          invalidateQueryCache("profiles:");
          return true;
        }
        return false;
      },
      () => false
    );
  },

  async fetchDirectMessages(userId: string): Promise<
    Array<{
      id: string;
      threadId: string;
      senderId: string | null;
      senderName: string;
      recipientId: string | null;
      recipientName: string;
      body: string;
      attachmentUrl: string | null;
      isRead: boolean;
      createdAt: string;
    }>
  > {
    const client = getSupabaseClient();
    if (!client || !isUuid(userId)) return [];

    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client
          .from("direct_messages")
          .select("*")
          .or(`sender_id.eq.${userId},recipient_id.eq.${userId}`)
          .order("created_at", { ascending: true })
          .limit(300);

        if (error || !data) return [];
        return (data as Record<string, unknown>[]).map((row) => ({
          id: String(row.id),
          threadId: String(row.thread_id || ""),
          senderId: row.sender_id ? String(row.sender_id) : null,
          senderName: String(row.sender_name || "Campus User"),
          recipientId: row.recipient_id ? String(row.recipient_id) : null,
          recipientName: String(row.recipient_name || "Campus User"),
          body: String(row.body || ""),
          attachmentUrl: row.attachment_url ? String(row.attachment_url) : null,
          isRead: Boolean(row.is_read ?? false),
          createdAt: String(row.created_at || new Date().toISOString()),
        }));
      },
      () => []
    );
  },

  async sendDirectMessage(payload: {
    id?: string;
    threadId: string;
    senderId: string;
    senderName: string;
    recipientId: string;
    recipientName: string;
    body: string;
    attachmentUrl?: string | null;
  }): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(payload.senderId) || !isUuid(payload.recipientId)) {
      return false;
    }

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("direct_messages").insert({
          ...(isUuid(payload.id) ? { id: payload.id } : {}),
          thread_id: payload.threadId,
          sender_id: payload.senderId,
          sender_name: payload.senderName,
          recipient_id: payload.recipientId,
          recipient_name: payload.recipientName,
          body: payload.body,
          attachment_url: payload.attachmentUrl || null,
        });
        return !error;
      },
      () => false
    );
  },
};
