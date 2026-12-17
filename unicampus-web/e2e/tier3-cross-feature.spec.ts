import { test, expect } from "@playwright/test";
import {
  attachErrorTrackers,
  waitForRoleGateReady,
} from "./fixtures/assertions";
import {
  loginViaUi,
  makeAbsentAlert,
  makeBuiltInPrograms,
  makeDepartment,
  makeExamTerm,
  makeGuardianDemoSeed,
  makeInvoice,
  makeNotice,
  makeProfile,
  makeRoutineSlot,
  makeSecondarySscSeed,
  makeSemester,
  makeStudentGrade,
  makeSubject,
  makeTransaction,
  makeUniversityUgcSeed,
  seedDemoStorage,
  skipIfSupabaseLive,
} from "./fixtures/demo-seed";

test.describe("Tier 3 — Cross-Feature Pairwise Interactions (@tier3)", () => {
  test.slow();

  test("@tier3 Pair 1 (F2 x F4): /admin/settings weeklyHolidays toggle propagates to /routine & /teacher/routine", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeSecondarySscSeed();
      const stu = seed.profiles!.find((p) => p.role === "student")!;
      const fac = seed.profiles!.find((p) => p.role === "teacher")!;
      const sub = seed.subjects![0];
      const dept = seed.departments![0];
      const sem = seed.semesters![0];

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier3-pair1-holidays",
        routines: [
          ...(seed.routines ?? []),
          makeRoutineSlot({
            id: "t3-p1-sun",
            day_of_week: 0, // Sunday
            start_time: "09:00",
            end_time: "10:00",
            subject_code: sub?.code ?? "PHY-901",
            subject_title: sub?.title ?? "Physics",
            teacher_id: fac.id,
            teacher_name: fac.full_name,
            department_name: dept.name,
            semester_name: sem.name,
          }),
          makeRoutineSlot({
            id: "t3-p1-sat",
            day_of_week: 6, // Saturday
            start_time: "10:00",
            end_time: "11:00",
            subject_code: sub?.code ?? "PHY-901",
            subject_title: sub?.title ?? "Physics",
            teacher_id: fac.id,
            teacher_name: fac.full_name,
            department_name: dept.name,
            semester_name: sem.name,
          }),
        ],
      });

      await loginViaUi(page, { portal: "admin" });
      await page.goto("/admin/settings");

      const satToggle = page.locator("button[title^='Saturday']").first();
      await expect(satToggle).toBeVisible({ timeout: 10_000 });
      await satToggle.click(); // Toggle Saturday from Holiday -> Active working day
      await page.getByRole("button", { name: /Save Changes/i }).first().click();

      // Student /routine Weekly Matrix reflects active working days (Sun–Thu + Sat, Fri excluded)
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/routine");
      await page.getByRole("button", { name: /Weekly Matrix/i }).first().click();
      // WeeklyMatrixView renders active working days (Sun–Thu + Sat) from adminSettings.weeklyHolidays
      await expect(page.getByText(/Saturday/i).first()).toBeVisible({
        timeout: 10_000,
      });
      await expect(page.getByText(/Sunday/i).first()).toBeVisible();

      // Faculty /teacher/routine respects weeklyHolidays (// M2 Target:)
      await loginViaUi(page, {
        portal: "faculty",
        identifier: fac.email,
        expectedUrl: "/teacher/dashboard",
      });
      await page.goto("/teacher/routine");
      await expect(page.getByText(/Saturday/i).first()).toBeVisible({
        timeout: 10_000,
      }); // M2 Target:
      await expect(page.getByText(/^Friday$/i)).toHaveCount(0); // M2 Target:

      tracker.assertZeroErrors("Tier3 Pair 1 weeklyHolidays propagation");
    } finally {
      tracker.detach();
    }
  });

  test("@tier3 Pair 2 (F3 x F5): /admin/results unpublished vs published term controls /dashboard & /dashboard/progress", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeUniversityUgcSeed();
      const stu = seed.profiles!.find((p) => p.role === "student")!;
      const dept = seed.departments![0];
      const sem = seed.semesters![0];
      const sub = seed.subjects![0];

      const draftTerm = makeExamTerm({
        id: "t3-p2-term-draft",
        name: "Midterm Draft Term 2026",
        program_slug: "undergraduate",
        is_published: false,
      });

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier3-pair2-publish-gate",
        examTerms: [draftTerm],
        allStudentGrades: [
          makeStudentGrade({
            id: "t3-p2-grd-1",
            studentProfileId: stu.id,
            studentId: stu.student_id ?? "CSE-24-001",
            studentName: stu.full_name,
            courseCode: sub?.code ?? "CSE-201",
            courseTitle: sub?.title ?? "Data Structures",
            examTermId: draftTerm.id,
            examTermName: draftTerm.name,
            departmentId: dept.id,
            semesterName: sem.name,
            total: 88,
            letterGrade: "A+",
            gpa: 4.0,
            credits: sub?.credit ?? 3,
            isSubmitted: true,
          }),
        ],
      });

      // While unpublished, student progress must NOT publish draft term results
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/dashboard/progress", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(page.getByText("Midterm Draft Term 2026")).toHaveCount(0); // M2 Target:

      // Admin publishes results in /admin/results
      await loginViaUi(page, { portal: "admin" });
      await page.goto("/admin/results", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      const publishBtn = page
        .getByRole("button", { name: /Publish Results/i })
        .first();
      await expect(publishBtn).toBeVisible({ timeout: 15_000 });
      await publishBtn.click();
      await expect(
        page
          .getByRole("button", { name: /Published \(Click to Draft\)/i })
          .first()
      ).toBeVisible({ timeout: 10_000 });

      // Student /dashboard & /dashboard/progress now reflect published term GPA
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await waitForRoleGateReady(page);
      await expect(page.getByText(/4\.00|3\.\d{2}/).first()).toBeVisible({
        timeout: 15_000,
      }); // M2 Target:
      await page.goto("/dashboard/progress", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(
        page.getByText(/Midterm Draft Term 2026|Data Structures/i).first()
      ).toBeVisible({
        timeout: 15_000,
      }); // M2 Target:

      tracker.assertZeroErrors("Tier3 Pair 2 publish visibility & GPA parity");
    } finally {
      tracker.detach();
    }
  });

  test("@tier3 Pair 3 (F3 x F7): /teacher/grades BD gpa_5 non-lab credit 0 entry -> /admin/results tabulation & 4th-subject bonus", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeSecondarySscSeed();
      const fac = seed.profiles!.find((p) => p.role === "teacher")!;
      const stu = seed.profiles!.find((p) => p.role === "student")!;
      const dept = seed.departments![0];
      const sem = seed.semesters![0];
      const theorySub = makeSubject({
        id: "t3-p3-sub-ban",
        code: "BAN-901",
        title: "Bangla 1st Paper",
        department_id: dept.id,
        semester_id: sem.id,
        credit: 0,
        type: "Theory",
        assigned_teacher_id: fac.id,
      });
      const optionalSub = makeSubject({
        id: "t3-p3-sub-opt",
        code: "HM-904",
        title: "Higher Mathematics (4th)",
        department_id: dept.id,
        semester_id: sem.id,
        credit: 0,
        type: "Theory",
        is_optional_subject: true,
        assigned_teacher_id: fac.id,
      });
      const term = makeExamTerm({
        id: "t3-p3-term",
        name: "Annual Exam 2026",
        program_slug: "secondary_ssc",
        is_published: true,
      });

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier3-pair3-bd-gpa5",
        subjects: [theorySub, optionalSub],
        examTerms: [term],
        allStudentGrades: [
          makeStudentGrade({
            id: "t3-p3-grd-opt",
            studentProfileId: stu.id,
            studentId: stu.student_id ?? "SSC-26-01",
            studentName: stu.full_name,
            courseCode: optionalSub.code,
            courseTitle: optionalSub.title,
            examTermId: term.id,
            examTermName: term.name,
            departmentId: dept.id,
            semesterName: sem.name,
            gradingScale: "gpa_5",
            total: 82,
            letterGrade: "A+",
            gpa: 5.0,
            credits: 0,
            isOptionalSubject: true,
            isSubmitted: true,
          }),
        ],
      });

      await loginViaUi(page, {
        portal: "faculty",
        identifier: fac.email,
        expectedUrl: "/teacher/dashboard",
      });
      await page.goto("/teacher/grades", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(page.getByText(/Bangla 1st Paper/i).first()).toBeVisible({
        timeout: 15_000,
      });
      // Non-lab BD NCTB Theory split (CQ=70%, MCQ=30%, Practical=0% N/A, Class Test=0% N/A)
      await expect(page.getByLabel("BD assessment weight preset")).toHaveValue(
        "nctb_theory"
      );
      await expect(page.locator("body")).toContainText(/CQ \/ Written/i);
      await expect(page.locator("body")).toContainText(/70%/);
      await expect(page.locator("body")).toContainText(/MCQ/i);
      await expect(page.locator("body")).toContainText(/30%/);
      await expect(page.locator("body")).toContainText(/Practical/i);
      await expect(page.locator("body")).toContainText(/N\/A \(0\)/i);

      await expect(
        page.getByLabel(new RegExp(`Class Test score for ${stu.full_name}`, "i"))
      ).toHaveCount(0);
      await expect(
        page.getByLabel(new RegExp(`Practical score for ${stu.full_name}`, "i"))
      ).toHaveCount(0);

      // Enter real marks on BAN-901 (CQ 60 + MCQ 22 = 82.0 -> 5.00 A+)
      const cqInput = page.getByLabel(
        new RegExp(`CQ Written score for ${stu.full_name}`, "i")
      );
      await cqInput.waitFor({ state: "visible" });
      await cqInput.fill("60");
      const mcqInput = page.getByLabel(
        new RegExp(`MCQ score for ${stu.full_name}`, "i")
      );
      await mcqInput.fill("22");

      await expect(page.locator("body")).toContainText("82.0");
      await expect(page.locator("body")).toContainText("5.00");
      await expect(page.locator("body")).toContainText("A+");

      // Submit marks and verify credit: 0 is preserved in localStorage (not coerced to 3)
      await page.getByRole("button", { name: /Lock & Submit to Registrar/i }).click();
      await page
        .getByRole("dialog")
        .getByRole("button", { name: /Confirm & Transmit Marks/i })
        .click();

      const storedBanGrade = await page.evaluate(() => {
        const raw = localStorage.getItem("unicampus:all-student-grades");
        const parsed = raw
          ? (JSON.parse(raw) as Array<{
              courseCode: string;
              credits: number;
              total: number;
              isSubmitted: boolean;
            }>)
          : [];
        return parsed.find((g) => g.courseCode === "BAN-901") ?? null;
      });
      expect(storedBanGrade).not.toBeNull();
      expect(storedBanGrade?.credits).toBe(0);
      expect(storedBanGrade?.total).toBe(82);
      expect(storedBanGrade?.isSubmitted).toBe(true);

      await loginViaUi(page, { portal: "admin" });
      await page.goto("/admin/results", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(page.getByText(/5\.00|A\+/i).first()).toBeVisible({
        timeout: 15_000,
      });
      await expect(page.getByText(/4th Sub Bonus/i).first()).toBeVisible();

      const marksheetBtn = page
        .locator("tr", { hasText: stu.full_name })
        .getByRole("button", { name: /Marksheet/i })
        .first();
      await expect(marksheetBtn).toBeVisible({ timeout: 10_000 });
      await marksheetBtn.click();
      const marksheetDialog = page.getByRole("dialog");
      await expect(marksheetDialog).toBeVisible({ timeout: 10_000 });
      await expect(marksheetDialog).toContainText(/Higher Mathematics \(4th\)/i);
      await expect(marksheetDialog).toContainText(/4th Subject/i);

      tracker.assertZeroErrors(
        "Tier3 Pair 3 BD gpa_5 teacher -> admin tabulation"
      );
    } finally {
      tracker.detach();
    }
  });

  test("@tier3 Pair 4 (F6 x F7): Student /advising submission -> Teacher /teacher/advising approval -> /advising slip", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeUniversityUgcSeed();
      const dept = seed.departments![0];
      const sem2 = seed.semesters!.find((s) => s.order_index === 2) ?? seed.semesters![1];
      const term = seed.examTerms![0];
      const baseStu = seed.profiles!.find((p) => p.role === "student")!;
      const stu = {
        ...baseStu,
        semester_id: sem2.id,
        semester_name: sem2.name,
      };
      const fac = seed.profiles!.find((p) => p.role === "teacher")!;
      const thirdOpenSub = makeSubject({
        id: "sub-cse-207",
        department_id: dept.id,
        semester_id: sem2.id,
        code: "CSE207",
        title: "Digital Logic Design",
        credit: 3,
        type: "Theory",
        credit_mode: "open",
        prerequisites: [],
        assigned_teacher_id: fac.id,
      });

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier3-pair4-advising-approval",
        profiles: seed.profiles!.map((p) => (p.id === stu.id ? stu : p)),
        subjects: [...(seed.subjects ?? []), thirdOpenSub],
        routines: [
          ...(seed.routines ?? []),
          makeRoutineSlot({
            id: "t3-p4-rtn-201",
            subject_code: "CSE201",
            subject_title: "Data Structures",
            day_of_week: 0,
            start_time: "09:00 AM",
            end_time: "10:30 AM",
            room: "AB-301",
            section: "Section A",
            teacher_id: fac.id,
            teacher_name: fac.full_name,
            department_name: dept.name,
            semester_name: sem2.name,
          }),
          makeRoutineSlot({
            id: "t3-p4-rtn-205",
            subject_code: "CSE205",
            subject_title: "Discrete Mathematics",
            day_of_week: 1,
            start_time: "11:00 AM",
            end_time: "12:30 PM",
            room: "AB-302",
            section: "Section A",
            teacher_id: fac.id,
            teacher_name: fac.full_name,
            department_name: dept.name,
            semester_name: sem2.name,
          }),
          makeRoutineSlot({
            id: "t3-p4-rtn-207",
            subject_code: "CSE207",
            subject_title: "Digital Logic Design",
            day_of_week: 2,
            start_time: "02:00 PM",
            end_time: "03:30 PM",
            room: "AB-303",
            section: "Section A",
            teacher_id: fac.id,
            teacher_name: fac.full_name,
            department_name: dept.name,
            semester_name: sem2.name,
          }),
        ],
        allStudentGrades: [
          makeStudentGrade({
            id: "t3-p4-prereq-101",
            studentProfileId: stu.id,
            studentId: stu.student_id ?? "26-CSE-1001",
            studentName: stu.full_name,
            departmentId: dept.id,
            semesterName: "1st Semester",
            examTermId: term.id,
            examTermName: term.name,
            courseCode: "CSE101",
            courseTitle: "Structured Programming",
            credits: 3,
            total: 88,
            gpa: 4.0,
            letterGrade: "A+",
            isSubmitted: true,
          }),
        ],
      });

      // 1. Student submits advising basket (3 open courses = 9.0 Cr >= min_credits 9)
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/advising", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(page.locator("body")).toContainText("CSE201", {
        timeout: 10_000,
      });
      await expect(page.locator("body")).toContainText("CSE205");
      await expect(page.locator("body")).toContainText("CSE207");

      const addButtons = page.getByRole("button", { name: /Add to Plan/i });
      await expect(addButtons.first()).toBeVisible({ timeout: 10_000 });
      await addButtons.first().click();
      await addButtons.first().click();
      await addButtons.first().click();
      await expect(page.locator("body")).toContainText(/3 courses selected/i);

      const submitBtn = page
        .getByRole("button", { name: /Submit Registration Plan/i })
        .first();
      await expect(submitBtn).toBeVisible({ timeout: 10_000 });
      await expect(submitBtn).toBeEnabled({ timeout: 10_000 });
      await submitBtn.click();

      const confirmDialog = page.getByRole("dialog");
      await expect(confirmDialog).toContainText(
        /Confirm Course Registration Submission/i
      );
      await confirmDialog.getByRole("checkbox").check();
      await confirmDialog
        .getByRole("button", { name: /Confirm & Send to Advisor/i })
        .click();

      await expect(
        page.getByText(/Plan Submitted to Advisor|Awaiting Advisor/i).first()
      ).toBeVisible({ timeout: 10_000 });

      // 2. Faculty approves request in /teacher/advising
      await loginViaUi(page, {
        portal: "faculty",
        identifier: fac.email,
        expectedUrl: "/teacher/dashboard",
      });
      await page.goto("/teacher/advising", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      const studentPlanCard = page
        .locator("div.rounded-\\[20px\\]", { hasText: stu.full_name })
        .filter({ hasText: stu.student_id ?? "" })
        .first();
      await expect(studentPlanCard).toBeVisible({ timeout: 15_000 });
      await expect(studentPlanCard.getByText(/Pending Review/i)).toBeVisible();
      const approveBtn = studentPlanCard
        .getByRole("button", { name: /Approve & Enroll/i })
        .first();
      await expect(approveBtn).toBeVisible({ timeout: 15_000 });
      await approveBtn.click();
      await expect(
        studentPlanCard.getByText(/Approved & Enrolled/i)
      ).toBeVisible({
        timeout: 10_000,
      });
      await expect(studentPlanCard.getByText(/Pending Review/i)).toHaveCount(0);

      // 3. Student /advising shows approved slip
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/advising", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(
        page.getByText(/Official Registration Approved|Approved/i).first()
      ).toBeVisible({
        timeout: 15_000,
      });

      tracker.assertZeroErrors("Tier3 Pair 4 advising submission -> approval");
    } finally {
      tracker.detach();
    }
  });

  test("@tier3 Pair 5 (F4 x F6): /admin/users hold actions lock /advising & /profile?open=admit-card", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeUniversityUgcSeed();
      const stu = seed.profiles!.find((p) => p.role === "student")!;
      await seedDemoStorage(page, seed);

      // 1. Admin places Financial Hold on student in /admin/users
      await loginViaUi(page, { portal: "admin" });
      await page.goto("/admin/users");
      const manageBtn = page
        .getByRole("button", {
          name: new RegExp(`Manage ${stu.full_name}`, "i"),
        })
        .first();
      await expect(manageBtn).toBeVisible({ timeout: 15_000 });
      await manageBtn.click();

      const finHoldItem = page
        .getByRole("menuitem", { name: /Place Financial Hold/i })
        .first();
      await expect(finHoldItem).toBeVisible({ timeout: 5_000 });
      await finHoldItem.click();
      await page
        .locator("#hold-reason-input")
        .fill("Outstanding semester tuition dues pending clearance.");
      await page.getByRole("button", { name: /^Place Hold$/i }).click();

      // 2. Student /advising and Admit Card are blocked by hold
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/advising");
      await expect(
        page.getByText(/Financial Hold|Enrollment Blocked|Hold/i).first()
      ).toBeVisible({ timeout: 15_000 });

      await page.goto("/profile?open=admit-card");
      await expect(
        page
          .getByText(/Not Eligible|Clearance Required|Financial Hold|Dues/i)
          .first()
      ).toBeVisible({ timeout: 15_000 }); // M2 Target:

      tracker.assertZeroErrors(
        "Tier3 Pair 5 admin hold -> advising & admit card lock"
      );
    } finally {
      tracker.detach();
    }
  });

  test("@tier3 Pair 6 (F4 x F8): Teacher/Admin Draft vs Published notice -> /notices & /guardian visibility", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const stu = seed.profiles!.find((p) => p.role === "student")!;
      const fac = makeProfile({
        id: "t3-p6-fac",
        full_name: "Demo Faculty",
        email: "faculty.t3@institution.edu",
        role: "teacher",
        department_id: stu.department_id,
        department_name: stu.department_name,
      });
      const guardianPhone =
        stu.father_phone ??
        stu.mother_phone ??
        stu.emergency_phone ??
        "01711223344";

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier3-pair6-notice-pub",
        profiles: [...(seed.profiles ?? []), fac],
        notices: [
          makeNotice({
            id: "t3-p6-draft",
            title: "DRAFT_INTERNAL_CIRCULAR_HIDDEN",
            category: "Academic",
            status: "Draft",
            department_id: null,
            body: "Draft only body",
          }),
          makeNotice({
            id: "t3-p6-pub",
            title: "Winter Vacation Notice 2026",
            category: "Administration",
            status: "Published",
            department_id: null,
            body: "Campus closed Dec 20-31.",
          }),
        ],
      });

      // Teacher portal sees published & excludes Draft
      await loginViaUi(page, {
        portal: "faculty",
        identifier: fac.email,
        expectedUrl: "/teacher/dashboard",
      });
      await page.goto("/teacher/notices");
      await expect(
        page.getByText(/Winter Vacation Notice 2026/i).first()
      ).toBeVisible({ timeout: 15_000 });
      await expect(page.getByText("DRAFT_INTERNAL_CIRCULAR_HIDDEN")).toHaveCount(
        0
      ); // M2 Target:

      // Student /notices hides Draft and shows Published
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/notices");
      await expect(
        page.getByText(/Winter Vacation Notice 2026/i).first()
      ).toBeVisible({ timeout: 15_000 });
      await expect(page.getByText("DRAFT_INTERNAL_CIRCULAR_HIDDEN")).toHaveCount(
        0
      ); // M2 Target:

      // Guardian /guardian circulars section hides Draft and shows Published
      await page.goto("/guardian");
      await page.locator('input[type="tel"]').first().fill(guardianPhone);
      await page.getByRole("button", { name: /View Student/i }).click();
      await expect(
        page.getByText(/Winter Vacation Notice 2026/i).first()
      ).toBeVisible({ timeout: 15_000 });
      await expect(page.getByText("DRAFT_INTERNAL_CIRCULAR_HIDDEN")).toHaveCount(
        0
      ); // M2 Target:

      tracker.assertZeroErrors("Tier3 Pair 6 notice draft vs published propagation");
    } finally {
      tracker.detach();
    }
  });

  test("@tier3 Pair 7 (F1 x F4): dept_admin (CSE) boundary across /admin/users & /admin/routine vs /admin/programs", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const programs = makeBuiltInPrograms(["undergraduate"]);
      const cseDept = makeDepartment({
        id: "dept-cse",
        code: "CSE",
        name: "Computer Science & Engineering",
        program_id: programs[0].id,
      });
      const eeeDept = makeDepartment({
        id: "dept-eee",
        code: "EEE",
        name: "Electrical & Electronic Engineering",
        program_id: programs[0].id,
      });
      const cseSem = makeSemester({
        id: "t3-p7-sem-cse",
        department_id: cseDept.id,
        name: "4th Semester",
        order_index: 4,
      });
      const cseStu = makeProfile({
        id: "t3-p7-stu-cse",
        full_name: "CSE Bounded Student",
        email: "cse.bound@unicampus.edu",
        student_id: "CSE-24-701",
        role: "student",
        is_approved: true,
        account_status: "active",
        department_id: cseDept.id,
        department_name: cseDept.name,
        semester_id: cseSem.id,
        semester_name: cseSem.name,
      });
      const eeeStu = makeProfile({
        id: "t3-p7-stu-eee",
        full_name: "EEE Isolated Student",
        email: "eee.iso@unicampus.edu",
        student_id: "EEE-24-702",
        role: "student",
        is_approved: true,
        account_status: "active",
        department_id: eeeDept.id,
        department_name: eeeDept.name,
      });

      await seedDemoStorage(page, {
        seedId: "tier3-pair7-dept-admin-boundary",
        programs,
        departments: [cseDept, eeeDept],
        semesters: [cseSem],
        profiles: [cseStu, eeeStu],
        routines: [
          makeRoutineSlot({
            id: "t3-p7-rtn-cse",
            day_of_week: 0,
            start_time: "08:30",
            end_time: "10:00",
            room: "Room 101",
            subject_code: "CSE-401",
            subject_title: "Operating Systems",
            department_name: cseDept.name,
            semester_name: cseSem.name,
          }),
          makeRoutineSlot({
            id: "t3-p7-rtn-eee",
            day_of_week: 0,
            start_time: "10:15",
            end_time: "11:45",
            room: "Room 102",
            subject_code: "EEE-301",
            subject_title: "Power Systems",
            department_name: eeeDept.name,
            semester_name: cseSem.name,
          }),
        ],
      });

      await loginViaUi(page, {
        portal: "admin",
        identifier: "cse.admin@institution.edu",
      });

      await page.goto("/admin/users", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(page.getByText(/CSE Bounded Student/i).first()).toBeVisible({
        timeout: 15_000,
      });
      await expect(page.getByText("EEE Isolated Student")).toHaveCount(0);

      await page.goto("/admin/routine", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(
        page.getByRole("heading", { name: /Master Routine & Room Allocation/i })
      ).toBeVisible({
        timeout: 15_000,
      });
      const deptSelect = page.getByRole("button", {
        name: /Filter by department/i,
      });
      await expect(deptSelect).toBeDisabled({ timeout: 10_000 });
      await expect(deptSelect).toContainText(
        /CSE — Computer Science & Engineering/i
      );
      await expect(page.getByText(/CSE-401/i).first()).toBeVisible({
        timeout: 10_000,
      });
      await expect(page.getByText(/EEE-301/i)).toHaveCount(0);

      await page.goto("/admin/programs", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(
        page.getByText(/Institutional Authority Required|Super Admin/i).first()
      ).toBeVisible({ timeout: 15_000 });

      tracker.assertZeroErrors("Tier3 Pair 7 dept_admin governance boundary");
    } finally {
      tracker.detach();
    }
  });

  test("@tier3 Pair 8 (F5 x F8): Attendance deficit & absent alert -> /guardian & /profile?open=admit-card", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const stu = seed.profiles!.find((p) => p.role === "student")!;
      const guardianPhone =
        stu.father_phone ??
        stu.mother_phone ??
        stu.emergency_phone ??
        "01711223344";

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier3-pair8-attendance-admit",
        transactions: [
          makeTransaction({
            id: "t3-p8-txn-unpaid",
            user_id: stu.id,
            user_name: stu.full_name,
            student_id: stu.student_id ?? "STU-1",
            department_name: stu.department_name,
            semester_name: stu.semester_name ?? "1st Semester",
            amount: 15000,
            status: "Pending",
          }),
        ],
        invoices: [
          makeInvoice({
            id: "t3-p8-inv-unpaid",
            student_profile_id: stu.id,
            student_id: stu.student_id ?? "STU-1",
            student_name: stu.full_name,
            total_amount: 15000,
            paid_amount: 0,
            due_amount: 15000,
            status: "Overdue",
          }),
        ],
        absentAlerts: [
          makeAbsentAlert({
            id: "t3-p8-alert-1",
            student_profile_id: stu.id,
            student_id: stu.student_id ?? "STU-1",
            student_name: stu.full_name,
            guardian_phone: guardianPhone,
            department_id: stu.department_id,
            course_code: "MAT-101",
            course_title: "Mathematics",
            date_str: "2026-11-22",
            teacher_name: "Math Teacher",
            is_acknowledged: false,
          }),
        ],
      });

      await page.goto("/guardian");
      await page.locator('input[type="tel"]').first().fill(guardianPhone);
      await page.getByRole("button", { name: /View Student/i }).click();
      await expect(
        page.getByText(/Absent on 2026-11-22/i).first()
      ).toBeVisible({ timeout: 15_000 });
      // M2 Target: Guardian Demo Mode displays computed attendance percentage & dues
      await expect(page.getByText(/৳15,000|15,000/).first()).toBeVisible();
      await expect(page.getByText(/\d+%/).first()).toBeVisible(); // M2 Target:

      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/profile?open=admit-card");
      await expect(
        page.getByText(/Not Eligible|Clearance Required|Dues|Blocked/i).first()
      ).toBeVisible({ timeout: 15_000 }); // M2 Target:

      tracker.assertZeroErrors(
        "Tier3 Pair 8 attendance deficit -> guardian & admit card"
      );
    } finally {
      tracker.detach();
    }
  });
});
