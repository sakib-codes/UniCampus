import type { Department, Profile } from "@/types/admin";

export type DeptKey = string;
export type RoleTab = "all" | "student" | "teacher" | "admin";

export interface UserRecord {
  id: string;
  profileId: string;
  name: string;
  email: string;
  initials: string;
  role: "admin" | "teacher" | "student";
  roleLabel: string;
  department: string;
  deptKey: DeptKey;
  departmentId: string;
  semesterId?: string | null;
  semesterName?: string | null;
  teacherCode?: string | null;
  studentId?: string | null;
  lastLogin: string;
  isOnlineNow?: boolean;
  status: "active" | "pending" | "suspended" | "rejected";
  statusLabel: string;
  rejectionReason?: string | null;
  verified?: boolean;
  academic_hold?: boolean;
  financial_hold?: boolean;
  hold_reason?: string | null;
  profile: Profile;
}

export const DEPT_META: Record<
  string,
  { id: string; shortLabel: string; fullName: string }
> = {
  cse: {
    id: "dept-cse",
    shortLabel: "Computer Science (CSE)",
    fullName: "Computer Science & Engineering",
  },
  eee: {
    id: "dept-eee",
    shortLabel: "Electrical Eng (EEE)",
    fullName: "Electrical & Electronic Engineering",
  },
  bba: {
    id: "dept-bba",
    shortLabel: "Business Admin (BBA)",
    fullName: "Business Administration",
  },
  pharm: {
    id: "dept-pharm",
    shortLabel: "Pharmacy (PHARM)",
    fullName: "Department of Pharmacy",
  },
  eng: {
    id: "dept-eng",
    shortLabel: "English (ENG)",
    fullName: "Department of English",
  },
  it: {
    id: "all",
    shortLabel: "Central Administration",
    fullName: "Central University Administration",
  },
};

export function resolveDeptKey(profile: Profile, departments?: Department[]): DeptKey {
  if (departments && departments.length > 0) {
    const matched = departments.find(
      (d) =>
        d.id === profile.department_id ||
        (profile.department_name &&
          d.name.toLowerCase() === profile.department_name.toLowerCase()) ||
        (profile.department_id &&
          d.code.toLowerCase() === profile.department_id.replace(/^dept-/i, "").toLowerCase())
    );
    if (matched) return matched.code.toLowerCase();
  }
  if (profile.department_id === "dept-cse") return "cse";
  if (profile.department_id === "dept-eee") return "eee";
  if (profile.department_id === "dept-bba") return "bba";
  if (profile.department_id === "dept-pharm") return "pharm";
  if (profile.department_id === "dept-eng") return "eng";
  const nameLower = (profile.department_name || "").toLowerCase();
  if (nameLower.includes("computer")) return "cse";
  if (nameLower.includes("electrical")) return "eee";
  if (nameLower.includes("business")) return "bba";
  if (nameLower.includes("pharm")) return "pharm";
  if (nameLower.includes("english")) return "eng";
  return "it";
}

export function resolveDepartmentRecord(
  deptKey: string,
  departments: Department[]
): { id: string; code: string; fullName: string } {
  const keyLower = deptKey.toLowerCase();
  if (keyLower === "it" || keyLower === "all") {
    return {
      id: "all",
      code: "IT",
      fullName: "Central University Administration",
    };
  }
  const liveMatch = departments.find(
    (d) =>
      d.code.toLowerCase() === keyLower ||
      d.id.toLowerCase() === keyLower ||
      `dept-${d.code.toLowerCase()}` === keyLower
  );
  if (liveMatch) {
    return {
      id: liveMatch.id,
      code: liveMatch.code,
      fullName: liveMatch.name,
    };
  }
  const fallback = DEPT_META[keyLower];
  if (fallback) {
    return {
      id: fallback.id,
      code: keyLower.toUpperCase(),
      fullName: fallback.fullName,
    };
  }
  return {
    id: `dept-${keyLower}`,
    code: keyLower.toUpperCase(),
    fullName: deptKey.toUpperCase(),
  };
}

export function getInitials(name: string): string {
  const cleaned = name
    .replace(/^(Prof\.|Dr\.|Engr\.|Mr\.|Ms\.)\s+/gi, "")
    .replace(/^(Prof\.|Dr\.)\s+/gi, "")
    .trim();
  const parts = cleaned.split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "UC";
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase();
}

function formatProfileDate(iso?: string | null): string {
  if (!iso) return "—";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "—";
  const now = new Date();
  const isToday =
    d.getFullYear() === now.getFullYear() &&
    d.getMonth() === now.getMonth() &&
    d.getDate() === now.getDate();
  if (isToday) return "Today";
  return d.toLocaleDateString("en-US", {
    month: "short",
    day: "numeric",
    year: "numeric",
  });
}

export function mapProfileToUserRecord(
  profile: Profile,
  index: number,
  departments?: Department[]
): UserRecord {
  const deptKey = resolveDeptKey(profile, departments);
  const shortCode = profile.id.replace(/-/g, "").slice(0, 4).toUpperCase();
  const fallbackId =
    profile.role === "admin"
      ? `ADM-${shortCode || String(index + 1).padStart(4, "0")}`
      : profile.role === "teacher"
        ? `FAC-${shortCode}`
        : `STU-${shortCode}`;
  const displayId = profile.student_id || profile.teacher_code || fallbackId;
  const isOnline = false;

  const rawStatus = profile.account_status;
  const status: "active" | "pending" | "suspended" | "rejected" =
    rawStatus === "rejected"
      ? "rejected"
      : rawStatus === "suspended"
      ? "suspended"
      : rawStatus === "pending" || !profile.is_approved
      ? "pending"
      : "active";

  const statusLabel =
    status === "active"
      ? "Active"
      : status === "rejected"
      ? "Rejected"
      : status === "suspended"
      ? "Suspended"
      : "Pending Verification";

  return {
    id: displayId,
    profileId: profile.id,
    name: profile.full_name,
    email: profile.email,
    initials: getInitials(profile.full_name),
    role: profile.role,
    roleLabel:
      profile.role === "admin"
        ? profile.admin_role === "dept_admin"
          ? "Department Admin"
          : "Admin"
        : profile.role === "teacher"
        ? "Teacher"
        : "Student",
    department:
      profile.department_name ||
      departments?.find((d) => d.code.toLowerCase() === deptKey || d.id === profile.department_id)?.name ||
      DEPT_META[deptKey]?.fullName ||
      "Academic Department",
    deptKey,
    departmentId: profile.department_id,
    semesterId: profile.semester_id,
    semesterName: profile.semester_name,
    teacherCode: profile.teacher_code,
    studentId: profile.student_id,
    lastLogin:
      status === "rejected"
        ? "Awaiting re-application"
        : status === "pending"
        ? "Pending verification"
        : formatProfileDate(profile.created_at),
    isOnlineNow: isOnline && status === "active",
    status,
    statusLabel,
    rejectionReason: profile.rejection_reason || null,
    verified: profile.admin_role === "super_admin",
    academic_hold: Boolean(profile.academic_hold),
    financial_hold: Boolean(profile.financial_hold),
    hold_reason: profile.hold_reason || null,
    profile,
  };
}
