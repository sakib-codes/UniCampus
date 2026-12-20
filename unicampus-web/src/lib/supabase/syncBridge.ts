import QRCode from "qrcode";
import {
  createEphemeralAuthClient,
  getSupabaseClient,
  isSupabaseConfigured,
  resolveStorageAccessUrl,
} from "@/lib/supabase/client";
import { queryWithSwr, invalidateQueryCache } from "@/lib/scalability/queryCache";
import { supabaseCircuitBreaker, withExponentialBackoff } from "@/lib/scalability/resilience";
import { sendPushNotification } from "@/lib/pushNotifications";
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
  SectionSwapRequest,
  Semester,
  Subject,
  TeacherWage,
} from "@/types/admin";
import {
  SCHOOL_TERMINOLOGY,
  UNIVERSITY_TERMINOLOGY,
} from "@/lib/academicPrograms";
import {
  normalizeAcademicIdFormats,
  renderAcademicIdFromPattern,
  resolveActiveAcademicIdFormat,
} from "@/lib/academicIdFormats";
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

export function extractStorageObjectPath(
  url: string | null | undefined,
  bucket: string
): string | null {
  const trimmed = (url ?? "").trim();
  if (!trimmed || !bucket) return null;
  const escapedBucket = bucket.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const match = trimmed.match(
    new RegExp(
      `/storage/v1/object/(?:public|sign|authenticated)/${escapedBucket}/([^?#]+)`
    )
  );
  const rawPath = match?.[1];
  if (!rawPath) return null;
  try {
    return decodeURIComponent(rawPath);
  } catch {
    return rawPath;
  }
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

function generateRandomTempPassword(length: number = 14): string {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789!@#$%";
  if (typeof crypto !== "undefined" && typeof crypto.getRandomValues === "function") {
    const bytes = new Uint32Array(length);
    crypto.getRandomValues(bytes);
    return Array.from(bytes, (b) => chars[b % chars.length]).join("");
  }
  let out = "";
  for (let i = 0; i < length; i++) {
    out += chars[Math.floor(Math.random() * chars.length)];
  }
  return out;
}

export interface SyncDatabaseTableStatus {
  table: string;
  rows: number | null;
  ok: boolean;
}

export interface SyncDatabaseDiagnostics {
  isLive: boolean;
  latencyMs: number;
  totalRows: number;
  tableCount: number;
  tables: SyncDatabaseTableStatus[];
  buckets: Array<{
    name: string;
    visibility: "Public" | "Private";
    purpose: string;
  }>;
}

export const DIAGNOSTIC_SCHEMA_TABLES = [
  "profiles",
  "user_roles",
  "departments",
  "semesters",
  "subjects",
  "class_routines",
  "notices",
  "payments",
  "teacher_wages",
  "student_grades",
  "course_materials",
  "attendance_sessions",
  "attendance_records",
  "direct_messages",
  "student_invoices",
  "student_inquiries",
  "section_swap_requests",
  "student_affiliations",
] as const;

export const STORAGE_BUCKET_INVENTORY: SyncDatabaseDiagnostics["buckets"] = [
  { name: "avatars", visibility: "Public", purpose: "User & institution branding logos" },
  { name: "academic-documents", visibility: "Private", purpose: "Marksheets, IDs, CVs & slips" },
  { name: "assignment-submissions", visibility: "Private", purpose: "Student coursework deliverables" },
  { name: "notices", visibility: "Public", purpose: "Official circular attachments" },
  { name: "course-materials", visibility: "Public", purpose: "Lecture slides, labs & syllabi" },
];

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
  studentProfileId?: string | null;
  studentId: string;
  studentName: string;
  departmentId?: string | null;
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
  departmentId?: string | null;
  instructorId?: string | null;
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

export type RegistrationFileKey =
  | "avatarFile"
  | "paymentSlipFile"
  | "sscMarksheetFile"
  | "hscMarksheetFile"
  | "undergradTranscriptFile"
  | "transferCertFile"
  | "cvFile"
  | "certificateFile"
  | "studentIdDocFile"
  | "fatherNidFile"
  | "motherNidFile"
  | "sscRegCardFile"
  | "hscRegCardFile"
  | "testimonialFile"
  | "undergradCertFile"
  | "teacherNidFile"
  | "bedMedFile"
  | "experienceLetterFile"
  | "bloodGroupProofFile";

export type RegistrationFilesMap = Partial<Record<RegistrationFileKey, File | null>>;

export interface SupabaseAuthResult {
  profile: Profile | null;
  error: string | null;
  needsEmailConfirmation?: boolean;
  mustChangePassword?: boolean;
}

export interface SyncSystemSettings {
  highDensityTable: boolean;
  pushNotifications: boolean;
  sessionTimeoutMinutes: number;
  classSlotDurationMinutes?: number;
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
  activeAcademicYear?: string;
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

export type CourseLessonStatus = "planned" | "in_progress" | "completed";

export interface SyncCourseLesson {
  id: string;
  departmentId?: string | null;
  semesterName?: string | null;
  courseCode: string;
  courseTitle: string;
  section: string;
  teacherId?: string | null;
  teacherName: string;
  routineId?: string | null;
  lessonNumber: number;
  dayOfWeek?: number | null;
  scheduledDate?: string | null;
  moduleTitle: string;
  topics: string;
  homeworkOrNotes?: string | null;
  status: CourseLessonStatus;
  createdAt: string;
  updatedAt: string;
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
  examTermId?: string | null;
  examTermName?: string | null;
  isOptionalSubject?: boolean;
  cqPassed?: boolean;
  mcqPassed?: boolean;
  practicalPassed?: boolean;
}

export interface SyncAttendanceSessionPayload {
  dbSessionId?: string;
  sessionId: string;
  departmentId?: string | null;
  instructorId?: string | null;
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
}

export interface SyncAttendanceCheckInResult {
  success: boolean;
  error?: string;
  method?: "QR" | "PIN";
  checkInTime?: string;
  sessionId?: string;
  courseCode?: string;
  studentId?: string;
  studentName?: string;
}

export type SyncAttendanceStatus =
  | "present"
  | "late"
  | "absent"
  | "excused"
  | "unscanned";

export type SyncCheckInMethod = "QR" | "PIN" | "MANUAL" | "--";

export interface SyncAttendanceRecordRow {
  id: string;
  sessionId: string;
  sessionRunId?: string | null;
  departmentId?: string | null;
  courseCode: string;
  courseTitle?: string | null;
  section: string;
  dateStr: string;
  attendanceDate: string;
  studentProfileId: string;
  studentId?: string | null;
  studentName?: string | null;
  status: SyncAttendanceStatus;
  checkInMethod: SyncCheckInMethod;
  checkInTime: string;
  recordedBy?: string | null;
  checkedInAt: string;
}

export interface SyncAttendanceRecordUpsert {
  sessionId: string;
  sessionRunId?: string | null;
  departmentId?: string | null;
  courseCode: string;
  courseTitle?: string | null;
  section: string;
  dateStr: string;
  attendanceDate?: string;
  studentProfileId: string;
  studentId?: string | null;
  studentName?: string | null;
  status: SyncAttendanceStatus;
  checkInMethod: SyncCheckInMethod;
  checkInTime: string;
  recordedBy?: string | null;
}

export interface SyncStudentInquiry {
  id: string;
  studentProfileId: string;
  studentId: string | null;
  studentName: string;
  teacherProfileId: string | null;
  teacherName: string | null;
  courseCode: string;
  subject: string;
  message: string;
  attachmentName: string | null;
  attachmentUrl: string | null;
  inquiryType: "general" | "medical" | "advising";
  status: "open" | "replied" | "approved" | "closed";
  replyText: string | null;
  repliedAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface SyncStudentAffiliation {
  id: string;
  studentProfileId: string;
  organizationName: string;
  roleTitle: string;
  category: "club" | "society" | "lab" | "sports" | "volunteer";
  startDate: string | null;
  status: "active" | "alumni";
  createdAt: string;
  updatedAt: string;
}

export interface SyncDirectMessage {
  id: string;
  threadId: string;
  senderId: string | null;
  senderName: string;
  recipientId: string | null;
  recipientName: string;
  body: string;
  attachmentUrl: string | null;
  isRead: boolean;
  reactions: Record<string, string[]>;
  isPinned: boolean;
  createdAt: string;
  editedAt?: string | null;
}

export interface SyncMfaStatus {
  enabled: boolean;
  verifiedFactorId: string | null;
  friendlyName: string | null;
  aal: "aal1" | "aal2" | null;
  nextAal: "aal1" | "aal2" | null;
}

export interface SyncMfaEnrollment {
  factorId: string;
  qrCodeDataUrl: string;
  secret: string;
  uri: string;
}

function normalizeSectionToken(raw: string): string {
  const cleaned = raw.trim().toLowerCase().replace(/\s*\([^)]*\)\s*/g, " ").trim();
  const slugMatch =
    cleaned.match(/-sec-([a-z0-9-]+)$/i) ||
    cleaned.match(/^sec(?:tion)?[\s_-]+([a-z0-9\s_-]+)$/i) ||
    cleaned.match(/^sec([a-z0-9]+)$/i);
  const rawToken = (slugMatch ? slugMatch[1] : cleaned).trim();
  const token = rawToken.replace(/[\s_-]+/g, "-").replace(/^-+|-+$/g, "");
  const numToLetter: Record<string, string> = {
    "1": "a",
    "2": "b",
    "3": "c",
    "4": "d",
    "5": "e",
    "6": "f",
  };
  return numToLetter[token] ?? token;
}

export function matchesSectionName(
  candidateSection?: string | null,
  targetSection?: string | null
): boolean {
  const cleanTarget = targetSection?.trim().toLowerCase();
  if (!cleanTarget || cleanTarget === "all" || cleanTarget === "all sections") {
    return true;
  }
  if (!candidateSection || !candidateSection.trim()) return false;
  return normalizeSectionToken(candidateSection) === normalizeSectionToken(targetSection!);
}

export function normalizeReactionsMap(raw: unknown): Record<string, string[]> {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const out: Record<string, string[]> = {};
  for (const [emoji, val] of Object.entries(raw as Record<string, unknown>)) {
    if (!emoji || !Array.isArray(val)) continue;
    const unique = Array.from(
      new Set(val.map((v) => (typeof v === "string" ? v.trim() : "")).filter(Boolean))
    );
    if (unique.length > 0) {
      out[emoji] = unique;
    }
  }
  return out;
}

export function getTodayAttendanceDateKey(date: Date = new Date()): string {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, "0");
  const d = String(date.getDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

export function normalizeAttendanceSection(section: string | null | undefined): string {
  if (!section || typeof section !== "string") return "Section A";
  const stripped = section.replace(/\s*\([^)]*\)\s*/g, " ").replace(/\s+/g, " ").trim();
  if (!stripped) return "Section A";
  if (/^[A-Za-z0-9]{1,3}$/.test(stripped)) {
    return `Section ${stripped.toUpperCase()}`;
  }
  const secMatch = stripped.match(/^section\s+(.+)$/i);
  if (secMatch) {
    const code = secMatch[1].trim();
    return `Section ${code.length <= 3 ? code.toUpperCase() : code}`;
  }
  return stripped;
}

export function extractShortSectionCode(section: string | null | undefined): string {
  const normalized = normalizeAttendanceSection(section);
  const match = normalized.match(/^Section\s+(.+)$/i);
  const code = match ? match[1].trim() : normalized;
  return code.replace(/[^A-Za-z0-9_-]/g, "").toUpperCase() || "A";
}

export function buildAttendanceSessionKey(
  courseCode: string,
  section: string,
  dateKey: string = getTodayAttendanceDateKey()
): string {
  const cleanCourse = (courseCode || "").trim().toUpperCase();
  const cleanSection = normalizeAttendanceSection(section);
  const cleanDate = (dateKey || getTodayAttendanceDateKey()).trim();
  return `${cleanCourse}::${cleanSection}::${cleanDate}`;
}

function mapAttendanceSessionRow(row: Record<string, unknown>): {
  dbSessionId: string;
  session: SyncAttendanceSessionPayload;
  roster: unknown[];
} {
  const dbSessionId = String(row.id || "");
  return {
    dbSessionId,
    session: {
      dbSessionId,
      sessionId: String(row.session_id || "ATT-LIVE"),
      departmentId: row.department_id ? String(row.department_id) : null,
      instructorId: row.instructor_id ? String(row.instructor_id) : null,
      courseCode: String(row.course_code || ""),
      courseName: String(row.course_title || "Course"),
      section: String(row.section || "Section A"),
      room: String(row.room || "Classroom"),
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
}

function stripDataUrl(val: string | null | undefined): string | null {
  if (!val || typeof val !== "string") return null;
  const trimmed = val.trim();
  if (!trimmed || trimmed.startsWith("data:") || trimmed.startsWith("blob:")) return null;
  return trimmed;
}

function appendRegistrationFilesToFormData(
  formData: FormData,
  files?: RegistrationFilesMap
): void {
  if (!files) return;
  const keys: RegistrationFileKey[] = [
    "avatarFile",
    "paymentSlipFile",
    "sscMarksheetFile",
    "hscMarksheetFile",
    "undergradTranscriptFile",
    "transferCertFile",
    "cvFile",
    "certificateFile",
    "studentIdDocFile",
    "fatherNidFile",
    "motherNidFile",
    "sscRegCardFile",
    "hscRegCardFile",
    "testimonialFile",
    "undergradCertFile",
    "teacherNidFile",
    "bedMedFile",
    "experienceLetterFile",
    "bloodGroupProofFile",
  ];
  for (const key of keys) {
    const file = files[key];
    if (file instanceof File) {
      formData.append(key, file);
    }
  }
}

async function uploadRegistrationFilesAuthenticated(
  authUserId: string,
  payload: Omit<Profile, "id" | "created_at">,
  files?: RegistrationFilesMap
): Promise<Omit<Profile, "id" | "created_at">> {
  if (!files) {
    return {
      ...payload,
      avatar_url: stripDataUrl(payload.avatar_url) || "",
      admission_payment: payload.admission_payment
        ? {
            ...payload.admission_payment,
            slip_preview_url: stripDataUrl(payload.admission_payment.slip_preview_url) || undefined,
          }
        : payload.admission_payment,
    };
  }

  let nextAvatarUrl = stripDataUrl(payload.avatar_url) || "";
  if (files.avatarFile) {
    const uploadedAvatar = await supabaseSyncBridge.uploadAvatarFile(
      files.avatarFile,
      authUserId
    );
    if (uploadedAvatar) nextAvatarUrl = uploadedAvatar;
  }

  let nextAdmissionPayment = payload.admission_payment
    ? {
        ...payload.admission_payment,
        slip_preview_url: stripDataUrl(payload.admission_payment.slip_preview_url) || undefined,
      }
    : payload.admission_payment;

  if (files.paymentSlipFile && nextAdmissionPayment) {
    const slip = await supabaseSyncBridge.uploadAcademicDocumentFile(
      files.paymentSlipFile,
      authUserId,
      "payment-slips"
    );
    nextAdmissionPayment = {
      ...nextAdmissionPayment,
      slip_filename: files.paymentSlipFile.name,
      slip_preview_url: slip.signedUrl,
    };
  }

  let nextBoardExams = payload.board_exams ? [...payload.board_exams] : [];
  if (files.sscMarksheetFile) {
    const sscUpload = await supabaseSyncBridge.uploadAcademicDocumentFile(
      files.sscMarksheetFile,
      authUserId,
      "ssc-marksheets"
    );
    nextBoardExams = nextBoardExams.map((ex) =>
      ex.exam === "SSC"
        ? {
            ...ex,
            marksheet_filename: files.sscMarksheetFile!.name,
            marksheet_url: sscUpload.signedUrl,
          }
        : ex
    );
  }
  if (files.hscMarksheetFile) {
    const hscUpload = await supabaseSyncBridge.uploadAcademicDocumentFile(
      files.hscMarksheetFile,
      authUserId,
      "hsc-marksheets"
    );
    nextBoardExams = nextBoardExams.map((ex) =>
      ex.exam === "HSC"
        ? {
            ...ex,
            marksheet_filename: files.hscMarksheetFile!.name,
            marksheet_url: hscUpload.signedUrl,
          }
        : ex
    );
  }

  let nextUndergradDossier = payload.undergrad_dossier
    ? { ...payload.undergrad_dossier }
    : payload.undergrad_dossier;
  if (files.undergradTranscriptFile && nextUndergradDossier) {
    const ugUpload = await supabaseSyncBridge.uploadAcademicDocumentFile(
      files.undergradTranscriptFile,
      authUserId,
      "undergrad-transcripts"
    );
    nextUndergradDossier = {
      ...nextUndergradDossier,
      transcript_filename: files.undergradTranscriptFile.name,
      transcript_url: ugUpload.signedUrl,
    };
  }

  if (files.transferCertFile) {
    await supabaseSyncBridge.uploadAcademicDocumentFile(
      files.transferCertFile,
      authUserId,
      "transfer-certificates"
    );
  }

  let nextTeacherQual = payload.teacher_qualifications
    ? { ...payload.teacher_qualifications }
    : payload.teacher_qualifications;
  if (files.cvFile && nextTeacherQual) {
    const cvUpload = await supabaseSyncBridge.uploadAcademicDocumentFile(
      files.cvFile,
      authUserId,
      "faculty-cv"
    );
    nextTeacherQual = {
      ...nextTeacherQual,
      cv_filename: files.cvFile.name,
      cv_url: cvUpload.signedUrl,
    };
  }
  if (files.certificateFile && nextTeacherQual) {
    const certUpload = await supabaseSyncBridge.uploadAcademicDocumentFile(
      files.certificateFile,
      authUserId,
      "faculty-certificates"
    );
    nextTeacherQual = {
      ...nextTeacherQual,
      certificate_filename: files.certificateFile.name,
      certificate_url: certUpload.signedUrl,
    };
  }

  return {
    ...payload,
    avatar_url: nextAvatarUrl,
    admission_payment: nextAdmissionPayment,
    board_exams: nextBoardExams,
    undergrad_dossier: nextUndergradDossier,
    teacher_qualifications: nextTeacherQual,
  };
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

  // LIVE SUPABASE AUTHENTICATION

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

      return {
        profile: normalizeProfileRow(profileRow as Record<string, unknown>),
        error: null,
        mustChangePassword: Boolean(data.user.user_metadata?.must_change_password),
      };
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
    deptCode: string,
    files?: RegistrationFilesMap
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

      if (
        Array.isArray(signUpData.user.identities) &&
        signUpData.user.identities.length === 0
      ) {
        return {
          profile: null,
          error:
            "An account with this email already exists. Please sign in or check your application status.",
        };
      }

      const userId = signUpData.user.id;
      const hasActiveSession = Boolean(signUpData.session);

      if (!hasActiveSession) {
        const sanitizedPayload: Omit<Profile, "id" | "created_at"> = {
          ...payload,
          email: normalizedEmail,
          avatar_url: stripDataUrl(payload.avatar_url) || "",
          admission_payment: payload.admission_payment
            ? {
                ...payload.admission_payment,
                slip_preview_url:
                  stripDataUrl(payload.admission_payment.slip_preview_url) || undefined,
              }
            : payload.admission_payment,
        };

        const formData = new FormData();
        formData.append("userId", userId);
        formData.append("email", normalizedEmail);
        formData.append("deptCode", deptCode);
        formData.append("payload", JSON.stringify(sanitizedPayload));
        appendRegistrationFilesToFormData(formData, files);

        const res = await fetch("/api/register/complete", {
          method: "POST",
          body: formData,
        });
        const json = (await res.json().catch(() => ({}))) as {
          ok?: boolean;
          profile?: Profile;
          error?: string;
        };
        if (!res.ok || !json.profile) {
          return {
            profile: null,
            error:
              json.error ||
              "Account created, but failed to persist your registration dossier.",
            needsEmailConfirmation: true,
          };
        }

        return {
          profile: json.profile,
          error: null,
          needsEmailConfirmation: true,
        };
      }

      // Active session available: upload files directly and resolve UUIDs
      const uploadedPayload = await uploadRegistrationFilesAuthenticated(
        userId,
        payload,
        files
      );

      // Resolve live Postgres department & semester UUIDs when registering
      let resolvedDeptId: string | null = isUuid(uploadedPayload.department_id)
        ? uploadedPayload.department_id
        : null;
      if (!resolvedDeptId) {
        const { data: deptRow } = await client
          .from("departments")
          .select("id")
          .ilike("code", deptCode)
          .maybeSingle();
        resolvedDeptId = deptRow?.id ?? null;
      }

      let resolvedSemId: string | null = isUuid(uploadedPayload.semester_id)
        ? uploadedPayload.semester_id
        : null;
      if (!resolvedSemId && resolvedDeptId && uploadedPayload.semester_name) {
        const { data: semRow } = await client
          .from("semesters")
          .select("id")
          .eq("department_id", resolvedDeptId)
          .eq("name", uploadedPayload.semester_name)
          .maybeSingle();
        resolvedSemId = semRow?.id ?? null;
      }

      let studentId = uploadedPayload.student_id;
      let teacherCode = uploadedPayload.teacher_code;

      if (uploadedPayload.role === "student" || uploadedPayload.role === "teacher") {
        const atomicId = await this.generateAtomicAcademicId(
          uploadedPayload.role,
          deptCode,
          new Date().getFullYear()
        );
        if (atomicId) {
          if (uploadedPayload.role === "student") studentId = atomicId;
          if (uploadedPayload.role === "teacher") teacherCode = atomicId;
        }
      }

      const insertRow = {
        id: userId,
        full_name: uploadedPayload.full_name,
        email: normalizedEmail,
        role: uploadedPayload.role,
        program_id: isUuid(uploadedPayload.program_id) ? uploadedPayload.program_id : null,
        department_id: resolvedDeptId,
        program_name: uploadedPayload.program_name || null,
        semester_id: resolvedSemId,
        academic_group: uploadedPayload.academic_group || null,
        section_name: uploadedPayload.section_name || "Section A",
        shift_name: uploadedPayload.shift_name || "Morning",
        undergrad_dossier: uploadedPayload.undergrad_dossier || null,
        student_id: studentId,
        teacher_code: teacherCode,
        avatar_url: uploadedPayload.avatar_url || null,
        is_approved: false,
        account_status: "pending",
        phone: uploadedPayload.phone || null,
        emergency_phone: uploadedPayload.emergency_phone || null,
        date_of_birth: uploadedPayload.date_of_birth || null,
        gender: uploadedPayload.gender || null,
        blood_group: uploadedPayload.blood_group || null,
        religion: uploadedPayload.religion || null,
        nationality: uploadedPayload.nationality || "Bangladeshi",
        id_document_type: uploadedPayload.id_document_type || null,
        nid_or_birth_cert: uploadedPayload.nid_or_birth_cert || null,
        father_name: uploadedPayload.father_name || null,
        father_phone: uploadedPayload.father_phone || null,
        mother_name: uploadedPayload.mother_name || null,
        mother_phone: uploadedPayload.mother_phone || null,
        present_address: uploadedPayload.present_address || null,
        permanent_address: uploadedPayload.permanent_address || null,
        academic_year: uploadedPayload.academic_year || null,
        board_exams: uploadedPayload.board_exams || [],
        teacher_qualifications: uploadedPayload.teacher_qualifications || null,
        admission_payment: uploadedPayload.admission_payment || null,
        email_verified: Boolean(uploadedPayload.email_verified),
        email_verified_at: uploadedPayload.email_verified ? new Date().toISOString() : null,
        phone_verified: Boolean(uploadedPayload.phone_verified),
        phone_verified_at: uploadedPayload.phone_verified ? new Date().toISOString() : null,
      };

      const { data: inserted, error: insertErr } = await client
        .from("profiles")
        .upsert(insertRow, { onConflict: "id" })
        .select("*, departments:department_id(name, code), semesters:semester_id(name)")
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
        profile: inserted
          ? normalizeProfileRow(inserted as Record<string, unknown>)
          : {
              ...uploadedPayload,
              id: userId,
              student_id: studentId,
              teacher_code: teacherCode,
              created_at: new Date().toISOString(),
            },
        error: null,
        needsEmailConfirmation: false,
      };
    } catch (err) {
      return {
        profile: null,
        error: err instanceof Error ? err.message : "Failed to complete Supabase registration.",
      };
    }
  },

  async signOut(): Promise<void> {
    invalidateQueryCache();
    const client = getSupabaseClient();
    if (!client) return;
    try {
      await client.removeAllChannels();
    } catch {
      // ignore offline channel cleanup error
    }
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
      const { data, error } = await client.auth.getUser();
      const user = data.user;
      if (error || !user || !user.email) return null;
      const meta = (user.user_metadata || {}) as Record<string, string | undefined>;
      const fullName = meta.full_name || meta.name || "";
      const parts = fullName.trim().split(/\s+/).filter(Boolean);
      const rawGiven = (meta.given_name || "").trim();
      const rawFamily = (meta.family_name || "").trim();
      const hasSingleWordFamily =
        Boolean(rawFamily) && rawFamily.split(/\s+/).length === 1;
      const firstName =
        hasSingleWordFamily && rawGiven
          ? rawGiven
          : parts.length > 1
            ? parts.slice(0, -1).join(" ")
            : parts[0] || rawGiven;
      const lastName =
        hasSingleWordFamily && rawFamily
          ? rawFamily
          : parts.length > 1
            ? parts[parts.length - 1]
            : rawFamily;
      return {
        id: user.id,
        email: user.email.trim().toLowerCase(),
        firstName,
        lastName,
        avatarUrl: meta.avatar_url || meta.picture || "",
        provider: user.app_metadata?.provider || "google",
      };
    } catch {
      return null;
    }
  },

  async completeOAuthProfile(
    payload: Omit<Profile, "id" | "created_at">,
    deptCode: string,
    files?: RegistrationFilesMap
  ): Promise<SupabaseAuthResult> {
    const client = getSupabaseClient();
    if (!client) {
      return { profile: null, error: "Supabase is not configured." };
    }

    try {
      const { data: userData, error: userErr } = await client.auth.getUser();
      const user = userData.user;
      if (userErr || !user) {
        return { profile: null, error: "No active Google session found. Please sign in with Google again." };
      }

      const authEmail = (user.email || payload.email).trim().toLowerCase();
      if (typeof window !== "undefined") {
        const formData = new FormData();
        formData.append("userId", user.id);
        formData.append("email", authEmail);
        formData.append("deptCode", deptCode);
        formData.append(
          "payload",
          JSON.stringify({
            ...payload,
            email: authEmail,
            avatar_url: stripDataUrl(payload.avatar_url) || "",
            admission_payment: payload.admission_payment
              ? {
                  ...payload.admission_payment,
                  slip_preview_url:
                    stripDataUrl(payload.admission_payment.slip_preview_url) || undefined,
                }
              : payload.admission_payment,
          })
        );
        appendRegistrationFilesToFormData(formData, files);

        const completeRes = await fetch("/api/register/complete", {
          method: "POST",
          body: formData,
        }).catch(() => null);

        if (completeRes && completeRes.status !== 503) {
          const completeJson = (await completeRes.json().catch(() => ({}))) as {
            profile?: Profile;
            error?: string;
          };
          if (completeRes.ok && completeJson.profile) {
            return { profile: completeJson.profile, error: null };
          }
          if (completeRes.status >= 400 && completeJson.error) {
            return { profile: null, error: completeJson.error };
          }
        }
      }

      const uploadedPayload = await uploadRegistrationFilesAuthenticated(
        user.id,
        payload,
        files
      );

      let resolvedDeptId: string | null = isUuid(uploadedPayload.department_id)
        ? uploadedPayload.department_id
        : null;
      if (!resolvedDeptId) {
        const { data: deptRow } = await client
          .from("departments")
          .select("id")
          .ilike("code", deptCode)
          .maybeSingle();
        resolvedDeptId = deptRow?.id ?? null;
      }

      let resolvedSemId: string | null = isUuid(uploadedPayload.semester_id)
        ? uploadedPayload.semester_id
        : null;
      if (!resolvedSemId && resolvedDeptId && uploadedPayload.semester_name) {
        const { data: semRow } = await client
          .from("semesters")
          .select("id")
          .eq("department_id", resolvedDeptId)
          .eq("name", uploadedPayload.semester_name)
          .maybeSingle();
        resolvedSemId = semRow?.id ?? null;
      }

      let studentId = uploadedPayload.student_id;
      let teacherCode = uploadedPayload.teacher_code;
      if (uploadedPayload.role === "student" || uploadedPayload.role === "teacher") {
        const atomicId = await this.generateAtomicAcademicId(
          uploadedPayload.role,
          deptCode,
          new Date().getFullYear()
        );
        if (atomicId) {
          if (uploadedPayload.role === "student") studentId = atomicId;
          if (uploadedPayload.role === "teacher") teacherCode = atomicId;
        }
      }

      const insertRow = {
        id: user.id,
        full_name: uploadedPayload.full_name,
        email: (user.email || uploadedPayload.email).trim().toLowerCase(),
        role: uploadedPayload.role,
        program_id: isUuid(uploadedPayload.program_id) ? uploadedPayload.program_id : null,
        department_id: resolvedDeptId,
        program_name: uploadedPayload.program_name || null,
        semester_id: resolvedSemId,
        academic_group: uploadedPayload.academic_group || null,
        section_name: uploadedPayload.section_name || "Section A",
        shift_name: uploadedPayload.shift_name || "Morning",
        undergrad_dossier: uploadedPayload.undergrad_dossier || null,
        student_id: studentId,
        teacher_code: teacherCode,
        avatar_url: uploadedPayload.avatar_url || null,
        is_approved: false,
        account_status: "pending",
        phone: uploadedPayload.phone || null,
        emergency_phone: uploadedPayload.emergency_phone || null,
        date_of_birth: uploadedPayload.date_of_birth || null,
        gender: uploadedPayload.gender || null,
        blood_group: uploadedPayload.blood_group || null,
        religion: uploadedPayload.religion || null,
        nationality: uploadedPayload.nationality || "Bangladeshi",
        id_document_type: uploadedPayload.id_document_type || null,
        nid_or_birth_cert: uploadedPayload.nid_or_birth_cert || null,
        father_name: uploadedPayload.father_name || null,
        father_phone: uploadedPayload.father_phone || null,
        mother_name: uploadedPayload.mother_name || null,
        mother_phone: uploadedPayload.mother_phone || null,
        present_address: uploadedPayload.present_address || null,
        permanent_address: uploadedPayload.permanent_address || null,
        academic_year: uploadedPayload.academic_year || null,
        board_exams: uploadedPayload.board_exams || [],
        teacher_qualifications: uploadedPayload.teacher_qualifications || null,
        admission_payment: uploadedPayload.admission_payment || null,
        email_verified: true,
        email_verified_at: new Date().toISOString(),
        phone_verified: Boolean(uploadedPayload.phone_verified),
        phone_verified_at: uploadedPayload.phone_verified ? new Date().toISOString() : null,
      };

      const { data: inserted, error: insertErr } = await client
        .from("profiles")
        .upsert(insertRow, { onConflict: "id" })
        .select("*, departments:department_id(name, code), semesters:semester_id(name)")
        .maybeSingle();

      if (insertErr) {
        return { profile: null, error: insertErr.message };
      }

      invalidateQueryCache("profiles:");
      return {
        profile: inserted
          ? normalizeProfileRow(inserted as Record<string, unknown>)
          : {
              ...uploadedPayload,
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
      const { data: userData, error: userErr } = await client.auth.getUser();
      const userId = userData.user?.id;
      if (userErr || !userId) return null;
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

  // ATOMIC RPC & SWR-CACHED READS

  /** Calls Postgres atomic RPC `generate_academic_id` and formats using live `system_settings` */
  async generateAtomicAcademicId(
    role: "student" | "teacher",
    deptCode: string,
    admissionYear: number = new Date().getFullYear()
  ): Promise<string | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          const safeDept = (deptCode || "GEN").trim().toUpperCase() || "GEN";
          let activeFormat = resolveActiveAcademicIdFormat(role);

          try {
            const { data: settingsRow } = await client
              .from("system_settings")
              .select(
                "academic_id_formats, active_student_id_format_id, active_teacher_id_format_id"
              )
              .eq("id", "global")
              .maybeSingle();

            if (settingsRow) {
              const formats = normalizeAcademicIdFormats(
                settingsRow.academic_id_formats
              );
              const activeId =
                role === "student"
                  ? settingsRow.active_student_id_format_id
                    ? String(settingsRow.active_student_id_format_id)
                    : undefined
                  : settingsRow.active_teacher_id_format_id
                    ? String(settingsRow.active_teacher_id_format_id)
                    : undefined;
              activeFormat = resolveActiveAcademicIdFormat(
                role,
                formats,
                activeId
              );
            }
          } catch {
            // Fall back to default canonical format if settings read fails
          }

          const { data, error } = await client.rpc("generate_academic_id", {
            p_role: role,
            p_dept_code: safeDept,
            p_admission_year: admissionYear,
          });
          if (error) throw error;

          const rawAtomic = typeof data === "string" ? data : null;
          const trailingDigits = rawAtomic?.match(/(\d+)$/)?.[1];
          let seq = Math.max(
            Number(activeFormat.startSeq) || 1,
            trailingDigits ? Number(trailingDigits) : 1
          );
          let candidate = renderAcademicIdFromPattern(
            activeFormat.pattern,
            safeDept,
            seq,
            admissionYear
          );

          const idCol = role === "student" ? "student_id" : "teacher_code";
          try {
            for (let attempt = 0; attempt < 20; attempt++) {
              const { data: taken } = await client
                .from("profiles")
                .select("id")
                .eq(idCol, candidate)
                .maybeSingle();
              if (!taken) break;
              seq += 1;
              candidate = renderAcademicIdFromPattern(
                activeFormat.pattern,
                safeDept,
                seq,
                admissionYear
              );
            }
          } catch {
            // RLS may block broad profile lookups for newly registered callers
          }

          return candidate;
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
      { ttlMs: 120_000, staleMs: 600_000 }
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

    const ext = (file.name.split(".").pop() || "png").toLowerCase();
    const inferredMime =
      file.type ||
      (ext === "jpg" || ext === "jpeg"
        ? "image/jpeg"
        : ext === "webp"
          ? "image/webp"
          : ext === "png"
            ? "image/png"
            : "");
    if (!["image/jpeg", "image/png", "image/webp"].includes(inferredMime)) {
      throw new Error("Institution logo must be a JPG, PNG, or WebP image.");
    }

    const path = `branding/institution-logo-${Date.now()}.${ext}`;
    const primary = await client.storage
      .from("avatars")
      .upload(path, file, {
        upsert: true,
        cacheControl: "3600",
        contentType: inferredMime,
      });

    if (primary.error || !primary.data) {
      throw new Error(
        primary.error?.message || "Failed to upload institution logo to avatars bucket."
      );
    }

    const { data: pub } = client.storage
      .from("avatars")
      .getPublicUrl(primary.data.path);
    return pub.publicUrl;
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
      { ttlMs: 120_000, staleMs: 600_000 }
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
      { ttlMs: 120_000, staleMs: 600_000 }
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
              return ((data as Record<string, unknown>[]) || []).map((row) => ({
                ...(row as unknown as Subject),
                prerequisites: Array.isArray(row.prerequisites)
                  ? row.prerequisites
                      .map((p) => String(p).trim().toUpperCase())
                      .filter(Boolean)
                  : [],
              }));
            }),
          fallback
        ),
      { ttlMs: 120_000, staleMs: 600_000 }
    );
  },

  /** Cursor-paginated profiles query (O(log N) keyset pagination instead of OFFSET) */
  async fetchProfilesPage(
    options: {
      departmentId?: string;
      status?: string;
      cursorCreatedAt?: string;
      cursorId?: string;
      limit?: number;
    },
    fallback: () => Profile[]
  ): Promise<{ items: Profile[]; nextCursor: string | null; nextCursorId?: string | null }> {
    const client = getSupabaseClient();
    const limit = options.limit ?? 50;
    if (!client) {
      return { items: fallback().slice(0, limit), nextCursor: null, nextCursorId: null };
    }

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          let query = client
            .from("profiles")
            .select("*, departments:department_id(name, code), semesters:semester_id(name)")
            .order("created_at", { ascending: false })
            .order("id", { ascending: false })
            .limit(limit + 1);

          if (options.departmentId && options.departmentId !== "all" && isUuid(options.departmentId)) {
            query = query.eq("department_id", options.departmentId);
          }
          if (options.status && options.status !== "all") {
            query = query.eq("account_status", options.status);
          }
          if (options.cursorCreatedAt) {
            if (options.cursorId && isUuid(options.cursorId)) {
              query = query.or(
                `created_at.lt.${options.cursorCreatedAt},and(created_at.eq.${options.cursorCreatedAt},id.lt.${options.cursorId})`
              );
            } else {
              query = query.lt("created_at", options.cursorCreatedAt);
            }
          }

          const { data, error } = await query;
          if (error) throw error;
          const rows = ((data as Record<string, unknown>[]) || []).map(normalizeProfileRow);
          const hasMore = rows.length > limit;
          const items = hasMore ? rows.slice(0, limit) : rows;
          const lastItem = hasMore ? items[items.length - 1] : undefined;
          return {
            items,
            nextCursor: lastItem?.created_at ?? null,
            nextCursorId: lastItem?.id ?? null,
          };
        }),
      () => ({ items: fallback().slice(0, limit), nextCursor: null, nextCursorId: null })
    );
  },

  /** Paginates all accessible profiles for verified staff (>100 profile support) */
  async fetchAllProfiles(options?: {
    departmentId?: string;
    status?: string;
  }): Promise<Profile[]> {
    const client = getSupabaseClient();
    if (!client) return [];

    const dedup = new Map<string, Profile>();
    let cursorCreatedAt: string | undefined;
    let cursorId: string | undefined;
    const maxPages = 50;

    for (let pageIdx = 0; pageIdx < maxPages; pageIdx++) {
      const page = await this.fetchProfilesPage(
        {
          departmentId: options?.departmentId,
          status: options?.status,
          cursorCreatedAt,
          cursorId,
          limit: 200,
        },
        () => []
      );
      for (const item of page.items) {
        dedup.set(item.id, item);
      }
      if (!page.nextCursor || page.items.length === 0) {
        break;
      }
      cursorCreatedAt = page.nextCursor;
      cursorId = page.nextCursorId ?? undefined;
    }

    return Array.from(dedup.values());
  },

  /** Fetches non-sensitive approved active campus directory via SECURITY DEFINER RPC */
  async fetchCampusDirectory(): Promise<Profile[]> {
    const client = getSupabaseClient();
    if (!client) return [];
    const { data: sessionData } = await client.auth.getSession();
    if (!sessionData.session?.user) return [];

    return queryWithSwr(
      "profiles:directory",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const { data, error } = await client.rpc("get_campus_directory");
              if (error) throw error;
              return ((data as Record<string, unknown>[]) || []).map((row) => ({
                id: String(row.id),
                full_name: String(row.full_name || ""),
                email: String(row.email || ""),
                role: (row.role as Profile["role"]) || "student",
                admin_role: (row.admin_role as Profile["admin_role"]) || undefined,
                student_id: row.student_id ? String(row.student_id) : null,
                teacher_code: row.teacher_code ? String(row.teacher_code) : null,
                department_id: row.department_id ? String(row.department_id) : "",
                department_name: row.department_name ? String(row.department_name) : undefined,
                semester_id: null,
                semester_name: row.semester_name ? String(row.semester_name) : null,
                program_id: row.program_id ? String(row.program_id) : null,
                program_name: row.program_name ? String(row.program_name) : null,
                academic_group: row.academic_group ? String(row.academic_group) : null,
                avatar_url: row.avatar_url ? String(row.avatar_url) : "",
                availability_status: row.availability_status
                  ? String(row.availability_status)
                  : null,
                office_room: row.office_room ? String(row.office_room) : null,
                office_hours: row.office_hours ? String(row.office_hours) : null,
                bio: row.bio ? String(row.bio) : null,
                is_approved: Boolean(row.is_approved ?? true),
                account_status: (row.account_status as Profile["account_status"]) || "active",
                created_at: "",
              })) as Profile[];
            }),
          () => []
        ),
      { ttlMs: 60_000, staleMs: 300_000 }
    );
  },

  // LIVE POSTGRES MUTATIONS (DEPARTMENTS, SUBJECTS, PROFILES)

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
            prerequisites: Array.isArray(data.prerequisites)
              ? data.prerequisites
                  .map((p) => String(p).trim().toUpperCase())
                  .filter(Boolean)
              : [],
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
            ...(updates.prerequisites !== undefined
              ? {
                  prerequisites: updates.prerequisites
                    .map((p) => String(p).trim().toUpperCase())
                    .filter(Boolean),
                }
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
        if (updates.base_salary !== undefined) {
          row.base_salary =
            typeof updates.base_salary === "number" &&
            Number.isFinite(updates.base_salary) &&
            updates.base_salary >= 0
              ? Math.round(updates.base_salary * 100) / 100
              : null;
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
    updates: {
      full_name?: string;
      phone?: string;
      emergency_phone?: string;
      notification_preferences?: Record<string, unknown>;
    }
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
            ...(updates.notification_preferences !== undefined
              ? { notification_preferences: updates.notification_preferences }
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

  async verifyCurrentPassword(
    email: string,
    currentPassword: string
  ): Promise<{ ok: boolean; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: true };
    const cleanEmail = email.trim().toLowerCase();
    if (!cleanEmail || !currentPassword) {
      return { ok: false, error: "Email and current password are required." };
    }
    try {
      const { data, error } = await client.auth.signInWithPassword({
        email: cleanEmail,
        password: currentPassword,
      });
      if (error || !data.user) {
        return {
          ok: false,
          error: error?.message || "Current password is incorrect.",
        };
      }
      return { ok: true };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : "Could not verify current password.",
      };
    }
  },

  async signOutOtherSessions(): Promise<{ ok: boolean; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: true };
    try {
      const { error } = await client.auth.signOut({ scope: "others" });
      if (error) return { ok: false, error: error.message };
      return { ok: true };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : "Could not sign out other sessions.",
      };
    }
  },

  async fetchDatabaseDiagnostics(): Promise<SyncDatabaseDiagnostics> {
    const client = getSupabaseClient();
    if (!client) {
      return {
        isLive: false,
        latencyMs: 0,
        totalRows: 0,
        tableCount: DIAGNOSTIC_SCHEMA_TABLES.length,
        tables: DIAGNOSTIC_SCHEMA_TABLES.map((table) => ({
          table,
          rows: null,
          ok: true,
        })),
        buckets: STORAGE_BUCKET_INVENTORY,
      };
    }

    const start = typeof performance !== "undefined" ? performance.now() : Date.now();
    const results = await Promise.all(
      DIAGNOSTIC_SCHEMA_TABLES.map(async (table): Promise<SyncDatabaseTableStatus> => {
        try {
          const { count, error } = await client
            .from(table)
            .select("*", { count: "exact", head: true });
          if (error) {
            return { table, rows: null, ok: false };
          }
          return { table, rows: typeof count === "number" ? count : 0, ok: true };
        } catch {
          return { table, rows: null, ok: false };
        }
      })
    );
    const end = typeof performance !== "undefined" ? performance.now() : Date.now();
    const latencyMs = Math.max(1, Math.round(end - start));
    const totalRows = results.reduce((acc, item) => acc + (item.rows ?? 0), 0);

    return {
      isLive: true,
      latencyMs,
      totalRows,
      tableCount: DIAGNOSTIC_SCHEMA_TABLES.length,
      tables: results,
      buckets: STORAGE_BUCKET_INVENTORY,
    };
  },

  async getPasswordStatus(): Promise<{ hasPassword: boolean }> {
    const client = getSupabaseClient();
    if (!client) return { hasPassword: true };
    try {
      const { data, error } = await client.auth.getUser();
      if (error || !data?.user) return { hasPassword: true };
      const user = data.user;
      if (user.user_metadata?.has_password === true) {
        return { hasPassword: true };
      }
      if (user.user_metadata?.has_password === false) {
        return { hasPassword: false };
      }
      const identities = Array.isArray(user.identities) ? user.identities : [];
      const hasEmailIdentity = identities.some((id) => id.provider === "email");
      if (identities.length > 0 && !hasEmailIdentity) {
        return { hasPassword: false };
      }
      return { hasPassword: true };
    } catch {
      return { hasPassword: true };
    }
  },

  async updateUserPassword(
    newPassword: string
  ): Promise<{ ok: boolean; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: true };
    try {
      const { error } = await client.auth.updateUser({
        password: newPassword,
        data: { has_password: true },
      });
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
    tempPassword: string = generateRandomTempPassword()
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
          new Date().getFullYear()
        );
        if (atomicId) {
          if (payload.role === "student") studentId = atomicId;
          if (payload.role === "teacher") teacherCode = atomicId;
        }
      }

      const ephemeralInsertRow = {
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

      const adminInsertRow = {
        ...ephemeralInsertRow,
        ...(payload.role === "teacher" &&
        typeof payload.base_salary === "number" &&
        Number.isFinite(payload.base_salary) &&
        payload.base_salary >= 0
          ? { base_salary: Math.round(payload.base_salary * 100) / 100 }
          : {}),
      };

      // Try writing via verified Admin session first; fall back to newly created user's session if present (without privileged base_salary)
      let { data: inserted, error: insertErr } = await adminClient
        .from("profiles")
        .upsert(adminInsertRow, { onConflict: "id" })
        .select("*, departments:department_id(name, code), semesters:semester_id(name)")
        .maybeSingle();

      if (insertErr && signUpData.session) {
        const fallbackUpsert = await ephemeralAuth
          .from("profiles")
          .upsert(ephemeralInsertRow, { onConflict: "id" })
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

  // NOTICES (public.notices)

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
      { ttlMs: 60_000, staleMs: 300_000 }
    );
  },

  async createNotice(notice: Notice): Promise<Notice | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          let resolvedAuthorId = isUuid(notice.author_id) ? notice.author_id : null;
          if (!resolvedAuthorId) {
            const { data: userData } = await client.auth.getUser();
            resolvedAuthorId = userData.user?.id ?? null;
          }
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
              ...(resolvedAuthorId ? { author_id: resolvedAuthorId } : {}),
              author_name: notice.author_name || "Institutional Administration",
              views: notice.views ?? 0,
            })
            .select("*")
            .single();
          if (error) throw error;
          invalidateQueryCache("notices:");
          const created = data as Notice;
          const cleanAuthor = (created.author_name || notice.author_name || "").trim();
          const roleScope =
            created.target_role === "student" ||
            created.target_role === "teacher" ||
            created.target_role === "admin"
              ? created.target_role
              : null;
          const hasDept = isUuid(created.department_id);
          void sendPushNotification({
            title: cleanAuthor ? `New Notice (${cleanAuthor})` : "New Campus Notice",
            body: created.title || notice.title,
            category: "notice",
            action_url: "/notices",
            target_type: hasDept ? "department" : roleScope ? "role" : "all",
            ...(roleScope ? { target_role: roleScope } : {}),
            ...(hasDept ? { target_department_id: created.department_id } : {}),
          }).catch(() => {});
          return created;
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

  // CLASS ROUTINES (public.class_routines)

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
      { ttlMs: 60_000, staleMs: 300_000 }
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
            meeting_url: row.meeting_url?.trim() || null,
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
            ...(updates.meeting_url !== undefined
              ? { meeting_url: updates.meeting_url?.trim() || null }
              : {}),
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
            meeting_url: row.meeting_url?.trim() || null,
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

  // PAYMENTS & TEACHER WAGES (public.payments, public.teacher_wages)

  async fetchFinanceTransactions<T = PaymentTransaction>(fallback: () => T[]): Promise<T[]> {
    const client = getSupabaseClient();
    if (!client) return fallback();

    return queryWithSwr(
      "finance:transactions",
      () =>
        supabaseCircuitBreaker.execute(
          async () =>
            withExponentialBackoff(async () => {
              const [paymentsRes, invoicesRes] = await Promise.all([
                client
                  .from("payments")
                  .select("*")
                  .order("created_at", { ascending: false })
                  .limit(200),
                client
                  .from("student_invoices")
                  .select("*")
                  .order("created_at", { ascending: false })
                  .limit(200),
              ]);
              if (paymentsRes.error) throw paymentsRes.error;

              const paymentRows = ((paymentsRes.data ?? []) as Record<string, unknown>[]).map(
                (row) => ({
                  ...row,
                  amount: Number(row.amount || 0),
                })
              );

              if (invoicesRes.error || !Array.isArray(invoicesRes.data)) {
                return paymentRows as T[];
              }

              const linkedInvoiceIds = new Set<string>();
              const linkedPaymentIds = new Set<string>();
              const linkedReceipts = new Set<string>();
              for (const p of paymentRows) {
                const rec = p as Record<string, unknown>;
                if (typeof rec.invoice_id === "string" && rec.invoice_id) {
                  linkedInvoiceIds.add(rec.invoice_id);
                }
                if (typeof rec.id === "string" && rec.id) {
                  linkedPaymentIds.add(rec.id);
                }
                if (typeof rec.receipt_number === "string" && rec.receipt_number) {
                  linkedReceipts.add(rec.receipt_number);
                }
                if (typeof rec.transaction_id === "string" && rec.transaction_id) {
                  linkedReceipts.add(rec.transaction_id);
                }
              }

              const reconciledInvoices: Record<string, unknown>[] = [];
              for (const inv of invoicesRes.data as Record<string, unknown>[]) {
                const invId = String(inv.id || "");
                const invNo = String(inv.invoice_no || "");
                const invReceipt = inv.receipt_number ? String(inv.receipt_number) : "";
                const invPaymentId = inv.payment_id ? String(inv.payment_id) : "";
                const dueAmount = Number(inv.due_amount ?? 0);
                const status = String(inv.status || "Pending");
                const isUnpaid =
                  dueAmount > 0 && (status === "Pending" || status === "Overdue");

                if (!isUnpaid) continue;

                const alreadyRepresented =
                  (invId && linkedInvoiceIds.has(invId)) ||
                  (invPaymentId && linkedPaymentIds.has(invPaymentId)) ||
                  (invNo && linkedReceipts.has(invNo)) ||
                  (invReceipt && linkedReceipts.has(invReceipt));

                if (alreadyRepresented) continue;

                reconciledInvoices.push({
                  id: invId,
                  transaction_id: String(inv.transaction_id || invNo),
                  user_name: String(inv.student_name || "Student"),
                  student_id: inv.student_id ? String(inv.student_id) : null,
                  user_id: inv.student_profile_id ? String(inv.student_profile_id) : undefined,
                  department_name: String(inv.department_name || "Academic Department"),
                  semester_name: String(inv.semester_name || "1st Semester"),
                  type: inv.invoice_type === "late_fine" ? "late_fine" : "student_fee",
                  amount: dueAmount,
                  payment_method: "Bank Transfer",
                  status: status === "Overdue" ? "Overdue" : "Pending",
                  receipt_number: invReceipt || invNo,
                  created_at: String(inv.created_at || new Date().toISOString()),
                  invoice_id: invId,
                  billing_period: inv.billing_period ? String(inv.billing_period) : null,
                  enrolled_credits:
                    inv.enrolled_credits != null ? Number(inv.enrolled_credits) : null,
                  per_credit_rate:
                    inv.per_credit_rate != null ? Number(inv.per_credit_rate) : null,
                });
              }

              const merged = [...paymentRows, ...reconciledInvoices].sort((a, b) => {
                const ta = new Date(String((a as Record<string, unknown>).created_at || 0)).getTime();
                const tb = new Date(String((b as Record<string, unknown>).created_at || 0)).getTime();
                return tb - ta;
              });

              return merged as T[];
            }),
          fallback
        ),
      { ttlMs: 30_000, staleMs: 180_000 }
    );
  },

  async createPayment(
    txn: Omit<PaymentTransaction, "semester_name"> & {
      semester_name?: PaymentTransaction["semester_name"] | string | null;
      invoice_id?: string | null;
    }
  ): Promise<PaymentTransaction | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () =>
        withExponentialBackoff(async () => {
          const initialSemesterName = txn.semester_name ?? null;
          const buildRow = (
            method: PaymentMethod,
            semesterName: string | null = initialSemesterName
          ) => ({
            ...(isUuid(txn.id) ? { id: txn.id } : {}),
            transaction_id: txn.transaction_id,
            user_name: txn.user_name,
            student_id: txn.student_id || null,
            user_id: isUuid(txn.user_id) ? txn.user_id : null,
            department_name: txn.department_name,
            semester_name: semesterName,
            ...(txn.invoice_id !== undefined
              ? { invoice_id: isUuid(txn.invoice_id) ? txn.invoice_id : null }
              : {}),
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

          let activeSemesterName: string | null = initialSemesterName;
          let { data, error } = await client
            .from("payments")
            .insert(buildRow(txn.payment_method, activeSemesterName))
            .select("*")
            .single();

          // Fallback if pending_drop_migration.sql has not yet dropped NOT NULL on payments.semester_name
          if (
            error &&
            error.code === "23502" &&
            (activeSemesterName === null || activeSemesterName === undefined)
          ) {
            activeSemesterName = txn.billing_period || "Faculty Payroll";
            const retryNull = await client
              .from("payments")
              .insert(buildRow(txn.payment_method, activeSemesterName))
              .select("*")
              .single();
            data = retryNull.data;
            error = retryNull.error;
          }

          // Fallback to 'Card' if DB constraint predates adding 'SSLCommerz'
          if (error && txn.payment_method === "SSLCommerz") {
            const retry = await client
              .from("payments")
              .insert(buildRow("Card", activeSemesterName))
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

  // COURSE ADVISING SUBMISSIONS (public.advising_submissions)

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
                studentProfileId: row.student_profile_id
                  ? String(row.student_profile_id)
                  : null,
                studentId: String(row.student_id || ""),
                studentName: String(row.student_name || ""),
                departmentId: row.department_id ? String(row.department_id) : null,
                departmentCode: String(row.department_code || "CSE"),
                semesterName: String(row.semester_name || "1st Semester"),
                cgpa: Number(row.cgpa ?? 0),
                maxCredits: Number(row.max_credits ?? 21),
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

  // ASSIGNMENTS & SUBMISSIONS (public.assignments, public.assignment_submissions)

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
                departmentId: row.department_id ? String(row.department_id) : null,
                instructorId: row.instructor_id ? String(row.instructor_id) : null,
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

  // GRADEBOOK POLICIES & AUDIT LOGS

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
      { ttlMs: 120_000, staleMs: 600_000 }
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

  // GLOBAL INSTITUTIONAL SETTINGS (public.system_settings)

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
              classSlotDurationMinutes:
                row.class_slot_duration_minutes !== undefined &&
                row.class_slot_duration_minutes !== null
                  ? Number(row.class_slot_duration_minutes)
                  : undefined,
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
              activeAcademicYear:
                typeof row.active_academic_year === "string"
                  ? row.active_academic_year
                  : undefined,
            };
          },
          fallback
        ),
      { ttlMs: 120_000, staleMs: 600_000 }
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
          ...(settings.activeAcademicYear !== undefined
            ? { active_academic_year: settings.activeAcademicYear }
            : {}),
          ...(settings.classSlotDurationMinutes !== undefined
            ? { class_slot_duration_minutes: settings.classSlotDurationMinutes }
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

  // WAVE B: COURSE MATERIALS, LIVE ATTENDANCE SESSIONS & STUDENT GRADES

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
              courseCode: String(row.course_code || ""),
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

    const ext = (file.name.split(".").pop() || "pdf").toLowerCase();
    const safeName = file.name
      .replace(/\.[^/.]+$/, "")
      .replace(/[^a-zA-Z0-9_-]/g, "_")
      .slice(0, 45);
    const path = `${courseCode.toLowerCase()}/${Date.now()}-${safeName}.${ext}`;
    const contentType =
      file.type || (ext === "sql" ? "application/sql" : undefined);

    const primary = await client.storage
      .from("course-materials")
      .upload(path, file, {
        upsert: true,
        cacheControl: "3600",
        ...(contentType ? { contentType } : {}),
      });

    if (primary.error || !primary.data) {
      throw new Error(
        primary.error?.message || "Failed to upload course material file."
      );
    }

    const { data: pub } = client.storage
      .from("course-materials")
      .getPublicUrl(primary.data.path);
    return pub.publicUrl;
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

  async fetchCourseLessons(params?: {
    departmentId?: string | null;
    courseCode?: string | null;
    section?: string | null;
    teacherId?: string | null;
  }): Promise<{ rows: SyncCourseLesson[]; tableMissing?: boolean }> {
    const client = getSupabaseClient();
    if (!client) return { rows: [] };

    return supabaseCircuitBreaker.execute(
      async () => {
        let query = client
          .from("course_lessons")
          .select("*")
          .order("lesson_number", { ascending: true })
          .order("scheduled_date", { ascending: true, nullsFirst: false });

        if (params?.departmentId && isUuid(params.departmentId)) {
          query = query.eq("department_id", params.departmentId);
        }
        if (params?.courseCode && params.courseCode.trim()) {
          query = query.eq("course_code", params.courseCode.trim());
        }
        if (params?.section && params.section.trim()) {
          query = query.eq("section", params.section.trim());
        }
        if (params?.teacherId && isUuid(params.teacherId)) {
          query = query.eq("teacher_id", params.teacherId);
        }

        const { data, error } = await query;
        if (error) {
          const msg = (error.message || "").toLowerCase();
          const code = (error.code || "").toUpperCase();
          if (
            code === "42P01" ||
            code === "PGRST205" ||
            msg.includes("does not exist") ||
            msg.includes("schema cache")
          ) {
            return { rows: [], tableMissing: true };
          }
          console.warn("[syncBridge.fetchCourseLessons]", error.message);
          return { rows: [] };
        }

        const mapped: SyncCourseLesson[] = (data || []).map(
          (row: Record<string, unknown>) => ({
            id: String(row.id || ""),
            departmentId: row.department_id ? String(row.department_id) : null,
            semesterName: row.semester_name ? String(row.semester_name) : null,
            courseCode: String(row.course_code || ""),
            courseTitle: String(row.course_title || row.course_code || ""),
            section: String(row.section || "Section A"),
            teacherId: row.teacher_id ? String(row.teacher_id) : null,
            teacherName: String(row.teacher_name || "Department Faculty"),
            routineId: row.routine_id ? String(row.routine_id) : null,
            lessonNumber:
              typeof row.lesson_number === "number" && Number.isFinite(row.lesson_number)
                ? row.lesson_number
                : 1,
            dayOfWeek:
              typeof row.day_of_week === "number" && Number.isFinite(row.day_of_week)
                ? row.day_of_week
                : null,
            scheduledDate: row.scheduled_date ? String(row.scheduled_date) : null,
            moduleTitle: String(row.module_title || ""),
            topics: String(row.topics || ""),
            homeworkOrNotes: row.homework_or_notes
              ? String(row.homework_or_notes)
              : null,
            status:
              row.status === "completed" || row.status === "in_progress"
                ? row.status
                : "planned",
            createdAt: String(row.created_at || new Date().toISOString()),
            updatedAt: String(row.updated_at || new Date().toISOString()),
          })
        );
        return { rows: mapped };
      },
      () => ({ rows: [] })
    );
  },

  async upsertCourseLesson(
    lesson: SyncCourseLesson
  ): Promise<{ ok: boolean; lesson?: SyncCourseLesson; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: false, error: "Supabase not configured." };

    return supabaseCircuitBreaker.execute(
      async () => {
        const now = new Date().toISOString();
        const payload: Record<string, unknown> = {
          ...(isUuid(lesson.id) ? { id: lesson.id } : {}),
          department_id: isUuid(lesson.departmentId) ? lesson.departmentId : null,
          semester_name: lesson.semesterName?.trim() || null,
          course_code: lesson.courseCode.trim().toUpperCase(),
          course_title: lesson.courseTitle.trim() || lesson.courseCode.trim().toUpperCase(),
          section: lesson.section.trim() || "Section A",
          teacher_id: isUuid(lesson.teacherId) ? lesson.teacherId : null,
          teacher_name: lesson.teacherName.trim() || "Department Faculty",
          routine_id: isUuid(lesson.routineId) ? lesson.routineId : null,
          lesson_number: Math.max(1, Math.round(lesson.lessonNumber || 1)),
          day_of_week:
            typeof lesson.dayOfWeek === "number" &&
            lesson.dayOfWeek >= 0 &&
            lesson.dayOfWeek <= 6
              ? lesson.dayOfWeek
              : null,
          scheduled_date: lesson.scheduledDate?.trim() || null,
          module_title: lesson.moduleTitle.trim(),
          topics: lesson.topics.trim(),
          homework_or_notes: lesson.homeworkOrNotes?.trim() || null,
          status:
            lesson.status === "completed" || lesson.status === "in_progress"
              ? lesson.status
              : "planned",
          updated_at: now,
        };

        const { data, error } = await client
          .from("course_lessons")
          .upsert(payload)
          .select("*")
          .single();

        if (error) {
          console.error("[syncBridge.upsertCourseLesson]", error.message);
          return { ok: false, error: error.message };
        }
        invalidateQueryCache("lessons:");
        const row = data as Record<string, unknown>;
        return {
          ok: true,
          lesson: {
            ...lesson,
            id: String(row.id || lesson.id),
            updatedAt: String(row.updated_at || now),
          },
        };
      },
      () => ({ ok: false, error: "Network circuit open." })
    );
  },

  async deleteCourseLesson(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("course_lessons").delete().eq("id", id);
        if (error) {
          console.error("[syncBridge.deleteCourseLesson]", error.message);
          return false;
        }
        invalidateQueryCache("lessons:");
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

  async fetchActiveAttendanceSession(sessionKey?: string): Promise<{
    dbSessionId: string;
    session: SyncAttendanceSessionPayload;
    roster: unknown[];
  } | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const cleanKey = sessionKey?.trim();
        const query = cleanKey
          ? client.from("attendance_sessions").select("*").eq("id", cleanKey).maybeSingle()
          : client
              .from("attendance_sessions")
              .select("*")
              .eq("is_live", true)
              .order("updated_at", { ascending: false })
              .limit(1)
              .maybeSingle();

        const { data, error } = await query;
        if (error || !data) return null;
        return mapAttendanceSessionRow(data as Record<string, unknown>);
      },
      () => null
    );
  },

  async fetchLiveAttendanceSessions(): Promise<
    Array<{
      dbSessionId: string;
      session: SyncAttendanceSessionPayload;
      roster: unknown[];
    }>
  > {
    const client = getSupabaseClient();
    if (!client) return [];

    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client
          .from("attendance_sessions")
          .select("*")
          .eq("is_live", true)
          .order("updated_at", { ascending: false });
        if (error || !data) return [];
        return (data as Record<string, unknown>[]).map(mapAttendanceSessionRow);
      },
      () => []
    );
  },

  async updateAttendanceSessionToken(params: {
    sessionKey: string;
    currentToken: string;
    validTokens: string[];
    rotationCount: number;
    expiresAt: number;
    isRotating?: boolean;
    isLive?: boolean;
  }): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !params.sessionKey.trim()) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const patch: Record<string, unknown> = {
          current_token: params.currentToken,
          valid_tokens: params.validTokens,
          rotation_count: params.rotationCount,
          expires_at: params.expiresAt,
          updated_at: new Date().toISOString(),
        };
        if (typeof params.isRotating === "boolean") {
          patch.is_rotating = params.isRotating;
        }
        if (typeof params.isLive === "boolean") {
          patch.is_live = params.isLive;
        }
        const { error } = await client
          .from("attendance_sessions")
          .update(patch)
          .eq("id", params.sessionKey);
        return !error;
      },
      () => false
    );
  },

  async upsertActiveAttendanceSession(
    session: SyncAttendanceSessionPayload,
    roster: unknown[]
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client) return false;

    const sessionKey =
      session.dbSessionId?.trim() ||
      buildAttendanceSessionKey(session.courseCode, session.section);

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client.from("attendance_sessions").upsert(
          {
            id: sessionKey,
            session_id: session.sessionId,
            department_id: isUuid(session.departmentId) ? session.departmentId : null,
            instructor_id: isUuid(session.instructorId) ? session.instructorId : null,
            course_code: session.courseCode,
            course_title: session.courseName,
            section: normalizeAttendanceSection(session.section),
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

  async submitAttendanceCheckIn(params: {
    sessionKey: string;
    token?: string | null;
    pin?: string | null;
  }): Promise<SyncAttendanceCheckInResult> {
    const client = getSupabaseClient();
    if (!client) {
      return { success: false, error: "Supabase client is not configured." };
    }

    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client.rpc("submit_attendance_checkin", {
          p_session_id: params.sessionKey,
          p_token: params.token ?? null,
          p_pin: params.pin ?? null,
        });

        if (error) {
          return {
            success: false,
            error: error.message || "Attendance check-in RPC failed.",
          };
        }

        const payload = (data && typeof data === "object" ? data : {}) as Record<
          string,
          unknown
        >;
        if (payload.success !== true) {
          return {
            success: false,
            error:
              typeof payload.error === "string"
                ? payload.error
                : "Attendance verification failed.",
          };
        }

        return {
          success: true,
          method: payload.method === "PIN" ? "PIN" : "QR",
          checkInTime:
            typeof payload.check_in_time === "string"
              ? payload.check_in_time
              : undefined,
          sessionId:
            typeof payload.session_id === "string" ? payload.session_id : params.sessionKey,
          courseCode:
            typeof payload.course_code === "string" ? payload.course_code : undefined,
          studentId:
            typeof payload.student_id === "string" ? payload.student_id : undefined,
          studentName:
            typeof payload.student_name === "string" ? payload.student_name : undefined,
        };
      },
      () => ({
        success: false,
        error: "Unable to reach attendance verification service.",
      })
    );
  },

  async fetchAttendanceRecords(options?: {
    studentProfileId?: string;
    studentId?: string;
    courseCode?: string;
    departmentId?: string;
    sessionId?: string;
    limit?: number;
  }): Promise<SyncAttendanceRecordRow[]> {
    const client = getSupabaseClient();
    if (!client) return [];

    return supabaseCircuitBreaker.execute(
      async () => {
        let query = client
          .from("attendance_records")
          .select("*")
          .order("attendance_date", { ascending: false })
          .order("checked_in_at", { ascending: false });

        if (options?.studentProfileId && isUuid(options.studentProfileId)) {
          if (options?.studentId && /^[A-Za-z0-9_-]+$/.test(options.studentId)) {
            query = query.or(
              `student_profile_id.eq.${options.studentProfileId},student_id.eq.${options.studentId}`
            );
          } else {
            query = query.eq("student_profile_id", options.studentProfileId);
          }
        } else if (options?.studentId) {
          query = query.eq("student_id", options.studentId);
        }

        if (options?.courseCode) {
          query = query.eq("course_code", options.courseCode);
        }
        if (options?.departmentId && isUuid(options.departmentId)) {
          query = query.eq("department_id", options.departmentId);
        }
        if (options?.sessionId) {
          query = query.eq("session_id", options.sessionId);
        }

        const { data, error } = await query.limit(options?.limit ?? 1000);
        if (error || !data) return [];

        return (data as Record<string, unknown>[]).map((row) => ({
          id: String(row.id),
          sessionId: String(row.session_id || ""),
          sessionRunId: row.session_run_id ? String(row.session_run_id) : null,
          departmentId: row.department_id ? String(row.department_id) : null,
          courseCode: String(row.course_code || ""),
          courseTitle: row.course_title ? String(row.course_title) : null,
          section: String(row.section || "Section A"),
          dateStr: String(row.date_str || ""),
          attendanceDate: String(row.attendance_date || ""),
          studentProfileId: String(row.student_profile_id || ""),
          studentId: row.student_id ? String(row.student_id) : null,
          studentName: row.student_name ? String(row.student_name) : null,
          status: (row.status as SyncAttendanceStatus) || "present",
          checkInMethod: (row.check_in_method as SyncCheckInMethod) || "--",
          checkInTime: String(row.check_in_time || "--:--:--"),
          recordedBy: row.recorded_by ? String(row.recorded_by) : null,
          checkedInAt: String(row.checked_in_at || ""),
        }));
      },
      () => []
    );
  },

  async upsertAttendanceRecords(rows: SyncAttendanceRecordUpsert[]): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || rows.length === 0) return false;

    const validRows = rows.filter(
      (r) => Boolean(r.sessionId?.trim()) && isUuid(r.studentProfileId)
    );
    if (validRows.length === 0) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const nowIso = new Date().toISOString();
        const todayDate = getTodayAttendanceDateKey();
        const payload = validRows.map((r) => ({
          session_id: r.sessionId,
          session_run_id: r.sessionRunId ?? null,
          department_id: isUuid(r.departmentId) ? r.departmentId : null,
          course_code: r.courseCode,
          course_title: r.courseTitle ?? null,
          section: normalizeAttendanceSection(r.section),
          date_str: r.dateStr,
          attendance_date: r.attendanceDate || todayDate,
          student_profile_id: r.studentProfileId,
          student_id: r.studentId ?? null,
          student_name: r.studentName ?? null,
          status: r.status,
          check_in_method: r.checkInMethod,
          check_in_time: r.checkInTime || "--:--:--",
          recorded_by: isUuid(r.recordedBy) ? r.recordedBy : null,
          updated_at: nowIso,
        }));

        const { error } = await client
          .from("attendance_records")
          .upsert(payload, { onConflict: "session_id,student_profile_id" });
        return !error;
      },
      () => false
    );
  },

  async fetchStudentGrades(options?: {
    courseCode?: string;
    studentId?: string;
    studentProfileId?: string;
    examTermId?: string | null;
  }): Promise<SyncStudentGradeRow[]> {
    const client = getSupabaseClient();
    if (!client) return [];

    const termKey =
      options?.examTermId === null ? "none" : options?.examTermId || "all";
    const cacheKey = `grades:${options?.courseCode || "all"}:${options?.studentId || "all"}:${options?.studentProfileId || "all"}:${termKey}`;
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
            const hasValidProfileUuid =
              Boolean(options?.studentProfileId) && isUuid(options?.studentProfileId);
            if (hasValidProfileUuid && options?.studentId) {
              const safeSid = options.studentId.replace(/"/g, '\\"');
              query = query.or(
                `student_profile_id.eq.${options.studentProfileId},student_id.eq."${safeSid}"`
              );
            } else if (hasValidProfileUuid && options?.studentProfileId) {
              query = query.eq("student_profile_id", options.studentProfileId);
            } else if (options?.studentId) {
              query = query.eq("student_id", options.studentId);
            }
            if (options?.examTermId === null) {
              query = query.is("exam_term_id", null);
            } else if (options?.examTermId && isUuid(options.examTermId)) {
              query = query.eq("exam_term_id", options.examTermId);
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
              examTermId: row.exam_term_id ? String(row.exam_term_id) : null,
              examTermName: row.exam_term_name ? String(row.exam_term_name) : null,
              isOptionalSubject: Boolean(row.is_optional_subject ?? false),
              cqPassed: row.cq_passed != null ? Boolean(row.cq_passed) : true,
              mcqPassed: row.mcq_passed != null ? Boolean(row.mcq_passed) : true,
              practicalPassed:
                row.practical_passed != null ? Boolean(row.practical_passed) : true,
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
        const now = new Date().toISOString();
        const deduped = new Map<string, SyncStudentGradeRow>();
        for (const r of rows) {
          const termId = isUuid(r.examTermId) ? r.examTermId! : null;
          deduped.set(`${r.courseCode}::${r.studentId}::${termId ?? "NULL"}`, {
            ...r,
            examTermId: termId,
          });
        }

        const groups = new Map<
          string,
          { courseCode: string; examTermId: string | null; rows: SyncStudentGradeRow[] }
        >();
        for (const r of deduped.values()) {
          const termId = r.examTermId ?? null;
          const groupKey = `${r.courseCode}::${termId ?? "NULL"}`;
          const grp = groups.get(groupKey);
          if (grp) {
            grp.rows.push(r);
          } else {
            groups.set(groupKey, {
              courseCode: r.courseCode,
              examTermId: termId,
              rows: [r],
            });
          }
        }

        const existingIdByProfileMap = new Map<string, string>();
        const existingIdMap = new Map<string, string>();
        for (const grp of groups.values()) {
          let sel = client
            .from("student_grades")
            .select("id, course_code, student_id, student_profile_id, exam_term_id")
            .eq("course_code", grp.courseCode);
          sel = grp.examTermId
            ? sel.eq("exam_term_id", grp.examTermId)
            : sel.is("exam_term_id", null);
          const { data: existingRows, error: selErr } = await sel;
          if (selErr) {
            console.error(
              "[syncBridge.upsertStudentGradesBatch] select existing failed:",
              selErr.message,
              selErr
            );
            return false;
          }
          for (const existing of (existingRows || []) as Record<string, unknown>[]) {
            const termKey = existing.exam_term_id ? String(existing.exam_term_id) : "NULL";
            const pid = existing.student_profile_id
              ? String(existing.student_profile_id).trim()
              : "";
            if (pid) {
              existingIdByProfileMap.set(
                `${String(existing.course_code)}::${pid}::${termKey}`,
                String(existing.id)
              );
            }
            const key = `${String(existing.course_code)}::${String(existing.student_id)}::${termKey}`;
            existingIdMap.set(key, String(existing.id));
          }
        }

        const toInsert: Record<string, unknown>[] = [];
        const toUpdate: Array<{ id: string; payload: Record<string, unknown> }> = [];

        for (const r of deduped.values()) {
          const normalizedExamTermId = isUuid(r.examTermId) ? r.examTermId! : null;
          const payload: Record<string, unknown> = {
            student_id: r.studentId,
            student_profile_id: isUuid(r.studentProfileId) ? r.studentProfileId : null,
            student_name: r.studentName,
            department_id: isUuid(r.departmentId) ? r.departmentId : null,
            semester_name: r.semesterName || "1st Semester",
            course_code: r.courseCode,
            course_title: r.courseTitle,
            credits:
              typeof r.credits === "number" && Number.isFinite(r.credits) && r.credits >= 0
                ? r.credits
                : 3.0,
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
            exam_term_id: normalizedExamTermId,
            exam_term_name: r.examTermName || `Annual Exam ${new Date().getFullYear()}`,
            is_optional_subject: Boolean(r.isOptionalSubject ?? false),
            cq_passed: r.cqPassed ?? true,
            mcq_passed: r.mcqPassed ?? true,
            practical_passed: r.practicalPassed ?? true,
            updated_at: now,
          };

          const termKey = normalizedExamTermId ?? "NULL";
          const pidKey = isUuid(r.studentProfileId)
            ? `${r.courseCode}::${r.studentProfileId!.trim()}::${termKey}`
            : "";
          const existingId =
            (pidKey ? existingIdByProfileMap.get(pidKey) : undefined) ||
            existingIdMap.get(`${r.courseCode}::${r.studentId}::${termKey}`);
          if (existingId) {
            toUpdate.push({ id: existingId, payload });
          } else {
            toInsert.push(payload);
          }
        }

        if (toInsert.length > 0) {
          const { error: insErr } = await client
            .from("student_grades")
            .insert(toInsert);
          if (insErr) {
            console.error(
              "[syncBridge.upsertStudentGradesBatch] insert failed:",
              insErr.message,
              insErr
            );
            return false;
          }
        }

        if (toUpdate.length > 0) {
          const updateResults = await Promise.all(
            toUpdate.map((u) =>
              client.from("student_grades").update(u.payload).eq("id", u.id)
            )
          );
          const failedUpdate = updateResults.find((res) => Boolean(res.error));
          if (failedUpdate?.error) {
            console.error(
              "[syncBridge.upsertStudentGradesBatch] update failed:",
              failedUpdate.error.message,
              failedUpdate.error
            );
            return false;
          }
        }

        invalidateQueryCache("grades:");
        return true;
      },
      () => false
    );
  },

  // WAVE C: AVATARS, ASSIGNMENT SUBMISSIONS, EXTENDED PROFILE & DIRECT MESSAGES

  async uploadAvatarFile(file: File, userId: string): Promise<string | null> {
    const client = getSupabaseClient();
    if (!client) return null;

    const { data: sessionData } = await client.auth.getSession();
    const authUserId = sessionData.session?.user?.id || userId;
    if (!authUserId) {
      throw new Error("Authentication required to upload avatar.");
    }

    const ext = (file.name.split(".").pop() || "png").toLowerCase();
    const safeId = authUserId.replace(/[^a-zA-Z0-9_-]/g, "_");
    const path = `${safeId}/avatar-${Date.now()}.${ext}`;

    const primary = await client.storage
      .from("avatars")
      .upload(path, file, { upsert: true, cacheControl: "3600" });

    if (primary.error || !primary.data) {
      throw new Error(primary.error?.message || "Failed to upload avatar.");
    }

    const { data: pub } = client.storage.from("avatars").getPublicUrl(primary.data.path);
    return pub.publicUrl;
  },

  async uploadAcademicDocumentFile(
    file: File,
    authUserId: string,
    category: string = "documents"
  ): Promise<{ signedUrl: string; storagePath: string }> {
    const client = getSupabaseClient();
    if (!client) {
      throw new Error("Supabase is not configured.");
    }
    if (!authUserId) {
      throw new Error("Authenticated user ID is required for academic document upload.");
    }

    const ext = (file.name.split(".").pop() || "pdf").toLowerCase();
    const safeName = file.name
      .replace(/\.[^/.]+$/, "")
      .replace(/[^a-zA-Z0-9_-]/g, "_")
      .slice(0, 40);
    const safeCat = category.replace(/[^a-zA-Z0-9_-]/g, "_") || "documents";
    const path = `${authUserId}/${safeCat}/${Date.now()}-${safeName}.${ext}`;

    const primary = await client.storage
      .from("academic-documents")
      .upload(path, file, { upsert: true, cacheControl: "3600" });

    if (primary.error || !primary.data) {
      throw new Error(
        primary.error?.message || "Failed to upload academic document."
      );
    }

    const { data: signedData, error: signedErr } = await client.storage
      .from("academic-documents")
      .createSignedUrl(primary.data.path, 60 * 60 * 24 * 365);

    if (signedErr || !signedData?.signedUrl) {
      throw new Error(
        signedErr?.message || "Failed to generate signed URL for academic document."
      );
    }

    return { signedUrl: signedData.signedUrl, storagePath: primary.data.path };
  },

  async uploadAssignmentSubmissionFile(
    file: File,
    assignmentId: string,
    studentId: string
  ): Promise<string | null> {
    void studentId;
    const client = getSupabaseClient();
    if (!client) return null;

    const { data: sessionData } = await client.auth.getSession();
    const authUserId = sessionData.session?.user?.id;
    if (!authUserId) {
      throw new Error("You must be signed in to upload an assignment submission.");
    }

    const ext = (file.name.split(".").pop() || "pdf").toLowerCase();
    const safeName = file.name
      .replace(/\.[^/.]+$/, "")
      .replace(/[^a-zA-Z0-9_-]/g, "_")
      .slice(0, 40);
    const safeAsg = assignmentId.replace(/[^a-zA-Z0-9_-]/g, "_");
    const path = `${authUserId}/${safeAsg}/${Date.now()}-${safeName}.${ext}`;

    const primary = await client.storage
      .from("assignment-submissions")
      .upload(path, file, { upsert: true, cacheControl: "3600" });

    if (primary.error || !primary.data) {
      throw new Error(
        primary.error?.message || "Failed to upload assignment submission."
      );
    }

    const { data: signedData, error: signedErr } = await client.storage
      .from("assignment-submissions")
      .createSignedUrl(primary.data.path, 60 * 60 * 24 * 7);

    if (signedErr || !signedData?.signedUrl) {
      throw new Error(
        signedErr?.message || "Failed to create signed URL for assignment submission."
      );
    }

    return signedData.signedUrl;
  },

  resolveStorageAccessUrl(
    urlOrPath: string | null | undefined,
    expiresInSeconds: number = 3600
  ): Promise<string | null> {
    return resolveStorageAccessUrl(urlOrPath, expiresInSeconds);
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

  async fetchDirectMessages(userId: string): Promise<SyncDirectMessage[]> {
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
          reactions: normalizeReactionsMap(row.reactions),
          isPinned: Boolean(row.is_pinned ?? false),
          createdAt: String(row.created_at || new Date().toISOString()),
          editedAt: row.edited_at ? String(row.edited_at) : null,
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
        const isCallLog = payload.body.trim().startsWith("[UC_CALL_LOG]:");
        if (!error && !isCallLog && payload.senderId !== payload.recipientId) {
          const trimmed = payload.body.trim();
          const preview =
            trimmed.length > 140 ? `${trimmed.slice(0, 137)}...` : trimmed;
          const cleanSender = payload.senderName.trim();
          void sendPushNotification({
            title: cleanSender
              ? `New message from ${cleanSender}`
              : "New Direct Message",
            body:
              preview ||
              (payload.attachmentUrl ? "Sent an attachment" : "Sent a message"),
            category: "message",
            action_url: `/messages?peer=${encodeURIComponent(payload.senderId)}&thread=${encodeURIComponent(payload.threadId)}`,
            target_type: "user",
            target_user_id: payload.recipientId,
          }).catch(() => {});
        }
        return !error;
      },
      () => false
    );
  },

  async markDirectMessagesRead(threadId: string, recipientId: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !threadId || !isUuid(recipientId)) return false;
    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("direct_messages")
          .update({ is_read: true })
          .eq("thread_id", threadId)
          .eq("recipient_id", recipientId)
          .eq("is_read", false);
        return !error;
      },
      () => false
    );
  },

  async updateDirectMessageReactions(
    messageId: string,
    reactions: Record<string, string[]>
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(messageId)) return false;
    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("direct_messages")
          .update({ reactions: normalizeReactionsMap(reactions) })
          .eq("id", messageId);
        return !error;
      },
      () => false
    );
  },

  async toggleDirectMessagePin(
    threadId: string,
    messageId: string,
    nextPinned: boolean
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !threadId || !isUuid(messageId)) return false;
    return supabaseCircuitBreaker.execute(
      async () => {
        if (nextPinned) {
          const { error: clearErr } = await client
            .from("direct_messages")
            .update({ is_pinned: false })
            .eq("thread_id", threadId)
            .eq("is_pinned", true)
            .neq("id", messageId);
          if (clearErr) return false;
        }
        const { error } = await client
          .from("direct_messages")
          .update({ is_pinned: nextPinned })
          .eq("id", messageId);
        return !error;
      },
      () => false
    );
  },

  async editDirectMessage(
    messageId: string,
    newBody: string,
    senderId: string
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(messageId) || !isUuid(senderId)) return false;
    const cleanBody = newBody.trim();
    if (!cleanBody) return false;
    return supabaseCircuitBreaker.execute(
      async () => {
        const nowIso = new Date().toISOString();
        const { data, error } = await client
          .from("direct_messages")
          .update({ body: cleanBody, edited_at: nowIso })
          .eq("id", messageId)
          .eq("sender_id", senderId)
          .select("id");
        if (!error) return Array.isArray(data) && data.length > 0;
        if ((error.message || "").toLowerCase().includes("edited_at")) {
          const retry = await client
            .from("direct_messages")
            .update({ body: cleanBody })
            .eq("id", messageId)
            .eq("sender_id", senderId)
            .select("id");
          return !retry.error && Array.isArray(retry.data) && retry.data.length > 0;
        }
        return false;
      },
      () => false
    );
  },

  async deleteDirectMessage(
    messageId: string,
    fallbackAttachmentUrl?: string | null
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(messageId)) return false;
    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client
          .from("direct_messages")
          .delete()
          .eq("id", messageId)
          .select("id, attachment_url")
          .maybeSingle();
        if (error) return false;

        const row = data as { id?: string; attachment_url?: string | null } | null;
        if (!row?.id) return false;

        const attachmentUrl = row.attachment_url || fallbackAttachmentUrl || null;
        const objectPath = extractStorageObjectPath(
          attachmentUrl,
          "chat-attachments"
        );
        if (objectPath) {
          try {
            await client.storage.from("chat-attachments").remove([objectPath]);
          } catch {
            // DB row is already deleted; ignore transient storage cleanup errors.
          }
        }
        return true;
      },
      () => false
    );
  },

  // ============================================================================
  // TOTP MFA (supabase.auth.mfa)
  // ============================================================================

  async getMfaStatus(): Promise<SyncMfaStatus> {
    const client = getSupabaseClient();
    if (!client) {
      return {
        enabled: false,
        verifiedFactorId: null,
        friendlyName: null,
        aal: null,
        nextAal: null,
      };
    }
    try {
      const [factorsRes, aalRes] = await Promise.all([
        client.auth.mfa.listFactors(),
        client.auth.mfa.getAuthenticatorAssuranceLevel(),
      ]);
      const verifiedTotp =
        factorsRes.data?.totp?.find((f) => f.status === "verified") ?? null;
      return {
        enabled: Boolean(verifiedTotp),
        verifiedFactorId: verifiedTotp?.id ?? null,
        friendlyName: verifiedTotp?.friendly_name ?? null,
        aal: (aalRes.data?.currentLevel as "aal1" | "aal2" | null) ?? null,
        nextAal: (aalRes.data?.nextLevel as "aal1" | "aal2" | null) ?? null,
      };
    } catch {
      return {
        enabled: false,
        verifiedFactorId: null,
        friendlyName: null,
        aal: null,
        nextAal: null,
      };
    }
  },

  async enrollTotpFactor(
    friendlyName: string = "UniCampus Authenticator"
  ): Promise<{ ok: boolean; enrollment?: SyncMfaEnrollment; error?: string }> {
    const client = getSupabaseClient();
    if (!client) {
      return { ok: false, error: "Supabase is not configured." };
    }
    try {
      const { data: existingFactors } = await client.auth.mfa.listFactors();
      const unverified = (existingFactors?.all ?? []).filter(
        (f) => f.factor_type === "totp" && f.status !== "verified"
      );
      for (const stale of unverified) {
        await client.auth.mfa.unenroll({ factorId: stale.id });
      }

      const { data, error } = await client.auth.mfa.enroll({
        factorType: "totp",
        friendlyName,
      });
      if (error || !data) {
        return {
          ok: false,
          error: error?.message || "Could not initialize TOTP authenticator enrollment.",
        };
      }

      const uri = data.totp.uri;
      const qrCodeDataUrl = await QRCode.toDataURL(uri, {
        width: 220,
        margin: 1,
        color: { dark: "#111118", light: "#FFFFFF" },
      });

      return {
        ok: true,
        enrollment: {
          factorId: data.id,
          qrCodeDataUrl,
          secret: data.totp.secret,
          uri,
        },
      };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : "Failed to enroll TOTP factor.",
      };
    }
  },

  async verifyTotpFactor(
    factorId: string,
    code: string
  ): Promise<{ ok: boolean; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: false, error: "Supabase is not configured." };
    const cleanCode = code.replace(/\s+/g, "").trim();
    if (!/^\d{6}$/.test(cleanCode)) {
      return { ok: false, error: "Please enter a valid 6-digit authenticator code." };
    }
    try {
      const { error } = await client.auth.mfa.challengeAndVerify({
        factorId,
        code: cleanCode,
      });
      if (error) {
        return { ok: false, error: error.message || "Invalid verification code." };
      }
      return { ok: true };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : "Verification failed.",
      };
    }
  },

  async unenrollTotpFactor(
    factorId: string,
    verificationCode?: string
  ): Promise<{ ok: boolean; requiresCode?: boolean; error?: string }> {
    const client = getSupabaseClient();
    if (!client) return { ok: false, error: "Supabase is not configured." };
    try {
      const { data: aalData } = await client.auth.mfa.getAuthenticatorAssuranceLevel();
      if (aalData?.currentLevel !== "aal2") {
        const cleanCode = (verificationCode || "").replace(/\s+/g, "").trim();
        if (!/^\d{6}$/.test(cleanCode)) {
          return {
            ok: false,
            requiresCode: true,
            error: "Enter a 6-digit authenticator code to verify before disabling 2FA.",
          };
        }
        const { error: verifyErr } = await client.auth.mfa.challengeAndVerify({
          factorId,
          code: cleanCode,
        });
        if (verifyErr) {
          return {
            ok: false,
            requiresCode: true,
            error: verifyErr.message || "Invalid verification code.",
          };
        }
      }

      const { error } = await client.auth.mfa.unenroll({ factorId });
      if (error) {
        return { ok: false, error: error.message || "Could not disable 2FA." };
      }
      return { ok: true };
    } catch (err) {
      return {
        ok: false,
        error: err instanceof Error ? err.message : "Could not disable 2FA.",
      };
    }
  },

  // ============================================================================
  // SECTION SWAP REQUESTS (public.section_swap_requests)
  // ============================================================================

  async fetchSectionSwapRequests(filters?: {
    studentProfileId?: string;
    departmentId?: string;
  }): Promise<SectionSwapRequest[]> {
    const client = getSupabaseClient();
    if (!client) return [];

    return supabaseCircuitBreaker.execute(
      async () => {
        let query = client
          .from("section_swap_requests")
          .select("*")
          .order("created_at", { ascending: false })
          .limit(150);
        if (filters?.studentProfileId && isUuid(filters.studentProfileId)) {
          query = query.eq("student_profile_id", filters.studentProfileId);
        }
        if (filters?.departmentId && isUuid(filters.departmentId)) {
          query = query.eq("department_id", filters.departmentId);
        }
        const { data, error } = await query;
        if (error || !data) return [];
        return (data as Record<string, unknown>[]).map((row) => ({
          id: String(row.id),
          student_profile_id: String(row.student_profile_id),
          student_id: row.student_id ? String(row.student_id) : null,
          student_name: String(row.student_name || "Student"),
          department_id: row.department_id ? String(row.department_id) : null,
          course_code: String(row.course_code || ""),
          current_section: String(row.current_section || "Section A"),
          requested_slot: String(row.requested_slot || ""),
          reason: String(row.reason || ""),
          status: (row.status as SectionSwapRequest["status"]) || "pending",
          reviewed_by: row.reviewed_by ? String(row.reviewed_by) : null,
          reviewer_note: row.reviewer_note ? String(row.reviewer_note) : null,
          reviewed_at: row.reviewed_at ? String(row.reviewed_at) : null,
          created_at: String(row.created_at || new Date().toISOString()),
          updated_at: String(row.updated_at || row.created_at || new Date().toISOString()),
        }));
      },
      () => []
    );
  },

  async createSectionSwapRequest(payload: {
    studentProfileId: string;
    studentId?: string | null;
    studentName: string;
    departmentId?: string | null;
    courseCode: string;
    currentSection: string;
    requestedSlot: string;
    reason: string;
  }): Promise<SectionSwapRequest | null> {
    const client = getSupabaseClient();
    if (!client || !isUuid(payload.studentProfileId)) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client
          .from("section_swap_requests")
          .insert({
            student_profile_id: payload.studentProfileId,
            student_id: payload.studentId || null,
            student_name: payload.studentName,
            department_id: isUuid(payload.departmentId) ? payload.departmentId : null,
            course_code: payload.courseCode.trim().toUpperCase(),
            current_section: payload.currentSection.trim() || "Section A",
            requested_slot: payload.requestedSlot.trim(),
            reason: payload.reason.trim(),
            status: "pending",
            reviewed_by: null,
            reviewer_note: null,
            reviewed_at: null,
          })
          .select("*")
          .single();
        if (error || !data) return null;
        const row = data as Record<string, unknown>;
        return {
          id: String(row.id),
          student_profile_id: String(row.student_profile_id),
          student_id: row.student_id ? String(row.student_id) : null,
          student_name: String(row.student_name || payload.studentName),
          department_id: row.department_id ? String(row.department_id) : null,
          course_code: String(row.course_code || payload.courseCode),
          current_section: String(row.current_section || payload.currentSection),
          requested_slot: String(row.requested_slot || payload.requestedSlot),
          reason: String(row.reason || payload.reason),
          status: (row.status as SectionSwapRequest["status"]) || "pending",
          reviewed_by: row.reviewed_by ? String(row.reviewed_by) : null,
          reviewer_note: row.reviewer_note ? String(row.reviewer_note) : null,
          reviewed_at: row.reviewed_at ? String(row.reviewed_at) : null,
          created_at: String(row.created_at || new Date().toISOString()),
          updated_at: String(row.updated_at || new Date().toISOString()),
        };
      },
      () => null
    );
  },

  async updateSectionSwapRequestStatus(
    id: string,
    payload: {
      status: "approved" | "rejected";
      reviewedBy: string;
      reviewerNote?: string | null;
    }
  ): Promise<SectionSwapRequest | null> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client
          .from("section_swap_requests")
          .update({
            status: payload.status,
            reviewed_by: isUuid(payload.reviewedBy) ? payload.reviewedBy : null,
            reviewer_note: payload.reviewerNote?.trim() || null,
            reviewed_at: new Date().toISOString(),
            updated_at: new Date().toISOString(),
          })
          .eq("id", id)
          .select("*")
          .single();
        if (error || !data) return null;
        const row = data as Record<string, unknown>;
        return {
          id: String(row.id),
          student_profile_id: String(row.student_profile_id),
          student_id: row.student_id ? String(row.student_id) : null,
          student_name: String(row.student_name || "Student"),
          department_id: row.department_id ? String(row.department_id) : null,
          course_code: String(row.course_code || ""),
          current_section: String(row.current_section || "Section A"),
          requested_slot: String(row.requested_slot || ""),
          reason: String(row.reason || ""),
          status: (row.status as SectionSwapRequest["status"]) || payload.status,
          reviewed_by: row.reviewed_by ? String(row.reviewed_by) : null,
          reviewer_note: row.reviewer_note ? String(row.reviewer_note) : null,
          reviewed_at: row.reviewed_at ? String(row.reviewed_at) : null,
          created_at: String(row.created_at || new Date().toISOString()),
          updated_at: String(row.updated_at || new Date().toISOString()),
        };
      },
      () => null
    );
  },

  async deleteSectionSwapRequest(id: string): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { error } = await client
          .from("section_swap_requests")
          .delete()
          .eq("id", id);
        return !error;
      },
      () => false
    );
  },

  // ============================================================================
  // STUDENT INQUIRIES (public.student_inquiries)
  // ============================================================================

  async fetchStudentInquiries(filters?: {
    studentProfileId?: string;
    teacherProfileId?: string;
  }): Promise<SyncStudentInquiry[]> {
    const client = getSupabaseClient();
    if (!client) return [];

    return supabaseCircuitBreaker.execute(
      async () => {
        let query = client
          .from("student_inquiries")
          .select("*")
          .order("created_at", { ascending: false })
          .limit(150);
        if (filters?.studentProfileId && isUuid(filters.studentProfileId)) {
          query = query.eq("student_profile_id", filters.studentProfileId);
        }
        if (filters?.teacherProfileId && isUuid(filters.teacherProfileId)) {
          query = query.eq("teacher_profile_id", filters.teacherProfileId);
        }
        const { data, error } = await query;
        if (error || !data) return [];
        return (data as Record<string, unknown>[]).map((row) => ({
          id: String(row.id),
          studentProfileId: String(row.student_profile_id),
          studentId: row.student_id ? String(row.student_id) : null,
          studentName: String(row.student_name || "Student"),
          teacherProfileId: row.teacher_profile_id ? String(row.teacher_profile_id) : null,
          teacherName: row.teacher_name ? String(row.teacher_name) : null,
          courseCode: String(row.course_code || ""),
          subject: String(row.subject || "Course Inquiry"),
          message: String(row.message || ""),
          attachmentName: row.attachment_name ? String(row.attachment_name) : null,
          attachmentUrl: row.attachment_url ? String(row.attachment_url) : null,
          inquiryType: (row.inquiry_type as SyncStudentInquiry["inquiryType"]) || "general",
          status: (row.status as SyncStudentInquiry["status"]) || "open",
          replyText: row.reply_text ? String(row.reply_text) : null,
          repliedAt: row.replied_at ? String(row.replied_at) : null,
          createdAt: String(row.created_at || new Date().toISOString()),
          updatedAt: String(row.updated_at || row.created_at || new Date().toISOString()),
        }));
      },
      () => []
    );
  },

  async createStudentInquiry(payload: {
    studentProfileId: string;
    studentId?: string | null;
    studentName: string;
    teacherProfileId?: string | null;
    teacherName?: string | null;
    courseCode: string;
    subject?: string;
    message: string;
    attachmentName?: string | null;
    attachmentUrl?: string | null;
    inquiryType?: "general" | "medical" | "advising";
  }): Promise<SyncStudentInquiry | null> {
    const client = getSupabaseClient();
    if (!client || !isUuid(payload.studentProfileId)) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client
          .from("student_inquiries")
          .insert({
            student_profile_id: payload.studentProfileId,
            student_id: payload.studentId || null,
            student_name: payload.studentName,
            teacher_profile_id: isUuid(payload.teacherProfileId)
              ? payload.teacherProfileId
              : null,
            teacher_name: payload.teacherName || null,
            course_code: payload.courseCode.trim().toUpperCase(),
            subject: payload.subject?.trim() || "Course Inquiry",
            message: payload.message.trim(),
            attachment_name: payload.attachmentName?.trim() || null,
            attachment_url: payload.attachmentUrl?.trim() || null,
            inquiry_type: payload.inquiryType || "general",
            status: "open",
            reply_text: null,
            replied_at: null,
          })
          .select("*")
          .single();
        if (error || !data) return null;
        const row = data as Record<string, unknown>;
        return {
          id: String(row.id),
          studentProfileId: String(row.student_profile_id),
          studentId: row.student_id ? String(row.student_id) : null,
          studentName: String(row.student_name || payload.studentName),
          teacherProfileId: row.teacher_profile_id ? String(row.teacher_profile_id) : null,
          teacherName: row.teacher_name ? String(row.teacher_name) : null,
          courseCode: String(row.course_code || payload.courseCode),
          subject: String(row.subject || "Course Inquiry"),
          message: String(row.message || payload.message),
          attachmentName: row.attachment_name ? String(row.attachment_name) : null,
          attachmentUrl: row.attachment_url ? String(row.attachment_url) : null,
          inquiryType: (row.inquiry_type as SyncStudentInquiry["inquiryType"]) || "general",
          status: (row.status as SyncStudentInquiry["status"]) || "open",
          replyText: row.reply_text ? String(row.reply_text) : null,
          repliedAt: row.replied_at ? String(row.replied_at) : null,
          createdAt: String(row.created_at || new Date().toISOString()),
          updatedAt: String(row.updated_at || new Date().toISOString()),
        };
      },
      () => null
    );
  },

  async replyToStudentInquiry(
    inquiryId: string,
    replyText: string
  ): Promise<SyncStudentInquiry | null> {
    const client = getSupabaseClient();
    if (!client || !isUuid(inquiryId) || !replyText.trim()) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const now = new Date().toISOString();
        const { data, error } = await client
          .from("student_inquiries")
          .update({
            reply_text: replyText.trim(),
            replied_at: now,
            status: "replied",
            updated_at: now,
          })
          .eq("id", inquiryId)
          .select("*")
          .single();
        if (error || !data) return null;
        const row = data as Record<string, unknown>;
        return {
          id: String(row.id),
          studentProfileId: String(row.student_profile_id),
          studentId: row.student_id ? String(row.student_id) : null,
          studentName: String(row.student_name || "Student"),
          teacherProfileId: row.teacher_profile_id ? String(row.teacher_profile_id) : null,
          teacherName: row.teacher_name ? String(row.teacher_name) : null,
          courseCode: String(row.course_code || ""),
          subject: String(row.subject || "Course Inquiry"),
          message: String(row.message || ""),
          attachmentName: row.attachment_name ? String(row.attachment_name) : null,
          attachmentUrl: row.attachment_url ? String(row.attachment_url) : null,
          inquiryType: (row.inquiry_type as SyncStudentInquiry["inquiryType"]) || "general",
          status: (row.status as SyncStudentInquiry["status"]) || "replied",
          replyText: row.reply_text ? String(row.reply_text) : null,
          repliedAt: row.replied_at ? String(row.replied_at) : null,
          createdAt: String(row.created_at || now),
          updatedAt: String(row.updated_at || now),
        };
      },
      () => null
    );
  },

  async approveMedicalInquiry(inquiryId: string): Promise<SyncStudentInquiry | null> {
    const client = getSupabaseClient();
    if (!client || !isUuid(inquiryId)) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const now = new Date().toISOString();
        const { data, error } = await client
          .from("student_inquiries")
          .update({
            status: "approved",
            updated_at: now,
          })
          .eq("id", inquiryId)
          .select("*")
          .single();
        if (error || !data) return null;
        const row = data as Record<string, unknown>;
        return {
          id: String(row.id),
          studentProfileId: String(row.student_profile_id),
          studentId: row.student_id ? String(row.student_id) : null,
          studentName: String(row.student_name || "Student"),
          teacherProfileId: row.teacher_profile_id ? String(row.teacher_profile_id) : null,
          teacherName: row.teacher_name ? String(row.teacher_name) : null,
          courseCode: String(row.course_code || ""),
          subject: String(row.subject || "Course Inquiry"),
          message: String(row.message || ""),
          attachmentName: row.attachment_name ? String(row.attachment_name) : null,
          attachmentUrl: row.attachment_url ? String(row.attachment_url) : null,
          inquiryType: (row.inquiry_type as SyncStudentInquiry["inquiryType"]) || "medical",
          status: (row.status as SyncStudentInquiry["status"]) || "approved",
          replyText: row.reply_text ? String(row.reply_text) : null,
          repliedAt: row.replied_at ? String(row.replied_at) : null,
          createdAt: String(row.created_at || now),
          updatedAt: String(row.updated_at || now),
        };
      },
      () => null
    );
  },

  async closeStudentInquiry(inquiryId: string): Promise<SyncStudentInquiry | null> {
    const client = getSupabaseClient();
    if (!client || !isUuid(inquiryId)) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const now = new Date().toISOString();
        const { data, error } = await client
          .from("student_inquiries")
          .update({
            status: "closed",
            updated_at: now,
          })
          .eq("id", inquiryId)
          .select("*")
          .single();
        if (error || !data) return null;
        const row = data as Record<string, unknown>;
        return {
          id: String(row.id),
          studentProfileId: String(row.student_profile_id),
          studentId: row.student_id ? String(row.student_id) : null,
          studentName: String(row.student_name || "Student"),
          teacherProfileId: row.teacher_profile_id ? String(row.teacher_profile_id) : null,
          teacherName: row.teacher_name ? String(row.teacher_name) : null,
          courseCode: String(row.course_code || ""),
          subject: String(row.subject || "Course Inquiry"),
          message: String(row.message || ""),
          attachmentName: row.attachment_name ? String(row.attachment_name) : null,
          attachmentUrl: row.attachment_url ? String(row.attachment_url) : null,
          inquiryType: (row.inquiry_type as SyncStudentInquiry["inquiryType"]) || "general",
          status: (row.status as SyncStudentInquiry["status"]) || "closed",
          replyText: row.reply_text ? String(row.reply_text) : null,
          repliedAt: row.replied_at ? String(row.replied_at) : null,
          createdAt: String(row.created_at || now),
          updatedAt: String(row.updated_at || now),
        };
      },
      () => null
    );
  },

  // ============================================================================
  // STUDENT AFFILIATIONS (public.student_affiliations)
  // ============================================================================

  async fetchStudentAffiliations(
    studentProfileId: string
  ): Promise<SyncStudentAffiliation[]> {
    const client = getSupabaseClient();
    if (!client || !isUuid(studentProfileId)) return [];

    return supabaseCircuitBreaker.execute(
      async () => {
        const { data, error } = await client
          .from("student_affiliations")
          .select("*")
          .eq("student_profile_id", studentProfileId)
          .order("created_at", { ascending: false });
        if (error || !data) return [];
        return (data as Record<string, unknown>[]).map((row) => ({
          id: String(row.id),
          studentProfileId: String(row.student_profile_id),
          organizationName: String(row.organization_name || ""),
          roleTitle: String(row.role_title || ""),
          category: (row.category as SyncStudentAffiliation["category"]) || "club",
          startDate: row.start_date ? String(row.start_date) : null,
          status: (row.status as SyncStudentAffiliation["status"]) || "active",
          createdAt: String(row.created_at || new Date().toISOString()),
          updatedAt: String(row.updated_at || row.created_at || new Date().toISOString()),
        }));
      },
      () => []
    );
  },

  async upsertStudentAffiliation(payload: {
    id?: string;
    studentProfileId: string;
    organizationName: string;
    roleTitle: string;
    category: "club" | "society" | "lab" | "sports" | "volunteer";
    startDate?: string | null;
    status?: "active" | "alumni";
  }): Promise<SyncStudentAffiliation | null> {
    const client = getSupabaseClient();
    if (!client || !isUuid(payload.studentProfileId)) return null;

    return supabaseCircuitBreaker.execute(
      async () => {
        const now = new Date().toISOString();
        const rowPayload = {
          ...(isUuid(payload.id) ? { id: payload.id } : {}),
          student_profile_id: payload.studentProfileId,
          organization_name: payload.organizationName.trim(),
          role_title: payload.roleTitle.trim(),
          category: payload.category,
          start_date: payload.startDate?.trim() || null,
          status: payload.status || "active",
          updated_at: now,
        };
        const { data, error } = await client
          .from("student_affiliations")
          .upsert(rowPayload, { onConflict: "id" })
          .select("*")
          .single();
        if (error || !data) return null;
        const row = data as Record<string, unknown>;
        return {
          id: String(row.id),
          studentProfileId: String(row.student_profile_id),
          organizationName: String(row.organization_name || payload.organizationName),
          roleTitle: String(row.role_title || payload.roleTitle),
          category: (row.category as SyncStudentAffiliation["category"]) || payload.category,
          startDate: row.start_date ? String(row.start_date) : null,
          status: (row.status as SyncStudentAffiliation["status"]) || "active",
          createdAt: String(row.created_at || now),
          updatedAt: String(row.updated_at || now),
        };
      },
      () => null
    );
  },

  async deleteStudentAffiliation(
    id: string,
    studentProfileId?: string
  ): Promise<boolean> {
    const client = getSupabaseClient();
    if (!client || !isUuid(id)) return false;

    return supabaseCircuitBreaker.execute(
      async () => {
        let query = client.from("student_affiliations").delete().eq("id", id);
        if (studentProfileId && isUuid(studentProfileId)) {
          query = query.eq("student_profile_id", studentProfileId);
        }
        const { error } = await query;
        return !error;
      },
      () => false
    );
  },
};
