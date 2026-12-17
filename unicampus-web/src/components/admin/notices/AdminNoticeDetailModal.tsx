"use client";

import { Pin, Paperclip, FileText, Edit3, Trash2 } from "lucide-react";
import { Button, Modal } from "@/components/ui";
import type { Notice } from "@/types/admin";

function sanitizeAttachmentUrl(rawUrl: string): string | null {
  const trimmed = rawUrl.trim();
  if (!trimmed) return null;
  if (trimmed.startsWith("/") && !trimmed.startsWith("//")) return trimmed;
  try {
    const parsed = new URL(trimmed);
    if (
      parsed.protocol === "http:" ||
      parsed.protocol === "https:" ||
      parsed.protocol === "blob:"
    ) {
      return parsed.toString();
    }
    return null;
  } catch {
    return null;
  }
}

interface AdminNoticeDetailModalProps {
  notice: Notice | null;
  canModify?: boolean;
  onClose: () => void;
  onEdit: (notice: Notice) => void;
  onDelete: (id: string) => void;
}

export function AdminNoticeDetailModal({
  notice,
  canModify = true,
  onClose,
  onEdit,
  onDelete,
}: AdminNoticeDetailModalProps) {
  return (
    <Modal
      open={Boolean(notice)}
      onClose={onClose}
      className="max-w-xl"
      title={notice?.title}
      description={
        notice
          ? `Issued by ${notice.author_name} • ${new Date(notice.created_at).toLocaleString()}`
          : undefined
      }
      footer={
        notice ? (
          canModify ? (
            <>
              <Button
                variant="secondary"
                size="sm"
                leftIcon={<Edit3 className="w-3.5 h-3.5" />}
                onClick={() => {
                  onClose();
                  onEdit(notice);
                }}
              >
                Edit Notice
              </Button>
              <Button
                variant="danger"
                size="sm"
                leftIcon={<Trash2 className="w-3.5 h-3.5" />}
                onClick={() => onDelete(notice.id)}
              >
                Delete
              </Button>
            </>
          ) : (
            <Button variant="secondary" size="sm" onClick={onClose}>
              Close
            </Button>
          )
        ) : undefined
      }
    >
      {notice && (
        <>
          <div className="flex items-center gap-2 mb-3">
            <span className="px-2 py-0.5 bg-surface-2 border border-line text-fg-muted rounded-md text-xs font-semibold">
              {notice.category}
            </span>
            {notice.pinned && (
              <span className="px-2 py-0.5 bg-warning-light border border-warning/30 text-warning rounded-md text-xs font-semibold flex items-center gap-1">
                <Pin className="w-3 h-3 fill-current" /> Pinned
              </span>
            )}
          </div>

          <div className="py-1 text-xs text-fg leading-relaxed whitespace-pre-wrap">
            {notice.body}
          </div>

        {notice.attachments && notice.attachments.length > 0 && (
          <div className="mt-5 pt-4 border-t border-line">
            <h4 className="text-xs font-semibold text-fg mb-2 flex items-center gap-1.5">
              <Paperclip className="w-3.5 h-3.5 text-brand" /> Attached Official Documents
            </h4>
            <div className="space-y-1.5">
              {notice.attachments.map((att, idx) => {
                const name = att.includes("::")
                  ? att.split("::")[0]
                  : att.split("/").pop() || `Attachment ${idx + 1}`;
                const rawUrl = att.includes("::") ? att.split("::")[1] : att;
                const safeUrl = sanitizeAttachmentUrl(rawUrl);
                return (
                  <div
                    key={idx}
                    className="flex items-center justify-between p-2.5 rounded-xl bg-canvas border border-line text-xs gap-2"
                  >
                    <div className="flex items-center gap-2 truncate">
                      <FileText className="w-4 h-4 text-brand shrink-0" />
                      <span className="font-semibold text-fg truncate">
                        {name}
                      </span>
                    </div>
                    {safeUrl ? (
                      <a
                        href={safeUrl}
                        target="_blank"
                        rel="noopener noreferrer"
                        className="text-brand hover:underline font-semibold shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand rounded"
                      >
                        View / Download
                      </a>
                    ) : (
                      <span className="text-fg-muted shrink-0">Unavailable</span>
                    )}
                  </div>
                );
              })}
            </div>
          </div>
        )}
        </>
      )}
    </Modal>
  );
}
