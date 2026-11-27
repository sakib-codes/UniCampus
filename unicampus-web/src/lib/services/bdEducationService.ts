import { adminService } from "@/lib/services/adminService";
import { getSupabaseClient } from "@/lib/supabase/client";
import { generateClientUuid, isUuid, supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type {
  AbsentAlertRecord,
  AcademicSection,
  CertificateType,
  ExamTerm,
  ExamTermType,
  IssuedCertificate,
  PromotionRecord,
  ShiftName,
  StudentWaiverType,
  VersionMedium,
} from "@/types/admin";

export const BD_ERP_UPDATED_EVENT = "unicampus:bd-erp-updated";

const KEYS = {
  SECTIONS: "unicampus_bd_academic_sections_v1",
  EXAM_TERMS: "unicampus_bd_exam_terms_v1",
  PROMOTIONS: "unicampus_bd_promotions_v1",
  CERTIFICATES: "unicampus_bd_certificates_v1",
  ABSENT_ALERTS: "unicampus_bd_absent_alerts_v1",
};

const DEFAULT_EXAM_TERMS: ExamTerm[] = [
  {
    id: "term-half-yearly-2026",
    program_id: null,
    program_slug: "primary",
    academic_year: "2026",
    name: "Half-Yearly Exam 2026",
    exam_type: "half_yearly",
    weight_percent: 40,
    is_published: true,
    is_locked: false,
  },
  {
    id: "term-annual-2026",
    program_id: null,
    program_slug: "primary",
    academic_year: "2026",
    name: "Annual Exam 2026",
    exam_type: "annual",
    weight_percent: 60,
    is_published: false,
    is_locked: false,
  },
  {
    id: "term-ssc-pretest-2026",
    program_id: null,
    program_slug: "secondary_ssc",
    academic_year: "2026",
    name: "Pre-Test Exam 2026",
    exam_type: "pre_test",
    weight_percent: 40,
    is_published: true,
    is_locked: false,
  },
  {
    id: "term-ssc-test-2026",
    program_id: null,
    program_slug: "secondary_ssc",
    academic_year: "2026",
    name: "SSC Test Exam 2026",
    exam_type: "test",
    weight_percent: 60,
    is_published: false,
    is_locked: false,
  },
  {
    id: "term-hsc-test-2026",
    program_id: null,
    program_slug: "hsc",
    academic_year: "2026",
    name: "HSC Test Exam 2026",
    exam_type: "test",
    weight_percent: 100,
    is_published: false,
    is_locked: false,
  },
  {
    id: "term-univ-final-2026",
    program_id: null,
    program_slug: "undergraduate",
    academic_year: "2026",
    name: "Semester Final 2026",
    exam_type: "semester_final",
    weight_percent: 100,
    is_published: false,
    is_locked: false,
  },
];

function readJson<T>(key: string, fallback: T): T {
  if (typeof window === "undefined") return fallback;
  try {
    const raw = window.localStorage.getItem(key);
    if (!raw) return fallback;
    return JSON.parse(raw) as T;
  } catch {
    return fallback;
  }
}

function writeJson<T>(key: string, value: T): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(key, JSON.stringify(value));
    window.dispatchEvent(new Event(BD_ERP_UPDATED_EVENT));
  } catch {
    // ignore quota errors
  }
}

export const WAIVER_PRESETS: Record<
  StudentWaiverType,
  { label: string; labelBn: string; defaultPercent: number }
> = {
  none: { label: "Standard (No Waiver)", labelBn: "সাধারণ (কোনো ছাড় নেই)", defaultPercent: 0 },
  full_free: { label: "Full-Free Studentship (100%)", labelBn: "ফুল-ফ্রি স্টুডেন্টশিপ (১০০%)", defaultPercent: 100 },
  half_free: { label: "Half-Free Studentship (50%)", labelBn: "হাফ-ফ্রি স্টুডেন্টশিপ (৫০%)", defaultPercent: 50 },
  sibling: { label: "Sibling Waiver (25%)", labelBn: "ভাই-বোন ছাড় (২৫%)", defaultPercent: 25 },
  stipend: { label: "Govt. Stipend / Upobritti (40%)", labelBn: "সরকারি উপবৃত্তি (৪০%)", defaultPercent: 40 },
  merit: { label: "Merit Scholarship (30%)", labelBn: "মেধাবৃত্তি (৩০%)", defaultPercent: 30 },
};

class BdEducationService {
  private hydrated = false;

