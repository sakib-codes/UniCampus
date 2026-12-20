"use client";

import React, { useEffect, useMemo, useState } from "react";
import {
  Award,
  Download,
  FileSpreadsheet,
  Plus,
  Printer,
  ShieldCheck,
  Trophy,
} from "lucide-react";
import {
  Badge,
  BilingualToggle,
  Button,
  EmptyState,
  Modal,
  MotionSection,
  PageHeader,
  Select,
  Toast,
} from "@/components/ui";
import { adminService } from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
  formatCanonicalExamTermName,
} from "@/lib/services/bdEducationService";
import {
  rankTabulationStudents,
} from "@/lib/gradingEngine";
import { resolveEffectiveGradingScale } from "@/lib/academicPrograms";
import {
  buildStudentTabulationSubjects,
  evaluateTabulationStudent,
  type TabulationSubjectEntry,
} from "@/lib/tabulationUtils";
import { getSupabaseClient } from "@/lib/supabase/client";
import {
  supabaseSyncBridge,
  type SyncStudentGradeRow,
} from "@/lib/supabase/syncBridge";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { ExamTerm, ExamTermType } from "@/types/admin";

interface TabulationStudentRow {
  profileId: string;
  studentId: string;
  classRoll: number | null;
  studentName: string;
  religion?: string;
  fatherName?: string;
  motherName?: string;
  subjects: TabulationSubjectEntry[];
  finalGpa: number;
  gpaWithoutOptional: number;
  optionalBonusPoints: number;
  totalCredits: number;
  letterGrade: string;
  isPass: boolean;
  failedCompulsoryCount: number;
  totalMarks: number;
  gradedCount: number;
  meritPosition: number | null;
}

const EXAM_TYPE_OPTIONS = [
  { value: "half_yearly", label: "Half-Yearly Exam (অর্ধবার্ষিক)" },
  { value: "annual", label: "Annual Exam (বার্ষিক পরীক্ষা)" },
  { value: "pre_test", label: "Pre-Test Exam (প্রাক-নির্বাচনী)" },
  { value: "test", label: "Test Exam (নির্বাচনী পরীক্ষা)" },
  { value: "midterm", label: "Midterm Exam" },
  { value: "semester_final", label: "Semester Final" },
];

