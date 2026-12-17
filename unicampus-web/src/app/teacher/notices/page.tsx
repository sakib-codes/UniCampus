"use client";

import { useState, useMemo, useCallback, useEffect } from "react";
import {
  Search,
  Pin,
  Paperclip,
  FileText,
  ChevronRight,
  X,
  Plus,
  Send,
  Trash2,
} from "lucide-react";
import { ACTIVE_TERM } from "@/lib/canonicalCampus";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import { Notice, NoticeTargetRole } from "@/types/admin";
import { Modal } from "@/components/ui/Modal";
import { Select } from "@/components/ui/Select";
import { EmptyState } from "@/components/ui/EmptyState";
import { Badge } from "@/components/ui/Badge";
import { Tabs, TabPanel, TabOption } from "@/components/ui/Tabs";
import { Button } from "@/components/ui/Button";
import { Toast, type ToastTone } from "@/components/ui/Toast";
import { cn } from "@/components/ui/cn";

function formatNoticeDate(iso: string): string {
  return new Date(iso).toLocaleDateString("en-US", {
    month: "short",
    day: "numeric",
    year: "numeric",
    timeZone: "UTC",
  });
}

function parseSafeAttachments(
  attachments?: string[]
): { name: string; url: string }[] {
  if (!Array.isArray(attachments)) return [];
  const parsed: { name: string; url: string }[] = [];
  for (let idx = 0; idx < attachments.length; idx++) {
    const att = attachments[idx];
    if (typeof att !== "string" || !att.trim()) continue;
    const trimmed = att.trim();
    if (trimmed.includes("::")) {
      const [rawName, ...rest] = trimmed.split("::");
      const url = rest.join("::").trim();
      if (!url || /^blob:/i.test(url)) continue;
      parsed.push({
        name: rawName.trim() || url.split("/").pop() || `Document ${idx + 1}`,
        url,
      });
    } else if (!/^blob:/i.test(trimmed)) {
      parsed.push({
        name: trimmed.split("/").pop()?.split("?")[0] || `Document ${idx + 1}`,
        url: trimmed,
      });
    }
  }
  return parsed;
}

function getCategoryVariant(
  category: string
): "brand" | "danger" | "warning" | "success" | "neutral" {
  switch (category) {
    case "Academics":
      return "brand";
    case "Exams":
    case "Emergency":
      return "danger";
    case "Events":
      return "success";
    case "Administrative":
    default:
      return "neutral";
  }
}

