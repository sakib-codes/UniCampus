"use client";

import React, { useCallback, useEffect, useMemo, useState } from "react";
import {
  BookOpen,
  Calendar,
  CheckCircle2,
  Clock,
  Pencil,
  Plus,
  Trash2,
} from "lucide-react";
import {
  Badge,
  Button,
  EmptyState,
  Modal,
  Select,
} from "@/components/ui";
import { adminService } from "@/lib/services/adminService";
import {
  COURSE_LESSONS_UPDATED_EVENT,
  courseLessonsService,
  getNextDateForWeekday,
  nextLessonStatus,
} from "@/lib/services/courseLessonsService";
import { normalizeCourseCode } from "@/components/advising/advisingData";
import type { ClassRoutine, Profile } from "@/types/admin";
import type {
  CourseLessonStatus,
  SyncCourseLesson,
} from "@/lib/supabase/syncBridge";

const DAY_LABELS = [
  "Sunday",
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
];

const STATUS_META: Record<
  CourseLessonStatus,
  { label: string; variant: "neutral" | "warning" | "success" }
> = {
  planned: { label: "Planned", variant: "neutral" },
  in_progress: { label: "In Progress", variant: "warning" },
  completed: { label: "Completed", variant: "success" },
};

interface AssignedSlotPair {
  key: string;
  courseCode: string;
  courseTitle: string;
  section: string;
  semesterName: string | null;
  routines: ClassRoutine[];
}

function normalizeSectionLabel(raw?: string | null): string {
  const clean = (raw || "").trim();
  if (!clean) return "Section A";
  return clean.toLowerCase().startsWith("sec") ? clean : `Section ${clean}`;
}

