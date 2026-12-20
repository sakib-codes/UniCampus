"use client";

import { useEffect, useState } from "react";
import { HelpCircle, Send } from "lucide-react";
import { Button, Modal, Select } from "@/components/ui";
import type { ToastTone } from "@/components/ui/Toast";
import { sanitizeHttpUrl } from "@/components/routine/routineData";
import { supabaseSyncBridge, type SyncStudentInquiry } from "@/lib/supabase/syncBridge";
import type { Profile } from "@/types/admin";

export interface InquiryTeacherOption {
  id: string;
  name: string;
  courses?: string[];
}

interface StudentInquiryModalProps {
  open: boolean;
  onClose: () => void;
  currentUser: Profile | null;
  studentId: string;
  studentName: string;
  isDemoMode: boolean;
  maintenanceLocked?: boolean;
  preselectedTeacher?: InquiryTeacherOption;
  teacherOptions?: InquiryTeacherOption[];
  availableCourses?: string[];
  initialSubject?: string;
  initialInquiryType?: "general" | "medical" | "advising";
  initialCourseCode?: string;
  onSubmitted?: (inquiry: SyncStudentInquiry) => void;
  onNotify?: (message: string, tone?: ToastTone) => void;
}

export function StudentInquiryModal({
  open,
  onClose,
  currentUser,
  studentId,
  studentName,
  isDemoMode,
  maintenanceLocked = false,
  preselectedTeacher,
  teacherOptions = [],
  availableCourses = [],
  initialSubject = "",
  initialInquiryType = "general",
  initialCourseCode = "",
  onSubmitted,
  onNotify,
}: StudentInquiryModalProps) {
  const isLive = !isDemoMode && supabaseSyncBridge.isLive();

  const [teacherId, setTeacherId] = useState<string>(
    preselectedTeacher?.id || teacherOptions[0]?.id || ""
  );
  const [courseCode, setCourseCode] = useState<string>(
    initialCourseCode || availableCourses[0] || ""
  );
  const [inquiryType, setInquiryType] = useState<"general" | "medical" | "advising">(
    initialInquiryType
  );
  const [subject, setSubject] = useState(initialSubject);
  const [message, setMessage] = useState("");
  const [attachmentName, setAttachmentName] = useState("");
  const [attachmentUrl, setAttachmentUrl] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  useEffect(() => {
    if (!open) return;
    queueMicrotask(() => {
      const nextTeacherId = preselectedTeacher?.id || teacherOptions[0]?.id || "";
      setTeacherId(nextTeacherId);
      const matchedTeacher =
        preselectedTeacher || teacherOptions.find((t) => t.id === nextTeacherId);
      const defaultCourse =
        initialCourseCode ||
        availableCourses[0] ||
        matchedTeacher?.courses?.[0] ||
        "";
      setCourseCode(defaultCourse);
      setInquiryType(initialInquiryType);
      setSubject(initialSubject);
      setErrorMsg(null);
    });
  }, [
    availableCourses,
    initialCourseCode,
    initialInquiryType,
    initialSubject,
    open,
    preselectedTeacher,
    teacherOptions,
  ]);

  const resolvedTeacher =
    preselectedTeacher || teacherOptions.find((t) => t.id === teacherId) || null;
  const courseList =
    availableCourses.length > 0
      ? availableCourses
      : resolvedTeacher?.courses && resolvedTeacher.courses.length > 0
      ? resolvedTeacher.courses
      : [];

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (maintenanceLocked) {
      setErrorMsg("Maintenance mode is active. Submissions are temporarily paused.");
      return;
    }
    const cleanCourse = courseCode.trim().toUpperCase();
    const cleanMessage = message.trim();
    if (!cleanCourse || !cleanMessage) {
      setErrorMsg("Course code and inquiry message are required.");
      return;
    }
    const cleanAttachmentUrl = attachmentUrl.trim()
      ? sanitizeHttpUrl(attachmentUrl)
      : null;
    if (attachmentUrl.trim() && !cleanAttachmentUrl) {
      setErrorMsg("Attachment link must be a valid http:// or https:// URL.");
      return;
    }

    setSubmitting(true);
    setErrorMsg(null);
    try {
      if (isLive && currentUser?.id) {
        const created = await supabaseSyncBridge.createStudentInquiry({
          studentProfileId: currentUser.id,
          studentId,
          studentName,
          teacherProfileId: resolvedTeacher?.id || null,
          teacherName: resolvedTeacher?.name || null,
          courseCode: cleanCourse,
          subject: subject.trim() || "Course Inquiry",
          message: cleanMessage,
          attachmentName: attachmentName.trim() || null,
          attachmentUrl: cleanAttachmentUrl,
          inquiryType,
        });
        if (!created) {
          setErrorMsg("Failed to submit inquiry. Please verify your session and retry.");
          return;
        }
        onSubmitted?.(created);
      } else {
        const nowIso = new Date().toISOString();
        const demoCreated: SyncStudentInquiry = {
          id: `demo-inq-${Date.now()}`,
          studentProfileId: currentUser?.id || "demo-student",
          studentId,
          studentName,
          teacherProfileId: resolvedTeacher?.id || null,
          teacherName: resolvedTeacher?.name || null,
          courseCode: cleanCourse,
          subject: subject.trim() || "Course Inquiry",
          message: cleanMessage,
          attachmentName: attachmentName.trim() || null,
          attachmentUrl: cleanAttachmentUrl,
          inquiryType,
          status: "open",
          replyText: null,
          repliedAt: null,
          createdAt: nowIso,
          updatedAt: nowIso,
        };
        onSubmitted?.(demoCreated);
      }

      onNotify?.("Inquiry submitted to faculty for review.", "success");
      setSubject("");
      setMessage("");
      setAttachmentName("");
      setAttachmentUrl("");
      setInquiryType("general");
      onClose();
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <Modal
      open={open}
      onClose={() => {
        if (!submitting) onClose();
      }}
      size="md"
      title={
        <div className="flex items-center gap-2.5">
          <div className="w-8 h-8 rounded-xl bg-brand-soft text-brand flex items-center justify-center shrink-0">
            <HelpCircle className="w-4 h-4" aria-hidden="true" />
          </div>
          <span>Submit Course or Advising Inquiry</span>
        </div>
      }
      description={
        resolvedTeacher
          ? `Direct faculty inquiry to ${resolvedTeacher.name}`
          : "Send a course question, advising request, or medical leave note."
      }
    >
      <form onSubmit={(e) => void handleSubmit(e)} className="space-y-4">
        {!preselectedTeacher && teacherOptions.length > 0 && (
          <div className="space-y-1.5">
            <label htmlFor="inquiry-teacher" className="block text-xs font-semibold text-fg">
              Faculty Member
            </label>
            <Select
              id="inquiry-teacher"
              ariaLabel="Faculty Member"
              value={teacherId}
              onChange={setTeacherId}
              options={teacherOptions.map((t) => ({ value: t.id, label: t.name }))}
              size="md"
              variant="surface2"
            />
          </div>
        )}

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div className="space-y-1.5">
            <label htmlFor="inquiry-course" className="block text-xs font-semibold text-fg">
              Course Code
            </label>
            {courseList.length > 0 ? (
              <Select
                id="inquiry-course"
                ariaLabel="Course Code"
                value={courseCode}
                onChange={setCourseCode}
                options={courseList.map((c) => ({ value: c, label: c }))}
                size="md"
                variant="surface2"
              />
            ) : (
              <input
                id="inquiry-course"
                type="text"
                required
                value={courseCode}
                onChange={(e) => setCourseCode(e.target.value)}
                placeholder="e.g. CSE-3101"
                className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg font-mono focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
              />
            )}
          </div>

          <div className="space-y-1.5">
            <label htmlFor="inquiry-type" className="block text-xs font-semibold text-fg">
              Inquiry Type
            </label>
            <Select
              id="inquiry-type"
              ariaLabel="Inquiry Type"
              value={inquiryType}
              onChange={(val) =>
                setInquiryType(val as "general" | "medical" | "advising")
              }
              options={[
                { value: "general", label: "General Question" },
                { value: "advising", label: "Course Advising" },
                { value: "medical", label: "Medical Leave Excusal" },
              ]}
              size="md"
              variant="surface2"
            />
          </div>
        </div>

        <div className="space-y-1.5">
          <label htmlFor="inquiry-subject" className="block text-xs font-semibold text-fg">
            Subject
          </label>
          <input
            id="inquiry-subject"
            type="text"
            value={subject}
            onChange={(e) => setSubject(e.target.value)}
            placeholder="e.g. Assignment clarification or medical absence note"
            className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
          />
        </div>

        <div className="space-y-1.5">
          <label htmlFor="inquiry-message" className="block text-xs font-semibold text-fg">
            Message
          </label>
          <textarea
            id="inquiry-message"
            rows={3}
            required
            value={message}
            onChange={(e) => setMessage(e.target.value)}
            placeholder="Describe your question, consultation topic, or supporting details..."
            className="w-full px-3 py-2.5 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
          />
        </div>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div className="space-y-1.5">
            <label
              htmlFor="inquiry-attachment-name"
              className="block text-xs font-semibold text-fg"
            >
              Attachment Label (Optional)
            </label>
            <input
              id="inquiry-attachment-name"
              type="text"
              value={attachmentName}
              onChange={(e) => setAttachmentName(e.target.value)}
              placeholder={
                inquiryType === "medical" ? "e.g. Medical Certificate.pdf" : "e.g. Lab Draft.pdf"
              }
              className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
          </div>

          <div className="space-y-1.5">
            <label
              htmlFor="inquiry-attachment-url"
              className="block text-xs font-semibold text-fg"
            >
              Document Link (Optional)
            </label>
            <input
              id="inquiry-attachment-url"
              type="url"
              value={attachmentUrl}
              onChange={(e) => setAttachmentUrl(e.target.value)}
              placeholder="https://..."
              className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
          </div>
        </div>

        {errorMsg && (
          <div
            role="alert"
            className="p-3 rounded-xl bg-danger-light border border-danger/25 text-xs text-danger"
          >
            {errorMsg}
          </div>
        )}

        <div className="flex items-center justify-end gap-2 pt-1">
          <Button
            type="button"
            variant="ghost"
            size="sm"
            className="min-h-[44px]"
            disabled={submitting}
            onClick={onClose}
          >
            Cancel
          </Button>
          <Button
            type="submit"
            variant="primary"
            size="sm"
            className="min-h-[44px]"
            disabled={maintenanceLocked || submitting || !message.trim()}
            leftIcon={<Send className="w-3.5 h-3.5" />}
          >
            {submitting ? "Submitting..." : "Submit Inquiry"}
          </Button>
        </div>
      </form>
    </Modal>
  );
}
