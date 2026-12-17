import { expect, type ConsoleMessage, type Page } from "@playwright/test";

export interface ViewportSpec {
  readonly name: string;
  readonly width: number;
  readonly height: number;
}

export const STANDARD_VIEWPORTS: readonly ViewportSpec[] = [
  { name: "mobile-360", width: 360, height: 844 },
  { name: "desktop-1440", width: 1440, height: 900 },
] as const;

export interface PageErrorTracker {
  readonly consoleErrors: string[];
  readonly pageErrors: string[];
  assertZeroErrors: (label?: string) => void;
  reset: () => void;
  detach: () => void;
}

export function attachErrorTrackers(page: Page): PageErrorTracker {
  const consoleErrors: string[] = [];
  const pageErrors: string[] = [];

  const isBenignLottieUnmountAbort = (text: string): boolean =>
    text.includes("Failed to load animation data from URL: /lottie/") &&
    text.includes("AbortError");

  const onConsole = (msg: ConsoleMessage): void => {
    if (msg.type() === "error") {
      const text = msg.text();
      if (!isBenignLottieUnmountAbort(text)) {
        consoleErrors.push(text);
      }
    }
  };

  const onPageError = (err: Error): void => {
    pageErrors.push(err.message);
  };

  page.on("console", onConsole);
  page.on("pageerror", onPageError);

  return {
    consoleErrors,
    pageErrors,
    assertZeroErrors: (label = "page"): void => {
      expect(consoleErrors, `Console errors on ${label}`).toEqual([]);
      expect(pageErrors, `Uncaught page errors on ${label}`).toEqual([]);
    },
    reset: (): void => {
      consoleErrors.length = 0;
      pageErrors.length = 0;
    },
    detach: (): void => {
      page.off("console", onConsole);
      page.off("pageerror", onPageError);
    },
  };
}

export async function waitForRoleGateReady(
  page: Page,
  timeout = 15_000
): Promise<void> {
  await page.waitForLoadState("load");
  await page
    .getByRole("status", { name: /Verifying (?:admin |faculty )?session/i })
    .waitFor({ state: "detached", timeout });
}

export async function assertNoHorizontalOverflow(
  page: Page,
  label: string,
  viewports: readonly ViewportSpec[] = STANDARD_VIEWPORTS
): Promise<void> {
  const previousViewport = page.viewportSize();
  await page.waitForLoadState("load");
  try {
    for (const vp of viewports) {
      await page.setViewportSize({ width: vp.width, height: vp.height });
      await page.waitForTimeout(100);

      let metrics: { scrollWidth: number; innerWidth: number };
      try {
        metrics = await page.evaluate(() => ({
          scrollWidth: document.documentElement.scrollWidth,
          innerWidth: window.innerWidth,
        }));
      } catch {
        await page.waitForLoadState("load");
        await page.waitForTimeout(100);
        metrics = await page.evaluate(() => ({
          scrollWidth: document.documentElement.scrollWidth,
          innerWidth: window.innerWidth,
        }));
      }

      expect(
        metrics.scrollWidth,
        `${label} exceeded viewport width at ${vp.name} (${metrics.scrollWidth} > ${metrics.innerWidth})`
      ).toBeLessThanOrEqual(metrics.innerWidth);
    }
  } finally {
    if (previousViewport) {
      await page.setViewportSize(previousViewport);
    }
  }
}

export type ResolvedThemeMode = "light" | "dark";

export async function getActiveThemeMode(page: Page): Promise<ResolvedThemeMode> {
  const isDark = await page
    .locator("html")
    .evaluate((el) => el.classList.contains("dark"));
  return isDark ? "dark" : "light";
}

async function waitForThemeTransitionMutexRelease(page: Page): Promise<void> {
  // executeThemeTransition() uses a 750ms module-level lock when document.startViewTransition
  // is supported and prefers-reduced-motion is not reduce. Waiting past 750ms guarantees the
  // next UI click is never dropped by isTransitioning.
  const shouldWaitForMutex = await page.evaluate(() => {
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const hasViewTransition =
      typeof (document as unknown as { startViewTransition?: unknown }).startViewTransition ===
      "function";
    return hasViewTransition && !reduced;
  });
  if (shouldWaitForMutex) {
    await page.waitForTimeout(820);
  }
}

export async function toggleThemeAndAssert(
  page: Page,
  label: string
): Promise<{ previousTheme: ResolvedThemeMode; currentTheme: ResolvedThemeMode }> {
  const previousTheme = await getActiveThemeMode(page);
  const expectedTheme: ResolvedThemeMode = previousTheme === "dark" ? "light" : "dark";

  const toggleButton = page
    .getByRole("button", { name: /Switch to (dark|light) theme|Toggle theme/i })
    .first();
  await expect(toggleButton, `Visible ThemeToggle on ${label}`).toBeVisible();
  await toggleButton.click();

  const html = page.locator("html");
  if (expectedTheme === "dark") {
    await expect(html, `html.dark added on ${label}`).toHaveClass(/(^|\s)dark(\s|$)/);
  } else {
    await expect(html, `html.dark removed on ${label}`).not.toHaveClass(/(^|\s)dark(\s|$)/);
  }

  const storedTheme = await page.evaluate(() => window.localStorage.getItem("theme"));
  expect(storedTheme, `localStorage["theme"] on ${label}`).toBe(expectedTheme);

  await waitForThemeTransitionMutexRelease(page);
  return { previousTheme, currentTheme: expectedTheme };
}

export async function assertLightAndDarkThemes(
  page: Page,
  label: string,
  options: {
    viewports?: readonly ViewportSpec[];
    tracker?: PageErrorTracker;
  } = {}
): Promise<void> {
  const viewports = options.viewports ?? STANDARD_VIEWPORTS;
  const ownTracker = options.tracker ? null : attachErrorTrackers(page);
  const tracker = options.tracker ?? ownTracker;

  const initialTheme = await getActiveThemeMode(page);
  try {
    // Ensure we inspect initial theme first
    await assertNoHorizontalOverflow(page, `${label} (${initialTheme})`, viewports);

    // Toggle to the opposite theme and verify overflow + class + storage
    const { currentTheme: toggledTheme } = await toggleThemeAndAssert(
      page,
      `${label} -> ${initialTheme === "dark" ? "light" : "dark"}`
    );
    await assertNoHorizontalOverflow(page, `${label} (${toggledTheme})`, viewports);

    // Toggle back to restore initial theme cleanly and verify again
    const { currentTheme: restoredTheme } = await toggleThemeAndAssert(
      page,
      `${label} -> ${initialTheme} (restore)`
    );
    expect(restoredTheme).toBe(initialTheme);
    await assertNoHorizontalOverflow(page, `${label} (${restoredTheme} restored)`, viewports);

    tracker?.assertZeroErrors(`${label} Light/Dark theme integrity`);
  } finally {
    ownTracker?.detach();
  }
}
