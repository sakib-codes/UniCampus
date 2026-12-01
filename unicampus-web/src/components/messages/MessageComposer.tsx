"use client";

import React, { memo, useState, useEffect, useRef } from "react";
import { Loader2, Paperclip, Reply, Send, Smile, X } from "lucide-react";
import { SendIcon, type SendIconHandle } from "@/components/icons/send";
import { Conversation, MessageItem, THEME_GRADIENTS, formatTimer } from "./types";

interface MessageComposerProps {
  activeConv: Conversation;
  replyingToMessage: MessageItem | null;
  disabled?: boolean;
  disabledReason?: string;
  onClearReply: () => void;
  onUploadFile?: (file: File) => Promise<void>;
  onSendMessage: (
    textToSend?: string,
    isThumbsUp?: boolean,
    imageAttachment?: string,
    isVoiceNote?: boolean,
    voiceDuration?: string
  ) => void;
}

export const MessageComposer = memo(function MessageComposer({
  activeConv,
  replyingToMessage,
  disabled = false,
  disabledReason,
  onClearReply,
  onUploadFile,
  onSendMessage,
}: MessageComposerProps) {
  const [inputText, setInputText] = useState("");
  const [showEmojiPicker, setShowEmojiPicker] = useState(false);
  const [isRecordingVoice, setIsRecordingVoice] = useState(false);
  const [recordingSeconds, setRecordingSeconds] = useState(0);
  const [isUploadingFile, setIsUploadingFile] = useState(false);

  const recordingTimerRef = useRef<NodeJS.Timeout | null>(null);
  const sendIconRef = useRef<SendIconHandle>(null);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const activeTheme = THEME_GRADIENTS[activeConv?.themeColor || "classic"];

  useEffect(() => {
    if (isRecordingVoice) {
      setRecordingSeconds(0);
      recordingTimerRef.current = setInterval(() => {
        setRecordingSeconds((prev) => prev + 1);
      }, 1000);
    } else {
      if (recordingTimerRef.current) clearInterval(recordingTimerRef.current);
    }
    return () => {
      if (recordingTimerRef.current) clearInterval(recordingTimerRef.current);
    };
  }, [isRecordingVoice]);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (disabled) return;
    if (!inputText.trim()) return;
    onSendMessage(inputText);
    setInputText("");
  };

  const handleSendVoiceNote = () => {
    if (disabled) return;
    const durationStr = `0:${recordingSeconds < 10 ? "0" : ""}${
      recordingSeconds || 4
    }`;
    onSendMessage(undefined, false, undefined, true, durationStr);
    setIsRecordingVoice(false);
  };

  return (
    <div className="shrink-0 bg-surface border-t border-line">
      {/* Replying To Quote Bar (if active) */}
      {replyingToMessage && (
        <div className="px-4 py-2 bg-surface-2 border-b border-line flex items-center justify-between text-xs">
          <div className="flex items-center gap-2 truncate">
            <Reply className="w-3.5 h-3.5 text-brand shrink-0 rotate-180" />
            <span className="font-bold text-fg">
              Replying to{" "}
              {replyingToMessage.sender === "me"
                ? "yourself"
                : activeConv.name}
              :
            </span>
            <span className="text-fg-muted truncate italic">
              {replyingToMessage.text}
            </span>
          </div>
          <button
            type="button"
            onClick={onClearReply}
            className="p-1 rounded-full text-fg-muted hover:text-fg cursor-pointer"
            title="Cancel reply"
            aria-label="Cancel reply"
          >
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      )}

      {/* MESSENGER INPUT COMPOSER / VOICE RECORDER */}
      <div className="p-3 sm:p-4">
        {isRecordingVoice ? (
          /* Live Audio Recording State */
          <div className="flex items-center justify-between gap-3 max-w-5xl mx-auto p-1">
            <div className="flex items-center gap-3">
              <span className="w-3 h-3 rounded-full bg-danger" />
              <span className="text-xs font-sans font-semibold tabular-nums text-danger">
                Recording {formatTimer(recordingSeconds)}
              </span>
              <div className="hidden sm:flex items-center gap-1 h-4">
                {[20, 60, 100, 40, 80, 50, 90, 30].map((h, i) => (
                  <span
                    key={i}
                    className="w-1 bg-danger rounded-full animate-pulse"
                    style={{ height: `${h}%` }}
                  />
                ))}
              </div>
            </div>

            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => setIsRecordingVoice(false)}
                className="px-3 py-1.5 rounded-full text-xs font-semibold text-fg-muted hover:bg-surface-2 transition-colors cursor-pointer"
              >
                Cancel
              </button>
              <button
                type="button"
                onClick={handleSendVoiceNote}
                className="px-4 py-2 rounded-full bg-danger hover:bg-danger/90 text-on-brand font-semibold text-xs flex items-center gap-1.5 shadow-md cursor-pointer"
              >
                <span>Send Voice</span>
                <Send className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>
        ) : (
          /* Regular Messenger Input Composer */
          <form
            onSubmit={handleSubmit}
            className="flex items-center gap-2 w-full max-w-4xl mx-auto"
          >
            {/* Real File Attachment Input & Button (44px tap target) */}
            <input
              ref={fileInputRef}
              type="file"
              className="hidden"
              accept="image/*,.pdf,.doc,.docx,.ppt,.pptx,.xls,.xlsx,.zip,.txt,.csv"
              onChange={async (e) => {
                const file = e.target.files?.[0];
                e.target.value = "";
                if (!file || disabled || !onUploadFile) return;
                setIsUploadingFile(true);
                try {
                  await onUploadFile(file);
                } finally {
                  setIsUploadingFile(false);
                }
              }}
            />
            <button
              type="button"
              disabled={disabled || isUploadingFile}
              onClick={() => {
                if (!disabled && !isUploadingFile) {
                  fileInputRef.current?.click();
                }
              }}
              className="w-11 h-11 min-w-[44px] min-h-[44px] rounded-full hover:bg-surface-2 text-fg-muted hover:text-fg disabled:opacity-40 disabled:cursor-not-allowed flex items-center justify-center transition-colors cursor-pointer shrink-0"
              title={
                disabled
                  ? disabledReason || "Messaging disabled during maintenance"
                  : isUploadingFile
                  ? "Uploading file..."
                  : "Attach file or image (max 25 MB)"
              }
              aria-label="Attach files"
            >
              {isUploadingFile ? (
                <Loader2 className="w-4 h-4 animate-spin text-brand" />
              ) : (
                <Paperclip className="w-4 h-4" />
              )}
            </button>

            {/* Messenger Pill Input Field */}
            <div className="relative flex-1 min-w-0">
              <input
                type="text"
                disabled={disabled}
                value={inputText}
                onChange={(e) => setInputText(e.target.value)}
                placeholder={
                  disabled
                    ? disabledReason || "Messaging disabled during Maintenance Lockdown"
                    : `Message ${
                        activeConv.nickname || activeConv.name.split(" ")[0]
                      }…`
                }
                aria-label={`Message ${
                  activeConv.nickname || activeConv.name.split(" ")[0]
                }`}
                className="w-full h-11 pl-4 pr-11 text-sm font-normal rounded-full bg-surface-2 text-fg placeholder:text-fg-muted outline-none border border-line hover:border-fg-muted/40 focus:border-brand focus:ring-2 focus:ring-brand/15 disabled:opacity-60 disabled:cursor-not-allowed transition-colors"
              />
              <button
                type="button"
                disabled={disabled}
                onClick={() => setShowEmojiPicker(!showEmojiPicker)}
                className="absolute right-3 top-1/2 -translate-y-1/2 p-1.5 text-fg-muted hover:text-brand disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer rounded-full hover:bg-surface-2"
                title="Stickers & Emoji"
                aria-label="Stickers & Emoji"
              >
                <Smile className="w-4 h-4" />
              </button>

              {/* Emoji Quick Picker Popup */}
              {showEmojiPicker && !disabled && (
                <div className="absolute right-0 bottom-14 z-30 p-2 rounded-2xl bg-surface border border-line shadow-xl flex gap-1">
                  {["👍", "❤️", "🔥", "🎉", "👏", "💡", "📚", "🎯"].map((em) => (
                    <button
                      key={em}
                      type="button"
                      onClick={() => {
                        setInputText((prev) => prev + em);
                        setShowEmojiPicker(false);
                      }}
                      className="p-1.5 hover:bg-surface-2 rounded-lg text-lg cursor-pointer"
                      aria-label={`Insert emoji ${em}`}
                    >
                      {em}
                    </button>
                  ))}
                </div>
              )}
            </div>

            {/* Action Button: Quick Emoji or Send Message */}
            {inputText.trim().length === 0 ? (
              <button
                type="button"
                disabled={disabled}
                onClick={() => {
                  if (!disabled) onSendMessage(undefined, true);
                }}
                className="min-w-[44px] min-h-[44px] w-11 h-11 rounded-full flex items-center justify-center hover:scale-115 active:scale-95 disabled:opacity-40 disabled:cursor-not-allowed disabled:hover:scale-100 transition-transform motion-reduce:hover:scale-100 text-xl cursor-pointer"
                title={disabled ? disabledReason || "Messaging disabled" : `Send ${activeConv.quickEmoji || "👍"}`}
                aria-label={`Send ${activeConv.quickEmoji || "thumbs up"}`}
              >
                <span>{activeConv.quickEmoji || "👍"}</span>
              </button>
            ) : (
              <button
                type="submit"
                disabled={disabled}
                onMouseEnter={() => sendIconRef.current?.startAnimation()}
                onMouseLeave={() => sendIconRef.current?.stopAnimation()}
                className={`min-w-[44px] min-h-[44px] w-11 h-11 rounded-full flex items-center justify-center disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer shadow-2xs ${activeTheme.bubble}`}
                title="Send message"
                aria-label="Send message"
              >
                <SendIcon ref={sendIconRef} size={16} className="ml-0.5" aria-hidden="true" />
              </button>
            )}
          </form>
        )}
      </div>
    </div>
  );
});

