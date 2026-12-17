"use client";

import React, { useEffect, useMemo, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  Award,
  CheckCircle2,
  FileBadge2,
  Printer,
  ShieldCheck,
} from "lucide-react";
import {
  Badge,
  BilingualToggle,
  Button,
  Collapse,
  EmptyState,
  Modal,
  MotionSection,
  PageHeader,
  Select,
  Tabs,
  Toast,
} from "@/components/ui";
import { Switch } from "@/components/common/Switch";
import { adminService } from "@/lib/services/adminService";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import { useAdminAuth } from "@/context/AdminAuthContext";
import type { CertificateType, IssuedCertificate } from "@/types/admin";

const CERT_OPTIONS: { value: CertificateType; label: string; labelBn: string }[] = [
  { value: "tc", label: "Transfer Certificate (TC)", labelBn: "ছাড়পত্র (Transfer Certificate)" },
  { value: "testimonial", label: "Testimonial", labelBn: "প্রশংসাপত্র (Testimonial)" },
  { value: "bonafide", label: "Bonafide / Studentship Certificate", labelBn: "অধ্যয়নরত প্রত্যয়নপত্র" },
  { value: "character", label: "Character Certificate", labelBn: "চারিত্রিক সনদপত্র" },
];

export default function AdminCertificatesPage() {
  const { currentUser, isDeptAdmin, effectiveDeptId } = useAdminAuth();
  const prefersReducedMotion = useReducedMotion();
  const [tick, setTick] = useState(0);
  const [activeTab, setActiveTab] = useState<"certificates" | "board_form">("certificates");
  const [selectedStudentId, setSelectedStudentId] = useState("");
  const [certType, setCertType] = useState<CertificateType>("tc");
  const [remarks, setRemarks] = useState("Conduct and moral character were found satisfactory.");
  const [markTransferred, setMarkTransferred] = useState(false);
  const [previewCert, setPreviewCert] = useState<IssuedCertificate | null>(null);
  const [printLang, setPrintLang] = useState<"en" | "bn">("en");
  const [toastMsg, setToastMsg] = useState<string | null>(null);

  useEffect(() => {
    void Promise.all([
      adminService.hydrateFromSupabase(),
      bdEducationService.hydrateFromSupabase(),
    ]).then(() => setTick((t) => t + 1));
    const bump = () => setTick((t) => t + 1);
    window.addEventListener(BD_ERP_UPDATED_EVENT, bump);
    window.addEventListener("unicampus:profiles-updated", bump);
    return () => {
      window.removeEventListener(BD_ERP_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:profiles-updated", bump);
    };
  }, []);

  const branding = useInstitutionBranding();

  const scopedDeptId = isDeptAdmin
    ? currentUser?.department_id || null
    : effectiveDeptId && effectiveDeptId !== "all"
    ? effectiveDeptId
    : null;

  const students = useMemo(() => {
    void tick;
    if (isDeptAdmin && !scopedDeptId) return [];
    return adminService
      .getProfiles()
      .filter(
        (p) =>
          p.role === "student" &&
          p.is_approved &&
          p.account_status !== "rejected" &&
          p.account_status !== "suspended" &&
          (!scopedDeptId || p.department_id === scopedDeptId)
      );
  }, [isDeptAdmin, scopedDeptId, tick]);

  const activeStudent =
    students.find((s) => s.id === selectedStudentId) || students[0] || null;

  const certificates = useMemo<IssuedCertificate[]>(() => {
    void tick;
    if (isDeptAdmin && !scopedDeptId) return [];
    const all = bdEducationService.getCertificates();
    if (!scopedDeptId) return all;
    const dept = adminService
      .getDepartments()
      .find((d) => d.id === scopedDeptId);
    const allowedProfileIds = new Set(students.map((s) => s.id));
    const allowedStudentIds = new Set(
      students.map((s) => s.student_id).filter(Boolean) as string[]
    );
    return all.filter(
      (cert) =>
        (cert.student_profile_id &&
          allowedProfileIds.has(cert.student_profile_id)) ||
        (cert.student_id && allowedStudentIds.has(cert.student_id)) ||
        (dept?.name &&
          String(cert.metadata?.departmentName || "").toLowerCase() ===
            dept.name.toLowerCase())
    );
  }, [isDeptAdmin, scopedDeptId, students, tick]);

  const handleIssueCertificate = (e: React.FormEvent) => {
    e.preventDefault();
    if (!activeStudent) return;
    const issued = bdEducationService.issueCertificate({
      studentProfileId: activeStudent.id,
      studentId: activeStudent.student_id || "Pending ID",
      studentName: activeStudent.full_name,
      type: certType,
      remarks: remarks.trim(),
      issuedBy: currentUser?.full_name || "Principal / Registrar",
      markStudentTransferred: certType === "tc" && markTransferred,
      metadata: {
        fatherName: activeStudent.father_name || "",
        motherName: activeStudent.mother_name || "",
        departmentName: activeStudent.department_name || "",
        semesterName: activeStudent.semester_name || "",
        boardRoll: activeStudent.board_roll || "",
        boardRegNo: activeStudent.board_registration_no || "",
      },
    });
    setPreviewCert(issued);
    setTick((t) => t + 1);
    setToastMsg(`Issued official certificate ${issued.certificate_no}.`);
  };

  return (
    <div className="w-full space-y-6 pb-16">
      <Toast
        open={Boolean(toastMsg)}
        message={toastMsg ?? ""}
        tone="success"
        onClose={() => setToastMsg(null)}
      />

      <PageHeader
        title="Certificates & Board Exam Form Fill-Up"
        description="Issue official bilingual Transfer Certificates (TC), Testimonials, Bonafide Certificates, and track SSC/HSC Board Exam Form Fill-Up eligibility."
      />

      {/* Segmented Mode Switcher */}
      <Tabs
        value={activeTab}
        onChange={setActiveTab}
        layoutId="admin-certificates-mode-tabs"
        ariaLabel="Certificates and Board Exam sections"
        tabs={[
          { id: "certificates", label: "Official Certificates (TC / Testimonial)" },
          { id: "board_form", label: "SSC / HSC Board Form Fill-Up Tracker" },
        ]}
      />

      <AnimatePresence mode="wait" initial={false}>
        {activeTab === "certificates" ? (
          <motion.div
            key="tab-certificates"
            initial={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, y: 6 }}
            animate={{ opacity: 1, y: 0 }}
            exit={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, y: -4 }}
            transition={{ duration: prefersReducedMotion ? 0 : 0.16, ease: "easeOut" }}
            className="grid grid-cols-1 lg:grid-cols-12 gap-6"
          >
          {/* Issue Form */}
          <MotionSection className="lg:col-span-5">
            <form
              onSubmit={handleIssueCertificate}
              className="p-5 rounded-2xl bg-surface border border-line space-y-4"
            >
              <div className="text-sm font-semibold text-fg flex items-center gap-2">
                <FileBadge2 className="w-4 h-4 text-brand" />
                <span>Issue New Certificate</span>
              </div>

              <div>
                <label className="block text-xs font-medium text-fg-muted mb-1">
                  Select Student
                </label>
                <Select
                  value={activeStudent?.id || ""}
                  onChange={setSelectedStudentId}
                  options={students.map((s) => ({
                    value: s.id,
                    label: `${s.full_name} (${s.student_id || "Pending"})`,
                  }))}
                />
              </div>

              <div>
                <label className="block text-xs font-medium text-fg-muted mb-1">
                  Certificate Type
                </label>
                <Select
                  value={certType}
                  onChange={(v) => setCertType(v as CertificateType)}
                  options={CERT_OPTIONS.map((o) => ({
                    value: o.value,
                    label: o.label,
                  }))}
                />
              </div>

              <div>
                <label className="block text-xs font-medium text-fg-muted mb-1">
                  Official Remarks
                </label>
                <textarea
                  rows={3}
                  value={remarks}
                  onChange={(e) => setRemarks(e.target.value)}
                  className="w-full p-3 rounded-xl bg-surface-2 border border-line text-sm text-fg focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                />
              </div>

              <Collapse open={certType === "tc"} suppressStackMargin spacingClassName="pt-1">
                <div className="flex items-center justify-between gap-3 p-3 rounded-xl bg-surface-2 border border-line">
                  <div>
                    <div className="text-xs font-semibold text-fg">
                      Mark Student as Transferred
                    </div>
                    <div className="text-[11px] text-fg-muted">
                      Suspends active campus login after issuing TC.
                    </div>
                  </div>
                  <Switch
                    checked={markTransferred}
                    onChange={setMarkTransferred}
                    ariaLabel="Mark student transferred"
                  />
                </div>
              </Collapse>

              <Button
                type="submit"
                variant="primary"
                className="w-full h-11"
                disabled={!activeStudent}
              >
                <FileBadge2 className="w-4 h-4" />
                <span>Issue &amp; Preview Certificate</span>
              </Button>
            </form>
          </MotionSection>

          {/* Issued Ledger */}
          <div className="lg:col-span-7 rounded-2xl bg-surface border border-line p-5 space-y-4">
            <div className="flex items-center justify-between">
              <h2 className="text-sm font-semibold text-fg">
                Issued Certificates Registry
              </h2>
              <Badge variant="neutral">{certificates.length} Issued</Badge>
            </div>

            {certificates.length === 0 ? (
              <EmptyState
                icon={<Award className="w-6 h-6" />}
                title="No certificates issued yet"
                description="Generate a Transfer Certificate (TC), Testimonial, or Bonafide Certificate on the left."
              />
            ) : (
              <div className="divide-y divide-line">
                {certificates.map((cert) => (
                  <div
                    key={cert.id}
                    className="py-3 flex flex-wrap items-center justify-between gap-3 text-xs"
                  >
                    <div className="space-y-0.5">
                      <div className="flex items-center gap-2">
                        <span className="font-mono font-semibold text-brand">
                          {cert.certificate_no}
                        </span>
                        <Badge variant="neutral">{cert.type.toUpperCase()}</Badge>
                      </div>
                      <div className="font-semibold text-fg">
                        {cert.student_name}{" "}
                        <span className="font-mono text-fg-muted font-normal">
                          ({cert.student_id})
                        </span>
                      </div>
                      <div className="text-fg-muted">
                        Issued {cert.issue_date} by {cert.issued_by}
                      </div>
                    </div>
                    <Button
                      type="button"
                      variant="secondary"
                      size="sm"
                      onClick={() => setPreviewCert(cert)}
                    >
                      <Printer className="w-3.5 h-3.5" />
                      <span>Print</span>
                    </Button>
                  </div>
                ))}
              </div>
            )}
          </div>
        </motion.div>
      ) : (
        /* SSC / HSC Board Exam Form Fill-Up Tracker */
        <motion.div
          key="tab-board-form"
          initial={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, y: 6 }}
          animate={{ opacity: 1, y: 0 }}
          exit={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, y: -4 }}
          transition={{ duration: prefersReducedMotion ? 0 : 0.16, ease: "easeOut" }}
          className="rounded-2xl bg-surface border border-line overflow-hidden"
        >
          <div className="px-5 py-3.5 border-b border-line flex items-center justify-between">
            <div className="text-sm font-semibold text-fg flex items-center gap-2">
              <ShieldCheck className="w-4 h-4 text-brand" />
              <span>Board Exam Registration &amp; Form Fill-Up Eligibility</span>
            </div>
            <Badge variant="brand">{students.length} Students</Badge>
          </div>
          {students.length === 0 ? (
            <div className="p-8">
              <EmptyState
                icon={<ShieldCheck className="w-6 h-6" />}
                title="No students available"
                description="Approved students will appear here for Board Roll, Reg No., and Test Exam clearance tracking."
              />
            </div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-left border-collapse text-xs">
                <thead>
                  <tr className="bg-surface-2 border-b border-line text-fg-muted">
                    <th className="py-3 px-4">Student</th>
                    <th className="py-3 px-4">Class / Unit</th>
                    <th className="py-3 px-4">Board Roll</th>
                    <th className="py-3 px-4">Board Reg. No.</th>
                    <th className="py-3 px-4">Test Exam Cleared</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-line">
                  {students.map((st) => (
                    <tr key={st.id} className="hover:bg-surface-2/50">
                      <td className="py-3 px-4">
                        <div className="font-semibold text-fg">{st.full_name}</div>
                        <div className="font-mono text-fg-muted">{st.student_id}</div>
                      </td>
                      <td className="py-3 px-4 text-fg-muted">
                        {st.semester_name || "Active"} · {st.department_name || "School"}
                      </td>
                      <td className="py-3 px-4">
                        <input
                          key={`${st.id}-roll-${st.board_roll ?? ""}`}
                          type="text"
                          defaultValue={st.board_roll || ""}
                          placeholder="Enter Roll"
                          onBlur={(e) => {
                            bdEducationService.updateStudentBoardExamMeta(st.id, {
                              board_roll: e.target.value.trim() || null,
                            });
                            setToastMsg(`Saved board roll for ${st.full_name}.`);
                          }}
                          className="w-28 h-9 px-2.5 rounded-lg bg-surface-2 border border-line font-mono text-fg focus:border-brand focus:outline-none"
                        />
                      </td>
                      <td className="py-3 px-4">
                        <input
                          key={`${st.id}-reg-${st.board_registration_no ?? ""}`}
                          type="text"
                          defaultValue={st.board_registration_no || ""}
                          placeholder="Enter Reg No."
                          onBlur={(e) => {
                            bdEducationService.updateStudentBoardExamMeta(st.id, {
                              board_registration_no: e.target.value.trim() || null,
                            });
                            setToastMsg(`Saved registration no. for ${st.full_name}.`);
                          }}
                          className="w-36 h-9 px-2.5 rounded-lg bg-surface-2 border border-line font-mono text-fg focus:border-brand focus:outline-none"
                        />
                      </td>
                      <td className="py-3 px-4">
                        <button
                          type="button"
                          onClick={() => {
                            const next = !st.test_exam_eligible;
                            bdEducationService.updateStudentBoardExamMeta(st.id, {
                              test_exam_eligible: next,
                            });
                            setTick((t) => t + 1);
                            setToastMsg(
                              `${st.full_name} marked ${
                                next ? "Eligible for Board Form Fill-Up" : "Pending Clearance"
                              }.`
                            );
                          }}
                          className="cursor-pointer"
                        >
                          <Badge variant={st.test_exam_eligible ? "success" : "warning"}>
                            <CheckCircle2 className="w-3 h-3 mr-1 inline" />
                            {st.test_exam_eligible ? "Eligible" : "Pending Test"}
                          </Badge>
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </motion.div>
      )}
      </AnimatePresence>

      {/* Printable Bilingual Certificate Modal */}
      <Modal
        open={Boolean(previewCert)}
        onClose={() => setPreviewCert(null)}
        size="lg"
        title="Official Institutional Certificate"
        description={previewCert ? `Serial: ${previewCert.certificate_no}` : undefined}
      >
        {previewCert && (
          <div className="space-y-5">
            <div className="flex flex-wrap items-center justify-between gap-2 print:hidden">
              <BilingualToggle
                value={printLang}
                onChange={setPrintLang}
                layoutId="certificates-preview-lang"
              />
              <Button
                type="button"
                variant="primary"
                size="sm"
                onClick={() => window.print()}
              >
                <Printer className="w-4 h-4" />
                <span>{printLang === "bn" ? "প্রিন্ট / PDF" : "Print / Save PDF"}</span>
              </Button>
            </div>

            <div className="p-8 rounded-2xl bg-surface border-2 border-line space-y-6">
              <div className="text-center border-b border-line pb-4 space-y-1">
                <h2 className="text-xl font-semibold text-fg">{branding.name}</h2>
                <p className="text-xs text-fg-muted">{branding.tagline}</p>
                <div className="text-sm font-semibold text-brand uppercase tracking-wide pt-2">
                  {printLang === "bn"
                    ? CERT_OPTIONS.find((o) => o.value === previewCert.type)?.labelBn
                    : CERT_OPTIONS.find((o) => o.value === previewCert.type)?.label}
                </div>
              </div>

              <div className="flex items-center justify-between text-xs text-fg-muted">
                <span>
                  {printLang === "bn" ? "ক্রমিক নং:" : "Serial No.:"}{" "}
                  <strong className="font-mono text-fg">
                    {previewCert.certificate_no}
                  </strong>
                </span>
                <span>
                  {printLang === "bn" ? "তারিখ:" : "Issue Date:"}{" "}
                  <strong className="text-fg tabular-nums">
                    {previewCert.issue_date}
                  </strong>
                </span>
              </div>

              <p className="text-sm leading-relaxed text-fg">
                {printLang === "bn" ? (
                  <>
                    এই মর্মে প্রত্যয়ন করা যাচ্ছে যে,{" "}
                    <strong>{previewCert.student_name}</strong> (আইডি/রোল:{" "}
                    <span className="font-mono">{previewCert.student_id}</span>),{" "}
                    {String(previewCert.metadata?.semesterName || "অধ্যয়নরত শ্রেণি")} (
                    {String(previewCert.metadata?.departmentName || branding.name)}), অত্র
                    প্রতিষ্ঠানের একজন নিয়মিত শিক্ষার্থী। {previewCert.remarks || ""}
                  </>
                ) : (
                  <>
                    This is to certify that{" "}
                    <strong>{previewCert.student_name}</strong> (ID / Roll:{" "}
                    <span className="font-mono">{previewCert.student_id}</span>), enrolled
                    in {String(previewCert.metadata?.semesterName || "Active Term")} under{" "}
                    {String(previewCert.metadata?.departmentName || branding.name)}, has
                    maintained good academic standing at {branding.name}.{" "}
                    {previewCert.remarks || ""}
                  </>
                )}
              </p>

              <div className="grid grid-cols-2 gap-8 pt-10 text-center text-xs text-fg-muted">
                <div className="border-t border-line pt-2">
                  {printLang === "bn" ? "অফিস সিল ও তারিখ" : "Official Seal & Date"}
                </div>
                <div className="border-t border-line pt-2">
                  {printLang === "bn"
                    ? "প্রধান শিক্ষক / অধ্যক্ষ / রেজিস্ট্রার"
                    : "Headmaster / Principal / Registrar"}
                </div>
              </div>
            </div>
          </div>
        )}
      </Modal>
    </div>
  );
}
