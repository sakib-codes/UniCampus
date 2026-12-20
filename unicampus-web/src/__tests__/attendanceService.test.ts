// @vitest-environment jsdom
import { beforeEach, describe, expect, it, vi } from "vitest";
import { adminService } from "@/lib/services/adminService";
import { advisingService } from "@/lib/services/advisingService";
import {
  buildAttendanceSessionKey,
  buildLiveRosterFromProfiles,
  computeAttendanceSummary,
  createCourseSession,
  extractShortSectionCode,
  getActiveSession,
  getRoster,
  matchesSectionName,
  normalizeAttendanceSection,
  recordCheckIn,
  rotateToken,
  saveActiveSession,
  submitStudentCheckIn,
  validateCheckInToken,
} from "@/lib/attendanceService";
import { supabaseSyncBridge, type SyncAttendanceRecordRow } from "@/lib/supabase/syncBridge";
import type { Profile } from "@/types/admin";

vi.mock("@/lib/supabase/syncBridge", async () => {
  const actual = await vi.importActual<typeof import("@/lib/supabase/syncBridge")>(
    "@/lib/supabase/syncBridge"
  );
  return {
    ...actual,
    supabaseSyncBridge: {
      ...actual.supabaseSyncBridge,
      isLive: vi.fn(() => false),
      upsertActiveAttendanceSession: vi.fn(async () => true),
      updateAttendanceSessionToken: vi.fn(async () => true),
      fetchActiveAttendanceSession: vi.fn(async () => null),
      fetchLiveAttendanceSessions: vi.fn(async () => []),
      fetchAttendanceRecords: vi.fn(async () => []),
      submitAttendanceCheckIn: vi.fn(async () => ({
        success: false,
        error: "Mocked default",
      })),
    },
  };
});

function makeProfile(overrides: Partial<Profile> = {}): Profile {
  return {
    id: "prof-1",
    full_name: "Sakib Ahmed",
    email: "sakib@unicampus.edu",
    role: "student",
    department_id: "dept-cse",
    semester_id: "sem-5",
    semester_name: "5th Semester",
    section_name: "Section A",
    teacher_code: null,
    student_id: "211-15-4424",
    avatar_url: "",
    is_approved: true,
    account_status: "active",
    created_at: "2026-01-01T00:00:00Z",
    ...overrides,
  };
}

