"use client";

import React, { useEffect, useMemo, useState } from "react";
import {
  CheckCircle2,
  Clock,
  AlertTriangle,
  Lock,
  RotateCcw,
  BookOpen,
  Search,
  X,
} from "lucide-react";
import {
  Badge,
  Button,
  Collapse,
  EmptyState,
  MotionSection,
  PageHeader,
  Tabs,
  Toast,
} from "@/components/ui";
import {
  buildLiveAdvisingOfferings,
  detectScheduleClashes,
  evaluatePrerequisites,
  normalizeCourseCode,
} from "@/components/advising/advisingData";
import { filterStudentPublishedGrades } from "@/components/progress/progressHelpers";
import {
  advisingService,
  calculateSubmissionCredits,
  type AdvisingSubmissionRecord,
} from "@/lib/services/advisingService";
import { formatProgramDuration, formatYearSemester } from "@/lib/canonicalCampus";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import {
  supabaseSyncBridge,
  type SyncStudentGradeRow,
} from "@/lib/supabase/syncBridge";
import {
  BUILT_IN_ACADEMIC_PROGRAMS,
  resolveEffectiveAdvisingState,
  resolveEffectiveBillingModel,
  resolveEffectiveGradingScale,
} from "@/lib/academicPrograms";
import { studentPaymentService } from "@/lib/services/studentPaymentService";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { useAdminAuth } from "@/context/AdminAuthContext";

type QueueFilter = "all" | "submitted" | "approved" | "revision_requested";

