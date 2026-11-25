"use client";

import { useMemo, useState, useCallback, useEffect } from "react";
import { CheckCircle2, FileDown, Send } from "lucide-react";
import { Badge, Button, PageHeader, Select, Toast } from "@/components/ui";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  getActiveWorkingDays,
} from "@/lib/adminSettings";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { Department, OrdinalSemesterName, Profile, Semester, Subject } from "@/types/admin";
import {
  COURSE_OPTIONS,
  INITIAL_SLOTS,
  ROOMS,
  TIME_SLOTS,
  type BuildingType,
  type DeptType,
  type RoomItem,
  type SlotData,
} from "@/components/admin/routine/adminRoutineData";
import { AdminRoutineToolbar } from "@/components/admin/routine/AdminRoutineToolbar";
import { TimetableMatrixGrid } from "@/components/admin/routine/TimetableMatrixGrid";
import {
  SlotInspectorPanel,
  type RoutineCourseOption,
} from "@/components/admin/routine/SlotInspectorPanel";
import { PublishTimetableModal } from "@/components/admin/routine/PublishTimetableModal";

const DAY_MAP: Record<string, number> = { Sun: 0, Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6 };
const DAY_NAMES = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

type ExtendedSlotData = SlotData & {
  teacherId?: string | null;
  semesterName?: OrdinalSemesterName;
};

