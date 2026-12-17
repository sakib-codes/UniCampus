import React from "react";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";

export default function CampusMetrics() {
  return (
    <section className="py-12 border-y border-line bg-surface/50">
      <div className="max-w-6xl mx-auto px-4 sm:px-6 lg:px-8">
        <div className="grid grid-cols-1 md:grid-cols-3 gap-8 md:gap-12 text-center">
          {/* Stat 1 */}
          <div className="space-y-1.5">
            <div className="text-3xl sm:text-4xl lg:text-5xl font-semibold text-fg tracking-tight tabular-nums">
              3 Portals
            </div>
            <p className="text-sm font-medium text-fg">Student, Faculty &amp; Admin</p>
            <p className="text-xs text-fg-muted">
              Role-scoped workspaces synced in real time ({ACTIVE_TERM})
            </p>
          </div>

          {/* Stat 2 */}
          <div className="space-y-1.5">
            <div className="text-3xl sm:text-4xl lg:text-5xl font-semibold text-fg tracking-tight tabular-nums">
              Play–MSc
            </div>
            <p className="text-sm font-medium text-fg">Multi-tier academic programs</p>
            <p className="text-xs text-fg-muted">
              Supports BD Board GPA 5.00 and UGC CGPA 4.00 scales
            </p>
          </div>

          {/* Stat 3 */}
          <div className="space-y-1.5">
            <div className="text-3xl sm:text-4xl lg:text-5xl font-semibold text-fg tracking-tight tabular-nums">
              100% Live
            </div>
            <p className="text-sm font-medium text-fg">Cloud-backed institutional ERP</p>
            <p className="text-xs text-fg-muted">
              Attendance, gradebook, advising, finance, and circulars unified
            </p>
          </div>
        </div>
      </div>
    </section>
  );
}