describe("attendanceService", () => {
  const mockedBridge = vi.mocked(supabaseSyncBridge);

  beforeEach(() => {
    localStorage.clear();
    mockedBridge.isLive.mockReturnValue(false);
    mockedBridge.upsertActiveAttendanceSession.mockResolvedValue(true);
    mockedBridge.fetchActiveAttendanceSession.mockResolvedValue(null);
    mockedBridge.fetchAttendanceRecords.mockResolvedValue([]);
  });

  describe("section normalization & session keys", () => {
    it("normalizes short section codes, labels, and session keys", () => {
      expect(normalizeAttendanceSection("a")).toBe("Section A");
      expect(normalizeAttendanceSection("Section B (Fall 2026)")).toBe("Section B");
      expect(normalizeAttendanceSection(null)).toBe("Section A");

      expect(extractShortSectionCode("Section A (Fall 2026)")).toBe("A");
      expect(extractShortSectionCode("b")).toBe("B");

      expect(matchesSectionName("Section A (Fall 2026)", "Sec A")).toBe(true);
      expect(matchesSectionName("cse-3101-sec-a", "Section 1")).toBe(true);
      expect(matchesSectionName("Section B", "Section A")).toBe(false);
      expect(matchesSectionName("Section B", "All Sections")).toBe(true);
      expect(matchesSectionName(null, "Section A")).toBe(false);

      expect(buildAttendanceSessionKey(" cse-3101 ", "a", "2026-11-28")).toBe(
        "CSE-3101::Section A::2026-11-28"
      );
    });
  });

  describe("computeAttendanceSummary", () => {
    it("ignores unscanned rows and counts present/late/excused as attended", () => {
      const records: SyncAttendanceRecordRow[] = [
        {
          id: "1",
          sessionId: "s1",
          courseCode: "cse-3101",
          courseTitle: "Algorithms",
          section: "Section A",
          dateStr: "Nov 28, 2026",
          attendanceDate: "2026-11-28",
          studentProfileId: "p1",
          studentId: "211-15-4424",
          studentName: "Sakib",
          status: "present",
          checkInMethod: "QR",
          checkInTime: "10:15 AM",
          checkedInAt: "2026-11-28T10:15:00Z",
        },
        {
          id: "2",
          sessionId: "s2",
          courseCode: "CSE-3101",
          courseTitle: "Algorithms",
          section: "Section A",
          dateStr: "Nov 29, 2026",
          attendanceDate: "2026-11-29",
          studentProfileId: "p1",
          studentId: "211-15-4424",
          studentName: "Sakib",
          status: "late",
          checkInMethod: "PIN",
          checkInTime: "10:25 AM",
          checkedInAt: "2026-11-29T10:25:00Z",
        },
        {
          id: "3",
          sessionId: "s3",
          courseCode: "CSE-3101",
          courseTitle: "Algorithms",
          section: "Section A",
          dateStr: "Nov 30, 2026",
          attendanceDate: "2026-11-30",
          studentProfileId: "p1",
          studentId: "211-15-4424",
          studentName: "Sakib",
          status: "absent",
          checkInMethod: "--",
          checkInTime: "--",
          checkedInAt: "2026-11-30T10:00:00Z",
        },
        {
          id: "4",
          sessionId: "s4",
          courseCode: "CSE-3101",
          courseTitle: "Algorithms",
          section: "Section A",
          dateStr: "Dec 01, 2026",
          attendanceDate: "2026-12-01",
          studentProfileId: "p1",
          studentId: "211-15-4424",
          studentName: "Sakib",
          status: "unscanned",
          checkInMethod: "--",
          checkInTime: "--",
          checkedInAt: "2026-12-01T10:00:00Z",
        },
        {
          id: "5",
          sessionId: "s5",
          courseCode: "CSE-3103",
          courseTitle: "OS",
          section: "Section A",
          dateStr: "Nov 28, 2026",
          attendanceDate: "2026-11-28",
          studentProfileId: "p1",
          studentId: "211-15-4424",
          studentName: "Sakib",
          status: "excused",
          checkInMethod: "MANUAL",
          checkInTime: "11:00 AM",
          checkedInAt: "2026-11-28T11:00:00Z",
        },
      ];

      const summary = computeAttendanceSummary(records);
      expect(summary.totalClasses).toBe(4);
      expect(summary.attendedClasses).toBe(3);
      expect(summary.overallPct).toBe(75.0);
      expect(summary.byCourse["CSE-3101"]).toMatchObject({
        totalClasses: 3,
        attendedClasses: 2,
        absentClasses: 1,
        pct: 67,
      });
      expect(summary.byCourse["CSE-3103"]).toMatchObject({
        totalClasses: 1,
        attendedClasses: 1,
        absentClasses: 0,
        pct: 100,
      });
    });

    it("returns null overallPct when no scorable records exist", () => {
      const summary = computeAttendanceSummary([
        {
          id: "u1",
          sessionId: "s1",
          courseCode: "CSE-3101",
          courseTitle: "Algorithms",
          section: "Section A",
          dateStr: "Nov 28, 2026",
          attendanceDate: "2026-11-28",
          studentProfileId: "p1",
          studentId: "211-15-4424",
          studentName: "Sakib",
          status: "unscanned",
          checkInMethod: "--",
          checkInTime: "--",
          checkedInAt: "2026-11-28T10:00:00Z",
        },
      ]);
      expect(summary).toEqual({
        totalClasses: 0,
        attendedClasses: 0,
        overallPct: null,
        byCourse: {},
      });
    });
  });

  describe("buildLiveRosterFromProfiles", () => {
    const profiles: Profile[] = [
      makeProfile({
        id: "p1",
        full_name: "Sakib Ahmed",
        student_id: "211-15-4424",
        department_id: "dept-cse",
        section_name: "Section A",
      }),
      makeProfile({
        id: "p2",
        full_name: "Anika Tabassum",
        student_id: "211-15-4425",
        department_id: "dept-cse",
        section_name: "Section B",
      }),
      makeProfile({
        id: "p3",
        full_name: "Rejected Student",
        student_id: "211-15-4426",
        department_id: "dept-cse",
        account_status: "rejected",
      }),
      makeProfile({
        id: "p4",
        full_name: "Faculty User",
        role: "teacher",
        student_id: null,
        department_id: "dept-cse",
      }),
      makeProfile({
        id: "p5",
        full_name: "BBA Student",
        student_id: "211-20-1001",
        department_id: "dept-bba",
        section_name: "Section A",
      }),
    ];

    it("filters to approved active students scoped strictly by departmentId", () => {
      vi.spyOn(adminService, "getProfiles").mockReturnValue(profiles);
      vi.spyOn(advisingService, "getSubmissions").mockReturnValue([]);

      const cseAll = buildLiveRosterFromProfiles("dept-cse");
      expect(cseAll.map((r) => r.studentId)).toEqual(["211-15-4424", "211-15-4425"]);

      const emptyDept = buildLiveRosterFromProfiles("dept-eee");
      expect(emptyDept).toEqual([]);
    });

    it("narrows roster by approved advising submissions when present, or falls back to section_name", () => {
      vi.spyOn(adminService, "getProfiles").mockReturnValue(profiles);
      const getSubSpy = vi.spyOn(advisingService, "getSubmissions").mockReturnValue([
        {
          id: "sub-1",
          studentId: "211-15-4425",
          studentName: "Anika Tabassum",
          departmentCode: "CSE",
          semesterName: "5th Semester",
          cgpa: 3.9,
          maxCredits: 18,
          status: "approved",
          submittedAt: "2026-11-01T00:00:00Z",
          items: [
            {
              courseCode: "cse 3101",
              sectionId: "cse-3101-sec-a",
              addedAt: "2026-11-01T00:00:00Z",
            },
          ],
        },
      ]);

      const advisingMatched = buildLiveRosterFromProfiles("dept-cse", "CSE-3101", "Section A");
      expect(advisingMatched.map((r) => r.studentId)).toEqual(["211-15-4425"]);

      getSubSpy.mockReturnValue([]);
      const sectionFallback = buildLiveRosterFromProfiles("dept-cse", "CSE-3101", "Section B");
      expect(sectionFallback.map((r) => r.studentId)).toEqual(["211-15-4425"]);
    });
  });

  describe("token rotation, validation & check-in lifecycle", () => {
    it("rotates tokens up to 3-token grace window and validates QR/JSON/PIN/ended sessions", async () => {
      const session = createCourseSession({
        courseCode: "CSE-3101",
        courseName: "Algorithms",
        section: "Section A",
        instructor: "Dr. Asif",
        pin: "654321",
      });
      const key = session.dbSessionId!;
      await saveActiveSession(session);

      const firstToken = session.currentToken;
      const rot2 = rotateToken(key);
      const rot3 = rotateToken(key);
      const rot4 = rotateToken(key);

      expect(rot4.rotationCount).toBe(4);
      expect(rot4.validTokens).toHaveLength(3);
      expect(rot4.validTokens).toContain(rot4.currentToken);
      expect(rot4.validTokens).toContain(rot3.currentToken);
      expect(rot4.validTokens).toContain(rot2.currentToken);
      expect(rot4.validTokens).not.toContain(firstToken);

      expect(validateCheckInToken(rot4.currentToken, "QR", key).valid).toBe(true);
      expect(validateCheckInToken(rot2.currentToken, "QR", key).valid).toBe(true);
      expect(
        validateCheckInToken(JSON.stringify({ token: rot3.currentToken }), "QR", key).valid
      ).toBe(true);
      expect(validateCheckInToken(firstToken, "QR", key).valid).toBe(false);

      expect(validateCheckInToken("654321", "PIN", key).valid).toBe(true);
      expect(validateCheckInToken("000000", "PIN", key).valid).toBe(false);

      await saveActiveSession({ ...getActiveSession(key), isLive: false });
      const ended = validateCheckInToken("654321", "PIN", key);
      expect(ended.valid).toBe(false);
      expect(ended.error).toMatch(/ended/i);
    });

    it("records Demo check-ins in roster and dispatches unicampus:attendance events", async () => {
      const session = createCourseSession({
        courseCode: "CSE-3101",
        courseName: "Algorithms",
        section: "Section A",
        instructor: "Dr. Asif",
        pin: "123456",
      });
      const key = session.dbSessionId!;
      await saveActiveSession(session);

      const events: string[] = [];
      const listener = (e: Event) => {
        const detail = (e as CustomEvent<{ type: string }>).detail;
        events.push(detail.type);
      };
      window.addEventListener("unicampus:attendance", listener);

      const res = await submitStudentCheckIn({
        studentId: "211-15-4424",
        name: "Sakib Ahmed",
        method: "PIN",
        pin: "123456",
        sessionKey: key,
      });

      window.removeEventListener("unicampus:attendance", listener);

      expect(res.success).toBe(true);
      expect(res.student?.status).toBe("present");
      expect(res.student?.checkInMethod).toBe("PIN");
      expect(events).toContain("STUDENT_CHECKED_IN");

      const updatedRoster = getRoster(key);
      expect(
        updatedRoster.find((s) => s.studentId === "211-15-4424")?.status
      ).toBe("present");

      const badCheckIn = recordCheckIn({
        studentId: "211-15-4424",
        name: "Sakib Ahmed",
        method: "QR",
        token: "INVALID-TOKEN",
        sessionKey: key,
      });
      expect(badCheckIn.success).toBe(false);
    });

    it("invokes submitAttendanceCheckIn RPC and hydrates session in Live Mode", async () => {
      mockedBridge.isLive.mockReturnValue(true);
      const sessionKey = "CSE-3101::Section A::2026-11-28";
      const liveSession = createCourseSession({
        courseCode: "CSE-3101",
        courseName: "Algorithms",
        section: "Section A",
        instructor: "Dr. Asif",
      });
      liveSession.dbSessionId = sessionKey;

      mockedBridge.submitAttendanceCheckIn.mockResolvedValue({
        success: true,
        sessionId: sessionKey,
        studentId: "211-15-4424",
        studentName: "Sakib Ahmed",
        checkInTime: "10:15:00 AM",
        method: "QR",
      });
      mockedBridge.fetchActiveAttendanceSession.mockResolvedValue({
        dbSessionId: sessionKey,
        session: liveSession,
        roster: [
          {
            id: "prof-1",
            name: "Sakib Ahmed",
            studentId: "211-15-4424",
            avatarText: "SA",
            avatarBg: "bg-brand/20",
            avatarTextCol: "text-brand",
            rankBadge: "Section A",
            checkInTime: "10:15:00 AM",
            checkInMethod: "QR",
            status: "present",
          },
        ],
      });

      const res = await submitStudentCheckIn({
        studentId: "211-15-4424",
        name: "Sakib Ahmed",
        method: "QR",
        token: "LIVE-TOKEN",
        sessionKey,
      });

      expect(mockedBridge.submitAttendanceCheckIn).toHaveBeenCalledWith({
        sessionKey,
        token: "LIVE-TOKEN",
        pin: undefined,
      });
      expect(res.success).toBe(true);
      expect(res.student?.studentId).toBe("211-15-4424");
      expect(res.student?.status).toBe("present");
    });

    it("uses rolling 90-minute expiresAt and token-only update on rotateToken in Live Mode", () => {
      mockedBridge.isLive.mockReturnValue(true);
      mockedBridge.updateAttendanceSessionToken.mockClear();
      mockedBridge.upsertActiveAttendanceSession.mockClear();
      const before = Date.now();
      const sess = createCourseSession({
        courseCode: "CSE-3101",
        courseName: "Algorithms",
        section: "Section A",
        instructor: "Dr. Asif",
      });
      expect(sess.expiresAt - before).toBeGreaterThanOrEqual(89 * 60 * 1000);
      void saveActiveSession(sess, [], { skipRemoteSync: true });
      const rotated = rotateToken(sess.dbSessionId);
      expect(rotated.expiresAt - before).toBeGreaterThanOrEqual(89 * 60 * 1000);
      expect(mockedBridge.updateAttendanceSessionToken).toHaveBeenCalledTimes(1);
      expect(mockedBridge.upsertActiveAttendanceSession).not.toHaveBeenCalled();
    });
  });
});
