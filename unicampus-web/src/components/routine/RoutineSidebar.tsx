"use client";

import { memo, useMemo, useState } from "react";
import { GraduationCap, Users, Check } from "lucide-react";
import ProfileAvatar from "@/components/common/ProfileAvatar";
import { CANONICAL_FACULTY } from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";

const STUDY_CIRCLES = [
  {
    id: "circle-1",
    title: "Algorithms Sprint Practice",
    time: "03:00 PM",
    location: "Central Library 3rd Floor • Collaborative Booth 4",
    members: 3,
  },
  {
    id: "circle-2",
    title: "Database Query Optimization",
    time: "04:30 PM",
    location: "Room 301-A • Seminar Lounge",
    members: 4,
  },
  {
    id: "circle-3",
    title: "System Architecture & Microservices",
    time: "05:15 PM",
    location: "Software Lab 2 • Workstation Row B",
    members: 2,
  },
];

interface RoutineSidebarProps {
  departmentId?: string;
  departmentName?: string;
  isLive?: boolean;
  onNotify?: (message: string) => void;
}

export const RoutineSidebar = memo(function RoutineSidebar({
  departmentId,
  departmentName,
  isLive = false,
  onNotify,
}: RoutineSidebarProps) {
  const [joinedCircles, setJoinedCircles] = useState<string[]>([]);

  const dropInFaculty = useMemo(() => {
    if (!isLive) {
      return [
        {
          id: "demo-1",
          name: "Dr. Farhana Khan",
          schedule: "12:00 PM - 01:30 PM • Room 612",
          status: "Open",
          isOpen: true,
        },
        {
          id: "demo-2",
          name: CANONICAL_FACULTY.name,
          schedule: `${CANONICAL_FACULTY.officeHours.replace("Mon ", "")} • ${CANONICAL_FACULTY.office}`,
          status: "By Appt",
          isOpen: false,
        },
      ];
    }

    const teachers = adminService
      .getProfiles()
      .filter((p) => p.role === "teacher" && p.account_status !== "rejected");
    const deptTeachers = teachers.filter(
      (t) =>
        (departmentId && t.department_id === departmentId) ||
        (departmentName &&
          (t.department_name || "").toLowerCase() === departmentName.toLowerCase())
    );
    const list = (deptTeachers.length > 0 ? deptTeachers : teachers).slice(0, 3);
    return list.map((t, idx) => ({
      id: t.id,
      name: t.full_name || "Department Faculty",
      schedule: `${t.teacher_qualifications?.designation || "Faculty"} • ${t.department_name || "Academic Dept"}`,
      status: idx === 0 ? "Open" : "By Appt",
      isOpen: idx === 0,
    }));
  }, [departmentId, departmentName, isLive]);

  const handleToggleCircle = (circleId: string, title: string) => {
    setJoinedCircles((prev) => {
      const alreadyJoined = prev.includes(circleId);
      const next = alreadyJoined
        ? prev.filter((id) => id !== circleId)
        : [...prev, circleId];
      onNotify?.(
        alreadyJoined
          ? `Left "${title}" study circle.`
          : `Joined "${title}"! Room reminder added to your schedule.`
      );
      return next;
    });
  };

  return (
    <div className="lg:col-span-4 space-y-4">
      {/* Widget 1: Faculty Drop-In Hours Today */}
      <div className="bg-surface border border-line rounded-2xl p-5">
        <div className="flex items-center justify-between pb-3 border-b border-line">
          <div className="flex items-center gap-2">
            <div className="w-7 h-7 rounded-lg bg-success-light text-success flex items-center justify-center shrink-0">
              <GraduationCap className="w-4 h-4" aria-hidden="true" />
            </div>
            <h3 className="font-sans font-semibold text-sm text-fg">
              Faculty Drop-In Hours
            </h3>
          </div>
          <span className="text-xs font-sans text-fg-muted">Today</span>
        </div>

        <div className="mt-3.5 space-y-2.5">
          {dropInFaculty.length === 0 ? (
            <p className="text-xs text-fg-muted py-2 text-center">
              No department faculty office hours published yet.
            </p>
          ) : (
            dropInFaculty.map((fac) => (
              <div
                key={fac.id}
                className="p-2.5 rounded-xl bg-surface-2 border border-line flex items-center justify-between gap-2"
              >
                <div className="flex items-center gap-2 min-w-0">
                  <ProfileAvatar
                    alt={fac.name}
                    size="xs"
                    className="w-6 h-6 border border-line shrink-0"
                  />
                  <div className="min-w-0">
                    <p className="text-xs font-semibold text-fg truncate">
                      {fac.name}
                    </p>
                    <p className="text-xs font-sans tabular-nums text-fg-muted truncate">
                      {fac.schedule}
                    </p>
                  </div>
                </div>
                <span
                  className={`px-2 py-0.5 rounded-full text-xs font-semibold shrink-0 ${
                    fac.isOpen
                      ? "bg-success-light text-success border border-success/25"
                      : "bg-surface border border-line text-fg-muted"
                  }`}
                >
                  {fac.status}
                </span>
              </div>
            ))
          )}
        </div>
      </div>

      {/* Widget 2: Class Study Groups & Peers */}
      <div className="bg-surface border border-line rounded-2xl p-5">
        <div className="flex items-center justify-between pb-3 border-b border-line">
          <div className="flex items-center gap-2">
            <div className="w-7 h-7 rounded-lg bg-brand-soft text-brand flex items-center justify-center shrink-0">
              <Users className="w-4 h-4" aria-hidden="true" />
            </div>
            <h3 className="font-sans font-semibold text-sm text-fg">
              Peer Study Circles
            </h3>
          </div>
          <span className="text-xs font-sans tabular-nums text-success font-semibold px-2 py-0.5 rounded-full bg-success-light border border-success/25">
            {STUDY_CIRCLES.length} Active
          </span>
        </div>

        <div className="mt-3.5 space-y-2.5">
          {STUDY_CIRCLES.map((circle) => {
            const isJoined = joinedCircles.includes(circle.id);
            const memberCount = circle.members + (isJoined ? 1 : 0);
            return (
              <div
                key={circle.id}
                className="p-3 rounded-xl bg-surface-2 border border-line space-y-1.5"
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="text-xs font-semibold text-fg">
                    {circle.title}
                  </span>
                  <span className="font-sans tabular-nums text-xs font-semibold text-brand shrink-0">
                    {circle.time}
                  </span>
                </div>
                <p className="text-xs text-fg-muted">{circle.location}</p>
                <div className="flex items-center justify-between pt-1">
                  <span className="text-xs text-fg-muted font-medium font-sans tabular-nums">
                    {memberCount} members joined
                  </span>
                  <button
                    type="button"
                    onClick={() => handleToggleCircle(circle.id, circle.title)}
                    className={`text-xs font-semibold hover:underline cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded inline-flex items-center gap-1 ${
                      isJoined ? "text-success" : "text-brand"
                    }`}
                  >
                    {isJoined ? (
                      <>
                        <Check className="w-3.5 h-3.5" aria-hidden="true" />
                        <span>Joined</span>
                      </>
                    ) : (
                      <span>Join Circle</span>
                    )}
                  </button>
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
});
