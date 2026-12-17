export type StudentAvatarTone = "brand" | "success" | "warning" | "danger" | "info" | "neutral";

export type Student = {
  id: string;
  name: string;
  studentId: string;
  semester: string;
  section: string;
  department: string;
  departmentName?: string;
  email?: string;
  phone?: string;
  programName?: string | null;
  skills: string[];
  isActive: boolean;
  activeStatusText: string;
  avatarTone: StudentAvatarTone;
};

export const AVATAR_TONE_CLASSES: Record<StudentAvatarTone, string> = {
  brand: "bg-brand-soft text-brand border-brand/30",
  success: "bg-success-light text-success border-success/30",
  warning: "bg-warning-light text-warning border-warning/30",
  danger: "bg-danger-light text-danger border-danger/30",
  info: "bg-info-light text-info border-info/30",
  neutral: "bg-surface-2 text-fg-muted border-line",
};

export const STUDENTS_DATA: Student[] = [];

export const STUDENT_FILTER_TABS = [
  { id: "all", label: "All Peers" },
  { id: "cse", label: "My Department" },
  { id: "sem6", label: "My Semester" },
  { id: "active", label: "Good Standing" },
];
