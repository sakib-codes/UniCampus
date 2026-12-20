"use client";

import { useState, useMemo, useCallback, useEffect } from "react";
import { FolderOpen, ExternalLink, Clock, Trash2 } from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  getActiveWorkingDayFullNames,
  readAdminSettings,
} from "@/lib/adminSettings";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import { advisingService } from "@/lib/services/advisingService";
import { getSupabaseClient } from "@/lib/supabase/client";
import { matchesSectionName, supabaseSyncBridge, type SyncAttendanceRecordRow } from "@/lib/supabase/syncBridge";
import { normalizeCourseCode } from "@/components/advising/advisingData";
import { Badge, Button } from "@/components/ui";
import { Toast, type ToastTone } from "@/components/ui/Toast";
import type { ClassRoutine, SectionSwapRequest } from "@/types/admin";
import {
  DAYS_LIST,
  resolveClassroomLink,
  WEEKLY_ROUTINE_DATA,
  type ScheduleSlot,
} from "@/components/routine/routineData";
import { computeWeekInfo } from "@/components/admin/routine/adminRoutineData";
import { RoutineHeaderControls } from "@/components/routine/RoutineHeaderControls";
import { RoutineDailyList } from "@/components/routine/RoutineDailyList";
import { RoutineSidebar } from "@/components/routine/RoutineSidebar";
import { WeeklyMatrixView } from "@/components/routine/WeeklyMatrixView";
import {
  CalendarSyncModal,
  SwapRequestModal,
  type SwapCourseOption,
} from "@/components/routine/RoutineModals";

function parseTimeMinutes(raw: string): number {
  const m = raw.trim().match(/^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$/i);
  if (!m) return Number.MAX_SAFE_INTEGER;
  let h = parseInt(m[1], 10);
  const min = parseInt(m[2], 10);
  const mer = m[3]?.toUpperCase();
  if (mer === "PM" && h < 12) h += 12;
  if (mer === "AM" && h === 12) h = 0;
  return h * 60 + min;
}

const DAYS_OF_WEEK = [
  "Sunday",
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
];

const ICS_BYDAY = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"] as const;

function parseTimeToIcsHHMM(rawTime: string): string {
  const trimmed = rawTime.trim().toUpperCase();
  const ampmMatch = trimmed.match(/^(\d{1,2}):(\d{2})\s*(AM|PM)$/);
  if (ampmMatch) {
    let h = parseInt(ampmMatch[1], 10);
    const m = parseInt(ampmMatch[2], 10);
    if (ampmMatch[3] === "PM" && h < 12) h += 12;
    if (ampmMatch[3] === "AM" && h === 12) h = 0;
    return `${String(h).padStart(2, "0")}${String(m).padStart(2, "0")}00`;
  }
  const h24Match = trimmed.match(/^(\d{1,2}):(\d{2})/);
  if (h24Match) {
    const h = Math.min(23, Math.max(0, parseInt(h24Match[1], 10)));
    const m = Math.min(59, Math.max(0, parseInt(h24Match[2], 10)));
    return `${String(h).padStart(2, "0")}${String(m).padStart(2, "0")}00`;
  }
  return "090000";
}

function nextDateForWeekday(dayIndex: number): string {
  const now = new Date();
  const current = now.getDay();
  const delta = (dayIndex - current + 7) % 7;
  const target = new Date(now.getFullYear(), now.getMonth(), now.getDate() + delta);
  const yyyy = target.getFullYear();
  const mm = String(target.getMonth() + 1).padStart(2, "0");
  const dd = String(target.getDate()).padStart(2, "0");
  return `${yyyy}${mm}${dd}`;
}

function escapeIcsText(value: string): string {
  return value
    .replace(/\\/g, "\\\\")
    .replace(/;/g, "\\;")
    .replace(/,/g, "\\,")
    .replace(/\r?\n/g, "\\n");
}

