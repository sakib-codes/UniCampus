"use client";

import React, { useCallback, useEffect, useState } from "react";
import {
  Smartphone,
  ShieldCheck,
  Building,
  CheckCircle2,
  RefreshCw,
  Terminal,
  Activity,
  ArrowUpRight,
  Receipt,
  Play,
  Lock,
  AlertCircle,
} from "lucide-react";
import { Badge, Button, Select } from "@/components/ui";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { adminService } from "@/lib/services/adminService";
import { getSupabaseClient } from "@/lib/supabase/client";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { Department, OrdinalSemesterName, PaymentTransaction } from "@/types/admin";

interface GatewayStatusPayload {
  bkash: {
    configured: boolean;
    mode: "unconfigured" | "sandbox" | "live";
    maskedKey: string | null;
  };
  sslcommerz: {
    configured: boolean;
    mode: "unconfigured" | "sandbox" | "live";
    maskedStoreId: string | null;
  };
  sandboxAllowed: boolean;
  isLiveMode: boolean;
}

interface GatewayConfigPanelProps {
  departments: Department[];
  transactions: PaymentTransaction[];
  onViewReceipt: (t: PaymentTransaction) => void;
  onPaymentRecorded: (t: PaymentTransaction) => void;
  showToast: (msg: string) => void;
}

