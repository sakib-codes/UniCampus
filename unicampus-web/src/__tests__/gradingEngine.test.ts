import { describe, expect, it } from "vitest";
import {
  BD_BOARD_GPA_5_LEGEND,
  BD_SCHOOL_ASSESSMENT_SCHEMA,
  UGC_CGPA_4_LEGEND,
  UGC_UNIVERSITY_ASSESSMENT_SCHEMA,
  calculateBdCombinedGpa,
  calculateGradeByScale,
  evaluateBdSubjectPass,
  formatGpaForScale,
  getAssessmentSchema,
  getGradeScaleLegend,
  getMaxGpaForScale,
  rankTabulationStudents,
  resolveReligionSubjectTitle,
  type BdSubjectScoreEntry,
} from "@/lib/gradingEngine";
import { calculateGrade as calculateTeacherGrade } from "@/components/teacher/grades/gradesData";
import { calculateGrade as calculateCanonicalGrade } from "@/lib/canonicalCampus";

describe("gradingEngine", () => {
  describe("scale metadata helpers", () => {
    it("returns max GPA, legend, and assessment schema per scale", () => {
      expect(getMaxGpaForScale("gpa_5")).toBe(5.0);
      expect(getMaxGpaForScale("cgpa_4")).toBe(4.0);

      expect(getGradeScaleLegend("gpa_5")).toBe(BD_BOARD_GPA_5_LEGEND);
      expect(getGradeScaleLegend("cgpa_4")).toBe(UGC_CGPA_4_LEGEND);

      const bdSchema = getAssessmentSchema("gpa_5");
      const ugcSchema = getAssessmentSchema("cgpa_4");
      expect(bdSchema).toBe(BD_SCHOOL_ASSESSMENT_SCHEMA);
      expect(ugcSchema).toBe(UGC_UNIVERSITY_ASSESSMENT_SCHEMA);
      expect(bdSchema.reduce((s, c) => s + c.maxMarks, 0)).toBe(100);
      expect(ugcSchema.reduce((s, c) => s + c.maxMarks, 0)).toBe(100);
    });
  });

  describe("calculateGradeByScale", () => {
    it("evaluates UGC 4.00 CGPA scale boundaries accurately", () => {
      expect(calculateGradeByScale(80, "cgpa_4")).toMatchObject({
        letterGrade: "A+",
        gpa: 4.0,
        maxGpa: 4.0,
        isPass: true,
      });
      expect(calculateGradeByScale(79, "cgpa_4")).toMatchObject({
        letterGrade: "A",
        gpa: 3.75,
        isPass: true,
      });
      expect(calculateGradeByScale(75, "cgpa_4")).toMatchObject({
        letterGrade: "A",
        gpa: 3.75,
      });
      expect(calculateGradeByScale(74, "cgpa_4")).toMatchObject({
        letterGrade: "A-",
        gpa: 3.5,
      });
      expect(calculateGradeByScale(40, "cgpa_4")).toMatchObject({
        letterGrade: "D",
        gpa: 2.0,
        isPass: true,
      });
      expect(calculateGradeByScale(39, "cgpa_4")).toMatchObject({
        letterGrade: "F",
        gpa: 0.0,
        isPass: false,
      });
      expect(calculateTeacherGrade(75, "cgpa_4")).toEqual({
        gpa: 3.75,
        letter: "A",
      });
      expect(calculateTeacherGrade(80, "cgpa_4")).toEqual({
        gpa: 4.0,
        letter: "A+",
      });
      expect(calculateCanonicalGrade(75)).toEqual({
        letterGrade: "A",
        gpa: 3.75,
      });
    });

    it("evaluates Bangladesh Board 5.00 GPA scale boundaries accurately", () => {
      expect(calculateGradeByScale(80, "gpa_5")).toMatchObject({
        letterGrade: "A+",
        gpa: 5.0,
        maxGpa: 5.0,
        isPass: true,
      });
      expect(calculateGradeByScale(79, "gpa_5")).toMatchObject({
        letterGrade: "A",
        gpa: 4.0,
        isPass: true,
      });
      expect(calculateGradeByScale(33, "gpa_5")).toMatchObject({
        letterGrade: "D",
        gpa: 1.0,
        isPass: true,
      });
      expect(calculateGradeByScale(32, "gpa_5")).toMatchObject({
        letterGrade: "F",
        gpa: 0.0,
        isPass: false,
      });
    });

    it("clamps out-of-range marks and handles non-finite inputs", () => {
      expect(calculateGradeByScale(150)).toMatchObject({
        letterGrade: "A+",
        gpa: 4.0,
        scale: "cgpa_4",
      });
      expect(calculateGradeByScale(-25, "gpa_5")).toMatchObject({
        letterGrade: "F",
        gpa: 0.0,
        isPass: false,
      });
      expect(calculateGradeByScale(Number.NaN, "gpa_5")).toMatchObject({
        letterGrade: "F",
        gpa: 0.0,
        isPass: false,
      });
      expect(calculateGradeByScale(Number.POSITIVE_INFINITY, "cgpa_4")).toMatchObject({
        letterGrade: "F",
        gpa: 0.0,
        isPass: false,
      });
    });
  });

  describe("formatGpaForScale", () => {
    it("clamps GPA within [0, maxGpa] and formats to 2 decimal places", () => {
      expect(formatGpaForScale(3.756, "cgpa_4")).toBe("3.76 / 4.00");
      expect(formatGpaForScale(4.5, "cgpa_4")).toBe("4.00 / 4.00");
      expect(formatGpaForScale(-1.2, "gpa_5")).toBe("0.00 / 5.00");
      expect(formatGpaForScale(Number.NaN, "gpa_5")).toBe("0.00 / 5.00");
      expect(formatGpaForScale(5, "gpa_5")).toBe("5.00 / 5.00");
    });
  });

  describe("evaluateBdSubjectPass", () => {
    it("allows total-only passing when enforceSeparatePass is false", () => {
      const res = evaluateBdSubjectPass({
        cq: 45,
        mcq: 5,
        practical: 5,
        enforceSeparatePass: false,
      });
      expect(res.total).toBe(55);
      expect(res.passedAllComponents).toBe(true);
      expect(res.letterGrade).toBe("B");
      expect(res.gpa).toBe(3.0);
    });

    it("enforces separate 33% ceiling pass checks on CQ, MCQ, and Practical", () => {
      const mcqFail = evaluateBdSubjectPass({
        cq: 45,
        mcq: 9, // Math.ceil(30 * 0.33) = 10
        practical: 10,
        enforceSeparatePass: true,
      });
      expect(mcqFail.total).toBe(64);
      expect(mcqFail.cqPassed).toBe(true);
      expect(mcqFail.mcqPassed).toBe(false);
      expect(mcqFail.practicalPassed).toBe(true);
      expect(mcqFail.passedAllComponents).toBe(false);
      expect(mcqFail.letterGrade).toBe("F");
      expect(mcqFail.gpa).toBe(0);

      const cqFail = evaluateBdSubjectPass({
        cq: 16, // Math.ceil(50 * 0.33) = 17
        mcq: 25,
        practical: 10,
        enforceSeparatePass: true,
      });
      expect(cqFail.cqPassed).toBe(false);
      expect(cqFail.passedAllComponents).toBe(false);
      expect(cqFail.letterGrade).toBe("F");

      const practicalFail = evaluateBdSubjectPass({
        cq: 30,
        mcq: 20,
        practical: 3, // Math.ceil(10 * 0.33) = 4
        enforceSeparatePass: true,
      });
      expect(practicalFail.practicalPassed).toBe(false);
      expect(practicalFail.passedAllComponents).toBe(false);
      expect(practicalFail.letterGrade).toBe("F");
    });

    it("passes exact component ceiling thresholds and supports zero practicalMax", () => {
      const exactBoundary = evaluateBdSubjectPass({
        cq: 17,
        mcq: 10,
        practical: 4,
        classTest: 2,
        enforceSeparatePass: true,
      });
      expect(exactBoundary.total).toBe(33);
      expect(exactBoundary.passedAllComponents).toBe(true);
      expect(exactBoundary.letterGrade).toBe("D");
      expect(exactBoundary.gpa).toBe(1.0);

      const theoryOnly = evaluateBdSubjectPass({
        cq: 24,
        mcq: 10,
        cqMax: 70,
        mcqMax: 30,
        practicalMax: 0,
        enforceSeparatePass: true,
      });
      expect(theoryOnly.practicalPassed).toBe(true);
      expect(theoryOnly.passedAllComponents).toBe(true);
      expect(theoryOnly.letterGrade).toBe("D");
    });

    it("sanitizes non-finite NaN and Infinity component marks safely", () => {
      const sanitized = evaluateBdSubjectPass({
        cq: Number.NaN,
        mcq: Number.POSITIVE_INFINITY,
        practical: -Infinity,
        classTest: Number.NaN,
        cqMax: Number.NaN,
        mcqMax: 30,
        practicalMax: 0,
        enforceSeparatePass: true,
      });
      expect(Number.isFinite(sanitized.total)).toBe(true);
      expect(sanitized.total).toBe(0);
      expect(sanitized.letterGrade).toBe("F");
      expect(sanitized.gpa).toBe(0);
    });

    it("clamps negative inputs to 0 and total marks at 100", () => {
      const res = evaluateBdSubjectPass({
        cq: 65,
        mcq: 30,
        practical: 10,
        classTest: 10,
        enforceSeparatePass: true,
      });
      expect(res.total).toBe(100);
      expect(res.letterGrade).toBe("A+");
      expect(res.gpa).toBe(5.0);
    });
  });

  describe("calculateBdCombinedGpa", () => {
    const makeSubject = (
      code: string,
      gpa: number,
      letterGrade: string,
      totalMarks: number,
      opts: Partial<BdSubjectScoreEntry> = {}
    ): BdSubjectScoreEntry => ({
      courseCode: code,
      courseTitle: code,
      totalMarks,
      gpa,
      letterGrade,
      ...opts,
    });

    it("fails when compulsory subjects are missing", () => {
      const res = calculateBdCombinedGpa([
        makeSubject("SSC-126", 5.0, "A+", 90, { isOptionalSubject: true }),
      ]);
      expect(res.isPass).toBe(false);
      expect(res.finalGpa).toBe(0);
      expect(res.letterGrade).toBe("F");
      expect(res.compulsoryCount).toBe(0);
      expect(res.optionalSubjectCode).toBe("SSC-126");
    });

    it("fails overall with 0.00 when any compulsory subject fails or fails components", () => {
      const res = calculateBdCombinedGpa([
        makeSubject("SSC-101", 5.0, "A+", 85),
        makeSubject("SSC-107", 0.0, "F", 28),
        makeSubject("SSC-109", 4.0, "A", 72, { passedComponents: false }),
        makeSubject("SSC-126", 5.0, "A+", 90, { isOptionalSubject: true }),
      ]);
      expect(res.isPass).toBe(false);
      expect(res.finalGpa).toBe(0);
      expect(res.letterGrade).toBe("F");
      expect(res.failedCompulsoryCount).toBe(2);
    });

    it("applies 4th optional subject bonus (gp - 2.00) without increasing divisor", () => {
      const res = calculateBdCombinedGpa([
        makeSubject("S1", 4.0, "A", 74),
        makeSubject("S2", 4.0, "A", 75),
        makeSubject("S3", 4.0, "A", 72),
        makeSubject("S4", 4.0, "A", 71),
        makeSubject("S5", 4.0, "A", 70),
        makeSubject("OPT", 5.0, "A+", 88, { isOptionalSubject: true }),
      ]);
      expect(res.isPass).toBe(true);
      expect(res.gpaWithoutOptional).toBe(4.0);
      expect(res.optionalBonusPoints).toBe(3.0);
      expect(res.finalGpa).toBe(4.6);
      expect(res.letterGrade).toBe("A");
    });

    it("does not fail student when 4th optional subject fails or scores <= 2.00", () => {
      const optionalFail = calculateBdCombinedGpa([
        makeSubject("S1", 4.0, "A", 75),
        makeSubject("S2", 4.0, "A", 74),
        makeSubject("OPT", 0.0, "F", 20, { isOptionalSubject: true }),
      ]);
      expect(optionalFail.isPass).toBe(true);
      expect(optionalFail.optionalBonusPoints).toBe(0);
      expect(optionalFail.finalGpa).toBe(4.0);

      const optionalLow = calculateBdCombinedGpa([
        makeSubject("S1", 3.5, "A-", 65),
        makeSubject("S2", 3.5, "A-", 64),
        makeSubject("OPT", 2.0, "C", 42, { isOptionalSubject: true }),
      ]);
      expect(optionalLow.isPass).toBe(true);
      expect(optionalLow.optionalBonusPoints).toBe(0);
      expect(optionalLow.finalGpa).toBe(3.5);
    });

    it("caps combined final GPA at 5.00", () => {
      const res = calculateBdCombinedGpa([
        makeSubject("S1", 5.0, "A+", 92),
        makeSubject("S2", 5.0, "A+", 89),
        makeSubject("OPT", 5.0, "A+", 95, { isOptionalSubject: true }),
      ]);
      expect(res.finalGpa).toBe(5.0);
      expect(res.letterGrade).toBe("A+");
    });

    it("sanitizes NaN and non-finite subject GPAs instead of leaking NaN or passing", () => {
      const compulsoryNan = calculateBdCombinedGpa([
        makeSubject("S1", 4.0, "A", 75),
        makeSubject("S2", Number.NaN, "A", 75, { passedComponents: true }),
      ]);
      expect(Number.isFinite(compulsoryNan.finalGpa)).toBe(true);
      expect(Number.isFinite(compulsoryNan.gpaWithoutOptional)).toBe(true);
      expect(compulsoryNan.finalGpa).toBe(0);
      expect(compulsoryNan.gpaWithoutOptional).toBe(0);
      expect(compulsoryNan.letterGrade).toBe("F");
      expect(compulsoryNan.isPass).toBe(false);
      expect(compulsoryNan.failedCompulsoryCount).toBe(1);

      const optionalNan = calculateBdCombinedGpa([
        makeSubject("S1", 4.0, "A", 75),
        makeSubject("S2", 4.0, "A", 74),
        makeSubject("OPT", Number.NaN, "A+", 90, { isOptionalSubject: true }),
      ]);
      expect(Number.isFinite(optionalNan.finalGpa)).toBe(true);
      expect(optionalNan.isPass).toBe(true);
      expect(optionalNan.optionalBonusPoints).toBe(0);
      expect(optionalNan.finalGpa).toBe(4.0);
    });
  });

  describe("rankTabulationStudents", () => {
    it("ranks passed students by finalGpa, totalMarks, then studentId without mutating input", () => {
      const input = [
        { studentId: "S-003", isPass: false, finalGpa: 0, totalMarks: 450 },
        { studentId: "S-002", isPass: true, finalGpa: 4.8, totalMarks: 510 },
        { studentId: "S-004", isPass: true, finalGpa: 4.8, totalMarks: 510 },
        { studentId: "S-001", isPass: true, finalGpa: 5.0, totalMarks: 530 },
        { studentId: "S-005", isPass: true, finalGpa: 4.8, totalMarks: 525 },
      ];
      const ranked = rankTabulationStudents(input);

      expect(input[0].studentId).toBe("S-003");
      expect(ranked.map((r) => [r.studentId, r.meritPosition])).toEqual([
        ["S-001", 1],
        ["S-005", 2],
        ["S-002", 3],
        ["S-004", 4],
        ["S-003", null],
      ]);
    });
  });

  describe("resolveReligionSubjectTitle", () => {
    it("maps generic NCTB religion titles to the student's faith", () => {
      expect(resolveReligionSubjectTitle("Religion & Moral Education", "Islam")).toBe(
        "Islam & Moral Education"
      );
      expect(resolveReligionSubjectTitle("Religion and Moral Studies (Class 6)", "Hinduism")).toBe(
        "Hinduism and Moral Studies (Class 6)"
      );
      expect(resolveReligionSubjectTitle("Religion & Moral Education", "Christian")).toBe(
        "Christianity & Moral Education"
      );
      expect(resolveReligionSubjectTitle("Religion & Moral Education", "Buddhist")).toBe(
        "Buddhism & Moral Education"
      );
    });

    it("leaves Other, empty, unrecognized religions, and non-religion subjects unchanged", () => {
      expect(resolveReligionSubjectTitle("Religion & Moral Education", "Other")).toBe(
        "Religion & Moral Education"
      );
      expect(resolveReligionSubjectTitle("Religion & Moral Education", null)).toBe(
        "Religion & Moral Education"
      );
      expect(resolveReligionSubjectTitle("Religion & Moral Education", "Jainism")).toBe(
        "Religion & Moral Education"
      );
      expect(resolveReligionSubjectTitle("Physics 1st Paper", "Islam")).toBe(
        "Physics 1st Paper"
      );
    });
  });
});
