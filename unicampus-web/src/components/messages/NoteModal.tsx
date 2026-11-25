"use client";

import React, { memo, useState } from "react";
import { Button, Modal } from "@/components/ui";
import ProfileAvatar from "@/components/common/ProfileAvatar";

interface NoteModalProps {
  isOpen: boolean;
  initialNote: string;
  onClose: () => void;
  onSaveNote: (note: string) => void;
}

export const NoteModal = memo(function NoteModal({
  isOpen,
  initialNote,
  onClose,
  onSaveNote,
}: NoteModalProps) {
  const [noteText, setNoteText] = useState(initialNote);

  const handleSave = () => {
    onSaveNote(noteText.trim());
    onClose();
  };

  return (
    <Modal
      open={isOpen}
      onClose={onClose}
      size="sm"
      title="Share a note"
      footer={
        <Button
          variant="primary"
          size="md"
          onClick={handleSave}
          className="w-full"
        >
          Share Note
        </Button>
      }
    >
      <div className="flex flex-col items-center mb-4">
        <ProfileAvatar
          className="w-16 h-16 border-2 border-brand mb-2"
          iconClassName="w-8 h-8"
        />
        <p className="text-xs text-fg-muted text-center">
          Your note will be visible to classmates for 24 hours.
        </p>
      </div>

      <input
        type="text"
        maxLength={60}
        value={noteText}
        onChange={(e) => setNoteText(e.target.value)}
        placeholder="Share what's on your mind..."
        aria-label="Share what's on your mind"
        className="w-full min-h-[42px] px-4 py-2.5 rounded-2xl bg-surface-2 text-xs text-fg outline-none border border-transparent focus:border-brand focus-visible:ring-2 focus-visible:ring-brand mb-3"
      />

      <div className="flex items-center gap-1.5 flex-wrap">
        {[
          "Studying for Midterms 📚",
          "In AI Lab 💻",
          "Free for Consultations ☕",
          "Working on Capstone 🚀",
        ].map((preset, idx) => (
          <button
            key={idx}
            type="button"
            onClick={() => setNoteText(preset)}
            className="text-xs px-2 py-1 rounded-lg bg-surface-2 text-fg-muted hover:text-brand cursor-pointer"
          >
            {preset}
          </button>
        ))}
      </div>
    </Modal>
  );
});
