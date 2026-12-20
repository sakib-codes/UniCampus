import { test, type APIRequestContext, type Page, type TestInfo } from "@playwright/test";
import type {
  AcademicProgram,
  AcademicSection,
  AbsentAlertRecord,
  AuditLogItem,
  ClassRoutine,
  Department,
  ExamTerm,
  GradebookPolicy,
  IssuedCertificate,
  Notice,
  PaymentTransaction,
  Profile,
  PromotionRecord,
  Semester,
  SemesterInvoice,
  Subject,
  TeacherWage,
} from "../../src/types/admin";
import type { AcademicIdFormat, AdminSettingsData } from "../../src/lib/adminSettings";
import type { AdvisingSubmissionRecord } from "../../src/lib/services/advisingService";
import type { ActiveAttendanceSession, StudentRosterRecord } from "../../src/lib/attendanceService";
import type { SyncStudentGradeRow } from "../../src/lib/supabase/syncBridge";
import type { StudentMarkEntry } from "../../src/components/teacher/grades/gradesData";

// ============================================================================
// Schema Guard & Storage Key Constants (Post-Phase-49)
// ============================================================================

export const AUTH_SCHEMA_VERSION_KEY = "unicampus_auth_schema_version";
export const AUTH_SCHEMA_VERSION = "v4-sandbox";
export const AUTH_STORAGE_KEY = "unicampus_auth_current_user";
export const PREVIEW_STORAGE_KEY = "unicampus_role_preview_profile";
export const SCOPE_STORAGE_KEY = "unicampus_admin_scope_dept";

export const ADMIN_SCHEMA_VERSION_KEY = "unicampus_admin_schema_version";
export const ADMIN_SCHEMA_VERSION = "v4-blank";

export const ADMIN_STORAGE_KEYS = {
  PROGRAMS: "unicampus_admin_programs",
  PROFILES: "unicampus_admin_profiles",
  DEPARTMENTS: "unicampus_admin_departments",
  SEMESTERS: "unicampus_admin_semesters",
  SUBJECTS: "unicampus_admin_subjects",
  ROUTINES: "unicampus_admin_routines",
  NOTICES: "unicampus_admin_notices",
  TRANSACTIONS: "unicampus_admin_transactions",
  WAGES: "unicampus_admin_wages",
  AUDIT_LOGS: "unicampus_admin_audit_logs",
  GRADEBOOK_POLICIES: "unicampus_admin_gradebook_policies",
} as const;

export const ADMIN_SETTINGS_STORAGE_KEY = "unicampus_admin_settings_v1";

export const BD_STORAGE_KEYS = {
  SECTIONS: "unicampus_bd_academic_sections_v1",
  EXAM_TERMS: "unicampus_bd_exam_terms_v1",
  PROMOTIONS: "unicampus_bd_promotions_v1",
  CERTIFICATES: "unicampus_bd_certificates_v1",
  ABSENT_ALERTS: "unicampus_bd_absent_alerts_v1",
} as const;

export const ATTENDANCE_SESSIONS_MAP_KEY = "unicampus_attendance_sessions_map_v3";
export const ACTIVE_ATTENDANCE_KEY = "unicampus_active_attendance_key_v3";
export const STUDENT_INVOICES_KEY = "unicampus_student_invoices";
export const ADVISING_SUBMISSIONS_KEY = "unicampus:advising-submissions-v1";
export const ALL_STUDENT_GRADES_KEY = "unicampus:all-student-grades";

export function courseGradebookKey(
  courseCode: string,
  section: string,
  examTermId?: string | null
): string {
  return `unicampus:grades:${courseCode}:${section}:${examTermId || "default"}`;
}

// ============================================================================
// Baseline Defaults (Pure Type-Safe Mirrors, Zero Runtime Src Coupling)
// ============================================================================

const DEFAULT_ACADEMIC_ID_FORMATS_SEED: AcademicIdFormat[] = [
  {
    id: "std-yy-dept-seq4",
    name: "Standard Institutional",
    role: "student",
    pattern: "{YY}-{DEPT}-{SEQ4}",
    startSeq: 1001,
    isBuiltIn: true,
  },
  {
    id: "std-yyyy-dept-seq3",
    name: "Full Year Compact",
    role: "student",
    pattern: "{YYYY}-{DEPT}-{SEQ3}",
    startSeq: 1,
    isBuiltIn: true,
  },
  {
    id: "std-dept-yy-seq4",
    name: "Department First",
    role: "student",
    pattern: "{DEPT}-{YY}-{SEQ4}",
    startSeq: 1001,
    isBuiltIn: true,
  },
  {
    id: "std-numeric-bd",
    name: "Numeric Batch-Dept-Roll",
    role: "student",
    pattern: "{YY}1-15-{SEQ4}",
    startSeq: 4401,
    isBuiltIn: true,
  },
  {
    id: "tch-fac-dept-seq4",
    name: "Standard Faculty Code",
    role: "teacher",
    pattern: "FAC-{DEPT}-{SEQ4}",
    startSeq: 1040,
    isBuiltIn: true,
  },
  {
    id: "tch-t-dept-seq3",
    name: "Compact Teacher Code",
    role: "teacher",
    pattern: "T-{DEPT}-{SEQ3}",
    startSeq: 1,
    isBuiltIn: true,
  },
  {
    id: "tch-dept-fac-seq3",
    name: "Department Faculty",
    role: "teacher",
    pattern: "{DEPT}-FAC-{SEQ3}",
    startSeq: 101,
    isBuiltIn: true,
  },
];

export const DEFAULT_ADMIN_SETTINGS_SEED: AdminSettingsData = {
  highDensityTable: true,
  pushNotifications: true,
  sessionTimeoutMinutes: 45,
  classSlotDurationMinutes: 45,
  maintenanceMode: false,
  maintenanceReason: "Scheduled term-end grade synchronization & maintenance",
  weeklyHolidays: ["Fri", "Sat"],
  academicIdFormats: DEFAULT_ACADEMIC_ID_FORMATS_SEED,
  activeStudentIdFormatId: "std-yy-dept-seq4",
  activeTeacherIdFormatId: "tch-fac-dept-seq4",
  institutionName: "UniCampus",
  institutionShortName: "UC",
  institutionTagline: "Unified Campus ERP",
  institutionLogoUrl: null,
  institutionPreset: "university",
  activeAcademicYear: "",
};

const SCHOOL_TERMINOLOGY_SEED = {
  termLabel: "Class",
  termLabelPlural: "Classes",
  unitLabel: "Group / Wing",
  unitLabelPlural: "Classes & Groups",
  facultyLabel: "Teacher",
  facultyLabelPlural: "Teachers",
  studentIdLabel: "Roll No.",
  courseLabel: "Subject",
  courseLabelPlural: "Subjects",
  gpaLabel: "GPA",
  advisingClosedLabel: "My Subjects",
};

const COLLEGE_TERMINOLOGY_SEED = {
  termLabel: "Year",
  termLabelPlural: "Years",
  unitLabel: "Group",
  unitLabelPlural: "Groups",
  facultyLabel: "Lecturer",
  facultyLabelPlural: "Teachers",
  studentIdLabel: "Roll No.",
  courseLabel: "Subject",
  courseLabelPlural: "Subjects",
  gpaLabel: "GPA",
  advisingClosedLabel: "My Subjects",
};

