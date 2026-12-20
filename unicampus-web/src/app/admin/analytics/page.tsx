"use client";

import { useState, useEffect, useMemo, useCallback } from "react";
import Link from "next/link";
import {
  Users,
  ShieldCheck,
  GraduationCap,
  User,
  ClipboardList,
  CreditCard,
  TrendingUp,
  CheckCircle2,
  Clock,
  Megaphone,
  BookOpen,
  RotateCcw,
  Building2,
  CalendarDays,
  CalendarCheck2,
  ChevronRight,
  Download,
  AlertTriangle,
} from "lucide-react";
import {
  BarChart,
  Bar,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  ResponsiveContainer,
} from "recharts";
import {
  fetchAttendanceAlerts,
  type AttendanceAlertItem,
} from "@/lib/attendanceService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import { adminService } from "@/lib/services/adminService";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { Badge, PageHeader, Tabs } from "@/components/ui";
import { Skeleton } from "@/components/ui/Skeleton";
import type {
  ClassRoutine,
  Department,
  Notice,
  PaymentTransaction,
  Profile,
  Subject,
} from "@/types/admin";

const CHART_TOOLTIP_STYLE = {
  backgroundColor: "var(--surface)",
  borderRadius: "12px",
  border: "1px solid var(--line)",
  boxShadow: "var(--shadow-lg)",
  color: "var(--fg)",
  fontSize: "12px",
};

