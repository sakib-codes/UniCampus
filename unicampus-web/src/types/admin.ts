export type UserRoleType = 'student' | 'teacher' | 'admin';

export type AdminRoleLevel = 'super_admin' | 'dept_admin';

export type ProgramTierCategory =
  | 'primary'
  | 'secondary'
  | 'higher_secondary'
  | 'undergraduate'
  | 'postgraduate'
  | 'custom';

export type ProgramTermType = 'class' | 'year' | 'semester';

export type CreditMode = 'closed' | 'open' | 'hybrid';

export type SubjectCreditMode = 'closed' | 'open';

export type DepartmentCreditMode = 'inherit' | CreditMode;

export type GradingScale = 'gpa_5' | 'cgpa_4';

export type BillingModel = 'monthly' | 'fixed_term' | 'per_credit';

export type DepartmentBillingModel = 'inherit' | BillingModel;

export type PriorExamRequirement = 'JSC' | 'SSC' | 'HSC' | 'UNDERGRAD';

export type InstitutionPresetKey =
  | 'primary_school'
  | 'full_school'
  | 'school_and_college'
  | 'degree_college'
  | 'university'
  | 'full_campus';

export interface ProgramTerminology {
  termLabel: string;
  termLabelPlural: string;
  unitLabel: string;
  unitLabelPlural: string;
  facultyLabel: string;
  facultyLabelPlural: string;
  studentIdLabel: string;
  courseLabel: string;
  courseLabelPlural: string;
  gpaLabel: string;
  advisingClosedLabel: string;
}

export interface AcademicProgram {
  id: string;
  slug: string;
  name: string;
  short_label: string;
  tier_category: ProgramTierCategory;
  is_built_in: boolean;
  is_enabled: boolean;
  term_type: ProgramTermType;
  term_labels: string[];
  default_credit_mode: CreditMode;
  min_credits: number;
  max_credits: number;
  honor_max_credits: number;
  grading_scale: GradingScale;
  board_exam_name?: string | null;
  required_prior_exams: PriorExamRequirement[];
  billing_model: BillingModel;
  default_tuition_amount: number;
  per_credit_rate: number;
  base_term_fee: number;
  terminology: ProgramTerminology;
  sort_order: number;
  created_at?: string;
  updated_at?: string;
}

export interface EffectiveAdvisingState {
  effectiveMode: CreditMode;
  advisingEnabled: boolean;
  lockedCourseCodes: string[];
  advisableCourseCodes: string[];
  minCredits: number;
  maxCredits: number;
  honorMaxCredits: number;
}

export interface BoardExamRecord {
  exam: 'JSC' | 'SSC' | 'HSC';
  board: string;
  group?: string;
  passing_year: string;
  roll_number?: string;
  registration_number?: string;
  gpa: string;
  institution?: string;
  marksheet_filename?: string;
  marksheet_url?: string;
}

export interface UndergradDossierRecord {
  degree: string;
  university: string;
  department?: string;
  passing_year: string;
  cgpa: string;
  transcript_filename?: string;
  transcript_url?: string;
}

export interface UploadedDocumentRef {
  filename: string;
  url?: string;
  uploaded_at?: string;
}

export interface VerificationDocumentsRecord {
  // Student identity & legal guardian documents
  student_id_doc?: UploadedDocumentRef;
  blood_group_proof_doc?: UploadedDocumentRef;
  blood_group_proof_requested?: boolean;
  blood_group_proof_requested_at?: string;
  blood_group_proof_requested_by?: string;
  blood_group_proof_status?: "missing" | "requested" | "submitted" | "verified";
  father_nid_no?: string;
  father_nid_doc?: UploadedDocumentRef;
  mother_nid_no?: string;
  mother_nid_doc?: UploadedDocumentRef;
  local_guardian?: {
    name: string;
    relation?: string;
    phone: string;
    nid_no?: string;
  };
  // Student prior school & academic documents
  previous_school?: string;
  previous_class?: string;
  transfer_cert_doc?: UploadedDocumentRef;
  ssc_reg_card_doc?: UploadedDocumentRef;
  hsc_reg_card_doc?: UploadedDocumentRef;
  testimonial_doc?: UploadedDocumentRef;
  undergrad_certificate_doc?: UploadedDocumentRef;
  // Teacher legal & academic documents
  teacher_nid_doc?: UploadedDocumentRef;
  ntrca_or_index_no?: string;
  bed_med_doc?: UploadedDocumentRef;
  experience_letter_doc?: UploadedDocumentRef;
  research_profile_url?: string;
  // Admin verification checklist state
  verified_checks?: Record<string, boolean>;
}

