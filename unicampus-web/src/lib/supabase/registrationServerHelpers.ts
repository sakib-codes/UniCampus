import type { SupabaseClient } from "@supabase/supabase-js";
import type { NextRequest } from "next/server";
import type {
  AdmissionPaymentRecord,
  BoardExamRecord,
  Profile,
  TeacherQualificationRecord,
  UndergradDossierRecord,
  VerificationDocumentsRecord,
} from "@/types/admin";

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export function isUuid(value: string | null | undefined): value is string {
  return Boolean(value && UUID_REGEX.test(value));
}

export function stripDataOrBlobUrl(val: string | null | undefined): string | null {
  if (!val || typeof val !== "string") return null;
  const trimmed = val.trim();
  if (!trimmed || trimmed.startsWith("data:") || trimmed.startsWith("blob:")) {
    return null;
  }
  return trimmed;
}

export function normalizeServerProfileRow(raw: Record<string, unknown>): Profile {
  const depts = raw.departments as { name?: string; code?: string } | null | undefined;
  const sems = raw.semesters as { name?: string } | null | undefined;
  const cleaned: Record<string, unknown> = { ...raw };
  delete cleaned.departments;
  delete cleaned.semesters;
  if (depts?.name && !cleaned.department_name) {
    cleaned.department_name = depts.name;
  }
  if (sems?.name && !cleaned.semester_name) {
    cleaned.semester_name = sems.name;
  }
  return cleaned as unknown as Profile;
}

export async function resolveDepartmentAndSemesterUuids(
  supabaseAdmin: SupabaseClient,
  departmentIdInput: string | null | undefined,
  deptCodeInput: string | null | undefined,
  semesterIdInput: string | null | undefined,
  semesterNameInput: string | null | undefined
): Promise<{ departmentId: string | null; semesterId: string | null }> {
  let departmentId: string | null = isUuid(departmentIdInput)
    ? departmentIdInput
    : null;

  if (!departmentId && deptCodeInput) {
    const cleanCode = deptCodeInput.trim();
    if (cleanCode) {
      const { data: deptRow } = await supabaseAdmin
        .from("departments")
        .select("id")
        .ilike("code", cleanCode)
        .maybeSingle();
      departmentId = deptRow?.id ?? null;
    }
  }

  let semesterId: string | null = isUuid(semesterIdInput) ? semesterIdInput : null;
  if (!semesterId && departmentId && semesterNameInput) {
    const { data: semRow } = await supabaseAdmin
      .from("semesters")
      .select("id")
      .eq("department_id", departmentId)
      .eq("name", semesterNameInput)
      .maybeSingle();
    semesterId = semRow?.id ?? null;
  }

  return { departmentId, semesterId };
}

function inferImageMime(file: File): string {
  const ext = (file.name.split(".").pop() || "").toLowerCase();
  if (file.type && ["image/jpeg", "image/png", "image/webp"].includes(file.type)) {
    return file.type;
  }
  if (ext === "jpg" || ext === "jpeg") return "image/jpeg";
  if (ext === "webp") return "image/webp";
  if (ext === "png") return "image/png";
  return file.type || "image/png";
}

function inferDocMime(file: File): string {
  const ext = (file.name.split(".").pop() || "").toLowerCase();
  if (
    file.type &&
    ["application/pdf", "image/jpeg", "image/png"].includes(file.type)
  ) {
    return file.type;
  }
  if (ext === "pdf") return "application/pdf";
  if (ext === "jpg" || ext === "jpeg") return "image/jpeg";
  if (ext === "png") return "image/png";
  return file.type || "application/pdf";
}