const UNIVERSITY_TERMINOLOGY_SEED = {
  termLabel: "Semester",
  termLabelPlural: "Semesters",
  unitLabel: "Department",
  unitLabelPlural: "Departments",
  facultyLabel: "Faculty",
  facultyLabelPlural: "Faculty",
  studentIdLabel: "Student ID",
  courseLabel: "Course",
  courseLabelPlural: "Courses",
  gpaLabel: "CGPA",
  advisingClosedLabel: "My Courses",
};

export function makeBuiltInPrograms(
  enabledSlugs: readonly string[] = ["undergraduate", "postgraduate"]
): AcademicProgram[] {
  const enabled = new Set(enabledSlugs);
  return [
    {
      id: "prog-primary",
      slug: "primary",
      name: "Primary School (Play – Class 5)",
      short_label: "Primary",
      tier_category: "primary",
      is_built_in: true,
      is_enabled: enabled.has("primary"),
      term_type: "class",
      term_labels: ["Play", "Nursery", "KG", "Class 1", "Class 2", "Class 3", "Class 4", "Class 5"],
      default_credit_mode: "closed",
      min_credits: 0,
      max_credits: 0,
      honor_max_credits: 0,
      grading_scale: "gpa_5",
      board_exam_name: "Primary Completion",
      required_prior_exams: [],
      billing_model: "monthly",
      default_tuition_amount: 3500,
      per_credit_rate: 0,
      base_term_fee: 1500,
      terminology: SCHOOL_TERMINOLOGY_SEED,
      sort_order: 1,
    },
    {
      id: "prog-secondary-ssc",
      slug: "secondary_ssc",
      name: "Secondary / High School (Class 6 – 10 · SSC)",
      short_label: "Secondary / SSC",
      tier_category: "secondary",
      is_built_in: true,
      is_enabled: enabled.has("secondary_ssc"),
      term_type: "class",
      term_labels: ["Class 6", "Class 7", "Class 8", "Class 9", "Class 10"],
      default_credit_mode: "closed",
      min_credits: 0,
      max_credits: 0,
      honor_max_credits: 0,
      grading_scale: "gpa_5",
      board_exam_name: "SSC",
      required_prior_exams: [],
      billing_model: "monthly",
      default_tuition_amount: 4500,
      per_credit_rate: 0,
      base_term_fee: 2000,
      terminology: SCHOOL_TERMINOLOGY_SEED,
      sort_order: 2,
    },
    {
      id: "prog-hsc",
      slug: "hsc",
      name: "Higher Secondary College (Class 11 – 12 · HSC)",
      short_label: "HSC College",
      tier_category: "higher_secondary",
      is_built_in: true,
      is_enabled: enabled.has("hsc"),
      term_type: "year",
      term_labels: ["HSC 1st Year", "HSC 2nd Year"],
      default_credit_mode: "closed",
      min_credits: 0,
      max_credits: 0,
      honor_max_credits: 0,
      grading_scale: "gpa_5",
      board_exam_name: "HSC",
      required_prior_exams: ["SSC"],
      billing_model: "monthly",
      default_tuition_amount: 5500,
      per_credit_rate: 0,
      base_term_fee: 3000,
      terminology: COLLEGE_TERMINOLOGY_SEED,
      sort_order: 3,
    },
    {
      id: "prog-undergraduate",
      slug: "undergraduate",
      name: "Undergraduate (B.Sc. / B.A. / BBA / Honours)",
      short_label: "Undergraduate",
      tier_category: "undergraduate",
      is_built_in: true,
      is_enabled: enabled.has("undergraduate"),
      term_type: "semester",
      term_labels: [
        "1st Semester",
        "2nd Semester",
        "3rd Semester",
        "4th Semester",
        "5th Semester",
        "6th Semester",
        "7th Semester",
        "8th Semester",
      ],
      default_credit_mode: "hybrid",
      min_credits: 9,
      max_credits: 18,
      honor_max_credits: 21,
      grading_scale: "cgpa_4",
      board_exam_name: null,
      required_prior_exams: ["SSC", "HSC"],
      billing_model: "per_credit",
      default_tuition_amount: 45000,
      per_credit_rate: 3000,
      base_term_fee: 6500,
      terminology: UNIVERSITY_TERMINOLOGY_SEED,
      sort_order: 4,
    },
    {
      id: "prog-postgraduate",
      slug: "postgraduate",
      name: "Postgraduate (M.Sc. / M.A. / MBA / Masters)",
      short_label: "Postgraduate",
      tier_category: "postgraduate",
      is_built_in: true,
      is_enabled: enabled.has("postgraduate"),
      term_type: "semester",
      term_labels: ["1st Semester", "2nd Semester", "3rd Semester", "4th Semester"],
      default_credit_mode: "open",
      min_credits: 6,
      max_credits: 15,
      honor_max_credits: 18,
      grading_scale: "cgpa_4",
      board_exam_name: null,
      required_prior_exams: ["SSC", "HSC", "UNDERGRAD"],
      billing_model: "per_credit",
      default_tuition_amount: 38000,
      per_credit_rate: 3500,
      base_term_fee: 6000,
      terminology: UNIVERSITY_TERMINOLOGY_SEED,
      sort_order: 5,
    },
  ];
}

// ============================================================================
// Payload Serialization & Seeding Helpers
// ============================================================================

export interface DemoAttendanceSessionEntry {
  session: ActiveAttendanceSession;
  roster: StudentRosterRecord[];
  updatedAt: number;
}

export interface DemoSeedPayload {
  seedId?: string;
  programs?: AcademicProgram[];
  profiles?: Profile[];
  departments?: Department[];
  semesters?: Semester[];
  subjects?: Subject[];
  routines?: ClassRoutine[];
  notices?: Notice[];
  transactions?: PaymentTransaction[];
  wages?: TeacherWage[];
  auditLogs?: AuditLogItem[];
  gradebookPolicies?: Record<string, GradebookPolicy>;
  settings?: Partial<AdminSettingsData>;
  sections?: AcademicSection[];
  examTerms?: ExamTerm[];
  promotions?: PromotionRecord[];
  certificates?: IssuedCertificate[];
  absentAlerts?: AbsentAlertRecord[];
  attendanceSessions?: Record<string, DemoAttendanceSessionEntry>;
  activeAttendanceKey?: string | null;
  invoices?: SemesterInvoice[];
  advisingSubmissions?: AdvisingSubmissionRecord[];
  allStudentGrades?: SyncStudentGradeRow[];
  courseGradebooks?: Record<string, StudentMarkEntry[]>;
  currentUser?: Profile | null;
  scopeDeptId?: string;
  theme?: "light" | "dark" | "system";
}

interface SerializedSeedInstructions {
  markerKey: string;
  authVersionKey: string;
  authVersion: string;
  adminVersionKey: string;
  adminVersion: string;
  entries: Array<[string, string]>;
  removeKeys: string[];
}

let seedCounter = 0;

