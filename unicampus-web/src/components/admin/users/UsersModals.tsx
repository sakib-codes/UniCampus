"use client";

import { Select } from "@/components/ui/Select";

import React, { useRef } from "react";
import { UserPlus, Upload, Shield, FileSpreadsheet, Download, CheckCircle2, Hash } from "lucide-react";
import { Button, Collapse, Modal } from "@/components/ui";
import { CANONICAL_DEPARTMENTS } from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";
import type { Department } from "@/types/admin";
import { DEPT_META, type DeptKey, type UserRecord } from "./usersData";

interface UsersModalsProps {
  isInviteModalOpen: boolean;
  onCloseInviteModal: () => void;
  inviteName: string;
  onInviteNameChange: (v: string) => void;
  inviteEmail: string;
  onInviteEmailChange: (v: string) => void;
  inviteRole: "student" | "teacher" | "admin";
  onInviteRoleChange: (v: "student" | "teacher" | "admin") => void;
  inviteDept: DeptKey;
  onInviteDeptChange: (v: DeptKey) => void;
  inviteSemester?: string;
  onInviteSemesterChange?: (v: string) => void;
  inviteId: string;
  onInviteIdChange: (v: string) => void;
  inviteBaseSalary?: string;
  onInviteBaseSalaryChange?: (v: string) => void;
  onCreateUser: (e: React.FormEvent) => void;
  isInviting?: boolean;
  departments?: Department[];

  isCsvModalOpen: boolean;
  onCloseCsvModal: () => void;
  onDownloadTemplate: () => void;
  onProcessCsvImport: () => void;
  onSelectCsvFile?: (file: File) => void;
  csvFileName?: string | null;
  csvRowCount?: number;

  editingUser: UserRecord | null;
  onCloseEditModal: () => void;
  editRole: "student" | "teacher" | "admin";
  onEditRoleChange: (v: "student" | "teacher" | "admin") => void;
  editDeptKey: DeptKey;
  onEditDeptKeyChange: (v: DeptKey) => void;
  editSemester?: string;
  onEditSemesterChange?: (v: string) => void;
  editAcademicId?: string;
  onEditAcademicIdChange?: (v: string) => void;
  editBaseSalary?: string;
  onEditBaseSalaryChange?: (v: string) => void;
  onAutoGenerateEditId?: () => void;
  editIdError?: string;
  onSaveRoleChanges: () => void;
  isDeptAdmin?: boolean;
}