export async function uploadServerAvatar(
  supabaseAdmin: SupabaseClient,
  userId: string,
  file: File
): Promise<string> {
  const ext = (file.name.split(".").pop() || "png").toLowerCase();
  const contentType = inferImageMime(file);
  if (!["image/jpeg", "image/png", "image/webp"].includes(contentType)) {
    throw new Error("Profile photo must be a JPG, PNG, or WebP image.");
  }

  const safeId = userId.replace(/[^a-zA-Z0-9_-]/g, "_");
  const path = `${safeId}/avatar-${Date.now()}.${ext}`;
  const buffer = Buffer.from(await file.arrayBuffer());

  const { data, error } = await supabaseAdmin.storage
    .from("avatars")
    .upload(path, buffer, {
      upsert: true,
      cacheControl: "3600",
      contentType,
    });

  if (error || !data) {
    throw new Error(error?.message || "Failed to upload avatar photo.");
  }

  const { data: pub } = supabaseAdmin.storage.from("avatars").getPublicUrl(data.path);
  return pub.publicUrl;
}

export async function uploadServerAcademicDocument(
  supabaseAdmin: SupabaseClient,
  userId: string,
  category: string,
  file: File
): Promise<{ signedUrl: string; storagePath: string }> {
  const ext = (file.name.split(".").pop() || "pdf").toLowerCase();
  const contentType = inferDocMime(file);
  if (
    !["application/pdf", "image/jpeg", "image/png"].includes(contentType)
  ) {
    throw new Error(
      `Unsupported document type for ${file.name}. Allowed: PDF, JPG, PNG.`
    );
  }

  const safeName = file.name
    .replace(/\.[^/.]+$/, "")
    .replace(/[^a-zA-Z0-9_-]/g, "_")
    .slice(0, 40);
  const safeCat = category.replace(/[^a-zA-Z0-9_-]/g, "_") || "documents";
  const path = `${userId}/${safeCat}/${Date.now()}-${safeName}.${ext}`;
  const buffer = Buffer.from(await file.arrayBuffer());

  const { data, error } = await supabaseAdmin.storage
    .from("academic-documents")
    .upload(path, buffer, {
      upsert: true,
      cacheControl: "3600",
      contentType,
    });

  if (error || !data) {
    throw new Error(
      error?.message || `Failed to upload ${file.name} to academic-documents.`
    );
  }

  const { data: signedData, error: signedErr } = await supabaseAdmin.storage
    .from("academic-documents")
    .createSignedUrl(data.path, 60 * 60 * 24 * 365);

  if (signedErr || !signedData?.signedUrl) {
    throw new Error(
      signedErr?.message || `Failed to generate signed URL for ${file.name}.`
    );
  }

  return { signedUrl: signedData.signedUrl, storagePath: data.path };
}

export interface ServerRegistrationFiles {
  avatarFile?: File | null;
  paymentSlipFile?: File | null;
  sscMarksheetFile?: File | null;
  hscMarksheetFile?: File | null;
  undergradTranscriptFile?: File | null;
  transferCertFile?: File | null;
  cvFile?: File | null;
  certificateFile?: File | null;
  studentIdDocFile?: File | null;
  fatherNidFile?: File | null;
  motherNidFile?: File | null;
  sscRegCardFile?: File | null;
  hscRegCardFile?: File | null;
  testimonialFile?: File | null;
  undergradCertFile?: File | null;
  teacherNidFile?: File | null;
  bedMedFile?: File | null;
  experienceLetterFile?: File | null;
  bloodGroupProofFile?: File | null;
}

