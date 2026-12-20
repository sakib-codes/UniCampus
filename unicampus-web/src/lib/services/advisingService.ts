import {
  ADVISING_OFFERINGS,
  type AdvisingCourse,
  type SelectedRegistrationItem,
} from "@/components/advising/advisingData";
import { CANONICAL_FACULTY, CANONICAL_STUDENT } from "@/lib/canonicalCampus";
import {
  BUILT_IN_ACADEMIC_PROGRAMS,
  resolveEffectiveAdvisingState,
} from "@/lib/academicPrograms";
import { adminService } from "@/lib/services/adminService";
import { generateClientUuid, supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { GradingScale, Subject } from "@/types/admin";

export type AdvisingStatus = "draft" | "submitted" | "approved" | "revision_requested";

export interface AdvisingSubmissionRecord {
  id: string;
  studentProfileId?: string | null;
  studentId: string;
  studentName: string;
  departmentId?: string | null;
  departmentCode: string;
  semesterName: string;
  cgpa: number;
  maxCredits: number;
  items: SelectedRegistrationItem[];
  status: AdvisingStatus;
  submittedAt: string;
  reviewedAt?: string | null;
  reviewedBy?: string | null;
  advisorNote?: string | null;
}

const STORAGE_KEY = "unicampus:advising-submissions-v1";
const LEGACY_STUDENT_KEY = "unicampus:course-advising";

const INITIAL_SUBMISSIONS: AdvisingSubmissionRecord[] = [];

function getDefaultSubmissions(): AdvisingSubmissionRecord[] {
  return supabaseSyncBridge.isLive() ? [] : INITIAL_SUBMISSIONS;
}

function readSubmissions(): AdvisingSubmissionRecord[] {
  const fallback = getDefaultSubmissions();
  if (typeof window === "undefined") return fallback;
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return fallback;
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : fallback;
  } catch {
    return fallback;
  }
}

function writeSubmissions(records: AdvisingSubmissionRecord[]): void {
  if (typeof window === "undefined") return;
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(records));
    window.dispatchEvent(new Event("unicampus:advising-updated"));
  } catch {
    // ignore storage quota errors
  }
}

export function calculateSubmissionCredits(
  items: SelectedRegistrationItem[],
  offerings: AdvisingCourse[] = ADVISING_OFFERINGS,
  subjectsOverride?: Subject[]
): number {
  const subjects = subjectsOverride ?? adminService.getSubjects();
  return items.reduce((sum, item) => {
    const course =
      offerings.find((c) => c.code === item.courseCode) ||
      ADVISING_OFFERINGS.find((c) => c.code === item.courseCode);
    if (course) return sum + course.credits;
    const liveSub = subjects.find(
      (s) => s.code.toUpperCase() === item.courseCode.toUpperCase()
    );
    const credit =
      typeof liveSub?.credit === "number" &&
      Number.isFinite(liveSub.credit) &&
      liveSub.credit >= 0
        ? liveSub.credit
        : 3;
    return sum + credit;
  }, 0);
}

class AdvisingService {
  private hydratePromise: Promise<AdvisingSubmissionRecord[]> | null = null;
  private lastHydratedAt = 0;
  private readonly hydrateCooldownMs = 45_000;

  async hydrateFromSupabase(force: boolean = false): Promise<AdvisingSubmissionRecord[]> {
    if (typeof window === "undefined" || !supabaseSyncBridge.isLive()) {
      return readSubmissions();
    }
    if (force) {
      this.lastHydratedAt = 0;
    } else if (
      this.lastHydratedAt > 0 &&
      Date.now() - this.lastHydratedAt < this.hydrateCooldownMs
    ) {
      return readSubmissions();
    }
    if (this.hydratePromise && !force) return this.hydratePromise;

    this.hydratePromise = (async () => {
      try {
        if (force) supabaseSyncBridge.invalidate("advising:");
        const live = await supabaseSyncBridge.fetchAdvisingSubmissions(() => []);
        writeSubmissions(live);
        this.lastHydratedAt = Date.now();
        return live;
      } catch {
        return readSubmissions();
      } finally {
        this.hydratePromise = null;
      }
    })();

    return this.hydratePromise;
  }

  getSubmissions(): AdvisingSubmissionRecord[] {
    return readSubmissions();
  }

  getStudentSubmission(
    studentId: string = supabaseSyncBridge.isLive() ? "" : CANONICAL_STUDENT.studentId,
    studentProfileId?: string | null
  ): AdvisingSubmissionRecord | null {
    const cleanPid = (studentProfileId || "").trim();
    const cleanSid = (studentId || "").trim().toLowerCase();
    if (!cleanPid && !cleanSid) return null;
    const all = readSubmissions();
    if (cleanPid) {
      const byPid = all.find(
        (s) => s.studentProfileId && s.studentProfileId.trim() === cleanPid
      );
      if (byPid) return byPid;
    }
    if (!cleanSid) return null;
    return all.find((s) => (s.studentId || "").trim().toLowerCase() === cleanSid) ?? null;
  }

