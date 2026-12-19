"use client";

import React, { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  Shield,
  GraduationCap,
  User,
  MoreVertical,
  CheckCircle2,
  KeyRound,
  Eye,
  Ban,
  AlertCircle,
  CreditCard,
  FileSearch,
  Trash2,
  ChevronLeft,
  ChevronRight,
} from "lucide-react";

function getPaginationItems(
  currentPage: number,
  totalPages: number
): (number | "ellipsis-start" | "ellipsis-end")[] {
  if (totalPages <= 7) {
    return Array.from({ length: totalPages }, (_, i) => i + 1);
  }
  const items: (number | "ellipsis-start" | "ellipsis-end")[] = [1];
  const windowStart = Math.max(2, currentPage - 1);
  const windowEnd = Math.min(totalPages - 1, currentPage + 1);
  if (windowStart > 2) items.push("ellipsis-start");
  for (let p = windowStart; p <= windowEnd; p++) items.push(p);
  if (windowEnd < totalPages - 1) items.push("ellipsis-end");
  items.push(totalPages);
  return items;
}
import { Badge, Button, Collapse } from "@/components/ui";
import type { UserRecord } from "./usersData";

interface UserRowProps {
  user: UserRecord;
  canManage: boolean;
  isPopoverOpen: boolean;
  openUpward?: boolean;
  popoverRef: React.RefObject<HTMLDivElement | null>;
  onTogglePopover: (userId: string) => void;
  onEditRole: (user: UserRecord) => void;
  onResetPassword: (user: UserRecord) => void;
  onImpersonate: (user: UserRecord) => void;
  onSuspendToggle: (user: UserRecord) => void;
  onToggleHold?: (user: UserRecord, holdType: "academic" | "financial") => void;
  onApprove?: (user: UserRecord) => void;
  onReject?: (user: UserRecord) => void;
  onReview?: (user: UserRecord) => void;
  onDelete?: (user: UserRecord) => void;
  currentUserEmail?: string;
}

