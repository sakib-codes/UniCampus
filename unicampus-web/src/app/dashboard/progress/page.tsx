"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import { Download, Sliders } from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { getSemesterIndex } from "@/lib/canonicalCampus";
import { resolveProgramTerminology } from "@/lib/programTerminology";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import {
  supabaseSyncBridge,
  type SyncStudentGradeRow,
} from "@/lib/supabase/syncBridge";
import {
  courseDatabase,
  gradePointsMap,
  initialSimCourses,
  semesterMilestones,
  ProgressKpiBento,
  SemesterProgressionChart,
  CourseBreakdownTable,
  GpaSimulatorModal,
  TranscriptPreviewModal,
  type CourseRecord,
  type GradeScale,
  type SimCourse,
} from "@/components/progress";

export default function AcademicProgressPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const [liveGrades, setLiveGrades] = useState<SyncStudentGradeRow[]>([]);
  const [metaTick, setMetaTick] = useState(0);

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

  const gradingScale = student.gradingScale;
  const isGpa5 = gradingScale === "gpa_5";

  useEffect(() => {
    const syncGrades = async () => {
      await adminService.hydrateFromSupabase();
      if (isDemoMode) return;
      let combined: SyncStudentGradeRow[] = [];
      try {
        const localRaw = localStorage.getItem("unicampus:all-student-grades");
        if (localRaw) {
          const parsed = JSON.parse(localRaw) as SyncStudentGradeRow[];
          if (Array.isArray(parsed)) {
            combined = parsed.filter(
              (g) =>
                g.studentId === student.studentId ||
                (currentUser?.id && g.studentProfileId === currentUser.id)
            );
          }
        }
      } catch {}
      if (supabaseSyncBridge.isLive() && student.studentId) {
        const remote = await supabaseSyncBridge.fetchStudentGrades({
          studentId: student.studentId,
        });
        if (remote.length > 0) {
          const byCode = new Map(combined.map((g) => [g.courseCode, g]));
          for (const r of remote) {
            byCode.set(r.courseCode, r);
          }
          combined = Array.from(byCode.values());
        }
      }
      setLiveGrades(combined);
      setMetaTick((v) => v + 1);
    };
    void syncGrades();
    window.addEventListener("unicampus:grades-updated", syncGrades);
    window.addEventListener("unicampus:departments-updated", syncGrades);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, syncGrades);
    return () => {
      window.removeEventListener("unicampus:grades-updated", syncGrades);
      window.removeEventListener("unicampus:departments-updated", syncGrades);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, syncGrades);
    };
  }, [currentUser?.id, isDemoMode, student.studentId]);

  const activeCourseDatabase = useMemo<CourseRecord[]>(() => {
    if (isDemoMode) return courseDatabase;
    if (liveGrades.length > 0) {
      return liveGrades.map((g) => {
        const semIdx = getSemesterIndex(g.semesterName || student.semester);
        const validGrade = (
          ["A+", "A", "A-", "B+", "B", "B-", "C+", "C", "F"].includes(g.letterGrade)
            ? g.letterGrade
            : "A"
        ) as GradeScale;
        return {
          code: g.courseCode,
          name: g.courseTitle || g.courseCode,
          instructor: g.instructorName || "Department Faculty",
          section: g.section || "Sec A",
          credits: g.credits || 3.0,
          grade: validGrade,
          gradePoint: g.gpa,
          status: g.isSubmitted ? "Completed" : "In Progress",
          semester: `sem-${semIdx}`,
        };
      });
    }
    const subjects = adminService.getSubjects(student.departmentId || undefined);
    const semMap = new Map(adminService.getSemesters().map((s) => [s.id, s.order_index]));
    return subjects.map((s) => ({
      code: s.code,
      name: s.title,
      instructor: s.assigned_teacher_name || "Department Faculty",
      section: "Sec A",
      credits: s.credit,
      grade: "A" as GradeScale,
      gradePoint: 3.75,
      status: "In Progress" as const,
      semester: `sem-${semMap.get(s.semester_id) || 1}`,
    }));
  }, [isDemoMode, liveGrades, student.departmentId, student.semester]);

  const [selectedSemesterTab, setSelectedSemesterTab] = useState<string>(() =>
    isDemoMode ? "sem-5" : "all"
  );
  const [searchFilter, setSearchFilter] = useState<string>("");

  const [isSimulatorOpen, setIsSimulatorOpen] = useState<boolean>(false);
  const [isTranscriptOpen, setIsTranscriptOpen] = useState<boolean>(false);
  const [transcriptSemester, setTranscriptSemester] = useState<string>("all");
  const [simCourses, setSimCourses] = useState<SimCourse[]>(initialSimCourses);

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
        };
      }
      return {
        cgpa: 3.78,
        completedCredits: 96,
        totalCredits: 144,
        subjectsEvaluated: activeCourseDatabase.length,
        totalSubjects: activeCourseDatabase.length,
        averagePercentage: 84.0,
      };
    }
    const completed = activeCourseDatabase.filter((c) => c.status === "Completed");
    const pool = completed.length > 0 ? completed : activeCourseDatabase;

    if (isGpa5) {
      const avgGpa =
        pool.length > 0
          ? Number(
              (
                pool.reduce((sum, c) => sum + Math.min(5, c.gradePoint), 0) /
                pool.length
              ).toFixed(2)
            )
          : student.cgpa ?? 0;
      const avgPct =
        liveGrades.length > 0
          ? Number(
              (
                liveGrades.reduce((sum, g) => sum + (g.total || 0), 0) /
                liveGrades.length
              ).toFixed(1)
            )
          : Math.min(100, Number(((avgGpa / 5) * 100).toFixed(1)));
      return {
        cgpa: avgGpa,
        completedCredits: 0,
        totalCredits: 0,
        subjectsEvaluated: pool.length,
        totalSubjects: activeCourseDatabase.length,
        averagePercentage: avgPct,
      };
    }

    const credits = pool.reduce((sum, c) => sum + c.credits, 0);
    const points = pool.reduce((sum, c) => sum + c.gradePoint * c.credits, 0);
    const cgpa = credits > 0 ? Number((points / credits).toFixed(2)) : student.cgpa ?? 0;
    const completedCredits = completed.reduce((sum, c) => sum + c.credits, 0);
    const deptSems = adminService.getDepartmentSemesterCount(
      student.departmentId || student.departmentCode
    );
    return {
      cgpa,
      completedCredits,
      totalCredits: deptSems * 18,
      subjectsEvaluated: completed.length,
      totalSubjects: activeCourseDatabase.length,
      averagePercentage: Math.min(100, Number(((cgpa / 4) * 100).toFixed(1))),
    };
  }, [
    activeCourseDatabase,
    isDemoMode,
    isGpa5,
    liveGrades,
    student.cgpa,
    student.departmentCode,
    student.departmentId,
  ]);

  const activeTranscriptMilestone = useMemo(() => {
    return semesterMilestones.find((m) => m.id === transcriptSemester);
  }, [transcriptSemester]);

  const tableSummary = useMemo(() => {
    const totalCredits = filteredCourses.reduce((acc, c) => acc + c.credits, 0);
    const totalWeightedPoints = filteredCourses.reduce(
      (acc, c) => acc + c.gradePoint * c.credits,
      0
    );
    const sgpa =
      totalCredits > 0 ? (totalWeightedPoints / totalCredits).toFixed(2) : "0.00";
    return { totalCredits, sgpa };
  }, [filteredCourses]);

  const simulationResults = useMemo(() => {
    const termCredits = simCourses.reduce((acc, c) => acc + c.credits, 0);
    const termPoints = simCourses.reduce(
      (acc, c) => acc + (gradePointsMap[c.grade] || 0) * c.credits,
      0
    );
    const projectedSGPA = termCredits > 0 ? termPoints / termCredits : 0;

    const pastCredits = 96;
    const pastPoints = pastCredits * 3.78;
    const totalCreditsAfterTerm = pastCredits + termCredits;
    const totalPointsAfterTerm = pastPoints + termPoints;
    const simulatedCGPA = totalPointsAfterTerm / totalCreditsAfterTerm;
    const cgpaDelta = simulatedCGPA - 3.78;

    return {
      termCredits,
      projectedSGPA: projectedSGPA.toFixed(2),
      simulatedCGPA: simulatedCGPA.toFixed(2),
      cgpaDelta: (cgpaDelta >= 0 ? "+" : "") + cgpaDelta.toFixed(2),
      isPositive: cgpaDelta >= 0,
    };
  }, [simCourses]);

  const updateSimGrade = useCallback((index: number, newGrade: GradeScale) => {
    setSimCourses((prev) => {
      const updated = [...prev];
      updated[index] = { ...updated[index], grade: newGrade };
      return updated;
    });
  }, []);

  const handleResetSim = useCallback(() => {
    setSimCourses(initialSimCourses);
  }, []);

  const handlePrintTranscript = useCallback(() => {
    window.print();
  }, []);

  return (
    <div className="w-full space-y-4 pb-10">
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
            <button
              type="button"
              onClick={() => setIsTranscriptOpen(true)}
              className="min-h-[44px] px-3.5 rounded-xl bg-surface-2 hover:bg-surface border border-line text-fg transition-colors flex items-center gap-2 text-xs font-semibold cursor-pointer active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              title="Download Unofficial Academic Transcript"
            >
              <Download className="w-3.5 h-3.5" />
              <span>
                {isGpa5
                  ? "Download Progress Report (PDF)"
                  : "Download Unofficial Transcript (PDF)"}
              </span>
            </button>

            <button
              type="button"
              onClick={() => setIsSimulatorOpen(true)}
              className="min-h-[44px] px-4 rounded-xl bg-brand hover:bg-brand-hover text-on-brand transition-colors flex items-center gap-2 text-xs font-semibold active:scale-[0.98] cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <Sliders className="w-3.5 h-3.5" />
              <span>{isGpa5 ? "Subject GPA Simulator" : "GPA Simulator"}</span>
            </button>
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
      />

      <SemesterProgressionChart onSelectSemester={setSelectedSemesterTab} />

      <CourseBreakdownTable
        selectedSemesterTab={selectedSemesterTab}
        searchFilter={searchFilter}
        filteredCourses={filteredCourses}
        tableSummary={tableSummary}
        onSelectSemesterTab={setSelectedSemesterTab}
        onSearchFilterChange={setSearchFilter}
        onOpenTranscript={() => setIsTranscriptOpen(true)}
      />

      <GpaSimulatorModal
        isOpen={isSimulatorOpen}
        simCourses={simCourses}
        simulationResults={simulationResults}
        onClose={() => setIsSimulatorOpen(false)}
        onUpdateGrade={updateSimGrade}
        onReset={handleResetSim}
      />

      <TranscriptPreviewModal
        isOpen={isTranscriptOpen}
        transcriptSemester={transcriptSemester}
        transcriptCourses={transcriptCourses}
        activeTranscriptMilestone={activeTranscriptMilestone}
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