export default function AdminAnalyticsPage() {
  const { currentUser, isDeptAdmin, effectiveDeptId } = useAdminAuth();
  const [timeRange, setTimeRange] = useState<"week" | "month" | "year">("month");
  const [isRefreshing, setIsRefreshing] = useState(false);
  const [isHydrating, setIsHydrating] = useState(true);

  const [profiles, setProfiles] = useState<Profile[]>([]);
  const [departments, setDepartments] = useState<Department[]>([]);
  const [subjects, setSubjects] = useState<Subject[]>([]);
  const [routines, setRoutines] = useState<ClassRoutine[]>([]);
  const [notices, setNotices] = useState<Notice[]>([]);
  const [transactions, setTransactions] = useState<PaymentTransaction[]>([]);
  const [attendanceAlerts, setAttendanceAlerts] = useState<AttendanceAlertItem[]>([]);
  const [attendanceSummary, setAttendanceSummary] = useState<{
    avgPct: string;
    logCount: number;
  }>({ avgPct: "—", logCount: 0 });

  const lockedDeptId = isDeptAdmin
    ? currentUser?.department_id || null
    : effectiveDeptId !== "all"
      ? effectiveDeptId
      : null;

  const loadLiveMetrics = useCallback(() => {
    setProfiles(adminService.getProfiles());
    setDepartments(adminService.getDepartments());
    setSubjects(adminService.getSubjects());
    setRoutines(adminService.getRoutines());
    setNotices(adminService.getNotices());
    setTransactions(adminService.getTransactions());
    if (isDeptAdmin && !lockedDeptId) {
      setAttendanceAlerts([]);
      setAttendanceSummary({ avgPct: "—", logCount: 0 });
      return;
    }
    void Promise.all([
      fetchAttendanceAlerts(lockedDeptId || undefined),
      supabaseSyncBridge.fetchAttendanceRecords({
        departmentId: lockedDeptId || undefined,
        limit: 2000,
      }),
    ]).then(([alerts, records]) => {
      setAttendanceAlerts(alerts);
      const verified = records.filter((r) => r.status !== "unscanned");
      const attended = verified.filter(
        (r) =>
          r.status === "present" ||
          r.status === "late" ||
          r.status === "excused"
      ).length;
      setAttendanceSummary({
        avgPct:
          verified.length > 0
            ? `${((attended / verified.length) * 100).toFixed(1)}%`
            : "—",
        logCount: verified.length,
      });
    });
  }, [isDeptAdmin, lockedDeptId]);

  useEffect(() => {
    queueMicrotask(loadLiveMetrics);
    void adminService
      .hydrateFromSupabase()
      .then((hydrated) => {
        if (hydrated) loadLiveMetrics();
      })
      .finally(() => {
        setIsHydrating(false);
      });
    window.addEventListener("unicampus:attendance", loadLiveMetrics);
    return () => {
      window.removeEventListener("unicampus:attendance", loadLiveMetrics);
    };
  }, [loadLiveMetrics]);

  const handleRefresh = async () => {
    setIsRefreshing(true);
    await adminService.hydrateFromSupabase(true);
    loadLiveMetrics();
    setTimeout(() => setIsRefreshing(false), 300);
  };

  const activeDept = useMemo(
    () => (lockedDeptId ? departments.find((d) => d.id === lockedDeptId) : undefined),
    [departments, lockedDeptId]
  );

  const stats = useMemo(() => {
    const failClosed = isDeptAdmin && (!lockedDeptId || !activeDept);
    const scopedProfiles = failClosed
      ? []
      : activeDept
        ? profiles.filter((p) => p.department_id === activeDept.id)
        : profiles;
    const scopedTxns = failClosed
      ? []
      : activeDept
        ? transactions.filter(
            (t) =>
              t.department_name?.trim().toLowerCase() ===
              activeDept.name.trim().toLowerCase()
          )
        : transactions;
    const scopedSubjects = failClosed
      ? []
      : activeDept
        ? subjects.filter((s) => s.department_id === activeDept.id)
        : subjects;
    const scopedRoutines = failClosed
      ? []
      : activeDept
        ? routines.filter(
            (r) =>
              r.department_name?.trim().toLowerCase() ===
              activeDept.name.trim().toLowerCase()
          )
        : routines;
    const publishedNotices = notices.filter(
      (n) => !n.status || n.status === "Published"
    );
    const scopedNoticesAll = failClosed
      ? []
      : activeDept
        ? publishedNotices.filter(
            (n) => n.department_id === activeDept.id || !n.department_id
          )
        : publishedNotices;

    // Anchor window to latest dataset timestamp so both Live and Demo datasets respond accurately to Week/Month/Year
    const latestEpoch = Math.max(
      0,
      ...scopedTxns.map((t) => new Date(t.created_at).getTime() || 0),
      ...scopedNoticesAll.map((n) => new Date(n.created_at).getTime() || 0),
      ...scopedProfiles.map((p) => new Date(p.created_at).getTime() || 0)
    );
    const windowMs =
      timeRange === "week"
        ? 7 * 86_400_000
        : timeRange === "month"
        ? 30 * 86_400_000
        : 365 * 86_400_000;
    const cutoffMs = latestEpoch > 0 ? latestEpoch - windowMs : 0;

    const periodTxns =
      timeRange === "year" || cutoffMs <= 0
        ? scopedTxns
        : scopedTxns.filter((t) => (new Date(t.created_at).getTime() || 0) >= cutoffMs);
    const scopedNotices =
      timeRange === "year" || cutoffMs <= 0
        ? scopedNoticesAll
        : scopedNoticesAll.filter((n) => (new Date(n.created_at).getTime() || 0) >= cutoffMs);

    const totalUsers = scopedProfiles.length;
    const activeUsers = scopedProfiles.filter(
      (p) => p.is_approved && p.account_status !== "suspended"
    ).length;
    const students = scopedProfiles.filter((p) => p.role === "student").length;
    const teachers = scopedProfiles.filter((p) => p.role === "teacher").length;
    const pendingApprovals = scopedProfiles.filter(
      (p) => !p.is_approved && p.account_status !== "rejected" && p.account_status !== "suspended"
    ).length;

    const paidTxns = periodTxns.filter(
      (t) => (t.type === "student_fee" || t.type === "late_fine") && t.status === "Paid"
    );
    const totalRevenue = paidTxns.reduce((sum, t) => sum + t.amount, 0);
    const pendingPayments = periodTxns
      .filter(
        (t) =>
          (t.type === "student_fee" || t.type === "late_fine") &&
          (t.status === "Pending" || t.status === "Overdue")
      )
      .reduce((sum, t) => sum + t.amount, 0);
    const totalExpected = totalRevenue + pendingPayments;
    const collectionRate =
      totalExpected > 0 ? `${((totalRevenue / totalExpected) * 100).toFixed(1)}%` : "—";

    return {
      totalUsers,
      activeUsers,
      students,
      teachers,
      pendingApprovals,
      totalRevenue,
      pendingPayments,
      collectionRate,
      completedTxns: paidTxns.length,
      noticesCount: scopedNotices.length,
      classesCount: scopedRoutines.length,
      coursesCount: scopedSubjects.length,
      departmentsCount: isDeptAdmin
        ? activeDept
          ? 1
          : 0
        : activeDept
          ? 1
          : departments.length,
    };
  }, [activeDept, isDeptAdmin, lockedDeptId, profiles, transactions, subjects, routines, notices, departments.length, timeRange]);

  const handleExportAnalyticsCsv = useCallback(() => {
    const rows = [
      ["Metric", "Value", "Window"],
      ["Total Users", String(stats.totalUsers), "Current"],
      ["Active Users", String(stats.activeUsers), "Current"],
      ["Students", String(stats.students), "Current"],
      ["Faculty", String(stats.teachers), "Current"],
      ["Pending Approvals", String(stats.pendingApprovals), "Current"],
      ["Total Revenue (BDT)", String(stats.totalRevenue), timeRange],
      ["Pending Payments (BDT)", String(stats.pendingPayments), timeRange],
      ["Collection Rate", stats.collectionRate, timeRange],
      ["Completed Transactions", String(stats.completedTxns), timeRange],
      ["Departments", String(stats.departmentsCount), "Current"],
      ["Curriculum Subjects", String(stats.coursesCount), "Current"],
      ["Scheduled Classes", String(stats.classesCount), "Current"],
      ["Published Notices", String(stats.noticesCount), timeRange],
    ];
    const csv = rows
      .map((r) => r.map((v) => `"${v.replace(/"/g, '""')}"`).join(","))
      .join("\r\n");
    const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `unicampus-analytics-${timeRange}-${new Date().toISOString().slice(0, 10)}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
  }, [stats, timeRange]);

  const deptHeadcountChart = useMemo(() => {
    const list = isDeptAdmin
      ? activeDept
        ? [activeDept]
        : []
      : activeDept
        ? [activeDept]
        : departments;
    return list.map((d) => ({
      code: d.code,
      Students: profiles.filter((p) => p.role === "student" && p.department_id === d.id).length,
      Faculty: profiles.filter((p) => p.role === "teacher" && p.department_id === d.id).length,
    }));
  }, [activeDept, departments, isDeptAdmin, profiles]);

  return (
    <div className="w-full space-y-6 pb-8">
      <PageHeader
        title="Analytics & Reports"
        description={`Live campus metrics across ${stats.departmentsCount} ${
          stats.departmentsCount === 1 ? "department" : "departments"
        } and ${stats.totalUsers.toLocaleString()} portal ${
          stats.totalUsers === 1 ? "account" : "accounts"
        }.`}
        actions={
          <div className="flex items-center gap-2">
            {/* Spring-Animated Segmented Time Filter */}
            <Tabs
              tabs={[
                { id: "week" as const, label: "Week" },
                { id: "month" as const, label: "Month" },
                { id: "year" as const, label: "Year" },
              ]}
              value={timeRange}
              onChange={setTimeRange}
              layoutId="admin-analytics-time-range"
              size="sm"
              ariaLabel="Analytics time range"
            />
            <button
              type="button"
              onClick={handleExportAnalyticsCsv}
              aria-label="Export analytics CSV"
              title="Export analytics CSV"
              className="w-10 h-10 rounded-xl bg-surface border border-line inline-flex items-center justify-center text-fg-muted hover:text-fg transition-colors cursor-pointer"
            >
              <Download className="w-4 h-4" />
            </button>
            <button
              type="button"
              onClick={handleRefresh}
              disabled={isRefreshing}
              aria-label="Refresh analytics"
              className="w-10 h-10 rounded-xl bg-surface border border-line inline-flex items-center justify-center text-fg-muted hover:text-fg transition-colors cursor-pointer disabled:opacity-50"
            >
              <RotateCcw className={`w-4 h-4 ${isRefreshing ? "animate-spin" : ""}`} />
            </button>
          </div>
        }
      />

      {/* Section 1: User Analytics (5 Equal Cards) */}
      <section className="space-y-3">
        <h2 className="text-xs font-semibold text-fg-muted flex items-center gap-1.5">
          <Users className="w-3.5 h-3.5 text-brand" />
          <span>User Analytics</span>
        </h2>
        <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-5 gap-4">
          {[
            { label: "Total Users", value: stats.totalUsers, icon: Users, tone: "bg-brand-soft text-brand" },
            { label: "Active Users", value: stats.activeUsers, icon: ShieldCheck, tone: "bg-success-light text-success" },
            { label: "Students", value: stats.students, icon: GraduationCap, tone: "bg-brand-soft text-brand" },
            { label: "Faculty", value: stats.teachers, icon: User, tone: "bg-warning-light text-warning" },
            { label: "Pending Approvals", value: stats.pendingApprovals, icon: ClipboardList, tone: "bg-surface-2 text-fg-muted" },
          ].map((kpi) => {
            const Icon = kpi.icon;
            return (
              <div key={kpi.label} className="p-4 rounded-2xl bg-surface border border-line space-y-3">
                <div className={`w-8 h-8 rounded-lg flex items-center justify-center ${kpi.tone}`}>
                  <Icon className="w-4 h-4" />
                </div>
                <div>
                  {isHydrating && profiles.length === 0 ? (
                    <Skeleton variant="text" className="h-7 w-14 mb-1" />
                  ) : (
                    <div className="text-2xl font-semibold text-fg tabular-nums">
                      {kpi.value.toLocaleString()}
                    </div>
                  )}
                  <div className="text-xs text-fg-muted mt-0.5">{kpi.label}</div>
                </div>
              </div>
            );
          })}
        </div>
      </section>

      {/* Section 2: Financial Overview (Balanced 4 Equal Columns) */}
      <section className="space-y-3">
        <h2 className="text-xs font-semibold text-fg-muted flex items-center gap-1.5">
          <CreditCard className="w-3.5 h-3.5 text-brand" />
          <span>Financial Overview</span>
        </h2>
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
          {[
            {
              label: "Total Revenue",
              sub: "Completed tuition & fees",
              value: `৳${stats.totalRevenue.toLocaleString()}`,
              icon: CreditCard,
              tone: "bg-success-light text-success",
            },
            {
              label: "Pending Payments",
              sub: "Awaiting collection",
              value: `৳${stats.pendingPayments.toLocaleString()}`,
              icon: Clock,
              tone: "bg-warning-light text-warning",
            },
            {
              label: "Collection Rate",
              sub: "Paid vs total billed",
              value: stats.collectionRate,
              icon: TrendingUp,
              tone: "bg-success-light text-success",
            },
            {
              label: "Completed Transactions",
              sub: "Verified receipts",
              value: stats.completedTxns.toLocaleString(),
              icon: CheckCircle2,
              tone: "bg-brand-soft text-brand",
            },
          ].map((kpi) => {
            const Icon = kpi.icon;
            return (
              <div key={kpi.label} className="p-5 rounded-2xl bg-surface border border-line space-y-3">
                <div className={`w-8 h-8 rounded-lg flex items-center justify-center ${kpi.tone}`}>
                  <Icon className="w-4 h-4" />
                </div>
                <div>
                  <div className="text-2xl font-semibold text-fg tabular-nums">{kpi.value}</div>
                  <div className="text-xs font-medium text-fg mt-0.5">{kpi.label}</div>
                  <div className="text-xs text-fg-muted">{kpi.sub}</div>
                </div>
              </div>
            );
          })}
        </div>
      </section>

      {/* Section 3: Academic Operations (Consistent 4 Equal Left-Aligned Cards) */}
      <section className="space-y-3">
        <h2 className="text-xs font-semibold text-fg-muted flex items-center gap-1.5">
          <BookOpen className="w-3.5 h-3.5 text-brand" />
          <span>Academic Operations</span>
        </h2>
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
          {[
            {
              label: "Departments",
              sub: "Active academic faculties",
              value: stats.departmentsCount.toLocaleString(),
              icon: Building2,
              tone: "bg-brand-soft text-brand",
            },
            {
              label: "Curriculum Subjects",
              sub: "Department semester catalog",
              value: stats.coursesCount.toLocaleString(),
              icon: BookOpen,
              tone: "bg-success-light text-success",
            },
            {
              label: "Scheduled Classes",
              sub: "Weekly routine slots",
              value: stats.classesCount.toLocaleString(),
              icon: CalendarDays,
              tone: "bg-brand-soft text-brand",
            },
            {
              label: "Published Notices",
              sub: "Active campus broadcasts",
              value: stats.noticesCount.toLocaleString(),
              icon: Megaphone,
              tone: "bg-warning-light text-warning",
            },
          ].map((kpi) => {
            const Icon = kpi.icon;
            return (
              <div key={kpi.label} className="p-5 rounded-2xl bg-surface border border-line space-y-3">
                <div className={`w-8 h-8 rounded-lg flex items-center justify-center ${kpi.tone}`}>
                  <Icon className="w-4 h-4" />
                </div>
                <div>
                  <div className="text-2xl font-semibold text-fg tabular-nums">{kpi.value}</div>
                  <div className="text-xs font-medium text-fg mt-0.5">{kpi.label}</div>
                  <div className="text-xs text-fg-muted">{kpi.sub}</div>
                </div>
              </div>
            );
          })}
        </div>
      </section>

      {/* Live Department Headcount Chart */}
      <div className="p-6 rounded-2xl bg-surface border border-line space-y-4">
        <div>
          <h3 className="text-sm font-semibold text-fg">Department Headcount Overview</h3>
          <p className="text-xs text-fg-muted mt-0.5">
            Live registered students and faculty per department
          </p>
        </div>

        {deptHeadcountChart.length === 0 ? (
          <div className="py-12 text-center border border-dashed border-line rounded-xl bg-surface-2/40 space-y-1.5">
            <p className="text-sm font-semibold text-fg">No department data to chart yet</p>
            <p className="text-xs text-fg-muted">
              Charts will populate automatically once you create departments and approve students or faculty.
            </p>
          </div>
        ) : (
          <div className="h-64 w-full">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={deptHeadcountChart} margin={{ top: 8, right: 16, left: -16, bottom: 0 }}>
                <CartesianGrid strokeDasharray="3 3" stroke="var(--line)" vertical={false} />
                <XAxis dataKey="code" tick={{ fill: "var(--fg-muted)", fontSize: 12 }} axisLine={false} tickLine={false} />
                <YAxis allowDecimals={false} tick={{ fill: "var(--fg-muted)", fontSize: 12 }} axisLine={false} tickLine={false} />
                <Tooltip contentStyle={CHART_TOOLTIP_STYLE} />
                <Bar dataKey="Students" fill="var(--brand)" radius={[6, 6, 0, 0]} />
                <Bar dataKey="Faculty" fill="var(--success)" radius={[6, 6, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        )}
      </div>

      {/* Attendance Alerts (<75%) & Clickable Subject-Wise Drill-Down */}
      <Link
        href={
          lockedDeptId
            ? `/admin/analytics/attendance?dept=${encodeURIComponent(lockedDeptId)}`
            : "/admin/analytics/attendance"
        }
        className="block p-5 sm:p-6 rounded-2xl bg-surface border border-line hover:border-brand/40 transition-colors group"
      >
        <div className="flex items-center justify-between gap-4">
          <div className="flex items-center gap-4 min-w-0">
            <div className="w-11 h-11 rounded-xl bg-brand-soft text-brand flex items-center justify-center shrink-0">
              <CalendarCheck2 className="w-5 h-5" />
            </div>
            <div className="min-w-0">
              <div className="text-xs font-medium text-fg-muted">
                Real-time Campus Attendance Average
              </div>
              <div className="flex flex-wrap items-baseline gap-2.5 mt-0.5">
                <span className="text-2xl font-semibold text-fg tabular-nums">
                  {attendanceSummary.avgPct}
                </span>
                <span className="text-xs text-brand tabular-nums">
                  Computed from {attendanceSummary.logCount.toLocaleString()}{" "}
                  attendance {attendanceSummary.logCount === 1 ? "log" : "logs"}
                </span>
              </div>
              <p className="text-xs text-fg-muted mt-0.5">
                Inspect subject-wise attendance rates and student check-in histories
              </p>
            </div>
          </div>
          <div className="flex items-center gap-1 text-xs font-semibold text-brand shrink-0">
            <span className="hidden sm:inline">View Subject Logs</span>
            <ChevronRight className="w-4 h-4 group-hover:translate-x-0.5 transition-transform" />
          </div>
        </div>
      </Link>

      <div className="p-6 rounded-2xl bg-surface border border-line space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h3 className="text-sm font-semibold text-fg flex items-center gap-2">
              <AlertTriangle className="w-4 h-4 text-warning" />
              <span>Attendance Alerts (&lt;75%)</span>
            </h3>
            <p className="text-xs text-fg-muted mt-0.5">
              Courses and students falling below the 75% attendance threshold
            </p>
          </div>
          <div className="flex items-center gap-2">
            <Link
              href={
                lockedDeptId
                  ? `/admin/analytics/attendance?dept=${encodeURIComponent(lockedDeptId)}`
                  : "/admin/analytics/attendance"
              }
              className="inline-flex items-center gap-1 text-xs font-semibold text-brand hover:underline"
            >
              <span>View Full Logs</span>
              <ChevronRight className="w-3.5 h-3.5" />
            </Link>
            <Badge variant={attendanceAlerts.length > 0 ? "danger" : "success"}>
              {attendanceAlerts.length > 0
                ? `${attendanceAlerts.length} Flagged`
                : "All Clear"}
            </Badge>
          </div>
        </div>

        {attendanceAlerts.length === 0 ? (
          <div className="py-8 px-4 text-center border border-dashed border-line rounded-xl bg-surface-2/40 space-y-1.5">
            <CheckCircle2 className="w-5 h-5 text-success mx-auto" />
            <p className="text-sm font-semibold text-fg">
              No attendance deficits (&lt;75%)
            </p>
            <p className="text-xs text-fg-muted max-w-md mx-auto">
              All logged courses and students are currently meeting the 75% attendance threshold.
            </p>
          </div>
        ) : (
          <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
            {attendanceAlerts.map((alert) => (
              <div
                key={`${alert.courseCode}-${alert.section}`}
                className="p-4 rounded-xl bg-surface-2/60 border border-line space-y-2 min-w-0"
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-2 min-w-0">
                    <span className="font-mono text-xs font-semibold text-brand shrink-0">
                      {alert.courseCode}
                    </span>
                    <span className="text-xs text-fg-muted truncate">
                      • {alert.section}
                    </span>
                  </div>
                  <Badge
                    variant={alert.averageAttendance < 75 ? "danger" : "warning"}
                  >
                    {alert.averageAttendance}% Avg
                  </Badge>
                </div>
                <p className="text-xs font-semibold text-fg truncate">
                  {alert.courseName}
                </p>
                <p className="text-xs text-fg-muted">
                  {alert.lowAttendanceCount > 0
                    ? `${alert.lowAttendanceCount} at-risk: ${alert.atRiskStudents
                        .slice(0, 4)
                        .join(", ")}${
                        alert.atRiskStudents.length > 4
                          ? ` +${alert.atRiskStudents.length - 4} more`
                          : ""
                      }`
                    : "Course average below 75% threshold"}
                </p>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  );
}
