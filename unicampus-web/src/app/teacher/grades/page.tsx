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
  INITIAL_ROWS,
  LIMITS,
  BD_BOARD_LIMITS,
  ALL_SCORE_LIMITS,
  COURSE_OPTIONS,
  SEMESTER_OPTIONS,
  StudentMarkEntry,
  ScoreField,
  EditableScoreField,
  calculateGrade,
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
    if (isDemoMode) return COURSE_OPTIONS;
    const subjects = adminService.getSubjects(faculty.departmentId || undefined);
    const mine = subjects.filter(
      (s) =>
        (faculty.id && s.assigned_teacher_id === faculty.id) ||
        faculty.courses.includes(s.code)
    );
    const pool = mine.length > 0 ? mine : subjects;
    if (pool.length === 0) return COURSE_OPTIONS;
    return pool.map((s) => `${s.code} • ${s.title}`);
  }, [faculty.courses, faculty.departmentId, faculty.id, isDemoMode, metaTick]);

  const dynamicSemesterOptions = useMemo<readonly string[]>(() => {
    void metaTick;
    if (isDemoMode) return SEMESTER_OPTIONS;
    const labels = adminService.getDepartmentTermLabels(
      faculty.departmentId || faculty.departmentCode
    );
    return labels.length > 0 ? labels : SEMESTER_OPTIONS;
  }, [faculty.departmentCode, faculty.departmentId, isDemoMode, metaTick]);

  const [rows, setRows] = useState<StudentMarkEntry[]>(() =>
    isDemoMode ? INITIAL_ROWS : []
  );
  const [searchQuery, setSearchQuery] = useState("");
  const [selectedCourseState, setSelectedCourseState] = useState<string>(
    () => dynamicCourseOptions[0] || COURSE_OPTIONS[0]
  );
  const [selectedSemesterState, setSelectedSemesterState] = useState<string>(
    () => dynamicSemesterOptions[0] || SEMESTER_OPTIONS[0]
  );
  const [selectedSectionState, setSelectedSectionState] = useState<string>("Section A");
  const [selectedExamTermId, setSelectedExamTermId] = useState<string>("");
  const [activeCellId, setActiveCellId] = useState<string>("stud-2-final");
  const [submitModalOpen, setSubmitModalOpen] = useState(false);
  const [isLocked, setIsLocked] = useState(false);

  const selectedCourse = dynamicCourseOptions.includes(selectedCourseState)
    ? selectedCourseState
    : dynamicCourseOptions[0] || COURSE_OPTIONS[0];
  const selectedSemester = dynamicSemesterOptions.includes(selectedSemesterState)
    ? selectedSemesterState
    : dynamicSemesterOptions[0] || SEMESTER_OPTIONS[0];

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
  const effectiveIsLocked =
    isLocked || Boolean(activeExamTerm?.is_locked) || isMaintenanceLocked;

  const [gradebookPolicy, setGradebookPolicy] = useState(() =>
    adminService.getGradebookPolicy(activeCourseCode)
  );
  const [submitSuccessToast, setSubmitSuccessToast] = useState(false);
  const [importModalOpen, setImportModalOpen] = useState(false);
  const [currentPage, setCurrentPage] = useState(1);

  const computeGradeEntry = useCallback(
    (entry: StudentMarkEntry): StudentMarkEntry => {
      if (activeGradingScale === "gpa_5") {
        const classTest = entry.classTest ?? 0;
        const mcq = entry.mcq ?? 0;
        const cq = entry.cq ?? 0;
        const practical = entry.practical ?? 0;
        const evalRes = evaluateBdSubjectPass({
          cq,
          mcq,
          practical,
          classTest,
          cqMax: BD_BOARD_LIMITS.cq,
          mcqMax: BD_BOARD_LIMITS.mcq,
          practicalMax: BD_BOARD_LIMITS.practical,
          enforceSeparatePass: true,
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
    [activeGradingScale]
  );

  const loadCourseRows = useCallback(
    async (courseCode: string) => {
      if (isDemoMode) {
        setRows(
          INITIAL_ROWS.map((r) => {
            if (activeGradingScale !== "gpa_5") return r;
            const classTest = r.classTest ?? Math.min(BD_BOARD_LIMITS.classTest, r.quiz);
            const mcq = r.mcq ?? Math.min(BD_BOARD_LIMITS.mcq, Math.round(r.midterm * 1.1));
            const cq = r.cq ?? Math.min(BD_BOARD_LIMITS.cq, Math.round(r.final * 1.15));
            const practical = r.practical ?? Math.min(BD_BOARD_LIMITS.practical, Math.round(r.lab * 0.6));
            return computeGradeEntry({ ...r, classTest, mcq, cq, practical });
          })
        );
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

      const remoteGrades = await supabaseSyncBridge.fetchStudentGrades({
        courseCode,
        examTermId:
          activeExamTermId && isUuid(activeExamTermId)
            ? activeExamTermId
            : undefined,
      });
      const sectionRemoteGrades = remoteGrades.filter((g) =>
        matchesSectionName(g.section, selectedSection)
      );
      const remoteMap = new Map(sectionRemoteGrades.map((g) => [g.studentId, g]));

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
        if (remoteMap.has(sid)) return true;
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
        const remote = remoteMap.get(sid);
        const local = localMap.get(sid);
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
      activeGradingScale,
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
        if (ct < 0 || ct > BD_BOARD_LIMITS.classTest) count++;
        if (mcq < 0 || mcq > BD_BOARD_LIMITS.mcq) count++;
        if (cq < 0 || cq > BD_BOARD_LIMITS.cq) count++;
        if (prac < 0 || prac > BD_BOARD_LIMITS.practical) count++;
      } else {
        if (r.attendance < 0 || r.attendance > LIMITS.attendance) count++;
        if (r.quiz < 0 || r.quiz > LIMITS.quiz) count++;
        if (r.midterm < 0 || r.midterm > LIMITS.midterm) count++;
        if (r.lab < 0 || r.lab > LIMITS.lab) count++;
        if (r.final < 0 || r.final > LIMITS.final) count++;
      }
    });
    return count;
  }, [activeGradingScale, rows]);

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
      if (e.key === "ArrowUp") {
        e.preventDefault();
        const nextVal = Math.min(
          ALL_SCORE_LIMITS[field],
          Number((currentVal + 0.5).toFixed(1))
        );
        handleScoreChange(id, field, nextVal.toString());
      } else if (e.key === "ArrowDown") {
        e.preventDefault();
        const nextVal = Math.max(0, Number((currentVal - 0.5).toFixed(1)));
        handleScoreChange(id, field, nextVal.toString());
      }
    },
    [effectiveIsLocked, handleScoreChange]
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
    (entries: StudentMarkEntry[], submitted: boolean) => {
      const subjectObj = adminService
        .getSubjects()
        .find((s) => s.code.toUpperCase() === activeCourseCode.toUpperCase());
      const resolvedTermName = selectedSemester.includes("•")
        ? selectedSemester.split("•").pop()!.trim()
        : selectedSemester.trim() || "1st Semester";
      const normalizedExamTermId =
        activeExamTerm && isUuid(activeExamTerm.id) ? activeExamTerm.id : null;
      const syncRows: SyncStudentGradeRow[] = entries.map((r) => ({
        studentId: r.studentId,
        studentProfileId: r.id,
        studentName: r.name,
        departmentId: faculty.departmentId || null,
        semesterName: resolvedTermName,
        courseCode: activeCourseCode,
        courseTitle: subjectObj?.title || activeCourseTitle,
        credits: subjectObj?.credit || 3.0,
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
      }));

      try {
        localStorage.setItem(
          `unicampus:grades:${activeCourseCode}:${selectedSection}:${activeExamTerm?.id || "default"}`,
          JSON.stringify(entries)
        );
        const existingAllRaw = localStorage.getItem("unicampus:all-student-grades");
        const existingAll: SyncStudentGradeRow[] = existingAllRaw
          ? JSON.parse(existingAllRaw)
          : [];
        const filtered = existingAll.filter(
          (g) =>
            !(
              g.courseCode.toUpperCase() === activeCourseCode.toUpperCase() &&
              matchesSectionName(g.section, selectedSection) &&
              (g.examTermId || null) === normalizedExamTermId
            )
        );
        localStorage.setItem(
          "unicampus:all-student-grades",
          JSON.stringify([...syncRows, ...filtered])
        );
        window.dispatchEvent(new Event("unicampus:grades-updated"));
      } catch {}

      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        void supabaseSyncBridge.upsertStudentGradesBatch(syncRows);
      }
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
        ? "Roll No,Student Name,Class Test (10),MCQ (30),CQ Written (50),Practical (10),Total (100),GPA (5.00),Letter Grade\n"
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
    effectiveIsLocked,
    persistGradesToBackend,
    rows,
  ]);

  const handleLockAndSubmit = useCallback(() => {
    if (isMaintenanceLocked) {
      setLockdownToastOpen(true);
      setSubmitModalOpen(false);
      return;
    }
    persistGradesToBackend(rows, true);
    adminService.setGradebookLock(
      activeCourseCode,
      true,
      faculty.name,
      faculty.departmentId || "dept-cse"
    );
    setIsLocked(true);
    setSubmitModalOpen(false);
    setSubmitSuccessToast(true);
    setTimeout(() => setSubmitSuccessToast(false), 4000);
  }, [
    activeCourseCode,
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
            importedMap.set(sid.toLowerCase(), {
              classTest: Math.min(
                BD_BOARD_LIMITS.classTest,
                Math.max(0, parseFloat(cols[offset]) || 0)
              ),
              mcq: Math.min(
                BD_BOARD_LIMITS.mcq,
                Math.max(0, parseFloat(cols[offset + 1]) || 0)
              ),
              cq: Math.min(
                BD_BOARD_LIMITS.cq,
                Math.max(0, parseFloat(cols[offset + 2]) || 0)
              ),
              practical: Math.min(
                BD_BOARD_LIMITS.practical,
                Math.max(0, parseFloat(cols[offset + 3]) || 0)
              ),
            });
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
      computeGradeEntry,
      effectiveIsLocked,
      isMaintenanceLocked,
      persistGradesToBackend,
    ]
  );

  return (
    <div className="w-full space-y-6 pb-20">
      {/* Toast Notification on Lock/Submit */}
      {submitSuccessToast && (
        <div className="fixed top-20 right-4 sm:right-8 z-50 flex items-center gap-3 px-4 py-3 rounded-2xl bg-surface border border-success text-success shadow-xl max-w-[calc(100vw-2rem)]">
          <ShieldCheck className="w-5 h-5 text-success shrink-0" aria-hidden="true" />
          <div className="text-xs text-fg">
            <span className="font-semibold text-success">Evaluation Finalized!</span> Gradebook locked and securely transmitted to the Office of the Registrar.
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
        courseOptions={dynamicCourseOptions}
        semesterOptions={dynamicSemesterOptions}
        examTermOptions={examTermOptions}
        selectedExamTermId={activeExamTerm?.id || ""}
        onSelectExamTerm={setSelectedExamTermId}
        gradingScale={activeGradingScale}
      />

      {/* 2. SPREADSHEET-STYLE MARKS ENTRY MATRIX CARD */}
      <GradesMatrixTable
        gradingScale={activeGradingScale}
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
      />

      <ImportCsvModal
        open={importModalOpen}
        onClose={() => setImportModalOpen(false)}
        onImportFile={handleImportCsvFile}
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
