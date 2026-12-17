"use client";

import React from "react";
import { motion, useReducedMotion } from "framer-motion";
import { cn } from "./cn";

export interface MotionSectionProps {
  children: React.ReactNode;
  delay?: number;
  yOffset?: number;
  className?: string;
}

/**
 * Crisp, restrained 200ms entrance for dashboard heroes, panels, and cards.
 * Uses GPU-composited opacity + subtle translateY, strictly honoring prefers-reduced-motion.
 */
export function MotionSection({
  children,
  delay = 0,
  yOffset = 8,
  className,
}: MotionSectionProps) {
  const reduceMotion = useReducedMotion();

  return (
    <motion.div
      initial={reduceMotion ? false : { opacity: 0, y: yOffset }}
      animate={{ opacity: 1, y: 0 }}
      transition={
        reduceMotion
          ? { duration: 0 }
          : {
              duration: 0.22,
              delay,
              ease: [0.22, 1, 0.36, 1],
            }
      }
      className={className}
    >
      {children}
    </motion.div>
  );
}

export interface MotionStaggerProps {
  children: React.ReactNode;
  className?: string;
  staggerDelay?: number;
  delayChildren?: number;
}

/**
 * Container that micro-staggers direct <MotionItem /> children (35ms cadence)
 * so KPI grids and bento rows settle smoothly within <320ms.
 */
export function MotionStagger({
  children,
  className,
  staggerDelay = 0.04,
  delayChildren = 0.02,
}: MotionStaggerProps) {
  const reduceMotion = useReducedMotion();

  return (
    <motion.div
      initial={reduceMotion ? false : "hidden"}
      animate="visible"
      variants={{
        hidden: {},
        visible: {
          transition: reduceMotion
            ? { duration: 0 }
            : {
                staggerChildren: staggerDelay,
                delayChildren,
              },
        },
      }}
      className={className}
    >
      {children}
    </motion.div>
  );
}

export interface MotionItemProps {
  children: React.ReactNode;
  className?: string;
}

export function MotionItem({ children, className }: MotionItemProps) {
  const reduceMotion = useReducedMotion();

  return (
    <motion.div
      variants={
        reduceMotion
          ? {
              hidden: { opacity: 1, y: 0 },
              visible: { opacity: 1, y: 0, transition: { duration: 0 } },
            }
          : {
              hidden: { opacity: 0, y: 8 },
              visible: {
                opacity: 1,
                y: 0,
                transition: {
                  duration: 0.2,
                  ease: [0.22, 1, 0.36, 1],
                },
              },
            }
      }
      className={cn(className)}
    >
      {children}
    </motion.div>
  );
}
