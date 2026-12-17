import { expect, test } from "@playwright/test";
import {
  assertNoHorizontalOverflow,
  attachErrorTrackers,
  waitForRoleGateReady,
} from "./fixtures/assertions";
import {
  loginViaUi,
  makeAdminSettings,
  makeDepartment,
  makeProfile,
  makeRoutineSlot,
  makeSecondarySscSeed,
  makeUniversityUgcSeed,
  seedDemoStorage,
  skipIfSupabaseLive,
} from "./fixtures/demo-seed";

test.describe("F4: Web Admin Portal Governance", () => {
  test.describe("Tier 1 — Happy Path", { tag: "@tier1" }, () => {
    test("/admin/programs applies institution preset and toggles program ON/OFF cleanly", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f4-programs-preset",
        });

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

        // Apply "Full School (Play – Class 10)" preset and confirm modal
        await page
          .getByRole("button", { name: /Full School \(Play – Class 10\)/i })
          .click();
        await page.getByRole("button", { name: /^Apply Preset$/i }).click();

        await expect(
          page.getByText(/Applied "Full School \(Play – Class 10\)" campus preset/i)
        ).toBeVisible();

        // Dismiss starter seed modal if shown (target explicit Skip for Now button, not backdrop Close)
        const skipBtn = page.getByRole("button", { name: /Skip for Now/i });
        if (await skipBtn.isVisible({ timeout: 2000 }).catch(() => false)) {
          await skipBtn.click();
        }

        // Toggle HSC College ON via Switch aria-label
        const hscSwitch = page.getByRole("switch", {
          name: /Toggle Higher Secondary College/i,
        });
        await hscSwitch.click();
        const hscSkipBtn = page.getByRole("button", { name: /Skip for Now/i });
        if (await hscSkipBtn.isVisible({ timeout: 1500 }).catch(() => false)) {
          await hscSkipBtn.click();
        }
        await expect(page.locator("body")).toContainText(/HSC/i);
        await assertNoHorizontalOverflow(page, "F4 /admin/programs");
        tracker.assertZeroErrors("F4 /admin/programs");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/departments displays unit overview and creates a new academic unit", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f4-departments-create",
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/departments", { waitUntil: "domcontentloaded" });
        await expect(
          page.locator("body")
        ).toContainText(/Computer Science & Engineering/i);

        await page.getByRole("button", { name: /Add Department/i }).click();
        await page.locator("#add-dept-name").fill("Civil Engineering");
        await page.locator("#add-dept-code").fill("CEE");
        await page.locator("#add-dept-hod").fill("Prof. Dr. Tariqul Anam");
        await page
          .getByRole("button", { name: /Confirm & Provision Unit/i })
          .click();

        await expect(
          page.getByText(/Created Civil Engineering \(CEE\)/i)
        ).toBeVisible();
        // Close curriculum drawer opened after creation and verify card rendered
        await page.keyboard.press("Escape");
        await expect(page.locator("body")).toContainText(/Civil Engineering/i);
        await assertNoHorizontalOverflow(page, "F4 /admin/departments");
        tracker.assertZeroErrors("F4 /admin/departments");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/users filter tabs, ID Card Queue tab, user approval, and academic hold work end-to-end", async ({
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
        const pendingStudent = makeProfile({
          id: "stu-pending-f4",
          full_name: "Mehedi Pending",
          email: "mehedi.pending@institution.edu",
          role: "student",
          department_id: cseDept.id,
          department_name: cseDept.name,
          student_id: "26-CSE-1055",
          is_approved: false,
          account_status: "pending",
        });
        const activeFaculty = makeProfile({
          id: "tch-active-f4",
          full_name: "Dr. Farhana Active",
          email: "farhana.active@institution.edu",
          role: "teacher",
          department_id: cseDept.id,
          department_name: cseDept.name,
          teacher_code: "FAC-CSE-1055",
          is_approved: true,
        });

        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f4-users-governance",
          departments: [cseDept],
          profiles: [pendingStudent, activeFaculty],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/users", { waitUntil: "domcontentloaded" });

        // Switch to ID Card Print Queue tab and back to User Directory
        await page.getByRole("tab", { name: /ID Card Print Queue/i }).click();
        await expect(page.locator("body")).toContainText(/ID Card/i);
        await page.getByRole("tab", { name: /User Directory/i }).click();

        // Filter by Students tab & Faculty tab
        await page.getByRole("tab", { name: /Students/i }).click();
        await expect(page.locator("body")).toContainText(/Mehedi Pending/i);
        await expect(page.locator("body")).not.toContainText(/Dr\. Farhana Active/i);

        // Approve pending student
        const row = page.locator("tbody tr", { hasText: "Mehedi Pending" });
        await row.getByRole("button", { name: /^Approve$/i }).click();
        await expect(row).toContainText("Active");

        // Place Academic Hold via Manage menu
        await row
          .getByRole("button", { name: "Manage Mehedi Pending" })
          .click();
        await page
          .getByRole("menuitem", { name: /Academic Hold/i })
          .click();
        await page
          .locator("#hold-reason-input")
          .fill("Incomplete prerequisite clearance.");
        await page.getByRole("button", { name: /^Place Hold$/i }).click();
        await expect(row).toContainText("Academic Hold");

        await assertNoHorizontalOverflow(page, "F4 /admin/users");
        tracker.assertZeroErrors("F4 /admin/users");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/routine displays demo slots, switches Sun–Thu days, and assigns a free slot", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f4-routine-demo-add",
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/routine", { waitUntil: "domcontentloaded" });
        await waitForRoleGateReady(page);
        await expect(
          page.getByRole("heading", { name: /Master Routine & Room Allocation/i })
        ).toBeVisible({ timeout: 15_000 });

        // Sun-Thu buttons visible
        for (const d of ["Sun", "Mon", "Tue", "Wed", "Thu"]) {
          await expect(
            page.getByRole("button", { name: new RegExp(`^${d}$`, "i") })
          ).toBeVisible();
        }

        await page.getByRole("button", { name: /^Thu$/i }).click();
        const freeSlotBtn = page
          .getByRole("button", { name: /Free Slot/i })
          .first();
        await freeSlotBtn.click();
        await expect(page.locator("body")).toContainText(/Assigned .* to /i);

        await assertNoHorizontalOverflow(page, "F4 /admin/routine");
        tracker.assertZeroErrors("F4 /admin/routine");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/results BilingualToggle print preview and /admin/certificates issuance work cleanly", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const student = seed.profiles![0];
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f4-results-bilingual-certs",
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/results", { waitUntil: "domcontentloaded" });
        await page
          .locator("tbody tr", { hasText: student.full_name })
          .getByRole("button", { name: /Marksheet/i })
          .click();
        const marksheetDialog = page.getByRole("dialog");
        await expect(
          marksheetDialog.getByText(/Official Academic Progress Report Card/i)
        ).toBeVisible();
        await marksheetDialog.getByRole("tab", { name: "বাংলা" }).click();
        await expect(
          marksheetDialog.getByText(/একাডেমিক প্রগ্রেস রিপোর্ট কার্ড/i)
        ).toBeVisible();
        await page.keyboard.press("Escape");

        await page.goto("/admin/certificates", { waitUntil: "domcontentloaded" });
        await page
          .getByRole("button", { name: /Issue & Preview Certificate/i })
          .click();
        await expect(
          page.getByText(/Issued official certificate/i)
        ).toBeVisible();
        await expect(page.locator("body")).toContainText(student.full_name);

        await assertNoHorizontalOverflow(page, "F4 /admin/certificates");
        tracker.assertZeroErrors("F4 Bilingual & Certificates");
      } finally {
        tracker.detach();
      }
    });
  });

  test.describe("Tier 2 — Edge Cases, Conflicts & Persistence", { tag: "@tier2" }, () => {
    test("/admin/routine respects useAdminAuth().isDemoMode and publishes slots locally", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f4-routine-demo-publish",
          routines: [],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/routine", { waitUntil: "domcontentloaded" });
        // Assign a free slot in Demo Mode, then publish locally
        await page.getByRole("button", { name: /Free Slot/i }).first().click();
        await expect(page.locator("body")).toContainText(/CSE/i);

        await page
          .getByRole("button", { name: /Publish Timetable/i })
          .click();
        const confirmBtn = page.getByRole("button", {
          name: /Confirm & Deploy Routine/i,
        });
        await confirmBtn.click();
        await expect(page.locator("body")).toContainText(/Published \d+ timetable/i);
        tracker.assertZeroErrors("F4 /admin/routine isDemoMode");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/routine conflict detection highlights double-booked room/faculty slots", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeUniversityUgcSeed();
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f4-routine-conflict",
          routines: [
            makeRoutineSlot({
              id: "rtn-conf-1",
              subject_code: "CSE101",
              subject_title: "Structured Programming",
              day_of_week: 0,
              start_time: "08:30 AM",
              end_time: "10:00 AM",
              room: "AB1-302",
              teacher_name: "Prof. Kamrul Ahsan",
              teacher_id: "tch-ugc-1",
            }),
            makeRoutineSlot({
              id: "rtn-conf-2",
              subject_code: "CSE201",
              subject_title: "Data Structures",
              day_of_week: 0,
              start_time: "08:30 AM",
              end_time: "10:00 AM",
              room: "AB1-302",
              teacher_name: "Prof. Kamrul Ahsan",
              teacher_id: "tch-ugc-1",
            }),
          ],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/routine", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(/Conflict/i);
        tracker.assertZeroErrors("F4 /admin/routine conflicts");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/users handles empty search gracefully and rejects pending user with reason", async ({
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
        const applicant = makeProfile({
          id: "stu-reject-f4",
          full_name: "Rina Applicant",
          email: "rina.applicant@institution.edu",
          role: "student",
          department_id: cseDept.id,
          department_name: cseDept.name,
          student_id: "26-CSE-1077",
          is_approved: false,
          account_status: "pending",
        });

        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f4-users-search-reject",
          departments: [cseDept],
          profiles: [applicant],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/users", { waitUntil: "domcontentloaded" });
        const searchInput = page.getByLabel(/Search users by name, email, or ID/i);
        await searchInput.fill("ZZZ_NONEXISTENT_USER_999");
        await expect(
          page.getByText(/No user accounts matched your filters/i).first()
        ).toBeVisible();
        await page.getByRole("button", { name: /Clear All Filters/i }).click();
        await expect(page.locator("body")).toContainText(/Rina Applicant/i);

        // Reject applicant with reason
        const row = page.locator("tbody tr", { hasText: "Rina Applicant" });
        await row.getByRole("button", { name: /^Reject$/i }).click();
        await page
          .getByPlaceholder(/Write a clear explanation/i)
          .fill("Admission payment TrxID could not be verified.");
        await page
          .getByRole("button", { name: /Confirm Rejection & Send Note/i })
          .click();
        await expect(row).toContainText("Rejected");

        tracker.assertZeroErrors("F4 /admin/users empty search & reject");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/finance (0 dues) and /admin/analytics (empty/mixed scale) render cleanly without NaN or errors", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f4-finance-analytics-edge",
          transactions: [],
          wages: [],
          notices: [],
          profiles: [],
          departments: [],
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/finance", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(/৳0/);
        await expect(page.locator("body")).not.toContainText(/NaN/);
        await assertNoHorizontalOverflow(page, "F4 /admin/finance 0 dues");

        await page.goto("/admin/analytics", { waitUntil: "domcontentloaded" });
        await expect(
          page.getByText(/No department data to chart yet/i)
        ).toBeVisible();
        await expect(page.locator("body")).not.toContainText(/NaN/);
        await assertNoHorizontalOverflow(page, "F4 /admin/analytics empty");

        tracker.assertZeroErrors("F4 Finance & Analytics edge states");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/settings prevents 7-day holiday selection and persists branding across reload", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f4-settings-holidays-branding",
          settings: makeAdminSettings({
            weeklyHolidays: ["Sun", "Mon", "Tue", "Wed", "Fri", "Sat"],
          }),
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/settings", { waitUntil: "domcontentloaded" });
        // Attempt to mark the 7th remaining day (Thu) as holiday -> blocked
        await page.locator("button[title^='Thursday']").click();
        await expect(
          page.getByText(/At least 1 working day must remain active/i)
        ).toBeVisible();

        // Switch to Institution & Branding tab, edit name, save, and reload
        await page
          .getByRole("button", { name: /Institution & Branding/i })
          .click();
        const nameInput = page.locator("#branding-inst-name");
        await nameInput.fill("Dhaka Heritage College");
        await page.getByRole("button", { name: /Save Changes/i }).click();
        await expect(
          page.getByText(/System settings saved and synced across portals/i)
        ).toBeVisible();

        await page.reload({ waitUntil: "domcontentloaded" });
        await page
          .getByRole("button", { name: /Institution & Branding/i })
          .click();
        await expect(page.locator("#branding-inst-name")).toHaveValue(
          "Dhaka Heritage College"
        );
        await expect(
          page.locator('aside[aria-label="Admin navigation"]')
        ).toContainText("Dhaka Heritage College");

        tracker.assertZeroErrors("F4 /admin/settings 7-day guard & branding");
      } finally {
        tracker.detach();
      }
    });
  });
});