function serializeSeedPayload(payload: DemoSeedPayload): SerializedSeedInstructions {
  seedCounter += 1;
  const seedId = payload.seedId ?? `seed_${seedCounter}`;
  const markerKey = `__e2e_seeded_${seedId}`;
  const entries: Array<[string, string]> = [];
  const removeKeys: string[] = [];

  if (payload.programs !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.PROGRAMS, JSON.stringify(payload.programs)]);
  }
  if (payload.profiles !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.PROFILES, JSON.stringify(payload.profiles)]);
  }
  if (payload.departments !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.DEPARTMENTS, JSON.stringify(payload.departments)]);
  }
  if (payload.semesters !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.SEMESTERS, JSON.stringify(payload.semesters)]);
  }
  if (payload.subjects !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.SUBJECTS, JSON.stringify(payload.subjects)]);
  }
  if (payload.routines !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.ROUTINES, JSON.stringify(payload.routines)]);
  }
  if (payload.notices !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.NOTICES, JSON.stringify(payload.notices)]);
  }
  if (payload.transactions !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.TRANSACTIONS, JSON.stringify(payload.transactions)]);
  }
  if (payload.wages !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.WAGES, JSON.stringify(payload.wages)]);
  }
  if (payload.auditLogs !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.AUDIT_LOGS, JSON.stringify(payload.auditLogs)]);
  }
  if (payload.gradebookPolicies !== undefined) {
    entries.push([ADMIN_STORAGE_KEYS.GRADEBOOK_POLICIES, JSON.stringify(payload.gradebookPolicies)]);
  }
  if (payload.settings !== undefined) {
    entries.push([
      ADMIN_SETTINGS_STORAGE_KEY,
      JSON.stringify({ ...DEFAULT_ADMIN_SETTINGS_SEED, ...payload.settings }),
    ]);
  }
  if (payload.sections !== undefined) {
    entries.push([BD_STORAGE_KEYS.SECTIONS, JSON.stringify(payload.sections)]);
  }
  if (payload.examTerms !== undefined) {
    entries.push([BD_STORAGE_KEYS.EXAM_TERMS, JSON.stringify(payload.examTerms)]);
  }
  if (payload.promotions !== undefined) {
    entries.push([BD_STORAGE_KEYS.PROMOTIONS, JSON.stringify(payload.promotions)]);
  }
  if (payload.certificates !== undefined) {
    entries.push([BD_STORAGE_KEYS.CERTIFICATES, JSON.stringify(payload.certificates)]);
  }
  if (payload.absentAlerts !== undefined) {
    entries.push([BD_STORAGE_KEYS.ABSENT_ALERTS, JSON.stringify(payload.absentAlerts)]);
  }
  if (payload.attendanceSessions !== undefined) {
    entries.push([ATTENDANCE_SESSIONS_MAP_KEY, JSON.stringify(payload.attendanceSessions)]);
  }
  if (payload.activeAttendanceKey !== undefined) {
    if (payload.activeAttendanceKey === null) {
      removeKeys.push(ACTIVE_ATTENDANCE_KEY);
    } else {
      entries.push([ACTIVE_ATTENDANCE_KEY, payload.activeAttendanceKey]);
    }
  }
  if (payload.invoices !== undefined) {
    entries.push([STUDENT_INVOICES_KEY, JSON.stringify(payload.invoices)]);
  }
  if (payload.advisingSubmissions !== undefined) {
    entries.push([ADVISING_SUBMISSIONS_KEY, JSON.stringify(payload.advisingSubmissions)]);
  }
  if (payload.allStudentGrades !== undefined) {
    entries.push([ALL_STUDENT_GRADES_KEY, JSON.stringify(payload.allStudentGrades)]);
  }
  if (payload.courseGradebooks !== undefined) {
    for (const [key, rows] of Object.entries(payload.courseGradebooks)) {
      entries.push([key, JSON.stringify(rows)]);
    }
  }
  if (payload.currentUser !== undefined) {
    if (payload.currentUser === null) {
      removeKeys.push(AUTH_STORAGE_KEY);
    } else {
      entries.push([AUTH_STORAGE_KEY, JSON.stringify(payload.currentUser)]);
    }
  }
  if (payload.scopeDeptId !== undefined) {
    entries.push([SCOPE_STORAGE_KEY, payload.scopeDeptId]);
  } else if (
    payload.currentUser &&
    payload.currentUser.admin_role === "dept_admin" &&
    payload.currentUser.department_id
  ) {
    entries.push([SCOPE_STORAGE_KEY, payload.currentUser.department_id]);
  }
  if (payload.theme !== undefined) {
    entries.push(["theme", payload.theme]);
  }

  return {
    markerKey,
    authVersionKey: AUTH_SCHEMA_VERSION_KEY,
    authVersion: AUTH_SCHEMA_VERSION,
    adminVersionKey: ADMIN_SCHEMA_VERSION_KEY,
    adminVersion: ADMIN_SCHEMA_VERSION,
    entries,
    removeKeys,
  };
}

/**
 * Registers an idempotent init script before navigation.
 * Always writes schema version guards first so AdminAuthContext and adminService
 * never purge seeded records, while guarding with sessionStorage so UI-persisted
 * mutations survive subsequent `page.reload()` calls within the same tab.
 */
export async function seedDemoStorage(page: Page, payload: DemoSeedPayload): Promise<void> {
  const instructions = serializeSeedPayload(payload);
  await page.addInitScript((cfg: SerializedSeedInstructions) => {
    try {
      if (window.sessionStorage.getItem(cfg.markerKey) === "1") {
        return;
      }
      window.localStorage.setItem(cfg.authVersionKey, cfg.authVersion);
      window.localStorage.setItem(cfg.adminVersionKey, cfg.adminVersion);
      for (const key of cfg.removeKeys) {
        window.localStorage.removeItem(key);
      }
      for (const [key, value] of cfg.entries) {
        window.localStorage.setItem(key, value);
      }
      window.sessionStorage.setItem(cfg.markerKey, "1");
    } catch {
      // Ignore opaque origins (e.g. about:blank) prior to first navigation.
    }
  }, instructions);
}

/**
 * Immediately applies a demo seed payload to `localStorage` on the current page origin.
 * Useful after navigation or mid-test state transitions before reloading/re-visiting.
 */
export async function applyDemoStorageNow(page: Page, payload: DemoSeedPayload): Promise<void> {
  const instructions = serializeSeedPayload(payload);
  await page.evaluate((cfg: SerializedSeedInstructions) => {
    window.localStorage.setItem(cfg.authVersionKey, cfg.authVersion);
    window.localStorage.setItem(cfg.adminVersionKey, cfg.adminVersion);
    for (const key of cfg.removeKeys) {
      window.localStorage.removeItem(key);
    }
    for (const [key, value] of cfg.entries) {
      window.localStorage.setItem(key, value);
    }
    window.sessionStorage.setItem(cfg.markerKey, "1");
  }, instructions);
}

/**
 * Clears all UniCampus demo storage keys from the current page origin and
 * re-stamps schema guard keys cleanly by default.
 */
export async function clearDemoStorage(
  page: Page,
  options: { preserveSchemaVersions?: boolean } = {}
): Promise<void> {
  const preserveSchemaVersions = options.preserveSchemaVersions ?? true;
  await page.evaluate(
    (cfg: {
      preserveSchemaVersions: boolean;
      authVersionKey: string;
      authVersion: string;
      adminVersionKey: string;
      adminVersion: string;
    }) => {
      const localKeys: string[] = [];
      for (let i = 0; i < window.localStorage.length; i += 1) {
        const key = window.localStorage.key(i);
        if (key && (key.startsWith("unicampus") || key === "theme")) {
          localKeys.push(key);
        }
      }
      for (const key of localKeys) {
        window.localStorage.removeItem(key);
      }

      const sessionKeys: string[] = [];
      for (let i = 0; i < window.sessionStorage.length; i += 1) {
        const key = window.sessionStorage.key(i);
        if (key && (key.startsWith("unicampus") || key.startsWith("__e2e_seeded_"))) {
          sessionKeys.push(key);
        }
      }
      for (const key of sessionKeys) {
        window.sessionStorage.removeItem(key);
      }

      if (cfg.preserveSchemaVersions) {
        window.localStorage.setItem(cfg.authVersionKey, cfg.authVersion);
        window.localStorage.setItem(cfg.adminVersionKey, cfg.adminVersion);
      }
    },
    {
      preserveSchemaVersions,
      authVersionKey: AUTH_SCHEMA_VERSION_KEY,
      authVersion: AUTH_SCHEMA_VERSION,
      adminVersionKey: ADMIN_SCHEMA_VERSION_KEY,
      adminVersion: ADMIN_SCHEMA_VERSION,
    }
  );
}