export default function AdminResultsPage() {
  const { currentUser, isDeptAdmin, effectiveDeptId, isDemoMode } = useAdminAuth();
  const [tick, setTick] = useState(0);
  const [liveGrades, setLiveGrades] = useState<SyncStudentGradeRow[]>([]);
  const [selectedDeptId, setSelectedDeptId] = useState<string>("");
  const [selectedTermName, setSelectedTermName] = useState<string>("");
  const [selectedExamId, setSelectedExamId] = useState<string>("");
  const [reportCardStudent, setReportCardStudent] =
    useState<TabulationStudentRow | null>(null);
  const [printLang, setPrintLang] = useState<"en" | "bn">("en");
  const [newTermOpen, setNewTermOpen] = useState(false);
  const [newTermYear, setNewTermYear] = useState(() => String(new Date().getFullYear()));
  const [newTermType, setNewTermType] = useState<ExamTermType>("annual");
  const canonicalNewTermName = formatCanonicalExamTermName(newTermType, newTermYear);
  const [toastMsg, setToastMsg] = useState<string | null>(null);
  const [toastTone, setToastTone] = useState<"success" | "danger">("success");

  useEffect(() => {
    const sync = async () => {
      supabaseSyncBridge.invalidate("grades:");
      await Promise.all([
        adminService.hydrateFromSupabase(),
        bdEducationService.hydrateFromSupabase(true),
      ]);
      setTick((t) => t + 1);
    };
    void sync();
    const bump = () => setTick((t) => t + 1);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    window.addEventListener("unicampus:grades-updated", bump);

    const client = isDemoMode ? null : getSupabaseClient();
    const gradesChannel = client
      ? client
          .channel("admin-results-grades-sync")
          .on(
            "postgres_changes",
            { event: "*", schema: "public", table: "student_grades" },
            () => {
              supabaseSyncBridge.invalidate("grades:");
              setTick((t) => t + 1);
            }
          )
          .on(
            "postgres_changes",
            { event: "*", schema: "public", table: "exam_terms" },
            () => {
              void bdEducationService.hydrateFromSupabase(true).then(() => {
                setTick((t) => t + 1);
              });
            }
          )
          .subscribe()
      : null;

    return () => {
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:grades-updated", bump);
      if (client && gradesChannel) {
        void client.removeChannel(gradesChannel);
      }
    };
  }, [isDemoMode]);

  const branding = useInstitutionBranding();
  const lockedDeptId = isDeptAdmin ? currentUser?.department_id || null : null;

  const departments = useMemo(() => {
    void tick;
    const all = adminService.getDepartments();
    if (isDeptAdmin) {
      return lockedDeptId ? all.filter((d) => d.id === lockedDeptId) : [];
    }
    return all;
  }, [isDeptAdmin, lockedDeptId, tick]);

  const activeDeptId = isDeptAdmin
    ? lockedDeptId || ""
    : selectedDeptId ||
      (effectiveDeptId && effectiveDeptId !== "all" ? effectiveDeptId : "") ||
      departments[0]?.id ||
      "";
  const activeDept = departments.find((d) => d.id === activeDeptId) ?? null;

  const parentProgram = useMemo(() => {
    void tick;
    if (!activeDept?.program_id) return null;
    return adminService.getProgramByIdOrSlug(activeDept.program_id) ?? null;
  }, [activeDept?.program_id, tick]);

  const termLabels = useMemo(() => {
    void tick;
    if (!activeDeptId) return [];
    return adminService.getDepartmentTermLabels(activeDeptId);
  }, [activeDeptId, tick]);

  const activeTermName = useMemo(() => {
    void tick;
    if (selectedTermName && termLabels.includes(selectedTermName)) {
      return selectedTermName;
    }
    const profiles = adminService.getProfiles();
    const withStudents = termLabels.find((label) =>
      profiles.some(
        (p) =>
          p.role === "student" &&
          p.is_approved &&
          (!activeDeptId || p.department_id === activeDeptId) &&
          p.semester_name?.trim().toLowerCase() === label.trim().toLowerCase()
      )
    );
    return withStudents || termLabels[0] || "";
  }, [activeDeptId, selectedTermName, termLabels, tick]);

  const examTerms = useMemo<ExamTerm[]>(() => {
    void tick;
    return bdEducationService.getExamTerms();
  }, [tick]);

  const activeExam = useMemo<ExamTerm | null>(() => {
    void tick;
    if (selectedExamId) {
      const explicit = examTerms.find((e) => e.id === selectedExamId);
      if (explicit) return explicit;
    }
    if (examTerms.length === 0) return null;

    const progSlug = parentProgram?.slug;
    const matchesProg = (t: ExamTerm) =>
      Boolean(progSlug) && (t.program_slug === progSlug || !t.program_slug);

    const deptStudentKeys = new Set<string>();
    for (const p of adminService.getProfiles()) {
      if (
        p.role === "student" &&
        p.is_approved &&
        (!activeDeptId || p.department_id === activeDeptId)
      ) {
        if (p.student_id?.trim()) deptStudentKeys.add(p.student_id.trim().toLowerCase());
        if (p.id.trim()) deptStudentKeys.add(p.id.trim().toLowerCase());
      }
    }

    const termsWithGrades = examTerms.filter((t) => {
      const tNameLower = t.name.trim().toLowerCase();
      return liveGrades.some((g) => {
        if (!g.isSubmitted) return false;
        const gSid = g.studentId?.trim().toLowerCase();
        const gPid = g.studentProfileId?.trim().toLowerCase();
        const belongsToDept =
          (gSid && deptStudentKeys.has(gSid)) ||
          (gPid && deptStudentKeys.has(gPid));
        if (!belongsToDept) return false;
        if (g.examTermId && g.examTermId === t.id) return true;
        if (
          !g.examTermId &&
          g.examTermName &&
          g.examTermName.trim().toLowerCase() === tNameLower
        ) {
          return true;
        }
        return false;
      });
    });

    if (termsWithGrades.length > 0) {
      return termsWithGrades.find(matchesProg) || termsWithGrades[0];
    }
    return examTerms.find(matchesProg) || examTerms[0] || null;
  }, [activeDeptId, examTerms, liveGrades, parentProgram?.slug, selectedExamId, tick]);

  useEffect(() => {
    let active = true;
    const loadGrades = async () => {
      if (isDemoMode) {
        try {
          const raw = localStorage.getItem("unicampus:all-student-grades");
          if (raw && active) {
            const parsed = JSON.parse(raw) as SyncStudentGradeRow[];
            if (Array.isArray(parsed)) {
              setLiveGrades(parsed);
              return;
            }
          }
        } catch {}
        if (active) setLiveGrades([]);
        return;
      }

      // Fetch without SQL examTermId restriction so rows matched by exam_term_name
      // (when exam_term_id is null) or cross-department teachers are included.
      const grades = await supabaseSyncBridge.fetchStudentGrades();
      if (active) setLiveGrades(grades);
    };
    void loadGrades();
    return () => {
      active = false;
    };
  }, [isDemoMode, tick]);

  const gradingScale = resolveEffectiveGradingScale(parentProgram);

  const allDeptSubjects = useMemo(() => {
    void tick;
    if (!activeDeptId) return [];
    return adminService.getSubjects(activeDeptId);
  }, [activeDeptId, tick]);

  const termSubjects = useMemo(() => {
    void tick;
    if (!activeDeptId) return [];
    const sems = adminService.getSemesters(activeDeptId);
    const semMap = new Map(sems.map((s) => [s.id, s.name]));
    return allDeptSubjects.filter(
      (s) => !activeTermName || semMap.get(s.semester_id) === activeTermName
    );
  }, [activeDeptId, activeTermName, allDeptSubjects, tick]);

  const tabulationRows = useMemo<TabulationStudentRow[]>(() => {
    void tick;
    if (isDeptAdmin && !activeDeptId) return [];
    const termFilteredGrades = liveGrades.filter((g) => {
      if (!activeExam) return true;
      if (g.examTermId && g.examTermId === activeExam.id) return true;
      if (
        !g.examTermId &&
        g.examTermName &&
        g.examTermName.trim().toLowerCase() ===
          activeExam.name.trim().toLowerCase()
      ) {
        return true;
      }
      if (
        g.examTermName &&
        g.examTermName.trim().toLowerCase() ===
          activeExam.name.trim().toLowerCase()
      ) {
        return g.examTermId === activeExam.id || !g.examTermId;
      }
      return false;
    });

    const gradesByStudent = new Map<string, SyncStudentGradeRow[]>();
    const addGradeByKey = (rawKey: string | null | undefined, row: SyncStudentGradeRow) => {
      const normalized = rawKey?.trim().toLowerCase();
      if (!normalized) return;
      const list = gradesByStudent.get(normalized) || [];
      if (!list.includes(row)) list.push(row);
      gradesByStudent.set(normalized, list);
    };
    for (const g of termFilteredGrades) {
      addGradeByKey(g.studentId, g);
      addGradeByKey(g.studentProfileId, g);
    }

    const students = adminService
      .getProfiles()
      .filter((p) => {
        if (
          p.role !== "student" ||
          !p.is_approved ||
          (activeDeptId && p.department_id !== activeDeptId)
        ) {
          return false;
        }
        if (!activeTermName) return true;
        if (
          p.semester_name?.trim().toLowerCase() === activeTermName.trim().toLowerCase()
        ) {
          return true;
        }
        const sidKey = p.student_id?.trim().toLowerCase();
        const pidKey = p.id.trim().toLowerCase();
        const studentTermGrades = [
          ...(sidKey ? gradesByStudent.get(sidKey) || [] : []),
          ...(pidKey ? gradesByStudent.get(pidKey) || [] : []),
        ];
        return studentTermGrades.some(
          (g) =>
            !g.semesterName ||
            g.semesterName.trim().toLowerCase() === activeTermName.trim().toLowerCase()
        );
      });

    const built = students.map((st, idx) => {
      const sid = st.student_id || `ROLL-${String(idx + 1).padStart(3, "0")}`;
      const sidKey = sid.trim().toLowerCase();
      const pidKey = st.id.trim().toLowerCase();
      const studentGrades = [
        ...(gradesByStudent.get(sidKey) || []),
        ...(gradesByStudent.get(pidKey) || []),
      ].filter((row, index, arr) => arr.indexOf(row) === index);

      const subjectScores: TabulationSubjectEntry[] = buildStudentTabulationSubjects(
        termSubjects,
        allDeptSubjects,
        studentGrades,
        {
          studentReligion: st.religion,
          gradingScale,
          isDemoMode,
          studentIndex: idx,
        }
      );

      const gradedSubjects = subjectScores.filter((s) => s.isGraded);
      if (!isDemoMode && gradedSubjects.length === 0) {
        return {
          profileId: st.id,
          studentId: sid,
          classRoll: st.class_roll ?? idx + 1,
          studentName: st.full_name,
          religion: st.religion,
          fatherName: st.father_name,
          motherName: st.mother_name,
          subjects: subjectScores,
          finalGpa: 0,
          gpaWithoutOptional: 0,
          optionalBonusPoints: 0,
          totalCredits: 0,
          letterGrade: "Not Graded",
          isPass: false,
          failedCompulsoryCount: 0,
          totalMarks: 0,
          gradedCount: 0,
          meritPosition: null,
        };
      }

      const summary = evaluateTabulationStudent(gradedSubjects, gradingScale);
      return {
        profileId: st.id,
        studentId: sid,
        classRoll: st.class_roll ?? idx + 1,
        studentName: st.full_name,
        religion: st.religion,
        fatherName: st.father_name,
        motherName: st.mother_name,
        subjects: subjectScores,
        finalGpa: summary.finalGpa,
        gpaWithoutOptional: summary.gpaWithoutOptional,
        optionalBonusPoints: summary.optionalBonusPoints,
        totalCredits: summary.totalCredits,
        letterGrade: summary.letterGrade,
        isPass: summary.isPass,
        failedCompulsoryCount: summary.failedCompulsoryCount,
        totalMarks: summary.totalMarks,
        gradedCount: gradedSubjects.length,
        meritPosition: null,
      };
    });

    return rankTabulationStudents(built);
  }, [activeDeptId, activeExam, activeTermName, allDeptSubjects, gradingScale, isDemoMode, isDeptAdmin, liveGrades, termSubjects, tick]);

  const stats = useMemo(() => {
    const evaluated = isDemoMode
      ? tabulationRows
      : tabulationRows.filter((r) => r.gradedCount > 0);
    const total = evaluated.length;
    const passed = evaluated.filter((r) => r.isPass).length;
    const aPlus = evaluated.filter((r) => r.letterGrade === "A+").length;
    const passRate = total > 0 ? Math.round((passed / total) * 100) : 0;
    return { total, passed, aPlus, passRate };
  }, [isDemoMode, tabulationRows]);

  const handleTogglePublish = async () => {
    if (isDeptAdmin || !activeExam) return;
    const next = !activeExam.is_published;
    const res = await bdEducationService.toggleExamTermPublishAsync(
      activeExam.id,
      next
    );
    setTick((t) => t + 1);
    if (!res.ok) {
      setToastTone("danger");
      setToastMsg(
        `Failed to update ${activeExam.name}: ${res.error || "Unknown error"}`
      );
      return;
    }
    setToastTone("success");
    setToastMsg(
      next
        ? `Published ${activeExam.name} results to Student & Guardian portals.`
        : `Unpublished ${activeExam.name} (set back to Draft).`
    );
  };

  const handleCreateExamTerm = (e: React.FormEvent) => {
    e.preventDefault();
    if (isDeptAdmin) return;
    const year = newTermYear.trim() || String(new Date().getFullYear());
    const slug = parentProgram?.slug?.trim() || "";
    const canonicalName = formatCanonicalExamTermName(newTermType, year);
    const canonicalLower = canonicalName.toLowerCase();

    const existing = examTerms.find(
      (t) =>
        (t.program_slug?.trim() || "") === slug &&
        t.academic_year.trim() === year &&
        (t.exam_type === newTermType ||
          t.name.trim().toLowerCase() === canonicalLower)
    );
    if (existing) {
      setSelectedExamId(existing.id);
      setNewTermOpen(false);
      setToastTone("success");
      setToastMsg(`"${existing.name}" already exists — selected existing term.`);
      return;
    }

    const created = bdEducationService.createExamTerm({
      program_id: parentProgram?.id ?? null,
      program_slug: slug || null,
      academic_year: year,
      name: canonicalName,
      exam_type: newTermType,
    });
    setSelectedExamId(created.id);
    setNewTermOpen(false);
    setTick((t) => t + 1);
    setToastTone("success");
    setToastMsg(`Created exam term "${created.name}".`);
  };

  const handleExportCsv = () => {
    const isGpa5 = gradingScale === "gpa_5";
    const headers = [
      "Merit Rank",
      "Roll / ID",
      "Student Name",
      ...termSubjects.map((s) => s.code),
      "Total Marks",
      isGpa5 ? "4th Sub Bonus" : "Total Credits",
      isGpa5 ? "Final GPA" : "Final CGPA",
      "Grade",
      "Status",
    ];
    const rows = tabulationRows.map((r) => {
      const ungraded = !isDemoMode && r.gradedCount === 0;
      return [
        r.meritPosition ? `#${r.meritPosition}` : "—",
        r.studentId,
        `"${r.studentName}"`,
        ...r.subjects.map((s) =>
          !isDemoMode && !s.isGraded
            ? "Not Graded"
            : `${s.totalMarks} (${s.letterGrade})`
        ),
        ungraded ? "—" : r.totalMarks,
        ungraded
          ? "—"
          : isGpa5
            ? `+${r.optionalBonusPoints.toFixed(2)}`
            : r.totalCredits.toFixed(1),
        ungraded ? "—" : r.finalGpa.toFixed(2),
        ungraded ? "Not Graded" : r.letterGrade,
        ungraded ? "NOT GRADED" : r.isPass ? "PASSED" : "FAILED",
      ].join(",");
    });
    const csv = [headers.join(","), ...rows].join("\r\n");
    const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    const termSlug = activeTermName ? activeTermName.replace(/\s+/g, "-") : "all-terms";
    a.download = `tabulation-${activeDept?.code || "unit"}-${termSlug}.csv`;
    a.click();
    URL.revokeObjectURL(url);
    setToastMsg("Exported official Tabulation Sheet CSV.");
  };

  return (
    <div className="w-full space-y-6 pb-16">
      <Toast
        open={Boolean(toastMsg)}
        message={toastMsg ?? ""}
        tone={toastTone}
        onClose={() => setToastMsg(null)}
      />

      <PageHeader
        title="Exam Terms, Tabulation & Report Cards"
        description="Official Bangladesh Board GPA 5.00 (4th-subject bonus & separate CQ/MCQ pass) and University CGPA 4.00 tabulation sheets with bilingual Progress Report Cards."
        actions={
          !isDeptAdmin ? (
            <div className="flex flex-wrap items-center gap-2.5">
              <Button
                type="button"
                variant="secondary"
                size="md"
                onClick={() => setNewTermOpen(true)}
              >
                <Plus className="w-4 h-4" />
                <span>New Exam Term</span>
              </Button>
              {activeExam && (
                <Button
                  type="button"
                  variant={activeExam.is_published ? "secondary" : "primary"}
                  size="md"
                  onClick={handleTogglePublish}
                >
                  <ShieldCheck className="w-4 h-4" />
                  <span>
                    {activeExam.is_published ? "Published (Click to Draft)" : "Publish Results"}
                  </span>
                </Button>
              )}
            </div>
          ) : undefined
        }
      />

      {/* Filter Bar */}
      <MotionSection>
        <div className="p-4 rounded-2xl bg-surface border border-line grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3 items-end">
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Class Wing / Department
            </label>
            <Select
              value={activeDeptId}
              disabled={isDeptAdmin}
              onChange={(val) => {
                if (isDeptAdmin) return;
                setSelectedDeptId(val);
                setSelectedTermName("");
              }}
              options={departments.map((d) => ({
                value: d.id,
                label: `${d.code} · ${d.name}`,
              }))}
            />
          </div>
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Class / Semester
            </label>
            <Select
              value={activeTermName}
              onChange={setSelectedTermName}
              options={termLabels.map((t) => ({ value: t, label: t }))}
            />
          </div>
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Exam Term
            </label>
            <Select
              value={activeExam?.id || ""}
              onChange={setSelectedExamId}
              options={examTerms.map((e) => ({
                value: e.id,
                label: `${e.name}${e.is_published ? " (Published)" : ""}`,
              }))}
            />
          </div>
          <div className="flex justify-end">
            <Button
              type="button"
              variant="secondary"
              size="md"
              onClick={handleExportCsv}
              disabled={tabulationRows.length === 0}
              className="w-full sm:w-auto"
            >
              <Download className="w-4 h-4" />
              <span>Export Tabulation CSV</span>
            </Button>
          </div>
        </div>
      </MotionSection>

      {/* KPI Summary Strip */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="p-4 rounded-2xl bg-surface border border-line">
          <div className="text-xs text-fg-muted">Evaluated Students</div>
          <div className="text-2xl font-semibold text-fg tabular-nums mt-1">
            {stats.total}
          </div>
        </div>
        <div className="p-4 rounded-2xl bg-surface border border-line">
          <div className="text-xs text-fg-muted">Passed / Pass Rate</div>
          <div className="text-2xl font-semibold text-success tabular-nums mt-1">
            {stats.passed}{" "}
            <span className="text-sm font-medium text-fg-muted">
              ({stats.passRate}%)
            </span>
          </div>
        </div>
        <div className="p-4 rounded-2xl bg-surface border border-line">
          <div className="text-xs text-fg-muted">Golden / A+ Achievers</div>
          <div className="text-2xl font-semibold text-brand tabular-nums mt-1">
            {stats.aPlus}
          </div>
        </div>
        <div className="p-4 rounded-2xl bg-surface border border-line">
          <div className="text-xs text-fg-muted">Grading Rule</div>
          <div className="text-sm font-semibold text-fg mt-2">
            {gradingScale === "gpa_5"
              ? "BD Board GPA 5.00 + 4th Sub Bonus"
              : "UGC CGPA 4.00 Scale"}
          </div>
        </div>
      </div>

      {/* Tabulation Sheet Matrix */}
      {tabulationRows.length === 0 ? (
        <EmptyState
          icon={<FileSpreadsheet className="w-6 h-6" />}
          title="No students found in this class or department"
          description="Approve students under this unit to generate the official Tabulation Sheet and Merit List."
        />
      ) : (
        <div className="rounded-2xl bg-surface border border-line overflow-hidden">
          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse">
              <thead>
                <tr className="bg-surface-2 border-b border-line text-xs font-semibold text-fg-muted">
                  <th className="py-3 px-4">Merit</th>
                  <th className="py-3 px-4">Roll / ID</th>
                  <th className="py-3 px-4">Student</th>
                  <th className="py-3 px-4 text-right">Total Marks</th>
                  <th className="py-3 px-4 text-right">
                    {gradingScale === "gpa_5" ? "4th Sub Bonus" : "Total Credits"}
                  </th>
                  <th className="py-3 px-4 text-right">
                    {gradingScale === "gpa_5" ? "Final GPA" : "Final CGPA"}
                  </th>
                  <th className="py-3 px-4">Result</th>
                  <th className="py-3 px-4 text-right">Report Card</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-line text-sm">
                {tabulationRows.map((row) => {
                  const isUngraded = !isDemoMode && row.gradedCount === 0;
                  return (
                  <tr
                    key={row.profileId}
                    className="hover:bg-surface-2/60 transition-colors"
                  >
                    <td className="py-3 px-4">
                      {row.meritPosition ? (
                        <Badge
                          variant={row.meritPosition <= 3 ? "brand" : "neutral"}
                        >
                          {row.meritPosition <= 3 && (
                            <Trophy className="w-3 h-3 mr-1 inline" />
                          )}
                          #{row.meritPosition}
                        </Badge>
                      ) : (
                        <span className="text-xs text-fg-muted">—</span>
                      )}
                    </td>
                    <td className="py-3 px-4 font-mono text-xs text-fg-muted tabular-nums">
                      {row.studentId}
                    </td>
                    <td className="py-3 px-4 font-medium text-fg">
                      {row.studentName}
                    </td>
                    <td className="py-3 px-4 text-right tabular-nums text-fg">
                      {isUngraded ? "—" : row.totalMarks.toFixed(1)}
                    </td>
                    <td className="py-3 px-4 text-right tabular-nums text-brand">
                      {isUngraded
                        ? "—"
                        : gradingScale === "gpa_5"
                          ? row.optionalBonusPoints > 0
                            ? `+${row.optionalBonusPoints.toFixed(2)}`
                            : "0.00"
                          : row.totalCredits.toFixed(1)}
                    </td>
                    <td className="py-3 px-4 text-right font-semibold tabular-nums text-fg">
                      {isUngraded ? (
                        <span className="text-fg-muted font-normal">—</span>
                      ) : (
                        <>
                          {row.finalGpa.toFixed(2)}{" "}
                          <span className="text-xs text-fg-muted">
                            ({row.letterGrade})
                          </span>
                        </>
                      )}
                    </td>
                    <td className="py-3 px-4">
                      {isUngraded ? (
                        <Badge variant="neutral">Not Graded</Badge>
                      ) : (
                        <Badge variant={row.isPass ? "success" : "danger"}>
                          {row.isPass ? "Passed" : "Failed"}
                        </Badge>
                      )}
                    </td>
                    <td className="py-3 px-4 text-right">
                      <Button
                        type="button"
                        variant="secondary"
                        size="sm"
                        onClick={() => setReportCardStudent(row)}
                      >
                        <Printer className="w-3.5 h-3.5" />
                        <span>Marksheet</span>
                      </Button>
                    </td>
                  </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* Official Bilingual Progress Report Card Modal */}
      <Modal
        open={Boolean(reportCardStudent)}
        onClose={() => setReportCardStudent(null)}
        size="lg"
        title={
          printLang === "bn"
            ? "একাডেমিক প্রগ্রেস রিপোর্ট কার্ড (মার্কশিট)"
            : "Official Academic Progress Report Card"
        }
        description={
          reportCardStudent
            ? [reportCardStudent.studentName, activeTermName, activeExam?.name]
                .filter(Boolean)
                .join(" • ")
            : undefined
        }
      >
        {reportCardStudent && (
          <div className="space-y-5">
            <div className="flex flex-wrap items-center justify-between gap-2 print:hidden">
              <BilingualToggle
                value={printLang}
                onChange={setPrintLang}
                layoutId="results-report-card-lang"
              />
              <Button
                type="button"
                variant="primary"
                size="sm"
                onClick={() => window.print()}
              >
                <Printer className="w-4 h-4" />
                <span>{printLang === "bn" ? "প্রিন্ট / PDF" : "Print / Save PDF"}</span>
              </Button>
            </div>

            {/* Printable Report Card Sheet */}
            <div className="p-6 rounded-2xl bg-surface border border-line space-y-5">
              <div className="text-center border-b border-line pb-4 space-y-1">
                <h2 className="text-xl font-semibold text-fg">
                  {branding.name}
                </h2>
                <p className="text-xs text-fg-muted">{branding.tagline}</p>
                <div className="inline-flex items-center gap-1.5 px-3 py-1 rounded-full bg-brand-soft text-brand text-xs font-semibold mt-2">
                  <Award className="w-3.5 h-3.5" />
                  <span>
                    {printLang === "bn"
                      ? `${activeExam?.name || "বার্ষিক পরীক্ষা"} · প্রগ্রেস রিপোর্ট`
                      : `${activeExam?.name || "Annual Exam"} · Progress Report`}
                  </span>
                </div>
              </div>

              <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 text-xs">
                <div>
                  <span className="text-fg-muted block">
                    {printLang === "bn" ? "শিক্ষার্থীর নাম" : "Student Name"}
                  </span>
                  <strong className="text-fg font-semibold">
                    {reportCardStudent.studentName}
                  </strong>
                </div>
                <div>
                  <span className="text-fg-muted block">
                    {printLang === "bn" ? "রোল / আইডি" : "Roll / ID"}
                  </span>
                  <strong className="font-mono text-fg">
                    {reportCardStudent.studentId}
                  </strong>
                </div>
                <div>
                  <span className="text-fg-muted block">
                    {printLang === "bn" ? "শ্রেণি / গ্রুপ" : "Class / Unit"}
                  </span>
                  <strong className="text-fg">
                    {activeTermName ? `${activeTermName} · ` : ""}
                    {activeDept?.code}
                  </strong>
                </div>
                <div>
                  <span className="text-fg-muted block">
                    {printLang === "bn" ? "মেধাক্রম" : "Merit Position"}
                  </span>
                  <strong className="text-brand">
                    {reportCardStudent.meritPosition
                      ? `#${reportCardStudent.meritPosition}`
                      : "—"}
                  </strong>
                </div>
              </div>

              <div className="rounded-xl border border-line overflow-hidden">
                <table className="w-full text-xs text-left border-collapse">
                  <thead>
                    <tr className="bg-surface-2 border-b border-line text-fg-muted">
                      <th className="py-2.5 px-3">
                        {printLang === "bn" ? "কোড" : "Code"}
                      </th>
                      <th className="py-2.5 px-3">
                        {printLang === "bn" ? "বিষয়ের নাম" : "Subject Title"}
                      </th>
                      <th className="py-2.5 px-3 text-right">
                        {printLang === "bn" ? "নম্বর" : "Marks"}
                      </th>
                      <th className="py-2.5 px-3 text-right">
                        {printLang === "bn" ? "গ্রেড পয়েন্ট" : "GP"}
                      </th>
                      <th className="py-2.5 px-3 text-right">
                        {printLang === "bn" ? "লেটার গ্রেড" : "Grade"}
                      </th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-line">
                    {reportCardStudent.subjects.map((sub) => (
                      <tr key={sub.courseCode}>
                        <td className="py-2 px-3 font-mono text-fg-muted">
                          {sub.courseCode}
                        </td>
                        <td className="py-2 px-3 text-fg">
                          {sub.courseTitle}
                          {gradingScale === "gpa_5" && sub.isOptionalSubject && (
                            <span className="ml-1.5 text-[11px] text-brand font-medium">
                              ({printLang === "bn" ? "৪র্থ বিষয়" : "4th Subject"})
                            </span>
                          )}
                        </td>
                        <td className="py-2 px-3 text-right tabular-nums text-fg">
                          {!isDemoMode && !sub.isGraded ? "—" : sub.totalMarks}
                        </td>
                        <td className="py-2 px-3 text-right tabular-nums text-fg">
                          {!isDemoMode && !sub.isGraded ? "—" : sub.gpa.toFixed(2)}
                        </td>
                        <td className="py-2 px-3 text-right font-semibold text-fg">
                          {!isDemoMode && !sub.isGraded ? (
                            <Badge variant="neutral">Not Graded</Badge>
                          ) : (
                            sub.letterGrade
                          )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              <div className="grid grid-cols-3 gap-3 p-3.5 rounded-xl bg-surface-2 border border-line text-xs">
                <div>
                  <span className="text-fg-muted block">
                    {printLang === "bn" ? "মোট নম্বর" : "Total Marks"}
                  </span>
                  <strong className="text-base font-semibold text-fg tabular-nums">
                    {!isDemoMode && reportCardStudent.gradedCount === 0
                      ? "—"
                      : reportCardStudent.totalMarks.toFixed(1)}
                  </strong>
                </div>
                <div>
                  <span className="text-fg-muted block">
                    {gradingScale === "gpa_5"
                      ? printLang === "bn"
                        ? "৪র্থ বিষয় বোনাস"
                        : "4th Subject Bonus"
                      : printLang === "bn"
                        ? "মোট ক্রেডিট"
                        : "Total Credits"}
                  </span>
                  <strong className="text-base font-semibold text-brand tabular-nums">
                    {!isDemoMode && reportCardStudent.gradedCount === 0
                      ? "—"
                      : gradingScale === "gpa_5"
                        ? `+${reportCardStudent.optionalBonusPoints.toFixed(2)}`
                        : reportCardStudent.totalCredits.toFixed(1)}
                  </strong>
                </div>
                <div>
                  <span className="text-fg-muted block">
                    {gradingScale === "gpa_5"
                      ? printLang === "bn"
                        ? "চূড়ান্ত জিপিএ"
                        : "Final GPA"
                      : printLang === "bn"
                        ? "চূড়ান্ত সিজিপিএ"
                        : "Final CGPA"}
                  </span>
                  <strong
                    className={`text-base font-semibold tabular-nums ${
                      !isDemoMode && reportCardStudent.gradedCount === 0
                        ? "text-fg-muted"
                        : reportCardStudent.isPass
                        ? "text-success"
                        : "text-danger"
                    }`}
                  >
                    {!isDemoMode && reportCardStudent.gradedCount === 0
                      ? "Not Graded"
                      : `${reportCardStudent.finalGpa.toFixed(2)} (${reportCardStudent.letterGrade})`}
                  </strong>
                </div>
              </div>

              {/* Official Signature Row */}
              <div className="grid grid-cols-3 gap-6 pt-8 text-center text-xs text-fg-muted">
                <div className="border-t border-line pt-2">
                  {printLang === "bn" ? "অভিভাবকের স্বাক্ষর" : "Guardian Signature"}
                </div>
                <div className="border-t border-line pt-2">
                  {printLang === "bn" ? "শ্রেণি শিক্ষকের স্বাক্ষর" : "Class Teacher"}
                </div>
                <div className="border-t border-line pt-2">
                  {printLang === "bn"
                    ? "প্রধান শিক্ষক / অধ্যক্ষ"
                    : "Headmaster / Principal"}
                </div>
              </div>
            </div>
          </div>
        )}
      </Modal>

      {/* New Exam Term Modal */}
      <Modal
        open={newTermOpen}
        onClose={() => setNewTermOpen(false)}
        title="Create Exam Term"
        description="Add Half-Yearly, Annual, Pre-Test, Test, Midterm, or Semester Final exam cycle."
      >
        <form onSubmit={handleCreateExamTerm} className="space-y-4">
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Exam Cycle Type
            </label>
            <Select
              value={newTermType}
              onChange={(v) => setNewTermType(v as ExamTermType)}
              options={EXAM_TYPE_OPTIONS}
            />
          </div>
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Academic Year
            </label>
            <input
              type="text"
              value={newTermYear}
              onChange={(e) => setNewTermYear(e.target.value)}
              placeholder={String(new Date().getFullYear())}
              className="w-full h-11 px-3 rounded-xl bg-surface border border-line text-sm text-fg tabular-nums focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
              required
            />
          </div>
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Exam Term Name (Auto-Standardized)
            </label>
            <input
              type="text"
              value={canonicalNewTermName}
              readOnly
              className="w-full h-11 px-3 rounded-xl bg-canvas border border-line text-sm font-medium text-fg cursor-default focus:outline-none"
            />
          </div>
          <div className="flex justify-end gap-2 pt-2">
            <Button
              type="button"
              variant="secondary"
              onClick={() => setNewTermOpen(false)}
            >
              Cancel
            </Button>
            <Button type="submit" variant="primary">
              <Plus className="w-4 h-4" />
              <span>Create Exam Term</span>
            </Button>
          </div>
        </form>
      </Modal>
    </div>
  );
}
