export interface WebNoticeAction {
  label: string;
  href: string;
}

function matchesAny(haystack: string, keywords: readonly string[]): boolean {
  return keywords.some((k) => haystack.includes(k));
}

function normalizeRole(role?: string | null): "student" | "teacher" | "admin" {
  const r = (role || "").trim().toLowerCase();
  if (r === "teacher" || r === "faculty") return "teacher";
  if (r === "admin" || r === "dept_admin" || r === "super_admin") return "admin";
  return "student";
}

/**
 * Resolves the most relevant portal destination for a notice circular based on
 * category, title, body text, and the active user role.
 *
 * Returns `null` for general/informational notices to keep the reader uncluttered.
 */
export function resolveWebNoticeAction(
  notice: { category: string; title: string; body: string[] },
  rawRole?: string | null
): WebNoticeAction | null {
  const role = normalizeRole(rawRole);
  const category = (notice.category || "").trim().toLowerCase();
  const combined = `${notice.category} ${notice.title} ${notice.body.join(" ")}`.toLowerCase();

  if (
    category === "finance" ||
    matchesAny(combined, [
      "tuition",
      "dues",
      "semester fee",
      "pending fee",
      "payment",
      "invoice",
      "bkash",
      "moneybag",
      "sslcommerz",
      "late fine",
      "waiver",
      "payroll",
    ])
  ) {
    if (role === "teacher") {
      return { label: "View Faculty Payroll", href: "/teacher/payroll" };
    }
    if (role === "admin") {
      return { label: "Open Finance Ledger", href: "/admin/finance" };
    }
    return { label: "View Invoices & Pay Dues", href: "/payments" };
  }

  if (
    category === "exam" ||
    category === "exams" ||
    matchesAny(combined, [
      "admit card",
      "midterm",
      "final exam",
      "exam clearance",
      "examination",
      "exam schedule",
    ])
  ) {
    if (role === "teacher") {
      return { label: "Open Gradebook", href: "/teacher/grades" };
    }
    if (role === "admin") {
      return { label: "View Exam Results", href: "/admin/results" };
    }
    return { label: "Open Academic Portal", href: "/dashboard" };
  }

  if (
    category === "result" ||
    category === "results" ||
    matchesAny(combined, [
      "result",
      "gradebook",
      "cgpa",
      "gpa",
      "transcript",
      "tabulation",
      "marks published",
    ])
  ) {
    if (role === "teacher") {
      return { label: "Open Gradebook", href: "/teacher/grades" };
    }
    if (role === "admin") {
      return { label: "Open Results Tabulation", href: "/admin/results" };
    }
    return { label: "View Academic Results", href: "/dashboard/progress" };
  }

  if (
    category === "advising" ||
    category === "registration" ||
    matchesAny(combined, [
      "advising",
      "course registration",
      "enrollment",
      "add/drop",
      "drop course",
      "section swap",
    ])
  ) {
    if (role === "teacher") {
      return { label: "Review Advising Queue", href: "/teacher/advising" };
    }
    if (role === "admin") {
      return { label: "Manage Departments", href: "/admin/departments" };
    }
    return { label: "Open Course Advising", href: "/advising" };
  }

  if (combined.includes("id card")) {
    if (role === "admin") {
      return { label: "Manage ID Cards", href: "/admin/id-cards" };
    }
    if (role === "student") {
      return { label: "Open Profile & ID Card", href: "/profile" };
    }
    return null;
  }

  if (
    category === "assignment" ||
    category === "assignments" ||
    matchesAny(combined, ["assignment", "submission", "homework", "lab report"])
  ) {
    if (role === "teacher") {
      return { label: "Manage Assignments", href: "/teacher/assignments" };
    }
    if (role === "student") {
      return { label: "Open Assignments", href: "/assignments" };
    }
    return null;
  }

  if (
    category === "material" ||
    category === "materials" ||
    matchesAny(combined, [
      "course material",
      "lecture note",
      "lecture slide",
      "syllabus",
    ])
  ) {
    if (role === "teacher") {
      return { label: "Manage Course Materials", href: "/teacher/materials" };
    }
    if (role === "student") {
      return { label: "Open Course Materials", href: "/materials" };
    }
    return null;
  }

  if (
    category === "routine" ||
    category === "schedule" ||
    matchesAny(combined, [
      "routine",
      "timetable",
      "class schedule",
      "room change",
      "rescheduled",
    ])
  ) {
    if (role === "teacher") {
      return { label: "View Teaching Routine", href: "/teacher/routine" };
    }
    if (role === "admin") {
      return { label: "Open Master Routine", href: "/admin/routine" };
    }
    return { label: "View Class Routine", href: "/routine" };
  }

  return null;
}