const UserTableRow = React.memo(function UserTableRow({
  user,
  canManage,
  isPopoverOpen,
  openUpward = false,
  popoverRef,
  onTogglePopover,
  onEditRole,
  onResetPassword,
  onImpersonate,
  onSuspendToggle,
  onToggleHold,
  onApprove,
  onReject,
  onReview,
  onDelete,
  currentUserEmail,
}: UserRowProps) {
  const reduceMotion = useReducedMotion();
  const triggerRef = useRef<HTMLButtonElement>(null);
  const [menuPos, setMenuPos] = useState<{
    top?: number;
    bottom?: number;
    right: number;
    openUpward: boolean;
  } | null>(null);
  const isSelf =
    Boolean(currentUserEmail) &&
    user.email.toLowerCase() === (currentUserEmail || "").toLowerCase();

  const updateMenuPos = useCallback(() => {
    const trigger = triggerRef.current;
    if (!trigger) return;
    const rect = trigger.getBoundingClientRect();
    const viewportW = window.innerWidth;
    const viewportH = window.innerHeight;
    const margin = 8;
    const gap = 6;
    const estimatedH = 340;
    const spaceBelow = viewportH - rect.bottom - margin - gap;
    const spaceAbove = rect.top - margin - gap;
    const shouldFlip = openUpward || (spaceBelow < estimatedH && spaceAbove > spaceBelow);
    const right = Math.max(margin, Math.min(viewportW - rect.right, viewportW - 240 - margin));
    setMenuPos({
      top: shouldFlip ? undefined : rect.bottom + gap,
      bottom: shouldFlip ? viewportH - rect.top + gap : undefined,
      right,
      openUpward: shouldFlip,
    });
  }, [openUpward]);

  useLayoutEffect(() => {
    if (!canManage || !isPopoverOpen) return;
    updateMenuPos();
  }, [canManage, isPopoverOpen, updateMenuPos]);

  useEffect(() => {
    if (!canManage || !isPopoverOpen) return;
    window.addEventListener("resize", updateMenuPos);
    window.addEventListener("scroll", updateMenuPos, true);
    return () => {
      window.removeEventListener("resize", updateMenuPos);
      window.removeEventListener("scroll", updateMenuPos, true);
    };
  }, [canManage, isPopoverOpen, updateMenuPos]);

  return (
    <tr
      className={`transition-colors ${
        isPopoverOpen ? "bg-surface-2 relative z-30" : "hover:bg-surface-2/60"
      }`}
    >
      {/* 1. Name & Email */}
      <td className="py-[var(--row-py)] px-4">
        <div className="flex items-center gap-3 min-w-0">
          <div className="w-8 h-8 rounded-full bg-brand-soft border border-brand/25 flex items-center justify-center shrink-0 font-sans text-xs font-semibold text-brand">
            {user.initials}
          </div>
          <div className="min-w-0 max-w-[210px]">
            <div className="font-semibold text-fg flex items-center gap-1.5 truncate">
              <span className="truncate">{user.name}</span>
              {user.verified && (
                <span
                  title="Verified Admin Privileges"
                  className="inline-flex text-brand shrink-0"
                >
                  <CheckCircle2 className="w-3.5 h-3.5" />
                </span>
              )}
            </div>
            <div className="text-xs text-fg-muted font-normal truncate">
              {user.email}
            </div>
          </div>
        </div>
      </td>

      {/* 2. Role Badge */}
      <td className="py-[var(--row-py)] px-3 whitespace-nowrap">
        {user.role === "admin" && (
          <Badge variant="brand">
            <Shield className="w-3 h-3" />
            <span>{user.roleLabel}</span>
          </Badge>
        )}
        {user.role === "teacher" && (
          <Badge variant="brand">
            <GraduationCap className="w-3 h-3" />
            <span>Teacher</span>
          </Badge>
        )}
        {user.role === "student" && (
          <Badge variant="neutral">
            <User className="w-3 h-3" />
            <span>Student</span>
          </Badge>
        )}
      </td>

      {/* 3. User ID / Student ID */}
      <td className="py-[var(--row-py)] px-3 whitespace-nowrap">
        <span className="font-mono text-xs text-fg bg-surface-2 px-2 py-1 rounded border border-line tabular-nums">
          {user.id}
        </span>
      </td>

      {/* 4. Department */}
      <td className="py-[var(--row-py)] px-3 text-fg-muted font-medium max-w-[180px] truncate">
        {user.department}
      </td>

      {/* 5. Last Login */}
      <td className="py-[var(--row-py)] px-3 whitespace-nowrap hidden xl:table-cell">
        <span
          className={`font-sans text-xs ${
            user.isOnlineNow ? "text-success font-medium" : "text-fg-muted"
          }`}
        >
          {user.lastLogin}
        </span>
      </td>

      {/* 6. Account Status */}
      <td className="py-[var(--row-py)] px-3 whitespace-nowrap">
        <div className="flex flex-wrap gap-1 items-center">
          {user.status === "active" && <Badge variant="success">Active</Badge>}
          {user.status === "pending" && (
            <Badge variant="warning">Pending Verification</Badge>
          )}
          {user.status === "rejected" && (
            <span title={user.rejectionReason || "Rejected: awaiting re-application"}>
              <Badge variant="danger">Rejected</Badge>
            </span>
          )}
          {user.status === "suspended" && (
            <Badge variant="danger">Suspended</Badge>
          )}
          {user.academic_hold && (
            <Badge variant="danger">Academic Hold</Badge>
          )}
          {user.financial_hold && (
            <Badge variant="danger">Financial Hold</Badge>
          )}
        </div>
      </td>

      {/* 7. Actions */}
      <td className="py-[var(--row-py)] px-4 text-right whitespace-nowrap relative">
        <div className="inline-flex items-center justify-end gap-1.5">
          {(user.status === "pending" || user.status === "rejected") && (
            <button
              type="button"
              onClick={() => onReview?.(user)}
              title="Review Registration Dossier"
              className="min-h-[36px] px-3 rounded-lg bg-brand-soft hover:bg-brand/20 text-brand border border-brand/25 text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <FileSearch className="w-3.5 h-3.5" />
              <span>Review</span>
            </button>
          )}

          {canManage && (
            <button
              ref={triggerRef}
              type="button"
              data-action-trigger="true"
              onClick={() => onTogglePopover(user.profileId)}
              aria-label={`Manage ${user.name}`}
              className={`min-w-[40px] min-h-[40px] inline-flex items-center justify-center rounded-xl transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                isPopoverOpen
                  ? "bg-surface-2 text-brand border border-brand/40"
                  : "text-fg-muted hover:text-fg hover:bg-surface-2"
              }`}
              title="Manage User Account"
            >
              <MoreVertical className="w-4 h-4" />
            </button>
          )}
        </div>

        {typeof document !== "undefined"
          ? createPortal(
              <AnimatePresence>
                {canManage && isPopoverOpen && menuPos && (
                  <motion.div
                    ref={popoverRef}
                    data-action-menu="true"
                    role="menu"
                    aria-label={`Actions for ${user.name}`}
                    initial={
                      reduceMotion
                        ? { opacity: 1 }
                        : { opacity: 0, scale: 0.96, y: menuPos.openUpward ? 6 : -6 }
                    }
                    animate={{ opacity: 1, scale: 1, y: 0 }}
                    exit={
                      reduceMotion
                        ? { opacity: 0 }
                        : {
                            opacity: 0,
                            scale: 0.96,
                            y: menuPos.openUpward ? 4 : -4,
                            transition: { duration: 0.12, ease: "easeIn" },
                          }
                    }
                    transition={{ duration: 0.16, ease: [0.22, 1, 0.36, 1] }}
                    style={{
                      position: "fixed",
                      top: menuPos.top,
                      bottom: menuPos.bottom,
                      right: menuPos.right,
                      maxHeight: "min(420px, calc(100vh - 16px))",
                    }}
                    className={`w-60 overflow-y-auto bg-surface border border-line rounded-2xl shadow-lg p-1.5 z-[120] text-left ${
                      menuPos.openUpward ? "origin-bottom-right" : "origin-top-right"
                    }`}
                  >
              <div className="px-2.5 py-2 text-xs font-sans text-fg-muted border-b border-line mb-1 flex items-center justify-between gap-2">
                <span className="font-medium">User Actions</span>
                <span className="font-mono text-xs text-brand font-semibold truncate">
                  {user.id}
                </span>
              </div>

              {user.status === "pending" && (
                <>
                  <button
                    type="button"
                    role="menuitem"
                    onClick={() => onApprove?.(user)}
                    className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-success hover:bg-success-light text-xs font-medium transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <CheckCircle2 className="w-3.5 h-3.5 text-success shrink-0" />
                    <span>Approve Registration</span>
                  </button>
                  <button
                    type="button"
                    role="menuitem"
                    onClick={() => onReject?.(user)}
                    className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-danger hover:bg-danger-light text-xs font-medium transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <Ban className="w-3.5 h-3.5 text-danger shrink-0" />
                    <span>Reject Registration</span>
                  </button>
                  <div className="my-1 border-t border-line" />
                </>
              )}

              <button
                type="button"
                role="menuitem"
                onClick={() => onReview?.(user)}
                className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-fg hover:bg-surface-2 hover:text-brand text-xs transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <FileSearch className="w-3.5 h-3.5 text-brand shrink-0" />
                <span className="font-medium">Review Registration Dossier</span>
              </button>

              <button
                type="button"
                role="menuitem"
                onClick={() => onEditRole(user)}
                className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-fg hover:bg-surface-2 hover:text-brand text-xs transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <Shield className="w-3.5 h-3.5 text-fg-muted shrink-0" />
                <span className="font-medium">Edit Role &amp; Academic ID</span>
              </button>

              <button
                type="button"
                role="menuitem"
                onClick={() => onResetPassword(user)}
                className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-fg hover:bg-surface-2 text-xs transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <KeyRound className="w-3.5 h-3.5 text-fg-muted shrink-0" />
                <span className="font-medium">Reset Password</span>
              </button>

              {!isSelf && (
                <button
                  type="button"
                  role="menuitem"
                  onClick={() => onImpersonate(user)}
                  className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-fg hover:bg-surface-2 hover:text-brand text-xs transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                >
                  <Eye className="w-3.5 h-3.5 text-fg-muted shrink-0" />
                  <span className="font-medium">Preview Role View</span>
                </button>
              )}

              {user.role === "student" && (
                <>
                  <div className="my-1 border-t border-line" />
                  <button
                    type="button"
                    role="menuitem"
                    onClick={() => onToggleHold?.(user, "academic")}
                    className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-fg hover:bg-surface-2 text-xs transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <AlertCircle className="w-3.5 h-3.5 text-warning shrink-0" />
                    <span className="font-medium">
                      {user.academic_hold ? "Lift Academic Hold" : "Place Academic Hold"}
                    </span>
                  </button>
                  <button
                    type="button"
                    role="menuitem"
                    onClick={() => onToggleHold?.(user, "financial")}
                    className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-fg hover:bg-surface-2 text-xs transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <CreditCard className="w-3.5 h-3.5 text-warning shrink-0" />
                    <span className="font-medium">
                      {user.financial_hold ? "Lift Financial Hold" : "Place Financial Hold"}
                    </span>
                  </button>
                </>
              )}

              {!isSelf && (
                <>
                  <div className="my-1 border-t border-line" />

                  <button
                    type="button"
                    role="menuitem"
                    onClick={() => onSuspendToggle(user)}
                    className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-warning hover:bg-warning-light text-xs transition-colors font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                  >
                    <Ban className="w-3.5 h-3.5 text-warning shrink-0" />
                    <span>
                      {user.status === "suspended"
                        ? "Unsuspend Account"
                        : "Suspend Account"}
                    </span>
                  </button>

                  {onDelete && (
                    <button
                      type="button"
                      role="menuitem"
                      onClick={() => onDelete(user)}
                      className="w-full min-h-[36px] flex items-center gap-2.5 px-2.5 py-2 rounded-xl text-danger hover:bg-danger-light text-xs transition-colors font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                    >
                      <Trash2 className="w-3.5 h-3.5 text-danger shrink-0" />
                      <span>Delete Account</span>
                    </button>
                  )}
                </>
              )}
                  </motion.div>
                )}
              </AnimatePresence>,
              document.body
            )
          : null}
      </td>
    </tr>
  );
});

