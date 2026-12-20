import { normalizeCourseCode } from "@/components/advising/advisingData";
import { getSupabaseClient } from "@/lib/supabase/client";
import {
  generateClientUuid,
  supabaseSyncBridge,
  type CourseLessonStatus,
  type SyncCourseLesson,
} from "@/lib/supabase/syncBridge";

const STORAGE_KEY = "unicampus:course-lessons-v1";
export const COURSE_LESSONS_UPDATED_EVENT = "unicampus:course-lessons-updated";

function normalizeSectionToken(raw?: string | null): string {
  const s = (raw || "").trim().toLowerCase();
  if (!s) return "";
  return s
    .replace(/^section\s+/i, "")
    .replace(/^sec\.?\s*/i, "")
    .trim();
}

function readStoredLessons(): SyncCourseLesson[] {
  if (typeof window === "undefined") return [];
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? (parsed as SyncCourseLesson[]) : [];
  } catch {
    return [];
  }
}

function writeStoredLessons(items: SyncCourseLesson[]): void {
  if (typeof window === "undefined") return;
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(items));
    window.dispatchEvent(new Event(COURSE_LESSONS_UPDATED_EVENT));
  } catch {
    // ignore storage quota errors
  }
}

export function sortCourseLessons(lessons: SyncCourseLesson[]): SyncCourseLesson[] {
  return [...lessons].sort((a, b) => {
    if (a.lessonNumber !== b.lessonNumber) {
      return a.lessonNumber - b.lessonNumber;
    }
    const da = a.scheduledDate || "";
    const db = b.scheduledDate || "";
    if (da && db && da !== db) return da.localeCompare(db);
    if (da && !db) return -1;
    if (!da && db) return 1;
    return a.createdAt.localeCompare(b.createdAt);
  });
}

export function filterLessonsForStudent(
  lessons: readonly SyncCourseLesson[],
  options: {
    courseCode?: string | null;
    section?: string | null;
    departmentId?: string | null;
  }
): SyncCourseLesson[] {
  const targetCourse = options.courseCode
    ? normalizeCourseCode(options.courseCode) || options.courseCode.trim().toUpperCase()
    : "";
  const targetSec = normalizeSectionToken(options.section);
  const targetDept = (options.departmentId || "").trim();

  const filtered = lessons.filter((lesson) => {
    if (targetDept && lesson.departmentId && lesson.departmentId !== targetDept) {
      return false;
    }
    if (targetCourse) {
      const lessonCourse =
        normalizeCourseCode(lesson.courseCode) ||
        lesson.courseCode.trim().toUpperCase();
      if (lessonCourse !== targetCourse) return false;
    }
    if (targetSec) {
      const lessonSec = normalizeSectionToken(lesson.section);
      if (
        lessonSec &&
        lessonSec !== "all" &&
        lessonSec !== "general" &&
        lessonSec !== targetSec
      ) {
        return false;
      }
    }
    return true;
  });

  return sortCourseLessons(filtered);
}

export function getNextDateForWeekday(dayOfWeek: number, from: Date = new Date()): string {
  const base = new Date(from.getFullYear(), from.getMonth(), from.getDate());
  const diff = (dayOfWeek - base.getDay() + 7) % 7;
  base.setDate(base.getDate() + diff);
  const y = base.getFullYear();
  const m = String(base.getMonth() + 1).padStart(2, "0");
  const d = String(base.getDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

export function nextLessonStatus(current: CourseLessonStatus): CourseLessonStatus {
  if (current === "planned") return "in_progress";
  if (current === "in_progress") return "completed";
  return "planned";
}

class CourseLessonsService {
  private realtimeBound = false;
  private tableMissing = false;

  isTableMissing(): boolean {
    return this.tableMissing;
  }

  getAllLessons(): SyncCourseLesson[] {
    return sortCourseLessons(readStoredLessons());
  }

  async hydrateFromSupabase(params?: {
    departmentId?: string | null;
    teacherId?: string | null;
  }): Promise<SyncCourseLesson[]> {
    if (typeof window === "undefined" || !supabaseSyncBridge.isLive()) {
      return this.getAllLessons();
    }
    this.ensureRealtime();
    const res = await supabaseSyncBridge.fetchCourseLessons(params);
    if (res.tableMissing) {
      this.tableMissing = true;
      return this.getAllLessons();
    }
    this.tableMissing = false;
    writeStoredLessons(res.rows);
    return sortCourseLessons(res.rows);
  }

  private ensureRealtime(): void {
    if (
      typeof window === "undefined" ||
      this.realtimeBound ||
      !supabaseSyncBridge.isLive()
    ) {
      return;
    }
    const client = getSupabaseClient();
    if (!client) return;
    this.realtimeBound = true;
    client
      .channel("unicampus-course-lessons-live")
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "course_lessons" },
        () => {
          void this.hydrateFromSupabase();
        }
      )
      .subscribe();
  }

  async saveLesson(
    input: Omit<SyncCourseLesson, "id" | "createdAt" | "updatedAt"> & {
      id?: string;
    },
    isDemoMode: boolean
  ): Promise<{ ok: boolean; lesson: SyncCourseLesson; syncedRemote: boolean; error?: string }> {
    const now = new Date().toISOString();
    const lesson: SyncCourseLesson = {
      ...input,
      id: input.id && input.id.trim() ? input.id.trim() : generateClientUuid(),
      courseCode: input.courseCode.trim().toUpperCase(),
      courseTitle: input.courseTitle.trim() || input.courseCode.trim().toUpperCase(),
      section: input.section.trim() || "Section A",
      moduleTitle: input.moduleTitle.trim(),
      topics: input.topics.trim(),
      createdAt: now,
      updatedAt: now,
    };

    const existing = readStoredLessons();
    const nextList = sortCourseLessons([
      lesson,
      ...existing.filter((item) => item.id !== lesson.id),
    ]);
    writeStoredLessons(nextList);

    if (isDemoMode || !supabaseSyncBridge.isLive()) {
      return { ok: true, lesson, syncedRemote: false };
    }

    const res = await supabaseSyncBridge.upsertCourseLesson(lesson);
    if (res.ok && res.lesson) {
      writeStoredLessons(
        sortCourseLessons([
          res.lesson,
          ...readStoredLessons().filter((item) => item.id !== lesson.id && item.id !== res.lesson!.id),
        ])
      );
      return { ok: true, lesson: res.lesson, syncedRemote: true };
    }
    return {
      ok: true,
      lesson,
      syncedRemote: false,
      error: res.error,
    };
  }

  async deleteLesson(id: string, isDemoMode: boolean): Promise<boolean> {
    const existing = readStoredLessons();
    writeStoredLessons(existing.filter((item) => item.id !== id));
    if (isDemoMode || !supabaseSyncBridge.isLive()) return true;
    return await supabaseSyncBridge.deleteCourseLesson(id);
  }
}

export const courseLessonsService = new CourseLessonsService();