export interface TeacherQualificationRecord {
  designation: string;
  employment_type: 'Full-Time' | 'Adjunct' | 'Visiting';
  highest_degree: string;
  undergrad_degree: string;
  undergrad_university: string;
  undergrad_year: string;
  undergrad_cgpa: string;
  postgrad_degree?: string;
  postgrad_university?: string;
  postgrad_year?: string;
  postgrad_cgpa?: string;
  experience_years: string;
  specialization: string;
  cv_filename?: string;
  cv_url?: string;
  certificate_filename?: string;
  certificate_url?: string;
}

export interface AdmissionPaymentRecord {
  method: 'bKash' | 'Nagad' | 'Rocket' | 'Bank Deposit / Pay Slip';
  trx_id: string;
  amount: string;
  paid_date?: string;
  slip_filename?: string;
  slip_preview_url?: string;
}

export interface Profile {
  id: string;
  full_name: string;
  email: string;
  phone?: string;
  role: UserRoleType;
  admin_role?: AdminRoleLevel;
  program_id?: string | null;
  department_id: string;
  department_name?: string;
  program_name?: string | null;
  semester_id: string | null;
  semester_name?: string | null;
  academic_year?: string | null;
  academic_group?: string | null;
  section_name?: string | null;
  shift_name?: string | null;
  version_medium?: VersionMedium | null;
  class_roll?: number | null;
  board_roll?: string | null;
  board_registration_no?: string | null;
  board_exam_center?: string | null;
  test_exam_eligible?: boolean;
  waiver_type?: StudentWaiverType;
  waiver_percent?: number;
  teacher_code: string | null;
  student_id: string | null;
  avatar_url: string;
  is_approved: boolean;
  created_at: string;
  account_status?: 'active' | 'pending' | 'suspended' | 'rejected';
  rejection_reason?: string | null;
  reviewed_at?: string | null;
  reviewed_by?: string | null;
  academic_hold?: boolean;
  financial_hold?: boolean;
  hold_reason?: string | null;
  assigned_courses?: string[];
  // Bangladeshi Academic & Identity Metadata
  date_of_birth?: string;
  gender?: string;
  blood_group?: string;
  religion?: string;
  nationality?: string;
  id_document_type?: 'NID' | 'Birth Certificate';
  nid_or_birth_cert?: string;
  father_name?: string;
  father_phone?: string;
  mother_name?: string;
  mother_phone?: string;
  emergency_phone?: string;
  present_address?: string;
  permanent_address?: string;
  board_exams?: BoardExamRecord[];
  undergrad_dossier?: UndergradDossierRecord | null;
  teacher_qualifications?: TeacherQualificationRecord;
  admission_payment?: AdmissionPaymentRecord | null;
  verification_documents?: VerificationDocumentsRecord | null;
  email_verified?: boolean;
  phone_verified?: boolean;
  bio?: string | null;
  availability_status?: string | null;
  office_room?: string | null;
  office_hours?: string | null;
  social_links?: Record<string, unknown> | null;
  payout_preferences?: Record<string, unknown> | null;
  notification_preferences?: Record<string, unknown> | null;
  base_salary?: number | null;
}

export interface UserRole {
  id: string;
  user_id: string;
  role: string;
  is_primary: boolean;
}

export interface Department {
  id: string;
  program_id?: string | null;
  name: string;
  code: string;
  head_teacher_id: string | null;
  head_teacher_name?: string;
  dept_admin_id?: string | null;
  dept_admin_name?: string | null;
  dept_admin_email?: string | null;
  office?: string | null;
  status?: 'Accredited • Active' | 'Pending Review';
  faculty?: string;
  color?: string;
  /** Number of semesters/terms in this unit's program (default 8 for undergrad). */
  total_semesters?: number;
  credit_mode?: DepartmentCreditMode;
  min_credits?: number | null;
  max_credits?: number | null;
  billing_model?: DepartmentBillingModel;
  monthly_tuition_fee?: number | null;
  per_credit_rate?: number | null;
  base_term_fee?: number | null;
  stats?: {
    students: number;
    teachers: number;
    courses: number;
  };
}

