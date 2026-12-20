"use client";

import { useState, useMemo, useCallback, useEffect } from "react";
import { ShieldCheck, X, Lock } from "lucide-react";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import { resolveEffectiveGradingScale } from "@/lib/academicPrograms";
import { evaluateBdSubjectPass } from "@/lib/gradingEngine";
import { resolveProgramTerminology } from "@/lib/programTerminology";
import { normalizeCourseCode } from "@/components/advising/advisingData";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import { advisingService } from "@/lib/services/advisingService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import {
  isUuid,
  matchesSectionName,
  normalizeAttendanceSection,
  supabaseSyncBridge,
  type SyncStudentGradeRow,
} from "@/lib/supabase/syncBridge";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { Toast } from "@/components/ui";
import type { GradingScale } from "@/types/admin";
import {
  LIMITS,
  StudentMarkEntry,
  ScoreField,
  EditableScoreField,
  calculateGrade,
  resolveBdAssessmentLimits,
  type BdSplitPresetKey,
} from "@/components/teacher/grades/gradesData";
import { GradesOverviewRow } from "@/components/teacher/grades/GradesOverviewRow";
import { GradesMatrixTable } from "@/components/teacher/grades/GradesMatrixTable";
import {
  SubmitGradesModal,
  ImportCsvModal,
} from "@/components/teacher/grades/GradesModals";