// ============================================================================
// Runtime Mode Detection (/api/health)
// ============================================================================

export type RuntimeMode = "supabase-live" | "local-sandbox";

function resolveApiRequestContext(requestOrPage: APIRequestContext | Page): APIRequestContext {
  return "request" in requestOrPage ? requestOrPage.request : requestOrPage;
}

export async function getRuntimeMode(requestOrPage: APIRequestContext | Page): Promise<RuntimeMode> {
  const api = resolveApiRequestContext(requestOrPage);
  let lastError: unknown;
  for (let attempt = 0; attempt < 4; attempt += 1) {
    try {
      const res = await api.get("/api/health");
      if (res.ok()) {
        const body = (await res.json()) as { mode?: string };
        return body.mode === "supabase-live" ? "supabase-live" : "local-sandbox";
      }
      lastError = new Error(`/api/health returned HTTP ${res.status()}`);
    } catch (err) {
      lastError = err;
    }
    if (attempt < 3) {
      await new Promise((resolve) => setTimeout(resolve, 250 * (attempt + 1)));
    }
  }
  throw lastError instanceof Error ? lastError : new Error(String(lastError));
}

export async function isLiveSupabaseMode(requestOrPage: APIRequestContext | Page): Promise<boolean> {
  return (await getRuntimeMode(requestOrPage)) === "supabase-live";
}

export async function skipIfSupabaseLive(
  requestOrPage: APIRequestContext | Page,
  testInfo?: TestInfo
): Promise<RuntimeMode> {
  const mode = await getRuntimeMode(requestOrPage);
  if (mode === "supabase-live") {
    const reason = "Skipped in supabase-live mode; sandbox tests run only in local-sandbox mode.";
    if (testInfo) {
      testInfo.skip(true, reason);
    } else {
      test.skip(true, reason);
    }
  }
  return mode;
}

// ============================================================================
// UI Login Helper
// ============================================================================

export type LoginPortal = "student" | "faculty" | "admin";

export interface LoginViaUiOptions {
  portal: LoginPortal;
  identifier?: string;
  password?: string;
  expectedUrl?: string | RegExp;
}

const DEFAULT_PORTAL_CREDENTIALS: Record<
  LoginPortal,
  { tabLabel: string; identifier: string; password: string; expectedUrl: RegExp }
> = {
  student: {
    tabLabel: "Student",
    identifier: "student@institution.edu",
    password: "DemoPass123!",
    expectedUrl: /\/dashboard(?:$|\?)/,
  },
  faculty: {
    tabLabel: "Faculty",
    identifier: "faculty@institution.edu",
    password: "DemoPass123!",
    expectedUrl: /\/teacher\/dashboard(?:$|\?)/,
  },
  admin: {
    tabLabel: "Admin",
    identifier: "admin@institution.edu",
    password: "DemoPass123!",
    expectedUrl: /\/admin\/dashboard(?:$|\?)/,
  },
};

export async function loginViaUi(page: Page, options: LoginViaUiOptions): Promise<void> {
  const defaults = DEFAULT_PORTAL_CREDENTIALS[options.portal];
  const identifier = options.identifier ?? defaults.identifier;
  const password = options.password ?? defaults.password;
  const expectedUrl = options.expectedUrl ?? defaults.expectedUrl;

  const identifierInput = page.locator("#login-identifier");
  const passwordInput = page.locator("#login-password");
  const themeToggle = page.getByRole("button", {
    name: /^Switch to (dark|light) theme$/i,
  });
  const systemExceptionHeading = page.getByRole("heading", {
    name: /^System Exception$/i,
  });

  // Up to 2 attempts so a transient `next dev --webpack` ChunkLoadError / GlobalError
  // boundary on /login recovers cleanly via reload without hanging 180s or masking real breakage.
  for (let attempt = 1; attempt <= 2; attempt += 1) {
    await page.goto("/login", { waitUntil: "load" });

    if (attempt === 1) {
      const hydratedOrErrored = await themeToggle
        .or(systemExceptionHeading)
        .waitFor({ state: "visible", timeout: 15_000 })
        .then(() => true)
        .catch(() => false);
      const hasSystemException = await systemExceptionHeading
        .isVisible()
        .catch(() => false);
      const hasIdentifier = hydratedOrErrored
        ? await identifierInput
            .waitFor({ state: "visible", timeout: 5_000 })
            .then(() => true)
            .catch(() => false)
        : false;
      if (!hydratedOrErrored || hasSystemException || !hasIdentifier) {
        continue;
      }
      break;
    }

    await themeToggle
      .or(systemExceptionHeading)
      .waitFor({ state: "visible", timeout: 20_000 });
    if (await systemExceptionHeading.isVisible().catch(() => false)) {
      throw new Error(
        "Login page rendered System Exception error boundary after retry."
      );
    }
    await identifierInput.waitFor({ state: "visible", timeout: 15_000 });
    await themeToggle.waitFor({ state: "visible", timeout: 15_000 });
  }

  await page.getByRole("button", { name: new RegExp(`^${defaults.tabLabel}$`, "i") }).click();
  await identifierInput.fill(identifier);
  await passwordInput.fill(password);
  await page.getByRole("button", { name: /^Sign in$/i }).click();
  await page.waitForURL(expectedUrl);
}

// ============================================================================
// Reusable Entity Builders (Zero `credit: 0` / `false` Coercion)
// ============================================================================

export function makeProgram(overrides: Partial<AcademicProgram> = {}): AcademicProgram {
  return {
    id: overrides.id ?? "prog-custom-1",
    slug: overrides.slug ?? "undergraduate",
    name: overrides.name ?? "Undergraduate (B.Sc. / B.A. / BBA / Honours)",
    short_label: overrides.short_label ?? "Undergraduate",
    tier_category: overrides.tier_category ?? "undergraduate",
    is_built_in: overrides.is_built_in ?? true,
    is_enabled: overrides.is_enabled ?? true,
    term_type: overrides.term_type ?? "semester",
    term_labels: overrides.term_labels ?? [
      "1st Semester",
      "2nd Semester",
      "3rd Semester",
      "4th Semester",
    ],
    default_credit_mode: overrides.default_credit_mode ?? "hybrid",
    min_credits: overrides.min_credits ?? 9,
    max_credits: overrides.max_credits ?? 18,
    honor_max_credits: overrides.honor_max_credits ?? 21,
    grading_scale: overrides.grading_scale ?? "cgpa_4",
    board_exam_name: overrides.board_exam_name ?? null,
    required_prior_exams: overrides.required_prior_exams ?? ["SSC", "HSC"],
    billing_model: overrides.billing_model ?? "per_credit",
    default_tuition_amount: overrides.default_tuition_amount ?? 45000,
    per_credit_rate: overrides.per_credit_rate ?? 3000,
    base_term_fee: overrides.base_term_fee ?? 6500,
    terminology: overrides.terminology ?? UNIVERSITY_TERMINOLOGY_SEED,
    sort_order: overrides.sort_order ?? 1,
    created_at: overrides.created_at,
    updated_at: overrides.updated_at,
  };
}

