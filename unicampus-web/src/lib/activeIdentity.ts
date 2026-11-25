import { CANONICAL_FACULTY, CANONICAL_STUDENT } from "@/lib/canonicalCampus";
import {
  BUILT_IN_ACADEMIC_PROGRAMS,
  resolveEffectiveAdvisingState,
  resolveEffectiveBillingModel,
  resolveEffectiveGradingScale,
} from "@/lib/academicPrograms";
import type {
  AcademicProgram,
  BillingModel,
  Department,
  EffectiveAdvisingState,
  GradingScale,
  Profile,
  ProgramTierCategory,
  Subject,
} from "@/types/admin";

export interface ResolvedStudentIdentity {
  id: string;
  name: string;
  studentId: string;
  email: string;
  phone: string;
  emergencyPhone: string;
  departmentId: string;
  departmentCode: string;
  departmentName: string;
  semester: string;
  batch: string;
  programName: string;
  programId: string | null;
  programSlug: string;
  programTier: ProgramTierCategory;
  gradingScale: GradingScale;
  billingModel: BillingModel;
  academicGroup: string | null;
  sectionName: string;
  shiftName: string;
  effectiveAdvisingState: EffectiveAdvisingState;
  advisorName: string;
  advisorOffice: string;
  advisorHours: string;
  cgpa: number | null;
  rank: number | null;
  isDemo: boolean;
}

export interface ResolvedFacultyIdentity {
  id: string;
  name: string;
  facultyCode: string;
  email: string;
  phone: string;
  designation: string;
  departmentId: string;
  departmentCode: string;
  departmentName: string;
  programId: string | null;
  programSlug: string;
  programTier: ProgramTierCategory;
  gradingScale: GradingScale;
  effectiveAdvisingState: EffectiveAdvisingState;
  office: string;
  officeHours: string;
  courses: string[];
  isDemo: boolean;
}

function matchDepartment(
  currentUser: Profile | null,
  departments: Department[] = []
): Department | undefined {
  if (!currentUser || departments.length === 0) return undefined;
  return departments.find(
    (d) =>
      d.id === currentUser.department_id ||
      (currentUser.department_name &&
        d.name.toLowerCase() === currentUser.department_name.toLowerCase()) ||
      (currentUser.department_name &&
        d.code.toLowerCase() === currentUser.department_name.toLowerCase())
  );
}

function matchProgram(
  currentUser: Profile | null,
  dept: Department | undefined,
  programs: AcademicProgram[] = []
): AcademicProgram {
  const pool = programs.length > 0 ? programs : BUILT_IN_ACADEMIC_PROGRAMS;
  const targetProgramId = currentUser?.program_id || dept?.program_id;
  if (targetProgramId) {
    const byId = pool.find(
      (p) => p.id === targetProgramId || p.slug === targetProgramId
    );
    if (byId) return byId;
  }
  if (currentUser?.program_name) {
    const lower = currentUser.program_name.toLowerCase();
    const byName = pool.find(
      (p) =>
        p.name.toLowerCase() === lower ||
        p.short_label.toLowerCase() === lower ||
        p.slug.toLowerCase() === lower
    );
    if (byName) return byName;
  }
  return (
    pool.find((p) => p.slug === "undergraduate") ||
    pool.find((p) => p.is_enabled) ||
    BUILT_IN_ACADEMIC_PROGRAMS[3]
  );
}

/**
 * Resolves the active Student identity strictly from the live signed-in Profile
 * when Supabase is connected, reserving CANONICAL_STUDENT exclusively for Demo Mode.
 */
export function resolveStudentIdentity(
  currentUser: Profile | null,
  isDemoMode: boolean,
  departments: Department[] = [],
  programs: AcademicProgram[] = [],
  subjects: Subject[] = []
): ResolvedStudentIdentity {
  const dept = matchDepartment(currentUser, departments);
  const program = matchProgram(currentUser, dept, programs);

  const deptSubjects = dept
    ? subjects.filter((s) => s.department_id === dept.id)
    : subjects.filter((s) => s.department_id === (currentUser?.department_id || CANONICAL_STUDENT.departmentId));

  const termSubjects = currentUser?.semester_id
    ? deptSubjects.filter((s) => s.semester_id === currentUser.semester_id)
    : deptSubjects;

  const effectiveAdvisingState = resolveEffectiveAdvisingState(
    program,
    dept ?? null,
    termSubjects.length > 0 ? termSubjects : deptSubjects
  );
  const gradingScale = resolveEffectiveGradingScale(program);
  const billingModel = resolveEffectiveBillingModel(program, dept ?? null);

  if (isDemoMode) {
    return {
      id: currentUser?.id || CANONICAL_STUDENT.id,
      name: currentUser?.full_name || CANONICAL_STUDENT.name,
      studentId: currentUser?.student_id || CANONICAL_STUDENT.studentId,
      email: currentUser?.email || CANONICAL_STUDENT.email,
      phone: currentUser?.phone || CANONICAL_STUDENT.phone,
      emergencyPhone: currentUser?.emergency_phone || CANONICAL_STUDENT.emergencyPhone,
      departmentId: currentUser?.department_id || CANONICAL_STUDENT.departmentId,
      departmentCode: dept?.code || CANONICAL_STUDENT.departmentCode,
      departmentName: currentUser?.department_name || CANONICAL_STUDENT.departmentName,
      semester: currentUser?.semester_name || CANONICAL_STUDENT.semester,
      batch: currentUser?.academic_year || CANONICAL_STUDENT.batch,
      programName: currentUser?.program_name || program.name || "B.Sc. in Computer Science & Engineering",
      programId: program.id,
      programSlug: program.slug,
      programTier: program.tier_category,
      gradingScale,
      billingModel,
      academicGroup: currentUser?.academic_group ?? null,
      sectionName: currentUser?.section_name || "Section A",
      shiftName: currentUser?.shift_name || "Morning",
      effectiveAdvisingState,
      advisorName: CANONICAL_FACULTY.name,
      advisorOffice: CANONICAL_FACULTY.office,
      advisorHours: CANONICAL_FACULTY.officeHours,
      cgpa: CANONICAL_STUDENT.cgpa,
      rank: CANONICAL_STUDENT.rank,
      isDemo: true,
    };
  }

  const deptName = currentUser?.department_name || dept?.name || "Academic Department";
  const deptCode =
    dept?.code ||
    (currentUser?.student_id?.split("-")[1] || "").toUpperCase() ||
    "GEN";

  return {
    id: currentUser?.id || "",
    name: currentUser?.full_name || "Student",
    studentId: currentUser?.student_id || "Pending ID",
    email: currentUser?.email || "",
    phone: currentUser?.phone || "Not provided",
    emergencyPhone:
      currentUser?.emergency_phone || currentUser?.father_phone || "Not provided",
    departmentId: currentUser?.department_id || dept?.id || "",
    departmentCode: deptCode,
    departmentName: deptName,
    semester: currentUser?.semester_name || program.term_labels[0] || "1st Semester",
    batch: currentUser?.academic_year || "2026 Cohort",
    programName: currentUser?.program_name || program.name || "",
    programId: program.id,
    programSlug: program.slug,
    programTier: program.tier_category,
    gradingScale,
    billingModel,
    academicGroup: currentUser?.academic_group ?? null,
    sectionName: currentUser?.section_name || "Section A",
    shiftName: currentUser?.shift_name || "Morning",
    effectiveAdvisingState,
    advisorName: dept?.head_teacher_name || "Department Advisor",
    advisorOffice: "Department Office",
    advisorHours: "Sun–Thu · By appointment",
    cgpa: null,
    rank: null,
    isDemo: false,
  };
}