export default function TeacherGradesPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [metaTick, setMetaTick] = useState(0);
  const [lockdownToastOpen, setLockdownToastOpen] = useState(false);

  const faculty = useMemo(() => {
    void metaTick;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects(),
      adminService.getPrograms()
    );
  }, [currentUser, isDemoMode, metaTick]);

  const dynamicCourseOptions = useMemo<readonly string[]>(() => {
    void metaTick;
    const subjects = adminService.getSubjects(faculty.departmentId || undefined);
    const mine = subjects.filter(
      (s) =>
        (faculty.id && s.assigned_teacher_id === faculty.id) ||
        faculty.courses.includes(s.code)
    );
    const pool = mine.length > 0 ? mine : subjects;
    if (pool.length === 0) return [];
    return pool.map((s) => `${s.code} • ${s.title}`);
  }, [faculty.courses, faculty.departmentId, faculty.id, metaTick]);

  const dynamicSemesterOptions = useMemo<readonly string[]>(() => {
    void metaTick;
    const labels = adminService.getDepartmentTermLabels(
      faculty.departmentId || faculty.departmentCode
    );
    return labels;
  }, [faculty.departmentCode, faculty.departmentId, metaTick]);

  const [rows, setRows] = useState<StudentMarkEntry[]>(() => []);
  const [searchQuery, setSearchQuery] = useState("");
  const [selectedCourseState, setSelectedCourseState] = useState<string>(
    () => dynamicCourseOptions[0] || ""
  );
  const [selectedSemesterState, setSelectedSemesterState] = useState<string>(
    () => dynamicSemesterOptions[0] || ""
  );
  const [selectedSectionState, setSelectedSectionState] = useState<string>("Section A");
  const [selectedExamTermId, setSelectedExamTermId] = useState<string>("");
  const [activeCellId, setActiveCellId] = useState<string>("stud-2-final");
  const [submitModalOpen, setSubmitModalOpen] = useState(false);
  const [isLocked, setIsLocked] = useState(false);

  const selectedCourse = dynamicCourseOptions.includes(selectedCourseState)
    ? selectedCourseState
    : dynamicCourseOptions[0] || "";
  const selectedSemester = dynamicSemesterOptions.includes(selectedSemesterState)
    ? selectedSemesterState
    : dynamicSemesterOptions[0] || "";

  const activeCourseCode = useMemo(
    () => selectedCourse.split(" • ")[0].trim(),
    [selectedCourse]
  );

  const dynamicSectionOptions = useMemo<string[]>(() => {
    void metaTick;
    const set = new Set<string>();
    const routines = adminService.getRoutines().filter(
      (r) => r.subject_code.trim().toUpperCase() === activeCourseCode.toUpperCase()
    );
    for (const r of routines) {
      if (r.section?.trim()) set.add(normalizeAttendanceSection(r.section));
    }
    const sections = bdEducationService.getSections(
      faculty.departmentId || undefined
    );
    for (const sec of sections) {
      if (sec.section_name?.trim()) set.add(normalizeAttendanceSection(sec.section_name));
    }
    if (set.size === 0) set.add("Section A");
    return Array.from(set);
  }, [activeCourseCode, faculty.departmentId, metaTick]);

  const selectedSection = dynamicSectionOptions.includes(selectedSectionState)
    ? selectedSectionState
    : dynamicSectionOptions[0] || "Section A";
  const activeCourseTitle = useMemo(
    () => selectedCourse.split(" • ")[1]?.trim() || activeCourseCode,
    [activeCourseCode, selectedCourse]
  );

  const activeCourseContext = useMemo(() => {
    void metaTick;
    const subjects = adminService.getSubjects();
    const departments = adminService.getDepartments();
    const programs = adminService.getPrograms();
    const subjectObj = subjects.find(
      (s) => s.code.toUpperCase() === activeCourseCode.toUpperCase()
    );
    const deptObj = departments.find(
      (d) => d.id === (subjectObj?.department_id || faculty.departmentId)
    );
    const programObj = programs.find(
      (p) =>
        p.id === (deptObj?.program_id || faculty.programId) ||
        p.slug === faculty.programSlug
    );
    const gradingScale: GradingScale = programObj
      ? resolveEffectiveGradingScale(programObj)
      : faculty.gradingScale;
    const terminology = resolveProgramTerminology(programObj);
    return { subjectObj, deptObj, programObj, gradingScale, terminology };
  }, [
    activeCourseCode,
    faculty.departmentId,
    faculty.gradingScale,
    faculty.programId,
    faculty.programSlug,
    metaTick,
  ]);

  const activeGradingScale = activeCourseContext.gradingScale;

  const [bdPresetOverrides, setBdPresetOverrides] = useState<
    Record<string, BdSplitPresetKey>
  >({});

  useEffect(() => {
    if (!activeCourseCode || typeof window === "undefined") return;
    try {
      const saved = window.localStorage.getItem(
        `unicampus:bd-split-preset:${activeCourseCode}`
      ) as BdSplitPresetKey | null;
      if (saved) {
        queueMicrotask(() => {
          setBdPresetOverrides((prev) =>
            prev[activeCourseCode] === saved
              ? prev
              : { ...prev, [activeCourseCode]: saved }
          );
        });
      }
    } catch {
      // ignore storage errors
    }
  }, [activeCourseCode]);

  const bdLimits = useMemo(
    () =>
      resolveBdAssessmentLimits({
        programTier:
          activeCourseContext.programObj?.tier_category ?? faculty.programTier,
        subjectType: activeCourseContext.subjectObj?.type,
        subjectTitle: activeCourseContext.subjectObj?.title || activeCourseTitle,
        overrideKey: bdPresetOverrides[activeCourseCode] ?? null,
      }),
    [
      activeCourseCode,
      activeCourseContext.programObj?.tier_category,
      activeCourseContext.subjectObj?.title,
      activeCourseContext.subjectObj?.type,
      activeCourseTitle,
      bdPresetOverrides,
      faculty.programTier,
    ]
  );

  const handleSelectBdPreset = useCallback(
    (key: BdSplitPresetKey) => {
      if (!activeCourseCode) return;
      setBdPresetOverrides((prev) => ({ ...prev, [activeCourseCode]: key }));
      try {
        window.localStorage.setItem(
          `unicampus:bd-split-preset:${activeCourseCode}`,
          key
        );
      } catch {
        // ignore storage errors
      }
    },
    [activeCourseCode]
  );

  const examTerms = useMemo(() => {
    void metaTick;
    return bdEducationService.getExamTerms(activeCourseContext.programObj?.slug);
  }, [activeCourseContext.programObj?.slug, metaTick]);

  const activeExamTerm = useMemo(() => {
    return (
      examTerms.find((t) => t.id === selectedExamTermId) || examTerms[0] || null
    );
  }, [examTerms, selectedExamTermId]);

  const examTermOptions = useMemo(
    () =>
      examTerms.map((t) => ({
        value: t.id,
        label: `${t.name}${t.is_locked ? " (Locked)" : ""}`,
      })),
    [examTerms]
  );

  const activeExamTermId = activeExamTerm?.id || "";
  const activeExamTermName = activeExamTerm?.name || "";
  const effectiveIsLocked =
    isLocked || Boolean(activeExamTerm?.is_locked) || isMaintenanceLocked;

  const [gradebookPolicy, setGradebookPolicy] = useState(() =>
    adminService.getGradebookPolicy(activeCourseCode)
  );
  const [submitSuccessToast, setSubmitSuccessToast] = useState(false);
  const [submitToastMessage, setSubmitToastMessage] = useState<string>("");
  const [submitToastTone, setSubmitToastTone] = useState<"success" | "danger">("success");
  const [importModalOpen, setImportModalOpen] = useState(false);
  const [currentPage, setCurrentPage] = useState(1);

  const computeGradeEntry = useCallback(
    (entry: StudentMarkEntry): StudentMarkEntry => {
      if (activeGradingScale === "gpa_5") {
        const classTest = bdLimits.classTest > 0 ? (entry.classTest ?? 0) : 0;
        const mcq = bdLimits.mcq > 0 ? (entry.mcq ?? 0) : 0;
        const cq = bdLimits.cq > 0 ? (entry.cq ?? 0) : 0;
        const practical = bdLimits.practical > 0 ? (entry.practical ?? 0) : 0;
        const evalRes = evaluateBdSubjectPass({
          cq,
          mcq,
          practical,
          classTest,
          cqMax: bdLimits.cq,
          mcqMax: bdLimits.mcq,
          practicalMax: bdLimits.practical,
          enforceSeparatePass: bdLimits.mcq > 0 || bdLimits.practical > 0,
        });
        return {
          ...entry,
          classTest,
          mcq,
          cq,
          practical,
          total: evalRes.total,
          gpa: evalRes.gpa,
          letterGrade: evalRes.letterGrade,
          cqPassed: evalRes.cqPassed,
          mcqPassed: evalRes.mcqPassed,
          practicalPassed: evalRes.practicalPassed,
        };
      }
      const total = Number(
        (
          entry.attendance +
          entry.quiz +
          entry.midterm +
          entry.lab +
          entry.final
        ).toFixed(1)
      );
      const { gpa, letter } = calculateGrade(total, activeGradingScale);
      return {
        ...entry,
        total,
        gpa,
        letterGrade: letter,
        cqPassed: true,
        mcqPassed: true,
        practicalPassed: true,
      };
    },
    [activeGradingScale, bdLimits]
  );

  const loadCourseRows = useCallback(
    async (courseCode: string) => {
      if (!courseCode) {
        setRows([]);
        return;
      }
      const termStorageSuffix = activeExamTermId || "default";
      const localKey = `unicampus:grades:${courseCode}:${selectedSection}:${termStorageSuffix}`;
      let localMap = new Map<string, StudentMarkEntry>();
      try {
        const raw = localStorage.getItem(localKey);
        if (raw) {
          const parsed = JSON.parse(raw) as StudentMarkEntry[];
          if (Array.isArray(parsed)) {
            localMap = new Map(parsed.map((r) => [r.studentId, r]));
          }
        }
      } catch {}

      const isRemoteLive = !isDemoMode && supabaseSyncBridge.isLive();
      let remoteGrades: SyncStudentGradeRow[] = [];
      if (isRemoteLive) {
        remoteGrades = await supabaseSyncBridge.fetchStudentGrades({
          courseCode,
          examTermId:
            activeExamTermId && isUuid(activeExamTermId)
              ? activeExamTermId
              : undefined,
        });
      } else {
        try {
          const allRaw = localStorage.getItem("unicampus:all-student-grades");
          if (allRaw) {
            const parsed = JSON.parse(allRaw) as SyncStudentGradeRow[];
            if (Array.isArray(parsed)) {
              const targetNorm =
                normalizeCourseCode(courseCode) || courseCode.trim().toUpperCase();
              remoteGrades = parsed.filter(
                (g) =>
                  (normalizeCourseCode(g.courseCode) || g.courseCode.trim().toUpperCase()) ===
                  targetNorm
              );
            }
          }
        } catch {}
      }
      const activeTermNameKey = activeExamTermName.trim().toLowerCase();
      const shouldFilterByTermName = Boolean(
        activeExamTermId && !isUuid(activeExamTermId) && activeTermNameKey
      );
      const sectionRemoteGrades = remoteGrades.filter((g) => {
        if (!matchesSectionName(g.section, selectedSection)) return false;
        if (!isRemoteLive && activeExamTermId && g.examTermId) {
          return g.examTermId.trim() === activeExamTermId.trim();
        }
        if (shouldFilterByTermName) {
          return (g.examTermName || "").trim().toLowerCase() === activeTermNameKey;
        }
        return true;
      });
      const scoreRemoteGrade = (g: SyncStudentGradeRow) =>
        (g.isSubmitted ? 100000 : 0) + Math.round((Number(g.total) || 0) * 100);
      const pickBetterGrade = (
        curr: SyncStudentGradeRow | undefined,
        next: SyncStudentGradeRow
      ) => {
        if (!curr) return next;
        const cScore = scoreRemoteGrade(curr);
        const nScore = scoreRemoteGrade(next);
        if (nScore !== cScore) return nScore > cScore ? next : curr;
        return curr;
      };
      const remoteByProfileId = new Map<string, SyncStudentGradeRow>();
      const remoteMap = new Map<string, SyncStudentGradeRow>();
      for (const g of sectionRemoteGrades) {
        if (g.studentProfileId) {
          remoteByProfileId.set(
            g.studentProfileId,
            pickBetterGrade(remoteByProfileId.get(g.studentProfileId), g)
          );
        }
        if (g.studentId) {
          remoteMap.set(g.studentId, pickBetterGrade(remoteMap.get(g.studentId), g));
        }
      }

      const resolvedTermName = selectedSemester.includes("•")
        ? selectedSemester.split("•").pop()!.trim()
        : selectedSemester.trim();

      const targetCourseNorm = normalizeCourseCode(courseCode) || courseCode.trim().toUpperCase();
      const approvedSubmissions = advisingService
        .getSubmissions()
        .filter(
          (sub) =>
            sub.status === "approved" &&
            sub.items.some(
              (item) =>
                (normalizeCourseCode(item.courseCode) || item.courseCode.trim().toUpperCase()) ===
                  targetCourseNorm && matchesSectionName(item.sectionId, selectedSection)
            )
        );
      const enrolledAdvisingIds = new Set(
        approvedSubmissions.map((sub) => sub.studentId.trim().toLowerCase())
      );

      const approvedDeptStudents = adminService
        .getProfiles()
        .filter((p) => {
          if (
            p.role !== "student" ||
            !p.is_approved ||
            p.account_status === "rejected" ||
            p.account_status === "suspended"
          ) {
            return false;
          }
          if (
            faculty.departmentId &&
            p.department_id &&
            p.department_id !== faculty.departmentId
          ) {
            return false;
          }
          return true;
        });

      const deptStudents = approvedDeptStudents.filter((p) => {
        const sid = p.student_id || "";
        if (remoteByProfileId.has(p.id) || remoteMap.has(sid)) return true;
        if (enrolledAdvisingIds.size > 0) {
          return Boolean(sid && enrolledAdvisingIds.has(sid.trim().toLowerCase()));
        }
        const termMatches =
          !resolvedTermName ||
          !p.semester_name ||
          p.semester_name.toLowerCase() === resolvedTermName.toLowerCase();
        const sectionMatches = matchesSectionName(p.section_name, selectedSection);
        return termMatches && sectionMatches;
      });

      const built: StudentMarkEntry[] = deptStudents.map((st, idx) => {
        const sid = st.student_id || `STU-${String(idx + 1).padStart(4, "0")}`;
        const remote = remoteByProfileId.get(st.id) || remoteMap.get(sid);
        const local = localMap.get(sid);
        if (!isRemoteLive && local) return computeGradeEntry(local);
        if (remote) {
          return computeGradeEntry({
            id: st.id,
            name: st.full_name,
            studentId: sid,
            attendance: remote.attendance,
            quiz: remote.quiz,
            midterm: remote.midterm,
            lab: remote.lab,
            final: remote.finalExam,
            classTest: remote.classTestMarks ?? 0,
            mcq: remote.mcqMarks ?? 0,
            cq: remote.cqMarks ?? 0,
            practical: remote.practicalMarks ?? 0,
            total: remote.total,
            gpa: remote.gpa,
            letterGrade: remote.letterGrade,
            cqPassed: remote.cqPassed,
            mcqPassed: remote.mcqPassed,
            practicalPassed: remote.practicalPassed,
          });
        }
        if (local) return computeGradeEntry(local);
        return computeGradeEntry({
          id: st.id,
          name: st.full_name,
          studentId: sid,
          attendance: 0,
          quiz: 0,
          midterm: 0,
          lab: 0,
          final: 0,
          classTest: 0,
          mcq: 0,
          cq: 0,
          practical: 0,
          total: 0,
          gpa: 0,
          letterGrade: "F",
        });
      });

      setRows(built);
    },
    [
      activeExamTermId,
      activeExamTermName,
      computeGradeEntry,
      faculty.departmentId,
      isDemoMode,
      selectedSection,
      selectedSemester,
    ]
  );

  useEffect(() => {
    void Promise.all([
      adminService.hydrateFromSupabase(),
      bdEducationService.hydrateFromSupabase(),
      advisingService.hydrateFromSupabase(),
    ]).then(() => setMetaTick((v) => v + 1));
    const bump = () => setMetaTick((v) => v + 1);
    window.addEventListener("unicampus:departments-updated", bump);
    window.addEventListener("unicampus:profiles-updated", bump);
    window.addEventListener("unicampus:advising-updated", bump);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    return () => {
      window.removeEventListener("unicampus:departments-updated", bump);
      window.removeEventListener("unicampus:profiles-updated", bump);
      window.removeEventListener("unicampus:advising-updated", bump);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
    };
  }, []);

  useEffect(() => {
    queueMicrotask(() => {
      void loadCourseRows(activeCourseCode);
    });
  }, [activeCourseCode, loadCourseRows, metaTick]);

  useEffect(() => {
    const syncPolicy = () => {
      const p = adminService.getGradebookPolicy(activeCourseCode);
      setGradebookPolicy(p);
      setIsLocked(p.is_locked);
    };
    syncPolicy();

    window.addEventListener("unicampus:gradebook-policy-updated", syncPolicy);
    window.addEventListener("storage", syncPolicy);
    return () => {
      window.removeEventListener("unicampus:gradebook-policy-updated", syncPolicy);
      window.removeEventListener("storage", syncPolicy);
    };
  }, [activeCourseCode]);

  const outOfRangeErrors = useMemo(() => {
    let count = 0;
    rows.forEach((r) => {
      if (activeGradingScale === "gpa_5") {
        const ct = r.classTest ?? 0;
        const mcq = r.mcq ?? 0;
        const cq = r.cq ?? 0;
        const prac = r.practical ?? 0;
        if (ct < 0 || ct > bdLimits.classTest) count++;
        if (mcq < 0 || mcq > bdLimits.mcq) count++;
        if (cq < 0 || cq > bdLimits.cq) count++;
        if (prac < 0 || prac > bdLimits.practical) count++;
      } else {
        if (r.attendance < 0 || r.attendance > LIMITS.attendance) count++;
        if (r.quiz < 0 || r.quiz > LIMITS.quiz) count++;
        if (r.midterm < 0 || r.midterm > LIMITS.midterm) count++;
        if (r.lab < 0 || r.lab > LIMITS.lab) count++;
        if (r.final < 0 || r.final > LIMITS.final) count++;
      }
    });
    return count;
  }, [activeGradingScale, bdLimits, rows]);

  const handleScoreChange = useCallback(
    (id: string, field: ScoreField, rawVal: string) => {
      if (effectiveIsLocked) {
        if (isMaintenanceLocked) setLockdownToastOpen(true);
        return;
      }
      const num = parseFloat(rawVal);
      const parsed = isNaN(num) ? 0 : Number(num.toFixed(1));

      setRows((prev) => {
        const nextRows = prev.map((row) => {
          if (row.id !== id) return row;
          const updated = { ...row, [field]: parsed };
          return computeGradeEntry(updated);
        });
        try {
          localStorage.setItem(
            `unicampus:grades:${activeCourseCode}:${selectedSection}:${activeExamTermId || "default"}`,
            JSON.stringify(nextRows)
          );
        } catch {}
        return nextRows;
      });
    },
    [
      activeCourseCode,
      activeExamTermId,
      computeGradeEntry,
      effectiveIsLocked,
      isMaintenanceLocked,
      selectedSection,
    ]
  );

  const handleScoreKeyDown = useCallback(
    (
      e: React.KeyboardEvent<HTMLInputElement>,
      id: string,
      field: EditableScoreField,
      currentVal: number
    ) => {
      if (effectiveIsLocked) return;
      const maxForField =
        field === "classTest"
          ? bdLimits.classTest
          : field === "mcq"
          ? bdLimits.mcq
          : field === "cq"
          ? bdLimits.cq
          : field === "practical"
          ? bdLimits.practical
          : LIMITS[field];
      if (e.key === "ArrowUp") {
        e.preventDefault();
        const nextVal = Math.min(
          maxForField,
          Number((currentVal + 0.5).toFixed(1))
        );
        handleScoreChange(id, field, nextVal.toString());
      } else if (e.key === "ArrowDown") {
        e.preventDefault();
        const nextVal = Math.max(0, Number((currentVal - 0.5).toFixed(1)));
        handleScoreChange(id, field, nextVal.toString());
      }
    },
    [bdLimits, effectiveIsLocked, handleScoreChange]
  );

  const handleSearchChange = useCallback((q: string) => {
    setSearchQuery(q);
    setCurrentPage(1);
  }, []);

  const filteredRows = useMemo(() => {
    if (!searchQuery.trim()) return rows;
    const q = searchQuery.toLowerCase();
    return rows.filter(
      (r) =>
        r.name.toLowerCase().includes(q) ||
        r.studentId.toLowerCase().includes(q)
    );
  }, [rows, searchQuery]);

  const pageSize = 5;
  const totalPages = Math.max(1, Math.ceil(filteredRows.length / pageSize));
  const paginatedRows = useMemo(() => {
    return filteredRows.slice((currentPage - 1) * pageSize, currentPage * pageSize);
  }, [filteredRows, currentPage, pageSize]);

  const persistGradesToBackend = useCallback(
    async (entries: StudentMarkEntry[], submitted: boolean): Promise<boolean> => {
      const subjectObj = adminService
        .getSubjects()
        .find((s) => s.code.toUpperCase() === activeCourseCode.toUpperCase());
      const resolvedTermName = selectedSemester.includes("•")
        ? selectedSemester.split("•").pop()!.trim()
        : selectedSemester.trim() || "1st Semester";
      const normalizedExamTermId =
        activeExamTerm && isUuid(activeExamTerm.id) ? activeExamTerm.id : null;
      const allProfiles = adminService.getProfiles();
      const syncRows: SyncStudentGradeRow[] = entries.map((r) => {
        const studentProfile = allProfiles.find(
          (p) =>
            p.id === r.id ||
            (r.studentId &&
              p.student_id?.trim().toLowerCase() ===
                r.studentId.trim().toLowerCase())
        );
        return {
          studentId: r.studentId,
          studentProfileId: r.id,
          studentName: r.name,
          departmentId:
            studentProfile?.department_id ||
            subjectObj?.department_id ||
            faculty.departmentId ||
            null,
        semesterName: resolvedTermName,
        courseCode: activeCourseCode,
        courseTitle: subjectObj?.title || activeCourseTitle,
        credits:
          typeof subjectObj?.credit === "number" &&
          Number.isFinite(subjectObj.credit) &&
          subjectObj.credit >= 0
            ? subjectObj.credit
            : activeGradingScale === "gpa_5"
            ? 0
            : 3.0,
        section: selectedSection,
        instructorName: faculty.name,
        gradingScale: activeGradingScale,
        attendance: r.attendance,
        quiz: r.quiz,
        midterm: r.midterm,
        lab: r.lab,
        finalExam: r.final,
        cqMarks: r.cq ?? 0,
        mcqMarks: r.mcq ?? 0,
        practicalMarks: r.practical ?? 0,
        classTestMarks: r.classTest ?? 0,
        total: r.total,
        gpa: r.gpa,
        letterGrade: r.letterGrade,
        isSubmitted: submitted,
        examTermId: normalizedExamTermId,
        examTermName: activeExamTerm?.name ?? null,
        isOptionalSubject: Boolean(subjectObj?.is_optional_subject),
        cqPassed: r.cqPassed ?? true,
          mcqPassed: r.mcqPassed ?? true,
          practicalPassed: r.practicalPassed ?? true,
        };
      });

      try {
        localStorage.setItem(
          `unicampus:grades:${activeCourseCode}:${selectedSection}:${activeExamTerm?.id || "default"}`,
          JSON.stringify(entries)
        );
        const existingAllRaw = localStorage.getItem("unicampus:all-student-grades");
        const existingAll: SyncStudentGradeRow[] = existingAllRaw
          ? JSON.parse(existingAllRaw)
          : [];
        const targetCourseKey =
          normalizeCourseCode(activeCourseCode) ||
          activeCourseCode.trim().toUpperCase();
        const targetSemesterKey = resolvedTermName.trim().toLowerCase();
        const targetTermNameKey = (activeExamTerm?.name || "").trim().toLowerCase();
        const filtered = existingAll.filter((g) => {
          const gCourseKey =
            normalizeCourseCode(g.courseCode) || g.courseCode.trim().toUpperCase();
          if (gCourseKey !== targetCourseKey) return true;
          if (!matchesSectionName(g.section, selectedSection)) return true;
          const gSemKey = (g.semesterName || "").trim().toLowerCase();
          if (gSemKey && gSemKey !== targetSemesterKey) return true;
          const gTermId = g.examTermId?.trim() || null;
          const gTermNameKey = (g.examTermName || "").trim().toLowerCase();
          if (normalizedExamTermId) {
            return gTermId !== normalizedExamTermId;
          }
          return !(gTermId === null && gTermNameKey === targetTermNameKey);
        });
        localStorage.setItem(
          "unicampus:all-student-grades",
          JSON.stringify([...syncRows, ...filtered])
        );
        window.dispatchEvent(new Event("unicampus:grades-updated"));
      } catch {}

      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        return await supabaseSyncBridge.upsertStudentGradesBatch(syncRows);
      }
      return true;
    },
    [
      activeCourseCode,
      activeCourseTitle,
      activeExamTerm,
      activeGradingScale,
      faculty.departmentId,
      faculty.name,
      isDemoMode,
      selectedSection,
      selectedSemester,
    ]
  );

  const handleDownloadDraft = useCallback(() => {
    if (!effectiveIsLocked) {
      persistGradesToBackend(rows, false);
    }
    const headers =
      activeGradingScale === "gpa_5"
        ? `Roll No,Student Name,Class Test (${bdLimits.classTest}),MCQ (${bdLimits.mcq}),CQ Written (${bdLimits.cq}),Practical (${bdLimits.practical}),Total (100),GPA (5.00),Letter Grade\n`
        : "Student ID,Student Name,Attendance (10),Quiz (10),Midterm (25),Lab (15),Final (40),Total (100),GPA,Letter Grade\n";
    const body = rows
      .map((r) =>
        activeGradingScale === "gpa_5"
          ? `"${r.studentId}","${r.name}",${r.classTest ?? 0},${r.mcq ?? 0},${r.cq ?? 0},${r.practical ?? 0},${r.total},${r.gpa.toFixed(2)},"${r.letterGrade}"`
          : `"${r.studentId}","${r.name}",${r.attendance},${r.quiz},${r.midterm},${r.lab},${r.final},${r.total},${r.gpa.toFixed(2)},"${r.letterGrade}"`
      )
      .join("\n");
    const blob = new Blob([headers + body], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `${activeCourseCode}_Marks_Draft.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
  }, [
    activeCourseCode,
    activeGradingScale,
    bdLimits,
    effectiveIsLocked,
    persistGradesToBackend,
    rows,
  ]);

  const handleLockAndSubmit = useCallback(async () => {
    if (isMaintenanceLocked) {
      setLockdownToastOpen(true);
      setSubmitModalOpen(false);
      return;
    }
    const ok = await persistGradesToBackend(rows, true);
    if (!ok) {
      setSubmitModalOpen(false);
      setSubmitToastTone("danger");
      setSubmitToastMessage(
        "Failed to save grades to the server. Please check your connection or permissions and retry."
      );
      setSubmitSuccessToast(true);
      setTimeout(() => setSubmitSuccessToast(false), 5000);
      return;
    }
    if (currentUser?.role === "admin") {
      adminService.setGradebookLock(
        activeCourseCode,
        true,
        faculty.name,
        faculty.departmentId || ""
      );
      setIsLocked(true);
    }
    setSubmitModalOpen(false);
    setSubmitToastTone("success");
    setSubmitToastMessage(
      activeExamTerm
        ? activeExamTerm.is_published
          ? `Marks submitted & live on Student Portal (${activeExamTerm.name}).`
          : `Marks submitted for ${activeExamTerm.name}. Waiting for Admin to publish the exam term.`
        : "Marks submitted and transmitted to the Office of the Registrar."
    );
    setSubmitSuccessToast(true);
    setTimeout(() => setSubmitSuccessToast(false), 4500);
  }, [
    activeCourseCode,
    activeExamTerm,
    currentUser?.role,
    faculty.departmentId,
    faculty.name,
    isMaintenanceLocked,
    persistGradesToBackend,
    rows,
  ]);

  const handleImportCsvFile = useCallback(
    async (file: File) => {
      if (effectiveIsLocked) {
        if (isMaintenanceLocked) setLockdownToastOpen(true);
        return;
      }
      try {
        const text = await file.text();
        const lines = text
          .split(/\r?\n/)
          .map((l) => l.trim())
          .filter(Boolean);
        if (lines.length <= 1) return;
        const importedMap = new Map<string, Partial<StudentMarkEntry>>();
        for (const line of lines.slice(1)) {
          const cols = line.split(",").map((c) => c.replace(/^"|"$/g, "").trim());
          const sid = cols[0];
          if (!sid) continue;
          const hasNameCol = isNaN(parseFloat(cols[1]));
          const offset = hasNameCol ? 2 : 1;
          if (activeGradingScale === "gpa_5") {
            const activeFields: Array<{
              key: "classTest" | "mcq" | "cq" | "practical";
              max: number;
            }> = [
              { key: "classTest", max: bdLimits.classTest },
              { key: "mcq", max: bdLimits.mcq },
              { key: "cq", max: bdLimits.cq },
              { key: "practical", max: bdLimits.practical },
            ];
            const nonZeroFields = activeFields.filter((f) => f.max > 0);
            const numericColsCount = cols.length - offset;
            // Support both full 4-column BD CSV and compact active-only BD CSV
            const fieldsToRead =
              numericColsCount >= 4 ? activeFields : nonZeroFields;
            const parsedEntry: Partial<StudentMarkEntry> = {
              classTest: 0,
              mcq: 0,
              cq: 0,
              practical: 0,
            };
            fieldsToRead.forEach((f, idx) => {
              const rawNum = parseFloat(cols[offset + idx] ?? "");
              parsedEntry[f.key] = Math.min(
                f.max,
                Math.max(0, Number.isFinite(rawNum) ? rawNum : 0)
              );
            });
            importedMap.set(sid.toLowerCase(), parsedEntry);
          } else {
            importedMap.set(sid.toLowerCase(), {
              attendance: Math.min(LIMITS.attendance, Math.max(0, parseFloat(cols[offset]) || 0)),
              quiz: Math.min(LIMITS.quiz, Math.max(0, parseFloat(cols[offset + 1]) || 0)),
              midterm: Math.min(LIMITS.midterm, Math.max(0, parseFloat(cols[offset + 2]) || 0)),
              lab: Math.min(LIMITS.lab, Math.max(0, parseFloat(cols[offset + 3]) || 0)),
              final: Math.min(LIMITS.final, Math.max(0, parseFloat(cols[offset + 4]) || 0)),
            });
          }
        }
        setRows((prev) => {
          const next = prev.map((r) => {
            const match = importedMap.get(r.studentId.toLowerCase());
            if (!match) return r;
            return computeGradeEntry({ ...r, ...match });
          });
          persistGradesToBackend(next, false);
          return next;
        });
        setImportModalOpen(false);
      } catch {}
    },
    [
      activeGradingScale,
      bdLimits,
      computeGradeEntry,
      effectiveIsLocked,
      isMaintenanceLocked,
      persistGradesToBackend,
    ]
  );

  const computedClassAvgGpa = useMemo(() => {
    if (rows.length === 0) return 0;
    return (
      rows.reduce((sum, r) => sum + (Number.isFinite(r.gpa) ? r.gpa : 0), 0) /
      rows.length
    );
  }, [rows]);

  return (
    <div className="w-full space-y-6 pb-20">
      {/* Toast Notification on Lock/Submit */}
      {submitSuccessToast && (
        <div
          className={`fixed top-20 right-4 sm:right-8 z-50 flex items-center gap-3 px-4 py-3 rounded-2xl bg-surface border shadow-xl max-w-[calc(100vw-2rem)] ${
            submitToastTone === "danger"
              ? "border-danger text-danger"
              : "border-success text-success"
          }`}
          role="status"
          aria-live="polite"
        >
          <ShieldCheck
            className={`w-5 h-5 shrink-0 ${
              submitToastTone === "danger" ? "text-danger" : "text-success"
            }`}
            aria-hidden="true"
          />
          <div className="text-xs text-fg">
            <span
              className={`font-semibold ${
                submitToastTone === "danger" ? "text-danger" : "text-success"
              }`}
            >
              {submitToastTone === "danger"
                ? "Submission Failed!"
                : "Marks Submitted!"}
            </span>{" "}
            {submitToastMessage ||
              "Gradebook transmitted to the Office of the Registrar."}
          </div>
          <button
            type="button"
            onClick={() => setSubmitSuccessToast(false)}
            className="text-fg-muted hover:text-fg ml-2 p-1 rounded-md cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            aria-label="Close Toast"
          >
            <X className="w-4 h-4" />
          </button>
        </div>
      )}

      {/* Official Registry Lock Banner */}
      {effectiveIsLocked && (
        <div className="p-4 rounded-2xl bg-warning-light border border-warning/30 flex items-center justify-between gap-3 text-xs">
          <div className="flex items-center gap-2.5 min-w-0">
            <div className="w-8 h-8 rounded-xl bg-warning text-on-brand flex items-center justify-center shrink-0">
              <Lock className="w-4 h-4" />
            </div>
            <div>
              <p className="font-semibold text-fg">
                Official Gradebook Locked • {selectedCourse} ({selectedSemester})
              </p>
              <p className="text-fg-muted font-sans mt-0.5">
                {isMaintenanceLocked
                  ? maintenanceReason
                  : activeExamTerm?.is_locked
                  ? `${activeExamTerm.name} has been locked by Academic Administration.`
                  : `Marks submission has been finalized and locked by ${
                      gradebookPolicy.locked_by || "Academic Administration"
                    }. Contact the Registrar to request evaluation amendments.`}
              </p>
            </div>
          </div>
          <span className="px-2.5 py-1 rounded-lg bg-surface border border-line font-mono font-semibold text-warning shrink-0">
            Read-Only
          </span>
        </div>
      )}

      {/* 1. TOP OVERVIEW & DISTRIBUTION ROW (65% / 35% SPLIT) */}
      <GradesOverviewRow
        selectedCourse={selectedCourse}
        onSelectCourse={setSelectedCourseState}
        selectedSemester={selectedSemester}
        onSelectSemester={setSelectedSemesterState}
        selectedSection={selectedSection}
        onSelectSection={setSelectedSectionState}
        sectionOptions={dynamicSectionOptions}
        enrolledCount={rows.length}
        rows={rows}
        courseOptions={dynamicCourseOptions}
        semesterOptions={dynamicSemesterOptions}
        examTermOptions={examTermOptions}
        selectedExamTermId={activeExamTerm?.id || ""}
        onSelectExamTerm={setSelectedExamTermId}
        gradingScale={activeGradingScale}
        bdLimits={bdLimits}
        bdPresetKey={bdLimits.key}
        onSelectBdPreset={handleSelectBdPreset}
      />

      {/* 2. SPREADSHEET-STYLE MARKS ENTRY MATRIX CARD */}
      <GradesMatrixTable
        gradingScale={activeGradingScale}
        bdLimits={bdLimits}
        studentIdLabel={activeCourseContext.terminology.studentIdLabel}
        totalRowsCount={rows.length}
        filteredRowsCount={filteredRows.length}
        paginatedRows={paginatedRows}
        searchQuery={searchQuery}
        onSearchChange={handleSearchChange}
        outOfRangeErrors={outOfRangeErrors}
        isLocked={effectiveIsLocked}
        activeCellId={activeCellId}
        onFocusCell={setActiveCellId}
        onScoreChange={handleScoreChange}
        onScoreKeyDown={handleScoreKeyDown}
        onOpenImport={() => {
          if (effectiveIsLocked) {
            if (isMaintenanceLocked) setLockdownToastOpen(true);
            return;
          }
          setImportModalOpen(true);
        }}
        onDownloadDraft={handleDownloadDraft}
        onOpenSubmit={() => {
          if (effectiveIsLocked) {
            if (isMaintenanceLocked) setLockdownToastOpen(true);
            return;
          }
          setSubmitModalOpen(true);
        }}
        currentPage={currentPage}
        pageSize={pageSize}
        totalPages={totalPages}
        onPageChange={setCurrentPage}
      />

      {/* 3. MODALS */}
      <SubmitGradesModal
        open={submitModalOpen}
        onClose={() => setSubmitModalOpen(false)}
        onConfirm={handleLockAndSubmit}
        selectedCourse={selectedCourse}
        selectedSemester={selectedSemester}
        enrolledCount={rows.length}
        instructorName={currentUser?.full_name || undefined}
        avgGpa={computedClassAvgGpa}
        gradingScale={activeGradingScale}
      />

      <ImportCsvModal
        open={importModalOpen}
        onClose={() => setImportModalOpen(false)}
        onImportFile={handleImportCsvFile}
        gradingScale={activeGradingScale}
        bdLimits={bdLimits}
      />

      <Toast
        open={lockdownToastOpen}
        tone="danger"
        message={maintenanceReason}
        onClose={() => setLockdownToastOpen(false)}
        durationMs={3500}
      />
    </div>
  );
}
