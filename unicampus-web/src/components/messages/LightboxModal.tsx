"use client";

import React, { memo, useEffect } from "react";
import { Download, X } from "lucide-react";

interface LightboxModalProps {
  imageUrl: string | null;
  onClose: () => void;
}

export const LightboxModal = memo(function LightboxModal({
  imageUrl,
  onClose,
}: LightboxModalProps) {
  useEffect(() => {
    if (!imageUrl) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [imageUrl, onClose]);

  if (!imageUrl) return null;

  return (
    <div
      className="fixed inset-0 z-50 bg-black/90 backdrop-blur-sm flex items-center justify-center p-4"
      onClick={onClose}
    >
      <button
        type="button"
        onClick={onClose}
        className="absolute top-5 right-5 w-11 h-11 rounded-full bg-white/15 hover:bg-white/25 text-white flex items-center justify-center cursor-pointer transition-colors"
        title="Close full-screen image"
        aria-label="Close full-screen image"
      >
        <X className="w-5 h-5" />
      </button>

      <div
        className="relative max-w-4xl max-h-[82vh] flex items-center justify-center"
        onClick={(e) => e.stopPropagation()}
      >
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img
          src={imageUrl}
          alt="Expanded media view"
          className="max-w-full max-h-[80vh] rounded-2xl object-contain shadow-2xl"
        />
      </div>

      <div
        className="absolute bottom-6 flex items-center gap-3"
        onClick={(e) => e.stopPropagation()}
      >
        <a
          href={imageUrl}
          download
          target="_blank"
          rel="noopener noreferrer"
          className="px-4 py-2 rounded-full bg-white/15 hover:bg-white/25 text-white font-semibold text-xs flex items-center gap-2 cursor-pointer transition-colors"
        >
          <Download className="w-4 h-4" />
          <span>Save Photo</span>
        </a>
      </div>
    </div>
  );
});
