import { describe, expect, it } from "vitest";
import {
  buildLiveAdvisingOfferings,
  matchesSemesterLoose,
} from "@/components/advising/advisingData";
import {
  pickLiveOrNextTeachingSlot,
  resolveSelectionOnCourseChange,
  resolveSelectionOnSectionChange,
  resolveTeacherAssignedSlots,
} from "@/lib/attendanceService";
import { filterLessonsForStudent } from "@/lib/services/courseLessonsService";
import {
  calculateBdCombinedGpa,
  calculateGradeByScale,
  evaluateBdSubjectPass,
} from "@/lib/gradingEngine";
import type { Department, Semester, Subject } from "@/types/admin";
import type { SyncCourseLesson } from "@/lib/supabase/syncBridge";

describe("Closed-credit auto-enrolled subjects & loose semester matching", () => {
  const dept: Department = {
    id: "dept-sci",
    name: "Science",
    code: "SCI",
    head_teacher_id: null,
    credit_mode: "closed",
  };
  const semesters: Semester[] = [
    { id: "sem-9", department_id: "dept-sci", name: "Class 9", order_index: 1 },
  ];
  const subjects: Subject[] = [
    {
      id: "sub-1",
      department_id: "dept-sci",
      semester_id: "sem-9",
      code: "PHY-101",
      title: "Physics 1st Paper",
      credit: 0,
      type: "Theory",
      credit_mode: "closed",
    },
    {
      id: "sub-2",
      department_id: "dept-sci",
      semester_id: "sem-9",
      code: "BIO-104",
      title: "Biology (4th Subject)",
      credit: 0,
      type: "Theory",
      credit_mode: "closed",
      is_optional_subject: true,
    },
  ];

  it("matches semesters loosely across id, exact name, and numeric prefix", () => {
    expect(matchesSemesterLoose("sem-1", "1st Semester", undefined, "1st")).toBe(true);
    expect(matchesSemesterLoose("sem-9", "Class 9", "sem-9", undefined)).toBe(true);
    expect(matchesSemesterLoose("sem-2", "2nd Semester", undefined, "1st")).toBe(false);
  });

  it("automatically includes newly created department subjects under closed credit", () => {
    const offerings = buildLiveAdvisingOfferings({
      subjects,
      routines: [],
      departments: [dept],
      semesters,
      departmentId: "dept-sci",
      departmentCode: "SCI",
      semesterId: "sem-9",
      semesterName: "Class 9",
      effectiveMode: "closed",
    });

    expect(offerings.map((o) => o.code)).toEqual(["PHY-101", "BIO-104"]);
    expect(offerings[0].isLocked).toBe(true);
    expect(offerings[1].isOptionalSubject).toBe(true);
  });
});

describe("Teacher Section <-> Subject bi-directional auto-selection", () => {
  const slots = resolveTeacherAssignedSlots({
    routines: [
      {
        subject_code: "CSE-101",
        subject_title: "Structured Programming",
        section: "Section A",
        teacher_id: "t-1",
        teacher_name: "Dr. Rahman",
        day_of_week: 0,
        start_time: "09:00 AM",
        end_time: "10:30 AM",
        room: "Room 301",
      },
      {
        subject_code: "CSE-205",
        subject_title: "Algorithms",
        section: "Section B",
        teacher_id: "t-1",
        teacher_name: "Dr. Rahman",
        day_of_week: 0,
        start_time: "11:00 AM",
        end_time: "12:30 PM",
        room: "Room 402",
      },
    ],
    subjects: [],
    teacherId: "t-1",
    teacherName: "Dr. Rahman",
  });

  it("picks the live class slot during active class window (incl. 15 min lead)", () => {
    const sunday1105 = new Date(2026, 11, 20, 11, 5); // Sunday 11:05 AM
    const picked = pickLiveOrNextTeachingSlot(slots, sunday1105);
    expect(picked.isLive).toBe(true);
    expect(picked.slot?.courseCode).toBe("CSE-205");
    expect(picked.slot?.section).toBe("Section B");
  });

  it("auto-selects the teacher's assigned subject when switching section", () => {
    const next = resolveSelectionOnSectionChange(slots, "Section B", "CSE-101");
    expect(next.courseCode).toBe("CSE-205");
    expect(next.section).toBe("Section B");
    expect(next.autoMatched).toBe(true);
  });

  it("auto-switches section when selecting a course taught in another section", () => {
    const next = resolveSelectionOnCourseChange(slots, "CSE-101", "Section B");
    expect(next.courseCode).toBe("CSE-101");
    expect(next.section).toBe("Section A");
    expect(next.autoMatched).toBe(true);
  });
});

