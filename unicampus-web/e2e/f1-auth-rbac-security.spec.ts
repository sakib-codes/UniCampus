import { expect, test } from "@playwright/test";
import {
  assertNoHorizontalOverflow,
  attachErrorTrackers,
  waitForRoleGateReady,
} from "./fixtures/assertions";
import {
  loginViaUi,
  makeDepartment,
  makeProfile,
  makeUniversityUgcSeed,
  seedDemoStorage,
  skipIfSupabaseLive,
} from "./fixtures/demo-seed";

test.describe("F1: Web Auth, RBAC & API Security", () => {
  test.describe("Tier 1 — Happy Path", { tag: "@tier1" }, () => {
    test("Student, Faculty, and Super-Admin login via /login lands on respective dashboards", async ({
      browser,
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await loginViaUi(page, {
          portal: "student",
          identifier: "student@institution.edu",
          password: "DemoPass123!",
        });
        await expect(page.locator("body")).toContainText(/Demo Student/i);
        await assertNoHorizontalOverflow(page, "F1 Student /dashboard");
        tracker.assertZeroErrors("F1 Student login");
      } finally {
        tracker.detach();
      }

      const facultyCtx = await browser.newContext();
      const facultyPage = await facultyCtx.newPage();
      const facultyTracker = attachErrorTrackers(facultyPage);
      try {
        await loginViaUi(facultyPage, {
          portal: "faculty",
          identifier: "faculty@institution.edu",
          password: "DemoPass123!",
        });
        await expect(facultyPage.locator("body")).toContainText(/Demo Faculty/i);
        await assertNoHorizontalOverflow(facultyPage, "F1 Faculty /teacher/dashboard");
        facultyTracker.assertZeroErrors("F1 Faculty login");
      } finally {
        facultyTracker.detach();
        await facultyCtx.close();
      }

      const adminCtx = await browser.newContext();
      const adminPage = await adminCtx.newPage();
      const adminTracker = attachErrorTrackers(adminPage);
      try {
        await loginViaUi(adminPage, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });
        await expect(adminPage.locator("body")).toContainText(/Campus Overview/i);
        await expect(adminPage.locator("body")).toContainText(/Demo Administrator/i);
        await assertNoHorizontalOverflow(adminPage, "F1 Super-Admin /admin/dashboard");
        adminTracker.assertZeroErrors("F1 Super-Admin login");
      } finally {
        adminTracker.detach();
        await adminCtx.close();
      }
    });

    test("Faculty is allowed on shared /students Batch Directory", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeUniversityUgcSeed();
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f1-faculty-students",
        });

        await loginViaUi(page, {
          portal: "faculty",
          identifier: "faculty@institution.edu",
          password: "DemoPass123!",
        });

        const res = await page.goto("/students", { waitUntil: "domcontentloaded" });
        expect(res?.status() ?? 0).toBeLessThan(400);
        await expect(page.locator("body")).not.toContainText(/Access Restricted/i);
        // M2 Target: /students Demo Mode currently returns empty STUDENTS_DATA instead of seeded liveProfiles
        await expect(page.locator("body")).toContainText(/Tariq Hasan/i);
        await assertNoHorizontalOverflow(page, "F1 Faculty /students");
        tracker.assertZeroErrors("F1 Faculty /students");
      } finally {
        tracker.detach();
      }
    });

    test("Super-Admin is allowed on /admin/programs and /admin/settings", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/programs", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByRole("heading", { name: /Academic Programs Control Center/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(page.locator("body")).not.toContainText(
          /Institutional Authority Required/i
        );
        await assertNoHorizontalOverflow(page, "F1 Super-Admin /admin/programs");

        await page.goto("/admin/settings", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByRole("heading", { name: /Administrative Settings/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(page.locator("body")).not.toContainText(
          /Institutional Authority Required/i
        );
        await assertNoHorizontalOverflow(page, "F1 Super-Admin /admin/settings");

        tracker.assertZeroErrors("F1 Super-Admin programs & settings");
      } finally {
        tracker.detach();
      }
    });

    test("Dept Admin (cse.admin@institution.edu) is allowed on /admin/users for own CSE department", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const cseDept = makeDepartment({
          id: "dept-cse",
          code: "CSE",
          name: "Computer Science & Engineering",
        });
        const cseStudent = makeProfile({
          id: "stu-cse-1",
          full_name: "Nafisa Rahman",
          email: "nafisa.cse@institution.edu",
          role: "student",
          department_id: "dept-cse",
          department_name: cseDept.name,
          student_id: "26-CSE-1011",
          is_approved: true,
        });
        const cseTeacher = makeProfile({
          id: "tch-cse-1",
          full_name: "Dr. Ashfaq Karim",
          email: "ashfaq.cse@institution.edu",
          role: "teacher",
          department_id: "dept-cse",
          department_name: cseDept.name,
          teacher_code: "FAC-CSE-1044",
          is_approved: true,
        });

        await seedDemoStorage(page, {
          seedId: "f1-dept-admin-own",
          departments: [cseDept],
          profiles: [cseStudent, cseTeacher],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "cse.admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/users", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(/Nafisa Rahman/i);
        await expect(page.locator("body")).toContainText(/Dr\. Ashfaq Karim/i);
        await expect(
          page.getByRole("button", { name: "Manage Nafisa Rahman" })
        ).toBeVisible();
        await assertNoHorizontalOverflow(page, "F1 Dept Admin /admin/users");
        tracker.assertZeroErrors("F1 Dept Admin /admin/users");
      } finally {
        tracker.detach();
      }
    });

    test("Unauthenticated API security probes reject unauthorized access across runtime modes", async ({
      request,
    }) => {
      const gatewayRes = await request.get("/api/admin/finance/gateway-status");
      expect(gatewayRes.status()).toBe(401);
      const gatewayBody = (await gatewayRes.json()) as { error?: string };
      expect(gatewayBody.error).toBeTruthy();

      const resetRes = await request.post("/api/admin/users/reset-password", {
        data: { email: "student@institution.edu", tempPassword: "Password123!" },
      });
      expect([401, 503]).toContain(resetRes.status());
      const resetBody = (await resetRes.json()) as { error?: string };
      expect(resetBody.error).toBeTruthy();

      const sandboxPayRes = await request.post("/api/payments/sandbox/complete", {
        data: { gateway: "bKash", amount: 5000 },
      });
      expect([401, 403, 503]).toContain(sandboxPayRes.status());
      const sandboxPayBody = (await sandboxPayRes.json()) as { error?: string };
      expect(sandboxPayBody.error).toBeTruthy();

      const regCompleteRes = await request.post("/api/register/complete", {
        data: { userId: "not-a-uuid", email: "invalid" },
      });
      expect([400, 503]).toContain(regCompleteRes.status());
    });
  });

  test.describe("Tier 2 — Boundary, Negative & Gate Isolation", { tag: "@tier2" }, () => {
    test("Student is blocked on /teacher/dashboard and /admin/dashboard", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await loginViaUi(page, {
          portal: "student",
          identifier: "student@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/teacher/dashboard", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByRole("heading", { name: /Faculty Access Restricted/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(
          page.getByRole("link", { name: /Return to Student Portal/i })
        ).toHaveAttribute("href", "/dashboard");
        await assertNoHorizontalOverflow(page, "F1 Student blocked /teacher/dashboard");

        await page.goto("/admin/dashboard", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByRole("heading", { name: /Admin Access Restricted/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(
          page.getByRole("link", { name: /Return to Student Portal/i })
        ).toHaveAttribute("href", "/dashboard");
        await assertNoHorizontalOverflow(page, "F1 Student blocked /admin/dashboard");

        tracker.assertZeroErrors("F1 Student blocked gates");
      } finally {
        tracker.detach();
      }
    });

    test("Faculty is blocked on /admin/dashboard with Return to Faculty Portal link", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await loginViaUi(page, {
          portal: "faculty",
          identifier: "faculty@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/dashboard", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByRole("heading", { name: /Admin Access Restricted/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(
          page.getByRole("link", { name: /Return to Faculty Portal/i })
        ).toHaveAttribute("href", "/teacher/dashboard");
        await assertNoHorizontalOverflow(page, "F1 Faculty blocked /admin/dashboard");
        tracker.assertZeroErrors("F1 Faculty blocked gate");
      } finally {
        tracker.detach();
      }
    });

    test("Dept Admin is blocked on /admin/programs and /admin/settings by SuperAdminGate", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await loginViaUi(page, {
          portal: "admin",
          identifier: "cse.admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/programs", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(
          /Institutional Authority Required/i
        );
        await expect(page.locator("body")).toContainText(/Restricted/i);
        await assertNoHorizontalOverflow(page, "F1 Dept Admin blocked /admin/programs");

        await page.goto("/admin/settings", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(
          /Institutional Authority Required/i
        );
        await expect(page.locator("body")).toContainText(/Restricted/i);
        await assertNoHorizontalOverflow(page, "F1 Dept Admin blocked /admin/settings");

        tracker.assertZeroErrors("F1 Dept Admin SuperAdminGate");
      } finally {
        tracker.detach();
      }
    });

    test("Dept Admin on /admin/users cannot see super_admin or other-dept users or admin Manage triggers", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const cseDept = makeDepartment({
          id: "dept-cse",
          code: "CSE",
          name: "Computer Science & Engineering",
        });
        const eeeDept = makeDepartment({
          id: "dept-eee",
          code: "EEE",
          name: "Electrical & Electronic Engineering",
        });

        const cseStudent = makeProfile({
          id: "stu-cse-only",
          full_name: "Sadia CSE Student",
          email: "sadia.cse@institution.edu",
          role: "student",
          department_id: "dept-cse",
          department_name: cseDept.name,
          student_id: "26-CSE-1099",
          is_approved: true,
        });
        const eeeStudent = makeProfile({
          id: "stu-eee-hidden",
          full_name: "Rashed EEE Hidden",
          email: "rashed.eee@institution.edu",
          role: "student",
          department_id: "dept-eee",
          department_name: eeeDept.name,
          student_id: "26-EEE-2099",
          is_approved: true,
        });
        const superAdmin = makeProfile({
          id: "adm-super-hidden",
          full_name: "Central Super Admin Hidden",
          email: "super.hidden@institution.edu",
          role: "admin",
          admin_role: "super_admin",
          department_id: "dept-cse",
          department_name: cseDept.name,
          is_approved: true,
        });
        const peerDeptAdmin = makeProfile({
          id: "adm-cse-peer-hidden",
          full_name: "Peer CSE Admin Hidden",
          email: "peer.cse.admin@institution.edu",
          role: "admin",
          admin_role: "dept_admin",
          department_id: "dept-cse",
          department_name: cseDept.name,
          is_approved: true,
        });

        await seedDemoStorage(page, {
          seedId: "f1-dept-admin-isolation",
          departments: [cseDept, eeeDept],
          profiles: [cseStudent, eeeStudent, superAdmin, peerDeptAdmin],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "cse.admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/users", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(/Sadia CSE Student/i);
        await expect(page.locator("body")).not.toContainText(/Rashed EEE Hidden/i);
        await expect(page.locator("body")).not.toContainText(
          /Central Super Admin Hidden/i
        );
        await expect(page.locator("body")).not.toContainText(/Peer CSE Admin Hidden/i);
        await expect(
          page.getByRole("button", { name: "Manage Central Super Admin Hidden" })
        ).toHaveCount(0);
        await expect(
          page.getByRole("button", { name: "Manage Peer CSE Admin Hidden" })
        ).toHaveCount(0);

        tracker.assertZeroErrors("F1 Dept Admin user isolation");
      } finally {
        tracker.detach();
      }
    });

    test("Rejected Teacher and Rejected Admin see exact Rejected gate copy (never Pending Review)", async ({
      browser,
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const rejectedTeacher = makeProfile({
          id: "tch-rejected-1",
          full_name: "Rejected Faculty Member",
          email: "rejected.teacher@institution.edu",
          role: "teacher",
          is_approved: false,
          account_status: "rejected",
          rejection_reason: "Academic CV is incomplete.",
        });

        await seedDemoStorage(page, {
          seedId: "f1-rejected-teacher",
          profiles: [rejectedTeacher],
          currentUser: rejectedTeacher,
        });

        await page.goto("/teacher/dashboard", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByRole("heading", { name: /Faculty Application Rejected/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(page.locator("body")).not.toContainText(/Account Pending Review/i);
        await expect(page.locator("body")).toContainText(
          /Academic CV is incomplete\./i
        );
        await expect(
          page.getByRole("link", { name: /Re-apply \/ Update Application/i })
        ).toHaveAttribute("href", "/register");
        await assertNoHorizontalOverflow(page, "F1 Rejected Teacher gate");
        tracker.assertZeroErrors("F1 Rejected Teacher gate");
      } finally {
        tracker.detach();
      }

      const adminCtx = await browser.newContext();
      const adminPage = await adminCtx.newPage();
      const adminTracker = attachErrorTrackers(adminPage);
      try {
        const rejectedAdmin = makeProfile({
          id: "adm-rejected-1",
          full_name: "Rejected Admin Member",
          email: "rejected.admin@institution.edu",
          role: "admin",
          admin_role: "dept_admin",
          is_approved: false,
          account_status: "rejected",
          rejection_reason: "Authorization memo missing.",
        });

        await seedDemoStorage(adminPage, {
          seedId: "f1-rejected-admin",
          profiles: [rejectedAdmin],
          currentUser: rejectedAdmin,
        });

        await adminPage.goto("/admin/dashboard", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(adminPage);
        await expect(
          adminPage.getByRole("heading", { name: /Administrative Account Rejected/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(adminPage.locator("body")).not.toContainText(
          /Account Pending Review/i
        );
        await expect(adminPage.locator("body")).toContainText(
          /Authorization memo missing\./i
        );
        await assertNoHorizontalOverflow(adminPage, "F1 Rejected Admin gate");
        adminTracker.assertZeroErrors("F1 Rejected Admin gate");
      } finally {
        adminTracker.detach();
        await adminCtx.close();
      }
    });

    test("Suspended Teacher and Suspended Admin see exact Suspended account gate", async ({
      browser,
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const suspendedTeacher = makeProfile({
          id: "tch-suspended-1",
          full_name: "Suspended Faculty Member",
          email: "suspended.teacher@institution.edu",
          role: "teacher",
          is_approved: true,
          account_status: "suspended",
        });

        await seedDemoStorage(page, {
          seedId: "f1-suspended-teacher",
          profiles: [suspendedTeacher],
          currentUser: suspendedTeacher,
        });

        await page.goto("/teacher/dashboard", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByRole("heading", { name: /Faculty Account Suspended/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(page.locator("body")).not.toContainText(/Account Pending Review/i);
        await assertNoHorizontalOverflow(page, "F1 Suspended Teacher gate");
        tracker.assertZeroErrors("F1 Suspended Teacher gate");
      } finally {
        tracker.detach();
      }

      const adminCtx = await browser.newContext();
      const adminPage = await adminCtx.newPage();
      const adminTracker = attachErrorTrackers(adminPage);
      try {
        const suspendedAdmin = makeProfile({
          id: "adm-suspended-1",
          full_name: "Suspended Admin Member",
          email: "suspended.admin@institution.edu",
          role: "admin",
          admin_role: "dept_admin",
          is_approved: true,
          account_status: "suspended",
        });

        await seedDemoStorage(adminPage, {
          seedId: "f1-suspended-admin",
          profiles: [suspendedAdmin],
          currentUser: suspendedAdmin,
        });

        await adminPage.goto("/admin/dashboard", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(adminPage);
        await expect(
          adminPage.getByRole("heading", { name: /Administrative Account Suspended/i })
        ).toBeVisible({ timeout: 15_000 });
        await expect(adminPage.locator("body")).not.toContainText(
          /Account Pending Review/i
        );
        await assertNoHorizontalOverflow(adminPage, "F1 Suspended Admin gate");
        adminTracker.assertZeroErrors("F1 Suspended Admin gate");
      } finally {
        adminTracker.detach();
        await adminCtx.close();
      }
    });
  });
});
