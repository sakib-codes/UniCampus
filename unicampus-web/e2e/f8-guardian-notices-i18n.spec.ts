import { test, expect } from "@playwright/test";
import {
  attachErrorTrackers,
  assertLightAndDarkThemes,
  assertNoHorizontalOverflow,
  waitForRoleGateReady,
} from "./fixtures/assertions";
import {
  BD_STORAGE_KEYS,
  applyDemoStorageNow,
  getRuntimeMode,
  makeAbsentAlert,
  makeDepartment,
  makeExamTerm,
  makeGuardianDemoSeed,
  makeNotice,
  makeProfile,
  makeProgram,
  makeSemester,
  makeStudentGrade,
  seedDemoStorage,
  skipIfSupabaseLive,
} from "./fixtures/demo-seed";

const E2E_GUARDIAN_PHONE = "01711223344";

test.describe("F8 — Web Guardian, Notices & Portal-Wide i18n (@tier1)", () => {
  test("@tier1 guardian Demo Mode lookup displays profile, dues, attendance & published results", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const child = seed.profiles![0];
      const pubTerm = makeExamTerm({
        id: "term-guardian-pub-2026",
        name: "Fall 2026 Final",
        is_published: true,
      });
      await seedDemoStorage(page, {
        ...seed,
        examTerms: [pubTerm],
        allStudentGrades: [
          makeStudentGrade({
            id: "g-guardian-1",
            studentId: child.student_id!,
            studentProfileId: child.id,
            studentName: child.full_name,
            departmentId: child.department_id,
            semesterName: "1st Semester",
            courseCode: "CSE101",
            courseTitle: "Structured Programming",
            credits: 3,
            total: 88,
            gpa: 4.0,
            letterGrade: "A+",
            isSubmitted: true,
            examTermId: pubTerm.id,
            examTermName: pubTerm.name,
          }),
        ],
      });

      const firstWithPhone = seed.profiles?.find(
        (p) => p.father_phone || p.mother_phone || p.emergency_phone
      );
      const targetPhone =
        firstWithPhone?.father_phone ??
        firstWithPhone?.mother_phone ??
        firstWithPhone?.emergency_phone ??
        E2E_GUARDIAN_PHONE;

      await page.goto("/guardian");
      const phoneInput = page.locator('input[type="tel"]').first();
      await expect(phoneInput).toBeVisible({ timeout: 15_000 });
      await phoneInput.fill(targetPhone);
      await page.getByRole("button", { name: /View Student/i }).click();

      await expect(page.getByText(/Student Profile/i).first()).toBeVisible({
        timeout: 15_000,
      });
      await expect(
        page.getByText(/Outstanding Tuition Dues/i).first()
      ).toBeVisible();
      await expect(page.getByText(/৳/).first()).toBeVisible();

      await expect(
        page.getByText(/Attendance Overview|Attendance Rate/i).first()
      ).toBeVisible();
      await expect(page.getByText(/\d+%/).first()).toBeVisible();
      await expect(
        page.getByText(/Published Exam Results/i).first()
      ).toBeVisible();
      await expect(
        page
          .locator("table")
          .filter({ hasText: /Course|Subject|GPA|Grade/i })
          .first()
      ).toBeVisible();

      tracker.assertZeroErrors("F8 T1 guardian lookup");
    } finally {
      tracker.detach();
    }
  });

  test("@tier1 guardian sibling switcher & alert Acknowledge persists across reload", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const firstWithPhone = seed.profiles?.find(
        (p) => p.father_phone || p.mother_phone || p.emergency_phone
      );
      const targetPhone =
        firstWithPhone?.father_phone ??
        firstWithPhone?.mother_phone ??
        firstWithPhone?.emergency_phone ??
        E2E_GUARDIAN_PHONE;

      const sibling1 = makeProfile({
        id: "e2e-sib-1",
        full_name: "Nadia Rahman",
        email: "nadia.sib1@unicampus.edu",
        student_id: "SCH-26-0101",
        role: "student",
        is_approved: true,
        account_status: "active",
        department_id: seed.departments?.[0]?.id ?? "dept-sci",
        semester_id: seed.semesters?.[0]?.id ?? "sem-c9",
        semester_name: "Class 9",
        father_phone: targetPhone,
      });
      const sibling2 = makeProfile({
        id: "e2e-sib-2",
        full_name: "Zarif Rahman",
        email: "zarif.sib2@unicampus.edu",
        student_id: "SCH-26-0102",
        role: "student",
        is_approved: true,
        account_status: "active",
        department_id: seed.departments?.[0]?.id ?? "dept-sci",
        semester_id: seed.semesters?.[0]?.id ?? "sem-c7",
        semester_name: "Class 7",
        father_phone: targetPhone,
      });

      await seedDemoStorage(page, {
        ...seed,
        seedId: "f8-t1-siblings-ack",
        profiles: [...(seed.profiles ?? []), sibling1, sibling2],
        absentAlerts: [
          ...(seed.absentAlerts ?? []),
          makeAbsentAlert({
            id: "e2e-alert-sib1",
            student_profile_id: sibling1.id,
            student_id: sibling1.student_id ?? "SCH-26-0101",
            student_name: sibling1.full_name,
            guardian_phone: targetPhone,
            department_id: sibling1.department_id,
            course_code: "PHY-901",
            course_title: "Physics I",
            date_str: "2026-11-18",
            teacher_name: "Science Teacher",
            is_acknowledged: false,
          }),
        ],
      });

      await page.goto("/guardian");
      await page.locator('input[type="tel"]').first().fill(targetPhone);
      await page.getByRole("button", { name: /View Student/i }).click();

      const sib2Btn = page.getByRole("button", { name: /Zarif Rahman/i }).first();
      const sib1Btn = page.getByRole("button", { name: /Nadia Rahman/i }).first();
      await expect(sib1Btn).toBeVisible({ timeout: 15_000 });
      await expect(sib2Btn).toBeVisible({ timeout: 15_000 });

      await sib2Btn.click();
      await expect(page.getByText(/SCH-26-0102/i).first()).toBeVisible();

      await sib1Btn.click();
      await expect(page.getByText(/SCH-26-0101/i).first()).toBeVisible();

      const ackBtn = page.getByRole("button", { name: /^Acknowledge$/i }).first();
      await expect(ackBtn).toBeVisible({ timeout: 10_000 });
      await ackBtn.click();
      await expect(page.getByText(/^Acknowledged$/i).first()).toBeVisible({
        timeout: 10_000,
      });

      await page.reload();
      await page.locator('input[type="tel"]').first().fill(targetPhone);
      await page.getByRole("button", { name: /View Student/i }).click();
      await sib1Btn.click();
      await expect(page.getByText(/^Acknowledged$/i).first()).toBeVisible({
        timeout: 10_000,
      });

      tracker.assertZeroErrors("F8 T1 sibling switcher & alert ack");
    } finally {
      tracker.detach();
    }
  });

  test("@tier1 guardian live-mode mocked POST /api/guardian/lookup & ack-alert via page.route", async ({
    page,
  }, testInfo) => {
    const mode = await getRuntimeMode(page);
    if (mode !== "supabase-live") {
      testInfo.skip(
        true,
        "Requires supabase-live mode so /guardian fires /api/guardian/lookup and /api/guardian/ack-alert."
      );
      return;
    }

    let acked = false;
    await page.route("**/api/guardian/lookup", async (route) => {
      await route.fulfill({
        status: 200,
        contentType: "application/json",
        body: JSON.stringify({
          children: [
            {
              id: "live-mock-stu-1",
              full_name: "Tanjim Mahmud",
              role: "student",
              student_id: "CSE-24-088",
              department_id: "dept-cse",
              department_name: "Computer Science & Engineering",
              semester_id: "sem-4",
              semester_name: "4th Semester",
              avatar_url: null,
              program_id: "prog-undergraduate",
              program_name: "Undergraduate",
              academic_group: null,
              section_name: "Section A",
              shift_name: null,
              academic_year: "2026",
              class_roll: null,
              is_approved: true,
              account_status: "active",
            },
          ],
          absentAlerts: [
            {
              id: "live-alert-1",
              student_profile_id: "live-mock-stu-1",
              student_id: "CSE-24-088",
              student_name: "Tanjim Mahmud",
              guardian_phone: E2E_GUARDIAN_PHONE,
              department_id: "dept-cse",
              date_str: "2026-11-20",
              created_at: "2026-11-20T09:00:00.000Z",
              course_code: "CSE-201",
              course_title: "Data Structures",
              teacher_name: "Faculty",
              is_acknowledged: acked,
            },
          ],
          gradesByChild: {
            "live-mock-stu-1": [
              {
                id: "grd-live-1",
                student_profile_id: "live-mock-stu-1",
                course_code: "CSE-201",
                course_title: "Data Structures",
                credits: 3,
                total: 84,
                gpa: 4.0,
                letter_grade: "A+",
                semester_name: "4th Semester",
                exam_term_id: "term-1",
                exam_term_name: "Fall 2026 Final",
                grading_scale: "cgpa_4",
              },
            ],
          },
          attendanceByChild: {
            "live-mock-stu-1": {
              totalClasses: 20,
              presentCount: 18,
              lateCount: 1,
              absentCount: 1,
              excusedCount: 0,
              attendancePct: 95,
              recentRecords: [
                {
                  id: "att-live-1",
                  course_code: "CSE-201",
                  course_title: "Data Structures",
                  date_str: "2026-11-20",
                  status: "absent",
                  check_in_time: null,
                },
              ],
            },
          },
          feesByChild: {
            "live-mock-stu-1": {
              totalPendingDues: 7500,
              totalPaidAmount: 5000,
              invoices: [
                {
                  id: "inv-live-1",
                  invoice_no: "INV-2026-088",
                  term_label: "Fall 2026",
                  due_date: "2026-12-01",
                  total_amount: 12500,
                  paid_amount: 5000,
                  due_amount: 7500,
                  status: "Pending",
                },
              ],
              payments: [],
            },
          },
          notices: [
            {
              id: "live-not-1",
              title: "Midterm Exam Notice",
              body: "Check midterm seating plan.",
              category: "Exam Schedule",
              target_role: "student",
              department_name: "Computer Science & Engineering",
              pinned: false,
              created_at: "2026-11-15T10:00:00.000Z",
              author_name: "Controller of Examinations",
            },
          ],
        }),
      });
    });

    await page.route("**/api/guardian/ack-alert", async (route) => {
      acked = true;
      await route.fulfill({
        status: 200,
        contentType: "application/json",
        body: JSON.stringify({ ok: true, alertId: "live-alert-1" }),
      });
    });

    await page.goto("/guardian");
    await page.locator('input[type="tel"]').first().fill(E2E_GUARDIAN_PHONE);
    await page.getByRole("button", { name: /View Student/i }).click();

    await expect(page.getByText(/Tanjim Mahmud/i).first()).toBeVisible({
      timeout: 15_000,
    });
    await expect(page.getByText(/95%/).first()).toBeVisible();
    await expect(page.getByText(/Data Structures/i).first()).toBeVisible();

    const ackBtn = page.getByRole("button", { name: /^Acknowledge$/i }).first();
    await ackBtn.click();
    await expect(page.getByText(/^Acknowledged$/i).first()).toBeVisible({
      timeout: 10_000,
    });
  });

  test("@tier1 /notices category tabs, bookmark toggle & detail view /notices/[id]", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const student = seed.profiles!.find((p) => p.role === "student")!;
      const pubExamNotice = makeNotice({
        id: "e2e-not-exam-1",
        title: "Final Examination Seating Plan Fall 2026",
        category: "Exam Schedule",
        status: "Published",
        department_id: null,
      });
      const pubAcademicNotice = makeNotice({
        id: "e2e-not-acad-1",
        title: "Library Extended Hours Schedule",
        category: "Academic",
        status: "Published",
        department_id: null,
      });

      await seedDemoStorage(page, {
        ...seed,
        seedId: "f8-t1-notices-tabs",
        currentUser: student,
        notices: [pubExamNotice, pubAcademicNotice],
      });

      await page.goto("/notices");

      await expect(
        page.getByText(/Final Examination Seating Plan Fall 2026/i).first()
      ).toBeVisible({ timeout: 15_000 });

      const examTab = page
        .getByRole("button", { name: /Exam Schedule/i })
        .first();
      await examTab.click();
      await expect(
        page.getByText(/Final Examination Seating Plan Fall 2026/i).first()
      ).toBeVisible();

      await page
        .getByText(/Final Examination Seating Plan Fall 2026/i)
        .first()
        .click();
      await expect(page).toHaveURL(/\/notices\/e2e-not-exam-1/);

      const bookmarkBtn = page
        .getByRole("button", { name: /Bookmark Notice/i })
        .first();
      await expect(bookmarkBtn).toBeVisible({ timeout: 10_000 });
      await bookmarkBtn.click();
      await expect(
        page.getByRole("button", { name: /Remove Bookmark/i }).first()
      ).toBeVisible();

      const savedTab = page.getByRole("button", { name: /Saved/i }).first();
      await savedTab.click();
      await expect(
        page.getByText(/Final Examination Seating Plan Fall 2026/i).first()
      ).toBeVisible();

      tracker.assertZeroErrors("F8 T1 notices tabs & bookmark");
    } finally {
      tracker.detach();
    }
  });

  test("@tier1 /settings portal tabs & EN/BN language switch", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const student = seed.profiles!.find((p) => p.role === "student")!;
      await seedDemoStorage(page, {
        ...seed,
        seedId: "f8-t1-settings-i18n",
        currentUser: student,
      });

      await page.goto("/settings", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(
        page.getByRole("heading", { name: /Portal Settings/i }).first()
      ).toBeVisible({ timeout: 15_000 });

      await expect(page.getByRole("tab", { name: /General/i })).toBeVisible();
      await expect(
        page.getByRole("tab", { name: /Notifications/i })
      ).toBeVisible();
      await expect(page.getByRole("tab", { name: /Security/i })).toBeVisible();

      await page.getByRole("tab", { name: /Notifications/i }).click();
      await page.getByRole("tab", { name: /General/i }).click();

      const bnToggle = page
        .getByRole("tab", { name: /বাংলা/i })
        .first();
      await expect(bnToggle).toBeVisible({ timeout: 10_000 });
      await bnToggle.click();
      await expect(page.getByText(/সেটিংস|সাধারণ/i).first()).toBeVisible();

      tracker.assertZeroErrors("F8 T1 settings tabs & i18n");
    } finally {
      tracker.detach();
    }
  });
});

