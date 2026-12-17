"use client";

import React, { useState } from "react";
import { Plus, Check } from "lucide-react";
import {
  SCHOOL_TERMINOLOGY,
  UNIVERSITY_TERMINOLOGY,
  type AcademicProgram,
  type BillingModel,
  type CreditMode,
  type GradingScale,
  type PriorExamRequirement,
  type ProgramTermType,
} from "@/lib/academicPrograms";
import { Switch } from "@/components/common/Switch";
import { Button, Collapse, Modal, Select, cn } from "@/components/ui";

interface CreateCustomProgramModalProps {
  open: boolean;
  onClose: () => void;
  onCreate: (
    data: Omit<AcademicProgram, "id" | "is_built_in" | "created_at" | "updated_at">
  ) => void;
}

const INPUT_CLASS =
  "w-full min-h-[44px] bg-surface-2 border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-xl px-3.5 py-2 text-xs text-fg placeholder:text-fg-muted";

export function CreateCustomProgramModal({
  open,
  onClose,
  onCreate,
}: CreateCustomProgramModalProps) {
  const [name, setName] = useState("");
  const [shortLabel, setShortLabel] = useState("");
  const [termType, setTermType] = useState<ProgramTermType>("semester");
  const [termLabelsInput, setTermLabelsInput] = useState(
    "1st Semester, 2nd Semester, 3rd Semester, 4th Semester"
  );
  const [creditMode, setCreditMode] = useState<CreditMode>("closed");
  const [minCredits, setMinCredits] = useState("9");
  const [maxCredits, setMaxCredits] = useState("18");
  const [honorMaxCredits, setHonorMaxCredits] = useState("21");
  const [gradingScale, setGradingScale] = useState<GradingScale>("cgpa_4");
  const [billingModel, setBillingModel] = useState<BillingModel>("fixed_term");
  const [defaultTuition, setDefaultTuition] = useState("25000");
  const [perCreditRate, setPerCreditRate] = useState("2500");
  const [baseTermFee, setBaseTermFee] = useState("2500");
  const [requiredExams, setRequiredExams] = useState<PriorExamRequirement[]>(["SSC"]);
  const [isEnabled, setIsEnabled] = useState(true);
  const [validationError, setValidationError] = useState("");

  const toggleExam = (exam: PriorExamRequirement) => {
    setRequiredExams((prev) =>
      prev.includes(exam) ? prev.filter((e) => e !== exam) : [...prev, exam]
    );
  };

  const resetForm = () => {
    setName("");
    setShortLabel("");
    setTermType("semester");
    setTermLabelsInput("1st Semester, 2nd Semester, 3rd Semester, 4th Semester");
    setCreditMode("closed");
    setMinCredits("9");
    setMaxCredits("18");
    setHonorMaxCredits("21");
    setGradingScale("cgpa_4");
    setBillingModel("fixed_term");
    setDefaultTuition("25000");
    setPerCreditRate("2500");
    setBaseTermFee("2500");
    setRequiredExams(["SSC"]);
    setIsEnabled(true);
    setValidationError("");
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim() || !shortLabel.trim()) return;

    const terms = termLabelsInput
      .split(",")
      .map((t) => t.trim())
      .filter(Boolean);

    const slug = shortLabel
      .trim()
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, "_")
      .replace(/^_+|_+$/g, "");

    const isCreditBased = creditMode !== "closed";
    const minC = isCreditBased ? Math.max(0, Number(minCredits) || 0) : 0;
    const maxC = isCreditBased ? Math.max(0, Number(maxCredits) || 0) : 0;
    const honorC = isCreditBased ? Math.max(0, Number(honorMaxCredits) || 0) : 0;

    if (isCreditBased && (minC > maxC || maxC > honorC)) {
      setValidationError(
        "Credit caps must satisfy Min Credits ≤ Max Credits ≤ Honor Max Credits."
      );
      return;
    }

    setValidationError("");
    onCreate({
      slug: slug || `custom_${Date.now()}`,
      name: name.trim(),
      short_label: shortLabel.trim(),
      tier_category: "custom",
      is_enabled: isEnabled,
      term_type: termType,
      term_labels:
        terms.length > 0 ? terms : ["1st Semester", "2nd Semester"],
      default_credit_mode: creditMode,
      min_credits: minC,
      max_credits: maxC,
      honor_max_credits: honorC,
      grading_scale: gradingScale,
      board_exam_name: null,
      required_prior_exams: requiredExams,
      billing_model: billingModel,
      default_tuition_amount: Math.max(0, Number(defaultTuition) || 0),
      per_credit_rate:
        billingModel === "per_credit"
          ? Math.max(0, Number(perCreditRate) || 0)
          : 0,
      base_term_fee: Math.max(0, Number(baseTermFee) || 0),
      terminology:
        termType === "class" ? SCHOOL_TERMINOLOGY : UNIVERSITY_TERMINOLOGY,
      sort_order: 20,
    });

    resetForm();
    onClose();
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      size="lg"
      title="Create Custom Academic Program"
      description="Add specialized tracks such as Diploma in Engineering, Madrasah (Dakhil / Alim), or Evening Executive programs."
      footer={
        <>
          <Button variant="ghost" size="sm" onClick={onClose}>
            Cancel
          </Button>
          <Button
            variant="primary"
            size="sm"
            leftIcon={<Plus className="w-4 h-4" />}
            type="submit"
            form="create-custom-program-form"
          >
            Create Program
          </Button>
        </>
      }
    >
      <form
        id="create-custom-program-form"
        onSubmit={handleSubmit}
        className="space-y-4"
      >
        <Collapse open={Boolean(validationError)} suppressStackMargin>
          <p
            role="alert"
            className="p-3 rounded-xl bg-danger-light border border-danger/30 text-xs font-semibold text-danger"
          >
            {validationError}
          </p>
        </Collapse>
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
          <div className="sm:col-span-2">
            <label
              htmlFor="custom-prog-name"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Program Name
            </label>
            <input
              id="custom-prog-name"
              type="text"
              required
              placeholder="e.g. Diploma in Engineering (BTEB)"
              value={name}
              onChange={(e) => setName(e.target.value)}
              className={INPUT_CLASS}
            />
          </div>
          <div>
            <label
              htmlFor="custom-prog-short"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Short Label
            </label>
            <input
              id="custom-prog-short"
              type="text"
              required
              placeholder="e.g. Diploma"
              value={shortLabel}
              onChange={(e) => setShortLabel(e.target.value)}
              className={INPUT_CLASS}
            />
          </div>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div>
            <label
              htmlFor="custom-prog-term-type"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Term Type
            </label>
            <Select
              id="custom-prog-term-type"
              ariaLabel="Term Type"
              value={termType}
              onChange={(v) => setTermType(v as ProgramTermType)}
              options={[
                { value: "semester", label: "Semesters" },
                { value: "class", label: "Classes" },
                { value: "year", label: "Academic Years" },
              ]}
              size="md"
              variant="surface2"
            />
          </div>
          <div>
            <label
              htmlFor="custom-prog-credit-mode"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Default Credit Mode
            </label>
            <Select
              id="custom-prog-credit-mode"
              ariaLabel="Default Credit Mode"
              value={creditMode}
              onChange={(v) => setCreditMode(v as CreditMode)}
              options={[
                { value: "closed", label: "Closed (Fixed Curriculum)" },
                { value: "hybrid", label: "Hybrid (Core + Open Electives)" },
                { value: "open", label: "Open Credit Advising" },
              ]}
              size="md"
              variant="surface2"
            />
          </div>
        </div>

        <Collapse open={creditMode !== "closed"}>
          <div className="grid grid-cols-3 gap-3 p-3 rounded-xl bg-surface-2 border border-line">
            <div>
              <label
                htmlFor="custom-prog-min-cr"
                className="block text-[11px] font-semibold text-fg-muted mb-1"
              >
                Min Credits
              </label>
              <input
                id="custom-prog-min-cr"
                type="number"
                min="0"
                max="30"
                value={minCredits}
                onChange={(e) => setMinCredits(e.target.value)}
                className="w-full min-h-[40px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg"
              />
            </div>
            <div>
              <label
                htmlFor="custom-prog-max-cr"
                className="block text-[11px] font-semibold text-fg-muted mb-1"
              >
                Max Credits
              </label>
              <input
                id="custom-prog-max-cr"
                type="number"
                min="0"
                max="36"
                value={maxCredits}
                onChange={(e) => setMaxCredits(e.target.value)}
                className="w-full min-h-[40px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg"
              />
            </div>
            <div>
              <label
                htmlFor="custom-prog-honor-cr"
                className="block text-[11px] font-semibold text-fg-muted mb-1"
              >
                Honor Max
              </label>
              <input
                id="custom-prog-honor-cr"
                type="number"
                min="0"
                max="40"
                value={honorMaxCredits}
                onChange={(e) => setHonorMaxCredits(e.target.value)}
                className="w-full min-h-[40px] bg-surface border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-lg px-3 py-1.5 text-xs font-mono tabular-nums text-fg"
              />
            </div>
          </div>
        </Collapse>

        <div>
          <label
            htmlFor="custom-prog-terms"
            className="block text-xs font-semibold text-fg-muted mb-1.5"
          >
            Term Labels (Comma-separated)
          </label>
          <input
            id="custom-prog-terms"
            type="text"
            required
            value={termLabelsInput}
            onChange={(e) => setTermLabelsInput(e.target.value)}
            className={INPUT_CLASS}
          />
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
          <div>
            <label
              htmlFor="custom-prog-grading"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Grading Scale
            </label>
            <Select
              id="custom-prog-grading"
              ariaLabel="Grading Scale"
              value={gradingScale}
              onChange={(v) => setGradingScale(v as GradingScale)}
              options={[
                { value: "cgpa_4", label: "CGPA 4.00" },
                { value: "gpa_5", label: "GPA 5.00" },
              ]}
              size="md"
              variant="surface2"
            />
          </div>
          <div>
            <label
              htmlFor="custom-prog-billing"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Billing Model
            </label>
            <Select
              id="custom-prog-billing"
              ariaLabel="Billing Model"
              value={billingModel}
              onChange={(v) => setBillingModel(v as BillingModel)}
              options={[
                { value: "monthly", label: "Monthly" },
                { value: "fixed_term", label: "Fixed Term" },
                { value: "per_credit", label: "Per-Credit" },
              ]}
              size="md"
              variant="surface2"
            />
          </div>
          <div>
            <label
              htmlFor="custom-prog-tuition"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              {billingModel === "monthly" ? "Monthly Tuition (৳)" : "Default Tuition (৳)"}
            </label>
            <input
              id="custom-prog-tuition"
              type="number"
              min="0"
              value={defaultTuition}
              onChange={(e) => setDefaultTuition(e.target.value)}
              className={cn(INPUT_CLASS, "font-mono tabular-nums")}
            />
          </div>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div>
            <label
              htmlFor="custom-prog-base-fee"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Base / Session Fee (৳)
            </label>
            <input
              id="custom-prog-base-fee"
              type="number"
              min="0"
              value={baseTermFee}
              onChange={(e) => setBaseTermFee(e.target.value)}
              className={cn(INPUT_CLASS, "font-mono tabular-nums")}
            />
          </div>
          <div>
            <label
              htmlFor="custom-prog-credit-rate"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Per-Credit Rate (৳)
            </label>
            <input
              id="custom-prog-credit-rate"
              type="number"
              min="0"
              disabled={billingModel !== "per_credit"}
              value={perCreditRate}
              onChange={(e) => setPerCreditRate(e.target.value)}
              className={cn(
                INPUT_CLASS,
                "font-mono tabular-nums disabled:opacity-50 disabled:cursor-not-allowed"
              )}
            />
          </div>
        </div>

        <div className="space-y-2">
          <div className="text-xs font-semibold text-fg-muted">
            Required Prior Exams for Applicants
          </div>
          <div className="flex flex-wrap gap-2">
            {(["SSC", "HSC", "UNDERGRAD"] as const).map((exam) => {
              const selected = requiredExams.includes(exam);
              return (
                <button
                  key={exam}
                  type="button"
                  onClick={() => toggleExam(exam)}
                  className={cn(
                    "min-h-[40px] px-3 py-1.5 rounded-xl border text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand",
                    selected
                      ? "bg-brand-soft text-brand border-brand/40"
                      : "bg-surface-2 text-fg-muted border-line hover:text-fg"
                  )}
                >
                  {selected && <Check className="w-3.5 h-3.5" aria-hidden="true" />}
                  <span>{exam}</span>
                </button>
              );
            })}
          </div>
        </div>

        <div className="p-3.5 rounded-xl bg-surface-2 border border-line flex items-center justify-between gap-3">
          <div>
            <div className="text-xs font-semibold text-fg">
              Enable Program Immediately
            </div>
            <p className="text-[11px] text-fg-muted mt-0.5">
              Make this program visible in Registration and Department setup right away.
            </p>
          </div>
          <Switch
            checked={isEnabled}
            onChange={setIsEnabled}
            ariaLabel="Enable program immediately"
          />
        </div>
      </form>
    </Modal>
  );
}
