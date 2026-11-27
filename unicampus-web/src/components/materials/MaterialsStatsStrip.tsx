"use client";

import { Folder, CloudDownload, BookOpen } from "lucide-react";

export interface MaterialsStatsStripProps {
  totalFiles: number;
  courseCount: number;
  semesterLabel: string;
  totalDownloads: number;
  totalSizeLabel: string;
  recentUploadsCount: number;
  latestUploader?: string | null;
  latestTimeLabel?: string | null;
  isDemoMode?: boolean;
}

export function MaterialsStatsStrip({
  totalFiles,
  courseCount,
  semesterLabel,
  totalDownloads,
  totalSizeLabel,
  recentUploadsCount,
  latestUploader,
  latestTimeLabel,
}: MaterialsStatsStripProps) {
  return (
    <div className="w-full">
      <section className="grid grid-cols-1 md:grid-cols-3 gap-5">
        {/* Card 1: Total Repository Files */}
        <div className="p-5 rounded-2xl bg-surface border border-line flex items-center justify-between transition-colors duration-150 hover:border-brand/40">
          <div className="flex flex-col gap-1 min-w-0">
            <span className="text-xs font-medium text-fg-muted font-sans">
              Total Repository Files
            </span>
            <div className="flex items-baseline gap-2">
              <span className="text-[30px] font-bold text-fg leading-none tabular-nums">
                {totalFiles}
              </span>
              <span className="text-xs font-sans text-brand font-medium">
                {totalFiles === 1 ? "Verified asset" : "Verified assets"}
              </span>
            </div>
            <span className="text-xs text-fg-muted font-sans tabular-nums truncate">
              Across {courseCount} {courseCount === 1 ? "course" : "courses"}
              {semesterLabel ? ` • ${semesterLabel}` : ""}
            </span>
          </div>
          <div className="w-12 h-12 rounded-xl bg-brand-soft border border-brand/20 flex items-center justify-center text-brand shrink-0">
            <Folder className="w-6 h-6" aria-hidden="true" />
          </div>
        </div>

        {/* Card 2: Repository Downloads & Bundle Size */}
        <div className="p-5 rounded-2xl bg-surface border border-line flex items-center justify-between transition-colors duration-150 hover:border-info/40">
          <div className="flex flex-col gap-1 min-w-0">
            <span className="text-xs font-medium text-fg-muted font-sans">
              Repository Downloads
            </span>
            <div className="flex items-baseline gap-2">
              <span className="text-[30px] font-bold text-info leading-none tabular-nums">
                {totalDownloads}
              </span>
              <span className="text-xs font-sans text-fg-muted">
                {totalDownloads === 1 ? "download logged" : "downloads logged"}
              </span>
            </div>
            <span className="text-xs text-fg-muted font-sans tabular-nums truncate">
              {totalSizeLabel} total indexed volume
            </span>
          </div>
          <div className="w-12 h-12 rounded-xl bg-info-light border border-info/20 flex items-center justify-center text-info shrink-0">
            <CloudDownload className="w-6 h-6" aria-hidden="true" />
          </div>
        </div>

        {/* Card 3: Recent Dispatches */}
        <div className="p-5 rounded-2xl bg-surface border border-line flex items-center justify-between transition-colors duration-150 hover:border-success/40">
          <div className="flex flex-col gap-1 min-w-0">
            <span className="text-xs font-medium text-fg-muted font-sans">
              Recent Uploads
            </span>
            <div className="flex items-baseline gap-2">
              <span className="text-[30px] font-bold text-success leading-none tabular-nums">
                {recentUploadsCount} new
              </span>
              <span className="text-xs font-sans text-success font-medium">
                last 7 days
              </span>
            </div>
            <span className="text-xs text-fg-muted font-sans tabular-nums truncate">
              {latestUploader
                ? `Latest by ${latestUploader}${latestTimeLabel ? ` • ${latestTimeLabel}` : ""}`
                : "No recent uploads"}
            </span>
          </div>
          <div className="w-12 h-12 rounded-xl bg-success-light border border-success/20 flex items-center justify-center text-success shrink-0">
            <BookOpen className="w-6 h-6" aria-hidden="true" />
          </div>
        </div>
      </section>
    </div>
  );
}
