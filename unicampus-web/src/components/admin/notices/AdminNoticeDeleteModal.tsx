"use client";

import { Trash2 } from "lucide-react";
import { Button, Modal } from "@/components/ui";

interface AdminNoticeDeleteModalProps {
  confirmDeleteId: string | null;
  onCancel: () => void;
  onConfirmDelete: (id: string) => void;
}

export function AdminNoticeDeleteModal({
  confirmDeleteId,
  onCancel,
  onConfirmDelete,
}: AdminNoticeDeleteModalProps) {
  return (
    <Modal
      open={Boolean(confirmDeleteId)}
      onClose={onCancel}
      hideCloseButton
      className="max-w-md border-danger/30"
    >
      <div className="text-center">
        <div className="w-11 h-11 rounded-xl bg-danger-light border border-danger/20 flex items-center justify-center mx-auto mb-3.5">
          <Trash2 className="w-5 h-5 text-danger" aria-hidden="true" />
        </div>
        <h3 className="text-base font-semibold text-fg mb-1.5">
          Delete Announcement Broadcast?
        </h3>
        <p className="text-xs text-fg-muted mb-5 leading-relaxed">
          This notice will be permanently deleted from the student noticeboard and administrative records.
        </p>
        <div className="flex items-center justify-center gap-2.5">
          <Button variant="secondary" size="sm" onClick={onCancel}>
            Cancel
          </Button>
          <Button
            variant="danger"
            size="sm"
            onClick={() => {
              if (confirmDeleteId) onConfirmDelete(confirmDeleteId);
            }}
          >
            Confirm Delete
          </Button>
        </div>
      </div>
    </Modal>
  );
}