export default function TeacherNoticesPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: maintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [notices, setNotices] = useState<Notice[]>([]);
  const [metaTick, setMetaTick] = useState(0);

  const faculty = useMemo(() => {
    void metaTick;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects(),
      adminService.getPrograms()
    );
  }, [currentUser, isDemoMode, metaTick]);

  const isAuthoredByMe = useCallback(
    (n: Notice) =>
      Boolean(
        (currentUser?.id && n.author_id && n.author_id === currentUser.id) ||
          (faculty.name &&
            n.author_name &&
            n.author_name.trim().toLowerCase() === faculty.name.trim().toLowerCase())
      ),
    [currentUser, faculty.name]
  );

  const loadNotices = useCallback(() => {
    try {
      const deptId = faculty.departmentId;
      const deptName = (faculty.departmentName || "").trim().toLowerCase();
      setNotices(
        adminService.getNotices().filter((n) => {
          const authored = isAuthoredByMe(n);
          if ((n.status === "Draft" || n.status === "Archived") && !authored) {
            return false;
          }
          const roleVisible =
            n.target_role === "teacher" ||
            n.target_role === "all" ||
            authored;
          if (!roleVisible) return false;
          if (!deptId) return true;
          if (n.department_id) return n.department_id === deptId;
          const nDept = (n.department_name || "").trim().toLowerCase();
          if (
            !nDept ||
            nDept === "campus wide" ||
            nDept === "all departments" ||
            nDept === "general"
          ) {
            return true;
          }
          return Boolean(deptName && nDept === deptName);
        })
      );
    } catch {
      // ignore
    }
  }, [faculty.departmentId, faculty.departmentName, isAuthoredByMe]);

  useEffect(() => {
    let cancelled = false;
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (!cancelled && hydrated) {
        setMetaTick((v) => v + 1);
      }
    });
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    queueMicrotask(() => {
      loadNotices();
    });
    const handleMetaUpdate = () => {
      setMetaTick((v) => v + 1);
      loadNotices();
    };
    window.addEventListener("unicampus:notices-updated", loadNotices);
    window.addEventListener("unicampus:departments-updated", handleMetaUpdate);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, handleMetaUpdate);
    window.addEventListener("storage", handleMetaUpdate);
    return () => {
      window.removeEventListener("unicampus:notices-updated", loadNotices);
      window.removeEventListener("unicampus:departments-updated", handleMetaUpdate);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, handleMetaUpdate);
      window.removeEventListener("storage", handleMetaUpdate);
    };
  }, [loadNotices]);
  const [searchQuery, setSearchQuery] = useState("");
  const [selectedCategory, setSelectedCategory] = useState("all");
  const [activeTab, setActiveTab] = useState<"all" | "faculty" | "mine" | "pinned">("all");
  const [viewingNotice, setViewingNotice] = useState<Notice | null>(null);
  const [isComposeOpen, setIsComposeOpen] = useState(false);
  const [composeTitle, setComposeTitle] = useState("");
  const [composeBody, setComposeBody] = useState("");
  const [composeCategory, setComposeCategory] = useState("Academics");
  const [composeTargetRole, setComposeTargetRole] = useState<"student" | "all" | "teacher">("student");
  const [composePinned, setComposePinned] = useState(false);
  const [toast, setToast] = useState<{ open: boolean; message: string; tone: ToastTone }>({
    open: false,
    message: "",
    tone: "success",
  });

  const pinnedCount = useMemo(
    () => notices.filter((n) => n.pinned).length,
    [notices]
  );
  const facultyExclusiveCount = useMemo(
    () => notices.filter((n) => n.target_role === "teacher").length,
    [notices]
  );
  const myPublishedCount = useMemo(
    () => notices.filter(isAuthoredByMe).length,
    [notices, isAuthoredByMe]
  );

  const tabOptions = useMemo<TabOption<"all" | "faculty" | "mine" | "pinned">[]>(
    () => [
      { id: "all", label: "All", count: notices.length },
      { id: "faculty", label: "Faculty", count: facultyExclusiveCount },
      { id: "mine", label: "My Published", count: myPublishedCount },
      {
        id: "pinned",
        label: "Priority Pinned",
        count: pinnedCount,
        icon: (
          <Pin
            className={cn(
              "w-3.5 h-3.5",
              activeTab === "pinned"
                ? "text-warning fill-warning/30"
                : "text-fg-muted"
            )}
          />
        ),
      },
    ],
    [notices.length, facultyExclusiveCount, myPublishedCount, pinnedCount, activeTab]
  );

  const filteredNotices = useMemo(() => {
    const list = notices.filter((n) => {
      if (activeTab === "faculty" && n.target_role !== "teacher") return false;
      if (activeTab === "mine" && !isAuthoredByMe(n)) return false;
      if (activeTab === "pinned" && !n.pinned) return false;
      if (selectedCategory !== "all" && n.category !== selectedCategory) return false;

      if (searchQuery.trim()) {
        const q = searchQuery.toLowerCase();
        const matchTitle = n.title.toLowerCase().includes(q);
        const matchBody = n.body.toLowerCase().includes(q);
        const matchCat = n.category.toLowerCase().includes(q);
        return matchTitle || matchBody || matchCat;
      }

      return true;
    });

    return list.sort((a, b) => {
      // Pinned notices first
      const pinDiff = Number(b.pinned) - Number(a.pinned);
      if (pinDiff !== 0) return pinDiff;
      // Newest created_at descending
      return new Date(b.created_at).getTime() - new Date(a.created_at).getTime();
    });
  }, [notices, activeTab, selectedCategory, searchQuery, isAuthoredByMe]);

  const handlePublishNotice = (e: React.FormEvent) => {
    e.preventDefault();
    if (maintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    if (!composeTitle.trim() || !composeBody.trim()) return;
    if (!faculty.departmentId) {
      setToast({
        open: true,
        tone: "danger",
        message: "Department assignment required before publishing faculty notices.",
      });
      return;
    }
    adminService.createNotice({
      title: composeTitle.trim(),
      body: composeBody.trim(),
      category: composeCategory,
      target_role: composeTargetRole as NoticeTargetRole,
      department_id: faculty.departmentId,
      department_name: faculty.departmentName || "Department",
      attachments: [],
      pinned: composePinned,
      author_id: currentUser?.id ?? null,
      author_name: faculty.name,
    });
    setComposeTitle("");
    setComposeBody("");
    setComposePinned(false);
    setIsComposeOpen(false);
    loadNotices();
    setToast({
      open: true,
      tone: "success",
      message: `Published notice to ${faculty.departmentCode || faculty.departmentName}.`,
    });
  };

  const handleDeleteOwnNotice = (notice: Notice) => {
    if (maintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    adminService.deleteNotice(notice.id);
    setViewingNotice(null);
    loadNotices();
    setToast({
      open: true,
      tone: "success",
      message: "Removed notice from department feed.",
    });
  };

  return (
    <div className="w-full space-y-6 pb-16">
      <Toast
        open={toast.open}
        message={toast.message}
        tone={toast.tone}
        onClose={() => setToast((t) => ({ ...t, open: false }))}
      />

      {/* Header Bar */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl md:text-3xl font-semibold text-fg tracking-tight">
            Official Notices &amp; Circulars
          </h1>
          <p className="text-xs sm:text-sm text-fg-muted mt-1 font-sans">
            {ACTIVE_TERM} • Administrative mandates, exam controller notifications, and department broadcasts
          </p>
        </div>

        <Button
          type="button"
          variant="primary"
          size="md"
          disabled={maintenanceLocked}
          leftIcon={<Plus className="w-4 h-4" />}
          onClick={() => setIsComposeOpen(true)}
          className="shrink-0 self-start sm:self-auto"
        >
          Publish Notice
        </Button>
      </div>

      {/* Tabs & Search Filter */}
      <div className="rounded-2xl bg-surface border border-line p-4 flex flex-col lg:flex-row gap-4 items-stretch lg:items-center justify-between">
        {/* Tabs */}
        <div className="w-full lg:w-auto">
          <Tabs<"all" | "faculty" | "mine" | "pinned">
            tabs={tabOptions}
            value={activeTab}
            onChange={setActiveTab}
            size="sm"
            ariaLabel="Filter notices by scope"
          />
        </div>

        {/* Search & Category */}
        <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-3 w-full lg:w-auto">
          <div className="relative w-full sm:w-64">
            <Search className="w-3.5 h-3.5 text-fg-muted absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
            <input
              type="text"
              aria-label="Search circulars"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Search circulars..."
              className="w-full min-h-[44px] sm:min-h-[38px] pl-8.5 pr-8 py-2 bg-canvas border border-line text-fg placeholder:text-fg-muted rounded-xl text-xs font-sans focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
            />
            {searchQuery.length > 0 && (
              <button
                type="button"
                aria-label="Clear search"
                onClick={() => setSearchQuery("")}
                className="absolute right-2 top-1/2 -translate-y-1/2 min-w-[28px] min-h-[28px] flex items-center justify-center text-fg-muted hover:text-fg rounded-lg hover:bg-surface-2 transition-colors cursor-pointer"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </div>

          <Select
            ariaLabel="Filter notices by category"
            value={selectedCategory}
            onChange={setSelectedCategory}
            options={[
              { value: "all", label: "All Categories" },
              { value: "Academics", label: "Academics" },
              { value: "Administrative", label: "Administrative" },
              { value: "Exams", label: "Exams & Grading" },
              { value: "Events", label: "Campus Events" },
              { value: "Emergency", label: "Emergency Alert" },
            ]}
            size="sm"
            variant="surface2"
            menuAlign="right"
            className="w-full sm:w-48"
          />
        </div>
      </div>

      {/* Notices Grid or Empty State */}
      <TabPanel tabKey={activeTab}>
      {filteredNotices.length === 0 ? (
        <div className="rounded-2xl bg-surface border border-line">
          <EmptyState
            icon={<FileText className="w-6 h-6" />}
            title="No notices found"
            description="No circulars or official notices match your current filters or search query."
            action={
              <Button
                type="button"
                variant="secondary"
                size="sm"
                onClick={() => {
                  setSearchQuery("");
                  setSelectedCategory("all");
                  setActiveTab("all");
                }}
              >
                Clear filters
              </Button>
            }
          />
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          {filteredNotices.map((notice) => (
            <button
              key={notice.id}
              type="button"
              onClick={() => setViewingNotice(notice)}
              className="w-full text-left rounded-2xl bg-surface border border-line hover:border-fg-subtle/40 p-5 flex flex-col justify-between transition-colors cursor-pointer group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <div>
                <div className="flex flex-wrap items-center justify-between gap-2 mb-3">
                  <div className="flex flex-wrap items-center gap-2">
                    <span
                      className={cn(
                        "inline-flex items-center px-2 py-0.5 rounded-full text-[12px] font-sans font-medium border",
                        notice.target_role === "teacher"
                          ? "bg-surface-2 text-fg border-line"
                          : "bg-surface-2 text-fg-muted border-line"
                      )}
                    >
                      {notice.target_role === "teacher"
                        ? "Faculty Circular"
                        : notice.target_role === "student"
                          ? notice.department_name
                            ? `${notice.department_name} Students`
                            : "Students"
                          : notice.department_name &&
                              notice.department_name !== "Campus Wide"
                            ? notice.department_name
                            : "Campus Wide"}
                    </span>
                    <Badge
                      variant={getCategoryVariant(notice.category)}
                      className="font-sans text-[12px] font-medium"
                    >
                      {notice.category}
                    </Badge>
                  </div>

                  {notice.pinned && (
                    <span className="inline-flex items-center gap-1 text-[12px] font-sans font-medium text-warning bg-warning-light border border-warning/20 px-2 py-0.5 rounded-full shrink-0">
                      <Pin className="w-3 h-3 fill-current" /> Pinned
                    </span>
                  )}
                </div>

                <h2 className="font-semibold text-[15px] text-fg group-hover:text-brand transition-colors line-clamp-2 leading-snug mb-2 font-sans">
                  {notice.title}
                </h2>

                <p className="text-xs text-fg-muted line-clamp-3 leading-relaxed mb-4 font-sans">
                  {notice.body}
                </p>
              </div>

              <div className="pt-3 border-t border-line/70 flex flex-wrap items-center justify-between gap-2 text-xs font-sans w-full">
                <div className="flex flex-wrap items-center gap-x-2 gap-y-1 min-w-0 text-fg-muted">
                  <span className="truncate">{notice.author_name}</span>
                  <span aria-hidden="true">•</span>
                  <span className="whitespace-nowrap tabular-nums">
                    {formatNoticeDate(notice.created_at)}
                  </span>
                </div>

                <div className="flex items-center gap-2.5 shrink-0">
                  {(() => {
                    const safeAttachments = parseSafeAttachments(
                      notice.attachments
                    );
                    if (safeAttachments.length === 0) return null;
                    return (
                      <span className="inline-flex items-center gap-1 text-fg-muted font-sans font-medium text-xs tabular-nums">
                        <Paperclip className="w-3.5 h-3.5 text-brand" />{" "}
                        {safeAttachments.length}
                      </span>
                    );
                  })()}
                  <span className="text-brand font-semibold flex items-center gap-1 group-hover:translate-x-0.5 transition-transform">
                    Read <ChevronRight className="w-3.5 h-3.5" />
                  </span>
                </div>
              </div>
            </button>
          ))}
        </div>
      )}
      </TabPanel>

      {/* Notice Detail View Modal */}
      <Modal
        open={!!viewingNotice}
        onClose={() => setViewingNotice(null)}
        size="lg"
        title={
          viewingNotice && (
            <div className="space-y-1.5">
              <div className="flex flex-wrap items-center gap-1.5">
                <span
                  className={cn(
                    "inline-flex items-center px-2 py-0.5 rounded-full text-[11px] font-sans font-medium border",
                    viewingNotice.target_role === "teacher"
                      ? "bg-surface-2 text-fg border-line"
                      : "bg-surface-2 text-fg-muted border-line"
                  )}
                >
                  {viewingNotice.target_role === "teacher"
                    ? "Faculty Circular"
                    : viewingNotice.department_name &&
                      !["campus wide", "all departments", "general"].includes(
                        viewingNotice.department_name.trim().toLowerCase()
                      )
                    ? `${viewingNotice.department_name} (${viewingNotice.target_role || "All"})`
                    : viewingNotice.target_role === "student"
                    ? "Student Circular"
                    : "Campus Wide"}
                </span>
                <Badge
                  variant={getCategoryVariant(viewingNotice.category)}
                  className="font-sans text-[11px] font-medium"
                >
                  {viewingNotice.category}
                </Badge>
                {viewingNotice.pinned && (
                  <span className="inline-flex items-center gap-1 text-[11px] font-sans font-medium text-warning bg-warning-light border border-warning/20 px-2 py-0.5 rounded-full">
                    <Pin className="w-3 h-3 fill-current" /> Pinned
                  </span>
                )}
              </div>
              <div className="text-base sm:text-lg font-bold text-fg leading-snug">
                {viewingNotice.title}
              </div>
            </div>
          )
        }
        description={
          viewingNotice && (
            <span className="text-xs text-fg-muted font-sans">
              Issued by {viewingNotice.author_name} •{" "}
              {formatNoticeDate(viewingNotice.created_at)}
            </span>
          )
        }
        footer={
          <div className="flex items-center justify-between gap-2 w-full">
            {viewingNotice && isAuthoredByMe(viewingNotice) ? (
              <Button
                type="button"
                variant="danger"
                size="sm"
                leftIcon={<Trash2 className="w-3.5 h-3.5" />}
                onClick={() => handleDeleteOwnNotice(viewingNotice)}
              >
                Delete Notice
              </Button>
            ) : (
              <span />
            )}
            <Button
              type="button"
              variant="secondary"
              size="sm"
              onClick={() => setViewingNotice(null)}
            >
              Close Circular
            </Button>
          </div>
        }
      >
        {viewingNotice && (
          <div className="space-y-4">
            <div className="text-sm text-fg leading-relaxed whitespace-pre-wrap font-sans">
              {viewingNotice.body}
            </div>

            {(() => {
              const safeAttachments = parseSafeAttachments(
                viewingNotice.attachments
              );
              if (safeAttachments.length === 0) return null;
              return (
                <div className="pt-4 border-t border-line space-y-2.5">
                  <h3 className="text-xs font-semibold text-fg flex items-center gap-1.5 font-sans">
                    <Paperclip className="w-3.5 h-3.5 text-brand" /> Attached Circular Documents
                  </h3>
                  <div className="space-y-2">
                    {safeAttachments.map(({ name, url }, idx) => (
                      <div
                        key={idx}
                        className="flex items-center justify-between gap-3 p-3 bg-canvas border border-line rounded-xl text-xs font-sans"
                      >
                        <div className="flex items-center gap-2.5 min-w-0">
                          <FileText className="w-4 h-4 text-brand shrink-0" />
                          <span className="font-medium text-fg truncate">
                            {name}
                          </span>
                        </div>
                        <a
                          href={url}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="text-brand hover:underline font-semibold text-xs shrink-0 inline-flex items-center gap-1"
                        >
                          View / Download
                        </a>
                      </div>
                    ))}
                  </div>
                </div>
              );
            })()}
          </div>
        )}
      </Modal>

      {/* Faculty Scoped Notice Publisher Modal */}
      <Modal
        open={isComposeOpen}
        onClose={() => setIsComposeOpen(false)}
        size="md"
        title="Faculty Notice Publisher"
        description={`Publish a scoped circular to ${faculty.departmentName || "your department"}`}
        footer={
          <div className="flex items-center justify-end gap-2.5 w-full">
            <Button
              type="button"
              variant="secondary"
              size="sm"
              onClick={() => setIsComposeOpen(false)}
            >
              Cancel
            </Button>
            <Button
              type="submit"
              form="teacher-notice-compose-form"
              variant="primary"
              size="sm"
              leftIcon={<Send className="w-3.5 h-3.5" />}
            >
              Publish Notice
            </Button>
          </div>
        }
      >
        <form id="teacher-notice-compose-form" onSubmit={handlePublishNotice} className="space-y-4">
          <div>
            <label htmlFor="tch-notice-title" className="block text-xs font-semibold text-fg-muted mb-1">
              Notice Title
            </label>
            <input
              id="tch-notice-title"
              type="text"
              required
              value={composeTitle}
              onChange={(e) => setComposeTitle(e.target.value)}
              placeholder="e.g. Lab 4 Assignment Deadline Extension"
              className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-canvas border border-line text-fg placeholder:text-fg-muted text-xs focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand focus:border-brand"
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label htmlFor="tch-notice-category" className="block text-xs font-semibold text-fg-muted mb-1">
                Category
              </label>
              <Select
                id="tch-notice-category"
                ariaLabel="Category"
                value={composeCategory}
                onChange={setComposeCategory}
                options={[
                  { value: "Academics", label: "Academics" },
                  { value: "Exams", label: "Exams & Grading" },
                  { value: "Administrative", label: "Administrative" },
                  { value: "Events", label: "Events" },
                  { value: "Emergency", label: "Emergency" },
                ]}
                variant="surface2"
              />
            </div>

            <div>
              <label htmlFor="tch-notice-audience" className="block text-xs font-semibold text-fg-muted mb-1">
                Target Audience
              </label>
              <Select
                id="tch-notice-audience"
                ariaLabel="Target Audience"
                value={composeTargetRole}
                onChange={(v) => setComposeTargetRole(v as "student" | "all" | "teacher")}
                options={[
                  { value: "student", label: "Students Only (Dept)" },
                  { value: "all", label: "Students & Faculty (Dept)" },
                  { value: "teacher", label: "Faculty Peers Only (Dept)" },
                ]}
                variant="surface2"
              />
            </div>
          </div>

          <label
            htmlFor="tch-notice-pinned"
            className="flex items-center gap-2 min-h-[44px] p-2.5 rounded-xl bg-canvas border border-line cursor-pointer"
          >
            <input
              id="tch-notice-pinned"
              type="checkbox"
              checked={composePinned}
              onChange={(e) => setComposePinned(e.target.checked)}
              className="rounded border-line bg-canvas text-brand focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            />
            <span className="text-xs font-semibold text-fg flex items-center gap-1.5">
              <Pin className="w-3.5 h-3.5 text-warning" /> Pin notice to top
            </span>
          </label>

          <div>
            <label htmlFor="tch-notice-body" className="block text-xs font-semibold text-fg-muted mb-1">
              Notice Body
            </label>
            <textarea
              id="tch-notice-body"
              rows={4}
              required
              value={composeBody}
              onChange={(e) => setComposeBody(e.target.value)}
              placeholder="Provide detailed instructions for students or faculty..."
              className="w-full px-3.5 py-2.5 rounded-xl bg-canvas border border-line text-fg placeholder:text-fg-muted text-xs focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand focus:border-brand resize-none"
            />
          </div>
        </form>
      </Modal>
    </div>
  );
}
