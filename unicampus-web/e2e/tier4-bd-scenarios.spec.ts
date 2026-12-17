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
  makeHscCollegeSeed,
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

test.describe("Tier 4 — Realistic Bangladesh Education E2E Scenarios (@tier4)", () => {
  test.slow();

  test("@tier4 Scenario 1: NCTB Class 9 Science (credit 0, gpa_5, 4th Higher Math, Sun-Thu) Teacher -> Admin -> Student -> Guardian", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeSecondarySscSeed();
      const stu = seed.profiles!.find((p) => p.role === "student")!;
      const fac = seed.profiles!.find((p) => p.role === "teacher")!;
      const dept = seed.departments![0];
      const sem = seed.semesters![0];
      const guardianPhone =
        stu.father_phone ??
        stu.mother_phone ??
        stu.emergency_phone ??
        "01711223344";

      const phy = makeSubject({
        id: "t4-s1-phy",
        code: "PHY-901",
        title: "Physics",
        department_id: dept.id,
        semester_id: sem.id,
        credit: 0,
        type: "Lab",
        assigned_teacher_id: fac.id,
      });
      const ban = makeSubject({
        id: "t4-s1-ban",
        code: "BAN-901",
        title: "Bangla",
        department_id: dept.id,
        semester_id: sem.id,
        credit: 0,
        type: "Theory",
        assigned_teacher_id: fac.id,
      });
      const hMath = makeSubject({
        id: "t4-s1-hm",
        code: "HM-904",
        title: "Higher Mathematics",
        department_id: dept.id,
        semester_id: sem.id,
        credit: 0,
        type: "Lab",
        is_optional_subject: true,
        assigned_teacher_id: fac.id,
      });
      const annualTerm = makeExamTerm({
        id: "t4-s1-annual",
        name: "Annual Exam 2026",
        program_slug: "secondary_ssc",
        exam_type: "annual",
        is_published: false,
      });

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier4-s1-nctb-class9",
        subjects: [phy, ban, hMath],
        examTerms: [annualTerm],
        routines: [
          makeRoutineSlot({
            id: "t4-s1-rot-sun",
            day_of_week: 0, // Sunday
            start_time: "09:00",
            end_time: "09:45",
            subject_code: phy.code,
            subject_title: phy.title,
            teacher_id: fac.id,
            teacher_name: fac.full_name,
            department_name: dept.name,
            semester_name: sem.name,
          }),
        ],
        allStudentGrades: [
          makeStudentGrade({
            id: "t4-s1-g-phy",
            studentProfileId: stu.id,
            studentId: stu.student_id ?? "SSC-26-01",
            studentName: stu.full_name,
            courseCode: phy.code,
            courseTitle: phy.title,
            examTermId: annualTerm.id,
            examTermName: annualTerm.name,
            departmentId: dept.id,
            semesterName: sem.name,
            gradingScale: "gpa_5",
            total: 85,
            letterGrade: "A+",
            gpa: 5.0,
            credits: 0,
            isSubmitted: true,
          }),
          makeStudentGrade({
            id: "t4-s1-g-ban",
            studentProfileId: stu.id,
            studentId: stu.student_id ?? "SSC-26-01",
            studentName: stu.full_name,
            courseCode: ban.code,
            courseTitle: ban.title,
            examTermId: annualTerm.id,
            examTermName: annualTerm.name,
            departmentId: dept.id,
            semesterName: sem.name,
            gradingScale: "gpa_5",
            total: 72,
            letterGrade: "A",
            gpa: 4.0,
            credits: 0,
            isSubmitted: true,
          }),
          makeStudentGrade({
            id: "t4-s1-g-hm",
            studentProfileId: stu.id,
            studentId: stu.student_id ?? "SSC-26-01",
            studentName: stu.full_name,
            courseCode: hMath.code,
            courseTitle: hMath.title,
            examTermId: annualTerm.id,
            examTermName: annualTerm.name,
            departmentId: dept.id,
            semesterName: sem.name,
            gradingScale: "gpa_5",
            total: 84,
            letterGrade: "A+",
            gpa: 5.0,
            credits: 0,
            isOptionalSubject: true,
            isSubmitted: true,
          }),
        ],
        notices: [
          makeNotice({
            id: "t4-s1-not",
            title: "Class 9 Annual Exam Routine 2026",
            status: "Published",
            department_id: null,
          }),
        ],
      });

      // Step 1: Teacher checks Sun-Thu routine & grades
      await loginViaUi(page, {
        portal: "faculty",
        identifier: fac.email,
        expectedUrl: "/teacher/dashboard",
      });
      await page.goto("/teacher/routine", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(page.getByText(/Sunday/i).first()).toBeVisible({
        timeout: 15_000,
      });
      await expect(page.getByText(/^Friday$/i)).toHaveCount(0); // M2 Target:

      await page.goto("/teacher/grades", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      // M2 Target: /teacher/grades Demo Mode uses empty COURSE_OPTIONS instead of seeded subjects
      await expect(page.getByText(/Physics|Bangla/i).first()).toBeVisible({
        timeout: 15_000,
      });

      // Step 2: Admin publishes Annual Exam 2026 in /admin/results
      await loginViaUi(page, { portal: "admin" });
      await page.goto("/admin/results");
      const publishBtn = page
        .getByRole("button", { name: /Publish Results/i })
        .first();
      await expect(publishBtn).toBeVisible({ timeout: 15_000 });
      await publishBtn.click();

      // Step 3: Student checks FixedCurriculumView ("My Subjects") and Progress BD GPA 5.00
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/advising");
      await expect(
        page.getByText(/My Subjects|Fixed Curriculum/i).first()
      ).toBeVisible({
        timeout: 15_000,
      });
      await page.goto("/dashboard/progress", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      // (5.00 + 4.00 + (5.00 - 2.00)) / 2 = 6.00 -> capped at 5.00
      await expect(page.getByText(/5\.00/).first()).toBeVisible({
        timeout: 15_000,
      }); // M2 Target:

      // Step 4: Guardian views published Class 9 result & circular
      await page.goto("/guardian");
      await page.locator('input[type="tel"]').first().fill(guardianPhone);
      await page.getByRole("button", { name: /View Student/i }).click();
      await expect(
        page.getByText(/Class 9 Annual Exam Routine 2026/i).first()
      ).toBeVisible({ timeout: 15_000 });
      await expect(page.getByText(/Physics|5\.00/i).first()).toBeVisible(); // M2 Target:

      tracker.assertZeroErrors("Tier4 Scenario 1 NCTB Class 9 E2E");
    } finally {
      tracker.detach();
    }
  });

  test("@tier4 Scenario 2: HSC College Compulsory Fail (<33%) -> 0.00 (F) -> Term-Scoped Promotion & Bilingual Marksheet", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeHscCollegeSeed();
      const stu = seed.profiles!.find((p) => p.role === "student")!;
      const dept = seed.departments![0];
      const sem11 =
        seed.semesters?.[0] ??
        makeSemester({
          id: "sem-hsc-11",
          department_id: dept.id,
          name: "Class 11 (HSC 1st Year)",
          order_index: 1,
        });
      const sem12 =
        seed.semesters?.[1] ??
        makeSemester({
          id: "t4-s2-sem12",
          department_id: dept.id,
          name: "Class 12 (HSC 2nd Year)",
          order_index: 2,
        });

      const eng = makeSubject({
        id: "t4-s2-eng",
        code: "ENG-1101",
        title: "English 1st Paper",
        department_id: dept.id,
        semester_id: sem11.id,
        credit: 0,
        type: "Theory",
      });
      const chem = makeSubject({
        id: "t4-s2-chem",
        code: "CHEM-1102",
        title: "Chemistry 1st Paper",
        department_id: dept.id,
        semester_id: sem11.id,
        credit: 0,
        type: "Lab",
      });
      const yearFinal = makeExamTerm({
        id: "t4-s2-term-yf",
        name: "Year Final HSC 2026",
        program_slug: "hsc",
        exam_type: "annual",
        is_published: true,
      });

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier4-s2-hsc-fail-promo",
        semesters: [sem11, sem12],
        subjects: [eng, chem],
        examTerms: [yearFinal],
        allStudentGrades: [
          makeStudentGrade({
            id: "t4-s2-g-eng-fail",
            studentProfileId: stu.id,
            studentId: stu.student_id ?? "HSC-26-01",
            studentName: stu.full_name,
            courseCode: eng.code,
            courseTitle: eng.title,
            examTermId: yearFinal.id,
            examTermName: yearFinal.name,
            departmentId: dept.id,
            semesterName: sem11.name,
            gradingScale: "gpa_5",
            total: 28, // <33% compulsory fail
            letterGrade: "F",
            gpa: 0.0,
            credits: 0,
            isSubmitted: true,
          }),
          makeStudentGrade({
            id: "t4-s2-g-chem-pass",
            studentProfileId: stu.id,
            studentId: stu.student_id ?? "HSC-26-01",
            studentName: stu.full_name,
            courseCode: chem.code,
            courseTitle: chem.title,
            examTermId: yearFinal.id,
            examTermName: yearFinal.name,
            departmentId: dept.id,
            semesterName: sem11.name,
            gradingScale: "gpa_5",
            total: 85,
            letterGrade: "A+",
            gpa: 5.0,
            credits: 0,
            isSubmitted: true,
          }),
        ],
      });

      // Step 1: Student dashboard/progress MUST show overall 0.00 (F) on compulsory fail
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/dashboard/progress", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      await expect(page.getByText(/0\.00/).first()).toBeVisible({
        timeout: 15_000,
      }); // M2 Target:

      // Step 2: Admin inspects bilingual Marksheet & term-scoped Promotion
      await loginViaUi(page, { portal: "admin" });
      await page.goto("/admin/results");
      const marksheetBtn = page
        .getByRole("button", { name: /Marksheet/i })
        .first();
      await expect(marksheetBtn).toBeVisible({ timeout: 15_000 });
      await marksheetBtn.click();
      const marksheetDialog = page.getByRole("dialog");
      await expect(
        marksheetDialog.getByText(/Official Academic Progress Report Card/i).first()
      ).toBeVisible({ timeout: 10_000 });
      const bnLangBtn = marksheetDialog.getByRole("tab", { name: /বাংলা/i }).first();
      await bnLangBtn.click();
      await expect(
        marksheetDialog.getByText(/একাডেমিক প্রগ্রেস রিপোর্ট কার্ড/i).first()
      ).toBeVisible();

      await page.goto("/admin/promotion");
      await expect(page.getByText(/Merit Exam Term/i).first()).toBeVisible({
        timeout: 15_000,
      });
      await expect(page.getByText(/Promote From/i).first()).toBeVisible();

      tracker.assertZeroErrors("Tier4 Scenario 2 HSC fail & bilingual marksheet");
    } finally {
      tracker.detach();
    }
  });

  test("@tier4 Scenario 3: UGC University cgpa_4 Advising -> Faculty Approval -> BDT Tuition Payment -> Admit Card", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeUniversityUgcSeed();
      const baseDept = seed.departments![0];
      const dept = {
        ...baseDept,
        per_credit_rate: 1500,
        base_term_fee: 5000,
      };
      const sem2 =
        seed.semesters!.find((s) => s.order_index === 2) ?? seed.semesters![1];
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
      const stuId = stu.student_id ?? "26-CSE-1001";
      const initials = stu.full_name
        .split(/\s+/)
        .map((w) => w[0])
        .slice(0, 2)
        .join("")
        .toUpperCase();

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier4-s3-ugc-full-loop",
        departments: [dept],
        profiles: seed.profiles!.map((p) => (p.id === stu.id ? stu : p)),
        subjects: [...(seed.subjects ?? []), thirdOpenSub],
        routines: [
          ...(seed.routines ?? []),
          makeRoutineSlot({
            id: "t4-s3-rtn-201",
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
            id: "t4-s3-rtn-205",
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
            id: "t4-s3-rtn-207",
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
            id: "t4-s3-prereq-101",
            studentProfileId: stu.id,
            studentId: stuId,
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
        attendanceSessions: {
          "CSE201::Section A::2026-06-01": {
            session: {
              dbSessionId: "CSE201::Section A::2026-06-01",
              sessionId: "sess-t4-s3-201",
              departmentId: dept.id,
              instructorId: fac.id,
              courseCode: "CSE201",
              courseName: "Data Structures",
              section: "Section A",
              room: "AB-301",
              instructor: fac.full_name,
              topic: "Arrays & Linked Lists",
              dateStr: "2026-06-01",
              currentToken: "tok-t4-s3-201",
              currentPin: "112233",
              validTokens: ["tok-t4-s3-201"],
              rotationCount: 1,
              expiresAt: 1900000000000,
              totalSeconds: 15,
              isRotating: false,
              isLive: false,
              totalEnrolled: 1,
            },
            roster: [
              {
                id: stu.id,
                name: stu.full_name,
                studentId: stuId,
                avatarText: initials,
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
          "CSE205::Section A::2026-06-01": {
            session: {
              dbSessionId: "CSE205::Section A::2026-06-01",
              sessionId: "sess-t4-s3-205",
              departmentId: dept.id,
              instructorId: fac.id,
              courseCode: "CSE205",
              courseName: "Discrete Mathematics",
              section: "Section A",
              room: "AB-302",
              instructor: fac.full_name,
              topic: "Logic & Proofs",
              dateStr: "2026-06-01",
              currentToken: "tok-t4-s3-205",
              currentPin: "445566",
              validTokens: ["tok-t4-s3-205"],
              rotationCount: 1,
              expiresAt: 1900000000000,
              totalSeconds: 15,
              isRotating: false,
              isLive: false,
              totalEnrolled: 1,
            },
            roster: [
              {
                id: stu.id,
                name: stu.full_name,
                studentId: stuId,
                avatarText: initials,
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
          "CSE207::Section A::2026-06-01": {
            session: {
              dbSessionId: "CSE207::Section A::2026-06-01",
              sessionId: "sess-t4-s3-207",
              departmentId: dept.id,
              instructorId: fac.id,
              courseCode: "CSE207",
              courseName: "Digital Logic Design",
              section: "Section A",
              room: "AB-303",
              instructor: fac.full_name,
              topic: "Boolean Algebra",
              dateStr: "2026-06-01",
              currentToken: "tok-t4-s3-207",
              currentPin: "778899",
              validTokens: ["tok-t4-s3-207"],
              rotationCount: 1,
              expiresAt: 1900000000000,
              totalSeconds: 15,
              isRotating: false,
              isLive: false,
              totalEnrolled: 1,
            },
            roster: [
              {
                id: stu.id,
                name: stu.full_name,
                studentId: stuId,
                avatarText: initials,
                avatarBg: "bg-brand/20",
                avatarTextCol: "text-brand",
                rankBadge: "Section A",
                checkInTime: "02:05:00 PM",
                checkInMethod: "QR",
                status: "present",
              },
            ],
            updatedAt: 1780322700000,
          },
        },
        invoices: [
          makeInvoice({
            id: "t4-s3-inv-1",
            student_profile_id: stu.id,
            student_id: stuId,
            student_name: stu.full_name,
            semester_name: sem2.name,
            enrolled_credits: 9,
            per_credit_rate: 1500,
            base_term_fee: 5000,
            total_amount: 18500,
            paid_amount: 0,
            due_amount: 18500,
            status: "Pending",
          }),
        ],
      });

      // 1. Student selects 3 open courses (9.0 Cr >= min_credits 9) in /advising & confirms declaration
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/advising", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      // M2 Target: /advising Demo Mode renders offerings from seeded subjects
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

      // 2. Faculty approves advising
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
      ).toBeVisible({ timeout: 10_000 });
      await expect(studentPlanCard.getByText(/Pending Review/i)).toHaveCount(0);

      // 3. Student checks /payments BDT dues & opens gateway modal
      await loginViaUi(page, {
        portal: "student",
        identifier: stu.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/payments");
      await expect(page.getByText(/৳18,500|18,500/).first()).toBeVisible({
        timeout: 15_000,
      });
      const payBtn = page
        .getByRole("button", { name: /Pay Current Due/i })
        .first();
      await expect(payBtn).toBeVisible({ timeout: 10_000 });
      await payBtn.click();
      await expect(page.getByText(/bKash|SSLCommerz/i).first()).toBeVisible({
        timeout: 10_000,
      });

      // 4. Student opens Exam Admit Card (?open=admit-card)
      await page.goto("/profile?open=admit-card", { waitUntil: "load" });
      await waitForRoleGateReady(page);
      const admitDialog = page.getByRole("dialog");
      await expect(admitDialog).toBeVisible({ timeout: 15_000 });
      await expect(
        admitDialog.getByRole("heading", {
          name: /(?:Official|Semester) Final Exam Admit Card/i,
        })
      ).toBeVisible();
      await expect(admitDialog).toContainText(
        /PROVISIONAL PREVIEW \(DUES PENDING\)/i
      );
      await expect(admitDialog).toContainText(/৳18,500 due/i);
      await expect(admitDialog).not.toContainText(/CLEARED FOR HALL ENTRY/i);

      tracker.assertZeroErrors(
        "Tier4 Scenario 3 UGC advising -> payment -> admit card"
      );
    } finally {
      tracker.detach();
    }
  });

  test("@tier4 Scenario 4: dept_admin (CSE) Governance Isolation & Rejected Faculty Re-Apply Flow", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const programs = makeBuiltInPrograms(["undergraduate"]);
      const cseDept = makeDepartment({
        id: "t4-s4-cse",
        code: "CSE",
        name: "Computer Science & Engineering",
        program_id: programs[0].id,
      });
      const eeeDept = makeDepartment({
        id: "t4-s4-eee",
        code: "EEE",
        name: "Electrical & Electronic Engineering",
        program_id: programs[0].id,
      });
      const rejectedFac = makeProfile({
        id: "t4-s4-rej-fac",
        full_name: "Dr. Farhana Yasmin",
        email: "farhana.rejected@unicampus.edu",
        role: "teacher",
        is_approved: false,
        account_status: "rejected",
        department_id: cseDept.id,
        department_name: cseDept.name,
        rejection_reason: "Please attach verified M.Sc. transcript PDF.",
      });
      const eeeStu = makeProfile({
        id: "t4-s4-eee-stu",
        full_name: "EEE External Student",
        email: "eee.ext@unicampus.edu",
        role: "student",
        is_approved: true,
        account_status: "active",
        department_id: eeeDept.id,
        department_name: eeeDept.name,
      });

      await seedDemoStorage(page, {
        seedId: "tier4-s4-dept-admin-reapply",
        programs,
        departments: [cseDept, eeeDept],
        profiles: [rejectedFac, eeeStu],
      });

      // 1. dept_admin sees CSE rejected faculty, cannot see EEE student, blocked on /admin/programs
      await loginViaUi(page, {
        portal: "admin",
        identifier: "cse.admin@institution.edu",
      });
      await page.goto("/admin/users");
      await expect(page.getByText(/Dr\. Farhana Yasmin/i).first()).toBeVisible({
        timeout: 15_000,
      });
      await expect(page.getByText("EEE External Student")).toHaveCount(0);

      await page.goto("/admin/programs");
      await expect(
        page.getByText(/Institutional Authority Required|Super Admin/i).first()
      ).toBeVisible({ timeout: 15_000 });

      // 2. Rejected faculty visits /register -> Check Status -> Edit & Re-Apply with Corrections
      await Promise.all([
        page
          .waitForResponse(
            (res) =>
              res.url().includes("/lottie/rocket.lottie") && res.status() < 400,
            { timeout: 10_000 }
          )
          .catch(() => null),
        page.goto("/register", { waitUntil: "load" }),
      ]);
      await page.waitForLoadState("networkidle", { timeout: 10_000 }).catch(() => {});
      await page.getByRole("button", { name: /Check Status/i }).first().click();
      await page
        .getByPlaceholder("name@unicampus.edu")
        .first()
        .fill("farhana.rejected@unicampus.edu");
      await page
        .getByRole("button", { name: /^Check status$/i })
        .first()
        .click();

      await expect(
        page.getByText(/Application Rejected — Action Required/i).first()
      ).toBeVisible({ timeout: 10_000 });
      await expect(
        page.getByText(/Please attach verified M\.Sc\. transcript PDF\./i).first()
      ).toBeVisible();

      const reapplyBtn = page
        .getByRole("button", { name: /Edit & Re-Apply with Corrections/i })
        .first();
      await reapplyBtn.click();
      await expect(
        page.getByLabel(/First Name/i).first()
      ).toHaveValue("Dr.", {
        timeout: 10_000,
      });
      await expect(
        page.getByLabel(/Last Name/i).first()
      ).toHaveValue("Farhana Yasmin");

      tracker.assertZeroErrors("Tier4 Scenario 4 dept_admin & rejected reapply");
    } finally {
      tracker.detach();
    }
  });

  test("@tier4 Scenario 5: Guardian Multi-Sibling & Absent Alert Ack + Portal-Wide EN/BN Persistence", async ({
    page,
  }, testInfo) => {
    await skipIfSupabaseLive(page, testInfo);

    const tracker = attachErrorTrackers(page);
    try {
      const seed = makeGuardianDemoSeed();
      const phone = "01755667788";
      const sibA = makeProfile({
        id: "t4-s5-sib-a",
        full_name: "Ayan Chowdhury",
        email: "ayan.t4@unicampus.edu",
        student_id: "SCH-26-501",
        role: "student",
        is_approved: true,
        account_status: "active",
        department_id: seed.departments![0].id,
        semester_id: seed.semesters![0].id,
        semester_name: "Class 9",
        father_phone: phone,
      });
      const sibB = makeProfile({
        id: "t4-s5-sib-b",
        full_name: "Irfan Chowdhury",
        email: "irfan.t4@unicampus.edu",
        student_id: "SCH-26-502",
        role: "student",
        is_approved: true,
        account_status: "active",
        department_id: seed.departments![0].id,
        semester_id: seed.semesters![0].id,
        semester_name: "Class 6",
        father_phone: phone,
      });

      await seedDemoStorage(page, {
        ...seed,
        seedId: "tier4-s5-guardian-i18n",
        profiles: [...(seed.profiles ?? []), sibA, sibB],
        transactions: [
          makeTransaction({
            id: "t4-s5-txn-a",
            user_id: sibA.id,
            user_name: sibA.full_name,
            student_id: sibA.student_id ?? "SCH-26-501",
            department_name: sibA.department_name,
            semester_name: sibA.semester_name ?? "Class 9",
            amount: 5000,
            status: "Pending",
          }),
        ],
        invoices: [
          makeInvoice({
            id: "t4-s5-inv-a",
            student_profile_id: sibA.id,
            student_id: sibA.student_id ?? "SCH-26-501",
            student_name: sibA.full_name,
            total_amount: 6500,
            paid_amount: 1500,
            due_amount: 5000,
            status: "Pending",
          }),
        ],
        absentAlerts: [
          makeAbsentAlert({
            id: "t4-s5-alert-a",
            student_profile_id: sibA.id,
            student_id: sibA.student_id ?? "SCH-26-501",
            student_name: sibA.full_name,
            guardian_phone: phone,
            department_id: sibA.department_id,
            course_code: "HM-904",
            course_title: "Higher Mathematics",
            date_str: "2026-11-24",
            teacher_name: "Math Teacher",
            is_acknowledged: false,
          }),
        ],
      });

      // 1. Guardian switches between siblings and acknowledges absent alert
      await page.goto("/guardian");
      await page.locator('input[type="tel"]').first().fill(phone);
      await page.getByRole("button", { name: /View Student/i }).click();

      await expect(
        page.getByRole("button", { name: /Ayan Chowdhury/i }).first()
      ).toBeVisible({ timeout: 15_000 });
      await expect(
        page.getByRole("button", { name: /Irfan Chowdhury/i }).first()
      ).toBeVisible();

      await page.getByRole("button", { name: /Irfan Chowdhury/i }).first().click();
      await expect(page.getByText(/SCH-26-502/i).first()).toBeVisible();

      await page.getByRole("button", { name: /Ayan Chowdhury/i }).first().click();
      await expect(page.getByText(/৳5,000|5,000/).first()).toBeVisible();
      await page.getByRole("button", { name: /^Acknowledge$/i }).first().click();
      await expect(page.getByText(/^Acknowledged$/i).first()).toBeVisible({
        timeout: 10_000,
      });

      // 2. Student logs in and switches portal language EN -> বাংলা -> persists across reload
      await loginViaUi(page, {
        portal: "student",
        identifier: sibA.email,
        expectedUrl: "/dashboard",
      });
      await page.goto("/settings");
      const bnBtn = page.getByRole("tab", { name: /বাংলা/i }).first();
      await expect(bnBtn).toBeVisible({ timeout: 10_000 });
      await bnBtn.click();
      await page.reload();
      await expect(
        page.getByText(/হোম|রুটিন|নোটিশ|সেটিংস/i).first()
      ).toBeVisible({ timeout: 10_000 });

      tracker.assertZeroErrors("Tier4 Scenario 5 guardian siblings & i18n");
    } finally {
      tracker.detach();
    }
  });
});
