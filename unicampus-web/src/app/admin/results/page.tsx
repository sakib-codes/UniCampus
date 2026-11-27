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
} from "@/lib/services/bdEducationService";
import {
  calculateBdCombinedGpa,
  calculateGradeByScale,
  rankTabulationStudents,
  resolveReligionSubjectTitle,
  type BdSubjectScoreEntry,
} from "@/lib/gradingEngine";
import {
  isUuid,
  supabaseSyncBridge,
  type SyncStudentGradeRow,
} from "@/lib/supabase/syncBridge";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { ExamTerm, ExamTermType } from "@/types/admin";

interface TabulationSubjectEntry extends BdSubjectScoreEntry {
  isGraded: boolean;
}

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
  const [newTermName, setNewTermName] = useState("");
  const [newTermType, setNewTermType] = useState<ExamTermType>("annual");
  const [toastMsg, setToastMsg] = useState<string | null>(null);

  useEffect(() => {
    const sync = async () => {
      await Promise.all([
        adminService.hydrateFromSupabase(),
        bdEducationService.hydrateFromSupabase(),
      ]);
      setTick((t) => t + 1);
    };
    void sync();
    const bump = () => setTick((t) => t + 1);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    window.addEventListener("unicampus:grades-updated", bump);
    return () => {
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:grades-updated", bump);
    };
  }, []);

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

  const activeTermName =
    selectedTermName && termLabels.includes(selectedTermName)
      ? selectedTermName
      : termLabels[0] || "Class 10";

  const examTerms = useMemo<ExamTerm[]>(() => {
    void tick;
    return bdEducationService.getExamTerms(parentProgram?.slug);
  }, [parentProgram?.slug, tick]);

  const activeExam =
    examTerms.find((e) => e.id === selectedExamId) || examTerms[0] || null;
  const activeExamId = activeExam?.id ?? "";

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

      const grades = await supabaseSyncBridge.fetchStudentGrades(
        activeExamId && isUuid(activeExamId) ? { examTermId: activeExamId } : undefined
      );
      if (active) setLiveGrades(grades);
    };
    void loadGrades();
    return () => {
      active = false;
    };
  }, [activeExamId, isDemoMode, tick]);

  const gradingScale = parentProgram?.grading_scale ?? "gpa_5";

  const termSubjects = useMemo(() => {
    void tick;
    if (!activeDeptId) return [];
    const sems = adminService.getSemesters(activeDeptId);
    const semMap = new Map(sems.map((s) => [s.id, s.name]));
    return adminService
      .getSubjects(activeDeptId)
      .filter((s) => !activeTermName || semMap.get(s.semester_id) === activeTermName);
  }, [activeDeptId, activeTermName, tick]);

  const tabulationRows = useMemo<TabulationStudentRow[]>(() => {
    void tick;
    if (isDeptAdmin && !activeDeptId) return [];
    const students = adminService
      .getProfiles()
      .filter(
        (p) =>
          p.role === "student" &&
          p.is_approved &&
          (!activeDeptId || p.department_id === activeDeptId)
      );

    const termFilteredGrades = activeExam
      ? liveGrades.filter((g) => {
          if (g.examTermId) return g.examTermId === activeExam.id;
          if (g.examTermName) {
            return g.examTermName.toLowerCase() === activeExam.name.toLowerCase();
          }
          return true;
        })
      : liveGrades;

    const gradesByStudent = new Map<string, SyncStudentGradeRow[]>();
    for (const g of termFilteredGrades) {
      const list = gradesByStudent.get(g.studentId) || [];
      list.push(g);
      gradesByStudent.set(g.studentId, list);
    }

    const built = students.map((st, idx) => {
      const sid = st.student_id || `ROLL-${String(idx + 1).padStart(3, "0")}`;
      const studentGrades = gradesByStudent.get(sid) || [];

      const subjectScores: TabulationSubjectEntry[] = termSubjects.map((sub, sIdx) => {
        const matched = studentGrades.find(
          (g) => g.courseCode.toUpperCase() === sub.code.toUpperCase()
        );
        if (isDemoMode) {
          const total = matched ? matched.total : 72 + ((idx * 7 + sIdx * 5) % 24);
          const calc = calculateGradeByScale(total, gradingScale);
          const gpa = matched ? matched.gpa : calc.gpa;
          return {
            courseCode: sub.code,
            courseTitle: resolveReligionSubjectTitle(sub.title, st.religion),
            totalMarks: total,
            gpa,
            letterGrade: matched ? matched.letterGrade : calc.letterGrade,
            isOptionalSubject: Boolean(sub.is_optional_subject),
            passedComponents:
              gpa > 0 &&
              matched?.cqPassed !== false &&
              matched?.mcqPassed !== false &&
              matched?.practicalPassed !== false,
            isGraded: true,
          };
        }

        if (!matched) {
          return {
            courseCode: sub.code,
            courseTitle: resolveReligionSubjectTitle(sub.title, st.religion),
            totalMarks: 0,
            gpa: 0,
            letterGrade: "Not Graded",
            isOptionalSubject: Boolean(sub.is_optional_subject),
            passedComponents: false,
            isGraded: false,
          };
        }

        return {
          courseCode: sub.code,
          courseTitle: resolveReligionSubjectTitle(sub.title, st.religion),
          totalMarks: matched.total,
          gpa: matched.gpa,
          letterGrade: matched.letterGrade,
          isOptionalSubject: Boolean(matched.isOptionalSubject ?? sub.is_optional_subject),
          passedComponents:
            matched.gpa > 0 &&
            matched.cqPassed !== false &&
            matched.mcqPassed !== false &&
            matched.practicalPassed !== false,
          isGraded: true,
        };
      });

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
          letterGrade: "Not Graded",
          isPass: false,
          failedCompulsoryCount: 0,
          totalMarks: 0,
          gradedCount: 0,
          meritPosition: null,
        };
      }

      const summary = calculateBdCombinedGpa(gradedSubjects);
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
        letterGrade: summary.letterGrade,
        isPass: summary.isPass,
        failedCompulsoryCount: summary.failedCompulsoryCount,
        totalMarks: summary.totalMarks,
        gradedCount: gradedSubjects.length,
        meritPosition: null,
      };
    });

    return rankTabulationStudents(built);
  }, [activeDeptId, activeExam, gradingScale, isDemoMode, isDeptAdmin, liveGrades, termSubjects, tick]);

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

  const handleTogglePublish = () => {
    if (!activeExam) return;
    const next = !activeExam.is_published;
    bdEducationService.toggleExamTermPublish(activeExam.id, next);
    setTick((t) => t + 1);
    setToastMsg(
      next
        ? `Published ${activeExam.name} results to Student & Guardian portals.`
        : `Unpublished ${activeExam.name} (set back to Draft).`
    );
  };

  const handleCreateExamTerm = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newTermName.trim()) return;
    const created = bdEducationService.createExamTerm({
      program_id: parentProgram?.id ?? null,
      program_slug: parentProgram?.slug ?? null,
      academic_year: "2026",
      name: newTermName.trim(),
      exam_type: newTermType,
    });
    setSelectedExamId(created.id);
    setNewTermName("");
    setNewTermOpen(false);
    setTick((t) => t + 1);
    setToastMsg(`Created exam term "${created.name}".`);
  };

  const handleExportCsv = () => {
    const headers = [
      "Merit Rank",
      "Roll / ID",
      "Student Name",
      ...termSubjects.map((s) => s.code),
      "Total Marks",
      "4th Sub Bonus",
      "Final GPA",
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
        ungraded ? "—" : `+${r.optionalBonusPoints.toFixed(2)}`,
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
    a.download = `tabulation-${activeDept?.code || "unit"}-${activeTermName.replace(/\s+/g, "-")}.csv`;
    a.click();
    URL.revokeObjectURL(url);
    setToastMsg("Exported official Tabulation Sheet CSV.");
  };

  return (
    <div className="w-full space-y-6 pb-16">
      <Toast
        open={Boolean(toastMsg)}
        message={toastMsg ?? ""}
        tone="success"
        onClose={() => setToastMsg(null)}
      />

      <PageHeader
        title="Exam Terms, Tabulation & Report Cards"
        description="Official Bangladesh Board GPA 5.00 (4th-subject bonus & separate CQ/MCQ pass) and University CGPA 4.00 tabulation sheets with bilingual Progress Report Cards."
        actions={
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
                  <th className="py-3 px-4 text-right">4th Sub Bonus</th>
                  <th className="py-3 px-4 text-right">Final GPA</th>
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
                        : row.optionalBonusPoints > 0
                        ? `+${row.optionalBonusPoints.toFixed(2)}`
                        : "0.00"}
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
            ? `${reportCardStudent.studentName} • ${activeTermName} • ${activeExam?.name || ""}`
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
                      ? `${activeExam?.name || "বার্ষিক পরীক্ষা"} — প্রগ্রেস রিপোর্ট`
                      : `${activeExam?.name || "Annual Exam"} — Progress Report`}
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
                    {activeTermName} · {activeDept?.code}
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
                          {sub.isOptionalSubject && (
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
                    {printLang === "bn" ? "৪র্থ বিষয় বোনাস" : "4th Subject Bonus"}
                  </span>
                  <strong className="text-base font-semibold text-brand tabular-nums">
                    {!isDemoMode && reportCardStudent.gradedCount === 0
                      ? "—"
                      : `+${reportCardStudent.optionalBonusPoints.toFixed(2)}`}
                  </strong>
                </div>
                <div>
                  <span className="text-fg-muted block">
                    {printLang === "bn" ? "চূড়ান্ত জিপিএ" : "Final GPA"}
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
        description="Add Half-Yearly, Annual, Pre-Test, Test, or Semester Final exam cycle."
      >
        <form onSubmit={handleCreateExamTerm} className="space-y-4">
          <div>
            <label className="block text-xs font-medium text-fg-muted mb-1">
              Exam Term Name
            </label>
            <input
              type="text"
              value={newTermName}
              onChange={(e) => setNewTermName(e.target.value)}
              placeholder="e.g. Annual Exam 2026"
              className="w-full h-11 px-3 rounded-xl bg-surface border border-line text-sm text-fg focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
              required
            />
          </div>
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
