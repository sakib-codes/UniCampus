"use client";

import { useEffect, useMemo, useState } from "react";
import { Clock } from "lucide-react";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import { adminService } from "@/lib/services/adminService";
import {
  INITIAL_INQUIRIES,
  SCHEDULE_SESSIONS,
  TOTAL_ASSIGNED_STUDENTS,
  type StudentInquiry,
  type TeachingSession,
} from "@/components/teacher/dashboard/teacherDashboardData";
import { TeachingSchedulePanel } from "@/components/teacher/dashboard/TeachingSchedulePanel";
import { StudentInquiriesPanel } from "@/components/teacher/dashboard/StudentInquiriesPanel";
import { TeacherMetricBento } from "@/components/teacher/dashboard/TeacherMetricBento";
import { TeacherDashboardModals } from "@/components/teacher/dashboard/TeacherDashboardModals";
import { IdCardStatusWidget } from "@/components/common/IdCardStatusWidget";
import { MotionSection } from "@/components/ui/MotionSection";
import { useAdminAuth } from "@/context/AdminAuthContext";

export default function TeacherCommandCenterPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const [metaTick, setMetaTick] = useState(0);

  useEffect(() => {
    void adminService.hydrateFromSupabase();
    const bump = () => setMetaTick((v) => v + 1);
    window.addEventListener("unicampus:departments-updated", bump);
    window.addEventListener("unicampus:routines-updated", bump);
    window.addEventListener("unicampus:profiles-updated", bump);
    return () => {
      window.removeEventListener("unicampus:departments-updated", bump);
      window.removeEventListener("unicampus:routines-updated", bump);
      window.removeEventListener("unicampus:profiles-updated", bump);
    };
  }, []);

  const faculty = useMemo(() => {
    void metaTick;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects()
    );
  }, [metaTick, currentUser, isDemoMode]);

  const liveDeptStudentCount = useMemo(() => {
    void metaTick;
    if (isDemoMode) return TOTAL_ASSIGNED_STUDENTS;
    const profiles = adminService.getProfiles();
    return profiles.filter(
      (p) =>
        p.role === "student" &&
        p.is_approved &&
        p.account_status !== "rejected" &&
        p.account_status !== "suspended" &&
        (!faculty.departmentId ||
          p.department_id === faculty.departmentId ||
          p.department_name === faculty.departmentName)
    ).length;
  }, [faculty.departmentId, faculty.departmentName, isDemoMode, metaTick]);

  const liveTeachingSessions = useMemo<TeachingSession[]>(() => {
    void metaTick;
    if (isDemoMode) return SCHEDULE_SESSIONS;
    const routines = adminService.getRoutines();
    const myRoutines = routines.filter(
      (r) =>
        (currentUser?.id && r.teacher_id === currentUser.id) ||
        r.teacher_name.trim().toLowerCase() === faculty.name.trim().toLowerCase() ||
        faculty.courses.includes(r.subject_code)
    );
    return myRoutines.map((r, idx) => ({
      id: r.id,
      timeSlot: `${r.start_time} - ${r.end_time}`,
      courseCode: r.subject_code,
      courseTitle: r.subject_title,
      section: r.section || "Section A",
      room: r.room,
      enrolledCount: liveDeptStudentCount || 35,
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

  const handleApproveMedical = (id: string) => {
    setInquiries((prev) =>
      prev.map((inq) => (inq.id === id ? { ...inq, status: "approved" } : inq))
    );
  };

  const handleSendReply = () => {
    if (!replyInquiry) return;
    setReplySentId(replyInquiry.id);
    setInquiries((prev) =>
      prev.map((inq) =>
        inq.id === replyInquiry.id ? { ...inq, status: "approved" } : inq
      )
    );
    setTimeout(() => {
      setReplyInquiry(null);
      setReplyText("");
      setReplySentId(null);
    }, 1000);
  };

  const handlePostAnnouncement = (e: React.FormEvent) => {
    e.preventDefault();
    if (!announcementTitle.trim()) return;
    adminService.createNotice({
      title: announcementTitle.trim(),
      body:
        announcementBody.trim() ||
        `Faculty announcement for ${announcementSection} published by ${faculty.name}.`,
      category: "Academics",
      target_role: "student",
      department_id: faculty.departmentId || null,
      department_name: faculty.departmentName || "Campus Wide",
      attachments: [],
      pinned: false,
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
      <IdCardStatusWidget
        academicId={faculty.facultyCode}
        profileHref="/teacher/profile"
      />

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
          onApproveMedical={handleApproveMedical}
          onReply={setReplyInquiry}
        />
      </section>
      </MotionSection>

      {/* 3. 4-COLUMN FACULTY METRIC BENTO GRID */}
      <MotionSection delay={0.12}>
      <TeacherMetricBento
        totalAssignedStudents={liveDeptStudentCount}
        sessionCount={liveTeachingSessions.length || faculty.courses.length}
        office={faculty.office}
        officeHours={faculty.officeHours}
      />
      </MotionSection>

      {/* 4. MODALS */}
      <TeacherDashboardModals
        activeSessionModal={activeSessionModal}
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
        onSendReply={handleSendReply}
      />
    </div>
  );
}