export function extractRegistrationFilesFromFormData(
  formData: FormData
): ServerRegistrationFiles {
  const pickFile = (key: string): File | null => {
    const val = formData.get(key);
    return val instanceof File && val.size > 0 ? val : null;
  };
  return {
    avatarFile: pickFile("avatarFile"),
    paymentSlipFile: pickFile("paymentSlipFile"),
    sscMarksheetFile: pickFile("sscMarksheetFile"),
    hscMarksheetFile: pickFile("hscMarksheetFile"),
    undergradTranscriptFile: pickFile("undergradTranscriptFile"),
    transferCertFile: pickFile("transferCertFile"),
    cvFile: pickFile("cvFile"),
    certificateFile: pickFile("certificateFile"),
    studentIdDocFile: pickFile("studentIdDocFile"),
    fatherNidFile: pickFile("fatherNidFile"),
    motherNidFile: pickFile("motherNidFile"),
    sscRegCardFile: pickFile("sscRegCardFile"),
    hscRegCardFile: pickFile("hscRegCardFile"),
    testimonialFile: pickFile("testimonialFile"),
    undergradCertFile: pickFile("undergradCertFile"),
    teacherNidFile: pickFile("teacherNidFile"),
    bedMedFile: pickFile("bedMedFile"),
    experienceLetterFile: pickFile("experienceLetterFile"),
    bloodGroupProofFile: pickFile("bloodGroupProofFile"),
  };
}

