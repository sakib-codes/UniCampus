import { describe, expect, it } from "vitest";
import {
  computeWeekInfo,
  resolveSlotDepartment,
} from "@/components/admin/routine/adminRoutineData";
import type { Department, Profile, Subject } from "@/types/admin";

const depts: Department[] = [
  {
    id: "dept-cse",
    code: "CSE",
    name: "Computer Science & Engineering",
    head_teacher_id: null,
    dept_admin_email: null,
    office: "Building 1",
    status: "Accredited • Active",
    created_at: "2026-01-01T00:00:00Z",
  } as Department,
  {
    id: "dept-ai",
    code: "AI",
    name: "Artificial Intelligence",
    head_teacher_id: null,
    dept_admin_email: null,
    office: "Building 3",
    status: "Accredited • Active",
    created_at: "2026-12-01T00:00:00Z",
  } as Department,
];

const subjects: Subject[] = [
  {
    id: "sub-ai-1",
    code: "AI-101",
    title: "Intro to AI",
    credit: 3,
    type: "Theory",
    department_id: "dept-ai",
    semester_id: "sem-1",
  } as Subject,
];

const teachers: Profile[] = [
  {
    id: "t-ai-1",
    full_name: "Dr. New Faculty",
    email: "ai@unicampus.edu",
    role: "teacher",
    department_id: "dept-ai",
    semester_id: null,
    is_approved: true,
    account_status: "active",
    created_at: "2026-12-01T00:00:00Z",
  } as Profile,
];

describe("resolveSlotDepartment & computeWeekInfo", () => {
  it("resolves newly created department by department_id", () => {
    const resolved = resolveSlotDepartment(
      { department_id: "dept-ai", department_name: "Wrong Legacy Name" },
      depts,
      subjects,
      teachers
    );
    expect(resolved?.code).toBe("AI");
  });

  it("resolves newly created department by code or case-insensitive name", () => {
    expect(
      resolveSlotDepartment({ department_name: "ai" }, depts, subjects, teachers)?.id
    ).toBe("dept-ai");
    expect(
      resolveSlotDepartment(
        { department_name: "artificial intelligence" },
        depts,
        subjects,
        teachers
      )?.id
    ).toBe("dept-ai");
  });

  it("falls back to subject department_id and teacher department_id", () => {
    expect(
      resolveSlotDepartment(
        { department_name: "", subject_code: "AI-101" },
        depts,
        subjects,
        teachers
      )?.id
    ).toBe("dept-ai");

    expect(
      resolveSlotDepartment(
        { department_name: "", subject_code: "GEN-100", teacher_id: "t-ai-1" },
        depts,
        subjects,
        teachers
      )?.id
    ).toBe("dept-ai");
  });

  it("computes previous/current/next week ranges and ISO dates", () => {
    const ref = new Date(2026, 11, 20); // Sunday, Dec 20, 2026
    const current = computeWeekInfo(0, ref);
    const prev = computeWeekInfo(-1, ref);
    const next = computeWeekInfo(1, ref);

    expect(current.dayIsoDates["Sun"]).toBe("2026-12-20");
    expect(current.dayIsoDates["Saturday"]).toBe("2026-12-26");
    expect(prev.dayIsoDates["Sun"]).toBe("2026-12-13");
    expect(prev.rangeLabel).toContain("Dec 13");
    expect(next.dayIsoDates["Sun"]).toBe("2026-12-27");
  });
});
