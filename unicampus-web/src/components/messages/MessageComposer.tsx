"use client";

import React, { memo, useState, useEffect, useRef, useCallback } from "react";
import {
  Camera,
  Image as ImageIcon,
  Loader2,
  Mic,
  Paperclip,
  Reply,
  Send,
  Smile,
  Trash2,
  X,
} from "lucide-react";
import { SendIcon, type SendIconHandle } from "@/components/icons/send";
import { Conversation, MessageItem, THEME_GRADIENTS, formatTimer } from "./types";

interface MessageComposerProps {
  activeConv: Conversation;
  replyingToMessage: MessageItem | null;
  disabled?: boolean;
  disabledReason?: string;
  onClearReply: () => void;
  onUploadFile?: (file: File) => Promise<void>;
  onUploadVoice?: (file: File, durationLabel: string) => Promise<void>;
  onSendMessage: (
    textToSend?: string,
    isThumbsUp?: boolean,
    imageAttachment?: string,
    isVoiceNote?: boolean,
    voiceDuration?: string
  ) => void;
}

function pickAudioMimeType(): string {
  if (typeof window === "undefined" || typeof MediaRecorder === "undefined") {
    return "";
  }
  const candidates = [
    "audio/webm;codecs=opus",
    "audio/webm",
    "audio/mp4",
    "audio/ogg;codecs=opus",
    "audio/ogg",
  ];
  return candidates.find((type) => MediaRecorder.isTypeSupported(type)) || "";
}

