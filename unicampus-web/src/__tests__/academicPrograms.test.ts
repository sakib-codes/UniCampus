import { describe, expect, it } from "vitest";
import {
  BANGLADESH_PROGRAM_SEED_TEMPLATES,
  BUILT_IN_ACADEMIC_PROGRAMS,
  INSTITUTION_PRESETS,
  getAllowedBillingModels,
  getAllowedGradingScales,
  getAllowedPriorExams,
  getAllowedTermTypes,
  getTermSequencePresets,
  getTermTypeLabel,
  isSchoolOrHscTier,
  resolveEffectiveAdvisingState,
  resolveEffectiveBillingModel,
  resolveEffectiveGradingScale,
  supportsBoardExamLabel,
  validateTermLabels,
  type AcademicProgram,
} from "@/lib/academicPrograms";
import type { Department, Subject } from "@/types/admin";

function makeProgram(overrides: Partial<AcademicProgram> = {}): AcademicProgram {
  return {
    ...BUILT_IN_ACADEMIC_PROGRAMS[3], // undergraduate
    ...overrides,
  };
}

function makeDepartment(overrides: Partial<Department> = {}): Department {
  return {
    id: "dept-1",
    name: "Computer Science & Engineering",
    code: "CSE",
    head_teacher_id: null,
    credit_mode: "inherit",
    billing_model: "inherit",
    ...overrides,
  };
}

function makeSubject(code: string, credit_mode?: "closed" | "open"): Pick<Subject, "code" | "credit_mode"> {
  return { code, credit_mode };
}

