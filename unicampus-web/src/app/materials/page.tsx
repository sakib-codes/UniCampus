"use client";

import { useState, useMemo, useRef, useEffect, useCallback } from "react";
import {
  Search,
  BookOpen,
  RefreshCw,
  Bookmark,
  X,
} from "lucide-react";
import { Select } from "@/components/ui/Select";
import { Tabs } from "@/components/ui/Tabs";
import { Toast, type ToastTone } from "@/components/ui/Toast";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { adminService } from "@/lib/services/adminService";
import {
  MATERIALS_UPDATED_EVENT,
  materialsService,
} from "@/lib/services/materialsService";
import {
  COURSE_LESSONS_UPDATED_EVENT,
  courseLessonsService,
} from "@/lib/services/courseLessonsService";
import { matchesSemesterLoose } from "@/components/advising/advisingData";
import { resolveStorageAccessUrl } from "@/lib/supabase/client";
import type { SyncCourseLesson } from "@/lib/supabase/syncBridge";
import {
  COURSE_FILTER_OPTIONS,
  TYPE_FILTER_OPTIONS,
  CourseGroup,
  MaterialItem,
} from "@/components/materials/materialsData";
import { MaterialsStatsStrip } from "@/components/materials/MaterialsStatsStrip";
import { CourseResourceGroup } from "@/components/materials/CourseResourceGroup";
import { MaterialPreviewModal } from "@/components/materials/MaterialPreviewModal";
import { StudentSyllabusView } from "@/components/materials/StudentSyllabusView";

function parseFileSizeMb(rawSize: string): number {
  const match = rawSize.trim().match(/^([\d.]+)\s*(B|KB|MB|GB)$/i);
  if (!match) return 0;
  const val = parseFloat(match[1]);
  if (!Number.isFinite(val)) return 0;
  const unit = match[2].toUpperCase();
  if (unit === "GB") return val * 1024;
  if (unit === "MB") return val;
  if (unit === "KB") return val / 1024;
  return val / (1024 * 1024);
}

function formatTotalSizeLabel(totalMb: number): string {
  if (totalMb <= 0) return "0 MB";
  if (totalMb >= 1024) return `${(totalMb / 1024).toFixed(2)} GB`;
  if (totalMb < 1) return `${Math.round(totalMb * 1024)} KB`;
  return `${totalMb.toFixed(1)} MB`;
}

function parseMaterialTimestamp(uploadedAt: string): number {
  const lower = uploadedAt.trim().toLowerCase();
  if (!lower || lower === "just now" || lower.includes("today") || lower.includes("h ago")) {
    return Date.now();
  }
  const parsed = Date.parse(uploadedAt);
  return Number.isNaN(parsed) ? 0 : parsed;
}

