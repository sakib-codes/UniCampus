"use client";

import React from "react";
import { Upload, FileCheck2 } from "lucide-react";

interface CompactFileUploadRowProps {
  label: string;
  fileName?: string;
  placeholder: string;
  accept?: string;
  required?: boolean;
  onSelect: (file: File) => void;
}

export function CompactFileUploadRow({
  label,
  fileName,
  placeholder,
  accept = ".pdf,image/*",
  required = false,
  onSelect,
}: CompactFileUploadRowProps) {
  return (
    <div className="space-y-1.5">
      <span className="text-xs font-semibold text-fg block">
        {label}
        {required ? " *" : ""}
      </span>
      <label className="flex items-center justify-between gap-3 px-3.5 min-h-[44px] py-2 rounded-xl bg-surface-2 border border-dashed border-line hover:border-brand cursor-pointer transition-colors">
        <span className="inline-flex items-center gap-2 text-xs font-medium text-fg truncate">
          {fileName ? (
            <>
              <FileCheck2 className="w-4 h-4 text-success shrink-0" />
              <span className="truncate">{fileName}</span>
            </>
          ) : (
            <>
              <Upload className="w-4 h-4 text-brand shrink-0" />
              <span className="text-fg-muted truncate">{placeholder}</span>
            </>
          )}
        </span>
        <span className="text-[11px] font-semibold text-brand shrink-0">
          {fileName ? "Change" : "Browse"}
        </span>
        <input
          type="file"
          accept={accept}
          onChange={(e) => {
            const file = e.target.files?.[0];
            if (file) onSelect(file);
          }}
          className="hidden"
        />
      </label>
    </div>
  );
}