export function makeDepartment(overrides: Partial<Department> = {}): Department {
  return {
    id: overrides.id ?? "dept-cse",
    program_id: overrides.program_id ?? "prog-undergraduate",
    name: overrides.name ?? "Computer Science & Engineering",
    code: overrides.code ?? "CSE",
    head_teacher_id: overrides.head_teacher_id ?? null,
    head_teacher_name: overrides.head_teacher_name,
    dept_admin_id: overrides.dept_admin_id ?? null,
    dept_admin_name: overrides.dept_admin_name ?? null,
    dept_admin_email: overrides.dept_admin_email ?? null,
    office: overrides.office ?? "Academic Building 1",
    status: overrides.status ?? "Accredited • Active",
    faculty: overrides.faculty ?? "Engineering",
    color: overrides.color ?? "#605BFF",
    total_semesters: overrides.total_semesters ?? 8,
    credit_mode: overrides.credit_mode ?? "inherit",
    min_credits: overrides.min_credits ?? null,
    max_credits: overrides.max_credits ?? null,
    billing_model: overrides.billing_model ?? "inherit",
    monthly_tuition_fee: overrides.monthly_tuition_fee ?? null,
    per_credit_rate: overrides.per_credit_rate ?? null,
    base_term_fee: overrides.base_term_fee ?? null,
    stats: overrides.stats,
  };
}

export function makeSemester(overrides: Partial<Semester> = {}): Semester {
  return {
    id: overrides.id ?? "sem-cse-1",
    department_id: overrides.department_id ?? "dept-cse",
    name: overrides.name ?? "1st Semester",
    order_index: overrides.order_index ?? 1,
  };
}

export function makeSubject(overrides: Partial<Subject> = {}): Subject {
  return {
    id: overrides.id ?? "sub-cse-101",
    department_id: overrides.department_id ?? "dept-cse",
    semester_id: overrides.semester_id ?? "sem-cse-1",
    code: overrides.code ?? "CSE101",
    title: overrides.title ?? "Structured Programming",
    credit: overrides.credit ?? 3,
    type: overrides.type ?? "Theory",
    credit_mode: overrides.credit_mode ?? "closed",
    is_optional_subject: overrides.is_optional_subject ?? false,
    prerequisites: overrides.prerequisites ?? [],
    assigned_teacher_id: overrides.assigned_teacher_id ?? null,
    assigned_teacher_name: overrides.assigned_teacher_name ?? null,
  };
}

export function makeProfile(overrides: Partial<Profile> = {}): Profile {
  const role = overrides.role ?? "student";
  return {
    id: overrides.id ?? `user-${role}-1`,
    full_name:
      overrides.full_name ??
      (role === "admin"
        ? "Demo Administrator"
        : role === "teacher"
        ? "Demo Faculty"
        : "Demo Student"),
    email: overrides.email ?? `${role}@institution.edu`,
    phone: overrides.phone,
    role,
    admin_role: overrides.admin_role,
    program_id: overrides.program_id ?? "prog-undergraduate",
    program_name: overrides.program_name ?? "Undergraduate (B.Sc. / B.A. / BBA / Honours)",
    department_id: overrides.department_id ?? "dept-cse",
    department_name: overrides.department_name ?? "Computer Science & Engineering",
    semester_id: overrides.semester_id !== undefined ? overrides.semester_id : role === "student" ? "sem-cse-1" : null,
    semester_name: overrides.semester_name !== undefined ? overrides.semester_name : role === "student" ? "1st Semester" : null,
    academic_year: overrides.academic_year ?? "2026",
    academic_group: overrides.academic_group ?? null,
    section_name: overrides.section_name ?? "Section A",
    shift_name: overrides.shift_name ?? "Day",
    version_medium: overrides.version_medium ?? "English Version",
    class_roll: overrides.class_roll ?? null,
    board_roll: overrides.board_roll ?? null,
    board_registration_no: overrides.board_registration_no ?? null,
    board_exam_center: overrides.board_exam_center ?? null,
    test_exam_eligible: overrides.test_exam_eligible,
    waiver_type: overrides.waiver_type ?? "none",
    waiver_percent: overrides.waiver_percent ?? 0,
    teacher_code: overrides.teacher_code !== undefined ? overrides.teacher_code : role === "teacher" ? "FAC-CSE-1040" : null,
    student_id: overrides.student_id !== undefined ? overrides.student_id : role === "student" ? "26-CSE-1001" : null,
    avatar_url: overrides.avatar_url ?? "",
    is_approved: overrides.is_approved ?? true,
    account_status: overrides.account_status ?? "active",
    rejection_reason: overrides.rejection_reason ?? null,
    academic_hold: overrides.academic_hold ?? false,
    financial_hold: overrides.financial_hold ?? false,
    hold_reason: overrides.hold_reason ?? null,
    assigned_courses: overrides.assigned_courses ?? [],
    religion: overrides.religion,
    father_phone: overrides.father_phone,
    mother_phone: overrides.mother_phone,
    emergency_phone: overrides.emergency_phone,
    base_salary: overrides.base_salary ?? null,
    board_exams: overrides.board_exams,
    undergrad_dossier: overrides.undergrad_dossier ?? null,
    teacher_qualifications: overrides.teacher_qualifications,
    created_at: overrides.created_at ?? "2026-01-01T00:00:00.000Z",
  };
}

export function makeRoutineSlot(overrides: Partial<ClassRoutine> = {}): ClassRoutine {
  return {
    id: overrides.id ?? "rtn-1",
    subject_code: overrides.subject_code ?? "CSE101",
    subject_title: overrides.subject_title ?? "Structured Programming",
    day_of_week: overrides.day_of_week ?? 0,
    start_time: overrides.start_time ?? "09:00",
    end_time: overrides.end_time ?? "10:30",
    room: overrides.room ?? "AB-402",
    section: overrides.section ?? "A",
    teacher_name: overrides.teacher_name ?? "Demo Faculty",
    teacher_id: overrides.teacher_id ?? "user-teacher-1",
    department_name: overrides.department_name ?? "Computer Science & Engineering",
    semester_name: overrides.semester_name ?? "1st Semester",
    meeting_url: overrides.meeting_url ?? null,
  };
}

export function makeExamTerm(overrides: Partial<ExamTerm> = {}): ExamTerm {
  return {
    id: overrides.id ?? "term-annual-2026",
    program_id: overrides.program_id ?? "prog-undergraduate",
    program_slug: overrides.program_slug ?? "undergraduate",
    academic_year: overrides.academic_year ?? "2026",
    name: overrides.name ?? "Final Examination 2026",
    exam_type: overrides.exam_type ?? "semester_final",
    weight_percent: overrides.weight_percent ?? 100,
    is_published: overrides.is_published ?? true,
    is_locked: overrides.is_locked ?? false,
  };
}

