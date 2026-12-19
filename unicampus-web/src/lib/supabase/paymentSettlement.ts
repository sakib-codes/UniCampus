import { getSupabaseServerClient, isSupabaseConfigured } from "@/lib/supabase/client";
import type {
  BillingModel,
  FeeLineItem,
  PaymentMethod,
  PaymentStatus,
  PaymentTransaction,
  SemesterInvoice,
} from "@/types/admin";

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function isUuidValue(value: unknown): value is string {
  return typeof value === "string" && UUID_RE.test(value.trim());
}

export interface SettlementInvoicePayload {
  invoiceNo?: string;
  studentId?: string;
  studentName?: string;
  departmentId?: string | null;
  departmentName?: string;
  semesterName?: string;
  termLabel?: string;
  invoiceType?: "tuition" | "monthly" | "per_credit" | "custom" | "late_fine";
  billingModel?: BillingModel;
  billingPeriod?: string | null;
  enrolledCredits?: number | null;
  perCreditRate?: number | null;
  baseTermFee?: number | null;
  dueDate?: string;
  lineItems?: FeeLineItem[];
  totalAmount?: number;
}

export interface SettleVerifiedPaymentParams {
  transactionId: string;
  gateway: "bKash" | "SSLCommerz" | "Moneybag";
  amount: number;
  invoiceUuid?: string | null;
  invoiceNo?: string | null;
  existingPaymentId?: string | null;
  studentProfileId?: string | null;
  studentId?: string | null;
  studentName?: string | null;
  departmentName?: string | null;
  semesterName?: string | null;
  billingPeriod?: string | null;
  enrolledCredits?: number | null;
  perCreditRate?: number | null;
  invoicePayload?: SettlementInvoicePayload | null;
}

export interface SettleVerifiedPaymentResult {
  alreadySettled: boolean;
  transaction: PaymentTransaction;
  invoice: SemesterInvoice | null;
  financialHoldCleared: boolean;
}

