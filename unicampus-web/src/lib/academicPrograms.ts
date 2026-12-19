import type {
  AcademicProgram,
  BillingModel,
  CreditMode,
  Department,
  DepartmentBillingModel,
  DepartmentCreditMode,
  EffectiveAdvisingState,
  GradingScale,
  InstitutionPresetKey,
  PriorExamRequirement,
  ProgramTerminology,
  ProgramTermType,
  ProgramTierCategory,
  Subject,
  SubjectCreditMode,
} from "@/types/admin";

export type {
  AcademicProgram,
  BillingModel,
  CreditMode,
  DepartmentBillingModel,
  DepartmentCreditMode,
  EffectiveAdvisingState,
  GradingScale,
  InstitutionPresetKey,
  PriorExamRequirement,
  ProgramTerminology,
  ProgramTermType,
  ProgramTierCategory,
  SubjectCreditMode,
};

export const SCHOOL_TERMINOLOGY: ProgramTerminology = {
  termLabel: "Class",
  termLabelPlural: "Classes",
  unitLabel: "Group / Wing",
  unitLabelPlural: "Classes & Groups",
  facultyLabel: "Teacher",
  facultyLabelPlural: "Teachers",
  studentIdLabel: "Roll No.",
  courseLabel: "Subject",
  courseLabelPlural: "Subjects",
  gpaLabel: "GPA",
  advisingClosedLabel: "My Subjects",
};

export const COLLEGE_TERMINOLOGY: ProgramTerminology = {
  termLabel: "Year",
  termLabelPlural: "Years",
  unitLabel: "Group",
  unitLabelPlural: "Groups",
  facultyLabel: "Lecturer",
  facultyLabelPlural: "Teachers",
  studentIdLabel: "Roll No.",
  courseLabel: "Subject",
  courseLabelPlural: "Subjects",
  gpaLabel: "GPA",
  advisingClosedLabel: "My Subjects",
};

export const UNIVERSITY_TERMINOLOGY: ProgramTerminology = {
  termLabel: "Semester",
  termLabelPlural: "Semesters",
  unitLabel: "Department",
  unitLabelPlural: "Departments",
  facultyLabel: "Faculty",
  facultyLabelPlural: "Faculty",
  studentIdLabel: "Student ID",
  courseLabel: "Course",
  courseLabelPlural: "Courses",
  gpaLabel: "CGPA",
  advisingClosedLabel: "My Courses",
};

export const BUILT_IN_ACADEMIC_PROGRAMS: AcademicProgram[] = [
  {
    id: "prog-primary",
    slug: "primary",
    name: "Primary School (Play – Class 5)",
    short_label: "Primary",
    tier_category: "primary",
    is_built_in: true,
    is_enabled: false,
    term_type: "class",
    term_labels: [
      "Play",
      "Nursery",
      "KG",
      "Class 1",
      "Class 2",
      "Class 3",
      "Class 4",
      "Class 5",
    ],
    default_credit_mode: "closed",
    min_credits: 0,
    max_credits: 0,
    honor_max_credits: 0,
    grading_scale: "gpa_5",
    board_exam_name: "Primary Completion",
    required_prior_exams: [],
    billing_model: "monthly",
    default_tuition_amount: 3500,
    per_credit_rate: 0,
    base_term_fee: 1500,
    terminology: SCHOOL_TERMINOLOGY,
    sort_order: 1,
  },
  {
    id: "prog-secondary-ssc",
    slug: "secondary_ssc",
    name: "Secondary / High School (Class 6 – 10 · SSC)",
    short_label: "Secondary / SSC",
    tier_category: "secondary",
    is_built_in: true,
    is_enabled: false,
    term_type: "class",
    term_labels: ["Class 6", "Class 7", "Class 8", "Class 9", "Class 10"],
    default_credit_mode: "closed",
    min_credits: 0,
    max_credits: 0,
    honor_max_credits: 0,
    grading_scale: "gpa_5",
    board_exam_name: "SSC",
    required_prior_exams: [],
    billing_model: "monthly",
    default_tuition_amount: 4500,
    per_credit_rate: 0,
    base_term_fee: 2000,
    terminology: SCHOOL_TERMINOLOGY,
    sort_order: 2,
  },
  {
    id: "prog-hsc",
    slug: "hsc",
    name: "Higher Secondary College (Class 11 – 12 · HSC)",
    short_label: "HSC College",
    tier_category: "higher_secondary",
    is_built_in: true,
    is_enabled: false,
    term_type: "year",
    term_labels: ["HSC 1st Year", "HSC 2nd Year"],
    default_credit_mode: "closed",
    min_credits: 0,
    max_credits: 0,
    honor_max_credits: 0,
    grading_scale: "gpa_5",
    board_exam_name: "HSC",
    required_prior_exams: ["SSC"],
    billing_model: "monthly",
    default_tuition_amount: 5500,
    per_credit_rate: 0,
    base_term_fee: 3000,
    terminology: COLLEGE_TERMINOLOGY,
    sort_order: 3,
  },
  {
    id: "prog-undergraduate",
    slug: "undergraduate",
    name: "Undergraduate (B.Sc. / B.A. / BBA / Honours)",
    short_label: "Undergraduate",
    tier_category: "undergraduate",
    is_built_in: true,
    is_enabled: true,
    term_type: "semester",
    term_labels: [
      "1st Semester",
      "2nd Semester",
      "3rd Semester",
      "4th Semester",
      "5th Semester",
      "6th Semester",
      "7th Semester",
      "8th Semester",
    ],
    default_credit_mode: "hybrid",
    min_credits: 9,
    max_credits: 18,
    honor_max_credits: 21,
    grading_scale: "cgpa_4",
    board_exam_name: null,
    required_prior_exams: ["SSC", "HSC"],
    billing_model: "per_credit",
    default_tuition_amount: 45000,
    per_credit_rate: 3000,
    base_term_fee: 6500,
    terminology: UNIVERSITY_TERMINOLOGY,
    sort_order: 4,
  },
  {
    id: "prog-postgraduate",
    slug: "postgraduate",
    name: "Postgraduate (M.Sc. / M.A. / MBA / Masters)",
    short_label: "Postgraduate",
    tier_category: "postgraduate",
    is_built_in: true,
    is_enabled: true,
    term_type: "semester",
    term_labels: [
      "1st Semester",
      "2nd Semester",
      "3rd Semester",
      "4th Semester",
    ],
    default_credit_mode: "open",
    min_credits: 6,
    max_credits: 15,
    honor_max_credits: 18,
    grading_scale: "cgpa_4",
    board_exam_name: null,
    required_prior_exams: ["SSC", "HSC", "UNDERGRAD"],
    billing_model: "per_credit",
    default_tuition_amount: 38000,
    per_credit_rate: 3500,
    base_term_fee: 6000,
    terminology: UNIVERSITY_TERMINOLOGY,
    sort_order: 5,
  },
];

