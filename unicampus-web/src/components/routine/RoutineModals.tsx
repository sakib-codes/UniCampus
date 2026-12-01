"use client";

import { useEffect, useState } from "react";
import { Select } from "@/components/ui/Select";

import { CalendarPlus, Send, CheckCircle2 } from "lucide-react";
import { Modal, Button } from "@/components/ui";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";

interface CalendarSyncModalProps {
  open: boolean;
  syncSuccess: boolean;
  onClose: () => void;
  onSync: () => void;
  targetEmail?: string;
  eventCount?: number;
  semesterLabel?: string;
}

export function CalendarSyncModal({
  open,
  syncSuccess,
  onClose,
  onSync,
  targetEmail,
  eventCount = 0,
  semesterLabel,
}: CalendarSyncModalProps) {
  return (
    <Modal
      open={open}
      onClose={onClose}
      size="sm"
      title={
        <div className="flex items-center gap-2.5">
          <div className="w-8 h-8 rounded-xl bg-brand-soft text-brand flex items-center justify-center shrink-0">
            <CalendarPlus className="w-4 h-4" aria-hidden="true" />
          </div>
          <span>Calendar Export (.ICS)</span>
        </div>
      }
      description={`${semesterLabel || ACTIVE_TERM} • ${eventCount} Weekly ${
        eventCount === 1 ? "Event" : "Events"
      }`}
      footer={
        <div className="flex items-center justify-end gap-2.5 w-full">
          <Button type="button" variant="ghost" size="sm" onClick={onClose}>
            Close
          </Button>
          {!syncSuccess && (
            <Button
              type="button"
              variant="primary"
              size="sm"
              disabled={eventCount === 0}
              onClick={onSync}
            >
              Download .ICS
            </Button>
          )}
        </div>
      }
    >
      {syncSuccess ? (
        <div className="p-6 rounded-2xl bg-success-light border border-success/25 text-center space-y-2">
          <CheckCircle2 className="w-10 h-10 text-success mx-auto" aria-hidden="true" />
          <h3 className="font-semibold text-sm text-success">
            Calendar File Downloaded!
          </h3>
          <p className="text-xs text-fg-muted">
            Import the downloaded .ics file into Google Calendar, Apple Calendar, or Outlook to enable 10-minute class reminders.
          </p>
        </div>
      ) : (
        <div className="space-y-4">
          <div className="p-4 rounded-2xl bg-surface-2 border border-line space-y-2.5 text-xs">
            <div className="flex items-center justify-between gap-2 text-fg">
              <span>Account Profile:</span>
              <span className="font-sans font-semibold text-fg truncate max-w-[200px]">
                {targetEmail || "Not configured"}
              </span>
            </div>
            <div className="flex items-center justify-between gap-2 text-fg">
              <span>Reminders:</span>
              <span className="font-sans tabular-nums text-success font-semibold">
                10 mins before class
              </span>
            </div>
            <div className="flex items-center justify-between gap-2 text-fg">
              <span>Format:</span>
              <span className="font-sans text-brand font-semibold">RFC 5545 (.ics)</span>
            </div>
          </div>

          <p className="text-xs text-fg-muted leading-relaxed">
            {eventCount > 0
              ? "Downloading generates a recurring weekly calendar file with all scheduled classes, room locations, and instructor details."
              : "No published weekly routine slots are available yet to export."}
          </p>
        </div>
      )}
    </Modal>
  );
}

export interface SwapCourseOption {
  value: string;
  label: string;
  courseCode?: string;
  section?: string;
  departmentId?: string | null;
}

interface SwapRequestModalProps {
  open: boolean;
  submitted: boolean;
  onClose: () => void;
  onSubmit: (payload: {
    courseSlot: string;
    courseCode?: string;
    currentSection?: string;
    departmentId?: string | null;
    proposedTime: string;
    reason: string;
  }) => void;
  courseOptions?: SwapCourseOption[];
  maintenanceLocked?: boolean;
  isDemoMode?: boolean;
  submitting?: boolean;
}

