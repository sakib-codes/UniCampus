"use client";

import React, { Suspense, useCallback, useEffect, useMemo, useState } from "react";
import Link from "next/link";
import { useSearchParams } from "next/navigation";
import {
  AlertTriangle,
  ArrowLeft,
  BookOpen,
  CalendarCheck2,
  ChevronDown,
  ChevronUp,
  ClipboardCheck,
  Download,
  FilterX,
  RotateCcw,
  Search,
  X,
} from "lucide-react";
import {
  Badge,
  Button,
  Collapse,
  EmptyState,
  Modal,
  PageHeader,
  Select,
  Tabs,
} from "@/components/ui";
import { Skeleton } from "@/components/ui/Skeleton";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { adminService } from "@/lib/services/adminService";
import {
  supabaseSyncBridge,
  type SyncAttendanceRecordRow,
} from "@/lib/supabase/syncBridge";
import type { Department, Profile, Subject } from "@/types/admin";

interface EnrichedAttendanceLog {
  id: string;
  sessionId: string;
  courseCode: string;
  courseTitle: string;
  section: string;
  departmentId: string;
  departmentCode: string;
  dateLabel: string;
  timeLabel: string;
  studentProfileId: string;
  studentId: string;
  studentName: string;
  status: "present" | "late" | "absent" | "excused";
  method: string;
  sortKey: string;
}

interface StudentSubjectSummary {
  studentKey: string;
  studentName: string;
  studentId: string;
  present: number;
  late: number;
  excused: number;
  absent: number;
  total: number;
  attended: number;
  pct: number;
  logs: EnrichedAttendanceLog[];
}

interface SubjectGroup {
  key: string;
  courseCode: string;
  courseTitle: string;
  section: string;
  departmentCode: string;
  totalLogs: number;
  attendedLogs: number;
  distinctSessions: number;
  pct: number;
  atRiskCount: number;
  students: StudentSubjectSummary[];
}

function statusBadgeVariant(
  status: EnrichedAttendanceLog["status"]
): "success" | "warning" | "danger" | "brand" {
  if (status === "present") return "success";
  if (status === "excused") return "brand";
  if (status === "late") return "warning";
  return "danger";
}

function rateBadgeVariant(pct: number): "success" | "warning" | "danger" {
  if (pct >= 75) return "success";
  if (pct >= 60) return "warning";
  return "danger";
}

