import { expect, test } from "@playwright/test";
import {
  assertNoHorizontalOverflow,
  attachErrorTrackers,
  waitForRoleGateReady,
} from "./fixtures/assertions";
import {
  makeBuiltInPrograms,
  makeDepartment,
  makeExamTerm,
  makePrimarySchoolSeed,
  makeProfile,
  makeRoutineSlot,
  makeSecondarySscSeed,
  makeSemester,
  makeStudentGrade,
  makeSubject,
  seedDemoStorage,
  skipIfSupabaseLive,
} from "./fixtures/demo-seed";

function buildOpenAdvisingSeed(overrides?: {
  seedId?: string;
  minCredits?: number;
  maxCredits?: number;
  honorMaxCredits?: number;
  academicHold?: boolean;
  financialHold?: boolean;
  maintenanceMode?: boolean;
  includePrereqGrade?: boolean;
  includeClash?: boolean;
}) {
  const prog = makeBuiltInPrograms(["undergraduate"]).find(
    (p) => p.slug === "undergraduate"
  )!;
  const customizedProg = {
    ...prog,
    default_credit_mode: "open" as const,
    min_credits: overrides?.minCredits ?? 6,
    max_credits: overrides?.maxCredits ?? 9,
    honor_max_credits: overrides?.honorMaxCredits ?? 12,
  };
  const dept = makeDepartment({
    id: "dept-cse",
    program_id: customizedProg.id,
    name: "Computer Science & Engineering",
    code: "CSE",
    credit_mode: "open",
    min_credits: customizedProg.min_credits,
    max_credits: customizedProg.max_credits,
  });
  const sem2 = makeSemester({
    id: "sem-cse-2",
    department_id: dept.id,
    name: "2nd Semester",
    order_index: 2,
  });
  const subjects = [
    makeSubject({
      id: "sub-cse-201",
      department_id: dept.id,
      semester_id: sem2.id,
      code: "CSE201",
      title: "Data Structures",
      credit: 3,
      type: "Theory",
      credit_mode: "open",
      prerequisites: ["CSE101"],
    }),
    makeSubject({
      id: "sub-cse-205",
      department_id: dept.id,
      semester_id: sem2.id,
      code: "CSE205",
      title: "Discrete Mathematics",
      credit: 3,
      type: "Theory",
      credit_mode: "open",
      prerequisites: [],
    }),
    makeSubject({
      id: "sub-cse-207",
      department_id: dept.id,
      semester_id: sem2.id,
      code: "CSE207",
      title: "Digital Logic Design",
      credit: 3,
      type: "Theory",
      credit_mode: "open",
      prerequisites: [],
    }),
    makeSubject({
      id: "sub-cse-209",
      department_id: dept.id,
      semester_id: sem2.id,
      code: "CSE209",
      title: "Algorithms",
      credit: 3,
      type: "Theory",
      credit_mode: "open",
      prerequisites: [],
    }),
  ];

  const routines = [
    makeRoutineSlot({
      id: "rtn-adv-201-a",
      subject_code: "CSE201",
      subject_title: "Data Structures",
      day_of_week: 0,
      start_time: "09:00 AM",
      end_time: "10:30 AM",
      room: "AB-301",
      section: "Section A",
      department_name: dept.name,
      semester_name: sem2.name,
    }),
    makeRoutineSlot({
      id: "rtn-adv-205-a",
      subject_code: "CSE205",
      subject_title: "Discrete Mathematics",
      day_of_week: 1,
      start_time: "11:00 AM",
      end_time: "12:30 PM",
      room: "AB-302",
      section: "Section A",
      department_name: dept.name,
      semester_name: sem2.name,
    }),
    makeRoutineSlot({
      id: "rtn-adv-207-a",
      subject_code: "CSE207",
      subject_title: "Digital Logic Design",
      day_of_week: overrides?.includeClash ? 0 : 2,
      start_time: overrides?.includeClash ? "09:30 AM" : "02:00 PM",
      end_time: overrides?.includeClash ? "11:00 AM" : "03:30 PM",
      room: "AB-303",
      section: "Section A",
      department_name: dept.name,
      semester_name: sem2.name,
    }),
    makeRoutineSlot({
      id: "rtn-adv-209-a",
      subject_code: "CSE209",
      subject_title: "Algorithms",
      day_of_week: 3,
      start_time: "09:00 AM",
      end_time: "10:30 AM",
      room: "AB-304",
      section: "Section A",
      department_name: dept.name,
      semester_name: sem2.name,
    }),
  ];

  const student = makeProfile({
    id: "stu-adv-1",
    full_name: "Tariq Hasan",
    email: "tariq.cse@institution.edu",
    role: "student",
    program_id: customizedProg.id,
    program_name: customizedProg.name,
    department_id: dept.id,
    department_name: dept.name,
    semester_id: sem2.id,
    semester_name: sem2.name,
    student_id: "26-CSE-1001",
    academic_hold: overrides?.academicHold ?? false,
    financial_hold: overrides?.financialHold ?? false,
  });

  const peer1 = makeProfile({
    id: "stu-peer-1",
    full_name: "Nusrat Jahan",
    email: "nusrat.cse@institution.edu",
    role: "student",
    program_id: customizedProg.id,
    program_name: customizedProg.name,
    department_id: dept.id,
    department_name: dept.name,
    semester_id: sem2.id,
    semester_name: sem2.name,
    student_id: "26-CSE-1002",
    section_name: "Section A",
    is_approved: true,
    account_status: "active",
  });

  const peer2 = makeProfile({
    id: "stu-peer-2",
    full_name: "Sabbir Ahmed",
    email: "sabbir.eee@institution.edu",
    role: "student",
    program_id: customizedProg.id,
    program_name: customizedProg.name,
    department_id: "dept-eee",
    department_name: "Electrical & Electronic Engineering",
    semester_id: sem2.id,
    semester_name: sem2.name,
    student_id: "26-EEE-1003",
    section_name: "Section B",
    is_approved: true,
    account_status: "active",
  });

  const grades =
    overrides?.includePrereqGrade === false
      ? []
      : [
          makeStudentGrade({
            id: "grade-prereq-101",
            studentId: student.student_id!,
            studentProfileId: student.id,
            studentName: student.full_name,
            departmentId: dept.id,
            semesterName: "1st Semester",
            courseCode: "CSE101",
            courseTitle: "Structured Programming",
            credits: 3,
            total: 88,
            gpa: 4.0,
            letterGrade: "A+",
            isSubmitted: true,
          }),
        ];

  return {
    seedId: overrides?.seedId ?? "f6-open-advising",
    programs: [customizedProg],
    departments: [dept],
    semesters: [sem2],
    subjects,
    routines,
    profiles: [student, peer1, peer2],
    examTerms: grades.length > 0 ? [makeExamTerm()] : [],
    allStudentGrades: grades,
    currentUser: student,
    settings: overrides?.maintenanceMode ? { maintenanceMode: true } : undefined,
  };
}

