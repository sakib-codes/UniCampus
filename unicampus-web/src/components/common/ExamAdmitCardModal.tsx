"use client";

import React, { useEffect, useMemo, useState } from "react";
import Link from "next/link";
import {
  CheckCircle2,
  AlertTriangle,
  Printer,
  GraduationCap,
  ShieldCheck,
  CreditCard,
} from "lucide-react";
import { Modal } from "@/components/ui/Modal";
import { Button } from "@/components/ui/Button";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import {
  fetchStudentAttendanceSummary,
  type StudentAttendanceSummary,
} from "@/lib/attendanceService";
import {
  ACTIVE_TERM,
  formatYearSemester,
} from "@/lib/canonicalCampus";
import {
  BUILT_IN_ACADEMIC_PROGRAMS,
  resolveEffectiveAdvisingState,
} from "@/lib/academicPrograms";
import { resolveProgramTerminology } from "@/lib/programTerminology";
import { adminService } from "@/lib/services/adminService";
import { advisingService } from "@/lib/services/advisingService";
import { studentPaymentService } from "@/lib/services/studentPaymentService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { BillingModel } from "@/types/admin";

interface ExamAdmitCardModalProps {
  open: boolean;
  onClose: () => void;
  studentProfileId?: string;
  studentName: string;
  studentId: string;
  departmentId?: string;
  departmentName: string;
  semesterName: string;
  batch?: string;
  photoUrl?: string | null;
  billingModel?: BillingModel;
  enrolledCredits?: number | null;
  academicHold?: boolean;
  financialHold?: boolean;
  studentIdLabel?: string;
  termLabel?: string;
  unitLabel?: string;
  courseLabel?: string;
  campusName?: string;
  controllerName?: string;
}

interface ExamScheduleRow {
  code: string;
  title: string;
  date: string;
  time: string;
  hall: string;
  attendance: number | null;
}

