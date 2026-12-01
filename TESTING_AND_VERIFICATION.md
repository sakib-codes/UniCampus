# UniCampus — Testing & Verification Playbook

> **Mission:** Zero regressions and 100% production readiness across Web, Mobile, and Backend.  
> **Rule:** No PR, commit, or task completion is acceptable without passing the designated verification commands.

---

## 1. Quick Verification Command Cheat-Sheet

| Platform | Scope | Exact Command | Pass Criteria |
|---|---|---|---|
| **Mobile (`unicampus-mobile`)** | Static Analysis | `cd unicampus-mobile && flutter analyze` | `No issues found!` (`0` issues) |
| **Mobile (`unicampus-mobile`)** | Unit, Widget & Viewport Tests | `cd unicampus-mobile && flutter test` | `199/199` tests pass across `10` files (`0` failures) |
| **Mobile (`unicampus-mobile`)** | Static Hygiene Greps | `grep -rnE "onPressed:\s*\(\)\s*(async\s*)?\{\s*\}|onTap:\s*\(\)\s*(async\s*)?\{\s*\}" unicampus-mobile/lib/` and `grep -rn "package:flutter/material.dart" unicampus-mobile/lib/ unicampus-mobile/test/` | `0` empty handlers, `0` `material.dart` imports, `47` `*_screen.dart` |
| **Web (`unicampus-web`)** | TypeScript Typing | `cd unicampus-web && npx tsc --noEmit` | Exit code `0`, `0` type errors |
| **Web (`unicampus-web`)** | ESLint / Code Style | `cd unicampus-web && npm run lint` | `0` errors |
| **Web (`unicampus-web`)** | Vitest Unit Suite | `cd unicampus-web && npm run test` | `5` test files / `51` tests pass (`src/__tests__/`) |
| **Web (`unicampus-web`)** | Production Build | `cd unicampus-web && npm run build` | Successful Next.js `.next/` build (`0` errors) |
| **Web (`unicampus-web`)** | Playwright Smoke Suite | `cd unicampus-web && npm run test:e2e` | `e2e/smoke.spec.ts` (`3/3` tests) pass at `360x844` & `1440x900` |
| **CI (`.github/workflows/ci.yml`)** | Automated Monorepo Pipeline | GitHub Actions `web` (Node `24`) + `mobile` (Flutter `3.50.1`) | Both jobs green |
| **Backend (`unicampus-supabase`)** | SQL / Advisors Check | `npx supabase db lint` + Supabase Advisors (`oafekkcbcauhsgtkudke`) | Valid SQL, `0` critical/FK/multiple-permissive warnings |

---

## 2. Production Readiness Definition of Done (DoD)

Before any feature is marked `[x] Complete` in [`PROGRESS.md`](file:///home/sakib360/Documents/GitHub/UniCampus/PROGRESS.md), it must satisfy every item on this checklist:

### Quality & Code Health
- [ ] **Static Analysis Passed**: `flutter analyze` (Mobile) or `npx tsc --noEmit` + `npm run lint` (Web) produces zero errors.
- [ ] **No Dead Code / Empty Handlers**: Unused imports/parameters and empty `onPressed`/`onTap` callbacks are eliminated.
- [ ] **No Console Clutter**: Temporary `print()`, `console.log()`, and `debugger;` statements are removed.

### UI / UX & Responsive Boundaries
- [ ] **Theme Parity**: Screen renders cleanly in both **Light Mode** and **Dark Mode** with Calm Campus brand contrast compliance.
- [ ] **Zero Horizontal Overflow**: Tested at `320x568` & `640x360` (Flutter compact/landscape) and `360x844` & `1440x900` (Playwright Web) plus `375px`, `430px`, `768px`, `1280px+` with zero overflow exceptions.
- [ ] **Touch Target Safety**: All interactive buttons, links, and icon triggers meet the minimum 44px × 44px touch area.
- [ ] **Copyable Text**: Identifiers, emails, phone numbers, and currency values do not carry `select-none`.

### Monorepo & Documentation Synchronization
- [ ] **Task Ledger Updated**: Marked `[x]` with date in [`PROGRESS.md`](file:///home/sakib360/Documents/GitHub/UniCampus/PROGRESS.md) (`< 350` lines).
- [ ] **Bug/Debt Register Updated**: New technical debt, caveats, or solved bugs logged in [`BUGS_AND_DEBT.md`](file:///home/sakib360/Documents/GitHub/UniCampus/BUGS_AND_DEBT.md).
- [ ] **Domain Contexts Updated**: Routes/APIs, screens/tokens, and migrations/Edge Functions synced in [`unicampus-web/WEB_CONTEXT.md`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-web/WEB_CONTEXT.md), [`unicampus-mobile/MOBILE_CONTEXT.md`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-mobile/MOBILE_CONTEXT.md), and [`unicampus-supabase/BACKEND_CONTEXT.md`](file:///home/sakib360/Documents/GitHub/UniCampus/unicampus-supabase/BACKEND_CONTEXT.md).

---

## 3. Subsystem Test Runbooks

### Mobile Test Runbook (Flutter)
```bash
cd unicampus-mobile
flutter pub get
flutter analyze
flutter test                                   # Runs all 10 test files (199/199 tests)
flutter test test/m5_admin_viewport_test.dart  # Viewport sweep (24/24 tests)
# Optional Live Mode run against Supabase & Web APIs:
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=... --dart-define=UNICAMPUS_API_BASE_URL=...
```

### Web Test Runbook (Next.js)
```bash
cd unicampus-web
npm ci
npx tsc --noEmit
npm run lint
npm run test                                   # Vitest unit suite (5 files / 51 tests)
npm run build
npx playwright install --with-deps chromium
npm run test:e2e                               # Playwright smoke suite (e2e/smoke.spec.ts)
```

---

## 4. Verified Baseline & Evidence Logging

- **Verified Baseline (Waves 4B / 5 / 6):**
  - **Environment:** `Linux, Flutter 3.50.1, Dart 3.14.0` • `Node 24, Next.js 16.4.6`
  - **Mobile Disk State:** `flutter analyze` (`No issues found!`), `flutter test` (`199/199` passing across `10` test files incl. `24/24` `m5_admin_viewport_test.dart`), `47` `*_screen.dart`, `0` empty handlers, `0` `material.dart` imports.
  - **Web & CI Artifacts:** `src/__tests__/` (`5` Vitest files / `51` tests), `e2e/smoke.spec.ts` (`3` Playwright smoke tests), `.github/workflows/ci.yml` (`web` + `mobile` jobs).
- **Evidence Logging Format:** When finishing a milestone, record exact command, verbatim pass output, ISO-8601 timestamp, and OS/SDK versions in the handoff/changelog.
