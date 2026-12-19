"use client";

import React, { memo, useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  Check,
  CheckCheck,
  Copy,
  Download,
  FileText,
  Maximize2,
  Pause,
  Pencil,
  PhoneCall,
  PhoneMissed,
  PhoneOff,
  Pin,
  Play,
  Reply,
  Trash2,
  X,
} from "lucide-react";
import { Avatar } from "@/components/ui/Avatar";
import {
  formatCallDuration,
  formatCallLogTitle,
  parseCallLog,
} from "./callLogFormat";
import { renderEmojiText } from "./emojiText";
import {
  EMOJI_REACTIONS_LIST,
  MessageItem,
  THEME_GRADIENTS,
  MessengerTheme,
  formatTimer,
} from "./types";

const WAVEFORM_BARS = [40, 75, 100, 60, 85, 30, 90, 50, 70, 45, 95, 65, 35, 80, 50];

function VoiceNotePlayer({
  msg,
  isMe,
  isPlaying,
  activeBubbleClass,
  onTogglePlay,
}: {
  msg: MessageItem;
  isMe: boolean;
  isPlaying: boolean;
  activeBubbleClass: string;
  onTogglePlay: () => void;
}) {
  const audioRef = useRef<HTMLAudioElement | null>(null);
  const onTogglePlayRef = useRef(onTogglePlay);
  useEffect(() => {
    onTogglePlayRef.current = onTogglePlay;
  }, [onTogglePlay]);
  const [progress, setProgress] = useState(0);
  const [currentSec, setCurrentSec] = useState(0);
  const [durationSec, setDurationSec] = useState(0);

  useEffect(() => {
    const audio = audioRef.current;
    if (!audio || !msg.audioAttachment) return;
    if (isPlaying) {
      void audio.play().catch(() => {
        onTogglePlayRef.current();
      });
    } else {
      audio.pause();
    }
  }, [isPlaying, msg.audioAttachment]);

  const timeLabel =
    isPlaying || currentSec > 0
      ? formatTimer(Math.floor(currentSec))
      : durationSec > 0
      ? formatTimer(Math.floor(durationSec))
      : msg.voiceDuration || "0:00";

  return (
    <div
      className={`px-3.5 py-2.5 rounded-2xl shadow-2xs flex items-center gap-3 min-w-[200px] ${
        isMe
          ? `${activeBubbleClass} rounded-br-[4px]`
          : "bg-surface-2 text-fg rounded-bl-[4px] border border-line"
      }`}
    >
      {msg.audioAttachment && (
        <audio
          ref={audioRef}
          src={msg.audioAttachment}
          preload="metadata"
          onLoadedMetadata={(e) => {
            const d = e.currentTarget.duration;
            if (Number.isFinite(d) && d > 0) setDurationSec(d);
          }}
          onTimeUpdate={(e) => {
            const el = e.currentTarget;
            setCurrentSec(el.currentTime);
            if (Number.isFinite(el.duration) && el.duration > 0) {
              setProgress(Math.min(1, el.currentTime / el.duration));
            }
          }}
          onEnded={() => {
            setProgress(0);
            setCurrentSec(0);
            if (isPlaying) onTogglePlay();
          }}
        />
      )}

      <button
        type="button"
        onClick={onTogglePlay}
        className={`w-10 h-10 min-w-[40px] min-h-[40px] rounded-full flex items-center justify-center cursor-pointer transition-transform hover:scale-105 shrink-0 ${
          isMe ? "bg-surface text-brand" : "bg-brand text-on-brand"
        }`}
        title={isPlaying ? "Pause voice note" : "Play voice note"}
        aria-label={isPlaying ? "Pause voice note" : "Play voice note"}
      >
        {isPlaying ? (
          <Pause className="w-4 h-4" />
        ) : (
          <Play className="w-4 h-4 ml-0.5" />
        )}
      </button>

      <div className="flex items-center gap-0.5 h-6 flex-1 min-w-0">
        {WAVEFORM_BARS.map((h, i) => {
          const threshold = (i + 1) / WAVEFORM_BARS.length;
          const active = progress >= threshold;
          return (
            <span
              key={i}
              className={`w-1 rounded-full transition-opacity duration-150 ${
                !msg.audioAttachment && isPlaying ? "animate-pulse" : ""
              } ${
                isMe
                  ? active
                    ? "bg-on-brand"
                    : "bg-on-brand/40"
                  : active
                  ? "bg-brand"
                  : "bg-fg-muted/40"
              }`}
              style={{ height: `${h}%` }}
            />
          );
        })}
      </div>

      <span className="text-xs font-sans font-semibold tabular-nums shrink-0 opacity-90">
        {timeLabel}
      </span>
    </div>
  );
}

