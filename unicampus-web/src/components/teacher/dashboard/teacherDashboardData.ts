import { teacherService } from "@/lib/services/teacherService";
import type { SyncStudentInquiry } from "@/lib/supabase/syncBridge";

export interface TeachingSession {
  id: string;
  timeSlot: string;
  courseCode: string;
  courseTitle: string;
  section: string;
  room: string;
  enrolledCount: number;
  isNext?: boolean;
}

export interface StudentInquiry {
  id: string;
  name: string;
  studentId: string;
  courseCode: string;
  timeAgo: string;
  message: string;
  subject?: string;
  inquiryType?: "general" | "medical" | "advising";
  attachment?: {
    name: string;
    type: "pdf" | "medical";
    url?: string | null;
  };
  hasApproveAction?: boolean;
  status?: "pending" | "open" | "replied" | "approved" | "closed";
  replyText?: string | null;
  repliedAt?: string | null;
  teacherProfileId?: string | null;
  teacherName?: string | null;
}

export function formatInquiryTimeAgo(iso: string): string {
  const ts = Date.parse(iso);
  if (Number.isNaN(ts)) return "Recently";
  const diffMins = Math.max(0, Math.floor((Date.now() - ts) / 60000));
  if (diffMins < 1) return "Just now";
  if (diffMins < 60) return `${diffMins}m ago`;
  const diffHours = Math.floor(diffMins / 60);
  if (diffHours < 24) return `${diffHours}h ago`;
  const diffDays = Math.floor(diffHours / 24);
  return `${diffDays}d ago`;
}

export function mapSyncInquiryToUi(row: SyncStudentInquiry): StudentInquiry {
  const hasAttachment = Boolean(row.attachmentName || row.attachmentUrl);
  return {
    id: row.id,
    name: row.studentName,
    studentId: row.studentId || "ID Pending",
    courseCode: row.courseCode,
    timeAgo: formatInquiryTimeAgo(row.createdAt),
    message: row.message,
    subject: row.subject,
    inquiryType: row.inquiryType,
    attachment: hasAttachment
      ? {
          name:
            row.attachmentName ||
            (row.inquiryType === "medical" ? "Medical slip" : "Attachment"),
          type: row.inquiryType === "medical" ? "medical" : "pdf",
          url: row.attachmentUrl,
        }
      : undefined,
    hasApproveAction: row.inquiryType === "medical",
    status: row.status,
    replyText: row.replyText,
    repliedAt: row.repliedAt,
    teacherProfileId: row.teacherProfileId,
    teacherName: row.teacherName,
  };
}

function formatCompactRange(startTime: string, endTime: string): string {
  const startMeridiem = startTime.slice(-2);
  const endMeridiem = endTime.slice(-2);
  const startClean = startTime.replace(/\s*(AM|PM)$/i, "");
  if (startMeridiem === endMeridiem) {
    return `${startClean} - ${endTime}`;
  }
  return `${startTime} - ${endTime}`;
}

const CANONICAL_SECTION_ENROLLMENT: Record<string, number> = {};

export const SCHEDULE_SESSIONS: TeachingSession[] = teacherService
  .getRoutine()
  .filter((slot) => slot.day === "Monday" && slot.type !== "Consultation")
  .map((slot, idx) => ({
    id: slot.id,
    timeSlot: formatCompactRange(slot.startTime, slot.endTime),
    courseCode: slot.courseCode,
    courseTitle: slot.courseTitle,
    section: slot.section,
    room: slot.room,
    enrolledCount:
      CANONICAL_SECTION_ENROLLMENT[`${slot.courseCode}|${slot.section}`] ?? 0,
    isNext: idx === 0,
  }));

export const TOTAL_ASSIGNED_STUDENTS = SCHEDULE_SESSIONS.reduce(
  (sum, s) => sum + s.enrolledCount,
  0
);

export const ANNOUNCEMENT_SECTION_OPTIONS: { value: string; label: string }[] = [];

export const INITIAL_INQUIRIES: StudentInquiry[] = [];
