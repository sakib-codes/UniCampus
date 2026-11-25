<!-- BEGIN:nextjs-agent-rules -->

## This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` (resolved from this file's directory; in monorepos the `next` package may not be visible from the repo root) before writing any code. Heed deprecation notices.

This block is written and re-added by `next dev` — verify at `node_modules/next/dist/server/lib/generate-agent-files.js`. Removing it from a diff only re-creates the uncommitted change; committing it with your work keeps the tree clean.

<!-- END:nextjs-agent-rules -->

---

# UniCampus Web — Agent Operating Directive & Conventions

> **Framework:** Next.js 16.4.6 (App Router) • React 19.2.8 • Tailwind CSS v4 • Framer Motion v13  
> **Master Router:** [`../AGENTS.md`](file:///home/sakib360/sakib-codes/UniCampus/AGENTS.md) • **Web Architecture Context:** [`WEB_CONTEXT.md`](file:///home/sakib360/sakib-codes/UniCampus/unicampus-web/WEB_CONTEXT.md)

---

## 1. Web Fast Rules (Token-Efficient Reference)

1. **Next.js 16 App Router & Shell Architecture**:
   - All pages reside in `src/app/**/page.tsx`.
   - Layouts reside in `src/app/**/layout.tsx`. All roles (Student, Faculty, Admin) are unified under `src/components/shell/PortalShell.tsx` mounted via `src/components/layout/AppShell.tsx`.
   - Shell components (`SideNav`, `TopBar`, `BottomTabs`, `NotificationsMenu`, `AccountMenu`, `MoreSheet`) live in `src/components/shell/`.
   - Mark client components explicitly with `'use client';` at the top of the file when using hooks, state, or event handlers.
   - Server components are default. Never add `'use client'` unless interactivity is strictly necessary.

2. **Tailwind CSS v4 & Styling Rules**:
   - Tailwind v4 does not use `tailwind.config.js`. CSS configuration is defined directly in `src/app/globals.css`.
   - **Dead Animation Utility Prohibition**: Do **not** use `animate-in`, `fade-in`, `zoom-in-95`, `slide-in-from-top-2`, or `slide-in-from-bottom-2`. These classes do not exist in Tailwind v4 and produce 0 animation. Use `framer-motion` (`motion.div`, `AnimatePresence`) for micro-interactions and transitions.
   - **Calm Campus Palette Adherence**:
     - Light Mode: Canvas `#F5F5FA` (`--canvas`), Surface `#FFFFFF` (`--surface`), Border `#E7E7F0` (`--line`), Brand Indigo `#605BFF` (`--brand`).
     - Dark Mode: Canvas `#0B0B10`, Surface `#15151D`, Border `#262630`, Brand Indigo `#7C78FF`.
     - Always use semantic classes (`bg-canvas`, `bg-surface`, `border-line`, `text-fg`, `text-fg-muted`, `bg-brand`, `text-brand-fg`). Avoid hardcoded hex classes.
   - **UI Primitives & Retirement of Gimmicks**:
     - Use `@/components/ui/` primitives for all standard UI: `Button`, `Card`, `PageHeader`, `Stat`, `Badge`, `Chip`, `ListRow`, `DataTable`, `Tabs`, `BilingualToggle`, `Modal`, `Sheet`, `Toast`, `EmptyState`, `Skeleton`, `Avatar`, `Select`, `Collapse`.
     - Gimmicks (`SpotlightCard`, `PixelCard`, `Aurora`, `BlurText`, `ShinyText`, `TiltedCard`, `DecryptedText`, `StarBorder`, `TrueFocus`, `ClickSpark`) have been removed.

3. **Strict DRY, Component Reuse & Motion Standards (Mandatory)**:
   - **Never Re-Design Existing Primitives**: Before writing any modal, tab bar, dropdown, collapsible panel, stat card, toast, or language toggle, check `src/components/ui/` and `src/hooks/` and reuse them directly:
     - **Modals**: Always use `<Modal />` (`@/components/ui/Modal` — supports `icon`, `footer`, `hideCloseButton`, `bodyClassName`, `z-[60]`, focus trap, Escape-key, and inset inner-body scrolling). **Never** write raw `fixed inset-0` modal overlays.
     - **Tabs & Language Toggles**: Always use `<Tabs />` and `<BilingualToggle />` from `@/components/ui` instead of hand-rolled `inline-flex rounded-xl` pill bars.
     - **Expandable Panels & Forms**: Always wrap conditional inline forms, alerts, and accordions in `<Collapse open={...}>` so height transitions never jump abruptly.
     - **Shared Hooks**: Always use `useInstitutionBranding()` (`@/hooks/useInstitutionBranding`) instead of duplicating `readAdminSettings()` + `ADMIN_SETTINGS_UPDATED_EVENT` effects. Extract a shared hook or component whenever logic/UI would otherwise be repeated in 2+ places.
   - **Consistent Animations & Exit Lifecycle**:
     - **Never break `<Modal>` exit animations**: Do **not** return `null` early before `<Modal open={Boolean(item)}>`. Keep `<Modal>` mounted with `open={Boolean(item)}` (or render `<Modal open={false} ...>{null}</Modal>`) so Framer Motion's 140ms exit animation always plays on close (`×` or backdrop).
     - **View & Tab Transitions**: Wrap dynamic tab/view swaps in `<AnimatePresence mode="wait" initial={false}>` (or `<TabPanel>`) with `useReducedMotion()` support and stable container heights (`min-h-[...]`) to prevent sudden card height snaps.
     - **Overlay Z-Index Layering**: Keep `<Toast />` at `z-[80]` above `<Modal />` (`z-[60]`) so feedback notifications are never hidden behind an open dialog.
   - **No AI-Style Icons**:
     - **Never** use `Sparkles`, `Wand2`, `WandSparkles`, or `Stars` on standard ERP actions (issue, generate, create, promote, autofill, preview). Always choose domain-authentic Lucide icons (`FileBadge2`, `Plus`, `UserCheck`, `Hash`, `Receipt`, `FilePlus2`, `Layers`, `KeyRound`, `Landmark`, `ClipboardCheck`).

4. **Role Gates & Layout Protection**:
   - **Student routes**: Standard routes wrapped by `PortalShell` via `AppShell.tsx`.
   - **Admin routes** (`src/app/admin/*`): Wrapped with `AdminRoleGate.tsx` and access auth state via `AdminAuthContext.tsx`.
   - **Teacher routes** (`src/app/teacher/*`): Wrapped with `TeacherRoleGate.tsx`.

5. **Zero Evaporation Rule**:
   - Never remove existing components or utility functions without verifying zero usages across `src/` using `grep` or search.
   - Do not remove the `<!-- BEGIN:nextjs-agent-rules -->` block above.

---

## 2. Pre-Flight & Post-Flight Checklist for Web Agents

### Pre-Flight:
1. Verify task requirements against [`WEB_CONTEXT.md`](file:///home/sakib360/sakib-codes/UniCampus/unicampus-web/WEB_CONTEXT.md) to understand existing components and service layers.
2. Check [`../PROGRESS.md`](file:///home/sakib360/sakib-codes/UniCampus/PROGRESS.md) Web Feature Matrix to ensure you don't rebuild already completed features.
3. Check [`../BUGS_AND_DEBT.md`](file:///home/sakib360/sakib-codes/UniCampus/BUGS_AND_DEBT.md) for known web issues.

### Post-Flight:
1. Run TypeScript typecheck: `npx tsc --noEmit`.
2. Run linter: `npm run lint`.
3. Update [`../PROGRESS.md`](file:///home/sakib360/sakib-codes/UniCampus/PROGRESS.md) to mark completed items `[x]`.
4. If a bug was fixed or discovered, log it in [`../BUGS_AND_DEBT.md`](file:///home/sakib360/sakib-codes/UniCampus/BUGS_AND_DEBT.md).
