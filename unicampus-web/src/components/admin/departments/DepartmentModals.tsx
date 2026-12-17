"use client";

import React, { useState, useEffect, useMemo } from "react";
import {
  Building2,
  Users,
  BookOpen,
  Settings,
  Plus,
  Trash2,
  Lock,
  Unlock,
} from "lucide-react";
import { Button, Collapse, Modal, Select, TabPanel } from "@/components/ui";
import { Switch } from "@/components/common/Switch";
import type { DepartmentData } from "./departmentsData";
import type {
  AcademicProgram,
  DepartmentBillingModel,
  DepartmentCreditMode,
  SubjectCreditMode,
} from "@/types/admin";
import {
  clampProgramSemesters,
  formatProgramDuration,
  formatYearSemester,
  getSemestersForCount,
  isOrdinalSemester,
  MAX_PROGRAM_SEMESTERS,
  MIN_PROGRAM_SEMESTERS,
} from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";

const SEMESTER_COUNT_OPTIONS = Array.from(
  { length: MAX_PROGRAM_SEMESTERS - MIN_PROGRAM_SEMESTERS + 1 },
  (_, idx) => {
    const count = MIN_PROGRAM_SEMESTERS + idx;
    const label =
      count % 2 === 0
        ? `${count} Semesters (${count / 2} ${count / 2 === 1 ? "Year" : "Years"})`
        : `${count} Semesters`;
    return { value: String(count), label };
  }
);

const CREDIT_MODE_OPTIONS: { value: DepartmentCreditMode; label: string }[] = [
  { value: "inherit", label: "Inherit from Program" },
  { value: "closed", label: "Closed Credit (Fixed Syllabus)" },
  { value: "hybrid", label: "Hybrid (Locked Core + Open Electives)" },
  { value: "open", label: "Open Credit (Full Advising)" },
];

const BILLING_MODEL_OPTIONS: { value: DepartmentBillingModel; label: string }[] = [
  { value: "inherit", label: "Inherit from Program" },
  { value: "monthly", label: "Monthly Tuition" },
  { value: "fixed_term", label: "Fixed Term Fee" },
  { value: "per_credit", label: "Per-Credit Rate + Base Fee" },
];

const FIELD_CLASS =
  "w-full min-h-[44px] bg-surface-2 border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-xl px-3.5 py-2 text-xs text-fg";

interface DepartmentModalsProps {
  isAddModalOpen: boolean;
  onCloseAddModal: () => void;
  newDeptName: string;
  onNewDeptNameChange: (v: string) => void;
  newDeptCode: string;
  onNewDeptCodeChange: (v: string) => void;
  newDeptCodeNum: string;
  onNewDeptCodeNumChange: (v: string) => void;
  newDeptHod: string;
  onNewDeptHodChange: (v: string) => void;
  newDeptOffice: string;
  onNewDeptOfficeChange: (v: string) => void;
  newDeptCapacity: string;
  onNewDeptCapacityChange: (v: string) => void;
  newDeptFacultyCount: string;
  onNewDeptFacultyCountChange: (v: string) => void;
  newDeptSemesterCount?: string;
  onNewDeptSemesterCountChange?: (v: string) => void;
  newDeptProgramId?: string;
  onNewDeptProgramIdChange?: (v: string) => void;
  newDeptCreditMode?: DepartmentCreditMode;
  onNewDeptCreditModeChange?: (v: DepartmentCreditMode) => void;
  newDeptBillingModel?: DepartmentBillingModel;
  onNewDeptBillingModelChange?: (v: DepartmentBillingModel) => void;
  enabledPrograms?: AcademicProgram[];
  onCreateDepartment: (e: React.FormEvent) => void;
  selectedRosterDept: DepartmentData | null;
  onCloseRosterDept: () => void;
  selectedCurriculumDept: DepartmentData | null;
  onCloseCurriculumDept: () => void;
  onCreateSubject?: (
    deptId: string,
    subject: {
      code: string;
      title: string;
      credit: number;
      type: "Theory" | "Lab";
      semester_name: string;
      credit_mode: SubjectCreditMode;
      is_optional_subject: boolean;
      prerequisites?: string[];
    }
  ) => void;
  onDeleteSubject?: (subjectId?: string, code?: string) => void;
  onDeleteDepartment?: (dept: DepartmentData) => void;
  onDeleteTerm?: (deptId: string, termName: string) => void;
  onToggleSubjectCreditMode?: (
    subjectId: string,
    nextMode: SubjectCreditMode,
    courseCode: string
  ) => void;
  onAssignSubjectTeacher?: (
    subjectId: string,
    courseCode: string,
    teacherId: string | null,
    teacherName: string | null
  ) => void;
  onUpdateSubjectPrerequisites?: (
    subjectId: string,
    courseCode: string,
    prerequisites: string[]
  ) => void;
  onUpdateSemesterCount?: (deptId: string, totalSemesters: number) => void;
  selectedSettingsDept: DepartmentData | null;
  onCloseSettingsDept: () => void;
  onSaveSettings: (
    dept: DepartmentData,
    updates: {
      programId?: string | null;
      creditMode?: DepartmentCreditMode;
      minCredits?: number | null;
      maxCredits?: number | null;
      billingModel?: DepartmentBillingModel;
      monthlyTuitionFee?: number | null;
      perCreditRate?: number | null;
      baseTermFee?: number | null;
      hodName: string;
      headTeacherId?: string | null;
      office: string;
      status: "Accredited • Active" | "Pending Review";
      totalStudents: number;
      totalSemesters?: number;
      deptAdminName?: string;
      deptAdminEmail?: string;
    }
  ) => void;
  onShowToast: (msg: string) => void;
  isDeptAdmin?: boolean;
  allFaculty?: {
    id: string;
    name: string;
    departmentId: string;
    code?: string | null;
  }[];
}

