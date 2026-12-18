import { describe, expect, it } from "vitest";
import {
  INITIAL_STUDENT_FORM,
  INITIAL_TEACHER_FORM,
  resolveHydratedDeptSelection,
  validateBdPhone,
  validateCgpa4,
  validateGpa5,
  validateNidOrBirthCert,
} from "@/components/register/registerConstants";

describe("registerConstants & department hydration (F9)", () => {
  it("initializes student and teacher forms without hardcoded dept-cse or CSE degree defaults", () => {
    expect(INITIAL_STUDENT_FORM.deptId).toBe("");
    expect(INITIAL_STUDENT_FORM.programName).toBe("");
    expect(INITIAL_TEACHER_FORM.deptId).toBe("");
    expect(INITIAL_TEACHER_FORM.undergradDegree).toBe("");
  });

  it("resolves two-phase department hydration race without losing user selection", () => {
    // Phase t=0: departments not loaded yet
    const phase0 = resolveHydratedDeptSelection({
      matchingDepartments: [],
      currentDeptId: "",
      currentProgramName: "",
      programName: "Undergraduate",
      programTier: "undergraduate",
      isSchoolOrCollege: false,
    });
    expect(phase0.deptId).toBe("");

    // Phase t=1: departments hydrate with [BBA, EEE] while programId was already set
    const depts = [
      { id: "dept-bba", code: "BBA", name: "Business Administration" },
      { id: "dept-eee", code: "EEE", name: "Electrical & Electronic Engineering" },
    ];
    const phase1 = resolveHydratedDeptSelection({
      matchingDepartments: depts,
      currentDeptId: phase0.deptId,
      currentProgramName: phase0.programName,
      programName: "Undergraduate",
      programTier: "undergraduate",
      isSchoolOrCollege: false,
    });
    expect(phase1.deptId).toBe("dept-bba");
    expect(phase1.programName).toBe("BBA (Bachelor of Business Administration)");

    // Subsequent update when user already chose EEE: must preserve EEE
    const preserved = resolveHydratedDeptSelection({
      matchingDepartments: depts,
      currentDeptId: "dept-eee",
      currentProgramName: "B.Sc. in Electrical & Electronic Engineering",
      programName: "Undergraduate",
      programTier: "undergraduate",
      isSchoolOrCollege: false,
    });
    expect(preserved.deptId).toBe("dept-eee");
    expect(preserved.programName).toBe("B.Sc. in Electrical & Electronic Engineering");

    // Switching to another program where previous deptId is absent: resets to first matching dept
    const switchedProgram = resolveHydratedDeptSelection({
      matchingDepartments: [{ id: "dept-hsc-sci", code: "HSC-SCI", name: "HSC Science" }],
      currentDeptId: "dept-eee",
      currentProgramName: "B.Sc. in Electrical & Electronic Engineering",
      programName: "Higher Secondary (HSC)",
      programTier: "higher_secondary",
      isSchoolOrCollege: true,
    });
    expect(switchedProgram.deptId).toBe("dept-hsc-sci");
    expect(switchedProgram.programName).toBe("Higher Secondary (HSC)");
  });

  it("recomputes degree track when switching program tier on a shared department while preserving valid same-tier selections", () => {
    const sharedDepts = [
      { id: "dept-bba", code: "BBA", name: "Business Administration" },
      { id: "dept-cse", code: "CSE", name: "Computer Science & Engineering" },
    ];

    // Switching Undergraduate -> Postgraduate on shared dept-bba must replace BBA with MBA (Regular)
    const switchedToPostgrad = resolveHydratedDeptSelection({
      matchingDepartments: sharedDepts,
      currentDeptId: "dept-bba",
      currentProgramName: "BBA (Bachelor of Business Administration)",
      programName: "Postgraduate",
      programTier: "postgraduate",
      isSchoolOrCollege: false,
    });
    expect(switchedToPostgrad.deptId).toBe("dept-bba");
    expect(switchedToPostgrad.programName).toBe("MBA (Regular)");

    // Re-hydrating within the same tier preserves a valid non-first degree track
    const preservedSameTier = resolveHydratedDeptSelection({
      matchingDepartments: sharedDepts,
      currentDeptId: "dept-cse",
      currentProgramName: "B.Sc. in Software Engineering",
      programName: "Undergraduate",
      programTier: "undergraduate",
      isSchoolOrCollege: false,
    });
    expect(preservedSameTier.deptId).toBe("dept-cse");
    expect(preservedSameTier.programName).toBe("B.Sc. in Software Engineering");
  });

  it("validates BD phone numbers, NID/Birth Cert lengths, and GPA/CGPA ranges", () => {
    expect(validateBdPhone("01712345678")).toBe(true);
    expect(validateBdPhone("+880 1812-345678")).toBe(true);
    expect(validateBdPhone("01112345678")).toBe(false);
    expect(validateBdPhone("12345")).toBe(false);

    expect(validateNidOrBirthCert("1234567890", "NID")).toBe(true);
    expect(validateNidOrBirthCert("1234567890123", "NID")).toBe(true);
    expect(validateNidOrBirthCert("12345678901234567", "NID")).toBe(true);
    expect(validateNidOrBirthCert("12345", "NID")).toBe(false);
    expect(validateNidOrBirthCert("12345678901234567", "Birth Certificate")).toBe(true);
    expect(validateNidOrBirthCert("1234567890", "Birth Certificate")).toBe(false);

    expect(validateGpa5("5.00")).toBe(true);
    expect(validateGpa5("4.75")).toBe(true);
    expect(validateGpa5("5.50")).toBe(false);
    expect(validateCgpa4("3.85")).toBe(true);
    expect(validateCgpa4("4.20")).toBe(false);
  });
});
