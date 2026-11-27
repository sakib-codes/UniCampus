"use client";

import React, { useEffect, useMemo, useState } from "react";
import {
  ArrowRight,
  Award,
  CheckCircle2,
  GraduationCap,
  History,
  UserCheck,
  Users,
} from "lucide-react";
import {
  Badge,
  Button,
  EmptyState,
  MotionSection,
  PageHeader,
  Select,
  Toast,
} from "@/components/ui";
import { Switch } from "@/components/common/Switch";
import { adminService } from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import {
  calculateBdCombinedGpa,
  rankTabulationStudents,
  type BdSubjectScoreEntry,
} from "@/lib/gradingEngine";
import {
  supabaseSyncBridge,
  type SyncStudentGradeRow,
} from "@/lib/supabase/syncBridge";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { PromotionRecord } from "@/types/admin";

export default function AdminPromotionPage() {
  const { currentUser, isDeptAdmin, effectiveDeptId, isDemoMode } = useAdminAuth();
  const [tick, setTick] = useState(0);
  const [liveGrades, setLiveGrades] = useState<SyncStudentGradeRow[]>([]);
  const [selectedDeptId, setSelectedDeptId] = useState("");
  const [fromTerm, setFromTerm] = useState("");
  const [toTerm, setToTerm] = useState("");
  const [academicYear, setAcademicYear] = useState("2027");
  const [autoMeritRoll, setAutoMeritRoll] = useState(true);
  const [excludedIds, setExcludedIds] = useState<Set<string>>(new Set());
  const [isPromoting, setIsPromoting] = useState(false);
  const [toastMsg, setToastMsg] = useState<string | null>(null);

  useEffect(() => {
    const sync = async () => {
      await Promise.all([
        adminService.hydrateFromSupabase(),
        bdEducationService.hydrateFromSupabase(),
      ]);
      if (!isDemoMode) {
        const grades = await supabaseSyncBridge.fetchStudentGrades();
        setLiveGrades(grades);
      }
      setTick((t) => t + 1);
    };
    void sync();
    const bump = () => setTick((t) => t + 1);
    const refreshGrades = () => {
      if (!isDemoMode) {
        void supabaseSyncBridge.fetchStudentGrades().then((grades) => {
          setLiveGrades(grades);
          setTick((t) => t + 1);
        });
      } else {
        setTick((t) => t + 1);
      }
    };
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    window.addEventListener("unicampus:profiles-updated", bump);
    window.addEventListener("unicampus:grades-updated", refreshGrades);
    return () => {
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:profiles-updated", bump);
      window.removeEventListener("unicampus:grades-updated", refreshGrades);
    };
  }, [isDemoMode]);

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
  const gradingScale = parentProgram?.grading_scale ?? "gpa_5";

  const termLabels = useMemo(() => {
    void tick;
    if (!activeDeptId) return [];
    return adminService.getDepartmentTermLabels(activeDeptId);
  }, [activeDeptId, tick]);

  const activeFromTerm =
    fromTerm && termLabels.includes(fromTerm) ? fromTerm : termLabels[0] || "";
  const fromIdx = termLabels.indexOf(activeFromTerm);
  const suggestedNextTerm =
    fromIdx >= 0 && fromIdx + 1 < termLabels.length
      ? termLabels[fromIdx + 1]
      : "Graduated";
  const activeToTerm = toTerm || suggestedNextTerm;

  const candidates = useMemo(() => {
    void tick;
    if (isDeptAdmin && !activeDeptId) return [];

    const graduatedProfileIds = new Set(
      bdEducationService
        .getPromotionHistory()
        .filter((r) => r.status === "graduated" && r.student_profile_id)
        .map((r) => r.student_profile_id)
    );

    const profiles = adminService
      .getProfiles()
      .filter(
        (p) =>
          p.role === "student" &&
          p.is_approved &&
          p.account_status !== "suspended" &&
          p.semester_name !== "Graduated" &&
          !p.academic_year?.startsWith("Graduated") &&
          !graduatedProfileIds.has(p.id) &&
          (!activeDeptId || p.department_id === activeDeptId) &&
          (!activeFromTerm || !p.semester_name || p.semester_name === activeFromTerm)
      );

    const gradesByStudent = new Map<string, SyncStudentGradeRow[]>();
    if (!isDemoMode) {
      for (const g of liveGrades) {
        if (
          activeFromTerm &&
          g.semesterName &&
          g.semesterName.toLowerCase() !== activeFromTerm.toLowerCase()
        ) {
          continue;
        }
        const key = g.studentId || g.studentProfileId || "";
        if (!key) continue;
        const list = gradesByStudent.get(key) || [];
        list.push(g);
        gradesByStudent.set(key, list);
      }
    }

    const mapped = profiles.map((p, idx) => {
      const sid = p.student_id || `STU-${String(idx + 1).padStart(3, "0")}`;
      if (isDemoMode) {
        const simulatedGpa = Number((3.6 + ((idx * 37) % 140) / 100).toFixed(2));
        const gpa = Math.min(5.0, simulatedGpa);
        const totalMarks = Math.round(520 + gpa * 75);
        return {
          profileId: p.id,
          studentId: sid,
          studentName: p.full_name,
          currentRoll: p.class_roll ?? idx + 1,
          hasGrades: true,
          isPass: gpa >= 1.0,
          finalGpa: gpa,
          totalMarks,
        };
      }

      const studentGrades =
        gradesByStudent.get(sid) || gradesByStudent.get(p.id) || [];
      if (studentGrades.length === 0) {
        return {
          profileId: p.id,
          studentId: sid,
          studentName: p.full_name,
          currentRoll: p.class_roll ?? idx + 1,
          hasGrades: false,
          isPass: false,
          finalGpa: 0,
          totalMarks: 0,
        };
      }

      if (gradingScale === "gpa_5") {
        const entries: BdSubjectScoreEntry[] = studentGrades.map((g) => ({
          courseCode: g.courseCode,
          courseTitle: g.courseTitle,
          totalMarks: g.total,
          gpa: g.gpa,
          letterGrade: g.letterGrade,
          isOptionalSubject: Boolean(g.isOptionalSubject),
          passedComponents:
            g.gpa > 0 &&
            g.cqPassed !== false &&
            g.mcqPassed !== false &&
            g.practicalPassed !== false,
        }));
        const summary = calculateBdCombinedGpa(entries);
        return {
          profileId: p.id,
          studentId: sid,
          studentName: p.full_name,
          currentRoll: p.class_roll ?? idx + 1,
          hasGrades: true,
          isPass: summary.isPass,
          finalGpa: summary.finalGpa,
          totalMarks: summary.totalMarks,
        };
      }

      const totalCredits = studentGrades.reduce(
        (sum, g) => sum + (g.credits > 0 ? g.credits : 3),
        0
      );
      const weightedPoints = studentGrades.reduce(
        (sum, g) => sum + g.gpa * (g.credits > 0 ? g.credits : 3),
        0
      );
      const cgpa =
        totalCredits > 0 ? Number((weightedPoints / totalCredits).toFixed(2)) : 0;
      const totalMarks = Number(
        studentGrades.reduce((sum, g) => sum + (g.total || 0), 0).toFixed(1)
      );
      const allPassed = studentGrades.every((g) => g.gpa > 0);
      return {
        profileId: p.id,
        studentId: sid,
        studentName: p.full_name,
        currentRoll: p.class_roll ?? idx + 1,
        hasGrades: true,
        isPass: allPassed && cgpa >= 1.0,
        finalGpa: cgpa,
        totalMarks,
      };
    });

    return rankTabulationStudents(mapped);
  }, [activeDeptId, activeFromTerm, gradingScale, isDemoMode, isDeptAdmin, liveGrades, tick]);

  const history = useMemo<PromotionRecord[]>(() => {
    void tick;
    const all = bdEducationService.getPromotionHistory();
    if (isDeptAdmin) {
      return lockedDeptId ? all.filter((r) => r.department_id === lockedDeptId) : [];
    }
    if (effectiveDeptId && effectiveDeptId !== "all") {
      return all.filter((r) => r.department_id === effectiveDeptId);
    }
    return all;
  }, [effectiveDeptId, isDeptAdmin, lockedDeptId, tick]);

  const toggleStudent = (profileId: string) => {
    setExcludedIds((prev) => {
      const next = new Set(prev);
      if (next.has(profileId)) next.delete(profileId);
      else next.add(profileId);
      return next;
    });
  };

  const handleRunPromotion = async () => {
    if (candidates.length === 0 || isPromoting) return;
    setIsPromoting(true);
    try {
      let nextRoll = 1;
      const entries = candidates.map((c) => {
        const selectedForPromo = !excludedIds.has(c.profileId) && c.isPass;
        const status: "promoted" | "retained" | "graduated" = !selectedForPromo
          ? "retained"
          : activeToTerm === "Graduated"
          ? "graduated"
          : "promoted";
        const assignedRoll =
          status === "promoted"
            ? autoMeritRoll
              ? nextRoll++
              : c.currentRoll
            : c.currentRoll;

        return {
          studentProfileId: c.profileId,
          studentId: c.studentId,
          studentName: c.studentName,
          departmentId: activeDeptId,
          fromTerm: activeFromTerm || "Class 1",
          toTerm: status === "retained" ? activeFromTerm || "Class 1" : activeToTerm,
          fromRoll: c.currentRoll,
          toRoll: assignedRoll,
          meritPosition: c.meritPosition,
          gpa: c.finalGpa,
          totalMarks: c.totalMarks,
          status,
        };
      });

      await bdEducationService.executeBatchPromotion({
        entries,
        academicYear,
        actorName: currentUser?.full_name || "Admin",
      });

      setExcludedIds(new Set());
      setTick((t) => t + 1);
      const promotedCount = entries.filter((e) => e.status !== "retained").length;
      setToastMsg(
        `Successfully processed ${promotedCount} students from ${activeFromTerm} to ${activeToTerm} (${
          autoMeritRoll ? "new merit-based class rolls assigned" : "existing rolls preserved"
        }).`
      );
    } finally {
      setIsPromoting(false);
    }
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
        title="Annual Class Promotion & Merit Rolls"
        description="Promote batches to the next class or semester in one click and automatically re-assign Class Rolls (01, 02, 03...) by Annual Exam Merit Position."
      />

      {/* Step 1: Promotion Configuration */}
      <MotionSection>
        <div className="p-5 rounded-2xl bg-surface border border-line space-y-4">
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3 items-end">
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
                  setFromTerm("");
                  setToTerm("");
                }}
                options={departments.map((d) => ({
                  value: d.id,
                  label: `${d.code} · ${d.name}`,
                }))}
              />
            </div>

            <div>
              <label className="block text-xs font-medium text-fg-muted mb-1">
                Promote From
              </label>
              <Select
                value={activeFromTerm}
                onChange={(val) => {
                  setFromTerm(val);
                  setToTerm("");
                }}
                options={termLabels.map((t) => ({ value: t, label: t }))}
              />
            </div>

            <div>
              <label className="block text-xs font-medium text-fg-muted mb-1">
                Promote To
              </label>
              <Select
                value={activeToTerm}
                onChange={setToTerm}
                options={[
                  ...termLabels.map((t) => ({ value: t, label: t })),
                  { value: "Graduated", label: "Graduated / Alumni" },
                ]}
              />
            </div>

            <div>
              <label className="block text-xs font-medium text-fg-muted mb-1">
                New Academic Year
              </label>
              <input
                type="text"
                value={academicYear}
                onChange={(e) => setAcademicYear(e.target.value)}
                placeholder="2027"
                className="w-full h-11 px-3 rounded-xl bg-surface-2 border border-line text-sm text-fg tabular-nums focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
              />
            </div>
          </div>

          <div className="flex flex-wrap items-center justify-between gap-4 pt-3 border-t border-line">
            <div className="flex items-center gap-3">
              <Switch
                checked={autoMeritRoll}
                onChange={setAutoMeritRoll}
                ariaLabel="Auto-assign new class rolls by merit order"
              />
              <div>
                <div className="text-sm font-medium text-fg">
                  Auto-Assign New Class Rolls by Merit Order (01, 02, 03...)
                </div>
                <div className="text-xs text-fg-muted">
                  Standard Bangladesh school promotion rule: #1 merit gets Roll 01 in the next class.
                </div>
              </div>
            </div>

            <Button
              type="button"
              variant="primary"
              size="md"
              onClick={handleRunPromotion}
              disabled={candidates.length === 0 || isPromoting}
            >
              <UserCheck className="w-4 h-4" />
              <span>
                Promote{" "}
                {
                  candidates.filter(
                    (c) => !excludedIds.has(c.profileId) && c.isPass
                  ).length
                }{" "}
                Students
              </span>
              <ArrowRight className="w-4 h-4" />
            </Button>
          </div>
        </div>
      </MotionSection>

      {/* Step 2: Candidate Preview Table */}
      {candidates.length === 0 ? (
        <EmptyState
          icon={<GraduationCap className="w-6 h-6" />}
          title={`No students enrolled in ${activeFromTerm || "this class"}`}
          description="Select a class or department with approved students to preview annual promotion."
        />
      ) : (
        <div className="rounded-2xl bg-surface border border-line overflow-hidden">
          <div className="px-5 py-3.5 border-b border-line flex items-center justify-between">
            <div className="flex items-center gap-2 text-sm font-semibold text-fg">
              <Users className="w-4 h-4 text-brand" />
              <span>
                Merit-Ranked Promotion Preview ({activeFromTerm} → {activeToTerm})
              </span>
            </div>
            <Badge variant="brand">{candidates.length} Students</Badge>
          </div>

          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse">
              <thead>
                <tr className="bg-surface-2 border-b border-line text-xs font-semibold text-fg-muted">
                  <th className="py-3 px-4">Promote</th>
                  <th className="py-3 px-4">Merit</th>
                  <th className="py-3 px-4">Student</th>
                  <th className="py-3 px-4 text-right">Current Roll</th>
                  <th className="py-3 px-4 text-right">New Roll</th>
                  <th className="py-3 px-4 text-right">GPA</th>
                  <th className="py-3 px-4">Action</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-line text-sm">
                {candidates.map((c, idx) => {
                  const willPromote = !excludedIds.has(c.profileId) && c.isPass;
                  const newRoll = willPromote
                    ? autoMeritRoll
                      ? idx + 1
                      : c.currentRoll
                    : c.currentRoll;
                  return (
                    <tr
                      key={c.profileId}
                      className="hover:bg-surface-2/60 transition-colors"
                    >
                      <td className="py-3 px-4">
                        <input
                          type="checkbox"
                          checked={willPromote}
                          onChange={() => toggleStudent(c.profileId)}
                          className="w-4 h-4 accent-brand rounded cursor-pointer"
                          aria-label={`Promote ${c.studentName}`}
                        />
                      </td>
                      <td className="py-3 px-4">
                        <Badge variant={c.meritPosition && c.meritPosition <= 3 ? "brand" : "neutral"}>
                          {c.meritPosition ? `#${c.meritPosition}` : "—"}
                        </Badge>
                      </td>
                      <td className="py-3 px-4">
                        <div className="font-medium text-fg">{c.studentName}</div>
                        <div className="text-xs font-mono text-fg-muted">{c.studentId}</div>
                      </td>
                      <td className="py-3 px-4 text-right tabular-nums text-fg-muted">
                        {String(c.currentRoll).padStart(2, "0")}
                      </td>
                      <td className="py-3 px-4 text-right font-semibold tabular-nums text-brand">
                        {willPromote ? String(newRoll).padStart(2, "0") : "—"}
                      </td>
                      <td className="py-3 px-4 text-right tabular-nums text-fg">
                        {!isDemoMode && !c.hasGrades ? "0.00" : c.finalGpa.toFixed(2)}
                      </td>
                      <td className="py-3 px-4">
                        {!isDemoMode && !c.hasGrades ? (
                          <Badge variant="neutral">Pending</Badge>
                        ) : (
                          <Badge variant={willPromote ? "success" : "warning"}>
                            {willPromote ? activeToTerm : "Retained"}
                          </Badge>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* Recent Promotion Ledger */}
      {history.length > 0 && (
        <div className="rounded-2xl bg-surface border border-line p-5 space-y-3">
          <div className="flex items-center gap-2 text-sm font-semibold text-fg">
            <History className="w-4 h-4 text-brand" />
            <span>Recent Promotion History</span>
          </div>
          <div className="divide-y divide-line">
            {history.slice(0, 8).map((rec) => (
              <div
                key={rec.id}
                className="py-2.5 flex flex-wrap items-center justify-between gap-2 text-xs"
              >
                <div className="flex items-center gap-2">
                  <CheckCircle2 className="w-4 h-4 text-success shrink-0" />
                  <span className="font-semibold text-fg">{rec.student_name}</span>
                  <span className="font-mono text-fg-muted">({rec.student_id})</span>
                </div>
                <div className="flex items-center gap-2 text-fg-muted">
                  <span>
                    {rec.from_term} → <strong className="text-fg">{rec.to_term}</strong>
                  </span>
                  {rec.to_roll && (
                    <Badge variant="brand">
                      <Award className="w-3 h-3 mr-1 inline" />
                      New Roll #{String(rec.to_roll).padStart(2, "0")}
                    </Badge>
                  )}
                </div>
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}
