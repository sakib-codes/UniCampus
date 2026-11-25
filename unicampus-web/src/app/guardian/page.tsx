"use client";

import React, { useEffect, useMemo, useState } from "react";
import Link from "next/link";
import {
  AlertTriangle,
  ArrowLeft,
  Bell,
  CheckCircle2,
  CreditCard,
  GraduationCap,
  Phone,
  Search,
  ShieldCheck,
  Users,
} from "lucide-react";
import { Badge, Button, EmptyState, MotionSection, Toast } from "@/components/ui";
import { adminService } from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import type { AbsentAlertRecord, Profile } from "@/types/admin";

export default function GuardianPortalPage() {
  const [phoneQuery, setPhoneQuery] = useState("");
  const [submittedPhone, setSubmittedPhone] = useState("");
  const [selectedChildId, setSelectedChildId] = useState<string>("");
  const [tick, setTick] = useState(0);
  const [toastMsg, setToastMsg] = useState<string | null>(null);

  useEffect(() => {
    void Promise.all([
      adminService.hydrateFromSupabase(),
      bdEducationService.hydrateFromSupabase(),
    ]).then(() => setTick((t) => t + 1));
    const bump = () => setTick((t) => t + 1);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    return () => window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
  }, []);

  const branding = useInstitutionBranding();

  const linkedChildren = useMemo<Profile[]>(() => {
    void tick;
    const digits = submittedPhone.replace(/\D/g, "").slice(-10);
    if (!digits) return [];
    return adminService.getProfiles().filter((p) => {
      if (p.role !== "student") return false;
      const phones = [p.father_phone, p.mother_phone, p.emergency_phone, p.phone];
      return phones.some((ph) =>
        (ph || "").replace(/\D/g, "").endsWith(digits)
      );
    });
  }, [submittedPhone, tick]);

  const activeChild =
    linkedChildren.find((c) => c.id === selectedChildId) ||
    linkedChildren[0] ||
    null;

  const absentAlerts = useMemo<AbsentAlertRecord[]>(() => {
    void tick;
    if (!submittedPhone) return [];
    const byPhone = bdEducationService.getAbsentAlerts(submittedPhone);
    if (!activeChild) return byPhone;
    const childAlerts = bdEducationService
      .getAbsentAlerts()
      .filter(
        (a) =>
          a.student_profile_id === activeChild.id ||
          a.student_id === activeChild.student_id
      );
    const map = new Map<string, AbsentAlertRecord>();
    for (const a of [...byPhone, ...childAlerts]) map.set(a.id, a);
    return Array.from(map.values());
  }, [submittedPhone, activeChild, tick]);

  const childPayments = useMemo(() => {
    void tick;
    if (!activeChild) return [];
    return adminService
      .getTransactions()
      .filter(
        (t) =>
          t.type === "student_fee" &&
          (t.user_id === activeChild.id ||
            (activeChild.student_id && t.student_id === activeChild.student_id))
      );
  }, [activeChild, tick]);

  const totalPendingDues = useMemo(
    () =>
      childPayments
        .filter((t) => t.status !== "Paid")
        .reduce((sum, t) => sum + t.amount, 0),
    [childPayments]
  );

  const notices = useMemo(() => {
    void tick;
    return adminService
      .getNotices()
      .filter((n) => n.target_role === "all" || n.target_role === "student")
      .slice(0, 4);
  }, [tick]);

  const handleLookup = (e: React.FormEvent) => {
    e.preventDefault();
    if (!phoneQuery.trim()) return;
    setSubmittedPhone(phoneQuery.trim());
    setSelectedChildId("");
  };

  const handleAck = (alertId: string) => {
    bdEducationService.acknowledgeAbsentAlert(alertId);
    setTick((t) => t + 1);
    setToastMsg("Absent alert acknowledged.");
  };

  return (
    <div className="min-h-dvh bg-canvas text-fg">
      <Toast
        open={Boolean(toastMsg)}
        message={toastMsg ?? ""}
        tone="success"
        onClose={() => setToastMsg(null)}
      />

      {/* Top Bar */}
      <header className="sticky top-0 z-20 bg-surface/90 backdrop-blur-md border-b border-line">
        <div className="max-w-[1120px] mx-auto px-4 sm:px-6 h-14 flex items-center justify-between gap-3">
          <div className="flex items-center gap-2.5 min-w-0">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={branding.logoUrl || "/images/unicampus_logo.png"}
              alt={branding.name}
              className="w-8 h-8 rounded-xl object-contain shrink-0"
            />
            <div className="min-w-0">
              <div className="text-sm font-semibold text-fg truncate">
                {branding.name}
              </div>
              <div className="text-[11px] text-fg-muted truncate">
                Parent &amp; Guardian Portal (অভিভাবক পোর্টাল)
              </div>
            </div>
          </div>
          <Link
            href="/login"
            className="min-h-[40px] px-3.5 rounded-xl bg-surface-2 border border-line text-xs font-semibold text-fg hover:border-brand/40 inline-flex items-center gap-1.5 transition-colors"
          >
            <ArrowLeft className="w-3.5 h-3.5" />
            <span>Back to Login</span>
          </Link>
        </div>
      </header>

      <main className="max-w-[1120px] mx-auto px-4 sm:px-6 py-8 space-y-6">
        {/* Guardian Phone Lookup Card */}
        <MotionSection>
          <section className="rounded-2xl bg-surface border border-line p-6 space-y-4">
            <div className="space-y-1">
              <Badge variant="brand">
                <ShieldCheck className="w-3 h-3 mr-1 inline" />
                Guardian Access
              </Badge>
              <h1 className="text-xl sm:text-2xl font-semibold tracking-tight text-fg">
                Check Your Child&apos;s Attendance, Dues &amp; Notices
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted">
                Enter the registered Father&apos;s or Mother&apos;s mobile number to view all linked children.
              </p>
            </div>

            <form
              onSubmit={handleLookup}
              className="flex flex-col sm:flex-row items-stretch sm:items-center gap-2.5 max-w-xl"
            >
              <div className="relative flex-1 min-w-0">
                <Phone className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
                <input
                  type="tel"
                  value={phoneQuery}
                  onChange={(e) => setPhoneQuery(e.target.value)}
                  placeholder="+880 17XX-XXXXXX"
                  className="w-full h-11 pl-10 pr-3.5 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-muted focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                  required
                />
              </div>
              <Button
                type="submit"
                variant="primary"
                className="h-11 px-5 shrink-0 whitespace-nowrap"
              >
                <Search className="w-4 h-4" />
                <span>View Student</span>
              </Button>
            </form>
          </section>
        </MotionSection>

        {submittedPhone && linkedChildren.length === 0 ? (
          <EmptyState
            icon={<Users className="w-6 h-6" />}
            title="No student linked to this guardian phone"
            description="Verify the Father's or Mother's phone number registered during student admission."
          />
        ) : activeChild ? (
          <div className="space-y-6">
            {/* Sibling Switcher */}
            {linkedChildren.length > 1 && (
              <div className="flex items-center gap-2 overflow-x-auto pb-1">
                {linkedChildren.map((child) => (
                  <button
                    key={child.id}
                    type="button"
                    onClick={() => setSelectedChildId(child.id)}
                    className={`min-h-[40px] px-4 rounded-xl text-xs font-semibold border transition-colors cursor-pointer shrink-0 ${
                      child.id === activeChild.id
                        ? "bg-brand text-on-brand border-brand"
                        : "bg-surface text-fg border-line hover:border-brand/40"
                    }`}
                  >
                    {child.full_name} ({child.semester_name || "Active"})
                  </button>
                ))}
              </div>
            )}

            {/* Child Overview Cards */}
            <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
              <div className="p-5 rounded-2xl bg-surface border border-line space-y-1">
                <div className="text-xs text-fg-muted inline-flex items-center gap-1.5">
                  <GraduationCap className="w-4 h-4 text-brand" />
                  <span>Student Profile</span>
                </div>
                <div className="text-lg font-semibold text-fg">
                  {activeChild.full_name}
                </div>
                <div className="text-xs text-fg-muted">
                  {activeChild.semester_name || "Active Term"} •{" "}
                  {activeChild.department_name || "School"} •{" "}
                  <span className="font-mono">{activeChild.student_id}</span>
                </div>
              </div>

              <div className="p-5 rounded-2xl bg-surface border border-line space-y-1">
                <div className="text-xs text-fg-muted inline-flex items-center gap-1.5">
                  <CreditCard className="w-4 h-4 text-brand" />
                  <span>Outstanding Tuition Dues</span>
                </div>
                <div
                  className={`text-2xl font-semibold tabular-nums ${
                    totalPendingDues > 0 ? "text-warning" : "text-success"
                  }`}
                >
                  ৳{totalPendingDues.toLocaleString()}
                </div>
                <div className="text-xs text-fg-muted">
                  {totalPendingDues > 0
                    ? "Payable via bKash / SSLCommerz in Student Portal"
                    : "All monthly tuition bills cleared"}
                </div>
              </div>

              <div className="p-5 rounded-2xl bg-surface border border-line space-y-1">
                <div className="text-xs text-fg-muted inline-flex items-center gap-1.5">
                  <Bell className="w-4 h-4 text-warning" />
                  <span>Morning Absent Alerts</span>
                </div>
                <div className="text-2xl font-semibold text-fg tabular-nums">
                  {absentAlerts.filter((a) => !a.is_acknowledged).length}
                </div>
                <div className="text-xs text-fg-muted">
                  Unacknowledged attendance alerts
                </div>
              </div>
            </div>

            {/* Absent Alerts Panel */}
            <section className="rounded-2xl bg-surface border border-line p-5 space-y-3">
              <h2 className="text-base font-semibold text-fg flex items-center gap-2">
                <AlertTriangle className="w-4 h-4 text-warning" />
                <span>Attendance &amp; Absent Alerts</span>
              </h2>
              {absentAlerts.length === 0 ? (
                <p className="text-xs text-fg-muted py-3">
                  No absent alerts recorded. Your child&apos;s attendance is clear.
                </p>
              ) : (
                <div className="divide-y divide-line">
                  {absentAlerts.map((alert) => (
                    <div
                      key={alert.id}
                      className="py-3 flex flex-wrap items-center justify-between gap-3 text-xs"
                    >
                      <div className="space-y-0.5">
                        <div className="font-semibold text-fg">
                          Absent on {alert.date_str} — {alert.course_title || alert.course_code}
                        </div>
                        <div className="text-fg-muted">
                          Marked by {alert.teacher_name} • Student: {alert.student_name}
                        </div>
                      </div>
                      {alert.is_acknowledged ? (
                        <Badge variant="success">
                          <CheckCircle2 className="w-3 h-3 mr-1 inline" />
                          Acknowledged
                        </Badge>
                      ) : (
                        <Button
                          type="button"
                          variant="secondary"
                          size="sm"
                          onClick={() => handleAck(alert.id)}
                        >
                          Acknowledge
                        </Button>
                      )}
                    </div>
                  ))}
                </div>
              )}
            </section>

            {/* Recent Notices */}
            <section className="rounded-2xl bg-surface border border-line p-5 space-y-3">
              <h2 className="text-base font-semibold text-fg">
                Recent Institutional Circulars
              </h2>
              {notices.length === 0 ? (
                <p className="text-xs text-fg-muted">No recent circulars posted.</p>
              ) : (
                <div className="divide-y divide-line">
                  {notices.map((n) => (
                    <div key={n.id} className="py-3 space-y-1">
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-sm font-semibold text-fg">
                          {n.title}
                        </span>
                        <Badge variant="neutral">{n.category}</Badge>
                      </div>
                      <p className="text-xs text-fg-muted line-clamp-2">{n.body}</p>
                    </div>
                  ))}
                </div>
              )}
            </section>
          </div>
        ) : null}
      </main>
    </div>
  );
}