function mapPaymentRow(row: Record<string, unknown>): PaymentTransaction {
  return {
    id: String(row.id),
    transaction_id: String(row.transaction_id || ""),
    user_name: String(row.user_name || "Student"),
    student_id: row.student_id ? String(row.student_id) : null,
    user_id: row.user_id ? String(row.user_id) : "",
    department_name: String(row.department_name || "Academic Department"),
    semester_name: row.semester_name ? String(row.semester_name) : null,
    invoice_id: row.invoice_id ? String(row.invoice_id) : null,
    billing_period: row.billing_period ? String(row.billing_period) : null,
    enrolled_credits:
      row.enrolled_credits !== null && row.enrolled_credits !== undefined
        ? Number(row.enrolled_credits)
        : null,
    per_credit_rate:
      row.per_credit_rate !== null && row.per_credit_rate !== undefined
        ? Number(row.per_credit_rate)
        : null,
    type: (row.type as PaymentTransaction["type"]) || "student_fee",
    amount: Number(row.amount || 0),
    payment_method: (row.payment_method as PaymentMethod) || "bKash",
    status: (row.status as PaymentStatus) || "Paid",
    receipt_number: String(row.receipt_number || ""),
    created_at: String(row.created_at || new Date().toISOString()),
  };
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

function generateUniqueReceiptNo(nowIso: string): string {
  const dateTag = nowIso.slice(2, 10).replace(/-/g, "");
  const rand = Math.floor(100000 + Math.random() * 900000);
  return `REC-${dateTag}-${rand}`;
}

/**
 * Server-only payment settlement helper using `SUPABASE_SERVICE_ROLE_KEY`.
 * Verifies idempotency, settles `student_invoices` and `payments`, and clears
 * `profiles.financial_hold` only when zero unpaid invoices/dues remain.
 */
export async function settleVerifiedStudentPayment(
  params: SettleVerifiedPaymentParams
): Promise<SettleVerifiedPaymentResult> {
  if (!isSupabaseConfigured() || !process.env.SUPABASE_SERVICE_ROLE_KEY) {
    throw new Error(
      "Server payment settlement requires SUPABASE_SERVICE_ROLE_KEY and Supabase configuration."
    );
  }

  const adminClient = getSupabaseServerClient();
  if (!adminClient) {
    throw new Error("Unable to initialize Supabase service_role client.");
  }

  const paidAmount = Number(params.amount || 0);
  if (!Number.isFinite(paidAmount) || paidAmount <= 0) {
    throw new Error("Verified payment amount must be greater than 0.");
  }

  const cleanTranId = params.transactionId.trim();
  if (!cleanTranId) {
    throw new Error("Transaction ID is required for payment settlement.");
  }

  const nowIso = new Date().toISOString();

  // Prepare identifiers for parallel initial lookups (steps 1–4)
  let resolvedProfileId: string | null = isUuidValue(params.studentProfileId)
    ? params.studentProfileId.trim()
    : null;
  let resolvedStudentId = params.studentId?.trim() || params.invoicePayload?.studentId?.trim() || null;
  let resolvedStudentName =
    params.studentName?.trim() || params.invoicePayload?.studentName?.trim() || "";
  let resolvedDepartmentId: string | null = isUuidValue(params.invoicePayload?.departmentId)
    ? params.invoicePayload!.departmentId!.trim()
    : null;
  let resolvedDepartmentName =
    params.departmentName?.trim() || params.invoicePayload?.departmentName?.trim() || "";
  let resolvedSemesterName =
    params.semesterName?.trim() || params.invoicePayload?.semesterName?.trim() || "";

  const targetInvoiceNo = params.invoiceNo?.trim() || params.invoicePayload?.invoiceNo?.trim() || "";
  const directInvUuid = isUuidValue(params.invoiceUuid) ? params.invoiceUuid.trim() : null;

  const idempotencyPromise = adminClient
    .from("payments")
    .select("*")
    .eq("transaction_id", cleanTranId)
    .eq("status", "Paid")
    .maybeSingle();

  const profilePromise = resolvedProfileId
    ? adminClient
        .from("profiles")
        .select(
          "id, full_name, student_id, department_id, semester_id, departments:department_id(name), semesters:semester_id(name)"
        )
        .eq("id", resolvedProfileId)
        .maybeSingle()
    : resolvedStudentId
      ? adminClient
          .from("profiles")
          .select(
            "id, full_name, student_id, department_id, semester_id, departments:department_id(name), semesters:semester_id(name)"
          )
          .eq("student_id", resolvedStudentId)
          .maybeSingle()
      : Promise.resolve({ data: null });

  const pendingPayPromise = isUuidValue(params.existingPaymentId)
    ? adminClient
        .from("payments")
        .select("*")
        .eq("id", params.existingPaymentId.trim())
        .in("status", ["Pending", "Overdue"])
        .maybeSingle()
    : params.invoiceNo
      ? adminClient
          .from("payments")
          .select("*")
          .eq("receipt_number", params.invoiceNo.trim())
          .in("status", ["Pending", "Overdue"])
          .maybeSingle()
      : Promise.resolve({ data: null });

  const invoicePromise = directInvUuid
    ? adminClient
        .from("student_invoices")
        .select("*")
        .eq("id", directInvUuid)
        .maybeSingle()
    : targetInvoiceNo
      ? adminClient
          .from("student_invoices")
          .select("*")
          .eq("invoice_no", targetInvoiceNo)
          .maybeSingle()
      : Promise.resolve({ data: null });

  const [
    { data: existingPaidRow, error: idempErr },
    { data: initialProf },
    { data: initialPendingPay },
    { data: initialInvoiceRow },
  ] = await Promise.all([
    idempotencyPromise,
    profilePromise,
    pendingPayPromise,
    invoicePromise,
  ]);

  if (idempErr) {
    throw idempErr;
  }

  let invoiceRow: Record<string, unknown> | null = initialInvoiceRow
    ? (initialInvoiceRow as Record<string, unknown>)
    : null;

  if (existingPaidRow) {
    const mappedPaidTxn = mapPaymentRow(existingPaidRow as Record<string, unknown>);
    let linkedInvoice: SemesterInvoice | null = null;
    const lookupUuid = isUuidValue(mappedPaidTxn.invoice_id)
      ? mappedPaidTxn.invoice_id
      : directInvUuid;
    if (invoiceRow && (!lookupUuid || String(invoiceRow.id) === lookupUuid)) {
      linkedInvoice = mapInvoiceRow(invoiceRow);
    } else if (lookupUuid) {
      const { data: invRow } = await adminClient
        .from("student_invoices")
        .select("*")
        .eq("id", lookupUuid)
        .maybeSingle();
      if (invRow) linkedInvoice = mapInvoiceRow(invRow as Record<string, unknown>);
    } else if (params.invoiceNo) {
      const { data: invRow } = await adminClient
        .from("student_invoices")
        .select("*")
        .eq("invoice_no", params.invoiceNo)
        .maybeSingle();
      if (invRow) linkedInvoice = mapInvoiceRow(invRow as Record<string, unknown>);
    }
    return {
      alreadySettled: true,
      transaction: mappedPaidTxn,
      invoice: linkedInvoice,
      financialHoldCleared: false,
    };
  }

  if (initialProf) {
    const deptObj = Array.isArray(initialProf.departments)
      ? initialProf.departments[0]
      : initialProf.departments;
    const semObj = Array.isArray(initialProf.semesters)
      ? initialProf.semesters[0]
      : initialProf.semesters;
    if (!resolvedProfileId && initialProf.id) resolvedProfileId = String(initialProf.id);
    if (!resolvedStudentId && initialProf.student_id) {
      resolvedStudentId = String(initialProf.student_id);
    }
    if (!resolvedStudentName && initialProf.full_name) {
      resolvedStudentName = String(initialProf.full_name);
    }
    if (!resolvedDepartmentId && initialProf.department_id) {
      resolvedDepartmentId = String(initialProf.department_id);
    }
    if (!resolvedDepartmentName && deptObj?.name) {
      resolvedDepartmentName = String(deptObj.name);
    }
    if (!resolvedSemesterName && semObj?.name) {
      resolvedSemesterName = String(semObj.name);
    }
  }

  let existingPendingPayment: Record<string, unknown> | null = initialPendingPay
    ? (initialPendingPay as Record<string, unknown>)
    : null;

  if (existingPendingPayment) {
    if (!resolvedProfileId && isUuidValue(existingPendingPayment.user_id)) {
      resolvedProfileId = String(existingPendingPayment.user_id);
    }
    if (!resolvedStudentId && existingPendingPayment.student_id) {
      resolvedStudentId = String(existingPendingPayment.student_id);
    }
    if (!resolvedStudentName && existingPendingPayment.user_name) {
      resolvedStudentName = String(existingPendingPayment.user_name);
    }
    if (!resolvedDepartmentName && existingPendingPayment.department_name) {
      resolvedDepartmentName = String(existingPendingPayment.department_name);
    }
    if (!resolvedSemesterName && existingPendingPayment.semester_name) {
      resolvedSemesterName = String(existingPendingPayment.semester_name);
    }
  }

  // Fallback invoice lookups if direct UUID/no lookup didn't hit
  if (
    !invoiceRow &&
    existingPendingPayment &&
    isUuidValue(existingPendingPayment.invoice_id)
  ) {
    const { data } = await adminClient
      .from("student_invoices")
      .select("*")
      .eq("id", String(existingPendingPayment.invoice_id))
      .maybeSingle();
    if (data) invoiceRow = data as Record<string, unknown>;
  }

  if (!invoiceRow && directInvUuid && targetInvoiceNo) {
    const { data } = await adminClient
      .from("student_invoices")
      .select("*")
      .eq("invoice_no", targetInvoiceNo)
      .maybeSingle();
    if (data) invoiceRow = data as Record<string, unknown>;
  }

  // Upsert first-time synthesized semester invoice if invoicePayload was supplied
  if (!invoiceRow && params.invoicePayload && targetInvoiceNo) {
    const invTotal = Math.max(paidAmount, Number(params.invoicePayload.totalAmount || paidAmount));
    const upsertPayload = {
      invoice_no: targetInvoiceNo,
      student_profile_id: resolvedProfileId,
      student_id: resolvedStudentId || "Pending ID",
      student_name: resolvedStudentName || "Student",
      department_id: resolvedDepartmentId,
      department_name: resolvedDepartmentName || "Academic Department",
      semester_name: resolvedSemesterName || "1st Semester",
      term_label:
        params.invoicePayload.termLabel ||
        `${resolvedSemesterName || "Active Term"} Tuition`,
      invoice_type: params.invoicePayload.invoiceType || "tuition",
      billing_model: params.invoicePayload.billingModel || "fixed_term",
      billing_period: params.invoicePayload.billingPeriod ?? params.billingPeriod ?? null,
      enrolled_credits:
        params.invoicePayload.enrolledCredits ?? params.enrolledCredits ?? null,
      per_credit_rate:
        params.invoicePayload.perCreditRate ?? params.perCreditRate ?? null,
      base_term_fee: params.invoicePayload.baseTermFee ?? null,
      due_date: params.invoicePayload.dueDate || "2026-12-15",
      line_items: params.invoicePayload.lineItems || [
        {
          id: `fee-settled-${Date.now()}`,
          label: `${resolvedSemesterName || "Semester"} Tuition & Fees`,
          category: "Tuition",
          amount: invTotal,
        },
      ],
      total_amount: invTotal,
      paid_amount: 0,
      due_amount: invTotal,
      status: "Pending",
      updated_at: nowIso,
    };

    const { data: upsertedInv, error: upsertInvErr } = await adminClient
      .from("student_invoices")
      .upsert(upsertPayload, { onConflict: "invoice_no" })
      .select("*")
      .single();

    if (upsertInvErr) {
      throw upsertInvErr;
    }
    invoiceRow = upsertedInv as Record<string, unknown>;
  }

  if (invoiceRow) {
    if (!resolvedProfileId && isUuidValue(invoiceRow.student_profile_id)) {
      resolvedProfileId = String(invoiceRow.student_profile_id);
    }
    if (!resolvedStudentId && invoiceRow.student_id) {
      resolvedStudentId = String(invoiceRow.student_id);
    }
    if (!resolvedStudentName && invoiceRow.student_name) {
      resolvedStudentName = String(invoiceRow.student_name);
    }
    if (!resolvedDepartmentName && invoiceRow.department_name) {
      resolvedDepartmentName = String(invoiceRow.department_name);
    }
    if (!resolvedSemesterName && invoiceRow.semester_name) {
      resolvedSemesterName = String(invoiceRow.semester_name);
    }
  }

  const finalStudentName = resolvedStudentName || "Student";
  const finalDepartmentName = resolvedDepartmentName || "Academic Department";
  const finalSemesterName = resolvedSemesterName || "Active Term";
  const resolvedInvoiceId = invoiceRow ? String(invoiceRow.id) : null;

  // 4b. If no explicit Pending payment row was passed, match an open Pending/Overdue
  // payment row linked to the same student_invoices.id so Admin-issued dues don't stay Pending.
  if (!existingPendingPayment && resolvedInvoiceId) {
    const { data: linkedPendingRows } = await adminClient
      .from("payments")
      .select("*")
      .eq("invoice_id", resolvedInvoiceId)
      .in("status", ["Pending", "Overdue"]);

    if (Array.isArray(linkedPendingRows) && linkedPendingRows.length > 0) {
      const sortedRows = [...linkedPendingRows].sort((a, b) =>
        String(a.created_at || "").localeCompare(String(b.created_at || ""))
      );
      const exactMatch = sortedRows.find(
        (row) => Math.abs(Number(row.amount || 0) - paidAmount) < 0.01
      );
      existingPendingPayment = (exactMatch || sortedRows[0]) as Record<
        string,
        unknown
      >;
    }
  }

  // 5. Update an exact-match Admin-issued Pending/Overdue payment row OR insert a new Paid row
  let settledPaymentRow: Record<string, unknown> | null = null;
  const existingPendingAmount = existingPendingPayment
    ? Number(existingPendingPayment.amount || 0)
    : 0;
  const isFullPendingMatch =
    existingPendingPayment !== null &&
    Math.abs(paidAmount - existingPendingAmount) < 0.01;

  if (existingPendingPayment && isFullPendingMatch) {
    const attemptUpdate = async (method: PaymentMethod) =>
      adminClient
        .from("payments")
        .update({
          status: "Paid",
          payment_method: method,
          transaction_id: cleanTranId,
          ...(resolvedInvoiceId ? { invoice_id: resolvedInvoiceId } : {}),
        })
        .eq("id", String(existingPendingPayment!.id))
        .select("*")
        .single();

    let { data: updatedPay, error: updatePayErr } = await attemptUpdate(params.gateway);
    if (
      updatePayErr &&
      updatePayErr.code === "23514" &&
      (params.gateway === "SSLCommerz" || params.gateway === "Moneybag")
    ) {
      const retry = await attemptUpdate("Card");
      updatedPay = retry.data;
      updatePayErr = retry.error;
    }
    if (updatePayErr || !updatedPay) {
      throw updatePayErr || new Error("Failed to settle pending payment record.");
    }
    settledPaymentRow = updatedPay as Record<string, unknown>;
  } else {
    // Partial payment against a single Pending row: reduce remaining Pending balance before inserting Paid row
    if (existingPendingPayment && paidAmount < existingPendingAmount) {
      const remainingPending = Math.max(0, existingPendingAmount - paidAmount);
      await adminClient
        .from("payments")
        .update({ amount: remainingPending })
        .eq("id", String(existingPendingPayment.id));
    }

    const insertPaymentWithMethod = async (
      method: PaymentMethod,
      receiptNo: string
    ) =>
      adminClient
        .from("payments")
        .insert({
          transaction_id: cleanTranId,
          receipt_number: receiptNo,
          user_name: finalStudentName,
          student_id: resolvedStudentId,
          user_id: resolvedProfileId,
          department_name: finalDepartmentName,
          semester_name: finalSemesterName,
          ...(resolvedInvoiceId ? { invoice_id: resolvedInvoiceId } : {}),
          ...(params.billingPeriod ?? invoiceRow?.billing_period
            ? {
                billing_period: String(
                  params.billingPeriod ?? invoiceRow?.billing_period
                ),
              }
            : {}),
          ...(params.enrolledCredits ?? invoiceRow?.enrolled_credits
            ? {
                enrolled_credits: Number(
                  params.enrolledCredits ?? invoiceRow?.enrolled_credits
                ),
              }
            : {}),
          ...(params.perCreditRate ?? invoiceRow?.per_credit_rate
            ? {
                per_credit_rate: Number(
                  params.perCreditRate ?? invoiceRow?.per_credit_rate
                ),
              }
            : {}),
          type:
            invoiceRow?.invoice_type === "late_fine" ? "late_fine" : "student_fee",
          amount: paidAmount,
          payment_method: method,
          status: "Paid",
        })
        .select("*")
        .single();

    let receiptNo = generateUniqueReceiptNo(nowIso);
    let { data: insertedPay, error: insertPayErr } = await insertPaymentWithMethod(
      params.gateway,
      receiptNo
    );

    if (insertPayErr && insertPayErr.code === "23505") {
      receiptNo = generateUniqueReceiptNo(nowIso);
      const retryReceipt = await insertPaymentWithMethod(params.gateway, receiptNo);
      insertedPay = retryReceipt.data;
      insertPayErr = retryReceipt.error;
    }

    if (
      insertPayErr &&
      insertPayErr.code === "23514" &&
      (params.gateway === "SSLCommerz" || params.gateway === "Moneybag")
    ) {
      const retryCard = await insertPaymentWithMethod("Card", receiptNo);
      insertedPay = retryCard.data;
      insertPayErr = retryCard.error;
    }

    if (insertPayErr || !insertedPay) {
      throw insertPayErr || new Error("Failed to insert verified payment record.");
    }
    settledPaymentRow = insertedPay as Record<string, unknown>;
  }

  const settledTxn = mapPaymentRow(settledPaymentRow);

  // 6. Update student_invoices with paid_amount, due_amount, status, payment_id, transaction_id, receipt_number, last_paid_at
  let updatedInvoice: SemesterInvoice | null = null;
  if (invoiceRow && resolvedInvoiceId) {
    const totalAmt = Number(invoiceRow.total_amount || 0);
    const nextPaid = Number(invoiceRow.paid_amount || 0) + paidAmount;
    const nextDue = Math.max(0, totalAmt - nextPaid);
    const nextStatus: PaymentStatus = nextDue === 0 ? "Paid" : "Pending";

    const { data: invUpdated, error: invUpdateErr } = await adminClient
      .from("student_invoices")
      .update({
        paid_amount: nextPaid,
        due_amount: nextDue,
        status: nextStatus,
        payment_id: settledTxn.id,
        transaction_id: cleanTranId,
        receipt_number: settledTxn.receipt_number,
        last_paid_at: nowIso,
        updated_at: nowIso,
      })
      .eq("id", resolvedInvoiceId)
      .select("*")
      .single();

    if (invUpdateErr) {
      throw invUpdateErr;
    }
    updatedInvoice = mapInvoiceRow(invUpdated as Record<string, unknown>);

    // Run linked Pending/Overdue cleanup concurrently with open-balance checks for financial_hold
    const markLinkedPaidPromise =
      nextDue === 0
        ? adminClient
            .from("payments")
            .update({
              status: "Paid",
            })
            .eq("invoice_id", resolvedInvoiceId)
            .in("status", ["Pending", "Overdue"])
        : Promise.resolve(null);

    if (resolvedProfileId) {
      const [, { data: openInvoices }, { data: openPayments }] = await Promise.all([
        markLinkedPaidPromise,
        adminClient
          .from("student_invoices")
          .select("id, due_amount")
          .eq("student_profile_id", resolvedProfileId)
          .gt("due_amount", 0),
        adminClient
          .from("payments")
          .select("id, amount")
          .eq("user_id", resolvedProfileId)
          .in("type", ["student_fee", "late_fine"])
          .in("status", ["Pending", "Overdue"]),
      ]);

      const invoiceDueTotal = (openInvoices ?? []).reduce(
        (sum, row) => sum + Number((row as { due_amount?: unknown }).due_amount || 0),
        0
      );
      const paymentDueTotal = (openPayments ?? []).reduce(
        (sum, row) => sum + Number((row as { amount?: unknown }).amount || 0),
        0
      );

      let financialHoldCleared = false;
      if (invoiceDueTotal <= 0 && paymentDueTotal <= 0) {
        const { error: holdErr } = await adminClient
          .from("profiles")
          .update({
            financial_hold: false,
            hold_reason: null,
          })
          .eq("id", resolvedProfileId)
          .eq("financial_hold", true);
        if (!holdErr) {
          financialHoldCleared = true;
        }
      }

      return {
        alreadySettled: false,
        transaction: settledTxn,
        invoice: updatedInvoice,
        financialHoldCleared,
      };
    }

    await markLinkedPaidPromise;
    return {
      alreadySettled: false,
      transaction: settledTxn,
      invoice: updatedInvoice,
      financialHoldCleared: false,
    };
  }

  // 7. Clear profiles.financial_hold when total remaining due across student_invoices & open payments is 0
  let financialHoldCleared = false;
  if (resolvedProfileId) {
    const [{ data: openInvoices }, { data: openPayments }] = await Promise.all([
      adminClient
        .from("student_invoices")
        .select("id, due_amount")
        .eq("student_profile_id", resolvedProfileId)
        .gt("due_amount", 0),
      adminClient
        .from("payments")
        .select("id, amount")
        .eq("user_id", resolvedProfileId)
        .in("type", ["student_fee", "late_fine"])
        .in("status", ["Pending", "Overdue"]),
    ]);

    const invoiceDueTotal = (openInvoices ?? []).reduce(
      (sum, row) => sum + Number((row as { due_amount?: unknown }).due_amount || 0),
      0
    );
    const paymentDueTotal = (openPayments ?? []).reduce(
      (sum, row) => sum + Number((row as { amount?: unknown }).amount || 0),
      0
    );

    if (invoiceDueTotal <= 0 && paymentDueTotal <= 0) {
      const { error: holdErr } = await adminClient
        .from("profiles")
        .update({
          financial_hold: false,
          hold_reason: null,
        })
        .eq("id", resolvedProfileId)
        .eq("financial_hold", true);
      if (!holdErr) {
        financialHoldCleared = true;
      }
    }
  }

  return {
    alreadySettled: false,
    transaction: settledTxn,
    invoice: updatedInvoice,
    financialHoldCleared,
  };
}

export interface SettleIdCardReissueParams {
  idCardRequestId: string;
  transactionId: string;
  amount: number;
  gateway: "Moneybag" | "bKash" | "SSLCommerz";
}

/**
 * Server-only idempotent settlement for ID card reissue requests paid via a
 * verified gateway callback or webhook.
 */
export async function settleVerifiedIdCardReissuePayment(
  params: SettleIdCardReissueParams
): Promise<{ updated: boolean; alreadyPaid: boolean }> {
  const reqId = params.idCardRequestId.trim();
  if (!reqId) return { updated: false, alreadyPaid: false };
  if (!isSupabaseConfigured()) return { updated: false, alreadyPaid: false };

  const adminClient = getSupabaseServerClient();
  if (!adminClient) {
    throw new Error("Supabase server client is unavailable for ID card settlement.");
  }

  const { data: existing, error: fetchErr } = await adminClient
    .from("id_card_requests")
    .select("id, payment_status, status, fee_amount")
    .eq("id", reqId)
    .maybeSingle();

  if (fetchErr) {
    throw new Error(`Failed to fetch ID card request ${reqId}: ${fetchErr.message}`);
  }
  if (!existing) {
    throw new Error(`ID card request ${reqId} not found.`);
  }

  if (
    String(existing.payment_status || "").toLowerCase() === "paid" &&
    String(existing.status || "").toLowerCase() !== "payment_pending"
  ) {
    return { updated: false, alreadyPaid: true };
  }

  const expectedFee = Number(existing.fee_amount || 0);
  if (expectedFee > 0 && params.amount + 0.01 < expectedFee) {
    throw new Error(
      `Verified amount (${params.amount}) is below ID card reissue fee (${expectedFee}).`
    );
  }

  const nowIso = new Date().toISOString();
  const { error: updateErr } = await adminClient
    .from("id_card_requests")
    .update({
      payment_status: "paid",
      payment_method: params.gateway,
      payment_trx_id: params.transactionId,
      status: "queued_for_print",
      updated_at: nowIso,
    })
    .eq("id", reqId);

  if (updateErr) {
    throw new Error(`Failed to settle ID card request ${reqId}: ${updateErr.message}`);
  }

  return { updated: true, alreadyPaid: false };
}
