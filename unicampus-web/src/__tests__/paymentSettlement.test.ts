import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { getSupabaseServerClient, isSupabaseConfigured } from "@/lib/supabase/client";
import { settleVerifiedStudentPayment } from "@/lib/supabase/paymentSettlement";

vi.mock("@/lib/supabase/client", () => ({
  isSupabaseConfigured: vi.fn(),
  getSupabaseServerClient: vi.fn(),
}));

interface QueryError {
  code?: string;
  message: string;
}

interface QueryResult {
  data: unknown;
  error: QueryError | null;
}

interface QueryContext {
  table: string;
  op: "select" | "insert" | "update" | "upsert";
  filters: Array<{ fn: string; col: string; val: unknown }>;
  payload?: Record<string, unknown>;
  upsertOptions?: { onConflict?: string };
}

type QueryHandler = (ctx: QueryContext) => QueryResult;

function createMockSupabase(handler: QueryHandler) {
  return {
    from(table: string) {
      const ctx: QueryContext = {
        table,
        op: "select",
        filters: [],
      };

      const builder = {
        select() {
          return builder;
        },
        insert(payload: Record<string, unknown>) {
          ctx.op = "insert";
          ctx.payload = payload;
          return builder;
        },
        update(payload: Record<string, unknown>) {
          ctx.op = "update";
          ctx.payload = payload;
          return builder;
        },
        upsert(payload: Record<string, unknown>, options?: { onConflict?: string }) {
          ctx.op = "upsert";
          ctx.payload = payload;
          ctx.upsertOptions = options;
          return builder;
        },
        eq(col: string, val: unknown) {
          ctx.filters.push({ fn: "eq", col, val });
          return builder;
        },
        in(col: string, val: unknown) {
          ctx.filters.push({ fn: "in", col, val });
          return builder;
        },
        gt(col: string, val: unknown) {
          ctx.filters.push({ fn: "gt", col, val });
          return builder;
        },
        maybeSingle(): Promise<QueryResult> {
          return Promise.resolve(handler(ctx));
        },
        single(): Promise<QueryResult> {
          return Promise.resolve(handler(ctx));
        },
        then<TResult1 = QueryResult, TResult2 = never>(
          onfulfilled?: ((value: QueryResult) => TResult1 | PromiseLike<TResult1>) | null,
          onrejected?: ((reason: unknown) => TResult2 | PromiseLike<TResult2>) | null
        ): Promise<TResult1 | TResult2> {
          return Promise.resolve(handler(ctx)).then(onfulfilled, onrejected);
        },
      };

      return builder;
    },
  };
}

const VALID_PROFILE_UUID = "11111111-1111-4111-8111-111111111111";
const VALID_INVOICE_UUID = "22222222-2222-4222-8222-222222222222";
const VALID_PAYMENT_UUID = "33333333-3333-4333-8333-333333333333";

