"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import { ArrowLeftRight, CheckCircle2, Clock, XCircle } from "lucide-react";
import { Badge, Button, EmptyState, Tabs } from "@/components/ui";
import type { ToastTone } from "@/components/ui/Toast";
import { getSupabaseClient } from "@/lib/supabase/client";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { Profile, SectionSwapRequest } from "@/types/admin";

interface SectionSwapRequestsPanelProps {
  mode: "teacher" | "admin";
  currentUser: Profile | null;
  isDemoMode: boolean;
  teacherCourseCodes?: string[];
  departmentId?: string | null;
  isDeptAdmin?: boolean;
  maintenanceLocked?: boolean;
  onNotify?: (message: string, tone?: ToastTone) => void;
}

const DEMO_SWAP_REQUESTS: SectionSwapRequest[] = [
  {
    id: "demo-swap-1",
    student_profile_id: "demo-student-1",
    student_id: "211-15-4424",
    student_name: "Sakib Ahmed",
    department_id: "dept-cse",
    course_code: "CSE-3101",
    current_section: "Section A",
    requested_slot: "Tuesday 10:45 AM – 12:15 PM (Section B)",
    reason: "Overlaps with compulsory Software Engineering Lab briefing.",
    status: "pending",
    reviewed_by: null,
    reviewer_note: null,
    reviewed_at: null,
    created_at: new Date(Date.now() - 3600 * 1000 * 3).toISOString(),
    updated_at: new Date(Date.now() - 3600 * 1000 * 3).toISOString(),
  },
];