export function SwapRequestModal({
  open,
  submitted,
  onClose,
  onSubmit,
  courseOptions = [],
  maintenanceLocked = false,
  isDemoMode = false,
  submitting = false,
}: SwapRequestModalProps) {
  const [selectedSlot, setSelectedSlot] = useState(courseOptions[0]?.value || "");
  const [proposedTime, setProposedTime] = useState("");
  const [reason, setReason] = useState("");

  useEffect(() => {
    if (open) {
      queueMicrotask(() => {
        setSelectedSlot((prev) =>
          courseOptions.some((opt) => opt.value === prev)
            ? prev
            : courseOptions[0]?.value || ""
        );
      });
    }
  }, [courseOptions, open]);

  const handleFormSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (maintenanceLocked || submitting || !selectedSlot) return;
    const matched = courseOptions.find((opt) => opt.value === selectedSlot);
    onSubmit({
      courseSlot: selectedSlot,
      courseCode: matched?.courseCode,
      currentSection: matched?.section,
      departmentId: matched?.departmentId ?? null,
      proposedTime: proposedTime.trim(),
      reason: reason.trim(),
    });
    setProposedTime("");
    setReason("");
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      size="md"
      title={
        <div className="flex items-center gap-2.5">
          <div className="w-8 h-8 rounded-xl bg-brand-soft text-brand flex items-center justify-center shrink-0">
            <Send className="w-4 h-4" aria-hidden="true" />
          </div>
          <span>Request Reschedule or Swap</span>
        </div>
      }
      description="Academic Council & Department Routine Committee"
    >
      {submitted ? (
        <div className="p-6 rounded-2xl bg-success-light border border-success/25 text-center space-y-2">
          <CheckCircle2 className="w-10 h-10 text-success mx-auto" aria-hidden="true" />
          <h3 className="font-semibold text-sm text-success">
            {isDemoMode ? "Request Logged for Review!" : "Swap Request Submitted!"}
          </h3>
          <p className="text-xs text-fg-muted">
            {isDemoMode
              ? "Your reschedule proposal has been recorded locally for demo preview."
              : "Your section swap / reschedule request is now pending review by your department faculty and admin."}
          </p>
        </div>
      ) : (
        <form onSubmit={handleFormSubmit} className="space-y-4">
          <div className="space-y-1.5">
            <label
              htmlFor="swap-course-slot"
              className="block text-xs font-semibold text-fg"
            >
              Select Course Slot to Adjust
            </label>
            <Select
              id="swap-course-slot"
              ariaLabel="Select Course Slot to Adjust"
              value={selectedSlot}
              onChange={setSelectedSlot}
              disabled={courseOptions.length === 0 || maintenanceLocked}
              placeholder={
                courseOptions.length === 0
                  ? "No scheduled slots available"
                  : "Select a course slot..."
              }
              options={courseOptions}
              size="lg"
              variant="surface2"
            />
          </div>

          <div className="space-y-1.5">
            <label
              htmlFor="swap-proposed-time"
              className="block text-xs font-semibold text-fg"
            >
              Proposed Day &amp; Time Slot
            </label>
            <input
              id="swap-proposed-time"
              type="text"
              required
              disabled={maintenanceLocked || courseOptions.length === 0}
              value={proposedTime}
              onChange={(e) => setProposedTime(e.target.value)}
              placeholder="e.g. Wednesday 03:00 PM - 04:30 PM"
              className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand focus-visible:border-brand disabled:opacity-50"
            />
          </div>

          <div className="space-y-1.5">
            <label
              htmlFor="swap-reason"
              className="block text-xs font-semibold text-fg"
            >
              Reason for Reschedule / Swap
            </label>
            <textarea
              id="swap-reason"
              rows={3}
              required
              disabled={maintenanceLocked || courseOptions.length === 0}
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              placeholder="Describe schedule conflict or room preference..."
              className="w-full px-3.5 py-2.5 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand focus-visible:border-brand disabled:opacity-50"
            />
          </div>

          <div className="flex items-center justify-end gap-2.5 pt-2">
            <Button type="button" variant="ghost" size="sm" onClick={onClose}>
              Cancel
            </Button>
            <Button
              type="submit"
              variant="primary"
              size="sm"
              className="min-h-[44px]"
              disabled={maintenanceLocked || submitting || courseOptions.length === 0 || !selectedSlot}
            >
              {submitting ? "Submitting..." : "Submit Proposal"}
            </Button>
          </div>
        </form>
      )}
    </Modal>
  );
}
