"use client";

import React, { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { Check, ChevronDown } from "lucide-react";
import { cn } from "./cn";

export interface SelectOption {
  value: string;
  label: string;
  description?: string;
  disabled?: boolean;
}

export interface SelectProps {
  value: string;
  onChange: (value: string) => void;
  options: SelectOption[];
  placeholder?: string;
  disabled?: boolean;
  ariaLabel?: string;
  id?: string;
  size?: "sm" | "md" | "lg";
  variant?: "surface" | "surface2";
  className?: string;
  menuAlign?: "left" | "right";
}

interface MenuCoords {
  top?: number;
  bottom?: number;
  left?: number;
  right?: number;
  minWidth: number;
  maxWidth: number;
  maxHeight: number;
  openUpward: boolean;
}

/**
 * Custom Calm Campus Dropdown Select (Linear / Slack / Discord / YouTube Studio pattern)
 * Portal-rendered, viewport-aware, auto-flipping listbox with single-ring focus.
 */
export function Select({
  value,
  onChange,
  options,
  placeholder = "Select...",
  disabled = false,
  ariaLabel,
  id,
  size = "md",
  variant = "surface2",
  className,
  menuAlign = "left",
}: SelectProps) {
  const [open, setOpen] = useState(false);
  const [coords, setCoords] = useState<MenuCoords | null>(null);
  const containerRef = useRef<HTMLDivElement>(null);
  const triggerRef = useRef<HTMLButtonElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);
  const reduceMotion = useReducedMotion();

  const selectedOption = options.find((o) => o.value === value);

  const updatePosition = useCallback(() => {
    const trigger = triggerRef.current;
    if (!trigger) return;
    const rect = trigger.getBoundingClientRect();
    const viewportW = window.innerWidth;
    const viewportH = window.innerHeight;
    const margin = 8;
    const gap = 6;
    const estimatedHeight = Math.min(256, Math.max(56, options.length * 36 + 12));
    const spaceBelow = viewportH - rect.bottom - margin - gap;
    const spaceAbove = rect.top - margin - gap;
    const openUpward = spaceBelow < estimatedHeight && spaceAbove > spaceBelow;
    const maxWidth = Math.min(300, Math.max(120, viewportW - margin * 2));
    const minWidth = Math.min(rect.width, maxWidth);
    const maxHeight = Math.max(
      96,
      Math.min(256, openUpward ? spaceAbove : spaceBelow)
    );

    if (menuAlign === "right") {
      const rightOffset = Math.max(margin, viewportW - rect.right);
      const clampedRight = Math.min(rightOffset, Math.max(margin, viewportW - minWidth - margin));
      setCoords({
        top: openUpward ? undefined : rect.bottom + gap,
        bottom: openUpward ? viewportH - rect.top + gap : undefined,
        right: clampedRight,
        minWidth,
        maxWidth,
        maxHeight,
        openUpward,
      });
    } else {
      const leftOffset = Math.max(margin, rect.left);
      const clampedLeft = Math.min(leftOffset, Math.max(margin, viewportW - minWidth - margin));
      setCoords({
        top: openUpward ? undefined : rect.bottom + gap,
        bottom: openUpward ? viewportH - rect.top + gap : undefined,
        left: clampedLeft,
        minWidth,
        maxWidth,
        maxHeight,
        openUpward,
      });
    }
  }, [menuAlign, options.length]);

  useLayoutEffect(() => {
    if (!open) return;
    updatePosition();
  }, [open, updatePosition]);

  useEffect(() => {
    if (!open) return;
    const handleOutside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (
        containerRef.current &&
        !containerRef.current.contains(target) &&
        (!menuRef.current || !menuRef.current.contains(target))
      ) {
        setOpen(false);
      }
    };
    const handleKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setOpen(false);
        triggerRef.current?.focus();
      }
    };
    const handleReflow = () => updatePosition();

    document.addEventListener("mousedown", handleOutside);
    document.addEventListener("keydown", handleKey);
    window.addEventListener("resize", handleReflow);
    window.addEventListener("scroll", handleReflow, true);
    return () => {
      document.removeEventListener("mousedown", handleOutside);
      document.removeEventListener("keydown", handleKey);
      window.removeEventListener("resize", handleReflow);
      window.removeEventListener("scroll", handleReflow, true);
    };
  }, [open, updatePosition]);

  const heightClass =
    size === "sm" ? "h-9 text-xs" : size === "lg" ? "h-11 text-sm" : "h-10 text-xs";

  const menuContent = (
    <AnimatePresence>
      {open && coords && (
        <motion.div
          ref={menuRef}
          role="listbox"
          aria-label={ariaLabel}
          initial={
            reduceMotion
              ? { opacity: 1 }
              : { opacity: 0, y: coords.openUpward ? 6 : -6, scale: 0.97 }
          }
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={
            reduceMotion
              ? { opacity: 0 }
              : {
                  opacity: 0,
                  y: coords.openUpward ? 4 : -4,
                  scale: 0.98,
                  transition: { duration: 0.12 },
                }
          }
          transition={{ type: "spring", stiffness: 460, damping: 30, mass: 0.7 }}
          style={{
            position: "fixed",
            top: coords.top,
            bottom: coords.bottom,
            left: coords.left,
            right: coords.right,
            minWidth: coords.minWidth,
            maxWidth: coords.maxWidth,
            maxHeight: coords.maxHeight,
          }}
          className="w-max z-[120] rounded-xl bg-surface border border-line shadow-lg p-1.5 overflow-y-auto"
        >
          {options.length === 0 ? (
            <div className="px-3 py-2 text-xs text-fg-muted text-center">
              No options available
            </div>
          ) : (
            options.map((opt) => {
              const isSelected = opt.value === value;
              return (
                <button
                  key={opt.value}
                  type="button"
                  role="option"
                  aria-selected={isSelected}
                  disabled={opt.disabled}
                  onClick={() => {
                    if (opt.disabled) return;
                    onChange(opt.value);
                    setOpen(false);
                    triggerRef.current?.focus();
                  }}
                  className={cn(
                    "w-full min-h-[36px] px-2.5 py-2 rounded-lg text-left text-xs flex items-center justify-between gap-2.5 transition-colors cursor-pointer",
                    "focus:outline-none focus-visible:outline-none focus-visible:bg-surface-2",
                    "disabled:opacity-50 disabled:cursor-not-allowed",
                    isSelected
                      ? "bg-brand-soft text-brand font-semibold"
                      : "text-fg hover:bg-surface-2 font-medium"
                  )}
                >
                  <span className="truncate">{opt.label}</span>
                  {isSelected && <Check className="w-3.5 h-3.5 text-brand shrink-0" />}
                </button>
              );
            })
          )}
        </motion.div>
      )}
    </AnimatePresence>
  );

  return (
    <div ref={containerRef} className={cn("relative", className)}>
      <button
        ref={triggerRef}
        id={id}
        type="button"
        disabled={disabled}
        aria-label={ariaLabel}
        aria-haspopup="listbox"
        aria-expanded={open}
        onClick={() => !disabled && setOpen((prev) => !prev)}
        className={cn(
          "w-full px-3 rounded-xl border text-left flex items-center justify-between gap-2 transition-colors cursor-pointer",
          "focus:outline-none focus-visible:outline-none focus-visible:border-brand",
          "disabled:opacity-60 disabled:cursor-not-allowed",
          heightClass,
          variant === "surface" ? "bg-surface" : "bg-surface-2",
          open ? "border-brand" : "border-line hover:border-fg-subtle/50"
        )}
      >
        <span
          className={cn(
            "truncate font-medium",
            selectedOption ? "text-fg" : "text-fg-subtle"
          )}
        >
          {selectedOption ? selectedOption.label : placeholder}
        </span>
        <ChevronDown
          className={cn(
            "w-3.5 h-3.5 shrink-0 text-fg-muted transition-transform duration-150",
            open && "rotate-180 text-brand"
          )}
        />
      </button>

      {typeof document !== "undefined" ? createPortal(menuContent, document.body) : null}
    </div>
  );
}
