"use client";

import { useMemo, useState, useCallback, useEffect } from "react";
import { CheckCircle2, FileDown, Send } from "lucide-react";
import { Badge, Button, PageHeader, Select, Toast } from "@/components/ui";
import { adminService } from "@/lib/services/adminService";
import { bdEducationService } from "@/lib/services/bdEducationService";
import {
  advisingService,
  type AdvisingSubmissionRecord,
} from "@/lib/services/advisingService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  getActiveWorkingDays,
  readAdminSettings,
  useActiveAcademicTerm,
} from "@/lib/adminSettings";
import {
  DEFAULT_CLASS_SLOT_MINUTES,
  type CampusTimeSlot,
} from "@/lib/canonicalCampus";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { Department, OrdinalSemesterName, Profile, Semester, Subject } from "@/types/admin";
import {
  computeWeekInfo,
  COURSE_OPTIONS,
  getTimeSlotsForDuration,
  INITIAL_SLOTS,
  resolveSlotDepartment,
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
import { sanitizeHttpUrl } from "@/components/routine/routineData";
import { SectionSwapRequestsPanel } from "@/components/routine/SectionSwapRequestsPanel";

const DAY_MAP: Record<string, number> = { Sun: 0, Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6 };
const DAY_NAMES = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

function parseRoutineTimeToMinutes(raw: string): number | null {
  const match = raw.trim().match(/^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$/i);
  if (!match) return null;
  let hours = Number(match[1]);
  const mins = Number(match[2]);
  const meridiem = match[3]?.toUpperCase();
  if (!Number.isFinite(hours) || !Number.isFinite(mins)) return null;
  if (meridiem === "PM" && hours < 12) {
    hours += 12;
  } else if (meridiem === "AM" && hours === 12) {
    hours = 0;
  } else if (!meridiem && hours >= 1 && hours <= 6) {
    hours += 12;
  }
  return hours * 60 + mins;
}

function splitTimeRange(timeRange: string): [string, string] {
  const parts = timeRange.split(/\s*[–-]\s*/);
  return [(parts[0] || "08:30").trim(), (parts[1] || "10:00").trim()];
}

const PLACEHOLDER_INSTRUCTOR_NAMES = new Set([
  "",
  "faculty member",
  "department faculty",
  "tba",
  "tbd",
  "unassigned",
]);

function resolveSlotIndexForStartTime(
  startTime: string,
  slotsList: readonly CampusTimeSlot[] = TIME_SLOTS
): number {
  const targetStart = parseRoutineTimeToMinutes(startTime);
  if (targetStart === null) return 0;

  let containingIdx = -1;
  let nearestIdx = 0;
  let nearestDiff = Number.POSITIVE_INFINITY;

  for (let idx = 0; idx < slotsList.length; idx += 1) {
    const [slotStartRaw, slotEndRaw] = splitTimeRange(slotsList[idx].label);
    const slotStart = parseRoutineTimeToMinutes(slotStartRaw);
    const slotEnd = parseRoutineTimeToMinutes(slotEndRaw);
    if (slotStart === null) continue;

    if (slotStart === targetStart) {
      return idx;
    }
    if (
      containingIdx === -1 &&
      slotEnd !== null &&
      targetStart > slotStart &&
      targetStart < slotEnd
    ) {
      containingIdx = idx;
    }
    const diff = Math.abs(targetStart - slotStart);
    if (diff < nearestDiff) {
      nearestDiff = diff;
      nearestIdx = idx;
    }
  }

  return containingIdx >= 0 ? containingIdx : nearestIdx;
}

function computeCourseEnrolledCount(
  courseCode: string,
  deptName: string | undefined,
  semName: string | undefined,
  profiles: Profile[],
  submissions: AdvisingSubmissionRecord[]
): number {
  const normalizedCode = courseCode.trim().toUpperCase();
  const approvedAdvisingCount = submissions.filter(
    (sub) =>
      sub.status === "approved" &&
      sub.items.some((item) => item.courseCode.trim().toUpperCase() === normalizedCode)
  ).length;
  if (approvedAdvisingCount > 0) {
    return approvedAdvisingCount;
  }

  const normalizedDept = (deptName || "").trim().toLowerCase();
  const normalizedSem = (semName || "").trim().toLowerCase();
  const matchingStudents = profiles.filter((p) => {
    if (p.role !== "student" || !p.is_approved) return false;
    if (normalizedSem && (p.semester_name || "").trim().toLowerCase() !== normalizedSem) {
      return false;
    }
    if (normalizedDept && (p.department_name || "").trim().toLowerCase() !== normalizedDept) {
      return false;
    }
    return true;
  }).length;

  return matchingStudents;
}

type ExtendedSlotData = SlotData & {
  teacherId?: string | null;
  departmentId?: string | null;
  semesterName?: OrdinalSemesterName;
};

export default function AdminRoutinePage() {
  const { isDeptAdmin, currentUser, isDemoMode: authIsDemoMode } = useAdminAuth();
  const activeAcademicTerm = useActiveAcademicTerm();
  const isDemoMode = authIsDemoMode || !supabaseSyncBridge.isLive();
  const [building, setBuilding] = useState<BuildingType>("all");
  const [workingDays, setWorkingDays] = useState<string[]>(["Sun", "Mon", "Tue", "Wed", "Thu"]);
  const [slotDurationMinutes, setSlotDurationMinutes] = useState<number>(
    DEFAULT_CLASS_SLOT_MINUTES
  );
  const timeSlots = useMemo(
    () => getTimeSlotsForDuration(slotDurationMinutes),
    [slotDurationMinutes]
  );
  const [selectedDay, setSelectedDay] = useState("Sun");
  const [weekOffset, setWeekOffset] = useState(0);
  const [semesterScope, setSemesterScope] = useState<"all" | "target">("all");
  const [targetSemester, setTargetSemester] = useState<OrdinalSemesterName>(() =>
    isDemoMode ? "6th Semester" : "1st Semester"
  );
  const [capacityFilter, setCapacityFilter] = useState("all");
  const [deptFilter, setDeptFilter] = useState("all");
  const [highlightConflicts, setHighlightConflicts] = useState(true);
  const [showUtilization, setShowUtilization] = useState(true);

  const [activeSlotId, setActiveSlotId] = useState<string>(() =>
    isDemoMode ? "slot-cse-402" : ""
  );
  const [slots, setSlots] = useState<ExtendedSlotData[]>(() =>
    isDemoMode ? INITIAL_SLOTS : []
  );
  const [liveDepartments, setLiveDepartments] = useState<Department[]>([]);
  const [liveSubjects, setLiveSubjects] = useState<Subject[]>([]);
  const [liveSemesters, setLiveSemesters] = useState<Semester[]>([]);
  const [liveFaculty, setLiveFaculty] = useState<Profile[]>([]);
  const [liveProfiles, setLiveProfiles] = useState<Profile[]>([]);
  const [advisingSubmissions, setAdvisingSubmissions] = useState<AdvisingSubmissionRecord[]>([]);
  const [liveCounts, setLiveCounts] = useState({ students: 0, faculty: 0 });
  const [toastMessage, setToastMessage] = useState<string | null>(null);
  const [isPublishModalOpen, setIsPublishModalOpen] = useState(false);

  // Sync active working days & class slot duration from Admin Settings
  useEffect(() => {
    const syncWorkingDays = () => {
      const cfg = readAdminSettings();
      const days = getActiveWorkingDays(cfg.weeklyHolidays);
      setWorkingDays(days);
      setSlotDurationMinutes(cfg.classSlotDurationMinutes);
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
    if (isDeptAdmin && currentUser?.department_id) {
      queueMicrotask(() => {
        const depts = adminService.getDepartments();
        const matched = depts.find((d) => d.id === currentUser.department_id);
        if (matched) {
          setDeptFilter(matched.code.toLowerCase());
        } else if (currentUser.department_id.startsWith("dept-")) {
          setDeptFilter(currentUser.department_id.replace("dept-", "").toLowerCase());
        }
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
      const submissions = advisingService.getSubmissions();

      setLiveDepartments(depts);
      setLiveSubjects(subs);
      setLiveSemesters(sems);
      setLiveFaculty(teachers);
      setLiveProfiles(profs);
      setAdvisingSubmissions(submissions);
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
          const startTime = r.start_time ?? "";
          const endTime = r.end_time ?? "";
          const roomName = r.room ?? "";
          const subjectCode = r.subject_code ?? "";
          const subjectTitle = r.subject_title ?? "";
          const timeRange = `${startTime} - ${endTime}`;
          const slotIndex = resolveSlotIndexForStartTime(startTime, timeSlots);
          const startMin = parseRoutineTimeToMinutes(startTime);
          const endMin = parseRoutineTimeToMinutes(endTime);
          const spansTwoSlots =
            startMin !== null &&
            endMin !== null &&
            endMin > startMin &&
            endMin - startMin >= slotDurationMinutes * 1.5 &&
            slotIndex + 1 < timeSlots.length &&
            !timeSlots[slotIndex + 1]?.isBreak;
          const roomMatch = ROOMS.find(
            (rm) => rm.name.toLowerCase() === roomName.toLowerCase()
          );
          const matchedDept = resolveSlotDepartment(r, depts, subs, teachers);
          const departmentCode = (
            matchedDept?.code ||
            subjectCode.split("-")[0] ||
            ""
          ).toLowerCase();
          const resolvedDeptName =
            matchedDept?.name || r.department_name || "";
          const deptType: DeptType = roomName.toLowerCase().includes("lab")
            ? "lab"
            : departmentCode === "eee"
            ? "eee"
            : departmentCode === "bba"
            ? "bba"
            : departmentCode === "pharm"
            ? "pharm"
            : departmentCode === "eng"
            ? "eng"
            : "cse";

          return {
            id: r.id || `slot-rtn-${i}`,
            room: roomName,
            roomCapacity: roomMatch?.capacity || 60,
            roomType: roomMatch?.type || "Tiered Lecture Hall",
            slotIndex: slotIndex >= 0 ? slotIndex : 0,
            slotSpan: spansTwoSlots ? 2 : 1,
            day,
            timeRange,
            courseCode: subjectCode,
            courseName: subjectTitle,
            section: r.section || "Section A",
            instructor: r.teacher_name || "Faculty Member",
            teacherId: r.teacher_id || null,
            departmentId: matchedDept?.id || null,
            semesterName: r.semester_name,
            instructorDept: resolvedDeptName,
            departmentCode,
            initials: r.teacher_name
              ? r.teacher_name
                  .split(" ")
                  .map((n) => n[0])
                  .slice(0, 2)
                  .join("")
                  .toUpperCase()
              : "FM",
            enrolled: computeCourseEnrolledCount(
              subjectCode,
              r.department_name,
              r.semester_name,
              profs,
              submissions
            ),
            deptType,
            conflictFree: true,
            meetingUrl: r.meeting_url ?? "",
          };
        });
        setSlots(convertedSlots);
      }
    };

    queueMicrotask(syncAll);
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (hydrated) syncAll();
    });
    void advisingService.hydrateFromSupabase().then((subs) => {
      setAdvisingSubmissions(subs);
      syncAll();
    });

    window.addEventListener("unicampus:departments-updated", syncAll);
    window.addEventListener("unicampus:profiles-updated", syncAll);
    window.addEventListener("unicampus:routines-updated", syncAll);
    window.addEventListener("unicampus:advising-updated", syncAll);
    return () => {
      window.removeEventListener("unicampus:departments-updated", syncAll);
      window.removeEventListener("unicampus:profiles-updated", syncAll);
      window.removeEventListener("unicampus:routines-updated", syncAll);
      window.removeEventListener("unicampus:advising-updated", syncAll);
    };
  }, [currentUser?.department_id, isDeptAdmin, slotDurationMinutes, timeSlots]);

  const deptAdminDept = useMemo(() => {
    if (!isDeptAdmin || !currentUser?.department_id) return null;
    return liveDepartments.find((d) => d.id === currentUser.department_id) ?? null;
  }, [isDeptAdmin, currentUser, liveDepartments]);

  const activeScopeDept = useMemo(() => {
    if (isDeptAdmin) return deptAdminDept;
    if (deptFilter === "all") return null;
    return (
      liveDepartments.find(
        (d) =>
          d.code.toLowerCase() === deptFilter.toLowerCase() ||
          d.id === deptFilter
      ) ?? null
    );
  }, [isDeptAdmin, deptAdminDept, deptFilter, liveDepartments]);

  const deptScopedSlots = useMemo(() => {
    const matchesTargetDept = (s: ExtendedSlotData, dept: Department | null, fallbackCode: string) => {
      if (dept) {
        if (s.departmentId && s.departmentId === dept.id) return true;
        const dCode = dept.code.trim().toLowerCase();
        const dName = dept.name.trim().toLowerCase();
        if (s.departmentCode?.trim().toLowerCase() === dCode) return true;
        const instDept = s.instructorDept.trim().toLowerCase();
        if (instDept && (instDept === dName || instDept === dCode)) return true;
        // Fallback: match by teacher's current department
        if (s.teacherId) {
          const teacher = liveFaculty.find((f) => f.id === s.teacherId);
          if (teacher?.department_id === dept.id) return true;
        }
        return false;
      }
      return s.departmentCode?.trim().toLowerCase() === fallbackCode.toLowerCase();
    };

    if (isDeptAdmin) {
      if (!deptAdminDept) return [];
      return slots.filter((s) => matchesTargetDept(s, deptAdminDept, deptAdminDept.code));
    }
    if (deptFilter !== "all") {
      return slots.filter((s) => matchesTargetDept(s, activeScopeDept, deptFilter));
    }
    return slots;
  }, [isDeptAdmin, deptAdminDept, deptFilter, activeScopeDept, slots, liveFaculty]);

  const availableSemesters = useMemo(() => {
    const targetDeptId =
      activeScopeDept?.id ??
      (isDeptAdmin ? currentUser?.department_id : liveDepartments[0]?.id);
    return adminService.getDepartmentTermLabels(targetDeptId);
  }, [activeScopeDept?.id, isDeptAdmin, currentUser?.department_id, liveDepartments]);

  const resolvedTargetSemester = useMemo<OrdinalSemesterName>(() => {
    if (availableSemesters.includes(targetSemester)) {
      return targetSemester;
    }
    return (availableSemesters[0] as OrdinalSemesterName) || targetSemester;
  }, [availableSemesters, targetSemester]);

  const displayedSlots = useMemo(() => {
    if (semesterScope === "all") return deptScopedSlots;
    return deptScopedSlots.filter(
      (s) => !s.semesterName || s.semesterName === resolvedTargetSemester
    );
  }, [semesterScope, deptScopedSlots, resolvedTargetSemester]);

  const activeSlot = useMemo(
    () =>
      displayedSlots.find((s) => s.id === activeSlotId) ??
      displayedSlots[0] ??
      deptScopedSlots.find((s) => s.id === activeSlotId) ??
      deptScopedSlots[0] ??
      null,
    [displayedSlots, deptScopedSlots, activeSlotId]
  );

  const timetableConflicts = useMemo(() => {
    const conflictingSlotIds = new Set<string>();
    const conflictsBySlotId = new Map<string, string[]>();
    const allMessages: string[] = [];
    const scopedIdSet = new Set(deptScopedSlots.map((s) => s.id));

    const appendMsg = (slotId: string, msg: string) => {
      conflictingSlotIds.add(slotId);
      const prev = conflictsBySlotId.get(slotId) || [];
      if (!prev.includes(msg)) {
        conflictsBySlotId.set(slotId, [...prev, msg]);
      }
    };

    for (let i = 0; i < slots.length; i += 1) {
      const a = slots[i];
      const [s1Raw, e1Raw] = splitTimeRange(a.timeRange);
      const s1 = parseRoutineTimeToMinutes(s1Raw);
      const e1 = parseRoutineTimeToMinutes(e1Raw);

      for (let j = i + 1; j < slots.length; j += 1) {
        const b = slots[j];
        if (a.day !== b.day) continue;
        if (isDeptAdmin && !scopedIdSet.has(a.id) && !scopedIdSet.has(b.id)) {
          continue;
        }

        const [s2Raw, e2Raw] = splitTimeRange(b.timeRange);
        const s2 = parseRoutineTimeToMinutes(s2Raw);
        const e2 = parseRoutineTimeToMinutes(e2Raw);

        const overlaps =
          s1 !== null && e1 !== null && s2 !== null && e2 !== null
            ? s1 < e2 && s2 < e1
            : s1Raw < e2Raw && s2Raw < e1Raw;

        if (!overlaps) continue;

        const sameRoom =
          Boolean(a.room.trim()) &&
          a.room.trim().toLowerCase() === b.room.trim().toLowerCase();
        if (sameRoom) {
          const msgForA = `Room conflict: ${a.room} is double-booked with ${b.courseCode} (${b.section}) on ${b.day} ${b.timeRange}.`;
          const msgForB = `Room conflict: ${b.room} is double-booked with ${a.courseCode} (${a.section}) on ${a.day} ${a.timeRange}.`;
          appendMsg(a.id, msgForA);
          appendMsg(b.id, msgForB);
          allMessages.push(
            `${a.room} double-booked (${a.courseCode} & ${b.courseCode}) on ${a.day} ${a.timeRange}.`
          );
        }

        const instructorA = a.instructor.trim().toLowerCase();
        const instructorB = b.instructor.trim().toLowerCase();
        const sameTeacher =
          (Boolean(a.teacherId) && Boolean(b.teacherId) && a.teacherId === b.teacherId) ||
          (!PLACEHOLDER_INSTRUCTOR_NAMES.has(instructorA) &&
            !PLACEHOLDER_INSTRUCTOR_NAMES.has(instructorB) &&
            instructorA === instructorB);
        if (sameTeacher) {
          const msgForA = `Faculty conflict: ${a.instructor} is also scheduled for ${b.courseCode} in ${b.room} on ${b.day} ${b.timeRange}.`;
          const msgForB = `Faculty conflict: ${b.instructor} is also scheduled for ${a.courseCode} in ${a.room} on ${a.day} ${a.timeRange}.`;
          appendMsg(a.id, msgForA);
          appendMsg(b.id, msgForB);
          allMessages.push(
            `${a.instructor} double-booked (${a.courseCode} in ${a.room} & ${b.courseCode} in ${b.room}) on ${a.day}.`
          );
        }
      }
    }

    return {
      conflictingSlotIds,
      conflictsBySlotId,
      allMessages,
      totalConflicts: allMessages.length,
    };
  }, [deptScopedSlots, isDeptAdmin, slots]);

  const conflictInfo = useMemo(() => {
    if (!activeSlot) return { hasConflict: false, message: "", conflicts: [] as string[] };
    const slotConflicts = timetableConflicts.conflictsBySlotId.get(activeSlot.id) || [];
    return {
      hasConflict: slotConflicts.length > 0,
      message: slotConflicts.join(" "),
      conflicts: slotConflicts,
    };
  }, [activeSlot, timetableConflicts]);

  const mergedRooms = useMemo<RoomItem[]>(() => {
    const byName = new Map<string, RoomItem>();
    for (const r of ROOMS) {
      byName.set(r.name.trim().toLowerCase(), r);
    }

    const addDynamicRoom = (rawName: string | undefined, capacity?: number) => {
      const cleanName = (rawName || "").trim();
      if (!cleanName || cleanName.toUpperCase() === "TBA") return;
      const key = cleanName.toLowerCase();
      if (byName.has(key)) return;
      const isLab = key.includes("lab");
      byName.set(key, {
        id: `dyn-${key.replace(/[^a-z0-9]+/g, "-")}`,
        name: cleanName,
        capacity: typeof capacity === "number" && capacity > 0 ? capacity : 45,
        util: "Live",
        type: isLab ? "Laboratory" : "Assigned Classroom",
        isLab: isLab ? true : undefined,
        building: isLab ? "lab" : "bldg-1",
      } as RoomItem);
    };

    const sections = bdEducationService.getSections(
      isDeptAdmin ? currentUser?.department_id : activeScopeDept?.id
    );
    for (const sec of sections) {
      addDynamicRoom(sec.room_number, sec.capacity);
    }
    for (const slot of deptScopedSlots) {
      addDynamicRoom(slot.room, slot.roomCapacity);
    }

    return Array.from(byName.values());
  }, [activeScopeDept?.id, currentUser?.department_id, deptScopedSlots, isDeptAdmin]);

  const filteredRooms = useMemo(() => {
    return mergedRooms.filter((room) => {
      if (building !== "all" && room.building !== building) {
        return false;
      }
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
  }, [building, capacityFilter, mergedRooms]);

  const triggerToast = useCallback((msg: string) => {
    setToastMessage(msg);
  }, []);

  const dynamicCourseOptions = useMemo<(RoutineCourseOption & { deptType: DeptType; isLab: boolean; semesterName?: OrdinalSemesterName; departmentId?: string | null; departmentCode?: string })[]>(() => {
    if (liveSubjects.length === 0) {
      return !isDemoMode
        ? []
        : COURSE_OPTIONS.map((c) => ({
            ...c,
            isLab: c.deptType === "lab",
          }));
    }
    const semMap = new Map(liveSemesters.map((s) => [s.id, s.name]));
    const deptMap = new Map(liveDepartments.map((d) => [d.id, d]));

    const filtered = liveSubjects.filter((sub) => {
      if (isDeptAdmin) {
        return Boolean(currentUser?.department_id && sub.department_id === currentUser.department_id);
      }
      if (deptFilter !== "all") {
        if (activeScopeDept) {
          return sub.department_id === activeScopeDept.id;
        }
        const d = deptMap.get(sub.department_id);
        return Boolean(d && d.code.toLowerCase() === deptFilter.toLowerCase());
      }
      return true;
    });

    const source = isDeptAdmin || deptFilter !== "all" ? filtered : liveSubjects;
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
        departmentId: dept?.id || sub.department_id || null,
        departmentCode: dept?.code.toLowerCase() || codeLower,
        instructorDept: dept?.name || "",
        initials,
        deptType,
        isLab: sub.type === "Lab",
        semesterName: semMap.get(sub.semester_id),
      };
    });
  }, [activeScopeDept, currentUser, deptFilter, isDemoMode, isDeptAdmin, liveDepartments, liveFaculty, liveSemesters, liveSubjects]);

  const facultySelectOptions = useMemo(() => {
    const deptMap = new Map(liveDepartments.map((d) => [d.id, d.name]));
    const scoped = isDeptAdmin
      ? liveFaculty.filter((f) => currentUser?.department_id && f.department_id === currentUser.department_id)
      : activeScopeDept
      ? liveFaculty.filter((f) => f.department_id === activeScopeDept.id)
      : liveFaculty;
    return scoped.map((f) => ({
      id: f.id,
      name: f.full_name,
      deptName: f.department_name || deptMap.get(f.department_id) || "Faculty",
    }));
  }, [activeScopeDept, currentUser, isDeptAdmin, liveDepartments, liveFaculty]);

  const weekInfo = useMemo(() => computeWeekInfo(weekOffset), [weekOffset]);

  const persistSingleSlot = useCallback(
    (slot: ExtendedSlotData) => {
      const [startTime, endTime] = splitTimeRange(slot.timeRange);
      const resolvedTeacher =
        liveFaculty.find((f) => f.id === slot.teacherId) ||
        liveFaculty.find((f) => f.full_name.toLowerCase() === slot.instructor.toLowerCase());
      const resolvedDept = resolveSlotDepartment(
        {
          department_id: slot.departmentId,
          department_name: slot.instructorDept,
          subject_code: slot.courseCode,
          teacher_id: resolvedTeacher?.id || slot.teacherId,
          teacher_name: slot.instructor,
        },
        liveDepartments,
        liveSubjects,
        liveFaculty
      );
      const mappedSlot = {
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
          resolvedDept?.name ||
          slot.instructorDept ||
          activeScopeDept?.name ||
          "",
        semester_name: slot.semesterName || resolvedTargetSemester,
        meeting_url: sanitizeHttpUrl(slot.meetingUrl),
      };
      const existingRoutines = adminService.getRoutines();
      const existingIdx = existingRoutines.findIndex((r) => r.id === mappedSlot.id);
      const mergedRoutines =
        existingIdx >= 0
          ? existingRoutines.map((r, i) => (i === existingIdx ? mappedSlot : r))
          : [...existingRoutines, mappedSlot];
      adminService.publishRoutines(mergedRoutines);
    },
    [activeScopeDept?.name, liveDepartments, liveFaculty, liveSubjects, resolvedTargetSemester]
  );

  const handleUpdateSlot = useCallback(() => {
    if (!activeSlot) return;
    if (activeSlot.meetingUrl?.trim() && !sanitizeHttpUrl(activeSlot.meetingUrl)) {
      triggerToast("Enter a valid http:// or https:// Classroom Meeting URL before saving.");
      return;
    }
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
                departmentId: match.departmentId ?? s.departmentId ?? null,
                departmentCode: match.departmentCode || s.departmentCode,
                semesterName: match.semesterName || s.semesterName || resolvedTargetSemester,
                instructorDept: match.instructorDept || s.instructorDept,
                initials: match.initials,
                enrolled: computeCourseEnrolledCount(
                  match.code,
                  match.instructorDept,
                  match.semesterName || s.semesterName || resolvedTargetSemester,
                  liveProfiles,
                  advisingSubmissions
                ),
                deptType: s.deptType === "lab" ? "lab" : match.deptType,
              }
            : s
        )
      );
    },
    [activeSlot, advisingSubmissions, dynamicCourseOptions, liveProfiles, resolvedTargetSemester]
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
                departmentId: dept?.id || match.department_id || s.departmentId || null,
                departmentCode: dept?.code.toLowerCase() || s.departmentCode,
                instructorDept: dept?.name || match.department_name || s.instructorDept,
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

  const handleMeetingUrlChange = useCallback(
    (newUrl: string) => {
      if (!activeSlot) return;
      setSlots((prev) =>
        prev.map((s) =>
          s.id === activeSlot.id ? { ...s, meetingUrl: newUrl } : s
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
        (c) => !c.semesterName || c.semesterName === resolvedTargetSemester
      );
      const pool = semMatches.length > 0 ? semMatches : dynamicCourseOptions;
      const picked =
        pool.find((c) => Boolean(room.isLab) === c.isLab) || pool[0];
      const isLabAssignment = Boolean(room.isLab || picked.isLab);
      const nextSlot = timeSlots[slotIdx + 1];
      const canSpanTwo = isLabAssignment && Boolean(nextSlot) && !nextSlot.isBreak;
      const slotSpan = canSpanTwo ? 2 : 1;
      const startSlot = timeSlots[slotIdx] || TIME_SLOTS[slotIdx];
      const endSlot = slotSpan === 2 && nextSlot ? nextSlot : startSlot;
      const rangeStart = startSlot.label.split("–")[0]?.trim() || startSlot.startTime;
      const rangeEnd = endSlot.label.split("–")[1]?.trim() || endSlot.endTime;
      const computedTimeRange = `${rangeStart}–${rangeEnd}`;

      const newId = !isDemoMode
        ? crypto.randomUUID()
        : `slot-new-${room.id}-${selectedDay.toLowerCase()}-${slotIdx}-${Date.now()}`;
      const created: ExtendedSlotData = {
        id: newId,
        room: room.name,
        roomCapacity: room.capacity,
        roomType: room.type,
        slotIndex: slotIdx,
        slotSpan,
        day: selectedDay,
        timeRange: computedTimeRange,
        courseCode: picked.code,
        courseName: picked.title,
        section: "Section A",
        instructor: picked.instructor,
        teacherId: picked.teacherId ?? null,
        departmentId: picked.departmentId ?? activeScopeDept?.id ?? null,
        semesterName: picked.semesterName || resolvedTargetSemester,
        instructorDept: picked.instructorDept || activeScopeDept?.name || "",
        departmentCode:
          picked.departmentCode ||
          activeScopeDept?.code.toLowerCase() ||
          (deptFilter !== "all" ? deptFilter.toLowerCase() : ""),
        initials: picked.initials,
        enrolled: computeCourseEnrolledCount(
          picked.code,
          picked.instructorDept,
          picked.semesterName || resolvedTargetSemester,
          liveProfiles,
          advisingSubmissions
        ),
        deptType: room.isLab ? "lab" : picked.deptType,
        conflictFree: true,
      };
      setSlots((prev) => [...prev, created]);
      setActiveSlotId(newId);
      persistSingleSlot(created);
      triggerToast(
        `Assigned ${picked.code}${slotSpan === 2 ? " (Lab · 2 slots)" : ""} (${created.semesterName}) to ${room.name} (${selectedDay} ${computedTimeRange}).`
      );
    },
    [activeScopeDept?.code, activeScopeDept?.id, activeScopeDept?.name, advisingSubmissions, deptFilter, dynamicCourseOptions, isDemoMode, liveProfiles, persistSingleSlot, resolvedTargetSemester, selectedDay, timeSlots, triggerToast]
  );

  const handleBreakClick = useCallback(() => {
    const breakSlot = timeSlots.find((t) => t.isBreak);
    triggerToast(
      `Midday recess window (${breakSlot?.label || "01:00–01:45"}) reserved across campus.`
    );
  }, [timeSlots, triggerToast]);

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
    const rows = deptScopedSlots.map((s) =>
      [
        escape(s.day),
        escape(s.timeRange),
        escape(s.semesterName || resolvedTargetSemester),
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
    link.download = `unicampus-routine-${resolvedTargetSemester.toLowerCase().replace(/\s+/g, "-")}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
    triggerToast(`Exported ${deptScopedSlots.length} timetable slots to CSV.`);
  }, [deptScopedSlots, resolvedTargetSemester, triggerToast]);

  const handlePublishConfirm = useCallback(() => {
    const invalidSlot = deptScopedSlots.find(
      (s) => Boolean(s.meetingUrl?.trim()) && !sanitizeHttpUrl(s.meetingUrl)
    );
    if (invalidSlot) {
      setIsPublishModalOpen(false);
      setActiveSlotId(invalidSlot.id);
      triggerToast(
        `Invalid Classroom Meeting URL on ${invalidSlot.courseCode} (${invalidSlot.room}). Use http:// or https://.`
      );
      return;
    }

    const toRoutineRow = (s: ExtendedSlotData) => {
      const [startTime, endTime] = splitTimeRange(s.timeRange);
      const resolvedTeacher =
        liveFaculty.find((f) => f.id === s.teacherId) ||
        liveFaculty.find((f) => f.full_name.toLowerCase() === s.instructor.toLowerCase());
      const resolvedDept = resolveSlotDepartment(
        {
          department_id: s.departmentId,
          department_name: s.instructorDept,
          subject_code: s.courseCode,
          teacher_id: resolvedTeacher?.id || s.teacherId,
          teacher_name: s.instructor,
        },
        liveDepartments,
        liveSubjects,
        liveFaculty
      );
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
          resolvedDept?.name ||
          s.instructorDept ||
          activeScopeDept?.name ||
          "",
        semester_name: (s.semesterName || resolvedTargetSemester) as OrdinalSemesterName,
        meeting_url: sanitizeHttpUrl(s.meetingUrl),
      };
    };

    const scopedIds = new Set(deptScopedSlots.map((s) => s.id));
    const otherSlots = slots.filter((s) => !scopedIds.has(s.id));
    const mappedScoped = deptScopedSlots.map(toRoutineRow);
    const mergedForStore = [...mappedScoped, ...otherSlots.map(toRoutineRow)];

    adminService.publishRoutines(mergedForStore);
    setIsPublishModalOpen(false);
    triggerToast(
      `Published ${mappedScoped.length} timetable ${
        mappedScoped.length === 1 ? "slot" : "slots"
      } (${resolvedTargetSemester}) to Student & Faculty portals.`
    );
  }, [activeScopeDept?.name, deptScopedSlots, liveDepartments, liveFaculty, liveSubjects, resolvedTargetSemester, slots, triggerToast]);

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
            <Badge variant={timetableConflicts.totalConflicts > 0 ? "danger" : "success"}>
              {timetableConflicts.totalConflicts > 0
                ? `${timetableConflicts.totalConflicts} ${
                    timetableConflicts.totalConflicts === 1 ? "Conflict" : "Conflicts"
                  } Detected`
                : `0 Conflicts · ${deptScopedSlots.length} ${deptScopedSlots.length === 1 ? "Section" : "Sections"} Assigned`}
            </Badge>
          </span>
        }
        actions={
          <div className="flex flex-wrap items-center gap-2">
            <Select
              value={resolvedTargetSemester}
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
              value={semesterScope}
              onChange={(v) => setSemesterScope(v as "all" | "target")}
              ariaLabel="Filter grid by active term scope"
              variant="surface"
              className="min-w-[205px]"
              options={[
                { value: "all", label: `${activeAcademicTerm} • All Terms` },
                { value: "target", label: `${activeAcademicTerm} • ${resolvedTargetSemester} Only` },
              ]}
            />

            <Button
              variant="secondary"
              size="sm"
              leftIcon={<CheckCircle2 className="w-3.5 h-3.5 text-brand" />}
              onClick={() => {
                if (timetableConflicts.totalConflicts > 0) {
                  const firstConflictingId = Array.from(
                    timetableConflicts.conflictingSlotIds
                  )[0];
                  if (firstConflictingId) {
                    const target = slots.find((s) => s.id === firstConflictingId);
                    if (target) {
                      setActiveSlotId(target.id);
                      if (workingDays.includes(target.day)) {
                        setSelectedDay(target.day);
                      }
                    }
                  }
                  triggerToast(
                    `${timetableConflicts.totalConflicts} ${
                      timetableConflicts.totalConflicts === 1 ? "conflict" : "conflicts"
                    } detected: ${timetableConflicts.allMessages[0]}`
                  );
                } else {
                  const checkedCount = isDeptAdmin ? deptScopedSlots.length : slots.length;
                  triggerToast(
                    `Conflict check verified 0 lecturer or room overlaps across ${checkedCount} assigned ${
                      checkedCount === 1 ? "slot" : "slots"
                    }.`
                  );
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
        dayDates={weekInfo.dayShortDates}
        weekOffset={weekOffset}
        onWeekOffsetChange={setWeekOffset}
        weekRangeLabel={weekInfo.rangeLabel}
        capacityFilter={capacityFilter}
        onCapacityFilterChange={setCapacityFilter}
        deptFilter={deptFilter}
        onDeptFilterChange={setDeptFilter}
        departments={isDeptAdmin && deptAdminDept ? [deptAdminDept] : liveDepartments}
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
          slots={displayedSlots}
          timeSlots={timeSlots}
          selectedDay={selectedDay}
          deptFilter={deptFilter}
          activeSlotId={activeSlot?.id ?? null}
          showUtilization={showUtilization}
          conflictingSlotIds={
            highlightConflicts ? timetableConflicts.conflictingSlotIds : undefined
          }
          workingDaysCount={workingDays.length}
          onSelectSlot={setActiveSlotId}
          onBreakClick={handleBreakClick}
          onAssignFreeSlot={handleAssignFreeSlot}
        />

        <SlotInspectorPanel
          activeSlot={activeSlot}
          conflictInfo={conflictInfo}
          courseOptions={dynamicCourseOptions}
          facultyOptions={facultySelectOptions}
          isDemoMode={isDemoMode}
          lastModifiedLabel={`Managed by ${
            currentUser?.full_name || "Academic Registry"
          } • ${activeAcademicTerm}`}
          onCourseChange={handleCourseChange}
          onInstructorChange={handleInstructorChange}
          onSectionChange={handleSectionChange}
          onMeetingUrlChange={handleMeetingUrlChange}
          onUpdateSlot={handleUpdateSlot}
          onUnassignSlot={handleUnassignSlot}
          onSyncSlot={handleUpdateSlot}
          onReassignClick={handleCycleInstructor}
        />
      </div>

      <SectionSwapRequestsPanel
        mode="admin"
        currentUser={currentUser}
        isDemoMode={isDemoMode}
        departmentId={currentUser?.department_id ?? null}
        isDeptAdmin={isDeptAdmin}
        onNotify={(msg) => triggerToast(msg)}
      />

      <PublishTimetableModal
        open={isPublishModalOpen}
        onClose={() => setIsPublishModalOpen(false)}
        assignedCount={deptScopedSlots.length}
        studentCount={liveCounts.students}
        facultyCount={liveCounts.faculty}
        targetSemester={resolvedTargetSemester}
        onConfirm={handlePublishConfirm}
      />
    </div>
  );
}
