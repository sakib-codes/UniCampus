import { NextRequest, NextResponse } from "next/server";
import { checkRateLimit, getClientRateLimitKey } from "@/lib/scalability/rateLimiter";
import { getSupabaseServerClient } from "@/lib/supabase/client";
import {
  normalizeServerProfileRow,
  verifyApplicantOwnership,
} from "@/lib/supabase/registrationServerHelpers";

export async function POST(req: NextRequest) {
  try {
    const rl = await checkRateLimit(getClientRateLimitKey(req, "register:status"), {
      capacity: 15,
      refillPerSecond: 0.25,
    });
    if (!rl.allowed) {
      return NextResponse.json(
        { error: "Too many status lookup requests. Please wait a moment and try again." },
        { status: 429, headers: rl.headers }
      );
    }

    const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
    const supabaseAdmin = getSupabaseServerClient();
    if (!serviceKey || !supabaseAdmin) {
      return NextResponse.json(
        {
          error:
            "Application status lookup requires SUPABASE_SERVICE_ROLE_KEY in server configuration.",
        },
        { status: 503 }
      );
    }

    const body = (await req.json().catch(() => ({}))) as {
      email?: string;
      verifier?: string;
    };
    const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
    const verifier = typeof body.verifier === "string" ? body.verifier.trim() : "";

    if (!email || !email.includes("@")) {
      return NextResponse.json(
        { error: "Please provide a valid registered email address." },
        { status: 400 }
      );
    }

    const { data: row, error } = await supabaseAdmin
      .from("profiles")
      .select(
        "id, full_name, email, phone, emergency_phone, role, program_id, department_id, program_name, semester_id, academic_group, academic_year, student_id, teacher_code, avatar_url, is_approved, account_status, rejection_reason, reviewed_at, reviewed_by, date_of_birth, gender, blood_group, religion, nationality, id_document_type, nid_or_birth_cert, father_name, father_phone, mother_name, mother_phone, present_address, permanent_address, board_exams, undergrad_dossier, teacher_qualifications, admission_payment, email_verified, phone_verified, created_at, departments:department_id(name, code), semesters:semester_id(name)"
      )
      .ilike("email", email)
      .maybeSingle();

    if (error) {
      return NextResponse.json(
        { error: error.message || "Failed to query registration status." },
        { status: 500 }
      );
    }

    if (!row) {
      return NextResponse.json({ found: false });
    }

    const rawRecord = row as unknown as Record<string, unknown>;
    const normalized = normalizeServerProfileRow(rawRecord);
    const status =
      normalized.account_status === "rejected"
        ? "rejected"
        : normalized.account_status === "suspended"
          ? "suspended"
          : normalized.is_approved
            ? "active"
            : "pending";

    const isVerified = await verifyApplicantOwnership({
      req,
      supabaseAdmin,
      profileRow: rawRecord,
      verifier,
    });

    if (!isVerified) {
      return NextResponse.json({
        found: true,
        status,
        role: normalized.role,
        departmentName: normalized.department_name || null,
        rejectionReason: normalized.rejection_reason ?? null,
        reviewedAt: normalized.reviewed_at ?? null,
        reviewedBy: normalized.reviewed_by ?? null,
        needsVerification: true,
      });
    }

    return NextResponse.json({
      found: true,
      status,
      role: normalized.role,
      departmentName: normalized.department_name || null,
      rejectionReason: normalized.rejection_reason ?? null,
      reviewedAt: normalized.reviewed_at ?? null,
      reviewedBy: normalized.reviewed_by ?? null,
      needsVerification: false,
      profile: normalized,
    });
  } catch (err) {
    return NextResponse.json(
      { error: err instanceof Error ? err.message : "Failed to check application status." },
      { status: 500 }
    );
  }
}
