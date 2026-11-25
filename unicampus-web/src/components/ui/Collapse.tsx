"use client";

import React from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { cn } from "./cn";

export interface CollapseProps {
  /** Controls whether the collapsible content is mounted and expanded. */
  open: boolean;
  /** Content rendered inside the animated container. */
  children: React.ReactNode;
  /**
   * Optional spacing utility applied inside the overflow-hidden wrapper
   * (e.g. "pt-3" or "pb-4") so parent `space-y-*` stacks never snap by 16px on mount.
   */
  spacingClassName?: string;
  /** Optional classes applied to the outer motion.div. */
  className?: string;
  /** Set true when inside a `space-y-*` stack to suppress sudden sibling margin jumps. */
  suppressStackMargin?: boolean;
  /** Height animation duration in seconds (default 0.22s). */
  duration?: number;
}

/**
 * Calm Campus smooth height + opacity disclosure primitive.
 * Expands and collapses cards, alerts, accordions, and expandable panels
 * from 0px <-> auto with zero sudden layout snap, honoring prefers-reduced-motion.
 */
export function Collapse({
  open,
  children,
  spacingClassName,
  className,
  suppressStackMargin = false,
  duration = 0.22,
}: CollapseProps) {
  const reduceMotion = useReducedMotion();

  return (
    <AnimatePresence initial={false}>
      {open && (
        <motion.div
          initial={reduceMotion ? { opacity: 1 } : { height: 0, opacity: 0 }}
          animate={reduceMotion ? { opacity: 1 } : { height: "auto", opacity: 1 }}
          exit={reduceMotion ? { opacity: 0 } : { height: 0, opacity: 0 }}
          transition={
            reduceMotion
              ? { duration: 0.01 }
              : {
                  height: { duration, ease: [0.22, 1, 0.36, 1] },
                  opacity: { duration: Math.max(0.14, duration - 0.05), ease: "easeOut" },
                }
          }
          className={cn(
            "overflow-hidden",
            suppressStackMargin && "!mt-0",
            className
          )}
        >
          {spacingClassName ? (
            <div className={spacingClassName}>{children}</div>
          ) : (
            children
          )}
        </motion.div>
      )}
    </AnimatePresence>
  );
}
