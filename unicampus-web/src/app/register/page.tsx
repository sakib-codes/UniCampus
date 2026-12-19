"use client";

import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  ArrowRight,
  ArrowLeft,
  Briefcase,
  Camera,
  CheckCircle2,
  Clock,
  Eye,
  EyeOff,
  FileSearch,
  GraduationCap,
  ShieldAlert,
  Upload,
} from "lucide-react";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import {
  ADMIN_SETTINGS_UPDATED_EVENT,
  hydrateAdminSettingsFromSupabase,
  readAdminSettings,
} from "@/lib/adminSettings";
import { BUILT_IN_ACADEMIC_PROGRAMS } from "@/lib/academicPrograms";
import {
  DEFAULT_INSTITUTION_BRANDING,
  getInstitutionBranding,
  isSchoolOrCollegeTier,
  resolveInstitutionTerminology,
  resolveProgramTerminology,
  type InstitutionBranding,
} from "@/lib/programTerminology";
import { getSupabaseClient } from "@/lib/supabase/client";
import {
  supabaseSyncBridge,
  type RegistrationFileKey,
  type RegistrationFilesMap,
} from "@/lib/supabase/syncBridge";
import {
  type AcademicProgram,
  type AcademicTermName,
  type BoardExamRecord,
  type Department,
  type Profile,
  type UndergradDossierRecord,
  type UserRoleType,
} from "@/types/admin";
import { INITIAL_DEPARTMENTS } from "@/lib/mockData";
import {
  getAcademicYearForSemester,
  getSemesterIndex,
} from "@/lib/canonicalCampus";
import { ThemeToggle } from "@/components/common/ThemeToggle";
import { Button, buttonVariants } from "@/components/ui/Button";
import { Collapse } from "@/components/ui/Collapse";
import { AcademicIdCard } from "@/components/common/AcademicIdCard";
import {
  CampusLottie,
  type CampusAnimationName,
} from "@/components/common/CampusLottie";
import {
  INITIAL_STUDENT_FORM,
  INITIAL_TEACHER_FORM,
  getDesignationsForTier,
  resolveHydratedDeptSelection,
  validateAddress,
  validateBdPhone,
  validateBoardReg,
  validateBoardRoll,
  validateCgpa4,
  validateDateOfBirth,
  validateEmailFormat,
  validateGpa5,
  validateNidOrBirthCert,
  validatePassingYear,
  validatePaymentAmount,
  validatePersonName,
  validateStrongPassword,
  validateTrxId,
  type StudentRegistrationForm,
  type TeacherRegistrationForm,
} from "@/components/register/registerConstants";
import {
  StudentRegistrationSteps,
  filterDepartmentsForProgram,
  type RegistrationTabController,
} from "@/components/register/StudentRegistrationSteps";
import { TeacherRegistrationSteps } from "@/components/register/TeacherRegistrationSteps";
import { ContactVerificationStep } from "@/components/register/ContactVerificationStep";
import { ApplicationStatusPanel } from "@/components/register/ApplicationStatusPanel";

interface StepMeta {
  title: string;
  subtitle: string;
  animation: CampusAnimationName;
}

function getStepMeta(
  step: number,
  role: "student" | "teacher",
  branding: InstitutionBranding,
  selectedProgram?: AcademicProgram
): StepMeta {
  if (step === 0) {
    return {
      title: `Join ${branding.name}`,
      subtitle:
        branding.tagline || "Choose how you will use the academic portal.",
      animation: "rocket",
    };
  }
  if (step === 1) {
    return {
      title: "Let's start with your basics",
      subtitle: "Tell us your name, email, and mobile number.",
      animation: "rocket",
    };
  }
  if (step === 2) {
    return {
      title: "Verify your email & phone",
      subtitle:
        "Confirm both with a 6-digit OTP so we can protect your account.",
      animation: "rocket",
    };
  }
  if (step === 3) {
    return {
      title: "Verify your identity",
      subtitle: "Used for your official Academic ID Card and registry records.",
      animation: "routine",
    };
  }
  if (step === 4) {
    return role === "student"
      ? {
          title: "Guardian & address details",
          subtitle: "Required for student safety and institutional records.",
          animation: "routine",
        }
      : {
          title: "Emergency contact & address",
          subtitle: "Kept private for HR and campus administration.",
          animation: "routine",
        };
  }
  if (step === 5) {
    if (role === "student") {
      const isSchool = isSchoolOrCollegeTier(selectedProgram?.tier_category);
      return isSchool
        ? {
            title: "Choose your program & class",
            subtitle:
              "Select your enabled academic level, class or year, and group.",
            animation: "routine",
          }
        : {
            title: "Choose your department & program",
            subtitle:
              "Select your academic program, department, and semester track.",
            animation: "routine",
          };
    }
    const isSchool = isSchoolOrCollegeTier(selectedProgram?.tier_category);
    return isSchool
      ? {
          title: "Teaching wing & designation",
          subtitle: "Select your teaching wing, subjects, and designation.",
          animation: "teacher",
        }
      : {
          title: "Department & academic rank",
          subtitle: "Select your teaching department and specialization.",
          animation: "teacher",
        };
  }
  if (step === 6) {
    if (role === "student") {
      const req = selectedProgram?.required_prior_exams ?? ["SSC", "HSC"];
      if (req.length === 0) {
        return {
          title: "Previous school details",
          subtitle:
            "Optional transfer or prior school details (no board exams required).",
          animation: "teacher",
        };
      }
      if (req.length === 1 && req[0] === "SSC") {
        return {
          title: "Your SSC exam results",
          subtitle:
            "Enter your SSC board roll, registration number, and GPA.",
          animation: "teacher",
        };
      }
      if (req.includes("UNDERGRAD")) {
        return {
          title: "Academic credentials",
          subtitle:
            "Provide SSC, HSC, and Undergraduate degree details one tab at a time.",
          animation: "teacher",
        };
      }
      return {
        title: "Your board exam results",
        subtitle:
          "Fill SSC and HSC details one tab at a time (JSC is optional).",
        animation: "teacher",
      };
    }
    return {
      title: "Academic degrees & CV",
      subtitle:
        "Add your undergraduate degree, postgraduate (optional), and CV.",
      animation: "teacher",
    };
  }
  if (role === "student" && step === 7) {
    return {
      title: "Admission payment verification",
      subtitle:
        "Enter your TrxID and upload your admission pay slip screenshot or PDF.",
      animation: "routine",
    };
  }
  return {
    title: "Add a photo & secure your account",
    subtitle:
      "Your photo appears on your ID card. You can also skip it for now.",
    animation: "rocket",
  };
}

