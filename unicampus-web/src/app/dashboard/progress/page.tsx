"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import Link from "next/link";
import { AlertCircle, ArrowRight, Download, Lock, Sliders } from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { formatYearSemester, getSemesterIndex } from "@/lib/canonicalCampus";
import { getGradeScaleLegend } from "@/lib/gradingEngine";
import {
  isSchoolOrCollegeTier,
  resolveProgramTerminology,
} from "@/lib/programTerminology";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import {
  supabaseSyncBridge,
  type SyncStudentGradeRow,
} from "@/lib/supabase/syncBridge";
import { Badge, Button, Collapse, Toast } from "@/components/ui";
import {
  courseDatabase,
  initialSimCourses,
  semesterMilestones,
  ProgressKpiBento,
  SemesterProgressionChart,
  CourseBreakdownTable,
  GpaSimulatorModal,
  TranscriptPreviewModal,
  type CourseRecord,
  type GradeScale,
  type SemesterMilestone,
  type SimCourse,
} from "@/components/progress";
import type { ProgressSemesterTab } from "@/components/progress/CourseBreakdownTable";

const VALID_GRADES = new Set<string>([
  "A+",
  "A",
  "A-",
  "B+",
  "B",
  "B-",
  "C+",
  "C",
  "D",
  "F",
]);