const UserMobileCard = React.memo(function UserMobileCard({
  user,
  canManage,
  isPopoverOpen,
  popoverRef,
  onTogglePopover,
  onEditRole,
  onResetPassword,
  onImpersonate,
  onSuspendToggle,
  onToggleHold,
  onReview,
  onDelete,
  currentUserEmail,
}: Omit<UserRowProps, "openUpward">) {
  const isSelf =
    Boolean(currentUserEmail) &&
    user.email.toLowerCase() === (currentUserEmail || "").toLowerCase();

  return (
    <div className="p-4 space-y-3 relative">
      <div className="flex items-start justify-between gap-3">
        <div className="flex items-center gap-3 min-w-0">
          <div className="w-9 h-9 rounded-full bg-brand-soft border border-brand/25 flex items-center justify-center shrink-0 font-sans text-xs font-semibold text-brand">
            {user.initials}
          </div>
          <div className="min-w-0">
            <p className="text-sm font-semibold text-fg truncate">{user.name}</p>
            <p className="text-xs text-fg-muted truncate">{user.email}</p>
          </div>
        </div>

        {canManage && (
          <button
            type="button"
            data-action-trigger="true"
            onClick={() => onTogglePopover(user.profileId)}
            aria-label={`Manage ${user.name}`}
            className="min-w-[44px] min-h-[44px] -mr-2 -mt-1 inline-flex items-center justify-center rounded-xl text-fg-muted hover:text-fg hover:bg-surface-2 cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
          >
            <MoreVertical className="w-4 h-4" />
          </button>
        )}
      </div>

      <div className="flex flex-wrap items-center gap-2 text-xs">
        <span className="font-mono text-fg bg-surface-2 px-2 py-0.5 rounded border border-line tabular-nums">
          {user.id}
        </span>
        <Badge variant={user.role === "student" ? "neutral" : "brand"}>
          {user.roleLabel}
        </Badge>
        {user.status === "active" && <Badge variant="success">Active</Badge>}
        {user.status === "pending" && (
          <Badge variant="warning">Pending Verification</Badge>
        )}
        {user.status === "rejected" && (
          <Badge variant="danger">Rejected</Badge>
        )}
        {user.status === "suspended" && (
          <Badge variant="danger">Suspended</Badge>
        )}
        {user.academic_hold && (
          <Badge variant="danger">Academic Hold</Badge>
        )}
        {user.financial_hold && (
          <Badge variant="danger">Financial Hold</Badge>
        )}
      </div>

      {(user.status === "pending" || user.status === "rejected") && (
        <button
          type="button"
          onClick={() => onReview?.(user)}
          className="w-full min-h-[40px] rounded-lg bg-brand-soft hover:bg-brand/20 text-brand border border-brand/25 text-xs font-semibold flex items-center justify-center gap-1.5 cursor-pointer transition-colors"
        >
          <FileSearch className="w-3.5 h-3.5" />
          <span>Review</span>
        </button>
      )}

      <div className="text-xs text-fg-muted flex items-center justify-between gap-2">
        <span className="truncate">{user.department}</span>
        <span className="font-sans shrink-0">{user.lastLogin}</span>
      </div>

      <Collapse open={canManage && isPopoverOpen} suppressStackMargin spacingClassName="pt-2">
        <div
          ref={popoverRef}
          data-action-menu="true"
          className="p-1.5 rounded-xl bg-surface-2 border border-line grid grid-cols-1 gap-1"
        >
          <button
            type="button"
            onClick={() => onReview?.(user)}
            className="w-full min-h-[44px] flex items-center gap-2.5 px-3 py-2 rounded-lg text-fg hover:bg-surface text-xs font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
          >
            <FileSearch className="w-3.5 h-3.5 text-brand shrink-0" />
            <span>Review Registration Dossier</span>
          </button>
          <button
            type="button"
            onClick={() => onEditRole(user)}
            className="w-full min-h-[44px] flex items-center gap-2.5 px-3 py-2 rounded-lg text-fg hover:bg-surface text-xs font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
          >
            <Shield className="w-3.5 h-3.5 text-fg-muted shrink-0" />
            <span>Edit Role &amp; Academic ID</span>
          </button>
          <button
            type="button"
            onClick={() => onResetPassword(user)}
            className="w-full min-h-[44px] flex items-center gap-2.5 px-3 py-2 rounded-lg text-fg hover:bg-surface text-xs font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
          >
            <KeyRound className="w-3.5 h-3.5 text-fg-muted shrink-0" />
            <span>Reset Password</span>
          </button>
          {!isSelf && (
            <button
              type="button"
              onClick={() => onImpersonate(user)}
              className="w-full min-h-[44px] flex items-center gap-2.5 px-3 py-2 rounded-lg text-fg hover:bg-surface text-xs font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <Eye className="w-3.5 h-3.5 text-fg-muted shrink-0" />
              <span>Preview Role View</span>
            </button>
          )}

          {user.role === "student" && (
            <>
              <button
                type="button"
                onClick={() => onToggleHold?.(user, "academic")}
                className="w-full min-h-[44px] flex items-center gap-2.5 px-3 py-2 rounded-lg text-fg hover:bg-surface text-xs font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <AlertCircle className="w-3.5 h-3.5 text-warning shrink-0" />
                <span>
                  {user.academic_hold ? "Lift Academic Hold" : "Place Academic Hold"}
                </span>
              </button>
              <button
                type="button"
                onClick={() => onToggleHold?.(user, "financial")}
                className="w-full min-h-[44px] flex items-center gap-2.5 px-3 py-2 rounded-lg text-fg hover:bg-surface text-xs font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <CreditCard className="w-3.5 h-3.5 text-warning shrink-0" />
                <span>
                  {user.financial_hold ? "Lift Financial Hold" : "Place Financial Hold"}
                </span>
              </button>
            </>
          )}

          {!isSelf && (
            <>
              <button
                type="button"
                onClick={() => onSuspendToggle(user)}
                className="w-full min-h-[44px] flex items-center gap-2.5 px-3 py-2 rounded-lg text-warning hover:bg-warning-light text-xs font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <Ban className="w-3.5 h-3.5 text-warning shrink-0" />
                <span>
                  {user.status === "suspended"
                    ? "Unsuspend Account"
                    : "Suspend Account"}
                </span>
              </button>
              {onDelete && (
                <button
                  type="button"
                  onClick={() => onDelete(user)}
                  className="w-full min-h-[44px] flex items-center gap-2.5 px-3 py-2 rounded-lg text-danger hover:bg-danger-light text-xs font-medium cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                >
                  <Trash2 className="w-3.5 h-3.5 text-danger shrink-0" />
                  <span>Delete Account</span>
                </button>
              )}
            </>
          )}
        </div>
      </Collapse>
    </div>
  );
});

