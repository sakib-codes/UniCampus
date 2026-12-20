import { describe, expect, it } from "vitest";
import {
  DEFAULT_CLASS_SLOT_MINUTES,
  clampClassSlotDuration,
  generateCampusTimeSlots,
} from "../lib/canonicalCampus";
import {
  checkStudentSessionEnrollment,
  isRoutineSlotLiveNow,
} from "../lib/attendanceService";

describe("RES-086: Configurable class slot duration & strict QR attendance", () => {
  it("generates 45-minute theory slots by default with Midday Recess", () => {
    expect(DEFAULT_CLASS_SLOT_MINUTES).toBe(45);
    expect(clampClassSlotDuration(10)).toBe(20);
    expect(clampClassSlotDuration(240)).toBe(180);
    expect(clampClassSlotDuration(45)).toBe(45);

    const slots = generateCampusTimeSlots(45);
    expect(slots.length).toBeGreaterThanOrEqual(8);
    expect(slots[0].label).toBe("08:30–09:15");
    expect(slots[0].durationMinutes).toBe(45);
    expect(slots[1].label).toBe("09:15–10:00");
    expect(slots.some((s) => s.isBreak && s.label.startsWith("01:00"))).toBe(true);
  });

  it("matches routine slot strictly within scheduled class window", () => {
    const slot = { day_of_week: 0, start_time: "08:30 AM", end_time: "09:15 AM" };
    // Sunday 2026-12-20
    expect(isRoutineSlotLiveNow(slot, new Date(2026, 11, 20, 8, 29))).toBe(false);
    expect(isRoutineSlotLiveNow(slot, new Date(2026, 11, 20, 8, 30))).toBe(true);
    expect(isRoutineSlotLiveNow(slot, new Date(2026, 11, 20, 9, 0))).toBe(true);
    expect(isRoutineSlotLiveNow(slot, new Date(2026, 11, 20, 9, 15))).toBe(true);
    expect(isRoutineSlotLiveNow(slot, new Date(2026, 11, 20, 9, 16))).toBe(false);
    // Monday 2026-12-21
    expect(isRoutineSlotLiveNow(slot, new Date(2026, 11, 21, 8, 45))).toBe(false);
  });

  it("allows only enrolled students and rejects expired or mismatched sessions", () => {
    const nowMs = Date.now();
    const subjects = [
      { code: "CSE-101", department_id: "dept-cse", semester_id: "sem-1" },
      { code: "ENG-101", department_id: "dept-eng", semester_id: "sem-1" },
    ];
    const cseStudent = {
      id: "stu-1",
      studentId: "26-CSE-1001",
      departmentId: "dept-cse",
      semesterId: "sem-1",
      sectionName: "Section A",
      role: "student",
    };

    // Enrolled via closed-credit dept + sem + section
    expect(
      checkStudentSessionEnrollment({
        student: cseStudent,
        session: {
          courseCode: "CSE-101",
          section: "Section A",
          departmentId: "dept-cse",
          isLive: true,
          expiresAt: nowMs + 15000,
        },
        subjects,
        nowMs,
      }).allowed
    ).toBe(true);

    // Wrong subject / department rejected
    expect(
      checkStudentSessionEnrollment({
        student: cseStudent,
        session: {
          courseCode: "ENG-101",
          section: "Section A",
          departmentId: "dept-eng",
          isLive: true,
          expiresAt: nowMs + 15000,
        },
        subjects,
        nowMs,
      }).allowed
    ).toBe(false);

    // Wrong section rejected
    expect(
      checkStudentSessionEnrollment({
        student: cseStudent,
        session: {
          courseCode: "CSE-101",
          section: "Section B",
          departmentId: "dept-cse",
          isLive: true,
          expiresAt: nowMs + 15000,
        },
        subjects,
        nowMs,
      }).allowed
    ).toBe(false);

    // Expired session rejected
    expect(
      checkStudentSessionEnrollment({
        student: cseStudent,
        session: {
          courseCode: "CSE-101",
          section: "Section A",
          departmentId: "dept-cse",
          isLive: true,
          expiresAt: nowMs - 60000,
        },
        subjects,
        nowMs,
      }).allowed
    ).toBe(false);

    // Advising override allowed even across department
    expect(
      checkStudentSessionEnrollment({
        student: cseStudent,
        session: {
          courseCode: "ENG-101",
          section: "Section A",
          departmentId: "dept-eng",
          isLive: true,
          expiresAt: nowMs + 15000,
        },
        subjects,
        advisingSubmissions: [
          {
            studentProfileId: "stu-1",
            status: "approved",
            selectedCourses: [{ code: "ENG-101" }],
          },
        ],
        nowMs,
      }).allowed
    ).toBe(true);
  });
});
