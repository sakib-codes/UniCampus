import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient } from "@/lib/supabase/client";

export interface GuardianChildSummary {
  id: string;
  full_name: string;
  role: "student";
  student_id: string | null;
  department_id: string | null;
  department_name: string | null;
  department_code: string | null;
  semester_id: string | null;
  semester_name: string | null;
  avatar_url: string | null;
  program_id: string | null;
  program_name: string | null;
  academic_group: string | null;
  section_name: string | null;
  shift_name: string | null;
  academic_year: string | null;
  class_roll: number | null;
  is_approved: boolean;
  account_status: string;
  academic_hold?: boolean;
  financial_hold?: boolean;
}

function deriveDeptCode(name?: string | null, code?: string | null): string | null {
  const cleanCode = (code || "").trim().toUpperCase();
  if (cleanCode && cleanCode !== "GEN") return cleanCode;
  const cleanName = (name || "").trim();
  if (!cleanName) return null;
  const stopWords = new Set(["of", "and", "in", "the", "for", "&"]);
  const words = cleanName
    .split(/\s+/)
    .filter((w) => w.length > 0 && !stopWords.has(w.toLowerCase()));
  if (words.length === 1) {
    return words[0].slice(0, 4).toUpperCase();
  }
  const acronym = words
    .map((w) => w[0])
    .join("")
    .toUpperCase()
    .slice(0, 6);
  return acronym || null;
}

export interface GuardianAttendanceStats {
  totalClasses: number;
  presentCount: number;
  lateCount: number;
  absentCount: number;
  excusedCount: number;
  attendancePct: number | null;
  recentRecords: {
    id: string;
    course_code: string;
    course_title: string;
    date_str: string;
    status: string;
    check_in_time: string | null;
  }[];
}

export interface GuardianPublishedGrade {
  id: string;
  student_profile_id: string | null;
  course_code: string;
  course_title: string;
  credits: number;
  total: number;
  gpa: number;
  letter_grade: string;
  semester_name: string;
  exam_term_id: string | null;
  exam_term_name: string | null;
  grading_scale: string | null;
}

export interface GuardianFeeSummary {
  totalPendingDues: number;
  totalPaidAmount: number;
  invoices: {
    id: string;
    invoice_no: string;
    term_label: string;
    due_date: string;
    total_amount: number;
    paid_amount: number;
    due_amount: number;
    status: string;
  }[];
  payments: {
    id: string;
    transaction_id: string;
    semester_name: string;
    amount: number;
    payment_method: string;
    status: string;
    created_at: string;
  }[];
}