/**
 * Resolves the active Faculty identity strictly from the live signed-in Profile
 * when Supabase is connected, reserving CANONICAL_FACULTY exclusively for Demo Mode.
 */
export function resolveFacultyIdentity(
  currentUser: Profile | null,
  isDemoMode: boolean,
  departments: Department[] = [],
  subjects: Subject[] = [],
  programs: AcademicProgram[] = []
): ResolvedFacultyIdentity {
  const dept = matchDepartment(currentUser, departments);
  const program = matchProgram(currentUser, dept, programs);

  const deptSubjects = dept
    ? subjects.filter((s) => s.department_id === dept.id)
    : subjects.filter((s) => s.department_id === (currentUser?.department_id || "dept-cse"));

  const effectiveAdvisingState = resolveEffectiveAdvisingState(
    program,
    dept ?? null,
    deptSubjects
  );
  const gradingScale = resolveEffectiveGradingScale(program);

  if (isDemoMode) {
    return {
      id: currentUser?.id || CANONICAL_FACULTY.id,
      name: currentUser?.full_name || CANONICAL_FACULTY.name,
      facultyCode: currentUser?.teacher_code || CANONICAL_FACULTY.facultyCode,
      email: currentUser?.email || CANONICAL_FACULTY.email,
      phone: currentUser?.phone || CANONICAL_FACULTY.phone,
      designation:
        currentUser?.teacher_qualifications?.designation || CANONICAL_FACULTY.designation,
      departmentId: currentUser?.department_id || "dept-cse",
      departmentCode: dept?.code || CANONICAL_FACULTY.departmentCode,
      departmentName: currentUser?.department_name || CANONICAL_FACULTY.departmentName,
      programId: program.id,
      programSlug: program.slug,
      programTier: program.tier_category,
      gradingScale,
      effectiveAdvisingState,
      office: CANONICAL_FACULTY.office,
      officeHours: CANONICAL_FACULTY.officeHours,
      courses:
        currentUser?.assigned_courses && currentUser.assigned_courses.length > 0
          ? currentUser.assigned_courses
          : [...CANONICAL_FACULTY.courses],
      isDemo: true,
    };
  }

  const deptName = currentUser?.department_name || dept?.name || "Academic Department";
  const deptCode =
    dept?.code ||
    (currentUser?.teacher_code?.split("-")[1] || "").toUpperCase() ||
    "GEN";

  const assignedSubjectCodes = subjects
    .filter(
      (s) =>
        (currentUser?.id && s.assigned_teacher_id === currentUser.id) ||
        (currentUser?.full_name &&
          s.assigned_teacher_name?.toLowerCase() === currentUser.full_name.toLowerCase())
    )
    .map((s) => s.code);

  const courses =
    assignedSubjectCodes.length > 0
      ? assignedSubjectCodes
      : currentUser?.assigned_courses || [];

  return {
    id: currentUser?.id || "",
    name: currentUser?.full_name || "Faculty Member",
    facultyCode: currentUser?.teacher_code || "Pending ID",
    email: currentUser?.email || "",
    phone: currentUser?.phone || "Not provided",
    designation:
      currentUser?.teacher_qualifications?.designation || "Faculty Member",
    departmentId: currentUser?.department_id || dept?.id || "",
    departmentCode: deptCode,
    departmentName: deptName,
    programId: program.id,
    programSlug: program.slug,
    programTier: program.tier_category,
    gradingScale,
    effectiveAdvisingState,
    office: "Faculty Office",
    officeHours: "Sun–Thu · By appointment",
    courses,
    isDemo: false,
  };
}
