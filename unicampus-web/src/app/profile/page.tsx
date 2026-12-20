"use client";

import { useState, useEffect, useMemo, useCallback } from "react";
import Link from "next/link";
import { 
  User, 
  Mail, 
  GraduationCap, 
  Award, 
  BookOpen,
  ArrowRight,
  Edit3,
  Camera,
  Copy,
  Check,
  Globe,
  Code,
  CreditCard,
  FileCheck2,
  Plus,
  Pencil,
  Trash2,
} from "lucide-react";

function GithubIcon({ className = "w-3.5 h-3.5" }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" fill="currentColor" className={className} aria-hidden="true">
      <path fillRule="evenodd" clipRule="evenodd" d="M12 2C6.477 2 2 6.484 2 12.017c0 4.425 2.865 8.18 6.839 9.504.5.092.682-.217.682-.483 0-.237-.008-.868-.013-1.703-2.782.605-3.369-1.343-3.369-1.343-.454-1.158-1.11-1.466-1.11-1.466-.908-.62.069-.608.069-.608 1.003.07 1.53 1.032 1.53 1.032.892 1.53 2.341 1.088 2.91.832.092-.647.35-1.088.636-1.338-2.22-.253-4.555-1.113-4.555-4.951 0-1.093.39-1.988 1.029-2.688-.103-.253-.446-1.272.098-2.65 0 0 .84-.27 2.75 1.026A9.564 9.564 0 0112 6.844c.85.004 1.705.115 2.504.337 1.909-1.296 2.747-1.027 2.747-1.027.546 1.379.202 2.398.1 2.651.64.7 1.028 1.595 1.028 2.688 0 3.848-2.339 4.695-4.566 4.943.359.309.678.92.678 1.855 0 1.338-.012 2.419-.012 2.747 0 .268.18.58.688.482A10.019 10.019 0 0022 12.017C22 6.484 17.522 2 12 2z" />
    </svg>
  );
}

function LinkedinIcon({ className = "w-3.5 h-3.5" }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" fill="currentColor" className={className} aria-hidden="true">
      <path d="M19 3a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h14m-.5 15.5v-5.3a3.26 3.26 0 0 0-3.26-3.26c-.85 0-1.84.52-2.28 1.3v-1.11h-2.79v8.37h2.79v-4.93c0-.77.62-1.4 1.39-1.4a1.4 1.4 0 0 1 1.4 1.4v4.93h2.75M6.46 8.76a1.47 1.47 0 1 0 0-2.94 1.47 1.47 0 0 0 0 2.94M7.86 18.5v-8.37H5.07v8.37h2.79z" />
    </svg>
  );
}
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useInstitutionBranding } from "@/hooks/useInstitutionBranding";
import ProfileAvatar from "@/components/common/ProfileAvatar";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import { Modal } from "@/components/ui/Modal";
import { Select } from "@/components/ui/Select";
import { Toast, type ToastTone } from "@/components/ui/Toast";
import { AcademicIdCard } from "@/components/common/AcademicIdCard";
import { ExamAdmitCardModal } from "@/components/common/ExamAdmitCardModal";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";
import { resolveFacultyIdentity, resolveStudentIdentity } from "@/lib/activeIdentity";
import { resolveProgramTerminology } from "@/lib/programTerminology";
import { resolveSafeCredits } from "@/components/progress/progressHelpers";
import { matchesSemesterLoose } from "@/components/advising/advisingData";
import { resolveReligionSubjectTitle } from "@/lib/gradingEngine";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  readAdminSettings,
} from "@/lib/adminSettings";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import {
  advisingService,
  calculateSubmissionCredits,
} from "@/lib/services/advisingService";
import { getSupabaseClient, resolveStorageAccessUrl } from "@/lib/supabase/client";
import { supabaseSyncBridge, type SyncStudentAffiliation } from "@/lib/supabase/syncBridge";
import { 
  StudentEditProfileModal, 
  type StudentProfileData 
} from "@/components/profile/StudentEditProfileModal";

const STORAGE_KEY_PREFIX = "unicampus:student-profile";

const DEMO_AFFILIATIONS: SyncStudentAffiliation[] = [];

const DEFAULT_PROFILE_DATA: StudentProfileData = {
  fullName: "",
  avatarUrl: null,
  bio: "",
  phone: "",
  emergencyPhone: "",
  presentAddress: "",
  bloodGroup: "",
  githubUrl: "",
  linkedinUrl: "",
  websiteUrl: "",
  skills: [],
};

function extractStudentSocialLinks(raw?: Record<string, unknown> | null): {
  githubUrl: string;
  linkedinUrl: string;
  websiteUrl: string;
  skills: string[];
} {
  if (!raw || typeof raw !== "object") {
    return { githubUrl: "", linkedinUrl: "", websiteUrl: "", skills: [] };
  }
  return {
    githubUrl: typeof raw.githubUrl === "string" ? raw.githubUrl : "",
    linkedinUrl: typeof raw.linkedinUrl === "string" ? raw.linkedinUrl : "",
    websiteUrl: typeof raw.websiteUrl === "string" ? raw.websiteUrl : "",
    skills: Array.isArray(raw.skills)
      ? raw.skills.filter((s): s is string => typeof s === "string" && s.trim().length > 0)
      : [],
  };
}