export interface InstitutionPresetDefinition {
  key: InstitutionPresetKey;
  label: string;
  shortDescription: string;
  enabledProgramSlugs: string[];
  recommendedTagline: string;
}

export const INSTITUTION_PRESETS: Record<
  InstitutionPresetKey,
  InstitutionPresetDefinition
> = {
  primary_school: {
    key: "primary_school",
    label: "Primary School",
    shortDescription: "Play – Class 5 with monthly tuition and GPA 5.00 grading.",
    enabledProgramSlugs: ["primary"],
    recommendedTagline: "Primary School Academic Portal",
  },
  full_school: {
    key: "full_school",
    label: "Full School (Play – Class 10)",
    shortDescription: "Primary + Secondary / SSC with NCTB groups and fixed curriculum.",
    enabledProgramSlugs: ["primary", "secondary_ssc"],
    recommendedTagline: "School Management & Academic Portal",
  },
  school_and_college: {
    key: "school_and_college",
    label: "School & College (Play – HSC)",
    shortDescription: "Play – Class 10 (SSC) plus HSC 1st & 2nd Year college groups.",
    enabledProgramSlugs: ["primary", "secondary_ssc", "hsc"],
    recommendedTagline: "School & College Academic ERP",
  },
  degree_college: {
    key: "degree_college",
    label: "Degree College (HSC + Hons + Masters)",
    shortDescription: "HSC College alongside National University Honours & Masters.",
    enabledProgramSlugs: ["hsc", "undergraduate", "postgraduate"],
    recommendedTagline: "Degree College & University Portal",
  },
  university: {
    key: "university",
    label: "University (BSc + MSc)",
    shortDescription: "Undergraduate & Postgraduate with Open/Hybrid credit advising & CGPA 4.00.",
    enabledProgramSlugs: ["undergraduate", "postgraduate"],
    recommendedTagline: "University Academic ERP",
  },
  full_campus: {
    key: "full_campus",
    label: "Full Multi-Tier Campus",
    shortDescription: "All 5 tiers active: Primary, Secondary/SSC, HSC, Undergraduate & Postgraduate.",
    enabledProgramSlugs: [
      "primary",
      "secondary_ssc",
      "hsc",
      "undergraduate",
      "postgraduate",
    ],
    recommendedTagline: "Unified Multi-Tier Education ERP",
  },
};

export interface SeedSubjectTemplate {
  termName: string;
  code: string;
  title: string;
  credit: number;
  type: "Theory" | "Lab";
  credit_mode?: SubjectCreditMode;
  is_optional_subject?: boolean;
}

export interface SeedUnitTemplate {
  code: string;
  name: string;
  faculty: string;
  office: string;
  color: string;
  termLabels: string[];
  credit_mode?: DepartmentCreditMode;
  billing_model?: DepartmentBillingModel;
  monthly_tuition_fee?: number;
  subjects: SeedSubjectTemplate[];
}

export interface BangladeshProgramSeedTemplate {
  programSlug: string;
  title: string;
  description: string;
  units: SeedUnitTemplate[];
}

export const BANGLADESH_PROGRAM_SEED_TEMPLATES: Record<
  string,
  BangladeshProgramSeedTemplate
