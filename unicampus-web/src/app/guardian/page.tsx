"use client";

import React, { useEffect, useMemo, useState } from "react";
import Link from "next/link";
import {
  AlertTriangle,
  ArrowLeft,
  Award,
  Bell,
  CalendarCheck2,
  CheckCircle2,
  ChevronRight,
  CreditCard,
  FileText,
  GraduationCap,
  Phone,
  Pin,
  Receipt,
  Search,
  ShieldCheck,
  Users,
} from "lucide-react";
import { Badge, BilingualToggle, Button, EmptyState, Modal, MotionSection, Toast } from "@/components/ui";
import { useLanguage } from "@/context/LanguageContext";
import { calculateGradeByScale } from "@/lib/gradingEngine";
import { filterStudentPublishedGrades, resolveSafeCredits } from "@/components/progress/progressHelpers";
import { adminService } from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import { hydrateAdminSettingsFromSupabase } from "@/lib/adminSettings";
import { supabaseSyncBridge, type SyncStudentGradeRow } from "@/lib/supabase/syncBridge";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import type { AbsentAlertRecord, Notice, Profile } from "@/types/admin";
import type {
  GuardianAttendanceStats,
  GuardianChildSummary,
  GuardianFeeSummary,
  GuardianPublishedGrade,
} from "@/app/api/guardian/lookup/route";

interface LiveGuardianPayload {
  children: GuardianChildSummary[];
  absentAlerts: AbsentAlertRecord[];
  gradesByChild: Record<string, GuardianPublishedGrade[]>;
  attendanceByChild: Record<string, GuardianAttendanceStats>;
  feesByChild: Record<string, GuardianFeeSummary>;
  notices: Pick<
    Notice,
    | "id"
    | "title"
    | "body"
    | "category"
    | "target_role"
    | "department_name"
    | "attachments"
    | "pinned"
    | "created_at"
    | "author_name"
  >[];
}

