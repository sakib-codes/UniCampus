"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import { Clock } from "lucide-react";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import { getSupabaseClient } from "@/lib/supabase/client";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import {
  INITIAL_INQUIRIES,
  SCHEDULE_SESSIONS,
  TOTAL_ASSIGNED_STUDENTS,
  mapSyncInquiryToUi,
  type StudentInquiry,
  type TeachingSession,
} from "@/components/teacher/dashboard/teacherDashboardData";
import { TeachingSchedulePanel } from "@/components/teacher/dashboard/TeachingSchedulePanel";
import { StudentInquiriesPanel } from "@/components/teacher/dashboard/StudentInquiriesPanel";
import { TeacherMetricBento } from "@/components/teacher/dashboard/TeacherMetricBento";
import { TeacherDashboardModals } from "@/components/teacher/dashboard/TeacherDashboardModals";
import { IdCardStatusWidget } from "@/components/common/IdCardStatusWidget";
import { MotionSection } from "@/components/ui/MotionSection";
import { Toast, type ToastTone } from "@/components/ui/Toast";
import { useAdminAuth } from "@/context/AdminAuthContext";

export default function TeacherCommandCenterPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const isLive = !isDemoMode && supabaseSyncBridge.isLive();
  const { isLocked: maintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [metaTick, setMetaTick] = useState(0);

  useEffect(() => {
    void adminService.hydrateFromSupabase();
    const bump = () => setMetaTick((v) => v + 1);
    window.addEventListener("unicampus:departments-updated", bump);
    window.addEventListener("unicampus:routines-updated", bump);
    window.addEventListener("unicampus:profiles-updated", bump);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    return () => {
      window.removeEventListener("unicampus:departments-updated", bump);
      window.removeEventListener("unicampus:routines-updated", bump);
      window.removeEventListener("unicampus:profiles-updated", bump);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
    };
  }, []);

  const faculty = useMemo(() => {
    void metaTick;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects(),
      adminService.getPrograms()
    );
  }, [metaTick, currentUser, isDemoMode]);

  const liveDeptStudentCount = useMemo(() => {
    void metaTick;
    if (isDemoMode) return TOTAL_ASSIGNED_STUDENTS;
    const profiles = adminService.getProfiles();
    return profiles.filter((p) => {
      if (
        p.role !== "student" ||
        !p.is_approved ||
        p.account_status === "rejected" ||
        p.account_status === "suspended"
      ) {
        return false;
      }
      const nameLower = (p.full_name || "").trim().toLowerCase();
      const emailLower = (p.email || "").trim().toLowerCase();
      if (nameLower.startsWith("e2e ") || emailLower.includes("e2e")) {
        return false;
      }
      return (
        !faculty.departmentId ||
        p.department_id === faculty.departmentId ||
        p.department_name === faculty.departmentName
      );
    }).length;
  }, [faculty.departmentId, faculty.departmentName, isDemoMode, metaTick]);

  const liveTeachingSessions = useMemo<TeachingSession[]>(() => {
    void metaTick;
    if (isDemoMode) return SCHEDULE_SESSIONS;
    const routines = adminService.getRoutines();
    const todayDow = new Date().getDay();
    const myRoutines = routines.filter(
      (r) =>
        r.day_of_week === todayDow &&
        ((currentUser?.id && r.teacher_id === currentUser.id) ||
          r.teacher_name.trim().toLowerCase() === faculty.name.trim().toLowerCase() ||
          faculty.courses.includes(r.subject_code))
    );
    return myRoutines.map((r, idx) => ({
      id: r.id,
      timeSlot: `${r.start_time} - ${r.end_time}`,
      courseCode: r.subject_code,
      courseTitle: r.subject_title,
      section: r.section || "All Sections",
      room: r.room,
      enrolledCount: liveDeptStudentCount,
      isNext: idx === 0,
    }));
  }, [currentUser?.id, faculty.courses, faculty.name, isDemoMode, liveDeptStudentCount, metaTick]);

  const [inquiries, setInquiries] = useState<StudentInquiry[]>(() =>
    isDemoMode ? INITIAL_INQUIRIES : []
  );
  const [activeSessionModal, setActiveSessionModal] = useState<TeachingSession | null>(null);
  const [isAnnouncementOpen, setIsAnnouncementOpen] = useState(false);
  const [announcementSection, setAnnouncementSection] = useState("All Sections");
  const [announcementTitle, setAnnouncementTitle] = useState("");
  const [announcementBody, setAnnouncementBody] = useState("");
  const [announcementSuccess, setAnnouncementSuccess] = useState(false);

  const [replyInquiry, setReplyInquiry] = useState<StudentInquiry | null>(null);
  const [replyText, setReplyText] = useState("");
  const [replySentId, setReplySentId] = useState<string | null>(null);
  const [isSendingReply, setIsSendingReply] = useState(false);
  const [toast, setToast] = useState<{ open: boolean; message: string; tone: ToastTone }>({
    open: false,
    message: "",
    tone: "success",
  });

  const [liveMetrics, setLiveMetrics] = useState<{
    averageAttendancePct: number | null;
    attendanceSessionCount: number;
    pendingGradingCount: number;
    pendingGradingLabel?: string;
  }>({
    averageAttendancePct: null,
    attendanceSessionCount: 0,
    pendingGradingCount: 0,
  });

  const currentUserId = currentUser?.id;

  const loadLiveMetrics = useCallback(async () => {
    if (!isLive || !currentUserId) return;
    const client = getSupabaseClient();
    if (!client) return;

    try {
      const [sessionsRes, recordsRes, assignmentsRes] = await Promise.all([
        client
          .from("attendance_sessions")
          .select("session_id")
          .eq("instructor_id", currentUserId),
        client
          .from("attendance_records")
          .select("session_id, status")
          .eq("recorded_by", currentUserId),
        client
          .from("assignments")
          .select("id, title, course_code")
          .eq("instructor_id", currentUserId),
      ]);

      const sessions = sessionsRes.data ?? [];
      const records = recordsRes.data ?? [];
      const attendedCount = records.filter(
        (r) => r.status === "present" || r.status === "late" || r.status === "excused"
      ).length;
      const averageAttendancePct =
        records.length > 0 ? (attendedCount / records.length) * 100 : null;

      const myAssignments = assignmentsRes.data ?? [];
      let pendingGradingCount = 0;
      let pendingGradingLabel: string | undefined;

      if (myAssignments.length > 0) {
        const assignmentIds = myAssignments.map((a) => a.id);
        const subsRes = await client
          .from("assignment_submissions")
          .select("id, assignment_id, status, marks")
          .in("assignment_id", assignmentIds);
        const pendingSubs = (subsRes.data ?? []).filter(
          (s) => String(s.status || "").toLowerCase() !== "graded" && s.marks === null
        );
        pendingGradingCount = pendingSubs.length;
        if (pendingSubs.length > 0) {
          const titleById = new Map(
            myAssignments.map((a) => [a.id, `${a.course_code} ${a.title}`])
          );
          const uniqueTitles = Array.from(
            new Set(
              pendingSubs
                .map((s) => titleById.get(s.assignment_id))
                .filter((t): t is string => Boolean(t))
            )
          );
          pendingGradingLabel = uniqueTitles.slice(0, 2).join(" & ");
        }
      }

      setLiveMetrics({
        averageAttendancePct,
        attendanceSessionCount: sessions.length,
        pendingGradingCount,
        pendingGradingLabel,
      });
    } catch {
      // keep current state on transient error
    }
  }, [currentUserId, isLive]);

  const loadLiveInquiries = useCallback(async () => {
    if (!isLive) return;
    const rows = await supabaseSyncBridge.fetchStudentInquiries({
      teacherProfileId: currentUserId,
    });
    setInquiries(rows.map(mapSyncInquiryToUi));
  }, [currentUserId, isLive]);

  useEffect(() => {
    if (!isLive) return;
    queueMicrotask(() => {
      void loadLiveInquiries();
      void loadLiveMetrics();
    });
    const client = getSupabaseClient();
    if (!client) return;

    const channel = client
      .channel(`unicampus-teacher-dashboard-${currentUser?.id || "faculty"}`)
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "student_inquiries" },
        () => {
          void loadLiveInquiries();
        }
      )
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "attendance_sessions" },
        () => {
          void loadLiveMetrics();
        }
      )
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "attendance_records" },
        () => {
          void loadLiveMetrics();
        }
      )
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "assignments" },
        () => {
          void loadLiveMetrics();
        }
      )
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "assignment_submissions" },
        () => {
          void loadLiveMetrics();
        }
      )
      .subscribe();

    return () => {
      void client.removeChannel(channel);
    };
  }, [currentUser?.id, isLive, loadLiveInquiries, loadLiveMetrics]);

  const handleApproveMedical = async (id: string) => {
    if (maintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    if (isLive) {
      const updated = await supabaseSyncBridge.approveMedicalInquiry(id);
      if (!updated) {
        setToast({
          open: true,
          tone: "danger",
          message: "Could not approve medical inquiry.",
        });
        return;
      }
      setInquiries((prev) =>
        prev.map((inq) => (inq.id === id ? mapSyncInquiryToUi(updated) : inq))
      );
      setToast({ open: true, tone: "success", message: "Medical leave inquiry approved." });
      return;
    }
    setInquiries((prev) =>
      prev.map((inq) => (inq.id === id ? { ...inq, status: "approved" } : inq))
    );
    setToast({ open: true, tone: "success", message: "Medical leave inquiry approved." });
  };

  const handleSendReply = async () => {
    if (!replyInquiry) return;
    if (maintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    const cleanReply = replyText.trim();
    if (!cleanReply) return;

    setIsSendingReply(true);
    try {
      if (isLive) {
        const updated = await supabaseSyncBridge.replyToStudentInquiry(
          replyInquiry.id,
          cleanReply
        );
        if (!updated) {
          setToast({
            open: true,
            tone: "danger",
            message: "Unable to send reply to student inquiry.",
          });
          return;
        }
        setInquiries((prev) =>
          prev.map((inq) =>
            inq.id === replyInquiry.id ? mapSyncInquiryToUi(updated) : inq
          )
        );
      } else {
        setInquiries((prev) =>
          prev.map((inq) =>
            inq.id === replyInquiry.id
              ? {
                  ...inq,
                  status: inq.status === "approved" ? "approved" : "replied",
                  replyText: cleanReply,
                  repliedAt: new Date().toISOString(),
                }
              : inq
          )
        );
      }
      setReplySentId(replyInquiry.id);
      setToast({
        open: true,
        tone: "success",
        message: `Response sent to ${replyInquiry.name}.`,
      });
      setTimeout(() => {
        setReplyInquiry(null);
        setReplyText("");
        setReplySentId(null);
      }, 900);
    } finally {
      setIsSendingReply(false);
    }
  };

  const handlePostAnnouncement = (e: React.FormEvent) => {
    e.preventDefault();
    if (maintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    if (!announcementTitle.trim()) return;
    adminService.createNotice({
      title: announcementTitle.trim(),
      body:
        announcementBody.trim() ||
        `Faculty announcement for ${announcementSection} published by ${faculty.name}.`,
      category: "Academics",
      target_role: "student",
      department_id:
        faculty.departmentId ||
        currentUser?.department_id ||
        adminService
          .getDepartments()
          .find(
            (d) =>
              d.name.toLowerCase() === faculty.departmentName.toLowerCase() ||
              d.code.toLowerCase() === faculty.departmentCode.toLowerCase()
          )?.id ||
        null,
      department_name: faculty.departmentName || "Department",
      attachments: [],
      pinned: false,
      author_id: currentUser?.id ?? null,
      author_name: faculty.name,
    });
    setAnnouncementSuccess(true);
    setTimeout(() => {
      setAnnouncementSuccess(false);
      setIsAnnouncementOpen(false);
      setAnnouncementTitle("");
      setAnnouncementBody("");
    }, 1200);
  };

  return (
    <div className="w-full space-y-7 pb-20">
      {/* 1. FACULTY HERO HEADER CARD */}
      <MotionSection delay={0}>
        <div className="relative rounded-2xl bg-surface border border-line p-5 sm:p-7 overflow-hidden">
          <div className="flex flex-col md:flex-row md:items-center justify-between gap-4 relative z-10">
            <div className="min-w-0">
              <h1 className="text-2xl sm:text-3xl font-semibold text-fg tracking-tight leading-tight">
                Welcome, {faculty.name}
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted mt-1 font-normal">
                {faculty.designation}, {faculty.departmentName} • {ACTIVE_TERM}
              </p>
            </div>

            <div className="shrink-0 flex flex-wrap items-center gap-2 px-3.5 py-2 rounded-xl bg-surface-2 border border-line text-xs">
              <Clock className="w-3.5 h-3.5 text-warning shrink-0" />
              <span className="text-fg-muted">Next class:</span>
              <span className="font-semibold text-fg">
                {faculty.courses[0] || "Check Routine"}
              </span>
              <span className="font-sans tabular-nums text-warning font-semibold">
                {ACTIVE_TERM}
              </span>
            </div>
          </div>
        </div>
      </MotionSection>

      {/* ID Card Issuance & Print Status Tracker */}
      <IdCardStatusWidget academicId={faculty.facultyCode} profileHref="/teacher/profile" />

      {/* 2. TODAY'S TEACHING SCHEDULE & INQUIRIES WORKSPACE SPLIT GRID */}
      <MotionSection delay={0.06}>
        <section className="grid grid-cols-1 lg:grid-cols-12 gap-7">
          <TeachingSchedulePanel
            sessions={liveTeachingSessions}
            onOpenAnnouncement={() => setIsAnnouncementOpen(true)}
            onStartQr={setActiveSessionModal}
          />

          <StudentInquiriesPanel
            inquiries={inquiries}
            maintenanceLocked={maintenanceLocked}
            onApproveMedical={(id) => void handleApproveMedical(id)}
            onReply={(inq) => {
              setReplyText(inq.replyText || "");
              setReplyInquiry(inq);
            }}
          />
        </section>
      </MotionSection>

      {/* 3. 4-COLUMN FACULTY METRIC BENTO GRID */}
      <MotionSection delay={0.12}>
        <TeacherMetricBento
          totalAssignedStudents={liveDeptStudentCount}
          sessionCount={liveTeachingSessions.length}
          averageAttendancePct={liveMetrics.averageAttendancePct}
          attendanceSessionCount={liveMetrics.attendanceSessionCount}
          pendingGradingCount={liveMetrics.pendingGradingCount}
          pendingGradingLabel={liveMetrics.pendingGradingLabel}
          office={currentUser?.office_room || undefined}
          officeHours={currentUser?.office_hours || undefined}
        />
      </MotionSection>

      {/* 4. MODALS */}
      <TeacherDashboardModals
        activeSessionModal={activeSessionModal}
        departmentId={faculty.departmentId}
        onCloseSessionModal={() => setActiveSessionModal(null)}
        isAnnouncementOpen={isAnnouncementOpen}
        onCloseAnnouncement={() => setIsAnnouncementOpen(false)}
        announcementSection={announcementSection}
        onAnnouncementSectionChange={setAnnouncementSection}
        announcementTitle={announcementTitle}
        onAnnouncementTitleChange={setAnnouncementTitle}
        announcementBody={announcementBody}
        onAnnouncementBodyChange={setAnnouncementBody}
        announcementSuccess={announcementSuccess}
        onPostAnnouncement={handlePostAnnouncement}
        replyInquiry={replyInquiry}
        onCloseReply={() => setReplyInquiry(null)}
        replyText={replyText}
        onReplyTextChange={setReplyText}
        replySentId={replySentId}
        isSendingReply={isSendingReply}
        maintenanceLocked={maintenanceLocked}
        onSendReply={() => void handleSendReply()}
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