export function TeacherLessonPlanner({
  currentUser,
  facultyId,
  facultyName,
  departmentId,
  isDemoMode,
  isMaintenanceLocked,
  onNotify,
}: {
  currentUser: Profile | null;
  facultyId: string;
  facultyName: string;
  departmentId: string | null;
  isDemoMode: boolean;
  isMaintenanceLocked: boolean;
  onNotify: (msg: string, tone: "success" | "error") => void;
}) {
  const [lessons, setLessons] = useState<SyncCourseLesson[]>(() =>
    courseLessonsService.getAllLessons()
  );
  const [metaTick, setMetaTick] = useState(0);
  const [selectedPairKey, setSelectedPairKey] = useState<string>("all");
  const [modalOpen, setModalOpen] = useState(false);
  const [editingLesson, setEditingLesson] = useState<SyncCourseLesson | null>(null);
  const [saving, setSaving] = useState(false);

  // Form state
  const [formPairKey, setFormPairKey] = useState("");
  const [formRoutineId, setFormRoutineId] = useState("");
  const [formLessonNumber, setFormLessonNumber] = useState("1");
  const [formDayOfWeek, setFormDayOfWeek] = useState<string>("");
  const [formScheduledDate, setFormScheduledDate] = useState("");
  const [formModuleTitle, setFormModuleTitle] = useState("");
  const [formTopics, setFormTopics] = useState("");
  const [formHomework, setFormHomework] = useState("");
  const [formStatus, setFormStatus] = useState<CourseLessonStatus>("planned");

  useEffect(() => {
    void courseLessonsService
      .hydrateFromSupabase({
        departmentId: departmentId || undefined,
      })
      .then((rows) => setLessons(rows));

    const syncLessons = () => setLessons(courseLessonsService.getAllLessons());
    const syncMeta = () => setMetaTick((v) => v + 1);
    window.addEventListener(COURSE_LESSONS_UPDATED_EVENT, syncLessons);
    window.addEventListener("unicampus:routines-updated", syncMeta);
    window.addEventListener("unicampus:departments-updated", syncMeta);
    return () => {
      window.removeEventListener(COURSE_LESSONS_UPDATED_EVENT, syncLessons);
      window.removeEventListener("unicampus:routines-updated", syncMeta);
      window.removeEventListener("unicampus:departments-updated", syncMeta);
    };
  }, [departmentId]);

  const assignedPairs = useMemo<AssignedSlotPair[]>(() => {
    void metaTick;
    const allRoutines = adminService.getRoutines();
    const allSubjects = adminService.getSubjects(departmentId || undefined);
    const nameLower = facultyName.trim().toLowerCase();

    const map = new Map<string, AssignedSlotPair>();
    const myRoutines = allRoutines.filter((r) => {
      if (facultyId && r.teacher_id === facultyId) return true;
      if (nameLower && r.teacher_name?.trim().toLowerCase() === nameLower) {
        return true;
      }
      return false;
    });

    for (const r of myRoutines) {
      const code = r.subject_code.trim().toUpperCase();
      const sec = normalizeSectionLabel(r.section);
      const key = `${normalizeCourseCode(code) || code}::${sec.toLowerCase()}`;
      const existing = map.get(key);
      if (existing) {
        existing.routines.push(r);
      } else {
        map.set(key, {
          key,
          courseCode: code,
          courseTitle: r.subject_title || code,
          section: sec,
          semesterName: r.semester_name || null,
          routines: [r],
        });
      }
    }

    const mySubjects = allSubjects.filter(
      (s) =>
        (facultyId && s.assigned_teacher_id === facultyId) ||
        (nameLower && s.assigned_teacher_name?.trim().toLowerCase() === nameLower)
    );
    const fallbackPool = mySubjects.length > 0 ? mySubjects : myRoutines.length === 0 ? allSubjects : [];
    for (const s of fallbackPool) {
      const code = s.code.trim().toUpperCase();
      const key = `${normalizeCourseCode(code) || code}::section a`;
      if (!map.has(key)) {
        map.set(key, {
          key,
          courseCode: code,
          courseTitle: s.title || code,
          section: "Section A",
          semesterName: null,
          routines: [],
        });
      }
    }

    return Array.from(map.values()).sort((a, b) =>
      `${a.courseCode} ${a.section}`.localeCompare(`${b.courseCode} ${b.section}`)
    );
  }, [departmentId, facultyId, facultyName, metaTick]);

  const activeFormPair = useMemo(
    () => assignedPairs.find((p) => p.key === formPairKey) || assignedPairs[0] || null,
    [assignedPairs, formPairKey]
  );

  const activeUserId = currentUser?.id || "";

  const visibleLessons = useMemo(() => {
    const pairFilter = assignedPairs.find((p) => p.key === selectedPairKey) || null;
    const assignedCodes = new Set(
      assignedPairs.map((p) => normalizeCourseCode(p.courseCode) || p.courseCode)
    );
    return lessons.filter((l) => {
      const lCode = normalizeCourseCode(l.courseCode) || l.courseCode;
      if (pairFilter) {
        const pCode = normalizeCourseCode(pairFilter.courseCode) || pairFilter.courseCode;
        return (
          lCode === pCode &&
          normalizeSectionLabel(l.section).toLowerCase() ===
            pairFilter.section.toLowerCase()
        );
      }
      if (activeUserId && l.teacherId === activeUserId) return true;
      return assignedCodes.has(lCode);
    });
  }, [activeUserId, assignedPairs, lessons, selectedPairKey]);

  const openCreateModal = useCallback(() => {
    const initialPair =
      assignedPairs.find((p) => p.key === selectedPairKey) || assignedPairs[0] || null;
    const nextNum =
      visibleLessons.reduce((max, l) => Math.max(max, l.lessonNumber), 0) + 1;
    const firstRoutine = initialPair?.routines[0] || null;
    setEditingLesson(null);
    setFormPairKey(initialPair?.key || "");
    setFormRoutineId(firstRoutine?.id || "");
    setFormLessonNumber(String(nextNum));
    setFormDayOfWeek(firstRoutine ? String(firstRoutine.day_of_week) : "");
    setFormScheduledDate(
      firstRoutine ? getNextDateForWeekday(firstRoutine.day_of_week) : ""
    );
    setFormModuleTitle("");
    setFormTopics("");
    setFormHomework("");
    setFormStatus("planned");
    setModalOpen(true);
  }, [assignedPairs, selectedPairKey, visibleLessons]);

  const openEditModal = useCallback(
    (lesson: SyncCourseLesson) => {
      const codeNorm = normalizeCourseCode(lesson.courseCode) || lesson.courseCode;
      const matchedPair = assignedPairs.find(
        (p) =>
          (normalizeCourseCode(p.courseCode) || p.courseCode) === codeNorm &&
          p.section.toLowerCase() === normalizeSectionLabel(lesson.section).toLowerCase()
      );
      setEditingLesson(lesson);
      setFormPairKey(matchedPair?.key || assignedPairs[0]?.key || "");
      setFormRoutineId(lesson.routineId || "");
      setFormLessonNumber(String(lesson.lessonNumber));
      setFormDayOfWeek(lesson.dayOfWeek != null ? String(lesson.dayOfWeek) : "");
      setFormScheduledDate(lesson.scheduledDate || "");
      setFormModuleTitle(lesson.moduleTitle);
      setFormTopics(lesson.topics);
      setFormHomework(lesson.homeworkOrNotes || "");
      setFormStatus(lesson.status);
      setModalOpen(true);
    },
    [assignedPairs]
  );

  const handleSelectRoutineSlot = (routine: ClassRoutine) => {
    setFormRoutineId(routine.id);
    setFormDayOfWeek(String(routine.day_of_week));
    setFormScheduledDate(getNextDateForWeekday(routine.day_of_week));
  };

  const handleSave = async (e: React.FormEvent) => {
    e.preventDefault();
    if (isMaintenanceLocked || !activeFormPair || !formModuleTitle.trim()) return;
    setSaving(true);
    const parsedNum = Math.max(1, parseInt(formLessonNumber, 10) || 1);
    const parsedDow = formDayOfWeek !== "" ? parseInt(formDayOfWeek, 10) : null;

    const res = await courseLessonsService.saveLesson(
      {
        id: editingLesson?.id,
        departmentId,
        semesterName: activeFormPair.semesterName,
        courseCode: activeFormPair.courseCode,
        courseTitle: activeFormPair.courseTitle,
        section: activeFormPair.section,
        teacherId: currentUser?.id || facultyId || null,
        teacherName: facultyName,
        routineId: formRoutineId || null,
        lessonNumber: parsedNum,
        dayOfWeek: parsedDow != null && Number.isFinite(parsedDow) ? parsedDow : null,
        scheduledDate: formScheduledDate.trim() || null,
        moduleTitle: formModuleTitle.trim(),
        topics: formTopics.trim(),
        homeworkOrNotes: formHomework.trim() || null,
        status: formStatus,
      },
      isDemoMode
    );
    setSaving(false);
    setModalOpen(false);
    setLessons(courseLessonsService.getAllLessons());
    if (res.syncedRemote || isDemoMode) {
      onNotify(
        editingLesson
          ? `Updated Lesson ${parsedNum} for ${activeFormPair.courseCode} (${activeFormPair.section}).`
          : `Added Lesson ${parsedNum} to ${activeFormPair.courseCode} (${activeFormPair.section}).`,
        "success"
      );
    } else {
      onNotify(
        `Saved locally. Deploy course_lessons migration to sync remotely.`,
        "success"
      );
    }
  };

  const handleCycleStatus = async (lesson: SyncCourseLesson) => {
    if (isMaintenanceLocked) return;
    const nextStatus = nextLessonStatus(lesson.status);
    await courseLessonsService.saveLesson(
      { ...lesson, status: nextStatus },
      isDemoMode
    );
    setLessons(courseLessonsService.getAllLessons());
    onNotify(
      `Marked Lesson ${lesson.lessonNumber} as ${STATUS_META[nextStatus].label}.`,
      "success"
    );
  };

  const handleDelete = async (lesson: SyncCourseLesson) => {
    if (isMaintenanceLocked) return;
    await courseLessonsService.deleteLesson(lesson.id, isDemoMode);
    setLessons(courseLessonsService.getAllLessons());
    onNotify(`Removed Lesson ${lesson.lessonNumber}.`, "success");
  };

  const filterOptions = [
    { value: "all", label: "All Assigned Courses & Sections" },
    ...assignedPairs.map((p) => ({
      value: p.key,
      label: `${p.courseCode} • ${p.section} (${p.courseTitle})`,
    })),
  ];

  return (
    <div className="space-y-4">
      <div className="rounded-2xl bg-surface border border-line p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div className="w-full sm:max-w-[380px] min-w-0">
          <Select
            ariaLabel="Filter syllabus by course and section"
            value={selectedPairKey}
            onChange={setSelectedPairKey}
            options={filterOptions}
            size="md"
            variant="surface2"
          />
        </div>
        <Button
          type="button"
          variant="primary"
          size="md"
          disabled={isMaintenanceLocked || assignedPairs.length === 0}
          onClick={openCreateModal}
          leftIcon={<Plus className="w-4 h-4" />}
        >
          Add Lesson / Module
        </Button>
      </div>

      {visibleLessons.length === 0 ? (
        <div className="rounded-2xl bg-surface border border-line p-8">
          <EmptyState
            icon={<BookOpen className="w-6 h-6" />}
            title="No syllabus lessons added yet"
            description="Add day-wise or routine-wise modules and topics so your assigned section students can view their course syllabus automatically."
            action={
              assignedPairs.length > 0 ? (
                <Button
                  type="button"
                  variant="primary"
                  size="md"
                  onClick={openCreateModal}
                  leftIcon={<Plus className="w-4 h-4" />}
                >
                  Create First Lesson
                </Button>
              ) : undefined
            }
          />
        </div>
      ) : (
        <div className="space-y-3">
          {visibleLessons.map((lesson) => {
            const meta = STATUS_META[lesson.status];
            return (
              <div
                key={lesson.id}
                className="rounded-2xl bg-surface border border-line p-5 flex flex-col md:flex-row md:items-start justify-between gap-4"
              >
                <div className="min-w-0 space-y-2 flex-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-mono text-xs font-semibold text-brand bg-brand-soft px-2.5 py-0.5 rounded-md">
                      {lesson.courseCode} · {lesson.section}
                    </span>
                    <Badge variant="neutral">Lesson {lesson.lessonNumber}</Badge>
                    <Badge variant={meta.variant}>{meta.label}</Badge>
                    {lesson.dayOfWeek != null && (
                      <span className="inline-flex items-center gap-1 text-xs text-fg-muted">
                        <Clock className="w-3.5 h-3.5" aria-hidden="true" />
                        <span>{DAY_LABELS[lesson.dayOfWeek]}</span>
                      </span>
                    )}
                    {lesson.scheduledDate && (
                      <span className="inline-flex items-center gap-1 text-xs text-fg-muted tabular-nums">
                        <Calendar className="w-3.5 h-3.5" aria-hidden="true" />
                        <span>{lesson.scheduledDate}</span>
                      </span>
                    )}
                  </div>
                  <h3 className="text-[15px] font-semibold text-fg leading-snug">
                    {lesson.moduleTitle}
                  </h3>
                  {lesson.topics && (
                    <p className="text-xs text-fg-muted leading-relaxed whitespace-pre-line">
                      {lesson.topics}
                    </p>
                  )}
                  {lesson.homeworkOrNotes && (
                    <p className="text-xs text-fg-muted bg-surface-2 border border-line rounded-xl px-3 py-2">
                      <span className="font-semibold text-fg">Notes / Reading: </span>
                      {lesson.homeworkOrNotes}
                    </p>
                  )}
                </div>

                <div className="flex items-center gap-1.5 shrink-0">
                  <button
                    type="button"
                    disabled={isMaintenanceLocked}
                    onClick={() => void handleCycleStatus(lesson)}
                    title="Cycle status (Planned → In Progress → Completed)"
                    aria-label="Cycle lesson status"
                    className="min-w-[44px] min-h-[44px] px-3 rounded-xl bg-surface-2 hover:bg-brand-soft hover:text-brand border border-line inline-flex items-center gap-1.5 text-xs font-medium text-fg transition-colors cursor-pointer disabled:opacity-40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <CheckCircle2 className="w-4 h-4 shrink-0" aria-hidden="true" />
                    <span className="hidden sm:inline">Status</span>
                  </button>
                  <button
                    type="button"
                    disabled={isMaintenanceLocked}
                    onClick={() => openEditModal(lesson)}
                    aria-label={`Edit lesson ${lesson.lessonNumber}`}
                    className="min-w-[44px] min-h-[44px] rounded-xl text-fg-muted hover:text-brand hover:bg-surface-2 inline-flex items-center justify-center transition-colors cursor-pointer disabled:opacity-40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <Pencil className="w-4 h-4" aria-hidden="true" />
                  </button>
                  <button
                    type="button"
                    disabled={isMaintenanceLocked}
                    onClick={() => void handleDelete(lesson)}
                    aria-label={`Delete lesson ${lesson.lessonNumber}`}
                    className="min-w-[44px] min-h-[44px] rounded-xl text-fg-muted hover:text-danger hover:bg-danger-light inline-flex items-center justify-center transition-colors cursor-pointer disabled:opacity-40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <Trash2 className="w-4 h-4" aria-hidden="true" />
                  </button>
                </div>
              </div>
            );
          })}
        </div>
      )}

      <Modal
        open={modalOpen}
        onClose={() => !saving && setModalOpen(false)}
        title={editingLesson ? "Edit Syllabus Lesson" : "Add Syllabus Lesson / Module"}
        description="Plan day-wise or routine-wise topics for students in your assigned section."
        size="md"
      >
        <form onSubmit={(e) => void handleSave(e)} className="space-y-4">
          <div className="space-y-1.5">
            <label htmlFor="lesson-pair-select" className="block text-xs font-semibold text-fg">
              Course &amp; Section
            </label>
            <Select
              id="lesson-pair-select"
              ariaLabel="Select course and section"
              value={formPairKey}
              onChange={(v) => {
                setFormPairKey(v);
                setFormRoutineId("");
              }}
              options={assignedPairs.map((p) => ({
                value: p.key,
                label: `${p.courseCode} • ${p.section} (${p.courseTitle})`,
              }))}
              size="md"
              variant="surface2"
            />
          </div>

          {activeFormPair && activeFormPair.routines.length > 0 && (
            <div className="space-y-1.5">
              <span className="block text-xs font-semibold text-fg">
                Quick-pick Routine Slot
              </span>
              <div className="flex flex-wrap gap-2">
                {activeFormPair.routines.map((r) => {
                  const selected = formRoutineId === r.id;
                  return (
                    <button
                      key={r.id}
                      type="button"
                      onClick={() => handleSelectRoutineSlot(r)}
                      className={`min-h-[38px] px-3 rounded-xl text-xs font-medium border transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                        selected
                          ? "bg-brand text-on-brand border-brand"
                          : "bg-surface-2 text-fg border-line hover:border-brand/50"
                      }`}
                    >
                      {DAY_LABELS[r.day_of_week]} · {r.start_time}
                    </button>
                  );
                })}
              </div>
            </div>
          )}

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="space-y-1.5">
              <label htmlFor="lesson-number" className="block text-xs font-semibold text-fg">
                Lesson #
              </label>
              <input
                id="lesson-number"
                type="number"
                min={1}
                required
                value={formLessonNumber}
                onChange={(e) => setFormLessonNumber(e.target.value)}
                className="w-full min-h-[44px] px-3 rounded-xl bg-surface-2 border border-line text-xs text-fg tabular-nums focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              />
            </div>

            <div className="space-y-1.5">
              <label htmlFor="lesson-dow" className="block text-xs font-semibold text-fg">
                Day of Week
              </label>
              <Select
                id="lesson-dow"
                ariaLabel="Select day of week"
                value={formDayOfWeek}
                onChange={(v) => {
                  setFormDayOfWeek(v);
                  if (v !== "") {
                    setFormScheduledDate(getNextDateForWeekday(parseInt(v, 10)));
                  }
                }}
                options={[
                  { value: "", label: "Flexible" },
                  ...DAY_LABELS.map((label, idx) => ({
                    value: String(idx),
                    label,
                  })),
                ]}
                size="md"
                variant="surface2"
              />
            </div>

            <div className="space-y-1.5">
              <label htmlFor="lesson-date" className="block text-xs font-semibold text-fg">
                Target Date
              </label>
              <input
                id="lesson-date"
                type="date"
                value={formScheduledDate}
                onChange={(e) => setFormScheduledDate(e.target.value)}
                className="w-full min-h-[44px] px-3 rounded-xl bg-surface-2 border border-line text-xs text-fg tabular-nums focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              />
            </div>
          </div>

          <div className="space-y-1.5">
            <label htmlFor="lesson-module-title" className="block text-xs font-semibold text-fg">
              Module / Lesson Title
            </label>
            <input
              id="lesson-module-title"
              type="text"
              required
              value={formModuleTitle}
              onChange={(e) => setFormModuleTitle(e.target.value)}
              placeholder="e.g. Chapter 2: Relational Algebra & Normalization"
              className="w-full min-h-[44px] px-3 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
          </div>

          <div className="space-y-1.5">
            <label htmlFor="lesson-topics" className="block text-xs font-semibold text-fg">
              Topics to Cover
            </label>
            <textarea
              id="lesson-topics"
              rows={3}
              value={formTopics}
              onChange={(e) => setFormTopics(e.target.value)}
              placeholder="Bullet points or summary of concepts covered in this class..."
              className="w-full px-3 py-2.5 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1.5">
              <label htmlFor="lesson-homework" className="block text-xs font-semibold text-fg">
                Homework / Reading (Optional)
              </label>
              <input
                id="lesson-homework"
                type="text"
                value={formHomework}
                onChange={(e) => setFormHomework(e.target.value)}
                placeholder="e.g. Exercises 2.1 – 2.5"
                className="w-full min-h-[44px] px-3 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              />
            </div>

            <div className="space-y-1.5">
              <label htmlFor="lesson-status" className="block text-xs font-semibold text-fg">
                Status
              </label>
              <Select
                id="lesson-status"
                ariaLabel="Select lesson status"
                value={formStatus}
                onChange={(v) => setFormStatus(v as CourseLessonStatus)}
                options={[
                  { value: "planned", label: "Planned" },
                  { value: "in_progress", label: "In Progress" },
                  { value: "completed", label: "Completed" },
                ]}
                size="md"
                variant="surface2"
              />
            </div>
          </div>

          <div className="flex justify-end gap-2 pt-2">
            <Button
              type="button"
              variant="secondary"
              onClick={() => setModalOpen(false)}
            >
              Cancel
            </Button>
            <Button type="submit" variant="primary" disabled={saving}>
              {saving ? "Saving..." : editingLesson ? "Save Changes" : "Add Lesson"}
            </Button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
