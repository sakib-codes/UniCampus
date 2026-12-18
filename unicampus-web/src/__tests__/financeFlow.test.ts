import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const {
  mockIsLive,
  mockGetTransactions,
  mockCreateTransaction,
  mockUpdateTransaction,
  mockGetProfiles,
  mockToggleStudentHold,
  mockLogAction,
  mockHydrateAdmin,
  mockFetchStudentInvoices,
  mockUpsertStudentInvoice,
} = vi.hoisted(() => ({
  mockIsLive: vi.fn(() => false),
  mockGetTransactions: vi.fn(() => [] as Record<string, unknown>[]),
  mockCreateTransaction: vi.fn((payload: Record<string, unknown>) => ({
    id: "txn-generated-1",
    created_at: new Date().toISOString(),
    ...payload,
  })),
  mockUpdateTransaction: vi.fn(),
  mockGetProfiles: vi.fn(() => [] as Record<string, unknown>[]),
  mockToggleStudentHold: vi.fn(),
  mockLogAction: vi.fn(),
  mockHydrateAdmin: vi.fn(async () => {}),
  mockFetchStudentInvoices: vi.fn(async () => []),
  mockUpsertStudentInvoice: vi.fn(async () => null as Record<string, unknown> | null),
}));

vi.mock("@/lib/supabase/syncBridge", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/lib/supabase/syncBridge")>();
  return {
    ...actual,
    supabaseSyncBridge: {
      ...actual.supabaseSyncBridge,
      isLive: mockIsLive,
    },
  };
});

vi.mock("@/lib/services/adminService", () => ({
  adminService: {
    getTransactions: mockGetTransactions,
    createTransaction: mockCreateTransaction,
    updateTransaction: mockUpdateTransaction,
    getProfiles: mockGetProfiles,
    toggleStudentHold: mockToggleStudentHold,
    logAction: mockLogAction,
    hydrateFromSupabase: mockHydrateAdmin,
  },
}));

vi.mock("@/lib/supabase/invoiceSync", () => ({
  fetchStudentInvoices: mockFetchStudentInvoices,
  upsertStudentInvoice: mockUpsertStudentInvoice,
}));

import {
  INITIAL_SEMESTER_INVOICES,
  studentPaymentService,
} from "@/lib/services/studentPaymentService";
import {
  buildMonthlyBatchRecords,
  buildMonthlyFeeOptions,
  buildPayrollMonthCycles,
  executeLiveMonthlyBatch,
} from "@/lib/financeUtils";
import { isUuid } from "@/lib/supabase/syncBridge";
import type { Department, Profile, SemesterInvoice } from "@/types/admin";

function installBrowserStubs() {
  const store = new Map<string, string>();
  const localStorageStub = {
    getItem: (k: string) => store.get(k) ?? null,
    setItem: (k: string, v: string) => {
      store.set(k, v);
    },
    removeItem: (k: string) => {
      store.delete(k);
    },
    clear: () => {
      store.clear();
    },
  };
  const windowStub = {
    localStorage: localStorageStub,
    dispatchEvent: vi.fn(),
  };
  vi.stubGlobal("localStorage", localStorageStub);
  vi.stubGlobal("window", windowStub);
  vi.stubGlobal("Event", class {
    type: string;
    constructor(type: string) {
      this.type = type;
    }
  });
  return store;
}

