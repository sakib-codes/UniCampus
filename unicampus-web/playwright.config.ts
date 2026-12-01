import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { chromium, defineConfig } from "@playwright/test";

function resolveChromiumExecutablePath(): string | undefined {
  const defaultExec = chromium.executablePath();
  if (defaultExec && fs.existsSync(defaultExec)) {
    return defaultExec;
  }

  const envExec = process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH;
  if (envExec && fs.existsSync(envExec)) {
    return envExec;
  }

  if (fs.existsSync("/usr/bin/google-chrome")) {
    return "/usr/bin/google-chrome";
  }

  const cacheDir = path.join(os.homedir(), ".cache", "ms-playwright");
  if (fs.existsSync(cacheDir)) {
    try {
      const dirs = fs
        .readdirSync(cacheDir, { withFileTypes: true })
        .filter((d) => d.isDirectory() && d.name.startsWith("chromium_headless_shell-"))
        .map((d) => ({
          name: d.name,
          rev: Number.parseInt(d.name.replace("chromium_headless_shell-", ""), 10) || 0,
        }))
        .sort((a, b) => b.rev - a.rev);

      for (const dir of dirs) {
        const candidate = path.join(
          cacheDir,
          dir.name,
          "chrome-headless-shell-linux64",
          "chrome-headless-shell"
        );
        if (fs.existsSync(candidate)) {
          return candidate;
        }
      }
    } catch {
      // Ignore cache lookup errors and fall back to Playwright default
    }
  }

  return undefined;
}

const baseURL = process.env.PLAYWRIGHT_BASE_URL || "http://127.0.0.1:3107";
const executablePath = resolveChromiumExecutablePath();

export default defineConfig({
  testDir: "./e2e",
  testMatch: /.*\.spec\.ts/,
  fullyParallel: false,
  forbidOnly: Boolean(process.env.CI),
  retries: process.env.CI ? 1 : 0,
  workers: 1,
  timeout: 60_000,
  reporter: "list",
  use: {
    baseURL,
    headless: true,
    trace: "on-first-retry",
    ...(executablePath ? { launchOptions: { executablePath } } : {}),
  },
  ...(process.env.PLAYWRIGHT_BASE_URL
    ? {}
    : {
        webServer: {
          command: "npx next start -p 3107 -H 127.0.0.1",
          url: "http://127.0.0.1:3107/login",
          reuseExistingServer: false,
          timeout: 120_000,
        },
      }),
});