export type StrictOrdinalSemesterName =
  | '1st Semester'
  | '2nd Semester'
  | '3rd Semester'
  | '4th Semester'
  | '5th Semester'
  | '6th Semester'
  | '7th Semester'
  | '8th Semester'
  | '9th Semester'
  | '10th Semester'
  | '11th Semester'
  | '12th Semester';

export type AcademicTermName = StrictOrdinalSemesterName | (string & {});

/** Backwards-compatible alias for `AcademicTermName` supporting Class, Year & Semester labels. */
export type OrdinalSemesterName = AcademicTermName;

export interface Semester {
  id: string;
  department_id: string;
  name: AcademicTermName;
  order_index: number;
}

export interface Subject {
  id: string;
  department_id: string;
  semester_id: string;
  code: string;
  title: string;
  credit: number;
  type?: 'Theory' | 'Lab';
  credit_mode?: SubjectCreditMode;
  is_optional_subject?: boolean;
  prerequisites?: string[];
  assigned_teacher_id?: string | null;
  assigned_teacher_name?: string | null;
}

export interface ClassRoutine {
  id: string;
  subject_code: string;
  subject_title: string;
  day_of_week: number; // 0 = Sunday .. 6 = Saturday
  start_time: string; // 'HH:mm'
  end_time: string; // 'HH:mm'
  room: string;
  section: string;
  teacher_name: string;
  teacher_id: string | null;
  department_name: string;
  semester_name: AcademicTermName;
  meeting_url?: string | null;
}

export interface SectionSwapRequest {
  id: string;
  student_profile_id: string;
  student_id: string | null;
  student_name: string;
  department_id: string | null;
  course_code: string;
  current_section: string;
  requested_slot: string;
  reason: string;
  status: 'pending' | 'approved' | 'rejected';
  reviewed_by: string | null;
  reviewer_note: string | null;
  reviewed_at: string | null;
  created_at: string;
  updated_at: string;
}

export type NoticeTargetRole = 'all' | 'student' | 'teacher' | 'admin';

export interface Notice {
  id: string;
  title: string;
  body: string;
  category: string;
  target_role: NoticeTargetRole;
  department_id: string | null;
  department_name?: string;
  attachments: string[];
  pinned: boolean;
  created_at: string;
  author_id?: string | null;
  author_name?: string;
  views?: number;
  status?: 'Published' | 'Draft' | 'Archived';
}

export type TransactionType = 'student_fee' | 'teacher_wage' | 'late_fine';
export type PaymentMethod = 'bKash' | 'SSLCommerz' | 'Moneybag' | 'Nagad' | 'Bank Transfer' | 'Card';
export type PaymentStatus = 'Paid' | 'Pending' | 'Overdue';

export type FeeCategory = 'Tuition' | 'Lab' | 'Library' | 'Exam' | 'Late Fine' | 'Transport';

export interface FeeLineItem {
  id: string;
  label: string;
  category: FeeCategory;
  amount: number;
}

export interface SemesterInvoice {
  id: string;
  invoice_no: string;
  student_profile_id?: string | null;
  student_id: string;
  student_name: string;
  department_id?: string | null;
  department_name: string;
  semester_name: AcademicTermName;
  term_label: string;
  invoice_type?: 'tuition' | 'monthly' | 'per_credit' | 'custom' | 'late_fine';
  billing_model?: BillingModel;
  billing_period?: string | null;
  enrolled_credits?: number | null;
  per_credit_rate?: number | null;
  base_term_fee?: number | null;
  due_date: string;
  line_items: FeeLineItem[];
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  status: PaymentStatus;
  payment_id?: string | null;
  transaction_id?: string | null;
  receipt_number?: string | null;
  last_paid_at: string | null;
}

export interface GatewaySessionRequest {
  gateway: 'moneybag';
  mode?: 'live_sandbox' | 'interactive_demo';
  paymentId?: string;
  amount: number;
  invoiceId: string;
  studentId?: string;
  studentName?: string;
  payerReference?: string;
}

