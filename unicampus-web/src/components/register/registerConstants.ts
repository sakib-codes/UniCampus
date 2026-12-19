import type { AcademicTermName, ProgramTierCategory } from "@/types/admin";

export const BD_EDUCATION_BOARDS = [
  "Dhaka",
  "Rajshahi",
  "Cumilla",
  "Jashore",
  "Chattogram",
  "Barishal",
  "Sylhet",
  "Dinajpur",
  "Mymensingh",
  "Madrasah",
  "Technical",
  "Edexcel / Cambridge",
] as const;

export const BD_ACADEMIC_GROUPS = [
  "Science",
  "Business Studies",
  "Humanities",
  "Technical / Diploma",
] as const;

export const SCHOOL_ACADEMIC_GROUPS = [
  "Science",
  "Business Studies",
  "Humanities",
] as const;

export const BLOOD_GROUPS = [
  "A+",
  "A-",
  "B+",
  "B-",
  "O+",
  "O-",
  "AB+",
  "AB-",
] as const;

export const GENDERS = ["Male", "Female", "Other"] as const;

export const RELIGIONS = [
  "Islam",
  "Hinduism",
  "Buddhism",
  "Christianity",
  "Other",
] as const;

export const SCHOOL_TEACHER_DESIGNATIONS = [
  "Assistant Teacher",
  "Class Teacher",
  "Senior Teacher",
  "Head Teacher",
] as const;

export const FACULTY_DESIGNATIONS = [
  "Lecturer",
  "Senior Lecturer",
  "Assistant Professor",
  "Associate Professor",
  "Professor",
] as const;

export const ALL_TEACHER_DESIGNATIONS = [
  ...SCHOOL_TEACHER_DESIGNATIONS,
  ...FACULTY_DESIGNATIONS,
] as const;

export function getDesignationsForTier(
  tier?: ProgramTierCategory | null,
  includeAllFallback: boolean = true
): readonly string[] {
  if (tier === "primary" || tier === "secondary") {
    return includeAllFallback
      ? [...SCHOOL_TEACHER_DESIGNATIONS, ...FACULTY_DESIGNATIONS]
      : SCHOOL_TEACHER_DESIGNATIONS;
  }
  if (tier === "higher_secondary") {
    return [
      "Lecturer",
      "Senior Lecturer",
      "Assistant Professor",
      "Associate Professor",
      "Professor",
      ...SCHOOL_TEACHER_DESIGNATIONS,
    ];
  }
  return includeAllFallback
    ? [...FACULTY_DESIGNATIONS, ...SCHOOL_TEACHER_DESIGNATIONS]
    : FACULTY_DESIGNATIONS;
}

export const HIGHEST_DEGREES = [
  "Ph.D.",
  "M.Phil.",
  "M.Sc. / M.A. / MBA",
  "B.Sc. / B.A. / BBA",
  "B.Ed. / M.Ed.",
] as const;

export const DEPARTMENT_PROGRAMS: Record<string, readonly string[]> = {
  CSE: [
    "B.Sc. in Computer Science & Engineering",
    "B.Sc. in Software Engineering",
    "M.Sc. in Computer Science & Engineering",
  ],
  EEE: [
    "B.Sc. in Electrical & Electronic Engineering",
    "M.Sc. in Electrical & Electronic Engineering",
  ],
  BBA: [
    "BBA (Bachelor of Business Administration)",
    "MBA (Regular)",
    "EMBA (Executive MBA)",
  ],
  PHARM: [
    "B.Pharm (Hons.)",
    "M.Pharm in Pharmaceutical Technology",
  ],
  ENG: [
    "B.A. (Hons.) in English",
    "M.A. in English Literature & ELT",
  ],
};

export function getProgramsForDepartment(
  deptCode?: string,
  deptName?: string,
  tier?: ProgramTierCategory | null
): string[] {
  const code = (deptCode || "").toUpperCase().trim();
  const base = DEPARTMENT_PROGRAMS[code]
    ? [...DEPARTMENT_PROGRAMS[code]]
    : [
        `Bachelor (Hons.) in ${deptName?.trim() || "General Studies"}`,
        `Master's in ${deptName?.trim() || "General Studies"}`,
      ];

  if (tier === "postgraduate") {
    const postgradOnly = base.filter((p) =>
      /^(M\.|MBA|EMBA|Master)/i.test(p.trim())
    );
    if (postgradOnly.length > 0) return postgradOnly;
    return [`Master's in ${deptName?.trim() || "General Studies"}`];
  }
  if (tier === "undergraduate") {
    const undergradOnly = base.filter(
      (p) => !/^(M\.|MBA|EMBA|Master)/i.test(p.trim())
    );
    if (undergradOnly.length > 0) return undergradOnly;
    return [`Bachelor (Hons.) in ${deptName?.trim() || "General Studies"}`];
  }
  return base;
}

