import { NextRequest, NextResponse } from "next/server";
import {
  normalizeAcademicIdFormats,
  renderAcademicIdFromPattern,
  resolveActiveAcademicIdFormat,
} from "@/lib/academicIdFormats";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient } from "@/lib/supabase/client";
import {
  applyServerRegistrationUploads,
  extractRegistrationFilesFromFormData,
  isUuid,
  normalizeServerProfileRow,
  resolveDepartmentAndSemesterUuids,
  type ServerRegistrationFiles,
} from "@/lib/supabase/registrationServerHelpers";

export async function POST(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "register:complete"), {
      capacity: 10,
      refillPerSecond: 0.2,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many registration attempts. Please wait a moment and try again." },
        { status: 429, headers: rl.headers }
      );
    }

    const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const supabaseAdmin = getSupabaseServerClient();
    if (!serviceKey || !supabaseAdmin) {
      return NextResponse.json(
        {
          error:
            "Registration completion requires SUPABASE_SERVICE_ROLE_KEY in server configuration.",
        },
        { status: 503 }
      );
    }

    const contentType = req.headers.get("content-type") || "";
    let userId = "";
    let email = "";
    let deptCode = "";
    let payload: Record<string, unknown> = {};
    let files: ServerRegistrationFiles = {};

    if (contentType.includes("multipart/form-data")) {
      const formData = await req.formData();
      userId = String(formData.get("userId") || "").trim();
      email = String(formData.get("email") || "").trim().toLowerCase();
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
      userId = typeof body.userId === "string" ? body.userId.trim() : "";
      email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
      deptCode = typeof body.deptCode === "string" ? body.deptCode.trim() : "";
      payload =
        body.payload && typeof body.payload === "object"
          ? (body.payload as Record<string, unknown>)
          : {};
    }

    if (!isUuid(userId) || !email || !email.includes("@")) {
      return NextResponse.json(
        { error: "Valid userId and email are required to complete registration." },
        { status: 400 }
      );
    }

    const { data: authUserRes, error: authUserErr } =
      await supabaseAdmin.auth.admin.getUserById(userId);
    if (authUserErr || !authUserRes?.user) {
      return NextResponse.json(
        { error: "Authentication user record not found." },
        { status: 404 }
      );
    }

    const authEmail = (authUserRes.user.email || "").trim().toLowerCase();
    if (!authEmail || authEmail !== email) {
      return NextResponse.json(
        { error: "Email does not match the registered authentication user." },
        { status: 403 }
      );
    }

    const { data: existingProfile } = await supabaseAdmin
      .from("profiles")
      .select("id, is_approved, account_status, student_id, teacher_code")
      .eq("id", userId)
      .maybeSingle();

    if (existingProfile) {
      if (existingProfile.is_approved || existingProfile.account_status === "active") {
        return NextResponse.json(
          { error: "This account is already approved and active." },
          { status: 409 }
        );
      }
      if (existingProfile.account_status === "rejected") {
        return NextResponse.json(
          {
            error:
              "This application was rejected. Please use /api/register/resubmit (Check Status & Re-Apply) to submit corrections.",
          },
          { status: 409 }
        );
      }
    }

    const role = payload.role === "teacher" ? "teacher" : "student";

    const { departmentId, semesterId } = await resolveDepartmentAndSemesterUuids(
      supabaseAdmin,
      typeof payload.department_id === "string" ? payload.department_id : null,
      deptCode,
      typeof payload.semester_id === "string" ? payload.semester_id : null,
      typeof payload.semester_name === "string" ? payload.semester_name : null
    );

    let studentId = existingProfile?.student_id || null;
    let teacherCode = existingProfile?.teacher_code || null;

    if ((role === "student" && !studentId) || (role === "teacher" && !teacherCode)) {
      const admissionYear = new Date().getFullYear();
      const safeDept = (deptCode || "GEN").toUpperCase();

      const { data: settingsRow } = await supabaseAdmin
        .from("system_settings")
        .select(
          "academic_id_formats, active_student_id_format_id, active_teacher_id_format_id"
        )
        .eq("id", "global")
        .maybeSingle();

      const formats = normalizeAcademicIdFormats(settingsRow?.academic_id_formats);
      const activeFormatId =
        role === "student"
          ? settingsRow?.active_student_id_format_id
            ? String(settingsRow.active_student_id_format_id)
            : undefined
          : settingsRow?.active_teacher_id_format_id
            ? String(settingsRow.active_teacher_id_format_id)
            : undefined;
      const activeFormat = resolveActiveAcademicIdFormat(
        role,
        formats,
        activeFormatId
      );

      const { data: atomicId } = await supabaseAdmin.rpc("generate_academic_id", {
        p_role: role,
        p_dept_code: safeDept,
        p_admission_year: admissionYear,
      });

      const trailingDigits =
        typeof atomicId === "string" ? atomicId.match(/(\d+)$/)?.[1] : undefined;
      let seq = Math.max(
        1,
        trailingDigits ? Number(trailingDigits) : Number(activeFormat.startSeq) || 1001
      );
      let candidate = renderAcademicIdFromPattern(
        activeFormat.pattern,
        safeDept,
        seq,
        admissionYear
      );

      const idCol = role === "student" ? "student_id" : "teacher_code";
      for (let attempt = 0; attempt < 20; attempt++) {
        const { data: taken } = await supabaseAdmin
          .from("profiles")
          .select("id")
          .eq(idCol, candidate)
          .maybeSingle();
        if (!taken) break;
        seq += 1;
        candidate = renderAcademicIdFromPattern(
          activeFormat.pattern,
          safeDept,
          seq,
          admissionYear
        );
      }

      if (role === "student") studentId = candidate;
      if (role === "teacher") teacherCode = candidate;
    }

    const uploaded = await applyServerRegistrationUploads(
      supabaseAdmin,
      userId,
      payload,
      files
    );

    const insertRow = {
      id: userId,
      full_name: typeof payload.full_name === "string" ? payload.full_name.trim() : "",
      email: authEmail,
      role,
      admin_role: null,
      program_id: isUuid(typeof payload.program_id === "string" ? payload.program_id : null)
        ? (payload.program_id as string)
        : null,
      department_id: departmentId,
      program_name: typeof payload.program_name === "string" ? payload.program_name : null,
      semester_id: semesterId,
      academic_group:
        typeof payload.academic_group === "string" ? payload.academic_group : null,
      section_name:
        typeof payload.section_name === "string" && payload.section_name
          ? payload.section_name
          : "Section A",
      shift_name:
        typeof payload.shift_name === "string" && payload.shift_name
          ? payload.shift_name
          : "Morning",
      version_medium:
        typeof payload.version_medium === "string" && payload.version_medium
          ? payload.version_medium
          : null,
      class_roll:
        typeof payload.class_roll === "number" &&
        Number.isInteger(payload.class_roll) &&
        payload.class_roll > 0 &&
        payload.class_roll <= 2147483647
          ? payload.class_roll
          : null,
      undergrad_dossier: uploaded.undergradDossier,
      student_id: role === "student" ? studentId : null,
      teacher_code: role === "teacher" ? teacherCode : null,
      avatar_url: uploaded.avatarUrl,
      is_approved: false,
      account_status: "pending",
      academic_hold: false,
      financial_hold: false,
      waiver_type: "none",
      waiver_percent: 0,
      rejection_reason: null,
      reviewed_at: null,
      reviewed_by: null,
      phone: typeof payload.phone === "string" ? payload.phone : null,
      emergency_phone:
        typeof payload.emergency_phone === "string" ? payload.emergency_phone : null,
      date_of_birth:
        typeof payload.date_of_birth === "string" ? payload.date_of_birth : null,
      gender: typeof payload.gender === "string" ? payload.gender : null,
      blood_group: typeof payload.blood_group === "string" ? payload.blood_group : null,
      religion: typeof payload.religion === "string" ? payload.religion : null,
      nationality:
        typeof payload.nationality === "string" && payload.nationality
          ? payload.nationality
          : "Bangladeshi",
      id_document_type:
        typeof payload.id_document_type === "string" ? payload.id_document_type : null,
      nid_or_birth_cert:
        typeof payload.nid_or_birth_cert === "string" ? payload.nid_or_birth_cert : null,
      father_name: typeof payload.father_name === "string" ? payload.father_name : null,
      father_phone: typeof payload.father_phone === "string" ? payload.father_phone : null,
      mother_name: typeof payload.mother_name === "string" ? payload.mother_name : null,
      mother_phone: typeof payload.mother_phone === "string" ? payload.mother_phone : null,
      present_address:
        typeof payload.present_address === "string" ? payload.present_address : null,
      permanent_address:
        typeof payload.permanent_address === "string" ? payload.permanent_address : null,
      academic_year:
        typeof payload.academic_year === "string" ? payload.academic_year : null,
      board_exams: uploaded.boardExams,
      teacher_qualifications: uploaded.teacherQualifications,
      admission_payment: uploaded.admissionPayment,
      verification_documents: uploaded.verificationDocuments,
      email_verified: Boolean(payload.email_verified),
      email_verified_at: payload.email_verified ? new Date().toISOString() : null,
      phone_verified: Boolean(payload.phone_verified),
      phone_verified_at: payload.phone_verified ? new Date().toISOString() : null,
    };

    const { data: inserted, error: insertErr } = await supabaseAdmin
      .from("profiles")
      .upsert(insertRow, { onConflict: "id" })
      .select("*, departments:department_id(name, code), semesters:semester_id(name)")
      .maybeSingle();

    if (insertErr || !inserted) {
      return NextResponse.json(
        { error: insertErr?.message || "Failed to persist registration profile." },
        { status: 500 }
      );
    }

    return NextResponse.json({
      ok: true,
      profile: normalizeServerProfileRow(inserted as Record<string, unknown>),
    });
  } catch (err) {
    return NextResponse.json(
      { error: err instanceof Error ? err.message : "Registration completion failed." },
      { status: 500 }
    );
  }
}
