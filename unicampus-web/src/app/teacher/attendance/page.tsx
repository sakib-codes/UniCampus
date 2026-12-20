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
  getTodayAttendanceDateKey,
  hasStoredSession,
  isRoutineSlotLiveNow,
  normalizeAttendanceSection,
  pickLiveOrNextTeachingSlot,
  resolveSelectionOnCourseChange,
  resolveSelectionOnSectionChange,
  resolveTeacherAssignedSlots,
  StudentRosterRecord,
  AttendanceStatus as AttendanceState,
  ActiveAttendanceSession,
} from "@/lib/attendanceService";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import { advisingService } from "@/lib/services/advisingService";
import { bdEducationService } from "@/lib/services/bdEducationService";
import {
  isUuid,
  supabaseSyncBridge,
  type SyncAttendanceRecordUpsert,
  type SyncStudentInquiry,
} from "@/lib/supabase/syncBridge";
import { getSupabaseClient } from "@/lib/supabase/client";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { Badge, Button, Toast } from "@/components/ui";
import {
  SessionConfigBar,
  AttendanceQrHub,
  AttendanceRosterPanel,
  AttendanceStickyFooter,
} from "@/components/teacher/attendance";

const WEEKDAY_SHORT = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

export default function TeacherAttendancePage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [dataRevision, setDataRevision] = useState(0);
  const [lockdownToastOpen, setLockdownToastOpen] = useState(false);
  const [actionToast, setActionToast] = useState<{ open: boolean; message: string; tone: "success" | "danger" | "warning" }>({
    open: false,
    message: "",
    tone: "success",
  });

  const faculty = useMemo(() => {
    void dataRevision;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects(),
      adminService.getPrograms()
    );
  }, [currentUser, isDemoMode, dataRevision]);

  const assignedSlots = useMemo(() => {
    void dataRevision;
    return resolveTeacherAssignedSlots({
      routines: adminService.getRoutines(),
      subjects: adminService.getSubjects(faculty.departmentId || undefined),
      teacherId: faculty.id,
      teacherName: faculty.name,
      departmentId: faculty.departmentId,
    });
  }, [dataRevision, faculty.departmentId, faculty.id, faculty.name]);

  const courseOptions = useMemo(() => {
    void dataRevision;
    if (assignedSlots.length > 0) {
      const seen = new Map<string, string>();
      for (const s of assignedSlots) {
        if (!seen.has(s.courseCode)) seen.set(s.courseCode, s.courseTitle);
      }
      return Array.from(seen.entries()).map(([code, title]) => ({
        code,
        title,
      }));
    }
    const subjects = adminService.getSubjects(faculty.departmentId || undefined);
    const mine = subjects.filter(
      (s) =>
        (faculty.id && s.assigned_teacher_id === faculty.id) ||
        faculty.courses.includes(s.code)
    );
    const pool = mine.length > 0 ? mine : subjects;
    return pool.map((s) => ({ code: s.code, title: s.title }));
  }, [assignedSlots, dataRevision, faculty.courses, faculty.departmentId, faculty.id]);

  const sectionOptions = useMemo(() => {
    void dataRevision;
    if (assignedSlots.length > 0) {
      const uniqueAssigned = Array.from(
        new Set(assignedSlots.map((s) => normalizeAttendanceSection(s.section)))
      ).sort();
      if (uniqueAssigned.length > 0) {
        return uniqueAssigned.map((sec) => ({ value: sec, label: sec }));
      }
    }
    const baseSections = ["Section A", "Section B", "Section C"];
    const dynamicSections = bdEducationService
      .getSections(faculty.departmentId || undefined)
      .map((s) => normalizeAttendanceSection(s.section_name));
    const unique = Array.from(new Set([...baseSections, ...dynamicSections]));
    return unique.map((sec) => ({
      value: sec,
      label: sec,
    }));
  }, [assignedSlots, dataRevision, faculty.departmentId]);

  const [selectedCourseCode, setSelectedCourseCode] = useState<string>(
    () => courseOptions[0]?.code || ""
  );
  const [selectedSectionName, setSelectedSectionName] = useState<string>(
    () => sectionOptions[0]?.value || "Section A"
  );
  const [urlQueryApplied, setUrlQueryApplied] = useState(false);
  const autoSelectedInitialRef = useRef(false);

  // Auto-select the teacher's live or next assigned slot once hydrated (unless URL params overrode it)
  useEffect(() => {
    if (!urlQueryApplied || autoSelectedInitialRef.current || assignedSlots.length === 0) {
      return;
    }
    if (typeof window !== "undefined") {
      const sp = new URLSearchParams(window.location.search);
      if (sp.get("course") || sp.get("section")) {
        autoSelectedInitialRef.current = true;
        return;
      }
    }
    const best = pickLiveOrNextTeachingSlot(assignedSlots).slot;
    if (best) {
      autoSelectedInitialRef.current = true;
      queueMicrotask(() => {
        setSelectedCourseCode(best.courseCode);
        setSelectedSectionName(normalizeAttendanceSection(best.section));
      });
    }
  }, [assignedSlots, urlQueryApplied]);

  const handleSelectSection = useCallback(
    (nextSection: string) => {
      const resolved = resolveSelectionOnSectionChange(
        assignedSlots,
        nextSection,
        selectedCourseCode
      );
      setSelectedSectionName(resolved.section);
      if (resolved.courseCode !== selectedCourseCode) {
        setSelectedCourseCode(resolved.courseCode);
      }
      if (resolved.autoMatched) {
        setActionToast({
          open: true,
          tone: "success",
          message: `Auto-selected ${resolved.courseCode} assigned to you for ${resolved.section}.`,
        });
      }
    },
    [assignedSlots, selectedCourseCode]
  );

  const handleSelectCourse = useCallback(
    (nextCourse: string) => {
      const resolved = resolveSelectionOnCourseChange(
        assignedSlots,
        nextCourse,
        selectedSectionName
      );
      setSelectedCourseCode(resolved.courseCode);
      if (resolved.section !== selectedSectionName) {
        setSelectedSectionName(resolved.section);
      }
    },
    [assignedSlots, selectedSectionName]
  );

  const activeCourseObj =
    courseOptions.find(
      (c) => c.code.toUpperCase() === selectedCourseCode.toUpperCase()
    ) || courseOptions[0];

  const selectedCourse = activeCourseObj?.code || "";
  const courseName = activeCourseObj?.title || "";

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

    return "Classroom";
  }, [
    dataRevision,
    faculty.departmentId,
    faculty.departmentName,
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

  // Timer & Routine-Aware QR Rotation
  const [countdown, setCountdown] = useState(15);
  const [nowTick, setNowTick] = useState(0);
  const [manualRotationOverride, setManualRotationOverride] = useState<
    "start" | "pause" | null
  >(null);
  const [copiedPin, setCopiedPin] = useState(false);

  // Check clock every 15s so QR auto-starts when class routine begins and auto-stops when it ends
  useEffect(() => {
    const t = setInterval(() => setNowTick((v) => v + 1), 15000);
    return () => clearInterval(t);
  }, []);

  // Reset manual override whenever teacher switches course/section
  useEffect(() => {
    queueMicrotask(() => setManualRotationOverride(null));
  }, [activeSessionKey]);

  const { activeRoutineSlot, nextRoutineSlot, anyLiveTeacherSlot } = useMemo(() => {
    void dataRevision;
    void nowTick;
    const allRoutines = adminService.getRoutines();
    const routines = allRoutines.filter((r) => {
      if (r.subject_code.toUpperCase() !== selectedCourse.toUpperCase()) return false;
      if (
        r.section &&
        normalizeAttendanceSection(r.section) !== selectedSectionName
      ) {
        return false;
      }
      return true;
    });

    const now = new Date();
    const active = routines.find((r) => isRoutineSlotLiveNow(r, now)) || null;
    const next = routines[0] || null;

    const myName = faculty.name.trim().toLowerCase();
    const anyLive =
      allRoutines.find((r) => {
        if (!isRoutineSlotLiveNow(r, now)) return false;
        const tid = (r.teacher_id || "").trim();
        const tName = (r.teacher_name || "").trim().toLowerCase();
        return (
          (isUuid(faculty.id) && tid === faculty.id) ||
          (myName.length > 0 && tName === myName)
        );
      }) || null;

    return {
      activeRoutineSlot: active,
      nextRoutineSlot: next,
      anyLiveTeacherSlot: anyLive,
    };
  }, [dataRevision, faculty.id, faculty.name, nowTick, selectedCourse, selectedSectionName]);

  const hasActiveRoutineSlot = Boolean(activeRoutineSlot);
  const isRotating = isDemoMode
    ? manualRotationOverride !== "pause"
    : hasActiveRoutineSlot && manualRotationOverride !== "pause";

  const [qrDataUrl, setQrDataUrl] = useState<string>("");
  const [recentCheckIn, setRecentCheckIn] = useState<StudentRosterRecord | null>(null);

  // Status & Save State
  const [saveSuccess, setSaveSuccess] = useState(false);
  const [correctionRequests, setCorrectionRequests] = useState<SyncStudentInquiry[]>([]);
  const [processingCorrectionId, setProcessingCorrectionId] = useState<string | null>(null);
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

  // Strictly auto-stop broadcasting when scheduled class ends & auto-switch to next live slot if available
  const prevWasLiveSlotRef = useRef(false);
  useEffect(() => {
    if (isDemoMode || !urlQueryApplied) return;
    if (hasActiveRoutineSlot) {
      prevWasLiveSlotRef.current = true;
      return;
    }

    if (prevWasLiveSlotRef.current) {
      prevWasLiveSlotRef.current = false;
      const stoppedSession = {
        ...sessionRef.current,
        isLive: false,
        isRotating: false,
        expiresAt: 0,
      };
      queueMicrotask(() => {
        setSession(stoppedSession);
        setManualRotationOverride(null);
      });
      if (!isMaintenanceLocked && supabaseSyncBridge.isLive()) {
        void saveActiveSession(stoppedSession, roster);
      }
    }

    if (anyLiveTeacherSlot) {
      const nextCode = anyLiveTeacherSlot.subject_code.trim().toUpperCase();
      const nextSec = normalizeAttendanceSection(
        anyLiveTeacherSlot.section || selectedSectionName
      );
      if (nextCode && (nextCode !== selectedCourse || nextSec !== selectedSectionName)) {
        queueMicrotask(() => {
          setSelectedCourseCode(nextCode);
          setSelectedSectionName(nextSec);
          setManualRotationOverride(null);
        });
      }
    }
  }, [
    anyLiveTeacherSlot,
    hasActiveRoutineSlot,
    isDemoMode,
    isMaintenanceLocked,
    roster,
    selectedCourse,
    selectedSectionName,
    urlQueryApplied,
  ]);

  const sessionDate = useMemo(() => {
    return `Today, ${new Date().toLocaleDateString("en-US", {
      month: "short",
      day: "numeric",
      year: "numeric",
    })}`;
  }, []);

  const sessionTopic = useMemo(() => {
    return selectedCourse ? `${selectedCourse}: ${courseName}` : courseName;
  }, [courseName, selectedCourse]);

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

  const hasHydratedAdminRef = useRef(false);

  // Hydrate admin subjects/profiles/sections & advising on mount
  useEffect(() => {
    hasHydratedAdminRef.current = true;
    void Promise.all([
      adminService.hydrateFromSupabase(),
      advisingService.hydrateFromSupabase(),
      bdEducationService.hydrateFromSupabase(),
    ]).then(() => {
      setDataRevision((v) => v + 1);
    });
    const bump = () => setDataRevision((v) => v + 1);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    window.addEventListener("unicampus:departments-updated", bump);
    return () => {
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:departments-updated", bump);
    };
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

        const liveRoster = buildLiveRosterFromProfiles(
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
          totalEnrolled: liveRoster.length,
        });

        return { nextSession: freshSession, nextRoster: liveRoster };
      };

      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        if (!hasHydratedAdminRef.current) {
          hasHydratedAdminRef.current = true;
          await adminService.hydrateFromSupabase();
        }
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
        const scopedNow = hasActiveRoutineSlot
          ? nextSession
          : { ...nextSession, isLive: false, isRotating: false, expiresAt: 0 };
        setSession(scopedNow);
        setRoster(nextRoster);
        setCountdown(15);
        setCurrentPage(1);
        setRecentCheckIn(null);
        if (!isMaintenanceLocked && hasActiveRoutineSlot) {
          await saveActiveSession(scopedNow, nextRoster);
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
    hasActiveRoutineSlot,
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

  const loadCorrectionRequests = useCallback(async () => {
    if (isDemoMode || !supabaseSyncBridge.isLive()) return;
    const rows = await supabaseSyncBridge.fetchStudentInquiries({
      teacherProfileId: isUuid(faculty.id) ? faculty.id : undefined,
    });
    const pending = rows.filter((r) => {
      if (r.status !== "open") return false;
      const subj = (r.subject || "").toLowerCase();
      const msg = (r.message || "").toLowerCase();
      const isCorrection =
        subj.includes("attendance correction") ||
        subj.includes("correction") ||
        msg.includes("attendance correction");
      if (!isCorrection) return false;
      if (!selectedCourse) return true;
      return (
        !r.teacherProfileId ||
        r.teacherProfileId === faculty.id ||
        r.courseCode.toUpperCase() === selectedCourse.toUpperCase()
      );
    });
    setCorrectionRequests(pending);
  }, [faculty.id, isDemoMode, selectedCourse]);

  useEffect(() => {
    queueMicrotask(() => {
      void loadCorrectionRequests();
    });
    if (isDemoMode || !supabaseSyncBridge.isLive()) return;
    const client = getSupabaseClient();
    if (!client) return;
    const ch = client
      .channel(`teacher-attendance-corrections-${faculty.id || "all"}`)
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "student_inquiries" },
        () => {
          void loadCorrectionRequests();
        }
      )
      .subscribe();
    return () => {
      void client.removeChannel(ch);
    };
  }, [faculty.id, isDemoMode, loadCorrectionRequests]);

  const handleDecideCorrection = useCallback(
    async (req: SyncStudentInquiry, decision: "present" | "excused" | "decline") => {
      if (isMaintenanceLocked) {
        setLockdownToastOpen(true);
        return;
      }
      setProcessingCorrectionId(req.id);
      try {
        if (decision === "present" || decision === "excused") {
          const targetSession = sessionRef.current;
          const dateMatch = `${req.subject} ${req.message}`.match(/\b(20\d{2}-\d{2}-\d{2})\b/);
          const attendanceDate = dateMatch ? dateMatch[1] : getTodayAttendanceDateKey();
          const courseCode = (req.courseCode || targetSession.courseCode || selectedCourse).toUpperCase();
          const sessionId =
            courseCode === targetSession.courseCode.toUpperCase()
              ? targetSession.dbSessionId || activeSessionKey
              : buildAttendanceSessionKey(courseCode, selectedSectionName, attendanceDate);

          if (!isDemoMode && supabaseSyncBridge.isLive() && isUuid(req.studentProfileId)) {
            await supabaseSyncBridge.upsertAttendanceRecords([
              {
                sessionId,
                sessionRunId: targetSession.sessionId,
                departmentId: faculty.departmentId || null,
                courseCode,
                courseTitle: targetSession.courseName || courseCode,
                section: normalizeAttendanceSection(selectedSectionName),
                dateStr: attendanceDate,
                attendanceDate,
                studentProfileId: req.studentProfileId,
                studentId: req.studentId || req.studentProfileId,
                studentName: req.studentName,
                status: decision,
                checkInMethod: "MANUAL",
                checkInTime: new Date().toLocaleTimeString(),
              },
            ]);
            const client = getSupabaseClient();
            if (client) {
              try {
                await client
                  .from("absent_alerts")
                  .update({ acknowledged: true })
                  .eq("student_profile_id", req.studentProfileId)
                  .ilike("course_code", courseCode);
              } catch {
                // non-blocking
              }
            }
            await supabaseSyncBridge.replyToStudentInquiry(
              req.id,
              decision === "present"
                ? `Approved: attendance updated to Present for ${courseCode}.`
                : `Approved: attendance updated to Excused for ${courseCode}.`
            );
            await supabaseSyncBridge.approveMedicalInquiry(req.id);
          }

          if (courseCode === targetSession.courseCode.toUpperCase()) {
            setRoster((prev) =>
              prev.map((row) =>
                row.id === req.studentProfileId ||
                (req.studentId && row.studentId.toLowerCase() === req.studentId.toLowerCase())
                  ? { ...row, status: decision, checkInMethod: "MANUAL" }
                  : row
              )
            );
          }
          setCorrectionRequests((prev) => prev.filter((item) => item.id !== req.id));
          setActionToast({
            open: true,
            tone: "success",
            message: `${req.studentName} marked ${decision === "present" ? "Present" : "Excused"}.`,
          });
        } else {
          if (!isDemoMode && supabaseSyncBridge.isLive()) {
            await supabaseSyncBridge.replyToStudentInquiry(
              req.id,
              `Declined: attendance correction request for ${req.courseCode} could not be approved.`
            );
          }
          setCorrectionRequests((prev) => prev.filter((item) => item.id !== req.id));
          setActionToast({
            open: true,
            tone: "warning",
            message: `Declined correction request from ${req.studentName}.`,
          });
        }
      } finally {
        setProcessingCorrectionId(null);
      }
    },
    [
      activeSessionKey,
      faculty.departmentId,
      isDemoMode,
      isMaintenanceLocked,
      selectedCourse,
      selectedSectionName,
    ]
  );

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
    if (!isDemoMode && !activeRoutineSlot) {
      setActionToast({
        open: true,
        tone: "warning",
        message: "QR attendance is only available during your scheduled class time.",
      });
      return;
    }
    const updated = rotateToken(activeSessionKey);
    setSession(updated);
    setCountdown(15);
  }, [activeRoutineSlot, activeSessionKey, isDemoMode, isMaintenanceLocked]);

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
    if (!isDemoMode && !activeRoutineSlot) {
      setActionToast({
        open: true,
        tone: "warning",
        message: "Cannot start QR outside scheduled class hours. It activates automatically at class time.",
      });
      return;
    }
    setManualRotationOverride(isRotating ? "pause" : "start");
  }, [activeRoutineSlot, isDemoMode, isMaintenanceLocked, isRotating]);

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
      if (s.status === "unscanned") {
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
      `${selectedCourse || "Attendance"}_${getTodayAttendanceDateKey()}.csv`
    );
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
  }, [roster, selectedCourse, selectedSectionName, sessionDate]);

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

  const totalEnrolled = roster.length;
  const presentCount = useMemo(
    () => roster.filter((s) => s.status === "present").length,
    [roster]
  );
  const lateCount = useMemo(
    () => roster.filter((s) => s.status === "late").length,
    [roster]
  );
  const checkedInCount = useMemo(
    () => presentCount + lateCount,
    [presentCount, lateCount]
  );
  const explicitlyAbsentCount = useMemo(
    () => roster.filter((s) => s.status === "absent").length,
    [roster]
  );
  const unscannedCount = useMemo(
    () => roster.filter((s) => s.status === "unscanned").length,
    [roster]
  );
  const remainingCount = unscannedCount;
  const absentCount = explicitlyAbsentCount;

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
        onSelectCourse={handleSelectCourse}
        sectionOptions={sectionOptions}
        onSelectSection={handleSelectSection}
      />

      {/* 2. MAIN SPLIT WORKSPACE (QR HUB / LIVE ROSTER TABLE) - BALANCED HEIGHTS */}
      <section className="grid grid-cols-1 lg:grid-cols-12 gap-5 lg:items-stretch">
        {/* LEFT SECTION: LIVE QR CHECK-IN HUB */}
        <div className="lg:col-span-5 flex flex-col gap-3">
          {!isDemoMode && activeRoutineSlot && (
            <div className="rounded-xl bg-success-light border border-success/30 px-3.5 py-2.5 text-xs text-success font-medium">
              Live Class Match: {activeRoutineSlot.subject_code} ({normalizeAttendanceSection(activeRoutineSlot.section || selectedSectionName)}) · {activeRoutineSlot.start_time} – {activeRoutineSlot.end_time}
            </div>
          )}
          {!isDemoMode && !activeRoutineSlot && (
            <div className="rounded-xl bg-surface-2 border border-line px-3.5 py-2.5 text-xs text-fg-muted">
              {isRotating
                ? "Manual QR session active outside scheduled class hours."
                : nextRoutineSlot
                ? `QR paused: no active class right now (Scheduled ${WEEKDAY_SHORT[nextRoutineSlot.day_of_week] || ""} ${nextRoutineSlot.start_time} – ${nextRoutineSlot.end_time}).`
                : "QR paused: no scheduled class routine is active right now. Auto-starts at class time."}
            </div>
          )}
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
            lockedOutsideSchedule={!isDemoMode && !activeRoutineSlot}
            scheduleHint={
              nextRoutineSlot
                ? `Next scheduled class: ${WEEKDAY_SHORT[nextRoutineSlot.day_of_week] || ""} ${nextRoutineSlot.start_time} – ${nextRoutineSlot.end_time}.`
                : "No scheduled class slot is active right now."
            }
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

      {/* Pending Attendance Correction Requests */}
      {correctionRequests.length > 0 && (
        <section className="rounded-2xl bg-surface border border-line p-5 space-y-4">
          <div className="flex items-center justify-between gap-2 pb-3 border-b border-line">
            <div>
              <h2 className="text-sm font-semibold text-fg">
                Pending Attendance Correction Requests
              </h2>
              <p className="text-xs text-fg-muted mt-0.5">
                Review student requests to update absent or late records.
              </p>
            </div>
            <Badge variant="warning">{correctionRequests.length} pending</Badge>
          </div>

          <div className="space-y-3">
            {correctionRequests.map((req) => {
              const busy = processingCorrectionId === req.id;
              return (
                <div
                  key={req.id}
                  className="rounded-xl bg-canvas border border-line p-4 flex flex-col sm:flex-row sm:items-center sm:justify-between gap-3"
                >
                  <div className="min-w-0 space-y-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="text-sm font-semibold text-fg">
                        {req.studentName}
                      </span>
                      {req.studentId && (
                        <span className="text-xs font-mono text-fg-muted">
                          {req.studentId}
                        </span>
                      )}
                      <Badge variant="brand">{req.courseCode}</Badge>
                    </div>
                    <p className="text-xs font-medium text-fg">{req.subject}</p>
                    <p className="text-xs text-fg-muted">{req.message}</p>
                  </div>
                  <div className="flex flex-wrap items-center gap-2 shrink-0">
                    <Button
                      variant="primary"
                      size="sm"
                      className="min-h-[44px]"
                      disabled={busy}
                      onClick={() => void handleDecideCorrection(req, "present")}
                    >
                      Approve Present
                    </Button>
                    <Button
                      variant="secondary"
                      size="sm"
                      className="min-h-[44px]"
                      disabled={busy}
                      onClick={() => void handleDecideCorrection(req, "excused")}
                    >
                      Excused
                    </Button>
                    <Button
                      variant="ghost"
                      size="sm"
                      className="min-h-[44px] text-danger"
                      disabled={busy}
                      onClick={() => void handleDecideCorrection(req, "decline")}
                    >
                      Decline
                    </Button>
                  </div>
                </div>
              );
            })}
          </div>
        </section>
      )}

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
      <Toast
        open={actionToast.open}
        tone={actionToast.tone}
        message={actionToast.message}
        onClose={() => setActionToast((prev) => ({ ...prev, open: false }))}
        durationMs={3500}
      />
    </div>
  );
}
