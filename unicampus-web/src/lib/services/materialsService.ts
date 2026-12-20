import { normalizeCourseCode } from "@/components/advising/advisingData";
import {
  COURSE_GROUPS,
  type CourseGroup,
  type MaterialFormat,
  type MaterialItem,
} from "@/components/materials/materialsData";
import { adminService } from "@/lib/services/adminService";
import { getSupabaseClient } from "@/lib/supabase/client";
import {
  generateClientUuid,
  supabaseSyncBridge,
  type SyncCourseMaterial,
} from "@/lib/supabase/syncBridge";

const STORAGE_KEY = "unicampus:course-materials-v1";
export const MATERIALS_UPDATED_EVENT = "unicampus:materials-updated";

export type TeacherMaterialType = "Slides" | "Lab Manual" | "Syllabus" | "Assignment";

function formatShortDate(iso: string): string {
  if (!iso || iso === "Just now") return "Just now";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  return d.toLocaleDateString("en-US", {
    month: "short",
    day: "2-digit",
    year: "numeric",
  });
}

function inferFormat(titleOrFileName: string, type: TeacherMaterialType): MaterialFormat {
  const lower = titleOrFileName.toLowerCase();
  if (lower.endsWith(".zip")) return "ZIP";
  if (lower.endsWith(".pptx") || lower.endsWith(".ppt")) return "PPTX";
  if (lower.endsWith(".sql")) return "SQL";
  if (type === "Slides" && lower.includes("slide") && !lower.endsWith(".pdf")) return "PPTX";
  return "PDF";
}

function readStoredMaterials(): SyncCourseMaterial[] {
  if (typeof window === "undefined") return [];
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function writeStoredMaterials(items: SyncCourseMaterial[]): void {
  if (typeof window === "undefined") return;
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(items));
    window.dispatchEvent(new Event(MATERIALS_UPDATED_EVENT));
  } catch {
    // ignore quota errors
  }
}

class MaterialsService {
  private realtimeBound = false;

  async hydrateFromSupabase(): Promise<boolean> {
    if (typeof window === "undefined" || !supabaseSyncBridge.isLive()) return false;
    this.ensureRealtime();
    const remote = await supabaseSyncBridge.fetchCourseMaterials(() => readStoredMaterials());
    writeStoredMaterials(remote);
    return true;
  }