export default function AcademicProgressPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const [liveGrades, setLiveGrades] = useState<SyncStudentGradeRow[]>([]);
  const [metaTick, setMetaTick] = useState(0);
  const [holdToast, setHoldToast] = useState<string | null>(null);

  const student = useMemo(() => {
    void metaTick;
    return resolveStudentIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getPrograms(),
      adminService.getSubjects()
    );
  }, [currentUser, isDemoMode, metaTick]);

  const activeProgram = useMemo(() => {
    void metaTick;
    return adminService.getProgramByIdOrSlug(
      student.programId || student.programSlug
    );
  }, [metaTick, student.programId, student.programSlug]);

  const terminology = useMemo(
    () => resolveProgramTerminology(activeProgram),
    [activeProgram]
  );
  const isSchoolOrCollege = isSchoolOrCollegeTier(student.programTier);

  const gradingScale = student.gradingScale;
  const isGpa5 = gradingScale === "gpa_5";

  const hasAcademicHold = Boolean(currentUser?.academic_hold);
  const hasFinancialHold = Boolean(currentUser?.financial_hold);
  const hasAnyHold = hasAcademicHold || hasFinancialHold;
  const holdReason = currentUser?.hold_reason ?? null;

  useEffect(() => {
    const syncGrades = async () => {
      await Promise.all([
        adminService.hydrateFromSupabase(),
        bdEducationService.hydrateFromSupabase(),
      ]);
      if (isDemoMode) {
        setMetaTick((v) => v + 1);
        return;
      }

      if (supabaseSyncBridge.isLive() && student.studentId) {
        const remote = await supabaseSyncBridge.fetchStudentGrades({
          studentId: student.studentId,
        });
        const deduped = new Map<string, SyncStudentGradeRow>();
        for (const r of remote) {
          deduped.set(`${r.courseCode}::${r.examTermId || "legacy"}`, r);
        }
        setLiveGrades(Array.from(deduped.values()));
        setMetaTick((v) => v + 1);
        return;
      }

      let combined: SyncStudentGradeRow[] = [];
      try {
        const localRaw = localStorage.getItem("unicampus:all-student-grades");
        if (localRaw) {
          const parsed = JSON.parse(localRaw) as SyncStudentGradeRow[];
          if (Array.isArray(parsed)) {
            const deduped = new Map<string, SyncStudentGradeRow>();
            for (const g of parsed) {
              if (
                g.studentId === student.studentId ||
                (currentUser?.id && g.studentProfileId === currentUser.id)
              ) {
                deduped.set(`${g.courseCode}::${g.examTermId || "legacy"}`, g);
              }
            }
            combined = Array.from(deduped.values());
          }
        }
      } catch {}
      setLiveGrades(combined);
      setMetaTick((v) => v + 1);
    };
    void syncGrades();
    window.addEventListener("unicampus:grades-updated", syncGrades);
    window.addEventListener("unicampus:departments-updated", syncGrades);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, syncGrades);
    window.addEventListener(BD_ERP_UPDATED_EVENT, syncGrades);
    return () => {
      window.removeEventListener("unicampus:grades-updated", syncGrades);
      window.removeEventListener("unicampus:departments-updated", syncGrades);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, syncGrades);
      window.removeEventListener(BD_ERP_UPDATED_EVENT, syncGrades);
    };
  }, [currentUser?.id, isDemoMode, student.studentId]);

  const publishedLiveGrades = useMemo(() => {
    void metaTick;
    if (isDemoMode) return [];
    const termPublishedMap = new Map(
      bdEducationService
        .getExamTerms()
        .map((t) => [t.id, Boolean(t.is_published)])
    );
    return liveGrades.filter(
      (g) => !g.examTermId || termPublishedMap.get(g.examTermId) === true
    );
  }, [isDemoMode, liveGrades, metaTick]);

  const activeCourseDatabase = useMemo<CourseRecord[]>(() => {
    if (isDemoMode) return courseDatabase;
    if (publishedLiveGrades.length === 0) return [];
    return publishedLiveGrades.map((g) => {
      const semIdx = getSemesterIndex(g.semesterName || student.semester);
      const validGrade: GradeScale = VALID_GRADES.has(g.letterGrade)
        ? (g.letterGrade as GradeScale)
        : "Not Graded";
      return {
        code: g.courseCode,
        name: g.courseTitle || g.courseCode,
        instructor: g.instructorName || "Department Faculty",
        section: g.section || "Sec A",
        credits: g.credits || 3.0,
        grade: validGrade,
        gradePoint: validGrade === "Not Graded" ? 0 : g.gpa,
        status: g.isSubmitted ? "Completed" : "In Progress",
        semester: `sem-${semIdx}`,
        examTermName: g.examTermName || null,
      };
    });
  }, [isDemoMode, publishedLiveGrades, student.semester]);

  const liveMilestones = useMemo<SemesterMilestone[]>(() => {
    if (isDemoMode) return semesterMilestones;
    const grouped = new Map<
      number,
      { courses: CourseRecord[]; rawTermName?: string }
    >();
    const sems = adminService.getSemesters(student.departmentId || undefined);
    const semByOrder = new Map(sems.map((s) => [s.order_index, s.name]));

    for (const c of activeCourseDatabase) {
      const idx = Math.max(1, parseInt(c.semester.replace("sem-", ""), 10) || 1);
      const entry = grouped.get(idx);
      if (entry) {
        entry.courses.push(c);
      } else {
        grouped.set(idx, {
          courses: [c],
          rawTermName: semByOrder.get(idx),
        });
      }
    }

    const sortedIndices = Array.from(grouped.keys()).sort((a, b) => a - b);
    let cumPoints = 0;
    let cumDenominator = 0;

    return sortedIndices.map((idx) => {
      const { courses, rawTermName } = grouped.get(idx)!;
      const graded = courses.filter((c) => c.grade !== "Not Graded");
      const termCredits = courses.reduce((s, c) => s + c.credits, 0);
      const gradedCredits = graded.reduce((s, c) => s + c.credits, 0);
      const termPoints = isGpa5
        ? graded.reduce((s, c) => s + Math.min(5, c.gradePoint), 0)
        : graded.reduce((s, c) => s + c.gradePoint * c.credits, 0);
      const termDenom = isGpa5 ? graded.length : gradedCredits;
      const sgpa = termDenom > 0 ? Number((termPoints / termDenom).toFixed(2)) : 0;

      cumPoints += termPoints;
      cumDenominator += termDenom;
      const cgpa =
        cumDenominator > 0 ? Number((cumPoints / cumDenominator).toFixed(2)) : 0;

      const label =
        rawTermName ||
        (isSchoolOrCollege
          ? `${terminology.termLabel} ${idx}`
          : formatYearSemester(`${idx}th Semester`));

      return {
        id: `sem-${idx}`,
        termName: label,
        termShort: isSchoolOrCollege ? label : `Sem ${idx}`,
        academicYear: student.batch || "Current Cycle",
        sgpa,
        cgpa,
        credits: termCredits,
        ranking: sgpa >= (isGpa5 ? 4.5 : 3.5) ? "Honors Track" : "Active Standing",
        isProjected: courses.every((c) => c.status === "In Progress"),
      };
    });
  }, [
    activeCourseDatabase,
    isDemoMode,
    isGpa5,
    isSchoolOrCollege,
    student.batch,
    student.departmentId,
    terminology.termLabel,
  ]);

  const liveSemesterTabs = useMemo<ProgressSemesterTab[] | undefined>(() => {
    if (isDemoMode) return undefined;
    const totalCr = activeCourseDatabase.reduce((s, c) => s + c.credits, 0);
    const tabs: ProgressSemesterTab[] = [
      {
        id: "all",
        label: "All Courses",
        pill: `${totalCr.toFixed(1)} Cr`,
        tone: "neutral",
      },
    ];
    for (const m of [...liveMilestones].reverse()) {
      tabs.push({
        id: m.id,
        label: m.termName,
        pill: `${isGpa5 ? "GPA" : "SGPA"} ${m.sgpa.toFixed(2)}`,
        tone: m.isProjected ? "success" : "brand",
      });
    }
    return tabs;
  }, [activeCourseDatabase, isDemoMode, isGpa5, liveMilestones]);

  const [selectedSemesterTab, setSelectedSemesterTab] = useState<string>(() =>
    isDemoMode ? "sem-5" : "all"
  );
  const [searchFilter, setSearchFilter] = useState<string>("");

  const [isSimulatorOpen, setIsSimulatorOpen] = useState<boolean>(false);
  const [isTranscriptOpen, setIsTranscriptOpen] = useState<boolean>(false);
  const [transcriptSemester, setTranscriptSemester] = useState<string>("all");
  const [simGradeOverrides, setSimGradeOverrides] = useState<Record<string, GradeScale>>({});

  const baselineSimCourses = useMemo<SimCourse[]>(() => {
    void metaTick;
    if (isDemoMode) return initialSimCourses;
    const deptSubjects = adminService.getSubjects(student.departmentId || undefined);
    const sems = adminService.getSemesters(student.departmentId || undefined);
    const currentSemIdx = getSemesterIndex(student.semester);
    const matchingSemIds = new Set(
      sems
        .filter(
          (s) =>
            s.order_index === currentSemIdx ||
            s.name.toLowerCase() === (student.semester || "").toLowerCase()
        )
        .map((s) => s.id)
    );
    const currentSubjects = deptSubjects.filter(
      (s) => matchingSemIds.size === 0 || matchingSemIds.has(s.semester_id)
    );
    const source = currentSubjects.length > 0 ? currentSubjects : deptSubjects;
    if (source.length > 0) {
      return source.slice(0, 8).map((s) => ({
        code: s.code,
        name: s.title,
        credits: s.credit || 3.0,
        grade: "A" as GradeScale,
      }));
    }
    return activeCourseDatabase.map((c) => ({
      code: c.code,
      name: c.name,
      credits: c.credits,
      grade: c.grade === "Not Graded" ? ("A" as GradeScale) : c.grade,
    }));
  }, [
    activeCourseDatabase,
    isDemoMode,
    metaTick,
    student.departmentId,
    student.semester,
  ]);

  const simCourses = useMemo<SimCourse[]>(
    () =>
      baselineSimCourses.map((c) => ({
        ...c,
        grade: simGradeOverrides[c.code] ?? c.grade,
      })),
    [baselineSimCourses, simGradeOverrides]
  );

  const filteredCourses = useMemo(() => {
    return activeCourseDatabase.filter((c) => {
      const matchSemester =
        selectedSemesterTab === "all" || c.semester === selectedSemesterTab;
      const matchQuery =
        searchFilter.trim() === "" ||
        c.code.toLowerCase().includes(searchFilter.toLowerCase()) ||
        c.name.toLowerCase().includes(searchFilter.toLowerCase()) ||
        c.instructor.toLowerCase().includes(searchFilter.toLowerCase());
      return matchSemester && matchQuery;
    });
  }, [activeCourseDatabase, selectedSemesterTab, searchFilter]);

  const transcriptCourses = useMemo(() => {
    if (transcriptSemester === "all") return activeCourseDatabase;
    return activeCourseDatabase.filter((c) => c.semester === transcriptSemester);
  }, [activeCourseDatabase, transcriptSemester]);

  const liveSummaryMetrics = useMemo(() => {
    if (isDemoMode) {
      if (isGpa5) {
        return {
          cgpa: 4.85,
          completedCredits: 0,
          totalCredits: 0,
          subjectsEvaluated: activeCourseDatabase.length,
          totalSubjects: activeCourseDatabase.length,
          averagePercentage: 86.5,
          activeCredits: 0,
          activeCourseCount: activeCourseDatabase.length,
          passedCourseCount: activeCourseDatabase.length,
        };
      }
      return {
        cgpa: 3.78,
        completedCredits: 96,
        totalCredits: 144,
        subjectsEvaluated: activeCourseDatabase.length,
        totalSubjects: activeCourseDatabase.length,
        averagePercentage: 84.0,
        activeCredits: 15,
        activeCourseCount: 5,
        passedCourseCount: activeCourseDatabase.length,
      };
    }

    const graded = activeCourseDatabase.filter((c) => c.grade !== "Not Graded");
    const completed = graded.filter((c) => c.status === "Completed");
    const inProgress = activeCourseDatabase.filter((c) => c.status === "In Progress");
    const pool = completed.length > 0 ? completed : graded;
    const passedCourseCount = graded.filter((c) => c.grade !== "F" && c.gradePoint > 0).length;

    if (isGpa5) {
      const avgGpa =
        pool.length > 0
          ? Number(
              (
                pool.reduce((sum, c) => sum + Math.min(5, c.gradePoint), 0) /
                pool.length
              ).toFixed(2)
            )
          : 0;
      const avgPct =
        publishedLiveGrades.length > 0
          ? Number(
              (
                publishedLiveGrades.reduce((sum, g) => sum + (g.total || 0), 0) /
                publishedLiveGrades.length
              ).toFixed(1)
            )
          : 0;
      return {
        cgpa: avgGpa,
        completedCredits: 0,
        totalCredits: 0,
        subjectsEvaluated: graded.length,
        totalSubjects: activeCourseDatabase.length,
        averagePercentage: avgPct,
        activeCredits: 0,
        activeCourseCount: activeCourseDatabase.length,
        passedCourseCount,
      };
    }

    const credits = pool.reduce((sum, c) => sum + c.credits, 0);
    const points = pool.reduce((sum, c) => sum + c.gradePoint * c.credits, 0);
    const cgpa = credits > 0 ? Number((points / credits).toFixed(2)) : 0;
    const completedCredits = completed.reduce((sum, c) => sum + c.credits, 0);
    const activeCredits = inProgress.reduce((sum, c) => sum + c.credits, 0);
    const deptSems = adminService.getDepartmentSemesterCount(
      student.departmentId || student.departmentCode
    );
    return {
      cgpa,
      completedCredits,
      totalCredits: deptSems * 18,
      subjectsEvaluated: graded.length,
      totalSubjects: activeCourseDatabase.length,
      averagePercentage:
        cgpa > 0 ? Math.min(100, Number(((cgpa / 4) * 100).toFixed(1))) : 0,
      activeCredits,
      activeCourseCount: inProgress.length || activeCourseDatabase.length,
      passedCourseCount,
    };
  }, [
    activeCourseDatabase,
    isDemoMode,
    isGpa5,
    publishedLiveGrades,
    student.departmentCode,
    student.departmentId,
  ]);

  const latestMilestone = liveMilestones[liveMilestones.length - 1] ?? null;
  const previousMilestone =
    liveMilestones.length >= 2
      ? liveMilestones[liveMilestones.length - 2]
      : null;
  const latestTermDelta =
    latestMilestone && previousMilestone
      ? Number((latestMilestone.sgpa - previousMilestone.sgpa).toFixed(2))
      : null;

  const activeTranscriptMilestone = useMemo(() => {
    const pool = isDemoMode ? semesterMilestones : liveMilestones;
    return pool.find((m) => m.id === transcriptSemester);
  }, [isDemoMode, liveMilestones, transcriptSemester]);

  const tableSummary = useMemo(() => {
    const graded = filteredCourses.filter((c) => c.grade !== "Not Graded");
    const totalCredits = filteredCourses.reduce((acc, c) => acc + c.credits, 0);
    const gradedCredits = graded.reduce((acc, c) => acc + c.credits, 0);
    const totalWeightedPoints = isGpa5
      ? graded.reduce((acc, c) => acc + c.gradePoint, 0)
      : graded.reduce((acc, c) => acc + c.gradePoint * c.credits, 0);
    const denom = isGpa5 ? graded.length : gradedCredits;
    const sgpa = denom > 0 ? (totalWeightedPoints / denom).toFixed(2) : "0.00";
    return { totalCredits, sgpa };
  }, [filteredCourses, isGpa5]);

  const simulationResults = useMemo(() => {
    const scalePointMap = new Map<string, number>(
      getGradeScaleLegend(gradingScale).map((b) => [b.letterGrade, b.gpa])
    );
    const termCredits = simCourses.reduce((acc, c) => acc + c.credits, 0);
    const termPoints = simCourses.reduce(
      (acc, c) => acc + (scalePointMap.get(c.grade) ?? 0) * c.credits,
      0
    );
    const termSubjectPoints = simCourses.reduce(
      (acc, c) => acc + (scalePointMap.get(c.grade) ?? 0),
      0
    );
    const projectedSGPA = isGpa5
      ? simCourses.length > 0
        ? termSubjectPoints / simCourses.length
        : 0
      : termCredits > 0
      ? termPoints / termCredits
      : 0;

    const pastCredits = isDemoMode
      ? 96
      : isGpa5
      ? liveSummaryMetrics.subjectsEvaluated
      : liveSummaryMetrics.completedCredits;
    const pastCgpa = isDemoMode ? 3.78 : liveSummaryMetrics.cgpa;

    let simulatedCGPA = 0;
    if (isGpa5) {
      const totalSubjAfterTerm = pastCredits + simCourses.length;
      simulatedCGPA =
        totalSubjAfterTerm > 0
          ? (pastCredits * pastCgpa + termSubjectPoints) / totalSubjAfterTerm
          : 0;
    } else {
      const totalCreditsAfterTerm = pastCredits + termCredits;
      simulatedCGPA =
        totalCreditsAfterTerm > 0
          ? (pastCredits * pastCgpa + termPoints) / totalCreditsAfterTerm
          : 0;
    }
    const cgpaDelta = simulatedCGPA - pastCgpa;

    return {
      termCredits,
      projectedSGPA: projectedSGPA.toFixed(2),
      simulatedCGPA: simulatedCGPA.toFixed(2),
      cgpaDelta: (cgpaDelta >= 0 ? "+" : "") + cgpaDelta.toFixed(2),
      isPositive: cgpaDelta >= 0,
    };
  }, [
    gradingScale,
    isDemoMode,
    isGpa5,
    liveSummaryMetrics.cgpa,
    liveSummaryMetrics.completedCredits,
    liveSummaryMetrics.subjectsEvaluated,
    simCourses,
  ]);

  const updateSimGrade = useCallback(
    (index: number, newGrade: GradeScale) => {
      const target = simCourses[index];
      if (!target) return;
      setSimGradeOverrides((prev) => ({ ...prev, [target.code]: newGrade }));
    },
    [simCourses]
  );

  const handleResetSim = useCallback(() => {
    setSimGradeOverrides({});
  }, []);

  const handlePrintTranscript = useCallback(() => {
    if (hasAnyHold) {
      setHoldToast(
        "Official transcript printing is blocked while an academic or financial hold is active."
      );
      return;
    }
    window.print();
  }, [hasAnyHold]);

  return (
    <div className="w-full space-y-4 pb-10">
      <Toast
        open={Boolean(holdToast)}
        message={holdToast ?? ""}
        tone="danger"
        onClose={() => setHoldToast(null)}
      />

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
                  Official Transcript &amp; Grade Sheet Issuance Restricted
                </span>
              </div>
              <p className="text-xs text-fg-muted">
                {holdReason ||
                  "You have an active institutional hold. Clear outstanding dues or contact the Registrar to unlock official transcript printing."}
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

      <div className="w-full">
        <section className="flex flex-col md:flex-row md:items-center justify-between gap-3 pb-2 border-b border-line">
          <div>
            <div className="flex items-center gap-2.5 flex-wrap">
              <h1 className="font-semibold text-xl md:text-2xl tracking-tight text-fg">
                {isGpa5
                  ? "Academic Progress & Result Sheet"
                  : "Academic Progress & Degree Audit"}
              </h1>
              <span className="px-2 py-0.5 rounded-full bg-brand-soft text-brand border border-brand/25 text-xs font-sans font-semibold tabular-nums">
                {isDemoMode ? "Class of 2027" : student.batch}
              </span>
              <span className="px-2 py-0.5 rounded-full bg-surface-2 text-fg-muted border border-line text-xs font-sans font-semibold tabular-nums">
                {isGpa5 ? "BD Board · GPA 5.00" : "UGC · CGPA 4.00"}
              </span>
            </div>
            <p className="text-xs text-fg-muted mt-0.5 font-sans">
              {isDemoMode
                ? "Bachelor of Science in Computer Science & Engineering"
                : student.programName || `${terminology.unitLabel}: ${student.departmentName}`}{" "}
              •{" "}
              <span className="text-fg font-semibold">
                {terminology.studentIdLabel}:{" "}
                <span className="font-mono">
                  {isDemoMode ? "211-15-4424" : student.studentId}
                </span>
              </span>{" "}
              • {isDemoMode ? "6th Semester" : student.semester} Active
            </p>
          </div>

          <div className="flex items-center gap-2.5 flex-wrap">
            <Button
              type="button"
              variant="secondary"
              size="md"
              onClick={() => setIsTranscriptOpen(true)}
              leftIcon={
                hasAnyHold ? (
                  <Lock className="w-3.5 h-3.5 text-danger" />
                ) : (
                  <Download className="w-3.5 h-3.5" />
                )
              }
              title={
                hasAnyHold
                  ? "Transcript printing blocked due to active hold"
                  : "Download Unofficial Academic Transcript"
              }
            >
              {hasAnyHold
                ? "Preview Transcript (Held)"
                : isGpa5
                ? "Download Progress Report (PDF)"
                : "Download Unofficial Transcript (PDF)"}
            </Button>

            <Button
              type="button"
              variant="primary"
              size="md"
              onClick={() => setIsSimulatorOpen(true)}
              leftIcon={<Sliders className="w-3.5 h-3.5" />}
            >
              {isGpa5 ? "Subject GPA Simulator" : "GPA Simulator"}
            </Button>
          </div>
        </section>
      </div>

      <ProgressKpiBento
        cgpa={liveSummaryMetrics.cgpa}
        completedCredits={liveSummaryMetrics.completedCredits}
        totalCredits={liveSummaryMetrics.totalCredits}
        gradingScale={gradingScale}
        subjectsEvaluated={liveSummaryMetrics.subjectsEvaluated}
        totalSubjects={liveSummaryMetrics.totalSubjects}
        averagePercentage={liveSummaryMetrics.averagePercentage}
        boardExamName={activeProgram?.board_exam_name ?? null}
        termLabel={isDemoMode ? "6th Semester" : student.semester}
        isDemoMode={isDemoMode}
        activeCredits={liveSummaryMetrics.activeCredits}
        activeCourseCount={liveSummaryMetrics.activeCourseCount}
        passedCourseCount={liveSummaryMetrics.passedCourseCount}
        latestTermSgpa={latestMilestone?.sgpa ?? null}
        latestTermDelta={latestTermDelta}
        latestTermLabel={latestMilestone?.termShort}
      />

      <SemesterProgressionChart
        onSelectSemester={setSelectedSemesterTab}
        milestones={isDemoMode ? semesterMilestones : liveMilestones}
        gradingScale={gradingScale}
        isDemoMode={isDemoMode}
      />

      <CourseBreakdownTable
        selectedSemesterTab={selectedSemesterTab}
        searchFilter={searchFilter}
        filteredCourses={filteredCourses}
        tableSummary={tableSummary}
        semesterTabs={liveSemesterTabs}
        isDemoMode={isDemoMode}
        onSelectSemesterTab={setSelectedSemesterTab}
        onSearchFilterChange={setSearchFilter}
        onOpenTranscript={() => setIsTranscriptOpen(true)}
      />

      <GpaSimulatorModal
        isOpen={isSimulatorOpen}
        simCourses={simCourses}
        simulationResults={simulationResults}
        baseCredits={
          isDemoMode
            ? 96
            : isGpa5
            ? liveSummaryMetrics.subjectsEvaluated
            : liveSummaryMetrics.completedCredits
        }
        currentCgpa={isDemoMode ? 3.78 : liveSummaryMetrics.cgpa}
        termLabel={isDemoMode ? "3rd Year · 6th Semester" : student.semester}
        gradingScale={gradingScale}
        onClose={() => setIsSimulatorOpen(false)}
        onUpdateGrade={updateSimGrade}
        onReset={handleResetSim}
      />

      <TranscriptPreviewModal
        isOpen={isTranscriptOpen}
        transcriptSemester={transcriptSemester}
        transcriptCourses={transcriptCourses}
        activeTranscriptMilestone={activeTranscriptMilestone}
        milestones={isDemoMode ? semesterMilestones : liveMilestones}
        isHoldRestricted={hasAnyHold}
        holdReason={holdReason}
        studentName={isDemoMode ? "Sakib Ahmed" : student.name}
        studentId={isDemoMode ? "211-15-4424" : student.studentId}
        programName={
          isDemoMode
            ? "B.Sc. in CSE"
            : student.programName || student.departmentName
        }
        departmentName={student.departmentName}
        cgpa={liveSummaryMetrics.cgpa}
        gradingScale={gradingScale}
        studentIdLabel={terminology.studentIdLabel}
        termLabel={terminology.termLabel}
        courseLabel={terminology.courseLabel}
        onClose={() => setIsTranscriptOpen(false)}
        onSelectSemester={setTranscriptSemester}
        onPrint={handlePrintTranscript}
      />
    </div>
  );
}
