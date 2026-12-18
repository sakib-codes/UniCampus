"use client";

import React, { useState } from "react";
import { motion, useReducedMotion } from "framer-motion";
import { Upload, FileCheck2, CheckCircle2, GraduationCap, Info } from "lucide-react";
import { Select } from "@/components/ui/Select";
import { Collapse } from "@/components/ui/Collapse";
import { Badge } from "@/components/ui/Badge";
import type {
  AcademicProgram,
  AcademicTermName,
  Department,
} from "@/types/admin";
import {
  clampProgramSemesters,
  formatProgramDuration,
  formatYearSemester,
  getAcademicYearsForCount,
  getSemestersForCount,
  isOrdinalSemester,
} from "@/lib/canonicalCampus";
import {
  isSchoolOrCollegeTier,
  resolveProgramTerminology,
} from "@/lib/programTerminology";
import {
  ADMISSION_PAYMENT_METHODS,
  BD_ACADEMIC_GROUPS,
  BD_EDUCATION_BOARDS,
  BLOOD_GROUPS,
  COUNTRY_CODES,
  GENDERS,
  RELIGIONS,
  SCHOOL_ACADEMIC_GROUPS,
  SHIFT_OPTIONS,
  VERSION_MEDIUMS,
  getProgramsForDepartment,
  type StudentRegistrationForm,
} from "./registerConstants";
import { CompactFileUploadRow } from "./CompactFileUploadRow";
import type { RegistrationFileKey } from "@/lib/supabase/syncBridge";

interface StudentStepsProps {
  step: number;
  form: StudentRegistrationForm;
  onChange: <K extends keyof StudentRegistrationForm>(
    key: K,
    value: StudentRegistrationForm[K]
  ) => void;
  onFileSelect?: (key: RegistrationFileKey, file: File | null) => void;
  departments: Department[];
  enabledPrograms: AcademicProgram[];
  selectedProgram?: AcademicProgram;
  onSelectProgram: (programId: string) => void;
  hideEmailField?: boolean;
}

const INPUT_CLASS =
  "w-full min-h-[44px] px-3.5 py-2.5 rounded-xl bg-surface border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors";
const LABEL_CLASS = "text-xs font-semibold text-fg block mb-1.5";

type ExamTab = "SSC" | "HSC" | "UNDERGRAD" | "JSC";

export function filterDepartmentsForProgram(
  departments: Department[],
  program?: AcademicProgram
): Department[] {
  if (!program) return departments;
  const direct = departments.filter((d) => d.program_id === program.id);
  if (direct.length > 0) return direct;
  if (
    program.tier_category === "undergraduate" ||
    program.tier_category === "postgraduate"
  ) {
    return departments.filter((d) => !d.program_id);
  }
  return [];
}