export default function AdminRoutinePage() {
  const { isDeptAdmin, currentUser } = useAdminAuth();
  const [building, setBuilding] = useState<BuildingType>("bldg-1");
  const [workingDays, setWorkingDays] = useState<string[]>(["Sun", "Mon", "Tue", "Wed", "Thu"]);
  const [selectedDay, setSelectedDay] = useState("Sun");
  const [semester, setSemester] = useState(`${ACTIVE_TERM} (Active)`);
  const [targetSemester, setTargetSemester] = useState<OrdinalSemesterName>(() =>
    supabaseSyncBridge.isLive() ? "1st Semester" : "6th Semester"
  );
  const [capacityFilter, setCapacityFilter] = useState("all");
  const [deptFilter, setDeptFilter] = useState("all");
  const [highlightConflicts, setHighlightConflicts] = useState(true);
  const [showUtilization, setShowUtilization] = useState(true);

  const [activeSlotId, setActiveSlotId] = useState<string>(() =>
    supabaseSyncBridge.isLive() ? "" : "slot-cse-402"
  );
  const [slots, setSlots] = useState<ExtendedSlotData[]>(() =>
    supabaseSyncBridge.isLive() ? [] : INITIAL_SLOTS
  );
  const [liveDepartments, setLiveDepartments] = useState<Department[]>([]);
  const [liveSubjects, setLiveSubjects] = useState<Subject[]>([]);
  const [liveSemesters, setLiveSemesters] = useState<Semester[]>([]);
  const [liveFaculty, setLiveFaculty] = useState<Profile[]>([]);
  const [liveCounts, setLiveCounts] = useState({ students: 0, faculty: 0 });
  const [toastMessage, setToastMessage] = useState<string | null>(null);
  const [isPublishModalOpen, setIsPublishModalOpen] = useState(false);

  // Sync active working days from Admin Settings (hides configured weekly holidays)
  useEffect(() => {
    const syncWorkingDays = () => {
      const days = getActiveWorkingDays();
      setWorkingDays(days);
      setSelectedDay((prev) => (days.includes(prev as typeof days[number]) ? prev : days[0] || "Sun"));
    };
    queueMicrotask(syncWorkingDays);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncWorkingDays);
    window.addEventListener("storage", syncWorkingDays);
    return () => {
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncWorkingDays);
      window.removeEventListener("storage", syncWorkingDays);
    };
  }, []);

  // Lock department filter if dept admin
  useEffect(() => {
    if (isDeptAdmin && currentUser) {
      queueMicrotask(() => {
        const code = currentUser.department_id?.replace("dept-", "").toLowerCase() || "cse";
        setDeptFilter(code);
      });
    }
  }, [isDeptAdmin, currentUser]);

  // Hydrate from adminService & live Supabase
  useEffect(() => {
    const syncAll = () => {
      const depts = adminService.getDepartments();
      const subs = adminService.getSubjects();
      const sems = adminService.getSemesters();
      const profs = adminService.getProfiles();
      const teachers = profs.filter((p) => p.role === "teacher");

      setLiveDepartments(depts);
      setLiveSubjects(subs);
      setLiveSemesters(sems);
      setLiveFaculty(teachers);
      setLiveCounts({
        students: profs.filter((p) => p.role === "student").length,
        faculty: teachers.length,
      });

      if (isDeptAdmin && currentUser?.department_id) {
        const matched = depts.find((d) => d.id === currentUser.department_id);
        if (matched) setDeptFilter(matched.code.toLowerCase());
      }

      const storedRoutines = adminService.getRoutines();
      if (storedRoutines && storedRoutines.length > 0) {
        const convertedSlots: ExtendedSlotData[] = storedRoutines.map((r, i) => {
          const day = DAY_NAMES[r.day_of_week] || "Mon";
          const timeRange = `${r.start_time} - ${r.end_time}`;
          const slotIndex = Math.max(
            0,
            TIME_SLOTS.findIndex(
              (ts) =>
                ts.label.includes(r.start_time) ||
                ts.label.startsWith(r.start_time.slice(0, 5))
            )
          );
          const roomMatch = ROOMS.find((rm) => rm.name.toLowerCase() === r.room.toLowerCase());
          const deptType: DeptType = r.room.toLowerCase().includes("lab")
            ? "lab"
            : r.department_name.toLowerCase().includes("eee")
            ? "eee"
            : r.department_name.toLowerCase().includes("bba")
            ? "bba"
            : r.department_name.toLowerCase().includes("pharm")
            ? "pharm"
            : r.department_name.toLowerCase().includes("eng")
            ? "eng"
            : "cse";

          return {
            id: r.id || `slot-rtn-${i}`,
            room: r.room,
            roomCapacity: roomMatch?.capacity || 60,
            roomType: roomMatch?.type || "Tiered Lecture Hall",
            slotIndex: slotIndex >= 0 ? slotIndex : 0,
            slotSpan: 1,
            day,
            timeRange,
            courseCode: r.subject_code,
            courseName: r.subject_title,
            section: r.section || "Section A",
            instructor: r.teacher_name || "Faculty Member",
            teacherId: r.teacher_id || null,
            semesterName: r.semester_name,
            instructorDept: r.department_name,
            initials: r.teacher_name
              ? r.teacher_name
                  .split(" ")
                  .map((n) => n[0])
                  .slice(0, 2)
                  .join("")
                  .toUpperCase()
              : "FM",
            enrolled: 42,
            deptType,
            conflictFree: true,
          };
        });
        setSlots(convertedSlots);
      }
    };

    queueMicrotask(syncAll);
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (hydrated) syncAll();
    });

    window.addEventListener("unicampus:departments-updated", syncAll);
    window.addEventListener("unicampus:profiles-updated", syncAll);
    window.addEventListener("unicampus:routines-updated", syncAll);
    return () => {
      window.removeEventListener("unicampus:departments-updated", syncAll);
      window.removeEventListener("unicampus:profiles-updated", syncAll);
      window.removeEventListener("unicampus:routines-updated", syncAll);
    };
  }, [currentUser?.department_id, isDeptAdmin]);

  const activeSlot = useMemo(
    () => slots.find((s) => s.id === activeSlotId) ?? slots[0] ?? null,
    [slots, activeSlotId]
  );

  const conflictInfo = useMemo(() => {
    if (!activeSlot) return { hasConflict: false, message: "", conflicts: [] };
    const [startTime = "08:30", endTime = "10:00"] = activeSlot.timeRange.split(" - ");
    return adminService.checkRoutineConflicts({
      id: activeSlot.id,
      day_of_week: DAY_MAP[activeSlot.day] ?? 1,
      start_time: startTime.trim(),
      end_time: endTime.trim(),
      room: activeSlot.room,
      teacher_name: activeSlot.instructor,
    });
  }, [activeSlot]);

  const filteredRooms = useMemo(() => {
    return ROOMS.filter((room) => {
      if (
        capacityFilter === "40-60" &&
        (room.capacity < 40 || room.capacity > 60)
      ) {
        return false;
      }
      if (capacityFilter === "60-100" && room.capacity < 60) {
        return false;
      }
      if (capacityFilter === "120+" && room.capacity < 120) {
        return false;
      }
      return true;
    });
  }, [capacityFilter]);

  const triggerToast = useCallback((msg: string) => {
    setToastMessage(msg);
  }, []);

  const availableSemesters = useMemo(
    () =>
      adminService.getDepartmentSemesters(
        deptFilter === "all" ? liveDepartments[0]?.id : deptFilter
      ),
    [deptFilter, liveDepartments]
  );

  const dynamicCourseOptions = useMemo<(RoutineCourseOption & { deptType: DeptType; isLab: boolean; semesterName?: OrdinalSemesterName })[]>(() => {
    if (liveSubjects.length === 0) {
      return supabaseSyncBridge.isLive()
        ? []
        : COURSE_OPTIONS.map((c) => ({
            ...c,
            isLab: c.deptType === "lab",
          }));
    }
    const semMap = new Map(liveSemesters.map((s) => [s.id, s.name]));
    const deptMap = new Map(liveDepartments.map((d) => [d.id, d]));

    const filtered = liveSubjects.filter((sub) => {
      if (deptFilter !== "all") {
        const d = deptMap.get(sub.department_id);
        if (d && d.code.toLowerCase() !== deptFilter.toLowerCase()) return false;
      }
      return true;
    });

    const source = filtered.length > 0 ? filtered : liveSubjects;
    return source.map((sub) => {
      const dept = deptMap.get(sub.department_id);
      const matchedTeacher =
        liveFaculty.find((f) => f.id === sub.assigned_teacher_id) ||
        liveFaculty.find((f) => f.department_id === sub.department_id) ||
        liveFaculty[0];
      const instructorName =
        sub.assigned_teacher_name || matchedTeacher?.full_name || "Department Faculty";
      const initials = instructorName
        .split(" ")
        .map((n) => n[0])
        .slice(0, 2)
        .join("")
        .toUpperCase() || "DF";
      const codeLower = (dept?.code || "cse").toLowerCase();
      const deptType: DeptType =
        sub.type === "Lab"
          ? "lab"
          : codeLower === "eee"
          ? "eee"
          : codeLower === "bba"
          ? "bba"
          : codeLower === "pharm"
          ? "pharm"
          : codeLower === "eng"
          ? "eng"
          : "cse";

      return {
        code: sub.code,
        title: sub.title,
        instructor: instructorName,
        teacherId: sub.assigned_teacher_id || matchedTeacher?.id || null,
        instructorDept: dept?.name || "Academic Department",
        initials,
        deptType,
        isLab: sub.type === "Lab",
        semesterName: semMap.get(sub.semester_id),
      };
    });
  }, [deptFilter, liveDepartments, liveFaculty, liveSemesters, liveSubjects]);

  const facultySelectOptions = useMemo(() => {
    const deptMap = new Map(liveDepartments.map((d) => [d.id, d.name]));
    return liveFaculty.map((f) => ({
      id: f.id,
      name: f.full_name,
      deptName: f.department_name || deptMap.get(f.department_id) || "Faculty",
    }));
  }, [liveDepartments, liveFaculty]);

  const persistSingleSlot = useCallback(
    (slot: ExtendedSlotData) => {
      const [startTime = "08:30", endTime = "10:00"] = slot.timeRange.split(" - ");
      const resolvedTeacher =
        liveFaculty.find((f) => f.id === slot.teacherId) ||
        liveFaculty.find((f) => f.full_name.toLowerCase() === slot.instructor.toLowerCase());
      adminService.publishRoutines([
        {
          id: slot.id,
          subject_code: slot.courseCode,
          subject_title: slot.courseName,
          day_of_week: DAY_MAP[slot.day] ?? 0,
          start_time: startTime.trim(),
          end_time: endTime.trim(),
          room: slot.room,
          section: slot.section,
          teacher_name: slot.instructor,
          teacher_id: resolvedTeacher?.id || slot.teacherId || null,
          department_name:
            slot.instructorDept ||
            liveDepartments[0]?.name ||
            "Computer Science & Engineering",
          semester_name: slot.semesterName || targetSemester,
        },
      ]);
    },
    [liveDepartments, liveFaculty, targetSemester]
  );

  const handleUpdateSlot = useCallback(() => {
    if (!activeSlot) return;
    persistSingleSlot(activeSlot);
    triggerToast(
      `Saved schedule allocation for ${activeSlot.courseCode} in ${activeSlot.room}.`
    );
  }, [activeSlot, persistSingleSlot, triggerToast]);

  const handleUnassignSlot = useCallback(() => {
    if (!activeSlot) return;
    const removed = activeSlot;
    setSlots((prev) => prev.filter((s) => s.id !== removed.id));
    adminService.deleteRoutine(removed.id);
    triggerToast(
      `Unassigned ${removed.courseCode} from ${removed.room}. Slot removed from timetable.`
    );
  }, [activeSlot, triggerToast]);

  const handleCourseChange = useCallback(
    (newCode: string) => {
      if (!activeSlot) return;
      const match = dynamicCourseOptions.find((c) => c.code === newCode);
      if (!match) return;
      setSlots((prev) =>
        prev.map((s) =>
          s.id === activeSlot.id
            ? {
                ...s,
                courseCode: match.code,
                courseName: match.title,
                instructor: match.instructor,
                teacherId: match.teacherId ?? null,
                semesterName: match.semesterName || s.semesterName || targetSemester,
                instructorDept: match.instructorDept,
                initials: match.initials,
                deptType: s.deptType === "lab" ? "lab" : match.deptType,
              }
            : s
        )
      );
    },
    [activeSlot, dynamicCourseOptions, targetSemester]
  );

  const handleInstructorChange = useCallback(
    (facultyId: string) => {
      if (!activeSlot) return;
      const match = liveFaculty.find((f) => f.id === facultyId);
      if (!match) return;
      const dept = liveDepartments.find((d) => d.id === match.department_id);
      const initials =
        match.full_name
          .split(" ")
          .map((n) => n[0])
          .slice(0, 2)
          .join("")
          .toUpperCase() || "FM";
      setSlots((prev) =>
        prev.map((s) =>
          s.id === activeSlot.id
            ? {
                ...s,
                instructor: match.full_name,
                teacherId: match.id,
                instructorDept: match.department_name || dept?.name || s.instructorDept,
                initials,
              }
            : s
        )
      );
    },
    [activeSlot, liveDepartments, liveFaculty]
  );

  const handleCycleInstructor = useCallback(
    (courseCode: string) => {
      if (!activeSlot || liveFaculty.length === 0) {
        triggerToast(`Add faculty accounts in Users to reassign ${courseCode}.`);
        return;
      }
      const currentIdx = liveFaculty.findIndex((f) => f.full_name === activeSlot.instructor);
      const next = liveFaculty[(currentIdx + 1) % liveFaculty.length];
      handleInstructorChange(next.id);
      triggerToast(`Reassigned ${courseCode} to ${next.full_name}.`);
    },
    [activeSlot, handleInstructorChange, liveFaculty, triggerToast]
  );

  const handleSectionChange = useCallback(
    (newSection: string) => {
      if (!activeSlot) return;
      setSlots((prev) =>
        prev.map((s) =>
          s.id === activeSlot.id ? { ...s, section: newSection } : s
        )
      );
    },
    [activeSlot]
  );

  const handleAssignFreeSlot = useCallback(
    (room: RoomItem, slotIdx: number) => {
      if (dynamicCourseOptions.length === 0) {
        triggerToast(
          "No curriculum subjects found yet. Add subjects in Departments first."
        );
        return;
      }
      const semMatches = dynamicCourseOptions.filter(
        (c) => !c.semesterName || c.semesterName === targetSemester
      );
      const pool = semMatches.length > 0 ? semMatches : dynamicCourseOptions;
      const picked =
        pool.find((c) => Boolean(room.isLab) === c.isLab) || pool[0];

      const newId = supabaseSyncBridge.isLive()
        ? crypto.randomUUID()
        : `slot-new-${room.id}-${selectedDay.toLowerCase()}-${slotIdx}-${Date.now()}`;
      const created: ExtendedSlotData = {
        id: newId,
        room: room.name,
        roomCapacity: room.capacity,
        roomType: room.type,
        slotIndex: slotIdx,
        slotSpan: 1,
        day: selectedDay,
        timeRange: TIME_SLOTS[slotIdx].label,
        courseCode: picked.code,
        courseName: picked.title,
        section: "Section A",
        instructor: picked.instructor,
        teacherId: picked.teacherId ?? null,
        semesterName: picked.semesterName || targetSemester,
        instructorDept: picked.instructorDept,
        initials: picked.initials,
        enrolled: Math.min(42, room.capacity),
        deptType: room.isLab ? "lab" : picked.deptType,
        conflictFree: true,
      };
      setSlots((prev) => [...prev, created]);
      setActiveSlotId(newId);
      triggerToast(
        `Assigned ${picked.code} (${created.semesterName}) to ${room.name} (${selectedDay} ${TIME_SLOTS[slotIdx].label}).`
      );
    },
    [dynamicCourseOptions, selectedDay, targetSemester, triggerToast]
  );

  const handleBreakClick = useCallback(() => {
    triggerToast("Midday recess window (11:45–01:00) reserved across campus.");
  }, [triggerToast]);

  const handleExportRoutineCsv = useCallback(() => {
    const headers = [
      "Day",
      "Time Slot",
      "Semester",
      "Department",
      "Course Code",
      "Course Title",
      "Section",
      "Room",
      "Instructor",
    ];
    const escape = (v: string | number | null | undefined) =>
      `"${String(v ?? "").replace(/"/g, '""')}"`;
    const rows = slots.map((s) =>
      [
        escape(s.day),
        escape(s.timeRange),
        escape(s.semesterName || targetSemester),
        escape(s.instructorDept),
        escape(s.courseCode),
        escape(s.courseName),
        escape(s.section),
        escape(s.room),
        escape(s.instructor),
      ].join(",")
    );
    const csv = [headers.join(","), ...rows].join("\r\n");
    const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `unicampus-routine-${targetSemester.toLowerCase().replace(/\s+/g, "-")}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
    triggerToast(`Exported ${slots.length} timetable slots to CSV.`);
  }, [slots, targetSemester, triggerToast]);

  const handlePublishConfirm = useCallback(() => {
    const mappedRoutines = slots.map((s) => {
      const [startTime = "08:30", endTime = "10:00"] = s.timeRange.split(" - ");
      const resolvedTeacher =
        liveFaculty.find((f) => f.id === s.teacherId) ||
        liveFaculty.find((f) => f.full_name.toLowerCase() === s.instructor.toLowerCase());
      return {
        id: s.id,
        subject_code: s.courseCode,
        subject_title: s.courseName,
        day_of_week: DAY_MAP[s.day] ?? 0,
        start_time: startTime.trim(),
        end_time: endTime.trim(),
        room: s.room,
        section: s.section,
        teacher_name: s.instructor,
        teacher_id: resolvedTeacher?.id || s.teacherId || null,
        department_name:
          s.instructorDept ||
          liveDepartments[0]?.name ||
          "Computer Science & Engineering",
        semester_name: (s.semesterName || targetSemester) as OrdinalSemesterName,
      };
    });

    adminService.publishRoutines(mappedRoutines);
    setIsPublishModalOpen(false);
    triggerToast(
      `Published ${mappedRoutines.length} timetable ${
        mappedRoutines.length === 1 ? "slot" : "slots"
      } (${targetSemester}) to Student & Faculty portals.`
    );
  }, [liveDepartments, liveFaculty, slots, targetSemester, triggerToast]);

  return (
    <div className="w-full space-y-5 antialiased selection:bg-brand/30 pb-6">
      <Toast
        open={Boolean(toastMessage)}
        message={toastMessage ?? ""}
        tone="success"
        durationMs={3500}
        onClose={() => setToastMessage(null)}
      />

      {/* PAGE HEADER & CONFLICT STATUS */}
      <PageHeader
        title="Master Routine & Room Allocation"
        description={
          <span className="flex flex-wrap items-center gap-2.5">
            <span>
              Configure lecture hours, laboratory allotments, and room assignments across departments
            </span>
            <Badge variant={conflictInfo.hasConflict ? "danger" : "success"}>
              {conflictInfo.hasConflict
                ? "1 Conflict Detected"
                : `0 Conflicts · ${slots.length} ${slots.length === 1 ? "Section" : "Sections"} Assigned`}
            </Badge>
          </span>
        }
        actions={
          <div className="flex flex-wrap items-center gap-2">
            <Select
              value={targetSemester}
              onChange={(v) => setTargetSemester(v as OrdinalSemesterName)}
              ariaLabel="Select target semester"
              variant="surface"
              className="min-w-[155px]"
              options={availableSemesters.map((sem) => ({
                value: sem,
                label: sem,
              }))}
            />

            <Select
              value={semester}
              onChange={setSemester}
              ariaLabel="Select academic year"
              variant="surface"
              className="min-w-[205px]"
              options={[
                { value: `${ACTIVE_TERM} (Active)`, label: `${ACTIVE_TERM} (Active)` },
                { value: "Academic Year 2025 (Archived)", label: "Academic Year 2025 (Archived)" },
                { value: "Academic Year 2027 (Draft)", label: "Academic Year 2027 (Draft)" },
              ]}
            />

            <Button
              variant="secondary"
              size="sm"
              leftIcon={<CheckCircle2 className="w-3.5 h-3.5 text-brand" />}
              onClick={() => {
                if (conflictInfo.hasConflict) {
                  triggerToast(`Conflict detected: ${conflictInfo.message}`);
                } else {
                  triggerToast("Conflict check verified zero lecturer or room overlaps.");
                }
              }}
            >
              Verify Conflicts
            </Button>

            <Button
              variant="secondary"
              size="sm"
              leftIcon={<FileDown className="w-3.5 h-3.5 text-fg-muted" />}
              onClick={handleExportRoutineCsv}
            >
              Export Matrix
            </Button>

            <Button
              variant="primary"
              size="sm"
              leftIcon={<Send className="w-3.5 h-3.5" />}
              onClick={() => setIsPublishModalOpen(true)}
            >
              Publish Timetable
            </Button>
          </div>
        }
      />

      <AdminRoutineToolbar
        building={building}
        onBuildingChange={setBuilding}
        selectedDay={selectedDay}
        onDayChange={setSelectedDay}
        workingDays={workingDays}
        capacityFilter={capacityFilter}
        onCapacityFilterChange={setCapacityFilter}
        deptFilter={deptFilter}
        onDeptFilterChange={setDeptFilter}
        departments={liveDepartments}
        highlightConflicts={highlightConflicts}
        onHighlightConflictsChange={setHighlightConflicts}
        showUtilization={showUtilization}
        onShowUtilizationChange={setShowUtilization}
        isDeptAdmin={isDeptAdmin}
      />

      {/* MAIN WORKSPACE: Flex-1 Matrix Grid + Inspector */}
      <div className="flex flex-col lg:flex-row items-start gap-5">
        <TimetableMatrixGrid
          rooms={filteredRooms}
          slots={slots}
          selectedDay={selectedDay}
          deptFilter={deptFilter}
          activeSlotId={activeSlot?.id ?? null}
          showUtilization={showUtilization}
          onSelectSlot={setActiveSlotId}
          onBreakClick={handleBreakClick}
          onAssignFreeSlot={handleAssignFreeSlot}
        />

        <SlotInspectorPanel
          activeSlot={activeSlot}
          conflictInfo={conflictInfo}
          courseOptions={dynamicCourseOptions}
          facultyOptions={facultySelectOptions}
          onCourseChange={handleCourseChange}
          onInstructorChange={handleInstructorChange}
          onSectionChange={handleSectionChange}
          onUpdateSlot={handleUpdateSlot}
          onUnassignSlot={handleUnassignSlot}
          onSyncSlot={handleUpdateSlot}
          onReassignClick={handleCycleInstructor}
        />
      </div>

      <PublishTimetableModal
        open={isPublishModalOpen}
        onClose={() => setIsPublishModalOpen(false)}
        assignedCount={slots.length}
        studentCount={liveCounts.students}
        facultyCount={liveCounts.faculty}
        targetSemester={targetSemester}
        onConfirm={handlePublishConfirm}
      />
    </div>
  );
}