interface UsersDirectoryTableProps {
  paginatedUsers: UserRecord[];
  totalFilteredCount: number;
  startIdx: number;
  pageSize: number;
  safePage: number;
  totalPages: number;
  openPopoverId: string | null;
  popoverRef: React.RefObject<HTMLDivElement | null>;
  onPageChange: (page: number) => void;
  onClearFilters: () => void;
  onTogglePopover: (userId: string) => void;
  onEditRole: (user: UserRecord) => void;
  onResetPassword: (user: UserRecord) => void;
  onImpersonate: (user: UserRecord) => void;
  onSuspendToggle: (user: UserRecord) => void;
  onToggleHold?: (user: UserRecord, holdType: "academic" | "financial") => void;
  onApprove?: (user: UserRecord) => void;
  onReject?: (user: UserRecord) => void;
  onReview?: (user: UserRecord) => void;
  onDelete?: (user: UserRecord) => void;
  canManageUser?: (profile: UserRecord["profile"]) => boolean;
  currentUserEmail?: string;
  statusSummary?: string;
}

export function UsersDirectoryTable({
  paginatedUsers,
  totalFilteredCount,
  startIdx,
  pageSize,
  safePage,
  totalPages,
  openPopoverId,
  popoverRef,
  onPageChange,
  onClearFilters,
  onTogglePopover,
  onEditRole,
  onResetPassword,
  onImpersonate,
  onSuspendToggle,
  onToggleHold,
  onApprove,
  onReject,
  onReview,
  onDelete,
  canManageUser,
  currentUserEmail,
  statusSummary,
}: UsersDirectoryTableProps) {
  return (
    <div className="bg-surface rounded-2xl border border-line relative overflow-visible">
      {/* DESKTOP TABLE */}
      <div className="hidden md:block w-full overflow-x-auto lg:overflow-visible">
        <table className="w-full text-left border-collapse table-auto">
          <thead>
            <tr className="bg-surface-2 border-b border-line text-xs font-sans text-fg-muted">
              <th className="py-[var(--row-py)] px-4 font-semibold">User</th>
              <th className="py-[var(--row-py)] px-3 font-semibold">Role</th>
              <th className="py-[var(--row-py)] px-3 font-semibold whitespace-nowrap">ID</th>
              <th className="py-[var(--row-py)] px-3 font-semibold">Department</th>
              <th className="py-[var(--row-py)] px-3 font-semibold hidden xl:table-cell whitespace-nowrap">
                Last Login
              </th>
              <th className="py-[var(--row-py)] px-3 font-semibold">Status</th>
              <th className="py-[var(--row-py)] px-4 font-semibold text-right w-16">Actions</th>
            </tr>
          </thead>

          <tbody className="divide-y divide-line text-xs font-sans">
            {paginatedUsers.length === 0 ? (
              <tr>
                <td colSpan={7} className="py-16 text-center text-fg-muted">
                  <div className="flex flex-col items-center justify-center gap-2">
                    <AlertCircle className="w-8 h-8 text-fg-muted/50" />
                    <p className="text-sm font-semibold text-fg">
                      No user accounts matched your filters
                    </p>
                    <p className="text-xs text-fg-muted">
                      Try clearing the search query or adjusting role and department selections.
                    </p>
                    <Button
                      variant="secondary"
                      size="sm"
                      onClick={onClearFilters}
                    >
                      Clear All Filters
                    </Button>
                  </div>
                </td>
              </tr>
            ) : (
              paginatedUsers.map((user, index) => (
                <UserTableRow
                  key={user.profileId}
                  user={user}
                  canManage={canManageUser ? canManageUser(user.profile) : true}
                  isPopoverOpen={openPopoverId === user.profileId}
                  openUpward={
                    index >= paginatedUsers.length - 2 &&
                    paginatedUsers.length > 2
                  }
                  popoverRef={popoverRef}
                  onTogglePopover={onTogglePopover}
                  onEditRole={onEditRole}
                  onResetPassword={onResetPassword}
                  onImpersonate={onImpersonate}
                  onSuspendToggle={onSuspendToggle}
                  onToggleHold={onToggleHold}
                  onApprove={onApprove}
                  onReject={onReject}
                  onReview={onReview}
                  onDelete={onDelete}
                  currentUserEmail={currentUserEmail}
                />
              ))
            )}
          </tbody>
        </table>
      </div>

      {/* MOBILE CARDS */}
      <div className="md:hidden divide-y divide-line">
        {paginatedUsers.length === 0 ? (
          <div className="py-12 px-4 text-center text-fg-muted space-y-2">
            <AlertCircle className="w-8 h-8 text-fg-muted/50 mx-auto" />
            <p className="text-sm font-semibold text-fg">
              No user accounts matched your filters
            </p>
            <p className="text-xs text-fg-muted">
              Try clearing the search query or adjusting filters.
            </p>
            <Button variant="secondary" size="sm" onClick={onClearFilters}>
              Clear All Filters
            </Button>
          </div>
        ) : (
          paginatedUsers.map((user) => (
            <UserMobileCard
              key={user.profileId}
              user={user}
              canManage={canManageUser ? canManageUser(user.profile) : true}
              isPopoverOpen={openPopoverId === user.profileId}
              popoverRef={popoverRef}
              onTogglePopover={onTogglePopover}
              onEditRole={onEditRole}
              onResetPassword={onResetPassword}
              onImpersonate={onImpersonate}
              onSuspendToggle={onSuspendToggle}
              onToggleHold={onToggleHold}
              onApprove={onApprove}
              onReject={onReject}
              onReview={onReview}
              onDelete={onDelete}
              currentUserEmail={currentUserEmail}
            />
          ))
        )}
      </div>

      {/* LIVE TABLE FOOTER */}
      <div className="px-4 sm:px-6 py-3 bg-surface-2 border-t border-line rounded-b-2xl flex flex-col sm:flex-row items-center justify-between gap-3 text-xs">
        <div className="text-fg-muted font-sans tabular-nums">
          Showing{" "}
          <span className="text-fg font-semibold tabular-nums">
            {totalFilteredCount === 0 ? 0 : startIdx + 1}–
            {Math.min(startIdx + pageSize, totalFilteredCount)}
          </span>{" "}
          of{" "}
          <span className="text-fg font-semibold tabular-nums">
            {totalFilteredCount}
          </span>{" "}
          {totalFilteredCount === 1 ? "account" : "accounts"}
          {statusSummary ? (
            <span className="ml-2 text-fg-muted">• {statusSummary}</span>
          ) : null}
        </div>

        {totalPages > 1 ? (
          <nav
            aria-label="Pagination"
            className="flex items-center gap-1.5 font-sans tabular-nums flex-wrap justify-center"
          >
            <button
              type="button"
              disabled={safePage <= 1}
              onClick={() => onPageChange(Math.max(1, safePage - 1))}
              className="h-9 px-3 gap-1 inline-flex items-center justify-center rounded-lg border border-line bg-surface text-fg-muted hover:text-fg hover:bg-surface-2 disabled:opacity-45 disabled:cursor-not-allowed cursor-pointer text-xs leading-none font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <ChevronLeft className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
              <span>Prev</span>
            </button>

            {getPaginationItems(safePage, totalPages).map((item) =>
              typeof item === "number" ? (
                <button
                  key={item}
                  type="button"
                  aria-current={item === safePage ? "page" : undefined}
                  onClick={() => onPageChange(item)}
                  className={`w-9 h-9 inline-flex items-center justify-center rounded-lg border text-xs leading-none cursor-pointer transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                    item === safePage
                      ? "bg-brand border-brand text-on-brand font-semibold"
                      : "bg-surface border-line text-fg-muted hover:text-fg hover:bg-surface-2 font-medium"
                  }`}
                >
                  {item}
                </button>
              ) : (
                <span
                  key={item}
                  aria-hidden="true"
                  className="w-7 h-9 inline-flex items-center justify-center text-fg-muted text-xs select-none"
                >
                  …
                </span>
              )
            )}

            <button
              type="button"
              disabled={safePage >= totalPages}
              onClick={() => onPageChange(Math.min(totalPages, safePage + 1))}
              className="h-9 px-3 gap-1 inline-flex items-center justify-center rounded-lg border border-line bg-surface text-fg-muted hover:text-fg hover:bg-surface-2 disabled:opacity-45 disabled:cursor-not-allowed cursor-pointer text-xs leading-none font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <span>Next</span>
              <ChevronRight className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
            </button>
          </nav>
        ) : (
          <span className="text-[11px] text-fg-muted">Synced live with Supabase</span>
        )}
      </div>
    </div>
  );
}
