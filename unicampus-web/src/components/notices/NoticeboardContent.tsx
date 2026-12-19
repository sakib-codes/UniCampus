"use client";

import React, { useState, useMemo, useCallback, useEffect, useDeferredValue } from "react";
import { useSearchParams } from "next/navigation";
import { Search, X } from "lucide-react";
import { EmptyState } from "@/components/ui/EmptyState";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useLanguage } from "@/context/LanguageContext";
import { useActiveAcademicTerm } from "@/lib/adminSettings";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { Notice } from "@/types/admin";
import {
  OFFICIAL_NOTICES,
  resolveNoticeById,
  type NoticeItem,
} from "./noticeData";
import { NoticeInboxRow } from "./NoticeInboxRow";
import { NoticeCircularCanvas } from "./NoticeCircularCanvas";

function mapAdminNoticeToNoticeItem(notice: Notice): NoticeItem {
  let category: NoticeItem["category"] = "ACADEMIC";
  let categoryKey: NoticeItem["categoryKey"] = "academic";
  let categoryColor = {
    bg: "bg-brand-soft",
    text: "text-brand",
    border: "border-brand/30",
  };

  const catLower = (notice.category || "").toLowerCase();
  if (catLower.includes("exam")) {
    category = "EXAM SCHEDULE";
    categoryKey = "exam";
    categoryColor = {
      bg: "bg-brand-soft",
      text: "text-brand",
      border: "border-brand/30",
    };
  } else if (catLower.includes("event")) {
    category = "EVENTS";
    categoryKey = "events";
    categoryColor = {
      bg: "bg-success-light",
      text: "text-success",
      border: "border-success/30",
    };
  } else if (catLower.includes("admin") || catLower.includes("emergency")) {
    category = "ADMINISTRATION";
    categoryKey = "admin";
    categoryColor = {
      bg: "bg-warning-light",
      text: "text-warning",
      border: "border-warning/30",
    };
  }

  const d = new Date(notice.created_at);
  const dateStr = isNaN(d.getTime())
    ? "October 24, 2026"
    : d.toLocaleDateString("en-US", { month: "long", day: "numeric", year: "numeric" });
  const timeStr = isNaN(d.getTime())
    ? "10:00 AM"
    : d.toLocaleTimeString("en-US", { hour: "2-digit", minute: "2-digit" });

  const parsedAttachments: { name: string; url: string }[] = [];
  if (Array.isArray(notice.attachments)) {
    for (const rawAtt of notice.attachments) {
      if (typeof rawAtt !== "string" || !rawAtt.trim()) continue;
      const trimmed = rawAtt.trim();
      if (trimmed.includes("::")) {
        const [rawName, ...rest] = trimmed.split("::");
        const url = rest.join("::").trim();
        if (!url || url.startsWith("blob:")) continue;
        parsedAttachments.push({
          name: rawName.trim() || url.split("/").pop() || "Attachment",
          url,
        });
      } else if (!trimmed.startsWith("blob:") && /^https?:\/\/|^\//.test(trimmed)) {
        parsedAttachments.push({
          name: trimmed.split("/").pop()?.split("?")[0] || "Attachment",
          url: trimmed,
        });
      }
    }
  }
  const attachmentName = parsedAttachments[0]?.name;

  const paragraphs = notice.body.split("\n\n").map((p) => p.trim()).filter(Boolean);

  return {
    id: notice.id,
    refNo: `UC/NOT/${notice.id.slice(-6).toUpperCase()}`,
    category,
    categoryKey,
    categoryColor,
    title: notice.title,
    summary: notice.body.slice(0, 140) + (notice.body.length > 140 ? "..." : ""),
    body: paragraphs.length > 0 ? paragraphs : [notice.body],
    author: notice.author_name || "Central Administration",
    authorDesignation: "Authorized Registrar",
    authorCouncil: "UniCampus Academic Council & Exam Directorate",
    department: notice.department_name || "Campus Wide",
    dateStr,
    timeStr,
    academicSession: ACTIVE_TERM,
    targetAudience:
      notice.target_role === "all"
        ? "All Campus"
        : notice.target_role === "student"
          ? "Students"
          : notice.target_role === "teacher"
            ? "Faculty & Staff"
            : notice.target_role === "admin"
              ? "Administration"
              : "Targeted Audience",
    pinnedUrgent: notice.pinned,
    attachmentName,
    attachments: parsedAttachments.length > 0 ? parsedAttachments : undefined,
    sha256: `sha256-${notice.id.slice(0, 8)}`,
  };
}

interface NoticeboardContentProps {
  initialNoticeId?: string;
}

type CategoryTab =
  | "ALL"
  | "ACADEMIC"
  | "EXAM"
  | "EVENTS"
  | "ADMIN"
  | "URGENT"
  | "SAVED";

