import { generateClientUuid } from "@/lib/supabase/syncBridge";
import type {
  Department,
  FeeLineItem,
  PaymentTransaction,
  Profile,
  SemesterInvoice,
  TeacherWage,
} from "@/types/admin";

const MONTH_NAMES = [
  "January",
  "February",
  "March",
  "April",
  "May",
  "June",
  "July",
  "August",
  "September",
  "October",
  "November",
  "December",
] as const;

export function formatMonthYearLabel(date: Date): string {
  return `${MONTH_NAMES[date.getMonth()]} ${date.getFullYear()}`;
}

/**
 * Returns all 12 month labels for `refDate.getFullYear()` dynamically (no hardcoded year).
 */
export function buildMonthlyFeeOptions(refDate: Date = new Date()): string[] {
  const year = refDate.getFullYear();
  return MONTH_NAMES.map((month) => `${month} ${year}`);
}

/**
 * Generates a dynamic rolling 6-month payroll cycle list (4 past + current + next month)
 * merged with any existing wage cycles already present in the database/cache.
 */
export function buildPayrollMonthCycles(
  wages: readonly Pick<TeacherWage, "month">[] = [],
  refDate: Date = new Date()
): string[] {
  const cycles: string[] = [];
  const seenLower = new Set<string>();

  for (let offset = -4; offset <= 1; offset += 1) {
    const d = new Date(refDate.getFullYear(), refDate.getMonth() + offset, 1);
    const label = formatMonthYearLabel(d);
    const lower = label.toLowerCase();
    if (!seenLower.has(lower)) {
      seenLower.add(lower);
      cycles.push(label);
    }
  }

  for (const w of wages) {
    const trimmed = w.month?.trim();
    if (!trimmed) continue;
    const lower = trimmed.toLowerCase();
    if (!seenLower.has(lower)) {
      seenLower.add(lower);
      cycles.push(trimmed);
    }
  }

  return cycles;
}

export interface MonthlyBatchRecordItem {
  profileId: string;
  departmentId: string | null;
  monthlyInvoice: SemesterInvoice;
  txnPayload: Omit<PaymentTransaction, "id" | "created_at">;
}

export interface MonthlyBatchBuildResult {
  records: MonthlyBatchRecordItem[];
  skippedMissingId: Array<{ profileId: string; fullName: string }>;
  skippedZeroCount: number;
}

/**
 * Builds monthly fee invoices & ledger transaction payloads for approved students.
 * Students without a non-empty `student_id` are explicitly skipped (never `"STU-0001"`).
 * Assigns valid UUID v4 `id`s via `generateClientUuid()`.
 */
