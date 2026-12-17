"use client";

import { useState, useMemo, useCallback, useEffect } from "react";
import Link from "next/link";
import {
  Building2,
  Search,
  Plus,
  Users,
  GraduationCap,
  BookOpen,
  X,
  Download,
  ShieldCheck,
  Layers,
} from "lucide-react";
import {
  ALL_ORDINAL_SEMESTERS,
  clampProgramSemesters,
  formatProgramDuration,
  getOrdinalSemesterName,
  getSemesterIndex,
} from "@/lib/canonicalCampus";
import {
  resolveEffectiveAdvisingState,
  resolveEffectiveBillingModel,
} from "@/lib/academicPrograms";
import {
  getInstitutionBranding,
  isSchoolOrCollegeTier,
  resolveInstitutionTerminology,
} from "@/lib/programTerminology";
import { readAdminSettings } from "@/lib/adminSettings";
import type {
  AcademicProgram,
  DepartmentBillingModel,
  DepartmentCreditMode,
  SubjectCreditMode,
} from "@/types/admin";
import {
  DEPARTMENTS,
  type DepartmentData,
} from "@/components/admin/departments/departmentsData";
import { DepartmentCard } from "@/components/admin/departments/DepartmentCard";
import { DepartmentModals } from "@/components/admin/departments/DepartmentModals";
import { SectionsManagerModal } from "@/components/admin/departments/SectionsManagerModal";
import { bdEducationService } from "@/lib/services/bdEducationService";
import { DepartmentCardsSkeleton } from "@/components/ui/Skeleton";
import { Toast } from "@/components/ui";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import { useAdminAuth } from "@/context/AdminAuthContext";

function resolveSemesterName(
  semesterId: string,
  semestersMap: Map<string, string>,
  termLabels?: readonly string[]
): string {
  if (semestersMap.has(semesterId)) {
    return semestersMap.get(semesterId)!;
  }
  const match = semesterId.match(/-(\d+)$/);
  if (match) {
    const idx = parseInt(match[1], 10);
    if (termLabels && idx >= 1 && idx <= termLabels.length) {
      return termLabels[idx - 1];
    }
    if (idx >= 1 && idx <= ALL_ORDINAL_SEMESTERS.length) {
      return getOrdinalSemesterName(idx);
    }
  }
  return termLabels?.[0] || "1st Semester";
}

