import { describe, expect, it } from "vitest";
import {
  resolveFacultyIdentity,
  resolveStudentIdentity,
} from "@/lib/activeIdentity";
import {
  BUILT_IN_ACADEMIC_PROGRAMS,
  type AcademicProgram,
} from "@/lib/academicPrograms";
import type { Department, Profile } from "@/types/admin";

const sampleDepts: Department[] = [
  {
    id: "dept-eee",
    name: "Electrical & Electronic Engineering",
    code: "EEE",
    head_teacher_id: null,
    head_teacher_name: "Dr. Karim",
    total_semesters: 8,
  },
];

describe("activeIdentity (F2)", () => {
  it("resolves neutral non-PII student defaults in Demo Mode without CSE/0-CGPA leakage", () => {
    const resolved = resolveStudentIdentity(null, true, []);
    expect(resolved.name).toBe("Demo Student");
    expect(resolved.studentId).toBe("Demo ID");
    expect(resolved.departmentId).toBe("");
    expect(resolved.departmentCode).toBe("GEN");
    expect(resolved.departmentName).toBe("Academic Department");
    expect(resolved.advisorName).toBe("Department Advisor");
    expect(resolved.advisorOffice).toBe("Department Office");
    expect(resolved.cgpa).toBeNull();
    expect(resolved.rank).toBeNull();
    expect(resolved.isDemo).toBe(true);
  });

  it("resolves student department metadata when profile matches department", () => {
    const student: Profile = {
      id: "stu-1",
      full_name: "Nadia Islam",
      email: "nadia@institution.edu",
      role: "student",
      department_id: "dept-eee",
      department_name: "Electrical & Electronic Engineering",
      semester_id: null,
      semester_name: "3rd Semester",
      teacher_code: null,
      student_id: "241-EEE-1001",
      avatar_url: "",
      is_approved: true,
      account_status: "active",
      created_at: "2026-01-01T00:00:00.000Z",
    };

    const resolved = resolveStudentIdentity(student, true, sampleDepts);
    expect(resolved.departmentId).toBe("dept-eee");
    expect(resolved.departmentCode).toBe("EEE");
    expect(resolved.advisorName).toBe("Dr. Karim");
    expect(resolved.cgpa).toBeNull();
    expect(resolved.rank).toBeNull();
  });

  it("resolves neutral non-PII faculty defaults without dept-cse hardcode", () => {
    const demoFaculty = resolveFacultyIdentity(null, true, []);
    expect(demoFaculty.name).toBe("Demo Faculty");
    expect(demoFaculty.facultyCode).toBe("Demo ID");
    expect(demoFaculty.departmentId).toBe("");
    expect(demoFaculty.departmentCode).toBe("GEN");
    expect(demoFaculty.departmentName).toBe("Academic Department");
    expect(demoFaculty.office).toBe("Faculty Office");
    expect(demoFaculty.courses).toEqual([]);

    const liveFaculty = resolveFacultyIdentity(null, false, []);
    expect(liveFaculty.name).toBe("Faculty Member");
    expect(liveFaculty.facultyCode).toBe("Pending ID");
    expect(liveFaculty.departmentId).toBe("");
    expect(liveFaculty.isDemo).toBe(false);
  });

  it("resolves gradingScale from active academic programs (gpa_5 vs cgpa_4 fallback)", () => {
    const hscDept: Department = {
      id: "dept-hsc",
      name: "HSC Science",
      code: "HSC",
      head_teacher_id: null,
      program_id: "prog-hsc",
    };
    const cseDept: Department = {
      id: "dept-cse",
      name: "Computer Science",
      code: "CSE",
      head_teacher_id: null,
      program_id: null,
    };
    const hscProgram: AcademicProgram = {
      ...BUILT_IN_ACADEMIC_PROGRAMS[2],
      id: "prog-hsc",
      name: "HSC",
      slug: "hsc",
      grading_scale: "gpa_5",
      default_credit_mode: "closed",
      min_credits: 0,
      max_credits: 0,
      honor_max_credits: 0,
      billing_model: "monthly",
      term_type: "year",
      term_labels: ["HSC 1st Year", "HSC 2nd Year"],
      is_enabled: true,
    };
    const hscStudent: Profile = {
      id: "stu-hsc",
      full_name: "Tanvir Ahmed",
      email: "tanvir@college.edu",
      role: "student",
      department_id: "dept-hsc",
      semester_id: null,
      semester_name: "HSC 1st Year",
      teacher_code: null,
      student_id: "26-HSC-001",
      avatar_url: "",
      is_approved: true,
      account_status: "active",
      created_at: "2026-01-01T00:00:00.000Z",
    };
    const cseStudent: Profile = {
      ...hscStudent,
      id: "stu-cse",
      department_id: "dept-cse",
      semester_name: "1st Semester",
      student_id: "26-CSE-001",
    };

    const hscResolved = resolveStudentIdentity(hscStudent, true, [hscDept], [hscProgram]);
    expect(hscResolved.gradingScale).toBe("gpa_5");

    const fallbackResolved = resolveStudentIdentity(cseStudent, true, [cseDept]);
    expect(fallbackResolved.gradingScale).toBe("cgpa_4");
  });
});