export function ExamAdmitCardModal({
  open,
  onClose,
  studentProfileId,
  studentName,
  studentId,
  departmentId,
  departmentName,
  semesterName,
  batch,
  photoUrl,
  billingModel,
  enrolledCredits,
  academicHold = false,
  financialHold = false,
  studentIdLabel,
  termLabel,
  unitLabel,
  courseLabel,
  campusName,
  controllerName,
}: ExamAdmitCardModalProps) {
  const { currentUser, isDemoMode } = useAdminAuth();
  const branding = useInstitutionBranding();
  const [financeRevision, setFinanceRevision] = useState(0);
  const [liveDataRevision, setLiveDataRevision] = useState(0);
  const [attendanceSummary, setAttendanceSummary] =
    useState<StudentAttendanceSummary | null>(null);

  const departments = adminService.getDepartments();
  const programs = adminService.getPrograms();
  const programPool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;
  const studentDept = departments.find(
    (d) =>
      (departmentId && d.id === departmentId) ||
      (departmentName && d.name.toLowerCase() === departmentName.toLowerCase()) ||
      (departmentName && d.code.toLowerCase() === departmentName.toLowerCase())
  );
  const targetProgramId = currentUser?.program_id || studentDept?.program_id;
  const studentProgram =
    (targetProgramId
      ? programPool.find(
          (p) => p.id === targetProgramId || p.slug === targetProgramId
        )
      : undefined) ||
    programPool.find((p) => p.slug === "undergraduate") ||
    programPool.find((p) => p.is_enabled) ||
    BUILT_IN_ACADEMIC_PROGRAMS[3];
  const instTerms = resolveProgramTerminology(studentProgram);
  const resolvedIdLabel = studentIdLabel || instTerms.studentIdLabel;
  const resolvedTermLabel = termLabel || instTerms.termLabel;
  const resolvedUnitLabel = unitLabel || instTerms.unitLabel;
  const resolvedCourseLabel = courseLabel || instTerms.courseLabel;

  const targetDeptId = studentDept?.id || departmentId || undefined;
  const allDeptSubjectsForAdvising = adminService.getSubjects(targetDeptId);
  const deptSemestersForAdvising = targetDeptId
    ? adminService.getSemesters(targetDeptId)
    : [];
  const targetSemMatch = deptSemestersForAdvising.find(
    (sem) =>
      String(sem.name).trim().toLowerCase() === semesterName.trim().toLowerCase()
  );
  const semSubjectsForAdvising = targetSemMatch
    ? allDeptSubjectsForAdvising.filter((s) => s.semester_id === targetSemMatch.id)
    : [];
  const deptSubjectsForAdvising =
    semSubjectsForAdvising.length > 0
      ? semSubjectsForAdvising
      : allDeptSubjectsForAdvising;
  const effectiveAdvisingState = resolveEffectiveAdvisingState(
    studentProgram,
    studentDept,
    deptSubjectsForAdvising
  );
  const resolvedProfileId = studentProfileId ?? currentUser?.id;
  const advisingSubmission = advisingService.getStudentSubmission(
    studentId,
    resolvedProfileId
  );
  const registrationVerified = effectiveAdvisingState.advisingEnabled
    ? advisingSubmission?.status === "approved"
    : true;

  const studentCtx = useMemo(
    () => ({
      id: studentProfileId ?? currentUser?.id,
      studentId,
      name: studentName,
      departmentName,
      semesterName,
      billingModel,
      enrolledCredits,
    }),
    [
      billingModel,
      currentUser?.id,
      departmentName,
      enrolledCredits,
      semesterName,
      studentId,
      studentName,
      studentProfileId,
    ]
  );

  useEffect(() => {
    if (!open) return;
    let cancelled = false;

    const bumpFinance = () => setFinanceRevision((v) => v + 1);
    window.addEventListener("unicampus:finance-updated", bumpFinance);

    void studentPaymentService.hydrateFromSupabase(studentCtx).then(() => {
      if (!cancelled) setFinanceRevision((v) => v + 1);
    });

    if (!isDemoMode && supabaseSyncBridge.isLive()) {
      void Promise.all([
        adminService.hydrateFromSupabase(),
        advisingService.hydrateFromSupabase(),
        fetchStudentAttendanceSummary({
          studentProfileId: studentCtx.id,
          studentId: studentCtx.studentId,
        }),
      ]).then(([, , summary]) => {
        if (cancelled) return;
        setAttendanceSummary(summary);
        setLiveDataRevision((v) => v + 1);
      });
    } else {
      void fetchStudentAttendanceSummary({
        studentProfileId: studentCtx.id,
        studentId: studentCtx.studentId,
      }).then((summary) => {
        if (cancelled) return;
        setAttendanceSummary(summary);
        setLiveDataRevision((v) => v + 1);
      });
    }

    return () => {
      cancelled = true;
      window.removeEventListener("unicampus:finance-updated", bumpFinance);
    };
  }, [isDemoMode, open, studentCtx]);

  const duesSummary = useMemo(() => {
    void financeRevision;
    if (!open) return { totalDue: 0 };
    const invoices = studentPaymentService.getInvoices(studentCtx);
    const totalDue = invoices.reduce((sum, inv) => sum + inv.due_amount, 0);
    return { totalDue };
  }, [financeRevision, open, studentCtx]);

  const scheduleRows = useMemo<ExamScheduleRow[]>(() => {
    void liveDataRevision;

    const deptSubjects = adminService.getSubjects(departmentId || undefined);
    const deptSemesters = departmentId
      ? adminService.getSemesters(departmentId)
      : [];
    const matchedSemester = deptSemesters.find(
      (sem) =>
        String(sem.name).trim().toLowerCase() === semesterName.trim().toLowerCase()
    );
    const semesterSubjects = matchedSemester
      ? deptSubjects.filter((s) => s.semester_id === matchedSemester.id)
      : [];
    const fallbackSubjects =
      semesterSubjects.length > 0 ? semesterSubjects : deptSubjects;

    const subjectsByCode = new Map(
      deptSubjects.map((s) => [s.code.trim().toUpperCase(), s])
    );
    const routines = adminService.getRoutines(departmentName, semesterName);
    const routineByCode = new Map(
      routines.map((r) => [r.subject_code.trim().toUpperCase(), r])
    );

    const submission = advisingService.getStudentSubmission(studentId);
    const approvedCodes =
      submission && submission.status === "approved" && submission.items.length > 0
        ? submission.items.map((item) => item.courseCode.trim().toUpperCase())
        : fallbackSubjects.map((s) => s.code.trim().toUpperCase());

    const summaryCodes = attendanceSummary
      ? Object.keys(attendanceSummary.byCourse)
      : [];
    const allCodes = Array.from(new Set([...approvedCodes, ...summaryCodes]));

    return allCodes.map((code) => {
      const sub = subjectsByCode.get(code);
      const stat = attendanceSummary?.byCourse[code];
      const routine = routineByCode.get(code);
      return {
        code,
        title: sub?.title || stat?.courseTitle || routine?.subject_title || code,
        date: "Exam Schedule TBA",
        time: "Per COE Circular",
        hall: routine?.room || "Exam Hall TBA",
        attendance: stat && stat.totalClasses > 0 ? stat.pct : null,
      };
    });
  }, [
    attendanceSummary,
    departmentId,
    departmentName,
    liveDataRevision,
    semesterName,
    studentId,
  ]);

  const loggedRows = useMemo(
    () => scheduleRows.filter((c) => c.attendance !== null),
    [scheduleRows]
  );
  const hasLoggedAttendance = loggedRows.length > 0;
  const minAttendanceMet =
    hasLoggedAttendance && loggedRows.every((c) => (c.attendance ?? 0) >= 75);
  const duesCleared = duesSummary.totalDue === 0 && !financialHold;
  const attendanceCleared = minAttendanceMet && !academicHold;
  const isFullyEligible = duesCleared && attendanceCleared && registrationVerified;

  const attendanceStatusCopy = useMemo(() => {
    if (academicHold) return "Academic Hold Active";
    if (!hasLoggedAttendance) return "Pending sessions";
    if (!minAttendanceMet) return "Attendance Deficit (<75%)";
    const lowest = Math.min(...loggedRows.map((r) => r.attendance ?? 100));
    return `All courses ≥ ${lowest}%`;
  }, [
    academicHold,
    hasLoggedAttendance,
    loggedRows,
    minAttendanceMet,
  ]);

  const handlePrint = () => {
    if (typeof window !== "undefined") {
      window.print();
    }
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      size="xl"
      title={`${resolvedTermLabel} Final Exam Admit Card`}
      description="Official examination clearance and printable hall entry pass."
    >
      <div className="space-y-5 pt-1 pb-2 max-h-[78dvh] overflow-y-auto pr-1">
        {/* Eligibility Verification Strip */}
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5 text-xs print:hidden">
          <div
            className={`p-3 rounded-xl border flex items-center gap-2 ${
              registrationVerified
                ? "bg-success-light border-success/25"
                : "bg-warning-light border-warning/30"
            }`}
          >
            {registrationVerified ? (
              <CheckCircle2 className="w-4 h-4 text-success shrink-0" />
            ) : (
              <AlertTriangle className="w-4 h-4 text-warning shrink-0" />
            )}
            <div>
              <div className="font-semibold text-fg">Registration</div>
              <div
                className={`text-[11px] ${
                  registrationVerified ? "text-success" : "text-warning"
                }`}
              >
                {registrationVerified
                  ? !effectiveAdvisingState.advisingEnabled
                    ? "Auto-Enrolled (Closed Credit)"
                    : "Verified Active"
                  : advisingSubmission?.status === "submitted"
                  ? "Pending Advisor Review"
                  : advisingSubmission?.status === "revision_requested"
                  ? "Revision Requested"
                  : "Advising Not Submitted"}
              </div>
            </div>
          </div>

          <div
            className={`p-3 rounded-xl border flex items-center gap-2 ${
              !attendanceCleared
                ? !hasLoggedAttendance && !academicHold
                  ? "bg-surface-2 border-line"
                  : "bg-danger-light border-danger/25"
                : "bg-success-light border-success/25"
            }`}
          >
            {attendanceCleared ? (
              <CheckCircle2 className="w-4 h-4 shrink-0 text-success" />
            ) : !hasLoggedAttendance && !academicHold ? (
              <AlertTriangle className="w-4 h-4 text-warning shrink-0" />
            ) : (
              <AlertTriangle className="w-4 h-4 text-danger shrink-0" />
            )}
            <div>
              <div className="font-semibold text-fg">Attendance (&ge;75%)</div>
              <div
                className={`text-[11px] ${
                  attendanceCleared
                    ? "text-success"
                    : !hasLoggedAttendance && !academicHold
                    ? "text-fg-muted"
                    : "text-danger"
                }`}
              >
                {attendanceStatusCopy}
              </div>
            </div>
          </div>

          <div
            className={`p-3 rounded-xl border flex items-center justify-between gap-2 ${
              duesCleared
                ? "bg-success-light border-success/25"
                : "bg-warning-light border-warning/30"
            }`}
          >
            <div className="flex items-center gap-2 min-w-0">
              {duesCleared ? (
                <CheckCircle2 className="w-4 h-4 text-success shrink-0" />
              ) : (
                <AlertTriangle className="w-4 h-4 text-warning shrink-0" />
              )}
              <div className="min-w-0">
                <div className="font-semibold text-fg">Tuition Clearance</div>
                <div
                  className={`text-[11px] truncate ${
                    duesCleared ? "text-success" : "text-warning"
                  }`}
                >
                  {duesCleared
                    ? "100% Cleared"
                    : `৳${duesSummary.totalDue.toLocaleString()} due`}
                </div>
              </div>
            </div>
            {!duesCleared && (
              <Link
                href="/payments"
                onClick={onClose}
                className="min-h-[44px] px-3 py-1 rounded-lg bg-surface border border-line text-[11px] font-semibold text-brand hover:bg-surface-2 shrink-0 inline-flex items-center gap-1"
              >
                <CreditCard className="w-3 h-3" />
                <span>Pay</span>
              </Link>
            )}
          </div>
        </div>

        {/* Printable Admit Card Sheet */}
        <div className="p-6 rounded-2xl bg-surface border border-line space-y-5 font-sans print:border-none print:p-0">
          {/* Institutional Letterhead */}
          <div className="flex items-start justify-between gap-4 border-b border-line pb-4">
            <div className="flex items-center gap-3">
              <div className="w-11 h-11 rounded-xl bg-brand text-on-brand flex items-center justify-center shrink-0 overflow-hidden">
                {branding.logoUrl ? (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img
                    src={branding.logoUrl}
                    alt={branding.name}
                    className="w-full h-full object-contain bg-surface p-1"
                  />
                ) : (
                  <GraduationCap className="w-6 h-6" />
                )}
              </div>
              <div>
                <h2 className="text-base sm:text-lg font-semibold text-fg leading-tight">
                  {branding.name}
                </h2>
                <p className="text-xs text-fg-muted">
                  {branding.tagline} • Office of the Controller of Examinations
                </p>
                <p className="text-[11px] font-semibold text-brand mt-0.5 uppercase">
                  Official {resolvedTermLabel} Final Admit Card • {ACTIVE_TERM}
                </p>
              </div>
            </div>

            <div className="text-right text-xs space-y-1 shrink-0">
              <span className="inline-block px-2 py-0.5 rounded font-mono font-semibold bg-surface-2 text-fg border border-line">
                PASS: {branding.shortName}-COE-{studentId.slice(-4) || String(new Date().getFullYear())}
              </span>
              <div className="text-[11px]">
                {isFullyEligible ? (
                  <span className="text-success font-semibold">CLEARED FOR HALL ENTRY</span>
                ) : (
                  <span className="text-warning font-semibold">
                    {!duesCleared && !attendanceCleared
                      ? "PROVISIONAL PREVIEW (DUES & ATTENDANCE PENDING)"
                      : !duesCleared
                      ? "PROVISIONAL PREVIEW (DUES PENDING)"
                      : !registrationVerified
                      ? "PROVISIONAL PREVIEW (REGISTRATION PENDING)"
                      : "PROVISIONAL PREVIEW (ATTENDANCE / ACADEMIC HOLD)"}
                  </span>
                )}
              </div>
            </div>
          </div>

          {/* Student Details + Photo */}
          <div className="flex flex-col sm:flex-row items-start gap-4 p-4 rounded-xl bg-surface-2 border border-line">
            <div className="w-16 h-20 rounded-xl bg-surface border border-line overflow-hidden flex items-center justify-center shrink-0">
              {photoUrl ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={photoUrl} alt={studentName} className="w-full h-full object-cover" />
              ) : (
                <span className="text-sm font-semibold text-brand">
                  {studentName.slice(0, 2).toUpperCase()}
                </span>
              )}
            </div>

            <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 flex-1 text-xs">
              <div>
                <span className="text-fg-muted block text-[11px]">Student Name</span>
                <strong className="text-fg">{studentName}</strong>
              </div>
              <div>
                <span className="text-fg-muted block text-[11px]">{resolvedIdLabel}</span>
                <strong className="font-mono text-brand">{studentId}</strong>
              </div>
              <div>
                <span className="text-fg-muted block text-[11px]">{resolvedUnitLabel}</span>
                <strong className="text-fg">{departmentName}</strong>
              </div>
              <div>
                <span className="text-fg-muted block text-[11px]">{resolvedTermLabel}</span>
                <strong className="text-fg">{formatYearSemester(semesterName)}</strong>
              </div>
              <div>
                <span className="text-fg-muted block text-[11px]">Batch / Session</span>
                <strong className="text-fg">
                  {batch || "Current Cohort"}
                </strong>
              </div>
              <div className="col-span-2 sm:col-span-3">
                <span className="text-fg-muted block text-[11px]">Examination Center</span>
                <strong className="text-fg">
                  {campusName || `${branding.name} Main Campus`}
                </strong>
              </div>
            </div>
          </div>

          {/* Exam Schedule Table */}
          <div className="border border-line rounded-xl overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-surface-2 border-b border-line text-fg-muted">
                <tr>
                  <th className="py-2.5 px-3 font-mono font-semibold">Code</th>
                  <th className="py-2.5 px-3 font-semibold">{resolvedCourseLabel} Title</th>
                  <th className="py-2.5 px-3 font-semibold">Date &amp; Time</th>
                  <th className="py-2.5 px-3 font-semibold">Hall &amp; Seat</th>
                  <th className="py-2.5 px-3 font-semibold text-right">Attendance</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-line">
                {scheduleRows.length === 0 ? (
                  <tr>
                    <td
                      colSpan={5}
                      className="py-6 px-3 text-center text-xs text-fg-muted"
                    >
                      No enrolled courses or attendance sessions logged yet.
                    </td>
                  </tr>
                ) : (
                  scheduleRows.map((row) => (
                    <tr key={row.code}>
                      <td className="py-2.5 px-3 font-mono font-bold text-brand">
                        {row.code}
                      </td>
                      <td className="py-2.5 px-3 font-medium text-fg">
                        {row.title}
                      </td>
                      <td className="py-2.5 px-3 text-fg-muted">
                        {row.date} • {row.time}
                      </td>
                      <td className="py-2.5 px-3 text-fg font-medium">
                        {row.hall}
                      </td>
                      <td
                        className={`py-2.5 px-3 text-right font-mono font-semibold ${
                          row.attendance === null
                            ? "text-fg-muted"
                            : row.attendance >= 75
                            ? "text-success"
                            : "text-danger"
                        }`}
                      >
                        {row.attendance === null ? "—" : `${row.attendance}%`}
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>

          {/* Rules & Signature */}
          <div className="pt-4 flex flex-col sm:flex-row sm:items-end justify-between gap-4 border-t border-line text-xs">
            <div className="space-y-1 text-[11px] text-fg-muted max-w-md">
              <div className="font-semibold text-fg flex items-center gap-1.5">
                <ShieldCheck className="w-3.5 h-3.5 text-brand" />
                <span>Exam Hall Instructions</span>
              </div>
              <p>1. Carry both this Admit Card and your Official Student Academic ID Card.</p>
              <p>2. Report to the examination hall at least 20 minutes prior to start time.</p>
            </div>

            <div className="text-center w-52 border-t border-line pt-2 shrink-0">
              <p className="font-semibold text-fg">
                {controllerName || "Office of the Controller of Examinations"}
              </p>
              <p className="text-[11px] text-fg-muted">
                {branding.shortName} Examination Authority
              </p>
            </div>
          </div>
        </div>

        {/* Footer Controls */}
        <div className="flex items-center justify-end gap-3 pt-2 border-t border-line print:hidden">
          <Button variant="secondary" size="md" onClick={onClose}>
            Close
          </Button>
          <Button
            variant="primary"
            size="md"
            onClick={handlePrint}
            leftIcon={<Printer className="w-4 h-4" />}
          >
            Print Admit Card
          </Button>
        </div>
      </div>
    </Modal>
  );
}
