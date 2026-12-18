import type { Metadata } from "next";
import { LegalDocumentLayout } from "@/components/legal/LegalDocumentLayout";

export const metadata: Metadata = {
  title: "Terms of Service | UniCampus",
  description:
    "Terms governing student, faculty, and administrator access to the UniCampus Academic ERP.",
};

export default function TermsOfServicePage() {
  return (
    <LegalDocumentLayout
      activeDoc="terms"
      title="Terms of Service"
      subtitle="Terms governing student, faculty, and administrator access to the UniCampus Academic ERP."
      lastUpdated="December 19, 2026"
      sections={[
        {
          title: "Acceptance of Terms",
          body: "By accessing or registering on UniCampus, you agree to comply with these Terms of Service and your institution's academic and administrative policies.",
        },
        {
          title: "Account Registration & Admin Verification",
          body: "All new Student and Faculty registrations are subject to administrative review before portal access is activated.",
          bullets: [
            "You must provide accurate, authentic personal, guardian, and academic credentials.",
            "Submitting forged documents, false TrxIDs, or inaccurate identity numbers may result in immediate rejection or account suspension.",
            "If an application is declined, you may view the administrator's note, correct your details, and re-apply.",
          ],
        },
        {
          title: "Acceptable Use & Role Boundaries",
          body: "You may only access features and data authorized for your assigned role (Student, Teacher/Faculty, or Administrator). Attempting to bypass access controls, impersonate another user, or tamper with grades, attendance, or payment records is strictly prohibited.",
        },
        {
          title: "Tuition & Admission Payments",
          body: "Admission and semester fee records submitted through UniCampus are verified by institutional finance and administrative staff. Official receipts are issued only after verification.",
        },
        {
          title: "Service Availability & Changes",
          body: "We strive to keep UniCampus available and reliable, though scheduled maintenance or institutional updates may occasionally cause brief interruptions. We may update these terms as institutional requirements evolve.",
        },
        {
          title: "Contact",
          body: "Questions regarding these Terms of Service can be directed to abubakkarsakib360@gmail.com.",
        },
      ]}
    />
  );
}