  upsertStudentPlan(
    items: SelectedRegistrationItem[],
    status: AdvisingStatus,
    studentMeta?: {
      studentProfileId?: string;
      studentId?: string;
      studentName?: string;
      departmentId?: string;
      departmentCode?: string;
      semesterName?: string;
      cgpa?: number;
      programId?: string | null;
      gradingScale?: GradingScale;
      maxCredits?: number;
      honorMaxCredits?: number;
    }
  ): AdvisingSubmissionRecord {
    const isLive = supabaseSyncBridge.isLive();
    const studentId =
      studentMeta?.studentId || (isLive ? "Student" : CANONICAL_STUDENT.studentId);
    const studentName =
      studentMeta?.studentName || (isLive ? "Student" : CANONICAL_STUDENT.name);
    const departmentCode =
      studentMeta?.departmentCode || (isLive ? "GEN" : CANONICAL_STUDENT.departmentCode);
    const semesterName = studentMeta?.semesterName || "1st Semester";
    const cgpa =
      typeof studentMeta?.cgpa === "number" && Number.isFinite(studentMeta.cgpa)
        ? studentMeta.cgpa
        : 0;
    const all = readSubmissions();
    const existing = all.find((r) => r.studentId === studentId);

    const departments = adminService.getDepartments();
    const programs = adminService.getPrograms();
    const subjects = adminService.getSubjects();
    const programPool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;
    const dept =
      departments.find(
        (d) =>
          (studentMeta?.departmentId && d.id === studentMeta.departmentId) ||
          d.code.toLowerCase() === departmentCode.toLowerCase()
      ) ?? null;
    const program =
      programPool.find(
        (p) =>
          (studentMeta?.programId && p.id === studentMeta.programId) ||
          (dept?.program_id && p.id === dept.program_id)
      ) ??
      programPool.find((p) => p.slug === "undergraduate") ??
      programPool[0] ??
      null;
    const deptSubjects = dept
      ? subjects.filter((s) => s.department_id === dept.id)
      : [];
    const effectiveState = resolveEffectiveAdvisingState(program, dept, deptSubjects);
    const resolvedScale: GradingScale =
      studentMeta?.gradingScale ?? program?.grading_scale ?? "cgpa_4";
    const honorThreshold = resolvedScale === "gpa_5" ? 4.5 : 3.75;
    const baseMaxCredits =
      typeof studentMeta?.maxCredits === "number" &&
      Number.isFinite(studentMeta.maxCredits) &&
      studentMeta.maxCredits >= 0
        ? studentMeta.maxCredits
        : effectiveState.maxCredits;
    const honorMaxCredits =
      typeof studentMeta?.honorMaxCredits === "number" &&
      Number.isFinite(studentMeta.honorMaxCredits) &&
      studentMeta.honorMaxCredits >= 0
        ? studentMeta.honorMaxCredits
        : effectiveState.honorMaxCredits;
    const hasHonorExemption =
      cgpa >= honorThreshold && honorMaxCredits > baseMaxCredits;
    const resolvedMaxCredits = hasHonorExemption
      ? honorMaxCredits
      : baseMaxCredits;

    const record: AdvisingSubmissionRecord = {
      id: existing?.id || (isLive ? generateClientUuid() : `adv-${studentId}`),
      studentId,
      studentName,
      departmentCode,
      semesterName,
      cgpa,
      maxCredits: resolvedMaxCredits,
      items,
      status,
      submittedAt:
        status === "submitted"
          ? new Date().toISOString()
          : existing?.submittedAt || new Date().toISOString(),
      reviewedAt: status === "submitted" || status === "draft" ? null : existing?.reviewedAt,
      reviewedBy: status === "submitted" || status === "draft" ? null : existing?.reviewedBy,
      advisorNote: status === "submitted" ? null : existing?.advisorNote,
    };

    const next = existing
      ? all.map((r) => (r.studentId === studentId ? record : r))
      : [record, ...all];
    writeSubmissions(next);

    if (typeof window !== "undefined") {
      try {
        localStorage.setItem(LEGACY_STUDENT_KEY, JSON.stringify({ items, status }));
      } catch {
        // ignore
      }
    }

    void supabaseSyncBridge.upsertAdvisingSubmission(
      record,
      studentMeta?.studentProfileId,
      studentMeta?.departmentId
    );
    return record;
  }

  approveSubmission(
    submissionId: string,
    advisorName: string = CANONICAL_FACULTY.name,
    note?: string,
    advisorId?: string | null
  ): AdvisingSubmissionRecord[] {
    const all = readSubmissions();
    const finalNote = note?.trim() || "Approved by Faculty Advisor. Courses enrolled.";
    const updated = all.map((r) =>
      r.id === submissionId
        ? {
            ...r,
            status: "approved" as const,
            reviewedAt: new Date().toISOString(),
            reviewedBy: advisorName,
            advisorNote: finalNote,
          }
        : r
    );
    writeSubmissions(updated);
    void supabaseSyncBridge.updateAdvisingDecision(
      submissionId,
      "approved",
      advisorName,
      finalNote,
      advisorId
    );
    return updated;
  }

  requestRevision(
    submissionId: string,
    note: string,
    advisorName: string = CANONICAL_FACULTY.name,
    advisorId?: string | null
  ): AdvisingSubmissionRecord[] {
    const all = readSubmissions();
    const finalNote = note.trim() || "Please adjust your course selection and resubmit.";
    const updated = all.map((r) =>
      r.id === submissionId
        ? {
            ...r,
            status: "revision_requested" as const,
            reviewedAt: new Date().toISOString(),
            reviewedBy: advisorName,
            advisorNote: finalNote,
          }
        : r
    );
    writeSubmissions(updated);
    void supabaseSyncBridge.updateAdvisingDecision(
      submissionId,
      "revision_requested",
      advisorName,
      finalNote,
      advisorId
    );
    return updated;
  }
}

export const advisingService = new AdvisingService();