describe("studentPaymentService F3 null-safety & empty-state resilience", () => {
  beforeEach(() => {
    installBrowserStubs();
    mockIsLive.mockReturnValue(false);
    mockGetTransactions.mockReturnValue([]);
    mockGetProfiles.mockReturnValue([]);
    mockUpsertStudentInvoice.mockResolvedValue(null);
    vi.clearAllMocks();
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it("returns null (never undefined) from getCurrentSemesterInvoice when invoices are empty", () => {
    expect(INITIAL_SEMESTER_INVOICES).toEqual([]);
    expect(studentPaymentService.getCurrentSemesterInvoice()).toBeNull();
  });

  it("returns null cleanly in recordGatewayPayment when no invoice exists and no payer is given", () => {
    const result = studentPaymentService.recordGatewayPayment({
      invoiceId: "missing-invoice",
      amount: 5000,
      gateway: "moneybag",
    });
    expect(result).toBeNull();
    expect(mockCreateTransaction).not.toHaveBeenCalled();
  });

  it("synthesizes a non-UUID default invoice when payer is provided to recordGatewayPayment", () => {
    const result = studentPaymentService.recordGatewayPayment({
      invoiceId: "inv-live-new",
      amount: 10000,
      gateway: "moneybag",
      payer: {
        id: "11111111-1111-4111-8111-111111111111",
        studentId: "26-CSE-0001",
        name: "Nadia Karim",
        departmentName: "Computer Science & Engineering",
        departmentId: "22222222-2222-4222-8222-222222222222",
        semesterName: "2nd Semester",
      },
    });

    expect(result).not.toBeNull();
    expect(isUuid(result!.invoice.id)).toBe(false);
    expect(result!.invoice.id.startsWith("inv-live-")).toBe(true);
    expect(result!.invoice.paid_amount).toBe(10000);
    expect(result!.transaction.student_id).toBe("26-CSE-0001");
    expect(result!.transaction.payment_method).toBe("Moneybag");
    expect(mockLogAction).toHaveBeenCalledWith(
      expect.objectContaining({
        department_id: "22222222-2222-4222-8222-222222222222",
      })
    );
  });

  it("returns null cleanly from issueCustomFee and applyTuitionWaiver for empty/unknown students", () => {
    expect(
      studentPaymentService.issueCustomFee("", "Library Fine", "Late Fine", 500)
    ).toBeNull();
    expect(
      studentPaymentService.issueCustomFee("26-CSE-9999", "Library Fine", "Late Fine", 500)
    ).toBeNull();
    expect(
      studentPaymentService.issueCustomFee("26-CSE-0001", "Zero Fee", "Tuition", 0)
    ).toBeNull();
    expect(
      studentPaymentService.applyTuitionWaiver("", 2000, "Merit")
    ).toBeNull();
    expect(
      studentPaymentService.applyTuitionWaiver("26-CSE-9999", 2000, "Merit")
    ).toBeNull();
  });

  it("does not apply fees or waivers to another student's cached invoice when target student is unknown", () => {
    studentPaymentService.recordGatewayPayment({
      invoiceId: "inv-live-other",
      amount: 1000,
      gateway: "moneybag",
      payer: {
        id: "11111111-1111-4111-8111-111111111111",
        studentId: "26-CSE-0001",
        name: "Nadia Karim",
        departmentName: "CSE",
      },
    });
    expect(
      studentPaymentService.issueCustomFee("26-CSE-9999", "Lab Fee", "Lab", 500)
    ).toBeNull();
    expect(
      studentPaymentService.applyTuitionWaiver("26-CSE-9999", 500, "Merit")
    ).toBeNull();
  });

  it("does NOT call createTransaction in Live Mode when upsertStudentInvoice returns null", async () => {
    mockIsLive.mockReturnValue(true);
    mockGetProfiles.mockReturnValue([
      {
        id: "11111111-1111-4111-8111-111111111111",
        student_id: "26-CSE-0042",
        full_name: "Arif Hasan",
        email: "arif@unicampus.edu",
        role: "student",
        department_id: "22222222-2222-4222-8222-222222222222",
        department_name: "CSE",
        semester_name: "1st Semester",
      },
    ]);
    mockUpsertStudentInvoice.mockResolvedValueOnce(null);

    const updated = studentPaymentService.issueCustomFee(
      "26-CSE-0042",
      "Lab Breakage",
      "Lab",
      1200
    );
    expect(updated).not.toBeNull();

    // Flush microtask queue for `.then((savedInv) => ...)`
    await Promise.resolve();
    await Promise.resolve();

    expect(mockUpsertStudentInvoice).toHaveBeenCalledTimes(1);
    expect(mockCreateTransaction).not.toHaveBeenCalled();
  });

  it("calls createTransaction with persisted invoice_id in Live Mode when upsertStudentInvoice succeeds", async () => {
    mockIsLive.mockReturnValue(true);
    mockGetProfiles.mockReturnValue([
      {
        id: "11111111-1111-4111-8111-111111111111",
        student_id: "26-CSE-0042",
        full_name: "Arif Hasan",
        email: "arif@unicampus.edu",
        role: "student",
        department_id: "22222222-2222-4222-8222-222222222222",
        department_name: "CSE",
        semester_name: "1st Semester",
      },
    ]);
    const persistedUuid = "33333333-3333-4333-8333-333333333333";
    mockUpsertStudentInvoice.mockResolvedValueOnce({
      id: persistedUuid,
      invoice_no: "INV-2027-0042",
      student_id: "26-CSE-0042",
      student_name: "Arif Hasan",
      department_name: "CSE",
      semester_name: "1st Semester",
      term_label: "1st Semester",
      due_date: "2027-01-30",
      line_items: [],
      total_amount: 49200,
      paid_amount: 0,
      due_amount: 49200,
      status: "Pending",
      last_paid_at: null,
    });

    studentPaymentService.issueCustomFee("26-CSE-0042", "Lab Breakage", "Lab", 1200);
    await Promise.resolve();
    await Promise.resolve();

    expect(mockCreateTransaction).toHaveBeenCalledTimes(1);
    expect(mockCreateTransaction).toHaveBeenCalledWith(
      expect.objectContaining({
        invoice_id: persistedUuid,
        amount: 1200,
      })
    );
  });

  it("returns [] from getStudentTransactions when student context is empty in Demo & Live modes", () => {
    mockGetTransactions.mockReturnValue([
      {
        id: "txn-blank",
        transaction_id: "TXN-1",
        receipt_number: "REC-1",
        user_name: "",
        student_id: "",
        user_id: "",
        department_name: "CSE",
        semester_name: "1st Semester",
        type: "student_fee",
        amount: 5000,
        payment_method: "bKash",
        status: "Paid",
        created_at: "2027-01-01T00:00:00Z",
      },
      {
        id: "txn-valid",
        transaction_id: "TXN-2",
        receipt_number: "REC-2",
        user_name: "Nadia Karim",
        student_id: "26-CSE-0001",
        user_id: "11111111-1111-4111-8111-111111111111",
        department_name: "CSE",
        semester_name: "1st Semester",
        type: "student_fee",
        amount: 7000,
        payment_method: "bKash",
        status: "Paid",
        created_at: "2027-01-02T00:00:00Z",
      },
    ]);

    mockIsLive.mockReturnValue(false);
    expect(studentPaymentService.getStudentTransactions()).toEqual([]);
    expect(studentPaymentService.getStudentTransactions({ id: "", studentId: "", name: "" })).toEqual([]);
    expect(studentPaymentService.getStudentTransactions({ studentId: "26-CSE-0001" })).toHaveLength(1);

    mockIsLive.mockReturnValue(true);
    expect(studentPaymentService.getStudentTransactions()).toEqual([]);
    expect(studentPaymentService.getStudentTransactions({ name: "nadia karim" })).toHaveLength(1);
  });
});

describe("Admin Finance dynamic cycle & batch billing helpers", () => {
  it("generates dynamic 12-month fee options for any target year without 2026", () => {
    const options = buildMonthlyFeeOptions(new Date("2027-03-15T00:00:00Z"));
    expect(options).toHaveLength(12);
    expect(options[0]).toBe("January 2027");
    expect(options).toContain("March 2027");
    expect(options[11]).toBe("December 2027");
    expect(options.every((m) => !m.includes("2026"))).toBe(true);
  });

  it("generates rolling 6-month payroll cycles merged with existing wage months", () => {
    const cycles = buildPayrollMonthCycles(
      [{ month: "June 2026" }, { month: "February 2027" }],
      new Date("2027-02-10T00:00:00Z")
    );
    expect(cycles).toContain("February 2027");
    expect(cycles).toContain("March 2027");
    expect(cycles).toContain("October 2026");
    expect(cycles).toContain("June 2026");
    // Deduplicated
    expect(cycles.filter((c) => c === "February 2027")).toHaveLength(1);
  });

  it("skips students missing student_id (never STU-0001), assigns UUID v4 ids, and applies waivers", () => {
    const dept: Department = {
      id: "44444444-4444-4444-8444-444444444444",
      name: "Computer Science & Engineering",
      code: "CSE",
      head_teacher_id: null,
    };
    const students: Profile[] = [
      {
        id: "11111111-1111-4111-8111-111111111111",
        full_name: "No ID Student",
        email: "noid@unicampus.edu",
        role: "student",
        department_id: dept.id,
        semester_id: null,
        semester_name: "1st Semester",
        teacher_code: null,
        student_id: null,
        avatar_url: "",
        is_approved: true,
        created_at: "2027-01-01T00:00:00Z",
      },
      {
        id: "22222222-2222-4222-8222-222222222222",
        full_name: "Waiver Student",
        email: "waiver@unicampus.edu",
        role: "student",
        department_id: dept.id,
        semester_id: null,
        semester_name: "2nd Semester",
        waiver_type: "half_free",
        waiver_percent: 50,
        teacher_code: null,
        student_id: "26-CSE-0102",
        avatar_url: "",
        is_approved: true,
        created_at: "2027-01-01T00:00:00Z",
      },
    ];

    const result = buildMonthlyBatchRecords({
      students,
      activeDept: dept,
      billingMonth: "March 2027",
      baseAmt: 4000,
      addonAmt: 500,
      fineAmt: 0,
      stamp: "20270301",
      batchToken: "ABCD123",
      dueDateStr: "2027-03-15",
    });

    expect(result.skippedMissingId).toEqual([
      { profileId: "11111111-1111-4111-8111-111111111111", fullName: "No ID Student" },
    ]);
    expect(result.records).toHaveLength(1);
    const rec = result.records[0];
    expect(rec.monthlyInvoice.student_id).toBe("26-CSE-0102");
    expect(isUuid(rec.monthlyInvoice.id)).toBe(true);
    // 50% of 4000 = 2000 + 500 addon = 2500
    expect(rec.monthlyInvoice.total_amount).toBe(2500);
    expect(rec.txnPayload.amount).toBe(2500);
  });

  it("executeLiveMonthlyBatch skips createTransaction when upsertInvoice resolves null", async () => {
    const dept: Department = {
      id: "44444444-4444-4444-8444-444444444444",
      name: "CSE",
      code: "CSE",
      head_teacher_id: null,
    };
    const students: Profile[] = [
      {
        id: "22222222-2222-4222-8222-222222222222",
        full_name: "Student A",
        email: "a@unicampus.edu",
        role: "student",
        department_id: dept.id,
        semester_id: null,
        semester_name: "1st Semester",
        teacher_code: null,
        student_id: "26-CSE-0101",
        avatar_url: "",
        is_approved: true,
        created_at: "2027-01-01T00:00:00Z",
      },
      {
        id: "33333333-3333-4333-8333-333333333333",
        full_name: "Student B",
        email: "b@unicampus.edu",
        role: "student",
        department_id: dept.id,
        semester_id: null,
        semester_name: "1st Semester",
        teacher_code: null,
        student_id: "26-CSE-0102",
        avatar_url: "",
        is_approved: true,
        created_at: "2027-01-01T00:00:00Z",
      },
    ];

    const { records } = buildMonthlyBatchRecords({
      students,
      activeDept: dept,
      billingMonth: "March 2027",
      baseAmt: 3000,
      addonAmt: 0,
      fineAmt: 0,
      stamp: "20270301",
      batchToken: "XYZ123",
      dueDateStr: "2027-03-15",
    });

    const upsertInvoice = vi
      .fn<
        (inv: SemesterInvoice) => Promise<SemesterInvoice | null>
      >()
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({
        ...records[1].monthlyInvoice,
        id: "55555555-5555-4555-8555-555555555555",
      });
    const createTransaction = vi.fn();

    const summary = await executeLiveMonthlyBatch(records, {
      upsertInvoice,
      createTransaction,
    });

    expect(summary).toEqual({ succeededCount: 1, failedCount: 1 });
    expect(createTransaction).toHaveBeenCalledTimes(1);
    expect(createTransaction).toHaveBeenCalledWith(
      expect.objectContaining({
        student_id: "26-CSE-0102",
        invoice_id: "55555555-5555-4555-8555-555555555555",
      })
    );
  });

  it("builds Bangladesh School/College monthly batch fees for Class 5 & HSC 1st Year with stipend waivers", () => {
    const primaryDept: Department = {
      id: "dept-pri",
      name: "Primary Wing",
      code: "PRI",
      head_teacher_id: null,
    };
    const hscDept: Department = {
      id: "dept-hsc",
      name: "HSC Science",
      code: "HSC-SCI",
      head_teacher_id: null,
    };

    const class5Student: Profile = {
      id: "stu-c5",
      full_name: "Rafiq Hasan",
      email: "rafiq@school.edu.bd",
      role: "student",
      department_id: "dept-pri",
      semester_id: null,
      semester_name: "Class 5",
      teacher_code: null,
      student_id: "2026-PRI-005",
      avatar_url: "",
      is_approved: true,
      waiver_percent: 100, // Full government stipend
      created_at: "2026-01-01T00:00:00Z",
    };

    const hscStudent: Profile = {
      id: "stu-hsc1",
      full_name: "Sumaiya Akter",
      email: "sumaiya@college.edu.bd",
      role: "student",
      department_id: "dept-hsc",
      semester_id: null,
      semester_name: "HSC 1st Year",
      teacher_code: null,
      student_id: "2026-HSC-011",
      avatar_url: "",
      is_approved: true,
      waiver_percent: 25,
      created_at: "2026-01-01T00:00:00Z",
    };

    const priBatch = buildMonthlyBatchRecords({
      students: [class5Student],
      activeDept: primaryDept,
      billingMonth: "February 2026",
      baseAmt: 1200,
      addonAmt: 100,
      fineAmt: 0,
      stamp: "20260201",
      batchToken: "PRI01",
      dueDateStr: "2026-02-10",
      defaultTermLabel: "Class 5",
    });
    expect(priBatch.records[0].monthlyInvoice.semester_name).toBe("Class 5");
    expect(priBatch.records[0].monthlyInvoice.total_amount).toBe(100);
    expect(priBatch.records[0].txnPayload.status).toBe("Pending");

    const hscBatch = buildMonthlyBatchRecords({
      students: [hscStudent],
      activeDept: hscDept,
      billingMonth: "February 2026",
      baseAmt: 2000,
      addonAmt: 200,
      fineAmt: 0,
      stamp: "20260201",
      batchToken: "HSC01",
      dueDateStr: "2026-02-10",
      defaultTermLabel: "HSC 1st Year",
    });
    expect(hscBatch.records[0].monthlyInvoice.semester_name).toBe("HSC 1st Year");
    // 75% of 2000 = 1500 + 200 = 1700
    expect(hscBatch.records[0].monthlyInvoice.total_amount).toBe(1700);
    expect(hscBatch.records[0].txnPayload.status).toBe("Pending");
  });
});
