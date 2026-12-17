import { expect, test } from "@playwright/test";
import {
  assertNoHorizontalOverflow,
  attachErrorTrackers,
  waitForRoleGateReady,
} from "./fixtures/assertions";
import {
  makeDepartment,
  makeExamTerm,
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
import type { AdvisingSubmissionRecord } from "../src/lib/services/advisingService";
import type { TeacherWage } from "../src/types/admin";

test.describe("F7: Web Teacher Portal Workflows", () => {
  test(
    "Tier 1: /teacher/dashboard displays faculty KPIs, teaching schedule, and inquiries",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ugc = makeUniversityUgcSeed();
        const faculty = ugc.profiles![1];
        const todayDow = new Date().getDay();

        await seedDemoStorage(page, {
          ...ugc,
          seedId: "f7-t1-dashboard",
          currentUser: faculty,
          routines: [
            makeRoutineSlot({
              id: "rtn-f7-today",
              subject_code: "CSE101",
              subject_title: "Structured Programming",
              day_of_week: todayDow,
              teacher_id: faculty.id,
              teacher_name: faculty.full_name,
              department_name: faculty.department_name,
              semester_name: "1st Semester",
            }),
          ],
        });

        await page.goto("/teacher/dashboard", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(faculty.full_name, {
          timeout: 15_000,
        });
        await expect(page.locator("body")).toContainText(/Teaching Schedule|Today/i);
        await expect(page.locator("body")).toContainText(/Student Inquiries/i);
        await expect(page.locator("body")).toContainText(
          /Assigned Students|Active Students/i
        );

        await assertNoHorizontalOverflow(page, "/teacher/dashboard (F7 Tier 1)");
        tracker.assertZeroErrors("F7 Tier 1 teacher dashboard");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /teacher/attendance displays 6-digit backup PIN, marks Present/Late/Absent, and finalizes session",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ugc = makeUniversityUgcSeed();
        const student = ugc.profiles![0];
        const faculty = ugc.profiles![1];

        await seedDemoStorage(page, {
          ...ugc,
          seedId: "f7-t1-attendance",
          profiles: [student, faculty],
          currentUser: faculty,
        });

        await page.goto("/teacher/attendance", { waitUntil: "load" });
        await expect(page.locator("body")).toContainText(/Live Attendance Check-In/i, {
          timeout: 15_000,
        });
        await expect(page.locator("body")).toContainText(/6-digit backup PIN/i);
        await expect(page.locator("body")).toContainText(/\d{3}\s*-\s*\d{3}/);

        // M2 Target: local-sandbox roster populates from approved department student profiles
        await expect(page.locator("body")).toContainText(student.full_name);
        await page.getByRole("button", { name: /^Present$/i }).first().click();
        await page.getByRole("button", { name: /Save & Finalize Attendance/i }).click();
        await expect(page.locator("body")).toContainText(
          /Session Finalized & Synced/i
        );

        await assertNoHorizontalOverflow(page, "/teacher/attendance (F7 Tier 1)");
        tracker.assertZeroErrors("F7 Tier 1 teacher attendance");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /teacher/grades enters marks and submits evaluation to Registrar",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ugc = makeUniversityUgcSeed();
        const student = ugc.profiles![0];
        const faculty = ugc.profiles![1];

        await seedDemoStorage(page, {
          ...ugc,
          seedId: "f7-t1-grades",
          profiles: [student, faculty],
          currentUser: faculty,
        });

        await page.goto("/teacher/grades", { waitUntil: "load" });
        await expect(page.locator("body")).toContainText(/UGC · CGPA 4\.00/i);

        // M2 Target: student roster rows populate from profiles/advising in local-sandbox
        const quizInput = page.getByLabel(
          new RegExp(`Quiz score for ${student.full_name}`, "i")
        );
        await quizInput.waitFor({ state: "visible" });
        await quizInput.fill("9");

        const finalInput = page.getByLabel(
          new RegExp(`Final exam score for ${student.full_name}`, "i")
        );
        await finalInput.fill("35");

        await page.getByRole("button", { name: /Lock & Submit to Registrar/i }).click();
        const modal = page.getByRole("dialog");
        await expect(modal).toContainText(/Submit Marks to Registrar/i);
        await modal.getByRole("button", { name: /Confirm & Transmit Marks/i }).click();
        await expect(page.locator("body")).toContainText(/Evaluation Finalized/i);

        await assertNoHorizontalOverflow(page, "/teacher/grades (F7 Tier 1)");
        tracker.assertZeroErrors("F7 Tier 1 teacher grades");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /teacher/advising reviews pending queue (request revision & approve/enroll)",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ugc = makeUniversityUgcSeed();
        const faculty = ugc.profiles![1];
        const student = ugc.profiles![0];

        const submissions: AdvisingSubmissionRecord[] = [
          {
            id: "adv-f7-1",
            studentId: student.student_id!,
            studentName: student.full_name,
            departmentCode: "CSE",
            semesterName: "1st Semester",
            cgpa: 3.85,
            maxCredits: 21,
            items: [
              {
                courseCode: "CSE201",
                sectionId: "cse201-sec-a",
                addedAt: "2026-06-01T09:00:00.000Z",
              },
            ],
            status: "submitted",
            submittedAt: "2026-06-01T09:00:00.000Z",
          },
          {
            id: "adv-f7-2",
            studentId: "26-CSE-1002",
            studentName: "Nusrat Jahan",
            departmentCode: "CSE",
            semesterName: "1st Semester",
            cgpa: 3.6,
            maxCredits: 18,
            items: [
              {
                courseCode: "CSE205",
                sectionId: "cse205-sec-a",
                addedAt: "2026-06-01T09:00:00.000Z",
              },
            ],
            status: "submitted",
            submittedAt: "2026-06-01T09:00:00.000Z",
          },
        ];

        const term = ugc.examTerms![0];
        await seedDemoStorage(page, {
          ...ugc,
          seedId: "f7-t1-advising-queue",
          currentUser: faculty,
          advisingSubmissions: submissions,
          allStudentGrades: [
            makeStudentGrade({
              id: "grade-f7-prereq-cse101",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-cse",
              semesterName: "1st Semester",
              courseCode: "CSE101",
              courseTitle: "Structured Programming",
              credits: 3,
              total: 88,
              gpa: 4.0,
              letterGrade: "A+",
              isSubmitted: true,
              examTermId: term.id,
              examTermName: term.name,
            }),
          ],
        });

        await page.goto("/teacher/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(/Course Advising Approvals/i, {
          timeout: 15_000,
        });
        await expect(page.locator("body")).toContainText(student.full_name);
        await expect(page.locator("body")).toContainText("Nusrat Jahan");

        // Approve first plan
        await page.getByRole("button", { name: /Approve & Enroll/i }).first().click();
        await expect(page.locator("body")).toContainText(/Approved & Enrolled/i);

        // Request revision on second plan
        await page.getByRole("button", { name: /Return for Revision/i }).first().click();
        await page
          .getByPlaceholder(/Please swap/i)
          .fill("Please take CSE201 before CSE205.");
        await page.getByRole("button", { name: /Send Revision Request/i }).click();
        await expect(page.locator("body")).toContainText(/Revision Requested/i);

        await assertNoHorizontalOverflow(page, "/teacher/advising (F7 Tier 1)");
        tracker.assertZeroErrors("F7 Tier 1 teacher advising");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /teacher/notices creates notice and /teacher/assignments & /teacher/materials render cleanly",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ugc = makeUniversityUgcSeed();
        const faculty = ugc.profiles![1];

        await seedDemoStorage(page, {
          ...ugc,
          seedId: "f7-t1-notices-asg-mat",
          currentUser: faculty,
        });

        await page.goto("/teacher/notices", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(/Official Notices & Circulars/i, {
          timeout: 15_000,
        });
        await page.getByRole("button", { name: /Publish Notice/i }).click();
        const modal = page.getByRole("dialog");
        await modal.locator("#tch-notice-title").fill("CSE101 Lab Quiz Next Sunday");
        await modal
          .locator("#tch-notice-body")
          .fill("Please bring your printed lab sheets at 9:00 AM.");
        await modal.getByRole("button", { name: /Publish Notice/i }).click();

        await expect(page.locator("body")).toContainText("CSE101 Lab Quiz Next Sunday");
        await assertNoHorizontalOverflow(page, "/teacher/notices (F7 Tier 1)");

        await page.goto("/teacher/assignments", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(
          /Assignments & Lab Evaluations/i,
          { timeout: 15_000 }
        );
        await expect(
          page.getByRole("button", { name: /New Assignment/i })
        ).toBeVisible();
        await assertNoHorizontalOverflow(page, "/teacher/assignments (F7 Tier 1)");

        await page.goto("/teacher/materials", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(
          /Course Materials & Lecture Handouts/i,
          { timeout: 15_000 }
        );
        await expect(
          page.getByRole("button", { name: /Upload New Document/i }).first()
        ).toBeVisible();
        await assertNoHorizontalOverflow(page, "/teacher/materials (F7 Tier 1)");

        tracker.assertZeroErrors("F7 Tier 1 notices, assignments, materials");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /teacher/grades supports non-lab BD assessment split (practicalMax=0, cqMax=70) & preserves credit: 0",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ssc = makeSecondarySscSeed();
        const student = ssc.profiles![0];
        const teacher = ssc.profiles![1];

        await seedDemoStorage(page, {
          ...ssc,
          seedId: "f7-t2-nonlab-bd",
          currentUser: teacher,
        });

        await page.goto("/teacher/grades", { waitUntil: "load" });
        await expect(page.locator("body")).toContainText(/BD Board · GPA 5\.00/i);

        // M2 Target: non-lab Theory BD subject (101 Bangla) uses NCTB Theory (MCQ 30 / CQ 70) with classTest=0 and practical=0
        await expect(page.locator("body")).toContainText(/CQ \/ Written \(0-70\)/i);
        const cqInput = page.getByLabel(
          new RegExp(`CQ Written score for ${student.full_name}`, "i")
        );
        await cqInput.waitFor({ state: "visible" });

        // Explicitly assert both zero-weight inputs are omitted from the DOM
        await expect(
          page.getByLabel(new RegExp(`Class Test score for ${student.full_name}`, "i"))
        ).toHaveCount(0);
        await expect(
          page.getByLabel(new RegExp(`Practical score for ${student.full_name}`, "i"))
        ).toHaveCount(0);

        await cqInput.fill("68");

        const mcqInput = page.getByLabel(
          new RegExp(`MCQ score for ${student.full_name}`, "i")
        );
        await mcqInput.fill("22");

        // Total = 68 + 22 = 90 -> A+ (5.00) without failing Practical
        await expect(page.locator("body")).toContainText("90.0");
        await expect(page.locator("body")).toContainText("5.00");

        // Submit and verify localStorage preserved credit: 0 (not coerced to 3)
        await page.getByRole("button", { name: /Lock & Submit to Registrar/i }).click();
        await page
          .getByRole("dialog")
          .getByRole("button", { name: /Confirm & Transmit Marks/i })
          .click();

        const storedCredits = await page.evaluate(() => {
          const raw = localStorage.getItem("unicampus:all-student-grades");
          const parsed = raw ? (JSON.parse(raw) as Array<{ credits: number }>) : [];
          return parsed[0]?.credits;
        });
        // M2 Target: credit 0 preserved (not 3)
        expect(storedCredits).toBe(0);

        tracker.assertZeroErrors("F7 Tier 2 non-lab BD split & credit 0");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /teacher/routine respects adminSettings.weeklyHolidays (hides Fri/Sat, shows Sun-Thu)",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ssc = makeSecondarySscSeed();
        const teacher = ssc.profiles![1];

        await seedDemoStorage(page, {
          ...ssc,
          seedId: "f7-t2-routine-holidays",
          currentUser: teacher,
          settings: {
            weeklyHolidays: ["Fri", "Sat"],
          },
        });

        await page.goto("/teacher/routine", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(
          /Teaching Timetable & Office Hours/i,
          { timeout: 15_000 }
        );
        // M2 Target: Sun-Thu working days visible, Saturday & Friday hidden per weeklyHolidays: ["Fri", "Sat"]
        await expect(page.getByRole("tab", { name: /Sunday/i })).toBeVisible();
        await expect(page.getByRole("tab", { name: /Thursday/i })).toBeVisible();
        await expect(page.getByRole("tab", { name: /Saturday/i })).toHaveCount(0);
        await expect(page.getByRole("tab", { name: /Friday/i })).toHaveCount(0);

        tracker.assertZeroErrors("F7 Tier 2 teacher routine weekly holidays");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /teacher/payroll dynamically computes YTD and current-month wage for 2027+ (not locked on November 2026)",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ugc = makeUniversityUgcSeed();
        const faculty = ugc.profiles![1];
        const wages2027: TeacherWage[] = [
          {
            id: "wage-2027-jan",
            teacher_id: faculty.id,
            teacher_name: faculty.full_name,
            teacher_code: faculty.teacher_code ?? "FAC-001",
            department_name: faculty.department_name ?? "Computer Science & Engineering",
            month: "January 2027",
            base_amount: 65000,
            allowances: 15000,
            deductions: 2000,
            net_amount: 78000,
            status: "Disbursed",
            payment_method: "Bank Transfer",
            transaction_id: "TXN-WAGE-2027-01",
            disbursed_at: "2027-01-31T10:00:00.000Z",
          },
          {
            id: "wage-2027-feb",
            teacher_id: faculty.id,
            teacher_name: faculty.full_name,
            teacher_code: faculty.teacher_code ?? "FAC-001",
            department_name: faculty.department_name ?? "Computer Science & Engineering",
            month: "February 2027",
            base_amount: 65000,
            allowances: 15000,
            deductions: 2000,
            net_amount: 78000,
            status: "Disbursed",
            payment_method: "Bank Transfer",
            transaction_id: "TXN-WAGE-2027-02",
            disbursed_at: "2027-02-28T10:00:00.000Z",
          },
        ];

        await seedDemoStorage(page, {
          ...ugc,
          seedId: "f7-t2-payroll-2027",
          currentUser: faculty,
          wages: wages2027,
        });

        await page.goto("/teacher/payroll", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(
          /Payroll & Salary Disbursements/i,
          { timeout: 15_000 }
        );
        // M2 Target: YTD total must dynamically compute 2027 wages (156,000), not filter exclusively on "2026"
        await expect(page.locator("body")).toContainText(/156,000/);
        await expect(page.locator("body")).toContainText(/February 2027/i);
        await expect(page.locator("body")).not.toContainText(/\(2026\)/);

        tracker.assertZeroErrors("F7 Tier 2 teacher payroll dynamic year");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /teacher/notices filters out Draft and Archived notices",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ugc = makeUniversityUgcSeed();
        const faculty = ugc.profiles![1];

        await seedDemoStorage(page, {
          ...ugc,
          seedId: "f7-t2-notices-status",
          currentUser: faculty,
          notices: [
            makeNotice({
              id: "not-f7-pub",
              title: "Published Faculty Senate Notice",
              target_role: "teacher",
              department_id: faculty.department_id,
              department_name: faculty.department_name,
              status: "Published",
            }),
            makeNotice({
              id: "not-f7-draft",
              title: "Secret Draft Faculty Memo",
              target_role: "teacher",
              department_id: faculty.department_id,
              department_name: faculty.department_name,
              status: "Draft",
            }),
            makeNotice({
              id: "not-f7-arch",
              title: "Old Archived Faculty Circular",
              target_role: "teacher",
              department_id: faculty.department_id,
              department_name: faculty.department_name,
              status: "Archived",
            }),
          ],
        });

        await page.goto("/teacher/notices", { waitUntil: "load" });
        await expect(page.locator("body")).toContainText(
          "Published Faculty Senate Notice"
        );
        // M2 Target: Draft and Archived notices must be excluded from teacher feed
        await expect(page.locator("body")).not.toContainText(
          "Secret Draft Faculty Memo"
        );
        await expect(page.locator("body")).not.toContainText(
          "Old Archived Faculty Circular"
        );

        tracker.assertZeroErrors("F7 Tier 2 teacher notices status filter");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: Teacher pages pass programs to resolveFacultyIdentity so gpa_5 designation & scale resolve accurately",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ssc = makeSecondarySscSeed();
        const teacher = makeProfile({
          ...ssc.profiles![1],
          teacher_qualifications: {
            designation: "Assistant Teacher",
            employment_type: "Full-Time",
            experience_years: "6",
            specialization: "Physics",
            highest_degree: "M.Sc.",
            undergrad_degree: "B.Sc.",
            undergrad_university: "DU",
            undergrad_year: "2018",
            undergrad_cgpa: "3.75",
            postgrad_degree: "",
            postgrad_university: "",
            postgrad_year: "",
            cv_filename: "",
            certificate_filename: "",
          },
        });

        await seedDemoStorage(page, {
          ...ssc,
          seedId: "f7-t2-faculty-programs",
          profiles: [ssc.profiles![0], teacher],
          currentUser: teacher,
          examTerms: [
            makeExamTerm({
              id: "term-ssc-1",
              program_id: "prog-secondary-ssc",
              program_slug: "secondary_ssc",
              name: "Annual Exam 2026",
            }),
          ],
          semesters: [
            makeSemester({
              id: "sem-ssc-9",
              department_id: "dept-ssc-sci",
              name: "Class 9",
            }),
          ],
          subjects: [
            makeSubject({
              id: "sub-ssc-phy",
              department_id: "dept-ssc-sci",
              semester_id: "sem-ssc-9",
              code: "136",
              title: "Physics",
              credit: 0,
              assigned_teacher_id: teacher.id,
              assigned_teacher_name: teacher.full_name,
            }),
          ],
          departments: [
            makeDepartment({
              id: "dept-ssc-sci",
              program_id: "prog-secondary-ssc",
              name: "SSC Science",
              code: "SSC-SCI",
              credit_mode: "closed",
            }),
          ],
        });

        await page.goto("/teacher/dashboard", { waitUntil: "load" });
        await expect(page.locator("body")).toContainText("Assistant Teacher");
        // M2 Target: school-tier faculty should not be labeled with university "Course" / "Professor" defaults when programs are passed
        await expect(page.locator("body")).toContainText("SSC Science");

        await page.goto("/teacher/payroll", { waitUntil: "load" });
        await expect(page.locator("body")).toContainText("Assistant Teacher");

        tracker.assertZeroErrors("F7 Tier 2 teacher pages program resolution");
      } finally {
        tracker.detach();
      }
    }
  );
});