export interface HydratedDeptSelection {
  deptId: string;
  programName: string;
}

export function resolveHydratedDeptSelection(params: {
  matchingDepartments: readonly { id: string; code?: string; name?: string }[];
  currentDeptId: string;
  currentProgramName?: string;
  programName?: string;
  programTier?: ProgramTierCategory | null;
  isSchoolOrCollege?: boolean;
}): HydratedDeptSelection {
  const {
    matchingDepartments,
    currentDeptId,
    currentProgramName = "",
    programName = "",
    programTier = null,
    isSchoolOrCollege = false,
  } = params;

  if (matchingDepartments.length === 0) {
    return {
      deptId: "",
      programName: isSchoolOrCollege
        ? programName || currentProgramName
        : currentProgramName || programName,
    };
  }

  const matched = matchingDepartments.find((d) => d.id === currentDeptId);
  const activeDept = matched ?? matchingDepartments[0];

  let nextProgramName: string;
  if (isSchoolOrCollege) {
    nextProgramName = programName || currentProgramName;
  } else {
    const validPrograms = getProgramsForDepartment(
      activeDept.code,
      activeDept.name,
      programTier
    );
    nextProgramName =
      !matched ||
      !currentProgramName.trim() ||
      !validPrograms.includes(currentProgramName)
        ? validPrograms[0] ?? ""
        : currentProgramName;
  }

  return {
    deptId: activeDept.id,
    programName: nextProgramName,
  };
}

export const ADMISSION_PAYMENT_METHODS = [
  "bKash",
  "Nagad",
  "Rocket",
  "Bank Deposit / Pay Slip",
] as const;

export const VERSION_MEDIUMS = ["Bangla Version", "English Version"] as const;
export const SHIFT_OPTIONS = ["Morning", "Day"] as const;

export const COUNTRY_CODES = [
  { value: "+880", label: "BD +880" },
  { value: "+91", label: "IN +91" },
  { value: "+1", label: "US +1" },
  { value: "+44", label: "UK +44" },
  { value: "+60", label: "MY +60" },
  { value: "+61", label: "AU +61" },
  { value: "+971", label: "AE +971" },
  { value: "+966", label: "SA +966" },
] as const;

export function validateBdPhone(phone: string, countryCode: string = "+880"): boolean {
  const digits = phone.replace(/\D/g, "");
  if (countryCode && countryCode !== "+880") {
    return digits.length >= 7 && digits.length <= 15;
  }
  return /^(880)?0?1[3-9]\d{8}$/.test(digits);
}

export function validateNidOrBirthCert(
  value: string,
  docType: "NID" | "Birth Certificate" = "NID"
): boolean {
  const digits = value.replace(/\D/g, "");
  if (docType === "Birth Certificate") {
    return digits.length === 17;
  }
  return digits.length === 10 || digits.length === 13 || digits.length === 17;
}

export function validateGpa5(value: string): boolean {
  const n = Number(value.trim());
  return Number.isFinite(n) && n >= 1.0 && n <= 5.0;
}

export function validateCgpa4(value: string): boolean {
  const n = Number(value.trim());
  return Number.isFinite(n) && n >= 1.0 && n <= 4.0;
}

