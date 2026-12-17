export type MaterialFormat = "PDF" | "ZIP" | "PPTX" | "SQL";

export type MaterialItem = {
  id: string;
  courseCode: string;
  courseName: string;
  title: string;
  instructor: string;
  instructorAvatar?: string;
  uploadedAt: string;
  fileSize: string;
  moduleTag: string;
  format: MaterialFormat;
  downloads: number;
  fileUrl?: string | null;
};

export type CourseGroup = {
  courseCode: string;
  courseName: string;
  totalFiles: number;
  modulesCount: number;
  items: MaterialItem[];
};

export const FORMAT_BADGE_CLASSES: Record<MaterialFormat, string> = {
  PDF: "bg-danger-light text-danger border-danger/25",
  ZIP: "bg-warning-light text-warning border-warning/25",
  PPTX: "bg-brand-soft text-brand border-brand/25",
  SQL: "bg-success-light text-success border-success/25",
};

export const COURSE_GROUPS: CourseGroup[] = [];

export const COURSE_FILTER_OPTIONS: { id: string; label: string }[] = [
  { id: "all", label: "All Courses" },
];

export const TYPE_FILTER_OPTIONS = [
  { id: "all", label: "All Types" },
  { id: "PDF", label: "Lecture Notes (.PDF)" },
  { id: "PPTX", label: "Slides (.PPTX)" },
  { id: "ZIP", label: "Code Archives (.ZIP)" },
  { id: "SQL", label: "Databases (.SQL)" },
];