export function makeStudentGrade(
  overrides: Partial<SyncStudentGradeRow> = {}
): SyncStudentGradeRow {
  return {
    id: overrides.id ?? "grade-1",
    studentId: overrides.studentId ?? "26-CSE-1001",
    studentProfileId: overrides.studentProfileId ?? "user-student-1",
    studentName: overrides.studentName ?? "Demo Student",
    departmentId: overrides.departmentId ?? "dept-cse",
    semesterName: overrides.semesterName ?? "1st Semester",
    courseCode: overrides.courseCode ?? "CSE101",
    courseTitle: overrides.courseTitle ?? "Structured Programming",
    credits: overrides.credits ?? 3,
    section: overrides.section ?? "A",
    instructorName: overrides.instructorName ?? "Demo Faculty",
    gradingScale: overrides.gradingScale ?? "cgpa_4",
    attendance: overrides.attendance ?? 9,
    quiz: overrides.quiz ?? 9,
    midterm: overrides.midterm ?? 22,
    lab: overrides.lab ?? 13,
    finalExam: overrides.finalExam ?? 34,
    cqMarks: overrides.cqMarks,
    mcqMarks: overrides.mcqMarks,
    practicalMarks: overrides.practicalMarks,
    classTestMarks: overrides.classTestMarks,
    total: overrides.total ?? 87,
    gpa: overrides.gpa ?? 4.0,
    letterGrade: overrides.letterGrade ?? "A+",
    isSubmitted: overrides.isSubmitted ?? true,
    examTermId: overrides.examTermId ?? "term-annual-2026",
    examTermName: overrides.examTermName ?? "Final Examination 2026",
    isOptionalSubject: overrides.isOptionalSubject ?? false,
    cqPassed: overrides.cqPassed,
    mcqPassed: overrides.mcqPassed,
    practicalPassed: overrides.practicalPassed,
  };
}

export function makeStudentMarkEntry(
  overrides: Partial<StudentMarkEntry> = {}
): StudentMarkEntry {
  return {
    id: overrides.id ?? "mark-1",
    studentId: overrides.studentId ?? "26-CSE-1001",
    name: overrides.name ?? "Demo Student",
    attendance: overrides.attendance ?? 9,
    quiz: overrides.quiz ?? 9,
    midterm: overrides.midterm ?? 22,
    lab: overrides.lab ?? 13,
    final: overrides.final ?? 34,
    classTest: overrides.classTest,
    mcq: overrides.mcq,
    cq: overrides.cq,
    practical: overrides.practical,
    total: overrides.total ?? 87,
    gpa: overrides.gpa ?? 4.0,
    letterGrade: overrides.letterGrade ?? "A+",
    cqPassed: overrides.cqPassed,
    mcqPassed: overrides.mcqPassed,
    practicalPassed: overrides.practicalPassed,
  };
}

export function makeNotice(overrides: Partial<Notice> = {}): Notice {
  return {
    id: overrides.id ?? "notice-1",
    title: overrides.title ?? "Academic Term Circular",
    body: overrides.body ?? "All classes follow the Bangladesh Sunday to Thursday academic schedule.",
    category: overrides.category ?? "Academics",
    target_role: overrides.target_role ?? "all",
    department_id: overrides.department_id ?? null,
    department_name: overrides.department_name,
    attachments: overrides.attachments ?? [],
    pinned: overrides.pinned ?? false,
    created_at: overrides.created_at ?? "2026-06-01T09:00:00.000Z",
    author_id: overrides.author_id ?? "user-admin-1",
    author_name: overrides.author_name ?? "Registrar Office",
    views: overrides.views ?? 0,
    status: overrides.status ?? "Published",
  };
}

export function makeTransaction(
  overrides: Partial<PaymentTransaction> = {}
): PaymentTransaction {
  return {
    id: overrides.id ?? "txn-1",
    transaction_id: overrides.transaction_id ?? "TXN-20260601-1001",
    user_name: overrides.user_name ?? "Demo Student",
    student_id: overrides.student_id !== undefined ? overrides.student_id : "26-CSE-1001",
    user_id: overrides.user_id ?? "user-student-1",
    department_name: overrides.department_name ?? "Computer Science & Engineering",
    semester_name: overrides.semester_name ?? "1st Semester",
    invoice_id: overrides.invoice_id ?? "inv-1",
    billing_period: overrides.billing_period ?? null,
    enrolled_credits: overrides.enrolled_credits ?? null,
    per_credit_rate: overrides.per_credit_rate ?? null,
    type: overrides.type ?? "student_fee",
    amount: overrides.amount ?? 18500,
    payment_method: overrides.payment_method ?? "bKash",
    status: overrides.status ?? "Pending",
    receipt_number: overrides.receipt_number ?? "REC-260001",
    created_at: overrides.created_at ?? "2026-06-01T10:00:00.000Z",
  };
}

export function makeInvoice(overrides: Partial<SemesterInvoice> = {}): SemesterInvoice {
  const totalAmount = overrides.total_amount ?? 18500;
  const paidAmount = overrides.paid_amount ?? 0;
  const dueAmount = overrides.due_amount ?? Math.max(0, totalAmount - paidAmount);
  return {
    id: overrides.id ?? "inv-1",
    invoice_no: overrides.invoice_no ?? "INV-2026-1001",
    student_profile_id: overrides.student_profile_id ?? "user-student-1",
    student_id: overrides.student_id ?? "26-CSE-1001",
    student_name: overrides.student_name ?? "Demo Student",
    department_id: overrides.department_id ?? "dept-cse",
    department_name: overrides.department_name ?? "Computer Science & Engineering",
    semester_name: overrides.semester_name ?? "1st Semester",
    term_label: overrides.term_label ?? "Fall 2026",
    invoice_type: overrides.invoice_type ?? "per_credit",
    billing_model: overrides.billing_model ?? "per_credit",
    billing_period: overrides.billing_period ?? null,
    enrolled_credits: overrides.enrolled_credits ?? 4,
    per_credit_rate: overrides.per_credit_rate ?? 3000,
    base_term_fee: overrides.base_term_fee ?? 6500,
    due_date: overrides.due_date ?? "2026-07-15",
    line_items: overrides.line_items ?? [
      { id: "li-1", label: "Tuition Fee", category: "Tuition", amount: totalAmount },
    ],
    total_amount: totalAmount,
    paid_amount: paidAmount,
    due_amount: dueAmount,
    status: overrides.status ?? (dueAmount === 0 ? "Paid" : "Pending"),
    payment_id: overrides.payment_id ?? null,
    transaction_id: overrides.transaction_id ?? null,
    receipt_number: overrides.receipt_number ?? null,
    last_paid_at: overrides.last_paid_at ?? null,
  };
}

export function makeAbsentAlert(
  overrides: Partial<AbsentAlertRecord> = {}
): AbsentAlertRecord {
  return {
    id: overrides.id ?? "alert-1",
    student_profile_id: overrides.student_profile_id ?? "user-student-1",
    student_id: overrides.student_id ?? "26-CSE-1001",
    student_name: overrides.student_name ?? "Demo Student",
    guardian_phone: overrides.guardian_phone ?? "01711552019",
    department_id: overrides.department_id ?? "dept-cse",
    course_code: overrides.course_code ?? "CSE101",
    course_title: overrides.course_title ?? "Structured Programming",
    date_str: overrides.date_str ?? "2026-06-01",
    teacher_name: overrides.teacher_name ?? "Demo Faculty",
    is_acknowledged: overrides.is_acknowledged ?? false,
    created_at: overrides.created_at ?? "2026-06-01T09:15:00.000Z",
  };
}

export function makeAdminSettings(
  overrides: Partial<AdminSettingsData> = {}
): AdminSettingsData {
  return {
    ...DEFAULT_ADMIN_SETTINGS_SEED,
    ...overrides,
  };
}

// ============================================================================
// Scenario Seed Factories (Smoke + Tiers 1–4)
// ============================================================================