const NOTICE_BOOKMARKS_STORAGE_KEY = "unicampus_notice_bookmarks_v1";

export function NoticeboardContent({
  initialNoticeId,
}: NoticeboardContentProps) {
  const { currentUser } = useAdminAuth();
  const { t } = useLanguage();
  const activeAcademicTerm = useActiveAcademicTerm();
  const searchParams = useSearchParams();
  const rawId = initialNoticeId || searchParams.get("id") || undefined;
  const isLive = supabaseSyncBridge.isLive();

  const [adminNotices, setAdminNotices] = useState<Notice[]>([]);

  const loadAdminNotices = useCallback(() => {
    try {
      const all = adminService.getNotices();
      const userDeptId = currentUser?.department_id?.trim() || "";
      const userDeptName = currentUser?.department_name?.trim().toLowerCase() || "";
      const studentNotices = all.filter((n) => {
        if (n.status === "Draft" || n.status === "Archived") return false;
        const roleMatch =
          !n.target_role || n.target_role === "student" || n.target_role === "all";
        if (!roleMatch) return false;
        if (n.department_id) {
          return !userDeptId || n.department_id === userDeptId;
        }
        const nDept = (n.department_name || "").trim().toLowerCase();
        if (
          !nDept ||
          nDept === "campus wide" ||
          nDept === "all departments" ||
          nDept === "general"
        ) {
          return true;
        }
        return !userDeptName || nDept === userDeptName;
      });
      setAdminNotices(studentNotices);
    } catch {
      // ignore
    }
  }, [currentUser]);

  useEffect(() => {
    void adminService.hydrateFromSupabase();
    queueMicrotask(() => {
      loadAdminNotices();
    });

    const handleUpdate = () => {
      loadAdminNotices();
    };
    window.addEventListener("unicampus:notices-updated", handleUpdate);
    window.addEventListener("storage", handleUpdate);
    return () => {
      window.removeEventListener("unicampus:notices-updated", handleUpdate);
      window.removeEventListener("storage", handleUpdate);
    };
  }, [loadAdminNotices]);

  const allNotices: NoticeItem[] = useMemo(() => {
    const mappedAdmin = adminNotices.map(mapAdminNoticeToNoticeItem);
    if (isLive) {
      return mappedAdmin;
    }
    const officialFiltered = OFFICIAL_NOTICES.filter(
      (off) => !mappedAdmin.some((adm) => adm.id === off.id)
    );
    return [...mappedAdmin, ...officialFiltered];
  }, [adminNotices, isLive]);

  const defaultResolved = useMemo<NoticeItem | null>(() => {
    if (rawId) {
      const found = allNotices.find((n) => n.id === rawId);
      if (found) return found;
    }
    if (allNotices.length > 0) {
      return allNotices[0];
    }
    return isLive ? null : resolveNoticeById(rawId);
  }, [rawId, allNotices, isLive]);

  const [selectedId, setSelectedId] = useState<string>(defaultResolved?.id || "");
  const [mobileView, setMobileView] = useState<"list" | "reader">(
    rawId ? "reader" : "list"
  );
  const [selectedCategory, setSelectedCategory] = useState<CategoryTab>("ALL");
  const [searchQuery, setSearchQuery] = useState("");
  const deferredSearchQuery = useDeferredValue(searchQuery);
  const [bookmarkedIds, setBookmarkedIds] = useState<string[]>([]);

  useEffect(() => {
    queueMicrotask(() => {
      try {
        const raw = localStorage.getItem(NOTICE_BOOKMARKS_STORAGE_KEY);
        if (!raw) return;
        const parsed = JSON.parse(raw);
        if (Array.isArray(parsed)) {
          setBookmarkedIds(parsed.filter((id): id is string => typeof id === "string"));
        }
      } catch {
        // ignore storage errors
      }
    });
  }, []);

  // Update selected notice if initialNoticeId prop changes
  React.useEffect(() => {
    if (initialNoticeId) {
      queueMicrotask(() => {
        const found = allNotices.find((n) => n.id === initialNoticeId);
        const resolved = found || (isLive ? allNotices[0] ?? null : resolveNoticeById(initialNoticeId));
        setSelectedId(resolved?.id || "");
        setMobileView("reader");
      });
    }
  }, [initialNoticeId, allNotices, isLive]);

  // Active notice item
  const activeNotice: NoticeItem | null = useMemo(() => {
    return (
      allNotices.find((n) => n.id === selectedId) ||
      allNotices[0] ||
      (isLive ? null : resolveNoticeById(selectedId))
    );
  }, [allNotices, selectedId, isLive]);

  const isBookmarked = useMemo(() => {
    if (!activeNotice) return false;
    return bookmarkedIds.includes(activeNotice.id);
  }, [bookmarkedIds, activeNotice]);

  const toggleBookmark = useCallback(() => {
    if (!activeNotice) return;
    setBookmarkedIds((prev) => {
      const next = prev.includes(activeNotice.id)
        ? prev.filter((id) => id !== activeNotice.id)
        : [...prev, activeNotice.id];
      try {
        localStorage.setItem(NOTICE_BOOKMARKS_STORAGE_KEY, JSON.stringify(next));
      } catch {
        // ignore quota errors
      }
      return next;
    });
  }, [activeNotice]);

  // Filter and sort notices
  const filteredNotices = useMemo(() => {
    return allNotices.filter((notice) => {
      // Category filter
      if (selectedCategory === "SAVED") {
        if (!bookmarkedIds.includes(notice.id)) return false;
      } else if (selectedCategory === "URGENT") {
        if (!notice.pinnedUrgent) return false;
      } else if (selectedCategory === "EXAM") {
        if (notice.categoryKey !== "exam") return false;
      } else if (selectedCategory === "ACADEMIC") {
        if (notice.categoryKey !== "academic") return false;
      } else if (selectedCategory === "EVENTS") {
        if (notice.categoryKey !== "events") return false;
      } else if (selectedCategory === "ADMIN") {
        if (notice.categoryKey !== "admin") return false;
      }

      // Search query filter
      if (deferredSearchQuery.trim()) {
        const q = deferredSearchQuery.toLowerCase().trim();
        const matchesTitle = notice.title.toLowerCase().includes(q);
        const matchesRef = notice.refNo.toLowerCase().includes(q);
        const matchesDept = notice.department.toLowerCase().includes(q);
        const matchesSummary = notice.summary.toLowerCase().includes(q);
        if (!matchesTitle && !matchesRef && !matchesDept && !matchesSummary) {
          return false;
        }
      }

      return true;
    }).sort((a, b) => {
      // Pinned notices first
      if (a.pinnedUrgent && !b.pinnedUrgent) return -1;
      if (!a.pinnedUrgent && b.pinnedUrgent) return 1;
      return 0;
    });
  }, [allNotices, selectedCategory, deferredSearchQuery, bookmarkedIds]);

  const handleSelectNotice = useCallback((id: string) => {
    setSelectedId(id);
    setMobileView("reader");
    if (typeof window !== "undefined") {
      window.history.replaceState(null, "", `/notices/${id}`);
    }
  }, []);

  const handleResetFilters = useCallback(() => {
    setSelectedCategory("ALL");
    setSearchQuery("");
  }, []);

  return (
    <div className="h-full w-full flex flex-col overflow-hidden bg-canvas">
      {/* Zone 1 — Sleek Full-Width Command & Filter Bar */}
      <nav
        aria-label="Noticeboard filter and search bar"
        className="h-auto lg:h-14 px-4 sm:px-6 py-2.5 lg:py-0 bg-surface border-b border-line flex flex-wrap lg:flex-nowrap items-center justify-between gap-3 shrink-0"
      >
        {/* Left Cluster: Category Filter Rail */}
        <div className="overflow-x-auto flex items-center gap-1.5 py-1">
          <button
            type="button"
            onClick={() => setSelectedCategory("ALL")}
            className={`h-8 px-3 rounded-lg text-xs transition-colors shrink-0 ${
              selectedCategory === "ALL"
                ? "bg-brand-soft text-brand font-semibold"
                : "font-medium text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
          >
            {t.notices.allNotices} ({allNotices.length})
          </button>

          <button
            type="button"
            onClick={() => setSelectedCategory("ACADEMIC")}
            className={`h-8 px-3 rounded-lg text-xs transition-colors shrink-0 ${
              selectedCategory === "ACADEMIC"
                ? "bg-brand-soft text-brand font-semibold"
                : "font-medium text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
          >
            {t.notices.academic}
          </button>

          <button
            type="button"
            onClick={() => setSelectedCategory("EXAM")}
            className={`h-8 px-3 rounded-lg text-xs transition-colors shrink-0 ${
              selectedCategory === "EXAM"
                ? "bg-brand-soft text-brand font-semibold"
                : "font-medium text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
          >
            {t.notices.examSchedule}
          </button>

          <button
            type="button"
            onClick={() => setSelectedCategory("EVENTS")}
            className={`h-8 px-3 rounded-lg text-xs transition-colors shrink-0 ${
              selectedCategory === "EVENTS"
                ? "bg-brand-soft text-brand font-semibold"
                : "font-medium text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
          >
            {t.notices.events}
          </button>

          <button
            type="button"
            onClick={() => setSelectedCategory("ADMIN")}
            className={`h-8 px-3 rounded-lg text-xs transition-colors shrink-0 ${
              selectedCategory === "ADMIN"
                ? "bg-brand-soft text-brand font-semibold"
                : "font-medium text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
          >
            {t.notices.administration}
          </button>

          <button
            type="button"
            onClick={() => setSelectedCategory("URGENT")}
            className={`h-8 px-3 rounded-lg text-xs transition-colors shrink-0 inline-flex items-center gap-1.5 ${
              selectedCategory === "URGENT"
                ? "bg-danger-light text-danger font-semibold"
                : "font-medium text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
          >
            <span className="w-1.5 h-1.5 rounded-full bg-danger shrink-0" />
            <span>{t.notices.urgent}</span>
          </button>

          <button
            type="button"
            onClick={() => setSelectedCategory("SAVED")}
            className={`h-8 px-3 rounded-lg text-xs transition-colors shrink-0 ${
              selectedCategory === "SAVED"
                ? "bg-brand-soft text-brand font-semibold"
                : "font-medium text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
          >
            {t.notices.saved} ({bookmarkedIds.length})
          </button>
        </div>

        {/* Right Cluster: Search Input */}
        <div className="w-full sm:w-72 xl:w-80 relative shrink-0">
          <Search className="w-4 h-4 text-fg-muted absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
          <input
            type="text"
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            placeholder="Search notices, ref no, or dept..."
            className="w-full h-9 pl-9 pr-9 bg-surface-2/70 border border-line rounded-lg text-xs sm:text-sm text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
          />
          {searchQuery ? (
            <button
              type="button"
              aria-label="Clear search"
              onClick={() => setSearchQuery("")}
              className="absolute right-2.5 top-1/2 -translate-y-1/2 text-fg-muted hover:text-fg p-0.5 rounded transition-colors"
            >
              <X className="w-3.5 h-3.5" />
            </button>
          ) : (
            <kbd className="hidden sm:inline-flex absolute right-2.5 top-1/2 -translate-y-1/2 px-1.5 py-0.5 text-[10px] font-mono text-fg-muted bg-surface border border-line rounded">
              /
            </kbd>
          )}
        </div>
      </nav>

      {/* Zone 2 — Full-Height Independent 2-Pane Split Workspace */}
      <div className="flex-1 min-h-0 flex overflow-hidden">
        {/* Left Pane — Edge-to-Edge Inbox Rail */}
        <aside
          aria-label="Notices inbox rail"
          className={`w-full lg:w-[360px] xl:w-[400px] 2xl:w-[430px] shrink-0 h-full bg-surface border-r border-line flex flex-col overflow-hidden ${
            mobileView === "reader" ? "hidden lg:flex" : "flex"
          }`}
        >
          {/* Rail Sub-header */}
          <div className="px-4 py-2.5 border-b border-line/70 flex items-center justify-between text-xs text-fg-muted shrink-0">
            <span className="font-sans tabular-nums font-medium">
              {filteredNotices.length} circular
              {filteredNotices.length === 1 ? "" : "s"}
            </span>
            <span className="text-fg-subtle">{activeAcademicTerm}</span>
          </div>

          {/* Scrollable List */}
          <div className="flex-1 min-h-0 overflow-y-auto divide-y divide-line">
            {filteredNotices.length === 0 ? (
              <div className="p-6">
                <EmptyState
                  title="No notices match"
                  description="Try adjusting your search criteria or category filter."
                  action={
                    <button
                      type="button"
                      onClick={handleResetFilters}
                      className="h-8 px-3 rounded-lg border border-line bg-surface hover:bg-surface-2 text-xs font-medium text-fg transition-colors"
                    >
                      Reset filters
                    </button>
                  }
                />
              </div>
            ) : (
              filteredNotices.map((notice) => (
                <NoticeInboxRow
                  key={notice.id}
                  notice={notice}
                  isSelected={activeNotice ? notice.id === activeNotice.id : false}
                  onClick={() => handleSelectNotice(notice.id)}
                />
              ))
            )}
          </div>
        </aside>

        {/* Right Pane — Spacious Editorial Document Canvas */}
        <div
          className={`flex-1 min-w-0 h-full bg-canvas flex flex-col overflow-hidden ${
            mobileView === "list" ? "hidden lg:flex" : "flex"
          }`}
        >
          {activeNotice ? (
            <NoticeCircularCanvas
              activeNotice={activeNotice}
              isBookmarked={isBookmarked}
              onToggleBookmark={toggleBookmark}
              onBackToList={() => setMobileView("list")}
            />
          ) : (
            <div className="flex-1 flex items-center justify-center p-6">
              <EmptyState
                title="No official circulars published yet"
                description="Official campus and departmental notices published by administration will appear here."
              />
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
