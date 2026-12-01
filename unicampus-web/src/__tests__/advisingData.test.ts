import { describe, expect, it } from "vitest";
import {
  buildLiveAdvisingOfferings,
  detectScheduleClashes,
  evaluatePrerequisites,
  hasPassedSubject,
  normalizeCourseCode,
  type AdvisingCourse,
  type PrerequisiteGradeRecord,
} from "@/components/advising/advisingData";
import type { ClassRoutine, Department, Semester, Subject } from "@/types/admin";

describe("advisingData", () => {
  describe("normalizeCourseCode", () => {
    it("normalizes casing, spaces, and missing hyphens", () => {
      expect(normalizeCourseCode("cse 3101")).toBe("CSE-3101");
      expect(normalizeCourseCode("CSE3101")).toBe("CSE-3101");
      expect(normalizeCourseCode("  cse--3101  ")).toBe("CSE-3101");
      expect(normalizeCourseCode("math 101a")).toBe("MATH-101A");
      expect(normalizeCourseCode("")).toBe("");
      expect(normalizeCourseCode("   ")).toBe("");
    });
  });

  describe("hasPassedSubject", () => {
    const grades: PrerequisiteGradeRecord[] = [
      { courseCode: "cse 1101", gpa: 2.0, letterGrade: "D", isSubmitted: true },
      { courseCode: "CSE-1102", gpa: 0.0, letterGrade: "F", isSubmitted: true },
      { courseCode: "CSE-1103", gpa: 4.0, letterGrade: "A+", isSubmitted: false },
    ];

    it("matches normalized course codes with positive GPA and non-F submitted grades", () => {
      expect(hasPassedSubject("CSE1101", grades)).toBe(true);
      expect(hasPassedSubject("cse-1102", grades)).toBe(false);
      expect(hasPassedSubject("CSE-1103", grades)).toBe(false);
      expect(hasPassedSubject("", grades)).toBe(false);
    });
  });

  describe("evaluatePrerequisites", () => {
    it("returns prereqMet=true when prerequisites are empty or null", () => {
      expect(evaluatePrerequisites(undefined, [])).toEqual({
        prerequisites: [],
        prereqMet: true,
        missingPrerequisites: [],
      });
      expect(evaluatePrerequisites(null, [])).toEqual({
        prerequisites: [],
        prereqMet: true,
        missingPrerequisites: [],
      });
    });

    it("deduplicates codes and selects highest passing GPA letter grade", () => {
      const grades: PrerequisiteGradeRecord[] = [
        { courseCode: "cse 2101", gpa: 3.0, letterGrade: "B", isSubmitted: true },
        { courseCode: "CSE-2102", gpa: 4.0, letterGrade: "A+", isSubmitted: true },
      ];
      const res = evaluatePrerequisites(
        ["cse 2101", "CSE2101", "CSE-2102", "   "],
        grades
      );
      expect(res).toEqual({
        prerequisites: ["CSE-2101", "CSE-2102"],
        prereqMet: true,
        missingPrerequisites: [],
        prereqGrade: "A+",
      });
    });

    it("marks prereqMet=false and clears prereqGrade when any prerequisite is missing", () => {
      const grades: PrerequisiteGradeRecord[] = [
        { courseCode: "CSE-2101", gpa: 3.75, letterGrade: "A", isSubmitted: true },
        { courseCode: "CSE-2102", gpa: 0.0, letterGrade: "F", isSubmitted: true },
      ];
      const res = evaluatePrerequisites(["CSE-2101", "CSE-2102"], grades);
      expect(res).toEqual({
        prerequisites: ["CSE-2101", "CSE-2102"],
        prereqMet: false,
        missingPrerequisites: ["CSE-2102"],
        prereqGrade: undefined,
      });
    });
  });

  describe("detectScheduleClashes", () => {
    const sampleOfferings: AdvisingCourse[] = [
      {
        code: "CSE-3101",
        title: "Algorithms",
        credits: 3,
        type: "Theory",
        category: "Core Requirement",
        department: "CSE",
        creditMode: "open",
        isLocked: false,
        prerequisites: [],
        prereqMet: true,
        description: "",
        sections: [
          {
            id: "cse-3101-sec-a",
            sectionName: "Section A",
            instructor: "Dr. A",
            days: ["Monday", "Wednesday"],
            timeSlot: "08:30 AM - 10:00 AM",
            startMinutes: 510,
            endMinutes: 600,
            room: "301",
            totalSeats: 40,
            enrolledSeats: 10,
          },
        ],
      },
      {
        code: "CSE-3103",
        title: "OS",
        credits: 3,
        type: "Theory",
        category: "Core Requirement",
        department: "CSE",
        creditMode: "open",
        isLocked: false,
        prerequisites: [],
        prereqMet: true,
        description: "",
        sections: [
          {
            id: "cse-3103-sec-a",
            sectionName: "Section A",
            instructor: "Dr. B",
            days: ["Monday"],
            timeSlot: "09:30 AM - 11:00 AM",
            startMinutes: 570,
            endMinutes: 660,
            room: "302",
            totalSeats: 40,
            enrolledSeats: 10,
          },
          {
            id: "cse-3103-sec-b",
            sectionName: "Section B",
            instructor: "Dr. B",
            days: ["Monday"],
            timeSlot: "10:00 AM - 11:30 AM",
            startMinutes: 600,
            endMinutes: 690,
            room: "303",
            totalSeats: 40,
            enrolledSeats: 10,
          },
          {
            id: "cse-3103-sec-c",
            sectionName: "Section C",
            instructor: "Dr. B",
            days: ["Tuesday"],
            timeSlot: "08:30 AM - 10:00 AM",
            startMinutes: 510,
            endMinutes: 600,
            room: "304",
            totalSeats: 40,
            enrolledSeats: 10,
          },
        ],
      },
    ];

    it("detects overlapping intervals on shared days", () => {
      const clashes = detectScheduleClashes(
        [
          { courseCode: "CSE-3101", sectionId: "cse-3101-sec-a", addedAt: "" },
          { courseCode: "CSE-3103", sectionId: "cse-3103-sec-a", addedAt: "" },
        ],
        sampleOfferings
      );
      expect(clashes).toHaveLength(1);
      expect(clashes[0].day).toBe("Monday");
    });

    it("allows back-to-back classes (endA === startB) and different days without clash", () => {
      const backToBack = detectScheduleClashes(
        [
          { courseCode: "CSE-3101", sectionId: "cse-3101-sec-a", addedAt: "" },
          { courseCode: "CSE-3103", sectionId: "cse-3103-sec-b", addedAt: "" },
        ],
        sampleOfferings
      );
      expect(backToBack).toEqual([]);

      const diffDays = detectScheduleClashes(
        [
          { courseCode: "CSE-3101", sectionId: "cse-3101-sec-a", addedAt: "" },
          { courseCode: "CSE-3103", sectionId: "cse-3103-sec-c", addedAt: "" },
        ],
        sampleOfferings
      );
      expect(diffDays).toEqual([]);
    });

    it("ignores unknown course codes or sections safely", () => {
      expect(
        detectScheduleClashes(
          [{ courseCode: "NOPE-999", sectionId: "missing", addedAt: "" }],
          sampleOfferings
        )
      ).toEqual([]);
    });
  });

  describe("buildLiveAdvisingOfferings", () => {
    const departments: Department[] = [
      { id: "dept-cse", name: "Computer Science & Engineering", code: "CSE", head_teacher_id: null },
      { id: "dept-bba", name: "Business Administration", code: "BBA", head_teacher_id: null },
    ];
    const semesters: Semester[] = [
      { id: "sem-5", department_id: "dept-cse", name: "5th Semester", order_index: 5 },
      { id: "sem-6", department_id: "dept-cse", name: "6th Semester", order_index: 6 },
    ];
    const subjects: Subject[] = [
      {
        id: "sub-1",
        department_id: "dept-cse",
        semester_id: "sem-5",
        code: "CSE-3101",
        title: "Algorithms",
        credit: 3,
        type: "Theory",
        credit_mode: "closed",
        prerequisites: ["CSE-2101"],
        assigned_teacher_name: "Dr. Asif",
      },
      {
        id: "sub-2",
        department_id: "dept-cse",
        semester_id: "sem-5",
        code: "CSE-3105",
        title: "Web Systems",
        credit: 3,
        type: "Lab",
        credit_mode: "open",
        prerequisites: ["CSE-2102"],
        assigned_teacher_name: "Farhan",
      },
      {
        id: "sub-3",
        department_id: "dept-bba",
        semester_id: "sem-5",
        code: "BBA-101",
        title: "Accounting",
        credit: 3,
        type: "Theory",
        credit_mode: "open",
      },
    ];
    const routines: ClassRoutine[] = [
      {
        id: "r1",
        subject_code: "cse 3101",
        subject_title: "Algorithms",
        day_of_week: 1, // Monday
        start_time: "08:30 AM",
        end_time: "10:00 AM",
        room: "402",
        section: "Section A (Fall 2026)",
        teacher_name: "Dr. Asif",
        teacher_id: "t1",
        department_name: "CSE",
        semester_name: "5th Semester",
      },
      {
        id: "r2",
        subject_code: "CSE-3101",
        subject_title: "Algorithms",
        day_of_week: 3, // Wednesday
        start_time: "08:30 AM",
        end_time: "10:00 AM",
        room: "402",
        section: "Section A (Fall 2026)",
        teacher_name: "Dr. Asif",
        teacher_id: "t1",
        department_name: "CSE",
        semester_name: "5th Semester",
      },
    ];

    it("returns empty array when subjects list is empty", () => {
      expect(
        buildLiveAdvisingOfferings({
          subjects: [],
          routines: [],
          departments,
        })
      ).toEqual([]);
    });

    it("scopes by department/semester, groups routines, counts approved seats, and checks prerequisites", () => {
      const offerings = buildLiveAdvisingOfferings({
        subjects,
        routines,
        departments,
        semesters,
        departmentCode: "CSE",
        semesterName: "5th Semester",
        approvedSubmissions: [
          {
            status: "approved",
            items: [{ courseCode: "cse 3101", sectionId: "cse-3101-sec-a", addedAt: "" }],
          },
          {
            status: "submitted",
            items: [{ courseCode: "CSE-3101", sectionId: "cse-3101-sec-a", addedAt: "" }],
          },
        ],
        studentGrades: [
          { courseCode: "CSE2101", gpa: 3.75, letterGrade: "A", isSubmitted: true },
        ],
      });

      expect(offerings).toHaveLength(2);
      const algo = offerings.find((o) => o.code === "CSE-3101")!;
      expect(algo.isLocked).toBe(true);
      expect(algo.prereqMet).toBe(true);
      expect(algo.prereqGrade).toBe("A");
      expect(algo.sections).toHaveLength(1);
      expect(algo.sections[0].id).toBe("cse-3101-sec-a");
      expect(algo.sections[0].days).toEqual(["Monday", "Wednesday"]);
      expect(algo.sections[0].enrolledSeats).toBe(1);

      const web = offerings.find((o) => o.code === "CSE-3105")!;
      expect(web.isLocked).toBe(false);
      expect(web.prereqMet).toBe(false);
      expect(web.sections).toHaveLength(1);
      expect(web.sections[0].id).toBe("cse-3105-sec-a");
      expect(web.sections[0].sectionName).toBe("Section A");
    });

    it("unlocks all courses in effectiveMode='open' and honors lockedCourseCodes", () => {
      const openOfferings = buildLiveAdvisingOfferings({
        subjects,
        routines: [],
        departments,
        departmentId: "dept-cse",
        effectiveMode: "open",
        lockedCourseCodes: ["CSE-3101"],
      });
      expect(openOfferings.every((o) => !o.isLocked && o.creditMode === "open")).toBe(true);

      const hybridOfferings = buildLiveAdvisingOfferings({
        subjects,
        routines: [],
        departments,
        departmentId: "dept-cse",
        effectiveMode: "hybrid",
        lockedCourseCodes: ["CSE-3105"],
      });
      expect(hybridOfferings.find((o) => o.code === "CSE-3105")?.isLocked).toBe(true);
      expect(hybridOfferings.find((o) => o.code === "CSE-3101")?.isLocked).toBe(false);
    });
  });
});
