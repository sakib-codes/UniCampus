"use client";

import { useState, useMemo, useEffect, useRef, useCallback, useDeferredValue } from "react";
import { useRouter } from "next/navigation";
import {
  AlertCircle,
  Ban,
  Check,
  Copy,
  CreditCard,
  KeyRound,
  Mail,
  RefreshCw,
  Trash2,
  Upload,
  UserPlus,
  Users,
} from "lucide-react";
import { Button, Collapse, Modal, PageHeader, Tabs, TabPanel, Toast } from "@/components/ui";
import { IdCardPrintQueue } from "@/components/admin/users/IdCardPrintQueue";
import { ID_CARD_REQUESTS_EVENT, idCardService } from "@/lib/services/idCardService";
import { TableRowsSkeleton } from "@/components/ui/Skeleton";
import { adminService } from "@/lib/services/adminService";
import {
  generateStudentAcademicId,
  generateTeacherAcademicId,
} from "@/lib/academicIdGenerator";
import { notifySystem } from "@/lib/systemNotifications";
import type { Department } from "@/types/admin";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  mapProfileToUserRecord,
  resolveDepartmentRecord,
  resolveDeptKey,
  type DeptKey,
  type RoleTab,
  type UserRecord,
} from "@/components/admin/users/usersData";
import { UsersFilterBar } from "@/components/admin/users/UsersFilterBar";
import { UsersDirectoryTable } from "@/components/admin/users/UsersDirectoryTable";
import { UsersModals } from "@/components/admin/users/UsersModals";
import { RegistrationReviewModal } from "@/components/admin/users/RegistrationReviewModal";