export function buildMonthlyBatchRecords(params: {
  students: readonly Profile[];
  activeDept?: Department | null;
  billingMonth: string;
  baseAmt: number;
  addonAmt: number;
  fineAmt: number;
  stamp: string;
  batchToken: string;
  dueDateStr: string;
  defaultTermLabel?: string;
}): MonthlyBatchBuildResult {
  const records: MonthlyBatchRecordItem[] = [];
  const skippedMissingId: Array<{ profileId: string; fullName: string }> = [];
  let skippedZeroCount = 0;

  for (const st of params.students) {
    const studentIdStr = st.student_id?.trim() || "";
    if (!studentIdStr) {
      skippedMissingId.push({
        profileId: st.id,
        fullName: st.full_name,
      });
      continue;
    }

    const waiverPct = Math.max(0, Math.min(100, Number(st.waiver_percent ?? 0)));
    const discountedTuition = Math.round(params.baseAmt * (1 - waiverPct / 100));
    const netAmount = Math.max(
      0,
      discountedTuition + params.addonAmt + params.fineAmt
    );
    if (netAmount <= 0) {
      skippedZeroCount += 1;
      continue;
    }

    const rowSuffix = String(records.length + 1).padStart(2, "0");
    const txnId = `TXN-${params.stamp}-${params.batchToken}-${rowSuffix}`;
    const receiptNo = `REC-${params.stamp.slice(2)}-${params.batchToken}-${rowSuffix}`;
    const deptName =
      params.activeDept?.name || st.department_name || "Academic Department";
    const semName =
      st.semester_name?.trim() || params.defaultTermLabel || "1st Semester";
    const resolvedDeptId = params.activeDept?.id || st.department_id || null;

    const lineItems: FeeLineItem[] = [
      ...(discountedTuition > 0
        ? [
            {
              id: `fee-monthly-tuition-${receiptNo}`,
              label:
                waiverPct > 0
                  ? `Monthly Tuition (${params.billingMonth}, ${waiverPct}% Waiver)`
                  : `Monthly Tuition (${params.billingMonth})`,
              category: "Tuition" as const,
              amount: discountedTuition,
            },
          ]
        : []),
      ...(params.addonAmt > 0
        ? [
            {
              id: `fee-monthly-addon-${receiptNo}`,
              label: `Exam / Session Fee Add-on (${params.billingMonth})`,
              category: "Exam" as const,
              amount: params.addonAmt,
            },
          ]
        : []),
      ...(params.fineAmt > 0
        ? [
            {
              id: `fee-monthly-fine-${receiptNo}`,
              label: `Late Fine (${params.billingMonth})`,
              category: "Late Fine" as const,
              amount: params.fineAmt,
            },
          ]
        : []),
    ];

    const monthlyInvoice: SemesterInvoice = {
      id: generateClientUuid(),
      invoice_no: receiptNo,
      student_profile_id: st.id,
      student_id: studentIdStr,
      student_name: st.full_name,
      department_id: resolvedDeptId,
      department_name: deptName,
      semester_name: semName,
      term_label: `${params.billingMonth} · ${semName}`,
      invoice_type: "monthly",
      billing_model: "monthly",
      billing_period: params.billingMonth,
      due_date: params.dueDateStr,
      line_items: lineItems,
      total_amount: netAmount,
      paid_amount: 0,
      due_amount: netAmount,
      status: "Pending",
      last_paid_at: null,
    };

    const txnPayload: Omit<PaymentTransaction, "id" | "created_at"> = {
      transaction_id: txnId,
      receipt_number: receiptNo,
      user_name: st.full_name,
      student_id: studentIdStr,
      user_id: st.id,
      department_name: deptName,
      semester_name: semName,
      billing_period: params.billingMonth,
      type: "student_fee",
      amount: netAmount,
      payment_method: "bKash",
      status: "Pending",
    };

    records.push({
      profileId: st.id,
      departmentId: resolvedDeptId,
      monthlyInvoice,
      txnPayload,
    });
  }

  return { records, skippedMissingId, skippedZeroCount };
}

/**
 * Executes Live Mode monthly batch persistence, explicitly awaiting every
 * `upsertInvoice` call and skipping `createTransaction` whenever `savedInv` is `null`.
 */
export async function executeLiveMonthlyBatch(
  records: readonly MonthlyBatchRecordItem[],
  deps: {
    upsertInvoice: (
      invoice: SemesterInvoice,
      meta: {
        studentProfileId: string;
        departmentId: string | null;
        invoiceType: "monthly";
      }
    ) => Promise<SemesterInvoice | null>;
    createTransaction: (
      txn: Omit<PaymentTransaction, "id" | "created_at"> & {
        invoice_id: string;
      }
    ) => unknown;
  }
): Promise<{ succeededCount: number; failedCount: number }> {
  const outcomes = await Promise.all(
    records.map(async (rec) => {
      try {
        const savedInv = await deps.upsertInvoice(rec.monthlyInvoice, {
          studentProfileId: rec.profileId,
          departmentId: rec.departmentId,
          invoiceType: "monthly",
        });
        if (!savedInv) {
          return false;
        }
        deps.createTransaction({
          ...rec.txnPayload,
          invoice_id: savedInv.id,
        });
        return true;
      } catch {
        return false;
      }
    })
  );

  const succeededCount = outcomes.filter(Boolean).length;
  return {
    succeededCount,
    failedCount: outcomes.length - succeededCount,
  };
}
