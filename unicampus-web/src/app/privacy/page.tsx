import type { Metadata } from "next";
import { LegalDocumentLayout } from "@/components/legal/LegalDocumentLayout";

export const metadata: Metadata = {
  title: "Privacy Policy | UniCampus",
  description:
    "How UniCampus collects, verifies, and protects student, faculty, and institutional records.",
};

export default function PrivacyPolicyPage() {
  return (
    <LegalDocumentLayout
      activeDoc="privacy"
      title="Privacy Policy"
      subtitle="How UniCampus collects, verifies, and protects student, faculty, guardian, and institutional records."
      lastUpdated="December 19, 2026"
      sections={[
        {
          title: "Information We Collect",
          body: "We collect only the information required to verify your identity, manage academic enrollment, and provide campus ERP services.",
          bullets: [
            "Google Sign-In Data: Your name, email address, and profile avatar when you authenticate with Google OAuth.",
            "Identity & Guardian Records: Date of birth, gender, blood group, NID or Birth Certificate number and scan, and parent/guardian contact and NID details for student safety.",
            "Academic & Employment Credentials: Prior board exam records (JSC/SSC/HSC), registration cards, transcripts, degree certificates, and faculty CVs.",
            "Admission Payment Proofs: Transaction IDs (TrxID) and payment slip uploads submitted for fee verification.",
          ],
        },
        {
          title: "How We Use Your Information",
          body: "Your data is used strictly for institutional administration and academic operations within UniCampus.",
          bullets: [
            "Verifying student and faculty applications before granting portal access.",
            "Generating official Academic IDs, class routines, attendance records, gradebooks, and fee invoices.",
            "Sending essential account status updates, verification OTPs, and academic notices.",
          ],
        },
        {
          title: "Google User Data Policy",
          body: "UniCampus uses Google OAuth solely to authenticate your account and pre-fill your basic registration profile (name, email, avatar). We never sell, rent, or share Google user data with third-party advertisers or data brokers.",
        },
        {
          title: "Document Storage & Security",
          body: "Uploaded identity scans, transcripts, and payment slips are stored in private, access-controlled Supabase Storage buckets protected by Row Level Security (RLS). Only authorized Department or Central Administrators can review submitted verification documents.",
        },
        {
          title: "Data Retention & Deletion",
          body: "We retain your institutional records for as long as your account is active or as required by academic regulations. You may request account deletion or correction of inaccurate records by contacting your institution administrator or our support email.",
        },
        {
          title: "Contact",
          body: "For privacy questions or data deletion requests, contact us at abubakkarsakib360@gmail.com.",
        },
      ]}
    />
  );
}
