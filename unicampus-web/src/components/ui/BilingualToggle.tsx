"use client";

import React from "react";
import { Globe } from "lucide-react";
import { Tabs } from "./Tabs";

export type BilingualLocale = "en" | "bn";

interface BilingualToggleProps {
  value: BilingualLocale;
  onChange: (value: BilingualLocale) => void;
  layoutId?: string;
  className?: string;
}

const BILINGUAL_TABS = [
  { id: "en" as const, label: "English", icon: <Globe className="w-3.5 h-3.5" aria-hidden="true" /> },
  { id: "bn" as const, label: "বাংলা" },
];

export function BilingualToggle({
  value,
  onChange,
  layoutId,
  className,
}: BilingualToggleProps) {
  return (
    <Tabs
      tabs={BILINGUAL_TABS}
      value={value}
      onChange={onChange}
      size="sm"
      layoutId={layoutId}
      ariaLabel="Document language"
      className={className}
    />
  );
}
