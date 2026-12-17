"use client";

import React, { useEffect, useState } from "react";
import { Save, Check } from "lucide-react";
import type {
  AcademicProgram,
  BillingModel,
  CreditMode,
  GradingScale,
  PriorExamRequirement,
  ProgramTermType,
} from "@/lib/academicPrograms";
import { Button, Collapse, Modal, Select, cn } from "@/components/ui";

interface ProgramConfigModalProps {
  program: AcademicProgram | null;
  onClose: () => void;
  onSave: (programId: string, updates: Partial<AcademicProgram>) => void;
}

const PRIOR_EXAM_OPTIONS: { value: PriorExamRequirement; label: string }[] = [
  { value: "SSC", label: "SSC / Dakhil / O-Level" },
  { value: "HSC", label: "HSC / Alim / A-Level" },
  { value: "UNDERGRAD", label: "Undergraduate Degree" },
];

const INPUT_CLASS =
  "w-full min-h-[44px] bg-surface-2 border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none rounded-xl px-3.5 py-2 text-xs text-fg placeholder:text-fg-muted";

export function ProgramConfigModal({
  program,
  onClose,
  onSave,
}: ProgramConfigModalProps) {
  const [name, setName] = useState("");
  const [shortLabel, setShortLabel] = useState("");
  const [creditMode, setCreditMode] = useState<CreditMode>("closed");
  const [minCredits, setMinCredits] = useState("9");
  const [maxCredits, setMaxCredits] = useState("18");
  const [honorMaxCredits, setHonorMaxCredits] = useState("21");
  const [gradingScale, setGradingScale] = useState<GradingScale>("cgpa_4");
  const [billingModel, setBillingModel] = useState<BillingModel>("fixed_term");
  const [defaultTuition, setDefaultTuition] = useState("0");
  const [perCreditRate, setPerCreditRate] = useState("0");
  const [baseTermFee, setBaseTermFee] = useState("0");
  const [termType, setTermType] = useState<ProgramTermType>("semester");
  const [termLabelsInput, setTermLabelsInput] = useState("");
  const [boardExamName, setBoardExamName] = useState("");
  const [requiredExams, setRequiredExams] = useState<PriorExamRequirement[]>([]);
  const [validationError, setValidationError] = useState("");

  useEffect(() => {
    if (!program) return;
    queueMicrotask(() => {
      setName(program.name);
      setShortLabel(program.short_label);
      setCreditMode(program.default_credit_mode);
      setMinCredits(String(program.min_credits ?? 0));
      setMaxCredits(String(program.max_credits ?? 0));
      setHonorMaxCredits(String(program.honor_max_credits ?? 0));
      setGradingScale(program.grading_scale);
      setBillingModel(program.billing_model);
      setDefaultTuition(String(program.default_tuition_amount ?? 0));
      setPerCreditRate(String(program.per_credit_rate ?? 0));
      setBaseTermFee(String(program.base_term_fee ?? 0));
      setTermType(program.term_type);
      setTermLabelsInput(program.term_labels.join(", "));
      setBoardExamName(program.board_exam_name ?? "");
      setRequiredExams([...(program.required_prior_exams ?? [])]);
      setValidationError("");
    });
  }, [program]);

  const toggleExam = (exam: PriorExamRequirement) => {
    setRequiredExams((prev) =>
      prev.includes(exam) ? prev.filter((e) => e !== exam) : [...prev, exam]
    );
  };

  const parsedTerms = termLabelsInput
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!program) return;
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
    onSave(program.id, {
      name: name.trim() || program.name,
      short_label: shortLabel.trim() || program.short_label,
      default_credit_mode: creditMode,
      min_credits: minC,
      max_credits: maxC,
      honor_max_credits: honorC,
      grading_scale: gradingScale,
      billing_model: billingModel,
      default_tuition_amount: Math.max(0, Number(defaultTuition) || 0),
      per_credit_rate:
        billingModel === "per_credit"
          ? Math.max(0, Number(perCreditRate) || 0)
          : 0,
      base_term_fee: Math.max(0, Number(baseTermFee) || 0),
      term_type: termType,
      term_labels:
        parsedTerms.length > 0 ? parsedTerms : program.term_labels,
      board_exam_name: boardExamName.trim() || null,
      required_prior_exams: requiredExams,
    });
    onClose();
  };

  return (
    <Modal
      open={Boolean(program)}
      onClose={onClose}
      size="lg"
      title={program ? `Configure ${program.short_label}` : "Configure Program"}
      description="Define credit advising policy, grading scale, tuition billing model, term sequence, and registration prerequisites."
      footer={
        <>
          <Button variant="ghost" size="sm" onClick={onClose}>
            Cancel
          </Button>
          <Button
            variant="primary"
            size="sm"
            leftIcon={<Save className="w-4 h-4" />}
            type="submit"
            form="program-config-form"
          >
            Save Program Rules
          </Button>
        </>
      }
    >
      {program && (
        <form id="program-config-form" onSubmit={handleSubmit} className="space-y-5">
          <Collapse open={Boolean(validationError)} suppressStackMargin>
            <p
              role="alert"
              className="p-3 rounded-xl bg-danger-light border border-danger/30 text-xs font-semibold text-danger"
            >
              {validationError}
            </p>
          </Collapse>
          {/* Identity */}
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="sm:col-span-2">
              <label
                htmlFor="prog-cfg-name"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                Program Display Name
              </label>
              <input
                id="prog-cfg-name"
                type="text"
                required
                value={name}
                onChange={(e) => setName(e.target.value)}
                className={INPUT_CLASS}
              />
            </div>
            <div>
              <label
                htmlFor="prog-cfg-short"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                Short Label
              </label>
              <input
                id="prog-cfg-short"
                type="text"
                required
                value={shortLabel}
                onChange={(e) => setShortLabel(e.target.value)}
                className={INPUT_CLASS}
              />
            </div>
          </div>

          {/* Credit Mode */}
          <div className="space-y-2">
            <div className="text-xs font-semibold text-fg-muted">
              Default Credit Mode
            </div>
            <div className="grid grid-cols-3 gap-2">
              {(
                [
                  {
                    value: "closed",
                    label: "Closed (Fixed)",
                    sub: "Auto-enrolled syllabus",
                  },
                  {
                    value: "hybrid",
                    label: "Hybrid",
                    sub: "Core locked + electives",
                  },
                  {
                    value: "open",
                    label: "Open Credit",
                    sub: "Full course advising",
                  },
                ] as const
              ).map((opt) => {
                const active = creditMode === opt.value;
                return (
                  <button
                    key={opt.value}
                    type="button"
                    onClick={() => setCreditMode(opt.value)}
                    className={cn(
                      "min-h-[56px] p-2.5 rounded-xl border text-left transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand",
                      active
                        ? "bg-brand-soft border-brand/50 text-fg"
                        : "bg-surface-2 border-line text-fg-muted hover:text-fg"
                    )}
                  >
                    <div className="text-xs font-semibold text-fg">
                      {opt.label}
                    </div>
                    <div className="text-[11px] text-fg-muted mt-0.5">
                      {opt.sub}
                    </div>
                  </button>
                );
              })}
            </div>

            <Collapse open={creditMode !== "closed"} spacingClassName="pt-2">
              <div className="grid grid-cols-3 gap-3 p-3.5 rounded-xl bg-surface-2 border border-line">
                <div>
                  <label
                    htmlFor="prog-cfg-min-cr"
                    className="block text-[11px] font-semibold text-fg-muted mb-1"
                  >
                    Min Credits
                  </label>
                  <input
                    id="prog-cfg-min-cr"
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
                    htmlFor="prog-cfg-max-cr"
                    className="block text-[11px] font-semibold text-fg-muted mb-1"
                  >
                    Max Credits
                  </label>
                  <input
                    id="prog-cfg-max-cr"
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
                    htmlFor="prog-cfg-honor-cr"
                    className="block text-[11px] font-semibold text-fg-muted mb-1"
                  >
                    Honor Max
                  </label>
                  <input
                    id="prog-cfg-honor-cr"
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
          </div>

          {/* Grading & Billing */}
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label
                htmlFor="prog-cfg-grading"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                Grading Scale
              </label>
              <Select
                id="prog-cfg-grading"
                ariaLabel="Grading Scale"
                value={gradingScale}
                onChange={(v) => setGradingScale(v as GradingScale)}
                options={[
                  { value: "gpa_5", label: "BD Board GPA 5.00 (CQ/MCQ/Practical)" },
                  { value: "cgpa_4", label: "UGC CGPA 4.00 (Credit Weighted)" },
                ]}
                size="md"
                variant="surface2"
              />
            </div>

            <div>
              <label
                htmlFor="prog-cfg-billing"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                Tuition Billing Model
              </label>
              <Select
                id="prog-cfg-billing"
                ariaLabel="Tuition Billing Model"
                value={billingModel}
                onChange={(v) => setBillingModel(v as BillingModel)}
                options={[
                  { value: "monthly", label: "Monthly Tuition (School / HSC)" },
                  { value: "fixed_term", label: "Fixed Term Fee (Flat Semester)" },
                  { value: "per_credit", label: "Per-Credit Rate + Base Fee" },
                ]}
                size="md"
                variant="surface2"
              />
            </div>
          </div>

          {/* Fee Amounts */}
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div>
              <label
                htmlFor="prog-cfg-tuition"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                {billingModel === "monthly"
                  ? "Monthly Tuition (৳)"
                  : "Default Term Tuition (৳)"}
              </label>
              <input
                id="prog-cfg-tuition"
                type="number"
                min="0"
                value={defaultTuition}
                onChange={(e) => setDefaultTuition(e.target.value)}
                className={cn(INPUT_CLASS, "font-mono tabular-nums")}
              />
            </div>

            <div>
              <label
                htmlFor="prog-cfg-base-fee"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                Base / Session Fee (৳)
              </label>
              <input
                id="prog-cfg-base-fee"
                type="number"
                min="0"
                value={baseTermFee}
                onChange={(e) => setBaseTermFee(e.target.value)}
                className={cn(INPUT_CLASS, "font-mono tabular-nums")}
              />
            </div>

            <div>
              <label
                htmlFor="prog-cfg-credit-rate"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                Per-Credit Rate (৳)
              </label>
              <input
                id="prog-cfg-credit-rate"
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

          {/* Term Labels & Board Exam */}
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div>
              <label
                htmlFor="prog-cfg-term-type"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                Term Structure Type
              </label>
              <Select
                id="prog-cfg-term-type"
                ariaLabel="Term Structure Type"
                value={termType}
                onChange={(v) => setTermType(v as ProgramTermType)}
                options={[
                  { value: "class", label: "Class (Play – Class 10)" },
                  { value: "year", label: "Academic Year (HSC 1st/2nd)" },
                  { value: "semester", label: "Semester (1st – 12th)" },
                ]}
                size="md"
                variant="surface2"
              />
            </div>

            <div className="sm:col-span-2">
              <label
                htmlFor="prog-cfg-board"
                className="block text-xs font-semibold text-fg-muted mb-1.5"
              >
                Board / Milestone Exam Label (Optional)
              </label>
              <input
                id="prog-cfg-board"
                type="text"
                placeholder="e.g. SSC, HSC, or leave blank"
                value={boardExamName}
                onChange={(e) => setBoardExamName(e.target.value)}
                className={INPUT_CLASS}
              />
            </div>
          </div>

          <div>
            <label
              htmlFor="prog-cfg-terms"
              className="block text-xs font-semibold text-fg-muted mb-1.5"
            >
              Ordered Term Labels (Comma-separated)
            </label>
            <input
              id="prog-cfg-terms"
              type="text"
              value={termLabelsInput}
              onChange={(e) => setTermLabelsInput(e.target.value)}
              placeholder="e.g. 1st Semester, 2nd Semester, 3rd Semester"
              className={INPUT_CLASS}
            />
            {parsedTerms.length > 0 && (
              <div className="flex flex-wrap gap-1.5 mt-2">
                {parsedTerms.map((term, idx) => (
                  <span
                    key={`${term}-${idx}`}
                    className="px-2 py-0.5 rounded-md text-[11px] font-medium bg-surface-2 text-fg-muted border border-line"
                  >
                    {term}
                  </span>
                ))}
              </div>
            )}
          </div>

          {/* Required Prior Exams */}
          <div className="space-y-2">
            <div className="text-xs font-semibold text-fg-muted">
              Required Prior Board / Degree Credentials on Registration
            </div>
            <div className="flex flex-wrap gap-2">
              {PRIOR_EXAM_OPTIONS.map((opt) => {
                const selected = requiredExams.includes(opt.value);
                return (
                  <button
                    key={opt.value}
                    type="button"
                    onClick={() => toggleExam(opt.value)}
                    className={cn(
                      "min-h-[40px] px-3 py-1.5 rounded-xl border text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand",
                      selected
                        ? "bg-brand-soft text-brand border-brand/40"
                        : "bg-surface-2 text-fg-muted border-line hover:text-fg"
                    )}
                  >
                    {selected && <Check className="w-3.5 h-3.5" aria-hidden="true" />}
                    <span>{opt.label}</span>
                  </button>
                );
              })}
            </div>
          </div>
        </form>
      )}
    </Modal>
  );
}
