import type { Page, Route } from "@playwright/test";
import type { AbsentAlertRecord, Notice, Profile } from "../../src/types/admin";

// ============================================================================
// Shared Types (Pure API Contract Mirrors — Zero Runtime Src Coupling)
// ============================================================================

export interface CapturedApiRequest<TBody = Record<string, unknown>> {
  url: string;
  method: string;
  headers: Record<string, string>;
  body: TBody;
}

export interface MockJsonReply<TData = Record<string, unknown>> {
  status?: number;
  body: TData;
  headers?: Record<string, string>;
}

export type MockResponder<TReq, TRes> =
  | MockJsonReply<TRes>
  | ((req: CapturedApiRequest<TReq>) => MockJsonReply<TRes> | Promise<MockJsonReply<TRes>>);

// ----------------------------------------------------------------------------
// Guardian API Contracts (/api/guardian/lookup, /api/guardian/ack-alert)
// ----------------------------------------------------------------------------

export interface GuardianLookupRequest {
  phone?: string;
}

export interface GuardianChildSummaryPayload {
  id: string;
  full_name: string;
  role: "student";
  student_id: string | null;
  department_id: string | null;
  department_name: string | null;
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
}

export interface GuardianAttendanceStatsPayload {
  totalClasses: number;
  presentCount: number;
  lateCount: number;
  absentCount: number;
  excusedCount: number;
  attendancePct: number | null;
  recentRecords: Array<{
    id: string;
    course_code: string;
    course_title: string;
    date_str: string;
    status: string;
    check_in_time: string | null;
  }>;
}

