"use client";

import { useState, useEffect, useCallback, useMemo, useRef } from "react";
import QRCode from "qrcode";
import {
  getActiveSession,
  rotateToken,
  subscribeToAttendance,
  getRoster,
  saveRoster,
  saveActiveSession,
  hydrateAttendanceFromSupabase,
  broadcastAttendanceEvent,
  buildAttendanceSessionKey,
  buildLiveRosterFromProfiles,
  createCourseSession,
  createDefaultSession,
  DEFAULT_INITIAL_ROSTER,
  getTodayAttendanceDateKey,
  hasStoredSession,
  normalizeAttendanceSection,
  StudentRosterRecord,
  AttendanceStatus as AttendanceState,
  ActiveAttendanceSession,
} from "@/lib/attendanceService";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import { CANONICAL_COURSES } from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";
import { advisingService } from "@/lib/services/advisingService";
import { bdEducationService } from "@/lib/services/bdEducationService";
import {
  isUuid,
  supabaseSyncBridge,
  type SyncAttendanceRecordUpsert,
} from "@/lib/supabase/syncBridge";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { Toast } from "@/components/ui";
import {
  SessionConfigBar,
  AttendanceQrHub,
  AttendanceRosterPanel,
  AttendanceStickyFooter,
} from "@/components/teacher/attendance";

