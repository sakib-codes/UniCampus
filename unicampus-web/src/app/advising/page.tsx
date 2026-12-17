"use client";

import { useState, useEffect, useMemo } from "react";
import Link from "next/link";
import { AlertCircle, ArrowRight, Search, X, BookOpen, Lock } from "lucide-react";
import { Badge, Collapse, MotionSection, Toast } from "@/components/ui";
import { AdvisingHeader } from "@/components/advising/AdvisingHeader";
import { CourseOfferingCard } from "@/components/advising/CourseOfferingCard";
import { SelectedCoursesBasket } from "@/components/advising/SelectedCoursesBasket";
import { AdvisingConfirmModal } from "@/components/advising/AdvisingConfirmModal";
import { AdvisingSlipModal } from "@/components/advising/AdvisingSlipModal";
import { FixedCurriculumView } from "@/components/advising/FixedCurriculumView";
import {
  buildLiveAdvisingOfferings,
  detectScheduleClashes,
  type AdvisingCourse,
  type SelectedRegistrationItem,
} from "@/components/advising/advisingData";
import { advisingService } from "@/lib/services/advisingService";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import {
  evaluateStudentGradesByScale,
  filterStudentPublishedGrades,
} from "@/components/progress/progressHelpers";
import { supabaseSyncBridge, type SyncStudentGradeRow } from "@/lib/supabase/syncBridge";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import {
  BUILT_IN_ACADEMIC_PROGRAMS,
} from "@/lib/academicPrograms";
import {
  isSchoolOrCollegeTier,
  resolveProgramTerminology,
} from "@/lib/programTerminology";
import { useAdminAuth } from "@/context/AdminAuthContext";

const STORAGE_KEY = "unicampus:course-advising";