interface MessageBubbleProps {
  msg: MessageItem;
  senderName?: string;
  isMe: boolean;
  isLastSent: boolean;
  themeColor: MessengerTheme;
  quickEmoji: string;
  isHighlighted?: boolean;
  activeReactionMessageId: string | null;
  playingVoiceId: string | null;
  onHoverReaction: (id: string | null) => void;
  onToggleReaction: (messageId: string, emoji: string) => void;
  onReplyTo: (msg: MessageItem) => void;
  onTogglePin: (messageId: string) => void;
  onCopyMessage: (msg: MessageItem) => void;
  onEditMessage?: (messageId: string, newText: string) => void;
  onDeleteMessage?: (messageId: string) => void;
  onStartCallBack?: () => void;
  onPlayVoice: (id: string | null) => void;
  onOpenLightbox: (imageUrl: string) => void;
}

export const MessageBubble = memo(function MessageBubble({
  msg,
  senderName = "Peer",
  isMe,
  isLastSent,
  themeColor,
  quickEmoji,
  isHighlighted = false,
  activeReactionMessageId,
  playingVoiceId,
  onHoverReaction,
  onToggleReaction,
  onReplyTo,
  onTogglePin,
  onCopyMessage,
  onEditMessage,
  onDeleteMessage,
  onStartCallBack,
  onPlayVoice,
  onOpenLightbox,
}: MessageBubbleProps) {
  const activeTheme = THEME_GRADIENTS[themeColor || "classic"];
  const isReactionToolbarVisible = activeReactionMessageId === msg.id;
  const shouldReduceMotion = useReducedMotion();
  const longPressTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const hoverCloseTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const [isEditing, setIsEditing] = useState(false);
  const [draftText, setDraftText] = useState(msg.text);
  const [nowMs, setNowMs] = useState(() => Date.now());
  const callLog = parseCallLog(msg.text);
  const isWithinEditWindow =
    !msg.createdAt || nowMs - Date.parse(msg.createdAt) <= 15 * 60 * 1000;
  const canEdit =
    Boolean(isMe && onEditMessage) &&
    !callLog &&
    !msg.isVoiceNote &&
    !msg.imageAttachment &&
    !msg.fileAttachment &&
    !msg.isThumbsUp &&
    msg.text.trim().length > 0 &&
    isWithinEditWindow;

  const commitEdit = useCallback(() => {
    const clean = draftText.trim();
    if (!clean || clean === msg.text.trim()) {
      setIsEditing(false);
      setDraftText(msg.text);
      return;
    }
    onEditMessage?.(msg.id, clean);
    setIsEditing(false);
  }, [draftText, msg.id, msg.text, onEditMessage]);

  const clearLongPress = useCallback(() => {
    if (longPressTimerRef.current) {
      clearTimeout(longPressTimerRef.current);
      longPressTimerRef.current = null;
    }
  }, []);

  const clearHoverClose = useCallback(() => {
    if (hoverCloseTimerRef.current) {
      clearTimeout(hoverCloseTimerRef.current);
      hoverCloseTimerRef.current = null;
    }
  }, []);

  useEffect(() => {
    return () => {
      clearLongPress();
      clearHoverClose();
    };
  }, [clearLongPress, clearHoverClose]);

  const handleMouseEnter = useCallback(() => {
    clearHoverClose();
    setNowMs(Date.now());
    onHoverReaction(msg.id);
  }, [clearHoverClose, msg.id, onHoverReaction]);

  const handleMouseLeave = useCallback(() => {
    clearHoverClose();
    hoverCloseTimerRef.current = setTimeout(() => {
      onHoverReaction(null);
    }, 180);
  }, [clearHoverClose, onHoverReaction]);

  const handleTouchStart = useCallback(() => {
    clearLongPress();
    longPressTimerRef.current = setTimeout(() => {
      onHoverReaction(msg.id);
    }, 420);
  }, [clearLongPress, msg.id, onHoverReaction]);

  if (callLog) {
    const isMissedOrDeclined =
      callLog.status === "missed" ||
      callLog.status === "declined" ||
      (callLog.status === "cancelled" && !isMe);
    const title = formatCallLogTitle(callLog, isMe);
    const detail =
      callLog.status === "answered" && callLog.durationSec > 0
        ? `${formatCallDuration(callLog.durationSec)} · ${msg.time}`
        : callLog.status === "missed"
        ? `No answer · ${msg.time}`
        : msg.time;
    return (
      <div className={`flex items-end gap-2 ${isMe ? "justify-end" : "justify-start"}`}>
        {!isMe && <Avatar name={senderName} size="sm" className="mb-1 shrink-0" />}
        <div className="flex items-center gap-3 px-3.5 py-2.5 rounded-2xl bg-surface border border-line max-w-xs">
          <div
            className={`w-9 h-9 rounded-full flex items-center justify-center shrink-0 ${
              isMissedOrDeclined
                ? "bg-danger-light text-danger"
                : callLog.status === "answered"
                ? "bg-success-light text-success"
                : "bg-surface-2 text-fg-muted"
            }`}
          >
            {isMissedOrDeclined ? (
              <PhoneMissed className="w-4 h-4" />
            ) : callLog.status === "cancelled" ? (
              <PhoneOff className="w-4 h-4" />
            ) : (
              <PhoneCall className="w-4 h-4" />
            )}
          </div>
          <div className="min-w-0">
            <p className="text-sm font-semibold text-fg leading-tight truncate">{title}</p>
            <p className="text-xs text-fg-muted mt-0.5 tabular-nums truncate">{detail}</p>
          </div>
          {onStartCallBack && (
            <button
              type="button"
              onClick={onStartCallBack}
              title="Call back"
              aria-label="Call back"
              className="w-9 h-9 min-w-[36px] min-h-[36px] rounded-full bg-surface-2 border border-line text-brand hover:bg-brand-soft flex items-center justify-center cursor-pointer transition-colors shrink-0"
            >
              <PhoneCall className="w-4 h-4" />
            </button>
          )}
        </div>
      </div>
    );
  }

  return (
    <div
      className={`relative flex items-end gap-2 ${
        isMe ? "justify-end" : "justify-start"
      } ${isReactionToolbarVisible ? "z-30" : "z-0"} ${
        isHighlighted ? "bg-warning-light p-1 rounded-xl" : ""
      }`}
    >
      {/* Contact Avatar for Incoming Messages */}
      {!isMe && (
        <Avatar
          name={senderName}
          size="sm"
          className="mb-5 shrink-0"
        />
      )}

      {/* Message Bubble + Action Toolbar Wrapper (Hover/Long-Press Zone) */}
      <div
        onMouseEnter={handleMouseEnter}
        onMouseLeave={handleMouseLeave}
        onTouchStart={handleTouchStart}
        onTouchEnd={clearLongPress}
        onTouchMove={clearLongPress}
        onTouchCancel={clearLongPress}
        onContextMenu={(e) => {
          e.preventDefault();
          clearHoverClose();
          onHoverReaction(msg.id);
        }}
        className={`relative max-w-[82%] sm:max-w-md flex flex-col ${
          isMe ? "items-end" : "items-start"
        }`}
      >
        {/* Floating Reaction & Action Bar (Messenger Style, zero-gap hover bridge) */}
        <AnimatePresence>
          {isReactionToolbarVisible && (
            <div
              onClick={(e) => e.stopPropagation()}
              className={`absolute bottom-full z-30 pb-2 ${
                isMe ? "right-0" : "left-0"
              }`}
            >
              <motion.div
                initial={
                  shouldReduceMotion
                    ? { opacity: 0 }
                    : { opacity: 0, y: 4, scale: 0.96 }
                }
                animate={
                  shouldReduceMotion
                    ? { opacity: 1 }
                    : { opacity: 1, y: 0, scale: 1 }
                }
                exit={
                  shouldReduceMotion
                    ? { opacity: 0 }
                    : { opacity: 0, y: 4, scale: 0.96 }
                }
                transition={{ duration: 0.14, ease: [0.16, 1, 0.3, 1] }}
                className="flex items-center gap-0.5 px-2 py-1 rounded-full bg-surface border border-line shadow-lg ring-1 ring-black/5 dark:ring-white/5 whitespace-nowrap"
              >
                {EMOJI_REACTIONS_LIST.map((emoji) => (
                  <button
                    key={emoji}
                    type="button"
                    onClick={() => onToggleReaction(msg.id, emoji)}
                    className="w-7 h-7 flex items-center justify-center rounded-full hover:bg-surface-2 hover:scale-125 active:scale-95 transition-transform duration-150 text-base leading-none cursor-pointer emoji-glyph"
                    title={`React ${emoji}`}
                    aria-label={`React with ${emoji}`}
                  >
                    {emoji}
                  </button>
                ))}

                <span className="w-px h-5 bg-line mx-1 shrink-0" />

                <button
                  type="button"
                  onClick={() => onReplyTo(msg)}
                  className="w-7 h-7 flex items-center justify-center hover:bg-surface-2 rounded-full text-fg-muted hover:text-brand transition-colors cursor-pointer"
                  title="Reply"
                  aria-label="Reply to message"
                >
                  <Reply className="w-3.5 h-3.5" />
                </button>

                <button
                  type="button"
                  onClick={() => onTogglePin(msg.id)}
                  className="w-7 h-7 flex items-center justify-center hover:bg-surface-2 rounded-full text-fg-muted hover:text-warning transition-colors cursor-pointer"
                  title="Pin message"
                  aria-label="Pin message"
                >
                  <Pin className="w-3.5 h-3.5" />
                </button>

                <button
                  type="button"
                  onClick={() => onCopyMessage(msg)}
                  className="w-7 h-7 flex items-center justify-center hover:bg-surface-2 rounded-full text-fg-muted hover:text-brand transition-colors cursor-pointer"
                  title="Copy message"
                  aria-label="Copy message"
                >
                  <Copy className="w-3.5 h-3.5" />
                </button>

                {canEdit && (
                  <button
                    type="button"
                    onClick={() => {
                      setDraftText(msg.text);
                      setIsEditing(true);
                      onHoverReaction(null);
                    }}
                    className="w-7 h-7 flex items-center justify-center hover:bg-surface-2 rounded-full text-fg-muted hover:text-brand transition-colors cursor-pointer"
                    title="Edit message"
                    aria-label="Edit message"
                  >
                    <Pencil className="w-3.5 h-3.5" />
                  </button>
                )}

                {isMe && onDeleteMessage && (
                  <button
                    type="button"
                    onClick={() => onDeleteMessage(msg.id)}
                    className="w-7 h-7 flex items-center justify-center hover:bg-danger-light rounded-full text-fg-muted hover:text-danger transition-colors cursor-pointer"
                    title="Delete message"
                    aria-label="Delete message"
                  >
                    <Trash2 className="w-3.5 h-3.5" />
                  </button>
                )}
              </motion.div>
            </div>
          )}
        </AnimatePresence>
        {/* Quoted Message Preview if replying */}
        {msg.replyTo && (
          <div
            className={`text-xs mb-1 px-3 py-1.5 rounded-xl border flex items-center gap-2 opacity-85 truncate ${
              isMe
                ? "bg-brand/10 border-brand/20 text-fg"
                : "bg-surface-2 border-line text-fg-muted"
            }`}
          >
            <Reply className="w-3 h-3 shrink-0 rotate-180" />
            <span className="font-bold shrink-0">{msg.replyTo.sender}:</span>
            <span className="truncate italic">{msg.replyTo.text}</span>
          </div>
        )}

        {/* Bubble Content: Image Attachment */}
        {msg.imageAttachment && (
          <button
            type="button"
            onClick={() => onOpenLightbox(msg.imageAttachment!)}
            className="relative max-w-[260px] rounded-2xl overflow-hidden mb-1 cursor-pointer border border-line group/img shadow-2xs block text-left bg-surface-2"
            aria-label="View attached image full screen"
          >
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={msg.imageAttachment}
              alt="Attached media"
              loading="lazy"
              decoding="async"
              className="w-full max-h-[260px] object-contain group-hover/img:scale-[1.02] transition-transform duration-200"
            />
            <div className="absolute inset-0 bg-black/0 group-hover/img:bg-black/15 transition-colors flex items-center justify-center">
              <Maximize2 className="w-5 h-5 text-white opacity-0 group-hover/img:opacity-100 transition-opacity drop-shadow-md" />
            </div>
          </button>
        )}

        {/* Bubble Content: File Attachment */}
        {msg.fileAttachment && (
          <a
            href={msg.fileAttachment.url}
            target="_blank"
            rel="noopener noreferrer"
            download={msg.fileAttachment.name}
            className={`flex items-center gap-3 px-3.5 py-2.5 rounded-2xl border mb-1.5 transition-colors max-w-xs ${
              isMe
                ? "bg-brand/10 border-brand/25 hover:bg-brand/15 text-fg"
                : "bg-surface-2 border-line hover:bg-surface-3 text-fg"
            }`}
          >
            <div className="w-10 h-10 rounded-xl bg-brand/15 text-brand flex items-center justify-center shrink-0">
              <FileText className="w-5 h-5" />
            </div>
            <div className="min-w-0 flex-1 text-left">
              <p className="text-xs font-semibold text-fg truncate">
                {msg.fileAttachment.name}
              </p>
              <p className="text-[11px] text-fg-muted font-mono">
                {msg.fileAttachment.ext || "FILE"} • Click to open
              </p>
            </div>
            <Download className="w-4 h-4 text-fg-muted shrink-0" />
          </a>
        )}

        {/* Bubble Content: Voice Note */}
        {msg.isVoiceNote ? (
          <VoiceNotePlayer
            msg={msg}
            isMe={isMe}
            isPlaying={playingVoiceId === msg.id}
            activeBubbleClass={activeTheme.bubble}
            onTogglePlay={() =>
              onPlayVoice(playingVoiceId === msg.id ? null : msg.id)
            }
          />
        ) : msg.isThumbsUp ? (
          /* Bubble Content: Big Messenger Thumbs Up / Sticker */
          <div className="p-2 cursor-pointer hover:scale-110 active:scale-95 transition-transform">
            <span className="text-5xl leading-none emoji-glyph">
              {msg.thumbsUpEmoji || quickEmoji || "👍"}
            </span>
          </div>
        ) : (msg.imageAttachment || msg.fileAttachment) &&
          (!msg.text || msg.text.trim().startsWith("📎")) ? null : (
          /* Bubble Content: Regular Message Text or Inline Edit */
          isEditing ? (
            <div className="min-w-[220px] max-w-sm rounded-2xl bg-surface border border-brand/50 p-2.5 shadow-sm space-y-2">
              <textarea
                value={draftText}
                autoFocus
                rows={2}
                onChange={(e) => setDraftText(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === "Enter" && !e.shiftKey) {
                    e.preventDefault();
                    commitEdit();
                  } else if (e.key === "Escape") {
                    setIsEditing(false);
                    setDraftText(msg.text);
                  }
                }}
                aria-label="Edit message text"
                className="w-full resize-none bg-surface-2 border border-line rounded-xl px-3 py-2 text-sm text-fg focus:outline-none focus:border-brand"
              />
              <div className="flex items-center justify-end gap-1.5">
                <button
                  type="button"
                  onClick={() => {
                    setIsEditing(false);
                    setDraftText(msg.text);
                  }}
                  className="min-h-[32px] px-2.5 rounded-lg bg-surface-2 border border-line text-xs font-semibold text-fg-muted hover:text-fg inline-flex items-center gap-1 cursor-pointer"
                >
                  <X className="w-3.5 h-3.5" />
                  Cancel
                </button>
                <button
                  type="button"
                  onClick={commitEdit}
                  className="min-h-[32px] px-2.5 rounded-lg bg-brand text-on-brand text-xs font-semibold inline-flex items-center gap-1 cursor-pointer hover:opacity-90"
                >
                  <Check className="w-3.5 h-3.5" />
                  Save
                </button>
              </div>
            </div>
          ) : (
            <div
              className={`px-4 py-2.5 text-sm leading-relaxed shadow-2xs font-normal ${
                isMe
                  ? "bg-brand text-on-brand rounded-2xl rounded-br-[4px]"
                  : "bg-surface-2 text-fg rounded-2xl rounded-bl-[4px] border border-line"
              }`}
            >
              {renderEmojiText(msg.text)}
            </div>
          )
        )}

        {/* Attached Emoji Reactions Row (never overlaps timestamp) */}
        {msg.reactions && msg.reactions.length > 0 && (
          <div
            className={`flex items-center gap-1 -mt-2 relative z-10 px-1 ${
              isMe ? "justify-end" : "justify-start"
            }`}
          >
            <div className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-surface border border-line shadow-2xs text-xs">
              {msg.reactions.map((r, i) => (
                <span key={i} className="inline-flex items-center gap-0.5 font-semibold">
                  <span className="emoji-glyph">{r.emoji}</span>
                  {r.count > 1 && (
                    <span className="text-xs text-fg-muted tabular-nums">{r.count}</span>
                  )}
                </span>
              ))}
            </div>
          </div>
        )}

        {/* Message Time & Read Receipt */}
        <div
          className={`flex items-center gap-1.5 mt-1 px-1 text-xs text-fg-muted tabular-nums ${
            isMe ? "justify-end" : "justify-start"
          }`}
        >
          {msg.editedAt && <span className="italic">Edited ·</span>}
          <span>{msg.time}</span>
          {isMe && (
            <CheckCheck
              className={`w-3.5 h-3.5 shrink-0 ${
                isLastSent ? "text-brand" : "text-fg-muted"
              }`}
              aria-label={isLastSent ? "Read" : "Delivered"}
            />
          )}
        </div>
      </div>
    </div>
  );
});