export function DepartmentModals({
  isAddModalOpen,
  onCloseAddModal,
  newDeptName,
  onNewDeptNameChange,
  newDeptCode,
  onNewDeptCodeChange,
  newDeptCodeNum,
  onNewDeptCodeNumChange,
  newDeptHod,
  onNewDeptHodChange,
  newDeptOffice,
  onNewDeptOfficeChange,
  newDeptCapacity,
  onNewDeptCapacityChange,
  newDeptFacultyCount,
  onNewDeptFacultyCountChange,
  newDeptSemesterCount = "8",
  onNewDeptSemesterCountChange,
  newDeptProgramId = "",
  onNewDeptProgramIdChange,
  newDeptCreditMode = "inherit",
  onNewDeptCreditModeChange,
  newDeptBillingModel = "inherit",
  onNewDeptBillingModelChange,
  enabledPrograms = [],
  onCreateDepartment,
  selectedRosterDept,
  onCloseRosterDept,
  selectedCurriculumDept,
  onCloseCurriculumDept,
  onCreateSubject,
  onDeleteSubject,
  onDeleteDepartment,
  onDeleteTerm,
  onToggleSubjectCreditMode,
  onAssignSubjectTeacher,
  onUpdateSubjectPrerequisites,
  onUpdateSemesterCount,
  selectedSettingsDept,
  onCloseSettingsDept,
  onSaveSettings,
  onShowToast,
  isDeptAdmin = false,
  allFaculty = [],
}: DepartmentModalsProps) {
  // Settings form states
  const [settingsProgramId, setSettingsProgramId] = useState("");
  const [settingsCreditMode, setSettingsCreditMode] =
    useState<DepartmentCreditMode>("inherit");
  const [settingsMinCredits, setSettingsMinCredits] = useState("");
  const [settingsMaxCredits, setSettingsMaxCredits] = useState("");
  const [settingsBillingModel, setSettingsBillingModel] =
    useState<DepartmentBillingModel>("inherit");
  const [settingsMonthlyFee, setSettingsMonthlyFee] = useState("");
  const [settingsPerCreditRate, setSettingsPerCreditRate] = useState("");
  const [settingsBaseTermFee, setSettingsBaseTermFee] = useState("");
  const [settingsHod, setSettingsHod] = useState("");
  const [settingsHodId, setSettingsHodId] = useState<string>("");
  const [settingsOffice, setSettingsOffice] = useState("");
  const [settingsStatus, setSettingsStatus] = useState<
    "Accredited • Active" | "Pending Review"
  >("Accredited • Active");
  const [settingsStudents, setSettingsStudents] = useState("500");
  const [settingsSemesterCount, setSettingsSemesterCount] = useState("8");
  const [settingsAdminName, setSettingsAdminName] = useState("");
  const [settingsAdminEmail, setSettingsAdminEmail] = useState("");
  const [settingsValidationError, setSettingsValidationError] = useState("");

  // Curriculum add form state (per-term)
  const [isAddingCourse, setIsAddingCourse] = useState(false);
  const [confirmDeleteDept, setConfirmDeleteDept] = useState(false);
  const [confirmDeleteTerm, setConfirmDeleteTerm] = useState<string | null>(null);
  const [selectedSemester, setSelectedSemester] = useState<string>("1st Semester");
  const [newCourseCode, setNewCourseCode] = useState("");
  const [newCourseTitle, setNewCourseTitle] = useState("");
  const [newCourseCredit, setNewCourseCredit] = useState("3.0");
  const [newCourseType, setNewCourseType] = useState<"Theory" | "Lab">("Theory");
  const [newCourseCreditMode, setNewCourseCreditMode] =
    useState<SubjectCreditMode>("closed");
  const [newCourseOptional, setNewCourseOptional] = useState(false);
  const [newCoursePrereqs, setNewCoursePrereqs] = useState("");
  const [editingPrereqCourseId, setEditingPrereqCourseId] = useState<string | null>(null);
  const [editingPrereqInput, setEditingPrereqInput] = useState("");
  const [gradebookPolicies, setGradebookPolicies] = useState(() =>
    adminService.getGradebookPolicies()
  );

  const selectedAddProgram = useMemo(
    () => enabledPrograms.find((p) => p.id === newDeptProgramId) ?? enabledPrograms[0],
    [enabledPrograms, newDeptProgramId]
  );

  const activeDeptTermLabels = useMemo(() => {
    if (!selectedCurriculumDept) return getSemestersForCount(8);
    if (
      selectedCurriculumDept.termLabels &&
      selectedCurriculumDept.termLabels.length > 0
    ) {
      return selectedCurriculumDept.termLabels;
    }
    const dynamic = adminService.getDepartmentTermLabels(selectedCurriculumDept.id);
    if (dynamic.length > 0) return dynamic;
    return getSemestersForCount(
      clampProgramSemesters(selectedCurriculumDept.totalSemesters)
    );
  }, [selectedCurriculumDept]);

  const isCurriculumSemesterBased = useMemo(
    () =>
      activeDeptTermLabels.length > 0 &&
      activeDeptTermLabels.every((label) => isOrdinalSemester(label)),
    [activeDeptTermLabels]
  );

  const isCurriculumSchoolOrCollege =
    selectedCurriculumDept?.programTier === "primary" ||
    selectedCurriculumDept?.programTier === "secondary" ||
    selectedCurriculumDept?.programTier === "higher_secondary";

  const activeDeptSemCount = clampProgramSemesters(
    selectedCurriculumDept?.totalSemesters ?? activeDeptTermLabels.length
  );
  const activeSemester = activeDeptTermLabels.includes(selectedSemester)
    ? selectedSemester
    : activeDeptTermLabels[0] || "1st Semester";

  useEffect(() => {
    const syncPolicies = () => {
      setGradebookPolicies(adminService.getGradebookPolicies());
    };
    window.addEventListener("unicampus:gradebook-policy-updated", syncPolicies);
    return () =>
      window.removeEventListener(
        "unicampus:gradebook-policy-updated",
        syncPolicies
      );
  }, []);

  useEffect(() => {
    if (selectedCurriculumDept) {
      queueMicrotask(() => {
        const defaultSubMode: SubjectCreditMode =
          selectedCurriculumDept.effectiveCreditMode === "open"
            ? "open"
            : "closed";
        setNewCourseCreditMode(defaultSubMode);
        setNewCourseOptional(false);
        setNewCoursePrereqs("");
        setEditingPrereqCourseId(null);
        setEditingPrereqInput("");
        setNewCourseCredit(
          selectedCurriculumDept.programTier === "primary" ||
            selectedCurriculumDept.programTier === "secondary" ||
            selectedCurriculumDept.programTier === "higher_secondary"
            ? "0"
            : "3.0"
        );
      });
    }
  }, [selectedCurriculumDept]);

  useEffect(() => {
    if (selectedSettingsDept) {
      queueMicrotask(() => {
        setSettingsProgramId(selectedSettingsDept.programId || "");
        setSettingsCreditMode(selectedSettingsDept.creditMode || "inherit");
        setSettingsMinCredits(
          selectedSettingsDept.minCredits != null
            ? String(selectedSettingsDept.minCredits)
            : ""
        );
        setSettingsMaxCredits(
          selectedSettingsDept.maxCredits != null
            ? String(selectedSettingsDept.maxCredits)
            : ""
        );
        setSettingsBillingModel(selectedSettingsDept.billingModel || "inherit");
        setSettingsMonthlyFee(
          selectedSettingsDept.monthlyTuitionFee != null
            ? String(selectedSettingsDept.monthlyTuitionFee)
            : ""
        );
        setSettingsPerCreditRate(
          selectedSettingsDept.perCreditRate != null
            ? String(selectedSettingsDept.perCreditRate)
            : ""
        );
        setSettingsBaseTermFee(
          selectedSettingsDept.baseTermFee != null
            ? String(selectedSettingsDept.baseTermFee)
            : ""
        );
        setSettingsHod(selectedSettingsDept.hodName || "");
        setSettingsHodId(selectedSettingsDept.headTeacherId || "");
        setSettingsOffice(selectedSettingsDept.office || "");
        setSettingsStatus(selectedSettingsDept.status || "Accredited • Active");
        setSettingsStudents(String(selectedSettingsDept.totalStudents ?? 0));
        setSettingsSemesterCount(
          String(clampProgramSemesters(selectedSettingsDept.totalSemesters))
        );
        setSettingsAdminName(selectedSettingsDept.deptAdminName || "");
        setSettingsAdminEmail(selectedSettingsDept.deptAdminEmail || "");
        setSettingsValidationError("");
      });
    }
  }, [selectedSettingsDept]);

  const handleAddCourseSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (
      !selectedCurriculumDept ||
      !newCourseCode.trim() ||
      !newCourseTitle.trim()
    )
      return;
    const parsedCredit = Number.isFinite(parseFloat(newCourseCredit))
      ? Math.max(0, parseFloat(newCourseCredit))
      : isCurriculumSchoolOrCollege
      ? 0
      : 3.0;

    const parsedPrereqs = Array.from(
      new Set(
        newCoursePrereqs
          .split(/[,\s]+/)
          .map((code) => code.trim().toUpperCase())
          .filter((code) => Boolean(code) && code !== newCourseCode.trim().toUpperCase())
      )
    );

    onCreateSubject?.(selectedCurriculumDept.id, {
      code: newCourseCode.trim().toUpperCase(),
      title: newCourseTitle.trim(),
      credit: parsedCredit,
      type: newCourseType,
      semester_name: activeSemester,
      credit_mode: newCourseCreditMode,
      is_optional_subject: newCourseOptional,
      prerequisites: parsedPrereqs,
    });
    setNewCourseCode("");
    setNewCourseTitle("");
    setNewCourseOptional(false);
    setNewCoursePrereqs("");
    setIsAddingCourse(false);
  };

  const selectedSettingsProgram = useMemo(
    () =>
      enabledPrograms.find((p) => p.id === settingsProgramId) ??
      enabledPrograms.find((p) => p.id === selectedSettingsDept?.programId) ??
      null,
    [enabledPrograms, settingsProgramId, selectedSettingsDept?.programId]
  );

  const effectiveSettingsCreditMode =
    settingsCreditMode === "inherit"
      ? selectedSettingsProgram?.default_credit_mode ||
        selectedSettingsDept?.effectiveCreditMode ||
        "closed"
      : settingsCreditMode;

  const effectiveSettingsBillingModel =
    settingsBillingModel === "inherit"
      ? selectedSettingsProgram?.billing_model ||
        selectedSettingsDept?.effectiveBillingModel ||
        "fixed_term"
      : settingsBillingModel;

  const handleSaveParameters = () => {
    if (!selectedSettingsDept) return;
    const rawMin = settingsMinCredits.trim();
    const rawMax = settingsMaxCredits.trim();
    const minCreditsVal = rawMin ? Math.max(0, Number(rawMin)) : null;
    const maxCreditsVal = rawMax ? Math.max(0, Number(rawMax)) : null;

    if (
      (minCreditsVal !== null && !Number.isFinite(minCreditsVal)) ||
      (maxCreditsVal !== null && !Number.isFinite(maxCreditsVal))
    ) {
      setSettingsValidationError("Credit cap overrides must be valid numbers.");
      return;
    }

    const effectiveMin =
      minCreditsVal ?? selectedSettingsProgram?.min_credits ?? null;
    const effectiveMax =
      maxCreditsVal ?? selectedSettingsProgram?.max_credits ?? null;

    if (
      (minCreditsVal !== null &&
        maxCreditsVal !== null &&
        minCreditsVal > maxCreditsVal) ||
      (effectiveSettingsCreditMode !== "closed" &&
        effectiveMin !== null &&
        effectiveMax !== null &&
        effectiveMin > effectiveMax)
    ) {
      setSettingsValidationError(
        "Credit cap override must satisfy Min Credits ≤ Max Credits."
      );
      return;
    }

    setSettingsValidationError("");
    const parsedStudents = parseInt(settingsStudents, 10);
    onSaveSettings(selectedSettingsDept, {
      programId: settingsProgramId || null,
      creditMode: settingsCreditMode,
      minCredits: minCreditsVal,
      maxCredits: maxCreditsVal,
      billingModel: settingsBillingModel,
      monthlyTuitionFee: settingsMonthlyFee.trim()
        ? Math.max(0, Number(settingsMonthlyFee))
        : null,
      perCreditRate: settingsPerCreditRate.trim()
        ? Math.max(0, Number(settingsPerCreditRate))
        : null,
      baseTermFee: settingsBaseTermFee.trim()
        ? Math.max(0, Number(settingsBaseTermFee))
        : null,
      hodName: settingsHod.trim() || selectedSettingsDept.hodName,
      headTeacherId: settingsHodId || selectedSettingsDept.headTeacherId || null,
      office: settingsOffice.trim() || selectedSettingsDept.office,
      status: settingsStatus,
      totalStudents: Number.isNaN(parsedStudents)
        ? selectedSettingsDept.totalStudents
        : Math.max(0, parsedStudents),
      totalSemesters: clampProgramSemesters(
        parseInt(settingsSemesterCount, 10)
      ),
      deptAdminName: settingsAdminName.trim() || undefined,
      deptAdminEmail: settingsAdminEmail.trim() || undefined,
    });
  };

  const programSelectOptions = useMemo(
    () =>
      enabledPrograms.map((p) => ({
        value: p.id,
        label: `${p.short_label} — ${p.name}`,
      })),
    [enabledPrograms]
  );

  return (
    <>
      {/* MODAL 1: Add Academic Unit / Department */}
      <Modal
        open={isAddModalOpen}
        onClose={onCloseAddModal}
        icon={<Building2 className="w-5 h-5" aria-hidden="true" />}
        title="Create Academic Unit"
        description="Provision a department, wing, or academic group under an enabled program"
        footer={
          <>
            <Button variant="secondary" size="sm" onClick={onCloseAddModal}>
              Cancel
            </Button>
            <Button type="submit" form="add-academic-unit-form" variant="primary" size="sm">
              Confirm &amp; Provision Unit
            </Button>
          </>
        }
      >
            <form id="add-academic-unit-form" onSubmit={onCreateDepartment} className="space-y-4">
              {programSelectOptions.length > 0 && (
                <div>
                  <label
                    htmlFor="add-dept-program"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Parent Academic Program
                  </label>
                  <Select
                    id="add-dept-program"
                    ariaLabel="Parent Academic Program"
                    value={newDeptProgramId || programSelectOptions[0]?.value || ""}
                    onChange={(val) => onNewDeptProgramIdChange?.(val)}
                    options={programSelectOptions}
                    size="md"
                    variant="surface2"
                  />
                </div>
              )}

              <div>
                <label
                  htmlFor="add-dept-name"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Unit / Department Name
                </label>
                <input
                  id="add-dept-name"
                  type="text"
                  required
                  placeholder="e.g. Civil Engineering or HSC Science Group"
                  value={newDeptName}
                  onChange={(e) => onNewDeptNameChange(e.target.value)}
                  className={FIELD_CLASS}
                />
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label
                    htmlFor="add-dept-code"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Acronym / Code
                  </label>
                  <input
                    id="add-dept-code"
                    type="text"
                    required
                    placeholder="e.g. CEE or HSC-SCI"
                    value={newDeptCode}
                    onChange={(e) => onNewDeptCodeChange(e.target.value)}
                    className={`${FIELD_CLASS} font-mono`}
                  />
                </div>
                <div>
                  <label
                    htmlFor="add-dept-code-num"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Code Number
                  </label>
                  <input
                    id="add-dept-code-num"
                    type="text"
                    placeholder="e.g. CODE 18"
                    value={newDeptCodeNum}
                    onChange={(e) => onNewDeptCodeNumChange(e.target.value)}
                    className={FIELD_CLASS}
                  />
                </div>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label
                    htmlFor="add-dept-credit-mode"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Credit Mode Policy
                  </label>
                  <Select
                    id="add-dept-credit-mode"
                    ariaLabel="Credit Mode Policy"
                    value={newDeptCreditMode}
                    onChange={(val) =>
                      onNewDeptCreditModeChange?.(val as DepartmentCreditMode)
                    }
                    options={CREDIT_MODE_OPTIONS}
                    size="md"
                    variant="surface2"
                  />
                </div>
                <div>
                  <label
                    htmlFor="add-dept-billing"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Billing Model Override
                  </label>
                  <Select
                    id="add-dept-billing"
                    ariaLabel="Billing Model Override"
                    value={newDeptBillingModel}
                    onChange={(val) =>
                      onNewDeptBillingModelChange?.(val as DepartmentBillingModel)
                    }
                    options={BILLING_MODEL_OPTIONS}
                    size="md"
                    variant="surface2"
                  />
                </div>
              </div>

              <div>
                <label
                  htmlFor="add-dept-hod"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Head / Coordinator Appointee
                </label>
                <input
                  id="add-dept-hod"
                  type="text"
                  required
                  placeholder="e.g. Prof. Dr. Tariqul Anam"
                  value={newDeptHod}
                  onChange={(e) => onNewDeptHodChange(e.target.value)}
                  className={FIELD_CLASS}
                />
              </div>

              <div>
                <label
                  htmlFor="add-dept-office"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Office Location
                </label>
                <input
                  id="add-dept-office"
                  type="text"
                  placeholder="e.g. Academic Wing, Room 501"
                  value={newDeptOffice}
                  onChange={(e) => onNewDeptOfficeChange(e.target.value)}
                  className={FIELD_CLASS}
                />
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label
                    htmlFor="add-dept-capacity"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Student Capacity
                  </label>
                  <input
                    id="add-dept-capacity"
                    type="number"
                    value={newDeptCapacity}
                    onChange={(e) => onNewDeptCapacityChange(e.target.value)}
                    className={`${FIELD_CLASS} tabular-nums`}
                  />
                </div>
                <div>
                  <label
                    htmlFor="add-dept-faculty-quota"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Teacher / Faculty Quota
                  </label>
                  <input
                    id="add-dept-faculty-quota"
                    type="number"
                    value={newDeptFacultyCount}
                    onChange={(e) => onNewDeptFacultyCountChange(e.target.value)}
                    className={`${FIELD_CLASS} tabular-nums`}
                  />
                </div>
              </div>

              {!selectedAddProgram ||
              selectedAddProgram.term_type === "semester" ? (
                <div>
                  <label
                    htmlFor="add-dept-semester-count"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Program Semester Count
                  </label>
                  <Select
                    id="add-dept-semester-count"
                    ariaLabel="Program Semester Count"
                    value={newDeptSemesterCount}
                    onChange={(val) => onNewDeptSemesterCountChange?.(val)}
                    options={SEMESTER_COUNT_OPTIONS}
                    size="md"
                    variant="surface2"
                  />
                </div>
              ) : (
                <div className="p-3 rounded-xl bg-surface-2 border border-line space-y-1.5">
                  <div className="text-xs font-semibold text-fg">
                    Auto-Seeded Terms ({selectedAddProgram.term_labels.length})
                  </div>
                  <div className="flex flex-wrap gap-1.5">
                    {selectedAddProgram.term_labels.map((term) => (
                      <span
                        key={term}
                        className="px-2 py-0.5 rounded-md text-[11px] font-medium bg-surface text-fg-muted border border-line"
                      >
                        {term}
                      </span>
                    ))}
                  </div>
                </div>
              )}
            </form>
      </Modal>

      {/* MODAL 2: Faculty / Teachers Roster Modal */}
      <Modal
        open={Boolean(selectedRosterDept)}
        onClose={onCloseRosterDept}
        className="max-w-xl"
        icon={<Users className="w-5 h-5" aria-hidden="true" />}
        title={selectedRosterDept ? `Faculty Roster • ${selectedRosterDept.code}` : "Faculty Roster"}
        description={selectedRosterDept?.name}
        footer={
          selectedRosterDept ? (
            <div className="w-full flex items-center justify-between text-xs text-fg-muted">
              <span>Total: {selectedRosterDept.facultyList.length} educators</span>
              <Button variant="secondary" size="sm" onClick={onCloseRosterDept}>
                Close
              </Button>
            </div>
          ) : undefined
        }
      >
            {selectedRosterDept && (
            <div className="space-y-3">
              {selectedRosterDept.facultyList.length === 0 ? (
                <div className="p-8 rounded-xl bg-surface-2 border border-dashed border-line text-center text-xs text-fg-muted">
                  No teachers or faculty assigned to {selectedRosterDept.code} yet.
                </div>
              ) : (
                selectedRosterDept.facultyList.map((faculty, idx) => (
                  <div
                    key={faculty.id || idx}
                    className="p-3.5 rounded-xl bg-surface-2 border border-line flex items-center justify-between gap-3"
                  >
                    <div className="min-w-0">
                      <div className="font-semibold text-xs text-fg flex flex-wrap items-center gap-2">
                        <span>{faculty.name}</span>
                        <span className="text-xs font-sans text-brand bg-brand-soft px-1.5 py-0.5 rounded border border-brand/20">
                          {faculty.designation}
                        </span>
                      </div>
                      <div className="text-xs text-fg-muted mt-1 font-sans">
                        <span>{faculty.office}</span> •{" "}
                        <span className="font-sans text-fg-muted">
                          {faculty.email}
                        </span>
                      </div>
                    </div>
                    <button
                      type="button"
                      onClick={() => {
                        const assigned = selectedRosterDept.curriculumList
                          .filter(
                            (c) =>
                              c.assignedTeacherId === faculty.id ||
                              c.assignedTeacherName === faculty.name
                          )
                          .map((c) => c.code);
                        if (
                          typeof navigator !== "undefined" &&
                          navigator.clipboard
                        ) {
                          void navigator.clipboard.writeText(faculty.email);
                        }
                        onShowToast(
                          `${faculty.name} (${faculty.designation}) • ${
                            assigned.length > 0
                              ? `Courses: ${assigned.join(", ")}`
                              : "No courses assigned yet"
                          } • Email copied`
                        );
                      }}
                      className="min-h-[36px] px-3 py-1.5 rounded-lg bg-surface hover:bg-canvas text-fg-muted hover:text-fg border border-line text-xs font-semibold transition-colors shrink-0 cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                    >
                      Copy Dossier
                    </button>
                  </div>
                ))
              )}
            </div>
            )}
      </Modal>

      {/* MODAL 3: Curriculum Syllabus Modal (Dynamic Terms + Per-Course Open/Closed Toggle) */}
      <Modal
        open={Boolean(selectedCurriculumDept)}
        onClose={onCloseCurriculumDept}
        size="lg"
        icon={<BookOpen className="w-5 h-5" aria-hidden="true" />}
        title={
          selectedCurriculumDept
            ? `Curriculum Syllabus • ${selectedCurriculumDept.code}`
            : "Curriculum Syllabus"
        }
        description={
          selectedCurriculumDept
            ? `${selectedCurriculumDept.name} • ${
                isCurriculumSemesterBased
                  ? formatProgramDuration(activeDeptSemCount)
                  : `${activeDeptTermLabels.length} ${
                      selectedCurriculumDept.programTier === "higher_secondary"
                        ? "Years"
                        : "Classes"
                    }`
              }`
            : undefined
        }
        footer={
          selectedCurriculumDept ? (
            <div className="w-full flex items-center justify-between text-xs text-fg-muted">
              <span className="font-sans">
                Total in {selectedCurriculumDept.code}:{" "}
                {selectedCurriculumDept.curriculumList.length} subjects across{" "}
                {activeDeptTermLabels.length} terms
              </span>
              <Button variant="secondary" size="sm" onClick={onCloseCurriculumDept}>
                Done
              </Button>
            </div>
          ) : undefined
        }
      >
        {selectedCurriculumDept && (() => {
          const semCourses = selectedCurriculumDept.curriculumList.filter(
            (course) => course.semester === activeSemester
          );
          const semCredits = semCourses.reduce((sum, c) => sum + c.credits, 0);
          const openCount = semCourses.filter((c) => c.creditMode === "open").length;

          return (
              <div className="space-y-3.5">
                {onUpdateSemesterCount && isCurriculumSemesterBased && (
                  <div className="flex items-center justify-between gap-3 p-3 rounded-xl bg-surface-2 border border-line">
                    <span className="text-xs font-semibold text-fg-muted">
                      Program Semester Count
                    </span>
                    <div className="w-44">
                      <Select
                        ariaLabel="Edit department semester count"
                        value={String(activeDeptSemCount)}
                        onChange={(val) => {
                          const nextCount = clampProgramSemesters(
                            parseInt(val, 10)
                          );
                          onUpdateSemesterCount(
                            selectedCurriculumDept.id,
                            nextCount
                          );
                        }}
                        options={SEMESTER_COUNT_OPTIONS}
                        size="sm"
                        variant="surface"
                        menuAlign="right"
                      />
                    </div>
                  </div>
                )}

                {/* Dynamic Term Segmented Tabs */}
                <div
                  role="tablist"
                  aria-label="Select term to view or add subjects"
                  className="flex items-center gap-1 p-1 rounded-xl bg-surface-2 border border-line overflow-x-auto max-w-full [scrollbar-width:none]"
                >
                  {activeDeptTermLabels.map((term) => {
                    const isActive = activeSemester === term;
                    const countInTerm =
                      selectedCurriculumDept.curriculumList.filter(
                        (c) => c.semester === term
                      ).length;
                    return (
                      <button
                        key={term}
                        type="button"
                        role="tab"
                        aria-selected={isActive}
                        onClick={() => {
                          setSelectedSemester(term);
                          setIsAddingCourse(false);
                        }}
                        className={`h-9 px-3 rounded-lg text-xs font-medium transition-colors shrink-0 cursor-pointer whitespace-nowrap inline-flex items-center gap-1.5 ${
                          isActive
                            ? "bg-surface text-fg font-semibold border border-line/80 shadow-2xs"
                            : "text-fg-muted hover:text-fg"
                        }`}
                      >
                        <span>{term.replace(" Semester", " Sem")}</span>
                        {countInTerm > 0 && (
                          <span
                            className={`px-1.5 py-0.2 rounded-full text-[10px] font-semibold tabular-nums ${
                              isActive
                                ? "bg-brand-soft text-brand"
                                : "bg-surface text-fg-muted border border-line"
                            }`}
                          >
                            {countInTerm}
                          </span>
                        )}
                      </button>
                    );
                  })}
                </div>

                <TabPanel tabKey={activeSemester} className="space-y-3.5">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2 flex-wrap">
                      <span className="text-xs font-semibold text-fg">
                        {formatYearSemester(activeSemester)}
                      </span>
                      <span className="text-xs text-fg-muted tabular-nums">
                        • {semCourses.length}{" "}
                        {semCourses.length === 1 ? "subject" : "subjects"}
                        {semCredits > 0 ? ` (${semCredits.toFixed(1)} cr)` : ""}
                        {openCount > 0 ? ` • ${openCount} Open` : ""}
                      </span>
                    </div>
                    <div className="flex flex-wrap items-center gap-2">
                      {!isDeptAdmin &&
                        onDeleteTerm &&
                        activeDeptTermLabels.length > 1 && (
                          confirmDeleteTerm === activeSemester ? (
                            <div className="inline-flex items-center gap-1.5">
                              <button
                                type="button"
                                onClick={() => {
                                  onDeleteTerm(
                                    selectedCurriculumDept.id,
                                    activeSemester
                                  );
                                  setConfirmDeleteTerm(null);
                                }}
                                className="min-h-[38px] px-3 rounded-xl bg-danger text-on-brand text-xs font-semibold cursor-pointer transition-colors"
                              >
                                Confirm Remove {activeSemester}
                              </button>
                              <button
                                type="button"
                                onClick={() => setConfirmDeleteTerm(null)}
                                className="min-h-[38px] px-2.5 rounded-xl bg-surface-2 border border-line text-xs font-medium text-fg-muted hover:text-fg cursor-pointer"
                              >
                                Cancel
                              </button>
                            </div>
                          ) : (
                            <button
                              type="button"
                              onClick={() => setConfirmDeleteTerm(activeSemester)}
                              className="min-h-[44px] px-3 rounded-xl bg-danger-light/70 text-danger hover:bg-danger-light border border-danger/25 text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors"
                            >
                              <Trash2 className="w-3.5 h-3.5" aria-hidden="true" />
                              <span>Remove {activeSemester}</span>
                            </button>
                          )
                        )}
                      {(semCourses.length > 0 || isAddingCourse) && (
                        <button
                          type="button"
                          onClick={() => setIsAddingCourse(!isAddingCourse)}
                          className="min-h-[38px] px-3 rounded-xl bg-brand-soft text-brand hover:bg-brand/15 border border-brand/25 text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors"
                        >
                          <Plus className="w-3.5 h-3.5" aria-hidden="true" />
                          <span>
                            {isAddingCourse
                              ? "Cancel"
                              : `Add to ${activeSemester.replace(" Semester", " Sem")}`}
                          </span>
                        </button>
                      )}
                    </div>
                  </div>

                  <Collapse open={isAddingCourse} suppressStackMargin spacingClassName="pb-2">
                    <form
                      onSubmit={handleAddCourseSubmit}
                      className="p-4 rounded-xl bg-surface-2 border border-brand/40 space-y-3"
                    >
                      <div className="flex items-center justify-between gap-2 flex-wrap">
                        <div className="text-xs font-semibold text-fg flex items-center gap-1.5">
                          <Plus
                            className="w-3.5 h-3.5 text-brand"
                            aria-hidden="true"
                          />
                          <span>Add Subject to {activeSemester}</span>
                        </div>
                        <span className="text-[11px] font-medium px-2 py-0.5 rounded-full bg-brand-soft text-brand border border-brand/20">
                          {formatYearSemester(activeSemester)}
                        </span>
                      </div>

                      <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                        <div>
                          <label className="block text-xs font-semibold text-fg-muted mb-1">
                            Subject / Course Code
                          </label>
                          <input
                            type="text"
                            required
                            placeholder={`e.g. ${selectedCurriculumDept.code}-101`}
                            value={newCourseCode}
                            onChange={(e) => setNewCourseCode(e.target.value)}
                            className="w-full min-h-[40px] bg-surface border border-line rounded-lg px-3 py-1.5 text-xs font-mono text-fg focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                          />
                        </div>
                        <div>
                          <label className="block text-xs font-semibold text-fg-muted mb-1">
                            Subject / Course Title
                          </label>
                          <input
                            type="text"
                            required
                            placeholder="e.g. Physics 1st Paper or Machine Learning"
                            value={newCourseTitle}
                            onChange={(e) => setNewCourseTitle(e.target.value)}
                            className="w-full min-h-[40px] bg-surface border border-line rounded-lg px-3 py-1.5 text-xs text-fg focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                          />
                        </div>
                      </div>

                      <div className="grid grid-cols-2 gap-2.5">
                        <div>
                          <label className="block text-xs font-semibold text-fg-muted mb-1">
                            Credits {isCurriculumSchoolOrCollege ? "(0 for School/HSC)" : ""}
                          </label>
                          <input
                            type="number"
                            step="0.5"
                            min="0"
                            max="6"
                            value={newCourseCredit}
                            onChange={(e) => setNewCourseCredit(e.target.value)}
                            className="w-full min-h-[40px] bg-surface border border-line rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                          />
                        </div>
                        <div>
                          <label className="block text-xs font-semibold text-fg-muted mb-1">
                            Type
                          </label>
                          <Select
                            ariaLabel="Course Type"
                            value={newCourseType}
                            onChange={(val) =>
                              setNewCourseType(val as "Theory" | "Lab")
                            }
                            options={[
                              { value: "Theory", label: "Theory" },
                              { value: "Lab", label: "Lab / Practical" },
                            ]}
                            size="sm"
                            variant="surface"
                          />
                        </div>
                      </div>

                      {/* Closed (Fixed) vs Open Credit segmented selector */}
                      <div className="space-y-1.5">
                        <div className="text-xs font-semibold text-fg-muted">
                          Course Credit Mode
                        </div>
                        <div className="grid grid-cols-2 gap-2">
                          <button
                            type="button"
                            onClick={() => setNewCourseCreditMode("closed")}
                            className={`min-h-[40px] px-3 py-1.5 rounded-lg border text-xs font-semibold flex items-center justify-center gap-1.5 cursor-pointer transition-colors ${
                              newCourseCreditMode === "closed"
                                ? "bg-surface border-brand text-fg shadow-2xs"
                                : "bg-surface/50 border-line text-fg-muted hover:text-fg"
                            }`}
                          >
                            <Lock className="w-3.5 h-3.5 text-fg-muted" aria-hidden="true" />
                            <span>Closed (Fixed)</span>
                          </button>
                          <button
                            type="button"
                            onClick={() => setNewCourseCreditMode("open")}
                            className={`min-h-[40px] px-3 py-1.5 rounded-lg border text-xs font-semibold flex items-center justify-center gap-1.5 cursor-pointer transition-colors ${
                              newCourseCreditMode === "open"
                                ? "bg-success-light border-success/40 text-success"
                                : "bg-surface/50 border-line text-fg-muted hover:text-fg"
                            }`}
                          >
                            <Unlock className="w-3.5 h-3.5" aria-hidden="true" />
                            <span>Open Credit</span>
                          </button>
                        </div>
                      </div>

                      {/* Optional / 4th Subject Toggle */}
                      <div className="flex items-center justify-between gap-3 px-3 py-2.5 rounded-lg bg-surface border border-line">
                        <div>
                          <div className="text-xs font-semibold text-fg">
                            Optional / 4th Subject
                          </div>
                          <div className="text-[11px] text-fg-muted">
                            Mark as SSC/HSC 4th subject or optional elective track
                          </div>
                        </div>
                        <Switch
                          size="sm"
                          checked={newCourseOptional}
                          onChange={setNewCourseOptional}
                          ariaLabel="Mark as optional or 4th subject"
                        />
                      </div>

                      {/* Prerequisites Input */}
                      <div>
                        <label
                          htmlFor="new-course-prereqs"
                          className="block text-xs font-semibold text-fg-muted mb-1"
                        >
                          Prerequisites (Comma-separated course codes, optional)
                        </label>
                        <input
                          id="new-course-prereqs"
                          type="text"
                          placeholder="e.g. CSE-1101, CSE-2101"
                          value={newCoursePrereqs}
                          onChange={(e) => setNewCoursePrereqs(e.target.value)}
                          className="w-full min-h-[44px] bg-surface border border-line rounded-lg px-3 py-1.5 text-xs font-mono text-fg focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                        />
                      </div>

                      <div className="flex justify-end gap-2 pt-1">
                        <button
                          type="button"
                          onClick={() => setIsAddingCourse(false)}
                          className="min-h-[38px] px-3 rounded-lg text-xs font-medium text-fg-muted hover:text-fg cursor-pointer"
                        >
                          Cancel
                        </button>
                        <button
                          type="submit"
                          className="min-h-[38px] px-3.5 rounded-lg bg-brand hover:bg-brand-hover text-on-brand text-xs font-semibold cursor-pointer"
                        >
                          Save to {activeSemester.replace(" Semester", " Sem")}
                        </button>
                      </div>
                    </form>
                  </Collapse>

                  {semCourses.length === 0 ? (
                    <div className="p-8 rounded-xl bg-surface-2 border border-dashed border-line text-center space-y-2">
                      <p className="text-xs font-semibold text-fg">
                        No subjects listed for {activeSemester} yet
                      </p>
                      <p className="text-xs text-fg-muted">
                        Add subjects with their codes and Open/Closed credit policy for{" "}
                        {formatYearSemester(activeSemester)}.
                      </p>
                      {!isAddingCourse && (
                        <button
                          type="button"
                          onClick={() => setIsAddingCourse(true)}
                          className="mt-1 min-h-[40px] px-3.5 rounded-xl bg-brand hover:bg-brand-hover text-on-brand text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors"
                        >
                          <Plus className="w-3.5 h-3.5" aria-hidden="true" />
                          <span>Add Subject to {activeSemester}</span>
                        </button>
                      )}
                    </div>
                  ) : (
                    semCourses.map((course, idx) => {
                      const isOpenCredit = course.creditMode === "open";
                      return (
                        <div
                          key={course.id || `${course.code}-${idx}`}
                          className="p-3.5 rounded-xl bg-surface-2 border border-line flex flex-wrap items-center justify-between gap-3"
                        >
                          <div className="min-w-0 flex-1">
                            <div className="flex items-center gap-2 mb-1 flex-wrap">
                              <span className="font-mono text-xs font-semibold text-brand bg-surface px-2 py-0.5 rounded border border-line">
                                {course.code}
                              </span>
                              <span className="text-xs font-sans px-2 py-0.5 rounded-full bg-surface text-fg-muted border border-line">
                                {formatYearSemester(course.semester)}
                              </span>
                              {course.isOptionalSubject && (
                                <span className="text-[11px] font-semibold px-2 py-0.5 rounded-full bg-brand-soft text-brand border border-brand/25">
                                  Optional / 4th
                                </span>
                              )}
                            </div>
                            <div className="font-semibold text-xs text-fg truncate">
                              {course.title}
                            </div>
                            {course.prerequisites && course.prerequisites.length > 0 && (
                              <div className="mt-1 flex flex-wrap items-center gap-1 text-[11px] text-fg-muted">
                                <span>Prereqs:</span>
                                {course.prerequisites.map((pre) => (
                                  <span
                                    key={pre}
                                    className="font-mono px-1.5 py-0.5 rounded bg-surface border border-line text-fg"
                                  >
                                    {pre}
                                  </span>
                                ))}
                              </div>
                            )}
                            {course.id &&
                              onUpdateSubjectPrerequisites &&
                              editingPrereqCourseId === course.id && (
                                <div className="mt-2 flex flex-wrap items-center gap-1.5">
                                  <input
                                    type="text"
                                    aria-label={`Prerequisites for ${course.code}`}
                                    placeholder="e.g. CSE-1101, CSE-2101"
                                    value={editingPrereqInput}
                                    onChange={(e) => setEditingPrereqInput(e.target.value)}
                                    className="flex-1 min-w-[160px] min-h-[40px] bg-surface border border-line rounded-lg px-2.5 py-1 text-xs font-mono text-fg focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                                  />
                                  <button
                                    type="button"
                                    onClick={() => {
                                      const parsed = Array.from(
                                        new Set(
                                          editingPrereqInput
                                            .split(/[,\s]+/)
                                            .map((c) => c.trim().toUpperCase())
                                            .filter(
                                              (c) =>
                                                Boolean(c) &&
                                                c !== course.code.trim().toUpperCase()
                                            )
                                        )
                                      );
                                      onUpdateSubjectPrerequisites(
                                        course.id!,
                                        course.code,
                                        parsed
                                      );
                                      setEditingPrereqCourseId(null);
                                    }}
                                    className="min-h-[40px] px-3 rounded-lg bg-brand text-on-brand text-xs font-semibold cursor-pointer"
                                  >
                                    Save
                                  </button>
                                  <button
                                    type="button"
                                    onClick={() => setEditingPrereqCourseId(null)}
                                    className="min-h-[40px] px-2.5 rounded-lg bg-surface border border-line text-xs text-fg-muted cursor-pointer"
                                  >
                                    Cancel
                                  </button>
                                </div>
                              )}
                            {course.id && allFaculty.length > 0 && (
                              <div className="mt-1.5 flex items-center gap-1.5">
                                <span className="text-[11px] text-fg-muted shrink-0">
                                  Instructor:
                                </span>
                                <Select
                                  ariaLabel={`Assign instructor for ${course.code}`}
                                  value={course.assignedTeacherId || ""}
                                  onChange={(val) => {
                                    const tid = val || null;
                                    const match = allFaculty.find(
                                      (f) => f.id === tid
                                    );
                                    onAssignSubjectTeacher?.(
                                      course.id!,
                                      course.code,
                                      tid,
                                      match?.name || null
                                    );
                                  }}
                                  options={[
                                    { value: "", label: "Unassigned" },
                                    ...allFaculty
                                      .filter(
                                        (f) =>
                                          f.departmentId ===
                                          selectedCurriculumDept.id
                                      )
                                      .map((f) => ({
                                        value: f.id,
                                        label: f.name,
                                      })),
                                    ...allFaculty
                                      .filter(
                                        (f) =>
                                          f.departmentId !==
                                          selectedCurriculumDept.id
                                      )
                                      .map((f) => ({
                                        value: f.id,
                                        label: `${f.name} (Cross-Dept)`,
                                      })),
                                  ]}
                                  size="sm"
                                  variant="surface"
                                  className="w-52"
                                />
                              </div>
                            )}
                          </div>

                          <div className="flex flex-wrap items-center gap-2 shrink-0">
                            {/* Inline 1-Click Open / Closed Credit Toggle Pill */}
                            {course.id && onToggleSubjectCreditMode && (
                              <button
                                type="button"
                                onClick={() =>
                                  onToggleSubjectCreditMode(
                                    course.id!,
                                    isOpenCredit ? "closed" : "open",
                                    course.code
                                  )
                                }
                                title={
                                  isOpenCredit
                                    ? "Open Credit (Advisable) — click to switch to Closed (Fixed)"
                                    : "Closed Credit (Fixed) — click to switch to Open Credit"
                                }
                                aria-label={`Toggle credit mode for ${course.code}: currently ${
                                  isOpenCredit ? "Open" : "Closed"
                                }`}
                                className={`min-h-[32px] px-2.5 py-1 rounded-full text-xs font-semibold inline-flex items-center gap-1 cursor-pointer transition-colors border focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                                  isOpenCredit
                                    ? "bg-success-light text-success border-success/35 hover:bg-success-light/80"
                                    : "bg-surface text-fg-muted border-line hover:text-fg hover:border-brand/40"
                                }`}
                              >
                                {isOpenCredit ? (
                                  <>
                                    <Unlock className="w-3 h-3" aria-hidden="true" />
                                    <span>Open</span>
                                  </>
                                ) : (
                                  <>
                                    <Lock className="w-3 h-3" aria-hidden="true" />
                                    <span>Closed</span>
                                  </>
                                )}
                              </button>
                            )}

                            {(course.credits > 0 || !isCurriculumSchoolOrCollege) && (
                              <span className="font-sans tabular-nums text-xs text-success font-semibold bg-success-light px-2.5 py-1 rounded-lg border border-success/30">
                                {course.credits.toFixed(1)} Cr
                              </span>
                            )}

                            <span className="font-sans text-xs text-fg-muted bg-surface px-2 py-1 rounded border border-line">
                              {course.type}
                            </span>

                            <button
                              type="button"
                              onClick={() => {
                                const isCourseLocked = Boolean(
                                  gradebookPolicies[course.code]?.is_locked
                                );
                                adminService.setGradebookLock(
                                  course.code,
                                  !isCourseLocked,
                                  "Academic Administration",
                                  selectedCurriculumDept.id
                                );
                                setGradebookPolicies(
                                  adminService.getGradebookPolicies()
                                );
                                onShowToast(
                                  !isCourseLocked
                                    ? `Gradebook locked for ${course.code}`
                                    : `Gradebook reopened for ${course.code}`
                                );
                              }}
                              title={
                                gradebookPolicies[course.code]?.is_locked
                                  ? "Unlock Gradebook"
                                  : "Lock Gradebook"
                              }
                              aria-label={
                                gradebookPolicies[course.code]?.is_locked
                                  ? "Unlock Gradebook"
                                  : "Lock Gradebook"
                              }
                              className={`min-h-[32px] px-2.5 py-1 rounded-lg text-xs font-semibold inline-flex items-center gap-1 cursor-pointer transition-colors border ${
                                gradebookPolicies[course.code]?.is_locked
                                  ? "bg-warning-light text-warning border-warning/30 hover:bg-warning-light/80"
                                  : "bg-surface text-fg-muted hover:text-fg border-line hover:bg-surface-2"
                              }`}
                            >
                              {gradebookPolicies[course.code]?.is_locked ? (
                                <>
                                  <Lock className="w-3 h-3 text-warning" />
                                  <span>Grade Locked</span>
                                </>
                              ) : (
                                <>
                                  <Unlock className="w-3 h-3" />
                                  <span>Gradebook</span>
                                </>
                              )}
                            </button>

                            {course.id && onUpdateSubjectPrerequisites && (
                              <button
                                type="button"
                                onClick={() => {
                                  if (editingPrereqCourseId === course.id) {
                                    setEditingPrereqCourseId(null);
                                  } else {
                                    setEditingPrereqCourseId(course.id!);
                                    setEditingPrereqInput(
                                      (course.prerequisites ?? []).join(", ")
                                    );
                                  }
                                }}
                                className="min-h-[32px] px-2.5 py-1 rounded-lg text-xs font-semibold bg-surface text-fg-muted hover:text-fg border border-line hover:bg-surface-2 transition-colors cursor-pointer"
                              >
                                Prereqs
                              </button>
                            )}

                            <button
                              type="button"
                              onClick={() =>
                                onDeleteSubject?.(course.id, course.code)
                              }
                              title={`Delete subject ${course.code}`}
                              aria-label={`Delete subject ${course.code}`}
                              className="min-w-[44px] min-h-[44px] inline-flex items-center justify-center rounded-lg text-danger/80 hover:text-danger hover:bg-danger-light transition-colors cursor-pointer"
                            >
                              <Trash2 className="w-3.5 h-3.5" />
                            </button>
                          </div>
                        </div>
                      );
                    })
                  )}
                </TabPanel>
              </div>
          );
        })()}
      </Modal>

      {/* MODAL 4: Manage Settings Modal */}
      <Modal
        open={Boolean(selectedSettingsDept)}
        onClose={() => {
          setConfirmDeleteDept(false);
          onCloseSettingsDept();
        }}
        icon={<Settings className="w-5 h-5" aria-hidden="true" />}
        title="Unit & Credit Parameters"
        description={
          selectedSettingsDept ? (
            <span className="font-sans">
              <span className="font-mono">{selectedSettingsDept.code}</span>{" "}
              • Governance, Credit Mode &amp; Billing
            </span>
          ) : undefined
        }
        footer={
          <>
            <Button
              variant="secondary"
              size="sm"
              onClick={() => {
                setConfirmDeleteDept(false);
                onCloseSettingsDept();
              }}
            >
              Cancel
            </Button>
            <Button variant="primary" size="sm" onClick={handleSaveParameters}>
              Save Parameters
            </Button>
          </>
        }
      >
            {selectedSettingsDept && (
            <div className="space-y-4">
              <Collapse open={Boolean(settingsValidationError)} suppressStackMargin>
                <p
                  role="alert"
                  className="p-3 rounded-xl bg-danger-light border border-danger/30 text-xs font-semibold text-danger"
                >
                  {settingsValidationError}
                </p>
              </Collapse>
              {/* Program, Credit Mode & Billing Overrides */}
              {!isDeptAdmin && programSelectOptions.length > 0 && (
                <div>
                  <label
                    htmlFor="dept-settings-program"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Parent Academic Program
                  </label>
                  <Select
                    id="dept-settings-program"
                    ariaLabel="Parent Academic Program"
                    value={settingsProgramId}
                    onChange={setSettingsProgramId}
                    options={programSelectOptions}
                    size="md"
                    variant="surface2"
                  />
                </div>
              )}

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label
                    htmlFor="dept-settings-credit-mode"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Credit Mode Override
                  </label>
                  <Select
                    id="dept-settings-credit-mode"
                    ariaLabel="Credit Mode Override"
                    value={settingsCreditMode}
                    onChange={(v) =>
                      setSettingsCreditMode(v as DepartmentCreditMode)
                    }
                    options={CREDIT_MODE_OPTIONS}
                    size="md"
                    variant="surface2"
                  />
                </div>
                <div>
                  <label
                    htmlFor="dept-settings-billing"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Billing Override
                  </label>
                  <Select
                    id="dept-settings-billing"
                    ariaLabel="Billing Override"
                    value={settingsBillingModel}
                    onChange={(v) =>
                      setSettingsBillingModel(v as DepartmentBillingModel)
                    }
                    options={BILLING_MODEL_OPTIONS}
                    size="md"
                    variant="surface2"
                  />
                </div>
              </div>

              <Collapse
                open={
                  effectiveSettingsCreditMode === "open" ||
                  effectiveSettingsCreditMode === "hybrid"
                }
              >
                <div className="grid grid-cols-2 gap-3 p-3 rounded-xl bg-surface-2 border border-line">
                  <div>
                    <label
                      htmlFor="dept-settings-min-cr"
                      className="block text-[11px] font-semibold text-fg-muted mb-1"
                    >
                      Min Credits Override
                    </label>
                    <input
                      id="dept-settings-min-cr"
                      type="number"
                      min="0"
                      max="30"
                      placeholder="Inherit"
                      value={settingsMinCredits}
                      onChange={(e) => setSettingsMinCredits(e.target.value)}
                      className="w-full min-h-[40px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg"
                    />
                  </div>
                  <div>
                    <label
                      htmlFor="dept-settings-max-cr"
                      className="block text-[11px] font-semibold text-fg-muted mb-1"
                    >
                      Max Credits Override
                    </label>
                    <input
                      id="dept-settings-max-cr"
                      type="number"
                      min="0"
                      max="36"
                      placeholder="Inherit"
                      value={settingsMaxCredits}
                      onChange={(e) => setSettingsMaxCredits(e.target.value)}
                      className="w-full min-h-[40px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg"
                    />
                  </div>
                </div>
              </Collapse>

              <Collapse open={true}>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 p-3 rounded-xl bg-surface-2 border border-line">
                  {effectiveSettingsBillingModel === "monthly" ? (
                    <div>
                      <label
                        htmlFor="dept-settings-monthly-fee"
                        className="block text-[11px] font-semibold text-fg-muted mb-1"
                      >
                        Monthly Tuition Override (৳)
                      </label>
                      <input
                        id="dept-settings-monthly-fee"
                        type="number"
                        min="0"
                        placeholder="Inherit"
                        value={settingsMonthlyFee}
                        onChange={(e) => setSettingsMonthlyFee(e.target.value)}
                        className="w-full min-h-[40px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg"
                      />
                    </div>
                  ) : effectiveSettingsBillingModel === "per_credit" ? (
                    <div>
                      <label
                        htmlFor="dept-settings-per-credit"
                        className="block text-[11px] font-semibold text-fg-muted mb-1"
                      >
                        Per-Credit Rate Override (৳)
                      </label>
                      <input
                        id="dept-settings-per-credit"
                        type="number"
                        min="0"
                        placeholder="Inherit"
                        value={settingsPerCreditRate}
                        onChange={(e) =>
                          setSettingsPerCreditRate(e.target.value)
                        }
                        className="w-full min-h-[40px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg"
                      />
                    </div>
                  ) : null}
                  <div className={effectiveSettingsBillingModel === "fixed_term" ? "sm:col-span-2" : ""}>
                    <label
                      htmlFor="dept-settings-base-term-fee"
                      className="block text-[11px] font-semibold text-fg-muted mb-1"
                    >
                      Base / Session Term Fee Override (৳)
                    </label>
                    <input
                      id="dept-settings-base-term-fee"
                      type="number"
                      min="0"
                      placeholder="Inherit"
                      value={settingsBaseTermFee}
                      onChange={(e) => setSettingsBaseTermFee(e.target.value)}
                      className="w-full min-h-[40px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg"
                    />
                  </div>
                </div>
              </Collapse>

              <div className="p-3.5 rounded-xl bg-surface-2/70 border border-line space-y-2.5">
                <div className="flex items-center justify-between gap-2">
                  <label
                    htmlFor="dept-settings-hod-select"
                    className="block text-xs font-semibold text-fg"
                  >
                    Assign / Edit Head of Unit (HOD)
                  </label>
                  {isDeptAdmin && (
                    <span className="text-[11px] font-semibold text-fg-muted">
                      Admin Only
                    </span>
                  )}
                </div>

                {allFaculty.length > 0 && (
                  <Select
                    id="dept-settings-hod-select"
                    ariaLabel="Assign Head of Department"
                    disabled={isDeptAdmin}
                    value={settingsHodId}
                    onChange={(pickedId) => {
                      setSettingsHodId(pickedId);
                      const match = allFaculty.find((f) => f.id === pickedId);
                      if (match) {
                        setSettingsHod(match.name);
                      }
                    }}
                    options={[
                      {
                        value: "",
                        label: "Select registered faculty or type custom name below...",
                      },
                      ...allFaculty
                        .filter(
                          (f) => f.departmentId === selectedSettingsDept.id
                        )
                        .map((f) => ({
                          value: f.id,
                          label: `${f.name} (${selectedSettingsDept.code}${
                            f.code ? ` · ${f.code}` : ""
                          })`,
                        })),
                      ...allFaculty
                        .filter(
                          (f) => f.departmentId !== selectedSettingsDept.id
                        )
                        .map((f) => ({
                          value: f.id,
                          label: `${f.name}${f.code ? ` (${f.code})` : ""}`,
                        })),
                    ]}
                    size="md"
                    variant="surface"
                  />
                )}

                <div>
                  <label
                    htmlFor="dept-settings-hod"
                    className="block text-[11px] font-medium text-fg-muted mb-1"
                  >
                    HOD / Coordinator Display Name
                  </label>
                  <input
                    id="dept-settings-hod"
                    type="text"
                    disabled={isDeptAdmin}
                    value={settingsHod}
                    onChange={(e) => setSettingsHod(e.target.value)}
                    placeholder="e.g. Prof. Dr. M. Lutfar Rahman"
                    className="w-full min-h-[42px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-xl px-3.5 py-2 text-xs text-fg disabled:opacity-60 disabled:cursor-not-allowed"
                  />
                </div>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label
                    htmlFor="dept-settings-admin-name"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Unit Admin Name
                  </label>
                  <input
                    id="dept-settings-admin-name"
                    type="text"
                    disabled={isDeptAdmin}
                    placeholder="e.g. CSE Department Admin"
                    value={settingsAdminName}
                    onChange={(e) => setSettingsAdminName(e.target.value)}
                    className={`${FIELD_CLASS} disabled:opacity-60 disabled:cursor-not-allowed`}
                  />
                </div>
                <div>
                  <label
                    htmlFor="dept-settings-admin-email"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Unit Admin Email
                  </label>
                  <input
                    id="dept-settings-admin-email"
                    type="email"
                    disabled={isDeptAdmin}
                    placeholder="e.g. cse.admin@unicampus.edu"
                    value={settingsAdminEmail}
                    onChange={(e) => setSettingsAdminEmail(e.target.value)}
                    className={`${FIELD_CLASS} disabled:opacity-60 disabled:cursor-not-allowed`}
                  />
                </div>
              </div>

              <div>
                <label
                  htmlFor="dept-settings-office"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Office Location
                </label>
                <input
                  id="dept-settings-office"
                  type="text"
                  value={settingsOffice}
                  onChange={(e) => setSettingsOffice(e.target.value)}
                  className={FIELD_CLASS}
                />
              </div>

              {(selectedSettingsProgram
                ? selectedSettingsProgram.term_type === "semester"
                : selectedSettingsDept.programTier !== "primary" &&
                  selectedSettingsDept.programTier !== "secondary" &&
                  selectedSettingsDept.programTier !== "higher_secondary") && (
                  <div>
                    <label
                      htmlFor="dept-settings-semester-count"
                      className="block text-xs font-semibold text-fg-muted mb-1.5"
                    >
                      Program Semester Count
                    </label>
                    <Select
                      id="dept-settings-semester-count"
                      ariaLabel="Program Semester Count"
                      value={settingsSemesterCount}
                      onChange={setSettingsSemesterCount}
                      options={SEMESTER_COUNT_OPTIONS}
                      size="md"
                      variant="surface2"
                    />
                  </div>
                )}

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label
                    htmlFor="dept-settings-status"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Accreditation Status
                  </label>
                  <Select
                    id="dept-settings-status"
                    ariaLabel="Accreditation Status"
                    value={settingsStatus}
                    onChange={(val) =>
                      setSettingsStatus(
                        val as "Accredited • Active" | "Pending Review"
                      )
                    }
                    options={[
                      {
                        value: "Accredited • Active",
                        label: "Accredited • Active",
                      },
                      { value: "Pending Review", label: "Pending Review" },
                    ]}
                    size="md"
                    variant="surface2"
                  />
                </div>
                <div>
                  <label
                    htmlFor="dept-settings-students"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Total Enrolled Students
                  </label>
                  <input
                    id="dept-settings-students"
                    type="number"
                    value={settingsStudents}
                    onChange={(e) => setSettingsStudents(e.target.value)}
                    className={`${FIELD_CLASS} tabular-nums`}
                  />
                </div>
              </div>

              {/* Danger Zone: Delete Group / Department */}
              {!isDeptAdmin && onDeleteDepartment && (
                <div className="p-3.5 rounded-xl bg-danger-light/40 border border-danger/30 space-y-2.5">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div>
                      <div className="text-xs font-semibold text-danger">
                        Delete {selectedSettingsDept.name} ({selectedSettingsDept.code})
                      </div>
                      <div className="text-[11px] text-fg-muted">
                        Removes this group/unit and its {selectedSettingsDept.curriculumList.length} curriculum subjects from the database.
                      </div>
                    </div>
                    {!confirmDeleteDept ? (
                      <button
                        type="button"
                        onClick={() => setConfirmDeleteDept(true)}
                        className="min-h-[38px] px-3 rounded-xl bg-surface border border-danger/40 text-danger hover:bg-danger hover:text-on-brand text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors"
                      >
                        <Trash2 className="w-3.5 h-3.5" aria-hidden="true" />
                        <span>Delete Group</span>
                      </button>
                    ) : (
                      <div className="flex items-center gap-2">
                        <button
                          type="button"
                          onClick={() => {
                            setConfirmDeleteDept(false);
                            onDeleteDepartment(selectedSettingsDept);
                          }}
                          className="min-h-[38px] px-3 rounded-xl bg-danger text-on-brand text-xs font-semibold cursor-pointer"
                        >
                          Confirm Delete {selectedSettingsDept.code}
                        </button>
                        <button
                          type="button"
                          onClick={() => setConfirmDeleteDept(false)}
                          className="min-h-[38px] px-3 rounded-xl bg-surface border border-line text-xs font-medium text-fg-muted hover:text-fg cursor-pointer"
                        >
                          Cancel
                        </button>
                      </div>
                    )}
                  </div>
                </div>
              )}
            </div>
            )}
      </Modal>
    </>
  );
}
