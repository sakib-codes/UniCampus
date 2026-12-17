"use client";

import React, { useState } from "react";
import Link from "next/link";
import { ArrowRight } from "lucide-react";
import { Button, buttonVariants } from "@/components/ui/Button";
import { Tabs, TabPanel } from "@/components/ui/Tabs";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";

export interface ProductHeroProps {
  onOpenDemoModal: () => void;
}

export default function ProductHero({ onOpenDemoModal }: ProductHeroProps) {
  const [activeTab, setActiveTab] = useState<string>("student");

  return (
    <section className="relative pt-12 pb-16 md:pt-20 md:pb-24 overflow-hidden">
      <div className="max-w-6xl mx-auto px-4 sm:px-6 lg:px-8">
        {/* Main Headline & Positioning */}
        <div className="text-center max-w-3xl mx-auto space-y-5">
          <h1 className="text-4xl sm:text-5xl lg:text-[54px] font-semibold tracking-tight text-fg leading-[1.12]">
            Where university operations feel calm, clear, and fast
          </h1>

          <p className="text-base sm:text-lg text-fg-muted leading-relaxed max-w-2xl mx-auto font-normal">
            A unified workspace connecting students, instructors, and university administration. Conflict-free timetables, dynamic QR attendance, grade management, and student services in one place.
          </p>

          {/* Action Cluster - Clean non-duplicate hierarchy */}
          <div className="flex flex-wrap items-center justify-center gap-3.5 pt-2">
            <Link
              href="/login"
              className={buttonVariants({ variant: "primary", size: "lg" })}
            >
              Sign in to portal
              <ArrowRight className="w-4 h-4 shrink-0" aria-hidden="true" />
            </Link>

            <Button
              variant="secondary"
              size="lg"
              onClick={onOpenDemoModal}
            >
              View live demo
            </Button>
          </div>
        </div>

        {/* Live Product Preview Frame */}
        <div className="mt-12 sm:mt-16 max-w-5xl mx-auto">
          {/* Role Preview Controller */}
          <div className="flex justify-center mb-6">
            <Tabs
              tabs={[
                { id: "student", label: "Student" },
                { id: "faculty", label: "Faculty" },
                { id: "admin", label: "Admin" },
              ]}
              value={activeTab}
              onChange={setActiveTab}
              layoutId="hero-role-tabs"
              ariaLabel="Portal workspace preview"
              variant="segmented"
              size="sm"
            />
          </div>

          {/* Clean Browser Frame */}
          <div className="rounded-2xl bg-surface border border-line overflow-hidden">
            {/* Window Bar */}
            <div className="px-4 sm:px-5 py-3 border-b border-line bg-surface-2 flex items-center justify-between gap-3">
              <div className="flex items-center gap-2 min-w-0 flex-1">
                <div className="flex items-center gap-1.5 shrink-0" aria-hidden="true">
                  <span className="w-2.5 h-2.5 rounded-full bg-line" />
                  <span className="w-2.5 h-2.5 rounded-full bg-line" />
                  <span className="w-2.5 h-2.5 rounded-full bg-line" />
                </div>
                <span className="text-xs font-sans text-fg-muted ml-1 sm:ml-2 truncate">
                  unicampus.edu/{activeTab === "student" ? "dashboard" : activeTab === "faculty" ? "teacher/dashboard" : "admin/dashboard"}
                </span>
              </div>
              <span className="text-xs text-fg-muted font-medium shrink-0 hidden sm:inline">
                Live Preview
              </span>
            </div>

            {/* Preview Body */}
            <div className="p-4 sm:p-6 md:p-8 bg-canvas">
              <TabPanel tabKey={activeTab}>
              {activeTab === "student" && (
                <div className="space-y-4">
                  <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 p-5 rounded-2xl bg-surface border border-line">
                    <div>
                      <span className="text-xs font-medium text-brand">Up next · Live session</span>
                      <h3 className="text-lg font-semibold text-fg mt-0.5">
                        Scheduled Lecture Session
                      </h3>
                      <p className="text-xs text-fg-muted mt-1">
                        Synced with Department Timetable &amp; Room Allocation
                      </p>
                    </div>
                    <Button variant="primary" size="sm" onClick={onOpenDemoModal}>
                      Scan attendance
                    </Button>
                  </div>

                  <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                    <div className="p-5 rounded-2xl bg-surface border border-line space-y-3">
                      <div className="flex items-center justify-between">
                        <span className="text-sm font-semibold text-fg">Today&apos;s classes</span>
                        <span className="text-xs text-brand font-medium">Full routine</span>
                      </div>
                      <div className="divide-y divide-line text-xs">
                        <div className="py-2.5 flex justify-between items-center gap-2">
                          <div>
                            <p className="font-medium text-fg">
                              Core Theory Lecture
                            </p>
                            <p className="text-fg-muted">Scheduled Classroom · Morning Slot</p>
                          </div>
                          <span className="text-brand font-medium shrink-0">Up next</span>
                        </div>
                        <div className="py-2.5 flex justify-between items-center gap-2">
                          <div>
                            <p className="font-medium text-fg">
                              Laboratory Sessional
                            </p>
                            <p className="text-fg-muted">Department Lab · Afternoon Slot</p>
                          </div>
                          <span className="text-fg-muted shrink-0">Upcoming</span>
                        </div>
                      </div>
                    </div>

                    <div className="p-5 rounded-2xl bg-surface border border-line space-y-3">
                      <div className="flex items-center justify-between">
                        <span className="text-sm font-semibold text-fg">Recent notices</span>
                        <span className="text-xs text-brand font-medium">View all</span>
                      </div>
                      <div className="divide-y divide-line text-xs">
                        <div className="py-2.5">
                          <span className="text-warning font-medium">Urgent</span>
                          <p className="font-medium text-fg mt-0.5">
                            Final Examination Schedule ({ACTIVE_TERM}) released
                          </p>
                        </div>
                        <div className="py-2.5">
                          <span className="text-fg-muted">Academics</span>
                          <p className="font-medium text-fg mt-0.5">Course pre-registration window opens soon</p>
                        </div>
                      </div>
                    </div>
                  </div>
                </div>
              )}

              {activeTab === "faculty" && (
                <div className="space-y-4">
                  <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 p-5 rounded-2xl bg-surface border border-line">
                    <div>
                      <span className="text-xs font-medium text-success">Live attendance ready</span>
                      <h3 className="text-lg font-semibold text-fg mt-0.5">
                        Dynamic QR &amp; PIN Attendance Hub
                      </h3>
                      <p className="text-xs text-fg-muted mt-1">
                        Real-time roster sync across enrolled sections
                      </p>
                    </div>
                    <Button variant="primary" size="sm" onClick={onOpenDemoModal}>
                      Launch attendance QR
                    </Button>
                  </div>

                  <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                    <div className="p-4 rounded-2xl bg-surface border border-line">
                      <p className="text-xs text-fg-muted">Assigned courses</p>
                      <p className="text-2xl font-semibold text-fg mt-1 tabular-nums">Live</p>
                      <p className="text-xs text-success mt-0.5">
                        Synced from curriculum registry
                      </p>
                    </div>
                    <div className="p-4 rounded-2xl bg-surface border border-line">
                      <p className="text-xs text-fg-muted">Attendance tracking</p>
                      <p className="text-2xl font-semibold text-fg mt-1 tabular-nums">QR + PIN</p>
                      <p className="text-xs text-success mt-0.5">Rotating proxy-safe tokens</p>
                    </div>
                    <div className="p-4 rounded-2xl bg-surface border border-line">
                      <p className="text-xs text-fg-muted">Gradebook engine</p>
                      <p className="text-2xl font-semibold text-fg mt-1">GPA 5.0 / 4.0</p>
                      <p className="text-xs text-warning mt-0.5">Auto-tabulated marks</p>
                    </div>
                  </div>
                </div>
              )}

              {activeTab === "admin" && (
                <div className="space-y-4">
                  <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                    <div className="p-4 rounded-2xl bg-surface border border-line">
                      <p className="text-xs text-fg-muted">Admissions</p>
                      <p className="text-xl font-semibold text-fg mt-1">Dossier Review</p>
                      <p className="text-xs text-success mt-0.5">OTP &amp; payment proof</p>
                    </div>
                    <div className="p-4 rounded-2xl bg-surface border border-line">
                      <p className="text-xs text-fg-muted">Timetable</p>
                      <p className="text-xl font-semibold text-fg mt-1">Conflict Check</p>
                      <p className="text-xs text-fg-muted mt-0.5">
                        Room &amp; faculty matrix
                      </p>
                    </div>
                    <div className="p-4 rounded-2xl bg-surface border border-line">
                      <p className="text-xs text-fg-muted">Results &amp; Certs</p>
                      <p className="text-xl font-semibold text-fg mt-1">Bilingual</p>
                      <p className="text-xs text-success mt-0.5">
                        EN / বাংলা • {ACTIVE_TERM}
                      </p>
                    </div>
                    <div className="p-4 rounded-2xl bg-surface border border-line">
                      <p className="text-xs text-fg-muted">Finance &amp; Payroll</p>
                      <p className="text-xl font-semibold text-fg mt-1">Live Ledger</p>
                      <p className="text-xs text-success mt-0.5">
                        bKash &amp; SSLCommerz
                      </p>
                    </div>
                  </div>

                  <div className="p-4 sm:p-5 rounded-2xl bg-surface border border-line flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                    <div>
                      <h4 className="text-sm font-semibold text-fg">User approvals &amp; governance</h4>
                      <p className="text-xs text-fg-muted mt-0.5">Role-scoped account verification, holds, and audit trails</p>
                    </div>
                    <Button variant="secondary" size="sm" onClick={onOpenDemoModal}>
                      Sign in to console
                    </Button>
                  </div>
                </div>
              )}
              </TabPanel>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