export function SectionSwapRequestsPanel({
  mode,
  currentUser,
  isDemoMode,
  teacherCourseCodes = [],
  departmentId = null,
  isDeptAdmin = false,
  maintenanceLocked = false,
  onNotify,
}: SectionSwapRequestsPanelProps) {
  const isLive = !isDemoMode && supabaseSyncBridge.isLive();
  const [requests, setRequests] = useState<SectionSwapRequest[]>(() =>
    isLive ? [] : DEMO_SWAP_REQUESTS
  );
  const [filterTab, setFilterTab] = useState<string>("pending");
  const [notesById, setNotesById] = useState<Record<string, string>>({});
  const [processingId, setProcessingId] = useState<string | null>(null);
  const [loading, setLoading] = useState<boolean>(isLive);

  const loadRequests = useCallback(async () => {
    if (!isLive) {
      setLoading(false);
      return;
    }
    try {
      const rows = await supabaseSyncBridge.fetchSectionSwapRequests(
        mode === "admin" && isDeptAdmin && departmentId
          ? { departmentId }
          : undefined
      );
      setRequests(rows);
    } finally {
      setLoading(false);
    }
  }, [departmentId, isDeptAdmin, isLive, mode]);

  useEffect(() => {
    queueMicrotask(() => {
      void loadRequests();
    });
    if (!isLive) return;
    const client = getSupabaseClient();
    if (!client) return;

    const channel = client
      .channel(`unicampus-swap-requests-${mode}-${currentUser?.id || "staff"}`)
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "section_swap_requests" },
        () => {
          void loadRequests();
        }
      )
      .subscribe();

    return () => {
      void client.removeChannel(channel);
    };
  }, [currentUser?.id, isLive, loadRequests, mode]);

  const scopedRequests = useMemo(() => {
    const normalizedTeacherCourses = new Set(
      teacherCourseCodes.map((c) => c.trim().toUpperCase()).filter(Boolean)
    );
    return requests.filter((req) => {
      if (mode === "admin") {
        if (isDeptAdmin && departmentId) {
          return !req.department_id || req.department_id === departmentId;
        }
        return true;
      }
      if (normalizedTeacherCourses.size > 0) {
        if (normalizedTeacherCourses.has(req.course_code.trim().toUpperCase())) {
          return true;
        }
      }
      if (departmentId && req.department_id) {
        return req.department_id === departmentId;
      }
      return normalizedTeacherCourses.size === 0;
    });
  }, [departmentId, isDeptAdmin, mode, requests, teacherCourseCodes]);

  const pendingCount = useMemo(
    () => scopedRequests.filter((r) => r.status === "pending").length,
    [scopedRequests]
  );
  const reviewedCount = useMemo(
    () => scopedRequests.filter((r) => r.status !== "pending").length,
    [scopedRequests]
  );

  const visibleRequests = useMemo(() => {
    if (filterTab === "pending") {
      return scopedRequests.filter((r) => r.status === "pending");
    }
    if (filterTab === "reviewed") {
      return scopedRequests.filter((r) => r.status !== "pending");
    }
    return scopedRequests;
  }, [filterTab, scopedRequests]);

  const handleDecision = async (
    req: SectionSwapRequest,
    decision: "approved" | "rejected"
  ) => {
    if (maintenanceLocked) {
      onNotify?.("Maintenance mode is active. Review actions are paused.", "warning");
      return;
    }
    const reviewerNote = (notesById[req.id] || "").trim();
    setProcessingId(req.id);
    try {
      if (isLive && currentUser?.id) {
        const updated = await supabaseSyncBridge.updateSectionSwapRequestStatus(req.id, {
          status: decision,
          reviewedBy: currentUser.id,
          reviewerNote: reviewerNote || null,
        });
        if (!updated) {
          onNotify?.("Failed to update swap request status.", "danger");
          return;
        }
        setRequests((prev) => prev.map((item) => (item.id === req.id ? updated : item)));
      } else {
        setRequests((prev) =>
          prev.map((item) =>
            item.id === req.id
              ? {
                  ...item,
                  status: decision,
                  reviewed_by: currentUser?.id || "demo-staff",
                  reviewer_note: reviewerNote || null,
                  reviewed_at: new Date().toISOString(),
                }
              : item
          )
        );
      }
      onNotify?.(
        `Swap request for ${req.course_code} (${req.student_name}) marked ${decision}.`,
        decision === "approved" ? "success" : "warning"
      );
    } finally {
      setProcessingId(null);
    }
  };

  return (
    <section className="rounded-2xl bg-surface border border-line p-5 space-y-4 print:hidden">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div className="flex items-center gap-2.5">
          <div className="w-9 h-9 rounded-xl bg-brand-soft border border-brand/20 text-brand flex items-center justify-center shrink-0">
            <ArrowLeftRight className="w-4 h-4" aria-hidden="true" />
          </div>
          <div>
            <h2 className="text-base font-semibold text-fg">
              Section Swap &amp; Reschedule Requests
            </h2>
            <p className="text-xs text-fg-muted">
              Review student section swap proposals and record committee decisions.
            </p>
          </div>
        </div>

        <Tabs
          tabs={[
            { id: "pending", label: "Pending", count: pendingCount },
            { id: "reviewed", label: "Reviewed", count: reviewedCount },
            { id: "all", label: "All", count: scopedRequests.length },
          ]}
          value={filterTab}
          onChange={setFilterTab}
          layoutId={`swap-requests-tabs-${mode}`}
          size="sm"
          ariaLabel="Filter section swap requests"
        />
      </div>

      {loading ? (
        <div className="py-8 text-center text-xs text-fg-muted">
          Loading section swap requests...
        </div>
      ) : visibleRequests.length === 0 ? (
        <EmptyState
          icon={<Clock className="w-5 h-5" />}
          title={
            filterTab === "pending"
              ? "No pending swap requests"
              : "No section swap requests found"
          }
          description="Student reschedule or section swap submissions will appear here in real time."
        />
      ) : (
        <div className="space-y-3">
          {visibleRequests.map((req) => {
            const isPending = req.status === "pending";
            const isBusy = processingId === req.id;
            return (
              <div
                key={req.id}
                className="p-4 rounded-2xl bg-surface-2 border border-line space-y-3"
              >
                <div className="flex flex-wrap items-start justify-between gap-2">
                  <div className="space-y-1 min-w-0">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="font-mono text-xs font-semibold text-brand px-2 py-0.5 rounded-md bg-brand-soft border border-brand/25">
                        {req.course_code}
                      </span>
                      <span className="text-sm font-semibold text-fg">
                        {req.student_name}
                      </span>
                      {req.student_id && (
                        <span className="font-mono text-xs text-fg-muted">
                          ({req.student_id})
                        </span>
                      )}
                    </div>
                    <div className="text-xs text-fg-muted flex flex-wrap items-center gap-2">
                      <span>Current: {req.current_section}</span>
                      <span aria-hidden="true">•</span>
                      <span className="text-fg font-medium">
                        Requested: {req.requested_slot}
                      </span>
                    </div>
                  </div>

                  <Badge
                    variant={
                      req.status === "approved"
                        ? "success"
                        : req.status === "rejected"
                        ? "danger"
                        : "warning"
                    }
                  >
                    {req.status === "approved"
                      ? "Approved"
                      : req.status === "rejected"
                      ? "Rejected"
                      : "Pending"}
                  </Badge>
                </div>

                <p className="text-xs text-fg leading-relaxed bg-surface rounded-xl border border-line px-3 py-2">
                  {req.reason}
                </p>

                {isPending ? (
                  <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-2.5">
                    <input
                      type="text"
                      aria-label={`Reviewer note for ${req.student_name}`}
                      placeholder="Optional reviewer note (room/section confirmation)..."
                      value={notesById[req.id] ?? ""}
                      disabled={maintenanceLocked || isBusy}
                      onChange={(e) =>
                        setNotesById((prev) => ({ ...prev, [req.id]: e.target.value }))
                      }
                      className="flex-1 min-h-[44px] px-3 py-2 rounded-xl bg-surface border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 disabled:opacity-50"
                    />
                    <div className="flex items-center gap-2 shrink-0">
                      <Button
                        type="button"
                        variant="secondary"
                        size="sm"
                        className="min-h-[44px]"
                        disabled={maintenanceLocked || isBusy}
                        onClick={() => void handleDecision(req, "rejected")}
                        leftIcon={<XCircle className="w-3.5 h-3.5 text-danger" />}
                      >
                        Reject
                      </Button>
                      <Button
                        type="button"
                        variant="primary"
                        size="sm"
                        className="min-h-[44px]"
                        disabled={maintenanceLocked || isBusy}
                        onClick={() => void handleDecision(req, "approved")}
                        leftIcon={<CheckCircle2 className="w-3.5 h-3.5" />}
                      >
                        Approve
                      </Button>
                    </div>
                  </div>
                ) : (
                  req.reviewer_note && (
                    <div className="text-xs text-fg-muted">
                      <span className="font-semibold text-fg">Reviewer Note: </span>
                      {req.reviewer_note}
                    </div>
                  )
                )}
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}
