"use client";

import { useState, useEffect, useMemo, useCallback } from "react";
import Link from "next/link";
import {
  Users,
  Briefcase,
  CheckCircle2,
  CreditCard,
  BarChart3,
  CalendarClock,
  ShieldCheck,
  Lock,
  Database,
  ArrowRight,
  Download,
  Activity,
  Building2,
  Plus,
  AlertTriangle,
  Megaphone,
  Send,
  Pin,
} from "lucide-react";
import { Badge, Button, Collapse, Modal, MotionItem, MotionSection, MotionStagger, PageHeader, Select, Toast } from "@/components/ui";
import { Skeleton } from "@/components/ui/Skeleton";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";
import {
  fetchAttendanceAlerts,
  type AttendanceAlertItem,
} from "@/lib/attendanceService";
import { adminService } from "@/lib/services/adminService";
import type { AuditLogItem, Department, NoticeTargetRole, PaymentTransaction, Profile } from "@/types/admin";

export default function AdminDashboardPage() {
  const { currentUser, isDeptAdmin, adminDepartmentName, effectiveDeptId } = useAdminAuth();
  const [toastMessage, setToastMessage] = useState<string | null>(null);
  const [isHydrating, setIsHydrating] = useState(true);
  const [profiles, setProfiles] = useState<Profile[]>([]);
  const [departments, setDepartments] = useState<Department[]>([]);
  const [transactions, setTransactions] = useState<PaymentTransaction[]>([]);
  const [activityLogs, setActivityLogs] = useState<AuditLogItem[]>([]);
  const [attendanceAlerts, setAttendanceAlerts] = useState<AttendanceAlertItem[]>([]);
  const [isNoticeOpen, setIsNoticeOpen] = useState(false);
  const [noticeTitle, setNoticeTitle] = useState("");
  const [noticeBody, setNoticeBody] = useState("");
  const [noticeCategory, setNoticeCategory] = useState("Academics");
  const [noticeTargetRole, setNoticeTargetRole] = useState<NoticeTargetRole>("all");
  const [noticePinned, setNoticePinned] = useState(false);

  const lockedDeptId = isDeptAdmin
    ? currentUser?.department_id || null
    : effectiveDeptId !== "all"
      ? effectiveDeptId
      : null;

  const syncLiveData = useCallback(() => {
    setProfiles(adminService.getProfiles());
    setDepartments(adminService.getDepartments());
    setTransactions(adminService.getTransactions());
    if (isDeptAdmin && !lockedDeptId) {
      setActivityLogs([]);
      setAttendanceAlerts([]);
      return;
    }
    setActivityLogs(adminService.getAuditLogs(lockedDeptId || undefined));
    void fetchAttendanceAlerts(lockedDeptId || undefined).then((alerts) => {
      setAttendanceAlerts(alerts);
    });
  }, [isDeptAdmin, lockedDeptId]);

  useEffect(() => {
    queueMicrotask(syncLiveData);
    void adminService
      .hydrateFromSupabase()
      .then((hydrated) => {
        if (hydrated) syncLiveData();
      })
      .finally(() => {
        setIsHydrating(false);
      });

    window.addEventListener("unicampus:audit-updated", syncLiveData);
    window.addEventListener("unicampus:profiles-updated", syncLiveData);
    window.addEventListener("unicampus:departments-updated", syncLiveData);
    window.addEventListener("unicampus:finance-updated", syncLiveData);
    window.addEventListener("unicampus:attendance", syncLiveData);
    window.addEventListener("storage", syncLiveData);

    return () => {
      window.removeEventListener("unicampus:audit-updated", syncLiveData);
      window.removeEventListener("unicampus:profiles-updated", syncLiveData);
      window.removeEventListener("unicampus:departments-updated", syncLiveData);
      window.removeEventListener("unicampus:finance-updated", syncLiveData);
      window.removeEventListener("unicampus:attendance", syncLiveData);
      window.removeEventListener("storage", syncLiveData);
    };
  }, [syncLiveData]);

  const activeDept = useMemo(
    () => (lockedDeptId ? departments.find((d) => d.id === lockedDeptId) : undefined),
    [departments, lockedDeptId]
  );

  const scopedProfiles = useMemo(() => {
    if (isDeptAdmin) {
      if (!lockedDeptId || !activeDept) return [];
      return profiles.filter((p) => p.department_id === activeDept.id);
    }
    if (!activeDept) return profiles;
    return profiles.filter((p) => p.department_id === activeDept.id);
  }, [profiles, activeDept, isDeptAdmin, lockedDeptId]);

  const metrics = useMemo(() => {
    const students = scopedProfiles.filter((p) => p.role === "student").length;
    const faculty = scopedProfiles.filter((p) => p.role === "teacher").length;
    const pending = scopedProfiles.filter(
      (p) => !p.is_approved && p.account_status !== "rejected" && p.account_status !== "suspended"
    ).length;
    const active = scopedProfiles.filter(
      (p) =>
        p.is_approved &&
        p.account_status !== "suspended" &&
        p.account_status !== "rejected" &&
        p.account_status !== "pending"
    ).length;

    const scopedTxns =
      isDeptAdmin && !activeDept
        ? []
        : activeDept
          ? transactions.filter(
              (t) =>
                t.department_name?.trim().toLowerCase() ===
                activeDept.name.trim().toLowerCase()
            )
          : transactions;

    const paidInflow = scopedTxns
      .filter((t) => (t.type === "student_fee" || t.type === "late_fine") && t.status === "Paid")
      .reduce((sum, t) => sum + t.amount, 0);
    const pendingDues = scopedTxns
      .filter(
        (t) =>
          (t.type === "student_fee" || t.type === "late_fine") &&
          (t.status === "Pending" || t.status === "Overdue")
      )
      .reduce((sum, t) => sum + t.amount, 0);
    const totalWages = scopedTxns
      .filter((t) => t.type === "teacher_wage" && t.status === "Paid")
      .reduce((sum, t) => sum + t.amount, 0);

    return {
      totalUsers: scopedProfiles.length,
      students,
      faculty,
      pending,
      active,
      paidInflow,
      pendingDues,
      totalWages,
    };
  }, [scopedProfiles, transactions, activeDept, isDeptAdmin]);

  const departmentDistribution = useMemo(() => {
    const list = isDeptAdmin
      ? activeDept
        ? [activeDept]
        : []
      : activeDept
        ? [activeDept]
        : departments;
    const totalStudents = Math.max(
      1,
      list.reduce(
        (sum, d) =>
          sum + profiles.filter((p) => p.role === "student" && p.department_id === d.id).length,
        0
      )
    );
    return list.map((d) => {
      const count = profiles.filter((p) => p.role === "student" && p.department_id === d.id).length;
      return {
        id: d.id,
        code: d.code,
        name: d.name,
        count,
        pct: Math.round((count / totalStudents) * 100),
      };
    });
  }, [departments, activeDept, profiles, isDeptAdmin]);

  const showColdSkeleton = isHydrating && profiles.length === 0 && departments.length === 0;
  const scopedDeptCount = activeDept ? 1 : departments.length;

  const handleDispatchExpressNotice = (e: React.FormEvent) => {
    e.preventDefault();
    if (!noticeTitle.trim() || !noticeBody.trim()) return;
    const deptId = activeDept?.id ?? (isDeptAdmin ? currentUser?.department_id ?? null : null);
    const deptName =
      activeDept?.name ??
      (isDeptAdmin ? adminDepartmentName || "Department" : "Campus Wide");

    adminService.createNotice({
      title: noticeTitle.trim(),
      body: noticeBody.trim(),
      category: noticeCategory,
      target_role: noticeTargetRole,
      department_id: deptId,
      department_name: deptName,
      attachments: [],
      pinned: noticePinned,
      author_id: currentUser?.id ?? null,
      author_name:
        currentUser?.full_name ||
        (isDeptAdmin ? `${deptName} Admin Office` : "Central Executive Registrar"),
    });
    setNoticeTitle("");
    setNoticeBody("");
    setNoticePinned(false);
    setIsNoticeOpen(false);
    setToastMessage(`Published express notice (${deptName}).`);
  };

  return (
    <div className="w-full space-y-6 pb-8">
      <Toast
        open={Boolean(toastMessage)}
        message={toastMessage ?? ""}
        tone="success"
        durationMs={3500}
        onClose={() => setToastMessage(null)}
      />

      <PageHeader
        title={activeDept ? `${activeDept.name} Overview` : "Campus Overview"}
        description={
          activeDept
            ? `Live summary for ${activeDept.name} (${activeDept.code}) and ${metrics.totalUsers.toLocaleString()} portal ${
                metrics.totalUsers === 1 ? "account" : "accounts"
              }.`
            : `Live summary across ${scopedDeptCount} academic ${
                scopedDeptCount === 1 ? "department" : "departments"
              } and ${metrics.totalUsers.toLocaleString()} portal ${
                metrics.totalUsers === 1 ? "account" : "accounts"
              }.`
        }
        actions={
          <div className="flex flex-wrap items-center gap-2.5">
            <span className="inline-flex items-center gap-1.5 h-9 px-3 rounded-xl bg-surface border border-line text-xs font-medium text-fg-muted">
              <CalendarClock className="w-3.5 h-3.5 text-brand" />
              <span>{ACTIVE_TERM}</span>
            </span>
            <Button
              variant="primary"
              size="sm"
              leftIcon={<Megaphone className="w-3.5 h-3.5" />}
              onClick={() => setIsNoticeOpen(true)}
            >
              Express Notice
            </Button>
            {departments.length > 0 && (
              <Button
                variant="secondary"
                size="sm"
                leftIcon={<Download className="w-3.5 h-3.5" />}
                onClick={() => {
                  const rows: string[][] = [
                    ["Department Code", "Department Name", "Enrolled Students", "Share (%)"],
                    ...departmentDistribution.map((d) => [
                      d.code,
                      d.name,
                      String(d.count),
                      `${d.pct}%`,
                    ]),
                    ["", "", "", ""],
                    ["Summary Metric", "Value", "", ""],
                    ["Total Enrolled Students", String(metrics.students), "", ""],
                    ["Active Faculty Members", String(metrics.faculty), "", ""],
                    ["Pending Approvals", String(metrics.pending), "", ""],
                    ["Collected Revenue (BDT)", String(metrics.paidInflow), "", ""],
                    ["Pending Dues (BDT)", String(metrics.pendingDues), "", ""],
                  ];
                  const csv = rows
                    .map((r) =>
                      r.map((c: string) => `"${String(c ?? "").replace(/"/g, '""')}"`).join(",")
                    )
                    .join("\r\n");
                  const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
                  const url = URL.createObjectURL(blob);
                  const link = document.createElement("a");
                  link.href = url;
                  link.download = `unicampus-executive-summary-${new Date().toISOString().slice(0, 10)}.csv`;
                  document.body.appendChild(link);
                  link.click();
                  document.body.removeChild(link);
                  URL.revokeObjectURL(url);
                  setToastMessage("Downloaded live campus executive summary CSV.");
                }}
              >
                Export Report
              </Button>
            )}
          </div>
        }
      />

      {/* Live 4-Column KPI Row */}
      <MotionStagger className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
        <MotionItem>
        <div className="p-5 rounded-2xl bg-surface border border-line space-y-3 h-full">
          <div className="flex items-center justify-between">
            <span className="text-xs font-medium text-fg-muted">Total Enrolled Students</span>
            <div className="w-9 h-9 rounded-xl bg-brand-soft text-brand flex items-center justify-center">
              <Users className="w-4 h-4" />
            </div>
          </div>
          {showColdSkeleton ? (
            <Skeleton variant="text" className="h-8 w-20" />
          ) : (
            <div className="text-3xl font-semibold text-fg tabular-nums">
              {metrics.students.toLocaleString()}
            </div>
          )}
          <div className="text-xs text-fg-muted">
            {metrics.pending > 0
              ? `${metrics.pending} pending registration ${metrics.pending === 1 ? "request" : "requests"}`
              : "Live from Supabase"}
          </div>
        </div>
        </MotionItem>

        <MotionItem>
        <div className="p-5 rounded-2xl bg-surface border border-line space-y-3 h-full">
          <div className="flex items-center justify-between">
            <span className="text-xs font-medium text-fg-muted">Active Faculty Members</span>
            <div className="w-9 h-9 rounded-xl bg-brand-soft text-brand flex items-center justify-center">
              <Briefcase className="w-4 h-4" />
            </div>
          </div>
          {showColdSkeleton ? (
            <Skeleton variant="text" className="h-8 w-16" />
          ) : (
            <div className="text-3xl font-semibold text-fg tabular-nums">
              {metrics.faculty.toLocaleString()}
            </div>
          )}
          <div className="text-xs text-fg-muted">
            {activeDept
              ? `In ${activeDept.name}`
              : `Across ${scopedDeptCount} academic ${scopedDeptCount === 1 ? "department" : "departments"}`}
          </div>
        </div>
        </MotionItem>

        <MotionItem>
        <div className="p-5 rounded-2xl bg-surface border border-line space-y-3 h-full">
          <div className="flex items-center justify-between">
            <span className="text-xs font-medium text-fg-muted">Active Portal Accounts</span>
            <div className="w-9 h-9 rounded-xl bg-success-light text-success flex items-center justify-center">
              <Activity className="w-4 h-4" />
            </div>
          </div>
          {showColdSkeleton ? (
            <Skeleton variant="text" className="h-8 w-16" />
          ) : (
            <div className="text-3xl font-semibold text-fg tabular-nums">
              {metrics.active.toLocaleString()}
            </div>
          )}
          <div className="text-xs text-fg-muted">
            of {metrics.totalUsers.toLocaleString()} registered{" "}
            {metrics.totalUsers === 1 ? "account" : "accounts"}
          </div>
        </div>
        </MotionItem>

        <MotionItem>
        <div className="p-5 rounded-2xl bg-surface border border-line space-y-3 h-full">
          <div className="flex items-center justify-between">
            <span className="text-xs font-medium text-fg-muted">Tuition &amp; Fee Collections</span>
            <div className="w-9 h-9 rounded-xl bg-brand-soft text-brand flex items-center justify-center">
              <CreditCard className="w-4 h-4" />
            </div>
          </div>
          {showColdSkeleton ? (
            <Skeleton variant="text" className="h-8 w-24" />
          ) : (
            <div className="text-3xl font-semibold text-fg tabular-nums">
              ৳{metrics.paidInflow.toLocaleString()}
            </div>
          )}
          <div className="flex items-center gap-2 text-xs text-fg-muted tabular-nums">
            <span>৳{metrics.pendingDues.toLocaleString()} pending</span>
            <span>·</span>
            <span>৳{metrics.totalWages.toLocaleString()} payroll</span>
          </div>
        </div>
        </MotionItem>
      </MotionStagger>

      {/* Pending Approvals Callout (Only shown when real pending applications exist) */}
      <Collapse open={metrics.pending > 0} suppressStackMargin spacingClassName="pt-6">
        <div className="p-4 rounded-2xl bg-warning-light/60 border border-warning/30 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <Badge variant="warning">{metrics.pending} Pending</Badge>
            <p className="text-xs sm:text-sm font-medium text-fg">
              New student or faculty registration {metrics.pending === 1 ? "dossier is" : "dossiers are"} awaiting verification.
            </p>
          </div>
          <Link
            href="/admin/users"
            className="inline-flex items-center gap-1.5 text-xs font-semibold text-brand hover:underline shrink-0"
          >
            <span>Review Registrations</span>
            <ArrowRight className="w-3.5 h-3.5" />
          </Link>
        </div>
      </Collapse>

      {/* Main 2-Column Content Grid */}
      <MotionSection delay={0.1}>
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Department Enrollment Distribution */}
        <div className="lg:col-span-7 p-6 rounded-2xl bg-surface border border-line flex flex-col justify-between gap-5">
          <div>
            <div className="flex items-center justify-between gap-2 mb-4">
              <div>
                <h2 className="text-sm font-semibold text-fg flex items-center gap-2">
                  <BarChart3 className="w-4 h-4 text-brand" />
                  <span>Department Enrollment Distribution</span>
                </h2>
                <p className="text-xs text-fg-muted mt-0.5">
                  Live student headcount across configured departments
                </p>
              </div>
              <Link
                href="/admin/departments"
                className="text-xs font-semibold text-brand hover:underline shrink-0"
              >
                Manage Departments
              </Link>
            </div>

            {departmentDistribution.length === 0 ? (
              <div className="py-10 text-center space-y-3 border border-dashed border-line rounded-xl bg-surface-2/40">
                <div className="w-10 h-10 rounded-xl bg-brand-soft text-brand flex items-center justify-center mx-auto">
                  <Building2 className="w-5 h-5" />
                </div>
                <div className="space-y-1">
                  <p className="text-sm font-semibold text-fg">No departments configured yet</p>
                  <p className="text-xs text-fg-muted max-w-xs mx-auto">
                    Create your first academic department to start enrolling students and assigning faculty.
                  </p>
                </div>
                <Link
                  href="/admin/departments"
                  className="inline-flex items-center gap-1.5 h-9 px-3.5 rounded-xl bg-brand text-on-brand text-xs font-semibold hover:opacity-95 transition-opacity"
                >
                  <Plus className="w-3.5 h-3.5" />
                  <span>Add Department</span>
                </Link>
              </div>
            ) : (
              <div className="space-y-4">
                {departmentDistribution.map((dept) => (
                  <div key={dept.id} className="space-y-1.5">
                    <div className="flex items-center justify-between text-xs">
                      <span className="font-semibold text-fg">
                        {dept.code}{" "}
                        <span className="font-normal text-fg-muted">({dept.name})</span>
                      </span>
                      <span className="font-semibold text-fg tabular-nums">
                        {dept.count.toLocaleString()}{" "}
                        <span className="text-fg-muted font-normal">({dept.pct}%)</span>
                      </span>
                    </div>
                    <div className="h-2 rounded-full bg-surface-2 overflow-hidden">
                      <div
                        className="h-full rounded-full bg-brand transition-[width] duration-300"
                        style={{ width: `${Math.max(dept.count > 0 ? 4 : 0, dept.pct)}%` }}
                      />
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>

          <div className="pt-3 border-t border-line flex items-center justify-between text-xs text-fg-muted">
            <span>
              {departmentDistribution.length} active{" "}
              {departmentDistribution.length === 1 ? "department" : "departments"}
            </span>
            <span className="inline-flex items-center gap-1 text-success font-medium">
              <CheckCircle2 className="w-3.5 h-3.5" />
              <span>Live Supabase Sync</span>
            </span>
          </div>
        </div>

        {/* Recent Administrative Activity */}
        <div className="lg:col-span-5 p-6 rounded-2xl bg-surface border border-line flex flex-col justify-between gap-4">
          <div>
            <div className="flex items-center justify-between gap-2 mb-4">
              <div>
                <h2 className="text-sm font-semibold text-fg flex items-center gap-2">
                  <ShieldCheck className="w-4 h-4 text-success" />
                  <span>Recent Administrative Activity</span>
                </h2>
                <p className="text-xs text-fg-muted mt-0.5">
                  Approvals, rejections, role updates, and department changes
                </p>
              </div>
            </div>

            {activityLogs.length === 0 ? (
              <div className="py-10 text-center space-y-2 border border-dashed border-line rounded-xl bg-surface-2/40">
                <Database className="w-5 h-5 text-fg-muted mx-auto" />
                <p className="text-sm font-semibold text-fg">No activity logged yet</p>
                <p className="text-xs text-fg-muted max-w-xs mx-auto">
                  Actions such as creating departments or approving registrations will appear here live.
                </p>
              </div>
            ) : (
              <div className="space-y-3">
                {activityLogs.slice(0, 5).map((log) => (
                  <div
                    key={log.id}
                    className="flex items-start gap-3 p-3 rounded-xl bg-surface-2/60 border border-line"
                  >
                    <div className="w-8 h-8 rounded-lg bg-brand-soft text-brand flex items-center justify-center shrink-0 mt-0.5">
                      <Lock className="w-3.5 h-3.5" />
                    </div>
                    <div className="min-w-0 flex-1">
                      <div className="flex items-center justify-between gap-2">
                        <p className="text-xs font-semibold text-fg truncate">{log.title}</p>
                        <span className="text-[11px] text-fg-muted shrink-0 tabular-nums">
                          {log.time}
                        </span>
                      </div>
                      <p className="text-xs text-fg-muted mt-0.5 line-clamp-2">
                        {log.description}
                      </p>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>

          <div className="pt-3 border-t border-line flex items-center justify-between text-xs text-fg-muted">
            <span>Campus Activity Ledger</span>
            <Link
              href="/admin/analytics"
              className="inline-flex items-center gap-1 font-semibold text-brand hover:underline"
            >
              <span>View Analytics</span>
              <ArrowRight className="w-3.5 h-3.5" />
            </Link>
          </div>
        </div>
      </div>
      </MotionSection>

      {/* Attendance Surveillance Alerts (<75%) */}
      <MotionSection delay={0.14}>
        <div className="p-6 rounded-2xl bg-surface border border-line space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h2 className="text-sm font-semibold text-fg flex items-center gap-2">
                <AlertTriangle className="w-4 h-4 text-warning" />
                <span>Attendance Alerts (&lt;75%)</span>
              </h2>
              <p className="text-xs text-fg-muted mt-0.5">
                Courses and students falling below the 75% attendance threshold
              </p>
            </div>
            <Badge variant={attendanceAlerts.length > 0 ? "danger" : "success"}>
              {attendanceAlerts.length > 0
                ? `${attendanceAlerts.length} Flagged`
                : "All Clear"}
            </Badge>
          </div>

          {attendanceAlerts.length === 0 ? (
            <div className="py-8 px-4 text-center space-y-1.5 border border-dashed border-line rounded-xl bg-surface-2/40">
              <CheckCircle2 className="w-5 h-5 text-success mx-auto" />
              <p className="text-sm font-semibold text-fg">
                No attendance deficits (&lt;75%)
              </p>
              <p className="text-xs text-fg-muted max-w-md mx-auto">
                All logged courses and students are currently meeting the 75% attendance requirement.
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
      </MotionSection>

      <Modal
        open={isNoticeOpen}
        onClose={() => setIsNoticeOpen(false)}
        size="md"
        title="Express Notice Broadcast"
        description={
          activeDept
            ? `Publish a live circular to ${activeDept.name} (${activeDept.code})`
            : isDeptAdmin
            ? `Publish a live circular to ${adminDepartmentName || "your department"}`
            : "Publish a live institutional circular across campus portals"
        }
        footer={
          <div className="flex items-center justify-end gap-2.5 w-full">
            <Button variant="secondary" size="sm" onClick={() => setIsNoticeOpen(false)}>
              Cancel
            </Button>
            <Button type="submit" form="admin-express-notice-form" variant="primary" size="sm" leftIcon={<Send className="w-3.5 h-3.5" />}>
              Publish Notice
            </Button>
          </div>
        }
      >
        <form id="admin-express-notice-form" onSubmit={handleDispatchExpressNotice} className="space-y-4">
          <div>
            <label htmlFor="dash-notice-title" className="block text-xs font-semibold text-fg-muted mb-1">
              Notice Headline
            </label>
            <input
              id="dash-notice-title"
              type="text"
              required
              value={noticeTitle}
              onChange={(e) => setNoticeTitle(e.target.value)}
              placeholder="e.g. Semester Advising Deadline Extended"
              className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-canvas border border-line text-fg placeholder:text-fg-muted text-xs focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label htmlFor="dash-notice-category" className="block text-xs font-semibold text-fg-muted mb-1">
                Category
              </label>
              <Select
                id="dash-notice-category"
                ariaLabel="Notice category"
                value={noticeCategory}
                onChange={setNoticeCategory}
                options={[
                  { value: "Academics", label: "Academics" },
                  { value: "Exams", label: "Exams" },
                  { value: "Administrative", label: "Administrative" },
                  { value: "Events", label: "Events" },
                  { value: "Emergency", label: "Emergency" },
                ]}
                variant="surface2"
              />
            </div>

            <div>
              <label htmlFor="dash-notice-audience" className="block text-xs font-semibold text-fg-muted mb-1">
                Target Audience
              </label>
              <Select
                id="dash-notice-audience"
                ariaLabel="Target audience"
                value={noticeTargetRole}
                onChange={(v) => setNoticeTargetRole(v as NoticeTargetRole)}
                options={[
                  {
                    value: "all",
                    label: activeDept
                      ? `Everyone (${activeDept.code})`
                      : isDeptAdmin
                      ? `Everyone (${adminDepartmentName || "Department"})`
                      : "Everyone (All Campus)",
                  },
                  { value: "student", label: "Students Only" },
                  { value: "teacher", label: "Faculty Only" },
                ]}
                variant="surface2"
              />
            </div>
          </div>

          <label
            htmlFor="dash-notice-pinned"
            className="flex items-center gap-2 min-h-[44px] p-2.5 rounded-xl bg-canvas border border-line cursor-pointer"
          >
            <input
              id="dash-notice-pinned"
              type="checkbox"
              checked={noticePinned}
              onChange={(e) => setNoticePinned(e.target.checked)}
              className="rounded border-line bg-canvas text-brand focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            />
            <span className="text-xs font-semibold text-fg flex items-center gap-1.5">
              <Pin className="w-3.5 h-3.5 text-warning" /> Pin announcement to top
            </span>
          </label>

          <div>
            <label htmlFor="dash-notice-body" className="block text-xs font-semibold text-fg-muted mb-1">
              Message Body
            </label>
            <textarea
              id="dash-notice-body"
              rows={4}
              required
              value={noticeBody}
              onChange={(e) => setNoticeBody(e.target.value)}
              placeholder="Enter notice announcement details..."
              className="w-full px-3.5 py-2.5 rounded-xl bg-canvas border border-line text-fg placeholder:text-fg-muted text-xs focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 resize-none"
            />
          </div>
        </form>
      </Modal>
    </div>
  );
}