test.describe("F6: Web Course Advising & Batch Directory", () => {
  test(
    "Tier 1: Open-credit university /advising selects courses and adds/removes from Registration Basket",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, buildOpenAdvisingSeed({ seedId: "f6-t1-add-remove" }));
        await page.goto("/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);

        await expect(page.locator("h1")).toContainText(
          /Course Advising & Pre-Registration Studio/i,
          { timeout: 15_000 }
        );
        // M2 Target: local-sandbox /advising renders offerings from seeded subjects & routines
        await expect(page.locator("body")).toContainText("CSE201");
        await expect(page.locator("body")).toContainText("CSE205");

        const addButtons = page.getByRole("button", { name: /Add to Plan/i });
        await addButtons.first().click();
        await expect(page.locator("body")).toContainText(/1 course selected/i);

        await page.getByRole("button", { name: /^Remove CSE201$/i }).click();
        await expect(page.locator("body")).toContainText(/No courses selected yet/i);

        await assertNoHorizontalOverflow(page, "/advising (F6 Tier 1)");
        tracker.assertZeroErrors("F6 Tier 1 advising add/remove");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /advising submits valid course plan for advisor approval and displays Advising Slip",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(
          page,
          buildOpenAdvisingSeed({ seedId: "f6-t1-submit", minCredits: 6, maxCredits: 12 })
        );
        await page.goto("/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);

        // M2 Target: seeded open-credit offerings available in local-sandbox
        await expect(page.locator("body")).toContainText("CSE201");
        const addButtons = page.getByRole("button", { name: /Add to Plan/i });
        await addButtons.nth(0).click();
        await addButtons.nth(0).click();

        const submitBtn = page.getByRole("button", {
          name: /Submit Registration Plan/i,
        });
        await expect(submitBtn).toBeEnabled();
        await submitBtn.click();

        const confirmDialog = page.getByRole("dialog");
        await expect(confirmDialog).toContainText(
          /Confirm Course Registration Submission/i
        );
        await confirmDialog.getByRole("checkbox").check();
        await confirmDialog
          .getByRole("button", { name: /Confirm & Send to Advisor/i })
          .click();

        await expect(page.locator("body")).toContainText(/Plan Submitted to Advisor/i);
        await page.getByRole("button", { name: /View \/ Print Advising Slip/i }).click();
        await expect(page.getByRole("dialog")).toContainText(
          /Official Course Advising Slip/i
        );

        tracker.assertZeroErrors("F6 Tier 1 advising submit & slip");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: Primary/School (credit_mode: closed) renders FixedCurriculumView (My Subjects)",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const primary = makePrimarySchoolSeed();
        const student = primary.profiles![0];

        await seedDemoStorage(page, {
          ...primary,
          seedId: "f6-t1-closed-primary",
          currentUser: student,
        });

        await page.goto("/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(/My Subjects/i, {
          timeout: 15_000,
        });
        await expect(page.locator("body")).toContainText(
          /Fixed curriculum:.*auto-enrolled|Closed-Credit Auto-Enrollment Active/i
        );
        // M2 Target: FixedCurriculumView displays seeded school subjects in local-sandbox
        await expect(page.locator("body")).toContainText("Amar Bangla Boi");
        await expect(page.locator("body")).toContainText("PRI-BAN-5");

        await assertNoHorizontalOverflow(page, "/advising closed primary (F6 Tier 1)");
        tracker.assertZeroErrors("F6 Tier 1 closed curriculum");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /students peer batch directory searches, filters by tab, and resets",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, buildOpenAdvisingSeed({ seedId: "f6-t1-students-search" }));
        await page.goto("/students", { waitUntil: "load" });
        await waitForRoleGateReady(page);

        await expect(page.locator("h1")).toContainText(/Student Peers & Directory/i, {
          timeout: 15_000,
        });
        // M2 Target: peer cards render from seeded profiles in local-sandbox
        await expect(page.locator("body")).toContainText("Nusrat Jahan");
        await expect(page.locator("body")).toContainText("Sabbir Ahmed");

        const searchInput = page.getByPlaceholder(/Search by name, ID, or department/i);
        await searchInput.fill("Nusrat");
        await expect(page.locator("body")).toContainText("Nusrat Jahan");
        await expect(page.locator("body")).not.toContainText("Sabbir Ahmed");

        await page.getByRole("button", { name: /Clear search/i }).click();
        await expect(page.locator("body")).toContainText("Sabbir Ahmed");

        await assertNoHorizontalOverflow(page, "/students (F6 Tier 1)");
        tracker.assertZeroErrors("F6 Tier 1 students search");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 1: /students opens peer detail modal and exports filtered CSV",
    { tag: "@tier1" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, buildOpenAdvisingSeed({ seedId: "f6-t1-students-modal-csv" }));
        await page.goto("/students", { waitUntil: "load" });
        await waitForRoleGateReady(page);

        // M2 Target: peer card detail button available for seeded peer
        const detailsBtn = page.getByRole("button", { name: /Details for Nusrat Jahan/i });
        await detailsBtn.waitFor({ state: "visible" });
        await detailsBtn.click();

        const dialog = page.getByRole("dialog");
        await expect(dialog).toBeVisible();
        await expect(dialog).toContainText("Nusrat Jahan");
        await expect(dialog).toContainText("26-CSE-1002");
        await dialog.getByRole("button", { name: /^Close$/i }).click();
        await expect(dialog).toBeHidden();

        const downloadPromise = page.waitForEvent("download");
        await page.getByRole("button", { name: /Export CSV/i }).click();
        const download = await downloadPromise;
        expect(download.suggestedFilename()).toMatch(/^unicampus_peers_.*\.csv$/);

        tracker.assertZeroErrors("F6 Tier 1 students modal & CSV");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /advising detects schedule clash and blocks plan submission",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(
          page,
          buildOpenAdvisingSeed({
            seedId: "f6-t2-clash",
            minCredits: 3,
            maxCredits: 12,
            includeClash: true,
          })
        );
        await page.goto("/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);

        // M2 Target: CSE201 (Sun 09:00-10:30) clashes with CSE207 (Sun 09:30-11:00)
        await expect(page.locator("body")).toContainText("CSE201");
        await expect(page.locator("body")).toContainText("CSE207");

        // Add CSE201 and CSE207
        const cards = page.locator("div").filter({ hasText: /CSE201/ });
        await expect(cards.first()).toBeVisible();
        const addButtons = page.getByRole("button", { name: /Add to Plan/i });
        await addButtons.nth(0).click();
        await addButtons.nth(1).click();

        await expect(page.locator("body")).toContainText(
          /Timetable Schedule Clash Detected/i
        );
        await expect(
          page.getByRole("button", { name: /Submit Registration Plan/i })
        ).toBeDisabled();

        tracker.assertZeroErrors("F6 Tier 2 schedule clash block");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /advising enforces program/dept min_credits/max_credits and forwards live CGPA",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(
          page,
          buildOpenAdvisingSeed({
            seedId: "f6-t2-caps-cgpa",
            minCredits: 6,
            maxCredits: 9,
            honorMaxCredits: 12,
          })
        );
        await page.goto("/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);

        // M2 Target: live CGPA (4.00 >= 3.75) forwarded in local-sandbox -> Academic Exemption Active & 6.0-9.0 Cr bounds
        await expect(page.locator("body")).toContainText(/4\.00/, { timeout: 15_000 });
        await expect(page.locator("body")).toContainText(/Academic Exemption Active/i);
        await expect(page.locator("body")).toContainText(/Min:\s*6 Cr/i);
        await expect(page.locator("body")).toContainText(/Regular cap:\s*9 Cr/i);

        // Selecting only 3 Cr (below min 6) keeps submit disabled & warns
        await page.getByRole("button", { name: /Add to Plan/i }).first().click();
        await expect(page.locator("body")).toContainText(/Minimum load is 6\.0 Credits/i);
        await expect(
          page.getByRole("button", { name: /Submit Registration Plan/i })
        ).toBeDisabled();

        tracker.assertZeroErrors("F6 Tier 2 credit bounds & live CGPA");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /advising blocks enrollment under academic_hold, financial_hold, and maintenanceMode",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        // Academic + Financial Hold
        await seedDemoStorage(
          page,
          buildOpenAdvisingSeed({
            seedId: "f6-t2-holds",
            academicHold: true,
            financialHold: true,
          })
        );
        await page.goto("/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("body")).toContainText(
          /Academic & Financial Hold/i
        );
        await expect(page.locator("body")).toContainText(
          /Course Advising & Registration Blocked/i
        );
        await expect(
          page.getByRole("button", { name: /Submit Registration Plan/i })
        ).toBeDisabled();

        // Maintenance mode lockdown
        await seedDemoStorage(
          page,
          buildOpenAdvisingSeed({
            seedId: "f6-t2-maintenance",
            maintenanceMode: true,
          })
        );
        await page.goto("/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByText(/Campus Maintenance Lockdown/i).first()
        ).toBeVisible({ timeout: 10_000 });
        await expect(page.getByText(/^Read-Only$/i).first()).toBeVisible();
        await expect(page.locator("body")).toContainText("CSE201");
        const maintAddBtn = page.getByRole("button", { name: /Add to Plan/i }).first();
        await expect(maintAddBtn).toBeVisible({ timeout: 10_000 });
        await expect(maintAddBtn).toBeDisabled();
        await expect(
          page.getByRole("button", { name: /Submit Registration Plan/i })
        ).toBeDisabled();

        tracker.assertZeroErrors("F6 Tier 2 hold & maintenance lockdown");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /advising preserves credit: 0 subjects without 0 || 3 coercion",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ssc = makeSecondarySscSeed();
        const student = ssc.profiles![0];
        await seedDemoStorage(page, {
          ...ssc,
          seedId: "f6-t2-zero-credit",
          currentUser: student,
        });

        await page.goto("/advising", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(/My Subjects/i, {
          timeout: 15_000,
        });
        // M2 Target: FixedCurriculumView must render school subjects and must NEVER display 3.0 Credits for credit: 0 subjects
        await expect(page.locator("body")).toContainText("Bangla 1st Paper");
        await expect(page.locator("body")).not.toContainText(/3\.0 Credits/i);

        tracker.assertZeroErrors("F6 Tier 2 zero credit preservation");
      } finally {
        tracker.detach();
      }
    }
  );

  test(
    "Tier 2: /students is accessible to Faculty and displays dynamic program/class label (not hardcoded 6th Sem)",
    { tag: "@tier2" },
    async ({ page }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const ssc = makeSecondarySscSeed();
        const teacher = ssc.profiles![1];
        const student = ssc.profiles![0];
        const peerSsc = makeProfile({
          ...student,
          id: "stu-ssc-peer-2",
          full_name: "Mehedi Hasan",
          email: "mehedi.ssc@institution.edu",
          student_id: "SSC-26-015",
          semester_name: "Class 9",
          section_name: "Section A",
        });

        await seedDemoStorage(page, {
          ...ssc,
          seedId: "f6-t2-students-faculty-dynamic",
          profiles: [student, peerSsc, teacher],
          currentUser: teacher,
        });

        await page.goto("/students", { waitUntil: "load" });
        await waitForRoleGateReady(page);
        await expect(page.locator("h1")).toContainText(/Student (Peers & )?Directory/i, {
          timeout: 15_000,
        });
        await expect(page.locator("body")).not.toContainText(/Access Restricted/i);
        // M2 Target: must render dynamic semester/class label ("Class 9") and must NOT hardcode "6th Sem" or "3rd Year · 6th Semester Batch Directory"
        await expect(page.locator("body")).toContainText("Mehedi Hasan");
        await expect(page.locator("body")).toContainText("Class 9");
        await expect(page.locator("body")).not.toContainText(/6th Sem/i);

        tracker.assertZeroErrors("F6 Tier 2 students faculty & dynamic labels");
      } finally {
        tracker.detach();
      }
    }
  );
});
