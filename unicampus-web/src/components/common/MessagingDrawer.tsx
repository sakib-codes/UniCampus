"use client";

import { useState, useEffect, useRef } from "react";
import Link from "next/link";
import { renderEmojiText } from "@/components/messages/emojiText";
import { useChatAutoScroll } from "@/hooks/useChatAutoScroll";
import {
  X,
  Send,
  Search,
  MessageSquare,
  Maximize2,
  ArrowLeft,
  Copy,
  Check,
  Trash2,
} from "lucide-react";
import ProfileAvatar from "@/components/common/ProfileAvatar";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import {
  messagesService,
  MESSAGES_UPDATED_EVENT,
} from "@/lib/services/messagesService";
import type { Conversation, MessageItem } from "@/components/messages/types";

export type { Conversation, MessageItem };

interface MessagingDrawerProps {
  isOpen: boolean;
  onClose: () => void;
  initialPeerName?: string | null;
}

export function MessagingDrawer({
  isOpen,
  onClose,
  initialPeerName,
}: MessagingDrawerProps) {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const isTeacher = currentUser?.role === "teacher";

  const [conversations, setConversations] = useState<Conversation[]>(() =>
    messagesService.getConversations(currentUser, isDemoMode)
  );
  const [activeConvId, setActiveConvId] = useState<string>("");
  const [inputText, setInputText] = useState("");
  const [sendError, setSendError] = useState<string | null>(null);
  const [searchQuery, setSearchQuery] = useState("");
  const [isMobileThreadOpen, setIsMobileThreadOpen] = useState(false);
  const [activeActionMsgId, setActiveActionMsgId] = useState<string | null>(null);
  const [copiedMsgId, setCopiedMsgId] = useState<string | null>(null);
  const drawerLongPressRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const drawerHoverCloseRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const clearDrawerLongPress = () => {
    if (drawerLongPressRef.current) {
      clearTimeout(drawerLongPressRef.current);
      drawerLongPressRef.current = null;
    }
  };

  const clearDrawerHoverClose = () => {
    if (drawerHoverCloseRef.current) {
      clearTimeout(drawerHoverCloseRef.current);
      drawerHoverCloseRef.current = null;
    }
  };

  useEffect(() => {
    return () => {
      clearDrawerLongPress();
      clearDrawerHoverClose();
    };
  }, []);

  useEffect(() => {
    const sync = () => {
      const next = messagesService.getConversations(currentUser, isDemoMode);
      setConversations(next);
      setActiveConvId((prev) => {
        if (initialPeerName) {
          const match = next.find(
            (c) => c.name.toLowerCase() === initialPeerName.toLowerCase()
          );
          if (match) return match.id;
        }
        if (prev && next.some((c) => c.id === prev)) return prev;
        return next[0]?.id ?? "";
      });
    };

    queueMicrotask(sync);
    if (isOpen) {
      void messagesService.hydrateFromSupabase(currentUser).then((next) => {
        setConversations(next);
        setActiveConvId((prev) => {
          if (initialPeerName) {
            const match = next.find(
              (c) => c.name.toLowerCase() === initialPeerName.toLowerCase()
            );
            if (match) return match.id;
          }
          if (prev && next.some((c) => c.id === prev)) return prev;
          return next[0]?.id ?? "";
        });
      });
    }

    window.addEventListener(MESSAGES_UPDATED_EVENT, sync);
    window.addEventListener("unicampus:profiles-updated", sync);
    return () => {
      window.removeEventListener(MESSAGES_UPDATED_EVENT, sync);
      window.removeEventListener("unicampus:profiles-updated", sync);
    };
  }, [currentUser, isDemoMode, initialPeerName, isOpen]);

  const activeConv =
    conversations.find((c) => c.id === activeConvId) || conversations[0] || null;

  const { scrollContainerRef, messagesEndRef, handleScroll } =
    useChatAutoScroll({
      conversationId: activeConv?.id,
      messages: activeConv?.messages ?? [],
      isActive: isOpen,
    });

  useEffect(() => {
    if (!isOpen || !activeConv || activeConv.unreadCount <= 0) return;
    const isThreadVisible =
      isMobileThreadOpen ||
      (typeof window !== "undefined" && window.innerWidth >= 768);
    if (!isThreadVisible) return;
    queueMicrotask(() => {
      setConversations(
        messagesService.markThreadAsRead(currentUser, isDemoMode, activeConv.id)
      );
    });
  }, [activeConv, currentUser, isDemoMode, isMobileThreadOpen, isOpen]);

  const handleSendMessage = (e: React.FormEvent) => {
    e.preventDefault();
    if (isMaintenanceLocked) {
      setSendError(maintenanceReason);
      return;
    }
    if (!inputText.trim() || !activeConv) return;

    const text = inputText.trim();
    try {
      setSendError(null);
      const updated = messagesService.sendMessage({
        currentUser,
        isDemoMode,
        peerId: activeConv.id,
        text,
      });
      setConversations(updated);
      setInputText("");
    } catch (err) {
      setSendError(err instanceof Error ? err.message : maintenanceReason);
      return;
    }

    if (isDemoMode) {
      setTimeout(() => {
        const replyMsg: MessageItem = {
          id: `reply-${Date.now()}`,
          sender: "them",
          text: isTeacher
            ? "Acknowledged sir, thank you!"
            : "Noted. We can discuss this during consultation hours.",
          time: new Date().toLocaleTimeString([], {
            hour: "2-digit",
            minute: "2-digit",
          }),
        };

        const withReply = messagesService.updateConversationMeta(
          currentUser,
          isDemoMode,
          activeConv.id,
          (conv) => ({
            ...conv,
            lastMessage: replyMsg.text,
            lastTime: replyMsg.time,
            messages: [...conv.messages, replyMsg],
          })
        );
        setConversations(withReply);
      }, 1200);
    }
  };

  // Body scroll lock while drawer is open
  useEffect(() => {
    if (!isOpen) return;
    const originalOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = originalOverflow;
    };
  }, [isOpen]);

  if (!isOpen) return null;

  const filteredConversations = conversations.filter(
    (c) =>
      c.name.toLowerCase().includes(searchQuery.toLowerCase()) ||
      c.role.toLowerCase().includes(searchQuery.toLowerCase())
  );

  return (
    <div
      className="fixed inset-0 z-50 overflow-hidden flex justify-end"
      role="dialog"
      aria-modal="true"
      aria-label="Campus Messenger"
    >
      <button
        type="button"
        aria-label="Close"
        tabIndex={-1}
        onClick={onClose}
        className="fixed inset-0 bg-black/45 dark:bg-black/70 cursor-default"
      />
      <div
        className="relative z-10 w-full max-w-2xl h-full bg-surface border-l border-line shadow-lg flex flex-col md:flex-row min-h-0"
      >
        {/* Left Side: Conversation Contacts List */}
        <div
          className={`w-full md:w-72 border-r border-line flex-col h-full min-h-0 bg-canvas shrink-0 ${
            isMobileThreadOpen ? "hidden md:flex" : "flex"
          }`}
        >
          {/* Header */}
          <div className="p-4 border-b border-line flex items-center justify-between bg-surface">
            <div className="flex items-center gap-2.5">
              <div className="w-9 h-9 rounded-xl bg-brand-soft text-brand flex items-center justify-center">
                <MessageSquare className="w-4 h-4" />
              </div>
              <div>
                <h3 className="font-semibold text-[15px] text-fg">Messages</h3>
                <p className="text-xs text-fg-muted">Direct academic chat</p>
              </div>
            </div>
            <button
              type="button"
              onClick={onClose}
              className="min-w-[44px] min-h-[44px] bg-surface-2/70 text-fg-muted border border-line/60 hover:bg-danger-light hover:text-danger hover:border-danger/25 rounded-xl flex items-center justify-center transition-colors cursor-pointer"
              title="Close messenger"
              aria-label="Close messenger"
            >
              <X className="w-4 h-4" />
            </button>
          </div>

          {/* Search Contacts */}
          <div className="p-3">
            <div className="relative">
              <Search className="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-fg-muted" />
              <input
                type="text"
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Search chats, faculty..."
                aria-label="Search chats, faculty"
                className="w-full pl-9 pr-3 py-2 text-sm bg-surface border border-line rounded-xl text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
              />
            </div>
          </div>

          {/* Conversations List */}
          <div className="flex-1 overflow-y-auto px-2 pb-3 space-y-1">
            {filteredConversations.length === 0 ? (
              <p className="p-4 text-center text-xs text-fg-muted">
                No matching campus contacts found.
              </p>
            ) : (
              filteredConversations.map((conv) => {
                const isSelected = conv.id === activeConv?.id;
                return (
                  <button
                    key={conv.id}
                    type="button"
                    onClick={() => {
                      setActiveConvId(conv.id);
                      setIsMobileThreadOpen(true);
                      setConversations(
                        messagesService.markThreadAsRead(
                          currentUser,
                          isDemoMode,
                          conv.id
                        )
                      );
                    }}
                    className={`w-full p-3 rounded-xl text-left transition-colors flex items-start gap-3 cursor-pointer ${
                      isSelected
                        ? "bg-surface border border-line"
                        : "hover:bg-surface-2"
                    }`}
                  >
                    <div className="relative shrink-0">
                      <ProfileAvatar size="md" alt={conv.name} />
                      {conv.isOnline && (
                        <span className="absolute bottom-0 right-0 w-2.5 h-2.5 bg-success rounded-full ring-2 ring-surface" />
                      )}
                    </div>

                    <div className="flex-1 min-w-0">
                      <div className="flex items-center justify-between gap-2 mb-0.5">
                        <p
                          className={`font-semibold text-sm truncate ${
                            isSelected ? "text-brand" : "text-fg"
                          }`}
                        >
                          {conv.name}
                        </p>
                        <span className="text-xs text-fg-muted shrink-0">
                          {conv.lastTime}
                        </span>
                      </div>
                      <p className="text-xs text-fg-muted truncate mb-0.5">
                        {conv.role}
                      </p>
                      <p className="text-xs text-fg-muted truncate">
                        {conv.lastMessage}
                      </p>
                    </div>

                    {conv.unreadCount > 0 && (
                      <span className="min-w-[20px] h-5 px-1.5 rounded-full bg-brand text-on-brand text-[12px] font-semibold flex items-center justify-center shrink-0 mt-0.5 tabular-nums">
                        {conv.unreadCount}
                      </span>
                    )}
                  </button>
                );
              })
            )}
          </div>
        </div>

        {/* Right Side: Active Chat Thread */}
        <div
          className={`flex-1 flex-col h-full min-h-0 bg-surface ${
            isMobileThreadOpen ? "flex" : "hidden md:flex"
          }`}
        >
          {/* Thread Header */}
          {activeConv ? (
            <div className="p-4 border-b border-line flex items-center justify-between bg-surface">
              <div className="flex items-center gap-3 min-w-0">
                <button
                  type="button"
                  onClick={() => setIsMobileThreadOpen(false)}
                  className="md:hidden min-w-[44px] min-h-[44px] -ml-2 text-fg-muted hover:text-fg rounded-xl hover:bg-surface-2 flex items-center justify-center cursor-pointer"
                  title="Back to conversations"
                  aria-label="Back to conversations"
                >
                  <ArrowLeft className="w-4 h-4" />
                </button>

                <div className="relative shrink-0">
                  <ProfileAvatar size="sm" alt={activeConv.name} />
                  {activeConv.isOnline && (
                    <span className="absolute bottom-0 right-0 w-2.5 h-2.5 bg-success rounded-full ring-2 ring-surface" />
                  )}
                </div>
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <h4 className="font-semibold text-sm text-fg truncate">
                      {activeConv.name}
                    </h4>
                    {activeConv.isOnline && (
                      <span className="text-xs font-medium text-success shrink-0">
                        Active
                      </span>
                    )}
                  </div>
                  <p className="text-xs text-fg-muted truncate">
                    {activeConv.role}
                  </p>
                </div>
              </div>

              <div className="flex items-center gap-1">
                <Link
                  href="/messages"
                  onClick={onClose}
                  title="Open full-page messenger"
                  aria-label="Open full-page messenger"
                  className="min-w-[44px] min-h-[44px] text-fg-muted hover:text-brand rounded-xl hover:bg-surface-2 flex items-center justify-center transition-colors"
                >
                  <Maximize2 className="w-4 h-4" />
                </Link>

                <button
                  type="button"
                  onClick={onClose}
                  title="Close messenger"
                  aria-label="Close messenger"
                  className="min-w-[44px] min-h-[44px] bg-surface-2/70 text-fg-muted border border-line/60 hover:bg-danger-light hover:text-danger hover:border-danger/25 rounded-xl flex items-center justify-center transition-colors cursor-pointer"
                >
                  <X className="w-4 h-4" />
                </button>
              </div>
            </div>
          ) : null}

          {/* Message Bubbles Area */}
          <div
            ref={scrollContainerRef}
            onScroll={handleScroll}
            onClick={() => {
              if (activeActionMsgId) setActiveActionMsgId(null);
            }}
            className="flex-1 overflow-y-auto p-4 space-y-3.5 bg-canvas/40"
          >
            {activeConv && activeConv.messages.length === 0 ? (
              <div className="h-full flex items-center justify-center text-center text-xs text-fg-muted p-6">
                Send a message to start your direct thread with {activeConv.name}.
              </div>
            ) : (
              activeConv?.messages.map((msg) => {
                const isMe = msg.sender === "me";
                const showActions = activeActionMsgId === msg.id;
                return (
                  <div
                    key={msg.id}
                    className={`relative flex flex-col ${
                      isMe ? "items-end" : "items-start"
                    } ${showActions ? "z-30" : "z-0"}`}
                  >
                    <div
                      onMouseEnter={() => {
                        clearDrawerHoverClose();
                        setActiveActionMsgId(msg.id);
                      }}
                      onMouseLeave={() => {
                        clearDrawerHoverClose();
                        drawerHoverCloseRef.current = setTimeout(() => {
                          setActiveActionMsgId(null);
                        }, 180);
                      }}
                      onTouchStart={() => {
                        clearDrawerLongPress();
                        drawerLongPressRef.current = setTimeout(() => {
                          setActiveActionMsgId(msg.id);
                        }, 420);
                      }}
                      onTouchEnd={clearDrawerLongPress}
                      onTouchMove={clearDrawerLongPress}
                      onTouchCancel={clearDrawerLongPress}
                      onContextMenu={(e) => {
                        e.preventDefault();
                        clearDrawerHoverClose();
                        setActiveActionMsgId(msg.id);
                      }}
                      className={`relative max-w-[82%] flex flex-col ${
                        isMe ? "items-end" : "items-start"
                      }`}
                    >
                      {showActions && (
                        <div
                          onClick={(e) => e.stopPropagation()}
                          className={`absolute bottom-full z-30 pb-1.5 ${
                            isMe ? "right-0" : "left-0"
                          }`}
                        >
                          <div className="flex items-center gap-0.5 px-1.5 py-0.5 rounded-full bg-surface border border-line shadow-md ring-1 ring-black/5 dark:ring-white/5">
                            <button
                              type="button"
                              onClick={() => {
                                if (
                                  typeof navigator !== "undefined" &&
                                  navigator.clipboard?.writeText
                                ) {
                                  void navigator.clipboard.writeText(msg.text);
                                }
                                setCopiedMsgId(msg.id);
                                setTimeout(() => setCopiedMsgId(null), 1500);
                              }}
                              className="w-7 h-7 flex items-center justify-center rounded-full text-fg-muted hover:text-brand hover:bg-surface-2 transition-colors cursor-pointer"
                              title="Copy message"
                              aria-label="Copy message"
                            >
                              {copiedMsgId === msg.id ? (
                                <Check className="w-3.5 h-3.5 text-success" />
                              ) : (
                                <Copy className="w-3.5 h-3.5" />
                              )}
                            </button>
                            {isMe && (
                              <button
                                type="button"
                                onClick={() => {
                                  if (isMaintenanceLocked) {
                                    setSendError(maintenanceReason);
                                    return;
                                  }
                                  const { conversations: updated, deleted } =
                                    messagesService.deleteMessage(
                                      currentUser,
                                      isDemoMode,
                                      activeConv.id,
                                      msg.id
                                    );
                                  setActiveActionMsgId(null);
                                  if (deleted) setConversations(updated);
                                }}
                                className="w-7 h-7 flex items-center justify-center rounded-full text-fg-muted hover:text-danger hover:bg-danger-light transition-colors cursor-pointer"
                                title="Delete message"
                                aria-label="Delete message"
                              >
                                <Trash2 className="w-3.5 h-3.5" />
                              </button>
                            )}
                          </div>
                        </div>
                      )}
                      <div
                        className={`rounded-2xl px-4 py-2.5 text-sm leading-relaxed ${
                          isMe
                            ? "bg-brand text-on-brand rounded-br-xs"
                            : "bg-surface-2 border border-line text-fg rounded-bl-xs"
                        }`}
                      >
                        {renderEmojiText(msg.text)}
                      </div>
                    </div>
                    <span className="text-xs text-fg-muted mt-1 px-1">
                      {msg.time}
                      {isMe ? " • Delivered" : ""}
                    </span>
                  </div>
                );
              })
            )}
            <div ref={messagesEndRef} />
          </div>

          {(isMaintenanceLocked || sendError) && (
            <div
              role="alert"
              className="mx-3 mt-2 px-3 py-2 rounded-xl bg-danger-light border border-danger/30 text-xs text-danger font-medium"
            >
              {sendError || maintenanceReason}
            </div>
          )}

          {/* Composer Input Area */}
          <form
            onSubmit={handleSendMessage}
            className="p-3 border-t border-line flex items-center gap-2 bg-surface"
          >
            <input
              type="text"
              aria-label={`Message ${activeConv?.name ?? "conversation"}`}
              value={inputText}
              onChange={(e) => setInputText(e.target.value)}
              disabled={!activeConv || isMaintenanceLocked}
              placeholder={
                isMaintenanceLocked
                  ? "Messaging disabled during Maintenance Lockdown"
                  : activeConv
                  ? `Message ${activeConv.name}...`
                  : "Select a contact to message..."
              }
              className="flex-1 min-h-[44px] px-3.5 py-2 text-sm bg-surface-2 border border-line rounded-xl text-fg placeholder:text-fg-muted focus:outline-none focus-visible:ring-2 focus-visible:ring-brand disabled:opacity-50"
            />
            <button
              type="submit"
              disabled={!inputText.trim() || !activeConv || isMaintenanceLocked}
              className="min-h-[44px] px-4 py-2 rounded-xl bg-brand hover:bg-brand-hover text-on-brand text-sm font-medium flex items-center gap-1.5 disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer"
            >
              <Send className="w-4 h-4" />
              <span>Send</span>
            </button>
          </form>
        </div>
      </div>
    </div>
  );
}