export default function AdvisingPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [catalogTick, setCatalogTick] = useState(0);
  const [studentGrades, setStudentGrades] = useState<SyncStudentGradeRow[]>([]);

  const hasAcademicHold = Boolean(currentUser?.academic_hold);
  const hasFinancialHold = Boolean(currentUser?.financial_hold);
  const hasAnyHold = hasAcademicHold || hasFinancialHold;
  const holdReason = currentUser?.hold_reason ?? null;

  useEffect(() => {
    void Promise.all([
      adminService.hydrateFromSupabase(),
      bdEducationService.hydrateFromSupabase(),
    ]).then(() => setCatalogTick((t) => t + 1));
    const bump = () => setCatalogTick((t) => t + 1);
    window.addEventListener("unicampus:departments-updated", bump);
    window.addEventListener("unicampus:routines-updated", bump);
    window.addEventListener("unicampus:advising-updated", bump);
    window.addEventListener("unicampus:grades-updated", bump);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    window.addEventListener("storage", bump);
    return () => {
      window.removeEventListener("unicampus:departments-updated", bump);
      window.removeEventListener("unicampus:routines-updated", bump);
      window.removeEventListener("unicampus:advising-updated", bump);
      window.removeEventListener("unicampus:grades-updated", bump);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
      window.removeEventListener("storage", bump);
    };
  }, []);

  useEffect(() => {
    const studentId = currentUser?.student_id || undefined;
    const profileId = currentUser?.id;
    if (!profileId && !studentId) return;
    let cancelled = false;
    const loadGrades = async () => {
      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        const rows = await supabaseSyncBridge.fetchStudentGrades({
          studentProfileId: profileId,
          studentId,
        });
        if (!cancelled) setStudentGrades(rows);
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
                (studentId && g.studentId === studentId) ||
                (profileId && g.studentProfileId === profileId)
            );
          }
        }
      } catch {
        // ignore storage errors
      }
      if (!cancelled) setStudentGrades(matching);
    };
    void loadGrades();
    return () => {
      cancelled = true;
    };
  }, [catalogTick, currentUser?.id, currentUser?.student_id, isDemoMode]);

  const catalogData = useMemo(() => {
    void catalogTick;
    const departments = adminService.getDepartments();
    const programs = adminService.getPrograms();
    const subjects = adminService.getSubjects();
    const routines = adminService.getRoutines();
    const semesters = adminService.getSemesters();
    const student = resolveStudentIdentity(
      currentUser,
      isDemoMode,
      departments,
      programs,
      subjects
    );

    const department =
      departments.find(
        (d) =>
          d.id === student.departmentId ||
          d.code.toLowerCase() === student.departmentCode.toLowerCase()
      ) ?? null;

    const programPool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;
    const program =
      programPool.find(
        (p) => p.id === student.programId || p.slug === student.programSlug
      ) ?? programPool[0] ?? null;

    const effectiveAdvisingState = student.effectiveAdvisingState;

    const perCreditRate =
      department?.per_credit_rate ?? program?.per_credit_rate ?? 0;
    const baseTermFee =
      department?.base_term_fee ?? program?.base_term_fee ?? 0;

    const terminology = resolveProgramTerminology(program);
    const isSchoolOrCollege = isSchoolOrCollegeTier(student.programTier);

    const liveExamTerms = bdEducationService.getExamTerms();
    const publishedGrades = filterStudentPublishedGrades(
      studentGrades,
      liveExamTerms
    );

    const offerings: AdvisingCourse[] = buildLiveAdvisingOfferings({
      subjects,
      routines,
      departments,
      semesters,
      departmentId: student.departmentId,
      departmentCode: student.departmentCode,
      semesterName: student.semester,
      effectiveMode: effectiveAdvisingState.effectiveMode,
      lockedCourseCodes: effectiveAdvisingState.lockedCourseCodes,
      approvedSubmissions: advisingService.getSubmissions(),
      studentGrades: publishedGrades,
    });

    const advisorProfile =
      adminService
        .getProfiles()
        .find(
          (p) =>
            (department?.head_teacher_id && p.id === department.head_teacher_id) ||
            (p.role === "teacher" &&
              p.full_name.trim().toLowerCase() === student.advisorName.trim().toLowerCase())
        ) ?? null;
    const resolvedAdvisorOffice =
      advisorProfile?.office_room || student.advisorOffice;
    const resolvedAdvisorHours =
      advisorProfile?.office_hours || student.advisorHours;

    let computedLiveCgpa: number | null = student.cgpa;
    if (publishedGrades.length > 0) {
      const evalRes = evaluateStudentGradesByScale(
        publishedGrades,
        subjects,
        student.gradingScale,
        {
          fallbackSemesterName: student.semester,
          examTerms: liveExamTerms,
        }
      );
      computedLiveCgpa = evalRes.evaluatedCount > 0 ? evalRes.finalGpa : null;
    } else {
      computedLiveCgpa = null;
    }

    return {
      student,
      program,
      department,
      effectiveAdvisingState,
      perCreditRate,
      baseTermFee,
      terminology,
      isSchoolOrCollege,
      resolvedAdvisorOffice,
      resolvedAdvisorHours,
      computedLiveCgpa,
      activeOfferings: offerings,
    };
  }, [catalogTick, currentUser, isDemoMode, studentGrades]);

  const {
    student,
    effectiveAdvisingState,
    perCreditRate,
    baseTermFee,
    terminology,
    isSchoolOrCollege,
    resolvedAdvisorOffice,
    resolvedAdvisorHours,
    computedLiveCgpa,
    activeOfferings,
  } = catalogData;

  const [selectedItems, setSelectedItems] = useState<SelectedRegistrationItem[]>(() => []);
  const [status, setStatus] = useState<"draft" | "submitted" | "approved">("draft");
  const [advisorNote, setAdvisorNote] = useState<string | null>(null);
  const [searchQuery, setSearchQuery] = useState("");
  const [categoryFilter, setCategoryFilter] = useState<string>("all");

  const [confirmOpen, setConfirmOpen] = useState(false);
  const [slipOpen, setSlipOpen] = useState(false);
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone?: "success" | "danger" | "warning";
  }>({
    open: false,
    message: "",
    tone: "success",
  });

  // Hydrate stored registration plan and listen to advisor approval/revision updates
  useEffect(() => {
    void advisingService.hydrateFromSupabase();
    const hydrate = () => {
      const synced = advisingService.getStudentSubmission(student.studentId);
      if (synced) {
        queueMicrotask(() => {
          setSelectedItems(synced.items);
          setStatus(synced.status === "revision_requested" ? "draft" : synced.status);
          setAdvisorNote(synced.advisorNote || null);
        });
        return;
      }
      if (!isDemoMode) return;
      try {
        const stored = localStorage.getItem(STORAGE_KEY);
        if (stored) {
          const parsed = JSON.parse(stored);
          queueMicrotask(() => {
            if (Array.isArray(parsed.items)) setSelectedItems(parsed.items);
            if (parsed.status) setStatus(parsed.status);
          });
        }
      } catch {
        // Fallback to initial
      }
    };
    hydrate();
    window.addEventListener("unicampus:advising-updated", hydrate);
    return () => window.removeEventListener("unicampus:advising-updated", hydrate);
  }, [student.studentId, isDemoMode]);

  // In Hybrid mode, ensure all locked (closed) courses are always auto-populated in the basket
  const effectiveSelectedItems = useMemo(() => {
    if (effectiveAdvisingState.effectiveMode !== "hybrid") {
      return selectedItems;
    }
    const existingCodes = new Set(selectedItems.map((i) => i.courseCode));
    const missingLocked: SelectedRegistrationItem[] = activeOfferings
      .filter((c) => c.isLocked && !existingCodes.has(c.code))
      .map((c) => ({
        courseCode: c.code,
        sectionId: c.sections[0]?.id || `${c.code.toLowerCase()}-sec-a`,
        addedAt: new Date().toISOString(),
      }));
    if (missingLocked.length === 0) return selectedItems;
    return [...missingLocked, ...selectedItems];
  }, [effectiveAdvisingState.effectiveMode, activeOfferings, selectedItems]);

  // Fixed curriculum slip items (used when advisingEnabled === false)
  const fixedSlipItems = useMemo<SelectedRegistrationItem[]>(() => {
    return activeOfferings.map((c) => ({
      courseCode: c.code,
      sectionId: c.sections[0]?.id || `${c.code.toLowerCase()}-sec-a`,
      addedAt: new Date().toISOString(),
    }));
  }, [activeOfferings]);

  // Sync back to storage & shared advisor queue on changes
  const saveState = (
    items: SelectedRegistrationItem[],
    newStatus: "draft" | "submitted" | "approved"
  ) => {
    advisingService.upsertStudentPlan(items, newStatus, {
      studentProfileId: student.id,
      studentId: student.studentId,
      studentName: student.name,
      departmentId: student.departmentId,
      departmentCode: student.departmentCode,
      semesterName: student.semester,
      cgpa: computedLiveCgpa ?? 0,
      programId: student.programId,
      gradingScale: student.gradingScale,
      maxCredits: effectiveAdvisingState.maxCredits,
      honorMaxCredits: effectiveAdvisingState.honorMaxCredits,
    });
  };

  // Clash calculation
  const clashes = useMemo(() => {
    return detectScheduleClashes(effectiveSelectedItems, activeOfferings);
  }, [activeOfferings, effectiveSelectedItems]);

  // Course filtering
  const filteredCourses = useMemo(() => {
    return activeOfferings.filter((course) => {
      if (categoryFilter !== "all" && course.category !== categoryFilter) {
        return false;
      }

      if (!searchQuery.trim()) return true;
      const q = searchQuery.toLowerCase();
      const codeMatch = course.code.toLowerCase().includes(q);
      const titleMatch = course.title.toLowerCase().includes(q);
      const instructorMatch = course.sections.some((s) =>
        s.instructor.toLowerCase().includes(q)
      );

      return codeMatch || titleMatch || instructorMatch;
    });
  }, [activeOfferings, searchQuery, categoryFilter]);

  const isCourseLocked = (courseCode: string): boolean => {
    const course = activeOfferings.find((c) => c.code === courseCode);
    return Boolean(course?.isLocked);
  };

  // Handlers
  const notifyHoldBlocked = () => {
    setToast({
      open: true,
      tone: "danger",
      message:
        holdReason ||
        "Course advising is blocked while an academic or financial hold is active on your account.",
    });
  };

  const notifyMaintenanceBlocked = () => {
    setToast({
      open: true,
      tone: "danger",
      message: maintenanceReason,
    });
  };

  const handleToggleAdd = (courseCode: string, defaultSectionId: string) => {
    if (isMaintenanceLocked) {
      notifyMaintenanceBlocked();
      return;
    }
    if (hasAnyHold) {
      notifyHoldBlocked();
      return;
    }
    if (status !== "draft") return;
    if (isCourseLocked(courseCode)) {
      setToast({
        open: true,
        tone: "warning",
        message: `${courseCode} is a locked fixed-curriculum course and cannot be dropped.`,
      });
      return;
    }

    const targetCourse = activeOfferings.find((c) => c.code === courseCode);
    const alreadyInBasket = effectiveSelectedItems.some(
      (item) => item.courseCode === courseCode
    );
    if (!alreadyInBasket && targetCourse && !targetCourse.prereqMet) {
      setToast({
        open: true,
        tone: "warning",
        message: `Cannot add ${courseCode}: prerequisite (${targetCourse.prerequisites.join(", ") || "required course"}) has not been cleared.`,
      });
      return;
    }

    setSelectedItems(() => {
      const base = effectiveSelectedItems;
      const exists = base.some((item) => item.courseCode === courseCode);
      let updated: SelectedRegistrationItem[];
      if (exists) {
        updated = base.filter((item) => item.courseCode !== courseCode);
        setToast({
          open: true,
          tone: "success",
          message: `Removed ${courseCode} from registration basket.`,
        });
      } else {
        updated = [
          ...base,
          { courseCode, sectionId: defaultSectionId, addedAt: new Date().toISOString() },
        ];
        setToast({
          open: true,
          tone: "success",
          message: `Added ${courseCode} to registration basket.`,
        });
      }
      saveState(updated, status);
      return updated;
    });
  };

  const handleSelectSection = (courseCode: string, sectionId: string) => {
    if (isMaintenanceLocked) {
      notifyMaintenanceBlocked();
      return;
    }
    if (hasAnyHold) {
      notifyHoldBlocked();
      return;
    }
    if (status !== "draft") return;

    const targetCourse = activeOfferings.find((c) => c.code === courseCode);
    if (targetCourse && !targetCourse.prereqMet) {
      setToast({
        open: true,
        tone: "warning",
        message: `Cannot select ${courseCode}: prerequisite (${targetCourse.prerequisites.join(", ") || "required course"}) has not been cleared.`,
      });
      return;
    }

    setSelectedItems(() => {
      const base = effectiveSelectedItems;
      const exists = base.some((item) => item.courseCode === courseCode);
      let updated: SelectedRegistrationItem[];
      if (exists) {
        updated = base.map((item) =>
          item.courseCode === courseCode ? { ...item, sectionId } : item
        );
      } else {
        updated = [
          ...base,
          { courseCode, sectionId, addedAt: new Date().toISOString() },
        ];
      }
      saveState(updated, status);
      return updated;
    });
  };

  const handleRemoveItem = (courseCode: string) => {
    if (isMaintenanceLocked) {
      notifyMaintenanceBlocked();
      return;
    }
    if (hasAnyHold) {
      notifyHoldBlocked();
      return;
    }
    if (status !== "draft") return;
    if (isCourseLocked(courseCode)) {
      setToast({
        open: true,
        tone: "warning",
        message: `${courseCode} is locked by your fixed curriculum and cannot be removed.`,
      });
      return;
    }
    setSelectedItems(() => {
      const updated = effectiveSelectedItems.filter(
        (item) => item.courseCode !== courseCode
      );
      saveState(updated, status);
      return updated;
    });
    setToast({
      open: true,
      tone: "success",
      message: `Removed ${courseCode} from basket.`,
    });
  };

  const handleSubmitPlan = () => {
    if (isMaintenanceLocked) {
      notifyMaintenanceBlocked();
      return;
    }
    if (hasAnyHold) {
      notifyHoldBlocked();
      return;
    }
    setStatus("submitted");
    setSelectedItems(effectiveSelectedItems);
    saveState(effectiveSelectedItems, "submitted");
    setToast({
      open: true,
      tone: "success",
      message: `Registration plan submitted to ${student.advisorName} for authorization.`,
    });
  };

  const handleWithdrawPlan = () => {
    if (isMaintenanceLocked) {
      notifyMaintenanceBlocked();
      return;
    }
    if (hasAnyHold) {
      notifyHoldBlocked();
      return;
    }
    setStatus("draft");
    saveState(effectiveSelectedItems, "draft");
    setToast({
      open: true,
      tone: "success",
      message: "Registration plan unlocked. You can now modify courses and sections.",
    });
  };

  const categories = useMemo(
    () => [
      { id: "all", label: "All Eligible", count: activeOfferings.length },
      {
        id: "Core Requirement",
        label: "Core Requirements",
        count: activeOfferings.filter((c) => c.category === "Core Requirement").length,
      },
      {
        id: "Major Elective",
        label: "Major Electives",
        count: activeOfferings.filter((c) => c.category === "Major Elective").length,
      },
      {
        id: "Open Elective",
        label: "Open Electives",
        count: activeOfferings.filter((c) => c.category === "Open Elective").length,
      },
    ],
    [activeOfferings]
  );

  const holdBanner = (
    <Collapse open={hasAnyHold} suppressStackMargin spacingClassName="pb-2">
      <div className="p-4 sm:p-5 rounded-2xl bg-danger-light border border-danger/30 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div className="flex items-start gap-3 min-w-0">
          <AlertCircle className="w-5 h-5 text-danger shrink-0 mt-0.5" />
          <div className="space-y-1 min-w-0">
            <div className="flex items-center gap-2 flex-wrap">
              <Badge variant="danger">
                {hasAcademicHold && hasFinancialHold
                  ? "Academic & Financial Hold"
                  : hasAcademicHold
                  ? "Academic Hold"
                  : "Financial Hold"}
              </Badge>
              <span className="text-xs font-semibold text-fg">
                Course Advising &amp; Registration Blocked
              </span>
            </div>
            <p className="text-xs text-fg-muted">
              {holdReason ||
                "Your account currently has an active institutional hold. Adding, dropping, or submitting advising plans is disabled until the hold is resolved."}
            </p>
          </div>
        </div>
        {hasFinancialHold && (
          <Link
            href="/payments"
            className="inline-flex items-center gap-1.5 min-h-[44px] px-3.5 rounded-xl bg-surface border border-danger/30 text-xs font-semibold text-danger hover:bg-surface-2 transition-colors shrink-0"
          >
            <span>Resolve Dues</span>
            <ArrowRight className="w-3.5 h-3.5" />
          </Link>
        )}
      </div>
    </Collapse>
  );

  // Closed Credit Mode → Read-only Fixed Curriculum Studio
  if (!effectiveAdvisingState.advisingEnabled) {
    return (
      <div className="w-full space-y-4">
        {holdBanner}
        <FixedCurriculumView
          courses={activeOfferings}
          studentName={student.name}
          studentId={student.studentId}
          departmentName={student.departmentName}
          departmentCode={student.departmentCode}
          semesterName={student.semester}
          programName={student.programName}
          sectionName={student.sectionName}
          isSchoolOrCollege={isSchoolOrCollege}
          terminology={terminology}
          advisorName={student.advisorName}
          onOpenSlip={() => setSlipOpen(true)}
        />

        <AdvisingSlipModal
          open={slipOpen}
          onClose={() => setSlipOpen(false)}
          selectedItems={fixedSlipItems}
          offerings={activeOfferings}
          status="approved"
          studentName={student.name}
          studentId={student.studentId}
          departmentCode={student.departmentCode}
          batch={student.batch}
          advisorName={student.advisorName}
        />
      </div>
    );
  }

  return (
    <div className="w-full space-y-6 pb-16">
      {holdBanner}

      {/* 1. Advising Page Header */}
      <MotionSection>
        <AdvisingHeader
          status={status}
          semesterName={student.semester}
          batchLabel={student.batch}
          advisorName={student.advisorName}
          advisorOffice={resolvedAdvisorOffice}
          advisorHours={resolvedAdvisorHours}
          cgpa={computedLiveCgpa}
          gradingScale={student.gradingScale}
          minCredits={effectiveAdvisingState.minCredits}
          maxCredits={effectiveAdvisingState.maxCredits}
          honorMaxCredits={effectiveAdvisingState.honorMaxCredits}
        />
      </MotionSection>

      {/* Hybrid Credit Info Strip */}
      {effectiveAdvisingState.effectiveMode === "hybrid" && (
        <MotionSection delay={0.04}>
          <div className="p-3.5 rounded-2xl bg-brand-soft/60 border border-brand/25 text-xs flex items-start gap-3">
            <Lock className="w-4 h-4 text-brand shrink-0 mt-0.5" />
            <div className="space-y-0.5">
              <div className="flex items-center gap-2 flex-wrap">
                <strong className="text-fg">Hybrid Credit Mode Active</strong>
                <Badge variant="brand">
                  {effectiveAdvisingState.lockedCourseCodes.length} Locked Core
                </Badge>
                <Badge variant="success">
                  {effectiveAdvisingState.advisableCourseCodes.length} Open Electives
                </Badge>
              </div>
              <p className="text-fg-muted">
                Fixed core courses are pre-loaded and locked in your registration basket.
                Choose your open-credit electives within your{" "}
                <strong className="text-fg tabular-nums">
                  {effectiveAdvisingState.minCredits}–{effectiveAdvisingState.maxCredits} Cr
                </strong>{" "}
                bounds.
              </p>
            </div>
          </div>
        </MotionSection>
      )}

      {advisorNote && (
        <div
          className={`p-4 rounded-2xl border text-xs flex items-start justify-between gap-3 ${
            status === "approved"
              ? "bg-success-light border-success/30 text-fg"
              : "bg-warning-light border-warning/30 text-fg"
          }`}
        >
          <div>
            <strong className={status === "approved" ? "text-success" : "text-warning"}>
              {status === "approved" ? "Advisor Approval Note: " : "Advisor Revision Request: "}
            </strong>
            <span>{advisorNote}</span>
          </div>
        </div>
      )}

      {/* 2. Main 2-Column Advising Studio */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        {/* Left Column: Offerings Catalog */}
        <div className="lg:col-span-8 space-y-4">
          {/* Filter & Search Bar */}
          <section className="p-4 rounded-[20px] bg-surface border border-line flex flex-col sm:flex-row items-stretch sm:items-center justify-between gap-3">
            {/* Search Input */}
            <div className="relative flex-1 min-w-0">
              <Search
                className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
                aria-hidden="true"
              />
              <input
                type="text"
                aria-label="Search courses by code, title, or instructor"
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Search by course code, title, or instructor..."
                className="w-full min-h-[44px] pl-10 pr-10 rounded-xl bg-surface-2 border border-line text-xs sm:text-sm text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
              />
              {searchQuery && (
                <button
                  type="button"
                  aria-label="Clear search"
                  onClick={() => setSearchQuery("")}
                  className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1 text-fg-muted hover:text-fg rounded-md cursor-pointer"
                >
                  <X className="w-3.5 h-3.5" />
                </button>
              )}
            </div>

            {/* Category Segmented Tabs */}
            <div className="flex items-center overflow-x-auto p-1 rounded-xl bg-surface-2 border border-line gap-1 shrink-0 [scrollbar-width:none]">
              {categories.map((cat) => {
                const isActive = categoryFilter === cat.id;
                return (
                  <button
                    key={cat.id}
                    type="button"
                    onClick={() => setCategoryFilter(cat.id)}
                    className={`min-h-[36px] px-3 py-1.5 rounded-lg text-xs font-medium tracking-tight transition-colors shrink-0 cursor-pointer flex items-center gap-1.5 ${
                      isActive
                        ? "bg-surface text-fg font-semibold border border-line/80 shadow-2xs"
                        : "text-fg-muted hover:text-fg"
                    }`}
                  >
                    <span>{cat.label}</span>
                    <span
                      className={`text-[12px] leading-none px-1.5 py-0.5 rounded-full tabular-nums ${
                        isActive
                          ? "bg-brand-soft text-brand font-semibold"
                          : "bg-surface text-fg-muted"
                      }`}
                    >
                      {cat.count}
                    </span>
                  </button>
                );
              })}
            </div>
          </section>

          {/* Offerings List */}
          <div className="space-y-4">
            {filteredCourses.length === 0 ? (
              <div className="p-12 text-center rounded-[20px] bg-surface border border-line text-fg-muted space-y-2">
                <BookOpen className="w-8 h-8 text-fg-subtle mx-auto mb-2" />
                <h4 className="font-semibold text-sm text-fg">No matching courses found</h4>
                <p className="text-xs">Try adjusting your search keywords or active category filter.</p>
              </div>
            ) : (
              filteredCourses.map((course) => {
                const selectedItem = effectiveSelectedItems.find(
                  (i) => i.courseCode === course.code
                );
                const isSelected = Boolean(selectedItem);

                return (
                  <CourseOfferingCard
                    key={course.code}
                    course={course}
                    isSelected={isSelected}
                    selectedSectionId={selectedItem?.sectionId}
                    onSelectSection={handleSelectSection}
                    onToggleAdd={handleToggleAdd}
                    disabled={status !== "draft" || hasAnyHold || isMaintenanceLocked}
                  />
                );
              })
            )}
          </div>
        </div>

        {/* Right Column: Selected Courses Basket Rail */}
        <div className="lg:col-span-4">
          <SelectedCoursesBasket
            selectedItems={effectiveSelectedItems}
            offerings={activeOfferings}
            clashes={clashes}
            status={status}
            hasHold={hasAnyHold || isMaintenanceLocked}
            cgpa={computedLiveCgpa}
            gradingScale={student.gradingScale}
            minCredits={effectiveAdvisingState.minCredits}
            maxCredits={effectiveAdvisingState.maxCredits}
            honorMaxCredits={effectiveAdvisingState.honorMaxCredits}
            effectiveMode={effectiveAdvisingState.effectiveMode}
            billingModel={student.billingModel}
            perCreditRate={perCreditRate}
            baseTermFee={baseTermFee}
            onRemoveItem={handleRemoveItem}
            onSubmit={() => {
              if (isMaintenanceLocked) {
                notifyMaintenanceBlocked();
                return;
              }
              if (hasAnyHold) {
                notifyHoldBlocked();
                return;
              }
              setConfirmOpen(true);
            }}
            onWithdraw={handleWithdrawPlan}
            onOpenSlip={() => setSlipOpen(true)}
          />
        </div>
      </div>

      {/* Confirmation Modal */}
      <AdvisingConfirmModal
        open={confirmOpen}
        onClose={() => setConfirmOpen(false)}
        onConfirm={handleSubmitPlan}
        selectedItems={effectiveSelectedItems}
        offerings={activeOfferings}
      />

      {/* Official Printable Advising Slip Modal */}
      <AdvisingSlipModal
        open={slipOpen}
        onClose={() => setSlipOpen(false)}
        selectedItems={effectiveSelectedItems}
        offerings={activeOfferings}
        status={status}
        studentName={student.name}
        studentId={student.studentId}
        departmentCode={student.departmentCode}
        batch={student.batch}
        advisorName={student.advisorName}
      />

      {/* Toast Notification */}
      <Toast
        open={toast.open}
        message={toast.message}
        tone={toast.tone}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />
    </div>
  );
}