export async function applyServerRegistrationUploads(
  supabaseAdmin: SupabaseClient,
  userId: string,
  payload: Record<string, unknown>,
  files: ServerRegistrationFiles
): Promise<{
  avatarUrl: string | null;
  admissionPayment: AdmissionPaymentRecord | null;
  boardExams: BoardExamRecord[];
  undergradDossier: UndergradDossierRecord | null;
  teacherQualifications: TeacherQualificationRecord | null;
  verificationDocuments: VerificationDocumentsRecord;
}> {
  let avatarUrl = stripDataOrBlobUrl(
    typeof payload.avatar_url === "string" ? payload.avatar_url : null
  );
  if (files.avatarFile) {
    avatarUrl = await uploadServerAvatar(supabaseAdmin, userId, files.avatarFile);
  }

  let admissionPayment = (payload.admission_payment ?? null) as (AdmissionPaymentRecord & { transaction_id?: string }) | null;
  if (admissionPayment) {
    const normalizedTrxId = admissionPayment.trx_id || admissionPayment.transaction_id || "";
    admissionPayment = {
      ...admissionPayment,
      trx_id: normalizedTrxId,
      slip_preview_url:
        stripDataOrBlobUrl(admissionPayment.slip_preview_url) || undefined,
    };
  }
  if (files.paymentSlipFile && admissionPayment) {
    const uploaded = await uploadServerAcademicDocument(
      supabaseAdmin,
      userId,
      "payment-slips",
      files.paymentSlipFile
    );
    admissionPayment = {
      ...admissionPayment,
      slip_filename: files.paymentSlipFile.name,
      slip_preview_url: uploaded.signedUrl,
    };
  }

  let boardExams: BoardExamRecord[] = Array.isArray(payload.board_exams)
    ? (payload.board_exams as Array<BoardExamRecord & { roll?: string }>).map((ex) => ({
        ...ex,
        roll_number: ex.roll_number || ex.roll || undefined,
      }))
    : [];
  if (files.sscMarksheetFile) {
    const uploaded = await uploadServerAcademicDocument(
      supabaseAdmin,
      userId,
      "ssc-marksheets",
      files.sscMarksheetFile
    );
    const hasSsc = boardExams.some((ex) => ex.exam === "SSC");
    boardExams = hasSsc
      ? boardExams.map((ex) =>
          ex.exam === "SSC"
            ? {
                ...ex,
                marksheet_filename: files.sscMarksheetFile!.name,
                marksheet_url: uploaded.signedUrl,
              }
            : ex
        )
      : [
          ...boardExams,
          {
            exam: "SSC",
            board: "",
            passing_year: "",
            gpa: "",
            marksheet_filename: files.sscMarksheetFile.name,
            marksheet_url: uploaded.signedUrl,
          },
        ];
  }
  if (files.hscMarksheetFile) {
    const uploaded = await uploadServerAcademicDocument(
      supabaseAdmin,
      userId,
      "hsc-marksheets",
      files.hscMarksheetFile
    );
    const hasHsc = boardExams.some((ex) => ex.exam === "HSC");
    boardExams = hasHsc
      ? boardExams.map((ex) =>
          ex.exam === "HSC"
            ? {
                ...ex,
                marksheet_filename: files.hscMarksheetFile!.name,
                marksheet_url: uploaded.signedUrl,
              }
            : ex
        )
      : [
          ...boardExams,
          {
            exam: "HSC",
            board: "",
            passing_year: "",
            gpa: "",
            marksheet_filename: files.hscMarksheetFile.name,
            marksheet_url: uploaded.signedUrl,
          },
        ];
  }

  let undergradDossier = (payload.undergrad_dossier ?? null) as UndergradDossierRecord | null;
  if (files.undergradTranscriptFile && undergradDossier) {
    const uploaded = await uploadServerAcademicDocument(
      supabaseAdmin,
      userId,
      "undergrad-transcripts",
      files.undergradTranscriptFile
    );
    undergradDossier = {
      ...undergradDossier,
      transcript_filename: files.undergradTranscriptFile.name,
      transcript_url: uploaded.signedUrl,
    };
  }

  const verificationDocuments: VerificationDocumentsRecord =
    payload.verification_documents &&
    typeof payload.verification_documents === "object" &&
    !Array.isArray(payload.verification_documents)
      ? { ...(payload.verification_documents as VerificationDocumentsRecord) }
      : {};

  const uploadDocRef = async (
    file: File | null | undefined,
    category: string
  ) => {
    if (!file) return undefined;
    const uploaded = await uploadServerAcademicDocument(
      supabaseAdmin,
      userId,
      category,
      file
    );
    return {
      filename: file.name,
      url: uploaded.signedUrl,
      uploaded_at: new Date().toISOString(),
    };
  };

  if (files.transferCertFile) {
    verificationDocuments.transfer_cert_doc = await uploadDocRef(
      files.transferCertFile,
      "transfer-certificates"
    );
  }
  if (files.studentIdDocFile) {
    verificationDocuments.student_id_doc = await uploadDocRef(
      files.studentIdDocFile,
      "student-id"
    );
  }
  if (files.fatherNidFile) {
    verificationDocuments.father_nid_doc = await uploadDocRef(
      files.fatherNidFile,
      "guardian-nid"
    );
  }
  if (files.motherNidFile) {
    verificationDocuments.mother_nid_doc = await uploadDocRef(
      files.motherNidFile,
      "guardian-nid"
    );
  }
  if (files.sscRegCardFile) {
    verificationDocuments.ssc_reg_card_doc = await uploadDocRef(
      files.sscRegCardFile,
      "board-reg-cards"
    );
  }
  if (files.hscRegCardFile) {
    verificationDocuments.hsc_reg_card_doc = await uploadDocRef(
      files.hscRegCardFile,
      "board-reg-cards"
    );
  }
  if (files.testimonialFile) {
    verificationDocuments.testimonial_doc = await uploadDocRef(
      files.testimonialFile,
      "testimonials"
    );
  }
  if (files.undergradCertFile) {
    verificationDocuments.undergrad_certificate_doc = await uploadDocRef(
      files.undergradCertFile,
      "undergrad-certificates"
    );
  }
  if (files.teacherNidFile) {
    verificationDocuments.teacher_nid_doc = await uploadDocRef(
      files.teacherNidFile,
      "teacher-nid"
    );
  }
  if (files.bedMedFile) {
    verificationDocuments.bed_med_doc = await uploadDocRef(
      files.bedMedFile,
      "teacher-docs"
    );
  }
  if (files.experienceLetterFile) {
    verificationDocuments.experience_letter_doc = await uploadDocRef(
      files.experienceLetterFile,
      "teacher-docs"
    );
  }
  if (files.bloodGroupProofFile) {
    verificationDocuments.blood_group_proof_doc = await uploadDocRef(
      files.bloodGroupProofFile,
      "blood-group-proofs"
    );
    verificationDocuments.blood_group_proof_requested = false;
    verificationDocuments.blood_group_proof_status = "submitted";
  }

  let teacherQualifications = (payload.teacher_qualifications ?? null) as TeacherQualificationRecord | null;
  if (
    typeof payload.designation === "string" &&
    payload.designation.trim() &&
    (!teacherQualifications || !teacherQualifications.designation)
  ) {
    teacherQualifications = {
      designation: payload.designation.trim(),
      employment_type: teacherQualifications?.employment_type || "Full-Time",
      highest_degree: teacherQualifications?.highest_degree || "",
      undergrad_degree: teacherQualifications?.undergrad_degree || "",
      undergrad_university: teacherQualifications?.undergrad_university || "",
      undergrad_year: teacherQualifications?.undergrad_year || "",
      undergrad_cgpa: teacherQualifications?.undergrad_cgpa || "",
      experience_years: teacherQualifications?.experience_years || "0",
      specialization: teacherQualifications?.specialization || "",
      ...teacherQualifications,
    };
  }
  if (files.cvFile && teacherQualifications) {
    const uploaded = await uploadServerAcademicDocument(
      supabaseAdmin,
      userId,
      "faculty-cv",
      files.cvFile
    );
    teacherQualifications = {
      ...teacherQualifications,
      cv_filename: files.cvFile.name,
      cv_url: uploaded.signedUrl,
    };
  }
  if (files.certificateFile && teacherQualifications) {
    const uploaded = await uploadServerAcademicDocument(
      supabaseAdmin,
      userId,
      "faculty-certificates",
      files.certificateFile
    );
    teacherQualifications = {
      ...teacherQualifications,
      certificate_filename: files.certificateFile.name,
      certificate_url: uploaded.signedUrl,
    };
  }

  return {
    avatarUrl,
    admissionPayment,
    boardExams,
    undergradDossier,
    teacherQualifications,
    verificationDocuments,
  };
}