export default function AdminUsersPage() {
  const router = useRouter();
  const { currentUser, isDeptAdmin, isSuperAdmin, canManageUser, startPreviewAs } = useAdminAuth();

  const [users, setUsers] = useState<UserRecord[]>([]);
  const [liveDepartments, setLiveDepartments] = useState<Department[]>([]);
  const [isHydrating, setIsHydrating] = useState(true);
  const [searchQuery, setSearchQuery] = useState("");
  const deferredSearchQuery = useDeferredValue(searchQuery);
  const [activeTab, setActiveTab] = useState<RoleTab>("all");
  const [adminView, setAdminView] = useState<"directory" | "id_cards">("directory");
  const [idCardQueueCount, setIdCardQueueCount] = useState(0);
  const [selectedDept, setSelectedDept] = useState("all");
  const [selectedStatus, setSelectedStatus] = useState("all");
  const [currentPage, setCurrentPage] = useState(1);
  const pageSize = 6;

  const [openPopoverId, setOpenPopoverId] = useState<string | null>(null);
  const [isInviteModalOpen, setIsInviteModalOpen] = useState(false);
  const [isCsvModalOpen, setIsCsvModalOpen] = useState(false);
  const [reviewingUser, setReviewingUser] = useState<UserRecord | null>(null);
  const [reviewRejectMode, setReviewRejectMode] = useState(false);
  const [deletingUser, setDeletingUser] = useState<UserRecord | null>(null);
  const [suspendTarget, setSuspendTarget] = useState<UserRecord | null>(null);
  const [resetTarget, setResetTarget] = useState<UserRecord | null>(null);
  const [resetMode, setResetMode] = useState<"email" | "temp">("email");
  const [tempPasswordInput, setTempPasswordInput] = useState("");
  const [tempPasswordCopied, setTempPasswordCopied] = useState(false);
  const [resetErrorMsg, setResetErrorMsg] = useState("");
  const [isSendingReset, setIsSendingReset] = useState(false);
  const [holdTarget, setHoldTarget] = useState<{
    user: UserRecord;
    holdType: "academic" | "financial";
  } | null>(null);
  const [holdReason, setHoldReason] = useState("");
  const [editingUser, setEditingUser] = useState<UserRecord | null>(null);
  const [editRole, setEditRole] = useState<"student" | "teacher" | "admin">("student");
  const [editDeptKey, setEditDeptKey] = useState<DeptKey>("cse");
  const [editSemester, setEditSemester] = useState<string>("1st Semester");
  const [editAcademicId, setEditAcademicId] = useState<string>("");
  const [editBaseSalary, setEditBaseSalary] = useState<string>("");
  const [editIdError, setEditIdError] = useState<string>("");
  const [toastMessage, setToastMessage] = useState<string | null>(null);

  const [inviteName, setInviteName] = useState("");
  const [inviteEmail, setInviteEmail] = useState("");
  const [inviteRole, setInviteRole] = useState<"student" | "teacher" | "admin">("student");
  const [inviteDept, setInviteDept] = useState<DeptKey>("cse");
  const [inviteSemester, setInviteSemester] = useState<string>("1st Semester");
  const [inviteId, setInviteId] = useState("");
  const [inviteBaseSalary, setInviteBaseSalary] = useState("");
  const [isInviting, setIsInviting] = useState(false);

  const [csvFileName, setCsvFileName] = useState<string | null>(null);
  const [csvParsedRows, setCsvParsedRows] = useState<
    Array<{
      full_name: string;
      email: string;
      role: "student" | "teacher" | "admin";
      department_code: string;
      semester_name: string;
      academic_id: string;
    }>
  >([]);

  const popoverRef = useRef<HTMLDivElement>(null);

  // Sync users with adminService, live Supabase, and event bus
  useEffect(() => {
    const syncProfiles = () => {
      const depts = adminService.getDepartments();
      const profiles = adminService.getProfiles();
      setLiveDepartments(depts);
      setUsers(profiles.map((p, idx) => mapProfileToUserRecord(p, idx, depts)));
      if (depts.length > 0 && !isDeptAdmin) {
        setInviteDept((prev) =>
          depts.some((d) => d.code.toLowerCase() === prev) ? prev : depts[0].code.toLowerCase()
        );
      }
    };
    syncProfiles();
    void adminService
      .hydrateFromSupabase()
      .then((hydrated) => {
        if (hydrated) syncProfiles();
      })
      .finally(() => {
        setIsHydrating(false);
      });
    window.addEventListener("unicampus:profiles-updated", syncProfiles);
    window.addEventListener("unicampus:departments-updated", syncProfiles);
    window.addEventListener("storage", syncProfiles);
    return () => {
      window.removeEventListener("unicampus:profiles-updated", syncProfiles);
      window.removeEventListener("unicampus:departments-updated", syncProfiles);
      window.removeEventListener("storage", syncProfiles);
    };
  }, [isDeptAdmin]);

  // Lock department filters if dept admin
  useEffect(() => {
    if (isDeptAdmin && currentUser) {
      queueMicrotask(() => {
        const key = resolveDeptKey(currentUser, liveDepartments);
        setSelectedDept(key);
        setInviteDept(key);
        setEditDeptKey(key);
      });
    }
  }, [isDeptAdmin, currentUser, liveDepartments]);

  // Keep ID card print queue badge count synced (department-scoped)
  const lockedDeptKey = useMemo(() => {
    if (!isDeptAdmin) return selectedDept;
    if (!currentUser?.department_id) return "__none__";
    return resolveDeptKey(currentUser, liveDepartments);
  }, [isDeptAdmin, currentUser, liveDepartments, selectedDept]);

  useEffect(() => {
    const syncQueueCount = () => {
      if (lockedDeptKey === "__none__") {
        setIdCardQueueCount(0);
        return;
      }
      const openReqs = idCardService
        .getAllRequests(lockedDeptKey)
        .filter((r) => r.status !== "collected");
      setIdCardQueueCount(openReqs.length);
    };
    syncQueueCount();
    window.addEventListener(ID_CARD_REQUESTS_EVENT, syncQueueCount);
    window.addEventListener("storage", syncQueueCount);
    return () => {
      window.removeEventListener(ID_CARD_REQUESTS_EVENT, syncQueueCount);
      window.removeEventListener("storage", syncQueueCount);
    };
  }, [lockedDeptKey]);

  useEffect(() => {
    function handleClickOutside(event: MouseEvent) {
      const target = event.target as HTMLElement | null;
      if (!target) return;
      if (
        target.closest("[data-action-trigger]") ||
        target.closest("[data-action-menu]")
      ) {
        return;
      }
      setOpenPopoverId(null);
    }
    function handleEscape(event: KeyboardEvent) {
      if (event.key === "Escape") setOpenPopoverId(null);
    }
    document.addEventListener("mousedown", handleClickOutside);
    document.addEventListener("keydown", handleEscape);
    return () => {
      document.removeEventListener("mousedown", handleClickOutside);
      document.removeEventListener("keydown", handleEscape);
    };
  }, []);

  const triggerToast = useCallback((msg: string) => {
    setToastMessage(msg);
  }, []);

  const ensureCanManage = useCallback(
    (target: UserRecord | null | undefined, actionLabel = "modify this account"): boolean => {
      if (!target) return false;
      if (!canManageUser(target.profile)) {
        triggerToast(`Permission denied: you cannot ${actionLabel}.`);
        setOpenPopoverId(null);
        return false;
      }
      return true;
    },
    [canManageUser, triggerToast]
  );

  const deptScopedUsers = useMemo(() => {
    if (!isDeptAdmin) return users;
    if (!currentUser?.department_id) return [];
    const myDeptKey = resolveDeptKey(currentUser, liveDepartments);
    return users.filter(
      (u) =>
        u.role !== "admin" &&
        (u.departmentId === currentUser.department_id ||
          (myDeptKey !== "all" && u.deptKey === myDeptKey))
    );
  }, [users, isDeptAdmin, currentUser, liveDepartments]);

  const filteredUsers = useMemo(() => {
    return deptScopedUsers.filter((u) => {
      if (activeTab !== "all" && u.role !== activeTab) return false;
      if (selectedDept !== "all" && u.deptKey !== selectedDept) return false;
      if (selectedStatus !== "all" && u.status !== selectedStatus) return false;
      if (deferredSearchQuery.trim()) {
        const q = deferredSearchQuery.toLowerCase().trim();
        const matchesName = u.name.toLowerCase().includes(q);
        const matchesEmail = u.email.toLowerCase().includes(q);
        const matchesId = u.id.toLowerCase().includes(q);
        const matchesDept = u.department.toLowerCase().includes(q);
        if (!matchesName && !matchesEmail && !matchesId && !matchesDept) {
          return false;
        }
      }
      return true;
    });
  }, [deptScopedUsers, activeTab, selectedDept, selectedStatus, deferredSearchQuery]);

  const totalPages = Math.max(1, Math.ceil(filteredUsers.length / pageSize));
  const safePage = Math.min(currentPage, totalPages);
  const startIdx = (safePage - 1) * pageSize;
  const paginatedUsers = filteredUsers.slice(startIdx, startIdx + pageSize);

  const directoryCounts = useMemo(() => {
    const active = deptScopedUsers.filter((u) => u.status === "active").length;
    const pending = deptScopedUsers.filter((u) => u.status === "pending").length;
    const rejected = deptScopedUsers.filter((u) => u.status === "rejected").length;
    const suspended = deptScopedUsers.filter((u) => u.status === "suspended").length;
    return { active, pending, rejected, suspended };
  }, [deptScopedUsers]);

  const roleTabs = useMemo(
    () => [
      { id: "all" as const, label: "All Users", count: deptScopedUsers.length.toLocaleString() },
      {
        id: "student" as const,
        label: "Students",
        count: deptScopedUsers.filter((u) => u.role === "student").length.toLocaleString(),
      },
      {
        id: "teacher" as const,
        label: "Faculty",
        count: deptScopedUsers.filter((u) => u.role === "teacher").length.toLocaleString(),
      },
      {
        id: "admin" as const,
        label: "Admins",
        count: deptScopedUsers.filter((u) => u.role === "admin").length.toLocaleString(),
      },
    ],
    [deptScopedUsers]
  );

  const handleTogglePopover = useCallback((userId: string) => {
    setOpenPopoverId((prev) => (prev === userId ? null : userId));
  }, []);

  const handleEditRole = useCallback(
    (user: UserRecord) => {
      if (!ensureCanManage(user, "edit this user's role")) return;
      setEditingUser(user);
      setEditRole(user.role);
      setEditDeptKey(user.deptKey);
      setEditSemester(user.semesterName || "1st Semester");
      setEditAcademicId(
        user.role === "student"
          ? user.studentId || (user.id !== "Pending" ? user.id : "")
          : user.teacherCode || (user.id !== "Pending" ? user.id : "")
      );
      setEditBaseSalary(
        user.profile.base_salary != null ? String(user.profile.base_salary) : ""
      );
      setEditIdError("");
      setOpenPopoverId(null);
    },
    [ensureCanManage]
  );

  const handleAutoGenerateEditId = useCallback(() => {
    const deptRecord = resolveDepartmentRecord(editDeptKey, liveDepartments);
    const profiles = adminService.getProfiles();
    const generated =
      editRole === "student"
        ? generateStudentAcademicId(deptRecord.code, profiles)
        : generateTeacherAcademicId(deptRecord.code, profiles);
    setEditAcademicId(generated);
    setEditIdError("");
  }, [editDeptKey, editRole, liveDepartments]);

  const handleSaveRoleChanges = useCallback(() => {
    if (!editingUser) return;
    if (!ensureCanManage(editingUser, "save role changes for this user")) {
      setEditingUser(null);
      return;
    }
    if (!isSuperAdmin && editRole === "admin") {
      setEditIdError("Only super administrators can assign the Admin role.");
      return;
    }
    const trimmedId = editAcademicId.trim();
    if (trimmedId) {
      const normalized = trimmedId.toUpperCase();
      const conflict = users.find(
        (u) =>
          u.profileId !== editingUser.profileId &&
          ((u.studentId && u.studentId.trim().toUpperCase() === normalized) ||
            (u.teacherCode && u.teacherCode.trim().toUpperCase() === normalized) ||
            (u.id && u.id.trim().toUpperCase() === normalized))
      );
      if (conflict) {
        setEditIdError(
          `ID "${trimmedId}" is already assigned to ${conflict.name}. Please choose a unique ID.`
        );
        return;
      }
    }

    let parsedBaseSalary: number | null | undefined = undefined;
    if (!isDeptAdmin && editRole === "teacher") {
      const trimmedSalary = editBaseSalary.trim();
      if (trimmedSalary === "") {
        parsedBaseSalary = null;
      } else {
        const val = Number(trimmedSalary);
        if (!Number.isFinite(val) || val < 0) {
          setEditIdError("Base monthly salary must be a valid non-negative number.");
          return;
        }
        parsedBaseSalary = Math.round(val * 100) / 100;
      }
    }

    const effectiveEditDeptKey =
      isDeptAdmin && currentUser
        ? resolveDeptKey(currentUser, liveDepartments)
        : editDeptKey;
    const deptRecord = resolveDepartmentRecord(effectiveEditDeptKey, liveDepartments);
    const nextAdminRole =
      editRole === "admin"
        ? editingUser.profile.admin_role || "dept_admin"
        : undefined;
    const nextRoleLabel =
      editRole === "admin" ? "Admin" : editRole === "teacher" ? "Teacher" : "Student";

    setUsers((prev) =>
      prev.map((u) =>
        u.profileId === editingUser.profileId
          ? {
              ...u,
              id: trimmedId || u.id,
              role: editRole,
              roleLabel: nextRoleLabel,
              deptKey: effectiveEditDeptKey,
              departmentId: deptRecord.id,
              department: deptRecord.fullName,
              semesterName: editRole === "student" ? editSemester : null,
              studentId: editRole === "student" ? trimmedId || null : null,
              teacherCode: editRole !== "student" ? trimmedId || null : null,
              profile: {
                ...u.profile,
                role: editRole,
                admin_role: nextAdminRole,
                ...(parsedBaseSalary !== undefined ? { base_salary: parsedBaseSalary } : {}),
              },
            }
          : u
      )
    );

    adminService.updateProfile(
      editingUser.profileId,
      {
        role: editRole,
        admin_role: nextAdminRole,
        department_id: deptRecord.id,
        department_name: deptRecord.fullName,
        ...(editRole === "student"
          ? { semester_name: editSemester, student_id: trimmedId || null, teacher_code: null }
          : { teacher_code: trimmedId || null, student_id: null }),
        ...(parsedBaseSalary !== undefined ? { base_salary: parsedBaseSalary } : {}),
      },
      currentUser?.full_name || "Admin"
    );

    const targetName = editingUser.name;
    setEditingUser(null);
    setEditIdError("");
    triggerToast(
      trimmedId
        ? `Updated ${targetName} (${trimmedId}) successfully.`
        : `Saved live role & department assignment for ${targetName}.`
    );
  }, [
    currentUser,
    editAcademicId,
    editBaseSalary,
    editDeptKey,
    editRole,
    editSemester,
    editingUser,
    ensureCanManage,
    isDeptAdmin,
    isSuperAdmin,
    liveDepartments,
    triggerToast,
    users,
  ]);

  const generateTempPassword = useCallback(() => {
    const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
    let rand = "";
    for (let i = 0; i < 6; i += 1) {
      rand += chars.charAt(Math.floor(Math.random() * chars.length));
    }
    return `UC#${rand}`;
  }, []);

  const handleResetPassword = useCallback(
    (user: UserRecord) => {
      if (!ensureCanManage(user, "reset password for this user")) return;
      setOpenPopoverId(null);
      setResetMode("email");
      setTempPasswordInput(generateTempPassword());
      setTempPasswordCopied(false);
      setResetErrorMsg("");
      setResetTarget(user);
    },
    [ensureCanManage, generateTempPassword]
  );

  const handleConfirmResetPassword = useCallback(async () => {
    if (!resetTarget || isSendingReset) return;
    if (!ensureCanManage(resetTarget, "reset password for this user")) {
      setResetTarget(null);
      return;
    }
    setResetErrorMsg("");
    setIsSendingReset(true);
    try {
      if (resetMode === "email") {
        const res = await adminService.sendPasswordResetEmail(resetTarget.email);
        if (res.ok) {
          notifySystem({
            title: "Password Reset Link Sent",
            message: `Recovery email dispatched to ${resetTarget.email}.`,
            tone: "success",
          });
          setResetTarget(null);
        } else {
          setResetErrorMsg(
            res.error || `Unable to send password reset link to ${resetTarget.email}.`
          );
        }
      } else {
        const trimmedPass = tempPasswordInput.trim();
        if (trimmedPass.length < 6) {
          setResetErrorMsg("Temporary password must be at least 6 characters.");
          return;
        }
        const res = await adminService.setTemporaryPassword(
          resetTarget.profileId,
          resetTarget.email,
          trimmedPass,
          currentUser?.full_name || "Admin"
        );
        if (res.ok) {
          if (typeof navigator !== "undefined" && navigator.clipboard) {
            navigator.clipboard.writeText(trimmedPass).catch(() => {});
          }
          notifySystem({
            title: "Temporary Password Active",
            message: `Copied "${trimmedPass}" for ${resetTarget.name}. They will be prompted to set a new password upon sign-in.`,
            tone: "success",
            durationMs: 6500,
          });
          setResetTarget(null);
        } else {
          setResetErrorMsg(res.error || "Unable to set temporary password.");
        }
      }
    } finally {
      setIsSendingReset(false);
    }
  }, [currentUser?.full_name, ensureCanManage, isSendingReset, resetMode, resetTarget, tempPasswordInput]);

  const handleImpersonate = useCallback(
    (user: UserRecord) => {
      if (!ensureCanManage(user, "preview this user's role")) return;
      setOpenPopoverId(null);
      const liveProfile = adminService
        .getProfiles()
        .find((p) => p.id === user.profileId);

      if (!liveProfile) {
        notifySystem({
          title: "Profile Unavailable",
          message: `Could not load live profile record for ${user.name}.`,
          tone: "warning",
        });
        return;
      }

      startPreviewAs(liveProfile);
      if (liveProfile.role === "teacher") {
        router.push("/teacher/dashboard");
      } else if (liveProfile.role === "admin") {
        router.push("/admin/dashboard");
      } else {
        router.push("/dashboard");
      }
    },
    [ensureCanManage, router, startPreviewAs]
  );

  const handleSuspendToggle = useCallback(
    (user: UserRecord) => {
      if (!ensureCanManage(user, "suspend or restore this user")) return;
      setOpenPopoverId(null);
      if (user.email.toLowerCase() === (currentUser?.email || "").toLowerCase()) {
        notifySystem({
          title: "Action Blocked",
          message: "You cannot suspend your own active administrator account.",
          tone: "warning",
        });
        return;
      }
      if (user.status === "suspended") {
        adminService.reactivateProfile(user.profileId);
        notifySystem({
          title: "Account Restored",
          message: `Restored active portal access for ${user.name}.`,
          tone: "success",
        });
      } else {
        setSuspendTarget(user);
      }
    },
    [currentUser?.email, ensureCanManage]
  );

  const handleConfirmSuspend = useCallback(() => {
    if (!suspendTarget) return;
    if (!ensureCanManage(suspendTarget, "suspend this user")) {
      setSuspendTarget(null);
      return;
    }
    adminService.suspendProfile(suspendTarget.profileId);
    notifySystem({
      title: "Account Suspended",
      message: `Portal access paused for ${suspendTarget.name} (${suspendTarget.id}).`,
      tone: "warning",
    });
    setSuspendTarget(null);
  }, [ensureCanManage, suspendTarget]);

  const handleApproveUser = useCallback(
    (
      user: UserRecord,
      placementOverrides?: {
        section_name?: string;
        shift_name?: string;
        class_roll?: number | null;
        base_salary?: number | null;
      }
    ) => {
      if (!ensureCanManage(user, "approve this user")) return;
      if (placementOverrides && Object.keys(placementOverrides).length > 0) {
        adminService.updateProfile(user.profileId, placementOverrides);
      }
      adminService.approveProfile(user.profileId, currentUser?.full_name || "Academic Administration");
      triggerToast(`Approved and activated account for ${user.name}.`);
      setOpenPopoverId(null);
    },
    [currentUser, ensureCanManage, triggerToast]
  );

  const handleRequestBloodGroupProof = useCallback(
    (user: UserRecord) => {
      if (!ensureCanManage(user, "request blood group proof from this user")) return;
      const existingDocs = user.profile.verification_documents || {};
      adminService.updateProfile(user.profileId, {
        verification_documents: {
          ...existingDocs,
          blood_group_proof_requested: true,
          blood_group_proof_requested_at: new Date().toISOString(),
          blood_group_proof_requested_by:
            currentUser?.full_name || "Academic Administration",
          blood_group_proof_status: "requested",
        },
      });
      triggerToast(`Blood Group proof request notification sent to ${user.name}.`);
    },
    [currentUser, ensureCanManage, triggerToast]
  );

  const handleOpenReview = useCallback((user: UserRecord) => {
    setReviewRejectMode(false);
    setReviewingUser(user);
    setOpenPopoverId(null);
  }, []);

  const handleOpenRejectWithReason = useCallback(
    (user: UserRecord) => {
      if (!ensureCanManage(user, "reject this user")) return;
      setReviewRejectMode(true);
      setReviewingUser(user);
      setOpenPopoverId(null);
    },
    [ensureCanManage]
  );

  const handleConfirmRejectWithReason = useCallback(
    (user: UserRecord, reason: string) => {
      if (!ensureCanManage(user, "reject this user")) return;
      adminService.rejectProfile(
        user.profileId,
        reason,
        currentUser?.full_name || "Academic Administration"
      );
      triggerToast(`Rejected ${user.name}'s application with correction note.`);
      setOpenPopoverId(null);
    },
    [currentUser, ensureCanManage, triggerToast]
  );

  const handleToggleHold = useCallback(
    (user: UserRecord, holdType: "academic" | "financial") => {
      if (!ensureCanManage(user, "manage holds for this user")) return;
      setOpenPopoverId(null);
      const isCurrentlyHeld =
        holdType === "academic" ? Boolean(user.academic_hold) : Boolean(user.financial_hold);

      if (isCurrentlyHeld) {
        const reason = `Administrative resolution by ${currentUser?.full_name || "Academic Registry"}`;
        adminService.toggleStudentHold(user.profileId, holdType, false, reason);
        notifySystem({
          title: `${holdType === "academic" ? "Academic" : "Financial"} Hold Lifted`,
          message: `Restored full registration & report access for ${user.name}.`,
          tone: "success",
        });
      } else {
        setHoldReason(
          holdType === "academic"
            ? "Course prerequisite compliance check required with department advisor."
            : "Outstanding semester tuition dues pending clearance."
        );
        setHoldTarget({ user, holdType });
      }
    },
    [currentUser?.full_name, ensureCanManage]
  );

  const handleConfirmPlaceHold = useCallback(() => {
    if (!holdTarget) return;
    const { user, holdType } = holdTarget;
    if (!ensureCanManage(user, "place a hold on this user")) {
      setHoldTarget(null);
      return;
    }
    const finalReason =
      holdReason.trim() ||
      (holdType === "academic"
        ? "Academic advising review required."
        : "Pending tuition dues clearance.");
    adminService.toggleStudentHold(user.profileId, holdType, true, finalReason);
    notifySystem({
      title: `${holdType === "academic" ? "Academic" : "Financial"} Hold Placed`,
      message: `Applied ${holdType} hold on ${user.name} (${user.id}).`,
      tone: "warning",
    });
    setHoldTarget(null);
    setHoldReason("");
  }, [ensureCanManage, holdReason, holdTarget]);

  const handleCreateUser = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!inviteName.trim() || !inviteEmail.trim() || isInviting) return;

    setIsInviting(true);
    try {
      const finalRole = !isSuperAdmin && inviteRole === "admin" ? "student" : inviteRole;
      const finalDeptKey =
        isDeptAdmin && currentUser ? resolveDeptKey(currentUser, liveDepartments) : inviteDept;
      const deptRecord = resolveDepartmentRecord(finalDeptKey, liveDepartments);
      const customId = inviteId.trim() || null;

      let parsedBaseSalary: number | null | undefined = undefined;
      if (!isDeptAdmin && finalRole === "teacher" && inviteBaseSalary.trim() !== "") {
        const val = Number(inviteBaseSalary.trim());
        if (!Number.isFinite(val) || val < 0) {
          triggerToast("Base monthly salary must be a valid non-negative number.");
          return;
        }
        parsedBaseSalary = Math.round(val * 100) / 100;
      }

      const initialTempPassword = generateTempPassword();
      const { profile: created, tempPassword, warning } = await adminService.inviteUserAsync(
        {
          full_name: inviteName.trim(),
          email: inviteEmail.trim(),
          role: finalRole,
          admin_role: finalRole === "admin" ? "dept_admin" : undefined,
          department_id: deptRecord.id,
          department_name: deptRecord.fullName,
          semester_id: null,
          semester_name: finalRole === "student" ? inviteSemester : null,
          teacher_code: finalRole !== "student" ? customId : null,
          student_id: finalRole === "student" ? customId : null,
          avatar_url: "",
          is_approved: true,
          ...(parsedBaseSalary !== undefined ? { base_salary: parsedBaseSalary } : {}),
        },
        initialTempPassword,
        currentUser?.full_name || "Admin"
      );

      if (typeof navigator !== "undefined" && navigator.clipboard && tempPassword) {
        navigator.clipboard.writeText(tempPassword).catch(() => {});
      }

      const newUser = mapProfileToUserRecord(created, 0, liveDepartments);
      setUsers((prev) => [
        newUser,
        ...prev.filter((u) => u.profileId !== newUser.profileId),
      ]);
      setCurrentPage(1);
      setIsInviteModalOpen(false);
      setInviteName("");
      setInviteEmail("");
      setInviteId("");
      setInviteBaseSalary("");
      notifySystem({
        title: "User Account Provisioned",
        message: warning
          ? `${newUser.name} (${newUser.email}) • Temp password: ${tempPassword} (${warning})`
          : `${newUser.name} (${newUser.email}) • Temp password: ${tempPassword} (copied to clipboard)`,
        tone: warning ? "warning" : "success",
        durationMs: 7000,
      });
      triggerToast(
        warning
          ? `Provisioned ${newUser.name} • Temp password: ${tempPassword} (${warning})`
          : `Provisioned ${newUser.name} (${newUser.email}) • Temp password: ${tempPassword}`
      );
    } finally {
      setIsInviting(false);
    }
  };

  const handleDownloadCsvTemplate = useCallback(() => {
    const sample = [
      "full_name,email,role,department_code,semester_name,academic_id",
      "Student Full Name,student@institution.edu,student,CSE,1st Semester,",
      "Faculty Full Name,faculty@institution.edu,teacher,EEE,,",
    ].join("\r\n");
    const blob = new Blob([sample], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = "unicampus-users-import-template.csv";
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
    triggerToast("Downloaded unicampus-users-import-template.csv.");
  }, [triggerToast]);

  const handleSelectCsvFile = useCallback(
    async (file: File) => {
      try {
        const text = await file.text();
        const lines = text
          .split(/\r?\n/)
          .map((l) => l.trim())
          .filter(Boolean);
        if (lines.length <= 1) {
          triggerToast("CSV file is empty or missing data rows.");
          return;
        }
        const parsed = lines
          .slice(1)
          .map((line) => {
            const cols = line.split(",").map((c) => c.replace(/^"|"$/g, "").trim());
            const rawRole = (cols[2] || "student").toLowerCase();
            const role: "student" | "teacher" | "admin" =
              rawRole === "teacher" || rawRole === "faculty"
                ? "teacher"
                : rawRole === "admin" && isSuperAdmin
                ? "admin"
                : "student";
            return {
              full_name: cols[0] || "",
              email: cols[1] || "",
              role,
              department_code: cols[3] || inviteDept.toUpperCase(),
              semester_name: cols[4] || "1st Semester",
              academic_id: cols[5] || "",
            };
          })
          .filter((r) => r.full_name && r.email.includes("@"));
        setCsvFileName(file.name);
        setCsvParsedRows(parsed);
      } catch {
        triggerToast("Could not read CSV file.");
      }
    },
    [inviteDept, isSuperAdmin, triggerToast]
  );

  const handleProcessCsvImport = useCallback(async () => {
    if (csvParsedRows.length === 0) {
      triggerToast("Please select a valid CSV file with at least 1 user row first.");
      return;
    }
    const provisionedCreds: Array<{ email: string; tempPassword: string }> = [];
    for (const row of csvParsedRows) {
      const effectiveRole: "student" | "teacher" | "admin" =
        !isSuperAdmin && row.role === "admin" ? "student" : row.role;
      const deptKey =
        isDeptAdmin && currentUser
          ? resolveDeptKey(currentUser, liveDepartments)
          : row.department_code.toLowerCase();
      const deptRecord = resolveDepartmentRecord(deptKey, liveDepartments);
      const rowTempPassword = generateTempPassword();
      const res = await adminService.inviteUserAsync(
        {
          full_name: row.full_name,
          email: row.email,
          role: effectiveRole,
          admin_role: effectiveRole === "admin" ? "dept_admin" : undefined,
          department_id: deptRecord.id,
          department_name: deptRecord.fullName,
          semester_id: null,
          semester_name: effectiveRole === "student" ? row.semester_name : null,
          student_id: effectiveRole === "student" && row.academic_id ? row.academic_id : null,
          teacher_code: effectiveRole !== "student" && row.academic_id ? row.academic_id : null,
          avatar_url: "",
          is_approved: true,
        },
        rowTempPassword,
        currentUser?.full_name || "Admin"
      );
      provisionedCreds.push({ email: row.email, tempPassword: res.tempPassword });
    }
    if (typeof navigator !== "undefined" && navigator.clipboard && provisionedCreds.length > 0) {
      const credList = provisionedCreds
        .map((c) => `${c.email}: ${c.tempPassword}`)
        .join("\n");
      navigator.clipboard.writeText(credList).catch(() => {});
    }
    const preview = provisionedCreds
      .slice(0, 3)
      .map((c) => `${c.email}: ${c.tempPassword}`)
      .join(" · ");
    const overflow =
      provisionedCreds.length > 3 ? ` (+${provisionedCreds.length - 3} more copied)` : "";
    setIsCsvModalOpen(false);
    setCsvFileName(null);
    setCsvParsedRows([]);
    notifySystem({
      title: `Imported ${provisionedCreds.length} ${
        provisionedCreds.length === 1 ? "Account" : "Accounts"
      }`,
      message: `Unique temp passwords generated & copied: ${preview}${overflow}`,
      tone: "success",
      durationMs: 8000,
    });
    triggerToast(
      `Imported ${provisionedCreds.length} ${
        provisionedCreds.length === 1 ? "account" : "accounts"
      } • Temp passwords: ${preview}${overflow}`
    );
  }, [csvParsedRows, currentUser, generateTempPassword, isDeptAdmin, isSuperAdmin, liveDepartments, triggerToast]);

  const handleRequestDeleteUser = useCallback(
    (user: UserRecord) => {
      if (!ensureCanManage(user, "delete this user")) return;
      setDeletingUser(user);
      setOpenPopoverId(null);
    },
    [ensureCanManage]
  );

  const handleConfirmDeleteUser = useCallback(() => {
    if (!deletingUser) return;
    if (!ensureCanManage(deletingUser, "delete this user")) {
      setDeletingUser(null);
      return;
    }
    adminService.deleteProfile(deletingUser.profileId, currentUser?.full_name || "Admin");
    setUsers((prev) => prev.filter((u) => u.profileId !== deletingUser.profileId));
    triggerToast(`Permanently removed ${deletingUser.name} (${deletingUser.email}).`);
    setDeletingUser(null);
  }, [deletingUser, currentUser?.full_name, ensureCanManage, triggerToast]);

  const handleClearFilters = useCallback(() => {
    setSearchQuery("");
    setActiveTab("all");
    if (!isDeptAdmin) {
      setSelectedDept("all");
    }
    setSelectedStatus("all");
    setCurrentPage(1);
  }, [isDeptAdmin]);

  return (
    <div className="w-full space-y-5 antialiased selection:bg-brand/30 pb-6">
      <Toast
        open={Boolean(toastMessage)}
        message={toastMessage ?? ""}
        tone="success"
        durationMs={5500}
        onClose={() => setToastMessage(null)}
      />

      <PageHeader
        title="User Accounts & Role Permissions"
        description={
          <>
            Manage identity provisioning, role assignments, and account access across{" "}
            <span className="font-sans tabular-nums text-fg font-semibold">
              {deptScopedUsers.length.toLocaleString()}
            </span>{" "}
            portal {deptScopedUsers.length === 1 ? "user" : "users"}
          </>
        }
        actions={
          <>
            <Button
              variant="secondary"
              size="sm"
              leftIcon={<Upload className="w-4 h-4 text-fg-muted" />}
              onClick={() => setIsCsvModalOpen(true)}
            >
              Bulk Import CSV
            </Button>
            <Button
              variant="primary"
              size="sm"
              leftIcon={<UserPlus className="w-4 h-4" />}
              onClick={() => setIsInviteModalOpen(true)}
            >
              Invite User
            </Button>
          </>
        }
      />

      {/* Top Workspace View Switcher: User Directory vs ID Card Print Queue */}
      <Tabs
        value={adminView}
        onChange={(v) => setAdminView(v as "directory" | "id_cards")}
        ariaLabel="Admin user workspace views"
        tabs={[
          {
            id: "directory",
            label: "User Directory",
            icon: <Users className="w-3.5 h-3.5" />,
            count: deptScopedUsers.length,
          },
          {
            id: "id_cards",
            label: "ID Card Print Queue",
            icon: <CreditCard className="w-3.5 h-3.5" />,
            count: idCardQueueCount,
          },
        ]}
      />

      <TabPanel tabKey={adminView} className="space-y-4">
        {adminView === "id_cards" ? (
          <IdCardPrintQueue
            deptFilter={lockedDeptKey}
            adminName={currentUser?.full_name || "Academic Administration"}
            onNotify={triggerToast}
          />
        ) : (
          <>
            <UsersFilterBar
          searchQuery={searchQuery}
          onSearchChange={(q) => {
            setSearchQuery(q);
            setCurrentPage(1);
          }}
          selectedDept={selectedDept}
          onDeptChange={(dept) => {
            setSelectedDept(dept);
            setCurrentPage(1);
          }}
          selectedStatus={selectedStatus}
          onStatusChange={(status) => {
            setSelectedStatus(status);
            setCurrentPage(1);
          }}
          activeTab={activeTab}
          onTabChange={(nextTab) => {
            setActiveTab(nextTab);
            setCurrentPage(1);
          }}
          roleTabs={roleTabs}
          departments={liveDepartments}
          onClearFilters={handleClearFilters}
          isDeptAdmin={isDeptAdmin}
        />

        <TabPanel tabKey={activeTab}>
        {isHydrating && users.length === 0 ? (
          <TableRowsSkeleton rows={5} />
        ) : (
          <UsersDirectoryTable
            paginatedUsers={paginatedUsers}
            totalFilteredCount={filteredUsers.length}
            startIdx={startIdx}
            pageSize={pageSize}
            safePage={safePage}
            totalPages={totalPages}
            openPopoverId={openPopoverId}
            popoverRef={popoverRef}
            onPageChange={setCurrentPage}
            onClearFilters={handleClearFilters}
            onTogglePopover={handleTogglePopover}
            onEditRole={handleEditRole}
            onResetPassword={handleResetPassword}
            onImpersonate={handleImpersonate}
            onSuspendToggle={handleSuspendToggle}
            onToggleHold={handleToggleHold}
            onApprove={handleApproveUser}
            onReject={handleOpenRejectWithReason}
            onReview={handleOpenReview}
            onDelete={handleRequestDeleteUser}
            canManageUser={canManageUser}
            currentUserEmail={currentUser?.email}
            statusSummary={`${directoryCounts.active} Active · ${directoryCounts.pending} Pending · ${directoryCounts.rejected} Rejected · ${directoryCounts.suspended} Suspended`}
          />
        )}
        </TabPanel>
          </>
        )}
      </TabPanel>

      <RegistrationReviewModal
        key={reviewingUser ? `${reviewingUser.profileId}-${reviewRejectMode}` : "closed"}
        user={reviewingUser}
        initialRejectMode={reviewRejectMode}
        canManage={reviewingUser ? canManageUser(reviewingUser.profile) : false}
        onClose={() => setReviewingUser(null)}
        onApprove={handleApproveUser}
        onReject={handleConfirmRejectWithReason}
        onRequestBloodGroupProof={handleRequestBloodGroupProof}
      />

      {/* Hold Reason Confirmation Modal */}
      <Modal
        open={Boolean(holdTarget)}
        onClose={() => setHoldTarget(null)}
        size="sm"
        title={
          holdTarget?.holdType === "academic"
            ? "Place Academic Hold"
            : "Place Financial Hold"
        }
        description="The student will see this notice immediately on their dashboard until the hold is lifted."
      >
        {holdTarget && (
          <div className="space-y-4 pt-1">
            <div className="p-3 rounded-xl bg-warning-light/60 border border-warning/30 text-xs flex items-center gap-2.5">
              {holdTarget.holdType === "academic" ? (
                <AlertCircle className="w-4 h-4 text-warning shrink-0" />
              ) : (
                <CreditCard className="w-4 h-4 text-warning shrink-0" />
              )}
              <div className="min-w-0">
                <div className="font-semibold text-fg truncate">{holdTarget.user.name}</div>
                <div className="font-mono text-xs text-fg-muted">{holdTarget.user.id}</div>
              </div>
            </div>

            <div className="flex flex-wrap gap-1.5">
              {(holdTarget.holdType === "academic"
                ? [
                    "Course prerequisite compliance check required.",
                    "Mandatory academic advising review before enrollment.",
                    "Incomplete admission verification documents.",
                  ]
                : [
                    "Outstanding semester tuition dues pending clearance.",
                    "Unsettled lab or examination fee balance.",
                    "Payment receipt verification required by Accounts.",
                  ]
              ).map((preset) => (
                <button
                  key={preset}
                  type="button"
                  onClick={() => setHoldReason(preset)}
                  className="px-2.5 py-1 rounded-lg bg-surface-2 border border-line hover:border-brand/50 text-xs text-fg-muted hover:text-fg text-left cursor-pointer transition-colors"
                >
                  + {preset}
                </button>
              ))}
            </div>

            <div className="space-y-1.5">
              <label htmlFor="hold-reason-input" className="text-xs font-semibold text-fg block">
                Hold Reason (Visible to Student)
              </label>
              <textarea
                id="hold-reason-input"
                rows={3}
                value={holdReason}
                onChange={(e) => setHoldReason(e.target.value)}
                placeholder="Explain why this hold is being placed and how the student can resolve it..."
                className="w-full rounded-xl bg-surface-2 border border-line focus:border-brand focus:outline-none focus:ring-2 focus:ring-brand/15 p-3 text-xs text-fg resize-none"
              />
            </div>

            <div className="flex items-center justify-end gap-2 pt-2 border-t border-line">
              <Button variant="secondary" size="sm" onClick={() => setHoldTarget(null)}>
                Cancel
              </Button>
              <Button variant="primary" size="sm" onClick={handleConfirmPlaceHold}>
                Place Hold
              </Button>
            </div>
          </div>
        )}
      </Modal>

      {/* Suspend Account Confirmation Modal */}
      <Modal
        open={Boolean(suspendTarget)}
        onClose={() => setSuspendTarget(null)}
        size="sm"
        title="Suspend User Account"
        description="Suspended users are immediately blocked from signing in until reactivated."
      >
        {suspendTarget && (
          <div className="space-y-4 pt-1">
            <div className="p-3.5 rounded-xl bg-warning-light/60 border border-warning/30 space-y-1 text-xs">
              <div className="font-semibold text-fg">{suspendTarget.name}</div>
              <div className="text-fg-muted">{suspendTarget.email}</div>
              <div className="font-mono text-warning text-xs">
                {suspendTarget.roleLabel} • ID: {suspendTarget.id}
              </div>
            </div>
            <p className="text-xs text-fg-muted leading-relaxed">
              This preserves all academic records, grades, and payment history while temporarily pausing portal access. You can unsuspend anytime.
            </p>
            <div className="flex items-center justify-end gap-2 pt-2 border-t border-line">
              <Button variant="secondary" size="sm" onClick={() => setSuspendTarget(null)}>
                Cancel
              </Button>
              <Button
                variant="danger"
                size="sm"
                leftIcon={<Ban className="w-3.5 h-3.5" />}
                onClick={handleConfirmSuspend}
              >
                Suspend Account
              </Button>
            </div>
          </div>
        )}
      </Modal>

      {/* Reset Password Dual-Mode Modal (Auto Reset Link + Direct Temporary Password) */}
      <Modal
        open={Boolean(resetTarget)}
        onClose={() => !isSendingReset && setResetTarget(null)}
        size="md"
        title="Reset User Password"
        description="Send an automatic recovery email or issue a temporary password that prompts the user to set a new one on login."
      >
        {resetTarget && (
          <div className="space-y-4 pt-1">
            <div className="p-3.5 rounded-xl bg-surface-2 border border-line space-y-1 text-xs">
              <div className="font-semibold text-fg">{resetTarget.name}</div>
              <div className="font-mono text-brand text-[12px]">{resetTarget.email}</div>
              <div className="text-fg-muted">
                {resetTarget.roleLabel} • ID: {resetTarget.id}
              </div>
            </div>

            <Tabs
              value={resetMode}
              onChange={(v) => {
                setResetMode(v as "email" | "temp");
                setResetErrorMsg("");
              }}
              ariaLabel="Password reset method"
              layoutId="admin-reset-password-mode"
              tabs={[
                {
                  id: "email",
                  label: "Send Reset Link",
                  icon: <Mail className="w-3.5 h-3.5" />,
                },
                {
                  id: "temp",
                  label: "Temporary Password",
                  icon: <KeyRound className="w-3.5 h-3.5" />,
                },
              ]}
            />

            <div className="!mt-0">
              <Collapse open={resetMode === "email"} spacingClassName="pt-4">
                <p className="text-xs text-fg-muted leading-relaxed">
                  Dispatches an official Supabase recovery link to{" "}
                  <strong className="text-fg">{resetTarget.email}</strong>. Clicking the link opens{" "}
                  <code className="font-mono text-fg">/forgot-password</code> so the user can choose a new password directly.
                </p>
              </Collapse>

              <Collapse open={resetMode === "temp"} spacingClassName="pt-4">
                <div className="space-y-3">
                  <div className="space-y-1.5">
                    <label
                      htmlFor="admin-temp-password"
                      className="text-xs font-semibold text-fg block"
                    >
                      Temporary Password *
                    </label>
                    <div className="flex items-center gap-2">
                      <input
                        id="admin-temp-password"
                        type="text"
                        value={tempPasswordInput}
                        onChange={(e) => {
                          setTempPasswordInput(e.target.value);
                          if (resetErrorMsg) setResetErrorMsg("");
                        }}
                        placeholder="Minimum 6 characters"
                        className="flex-1 min-w-0 h-11 px-3.5 rounded-xl bg-surface-2 border border-line font-mono text-sm text-fg focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                      />
                      <button
                        type="button"
                        onClick={() => {
                          setTempPasswordInput(generateTempPassword());
                          setTempPasswordCopied(false);
                        }}
                        title="Generate random temporary password"
                        className="h-11 px-3 rounded-xl bg-surface-2 hover:bg-canvas border border-line text-xs font-semibold text-fg inline-flex items-center gap-1.5 shrink-0 cursor-pointer transition-colors"
                      >
                        <RefreshCw className="w-3.5 h-3.5 text-brand" />
                        <span>Generate</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          if (typeof navigator !== "undefined" && navigator.clipboard) {
                            navigator.clipboard.writeText(tempPasswordInput).catch(() => {});
                          }
                          setTempPasswordCopied(true);
                          setTimeout(() => setTempPasswordCopied(false), 1800);
                        }}
                        title="Copy temporary password"
                        className="h-11 px-3 rounded-xl bg-surface-2 hover:bg-canvas border border-line text-xs font-semibold text-fg inline-flex items-center gap-1.5 shrink-0 cursor-pointer transition-colors"
                      >
                        {tempPasswordCopied ? (
                          <Check className="w-3.5 h-3.5 text-success" />
                        ) : (
                          <Copy className="w-3.5 h-3.5" />
                        )}
                      </button>
                    </div>
                  </div>
                  <p className="text-xs text-fg-muted leading-relaxed">
                    Share this temporary password with{" "}
                    <strong className="text-fg">{resetTarget.name}</strong>. As soon as they sign in with it, UniCampus will prompt them to create their own permanent password.
                  </p>
                </div>
              </Collapse>
            </div>

            <Collapse open={Boolean(resetErrorMsg)} suppressStackMargin spacingClassName="pt-1">
              <div
                role="alert"
                className="p-3 rounded-xl bg-danger-light border border-danger/25 text-xs text-danger font-medium leading-relaxed"
              >
                {resetErrorMsg}
              </div>
            </Collapse>

            <div className="flex items-center justify-end gap-2 pt-2 border-t border-line">
              <Button
                variant="secondary"
                size="sm"
                disabled={isSendingReset}
                onClick={() => setResetTarget(null)}
              >
                Cancel
              </Button>
              <Button
                variant="primary"
                size="sm"
                loading={isSendingReset}
                leftIcon={
                  resetMode === "email" ? (
                    <Mail className="w-3.5 h-3.5" />
                  ) : (
                    <KeyRound className="w-3.5 h-3.5" />
                  )
                }
                onClick={() => void handleConfirmResetPassword()}
              >
                {resetMode === "email" ? "Send Reset Link" : "Set Temporary Password"}
              </Button>
            </div>
          </div>
        )}
      </Modal>

      {/* Delete User Confirmation Modal */}
      <Modal
        open={Boolean(deletingUser)}
        onClose={() => setDeletingUser(null)}
        size="sm"
        title="Delete User Account"
        description="This action permanently removes the user from the portal directory and database."
      >
        {deletingUser && (
          <div className="space-y-4 pt-1">
            <div className="p-3.5 rounded-xl bg-danger-light/60 border border-danger/25 space-y-1 text-xs">
              <div className="font-semibold text-fg">{deletingUser.name}</div>
              <div className="text-fg-muted">{deletingUser.email}</div>
              <div className="font-mono text-danger text-xs">
                {deletingUser.roleLabel} • ID: {deletingUser.id}
              </div>
            </div>
            <p className="text-xs text-fg-muted leading-relaxed">
              Are you sure you want to permanently remove this account? You can also{" "}
              <span className="font-semibold text-fg">Suspend</span> the user instead if you only want to pause access temporarily.
            </p>
            <div className="flex items-center justify-end gap-2 pt-2">
              <Button variant="secondary" size="sm" onClick={() => setDeletingUser(null)}>
                Cancel
              </Button>
              <Button
                variant="danger"
                size="sm"
                leftIcon={<Trash2 className="w-3.5 h-3.5" />}
                onClick={handleConfirmDeleteUser}
              >
                Delete Permanently
              </Button>
            </div>
          </div>
        )}
      </Modal>

      <UsersModals
        isInviteModalOpen={isInviteModalOpen}
        onCloseInviteModal={() => setIsInviteModalOpen(false)}
        inviteName={inviteName}
        onInviteNameChange={setInviteName}
        inviteEmail={inviteEmail}
        onInviteEmailChange={setInviteEmail}
        inviteRole={inviteRole}
        onInviteRoleChange={setInviteRole}
        inviteDept={inviteDept}
        onInviteDeptChange={setInviteDept}
        inviteSemester={inviteSemester}
        onInviteSemesterChange={setInviteSemester}
        inviteId={inviteId}
        onInviteIdChange={setInviteId}
        inviteBaseSalary={inviteBaseSalary}
        onInviteBaseSalaryChange={setInviteBaseSalary}
        onCreateUser={handleCreateUser}
        isInviting={isInviting}
        departments={liveDepartments}
        isCsvModalOpen={isCsvModalOpen}
        onCloseCsvModal={() => {
          setIsCsvModalOpen(false);
          setCsvFileName(null);
          setCsvParsedRows([]);
        }}
        onDownloadTemplate={handleDownloadCsvTemplate}
        onProcessCsvImport={handleProcessCsvImport}
        onSelectCsvFile={handleSelectCsvFile}
        csvFileName={csvFileName}
        csvRowCount={csvParsedRows.length}
        editingUser={editingUser}
        onCloseEditModal={() => setEditingUser(null)}
        editRole={editRole}
        onEditRoleChange={setEditRole}
        editDeptKey={editDeptKey}
        onEditDeptKeyChange={setEditDeptKey}
        editSemester={editSemester}
        onEditSemesterChange={setEditSemester}
        editAcademicId={editAcademicId}
        onEditAcademicIdChange={(val) => {
          setEditAcademicId(val);
          if (editIdError) setEditIdError("");
        }}
        editBaseSalary={editBaseSalary}
        onEditBaseSalaryChange={(val) => {
          setEditBaseSalary(val);
          if (editIdError) setEditIdError("");
        }}
        onAutoGenerateEditId={handleAutoGenerateEditId}
        editIdError={editIdError}
        onSaveRoleChanges={handleSaveRoleChanges}
        isDeptAdmin={isDeptAdmin}
      />
    </div>
  );
}