  private ensureRealtime(): void {
    if (typeof window === "undefined" || this.realtimeBound || !supabaseSyncBridge.isLive()) {
      return;
    }
    const client = getSupabaseClient();
    if (!client) return;
    this.realtimeBound = true;
    client
      .channel("unicampus-materials-live")
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "course_materials" },
        () => {
          supabaseSyncBridge.invalidate("materials:");
          void this.hydrateFromSupabase();
        }
      )
      .subscribe();
  }

  getAllMaterials(): SyncCourseMaterial[] {
    return readStoredMaterials();
  }

  getStudentCourseGroups(options: {
    isDemoMode: boolean;
    departmentId?: string;
    departmentCode?: string;
    enrolledSubjects?: ReadonlyArray<{ code: string; title: string }>;
  }): CourseGroup[] {
    const stored = readStoredMaterials();
    if (options.isDemoMode && stored.length === 0) {
      return COURSE_GROUPS;
    }

    const subjects = adminService.getSubjects();
    const subjectMap = new Map(
      subjects.map((s) => [
        normalizeCourseCode(s.code) || s.code.trim().toUpperCase(),
        s,
      ])
    );

    const deptId = options.departmentId?.trim() || "";
    const deptCode = options.departmentCode?.trim().toUpperCase() || "";
    const hasScopedDept =
      Boolean(deptId) || (Boolean(deptCode) && deptCode !== "GEN");

    const filtered = stored.filter((m) => {
      if (!hasScopedDept) {
        return options.isDemoMode;
      }
      const normCode =
        normalizeCourseCode(m.courseCode) || m.courseCode.trim().toUpperCase();
      const sub = subjectMap.get(normCode);

      if (deptId) {
        if (m.departmentId) {
          return m.departmentId === deptId;
        }
        if (sub) {
          return sub.department_id === deptId;
        }
        return Boolean(
          deptCode && deptCode !== "GEN" && normCode.startsWith(deptCode)
        );
      }

      if (deptCode && deptCode !== "GEN") {
        return normCode.startsWith(deptCode);
      }
      return false;
    });

    const source = filtered;
    const grouped = new Map<string, MaterialItem[]>();
    const titleByCode = new Map<string, string>();

    for (const m of source) {
      const code = m.courseCode.toUpperCase();
      const sub = subjectMap.get(code);
      const courseName = sub?.title || m.courseTitle || code;
      titleByCode.set(code, courseName);
      const list = grouped.get(code) || [];
      list.push({
        id: m.id,
        courseCode: code,
        courseName,
        title: m.title,
        instructor: m.instructorName,
        uploadedAt: formatShortDate(m.createdAt),
        fileSize: m.fileSize,
        moduleTag: m.moduleTag || m.type,
        format: m.format || inferFormat(m.title, m.type),
        downloads: m.downloads,
        fileUrl: m.fileUrl || null,
      });
      grouped.set(code, list);
    }

    if (options.isDemoMode) {
      for (const baseGroup of COURSE_GROUPS) {
        const existing = grouped.get(baseGroup.courseCode) || [];
        grouped.set(baseGroup.courseCode, [...existing, ...baseGroup.items]);
        if (!titleByCode.has(baseGroup.courseCode)) {
          titleByCode.set(baseGroup.courseCode, baseGroup.courseName);
        }
      }
    }

    // Ensure enrolled department/term subjects appear even before files are uploaded.
    for (const subj of options.enrolledSubjects || []) {
      const code = subj.code.trim().toUpperCase();
      if (!code) continue;
      if (!grouped.has(code)) {
        grouped.set(code, []);
      }
      if (!titleByCode.has(code)) {
        titleByCode.set(code, subj.title || code);
      }
    }

    return Array.from(grouped.entries()).map(([courseCode, items]) => ({
      courseCode,
      courseName: titleByCode.get(courseCode) || courseCode,
      totalFiles: items.length,
      modulesCount: items.length > 0 ? new Set(items.map((i) => i.moduleTag)).size || 1 : 0,
      items,
    }));
  }

  async publishMaterial(params: {
    courseCode: string;
    courseTitle: string;
    title: string;
    type: TeacherMaterialType;
    fileSize: string;
    file?: File | null;
    departmentId?: string | null;
    instructorId?: string | null;
    instructorName: string;
  }): Promise<SyncCourseMaterial> {
    let fileUrl: string | null = null;
    if (params.file && supabaseSyncBridge.isLive()) {
      fileUrl = await supabaseSyncBridge.uploadCourseMaterialFile(
        params.file,
        params.courseCode
      );
      if (!fileUrl) {
        throw new Error("Could not obtain storage URL for uploaded course material.");
      }
    }

    const newItem: SyncCourseMaterial = {
      id: supabaseSyncBridge.isLive() ? generateClientUuid() : `mat-${Date.now()}`,
      departmentId: params.departmentId || null,
      courseCode: params.courseCode,
      courseTitle: params.courseTitle || params.courseCode,
      title: params.title,
      type: params.type,
      format: inferFormat(params.file?.name || params.title, params.type),
      moduleTag: params.type,
      fileSize: params.fileSize,
      fileUrl,
      instructorId: params.instructorId || null,
      instructorName: params.instructorName,
      downloads: 0,
      createdAt: new Date().toISOString(),
    };

    if (supabaseSyncBridge.isLive()) {
      const ok = await supabaseSyncBridge.createCourseMaterial(newItem);
      if (!ok) {
        throw new Error("Failed to publish material metadata to Supabase.");
      }
    }

    const current = readStoredMaterials();
    writeStoredMaterials([newItem, ...current]);
    return newItem;
  }

  deleteMaterial(id: string): void {
    const current = readStoredMaterials().filter((m) => m.id !== id);
    writeStoredMaterials(current);
    if (supabaseSyncBridge.isLive()) {
      void supabaseSyncBridge.deleteCourseMaterial(id);
    }
  }

  restoreMaterial(item: SyncCourseMaterial, index: number): void {
    const current = readStoredMaterials();
    if (current.some((m) => m.id === item.id)) return;
    const next = [...current];
    const clamped = Math.max(0, Math.min(index, next.length));
    next.splice(clamped, 0, item);
    writeStoredMaterials(next);
    if (supabaseSyncBridge.isLive()) {
      void supabaseSyncBridge.createCourseMaterial(item);
    }
  }

  recordDownload(id: string): void {
    const current = readStoredMaterials();
    let nextDownloads = 1;
    const updated = current.map((m) => {
      if (m.id !== id) return m;
      nextDownloads = (m.downloads || 0) + 1;
      return { ...m, downloads: nextDownloads };
    });
    writeStoredMaterials(updated);
    if (supabaseSyncBridge.isLive()) {
      void supabaseSyncBridge.incrementCourseMaterialDownloads(id, nextDownloads);
    }
  }
}

export const materialsService = new MaterialsService();