export async function POST(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "guardian:lookup"), {
      capacity: 20,
      refillPerSecond: 0.5,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many guardian lookup requests. Please wait a moment and try again." },
        { status: 429, headers: rl.headers }
      );
    }

    const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const supabaseAdmin = getSupabaseServerClient();
    if (!serviceKey || !supabaseAdmin) {
      return NextResponse.json(
        {
          error:
            "Guardian Portal lookup requires SUPABASE_SERVICE_ROLE_KEY in server configuration.",
        },
        { status: 503 }
      );
    }

    const body = (await req.json().catch(() => ({}))) as { phone?: string };
    const rawPhone = typeof body.phone === "string" ? body.phone.trim() : "";
    const digits = rawPhone.replace(/\D/g, "");

    if (digits.length < 10) {
      return NextResponse.json(
        { error: "Please enter a valid 10+ digit guardian mobile number." },
        { status: 400 }
      );
    }

    const tail = digits.slice(-10);
    const last4 = digits.slice(-4);

    // Query candidate students using last 4 digits so formatted numbers (+880 17XX-XXXXXX) match
    const { data: candidates, error: profileErr } = await supabaseAdmin
      .from("profiles")
      .select(
        "id, full_name, role, student_id, department_id, semester_id, avatar_url, program_id, program_name, academic_group, section_name, shift_name, academic_year, class_roll, father_phone, mother_phone, emergency_phone, is_approved, account_status, academic_hold, financial_hold, departments:department_id(name, code), semesters:semester_id(name)"
      )
      .eq("role", "student")
      .or(
        `father_phone.ilike.%${last4}%,mother_phone.ilike.%${last4}%,emergency_phone.ilike.%${last4}%`
      )
      .limit(100);

    if (profileErr) {
      return NextResponse.json(
        { error: profileErr.message || "Failed to look up linked student records." },
        { status: 500 }
      );
    }

    const matchedRows = ((candidates as Record<string, unknown>[]) || []).filter((row) => {
      const phones = [row.father_phone, row.mother_phone, row.emergency_phone];
      return phones.some((ph) => {
        const phDigits = typeof ph === "string" ? ph.replace(/\D/g, "") : "";
        return phDigits.length >= 10 && phDigits.endsWith(tail);
      });
    });

    const children: GuardianChildSummary[] = matchedRows.map((row) => {
      const depts = row.departments as { name?: string; code?: string } | null | undefined;
      const sems = row.semesters as { name?: string } | null | undefined;
      const deptName = depts?.name ? String(depts.name) : null;
      const deptCode = deriveDeptCode(deptName, depts?.code ?? null);
      return {
        id: String(row.id),
        full_name: String(row.full_name || ""),
        role: "student",
        student_id: row.student_id ? String(row.student_id) : null,
        department_id: row.department_id ? String(row.department_id) : null,
        department_name: deptName,
        department_code: deptCode,
        semester_id: row.semester_id ? String(row.semester_id) : null,
        semester_name: sems?.name ? String(sems.name) : null,
        avatar_url: row.avatar_url ? String(row.avatar_url) : null,
        program_id: row.program_id ? String(row.program_id) : null,
        program_name: row.program_name ? String(row.program_name) : null,
        academic_group: row.academic_group ? String(row.academic_group) : null,
        section_name: row.section_name ? String(row.section_name) : null,
        shift_name: row.shift_name ? String(row.shift_name) : null,
        academic_year: row.academic_year ? String(row.academic_year) : null,
        class_roll: typeof row.class_roll === "number" ? row.class_roll : null,
        is_approved: Boolean(row.is_approved ?? false),
        account_status: String(row.account_status || "pending"),
        academic_hold: Boolean(row.academic_hold ?? false),
        financial_hold: Boolean(row.financial_hold ?? false),
      };
    });

    if (children.length === 0) {
      return NextResponse.json({
        children: [],
        absentAlerts: [],
        gradesByChild: {},
        attendanceByChild: {},
        feesByChild: {},
        notices: [],
      });
    }

    const childIds = children.map((c) => c.id);
    const childStudentIds = children
      .map((c) => c.student_id)
      .filter((id): id is string => Boolean(id));

    const [
      alertsRes,
      termsRes,
      gradesRes,
      attendanceRes,
      invoicesRes,
      paymentsRes,
      noticesRes,
    ] = await Promise.all([
      supabaseAdmin
        .from("absent_alerts")
        .select(
          "id, student_profile_id, student_id, student_name, guardian_phone, department_id, course_code, course_title, date_str, teacher_name, is_acknowledged, created_at"
        )
        .in("student_profile_id", childIds)
        .order("created_at", { ascending: false })
        .limit(100),
      supabaseAdmin
        .from("exam_terms")
        .select("id, name, exam_type, academic_year, is_published"),
      supabaseAdmin
        .from("student_grades")
        .select(
          "id, student_profile_id, student_id, course_code, course_title, credits, total, gpa, letter_grade, semester_name, exam_term_id, exam_term_name, is_submitted, grading_scale"
        )
        .in("student_profile_id", childIds)
        .eq("is_submitted", true)
        .order("course_code", { ascending: true }),
      supabaseAdmin
        .from("attendance_records")
        .select(
          "id, student_profile_id, course_code, course_title, date_str, attendance_date, status, check_in_time, created_at"
        )
        .in("student_profile_id", childIds)
        .order("attendance_date", { ascending: false })
        .order("created_at", { ascending: false })
        .limit(300),
      supabaseAdmin
        .from("student_invoices")
        .select(
          "id, invoice_no, student_profile_id, student_id, term_label, due_date, total_amount, paid_amount, due_amount, status"
        )
        .in("student_profile_id", childIds)
        .order("due_date", { ascending: false })
        .limit(100),
      supabaseAdmin
        .from("payments")
        .select(
          "id, transaction_id, user_id, student_id, semester_name, type, amount, payment_method, status, created_at"
        )
        .in("user_id", childIds)
        .eq("type", "student_fee")
        .order("created_at", { ascending: false })
        .limit(100),
      supabaseAdmin
        .from("notices")
        .select(
          "id, title, body, category, target_role, department_id, department_name, attachments, pinned, created_at, author_name"
        )
        .in("target_role", ["all", "student"])
        .order("pinned", { ascending: false })
        .order("created_at", { ascending: false })
        .limit(25),
    ]);

    // Also pick up any alerts keyed only by student_id or guardian_phone if student_profile_id was null
    let extraAlerts: Record<string, unknown>[] = [];
    if (childStudentIds.length > 0) {
      const extraRes = await supabaseAdmin
        .from("absent_alerts")
        .select(
          "id, student_profile_id, student_id, student_name, guardian_phone, department_id, course_code, course_title, date_str, teacher_name, is_acknowledged, created_at"
        )
        .in("student_id", childStudentIds)
        .order("created_at", { ascending: false })
        .limit(50);
      extraAlerts = (extraRes.data as Record<string, unknown>[]) || [];
    }

    const alertMap = new Map<string, Record<string, unknown>>();
    for (const row of [
      ...((alertsRes.data as Record<string, unknown>[]) || []),
      ...extraAlerts,
    ]) {
      const id = String(row.id);
      // Mask guardian_phone in public payload
      alertMap.set(id, {
        ...row,
        guardian_phone: null,
      });
    }
    const absentAlerts = Array.from(alertMap.values());

    const publishedTermIds = new Set<string>();
    const unpublishedTermNames = new Set<string>();
    const termNameMap = new Map<string, string>();
    for (const t of (termsRes.data as Record<string, unknown>[]) || []) {
      const tid = String(t.id);
      if (t.is_published) {
        publishedTermIds.add(tid);
        if (t.name) termNameMap.set(tid, String(t.name));
      } else if (t.name) {
        unpublishedTermNames.add(String(t.name).trim().toLowerCase());
      }
    }

    const gradesByChild: Record<string, GuardianPublishedGrade[]> = {};
    for (const child of children) {
      gradesByChild[child.id] = [];
    }
    for (const g of (gradesRes.data as Record<string, unknown>[]) || []) {
      const termId = g.exam_term_id ? String(g.exam_term_id) : null;
      if (termId && !publishedTermIds.has(termId)) {
        continue;
      }
      if (!termId && g.exam_term_name) {
        const nameLower = String(g.exam_term_name).trim().toLowerCase();
        if (unpublishedTermNames.has(nameLower)) {
          continue;
        }
      }
      const pid = g.student_profile_id ? String(g.student_profile_id) : "";
      if (!pid || !gradesByChild[pid]) continue;
      gradesByChild[pid].push({
        id: String(g.id),
        student_profile_id: pid,
        course_code: String(g.course_code || ""),
        course_title: String(g.course_title || ""),
        credits:
          g.credits !== null &&
          g.credits !== undefined &&
          Number.isFinite(Number(g.credits)) &&
          Number(g.credits) >= 0
            ? Number(g.credits)
            : g.grading_scale === "gpa_5"
            ? 0
            : 3,
        total: Number(g.total ?? 0),
        gpa: Number(g.gpa ?? 0),
        letter_grade: String(g.letter_grade || "F"),
        semester_name: String(g.semester_name || ""),
        exam_term_id: termId,
        exam_term_name:
          (g.exam_term_name ? String(g.exam_term_name) : null) ||
          (termId ? termNameMap.get(termId) ?? null : null),
        grading_scale: g.grading_scale ? String(g.grading_scale) : null,
      });
    }

    const attendanceByChild: Record<string, GuardianAttendanceStats> = {};
    for (const child of children) {
      attendanceByChild[child.id] = {
        totalClasses: 0,
        presentCount: 0,
        lateCount: 0,
        absentCount: 0,
        excusedCount: 0,
        attendancePct: null,
        recentRecords: [],
      };
    }
    for (const rec of (attendanceRes.data as Record<string, unknown>[]) || []) {
      const pid = rec.student_profile_id ? String(rec.student_profile_id) : "";
      const bucket = pid ? attendanceByChild[pid] : undefined;
      if (!bucket) continue;
      const status = String(rec.status || "").toLowerCase();
      if (status === "unscanned") continue;
      bucket.totalClasses += 1;
      if (status === "present") bucket.presentCount += 1;
      else if (status === "late") bucket.lateCount += 1;
      else if (status === "absent") bucket.absentCount += 1;
      else if (status === "excused") bucket.excusedCount += 1;

      if (bucket.recentRecords.length < 15) {
        bucket.recentRecords.push({
          id: String(rec.id),
          course_code: String(rec.course_code || ""),
          course_title: String(rec.course_title || ""),
          date_str: String(rec.date_str || rec.attendance_date || ""),
          status,
          check_in_time: rec.check_in_time ? String(rec.check_in_time) : null,
        });
      }
    }
    for (const child of children) {
      const stats = attendanceByChild[child.id];
      if (stats.totalClasses > 0) {
        stats.attendancePct = Math.round(
          ((stats.presentCount + stats.lateCount + stats.excusedCount) /
            stats.totalClasses) *
            100
        );
      }
    }

    const feesByChild: Record<string, GuardianFeeSummary> = {};
    for (const child of children) {
      feesByChild[child.id] = {
        totalPendingDues: 0,
        totalPaidAmount: 0,
        invoices: [],
        payments: [],
      };
    }
    for (const inv of (invoicesRes.data as Record<string, unknown>[]) || []) {
      const pid = inv.student_profile_id ? String(inv.student_profile_id) : "";
      const bucket = pid ? feesByChild[pid] : undefined;
      if (!bucket) continue;
      bucket.invoices.push({
        id: String(inv.id),
        invoice_no: String(inv.invoice_no || ""),
        term_label: String(inv.term_label || ""),
        due_date: String(inv.due_date || ""),
        total_amount: Number(inv.total_amount ?? 0),
        paid_amount: Number(inv.paid_amount ?? 0),
        due_amount: Number(inv.due_amount ?? 0),
        status: String(inv.status || "Pending"),
      });
    }
    for (const pay of (paymentsRes.data as Record<string, unknown>[]) || []) {
      const pid = pay.user_id ? String(pay.user_id) : "";
      const bucket = pid ? feesByChild[pid] : undefined;
      if (!bucket) continue;
      bucket.payments.push({
        id: String(pay.id),
        transaction_id: String(pay.transaction_id || ""),
        semester_name: String(pay.semester_name || ""),
        amount: Number(pay.amount ?? 0),
        payment_method: String(pay.payment_method || ""),
        status: String(pay.status || "Pending"),
        created_at: String(pay.created_at || ""),
      });
    }
    for (const child of children) {
      const summary = feesByChild[child.id];
      if (summary.invoices.length > 0) {
        summary.totalPendingDues = summary.invoices
          .filter((inv) => inv.status !== "Paid")
          .reduce((sum, inv) => sum + Math.max(0, inv.due_amount), 0);
        summary.totalPaidAmount = summary.invoices.reduce(
          (sum, inv) => sum + Math.max(0, inv.paid_amount),
          0
        );
      } else {
        summary.totalPendingDues = summary.payments
          .filter((p) => p.status === "Pending" || p.status === "Overdue")
          .reduce((sum, p) => sum + Math.max(0, p.amount), 0);
        summary.totalPaidAmount = summary.payments
          .filter((p) => p.status === "Paid")
          .reduce((sum, p) => sum + Math.max(0, p.amount), 0);
      }
    }

    const childDeptIds = new Set(
      children
        .map((c) => c.department_id)
        .filter((id): id is string => Boolean(id))
    );
    const childDeptNames = new Set(
      children
        .map((c) => (c.department_name || "").trim().toLowerCase())
        .filter(Boolean)
    );

    const scopedNotices = ((noticesRes.data as Record<string, unknown>[]) || [])
      .filter((n) => {
        const rawStatus = (n as { status?: string }).status;
        if (rawStatus === "Draft" || rawStatus === "Archived") return false;
        const deptId = n.department_id ? String(n.department_id) : null;
        if (deptId) return childDeptIds.has(deptId);
        const deptName = n.department_name
          ? String(n.department_name).trim().toLowerCase()
          : "";
        if (
          !deptName ||
          deptName === "campus wide" ||
          deptName === "all departments" ||
          deptName === "general"
        ) {
          return true;
        }
        return childDeptNames.has(deptName);
      })
      .slice(0, 6);

    return NextResponse.json({
      children,
      absentAlerts,
      gradesByChild,
      attendanceByChild,
      feesByChild,
      notices: scopedNotices,
    });
  } catch (err) {
    return NextResponse.json(
      {
        error:
          err instanceof Error
            ? err.message
            : "Unexpected error during guardian portal lookup.",
      },
      { status: 500 }
    );
  }
}