export function makeGuardianDemoSeed(): DemoSeedPayload {
  const dept = makeDepartment({
    id: "dept-cse",
    program_id: "prog-undergraduate",
    name: "Computer Science & Engineering",
    code: "CSE",
  });
  const sem = makeSemester({
    id: "sem-cse-1",
    department_id: dept.id,
    name: "1st Semester",
    order_index: 1,
  });
  const student = makeProfile({
    id: "stu-guardian-demo-1",
    full_name: "Tanvir Mahmud",
    email: "tanvir.mahmud@institution.edu",
    role: "student",
    program_id: "prog-undergraduate",
    department_id: dept.id,
    department_name: dept.name,
    semester_id: sem.id,
    semester_name: sem.name,
    student_id: "26-CSE-1009",
    father_phone: "01711552019",
    mother_phone: "01811552019",
  });

  return {
    seedId: "guardian-demo",
    programs: makeBuiltInPrograms(["undergraduate", "postgraduate"]),
    departments: [dept],
    semesters: [sem],
    profiles: [student],
    transactions: [
      makeTransaction({
        id: "txn-guardian-1",
        user_id: student.id,
        user_name: student.full_name,
        student_id: student.student_id,
        department_name: dept.name,
        semester_name: sem.name,
        amount: 18500,
        status: "Pending",
      }),
    ],
    absentAlerts: [
      makeAbsentAlert({
        id: "alert-guardian-1",
        student_profile_id: student.id,
        student_id: student.student_id ?? "26-CSE-1009",
        student_name: student.full_name,
        guardian_phone: "01711552019",
        department_id: dept.id,
        course_code: "CSE101",
        course_title: "Structured Programming",
        is_acknowledged: false,
      }),
    ],
    notices: [
      makeNotice({
        id: "notice-guardian-1",
        title: "Mid-Term Fee Clearance Notice",
        target_role: "student",
        status: "Published",
      }),
    ],
    settings: makeAdminSettings({ institutionPreset: "university" }),
  };
}

export function makePrimarySchoolSeed(): DemoSeedPayload {
  const programs = makeBuiltInPrograms(["primary"]);
  const dept = makeDepartment({
    id: "dept-primary",
    program_id: "prog-primary",
    name: "Primary Wing",
    code: "PRI",
    total_semesters: 8,
    credit_mode: "closed",
    billing_model: "monthly",
    monthly_tuition_fee: 3500,
  });
  const sem = makeSemester({
    id: "sem-pri-class-5",
    department_id: dept.id,
    name: "Class 5",
    order_index: 8,
  });
  const subjects = [
    makeSubject({
      id: "sub-pri-ban",
      department_id: dept.id,
      semester_id: sem.id,
      code: "PRI-BAN-5",
      title: "Amar Bangla Boi",
      credit: 0,
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-pri-eng",
      department_id: dept.id,
      semester_id: sem.id,
      code: "PRI-ENG-5",
      title: "English for Today",
      credit: 0,
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-pri-mat",
      department_id: dept.id,
      semester_id: sem.id,
      code: "PRI-MAT-5",
      title: "Elementary Mathematics",
      credit: 0,
      credit_mode: "closed",
    }),
  ];
  const student = makeProfile({
    id: "stu-pri-1",
    full_name: "Nadia Islam",
    email: "nadia.class5@institution.edu",
    role: "student",
    program_id: "prog-primary",
    program_name: "Primary School (Play – Class 5)",
    department_id: dept.id,
    department_name: dept.name,
    semester_id: sem.id,
    semester_name: "Class 5",
    student_id: "PRI-26-001",
    class_roll: 1,
    father_phone: "01711000101",
  });
  const teacher = makeProfile({
    id: "tch-pri-1",
    full_name: "Farhana Yasmin",
    email: "farhana.pri@institution.edu",
    role: "teacher",
    program_id: "prog-primary",
    department_id: dept.id,
    department_name: dept.name,
    teacher_code: "T-PRI-001",
    assigned_courses: subjects.map((s) => s.code),
  });
  const term = makeExamTerm({
    id: "term-pri-annual-2026",
    program_id: "prog-primary",
    program_slug: "primary",
    name: "Annual Examination 2026",
    exam_type: "annual",
    is_published: true,
  });

  return {
    seedId: "bd-primary-school",
    programs,
    departments: [dept],
    semesters: [sem],
    subjects,
    profiles: [student, teacher],
    examTerms: [term],
    routines: [
      makeRoutineSlot({
        id: "rtn-pri-sun",
        subject_code: "PRI-BAN-5",
        subject_title: "Amar Bangla Boi",
        day_of_week: 0,
        teacher_name: teacher.full_name,
        teacher_id: teacher.id,
        department_name: dept.name,
        semester_name: "Class 5",
      }),
    ],
    settings: makeAdminSettings({
      institutionName: "Dhaka Model Primary School",
      institutionShortName: "DMPS",
      institutionPreset: "primary_school",
    }),
  };
}

export function makeSecondarySscSeed(): DemoSeedPayload {
  const programs = makeBuiltInPrograms(["secondary_ssc"]);
  const dept = makeDepartment({
    id: "dept-ssc-sci",
    program_id: "prog-secondary-ssc",
    name: "SSC Science",
    code: "SSC-SCI",
    total_semesters: 5,
    credit_mode: "closed",
    billing_model: "monthly",
    monthly_tuition_fee: 4500,
  });
  const sem9 = makeSemester({
    id: "sem-ssc-9",
    department_id: dept.id,
    name: "Class 9",
    order_index: 4,
  });
  const sem10 = makeSemester({
    id: "sem-ssc-10",
    department_id: dept.id,
    name: "Class 10",
    order_index: 5,
  });
  const subjects = [
    makeSubject({
      id: "sub-ssc-ban",
      department_id: dept.id,
      semester_id: sem9.id,
      code: "101",
      title: "Bangla 1st Paper",
      credit: 0,
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-ssc-eng",
      department_id: dept.id,
      semester_id: sem9.id,
      code: "107",
      title: "English 1st Paper",
      credit: 0,
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-ssc-phy",
      department_id: dept.id,
      semester_id: sem9.id,
      code: "136",
      title: "Physics",
      credit: 0,
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-ssc-rel",
      department_id: dept.id,
      semester_id: sem9.id,
      code: "111",
      title: "Religion & Moral Education",
      credit: 0,
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-ssc-hm",
      department_id: dept.id,
      semester_id: sem9.id,
      code: "126",
      title: "Higher Mathematics",
      credit: 0,
      credit_mode: "closed",
      is_optional_subject: true,
    }),
  ];
  const student = makeProfile({
    id: "stu-ssc-1",
    full_name: "Ananya Roy",
    email: "ananya.ssc@institution.edu",
    role: "student",
    program_id: "prog-secondary-ssc",
    program_name: "Secondary / High School (Class 6 – 10 · SSC)",
    department_id: dept.id,
    department_name: dept.name,
    semester_id: sem9.id,
    semester_name: "Class 9",
    academic_group: "Science",
    religion: "Hinduism",
    student_id: "SSC-26-014",
    class_roll: 14,
    father_phone: "01711000201",
  });
  const teacher = makeProfile({
    id: "tch-ssc-1",
    full_name: "Mahmudul Hasan",
    email: "mahmud.ssc@institution.edu",
    role: "teacher",
    program_id: "prog-secondary-ssc",
    department_id: dept.id,
    department_name: dept.name,
    teacher_code: "T-SSC-010",
    assigned_courses: subjects.map((s) => s.code),
  });
  const term = makeExamTerm({
    id: "term-ssc-annual-2026",
    program_id: "prog-secondary-ssc",
    program_slug: "secondary_ssc",
    name: "Annual Examination 2026",
    exam_type: "annual",
    is_published: true,
  });

  return {
    seedId: "bd-secondary-ssc",
    programs,
    departments: [dept],
    semesters: [sem9, sem10],
    subjects,
    profiles: [student, teacher],
    examTerms: [term],
    routines: [
      makeRoutineSlot({
        id: "rtn-ssc-sun",
        subject_code: "136",
        subject_title: "Physics",
        day_of_week: 0,
        teacher_name: teacher.full_name,
        teacher_id: teacher.id,
        department_name: dept.name,
        semester_name: "Class 9",
      }),
    ],
    settings: makeAdminSettings({
      institutionName: "Motijheel Ideal High School",
      institutionShortName: "MIHS",
      institutionPreset: "full_school",
    }),
  };
}

