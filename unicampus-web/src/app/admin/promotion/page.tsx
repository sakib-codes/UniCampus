"use client";

import React, { useCallback, useEffect, useMemo, useState } from "react";
import {
  AlertTriangle,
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
  rankTabulationStudents,
} from "@/lib/gradingEngine";
import { resolveEffectiveGradingScale } from "@/lib/academicPrograms";
import {
  buildPromotionPlan,
  evaluateTabulationStudent,
  filterGradesForPromotionTerm,
  filterPromotionCohortProfiles,
} from "@/lib/tabulationUtils";
import {
  isUuid,
  supabaseSyncBridge,
  type SyncStudentGradeRow,
} from "@/lib/supabase/syncBridge";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { ExamTerm, PromotionRecord } from "@/types/admin";

export default function AdminPromotionPage() {
  const { currentUser, isDeptAdmin, effectiveDeptId, isDemoMode } = useAdminAuth();
  const [tick, setTick] = useState(0);
  const [liveGrades, setLiveGrades] = useState<SyncStudentGradeRow[]>([]);
  const [selectedDeptId, setSelectedDeptId] = useState("");
  const [selectedExamId, setSelectedExamId] = useState("");
  const [fromTerm, setFromTerm] = useState("");
  const [toTerm, setToTerm] = useState("");
  const [academicYear, setAcademicYear] = useState(() =>
    String(new Date().getFullYear() + 1)
  );
  const [autoMeritRoll, setAutoMeritRoll] = useState(true);
  const [excludedIds, setExcludedIds] = useState<Set<string>>(new Set());
  const [overrideIncludedIds, setOverrideIncludedIds] = useState<Set<string>>(new Set());
  const [isPromoting, setIsPromoting] = useState(false);
  const [toastMsg, setToastMsg] = useState<string | null>(null);
  const [toastTone, setToastTone] = useState<"success" | "danger">("success");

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
  const gradingScale = resolveEffectiveGradingScale(parentProgram);

  const examTerms = useMemo<ExamTerm[]>(() => {
    void tick;
    return bdEducationService.getExamTerms(parentProgram?.slug);
  }, [parentProgram?.slug, tick]);

  const activeExam = useMemo(() => {
    const explicit = examTerms.find((e) => e.id === selectedExamId);
    if (explicit) return explicit;
    const publishedFinal = examTerms.find(
      (e) =>
        (e.exam_type === "annual" || e.exam_type === "semester_final") &&
        e.is_published
    );
    if (publishedFinal) return publishedFinal;
    const anyPublished = examTerms.find((e) => e.is_published);
    return anyPublished || examTerms[0] || null;
  }, [examTerms, selectedExamId]);
  const activeExamId = activeExam?.id ?? "";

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
    window.addEventListener("unicampus:profiles-updated", bump);
    return () => {
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:profiles-updated", bump);
    };
  }, []);

  useEffect(() => {
    let active = true;
    const loadGrades = async () => {
      if (isDemoMode || !supabaseSyncBridge.isLive()) {
        let localGrades: SyncStudentGradeRow[] = [];
        try {
          const raw = localStorage.getItem("unicampus:all-student-grades");
          if (raw) {
            const parsed = JSON.parse(raw) as SyncStudentGradeRow[];
            if (Array.isArray(parsed)) {
              localGrades = parsed;
            }
          }
        } catch {
          // ignore storage errors
        }
        if (active) setLiveGrades(localGrades);
        return;
      }
      const grades = await supabaseSyncBridge.fetchStudentGrades(
        activeExamId && isUuid(activeExamId) ? { examTermId: activeExamId } : undefined
      );
      if (active) setLiveGrades(grades);
    };
    void loadGrades();
    const refreshGrades = () => {
      void loadGrades().then(() => {
        if (active) setTick((t) => t + 1);
      });
    };
    window.addEventListener("unicampus:grades-updated", refreshGrades);
    return () => {
      active = false;
      window.removeEventListener("unicampus:grades-updated", refreshGrades);
    };
  }, [activeExamId, isDemoMode, tick]);

  const termLabels = useMemo(() => {
    void tick;
    if (!activeDeptId) return [];
    return adminService.getDepartmentTermLabels(activeDeptId);
  }, [activeDeptId, tick]);

  const activeFromTerm =
    fromTerm && termLabels.includes(fromTerm) ? fromTerm : termLabels[0] || "";
  const fromIdx = termLabels.indexOf(activeFromTerm);
  const toTermOptions = useMemo(() => {
    const forwardTerms =
      fromIdx >= 0 ? termLabels.slice(fromIdx + 1) : termLabels;
    return [
      ...forwardTerms.map((t) => ({ value: t, label: t })),
      { value: "Graduated", label: "Graduated / Alumni" },
    ];
  }, [fromIdx, termLabels]);
  const suggestedNextTerm =
    fromIdx >= 0 && fromIdx + 1 < termLabels.length
      ? termLabels[fromIdx + 1]
      : "Graduated";
  const activeToTerm =
    toTerm && toTermOptions.some((opt) => opt.value === toTerm)
      ? toTerm
      : suggestedNextTerm;

  const { candidates, unassignedProfiles } = useMemo(() => {
    void tick;
    if (isDeptAdmin && !activeDeptId) {
      return { candidates: [], unassignedProfiles: [] };
    }

    const graduatedProfileIds = new Set(
      bdEducationService
        .getPromotionHistory()
        .filter((r) => r.status === "graduated" && r.student_profile_id)
        .map((r) => r.student_profile_id)
    );

    const { cohort, unassigned } = filterPromotionCohortProfiles(
      adminService.getProfiles(),
      {
        activeDeptId,
        activeFromTerm,
        graduatedProfileIds,
      }
    );

    const gradesByStudent = new Map<string, SyncStudentGradeRow[]>();
    const addGradeKey = (rawKey: string | null | undefined, row: SyncStudentGradeRow) => {
      const k = rawKey?.trim().toLowerCase();
      if (!k) return;
      const list = gradesByStudent.get(k) || [];
      if (!list.includes(row)) list.push(row);
      gradesByStudent.set(k, list);
    };

    const scopedGrades = filterGradesForPromotionTerm(liveGrades, {
      activeFromTerm,
      activeExam,
      activeDeptId,
      requireSubmitted: true,
      requirePublished: true,
    });
    for (const g of scopedGrades) {
      addGradeKey(g.studentId, g);
      addGradeKey(g.studentProfileId, g);
    }

    const mapped = cohort.map((p, idx) => {
      const sid = p.student_id || `STU-${String(idx + 1).padStart(3, "0")}`;

      const sidKey = sid.trim().toLowerCase();
      const pidKey = p.id.trim().toLowerCase();
      const studentGrades = [
        ...(gradesByStudent.get(sidKey) || []),
        ...(gradesByStudent.get(pidKey) || []),
      ].filter((row, index, arr) => arr.indexOf(row) === index);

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

      const entries = studentGrades.map((g) => ({
        courseCode: g.courseCode,
        courseTitle: g.courseTitle,
        totalMarks: g.total,
        gpa: g.gpa,
        credits:
          typeof g.credits === "number" && Number.isFinite(g.credits) && g.credits >= 0
            ? g.credits
            : gradingScale === "gpa_5"
            ? 0
            : 3,
        letterGrade: g.letterGrade,
        isOptionalSubject: Boolean(g.isOptionalSubject),
        passedComponents:
          g.gpa > 0 &&
          g.cqPassed !== false &&
          g.mcqPassed !== false &&
          g.practicalPassed !== false,
      }));
      const summary = evaluateTabulationStudent(entries, gradingScale);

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
    });

    return {
      candidates: rankTabulationStudents(mapped),
      unassignedProfiles: unassigned,
    };
  }, [activeDeptId, activeExam, activeFromTerm, gradingScale, isDeptAdmin, liveGrades, tick]);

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

  const isCandidateSelected = useCallback(
    (c: { profileId: string; isPass: boolean }) =>
      c.isPass ? !excludedIds.has(c.profileId) : overrideIncludedIds.has(c.profileId),
    [excludedIds, overrideIncludedIds]
  );

  const profilesById = useMemo(() => {
    void tick;
    const map = new Map<string, ReturnType<typeof adminService.getProfiles>[number]>();
    for (const p of adminService.getProfiles()) {
      map.set(p.id, p);
    }
    return map;
  }, [tick]);

  const occupiedTargetRolls = useMemo(() => {
    void tick;
    if (!activeToTerm || activeToTerm === "Graduated") return [];
    const candidateIds = new Set(candidates.map((c) => c.profileId));
    const targetLower = activeToTerm.trim().toLowerCase();
    const rolls: number[] = [];
    for (const p of adminService.getProfiles()) {
      if (p.role !== "student" || !p.is_approved) continue;
      if (candidateIds.has(p.id)) continue;
      if (activeDeptId && p.department_id !== activeDeptId) continue;
      if (p.semester_name?.trim().toLowerCase() !== targetLower) continue;
      if (typeof p.class_roll === "number" && Number.isInteger(p.class_roll) && p.class_roll > 0) {
        rolls.push(p.class_roll);
      }
    }
    return rolls;
  }, [activeDeptId, activeToTerm, candidates, tick]);

  const promotionPlan = useMemo(
    () =>
      buildPromotionPlan(candidates, {
        isSelected: isCandidateSelected,
        departmentId: activeDeptId,
        fromTerm: activeFromTerm,
        toTerm: activeToTerm,
        autoMeritRoll,
        occupiedTargetRolls,
      }),
    [
      activeDeptId,
      activeFromTerm,
      activeToTerm,
      autoMeritRoll,
      candidates,
      isCandidateSelected,
      occupiedTargetRolls,
    ]
  );

  const toggleStudent = (c: { profileId: string; isPass: boolean }) => {
    if (c.isPass) {
      setExcludedIds((prev) => {
        const next = new Set(prev);
        if (next.has(c.profileId)) next.delete(c.profileId);
        else next.add(c.profileId);
        return next;
      });
    } else {
      setOverrideIncludedIds((prev) => {
        const next = new Set(prev);
        if (next.has(c.profileId)) next.delete(c.profileId);
        else next.add(c.profileId);
        return next;
      });
    }
  };

  const selectedPromoteCount = useMemo(
    () => candidates.filter(isCandidateSelected).length,
    [candidates, isCandidateSelected]
  );

  const handleRunPromotion = async () => {
    if (
      candidates.length === 0 ||
      selectedPromoteCount === 0 ||
      !activeFromTerm ||
      !activeToTerm ||
      activeToTerm === activeFromTerm ||
      isPromoting
    ) {
      return;
    }
    setIsPromoting(true);
    try {
      const entries = promotionPlan.entries;

      await bdEducationService.executeBatchPromotion({
        entries,
        academicYear,
        actorName: currentUser?.full_name || "Admin",
      });

      setExcludedIds(new Set());
      setOverrideIncludedIds(new Set());
      setTick((t) => t + 1);
      const promotedCount = entries.filter((e) => e.status !== "retained").length;
      setToastTone("success");
      setToastMsg(
        `Successfully processed ${promotedCount} students from ${activeFromTerm} to ${activeToTerm} (${
          autoMeritRoll ? "new merit-based class rolls assigned" : "existing rolls preserved"
        }).`
      );
    } catch (err) {
      setToastTone("danger");
      setToastMsg(
        err instanceof Error && err.message
          ? err.message
          : "Failed to execute batch promotion in Supabase. Please check permissions and try again."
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
        tone={toastTone}
        onClose={() => setToastMsg(null)}
      />

      <PageHeader
        title="Annual Class Promotion & Merit Rolls"
        description="Promote batches to the next class or semester in one click and automatically re-assign Class Rolls (01, 02, 03...) by Annual Exam Merit Position."
      />

      {/* Step 1: Promotion Configuration */}
      <MotionSection>
        <div className="p-5 rounded-2xl bg-surface border border-line space-y-4">
          {!isDemoMode && (!activeExam || !activeExam.is_published) && (
            <div className="p-3.5 rounded-xl bg-warning-light border border-warning/30 flex items-start gap-2.5 text-xs text-fg">
              <AlertTriangle className="w-4 h-4 text-warning shrink-0 mt-0.5" />
              <div>
                <span className="font-semibold">Published Final / Annual Exam Term Required:</span>{" "}
                Live Mode promotion only admits submitted grades from a published Exam Term. Publish the target Exam Term under{" "}
                <strong className="font-semibold">Admin → Results</strong> before finalizing merit-based promotion.
              </div>
            </div>
          )}

          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-3 items-end">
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
                  setSelectedExamId("");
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
                Merit Exam Term
              </label>
              <Select
                value={activeExamId}
                onChange={setSelectedExamId}
                options={examTerms.map((e) => ({
                  value: e.id,
                  label: `${e.name}${e.is_published ? " (Published)" : " (Draft)"}`,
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
                options={toTermOptions}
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
                placeholder={String(new Date().getFullYear() + 1)}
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
              disabled={
                candidates.length === 0 ||
                selectedPromoteCount === 0 ||
                !activeFromTerm ||
                !activeToTerm ||
                activeToTerm === activeFromTerm ||
                isPromoting
              }
            >
              <UserCheck className="w-4 h-4" />
              <span>
                Promote {selectedPromoteCount} Students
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
                  <th className="py-3 px-4 text-right">
                    {gradingScale === "gpa_5" ? "GPA" : "CGPA"}
                  </th>
                  <th className="py-3 px-4">Action</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-line text-sm">
                {promotionPlan.previewRows.map(({ candidate: c, willPromote, newRoll }) => {
                  return (
                    <tr
                      key={c.profileId}
                      className="hover:bg-surface-2/60 transition-colors"
                    >
                      <td className="py-3 px-4">
                        <input
                          type="checkbox"
                          checked={willPromote}
                          onChange={() => toggleStudent(c)}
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
                        {c.currentRoll !== null ? String(c.currentRoll).padStart(2, "0") : "—"}
                      </td>
                      <td className="py-3 px-4 text-right font-semibold tabular-nums text-brand">
                        {newRoll !== null ? String(newRoll).padStart(2, "0") : "—"}
                      </td>
                      <td className="py-3 px-4 text-right tabular-nums text-fg">
                        {!c.hasGrades ? "0.00" : c.finalGpa.toFixed(2)}
                      </td>
                      <td className="py-3 px-4">
                        {!c.hasGrades ? (
                          willPromote ? (
                            <Badge variant="warning">{activeToTerm} (Override)</Badge>
                          ) : (
                            <Badge variant="neutral">Pending Grades</Badge>
                          )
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

      {/* Unassigned Students Panel (missing class/semester assignment) */}
      {unassignedProfiles.length > 0 && (
        <div className="rounded-2xl bg-surface border border-warning/30 p-5 space-y-3">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2 text-sm font-semibold text-fg">
              <AlertTriangle className="w-4 h-4 text-warning shrink-0" />
              <span>Unassigned Students (Missing Class / Semester)</span>
            </div>
            <Badge variant="warning">{unassignedProfiles.length} Excluded from Cohort</Badge>
          </div>
          <p className="text-xs text-fg-muted">
            These approved students do not have an active class or semester assigned yet, so they are excluded from cohort promotion until assigned in User Management.
          </p>
          <div className="divide-y divide-line">
            {unassignedProfiles.slice(0, 10).map((st) => (
              <div
                key={st.id}
                className="py-2 flex items-center justify-between gap-2 text-xs"
              >
                <span className="font-medium text-fg">{st.full_name}</span>
                <span className="font-mono text-fg-muted">
                  {st.student_id || "Pending ID"}
                </span>
              </div>
            ))}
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
            {history.slice(0, 8).map((rec) => {
              const liveId =
                profilesById.get(rec.student_profile_id)?.student_id || rec.student_id;
              const isRetained = rec.status === "retained";
              const isGraduated = rec.status === "graduated";
              return (
                <div
                  key={rec.id}
                  className="py-2.5 flex flex-wrap items-center justify-between gap-2 text-xs"
                >
                  <div className="flex items-center gap-2">
                    {isRetained ? (
                      <AlertTriangle className="w-4 h-4 text-warning shrink-0" />
                    ) : (
                      <CheckCircle2 className="w-4 h-4 text-success shrink-0" />
                    )}
                    <span className="font-semibold text-fg">{rec.student_name}</span>
                    <span className="font-mono text-fg-muted">({liveId})</span>
                  </div>
                  <div className="flex items-center gap-2 text-fg-muted">
                    <span>
                      {rec.from_term} → <strong className="text-fg">{rec.to_term}</strong>
                    </span>
                    {isRetained ? (
                      <Badge variant="warning">Retained</Badge>
                    ) : isGraduated ? (
                      <Badge variant="success">Graduated</Badge>
                    ) : rec.to_roll ? (
                      <Badge variant="brand">
                        <Award className="w-3 h-3 mr-1 inline" />
                        New Roll #{String(rec.to_roll).padStart(2, "0")}
                      </Badge>
                    ) : null}
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
}