export default function RegisterPage() {
  const prefersReducedMotion = useReducedMotion();

  const [departments, setDepartments] = useState<Department[]>(() =>
    supabaseSyncBridge.isLive() ? [] : INITIAL_DEPARTMENTS
  );
  const [programs, setPrograms] = useState<AcademicProgram[]>(
    BUILT_IN_ACADEMIC_PROGRAMS
  );
  const [branding, setBranding] = useState<InstitutionBranding>(
    DEFAULT_INSTITUTION_BRANDING
  );

  // Hydrate enabled programs, departments, and white-label settings on mount (pre-auth)
  useEffect(() => {
    const syncLocal = () => {
      try {
        const loadedDepts = adminService.getDepartments();
        if (supabaseSyncBridge.isLive() || loadedDepts.length > 0) {
          setDepartments(loadedDepts);
        }
        const loadedPrograms = adminService.getPrograms();
        if (loadedPrograms.length > 0) {
          setPrograms(loadedPrograms);
        }
        setBranding(getInstitutionBranding(readAdminSettings()));
      } catch {
        // ignore storage errors
      }
    };
    queueMicrotask(syncLocal);
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (hydrated) syncLocal();
    });
    void hydrateAdminSettingsFromSupabase().then((settings) => {
      setBranding(getInstitutionBranding(settings));
    });

    window.addEventListener("unicampus:departments-updated", syncLocal);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, syncLocal);
    window.addEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncLocal);
    return () => {
      window.removeEventListener("unicampus:departments-updated", syncLocal);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, syncLocal);
      window.removeEventListener(ADMIN_SETTINGS_UPDATED_EVENT, syncLocal);
    };
  }, []);

  const enabledPrograms = useMemo(() => {
    const enabled = programs.filter((p) => p.is_enabled);
    return enabled.length > 0 ? enabled : programs.slice(0, 1);
  }, [programs]);

  const institutionTerms = useMemo(
    () => resolveInstitutionTerminology(enabledPrograms),
    [enabledPrograms]
  );

  const [viewMode, setViewMode] = useState<"register" | "status">("register");
  const [resubmittingProfile, setResubmittingProfile] =
    useState<Profile | null>(null);
  const [resubmitVerifier, setResubmitVerifier] = useState("");
  const [registrationFiles, setRegistrationFiles] =
    useState<RegistrationFilesMap>({});
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [step, setStep] = useState<number>(0);
  const [direction, setDirection] = useState<1 | -1>(1);
  const [role, setRole] = useState<"student" | "teacher">("student");
  const [studentForm, setStudentForm] =
    useState<StudentRegistrationForm>(INITIAL_STUDENT_FORM);
  const [teacherForm, setTeacherForm] =
    useState<TeacherRegistrationForm>(INITIAL_TEACHER_FORM);
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [setOAuthPassword, setSetOAuthPassword] = useState(false);
  const [agreedPolicy, setAgreedPolicy] = useState(false);
  const tabControllerRef = useRef<RegistrationTabController | null>(null);
  const [hasNextSubTab, setHasNextSubTab] = useState(false);
  const handleTabControllerChange = useCallback(
    (ctrl: RegistrationTabController | null) => {
      tabControllerRef.current = ctrl;
      setHasNextSubTab(Boolean(ctrl?.hasNextTab));
    },
    []
  );
  const [emailVerified, setEmailVerified] = useState(false);
  const [phoneVerified, setPhoneVerified] = useState(false);
  const [phoneSmsSkipped, setPhoneSmsSkipped] = useState(false);
  const [isGoogleOAuth, setIsGoogleOAuth] = useState(false);
  const [createdProfile, setCreatedProfile] = useState<Profile | null>(null);
  const [errorMsg, setErrorMsg] = useState("");

  const selectedStudentProgram = useMemo(() => {
    return (
      enabledPrograms.find((p) => p.id === studentForm.programId) ||
      enabledPrograms[0]
    );
  }, [enabledPrograms, studentForm.programId]);

  const selectedTeacherProgram = useMemo(() => {
    return (
      enabledPrograms.find((p) => p.id === teacherForm.programId) ||
      enabledPrograms[0]
    );
  }, [enabledPrograms, teacherForm.programId]);

  // Helper to cleanly align student form fields when switching/hydrating an enabled program
  const applyProgramToStudentForm = (
    program: AcademicProgram,
    currentDepts: Department[]
  ) => {
    const matchingDepts = filterDepartmentsForProgram(currentDepts, program);
    const defaultTerm = (program.term_labels[0] ||
      "1st Semester") as AcademicTermName;
    const isSchool = isSchoolOrCollegeTier(program.tier_category);

    setStudentForm((prev) => {
      const hydrated = resolveHydratedDeptSelection({
        matchingDepartments: matchingDepts,
        currentDeptId: prev.deptId,
        currentProgramName: prev.programName,
        programName: program.name,
        programTier: program.tier_category,
        isSchoolOrCollege: isSchool,
      });

      return {
        ...prev,
        programId: program.id,
        deptId: hydrated.deptId,
        programName: hydrated.programName,
        semesterName: program.term_labels.includes(prev.semesterName)
          ? prev.semesterName
          : defaultTerm,
        academicGroup:
          program.tier_category === "higher_secondary" ||
          program.tier_category === "secondary"
            ? prev.academicGroup || "Science"
            : "",
      };
    });
  };

  const applyProgramToTeacherForm = (
    program: AcademicProgram,
    currentDepts: Department[]
  ) => {
    const matchingDepts = filterDepartmentsForProgram(currentDepts, program);
    const validDesignations = getDesignationsForTier(program.tier_category, true);

    setTeacherForm((prev) => {
      const hydrated = resolveHydratedDeptSelection({
        matchingDepartments: matchingDepts,
        currentDeptId: prev.deptId,
      });

      return {
        ...prev,
        programId: program.id,
        deptId: hydrated.deptId,
        designation: validDesignations.includes(prev.designation)
          ? prev.designation
          : validDesignations[0],
      };
    });
  };

  // Auto-select enabled program & department when programs/departments hydrate (resolving two-phase race)
  useEffect(() => {
    if (enabledPrograms.length === 0) return;

    const studentProgram =
      enabledPrograms.find((p) => p.id === studentForm.programId) ||
      enabledPrograms[0];
    const studentProgramValid = enabledPrograms.some(
      (p) => p.id === studentForm.programId
    );
    const studentDepts = filterDepartmentsForProgram(departments, studentProgram);
    const studentDeptNeedsHydration =
      studentDepts.length > 0 &&
      !studentDepts.some((d) => d.id === studentForm.deptId);

    if (!studentProgramValid || studentDeptNeedsHydration) {
      queueMicrotask(() => {
        applyProgramToStudentForm(studentProgram, departments);
      });
    }

    const teacherProgram =
      enabledPrograms.find((p) => p.id === teacherForm.programId) ||
      enabledPrograms[0];
    const teacherProgramValid = enabledPrograms.some(
      (p) => p.id === teacherForm.programId
    );
    const teacherDepts = filterDepartmentsForProgram(departments, teacherProgram);
    const teacherDeptNeedsHydration =
      teacherDepts.length > 0 &&
      !teacherDepts.some((d) => d.id === teacherForm.deptId);

    if (!teacherProgramValid || teacherDeptNeedsHydration) {
      queueMicrotask(() => {
        applyProgramToTeacherForm(teacherProgram, departments);
      });
    }
  }, [
    enabledPrograms,
    departments,
    studentForm.programId,
    studentForm.deptId,
    teacherForm.programId,
    teacherForm.deptId,
  ]);

  // Auto-detect Google OAuth handoff (/register?oauth=google) & ?mode=reapply
  useEffect(() => {
    if (typeof window === "undefined") return;
    const params = new URLSearchParams(window.location.search);
    const isOAuth = params.get("oauth") === "google";
    const isReapply = params.get("mode") === "reapply";
    if (!isOAuth && !isReapply) return;

    if (isOAuth) {
      void supabaseSyncBridge.getOAuthUserMeta().then((meta) => {
        if (!meta) return;
        setIsGoogleOAuth(true);
        setEmailVerified(true);
        setStudentForm((prev) => ({
          ...prev,
          email: meta.email,
          firstName: prev.firstName || meta.firstName,
          lastName: prev.lastName || meta.lastName,
          photoUrl: prev.photoUrl || meta.avatarUrl,
        }));
        setTeacherForm((prev) => ({
          ...prev,
          email: meta.email,
          firstName: prev.firstName || meta.firstName,
          lastName: prev.lastName || meta.lastName,
          photoUrl: prev.photoUrl || meta.avatarUrl,
        }));
      });
    }

    if (isReapply) {
      const client = getSupabaseClient();
      if (client) {
        void client.auth.getUser().then(async ({ data }) => {
          const user = data.user;
          if (!user) return;
          const { data: row } = await client
            .from("profiles")
            .select("*")
            .eq("id", user.id)
            .maybeSingle();
          const profile = row as Profile | null;
          if (profile && profile.account_status === "rejected") {
            handleStartReapply(profile);
          }
        });
      }
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const updateStudent = <K extends keyof StudentRegistrationForm>(
    key: K,
    value: StudentRegistrationForm[K]
  ) => {
    setStudentForm((prev) => ({ ...prev, [key]: value }));
    if (key === "email") setEmailVerified(false);
    if (key === "phone") setPhoneVerified(false);
    if (errorMsg) setErrorMsg("");
  };

  const updateTeacher = <K extends keyof TeacherRegistrationForm>(
    key: K,
    value: TeacherRegistrationForm[K]
  ) => {
    setTeacherForm((prev) => ({ ...prev, [key]: value }));
    if (key === "email") setEmailVerified(false);
    if (key === "phone") setPhoneVerified(false);
    if (errorMsg) setErrorMsg("");
  };

  const handleSelectStudentProgram = (programId: string) => {
    const next = enabledPrograms.find((p) => p.id === programId);
    if (next) {
      applyProgramToStudentForm(next, departments);
      if (errorMsg) setErrorMsg("");
    }
  };

  const handleSelectTeacherProgram = (programId: string) => {
    const next = enabledPrograms.find((p) => p.id === programId);
    if (next) {
      applyProgramToTeacherForm(next, departments);
      if (errorMsg) setErrorMsg("");
    }
  };

  const handleFileSelect = (key: RegistrationFileKey, file: File | null) => {
    setRegistrationFiles((prev) => ({ ...prev, [key]: file }));
    if (errorMsg) setErrorMsg("");
  };

  const handlePhotoUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    handleFileSelect("avatarFile", file);
    const reader = new FileReader();
    reader.onload = () => {
      if (typeof reader.result === "string") {
        if (role === "student") {
          updateStudent("photoUrl", reader.result);
        } else {
          updateTeacher("photoUrl", reader.result);
        }
      }
    };
    reader.readAsDataURL(file);
  };

  const handleStartReapply = (profile: Profile, verifier?: string) => {
    setResubmittingProfile(profile);
    setResubmitVerifier(verifier || "");
    setRegistrationFiles({});
    setEmailVerified(Boolean(profile.email_verified));
    setPhoneVerified(Boolean(profile.phone_verified));
    setCreatedProfile(null);
    setErrorMsg("");
    setDirection(1);
    setStep(1);
    setViewMode("register");

    const nameParts = (profile.full_name || "").trim().split(/\s+/);
    const parsedFirstName = nameParts[0] || "";
    const parsedLastName = nameParts.slice(1).join(" ");

    if (profile.role === "teacher") {
      setRole("teacher");
      const q = profile.teacher_qualifications;
      setTeacherForm({
        ...INITIAL_TEACHER_FORM,
        firstName: parsedFirstName,
        lastName: parsedLastName,
        email: profile.email || "",
        phone: profile.phone || "",
        emergencyPhone: profile.emergency_phone || "",
        photoUrl: profile.avatar_url || "",
        dateOfBirth: profile.date_of_birth || "",
        gender: profile.gender || "Male",
        bloodGroup: profile.blood_group || "O+",
        religion: profile.religion || "Islam",
        nationality: profile.nationality || "Bangladeshi",
        nidNumber: profile.nid_or_birth_cert || "",
        teacherNidDocName: profile.verification_documents?.teacher_nid_doc?.filename || "",
        presentAddress: profile.present_address || "",
        permanentAddress: profile.permanent_address || "",
        programId: profile.program_id || enabledPrograms[0]?.id || "",
        deptId: profile.department_id || "",
        designation: q?.designation || "Lecturer",
        employmentType: q?.employment_type || "Full-Time",
        experienceYears: q?.experience_years || "2",
        specialization: q?.specialization || "",
        highestDegree: q?.highest_degree || "M.Sc. / M.A. / MBA",
        undergradDegree: q?.undergrad_degree || "",
        undergradUniversity: q?.undergrad_university || "",
        undergradYear: q?.undergrad_year || "",
        undergradCgpa: q?.undergrad_cgpa || "",
        postgradDegree: q?.postgrad_degree || "",
        postgradUniversity: q?.postgrad_university || "",
        postgradYear: q?.postgrad_year || "",
        postgradCgpa: q?.postgrad_cgpa || "",
        cvFilename: q?.cv_filename || "",
        certificateFilename: q?.certificate_filename || "",
        ntrcaOrIndexNo: profile.verification_documents?.ntrca_or_index_no || "",
        researchProfileUrl: profile.verification_documents?.research_profile_url || "",
        bedMedDocName: profile.verification_documents?.bed_med_doc?.filename || "",
        experienceLetterDocName:
          profile.verification_documents?.experience_letter_doc?.filename || "",
      });
    } else {
      setRole("student");
      const jsc = profile.board_exams?.find((b) => b.exam === "JSC");
      const ssc = profile.board_exams?.find((b) => b.exam === "SSC");
      const hsc = profile.board_exams?.find((b) => b.exam === "HSC");
      const ug = profile.undergrad_dossier;
      setStudentForm({
        ...INITIAL_STUDENT_FORM,
        firstName: parsedFirstName,
        lastName: parsedLastName,
        email: profile.email || "",
        phone: profile.phone || "",
        photoUrl: profile.avatar_url || "",
        dateOfBirth: profile.date_of_birth || "",
        gender: profile.gender || "Male",
        bloodGroup: profile.blood_group || "B+",
        religion: profile.religion || "Islam",
        nationality: profile.nationality || "Bangladeshi",
        idDocumentType: profile.id_document_type || "Birth Certificate",
        nidOrBirthCert: profile.nid_or_birth_cert || "",
        studentIdDocName: profile.verification_documents?.student_id_doc?.filename || "",
        fatherName: profile.father_name || "",
        fatherPhone: profile.father_phone || "",
        fatherNidNo: profile.verification_documents?.father_nid_no || "",
        fatherNidDocName: profile.verification_documents?.father_nid_doc?.filename || "",
        motherName: profile.mother_name || "",
        motherPhone: profile.mother_phone || "",
        motherNidNo: profile.verification_documents?.mother_nid_no || "",
        motherNidDocName: profile.verification_documents?.mother_nid_doc?.filename || "",
        localGuardianName: profile.verification_documents?.local_guardian?.name || "",
        localGuardianRelation:
          profile.verification_documents?.local_guardian?.relation || "",
        localGuardianPhone: profile.verification_documents?.local_guardian?.phone || "",
        localGuardianNid: profile.verification_documents?.local_guardian?.nid_no || "",
        presentAddress: profile.present_address || "",
        permanentAddress: profile.permanent_address || "",
        programId: profile.program_id || enabledPrograms[0]?.id || "",
        deptId: profile.department_id || "",
        programName: profile.program_name || "",
        academicGroup: profile.academic_group || "Science",
        semesterName: (profile.semester_name as AcademicTermName) || "1st Semester",
        versionMedium: profile.version_medium || "Bangla Version",
        shiftName: profile.shift_name || "Morning",
        previousSchoolName: profile.verification_documents?.previous_school || "",
        previousClass: profile.verification_documents?.previous_class || "",
        transferCertFilename:
          profile.verification_documents?.transfer_cert_doc?.filename || "",
        sscRegCardName:
          profile.verification_documents?.ssc_reg_card_doc?.filename || "",
        hscRegCardName:
          profile.verification_documents?.hsc_reg_card_doc?.filename || "",
        testimonialName:
          profile.verification_documents?.testimonial_doc?.filename || "",
        undergradCertName:
          profile.verification_documents?.undergrad_certificate_doc?.filename || "",
        jscBoard: jsc?.board || "Dhaka",
        jscYear: jsc?.passing_year || "2019",
        jscGpa: jsc?.gpa || "",
        jscRoll: jsc?.roll_number || "",
        sscBoard: ssc?.board || "Dhaka",
        sscGroup: ssc?.group || "Science",
        sscYear: ssc?.passing_year || "2022",
        sscInstitution: ssc?.institution || "",
        sscRoll: ssc?.roll_number || "",
        sscRegNo: ssc?.registration_number || "",
        sscGpa: ssc?.gpa || "",
        sscMarksheetName: ssc?.marksheet_filename || "",
        hscBoard: hsc?.board || "Dhaka",
        hscGroup: hsc?.group || "Science",
        hscYear: hsc?.passing_year || "2024",
        hscInstitution: hsc?.institution || "",
        hscRoll: hsc?.roll_number || "",
        hscRegNo: hsc?.registration_number || "",
        hscGpa: hsc?.gpa || "",
        hscMarksheetName: hsc?.marksheet_filename || "",
        undergradDegree: ug?.degree || "",
        undergradUniversity: ug?.university || "",
        undergradDepartment: ug?.department || "",
        undergradYear: ug?.passing_year || "2025",
        undergradCgpa: ug?.cgpa || "",
        undergradTranscriptName: ug?.transcript_filename || "",
        paymentMethod: profile.admission_payment?.method || "bKash",
        paymentTrxId: profile.admission_payment?.trx_id || "",
        paymentAmount: profile.admission_payment?.amount || "15000",
        paymentDate: profile.admission_payment?.paid_date || "",
        paymentSlipName: profile.admission_payment?.slip_filename || "",
        paymentSlipPreviewUrl: profile.admission_payment?.slip_preview_url || "",
      });
    }
  };

  const totalFormSteps = role === "student" ? 8 : 7;

  const goToStep = (next: number) => {
    setDirection(next >= step ? 1 : -1);
    setStep(next);
  };

  const validateAndAdvance = () => {
    setErrorMsg("");

    // Step 2 is shared OTP verification for both Student and Teacher
    if (step === 2) {
      if (!emailVerified || (!phoneVerified && !phoneSmsSkipped)) {
        setErrorMsg(
          "Please verify both your email address and mobile number via 6-digit OTP before continuing."
        );
        return;
      }
      goToStep(3);
      return;
    }

    const innerStep = step >= 3 ? step - 1 : step;

    if (role === "student") {
      if (innerStep === 1) {
        if (
          !studentForm.firstName.trim() ||
          !studentForm.lastName.trim() ||
          !studentForm.email.trim() ||
          !studentForm.phone.trim()
        ) {
          setErrorMsg(
            "Please enter your first name, last name, email address, and mobile number."
          );
          return;
        }
        if (!validatePersonName(studentForm.firstName) || !validatePersonName(studentForm.lastName)) {
          setErrorMsg("First and last name must contain at least 2 letters and no numbers.");
          return;
        }
        if (!validateEmailFormat(studentForm.email)) {
          setErrorMsg("Please enter a valid email address (e.g. you@unicampus.edu).");
          return;
        }
        if (!validateBdPhone(studentForm.phone, studentForm.countryCode)) {
          setErrorMsg("Please enter a valid mobile number.");
          return;
        }
      } else if (innerStep === 2) {
        if (!studentForm.dateOfBirth || !studentForm.nidOrBirthCert.trim()) {
          setErrorMsg(
            "Please enter your date of birth and NID / Birth Certificate number."
          );
          return;
        }
        if (!validateDateOfBirth(studentForm.dateOfBirth, false)) {
          setErrorMsg("Enter a valid date of birth (age must be between 5 and 100 years).");
          return;
        }
        if (!validateNidOrBirthCert(studentForm.nidOrBirthCert, studentForm.idDocumentType)) {
          setErrorMsg(
            studentForm.idDocumentType === "Birth Certificate"
              ? "Birth Certificate number must be 17 digits."
              : "NID number must be 10, 13, or 17 digits."
          );
          return;
        }
      } else if (innerStep === 3) {
        if (
          !studentForm.fatherName.trim() ||
          !studentForm.fatherPhone.trim() ||
          !studentForm.motherName.trim() ||
          !studentForm.motherPhone.trim() ||
          !studentForm.presentAddress.trim()
        ) {
          setErrorMsg(
            "Please enter both parents' names, phone numbers, and your present address."
          );
          return;
        }
        if (!validatePersonName(studentForm.fatherName) || !validatePersonName(studentForm.motherName)) {
          setErrorMsg("Parents' names must contain at least 2 letters and no numbers.");
          return;
        }
        if (!validateBdPhone(studentForm.fatherPhone) || !validateBdPhone(studentForm.motherPhone)) {
          setErrorMsg("Please enter valid 11-digit Bangladesh mobile numbers for both parents.");
          return;
        }
        if (
          studentForm.fatherNidNo.trim() &&
          !validateNidOrBirthCert(studentForm.fatherNidNo, "NID")
        ) {
          setErrorMsg("Father's NID number must be 10, 13, or 17 digits.");
          return;
        }
        if (
          studentForm.motherNidNo.trim() &&
          !validateNidOrBirthCert(studentForm.motherNidNo, "NID")
        ) {
          setErrorMsg("Mother's NID number must be 10, 13, or 17 digits.");
          return;
        }
        if (
          studentForm.localGuardianPhone.trim() &&
          !validateBdPhone(studentForm.localGuardianPhone)
        ) {
          setErrorMsg("Enter a valid 11-digit Bangladesh mobile number for Local Guardian.");
          return;
        }
        if (
          studentForm.localGuardianNid.trim() &&
          !validateNidOrBirthCert(studentForm.localGuardianNid, "NID")
        ) {
          setErrorMsg("Local Guardian NID number must be 10, 13, or 17 digits.");
          return;
        }
        if (!validateAddress(studentForm.presentAddress)) {
          setErrorMsg("Please enter a complete present address (House, Road, Area, District).");
          return;
        }
      } else if (innerStep === 4) {
        const program = selectedStudentProgram;
        const programDepts = filterDepartmentsForProgram(departments, program);
        const isSchool = isSchoolOrCollegeTier(program?.tier_category);
        if (!program || !studentForm.semesterName) {
          setErrorMsg(
            `Please select your academic program and ${resolveProgramTerminology(program).termLabel.toLowerCase()}.`
          );
          return;
        }
        if (!isSchool && programDepts.length > 0 && !studentForm.deptId) {
          setErrorMsg("Please select your academic department.");
          return;
        }
      } else if (innerStep === 5) {
        const requiredExams =
          selectedStudentProgram?.required_prior_exams ?? ["SSC", "HSC"];
        if (requiredExams.includes("SSC")) {
          if (
            !studentForm.sscRoll.trim() ||
            !studentForm.sscRegNo.trim() ||
            !studentForm.sscGpa.trim()
          ) {
            setErrorMsg(
              "Please complete your SSC Roll, Registration Number, and GPA."
            );
            return;
          }
          if (!validatePassingYear(studentForm.sscYear)) {
            setErrorMsg("SSC passing year must be a valid 4-digit year.");
            return;
          }
          if (!validateBoardRoll(studentForm.sscRoll)) {
            setErrorMsg("SSC Roll number must be 4 to 10 digits.");
            return;
          }
          if (!validateBoardReg(studentForm.sscRegNo)) {
            setErrorMsg("SSC Registration number must be 6 to 14 digits.");
            return;
          }
          if (!validateGpa5(studentForm.sscGpa)) {
            setErrorMsg("SSC GPA must be a valid number between 1.00 and 5.00.");
            return;
          }
        }
        if (requiredExams.includes("HSC")) {
          if (
            !studentForm.hscRoll.trim() ||
            !studentForm.hscRegNo.trim() ||
            !studentForm.hscGpa.trim()
          ) {
            setErrorMsg(
              "Please switch to the HSC tab and enter your HSC Roll, Registration Number, and GPA."
            );
            return;
          }
          if (!validatePassingYear(studentForm.hscYear)) {
            setErrorMsg("HSC passing year must be a valid 4-digit year.");
            return;
          }
          if (!validateBoardRoll(studentForm.hscRoll)) {
            setErrorMsg("HSC Roll number must be 4 to 10 digits.");
            return;
          }
          if (!validateBoardReg(studentForm.hscRegNo)) {
            setErrorMsg("HSC Registration number must be 6 to 14 digits.");
            return;
          }
          if (!validateGpa5(studentForm.hscGpa)) {
            setErrorMsg("HSC GPA must be a valid number between 1.00 and 5.00.");
            return;
          }
        }
        if (requiredExams.includes("UNDERGRAD")) {
          if (
            !studentForm.undergradDegree.trim() ||
            !studentForm.undergradUniversity.trim() ||
            !studentForm.undergradYear.trim() ||
            !studentForm.undergradCgpa.trim()
          ) {
            setErrorMsg(
              "Please switch to the Undergrad tab and complete your Undergraduate Degree, University, Passing Year, and CGPA."
            );
            return;
          }
          if (!validatePassingYear(studentForm.undergradYear)) {
            setErrorMsg("Undergraduate passing year must be a valid 4-digit year.");
            return;
          }
          if (!validateCgpa4(studentForm.undergradCgpa)) {
            setErrorMsg("Undergraduate CGPA must be a valid number between 1.00 and 4.00.");
            return;
          }
        }
      } else if (innerStep === 6) {
        if (!studentForm.paymentTrxId.trim()) {
          setErrorMsg(
            "Please enter your Admission Fee Transaction ID (TrxID) or Bank Slip number."
          );
          return;
        }
        if (!validateTrxId(studentForm.paymentTrxId)) {
          setErrorMsg(
            "Transaction ID must be 5 to 32 letters, numbers, hyphens, or underscores."
          );
          return;
        }
        if (
          studentForm.paymentAmount.trim() &&
          !validatePaymentAmount(studentForm.paymentAmount)
        ) {
          setErrorMsg("Enter a valid payment amount between 1 and 1,000,000.");
          return;
        }
        if (!studentForm.paymentSlipName.trim()) {
          setErrorMsg(
            "Please upload your Admission Pay Slip screenshot or PDF for verification."
          );
          return;
        }
      }
    } else {
      if (innerStep === 1) {
        if (
          !teacherForm.firstName.trim() ||
          !teacherForm.lastName.trim() ||
          !teacherForm.email.trim() ||
          !teacherForm.phone.trim()
        ) {
          setErrorMsg(
            "Please enter your first name, last name, email address, and mobile number."
          );
          return;
        }
        if (!validatePersonName(teacherForm.firstName) || !validatePersonName(teacherForm.lastName)) {
          setErrorMsg("First and last name must contain at least 2 letters and no numbers.");
          return;
        }
        if (!validateEmailFormat(teacherForm.email)) {
          setErrorMsg("Please enter a valid email address (e.g. you@unicampus.edu).");
          return;
        }
        if (!validateBdPhone(teacherForm.phone, teacherForm.countryCode)) {
          setErrorMsg("Please enter a valid mobile number.");
          return;
        }
      } else if (innerStep === 2) {
        if (!teacherForm.dateOfBirth || !teacherForm.nidNumber.trim()) {
          setErrorMsg(
            "Please provide your date of birth and National ID (NID) number."
          );
          return;
        }
        if (!validateDateOfBirth(teacherForm.dateOfBirth, true)) {
          setErrorMsg("Enter a valid date of birth (faculty age must be between 18 and 85 years).");
          return;
        }
        if (!validateNidOrBirthCert(teacherForm.nidNumber, "NID")) {
          setErrorMsg("NID number must be 10, 13, or 17 digits.");
          return;
        }
      } else if (innerStep === 3) {
        if (
          !teacherForm.emergencyPhone.trim() ||
          !teacherForm.presentAddress.trim()
        ) {
          setErrorMsg(
            "Please provide an emergency contact number and present address."
          );
          return;
        }
        if (!validateBdPhone(teacherForm.emergencyPhone)) {
          setErrorMsg("Please enter a valid 11-digit Bangladesh emergency mobile number.");
          return;
        }
        if (!validateAddress(teacherForm.presentAddress)) {
          setErrorMsg("Please enter a complete present address (House, Road, Area, District).");
          return;
        }
      } else if (innerStep === 4) {
        const programDepts = filterDepartmentsForProgram(
          departments,
          selectedTeacherProgram
        );
        if (
          (programDepts.length > 0 && !teacherForm.deptId) ||
          !teacherForm.specialization.trim()
        ) {
          setErrorMsg(
            "Please select your teaching unit and enter your subject specialization."
          );
          return;
        }
      } else if (innerStep === 5) {
        if (
          !teacherForm.undergradDegree.trim() ||
          !teacherForm.undergradUniversity.trim() ||
          !teacherForm.undergradYear.trim() ||
          !teacherForm.undergradCgpa.trim()
        ) {
          setErrorMsg(
            "Please fill in your Undergraduate degree, university, passing year, and CGPA."
          );
          return;
        }
        if (!validatePassingYear(teacherForm.undergradYear)) {
          setErrorMsg("Undergraduate passing year must be a valid 4-digit year.");
          return;
        }
        if (!validateCgpa4(teacherForm.undergradCgpa)) {
          setErrorMsg("Undergraduate CGPA must be a valid number between 1.00 and 4.00.");
          return;
        }
        if (teacherForm.postgradYear.trim() && !validatePassingYear(teacherForm.postgradYear)) {
          setErrorMsg("Postgraduate passing year must be a valid 4-digit year.");
          return;
        }
        if (teacherForm.postgradCgpa.trim() && !validateCgpa4(teacherForm.postgradCgpa)) {
          setErrorMsg("Postgraduate CGPA must be a valid number between 1.00 and 4.00.");
          return;
        }
        if (!teacherForm.cvFilename.trim() || !teacherForm.certificateFilename.trim()) {
          setErrorMsg(
            "Please switch to the CV / Docs tab and upload both your Academic CV and Degree Certificate."
          );
          return;
        }
      }
    }

    goToStep(Math.min(totalFormSteps, step + 1));
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (step < totalFormSteps) {
      if (step !== 2 && tabControllerRef.current?.hasNextTab) {
        setErrorMsg("");
        tabControllerRef.current.goToNextTab();
        return;
      }
      validateAndAdvance();
      return;
    }
    if (isSubmitting) return;

    setErrorMsg("");

    const wantsPassword =
      (!isGoogleOAuth && !resubmittingProfile) ||
      (isGoogleOAuth && !resubmittingProfile && setOAuthPassword);
    if (wantsPassword) {
      if (!validateStrongPassword(password)) {
        setErrorMsg(
          "Password must be at least 8 characters and include an uppercase letter, a lowercase letter, and a number."
        );
        return;
      }
      if (password !== confirmPassword) {
        setErrorMsg("Passwords do not match. Re-enter the same password in both fields.");
        return;
      }
    }
    if (!agreedPolicy) {
      setErrorMsg(
        "Please confirm the academic accuracy declaration to proceed."
      );
      return;
    }

    const submitLiveResubmission = async (
      payload: Omit<Profile, "id" | "created_at">,
      deptCode: string
    ): Promise<Profile> => {
      const formData = new FormData();
      formData.append("email", payload.email);
      formData.append("deptCode", deptCode);
      if (resubmitVerifier.trim()) {
        formData.append("verifier", resubmitVerifier.trim());
      }
      const sanitizedPayload: Omit<Profile, "id" | "created_at"> = {
        ...payload,
        avatar_url:
          payload.avatar_url?.startsWith("data:") ||
          payload.avatar_url?.startsWith("blob:")
            ? ""
            : payload.avatar_url,
        admission_payment: payload.admission_payment
          ? {
              ...payload.admission_payment,
              slip_preview_url:
                payload.admission_payment.slip_preview_url?.startsWith("data:") ||
                payload.admission_payment.slip_preview_url?.startsWith("blob:")
                  ? undefined
                  : payload.admission_payment.slip_preview_url,
            }
          : payload.admission_payment,
      };
      formData.append("payload", JSON.stringify(sanitizedPayload));

      const fileKeys: RegistrationFileKey[] = [
        "avatarFile",
        "paymentSlipFile",
        "sscMarksheetFile",
        "hscMarksheetFile",
        "undergradTranscriptFile",
        "transferCertFile",
        "cvFile",
        "certificateFile",
        "studentIdDocFile",
        "fatherNidFile",
        "motherNidFile",
        "sscRegCardFile",
        "hscRegCardFile",
        "testimonialFile",
        "undergradCertFile",
        "teacherNidFile",
        "bedMedFile",
        "experienceLetterFile",
        "bloodGroupProofFile",
      ];
      for (const key of fileKeys) {
        const f = registrationFiles[key];
        if (f instanceof File) {
          formData.append(key, f);
        }
      }

      const headers: Record<string, string> = {};
      const client = getSupabaseClient();
      if (client) {
        const { data: sessionData } = await client.auth.getSession();
        if (sessionData.session?.access_token) {
          headers.Authorization = `Bearer ${sessionData.session.access_token}`;
        }
      }

      const res = await fetch("/api/register/resubmit", {
        method: "POST",
        headers,
        body: formData,
      });
      const json = (await res.json().catch(() => ({}))) as {
        profile?: Profile;
        error?: string;
      };
      if (!res.ok || !json.profile) {
        throw new Error(
          json.error || "Failed to resubmit your corrected application."
        );
      }
      return json.profile;
    };

    setIsSubmitting(true);
    try {
      if (role === "student") {
        const program = selectedStudentProgram;
        const programDepts = filterDepartmentsForProgram(departments, program);
        const selectedDept =
          programDepts.find((d) => d.id === studentForm.deptId) ||
          departments.find((d) => d.id === studentForm.deptId) ||
          programDepts[0];
        const semIdx = getSemesterIndex(
          studentForm.semesterName,
          program?.term_labels
        );
        const deptSlug = (
          selectedDept?.code ||
          program?.slug ||
          studentForm.deptId.replace(/^dept-/, "") ||
          "gen"
        ).toLowerCase();

        const requiredExams = program?.required_prior_exams ?? ["SSC", "HSC"];
        const boardExams: BoardExamRecord[] = [];
        const existingSsc = resubmittingProfile?.board_exams?.find(
          (b) => b.exam === "SSC"
        );
        const existingHsc = resubmittingProfile?.board_exams?.find(
          (b) => b.exam === "HSC"
        );

        if (
          (requiredExams.includes("JSC") ||
            studentForm.jscRoll.trim() ||
            studentForm.jscGpa.trim()) &&
          requiredExams.length > 0
        ) {
          boardExams.push({
            exam: "JSC",
            board: studentForm.jscBoard,
            passing_year: studentForm.jscYear,
            roll_number: studentForm.jscRoll || undefined,
            gpa: studentForm.jscGpa || "N/A",
          });
        }

        if (requiredExams.includes("SSC")) {
          boardExams.push({
            exam: "SSC",
            board: studentForm.sscBoard,
            group: studentForm.sscGroup,
            passing_year: studentForm.sscYear,
            roll_number: studentForm.sscRoll,
            registration_number: studentForm.sscRegNo,
            gpa: studentForm.sscGpa,
            institution: studentForm.sscInstitution || undefined,
            marksheet_filename: studentForm.sscMarksheetName || undefined,
            marksheet_url: existingSsc?.marksheet_url,
          });
        }

        if (requiredExams.includes("HSC")) {
          boardExams.push({
            exam: "HSC",
            board: studentForm.hscBoard,
            group: studentForm.hscGroup,
            passing_year: studentForm.hscYear,
            roll_number: studentForm.hscRoll,
            registration_number: studentForm.hscRegNo,
            gpa: studentForm.hscGpa,
            institution: studentForm.hscInstitution || undefined,
            marksheet_filename: studentForm.hscMarksheetName || undefined,
            marksheet_url: existingHsc?.marksheet_url,
          });
        }

        const undergradDossier: UndergradDossierRecord | null =
          requiredExams.includes("UNDERGRAD")
            ? {
                degree: studentForm.undergradDegree.trim(),
                university: studentForm.undergradUniversity.trim(),
                department: studentForm.undergradDepartment.trim() || undefined,
                passing_year: studentForm.undergradYear.trim(),
                cgpa: studentForm.undergradCgpa.trim(),
                transcript_filename:
                  studentForm.undergradTranscriptName || undefined,
                transcript_url:
                  resubmittingProfile?.undergrad_dossier?.transcript_url,
              }
            : null;

        const isSchool = isSchoolOrCollegeTier(program?.tier_category);
        const isSecondaryGroupClass =
          program?.tier_category === "secondary" &&
          (studentForm.semesterName === "Class 9" ||
            studentForm.semesterName === "Class 10");
        const effectiveAcademicGroup =
          program?.tier_category === "higher_secondary" || isSecondaryGroupClass
            ? studentForm.academicGroup || "Science"
            : null;

        const studentPayload: Omit<Profile, "id" | "created_at"> = {
          full_name: `${studentForm.firstName.trim()} ${studentForm.lastName.trim()}`.trim(),
          email: studentForm.email.trim().toLowerCase(),
          phone: studentForm.phone.trim(),
          role: "student" as UserRoleType,
          program_id: program?.id || null,
          department_id: selectedDept?.id || studentForm.deptId || "",
          department_name:
            selectedDept?.name || program?.name || "General Academic Unit",
          program_name: isSchool
            ? program?.name || studentForm.programName.trim()
            : studentForm.programName.trim() || program?.name || null,
          academic_group: effectiveAcademicGroup,
          version_medium: isSchool
            ? (studentForm.versionMedium as "Bangla Version" | "English Version")
            : null,
          shift_name: isSchool ? studentForm.shiftName : "Morning",
          student_id: resubmittingProfile?.student_id || null,
          teacher_code: null,
          semester_name: studentForm.semesterName,
          academic_year: getAcademicYearForSemester(studentForm.semesterName),
          semester_id: `sem-${deptSlug}-${semIdx}`,
          avatar_url: studentForm.photoUrl || "",
          is_approved: false,
          account_status: "pending",
          date_of_birth: studentForm.dateOfBirth,
          gender: studentForm.gender,
          blood_group: studentForm.bloodGroup,
          religion: studentForm.religion,
          nationality: studentForm.nationality,
          id_document_type: studentForm.idDocumentType,
          nid_or_birth_cert: studentForm.nidOrBirthCert.trim(),
          father_name: studentForm.fatherName.trim(),
          father_phone: studentForm.fatherPhone.trim(),
          mother_name: studentForm.motherName.trim(),
          mother_phone: studentForm.motherPhone.trim(),
          emergency_phone: studentForm.fatherPhone.trim(),
          present_address: studentForm.presentAddress.trim(),
          permanent_address:
            studentForm.permanentAddress.trim() ||
            studentForm.presentAddress.trim(),
          board_exams: boardExams,
          undergrad_dossier: undergradDossier,
          verification_documents: {
            student_id_doc: studentForm.studentIdDocName
              ? { filename: studentForm.studentIdDocName }
              : undefined,
            blood_group_proof_doc: studentForm.bloodGroupProofName
              ? { filename: studentForm.bloodGroupProofName }
              : undefined,
            blood_group_proof_status: studentForm.bloodGroupProofName
              ? "submitted"
              : "missing",
            father_nid_no: studentForm.fatherNidNo.trim() || undefined,
            father_nid_doc: studentForm.fatherNidDocName
              ? { filename: studentForm.fatherNidDocName }
              : undefined,
            mother_nid_no: studentForm.motherNidNo.trim() || undefined,
            mother_nid_doc: studentForm.motherNidDocName
              ? { filename: studentForm.motherNidDocName }
              : undefined,
            local_guardian:
              studentForm.localGuardianName.trim() &&
              studentForm.localGuardianPhone.trim()
                ? {
                    name: studentForm.localGuardianName.trim(),
                    relation: studentForm.localGuardianRelation.trim() || undefined,
                    phone: studentForm.localGuardianPhone.trim(),
                    nid_no: studentForm.localGuardianNid.trim() || undefined,
                  }
                : undefined,
            previous_school: studentForm.previousSchoolName.trim() || undefined,
            previous_class: studentForm.previousClass.trim() || undefined,
            transfer_cert_doc: studentForm.transferCertFilename
              ? { filename: studentForm.transferCertFilename }
              : undefined,
            ssc_reg_card_doc: studentForm.sscRegCardName
              ? { filename: studentForm.sscRegCardName }
              : undefined,
            hsc_reg_card_doc: studentForm.hscRegCardName
              ? { filename: studentForm.hscRegCardName }
              : undefined,
            testimonial_doc: studentForm.testimonialName
              ? { filename: studentForm.testimonialName }
              : undefined,
            undergrad_certificate_doc: studentForm.undergradCertName
              ? { filename: studentForm.undergradCertName }
              : undefined,
          },
          admission_payment: {
            method: studentForm.paymentMethod,
            trx_id: studentForm.paymentTrxId.trim(),
            amount: studentForm.paymentAmount.trim() || "15000",
            paid_date:
              studentForm.paymentDate || new Date().toISOString().slice(0, 10),
            slip_filename: studentForm.paymentSlipName || undefined,
            slip_preview_url:
              studentForm.paymentSlipPreviewUrl ||
              resubmittingProfile?.admission_payment?.slip_preview_url ||
              undefined,
          },
          email_verified: emailVerified,
          phone_verified: phoneVerified,
        };

        const deptCode = selectedDept?.code || deptSlug.toUpperCase();
        let profile: Profile;

        if (supabaseSyncBridge.isLive()) {
          if (resubmittingProfile) {
            profile = await submitLiveResubmission(studentPayload, deptCode);
          } else {
            const authRes = isGoogleOAuth
              ? await supabaseSyncBridge.completeOAuthProfile(
                  studentPayload,
                  deptCode,
                  registrationFiles
                )
              : await supabaseSyncBridge.signUpWithProfile(
                  studentPayload.email,
                  password,
                  studentPayload,
                  deptCode,
                  registrationFiles
                );
            if (authRes.error || !authRes.profile) {
              setErrorMsg(
                authRes.error ||
                  "Registration could not be completed. Please review your details and try again."
              );
              return;
            }
            profile = authRes.profile;
            if (isGoogleOAuth && setOAuthPassword && password) {
              await supabaseSyncBridge.updateUserPassword(password);
            }
          }
        } else {
          profile = resubmittingProfile
            ? adminService.resubmitProfile(resubmittingProfile.id, studentPayload) ||
              adminService.createProfile(studentPayload)
            : adminService.createProfile(studentPayload);
        }

        setResubmittingProfile(null);
        setResubmitVerifier("");
        setRegistrationFiles({});
        setCreatedProfile(profile);
      } else {
        const program = selectedTeacherProgram;
        const programDepts = filterDepartmentsForProgram(departments, program);
        const selectedDept =
          programDepts.find((d) => d.id === teacherForm.deptId) ||
          departments.find((d) => d.id === teacherForm.deptId) ||
          programDepts[0];
        const existingQual = resubmittingProfile?.teacher_qualifications;

        const teacherPayload: Omit<Profile, "id" | "created_at"> = {
          full_name: `${teacherForm.firstName.trim()} ${teacherForm.lastName.trim()}`.trim(),
          email: teacherForm.email.trim().toLowerCase(),
          phone: teacherForm.phone.trim(),
          role: "teacher" as UserRoleType,
          program_id: program?.id || selectedDept?.program_id || null,
          department_id: selectedDept?.id || teacherForm.deptId || "",
          department_name:
            selectedDept?.name || program?.name || "General Academic Unit",
          student_id: null,
          teacher_code: resubmittingProfile?.teacher_code || null,
          semester_id: null,
          semester_name: null,
          avatar_url: teacherForm.photoUrl || "",
          is_approved: false,
          account_status: "pending",
          date_of_birth: teacherForm.dateOfBirth,
          gender: teacherForm.gender,
          blood_group: teacherForm.bloodGroup,
          religion: teacherForm.religion,
          nationality: teacherForm.nationality,
          id_document_type: "NID",
          nid_or_birth_cert: teacherForm.nidNumber.trim(),
          emergency_phone: teacherForm.emergencyPhone.trim(),
          present_address: teacherForm.presentAddress.trim(),
          permanent_address:
            teacherForm.permanentAddress.trim() ||
            teacherForm.presentAddress.trim(),
          teacher_qualifications: {
            designation: teacherForm.designation,
            employment_type: teacherForm.employmentType,
            highest_degree: teacherForm.highestDegree,
            undergrad_degree: teacherForm.undergradDegree.trim(),
            undergrad_university: teacherForm.undergradUniversity.trim(),
            undergrad_year: teacherForm.undergradYear.trim(),
            undergrad_cgpa: teacherForm.undergradCgpa.trim(),
            postgrad_degree: teacherForm.postgradDegree.trim() || undefined,
            postgrad_university:
              teacherForm.postgradUniversity.trim() || undefined,
            postgrad_year: teacherForm.postgradYear.trim() || undefined,
            postgrad_cgpa: teacherForm.postgradCgpa.trim() || undefined,
            experience_years: teacherForm.experienceYears,
            specialization: teacherForm.specialization.trim(),
            cv_filename: teacherForm.cvFilename || undefined,
            cv_url: existingQual?.cv_url,
            certificate_filename: teacherForm.certificateFilename || undefined,
            certificate_url: existingQual?.certificate_url,
          },
          verification_documents: {
            teacher_nid_doc: teacherForm.teacherNidDocName
              ? { filename: teacherForm.teacherNidDocName }
              : undefined,
            blood_group_proof_doc: teacherForm.bloodGroupProofName
              ? { filename: teacherForm.bloodGroupProofName }
              : undefined,
            blood_group_proof_status: teacherForm.bloodGroupProofName
              ? "submitted"
              : "missing",
            ntrca_or_index_no: teacherForm.ntrcaOrIndexNo.trim() || undefined,
            bed_med_doc: teacherForm.bedMedDocName
              ? { filename: teacherForm.bedMedDocName }
              : undefined,
            experience_letter_doc: teacherForm.experienceLetterDocName
              ? { filename: teacherForm.experienceLetterDocName }
              : undefined,
            research_profile_url:
              teacherForm.researchProfileUrl.trim() || undefined,
          },
          email_verified: emailVerified,
          phone_verified: phoneVerified,
        };

        const deptCode =
          selectedDept?.code ||
          teacherForm.deptId.replace(/^dept-/, "").toUpperCase() ||
          "GEN";
        let profile: Profile;

        if (supabaseSyncBridge.isLive()) {
          if (resubmittingProfile) {
            profile = await submitLiveResubmission(teacherPayload, deptCode);
          } else {
            const authRes = isGoogleOAuth
              ? await supabaseSyncBridge.completeOAuthProfile(
                  teacherPayload,
                  deptCode,
                  registrationFiles
                )
              : await supabaseSyncBridge.signUpWithProfile(
                  teacherPayload.email,
                  password,
                  teacherPayload,
                  deptCode,
                  registrationFiles
                );
            if (authRes.error || !authRes.profile) {
              setErrorMsg(
                authRes.error ||
                  "Faculty registration could not be completed. Please review your details and try again."
              );
              return;
            }
            profile = authRes.profile;
            if (isGoogleOAuth && setOAuthPassword && password) {
              await supabaseSyncBridge.updateUserPassword(password);
            }
          }
        } else {
          profile = resubmittingProfile
            ? adminService.resubmitProfile(resubmittingProfile.id, teacherPayload) ||
              adminService.createProfile(teacherPayload)
            : adminService.createProfile(teacherPayload);
        }

        setResubmittingProfile(null);
        setResubmitVerifier("");
        setRegistrationFiles({});
        setCreatedProfile(profile);
      }
    } catch (err) {
      setErrorMsg(
        err instanceof Error
          ? err.message
          : "An unexpected error occurred during submission. Please try again."
      );
    } finally {
      setIsSubmitting(false);
    }
  };

  const resetAll = () => {
    setCreatedProfile(null);
    setResubmittingProfile(null);
    setDirection(-1);
    setStep(0);
    setStudentForm(INITIAL_STUDENT_FORM);
    setTeacherForm(INITIAL_TEACHER_FORM);
    setPassword("");
    setConfirmPassword("");
    setAgreedPolicy(false);
    setEmailVerified(false);
    setPhoneVerified(false);
    setErrorMsg("");
  };

  const activeDept = departments.find(
    (d) =>
      d.id ===
      (createdProfile?.department_id ||
        (role === "student" ? studentForm.deptId : teacherForm.deptId))
  );
  const currentPhotoUrl =
    role === "student" ? studentForm.photoUrl : teacherForm.photoUrl;
  const activeProgram =
    role === "student" ? selectedStudentProgram : selectedTeacherProgram;
  const stepMeta = getStepMeta(step, role, branding, activeProgram);
  const progressPct = Math.round(((step + 1) / (totalFormSteps + 1)) * 100);

  const enabledProgramSummary = useMemo(() => {
    if (enabledPrograms.length === 0) return "Student admission & digital ID.";
    const labels = enabledPrograms.map((p) => p.short_label);
    return `${labels.slice(0, 3).join(", ")}${labels.length > 3 ? ` +${labels.length - 3} more` : ""} admission.`;
  }, [enabledPrograms]);

  return (
    <div className="min-h-dvh flex flex-col bg-canvas text-fg px-4 py-5 sm:py-7">
      {/* Clean Minimal Top Bar (White-Label Branded) */}
      <header className="w-full max-w-[540px] mx-auto flex items-center justify-between gap-3 print:hidden">
        <Link
          href="/"
          className="inline-flex items-center gap-2.5 min-h-[44px] min-w-0 group"
        >
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={branding.logoUrl || "/images/unicampus_logo.png"}
            alt={branding.name}
            className="w-8 h-8 rounded-xl object-contain shrink-0"
          />
          <span className="font-semibold text-base text-fg tracking-tight truncate">
            {branding.name}
          </span>
        </Link>

        <div className="flex items-center gap-2 shrink-0">
          {!createdProfile && (
            <button
              type="button"
              onClick={() => {
                setViewMode((prev) =>
                  prev === "register" ? "status" : "register"
                );
                setErrorMsg("");
              }}
              className={`h-11 px-3.5 rounded-xl border text-[13px] font-semibold inline-flex items-center gap-1.5 transition-colors cursor-pointer shrink-0 whitespace-nowrap ${
                viewMode === "status"
                  ? "bg-brand-soft border-brand text-brand"
                  : "bg-surface border-line text-fg-muted hover:text-fg hover:border-line-strong"
              }`}
            >
              <FileSearch className="w-4 h-4" />
              <span>
                {viewMode === "status" ? "New Application" : "Check Status"}
              </span>
            </button>
          )}
          <div className="h-11 w-11 rounded-xl bg-surface border border-line flex items-center justify-center">
            <ThemeToggle />
          </div>
        </div>
      </header>

      {/* Main Centered Onboarding Card */}
      <main
        className={`w-full ${
          createdProfile ? "max-w-[780px]" : "max-w-[540px]"
        } mx-auto flex-1 flex flex-col justify-center py-6`}
      >
        {viewMode === "status" && !createdProfile ? (
          <div className="p-6 sm:p-8 rounded-[20px] bg-surface border border-line shadow-sm">
            <ApplicationStatusPanel
              departments={departments}
              onStartReapply={handleStartReapply}
              onBackToRegister={() => setViewMode("register")}
            />
          </div>
        ) : createdProfile ? (
          /* Success Screen + Printable Official Academic ID Card */
          <div className="p-6 sm:p-8 rounded-[20px] bg-surface border border-line shadow-sm space-y-6">
            <div className="text-center space-y-2 print:hidden">
              <CampusLottie
                name="rocket"
                className="w-28 h-28 mx-auto"
                ariaLabel="Application submitted celebration"
              />
              <div className="inline-flex items-center gap-1.5 px-3 py-1 rounded-full bg-success-light text-success text-xs font-semibold">
                <CheckCircle2 className="w-3.5 h-3.5" />
                <span>Application Submitted</span>
              </div>
              <h1 className="text-2xl font-semibold tracking-tight text-fg">
                Welcome to {branding.name}!
              </h1>
              <p className="text-xs sm:text-sm text-fg-muted max-w-md mx-auto">
                Your Academic ID has been generated automatically. Once Academic Administration verifies your dossier, you can sign in immediately.
              </p>
            </div>

            <AcademicIdCard
              role={createdProfile.role === "teacher" ? "teacher" : "student"}
              academicId={
                createdProfile.student_id ||
                createdProfile.teacher_code ||
                "PENDING-ID"
              }
              fullName={createdProfile.full_name}
              departmentName={
                createdProfile.department_name ||
                activeDept?.name ||
                "General Academic Unit"
              }
              departmentCode={activeDept?.code || branding.shortName}
              photoUrl={createdProfile.avatar_url}
              semesterName={createdProfile.semester_name}
              designation={createdProfile.teacher_qualifications?.designation}
              bloodGroup={createdProfile.blood_group}
              phone={createdProfile.phone}
              emergencyPhone={createdProfile.emergency_phone}
              dateOfBirth={createdProfile.date_of_birth}
              showPrintButton
            />

            <div className="flex items-start gap-2.5 p-3.5 rounded-xl bg-warning-light border border-warning/25 text-xs text-fg print:hidden">
              <Clock className="w-4 h-4 text-warning shrink-0 mt-0.5" />
              <div>
                <span className="font-semibold">Status: Pending Verification</span>
                <p className="text-fg-muted mt-0.5">
                  You can track approval or re-apply anytime using{" "}
                  <span className="font-medium text-fg">Check Status</span>.
                </p>
              </div>
            </div>

            <div className="flex flex-col sm:flex-row gap-2.5 print:hidden">
              <Link
                href="/login"
                className={buttonVariants({
                  variant: "primary",
                  size: "lg",
                  fullWidth: true,
                })}
              >
                Go to Sign In
              </Link>
              <Button variant="secondary" size="lg" fullWidth onClick={resetAll}>
                New Application
              </Button>
            </div>
          </div>
        ) : (
          /* Progressive Micro-Step Card */
          <div className="rounded-[20px] bg-surface border border-line overflow-hidden">
            {/* Thin Top Progress Bar */}
            <div className="h-1 w-full bg-line/70">
              <div
                className="h-full bg-brand transition-[width] duration-200 ease-out"
                style={{ width: `${progressPct}%` }}
              />
            </div>

            <div className="p-6 sm:p-8 space-y-5">
              {/* Top Step Navigation Bar */}
              <div className="flex items-center justify-between min-h-[36px]">
                {step > 0 ? (
                  <button
                    type="button"
                    aria-label="Go back"
                    onClick={() => {
                      setErrorMsg("");
                      goToStep(Math.max(0, step - 1));
                    }}
                    className="w-10 h-10 sm:w-11 sm:h-11 rounded-full bg-surface-2 border border-line hover:border-brand/50 text-fg inline-flex items-center justify-center transition-colors cursor-pointer"
                  >
                    <ArrowLeft className="w-4 h-4" />
                  </button>
                ) : (
                  <span className="text-xs font-semibold tracking-wide text-brand">
                    Admissions &amp; Onboarding
                  </span>
                )}

                <span className="text-xs font-medium text-fg-muted tabular-nums">
                  Step {step + 1} of {totalFormSteps + 1}
                </span>
              </div>

              {/* Re-Apply Banner */}
              {resubmittingProfile && (
                <div className="p-3 rounded-xl bg-warning-light border border-warning/25 text-xs flex items-start gap-2.5">
                  <ShieldAlert className="w-4 h-4 text-warning shrink-0 mt-0.5" />
                  <div className="space-y-0.5 min-w-0">
                    <div className="font-semibold text-fg">
                      Updating Rejected Application (
                      {resubmittingProfile.student_id ||
                        resubmittingProfile.teacher_code}
                      )
                    </div>
                    {resubmittingProfile.rejection_reason && (
                      <p className="text-fg-muted">
                        Admin Note: &ldquo;{resubmittingProfile.rejection_reason}
                        &rdquo;
                      </p>
                    )}
                  </div>
                </div>
              )}

              {/* Contextual Lottie + Conversational Heading */}
              <div className="text-center space-y-1.5">
                <CampusLottie
                  name={stepMeta.animation}
                  className="w-24 h-24 mx-auto"
                />
                <h1 className="text-xl sm:text-2xl font-semibold text-fg tracking-tight">
                  {stepMeta.title}
                </h1>
                <p className="text-[13px] sm:text-sm text-fg-muted">
                  {stepMeta.subtitle}
                </p>
              </div>

              {/* Animated Step Body (Directional + Reduced-Motion Aware) */}
              <form onSubmit={handleSubmit} className="space-y-5">
                <AnimatePresence mode="wait" initial={false}>
                  <motion.div
                    key={`${role}-${step}`}
                    initial={
                      prefersReducedMotion
                        ? { opacity: 0 }
                        : { opacity: 0, x: direction * 12 }
                    }
                    animate={{ opacity: 1, x: 0 }}
                    exit={
                      prefersReducedMotion
                        ? { opacity: 0 }
                        : { opacity: 0, x: direction * -12 }
                    }
                    transition={{
                      duration: prefersReducedMotion ? 0.08 : 0.16,
                      ease: "easeOut",
                    }}
                  >
                    {step === 0 ? (
                      /* Step 0: Cohesive Visual Role Picker */
                      <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5 pt-1">
                        <button
                          type="button"
                          onClick={() => {
                            setRole("student");
                            setErrorMsg("");
                            goToStep(1);
                          }}
                          className="group p-5 rounded-2xl bg-surface border border-line hover:border-brand hover:bg-brand-soft/30 text-left flex flex-col gap-4 transition-colors cursor-pointer"
                        >
                          <div className="flex items-center justify-between w-full">
                            <div className="w-11 h-11 rounded-xl bg-brand-soft text-brand flex items-center justify-center">
                              <GraduationCap className="w-5 h-5" />
                            </div>
                            <ArrowRight className="w-4 h-4 text-fg-muted group-hover:text-brand group-hover:translate-x-0.5 transition-transform" />
                          </div>
                          <div>
                            <div className="text-[15px] font-semibold text-fg">
                              I&apos;m a Student
                            </div>
                            <p className="text-[13px] text-fg-muted mt-1 leading-snug">
                              {enabledProgramSummary}
                            </p>
                          </div>
                        </button>

                        <button
                          type="button"
                          onClick={() => {
                            setRole("teacher");
                            setErrorMsg("");
                            goToStep(1);
                          }}
                          className="group p-5 rounded-2xl bg-surface border border-line hover:border-brand hover:bg-brand-soft/30 text-left flex flex-col gap-4 transition-colors cursor-pointer"
                        >
                          <div className="flex items-center justify-between w-full">
                            <div className="w-11 h-11 rounded-xl bg-brand-soft text-brand flex items-center justify-center">
                              <Briefcase className="w-5 h-5" />
                            </div>
                            <ArrowRight className="w-4 h-4 text-fg-muted group-hover:text-brand group-hover:translate-x-0.5 transition-transform" />
                          </div>
                          <div>
                            <div className="text-[15px] font-semibold text-fg">
                              I&apos;m {institutionTerms.facultyLabel}
                            </div>
                            <p className="text-[13px] text-fg-muted mt-1 leading-snug">
                              Teaching appointment &amp; digital ID card.
                            </p>
                          </div>
                        </button>
                      </div>
                    ) : step === 2 ? (
                      <ContactVerificationStep
                        email={
                          role === "student"
                            ? studentForm.email
                            : teacherForm.email
                        }
                        phone={
                          role === "student"
                            ? `${studentForm.countryCode}${studentForm.phone.trim().replace(/^0+/, "")}`
                            : `${teacherForm.countryCode}${teacherForm.phone.trim().replace(/^0+/, "")}`
                        }
                        emailVerified={emailVerified}
                        phoneVerified={phoneVerified}
                        onPhoneSmsUnavailable={() => {
                          setPhoneSmsSkipped(true);
                          setErrorMsg("");
                        }}
                        onEmailVerified={() => {
                          setEmailVerified(true);
                          setErrorMsg("");
                        }}
                        onPhoneVerified={() => {
                          setPhoneVerified(true);
                          setErrorMsg("");
                        }}
                      />
                    ) : step >= 1 && step < totalFormSteps ? (
                      role === "student" ? (
                        <StudentRegistrationSteps
                          step={step >= 3 ? step - 1 : step}
                          form={studentForm}
                          onChange={updateStudent}
                          onFileSelect={handleFileSelect}
                          departments={departments}
                          enabledPrograms={enabledPrograms}
                          selectedProgram={selectedStudentProgram}
                          onSelectProgram={handleSelectStudentProgram}
                          hideEmailField={isGoogleOAuth}
                          onTabControllerChange={handleTabControllerChange}
                        />
                      ) : (
                        <TeacherRegistrationSteps
                          step={step >= 3 ? step - 1 : step}
                          form={teacherForm}
                          onChange={updateTeacher}
                          onFileSelect={handleFileSelect}
                          departments={departments}
                          enabledPrograms={enabledPrograms}
                          selectedProgram={selectedTeacherProgram}
                          onSelectProgram={handleSelectTeacherProgram}
                          hideEmailField={isGoogleOAuth}
                          onTabControllerChange={handleTabControllerChange}
                        />
                      )
                    ) : (
                      /* Final Step: Optional Photo + Password + Policy */
                      <div className="space-y-4">
                        <div className="flex items-center gap-4 p-3.5 rounded-xl bg-surface-2 border border-line">
                          <div className="w-16 h-16 rounded-full bg-surface border border-line overflow-hidden flex items-center justify-center shrink-0">
                            {currentPhotoUrl ? (
                              // eslint-disable-next-line @next/next/no-img-element
                              <img
                                src={currentPhotoUrl}
                                alt="Profile preview"
                                className="w-full h-full object-cover"
                              />
                            ) : (
                              <Camera className="w-5 h-5 text-fg-muted" />
                            )}
                          </div>
                          <div className="flex-1 min-w-0 space-y-1">
                            <div className="text-xs font-semibold text-fg">
                              ID Card Photo{" "}
                              <span className="text-fg-muted font-normal">
                                (Optional)
                              </span>
                            </div>
                            <p className="text-xs text-fg-muted">
                              Front-facing JPG/PNG printed on your digital ID card.
                            </p>
                            <label className="inline-flex items-center gap-1.5 min-h-[36px] px-2.5 py-1 rounded-lg bg-surface border border-line hover:border-brand text-xs font-semibold text-fg cursor-pointer transition-colors">
                              <Upload className="w-3.5 h-3.5 text-brand" />
                              <span>
                                {currentPhotoUrl
                                  ? "Change Photo"
                                  : "Upload Photo"}
                              </span>
                              <input
                                type="file"
                                accept="image/*"
                                onChange={handlePhotoUpload}
                                className="hidden"
                              />
                            </label>
                          </div>
                        </div>

                        {resubmittingProfile ? (
                          <div className="p-3.5 rounded-xl bg-brand-soft/50 border border-brand/25 text-xs text-fg">
                            <span className="font-semibold text-brand">
                              Account Credentials Preserved
                            </span>
                            <p className="text-fg-muted mt-0.5">
                              Your existing account login will remain active once your updated application is verified.
                            </p>
                          </div>
                        ) : !isGoogleOAuth ? (
                          <>
                            <div>
                              <div className="flex items-center justify-between mb-1.5">
                                <label
                                  htmlFor="reg-password"
                                  className="text-xs font-semibold text-fg"
                                >
                                  Create Password *
                                </label>
                                {password.length > 0 && (
                                  <span
                                    className={`text-xs font-semibold ${
                                      password.length >= 10 &&
                                      /[0-9]/.test(password)
                                        ? "text-success"
                                        : password.length >= 6
                                          ? "text-warning"
                                          : "text-danger"
                                    }`}
                                  >
                                    {password.length >= 10 &&
                                    /[0-9]/.test(password)
                                      ? "Strong"
                                      : password.length >= 6
                                        ? "Fair"
                                        : "Too short"}
                                  </span>
                                )}
                              </div>
                              <div className="relative">
                                <input
                                  id="reg-password"
                                  type={showPassword ? "text" : "password"}
                                  required
                                  value={password}
                                  onChange={(e) => setPassword(e.target.value)}
                                  placeholder="Minimum 6 characters"
                                  className="w-full h-11 pl-3.5 pr-11 rounded-xl bg-surface border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors"
                                />
                                <button
                                  type="button"
                                  onClick={() =>
                                    setShowPassword((prev) => !prev)
                                  }
                                  className="absolute right-0 top-1/2 -translate-y-1/2 min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-fg cursor-pointer"
                                  aria-label={
                                    showPassword
                                      ? "Hide password"
                                      : "Show password"
                                  }
                                >
                                  {showPassword ? (
                                    <EyeOff className="w-4 h-4" />
                                  ) : (
                                    <Eye className="w-4 h-4" />
                                  )}
                                </button>
                              </div>
                            </div>

                            <div>
                              <label
                                htmlFor="reg-confirm-password"
                                className="text-xs font-semibold text-fg block mb-1.5"
                              >
                                Confirm Password *
                              </label>
                              <input
                                id="reg-confirm-password"
                                type={showPassword ? "text" : "password"}
                                required
                                value={confirmPassword}
                                onChange={(e) =>
                                  setConfirmPassword(e.target.value)
                                }
                                placeholder="Re-enter your password"
                                className="w-full h-11 px-3.5 rounded-xl bg-surface border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors"
                              />
                              {confirmPassword.length > 0 &&
                                password !== confirmPassword && (
                                  <p className="text-xs text-danger mt-1">
                                    Passwords do not match yet.
                                  </p>
                                )}
                            </div>
                          </>
                        ) : (
                          <div className="space-y-3">
                            <div className="p-3.5 rounded-xl bg-success-light/60 border border-success/30 text-xs text-fg">
                              <span className="font-semibold text-success">
                                Google Authentication Linked
                              </span>
                              <p className="text-fg-muted mt-0.5">
                                You can submit now and sign in with Google, or optionally set a password for email sign-in.
                              </p>
                            </div>

                            <label className="inline-flex items-center gap-2 text-xs font-medium text-fg cursor-pointer select-none min-h-[36px]">
                              <input
                                type="checkbox"
                                checked={setOAuthPassword}
                                onChange={(e) => {
                                  setSetOAuthPassword(e.target.checked);
                                  if (!e.target.checked) {
                                    setPassword("");
                                    setConfirmPassword("");
                                  }
                                }}
                                className="w-4 h-4 rounded accent-[var(--brand)] border-line cursor-pointer"
                              />
                              <span>Set a password for email sign-in (Optional)</span>
                            </label>

                            <Collapse
                              open={setOAuthPassword}
                              suppressStackMargin
                              spacingClassName="space-y-3"
                            >
                              <div>
                                <label
                                  htmlFor="reg-oauth-password"
                                  className="text-xs font-semibold text-fg block mb-1.5"
                                >
                                  Create Password
                                </label>
                                <div className="relative">
                                  <input
                                    id="reg-oauth-password"
                                    type={showPassword ? "text" : "password"}
                                    value={password}
                                    onChange={(e) => setPassword(e.target.value)}
                                    placeholder="Minimum 8 characters"
                                    className="w-full h-11 pl-3.5 pr-11 rounded-xl bg-surface border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors"
                                  />
                                  <button
                                    type="button"
                                    onClick={() => setShowPassword((prev) => !prev)}
                                    className="absolute right-0 top-1/2 -translate-y-1/2 min-w-[44px] min-h-[44px] flex items-center justify-center text-fg-muted hover:text-fg cursor-pointer"
                                    aria-label={showPassword ? "Hide password" : "Show password"}
                                  >
                                    {showPassword ? (
                                      <EyeOff className="w-4 h-4" />
                                    ) : (
                                      <Eye className="w-4 h-4" />
                                    )}
                                  </button>
                                </div>
                                <ul className="mt-2 space-y-1 text-xs">
                                  {[
                                    { label: "At least 8 characters", ok: password.length >= 8 },
                                    { label: "Contains an uppercase letter", ok: /[A-Z]/.test(password) },
                                    { label: "Contains a lowercase letter", ok: /[a-z]/.test(password) },
                                    { label: "Contains a number", ok: /\d/.test(password) },
                                  ].map((rule) => (
                                    <li
                                      key={rule.label}
                                      className={`flex items-center gap-1.5 ${
                                        rule.ok ? "text-success" : "text-fg-muted"
                                      }`}
                                    >
                                      <CheckCircle2 className="w-3.5 h-3.5 shrink-0" />
                                      <span>{rule.label}</span>
                                    </li>
                                  ))}
                                </ul>
                              </div>

                              <div>
                                <label
                                  htmlFor="reg-oauth-confirm-password"
                                  className="text-xs font-semibold text-fg block mb-1.5"
                                >
                                  Confirm Password
                                </label>
                                <input
                                  id="reg-oauth-confirm-password"
                                  type={showPassword ? "text" : "password"}
                                  value={confirmPassword}
                                  onChange={(e) => setConfirmPassword(e.target.value)}
                                  placeholder="Re-enter your password"
                                  className="w-full h-11 px-3.5 rounded-xl bg-surface border border-line text-sm text-fg placeholder:text-fg-subtle focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors"
                                />
                                {confirmPassword.length > 0 &&
                                  password !== confirmPassword && (
                                    <p className="text-xs text-danger mt-1">
                                      Passwords do not match yet.
                                    </p>
                                  )}
                              </div>
                            </Collapse>
                          </div>
                        )}

                        <label className="flex items-start gap-2.5 text-xs text-fg-muted cursor-pointer select-none pt-1">
                          <input
                            type="checkbox"
                            checked={agreedPolicy}
                            onChange={(e) => setAgreedPolicy(e.target.checked)}
                            className="w-4 h-4 mt-0.5 rounded accent-[var(--brand)] border-line cursor-pointer shrink-0"
                          />
                          <span>
                            I confirm all personal, guardian, and academic credentials are accurate and match my official documents.
                          </span>
                        </label>
                      </div>
                    )}
                  </motion.div>
                </AnimatePresence>

                {/* Inline Validation Error */}
                <Collapse
                  open={Boolean(errorMsg)}
                  suppressStackMargin
                  spacingClassName="pt-3"
                >
                  <div
                    role="alert"
                    aria-live="polite"
                    className="p-3 rounded-xl bg-danger-light border border-danger/25 text-xs text-danger font-medium leading-relaxed"
                  >
                    {errorMsg}
                  </div>
                </Collapse>

                {/* Primary CTA (hidden on Step 0 since tapping either card advances immediately) */}
                {step > 0 && (
                  <Button
                    type="submit"
                    variant="primary"
                    size="lg"
                    fullWidth
                    loading={isSubmitting}
                    disabled={isSubmitting}
                    rightIcon={<ArrowRight className="w-4 h-4" />}
                  >
                    {step < totalFormSteps
                      ? step !== 2 && hasNextSubTab
                        ? "Next"
                        : "Continue"
                      : isSubmitting
                        ? "Submitting..."
                        : resubmittingProfile
                          ? "Re-Submit Application"
                          : "Submit Application"}
                  </Button>
                )}
              </form>
            </div>
          </div>
        )}

        {/* Minimal Footer anchored directly below the card */}
        <footer className="w-full text-center text-[13px] text-fg-muted mt-6 print:hidden">
          Already have an account?{" "}
          <Link
            href="/login"
            className="font-semibold text-brand hover:underline"
          >
            Sign in
          </Link>
        </footer>
      </main>
    </div>
  );
}
