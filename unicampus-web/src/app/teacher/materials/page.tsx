"use client";

import { useState, useMemo, useRef, useEffect, useCallback, memo } from "react";
import {
  FolderGit2,
  Presentation,
  BookOpen,
  FlaskConical,
  ClipboardList,
  UploadCloud,
  Download,
  Trash2,
  Search,
  X,
  RotateCcw,
  FileUp,
} from "lucide-react";
import { ACTIVE_TERM, CANONICAL_COURSES } from "@/lib/canonicalCampus";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import {
  MATERIALS_UPDATED_EVENT,
  materialsService,
} from "@/lib/services/materialsService";
import type { SyncCourseMaterial } from "@/lib/supabase/syncBridge";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import {
  Modal,
  Tabs,
  Toast,
  EmptyState,
  Badge,
  Chip,
  ChipRow,
  type BadgeVariant,
} from "@/components/ui";
import { Select } from "@/components/ui/Select";
import { TeacherLessonPlanner } from "@/components/teacher/materials/TeacherLessonPlanner";

type MaterialType = "Slides" | "Lab Manual" | "Syllabus" | "Assignment";
type MaterialFilterType = "All" | MaterialType;

interface CourseMaterial {
  id: string;
  courseCode: string;
  title: string;
  type: MaterialType;
  fileSize: string;
  uploadedAt: string;
  downloads: number;
  fileUrl?: string | null;
  rawSync?: SyncCourseMaterial;
}

type ToastState =
  | { kind: "uploaded"; title: string; courseCode: string }
  | { kind: "deleted"; item: CourseMaterial; index: number }
  | { kind: "error"; message: string }
  | null;

const MATERIAL_TYPES: readonly MaterialType[] = [
  "Slides",
  "Lab Manual",
  "Syllabus",
  "Assignment",
];

const FILTER_TYPES: readonly MaterialFilterType[] = ["All", ...MATERIAL_TYPES];

const COURSE_TITLE_BY_CODE: Record<string, string> = Object.fromEntries(
  Object.values(CANONICAL_COURSES).map((course) => [course.code, course.title])
);

const MATERIAL_TYPE_META: Record<
  MaterialType,
  {
    icon: typeof Presentation;
    iconBoxClass: string;
    badgeVariant: BadgeVariant;
  }
> = {
  Slides: {
    icon: Presentation,
    iconBoxClass: "bg-brand-soft text-brand border-brand/20",
    badgeVariant: "brand",
  },
  Syllabus: {
    icon: BookOpen,
    iconBoxClass: "bg-surface-2 text-fg-muted border-line",
    badgeVariant: "neutral",
  },
  "Lab Manual": {
    icon: FlaskConical,
    iconBoxClass: "bg-success-light text-success border-success/20",
    badgeVariant: "success",
  },
  Assignment: {
    icon: ClipboardList,
    iconBoxClass: "bg-warning-light text-warning border-warning/20",
    badgeVariant: "warning",
  },
};

const INITIAL_MATERIALS: CourseMaterial[] = [];

/** Format a byte count into a human-readable size label. */
function formatFileSize(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  const kb = bytes / 1024;
  if (kb < 1024) return `${Math.round(kb)} KB`;
  const mb = kb / 1024;
  return `${mb.toFixed(1)} MB`;
}