export function GatewayConfigPanel({
  departments,
  transactions,
  onViewReceipt,
  onPaymentRecorded,
  showToast,
}: GatewayConfigPanelProps) {
  const { isDemoMode } = useAdminAuth();
  const isLiveMode = !isDemoMode && supabaseSyncBridge.isLive();

  const [gatewayStatus, setGatewayStatus] = useState<GatewayStatusPayload | null>(null);
  const [statusLoading, setStatusLoading] = useState<boolean>(isLiveMode);
  const [statusError, setStatusError] = useState<string | null>(null);

  // Demo-only Test Checkout Form State
  const [selectedGateway, setSelectedGateway] = useState<"bKash" | "SSLCommerz">("bKash");
  const [testStudentName, setTestStudentName] = useState("");
  const [testStudentId, setTestStudentId] = useState("");
  const [testDept, setTestDept] = useState(departments[0]?.name || "");
  const [testSemester, setTestSemester] = useState<string>("");
  const [testAmount, setTestAmount] = useState<string>("15000");

  const effectiveTestDept = testDept || departments[0]?.name || "";
  const testTermOptions = adminService.getDepartmentTermLabels(effectiveTestDept);
  const effectiveTestSemester =
    testSemester && testTermOptions.includes(testSemester)
      ? testSemester
      : testTermOptions[0] || "1st Semester";
  const [isSimulating, setIsSimulating] = useState(false);
  const [simulationLog, setSimulationLog] = useState<{
    status: "idle" | "running" | "success";
    ipnPayload?: Record<string, unknown>;
    createdTxn?: PaymentTransaction;
  }>({ status: "idle" });

  const loadGatewayStatus = useCallback(async () => {
    if (!isLiveMode) return;
    setStatusLoading(true);
    setStatusError(null);
    try {
      const client = getSupabaseClient();
      const sessionRes = client ? await client.auth.getSession() : null;
      const accessToken = sessionRes?.data?.session?.access_token;

      const res = await fetch("/api/admin/finance/gateway-status", {
        method: "GET",
        credentials: "same-origin",
        cache: "no-store",
        headers: accessToken ? { Authorization: `Bearer ${accessToken}` } : undefined,
      });
      const json = (await res.json().catch(() => ({}))) as GatewayStatusPayload & {
        error?: string;
      };
      if (!res.ok) {
        setStatusError(json.error || `Gateway status check returned HTTP ${res.status}.`);
        setGatewayStatus(null);
      } else {
        setGatewayStatus(json);
      }
    } catch {
      setStatusError("Unable to reach /api/admin/finance/gateway-status.");
      setGatewayStatus(null);
    } finally {
      setStatusLoading(false);
    }
  }, [isLiveMode]);

  useEffect(() => {
    if (!isLiveMode) return;
    queueMicrotask(() => {
      void loadGatewayStatus();
    });
  }, [isLiveMode, loadGatewayStatus]);

  const handleRunSimulation = (e: React.FormEvent) => {
    e.preventDefault();
    if (isLiveMode) {
      showToast("Simulated IPN writes are disabled in Live Mode.");
      return;
    }

    setIsSimulating(true);
    setSimulationLog({ status: "running" });

    const amountNum = parseFloat(testAmount) || 15000;
    const dateTag = new Date().toISOString().slice(0, 10).replace(/-/g, "");
    const randomHex = Math.floor(1000 + Math.random() * 9000);
    const randomReceipt = Math.floor(100000 + Math.random() * 900000);

    const generatedTrxId = `TXN-${dateTag}-${randomHex}`;
    const generatedReceiptNo = `REC-${randomReceipt}`;

    setTimeout(() => {
      const newTxn = adminService.createTransaction({
        transaction_id: generatedTrxId,
        receipt_number: generatedReceiptNo,
        user_name: testStudentName.trim() || "Student",
        student_id: testStudentId.trim() || "N/A",
        user_id: `demo-payer-${Date.now()}`,
        department_name: effectiveTestDept,
        semester_name: effectiveTestSemester as OrdinalSemesterName,
        type: "student_fee",
        amount: amountNum,
        payment_method: selectedGateway,
        status: "Paid",
      });

      const mockIpn = {
        gateway: selectedGateway,
        mode: "demo_sandbox",
        httpStatus: 200,
        webhookUrl:
          selectedGateway === "bKash"
            ? "/api/payments/bkash/callback"
            : "/api/payments/sslcommerz/callback",
        ipnPayload:
          selectedGateway === "bKash"
            ? {
                statusCode: "0000",
                statusMessage: "Successful",
                paymentID: `BKASH-DEMO-${Math.floor(100000000 + Math.random() * 900000000)}`,
                trxID: generatedTrxId,
                amount: `${amountNum}.00`,
                currency: "BDT",
                intent: "sale",
                paymentExecuteTime: new Date().toISOString(),
                merchantInvoiceNumber: `INV-${randomReceipt}`,
              }
            : {
                status: "VALID",
                tran_id: generatedTrxId,
                val_id: `SSL-DEMO-${Math.floor(10000000 + Math.random() * 90000000)}`,
                amount: `${amountNum}.00`,
                card_type: "BKASH-BKash",
                store_id: "demo_store",
                bank_tran_id: `BAN-${randomHex}`,
                status_code: "200",
              },
      };

      setSimulationLog({
        status: "success",
        ipnPayload: mockIpn,
        createdTxn: newTxn,
      });
      setIsSimulating(false);
      onPaymentRecorded(newTxn);
      showToast(`Demo checkout simulated! Recorded local voucher for ${generatedTrxId}.`);
    }, 450);
  };

  const bkashCount = transactions.filter((t) => t.payment_method === "bKash").length;
  const sslCount = transactions.filter((t) => t.payment_method === "SSLCommerz").length;

  const renderGatewayBadge = (
    info?: { configured: boolean; mode: "unconfigured" | "sandbox" | "live" }
  ) => {
    if (!isLiveMode) {
      return <Badge variant="warning">Demo Mode</Badge>;
    }
    if (statusLoading) {
      return <Badge variant="neutral">Checking Env…</Badge>;
    }
    if (statusError || !info) {
      return <Badge variant="neutral">Status Unavailable</Badge>;
    }
    if (!info.configured) {
      return <Badge variant="neutral">Not Configured</Badge>;
    }
    return (
      <Badge variant={info.mode === "live" ? "success" : "brand"}>
        {info.mode === "live" ? "Live Active" : "Sandbox Configured"}
      </Badge>
    );
  };

  return (
    <div className="space-y-5">
      {isLiveMode && (
        <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-2xl bg-surface border border-line">
          <div className="text-xs text-fg-muted">
            {statusError ? (
              <span className="inline-flex items-center gap-1.5 text-danger font-medium">
                <AlertCircle className="w-3.5 h-3.5 shrink-0" />
                {statusError}
              </span>
            ) : (
              <span>
                Live environment status is read directly from server environment variables via{" "}
                <code className="font-mono text-fg">/api/admin/finance/gateway-status</code>.
                {gatewayStatus && (
                  <>
                    {" "}
                    Interactive sandbox fallback:{" "}
                    <span className="font-semibold text-fg">
                      {gatewayStatus.sandboxAllowed ? "Allowed" : "Restricted (Production)"}
                    </span>
                    .
                  </>
                )}
              </span>
            )}
          </div>
          <Button
            type="button"
            variant="secondary"
            size="sm"
            onClick={() => void loadGatewayStatus()}
            disabled={statusLoading}
            className="min-h-[44px]"
          >
            <RefreshCw className={`w-3.5 h-3.5 ${statusLoading ? "animate-spin" : ""}`} />
            Refresh Status
          </Button>
        </div>
      )}

      {/* Overview Cards Strip */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-3.5">
        {/* Card 1: bKash */}
        <div className="p-4 rounded-2xl bg-surface border border-line space-y-3">
          <div className="flex items-center justify-between gap-2">
            <span className="w-8 h-8 rounded-xl bg-surface-2 border border-line text-fg flex items-center justify-center">
              <Smartphone className="w-4 h-4" />
            </span>
            {renderGatewayBadge(gatewayStatus?.bkash)}
          </div>

          <div>
            <h3 className="text-sm font-semibold text-fg">bKash Tokenized Checkout</h3>
            <p className="text-xs text-fg-muted mt-0.5">
              PGW Direct Tokenized API v1.2.0-beta
            </p>
          </div>

          <div className="space-y-1.5 text-xs border-t border-line pt-2 text-fg-muted">
            <div className="flex justify-between gap-2">
              <span>App Key:</span>
              <span className="font-mono text-fg">
                {!isLiveMode
                  ? "Demo (Offline)"
                  : statusLoading
                  ? "Loading…"
                  : gatewayStatus?.bkash.maskedKey ?? "Not set in env"}
              </span>
            </div>
            <div className="flex justify-between gap-2">
              <span>Callback Route:</span>
              <span
                className={
                  isLiveMode && gatewayStatus?.bkash.configured
                    ? "font-medium text-success"
                    : "text-fg-muted"
                }
              >
                {!isLiveMode
                  ? "Simulated (Local)"
                  : gatewayStatus?.bkash.configured
                  ? "Server Callback Ready"
                  : "Unconfigured"}
              </span>
            </div>
            <div className="flex justify-between gap-2">
              <span>Settled Vouchers:</span>
              <span className="font-semibold text-fg tabular-nums">{bkashCount} records</span>
            </div>
          </div>
        </div>

        {/* Card 2: SSLCommerz */}
        <div className="p-4 rounded-2xl bg-surface border border-line space-y-3">
          <div className="flex items-center justify-between gap-2">
            <span className="w-8 h-8 rounded-xl bg-surface-2 border border-line text-fg flex items-center justify-center">
              <ShieldCheck className="w-4 h-4" />
            </span>
            {renderGatewayBadge(gatewayStatus?.sslcommerz)}
          </div>

          <div>
            <h3 className="text-sm font-semibold text-fg">SSLCommerz Hosted Checkout</h3>
            <p className="text-xs text-fg-muted mt-0.5">
              Multi-channel Gateway (Cards, Nagad, Rocket)
            </p>
          </div>

          <div className="space-y-1.5 text-xs border-t border-line pt-2 text-fg-muted">
            <div className="flex justify-between gap-2">
              <span>Store ID:</span>
              <span className="font-mono text-fg">
                {!isLiveMode
                  ? "Demo (Offline)"
                  : statusLoading
                  ? "Loading…"
                  : gatewayStatus?.sslcommerz.maskedStoreId ?? "Not set in env"}
              </span>
            </div>
            <div className="flex justify-between gap-2">
              <span>IPN Validator:</span>
              <span
                className={
                  isLiveMode && gatewayStatus?.sslcommerz.configured
                    ? "font-medium text-success"
                    : "text-fg-muted"
                }
              >
                {!isLiveMode
                  ? "Simulated (Local)"
                  : gatewayStatus?.sslcommerz.configured
                  ? "Server Validator Ready"
                  : "Unconfigured"}
              </span>
            </div>
            <div className="flex justify-between gap-2">
              <span>Settled Vouchers:</span>
              <span className="font-semibold text-fg tabular-nums">{sslCount} records</span>
            </div>
          </div>
        </div>

        {/* Card 3: Counter Cash & Bank Desk */}
        <div className="p-4 rounded-2xl bg-surface border border-line space-y-3">
          <div className="flex items-center justify-between gap-2">
            <span className="w-8 h-8 rounded-xl bg-brand-soft border border-brand/20 text-brand flex items-center justify-center">
              <Building className="w-4 h-4" />
            </span>
            <Badge variant="brand">Counter Active</Badge>
          </div>

          <div>
            <h3 className="text-sm font-semibold text-fg">
              Accounts Counter &amp; Bank Clearing
            </h3>
            <p className="text-xs text-fg-muted mt-0.5">
              Central University Treasury Desk (Room 204)
            </p>
          </div>

          <div className="space-y-1.5 text-xs border-t border-line pt-2 text-fg-muted">
            <div className="flex justify-between gap-2">
              <span>Reconciliation Mode:</span>
              <span className="font-semibold text-fg">Instant Counter Batch</span>
            </div>
            <div className="flex justify-between gap-2">
              <span>Bank Clearing:</span>
              <span className="font-mono text-fg">BEFTN / RTGS</span>
            </div>
            <div className="flex justify-between gap-2">
              <span>Reconciliation Health:</span>
              <span className="font-semibold text-success">Synced</span>
            </div>
          </div>
        </div>
      </div>

      {/* Live Mode: Disable fake client-side IPN writes and document server-verified flow */}
      {isLiveMode ? (
        <div className="p-5 rounded-2xl bg-surface border border-line space-y-2">
          <div className="flex items-center gap-2">
            <Lock className="w-4 h-4 text-brand shrink-0" />
            <h3 className="text-sm font-semibold text-fg">
              Server-Verified Live Mode Settlement
            </h3>
          </div>
          <p className="text-xs text-fg-muted leading-relaxed">
            Client-side synthetic IPN simulation is disabled in Live Mode to protect treasury ledger
            integrity. Student payments settle exclusively through{" "}
            <code className="font-mono text-fg">/api/payments/bkash/callback</code>,{" "}
            <code className="font-mono text-fg">/api/payments/sslcommerz/callback</code>, or
            server-verified <code className="font-mono text-fg">/api/payments/sandbox/complete</code>{" "}
            (when <code className="font-mono text-fg">ALLOW_SANDBOX_PAYMENTS=true</code>).
          </p>
        </div>
      ) : (
        /* Interactive "Test Sandbox Checkout" Console (Demo Mode Only) */
        <div className="p-5 rounded-2xl bg-surface border border-line space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3 pb-3 border-b border-line">
            <div>
              <div className="flex items-center gap-2">
                <Terminal className="w-4 h-4 text-brand" />
                <h3 className="text-sm font-semibold text-fg">
                  Demo Checkout &amp; Local Webhook Simulator
                </h3>
              </div>
              <p className="text-xs text-fg-muted mt-1">
                Available in offline Demo Mode to preview voucher generation and local ledger updates.
              </p>
            </div>

            <div className="flex items-center gap-2">
              <span className="inline-flex items-center gap-1 text-xs text-fg-muted">
                <Lock className="w-3 h-3 text-success" /> Demo Test Harness
              </span>
            </div>
          </div>

          <form onSubmit={handleRunSimulation} className="space-y-4">
            <div className="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 gap-3">
              <div>
                <label
                  htmlFor="sandbox-gateway-choice"
                  className="block text-xs font-semibold text-fg-muted mb-1"
                >
                  Sandbox Gateway
                </label>
                <Select
                  id="sandbox-gateway-choice"
                  ariaLabel="Sandbox Gateway"
                  value={selectedGateway}
                  onChange={(val) => setSelectedGateway(val as "bKash" | "SSLCommerz")}
                  options={[
                    { value: "bKash", label: "bKash Tokenized Checkout (Demo)" },
                    { value: "SSLCommerz", label: "SSLCommerz Hosted Checkout (Demo)" },
                  ]}
                  size="md"
                  variant="surface2"
                />
              </div>

              <div>
                <label
                  htmlFor="sandbox-student-name"
                  className="block text-xs font-semibold text-fg-muted mb-1"
                >
                  Student Name
                </label>
                <input
                  id="sandbox-student-name"
                  type="text"
                  required
                  value={testStudentName}
                  onChange={(e) => setTestStudentName(e.target.value)}
                  className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-canvas border border-line text-xs text-fg focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                />
              </div>

              <div>
                <label
                  htmlFor="sandbox-student-id"
                  className="block text-xs font-semibold text-fg-muted mb-1"
                >
                  Student ID
                </label>
                <input
                  id="sandbox-student-id"
                  type="text"
                  required
                  value={testStudentId}
                  onChange={(e) => setTestStudentId(e.target.value)}
                  className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-canvas border border-line text-xs text-fg font-mono focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                />
              </div>

              <div>
                <label
                  htmlFor="sandbox-dept"
                  className="block text-xs font-semibold text-fg-muted mb-1"
                >
                  Department
                </label>
                <Select
                  id="sandbox-dept"
                  ariaLabel="Department"
                  value={effectiveTestDept}
                  onChange={setTestDept}
                  options={departments.map((d) => ({
                    value: d.name,
                    label: `${d.name} (${d.code})`,
                  }))}
                  size="md"
                  variant="surface2"
                />
              </div>

              <div>
                <label
                  htmlFor="sandbox-semester"
                  className="block text-xs font-semibold text-fg-muted mb-1"
                >
                  Class / Semester
                </label>
                <Select
                  id="sandbox-semester"
                  ariaLabel="Semester"
                  value={effectiveTestSemester}
                  onChange={setTestSemester}
                  options={testTermOptions.map((s) => ({
                    value: s,
                    label: s,
                  }))}
                  size="md"
                  variant="surface2"
                />
              </div>

              <div>
                <label
                  htmlFor="sandbox-amount"
                  className="block text-xs font-semibold text-fg-muted mb-1"
                >
                  Test Amount (BDT)
                </label>
                <input
                  id="sandbox-amount"
                  type="number"
                  min="500"
                  step="500"
                  required
                  value={testAmount}
                  onChange={(e) => setTestAmount(e.target.value)}
                  className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-canvas border border-line text-xs text-fg tabular-nums font-semibold focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                />
              </div>
            </div>

            <div className="flex flex-wrap items-center justify-between gap-3 pt-2">
              <span className="text-xs text-fg-muted">
                Simulates local voucher generation and event dispatch (
                <code className="font-mono text-brand">unicampus:finance-updated</code>).
              </span>

              <Button type="submit" disabled={isSimulating} className="min-h-[44px]">
                {isSimulating ? (
                  <>
                    <RefreshCw className="w-3.5 h-3.5 animate-spin" />
                    Simulating Webhook IPN...
                  </>
                ) : (
                  <>
                    <Play className="w-3.5 h-3.5" />
                    Test Demo Checkout
                  </>
                )}
              </Button>
            </div>
          </form>

          {simulationLog.status === "success" && simulationLog.createdTxn && (
            <div className="p-4 rounded-xl bg-canvas border border-line space-y-3">
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-2 text-xs font-semibold text-success">
                  <CheckCircle2 className="w-4 h-4" />
                  <span>Simulation Succeeded • Demo Webhook Handled</span>
                </div>
                <button
                  type="button"
                  onClick={() => onViewReceipt(simulationLog.createdTxn!)}
                  className="min-h-[44px] text-xs font-semibold text-brand hover:underline flex items-center gap-1 cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded px-2"
                >
                  <Receipt className="w-3 h-3" /> View Generated Voucher{" "}
                  <ArrowUpRight className="w-3 h-3" />
                </button>
              </div>

              <div className="grid grid-cols-1 md:grid-cols-2 gap-3 text-xs">
                <div className="p-3 rounded-lg bg-surface border border-line space-y-1">
                  <div className="text-fg-muted font-semibold">Ledger Entry Created</div>
                  <div className="flex justify-between">
                    <span className="text-fg-muted">Transaction ID:</span>
                    <span className="font-mono font-semibold text-brand">
                      {simulationLog.createdTxn.transaction_id}
                    </span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-fg-muted">Receipt Number:</span>
                    <span className="font-mono font-semibold text-fg">
                      {simulationLog.createdTxn.receipt_number}
                    </span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-fg-muted">Settled Amount:</span>
                    <span className="font-semibold text-fg tabular-nums">
                      ৳{simulationLog.createdTxn.amount.toLocaleString()} BDT
                    </span>
                  </div>
                </div>

                <div className="p-3 rounded-lg bg-surface border border-line space-y-1">
                  <div className="text-fg-muted font-semibold">Simulated Gateway Response (IPN)</div>
                  <pre className="text-xs font-mono text-fg-muted overflow-x-auto max-h-24 p-1 bg-canvas rounded">
                    {JSON.stringify(simulationLog.ipnPayload, null, 2)}
                  </pre>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* Gateway Architecture & Security Overview */}
      <div className="p-5 rounded-2xl bg-surface border border-line space-y-3">
        <div className="flex items-center gap-2">
          <Activity className="w-4 h-4 text-brand" />
          <h3 className="text-sm font-semibold text-fg">
            Treasury Gateway Architecture &amp; Settlement Security
          </h3>
        </div>
        <p className="text-xs text-fg-muted leading-relaxed">
          UniCampus routes student tuition settlements through server-side tokenized APIs and SSL
          hosted checkout sessions. Credentials remain strictly on the server, and all payment
          records are verified against gateway callbacks before official fee clearance receipts are
          settled.
        </p>

        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3 pt-2">
          <div className="p-3 rounded-xl bg-canvas border border-line text-xs">
            <div className="font-semibold text-fg">bKash PGW v1.2.0</div>
            <div className="text-fg-muted mt-0.5">Tokenized checkout &amp; execute verification</div>
          </div>
          <div className="p-3 rounded-xl bg-canvas border border-line text-xs">
            <div className="font-semibold text-fg">SSLCommerz Hosted</div>
            <div className="text-fg-muted mt-0.5">TLS 1.3 &amp; server validator confirmation</div>
          </div>
          <div className="p-3 rounded-xl bg-canvas border border-line text-xs">
            <div className="font-semibold text-fg">Cashier Counter Sync</div>
            <div className="text-fg-muted mt-0.5">Physical desk clearance with instant voucher</div>
          </div>
        </div>
      </div>
    </div>
  );
}