export default function TeacherAttendancePage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [dataRevision, setDataRevision] = useState(0);
  const [lockdownToastOpen, setLockdownToastOpen] = useState(false);

  const faculty = useMemo(() => {
    void dataRevision;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects()
    );
  }, [currentUser, isDemoMode, dataRevision]);

  const courseOptions = useMemo(() => {
    void dataRevision;
    if (isDemoMode) {
      return [
        { code: "CSE-3101", title: CANONICAL_COURSES["CSE-3101"].title },
        { code: "CSE-4109", title: CANONICAL_COURSES["CSE-4109"].title },
        { code: "CSE-3102", title: CANONICAL_COURSES["CSE-3102"].title },
      ];
    }
    const subjects = adminService.getSubjects(faculty.departmentId || undefined);
    const mine = subjects.filter(
      (s) =>
        (faculty.id && s.assigned_teacher_id === faculty.id) ||
        faculty.courses.includes(s.code)
    );
    const pool = mine.length > 0 ? mine : subjects;
    return pool.length > 0
      ? pool.map((s) => ({ code: s.code, title: s.title }))
      : [{ code: "CSE-3101", title: "Design & Analysis of Algorithms" }];
  }, [dataRevision, faculty.courses, faculty.departmentId, faculty.id, isDemoMode]);

  const sectionOptions = useMemo(() => {
    void dataRevision;
    const baseSections = ["Section A", "Section B", "Section C"];
    const dynamicSections = bdEducationService
      .getSections(faculty.departmentId || undefined)
      .map((s) => normalizeAttendanceSection(s.section_name));
    const unique = Array.from(new Set([...baseSections, ...dynamicSections]));
    return unique.map((sec) => ({
      value: sec,
      label:
        isDemoMode && sec === "Section A"
          ? "Section A (3rd Year • 6th Semester)"
          : sec,
    }));
  }, [dataRevision, faculty.departmentId, isDemoMode]);

  const [selectedCourseCode, setSelectedCourseCode] = useState<string>(
    () => courseOptions[0]?.code || "CSE-3101"
  );
  const [selectedSectionName, setSelectedSectionName] = useState<string>("Section A");
  const [urlQueryApplied, setUrlQueryApplied] = useState(false);

  const activeCourseObj =
    courseOptions.find(
      (c) => c.code.toUpperCase() === selectedCourseCode.toUpperCase()
    ) || courseOptions[0];

  const selectedCourse = activeCourseObj?.code || "CSE-3101";
  const courseName = activeCourseObj?.title || "Design & Analysis of Algorithms";

  const activeSessionKey = useMemo(
    () => buildAttendanceSessionKey(selectedCourse, selectedSectionName),
    [selectedCourse, selectedSectionName]
  );

  const resolvedRoom = useMemo(() => {
    void dataRevision;
    const routines = adminService.getRoutines();
    const matchingRoutine = routines.find(
      (r) =>
        r.subject_code.toUpperCase() === selectedCourse.toUpperCase() &&
        (!faculty.departmentName || r.department_name === faculty.departmentName)
    ) || routines.find((r) => r.subject_code.toUpperCase() === selectedCourse.toUpperCase());
    if (matchingRoutine?.room) return matchingRoutine.room;

    const secMatch = bdEducationService
      .getSections(faculty.departmentId || undefined)
      .find(
        (s) =>
          normalizeAttendanceSection(s.section_name) === selectedSectionName
      );
    if (secMatch?.room_number) return secMatch.room_number;

    return isDemoMode ? "Room 402" : "Classroom";
  }, [
    dataRevision,
    faculty.departmentId,
    faculty.departmentName,
    isDemoMode,
    selectedCourse,
    selectedSectionName,
  ]);

  const [session, setSession] = useState<ActiveAttendanceSession>(() =>
    getActiveSession(activeSessionKey)
  );
  const [roster, setRoster] = useState<StudentRosterRecord[]>(() =>
    getRoster(
      activeSessionKey,
      faculty.departmentId,
      selectedCourse,
      selectedSectionName
    )
  );
  const [searchQuery, setSearchQuery] = useState("");
  const [filterTab, setFilterTab] = useState<"all" | "checked_in" | "absent">("all");
  const [currentPage, setCurrentPage] = useState(1);

  // Timer & QR Rotation
  const [countdown, setCountdown] = useState(15);
  const [isRotating, setIsRotating] = useState(true);
  const [copiedPin, setCopiedPin] = useState(false);
  const [qrDataUrl, setQrDataUrl] = useState<string>("");
  const [recentCheckIn, setRecentCheckIn] = useState<StudentRosterRecord | null>(null);

  // Status & Save State
  const [saveSuccess, setSaveSuccess] = useState(false);
  const [lastAutoSaveSeconds, setLastAutoSaveSeconds] = useState(4);
  const [themeMode, setThemeMode] = useState<"light" | "dark">(() => {
    if (typeof document === "undefined") return "light";
    return document.documentElement.classList.contains("dark") ? "dark" : "light";
  });

  // Refs to read latest session/roster cleanly inside callbacks
  const sessionRef = useRef(session);
  useEffect(() => {
    sessionRef.current = session;
  }, [session]);

  const sessionDate = useMemo(() => {
    if (isDemoMode && selectedCourse === "CSE-3101" && selectedSectionName === "Section A") {
      return "Today, Oct 22, 2026 (10:00 AM)";
    }
    return `Today, ${new Date().toLocaleDateString("en-US", {
      month: "short",
      day: "numeric",
      year: "numeric",
    })}`;
  }, [isDemoMode, selectedCourse, selectedSectionName]);

  const sessionTopic = useMemo(() => {
    if (isDemoMode && selectedCourse === "CSE-3101" && selectedSectionName === "Section A") {
      return "Lecture 09: Shortest Paths & Dijkstra's Algorithm";
    }
    return `${selectedCourse}: ${courseName}`;
  }, [courseName, isDemoMode, selectedCourse, selectedSectionName]);

  // Read ?course= and ?section= from window.location.search on mount (Next.js 16 static build safe)
  useEffect(() => {
    if (typeof window === "undefined") return;
    const params = new URLSearchParams(window.location.search);
    const courseParam = params.get("course");
    const sectionParam = params.get("section");

    queueMicrotask(() => {
      if (courseParam && courseParam.trim()) {
        setSelectedCourseCode(courseParam.trim().toUpperCase());
      }
      if (sectionParam && sectionParam.trim()) {
        setSelectedSectionName(normalizeAttendanceSection(sectionParam));
      }
      setUrlQueryApplied(true);
    });
  }, []);

  // Hydrate admin subjects/profiles/sections & advising on mount
  useEffect(() => {
    void Promise.all([
      adminService.hydrateFromSupabase(),
      advisingService.hydrateFromSupabase(),
      bdEducationService.hydrateFromSupabase(),
    ]).then(() => {
      setDataRevision((v) => v + 1);
    });
  }, []);

  // Track theme changes for dynamic QR color contrast
  useEffect(() => {
    if (typeof document === "undefined") return;
    const observer = new MutationObserver(() => {
      const darkNow = document.documentElement.classList.contains("dark");
      setThemeMode(darkNow ? "dark" : "light");
    });
    observer.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["class"],
    });
    return () => observer.disconnect();
  }, []);

  // Generate dynamic QR code data URL whenever session token or theme changes
  useEffect(() => {
    if (!session.currentToken) return;

    let darkColor = "#14141B";
    let lightColor = "#FFFFFF";
    if (typeof window !== "undefined") {
      const computed = window.getComputedStyle(document.documentElement);
      const fg = computed.getPropertyValue("--fg").trim();
      const surface = computed.getPropertyValue("--surface").trim();
      if (fg) darkColor = fg;
      if (surface) lightColor = surface;
    }

    QRCode.toDataURL(session.currentToken, {
      width: 360,
      margin: 1,
      color: {
        dark: darkColor,
        light: lightColor,
      },
      errorCorrectionLevel: "M",
    })
      .then((url) => {
        setQrDataUrl(url);
      })
      .catch((err) => {
        console.error("Failed to generate QR data URL:", err);
      });
  }, [session.currentToken, themeMode]);

  // Initialize or switch attendance session whenever activeSessionKey changes
  useEffect(() => {
    if (!urlQueryApplied) return;
    let cancelled = false;

    const initOrSwitchSession = async () => {
      const buildFresh = (): {
        nextSession: ActiveAttendanceSession;
        nextRoster: StudentRosterRecord[];
      } => {
        if (
          isDemoMode &&
          selectedCourse === "CSE-3101" &&
          selectedSectionName === "Section A"
        ) {
          const def = createDefaultSession();
          return {
            nextSession: {
              ...def,
              dbSessionId: activeSessionKey,
              room: resolvedRoom,
            },
            nextRoster: DEFAULT_INITIAL_ROSTER,
          };
        }

        const liveRoster = isDemoMode
          ? DEFAULT_INITIAL_ROSTER.map((s) => ({
              ...s,
              rankBadge: selectedSectionName,
              status: "unscanned" as const,
              checkInTime: "--:--:--",
              checkInMethod: "--" as const,
            }))
          : buildLiveRosterFromProfiles(
              faculty.departmentId,
              selectedCourse,
              selectedSectionName
            );

        const freshSession = createCourseSession({
          courseCode: selectedCourse,
          courseName,
          section: selectedSectionName,
          room: resolvedRoom,
          instructor: faculty.name,
          instructorId: faculty.id || null,
          departmentId: faculty.departmentId || null,
          topic: sessionTopic,
          dateStr: sessionDate,
          totalEnrolled: isDemoMode ? 45 : liveRoster.length,
        });

        return { nextSession: freshSession, nextRoster: liveRoster };
      };

      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        await adminService.hydrateFromSupabase();
        const remote = await hydrateAttendanceFromSupabase(activeSessionKey);
        if (cancelled) return;

        if (remote) {
          setSession(remote.session);
          setRoster(remote.roster);
          setCountdown(15);
          setCurrentPage(1);
          setRecentCheckIn(null);
          return;
        }

        const { nextSession, nextRoster } = buildFresh();
        if (cancelled) return;
        setSession(nextSession);
        setRoster(nextRoster);
        setCountdown(15);
        setCurrentPage(1);
        setRecentCheckIn(null);
        if (!isMaintenanceLocked) {
          await saveActiveSession(nextSession, nextRoster);
        }
        return;
      }

      // Demo / offline mode
      if (hasStoredSession(activeSessionKey)) {
        const storedSession = getActiveSession(activeSessionKey);
        const storedRoster = getRoster(
          activeSessionKey,
          faculty.departmentId,
          selectedCourse,
          selectedSectionName
        );
        if (cancelled) return;
        setSession(storedSession);
        setRoster(storedRoster);
        setCountdown(15);
        setCurrentPage(1);
        setRecentCheckIn(null);
      } else {
        const { nextSession, nextRoster } = buildFresh();
        if (cancelled) return;
        setSession(nextSession);
        setRoster(nextRoster);
        setCountdown(15);
        setCurrentPage(1);
        setRecentCheckIn(null);
        if (!isMaintenanceLocked) {
          void saveActiveSession(nextSession, nextRoster);
        }
      }
    };

    void initOrSwitchSession();

    return () => {
      cancelled = true;
    };
  }, [
    activeSessionKey,
    courseName,
    faculty.departmentId,
    faculty.id,
    faculty.name,
    isDemoMode,
    isMaintenanceLocked,
    resolvedRoom,
    selectedCourse,
    selectedSectionName,
    sessionDate,
    sessionTopic,
    urlQueryApplied,
  ]);

  // Dynamic QR Refresh Timer - rotates token every 15s for the activeSessionKey
  useEffect(() => {
    if (!isRotating || !urlQueryApplied || isMaintenanceLocked) return;

    const interval = setInterval(() => {
      setCountdown((prev) => {
        if (prev <= 1) {
          const updated = rotateToken(activeSessionKey);
          setSession(updated);
          return 15;
        }
        return prev - 1;
      });
    }, 1000);

    return () => clearInterval(interval);
  }, [activeSessionKey, isMaintenanceLocked, isRotating, urlQueryApplied]);

  // Subscribe to real-time student check-in events scoped to activeSessionKey
  useEffect(() => {
    if (!urlQueryApplied) return;

    const unsubscribe = subscribeToAttendance(
      (event) => {
        if (event.type === "STUDENT_CHECKED_IN" && event.student) {
          setRecentCheckIn(event.student);
          setRoster(
            event.roster && event.roster.length > 0
              ? event.roster
              : getRoster(
                  activeSessionKey,
                  faculty.departmentId,
                  selectedCourse,
                  selectedSectionName
                )
          );
          if (event.session) {
            setSession(event.session);
          }
          setTimeout(() => {
            setRecentCheckIn((curr) =>
              curr?.id === event.student?.id ? null : curr
            );
          }, 5000);
        } else if (event.type === "STATUS_CHANGED" && event.roster) {
          setRoster(event.roster);
        } else if (event.type === "SESSION_UPDATE" && event.session) {
          setSession(event.session);
          if (event.roster) setRoster(event.roster);
        }
      },
      { sessionKey: activeSessionKey }
    );

    return () => {
      unsubscribe();
    };
  }, [
    activeSessionKey,
    faculty.departmentId,
    selectedCourse,
    selectedSectionName,
    urlQueryApplied,
  ]);

  // Autosave ticker simulator
  useEffect(() => {
    const timer = setInterval(() => {
      setLastAutoSaveSeconds((s) => (s >= 30 ? 2 : s + 2));
    }, 2000);
    return () => clearInterval(timer);
  }, []);

  // Sync a batch of student roster rows to `public.attendance_records` (awaiting parent session upsert first)
  const syncRecordsToDb = useCallback(
    async (
      targetSession: ActiveAttendanceSession,
      fullRoster: StudentRosterRecord[],
      rowsToPersist: StudentRosterRecord[]
    ) => {
      if (isDemoMode || !supabaseSyncBridge.isLive()) return;
      await saveActiveSession(targetSession, fullRoster);

      const profiles = adminService.getProfiles();
      const byStudentId = new Map(
        profiles
          .filter((p) => p.student_id)
          .map((p) => [p.student_id!.trim().toLowerCase(), p])
      );

      const dateKey = getTodayAttendanceDateKey();
      const upserts: SyncAttendanceRecordUpsert[] = [];

      for (const row of rowsToPersist) {
        if (row.status === "unscanned") continue;
        const matchedProfile = byStudentId.get(row.studentId.trim().toLowerCase());
        const profileUuid = isUuid(row.id)
          ? row.id
          : matchedProfile && isUuid(matchedProfile.id)
          ? matchedProfile.id
          : "";
        if (!isUuid(profileUuid)) continue;

        upserts.push({
          sessionId: targetSession.dbSessionId || activeSessionKey,
          sessionRunId: targetSession.sessionId,
          departmentId:
            targetSession.departmentId ||
            matchedProfile?.department_id ||
            faculty.departmentId ||
            null,
          courseCode: targetSession.courseCode,
          courseTitle: targetSession.courseName,
          section: targetSession.section,
          dateStr: targetSession.dateStr,
          attendanceDate: dateKey,
          studentProfileId: profileUuid,
          studentId: row.studentId,
          studentName: row.name,
          status: row.status,
          checkInMethod: row.checkInMethod,
          checkInTime: row.checkInTime,
          recordedBy: isUuid(faculty.id) ? faculty.id : null,
        });
      }

      if (upserts.length > 0) {
        await supabaseSyncBridge.upsertAttendanceRecords(upserts);
      }
    },
    [activeSessionKey, faculty.departmentId, faculty.id, isDemoMode]
  );

  // Manual QR rotate action
  const handleManualRotate = useCallback(() => {
    if (isMaintenanceLocked) {
      setLockdownToastOpen(true);
      return;
    }
    const updated = rotateToken(activeSessionKey);
    setSession(updated);
    setCountdown(15);
  }, [activeSessionKey, isMaintenanceLocked]);

  // Copy PIN action
  const handleCopyPin = useCallback(() => {
    if (typeof navigator !== "undefined" && navigator.clipboard) {
      navigator.clipboard.writeText(session.currentPin);
      setCopiedPin(true);
      setTimeout(() => setCopiedPin(false), 2000);
    }
  }, [session.currentPin]);

  // Toggle rotation
  const handleToggleRotate = useCallback(() => {
    if (isMaintenanceLocked) {
      setLockdownToastOpen(true);
      return;
    }
    setIsRotating((prev) => !prev);
  }, [isMaintenanceLocked]);

  // Update student status manually
  const handleSetStatus = useCallback(
    (studentId: string, status: AttendanceState) => {
      if (isMaintenanceLocked) {
        setLockdownToastOpen(true);
        return;
      }
      const nowStr = new Date().toLocaleTimeString("en-US", {
        hour: "2-digit",
        minute: "2-digit",
        second: "2-digit",
        hour12: true,
      });

      const updated = roster.map((s) => {
        if (s.id === studentId) {
          return {
            ...s,
            status,
            checkInTime:
              status === "absent"
                ? "--:--:--"
                : s.checkInTime === "--:--:--"
                ? nowStr
                : s.checkInTime,
            checkInMethod:
              status === "absent"
                ? ("--" as const)
                : s.checkInMethod === "--"
                ? ("MANUAL" as const)
                : s.checkInMethod,
          };
        }
        return s;
      });

      setRoster(updated);
      void saveRoster(updated, activeSessionKey, {
        skipRemoteSync: !isDemoMode && supabaseSyncBridge.isLive(),
      });

      const student = updated.find((s) => s.id === studentId);
      if (student) {
        broadcastAttendanceEvent({
          type: "STATUS_CHANGED",
          student,
          roster: updated,
          session: sessionRef.current,
          timestamp: Date.now(),
        });
        void syncRecordsToDb(sessionRef.current, updated, [student]);
      }
    },
    [activeSessionKey, isDemoMode, isMaintenanceLocked, roster, syncRecordsToDb]
  );

  // Mark all remaining unscanned students absent
  const handleMarkAllAbsent = useCallback(() => {
    if (isMaintenanceLocked) {
      setLockdownToastOpen(true);
      return;
    }
    const updated = roster.map((s) => {
      if (s.status !== "present" && s.status !== "late") {
        return {
          ...s,
          status: "absent" as const,
          checkInTime: "--:--:--",
          checkInMethod: "--" as const,
        };
      }
      return s;
    });
    setRoster(updated);
    void saveRoster(updated, activeSessionKey, {
      skipRemoteSync: !isDemoMode && supabaseSyncBridge.isLive(),
    });
    broadcastAttendanceEvent({
      type: "STATUS_CHANGED",
      roster: updated,
      session: sessionRef.current,
      timestamp: Date.now(),
    });

    const newlyAbsent = updated.filter((s) => s.status === "absent");
    void syncRecordsToDb(sessionRef.current, updated, newlyAbsent);
  }, [activeSessionKey, isDemoMode, isMaintenanceLocked, roster, syncRecordsToDb]);

  // Export CSV
  const handleExportExcel = useCallback(() => {
    const headers = [
      "Student ID",
      "Name",
      "Status",
      "Check-in Time",
      "Method",
      "Course",
      "Section",
      "Date",
    ];
    const rows = roster.map((s) => [
      s.studentId,
      s.name,
      s.status.toUpperCase(),
      s.checkInTime,
      s.checkInMethod,
      selectedCourse,
      selectedSectionName,
      sessionDate,
    ]);

    const csvContent =
      "data:text/csv;charset=utf-8," +
      [
        headers.join(","),
        ...rows.map((e) => e.map((val) => `"${val}"`).join(",")),
      ].join("\n");

    const encodedUri = encodeURI(csvContent);
    const link = document.createElement("a");
    link.setAttribute("href", encodedUri);
    link.setAttribute(
      "download",
      isDemoMode
        ? `${selectedCourse}_Attendance_Oct_22_2026.csv`
        : `${selectedCourse}_${getTodayAttendanceDateKey()}.csv`
    );
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
  }, [isDemoMode, roster, selectedCourse, selectedSectionName, sessionDate]);

  // Finalize attendance session: mark remaining unscanned as absent, persist to attendance_records, & trigger Guardian Absent Alerts
  const handleSaveFinalize = useCallback(async () => {
    if (isMaintenanceLocked) {
      setLockdownToastOpen(true);
      return;
    }
    const finalizedRoster: StudentRosterRecord[] = roster.map((s) =>
      s.status === "unscanned"
        ? {
            ...s,
            status: "absent" as const,
            checkInTime: "--:--:--",
            checkInMethod: "--" as const,
          }
        : s
    );

    setRoster(finalizedRoster);
    const currentSession = {
      ...sessionRef.current,
      dbSessionId: sessionRef.current.dbSessionId || activeSessionKey,
    };

    if (!isDemoMode && supabaseSyncBridge.isLive()) {
      await syncRecordsToDb(currentSession, finalizedRoster, finalizedRoster);
    } else {
      await saveActiveSession(currentSession, finalizedRoster);
    }

    broadcastAttendanceEvent({
      type: "STATUS_CHANGED",
      roster: finalizedRoster,
      session: currentSession,
      timestamp: Date.now(),
    });

    const absentRows = finalizedRoster.filter((r) => r.status === "absent");
    if (absentRows.length > 0) {
      const profiles = adminService.getProfiles();
      const byStudentId = new Map(
        profiles
          .filter((p) => p.student_id)
          .map((p) => [p.student_id!.toLowerCase(), p])
      );
      bdEducationService.recordAbsentAlerts(
        absentRows.map((row) => {
          const prof = byStudentId.get(row.studentId.toLowerCase());
          return {
            studentProfileId: prof?.id ?? null,
            studentId: row.studentId,
            studentName: row.name,
            guardianPhone:
              prof?.father_phone ||
              prof?.mother_phone ||
              prof?.emergency_phone ||
              null,
            departmentId: prof?.department_id ?? faculty.departmentId ?? null,
            courseCode: currentSession.courseCode,
            courseTitle: currentSession.courseName,
            dateStr: currentSession.dateStr,
            teacherName: currentSession.instructor || faculty.name,
          };
        })
      );
    }

    setSaveSuccess(true);
    setTimeout(() => setSaveSuccess(false), 3000);
  }, [
    activeSessionKey,
    faculty.departmentId,
    faculty.name,
    isDemoMode,
    isMaintenanceLocked,
    roster,
    syncRecordsToDb,
  ]);

  // Filtered Roster
  const filteredRoster = useMemo(() => {
    return roster.filter((student) => {
      if (
        filterTab === "checked_in" &&
        student.status !== "present" &&
        student.status !== "late"
      ) {
        return false;
      }
      if (filterTab === "absent" && student.status !== "absent") {
        return false;
      }

      if (searchQuery.trim()) {
        const q = searchQuery.toLowerCase().trim();
        const inName = student.name.toLowerCase().includes(q);
        const inId = student.studentId.toLowerCase().includes(q);
        return inName || inId;
      }

      return true;
    });
  }, [roster, filterTab, searchQuery]);

  // Stats (preserve canonical 45 enrolled / +35 present / +1 late in Demo Mode; use exact live roster counts in Live Mode)
  const totalEnrolled = isDemoMode ? session.totalEnrolled || 45 : roster.length;
  const presentCount = useMemo(
    () =>
      roster.filter((s) => s.status === "present").length +
      (isDemoMode ? 35 : 0),
    [isDemoMode, roster]
  );
  const lateCount = useMemo(
    () =>
      roster.filter((s) => s.status === "late").length + (isDemoMode ? 1 : 0),
    [isDemoMode, roster]
  );
  const checkedInCount = useMemo(
    () => presentCount + lateCount,
    [presentCount, lateCount]
  );
  const explicitlyAbsentCount = useMemo(
    () => roster.filter((s) => s.status === "absent").length,
    [roster]
  );
  const remainingCount = Math.max(0, totalEnrolled - checkedInCount);
  const absentCount = saveSuccess ? remainingCount : explicitlyAbsentCount;

  // Pagination
  const pageSize = 4;
  const totalPages = Math.ceil(filteredRoster.length / pageSize) || 1;
  const paginatedRoster = useMemo(
    () =>
      filteredRoster.slice(
        (currentPage - 1) * pageSize,
        currentPage * pageSize
      ),
    [filteredRoster, currentPage, pageSize]
  );

  return (
    <div className="w-full space-y-6 pb-24 sm:pb-20">
      {/* 1. TOP SESSION CONFIGURATION BAR */}
      <SessionConfigBar
        selectedCourse={selectedCourse}
        courseName={courseName}
        selectedSection={selectedSectionName}
        sessionDate={sessionDate}
        sessionTopic={sessionTopic}
        isRotating={isRotating}
        onToggleRotate={handleToggleRotate}
        courseOptions={courseOptions}
        onSelectCourse={setSelectedCourseCode}
        sectionOptions={sectionOptions}
        onSelectSection={setSelectedSectionName}
      />

      {/* 2. MAIN SPLIT WORKSPACE (QR HUB / LIVE ROSTER TABLE) - BALANCED HEIGHTS */}
      <section className="grid grid-cols-1 lg:grid-cols-12 gap-5 lg:items-stretch">
        {/* LEFT SECTION: LIVE QR CHECK-IN HUB */}
        <div className="lg:col-span-5 flex flex-col">
          <AttendanceQrHub
            session={session}
            countdown={countdown}
            isRotating={isRotating}
            qrDataUrl={qrDataUrl}
            copiedPin={copiedPin}
            onCopyPin={handleCopyPin}
            onManualRotate={handleManualRotate}
            checkedInCount={checkedInCount}
            totalEnrolled={totalEnrolled}
            presentCount={presentCount}
            lateCount={lateCount}
            remainingCount={remainingCount}
          />
        </div>

        {/* RIGHT SECTION: LIVE STUDENT ATTENDANCE ROSTER */}
        <div className="lg:col-span-7 flex flex-col">
          <AttendanceRosterPanel
            totalEnrolled={totalEnrolled}
            checkedInCount={checkedInCount}
            absentCount={explicitlyAbsentCount}
            searchQuery={searchQuery}
            onSearchChange={setSearchQuery}
            filterTab={filterTab}
            onFilterTabChange={setFilterTab}
            onMarkAllAbsent={handleMarkAllAbsent}
            recentCheckIn={recentCheckIn}
            paginatedRoster={paginatedRoster}
            onSetStatus={handleSetStatus}
            currentPage={currentPage}
            totalPages={totalPages}
            pageSize={pageSize}
            filteredRosterLength={filteredRoster.length}
            onPageChange={setCurrentPage}
            room={session.room || resolvedRoom}
          />
        </div>
      </section>

      {/* 3. STICKY BOTTOM ACTION BAR */}
      <AttendanceStickyFooter
        lastAutoSaveSeconds={lastAutoSaveSeconds}
        presentCount={presentCount}
        lateCount={lateCount}
        remainingCount={remainingCount}
        absentCount={absentCount}
        saveSuccess={saveSuccess}
        onExportExcel={handleExportExcel}
        onSaveFinalize={() => {
          void handleSaveFinalize();
        }}
      />

      <Toast
        open={lockdownToastOpen}
        tone="danger"
        message={maintenanceReason}
        onClose={() => setLockdownToastOpen(false)}
        durationMs={3500}
      />
    </div>
  );
}
