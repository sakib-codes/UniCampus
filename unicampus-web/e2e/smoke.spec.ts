import { expect, test, type ConsoleMessage, type Page } from "@playwright/test";

const VIEWPORTS = [
  { name: "mobile-360", width: 360, height: 844 },
  { name: "desktop-1440", width: 1440, height: 900 },
] as const;

interface PageErrorTracker {
  consoleErrors: string[];
  pageErrors: string[];
  detach: () => void;
}

function attachErrorTracker(page: Page): PageErrorTracker {
  const consoleErrors: string[] = [];
  const pageErrors: string[] = [];

  const onConsole = (msg: ConsoleMessage) => {
    if (msg.type() === "error") {
      consoleErrors.push(msg.text());
    }
  };
  const onPageError = (err: Error) => {
    pageErrors.push(err.message);
  };

  page.on("console", onConsole);
  page.on("pageerror", onPageError);

  return {
    consoleErrors,
    pageErrors,
    detach: () => {
      page.off("console", onConsole);
      page.off("pageerror", onPageError);
    },
  };
}

async function assertNoHorizontalOverflow(page: Page, label: string): Promise<void> {
  for (const vp of VIEWPORTS) {
    await page.setViewportSize({ width: vp.width, height: vp.height });
    await page.waitForTimeout(100);
    const metrics = await page.evaluate(() => ({
      scrollWidth: document.documentElement.scrollWidth,
      innerWidth: window.innerWidth,
    }));
    expect(
      metrics.scrollWidth,
      `${label} exceeded viewport width at ${vp.name} (${metrics.scrollWidth} > ${metrics.innerWidth})`
    ).toBeLessThanOrEqual(metrics.innerWidth);
  }
}

async function getHealthMode(page: Page): Promise<"supabase-live" | "local-sandbox"> {
  const res = await page.request.get("/api/health");
  const body = (await res.json()) as { mode?: string };
  return body.mode === "supabase-live" ? "supabase-live" : "local-sandbox";
}

test.describe("UniCampus Web Smoke Suite", () => {
  test("public, auth, and guardian routes render with 0 errors and 0 horizontal overflow", async ({
    page,
  }) => {
    const tracker = attachErrorTracker(page);
    try {
      const publicRoutes = [
        { path: "/", heading: /UniCampus/i },
        { path: "/splash", heading: /UniCampus/i },
        { path: "/login", heading: /Sign in to/i },
        { path: "/register", heading: /Join/i },
        { path: "/forgot-password", heading: /Reset your password/i },
        { path: "/guardian", heading: /Check Your Child's Attendance, Results & Dues/i },
      ];

      for (const route of publicRoutes) {
        const res = await page.goto(route.path, { waitUntil: "domcontentloaded" });
        expect(res?.status() ?? 0, `HTTP status for ${route.path}`).toBeLessThan(400);
        await expect(page.locator("body")).toContainText(route.heading);
        await assertNoHorizontalOverflow(page, route.path);
      }

      // Verify key interactive landmarks on /login, /register, /forgot-password, /guardian
      await page.goto("/login", { waitUntil: "domcontentloaded" });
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

      expect(tracker.consoleErrors, "Console errors on public routes").toEqual([]);
      expect(tracker.pageErrors, "Page errors on public routes").toEqual([]);
    } finally {
      tracker.detach();
    }
  });

  test("unauthenticated finance gateway-status API returns 401", async ({ request }) => {
    const res = await request.get("/api/admin/finance/gateway-status");
    expect(res.status()).toBe(401);
    const body = (await res.json()) as { error?: string };
    expect(body.error).toBeTruthy();
  });

  test("protected routes & role guards behave accurately for active runtime mode", async ({
    browser,
    page,
  }) => {
    const mode = await getHealthMode(page);
    const tracker = attachErrorTracker(page);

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
        // Offline / Demo Mode: test Student, Faculty, Admin portal switcher & cross-role gates
        await page.goto("/login", { waitUntil: "networkidle" });
        await page.getByRole("button", { name: /^Student$/i }).click();
        await expect(page.locator("#login-identifier")).toHaveValue("211-15-4424");
        await page.getByRole("button", { name: /^Sign in$/i }).click();
        await page.waitForURL("**/dashboard");
        await expect(page.locator("body")).toContainText(/Sakib Ahmed|211-15-4424/i);
        await assertNoHorizontalOverflow(page, "/dashboard (demo student)");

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
        const facultyTracker = attachErrorTracker(facultyPage);
        try {
          await facultyPage.goto("/login", { waitUntil: "networkidle" });
          await facultyPage.getByRole("button", { name: /^Faculty$/i }).click();
          await expect(facultyPage.locator("#login-identifier")).toHaveValue(
            "asif.rahman@unicampus.edu"
          );
          await facultyPage.getByRole("button", { name: /^Sign in$/i }).click();
          await facultyPage.waitForURL("**/teacher/dashboard");
          await assertNoHorizontalOverflow(facultyPage, "/teacher/dashboard (demo faculty)");

          await facultyPage.goto("/admin/dashboard", { waitUntil: "domcontentloaded" });
          await expect(facultyPage.locator("body")).toContainText(/Admin Access Restricted/i);
          expect(facultyTracker.consoleErrors).toEqual([]);
          expect(facultyTracker.pageErrors).toEqual([]);
        } finally {
          facultyTracker.detach();
          await facultyCtx.close();
        }

        // Admin context
        const adminCtx = await browser.newContext();
        const adminPage = await adminCtx.newPage();
        const adminTracker = attachErrorTracker(adminPage);
        try {
          await adminPage.goto("/login", { waitUntil: "networkidle" });
          await adminPage.getByRole("button", { name: /^Admin$/i }).click();
          await expect(adminPage.locator("#login-identifier")).toHaveValue(
            "admin@unicampus.edu"
          );
          await adminPage.getByRole("button", { name: /^Sign in$/i }).click();
          await adminPage.waitForURL("**/admin/dashboard");
          await assertNoHorizontalOverflow(adminPage, "/admin/dashboard (demo admin)");

          expect(adminTracker.consoleErrors).toEqual([]);
          expect(adminTracker.pageErrors).toEqual([]);
        } finally {
          adminTracker.detach();
          await adminCtx.close();
        }

        // Guardian Demo lookup
        await page.goto("/guardian", { waitUntil: "networkidle" });
        await page.locator('input[type="tel"]').fill("01711552019");
        await expect(page.locator('input[type="tel"]')).toHaveValue("01711552019");
        await page.getByRole("button", { name: /View Student/i }).click();
        await expect(page.locator("body")).toContainText(/Tanvir Mahmud/i);
        await expect(page.locator("body")).toContainText(/26-CSE-1009/i);
        await assertNoHorizontalOverflow(page, "/guardian (demo lookup match)");

        await page.locator('input[type="tel"]').fill("01999999999");
        await page.getByRole("button", { name: /View Student/i }).click();
        await expect(page.locator("body")).toContainText(/No student linked to this guardian phone/i);
        await assertNoHorizontalOverflow(page, "/guardian (demo lookup empty)");
      }

      expect(tracker.consoleErrors, "Console errors during role/guard checks").toEqual([]);
      expect(tracker.pageErrors, "Page errors during role/guard checks").toEqual([]);
    } finally {
      tracker.detach();
    }
  });
});