const MaterialCard = memo(function MaterialCard({
  item,
  disabled = false,
  onDownload,
  onDelete,
}: {
  item: CourseMaterial;
  disabled?: boolean;
  onDownload: (item: CourseMaterial) => void;
  onDelete: (id: string) => void;
}) {
  const meta = MATERIAL_TYPE_META[item.type];
  const Icon = meta.icon;

  return (
    <div className="rounded-2xl bg-surface border border-line hover:border-fg-subtle/40 p-5 flex items-start justify-between gap-3 transition-colors">
      <div className="flex items-start gap-3.5 min-w-0">
        <div
          className={`w-10 h-10 rounded-xl flex items-center justify-center shrink-0 border ${meta.iconBoxClass}`}
        >
          <Icon className="w-5 h-5" aria-hidden="true" />
        </div>
        <div className="min-w-0">
          <div className="flex flex-wrap items-center gap-2 mb-1.5">
            <span className="font-mono text-xs font-semibold text-brand bg-brand-soft px-2 py-0.5 rounded-md border border-brand/20">
              {item.courseCode}
            </span>
            <Badge variant={meta.badgeVariant}>{item.type}</Badge>
          </div>
          <h2
            className="font-semibold text-sm text-fg truncate"
            title={item.title}
          >
            {item.title}
          </h2>
          <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs font-sans tabular-nums text-fg-muted mt-1.5">
            <span>{item.fileSize}</span>
            <span className="text-fg-subtle" aria-hidden="true">
              •
            </span>
            <span>{item.uploadedAt}</span>
            <span className="text-fg-subtle" aria-hidden="true">
              •
            </span>
            <span className="inline-flex items-center gap-1 font-medium text-fg-muted">
              <Download className="w-3 h-3 text-fg-subtle" aria-hidden="true" />
              <span>{item.downloads} downloads</span>
            </span>
          </div>
        </div>
      </div>

      <div className="flex items-center gap-1 shrink-0">
        <button
          type="button"
          onClick={() => onDownload(item)}
          title="Download Document"
          aria-label={`Download ${item.title}`}
          className="min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-brand hover:bg-surface-2 rounded-xl transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
        >
          <Download className="w-4 h-4" aria-hidden="true" />
        </button>
        <button
          type="button"
          disabled={disabled}
          onClick={() => onDelete(item.id)}
          title={disabled ? "Disabled during Maintenance Lockdown" : "Remove Document"}
          aria-label={`Remove ${item.title}`}
          className="min-w-[44px] min-h-[44px] flex items-center justify-center bg-danger-light/70 hover:bg-danger-light text-danger border border-danger/20 disabled:opacity-40 disabled:cursor-not-allowed rounded-xl transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
        >
          <Trash2 className="w-4 h-4" aria-hidden="true" />
        </button>
      </div>
    </div>
  );
});

