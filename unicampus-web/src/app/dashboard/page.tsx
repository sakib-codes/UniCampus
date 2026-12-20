"use client";

import { useMemo, useState, useEffect, useCallback } from "react";
import Link from "next/link";
import {
  Clock,
  ArrowRight,
  MessageSquare,
  GraduationCap,
  BookOpen,
  QrCode,
  ShieldCheck,
  Layers,
  CheckCircle2,
  AlertCircle,
  CreditCard,
  HelpCircle,
  Plus,
} from "lucide-react";
import ProfileAvatar from "@/components/common/ProfileAvatar";
import LectureScheduleCard from "@/components/common/LectureScheduleCard";
import NoticeSnippetCard from "@/components/common/NoticeSnippetCard";
import AttendanceScannerModal from "@/components/attendance/AttendanceScannerModal";
import { AcademicIdCard } from "@/components/common/AcademicIdCard";
import { IdCardStatusWidget } from "@/components/common/IdCardStatusWidget";
import { StudentInquiryModal, type InquiryTeacherOption } from "@/components/inquiries/StudentInquiryModal";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import { Collapse } from "@/components/ui/Collapse";
import { EmptyState } from "@/components/ui/EmptyState";
import { Modal } from "@/components/ui/Modal";
import { MotionItem, MotionSection, MotionStagger } from "@/components/ui/MotionSection";
import { Stat } from "@/components/ui/Stat";
import { Toast, type ToastTone } from "@/components/ui/Toast";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { getSupabaseClient } from "@/lib/supabase/client";
import {
  matchesSectionName,
  supabaseSyncBridge,
  type SyncStudentGradeRow,
  type SyncStudentInquiry,
} from "@/lib/supabase/syncBridge";
import { normalizeCourseCode } from "@/components/advising/advisingData";
import {
  fetchStudentAttendanceSummary,
  getActiveSession,
  getRoster,
  hydrateAttendanceFromSupabase,
  subscribeToAttendance,
  type ActiveAttendanceSession,
  type StudentAttendanceSummary,
  StudentRosterRecord,
} from "@/lib/attendanceService";
import { ACTIVE_TERM, CANONICAL_STUDENT } from "@/lib/canonicalCampus";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import { advisingService } from "@/lib/services/advisingService";
import { messagesService, MESSAGES_UPDATED_EVENT } from "@/lib/services/messagesService";
import {
  evaluateStudentGradesByScale,
  filterStudentPublishedGrades,
} from "@/components/progress/progressHelpers";
import { useLanguage } from "@/context/LanguageContext";
import type { Profile } from "@/types/admin";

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

interface DashboardScheduleSlot {
  courseCode: string;
  courseTitle: string;
  timeRange: string;
  room: string;
  instructorName: string;
  status: "ongoing" | "upcoming" | "scheduled" | "completed";
  statusText?: string;
  secondaryNote?: string;
  isLab?: boolean;
}