  async hydrateFromSupabase(force = false): Promise<void> {
    if (typeof window === "undefined" || !supabaseSyncBridge.isLive()) return;
    if (this.hydrated && !force) return;
    const client = getSupabaseClient();
    if (!client) return;

    try {
      const [secRes, termRes, promRes, certRes, alertRes] = await Promise.all([
        client.from("academic_sections").select("*").order("term_name"),
        client.from("exam_terms").select("*").order("created_at"),
        client.from("promotion_history").select("*").order("created_at", { ascending: false }).limit(200),
        client.from("issued_certificates").select("*").order("created_at", { ascending: false }).limit(200),
        client.from("absent_alerts").select("*").order("created_at", { ascending: false }).limit(200),
      ]);

      if (!secRes.error && Array.isArray(secRes.data)) {
        writeJson(KEYS.SECTIONS, secRes.data as AcademicSection[]);
      }
      if (!termRes.error && Array.isArray(termRes.data) && termRes.data.length > 0) {
        writeJson(KEYS.EXAM_TERMS, termRes.data as ExamTerm[]);
      }
      if (!promRes.error && Array.isArray(promRes.data)) {
        writeJson(KEYS.PROMOTIONS, promRes.data as PromotionRecord[]);
      }
      if (!certRes.error && Array.isArray(certRes.data)) {
        writeJson(KEYS.CERTIFICATES, certRes.data as IssuedCertificate[]);
      }
      if (!alertRes.error && Array.isArray(alertRes.data)) {
        writeJson(KEYS.ABSENT_ALERTS, alertRes.data as AbsentAlertRecord[]);
      }
      this.hydrated = true;
    } catch {
      // keep local cache if tables not migrated yet
    }
  }

  // --------------------------------------------------------------------------
  // 1. Academic Sections (Shift + Section + Version + Class Teacher)
  // --------------------------------------------------------------------------
  getSections(departmentId?: string): AcademicSection[] {
    const all = readJson<AcademicSection[]>(KEYS.SECTIONS, []);
    return departmentId ? all.filter((s) => s.department_id === departmentId) : all;
  }

  upsertSection(input: {
    id?: string;
    department_id: string;
    term_name: string;
    shift_name: ShiftName;
    section_name: string;
    version_medium: VersionMedium;
    class_teacher_id: string | null;
    class_teacher_name?: string | null;
    room_number: string;
    capacity: number;
  }): AcademicSection {
    const all = this.getSections();
    const record: AcademicSection = {
      id: input.id || generateClientUuid(),
      department_id: input.department_id,
      term_name: input.term_name.trim(),
      shift_name: input.shift_name,
      section_name: input.section_name.trim() || "Section A",
      version_medium: input.version_medium,
      class_teacher_id: input.class_teacher_id,
      class_teacher_name: input.class_teacher_name || null,
      room_number: input.room_number.trim() || "Room 101",
      capacity: Math.max(5, Math.min(300, Math.round(input.capacity || 45))),
    };

    const existingIdx = all.findIndex(
      (s) =>
        s.id === record.id ||
        (s.department_id === record.department_id &&
          s.term_name === record.term_name &&
          s.shift_name === record.shift_name &&
          s.section_name.toLowerCase() === record.section_name.toLowerCase())
    );
    const updated =
      existingIdx >= 0
        ? all.map((s, idx) => (idx === existingIdx ? { ...record, id: s.id } : s))
        : [...all, record];

    writeJson(KEYS.SECTIONS, updated);

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive() && isUuid(record.department_id)) {
      void client.from("academic_sections").upsert(
        {
          id: existingIdx >= 0 ? all[existingIdx].id : record.id,
          department_id: record.department_id,
          term_name: record.term_name,
          shift_name: record.shift_name,
          section_name: record.section_name,
          version_medium: record.version_medium,
          class_teacher_id: isUuid(record.class_teacher_id) ? record.class_teacher_id : null,
          class_teacher_name: record.class_teacher_name,
          room_number: record.room_number,
          capacity: record.capacity,
          updated_at: new Date().toISOString(),
        },
        { onConflict: "department_id,term_name,shift_name,section_name" }
      );
    }

