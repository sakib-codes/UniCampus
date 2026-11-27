import { getSupabaseClient, isSupabaseConfigured } from "@/lib/supabase/client";
import { supabaseCircuitBreaker, withExponentialBackoff } from "@/lib/scalability/resilience";
import type { BillingModel, FeeLineItem, PaymentStatus, SemesterInvoice } from "@/types/admin";

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function isUuidValue(value: unknown): value is string {
  return typeof value === "string" && UUID_RE.test(value.trim());
}

function mapInvoiceRow(row: Record<string, unknown>): SemesterInvoice {
  const rawItems = Array.isArray(row.line_items) ? row.line_items : [];
  const lineItems: FeeLineItem[] = rawItems.map((item, idx) => {
    const obj = (item && typeof item === "object" ? item : {}) as Record<string, unknown>;
    return {
      id: typeof obj.id === "string" ? obj.id : `fee-item-${idx + 1}`,
      label: typeof obj.label === "string" ? obj.label : "Institutional Fee",
      category: (typeof obj.category === "string" ? obj.category : "Tuition") as FeeLineItem["category"],
      amount: Number(obj.amount || 0),
    };
  });

  const totalAmount = Number(row.total_amount || 0);
  const paidAmount = Number(row.paid_amount || 0);
  const dueAmount =
    row.due_amount !== undefined && row.due_amount !== null
      ? Math.max(0, Number(row.due_amount))
      : Math.max(0, totalAmount - paidAmount);

  return {
    id: String(row.id),
    invoice_no: String(row.invoice_no || ""),
    student_profile_id: row.student_profile_id ? String(row.student_profile_id) : null,
    student_id: String(row.student_id || ""),
    student_name: String(row.student_name || "Student"),
    department_id: row.department_id ? String(row.department_id) : null,
    department_name: String(row.department_name || "Academic Department"),
    semester_name: String(row.semester_name || "1st Semester"),
    term_label: String(row.term_label || row.semester_name || "Active Term"),
    invoice_type: (row.invoice_type as SemesterInvoice["invoice_type"]) || "tuition",
    billing_model: (row.billing_model as BillingModel) || "fixed_term",
    billing_period: row.billing_period ? String(row.billing_period) : null,
    enrolled_credits:
      row.enrolled_credits !== null && row.enrolled_credits !== undefined
        ? Number(row.enrolled_credits)
        : null,
    per_credit_rate:
      row.per_credit_rate !== null && row.per_credit_rate !== undefined
        ? Number(row.per_credit_rate)
        : null,
    base_term_fee:
      row.base_term_fee !== null && row.base_term_fee !== undefined
        ? Number(row.base_term_fee)
        : null,
    due_date: String(row.due_date || "2026-12-15"),
    line_items: lineItems,
    total_amount: totalAmount,
    paid_amount: paidAmount,
    due_amount: dueAmount,
    status: (row.status as PaymentStatus) || (dueAmount === 0 ? "Paid" : "Pending"),
    payment_id: row.payment_id ? String(row.payment_id) : null,
    transaction_id: row.transaction_id ? String(row.transaction_id) : null,
    receipt_number: row.receipt_number ? String(row.receipt_number) : null,
    last_paid_at: row.last_paid_at ? String(row.last_paid_at) : null,
  };
}

export async function fetchStudentInvoices(
  studentProfileId?: string,
  studentId?: string
): Promise<SemesterInvoice[]> {
  if (!isSupabaseConfigured()) return [];
  const client = getSupabaseClient();
  if (!client) return [];

  const profileUuid = isUuidValue(studentProfileId) ? studentProfileId.trim() : null;
  const cleanStudentId = studentId?.trim() || null;
  if (!profileUuid && !cleanStudentId) return [];

  return supabaseCircuitBreaker.execute(
    async () =>
      withExponentialBackoff(async () => {
        let query = client
          .from("student_invoices")
          .select("*")
          .order("created_at", { ascending: false })
          .limit(50);

        if (profileUuid && cleanStudentId) {
          query = query.or(
            `student_profile_id.eq.${profileUuid},student_id.eq.${cleanStudentId}`
          );
        } else if (profileUuid) {
          query = query.eq("student_profile_id", profileUuid);
        } else if (cleanStudentId) {
          query = query.eq("student_id", cleanStudentId);
        }

        const { data, error } = await query;
        if (error) throw error;
        return ((data ?? []) as Record<string, unknown>[]).map(mapInvoiceRow);
      }),
    () => []
  );
}

