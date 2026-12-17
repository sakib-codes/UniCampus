import { expect, test } from "@playwright/test";
import {
  assertLightAndDarkThemes,
  assertNoHorizontalOverflow,
  attachErrorTrackers,
  waitForRoleGateReady,
} from "./fixtures/assertions";
import {
  makeBuiltInPrograms,
  makeDepartment,
  makeExamTerm,
  makeHscCollegeSeed,
  makeInvoice,
  makeNotice,
  makeProfile,
  makeRoutineSlot,
  makeSecondarySscSeed,
  makeSemester,
  makeStudentGrade,
  makeSubject,
  makeUniversityUgcSeed,
  seedDemoStorage,
  skipIfSupabaseLive,
} from "./fixtures/demo-seed";

test.describe("F5: Web Student Dashboard, Progress & Admit Card", () => {
  test(
    "Tier 1: /dashboard renders KPI cards, schedule, notices, and ID/Attendance triggers",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const base = makeUniversityUgcSeed();
        const student = base.profiles![0];
        const todayDow = new Date().getDay();

        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t1-dashboard",
          currentUser: student,
          routines: [
            makeRoutineSlot({
              id: "rtn-f5-today",
              subject_code: "CSE101",
              subject_title: "Structured Programming",
              day_of_week: todayDow,
              start_time: "09:00 AM",
              end_time: "10:30 AM",
              room: "AB-402",
              section: "Section A",
              department_name: "Computer Science & Engineering",
              semester_name: "1st Semester",
            }),
          ],
          notices: [
            makeNotice({
              id: "not-f5-1",
              title: "Fall 2026 Orientation Circular",
              target_role: "student",
              status: "Published",
            }),
          ],
        });

        await page.goto("/dashboard", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(student.full_name, {
          timeout: 15_000,
        });
        await expect(page.locator("body")).toContainText(/Current CGPA|Current GPA/i);
        await expect(page.locator("body")).toContainText(/Attendance Rate|Attendance/i);
        await expect(page.locator("body")).toContainText(/Credits Completed|Subjects Passed/i);
        await expect(page.locator("body")).toContainText(/Active Courses/i);
        await expect(page.locator("body")).toContainText(/Today's Schedule/i);
        await expect(page.locator("body")).toContainText(/Campus Notices|Recent Circulars/i);
        await expect(page.getByRole("button", { name: /^ID Card$/i })).toBeVisible();
        await expect(page.getByRole("button", { name: /Scan Attendance|Verified Pass/i })).toBeVisible();

        // Open ID Card preview modal
        await page.getByRole("button", { name: /^ID Card$/i }).click();
        await expect(page.getByRole("dialog")).toContainText(/Official Academic Identity Card/i);
        await expect(page.getByRole("dialog")).toContainText(student.full_name);
        await page.getByRole("dialog").getByRole("button", { name: /Close/i }).first().click();

        await assertNoHorizontalOverflow(page, "/dashboard (F5 Tier 1)");
        tracker.assertZeroErrors("F5 Tier 1 dashboard");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /dashboard/progress renders progression chart, KPI bento, and course breakdown table",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const base = makeUniversityUgcSeed();
        const student = base.profiles![0];

        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t1-progress",
          currentUser: student,
          allStudentGrades: [
            makeStudentGrade({
              id: "g-f5-1",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: student.department_id,
              semesterName: "1st Semester",
              courseCode: "CSE101",
              courseTitle: "Structured Programming",
              credits: 3,
              total: 86,
              gpa: 4.0,
              letterGrade: "A+",
              isSubmitted: true,
              examTermId: "term-ugc-final-2026",
              examTermName: "Fall 2026 Final",
            }),
          ],
        });

        await page.goto("/dashboard/progress", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(/Academic Progress/i, {
          timeout: 15_000,
        });
        await expect(page.locator("body")).toContainText(/Overall CGPA|Overall GPA/i);
        await expect(page.getByRole("button", { name: /All Courses/i })).toBeVisible();
        await expect(
          page.getByPlaceholder(/Filter courses in this view/i)
        ).toBeVisible();
        await expect(
          page.getByRole("button", { name: /View Official Grade Sheet/i })
        ).toBeVisible();

        await assertNoHorizontalOverflow(page, "/dashboard/progress (F5 Tier 1)");
        tracker.assertZeroErrors("F5 Tier 1 progress");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: GPA Simulator modal opens, resets, and closes cleanly on /dashboard/progress",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const base = makeUniversityUgcSeed();
        const student = base.profiles![0];

        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t1-simulator",
          currentUser: student,
        });

        await page.goto("/dashboard/progress", { waitUntil: "load" });
        const simBtn = page.getByRole("button", { name: /GPA Simulator/i });
        await simBtn.waitFor({ state: "visible" });
        await simBtn.click();

        const dialog = page.getByRole("dialog");
        await expect(dialog).toBeVisible();
        await expect(dialog).toContainText(/Interactive GPA Scenario Simulator/i);
        await expect(dialog).toContainText(/Projected SGPA|Projected Term GPA/i);

        await dialog.getByRole("button", { name: /Reset to Baseline/i }).click();
        await dialog.getByRole("button", { name: /Done & Close Simulator/i }).click();
        await expect(dialog).toBeHidden();

        tracker.assertZeroErrors("F5 Tier 1 GPA simulator");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /profile displays student metadata and supports campus affiliation create/persist/delete",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const base = makeUniversityUgcSeed();
        const student = base.profiles![0];

        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t1-profile-aff",
          currentUser: student,
        });

        await page.goto("/profile", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(student.full_name, {
          timeout: 15_000,
        });
        await expect(page.locator("body")).toContainText(student.student_id!);
        await expect(page.locator("body")).toContainText(/Academic Registry/i);
        await expect(page.locator("body")).toContainText(/Campus Affiliations/i);

        await page.getByRole("button", { name: /Add Affiliation/i }).click();
        const modal = page.getByRole("dialog");
        await expect(modal).toContainText(/Add Campus Affiliation/i);
        await modal.locator("#aff-org-name").fill("UniCampus Robotics Club");
        await modal.locator("#aff-role-title").fill("Research Lead");
        await modal.locator("#aff-start-date").fill("1st Semester");
        await modal.getByRole("button", { name: /^Add Affiliation$/i }).click();

        await expect(page.locator("body")).toContainText("UniCampus Robotics Club");
        await expect(page.locator("body")).toContainText("Research Lead");

        // Reload and verify persistence
        await page.reload({ waitUntil: "load" });
        await expect(page.locator("body")).toContainText("UniCampus Robotics Club");

        // Delete affiliation cleanly
        await page.getByRole("button", { name: /Delete UniCampus Robotics Club/i }).click();
        await expect(page.getByRole("dialog")).toContainText(/Remove Campus Affiliation/i);
        await page.getByRole("dialog").getByRole("button", { name: /^Remove$/i }).click();
        await expect(page.locator("body")).not.toContainText("UniCampus Robotics Club");

        await assertNoHorizontalOverflow(page, "/profile (F5 Tier 1)");
        tracker.assertZeroErrors("F5 Tier 1 profile affiliations");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /profile?open=admit-card renders Exam Admit Card for eligible student with cleared dues",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const base = makeUniversityUgcSeed();
        const student = base.profiles![0];
        const faculty = base.profiles![1];

        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t1-admit-eligible",
          currentUser: student,
          advisingSubmissions: [
            {
              id: "adv-f5-eligible",
              studentProfileId: student.id,
              studentId: student.student_id!,
              studentName: student.full_name,
              departmentCode: "CSE",
              semesterName: student.semester_name || "1st Semester",
              cgpa: 3.85,
              maxCredits: 18,
              items: [
                {
                  courseCode: "CSE101",
                  sectionId: "cse101-sec-a",
                  addedAt: "2026-06-01T09:00:00.000Z",
                },
                {
                  courseCode: "CSE102",
                  sectionId: "cse102-sec-a",
                  addedAt: "2026-06-01T09:00:00.000Z",
                },
              ],
              status: "approved",
              submittedAt: "2026-06-01T09:00:00.000Z",
              reviewedAt: "2026-06-02T10:00:00.000Z",
              reviewedBy: faculty.full_name,
            },
          ],
          attendanceSessions: {
            "CSE101::Section A::2026-06-01": {
              session: {
                dbSessionId: "CSE101::Section A::2026-06-01",
                sessionId: "sess-f5-101",
                departmentId: "dept-cse",
                instructorId: faculty.id,
                courseCode: "CSE101",
                courseName: "Structured Programming",
                section: "Section A",
                room: "AB-402",
                instructor: faculty.full_name,
                topic: "Control Flow",
                dateStr: "2026-06-01",
                currentToken: "tok-f5-101",
                currentPin: "112233",
                validTokens: ["tok-f5-101"],
                rotationCount: 1,
                expiresAt: 1900000000000,
                totalSeconds: 15,
                isRotating: false,
                isLive: false,
                totalEnrolled: 1,
              },
              roster: [
                {
                  id: student.id,
                  name: student.full_name,
                  studentId: student.student_id!,
                  avatarText: "TH",
                  avatarBg: "bg-brand/20",
                  avatarTextCol: "text-brand",
                  rankBadge: "Section A",
                  checkInTime: "09:05:00 AM",
                  checkInMethod: "QR",
                  status: "present",
                },
              ],
              updatedAt: 1780304700000,
            },
            "CSE102::Section A::2026-06-01": {
              session: {
                dbSessionId: "CSE102::Section A::2026-06-01",
                sessionId: "sess-f5-102",
                departmentId: "dept-cse",
                instructorId: faculty.id,
                courseCode: "CSE102",
                courseName: "Structured Programming Lab",
                section: "Section A",
                room: "Lab 1",
                instructor: faculty.full_name,
                topic: "Lab 1",
                dateStr: "2026-06-01",
                currentToken: "tok-f5-102",
                currentPin: "445566",
                validTokens: ["tok-f5-102"],
                rotationCount: 1,
                expiresAt: 1900000000000,
                totalSeconds: 15,
                isRotating: false,
                isLive: false,
                totalEnrolled: 1,
              },
              roster: [
                {
                  id: student.id,
                  name: student.full_name,
                  studentId: student.student_id!,
                  avatarText: "TH",
                  avatarBg: "bg-brand/20",
                  avatarTextCol: "text-brand",
                  rankBadge: "Section A",
                  checkInTime: "11:05:00 AM",
                  checkInMethod: "QR",
                  status: "present",
                },
              ],
              updatedAt: 1780311900000,
            },
          },
          invoices: [
            makeInvoice({
              id: "inv-f5-cleared",
              student_profile_id: student.id,
              student_id: student.student_id!,
              student_name: student.full_name,
              total_amount: 18500,
              paid_amount: 18500,
              due_amount: 0,
              status: "Paid",
            }),
          ],
        });

        await page.goto("/profile?open=admit-card", { waitUntil: "load" });
        const dialog = page.getByRole("dialog");
        await expect(dialog).toBeVisible();
        await expect(dialog).toContainText(/Semester Final Exam Admit Card/i);
        await expect(dialog).toContainText(student.full_name);
        await expect(dialog).toContainText(student.student_id!);
        await expect(dialog).toContainText(/100% Cleared/i);
        await expect(dialog).toContainText(/CLEARED FOR HALL ENTRY/i);
        await expect(
          dialog.getByRole("button", { name: /Print Admit Card/i })
        ).toBeVisible();

        tracker.assertZeroErrors("F5 Tier 1 admit card eligible");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /dashboard excludes unpublished (is_published: false) and unsubmitted draft grades",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const base = makeUniversityUgcSeed();
        const student = base.profiles![0];

        const publishedTerm = makeExamTerm({
          id: "term-pub-2026",
          name: "Midterm Published 2026",
          is_published: true,
        });
        const draftTerm = makeExamTerm({
          id: "term-draft-2026",
          name: "Final Draft Unpublished 2026",
          is_published: false,
        });

        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t2-unpublished-grades",
          currentUser: student,
          examTerms: [publishedTerm, draftTerm],
          allStudentGrades: [
            makeStudentGrade({
              id: "g-pub-1",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: student.department_id,
              semesterName: "1st Semester",
              courseCode: "CSE101",
              courseTitle: "Structured Programming",
              credits: 3,
              total: 62,
              gpa: 3.0,
              letterGrade: "B",
              isSubmitted: true,
              examTermId: publishedTerm.id,
              examTermName: publishedTerm.name,
            }),
            makeStudentGrade({
              id: "g-unpub-term",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: student.department_id,
              semesterName: "1st Semester",
              courseCode: "CSE201",
              courseTitle: "Data Structures",
              credits: 3,
              total: 92,
              gpa: 4.0,
              letterGrade: "A+",
              isSubmitted: true,
              examTermId: draftTerm.id,
              examTermName: draftTerm.name,
            }),
            makeStudentGrade({
              id: "g-unsubmitted-draft",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: student.department_id,
              semesterName: "1st Semester",
              courseCode: "CSE205",
              courseTitle: "Discrete Mathematics",
              credits: 3,
              total: 90,
              gpa: 4.0,
              letterGrade: "A+",
              isSubmitted: false,
              examTermId: publishedTerm.id,
              examTermName: publishedTerm.name,
            }),
          ],
        });

        await page.goto("/dashboard", { waitUntil: "load" });
        // M2 Target: dashboard must exclude unpublished-term & unsubmitted draft grades -> CGPA = 3.00 (not 3.67 or —)
        await expect(page.locator("body")).toContainText("3.00");
        await expect(page.locator("body")).not.toContainText("3.67");

        await page.goto("/dashboard/progress", { waitUntil: "load" });
        // M2 Target: progress page must exclude unsubmitted/unpublished grades as well
        await expect(page.locator("body")).toContainText("CSE101");
        await expect(page.locator("body")).not.toContainText("CSE201");
        await expect(page.locator("body")).not.toContainText("CSE205");

        tracker.assertZeroErrors("F5 Tier 2 unpublished grade isolation");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /dashboard & /dashboard/progress compute BD gpa_5 (0.00 on compulsory fail + 4th-subject bonus)",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ssc = makeSecondarySscSeed();
        const student = ssc.profiles![0];
        const term = ssc.examTerms![0];

        // Case A: Compulsory Physics (136) fails (<33%) even though others are A+ -> overall GPA MUST be 0.00
        await seedDemoStorage(page, {
          ...ssc,
          seedId: "f5-t2-gpa5-fail",
          currentUser: student,
          allStudentGrades: [
            makeStudentGrade({
              id: "ssc-g-ban",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: student.department_id,
              semesterName: "Class 9",
              courseCode: "101",
              courseTitle: "Bangla 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 85,
              gpa: 5.0,
              letterGrade: "A+",
              isSubmitted: true,
              examTermId: term.id,
              examTermName: term.name,
              isOptionalSubject: false,
            }),
            makeStudentGrade({
              id: "ssc-g-eng",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: student.department_id,
              semesterName: "Class 9",
              courseCode: "107",
              courseTitle: "English 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 82,
              gpa: 5.0,
              letterGrade: "A+",
              isSubmitted: true,
              examTermId: term.id,
              examTermName: term.name,
              isOptionalSubject: false,
            }),
            makeStudentGrade({
              id: "ssc-g-phy",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: student.department_id,
              semesterName: "Class 9",
              courseCode: "136",
              courseTitle: "Physics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 28,
              gpa: 0.0,
              letterGrade: "F",
              isSubmitted: true,
              examTermId: term.id,
              examTermName: term.name,
              isOptionalSubject: false,
            }),
            makeStudentGrade({
              id: "ssc-g-hm",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: student.department_id,
              semesterName: "Class 9",
              courseCode: "126",
              courseTitle: "Higher Mathematics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 90,
              gpa: 5.0,
              letterGrade: "A+",
              isSubmitted: true,
              examTermId: term.id,
              examTermName: term.name,
              isOptionalSubject: true,
            }),
          ],
        });

        await page.goto("/dashboard", { waitUntil: "load" });
        // M2 Target: compulsory fail must yield 0.00 overall GPA (never naive arithmetic mean 3.75)
        await expect(page.locator("body")).toContainText("0.00");
        await expect(page.locator("body")).not.toContainText("3.75");

        await page.goto("/dashboard/progress", { waitUntil: "load" });
        // M2 Target: progress page must show 0.00 GPA on compulsory fail, not naive 3.75
        // Scope to computed GPA cards (Overall GPA / Latest Term GPA) and grade sheet table/footer,
        // excluding the 5.00-scale trajectory chart's 3.75 Y-axis tick (5.00, 3.75, 2.50, 1.25, 0.00).
        const progressKpiSection = page
          .locator("section")
          .filter({ hasText: /Overall GPA/i })
          .first();
        await expect(progressKpiSection).toContainText(/Needs Review/i);
        await expect(progressKpiSection).toContainText("0.00");
        await expect(progressKpiSection).not.toContainText("3.75");
        await expect(
          progressKpiSection.getByText(/Latest Term GPA/i)
        ).toBeVisible();

        const gradeSheetSection = page
          .locator("div.rounded-2xl")
          .filter({ has: page.locator("table") })
          .filter({ hasText: /View Official Grade Sheet/i })
          .first();
        await expect(gradeSheetSection).toContainText(/Physics/i);
        await expect(gradeSheetSection).toContainText("0.00");
        await expect(gradeSheetSection).not.toContainText("3.75");

        // Case B: All compulsory pass (5.00, 4.00, 4.00 -> sum=13) + 4th optional A+ (5.00 => +3.00 bonus) => (13+3)/3 = 5.00 capped (not naive 4.50)
        const hsc = makeHscCollegeSeed();
        const hscStudent = hsc.profiles![0];
        const hscTerm = hsc.examTerms![0];

        await seedDemoStorage(page, {
          ...hsc,
          seedId: "f5-t2-gpa5-bonus",
          currentUser: hscStudent,
          allStudentGrades: [
            makeStudentGrade({
              id: "hsc-g-phy",
              studentId: hscStudent.student_id!,
              studentProfileId: hscStudent.id,
              studentName: hscStudent.full_name,
              departmentId: hscStudent.department_id,
              semesterName: "HSC 1st Year",
              courseCode: "174",
              courseTitle: "Physics 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 84,
              gpa: 5.0,
              letterGrade: "A+",
              isSubmitted: true,
              examTermId: hscTerm.id,
              examTermName: hscTerm.name,
              isOptionalSubject: false,
            }),
            makeStudentGrade({
              id: "hsc-g-che",
              studentId: hscStudent.student_id!,
              studentProfileId: hscStudent.id,
              studentName: hscStudent.full_name,
              departmentId: hscStudent.department_id,
              semesterName: "HSC 1st Year",
              courseCode: "176",
              courseTitle: "Chemistry 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 74,
              gpa: 4.0,
              letterGrade: "A",
              isSubmitted: true,
              examTermId: hscTerm.id,
              examTermName: hscTerm.name,
              isOptionalSubject: false,
            }),
            makeStudentGrade({
              id: "hsc-g-ban",
              studentId: hscStudent.student_id!,
              studentProfileId: hscStudent.id,
              studentName: hscStudent.full_name,
              departmentId: hscStudent.department_id,
              semesterName: "HSC 1st Year",
              courseCode: "101",
              courseTitle: "Bangla 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 72,
              gpa: 4.0,
              letterGrade: "A",
              isSubmitted: true,
              examTermId: hscTerm.id,
              examTermName: hscTerm.name,
              isOptionalSubject: false,
            }),
            makeStudentGrade({
              id: "hsc-g-bio",
              studentId: hscStudent.student_id!,
              studentProfileId: hscStudent.id,
              studentName: hscStudent.full_name,
              departmentId: hscStudent.department_id,
              semesterName: "HSC 1st Year",
              courseCode: "178",
              courseTitle: "Biology 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 88,
              gpa: 5.0,
              letterGrade: "A+",
              isSubmitted: true,
              examTermId: hscTerm.id,
              examTermName: hscTerm.name,
              isOptionalSubject: true,
            }),
          ],
        });

        await page.goto("/dashboard/progress", { waitUntil: "load" });
        // M2 Target: 4th-subject bonus yields 5.00 (capped) instead of naive 4.50 arithmetic mean
        await expect(page.locator("body")).toContainText("5.00");
        await expect(page.locator("body")).not.toContainText("4.50");

        tracker.assertZeroErrors("F5 Tier 2 BD gpa_5 calculation");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /profile displays actual BD program/class label (no hardcoded B.Sc.) and preserves credit: 0",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ssc = makeSecondarySscSeed();
        const student = ssc.profiles![0];
        // Add Class 10 subject with credit 3 to confirm term-scoping doesn't sum whole-dept credits
        const class10Extra = makeSubject({
          id: "sub-ssc-10-extra",
          department_id: "dept-ssc-sci",
          semester_id: "sem-ssc-10",
          code: "138",
          title: "Biology",
          credit: 0,
          credit_mode: "closed",
        });

        await seedDemoStorage(page, {
          ...ssc,
          seedId: "f5-t2-profile-ssc",
          subjects: [...(ssc.subjects ?? []), class10Extra],
          currentUser: student,
          invoices: [
            makeInvoice({
              id: "inv-ssc-1",
              student_profile_id: student.id,
              student_id: student.student_id!,
              student_name: student.full_name,
              department_id: student.department_id,
              department_name: student.department_name,
              semester_name: "Class 9",
              billing_model: "monthly",
              enrolled_credits: 0,
              total_amount: 4500,
              paid_amount: 4500,
              due_amount: 0,
              status: "Paid",
            }),
          ],
        });

        await page.goto("/profile", { waitUntil: "load" });
        await expect(page.locator("body")).toContainText(student.full_name);
        await expect(page.locator("body")).toContainText(/Secondary \/ High School/i);
        await expect(page.locator("body")).toContainText(/Class 9/i);
        await expect(page.locator("body")).not.toContainText(/B\.Sc\. in/i);

        // Check /dashboard/progress header does not hardcode "Bachelor of Science" in Demo Mode
        await page.goto("/dashboard/progress", { waitUntil: "load" });
        // M2 Target: progress header & transcript must reflect actual BD program instead of hardcoded Bachelor of Science
        await expect(page.locator("body")).toContainText(/Secondary \/ High School|SSC Science/i);
        await expect(page.locator("body")).not.toContainText(
          /Bachelor of Science in Computer Science/i
        );

        tracker.assertZeroErrors("F5 Tier 2 profile dynamic label & credit 0");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: Exam Admit Card blocks ineligible student (dues + hold/attendance deficit) without fabricated Demo copy",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const base = makeUniversityUgcSeed();
        const heldStudent = makeProfile({
          ...base.profiles![0],
          academic_hold: true,
          financial_hold: true,
          hold_reason: "Attendance below 75% and unpaid semester dues",
        });

        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t2-admit-ineligible",
          profiles: [heldStudent],
          currentUser: heldStudent,
          invoices: [
            makeInvoice({
              id: "inv-f5-due",
              student_profile_id: heldStudent.id,
              student_id: heldStudent.student_id!,
              student_name: heldStudent.full_name,
              total_amount: 18500,
              paid_amount: 6500,
              due_amount: 12000,
              status: "Pending",
            }),
          ],
        });

        await page.goto("/profile?open=admit-card", { waitUntil: "load" });
        const dialog = page.getByRole("dialog");
        await expect(dialog).toBeVisible();
        await expect(dialog).toContainText(/PROVISIONAL PREVIEW/i);
        await expect(dialog).toContainText(/৳12,000 due/i);
        await expect(dialog).not.toContainText(/CLEARED FOR HALL ENTRY/i);
        await expect(dialog).not.toContainText(/All courses ≥ 86%/i);

        // Also check clean student with NO logged attendance in Demo Mode does not fabricate "All courses ≥ 86%"
        const cleanStudent = makeProfile({
          ...base.profiles![0],
          academic_hold: false,
          financial_hold: false,
        });
        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t2-admit-no-attendance",
          programs: makeBuiltInPrograms(["undergraduate"]),
          departments: [makeDepartment()],
          semesters: [makeSemester()],
          subjects: [makeSubject()],
          profiles: [cleanStudent],
          currentUser: cleanStudent,
          invoices: [
            makeInvoice({
              id: "inv-f5-paid",
              student_profile_id: cleanStudent.id,
              student_id: cleanStudent.student_id!,
              student_name: cleanStudent.full_name,
              total_amount: 18500,
              paid_amount: 18500,
              due_amount: 0,
              status: "Paid",
            }),
          ],
        });

        await page.goto("/profile?open=admit-card", { waitUntil: "load" });
        const dialogClean = page.getByRole("dialog");
        await expect(dialogClean).toBeVisible();
        // M2 Target: Admit Card must never fabricate "All courses ≥ 86%" in Demo Mode when no attendance logs exist
        await expect(dialogClean).not.toContainText(/All courses ≥ 86%/i);

        tracker.assertZeroErrors("F5 Tier 2 admit card eligibility");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /dashboard, /dashboard/progress, and /profile pass 360x844 & 1440x900 Light/Dark responsive sweep",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const base = makeUniversityUgcSeed();
        await seedDemoStorage(page, {
          ...base,
          seedId: "f5-t2-responsive",
          currentUser: base.profiles![0],
        });

        for (const route of ["/dashboard", "/dashboard/progress", "/profile"]) {
          await page.goto(route, { waitUntil: "load" });
          await assertLightAndDarkThemes(page, `F5 ${route}`, { tracker });
        }

        tracker.assertZeroErrors("F5 Tier 2 responsive light/dark");
      } finally {
        tracker.detach();
      }
    }
  );
});