export interface GuardianPublishedGradePayload {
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

export interface GuardianFeeSummaryPayload {
  totalPendingDues: number;
  totalPaidAmount: number;
  invoices: Array<{
    id: string;
    invoice_no: string;
    term_label: string;
    due_date: string;
    total_amount: number;
    paid_amount: number;
    due_amount: number;
    status: string;
  }>;
  payments: Array<{
    id: string;
    transaction_id: string;
    semester_name: string;
    amount: number;
    payment_method: string;
    status: string;
    created_at: string;
  }>;
}

export interface GuardianLookupSuccessResponse {
  children: GuardianChildSummaryPayload[];
  absentAlerts: AbsentAlertRecord[];
  gradesByChild: Record<string, GuardianPublishedGradePayload[]>;
  attendanceByChild: Record<string, GuardianAttendanceStatsPayload>;
  feesByChild: Record<string, GuardianFeeSummaryPayload>;
  notices: Array<
    Pick<
      Notice,
      | "id"
      | "title"
      | "body"
      | "category"
      | "target_role"
      | "department_name"
      | "pinned"
      | "created_at"
      | "author_name"
    >
  >;
}

export interface ApiErrorResponse {
  error: string;
}

export interface GuardianAckAlertRequest {
  alertId?: string;
  phone?: string;
}

export interface GuardianAckAlertSuccessResponse {
  ok: true;
  alertId: string;
}

// ----------------------------------------------------------------------------
// Admin Reset Password Contract (/api/admin/users/reset-password)
// ----------------------------------------------------------------------------

export interface AdminResetPasswordRequest {
  userId?: string;
  email?: string;
  tempPassword?: string;
}

export interface AdminResetPasswordSuccessResponse {
  ok: true;
}

// ----------------------------------------------------------------------------
// Registration API Contracts (/api/register/*)
// ----------------------------------------------------------------------------

export interface RegisterCompleteRequest {
  userId?: string;
  email?: string;
  deptCode?: string;
  payload?: Record<string, unknown>;
}

export interface RegisterCompleteSuccessResponse {
  ok: true;
  profile: Partial<Profile>;
}

export interface RegisterStatusRequest {
  email?: string;
  verifier?: string;
}

export interface RegisterStatusSuccessResponse {
  found: boolean;
  status?: "pending" | "active" | "rejected" | "suspended";
  role?: Profile["role"];
  departmentName?: string | null;
  rejectionReason?: string | null;
  reviewedAt?: string | null;
  reviewedBy?: string | null;
  needsVerification?: boolean;
  profile?: Partial<Profile>;
}

export interface RegisterResubmitRequest {
  email?: string;
  verifier?: string;
  deptCode?: string;
  payload?: Record<string, unknown>;
}

export interface RegisterResubmitSuccessResponse {
  ok: true;
  profile: Partial<Profile>;
}

// ----------------------------------------------------------------------------
// Payments API Contracts (/api/payments/*)
// ----------------------------------------------------------------------------

export interface BkashCreateRequest {
  invoiceId?: string;
  invoiceUuid?: string;
  existingPaymentId?: string;
  amount?: number;
  payerReference?: string;
  studentProfileId?: string;
  studentId?: string;
  semesterName?: string;
}

export interface BkashCreateSuccessResponse {
  gateway: "bkash";
  mode: "interactive_demo" | "live_sandbox";
  paymentID: string;
  paymentId?: string;
  bkashURL?: string;
  redirectUrl?: string;
  amount: number;
  invoiceId: string;
}

export interface BkashExecuteRequest {
  paymentID?: string;
  otp?: string;
  pin?: string;
  mode?: "interactive_demo" | "live_sandbox";
}

export interface BkashExecuteResponse {
  status: "Completed" | "Failed";
  trxID?: string;
  paymentID?: string;
  paidAt?: string;
  message?: string;
}

export interface SslCommerzInitRequest {
  amount?: number;
  invoiceId?: string;
  invoiceUuid?: string;
  existingPaymentId?: string;
  studentProfileId?: string;
  studentId?: string;
  semesterName?: string;
  studentName?: string;
  studentEmail?: string;
}

export interface SslCommerzInitSuccessResponse {
  gateway: "sslcommerz";
  mode: "interactive_demo" | "live_sandbox";
  tran_id: string;
  paymentId?: string;
  gatewayPageURL?: string;
  redirectUrl?: string;
  sessionkey?: string;
  amount: number;
  invoiceId: string;
}

export interface SandboxPaymentCompleteRequest {
  gateway?: "bKash" | "SSLCommerz" | string;
  amount?: number;
  studentProfileId?: string;
  invoiceUuid?: string;
  invoiceNo?: string;
  existingPaymentId?: string;
  trxId?: string;
  studentId?: string;
  studentName?: string;
  departmentName?: string;
  semesterName?: string;
}

export interface SandboxPaymentCompleteSuccessResponse {
  ok: true;
  alreadySettled: boolean;
  transaction?: Record<string, unknown> | null;
  invoice?: Record<string, unknown> | null;
  financialHoldCleared?: boolean;
}

// ============================================================================
// Internal Route Binding & Request Parsing Utilities
// ============================================================================

async function parseRouteRequest<TBody>(
  route: Route
): Promise<CapturedApiRequest<TBody>> {
  const req = route.request();
  const rawBody = req.postData() ?? "";
  let parsedBody: unknown = {};

  if (rawBody) {
    const contentType = req.headers()["content-type"] ?? "";
    if (contentType.includes("application/json")) {
      try {
        parsedBody = JSON.parse(rawBody);
      } catch {
        parsedBody = {};
      }
    } else {
      try {
        parsedBody = JSON.parse(rawBody);
      } catch {
        parsedBody = { raw: rawBody };
      }
    }
  }

  return {
    url: req.url(),
    method: req.method(),
    headers: req.headers(),
    body: parsedBody as TBody,
  };
}

async function installJsonMock<TReq, TRes>(
  page: Page,
  urlPattern: string,
  responder: MockResponder<TReq, TRes>
): Promise<Array<CapturedApiRequest<TReq>>> {
  const captured: Array<CapturedApiRequest<TReq>> = [];

  await page.route(urlPattern, async (route) => {
    const reqInfo = await parseRouteRequest<TReq>(route);
    captured.push(reqInfo);

    const reply =
      typeof responder === "function" ? await responder(reqInfo) : responder;

    await route.fulfill({
      status: reply.status ?? 200,
      contentType: "application/json",
      headers: reply.headers,
      body: JSON.stringify(reply.body),
    });
  });

  return captured;
}

// ============================================================================
// Public Playwright Mock Helpers
// ============================================================================

export function makeGuardianLookupResponse(
  overrides: Partial<GuardianLookupSuccessResponse> = {}
): GuardianLookupSuccessResponse {
  return {
    children: overrides.children ?? [],
    absentAlerts: overrides.absentAlerts ?? [],
    gradesByChild: overrides.gradesByChild ?? {},
    attendanceByChild: overrides.attendanceByChild ?? {},
    feesByChild: overrides.feesByChild ?? {},
    notices: overrides.notices ?? [],
  };
}

export async function mockGuardianLookup(
  page: Page,
  responder: MockResponder<
    GuardianLookupRequest,
    GuardianLookupSuccessResponse | ApiErrorResponse
  >
): Promise<Array<CapturedApiRequest<GuardianLookupRequest>>> {
  return installJsonMock(page, "**/api/guardian/lookup", responder);
}

export async function mockGuardianAckAlert(
  page: Page,
  responder: MockResponder<
    GuardianAckAlertRequest,
    GuardianAckAlertSuccessResponse | ApiErrorResponse
  >
): Promise<Array<CapturedApiRequest<GuardianAckAlertRequest>>> {
  return installJsonMock(page, "**/api/guardian/ack-alert", responder);
}

export async function mockAdminResetPassword(
  page: Page,
  responder: MockResponder<
    AdminResetPasswordRequest,
    AdminResetPasswordSuccessResponse | ApiErrorResponse
  >
): Promise<Array<CapturedApiRequest<AdminResetPasswordRequest>>> {
  return installJsonMock(page, "**/api/admin/users/reset-password", responder);
}

export interface RegistrationMockHandlers {
  complete?: MockResponder<
    RegisterCompleteRequest,
    RegisterCompleteSuccessResponse | ApiErrorResponse
  >;
  status?: MockResponder<
    RegisterStatusRequest,
    RegisterStatusSuccessResponse | ApiErrorResponse
  >;
  resubmit?: MockResponder<
    RegisterResubmitRequest,
    RegisterResubmitSuccessResponse | ApiErrorResponse
  >;
}

export interface RegistrationMockCaptures {
  complete: Array<CapturedApiRequest<RegisterCompleteRequest>>;
  status: Array<CapturedApiRequest<RegisterStatusRequest>>;
  resubmit: Array<CapturedApiRequest<RegisterResubmitRequest>>;
}

export async function mockRegistrationApis(
  page: Page,
  handlers: RegistrationMockHandlers
): Promise<RegistrationMockCaptures> {
  const captures: RegistrationMockCaptures = {
    complete: [],
    status: [],
    resubmit: [],
  };

  if (handlers.complete) {
    captures.complete = await installJsonMock(
      page,
      "**/api/register/complete",
      handlers.complete
    );
  }
  if (handlers.status) {
    captures.status = await installJsonMock(
      page,
      "**/api/register/status",
      handlers.status
    );
  }
  if (handlers.resubmit) {
    captures.resubmit = await installJsonMock(
      page,
      "**/api/register/resubmit",
      handlers.resubmit
    );
  }

  return captures;
}

export interface PaymentMockHandlers {
  bkashCreate?: MockResponder<
    BkashCreateRequest,
    BkashCreateSuccessResponse | ApiErrorResponse
  >;
  bkashExecute?: MockResponder<
    BkashExecuteRequest,
    BkashExecuteResponse | ApiErrorResponse
  >;
  sslcommerzInit?: MockResponder<
    SslCommerzInitRequest,
    SslCommerzInitSuccessResponse | ApiErrorResponse
  >;
  sandboxComplete?: MockResponder<
    SandboxPaymentCompleteRequest,
    SandboxPaymentCompleteSuccessResponse | ApiErrorResponse
  >;
}

export interface PaymentMockCaptures {
  bkashCreate: Array<CapturedApiRequest<BkashCreateRequest>>;
  bkashExecute: Array<CapturedApiRequest<BkashExecuteRequest>>;
  sslcommerzInit: Array<CapturedApiRequest<SslCommerzInitRequest>>;
  sandboxComplete: Array<CapturedApiRequest<SandboxPaymentCompleteRequest>>;
}

export async function mockPaymentApis(
  page: Page,
  handlers: PaymentMockHandlers
): Promise<PaymentMockCaptures> {
  const captures: PaymentMockCaptures = {
    bkashCreate: [],
    bkashExecute: [],
    sslcommerzInit: [],
    sandboxComplete: [],
  };

  if (handlers.bkashCreate) {
    captures.bkashCreate = await installJsonMock(
      page,
      "**/api/payments/bkash/create",
      handlers.bkashCreate
    );
  }
  if (handlers.bkashExecute) {
    captures.bkashExecute = await installJsonMock(
      page,
      "**/api/payments/bkash/execute",
      handlers.bkashExecute
    );
  }
  if (handlers.sslcommerzInit) {
    captures.sslcommerzInit = await installJsonMock(
      page,
      "**/api/payments/sslcommerz/init",
      handlers.sslcommerzInit
    );
  }
  if (handlers.sandboxComplete) {
    captures.sandboxComplete = await installJsonMock(
      page,
      "**/api/payments/sandbox/complete",
      handlers.sandboxComplete
    );
  }

  return captures;
}