export async function upsertStudentInvoice(
  invoice: SemesterInvoice,
  meta?: {
    studentProfileId?: string | null;
    departmentId?: string | null;
    invoiceType?: "tuition" | "monthly" | "per_credit" | "custom" | "late_fine";
    baseTermFee?: number | null;
  }
): Promise<SemesterInvoice | null> {
  if (!isSupabaseConfigured()) return null;
  const client = getSupabaseClient();
  if (!client) return null;

  return supabaseCircuitBreaker.execute(
    async () =>
      withExponentialBackoff(async () => {
        let resolvedProfileId: string | null = isUuidValue(meta?.studentProfileId)
          ? meta!.studentProfileId!.trim()
          : isUuidValue(invoice.student_profile_id)
            ? invoice.student_profile_id.trim()
            : null;

        if (!resolvedProfileId && invoice.student_id) {
          const { data: prof } = await client
            .from("profiles")
            .select("id")
            .eq("student_id", invoice.student_id)
            .maybeSingle();
          if (prof?.id && isUuidValue(prof.id)) {
            resolvedProfileId = prof.id;
          }
        }

        const resolvedDeptId: string | null = isUuidValue(meta?.departmentId)
          ? meta!.departmentId!.trim()
          : isUuidValue(invoice.department_id)
            ? invoice.department_id.trim()
            : null;

        const derivedInvoiceType =
          meta?.invoiceType ||
          invoice.invoice_type ||
          (invoice.billing_model === "monthly"
            ? "monthly"
            : invoice.billing_model === "per_credit"
              ? "per_credit"
              : "tuition");

        const totalAmount = Math.max(0, Number(invoice.total_amount || 0));
        const paidAmount = Math.max(0, Number(invoice.paid_amount || 0));
        const dueAmount = Math.max(0, totalAmount - paidAmount);
        const status: PaymentStatus =
          dueAmount === 0 ? "Paid" : invoice.status === "Overdue" ? "Overdue" : "Pending";

        const payload = {
          ...(isUuidValue(invoice.id) ? { id: invoice.id } : {}),
          invoice_no: invoice.invoice_no,
          student_profile_id: resolvedProfileId,
          student_id: invoice.student_id,
          student_name: invoice.student_name,
          department_id: resolvedDeptId,
          department_name: invoice.department_name,
          semester_name: invoice.semester_name || "1st Semester",
          term_label: invoice.term_label || invoice.semester_name || "Active Term",
          invoice_type: derivedInvoiceType,
          billing_model: invoice.billing_model || "fixed_term",
          billing_period: invoice.billing_period ?? null,
          enrolled_credits: invoice.enrolled_credits ?? null,
          per_credit_rate: invoice.per_credit_rate ?? null,
          base_term_fee: meta?.baseTermFee ?? invoice.base_term_fee ?? null,
          due_date: invoice.due_date || "2026-12-15",
          line_items: invoice.line_items || [],
          total_amount: totalAmount,
          paid_amount: paidAmount,
          due_amount: dueAmount,
          status,
          last_paid_at: invoice.last_paid_at ?? null,
          updated_at: new Date().toISOString(),
        };

        const { data, error } = await client
          .from("student_invoices")
          .upsert(payload, { onConflict: "invoice_no" })
          .select("*")
          .single();

        if (error) throw error;
        return mapInvoiceRow(data as Record<string, unknown>);
      }),
    () => null
  );
}
