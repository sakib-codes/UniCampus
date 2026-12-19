import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient } from "@/lib/supabase/client";
import {
  applyServerRegistrationUploads,
  extractRegistrationFilesFromFormData,
  isUuid,
  normalizeServerProfileRow,
  resolveDepartmentAndSemesterUuids,
  verifyApplicantOwnership,
  type ServerRegistrationFiles,
} from "@/lib/supabase/registrationServerHelpers";

export async function POST(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "register:resubmit"), {
      capacity: 8,
      refillPerSecond: 0.15,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many resubmission requests. Please wait a moment and try again." },
        { status: 429, headers: rl.headers }
      );
    }

    const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const supabaseAdmin = getSupabaseServerClient();
    if (!serviceKey || !supabaseAdmin) {
      return NextResponse.json(
        {
          error:
            "Application resubmission requires SUPABASE_SERVICE_ROLE_KEY in server configuration.",
        },
        { status: 503 }
      );
    }

    const contentType = req.headers.get("content-type") || "";
    let email = "";
    let verifier = "";
    let deptCode = "";
    let payload: Record<string, unknown> = {};
    let files: ServerRegistrationFiles = {};

    if (contentType.includes("multipart/form-data")) {
      const formData = await req.formData();
      email = String(formData.get("email") || "").trim().toLowerCase();
      verifier = String(formData.get("verifier") || "").trim();
      deptCode = String(formData.get("deptCode") || "").trim();
      const rawPayload = formData.get("payload");
      if (typeof rawPayload === "string" && rawPayload.trim()) {
        try {
          const parsed = JSON.parse(rawPayload) as unknown;
          if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
            return NextResponse.json(
              { error: "Invalid JSON payload." },
              { status: 400 }
            );
          }
          payload = parsed as Record<string, unknown>;
        } catch {
          return NextResponse.json(
            { error: "Invalid JSON payload." },
            { status: 400 }
          );
        }
      }
      files = extractRegistrationFilesFromFormData(formData);
    } else {
      const body = (await req.json().catch(() => ({}))) as Record<string, unknown>;
      email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
      verifier = typeof body.verifier === "string" ? body.verifier.trim() : "";
      deptCode = typeof body.deptCode === "string" ? body.deptCode.trim() : "";
      payload =
        body.payload && typeof body.payload === "object"
          ? (body.payload as Record<string, unknown>)
          : {};
    }

    if (!email && typeof payload.email === "string") {
      email = payload.email.trim().toLowerCase();
    }

    if (!email || !email.includes("@")) {
      return NextResponse.json(
        { error: "Valid registered email address is required." },
        { status: 400 }
      );
    }

    const { data: existingRow, error: fetchErr } = await supabaseAdmin
      .from("profiles")
      .select(
        "id, email, phone, father_phone, mother_phone, emergency_phone, nid_or_birth_cert, student_id, teacher_code, account_status, is_approved, role, department_id, semester_id, avatar_url, board_exams, undergrad_dossier, teacher_qualifications, admission_payment, verification_documents"
      )
      .ilike("email", email)
      .maybeSingle();

    if (fetchErr) {
      return NextResponse.json(
        { error: fetchErr.message || "Failed to look up application." },
        { status: 500 }
      );
    }

    if (!existingRow) {
      return NextResponse.json(
        { error: "No application found for this email address." },
        { status: 404 }
      );
    }

    const rawExisting = existingRow as unknown as Record<string, unknown>;
    const authorized = await verifyApplicantOwnership({
      req,
      supabaseAdmin,
      profileRow: rawExisting,
      verifier,
    });

    if (!authorized) {
      return NextResponse.json(
        {
          error:
            "Identity verification failed. Provide your registered phone number, NID/Birth Certificate, or Academic ID.",
        },
        { status: 403 }
      );
    }

    if (existingRow.account_status !== "rejected") {
      return NextResponse.json(
        { error: "Only rejected applications can be edited and resubmitted." },
        { status: 409 }
      );
    }

    const { departmentId, semesterId } = await resolveDepartmentAndSemesterUuids(
      supabaseAdmin,
      typeof payload.department_id === "string"
        ? payload.department_id
        : existingRow.department_id,
      deptCode,
      typeof payload.semester_id === "string"
        ? payload.semester_id
        : existingRow.semester_id,
      typeof payload.semester_name === "string" ? payload.semester_name : null
    );

    const hasPayloadField = (field: string): boolean =>
      Object.prototype.hasOwnProperty.call(payload, field) &&
      payload[field] !== undefined;

    const uploadPayload: Record<string, unknown> = { ...payload };
    if (
      (!hasPayloadField("admission_payment") || !payload.admission_payment) &&
      files.paymentSlipFile
    ) {
      uploadPayload.admission_payment =
        rawExisting.admission_payment &&
        typeof rawExisting.admission_payment === "object"
          ? rawExisting.admission_payment
          : {};
    }
    if (
      !hasPayloadField("board_exams") &&
      (files.sscMarksheetFile || files.hscMarksheetFile)
    ) {
      uploadPayload.board_exams = Array.isArray(rawExisting.board_exams)
        ? rawExisting.board_exams
        : [];
    }
    if (
      (!hasPayloadField("undergrad_dossier") || !payload.undergrad_dossier) &&
      files.undergradTranscriptFile
    ) {
      uploadPayload.undergrad_dossier =
        rawExisting.undergrad_dossier &&
        typeof rawExisting.undergrad_dossier === "object"
          ? rawExisting.undergrad_dossier
          : {};
    }
    if (
      (!hasPayloadField("teacher_qualifications") ||
        !payload.teacher_qualifications) &&
      (files.cvFile || files.certificateFile)
    ) {
      uploadPayload.teacher_qualifications =
        rawExisting.teacher_qualifications &&
        typeof rawExisting.teacher_qualifications === "object"
          ? rawExisting.teacher_qualifications
          : {};
    }

    const hasVerificationDocFiles = Boolean(
      files.transferCertFile ||
        files.studentIdDocFile ||
        files.fatherNidFile ||
        files.motherNidFile ||
        files.sscRegCardFile ||
        files.hscRegCardFile ||
        files.testimonialFile ||
        files.undergradCertFile ||
        files.teacherNidFile ||
        files.bedMedFile ||
        files.experienceLetterFile ||
        files.bloodGroupProofFile
    );
    if (
      (!hasPayloadField("verification_documents") ||
        !payload.verification_documents) &&
      hasVerificationDocFiles
    ) {
      uploadPayload.verification_documents =
        rawExisting.verification_documents &&
        typeof rawExisting.verification_documents === "object"
          ? rawExisting.verification_documents
          : {};
    }

    const uploaded = await applyServerRegistrationUploads(
      supabaseAdmin,
      existingRow.id,
      uploadPayload,
      files
    );

    // Allowlist strictly mutable applicant fields + reset approval workflow state
    const updatePatch: Record<string, unknown> = {
      account_status: "pending",
      is_approved: false,
      rejection_reason: null,
      reviewed_at: null,
      reviewed_by: null,
      department_id: departmentId,
      semester_id: semesterId,
    };

    if (hasPayloadField("avatar_url") || Boolean(files.avatarFile)) {
      updatePatch.avatar_url = uploaded.avatarUrl;
    }
    if (
      hasPayloadField("board_exams") ||
      Boolean(files.sscMarksheetFile) ||
      Boolean(files.hscMarksheetFile)
    ) {
      updatePatch.board_exams = uploaded.boardExams;
    }
    if (
      hasPayloadField("undergrad_dossier") ||
      Boolean(files.undergradTranscriptFile)
    ) {
      updatePatch.undergrad_dossier = uploaded.undergradDossier;
    }
    if (
      hasPayloadField("teacher_qualifications") ||
      Boolean(files.cvFile) ||
      Boolean(files.certificateFile)
    ) {
      updatePatch.teacher_qualifications = uploaded.teacherQualifications;
    }
    if (hasPayloadField("admission_payment") || Boolean(files.paymentSlipFile)) {
      updatePatch.admission_payment = uploaded.admissionPayment;
    }
    if (hasPayloadField("verification_documents") || hasVerificationDocFiles) {
      updatePatch.verification_documents = uploaded.verificationDocuments;
    }

    const stringAllowlist = [
      "full_name",
      "phone",
      "emergency_phone",
      "date_of_birth",
      "gender",
      "blood_group",
      "religion",
      "nationality",
      "id_document_type",
      "nid_or_birth_cert",
      "father_name",
      "father_phone",
      "mother_name",
      "mother_phone",
      "present_address",
      "permanent_address",
      "program_name",
      "academic_group",
      "academic_year",
      "version_medium",
      "shift_name",
      "section_name",
    ] as const;

    for (const field of stringAllowlist) {
      if (field in payload) {
        const v = payload[field];
        updatePatch[field] = typeof v === "string" ? v.trim() || null : null;
      }
    }

    if ("program_id" in payload) {
      updatePatch.program_id = isUuid(
        typeof payload.program_id === "string" ? payload.program_id : null
      )
        ? payload.program_id
        : null;
    }

    const { data: updatedRow, error: updateErr } = await supabaseAdmin
      .from("profiles")
      .update(updatePatch)
      .eq("id", existingRow.id)
      .select("*, departments:department_id(name, code), semesters:semester_id(name)")
      .maybeSingle();

    if (updateErr || !updatedRow) {
      return NextResponse.json(
        { error: updateErr?.message || "Failed to resubmit application." },
        { status: 500 }
      );
    }

    return NextResponse.json({
      ok: true,
      profile: normalizeServerProfileRow(updatedRow as Record<string, unknown>),
    });
  } catch (err) {
    return NextResponse.json(
      { error: err instanceof Error ? err.message : "Application resubmission failed." },
      { status: 500 }
    );
  }
}