export default function GuardianPortalPage() {
  const { locale, setLocale, t } = useLanguage();
  const [isHydrated, setIsHydrated] = useState(false);
  const [phoneQuery, setPhoneQuery] = useState("");
  const [submittedPhone, setSubmittedPhone] = useState("");
  const [selectedChildId, setSelectedChildId] = useState<string>("");
  const [tick, setTick] = useState(0);
  const [isLookingUp, setIsLookingUp] = useState(false);
  const [ackingAlertId, setAckingAlertId] = useState<string | null>(null);
  const [lookupError, setLookupError] = useState<string | null>(null);
  const [liveData, setLiveData] = useState<LiveGuardianPayload | null>(null);
  const [selectedNotice, setSelectedNotice] = useState<
    LiveGuardianPayload["notices"][number] | null
  >(null);
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone: "success" | "danger";
  }>({ open: false, message: "", tone: "success" });

  useEffect(() => {
    setIsHydrated(true);
    void hydrateAdminSettingsFromSupabase();
    if (supabaseSyncBridge.isLive()) {
      return;
    }
    void Promise.all([
      adminService.hydrateFromSupabase(),
      bdEducationService.hydrateFromSupabase(),
    ]).then(() => setTick((t) => t + 1));
    const bump = () => setTick((t) => t + 1);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    window.addEventListener("unicampus:grades-updated", bump);
    window.addEventListener("unicampus:attendance", bump);
    window.addEventListener("storage", bump);
    return () => {
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:grades-updated", bump);
      window.removeEventListener("unicampus:attendance", bump);
      window.removeEventListener("storage", bump);
    };
  }, []);

  const branding = useInstitutionBranding();
  const isLive = supabaseSyncBridge.isLive();

  // Demo Mode local computed state
  const demoLinkedChildren = useMemo<Profile[]>(() => {
    if (isLive) return [];
    void tick;
    const digits = submittedPhone.replace(/\D/g, "").slice(-10);
    if (!digits) return [];
    return adminService.getProfiles().filter((p) => {
      if (p.role !== "student") return false;
      const phones = [p.father_phone, p.mother_phone, p.emergency_phone, p.phone];
      return phones.some((ph) =>
        (ph || "").replace(/\D/g, "").endsWith(digits)
      );
    });
  }, [isLive, submittedPhone, tick]);

  const linkedChildren: (GuardianChildSummary | Profile)[] = isLive
    ? liveData?.children ?? []
    : demoLinkedChildren;

  const activeChild =
    linkedChildren.find((c) => c.id === selectedChildId) ||
    linkedChildren[0] ||
    null;

  const absentAlerts = useMemo<AbsentAlertRecord[]>(() => {
    if (isLive) {
      const all = liveData?.absentAlerts ?? [];
      if (!activeChild) return all;
      return all.filter(
        (a) =>
          a.student_profile_id === activeChild.id ||
          (activeChild.student_id && a.student_id === activeChild.student_id)
      );
    }
    void tick;
    if (!submittedPhone) return [];
    const byPhone = bdEducationService.getAbsentAlerts(submittedPhone);
    if (!activeChild) return byPhone;
    const childAlerts = bdEducationService
      .getAbsentAlerts()
      .filter(
        (a) =>
          a.student_profile_id === activeChild.id ||
          a.student_id === activeChild.student_id
      );
    const map = new Map<string, AbsentAlertRecord>();
    for (const a of [...byPhone, ...childAlerts]) map.set(a.id, a);
    return Array.from(map.values());
  }, [isLive, liveData, submittedPhone, activeChild, tick]);

  const demoChildPayments = useMemo(() => {
    if (isLive || !activeChild) return [];
    void tick;
    return adminService
      .getTransactions()
      .filter(
        (t) =>
          t.type === "student_fee" &&
          (t.user_id === activeChild.id ||
            (activeChild.student_id && t.student_id === activeChild.student_id))
      );
  }, [isLive, activeChild, tick]);

  const activeFees: GuardianFeeSummary | null = useMemo(() => {
    if (!activeChild) return null;
    if (isLive) {
      return (
        liveData?.feesByChild[activeChild.id] ?? {
          totalPendingDues: 0,
          totalPaidAmount: 0,
          invoices: [],
          payments: [],
        }
      );
    }
    const pending = demoChildPayments
      .filter((t) => t.status !== "Paid")
      .reduce((sum, t) => sum + t.amount, 0);
    const paid = demoChildPayments
      .filter((t) => t.status === "Paid")
      .reduce((sum, t) => sum + t.amount, 0);
    return {
      totalPendingDues: pending,
      totalPaidAmount: paid,
      invoices: [],
      payments: demoChildPayments.map((p) => ({
        id: p.id,
        transaction_id: p.transaction_id,
        semester_name: String(p.semester_name || ""),
        amount: p.amount,
        payment_method: p.payment_method,
        status: p.status,
        created_at: p.created_at,
      })),
    };
  }, [isLive, liveData, activeChild, demoChildPayments]);

  const activeAttendance: GuardianAttendanceStats | null = useMemo(() => {
    if (!activeChild) return null;
    if (isLive) {
      return (
        liveData?.attendanceByChild[activeChild.id] ?? {
          totalClasses: 0,
          presentCount: 0,
          lateCount: 0,
          absentCount: 0,
          excusedCount: 0,
          attendancePct: null,
          recentRecords: [],
        }
      );
    }
    void tick;
    const recentRecords: GuardianAttendanceStats["recentRecords"] = [];
    let presentCount = 0;
    let lateCount = 0;
    let absentCount = 0;
    let excusedCount = 0;

    if (typeof window !== "undefined") {
      try {
        const raw = window.localStorage.getItem("unicampus_attendance_sessions_map_v3");
        if (raw) {
          const map = JSON.parse(raw) as Record<
            string,
            {
              session?: {
                courseCode?: string;
                courseName?: string;
                dateStr?: string;
              };
              roster?: Array<{
                id?: string;
                studentId?: string;
                name?: string;
                status?: string;
                checkInTime?: string;
              }>;
            }
          >;
          for (const [key, entry] of Object.entries(map || {})) {
            const match = (entry?.roster || []).find(
              (r) =>
                r.id === activeChild.id ||
                (activeChild.student_id && r.studentId === activeChild.student_id) ||
                (activeChild.full_name &&
                  r.name?.toLowerCase() === activeChild.full_name.toLowerCase())
            );
            if (!match || !match.status || match.status === "unscanned") continue;
            const st = match.status.toLowerCase();
            if (st === "present") presentCount += 1;
            else if (st === "late") lateCount += 1;
            else if (st === "absent") absentCount += 1;
            else if (st === "excused") excusedCount += 1;
            recentRecords.push({
              id: `demo-att-${key}-${match.studentId || activeChild.id}`,
              course_code: entry.session?.courseCode || "CLASS",
              course_title: entry.session?.courseName || entry.session?.courseCode || "Class Session",
              date_str: entry.session?.dateStr || new Date().toISOString().slice(0, 10),
              status: st,
              check_in_time: match.checkInTime || null,
            });
          }
        }
      } catch {
        // ignore storage errors
      }
    }

    for (const alert of absentAlerts) {
      const alreadyLogged = recentRecords.some(
        (r) =>
          r.course_code === alert.course_code &&
          r.date_str === alert.date_str &&
          r.status === "absent"
      );
      if (!alreadyLogged) {
        absentCount += 1;
        recentRecords.push({
          id: `demo-alert-${alert.id}`,
          course_code: alert.course_code,
          course_title: alert.course_title || alert.course_code,
          date_str: alert.date_str,
          status: "absent",
          check_in_time: null,
        });
      }
    }

    if (recentRecords.length === 0) {
      const deptSubjects = adminService.getSubjects(
        activeChild.department_id || undefined
      );
      const demoCourses =
        deptSubjects.length > 0
          ? deptSubjects.slice(0, 4)
          : [
              { code: "SUB-101", title: "Core Subject I" },
              { code: "SUB-102", title: "Core Subject II" },
              { code: "SUB-103", title: "Core Subject III" },
            ];
      const baseDate = new Date();
      demoCourses.forEach((sub, idx) => {
        const d = new Date(baseDate.getTime() - idx * 86400000)
          .toISOString()
          .slice(0, 10);
        const status = idx === 2 ? "late" : "present";
        if (status === "present") presentCount += 1;
        else lateCount += 1;
        recentRecords.push({
          id: `demo-seed-${activeChild.id}-${sub.code}`,
          course_code: sub.code,
          course_title: sub.title,
          date_str: d,
          status,
          check_in_time: "09:05 AM",
        });
      });
    }

    const totalClasses = presentCount + lateCount + absentCount + excusedCount;
    const attendancePct =
      totalClasses > 0
        ? Math.round(
            ((presentCount + lateCount + excusedCount) / totalClasses) * 100
          )
        : null;

    return {
      totalClasses,
      presentCount,
      lateCount,
      absentCount,
      excusedCount,
      attendancePct,
      recentRecords,
    };
  }, [isLive, liveData, activeChild, absentAlerts, tick]);

  const activeGrades: GuardianPublishedGrade[] = useMemo(() => {
    if (!activeChild) return [];
    if (isLive) {
      return liveData?.gradesByChild[activeChild.id] ?? [];
    }
    void tick;
    const examTerms = bdEducationService.getExamTerms();
    const programs = adminService.getPrograms();
    const departments = adminService.getDepartments();
    const matchedDept = departments.find(
      (d) => d.id === activeChild.department_id
    );
    const matchedProg = programs.find(
      (p) =>
        p.id === (activeChild.program_id || matchedDept?.program_id) ||
        p.name === activeChild.program_name
    );
    const scale = matchedProg?.grading_scale ?? "cgpa_4";
    let hasStoredChildGrades = false;

    if (typeof window !== "undefined") {
      try {
        const raw = window.localStorage.getItem("unicampus:all-student-grades");
        if (raw) {
          const parsed = JSON.parse(raw) as SyncStudentGradeRow[];
          if (Array.isArray(parsed)) {
            const childGrades = parsed.filter(
              (g) =>
                g.studentProfileId === activeChild.id ||
                (activeChild.student_id && g.studentId === activeChild.student_id)
            );
            if (childGrades.length > 0) {
              hasStoredChildGrades = true;
              const published = filterStudentPublishedGrades(childGrades, examTerms);
              return published.map((g, idx) => ({
                id: `${g.courseCode}-${g.examTermId || idx}`,
                student_profile_id: activeChild.id,
                course_code: g.courseCode,
                course_title: g.courseTitle || g.courseCode,
                credits: resolveSafeCredits(g.credits, undefined, scale === "gpa_5" ? 0 : 3),
                total: g.total,
                gpa: g.gpa,
                letter_grade: g.letterGrade,
                semester_name: g.semesterName,
                exam_term_id: g.examTermId ?? null,
                exam_term_name: g.examTermName ?? null,
                grading_scale: g.gradingScale ?? scale,
              }));
            }
          }
        }
      } catch {
        // ignore storage errors
      }
    }

    const programTerms = matchedProg?.slug
      ? bdEducationService.getExamTerms(matchedProg.slug)
      : examTerms;
    const publishedTerm = programTerms.find((t) => t.is_published) ?? null;
    if (hasStoredChildGrades || !publishedTerm) {
      return [];
    }

    const deptSubjects = adminService.getSubjects(
      activeChild.department_id || undefined
    );
    const seedSubs = deptSubjects.slice(0, 4);
    const sampleTotals = [86, 78, 82, 74];
    return seedSubs.map((sub, idx) => {
      const total = sampleTotals[idx % sampleTotals.length];
      const evalRes = calculateGradeByScale(total, scale);
      return {
        id: `demo-grade-${activeChild.id}-${sub.code}`,
        student_profile_id: activeChild.id,
        course_code: sub.code,
        course_title: sub.title,
        credits: resolveSafeCredits(sub.credit, undefined, scale === "gpa_5" ? 0 : 3),
        total,
        gpa: evalRes.gpa,
        letter_grade: evalRes.letterGrade,
        semester_name: activeChild.semester_name || "Current Term",
        exam_term_id: publishedTerm.id,
        exam_term_name: publishedTerm.name,
        grading_scale: scale,
      };
    });
  }, [isLive, liveData, activeChild, tick]);

  const notices = useMemo(() => {
    if (isLive) {
      return liveData?.notices ?? [];
    }
    void tick;
    const childDeptId = activeChild?.department_id || "";
    const childDeptName = (activeChild?.department_name || "").trim().toLowerCase();
    return adminService
      .getNotices()
      .filter((n) => {
        if (n.status === "Draft" || n.status === "Archived") return false;
        const roleOk =
          !n.target_role || n.target_role === "all" || n.target_role === "student";
        if (!roleOk) return false;
        if (n.department_id) {
          return !childDeptId || n.department_id === childDeptId;
        }
        const nDept = (n.department_name || "").trim().toLowerCase();
        if (
          !nDept ||
          nDept === "campus wide" ||
          nDept === "all departments" ||
          nDept === "general"
        ) {
          return true;
        }
        return !childDeptName || nDept === childDeptName;
      })
      .slice(0, 4);
  }, [isLive, liveData, activeChild?.department_id, activeChild?.department_name, tick]);

  const handleLookup = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!isHydrated) return;
    const cleaned = phoneQuery.trim();
    if (!cleaned) return;
    setLookupError(null);
    setSelectedChildId("");

    if (!isLive) {
      setSubmittedPhone(cleaned);
      return;
    }

    setIsLookingUp(true);
    try {
      const res = await fetch("/api/guardian/lookup", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ phone: cleaned }),
      });
      const data = (await res.json().catch(() => ({}))) as LiveGuardianPayload & {
        error?: string;
      };
      if (!res.ok) {
        setLookupError(data.error || "Unable to look up guardian records.");
        setLiveData(null);
        setSubmittedPhone("");
        return;
      }
      setLiveData(data);
      setSubmittedPhone(cleaned);
    } catch {
      setLookupError("Network error while reaching Guardian Portal API.");
      setLiveData(null);
      setSubmittedPhone("");
    } finally {
      setIsLookingUp(false);
    }
  };

  const handleAck = async (alertId: string) => {
    if (!isLive) {
      bdEducationService.acknowledgeAbsentAlert(alertId);
      setTick((t) => t + 1);
      setToast({
        open: true,
        tone: "success",
        message: "Absent alert acknowledged.",
      });
      return;
    }

    setAckingAlertId(alertId);
    try {
      const res = await fetch("/api/guardian/ack-alert", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ alertId, phone: submittedPhone }),
      });
      const json = (await res.json().catch(() => ({}))) as {
        ok?: boolean;
        error?: string;
      };
      if (!res.ok || !json.ok) {
        setToast({
          open: true,
          tone: "danger",
          message: json.error || "Could not acknowledge alert.",
        });
        return;
      }
      setLiveData((prev) =>
        prev
          ? {
              ...prev,
              absentAlerts: prev.absentAlerts.map((a) =>
                a.id === alertId ? { ...a, is_acknowledged: true } : a
              ),
            }
          : prev
      );
      setToast({
        open: true,
        tone: "success",
        message: "Absent alert acknowledged.",
      });
    } catch {
      setToast({
        open: true,
        tone: "danger",
        message: "Network error while acknowledging absent alert.",
      });
    } finally {
      setAckingAlertId(null);
    }
  };

  const totalPendingDues = activeFees?.totalPendingDues ?? 0;

  return (
    <div className="min-h-dvh bg-canvas text-fg">
      <Toast
        open={toast.open}
        message={toast.message}
        tone={toast.tone}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />

      {/* Top Bar */}
      <header className="sticky top-0 z-20 bg-surface/90 backdrop-blur-md border-b border-line">
        <div className="max-w-[1120px] mx-auto px-4 sm:px-6 h-14 flex items-center justify-between gap-3">
          <div className="flex items-center gap-2.5 min-w-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={branding.logoUrl || "/images/unicampus_logo.png"}
              alt={branding.name}
              className="w-8 h-8 rounded-xl object-contain shrink-0"
            />
            <div className="min-w-0">
              <div className="text-sm font-semibold text-fg truncate">
                {branding.name}
              </div>
              <div className="text-[11px] text-fg-muted truncate">
                {t.guardian.portalTitle}
              </div>
            </div>
          </div>
          <div className="flex items-center gap-2 shrink-0">
            <BilingualToggle
              value={locale}
              onChange={setLocale}
              layoutId="guardian-bilingual-toggle"
            />
            <Link
              href="/login"
              className="min-h-[44px] px-3.5 rounded-xl bg-surface-2 border border-line text-xs font-semibold text-fg hover:border-brand/40 inline-flex items-center gap-1.5 transition-colors shrink-0"
            >
              <ArrowLeft className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">{t.guardian.backToLogin}</span>
            </Link>
          </div>
        </div>
      </header>

      <main className="max-w-[1120px] mx-auto px-4 sm:px-6 py-8 space-y-6">
        {/* Guardian Phone Lookup Card */}
        <MotionSection>
          <section className="rounded-2xl bg-surface border border-line p-6 space-y-4">
            <div className="space-y-1">
              <Badge variant="brand">
                <ShieldCheck className="w-3 h-3 mr-1 inline" />
                {t.guardian.lookupTitle}
              </Badge>
              <h1 className="text-xl sm:text-2xl font-semibold tracking-tight text-fg">
                {t.guardian.portalTitle}
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted">
                {t.guardian.portalSubtitle}
              </p>
            </div>

            <form
              onSubmit={handleLookup}
              className="flex flex-col sm:flex-row items-stretch sm:items-center gap-2.5 max-w-xl"
            >
              <div className="relative flex-1 min-w-0">
                <Phone className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                <input
                  type="tel"
                  value={phoneQuery}
                  onChange={(e) => {
                    setPhoneQuery(e.target.value);
                    if (lookupError) setLookupError(null);
                  }}
                  disabled={!isHydrated || isLookingUp}
                  placeholder="+880 17XX-XXXXXX"
                  className="w-full h-11 pl-10 pr-3.5 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-muted focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none disabled:opacity-60 disabled:cursor-not-allowed"
                  required
                />
              </div>
              <Button
                type="submit"
                variant="primary"
                loading={isLookingUp}
                disabled={!isHydrated || isLookingUp}
                className="h-11 px-5 shrink-0 whitespace-nowrap"
              >
                <Search className="w-4 h-4" />
                <span>{isLookingUp ? "Checking..." : "View Student"}</span>
              </Button>
            </form>

            {lookupError && (
              <div
                role="alert"
                className="p-3 rounded-xl bg-danger-light border border-danger/25 text-xs text-danger font-medium max-w-xl"
              >
                {lookupError}
              </div>
            )}
          </section>
        </MotionSection>

        {submittedPhone && linkedChildren.length === 0 ? (
          <EmptyState
            icon={<Users className="w-6 h-6" />}
            title="No student linked to this guardian phone"
            description="Verify the Father's, Mother's, or Emergency phone number registered during student admission."
          />
        ) : activeChild ? (
          <div className="space-y-6">
            {/* Sibling Switcher */}
            {linkedChildren.length > 1 && (
              <div className="flex items-center gap-2 overflow-x-auto pb-1">
                {linkedChildren.map((child) => (
                  <button
                    key={child.id}
                    type="button"
                    onClick={() => setSelectedChildId(child.id)}
                    className={`min-h-[44px] px-4 rounded-xl text-xs font-semibold border transition-colors cursor-pointer shrink-0 ${
                      child.id === activeChild.id
                        ? "bg-brand text-on-brand border-brand"
                        : "bg-surface text-fg border-line hover:border-brand/40"
                    }`}
                  >
                    {child.full_name} ({child.semester_name || "Active"})
                    {child.account_status && child.account_status !== "active"
                      ? ` · ${child.account_status}`
                      : ""}
                  </button>
                ))}
              </div>
            )}

            {/* Non-Active Child Account Status Notice */}
            {(activeChild.account_status !== "active" || !activeChild.is_approved) && (
              <div className="p-4 rounded-2xl bg-warning-light border border-warning/30 flex items-center justify-between gap-3 text-xs">
                <div className="flex items-center gap-2.5">
                  <AlertTriangle className="w-4 h-4 text-warning shrink-0" />
                  <div>
                    <span className="font-semibold text-fg">
                      {t.guardian.accountStatusNotice}:{" "}
                    </span>
                    <span className="text-fg-muted">
                      {activeChild.account_status === "rejected"
                        ? t.guardian.rejectedAccount
                        : activeChild.account_status === "suspended"
                        ? t.guardian.suspendedAccount
                        : t.guardian.pendingApproval}
                    </span>
                  </div>
                </div>
                <Badge
                  variant={
                    activeChild.account_status === "rejected" ||
                    activeChild.account_status === "suspended"
                      ? "danger"
                      : "warning"
                  }
                >
                  {activeChild.account_status === "rejected"
                    ? t.guardian.rejectedAccount
                    : activeChild.account_status === "suspended"
                    ? t.guardian.suspendedAccount
                    : t.guardian.pendingApproval}
                </Badge>
              </div>
            )}

            {/* Child Overview Cards */}
            <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
              <div className="p-5 rounded-2xl bg-surface border border-line space-y-1">
                <div className="text-xs text-fg-muted inline-flex items-center justify-between gap-1.5 w-full">
                  <span className="inline-flex items-center gap-1.5">
                    <GraduationCap className="w-4 h-4 text-brand" />
                    <span>Student Profile</span>
                  </span>
                  <Badge
                    variant={
                      activeChild.account_status === "active" && activeChild.is_approved
                        ? "success"
                        : activeChild.account_status === "rejected" ||
                          activeChild.account_status === "suspended"
                        ? "danger"
                        : "warning"
                    }
                  >
                    {activeChild.account_status === "active" && activeChild.is_approved
                      ? t.common.active
                      : activeChild.account_status === "rejected"
                      ? t.common.rejected
                      : activeChild.account_status === "suspended"
                      ? "Suspended"
                      : t.common.pending}
                  </Badge>
                </div>
                <div className="text-lg font-semibold text-fg truncate">
                  {activeChild.full_name}
                </div>
                <div className="text-xs text-fg-muted">
                  {activeChild.semester_name || "Active Term"} •{" "}
                  {activeChild.department_name || "Academic Unit"} •{" "}
                  <span className="font-mono">{activeChild.student_id || "PENDING"}</span>
                </div>
              </div>

              <div className="p-5 rounded-2xl bg-surface border border-line space-y-1">
                <div className="text-xs text-fg-muted inline-flex items-center gap-1.5">
                  <CreditCard className="w-4 h-4 text-brand" />
                  <span>Outstanding Tuition Dues</span>
                </div>
                <div
                  className={`text-2xl font-semibold tabular-nums ${
                    totalPendingDues > 0 ? "text-warning" : "text-success"
                  }`}
                >
                  ৳{totalPendingDues.toLocaleString()}
                </div>
                <div className="text-xs text-fg-muted">
                  {totalPendingDues > 0
                    ? "Payable via bKash / SSLCommerz in Student Portal"
                    : "All billed dues cleared"}
                </div>
              </div>

              <div className="p-5 rounded-2xl bg-surface border border-line space-y-1">
                <div className="text-xs text-fg-muted inline-flex items-center gap-1.5">
                  <CalendarCheck2 className="w-4 h-4 text-brand" />
                  <span>{t.guardian.attendanceSummary}</span>
                </div>
                <div className="text-2xl font-semibold text-fg tabular-nums">
                  {activeAttendance?.attendancePct != null
                    ? `${activeAttendance.attendancePct}%`
                    : "—"}
                </div>
                <div className="text-xs text-fg-muted tabular-nums">
                  {activeAttendance && activeAttendance.totalClasses > 0
                    ? `${activeAttendance.presentCount} present • ${activeAttendance.lateCount} late • ${activeAttendance.absentCount} absent${
                        activeAttendance.excusedCount > 0
                          ? ` • ${activeAttendance.excusedCount} excused`
                          : ""
                      }`
                    : "No attendance sessions logged yet"}
                </div>
              </div>

              <div className="p-5 rounded-2xl bg-surface border border-line space-y-1">
                <div className="text-xs text-fg-muted inline-flex items-center gap-1.5">
                  <Bell className="w-4 h-4 text-warning" />
                  <span>Morning Absent Alerts</span>
                </div>
                <div className="text-2xl font-semibold text-fg tabular-nums">
                  {absentAlerts.filter((a) => !a.is_acknowledged).length}
                </div>
                <div className="text-xs text-fg-muted">
                  Unacknowledged attendance alerts
                </div>
              </div>
            </div>

            {/* Absent Alerts Panel */}
            <section className="rounded-2xl bg-surface border border-line p-5 space-y-3">
              <h2 className="text-base font-semibold text-fg flex items-center gap-2">
                <AlertTriangle className="w-4 h-4 text-warning" />
                <span>Attendance &amp; Absent Alerts</span>
              </h2>
              {absentAlerts.length === 0 ? (
                <p className="text-xs text-fg-muted py-3">
                  No absent alerts recorded. Your child&apos;s attendance is clear.
                </p>
              ) : (
                <div className="divide-y divide-line">
                  {absentAlerts.map((alert) => (
                    <div
                      key={alert.id}
                      className="py-3 flex flex-wrap items-center justify-between gap-3 text-xs"
                    >
                      <div className="space-y-0.5">
                        <div className="font-semibold text-fg">
                          Absent on {alert.date_str} · {alert.course_title || alert.course_code}
                        </div>
                        <div className="text-fg-muted">
                          Marked by {alert.teacher_name} • Student: {alert.student_name}
                        </div>
                      </div>
                      {alert.is_acknowledged ? (
                        <Badge variant="success">
                          <CheckCircle2 className="w-3 h-3 mr-1 inline" />
                          Acknowledged
                        </Badge>
                      ) : (
                        <Button
                          type="button"
                          variant="secondary"
                          size="sm"
                          loading={ackingAlertId === alert.id}
                          disabled={ackingAlertId === alert.id}
                          onClick={() => void handleAck(alert.id)}
                          className="min-h-[44px]"
                        >
                          Acknowledge
                        </Button>
                      )}
                    </div>
                  ))}
                </div>
              )}

              {activeAttendance && activeAttendance.recentRecords.length > 0 && (
                <div className="pt-3 border-t border-line space-y-2">
                  <div className="text-xs font-semibold text-fg-muted">
                    Recent Class Attendance Log
                  </div>
                  <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2">
                    {activeAttendance.recentRecords.slice(0, 6).map((rec) => (
                      <div
                        key={rec.id}
                        className="p-3 rounded-xl bg-surface-2 border border-line flex items-center justify-between gap-2 text-xs"
                      >
                        <div className="min-w-0">
                          <div className="font-mono font-semibold text-fg truncate">
                            {rec.course_code}
                          </div>
                          <div className="text-[11px] text-fg-muted tabular-nums truncate">
                            {rec.date_str}
                          </div>
                        </div>
                        <Badge
                          variant={
                            rec.status === "present"
                              ? "success"
                              : rec.status === "late"
                                ? "warning"
                                : rec.status === "absent"
                                  ? "danger"
                                  : "neutral"
                          }
                        >
                          {rec.status}
                        </Badge>
                      </div>
                    ))}
                  </div>
                </div>
              )}
            </section>

            {/* Published Exam Results */}
            <section className="rounded-2xl bg-surface border border-line p-5 space-y-3">
              <h2 className="text-base font-semibold text-fg flex items-center gap-2">
                <Award className="w-4 h-4 text-brand" />
                <span>{t.guardian.publishedResults}</span>
              </h2>
              {activeGrades.length === 0 ? (
                <p className="text-xs text-fg-muted py-2">
                  {t.guardian.noPublishedResults}
                </p>
              ) : (
                <div className="overflow-x-auto rounded-xl border border-line">
                  <table className="w-full text-left border-collapse text-xs">
                    <thead className="bg-surface-2 text-fg-muted border-b border-line">
                      <tr>
                        <th className="px-3.5 py-2.5 font-semibold">Course</th>
                        <th className="px-3.5 py-2.5 font-semibold">Term</th>
                        <th className="px-3.5 py-2.5 font-semibold text-right">Marks</th>
                        <th className="px-3.5 py-2.5 font-semibold text-right">GPA</th>
                        <th className="px-3.5 py-2.5 font-semibold text-right">Grade</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-line">
                      {activeGrades.map((g) => (
                        <tr key={g.id}>
                          <td className="px-3.5 py-2.5">
                            <span className="font-mono font-semibold text-brand">
                              {g.course_code}
                            </span>
                            <span className="text-fg ml-2">{g.course_title}</span>
                          </td>
                          <td className="px-3.5 py-2.5 text-fg-muted">
                            {g.exam_term_name || g.semester_name || "Term"}
                          </td>
                          <td className="px-3.5 py-2.5 text-right font-mono tabular-nums text-fg">
                            {g.total}
                          </td>
                          <td className="px-3.5 py-2.5 text-right font-mono tabular-nums text-fg">
                            {g.gpa.toFixed(2)}
                          </td>
                          <td className="px-3.5 py-2.5 text-right">
                            <Badge variant={g.letter_grade === "F" ? "danger" : "success"}>
                              {g.letter_grade}
                            </Badge>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </section>

            {/* Fee & Invoice Summary */}
            <section className="rounded-2xl bg-surface border border-line p-5 space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h2 className="text-base font-semibold text-fg flex items-center gap-2">
                  <Receipt className="w-4 h-4 text-brand" />
                  <span>{t.guardian.feeInvoices}</span>
                </h2>
                {activeFees && (
                  <span className="text-xs text-fg-muted tabular-nums">
                    Paid: <strong className="text-success">৳{activeFees.totalPaidAmount.toLocaleString()}</strong> • Due:{" "}
                    <strong className={totalPendingDues > 0 ? "text-warning" : "text-fg"}>
                      ৳{totalPendingDues.toLocaleString()}
                    </strong>
                  </span>
                )}
              </div>

              {activeFees && activeFees.invoices.length > 0 ? (
                <div className="divide-y divide-line">
                  {activeFees.invoices.map((inv) => (
                    <div
                      key={inv.id}
                      className="py-3 flex flex-wrap items-center justify-between gap-3 text-xs"
                    >
                      <div className="space-y-0.5">
                        <div className="font-semibold text-fg">
                          <span className="font-mono text-brand mr-2">{inv.invoice_no}</span>
                          {inv.term_label}
                        </div>
                        <div className="text-fg-muted tabular-nums">
                          Due Date: {inv.due_date} • Total ৳{inv.total_amount.toLocaleString()} • Paid ৳
                          {inv.paid_amount.toLocaleString()}
                        </div>
                      </div>
                      <div className="flex items-center gap-2.5">
                        <span className="font-mono font-semibold tabular-nums text-fg">
                          Due ৳{inv.due_amount.toLocaleString()}
                        </span>
                        <Badge
                          variant={
                            inv.status === "Paid"
                              ? "success"
                              : inv.status === "Overdue"
                                ? "danger"
                                : "warning"
                          }
                        >
                          {inv.status}
                        </Badge>
                      </div>
                    </div>
                  ))}
                </div>
              ) : activeFees && activeFees.payments.length > 0 ? (
                <div className="divide-y divide-line">
                  {activeFees.payments.map((p) => (
                    <div
                      key={p.id}
                      className="py-3 flex flex-wrap items-center justify-between gap-3 text-xs"
                    >
                      <div className="space-y-0.5">
                        <div className="font-semibold text-fg">
                          <span className="font-mono text-brand mr-2">{p.transaction_id}</span>
                          {p.semester_name}
                        </div>
                        <div className="text-fg-muted">
                          Method: {p.payment_method}
                        </div>
                      </div>
                      <div className="flex items-center gap-2.5">
                        <span className="font-mono font-semibold tabular-nums text-fg">
                          ৳{p.amount.toLocaleString()}
                        </span>
                        <Badge
                          variant={
                            p.status === "Paid"
                              ? "success"
                              : p.status === "Overdue"
                                ? "danger"
                                : "warning"
                          }
                        >
                          {p.status}
                        </Badge>
                      </div>
                    </div>
                  ))}
                </div>
              ) : (
                <p className="text-xs text-fg-muted py-2">
                  No fee invoices or transactions recorded for this student yet.
                </p>
              )}
            </section>

            {/* Recent Notices */}
            <section className="rounded-2xl bg-surface border border-line p-5 space-y-3">
              <h2 className="text-base font-semibold text-fg">
                {t.guardian.recentCirculars}
              </h2>
              {notices.length === 0 ? (
                <p className="text-xs text-fg-muted">{t.guardian.noCirculars}</p>
              ) : (
                <div className="divide-y divide-line">
                  {notices.map((n) => (
                    <button
                      key={n.id}
                      type="button"
                      onClick={() => setSelectedNotice(n)}
                      className="w-full min-h-[44px] py-3 px-2 -mx-2 rounded-xl text-left flex items-center justify-between gap-3 hover:bg-surface-2 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand cursor-pointer"
                    >
                      <div className="min-w-0 flex-1 space-y-1">
                        <div className="flex flex-wrap items-center gap-2">
                          {n.pinned && (
                            <Badge variant="brand">
                              <Pin className="w-3 h-3 mr-1 inline" />
                              Pinned
                            </Badge>
                          )}
                          <Badge variant="neutral">{n.category}</Badge>
                          <span className="text-xs text-fg-muted">
                            {n.created_at
                              ? new Date(n.created_at).toLocaleDateString()
                              : ""}
                          </span>
                        </div>
                        <div className="text-sm font-semibold text-fg">
                          {n.title}
                        </div>
                        <p className="text-xs text-fg-muted line-clamp-2">
                          {n.body}
                        </p>
                      </div>
                      <ChevronRight
                        className="w-4 h-4 text-fg-muted shrink-0"
                        aria-hidden="true"
                      />
                    </button>
                  ))}
                </div>
              )}
            </section>

            <Modal
              open={Boolean(selectedNotice)}
              onClose={() => setSelectedNotice(null)}
              title={selectedNotice?.title || "Institutional Notice"}
              size="lg"
            >
              {selectedNotice && (
                <div className="space-y-4">
                  <div className="flex flex-wrap items-center gap-2">
                    {selectedNotice.pinned && (
                      <Badge variant="brand">
                        <Pin className="w-3 h-3 mr-1 inline" />
                        Pinned
                      </Badge>
                    )}
                    <Badge variant="neutral">{selectedNotice.category}</Badge>
                    {selectedNotice.department_name && (
                      <Badge variant="neutral">
                        {selectedNotice.department_name}
                      </Badge>
                    )}
                  </div>
                  <div className="text-xs text-fg-muted">
                    {selectedNotice.author_name || "Institutional Administration"}
                    {selectedNotice.created_at
                      ? ` • ${new Date(selectedNotice.created_at).toLocaleDateString()}`
                      : ""}
                  </div>
                  <div className="border-t border-line pt-4 text-sm text-fg leading-relaxed whitespace-pre-line">
                    {selectedNotice.body}
                  </div>
                  {Array.isArray(selectedNotice.attachments) &&
                    selectedNotice.attachments.length > 0 && (
                      <div className="border-t border-line pt-4 space-y-2">
                        <div className="text-xs font-semibold text-fg">
                          Attachments
                        </div>
                        <div className="flex flex-col gap-2">
                          {selectedNotice.attachments.map((att, idx) => {
                            const url =
                              typeof att === "string"
                                ? att.trim()
                                : (att as { url?: string })?.url?.trim() || "";
                            if (!url) return null;
                            const label =
                              typeof att === "string"
                                ? url.split("/").pop()?.split("?")[0] ||
                                  `Attachment ${idx + 1}`
                                : (att as { name?: string })?.name ||
                                  `Attachment ${idx + 1}`;
                            return (
                              <a
                                key={`${url}-${idx}`}
                                href={url}
                                target="_blank"
                                rel="noopener noreferrer"
                                className="min-h-[44px] px-3 py-2 rounded-xl border border-line bg-surface-2 hover:border-brand/50 flex items-center gap-2 text-xs font-medium text-brand transition-colors"
                              >
                                <FileText className="w-4 h-4 shrink-0" />
                                <span className="truncate">{label}</span>
                              </a>
                            );
                          })}
                        </div>
                      </div>
                    )}
                </div>
              )}
            </Modal>
          </div>
        ) : null}
      </main>
    </div>
  );
}