export async function verifyApplicantOwnership(params: {
  req: NextRequest;
  supabaseAdmin: SupabaseClient;
  profileRow: Record<string, unknown>;
  verifier?: string | null;
}): Promise<boolean> {
  const { req, supabaseAdmin, profileRow, verifier } = params;

  const authHeader = req.headers.get("authorization") || "";
  const token = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
  if (token) {
    const { data: callerAuth, error } = await supabaseAdmin.auth.getUser(token);
    if (!error && callerAuth.user && callerAuth.user.id === String(profileRow.id)) {
      return true;
    }
  }

  const cleanVerifier = typeof verifier === "string" ? verifier.trim() : "";
  if (!cleanVerifier) return false;

  const verifierDigits = cleanVerifier.replace(/\D/g, "");
  if (verifierDigits.length >= 6) {
    const phoneCandidates = [
      profileRow.phone,
      profileRow.father_phone,
      profileRow.mother_phone,
      profileRow.emergency_phone,
    ]
      .map((v) => (typeof v === "string" ? v.replace(/\D/g, "") : ""))
      .filter((d) => d.length >= 6);

    if (
      phoneCandidates.some(
        (pd) =>
          pd.endsWith(verifierDigits) ||
          (verifierDigits.length >= 10 && pd.endsWith(verifierDigits.slice(-10)))
      )
    ) {
      return true;
    }
  }

  const lowerVerifier = cleanVerifier.toLowerCase();
  const nid =
    typeof profileRow.nid_or_birth_cert === "string"
      ? profileRow.nid_or_birth_cert.trim().toLowerCase()
      : "";
  const studentId =
    typeof profileRow.student_id === "string"
      ? profileRow.student_id.trim().toLowerCase()
      : "";
  const teacherCode =
    typeof profileRow.teacher_code === "string"
      ? profileRow.teacher_code.trim().toLowerCase()
      : "";

  return Boolean(
    (nid && lowerVerifier === nid) ||
      (studentId && lowerVerifier === studentId) ||
      (teacherCode && lowerVerifier === teacherCode)
  );
}