export function validatePersonName(value: string): boolean {
  const trimmed = value.trim();
  if (trimmed.length < 2) return false;
  if (!/^[A-Za-z\u0980-\u09FF\s.\-']+$/.test(trimmed)) return false;
  return (trimmed.match(/[A-Za-z\u0980-\u09FF]/g)?.length ?? 0) >= 2;
}

export function validateEmailFormat(value: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(value.trim());
}

export function validateDateOfBirth(value: string, isTeacher: boolean): boolean {
  const trimmed = value.trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(trimmed)) return false;
  const parsed = new Date(`${trimmed}T00:00:00`);
  if (Number.isNaN(parsed.getTime())) return false;
  const now = new Date();
  if (parsed > now) return false;
  let age = now.getFullYear() - parsed.getFullYear();
  const m = now.getMonth() - parsed.getMonth();
  if (m < 0 || (m === 0 && now.getDate() < parsed.getDate())) age -= 1;
  return isTeacher ? age >= 18 && age <= 85 : age >= 5 && age <= 100;
}

export function validateAddress(value: string): boolean {
  const trimmed = value.trim();
  return (
    trimmed.length >= 5 &&
    (trimmed.match(/[A-Za-z\u0980-\u09FF]/g)?.length ?? 0) >= 2
  );
}

export function validatePassingYear(value: string): boolean {
  const trimmed = value.trim();
  const year = Number(trimmed);
  const maxYear = new Date().getFullYear();
  return /^\d{4}$/.test(trimmed) && year >= 1970 && year <= maxYear;
}

export function validateBoardRoll(value: string): boolean {
  return /^\d{4,10}$/.test(value.trim());
}

export function validateBoardReg(value: string): boolean {
  return /^\d{6,14}$/.test(value.trim());
}

export function validateTrxId(value: string): boolean {
  return /^[A-Za-z0-9_-]{5,32}$/.test(value.trim());
}

export function validatePaymentAmount(value: string): boolean {
  const n = Number(value.trim().replace(/,/g, ""));
  return Number.isFinite(n) && n > 0 && n <= 1_000_000;
}

export function validateStrongPassword(value: string): boolean {
  return (
    value.length >= 8 &&
    /[A-Z]/.test(value) &&
    /[a-z]/.test(value) &&
    /\d/.test(value)
  );
}

export interface StudentRegistrationForm {
  firstName: string;
  lastName: string;
  email: string;
  countryCode: string;
  phone: string;
  photoUrl: string;
  dateOfBirth: string;
  gender: string;
  bloodGroup: string;
  bloodGroupProofName: string;
  religion: string;
  nationality: string;
  idDocumentType: "Birth Certificate" | "NID";
  nidOrBirthCert: string;
  studentIdDocName: string;
  fatherName: string;
  fatherPhone: string;
  fatherNidNo: string;
  fatherNidDocName: string;
  motherName: string;
  motherPhone: string;
  motherNidNo: string;
  motherNidDocName: string;
  localGuardianName: string;
  localGuardianRelation: string;
  localGuardianPhone: string;
  localGuardianNid: string;
  presentAddress: string;
  permanentAddress: string;
  // Program & Academic Placement
  programId: string;
  deptId: string;
  programName: string;
  academicGroup: string;
  semesterName: AcademicTermName;
  versionMedium: string;
  shiftName: string;
  // Optional Previous School / Transfer Certificate (Primary & Secondary)
  previousSchoolName: string;
  previousClass: string;
  transferCertFilename: string;
  // JSC
  jscBoard: string;
  jscYear: string;
  jscGpa: string;
  jscRoll: string;
  // SSC
  sscBoard: string;
  sscGroup: string;
  sscYear: string;
  sscInstitution: string;
  sscRoll: string;
  sscRegNo: string;
  sscGpa: string;
  sscMarksheetName: string;
  sscRegCardName: string;
  // HSC
  hscBoard: string;
  hscGroup: string;
  hscYear: string;
  hscInstitution: string;
  hscRoll: string;
  hscRegNo: string;
  hscGpa: string;
  hscMarksheetName: string;
  hscRegCardName: string;
  testimonialName: string;
  // Undergraduate Dossier (MSc / Postgraduate)
  undergradDegree: string;
  undergradUniversity: string;
  undergradDepartment: string;
  undergradYear: string;
  undergradCgpa: string;
  undergradTranscriptName: string;
  undergradCertName: string;
  // Admission Fee Payment Verification
  paymentMethod: "bKash" | "Nagad" | "Rocket" | "Bank Deposit / Pay Slip";
  paymentTrxId: string;
  paymentAmount: string;
  paymentDate: string;
  paymentSlipName: string;
  paymentSlipPreviewUrl: string;
}

export interface TeacherRegistrationForm {
  firstName: string;
  lastName: string;
  email: string;
  countryCode: string;
  phone: string;
  emergencyPhone: string;
  photoUrl: string;
  dateOfBirth: string;
  gender: string;
  bloodGroup: string;
  bloodGroupProofName: string;
  religion: string;
  nationality: string;
  nidNumber: string;
  teacherNidDocName: string;
  presentAddress: string;
  permanentAddress: string;
  programId: string;
  deptId: string;
  designation: string;
  employmentType: "Full-Time" | "Adjunct" | "Visiting";
  experienceYears: string;
  specialization: string;
  ntrcaOrIndexNo: string;
  researchProfileUrl: string;
  highestDegree: string;
  undergradDegree: string;
  undergradUniversity: string;
  undergradYear: string;
  undergradCgpa: string;
  postgradDegree: string;
  postgradUniversity: string;
  postgradYear: string;
  postgradCgpa: string;
  cvFilename: string;
  certificateFilename: string;
  bedMedDocName: string;
  experienceLetterDocName: string;
}

export const INITIAL_STUDENT_FORM: StudentRegistrationForm = {
  firstName: "",
  lastName: "",
  email: "",
  countryCode: "+880",
  phone: "",
  photoUrl: "",
  dateOfBirth: "",
  gender: "Male",
  bloodGroup: "B+",
  bloodGroupProofName: "",
  religion: "Islam",
  nationality: "Bangladeshi",
  idDocumentType: "Birth Certificate",
  nidOrBirthCert: "",
  studentIdDocName: "",
  fatherName: "",
  fatherPhone: "",
  fatherNidNo: "",
  fatherNidDocName: "",
  motherName: "",
  motherPhone: "",
  motherNidNo: "",
  motherNidDocName: "",
  localGuardianName: "",
  localGuardianRelation: "",
  localGuardianPhone: "",
  localGuardianNid: "",
  presentAddress: "",
  permanentAddress: "",
  programId: "",
  deptId: "",
  programName: "",
  academicGroup: "Science",
  semesterName: "1st Semester",
  versionMedium: "Bangla Version",
  shiftName: "Morning",
  previousSchoolName: "",
  previousClass: "",
  transferCertFilename: "",
  jscBoard: "Dhaka",
  jscYear: "2019",
  jscGpa: "",
  jscRoll: "",
  sscBoard: "Dhaka",
  sscGroup: "Science",
  sscYear: "2022",
  sscInstitution: "",
  sscRoll: "",
  sscRegNo: "",
  sscGpa: "",
  sscMarksheetName: "",
  sscRegCardName: "",
  hscBoard: "Dhaka",
  hscGroup: "Science",
  hscYear: "2024",
  hscInstitution: "",
  hscRoll: "",
  hscRegNo: "",
  hscGpa: "",
  hscMarksheetName: "",
  hscRegCardName: "",
  testimonialName: "",
  undergradDegree: "",
  undergradUniversity: "",
  undergradDepartment: "",
  undergradYear: "2025",
  undergradCgpa: "",
  undergradTranscriptName: "",
  undergradCertName: "",
  paymentMethod: "bKash",
  paymentTrxId: "",
  paymentAmount: "15000",
  paymentDate: "",
  paymentSlipName: "",
  paymentSlipPreviewUrl: "",
};

export const INITIAL_TEACHER_FORM: TeacherRegistrationForm = {
  firstName: "",
  lastName: "",
  email: "",
  countryCode: "+880",
  phone: "",
  emergencyPhone: "",
  photoUrl: "",
  dateOfBirth: "",
  gender: "Male",
  bloodGroup: "O+",
  bloodGroupProofName: "",
  religion: "Islam",
  nationality: "Bangladeshi",
  nidNumber: "",
  teacherNidDocName: "",
  presentAddress: "",
  permanentAddress: "",
  programId: "",
  deptId: "",
  designation: "Lecturer",
  employmentType: "Full-Time",
  experienceYears: "2",
  specialization: "",
  highestDegree: "M.Sc. / M.A. / MBA",
  undergradDegree: "",
  undergradUniversity: "",
  undergradYear: "",
  undergradCgpa: "",
  postgradDegree: "",
  postgradUniversity: "",
  postgradYear: "",
  postgradCgpa: "",
  cvFilename: "",
  certificateFilename: "",
  bedMedDocName: "",
  experienceLetterDocName: "",
  ntrcaOrIndexNo: "",
  researchProfileUrl: "",
};
