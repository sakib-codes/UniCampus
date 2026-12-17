// @vitest-environment jsdom
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { getPortalTitle, resolveNavBadge } from "@/lib/navigation";
import { DAYS_LIST } from "@/components/routine/routineData";
import { DAY_INDEX_TO_KEY, WeeklyMatrixView } from "@/components/routine/WeeklyMatrixView";
import type { ClassRoutine } from "@/types/admin";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT =
  true;

describe("Shell navigation badges, /students titles & BD Sun-Thu Calendar", () => {
  let container: HTMLDivElement;
  let root: Root;

  beforeEach(() => {
    container = document.createElement("div");
    document.body.appendChild(container);
    root = createRoot(container);
  });

  afterEach(async () => {
    await act(async () => {
      root.unmount();
    });
    container.remove();
  });

  it("resolves live navigation badges from liveCounts and pendingCount", () => {
    expect(
      resolveNavBadge("pendingApprovals", "admin", 3, {
        pendingApprovals: 4,
        unreadMessages: 2,
        unreadNotices: 5,
        hasLiveAttendance: true,
      })
    ).toBe("4");

    expect(
      resolveNavBadge("pendingApprovals", "admin", 3, {
        unreadMessages: 0,
      })
    ).toBe("3");

    expect(
      resolveNavBadge("messages", "student", 0, {
        unreadMessages: 7,
      })
    ).toBe("7");

    expect(
      resolveNavBadge("notices", "student", 0, {
        unreadNotices: 2,
      })
    ).toBe("2");

    expect(
      resolveNavBadge("liveAttendance", "teacher", 0, {
        hasLiveAttendance: true,
      })
    ).toBe("Live");

    expect(
      resolveNavBadge("liveAttendance", "teacher", 0, {
        hasLiveAttendance: false,
      })
    ).toBeNull();
  });

  it("resolves /students portal titles for admin and teacher roles", () => {
    expect(getPortalTitle("admin", "/students").title).toBe("Student Directory");
    expect(getPortalTitle("teacher", "/students/stu-42").title).toBe("Student Directory");
    expect(getPortalTitle("student", "/students").title).toBe("Classmates");
  });

  it("includes Sunday at index 0 in DAYS_LIST and DAY_INDEX_TO_KEY", () => {
    expect(DAYS_LIST[0]).toBe("Sunday");
    expect(DAYS_LIST).toContain("Thursday");
    expect(DAYS_LIST).toContain("Friday");
    expect(DAY_INDEX_TO_KEY[0]).toBe("sun");
    expect(DAY_INDEX_TO_KEY[4]).toBe("thu");
  });

  it("renders Sunday (day_of_week = 0) classes and excludes Fri/Sat holidays with neutral defaults", async () => {
    const sundayRoutine: ClassRoutine = {
      id: "rt-sun-1",
      subject_code: "BAN-501",
      subject_title: "Bangla 1st Paper",
      day_of_week: 0,
      start_time: "08:00 AM",
      end_time: "09:15 AM",
      room: "Room 101",
      section: "Section A",
      teacher_name: "Mrs. Farhana",
      teacher_id: "tea-1",
      department_name: "Primary Wing",
      semester_name: "Class 5",
    };

    await act(async () => {
      root.render(
        React.createElement(WeeklyMatrixView, {
          routines: [sundayRoutine],
          activeDays: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday"],
        })
      );
    });

    const text = container.textContent ?? "";
    expect(text).toContain("Academic Unit");
    expect(text).toContain("Current Term");
    expect(text).not.toContain("6th Semester");
    expect(text).toContain("Sunday");
    expect(text).toContain("Thursday");
    expect(text).not.toContain("Friday");
    expect(text).not.toContain("Saturday");
    expect(text).toContain("BAN-501");
  });

  it("handles undefined subject_code and room in WeeklyMatrixView without rendering literal 'undefined'", async () => {
    const partialRoutine = {
      id: "rt-partial-1",
      subject_code: undefined as unknown as string,
      subject_title: "General Science",
      day_of_week: 0,
      start_time: "09:00 AM",
      end_time: "10:00 AM",
      room: undefined as unknown as string,
      section: "Section A",
      teacher_name: "Teacher A",
      teacher_id: "tea-1",
      department_name: "Science",
      semester_name: "Class 6",
    } as ClassRoutine;

    await act(async () => {
      root.render(
        React.createElement(WeeklyMatrixView, {
          routines: [partialRoutine],
          activeDays: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday"],
        })
      );
    });

    const text = container.textContent ?? "";
    expect(text).not.toContain("undefined");
  });
});
