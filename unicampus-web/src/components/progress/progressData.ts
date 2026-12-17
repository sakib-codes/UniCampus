export type GradeScale =
  | "A+"
  | "A"
  | "A-"
  | "B+"
  | "B"
  | "B-"
  | "C+"
  | "C"
  | "D"
  | "F"
  | "Not Graded";

export interface CourseRecord {
  code: string;
  name: string;
  instructor: string;
  section: string;
  credits: number;
  grade: GradeScale;
  gradePoint: number;
  status: "Completed" | "In Progress";
  semester: string;
  rawSemesterName?: string | null;
  examTermId?: string | null;
  examTermName?: string | null;
  isOptionalSubject?: boolean;
  passedComponents?: boolean;
  totalMarks?: number;
}

export interface SemesterMilestone {
  id: string;
  termName: string;
  termShort: string;
  academicYear: string;
  sgpa: number;
  cgpa: number;
  credits: number;
  ranking: string;
  honorBadge?: string;
  isProjected?: boolean;
}

export interface SimCourse {
  code: string;
  name: string;
  credits: number;
  grade: GradeScale;
  isOptionalSubject?: boolean;
}

export const semesterMilestones: SemesterMilestone[] = [];

export const courseDatabase: CourseRecord[] = [];

export const initialSimCourses: SimCourse[] = [];

export const gradePointsMap: Record<GradeScale, number> = {
  "A+": 4.00,
  "A": 3.75,
  "A-": 3.50,
  "B+": 3.25,
  "B": 3.00,
  "B-": 2.75,
  "C+": 2.50,
  "C": 2.25,
  "D": 2.00,
  "F": 0.00,
  "Not Graded": 0.00,
};
