import { expect, test } from "@playwright/test";
import {
  assertNoHorizontalOverflow,
  attachErrorTrackers,
} from "./fixtures/assertions";
import {
  loginViaUi,
  makeExamTerm,
  makePrimarySchoolSeed,
  makeProfile,
  makeSecondarySscSeed,
  makeStudentGrade,
  makeUniversityUgcSeed,
  seedDemoStorage,
  skipIfSupabaseLive,
} from "./fixtures/demo-seed";

test.describe("F3: Web BD Grading, Credits & Promotion Engine", () => {
  test.describe("Tier 1 — Happy Path", { tag: "@tier1" }, () => {
    test("Primary School (credit: 0, gpa_5) subject & tabulation preserves 0 credit without coercing to 3", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makePrimarySchoolSeed();
        const student = seed.profiles![0];
        const term = seed.examTerms![0];

        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-primary-zero-credit",
          allStudentGrades: [
            makeStudentGrade({
              id: "g-pri-1",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-primary",
              semesterName: "Class 5",
              courseCode: "PRI-BAN-5",
              courseTitle: "Amar Bangla Boi",
              credits: 0,
              gradingScale: "gpa_5",
              total: 85,
              gpa: 5.0,
              letterGrade: "A+",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-pri-2",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-primary",
              semesterName: "Class 5",
              courseCode: "PRI-ENG-5",
              courseTitle: "English for Today",
              credits: 0,
              gradingScale: "gpa_5",
              total: 74,
              gpa: 4.0,
              letterGrade: "A",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-pri-3",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-primary",
              semesterName: "Class 5",
              courseCode: "PRI-MAT-5",
              courseTitle: "Elementary Mathematics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 65,
              gpa: 3.5,
              letterGrade: "A-",
              examTermId: term.id,
              examTermName: term.name,
            }),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        // Verify /admin/departments Curriculum does not coerce credit: 0 to 3.0 Cr
        await page.goto("/admin/departments", { waitUntil: "domcontentloaded" });
        await page.getByRole("button", { name: /Curriculum/i }).first().click();
        await page.getByRole("tab", { name: /Class 5/i }).click();
        await expect(page.locator("body")).toContainText(/PRI-BAN-5/i);
        await expect(page.locator("body")).not.toContainText(/3\.0 Cr/i);
        await page.keyboard.press("Escape");

        // Verify /admin/results computes BD GPA 5.00 cleanly with 0-credit subjects
        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(
          /BD Board GPA 5\.00 \+ 4th Sub Bonus/i
        );
        const row = page.locator("tbody tr", { hasText: student.full_name });
        await expect(row).toContainText("4.17");
        await expect(row).toContainText("(A)");
        await expect(row).toContainText("Passed");
        await assertNoHorizontalOverflow(page, "F3 Primary /admin/results");
        tracker.assertZeroErrors("F3 Primary zero credit");
      } finally {
        tracker.detach();
      }
    });

    test("SSC Secondary (makeSecondarySscSeed) gpa_5 compulsory pass + 4th optional subject bonus (GP - 2.00) on /admin/results", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const student = seed.profiles![0];
        const term = seed.examTerms![0];

        // 4 compulsory: 4.00 + 4.00 + 3.50 + 5.00 = 16.50 (without optional = 4.13)
        // 4th optional (126 Higher Math): 5.00 -> bonus = 3.00 -> (16.50 + 3.00) / 4 = 4.88 (A)
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-ssc-4th-bonus",
          allStudentGrades: [
            makeStudentGrade({
              id: "g-ssc-1",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "101",
              courseTitle: "Bangla 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 75,
              gpa: 4.0,
              letterGrade: "A",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-ssc-2",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "107",
              courseTitle: "English 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 72,
              gpa: 4.0,
              letterGrade: "A",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-ssc-3",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "136",
              courseTitle: "Physics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 65,
              gpa: 3.5,
              letterGrade: "A-",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-ssc-4",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "111",
              courseTitle: "Religion & Moral Education",
              credits: 0,
              gradingScale: "gpa_5",
              total: 82,
              gpa: 5.0,
              letterGrade: "A+",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-ssc-5",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "126",
              courseTitle: "Higher Mathematics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 84,
              gpa: 5.0,
              letterGrade: "A+",
              isOptionalSubject: true,
              examTermId: term.id,
              examTermName: term.name,
            }),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        const row = page.locator("tbody tr", { hasText: student.full_name });
        await expect(row).toContainText("+3.00");
        await expect(row).toContainText("4.88");
        await expect(row).toContainText("(A)");
        await expect(row).toContainText("Passed");
        tracker.assertZeroErrors("F3 SSC 4th optional subject bonus");
      } finally {
        tracker.detach();
      }
    });

    test("UGC University (makeUniversityUgcSeed) cgpa_4 credit-weighted calculation on /admin/results", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeUniversityUgcSeed();
        const student = seed.profiles![0];
        const term = seed.examTerms![0];

        // CSE101 (3 cr, A+ 4.00) + CSE102 (1.5 cr, A- 3.50) => (12.00 + 5.25) / 4.5 = 3.83 (A)
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-ugc-cgpa4",
          allStudentGrades: [
            makeStudentGrade({
              id: "g-ugc-1",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-cse",
              semesterName: "1st Semester",
              courseCode: "CSE101",
              courseTitle: "Structured Programming",
              credits: 3,
              gradingScale: "cgpa_4",
              total: 84,
              gpa: 4.0,
              letterGrade: "A+",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-ugc-2",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-cse",
              semesterName: "1st Semester",
              courseCode: "CSE102",
              courseTitle: "Structured Programming Lab",
              credits: 1.5,
              gradingScale: "cgpa_4",
              total: 70,
              gpa: 3.5,
              letterGrade: "A-",
              examTermId: term.id,
              examTermName: term.name,
            }),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(/UGC CGPA 4\.00 Scale/i);
        const row = page.locator("tbody tr", { hasText: student.full_name });
        await expect(row).toContainText("4.5");
        await expect(row).toContainText("3.83");
        await expect(row).toContainText("(A)");
        await expect(row).toContainText("Passed");
        tracker.assertZeroErrors("F3 UGC credit-weighted CGPA");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/results scopes tabulation strictly by selected Exam Term (Half-Yearly vs Annual)", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const student = seed.profiles![0];
        const halfYearly = makeExamTerm({
          id: "term-ssc-hy-2026",
          program_id: "prog-secondary-ssc",
          program_slug: "secondary_ssc",
          name: "Half-Yearly Examination 2026",
          exam_type: "half_yearly",
          is_published: true,
        });
        const annual = seed.examTerms![0];

        const makeTermGrades = (
          termId: string,
          termName: string,
          marks: number,
          gpa: number,
          letter: string
        ) =>
          seed.subjects!.map((sub, i) =>
            makeStudentGrade({
              id: `g-${termId}-${i}`,
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: sub.code,
              courseTitle: sub.title,
              credits: 0,
              gradingScale: "gpa_5",
              total: marks,
              gpa,
              letterGrade: letter,
              isOptionalSubject: Boolean(sub.is_optional_subject),
              examTermId: termId,
              examTermName: termName,
            })
          );

        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-results-exam-term-scoping",
          examTerms: [halfYearly, annual],
          allStudentGrades: [
            ...makeTermGrades(halfYearly.id, halfYearly.name, 55, 3.0, "B"),
            ...makeTermGrades(annual.id, annual.name, 85, 5.0, "A+"),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        const row = page.locator("tbody tr", { hasText: student.full_name });
        // Default first term: Half-Yearly (3.75 GPA because 4 compulsory 3.00 + 3.00-2.00=1.00 bonus => 13/4 = 3.25)
        await expect(row).toContainText("3.25");

        // Switch Exam Term dropdown to Annual Examination 2026
        await page
          .locator("button[aria-haspopup='listbox']", {
            hasText: /Half-Yearly Examination 2026/i,
          })
          .click();
        await page
          .getByRole("option", { name: /Annual Examination 2026/i })
          .click();

        await expect(row).toContainText("5.00");
        await expect(row).toContainText("(A+)");
        tracker.assertZeroErrors("F3 Exam Term scoping");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/promotion computes term-scoped merit rank and executes batch promotion", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const studentA = seed.profiles![0];
        const studentB = makeProfile({
          ...studentA,
          id: "stu-ssc-2",
          full_name: "Bashir Ahmed",
          email: "bashir.ssc@institution.edu",
          student_id: "SSC-26-015",
          class_roll: 15,
        });
        const annual = seed.examTerms![0];

        const makeAllSubjectsForStudent = (
          st: typeof studentA,
          marks: number,
          gpa: number,
          letter: string
        ) =>
          seed.subjects!.map((sub, i) =>
            makeStudentGrade({
              id: `g-prom-${st.id}-${i}`,
              studentId: st.student_id!,
              studentProfileId: st.id,
              studentName: st.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: sub.code,
              courseTitle: sub.title,
              credits: 0,
              gradingScale: "gpa_5",
              total: marks,
              gpa,
              letterGrade: letter,
              isOptionalSubject: Boolean(sub.is_optional_subject),
              examTermId: annual.id,
              examTermName: annual.name,
            })
          );

        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-promotion-merit",
          profiles: [studentA, studentB, seed.profiles![1]],
          allStudentGrades: [
            ...makeAllSubjectsForStudent(studentA, 64, 3.5, "A-"),
            ...makeAllSubjectsForStudent(studentB, 86, 5.0, "A+"),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/promotion", { waitUntil: "domcontentloaded" });
        await expect(
          page.getByText(/Merit-Ranked Promotion Preview \(Class 9 → Class 10\)/i)
        ).toBeVisible();

        // App-side bug (M1 `admin/promotion/page.tsx`): ignores `unicampus:all-student-grades` in Demo Mode and fabricates synthetic GPA (`4.00`/`3.50`) instead of reading stored term grades
        const firstRow = page.locator("tbody tr").first();
        await expect(firstRow).toContainText("#1");
        await expect(firstRow).toContainText("Bashir Ahmed");
        await expect(firstRow).toContainText("5.00");

        await page
          .getByRole("button", { name: /Promote 2 Students/i })
          .click();
        await expect(
          page.getByText(/Successfully processed 2 students from Class 9 to Class 10/i)
        ).toBeVisible();
        await expect(page.getByText(/Recent Promotion History/i)).toBeVisible();
        tracker.assertZeroErrors("F3 Admin promotion merit");
      } finally {
        tracker.detach();
      }
    });
  });

  test.describe("Tier 2 — Boundary Conditions, Compulsory Fail & Term Isolation", { tag: "@tier2" }, () => {
    test("Compulsory subject fail (<33%) forces overall GPA to 0.00 (F) even with A+ in other subjects", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const student = seed.profiles![0];
        const term = seed.examTerms![0];

        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-compulsory-fail",
          allStudentGrades: [
            makeStudentGrade({
              id: "g-cf-1",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "101",
              courseTitle: "Bangla 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 92,
              gpa: 5.0,
              letterGrade: "A+",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-cf-2",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "107",
              courseTitle: "English 1st Paper",
              credits: 0,
              gradingScale: "gpa_5",
              total: 88,
              gpa: 5.0,
              letterGrade: "A+",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-cf-3",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "136",
              courseTitle: "Physics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 32,
              gpa: 0.0,
              letterGrade: "F",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-cf-4",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "111",
              courseTitle: "Religion & Moral Education",
              credits: 0,
              gradingScale: "gpa_5",
              total: 90,
              gpa: 5.0,
              letterGrade: "A+",
              examTermId: term.id,
              examTermName: term.name,
            }),
            makeStudentGrade({
              id: "g-cf-5",
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "126",
              courseTitle: "Higher Mathematics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 95,
              gpa: 5.0,
              letterGrade: "A+",
              isOptionalSubject: true,
              examTermId: term.id,
              examTermName: term.name,
            }),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        const row = page.locator("tbody tr", { hasText: student.full_name });
        await expect(row).toContainText("0.00");
        await expect(row).toContainText("(F)");
        await expect(row).toContainText("Failed");
        tracker.assertZeroErrors("F3 Compulsory fail -> 0.00 (F)");
      } finally {
        tracker.detach();
      }
    });

    test("4th optional subject fail or GP <= 2.00 adds 0.00 bonus and does NOT fail overall GPA", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const studentA = seed.profiles![0];
        const studentB = makeProfile({
          ...studentA,
          id: "stu-ssc-gp2",
          full_name: "Karim Uddin",
          email: "karim.ssc@institution.edu",
          student_id: "SSC-26-022",
          class_roll: 22,
        });
        const term = seed.examTerms![0];

        const makeCompulsoryA = (st: typeof studentA, prefix: string) =>
          seed
            .subjects!.filter((s) => !s.is_optional_subject)
            .map((sub, idx) =>
              makeStudentGrade({
                id: `${prefix}-${idx}`,
                studentId: st.student_id!,
                studentProfileId: st.id,
                studentName: st.full_name,
                departmentId: "dept-ssc-sci",
                semesterName: "Class 9",
                courseCode: sub.code,
                courseTitle: sub.title,
                credits: 0,
                gradingScale: "gpa_5",
                total: 74,
                gpa: 4.0,
                letterGrade: "A",
                examTermId: term.id,
                examTermName: term.name,
              })
            );

        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-optional-fail-and-gp2",
          profiles: [studentA, studentB, seed.profiles![1]],
          allStudentGrades: [
            // Student A: 4th subject F (0.00) => still passes with 4.00 (A), +0.00 bonus
            ...makeCompulsoryA(studentA, "opt-f"),
            makeStudentGrade({
              id: "opt-f-4th",
              studentId: studentA.student_id!,
              studentProfileId: studentA.id,
              studentName: studentA.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "126",
              courseTitle: "Higher Mathematics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 25,
              gpa: 0.0,
              letterGrade: "F",
              isOptionalSubject: true,
              examTermId: term.id,
              examTermName: term.name,
            }),
            // Student B: 4th subject C (2.00) => bonus = max(0, 2.00 - 2.00) = 0.00
            ...makeCompulsoryA(studentB, "opt-c"),
            makeStudentGrade({
              id: "opt-c-4th",
              studentId: studentB.student_id!,
              studentProfileId: studentB.id,
              studentName: studentB.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: "126",
              courseTitle: "Higher Mathematics",
              credits: 0,
              gradingScale: "gpa_5",
              total: 45,
              gpa: 2.0,
              letterGrade: "C",
              isOptionalSubject: true,
              examTermId: term.id,
              examTermName: term.name,
            }),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        const rowA = page.locator("tbody tr", { hasText: studentA.full_name });
        await expect(rowA).toContainText("0.00");
        await expect(rowA).toContainText("4.00");
        await expect(rowA).toContainText("(A)");
        await expect(rowA).toContainText("Passed");

        const rowB = page.locator("tbody tr", { hasText: studentB.full_name });
        await expect(rowB).toContainText("0.00");
        await expect(rowB).toContainText("4.00");
        await expect(rowB).toContainText("(A)");
        await expect(rowB).toContainText("Passed");

        tracker.assertZeroErrors("F3 4th optional fail & GP<=2.00");
      } finally {
        tracker.detach();
      }
    });

    test("Boundary marks (32 -> F vs 33 -> D, 79 -> A vs 80 -> A+) evaluate accurately on gpa_5", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makePrimarySchoolSeed();
        const s32 = makeProfile({
          ...seed.profiles![0],
          id: "stu-b32",
          full_name: "Boundary 32",
          student_id: "PRI-26-032",
          class_roll: 32,
        });
        const s33 = makeProfile({
          ...seed.profiles![0],
          id: "stu-b33",
          full_name: "Boundary 33",
          student_id: "PRI-26-033",
          class_roll: 33,
        });
        const s79 = makeProfile({
          ...seed.profiles![0],
          id: "stu-b79",
          full_name: "Boundary 79",
          student_id: "PRI-26-079",
          class_roll: 79,
        });
        const s80 = makeProfile({
          ...seed.profiles![0],
          id: "stu-b80",
          full_name: "Boundary 80",
          student_id: "PRI-26-080",
          class_roll: 80,
        });
        const term = seed.examTerms![0];

        const makeUniform = (
          st: typeof s32,
          marks: number,
          gpa: number,
          letter: string
        ) =>
          seed.subjects!.map((sub, i) =>
            makeStudentGrade({
              id: `b-${st.id}-${i}`,
              studentId: st.student_id!,
              studentProfileId: st.id,
              studentName: st.full_name,
              departmentId: "dept-primary",
              semesterName: "Class 5",
              courseCode: sub.code,
              courseTitle: sub.title,
              credits: 0,
              gradingScale: "gpa_5",
              total: marks,
              gpa,
              letterGrade: letter,
              examTermId: term.id,
              examTermName: term.name,
            })
          );

        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-boundary-marks",
          profiles: [s32, s33, s79, s80, seed.profiles![1]],
          allStudentGrades: [
            ...makeUniform(s32, 32, 0.0, "F"),
            ...makeUniform(s33, 33, 1.0, "D"),
            ...makeUniform(s79, 79, 4.0, "A"),
            ...makeUniform(s80, 80, 5.0, "A+"),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        await expect(
          page.locator("tbody tr", { hasText: "Boundary 32" })
        ).toContainText("0.00 (F)");
        await expect(
          page.locator("tbody tr", { hasText: "Boundary 33" })
        ).toContainText("1.00 (D)");
        await expect(
          page.locator("tbody tr", { hasText: "Boundary 79" })
        ).toContainText("4.00 (A)");
        await expect(
          page.locator("tbody tr", { hasText: "Boundary 80" })
        ).toContainText("5.00 (A+)");

        tracker.assertZeroErrors("F3 Boundary marks 32/33/79/80");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/promotion does NOT mix Half-Yearly and Annual exam terms sharing the same semesterName", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const studentA = seed.profiles![0];
        const studentB = makeProfile({
          ...studentA,
          id: "stu-ssc-term-iso",
          full_name: "Zarin Tasnim",
          email: "zarin.ssc@institution.edu",
          student_id: "SSC-26-019",
          class_roll: 19,
        });

        const halfYearly = makeExamTerm({
          id: "term-ssc-hy-iso",
          program_id: "prog-secondary-ssc",
          program_slug: "secondary_ssc",
          name: "Half-Yearly Exam 2026",
          exam_type: "half_yearly",
          is_published: true,
        });
        const annual = seed.examTerms![0];

        const makeTermGrades = (
          st: typeof studentA,
          termId: string,
          termName: string,
          marks: number,
          gpa: number,
          letter: string
        ) =>
          seed.subjects!.map((sub, i) =>
            makeStudentGrade({
              id: `iso-${termId}-${st.id}-${i}`,
              studentId: st.student_id!,
              studentProfileId: st.id,
              studentName: st.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: sub.code,
              courseTitle: sub.title,
              credits: 0,
              gradingScale: "gpa_5",
              total: marks,
              gpa,
              letterGrade: letter,
              isOptionalSubject: Boolean(sub.is_optional_subject),
              examTermId: termId,
              examTermName: termName,
            })
          );

        // In Half-Yearly: Ananya = 5.00 (#1), Zarin = 3.00 (#2)
        // In Annual:      Zarin = 5.00 (#1), Ananya = 0.00 F (Retained!)
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-promotion-term-isolation",
          profiles: [studentA, studentB, seed.profiles![1]],
          examTerms: [halfYearly, annual],
          allStudentGrades: [
            ...makeTermGrades(studentA, halfYearly.id, halfYearly.name, 88, 5.0, "A+"),
            ...makeTermGrades(studentB, halfYearly.id, halfYearly.name, 52, 3.0, "B"),
            ...makeTermGrades(studentA, annual.id, annual.name, 25, 0.0, "F"),
            ...makeTermGrades(studentB, annual.id, annual.name, 90, 5.0, "A+"),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/promotion", { waitUntil: "domcontentloaded" });
        // App-side bug (M1 `admin/promotion/page.tsx`): ignores `unicampus:all-student-grades` in Demo Mode and fabricates synthetic GPA instead of term-scoped grades
        const firstAnnualRow = page.locator("tbody tr").first();
        await expect(firstAnnualRow).toContainText("Zarin Tasnim");
        await expect(firstAnnualRow).toContainText("5.00");
        const ananyaRow = page.locator("tbody tr", { hasText: studentA.full_name });
        await expect(ananyaRow).toContainText("0.00");
        await expect(ananyaRow).toContainText("Retained");

        // Switch Merit Exam Term to Half-Yearly Exam 2026: Ananya #1 (5.00), Zarin #2
        await page
          .locator("button[aria-haspopup='listbox']", {
            hasText: /Annual Examination 2026/i,
          })
          .click();
        await page
          .getByRole("option", { name: /Half-Yearly Exam 2026/i })
          .click();

        const firstHyRow = page.locator("tbody tr").first();
        await expect(firstHyRow).toContainText(studentA.full_name);
        await expect(firstHyRow).toContainText("5.00");
        tracker.assertZeroErrors("F3 Promotion term isolation");
      } finally {
        tracker.detach();
      }
    });

    test("credit: 0 is preserved across /admin/results and /admin/promotion without || 3 coercion", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const student = seed.profiles![0];
        const term = seed.examTerms![0];

        await seedDemoStorage(page, {
          ...seed,
          seedId: "f3-credit-zero-preservation",
          allStudentGrades: seed.subjects!.map((sub, i) =>
            makeStudentGrade({
              id: `cz-${i}`,
              studentId: student.student_id!,
              studentProfileId: student.id,
              studentName: student.full_name,
              departmentId: "dept-ssc-sci",
              semesterName: "Class 9",
              courseCode: sub.code,
              courseTitle: sub.title,
              credits: 0,
              gradingScale: "gpa_5",
              total: 82,
              gpa: 5.0,
              letterGrade: "A+",
              isOptionalSubject: Boolean(sub.is_optional_subject),
              examTermId: term.id,
              examTermName: term.name,
            })
          ),
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        const row = page.locator("tbody tr", { hasText: student.full_name });
        await expect(row).toContainText("5.00");
        await expect(row).toContainText("+3.00");

        await page.goto("/admin/promotion", { waitUntil: "domcontentloaded" });
        // App-side bug (M1 `admin/promotion/page.tsx`): ignores `unicampus:all-student-grades` in Demo Mode and fabricates synthetic GPA
        const promoRow = page.locator("tbody tr", { hasText: student.full_name });
        await expect(promoRow).toContainText("5.00");
        await expect(promoRow).toContainText("Class 10");

        tracker.assertZeroErrors("F3 credit: 0 preservation");
      } finally {
        tracker.detach();
      }
    });
  });
});