export function UsersModals({
  isInviteModalOpen,
  onCloseInviteModal,
  inviteName,
  onInviteNameChange,
  inviteEmail,
  onInviteEmailChange,
  inviteRole,
  onInviteRoleChange,
  inviteDept,
  onInviteDeptChange,
  inviteSemester = "1st Semester",
  onInviteSemesterChange,
  inviteId,
  onInviteIdChange,
  inviteBaseSalary = "",
  onInviteBaseSalaryChange,
  onCreateUser,
  isInviting = false,
  departments = [],
  isCsvModalOpen,
  onCloseCsvModal,
  onDownloadTemplate,
  onProcessCsvImport,
  onSelectCsvFile,
  csvFileName = null,
  csvRowCount = 0,
  editingUser,
  onCloseEditModal,
  editRole,
  onEditRoleChange,
  editDeptKey,
  onEditDeptKeyChange,
  editSemester = "1st Semester",
  onEditSemesterChange,
  editAcademicId = "",
  onEditAcademicIdChange,
  editBaseSalary = "",
  onEditBaseSalaryChange,
  onAutoGenerateEditId,
  editIdError = "",
  onSaveRoleChanges,
  isDeptAdmin = false,
}: UsersModalsProps) {
  const csvInputRef = useRef<HTMLInputElement>(null);

  const deptSelectOptions =
    departments.length > 0
      ? [
          ...departments.map((d) => ({
            value: d.code.toLowerCase(),
            label: `${d.name} (${d.code})`,
          })),
          ...(!isDeptAdmin
            ? [{ value: "it", label: "Central University Administration" }]
            : []),
        ]
      : [
          ...CANONICAL_DEPARTMENTS.map((d) => {
            const key = d.code.toLowerCase();
            return {
              value: key,
              label: DEPT_META[key]?.fullName || d.name,
            };
          }),
          ...(!isDeptAdmin
            ? [{ value: "it", label: "Central University Administration" }]
            : []),
        ];
  return (
    <>
      {/* MODAL 1: Invite / Add New User */}
      <Modal
        open={isInviteModalOpen}
        onClose={onCloseInviteModal}
        icon={<UserPlus className="w-5 h-5" aria-hidden="true" />}
        title="Invite & Provision User"
        description="Create institutional identity credentials"
        footer={
          <>
            <Button variant="secondary" size="sm" onClick={onCloseInviteModal}>
              Cancel
            </Button>
            <Button type="submit" form="invite-user-form" variant="primary" size="sm" disabled={isInviting}>
              {isInviting ? "Provisioning..." : "Send Invitation"}
            </Button>
          </>
        }
      >
            <form id="invite-user-form" onSubmit={onCreateUser} className="space-y-4">
              <div>
                <label
                  htmlFor="invite-user-name"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Full Legal Name
                </label>
                <input
                  id="invite-user-name"
                  type="text"
                  required
                  placeholder="e.g. Dr. Sabrina Noor or Tanvir Mahmud"
                  value={inviteName}
                  onChange={(e) => onInviteNameChange(e.target.value)}
                  className="w-full min-h-[44px] bg-surface-2 border border-line focus:border-brand rounded-xl px-3.5 py-2 text-xs text-fg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                />
              </div>

              <div>
                <label
                  htmlFor="invite-user-email"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Institutional Email
                </label>
                <input
                  id="invite-user-email"
                  type="email"
                  required
                  placeholder="e.g. user@unicampus.edu"
                  value={inviteEmail}
                  onChange={(e) => onInviteEmailChange(e.target.value)}
                  className="w-full min-h-[44px] bg-surface-2 border border-line focus:border-brand rounded-xl px-3.5 py-2 text-xs text-fg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                />
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label
                    htmlFor="invite-user-role"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Role Privilege
                  </label>
                  <Select
                    id="invite-user-role"
                    ariaLabel="Role Privilege"
                    value={inviteRole}
                    onChange={(val) =>
                      onInviteRoleChange(val as "student" | "teacher" | "admin")
                    }
                    options={[
                      { value: "student", label: "Student" },
                      { value: "teacher", label: "Teacher / Faculty" },
                      ...(!isDeptAdmin
                        ? [{ value: "admin", label: "Administrator" }]
                        : []),
                    ]}
                    size="md"
                    variant="surface2"
                  />
                </div>

                <div>
                  <label
                    htmlFor="invite-user-dept"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Department
                  </label>
                  <Select
                    id="invite-user-dept"
                    ariaLabel="Department"
                    value={inviteDept}
                    disabled={isDeptAdmin}
                    onChange={(val) => onInviteDeptChange(val as DeptKey)}
                    options={deptSelectOptions}
                    size="md"
                    variant="surface2"
                  />
                </div>
              </div>

              {inviteRole === "student" && (
                <div>
                  <label
                    htmlFor="invite-user-semester"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Assigned Semester
                  </label>
                  <Select
                    id="invite-user-semester"
                    ariaLabel="Assigned Semester"
                    value={inviteSemester}
                    onChange={(val) => onInviteSemesterChange?.(val)}
                    options={adminService
                      .getDepartmentSemesters(inviteDept)
                      .map((sem) => ({ value: sem, label: sem }))}
                    size="md"
                    variant="surface2"
                  />
                </div>
              )}

              <div>
                <label
                  htmlFor="invite-user-id"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Student ID / Faculty Code (Optional)
                </label>
                <input
                  id="invite-user-id"
                  type="text"
                  placeholder="Auto-generated if left blank"
                  value={inviteId}
                  onChange={(e) => onInviteIdChange(e.target.value)}
                  className="w-full min-h-[44px] bg-surface-2 border border-line focus:border-brand rounded-xl px-3.5 py-2 text-xs font-sans text-fg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                />
              </div>

              {inviteRole === "teacher" && !isDeptAdmin && onInviteBaseSalaryChange && (
                <div>
                  <label
                    htmlFor="invite-user-base-salary"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Base Monthly Salary (BDT, Optional)
                  </label>
                  <input
                    id="invite-user-base-salary"
                    type="number"
                    min="0"
                    step="100"
                    placeholder="Leave blank for designation default"
                    value={inviteBaseSalary}
                    onChange={(e) => onInviteBaseSalaryChange(e.target.value)}
                    className="w-full min-h-[44px] bg-surface-2 border border-line focus:border-brand rounded-xl px-3.5 py-2 text-xs font-sans tabular-nums text-fg focus:outline-none focus:ring-2 focus:ring-brand/15"
                  />
                </div>
              )}

            </form>
      </Modal>

      {/* MODAL 2: Bulk Import CSV */}
      <Modal
        open={isCsvModalOpen}
        onClose={onCloseCsvModal}
        icon={<FileSpreadsheet className="w-5 h-5" aria-hidden="true" />}
        title="Bulk Import User Accounts"
        description="Upload batch roster via CSV or XLSX file"
        footer={
          <>
            <Button variant="secondary" size="sm" onClick={onCloseCsvModal}>
              Cancel
            </Button>
            <Button variant="primary" size="sm" onClick={onProcessCsvImport}>
              Process CSV Import
            </Button>
          </>
        }
      >
            <div className="space-y-4">
              <input
                ref={csvInputRef}
                type="file"
                accept=".csv,text/csv"
                className="hidden"
                onChange={(e) => {
                  const file = e.target.files?.[0];
                  if (file) onSelectCsvFile?.(file);
                  e.target.value = "";
                }}
              />
              <button
                type="button"
                onClick={() => csvInputRef.current?.click()}
                onDragOver={(e) => e.preventDefault()}
                onDrop={(e) => {
                  e.preventDefault();
                  const file = e.dataTransfer.files?.[0];
                  if (file) onSelectCsvFile?.(file);
                }}
                className="w-full border-2 border-dashed border-line hover:border-brand rounded-2xl p-8 flex flex-col items-center justify-center text-center transition-colors bg-surface-2/60 cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <div className="w-12 h-12 rounded-2xl bg-brand-soft text-brand flex items-center justify-center mb-3">
                  {csvFileName ? (
                    <CheckCircle2 className="w-6 h-6 text-success" />
                  ) : (
                    <Upload className="w-6 h-6" />
                  )}
                </div>
                {csvFileName ? (
                  <>
                    <p className="text-xs font-semibold text-fg">{csvFileName}</p>
                    <p className="text-xs text-success font-medium mt-1 tabular-nums">
                      {csvRowCount} valid user {csvRowCount === 1 ? "row" : "rows"} ready to import
                    </p>
                  </>
                ) : (
                  <>
                    <p className="text-xs font-semibold text-fg">
                      Drag and drop roster CSV here, or{" "}
                      <span className="text-brand underline">browse</span>
                    </p>
                    <p className="text-xs text-fg-muted mt-1">
                      Columns: full_name, email, role, department_code, semester_name, academic_id
                    </p>
                  </>
                )}
              </button>

              <div className="flex items-center justify-between gap-2 p-3 rounded-xl bg-surface-2 border border-line text-xs">
                <div className="flex items-center gap-2">
                  <FileSpreadsheet className="w-4 h-4 text-fg-muted shrink-0" />
                  <span className="text-fg-muted">
                    Need the correct header format?
                  </span>
                </div>
                <button
                  type="button"
                  onClick={onDownloadTemplate}
                  className="flex items-center gap-1.5 text-brand hover:underline font-semibold cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded px-1"
                >
                  <Download className="w-3.5 h-3.5" />
                  <span>Download Template</span>
                </button>
              </div>

            </div>
      </Modal>

      {/* MODAL 3: Edit Role & Permissions */}
      <Modal
        open={Boolean(editingUser)}
        onClose={onCloseEditModal}
        className="max-w-md"
        icon={<Shield className="w-5 h-5" aria-hidden="true" />}
        title="Edit User Role & Academic ID"
        description={
          editingUser ? (
            <span className="font-sans">
              <span className="font-mono">{editingUser.id}</span> • {editingUser.name}
            </span>
          ) : undefined
        }
        footer={
          <>
            <Button variant="secondary" size="sm" onClick={onCloseEditModal}>
              Cancel
            </Button>
            <Button variant="primary" size="sm" onClick={onSaveRoleChanges}>
              Save Changes
            </Button>
          </>
        }
      >
            {editingUser && (
            <div className="space-y-4">
              <div>
                <label
                  htmlFor="edit-user-role"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Assigned Role
                </label>
                <Select
                  id="edit-user-role"
                  ariaLabel="Assigned Role"
                  value={editRole}
                  onChange={(val) =>
                    onEditRoleChange(val as "student" | "teacher" | "admin")
                  }
                  options={[
                    { value: "student", label: "Student" },
                    { value: "teacher", label: "Teacher / Faculty" },
                    ...(!isDeptAdmin
                      ? [{ value: "admin", label: "Administrator" }]
                      : []),
                  ]}
                  size="md"
                  variant="surface2"
                />
              </div>

              <div>
                <label
                  htmlFor="edit-user-dept"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  Academic Department
                </label>
                <Select
                  id="edit-user-dept"
                  ariaLabel="Academic Department"
                  value={editDeptKey}
                  disabled={isDeptAdmin}
                  onChange={(val) => onEditDeptKeyChange(val as DeptKey)}
                  options={deptSelectOptions}
                  size="md"
                  variant="surface2"
                />
              </div>

              {/* Dynamic Role Fields */}
              {editRole === "student" && (
                <div>
                  <label
                    htmlFor="edit-user-semester"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Assigned Semester &amp; Batch
                  </label>
                  <Select
                    id="edit-user-semester"
                    ariaLabel="Assigned Semester and Batch"
                    value={editSemester}
                    onChange={(val) => onEditSemesterChange?.(val)}
                    options={adminService
                      .getDepartmentSemesters(editDeptKey)
                      .map((sem) => ({
                        value: sem,
                        label: sem,
                      }))}
                    size="md"
                    variant="surface2"
                  />
                </div>
              )}

              {/* Editable Academic / Institutional ID (Student ID or Faculty Code) */}
              <div>
                <label
                  htmlFor="edit-user-academic-id"
                  className="block text-xs font-semibold text-fg-muted mb-1.5"
                >
                  {editRole === "student"
                    ? "Student Academic ID"
                    : editRole === "teacher"
                    ? "Teacher Code / Faculty ID"
                    : "Admin / Staff ID"}
                </label>
                <div className="flex items-center gap-2">
                  <input
                    id="edit-user-academic-id"
                    type="text"
                    placeholder={
                      editRole === "student"
                        ? "e.g. 26-CSE-1001"
                        : "e.g. FAC-CSE-1040"
                    }
                    value={editAcademicId}
                    onChange={(e) => onEditAcademicIdChange?.(e.target.value)}
                    className={`flex-1 min-w-0 h-11 bg-surface-2 border rounded-xl px-3.5 py-2 text-xs text-fg focus:outline-none focus:ring-2 font-mono transition-colors ${
                      editIdError
                        ? "border-danger focus:border-danger focus:ring-danger/15"
                        : "border-line focus:border-brand focus:ring-brand/15"
                    }`}
                  />
                  {onAutoGenerateEditId && (
                    <button
                      type="button"
                      onClick={onAutoGenerateEditId}
                      title="Generate ID using active Admin format"
                      className="h-11 px-3 rounded-xl bg-brand-soft hover:bg-brand/15 text-brand border border-brand/25 text-xs font-semibold inline-flex items-center gap-1.5 shrink-0 whitespace-nowrap transition-colors cursor-pointer"
                    >
                      <Hash className="w-3.5 h-3.5" aria-hidden="true" />
                      <span>Auto-ID</span>
                    </button>
                  )}
                </div>
                <Collapse open={Boolean(editIdError)} suppressStackMargin spacingClassName="pt-2">
                  <p role="alert" className="text-xs font-semibold text-danger">
                    {editIdError}
                  </p>
                </Collapse>
              </div>

              {editRole === "teacher" && !isDeptAdmin && onEditBaseSalaryChange && (
                <div>
                  <label
                    htmlFor="edit-user-base-salary"
                    className="block text-xs font-semibold text-fg-muted mb-1.5"
                  >
                    Base Monthly Salary (BDT, Optional)
                  </label>
                  <input
                    id="edit-user-base-salary"
                    type="number"
                    min="0"
                    step="100"
                    placeholder="Leave blank to use designation default"
                    value={editBaseSalary}
                    onChange={(e) => onEditBaseSalaryChange(e.target.value)}
                    className="w-full min-h-[44px] bg-surface-2 border border-line focus:border-brand rounded-xl px-3.5 py-2 text-xs font-sans tabular-nums text-fg focus:outline-none focus:ring-2 focus:ring-brand/15"
                  />
                  <p className="mt-1 text-xs text-fg-muted">
                    Used by monthly payroll generation when greater than 0.
                  </p>
                </div>
              )}
            </div>
            )}
      </Modal>
    </>
  );
}