export default function TeacherAdvisingPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [catalogTick, setCatalogTick] = useState(0);
  const [submissions, setSubmissions] = useState<AdvisingSubmissionRecord[]>([]);
  const [allStudentGrades, setAllStudentGrades] = useState<SyncStudentGradeRow[]>([]);
  const [filter, setFilter] = useState<QueueFilter>("all");
  const [searchQuery, setSearchQuery] = useState("");
  const [revisionTargetId, setRevisionTargetId] = useState<string | null>(null);
  const [revisionNote, setRevisionNote] = useState("");
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone?: "success" | "danger";
  }>({
    open: false,
    message: "",
    tone: "success",
  });

  useEffect(() => {
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (hydrated) setCatalogTick((t) => t + 1);
    });
    void advisingService.hydrateFromSupabase();
    void bdEducationService.hydrateFromSupabase().then(() => {
      setCatalogTick((t) => t + 1);
    });

    const syncGrades = () => {
      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        void supabaseSyncBridge.fetchStudentGrades({}).then((rows) => {
          setAllStudentGrades(rows);
        });
        return;
      }
      try {
        const raw = localStorage.getItem("unicampus:all-student-grades");
        if (!raw) {
          setAllStudentGrades([]);
          return;
        }
        const parsed = JSON.parse(raw) as SyncStudentGradeRow[];
        setAllStudentGrades(Array.isArray(parsed) ? parsed : []);
      } catch {
        setAllStudentGrades([]);
      }
    };

    const syncSubmissions = () => {
      queueMicrotask(() => {
        setSubmissions(advisingService.getSubmissions());
        setCatalogTick((t) => t + 1);
      });
    };
    const bumpCatalog = () => setCatalogTick((t) => t + 1);

    syncSubmissions();
    syncGrades();
    window.addEventListener("unicampus:advising-updated", syncSubmissions);
    window.addEventListener("storage", syncSubmissions);
    window.addEventListener("unicampus:grades-updated", syncGrades);
    window.addEventListener("unicampus:departments-updated", bumpCatalog);
    window.addEventListener("unicampus:routines-updated", bumpCatalog);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bumpCatalog);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bumpCatalog);
    return () => {
      window.removeEventListener("unicampus:advising-updated", syncSubmissions);
      window.removeEventListener("storage", syncSubmissions);
      window.removeEventListener("unicampus:grades-updated", syncGrades);
      window.removeEventListener("unicampus:departments-updated", bumpCatalog);
      window.removeEventListener("unicampus:routines-updated", bumpCatalog);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bumpCatalog);
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bumpCatalog);
    };
  }, [isDemoMode]);

  const advisingContext = useMemo(() => {
    void catalogTick;
    const departments = adminService.getDepartments();
    const subjects = adminService.getSubjects();
    const programs = adminService.getPrograms();
    const routines = adminService.getRoutines();
    const semesters = adminService.getSemesters();
    const profiles = adminService.getProfiles();
    const examTerms = bdEducationService.getExamTerms();

    const faculty = resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      departments,
      subjects,
      programs
    );

    const programPool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;
    const enabledPrograms = programPool.filter((p) => p.is_enabled);
    const programMap = new Map(programPool.map((p) => [p.id, p]));
    const programBySlug = new Map(programPool.map((p) => [p.slug, p]));

    const openHybridDeptCodes = new Set<string>();
    const lockedCourseCodesByDept = new Map<string, Set<string>>();

    for (const dept of departments) {
      const prog =
        (dept.program_id ? programMap.get(dept.program_id) : undefined) ||
        programBySlug.get("undergraduate") ||
        enabledPrograms[0] ||
        null;

      // Skip departments whose parent program is disabled
      if (prog && !prog.is_enabled) continue;

      const deptSubjects = subjects.filter((s) => s.department_id === dept.id);
      const state = resolveEffectiveAdvisingState(prog, dept, deptSubjects);

      if (state.advisingEnabled) {
        openHybridDeptCodes.add(dept.code.toUpperCase());
        lockedCourseCodesByDept.set(
          dept.code.toUpperCase(),
          new Set(
            state.lockedCourseCodes.map(
              (c) => normalizeCourseCode(c) || c.trim().toUpperCase()
            )
          )
        );
      }
    }

    const facultyDeptCode = faculty.departmentCode.toUpperCase();
    const facultyDeptSupportsAdvising =
      openHybridDeptCodes.has(facultyDeptCode) ||
      faculty.effectiveAdvisingState.advisingEnabled;

    const institutionHasOpenOrHybrid = openHybridDeptCodes.size > 0;
    const isStrictlyClosed =
      !institutionHasOpenOrHybrid ||
      (currentUser?.role !== "admin" &&
        !facultyDeptSupportsAdvising &&
        departments.some((d) => d.code.toUpperCase() === facultyDeptCode));

    const activeOfferings = buildLiveAdvisingOfferings({
      subjects,
      routines,
      departments,
      semesters,
      approvedSubmissions: advisingService.getSubmissions(),
      studentGrades: [],
    });

    const publishedGrades = filterStudentPublishedGrades(
      allStudentGrades,
      examTerms
    );

    const subjectModeMap = new Map<string, "closed" | "open">();
    const subjectByNormCode = new Map<string, (typeof subjects)[number]>();
    for (const sub of subjects) {
      const norm = normalizeCourseCode(sub.code) || sub.code.trim().toUpperCase();
      subjectModeMap.set(norm, sub.credit_mode ?? "closed");
      subjectByNormCode.set(norm, sub);
    }
    for (const offering of activeOfferings) {
      const norm = normalizeCourseCode(offering.code) || offering.code.trim().toUpperCase();
      if (!subjectModeMap.has(norm)) {
        subjectModeMap.set(norm, offering.creditMode);
      }
    }

    return {
      faculty,
      departments,
      programPool,
      profiles,
      publishedGrades,
      subjectByNormCode,
      openHybridDeptCodes,
      lockedCourseCodesByDept,
      isStrictlyClosed,
      activeOfferings,
      subjectModeMap,
    };
  }, [allStudentGrades, catalogTick, currentUser, isDemoMode]);

  const {
    faculty,
    departments,
    programPool,
    profiles,
    publishedGrades,
    subjectByNormCode,
    openHybridDeptCodes,
    lockedCourseCodesByDept,
    isStrictlyClosed,
    activeOfferings,
    subjectModeMap,
  } = advisingContext;

  // Filter queue strictly to non-draft plans in Open/Hybrid departments AND faculty's own department (when non-admin)
  const eligibleSubmissions = useMemo(() => {
    if (isStrictlyClosed) return [];
    const facultyDeptId = (faculty.departmentId || "").trim();
    const facultyDeptObj = departments.find(
      (d) =>
        (facultyDeptId && d.id === facultyDeptId) ||
        d.code.trim().toLowerCase() === faculty.departmentCode.trim().toLowerCase()
    );
    const facultyTokens = new Set(
      [
        faculty.departmentCode,
        facultyDeptObj?.code,
        facultyDeptObj?.name,
        faculty.departmentName,
      ]
        .filter((v): v is string => Boolean(v && v.trim()))
        .map((v) => v.trim().toLowerCase())
    );
    const openHybridDeptIds = new Set(
      departments
        .filter((d) => openHybridDeptCodes.has(d.code.trim().toUpperCase()))
        .map((d) => d.id)
    );
    const isAdminUser = currentUser?.role === "admin";
    return submissions.filter((sub) => {
      if (sub.status === "draft") return false;
      const subDeptId = (sub.departmentId || "").trim();
      const subDeptToken = sub.departmentCode.trim().toLowerCase();
      const subDeptObj = departments.find(
        (d) =>
          (subDeptId && d.id === subDeptId) ||
          d.code.trim().toLowerCase() === subDeptToken ||
          d.name.trim().toLowerCase() === subDeptToken
      );
      const subDeptCodeUpper = (subDeptObj?.code || sub.departmentCode).trim().toUpperCase();
      if (
        openHybridDeptCodes.size > 0 &&
        !openHybridDeptCodes.has(subDeptCodeUpper) &&
        !(subDeptId && openHybridDeptIds.has(subDeptId))
      ) {
        return false;
      }
      if (!isDemoMode && !isAdminUser && (facultyDeptId || facultyTokens.size > 0)) {
        const matchesId =
          Boolean(subDeptId && facultyDeptId && subDeptId === facultyDeptId) ||
          Boolean(facultyDeptObj?.id && subDeptObj?.id === facultyDeptObj.id);
        const matchesToken =
          facultyTokens.has(subDeptToken) ||
          (subDeptObj
            ? facultyTokens.has(subDeptObj.code.trim().toLowerCase()) ||
              facultyTokens.has(subDeptObj.name.trim().toLowerCase())
            : false);
        if (!matchesId && !matchesToken) return false;
      }
      return true;
    });
  }, [
    submissions,
    departments,
    openHybridDeptCodes,
    isStrictlyClosed,
    faculty.departmentId,
    faculty.departmentCode,
    faculty.departmentName,
    currentUser?.role,
    isDemoMode,
  ]);

  const counts = useMemo(() => {
    const pending = eligibleSubmissions.filter((s) => s.status === "submitted").length;
    const approved = eligibleSubmissions.filter((s) => s.status === "approved").length;
    const revision = eligibleSubmissions.filter(
      (s) => s.status === "revision_requested"
    ).length;
    return { pending, approved, revision, total: eligibleSubmissions.length };
  }, [eligibleSubmissions]);

  const filtered = useMemo(() => {
    return eligibleSubmissions.filter((sub) => {
      if (filter !== "all" && sub.status !== filter) return false;
      if (!searchQuery.trim()) return true;
      const q = searchQuery.toLowerCase();
      return (
        sub.studentName.toLowerCase().includes(q) ||
        sub.studentId.toLowerCase().includes(q) ||
        sub.items.some((i) => i.courseCode.toLowerCase().includes(q))
      );
    });
  }, [eligibleSubmissions, filter, searchQuery]);

  const getSubmissionEvaluation = (sub: AdvisingSubmissionRecord) => {
    const normalizedSubStudentId = sub.studentId.trim().toLowerCase();
    const studentProfile = profiles.find(
      (p) =>
        (sub.studentProfileId && p.id === sub.studentProfileId) ||
        (p.student_id || "").trim().toLowerCase() === normalizedSubStudentId
    );
    const studentDept =
      departments.find(
        (d) =>
          (studentProfile?.department_id &&
            d.id === studentProfile.department_id) ||
          d.code.toLowerCase() === sub.departmentCode.toLowerCase()
      ) ?? null;
    const studentProg =
      programPool.find(
        (p) =>
          p.id === (studentProfile?.program_id || studentDept?.program_id)
      ) ?? null;
    const studentScale = resolveEffectiveGradingScale(studentProg);

    const targetProfileId = sub.studentProfileId || studentProfile?.id || "";
    const studentPublishedGrades = publishedGrades.filter(
      (g) =>
        (targetProfileId && g.studentProfileId === targetProfileId) ||
        (g.studentId &&
          g.studentId.trim().toLowerCase() === normalizedSubStudentId)
    );

    const itemPrereqs = new Map<string, ReturnType<typeof evaluatePrerequisites>>();
    let hasMissingPrereqs = false;
    for (const item of sub.items) {
      const normItemCode =
        normalizeCourseCode(item.courseCode) ||
        item.courseCode.trim().toUpperCase();
      const offering = activeOfferings.find(
        (c) =>
          (normalizeCourseCode(c.code) || c.code.trim().toUpperCase()) ===
          normItemCode
      );
      const catalogSubject = subjectByNormCode.get(normItemCode);
      const prereqList =
        offering?.prerequisites ?? catalogSubject?.prerequisites ?? [];
      const evalRes = evaluatePrerequisites(prereqList, studentPublishedGrades);
      itemPrereqs.set(normItemCode, evalRes);
      if (!evalRes.prereqMet) {
        hasMissingPrereqs = true;
      }
    }

    return {
      studentProfile,
      studentDept,
      studentProg,
      studentScale,
      itemPrereqs,
      hasMissingPrereqs,
    };
  };

  const handleApprove = (sub: AdvisingSubmissionRecord) => {
    if (isMaintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    const {
      studentProfile,
      studentDept,
      studentProg,
      hasMissingPrereqs,
    } = getSubmissionEvaluation(sub);

    if (hasMissingPrereqs) {
      setToast({
        open: true,
        tone: "danger",
        message: `Cannot approve ${sub.studentName}'s plan: unmet course prerequisites.`,
      });
      return;
    }

    const updated = advisingService.approveSubmission(
      sub.id,
      faculty.name,
      undefined,
      currentUser?.id
    );
    setSubmissions(updated);

    const billingModel = resolveEffectiveBillingModel(studentProg, studentDept);
    let syncedInvoice = false;
    if (billingModel === "per_credit") {
      const perCreditRate =
        studentDept?.per_credit_rate ?? studentProg?.per_credit_rate ?? 0;
      const baseTermFee =
        studentDept?.base_term_fee ?? studentProg?.base_term_fee ?? 0;
      const enrolledCredits = calculateSubmissionCredits(
        sub.items,
        activeOfferings
      );
      studentPaymentService.syncPerCreditInvoice({
        studentId: sub.studentId,
        studentProfileId: studentProfile?.id,
        studentName: sub.studentName,
        departmentName:
          studentDept?.name ||
          studentProfile?.department_name ||
          sub.departmentCode,
        departmentId: studentDept?.id || studentProfile?.department_id || undefined,
        semesterName: sub.semesterName,
        enrolledCredits,
        perCreditRate,
        baseTermFee,
      });
      syncedInvoice = true;
    }

    setToast({
      open: true,
      tone: "success",
      message: syncedInvoice
        ? `Approved course advising for ${sub.studentName} (${sub.studentId}) and synced per-credit invoice.`
        : `Approved course advising for ${sub.studentName} (${sub.studentId}).`,
    });
  };

  const handleRequestRevision = (sub: AdvisingSubmissionRecord) => {
    if (isMaintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    if (!revisionNote.trim()) return;
    const updated = advisingService.requestRevision(
      sub.id,
      revisionNote.trim(),
      faculty.name,
      currentUser?.id
    );
    setSubmissions(updated);
    setRevisionTargetId(null);
    setRevisionNote("");
    setToast({
      open: true,
      tone: "success",
      message: `Returned advising plan to ${sub.studentName} with revision note.`,
    });
  };

  return (
    <div className="w-full space-y-6 pb-14">
      <MotionSection>
        <PageHeader
          title="Course Advising Approvals"
          description={`Review student ${formatProgramDuration(
            adminService.getDepartmentSemesterCount(
              faculty.departmentId || faculty.departmentCode
            )
          )} course plans assigned to ${faculty.name}, verify credit caps & timetable clashes, and authorize enrollment.`}
        />
      </MotionSection>

      {isStrictlyClosed ? (
        <MotionSection delay={0.04}>
          <div className="rounded-[20px] bg-surface border border-line p-10">
            <EmptyState
              icon={<Lock className="w-6 h-6" />}
              title="Closed Credit Curriculum Active"
              description={`${faculty.departmentName} operates under a strictly Closed Credit (Fixed Curriculum) policy. Students are auto-enrolled in their prescribed term courses, so no manual advising approvals are required.`}
            />
          </div>
        </MotionSection>
      ) : (
        <>
          {/* KPI Strip */}
          <MotionSection delay={0.04}>
            <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
              <div className="p-4 rounded-[20px] bg-surface border border-line">
                <span className="text-xs text-fg-muted">Pending Advisor Review</span>
                <div className="text-2xl font-semibold text-warning tabular-nums mt-1">
                  {counts.pending}
                </div>
              </div>
              <div className="p-4 rounded-[20px] bg-surface border border-line">
                <span className="text-xs text-fg-muted">Approved &amp; Enrolled</span>
                <div className="text-2xl font-semibold text-success tabular-nums mt-1">
                  {counts.approved}
                </div>
              </div>
              <div className="p-4 rounded-[20px] bg-surface border border-line">
                <span className="text-xs text-fg-muted">Returned for Revision</span>
                <div className="text-2xl font-semibold text-danger tabular-nums mt-1">
                  {counts.revision}
                </div>
              </div>
              <div className="p-4 rounded-[20px] bg-surface border border-line">
                <span className="text-xs text-fg-muted">Total Advisee Plans</span>
                <div className="text-2xl font-semibold text-fg tabular-nums mt-1">
                  {counts.total}
                </div>
              </div>
            </div>
          </MotionSection>

          {/* Filter & Search Toolbar */}
          <div className="p-4 rounded-[20px] bg-surface border border-line flex flex-col sm:flex-row sm:items-center justify-between gap-3">
            <div className="relative flex-1 min-w-0">
              <Search className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
              <input
                type="text"
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Search by student name, ID, or course code..."
                className="w-full min-h-[44px] pl-10 pr-9 rounded-xl bg-surface-2 border border-line text-xs sm:text-sm text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
              />
              {searchQuery && (
                <button
                  type="button"
                  onClick={() => setSearchQuery("")}
                  aria-label="Clear search"
                  className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1 text-fg-muted hover:text-fg cursor-pointer"
                >
                  <X className="w-3.5 h-3.5" />
                </button>
              )}
            </div>

            <Tabs
              tabs={[
                { id: "all", label: "All Plans" },
                { id: "submitted", label: `Pending (${counts.pending})` },
                { id: "approved", label: `Approved (${counts.approved})` },
                { id: "revision_requested", label: `Revision (${counts.revision})` },
              ]}
              value={filter}
              onChange={(v) => setFilter(v as typeof filter)}
              layoutId="teacher-advising-filter-tabs"
              size="sm"
              ariaLabel="Filter advising plans"
            />
          </div>

          {/* Submissions List */}
          {filtered.length === 0 ? (
            <div className="rounded-[20px] bg-surface border border-line p-10">
              <EmptyState
                icon={<BookOpen className="w-6 h-6" />}
                title="No advising plans matched"
                description="Adjust your filter or wait for students in Open/Hybrid credit departments to submit their course advising plans."
              />
            </div>
          ) : (
            <div className="space-y-4">
              {filtered.map((sub) => {
                const totalCredits = calculateSubmissionCredits(sub.items, activeOfferings);
                const clashes = detectScheduleClashes(sub.items, activeOfferings);
                const isOverCap = totalCredits > sub.maxCredits;
                const isEditingRevision = revisionTargetId === sub.id;
                const deptLockedSet = lockedCourseCodesByDept.get(
                  sub.departmentCode.toUpperCase()
                );
                const { studentScale, itemPrereqs, hasMissingPrereqs } =
                  getSubmissionEvaluation(sub);

                return (
                  <div
                    key={sub.id}
                    className="rounded-[20px] bg-surface border border-line p-5 space-y-4"
                  >
                    {/* Header Row */}
                    <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 pb-3 border-b border-line">
                      <div className="space-y-1">
                        <div className="flex items-center gap-2 flex-wrap">
                          <h3 className="text-base font-semibold text-fg">
                            {sub.studentName}
                          </h3>
                          <span className="font-mono text-xs font-semibold text-brand bg-brand-soft px-2 py-0.5 rounded border border-brand/25">
                            {sub.studentId}
                          </span>
                          {sub.status === "approved" && (
                            <Badge variant="success">Approved &amp; Enrolled</Badge>
                          )}
                          {sub.status === "submitted" && (
                            <Badge variant="warning">Pending Review</Badge>
                          )}
                          {sub.status === "revision_requested" && (
                            <Badge variant="danger">Revision Requested</Badge>
                          )}
                        </div>
                        <p className="text-xs text-fg-muted">
                          {sub.departmentCode} • {formatYearSemester(sub.semesterName)} •{" "}
                          {studentScale === "gpa_5" ? "GPA" : "CGPA"}{" "}
                          <strong className="text-fg font-mono">{sub.cgpa.toFixed(2)}</strong> (Max{" "}
                          {sub.maxCredits.toFixed(1)} Cr)
                        </p>
                      </div>

                      <div className="flex items-center gap-2 text-xs shrink-0 flex-wrap">
                        <span
                          className={`px-2.5 py-1 rounded-lg font-mono font-semibold border tabular-nums ${
                            isOverCap
                              ? "bg-danger-light text-danger border-danger/30"
                              : "bg-surface-2 text-fg border-line"
                          }`}
                        >
                          {totalCredits.toFixed(1)} / {sub.maxCredits.toFixed(1)} Cr
                        </span>
                        {hasMissingPrereqs && (
                          <Badge variant="danger">
                            <AlertTriangle className="w-3 h-3" />
                            <span>Unmet Prereq</span>
                          </Badge>
                        )}
                        {clashes.length > 0 ? (
                          <Badge variant="danger">
                            <AlertTriangle className="w-3 h-3" />
                            <span>{clashes.length} Clash</span>
                          </Badge>
                        ) : (
                          <Badge variant="success">No Clashes</Badge>
                        )}
                      </div>
                    </div>

                    {/* Course Chips */}
                    <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-2.5">
                      {sub.items.map((item) => {
                        const normItemCode =
                          normalizeCourseCode(item.courseCode) ||
                          item.courseCode.trim().toUpperCase();
                        const course = activeOfferings.find(
                          (c) =>
                            (normalizeCourseCode(c.code) ||
                              c.code.trim().toUpperCase()) === normItemCode
                        );
                        const section = course?.sections.find((s) => s.id === item.sectionId);
                        const isLockedCourse = deptLockedSet
                          ? deptLockedSet.has(normItemCode)
                          : (subjectModeMap.get(normItemCode) ??
                              course?.creditMode ??
                              "open") === "closed";
                        const prereqEval = itemPrereqs.get(normItemCode);

                        return (
                          <div
                            key={item.courseCode}
                            className="p-3 rounded-xl bg-surface-2 border border-line text-xs space-y-1.5"
                          >
                            <div className="flex items-center justify-between gap-2">
                              <div className="flex items-center gap-1.5 min-w-0 flex-wrap">
                                <span className="font-mono font-semibold text-brand">
                                  {item.courseCode}
                                </span>
                                {isLockedCourse ? (
                                  <Badge variant="neutral">
                                    <Lock className="w-2.5 h-2.5" />
                                    <span>Locked</span>
                                  </Badge>
                                ) : (
                                  <Badge variant="brand">Open</Badge>
                                )}
                                {prereqEval && !prereqEval.prereqMet && (
                                  <Badge variant="danger">
                                    Missing: {prereqEval.missingPrerequisites.join(", ")}
                                  </Badge>
                                )}
                              </div>
                              <span className="font-mono text-fg-muted tabular-nums shrink-0">
                                {(
                                  typeof course?.credits === "number" &&
                                  Number.isFinite(course.credits) &&
                                  course.credits >= 0
                                    ? course.credits
                                    : studentScale === "gpa_5"
                                    ? 0
                                    : 3
                                ).toFixed(1)}{" "}
                                Cr
                              </span>
                            </div>
                            <div className="font-semibold text-fg truncate">
                              {course?.title || item.courseCode}
                            </div>
                            <div className="text-xs text-fg-muted truncate">
                              {section
                                ? `${section.sectionName} • ${section.days.join(", ")} ${section.timeSlot}`
                                : "Section A"}
                            </div>
                          </div>
                        );
                      })}
                    </div>

                    {/* Advisor Note (if present) */}
                    {sub.advisorNote && (
                      <div className="p-3 rounded-xl bg-canvas border border-line text-xs text-fg-muted">
                        <strong className="text-fg">Advisor Note:</strong> {sub.advisorNote}
                      </div>
                    )}

                    {/* Revision Note Composer */}
                    <Collapse open={isEditingRevision} suppressStackMargin spacingClassName="pt-3">
                      <div className="p-3.5 rounded-xl bg-danger-light/60 border border-danger/30 space-y-2.5">
                        <label className="text-xs font-semibold text-danger block">
                          Reason / Instruction for Student Revision *
                        </label>
                        <textarea
                          rows={2}
                          value={revisionNote}
                          onChange={(e) => setRevisionNote(e.target.value)}
                          placeholder="e.g. Please swap CSE-4215 to Section B to balance your afternoon lab load."
                          className="w-full rounded-xl bg-surface border border-line focus:border-danger focus:ring-2 focus:ring-danger/15 focus:outline-none p-2.5 text-xs text-fg resize-none"
                        />
                        <div className="flex justify-end gap-2">
                          <Button
                            type="button"
                            variant="secondary"
                            size="sm"
                            onClick={() => {
                              setRevisionTargetId(null);
                              setRevisionNote("");
                            }}
                          >
                            Cancel
                          </Button>
                          <Button
                            type="button"
                            variant="danger"
                            size="sm"
                            disabled={!revisionNote.trim() || isMaintenanceLocked}
                            onClick={() => handleRequestRevision(sub)}
                          >
                            Send Revision Request
                          </Button>
                        </div>
                      </div>
                    </Collapse>

                    {/* Action Footer */}
                    {sub.status !== "approved" && !isEditingRevision && (
                      <div className="flex flex-wrap items-center justify-between gap-2 pt-2 border-t border-line">
                        <span className="text-xs text-fg-muted inline-flex items-center gap-1">
                          <Clock className="w-3.5 h-3.5" />
                          Submitted {new Date(sub.submittedAt).toLocaleDateString()}
                        </span>
                        <div className="flex items-center gap-2">
                          <Button
                            type="button"
                            variant="secondary"
                            size="sm"
                            disabled={isMaintenanceLocked}
                            onClick={() => {
                              if (isMaintenanceLocked) {
                                setToast({
                                  open: true,
                                  tone: "danger",
                                  message: maintenanceReason,
                                });
                                return;
                              }
                              setRevisionTargetId(sub.id);
                              setRevisionNote("");
                            }}
                            leftIcon={<RotateCcw className="w-3.5 h-3.5" />}
                            className="min-h-[44px]"
                          >
                            Return for Revision
                          </Button>
                          <Button
                            type="button"
                            variant="primary"
                            size="sm"
                            disabled={
                              clashes.length > 0 ||
                              isOverCap ||
                              hasMissingPrereqs ||
                              isMaintenanceLocked
                            }
                            onClick={() => handleApprove(sub)}
                            leftIcon={<CheckCircle2 className="w-3.5 h-3.5" />}
                            className="min-h-[44px]"
                          >
                            Approve &amp; Enroll
                          </Button>
                        </div>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          )}
        </>
      )}

      <Toast
        open={toast.open}
        tone={toast.tone || "success"}
        message={toast.message}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />
    </div>
  );
}