function AttendanceLogsContent() {
  const searchParams = useSearchParams();
  const { currentUser, isDeptAdmin, effectiveDeptId } = useAdminAuth();

  const deptParam = searchParams.get("dept") || "";
  const lockedDeptId = isDeptAdmin ? currentUser?.department_id || "" : "";

  const [selectedDeptId, setSelectedDeptId] = useState<string>(() => {
    if (isDeptAdmin) return currentUser?.department_id || "";
    if (deptParam) return deptParam;
    if (effectiveDeptId && effectiveDeptId !== "all") return effectiveDeptId;
    return "all";
  });
  const [searchQuery, setSearchQuery] = useState("");
  const [statusFilter, setStatusFilter] = useState<
    "all" | "present" | "late" | "absent" | "excused"
  >("all");
  const [viewMode, setViewMode] = useState<"subject" | "logs">("subject");
  const [expandedKeys, setExpandedKeys] = useState<Record<string, boolean>>({});
  const [autoExpanded, setAutoExpanded] = useState(false);

  const [isLoading, setIsLoading] = useState(true);
  const [isRefreshing, setIsRefreshing] = useState(false);
  const [rawRecords, setRawRecords] = useState<SyncAttendanceRecordRow[]>([]);
  const [profiles, setProfiles] = useState<Profile[]>([]);
  const [departments, setDepartments] = useState<Department[]>([]);
  const [subjects, setSubjects] = useState<Subject[]>([]);

  const [selectedHistory, setSelectedHistory] = useState<{
    subject: SubjectGroup;
    student: StudentSubjectSummary;
  } | null>(null);

  const activeScopeDeptId = isDeptAdmin ? lockedDeptId : selectedDeptId;

  const fetchData = useCallback(
    async (manual = false) => {
      if (manual) setIsRefreshing(true);
      try {
        await adminService.hydrateFromSupabase(manual);
        const allProfiles = adminService.getProfiles();
        const allDepts = adminService.getDepartments();
        const allSubjects = adminService.getSubjects();
        setProfiles(allProfiles);
        setDepartments(allDepts);
        setSubjects(allSubjects);

        if (isDeptAdmin && !lockedDeptId) {
          setRawRecords([]);
          return;
        }

        const records = await supabaseSyncBridge.fetchAttendanceRecords({
          departmentId:
            isDeptAdmin && lockedDeptId ? lockedDeptId : undefined,
          limit: 2000,
        });
        setRawRecords(records);
      } finally {
        setIsLoading(false);
        setIsRefreshing(false);
      }
    },
    [isDeptAdmin, lockedDeptId]
  );

  useEffect(() => {
    queueMicrotask(() => {
      void fetchData(false);
    });
    const onAttendance = () => {
      void fetchData(false);
    };
    window.addEventListener("unicampus:attendance", onAttendance);
    return () => {
      window.removeEventListener("unicampus:attendance", onAttendance);
    };
  }, [fetchData]);

  const enrichedLogs = useMemo<EnrichedAttendanceLog[]>(() => {
    const deptById = new Map(departments.map((d) => [d.id, d]));
    const profileById = new Map(profiles.map((p) => [p.id, p]));
    const subjectByCode = new Map(
      subjects.map((s) => [s.code.trim().toUpperCase(), s])
    );

    const out: EnrichedAttendanceLog[] = [];
    for (const rec of rawRecords) {
      if (rec.status === "unscanned") continue;
      const status = rec.status as EnrichedAttendanceLog["status"];
      if (
        status !== "present" &&
        status !== "late" &&
        status !== "absent" &&
        status !== "excused"
      ) {
        continue;
      }

      const courseCode = (rec.courseCode || "").trim().toUpperCase();
      if (!courseCode) continue;

      const profile = profileById.get(rec.studentProfileId);
      const subject = subjectByCode.get(courseCode);

      const resolvedDeptId =
        rec.departmentId ||
        profile?.department_id ||
        subject?.department_id ||
        "";

      if (isDeptAdmin && (!lockedDeptId || resolvedDeptId !== lockedDeptId)) {
        continue;
      }

      const dept = deptById.get(resolvedDeptId);
      const dateLabel = (rec.dateStr || rec.attendanceDate || "—").trim();
      const timeLabel =
        rec.checkInTime && rec.checkInTime !== "--:--:--"
          ? rec.checkInTime
          : "—";

      out.push({
        id: rec.id,
        sessionId: rec.sessionId,
        courseCode,
        courseTitle: rec.courseTitle || subject?.title || courseCode,
        section: rec.section || "Section A",
        departmentId: resolvedDeptId,
        departmentCode: dept?.code || "GEN",
        dateLabel,
        timeLabel,
        studentProfileId: rec.studentProfileId,
        studentId:
          rec.studentId ||
          profile?.student_id ||
          rec.studentProfileId.slice(0, 8),
        studentName: rec.studentName || profile?.full_name || "Student",
        status,
        method: (rec.checkInMethod || "--").toUpperCase(),
        sortKey: rec.checkedInAt || rec.attendanceDate || dateLabel,
      });
    }

    out.sort((a, b) => b.sortKey.localeCompare(a.sortKey));
    return out;
  }, [rawRecords, departments, profiles, subjects, isDeptAdmin, lockedDeptId]);

  const filteredLogs = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return enrichedLogs.filter((log) => {
      if (
        !isDeptAdmin &&
        activeScopeDeptId !== "all" &&
        log.departmentId !== activeScopeDeptId
      ) {
        return false;
      }
      if (statusFilter !== "all" && log.status !== statusFilter) {
        return false;
      }
      if (q) {
        const hay =
          `${log.courseCode} ${log.courseTitle} ${log.section} ${log.studentName} ${log.studentId} ${log.departmentCode}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  }, [enrichedLogs, isDeptAdmin, activeScopeDeptId, statusFilter, searchQuery]);

  const subjectGroups = useMemo<SubjectGroup[]>(() => {
    const map = new Map<
      string,
      {
        key: string;
        courseCode: string;
        courseTitle: string;
        section: string;
        departmentCode: string;
        logs: EnrichedAttendanceLog[];
        sessions: Set<string>;
        studentsMap: Map<string, StudentSubjectSummary>;
      }
    >();

    for (const log of filteredLogs) {
      const key = `${log.courseCode}::${log.section}`;
      let group = map.get(key);
      if (!group) {
        group = {
          key,
          courseCode: log.courseCode,
          courseTitle: log.courseTitle,
          section: log.section,
          departmentCode: log.departmentCode,
          logs: [],
          sessions: new Set(),
          studentsMap: new Map(),
        };
        map.set(key, group);
      }
      group.logs.push(log);
      group.sessions.add(`${log.dateLabel}::${log.section}`);

      const skey = log.studentProfileId || log.studentId;
      let st = group.studentsMap.get(skey);
      if (!st) {
        st = {
          studentKey: skey,
          studentName: log.studentName,
          studentId: log.studentId,
          present: 0,
          late: 0,
          excused: 0,
          absent: 0,
          total: 0,
          attended: 0,
          pct: 0,
          logs: [],
        };
        group.studentsMap.set(skey, st);
      }
      st.logs.push(log);
      st.total += 1;
      if (log.status === "present") {
        st.present += 1;
        st.attended += 1;
      } else if (log.status === "late") {
        st.late += 1;
        st.attended += 1;
      } else if (log.status === "excused") {
        st.excused += 1;
        st.attended += 1;
      } else {
        st.absent += 1;
      }
    }

    return Array.from(map.values())
      .map((g) => {
        const students = Array.from(g.studentsMap.values())
          .map((s) => ({
            ...s,
            pct: s.total > 0 ? Math.round((s.attended / s.total) * 100) : 0,
          }))
          .sort((a, b) => a.pct - b.pct);
        const totalLogs = g.logs.length;
        const attendedLogs = g.logs.filter(
          (l) =>
            l.status === "present" ||
            l.status === "late" ||
            l.status === "excused"
        ).length;
        return {
          key: g.key,
          courseCode: g.courseCode,
          courseTitle: g.courseTitle,
          section: g.section,
          departmentCode: g.departmentCode,
          totalLogs,
          attendedLogs,
          distinctSessions: g.sessions.size,
          pct: totalLogs > 0 ? Number(((attendedLogs / totalLogs) * 100).toFixed(1)) : 0,
          atRiskCount: students.filter((s) => s.total > 0 && s.pct < 75).length,
          students,
        };
      })
      .sort((a, b) => a.courseCode.localeCompare(b.courseCode));
  }, [filteredLogs]);

  useEffect(() => {
    if (autoExpanded || subjectGroups.length === 0) return;
    const next: Record<string, boolean> = {};
    if (subjectGroups.length <= 5) {
      for (const s of subjectGroups) next[s.key] = true;
    } else {
      next[subjectGroups[0].key] = true;
    }
    queueMicrotask(() => {
      setExpandedKeys(next);
      setAutoExpanded(true);
    });
  }, [subjectGroups, autoExpanded]);

  const kpis = useMemo(() => {
    const total = filteredLogs.length;
    const attended = filteredLogs.filter(
      (l) =>
        l.status === "present" ||
        l.status === "late" ||
        l.status === "excused"
    ).length;
    const avgPct = total > 0 ? `${((attended / total) * 100).toFixed(1)}%` : "—";
    const atRisk = subjectGroups.reduce((sum, g) => sum + g.atRiskCount, 0);
    return { total, avgPct, subjects: subjectGroups.length, atRisk };
  }, [filteredLogs, subjectGroups]);

  const hasActiveFilters =
    searchQuery.trim().length > 0 ||
    statusFilter !== "all" ||
    (!isDeptAdmin && selectedDeptId !== "all");

  const clearFilters = () => {
    setSearchQuery("");
    setStatusFilter("all");
    if (!isDeptAdmin) setSelectedDeptId("all");
  };

  const lockedDeptName = useMemo(() => {
    if (!isDeptAdmin) return "";
    return (
      departments.find((d) => d.id === lockedDeptId)?.name ||
      currentUser?.department_name ||
      "Assigned Department"
    );
  }, [isDeptAdmin, departments, lockedDeptId, currentUser?.department_name]);

  const deptOptions = useMemo(
    () => [
      { value: "all", label: "All Departments" },
      ...departments.map((d) => ({
        value: d.id,
        label: `${d.code} — ${d.name}`,
      })),
    ],
    [departments]
  );

  const handleExportCsv = () => {
    const headers = [
      "Date",
      "Time",
      "Course Code",
      "Course Title",
      "Section",
      "Department",
      "Student ID",
      "Student Name",
      "Method",
      "Status",
    ];
    const rows = filteredLogs.map((l) => [
      l.dateLabel,
      l.timeLabel,
      l.courseCode,
      l.courseTitle,
      l.section,
      l.departmentCode,
      l.studentId,
      l.studentName,
      l.method,
      l.status.toUpperCase(),
    ]);
    const csv = [headers, ...rows]
      .map((r) => r.map((v) => `"${String(v).replace(/"/g, '""')}"`).join(","))
      .join("\r\n");
    const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `unicampus-attendance-logs-${new Date().toISOString().slice(0, 10)}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
  };

  return (
    <div className="w-full space-y-6 pb-8">
      <div className="space-y-3">
        <Link
          href="/admin/analytics"
          className="inline-flex items-center gap-1.5 text-xs font-medium text-fg-muted hover:text-fg transition-colors"
        >
          <ArrowLeft className="w-3.5 h-3.5" />
          <span>Back to Analytics &amp; Reports</span>
        </Link>

        <PageHeader
          title="Attendance Logs & Subject Breakdown"
          description={
            isDeptAdmin
              ? `Real-time subject and student attendance records scoped to ${lockedDeptName}.`
              : "Inspect real-time subject-wise attendance rates and student check-in histories across departments."
          }
          actions={
            <div className="flex items-center gap-2">
              {isDeptAdmin && <Badge variant="brand">{lockedDeptName}</Badge>}
              <Button
                type="button"
                variant="secondary"
                size="md"
                leftIcon={<Download className="w-4 h-4" />}
                disabled={filteredLogs.length === 0}
                onClick={handleExportCsv}
                className="h-10 rounded-xl"
              >
                Export CSV
              </Button>
              <button
                type="button"
                onClick={() => void fetchData(true)}
                disabled={isRefreshing}
                aria-label="Refresh attendance logs"
                className="w-10 h-10 rounded-xl bg-surface border border-line inline-flex items-center justify-center text-fg-muted hover:text-fg transition-colors cursor-pointer disabled:opacity-50"
              >
                <RotateCcw
                  className={`w-4 h-4 ${isRefreshing ? "animate-spin" : ""}`}
                />
              </button>
            </div>
          }
        />
      </div>

      {/* KPI Strip */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        {[
          {
            label: "Overall Attendance",
            value: kpis.avgPct,
            icon: CalendarCheck2,
            tone: "bg-brand-soft text-brand",
          },
          {
            label: "Verified Logs",
            value: kpis.total.toLocaleString(),
            icon: ClipboardCheck,
            tone: "bg-success-light text-success",
          },
          {
            label: "Subjects Tracked",
            value: kpis.subjects.toLocaleString(),
            icon: BookOpen,
            tone: "bg-brand-soft text-brand",
          },
          {
            label: "At-Risk (<75%)",
            value: kpis.atRisk.toLocaleString(),
            icon: AlertTriangle,
            tone:
              kpis.atRisk > 0
                ? "bg-danger-light text-danger"
                : "bg-success-light text-success",
          },
        ].map((card) => {
          const Icon = card.icon;
          return (
            <div
              key={card.label}
              className="p-4 sm:p-5 rounded-2xl bg-surface border border-line space-y-3"
            >
              <div
                className={`w-8 h-8 rounded-lg flex items-center justify-center ${card.tone}`}
              >
                <Icon className="w-4 h-4" />
              </div>
              <div>
                {isLoading ? (
                  <Skeleton variant="text" className="h-7 w-16 mb-1" />
                ) : (
                  <div className="text-2xl font-semibold text-fg tabular-nums">
                    {card.value}
                  </div>
                )}
                <div className="text-xs text-fg-muted mt-0.5">{card.label}</div>
              </div>
            </div>
          );
        })}
      </div>

      {/* Filter & View Bar */}
      <div className="p-4 rounded-2xl bg-surface border border-line space-y-3">
        <div className="flex flex-col lg:flex-row lg:items-center gap-3">
          <div className="relative flex-1 min-w-0">
            <Search className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
            <input
              type="text"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Search student, ID, or course…"
              className="w-full h-11 pl-10 pr-9 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
            {searchQuery && (
              <button
                type="button"
                aria-label="Clear search"
                onClick={() => setSearchQuery("")}
                className="absolute right-2.5 top-1/2 -translate-y-1/2 w-7 h-7 rounded-lg inline-flex items-center justify-center text-fg-muted hover:text-fg hover:bg-surface transition-colors cursor-pointer"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>

          {!isDeptAdmin && departments.length > 0 && (
            <div className="w-full lg:w-64 shrink-0">
              <Select
                value={selectedDeptId}
                onChange={setSelectedDeptId}
                options={deptOptions}
                ariaLabel="Filter by department"
                size="md"
              />
            </div>
          )}

          <div className="shrink-0">
            <Tabs
              tabs={[
                { id: "subject" as const, label: `By Subject (${subjectGroups.length})` },
                { id: "logs" as const, label: `Chronological (${filteredLogs.length})` },
              ]}
              value={viewMode}
              onChange={setViewMode}
              layoutId="attendance-logs-view-mode"
              size="sm"
              ariaLabel="Attendance view mode"
            />
          </div>
        </div>

        <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
          <div className="flex flex-wrap items-center gap-1.5">
            {(["all", "present", "late", "absent", "excused"] as const).map(
              (st) => {
                const active = statusFilter === st;
                const label =
                  st === "all"
                    ? "All Statuses"
                    : st.charAt(0).toUpperCase() + st.slice(1);
                return (
                  <button
                    key={st}
                    type="button"
                    onClick={() => setStatusFilter(st)}
                    className={`min-h-[36px] px-3 rounded-lg text-xs font-medium border transition-colors cursor-pointer ${
                      active
                        ? "bg-fg text-canvas border-fg"
                        : "bg-surface-2 text-fg-muted border-line hover:text-fg"
                    }`}
                  >
                    {label}
                  </button>
                );
              }
            )}
          </div>

          {hasActiveFilters && (
            <button
              type="button"
              onClick={clearFilters}
              className="inline-flex items-center gap-1 text-xs font-medium text-brand hover:underline cursor-pointer"
            >
              <FilterX className="w-3.5 h-3.5" />
              <span>Clear filters</span>
            </button>
          )}
        </div>
      </div>

      {/* Main Content */}
      {isLoading ? (
        <div className="space-y-4">
          <Skeleton variant="rect" className="h-44 w-full" />
          <Skeleton variant="rect" className="h-44 w-full" />
        </div>
      ) : filteredLogs.length === 0 ? (
        <div className="rounded-2xl bg-surface border border-line">
          <EmptyState
            icon={
              hasActiveFilters ? (
                <FilterX className="w-5 h-5" />
              ) : (
                <CalendarCheck2 className="w-5 h-5" />
              )
            }
            title={
              enrichedLogs.length > 0 && hasActiveFilters
                ? "No attendance logs match your filters"
                : "No attendance logs recorded yet"
            }
            description={
              enrichedLogs.length > 0 && hasActiveFilters
                ? "Try adjusting your search query, department scope, or status filter."
                : "Verified check-ins recorded during faculty attendance sessions will appear here automatically."
            }
            action={
              enrichedLogs.length > 0 && hasActiveFilters ? (
                <Button variant="primary" size="md" onClick={clearFilters}>
                  Clear filters
                </Button>
              ) : undefined
            }
          />
        </div>
      ) : viewMode === "subject" ? (
        <div className="space-y-4">
          {subjectGroups.map((subject) => {
            const isOpen = Boolean(expandedKeys[subject.key]);
            return (
              <div
                key={subject.key}
                className="rounded-2xl bg-surface border border-line overflow-hidden"
              >
                <button
                  type="button"
                  onClick={() =>
                    setExpandedKeys((prev) => ({
                      ...prev,
                      [subject.key]: !prev[subject.key],
                    }))
                  }
                  className="w-full p-5 flex flex-col sm:flex-row sm:items-center justify-between gap-4 text-left hover:bg-surface-2/40 transition-colors cursor-pointer"
                >
                  <div className="space-y-1 min-w-0">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="font-mono text-xs font-semibold text-brand bg-brand-soft border border-brand/25 px-2 py-0.5 rounded-md">
                        {subject.courseCode}
                      </span>
                      <Badge variant="neutral">{subject.departmentCode}</Badge>
                      <span className="text-xs text-fg-muted">
                        {subject.section}
                      </span>
                      {subject.atRiskCount > 0 && (
                        <Badge variant="danger">
                          {subject.atRiskCount} At-Risk
                        </Badge>
                      )}
                    </div>
                    <h3 className="text-base font-semibold text-fg truncate">
                      {subject.courseTitle}
                    </h3>
                    <p className="text-xs text-fg-muted tabular-nums">
                      {subject.students.length}{" "}
                      {subject.students.length === 1 ? "student" : "students"} •{" "}
                      {subject.distinctSessions}{" "}
                      {subject.distinctSessions === 1 ? "session" : "sessions"} •{" "}
                      {subject.totalLogs} verified logs
                    </p>
                  </div>

                  <div className="flex items-center gap-4 shrink-0">
                    <div className="w-28 hidden sm:block">
                      <div className="h-1.5 rounded-full bg-surface-2 overflow-hidden">
                        <div
                          className={`h-full rounded-full ${
                            subject.pct >= 75
                              ? "bg-success"
                              : subject.pct >= 60
                                ? "bg-warning"
                                : "bg-danger"
                          }`}
                          style={{ width: `${Math.min(100, Math.max(0, subject.pct))}%` }}
                        />
                      </div>
                    </div>
                    <Badge variant={rateBadgeVariant(subject.pct)}>
                      {subject.pct}%
                    </Badge>
                    {isOpen ? (
                      <ChevronUp className="w-4 h-4 text-fg-muted" />
                    ) : (
                      <ChevronDown className="w-4 h-4 text-fg-muted" />
                    )}
                  </div>
                </button>

                <Collapse open={isOpen}>
                  <div className="border-t border-line">
                    {/* Desktop Table */}
                    <div className="hidden md:block overflow-x-auto">
                      <table className="w-full text-left text-xs">
                        <thead className="bg-surface-2/60 border-b border-line text-fg-muted">
                          <tr>
                            <th className="py-2.5 px-5 font-semibold">Student</th>
                            <th className="py-2.5 px-3 font-semibold">Academic ID</th>
                            <th className="py-2.5 px-3 font-semibold text-right">Present</th>
                            <th className="py-2.5 px-3 font-semibold text-right">Late</th>
                            <th className="py-2.5 px-3 font-semibold text-right">Excused</th>
                            <th className="py-2.5 px-3 font-semibold text-right">Absent</th>
                            <th className="py-2.5 px-3 font-semibold text-right">Rate</th>
                            <th className="py-2.5 px-5 font-semibold text-right">History</th>
                          </tr>
                        </thead>
                        <tbody className="divide-y divide-line">
                          {subject.students.map((st) => (
                            <tr
                              key={st.studentKey}
                              className="hover:bg-surface-2/30 transition-colors"
                            >
                              <td className="py-3 px-5 font-medium text-fg">
                                {st.studentName}
                              </td>
                              <td className="py-3 px-3 font-mono text-fg-muted">
                                {st.studentId}
                              </td>
                              <td className="py-3 px-3 text-right tabular-nums text-success font-medium">
                                {st.present}
                              </td>
                              <td className="py-3 px-3 text-right tabular-nums text-warning font-medium">
                                {st.late}
                              </td>
                              <td className="py-3 px-3 text-right tabular-nums text-brand font-medium">
                                {st.excused}
                              </td>
                              <td className="py-3 px-3 text-right tabular-nums text-danger font-medium">
                                {st.absent}
                              </td>
                              <td className="py-3 px-3 text-right">
                                <Badge variant={rateBadgeVariant(st.pct)}>
                                  {st.pct}%
                                </Badge>
                              </td>
                              <td className="py-3 px-5 text-right">
                                <Button
                                  type="button"
                                  variant="secondary"
                                  size="sm"
                                  onClick={() =>
                                    setSelectedHistory({ subject, student: st })
                                  }
                                  className="h-8 rounded-lg"
                                >
                                  Logs ({st.total})
                                </Button>
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>

                    {/* Mobile Cards */}
                    <div className="md:hidden divide-y divide-line">
                      {subject.students.map((st) => (
                        <button
                          key={st.studentKey}
                          type="button"
                          onClick={() =>
                            setSelectedHistory({ subject, student: st })
                          }
                          className="w-full p-4 flex items-center justify-between gap-3 text-left hover:bg-surface-2/40 transition-colors cursor-pointer"
                        >
                          <div className="min-w-0">
                            <div className="text-sm font-semibold text-fg truncate">
                              {st.studentName}
                            </div>
                            <div className="text-xs font-mono text-fg-muted truncate">
                              {st.studentId} • {st.attended}/{st.total} attended
                            </div>
                          </div>
                          <Badge variant={rateBadgeVariant(st.pct)}>
                            {st.pct}%
                          </Badge>
                        </button>
                      ))}
                    </div>
                  </div>
                </Collapse>
              </div>
            );
          })}
        </div>
      ) : (
        <div className="rounded-2xl bg-surface border border-line overflow-hidden">
          <div className="hidden md:block overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="bg-surface-2/60 border-b border-line text-fg-muted">
                <tr>
                  <th className="py-3 px-5 font-semibold">Date &amp; Time</th>
                  <th className="py-3 px-3 font-semibold">Student</th>
                  <th className="py-3 px-3 font-semibold">Subject</th>
                  <th className="py-3 px-3 font-semibold">Dept</th>
                  <th className="py-3 px-3 font-semibold">Method</th>
                  <th className="py-3 px-5 font-semibold text-right">Status</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-line">
                {filteredLogs.map((log) => (
                  <tr
                    key={log.id}
                    className="hover:bg-surface-2/30 transition-colors"
                  >
                    <td className="py-3 px-5 tabular-nums text-fg">
                      <div className="font-medium">{log.dateLabel}</div>
                      <div className="text-fg-muted">{log.timeLabel}</div>
                    </td>
                    <td className="py-3 px-3">
                      <div className="font-medium text-fg">{log.studentName}</div>
                      <div className="font-mono text-fg-muted">{log.studentId}</div>
                    </td>
                    <td className="py-3 px-3">
                      <div className="font-mono font-semibold text-brand">
                        {log.courseCode}
                      </div>
                      <div className="text-fg-muted truncate max-w-[220px]">
                        {log.section} • {log.courseTitle}
                      </div>
                    </td>
                    <td className="py-3 px-3">
                      <Badge variant="neutral">{log.departmentCode}</Badge>
                    </td>
                    <td className="py-3 px-3 font-mono text-fg-muted">
                      {log.method}
                    </td>
                    <td className="py-3 px-5 text-right">
                      <Badge variant={statusBadgeVariant(log.status)}>
                        {log.status.toUpperCase()}
                      </Badge>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <div className="md:hidden divide-y divide-line">
            {filteredLogs.map((log) => (
              <div key={log.id} className="p-4 flex items-start justify-between gap-3">
                <div className="min-w-0 space-y-0.5">
                  <div className="text-sm font-semibold text-fg truncate">
                    {log.studentName}
                  </div>
                  <div className="text-xs font-mono text-brand truncate">
                    {log.courseCode} • {log.section} • {log.departmentCode}
                  </div>
                  <div className="text-xs text-fg-muted tabular-nums">
                    {log.dateLabel} at {log.timeLabel} • {log.method}
                  </div>
                </div>
                <Badge variant={statusBadgeVariant(log.status)}>
                  {log.status.toUpperCase()}
                </Badge>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Student Check-in History Modal (always mounted for Framer Motion exit lifecycle) */}
      <Modal
        open={Boolean(selectedHistory)}
        onClose={() => setSelectedHistory(null)}
        size="lg"
        title={
          selectedHistory
            ? `${selectedHistory.student.studentName} — Check-In History`
            : "Check-In History"
        }
        description={
          selectedHistory
            ? `${selectedHistory.student.studentId} • ${selectedHistory.subject.courseCode} (${selectedHistory.subject.section})`
            : undefined
        }
      >
        {selectedHistory && (
          <div className="space-y-4">
            <div className="flex flex-wrap items-center gap-2">
              <Badge variant={rateBadgeVariant(selectedHistory.student.pct)}>
                Rate: {selectedHistory.student.pct}%
              </Badge>
              <Badge variant="success">
                Present: {selectedHistory.student.present}
              </Badge>
              <Badge variant="warning">
                Late: {selectedHistory.student.late}
              </Badge>
              <Badge variant="brand">
                Excused: {selectedHistory.student.excused}
              </Badge>
              <Badge variant="danger">
                Absent: {selectedHistory.student.absent}
              </Badge>
            </div>

            <div className="border border-line rounded-xl overflow-hidden max-h-[55dvh] overflow-y-auto divide-y divide-line">
              {selectedHistory.student.logs.map((log) => (
                <div
                  key={log.id}
                  className="p-3.5 flex items-center justify-between gap-3 text-xs"
                >
                  <div className="min-w-0">
                    <div className="font-semibold text-fg tabular-nums">
                      {log.dateLabel}
                    </div>
                    <div className="text-fg-muted tabular-nums">
                      Check-in: {log.timeLabel} • Method: {log.method}
                    </div>
                  </div>
                  <Badge variant={statusBadgeVariant(log.status)}>
                    {log.status.toUpperCase()}
                  </Badge>
                </div>
              ))}
            </div>
          </div>
        )}
      </Modal>
    </div>
  );
}

export default function AdminAttendanceLogsPage() {
  return (
    <Suspense
      fallback={
        <div className="w-full space-y-6 pb-8">
          <Skeleton variant="text" className="h-8 w-64" />
          <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
            <Skeleton variant="rect" className="h-28" />
            <Skeleton variant="rect" className="h-28" />
            <Skeleton variant="rect" className="h-28" />
            <Skeleton variant="rect" className="h-28" />
          </div>
          <Skeleton variant="rect" className="h-56" />
        </div>
      }
    >
      <AttendanceLogsContent />
    </Suspense>
  );
}
