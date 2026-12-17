import { expect, test } from "@playwright/test";
import {
  assertLightAndDarkThemes,
  assertNoHorizontalOverflow,
  attachErrorTrackers,
} from "./fixtures/assertions";
import {
  getRuntimeMode,
  loginViaUi,
  makeGuardianDemoSeed,
  seedDemoStorage,
} from "./fixtures/demo-seed";

test.describe("UniCampus Web Smoke Suite", { tag: "@smoke" }, () => {
  test("public, auth, and guardian routes render with 0 errors, 0 horizontal overflow, and Light/Dark theme integrity", async ({
    page,
  }) => {
    const tracker = attachErrorTrackers(page);
    try {
      const publicRoutes = [
        { path: "/", heading: /UniCampus/i },
        { path: "/splash", heading: /UniCampus/i },
        { path: "/login", heading: /Sign in to/i },
        { path: "/register", heading: /Join/i },
        { path: "/forgot-password", heading: /Reset your password/i },
        { path: "/guardian", heading: /Parent & Guardian Portal/i },
      ];

      for (const route of publicRoutes) {
        const res = await page.goto(route.path, { waitUntil: "load" });
        expect(res?.status() ?? 0, `HTTP status for ${route.path}`).toBeLessThan(400);
        await expect(page.locator("body")).toContainText(route.heading);
        await assertNoHorizontalOverflow(page, route.path);
      }

      // Verify key interactive landmarks and Light/Dark theme toggle on /login
      await page.goto("/login", { waitUntil: "load" });
      await expect(page.locator("#login-identifier")).toBeVisible();
      await expect(page.locator("#login-password")).toBeVisible();
      await expect(page.getByRole("button", { name: /^Sign in$/i })).toBeVisible();
      await expect(page.getByRole("link", { name: /Forgot password\?/i })).toHaveAttribute(
        "href",
        "/forgot-password"
      );
      await expect(page.getByRole("link", { name: /Create account/i })).toHaveAttribute(
        "href",
        "/register"
      );
      await expect(page.getByRole("link", { name: /Parent \/ Guardian Portal/i })).toHaveAttribute(
        "href",
        "/guardian"
      );
      await assertLightAndDarkThemes(page, "/login", { tracker });

      await page.goto("/register", { waitUntil: "domcontentloaded" });
      await expect(page.getByText(/Admissions & Onboarding/i)).toBeVisible();
      await expect(page.getByRole("button", { name: /I'm a Student/i })).toBeVisible();
      await expect(page.getByRole("button", { name: /Check Status/i })).toBeVisible();

      await page.goto("/forgot-password", { waitUntil: "domcontentloaded" });
      await expect(page.locator("#reset-email")).toBeVisible();
      await expect(page.getByRole("button", { name: /Send Recovery Email/i })).toBeVisible();

      await page.goto("/guardian", { waitUntil: "domcontentloaded" });
      await expect(page.locator('input[type="tel"]')).toBeVisible();
      await expect(page.getByRole("button", { name: /View Student/i })).toBeVisible();

      tracker.assertZeroErrors("public routes");
    } finally {
      tracker.detach();
    }
  });

  test("unauthenticated finance gateway-status API returns 401 and health API reports valid runtime mode", async ({
    request,
  }) => {
    const gatewayRes = await request.get("/api/admin/finance/gateway-status");
    expect(gatewayRes.status()).toBe(401);
    const gatewayBody = (await gatewayRes.json()) as { error?: string };
    expect(gatewayBody.error).toBeTruthy();

    const healthRes = await request.get("/api/health");
    expect(healthRes.status()).toBe(200);
    const healthBody = (await healthRes.json()) as { status?: string; mode?: string };
    expect(healthBody.status).toBe("ok");
    expect(["supabase-live", "local-sandbox"]).toContain(healthBody.mode);
  });

  test("protected routes & role guards behave accurately for active runtime mode", async ({
    browser,
    page,
  }) => {
    const mode = await getRuntimeMode(page);
    const tracker = attachErrorTrackers(page);

    try {
      if (mode === "supabase-live") {
        const protectedWithNext = [
          "/dashboard",
          "/teacher/dashboard",
          "/admin/dashboard",
          "/settings",
          "/routine",
          "/profile",
        ];

        for (const route of protectedWithNext) {
          await page.goto(route, { waitUntil: "domcontentloaded" });
          const current = new URL(page.url());
          expect(current.pathname, `Redirect path for ${route}`).toBe("/login");
          expect(current.searchParams.get("next"), `next param for ${route}`).toBe(route);
          await assertNoHorizontalOverflow(page, `${route} -> login redirect`);
        }

        await page.goto("/admin", { waitUntil: "domcontentloaded" });
        expect(new URL(page.url()).pathname).toBe("/login");
        await assertNoHorizontalOverflow(page, "/admin -> login redirect");
      } else {
        // Post-Phase-49 local-sandbox Demo Mode: explicit credential login & cross-role guards
        await loginViaUi(page, {
          portal: "student",
          identifier: "student@institution.edu",
          password: "DemoPass123!",
        });
        await expect(page.locator("body")).toContainText(/Demo Student/i);
        await assertLightAndDarkThemes(page, "/dashboard (demo student)", { tracker });

        for (const studentRoute of ["/routine", "/profile", "/settings"]) {
          const res = await page.goto(studentRoute, { waitUntil: "domcontentloaded" });
          expect(res?.status() ?? 0).toBeLessThan(400);
          await assertNoHorizontalOverflow(page, `${studentRoute} (demo student)`);
        }

        // Cross-role restriction gates for Student
        await page.goto("/teacher/dashboard", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(/Faculty Access Restricted/i);
        await assertNoHorizontalOverflow(page, "/teacher/dashboard (restricted)");

        await page.goto("/admin/dashboard", { waitUntil: "domcontentloaded" });
        await expect(page.locator("body")).toContainText(/Admin Access Restricted/i);
        await assertNoHorizontalOverflow(page, "/admin/dashboard (restricted)");

        // Faculty context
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
          await assertNoHorizontalOverflow(facultyPage, "/teacher/dashboard (demo faculty)");

          await facultyPage.goto("/admin/dashboard", { waitUntil: "domcontentloaded" });
          await expect(facultyPage.locator("body")).toContainText(/Admin Access Restricted/i);
          await assertNoHorizontalOverflow(
            facultyPage,
            "/admin/dashboard (demo faculty restricted)"
          );

          facultyTracker.assertZeroErrors("demo faculty flow");
        } finally {
          facultyTracker.detach();
          await facultyCtx.close();
        }

        // Admin context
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
          await assertNoHorizontalOverflow(adminPage, "/admin/dashboard (demo admin)");

          adminTracker.assertZeroErrors("demo admin flow");
        } finally {
          adminTracker.detach();
          await adminCtx.close();
        }

        // Guardian Demo lookup with explicit post-Phase-49 localStorage seed
        const guardianCtx = await browser.newContext();
        const guardianPage = await guardianCtx.newPage();
        const guardianTracker = attachErrorTrackers(guardianPage);
        try {
          await seedDemoStorage(guardianPage, makeGuardianDemoSeed());
          await guardianPage.goto("/guardian", { waitUntil: "load" });

          const phoneInput = guardianPage.locator('input[type="tel"]');
          await phoneInput.waitFor({ state: "visible" });
          await phoneInput.fill("01711552019");
          await expect(phoneInput).toHaveValue("01711552019");
          await guardianPage.getByRole("button", { name: /View Student/i }).click();
          await expect(guardianPage.locator("body")).toContainText(/Tanvir Mahmud/i);
          await expect(guardianPage.locator("body")).toContainText(/26-CSE-1009/i);
          await assertNoHorizontalOverflow(guardianPage, "/guardian (demo lookup match)");

          await phoneInput.fill("01999999999");
          await guardianPage.getByRole("button", { name: /View Student/i }).click();
          await expect(guardianPage.locator("body")).toContainText(
            /No student linked to this guardian phone/i
          );
          await assertNoHorizontalOverflow(guardianPage, "/guardian (demo lookup empty)");

          guardianTracker.assertZeroErrors("guardian demo lookup");
        } finally {
          guardianTracker.detach();
          await guardianCtx.close();
        }
      }

      tracker.assertZeroErrors("role/guard checks");
    } finally {
      tracker.detach();
    }
  });
});
