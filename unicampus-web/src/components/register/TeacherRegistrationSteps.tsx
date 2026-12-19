"use client";

import React, { useEffect, useRef, useState } from "react";
import { motion, useReducedMotion } from "framer-motion";
import { Upload, FileCheck2, CheckCircle2, GraduationCap } from "lucide-react";
import { Select } from "@/components/ui/Select";
import { Collapse } from "@/components/ui/Collapse";
import { Badge } from "@/components/ui/Badge";
import type { AcademicProgram, Department } from "@/types/admin";
import {
  isSchoolOrCollegeTier,
  resolveProgramTerminology,
} from "@/lib/programTerminology";
import {
  BLOOD_GROUPS,
  COUNTRY_CODES,
  GENDERS,
  HIGHEST_DEGREES,
  RELIGIONS,
  getDesignationsForTier,
  type TeacherRegistrationForm,
} from "./registerConstants";
import { CompactFileUploadRow } from "./CompactFileUploadRow";
import {
  filterDepartmentsForProgram,
  type RegistrationTabController,
} from "./StudentRegistrationSteps";
import type { RegistrationFileKey } from "@/lib/supabase/syncBridge";

interface TeacherStepsProps {
  step: number;
  form: TeacherRegistrationForm;
  onChange: <K extends keyof TeacherRegistrationForm>(
    key: K,
    value: TeacherRegistrationForm[K]
  ) => void;
  onFileSelect?: (key: RegistrationFileKey, file: File | null) => void;
  departments: Department[];
  enabledPrograms: AcademicProgram[];
  selectedProgram?: AcademicProgram;
  onSelectProgram: (programId: string) => void;
  hideEmailField?: boolean;
  onTabControllerChange?: (ctrl: RegistrationTabController | null) => void;
}

const INPUT_CLASS =
  "w-full min-h-[44px] px-3.5 py-2.5 rounded-xl bg-surface border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors";
const LABEL_CLASS = "text-xs font-semibold text-fg block mb-1.5";

type CredTab = "Undergrad" | "Postgrad" | "Docs";