export function StudentRegistrationSteps({
  step,
  form,
  onChange,
  onFileSelect,
  departments,
  enabledPrograms,
  selectedProgram,
  onSelectProgram,
  hideEmailField = false,
}: StudentStepsProps) {
  const prefersReducedMotion = useReducedMotion();
  const [sameAddress, setSameAddress] = useState(
    !form.permanentAddress || form.permanentAddress === form.presentAddress
  );
  const [activeExamTab, setActiveExamTab] = useState<ExamTab>("SSC");
  const [activeGuardianTab, setActiveGuardianTab] = useState<"Parents" | "Address">("Parents");
  const [showLocalGuardian, setShowLocalGuardian] = useState(
    Boolean(form.localGuardianName || form.localGuardianPhone)
  );

  // Step 1: Account Basics (First Name, Last Name, Email, Mobile — Google / Meta style)
  if (step === 1) {
    return (
      <div className="space-y-4">
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
          <div>
            <label htmlFor="stud-firstname" className={LABEL_CLASS}>
              First Name *
            </label>
            <input
              id="stud-firstname"
              type="text"
              required
              autoFocus
              value={form.firstName}
              onChange={(e) => onChange("firstName", e.target.value)}
              placeholder="e.g. Sakib"
              className={INPUT_CLASS}
            />
          </div>

          <div>
            <label htmlFor="stud-lastname" className={LABEL_CLASS}>
              Last Name *
            </label>
            <input
              id="stud-lastname"
              type="text"
              required
              value={form.lastName}
              onChange={(e) => onChange("lastName", e.target.value)}
              placeholder="e.g. Ahmed"
              className={INPUT_CLASS}
            />
          </div>
        </div>

        {hideEmailField ? (
          <div className="flex items-center justify-between gap-2 px-3.5 py-2.5 rounded-xl bg-success-light/60 border border-success/30 text-xs">
            <span className="text-fg font-medium truncate">
              Google account: <strong className="font-semibold">{form.email}</strong>
            </span>
            <span className="inline-flex items-center gap-1 text-success font-semibold shrink-0">
              <CheckCircle2 className="w-3.5 h-3.5" />
              Verified
            </span>
          </div>
        ) : (
          <div>
            <label htmlFor="stud-email" className={LABEL_CLASS}>
              Email Address *
            </label>
            <input
              id="stud-email"
              type="email"
              required
              value={form.email}
              onChange={(e) => onChange("email", e.target.value)}
              placeholder="name@unicampus.edu"
              className={INPUT_CLASS}
            />
          </div>
        )}

        <div>
          <label htmlFor="stud-phone" className={LABEL_CLASS}>
            Mobile Number *
          </label>
          <div className="flex items-center gap-2">
            <div className="w-[118px] shrink-0">
              <Select
                id="stud-country-code"
                size="lg"
                variant="surface"
                value={form.countryCode}
                onChange={(v) => onChange("countryCode", v)}
                options={COUNTRY_CODES.map((c) => ({ value: c.value, label: c.label }))}
              />
            </div>
            <input
              id="stud-phone"
              type="tel"
              required
              value={form.phone}
              onChange={(e) => onChange("phone", e.target.value)}
              placeholder={form.countryCode === "+880" ? "017XX-XXXXXX" : "Phone number"}
              className={`${INPUT_CLASS} flex-1 min-w-0`}
            />
          </div>
        </div>
      </div>
    );
  }

  // Step 2: Identity & Birthday (4 compact fields — Google / Meta style)
  if (step === 2) {
    return (
      <div className="space-y-4">
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
          <div>
            <label htmlFor="stud-dob" className={LABEL_CLASS}>
              Date of Birth *
            </label>
            <input
              id="stud-dob"
              type="date"
              required
              value={form.dateOfBirth}
              onChange={(e) => onChange("dateOfBirth", e.target.value)}
              className={INPUT_CLASS}
            />
          </div>

          <div>
            <label htmlFor="stud-gender" className={LABEL_CLASS}>
              Gender *
            </label>
            <Select
              id="stud-gender"
              size="lg"
              variant="surface"
              value={form.gender}
              onChange={(v) => onChange("gender", v)}
              options={GENDERS.map((g) => ({ value: g, label: g }))}
            />
          </div>
        </div>

        <div>
          <span className={LABEL_CLASS}>Blood Group</span>
          <div className="grid grid-cols-4 gap-2">
            {BLOOD_GROUPS.map((bg) => (
              <button
                key={bg}
                type="button"
                onClick={() => onChange("bloodGroup", bg)}
                className={`min-h-[44px] rounded-xl text-xs font-semibold border transition-colors cursor-pointer ${
                  form.bloodGroup === bg
                    ? "bg-brand-soft border-brand text-brand"
                    : "bg-surface border-line text-fg-muted hover:text-fg"
                }`}
              >
                {bg}
              </button>
            ))}
          </div>
        </div>

        <div className="space-y-2.5 pt-1">
          <div className="flex items-center justify-between gap-2">
            <label htmlFor="stud-id-doc" className="text-xs font-semibold text-fg">
              {form.idDocumentType === "NID"
                ? "National ID (NID) Number *"
                : "Birth Certificate Number *"}
            </label>
            <div className="inline-flex rounded-lg bg-surface-2 p-0.5 border border-line">
              {(["Birth Certificate", "NID"] as const).map((docType) => (
                <button
                  key={docType}
                  type="button"
                  onClick={() => onChange("idDocumentType", docType)}
                  className={`min-h-[32px] px-2.5 py-1 rounded-md text-[11px] font-semibold transition-colors cursor-pointer ${
                    form.idDocumentType === docType
                      ? "bg-surface text-fg shadow-2xs"
                      : "text-fg-muted hover:text-fg"
                  }`}
                >
                  {docType === "Birth Certificate" ? "Birth Cert" : "NID"}
                </button>
              ))}
            </div>
          </div>
          <input
            id="stud-id-doc"
            type="text"
            required
            value={form.nidOrBirthCert}
            onChange={(e) => onChange("nidOrBirthCert", e.target.value)}
            placeholder={
              form.idDocumentType === "NID"
                ? "10, 13, or 17 digit NID number"
                : "17 digit Birth Registration number"
            }
            className={`${INPUT_CLASS} font-mono`}
          />
        </div>

        <CompactFileUploadRow
          label={`${form.idDocumentType === "NID" ? "NID Card" : "Birth Certificate"} Scan`}
          fileName={form.studentIdDocName}
          placeholder="Upload NID or Birth Certificate (PDF/JPG/PNG)"
          onSelect={(file) => {
            onChange("studentIdDocName", file.name);
            onFileSelect?.("studentIdDocFile", file);
          }}
        />

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
          <div>
            <label htmlFor="stud-religion" className={LABEL_CLASS}>
              Religion
            </label>
            <Select
              id="stud-religion"
              size="lg"
              variant="surface"
              value={form.religion}
              onChange={(v) => onChange("religion", v)}
              options={RELIGIONS.map((r) => ({ value: r, label: r }))}
            />
          </div>
          <div>
            <label htmlFor="stud-nationality" className={LABEL_CLASS}>
              Nationality
            </label>
            <input
              id="stud-nationality"
              type="text"
              value={form.nationality}
              onChange={(e) => onChange("nationality", e.target.value)}
              placeholder="Bangladeshi"
              className={INPUT_CLASS}
            />
          </div>
        </div>
      </div>
    );
  }

  // Step 3: Parents & Address (Tabbed: Parents | Address)
  if (step === 3) {
    const parentsDone = Boolean(
      form.fatherName.trim() &&
        form.fatherPhone.trim() &&
        form.motherName.trim() &&
        form.motherPhone.trim()
    );
    const addressDone = Boolean(form.presentAddress.trim());

    return (
      <div className="space-y-4">
        <div className="grid grid-cols-2 gap-1.5 p-1 rounded-xl bg-surface-2 border border-line">
          {(
            [
              { id: "Parents" as const, label: "Parents & NID *", done: parentsDone },
              { id: "Address" as const, label: "Address *", done: addressDone },
            ] as const
          ).map((tab) => {
            const active = activeGuardianTab === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => setActiveGuardianTab(tab.id)}
                className={`relative min-h-[38px] px-2 rounded-lg text-xs font-semibold inline-flex items-center justify-center gap-1.5 transition-colors cursor-pointer focus:outline-none z-10 ${
                  active ? "text-fg" : "text-fg-muted hover:text-fg"
                }`}
              >
                {active && (
                  <motion.div
                    layoutId="reg-student-guardian-tab"
                    transition={
                      prefersReducedMotion
                        ? { duration: 0 }
                        : { duration: 0.16, ease: [0.22, 1, 0.36, 1] }
                    }
                    className="absolute inset-0 bg-surface border border-line rounded-lg shadow-2xs -z-10"
                  />
                )}
                <span>{tab.label}</span>
                {tab.done && (
                  <CheckCircle2 className="w-3.5 h-3.5 text-success shrink-0" />
                )}
              </button>
            );
          })}
        </div>

        {activeGuardianTab === "Parents" && (
          <div className="space-y-3.5">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label htmlFor="stud-father-name" className={LABEL_CLASS}>
                  Father&apos;s Name *
                </label>
                <input
                  id="stud-father-name"
                  type="text"
                  required
                  value={form.fatherName}
                  onChange={(e) => onChange("fatherName", e.target.value)}
                  placeholder="e.g. Md. Rafiqul Islam"
                  className={INPUT_CLASS}
                />
              </div>
              <div>
                <label htmlFor="stud-father-phone" className={LABEL_CLASS}>
                  Father&apos;s Phone *
                </label>
                <input
                  id="stud-father-phone"
                  type="tel"
                  required
                  value={form.fatherPhone}
                  onChange={(e) => onChange("fatherPhone", e.target.value)}
                  placeholder="017XX-XXXXXX"
                  className={INPUT_CLASS}
                />
              </div>
              <div>
                <label htmlFor="stud-father-nid" className={LABEL_CLASS}>
                  Father&apos;s NID No.
                </label>
                <input
                  id="stud-father-nid"
                  type="text"
                  value={form.fatherNidNo}
                  onChange={(e) => onChange("fatherNidNo", e.target.value)}
                  placeholder="10 or 17 digit NID"
                  className={`${INPUT_CLASS} font-mono`}
                />
              </div>
              <CompactFileUploadRow
                label="Father's NID Scan"
                fileName={form.fatherNidDocName}
                placeholder="Upload NID (PDF/JPG)"
                onSelect={(file) => {
                  onChange("fatherNidDocName", file.name);
                  onFileSelect?.("fatherNidFile", file);
                }}
              />
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 pt-1 border-t border-line/60">
              <div>
                <label htmlFor="stud-mother-name" className={LABEL_CLASS}>
                  Mother&apos;s Name *
                </label>
                <input
                  id="stud-mother-name"
                  type="text"
                  required
                  value={form.motherName}
                  onChange={(e) => onChange("motherName", e.target.value)}
                  placeholder="e.g. Mrs. Fatema Begum"
                  className={INPUT_CLASS}
                />
              </div>
              <div>
                <label htmlFor="stud-mother-phone" className={LABEL_CLASS}>
                  Mother&apos;s Phone *
                </label>
                <input
                  id="stud-mother-phone"
                  type="tel"
                  required
                  value={form.motherPhone}
                  onChange={(e) => onChange("motherPhone", e.target.value)}
                  placeholder="018XX-XXXXXX"
                  className={INPUT_CLASS}
                />
              </div>
              <div>
                <label htmlFor="stud-mother-nid" className={LABEL_CLASS}>
                  Mother&apos;s NID No.
                </label>
                <input
                  id="stud-mother-nid"
                  type="text"
                  value={form.motherNidNo}
                  onChange={(e) => onChange("motherNidNo", e.target.value)}
                  placeholder="10 or 17 digit NID"
                  className={`${INPUT_CLASS} font-mono`}
                />
              </div>
              <CompactFileUploadRow
                label="Mother's NID Scan"
                fileName={form.motherNidDocName}
                placeholder="Upload NID (PDF/JPG)"
                onSelect={(file) => {
                  onChange("motherNidDocName", file.name);
                  onFileSelect?.("motherNidFile", file);
                }}
              />
            </div>

            <button
              type="button"
              onClick={() => setShowLocalGuardian((prev) => !prev)}
              className="text-xs font-semibold text-brand hover:underline cursor-pointer"
            >
              {showLocalGuardian
                ? "− Hide Local Guardian"
                : "+ Add Local Guardian (Optional)"}
            </button>

            <Collapse open={showLocalGuardian} suppressStackMargin spacingClassName="pt-1">
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 p-3 rounded-xl bg-surface-2 border border-line">
                <div>
                  <label htmlFor="stud-lg-name" className={LABEL_CLASS}>
                    Guardian Name
                  </label>
                  <input
                    id="stud-lg-name"
                    type="text"
                    value={form.localGuardianName}
                    onChange={(e) => onChange("localGuardianName", e.target.value)}
                    placeholder="Full name"
                    className={INPUT_CLASS}
                  />
                </div>
                <div>
                  <label htmlFor="stud-lg-rel" className={LABEL_CLASS}>
                    Relation
                  </label>
                  <input
                    id="stud-lg-rel"
                    type="text"
                    value={form.localGuardianRelation}
                    onChange={(e) => onChange("localGuardianRelation", e.target.value)}
                    placeholder="e.g. Uncle / Sister"
                    className={INPUT_CLASS}
                  />
                </div>
                <div>
                  <label htmlFor="stud-lg-phone" className={LABEL_CLASS}>
                    Guardian Phone
                  </label>
                  <input
                    id="stud-lg-phone"
                    type="tel"
                    value={form.localGuardianPhone}
                    onChange={(e) => onChange("localGuardianPhone", e.target.value)}
                    placeholder="017XX-XXXXXX"
                    className={INPUT_CLASS}
                  />
                </div>
                <div>
                  <label htmlFor="stud-lg-nid" className={LABEL_CLASS}>
                    Guardian NID No.
                  </label>
                  <input
                    id="stud-lg-nid"
                    type="text"
                    value={form.localGuardianNid}
                    onChange={(e) => onChange("localGuardianNid", e.target.value)}
                    placeholder="Optional"
                    className={`${INPUT_CLASS} font-mono`}
                  />
                </div>
              </div>
            </Collapse>

            {parentsDone && !addressDone && (
              <button
                type="button"
                onClick={() => setActiveGuardianTab("Address")}
                className="text-xs font-semibold text-brand hover:underline cursor-pointer block"
              >
                Parents complete &rarr; Fill Address next
              </button>
            )}
          </div>
        )}

        {activeGuardianTab === "Address" && (
          <div className="space-y-3.5">
            <div>
              <label htmlFor="stud-present-addr" className={LABEL_CLASS}>
                Present Address *
              </label>
              <input
                id="stud-present-addr"
                type="text"
                required
                value={form.presentAddress}
                onChange={(e) => {
                  onChange("presentAddress", e.target.value);
                  if (sameAddress) onChange("permanentAddress", e.target.value);
                }}
                placeholder="House, Road, Thana, District (e.g. Dhanmondi, Dhaka)"
                className={INPUT_CLASS}
              />
            </div>

            <label className="inline-flex items-center gap-2 text-xs text-fg-muted cursor-pointer select-none min-h-[36px]">
              <input
                type="checkbox"
                checked={sameAddress}
                onChange={(e) => {
                  const checked = e.target.checked;
                  setSameAddress(checked);
                  if (checked) onChange("permanentAddress", form.presentAddress);
                }}
                className="w-4 h-4 rounded accent-[var(--brand)] border-line cursor-pointer"
              />
              <span>Permanent address is the same as present address</span>
            </label>

            <Collapse open={!sameAddress} suppressStackMargin spacingClassName="pt-1">
              <div>
                <label htmlFor="stud-perm-addr" className={LABEL_CLASS}>
                  Permanent Address
                </label>
                <input
                  id="stud-perm-addr"
                  type="text"
                  value={form.permanentAddress}
                  onChange={(e) => onChange("permanentAddress", e.target.value)}
                  placeholder="Village / Area, Upazila, District"
                  className={INPUT_CLASS}
                />
              </div>
            </Collapse>
          </div>
        )}
      </div>
    );
  }

  // Step 4: Dynamic Program, Unit/Group & Class/Year/Semester Selection
  if (step === 4) {
    const program = selectedProgram || enabledPrograms[0];
    const terms = resolveProgramTerminology(program);
    const programDepts = filterDepartmentsForProgram(departments, program);
    const activeDept =
      programDepts.find((d) => d.id === form.deptId) || programDepts[0];
    const isSchoolOrHsc = isSchoolOrCollegeTier(program?.tier_category);
    const isSecondary = program?.tier_category === "secondary";
    const isHsc = program?.tier_category === "higher_secondary";
    const isClass9Or10 =
      isSecondary &&
      (form.semesterName === "Class 9" || form.semesterName === "Class 10");

    const programTermLabels =
      program?.term_labels && program.term_labels.length > 0
        ? program.term_labels
        : getSemestersForCount(activeDept?.total_semesters);

    const allOrdinal =
      program?.term_type === "semester" &&
      programTermLabels.every((t) => isOrdinalSemester(t));

    const availableDegreePrograms = !isSchoolOrHsc
      ? getProgramsForDepartment(
          activeDept?.code,
          activeDept?.name,
          program?.tier_category
        )
      : [];

    const activeSemCount =
      program?.tier_category === "postgraduate"
        ? Math.min(programTermLabels.length, clampProgramSemesters(activeDept?.total_semesters))
        : clampProgramSemesters(
            activeDept?.total_semesters ?? programTermLabels.length
          );
    const activeAcademicYears = allOrdinal
      ? getAcademicYearsForCount(activeSemCount)
      : [];

    const handleGroupChange = (nextGroup: string) => {
      onChange("academicGroup", nextGroup);
      // Auto-match a department/group unit under this program if one matches the chosen group
      const lower = nextGroup.toLowerCase();
      const matched = programDepts.find(
        (d) =>
          d.name.toLowerCase().includes(lower) ||
          d.code.toLowerCase().includes(lower.slice(0, 3))
      );
      if (matched) {
        onChange("deptId", matched.id);
      }
    };

    return (
      <div className="space-y-4">
        {/* Enabled Academic Program Selector (auto-selected badge if only 1 enabled) */}
        {enabledPrograms.length > 1 ? (
          <div>
            <label htmlFor="stud-academic-program" className={LABEL_CLASS}>
              Academic Program / Level *
            </label>
            <Select
              id="stud-academic-program"
              size="lg"
              variant="surface"
              value={program?.id || ""}
              onChange={(nextProgramId) => onSelectProgram(nextProgramId)}
              options={enabledPrograms.map((p) => ({
                value: p.id,
                label: p.name,
              }))}
            />
          </div>
        ) : program ? (
          <div className="flex items-center justify-between gap-2 px-3.5 py-2.5 rounded-xl bg-brand-soft/60 border border-brand/25 text-xs">
            <span className="inline-flex items-center gap-2 font-semibold text-fg truncate">
              <GraduationCap className="w-4 h-4 text-brand shrink-0" />
              <span className="truncate">{program.name}</span>
            </span>
            <Badge variant="brand">{program.short_label}</Badge>
          </div>
        ) : null}

        {/* University / Custom Semester Programs: Department + Degree Program */}
        {!isSchoolOrHsc ? (
          <>
            <div>
              <label htmlFor="stud-dept" className={LABEL_CLASS}>
                {terms.unitLabel} *
              </label>
              <Select
                id="stud-dept"
                size="lg"
                variant="surface"
                value={activeDept?.id || ""}
                disabled={programDepts.length === 0}
                onChange={(nextDeptId) => {
                  onChange("deptId", nextDeptId);
                  const nextDept = programDepts.find((d) => d.id === nextDeptId);
                  const nextPrograms = getProgramsForDepartment(
                    nextDept?.code,
                    nextDept?.name,
                    program?.tier_category
                  );
                  onChange("programName", nextPrograms[0] || program?.name || "");
                  const nextSems =
                    program?.tier_category === "postgraduate"
                      ? programTermLabels
                      : getSemestersForCount(nextDept?.total_semesters);
                  if (!nextSems.includes(form.semesterName)) {
                    onChange("semesterName", nextSems[0] as AcademicTermName);
                  }
                }}
                placeholder="No academic units available yet"
                options={
                  programDepts.length === 0
                    ? [{ value: "", label: "No academic units available yet" }]
                    : programDepts.map((d) => ({
                        value: d.id,
                        label: `${d.name} (${d.code})`,
                      }))
                }
              />
            </div>

            {availableDegreePrograms.length > 0 && (
              <div>
                <label htmlFor="stud-program" className={LABEL_CLASS}>
                  Degree Track *
                </label>
                <Select
                  id="stud-program"
                  size="lg"
                  variant="surface"
                  value={
                    availableDegreePrograms.includes(form.programName)
                      ? form.programName
                      : availableDegreePrograms[0] || ""
                  }
                  onChange={(v) => onChange("programName", v)}
                  options={availableDegreePrograms.map((prog) => ({
                    value: prog,
                    label: prog,
                  }))}
                />
              </div>
            )}
          </>
        ) : (
          /* School / HSC Wing or Group Unit selector when multiple units exist and not using Group dropdown */
          programDepts.length > 1 &&
          !isHsc && (
            <div>
              <label htmlFor="stud-wing" className={LABEL_CLASS}>
                {terms.unitLabel} *
              </label>
              <Select
                id="stud-wing"
                size="lg"
                variant="surface"
                value={activeDept?.id || ""}
                onChange={(v) => onChange("deptId", v)}
                options={programDepts.map((d) => ({
                  value: d.id,
                  label: `${d.name} (${d.code})`,
                }))}
              />
            </div>
          )
        )}

        {/* Class / Year / Semester Selector */}
        <div className="space-y-2.5">
          <div className="flex items-center justify-between gap-2">
            <span className="text-xs font-semibold text-fg">
              {program?.term_type === "class"
                ? "Select Admission Class *"
                : program?.term_type === "year"
                  ? "Select HSC Year *"
                  : `Admission ${terms.termLabel} *`}
            </span>
            <span className="text-xs font-medium text-brand truncate">
              {formatYearSemester(form.semesterName)}
            </span>
          </div>

          {allOrdinal && activeAcademicYears.length > 0 ? (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
              {activeAcademicYears.map((yr) => (
                <div
                  key={yr.year}
                  className="p-2.5 rounded-xl bg-surface-2 border border-line space-y-2"
                >
                  <div className="text-[11px] font-semibold uppercase tracking-wider text-fg-muted">
                    {yr.label}
                  </div>
                  <div className="grid grid-cols-2 gap-1.5">
                    {yr.semesters.map((sem) => {
                      const active = form.semesterName === sem;
                      return (
                        <button
                          key={sem}
                          type="button"
                          onClick={() =>
                            onChange("semesterName", sem as AcademicTermName)
                          }
                          className={`min-h-[44px] px-2 rounded-lg text-xs font-semibold border transition-colors cursor-pointer ${
                            active
                              ? "bg-brand text-on-brand border-brand"
                              : "bg-surface text-fg border-line hover:border-brand/50"
                          }`}
                        >
                          {sem.replace(" Semester", " Sem")}
                        </button>
                      );
                    })}
                  </div>
                </div>
              ))}
            </div>
          ) : (
            <div
              className={`grid gap-2 ${
                programTermLabels.length <= 2
                  ? "grid-cols-2"
                  : programTermLabels.length <= 6
                    ? "grid-cols-2 sm:grid-cols-3"
                    : "grid-cols-2 sm:grid-cols-4"
              }`}
            >
              {programTermLabels.map((termLabel) => {
                const active = form.semesterName === termLabel;
                return (
                  <button
                    key={termLabel}
                    type="button"
                    onClick={() => onChange("semesterName", termLabel)}
                    className={`min-h-[44px] px-3 rounded-xl text-xs font-semibold border transition-colors cursor-pointer ${
                      active
                        ? "bg-brand text-on-brand border-brand"
                        : "bg-surface text-fg border-line hover:border-brand/50"
                    }`}
                  >
                    {termLabel}
                  </button>
                );
              })}
            </div>
          )}

          {/* Academic Group Selector for HSC or Secondary Class 9–10 */}
          <Collapse
            open={isHsc || isClass9Or10}
            suppressStackMargin
            spacingClassName="pt-3"
          >
            <div>
              <label htmlFor="stud-academic-group" className={LABEL_CLASS}>
                Academic Group ({isHsc ? "HSC" : "SSC Class 9–10"}) *
              </label>
              <Select
                id="stud-academic-group"
                size="lg"
                variant="surface"
                value={form.academicGroup || "Science"}
                onChange={handleGroupChange}
                options={SCHOOL_ACADEMIC_GROUPS.map((g) => ({
                  value: g,
                  label: g,
                }))}
              />
            </div>
          </Collapse>

          {allOrdinal && (
            <p className="text-[11px] text-fg-muted">
              {activeDept?.code ? `${activeDept.code} uses` : "This program uses"} a{" "}
              {formatProgramDuration(activeSemCount)} structure (
              {programTermLabels[0]} to{" "}
              {programTermLabels[Math.min(activeSemCount, programTermLabels.length) - 1]}
              ).
            </p>
          )}

          {isSchoolOrHsc && (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5 pt-1">
              <div>
                <label htmlFor="stud-version" className={LABEL_CLASS}>
                  Version / Medium *
                </label>
                <Select
                  id="stud-version"
                  size="lg"
                  variant="surface"
                  value={form.versionMedium}
                  onChange={(v) => onChange("versionMedium", v)}
                  options={VERSION_MEDIUMS.map((m) => ({ value: m, label: m }))}
                />
              </div>
              <div>
                <label htmlFor="stud-shift" className={LABEL_CLASS}>
                  Shift *
                </label>
                <Select
                  id="stud-shift"
                  size="lg"
                  variant="surface"
                  value={form.shiftName}
                  onChange={(v) => onChange("shiftName", v)}
                  options={SHIFT_OPTIONS.map((s) => ({ value: s, label: s }))}
                />
              </div>
            </div>
          )}
        </div>
      </div>
    );
  }

  // Step 6: Admission Fee Payment Verification (TrxID + Pay Slip Screenshot/PDF)
  if (step === 6) {
    const handleSlipUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
      const file = e.target.files?.[0];
      if (!file) return;
      onChange("paymentSlipName", file.name);
      onFileSelect?.("paymentSlipFile", file);
      if (file.type.startsWith("image/")) {
        const reader = new FileReader();
        reader.onload = () => {
          if (typeof reader.result === "string") {
            onChange("paymentSlipPreviewUrl", reader.result);
          }
        };
        reader.readAsDataURL(file);
      } else {
        onChange("paymentSlipPreviewUrl", "");
      }
    };

    return (
      <div className="space-y-4">
        <div>
          <span className={LABEL_CLASS}>Payment Method *</span>
          <div className="grid grid-cols-2 gap-2">
            {ADMISSION_PAYMENT_METHODS.map((method) => (
              <button
                key={method}
                type="button"
                onClick={() => onChange("paymentMethod", method)}
                className={`min-h-[44px] px-3 rounded-xl text-xs font-semibold border transition-colors cursor-pointer ${
                  form.paymentMethod === method
                    ? "bg-brand-soft border-brand text-brand"
                    : "bg-surface border-line text-fg-muted hover:text-fg"
                }`}
              >
                {method}
              </button>
            ))}
          </div>
        </div>

        <div>
          <label htmlFor="pay-trx-id" className={LABEL_CLASS}>
            Transaction ID (TrxID) / Bank Slip No. *
          </label>
          <input
            id="pay-trx-id"
            type="text"
            required
            value={form.paymentTrxId}
            onChange={(e) => onChange("paymentTrxId", e.target.value)}
            placeholder="e.g. BKH89A42K1 or SLIP-2026-0412"
            className={`${INPUT_CLASS} font-mono`}
          />
        </div>

        <div className="grid grid-cols-2 gap-3">
          <div>
            <label htmlFor="pay-amount" className={LABEL_CLASS}>
              Amount Paid (BDT ৳) *
            </label>
            <input
              id="pay-amount"
              type="number"
              min="0"
              required
              value={form.paymentAmount}
              onChange={(e) => onChange("paymentAmount", e.target.value)}
              placeholder="15000"
              className={`${INPUT_CLASS} font-mono`}
            />
          </div>
          <div>
            <label htmlFor="pay-date" className={LABEL_CLASS}>
              Payment Date
            </label>
            <input
              id="pay-date"
              type="date"
              value={form.paymentDate}
              onChange={(e) => onChange("paymentDate", e.target.value)}
              className={INPUT_CLASS}
            />
          </div>
        </div>

        <div className="space-y-2">
          <span className={LABEL_CLASS}>
            Admission Pay Slip Screenshot / PDF *
          </span>
          <label className="flex items-center justify-between gap-3 px-3.5 min-h-[44px] py-2.5 rounded-xl bg-surface-2 border border-dashed border-line hover:border-brand cursor-pointer transition-colors">
            <span className="inline-flex items-center gap-2 text-xs font-medium text-fg truncate">
              {form.paymentSlipName ? (
                <>
                  <FileCheck2 className="w-4 h-4 text-success shrink-0" />
                  <span className="truncate">{form.paymentSlipName}</span>
                </>
              ) : (
                <>
                  <Upload className="w-4 h-4 text-brand shrink-0" />
                  <span>Upload Pay Slip (PNG, JPG, or PDF)</span>
                </>
              )}
            </span>
            <span className="text-[11px] font-semibold text-brand shrink-0">
              {form.paymentSlipName ? "Change" : "Browse"}
            </span>
            <input
              type="file"
              accept=".pdf,image/*"
              onChange={handleSlipUpload}
              className="hidden"
            />
          </label>

          {form.paymentSlipPreviewUrl && (
            <div className="rounded-xl overflow-hidden border border-line bg-surface-2 max-h-36 flex items-center justify-center">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={form.paymentSlipPreviewUrl}
                alt="Admission pay slip preview"
                className="max-h-36 w-auto object-contain"
              />
            </div>
          )}
        </div>
      </div>
    );
  }

  // Step 5: Dynamic Prior Academic Credentials (adapts strictly to program.required_prior_exams)
  const requiredExams = selectedProgram?.required_prior_exams ?? ["SSC", "HSC"];

  // Case 1: Primary / Secondary (required_prior_exams = []) — skip SSC/HSC tabs completely!
  if (requiredExams.length === 0) {
    return (
      <div className="space-y-4">
        <div className="flex items-start gap-2.5 p-3.5 rounded-xl bg-brand-soft/50 border border-brand/20 text-xs text-fg">
          <Info className="w-4 h-4 text-brand shrink-0 mt-0.5" />
          <div className="space-y-0.5">
            <p className="font-semibold">
              No public board exam results required
            </p>
            <p className="text-fg-muted">
              For {selectedProgram?.short_label || "this program"}, SSC/HSC board credentials are skipped. You may optionally share previous school or transfer details below.
            </p>
          </div>
        </div>

        <div>
          <label htmlFor="prev-school" className={LABEL_CLASS}>
            Previous School / Institution <span className="text-fg-muted font-normal">(Optional)</span>
          </label>
          <input
            id="prev-school"
            type="text"
            value={form.previousSchoolName}
            onChange={(e) => onChange("previousSchoolName", e.target.value)}
            placeholder="e.g. Ideal School & College, Motijheel"
            className={INPUT_CLASS}
          />
        </div>

        <div>
          <label htmlFor="prev-class" className={LABEL_CLASS}>
            Last Completed Class / Grade <span className="text-fg-muted font-normal">(Optional)</span>
          </label>
          <input
            id="prev-class"
            type="text"
            value={form.previousClass}
            onChange={(e) => onChange("previousClass", e.target.value)}
            placeholder="e.g. Class 5 or KG"
            className={INPUT_CLASS}
          />
        </div>

        <div className="space-y-1.5">
          <span className={LABEL_CLASS}>
            Transfer Certificate / Progress Report{" "}
            <span className="text-fg-muted font-normal">(Optional)</span>
          </span>
          <label className="flex items-center justify-between gap-3 px-3.5 min-h-[44px] py-2.5 rounded-xl bg-surface-2 border border-dashed border-line hover:border-brand cursor-pointer transition-colors">
            <span className="inline-flex items-center gap-2 text-xs font-medium text-fg truncate">
              {form.transferCertFilename ? (
                <>
                  <FileCheck2 className="w-4 h-4 text-success shrink-0" />
                  <span className="truncate">{form.transferCertFilename}</span>
                </>
              ) : (
                <>
                  <Upload className="w-4 h-4 text-brand shrink-0" />
                  <span>Upload Transfer Certificate or Report Card (PDF/JPG)</span>
                </>
              )}
            </span>
            <span className="text-[11px] font-semibold text-brand shrink-0">
              {form.transferCertFilename ? "Change" : "Browse"}
            </span>
            <input
              type="file"
              accept=".pdf,image/*"
              onChange={(e) => {
                const file = e.target.files?.[0];
                if (file) {
                  onChange("transferCertFilename", file.name);
                  onFileSelect?.("transferCertFile", file);
                }
              }}
              className="hidden"
            />
          </label>
        </div>
      </div>
    );
  }

  const requiresSsc = requiredExams.includes("SSC");
  const requiresHsc = requiredExams.includes("HSC");
  const requiresUndergrad = requiredExams.includes("UNDERGRAD");
  const includeOptionalJsc =
    requiredExams.includes("JSC") ||
    (requiresSsc && requiresHsc && !requiresUndergrad);

  const sscDone = Boolean(
    form.sscRoll.trim() && form.sscRegNo.trim() && form.sscGpa.trim()
  );
  const hscDone = Boolean(
    form.hscRoll.trim() && form.hscRegNo.trim() && form.hscGpa.trim()
  );
  const ugDone = Boolean(
    form.undergradDegree.trim() &&
      form.undergradUniversity.trim() &&
      form.undergradYear.trim() &&
      form.undergradCgpa.trim()
  );
  const jscDone = Boolean(form.jscGpa.trim() || form.jscRoll.trim());

  const tabs: { id: ExamTab; label: string; done: boolean }[] = [];
  if (requiresSsc) tabs.push({ id: "SSC", label: "SSC *", done: sscDone });
  if (requiresHsc) tabs.push({ id: "HSC", label: "HSC *", done: hscDone });
  if (requiresUndergrad)
    tabs.push({ id: "UNDERGRAD", label: "Undergrad *", done: ugDone });
  if (includeOptionalJsc)
    tabs.push({
      id: "JSC",
      label: requiredExams.includes("JSC") ? "JSC *" : "JSC (Opt.)",
      done: jscDone,
    });

  const currentTab: ExamTab = tabs.some((t) => t.id === activeExamTab)
    ? activeExamTab
    : tabs[0]?.id || "SSC";

  return (
    <div className="space-y-4">
      {/* Segmented Exam Tab Switcher (only shown when 2+ tabs exist) */}
      {tabs.length > 1 ? (
        <div
          className={`grid gap-1.5 p-1 rounded-xl bg-surface-2 border border-line ${
            tabs.length === 2 ? "grid-cols-2" : "grid-cols-3"
          }`}
        >
          {tabs.map((tab) => {
            const active = currentTab === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => setActiveExamTab(tab.id)}
                className={`relative min-h-[38px] px-2 rounded-lg text-xs font-semibold inline-flex items-center justify-center gap-1.5 transition-colors cursor-pointer focus:outline-none z-10 ${
                  active ? "text-fg" : "text-fg-muted hover:text-fg"
                }`}
              >
                {active && (
                  <motion.div
                    layoutId="reg-student-exam-tab"
                    transition={
                      prefersReducedMotion
                        ? { duration: 0 }
                        : { duration: 0.16, ease: [0.22, 1, 0.36, 1] }
                    }
                    className="absolute inset-0 bg-surface border border-line rounded-lg shadow-2xs -z-10"
                  />
                )}
                <span>{tab.label}</span>
                {tab.done && (
                  <CheckCircle2 className="w-3.5 h-3.5 text-success shrink-0" />
                )}
              </button>
            );
          })}
        </div>
      ) : (
        <div className="flex items-center justify-between px-3.5 py-2 rounded-xl bg-surface-2 border border-line text-xs">
          <span className="font-semibold text-fg">
            Required: {tabs[0]?.label.replace(" *", "")} Board Credentials
          </span>
          {tabs[0]?.done && (
            <span className="inline-flex items-center gap-1 text-success font-semibold">
              <CheckCircle2 className="w-3.5 h-3.5" />
              Complete
            </span>
          )}
        </div>
      )}

      {currentTab === "SSC" && (
        <div className="space-y-3.5">
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-3">
            <div>
              <label htmlFor="ssc-board" className={LABEL_CLASS}>
                Board *
              </label>
              <Select
                id="ssc-board"
                size="lg"
                variant="surface"
                value={form.sscBoard}
                onChange={(v) => onChange("sscBoard", v)}
                options={BD_EDUCATION_BOARDS.map((b) => ({ value: b, label: b }))}
              />
            </div>
            <div>
              <label htmlFor="ssc-group" className={LABEL_CLASS}>
                Group *
              </label>
              <Select
                id="ssc-group"
                size="lg"
                variant="surface"
                value={form.sscGroup}
                onChange={(v) => onChange("sscGroup", v)}
                options={BD_ACADEMIC_GROUPS.map((g) => ({ value: g, label: g }))}
              />
            </div>
            <div className="col-span-2 sm:col-span-1">
              <label htmlFor="ssc-year" className={LABEL_CLASS}>
                Passing Year *
              </label>
              <input
                id="ssc-year"
                type="text"
                value={form.sscYear}
                onChange={(e) => onChange("sscYear", e.target.value)}
                placeholder="2022"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div>
              <label htmlFor="ssc-roll" className={LABEL_CLASS}>
                SSC Roll No. *
              </label>
              <input
                id="ssc-roll"
                type="text"
                value={form.sscRoll}
                onChange={(e) => onChange("sscRoll", e.target.value)}
                placeholder="6-digit roll"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
            <div>
              <label htmlFor="ssc-reg" className={LABEL_CLASS}>
                Registration No. *
              </label>
              <input
                id="ssc-reg"
                type="text"
                value={form.sscRegNo}
                onChange={(e) => onChange("sscRegNo", e.target.value)}
                placeholder="10-digit reg no."
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
            <div>
              <label htmlFor="ssc-gpa" className={LABEL_CLASS}>
                GPA (Out of 5.00) *
              </label>
              <input
                id="ssc-gpa"
                type="text"
                value={form.sscGpa}
                onChange={(e) => onChange("sscGpa", e.target.value)}
                placeholder="5.00"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
          </div>

          <div>
            <label htmlFor="ssc-inst" className={LABEL_CLASS}>
              School / Institution Name
            </label>
            <input
              id="ssc-inst"
              type="text"
              value={form.sscInstitution}
              onChange={(e) => onChange("sscInstitution", e.target.value)}
              placeholder="e.g. Dhaka Residential Model College"
              className={INPUT_CLASS}
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <CompactFileUploadRow
              label="SSC Marksheet / Transcript"
              fileName={form.sscMarksheetName}
              placeholder="Upload Marksheet (PDF/JPG)"
              onSelect={(file) => {
                onChange("sscMarksheetName", file.name);
                onFileSelect?.("sscMarksheetFile", file);
              }}
            />
            <CompactFileUploadRow
              label="SSC Registration Card"
              fileName={form.sscRegCardName}
              placeholder="Upload Reg Card (PDF/JPG)"
              onSelect={(file) => {
                onChange("sscRegCardName", file.name);
                onFileSelect?.("sscRegCardFile", file);
              }}
            />
          </div>

          {requiresHsc && sscDone && !hscDone && (
            <button
              type="button"
              onClick={() => setActiveExamTab("HSC")}
              className="text-xs font-semibold text-brand hover:underline cursor-pointer"
            >
              SSC complete &rarr; Fill HSC details next
            </button>
          )}
        </div>
      )}

      {currentTab === "HSC" && (
        <div className="space-y-3.5">
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-3">
            <div>
              <label htmlFor="hsc-board" className={LABEL_CLASS}>
                Board *
              </label>
              <Select
                id="hsc-board"
                size="lg"
                variant="surface"
                value={form.hscBoard}
                onChange={(v) => onChange("hscBoard", v)}
                options={BD_EDUCATION_BOARDS.map((b) => ({ value: b, label: b }))}
              />
            </div>
            <div>
              <label htmlFor="hsc-group" className={LABEL_CLASS}>
                Group *
              </label>
              <Select
                id="hsc-group"
                size="lg"
                variant="surface"
                value={form.hscGroup}
                onChange={(v) => onChange("hscGroup", v)}
                options={BD_ACADEMIC_GROUPS.map((g) => ({ value: g, label: g }))}
              />
            </div>
            <div className="col-span-2 sm:col-span-1">
              <label htmlFor="hsc-year" className={LABEL_CLASS}>
                Passing Year *
              </label>
              <input
                id="hsc-year"
                type="text"
                value={form.hscYear}
                onChange={(e) => onChange("hscYear", e.target.value)}
                placeholder="2024"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div>
              <label htmlFor="hsc-roll" className={LABEL_CLASS}>
                HSC Roll No. *
              </label>
              <input
                id="hsc-roll"
                type="text"
                value={form.hscRoll}
                onChange={(e) => onChange("hscRoll", e.target.value)}
                placeholder="6-digit roll"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
            <div>
              <label htmlFor="hsc-reg" className={LABEL_CLASS}>
                Registration No. *
              </label>
              <input
                id="hsc-reg"
                type="text"
                value={form.hscRegNo}
                onChange={(e) => onChange("hscRegNo", e.target.value)}
                placeholder="10-digit reg no."
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
            <div>
              <label htmlFor="hsc-gpa" className={LABEL_CLASS}>
                GPA (Out of 5.00) *
              </label>
              <input
                id="hsc-gpa"
                type="text"
                value={form.hscGpa}
                onChange={(e) => onChange("hscGpa", e.target.value)}
                placeholder="5.00"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
          </div>

          <div>
            <label htmlFor="hsc-inst" className={LABEL_CLASS}>
              College / Institution Name
            </label>
            <input
              id="hsc-inst"
              type="text"
              value={form.hscInstitution}
              onChange={(e) => onChange("hscInstitution", e.target.value)}
              placeholder="e.g. Notre Dame College, Dhaka"
              className={INPUT_CLASS}
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <CompactFileUploadRow
              label="HSC Marksheet / Transcript"
              fileName={form.hscMarksheetName}
              placeholder="Upload Marksheet (PDF/JPG)"
              onSelect={(file) => {
                onChange("hscMarksheetName", file.name);
                onFileSelect?.("hscMarksheetFile", file);
              }}
            />
            <CompactFileUploadRow
              label="HSC Reg Card / Testimonial"
              fileName={form.hscRegCardName || form.testimonialName}
              placeholder="Upload Reg Card (PDF/JPG)"
              onSelect={(file) => {
                onChange("hscRegCardName", file.name);
                onFileSelect?.("hscRegCardFile", file);
              }}
            />
          </div>

          {requiresUndergrad && hscDone && !ugDone && (
            <button
              type="button"
              onClick={() => setActiveExamTab("UNDERGRAD")}
              className="text-xs font-semibold text-brand hover:underline cursor-pointer"
            >
              HSC complete &rarr; Fill Undergraduate degree next
            </button>
          )}
        </div>
      )}

      {currentTab === "UNDERGRAD" && (
        <div className="space-y-3.5">
          <div>
            <label htmlFor="stud-ug-degree" className={LABEL_CLASS}>
              Undergraduate Degree *
            </label>
            <input
              id="stud-ug-degree"
              type="text"
              value={form.undergradDegree}
              onChange={(e) => onChange("undergradDegree", e.target.value)}
              placeholder="e.g. B.Sc. in Computer Science & Engineering"
              className={INPUT_CLASS}
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label htmlFor="stud-ug-uni" className={LABEL_CLASS}>
                University / Institution *
              </label>
              <input
                id="stud-ug-uni"
                type="text"
                value={form.undergradUniversity}
                onChange={(e) => onChange("undergradUniversity", e.target.value)}
                placeholder="e.g. University of Dhaka / BUET"
                className={INPUT_CLASS}
              />
            </div>
            <div>
              <label htmlFor="stud-ug-dept" className={LABEL_CLASS}>
                Department / Major
              </label>
              <input
                id="stud-ug-dept"
                type="text"
                value={form.undergradDepartment}
                onChange={(e) => onChange("undergradDepartment", e.target.value)}
                placeholder="e.g. CSE / Finance"
                className={INPUT_CLASS}
              />
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label htmlFor="stud-ug-year" className={LABEL_CLASS}>
                Passing Year *
              </label>
              <input
                id="stud-ug-year"
                type="text"
                value={form.undergradYear}
                onChange={(e) => onChange("undergradYear", e.target.value)}
                placeholder="2025"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
            <div>
              <label htmlFor="stud-ug-cgpa" className={LABEL_CLASS}>
                CGPA (Out of 4.00) *
              </label>
              <input
                id="stud-ug-cgpa"
                type="text"
                value={form.undergradCgpa}
                onChange={(e) => onChange("undergradCgpa", e.target.value)}
                placeholder="3.65"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <CompactFileUploadRow
              label="Undergraduate Transcript"
              fileName={form.undergradTranscriptName}
              placeholder="Upload Transcript (PDF/JPG)"
              onSelect={(file) => {
                onChange("undergradTranscriptName", file.name);
                onFileSelect?.("undergradTranscriptFile", file);
              }}
            />
            <CompactFileUploadRow
              label="Provisional / Main Certificate"
              fileName={form.undergradCertName}
              placeholder="Upload Certificate (PDF/JPG)"
              onSelect={(file) => {
                onChange("undergradCertName", file.name);
                onFileSelect?.("undergradCertFile", file);
              }}
            />
          </div>
        </div>
      )}

      {currentTab === "JSC" && (
        <div className="space-y-3.5">
          <p className="text-xs text-fg-muted">
            Optional: provide JSC / JDC details if applicable to your cohort.
          </p>
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label htmlFor="jsc-board" className={LABEL_CLASS}>
                Board
              </label>
              <Select
                id="jsc-board"
                size="lg"
                variant="surface"
                value={form.jscBoard}
                onChange={(v) => onChange("jscBoard", v)}
                options={BD_EDUCATION_BOARDS.map((b) => ({ value: b, label: b }))}
              />
            </div>
            <div>
              <label htmlFor="jsc-year" className={LABEL_CLASS}>
                Passing Year
              </label>
              <input
                id="jsc-year"
                type="text"
                value={form.jscYear}
                onChange={(e) => onChange("jscYear", e.target.value)}
                placeholder="2019"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
            <div>
              <label htmlFor="jsc-roll" className={LABEL_CLASS}>
                JSC Roll No.
              </label>
              <input
                id="jsc-roll"
                type="text"
                value={form.jscRoll}
                onChange={(e) => onChange("jscRoll", e.target.value)}
                placeholder="Optional"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
            <div>
              <label htmlFor="jsc-gpa" className={LABEL_CLASS}>
                JSC GPA
              </label>
              <input
                id="jsc-gpa"
                type="text"
                value={form.jscGpa}
                onChange={(e) => onChange("jscGpa", e.target.value)}
                placeholder="e.g. 5.00"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
