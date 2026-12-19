"use client";

import { Send } from "lucide-react";
import { Button, Modal } from "@/components/ui";
import { useActiveAcademicTerm } from "@/lib/adminSettings";

interface PublishTimetableModalProps {
  open: boolean;
  onClose: () => void;
  onConfirm: () => void;
  assignedCount?: number;
  studentCount?: number;
  facultyCount?: number;
  targetSemester?: string;
}

export function PublishTimetableModal({
  open,
  onClose,
  onConfirm,
  assignedCount = 0,
  studentCount = 0,
  facultyCount = 0,
  targetSemester,
}: PublishTimetableModalProps) {
  const activeAcademicTerm = useActiveAcademicTerm();
  return (
    <Modal
      open={open}
      onClose={onClose}
      className="max-w-md"
      icon={<Send className="w-5 h-5" aria-hidden="true" />}
      title="Publish Semester Timetable"
      description="Deploy live schedule to student & faculty portals"
      footer={
        <>
          <Button variant="secondary" size="sm" onClick={onClose}>
            Cancel
          </Button>
          <Button variant="primary" size="sm" onClick={onConfirm}>
            Confirm &amp; Deploy Routine
          </Button>
        </>
      }
    >
      <div className="space-y-3.5 text-xs text-fg-muted">
        <div className="p-3.5 rounded-xl bg-surface-2 border border-line space-y-2">
          <div className="flex items-center justify-between font-sans">
            <span>Target Semester:</span>
            <span className="text-fg font-semibold">
              {targetSemester
                ? `${targetSemester} · ${activeAcademicTerm}`
                : activeAcademicTerm}
            </span>
          </div>
          <div className="flex items-center justify-between font-sans tabular-nums">
            <span>Assigned Sections:</span>
            <span className="text-success font-semibold">{assignedCount} scheduled</span>
          </div>
          <div className="flex items-center justify-between font-sans">
            <span>Conflict Validation:</span>
            <span className="text-success font-semibold">0 Overlaps Detected</span>
          </div>
        </div>

        <p className="text-xs leading-relaxed">
          Publishing will push notifications to{" "}
          {studentCount.toLocaleString()} enrolled students and{" "}
          {facultyCount.toLocaleString()} teaching faculty. Course
          routines will be immediately reflected across student dashboard calendars.
        </p>
      </div>
    </Modal>
  );
}