export default function DashboardPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { t } = useLanguage();
  const isLive = !isDemoMode && supabaseSyncBridge.isLive();
  const { isLocked: maintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [isAttendanceModalOpen, setIsAttendanceModalOpen] = useState(false);
  const [isIdCardModalOpen, setIsIdCardModalOpen] = useState(false);
  const [isInquiryModalOpen, setIsInquiryModalOpen] = useState(false);
  const [inquiryPrefill, setInquiryPrefill] = useState<{
    subject?: string;
    inquiryType?: "general" | "medical" | "advising";
  }>({});
  const [attendanceRecord, setAttendanceRecord] = useState<StudentRosterRecord | null>(null);
  const [checkedInSession, setCheckedInSession] = useState<ActiveAttendanceSession | null>(null);
  const [attendanceSummary, setAttendanceSummary] = useState<StudentAttendanceSummary | null>(null);
  const [liveGrades, setLiveGrades] = useState<SyncStudentGradeRow[]>([]);
  const [myInquiries, setMyInquiries] = useState<SyncStudentInquiry[]>([]);
  const [closingInquiryId, setClosingInquiryId] = useState<string | null>(null);
  const [toast, setToast] = useState<{ open: boolean; message: string; tone: ToastTone }>({
    open: false,
    message: "",
    tone: "success",
  });
  const [dataRevision, setDataRevision] = useState(0);

  useEffect(() => {
    void Promise.all([
      adminService.hydrateFromSupabase(),
      bdEducationService.hydrateFromSupabase(),
    ]).then(() => {
      setDataRevision((v) => v + 1);
    });
    const bump = () => setDataRevision((v) => v + 1);
    window.addEventListener("unicampus:profiles-updated", bump);
    window.addEventListener("unicampus:departments-updated", bump);
    window.addEventListener("unicampus:routines-updated", bump);
    window.addEventListener("unicampus:notices-updated", bump);
    window.addEventListener("unicampus:grades-updated", bump);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    window.addEventListener(MESSAGES_UPDATED_EVENT, bump);
    window.addEventListener("storage", bump);
    return () => {
      window.removeEventListener("unicampus:profiles-updated", bump);
      window.removeEventListener("unicampus:departments-updated", bump);
      window.removeEventListener("unicampus:routines-updated", bump);
      window.removeEventListener("unicampus:notices-updated", bump);
      window.removeEventListener("unicampus:grades-updated", bump);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
      window.removeEventListener(MESSAGES_UPDATED_EVENT, bump);
      window.removeEventListener("storage", bump);
    };
  }, []);

  const departments = useMemo(() => {
    void dataRevision;
    return adminService.getDepartments();
  }, [dataRevision]);

  const student = useMemo(() => {
    void dataRevision;
    return resolveStudentIdentity(
      currentUser,
      isDemoMode,
      departments,
      adminService.getPrograms(),
      adminService.getSubjects()
    );
  }, [currentUser, dataRevision, departments, isDemoMode]);
  const isGpa5 = student.gradingScale === "gpa_5";

  const inquiryTeachers = useMemo<InquiryTeacherOption[]>(() => {
    void dataRevision;
    const profiles = adminService.getProfiles();
    const teachers = profiles.filter(
      (p) => p.role === "teacher" && p.account_status !== "rejected"
    );
    if (teachers.length > 0) {
      return teachers.map((t) => ({ id: t.id, name: t.full_name }));
    }
    return [];
  }, [dataRevision]);

  const inquiryCourses = useMemo<string[]>(() => {
    void dataRevision;
    const subs = adminService.getSubjects(student.departmentId || undefined);
    if (subs.length > 0) return subs.map((s) => s.code);
    return [];
  }, [dataRevision, student.departmentId]);

  const demoInquiryStorageKey = useMemo(
    () => `unicampus:demo-inquiries:${currentUser?.id || student.studentId}`,
    [currentUser?.id, student.studentId]
  );

  const currentUserProfileId = currentUser?.id;

  const loadMyInquiries = useCallback(async () => {
    if (isLive && currentUserProfileId) {
      const rows = await supabaseSyncBridge.fetchStudentInquiries({
        studentProfileId: currentUserProfileId,
      });
      setMyInquiries(rows);
      return;
    }
    try {
      const raw = localStorage.getItem(demoInquiryStorageKey);
      const parsed = raw ? JSON.parse(raw) : [];
      if (Array.isArray(parsed)) {
        setMyInquiries(parsed as SyncStudentInquiry[]);
      }
    } catch {
      // ignore storage errors
    }
  }, [currentUserProfileId, demoInquiryStorageKey, isLive]);

  useEffect(() => {
    queueMicrotask(() => {
      void loadMyInquiries();
    });
    if (!isLive || !currentUserProfileId) return;
    const client = getSupabaseClient();
    if (!client) return;

    const channel = client
      .channel(`unicampus-student-inquiries-${currentUserProfileId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "student_inquiries",
          filter: `student_profile_id=eq.${currentUserProfileId}`,
        },
        () => {
          void loadMyInquiries();
        }
      )
      .subscribe();

    return () => {
      void client.removeChannel(channel);
    };
  }, [currentUserProfileId, isLive, loadMyInquiries]);

  const handleCloseInquiry = useCallback(
    async (inquiryId: string) => {
      if (maintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      setClosingInquiryId(inquiryId);
      try {
        if (isLive) {
          const updated = await supabaseSyncBridge.closeStudentInquiry(inquiryId);
          if (!updated) {
            setToast({
              open: true,
              tone: "danger",
              message: "Could not close inquiry.",
            });
            return;
          }
          setMyInquiries((prev) =>
            prev.map((item) => (item.id === inquiryId ? updated : item))
          );
        } else {
          setMyInquiries((prev) => {
            const next = prev.map((item) =>
              item.id === inquiryId ? { ...item, status: "closed" as const } : item
            );
            try {
              localStorage.setItem(demoInquiryStorageKey, JSON.stringify(next));
            } catch {
              // ignore
            }
            return next;
          });
        }
        setToast({ open: true, tone: "success", message: "Inquiry closed." });
      } finally {
        setClosingInquiryId(null);
      }
    },
    [demoInquiryStorageKey, isLive, maintenanceLocked, maintenanceReason]
  );

  useEffect(() => {
    const profileId = student.id || currentUser?.id;
    if (!student.studentId && !profileId) return;
    let cancelled = false;
    const loadGrades = async () => {
      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        const rows = await supabaseSyncBridge.fetchStudentGrades({
          studentId: student.studentId,
          studentProfileId: profileId,
        });
        if (!cancelled) setLiveGrades(rows);
        return;
      }
      await Promise.resolve();
      if (cancelled) return;
      let matching: SyncStudentGradeRow[] = [];
      try {
        const localRaw = localStorage.getItem("unicampus:all-student-grades");
        if (localRaw) {
          const parsed = JSON.parse(localRaw) as SyncStudentGradeRow[];
          if (Array.isArray(parsed)) {
            matching = parsed.filter(
              (g) =>
                (student.studentId && g.studentId === student.studentId) ||
                (profileId && g.studentProfileId === profileId)
            );
          }
        }
      } catch {
        // ignore storage errors
      }
      if (!cancelled) setLiveGrades(matching);
    };
    void loadGrades();
    return () => {
      cancelled = true;
    };
  }, [currentUser?.id, dataRevision, isDemoMode, student.id, student.studentId]);

  useEffect(() => {
    if (!student.id && !student.studentId && !currentUser?.id) return;
    let cancelled = false;
    void fetchStudentAttendanceSummary({
      studentProfileId: student.id || currentUser?.id,
      studentId: student.studentId,
    }).then((summary) => {
      if (!cancelled) setAttendanceSummary(summary);
    });
    return () => {
      cancelled = true;
    };
  }, [currentUser?.id, dataRevision, student.id, student.studentId]);

  const approvedSubmission = useMemo(() => {
    void dataRevision;
    if (!student.studentId) return null;
    const sub = advisingService.getStudentSubmission(student.studentId);
    return sub && sub.status === "approved" && sub.items.length > 0 ? sub : null;
  }, [dataRevision, student.studentId]);

  const liveKpis = useMemo(() => {
    void dataRevision;

    const deptSubjects = adminService.getSubjects(student.departmentId || undefined);
    const examTerms = bdEducationService.getExamTerms();
    const graded = filterStudentPublishedGrades(liveGrades, examTerms);
    const scaleEval = evaluateStudentGradesByScale(
      graded,
      deptSubjects,
      student.gradingScale,
      {
        fallbackSemesterName: student.semester,
        examTerms,
      }
    );
    const cgpa =
      scaleEval.evaluatedCount > 0 ? scaleEval.finalGpa.toFixed(2) : "—";
    const totalCredits = isGpa5
      ? 0
      : adminService.getDepartmentSemesterCount(
          student.departmentId || student.departmentCode
        ) * 18;
    const deptSemesters = adminService.getSemesters(student.departmentId || undefined);
    const targetSem = student.semester
      ? deptSemesters.find(
          (sem) => sem.name.toLowerCase() === student.semester.toLowerCase()
        )
      : undefined;
    const semSubjects = targetSem
      ? deptSubjects.filter((s) => s.semester_id === targetSem.id)
      : deptSubjects;
    const activeCourses = approvedSubmission
      ? approvedSubmission.items.length
      : semSubjects.length > 0
        ? semSubjects.length
        : deptSubjects.length;

    const attendanceDisplay =
      attendanceSummary &&
      attendanceSummary.totalClasses > 0 &&
      attendanceSummary.overallPct !== null
        ? Number.isInteger(attendanceSummary.overallPct)
          ? `${attendanceSummary.overallPct}%`
          : `${attendanceSummary.overallPct.toFixed(1)}%`
        : "—";

    return {
      cgpa,
      attendance: attendanceDisplay,
      creditsCompleted: scaleEval.completedCredits,
      passedSubjects: scaleEval.passedSubjectsCount,
      gradedCount: scaleEval.evaluatedCount,
      totalCredits,
      activeCourses,
    };
  }, [
    approvedSubmission,
    attendanceSummary,
    dataRevision,
    isGpa5,
    liveGrades,
    student.departmentCode,
    student.departmentId,
    student.gradingScale,
    student.semester,
  ]);

  const liveNotices = useMemo(() => {
    void dataRevision;
    return adminService
      .getNotices()
      .filter((n) => {
        if (n.status === "Draft" || n.status === "Archived") return false;
        const roleOk =
          n.target_role === "all" ||
          n.target_role === "student" ||
          !n.target_role;
        if (!roleOk) return false;
        if (
          n.department_id &&
          student.departmentId &&
          n.department_id !== student.departmentId
        ) {
          return false;
        }
        return true;
      })
      .slice(0, 3);
  }, [dataRevision, student.departmentId]);

  const liveConversations = useMemo(() => {
    void dataRevision;
    return messagesService
      .getConversations(currentUser, false)
      .filter((c) => c.messages.length > 0)
      .slice(0, 2);
  }, [currentUser, dataRevision]);

  const studentProfile = useMemo<Profile | null>(() => {
    void dataRevision;
    const profiles = adminService.getProfiles();
    return (
      profiles.find(
        (p) =>
          (currentUser?.id && p.id === currentUser.id) ||
          (student.studentId && p.student_id === student.studentId) ||
          (isDemoMode && (p.student_id === CANONICAL_STUDENT.studentId || p.id === "user-stud-1"))
      ) || currentUser || null
    );
  }, [dataRevision, currentUser, student.studentId, isDemoMode]);

  const scheduleSlots = useMemo<DashboardScheduleSlot[]>(() => {
    void dataRevision;
    const allLiveRoutines = adminService.getRoutines(student.departmentName, student.semester);
    if (allLiveRoutines.length === 0) return [];
    let scoped = allLiveRoutines;
    if (approvedSubmission) {
      const approvedMatches = allLiveRoutines.filter((r) =>
        approvedSubmission.items.some(
          (item) =>
            (normalizeCourseCode(item.courseCode) || item.courseCode.trim().toUpperCase()) ===
              (normalizeCourseCode(r.subject_code) || r.subject_code.trim().toUpperCase()) &&
            matchesSectionName(r.section, item.sectionId)
        )
      );
      if (approvedMatches.length > 0) scoped = approvedMatches;
    } else if (
      student.sectionName &&
      student.sectionName.toLowerCase() !== "all" &&
      student.sectionName.toLowerCase() !== "all sections"
    ) {
      scoped = allLiveRoutines.filter((r) => matchesSectionName(r.section, student.sectionName));
    }
    const todayDow = new Date().getDay();
    const todays = scoped
      .filter((r) => r.day_of_week === todayDow)
      .sort((a, b) => parseTimeMinutes(a.start_time) - parseTimeMinutes(b.start_time));
    return todays.map((r, idx) => ({
      courseCode: r.subject_code,
      courseTitle: r.subject_title,
      timeRange: `${r.start_time} - ${r.end_time}`,
      room: r.room,
      instructorName: r.teacher_name,
      status: idx === 0 ? "upcoming" : "scheduled",
      statusText: idx === 0 ? "Upcoming" : "Scheduled",
      isLab:
        r.room.toLowerCase().includes("lab") ||
        r.subject_code.toLowerCase().includes("lab"),
    }));
  }, [approvedSubmission, dataRevision, student.departmentName, student.sectionName, student.semester]);

  const ongoingClass = useMemo(
    () => scheduleSlots.find((s) => s.status === "ongoing"),
    [scheduleSlots]
  );

  const nextUpcomingClass = useMemo(
    () =>
      scheduleSlots.find(
        (s) => s.status === "upcoming" || (s.status === "scheduled" && s !== ongoingClass)
      ),
    [scheduleSlots, ongoingClass]
  );

  const greeting = useMemo(() => {
    const hour = new Date().getHours();
    if (hour < 12) return "Good morning";
    if (hour < 18) return "Good afternoon";
    return "Good evening";
  }, []);

  // Check shared real-time attendance roster on mount & subscribe to updates
  useEffect(() => {
    const matchesStudent = (s: StudentRosterRecord) =>
      (student.id && s.id === student.id) ||
      (student.studentId && s.studentId === student.studentId) ||
      (student.name && s.name.toLowerCase() === student.name.toLowerCase());

    const syncAttendanceStatus = () => {
      const roster = getRoster();
      const match = roster.find(
        (s) => matchesStudent(s) && (s.status === "present" || s.status === "late")
      );
      if (match) {
        setAttendanceRecord(match);
        setCheckedInSession((prev) => prev || getActiveSession());
      }
    };

    syncAttendanceStatus();

    if (!isDemoMode && supabaseSyncBridge.isLive()) {
      void supabaseSyncBridge.fetchLiveAttendanceSessions().then((liveSessions) => {
        for (const entry of liveSessions) {
          const roster = (entry.roster as StudentRosterRecord[]) || [];
          const match = roster.find(
            (s) => matchesStudent(s) && (s.status === "present" || s.status === "late")
          );
          if (match) {
            setAttendanceRecord(match);
            setCheckedInSession({
              ...entry.session,
              dbSessionId: entry.dbSessionId,
            } as ActiveAttendanceSession);
            break;
          }
        }
      });
    } else if (supabaseSyncBridge.isLive()) {
      void hydrateAttendanceFromSupabase().then((res) => {
        if (!res) return;
        const match = res.roster.find(
          (s) => matchesStudent(s) && (s.status === "present" || s.status === "late")
        );
        if (match) {
          setAttendanceRecord(match);
          setCheckedInSession(res.session);
        }
      });
    }

    const unsubscribe = subscribeToAttendance((event) => {
      if (event.type === "STUDENT_CHECKED_IN" && event.student) {
        if (matchesStudent(event.student)) {
          setAttendanceRecord(event.student);
          if (event.session) setCheckedInSession(event.session);
          setDataRevision((v) => v + 1);
        }
      } else if (event.type === "STATUS_CHANGED") {
        syncAttendanceStatus();
        setDataRevision((v) => v + 1);
      }
    });

    return () => {
      unsubscribe();
    };
  }, [isDemoMode, student.id, student.studentId, student.name]);

  const checkedInCourseCode =
    checkedInSession?.courseCode ||
    ongoingClass?.courseCode ||
    "Class Session";
  const checkedInRoom =
    checkedInSession?.room ||
    ongoingClass?.room ||
    "Classroom";

  const openDirectMessage = (peerName: string) => {
    window.dispatchEvent(
      new CustomEvent("open-messaging", { detail: { peerName } })
    );
  };

  return (
    <div className="w-full space-y-6 pb-6">
      {/* Official Administrative Hold Alert Banner */}
      <Collapse
        open={Boolean(studentProfile?.financial_hold || studentProfile?.academic_hold)}
        suppressStackMargin
        spacingClassName="pb-2"
      >
        {studentProfile && (
          <div className="p-4 sm:p-5 rounded-2xl bg-danger-light border border-danger/30 flex flex-col sm:flex-row sm:items-center justify-between gap-4">
            <div className="flex items-start gap-3">
              <div className="w-9 h-9 rounded-xl bg-danger text-on-brand flex items-center justify-center shrink-0 mt-0.5">
                <AlertCircle className="w-5 h-5" />
              </div>
              <div>
                <div className="flex items-center gap-2">
                  <span className="font-semibold text-sm text-danger">
                    {studentProfile.financial_hold && studentProfile.academic_hold
                      ? "Academic & Financial Administrative Hold Active"
                      : studentProfile.financial_hold
                      ? "Institutional Financial Hold Active"
                      : "Academic Administrative Hold Active"}
                  </span>
                  <span className="px-2 py-0.5 rounded text-xs font-bold bg-danger/10 text-danger border border-danger/20 uppercase tracking-wider">
                    Restricted Access
                  </span>
                </div>
                <p className="text-xs text-fg-muted mt-1 leading-relaxed">
                  {studentProfile.hold_reason ||
                    (studentProfile.financial_hold
                      ? "Outstanding dues detected on student ledger. Access to semester grade reports and registration is temporarily restricted."
                      : "Your account is on hold pending advisor review.")}
                </p>
              </div>
            </div>
            {studentProfile.financial_hold && (
              <Link
                href="/payments"
                className="min-h-[40px] px-4 py-2 rounded-xl bg-danger text-on-brand hover:bg-danger/90 text-xs font-semibold flex items-center justify-center gap-1.5 shrink-0 transition-colors shadow-xs"
              >
                <span>Review &amp; Pay Dues</span>
                <ArrowRight className="w-3.5 h-3.5" />
              </Link>
            )}
          </div>
        )}
      </Collapse>

      {/* 1. Welcome Banner Card — Primary Above-the-Fold Hero */}
      <MotionSection delay={0}>
      <section className="rounded-2xl bg-surface border border-line p-6 md:p-8 transition-colors">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-6">
          <div className="space-y-3 max-w-2xl">
            <Collapse open={Boolean(attendanceRecord)} suppressStackMargin spacingClassName="pb-2">
              {attendanceRecord && (
                <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-success-light border border-success/20 text-xs font-medium text-success">
                  <span className="w-2 h-2 rounded-full bg-success" />
                  <span>
                    Attendance recorded: <span className="font-mono">{checkedInCourseCode}</span> · <span className="tabular-nums">{attendanceRecord.checkInTime}</span> ({attendanceRecord.checkInMethod === "QR" ? "QR Scan" : "PIN"})
                  </span>
                </div>
              )}
            </Collapse>

            <div className="flex flex-wrap items-center gap-2 text-xs font-semibold text-brand font-sans">
              <span>{ACTIVE_TERM}</span>
              <span>•</span>
              <span>{student.semester}</span>
              <span>•</span>
              <span className="font-mono">{student.studentId}</span>
            </div>

            <h1 className="font-semibold text-2xl md:text-3xl tracking-tight text-fg">
              {greeting}, {student.name}
            </h1>

            {attendanceRecord ? (
              <p className="text-sm text-fg-muted leading-relaxed">
                Your attendance for{" "}
                <span className="text-success font-semibold">
                  <span className="font-mono">{checkedInCourseCode}</span> ({checkedInRoom})
                </span>{" "}
                is recorded • Next:{" "}
                <span className="text-fg font-medium">
                  {nextUpcomingClass
                    ? `${nextUpcomingClass.courseTitle} at ${nextUpcomingClass.timeRange.split(" - ")[0]}`
                    : "No more classes today"}
                </span>
              </p>
            ) : ongoingClass ? (
              <p className="text-sm text-fg-muted leading-relaxed">
                Currently in{" "}
                <span className="text-fg font-medium">
                  {ongoingClass.courseTitle} ({ongoingClass.room})
                </span>{" "}
                • Next:{" "}
                <span className="text-brand font-medium">
                  {nextUpcomingClass
                    ? `${nextUpcomingClass.courseTitle} at ${nextUpcomingClass.timeRange.split(" - ")[0]}`
                    : "None"}
                </span>
              </p>
            ) : (
              <p className="text-sm text-fg-muted leading-relaxed">
                Next class:{" "}
                <span className="text-brand font-medium">
                  {nextUpcomingClass
                    ? `${nextUpcomingClass.courseTitle} at ${nextUpcomingClass.timeRange.split(" - ")[0]}`
                    : "No scheduled classes"}
                </span>
              </p>
            )}
          </div>

          {/* Action Buttons: Primary Attendance CTA + In-Place ID Card Modal Trigger */}
          <div className="flex flex-wrap items-center gap-2.5 shrink-0 self-start md:self-center">
            <Button
              variant="secondary"
              size="md"
              onClick={() => setIsIdCardModalOpen(true)}
            >
              <CreditCard className="w-4 h-4 text-brand" />
              <span>ID Card</span>
            </Button>
            {attendanceRecord ? (
              <Button
                variant="secondary"
                size="md"
                onClick={() => setIsAttendanceModalOpen(true)}
                className="bg-success-light hover:bg-success/15 text-success border-success/25"
              >
                <CheckCircle2 className="w-4 h-4" />
                <span>Verified Pass</span>
              </Button>
            ) : (
              <Button
                variant="primary"
                size="md"
                onClick={() => setIsAttendanceModalOpen(true)}
              >
                <QrCode className="w-4 h-4" />
                <span>Scan Attendance</span>
              </Button>
            )}
          </div>
        </div>
      </section>
      </MotionSection>

      {/* Active ID Card Print Tracker (Only visible when a physical print order is in progress) */}
      <IdCardStatusWidget
        academicId={student.studentId}
        profileHref="/profile?open=id-card"
        onOpenCard={() => setIsIdCardModalOpen(true)}
      />

      {/* 2. Top Metric Stats */}
      <MotionStagger className="grid grid-cols-2 lg:grid-cols-4 gap-3 sm:gap-4" delayChildren={0.04}>
        <MotionItem>
        <Link
          href="/dashboard/progress"
          className="group block rounded-2xl bg-surface border border-line p-5 hover:border-fg-subtle/40 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand h-full"
        >
          <Stat
            label={isGpa5 ? "Current GPA" : "Current CGPA"}
            value={
              liveKpis.cgpa === "—" ? (
                <span>—</span>
              ) : (
                <>
                  <span>{liveKpis.cgpa}</span>
                  <span className="text-base font-medium ml-1 text-fg-muted">
                    {isGpa5 ? "/ 5.00" : "/ 4.00"}
                  </span>
                </>
              )
            }
            icon={
              <div className="w-10 h-10 rounded-xl flex items-center justify-center shrink-0 border border-line bg-brand-soft text-brand">
                <GraduationCap className="w-5 h-5" aria-hidden="true" />
              </div>
            }
          />
        </Link>
        </MotionItem>

        <MotionItem>
        <div className="rounded-2xl bg-surface border border-line p-5 h-full">
          <Stat
            label={t.student.attendance}
            value={liveKpis.attendance}
            icon={
              <div className="w-10 h-10 rounded-xl flex items-center justify-center shrink-0 border border-line bg-brand-soft text-brand">
                <ShieldCheck className="w-5 h-5" aria-hidden="true" />
              </div>
            }
          />
        </div>
        </MotionItem>

        <MotionItem>
        <Link
          href="/dashboard/progress"
          className="group block rounded-2xl bg-surface border border-line p-5 hover:border-fg-subtle/40 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand h-full"
        >
          <Stat
            label={isGpa5 ? "Subjects Passed" : "Credits Completed"}
            value={
              isGpa5 ? (
                <>
                  <span>{liveKpis.passedSubjects}</span>
                  <span className="text-base font-medium ml-1 text-fg-muted">
                    / {Math.max(liveKpis.gradedCount, liveKpis.activeCourses)}
                  </span>
                </>
              ) : (
                <>
                  <span>{liveKpis.creditsCompleted}</span>
                  <span className="text-base font-medium ml-1 text-fg-muted">
                    / {liveKpis.totalCredits}
                  </span>
                </>
              )
            }
            icon={
              <div className="w-10 h-10 rounded-xl flex items-center justify-center shrink-0 border border-line bg-brand-soft text-brand">
                <Layers className="w-5 h-5" aria-hidden="true" />
              </div>
            }
          />
        </Link>
        </MotionItem>

        <MotionItem>
        <Link
          href="/routine"
          className="group block rounded-2xl bg-surface border border-line p-5 hover:border-fg-subtle/40 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand h-full"
        >
          <Stat
            label={t.student.activeCourses}
            value={
              <>
                <span>{liveKpis.activeCourses}</span>
                <span className="text-sm text-fg-muted ml-1.5 font-normal">
                  Enrolled
                </span>
              </>
            }
            icon={
              <div className="w-10 h-10 rounded-xl flex items-center justify-center shrink-0 border border-line bg-brand-soft text-brand">
                <BookOpen className="w-5 h-5" aria-hidden="true" />
              </div>
            }
          />
        </Link>
        </MotionItem>
      </MotionStagger>

      {/* 3. Main Split Grid (8-col Routine / 4-col Sidebar) */}
      <MotionSection delay={0.1}>
      <section className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        {/* Left Column: Today's Routine */}
        <div className="lg:col-span-8 rounded-2xl bg-surface border border-line p-6 space-y-6 transition-colors">
          <div className="flex items-center justify-between pb-4 border-b border-line">
            <div className="flex items-center gap-3">
              <div className="w-9 h-9 rounded-xl bg-brand/10 text-brand flex items-center justify-center shrink-0">
                <Clock className="w-4 h-4" />
              </div>
              <div>
                <h2 className="font-semibold text-base md:text-lg text-fg">
                  {t.student.upcomingSchedule}
                </h2>
                <div className="flex items-center gap-2 mt-0.5 text-xs text-fg-muted">
                  <span>{student.departmentCode} · {student.semester}</span>
                  <span>·</span>
                  <span className="text-brand font-medium">
                    {scheduleSlots.length > 0
                      ? `${scheduleSlots.length} Scheduled ${scheduleSlots.length === 1 ? "Class" : "Classes"}`
                      : "No classes scheduled yet"}
                  </span>
                </div>
              </div>
            </div>

            <Link
              href="/routine"
              className="text-xs font-semibold text-brand hover:underline inline-flex items-center gap-1 transition-colors cursor-pointer rounded focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <span>Full Timetable</span>
              <ArrowRight className="w-3.5 h-3.5" />
            </Link>
          </div>

          {/* Routine List */}
          <div className="space-y-3.5">
            {scheduleSlots.length === 0 ? (
              <EmptyState
                icon={<Clock className="w-5 h-5" />}
                title="No classes scheduled yet"
                description={`No published timetable slots for ${student.departmentName} (${student.semester}) today.`}
              />
            ) : (
              scheduleSlots.map((slot) => (
                <LectureScheduleCard
                  key={`${slot.courseCode}-${slot.timeRange}`}
                  courseCode={slot.courseCode}
                  courseTitle={slot.courseTitle}
                  timeRange={slot.timeRange}
                  room={slot.room}
                  instructorName={slot.instructorName}
                  status={slot.status}
                  statusText={slot.statusText}
                  secondaryNote={slot.secondaryNote}
                  isLab={slot.isLab}
                />
              ))
            )}
          </div>
        </div>

        {/* Right Column: Notices & Messages */}
        <div className="lg:col-span-4 space-y-6">
          {/* Notices */}
          <div className="rounded-2xl bg-surface border border-line p-5 space-y-4 transition-colors">
            <div className="flex items-center justify-between pb-3 border-b border-line">
              <div className="flex items-center gap-2">
                <span className="w-2 h-2 rounded-full bg-brand" />
                <h2 className="font-semibold text-sm text-fg">
                  {t.student.recentNotices}
                </h2>
              </div>
              <Link
                href="/notices"
                className="text-xs text-fg-muted hover:text-brand transition-colors cursor-pointer rounded focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                {t.common.viewAll}
              </Link>
            </div>

            <div className="space-y-3">
              {liveNotices !== null ? (
                liveNotices.length === 0 ? (
                  <p className="py-6 text-center text-xs text-fg-muted">
                    No campus notices published yet.
                  </p>
                ) : (
                  liveNotices.map((n) => (
                    <NoticeSnippetCard
                      key={n.id}
                      id={n.id}
                      category={
                        n.pinned
                          ? "URGENT"
                          : n.category === "Event"
                          ? "EVENT"
                          : "ACADEMIC"
                      }
                      timeAgo={new Date(n.created_at).toLocaleDateString("en-US", {
                        month: "short",
                        day: "numeric",
                      })}
                      title={n.title}
                      description={n.body}
                    />
                  ))
                )
              ) : (
                <>
                  <NoticeSnippetCard
                    id="not-exam-108"
                    category="URGENT"
                    timeAgo="2h ago"
                    title={`Final Examination Schedule (${student.semester}, ${new Date().getFullYear()}) released`}
                    description="Controller of Examinations published the master final seat plan & time slots."
                  />
                  <NoticeSnippetCard
                    id="not-reg-089"
                    category="ACADEMIC"
                    timeAgo="Yesterday"
                    title={`Academic Registration Window Updated (${student.departmentCode || "Campus Wide"})`}
                    description="Academic office published updated registration and term schedule guidelines."
                  />
                  <NoticeSnippetCard
                    id="not-hack-044"
                    category="EVENT"
                    timeAgo="3d ago"
                    title={`Annual Academic & Co-Curricular Carnival ${new Date().getFullYear()}`}
                    description="Students invited to register teams for science, debate, and coding showcases."
                  />
                </>
              )}
            </div>
          </div>

          {/* Quick Messages */}
          <div className="rounded-2xl bg-surface border border-line p-5 space-y-4 transition-colors">
            <div className="flex items-center justify-between pb-3 border-b border-line">
              <div className="flex items-center gap-2">
                <span className="w-2 h-2 rounded-full bg-success" />
                <h2 className="font-semibold text-sm text-fg">
                  Direct Messages
                </h2>
              </div>
              <span className="text-xs text-fg-muted tabular-nums">
                {liveConversations !== null
                  ? `${liveConversations.reduce((sum, c) => sum + (c.unreadCount || 0), 0)} unread`
                  : "2 unread"}
              </span>
            </div>

            <div className="space-y-2.5">
              {liveConversations !== null ? (
                liveConversations.length === 0 ? (
                  <p className="py-4 text-center text-xs text-fg-muted">
                    No direct messages yet. Start a chat with your faculty or peers.
                  </p>
                ) : (
                  liveConversations.map((conv) => (
                    <button
                      key={conv.id}
                      type="button"
                      onClick={() => openDirectMessage(conv.name)}
                      className="w-full text-left p-3 rounded-xl bg-canvas hover:bg-surface-2 border border-line transition-colors flex items-start gap-3 cursor-pointer group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                    >
                      <div className="relative shrink-0 mt-0.5">
                        <ProfileAvatar alt={conv.name} size="sm" className="rounded-xl" />
                        {conv.isOnline && (
                          <span className="absolute -bottom-0.5 -right-0.5 w-2.5 h-2.5 bg-success rounded-full border-2 border-surface" />
                        )}
                      </div>
                      <div className="flex-1 min-w-0">
                        <div className="flex items-center justify-between gap-1">
                          <span className="font-semibold text-xs text-fg group-hover:text-brand transition-colors truncate">
                            {conv.name}
                          </span>
                          <span className="text-xs text-fg-muted tabular-nums shrink-0">
                            {conv.lastTime || "Now"}
                          </span>
                        </div>
                        <p className="text-xs text-fg-muted mt-0.5 line-clamp-1">
                          {conv.lastMessage}
                        </p>
                      </div>
                    </button>
                  ))
                )
              ) : (
                <p className="text-xs text-fg-muted py-3 text-center">
                  No direct messages yet.
                </p>
              )}
            </div>

            <Button
              variant="secondary"
              size="sm"
              className="w-full"
              onClick={() => window.dispatchEvent(new CustomEvent("open-messaging"))}
            >
              <MessageSquare className="w-3.5 h-3.5 text-brand" />
              <span>Open Messaging Drawer</span>
            </Button>
          </div>

          {/* My Faculty Inquiries */}
          <div className="rounded-2xl bg-surface border border-line p-5 space-y-4 transition-colors">
            <div className="flex items-center justify-between gap-2 pb-3 border-b border-line">
              <div className="flex items-center gap-2 min-w-0">
                <HelpCircle className="w-4 h-4 text-brand shrink-0" aria-hidden="true" />
                <h2 className="font-semibold text-sm text-fg truncate">
                  My Inquiries
                </h2>
              </div>
              <div className="flex flex-wrap items-center gap-2">
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  className="min-h-[44px]"
                  disabled={maintenanceLocked}
                  onClick={() => {
                    setInquiryPrefill({
                      subject: "[Attendance Correction] ",
                      inquiryType: "medical",
                    });
                    setIsInquiryModalOpen(true);
                  }}
                >
                  Request Correction
                </Button>
                <Button
                  type="button"
                  variant="secondary"
                  size="sm"
                  className="min-h-[44px]"
                  disabled={maintenanceLocked}
                  onClick={() => {
                    setInquiryPrefill({});
                    setIsInquiryModalOpen(true);
                  }}
                  leftIcon={<Plus className="w-3.5 h-3.5" />}
                >
                  New Inquiry
                </Button>
              </div>
            </div>

            {myInquiries.length === 0 ? (
              <p className="py-3 text-center text-xs text-fg-muted">
                No faculty inquiries submitted yet. Send a course question, advising request, or medical leave note.
              </p>
            ) : (
              <div className="space-y-2.5">
                {myInquiries.slice(0, 4).map((inq) => {
                  const canClose = inq.status === "open" && !inq.replyText;
                  return (
                    <div
                      key={inq.id}
                      className="p-3 rounded-xl bg-canvas border border-line space-y-1.5"
                    >
                      <div className="flex items-start justify-between gap-2">
                        <div className="min-w-0">
                          <div className="flex items-center gap-1.5 flex-wrap">
                            <span className="font-mono text-xs font-semibold text-brand">
                              {inq.courseCode}
                            </span>
                            {inq.teacherName && (
                              <span className="text-xs text-fg-muted truncate">
                                • {inq.teacherName}
                              </span>
                            )}
                          </div>
                          <p className="text-xs font-semibold text-fg truncate mt-0.5">
                            {inq.subject}
                          </p>
                        </div>
                        <Badge
                          variant={
                            inq.status === "approved"
                              ? "success"
                              : inq.status === "replied"
                              ? "brand"
                              : inq.status === "closed"
                              ? "neutral"
                              : "warning"
                          }
                        >
                          {inq.status}
                        </Badge>
                      </div>

                      <p className="text-xs text-fg-muted line-clamp-2">{inq.message}</p>

                      {inq.replyText && (
                        <div className="p-2 rounded-lg bg-brand-soft/40 border border-brand/20 text-xs text-fg">
                          <span className="font-semibold text-brand">Reply: </span>
                          {inq.replyText}
                        </div>
                      )}

                      {canClose && (
                        <div className="flex justify-end pt-1">
                          <Button
                            type="button"
                            variant="ghost"
                            size="sm"
                            className="min-h-[44px] text-fg-muted"
                            disabled={maintenanceLocked || closingInquiryId === inq.id}
                            onClick={() => void handleCloseInquiry(inq.id)}
                          >
                            {closingInquiryId === inq.id ? "Closing..." : "Close"}
                          </Button>
                        </div>
                      )}
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        </div>
      </section>
      </MotionSection>

      {/* Attendance Modal */}
      <AttendanceScannerModal
        isOpen={isAttendanceModalOpen}
        onClose={() => setIsAttendanceModalOpen(false)}
        onSuccess={(checkedStudent, checkedSession) => {
          setAttendanceRecord(checkedStudent);
          setCheckedInSession(checkedSession);
          setDataRevision((v) => v + 1);
        }}
      />

      {/* Official Academic ID Card Modal (In-Place Preview) */}
      <Modal
        open={isIdCardModalOpen}
        onClose={() => setIsIdCardModalOpen(false)}
        title="Official Academic Identity Card"
        description="Auto-issued institutional identity card for campus and examination verification."
        size="lg"
      >
        <div className="py-2">
          <AcademicIdCard
            role="student"
            academicId={student.studentId}
            fullName={student.name}
            departmentName={student.departmentName}
            departmentCode={student.departmentCode}
            photoUrl={studentProfile?.avatar_url || null}
            section={student.sectionName}
            semesterName={student.semester}
            bloodGroup={studentProfile?.blood_group || undefined}
            phone={student.phone}
            emergencyPhone={student.emergencyPhone}
          />
        </div>
      </Modal>
      <StudentInquiryModal
        open={isInquiryModalOpen}
        onClose={() => {
          setIsInquiryModalOpen(false);
          setInquiryPrefill({});
        }}
        currentUser={currentUser}
        studentId={student.studentId}
        studentName={student.name}
        isDemoMode={isDemoMode}
        maintenanceLocked={maintenanceLocked}
        teacherOptions={inquiryTeachers}
        availableCourses={inquiryCourses}
        initialSubject={inquiryPrefill.subject}
        initialInquiryType={inquiryPrefill.inquiryType}
        onSubmitted={(created) => {
          setMyInquiries((prev) => {
            const next = [created, ...prev];
            if (!isLive) {
              try {
                localStorage.setItem(demoInquiryStorageKey, JSON.stringify(next));
              } catch {
                // ignore
              }
            }
            return next;
          });
        }}
        onNotify={(message, tone = "success") =>
          setToast({ open: true, message, tone })
        }
      />

      <Toast
        open={toast.open}
        message={toast.message}
        tone={toast.tone}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />
    </div>
  );
}
