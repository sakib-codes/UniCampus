import { generateClientUuid, supabaseSyncBridge } from "@/lib/supabase/syncBridge";

export interface CourseAssignment {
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

export interface AssignmentSubmission {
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

const ASSIGNMENTS_KEY = "unicampus:assignments-v1";
const SUBMISSIONS_KEY = "unicampus:assignment-submissions-v1";

const INITIAL_ASSIGNMENTS: CourseAssignment[] = [];

const INITIAL_SUBMISSIONS: AssignmentSubmission[] = [];

function readStore<T>(key: string, fallback: T): T {
  const effectiveFallback = supabaseSyncBridge.isLive()
    ? ((Array.isArray(fallback) ? [] : {}) as T)
    : fallback;
  if (typeof window === "undefined") return effectiveFallback;
  try {
    const raw = localStorage.getItem(key);
    if (!raw) return effectiveFallback;
    return JSON.parse(raw);
  } catch {
    return effectiveFallback;
  }
}

function writeStore<T>(key: string, value: T, notify: boolean = true): void {
  if (typeof window === "undefined") return;
  try {
    localStorage.setItem(key, JSON.stringify(value));
    if (notify) {
      window.dispatchEvent(new Event("unicampus:assignments-updated"));
    }
  } catch {
    // ignore storage errors
  }
}

class AssignmentService {
  private hydratePromise: Promise<void> | null = null;

  async hydrateFromSupabase(force: boolean = false): Promise<void> {
    if (typeof window === "undefined" || !supabaseSyncBridge.isLive()) return;
    if (this.hydratePromise && !force) return this.hydratePromise;

    this.hydratePromise = (async () => {
      try {
        if (force) supabaseSyncBridge.invalidate("assignments:");
        const [liveAssignments, liveSubmissions] = await Promise.all([
          supabaseSyncBridge.fetchAssignments(() => []),
          supabaseSyncBridge.fetchAssignmentSubmissions(() => []),
        ]);
        writeStore(ASSIGNMENTS_KEY, liveAssignments, false);
        writeStore(SUBMISSIONS_KEY, liveSubmissions, true);
      } catch {
        // fallback to cached
      } finally {
        this.hydratePromise = null;
      }
    })();

    return this.hydratePromise;
  }

  getAssignments(): CourseAssignment[] {
    return readStore<CourseAssignment[]>(ASSIGNMENTS_KEY, INITIAL_ASSIGNMENTS);
  }

  createAssignment(
    data: Omit<CourseAssignment, "id" | "createdAt">,
    meta?: { instructorId?: string | null; departmentId?: string | null }
  ): CourseAssignment {
    const list = this.getAssignments();
    const isLive = supabaseSyncBridge.isLive();
    const created: CourseAssignment = {
      ...data,
      departmentId: meta?.departmentId ?? data.departmentId ?? null,
      instructorId: meta?.instructorId ?? data.instructorId ?? null,
      id: isLive ? generateClientUuid() : `asg-${Date.now()}`,
      createdAt: new Date().toISOString(),
    };
    writeStore(ASSIGNMENTS_KEY, [created, ...list]);
    void supabaseSyncBridge.createAssignment(
      created,
      meta?.instructorId,
      meta?.departmentId
    );
    return created;
  }

  deleteAssignment(id: string): CourseAssignment[] {
    const updated = this.getAssignments().filter((a) => a.id !== id);
    writeStore(ASSIGNMENTS_KEY, updated);
    void supabaseSyncBridge.deleteAssignment(id);
    return updated;
  }

  getSubmissions(assignmentId?: string): AssignmentSubmission[] {
    const all = readStore<AssignmentSubmission[]>(SUBMISSIONS_KEY, INITIAL_SUBMISSIONS);
    if (!assignmentId) return all;
    return all.filter((s) => s.assignmentId === assignmentId);
  }

  submitWork(data: {
    assignmentId: string;
    studentProfileId?: string;
    studentId: string;
    studentName: string;
    fileName: string;
    submissionLink?: string;
    notes?: string;
  }): AssignmentSubmission {
    const all = this.getSubmissions();
    const isLive = supabaseSyncBridge.isLive();
    const existing = all.find(
      (s) => s.assignmentId === data.assignmentId && s.studentId === data.studentId
    );
    if (existing?.status === "Graded") {
      return existing;
    }
    const record: AssignmentSubmission = {
      id: existing?.id || (isLive ? generateClientUuid() : `sub-${Date.now()}`),
      assignmentId: data.assignmentId,
      studentId: data.studentId,
      studentName: data.studentName,
      fileName: data.fileName,
      submissionLink: data.submissionLink,
      notes: data.notes,
      submittedAt: new Date().toISOString(),
      status: "Submitted",
      marks: existing?.marks ?? null,
      feedback: existing?.feedback ?? null,
    };
    const next = existing
      ? all.map((s) => (s.id === existing.id ? record : s))
      : [record, ...all];
    writeStore(SUBMISSIONS_KEY, next);
    void supabaseSyncBridge.upsertAssignmentSubmission(record, data.studentProfileId);
    return record;
  }

  gradeSubmission(
    submissionId: string,
    marks: number,
    feedback: string
  ): AssignmentSubmission[] {
    const all = this.getSubmissions();
    const finalFeedback = feedback.trim() || "Evaluated.";
    const updated = all.map((s) =>
      s.id === submissionId
        ? {
            ...s,
            status: "Graded" as const,
            marks,
            feedback: finalFeedback,
            gradedAt: new Date().toISOString(),
          }
        : s
    );
    writeStore(SUBMISSIONS_KEY, updated);
    void supabaseSyncBridge.gradeAssignmentSubmission(submissionId, marks, finalFeedback);
    return updated;
  }
}

export const assignmentService = new AssignmentService();
