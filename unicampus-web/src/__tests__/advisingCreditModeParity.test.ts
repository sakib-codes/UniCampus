// @vitest-environment jsdom
import { describe, expect, it } from "vitest";
import {
  adaptPortalNavItems,
  isTeacherDepartmentAdvisingEnabled,
  type NavItem,
} from "../lib/navigation";
import { BUILT_IN_ACADEMIC_PROGRAMS } from "../lib/academicPrograms";
import { advisingService } from "../lib/services/advisingService";
import type { AcademicProgram, Department, Subject } from "../types/admin";
import { BookOpen, Home } from "lucide-react";

const PROGRAMS: AcademicProgram[] = [
  {
    ...BUILT_IN_ACADEMIC_PROGRAMS[3],
    id: "prog-ug",
    slug: "undergraduate",
    name: "Undergraduate",
    default_credit_mode: "closed",
    is_enabled: true,
  },
];

const DEPARTMENTS: Department[] = [
  {
    id: "dept-eng",
    code: "ENGLIS",
    name: "English literature",
    faculty: "Arts",
    head_teacher_id: null,
    status: "Accredited • Active",
    total_semesters: 12,
    program_id: "prog-ug",
    credit_mode: "closed",
  },
  {
    id: "dept-cse",
    code: "CSE",
    name: "Computer Science",
    faculty: "Engineering",
    head_teacher_id: null,
    status: "Accredited • Active",
    total_semesters: 8,
    program_id: "prog-ug",
    credit_mode: "open",
  },
];

const SUBJECTS: Subject[] = [
  {
    id: "sub-eng-1",
    department_id: "dept-eng",
    semester_id: "sem-eng-1",
    code: "ENG-101",
    title: "English Literature I",
    credit: 3,
    type: "Theory",
    credit_mode: "closed",
  },
  {
    id: "sub-cse-1",
    department_id: "dept-cse",
    semester_id: "sem-cse-1",
    code: "CSE-101",
    title: "Structured Programming",
    credit: 3,
    type: "Theory",
    credit_mode: "open",
  },
];

describe("RES-087: Advising credit-mode gating & submission lookup parity", () => {
  it("hides teacher advising nav for closed-credit department even when another dept is open", () => {
    expect(
      isTeacherDepartmentAdvisingEnabled({
        currentUser: {
          role: "teacher",
          department_id: "dept-eng",
          department_name: "English literature",
          program_id: "prog-ug",
        },
        programs: PROGRAMS,
        departments: DEPARTMENTS,
        subjects: SUBJECTS,
        isDemoMode: false,
      })
    ).toBe(false);

    expect(
      isTeacherDepartmentAdvisingEnabled({
        currentUser: {
          role: "teacher",
          department_id: "dept-cse",
          department_name: "Computer Science",
          program_id: "prog-ug",
        },
        programs: PROGRAMS,
        departments: DEPARTMENTS,
        subjects: SUBJECTS,
        isDemoMode: false,
      })
    ).toBe(true);
  });

  it("adaptPortalNavItems hides advising for both closed-credit students and teachers", () => {
    const items: NavItem[] = [
      { id: "home", label: "Home", href: "/dashboard", icon: Home },
      { id: "advising", label: "Advising", href: "/advising", icon: BookOpen },
    ];

    expect(
      adaptPortalNavItems("student", items, { studentAdvisingEnabled: false }).map(
        (i) => i.id
      )
    ).toEqual(["home"]);

    expect(
      adaptPortalNavItems("student", items, {
        studentAdvisingEnabled: true,
        studentAdvisingLabel: "Advising",
      }).map((i) => i.id)
    ).toEqual(["home", "advising"]);

    expect(
      adaptPortalNavItems("teacher", items, { teacherAdvisingEnabled: false }).map(
        (i) => i.id
      )
    ).toEqual(["home"]);
  });

  it("getStudentSubmission matches by studentProfileId even after Student ID reformat", () => {
    const storageKey = "unicampus:advising-submissions-v1";
    localStorage.setItem(
      storageKey,
      JSON.stringify([
        {
          id: "adv-1",
          studentProfileId: "profile-raisa",
          studentId: "26-ENGLI-1001",
          studentName: "Raisa Islam",
          departmentId: "dept-eng",
          departmentCode: "ENGLIS",
          semesterName: "12th Semester",
          cgpa: 3.5,
          maxCredits: 18,
          items: [],
          status: "submitted",
          submittedAt: "2026-12-20T00:00:00.000Z",
        },
      ])
    );

    const matched = advisingService.getStudentSubmission(
      "ENGLIS-26-1001",
      "profile-raisa"
    );
    expect(matched?.id).toBe("adv-1");
    expect(matched?.status).toBe("submitted");
    localStorage.removeItem(storageKey);
  });
});