export function TeacherRegistrationSteps({
  step,
  form,
  onChange,
  onFileSelect,
  departments,
  enabledPrograms,
  selectedProgram,
  onSelectProgram,
  hideEmailField = false,
  onTabControllerChange,
}: TeacherStepsProps) {
  const prefersReducedMotion = useReducedMotion();
  const [sameAddress, setSameAddress] = useState(
    !form.permanentAddress || form.permanentAddress === form.presentAddress
  );
  const [activeCredTab, setActiveCredTab] = useState<CredTab>("Undergrad");
  const [activeIdTab, setActiveIdTab] = useState<"Personal" | "IdBlood">("Personal");
  const [visitedIdTabs, setVisitedIdTabs] = useState<string[]>(["Personal"]);
  const [visitedCredTabs, setVisitedCredTabs] = useState<string[]>(["Undergrad"]);

  const markTabVisited = (
    setter: React.Dispatch<React.SetStateAction<string[]>>,
    tabId: string
  ) => {
    setter((prev) => (prev.includes(tabId) ? prev : [...prev, tabId]));
  };

  const tabCbRef = useRef(onTabControllerChange);
  useEffect(() => {
    tabCbRef.current = onTabControllerChange;
  }, [onTabControllerChange]);

  useEffect(() => {
    const cb = tabCbRef.current;
    if (!cb) return;

    if (step === 2) {
      const ids: Array<"Personal" | "IdBlood"> = ["Personal", "IdBlood"];
      const activeIdx = Math.max(0, ids.indexOf(activeIdTab));
      const allVisited = ids.every((id) => visitedIdTabs.includes(id));
      const hasNextTab = !allVisited || activeIdx < ids.length - 1;
      cb({
        hasNextTab,
        goToNextTab: () => {
          const nextUnvisited = ids.find(
            (id) => id !== activeIdTab && !visitedIdTabs.includes(id)
          );
          const target =
            nextUnvisited ?? ids[Math.min(ids.length - 1, activeIdx + 1)];
          setActiveIdTab(target);
          markTabVisited(setVisitedIdTabs, target);
        },
      });
      return;
    }

    if (step === 5) {
      const ids: CredTab[] = ["Undergrad", "Postgrad", "Docs"];
      const activeIdx = Math.max(0, ids.indexOf(activeCredTab));
      const allVisited = ids.every((id) => visitedCredTabs.includes(id));
      const hasNextTab = !allVisited || activeIdx < ids.length - 1;
      cb({
        hasNextTab,
        goToNextTab: () => {
          const nextUnvisited = ids.find(
            (id) => id !== activeCredTab && !visitedCredTabs.includes(id)
          );
          const target =
            nextUnvisited ?? ids[Math.min(ids.length - 1, activeIdx + 1)];
          setActiveCredTab(target);
          markTabVisited(setVisitedCredTabs, target);
        },
      });
      return;
    }

    cb(null);
  }, [step, activeIdTab, visitedIdTabs, activeCredTab, visitedCredTabs]);

  // Step 1: Account Basics (First Name, Last Name, Email, Mobile)
  if (step === 1) {
    return (
      <div className="space-y-4">
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
          <div>
            <label htmlFor="teach-firstname" className={LABEL_CLASS}>
              First Name *
            </label>
            <input
              id="teach-firstname"
              type="text"
              required
              autoFocus
              value={form.firstName}
              onChange={(e) => onChange("firstName", e.target.value)}
              placeholder="e.g. Dr. Asif"
              className={INPUT_CLASS}
            />
          </div>

          <div>
            <label htmlFor="teach-lastname" className={LABEL_CLASS}>
              Last Name *
            </label>
            <input
              id="teach-lastname"
              type="text"
              required
              value={form.lastName}
              onChange={(e) => onChange("lastName", e.target.value)}
              placeholder="e.g. Rahman"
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
            <label htmlFor="teach-email" className={LABEL_CLASS}>
              Institutional / Academic Email *
            </label>
            <input
              id="teach-email"
              type="email"
              required
              value={form.email}
              onChange={(e) => onChange("email", e.target.value)}
              placeholder="faculty@unicampus.edu"
              className={INPUT_CLASS}
            />
          </div>
        )}

        <div>
          <label htmlFor="teach-phone" className={LABEL_CLASS}>
            Mobile Number *
          </label>
          <div className="flex items-center gap-2">
            <div className="w-[118px] shrink-0">
              <Select
                id="teach-country-code"
                size="lg"
                variant="surface"
                value={form.countryCode}
                onChange={(v) => onChange("countryCode", v)}
                options={COUNTRY_CODES.map((c) => ({ value: c.value, label: c.label }))}
              />
            </div>
            <input
              id="teach-phone"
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

  // Step 2: Identity & Birthday (Tabbed: Personal | ID & Blood)
  if (step === 2) {
    const personalDone = Boolean(form.dateOfBirth && form.gender);
    const idBloodDone = Boolean(form.nidNumber.trim());

    return (
      <div className="space-y-4">
        <div className="grid grid-cols-2 gap-1.5 p-1 rounded-xl bg-surface-2 border border-line">
          {(
            [
              { id: "Personal" as const, label: "Personal *", done: personalDone },
              { id: "IdBlood" as const, label: "ID & Blood *", done: idBloodDone },
            ] as const
          ).map((tab) => {
            const active = activeIdTab === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => {
                  setActiveIdTab(tab.id);
                  markTabVisited(setVisitedIdTabs, tab.id);
                }}
                className={`relative min-h-[38px] px-2 rounded-lg text-xs font-semibold inline-flex items-center justify-center gap-1.5 transition-colors cursor-pointer focus:outline-none z-10 ${
                  active ? "text-fg" : "text-fg-muted hover:text-fg"
                }`}
              >
                {active && (
                  <motion.div
                    layoutId="reg-teacher-id-tab"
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

        {activeIdTab === "Personal" ? (
          <div className="space-y-4">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
              <div>
                <label htmlFor="teach-dob" className={LABEL_CLASS}>
                  Date of Birth *
                </label>
                <input
                  id="teach-dob"
                  type="date"
                  required
                  value={form.dateOfBirth}
                  onChange={(e) => onChange("dateOfBirth", e.target.value)}
                  className={INPUT_CLASS}
                />
              </div>

              <div>
                <label htmlFor="teach-gender" className={LABEL_CLASS}>
                  Gender *
                </label>
                <Select
                  id="teach-gender"
                  size="lg"
                  variant="surface"
                  value={form.gender}
                  onChange={(v) => onChange("gender", v)}
                  options={GENDERS.map((g) => ({ value: g, label: g }))}
                />
              </div>
            </div>

            <div>
              <label htmlFor="teach-religion" className={LABEL_CLASS}>
                Religion
              </label>
              <Select
                id="teach-religion"
                size="lg"
                variant="surface"
                value={form.religion}
                onChange={(v) => onChange("religion", v)}
                options={RELIGIONS.map((r) => ({ value: r, label: r }))}
              />
            </div>


          </div>
        ) : (
          <div className="space-y-4">
            <div>
              <span className={LABEL_CLASS}>Blood Group</span>
              <div className="grid grid-cols-4 gap-2">
                {BLOOD_GROUPS.map((bg) => (
                  <button
                    key={bg}
                    type="button"
                    onClick={() => onChange("bloodGroup", bg)}
                    className={`min-h-[40px] rounded-xl text-xs font-semibold border transition-colors cursor-pointer ${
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

            <CompactFileUploadRow
              label="Blood Group Medical Proof (Optional)"
              fileName={form.bloodGroupProofName}
              placeholder="Upload lab report or medical proof (PDF/JPG/PNG)"
              onSelect={(file) => {
                onChange("bloodGroupProofName", file.name);
                onFileSelect?.("bloodGroupProofFile", file);
              }}
            />

            <div>
              <label htmlFor="teach-nid" className={LABEL_CLASS}>
                National ID (NID) Number *
              </label>
              <input
                id="teach-nid"
                type="text"
                required
                value={form.nidNumber}
                onChange={(e) => onChange("nidNumber", e.target.value)}
                placeholder="10, 13, or 17 digit NID number"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>

            <CompactFileUploadRow
              label="National ID (NID) Scan"
              fileName={form.teacherNidDocName}
              placeholder="Upload NID Card (PDF/JPG/PNG)"
              onSelect={(file) => {
                onChange("teacherNidDocName", file.name);
                onFileSelect?.("teacherNidFile", file);
              }}
            />
          </div>
        )}
      </div>
    );
  }

  // Step 3: Emergency Contact & Address
  if (step === 3) {
    return (
      <div className="space-y-4">
        <div>
          <label htmlFor="teach-emergency" className={LABEL_CLASS}>
            Emergency Contact Number *
          </label>
          <input
            id="teach-emergency"
            type="tel"
            required
            value={form.emergencyPhone}
            onChange={(e) => onChange("emergencyPhone", e.target.value)}
            placeholder="+880 18XX-XXXXXX"
            className={INPUT_CLASS}
          />
        </div>

        <div>
          <label htmlFor="teach-present-addr" className={LABEL_CLASS}>
            Present Address *
          </label>
          <input
            id="teach-present-addr"
            type="text"
            required
            value={form.presentAddress}
            onChange={(e) => {
              onChange("presentAddress", e.target.value);
              if (sameAddress) onChange("permanentAddress", e.target.value);
            }}
            placeholder="House, Road, Thana, District"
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

        <Collapse open={!sameAddress} suppressStackMargin spacingClassName="pt-2">
          <div>
            <label htmlFor="teach-perm-addr" className={LABEL_CLASS}>
              Permanent Address
            </label>
            <input
              id="teach-perm-addr"
              type="text"
              value={form.permanentAddress}
              onChange={(e) => onChange("permanentAddress", e.target.value)}
              placeholder="Village / Area, Upazila, District"
              className={INPUT_CLASS}
            />
          </div>
        </Collapse>
      </div>
    );
  }

  // Step 4: Teaching Wing / Department & Designation
  if (step === 4) {
    const program = selectedProgram || enabledPrograms[0];
    const terms = resolveProgramTerminology(program);
    const isSchoolOrHsc = isSchoolOrCollegeTier(program?.tier_category);
    const programDepts = filterDepartmentsForProgram(departments, program);
    const activeDept =
      programDepts.find((d) => d.id === form.deptId) || programDepts[0];
    const designationOptions = getDesignationsForTier(program?.tier_category, true);

    return (
      <div className="space-y-4">
        {enabledPrograms.length > 1 ? (
          <div>
            <label htmlFor="teach-program" className={LABEL_CLASS}>
              Teaching Wing / Program *
            </label>
            <Select
              id="teach-program"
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

        <div>
          <label htmlFor="teach-dept" className={LABEL_CLASS}>
            {terms.unitLabel} *
          </label>
          <Select
            id="teach-dept"
            size="lg"
            variant="surface"
            value={activeDept?.id || ""}
            disabled={programDepts.length === 0}
            onChange={(v) => onChange("deptId", v)}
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

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
          <div>
            <label htmlFor="teach-desig" className={LABEL_CLASS}>
              Designation *
            </label>
            <Select
              id="teach-desig"
              size="lg"
              variant="surface"
              value={
                designationOptions.includes(form.designation)
                  ? form.designation
                  : designationOptions[0]
              }
              onChange={(v) => onChange("designation", v)}
              options={designationOptions.map((desig) => ({
                value: desig,
                label: desig,
              }))}
            />
          </div>

          <div>
            <label htmlFor="teach-degree" className={LABEL_CLASS}>
              Highest Degree *
            </label>
            <Select
              id="teach-degree"
              size="lg"
              variant="surface"
              value={form.highestDegree}
              onChange={(v) => onChange("highestDegree", v)}
              options={HIGHEST_DEGREES.map((deg) => ({
                value: deg,
                label: deg,
              }))}
            />
          </div>
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
          <div>
            <label htmlFor="teach-emp" className={LABEL_CLASS}>
              Appointment Type
            </label>
            <Select
              id="teach-emp"
              size="lg"
              variant="surface"
              value={form.employmentType}
              onChange={(v) =>
                onChange(
                  "employmentType",
                  v as TeacherRegistrationForm["employmentType"]
                )
              }
              options={[
                { value: "Full-Time", label: "Full-Time" },
                { value: "Adjunct", label: "Adjunct" },
                { value: "Visiting", label: "Visiting" },
              ]}
            />
          </div>

          <div>
            <label htmlFor="teach-exp" className={LABEL_CLASS}>
              Teaching Experience (Years)
            </label>
            <input
              id="teach-exp"
              type="number"
              min="0"
              max="50"
              value={form.experienceYears}
              onChange={(e) => onChange("experienceYears", e.target.value)}
              className={`${INPUT_CLASS} font-mono`}
            />
          </div>
        </div>

        <div>
          <label htmlFor="teach-spec" className={LABEL_CLASS}>
            {isSchoolOrHsc
              ? "Teaching Subjects / Specialization *"
              : "Primary Specialization / Research Area *"}
          </label>
          <input
            id="teach-spec"
            type="text"
            required
            value={form.specialization}
            onChange={(e) => onChange("specialization", e.target.value)}
            placeholder={
              isSchoolOrHsc
                ? "e.g. Mathematics, Physics, English Literature"
                : "e.g. Machine Learning, Distributed Systems, VLSI"
            }
            className={INPUT_CLASS}
          />
        </div>

        {isSchoolOrHsc ? (
          <div>
            <label htmlFor="teach-ntrca" className={LABEL_CLASS}>
              NTRCA Reg. / MPO Index No. <span className="text-fg-muted font-normal">(Optional)</span>
            </label>
            <input
              id="teach-ntrca"
              type="text"
              value={form.ntrcaOrIndexNo}
              onChange={(e) => onChange("ntrcaOrIndexNo", e.target.value)}
              placeholder="e.g. NTRCA-2019-10482"
              className={`${INPUT_CLASS} font-mono`}
            />
          </div>
        ) : (
          <div>
            <label htmlFor="teach-scholar" className={LABEL_CLASS}>
              Google Scholar / ORCID URL <span className="text-fg-muted font-normal">(Optional)</span>
            </label>
            <input
              id="teach-scholar"
              type="url"
              value={form.researchProfileUrl}
              onChange={(e) => onChange("researchProfileUrl", e.target.value)}
              placeholder="https://scholar.google.com/..."
              className={INPUT_CLASS}
            />
          </div>
        )}
      </div>
    );
  }

  // Step 5: Academic Degrees & CV (Tabbed: Undergrad | Postgrad | Docs)
  const ugDone = Boolean(
    form.undergradDegree.trim() &&
      form.undergradUniversity.trim() &&
      form.undergradYear.trim() &&
      form.undergradCgpa.trim()
  );
  const pgDone = Boolean(
    form.postgradDegree.trim() && form.postgradUniversity.trim()
  );
  const docsDone = Boolean(form.cvFilename && form.certificateFilename);

  return (
    <div className="space-y-4">
      <div className="grid grid-cols-3 gap-1.5 p-1 rounded-xl bg-surface-2 border border-line">
        {(
          [
            { id: "Undergrad" as const, label: "Undergrad *", done: ugDone },
            { id: "Postgrad" as const, label: "Postgrad", done: pgDone },
            { id: "Docs" as const, label: "CV / Docs *", done: docsDone },
          ] as const
        ).map((tab) => {
          const active = activeCredTab === tab.id;
          return (
            <button
              key={tab.id}
              type="button"
                onClick={() => {
                  setActiveCredTab(tab.id);
                  markTabVisited(setVisitedCredTabs, tab.id);
                }}
              className={`relative min-h-[38px] px-2 rounded-lg text-xs font-semibold inline-flex items-center justify-center gap-1.5 transition-colors cursor-pointer focus:outline-none z-10 ${
                active ? "text-fg" : "text-fg-muted hover:text-fg"
              }`}
            >
              {active && (
                <motion.div
                  layoutId="reg-teacher-cred-tab"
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

      {activeCredTab === "Undergrad" && (
        <div className="space-y-3.5">
          <div>
            <label htmlFor="ug-deg" className={LABEL_CLASS}>
              Undergraduate Degree *
            </label>
            <input
              id="ug-deg"
              type="text"
              value={form.undergradDegree}
              onChange={(e) => onChange("undergradDegree", e.target.value)}
              placeholder="e.g. B.Sc. in Computer Science & Engineering"
              className={INPUT_CLASS}
            />
          </div>
          <div>
            <label htmlFor="ug-uni" className={LABEL_CLASS}>
              University *
            </label>
            <input
              id="ug-uni"
              type="text"
              value={form.undergradUniversity}
              onChange={(e) => onChange("undergradUniversity", e.target.value)}
              placeholder="e.g. BUET / University of Dhaka"
              className={INPUT_CLASS}
            />
          </div>
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label htmlFor="ug-year" className={LABEL_CLASS}>
                Passing Year *
              </label>
              <input
                id="ug-year"
                type="text"
                value={form.undergradYear}
                onChange={(e) => onChange("undergradYear", e.target.value)}
                placeholder="2018"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
            <div>
              <label htmlFor="ug-cgpa" className={LABEL_CLASS}>
                CGPA (Out of 4.00) *
              </label>
              <input
                id="ug-cgpa"
                type="text"
                value={form.undergradCgpa}
                onChange={(e) => onChange("undergradCgpa", e.target.value)}
                placeholder="3.85"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
          </div>
        </div>
      )}

      {activeCredTab === "Postgrad" && (
        <div className="space-y-3.5">
          <p className="text-xs text-fg-muted">
            Optional: add your M.Sc. / M.A. / M.Ed. / Ph.D. details if completed or ongoing.
          </p>
          <div>
            <label htmlFor="pg-deg" className={LABEL_CLASS}>
              Postgraduate Degree
            </label>
            <input
              id="pg-deg"
              type="text"
              value={form.postgradDegree}
              onChange={(e) => onChange("postgradDegree", e.target.value)}
              placeholder="e.g. M.Sc. in Artificial Intelligence"
              className={INPUT_CLASS}
            />
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="sm:col-span-2">
              <label htmlFor="pg-uni" className={LABEL_CLASS}>
                University
              </label>
              <input
                id="pg-uni"
                type="text"
                value={form.postgradUniversity}
                onChange={(e) => onChange("postgradUniversity", e.target.value)}
                placeholder="e.g. BUET / University of Dhaka"
                className={INPUT_CLASS}
              />
            </div>
            <div>
              <label htmlFor="pg-year" className={LABEL_CLASS}>
                Year
              </label>
              <input
                id="pg-year"
                type="text"
                value={form.postgradYear}
                onChange={(e) => onChange("postgradYear", e.target.value)}
                placeholder="2021"
                className={`${INPUT_CLASS} font-mono`}
              />
            </div>
          </div>
          <div>
            <label htmlFor="pg-cgpa" className={LABEL_CLASS}>
              Postgraduate CGPA <span className="text-fg-muted font-normal">(Optional)</span>
            </label>
            <input
              id="pg-cgpa"
              type="text"
              value={form.postgradCgpa}
              onChange={(e) => onChange("postgradCgpa", e.target.value)}
              placeholder="3.90"
              className={`${INPUT_CLASS} font-mono`}
            />
          </div>
        </div>
      )}

      {activeCredTab === "Docs" && (
        <div className="space-y-3">
          <CompactFileUploadRow
            label="Academic CV / Resume"
            required
            fileName={form.cvFilename}
            placeholder="Upload Academic CV / Resume (PDF/JPG/PNG)"
            accept=".pdf,image/jpeg,image/png"
            onSelect={(file) => {
              onChange("cvFilename", file.name);
              onFileSelect?.("cvFile", file);
            }}
          />

          <CompactFileUploadRow
            label="Highest Degree Certificate / Transcript"
            required
            fileName={form.certificateFilename}
            placeholder="Upload Degree Certificate (PDF/JPG)"
            onSelect={(file) => {
              onChange("certificateFilename", file.name);
              onFileSelect?.("certificateFile", file);
            }}
          />

          {isSchoolOrCollegeTier(selectedProgram?.tier_category) ? (
            <CompactFileUploadRow
              label="B.Ed. / M.Ed. Certificate (Optional)"
              fileName={form.bedMedDocName}
              placeholder="Upload B.Ed. / M.Ed. (PDF/JPG)"
              onSelect={(file) => {
                onChange("bedMedDocName", file.name);
                onFileSelect?.("bedMedFile", file);
              }}
            />
          ) : (
            <CompactFileUploadRow
              label="Experience / Appointment Letter (Optional)"
              fileName={form.experienceLetterDocName}
              placeholder="Upload Experience Letter (PDF/JPG)"
              onSelect={(file) => {
                onChange("experienceLetterDocName", file.name);
                onFileSelect?.("experienceLetterFile", file);
              }}
            />
          )}
        </div>
      )}
    </div>
  );
}
