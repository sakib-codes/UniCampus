"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import Link from "next/link";
import { AlertCircle, ArrowRight, Download, Lock, Sliders } from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useLanguage } from "@/context/LanguageContext";
import { resolveStudentIdentity } from "@/lib/activeIdentity";
import { formatYearSemester, getSemesterIndex } from "@/lib/canonicalCampus";
import { getGradeScaleLegend } from "@/lib/gradingEngine";
import { evaluateTabulationStudent } from "@/lib/tabulationUtils";
import {
  isSchoolOrCollegeTier,
  resolveProgramTerminology,
} from "@/lib/programTerminology";
import { normalizeCourseCode } from "@/components/advising/advisingData";
import {
  evaluateGpa5Simulation,
  evaluateStudentGradesByScale,
  filterStudentPublishedGrades,
  resolveSafeCredits,
} from "@/components/progress/progressHelpers";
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

type ProgressCourseRecord = CourseRecord;

function getCourseMilestoneKey(
  c: Pick<CourseRecord, "semester" | "examTermId" | "examTermName">
): string {
  const rawTermId = c.examTermId?.trim().toLowerCase() || "";
  const rawTermName = c.examTermName?.trim().toLowerCase() || "";
  const termPart =
    rawTermId || (rawTermName ? `name:${rawTermName}` : "default");
  return `${c.semester.trim().toLowerCase()}::${termPart}`;
}

