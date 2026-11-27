"use client";

import { useState, useMemo, useCallback, useEffect } from "react";
import { FolderOpen, ExternalLink } from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  readAdminSettings,
} from "@/lib/adminSettings";
import { adminService } from "@/lib/services/adminService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import { Toast, type ToastTone } from "@/components/ui/Toast";
import type { ClassRoutine } from "@/types/admin";
import {
  DAYS_LIST,
  WEEKLY_ROUTINE_DATA,
  type ScheduleSlot,
} from "@/components/routine/routineData";
import { RoutineHeaderControls } from "@/components/routine/RoutineHeaderControls";
import { RoutineDailyList } from "@/components/routine/RoutineDailyList";
import { RoutineSidebar } from "@/components/routine/RoutineSidebar";
import { WeeklyMatrixView } from "@/components/routine/WeeklyMatrixView";
import {
  CalendarSyncModal,
  SwapRequestModal,
} from "@/components/routine/RoutineModals";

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
    secondaryAction: { label: "Course Materials", icon: FolderOpen, href: "/materials" },
    primaryAction: { label: "Classroom Link", icon: ExternalLink, href: "#" },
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
  const student = useMemo(
    () => resolveStudentIdentity(currentUser, isDemoMode, departments),
    [currentUser, isDemoMode, departments]
  );

  const [selectedDay, setSelectedDay] = useState<string>("Monday");
  const [viewMode, setViewMode] = useState<"daily" | "weekly">("daily");
  const [filterType, setFilterType] = useState<"all" | "theory" | "lab">("all");
  const [isCalendarModalOpen, setIsCalendarModalOpen] = useState(false);
  const [isSwapModalOpen, setIsSwapModalOpen] = useState(false);
  const [calendarSyncSuccess, setCalendarSyncSuccess] = useState(false);
  const [swapSubmitted, setSwapSubmitted] = useState(false);
  const [adminRoutines, setAdminRoutines] = useState<ClassRoutine[]>([]);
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
    };
    syncMaintenance();
    window.addEventListener("unicampus:routines-updated", handleUpdate);
    window.addEventListener("unicampus:departments-updated", handleUpdate);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncMaintenance);
    window.addEventListener("storage", handleUpdate);
    window.addEventListener("storage", syncMaintenance);
    return () => {
      window.removeEventListener("unicampus:routines-updated", handleUpdate);
      window.removeEventListener("unicampus:departments-updated", handleUpdate);
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncMaintenance);
      window.removeEventListener("storage", handleUpdate);
      window.removeEventListener("storage", syncMaintenance);
    };
  }, [currentUser?.role, loadRoutines]);

  // Filter published routines to this student's department & semester
  const studentRoutines = useMemo(() => {
    if (!isLive) return adminRoutines;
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

    return semMatched.length > 0 ? semMatched : deptMatched;
  }, [adminRoutines, isLive, student.departmentCode, student.departmentName, student.semester]);

  const activeDaySlots = useMemo(() => {
    const dayAdminSlots = studentRoutines.filter(
      (r) => DAYS_OF_WEEK[r.day_of_week] === selectedDay
    );
    let rawSlots: ScheduleSlot[];

    if (isLive) {
      rawSlots = dayAdminSlots
        .map(mapAdminSlotToScheduleSlot)
        .sort((a, b) => a.startTime.localeCompare(b.startTime));
    } else if (dayAdminSlots.length > 0) {
      const mapped = dayAdminSlots.map(mapAdminSlotToScheduleSlot);
      const defaultSlots = WEEKLY_ROUTINE_DATA[selectedDay] || [];
      const breakSlot = defaultSlots.find((s) => s.isBreak);
      rawSlots = breakSlot
        ? [...mapped, breakSlot].sort((a, b) => a.startTime.localeCompare(b.startTime))
        : mapped;
    } else {
      rawSlots = WEEKLY_ROUTINE_DATA[selectedDay] || [];
    }

    if (filterType === "theory") {
      return rawSlots.filter((s) => s.isBreak || (!s.isLab && s.courseCode));
    }
    if (filterType === "lab") {
      return rawSlots.filter((s) => s.isBreak || s.isLab);
    }
    return rawSlots;
  }, [studentRoutines, isLive, selectedDay, filterType]);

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
        summary: `${r.subject_code} — ${r.subject_title}`,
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
          summary: `${s.courseCode} — ${s.courseTitle || ""}`,
          location: s.room || "Campus",
          description: `Instructor: ${s.instructorName || "Faculty"} | ${s.metaTopic || ""}`,
        });
      }
    }
    return demoEvents;
  }, [isDemoMode, isLive, student.sectionName, studentRoutines]);

  const swapCourseOptions = useMemo(() => {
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
      }));
  }, [icsEvents]);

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

  const currentUserId = currentUser?.id || "default";

  const handleSwapSubmit = useCallback(
    (payload: { courseSlot: string; proposedTime: string; reason: string }) => {
      if (maintenanceLocked) {
        handleNotify(
          "Maintenance mode is active. Swap proposals are temporarily paused.",
          "warning"
        );
        return;
      }
      try {
        const storageKey = `unicampus:routine-swap-requests:${currentUserId}`;
        const existingRaw = localStorage.getItem(storageKey);
        const existing = existingRaw ? JSON.parse(existingRaw) : [];
        const next = [
          {
            id: `swap-${Date.now()}`,
            studentId: student.studentId,
            courseSlot: payload.courseSlot,
            proposedTime: payload.proposedTime,
            reason: payload.reason,
            submittedAt: new Date().toISOString(),
            status: "submitted",
          },
          ...(Array.isArray(existing) ? existing : []),
        ];
        localStorage.setItem(storageKey, JSON.stringify(next));
      } catch {
        // ignore storage errors
      }
      setSwapSubmitted(true);
      handleNotify("Reschedule proposal logged for review.");
      setTimeout(() => {
        setSwapSubmitted(false);
        setIsSwapModalOpen(false);
      }, 1800);
    },
    [currentUserId, handleNotify, maintenanceLocked, student.studentId]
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
      />

      {/* 2. Main Content View Area */}
      {viewMode === "daily" ? (
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
          <RoutineDailyList
            selectedDay={selectedDay}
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
          routines={isLive ? studentRoutines : undefined}
          departmentLabel={student.departmentCode}
          semesterLabel={student.semester}
        />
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
        onClose={() => setIsSwapModalOpen(false)}
        onSubmit={handleSwapSubmit}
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