export interface GatewaySessionResponse {
  gateway: 'moneybag';
  mode: 'live_sandbox' | 'interactive_demo';
  paymentId: string;
  redirectUrl?: string;
  amount: number;
  invoiceId: string;
  sessionKey?: string;
  tran_id?: string;
}

export interface PaymentTransaction {
  id: string;
  transaction_id: string; // 'TXN-YYYYMMDD-XXXX'
  user_name: string;
  student_id: string | null;
  user_id: string;
  department_name: string;
  semester_name: AcademicTermName | null;
  invoice_id?: string | null;
  billing_period?: string | null;
  enrolled_credits?: number | null;
  per_credit_rate?: number | null;
  type: TransactionType;
  amount: number;
  payment_method: PaymentMethod;
  status: PaymentStatus;
  receipt_number: string; // 'REC-XXXXXX'
  created_at: string;
}

export type WageStatus = 'Disbursed' | 'Pending';

export interface TeacherWage {
  id: string;
  teacher_name: string;
  teacher_code: string;
  teacher_id: string;
  department_name: string;
  month: string; // e.g. 'August 2026'
  base_amount: number;
  allowances: number;
  deductions: number;
  net_amount: number;
  status: WageStatus;
  payment_method: string;
  disbursed_at: string | null;
  transaction_id: string | null;
}

export interface AuditLogItem {
  id: string;
  time: string;
  timestamp: string;
  category:
    | 'Access'
    | 'Gradebook'
    | 'Routine'
    | 'Snapshot'
    | 'Finance'
    | 'Notice'
    | 'Curriculum'
    | 'Hold';
  title: string;
  description: string;
  actor_name: string;
  department_id?: string | null;
  department_name?: string;
  iconBg?: string;
  iconColor?: string;
}

export interface GradebookPolicy {
  course_code: string;
  course_title?: string;
  department_id?: string;
  is_locked: boolean;
  locked_at?: string | null;
  locked_by?: string | null;
  submission_deadline?: string;
  status: 'Open' | 'Submitted' | 'Locked' | 'Verified';
}

// ============================================================================
// Bangladesh Education System Deep ERP Types (Phases A–F)
// ============================================================================

export type ShiftName = 'Morning' | 'Day' | 'Evening';
export type VersionMedium = 'Bangla Version' | 'English Version';
export type ExamTermType =
  | 'half_yearly'
  | 'annual'
  | 'pre_test'
  | 'test'
  | 'midterm'
  | 'semester_final';
export type StudentWaiverType =
  | 'none'
  | 'full_free'
  | 'half_free'
  | 'sibling'
  | 'stipend'
  | 'merit';
export type CertificateType = 'tc' | 'testimonial' | 'bonafide' | 'character';

export interface AcademicSection {
  id: string;
  department_id: string;
  term_name: string;
  shift_name: ShiftName;
  section_name: string;
  version_medium: VersionMedium;
  class_teacher_id: string | null;
  class_teacher_name?: string | null;
  room_number: string;
  capacity: number;
}

export interface ExamTerm {
  id: string;
  program_id: string | null;
  program_slug?: string | null;
  academic_year: string;
  name: string;
  exam_type: ExamTermType;
  weight_percent: number;
  is_published: boolean;
  is_locked: boolean;
}

export interface PromotionRecord {
  id: string;
  student_profile_id: string;
  student_id: string;
  student_name: string;
  department_id: string | null;
  academic_year: string;
  from_term: string;
  to_term: string;
  from_roll: number | null;
  to_roll: number | null;
  merit_position: number | null;
  gpa: number;
  total_marks: number;
  status: 'promoted' | 'retained' | 'graduated' | 'transferred';
  promoted_by: string;
  created_at: string;
}

export interface IssuedCertificate {
  id: string;
  certificate_no: string;
  student_profile_id: string | null;
  student_id: string;
  student_name: string;
  type: CertificateType;
  issue_date: string;
  remarks?: string | null;
  issued_by: string;
  metadata?: Record<string, string | number | boolean | null>;
  created_at: string;
}

export interface AbsentAlertRecord {
  id: string;
  student_profile_id: string | null;
  student_id: string;
  student_name: string;
  guardian_phone: string | null;
  department_id: string | null;
  course_code: string;
  course_title: string;
  date_str: string;
  teacher_name: string;
  is_acknowledged: boolean;
  created_at: string;
}