function formatOrdinalSemester(n: number): string {
  const mod100 = n % 100;
  if (mod100 >= 11 && mod100 <= 13) return `${n}th Semester`;
  switch (n % 10) {
    case 1:
      return `${n}st Semester`;
    case 2:
      return `${n}nd Semester`;
    case 3:
      return `${n}rd Semester`;
    default:
      return `${n}th Semester`;
  }
}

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
  const { t } = useLanguage();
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
    let cancelled = false;

    const refreshLocalAndRemoteGrades = async () => {
      const freshStudent = resolveStudentIdentity(
        currentUser,
        isDemoMode,
        adminService.getDepartments(),
        adminService.getPrograms(),
        adminService.getSubjects()
      );

      const profileId = currentUser?.id || freshStudent.id;
      if (
        !isDemoMode &&
        supabaseSyncBridge.isLive() &&
        (freshStudent.studentId || profileId)
      ) {
        const remote = await supabaseSyncBridge.fetchStudentGrades({
          studentId: freshStudent.studentId,
          studentProfileId: profileId,
        });
        if (!cancelled) {
          setLiveGrades(remote);
          setMetaTick((v) => v + 1);
        }
        return;
      }

      let combined: SyncStudentGradeRow[] = [];
      try {
        const localRaw = localStorage.getItem("unicampus:all-student-grades");
        if (localRaw) {
          const parsed = JSON.parse(localRaw) as SyncStudentGradeRow[];
          if (Array.isArray(parsed)) {
            combined = parsed.filter(
              (g) =>
                (freshStudent.studentId && g.studentId === freshStudent.studentId) ||
                (profileId && g.studentProfileId === profileId)
            );
          }
        }
      } catch {}
      if (!cancelled) {
        setLiveGrades(combined);
        setMetaTick((v) => v + 1);
      }
    };

    const hydrateOnce = async () => {
      await Promise.all([
        adminService.hydrateFromSupabase(),
        bdEducationService.hydrateFromSupabase(),
      ]);
      if (!cancelled) {
        await refreshLocalAndRemoteGrades();
      }
    };

    const handleSyncEvent = () => {
      if (!cancelled) {
        void refreshLocalAndRemoteGrades();
      }
    };

    void hydrateOnce();
    window.addEventListener("unicampus:grades-updated", handleSyncEvent);
    window.addEventListener("unicampus:departments-updated", handleSyncEvent);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, handleSyncEvent);
    window.addEventListener(BD_ERP_UPDATED_EVENT, handleSyncEvent);
    return () => {
      cancelled = true;
      window.removeEventListener("unicampus:grades-updated", handleSyncEvent);
      window.removeEventListener("unicampus:departments-updated", handleSyncEvent);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, handleSyncEvent);
      window.removeEventListener(BD_ERP_UPDATED_EVENT, handleSyncEvent);
    };
  }, [currentUser, isDemoMode]);

  const liveExamTerms = useMemo(() => {
    void metaTick;
    return bdEducationService.getExamTerms();
  }, [metaTick]);

  const examTermLookup = useMemo(() => {
    const byId = new Map(liveExamTerms.map((t) => [t.id.trim(), t]));
    const termsByNameLower = new Map<string, typeof liveExamTerms>();
    for (const term of liveExamTerms) {
      const nameLower = term.name?.trim().toLowerCase();
      if (!nameLower) continue;
      const list = termsByNameLower.get(nameLower) ?? [];
      list.push(term);
      termsByNameLower.set(nameLower, list);
    }
    const byNameLower = new Map<string, (typeof liveExamTerms)[number]>();
    for (const [nameLower, matches] of termsByNameLower.entries()) {
      const uniqueIds = new Set(matches.map((t) => t.id.trim()).filter(Boolean));
      if (uniqueIds.size === 1) {
        byNameLower.set(nameLower, matches[0]);
      }
    }
    return { byId, byNameLower };
  }, [liveExamTerms]);

  const publishedLiveGrades = useMemo(() => {
    const filtered = filterStudentPublishedGrades(liveGrades, liveExamTerms);
    const deduped = new Map<string, SyncStudentGradeRow>();
    for (const r of filtered) {
      const normCode =
        normalizeCourseCode(r.courseCode) || r.courseCode.trim().toUpperCase();
      const resolvedSem = (
        r.semesterName?.trim() ||
        student.semester ||
        ""
      ).trim();
      const rawTermId = r.examTermId?.trim() || null;
      const rawTermName = r.examTermName?.trim() || null;
      const matchedById = rawTermId ? examTermLookup.byId.get(rawTermId) : undefined;
      const matchedByName =
        !rawTermId && rawTermName
          ? examTermLookup.byNameLower.get(rawTermName.toLowerCase())
          : undefined;
      const resolvedTermId = rawTermId || matchedByName?.id?.trim() || null;
      const resolvedTermName =
        matchedById?.name?.trim() ||
        matchedByName?.name?.trim() ||
        rawTermName ||
        null;
      const termKey =
        resolvedTermId?.toLowerCase() ||
        (resolvedTermName ? `name:${resolvedTermName.toLowerCase()}` : "legacy");
      const key = `${normCode}::${resolvedSem.toLowerCase()}::${termKey}`;
      const prev = deduped.get(key);
      deduped.set(
        key,
        prev
          ? {
              ...prev,
              ...r,
              courseCode: r.courseCode.trim() || prev.courseCode,
              semesterName: resolvedSem || prev.semesterName,
              examTermId: resolvedTermId || prev.examTermId || null,
              examTermName: resolvedTermName || prev.examTermName || null,
            }
          : {
              ...r,
              semesterName: resolvedSem || r.semesterName,
              examTermId: resolvedTermId,
              examTermName: resolvedTermName,
            }
      );
    }
    return Array.from(deduped.values());
  }, [examTermLookup, liveExamTerms, liveGrades, student.semester]);

  const deptSubjects = useMemo(() => {
    void metaTick;
    return adminService.getSubjects(student.departmentId || undefined);
  }, [metaTick, student.departmentId]);

  const subjectByCode = useMemo(() => {
    const map = new Map<string, (typeof deptSubjects)[number]>();
    for (const s of deptSubjects) {
      map.set(normalizeCourseCode(s.code) || s.code.trim().toUpperCase(), s);
    }
    return map;
  }, [deptSubjects]);

  const activeCourseDatabase = useMemo<ProgressCourseRecord[]>(() => {
    if (publishedLiveGrades.length === 0) return [];
    return publishedLiveGrades.map((g) => {
      const trimmedSemName = g.semesterName?.trim() || "";
      const resolvedSemName = trimmedSemName || student.semester;
      const semIdx = getSemesterIndex(
        resolvedSemName,
        activeProgram?.term_labels
      );
      const validGrade: GradeScale = VALID_GRADES.has(g.letterGrade)
        ? (g.letterGrade as GradeScale)
        : "Not Graded";
      const matchedSub = subjectByCode.get(
        normalizeCourseCode(g.courseCode) || g.courseCode.trim().toUpperCase()
      );
      const safeCredits = resolveSafeCredits(
        g.credits,
        matchedSub?.credit,
        isGpa5 ? 0 : 3.0
      );
      const isOptionalSubject = Boolean(
        g.isOptionalSubject ?? matchedSub?.is_optional_subject
      );
      const passedComponents =
        validGrade !== "Not Graded" &&
        validGrade !== "F" &&
        g.gpa > 0 &&
        g.cqPassed !== false &&
        g.mcqPassed !== false &&
        g.practicalPassed !== false;

      const rawExamTermId = g.examTermId?.trim() || null;
      const rawExamTermName = g.examTermName?.trim() || null;
      const matchedById = rawExamTermId
        ? examTermLookup.byId.get(rawExamTermId)
        : undefined;
      const matchedByName =
        !rawExamTermId && rawExamTermName
          ? examTermLookup.byNameLower.get(rawExamTermName.toLowerCase())
          : undefined;
      const resolvedExamTermId = rawExamTermId || matchedByName?.id?.trim() || null;
      const resolvedExamTermName =
        matchedById?.name?.trim() ||
        matchedByName?.name?.trim() ||
        rawExamTermName ||
        null;

      return {
        code: g.courseCode,
        name: g.courseTitle || g.courseCode,
        instructor: g.instructorName || "Department Faculty",
        section: g.section || "Sec A",
        credits: safeCredits,
        grade: validGrade,
        gradePoint: validGrade === "Not Graded" ? 0 : g.gpa,
        status: g.isSubmitted ? "Completed" : "In Progress",
        semester: `sem-${semIdx}`,
        rawSemesterName:
          trimmedSemName ||
          activeProgram?.term_labels?.[semIdx - 1] ||
          student.semester ||
          null,
        examTermId: resolvedExamTermId,
        examTermName: resolvedExamTermName,
        isOptionalSubject,
        passedComponents,
        totalMarks: g.total,
      };
    });
  }, [
    activeProgram?.term_labels,
    examTermLookup,
    isGpa5,
    publishedLiveGrades,
    student.semester,
    subjectByCode,
  ]);

  const liveMilestones = useMemo<SemesterMilestone[]>(() => {
    const grouped = new Map<
      string,
      {
        semIdx: number;
        examTermId: string | null;
        examTermName: string | null;
        courses: ProgressCourseRecord[];
        rawTermName?: string;
      }
    >();
    const sems = adminService.getSemesters(student.departmentId || undefined);
    const semByOrder = new Map(sems.map((s) => [s.order_index, s.name]));

    for (const c of activeCourseDatabase) {
      const idx = Math.max(1, parseInt(c.semester.replace("sem-", ""), 10) || 1);
      const key = getCourseMilestoneKey(c);
      const entry = grouped.get(key);
      if (entry) {
        entry.courses.push(c);
        if (!entry.examTermId && c.examTermId) entry.examTermId = c.examTermId;
        if (!entry.examTermName && c.examTermName) entry.examTermName = c.examTermName;
      } else {
        grouped.set(key, {
          semIdx: idx,
          examTermId: c.examTermId ?? null,
          examTermName: c.examTermName ?? null,
          courses: [c],
          rawTermName:
            c.rawSemesterName?.trim() ||
            semByOrder.get(idx) ||
            activeProgram?.term_labels?.[idx - 1],
        });
      }
    }

    const sortedEntries = Array.from(grouped.entries()).sort(([, a], [, b]) => {
      if (a.semIdx !== b.semIdx) return a.semIdx - b.semIdx;
      return (a.examTermName || "").localeCompare(b.examTermName || "");
    });

    const termGpas: number[] = [];
    let cumWeightedPoints = 0;
    let cumCredits = 0;
    const milestones: SemesterMilestone[] = [];

    for (const [key, bucket] of sortedEntries) {
      const { semIdx, examTermName, courses, rawTermName } = bucket;
      const graded = courses.filter((c) => c.grade !== "Not Graded");
      const termCredits = courses.reduce((s, c) => s + c.credits, 0);

      const evalSummary =
        graded.length > 0
          ? evaluateTabulationStudent(
              graded.map((c) => ({
                courseCode: c.code,
                courseTitle: c.name,
                totalMarks: c.totalMarks ?? 0,
                gpa: c.gradePoint,
                credits: c.credits,
                letterGrade: c.grade,
                isOptionalSubject: Boolean(c.isOptionalSubject),
                passedComponents: c.passedComponents !== false,
              })),
              gradingScale
            )
          : null;

      const sgpa = evalSummary ? evalSummary.finalGpa : 0;
      let cgpa = 0;
      if (isGpa5) {
        if (evalSummary) termGpas.push(sgpa);
        cgpa =
          termGpas.length > 0
            ? Number(
                (
                  termGpas.reduce((sum, g) => sum + g, 0) / termGpas.length
                ).toFixed(2)
              )
            : 0;
      } else {
        const gradedCredits = graded.reduce((s, c) => s + c.credits, 0);
        cumWeightedPoints += graded.reduce((s, c) => s + c.gradePoint * c.credits, 0);
        cumCredits += gradedCredits;
        cgpa =
          cumCredits > 0 ? Number((cumWeightedPoints / cumCredits).toFixed(2)) : 0;
      }

      const baseLabel =
        rawTermName ||
        (isSchoolOrCollege
          ? `${terminology.termLabel} ${semIdx}`
          : formatYearSemester(formatOrdinalSemester(semIdx)));
      const label = examTermName ? `${baseLabel} · ${examTermName}` : baseLabel;

      milestones.push({
        id: key,
        termName: label,
        termShort: examTermName
          ? `${isSchoolOrCollege ? baseLabel : `Sem ${semIdx}`} · ${examTermName}`
          : isSchoolOrCollege
          ? baseLabel
          : `Sem ${semIdx}`,
        academicYear: student.batch || "Current Cycle",
        sgpa,
        cgpa,
        credits: termCredits,
        ranking:
          evalSummary && !evalSummary.isPass
            ? "Retake / Probation"
            : sgpa >= (isGpa5 ? 4.5 : 3.5)
            ? "Honors Track"
            : "Active Standing",
        isProjected: courses.every((c) => c.status === "In Progress"),
      });
    }
    return milestones;
  }, [
    activeCourseDatabase,
    activeProgram?.term_labels,
    gradingScale,
    isGpa5,
    isSchoolOrCollege,
    student.batch,
    student.departmentId,
    terminology.termLabel,
  ]);

  const liveSemesterTabs = useMemo<ProgressSemesterTab[]>(() => {
    const totalCr = activeCourseDatabase.reduce((s, c) => s + c.credits, 0);
    const tabs: ProgressSemesterTab[] = [
      {
        id: "all",
        label: isGpa5 ? "All Subjects" : "All Courses",
        pill: isGpa5
          ? `${activeCourseDatabase.length} Subj`
          : `${totalCr.toFixed(1)} Cr`,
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
  }, [activeCourseDatabase, isGpa5, liveMilestones]);

  const [selectedSemesterTab, setSelectedSemesterTab] = useState<string>(() =>
    "all"
  );
  const [searchFilter, setSearchFilter] = useState<string>("");

  const [isSimulatorOpen, setIsSimulatorOpen] = useState<boolean>(false);
  const [isTranscriptOpen, setIsTranscriptOpen] = useState<boolean>(false);
  const [transcriptSemester, setTranscriptSemester] = useState<string>("all");
  const [simGradeOverrides, setSimGradeOverrides] = useState<Record<string, GradeScale>>({});

  const baselineSimCourses = useMemo<SimCourse[]>(() => {
    void metaTick;
    const deptSubjects = adminService.getSubjects(student.departmentId || undefined);
    const sems = adminService.getSemesters(student.departmentId || undefined);
    const currentSemIdx = getSemesterIndex(
      student.semester,
      activeProgram?.term_labels
    );
    const matchingSemIds = new Set(
      sems
        .filter(
          (s) =>
            s.order_index === currentSemIdx ||
            s.name.trim().toLowerCase() === (student.semester || "").trim().toLowerCase()
        )
        .map((s) => s.id)
    );
    const currentSubjects = deptSubjects.filter(
      (s) => matchingSemIds.size === 0 || matchingSemIds.has(s.semester_id)
    );
    const source = currentSubjects.length > 0 ? currentSubjects : deptSubjects;
    if (source.length > 0) {
      const dedupedSource = new Map<string, (typeof source)[number]>();
      for (const s of source) {
        const key = normalizeCourseCode(s.code) || s.code.trim().toUpperCase();
        dedupedSource.set(key, s);
      }
      const uniqueSubjects = Array.from(dedupedSource.values());
      const selectedSubjects = isGpa5
        ? uniqueSubjects
        : uniqueSubjects.slice(0, 8);
      return selectedSubjects.map((s) => ({
        code: s.code,
        name: s.title,
        credits: resolveSafeCredits(s.credit, undefined, isGpa5 ? 0 : 3.0),
        grade: "A" as GradeScale,
        isOptionalSubject: Boolean(s.is_optional_subject),
      }));
    }
    const dedupedCourses = new Map<string, SimCourse>();
    for (const c of activeCourseDatabase) {
      const key = normalizeCourseCode(c.code) || c.code.trim().toUpperCase();
      dedupedCourses.set(key, {
        code: c.code,
        name: c.name,
        credits: c.credits,
        grade: c.grade === "Not Graded" ? ("A" as GradeScale) : c.grade,
        isOptionalSubject: Boolean(c.isOptionalSubject),
      });
    }
    return Array.from(dedupedCourses.values());
  }, [
    activeCourseDatabase,
    activeProgram?.term_labels,
    isGpa5,
    metaTick,
    student.departmentId,
    student.semester,
  ]);

  const simCourses = useMemo<SimCourse[]>(
    () =>
      baselineSimCourses.map((c) => {
        const codeKey = normalizeCourseCode(c.code) || c.code.trim().toUpperCase();
        return {
          ...c,
          grade: simGradeOverrides[codeKey] ?? simGradeOverrides[c.code] ?? c.grade,
        };
      }),
    [baselineSimCourses, simGradeOverrides]
  );

  const filteredCourses = useMemo(() => {
    return activeCourseDatabase.filter((c) => {
      const milestoneKey = getCourseMilestoneKey(c);
      const matchSemester =
        selectedSemesterTab === "all" ||
        milestoneKey === selectedSemesterTab ||
        c.semester === selectedSemesterTab;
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
    return activeCourseDatabase.filter((c) => {
      const milestoneKey = getCourseMilestoneKey(c);
      return milestoneKey === transcriptSemester || c.semester === transcriptSemester;
    });
  }, [activeCourseDatabase, transcriptSemester]);

  const liveSummaryMetrics = useMemo(() => {
    const graded = activeCourseDatabase.filter((c) => c.grade !== "Not Graded");
    const inProgress = activeCourseDatabase.filter((c) => c.status === "In Progress");
    const scaleEval = evaluateStudentGradesByScale(
      publishedLiveGrades,
      deptSubjects,
      gradingScale,
      {
        fallbackSemesterName: student.semester,
        examTerms: liveExamTerms,
      }
    );

    if (isGpa5) {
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
        cgpa: scaleEval.finalGpa,
        completedCredits: 0,
        totalCredits: 0,
        subjectsEvaluated: graded.length,
        totalSubjects: activeCourseDatabase.length,
        averagePercentage: avgPct,
        activeCredits: 0,
        activeCourseCount: activeCourseDatabase.length,
        passedCourseCount: scaleEval.passedSubjectsCount,
      };
    }

    const activeCredits = inProgress.reduce((sum, c) => sum + c.credits, 0);
    const deptSems = adminService.getDepartmentSemesterCount(
      student.departmentId || student.departmentCode
    );
    return {
      cgpa: scaleEval.finalGpa,
      completedCredits: scaleEval.completedCredits,
      totalCredits: deptSems * 18,
      subjectsEvaluated: graded.length,
      totalSubjects: activeCourseDatabase.length,
      averagePercentage:
        scaleEval.finalGpa > 0
          ? Math.min(100, Number(((scaleEval.finalGpa / 4) * 100).toFixed(1)))
          : 0,
      activeCredits,
      activeCourseCount: inProgress.length || activeCourseDatabase.length,
      passedCourseCount: scaleEval.passedSubjectsCount,
    };
  }, [
    activeCourseDatabase,
    deptSubjects,
    gradingScale,
    isGpa5,
    liveExamTerms,
    publishedLiveGrades,
    student.departmentCode,
    student.departmentId,
    student.semester,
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
    return liveMilestones.find((m) => m.id === transcriptSemester);
  }, [liveMilestones, transcriptSemester]);

  const tableSummary = useMemo(() => {
    const graded = filteredCourses.filter((c) => c.grade !== "Not Graded");
    const totalCredits = filteredCourses.reduce((acc, c) => acc + c.credits, 0);
    if (graded.length === 0) {
      return { totalCredits, sgpa: "0.00" };
    }
    if (isGpa5) {
      const termGroups = new Map<string, typeof graded>();
      for (const c of graded) {
        const key = getCourseMilestoneKey(c);
        const bucket = termGroups.get(key);
        if (bucket) bucket.push(c);
        else termGroups.set(key, [c]);
      }
      const termSummaries = Array.from(termGroups.values()).map((entries) =>
        evaluateTabulationStudent(
          entries.map((c) => ({
            courseCode: c.code,
            courseTitle: c.name,
            totalMarks: c.totalMarks ?? 0,
            gpa: c.gradePoint,
            credits: c.credits,
            letterGrade: c.grade,
            isOptionalSubject: Boolean(c.isOptionalSubject),
            passedComponents: c.passedComponents !== false,
          })),
          "gpa_5"
        )
      );
      const sgpa =
        termSummaries.length > 0
          ? (
              termSummaries.reduce((sum, s) => sum + s.finalGpa, 0) /
              termSummaries.length
            ).toFixed(2)
          : "0.00";
      return { totalCredits, sgpa };
    }

    const summary = evaluateTabulationStudent(
      graded.map((c) => ({
        courseCode: c.code,
        courseTitle: c.name,
        totalMarks: c.totalMarks ?? 0,
        gpa: c.gradePoint,
        credits: c.credits,
        letterGrade: c.grade,
        isOptionalSubject: Boolean(c.isOptionalSubject),
        passedComponents: c.passedComponents !== false,
      })),
      "cgpa_4"
    );
    return { totalCredits, sgpa: summary.finalGpa.toFixed(2) };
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

    const pastCgpa = liveSummaryMetrics.cgpa;

    if (isGpa5) {
      const simEval = evaluateGpa5Simulation(
        simCourses,
        liveMilestones.length,
        pastCgpa
      );
      const cgpaDelta = simEval.simulatedCGPA - pastCgpa;
      return {
        termCredits,
        projectedSGPA: simEval.projectedSGPA.toFixed(2),
        simulatedCGPA: simEval.simulatedCGPA.toFixed(2),
        cgpaDelta: (cgpaDelta >= 0 ? "+" : "") + cgpaDelta.toFixed(2),
        isPositive: cgpaDelta >= 0,
      };
    }

    const projectedSGPA = termCredits > 0 ? termPoints / termCredits : 0;
    const pastCredits = liveSummaryMetrics.completedCredits;
    const totalCreditsAfterTerm = pastCredits + termCredits;
    const simulatedCGPA =
      totalCreditsAfterTerm > 0
        ? (pastCredits * pastCgpa + termPoints) / totalCreditsAfterTerm
        : 0;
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
    isGpa5,
    liveMilestones.length,
    liveSummaryMetrics.cgpa,
    liveSummaryMetrics.completedCredits,
    simCourses,
  ]);

  const updateSimGrade = useCallback(
    (index: number, newGrade: GradeScale) => {
      const target = simCourses[index];
      if (!target) return;
      const codeKey =
        normalizeCourseCode(target.code) || target.code.trim().toUpperCase();
      setSimGradeOverrides((prev) => ({ ...prev, [codeKey]: newGrade }));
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
                  ? `${t.student.progressTitle} & Result Sheet`
                  : `${t.student.progressTitle} & Degree Audit`}
              </h1>
              <span className="px-2 py-0.5 rounded-full bg-brand-soft text-brand border border-brand/25 text-xs font-sans font-semibold tabular-nums">
                {student.batch}
              </span>
              <span className="px-2 py-0.5 rounded-full bg-surface-2 text-fg-muted border border-line text-xs font-sans font-semibold tabular-nums">
                {isGpa5 ? "BD Board · GPA 5.00" : "UGC · CGPA 4.00"}
              </span>
            </div>
            <p className="text-xs text-fg-muted mt-0.5 font-sans">
              {student.programName || `${terminology.unitLabel}: ${student.departmentName}`}{" "}
              •{" "}
              <span className="text-fg font-semibold">
                {terminology.studentIdLabel}:{" "}
                <span className="font-mono">
                  {student.studentId}
                </span>
              </span>{" "}
              • {student.semester} Active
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
              {isGpa5 ? `Subject ${t.student.gpaSimulator}` : t.student.gpaSimulator}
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
        termLabel={student.semester}
        isDemoMode={false}
        activeCredits={liveSummaryMetrics.activeCredits}
        activeCourseCount={liveSummaryMetrics.activeCourseCount}
        passedCourseCount={liveSummaryMetrics.passedCourseCount}
        latestTermSgpa={latestMilestone?.sgpa ?? null}
        latestTermDelta={latestTermDelta}
        latestTermLabel={latestMilestone?.termShort}
      />

      <SemesterProgressionChart
        onSelectSemester={setSelectedSemesterTab}
        milestones={liveMilestones}
        gradingScale={gradingScale}
        isDemoMode={false}
      />

      <CourseBreakdownTable
        selectedSemesterTab={selectedSemesterTab}
        searchFilter={searchFilter}
        filteredCourses={filteredCourses}
        tableSummary={tableSummary}
        semesterTabs={liveSemesterTabs}
        isDemoMode={false}
        gradingScale={gradingScale}
        courseLabel={terminology.courseLabel}
        termLabel={terminology.termLabel}
        onSelectSemesterTab={setSelectedSemesterTab}
        onSearchFilterChange={setSearchFilter}
        onOpenTranscript={() => setIsTranscriptOpen(true)}
      />

      <GpaSimulatorModal
        isOpen={isSimulatorOpen}
        simCourses={simCourses}
        simulationResults={simulationResults}
        baseCredits={
          isGpa5
            ? liveSummaryMetrics.subjectsEvaluated
            : liveSummaryMetrics.completedCredits
        }
        currentCgpa={liveSummaryMetrics.cgpa}
        termLabel={student.semester}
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
        milestones={liveMilestones}
        isHoldRestricted={hasAnyHold}
        holdReason={holdReason}
        studentName={student.name}
        studentId={student.studentId}
        programName={student.programName || student.departmentName}
        departmentName={student.departmentName}
        cgpa={liveSummaryMetrics.cgpa}
        gradingScale={gradingScale}
        studentIdLabel={terminology.studentIdLabel}
        termLabel={terminology.termLabel}
        termLabelPlural={terminology.termLabelPlural}
        termLabels={activeProgram?.term_labels}
        courseLabel={terminology.courseLabel}
        onClose={() => setIsTranscriptOpen(false)}
        onSelectSemester={setTranscriptSemester}
        onPrint={handlePrintTranscript}
      />
    </div>
  );
}
