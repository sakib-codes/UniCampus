"use client";

import React, { useState, useEffect, useMemo, useCallback } from "react";
import { Download } from "lucide-react";
import { TeacherRoleGate } from "@/components/teacher/TeacherRoleGate";
import { Tabs, TabPanel } from "@/components/ui/Tabs";
import { Toast, type ToastTone } from "@/components/ui/Toast";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  readAdminSettings,
} from "@/lib/adminSettings";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import type { TeacherWage } from "@/types/admin";
import {
  PayrollKpiStrip,
  PayrollFilterToolbar,
  PayrollLedgerTable,
  SalarySlipModal,
  PayoutPreferencesForm,
  type PayoutPreferences,
} from "@/components/teacher/payroll";

export default function TeacherPayrollPage() {
  return (
    <TeacherRoleGate>
      <TeacherPayrollContent />
    </TeacherRoleGate>
  );
}

function TeacherPayrollContent() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const [syncTick, setSyncTick] = useState(0);
  const [maintenanceLocked, setMaintenanceLocked] = useState(
    () => readAdminSettings().maintenanceMode && currentUser?.role !== "admin"
  );
  const faculty = useMemo(() => {
    void syncTick;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects(),
      adminService.getPrograms()
    );
  }, [currentUser, isDemoMode, syncTick]);
  const [wages, setWages] = useState<TeacherWage[]>([]);
  const [activeTab, setActiveTab] = useState<"ledger" | "payout">("ledger");
  const [selectedWageForSlip, setSelectedWageForSlip] = useState<TeacherWage | null>(null);
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone: ToastTone;
  }>({ open: false, message: "", tone: "success" });

  // Filters state
  const [searchQuery, setSearchQuery] = useState("");
  const [selectedYear, setSelectedYear] = useState("all");
  const [selectedStatus, setSelectedStatus] = useState("all");
  const [fromDate, setFromDate] = useState("");
  const [toDate, setToDate] = useState("");

  // Payout preference state for KPI strip
  const [payoutInfo, setPayoutInfo] = useState<{ channel: string; details: string }>(() => {
    const savedPrefs = currentUser?.payout_preferences as
      | Partial<PayoutPreferences>
      | null
      | undefined;
    if (savedPrefs?.channel === "bkash" && savedPrefs.bkashNumber) {
      return { channel: "bKash Payroll", details: savedPrefs.bkashNumber };
    }
    if (savedPrefs?.channel === "sslcommerz" && savedPrefs.sslPayoutId) {
      return { channel: "SSLCommerz Direct", details: savedPrefs.sslPayoutId };
    }
    if (savedPrefs?.channel === "bank" && savedPrefs.bankName) {
      return {
        channel: "Bank Transfer",
        details: `${savedPrefs.bankName}${savedPrefs.accountNumber ? ` (${savedPrefs.accountNumber})` : ""}`,
      };
    }
    return { channel: "Not Configured", details: "Configure payout account" };
  });

  const showToast = useCallback((msg: string, tone: ToastTone = "success") => {
    setToast({ open: true, message: msg, tone });
  }, []);

  // Synchronize wages dataset for active faculty member
  const reloadWages = useCallback(() => {
    const allWages = adminService.getTeacherWages();
    const facultyWages = allWages.filter(
      (w) =>
        (faculty.id && w.teacher_id === faculty.id) ||
        (faculty.facultyCode && w.teacher_code === faculty.facultyCode) ||
        (faculty.name && w.teacher_name.toLowerCase() === faculty.name.toLowerCase()) ||
        (isDemoMode && w.teacher_name.toLowerCase().includes("asif rahman"))
    );
    setWages(facultyWages);
  }, [faculty.id, faculty.facultyCode, faculty.name, isDemoMode]);

  useEffect(() => {
    let cancelled = false;
    void adminService.hydrateFromSupabase().then((h) => {
      if (!cancelled && h) setSyncTick((v) => v + 1);
    });
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    queueMicrotask(() => {
      reloadWages();
    });

    // Live sync with Admin finance disbursements and cross-tab/local-storage updates
    const handleSync = () => {
      setSyncTick((v) => v + 1);
      reloadWages();
    };
    const syncMaintenance = () => {
      setMaintenanceLocked(
        readAdminSettings().maintenanceMode && currentUser?.role !== "admin"
      );
    };
    syncMaintenance();

    window.addEventListener("unicampus:finance-updated", handleSync);
    window.addEventListener("unicampus:departments-updated", handleSync);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, handleSync);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncMaintenance);
    window.addEventListener("storage", handleSync);
    window.addEventListener("storage", syncMaintenance);

    return () => {
      window.removeEventListener("unicampus:finance-updated", handleSync);
      window.removeEventListener("unicampus:departments-updated", handleSync);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, handleSync);
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncMaintenance);
      window.removeEventListener("storage", handleSync);
      window.removeEventListener("storage", syncMaintenance);
    };
  }, [currentUser?.role, reloadWages]);

  const availableYears = useMemo(() => {
    const years = new Set<string>([String(new Date().getFullYear())]);
    for (const w of wages) {
      const m = w.month.match(/\b(20\d{2})\b/);
      if (m) years.add(m[1]);
    }
    return Array.from(years).sort((a, b) => Number(b) - Number(a));
  }, [wages]);

  const activeFiscalYear = useMemo(() => {
    if (selectedYear !== "all") return selectedYear;
    const calYear = String(new Date().getFullYear());
    if (wages.some((w) => w.month.includes(calYear))) return calYear;
    return availableYears[0] || calYear;
  }, [availableYears, selectedYear, wages]);

  // Current month wage (current calendar month or chronologically newest record)
  const currentMonthWage = useMemo(() => {
    if (wages.length === 0) return undefined;
    const nowLabel = new Date()
      .toLocaleDateString("en-US", { month: "long", year: "numeric" })
      .toLowerCase();
    const currentMatch = wages.find((w) => w.month.toLowerCase() === nowLabel);
    if (currentMatch) return currentMatch;

    const toTimestamp = (w: TeacherWage): number => {
      if (w.disbursed_at) {
        const t = Date.parse(w.disbursed_at);
        if (!Number.isNaN(t)) return t;
      }
      const parsed = Date.parse(`1 ${w.month}`);
      return Number.isNaN(parsed) ? 0 : parsed;
    };

    return [...wages].sort((a, b) => toTimestamp(b) - toTimestamp(a))[0];
  }, [wages]);

  // YTD total disbursed (sum of disbursed salaries in active fiscal year)
  const ytdDisbursedTotal = useMemo(() => {
    return wages
      .filter((w) => w.month.includes(activeFiscalYear) && w.status === "Disbursed")
      .reduce((acc, curr) => acc + curr.net_amount, 0);
  }, [activeFiscalYear, wages]);

  // Filtered wages list based on toolbar criteria
  const filteredWages = useMemo(() => {
    return wages.filter((w) => {
      // 1. Search Query
      if (searchQuery.trim()) {
        const q = searchQuery.toLowerCase().trim();
        const matchesMonth = w.month.toLowerCase().includes(q);
        const matchesMethod = (w.payment_method || "").toLowerCase().includes(q);
        const matchesTxn = (w.transaction_id || "").toLowerCase().includes(q);
        const matchesStatus = w.status.toLowerCase().includes(q);
        if (!matchesMonth && !matchesMethod && !matchesTxn && !matchesStatus) {
          return false;
        }
      }

      // 2. Year Filter
      if (selectedYear !== "all") {
        if (!w.month.includes(selectedYear)) {
          return false;
        }
      }

      // 3. Status Filter
      if (selectedStatus !== "all") {
        if (w.status !== selectedStatus) {
          return false;
        }
      }

      // 4. Date-Wise Filter (From/To)
      if (fromDate || toDate) {
        // Use disbursed_at if present; otherwise deduce approximate date from month string
        let recordDate: Date | null = null;
        if (w.disbursed_at) {
          recordDate = new Date(w.disbursed_at);
        } else {
          // Parse month like "November 2026"
          const parsed = Date.parse(`1 ${w.month}`);
          if (!isNaN(parsed)) {
            recordDate = new Date(parsed);
          }
        }

        if (recordDate) {
          const recTime = recordDate.getTime();
          if (fromDate) {
            const fromTime = new Date(fromDate).getTime();
            if (recTime < fromTime) return false;
          }
          if (toDate) {
            // End of selected day
            const toTime = new Date(`${toDate}T23:59:59.999Z`).getTime();
            if (recTime > toTime) return false;
          }
        }
      }

      return true;
    });
  }, [wages, searchQuery, selectedYear, selectedStatus, fromDate, toDate]);

  const handleResetFilters = () => {
    setSearchQuery("");
    setSelectedYear("all");
    setSelectedStatus("all");
    setFromDate("");
    setToDate("");
    showToast("Filters reset to default.");
  };

  const handleExportAnnualStatement = () => {
    const headers = [
      "Month",
      "Faculty Code",
      "Faculty Name",
      "Department",
      "Base Salary (BDT)",
      "Allowances (BDT)",
      "Deductions (BDT)",
      "Net Remuneration (BDT)",
      "Disbursement Channel",
      "Disbursed Date",
      "Status",
      "Transaction ID",
    ];

    const escapeCsv = (str: string | number | null | undefined) => {
      if (str === null || str === undefined) return '""';
      const s = String(str).replace(/"/g, '""');
      return `"${s}"`;
    };

    const rows = wages.map((w) => [
      escapeCsv(w.month),
      escapeCsv(w.teacher_code || faculty.facultyCode),
      escapeCsv(w.teacher_name || faculty.name),
      escapeCsv(w.department_name || faculty.departmentName),
      escapeCsv(w.base_amount),
      escapeCsv(w.allowances),
      escapeCsv(w.deductions),
      escapeCsv(w.net_amount),
      escapeCsv(w.payment_method || "Bank Transfer"),
      escapeCsv(w.disbursed_at ? new Date(w.disbursed_at).toLocaleDateString() : "Pending"),
      escapeCsv(w.status),
      escapeCsv(w.transaction_id || "PENDING"),
    ]);

    const csvContent = [headers.join(","), ...rows.map((r) => r.join(","))].join("\r\n");
    const fileName = `Faculty_Payroll_Statement_${faculty.facultyCode || activeFiscalYear}.csv`;
    const blob = new Blob([csvContent], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = fileName;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);

    showToast(`Exported ${fileName} successfully.`);
  };

  const handlePreferencesSaved = useCallback(
    (prefs: PayoutPreferences) => {
      if (prefs.channel === "bank") {
        setPayoutInfo(
          prefs.bankName || prefs.accountNumber
            ? {
                channel: "Bank Transfer",
                details: [prefs.bankName, prefs.accountNumber ? `(${prefs.accountNumber})` : ""]
                  .filter(Boolean)
                  .join(" "),
              }
            : { channel: "Not Configured", details: "Configure payout account" }
        );
      } else if (prefs.channel === "bkash") {
        setPayoutInfo(
          prefs.bkashNumber
            ? { channel: "bKash Payroll", details: prefs.bkashNumber }
            : { channel: "Not Configured", details: "Configure payout account" }
        );
      } else {
        setPayoutInfo(
          prefs.sslPayoutId
            ? { channel: "SSLCommerz Direct", details: prefs.sslPayoutId }
            : { channel: "Not Configured", details: "Configure payout account" }
        );
      }
    },
    []
  );

  const tabOptions = [
    {
      id: "ledger" as const,
      label: "Salary Ledger & Payslips",
      count: wages.length,
    },
    {
      id: "payout" as const,
      label: "Payout Account & Preferences",
    },
  ];

  return (
    <div className="w-full space-y-6 pb-16">
      {/* Page Header */}
      <header className="flex flex-col sm:flex-row sm:items-end justify-between gap-4">
        <div>
          <h1 className="text-[28px] leading-[1.25] font-semibold tracking-tight text-fg">
            Payroll & Salary Disbursements
          </h1>
          <p className="mt-1.5 text-sm text-fg-muted max-w-3xl">
            {faculty.name} •{" "}
            <span className="font-mono">{faculty.facultyCode}</span> •{" "}
            {faculty.designation}, {faculty.departmentCode} • Monthly remuneration &
            official payslips
          </p>
        </div>

        {/* CTA: Export Annual Statement (CSV) */}
        <div className="shrink-0">
          <button
            type="button"
            onClick={handleExportAnnualStatement}
            className="min-h-[44px] inline-flex items-center gap-2 px-4 py-2 bg-brand text-on-brand hover:opacity-90 rounded-xl text-sm font-semibold transition-opacity cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand shadow-sm"
          >
            <Download className="w-4 h-4 shrink-0" aria-hidden="true" />
            <span>Export Annual Statement (CSV)</span>
          </button>
        </div>
      </header>

      {/* Top KPI Summary Strip */}
      <PayrollKpiStrip
        currentMonthWage={currentMonthWage}
        ytdDisbursedTotal={ytdDisbursedTotal}
        fiscalYear={activeFiscalYear}
        primaryPayoutMethod={payoutInfo}
        contractualBaseSalary={currentUser?.base_salary ?? null}
        isDemoMode={isDemoMode}
        onManagePayout={() => setActiveTab("payout")}
      />

      {/* Navigation Tabs */}
      <div className="pt-2">
        <Tabs
          tabs={tabOptions}
          value={activeTab}
          onChange={(tabId) => setActiveTab(tabId)}
          variant="segmented"
          size="md"
        />
      </div>

      <TabPanel tabKey={activeTab}>
        {/* Tab 1: Salary Ledger & Payslips */}
        {activeTab === "ledger" && (
          <div className="space-y-4">
            <PayrollFilterToolbar
              searchQuery={searchQuery}
              onSearchChange={setSearchQuery}
              selectedYear={selectedYear}
              onYearChange={setSelectedYear}
              availableYears={availableYears}
              selectedStatus={selectedStatus}
              onStatusChange={setSelectedStatus}
              fromDate={fromDate}
              onFromDateChange={setFromDate}
              toDate={toDate}
              onToDateChange={setToDate}
              onResetFilters={handleResetFilters}
              totalResults={filteredWages.length}
            />

            <PayrollLedgerTable
              wages={filteredWages}
              onViewPayslip={(wage) => setSelectedWageForSlip(wage)}
              onClearFilters={handleResetFilters}
            />
          </div>
        )}

        {/* Tab 2: Payout Account & Preferences */}
        {activeTab === "payout" && (
          <PayoutPreferencesForm
            onSaved={handlePreferencesSaved}
            onShowToast={showToast}
            maintenanceLocked={maintenanceLocked}
          />
        )}
      </TabPanel>

      {/* Salary Slip Modal */}
      <SalarySlipModal
        wage={selectedWageForSlip}
        faculty={{
          name: faculty.name,
          facultyCode: faculty.facultyCode,
          departmentName: faculty.departmentName,
          designation: faculty.designation,
        }}
        open={Boolean(selectedWageForSlip)}
        onClose={() => setSelectedWageForSlip(null)}
        onShowToast={showToast}
      />

      {/* Global Toast */}
      <Toast
        open={toast.open}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
        message={toast.message}
        tone={toast.tone}
        durationMs={3500}
      />
    </div>
  );
}