function mapAdminSlotToScheduleSlot(r: ClassRoutine, idx: number): ScheduleSlot {
  const isLab =
    r.room.toLowerCase().includes("lab") ||
    r.subject_code.toLowerCase().includes("lab");
  const materialsHref = `/materials?course=${encodeURIComponent(r.subject_code)}`;
  const classroomLink = resolveClassroomLink(r.subject_code, r.meeting_url);
  return {
    id: r.id || `admin-slot-${idx}`,
    startTime: r.start_time,
    endTime: r.end_time,
    courseCode: r.subject_code,
    courseTitle: r.subject_title,
    status: "upcoming",
    statusText: "Scheduled",
    instructorName: r.teacher_name,
    room: r.room,
    metaTopic: `${isLab ? "Lab Practical" : "Theory"} • ${r.section || "Sec A"}`,
    isLab,
    meetingUrl: r.meeting_url ?? null,
    secondaryAction: { label: "Course Materials", icon: FolderOpen, href: materialsHref },
    primaryAction: {
      label: classroomLink.isExternal ? "Join Class" : "View Materials",
      icon: ExternalLink,
      href: classroomLink.href,
    },
  };
}

export default function RoutinePage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const isLive = supabaseSyncBridge.isLive() && !isDemoMode;
  const [syncTick, setSyncTick] = useState(0);
  const [maintenanceLocked, setMaintenanceLocked] = useState(
    () => readAdminSettings().maintenanceMode && currentUser?.role !== "admin"
  );
  const departments = useMemo(() => {
    void syncTick;
    return adminService.getDepartments();
  }, [syncTick]);
  const programs = useMemo(() => {
    void syncTick;
    return adminService.getPrograms();
  }, [syncTick]);
  const subjects = useMemo(() => {
    void syncTick;
    return adminService.getSubjects();
  }, [syncTick]);
  const student = useMemo(
    () =>
      resolveStudentIdentity(
        currentUser,
        isDemoMode,
        departments,
        programs,
        subjects
      ),
    [currentUser, departments, isDemoMode, programs, subjects]
  );

  const [activeWorkingDays, setActiveWorkingDays] = useState<string[]>(() =>
    getActiveWorkingDayFullNames()
  );
  const [selectedDay, setSelectedDay] = useState<string>(() => {
    const working = getActiveWorkingDayFullNames();
    const todayName = DAYS_OF_WEEK[new Date().getDay()];
    return working.includes(todayName) ? todayName : working[0] || "Sunday";
  });
  const [weekOffset, setWeekOffset] = useState(0);
  const weekInfo = useMemo(() => computeWeekInfo(weekOffset), [weekOffset]);
  const [viewMode, setViewMode] = useState<"daily" | "weekly">("daily");
  const [filterType, setFilterType] = useState<"all" | "theory" | "lab">("all");
  const [isCalendarModalOpen, setIsCalendarModalOpen] = useState(false);
  const [isSwapModalOpen, setIsSwapModalOpen] = useState(false);
  const [calendarSyncSuccess, setCalendarSyncSuccess] = useState(false);
  const [swapSubmitted, setSwapSubmitted] = useState(false);
  const [swapSubmitting, setSwapSubmitting] = useState(false);
  const [swapRequests, setSwapRequests] = useState<SectionSwapRequest[]>([]);
  const [cancellingSwapId, setCancellingSwapId] = useState<string | null>(null);
  const [adminRoutines, setAdminRoutines] = useState<ClassRoutine[]>([]);
  const [attendanceRecords, setAttendanceRecords] = useState<SyncAttendanceRecordRow[]>([]);
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone: ToastTone;
  }>({
    open: false,
    message: "",
    tone: "success",
  });

  const loadRoutines = useCallback(() => {
    try {
      const routines = adminService.getRoutines();
      setAdminRoutines(routines);
    } catch {
      // ignore
    }
  }, []);

  useEffect(() => {
    void adminService.hydrateFromSupabase().then((h) => {
      if (h) setSyncTick((v) => v + 1);
    });
    void advisingService.hydrateFromSupabase().then(() => {
      setSyncTick((v) => v + 1);
    });
    if (isLive && currentUser?.id) {
      void supabaseSyncBridge
        .fetchAttendanceRecords({
          studentProfileId: currentUser.id,
          limit: 500,
        })
        .then((rows) => setAttendanceRecords(rows));
    }
    queueMicrotask(() => {
      loadRoutines();
    });

    const handleUpdate = () => {
      setSyncTick((v) => v + 1);
      loadRoutines();
    };
    const syncMaintenance = () => {
      setMaintenanceLocked(
        readAdminSettings().maintenanceMode && currentUser?.role !== "admin"
      );
      const nextWorking = getActiveWorkingDayFullNames();
      setActiveWorkingDays(nextWorking);
      setSelectedDay((prev) =>
        nextWorking.includes(prev) ? prev : nextWorking[0] || "Sunday"
      );
    };
    syncMaintenance();
    window.addEventListener("unicampus:routines-updated", handleUpdate);
    window.addEventListener("unicampus:departments-updated", handleUpdate);
    window.addEventListener("unicampus:advising-updated", handleUpdate);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, handleUpdate);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncMaintenance);
    window.addEventListener("storage", handleUpdate);
    window.addEventListener("storage", syncMaintenance);
    return () => {
      window.removeEventListener("unicampus:routines-updated", handleUpdate);
      window.removeEventListener("unicampus:departments-updated", handleUpdate);
      window.removeEventListener("unicampus:advising-updated", handleUpdate);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, handleUpdate);
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncMaintenance);
      window.removeEventListener("storage", handleUpdate);
      window.removeEventListener("storage", syncMaintenance);
    };
  }, [currentUser?.id, isLive, currentUser?.role, loadRoutines]);

  const currentUserProfileId = currentUser?.id;
  const currentUserId = currentUserProfileId || "default";

  const loadSwapRequests = useCallback(async () => {
    if (isLive && currentUserProfileId) {
      const rows = await supabaseSyncBridge.fetchSectionSwapRequests({
        studentProfileId: currentUserProfileId,
      });
      setSwapRequests(rows);
      return;
    }
    try {
      const storageKey = `unicampus:routine-swap-requests:${currentUserId}`;
      const raw = localStorage.getItem(storageKey);
      const parsed = raw ? JSON.parse(raw) : [];
      if (Array.isArray(parsed)) {
        setSwapRequests(parsed as SectionSwapRequest[]);
      }
    } catch {
      // ignore storage errors
    }
  }, [currentUserId, currentUserProfileId, isLive]);

  useEffect(() => {
    queueMicrotask(() => {
      void loadSwapRequests();
    });
    if (!isLive || !currentUserProfileId) return;
    const client = getSupabaseClient();
    if (!client) return;

    const channel = client
      .channel(`unicampus-student-swaps-${currentUserProfileId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "section_swap_requests",
          filter: `student_profile_id=eq.${currentUserProfileId}`,
        },
        () => {
          void loadSwapRequests();
        }
      )
      .subscribe();

    return () => {
      void client.removeChannel(channel);
    };
  }, [currentUserProfileId, isLive, loadSwapRequests]);

  // Filter published routines to this student's approved advising courses/sections or department, semester & section
  const studentRoutines = useMemo(() => {
    void syncTick;
    if (!isLive) return adminRoutines;

    const approvedSubmission = advisingService.getStudentSubmission(student.studentId);
    if (
      approvedSubmission &&
      approvedSubmission.status === "approved" &&
      approvedSubmission.items.length > 0
    ) {
      const approvedRoutines = adminRoutines.filter((r) =>
        approvedSubmission.items.some(
          (item) =>
            (normalizeCourseCode(item.courseCode) || item.courseCode.trim().toUpperCase()) ===
              (normalizeCourseCode(r.subject_code) || r.subject_code.trim().toUpperCase()) &&
            matchesSectionName(r.section, item.sectionId)
        )
      );
      if (approvedRoutines.length > 0) return approvedRoutines;
    }

    const deptName = student.departmentName.toLowerCase();
    const deptCode = student.departmentCode.toLowerCase();
    const semName = student.semester.toLowerCase();

    const deptMatched = adminRoutines.filter((r) => {
      const rDept = (r.department_name || "").toLowerCase();
      return (
        !rDept ||
        rDept === deptName ||
        rDept === deptCode ||
        rDept.includes(deptCode) ||
        deptName.includes(rDept)
      );
    });

    const semMatched = deptMatched.filter((r) => {
      const rSem = (r.semester_name || "").toLowerCase();
      return !rSem || rSem === semName || rSem.includes(semName.split(" ")[0]);
    });

    const basePool = semMatched.length > 0 ? semMatched : deptMatched;
    const targetSection = student.sectionName?.trim();
    if (
      targetSection &&
      targetSection.toLowerCase() !== "all" &&
      targetSection.toLowerCase() !== "all sections"
    ) {
      return basePool.filter((r) => matchesSectionName(r.section, targetSection));
    }
    return basePool;
  }, [
    adminRoutines,
    isLive,
    student.departmentCode,
    student.departmentName,
    student.sectionName,
    student.semester,
    student.studentId,
    syncTick,
  ]);

  const activeDaySlots = useMemo(() => {
    const dayAdminSlots = studentRoutines.filter(
      (r) => DAYS_OF_WEEK[r.day_of_week] === selectedDay
    );
    let rawSlots: ScheduleSlot[];

    if (isLive) {
      rawSlots = dayAdminSlots
        .map(mapAdminSlotToScheduleSlot)
        .sort((a, b) => parseTimeMinutes(a.startTime) - parseTimeMinutes(b.startTime));
    } else if (dayAdminSlots.length > 0) {
      const mapped = dayAdminSlots.map(mapAdminSlotToScheduleSlot);
      const defaultSlots = WEEKLY_ROUTINE_DATA[selectedDay] || [];
      const breakSlot = defaultSlots.find((s) => s.isBreak);
      rawSlots = breakSlot
        ? [...mapped, breakSlot].sort(
            (a, b) => parseTimeMinutes(a.startTime) - parseTimeMinutes(b.startTime)
          )
        : mapped;
    } else {
      rawSlots = WEEKLY_ROUTINE_DATA[selectedDay] || [];
    }

    const targetIso = weekInfo.dayIsoDates[selectedDay] || "";
    const withAttendance = rawSlots.map((slot) => {
      if (slot.isBreak || !slot.courseCode || !targetIso) return slot;
      const normCode = normalizeCourseCode(slot.courseCode);
      const rec = attendanceRecords.find((r) => {
        if (normalizeCourseCode(r.courseCode || "") !== normCode) return false;
        const d = r.attendanceDate || r.dateStr || "";
        return d.startsWith(targetIso);
      });
      if (!rec || rec.status === "unscanned") return slot;
      const label =
        rec.status === "present"
          ? "Present"
          : rec.status === "late"
          ? "Late"
          : rec.status === "excused"
          ? "Excused"
          : "Absent";
      return {
        ...slot,
        status:
          rec.status === "present" || rec.status === "excused"
            ? ("completed" as const)
            : slot.status,
        statusText: label,
      };
    });

    if (filterType === "theory") {
      return withAttendance.filter((s) => s.isBreak || (!s.isLab && s.courseCode));
    }
    if (filterType === "lab") {
      return withAttendance.filter((s) => s.isBreak || s.isLab);
    }
    return withAttendance;
  }, [attendanceRecords, studentRoutines, isLive, selectedDay, filterType, weekInfo.dayIsoDates]);

  const dayCounts = useMemo(() => {
    const counts: Record<string, number> = {};
    for (const day of DAYS_LIST) {
      const adminCount = studentRoutines.filter(
        (r) => DAYS_OF_WEEK[r.day_of_week] === day
      ).length;
      if (isLive) {
        counts[day] = adminCount;
      } else {
        counts[day] =
          adminCount > 0
            ? adminCount
            : (WEEKLY_ROUTINE_DATA[day] || []).filter((s) => !s.isBreak).length;
      }
    }
    return counts;
  }, [isLive, studentRoutines]);

  const icsEvents = useMemo(() => {
    if (isLive || studentRoutines.length > 0) {
      return studentRoutines.map((r, idx) => ({
        uid: r.id || `slot-${idx}`,
        dayIndex:
          r.day_of_week >= 0 && r.day_of_week <= 6 ? r.day_of_week : 1,
        startTime: r.start_time,
        endTime: r.end_time,
        courseCode: r.subject_code,
        section: r.section || student.sectionName,
        summary: `${r.subject_code}: ${r.subject_title}`,
        location: r.room,
        description: `Instructor: ${r.teacher_name} | Section: ${r.section || student.sectionName}`,
      }));
    }
    if (!isDemoMode) return [];
    const demoEvents: {
      uid: string;
      dayIndex: number;
      startTime: string;
      endTime: string;
      courseCode: string;
      section: string;
      summary: string;
      location: string;
      description: string;
    }[] = [];
    for (const [dayName, slots] of Object.entries(WEEKLY_ROUTINE_DATA)) {
      const dayIndex = DAYS_OF_WEEK.indexOf(dayName);
      if (dayIndex < 0) continue;
      for (const s of slots) {
        if (s.isBreak || !s.courseCode) continue;
        demoEvents.push({
          uid: s.id,
          dayIndex,
          startTime: s.startTime,
          endTime: s.endTime,
          courseCode: s.courseCode,
          section: student.sectionName || "Section A",
          summary: `${s.courseCode}: ${s.courseTitle || ""}`,
          location: s.room || "Campus",
          description: `Instructor: ${s.instructorName || "Faculty"} | ${s.metaTopic || ""}`,
        });
      }
    }
    return demoEvents;
  }, [isDemoMode, isLive, student.sectionName, studentRoutines]);

  const swapCourseOptions = useMemo<SwapCourseOption[]>(() => {
    if (icsEvents.length === 0) return [];
    const seen = new Set<string>();
    return icsEvents
      .filter((ev) => {
        if (seen.has(ev.uid)) return false;
        seen.add(ev.uid);
        return true;
      })
      .map((ev) => ({
        value: ev.uid,
        label: `${ev.summary} (${DAYS_OF_WEEK[ev.dayIndex]} ${ev.startTime})`,
        courseCode: ev.courseCode,
        section: ev.section,
        departmentId: student.departmentId || null,
      }));
  }, [icsEvents, student.departmentId]);

  const handleNotify = useCallback((message: string, tone: ToastTone = "success") => {
    setToast({ open: true, message, tone });
  }, []);

  const handlePrint = useCallback(() => {
    window.print();
  }, []);

  const handleSyncCalendar = useCallback(() => {
    if (icsEvents.length === 0) {
      handleNotify("No published class schedule slots available to export.", "warning");
      return;
    }

    const dtStamp = new Date()
      .toISOString()
      .replace(/[-:]/g, "")
      .replace(/\.\d{3}Z$/, "Z");

    const lines: string[] = [
      "BEGIN:VCALENDAR",
      "VERSION:2.0",
      "PRODID:-//UniCampus//Academic Routine//EN",
      "CALSCALE:GREGORIAN",
      "METHOD:PUBLISH",
      `X-WR-CALNAME:${escapeIcsText(`${student.departmentCode} ${student.semester} Routine`)}`,
      "X-WR-TIMEZONE:Asia/Dhaka",
    ];

    for (const ev of icsEvents) {
      const dateStr = nextDateForWeekday(ev.dayIndex);
      const startHHMM = parseTimeToIcsHHMM(ev.startTime);
      const endHHMM = parseTimeToIcsHHMM(ev.endTime);
      const byDay = ICS_BYDAY[ev.dayIndex] || "MO";
      lines.push(
        "BEGIN:VEVENT",
        `UID:${escapeIcsText(ev.uid)}@unicampus.edu`,
        `DTSTAMP:${dtStamp}`,
        `DTSTART;TZID=Asia/Dhaka:${dateStr}T${startHHMM}`,
        `DTEND;TZID=Asia/Dhaka:${dateStr}T${endHHMM}`,
        `RRULE:FREQ=WEEKLY;BYDAY=${byDay}`,
        `SUMMARY:${escapeIcsText(ev.summary)}`,
        `LOCATION:${escapeIcsText(ev.location)}`,
        `DESCRIPTION:${escapeIcsText(ev.description)}`,
        "BEGIN:VALARM",
        "TRIGGER:-PT10M",
        "ACTION:DISPLAY",
        `DESCRIPTION:${escapeIcsText(`Upcoming class: ${ev.summary}`)}`,
        "END:VALARM",
        "END:VEVENT"
      );
    }

    lines.push("END:VCALENDAR");

    const blob = new Blob([lines.join("\r\n")], {
      type: "text/calendar;charset=utf-8",
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `unicampus_routine_${(student.departmentCode || "class").toLowerCase()}.ics`;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    URL.revokeObjectURL(url);

    setCalendarSyncSuccess(true);
    handleNotify(`Downloaded ${icsEvents.length} weekly classes as .ics calendar file.`);
    setTimeout(() => {
      setCalendarSyncSuccess(false);
      setIsCalendarModalOpen(false);
    }, 1800);
  }, [handleNotify, icsEvents, student.departmentCode, student.semester]);

  const handleSwapSubmit = useCallback(
    async (payload: {
      courseSlot: string;
      courseCode?: string;
      currentSection?: string;
      departmentId?: string | null;
      proposedTime: string;
      reason: string;
    }) => {
      if (maintenanceLocked) {
        handleNotify(
          "Maintenance mode is active. Swap proposals are temporarily paused.",
          "warning"
        );
        return;
      }

      const courseCode =
        payload.courseCode ||
        payload.courseSlot.split(/\s+/)[0]?.toUpperCase() ||
        "COURSE";
      const currentSection = payload.currentSection || student.sectionName || "Section A";

      setSwapSubmitting(true);
      try {
        if (isLive && currentUser?.id) {
          const created = await supabaseSyncBridge.createSectionSwapRequest({
            studentProfileId: currentUser.id,
            studentId: student.studentId,
            studentName: student.name,
            departmentId: payload.departmentId ?? student.departmentId ?? null,
            courseCode,
            currentSection,
            requestedSlot: payload.proposedTime,
            reason: payload.reason,
          });
          if (!created) {
            handleNotify("Unable to submit swap request. Please try again.", "danger");
            return;
          }
          setSwapRequests((prev) => [created, ...prev]);
        } else {
          const nowIso = new Date().toISOString();
          const demoItem: SectionSwapRequest = {
            id: `swap-${Date.now()}`,
            student_profile_id: currentUserId,
            student_id: student.studentId,
            student_name: student.name,
            department_id: student.departmentId || null,
            course_code: courseCode,
            current_section: currentSection,
            requested_slot: payload.proposedTime,
            reason: payload.reason,
            status: "pending",
            reviewed_by: null,
            reviewer_note: null,
            reviewed_at: null,
            created_at: nowIso,
            updated_at: nowIso,
          };
          setSwapRequests((prev) => {
            const next = [demoItem, ...prev];
            try {
              localStorage.setItem(
                `unicampus:routine-swap-requests:${currentUserId}`,
                JSON.stringify(next)
              );
            } catch {
              // ignore storage errors
            }
            return next;
          });
        }

        setSwapSubmitted(true);
        handleNotify("Reschedule & swap proposal submitted for review.");
        setTimeout(() => {
          setSwapSubmitted(false);
          setIsSwapModalOpen(false);
        }, 1600);
      } finally {
        setSwapSubmitting(false);
      }
    },
    [
      currentUser?.id,
      currentUserId,
      handleNotify,
      isLive,
      maintenanceLocked,
      student.departmentId,
      student.name,
      student.sectionName,
      student.studentId,
    ]
  );

  const handleCancelSwapRequest = useCallback(
    async (id: string) => {
      if (maintenanceLocked) {
        handleNotify("Maintenance mode is active. Actions are paused.", "warning");
        return;
      }
      setCancellingSwapId(id);
      try {
        if (isLive) {
          const ok = await supabaseSyncBridge.deleteSectionSwapRequest(id);
          if (!ok) {
            handleNotify("Unable to cancel swap request.", "danger");
            return;
          }
          setSwapRequests((prev) => prev.filter((item) => item.id !== id));
        } else {
          setSwapRequests((prev) => {
            const next = prev.filter((item) => item.id !== id);
            try {
              localStorage.setItem(
                `unicampus:routine-swap-requests:${currentUserId}`,
                JSON.stringify(next)
              );
            } catch {
              // ignore
            }
            return next;
          });
        }
        handleNotify("Pending swap request cancelled.");
      } finally {
        setCancellingSwapId(null);
      }
    },
    [currentUserId, handleNotify, isLive, maintenanceLocked]
  );

  return (
    <div className="w-full space-y-4 pb-8">
      {/* 1. Top Header & Separated Controls */}
      <RoutineHeaderControls
        selectedDay={selectedDay}
        onSelectDay={setSelectedDay}
        viewMode={viewMode}
        onChangeViewMode={setViewMode}
        filterType={filterType}
        onChangeFilterType={setFilterType}
        onPrint={handlePrint}
        onOpenCalendarModal={() => setIsCalendarModalOpen(true)}
        departmentName={student.departmentName}
        sectionName={student.sectionName}
        semesterLabel={student.semester}
        dayCounts={dayCounts}
        activeDays={activeWorkingDays}
        weekOffset={weekOffset}
        onChangeWeekOffset={setWeekOffset}
        weekRangeLabel={weekInfo.rangeLabel}
        dayDates={weekInfo.dayShortDates}
      />

      {/* 2. Main Content View Area */}
      {viewMode === "daily" ? (
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
          <RoutineDailyList
            selectedDay={weekInfo.dayFullLabels[selectedDay] || selectedDay}
            activeDaySlots={activeDaySlots}
            onOpenSwapModal={() => {
              if (maintenanceLocked) {
                handleNotify(
                  "Maintenance mode is active. Swap proposals are temporarily paused.",
                  "warning"
                );
                return;
              }
              setIsSwapModalOpen(true);
            }}
            onNotify={handleNotify}
          />
          <RoutineSidebar
            departmentId={student.departmentId}
            departmentName={student.departmentName}
            isLive={isLive}
            onNotify={handleNotify}
          />
        </div>
      ) : (
        <WeeklyMatrixView
          selectedDay={selectedDay}
          routines={studentRoutines}
          departmentLabel={student.departmentCode}
          semesterLabel={student.semester}
          activeDays={activeWorkingDays}
        />
      )}

      {/* 2b. Student Section Swap / Reschedule Requests Tracker */}
      {swapRequests.length > 0 && (
        <section className="rounded-2xl bg-surface border border-line p-5 space-y-3 print:hidden">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              <Clock className="w-4 h-4 text-brand shrink-0" aria-hidden="true" />
              <h2 className="text-sm font-semibold text-fg">
                My Reschedule &amp; Swap Requests
              </h2>
            </div>
            <span className="text-xs text-fg-muted tabular-nums">
              {swapRequests.length} {swapRequests.length === 1 ? "request" : "requests"}
            </span>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
            {swapRequests.map((req) => (
              <div
                key={req.id}
                className="p-3.5 rounded-xl bg-surface-2 border border-line space-y-2"
              >
                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <div className="flex items-center gap-2 flex-wrap">
                      <span className="font-mono text-xs font-semibold text-brand">
                        {req.course_code}
                      </span>
                      <span className="text-xs text-fg-muted">{req.current_section}</span>
                    </div>
                    <p className="text-xs font-semibold text-fg mt-0.5">
                      Requested: {req.requested_slot}
                    </p>
                  </div>
                  <Badge
                    variant={
                      req.status === "approved"
                        ? "success"
                        : req.status === "rejected"
                        ? "danger"
                        : "warning"
                    }
                  >
                    {req.status === "approved"
                      ? "Approved"
                      : req.status === "rejected"
                      ? "Rejected"
                      : "Pending"}
                  </Badge>
                </div>

                <p className="text-xs text-fg-muted line-clamp-2">{req.reason}</p>

                {req.reviewer_note && (
                  <p className="text-xs text-fg bg-surface border border-line rounded-lg px-2.5 py-1.5">
                    <span className="font-semibold">Committee Note: </span>
                    {req.reviewer_note}
                  </p>
                )}

                {req.status === "pending" && (
                  <div className="flex justify-end pt-1">
                    <Button
                      type="button"
                      variant="ghost"
                      size="sm"
                      className="min-h-[44px] text-danger"
                      disabled={maintenanceLocked || cancellingSwapId === req.id}
                      onClick={() => void handleCancelSwapRequest(req.id)}
                      leftIcon={<Trash2 className="w-3.5 h-3.5" />}
                    >
                      {cancellingSwapId === req.id ? "Cancelling..." : "Cancel Request"}
                    </Button>
                  </div>
                )}
              </div>
            ))}
          </div>
        </section>
      )}

      {/* 3. Modals */}
      <CalendarSyncModal
        open={isCalendarModalOpen}
        syncSuccess={calendarSyncSuccess}
        onClose={() => setIsCalendarModalOpen(false)}
        onSync={handleSyncCalendar}
        targetEmail={student.email}
        eventCount={icsEvents.length}
        semesterLabel={student.semester}
      />
      <SwapRequestModal
        open={isSwapModalOpen}
        submitted={swapSubmitted}
        submitting={swapSubmitting}
        isDemoMode={!isLive}
        onClose={() => setIsSwapModalOpen(false)}
        onSubmit={(payload) => void handleSwapSubmit(payload)}
        courseOptions={swapCourseOptions}
        maintenanceLocked={maintenanceLocked}
      />
      <Toast
        open={toast.open}
        tone={toast.tone}
        message={toast.message}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />
    </div>
  );
}
