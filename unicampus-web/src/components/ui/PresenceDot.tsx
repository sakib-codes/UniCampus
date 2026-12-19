"use client";

import React from "react";
import { cn } from "./cn";
import {
  normalizePresenceStatus,
  type PresenceStatus,
} from "@/lib/presenceStatus";

export interface PresenceDotProps {
  status?: PresenceStatus | string | null;
  size?: "sm" | "md";
  className?: string;
}

export function PresenceDot({
  status,
  size = "sm",
  className,
}: PresenceDotProps) {
  const normalized = normalizePresenceStatus(status);
  const dims = size === "md" ? "w-3 h-3" : "w-2.5 h-2.5";

  const toneClass =
    normalized === "Active"
      ? "bg-success"
      : normalized === "In Office"
      ? "bg-brand"
      : normalized === "In Classroom"
      ? "bg-sky-600"
      : normalized === "Away"
      ? "bg-warning"
      : normalized === "Do Not Disturb"
      ? "bg-danger"
      : "bg-surface border-2 border-fg-subtle";

  return (
    <span
      role="status"
      aria-label={`Status: ${normalized}`}
      title={normalized}
      className={cn(
        "inline-flex items-center justify-center rounded-full shrink-0 ring-2 ring-surface",
        dims,
        toneClass,
        className
      )}
    >
      {normalized === "Do Not Disturb" && (
        <span
          aria-hidden="true"
          className="w-1.5 h-[1.5px] bg-white rounded-full block"
        />
      )}
    </span>
  );
}