test.describe("F8 — Web Guardian, Notices & Portal-Wide i18n (@tier2)", () => {
  test("@tier2 guardian unknown phone displays No student linked message", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      await seedDemoStorage(page, seed);

      await page.goto("/guardian");
      await page.locator('input[type="tel"]').first().fill("01999999999");
      await page.getByRole("button", { name: /View Student/i }).click();

      await expect(
        page.getByText(/No student linked to this guardian phone/i).first()
      ).toBeVisible({ timeout: 15_000 });

      tracker.assertZeroErrors("F8 T2 unknown guardian phone");
    } finally {
      tracker.detach();
    }
  });

  test("@tier2 guardian mocked 403 and 500 error responses show alert banner", async ({
    page,
  }, testInfo) => {
    const mode = await getRuntimeMode(page);
    if (mode !== "supabase-live") {
      testInfo.skip(
        true,
        "Requires supabase-live mode so /guardian invokes /api/guardian/lookup."
      );
      return;
    }

    let returnStatus = 403;
    await page.route("**/api/guardian/lookup", async (route) => {
      await route.fulfill({
        status: returnStatus,
        contentType: "application/json",
        body: JSON.stringify({
          error:
            returnStatus === 403
              ? "Unauthorized guardian access"
              : "Internal database failure",
        }),
      });
    });

    await page.goto("/guardian");
    await page.locator('input[type="tel"]').first().fill(E2E_GUARDIAN_PHONE);
    await page.getByRole("button", { name: /View Student/i }).click();

    const alertBanner = page.locator('[role="alert"]').first();
    await expect(alertBanner).toBeVisible({ timeout: 10_000 });
    await expect(alertBanner).toContainText(/Unauthorized/i);

    returnStatus = 500;
    await page.getByRole("button", { name: /View Student/i }).click();
    await expect(alertBanner).toBeVisible({ timeout: 10_000 });
    await expect(alertBanner).toContainText(/Internal database failure/i);
  });

  test("@tier2 /notices excludes Draft, Archived & cross-department notices", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const prog = makeProgram({
        id: "prog-ug-f8",
        slug: "undergraduate",
        name: "Undergraduate",
      });
      const cseDept = makeDepartment({
        id: "dept-cse-f8",
        code: "CSE",
        name: "Computer Science & Engineering",
        program_id: prog.id,
      });
      const eeeDept = makeDepartment({
        id: "dept-eee-f8",
        code: "EEE",
        name: "Electrical & Electronic Engineering",
        program_id: prog.id,
      });
      const cseSem = makeSemester({
        id: "sem-cse-f8",
        department_id: cseDept.id,
        name: "4th Semester",
        order_index: 4,
      });
      const cseStudent = makeProfile({
        id: "e2e-cse-f8-stu",
        full_name: "Rashedul Islam",
        email: "rashed.f8@unicampus.edu",
        student_id: "CSE-24-040",
        role: "student",
        is_approved: true,
        account_status: "active",
        department_id: cseDept.id,
        department_name: cseDept.name,
        semester_id: cseSem.id,
        semester_name: cseSem.name,
      });

      await seedDemoStorage(page, {
        seedId: "f8-t2-notice-filtering",
        programs: [prog],
        departments: [cseDept, eeeDept],
        semesters: [cseSem],
        profiles: [cseStudent],
        currentUser: cseStudent,
        notices: [
          makeNotice({
            id: "f8-pub-all",
            title: "Published Campus Holiday Circular",
            status: "Published",
            department_id: null,
          }),
          makeNotice({
            id: "f8-pub-cse",
            title: "CSE Lab Orientation Notice",
            status: "Published",
            department_id: cseDept.id,
          }),
          makeNotice({
            id: "f8-draft-secret",
            title: "CONFIDENTIAL_DRAFT_EXAM_PAPER",
            status: "Draft",
            department_id: null,
          }),
          makeNotice({
            id: "f8-archived-old",
            title: "ARCHIVED_2022_CONVOCATION",
            status: "Archived",
            department_id: null,
          }),
          makeNotice({
            id: "f8-eee-only",
            title: "EEE_POWER_LAB_SHUTDOWN_ONLY",
            status: "Published",
            department_id: eeeDept.id,
          }),
        ],
      });

      await page.goto("/notices");

      await expect(
        page.getByText(/Published Campus Holiday Circular/i).first()
      ).toBeVisible({ timeout: 15_000 });
      await expect(
        page.getByText(/CSE Lab Orientation Notice/i).first()
      ).toBeVisible();

      // M2 Target: Draft, Archived, and unrelated department notices must be excluded
      await expect(page.getByText("CONFIDENTIAL_DRAFT_EXAM_PAPER")).toHaveCount(
        0
      ); // M2 Target:
      await expect(page.getByText("ARCHIVED_2022_CONVOCATION")).toHaveCount(0); // M2 Target:
      await expect(page.getByText("EEE_POWER_LAB_SHUTDOWN_ONLY")).toHaveCount(0); // M2 Target:

      tracker.assertZeroErrors("F8 T2 notice lifecycle & dept isolation");
    } finally {
      tracker.detach();
    }
  });

  test("@tier2 /settings EN -> বাংলা toggle updates navigation copy & persists on reload", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const student = seed.profiles!.find((p) => p.role === "student")!;
      await seedDemoStorage(page, {
        ...seed,
        seedId: "f8-t2-bn-persist",
        currentUser: student,
      });

      await page.goto("/settings");
      const bnBtn = page.getByRole("tab", { name: /বাংলা/i }).first();
      await expect(bnBtn).toBeVisible({ timeout: 10_000 });
      await bnBtn.click();

      await expect(
        page.getByText(/হোম|রুটিন|নোটিশ|সেটিংস/i).first()
      ).toBeVisible({ timeout: 10_000 });

      await page.reload();
      await expect(
        page.getByText(/হোম|রুটিন|নোটিশ|সেটিংস/i).first()
      ).toBeVisible({ timeout: 10_000 });

      await page.goto("/dashboard");
      await expect(
        page.getByText(/হোম|আজকের সময়সূচি|রুটিন|নোটিশ/i).first()
      ).toBeVisible({ timeout: 10_000 });

      tracker.assertZeroErrors("F8 T2 EN/BN persistence");
    } finally {
      tracker.detach();
    }
  });

  test("@tier2 /guardian & /notices pass 360x844 and 1440x900 light/dark overflow checks", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const student = seed.profiles!.find((p) => p.role === "student")!;
      await seedDemoStorage(page, {
        ...seed,
        seedId: "f8-t2-responsive-theme",
        currentUser: student,
      });
      const firstWithPhone = seed.profiles?.find(
        (p) => p.father_phone || p.mother_phone || p.emergency_phone
      );
      const targetPhone =
        firstWithPhone?.father_phone ??
        firstWithPhone?.mother_phone ??
        firstWithPhone?.emergency_phone ??
        E2E_GUARDIAN_PHONE;

      await page.goto("/guardian", { waitUntil: "load" });
      const phoneInputLight = page.locator('input[type="tel"]').first();
      await phoneInputLight.waitFor({ state: "visible" });
      await phoneInputLight.fill(targetPhone);
      await expect(phoneInputLight).toHaveValue(targetPhone);
      await page.getByRole("button", { name: /View Student/i }).click();
      await expect(page.getByText(/Student Profile/i).first()).toBeVisible({
        timeout: 15_000,
      });
      await assertNoHorizontalOverflow(page, "F8 /guardian (light)");

      // /guardian has a standalone header without ThemeToggle; verify dark theme overflow via persisted theme preference
      await page.evaluate(() => window.localStorage.setItem("theme", "dark"));
      await page.reload({ waitUntil: "load" });
      await expect(page.locator("html")).toHaveClass(/(^|\s)dark(\s|$)/);
      const phoneInputDark = page.locator('input[type="tel"]').first();
      await phoneInputDark.waitFor({ state: "visible" });
      await phoneInputDark.fill(targetPhone);
      await expect(phoneInputDark).toHaveValue(targetPhone);
      await page.getByRole("button", { name: /View Student/i }).click();
      await expect(page.getByText(/Student Profile/i).first()).toBeVisible({
        timeout: 15_000,
      });
      await assertNoHorizontalOverflow(page, "F8 /guardian (dark)");
      await page.evaluate(() => window.localStorage.setItem("theme", "light"));

      await page.goto("/notices");
      await expect(
        page.getByPlaceholder(/Search notices/i).first()
      ).toBeVisible({
        timeout: 15_000,
      });
      await assertNoHorizontalOverflow(page, "F8 /notices");
      await assertLightAndDarkThemes(page, "F8 /notices", { tracker });

      // Verify absent alerts storage key preserves seeded alerts cleanly
      await applyDemoStorageNow(page, {
        ...seed,
        seedId: "f8-t2-clean-alerts",
      });
      const alertsRaw = await page.evaluate(
        (k) => window.localStorage.getItem(k),
        BD_STORAGE_KEYS.ABSENT_ALERTS
      );
      expect(alertsRaw).not.toBeNull();

      tracker.assertZeroErrors("F8 T2 responsive & theme sweep");
    } finally {
      tracker.detach();
    }
  });
});