describe("paymentSettlement (node server)", () => {
  const mockedIsConfigured = vi.mocked(isSupabaseConfigured);
  const mockedGetServerClient = vi.mocked(getSupabaseServerClient);

  beforeEach(() => {
    expect(typeof window).toBe("undefined");
    vi.stubEnv("SUPABASE_SERVICE_ROLE_KEY", "test-service-role-key");
    mockedIsConfigured.mockReturnValue(true);
  });

  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it("validates Supabase server configuration, service key, amount, and transactionId", async () => {
    mockedIsConfigured.mockReturnValue(false);
    await expect(
      settleVerifiedStudentPayment({
        transactionId: "TXN-1",
        gateway: "bKash",
        amount: 5000,
      })
    ).rejects.toThrow(/SUPABASE_SERVICE_ROLE_KEY/);

    mockedIsConfigured.mockReturnValue(true);
    vi.stubEnv("SUPABASE_SERVICE_ROLE_KEY", "");
    await expect(
      settleVerifiedStudentPayment({
        transactionId: "TXN-1",
        gateway: "bKash",
        amount: 5000,
      })
    ).rejects.toThrow(/SUPABASE_SERVICE_ROLE_KEY/);

    vi.stubEnv("SUPABASE_SERVICE_ROLE_KEY", "test-service-role-key");
    mockedGetServerClient.mockReturnValue(null);
    await expect(
      settleVerifiedStudentPayment({
        transactionId: "TXN-1",
        gateway: "bKash",
        amount: 5000,
      })
    ).rejects.toThrow(/Unable to initialize Supabase service_role client/);

    mockedGetServerClient.mockReturnValue(
      createMockSupabase(() => ({ data: null, error: null })) as unknown as ReturnType<
        typeof getSupabaseServerClient
      >
    );

    await expect(
      settleVerifiedStudentPayment({
        transactionId: "TXN-1",
        gateway: "bKash",
        amount: 0,
      })
    ).rejects.toThrow(/greater than 0/);

    await expect(
      settleVerifiedStudentPayment({
        transactionId: "   ",
        gateway: "bKash",
        amount: 1000,
      })
    ).rejects.toThrow(/Transaction ID is required/);
  });

  it("short-circuits idempotently when transaction_id is already Paid", async () => {
    const ops: Array<{ table: string; op: string }> = [];
    const client = createMockSupabase((ctx) => {
      ops.push({ table: ctx.table, op: ctx.op });
      if (ctx.table === "payments" && ctx.op === "select") {
        return {
          data: {
            id: VALID_PAYMENT_UUID,
            transaction_id: "TXN-PAID-1",
            user_name: "Sakib Ahmed",
            student_id: "211-15-4424",
            user_id: VALID_PROFILE_UUID,
            department_name: "CSE",
            semester_name: "5th Semester",
            invoice_id: VALID_INVOICE_UUID,
            type: "student_fee",
            amount: 45000,
            payment_method: "bKash",
            status: "Paid",
            receipt_number: "REC-261128-100001",
            created_at: "2026-11-28T00:00:00Z",
          },
          error: null,
        };
      }
      if (ctx.table === "student_invoices" && ctx.op === "select") {
        return {
          data: {
            id: VALID_INVOICE_UUID,
            invoice_no: "INV-2026-001",
            student_profile_id: VALID_PROFILE_UUID,
            student_id: "211-15-4424",
            student_name: "Sakib Ahmed",
            department_name: "CSE",
            semester_name: "5th Semester",
            total_amount: 45000,
            paid_amount: 45000,
            due_amount: 0,
            status: "Paid",
          },
          error: null,
        };
      }
      return { data: null, error: null };
    });

    mockedGetServerClient.mockReturnValue(
      client as unknown as ReturnType<typeof getSupabaseServerClient>
    );

    const res = await settleVerifiedStudentPayment({
      transactionId: "TXN-PAID-1",
      gateway: "bKash",
      amount: 45000,
    });

    expect(res.alreadySettled).toBe(true);
    expect(res.financialHoldCleared).toBe(false);
    expect(res.transaction.id).toBe(VALID_PAYMENT_UUID);
    expect(res.invoice?.invoice_no).toBe("INV-2026-001");
    expect(ops.every((o) => o.op === "select")).toBe(true);
  });

  it("upserts invoice, inserts Paid payment, marks invoice Paid, and clears financial hold when dues reach 0", async () => {
    const mutations: Array<{ table: string; op: string; payload?: Record<string, unknown> }> = [];
    const client = createMockSupabase((ctx) => {
      if (ctx.op !== "select") {
        mutations.push({ table: ctx.table, op: ctx.op, payload: ctx.payload });
      }

      if (ctx.table === "payments" && ctx.op === "select") {
        const hasStatusIn = ctx.filters.some((f) => f.fn === "in" && f.col === "status");
        if (hasStatusIn) {
          // Pending lookup or Step 7 open payments check -> none
          return { data: ctx.filters.some((f) => f.col === "user_id") ? [] : null, error: null };
        }
        return { data: null, error: null };
      }

      if (ctx.table === "profiles" && ctx.op === "select") {
        return {
          data: {
            id: VALID_PROFILE_UUID,
            full_name: "Sakib Ahmed",
            student_id: "211-15-4424",
            department_id: "44444444-4444-4444-8444-444444444444",
            semester_id: "55555555-5555-4555-8555-555555555555",
            departments: { name: "Computer Science & Engineering" },
            semesters: { name: "5th Semester" },
          },
          error: null,
        };
      }

      if (ctx.table === "student_invoices" && ctx.op === "select") {
        const isGtDue = ctx.filters.some((f) => f.fn === "gt" && f.col === "due_amount");
        return { data: isGtDue ? [] : null, error: null };
      }

      if (ctx.table === "student_invoices" && ctx.op === "upsert") {
        return {
          data: {
            id: VALID_INVOICE_UUID,
            ...ctx.payload,
          },
          error: null,
        };
      }

      if (ctx.table === "payments" && ctx.op === "insert") {
        return {
          data: {
            id: VALID_PAYMENT_UUID,
            ...ctx.payload,
            created_at: "2026-11-28T05:00:00Z",
          },
          error: null,
        };
      }

      if (ctx.table === "student_invoices" && ctx.op === "update") {
        return {
          data: {
            id: VALID_INVOICE_UUID,
            invoice_no: "INV-FALL-2026",
            student_profile_id: VALID_PROFILE_UUID,
            student_id: "211-15-4424",
            student_name: "Sakib Ahmed",
            department_name: "Computer Science & Engineering",
            semester_name: "5th Semester",
            total_amount: 15000,
            ...ctx.payload,
          },
          error: null,
        };
      }

      if (ctx.table === "profiles" && ctx.op === "update") {
        return { data: [{ id: VALID_PROFILE_UUID }], error: null };
      }

      return { data: null, error: null };
    });

    mockedGetServerClient.mockReturnValue(
      client as unknown as ReturnType<typeof getSupabaseServerClient>
    );

    const res = await settleVerifiedStudentPayment({
      transactionId: "BKASH-998877",
      gateway: "bKash",
      amount: 15000,
      invoiceNo: "INV-FALL-2026",
      studentProfileId: VALID_PROFILE_UUID,
      invoicePayload: {
        invoiceNo: "INV-FALL-2026",
        totalAmount: 15000,
      },
    });

    expect(res.alreadySettled).toBe(false);
    expect(res.transaction.transaction_id).toBe("BKASH-998877");
    expect(res.transaction.status).toBe("Paid");
    expect(res.invoice?.status).toBe("Paid");
    expect(res.invoice?.due_amount).toBe(0);
    expect(res.financialHoldCleared).toBe(true);

    const profileHoldUpdate = mutations.find(
      (m) => m.table === "profiles" && m.op === "update"
    );
    expect(profileHoldUpdate?.payload).toEqual({
      financial_hold: false,
      hold_reason: null,
    });
  });

  it("updates existing Pending payment on full match and keeps financialHoldCleared=false when open dues remain", async () => {
    const paymentUpdates: Array<Record<string, unknown>> = [];
    let profileHoldUpdated = false;

    const client = createMockSupabase((ctx) => {
      if (ctx.table === "payments" && ctx.op === "select") {
        const isPendingLookup = ctx.filters.some(
          (f) => f.col === "id" && f.val === VALID_PAYMENT_UUID
        );
        if (isPendingLookup) {
          return {
            data: {
              id: VALID_PAYMENT_UUID,
              user_id: VALID_PROFILE_UUID,
              student_id: "211-15-4424",
              user_name: "Sakib Ahmed",
              department_name: "CSE",
              semester_name: "5th Semester",
              invoice_id: VALID_INVOICE_UUID,
              amount: 10000,
              status: "Pending",
              receipt_number: "INV-2026-002",
            },
            error: null,
          };
        }
        const isOpenPaymentsQuery = ctx.filters.some((f) => f.col === "user_id");
        if (isOpenPaymentsQuery) {
          return { data: [], error: null };
        }
        return { data: null, error: null };
      }

      if (ctx.table === "profiles" && ctx.op === "select") {
        return {
          data: {
            id: VALID_PROFILE_UUID,
            full_name: "Sakib Ahmed",
            student_id: "211-15-4424",
          },
          error: null,
        };
      }

      if (ctx.table === "student_invoices" && ctx.op === "select") {
        const isOpenInvoicesQuery = ctx.filters.some(
          (f) => f.fn === "gt" && f.col === "due_amount"
        );
        if (isOpenInvoicesQuery) {
          // Another unpaid invoice keeps financial hold active
          return { data: [{ id: "99999999-9999-4999-8999-999999999999", due_amount: 5000 }], error: null };
        }
        return {
          data: {
            id: VALID_INVOICE_UUID,
            invoice_no: "INV-2026-002",
            student_profile_id: VALID_PROFILE_UUID,
            student_id: "211-15-4424",
            student_name: "Sakib Ahmed",
            total_amount: 10000,
            paid_amount: 0,
            due_amount: 10000,
            status: "Pending",
          },
          error: null,
        };
      }

      if (ctx.table === "payments" && ctx.op === "update" && ctx.payload) {
        paymentUpdates.push(ctx.payload);
        return {
          data: {
            id: VALID_PAYMENT_UUID,
            user_id: VALID_PROFILE_UUID,
            student_id: "211-15-4424",
            user_name: "Sakib Ahmed",
            department_name: "CSE",
            semester_name: "5th Semester",
            invoice_id: VALID_INVOICE_UUID,
            amount: 10000,
            receipt_number: "INV-2026-002",
            ...ctx.payload,
          },
          error: null,
        };
      }

      if (ctx.table === "student_invoices" && ctx.op === "update" && ctx.payload) {
        return {
          data: {
            id: VALID_INVOICE_UUID,
            invoice_no: "INV-2026-002",
            student_profile_id: VALID_PROFILE_UUID,
            student_id: "211-15-4424",
            student_name: "Sakib Ahmed",
            total_amount: 10000,
            ...ctx.payload,
          },
          error: null,
        };
      }

      if (ctx.table === "profiles" && ctx.op === "update") {
        profileHoldUpdated = true;
      }

      return { data: null, error: null };
    });

    mockedGetServerClient.mockReturnValue(
      client as unknown as ReturnType<typeof getSupabaseServerClient>
    );

    const res = await settleVerifiedStudentPayment({
      transactionId: "BKASH-FULL-PENDING",
      gateway: "bKash",
      amount: 10000,
      existingPaymentId: VALID_PAYMENT_UUID,
    });

    expect(res.alreadySettled).toBe(false);
    expect(res.financialHoldCleared).toBe(false);
    expect(profileHoldUpdated).toBe(false);
    expect(paymentUpdates[0]).toMatchObject({
      status: "Paid",
      payment_method: "bKash",
      transaction_id: "BKASH-FULL-PENDING",
    });
  });

  it("handles partial payment, 23505 receipt collision retry, and SSLCommerz -> Card fallback", async () => {
    let insertAttempt = 0;
    let pendingAmountAfterDecrement: number | undefined;
    let finalInvoiceUpdate: Record<string, unknown> | undefined;

    const client = createMockSupabase((ctx) => {
      if (ctx.table === "payments" && ctx.op === "select") {
        const isByReceipt = ctx.filters.some((f) => f.col === "receipt_number");
        if (isByReceipt) {
          return {
            data: {
              id: VALID_PAYMENT_UUID,
              user_id: VALID_PROFILE_UUID,
              student_id: "211-15-4424",
              user_name: "Sakib Ahmed",
              department_name: "CSE",
              semester_name: "5th Semester",
              invoice_id: VALID_INVOICE_UUID,
              amount: 12000,
              status: "Pending",
              receipt_number: "INV-PARTIAL-1",
            },
            error: null,
          };
        }
        const isOpenPayments = ctx.filters.some((f) => f.col === "user_id");
        if (isOpenPayments) {
          return {
            data: [{ id: VALID_PAYMENT_UUID, amount: 7000 }],
            error: null,
          };
        }
        return { data: null, error: null };
      }

      if (ctx.table === "profiles" && ctx.op === "select") {
        return {
          data: {
            id: VALID_PROFILE_UUID,
            full_name: "Sakib Ahmed",
            student_id: "211-15-4424",
          },
          error: null,
        };
      }

      if (ctx.table === "student_invoices" && ctx.op === "select") {
        const isGtDue = ctx.filters.some((f) => f.fn === "gt");
        if (isGtDue) {
          return { data: [{ id: VALID_INVOICE_UUID, due_amount: 7000 }], error: null };
        }
        return {
          data: {
            id: VALID_INVOICE_UUID,
            invoice_no: "INV-PARTIAL-1",
            student_profile_id: VALID_PROFILE_UUID,
            student_id: "211-15-4424",
            student_name: "Sakib Ahmed",
            total_amount: 12000,
            paid_amount: 0,
            due_amount: 12000,
            status: "Pending",
          },
          error: null,
        };
      }

      if (ctx.table === "payments" && ctx.op === "update" && ctx.payload) {
        if ("amount" in ctx.payload) {
          pendingAmountAfterDecrement = Number(ctx.payload.amount);
        }
        return { data: null, error: null };
      }

      if (ctx.table === "payments" && ctx.op === "insert" && ctx.payload) {
        insertAttempt += 1;
        if (insertAttempt === 1) {
          return {
            data: null,
            error: { code: "23505", message: "duplicate receipt_number" },
          };
        }
        if (insertAttempt === 2 && ctx.payload.payment_method === "SSLCommerz") {
          return {
            data: null,
            error: { code: "23514", message: "check constraint payments_payment_method_check" },
          };
        }
        return {
          data: {
            id: "66666666-6666-4666-8666-666666666666",
            ...ctx.payload,
            created_at: "2026-11-28T05:10:00Z",
          },
          error: null,
        };
      }

      if (ctx.table === "student_invoices" && ctx.op === "update" && ctx.payload) {
        finalInvoiceUpdate = ctx.payload;
        return {
          data: {
            id: VALID_INVOICE_UUID,
            invoice_no: "INV-PARTIAL-1",
            student_profile_id: VALID_PROFILE_UUID,
            student_id: "211-15-4424",
            student_name: "Sakib Ahmed",
            total_amount: 12000,
            ...ctx.payload,
          },
          error: null,
        };
      }

      return { data: null, error: null };
    });

    mockedGetServerClient.mockReturnValue(
      client as unknown as ReturnType<typeof getSupabaseServerClient>
    );

    const res = await settleVerifiedStudentPayment({
      transactionId: "SSL-PARTIAL-5000",
      gateway: "SSLCommerz",
      amount: 5000,
      invoiceNo: "INV-PARTIAL-1",
    });

    expect(insertAttempt).toBe(3);
    expect(pendingAmountAfterDecrement).toBe(7000);
    expect(res.transaction.payment_method).toBe("Card");
    expect(res.transaction.amount).toBe(5000);
    expect(finalInvoiceUpdate).toMatchObject({
      paid_amount: 5000,
      due_amount: 7000,
      status: "Pending",
    });
    expect(res.invoice?.status).toBe("Pending");
    expect(res.invoice?.due_amount).toBe(7000);
    expect(res.financialHoldCleared).toBe(false);
  });
});