export default function TeacherMaterialsPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [metaTick, setMetaTick] = useState(0);
  const faculty = useMemo(() => {
    void metaTick;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects(),
      adminService.getPrograms()
    );
  }, [currentUser, isDemoMode, metaTick]);

  const facultyCoursesKey = faculty.courses.join("|");

  const [materials, setMaterials] = useState<CourseMaterial[]>(() =>
    isDemoMode ? INITIAL_MATERIALS : []
  );
  const [selectedCourse, setSelectedCourse] = useState("all");
  const [selectedType, setSelectedType] = useState<MaterialFilterType>("All");
  const [searchQuery, setSearchQuery] = useState("");
  const [toastState, setToastState] = useState<ToastState>(null);

  const syncMaterialsList = useCallback(() => {
    const myCourses = new Set(
      facultyCoursesKey
        .split("|")
        .map((c) => c.trim().toUpperCase())
        .filter(Boolean)
    );
    const deptSubjects = faculty.departmentId
      ? new Set(
          adminService
            .getSubjects(faculty.departmentId)
            .map((s) => s.code.trim().toUpperCase())
        )
      : null;
    const allStored = materialsService.getAllMaterials();
    const scopedStored =
      isDemoMode || currentUser?.role === "admin"
        ? allStored
        : allStored.filter((m) => {
            if (currentUser?.id && m.instructorId === currentUser.id) return true;
            const code = m.courseCode.trim().toUpperCase();
            if (myCourses.size > 0 && myCourses.has(code)) return true;
            if (faculty.departmentId && m.departmentId) {
              return m.departmentId === faculty.departmentId;
            }
            if (deptSubjects && deptSubjects.size > 0) {
              return deptSubjects.has(code);
            }
            return !faculty.departmentId && myCourses.size === 0;
          });
    const stored = scopedStored.map((m) => ({
      id: m.id,
      courseCode: m.courseCode,
      title: m.title,
      type: m.type,
      fileSize: m.fileSize,
      uploadedAt: new Date(m.createdAt).toLocaleDateString("en-US", {
        month: "short",
        day: "2-digit",
        year: "numeric",
      }),
      downloads: m.downloads,
      fileUrl: m.fileUrl,
      rawSync: m,
    }));
    if (isDemoMode) {
      const existingIds = new Set(stored.map((s) => s.id));
      setMaterials([
        ...stored,
        ...INITIAL_MATERIALS.filter((im) => !existingIds.has(im.id)),
      ]);
    } else {
      setMaterials(stored);
    }
  }, [currentUser, faculty.departmentId, facultyCoursesKey, isDemoMode]);

  const syncMaterialsRef = useRef(syncMaterialsList);
  useEffect(() => {
    syncMaterialsRef.current = syncMaterialsList;
  }, [syncMaterialsList]);

  useEffect(() => {
    let cancelled = false;
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (!cancelled && hydrated) {
        setMetaTick((v) => v + 1);
      }
    });
    void materialsService.hydrateFromSupabase().then((hydrated) => {
      if (!cancelled && hydrated) {
        syncMaterialsRef.current();
      }
    });
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    queueMicrotask(syncMaterialsList);
    const bumpMeta = () => {
      setMetaTick((v) => v + 1);
      syncMaterialsList();
    };
    window.addEventListener(MATERIALS_UPDATED_EVENT, syncMaterialsList);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bumpMeta);
    window.addEventListener("unicampus:departments-updated", bumpMeta);
    window.addEventListener("storage", syncMaterialsList);
    return () => {
      window.removeEventListener(MATERIALS_UPDATED_EVENT, syncMaterialsList);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bumpMeta);
      window.removeEventListener("unicampus:departments-updated", bumpMeta);
      window.removeEventListener("storage", syncMaterialsList);
    };
  }, [syncMaterialsList]);

  const assignedCourses = useMemo(() => {
    void metaTick;
    const subjects = adminService.getSubjects(faculty.departmentId || undefined);
    const semNameById = new Map(
      adminService
        .getSemesters(faculty.departmentId || undefined)
        .map((sem) => [sem.id, sem.name])
    );
    const mine = subjects.filter(
      (s) =>
        (faculty.id && s.assigned_teacher_id === faculty.id) ||
        faculty.courses.includes(s.code)
    );
    const pool = mine.length > 0 ? mine : subjects;
    return pool.map((s) => ({
      code: s.code,
      title: s.title,
      credit: s.credit,
      type: s.type || ("Theory" as const),
      semester: semNameById.get(s.semester_id) || "Assigned Term",
      instructor: faculty.name,
    }));
  }, [faculty.departmentId, faculty.id, faculty.courses, faculty.name, metaTick]);

  // Upload modal state
  const [uploadOpen, setUploadOpen] = useState(false);
  const [uploadCourse, setUploadCourse] = useState<string>(
    assignedCourses[0]?.code || ""
  );
  useEffect(() => {
    if (!uploadCourse && assignedCourses[0]?.code) {
      const nextCode = assignedCourses[0].code;
      queueMicrotask(() => setUploadCourse(nextCode));
    }
  }, [uploadCourse, assignedCourses]);
  const [uploadType, setUploadType] = useState<MaterialType>("Slides");
  const [uploadTitle, setUploadTitle] = useState("");
  const [selectedFile, setSelectedFile] = useState<{
    name: string;
    sizeLabel: string;
    rawFile?: File;
  } | null>(null);
  const [uploadError, setUploadError] = useState("");
  const [isPublishing, setIsPublishing] = useState(false);
  const [isDraggingFile, setIsDraggingFile] = useState(false);

  const fileInputRef = useRef<HTMLInputElement>(null);
  const toastTimerRef = useRef<number | null>(null);

  const clearToastTimer = useCallback(() => {
    if (toastTimerRef.current !== null) {
      window.clearTimeout(toastTimerRef.current);
      toastTimerRef.current = null;
    }
  }, []);

  useEffect(() => {
    return () => {
      clearToastTimer();
    };
  }, [clearToastTimer]);

  const showTimedToast = useCallback(
    (nextToast: NonNullable<ToastState>, durationMs: number) => {
      clearToastTimer();
      setToastState(nextToast);
      toastTimerRef.current = window.setTimeout(() => {
        setToastState(null);
        toastTimerRef.current = null;
      }, durationMs);
    },
    [clearToastTimer]
  );

  const dismissToast = useCallback(() => {
    clearToastTimer();
    setToastState(null);
  }, [clearToastTimer]);

  const courseAndSearchMatches = useMemo(() => {
    const query = searchQuery.trim().toLowerCase();
    return materials.filter((item) => {
      if (selectedCourse !== "all" && item.courseCode !== selectedCourse) {
        return false;
      }
      if (!query) return true;
      const courseTitle =
        COURSE_TITLE_BY_CODE[item.courseCode]?.toLowerCase() ?? "";
      return (
        item.title.toLowerCase().includes(query) ||
        item.courseCode.toLowerCase().includes(query) ||
        courseTitle.includes(query)
      );
    });
  }, [materials, selectedCourse, searchQuery]);

  const typeCounts = useMemo(() => {
    const counts: Record<MaterialFilterType, number> = {
      All: courseAndSearchMatches.length,
      Slides: 0,
      "Lab Manual": 0,
      Syllabus: 0,
      Assignment: 0,
    };
    for (const item of courseAndSearchMatches) {
      counts[item.type] += 1;
    }
    return counts;
  }, [courseAndSearchMatches]);

  const filtered = useMemo(() => {
    if (selectedType === "All") return courseAndSearchMatches;
    return courseAndSearchMatches.filter((item) => item.type === selectedType);
  }, [courseAndSearchMatches, selectedType]);

  const hasActiveFilters =
    selectedCourse !== "all" ||
    selectedType !== "All" ||
    searchQuery.trim().length > 0;

  const handleClearFilters = useCallback(() => {
    setSelectedCourse("all");
    setSelectedType("All");
    setSearchQuery("");
  }, []);

  const handleDownload = useCallback((item: CourseMaterial) => {
    materialsService.recordDownload(item.id);
    if (item.fileUrl) {
      window.open(item.fileUrl, "_blank", "noopener,noreferrer");
      return;
    }
    const blob = new Blob([`UniCampus Faculty Material: ${item.title}`], {
      type: "text/plain",
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = item.title;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    URL.revokeObjectURL(url);
  }, []);

  const handleDelete = useCallback(
    (id: string) => {
      if (isMaintenanceLocked) {
        showTimedToast({ kind: "error", message: maintenanceReason }, 4500);
        return;
      }
      const idx = materials.findIndex((m) => m.id === id);
      if (idx === -1) return;
      const target = materials[idx];
      setMaterials((prev) => prev.filter((m) => m.id !== id));
      materialsService.deleteMaterial(id);
      showTimedToast({ kind: "deleted", item: target, index: idx }, 6000);
    },
    [isMaintenanceLocked, maintenanceReason, materials, showTimedToast]
  );

  const handleUndoDelete = useCallback(() => {
    if (isMaintenanceLocked) {
      showTimedToast({ kind: "error", message: maintenanceReason }, 4500);
      return;
    }
    if (toastState?.kind !== "deleted") return;
    const { item, index } = toastState;
    if (item.rawSync) {
      materialsService.restoreMaterial(item.rawSync, index);
    }
    setMaterials((prev) => {
      if (prev.some((m) => m.id === item.id)) return prev;
      const next = [...prev];
      const clampedIndex = Math.max(0, Math.min(index, next.length));
      next.splice(clampedIndex, 0, item);
      return next;
    });
    dismissToast();
  }, [toastState, dismissToast, isMaintenanceLocked, maintenanceReason, showTimedToast]);

  const openUploadModal = useCallback(() => {
    if (isMaintenanceLocked) {
      showTimedToast({ kind: "error", message: maintenanceReason }, 4500);
      return;
    }
    setUploadCourse(
      selectedCourse === "all" ? (assignedCourses[0]?.code || "") : selectedCourse
    );
    setUploadType(selectedType === "All" ? "Slides" : selectedType);
    setUploadTitle("");
    setSelectedFile(null);
    setUploadError("");
    setIsDraggingFile(false);
    setUploadOpen(true);
  }, [
    assignedCourses,
    isMaintenanceLocked,
    maintenanceReason,
    selectedCourse,
    selectedType,
    showTimedToast,
  ]);

  const applyPickedFile = useCallback((file: File | undefined | null) => {
    if (!file) return;
    setSelectedFile({
      name: file.name,
      sizeLabel: formatFileSize(file.size),
      rawFile: file,
    });
    setUploadTitle((prev) => (prev.trim() ? prev : file.name));
    setUploadError("");
  }, []);

  const handlePublishMaterial = useCallback(
    async (e: React.FormEvent<HTMLFormElement>) => {
      e.preventDefault();
      if (isMaintenanceLocked) {
        showTimedToast({ kind: "error", message: maintenanceReason }, 4500);
        return;
      }
      if (!uploadCourse.trim()) {
        setUploadError("Please select a course before publishing.");
        return;
      }
      if (isPublishing) return;
      const resolvedTitle = uploadTitle.trim() || selectedFile?.name || "";
      if (!resolvedTitle) {
        setUploadError("Enter a document title or choose a file to publish.");
        return;
      }

      const courseObj = assignedCourses.find((c) => c.code === uploadCourse);
      setUploadError("");
      setIsPublishing(true);

      try {
        await materialsService.publishMaterial({
          courseCode: uploadCourse,
          courseTitle: courseObj?.title || uploadCourse,
          title: resolvedTitle,
          type: uploadType,
          fileSize: selectedFile?.sizeLabel ?? "2.4 MB",
          file: selectedFile?.rawFile,
          departmentId: faculty.departmentId || null,
          instructorId: currentUser?.id || null,
          instructorName: faculty.name,
        });

        setUploadOpen(false);
        syncMaterialsList();
        showTimedToast(
          { kind: "uploaded", title: resolvedTitle, courseCode: uploadCourse },
          4000
        );
      } catch (err) {
        const msg =
          err instanceof Error
            ? err.message
            : "Failed to upload course material. Please try again.";
        setUploadError(msg);
        showTimedToast({ kind: "error", message: msg }, 5000);
      } finally {
        setIsPublishing(false);
      }
    },
    [
      assignedCourses,
      currentUser,
      faculty.departmentId,
      faculty.name,
      isMaintenanceLocked,
      isPublishing,
      maintenanceReason,
      selectedFile,
      showTimedToast,
      syncMaterialsList,
      uploadCourse,
      uploadTitle,
      uploadType,
    ]
  );

  const [activeTab, setActiveTab] = useState<"syllabus" | "files">("syllabus");

  return (
    <div className="w-full space-y-6 pb-16">
      {/* Header */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl md:text-3xl font-semibold text-fg tracking-tight">
            Course Syllabus &amp; Materials
          </h1>
          <p className="text-[13px] text-fg-muted mt-1">
            {ACTIVE_TERM} • Manage day-wise lesson plans, syllabus modules, slides, and lab manuals
          </p>
        </div>

        <div className="flex items-center gap-2 shrink-0">
          {activeTab === "files" && (
            <button
              type="button"
              disabled={isMaintenanceLocked}
              onClick={openUploadModal}
              className="min-h-[44px] bg-brand text-on-brand hover:bg-brand-hover disabled:opacity-40 disabled:cursor-not-allowed rounded-xl font-semibold px-4 py-2 text-xs inline-flex items-center gap-2 cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand focus-visible:ring-offset-2 focus-visible:ring-offset-canvas"
            >
              <UploadCloud className="w-4 h-4" aria-hidden="true" />
              <span>Upload New Document</span>
            </button>
          )}
        </div>
      </div>

      <Tabs
        tabs={[
          { id: "syllabus", label: "Syllabus & Lesson Plan" },
          { id: "files", label: "Course Files & Slides" },
        ]}
        value={activeTab}
        onChange={(v) => setActiveTab(v as "syllabus" | "files")}
        layoutId="teacher-materials-mode-tabs"
        size="md"
        ariaLabel="Switch between syllabus planner and course files"
      />

      {activeTab === "syllabus" ? (
        <TeacherLessonPlanner
          currentUser={currentUser}
          facultyId={faculty.id || ""}
          facultyName={faculty.name}
          departmentId={faculty.departmentId || null}
          isDemoMode={isDemoMode}
          isMaintenanceLocked={isMaintenanceLocked}
          onNotify={(message, tone) =>
            showTimedToast(
              tone === "error"
                ? { kind: "error", message }
                : { kind: "uploaded", title: message, courseCode: "SYLLABUS" },
              4000
            )
          }
        />
      ) : (
        <>
      {/* Filter Toolbar */}
      <div className="rounded-2xl bg-surface border border-line p-4 space-y-3.5">
        <div className="flex flex-col md:flex-row md:items-center gap-3">
          {/* Search Input */}
          <div className="relative flex-1 min-w-0">
            <Search
              className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
              aria-hidden="true"
            />
            <input
              type="search"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Filter by title or course..."
              aria-label="Search course materials"
              className="w-full min-h-[44px] bg-surface-2 border border-line text-fg placeholder:text-fg-muted rounded-xl pl-10 pr-10 py-2 text-xs font-sans focus:outline-none focus-visible:ring-2 focus-visible:ring-brand focus-visible:border-brand transition-colors [&::-webkit-search-cancel-button]:appearance-none"
            />
            {searchQuery && (
              <button
                type="button"
                onClick={() => setSearchQuery("")}
                aria-label="Clear search"
                className="min-w-[36px] min-h-[36px] absolute right-1.5 top-1/2 -translate-y-1/2 inline-flex items-center justify-center rounded-lg text-fg-muted hover:text-fg hover:bg-surface transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <X className="w-3.5 h-3.5" aria-hidden="true" />
              </button>
            )}
          </div>

          {/* Course Filter Select */}
          <div className="flex items-center gap-2.5 w-full md:w-auto">
            <label
              htmlFor="materials-course-filter"
              className="text-xs font-sans font-medium text-fg-muted shrink-0"
            >
              Course
            </label>
            <Select
              id="materials-course-filter"
              ariaLabel="Filter by course"
              value={selectedCourse}
              onChange={setSelectedCourse}
              options={[
                { value: "all", label: "All Assigned Courses" },
                ...assignedCourses.map((course) => ({
                  value: course.code,
                  label: `${course.code}: ${course.title}`,
                })),
              ]}
              size="md"
              variant="surface2"
              menuAlign="right"
              className="w-full md:w-64"
            />
          </div>
        </div>

        {/* Type Filter Chips & Document Count */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 pt-3 border-t border-line/60">
          <ChipRow label="Filter by document type" className="pb-0">
            {FILTER_TYPES.map((type) => (
              <Chip
                key={type}
                tone="brand"
                active={selectedType === type}
                count={typeCounts[type]}
                onClick={() => setSelectedType(type)}
                className="px-3.5 py-2 text-xs"
              >
                {type}
              </Chip>
            ))}
          </ChipRow>

          <span className="font-sans tabular-nums text-xs text-fg-muted shrink-0 whitespace-nowrap">
            {filtered.length} {filtered.length === 1 ? "document" : "documents"}
          </span>
        </div>
      </div>

      {/* Materials Grid or Shared EmptyState */}
      {filtered.length === 0 ? (
        <div className="rounded-2xl bg-surface border border-line">
          <EmptyState
            icon={<FolderGit2 className="w-5 h-5" aria-hidden="true" />}
            title={
              hasActiveFilters
                ? "No matching documents"
                : "No course documents yet"
            }
            description={
              hasActiveFilters
                ? "No course materials match your current search or filter criteria."
                : "Upload lecture slides, lab manuals, or assignments to share them with enrolled cohorts."
            }
            action={
              hasActiveFilters ? (
                <button
                  type="button"
                  onClick={handleClearFilters}
                  className="min-h-[44px] px-4 py-2 rounded-xl bg-surface-2 hover:bg-line/50 border border-line text-fg text-xs font-semibold cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                >
                  Clear Filters
                </button>
              ) : (
                <button
                  type="button"
                  disabled={isMaintenanceLocked}
                  onClick={openUploadModal}
                  className="min-h-[44px] px-4 py-2 rounded-xl bg-brand hover:bg-brand-hover text-on-brand disabled:opacity-40 disabled:cursor-not-allowed text-xs font-semibold cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                >
                  Upload New Document
                </button>
              )
            }
          />
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          {filtered.map((item) => (
            <MaterialCard
              key={item.id}
              item={item}
              disabled={isMaintenanceLocked}
              onDownload={handleDownload}
              onDelete={handleDelete}
            />
          ))}
        </div>
      )}

      {/* Upload Course Material Modal */}
      </>
      )}

      <Modal
        open={uploadOpen}
        onClose={() => setUploadOpen(false)}
        size="md"
        title="Upload Course Material"
        description="Publish lecture slides, lab manuals, or assignments to enrolled students."
        footer={
          <>
            <button
              type="button"
              disabled={isPublishing}
              onClick={() => setUploadOpen(false)}
              className="min-h-[44px] px-4 py-2 rounded-xl bg-surface-2 hover:bg-line/50 border border-line text-fg text-xs font-semibold cursor-pointer disabled:opacity-60 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              Cancel
            </button>
            <button
              type="submit"
              form="upload-material-form"
              disabled={isPublishing || isMaintenanceLocked}
              className="min-h-[44px] px-4 py-2 rounded-xl bg-brand hover:bg-brand-hover text-on-brand text-xs font-semibold cursor-pointer disabled:opacity-60 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand focus-visible:ring-offset-2 focus-visible:ring-offset-surface"
            >
              {isPublishing ? "Publishing..." : "Publish Material"}
            </button>
          </>
        }
      >
        <form
          id="upload-material-form"
          onSubmit={handlePublishMaterial}
          className="space-y-4"
        >
          {/* Course Selector */}
          <div className="space-y-1.5">
            <label
              htmlFor="upload-course-select"
              className="block text-xs font-sans font-medium text-fg"
            >
              Assigned Course
            </label>
            <Select
              id="upload-course-select"
              ariaLabel="Assigned Course"
              value={uploadCourse}
              onChange={setUploadCourse}
              options={assignedCourses.map((course) => ({
                value: course.code,
                label: `${course.code}: ${course.title}`,
              }))}
              size="md"
              variant="surface2"
            />
          </div>

          {/* Document Type Selector */}
          <div className="space-y-1.5">
            <span className="block text-xs font-sans font-medium text-fg">
              Document Type
            </span>
            <div
              role="group"
              aria-label="Document type"
              className="grid grid-cols-2 sm:grid-cols-4 gap-2"
            >
              {MATERIAL_TYPES.map((type) => {
                const isSelected = uploadType === type;
                return (
                  <button
                    key={type}
                    type="button"
                    aria-pressed={isSelected}
                    onClick={() => setUploadType(type)}
                    className={`min-h-[44px] px-3 py-2 rounded-xl text-xs font-medium border transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                      isSelected
                        ? "bg-brand-soft text-brand border-brand/40 font-semibold"
                        : "bg-surface-2 text-fg-muted border-line hover:text-fg hover:bg-surface"
                    }`}
                  >
                    {type}
                  </button>
                );
              })}
            </div>
          </div>

          {/* Document Title Input */}
          <div className="space-y-1.5">
            <label
              htmlFor="upload-title-input"
              className="block text-xs font-sans font-medium text-fg"
            >
              Document Title
            </label>
            <input
              id="upload-title-input"
              type="text"
              value={uploadTitle}
              onChange={(e) => {
                setUploadTitle(e.target.value);
                if (uploadError) setUploadError("");
              }}
              placeholder="e.g. Lecture 10: Dynamic Programming & Memoization.pdf"
              className="w-full min-h-[44px] bg-surface-2 border border-line text-fg placeholder:text-fg-muted rounded-xl px-3.5 py-2 text-xs font-sans focus:outline-none focus-visible:ring-2 focus-visible:ring-brand focus-visible:border-brand transition-colors"
            />
            {uploadError && (
              <p className="text-xs text-danger font-medium">{uploadError}</p>
            )}
          </div>

          {/* Optional File Attachment Dropzone */}
          <div className="space-y-1.5">
            <label
              htmlFor="teacher-material-file-upload"
              className="block text-xs font-sans font-medium text-fg"
            >
              File Attachment <span className="text-fg-muted font-normal">(optional)</span>
            </label>
            <input
              id="teacher-material-file-upload"
              ref={fileInputRef}
              type="file"
              accept=".pdf,.pptx,.docx,.zip"
              onChange={(e) => applyPickedFile(e.target.files?.[0])}
              className="sr-only"
            />
            <div
              onDragOver={(e) => {
                e.preventDefault();
                setIsDraggingFile(true);
              }}
              onDragLeave={() => setIsDraggingFile(false)}
              onDrop={(e) => {
                e.preventDefault();
                setIsDraggingFile(false);
                applyPickedFile(e.dataTransfer.files?.[0]);
              }}
              className={`rounded-2xl border-2 border-dashed p-5 text-center transition-colors ${
                isDraggingFile
                  ? "border-brand bg-brand-soft/60"
                  : "border-line bg-surface-2/60 hover:border-fg-subtle/50"
              }`}
            >
              {selectedFile ? (
                <div className="flex items-center justify-between gap-3 text-left">
                  <div className="flex items-center gap-3 min-w-0">
                    <div className="w-9 h-9 rounded-xl bg-brand-soft text-brand border border-brand/20 flex items-center justify-center shrink-0">
                      <FileUp className="w-4 h-4" aria-hidden="true" />
                    </div>
                    <div className="min-w-0">
                      <p className="text-xs font-semibold text-fg truncate">
                        {selectedFile.name}
                      </p>
                      <p className="text-xs text-fg-muted font-sans tabular-nums">
                        {selectedFile.sizeLabel}
                      </p>
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={() => {
                      setSelectedFile(null);
                      if (fileInputRef.current) fileInputRef.current.value = "";
                    }}
                    aria-label="Remove attached file"
                    className="min-w-[44px] min-h-[44px] inline-flex items-center justify-center rounded-xl bg-danger-light/70 hover:bg-danger-light text-danger border border-danger/20 transition-colors cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <X className="w-4 h-4" aria-hidden="true" />
                  </button>
                </div>
              ) : (
                <div className="flex flex-col items-center gap-2">
                  <div className="w-10 h-10 rounded-xl bg-surface border border-line text-brand flex items-center justify-center">
                    <UploadCloud className="w-5 h-5" aria-hidden="true" />
                  </div>
                  <p className="text-xs font-medium text-fg">
                    Drag and drop a file here, or{" "}
                    <button
                      type="button"
                      onClick={() => fileInputRef.current?.click()}
                      className="text-brand hover:underline font-semibold cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded"
                    >
                      browse files
                    </button>
                  </p>
                  <p className="text-xs text-fg-muted">
                    PDF, PPTX, DOCX, or ZIP • Defaults to 2.4 MB if published by title
                  </p>
                </div>
              )}
            </div>
          </div>
        </form>
      </Modal>

      {/* Non-intrusive Feedback & Undo Toast */}
      <Toast
        open={toastState !== null}
        onClose={dismissToast}
        tone={
          toastState?.kind === "uploaded"
            ? "success"
            : toastState?.kind === "error"
            ? "danger"
            : "neutral"
        }
        title={
          toastState?.kind === "uploaded"
            ? "Material published"
            : toastState?.kind === "deleted"
            ? "Document removed"
            : toastState?.kind === "error"
            ? "Upload failed"
            : undefined
        }
        message={
          toastState?.kind === "uploaded"
            ? `Published "${toastState.title}" to ${toastState.courseCode}.`
            : toastState?.kind === "deleted"
            ? `Removed "${toastState.item.title}"`
            : toastState?.kind === "error"
            ? toastState.message
            : ""
        }
        action={
          toastState?.kind === "deleted" ? (
            <button
              type="button"
              onClick={handleUndoDelete}
              className="min-h-[36px] px-3 py-1.5 rounded-lg bg-brand-soft hover:bg-brand/20 text-brand text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <RotateCcw className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Undo</span>
            </button>
          ) : undefined
        }
      />
    </div>
  );
}

