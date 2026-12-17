import type {
  BillingModel,
  CreditMode,
  DepartmentBillingModel,
  DepartmentCreditMode,
  ProgramTierCategory,
  SubjectCreditMode,
} from "@/types/admin";

export interface DepartmentData {
  id: string;
  code: string;
  codeNumber: string;
  division: string;
  name: string;
  initials: string;
  hodName: string;
  hodRole: string;
  hodBadge: string;
  headTeacherId?: string | null;
  deptAdminId?: string | null;
  deptAdminName?: string | null;
  deptAdminEmail?: string | null;
  office: string;
  totalStudents: number;
  totalFaculty: number;
  totalSemesters?: number;
  programId?: string | null;
  programName?: string;
  programShortLabel?: string;
  programTier?: ProgramTierCategory;
  creditMode?: DepartmentCreditMode;
  effectiveCreditMode?: CreditMode;
  minCredits?: number | null;
  maxCredits?: number | null;
  billingModel?: DepartmentBillingModel;
  effectiveBillingModel?: BillingModel;
  monthlyTuitionFee?: number | null;
  perCreditRate?: number | null;
  baseTermFee?: number | null;
  termLabels?: string[];
  activePrograms: string[];
  status: "Accredited • Active" | "Pending Review";
  facultyList: {
    id?: string;
    name: string;
    designation: string;
    office: string;
    email: string;
  }[];
  curriculumList: {
    id?: string;
    code: string;
    title: string;
    credits: number;
    type: "Theory" | "Lab";
    semester: string;
    semesterId?: string;
    creditMode?: SubjectCreditMode;
    isOptionalSubject?: boolean;
    prerequisites?: string[];
    assignedTeacherId?: string | null;
    assignedTeacherName?: string | null;
  }[];
}

export const DEPARTMENTS: DepartmentData[] = [];