export default function AdminDepartmentsPage() {
  const { isDeptAdmin, currentUser, isDemoMode } = useAdminAuth();
  const [departments, setDepartments] = useState<DepartmentData[]>([]);
  const [enabledPrograms, setEnabledPrograms] = useState<AcademicProgram[]>([]);
  const [activeProgramFilter, setActiveProgramFilter] = useState<string>("all");
  const [isHydrating, setIsHydrating] = useState(true);
  const [totalStudentCount, setTotalStudentCount] = useState(0);
  const [totalSubjectCount, setTotalSubjectCount] = useState(0);
  const [allFaculty, setAllFaculty] = useState<
    { id: string; name: string; departmentId: string; code?: string | null }[]
  >([]);
  const [searchFilter, setSearchFilter] = useState("");

  // Modals & Drawers
  const [isAddModalOpen, setIsAddModalOpen] = useState(false);
  const [selectedRosterDeptId, setSelectedRosterDeptId] = useState<string | null>(
    null
  );
  const [selectedCurriculumDeptId, setSelectedCurriculumDeptId] = useState<
    string | null
  >(null);
  const [selectedSectionsDeptId, setSelectedSectionsDeptId] = useState<
    string | null
  >(null);
  const [selectedSettingsDeptId, setSelectedSettingsDeptId] = useState<
    string | null
  >(null);
  const [toastMessage, setToastMessage] = useState<string | null>(null);

  const selectedRosterDept = useMemo(
    () => departments.find((d) => d.id === selectedRosterDeptId) ?? null,
    [departments, selectedRosterDeptId]
  );
  const selectedCurriculumDept = useMemo(
    () => departments.find((d) => d.id === selectedCurriculumDeptId) ?? null,
    [departments, selectedCurriculumDeptId]
  );
  const selectedSectionsDept = useMemo(
    () => departments.find((d) => d.id === selectedSectionsDeptId) ?? null,
    [departments, selectedSectionsDeptId]
  );
  const selectedSettingsDept = useMemo(
    () => departments.find((d) => d.id === selectedSettingsDeptId) ?? null,
    [departments, selectedSettingsDeptId]
  );

  // New Unit Form State
  const [newDeptName, setNewDeptName] = useState("");
  const [newDeptCode, setNewDeptCode] = useState("");
  const [newDeptCodeNum, setNewDeptCodeNum] = useState("");
  const [newDeptHod, setNewDeptHod] = useState("");
  const [newDeptOffice, setNewDeptOffice] = useState("");
  const [newDeptCapacity, setNewDeptCapacity] = useState("500");
  const [newDeptFacultyCount, setNewDeptFacultyCount] = useState("20");
  const [newDeptSemesterCount, setNewDeptSemesterCount] = useState("8");
  const [newDeptProgramId, setNewDeptProgramId] = useState("");
  const [newDeptCreditMode, setNewDeptCreditMode] =
    useState<DepartmentCreditMode>("inherit");
  const [newDeptBillingModel, setNewDeptBillingModel] =
    useState<DepartmentBillingModel>("inherit");

  const showToast = useCallback((msg: string) => {
    setToastMessage(msg);
  }, []);

  const terminology = useMemo(
    () => resolveInstitutionTerminology(enabledPrograms),
    [enabledPrograms]
  );

  const loadDepartmentsData = useCallback(() => {
    const allPrograms = adminService.getPrograms();
    const activeProgramsList = allPrograms.filter((p) => p.is_enabled);
    const programsByIdOrSlug = new Map<string, AcademicProgram>();
    for (const p of allPrograms) {
      programsByIdOrSlug.set(p.id, p);
      programsByIdOrSlug.set(p.slug, p);
    }

    setEnabledPrograms(activeProgramsList);
    setNewDeptProgramId((prev) =>
      prev && activeProgramsList.some((p) => p.id === prev)
        ? prev
        : activeProgramsList[0]?.id || ""
    );

    const storedDepts = adminService.getDepartments();
    const storedSubjects = adminService.getSubjects();
    const storedSemesters = adminService.getSemesters();
    const storedProfiles = adminService.getProfiles();
    const semestersMap = new Map(storedSemesters.map((sem) => [sem.id, sem.name]));
    const hasUnscopedDeptAdmin = isDeptAdmin && !currentUser?.department_id;
    const deptScopeId = isDeptAdmin ? currentUser?.department_id || null : null;
    const scopedProfiles = hasUnscopedDeptAdmin
      ? []
      : deptScopeId
      ? storedProfiles.filter((p) => p.department_id === deptScopeId)
      : storedProfiles;
    const scopedSubjects = hasUnscopedDeptAdmin
      ? []
      : deptScopeId
      ? storedSubjects.filter((s) => s.department_id === deptScopeId)
      : storedSubjects;

    setTotalStudentCount(
      scopedProfiles.filter((p) => p.role === "student").length
    );
    setTotalSubjectCount(scopedSubjects.length);

    setAllFaculty(
      scopedProfiles
        .filter((p) => p.role === "teacher")
        .map((p) => ({
          id: p.id,
          name: p.full_name,
          departmentId: p.department_id,
          code: p.teacher_code,
        }))
    );

    const combined: DepartmentData[] = storedDepts.map((d) => {
      const existing = DEPARTMENTS.find((base) => base.id === d.id);
      const inferProgram = (): AcademicProgram | undefined => {
        if (d.program_id && programsByIdOrSlug.has(d.program_id)) {
          return programsByIdOrSlug.get(d.program_id);
        }
        const codeUpper = (d.code || "").toUpperCase();
        const hay = `${d.name || ""} ${d.faculty || ""}`.toLowerCase();
        if (codeUpper === "PRI" || hay.includes("primary") || hay.includes("play")) {
          return programsByIdOrSlug.get("primary");
        }
        if (
          codeUpper === "JSC" ||
          codeUpper.startsWith("SSC") ||
          hay.includes("secondary") ||
          hay.includes("class 6") ||
          hay.includes("class 9")
        ) {
          return programsByIdOrSlug.get("secondary_ssc");
        }
        if (codeUpper.startsWith("HSC") || hay.includes("higher secondary")) {
          return programsByIdOrSlug.get("hsc");
        }
        if (
          codeUpper.startsWith("MSC") ||
          codeUpper.startsWith("MBA") ||
          hay.includes("postgraduate") ||
          hay.includes("master")
        ) {
          return programsByIdOrSlug.get("postgraduate");
        }
        return programsByIdOrSlug.get("undergraduate");
      };
      const parentProgram = inferProgram();
      const rawTermLabels = adminService.getDepartmentTermLabels(d.id);
      const termLabels =
        parentProgram &&
        parentProgram.term_type !== "semester" &&
        parentProgram.term_labels.length > 0
          ? parentProgram.term_labels
          : rawTermLabels;

      const deptFaculty = storedProfiles
        .filter((p) => p.role === "teacher" && p.department_id === d.id)
        .map((p) => ({
          id: p.id,
          name: p.full_name,
          designation: p.teacher_code
            ? `Faculty (${p.teacher_code})`
            : "Faculty Member",
          office: existing?.office || "",
          email: p.email,
        }));

      const rawDeptSubjects = storedSubjects.filter(
        (s) => s.department_id === d.id
      );

      const deptSubjects = rawDeptSubjects
        .map((s) => ({
          id: s.id,
          code: s.code,
          title: s.title,
          credits: s.credit,
          type: (s.type || "Theory") as "Theory" | "Lab",
          semester: resolveSemesterName(s.semester_id, semestersMap, termLabels),
          semesterId: s.semester_id,
          creditMode: (s.credit_mode || "closed") as SubjectCreditMode,
          isOptionalSubject: Boolean(s.is_optional_subject ?? false),
          prerequisites: Array.isArray(s.prerequisites)
            ? s.prerequisites.map((code) => String(code).trim().toUpperCase()).filter(Boolean)
            : [],
          assignedTeacherId: s.assigned_teacher_id || null,
          assignedTeacherName: s.assigned_teacher_name || null,
        }))
        .sort((a, b) => {
          const semDiff =
            getSemesterIndex(a.semester, termLabels) -
            getSemesterIndex(b.semester, termLabels);
          if (semDiff !== 0) return semDiff;
          return a.code.localeCompare(b.code);
        });

      const advisingState = resolveEffectiveAdvisingState(
        parentProgram,
        d,
        rawDeptSubjects
      );
      const effectiveBilling = resolveEffectiveBillingModel(parentProgram, d);

      const initials =
        d.head_teacher_name
          ?.split(" ")
          .map((n) => n[0])
          .slice(0, 2)
          .join("")
          .toUpperCase() ||
        existing?.initials ||
        "HD";

      const deptStudentCount = storedProfiles.filter(
        (p) => p.role === "student" && p.department_id === d.id
      ).length;
      const effectiveStudents =
        !isDemoMode && supabaseSyncBridge.isLive()
          ? deptStudentCount
          : deptStudentCount || d.stats?.students || 0;
      const totalSemesters = adminService.getDepartmentSemesterCount(d.id);

      return {
        id: d.id,
        code: d.code,
        codeNumber: existing?.codeNumber || `CODE ${d.code}`,
        division:
          d.faculty || existing?.division || formatProgramDuration(totalSemesters),
        name: d.name,
        initials,
        hodName: d.head_teacher_name || d.dept_admin_name || "Unassigned",
        hodRole: "Head of Department",
        hodBadge: "HOD",
        headTeacherId: d.head_teacher_id,
        deptAdminId: d.dept_admin_id,
        deptAdminName: d.dept_admin_name,
        deptAdminEmail: d.dept_admin_email,
        office: d.office || existing?.office || "Academic Wing",
        totalStudents: effectiveStudents,
        totalFaculty: deptFaculty.length,
        totalSemesters,
        programId: parentProgram?.id ?? d.program_id ?? null,
        programName: parentProgram?.name,
        programShortLabel: parentProgram?.short_label,
        programTier: parentProgram?.tier_category,
        creditMode: d.credit_mode || "inherit",
        effectiveCreditMode: advisingState.effectiveMode,
        minCredits: d.min_credits ?? null,
        maxCredits: d.max_credits ?? null,
        billingModel: d.billing_model || "inherit",
        effectiveBillingModel: effectiveBilling,
        monthlyTuitionFee: d.monthly_tuition_fee ?? null,
        perCreditRate: d.per_credit_rate ?? null,
        baseTermFee: d.base_term_fee ?? null,
        termLabels,
        activePrograms: parentProgram
          ? [parentProgram.short_label]
          : existing?.activePrograms || [formatProgramDuration(totalSemesters)],
        status: d.status || ("Accredited • Active" as const),
        facultyList: deptFaculty,
        curriculumList: deptSubjects,
      };
    });

    setDepartments(hasUnscopedDeptAdmin ? [] : combined);
  }, [isDeptAdmin, isDemoMode, currentUser?.department_id]);

  useEffect(() => {
    queueMicrotask(() => {
      loadDepartmentsData();
    });
    void adminService
      .hydrateFromSupabase()
      .then((hydrated) => {
        if (hydrated) loadDepartmentsData();
      })
      .finally(() => {
        setIsHydrating(false);
      });
    void bdEducationService.hydrateFromSupabase();
    window.addEventListener("unicampus:departments-updated", loadDepartmentsData);
    window.addEventListener("unicampus:profiles-updated", loadDepartmentsData);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, loadDepartmentsData);
    return () => {
      window.removeEventListener(
        "unicampus:departments-updated",
        loadDepartmentsData
      );
      window.removeEventListener("unicampus:profiles-updated", loadDepartmentsData);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, loadDepartmentsData);
    };
  }, [loadDepartmentsData]);

  // Filter out units belonging to disabled programs (and scope strictly for Dept Admin)
  const visibleDepartments = useMemo(() => {
    const enabledIdSet = new Set(enabledPrograms.map((p) => p.id));
    const enabledSlugSet = new Set(enabledPrograms.map((p) => p.slug));
    return departments.filter((d) => {
      if (isDeptAdmin) {
        if (!currentUser?.department_id || d.id !== currentUser.department_id) {
          return false;
        }
      }
      if (!d.programId || enabledPrograms.length === 0) return true;
      return enabledIdSet.has(d.programId) || enabledSlugSet.has(d.programId);
    });
  }, [departments, enabledPrograms, isDeptAdmin, currentUser]);

  const filteredDepartments = useMemo(() => {
    let list = visibleDepartments;
    if (activeProgramFilter !== "all") {
      const targetProg = enabledPrograms.find(
        (p) => p.id === activeProgramFilter || p.slug === activeProgramFilter
      );
      list = list.filter(
        (d) =>
          d.programId === activeProgramFilter ||
          (targetProg &&
            (d.programId === targetProg.id || d.programId === targetProg.slug))
      );
    }

    if (!searchFilter.trim()) return list;
    const q = searchFilter.toLowerCase().trim();
    return list.filter(
      (d) =>
        d.name.toLowerCase().includes(q) ||
        d.code.toLowerCase().includes(q) ||
        d.codeNumber.toLowerCase().includes(q) ||
        d.hodName.toLowerCase().includes(q) ||
        d.division.toLowerCase().includes(q) ||
        (d.programShortLabel || "").toLowerCase().includes(q) ||
        d.activePrograms.some((p) => p.toLowerCase().includes(q))
    );
  }, [visibleDepartments, activeProgramFilter, enabledPrograms, searchFilter]);

  const handleCreateDepartment = (e: React.FormEvent) => {
    e.preventDefault();
    if (isDeptAdmin) return;
    if (!newDeptName.trim() || !newDeptCode.trim()) return;

    const pickedProgram = enabledPrograms.find((p) => p.id === newDeptProgramId);
    const semCount =
      pickedProgram && pickedProgram.term_type !== "semester"
        ? pickedProgram.term_labels.length
        : clampProgramSemesters(parseInt(newDeptSemesterCount, 10));

    const created = adminService.createDepartment({
      program_id: pickedProgram?.id ?? (newDeptProgramId || null),
      credit_mode: newDeptCreditMode,
      billing_model: newDeptBillingModel,
      name: newDeptName.trim(),
      code: newDeptCode.toUpperCase().trim(),
      head_teacher_id: null,
      head_teacher_name: newDeptHod.trim() || "Dean Appointee",
      office: newDeptOffice.trim() || "Academic Wing",
      status: "Accredited • Active",
      total_semesters: semCount,
      termLabels:
        pickedProgram && pickedProgram.term_type !== "semester"
          ? pickedProgram.term_labels
          : undefined,
      stats: {
        students: parseInt(newDeptCapacity, 10) || 0,
        teachers: parseInt(newDeptFacultyCount, 10) || 0,
        courses: 0,
      },
    });

    loadDepartmentsData();
    setIsAddModalOpen(false);
    setNewDeptName("");
    setNewDeptCode("");
    setNewDeptCodeNum("");
    setNewDeptHod("");
    setNewDeptOffice("");
    setNewDeptSemesterCount("8");
    setNewDeptCreditMode("inherit");
    setNewDeptBillingModel("inherit");
    setSelectedCurriculumDeptId(created.id);
    showToast(
      `Created ${created.name} (${created.code}). You can now add subjects per term.`
    );
  };

  const handleSaveSettings = (
    dept: DepartmentData,
    updates: {
      programId?: string | null;
      creditMode?: DepartmentCreditMode;
      minCredits?: number | null;
      maxCredits?: number | null;
      billingModel?: DepartmentBillingModel;
      monthlyTuitionFee?: number | null;
      perCreditRate?: number | null;
      baseTermFee?: number | null;
      hodName: string;
      headTeacherId?: string | null;
      office: string;
      status: "Accredited • Active" | "Pending Review";
      totalStudents: number;
      totalSemesters?: number;
      deptAdminName?: string;
      deptAdminEmail?: string;
    }
  ) => {
    adminService.updateDepartmentSettings(dept.id, {
      ...updates,
      isDeptAdminActor: isDeptAdmin,
    });
    loadDepartmentsData();
    setSelectedSettingsDeptId(null);
    showToast(
      `Saved governance, credit mode & billing configuration for ${dept.code}.`
    );
  };

  const handleUpdateSemesterCount = (deptId: string, totalSemesters: number) => {
    const dept = departments.find((d) => d.id === deptId);
    adminService.updateDepartmentSemesterCount(deptId, totalSemesters);
    loadDepartmentsData();
    showToast(
      `Updated ${dept?.code || "unit"} program to ${formatProgramDuration(
        totalSemesters
      )} across all portals.`
    );
  };

  const handleCreateSubject = (
    deptId: string,
    subject: {
      code: string;
      title: string;
      credit: number;
      type: "Theory" | "Lab";
      semester_name: string;
      credit_mode: SubjectCreditMode;
      is_optional_subject: boolean;
      prerequisites?: string[];
    }
  ) => {
    const dept = departments.find((d) => d.id === deptId);
    const deptSlug = (dept?.code || deptId.replace(/^dept-/, "")).toLowerCase();
    const semIndex = getSemesterIndex(subject.semester_name, dept?.termLabels);
    const normalizedCode = subject.code.trim().toUpperCase();

    const duplicate = dept?.curriculumList.some(
      (c) => c.code.toUpperCase() === normalizedCode
    );
    if (duplicate) {
      showToast(
        `Subject code ${normalizedCode} already exists in ${dept?.code}.`
      );
      return;
    }

    const matchedSemester = adminService
      .getSemesters(deptId)
      .find((s) => s.name === subject.semester_name || s.order_index === semIndex);

    adminService.createSubject({
      department_id: deptId,
      semester_id: matchedSemester?.id || `sem-${deptSlug}-${semIndex}`,
      semester_name: subject.semester_name,
      code: normalizedCode,
      title: subject.title.trim(),
      credit: subject.credit,
      type: subject.type,
      credit_mode: subject.credit_mode,
      is_optional_subject: subject.is_optional_subject,
      prerequisites: subject.prerequisites ?? [],
    });
    loadDepartmentsData();
    showToast(
      `Added ${normalizedCode} (${
        subject.credit_mode === "open" ? "Open Credit" : "Closed"
      }) to ${subject.semester_name}.`
    );
  };

  const handleUpdateSubjectPrerequisites = (
    subjectId: string,
    courseCode: string,
    prerequisites: string[]
  ) => {
    adminService.updateSubject(subjectId, { prerequisites });
    loadDepartmentsData();
    showToast(
      prerequisites.length > 0
        ? `Updated prerequisites for ${courseCode}: ${prerequisites.join(", ")}.`
        : `Cleared prerequisites for ${courseCode}.`
    );
  };

  const handleToggleSubjectCreditMode = (
    subjectId: string,
    nextMode: SubjectCreditMode,
    courseCode: string
  ) => {
    adminService.updateSubjectCreditMode(
      subjectId,
      nextMode,
      currentUser?.full_name || "Admin"
    );
    loadDepartmentsData();
    showToast(
      `Set ${courseCode} to ${
        nextMode === "open" ? "Open Credit (Advisable)" : "Closed Credit (Fixed)"
      }.`
    );
  };

  const handleExportCurriculumCsv = useCallback(() => {
    const headers = [
      "Program",
      "Unit Code",
      "Unit Name",
      "Term",
      "Course Code",
      "Course Title",
      "Credits",
      "Type",
      "Credit Mode",
      "Optional / 4th",
      "Assigned Instructor",
    ];
    const escape = (val: string | number | boolean | null | undefined) =>
      `"${String(val ?? "").replace(/"/g, '""')}"`;

    const rows: string[] = [];
    for (const d of visibleDepartments) {
      if (d.curriculumList.length === 0) {
        rows.push(
          [
            escape(d.programShortLabel || "General"),
            escape(d.code),
            escape(d.name),
            escape("—"),
            escape("—"),
            escape("No subjects configured"),
            escape(0),
            escape("—"),
            escape(d.effectiveCreditMode || "closed"),
            escape(false),
            escape("—"),
          ].join(",")
        );
      } else {
        for (const c of d.curriculumList) {
          rows.push(
            [
              escape(d.programShortLabel || "General"),
              escape(d.code),
              escape(d.name),
              escape(c.semester),
              escape(c.code),
              escape(c.title),
              escape(c.credits),
              escape(c.type),
              escape(c.creditMode || "closed"),
              escape(Boolean(c.isOptionalSubject)),
              escape(c.assignedTeacherName || "Unassigned"),
            ].join(",")
          );
        }
      }
    }

    const csv = [headers.join(","), ...rows].join("\r\n");
    const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `unicampus-curriculum-matrix-${new Date()
      .toISOString()
      .slice(0, 10)}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
    showToast("Downloaded complete Curriculum Matrix CSV report.");
  }, [visibleDepartments, showToast]);

  const handleDeleteSubject = (subjectId?: string, code?: string) => {
    if (subjectId) {
      adminService.deleteSubject(subjectId);
    }
    loadDepartmentsData();
    showToast(`Removed course ${code || ""} from syllabus.`);
  };

  const handleDeleteDepartment = (dept: DepartmentData) => {
    if (isDeptAdmin) return;
    adminService.deleteDepartment(dept.id, currentUser?.full_name || "Admin");
    setSelectedSettingsDeptId(null);
    loadDepartmentsData();
    showToast(`Deleted ${dept.name} (${dept.code}) and its curriculum.`);
  };

  const handleDeleteTerm = (deptId: string, termName: string) => {
    if (isDeptAdmin) return;
    adminService.deleteClassOrTerm(
      deptId,
      termName,
      currentUser?.full_name || "Admin"
    );
    loadDepartmentsData();
    showToast(`Removed ${termName} and its subjects.`);
  };

  const handleAssignSubjectTeacher = (
    subjectId: string,
    courseCode: string,
    teacherId: string | null,
    teacherName: string | null
  ) => {
    adminService.updateSubject(subjectId, {
      assigned_teacher_id: teacherId,
      assigned_teacher_name: teacherName,
    });
    if (teacherId) {
      adminService.assignCourseToTeacher(teacherId, courseCode);
    }
    loadDepartmentsData();
    showToast(
      teacherName
        ? `Assigned ${teacherName} to teach ${courseCode}.`
        : `Cleared instructor assignment for ${courseCode}.`
    );
  };

  const isSchoolOnlyMode = useMemo(
    () =>
      enabledPrograms.length > 0 &&
      enabledPrograms.every((p) => isSchoolOrCollegeTier(p.tier_category)),
    [enabledPrograms]
  );

  const visibleKpis = useMemo(() => {
    if (isDeptAdmin && !currentUser?.department_id) {
      return {
        units: 0,
        students: 0,
        teachers: 0,
        subjects: 0,
      };
    }
    const units = visibleDepartments.length;
    const students = visibleDepartments.reduce((sum, d) => sum + d.totalStudents, 0);
    const teachers = visibleDepartments.reduce((sum, d) => sum + d.totalFaculty, 0);
    const subjects = visibleDepartments.reduce(
      (sum, d) => sum + d.curriculumList.length,
      0
    );
    return {
      units,
      students: units > 0 ? students : totalStudentCount,
      teachers: units > 0 ? teachers : allFaculty.length,
      subjects: units > 0 ? subjects : totalSubjectCount,
    };
  }, [
    isDeptAdmin,
    currentUser?.department_id,
    visibleDepartments,
    totalStudentCount,
    allFaculty.length,
    totalSubjectCount,
  ]);

  const institutionBranding = useMemo(
    () => getInstitutionBranding(readAdminSettings()),
    []
  );

  return (
    <div className="w-full space-y-6 antialiased selection:bg-brand/30 pb-6">
      <Toast
        open={Boolean(toastMessage)}
        message={toastMessage ?? ""}
        tone="success"
        durationMs={3500}
        onClose={() => setToastMessage(null)}
      />

      {/* PAGE HEADER & SUMMARY ROW */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 pb-2 border-b border-line">
        <div>
          <h1 className="text-2xl sm:text-[28px] font-semibold tracking-tight text-fg leading-tight">
            {terminology.unitLabelPlural}
          </h1>
          <p className="text-xs sm:text-[13px] text-fg-muted mt-1 font-sans">
            {isSchoolOnlyMode
              ? "Configure wing leads, class groups, and subject syllabi across active school programs"
              : "Configure leadership, Open/Closed credit policies, and term-by-term syllabi across active programs"}
          </p>
        </div>

        {/* Right: Search filter input + Programs link + Primary button */}
        <div className="flex flex-wrap items-center gap-2.5 w-full sm:w-auto shrink-0">
          <div className="relative flex-1 sm:flex-initial min-w-0">
            <Search
              className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
              aria-hidden="true"
            />
            <input
              type="text"
              aria-label={`Search ${terminology.unitLabelPlural.toLowerCase()}`}
              value={searchFilter}
              onChange={(e) => setSearchFilter(e.target.value)}
              placeholder={
                isSchoolOnlyMode
                  ? "Search classes or leads..."
                  : "Search code or head..."
              }
              className="bg-surface text-fg placeholder:text-fg-muted text-xs pl-10 pr-8 h-11 rounded-xl border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none transition-colors w-full sm:w-56 font-sans"
            />
            {searchFilter && (
              <button
                type="button"
                aria-label="Clear filter"
                onClick={() => setSearchFilter("")}
                className="absolute right-3 top-1/2 -translate-y-1/2 text-fg-muted hover:text-fg cursor-pointer"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>

          {!isDeptAdmin && (
            <>
              <Link
                href="/admin/programs"
                className="h-11 px-3.5 rounded-xl bg-surface border border-line hover:border-brand/40 text-xs font-semibold text-fg inline-flex items-center gap-1.5 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand shrink-0 whitespace-nowrap"
              >
                <Layers className="w-3.5 h-3.5 text-brand" aria-hidden="true" />
                <span>Programs</span>
              </Link>
              <button
                type="button"
                onClick={() => setIsAddModalOpen(true)}
                className="h-11 flex items-center gap-2 px-4 rounded-xl bg-brand hover:bg-brand-hover text-on-brand transition-colors text-xs font-semibold cursor-pointer active:scale-[0.98] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand shrink-0 whitespace-nowrap"
              >
                <Plus className="w-4 h-4" aria-hidden="true" />
                <span>Add {terminology.unitLabel.split(" / ")[0]}</span>
              </button>
            </>
          )}
        </div>
      </div>

      {/* ENABLED-PROGRAM FILTER TABS */}
      {!isDeptAdmin && enabledPrograms.length > 1 && (
        <div
          role="tablist"
          aria-label="Filter units by enabled academic program"
          className="flex items-center gap-1.5 overflow-x-auto pb-1 [scrollbar-width:none]"
        >
          <button
            type="button"
            role="tab"
            aria-selected={activeProgramFilter === "all"}
            onClick={() => setActiveProgramFilter("all")}
            className={`min-h-[44px] px-3.5 py-1.5 rounded-xl text-xs font-semibold border transition-colors shrink-0 cursor-pointer inline-flex items-center gap-2 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
              activeProgramFilter === "all"
                ? "bg-brand text-on-brand border-brand"
                : "bg-surface text-fg-muted border-line hover:text-fg hover:border-brand/40"
            }`}
          >
            <span>All Programs</span>
            <span
              className={`px-1.5 py-0.5 rounded-md text-xs tabular-nums ${
                activeProgramFilter === "all"
                  ? "bg-on-brand/15 text-on-brand"
                  : "bg-surface-2 text-fg-muted"
              }`}
            >
              {visibleDepartments.length}
            </span>
          </button>

          {enabledPrograms.map((prog) => {
            const count = visibleDepartments.filter(
              (d) => d.programId === prog.id || d.programId === prog.slug
            ).length;
            const isActive = activeProgramFilter === prog.id;
            return (
              <button
                key={prog.id}
                type="button"
                role="tab"
                aria-selected={isActive}
                onClick={() => setActiveProgramFilter(prog.id)}
                className={`min-h-[44px] px-3.5 py-1.5 rounded-xl text-xs font-semibold border transition-colors shrink-0 cursor-pointer inline-flex items-center gap-2 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                  isActive
                    ? "bg-brand text-on-brand border-brand"
                    : "bg-surface text-fg-muted border-line hover:text-fg hover:border-brand/40"
                }`}
              >
                <span>{prog.short_label}</span>
                <span
                  className={`px-1.5 py-0.5 rounded-md text-xs tabular-nums ${
                    isActive
                      ? "bg-on-brand/15 text-on-brand"
                      : "bg-surface-2 text-fg-muted"
                  }`}
                >
                  {count}
                </span>
              </button>
            );
          })}
        </div>
      )}

      {/* QUICK KPI STATS STRIP */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="bg-surface border border-line rounded-2xl p-4 flex items-center justify-between gap-3">
          <div className="min-w-0">
            <div className="text-xs font-sans text-fg-muted">
              Active {terminology.unitLabelPlural}
            </div>
            <div className="text-2xl font-sans font-semibold text-fg mt-1 tabular-nums">
              {visibleKpis.units}
            </div>
          </div>
          <div className="w-10 h-10 rounded-xl bg-surface-2 border border-line flex items-center justify-center text-brand shrink-0">
            <Building2 className="w-5 h-5" aria-hidden="true" />
          </div>
        </div>

        <div className="bg-surface border border-line rounded-2xl p-4 flex items-center justify-between gap-3">
          <div className="min-w-0">
            <div className="text-xs font-sans text-fg-muted">
              Total Enrolled Students
            </div>
            <div className="text-2xl font-sans font-semibold text-fg mt-1 tabular-nums">
              {visibleKpis.students.toLocaleString()}
            </div>
          </div>
          <div className="w-10 h-10 rounded-xl bg-surface-2 border border-line flex items-center justify-center text-success shrink-0">
            <Users className="w-5 h-5" aria-hidden="true" />
          </div>
        </div>

        <div className="bg-surface border border-line rounded-2xl p-4 flex items-center justify-between gap-3">
          <div className="min-w-0">
            <div className="text-xs font-sans text-fg-muted">
              {terminology.facultyLabelPlural}
            </div>
            <div className="text-2xl font-sans font-semibold text-fg mt-1 tabular-nums">
              {visibleKpis.teachers.toLocaleString()}
            </div>
          </div>
          <div className="w-10 h-10 rounded-xl bg-surface-2 border border-line flex items-center justify-center text-brand shrink-0">
            <GraduationCap className="w-5 h-5" aria-hidden="true" />
          </div>
        </div>

        <div className="bg-surface border border-line rounded-2xl p-4 flex items-center justify-between gap-3">
          <div className="min-w-0">
            <div className="text-xs font-sans text-fg-muted">
              Curriculum {terminology.courseLabelPlural}
            </div>
            {visibleKpis.subjects > 0 ? (
              <div className="text-2xl font-sans font-semibold text-fg mt-1 tabular-nums">
                {visibleKpis.subjects.toLocaleString()}
              </div>
            ) : (
              <div className="text-sm font-sans font-semibold text-fg-muted mt-1.5">
                Ready to configure
              </div>
            )}
          </div>
          <div className="w-10 h-10 rounded-xl bg-surface-2 border border-line flex items-center justify-center text-brand shrink-0">
            <BookOpen className="w-5 h-5" aria-hidden="true" />
          </div>
        </div>
      </div>

      {/* DEPARTMENT CARD BENTO GRID */}
      {isHydrating && departments.length === 0 ? (
        <DepartmentCardsSkeleton count={2} />
      ) : filteredDepartments.length === 0 ? (
        <div className="p-10 rounded-2xl bg-surface border border-line text-center space-y-3">
          <div className="w-12 h-12 rounded-2xl bg-brand-soft text-brand flex items-center justify-center mx-auto">
            <Building2 className="w-6 h-6" aria-hidden="true" />
          </div>
          <div className="space-y-1">
            <h2 className="text-base font-semibold text-fg">
              No academic units found
            </h2>
            <p className="text-xs sm:text-sm text-fg-muted max-w-sm mx-auto">
              Create an academic unit or seed Bangladesh starter classes &amp; groups from the Programs Control Center.
            </p>
          </div>
          {!isDeptAdmin && (
            <div className="flex flex-wrap items-center justify-center gap-2.5 pt-1">
              <button
                type="button"
                onClick={() => setIsAddModalOpen(true)}
                className="inline-flex items-center gap-1.5 min-h-[44px] px-4 rounded-xl bg-brand text-on-brand text-xs font-semibold hover:bg-brand-hover transition-colors cursor-pointer"
              >
                <Plus className="w-4 h-4" aria-hidden="true" />
                <span>Create First Unit</span>
              </button>
              <Link
                href="/admin/programs"
                className="inline-flex items-center gap-1.5 min-h-[44px] px-4 rounded-xl bg-surface-2 border border-line text-fg text-xs font-semibold hover:border-brand/40 transition-colors"
              >
                <Layers className="w-4 h-4 text-brand" aria-hidden="true" />
                <span>Seed Starter Program</span>
              </Link>
            </div>
          )}
        </div>
      ) : (
        <div className="grid grid-cols-1 lg:grid-cols-2 gap-6 pt-1">
          {filteredDepartments.map((dept) => {
            const allowDeptModal =
              !isDeptAdmin ||
              (Boolean(currentUser?.department_id) && dept.id === currentUser?.department_id);
            return (
              <DepartmentCard
                key={dept.id}
                dept={dept}
                isSuperAdmin={!isDeptAdmin}
                onSelectRoster={(d) => {
                  if (allowDeptModal) setSelectedRosterDeptId(d.id);
                }}
                onSelectCurriculum={(d) => {
                  if (allowDeptModal) setSelectedCurriculumDeptId(d.id);
                }}
                onSelectSections={(d) => {
                  if (allowDeptModal) setSelectedSectionsDeptId(d.id);
                }}
                onSelectSettings={(d) => {
                  if (allowDeptModal) setSelectedSettingsDeptId(d.id);
                }}
                onAssignHod={(d) => {
                  if (!isDeptAdmin) setSelectedSettingsDeptId(d.id);
                }}
              />
            );
          })}
        </div>
      )}

      {/* BOTTOM ENTERPRISE AUDIT LEDGER */}
      <div className="flex flex-col sm:flex-row items-center justify-between text-xs text-fg-muted px-2 font-sans gap-2 pt-2 border-t border-line">
        <div>
          {institutionBranding.name} · Academic Registry · {enabledPrograms.length} Active{" "}
          {enabledPrograms.length === 1 ? "Program" : "Programs"}
        </div>
        <div className="flex flex-wrap items-center gap-3">
          {visibleDepartments.length > 0 && (
            <>
              <button
                type="button"
                onClick={handleExportCurriculumCsv}
                className="flex items-center gap-1 text-brand hover:underline cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded-md px-1"
              >
                <Download className="w-3 h-3" aria-hidden="true" />
                <span>Export Curriculum Matrix</span>
              </button>
              <span>•</span>
            </>
          )}
          <span className="flex items-center gap-1">
            <ShieldCheck className="w-3.5 h-3.5 text-success" aria-hidden="true" />
            <span>Live Supabase Registry</span>
          </span>
        </div>
      </div>

      <DepartmentModals
        isAddModalOpen={isAddModalOpen}
        onCloseAddModal={() => setIsAddModalOpen(false)}
        newDeptName={newDeptName}
        onNewDeptNameChange={setNewDeptName}
        newDeptCode={newDeptCode}
        onNewDeptCodeChange={setNewDeptCode}
        newDeptCodeNum={newDeptCodeNum}
        onNewDeptCodeNumChange={setNewDeptCodeNum}
        newDeptHod={newDeptHod}
        onNewDeptHodChange={setNewDeptHod}
        newDeptOffice={newDeptOffice}
        onNewDeptOfficeChange={setNewDeptOffice}
        newDeptCapacity={newDeptCapacity}
        onNewDeptCapacityChange={setNewDeptCapacity}
        newDeptFacultyCount={newDeptFacultyCount}
        onNewDeptFacultyCountChange={setNewDeptFacultyCount}
        newDeptSemesterCount={newDeptSemesterCount}
        onNewDeptSemesterCountChange={setNewDeptSemesterCount}
        newDeptProgramId={newDeptProgramId}
        onNewDeptProgramIdChange={setNewDeptProgramId}
        newDeptCreditMode={newDeptCreditMode}
        onNewDeptCreditModeChange={setNewDeptCreditMode}
        newDeptBillingModel={newDeptBillingModel}
        onNewDeptBillingModelChange={setNewDeptBillingModel}
        enabledPrograms={enabledPrograms}
        onCreateDepartment={handleCreateDepartment}
        selectedRosterDept={selectedRosterDept}
        onCloseRosterDept={() => setSelectedRosterDeptId(null)}
        selectedCurriculumDept={selectedCurriculumDept}
        onCloseCurriculumDept={() => setSelectedCurriculumDeptId(null)}
        onCreateSubject={handleCreateSubject}
        onDeleteSubject={handleDeleteSubject}
        onDeleteDepartment={handleDeleteDepartment}
        onDeleteTerm={handleDeleteTerm}
        onToggleSubjectCreditMode={handleToggleSubjectCreditMode}
        onAssignSubjectTeacher={handleAssignSubjectTeacher}
        onUpdateSubjectPrerequisites={handleUpdateSubjectPrerequisites}
        onUpdateSemesterCount={handleUpdateSemesterCount}
        selectedSettingsDept={selectedSettingsDept}
        onCloseSettingsDept={() => setSelectedSettingsDeptId(null)}
        onSaveSettings={handleSaveSettings}
        onShowToast={showToast}
        isDeptAdmin={isDeptAdmin}
        allFaculty={allFaculty}
      />

      <SectionsManagerModal
        dept={selectedSectionsDept}
        onClose={() => setSelectedSectionsDeptId(null)}
        allFaculty={allFaculty}
        onShowToast={showToast}
      />
    </div>
  );
}