describe("Course lesson filtering & sorting for students", () => {
  const lessons: SyncCourseLesson[] = [
    {
      id: "l2",
      departmentId: "d1",
      courseCode: "CSE-101",
      courseTitle: "Programming",
      section: "Section A",
      teacherName: "Dr. Rahman",
      lessonNumber: 2,
      moduleTitle: "Loops",
      topics: "for, while",
      status: "planned",
      createdAt: "2026-12-20T00:00:00Z",
      updatedAt: "2026-12-20T00:00:00Z",
    },
    {
      id: "l1",
      departmentId: "d1",
      courseCode: "CSE-101",
      courseTitle: "Programming",
      section: "All",
      teacherName: "Dr. Rahman",
      lessonNumber: 1,
      moduleTitle: "Intro",
      topics: "Variables",
      status: "completed",
      createdAt: "2026-12-20T00:00:00Z",
      updatedAt: "2026-12-20T00:00:00Z",
    },
    {
      id: "l3",
      departmentId: "d1",
      courseCode: "CSE-101",
      courseTitle: "Programming",
      section: "Section B",
      teacherName: "Dr. Rahman",
      lessonNumber: 3,
      moduleTitle: "Section B Only",
      topics: "Pointers",
      status: "planned",
      createdAt: "2026-12-20T00:00:00Z",
      updatedAt: "2026-12-20T00:00:00Z",
    },
  ];

  it("includes matching section and All lessons in lessonNumber order", () => {
    const res = filterLessonsForStudent(lessons, {
      courseCode: "CSE-101",
      section: "A",
      departmentId: "d1",
    });
    expect(res.map((l) => l.id)).toEqual(["l1", "l2"]);
  });
});

describe("Bangladesh grading accuracy (BD Board GPA 5.00 & UGC CGPA 4.00)", () => {
  it("computes BD Board GPA 5.00 with separate 33% CQ/MCQ pass and 4th-subject bonus", () => {
    expect(calculateGradeByScale(80, "gpa_5").gpa).toBe(5.0);
    expect(calculateGradeByScale(33, "gpa_5").letterGrade).toBe("D");
    expect(calculateGradeByScale(32, "gpa_5").letterGrade).toBe("F");

    const failedMcq = evaluateBdSubjectPass({
      cq: 45,
      mcq: 5,
      practical: 10,
      classTest: 10,
      cqMax: 50,
      mcqMax: 30,
      practicalMax: 10,
      enforceSeparatePass: true,
    });
    expect(failedMcq.mcqPassed).toBe(false);
    expect(failedMcq.letterGrade).toBe("F");
    expect(failedMcq.gpa).toBe(0.0);

    const combined = calculateBdCombinedGpa([
      { courseCode: "BAN-101", courseTitle: "Bangla", totalMarks: 82, gpa: 5.0, letterGrade: "A+" },
      { courseCode: "ENG-101", courseTitle: "English", totalMarks: 72, gpa: 4.0, letterGrade: "A" },
      {
        courseCode: "BIO-104",
        courseTitle: "Biology (4th)",
        totalMarks: 85,
        gpa: 5.0,
        letterGrade: "A+",
        isOptionalSubject: true,
      },
    ]);
    // (5.0 + 4.0 + (5.0 - 2.0)) / 2 = 6.0 -> capped at 5.00
    expect(combined.optionalBonusPoints).toBe(3.0);
    expect(combined.finalGpa).toBe(5.0);
    expect(combined.isPass).toBe(true);
  });

  it("computes UGC Uniform CGPA 4.00 bands accurately", () => {
    expect(calculateGradeByScale(80, "cgpa_4").gpa).toBe(4.0);
    expect(calculateGradeByScale(75, "cgpa_4").gpa).toBe(3.75);
    expect(calculateGradeByScale(40, "cgpa_4").letterGrade).toBe("D");
    expect(calculateGradeByScale(39, "cgpa_4").letterGrade).toBe("F");
  });
});
