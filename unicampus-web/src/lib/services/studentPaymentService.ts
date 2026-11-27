import { CANONICAL_STUDENT } from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";
import { fetchStudentInvoices, upsertStudentInvoice } from "@/lib/supabase/invoiceSync";
import { isUuid, supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import {
  BillingModel,
  FeeCategory,
  FeeLineItem,
  OrdinalSemesterName,
  PaymentTransaction,
  SemesterInvoice,
} from "@/types/admin";

export interface StudentInvoiceQueryContext {
  id?: string;
  studentId?: string;
  name?: string;
  departmentName?: string;
  semesterName?: string;
  billingModel?: BillingModel;
  monthlyTuitionFee?: number | null;
  perCreditRate?: number | null;
  baseTermFee?: number | null;
  enrolledCredits?: number | null;
}

const INVOICES_STORAGE_KEY = "unicampus_student_invoices";
const LIVE_INVOICES_CACHE_PREFIX = "unicampus_live_student_invoices";

export const INITIAL_SEMESTER_INVOICES: SemesterInvoice[] = [
  {
    id: "inv-sem-6",
    invoice_no: "INV-2026-0622",
    student_id: CANONICAL_STUDENT.studentId,
    student_name: CANONICAL_STUDENT.name,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "6th Semester",
    term_label: "3rd Year • 6th Semester",
    due_date: "2026-10-31",
    total_amount: 48500,
    paid_amount: 25000,
    due_amount: 23500,
    status: "Pending",
    last_paid_at: "2026-03-05T11:30:00Z",
    line_items: [
      { id: "fee-6-1", label: "Tuition Fee (15 Credits)", category: "Tuition", amount: 32000 },
      { id: "fee-6-2", label: "Computer Lab & Cloud Sessional Fee", category: "Lab", amount: 9000 },
      { id: "fee-6-3", label: "Semester Final Examination Fee", category: "Exam", amount: 4500 },
      { id: "fee-6-4", label: "Central Library & ACM Portal Fee", category: "Library", amount: 3000 },
    ],
  },
  {
    id: "inv-sem-5",
    invoice_no: "INV-2025-0518",
    student_id: CANONICAL_STUDENT.studentId,
    student_name: CANONICAL_STUDENT.name,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "5th Semester",
    term_label: "3rd Year • 5th Semester",
    due_date: "2025-10-20",
    total_amount: 48500,
    paid_amount: 48500,
    due_amount: 0,
    status: "Paid",
    last_paid_at: "2025-10-17T09:12:00Z",
    line_items: [
      { id: "fee-5-1", label: "Tuition Fee (15 Credits)", category: "Tuition", amount: 32000 },
      { id: "fee-5-2", label: "Microprocessor & Hardware Lab Fee", category: "Lab", amount: 9000 },
      { id: "fee-5-3", label: "Semester Final Examination Fee", category: "Exam", amount: 4500 },
      { id: "fee-5-4", label: "Central Library & Digital Resource Fee", category: "Library", amount: 3000 },
    ],
  },
  {
    id: "inv-sem-4",
    invoice_no: "INV-2025-0412",
    student_id: CANONICAL_STUDENT.studentId,
    student_name: CANONICAL_STUDENT.name,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "4th Semester",
    term_label: "2nd Year • 4th Semester",
    due_date: "2025-04-20",
    total_amount: 48000,
    paid_amount: 48000,
    due_amount: 0,
    status: "Paid",
    last_paid_at: "2025-04-15T09:30:00Z",
    line_items: [
      { id: "fee-4-1", label: "Tuition Fee (15 Credits)", category: "Tuition", amount: 32000 },
      { id: "fee-4-2", label: "Data Structures & Algorithm Lab", category: "Lab", amount: 9000 },
      { id: "fee-4-3", label: "Semester Final Examination Fee", category: "Exam", amount: 4000 },
      { id: "fee-4-4", label: "Central Library & Student Activity Fee", category: "Library", amount: 3000 },
    ],
  },
  {
    id: "inv-sem-3",
    invoice_no: "INV-2024-0309",
    student_id: CANONICAL_STUDENT.studentId,
    student_name: CANONICAL_STUDENT.name,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "3rd Semester",
    term_label: "2nd Year • 3rd Semester",
    due_date: "2024-10-25",
    total_amount: 47500,
    paid_amount: 47500,
    due_amount: 0,
    status: "Paid",
    last_paid_at: "2024-10-22T11:40:00Z",
    line_items: [
      { id: "fee-3-1", label: "Tuition Fee (15 Credits)", category: "Tuition", amount: 32000 },
      { id: "fee-3-2", label: "Object Oriented Programming Lab", category: "Lab", amount: 9000 },
      { id: "fee-3-3", label: "Semester Final Examination Fee", category: "Exam", amount: 3500 },
      { id: "fee-3-4", label: "Central Library Fee", category: "Library", amount: 3000 },
    ],
  },
  {
    id: "inv-sem-2",
    invoice_no: "INV-2024-0204",
    student_id: CANONICAL_STUDENT.studentId,
    student_name: CANONICAL_STUDENT.name,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "2nd Semester",
    term_label: "1st Year • 2nd Semester",
    due_date: "2024-04-20",
    total_amount: 47000,
    paid_amount: 47000,
    due_amount: 0,
    status: "Paid",
    last_paid_at: "2024-04-18T14:20:00Z",
    line_items: [
      { id: "fee-2-1", label: "Tuition Fee (15 Credits)", category: "Tuition", amount: 32000 },
      { id: "fee-2-2", label: "Structured Programming Lab", category: "Lab", amount: 9000 },
      { id: "fee-2-3", label: "Semester Final Examination Fee", category: "Exam", amount: 3000 },
      { id: "fee-2-4", label: "Central Library Fee", category: "Library", amount: 3000 },
    ],
  },
  {
    id: "inv-sem-1",
    invoice_no: "INV-2023-0101",
    student_id: CANONICAL_STUDENT.studentId,
    student_name: CANONICAL_STUDENT.name,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "1st Semester",
    term_label: "1st Year • 1st Semester",
    due_date: "2023-11-15",
    total_amount: 46500,
    paid_amount: 46500,
    due_amount: 0,
    status: "Paid",
    last_paid_at: "2023-11-10T10:15:00Z",
    line_items: [
      { id: "fee-1-1", label: "Tuition Fee (15 Credits)", category: "Tuition", amount: 32000 },
      { id: "fee-1-2", label: "Physics & Electronics Lab", category: "Lab", amount: 8500 },
      { id: "fee-1-3", label: "Semester Final Examination Fee", category: "Exam", amount: 3000 },
      { id: "fee-1-4", label: "Admission & Registration Logistics", category: "Tuition", amount: 3000 },
    ],
  },
];

export const INITIAL_STUDENT_TRANSACTIONS: PaymentTransaction[] = [
  {
    id: "txn-stud-6-1",
    transaction_id: "TXN-20260305-4421",
    user_name: CANONICAL_STUDENT.name,
    student_id: CANONICAL_STUDENT.studentId,
    user_id: CANONICAL_STUDENT.id,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "6th Semester",
    type: "student_fee",
    amount: 25000,
    payment_method: "bKash",
    status: "Paid",
    receipt_number: "REC-984421",
    created_at: "2026-03-05T11:30:00Z",
  },
  {
    id: "txn-stud-5",
    transaction_id: "TXN-20251017-1042",
    user_name: CANONICAL_STUDENT.name,
    student_id: CANONICAL_STUDENT.studentId,
    user_id: CANONICAL_STUDENT.id,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "5th Semester",
    type: "student_fee",
    amount: 48500,
    payment_method: "bKash",
    status: "Paid",
    receipt_number: "REC-982144",
    created_at: "2025-10-17T09:12:00Z",
  },
  {
    id: "txn-stud-4",
    transaction_id: "TXN-20250415-3312",
    user_name: CANONICAL_STUDENT.name,
    student_id: CANONICAL_STUDENT.studentId,
    user_id: CANONICAL_STUDENT.id,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "4th Semester",
    type: "student_fee",
    amount: 48000,
    payment_method: "SSLCommerz",
    status: "Paid",
    receipt_number: "REC-871203",
    created_at: "2025-04-15T09:30:00Z",
  },
  {
    id: "txn-stud-3",
    transaction_id: "TXN-20241022-2291",
    user_name: CANONICAL_STUDENT.name,
    student_id: CANONICAL_STUDENT.studentId,
    user_id: CANONICAL_STUDENT.id,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "3rd Semester",
    type: "student_fee",
    amount: 47500,
    payment_method: "bKash",
    status: "Paid",
    receipt_number: "REC-762910",
    created_at: "2024-10-22T11:40:00Z",
  },
  {
    id: "txn-stud-2",
    transaction_id: "TXN-20240418-1845",
    user_name: CANONICAL_STUDENT.name,
    student_id: CANONICAL_STUDENT.studentId,
    user_id: CANONICAL_STUDENT.id,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "2nd Semester",
    type: "student_fee",
    amount: 47000,
    payment_method: "SSLCommerz",
    status: "Paid",
    receipt_number: "REC-654829",
    created_at: "2024-04-18T14:20:00Z",
  },
  {
    id: "txn-stud-1",
    transaction_id: "TXN-20231110-1120",
    user_name: CANONICAL_STUDENT.name,
    student_id: CANONICAL_STUDENT.studentId,
    user_id: CANONICAL_STUDENT.id,
    department_name: CANONICAL_STUDENT.departmentName,
    semester_name: "1st Semester",
    type: "student_fee",
    amount: 46500,
    payment_method: "bKash",
    status: "Paid",
    receipt_number: "REC-543210",
    created_at: "2023-11-10T10:15:00Z",
  },
];

class StudentPaymentService {
  private hydratePromise: Promise<SemesterInvoice[]> | null = null;

  private getInvoicesKey(studentKey?: string): string {
    if (!supabaseSyncBridge.isLive() || !studentKey) return INVOICES_STORAGE_KEY;
    return `${INVOICES_STORAGE_KEY}:${studentKey}`;
  }

  private getLiveInvoicesCacheKey(studentKey?: string): string {
    return `${LIVE_INVOICES_CACHE_PREFIX}:${studentKey || "default"}`;
  }

  async hydrateFromSupabase(
    student?: StudentInvoiceQueryContext,
    force: boolean = false
  ): Promise<SemesterInvoice[]> {
    if (typeof window === "undefined" || !supabaseSyncBridge.isLive()) {
      return this.getInvoices(student);
    }
    if (this.hydratePromise && !force) {
      return this.hydratePromise;
    }

    this.hydratePromise = (async () => {
      try {
        const [, liveDbInvoices] = await Promise.all([
          adminService.hydrateFromSupabase(force),
          fetchStudentInvoices(student?.id, student?.studentId),
        ]);

        const studentKey = student?.id || student?.studentId;
        if (studentKey) {
          try {
            localStorage.setItem(
              this.getLiveInvoicesCacheKey(studentKey),
              JSON.stringify(liveDbInvoices)
            );
          } catch {
            // ignore storage quota errors
          }
        }

        const reconciled = this.getInvoices(student);
        window.dispatchEvent(new Event("unicampus:finance-updated"));
        return reconciled;
      } catch {
        return this.getInvoices(student);
      } finally {
        this.hydratePromise = null;
      }
    })();

    return this.hydratePromise;
  }

  private buildLiveDefaultInvoice(student: {
    id?: string;
    studentId?: string;
    name?: string;
    departmentName?: string;
    semesterName?: string;
    billingModel?: BillingModel;
    monthlyTuitionFee?: number | null;
    perCreditRate?: number | null;
    baseTermFee?: number | null;
    enrolledCredits?: number | null;
  }): SemesterInvoice {
    const sem = (student.semesterName || "1st Semester") as OrdinalSemesterName;
    const deptName = student.departmentName || "Academic Department";
    const sId = student.studentId || "Pending ID";
    const sName = student.name || "Student";
    const billingModel: BillingModel = student.billingModel || "fixed_term";

    if (billingModel === "monthly") {
      const monthLabel = new Date().toLocaleDateString("en-US", {
        month: "long",
        year: "numeric",
      });
      const monthlyFee = Number(student.monthlyTuitionFee || 2500);
      const lineItems: FeeLineItem[] = [
        {
          id: "fee-monthly-1",
          label: `Monthly Tuition Fee (${monthLabel})`,
          category: "Tuition",
          amount: monthlyFee,
        },
        {
          id: "fee-monthly-2",
          label: "Session & Term Examination Fee",
          category: "Exam",
          amount: 600,
        },
        {
          id: "fee-monthly-3",
          label: "ICT Lab & Library Maintenance",
          category: "Lab",
          amount: 400,
        },
      ];
      const total = lineItems.reduce((sum, item) => sum + item.amount, 0);
      return {
        id: `inv-monthly-${sId}-${monthLabel.replace(/\s+/g, "").toLowerCase()}`,
        invoice_no: `MNT-2026-${sId.replace(/[^0-9A-Za-z]/g, "").slice(-4) || "1001"}`,
        student_id: sId,
        student_name: sName,
        department_name: deptName,
        semester_name: sem,
        term_label: `${monthLabel} · ${sem}`,
        billing_model: "monthly",
        billing_period: monthLabel,
        due_date: "2026-12-10",
        line_items: lineItems,
        total_amount: total,
        paid_amount: 0,
        due_amount: total,
        status: "Pending",
        last_paid_at: null,
      };
    }

    if (billingModel === "per_credit") {
      const credits = Number(student.enrolledCredits || 15);
      const rate = Number(student.perCreditRate || 2500);
      const baseFee = Number(student.baseTermFee ?? 5000);
      const tuitionTotal = Math.round(credits * rate);
      const lineItems: FeeLineItem[] = [
        {
          id: "fee-credit-1",
          label: `Per-Credit Tuition (${credits} Credits × ৳${rate.toLocaleString()})`,
          category: "Tuition",
          amount: tuitionTotal,
        },
        ...(baseFee > 0
          ? [
              {
                id: "fee-credit-2",
                label: "Base Term & Academic Services Fee",
                category: "Exam" as FeeCategory,
                amount: baseFee,
              },
            ]
          : []),
      ];
      const total = lineItems.reduce((sum, item) => sum + item.amount, 0);
      return {
        id: `inv-credit-${sId}-${sem.replace(/\s+/g, "").toLowerCase()}`,
        invoice_no: `CRD-2026-${sId.replace(/[^0-9A-Za-z]/g, "").slice(-4) || "1001"}`,
        student_id: sId,
        student_name: sName,
        department_name: deptName,
        semester_name: sem,
        term_label: `Per-Credit Billing · ${sem}`,
        billing_model: "per_credit",
        enrolled_credits: credits,
        per_credit_rate: rate,
        due_date: "2026-12-15",
        line_items: lineItems,
        total_amount: total,
        paid_amount: 0,
        due_amount: total,
        status: "Pending",
        last_paid_at: null,
      };
    }

    const lineItems: FeeLineItem[] = [
      { id: "fee-live-1", label: `Tuition Fee (${sem})`, category: "Tuition", amount: 38000 },
      { id: "fee-live-2", label: "Computer Lab & Library Access", category: "Lab", amount: 4500 },
      { id: "fee-live-3", label: "Midterm & Final Examination Fee", category: "Exam", amount: 3000 },
      { id: "fee-live-4", label: "Campus Transport & Utilities", category: "Transport", amount: 2500 },
    ];
    const total = lineItems.reduce((sum, item) => sum + item.amount, 0);
    return {
      id: `inv-live-${sId}-${sem.replace(/\s+/g, "").toLowerCase()}`,
      invoice_no: `INV-2026-${sId.replace(/[^0-9A-Za-z]/g, "").slice(-4) || "1001"}`,
      student_id: sId,
      student_name: sName,
      department_name: deptName,
      semester_name: sem,
      term_label: `Academic Year 2026 · ${sem}`,
      billing_model: "fixed_term",
      due_date: "2026-12-15",
      line_items: lineItems,
      total_amount: total,
      paid_amount: 0,
      due_amount: total,
      status: "Pending",
      last_paid_at: null,
    };
  }

  private ensureSeededTransactions(): void {
    if (typeof window === "undefined" || supabaseSyncBridge.isLive()) return;
    try {
      const allTxns = adminService.getTransactions();
      const existingIds = new Set(allTxns.map((t) => t.receipt_number));
      let added = false;
      const missing = INITIAL_STUDENT_TRANSACTIONS.filter(
        (t) => !existingIds.has(t.receipt_number)
      );

      if (missing.length > 0) {
        // Seed into admin transactions (Demo Mode only)
        const storageKey = "unicampus_admin_transactions";
        const updated = [...allTxns, ...missing];
        localStorage.setItem(storageKey, JSON.stringify(updated));
        added = true;
      }

      if (added) {
        window.dispatchEvent(new Event("unicampus:finance-updated"));
      }
    } catch {
      // localStorage may fail in restricted sandbox
    }
  }

  getInvoices(student?: StudentInvoiceQueryContext): SemesterInvoice[] {
    const isLive = supabaseSyncBridge.isLive();
    if (!isLive) {
      if (typeof window === "undefined") return INITIAL_SEMESTER_INVOICES;
      if (student?.billingModel === "monthly") {
        return [this.buildLiveDefaultInvoice(student)];
      }
      try {
        this.ensureSeededTransactions();
        const stored = localStorage.getItem(INVOICES_STORAGE_KEY);
        if (!stored) {
          localStorage.setItem(
            INVOICES_STORAGE_KEY,
            JSON.stringify(INITIAL_SEMESTER_INVOICES)
          );
          return INITIAL_SEMESTER_INVOICES;
        }
        return JSON.parse(stored) as SemesterInvoice[];
      } catch {
        return INITIAL_SEMESTER_INVOICES;
      }
    }

    if (typeof window === "undefined") return [];
    if (!student?.id && !student?.studentId) return [];

    const studentKey = student.id || student.studentId;
    const storageKey = this.getInvoicesKey(studentKey);
    const liveCacheKey = this.getLiveInvoicesCacheKey(studentKey);
    const liveTxns = this.getStudentTransactions(student);

    try {
      const liveRaw = localStorage.getItem(liveCacheKey);
      const liveDbInvoices = liveRaw ? (JSON.parse(liveRaw) as SemesterInvoice[]) : [];
      const storedRaw = localStorage.getItem(storageKey);
      const storedInvoices = storedRaw ? (JSON.parse(storedRaw) as SemesterInvoice[]) : [];

      let invoices: SemesterInvoice[] =
        liveDbInvoices.length > 0
          ? liveDbInvoices
          : storedInvoices.length > 0
            ? storedInvoices
            : [this.buildLiveDefaultInvoice(student)];

      // Refresh synthesized default invoice if billing model or approved enrolledCredits changed while unpaid
      if (
        liveDbInvoices.length === 0 &&
        invoices.length === 1 &&
        !isUuid(invoices[0].id) &&
        invoices[0].paid_amount === 0
      ) {
        const modelChanged =
          student.billingModel &&
          invoices[0].billing_model &&
          invoices[0].billing_model !== student.billingModel;
        const creditsChanged =
          student.billingModel === "per_credit" &&
          typeof student.enrolledCredits === "number" &&
          student.enrolledCredits > 0 &&
          invoices[0].enrolled_credits !== student.enrolledCredits;
        if (modelChanged || creditsChanged) {
          invoices = [this.buildLiveDefaultInvoice(student)];
        }
      }

      // 1. Reconcile Paid transactions against matching invoices
      invoices = invoices.map((inv) => {
        const isPrimaryTermInvoice =
          !inv.invoice_type ||
          inv.invoice_type === "tuition" ||
          inv.invoice_type === "per_credit" ||
          inv.invoice_type === "monthly";

        const paidMatchingTxns = liveTxns
          .filter((t) => {
            if (t.status !== "Paid") return false;
            if (t.invoice_id && t.invoice_id === inv.id) return true;
            if (t.receipt_number && t.receipt_number === inv.invoice_no) return true;
            if (
              isPrimaryTermInvoice &&
              !t.invoice_id &&
              t.semester_name &&
              t.semester_name === inv.semester_name
            ) {
              return true;
            }
            return false;
          })
          .reduce((sum, t) => sum + Number(t.amount || 0), 0);

        const effectivePaid = isUuid(inv.id)
          ? Math.max(Number(inv.paid_amount || 0), paidMatchingTxns)
          : Math.max(Number(inv.paid_amount || 0), paidMatchingTxns);
        const effectiveDue = Math.max(0, Number(inv.total_amount || 0) - effectivePaid);
        return {
          ...inv,
          paid_amount: effectivePaid,
          due_amount: effectiveDue,
          status: effectiveDue === 0 ? "Paid" : inv.status === "Overdue" ? "Overdue" : "Pending",
        };
      });

      // 2. Reconcile Admin-created Pending/Overdue payments rows not yet linked to a student_invoices row
      const unlinkedAdminDueTxns = liveTxns.filter((t) => {
        if (t.type !== "student_fee" && t.type !== "late_fine") return false;
        if (t.status !== "Pending" && t.status !== "Overdue") return false;

        const alreadyRepresented =
          Boolean(t.invoice_id && invoices.some((inv) => inv.id === t.invoice_id)) ||
          invoices.some(
            (inv) =>
              inv.invoice_no === t.receipt_number ||
              (inv.receipt_number && inv.receipt_number === t.receipt_number) ||
              inv.line_items.some((li) => t.receipt_number && li.id.includes(t.receipt_number))
          );

        return !alreadyRepresented;
      });

      if (unlinkedAdminDueTxns.length > 0) {
        const extraInvoices: SemesterInvoice[] = unlinkedAdminDueTxns.map((t) => {
          const amt = Math.max(0, Number(t.amount || 0));
          const semLabel = t.semester_name || student.semesterName || "1st Semester";
          const periodLabel = t.billing_period || semLabel;
          const isLateFine = t.type === "late_fine";
          const isMonthly = Boolean(t.billing_period);
          const createdDate = t.created_at ? new Date(t.created_at) : new Date();
          const dueDate = new Date(createdDate.getTime() + 14 * 86400000)
            .toISOString()
            .slice(0, 10);

          return {
            id: t.id,
            invoice_no: t.receipt_number || t.transaction_id,
            student_profile_id: t.user_id || student.id || null,
            student_id: t.student_id || student.studentId || "Pending ID",
            student_name: t.user_name || student.name || "Student",
            department_name:
              t.department_name || student.departmentName || "Academic Department",
            semester_name: semLabel,
            term_label: isLateFine
              ? `Late Fine · ${periodLabel}`
              : isMonthly
                ? `${periodLabel} · ${semLabel}`
                : `Admin Fee · ${semLabel}`,
            invoice_type: isLateFine ? "late_fine" : isMonthly ? "monthly" : "custom",
            billing_model: isMonthly ? "monthly" : "fixed_term",
            billing_period: t.billing_period ?? null,
            due_date: dueDate,
            line_items: [
              {
                id: `fee-txn-${t.id}`,
                label: isLateFine
                  ? `Late Fine (${t.receipt_number || t.transaction_id})`
                  : isMonthly
                    ? `Monthly Tuition & Fees (${t.billing_period})`
                    : `Institutional Fee (${t.receipt_number || t.transaction_id})`,
                category: isLateFine ? "Late Fine" : "Tuition",
                amount: amt,
              },
            ],
            total_amount: amt,
            paid_amount: 0,
            due_amount: amt,
            status: t.status,
            payment_id: t.id,
            transaction_id: t.transaction_id,
            receipt_number: t.receipt_number,
            last_paid_at: null,
          };
        });

        invoices = [...invoices, ...extraInvoices];
      }

      // Sort unpaid invoices before fully cleared invoices
      invoices.sort((a, b) => {
        const aUnpaid = (a.due_amount || 0) > 0 ? 0 : 1;
        const bUnpaid = (b.due_amount || 0) > 0 ? 0 : 1;
        return aUnpaid - bUnpaid;
      });

      localStorage.setItem(storageKey, JSON.stringify(invoices));
      return invoices;
    } catch {
      return [this.buildLiveDefaultInvoice(student)];
    }
  }

  /**
   * Computes and synchronizes a Per-Credit invoice (`enrolledCredits * perCreditRate + baseTermFee`)
   * whenever an Open/Hybrid course advising submission is approved.
   */
  syncPerCreditInvoice(params: {
    studentId: string;
    studentProfileId?: string;
    studentName: string;
    departmentName: string;
    departmentId?: string;
    semesterName: string;
    enrolledCredits: number;
    perCreditRate?: number;
    baseTermFee?: number;
  }): SemesterInvoice {
    const credits = Math.max(0, Number(params.enrolledCredits) || 0);
    const rate = Math.max(0, Number(params.perCreditRate ?? 2500));
    const baseFee = Math.max(0, Number(params.baseTermFee ?? 5000));
    const tuitionTotal = Math.round(credits * rate);
    const totalAmount = tuitionTotal + Math.round(baseFee);

    const studentCtx = {
      id: params.studentProfileId,
      studentId: params.studentId,
      name: params.studentName,
      departmentName: params.departmentName,
      semesterName: params.semesterName,
      billingModel: "per_credit" as BillingModel,
      perCreditRate: rate,
      baseTermFee: baseFee,
      enrolledCredits: credits,
    };

    const invoices = this.getInvoices(studentCtx);
    const existingIdx = invoices.findIndex(
      (inv) =>
        inv.student_id === params.studentId &&
        inv.semester_name === params.semesterName
    );
    const existing = existingIdx >= 0 ? invoices[existingIdx] : null;
    const paidAmount = existing?.paid_amount || 0;
    const dueAmount = Math.max(0, totalAmount - paidAmount);

    const lineItems: FeeLineItem[] = [
      {
        id: `fee-per-credit-${Date.now()}`,
        label: `Per-Credit Tuition (${credits} Credits × ৳${rate.toLocaleString()})`,
        category: "Tuition",
        amount: tuitionTotal,
      },
      ...(baseFee > 0
        ? [
            {
              id: `fee-base-term-${Date.now()}`,
              label: "Base Term & Academic Services Fee",
              category: "Exam" as FeeCategory,
              amount: Math.round(baseFee),
            },
          ]
        : []),
    ];

    const updatedInvoice: SemesterInvoice = {
      id:
        existing?.id ||
        `inv-credit-${params.studentId}-${params.semesterName.replace(/\s+/g, "").toLowerCase()}`,
      invoice_no:
        existing?.invoice_no ||
        `CRD-2026-${params.studentId.replace(/[^0-9A-Za-z]/g, "").slice(-4) || "1001"}`,
      student_id: params.studentId,
      student_name: params.studentName,
      department_name: params.departmentName,
      semester_name: params.semesterName,
      term_label: `Per-Credit Billing (${credits} Cr) · ${params.semesterName}`,
      billing_model: "per_credit",
      enrolled_credits: credits,
      per_credit_rate: rate,
      due_date: existing?.due_date || "2026-12-15",
      line_items: lineItems,
      total_amount: totalAmount,
      paid_amount: paidAmount,
      due_amount: dueAmount,
      status: dueAmount === 0 ? "Paid" : "Pending",
      last_paid_at: existing?.last_paid_at || null,
    };

    const nextInvoices =
      existingIdx >= 0
        ? invoices.map((inv, idx) => (idx === existingIdx ? updatedInvoice : inv))
        : [updatedInvoice, ...invoices];

    if (typeof window !== "undefined") {
      try {
        localStorage.setItem(
          this.getInvoicesKey(params.studentProfileId || params.studentId),
          JSON.stringify(nextInvoices)
        );
        window.dispatchEvent(new Event("unicampus:finance-updated"));
      } catch {
        // storage quota
      }
    }

    if (supabaseSyncBridge.isLive()) {
      void upsertStudentInvoice(updatedInvoice, {
        studentProfileId: params.studentProfileId,
        departmentId: params.departmentId,
        invoiceType: "per_credit",
        baseTermFee: baseFee,
      }).then((savedInv) => {
        if (savedInv && typeof window !== "undefined") {
          try {
            const cacheKey = this.getLiveInvoicesCacheKey(
              params.studentProfileId || params.studentId
            );
            const raw = localStorage.getItem(cacheKey);
            const existingList = raw ? (JSON.parse(raw) as SemesterInvoice[]) : [];
            const merged = existingList.some((i) => i.invoice_no === savedInv.invoice_no)
              ? existingList.map((i) => (i.invoice_no === savedInv.invoice_no ? savedInv : i))
              : [savedInv, ...existingList];
            localStorage.setItem(cacheKey, JSON.stringify(merged));
            window.dispatchEvent(new Event("unicampus:finance-updated"));
          } catch {
            // ignore
          }
        }
      });
    }

    adminService.logAction({
      category: "Finance",
      title: "Per-Credit Tuition Synced",
      description: `Calculated ৳${totalAmount.toLocaleString()} (${credits} cr × ৳${rate.toLocaleString()} + ৳${Math.round(baseFee).toLocaleString()} base fee) for ${params.studentName}.`,
      actor_name: "Academic Advising",
      department_id: params.departmentId || null,
      department_name: params.departmentName,
      iconBg: "bg-brand-soft",
      iconColor: "text-brand",
    });

    return updatedInvoice;
  }

  getInvoiceById(id: string): SemesterInvoice | undefined {
    return this.getInvoices().find((inv) => inv.id === id || inv.invoice_no === id);
  }

  getCurrentSemesterInvoice(): SemesterInvoice {
    const invoices = this.getInvoices();
    return invoices[0] || INITIAL_SEMESTER_INVOICES[0];
  }

  recordGatewayPayment(params: {
    invoiceId: string;
    amount: number;
    gateway: "bkash" | "sslcommerz";
    trxId?: string;
    payer?: {
      id: string;
      studentId: string;
      name: string;
      departmentName: string;
      departmentId?: string;
      semesterName?: string;
    };
  }): { invoice: SemesterInvoice; transaction: PaymentTransaction } {
    const isLive = supabaseSyncBridge.isLive();
    const payerKey = params.payer?.id || params.payer?.studentId;
    const invoices = this.getInvoices(params.payer);
    const invoiceIndex = invoices.findIndex(
      (inv) => inv.id === params.invoiceId || inv.invoice_no === params.invoiceId
    );

    const targetInvoice =
      invoiceIndex >= 0
        ? invoices[invoiceIndex]
        : isLive && params.payer
        ? this.buildLiveDefaultInvoice(params.payer)
        : this.getCurrentSemesterInvoice();

    const paidAmount = Number(params.amount);
    const updatedPaid = (targetInvoice.paid_amount || 0) + paidAmount;
    const updatedDue = Math.max(0, (targetInvoice.total_amount || 0) - updatedPaid);
    const updatedStatus = updatedDue === 0 ? "Paid" : "Pending";
    const now = new Date().toISOString();

    const updatedInvoice: SemesterInvoice = {
      ...targetInvoice,
      paid_amount: updatedPaid,
      due_amount: updatedDue,
      status: updatedStatus,
      last_paid_at: now,
    };

    if (invoiceIndex >= 0) {
      invoices[invoiceIndex] = updatedInvoice;
    } else if (invoices.length > 0) {
      invoices[0] = updatedInvoice;
    } else {
      invoices.push(updatedInvoice);
    }

    if (typeof window !== "undefined") {
      try {
        localStorage.setItem(this.getInvoicesKey(payerKey), JSON.stringify(invoices));
      } catch {
        // storage quota or disabled
      }
    }

    // Generate matching receipt and transaction
    const dateTag = now.slice(0, 10).replace(/-/g, "");
    const randomHex = Math.floor(1000 + Math.random() * 9000);
    const randomReceipt = Math.floor(100000 + Math.random() * 900000);

    const generatedTrxId =
      params.trxId || `TXN-${dateTag}-${randomHex}`;
    const generatedReceiptNo = `REC-${randomReceipt}`;

    const payerName =
      params.payer?.name || targetInvoice.student_name || CANONICAL_STUDENT.name;
    const payerStudentId =
      params.payer?.studentId || targetInvoice.student_id || CANONICAL_STUDENT.studentId;
    const payerUserId =
      params.payer?.id || (isLive ? "" : CANONICAL_STUDENT.id);
    const payerDeptName =
      params.payer?.departmentName ||
      targetInvoice.department_name ||
      CANONICAL_STUDENT.departmentName;

    const newTxn = adminService.createTransaction({
      transaction_id: generatedTrxId,
      receipt_number: generatedReceiptNo,
      user_name: payerName,
      student_id: payerStudentId,
      user_id: payerUserId,
      department_name: payerDeptName,
      semester_name: targetInvoice.semester_name,
      type: "student_fee",
      amount: paidAmount,
      payment_method: params.gateway === "bkash" ? "bKash" : "SSLCommerz",
      status: "Paid",
    });

    if (typeof window !== "undefined") {
      window.dispatchEvent(new Event("unicampus:finance-updated"));
    }

    if (updatedDue === 0 && (params.payer?.id || targetInvoice.student_id)) {
      adminService.toggleStudentHold(
        params.payer?.id || targetInvoice.student_id,
        "financial",
        false,
        "Dues cleared in full via online payment"
      );
    }

    adminService.logAction({
      category: "Finance",
      title: "Fee Payment Received",
      description: `Payment of ৳${paidAmount.toLocaleString()} received from ${payerName} via ${params.gateway === "bkash" ? "bKash" : "SSLCommerz"}.`,
      actor_name: payerName,
      department_id: params.payer?.departmentId || (isLive ? null : "dept-cse"),
      department_name: payerDeptName,
      iconBg: "bg-brand-soft",
      iconColor: "text-brand",
    });

    return {
      invoice: updatedInvoice,
      transaction: newTxn,
    };
  }

  issueCustomFee(
    studentId: string,
    label: string,
    category: FeeCategory,
    amount: number,
    termLabel?: string
  ): SemesterInvoice {
    const trimmedId = studentId.trim();
    const matchedProfile = adminService
      .getProfiles()
      .find(
        (p) =>
          p.role === "student" &&
          (p.student_id?.toLowerCase() === trimmedId.toLowerCase() ||
            p.id === trimmedId ||
            p.email.toLowerCase() === trimmedId.toLowerCase())
      );

    const studentCtx = matchedProfile
      ? {
          id: matchedProfile.id,
          studentId: matchedProfile.student_id || trimmedId,
          name: matchedProfile.full_name,
          departmentName: matchedProfile.department_name || "Academic Department",
          semesterName: matchedProfile.semester_name || "1st Semester",
        }
      : undefined;

    const invoices = this.getInvoices(studentCtx);
    let invoiceIndex = invoices.findIndex((inv) => inv.student_id === (studentCtx?.studentId || trimmedId));
    if (invoiceIndex === -1 && termLabel) {
      invoiceIndex = invoices.findIndex((inv) => inv.term_label === termLabel);
    }
    if (invoiceIndex === -1 && invoices.length > 0) {
      invoiceIndex = 0;
    }
    const targetInvoice =
      (invoiceIndex >= 0 ? invoices[invoiceIndex] : null) ||
      (studentCtx ? this.buildLiveDefaultInvoice(studentCtx) : INITIAL_SEMESTER_INVOICES[0]);
    const feeAmount = Number(amount);
    const nowTag = new Date().toISOString().slice(0, 10).replace(/-/g, "");
    const customTxnId = `DUE-${nowTag}-${Math.floor(1000 + Math.random() * 9000)}`;
    const customRecNo = `INV-${Math.floor(100000 + Math.random() * 900000)}`;
    const newLineItem: FeeLineItem = {
      id: `fee-custom-${customRecNo}-${Date.now()}`,
      label,
      category,
      amount: feeAmount,
    };
    const updatedTotal = (targetInvoice.total_amount || 0) + feeAmount;
    const updatedDue = Math.max(0, (targetInvoice.due_amount || 0) + feeAmount);
    const updatedInvoice: SemesterInvoice = {
      ...targetInvoice,
      line_items: [...targetInvoice.line_items, newLineItem],
      total_amount: updatedTotal,
      due_amount: updatedDue,
      status: updatedDue === 0 ? "Paid" : "Pending",
    };

    const nextInvoices =
      invoiceIndex >= 0
        ? invoices.map((inv, idx) => (idx === invoiceIndex ? updatedInvoice : inv))
        : [updatedInvoice, ...invoices];

    if (typeof window !== "undefined") {
      try {
        localStorage.setItem(
          this.getInvoicesKey(studentCtx?.id || studentCtx?.studentId),
          JSON.stringify(nextInvoices)
        );
      } catch {
        // quota
      }
    }

    const txnPayload = {
      transaction_id: customTxnId,
      receipt_number: customRecNo,
      user_name: studentCtx?.name || targetInvoice.student_name,
      student_id: studentCtx?.studentId || targetInvoice.student_id,
      user_id: studentCtx?.id || "",
      department_name: studentCtx?.departmentName || targetInvoice.department_name,
      semester_name: (studentCtx?.semesterName ||
        targetInvoice.semester_name) as OrdinalSemesterName,
      type: (category === "Late Fine" ? "late_fine" : "student_fee") as
        | "late_fine"
        | "student_fee",
      amount: feeAmount,
      payment_method: "Bank Transfer" as const,
      status: "Pending" as const,
    };

    // Persist invoice & linked Pending fee/fine row in Supabase so Admin Finance & Student Dues stay synced
    if (supabaseSyncBridge.isLive()) {
      void upsertStudentInvoice(updatedInvoice, {
        studentProfileId: matchedProfile?.id || studentCtx?.id || null,
        departmentId: matchedProfile?.department_id || null,
        invoiceType: category === "Late Fine" ? "late_fine" : "custom",
      }).then((savedInv) => {
        if (savedInv && typeof window !== "undefined") {
          try {
            const cacheKey = this.getLiveInvoicesCacheKey(
              studentCtx?.id || studentCtx?.studentId
            );
            const raw = localStorage.getItem(cacheKey);
            const existingList = raw ? (JSON.parse(raw) as SemesterInvoice[]) : [];
            const merged = existingList.some((i) => i.invoice_no === savedInv.invoice_no)
              ? existingList.map((i) => (i.invoice_no === savedInv.invoice_no ? savedInv : i))
              : [savedInv, ...existingList];
            localStorage.setItem(cacheKey, JSON.stringify(merged));
          } catch {
            // ignore
          }
        }
        adminService.createTransaction({
          ...txnPayload,
          invoice_id:
            savedInv?.id || (isUuid(updatedInvoice.id) ? updatedInvoice.id : null),
        });
      });
    } else {
      adminService.createTransaction(txnPayload);
    }

    adminService.logAction({
      category: "Finance",
      title: "Custom Fee Issued",
      description: `Issued ${label} (৳${feeAmount.toLocaleString()}) for ${studentCtx?.name || targetInvoice.student_name} (${targetInvoice.semester_name}).`,
      actor_name: "Finance Accounts",
      department_id: matchedProfile?.department_id || null,
      department_name: studentCtx?.departmentName || targetInvoice.department_name,
      iconBg: "bg-warning-light",
      iconColor: "text-warning",
    });

    return updatedInvoice;
  }

  applyTuitionWaiver(
    studentId: string,
    waiverAmount: number,
    reason: string
  ): SemesterInvoice {
    const trimmedId = studentId.trim();
    const matchedProfile = adminService
      .getProfiles()
      .find(
        (p) =>
          p.role === "student" &&
          (p.student_id?.toLowerCase() === trimmedId.toLowerCase() ||
            p.id === trimmedId ||
            p.email.toLowerCase() === trimmedId.toLowerCase())
      );

    const studentCtx = matchedProfile
      ? {
          id: matchedProfile.id,
          studentId: matchedProfile.student_id || trimmedId,
          name: matchedProfile.full_name,
          departmentName: matchedProfile.department_name || "Academic Department",
          semesterName: matchedProfile.semester_name || "1st Semester",
        }
      : undefined;

    const invoices = this.getInvoices(studentCtx);
    const invoiceIndex = invoices.findIndex(
      (inv) => inv.student_id === (studentCtx?.studentId || trimmedId)
    );
    const targetInvoice =
      (invoiceIndex >= 0 ? invoices[invoiceIndex] : invoices[0]) ||
      (studentCtx ? this.buildLiveDefaultInvoice(studentCtx) : INITIAL_SEMESTER_INVOICES[0]);
    const discount = Number(waiverAmount);

    const newLineItem: FeeLineItem = {
      id: `waiver-${Date.now()}`,
      label: `Tuition Waiver: ${reason}`,
      category: "Tuition",
      amount: -discount,
    };

    const updatedTotal = Math.max(0, (targetInvoice.total_amount || 0) - discount);
    const updatedDue = Math.max(0, (targetInvoice.due_amount || 0) - discount);
    const updatedStatus = updatedDue === 0 ? "Paid" : "Pending";

    const updatedInvoice: SemesterInvoice = {
      ...targetInvoice,
      line_items: [...targetInvoice.line_items, newLineItem],
      total_amount: updatedTotal,
      due_amount: updatedDue,
      status: updatedStatus,
    };

    const nextInvoices =
      invoiceIndex >= 0
        ? invoices.map((inv, idx) => (idx === invoiceIndex ? updatedInvoice : inv))
        : invoices.length > 0
        ? [updatedInvoice, ...invoices.slice(1)]
        : [updatedInvoice];

    if (typeof window !== "undefined") {
      try {
        localStorage.setItem(
          this.getInvoicesKey(studentCtx?.id || studentCtx?.studentId),
          JSON.stringify(nextInvoices)
        );
        window.dispatchEvent(new Event("unicampus:finance-updated"));
      } catch {
        // quota
      }
    }

    if (supabaseSyncBridge.isLive()) {
      void upsertStudentInvoice(updatedInvoice, {
        studentProfileId: matchedProfile?.id || studentCtx?.id || null,
        departmentId: matchedProfile?.department_id || null,
      }).then((savedInv) => {
        if (savedInv && typeof window !== "undefined") {
          try {
            const cacheKey = this.getLiveInvoicesCacheKey(
              studentCtx?.id || studentCtx?.studentId
            );
            const raw = localStorage.getItem(cacheKey);
            const existingList = raw ? (JSON.parse(raw) as SemesterInvoice[]) : [];
            const merged = existingList.some((i) => i.invoice_no === savedInv.invoice_no)
              ? existingList.map((i) => (i.invoice_no === savedInv.invoice_no ? savedInv : i))
              : [savedInv, ...existingList];
            localStorage.setItem(cacheKey, JSON.stringify(merged));
            window.dispatchEvent(new Event("unicampus:finance-updated"));
          } catch {
            // ignore
          }
        }
      });
    }

    // Apply waiver reduction against any open Pending/Overdue Supabase payment rows for this student
    let remainingWaiver = discount;
    const openDues = adminService
      .getTransactions()
      .filter(
        (t) =>
          (t.status === "Pending" || t.status === "Overdue") &&
          ((studentCtx?.studentId && t.student_id === studentCtx.studentId) ||
            (studentCtx?.id && t.user_id === studentCtx.id) ||
            t.student_id === trimmedId)
      );
    for (const dueTxn of openDues) {
      if (remainingWaiver <= 0) break;
      if (dueTxn.amount <= remainingWaiver) {
        remainingWaiver -= dueTxn.amount;
        adminService.updateTransaction(dueTxn.id, { amount: 0, status: "Paid" });
      } else {
        adminService.updateTransaction(dueTxn.id, {
          amount: dueTxn.amount - remainingWaiver,
        });
        remainingWaiver = 0;
      }
    }

    adminService.logAction({
      category: "Finance",
      title: "Tuition Waiver Applied",
      description: `Waiver discount ৳${discount.toLocaleString()} applied for ${studentCtx?.name || targetInvoice.student_name}: ${reason}.`,
      actor_name: "Academic Accounts",
      department_id: matchedProfile?.department_id || null,
      department_name: studentCtx?.departmentName || targetInvoice.department_name,
      iconBg: "bg-success-light",
      iconColor: "text-success",
    });

    if (updatedDue === 0 && (studentCtx?.id || targetInvoice.student_id)) {
      adminService.toggleStudentHold(
        studentCtx?.id || targetInvoice.student_id,
        "financial",
        false,
        "Dues cleared in full by tuition waiver"
      );
    }

    return updatedInvoice;
  }

  getStudentTransactions(student?: {
    id?: string;
    studentId?: string;
    name?: string;
  }): PaymentTransaction[] {
    this.ensureSeededTransactions();
    const all = adminService.getTransactions();
    if (supabaseSyncBridge.isLive()) {
      if (!student?.id && !student?.studentId && !student?.name) return [];
      return all.filter(
        (t) =>
          (student.studentId && t.student_id === student.studentId) ||
          (student.id && t.user_id === student.id) ||
          (student.name && t.user_name.toLowerCase() === student.name.toLowerCase())
      );
    }
    return all.filter(
      (t) =>
        t.student_id === (student?.studentId || CANONICAL_STUDENT.studentId) ||
        t.user_id === (student?.id || CANONICAL_STUDENT.id) ||
        t.user_name === (student?.name || CANONICAL_STUDENT.name)
    );
  }

  getTransactionByReceipt(receiptNo: string): PaymentTransaction | undefined {
    const transactions = this.getStudentTransactions();
    return transactions.find((t) => t.receipt_number === receiptNo);
  }

  resetInvoices(): SemesterInvoice[] {
    if (typeof window !== "undefined") {
      try {
        localStorage.setItem(
          INVOICES_STORAGE_KEY,
          JSON.stringify(INITIAL_SEMESTER_INVOICES)
        );
        window.dispatchEvent(new Event("unicampus:finance-updated"));
      } catch {
        // ignore
      }
    }
    return INITIAL_SEMESTER_INVOICES;
  }
}

export const studentPaymentService = new StudentPaymentService();