export const MessageComposer = memo(function MessageComposer({
  activeConv,
  replyingToMessage,
  disabled = false,
  disabledReason,
  onClearReply,
  onUploadFile,
  onUploadVoice,
  onSendMessage,
}: MessageComposerProps) {
  const [inputText, setInputText] = useState("");
  const [showEmojiPicker, setShowEmojiPicker] = useState(false);
  const [isRecordingVoice, setIsRecordingVoice] = useState(false);
  const [isUploadingVoice, setIsUploadingVoice] = useState(false);
  const [recordingSeconds, setRecordingSeconds] = useState(0);
  const [recordingError, setRecordingError] = useState<string | null>(null);
  const [isUploadingFile, setIsUploadingFile] = useState(false);

  const recordingTimerRef = useRef<NodeJS.Timeout | null>(null);
  const mediaRecorderRef = useRef<MediaRecorder | null>(null);
  const mediaStreamRef = useRef<MediaStream | null>(null);
  const audioChunksRef = useRef<BlobPart[]>([]);
  const cancelRecordingRef = useRef(false);
  const sendIconRef = useRef<SendIconHandle>(null);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const cameraInputRef = useRef<HTMLInputElement | null>(null);
  const galleryInputRef = useRef<HTMLInputElement | null>(null);
  const activeTheme = THEME_GRADIENTS[activeConv?.themeColor || "classic"];

  const handleSelectedFile = useCallback(
    async (file: File | undefined) => {
      if (!file || disabled || !onUploadFile) return;
      setIsUploadingFile(true);
      try {
        await onUploadFile(file);
      } finally {
        setIsUploadingFile(false);
      }
    },
    [disabled, onUploadFile]
  );

  const stopStreamTracks = useCallback(() => {
    if (mediaStreamRef.current) {
      mediaStreamRef.current.getTracks().forEach((track) => track.stop());
      mediaStreamRef.current = null;
    }
  }, []);

  useEffect(() => {
    if (isRecordingVoice) {
      setRecordingSeconds(0);
      recordingTimerRef.current = setInterval(() => {
        setRecordingSeconds((prev) => prev + 1);
      }, 1000);
    } else if (recordingTimerRef.current) {
      clearInterval(recordingTimerRef.current);
      recordingTimerRef.current = null;
    }
    return () => {
      if (recordingTimerRef.current) {
        clearInterval(recordingTimerRef.current);
        recordingTimerRef.current = null;
      }
    };
  }, [isRecordingVoice]);

  useEffect(() => {
    return () => {
      cancelRecordingRef.current = true;
      if (mediaRecorderRef.current && mediaRecorderRef.current.state !== "inactive") {
        mediaRecorderRef.current.stop();
      }
      stopStreamTracks();
    };
  }, [stopStreamTracks]);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (disabled) return;
    if (!inputText.trim()) return;
    onSendMessage(inputText);
    setInputText("");
  };

  const handleStartRecording = async () => {
    if (disabled || isRecordingVoice || isUploadingVoice) return;
    setRecordingError(null);
    if (
      typeof navigator === "undefined" ||
      !navigator.mediaDevices?.getUserMedia ||
      typeof MediaRecorder === "undefined"
    ) {
      setRecordingError("Voice recording is not supported in this browser.");
      return;
    }

    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      mediaStreamRef.current = stream;
      const mimeType = pickAudioMimeType();
      const recorder = mimeType
        ? new MediaRecorder(stream, { mimeType })
        : new MediaRecorder(stream);
      audioChunksRef.current = [];
      cancelRecordingRef.current = false;

      recorder.ondataavailable = (ev) => {
        if (ev.data && ev.data.size > 0) {
          audioChunksRef.current.push(ev.data);
        }
      };

      recorder.start();
      mediaRecorderRef.current = recorder;
      setIsRecordingVoice(true);
    } catch {
      stopStreamTracks();
      setRecordingError(
        "Microphone permission is required to record a voice message. Allow access and try again."
      );
    }
  };

  const handleCancelRecording = () => {
    cancelRecordingRef.current = true;
    const recorder = mediaRecorderRef.current;
    mediaRecorderRef.current = null;
    if (recorder && recorder.state !== "inactive") {
      recorder.onstop = () => {
        audioChunksRef.current = [];
        stopStreamTracks();
      };
      recorder.stop();
    } else {
      audioChunksRef.current = [];
      stopStreamTracks();
    }
    setIsRecordingVoice(false);
    setRecordingSeconds(0);
  };

  const handleSendVoiceNote = () => {
    if (disabled || isUploadingVoice) return;
    const durationStr = formatTimer(Math.max(1, recordingSeconds));
    const recorder = mediaRecorderRef.current;
    mediaRecorderRef.current = null;
    cancelRecordingRef.current = false;

    if (!recorder || recorder.state === "inactive") {
      setIsRecordingVoice(false);
      stopStreamTracks();
      return;
    }

    setIsRecordingVoice(false);
    setIsUploadingVoice(true);

    recorder.onstop = async () => {
      const mimeType = recorder.mimeType || "audio/webm";
      const chunks = audioChunksRef.current;
      audioChunksRef.current = [];
      stopStreamTracks();

      if (cancelRecordingRef.current || chunks.length === 0) {
        setIsUploadingVoice(false);
        return;
      }

      const cleanMime = mimeType.split(";")[0] || "audio/webm";
      const ext = cleanMime.includes("mp4")
        ? "m4a"
        : cleanMime.includes("ogg")
        ? "ogg"
        : "webm";
      const blob = new Blob(chunks, { type: cleanMime });
      const file = new File([blob], `voice_${Date.now()}.${ext}`, {
        type: cleanMime,
      });

      try {
        if (onUploadVoice) {
          await onUploadVoice(file, durationStr);
        } else {
          onSendMessage(undefined, false, undefined, true, durationStr);
        }
      } catch {
        setRecordingError("Could not upload voice message. Please try again.");
      } finally {
        setIsUploadingVoice(false);
      }
    };

    recorder.stop();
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
        {recordingError && (
          <div className="max-w-4xl mx-auto mb-2 px-3 py-2 rounded-xl bg-danger-light border border-danger/25 text-xs text-danger flex items-center justify-between gap-2">
            <span>{recordingError}</span>
            <button
              type="button"
              onClick={() => setRecordingError(null)}
              className="p-0.5 rounded-full hover:bg-danger/10 cursor-pointer shrink-0"
              aria-label="Dismiss voice recording error"
            >
              <X className="w-3.5 h-3.5" />
            </button>
          </div>
        )}
        {isRecordingVoice ? (
          /* Live Audio Recording State */
          <div className="flex items-center justify-between gap-3 max-w-4xl mx-auto">
            <button
              type="button"
              onClick={handleCancelRecording}
              className="w-11 h-11 min-w-[44px] min-h-[44px] rounded-full text-danger hover:bg-danger-light flex items-center justify-center transition-colors cursor-pointer shrink-0"
              title="Cancel recording"
              aria-label="Cancel voice recording"
            >
              <Trash2 className="w-4 h-4" />
            </button>

            <div className="flex-1 min-w-0 h-11 px-4 rounded-full bg-danger-light border border-danger/30 flex items-center gap-2.5">
              <span className="w-2.5 h-2.5 rounded-full bg-danger animate-pulse shrink-0" />
              <span className="text-xs font-sans font-semibold tabular-nums text-danger shrink-0">
                {formatTimer(recordingSeconds)}
              </span>
              <span className="text-xs text-fg-muted truncate">
                Recording voice message…
              </span>
            </div>

            <button
              type="button"
              onClick={handleSendVoiceNote}
              className="w-11 h-11 min-w-[44px] min-h-[44px] rounded-full bg-brand hover:bg-brand-hover text-on-brand flex items-center justify-center transition-colors cursor-pointer shrink-0"
              title="Send voice message"
              aria-label="Send voice message"
            >
              <Send className="w-4 h-4" />
            </button>
          </div>
        ) : (
          /* Regular Messenger Input Composer */
          <form
            onSubmit={handleSubmit}
            className="flex items-center gap-2 w-full max-w-4xl mx-auto"
          >
            {/* Direct Camera, Gallery & File Inputs (44px tap targets) */}
            <input
              ref={cameraInputRef}
              type="file"
              className="hidden"
              accept="image/*"
              capture="environment"
              onChange={(e) => {
                const file = e.target.files?.[0];
                e.target.value = "";
                void handleSelectedFile(file);
              }}
            />
            <input
              ref={galleryInputRef}
              type="file"
              className="hidden"
              accept="image/*"
              onChange={(e) => {
                const file = e.target.files?.[0];
                e.target.value = "";
                void handleSelectedFile(file);
              }}
            />
            <input
              ref={fileInputRef}
              type="file"
              className="hidden"
              accept="image/*,.pdf,.doc,.docx,.ppt,.pptx,.xls,.xlsx,.zip,.txt,.csv"
              onChange={(e) => {
                const file = e.target.files?.[0];
                e.target.value = "";
                void handleSelectedFile(file);
              }}
            />
            <div className="flex items-center gap-0.5 shrink-0">
              <button
                type="button"
                disabled={disabled || isUploadingFile}
                onClick={() => {
                  if (!disabled && !isUploadingFile) {
                    cameraInputRef.current?.click();
                  }
                }}
                className="w-11 h-11 min-w-[44px] min-h-[44px] rounded-full hover:bg-surface-2 text-fg-muted hover:text-brand disabled:opacity-40 disabled:cursor-not-allowed flex items-center justify-center transition-colors cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                title={
                  disabled
                    ? disabledReason || "Messaging disabled during maintenance"
                    : "Take photo with camera"
                }
                aria-label="Take photo"
              >
                <Camera className="w-4 h-4" />
              </button>
              <button
                type="button"
                disabled={disabled || isUploadingFile}
                onClick={() => {
                  if (!disabled && !isUploadingFile) {
                    galleryInputRef.current?.click();
                  }
                }}
                className="w-11 h-11 min-w-[44px] min-h-[44px] rounded-full hover:bg-surface-2 text-fg-muted hover:text-brand disabled:opacity-40 disabled:cursor-not-allowed flex items-center justify-center transition-colors cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                title={
                  disabled
                    ? disabledReason || "Messaging disabled during maintenance"
                    : "Choose photo from gallery"
                }
                aria-label="Choose photo from gallery"
              >
                <ImageIcon className="w-4 h-4" />
              </button>
              <button
                type="button"
                disabled={disabled || isUploadingFile}
                onClick={() => {
                  if (!disabled && !isUploadingFile) {
                    fileInputRef.current?.click();
                  }
                }}
                className="w-11 h-11 min-w-[44px] min-h-[44px] rounded-full hover:bg-surface-2 text-fg-muted hover:text-fg disabled:opacity-40 disabled:cursor-not-allowed flex items-center justify-center transition-colors cursor-pointer shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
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
            </div>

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
                      className="p-1.5 hover:bg-surface-2 rounded-lg text-lg cursor-pointer emoji-glyph"
                      aria-label={`Insert emoji ${em}`}
                    >
                      {em}
                    </button>
                  ))}
                </div>
              )}
            </div>

            {/* Action Button: Mic (Voice Message) or Send Message */}
            {isUploadingVoice ? (
              <div
                className="min-w-[44px] min-h-[44px] w-11 h-11 rounded-full bg-surface-2 border border-line flex items-center justify-center shrink-0"
                aria-label="Uploading voice message"
              >
                <Loader2 className="w-4 h-4 animate-spin text-brand" />
              </div>
            ) : inputText.trim().length === 0 ? (
              <button
                type="button"
                disabled={disabled}
                onClick={() => {
                  void handleStartRecording();
                }}
                className="min-w-[44px] min-h-[44px] w-11 h-11 rounded-full bg-surface-2 border border-line text-fg hover:bg-surface-2/80 hover:border-brand/40 disabled:opacity-40 disabled:cursor-not-allowed flex items-center justify-center transition-colors cursor-pointer shrink-0"
                title={disabled ? disabledReason || "Messaging disabled" : "Record voice message"}
                aria-label="Record voice message"
              >
                <Mic className="w-4 h-4" />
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

