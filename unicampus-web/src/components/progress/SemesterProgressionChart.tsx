"use client";

import { memo, useMemo, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { TrendingUp } from "lucide-react";
import { EmptyState } from "@/components/ui";
import type { GradingScale } from "@/types/admin";
import { getMaxGpaForScale } from "@/lib/gradingEngine";
import { semesterMilestones, type SemesterMilestone } from "./progressData";

interface SemesterProgressionChartProps {
  onSelectSemester: (semesterId: string) => void;
  milestones?: SemesterMilestone[];
  gradingScale?: GradingScale;
  isDemoMode?: boolean;
}

export const SemesterProgressionChart = memo(function SemesterProgressionChart({
  onSelectSemester,
  milestones,
  gradingScale = "cgpa_4",
  isDemoMode = true,
}: SemesterProgressionChartProps) {
  const [hoveredChartNode, setHoveredChartNode] = useState<SemesterMilestone | null>(null);

  const activeMilestones = useMemo(() => {
    if (milestones) return milestones;
    return isDemoMode ? semesterMilestones : [];
  }, [isDemoMode, milestones]);

  const maxGpa = getMaxGpaForScale(gradingScale);
  const minScale = isDemoMode && gradingScale === "cgpa_4" ? 3.0 : 0.0;
  const baselineY = 215;
  const topY = 35;
  const plotHeight = baselineY - topY; // 180

  const gridLines = useMemo(() => {
    const steps = 4;
    return Array.from({ length: steps + 1 }, (_, i) => {
      const val = maxGpa - ((maxGpa - minScale) * i) / steps;
      const y = topY + (plotHeight * i) / steps;
      return {
        y,
        label: val.toFixed(2),
        dashed: i < steps,
      };
    });
  }, [maxGpa, minScale, plotHeight]);

  const chartNodes = useMemo(() => {
    const count = activeMilestones.length;
    if (count === 0) return [];
    const leftPad = 64;
    const rightPad = 1150;
    const usableW = rightPad - leftPad;
    const slotW = usableW / count;
    const barW = 48;

    const valueToY = (val: number) => {
      const clamped = Math.min(maxGpa, Math.max(minScale, val));
      const ratio = (clamped - minScale) / Math.max(0.01, maxGpa - minScale);
      return Number((baselineY - ratio * plotHeight).toFixed(1));
    };

    return activeMilestones.map((milestone, idx) => {
      const hitX = Number((leftPad + idx * slotW).toFixed(1));
      const cx = Number((hitX + slotW / 2).toFixed(1));
      const barX = Number((cx - barW / 2).toFixed(1));
      const barY = valueToY(milestone.sgpa);
      const barH = Math.max(6, Number((baselineY - barY).toFixed(1)));
      const labelY = Math.max(20, Number((barY - 7).toFixed(1)));
      const cy = valueToY(milestone.cgpa);
      return {
        milestone,
        hitX,
        hitW: Number(slotW.toFixed(1)),
        barX,
        barY,
        barH,
        cx,
        labelY,
        cy,
      };
    });
  }, [activeMilestones, maxGpa, minScale, plotHeight]);

  const { solidPath, areaPath, projectedPath } = useMemo(() => {
    if (chartNodes.length === 0) {
      return { solidPath: "", areaPath: "", projectedPath: "" };
    }
    const lastIsProjected = Boolean(chartNodes[chartNodes.length - 1]?.milestone.isProjected);
    const solidEndIdx =
      lastIsProjected && chartNodes.length > 1
        ? chartNodes.length - 2
        : chartNodes.length - 1;

    const buildSpline = (pts: typeof chartNodes) => {
      if (pts.length === 0) return "";
      if (pts.length === 1) return `M ${pts[0].cx} ${pts[0].cy}`;
      let d = `M ${pts[0].cx} ${pts[0].cy}`;
      for (let i = 1; i < pts.length; i++) {
        const prev = pts[i - 1];
        const curr = pts[i];
        const midX = Number(((prev.cx + curr.cx) / 2).toFixed(1));
        d += ` C ${midX} ${prev.cy}, ${midX} ${curr.cy}, ${curr.cx} ${curr.cy}`;
      }
      return d;
    };

    const solidPts = chartNodes.slice(0, solidEndIdx + 1);
    const solid = buildSpline(solidPts);
    const area =
      solidPts.length > 1
        ? `${solid} L ${solidPts[solidPts.length - 1].cx} ${baselineY} L ${solidPts[0].cx} ${baselineY} Z`
        : "";

    let projected = "";
    if (lastIsProjected && chartNodes.length > 1) {
      const from = chartNodes[solidEndIdx];
      const to = chartNodes[chartNodes.length - 1];
      const midX = Number(((from.cx + to.cx) / 2).toFixed(1));
      projected = `M ${from.cx} ${from.cy} C ${midX} ${from.cy}, ${midX} ${to.cy}, ${to.cx} ${to.cy}`;
    }

    return { solidPath: solid, areaPath: area, projectedPath: projected };
  }, [chartNodes]);

  const hoveredIdx = hoveredChartNode
    ? chartNodes.findIndex((n) => n.milestone.id === hoveredChartNode.id)
    : -1;
  const hoveredNode = hoveredIdx >= 0 ? chartNodes[hoveredIdx] : null;

  return (
    <div className="w-full">
      <div className="bg-surface border border-line hover:border-brand/40 rounded-2xl p-5 md:p-6 relative transition-colors duration-150">
        <div className="relative z-10">
          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 mb-4">
            <div>
              <h2 className="text-base md:text-lg font-semibold text-fg">
                SGPA vs. Cumulative CGPA Trajectory
              </h2>
              <p className="text-xs text-fg-muted mt-0.5">
                Hover or click on any semester bar to inspect specific term SGPA and cumulative CGPA curve.
              </p>
            </div>

            <div className="flex items-center gap-3.5 font-sans text-xs flex-wrap">
              <div className="flex items-center gap-1.5">
                <span className="w-3.5 h-3.5 rounded bg-surface-2 border-t-2 border-brand" />
                <span className="text-fg-muted">SGPA Bars</span>
              </div>
              <div className="flex items-center gap-1.5">
                <span className="w-3.5 h-1 bg-brand inline-block rounded-full" />
                <span className="text-fg font-medium">Cumulative CGPA Spline</span>
              </div>
              <div className="flex items-center gap-1.5">
                <span className="w-3.5 h-0.5 border-t border-dashed border-success inline-block" />
                <span className="text-success font-medium">Projected</span>
              </div>
            </div>
          </div>

          {chartNodes.length === 0 ? (
            <div className="py-6">
              <EmptyState
                icon={<TrendingUp className="w-6 h-6" />}
                title="No graded terms published yet"
                description="Your term-by-term SGPA and cumulative CGPA trajectory will appear here once exam results are published."
              />
            </div>
          ) : (
            <div className="w-full overflow-x-auto custom-scrollbar">
              <div
                className="w-full min-w-[720px] aspect-[1200/270] relative"
                onMouseLeave={() => setHoveredChartNode(null)}
              >
                <svg
                  className="w-full h-full block select-none"
                  viewBox="0 0 1200 270"
                  preserveAspectRatio="xMidYMid meet"
                  onMouseLeave={() => setHoveredChartNode(null)}
                >
                  <defs>
                    <linearGradient id="chartIndigoGlow" x1="0%" y1="0%" x2="0%" y2="100%">
                      <stop offset="0%" stopColor="var(--brand)" stopOpacity="0.25" />
                      <stop offset="100%" stopColor="var(--brand)" stopOpacity="0.0" />
                    </linearGradient>
                  </defs>

                  {gridLines.map((grid) => (
                    <g key={grid.label}>
                      <line
                        x1="48"
                        y1={grid.y}
                        x2="1175"
                        y2={grid.y}
                        stroke="currentColor"
                        strokeDasharray={grid.dashed ? "3 3" : undefined}
                        strokeWidth="1"
                        className="text-line"
                      />
                      <text
                        x="38"
                        y={grid.y + 4}
                        textAnchor="end"
                        fill="currentColor"
                        fontSize="11"
                        className="text-fg-muted font-sans tabular-nums"
                      >
                        {grid.label}
                      </text>
                    </g>
                  ))}

                  {chartNodes.map(({ milestone, hitX, hitW, barX, barY, barH, cx, labelY }) => {
                    const isHovered = hoveredChartNode?.id === milestone.id;
                    const isProjected = Boolean(milestone.isProjected);

                    return (
                      <g
                        key={milestone.id}
                        role="button"
                        tabIndex={0}
                        aria-label={`${milestone.termName}: SGPA ${milestone.sgpa.toFixed(2)}`}
                        className="cursor-pointer group focus-visible:outline-none"
                        onMouseEnter={() => setHoveredChartNode(milestone)}
                        onFocus={() => setHoveredChartNode(milestone)}
                        onBlur={() => setHoveredChartNode(null)}
                        onClick={() => {
                          setHoveredChartNode(milestone);
                          onSelectSemester(milestone.id);
                        }}
                        onKeyDown={(e) => {
                          if (e.key === "Enter" || e.key === " ") {
                            e.preventDefault();
                            setHoveredChartNode(milestone);
                            onSelectSemester(milestone.id);
                          }
                        }}
                      >
                        <rect x={hitX} y="20" width={hitW} height="235" fill="transparent" />
                        {isProjected ? (
                          <>
                            <rect
                              x={barX}
                              y={barY}
                              width="48"
                              height={barH}
                              rx="4"
                              stroke="var(--success)"
                              strokeDasharray={isHovered ? undefined : "4 3"}
                              strokeWidth={isHovered ? "2" : "1.5"}
                              className={`transition-opacity duration-150 ${
                                isHovered ? "fill-success-light" : "fill-surface-2"
                              }`}
                            />
                            <rect x={barX} y={barY} width="48" height="4" rx="2" fill="var(--success)" />
                            <text
                              x={cx}
                              y={labelY}
                              textAnchor="middle"
                              fontSize="11"
                              fontWeight="700"
                              fill="var(--success)"
                              className="font-sans tabular-nums"
                            >
                              {milestone.sgpa.toFixed(2)}*
                            </text>
                          </>
                        ) : (
                          <>
                            <rect
                              x={barX}
                              y={barY}
                              width="48"
                              height={barH}
                              rx="4"
                              className={`transition-opacity duration-150 ${
                                isHovered
                                  ? "fill-brand-soft stroke-brand stroke-[2]"
                                  : "fill-surface-2 stroke-line group-hover:stroke-brand"
                              }`}
                            />
                            <rect x={barX} y={barY} width="48" height="4" rx="2" fill="var(--brand)" />
                            <text
                              x={cx}
                              y={labelY}
                              textAnchor="middle"
                              fontSize="11"
                              fontWeight={isHovered ? "700" : "600"}
                              className="fill-brand font-sans tabular-nums"
                            >
                              {milestone.sgpa.toFixed(2)}
                            </text>
                          </>
                        )}
                      </g>
                    );
                  })}

                  {areaPath && <path d={areaPath} fill="url(#chartIndigoGlow)" />}

                  {solidPath && (
                    <path
                      d={solidPath}
                      fill="none"
                      stroke="var(--brand)"
                      strokeWidth="3"
                      strokeLinecap="round"
                    />
                  )}

                  {projectedPath && (
                    <path
                      d={projectedPath}
                      fill="none"
                      stroke="var(--brand)"
                      strokeDasharray="5 4"
                      strokeWidth="2.5"
                      strokeLinecap="round"
                    />
                  )}

                  {chartNodes.map(({ milestone, cx, cy }) => {
                    const isHovered = hoveredChartNode?.id === milestone.id;
                    const isProjected = Boolean(milestone.isProjected);
                    const accent = isProjected ? "var(--success)" : "var(--brand)";

                    return (
                      <circle
                        key={`pt-${milestone.id}`}
                        cx={cx}
                        cy={cy}
                        r={isHovered ? "6.5" : "4.5"}
                        fill={isHovered ? accent : "var(--surface)"}
                        stroke={isHovered ? "var(--surface)" : accent}
                        strokeWidth={isHovered ? "2.5" : "2"}
                        className="transition-opacity duration-150"
                      />
                    );
                  })}

                  {chartNodes.map(({ milestone, cx }) => {
                    const isHovered = hoveredChartNode?.id === milestone.id;
                    const isProjected = Boolean(milestone.isProjected);
                    return (
                      <text
                        key={`x-${milestone.id}`}
                        x={cx}
                        y="246"
                        textAnchor="middle"
                        fontSize="12"
                        fontWeight={isHovered ? "700" : "500"}
                        className={
                          isHovered
                            ? isProjected
                              ? "fill-success font-sans"
                              : "fill-brand font-sans"
                            : "fill-fg-muted font-sans"
                        }
                      >
                        {milestone.termShort}
                      </text>
                    );
                  })}
                </svg>

                <AnimatePresence>
                  {hoveredChartNode && hoveredNode && (
                    <motion.div
                      key={hoveredChartNode.id}
                      initial={{ opacity: 0, y: 6, scale: 0.96 }}
                      animate={{ opacity: 1, y: 0, scale: 1 }}
                      exit={{ opacity: 0, y: 6, scale: 0.96 }}
                      transition={{ duration: 0.15, ease: "easeOut" }}
                      className="absolute top-2 bg-surface/95 border border-brand/40 rounded-xl p-3 shadow-lg text-left z-20 pointer-events-none"
                      style={{
                        left: `${((hoveredNode.cx / 1200) * 100).toFixed(2)}%`,
                        transform:
                          hoveredIdx === 0 && chartNodes.length > 1
                            ? "translateX(-20%)"
                            : hoveredIdx === chartNodes.length - 1 && chartNodes.length > 1
                            ? "translateX(-85%)"
                            : "translateX(-50%)",
                      }}
                    >
                      <div className="flex items-center gap-2 pb-1.5 border-b border-line">
                        <span className="w-2 h-2 rounded-full bg-success" />
                        <span className="text-xs font-semibold text-fg whitespace-nowrap">
                          {hoveredChartNode.termName}
                        </span>
                        {hoveredChartNode.honorBadge && (
                          <span className="font-sans text-xs bg-success-light text-success px-1.5 py-0.5 rounded border border-success/20 font-semibold ml-auto whitespace-nowrap">
                            {hoveredChartNode.honorBadge}
                          </span>
                        )}
                      </div>
                      <div className="grid grid-cols-2 gap-x-4 gap-y-1 mt-2 font-sans text-xs tabular-nums">
                        <div>
                          <span className="text-fg-muted">Term SGPA:</span>
                          <span className="text-brand font-semibold ml-1.5">
                            {hoveredChartNode.sgpa.toFixed(2)}
                          </span>
                        </div>
                        <div>
                          <span className="text-fg-muted">Cumulative:</span>
                          <span className="text-fg font-semibold ml-1.5">
                            {hoveredChartNode.cgpa.toFixed(2)}
                          </span>
                        </div>
                        <div>
                          <span className="text-fg-muted">Credits:</span>
                          <span className="text-fg ml-1.5 font-semibold">
                            {hoveredChartNode.credits.toFixed(1)} Cr
                          </span>
                        </div>
                        <div>
                          <span className="text-fg-muted">Standing:</span>
                          <span className="text-success ml-1.5 font-semibold">
                            {hoveredChartNode.ranking}
                          </span>
                        </div>
                      </div>
                    </motion.div>
                  )}
                </AnimatePresence>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
});