export function makeHscCollegeSeed(): DemoSeedPayload {
  const programs = makeBuiltInPrograms(["hsc"]);
  const dept = makeDepartment({
    id: "dept-hsc-sci",
    program_id: "prog-hsc",
    name: "HSC Science",
    code: "HSC-SCI",
    total_semesters: 2,
    credit_mode: "closed",
    billing_model: "monthly",
    monthly_tuition_fee: 5500,
  });
  const sem1 = makeSemester({
    id: "sem-hsc-1",
    department_id: dept.id,
    name: "HSC 1st Year",
    order_index: 1,
  });
  const sem2 = makeSemester({
    id: "sem-hsc-2",
    department_id: dept.id,
    name: "HSC 2nd Year",
    order_index: 2,
  });
  const subjects = [
    makeSubject({
      id: "sub-hsc-phy1",
      department_id: dept.id,
      semester_id: sem1.id,
      code: "174",
      title: "Physics 1st Paper",
      credit: 0,
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-hsc-che1",
      department_id: dept.id,
      semester_id: sem1.id,
      code: "176",
      title: "Chemistry 1st Paper",
      credit: 0,
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-hsc-bio1",
      department_id: dept.id,
      semester_id: sem1.id,
      code: "178",
      title: "Biology 1st Paper",
      credit: 0,
      credit_mode: "closed",
      is_optional_subject: true,
    }),
  ];
  const student = makeProfile({
    id: "stu-hsc-1",
    full_name: "Rafiqul Islam",
    email: "rafiq.hsc@institution.edu",
    role: "student",
    program_id: "prog-hsc",
    program_name: "Higher Secondary College (Class 11 – 12 · HSC)",
    department_id: dept.id,
    department_name: dept.name,
    semester_id: sem1.id,
    semester_name: "HSC 1st Year",
    academic_group: "Science",
    student_id: "HSC-26-102",
    class_roll: 102,
    board_roll: "124578",
    board_registration_no: "1910456789",
    father_phone: "01711000301",
  });
  const teacher = makeProfile({
    id: "tch-hsc-1",
    full_name: "Dr. Nusrat Jahan",
    email: "nusrat.hsc@institution.edu",
    role: "teacher",
    program_id: "prog-hsc",
    department_id: dept.id,
    department_name: dept.name,
    teacher_code: "T-HSC-004",
    assigned_courses: subjects.map((s) => s.code),
  });
  const term = makeExamTerm({
    id: "term-hsc-annual-2026",
    program_id: "prog-hsc",
    program_slug: "hsc",
    name: "Year Final Examination 2026",
    exam_type: "annual",
    is_published: true,
  });

  return {
    seedId: "bd-hsc-college",
    programs,
    departments: [dept],
    semesters: [sem1, sem2],
    subjects,
    profiles: [student, teacher],
    examTerms: [term],
    routines: [
      makeRoutineSlot({
        id: "rtn-hsc-sun",
        subject_code: "174",
        subject_title: "Physics 1st Paper",
        day_of_week: 0,
        teacher_name: teacher.full_name,
        teacher_id: teacher.id,
        department_name: dept.name,
        semester_name: "HSC 1st Year",
      }),
    ],
    settings: makeAdminSettings({
      institutionName: "Notre Dame Model College",
      institutionShortName: "NDMC",
      institutionPreset: "school_and_college",
    }),
  };
}

export function makeUniversityUgcSeed(): DemoSeedPayload {
  const programs = makeBuiltInPrograms(["undergraduate", "postgraduate"]);
  const dept = makeDepartment({
    id: "dept-cse",
    program_id: "prog-undergraduate",
    name: "Computer Science & Engineering",
    code: "CSE",
    total_semesters: 8,
    credit_mode: "hybrid",
    billing_model: "per_credit",
    per_credit_rate: 3000,
    base_term_fee: 6500,
  });
  const sem1 = makeSemester({
    id: "sem-cse-1",
    department_id: dept.id,
    name: "1st Semester",
    order_index: 1,
  });
  const sem2 = makeSemester({
    id: "sem-cse-2",
    department_id: dept.id,
    name: "2nd Semester",
    order_index: 2,
  });
  const subjects = [
    makeSubject({
      id: "sub-cse-101",
      department_id: dept.id,
      semester_id: sem1.id,
      code: "CSE101",
      title: "Structured Programming",
      credit: 3,
      type: "Theory",
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-cse-102",
      department_id: dept.id,
      semester_id: sem1.id,
      code: "CSE102",
      title: "Structured Programming Lab",
      credit: 1.5,
      type: "Lab",
      credit_mode: "closed",
    }),
    makeSubject({
      id: "sub-cse-201",
      department_id: dept.id,
      semester_id: sem2.id,
      code: "CSE201",
      title: "Data Structures",
      credit: 3,
      type: "Theory",
      credit_mode: "open",
      prerequisites: ["CSE101"],
    }),
    makeSubject({
      id: "sub-cse-205",
      department_id: dept.id,
      semester_id: sem2.id,
      code: "CSE205",
      title: "Discrete Mathematics",
      credit: 3,
      type: "Theory",
      credit_mode: "open",
    }),
  ];
  const student = makeProfile({
    id: "stu-ugc-1",
    full_name: "Tariq Hasan",
    email: "tariq.cse@institution.edu",
    role: "student",
    program_id: "prog-undergraduate",
    department_id: dept.id,
    department_name: dept.name,
    semester_id: sem1.id,
    semester_name: "1st Semester",
    student_id: "26-CSE-1001",
    father_phone: "01711000401",
  });
  const faculty = makeProfile({
    id: "tch-ugc-1",
    full_name: "Prof. Kamrul Ahsan",
    email: "kamrul.cse@institution.edu",
    role: "teacher",
    program_id: "prog-undergraduate",
    department_id: dept.id,
    department_name: dept.name,
    teacher_code: "FAC-CSE-1040",
    assigned_courses: ["CSE101", "CSE201"],
  });
  const term = makeExamTerm({
    id: "term-ugc-final-2026",
    program_id: "prog-undergraduate",
    program_slug: "undergraduate",
    name: "Fall 2026 Final",
    exam_type: "semester_final",
    is_published: true,
  });

  return {
    seedId: "bd-university-ugc",
    programs,
    departments: [dept],
    semesters: [sem1, sem2],
    subjects,
    profiles: [student, faculty],
    examTerms: [term],
    routines: [
      makeRoutineSlot({
        id: "rtn-ugc-sun",
        subject_code: "CSE101",
        subject_title: "Structured Programming",
        day_of_week: 0,
        teacher_name: faculty.full_name,
        teacher_id: faculty.id,
        department_name: dept.name,
        semester_name: "1st Semester",
      }),
    ],
    settings: makeAdminSettings({
      institutionName: "UniCampus University",
      institutionShortName: "UCU",
      institutionPreset: "university",
    }),
  };
}