export default function ProfilePage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const branding = useInstitutionBranding();
  const isTeacher = currentUser?.role === "teacher";
  const isAdmin = currentUser?.role === "admin";
  const [syncTick, setSyncTick] = useState(0);
  const isLive = !isDemoMode && supabaseSyncBridge.isLive();
  const [maintenanceLocked, setMaintenanceLocked] = useState(
    () => readAdminSettings().maintenanceMode && currentUser?.role !== "admin"
  );
  const [affiliations, setAffiliations] = useState<SyncStudentAffiliation[]>(() =>
    isDemoMode ? DEMO_AFFILIATIONS : []
  );
  const [affModalOpen, setAffModalOpen] = useState(false);
  const [editingAffiliation, setEditingAffiliation] = useState<SyncStudentAffiliation | null>(null);
  const [affOrgName, setAffOrgName] = useState("");
  const [affRoleTitle, setAffRoleTitle] = useState("");
  const [affCategory, setAffCategory] =
    useState<SyncStudentAffiliation["category"]>("club");
  const [affStartDate, setAffStartDate] = useState("");
  const [affStatus, setAffStatus] =
    useState<SyncStudentAffiliation["status"]>("active");
  const [affSaving, setAffSaving] = useState(false);
  const [deletingAff, setDeletingAff] = useState<SyncStudentAffiliation | null>(null);
  const [affDeleting, setAffDeleting] = useState(false);

  useEffect(() => {
    const bump = () => setSyncTick((v) => v + 1);
    const syncMaintenance = () => {
      setMaintenanceLocked(
        readAdminSettings().maintenanceMode && currentUser?.role !== "admin"
      );
    };
    syncMaintenance();
    void Promise.all([
      adminService.hydrateFromSupabase(),
      advisingService.hydrateFromSupabase(),
    ]).then(() => bump());

    window.addEventListener("unicampus:departments-updated", bump);
    window.addEventListener("unicampus:advising-updated", bump);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncMaintenance);
    window.addEventListener("storage", syncMaintenance);
    return () => {
      window.removeEventListener("unicampus:departments-updated", bump);
      window.removeEventListener("unicampus:advising-updated", bump);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncMaintenance);
      window.removeEventListener("storage", syncMaintenance);
    };
  }, [currentUser?.role]);

  const demoAffKey = useMemo(
    () => `unicampus:demo-affiliations:${currentUser?.id || "default"}`,
    [currentUser?.id]
  );

  const currentUserProfileId = currentUser?.id;

  const loadAffiliations = useCallback(async () => {
    if (isLive && currentUserProfileId) {
      const rows = await supabaseSyncBridge.fetchStudentAffiliations(currentUserProfileId);
      setAffiliations(rows);
      return;
    }
    if (isDemoMode) {
      try {
        const raw = localStorage.getItem(demoAffKey);
        if (raw) {
          const parsed = JSON.parse(raw);
          if (Array.isArray(parsed)) {
            setAffiliations(parsed as SyncStudentAffiliation[]);
            return;
          }
        }
      } catch {
        // ignore storage errors
      }
      setAffiliations(DEMO_AFFILIATIONS);
    }
  }, [currentUserProfileId, demoAffKey, isDemoMode, isLive]);

  useEffect(() => {
    queueMicrotask(() => {
      void loadAffiliations();
    });
    if (!isLive || !currentUserProfileId) return;
    const client = getSupabaseClient();
    if (!client) return;

    const channel = client
      .channel(`unicampus-student-affiliations-${currentUserProfileId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "student_affiliations",
          filter: `student_profile_id=eq.${currentUserProfileId}`,
        },
        () => {
          void loadAffiliations();
        }
      )
      .subscribe();

    return () => {
      void client.removeChannel(channel);
    };
  }, [currentUserProfileId, isLive, loadAffiliations]);

  const openAddAffiliationModal = () => {
    if (maintenanceLocked) {
      setToast({
        open: true,
        tone: "warning",
        message: "Maintenance mode is active. Profile updates are temporarily paused.",
      });
      return;
    }
    setEditingAffiliation(null);
    setAffOrgName("");
    setAffRoleTitle("");
    setAffCategory("club");
    setAffStartDate("");
    setAffStatus("active");
    setAffModalOpen(true);
  };

  const openEditAffiliationModal = (aff: SyncStudentAffiliation) => {
    if (maintenanceLocked) {
      setToast({
        open: true,
        tone: "warning",
        message: "Maintenance mode is active. Profile updates are temporarily paused.",
      });
      return;
    }
    setEditingAffiliation(aff);
    setAffOrgName(aff.organizationName);
    setAffRoleTitle(aff.roleTitle);
    setAffCategory(aff.category);
    setAffStartDate(aff.startDate || "");
    setAffStatus(aff.status);
    setAffModalOpen(true);
  };

  const handleSaveAffiliation = async (e: React.FormEvent) => {
    e.preventDefault();
    if (maintenanceLocked) return;
    const cleanOrg = affOrgName.trim();
    const cleanRole = affRoleTitle.trim();
    if (!cleanOrg || !cleanRole) return;

    setAffSaving(true);
    try {
      if (isLive && currentUser?.id) {
        const saved = await supabaseSyncBridge.upsertStudentAffiliation({
          id: editingAffiliation?.id,
          studentProfileId: currentUser.id,
          organizationName: cleanOrg,
          roleTitle: cleanRole,
          category: affCategory,
          startDate: affStartDate.trim() || null,
          status: affStatus,
        });
        if (!saved) {
          setToast({
            open: true,
            tone: "danger",
            message: "Unable to save campus affiliation.",
          });
          return;
        }
        setAffiliations((prev) =>
          editingAffiliation
            ? prev.map((item) => (item.id === saved.id ? saved : item))
            : [saved, ...prev]
        );
      } else {
        const nowIso = new Date().toISOString();
        const saved: SyncStudentAffiliation = {
          id: editingAffiliation?.id || `demo-aff-${Date.now()}`,
          studentProfileId: currentUser?.id || "demo-student",
          organizationName: cleanOrg,
          roleTitle: cleanRole,
          category: affCategory,
          startDate: affStartDate.trim() || null,
          status: affStatus,
          createdAt: editingAffiliation?.createdAt || nowIso,
          updatedAt: nowIso,
        };
        setAffiliations((prev) => {
          const next = editingAffiliation
            ? prev.map((item) => (item.id === saved.id ? saved : item))
            : [saved, ...prev];
          try {
            localStorage.setItem(demoAffKey, JSON.stringify(next));
          } catch {
            // ignore
          }
          return next;
        });
      }
      setAffModalOpen(false);
      setToast({
        open: true,
        tone: "success",
        message: editingAffiliation
          ? "Campus affiliation updated."
          : "Campus affiliation added.",
      });
    } finally {
      setAffSaving(false);
    }
  };

  const handleConfirmDeleteAffiliation = async () => {
    if (!deletingAff || maintenanceLocked) return;
    setAffDeleting(true);
    try {
      if (isLive && currentUser?.id) {
        const ok = await supabaseSyncBridge.deleteStudentAffiliation(
          deletingAff.id,
          currentUser.id
        );
        if (!ok) {
          setToast({
            open: true,
            tone: "danger",
            message: "Unable to delete campus affiliation.",
          });
          return;
        }
        setAffiliations((prev) => prev.filter((item) => item.id !== deletingAff.id));
      } else {
        setAffiliations((prev) => {
          const next = prev.filter((item) => item.id !== deletingAff.id);
          try {
            localStorage.setItem(demoAffKey, JSON.stringify(next));
          } catch {
            // ignore
          }
          return next;
        });
      }
      setDeletingAff(null);
      setToast({ open: true, tone: "success", message: "Campus affiliation removed." });
    } finally {
      setAffDeleting(false);
    }
  };

  const departments = useMemo(() => {
    void syncTick;
    return adminService.getDepartments();
  }, [syncTick]);
  const programs = useMemo(() => {
    void syncTick;
    return adminService.getPrograms();
  }, [syncTick]);
  const allSubjects = useMemo(() => {
    void syncTick;
    return adminService.getSubjects();
  }, [syncTick]);
  const studentIdentity = useMemo(
    () =>
      resolveStudentIdentity(
        currentUser,
        isDemoMode,
        departments,
        programs,
        allSubjects
      ),
    [allSubjects, currentUser, departments, isDemoMode, programs]
  );
  const facultyIdentity = useMemo(
    () =>
      resolveFacultyIdentity(
        currentUser,
        isDemoMode,
        departments,
        allSubjects,
        programs
      ),
    [allSubjects, currentUser, departments, isDemoMode, programs]
  );
  const studentTerminology = useMemo(() => {
    const prog =
      programs.find(
        (p) =>
          p.id === studentIdentity.programId ||
          p.slug === studentIdentity.programSlug
      ) ?? adminService.getProgramByIdOrSlug(studentIdentity.programId || studentIdentity.programSlug);
    return resolveProgramTerminology(prog);
  }, [programs, studentIdentity.programId, studentIdentity.programSlug]);
  const studentEnrolledSubjects = useMemo(() => {
    void syncTick;
    if (isTeacher || currentUser?.role === "admin") return [];
    const deptSubjects = allSubjects.filter((s) => {
      if (studentIdentity.departmentId && s.department_id === studentIdentity.departmentId) {
        return true;
      }
      const d = departments.find((dept) => dept.id === s.department_id);
      return Boolean(
        studentIdentity.departmentCode &&
          d &&
          d.code.toLowerCase() === studentIdentity.departmentCode.toLowerCase()
      );
    });
    const deptSemesters = adminService.getSemesters(studentIdentity.departmentId || undefined);
    const semMap = new Map(deptSemesters.map((s) => [s.id, s.name]));
    const termMatched =
      currentUser?.semester_id || studentIdentity.semester
        ? deptSubjects.filter((s) =>
            matchesSemesterLoose(
              s.semester_id,
              semMap.get(s.semester_id),
              currentUser?.semester_id ?? undefined,
              studentIdentity.semester
            )
          )
        : [];
    const scoped = termMatched.length > 0 ? termMatched : deptSubjects;

    const sub = advisingService.getStudentSubmission(studentIdentity.studentId);
    if (
      studentIdentity.effectiveAdvisingState.effectiveMode !== "closed" &&
      sub &&
      sub.status === "approved" &&
      sub.items.length > 0
    ) {
      const approvedCodes = new Set(
        sub.items.map((item) => item.courseCode.trim().toUpperCase())
      );
      const fromApproved = deptSubjects.filter((s) =>
        approvedCodes.has(s.code.trim().toUpperCase())
      );
      if (fromApproved.length > 0) return fromApproved;
    }
    return scoped;
  }, [
    allSubjects,
    currentUser?.role,
    currentUser?.semester_id,
    departments,
    isTeacher,
    studentIdentity.departmentCode,
    studentIdentity.departmentId,
    studentIdentity.effectiveAdvisingState.effectiveMode,
    studentIdentity.semester,
    studentIdentity.studentId,
    syncTick,
  ]);

  const enrolledCredits = useMemo(() => {
    void syncTick;
    const sub = advisingService.getStudentSubmission(studentIdentity.studentId);
    if (sub && sub.status === "approved" && sub.items.length > 0) {
      return calculateSubmissionCredits(sub.items);
    }
    const deptSubjects = adminService.getSubjects(studentIdentity.departmentId || undefined);
    const deptSemesters = adminService.getSemesters(studentIdentity.departmentId || undefined);
    const targetSem = studentIdentity.semester
      ? deptSemesters.find(
          (sem) => sem.name.toLowerCase() === studentIdentity.semester.toLowerCase()
        )
      : undefined;
    const scopedSubjects = targetSem
      ? deptSubjects.filter((s) => s.semester_id === targetSem.id)
      : deptSubjects;
    if (scopedSubjects.length > 0) {
      const defaultCr = studentIdentity.gradingScale === "gpa_5" ? 0 : 3;
      return scopedSubjects.reduce(
        (sum, s) => sum + resolveSafeCredits(s.credit, undefined, defaultCr),
        0
      );
    }
    return null;
  }, [
    studentIdentity.departmentId,
    studentIdentity.gradingScale,
    studentIdentity.semester,
    studentIdentity.studentId,
    syncTick,
  ]);

  const seededProfileData = useMemo<StudentProfileData>(() => {
    const social = extractStudentSocialLinks(currentUser?.social_links);
    return {
      ...DEFAULT_PROFILE_DATA,
      fullName: currentUser?.full_name || studentIdentity.name,
      avatarUrl: currentUser?.avatar_url || null,
      bio: currentUser?.bio || "",
      phone: currentUser?.phone || "",
      emergencyPhone:
        currentUser?.emergency_phone || currentUser?.father_phone || "",
      presentAddress: currentUser?.present_address || "",
      bloodGroup: currentUser?.blood_group || "",
      githubUrl: social.githubUrl,
      linkedinUrl: social.linkedinUrl,
      websiteUrl: social.websiteUrl,
      skills: social.skills,
    };
  }, [currentUser, studentIdentity.name]);

  const [profileData, setProfileData] = useState<StudentProfileData>(seededProfileData);
  const [resolvedAvatarUrl, setResolvedAvatarUrl] = useState<string | null>(null);
  const [editOpen, setEditOpen] = useState(false);
  const [idCardOpen, setIdCardOpen] = useState(false);
  const [admitCardOpen, setAdmitCardOpen] = useState(false);

  // Support deep-links such as /profile?open=id-card
  useEffect(() => {
    if (typeof window === "undefined") return;
    const openParam = new URLSearchParams(window.location.search).get("open");
    if (openParam === "id-card") {
      queueMicrotask(() => setIdCardOpen(true));
    } else if (openParam === "admit-card") {
      queueMicrotask(() => setAdmitCardOpen(true));
    }
  }, []);
  const [copiedKey, setCopiedKey] = useState<string | null>(null);
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone: ToastTone;
  }>({
    open: false,
    message: "",
    tone: "success",
  });

  const storageKey = useMemo(
    () => `${STORAGE_KEY_PREFIX}:${currentUser?.id || "default"}`,
    [currentUser?.id]
  );

  // Hydrate student profile from currentUser baseline + localStorage overrides
  useEffect(() => {
    let parsed: Partial<StudentProfileData> | null = null;
    try {
      const stored =
        localStorage.getItem(storageKey) ||
        (isDemoMode ? localStorage.getItem(STORAGE_KEY_PREFIX) : null);
      if (stored) {
        parsed = JSON.parse(stored) as Partial<StudentProfileData>;
      }
    } catch {
      // Fallback to seeded data
    }
    queueMicrotask(() => {
      setProfileData(parsed ? { ...seededProfileData, ...parsed } : seededProfileData);
    });
  }, [storageKey, isDemoMode, seededProfileData]);

  useEffect(() => {
    let cancelled = false;
    const rawUrl = profileData.avatarUrl;
    if (!rawUrl) {
      queueMicrotask(() => {
        if (!cancelled) setResolvedAvatarUrl(null);
      });
      return;
    }
    if (rawUrl.startsWith("data:") || rawUrl.startsWith("blob:")) {
      queueMicrotask(() => {
        if (!cancelled) setResolvedAvatarUrl(rawUrl);
      });
      return;
    }
    void resolveStorageAccessUrl(rawUrl).then((url) => {
      if (!cancelled) setResolvedAvatarUrl(url || rawUrl);
    });
    return () => {
      cancelled = true;
    };
  }, [profileData.avatarUrl]);

  const handleCopy = (key: string, value: string) => {
    if (typeof navigator !== "undefined" && navigator.clipboard) {
      navigator.clipboard.writeText(value).catch(() => {});
    }
    setCopiedKey(key);
    setTimeout(() => {
      setCopiedKey((prev) => (prev === key ? null : prev));
    }, 1800);
  };

  const openEditProfileModal = () => {
    if (maintenanceLocked) {
      setToast({
        open: true,
        tone: "warning",
        message: "Maintenance mode is active. Profile editing is temporarily locked.",
      });
      return;
    }
    setEditOpen(true);
  };

  const handleSaveProfile = async (
    updated: StudentProfileData,
    avatarFile?: File | null
  ) => {
    if (maintenanceLocked) {
      setEditOpen(false);
      setToast({
        open: true,
        tone: "warning",
        message: "Maintenance mode is active. Profile changes cannot be saved.",
      });
      return;
    }
    let finalAvatarUrl = updated.avatarUrl;
    if (avatarFile && currentUser?.id && supabaseSyncBridge.isLive()) {
      const uploadedUrl = await supabaseSyncBridge.uploadAvatarFile(
        avatarFile,
        currentUser.id
      );
      if (uploadedUrl) {
        finalAvatarUrl = uploadedUrl;
      }
    }

    const finalProfile: StudentProfileData = {
      ...updated,
      avatarUrl: finalAvatarUrl,
    };

    setProfileData(finalProfile);
    try {
      localStorage.setItem(storageKey, JSON.stringify(finalProfile));
      window.dispatchEvent(
        new CustomEvent("unicampus:profile-updated", { detail: finalProfile })
      );
    } catch {
      // Storage unavailable fallback
    }

    if (currentUser?.id && supabaseSyncBridge.isLive()) {
      await supabaseSyncBridge.updateExtendedProfile(currentUser.id, {
        phone: finalProfile.phone || null,
        emergency_phone: finalProfile.emergencyPhone || null,
        avatar_url:
          finalProfile.avatarUrl && !finalProfile.avatarUrl.startsWith("data:")
            ? finalProfile.avatarUrl
            : null,
        bio: finalProfile.bio || null,
        present_address: finalProfile.presentAddress || null,
        blood_group: finalProfile.bloodGroup || null,
        social_links: {
          githubUrl: finalProfile.githubUrl,
          linkedinUrl: finalProfile.linkedinUrl,
          websiteUrl: finalProfile.websiteUrl,
          skills: finalProfile.skills,
        },
      });
    }

    setToast({
      open: true,
      tone: "success",
      message: supabaseSyncBridge.isLive()
        ? "Student profile synced to Supabase successfully."
        : "Student profile updated successfully.",
    });
  };

  const displayName = isTeacher
    ? facultyIdentity.name
    : studentIdentity.name;
  const studentId = studentIdentity.studentId;
  const facultyCode = facultyIdentity.facultyCode;
  const email = isTeacher ? facultyIdentity.email : studentIdentity.email;
  const departmentName = isTeacher
    ? facultyIdentity.departmentName
    : studentIdentity.departmentName;
  const departmentCode = isTeacher
    ? facultyIdentity.departmentCode
    : studentIdentity.departmentCode;
  const programName =
    currentUser?.program_name ||
    studentIdentity.programName ||
    departmentName;
  const academicYearLabel = studentIdentity.batch;
  const semesterLabel = studentIdentity.semester;
  const phone = isTeacher
    ? facultyIdentity.phone
    : profileData.phone || studentIdentity.phone;
  const emergencyPhone =
    profileData.emergencyPhone || studentIdentity.emergencyPhone;
  const bloodGroup =
    currentUser?.blood_group ||
    profileData.bloodGroup ||
    "";
  const gender = currentUser?.gender || "";
  const nationality = currentUser?.nationality || "";
  const enrollmentStatus = useMemo(() => {
    if (currentUser?.account_status === "suspended") {
      return { label: "Account Suspended", toneClass: "text-danger" };
    }
    if (currentUser?.account_status === "rejected") {
      return { label: "Registration Rejected", toneClass: "text-danger" };
    }
    if (currentUser?.account_status === "pending") {
      return { label: "Pending Approval", toneClass: "text-warning" };
    }
    if (currentUser?.academic_hold && currentUser?.financial_hold) {
      return { label: "Academic & Financial Hold", toneClass: "text-danger" };
    }
    if (currentUser?.academic_hold) {
      return { label: "Academic Hold", toneClass: "text-warning" };
    }
    if (currentUser?.financial_hold) {
      return { label: "Financial Hold", toneClass: "text-warning" };
    }
    return { label: "Regular / Good Standing", toneClass: "text-success" };
  }, [
    currentUser?.academic_hold,
    currentUser?.account_status,
    currentUser?.financial_hold,
  ]);
  const displayAvatarSrc =
    !isTeacher && !isAdmin ? resolvedAvatarUrl || profileData.avatarUrl : null;
  const religion = currentUser?.religion || null;
  const dateOfBirth = currentUser?.date_of_birth || null;
  const idDocumentType = currentUser?.id_document_type || "NID";
  const nidOrBirthCert = currentUser?.nid_or_birth_cert || null;
  const fatherName = currentUser?.father_name || null;
  const fatherPhone = currentUser?.father_phone || null;
  const motherName = currentUser?.mother_name || null;
  const motherPhone = currentUser?.mother_phone || null;
  const presentAddress =
    currentUser?.present_address || profileData.presentAddress;
  const permanentAddress = currentUser?.permanent_address || null;
  const boardExams = currentUser?.board_exams || [];
  const undergradDossier = currentUser?.undergrad_dossier || null;
  const verificationDocs = currentUser?.verification_documents || null;
  const admissionPayment = currentUser?.admission_payment || null;
  const hasUndergradDossier = Boolean(
    undergradDossier?.degree || undergradDossier?.university
  );
  const hasPreviousSchool = Boolean(
    verificationDocs?.previous_school || verificationDocs?.previous_class
  );

  return (
    <div className="w-full space-y-6 pb-12">
      {/* 1. Profile Header Hero */}
      <section className="rounded-2xl bg-surface border border-line p-6 md:p-8 transition-colors">
        <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-6">
          <div className="flex items-center gap-4 sm:gap-5 min-w-0">
            <div className="relative group shrink-0">
              <ProfileAvatar
                alt={displayName}
                src={displayAvatarSrc}
                size="lg"
                className="w-20 h-20 md:w-24 md:h-24 rounded-2xl ring-4 ring-line shadow-sm overflow-hidden"
              />
              {!isTeacher && !isAdmin && (
                <button
                  type="button"
                  disabled={maintenanceLocked}
                  onClick={openEditProfileModal}
                  aria-label="Change profile photo"
                  className="absolute inset-0 rounded-2xl bg-black/40 text-white opacity-0 group-hover:opacity-100 disabled:cursor-not-allowed flex flex-col items-center justify-center transition-opacity cursor-pointer"
                >
                  <Camera className="w-5 h-5 mb-0.5" />
                  <span className="text-xs font-medium">Edit</span>
                </button>
              )}
            </div>

            <div className="space-y-1.5 min-w-0">
              <div className="flex items-center gap-3 flex-wrap">
                <h1 className="text-xl md:text-2xl font-semibold tracking-tight text-fg">
                  {displayName}
                </h1>
                <Badge variant="brand">
                  {isTeacher
                    ? "Active Faculty"
                    : isAdmin
                    ? "Administrator"
                    : "Active Student"}
                </Badge>
              </div>

              <p className="text-xs md:text-sm text-fg-muted font-medium">
                {isTeacher
                  ? `${facultyIdentity.designation} · ${departmentName}`
                  : isAdmin
                  ? `${departmentName} Administration`
                  : programName}
              </p>

              <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-fg-muted font-sans pt-0.5">
                {isTeacher ? (
                  <>
                    <span>
                      Code: <span className="font-mono">{facultyCode}</span>
                    </span>
                    <span>·</span>
                    <span>{facultyIdentity.office}</span>
                    <span>·</span>
                    <span>{ACTIVE_TERM}</span>
                  </>
                ) : isAdmin ? (
                  <>
                    <span>
                      {currentUser?.admin_role === "dept_admin" ? "Department Admin" : "Admin"}
                    </span>
                    <span>·</span>
                    <span>{ACTIVE_TERM}</span>
                  </>
                ) : (
                  <>
                    <span>
                      ID: <span className="font-mono">{studentId}</span>
                    </span>
                    <span>·</span>
                    <span>{academicYearLabel}</span>
                    <span>·</span>
                    <span>{semesterLabel}</span>
                  </>
                )}
              </div>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2.5 shrink-0 w-full sm:w-auto">
            {!isAdmin && (
              <Button
                variant="secondary"
                size="md"
                onClick={() => setIdCardOpen(true)}
                className="w-full sm:w-auto"
              >
                <CreditCard className="w-4 h-4 text-brand" />
                <span>Academic ID Card</span>
              </Button>
            )}
            {!isTeacher && !isAdmin && (
              <Button
                variant="secondary"
                size="md"
                onClick={() => setAdmitCardOpen(true)}
                className="w-full sm:w-auto"
              >
                <FileCheck2 className="w-4 h-4 text-success" />
                <span>Exam Admit Card</span>
              </Button>
            )}
            {!isTeacher && !isAdmin && (
              <Button
                variant="primary"
                size="md"
                onClick={openEditProfileModal}
                disabled={maintenanceLocked}
                className="w-full sm:w-auto"
              >
                <Edit3 className="w-4 h-4" />
                <span>Edit Profile</span>
              </Button>
            )}
            <Link
              href="/settings"
              className="inline-flex items-center justify-center gap-2 rounded-xl font-medium transition-colors duration-150 cursor-pointer select-none whitespace-nowrap focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand bg-surface hover:bg-surface-2 text-fg border border-line min-h-[44px] px-4 py-2.5 text-sm w-full sm:w-auto"
            >
              <span>Settings</span>
            </Link>
          </div>
        </div>

        {/* Bio & Social Links Bar */}
        {!isTeacher && !isAdmin && (
          <div className="mt-6 pt-5 border-t border-line space-y-4">
            {profileData.bio && (
              <p className="text-xs sm:text-sm text-fg-muted leading-relaxed font-sans max-w-3xl">
                {profileData.bio}
              </p>
            )}

            <div className="flex flex-wrap items-center justify-between gap-4">
              {/* Social / Portfolio Links */}
              <div className="flex flex-wrap items-center gap-2">
                {profileData.githubUrl && (
                  <a
                    href={profileData.githubUrl.startsWith("http") ? profileData.githubUrl : `https://${profileData.githubUrl}`}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex items-center gap-1.5 min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 hover:bg-surface border border-line text-xs font-medium text-fg transition-colors"
                  >
                    <GithubIcon className="w-3.5 h-3.5" />
                    <span>GitHub</span>
                  </a>
                )}
                {profileData.linkedinUrl && (
                  <a
                    href={profileData.linkedinUrl.startsWith("http") ? profileData.linkedinUrl : `https://${profileData.linkedinUrl}`}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex items-center gap-1.5 min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 hover:bg-surface border border-line text-xs font-medium text-fg transition-colors"
                  >
                    <LinkedinIcon className="w-3.5 h-3.5" />
                    <span>LinkedIn</span>
                  </a>
                )}
                {profileData.websiteUrl && (
                  <a
                    href={profileData.websiteUrl.startsWith("http") ? profileData.websiteUrl : `https://${profileData.websiteUrl}`}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex items-center gap-1.5 min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 hover:bg-surface border border-line text-xs font-medium text-fg transition-colors"
                  >
                    <Globe className="w-3.5 h-3.5" />
                    <span>Portfolio</span>
                  </a>
                )}
              </div>

              {/* Skills Chips */}
              {profileData.skills.length > 0 && (
                <div className="flex flex-wrap items-center gap-1.5">
                  <span className="inline-flex items-center gap-1 text-xs font-semibold uppercase tracking-wider text-fg-subtle mr-1">
                    <Code className="w-3 h-3" />
                    <span>Skills:</span>
                  </span>
                  {profileData.skills.map((skill, idx) => (
                    <span
                      key={idx}
                      className="px-2 py-0.5 rounded-md bg-canvas border border-line text-xs font-medium text-fg-muted"
                    >
                      {skill}
                    </span>
                  ))}
                </div>
              )}
            </div>
          </div>
        )}
      </section>

      {/* 2. Grid Information Sections */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
        {/* Personal Details */}
        <div className="rounded-2xl bg-surface border border-line p-6 space-y-4">
          <div className="flex items-center gap-2 pb-3 border-b border-line">
            <User className="w-4 h-4 text-brand" />
            <h2 className="font-semibold text-base text-fg">Personal Details</h2>
          </div>
          <div className="divide-y divide-line text-xs">
            <div className="flex justify-between items-center gap-3 flex-wrap py-3">
              <span className="text-fg-muted font-medium">Campus</span>
              <span className="font-semibold text-fg">{`${branding.name} Main Campus`}</span>
            </div>
            {gender && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Gender</span>
                <span className="font-semibold text-fg">{gender}</span>
              </div>
            )}
            {dateOfBirth && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Date of Birth</span>
                <span className="font-semibold text-fg tabular-nums">{dateOfBirth}</span>
              </div>
            )}
            {bloodGroup && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Blood Group</span>
                <span className="font-semibold text-fg">{bloodGroup}</span>
              </div>
            )}
            {religion && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Religion</span>
                <span className="font-semibold text-fg">{religion}</span>
              </div>
            )}
            {nationality && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Nationality</span>
                <span className="font-semibold text-fg">{nationality}</span>
              </div>
            )}
            {nidOrBirthCert && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">{idDocumentType} Number</span>
                <span className="font-mono font-medium text-fg">{nidOrBirthCert}</span>
              </div>
            )}
            {fatherName && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Father&apos;s Name</span>
                <span className="font-semibold text-fg text-right">
                  {fatherName}
                  {fatherPhone ? <span className="text-fg-muted font-normal tabular-nums"> · {fatherPhone}</span> : null}
                  {verificationDocs?.father_nid_no ? (
                    <span className="block text-xs text-fg-muted font-mono font-normal">
                      NID {verificationDocs.father_nid_no}
                    </span>
                  ) : null}
                </span>
              </div>
            )}
            {motherName && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Mother&apos;s Name</span>
                <span className="font-semibold text-fg text-right">
                  {motherName}
                  {motherPhone ? <span className="text-fg-muted font-normal tabular-nums"> · {motherPhone}</span> : null}
                  {verificationDocs?.mother_nid_no ? (
                    <span className="block text-xs text-fg-muted font-mono font-normal">
                      NID {verificationDocs.mother_nid_no}
                    </span>
                  ) : null}
                </span>
              </div>
            )}
          </div>
        </div>

        {/* Academic Registry */}
        <div className="rounded-2xl bg-surface border border-line p-6 space-y-4">
          <div className="flex items-center gap-2 pb-3 border-b border-line">
            <GraduationCap className="w-4 h-4 text-brand" />
            <h2 className="font-semibold text-base text-fg">Academic Registry</h2>
          </div>
          <div className="divide-y divide-line text-xs">
            <div className="flex justify-between items-center gap-3 flex-wrap py-3">
              <span className="text-fg-muted font-medium">Academic Term</span>
              <span className="font-semibold text-fg">{ACTIVE_TERM}</span>
            </div>
            {isTeacher ? (
              <>
                <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                  <span className="text-fg-muted font-medium">Office</span>
                  <span className="font-semibold text-fg">{facultyIdentity.office}</span>
                </div>
                <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                  <span className="text-fg-muted font-medium">Office Hours</span>
                  <span className="font-semibold text-fg tabular-nums">{facultyIdentity.officeHours}</span>
                </div>
              </>
            ) : (
              <>
                {studentIdentity.cgpa !== null && (
                  <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                    <span className="text-fg-muted font-medium">CGPA &amp; Class Rank</span>
                    <span className="font-semibold text-fg font-sans tabular-nums">
                      CGPA {studentIdentity.cgpa.toFixed(2)} · Rank #{studentIdentity.rank}
                    </span>
                  </div>
                )}
                <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                  <span className="text-fg-muted font-medium">Faculty Advisor</span>
                  <span className="font-semibold text-fg">{studentIdentity.advisorName}</span>
                </div>
              </>
            )}
            <div className="flex justify-between items-center gap-3 flex-wrap py-3">
              <span className="text-fg-muted font-medium">Enrollment Status</span>
              <span className={`${enrollmentStatus.toneClass} font-semibold`}>
                {enrollmentStatus.label}
              </span>
            </div>
            {currentUser?.hold_reason && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Hold Remarks</span>
                <span className="font-medium text-warning">{currentUser.hold_reason}</span>
              </div>
            )}
          </div>
        </div>

        {/* Auto-Enrolled Subject List (Student only) */}
        {!isTeacher && currentUser?.role !== "admin" && (
          <div className="rounded-2xl bg-surface border border-line p-6 space-y-4">
            <div className="flex items-center justify-between gap-3 flex-wrap pb-3 border-b border-line">
              <div className="flex items-center gap-2 min-w-0">
                <BookOpen className="w-4 h-4 text-brand shrink-0" aria-hidden="true" />
                <h2 className="font-semibold text-base text-fg">
                  My Enrolled {studentTerminology.courseLabelPlural}
                </h2>
              </div>
              <div className="flex items-center gap-2 flex-wrap">
                <Badge variant="brand">
                  {studentIdentity.gradingScale === "gpa_5"
                    ? "BD Board GPA 5.00"
                    : "UGC CGPA 4.00"}
                </Badge>
                <Badge variant="neutral">
                  {studentIdentity.effectiveAdvisingState.effectiveMode === "closed"
                    ? "Fixed Curriculum"
                    : `${studentEnrolledSubjects.length} Listed`}
                </Badge>
              </div>
            </div>

            {studentEnrolledSubjects.length === 0 ? (
              <p className="text-xs text-fg-muted py-2">
                No {studentTerminology.courseLabelPlural.toLowerCase()} are assigned to your department and term yet. Once your admin adds them, they will appear here automatically.
              </p>
            ) : (
              <div className="divide-y divide-line">
                {studentEnrolledSubjects.map((subj) => (
                  <div
                    key={subj.id || subj.code}
                    className="py-3 flex flex-col sm:flex-row sm:items-center justify-between gap-3"
                  >
                    <div className="min-w-0 space-y-1">
                      <div className="flex items-center gap-2 flex-wrap">
                        <span className="font-mono text-xs font-semibold text-brand bg-brand-soft px-2 py-0.5 rounded-md">
                          {subj.code}
                        </span>
                        <Badge variant={subj.is_optional_subject ? "warning" : "neutral"}>
                          {subj.is_optional_subject ? "Optional / 4th" : "Compulsory"}
                        </Badge>
                        {studentIdentity.gradingScale !== "gpa_5" && subj.credit > 0 && (
                          <span className="text-xs text-fg-muted tabular-nums">
                            {subj.credit.toFixed(1)} Cr
                          </span>
                        )}
                      </div>
                      <p className="text-sm font-medium text-fg truncate">
                        {resolveReligionSubjectTitle(subj.title, currentUser?.religion)}
                      </p>
                      <p className="text-xs text-fg-muted truncate">
                        {subj.assigned_teacher_name || "Assigned Faculty"} • {subj.type || "Theory"}
                      </p>
                    </div>
                    <Link
                      href={`/materials?course=${encodeURIComponent(subj.code)}&tab=syllabus`}
                      className="inline-flex items-center justify-center gap-1.5 min-h-[44px] px-3.5 rounded-xl bg-surface-2 hover:bg-brand-soft hover:text-brand border border-line text-xs font-semibold text-fg transition-colors shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                    >
                      <span>Syllabus &amp; Lessons</span>
                      <ArrowRight className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
                    </Link>
                  </div>
                ))}
              </div>
            )}
          </div>
        )}

        {/* Contact Info */}
        <div className="rounded-2xl bg-surface border border-line p-6 space-y-4">
          <div className="flex items-center gap-2 pb-3 border-b border-line">
            <Mail className="w-4 h-4 text-brand" />
            <h2 className="font-semibold text-base text-fg">Contact Information</h2>
          </div>
          <div className="divide-y divide-line text-xs">
            <div className="flex justify-between items-center gap-3 flex-wrap py-3">
              <span className="text-fg-muted font-medium">Institutional Email</span>
              <div className="flex items-center gap-2">
                {currentUser?.email_verified && (
                  <Badge variant="success">Verified</Badge>
                )}
                <span className="font-sans font-medium text-fg min-w-0 break-all">{email}</span>
                <button
                  type="button"
                  onClick={() => handleCopy("email", email)}
                  title="Copy email"
                  aria-label="Copy email"
                  className="min-w-[44px] min-h-[44px] inline-flex items-center justify-center rounded-lg text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer"
                >
                  {copiedKey === "email" ? (
                    <Check className="w-3.5 h-3.5 text-success" />
                  ) : (
                    <Copy className="w-3.5 h-3.5" />
                  )}
                </button>
              </div>
            </div>

            <div className="flex justify-between items-center gap-3 flex-wrap py-3">
              <span className="text-fg-muted font-medium">Phone Number</span>
              <div className="flex items-center gap-2">
                {currentUser?.phone_verified && (
                  <Badge variant="success">Verified</Badge>
                )}
                <span className="font-sans tabular-nums font-medium text-fg">{phone}</span>
                <button
                  type="button"
                  onClick={() => handleCopy("phone", phone)}
                  title="Copy phone"
                  aria-label="Copy phone"
                  className="min-w-[44px] min-h-[44px] inline-flex items-center justify-center rounded-lg text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer"
                >
                  {copiedKey === "phone" ? (
                    <Check className="w-3.5 h-3.5 text-success" />
                  ) : (
                    <Copy className="w-3.5 h-3.5" />
                  )}
                </button>
              </div>
            </div>

            <div className="flex justify-between items-center gap-3 flex-wrap py-3">
              <span className="text-fg-muted font-medium">Emergency Contact</span>
              <div className="flex items-center gap-2">
                <span className="font-sans tabular-nums font-medium text-fg">{emergencyPhone}</span>
                <button
                  type="button"
                  onClick={() => handleCopy("emergency", emergencyPhone)}
                  title="Copy emergency phone"
                  aria-label="Copy emergency phone"
                  className="min-w-[44px] min-h-[44px] inline-flex items-center justify-center rounded-lg text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer"
                >
                  {copiedKey === "emergency" ? (
                    <Check className="w-3.5 h-3.5 text-success" />
                  ) : (
                    <Copy className="w-3.5 h-3.5" />
                  )}
                </button>
              </div>
            </div>

            <div className="flex justify-between items-center gap-3 flex-wrap py-3">
              <span className="text-fg-muted font-medium">Present Address</span>
              <span className="font-medium text-fg">{presentAddress}</span>
            </div>
            {permanentAddress && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-3">
                <span className="text-fg-muted font-medium">Permanent Address</span>
                <span className="font-medium text-fg">{permanentAddress}</span>
              </div>
            )}
            {admissionPayment && (
              <div className="py-3 space-y-1.5">
                <div className="flex justify-between items-center gap-3 flex-wrap">
                  <span className="text-fg-muted font-medium">Admission Payment</span>
                  <div className="flex items-center gap-2 flex-wrap justify-end">
                    <span className="font-semibold text-fg">{admissionPayment.method}</span>
                    {admissionPayment.amount && (
                      <span className="font-semibold text-success tabular-nums">
                        {admissionPayment.amount}
                      </span>
                    )}
                    <span className="font-mono text-fg-muted">{admissionPayment.trx_id}</span>
                  </div>
                </div>
                {(admissionPayment.paid_date || admissionPayment.slip_filename) && (
                  <div className="flex items-center justify-end gap-2 text-xs text-fg-muted flex-wrap">
                    {admissionPayment.paid_date && (
                      <span className="tabular-nums">Paid {admissionPayment.paid_date}</span>
                    )}
                    {admissionPayment.slip_filename && (
                      <span className="px-2 py-0.5 rounded-md bg-surface-2 border border-line text-fg font-medium">
                        {admissionPayment.slip_filename}
                      </span>
                    )}
                  </div>
                )}
              </div>
            )}
          </div>
        </div>

        {/* Campus Activities */}
        <div className="rounded-2xl bg-surface border border-line p-6 space-y-4">
          <div className="flex items-center justify-between gap-2 pb-3 border-b border-line">
            <div className="flex items-center gap-2">
              <Award className="w-4 h-4 text-brand" />
              <h2 className="font-semibold text-base text-fg">Campus Affiliations</h2>
            </div>
            {!isTeacher && !isAdmin && (
              <Button
                type="button"
                variant="secondary"
                size="sm"
                className="min-h-[44px]"
                disabled={maintenanceLocked}
                onClick={openAddAffiliationModal}
                leftIcon={<Plus className="w-3.5 h-3.5" />}
              >
                Add Affiliation
              </Button>
            )}
          </div>
          {affiliations.length > 0 ? (
            <div className="space-y-3 pt-1">
              {affiliations.map((aff) => (
                <div
                  key={aff.id}
                  className="p-3.5 rounded-xl bg-canvas border border-line flex items-start justify-between gap-3"
                >
                  <div className="flex items-start gap-3 min-w-0">
                    <div className="w-9 h-9 rounded-lg bg-brand-soft text-brand flex items-center justify-center font-semibold shrink-0 text-xs uppercase">
                      {aff.category.slice(0, 2)}
                    </div>
                    <div className="min-w-0 space-y-1">
                      <div className="flex items-center gap-2 flex-wrap">
                        <h3 className="font-semibold text-xs text-fg truncate">
                          {aff.organizationName}
                        </h3>
                        <Badge variant={aff.status === "active" ? "success" : "neutral"}>
                          {aff.status === "active" ? "Active" : "Alumni"}
                        </Badge>
                      </div>
                      <p className="text-xs text-fg-muted">
                        {aff.roleTitle}
                        {aff.startDate ? ` · ${aff.startDate}` : ""}
                      </p>
                    </div>
                  </div>

                  {!isTeacher && !isAdmin && (
                    <div className="flex items-center gap-1 shrink-0">
                      <button
                        type="button"
                        disabled={maintenanceLocked}
                        onClick={() => openEditAffiliationModal(aff)}
                        aria-label={`Edit ${aff.organizationName}`}
                        className="min-w-[44px] min-h-[44px] inline-flex items-center justify-center rounded-lg text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer disabled:opacity-50"
                      >
                        <Pencil className="w-3.5 h-3.5" />
                      </button>
                      <button
                        type="button"
                        disabled={maintenanceLocked}
                        onClick={() => setDeletingAff(aff)}
                        aria-label={`Delete ${aff.organizationName}`}
                        className="min-w-[44px] min-h-[44px] inline-flex items-center justify-center rounded-xl bg-danger-light/70 hover:bg-danger-light text-danger border border-danger/20 transition-colors cursor-pointer disabled:opacity-50"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  )}
                </div>
              ))}
            </div>
          ) : (
            <div className="py-6 text-center space-y-2">
              <p className="text-xs font-medium text-fg">No campus affiliations yet</p>
              <p className="text-xs text-fg-muted">
                Add your campus clubs, research labs, sports teams, or student societies.
              </p>
            </div>
          )}
        </div>

        {/* Prior Academic Credentials (Previous School / Board Exams / Undergraduate Record) */}
        {!isTeacher && !isAdmin && (boardExams.length > 0 || hasUndergradDossier || hasPreviousSchool) && (
          <div className="md:col-span-2 rounded-2xl bg-surface border border-line p-6 space-y-4">
            <div className="flex items-center justify-between gap-2 pb-3 border-b border-line flex-wrap">
              <div className="flex items-center gap-2">
                <GraduationCap className="w-4 h-4 text-brand" />
                <h2 className="font-semibold text-base text-fg">
                  Prior Academic Credentials
                </h2>
              </div>
              <Badge variant="neutral">Verified Registration Record</Badge>
            </div>
            {hasPreviousSchool && (
              <div className="flex justify-between items-center gap-3 flex-wrap py-2 border-b border-line text-xs">
                <span className="text-fg-muted font-medium">
                  Previous School
                  {verificationDocs?.previous_class ? ` (${verificationDocs.previous_class})` : ""}
                </span>
                <span className="font-semibold text-fg">
                  {verificationDocs?.previous_school || verificationDocs?.previous_class}
                </span>
              </div>
            )}
            {boardExams.length > 0 && (
              <div className="overflow-x-auto">
                <table className="w-full text-left border-collapse text-xs">
                  <thead>
                    <tr className="border-b border-line text-fg-muted">
                      <th className="py-2.5 pr-4 font-medium">Exam</th>
                      <th className="py-2.5 px-3 font-medium">Board &amp; Institution</th>
                      <th className="py-2.5 px-3 font-medium">Group</th>
                      <th className="py-2.5 px-3 font-medium">Year</th>
                      <th className="py-2.5 px-3 font-medium">Roll / Reg. No.</th>
                      <th className="py-2.5 px-3 font-medium">Document</th>
                      <th className="py-2.5 pl-3 font-medium text-right">GPA</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-line">
                    {boardExams.map((rec, idx) => (
                      <tr key={`${rec.exam}-${idx}`}>
                        <td className="py-3 pr-4 font-semibold text-fg whitespace-nowrap">{rec.exam}</td>
                        <td className="py-3 px-3 text-fg">
                          <div className="font-medium text-fg">{rec.board}</div>
                          {rec.institution && (
                            <div className="text-fg-muted truncate max-w-[200px]">{rec.institution}</div>
                          )}
                        </td>
                        <td className="py-3 px-3 text-fg-muted whitespace-nowrap">{rec.group || "—"}</td>
                        <td className="py-3 px-3 text-fg tabular-nums whitespace-nowrap">{rec.passing_year}</td>
                        <td className="py-3 px-3 font-mono text-fg-muted whitespace-nowrap">
                          <div>{rec.roll_number || "—"}</div>
                          {rec.registration_number && (
                            <div className="text-fg-subtle">{rec.registration_number}</div>
                          )}
                        </td>
                        <td className="py-3 px-3 text-fg-muted">
                          {rec.marksheet_filename ? (
                            <span className="inline-flex items-center px-2 py-0.5 rounded-md bg-surface-2 border border-line text-fg font-medium max-w-[160px] truncate">
                              {rec.marksheet_filename}
                            </span>
                          ) : (
                            "—"
                          )}
                        </td>
                        <td className="py-3 pl-3 font-semibold text-brand tabular-nums text-right whitespace-nowrap">
                          {rec.gpa}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
            {hasUndergradDossier && undergradDossier && (
              <div className="pt-2 border-t border-line flex items-start justify-between gap-4 flex-wrap text-xs">
                <div className="space-y-1 min-w-0">
                  <div className="flex items-center gap-2 flex-wrap">
                    <span className="font-semibold text-fg">
                      {undergradDossier.degree || "Undergraduate Record"}
                    </span>
                    {undergradDossier.passing_year && (
                      <span className="text-fg-muted tabular-nums">
                        {undergradDossier.passing_year}
                      </span>
                    )}
                  </div>
                  <div className="text-fg-muted">
                    {[undergradDossier.university, undergradDossier.department]
                      .filter(Boolean)
                      .join(" · ")}
                  </div>
                  {undergradDossier.transcript_filename && (
                    <span className="inline-flex items-center px-2 py-0.5 rounded-md bg-surface-2 border border-line text-fg font-medium max-w-[240px] truncate">
                      {undergradDossier.transcript_filename}
                    </span>
                  )}
                </div>
                {undergradDossier.cgpa && (
                  <span className="font-semibold text-brand tabular-nums whitespace-nowrap">
                    CGPA {undergradDossier.cgpa}
                  </span>
                )}
              </div>
            )}
          </div>
        )}
      </div>

      {/* Official Printable Academic ID Card Modal */}
      <Modal
        open={idCardOpen}
        onClose={() => setIdCardOpen(false)}
        title="Official Academic Identity Card"
        description="Auto-issued institutional identity card for campus and examination verification."
        size="lg"
      >
        <div className="py-2">
          <AcademicIdCard
            role={isTeacher ? "teacher" : "student"}
            academicId={isTeacher ? facultyCode : studentId}
            fullName={displayName}
            departmentName={departmentName}
            departmentCode={departmentCode}
            photoUrl={displayAvatarSrc}
            section={isTeacher ? undefined : studentIdentity.sectionName}
            semesterName={semesterLabel}
            designation={isTeacher ? facultyIdentity.designation : undefined}
            bloodGroup={bloodGroup || "N/A"}
            phone={phone}
            emergencyPhone={emergencyPhone}
          />
        </div>
      </Modal>

      {/* Official Exam Admit Card Modal */}
      <ExamAdmitCardModal
        open={admitCardOpen}
        onClose={() => setAdmitCardOpen(false)}
        studentProfileId={currentUser?.id}
        studentName={displayName}
        studentId={studentId}
        departmentId={studentIdentity.departmentId}
        departmentName={departmentName}
        semesterName={semesterLabel}
        batch={academicYearLabel}
        photoUrl={displayAvatarSrc}
        billingModel={studentIdentity.billingModel}
        enrolledCredits={enrolledCredits}
        academicHold={Boolean(currentUser?.academic_hold)}
        financialHold={Boolean(currentUser?.financial_hold)}
        studentIdLabel={studentTerminology.studentIdLabel}
        termLabel={studentTerminology.termLabel}
        unitLabel={studentTerminology.unitLabel}
        courseLabel={studentTerminology.courseLabel}
      />

      {/* Interactive Edit Profile Modal */}
      <StudentEditProfileModal
        open={editOpen}
        onClose={() => setEditOpen(false)}
        initialData={profileData}
        onSave={handleSaveProfile}
      />

      {/* Add / Edit Campus Affiliation Modal */}
      <Modal
        open={affModalOpen}
        onClose={() => {
          if (!affSaving) setAffModalOpen(false);
        }}
        size="sm"
        title={editingAffiliation ? "Edit Campus Affiliation" : "Add Campus Affiliation"}
        description="Record student club, lab, society, sports, or volunteer roles."
      >
        <form onSubmit={(e) => void handleSaveAffiliation(e)} className="space-y-4">
          <div className="space-y-1.5">
            <label htmlFor="aff-org-name" className="block text-xs font-semibold text-fg">
              Organization / Club Name
            </label>
            <input
              id="aff-org-name"
              type="text"
              required
              value={affOrgName}
              onChange={(e) => setAffOrgName(e.target.value)}
              placeholder="e.g. UniCampus Robotics Club"
              className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
          </div>

          <div className="space-y-1.5">
            <label htmlFor="aff-role-title" className="block text-xs font-semibold text-fg">
              Role / Position
            </label>
            <input
              id="aff-role-title"
              type="text"
              required
              value={affRoleTitle}
              onChange={(e) => setAffRoleTitle(e.target.value)}
              placeholder="e.g. General Member or Research Assistant"
              className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1.5">
              <label htmlFor="aff-category" className="block text-xs font-semibold text-fg">
                Category
              </label>
              <Select
                id="aff-category"
                ariaLabel="Affiliation Category"
                value={affCategory}
                onChange={(val) =>
                  setAffCategory(val as SyncStudentAffiliation["category"])
                }
                options={[
                  { value: "club", label: "Club" },
                  { value: "society", label: "Society" },
                  { value: "lab", label: "Research Lab" },
                  { value: "sports", label: "Sports" },
                  { value: "volunteer", label: "Volunteer" },
                ]}
                size="md"
                variant="surface2"
              />
            </div>

            <div className="space-y-1.5">
              <label htmlFor="aff-status" className="block text-xs font-semibold text-fg">
                Status
              </label>
              <Select
                id="aff-status"
                ariaLabel="Affiliation Status"
                value={affStatus}
                onChange={(val) =>
                  setAffStatus(val as SyncStudentAffiliation["status"])
                }
                options={[
                  { value: "active", label: "Active" },
                  { value: "alumni", label: "Alumni" },
                ]}
                size="md"
                variant="surface2"
              />
            </div>
          </div>

          <div className="space-y-1.5">
            <label htmlFor="aff-start-date" className="block text-xs font-semibold text-fg">
              Joined / Term (Optional)
            </label>
            <input
              id="aff-start-date"
              type="text"
              value={affStartDate}
              onChange={(e) => setAffStartDate(e.target.value)}
              placeholder="e.g. 2nd Semester or Jan 2026"
              className="w-full min-h-[44px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
            />
          </div>

          <div className="flex items-center justify-end gap-2 pt-1">
            <Button
              type="button"
              variant="ghost"
              size="sm"
              className="min-h-[44px]"
              disabled={affSaving}
              onClick={() => setAffModalOpen(false)}
            >
              Cancel
            </Button>
            <Button
              type="submit"
              variant="primary"
              size="sm"
              className="min-h-[44px]"
              disabled={affSaving || !affOrgName.trim() || !affRoleTitle.trim()}
            >
              {affSaving ? "Saving..." : editingAffiliation ? "Save Changes" : "Add Affiliation"}
            </Button>
          </div>
        </form>
      </Modal>

      {/* Delete Campus Affiliation Confirmation Modal */}
      <Modal
        open={Boolean(deletingAff)}
        onClose={() => {
          if (!affDeleting) setDeletingAff(null);
        }}
        size="sm"
        title="Remove Campus Affiliation"
        description="This will remove the selected campus organization from your profile."
      >
        {deletingAff && (
          <div className="space-y-4">
            <div className="p-3.5 rounded-xl bg-surface-2 border border-line text-xs space-y-1">
              <p className="font-semibold text-fg">{deletingAff.organizationName}</p>
              <p className="text-fg-muted">{deletingAff.roleTitle}</p>
            </div>
            <div className="flex items-center justify-end gap-2">
              <Button
                type="button"
                variant="ghost"
                size="sm"
                className="min-h-[44px]"
                disabled={affDeleting}
                onClick={() => setDeletingAff(null)}
              >
                Cancel
              </Button>
              <Button
                type="button"
                variant="danger"
                size="sm"
                className="min-h-[44px]"
                disabled={affDeleting}
                onClick={() => void handleConfirmDeleteAffiliation()}
              >
                {affDeleting ? "Removing..." : "Remove"}
              </Button>
            </div>
          </div>
        )}
      </Modal>

      {/* Toast Notification */}
      <Toast
        open={toast.open}
        tone={toast.tone}
        message={toast.message}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />
    </div>
  );
}