export default function StudentMaterialsPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const [materialsTick, setMaterialsTick] = useState(0);
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone: ToastTone;
  }>({ open: false, message: "", tone: "success" });
  const [selectedCourse, setSelectedCourse] = useState("all");
  const [selectedType, setSelectedType] = useState("all");
  const [viewTab, setViewTab] = useState<"syllabus" | "files">("files");
  const [lessons, setLessons] = useState<SyncCourseLesson[]>(() =>
    courseLessonsService.getAllLessons()
  );
  const [searchQuery, setSearchQuery] = useState("");
  const [copiedId, setCopiedId] = useState<string | null>(null);
  const [downloadingId, setDownloadingId] = useState<string | null>(null);
  const [previewItem, setPreviewItem] = useState<MaterialItem | null>(null);
  const [isSyncing, setIsSyncing] = useState(false);
  const [syncSuccess, setSyncSuccess] = useState(false);
  const [savedItemsOnly, setSavedItemsOnly] = useState(false);
  const [nowMs, setNowMs] = useState<number>(0);
  const savedStorageKey = useMemo(
    () => `unicampus:saved-materials:${currentUser?.id || "default"}`,
    [currentUser?.id]
  );
  const [savedItemIds, setSavedItemIds] = useState<string[]>(() =>
    []
  );
  const [openMenuId, setOpenMenuId] = useState<string | null>(null);

  const searchInputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    try {
      const raw = localStorage.getItem(savedStorageKey);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (Array.isArray(parsed)) {
          queueMicrotask(() => {
            setSavedItemIds(
              parsed.filter((id): id is string => typeof id === "string")
            );
          });
          return;
        }
      }
    } catch {
      // ignore storage errors
    }
    queueMicrotask(() => {
      setSavedItemIds([]);
    });
  }, [isDemoMode, savedStorageKey]);

  useEffect(() => {
    const bump = () => {
      setNowMs(Date.now());
      setMaterialsTick((v) => v + 1);
    };
    queueMicrotask(() => setNowMs(Date.now()));
    if (typeof window !== "undefined") {
      const sp = new URLSearchParams(window.location.search);
      const courseParam = sp.get("course");
      if (courseParam && courseParam.trim()) {
        const cleanCourse = courseParam.trim();
        queueMicrotask(() => setSelectedCourse(cleanCourse));
      }
      if (sp.get("tab")?.toLowerCase() === "syllabus") {
        queueMicrotask(() => setViewTab("syllabus"));
      }
    }
    void adminService.hydrateFromSupabase().then((h) => {
      if (h) bump();
    });
    void materialsService.hydrateFromSupabase().then((h) => {
      if (h) bump();
    });
    void courseLessonsService.hydrateFromSupabase().then((rows) => {
      setLessons(rows);
    });
    const syncLessons = () => setLessons(courseLessonsService.getAllLessons());
    window.addEventListener(MATERIALS_UPDATED_EVENT, bump);
    window.addEventListener(COURSE_LESSONS_UPDATED_EVENT, syncLessons);
    window.addEventListener("unicampus:departments-updated", bump);
    window.addEventListener("storage", bump);
    return () => {
      window.removeEventListener(MATERIALS_UPDATED_EVENT, bump);
      window.removeEventListener(COURSE_LESSONS_UPDATED_EVENT, syncLessons);
      window.removeEventListener("unicampus:departments-updated", bump);
      window.removeEventListener("storage", bump);
    };
  }, []);

  const student = useMemo(() => {
    void materialsTick;
    return resolveStudentIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getPrograms(),
      adminService.getSubjects()
    );
  }, [currentUser, isDemoMode, materialsTick]);

  const enrolledSubjects = useMemo(() => {
    void materialsTick;
    const allSubjects = adminService.getSubjects();
    const departments = adminService.getDepartments();
    const deptSubjects = allSubjects.filter((s) => {
      if (student.departmentId && s.department_id === student.departmentId) return true;
      const d = departments.find((dept) => dept.id === s.department_id);
      return Boolean(
        student.departmentCode &&
          d &&
          d.code.toLowerCase() === student.departmentCode.toLowerCase()
      );
    });
    const semesters = adminService.getSemesters(student.departmentId || undefined);
    const semMap = new Map(semesters.map((s) => [s.id, s.name]));
    const termFiltered =
      currentUser?.semester_id || student.semester
        ? deptSubjects.filter((s) =>
            matchesSemesterLoose(
              s.semester_id,
              semMap.get(s.semester_id),
              currentUser?.semester_id ?? undefined,
              student.semester
            )
          )
        : [];
    return termFiltered.length > 0 ? termFiltered : deptSubjects;
  }, [
    currentUser?.semester_id,
    materialsTick,
    student.departmentCode,
    student.departmentId,
    student.semester,
  ]);

  const activeGroups = useMemo(() => {
    void materialsTick;
    return materialsService.getStudentCourseGroups({
      isDemoMode,
      departmentId: student.departmentId,
      departmentCode: student.departmentCode,
      enrolledSubjects: enrolledSubjects.map((s) => ({
        code: s.code,
        title: s.title,
      })),
    });
  }, [
    enrolledSubjects,
    isDemoMode,
    materialsTick,
    student.departmentCode,
    student.departmentId,
  ]);

  const syllabusFilesByCourse = useMemo(() => {
    const map = new Map<string, MaterialItem[]>();
    for (const group of activeGroups) {
      const syll = group.items.filter(
        (i) => i.moduleTag?.toLowerCase() === "syllabus"
      );
      if (syll.length > 0) {
        map.set(group.courseCode.toUpperCase(), syll);
      }
    }
    return map;
  }, [activeGroups]);

  const courseFilterOptions = useMemo(() => {
    if (isDemoMode && activeGroups.length === 3) return COURSE_FILTER_OPTIONS;
    return [
      { id: "all", label: "All Courses" },
      ...activeGroups.map((g) => ({
        id: g.courseCode,
        label: g.courseCode,
      })),
    ];
  }, [activeGroups, isDemoMode]);

  // Keyboard shortcut listener: "/" to focus search
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      if (
        e.key === "/" &&
        !(e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement)
      ) {
        e.preventDefault();
        searchInputRef.current?.focus();
      }
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, []);

  const filteredGroups = useMemo(() => {
    const selectedNorm = selectedCourse.trim().toUpperCase();
    return activeGroups.map((group) => {
      if (selectedCourse !== "all" && group.courseCode.trim().toUpperCase() !== selectedNorm) {
        return null;
      }

      const matchingItems = group.items.filter((item) => {
        if (savedItemsOnly && !savedItemIds.includes(item.id)) {
          return false;
        }
        if (selectedType !== "all" && item.format !== selectedType) {
          return false;
        }
        if (searchQuery.trim()) {
          const q = searchQuery.toLowerCase().trim();
          return (
            item.title.toLowerCase().includes(q) ||
            item.instructor.toLowerCase().includes(q) ||
            item.moduleTag.toLowerCase().includes(q) ||
            item.courseCode.toLowerCase().includes(q)
          );
        }
        return true;
      });

      if (matchingItems.length === 0) return null;

      return {
        ...group,
        items: matchingItems,
      };
    }).filter(Boolean) as CourseGroup[];
  }, [activeGroups, selectedCourse, selectedType, searchQuery, savedItemsOnly, savedItemIds]);

  const statsProps = useMemo(() => {
    const allItems = activeGroups.flatMap((g) => g.items);
    const totalFiles = allItems.length;
    const courseCount = activeGroups.length;
    const totalDownloads = allItems.reduce((sum, i) => sum + (i.downloads || 0), 0);
    const totalMb = allItems.reduce((sum, i) => sum + parseFileSizeMb(i.fileSize), 0);
    const sevenDaysAgo = nowMs > 0 ? nowMs - 7 * 24 * 60 * 60 * 1000 : Number.POSITIVE_INFINITY;
    const recentUploadsCount = allItems.filter((i) => {
      const lower = i.uploadedAt.trim().toLowerCase();
      if (lower === "just now" || lower.includes("today") || lower.includes("h ago")) {
        return true;
      }
      const parsed = Date.parse(i.uploadedAt);
      return !Number.isNaN(parsed) && parsed >= sevenDaysAgo;
    }).length;
    const sortedByRecency = [...allItems].sort(
      (a, b) => parseMaterialTimestamp(b.uploadedAt) - parseMaterialTimestamp(a.uploadedAt)
    );
    const latestItem = sortedByRecency[0];
    return {
      totalFiles,
      courseCount,
      semesterLabel: student.semester,
      totalDownloads,
      totalSizeLabel: formatTotalSizeLabel(totalMb),
      recentUploadsCount,
      latestUploader: latestItem?.instructor ?? null,
      latestTimeLabel: latestItem?.uploadedAt ?? null,
      isDemoMode,
    };
  }, [activeGroups, isDemoMode, nowMs, student.semester]);

  const handleDownload = useCallback(
    async (item: MaterialItem) => {
      setDownloadingId(item.id);
      try {
        if (item.fileUrl) {
          const resolvedUrl = await resolveStorageAccessUrl(item.fileUrl);
          if (resolvedUrl) {
            materialsService.recordDownload(item.id);
            window.open(resolvedUrl, "_blank", "noopener,noreferrer");
            return;
          }
          setToast({
            open: true,
            tone: "danger",
            message: "Unable to resolve a download URL for this material.",
          });
          return;
        }

        if (!isDemoMode) {
          setToast({
            open: true,
            tone: "danger",
            message: "No downloadable file attachment is available for this material.",
          });
          return;
        }

        materialsService.recordDownload(item.id);
        const safeTitle = item.title.replace(/[/\\?%*:|"<>]/g, "_");
        const blob = new Blob(
          [
            `UniCampus Academic Material (Demo Summary)\nTitle: ${item.title}\nCourse: ${item.courseCode} - ${item.courseName}\nFormat: ${item.format}\nInstructor: ${item.instructor}\nDate: ${item.uploadedAt}\n`,
          ],
          { type: "text/plain;charset=utf-8" }
        );
        const objectUrl = URL.createObjectURL(blob);
        const a = document.createElement("a");
        a.href = objectUrl;
        a.download = `${safeTitle}_summary.txt`;
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        URL.revokeObjectURL(objectUrl);
      } finally {
        setTimeout(() => setDownloadingId(null), 800);
      }
    },
    [isDemoMode]
  );

  const handleDownloadAll = useCallback(
    (courseCode: string) => {
      const group = activeGroups.find((g) => g.courseCode === courseCode);
      const manifest = (group?.items || [])
        .map(
          (i, idx) =>
            `${idx + 1}. ${i.title} (${i.format} • ${i.fileSize}) · ${i.instructor}${
              i.fileUrl ? ` | ${i.fileUrl}` : ""
            }`
        )
        .join("\n");
      const blob = new Blob(
        [`UniCampus Course Resource Index (${courseCode})\n\n${manifest}\n`],
        { type: "text/plain;charset=utf-8" }
      );
      const objectUrl = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = objectUrl;
      a.download = `${courseCode}_Course_Resources_Index.txt`;
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
      URL.revokeObjectURL(objectUrl);
      setToast({
        open: true,
        tone: "success",
        message: `Exported resource index for ${courseCode}.`,
      });
    },
    [activeGroups]
  );

  const handleCopyLink = useCallback(async (item: MaterialItem) => {
    const resolvedUrl = item.fileUrl
      ? (await resolveStorageAccessUrl(item.fileUrl)) || item.fileUrl
      : `${window.location.origin}/materials?course=${encodeURIComponent(item.courseCode)}`;
    if (typeof navigator !== "undefined" && navigator.clipboard) {
      await navigator.clipboard.writeText(resolvedUrl).catch(() => {});
    }
    setCopiedId(item.id);
    setTimeout(() => {
      setCopiedId(null);
      setOpenMenuId(null);
    }, 800);
  }, []);

  const handleToggleSave = useCallback(
    (id: string) => {
      setSavedItemIds((prev) => {
        const next = prev.includes(id)
          ? prev.filter((i) => i !== id)
          : [...prev, id];
        try {
          localStorage.setItem(savedStorageKey, JSON.stringify(next));
        } catch {
          // ignore storage errors
        }
        return next;
      });
      setOpenMenuId(null);
    },
    [savedStorageKey]
  );

  const handleToggleMenu = useCallback((id: string) => {
    setOpenMenuId((prev) => (prev === id ? null : id));
  }, []);

  const handleSyncCloud = async () => {
    setIsSyncing(true);
    await materialsService.hydrateFromSupabase();
    setMaterialsTick((v) => v + 1);
    setIsSyncing(false);
    setSyncSuccess(true);
    setTimeout(() => setSyncSuccess(false), 2500);
  };

  return (
    <div className="w-full space-y-6 pb-16">
      <Toast
        open={toast.open}
        message={toast.message}
        tone={toast.tone}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />
      {/* 1. PAGE HEADER ROW */}
      <div className="w-full">
        <div className="flex flex-col md:flex-row md:items-end justify-between gap-4 pb-3 border-b border-line">
          <div className="flex flex-col gap-1.5 min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <span className="px-2.5 py-0.5 rounded-md bg-brand-soft text-brand border border-brand/25 text-xs font-sans font-semibold">
                ACADEMIC REPOSITORY
              </span>
              <span className="text-xs text-fg-muted">
                • {`${student.semester} • ${student.departmentName}`}
              </span>
            </div>
            <h1 className="text-2xl md:text-3xl font-semibold tracking-tight text-fg leading-tight">
              Course Materials &amp; Study Repository
            </h1>
            <p className="text-xs sm:text-sm text-fg-muted font-normal">
              Verified lecture slides, lab manuals, code repositories, and past exam archives.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-3 shrink-0">
            <button
              type="button"
              onClick={handleSyncCloud}
              className={`min-h-[44px] px-4 rounded-xl border text-xs font-semibold flex items-center gap-2 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                syncSuccess
                  ? "bg-success-light text-success border-success/30"
                  : "bg-surface hover:bg-surface-2 border-line text-fg"
              }`}
            >
              <RefreshCw
                className={`w-4 h-4 ${
                  isSyncing
                    ? "animate-spin text-brand"
                    : syncSuccess
                    ? "text-success"
                    : "text-fg-muted"
                }`}
                aria-hidden="true"
              />
              <span>
                {isSyncing
                  ? "Syncing..."
                  : syncSuccess
                  ? "Hub Synchronized"
                  : "Sync Cloud Hub"}
              </span>
            </button>

            <button
              type="button"
              onClick={() => setSavedItemsOnly(!savedItemsOnly)}
              className={`min-h-[44px] px-4 rounded-xl border text-xs font-semibold flex items-center gap-2 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                savedItemsOnly
                  ? "bg-brand text-on-brand border-brand"
                  : "bg-surface hover:bg-surface-2 border-line text-fg"
              }`}
            >
              <Bookmark className="w-4 h-4" aria-hidden="true" />
              <span className="tabular-nums">
                Saved Items ({savedItemIds.length})
              </span>
            </button>
          </div>
        </div>
      </div>

      {/* 1.5 MODE SWITCHER */}
      <Tabs
        tabs={[
          { id: "syllabus", label: "Syllabus & Lesson Plan" },
          { id: "files", label: "Files & Resources" },
        ]}
        value={viewTab}
        onChange={(v) => setViewTab(v as "syllabus" | "files")}
        layoutId="student-materials-mode-tabs"
        size="md"
        ariaLabel="Switch between syllabus lesson plan and course files"
      />

      {/* 2. FILTER & SEARCH TOOLBAR */}
      <div className="w-full">
        <section className="p-4 rounded-2xl bg-surface border border-line flex flex-col lg:flex-row items-stretch lg:items-center justify-between gap-4">
          <div className="relative w-full lg:max-w-[380px] min-w-0">
            <Search
              className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
              aria-hidden="true"
            />
            <input
              ref={searchInputRef}
              type="text"
              aria-label="Filter materials by topic, filename, or instructor"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Filter by topic, filename, or instructor..."
              className="w-full min-h-[44px] pl-10 pr-10 rounded-xl bg-surface-2 border border-line text-xs sm:text-sm text-fg placeholder:text-fg-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand focus-visible:border-brand transition-colors"
            />
            {searchQuery ? (
              <button
                type="button"
                aria-label="Clear search"
                onClick={() => setSearchQuery("")}
                className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1 text-fg-muted hover:text-fg rounded-md cursor-pointer"
              >
                <X className="w-3.5 h-3.5" aria-hidden="true" />
              </button>
            ) : (
              <kbd className="absolute right-3 top-1/2 -translate-y-1/2 px-1.5 py-0.5 rounded bg-surface border border-line text-xs font-mono text-fg-muted pointer-events-none">
                /
              </kbd>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2.5 min-w-0">
            <Tabs
              tabs={courseFilterOptions.map((opt) => ({ id: opt.id, label: opt.label }))}
              value={selectedCourse}
              onChange={setSelectedCourse}
              layoutId="materials-course-tabs"
              size="md"
              ariaLabel="Filter materials by course"
            />

            <Select
              ariaLabel="Filter by material type"
              value={selectedType}
              onChange={setSelectedType}
              options={TYPE_FILTER_OPTIONS.map((t) => ({ value: t.id, label: t.label }))}
              size="lg"
              variant="surface2"
              menuAlign="right"
              className="w-44 shrink-0"
            />
          </div>
        </section>
      </div>

      {/* 3. CONTENT */}
      {viewTab === "syllabus" ? (
        <StudentSyllabusView
          subjects={enrolledSubjects}
          lessons={lessons}
          syllabusFilesByCourse={syllabusFilesByCourse}
          selectedCourse={selectedCourse}
          studentSection={student.sectionName}
          departmentId={student.departmentId}
          gradingScale={student.gradingScale}
          religion={currentUser?.religion}
          onDownloadFile={handleDownload}
        />
      ) : (
        <>
      {/* 3. STORAGE & QUICK STATS BENTO STRIP */}
      <MaterialsStatsStrip {...statsProps} />

      {/* 4. GROUPED RESOURCE REPOSITORY PANELS */}
      {filteredGroups.length === 0 ? (
        <div className="w-full">
          <div className="p-12 rounded-2xl bg-surface border border-line text-center space-y-3">
            <BookOpen className="w-12 h-12 text-fg-subtle mx-auto" aria-hidden="true" />
            <h3 className="text-base font-semibold text-fg">
              No course resources match your filter criteria
            </h3>
            <p className="text-xs text-fg-muted max-w-sm mx-auto">
              Try searching with different keywords or reset your course filter pills.
            </p>
            <button
              type="button"
              onClick={() => {
                setSearchQuery("");
                setSelectedCourse("all");
                setSelectedType("all");
                setSavedItemsOnly(false);
              }}
              className="min-h-[44px] px-4 py-2 rounded-xl bg-brand text-on-brand text-xs font-semibold hover:bg-brand-hover transition-colors cursor-pointer"
            >
              Reset Filters
            </button>
          </div>
        </div>
      ) : (
        <div className="w-full space-y-6">
          {filteredGroups.map((group) => (
            <CourseResourceGroup
              key={group.courseCode}
              group={group}
              savedItemIds={savedItemIds}
              downloadingId={downloadingId}
              copiedId={copiedId}
              openMenuId={openMenuId}
              onDownloadAll={handleDownloadAll}
              onPreview={setPreviewItem}
              onDownload={handleDownload}
              onToggleMenu={handleToggleMenu}
              onToggleSave={handleToggleSave}
              onCopyLink={handleCopyLink}
            />
          ))}
        </div>
      )}
        </>
      )}

      {/* 5. MODAL: IN-BROWSER DOCUMENT PREVIEW */}
      <MaterialPreviewModal
        previewItem={previewItem}
        onClose={() => setPreviewItem(null)}
        onDownload={handleDownload}
      />
    </div>
  );
}