    return existingIdx >= 0 ? { ...record, id: all[existingIdx].id } : record;
  }

  deleteSection(sectionId: string): void {
    const updated = this.getSections().filter((s) => s.id !== sectionId);
    writeJson(KEYS.SECTIONS, updated);

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive() && isUuid(sectionId)) {
      void client.from("academic_sections").delete().eq("id", sectionId);
    }
  }

  // --------------------------------------------------------------------------
  // 2. Exam Terms
  // --------------------------------------------------------------------------
  getExamTerms(programSlug?: string): ExamTerm[] {
    const all = readJson<ExamTerm[]>(KEYS.EXAM_TERMS, DEFAULT_EXAM_TERMS);
    const pool = all.length > 0 ? all : DEFAULT_EXAM_TERMS;
    if (!programSlug) return pool;
    const matched = pool.filter((t) => t.program_slug === programSlug || !t.program_slug);
    return matched.length > 0 ? matched : pool;
  }

  createExamTerm(input: {
    program_id?: string | null;
    program_slug?: string | null;
    academic_year: string;
    name: string;
    exam_type: ExamTermType;
    weight_percent?: number;
  }): ExamTerm {
    const all = this.getExamTerms();
    const created: ExamTerm = {
      id: generateClientUuid(),
      program_id: input.program_id ?? null,
      program_slug: input.program_slug ?? null,
      academic_year: input.academic_year || "2026",
      name: input.name.trim(),
      exam_type: input.exam_type,
      weight_percent: input.weight_percent ?? 100,
      is_published: false,
      is_locked: false,
    };
    writeJson(KEYS.EXAM_TERMS, [...all, created]);

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive()) {
      void client.from("exam_terms").insert({
        id: created.id,
        program_id: isUuid(created.program_id) ? created.program_id : null,
        program_slug: created.program_slug,
        academic_year: created.academic_year,
        name: created.name,
        exam_type: created.exam_type,
        weight_percent: created.weight_percent,
      });
    }
    return created;
  }

  toggleExamTermPublish(termId: string, isPublished: boolean): ExamTerm[] {
    const updated = this.getExamTerms().map((t) =>
      t.id === termId ? { ...t, is_published: isPublished } : t
    );
    writeJson(KEYS.EXAM_TERMS, updated);

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive() && isUuid(termId)) {
      void client
        .from("exam_terms")
        .update({ is_published: isPublished, updated_at: new Date().toISOString() })
        .eq("id", termId);
    }
    return updated;
  }

  // --------------------------------------------------------------------------
  // 3. Batch Annual Promotion & Merit-Based Roll Assignment
  // --------------------------------------------------------------------------
  getPromotionHistory(): PromotionRecord[] {
    return readJson<PromotionRecord[]>(KEYS.PROMOTIONS, []);
  }

  async executeBatchPromotion(input: {
    entries: Array<{
      studentProfileId: string;
      studentId: string;
      studentName: string;
      departmentId: string;
      fromTerm: string;
      toTerm: string;
      fromRoll: number | null;
      toRoll: number | null;
      meritPosition: number | null;
      gpa: number;
      totalMarks: number;
      status: "promoted" | "retained" | "graduated";
    }>;
    academicYear: string;
    actorName: string;
  }): Promise<PromotionRecord[]> {
    const now = new Date().toISOString();
    const newRecords: PromotionRecord[] = [];
    const client = getSupabaseClient();
    const isLive = Boolean(client && supabaseSyncBridge.isLive());
    const historyPayloads: Record<string, unknown>[] = [];

    for (const entry of input.entries) {
      const record: PromotionRecord = {
        id: generateClientUuid(),
        student_profile_id: entry.studentProfileId,
        student_id: entry.studentId,
        student_name: entry.studentName,
        department_id: entry.departmentId,
        academic_year: input.academicYear,
        from_term: entry.fromTerm,
        to_term: entry.toTerm,
        from_roll: entry.fromRoll,
        to_roll: entry.toRoll,
        merit_position: entry.meritPosition,
        gpa: entry.gpa,
        total_marks: entry.totalMarks,
        status: entry.status,
        promoted_by: input.actorName,
        created_at: now,
      };
      newRecords.push(record);

      // Update student profile term & new merit roll if promoted
      if (entry.status === "promoted") {
        const sems = adminService.getSemesters(entry.departmentId);
        const targetSem = sems.find((s) => s.name === entry.toTerm);
        let resolvedSemId: string | null =
          targetSem?.id && isUuid(targetSem.id) ? targetSem.id : null;

        if (isLive && client && !resolvedSemId && isUuid(entry.departmentId)) {
          resolvedSemId = await supabaseSyncBridge.resolveOrEnsureSemesterUuid(
            entry.departmentId,
            entry.toTerm,
            adminService.getDepartmentTermLabels(entry.departmentId)
          );
        }

        adminService.updateProfile(
          entry.studentProfileId,
          {
            semester_name: entry.toTerm,
            semester_id: resolvedSemId ?? targetSem?.id ?? null,
            class_roll: entry.toRoll,
            academic_year: input.academicYear,
          },
          input.actorName
        );

        if (isLive && client && isUuid(entry.studentProfileId)) {
          const profileUpdates: Record<string, unknown> = {
            class_roll: entry.toRoll,
            academic_year: input.academicYear,
          };
          if (resolvedSemId) {
            profileUpdates.semester_id = resolvedSemId;
          }
          const { error: profErr } = await client
            .from("profiles")
            .update(profileUpdates)
            .eq("id", entry.studentProfileId);
          if (profErr) {
            console.warn(
              "[bdEducationService] profile promotion update failed:",
              profErr.message
            );
          }
        }
      } else if (entry.status === "graduated") {
        const graduatedYearLabel = `Graduated · ${input.academicYear}`;
        if (!isLive) {
          adminService.updateProfile(
            entry.studentProfileId,
            {
              semester_name: "Graduated",
              semester_id: null,
              class_roll: entry.toRoll,
              academic_year: graduatedYearLabel,
            },
            input.actorName
          );
        } else if (client && isUuid(entry.studentProfileId)) {
          const { error: gradErr } = await client
            .from("profiles")
            .update({
              semester_id: null,
              class_roll: entry.toRoll,
              academic_year: graduatedYearLabel,
            })
            .eq("id", entry.studentProfileId);
          if (gradErr) {
            console.warn(
              "[bdEducationService] profile graduation update failed:",
              gradErr.message
            );
          }
        }
      }

      if (isLive) {
        historyPayloads.push({
          id: record.id,
          student_profile_id: isUuid(record.student_profile_id)
            ? record.student_profile_id
            : null,
          student_id: record.student_id,
          student_name: record.student_name,
          department_id: isUuid(record.department_id) ? record.department_id : null,
          academic_year: record.academic_year,
          from_term: record.from_term,
          to_term: record.to_term,
          from_roll: record.from_roll,
          to_roll: record.to_roll,
          merit_position: record.merit_position,
          gpa: record.gpa,
          total_marks: record.total_marks,
          status: record.status,
          promoted_by: record.promoted_by,
        });
      }
    }

    if (isLive && client) {
      if (historyPayloads.length > 0) {
        const { error: histErr } = await client
          .from("promotion_history")
          .insert(historyPayloads);
        if (histErr) {
          console.warn(
            "[bdEducationService] promotion_history insert failed:",
            histErr.message
          );
        }
      }
      supabaseSyncBridge.invalidate("profiles:");
      await adminService.hydrateFromSupabase(true);
    }

    const existing = this.getPromotionHistory();
    writeJson(KEYS.PROMOTIONS, [...newRecords, ...existing].slice(0, 500));

    const promotedCount = newRecords.filter((r) => r.status === "promoted").length;
    const graduatedCount = newRecords.filter((r) => r.status === "graduated").length;
    adminService.logAction({
      category: "Snapshot",
      title: "Batch Class Promotion Executed",
      description: `Processed ${newRecords.length} students (${promotedCount} promoted, ${graduatedCount} graduated) for ${input.academicYear}.`,
      actor_name: input.actorName,
    });

    return newRecords;
  }

  // --------------------------------------------------------------------------
  // 4. Official Certificates (TC, Testimonial, Bonafide, Character)
  // --------------------------------------------------------------------------
  getCertificates(): IssuedCertificate[] {
    return readJson<IssuedCertificate[]>(KEYS.CERTIFICATES, []);
  }

  issueCertificate(input: {
    studentProfileId: string | null;
    studentId: string;
    studentName: string;
    type: CertificateType;
    remarks?: string;
    issuedBy: string;
    metadata?: Record<string, string | number | boolean | null>;
    markStudentTransferred?: boolean;
  }): IssuedCertificate {
    const existing = this.getCertificates();
    const prefixMap: Record<CertificateType, string> = {
      tc: "TC",
      testimonial: "TST",
      bonafide: "BNF",
      character: "CHR",
    };
    const year = new Date().getFullYear();
    const seq = String(existing.length + 1).padStart(4, "0");
    const cert: IssuedCertificate = {
      id: generateClientUuid(),
      certificate_no: `${prefixMap[input.type]}-${year}-${seq}`,
      student_profile_id: input.studentProfileId,
      student_id: input.studentId,
      student_name: input.studentName,
      type: input.type,
      issue_date: new Date().toISOString().slice(0, 10),
      remarks: input.remarks || null,
      issued_by: input.issuedBy,
      metadata: input.metadata || {},
      created_at: new Date().toISOString(),
    };

    writeJson(KEYS.CERTIFICATES, [cert, ...existing]);

    if (input.type === "tc" && input.markStudentTransferred && input.studentProfileId) {
      adminService.updateProfile(input.studentProfileId, {
        account_status: "suspended",
      });
    }

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive()) {
      void client.from("issued_certificates").insert({
        id: cert.id,
        certificate_no: cert.certificate_no,
        student_profile_id: isUuid(cert.student_profile_id)
          ? cert.student_profile_id
          : null,
        student_id: cert.student_id,
        student_name: cert.student_name,
        type: cert.type,
        issue_date: cert.issue_date,
        remarks: cert.remarks,
        issued_by: cert.issued_by,
        metadata: cert.metadata,
      });
    }

    adminService.logAction({
      category: "Snapshot",
      title: `Certificate Issued (${cert.certificate_no})`,
      description: `Issued ${input.type.toUpperCase()} certificate to ${input.studentName} (${input.studentId}).`,
      actor_name: input.issuedBy,
    });

    return cert;
  }

  // --------------------------------------------------------------------------
  // 5. Guardian Morning Absent Alerts
  // --------------------------------------------------------------------------
  getAbsentAlerts(guardianPhone?: string): AbsentAlertRecord[] {
    const all = readJson<AbsentAlertRecord[]>(KEYS.ABSENT_ALERTS, []);
    if (!guardianPhone) return all;
    const digits = guardianPhone.replace(/\D/g, "").slice(-10);
    if (!digits) return [];
    return all.filter((a) =>
      (a.guardian_phone || "").replace(/\D/g, "").endsWith(digits)
    );
  }

  recordAbsentAlerts(
    alerts: Array<{
      studentProfileId?: string | null;
      studentId: string;
      studentName: string;
      guardianPhone?: string | null;
      departmentId?: string | null;
      courseCode: string;
      courseTitle: string;
      dateStr: string;
      teacherName: string;
    }>
  ): AbsentAlertRecord[] {
    if (alerts.length === 0) return [];
    const existing = this.getAbsentAlerts();
    const now = new Date().toISOString();
    const created: AbsentAlertRecord[] = alerts.map((a) => ({
      id: generateClientUuid(),
      student_profile_id: a.studentProfileId ?? null,
      student_id: a.studentId,
      student_name: a.studentName,
      guardian_phone: a.guardianPhone ?? null,
      department_id: a.departmentId ?? null,
      course_code: a.courseCode,
      course_title: a.courseTitle,
      date_str: a.dateStr,
      teacher_name: a.teacherName,
      is_acknowledged: false,
      created_at: now,
    }));

    writeJson(KEYS.ABSENT_ALERTS, [...created, ...existing].slice(0, 300));

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive()) {
      void client.from("absent_alerts").insert(
        created.map((c) => ({
          id: c.id,
          student_profile_id: isUuid(c.student_profile_id)
            ? c.student_profile_id
            : null,
          student_id: c.student_id,
          student_name: c.student_name,
          guardian_phone: c.guardian_phone,
          department_id: isUuid(c.department_id) ? c.department_id : null,
          course_code: c.course_code,
          course_title: c.course_title,
          date_str: c.date_str,
          teacher_name: c.teacher_name,
        }))
      );
    }

    return created;
  }

  acknowledgeAbsentAlert(alertId: string): void {
    const updated = this.getAbsentAlerts().map((a) =>
      a.id === alertId ? { ...a, is_acknowledged: true } : a
    );
    writeJson(KEYS.ABSENT_ALERTS, updated);

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive() && isUuid(alertId)) {
      void client
        .from("absent_alerts")
        .update({ is_acknowledged: true })
        .eq("id", alertId);
    }
  }

  // --------------------------------------------------------------------------
  // 6. Student Waivers & Board Exam Registration Helpers
  // --------------------------------------------------------------------------
  updateStudentWaiver(
    profileId: string,
    waiverType: StudentWaiverType,
    waiverPercent: number
  ): void {
    const clamped = Math.max(0, Math.min(100, Number(waiverPercent) || 0));
    adminService.updateProfile(profileId, {
      waiver_type: waiverType,
      waiver_percent: clamped,
    });

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive() && isUuid(profileId)) {
      void client
        .from("profiles")
        .update({ waiver_type: waiverType, waiver_percent: clamped })
        .eq("id", profileId);
    }
  }

  updateStudentBoardExamMeta(
    profileId: string,
    updates: {
      board_roll?: string | null;
      board_registration_no?: string | null;
      board_exam_center?: string | null;
      test_exam_eligible?: boolean;
    }
  ): void {
    adminService.updateProfile(profileId, updates);

    const client = getSupabaseClient();
    if (client && supabaseSyncBridge.isLive() && isUuid(profileId)) {
      void client.from("profiles").update(updates).eq("id", profileId);
    }
  }
}

export const bdEducationService = new BdEducationService();