describe("academicPrograms", () => {
  describe("built-in catalog integrity", () => {
    it("exposes 5 built-in tiers and 6 valid institution presets", () => {
      expect(BUILT_IN_ACADEMIC_PROGRAMS).toHaveLength(5);
      const slugs = new Set(BUILT_IN_ACADEMIC_PROGRAMS.map((p) => p.slug));
      expect(slugs).toEqual(
        new Set(["primary", "secondary_ssc", "hsc", "undergraduate", "postgraduate"])
      );

      const presets = Object.values(INSTITUTION_PRESETS);
      expect(presets).toHaveLength(6);
      for (const preset of presets) {
        expect(preset.enabledProgramSlugs.length).toBeGreaterThan(0);
        for (const slug of preset.enabledProgramSlugs) {
          expect(slugs.has(slug)).toBe(true);
        }
      }

      for (const [key, template] of Object.entries(BANGLADESH_PROGRAM_SEED_TEMPLATES)) {
        expect(template.programSlug).toBe(key);
        expect(slugs.has(template.programSlug)).toBe(true);
        expect(template.units.length).toBeGreaterThan(0);
      }

      for (const slug of ["primary", "secondary_ssc", "hsc"] as const) {
        const seed = BANGLADESH_PROGRAM_SEED_TEMPLATES[slug];
        for (const unit of seed.units) {
          for (const subject of unit.subjects) {
            expect(subject.credit).toBe(0);
          }
        }
      }
    });
  });

  describe("resolveEffectiveGradingScale", () => {
    it("defaults to cgpa_4 and honors explicit program scale", () => {
      expect(resolveEffectiveGradingScale(null)).toBe("cgpa_4");
      expect(resolveEffectiveGradingScale(undefined)).toBe("cgpa_4");
      expect(resolveEffectiveGradingScale(makeProgram({ grading_scale: "gpa_5" }))).toBe("gpa_5");
      expect(resolveEffectiveGradingScale(makeProgram({ grading_scale: "cgpa_4" }))).toBe("cgpa_4");
    });
  });

  describe("resolveEffectiveBillingModel", () => {
    it("falls back to program billing model when department inherits or is absent", () => {
      const monthlyProg = makeProgram({ billing_model: "monthly" });
      expect(resolveEffectiveBillingModel(monthlyProg, null)).toBe("monthly");
      expect(
        resolveEffectiveBillingModel(monthlyProg, makeDepartment({ billing_model: "inherit" }))
      ).toBe("monthly");
      expect(resolveEffectiveBillingModel(null, null)).toBe("fixed_term");
    });

    it("prefers explicit non-inherit department billing model override", () => {
      const prog = makeProgram({ billing_model: "per_credit" });
      const dept = makeDepartment({ billing_model: "monthly" });
      expect(resolveEffectiveBillingModel(prog, dept)).toBe("monthly");
    });
  });

  describe("resolveEffectiveAdvisingState", () => {
    it("allows full advising when effective baseMode is open", () => {
      const prog = makeProgram({
        default_credit_mode: "open",
        min_credits: 6,
        max_credits: 15,
        honor_max_credits: 18,
      });
      const subjects = [
        makeSubject("CSE-6101", "closed"),
        makeSubject("CSE-6102", "open"),
      ];

      const state = resolveEffectiveAdvisingState(prog, makeDepartment(), subjects);
      expect(state).toEqual({
        effectiveMode: "open",
        advisingEnabled: true,
        lockedCourseCodes: [],
        advisableCourseCodes: ["CSE-6101", "CSE-6102"],
        minCredits: 6,
        maxCredits: 15,
        honorMaxCredits: 18,
      });
    });

    it("locks all subjects when closed baseMode has zero open subjects", () => {
      const prog = makeProgram({
        default_credit_mode: "closed",
        min_credits: 0,
        max_credits: 0,
        honor_max_credits: 0,
      });
      const subjects = [
        makeSubject("SSC-101", "closed"),
        makeSubject("SSC-107"),
      ];

      const state = resolveEffectiveAdvisingState(prog, makeDepartment(), subjects);
      expect(state).toEqual({
        effectiveMode: "closed",
        advisingEnabled: false,
        lockedCourseCodes: ["SSC-101", "SSC-107"],
        advisableCourseCodes: [],
        minCredits: 0,
        maxCredits: 0,
        honorMaxCredits: 0,
      });
    });

    it("auto-promotes closed unit to hybrid with default credit caps when an open subject exists", () => {
      const prog = makeProgram({
        default_credit_mode: "closed",
        min_credits: 0,
        max_credits: 0,
        honor_max_credits: 0,
      });
      const subjects = [
        makeSubject("CSE-101", "closed"),
        makeSubject("CSE-102", "open"),
      ];

      const state = resolveEffectiveAdvisingState(prog, makeDepartment(), subjects);
      expect(state).toEqual({
        effectiveMode: "hybrid",
        advisingEnabled: true,
        lockedCourseCodes: ["CSE-101"],
        advisableCourseCodes: ["CSE-102"],
        minCredits: 9,
        maxCredits: 18,
        honorMaxCredits: 21,
      });
    });

    it("collapses hybrid unit to closed when term has subjects and none are open", () => {
      const prog = makeProgram({ default_credit_mode: "hybrid" });
      const subjects = [
        makeSubject("CSE-201", "closed"),
        makeSubject("CSE-202", "closed"),
      ];

      const state = resolveEffectiveAdvisingState(prog, makeDepartment(), subjects);
      expect(state.effectiveMode).toBe("closed");
      expect(state.advisingEnabled).toBe(false);
      expect(state.lockedCourseCodes).toEqual(["CSE-201", "CSE-202"]);
      expect(state.advisableCourseCodes).toEqual([]);
    });

    it("preserves hybrid mode when hybrid unit has mixed subjects or empty term list", () => {
      const prog = makeProgram({
        default_credit_mode: "hybrid",
        min_credits: 9,
        max_credits: 18,
        honor_max_credits: 21,
      });

      const emptyState = resolveEffectiveAdvisingState(prog, makeDepartment(), []);
      expect(emptyState.effectiveMode).toBe("hybrid");
      expect(emptyState.advisingEnabled).toBe(true);

      const mixedState = resolveEffectiveAdvisingState(prog, makeDepartment(), [
        makeSubject("CSE-301", "closed"),
        makeSubject("CSE-302", "open"),
      ]);
      expect(mixedState.effectiveMode).toBe("hybrid");
      expect(mixedState.advisingEnabled).toBe(true);
      expect(mixedState.lockedCourseCodes).toEqual(["CSE-301"]);
      expect(mixedState.advisableCourseCodes).toEqual(["CSE-302"]);
    });

    it("applies department credit_mode and credit cap overrides over program defaults", () => {
      const prog = makeProgram({
        default_credit_mode: "closed",
        min_credits: 9,
        max_credits: 18,
        honor_max_credits: 21,
      });
      const dept = makeDepartment({
        credit_mode: "open",
        min_credits: 12,
        max_credits: 20,
      });
      const state = resolveEffectiveAdvisingState(prog, dept, [makeSubject("CSE-401", "closed")]);
      expect(state.effectiveMode).toBe("open");
      expect(state.advisingEnabled).toBe(true);
      expect(state.minCredits).toBe(12);
      expect(state.maxCredits).toBe(20);
      expect(state.honorMaxCredits).toBe(21);
    });

    it("returns minCredits: 0 and maxCredits: 0 when effective advising is closed", () => {
      const prog = makeProgram({
        default_credit_mode: "closed",
        min_credits: 9,
        max_credits: 18,
        honor_max_credits: 21,
      });
      const state = resolveEffectiveAdvisingState(prog, makeDepartment(), [
        makeSubject("BAN-101", "closed"),
      ]);
      expect(state.effectiveMode).toBe("closed");
      expect(state.advisingEnabled).toBe(false);
      expect(state.minCredits).toBe(0);
      expect(state.maxCredits).toBe(0);
      expect(state.honorMaxCredits).toBe(0);
    });
  });

  describe("tier policy helpers & term validation", () => {
    it("identifies non-credit NCTB tiers and restricts their allowed options", () => {
      expect(isSchoolOrHscTier("primary")).toBe(true);
      expect(isSchoolOrHscTier("secondary")).toBe(true);
      expect(isSchoolOrHscTier("higher_secondary")).toBe(true);
      expect(isSchoolOrHscTier("undergraduate")).toBe(false);
      expect(isSchoolOrHscTier("postgraduate")).toBe(false);
      expect(isSchoolOrHscTier("custom")).toBe(false);

      expect(getAllowedGradingScales("higher_secondary")).toEqual(["gpa_5"]);
      expect(getAllowedGradingScales("undergraduate")).toEqual(["cgpa_4", "gpa_5"]);

      expect(getAllowedBillingModels("higher_secondary")).toEqual(["monthly", "fixed_term"]);
      expect(getAllowedBillingModels("undergraduate")).toEqual([
        "fixed_term",
        "per_credit",
        "monthly",
      ]);

      expect(getAllowedTermTypes("primary")).toEqual(["class"]);
      expect(getAllowedTermTypes("secondary")).toEqual(["class"]);
      expect(getAllowedTermTypes("higher_secondary")).toEqual(["year"]);
      expect(getAllowedTermTypes("undergraduate")).toEqual(["semester", "year"]);
      expect(getAllowedTermTypes("custom")).toEqual(["semester", "year", "class"]);

      expect(getAllowedPriorExams("primary")).toEqual([]);
      expect(getAllowedPriorExams("secondary")).toEqual([]);
      expect(getAllowedPriorExams("higher_secondary")).toEqual(["SSC"]);
      expect(getAllowedPriorExams("undergraduate")).toEqual(["SSC", "HSC"]);
      expect(getAllowedPriorExams("postgraduate")).toEqual(["SSC", "HSC", "UNDERGRAD"]);

      expect(supportsBoardExamLabel("higher_secondary")).toBe(true);
      expect(supportsBoardExamLabel("undergraduate")).toBe(false);
      expect(supportsBoardExamLabel("postgraduate")).toBe(false);
      expect(supportsBoardExamLabel("custom")).toBe(true);
    });

    it("validates term labels for non-empty unique entries", () => {
      expect(validateTermLabels(" , , ")).toEqual({
        terms: [],
        error: "Enter at least one academic term label.",
      });

      expect(validateTermLabels("HSC 1st Year, hsc 1st year")).toEqual({
        terms: ["HSC 1st Year", "hsc 1st year"],
        error: "Term labels must be unique (duplicate term detected).",
      });

      expect(validateTermLabels("HSC 1st Year, HSC 2nd Year")).toEqual({
        terms: ["HSC 1st Year", "HSC 2nd Year"],
        error: null,
      });
    });

    it("provides tier-aware term type labels and BD term sequence presets", () => {
      expect(getTermTypeLabel("year", "undergraduate")).not.toContain("HSC");
      expect(getTermTypeLabel("year", "postgraduate")).not.toContain("HSC");
      expect(getTermTypeLabel("year", "higher_secondary")).toContain("HSC");
      expect(getTermTypeLabel("semester", "undergraduate")).toContain("8");
      expect(getTermTypeLabel("semester", "undergraduate")).toContain("12");
      expect(getTermTypeLabel("semester", "postgraduate")).toContain("2 – 6");

      const ugSem = getTermSequencePresets("undergraduate", "semester");
      expect(ugSem.map((p) => p.terms.length)).toEqual([8, 12, 10]);
      expect(ugSem[0].terms[0]).toBe("1st Semester");
      expect(ugSem[1].terms[11]).toBe("12th Semester");

      const ugYear = getTermSequencePresets("undergraduate", "year");
      expect(ugYear[0].terms).toEqual(["1st Year", "2nd Year", "3rd Year", "4th Year"]);

      const pgSem = getTermSequencePresets("postgraduate", "semester");
      expect(pgSem.map((p) => p.terms.length)).toEqual([2, 3, 4, 6]);
    });
  });
});