> = {
  primary: {
    programSlug: "primary",
    title: "Bangladesh Primary School Starter (Play – Class 5)",
    description:
      "Creates the Primary Wing covering Play through Class 5 with complete per-class Bangladesh NCTB subjects.",
    units: [
      {
        code: "PRI",
        name: "Primary Wing (Play – Class 5)",
        faculty: "Primary Education Division",
        office: "Primary Building, Ground Floor",
        color: "emerald",
        termLabels: [
          "Play",
          "Nursery",
          "KG",
          "Class 1",
          "Class 2",
          "Class 3",
          "Class 4",
          "Class 5",
        ],
        credit_mode: "closed",
        billing_model: "monthly",
        monthly_tuition_fee: 3500,
        subjects: [
          // Play (Pre-Primary)
          { termName: "Play", code: "PRI-P01", title: "Bangla Rhymes & Alphabet", credit: 0, type: "Theory" },
          { termName: "Play", code: "PRI-P02", title: "English Rhymes & ABC", credit: 0, type: "Theory" },
          { termName: "Play", code: "PRI-P03", title: "Fun with Numbers & Counting", credit: 0, type: "Theory" },
          { termName: "Play", code: "PRI-P04", title: "Drawing & Creative Play", credit: 0, type: "Lab" },
          // Nursery (Pre-Primary)
          { termName: "Nursery", code: "PRI-N01", title: "Bangla Alphabet & Simple Words", credit: 0, type: "Theory" },
          { termName: "Nursery", code: "PRI-N02", title: "English Phonics & Writing", credit: 0, type: "Theory" },
          { termName: "Nursery", code: "PRI-N03", title: "Numbers, Shapes & Addition", credit: 0, type: "Theory" },
          { termName: "Nursery", code: "PRI-N04", title: "General Knowledge (Oral)", credit: 0, type: "Theory" },
          { termName: "Nursery", code: "PRI-N05", title: "Art & Drawing", credit: 0, type: "Lab" },
          // KG (Pre-Primary)
          { termName: "KG", code: "PRI-K01", title: "Bangla Reading & Handwriting", credit: 0, type: "Theory" },
          { termName: "KG", code: "PRI-K02", title: "English Reading & Vocabulary", credit: 0, type: "Theory" },
          { termName: "KG", code: "PRI-K03", title: "Basic Mathematics", credit: 0, type: "Theory" },
          { termName: "KG", code: "PRI-K04", title: "Environment & General Knowledge", credit: 0, type: "Theory" },
          { termName: "KG", code: "PRI-K05", title: "Moral & Religious Studies (Oral)", credit: 0, type: "Theory" },
          { termName: "KG", code: "PRI-K06", title: "Drawing & Craft", credit: 0, type: "Lab" },
          // Class 1 (NCTB Core: Bangla, English, Math + Common School Activity)
          { termName: "Class 1", code: "PRI-101", title: "Amar Bangla Boi", credit: 0, type: "Theory" },
          { termName: "Class 1", code: "PRI-102", title: "English for Today", credit: 0, type: "Theory" },
          { termName: "Class 1", code: "PRI-103", title: "Elementary Mathematics", credit: 0, type: "Theory" },
          { termName: "Class 1", code: "PRI-104", title: "General Knowledge & Drawing", credit: 0, type: "Lab", is_optional_subject: true },
          // Class 2 (NCTB Core: Bangla, English, Math + Common School Activity)
          { termName: "Class 2", code: "PRI-201", title: "Amar Bangla Boi (Class 2)", credit: 0, type: "Theory" },
          { termName: "Class 2", code: "PRI-202", title: "English for Today (Class 2)", credit: 0, type: "Theory" },
          { termName: "Class 2", code: "PRI-203", title: "Elementary Mathematics (Class 2)", credit: 0, type: "Theory" },
          { termName: "Class 2", code: "PRI-204", title: "General Knowledge & Moral Studies", credit: 0, type: "Theory", is_optional_subject: true },
          // Class 3 (NCTB 6 Core Subjects: Science, BGS, Religion enter)
          { termName: "Class 3", code: "PRI-301", title: "Amar Bangla Boi (Class 3)", credit: 0, type: "Theory" },
          { termName: "Class 3", code: "PRI-302", title: "English for Today (Class 3)", credit: 0, type: "Theory" },
          { termName: "Class 3", code: "PRI-303", title: "Elementary Mathematics (Class 3)", credit: 0, type: "Theory" },
          { termName: "Class 3", code: "PRI-304", title: "Elementary Science (Class 3)", credit: 0, type: "Theory" },
          { termName: "Class 3", code: "PRI-305", title: "Bangladesh & Global Studies (Class 3)", credit: 0, type: "Theory" },
          { termName: "Class 3", code: "PRI-306", title: "Religion & Moral Education (Class 3)", credit: 0, type: "Theory" },
          // Class 4 (NCTB 6 Core Subjects)
          { termName: "Class 4", code: "PRI-401", title: "Amar Bangla Boi (Class 4)", credit: 0, type: "Theory" },
          { termName: "Class 4", code: "PRI-402", title: "English for Today (Class 4)", credit: 0, type: "Theory" },
          { termName: "Class 4", code: "PRI-403", title: "Elementary Mathematics (Class 4)", credit: 0, type: "Theory" },
          { termName: "Class 4", code: "PRI-404", title: "Elementary Science (Class 4)", credit: 0, type: "Theory" },
          { termName: "Class 4", code: "PRI-405", title: "Bangladesh & Global Studies (Class 4)", credit: 0, type: "Theory" },
          { termName: "Class 4", code: "PRI-406", title: "Religion & Moral Education (Class 4)", credit: 0, type: "Theory" },
          // Class 5 (NCTB 6 Core Subjects)
          { termName: "Class 5", code: "PRI-501", title: "Amar Bangla Boi (Class 5)", credit: 0, type: "Theory" },
          { termName: "Class 5", code: "PRI-502", title: "English for Today (Class 5)", credit: 0, type: "Theory" },
          { termName: "Class 5", code: "PRI-503", title: "Elementary Mathematics (Class 5)", credit: 0, type: "Theory" },
          { termName: "Class 5", code: "PRI-504", title: "Elementary Science (Class 5)", credit: 0, type: "Theory" },
          { termName: "Class 5", code: "PRI-505", title: "Bangladesh & Global Studies (Class 5)", credit: 0, type: "Theory" },
          { termName: "Class 5", code: "PRI-506", title: "Religion & Moral Education (Class 5)", credit: 0, type: "Theory" },
        ],
      },
    ],
  },
  secondary_ssc: {
    programSlug: "secondary_ssc",
    title: "Bangladesh Secondary / SSC Starter (Class 6 – 10)",
    description:
      "Creates Junior Secondary (Class 6–8) plus SSC Science, Business Studies, and Humanities groups with complete per-class NCTB subjects.",
    units: [
      {
        code: "JSC",
        name: "Junior Secondary (Class 6 – 8)",
        faculty: "Secondary School Division",
        office: "Academic Block A, Floor 2",
        color: "cyan",
        termLabels: ["Class 6", "Class 7", "Class 8"],
        credit_mode: "closed",
        billing_model: "monthly",
        monthly_tuition_fee: 4200,
        subjects: [
          // Class 6 (NCTB Junior Secondary — ICT & 1st/2nd Paper enter)
          { termName: "Class 6", code: "JSC-601", title: "Bangla 1st & 2nd Paper (Class 6)", credit: 0, type: "Theory" },
          { termName: "Class 6", code: "JSC-602", title: "English 1st & 2nd Paper (Class 6)", credit: 0, type: "Theory" },
          { termName: "Class 6", code: "JSC-603", title: "Mathematics (Class 6)", credit: 0, type: "Theory" },
          { termName: "Class 6", code: "JSC-604", title: "General Science (Class 6)", credit: 0, type: "Theory" },
          { termName: "Class 6", code: "JSC-605", title: "Information & Communication Technology (Class 6)", credit: 0, type: "Lab" },
          { termName: "Class 6", code: "JSC-606", title: "Bangladesh & Global Studies (Class 6)", credit: 0, type: "Theory" },
          { termName: "Class 6", code: "JSC-607", title: "Religion & Moral Education (Class 6)", credit: 0, type: "Theory" },
          { termName: "Class 6", code: "JSC-608", title: "Agriculture Studies / Home Science (Class 6)", credit: 0, type: "Theory", is_optional_subject: true },
          // Class 7 (NCTB Junior Secondary)
          { termName: "Class 7", code: "JSC-701", title: "Bangla 1st & 2nd Paper (Class 7)", credit: 0, type: "Theory" },
          { termName: "Class 7", code: "JSC-702", title: "English 1st & 2nd Paper (Class 7)", credit: 0, type: "Theory" },
          { termName: "Class 7", code: "JSC-703", title: "Mathematics (Class 7)", credit: 0, type: "Theory" },
          { termName: "Class 7", code: "JSC-704", title: "General Science (Class 7)", credit: 0, type: "Theory" },
          { termName: "Class 7", code: "JSC-705", title: "Information & Communication Technology (Class 7)", credit: 0, type: "Lab" },
          { termName: "Class 7", code: "JSC-706", title: "Bangladesh & Global Studies (Class 7)", credit: 0, type: "Theory" },
          { termName: "Class 7", code: "JSC-707", title: "Religion & Moral Education (Class 7)", credit: 0, type: "Theory" },
          { termName: "Class 7", code: "JSC-708", title: "Agriculture Studies / Home Science (Class 7)", credit: 0, type: "Theory", is_optional_subject: true },
          // Class 8 (NCTB Junior Secondary)
          { termName: "Class 8", code: "JSC-801", title: "Bangla 1st & 2nd Paper (Class 8)", credit: 0, type: "Theory" },
          { termName: "Class 8", code: "JSC-802", title: "English 1st & 2nd Paper (Class 8)", credit: 0, type: "Theory" },
          { termName: "Class 8", code: "JSC-803", title: "Mathematics (Class 8)", credit: 0, type: "Theory" },
          { termName: "Class 8", code: "JSC-804", title: "General Science (Class 8)", credit: 0, type: "Theory" },
          { termName: "Class 8", code: "JSC-805", title: "Bangladesh & Global Studies (Class 8)", credit: 0, type: "Theory" },
          { termName: "Class 8", code: "JSC-806", title: "Information & Communication Technology (Class 8)", credit: 0, type: "Lab" },
          { termName: "Class 8", code: "JSC-807", title: "Religion & Moral Education (Class 8)", credit: 0, type: "Theory" },
          { termName: "Class 8", code: "JSC-808", title: "Agriculture Studies / Home Science (Class 8)", credit: 0, type: "Theory", is_optional_subject: true },
        ],
      },
      {
        code: "SSC-SCI",
        name: "Science Group (SSC)",
        faculty: "Secondary School Division",
        office: "Science Wing, Floor 3",
        color: "indigo",
        termLabels: ["Class 9", "Class 10"],
        credit_mode: "closed",
        billing_model: "monthly",
        monthly_tuition_fee: 4800,
        subjects: [
          // Class 9 Science (Common + Science Core + 4th Subject)
          { termName: "Class 9", code: "SSC-101", title: "Bangla 1st & 2nd Paper", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "SSC-107", title: "English 1st & 2nd Paper", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "SSC-109", title: "General Mathematics", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "SSC-154", title: "Information & Communication Technology (ICT)", credit: 0, type: "Lab" },
          { termName: "Class 9", code: "SSC-111", title: "Religion & Moral Education", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "SSC-150", title: "Bangladesh & Global Studies (BGS)", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "SSC-136", title: "Physics", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "SSC-137", title: "Chemistry", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "SSC-138", title: "Biology", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "SSC-126", title: "Higher Mathematics (4th Subject)", credit: 0, type: "Theory", is_optional_subject: true },
          // Class 10 Science (SSC Board Exam Year)
          { termName: "Class 10", code: "SSC-201", title: "Bangla 1st & 2nd Paper (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "SSC-207", title: "English 1st & 2nd Paper (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "SSC-209", title: "General Mathematics (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "SSC-254", title: "ICT & Practical (SSC)", credit: 0, type: "Lab" },
          { termName: "Class 10", code: "SSC-211", title: "Religion & Moral Education (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "SSC-250", title: "Bangladesh & Global Studies (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "SSC-236", title: "Physics & Practical (SSC)", credit: 0, type: "Lab" },
          { termName: "Class 10", code: "SSC-237", title: "Chemistry & Practical (SSC)", credit: 0, type: "Lab" },
          { termName: "Class 10", code: "SSC-238", title: "Biology & Practical (SSC)", credit: 0, type: "Lab" },
          { termName: "Class 10", code: "SSC-226", title: "Higher Mathematics (4th Subject · SSC)", credit: 0, type: "Theory", is_optional_subject: true },
        ],
      },
      {
        code: "SSC-BUS",
        name: "Business Studies Group (SSC)",
        faculty: "Secondary School Division",
        office: "Commerce Wing, Floor 2",
        color: "amber",
        termLabels: ["Class 9", "Class 10"],
        credit_mode: "closed",
        billing_model: "monthly",
        monthly_tuition_fee: 4500,
        subjects: [
          // Class 9 Business Studies
          { termName: "Class 9", code: "BUS-101", title: "Bangla 1st & 2nd Paper", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "BUS-107", title: "English 1st & 2nd Paper", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "BUS-109", title: "General Mathematics", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "BUS-154", title: "Information & Communication Technology (ICT)", credit: 0, type: "Lab" },
          { termName: "Class 9", code: "BUS-111", title: "Religion & Moral Education", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "BUS-127", title: "General Science", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "BUS-146", title: "Accounting", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "BUS-152", title: "Finance & Banking", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "BUS-143", title: "Business Entrepreneurship", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "BUS-134", title: "Agriculture Studies (4th Subject)", credit: 0, type: "Theory", is_optional_subject: true },
          // Class 10 Business Studies (SSC)
          { termName: "Class 10", code: "BUS-201", title: "Bangla 1st & 2nd Paper (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "BUS-207", title: "English 1st & 2nd Paper (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "BUS-209", title: "General Mathematics (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "BUS-254", title: "ICT & Practical (SSC)", credit: 0, type: "Lab" },
          { termName: "Class 10", code: "BUS-246", title: "Accounting (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "BUS-252", title: "Finance & Banking (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "BUS-243", title: "Business Entrepreneurship (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "BUS-234", title: "Agriculture Studies (4th Subject · SSC)", credit: 0, type: "Theory", is_optional_subject: true },
        ],
      },
      {
        code: "SSC-HUM",
        name: "Humanities Group (SSC)",
        faculty: "Secondary School Division",
        office: "Arts Wing, Floor 2",
        color: "rose",
        termLabels: ["Class 9", "Class 10"],
        credit_mode: "closed",
        billing_model: "monthly",
        monthly_tuition_fee: 4400,
        subjects: [
          // Class 9 Humanities
          { termName: "Class 9", code: "HUM-101", title: "Bangla 1st & 2nd Paper", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "HUM-107", title: "English 1st & 2nd Paper", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "HUM-109", title: "General Mathematics", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "HUM-154", title: "Information & Communication Technology (ICT)", credit: 0, type: "Lab" },
          { termName: "Class 9", code: "HUM-111", title: "Religion & Moral Education", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "HUM-127", title: "General Science", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "HUM-153", title: "History of Bangladesh & World Civilization", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "HUM-140", title: "Civics & Citizenship", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "HUM-110", title: "Geography & Environment", credit: 0, type: "Theory" },
          { termName: "Class 9", code: "HUM-134", title: "Agriculture / Home Science (4th Subject)", credit: 0, type: "Theory", is_optional_subject: true },
          // Class 10 Humanities (SSC)
          { termName: "Class 10", code: "HUM-201", title: "Bangla 1st & 2nd Paper (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "HUM-207", title: "English 1st & 2nd Paper (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "HUM-209", title: "General Mathematics (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "HUM-254", title: "ICT & Practical (SSC)", credit: 0, type: "Lab" },
          { termName: "Class 10", code: "HUM-253", title: "History of Bangladesh & World Civilization (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "HUM-240", title: "Civics & Citizenship (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "HUM-210", title: "Geography & Environment (SSC)", credit: 0, type: "Theory" },
          { termName: "Class 10", code: "HUM-234", title: "Agriculture / Home Science (4th Subject · SSC)", credit: 0, type: "Theory", is_optional_subject: true },
        ],
      },
    ],
  },
  hsc: {
    programSlug: "hsc",
    title: "Bangladesh HSC College Starter (Class 11 – 12)",
    description:
      "Creates HSC Science, Business Studies, and Humanities groups for HSC 1st & 2nd Year with complete NCTB subjects.",
    units: [
      {
        code: "HSC-SCI",
        name: "HSC Science",
        faculty: "Higher Secondary College",
        office: "College Science Block, Floor 2",
        color: "indigo",
        termLabels: ["HSC 1st Year", "HSC 2nd Year"],
        credit_mode: "closed",
        billing_model: "monthly",
        monthly_tuition_fee: 5800,
        subjects: [
          { termName: "HSC 1st Year", code: "HSC-101", title: "Bangla 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HSC-107", title: "English 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HSC-275", title: "Information & Communication Technology (ICT)", credit: 0, type: "Lab" },
          { termName: "HSC 1st Year", code: "HSC-174", title: "Physics 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HSC-176", title: "Chemistry 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HSC-265", title: "Higher Mathematics 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HSC-178", title: "Biology 1st Paper (4th Subject)", credit: 0, type: "Theory", is_optional_subject: true },
          { termName: "HSC 2nd Year", code: "HSC-102", title: "Bangla 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HSC-108", title: "English 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HSC-175", title: "Physics 2nd Paper & Practical", credit: 0, type: "Lab" },
          { termName: "HSC 2nd Year", code: "HSC-177", title: "Chemistry 2nd Paper & Practical", credit: 0, type: "Lab" },
          { termName: "HSC 2nd Year", code: "HSC-266", title: "Higher Mathematics 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HSC-179", title: "Biology 2nd Paper (4th Subject)", credit: 0, type: "Lab", is_optional_subject: true },
        ],
      },
      {
        code: "HSC-BUS",
        name: "HSC Business Studies",
        faculty: "Higher Secondary College",
        office: "College Commerce Block, Floor 2",
        color: "amber",
        termLabels: ["HSC 1st Year", "HSC 2nd Year"],
        credit_mode: "closed",
        billing_model: "monthly",
        monthly_tuition_fee: 5500,
        subjects: [
          { termName: "HSC 1st Year", code: "HBU-101", title: "Bangla 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HBU-107", title: "English 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HBU-275", title: "Information & Communication Technology (ICT)", credit: 0, type: "Lab" },
          { termName: "HSC 1st Year", code: "HBU-253", title: "Accounting 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HBU-277", title: "Business Organization & Management 1st", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HBU-292", title: "Finance, Banking & Insurance 1st", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HBU-286", title: "Production Management & Marketing 1st (4th Subject)", credit: 0, type: "Theory", is_optional_subject: true },
          { termName: "HSC 2nd Year", code: "HBU-102", title: "Bangla 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HBU-108", title: "English 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HBU-254", title: "Accounting 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HBU-278", title: "Business Organization & Management 2nd", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HBU-293", title: "Finance, Banking & Insurance 2nd", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HBU-287", title: "Production Management & Marketing 2nd (4th Subject)", credit: 0, type: "Theory", is_optional_subject: true },
        ],
      },
      {
        code: "HSC-HUM",
        name: "HSC Humanities",
        faculty: "Higher Secondary College",
        office: "College Arts Block, Floor 2",
        color: "rose",
        termLabels: ["HSC 1st Year", "HSC 2nd Year"],
        credit_mode: "closed",
        billing_model: "monthly",
        monthly_tuition_fee: 5200,
        subjects: [
          { termName: "HSC 1st Year", code: "HHU-101", title: "Bangla 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HHU-107", title: "English 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HHU-275", title: "Information & Communication Technology (ICT)", credit: 0, type: "Lab" },
          { termName: "HSC 1st Year", code: "HHU-269", title: "Civics & Good Governance 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HHU-109", title: "Economics 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HHU-304", title: "History 1st Paper", credit: 0, type: "Theory" },
          { termName: "HSC 1st Year", code: "HHU-121", title: "Logic 1st Paper (4th Subject)", credit: 0, type: "Theory", is_optional_subject: true },
          { termName: "HSC 2nd Year", code: "HHU-102", title: "Bangla 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HHU-108", title: "English 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HHU-270", title: "Civics & Good Governance 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HHU-110", title: "Economics 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HHU-305", title: "History 2nd Paper", credit: 0, type: "Theory" },
          { termName: "HSC 2nd Year", code: "HHU-122", title: "Logic 2nd Paper (4th Subject)", credit: 0, type: "Theory", is_optional_subject: true },
        ],
      },
    ],
  },
  postgraduate: {
    programSlug: "postgraduate",
    title: "Postgraduate Starter (M.Sc. / MBA)",
    description:
      "Creates M.Sc. in CSE and MBA departments with 4 graduate semesters and open-credit courses.",
    units: [
      {
        code: "MSC-CSE",
        name: "M.Sc. in Computer Science & Engineering",
        faculty: "School of Graduate Studies",
        office: "Graduate Wing, Room 602",
        color: "indigo",
        termLabels: ["1st Semester", "2nd Semester", "3rd Semester", "4th Semester"],
        credit_mode: "open",
        billing_model: "per_credit",
        subjects: [
          { termName: "1st Semester", code: "CSE-6101", title: "Advanced Algorithms & Complexity", credit: 3, type: "Theory", credit_mode: "open" },
          { termName: "1st Semester", code: "CSE-6102", title: "Distributed Systems & Cloud Architecture", credit: 3, type: "Theory", credit_mode: "open" },
          { termName: "1st Semester", code: "CSE-6103", title: "Deep Learning & Neural Computation", credit: 3, type: "Theory", credit_mode: "open" },
          { termName: "2nd Semester", code: "CSE-6201", title: "Research Methodology & Technical Writing", credit: 3, type: "Theory", credit_mode: "closed" },
        ],
      },
      {
        code: "MBA",
        name: "Master of Business Administration",
        faculty: "Graduate School of Business",
        office: "Business Tower, Room 504",
        color: "amber",
        termLabels: ["1st Semester", "2nd Semester", "3rd Semester", "4th Semester"],
        credit_mode: "open",
        billing_model: "per_credit",
        subjects: [
          { termName: "1st Semester", code: "MBA-6101", title: "Strategic Management & Leadership", credit: 3, type: "Theory", credit_mode: "open" },
          { termName: "1st Semester", code: "MBA-6102", title: "Corporate Finance & Valuation", credit: 3, type: "Theory", credit_mode: "open" },
          { termName: "2nd Semester", code: "MBA-6201", title: "Business Analytics & Decision Modeling", credit: 3, type: "Theory", credit_mode: "open" },
        ],
      },
    ],
  },
};

export function resolveEffectiveGradingScale(
  program?: AcademicProgram | null
): GradingScale {
  return program?.grading_scale ?? "cgpa_4";
}

export function resolveEffectiveBillingModel(
  program?: AcademicProgram | null,
  department?: Department | null
): BillingModel {
  if (department?.billing_model && department.billing_model !== "inherit") {
    return department.billing_model;
  }
  return program?.billing_model ?? "fixed_term";
}

/**
 * Deterministic Two-Level Credit Mode & Advising State Resolver.
 *
 * Enforces:
 * - Closed-credit programs/departments with zero Open subjects lock all term
 *   courses (read-only My Courses / My Subjects; advisingEnabled = false).
 * - Toggling even one subject to `credit_mode = 'open'` under a Closed or
 *   Hybrid unit activates Hybrid advising (Closed subjects locked & non-droppable;
 *   Open subjects selectable within min/max caps).
 * - Pure Open-credit departments allow full advising across all term subjects.
 */
export function resolveEffectiveAdvisingState(
  program?: AcademicProgram | null,
  department?: Department | null,
  termSubjects: readonly Pick<Subject, "code" | "credit_mode">[] = []
): EffectiveAdvisingState {
  const baseMode: CreditMode =
    department?.credit_mode && department.credit_mode !== "inherit"
      ? department.credit_mode
      : program?.default_credit_mode ?? "closed";

  const minCredits =
    department?.min_credits ?? program?.min_credits ?? (baseMode === "closed" ? 0 : 9);
  const maxCredits =
    department?.max_credits ?? program?.max_credits ?? (baseMode === "closed" ? 0 : 18);
  const honorMaxCredits =
    program?.honor_max_credits ?? (baseMode === "closed" ? 0 : Math.max(maxCredits, 21));

  const closedSubjects = termSubjects.filter(
    (s) => (s.credit_mode ?? "closed") === "closed"
  );
  const openSubjects = termSubjects.filter((s) => s.credit_mode === "open");

  if (baseMode === "open") {
    return {
      effectiveMode: "open",
      advisingEnabled: true,
      lockedCourseCodes: [],
      advisableCourseCodes: termSubjects.map((s) => s.code),
      minCredits,
      maxCredits,
      honorMaxCredits,
    };
  }

  if (baseMode === "hybrid") {
    if (termSubjects.length > 0 && openSubjects.length === 0) {
      return {
        effectiveMode: "closed",
        advisingEnabled: false,
        lockedCourseCodes: termSubjects.map((s) => s.code),
        advisableCourseCodes: [],
        minCredits: 0,
        maxCredits: 0,
        honorMaxCredits: 0,
      };
    }
    return {
      effectiveMode: "hybrid",
      advisingEnabled: true,
      lockedCourseCodes: closedSubjects.map((s) => s.code),
      advisableCourseCodes: openSubjects.map((s) => s.code),
      minCredits,
      maxCredits,
      honorMaxCredits,
    };
  }

  // baseMode === 'closed'
  if (openSubjects.length > 0) {
    return {
      effectiveMode: "hybrid",
      advisingEnabled: true,
      lockedCourseCodes: closedSubjects.map((s) => s.code),
      advisableCourseCodes: openSubjects.map((s) => s.code),
      minCredits: minCredits > 0 ? minCredits : 9,
      maxCredits: maxCredits > 0 ? maxCredits : 18,
      honorMaxCredits: honorMaxCredits > 0 ? honorMaxCredits : 21,
    };
  }

  return {
    effectiveMode: "closed",
    advisingEnabled: false,
    lockedCourseCodes: termSubjects.map((s) => s.code),
    advisableCourseCodes: [],
    minCredits: 0,
    maxCredits: 0,
    honorMaxCredits: 0,
  };
}

/**
 * True for NCTB fixed-syllabus tiers (Primary, Secondary/SSC, Higher Secondary/HSC)
 * that do not use university credit-based course advising.
 */
export function isSchoolOrHscTier(tierCategory: ProgramTierCategory): boolean {
  return (
    tierCategory === "primary" ||
    tierCategory === "secondary" ||
    tierCategory === "higher_secondary"
  );
}

/** Allowed grading scales for a given academic tier. */
export function getAllowedGradingScales(
  tierCategory: ProgramTierCategory
): GradingScale[] {
  return isSchoolOrHscTier(tierCategory) ? ["gpa_5"] : ["cgpa_4", "gpa_5"];
}

/** Allowed tuition billing models for a given academic tier. */
export function getAllowedBillingModels(
  tierCategory: ProgramTierCategory
): BillingModel[] {
  return isSchoolOrHscTier(tierCategory)
    ? ["monthly", "fixed_term"]
    : ["fixed_term", "per_credit", "monthly"];
}

/** Allowed term structure types for a given academic tier. */
export function getAllowedTermTypes(
  tierCategory: ProgramTierCategory
): ProgramTermType[] {
  if (tierCategory === "primary" || tierCategory === "secondary") {
    return ["class"];
  }
  if (tierCategory === "higher_secondary") {
    return ["year"];
  }
  if (tierCategory === "undergraduate" || tierCategory === "postgraduate") {
    return ["semester", "year"];
  }
  return ["semester", "year", "class"];
}

/** Allowed prerequisite board/degree credentials for registration on a tier. */
export function getAllowedPriorExams(
  tierCategory: ProgramTierCategory
): PriorExamRequirement[] {
  if (tierCategory === "primary" || tierCategory === "secondary") {
    return [];
  }
  if (tierCategory === "higher_secondary") {
    return ["SSC"];
  }
  if (tierCategory === "undergraduate") {
    return ["SSC", "HSC"];
  }
  return ["SSC", "HSC", "UNDERGRAD"];
}

/** Whether a tier displays an optional board/milestone exam label (e.g. SSC, HSC). */
export function supportsBoardExamLabel(
  tierCategory: ProgramTierCategory
): boolean {
  return isSchoolOrHscTier(tierCategory) || tierCategory === "custom";
}

/** Validates a comma-separated term label string for non-empty, unique entries. */
export function validateTermLabels(rawInput: string): {
  terms: string[];
  error: string | null;
} {
  const terms = rawInput
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);

  if (terms.length === 0) {
    return {
      terms: [],
      error: "Enter at least one academic term label.",
    };
  }

  const normalized = new Set(terms.map((t) => t.toLowerCase()));
  if (normalized.size !== terms.length) {
    return {
      terms,
      error: "Term labels must be unique (duplicate term detected).",
    };
  }

  return { terms, error: null };
}

export interface TermSequencePreset {
  id: string;
  label: string;
  termType: ProgramTermType;
  terms: string[];
}

function buildOrdinalLabels(count: number, suffix: string): string[] {
  return Array.from({ length: count }, (_, idx) => {
    const n = idx + 1;
    const mod100 = n % 100;
    const ord =
      mod100 >= 11 && mod100 <= 13
        ? "th"
        : n % 10 === 1
          ? "st"
          : n % 10 === 2
            ? "nd"
            : n % 10 === 3
              ? "rd"
              : "th";
    return `${n}${ord} ${suffix}`;
  });
}

/** Tier-aware display label for Term Structure Type dropdowns. */
export function getTermTypeLabel(
  termType: ProgramTermType,
  tierCategory: ProgramTierCategory
): string {
  if (termType === "class") {
    return "Class (Play – Class 10)";
  }
  if (termType === "year") {
    if (tierCategory === "higher_secondary") {
      return "Academic Year (HSC 1st – 2nd Year)";
    }
    if (tierCategory === "undergraduate") {
      return "Academic Year (1st – 4th Year Honours)";
    }
    if (tierCategory === "postgraduate") {
      return "Academic Year (1st – 2nd Year)";
    }
    return "Academic Year";
  }
  if (tierCategory === "undergraduate") {
    return "Semester (Bi-Semester 8 / Trimester 12)";
  }
  if (tierCategory === "postgraduate") {
    return "Semester (2 – 6 Semesters)";
  }
  return "Semester";
}

/** One-click Bangladesh academic term sequence presets per tier and term type. */
export function getTermSequencePresets(
  tierCategory: ProgramTierCategory,
  termType: ProgramTermType
): TermSequencePreset[] {
  if (tierCategory === "undergraduate") {
    if (termType === "semester") {
      return [
        {
          id: "ug-8",
          label: "8 Semesters (Bi-Semester)",
          termType: "semester",
          terms: buildOrdinalLabels(8, "Semester"),
        },
        {
          id: "ug-12",
          label: "12 Semesters (Trimester)",
          termType: "semester",
          terms: buildOrdinalLabels(12, "Semester"),
        },
        {
          id: "ug-10",
          label: "10 Semesters (5-Year)",
          termType: "semester",
          terms: buildOrdinalLabels(10, "Semester"),
        },
      ];
    }
    if (termType === "year") {
      return [
        {
          id: "ug-y4",
          label: "4 Years (Honours)",
          termType: "year",
          terms: buildOrdinalLabels(4, "Year"),
        },
        {
          id: "ug-y3",
          label: "3 Years (Degree Pass)",
          termType: "year",
          terms: buildOrdinalLabels(3, "Year"),
        },
        {
          id: "ug-y5",
          label: "5 Years (B.Arch / MBBS)",
          termType: "year",
          terms: buildOrdinalLabels(5, "Year"),
        },
      ];
    }
  }

  if (tierCategory === "postgraduate") {
    if (termType === "semester") {
      return [
        {
          id: "pg-2",
          label: "2 Semesters (1 Year)",
          termType: "semester",
          terms: buildOrdinalLabels(2, "Semester"),
        },
        {
          id: "pg-3",
          label: "3 Semesters (1.5 Years)",
          termType: "semester",
          terms: buildOrdinalLabels(3, "Semester"),
        },
        {
          id: "pg-4",
          label: "4 Semesters (2 Years)",
          termType: "semester",
          terms: buildOrdinalLabels(4, "Semester"),
        },
        {
          id: "pg-6",
          label: "6 Semesters (Trimester)",
          termType: "semester",
          terms: buildOrdinalLabels(6, "Semester"),
        },
      ];
    }
    if (termType === "year") {
      return [
        {
          id: "pg-y1",
          label: "1 Year (Masters Final)",
          termType: "year",
          terms: ["1st Year"],
        },
        {
          id: "pg-y2",
          label: "2 Years (Masters)",
          termType: "year",
          terms: buildOrdinalLabels(2, "Year"),
        },
      ];
    }
  }

  if (tierCategory === "higher_secondary" && termType === "year") {
    return [
      {
        id: "hsc-2",
        label: "2 Years (HSC)",
        termType: "year",
        terms: ["HSC 1st Year", "HSC 2nd Year"],
      },
    ];
  }

  if (tierCategory === "primary" && termType === "class") {
    return [
      {
        id: "pri-full",
        label: "Play – Class 5",
        termType: "class",
        terms: [
          "Play",
          "Nursery",
          "KG",
          "Class 1",
          "Class 2",
          "Class 3",
          "Class 4",
          "Class 5",
        ],
      },
      {
        id: "pri-1-5",
        label: "Class 1 – Class 5",
        termType: "class",
        terms: ["Class 1", "Class 2", "Class 3", "Class 4", "Class 5"],
      },
    ];
  }

  if (tierCategory === "secondary" && termType === "class") {
    return [
      {
        id: "sec-6-10",
        label: "Class 6 – Class 10",
        termType: "class",
        terms: ["Class 6", "Class 7", "Class 8", "Class 9", "Class 10"],
      },
    ];
  }

  if (termType === "semester") {
    return [
      {
        id: "custom-s4",
        label: "4 Semesters",
        termType: "semester",
        terms: buildOrdinalLabels(4, "Semester"),
      },
      {
        id: "custom-s8",
        label: "8 Semesters",
        termType: "semester",
        terms: buildOrdinalLabels(8, "Semester"),
      },
      {
        id: "custom-s12",
        label: "12 Semesters",
        termType: "semester",
        terms: buildOrdinalLabels(12, "Semester"),
      },
    ];
  }

  if (termType === "year") {
    return [
      {
        id: "custom-y2",
        label: "2 Years",
        termType: "year",
        terms: buildOrdinalLabels(2, "Year"),
      },
      {
        id: "custom-y4",
        label: "4 Years",
        termType: "year",
        terms: buildOrdinalLabels(4, "Year"),
      },
    ];
  }

  return [
    {
      id: "custom-c1-5",
      label: "Class 1 – Class 5",
      termType: "class",
      terms: ["Class 1", "Class 2", "Class 3", "Class 4", "Class 5"],
    },
    {
      id: "custom-c6-10",
      label: "Class 6 – Class 10",
      termType: "class",
      terms: ["Class 6", "Class 7", "Class 8", "Class 9", "Class 10"],
    },
  ];
}
