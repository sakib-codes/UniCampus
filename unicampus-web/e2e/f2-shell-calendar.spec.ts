import { expect, test } from "@playwright/test";
import {
  assertLightAndDarkThemes,
  assertNoHorizontalOverflow,
  attachErrorTrackers,
} from "./fixtures/assertions";
import {
  ATTENDANCE_SESSIONS_MAP_KEY,
  loginViaUi,
  makeAdminSettings,
  makeNotice,
  makeProfile,
  makeRoutineSlot,
  makeSecondarySscSeed,
  makeUniversityUgcSeed,
  seedDemoStorage,
  skipIfSupabaseLive,
} from "./fixtures/demo-seed";

test.describe("F2: Web Shell Navigation, Badges & Calendar Engine", () => {
  test.describe("Tier 1 — Happy Path", { tag: "@tier1" }, () => {
    test("Desktop SideNav landmarks render and collapse/expand cleanly", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await page.setViewportSize({ width: 1440, height: 900 });
        await loginViaUi(page, {
          portal: "student",
          identifier: "student@institution.edu",
          password: "DemoPass123!",
        });

        const sideNav = page.locator('aside[aria-label="Student navigation"]');
        await expect(sideNav).toBeVisible();
        await expect(sideNav).toContainText("Routine");
        await expect(sideNav).toContainText("Notices");
        await expect(sideNav).toContainText("Messages");

        const collapseBtn = sideNav.getByRole("button", {
          name: /Collapse sidebar/i,
        });
        await expect(collapseBtn).toBeVisible();
        await collapseBtn.click();

        const expandBtn = sideNav.getByRole("button", {
          name: /Expand sidebar/i,
        });
        await expect(expandBtn).toBeVisible();
        await expandBtn.click();

        await expect(
          sideNav.getByRole("button", { name: /Collapse sidebar/i })
        ).toBeVisible();
        await assertNoHorizontalOverflow(page, "F2 Desktop SideNav", [
          { name: "desktop-1440", width: 1440, height: 900 },
        ]);
        tracker.assertZeroErrors("F2 Desktop SideNav");
      } finally {
        tracker.detach();
      }
    });

    test("Mobile BottomTabs (360x844) and More options sheet open and close cleanly", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await page.setViewportSize({ width: 360, height: 844 });
        await loginViaUi(page, {
          portal: "student",
          identifier: "student@institution.edu",
          password: "DemoPass123!",
        });

        const mobileNav = page.locator('nav[aria-label="Mobile navigation"]');
        await expect(mobileNav).toBeVisible();
        await expect(mobileNav.getByRole("link", { name: /Home/i })).toBeVisible();
        await expect(
          mobileNav.getByRole("link", { name: /Routine/i })
        ).toBeVisible();

        await mobileNav.getByRole("button", { name: /More/i }).click();
        const moreDialog = page.getByRole("dialog", { name: /More options/i });
        await expect(moreDialog).toBeVisible();
        await expect(moreDialog).toContainText(/Student Menu/i);
        await expect(
          moreDialog.getByRole("link", { name: /Settings/i })
        ).toBeVisible();

        await moreDialog.getByRole("button", { name: /Close menu/i }).click();
        await expect(moreDialog).toBeHidden();
        await assertNoHorizontalOverflow(page, "F2 Mobile BottomTabs", [
          { name: "mobile-360", width: 360, height: 844 },
        ]);
        tracker.assertZeroErrors("F2 Mobile BottomTabs");
      } finally {
        tracker.detach();
      }
    });

    test("Unread notices, unread messages, and Teacher liveAttendance badges render via liveCounts", async ({
      browser,
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await page.setViewportSize({ width: 1440, height: 900 });
        const studentUser = makeProfile({
          id: "stu-badge-1",
          full_name: "Badge Student",
          email: "badge.student@institution.edu",
          role: "student",
          department_id: "dept-cse",
          is_approved: true,
        });

        await seedDemoStorage(page, {
          seedId: "f2-student-badges",
          profiles: [studentUser],
          currentUser: studentUser,
          notices: [
            makeNotice({
              id: "f2-notice-1",
              title: "Exam Notice 1",
              status: "Published",
              target_role: "student",
            }),
            makeNotice({
              id: "f2-notice-2",
              title: "Exam Notice 2",
              status: "Published",
              target_role: "all",
            }),
          ],
        });

        await page.addInitScript((userId: string) => {
          window.localStorage.setItem(
            `unicampus:messenger-v2:${userId}`,
            JSON.stringify([
              {
                id: "peer-1",
                name: "Dr. Karim",
                role: "Faculty",
                category: "faculty",
                avatar: "",
                isOnline: true,
                lastActive: "Now",
                unreadCount: 3,
                lastMessage: "Please submit lab report",
                lastTime: "10:00 AM",
                messages: [],
                sharedFiles: [],
                sharedPhotos: [],
              },
            ])
          );
        }, studentUser.id);

        await page.goto("/dashboard", { waitUntil: "domcontentloaded" });
        const studentNav = page.locator('aside[aria-label="Student navigation"]');
        await expect(studentNav.locator('a[href="/notices"]')).toContainText("2");
        await expect(studentNav.locator('a[href="/messages"]')).toContainText("3");
        tracker.assertZeroErrors("F2 Student liveCounts badges");
      } finally {
        tracker.detach();
      }

      const teacherCtx = await browser.newContext({
        viewport: { width: 1440, height: 900 },
      });
      const teacherPage = await teacherCtx.newPage();
      const teacherTracker = attachErrorTrackers(teacherPage);
      try {
        const teacherUser = makeProfile({
          id: "tch-badge-1",
          full_name: "Badge Faculty",
          email: "badge.teacher@institution.edu",
          role: "teacher",
          department_id: "dept-cse",
          is_approved: true,
        });

        await seedDemoStorage(teacherPage, {
          seedId: "f2-teacher-live-badge",
          profiles: [teacherUser],
          currentUser: teacherUser,
        });

        await teacherPage.addInitScript(
          ({ key, instructorId }: { key: string; instructorId: string }) => {
            window.localStorage.setItem(
              key,
              JSON.stringify({
                "CSE101::A::2026-06-01": {
                  session: {
                    sessionId: "sess-live-1",
                    instructorId,
                    courseCode: "CSE101",
                    courseName: "Structured Programming",
                    section: "A",
                    room: "AB-402",
                    instructor: "Badge Faculty",
                    topic: "Arrays",
                    dateStr: "2026-06-01",
                    currentToken: "tok-1",
                    currentPin: "123456",
                    validTokens: ["tok-1"],
                    rotationCount: 1,
                    expiresAt: Date.now() + 60_000,
                    totalSeconds: 15,
                    isRotating: true,
                    isLive: true,
                    totalEnrolled: 40,
                  },
                  roster: [],
                  updatedAt: Date.now(),
                },
              })
            );
          },
          { key: ATTENDANCE_SESSIONS_MAP_KEY, instructorId: teacherUser.id }
        );

        await teacherPage.goto("/teacher/dashboard", {
          waitUntil: "domcontentloaded",
        });
        const teacherNav = teacherPage.locator(
          'aside[aria-label="Faculty navigation"]'
        );
        await expect(
          teacherNav.locator('a[href="/teacher/attendance"]')
        ).toContainText("Live");
        teacherTracker.assertZeroErrors("F2 Teacher liveAttendance badge");
      } finally {
        teacherTracker.detach();
        await teacherCtx.close();
      }
    });

    test("Student /routine WeeklyMatrixView displays Sunday (day_of_week=0) through Thursday", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const student = seed.profiles?.[0];
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f2-weekly-matrix-sun-thu",
          currentUser: student,
        });

        await page.goto("/routine", { waitUntil: "domcontentloaded" });
        // Daily view includes Sunday slot from day_of_week=0
        await page.getByRole("button", { name: /Sunday/i }).click();
        await expect(page.locator("body")).toContainText(/136/);
        await expect(page.locator("body")).toContainText(/Physics/i);

        // Weekly Matrix view displays Sunday through Thursday columns
        await page.getByRole("button", { name: /Weekly Matrix/i }).click();
        // M2 Target: /routine passes routines={undefined} in local-sandbox so WeeklyMatrixView renders empty state instead of table
        const table = page.locator("table");
        await expect(table).toBeVisible();
        const headers = table.locator("thead th");
        await expect(headers).toContainText([
          "Time Slot",
          "Sunday",
          "Monday",
          "Tuesday",
          "Wednesday",
          "Thursday",
        ]);
        await assertNoHorizontalOverflow(page, "F2 WeeklyMatrixView Sun-Thu");
        tracker.assertZeroErrors("F2 WeeklyMatrixView Sun-Thu");
      } finally {
        tracker.detach();
      }
    });

    test("/admin/settings weekly holiday configuration updates active working days", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        await seedDemoStorage(page, {
          ...makeUniversityUgcSeed(),
          seedId: "f2-settings-holidays",
          settings: makeAdminSettings({ weeklyHolidays: ["Fri", "Sat"] }),
        });

        await loginViaUi(page, {
          portal: "admin",
          identifier: "admin@institution.edu",
          password: "DemoPass123!",
        });

        await page.goto("/admin/settings", { waitUntil: "domcontentloaded" });
        await expect(
          page.getByText(/Weekly Holidays \(Campus Off-Days\)/i)
        ).toBeVisible();
        await expect(page.getByText(/5 working days \/ week/i)).toBeVisible();

        const satBtn = page.locator("button[title^='Saturday']");
        await satBtn.click();
        await expect(page.getByText(/6 working days \/ week/i)).toBeVisible();

        await page.getByRole("button", { name: /Save Changes/i }).click();
        await expect(
          page.getByText(/System settings saved and synced across portals/i)
        ).toBeVisible();

        await page.goto("/admin/routine", { waitUntil: "domcontentloaded" });
        await expect(page.getByRole("button", { name: /^Sat$/i })).toBeVisible();
        await expect(page.getByRole("button", { name: /^Fri$/i })).toHaveCount(0);

        tracker.assertZeroErrors("F2 Admin settings weeklyHolidays");
      } finally {
        tracker.detach();
      }
    });
  });

  test.describe("Tier 2 — Boundary, Calendar Rules & Theme Integrity", { tag: "@tier2" }, () => {
    test("WeeklyMatrixView excludes Friday and Saturday when weeklyHolidays is ['Fri', 'Sat']", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeUniversityUgcSeed();
        const student = seed.profiles?.[0];
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f2-exclude-fri-sat",
          currentUser: student,
          settings: makeAdminSettings({ weeklyHolidays: ["Fri", "Sat"] }),
          routines: [
            makeRoutineSlot({
              id: "rtn-sun",
              day_of_week: 0,
              subject_code: "CSE101",
              semester_name: "1st Semester",
            }),
            makeRoutineSlot({
              id: "rtn-fri-hidden",
              day_of_week: 5,
              subject_code: "FRI999",
              semester_name: "1st Semester",
            }),
            makeRoutineSlot({
              id: "rtn-sat-hidden",
              day_of_week: 6,
              subject_code: "SAT999",
              semester_name: "1st Semester",
            }),
          ],
        });

        await page.goto("/routine", { waitUntil: "domcontentloaded" });
        await page.getByRole("button", { name: /Weekly Matrix/i }).click();

        // M2 Target: /routine passes routines={undefined} in local-sandbox so WeeklyMatrixView renders empty state instead of table
        const headerText = await page.locator("table thead").innerText();
        expect(headerText).toContain("Sunday");
        expect(headerText).toContain("Thursday");
        expect(headerText).not.toContain("Friday");
        expect(headerText).not.toContain("Saturday");

        tracker.assertZeroErrors("F2 WeeklyMatrixView excludes Fri/Sat");
      } finally {
        tracker.detach();
      }
    });

    test("/routine defaults to Sunday (or active BD working day, not hardcoded Monday)", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const student = seed.profiles?.[0];
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f2-routine-default-sunday",
          currentUser: student,
          settings: makeAdminSettings({ weeklyHolidays: ["Fri", "Sat"] }),
        });

        await page.goto("/routine", { waitUntil: "load" });
        await page
          .getByRole("status", { name: /Verifying session/i })
          .waitFor({ state: "detached", timeout: 15_000 });
        const sundayDayBtn = page.getByRole("button", { name: /Sunday/i });
        await expect(sundayDayBtn).toBeVisible({ timeout: 15_000 });
        const activeDayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday"];
        const todayFullName = [
          "Sunday",
          "Monday",
          "Tuesday",
          "Wednesday",
          "Thursday",
          "Friday",
          "Saturday",
        ][new Date().getDay()];
        const expectedActiveDay = activeDayNames.includes(todayFullName)
          ? todayFullName
          : "Sunday";
        await expect(
          page.getByRole("button", { name: new RegExp(expectedActiveDay, "i") })
        ).toHaveClass(/font-semibold/);

        // When Mon–Sat are configured as holidays, /routine must default to Sunday (never hardcoded Monday)
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f2-routine-default-sunday-only",
          currentUser: student,
          settings: makeAdminSettings({
            weeklyHolidays: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
          }),
        });
        await page.goto("/routine", { waitUntil: "load" });
        await page
          .getByRole("status", { name: /Verifying session/i })
          .waitFor({ state: "detached", timeout: 15_000 });
        await expect(page.getByRole("button", { name: /Sunday/i })).toBeVisible({
          timeout: 15_000,
        });
        await expect(page.getByRole("button", { name: /Sunday/i })).toHaveClass(
          /font-semibold/
        );
        tracker.assertZeroErrors("F2 /routine default day");
      } finally {
        tracker.detach();
      }
    });

    test("/teacher/routine respects weeklyHolidays (excludes Saturday when holiday, includes Sun–Thu)", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        const teacher = seed.profiles?.[1];
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f2-teacher-routine-holidays",
          currentUser: teacher,
          settings: makeAdminSettings({ weeklyHolidays: ["Fri", "Sat"] }),
        });

        await page.goto("/teacher/routine", { waitUntil: "domcontentloaded" });
        await expect(page.getByRole("tab", { name: /Sunday/i })).toBeVisible();
        await expect(page.getByRole("tab", { name: /Thursday/i })).toBeVisible();
        // M2 Target: /teacher/routine must derive active weekdays from adminSettings.weeklyHolidays (exclude Saturday when holiday)
        await expect(page.getByRole("tab", { name: /Saturday/i })).toHaveCount(0);
        tracker.assertZeroErrors("F2 /teacher/routine weeklyHolidays");
      } finally {
        tracker.detach();
      }
    });

    test("Responsive 360x844 & 1440x900 light/dark theme sweep across shell and /routine has 0 overflow and 0 errors", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeUniversityUgcSeed();
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f2-theme-sweep",
          currentUser: seed.profiles?.[0],
        });

        for (const route of ["/dashboard", "/routine"]) {
          await page.goto(route, { waitUntil: "load" });
          await assertLightAndDarkThemes(page, `F2 ${route}`, { tracker });
        }

        tracker.assertZeroErrors("F2 Light/Dark theme sweep");
      } finally {
        tracker.detach();
      }
    });

    test("Empty routine slot state renders gracefully without console or page errors", async ({
      page,
    }, testInfo) => {
      await skipIfSupabaseLive(page, testInfo);
      const tracker = attachErrorTrackers(page);
      try {
        const seed = makeSecondarySscSeed();
        await seedDemoStorage(page, {
          ...seed,
          seedId: "f2-empty-routine",
          currentUser: seed.profiles?.[0],
          routines: [
            makeRoutineSlot({
              id: "rtn-only-sun",
              day_of_week: 0,
              subject_code: "136",
              subject_title: "Physics",
              semester_name: "Class 9",
            }),
          ],
        });

        await page.goto("/routine", { waitUntil: "domcontentloaded" });
        await page.getByRole("button", { name: /Thursday/i }).click();
        await expect(
          page.getByText(/No scheduled lectures matching criteria for Thursday/i)
        ).toBeVisible();
        await assertNoHorizontalOverflow(page, "F2 Empty routine");
        tracker.assertZeroErrors("F2 Empty routine");
      } finally {
        tracker.detach();
      }
    });
  });
});
