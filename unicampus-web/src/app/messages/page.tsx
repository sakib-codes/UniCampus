"use client";

import React, { useState, useEffect, useCallback, useMemo, useRef } from "react";
import { MessageSquare } from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { Toast } from "@/components/ui/Toast";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { adminService } from "@/lib/services/adminService";
import {
  buildCanonicalThreadId,
  messagesService,
  MESSAGES_UPDATED_EVENT,
  OPEN_CHAT_PEER_EVENT,
  parseMessageTargetUrl,
} from "@/lib/services/messagesService";
import { callSignalingService } from "@/lib/services/callSignalingService";
import {
  Conversation,
  MessageItem,
  MessengerTheme,
  playMessengerChime,
  ConversationList,
  ChatHeader,
  MessageStream,
  MessageComposer,
  ThreadInfoDrawer,
  NewChatModal,
  LightboxModal,
} from "@/components/messages";

export type {
  MessengerTheme,
  MessageReaction,
  SharedFile,
  MessageItem,
  Conversation,
} from "@/components/messages";

export default function MessagesPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const isTeacher = currentUser?.role === "teacher";

  const [conversations, setConversations] = useState<Conversation[]>(() =>
    messagesService.getConversations(currentUser, isDemoMode)
  );
  const [activeConvId, setActiveConvId] = useState<string>("");
  const [activeCategory, setActiveCategory] = useState<
    "all" | "faculty" | "peers" | "office"
  >("all");
  const [searchQuery, setSearchQuery] = useState("");
  const [isMobileConversationOpen, setIsMobileConversationOpen] = useState(false);
  const [isDetailsOpen, setIsDetailsOpen] = useState(false);
  const [activeReactionMessageId, setActiveReactionMessageId] = useState<string | null>(null);

  // Advanced States
  const [isTyping, setIsTyping] = useState(false);
  const [replyingToMessage, setReplyingToMessage] = useState<MessageItem | null>(null);
  const [playingVoiceId, setPlayingVoiceId] = useState<string | null>(null);
  const [lightboxImage, setLightboxImage] = useState<string | null>(null);
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone?: "success" | "danger";
  }>({
    open: false,
    message: "",
    tone: "success",
  });

  // In-Chat Search
  const [isSearchInChatOpen, setIsSearchInChatOpen] = useState(false);
  const [inChatSearchTerm, setInChatSearchTerm] = useState("");

  // New Chat Modal
  const [isNewChatModalOpen, setIsNewChatModalOpen] = useState(false);

  // Listen for incoming WebRTC audio/screen-share calls (rendered by global call overlay)
  useEffect(() => {
    if (!isDemoMode && currentUser?.id) {
      callSignalingService.listenForIncomingCalls(
        currentUser.id,
        currentUser.full_name || currentUser.email || "UniCampus User"
      );
    }
  }, [currentUser, isDemoMode]);

  // Resizable panel widths
  const [leftPanelWidth, setLeftPanelWidth] = useState(350);
  const [rightPanelWidth, setRightPanelWidth] = useState(320);
  const [isDraggingLeft, setIsDraggingLeft] = useState(false);
  const [isDraggingRight, setIsDraggingRight] = useState(false);

  // Hydrate conversations from shared messagesService + Supabase Realtime
  const pendingTargetRef = useRef<{
    peerId: string | null;
    threadId: string | null;
  } | null>(null);

  const selectTargetOrFallback = useCallback(
    (next: Conversation[]) => {
      const target = pendingTargetRef.current;
      if (target && (target.peerId || target.threadId)) {
        const matched = next.find((c) => {
          if (target.peerId && c.id === target.peerId) return true;
          if (target.threadId && currentUser?.id) {
            return buildCanonicalThreadId(currentUser.id, c.id) === target.threadId;
          }
          return false;
        });
        if (matched) {
          pendingTargetRef.current = null;
          setActiveCategory("all");
          setIsMobileConversationOpen(true);
          setActiveConvId(matched.id);
          setConversations(
            messagesService.markThreadAsRead(currentUser, isDemoMode, matched.id)
          );
          return;
        }
      }
      setConversations(next);
      setActiveConvId((prev) =>
        prev && next.some((c) => c.id === prev) ? prev : next[0]?.id || ""
      );
    },
    [currentUser, isDemoMode]
  );

  useEffect(() => {
    const readFromUrl = () => {
      if (typeof window === "undefined") return;
      const parsed = parseMessageTargetUrl(
        `/messages${window.location.search || ""}`
      );
      if (parsed.peerId || parsed.threadId) {
        pendingTargetRef.current = parsed;
      }
    };
    readFromUrl();

    const applyTarget = (detail: {
      peerId?: string | null;
      threadId?: string | null;
    }) => {
      const peerId = detail?.peerId?.trim() || null;
      const threadId = detail?.threadId?.trim() || null;
      if (!peerId && !threadId) return;
      pendingTargetRef.current = { peerId, threadId };
      const next = messagesService.getConversations(currentUser, isDemoMode);
      selectTargetOrFallback(next);
    };

    const handleOpenPeerEvent = (e: Event) => {
      const detail = (
        e as CustomEvent<{ peerId?: string | null; threadId?: string | null }>
      ).detail;
      applyTarget(detail || {});
    };

    const handlePopState = () => {
      if (typeof window === "undefined") return;
      const parsed = parseMessageTargetUrl(
        `/messages${window.location.search || ""}`
      );
      applyTarget(parsed);
    };

    void adminService.hydrateFromSupabase().then(() => {
      void messagesService.hydrateFromSupabase(currentUser).then((next) => {
        selectTargetOrFallback(next);
      });
    });

    const syncLocal = () => {
      const next = messagesService.getConversations(currentUser, isDemoMode);
      selectTargetOrFallback(next);
    };

    const handleToast = (e: Event) => {
      const detail = (e as CustomEvent<string>).detail;
      if (detail) {
        setToast({
          open: true,
          tone: isMaintenanceLocked ? "danger" : "success",
          message: detail,
        });
      }
    };

    queueMicrotask(syncLocal);
    window.addEventListener(MESSAGES_UPDATED_EVENT, syncLocal);
    window.addEventListener("unicampus:profiles-updated", syncLocal);
    window.addEventListener("unicampus:messenger-toast", handleToast);
    window.addEventListener(OPEN_CHAT_PEER_EVENT, handleOpenPeerEvent);
    window.addEventListener("popstate", handlePopState);
    return () => {
      window.removeEventListener(MESSAGES_UPDATED_EVENT, syncLocal);
      window.removeEventListener("unicampus:profiles-updated", syncLocal);
      window.removeEventListener("unicampus:messenger-toast", handleToast);
      window.removeEventListener(OPEN_CHAT_PEER_EVENT, handleOpenPeerEvent);
      window.removeEventListener("popstate", handlePopState);
    };
  }, [currentUser, isDemoMode, isMaintenanceLocked, selectTargetOrFallback]);

  const activeConv = useMemo(() => {
    return (
      conversations.find((c) => c.id === activeConvId) || conversations[0] || null
    );
  }, [conversations, activeConvId]);

  useEffect(() => {
    messagesService.setActiveChatPeerId(activeConv?.id ?? null);
    return () => {
      messagesService.setActiveChatPeerId(null);
    };
  }, [activeConv?.id]);

  const handleSendMessage = useCallback(
    (
      textToSend?: string,
      isThumbsUp: boolean = false,
      imageAttachment?: string,
      isVoiceNote: boolean = false,
      voiceDuration?: string
    ) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;

      const text = isThumbsUp
        ? activeConv.quickEmoji || "👍"
        : isVoiceNote
        ? "Voice Message"
        : (textToSend || "").trim();

      if (!text && !imageAttachment && !isVoiceNote) return;

      let updated: Conversation[];
      try {
        updated = messagesService.sendMessage({
          currentUser,
          isDemoMode,
          peerId: activeConv.id,
          text,
          isThumbsUp,
          imageAttachment,
          isVoiceNote,
          voiceDuration,
          replyTo: replyingToMessage
            ? {
                id: replyingToMessage.id,
                text: replyingToMessage.text,
                sender:
                  replyingToMessage.sender === "me"
                    ? "You"
                    : activeConv.nickname || activeConv.name,
              }
            : undefined,
        });
      } catch (err) {
        setToast({
          open: true,
          tone: "danger",
          message: err instanceof Error ? err.message : maintenanceReason,
        });
        return;
      }

      playMessengerChime("pop");
      setConversations(updated);
      setReplyingToMessage(null);

      // Only simulate an instant auto-reply in Demo/Sandbox Mode
      if (isDemoMode) {
        setIsTyping(true);
        setTimeout(() => {
          setIsTyping(false);
          playMessengerChime("ding");

          const replyMsg: MessageItem = {
            id: `reply-${Date.now()}`,
            sender: "them",
            text: isThumbsUp
              ? "Received! Let me know if you need any further clarification."
              : isVoiceNote
              ? "I listened to your voice message regarding the query. The updated slides clarify the concept."
              : imageAttachment
              ? "The diagram looks clear and properly formatted. Proceed with your implementation."
              : isTeacher
              ? "Understood sir! I will attend the consultation on time."
              : `Thank you for reaching out. I have received your message: "${text.slice(
                  0,
                  36
                )}...". I will review it shortly.`,
            time: new Date().toLocaleTimeString([], {
              hour: "2-digit",
              minute: "2-digit",
            }),
            status: "seen",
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
    },
    [
      activeConv,
      currentUser,
      isDemoMode,
      isMaintenanceLocked,
      isTeacher,
      maintenanceReason,
      replyingToMessage,
    ]
  );

  const handleUploadVoice = useCallback(
    async (file: File, durationLabel: string) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      try {
        const uploaded = await messagesService.uploadChatAttachment(
          file,
          currentUser?.id || "demo-user",
          activeConv.id
        );
        const updated = messagesService.sendMessage({
          currentUser,
          isDemoMode,
          peerId: activeConv.id,
          text: `🎤 Voice message (${durationLabel})`,
          audioAttachment: uploaded.url,
          isVoiceNote: true,
          voiceDuration: durationLabel,
        });
        setConversations(updated);
      } catch (err) {
        setToast({
          open: true,
          tone: "danger",
          message:
            err instanceof Error
              ? err.message
              : "Failed to upload voice message.",
        });
      }
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleUploadFile = useCallback(
    async (file: File) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      if (file.size > 25 * 1024 * 1024) {
        setToast({
          open: true,
          tone: "danger",
          message: "File exceeds the 25 MB size limit.",
        });
        return;
      }
      try {
        const uploaded = await messagesService.uploadChatAttachment(
          file,
          currentUser?.id || "demo-user",
          activeConv.id
        );
        const updated = messagesService.sendMessage({
          currentUser,
          isDemoMode,
          peerId: activeConv.id,
          text: `📎 ${uploaded.fileName}`,
          imageAttachment: uploaded.isImage ? uploaded.url : undefined,
          fileAttachment: uploaded.isImage
            ? undefined
            : {
                url: uploaded.url,
                name: uploaded.fileName,
                ext: uploaded.ext,
              },
        });
        setConversations(updated);
        playMessengerChime("pop");
      } catch (err) {
        setToast({
          open: true,
          tone: "danger",
          message:
            err instanceof Error ? err.message : "Failed to upload attachment.",
        });
      }
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleToggleReaction = useCallback(
    (messageId: string, emoji: string) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      playMessengerChime("pop");

      const updated = messagesService.toggleReaction(
        currentUser,
        isDemoMode,
        activeConv.id,
        messageId,
        emoji
      );
      setConversations(updated);
      setActiveReactionMessageId(null);
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleTogglePinMessage = useCallback(
    (messageId: string) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      const { conversations: updated, isNowPinned } = messagesService.togglePinMessage(
        currentUser,
        isDemoMode,
        activeConv.id,
        messageId
      );
      setConversations(updated);
      setActiveReactionMessageId(null);
      setToast({
        open: true,
        tone: "success",
        message: isNowPinned ? "Message pinned to thread." : "Message unpinned.",
      });
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleCopyMessage = useCallback((msg: MessageItem) => {
    const textToCopy =
      msg.text?.trim() ||
      msg.fileAttachment?.name ||
      msg.imageAttachment ||
      "";
    if (!textToCopy) return;
    if (typeof navigator !== "undefined" && navigator.clipboard?.writeText) {
      void navigator.clipboard.writeText(textToCopy);
    }
    setActiveReactionMessageId(null);
    setToast({
      open: true,
      tone: "success",
      message: "Message copied to clipboard.",
    });
  }, []);

  const handleEditMessage = useCallback(
    (messageId: string, newText: string) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      const { conversations: updated, edited } = messagesService.editMessage(
        currentUser,
        isDemoMode,
        activeConv.id,
        messageId,
        newText
      );
      if (!edited) return;
      setConversations(updated);
      setToast({
        open: true,
        tone: "success",
        message: "Message edited.",
      });
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleDeleteMessage = useCallback(
    (messageId: string) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      const { conversations: updated, deleted } = messagesService.deleteMessage(
        currentUser,
        isDemoMode,
        activeConv.id,
        messageId
      );
      setActiveReactionMessageId(null);
      if (!deleted) return;
      setConversations(updated);
      setToast({
        open: true,
        tone: "success",
        message: "Message deleted.",
      });
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleChangeTheme = useCallback(
    (theme: MessengerTheme) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      setConversations(
        messagesService.setTheme(currentUser, isDemoMode, activeConv.id, theme)
      );
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleChangeQuickEmoji = useCallback(
    (emoji: string) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      setConversations(
        messagesService.updateConversationMeta(
          currentUser,
          isDemoMode,
          activeConv.id,
          (c) => ({ ...c, quickEmoji: emoji })
        )
      );
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleToggleMute = useCallback(
    (targetId?: string) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      const idToMute = targetId || activeConv?.id;
      if (!idToMute) return;
      setConversations(
        messagesService.updateConversationMeta(
          currentUser,
          isDemoMode,
          idToMute,
          (c) => ({ ...c, isMuted: !c.isMuted })
        )
      );
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleSaveNickname = useCallback(
    (name: string) => {
      if (isMaintenanceLocked) {
        setToast({ open: true, tone: "danger", message: maintenanceReason });
        return;
      }
      if (!activeConv) return;
      setConversations(
        messagesService.updateConversationMeta(
          currentUser,
          isDemoMode,
          activeConv.id,
          (c) => ({ ...c, nickname: name })
        )
      );
    },
    [activeConv, currentUser, isDemoMode, isMaintenanceLocked, maintenanceReason]
  );

  const handleSelectConversation = useCallback(
    (id: string) => {
      setActiveConvId(id);
      setIsMobileConversationOpen(true);
      setConversations(
        messagesService.markThreadAsRead(currentUser, isDemoMode, id)
      );
    },
    [currentUser, isDemoMode]
  );

  useEffect(() => {
    if (!activeConv || activeConv.unreadCount <= 0) return;
    const isThreadVisible =
      isMobileConversationOpen ||
      (typeof window !== "undefined" && window.innerWidth >= 768);
    if (!isThreadVisible) return;
    queueMicrotask(() => {
      setConversations(
        messagesService.markThreadAsRead(currentUser, isDemoMode, activeConv.id)
      );
    });
  }, [activeConv, currentUser, isDemoMode, isMobileConversationOpen]);

  // Resizers
  const handleLeftResizeStart = (e: React.MouseEvent) => {
    e.preventDefault();
    setIsDraggingLeft(true);
    const startX = e.clientX;
    const startWidth = leftPanelWidth;

    const onMouseMove = (moveEvent: MouseEvent) => {
      const delta = moveEvent.clientX - startX;
      const clamped = Math.min(Math.max(startWidth + delta, 260), 520);
      setLeftPanelWidth(clamped);
    };

    const onMouseUp = () => {
      setIsDraggingLeft(false);
      document.removeEventListener("mousemove", onMouseMove);
      document.removeEventListener("mouseup", onMouseUp);
      document.body.style.cursor = "";
      document.body.style.userSelect = "";
    };

    document.body.style.cursor = "col-resize";
    document.body.style.userSelect = "none";
    document.addEventListener("mousemove", onMouseMove);
    document.addEventListener("mouseup", onMouseUp);
  };

  const handleRightResizeStart = (e: React.MouseEvent) => {
    e.preventDefault();
    setIsDraggingRight(true);
    const startX = e.clientX;
    const startWidth = rightPanelWidth;

    const onMouseMove = (moveEvent: MouseEvent) => {
      const delta = startX - moveEvent.clientX;
      const clamped = Math.min(Math.max(startWidth + delta, 260), 480);
      setRightPanelWidth(clamped);
    };

    const onMouseUp = () => {
      setIsDraggingRight(false);
      document.removeEventListener("mousemove", onMouseMove);
      document.removeEventListener("mouseup", onMouseUp);
      document.body.style.cursor = "";
      document.body.style.userSelect = "";
    };

    document.body.style.cursor = "col-resize";
    document.body.style.userSelect = "none";
    document.addEventListener("mousemove", onMouseMove);
    document.addEventListener("mouseup", onMouseUp);
  };

  const filteredConversations = useMemo(() => {
    return conversations.filter((conv) => {
      const matchesSearch =
        conv.name.toLowerCase().includes(searchQuery.toLowerCase()) ||
        conv.role.toLowerCase().includes(searchQuery.toLowerCase()) ||
        conv.lastMessage.toLowerCase().includes(searchQuery.toLowerCase());
      const matchesCategory =
        activeCategory === "all" || conv.category === activeCategory;
      return matchesSearch && matchesCategory;
    });
  }, [conversations, searchQuery, activeCategory]);

  if (!activeConv) {
    return (
      <div className="h-full w-full flex items-center justify-center p-8 bg-surface">
        <div className="max-w-sm text-center space-y-3">
          <div className="w-12 h-12 rounded-2xl bg-brand-soft text-brand flex items-center justify-center mx-auto">
            <MessageSquare className="w-6 h-6" />
          </div>
          <h2 className="text-base font-semibold text-fg">Campus Messenger Ready</h2>
          <p className="text-xs text-fg-muted leading-relaxed">
            No campus contacts are available yet. Once faculty or students join your workspace, they will appear here for real-time direct messaging.
          </p>
        </div>
      </div>
    );
  }

  return (
    <div
      style={
        {
          "--left-panel-width": `${leftPanelWidth}px`,
          "--right-panel-width": `${rightPanelWidth}px`,
        } as React.CSSProperties
      }
      className="h-full w-full flex min-h-0 overflow-hidden bg-surface font-sans antialiased select-text"
    >
      {/* COLUMN 1: CHATS DIRECTORY (Messenger Sidebar) */}
      <ConversationList
        conversations={conversations}
        filteredConversations={filteredConversations}
        activeConvId={activeConv.id}
        activeCategory={activeCategory}
        searchQuery={searchQuery}
        isTyping={isTyping}
        isMobileConversationOpen={isMobileConversationOpen}
        onSearchChange={setSearchQuery}
        onCategoryChange={setActiveCategory}
        onSelectConversation={handleSelectConversation}
        onToggleMute={handleToggleMute}
        onOpenNewChatModal={() => setIsNewChatModalOpen(true)}
      />

      {/* Resizer Handle: Column 1 <-> Column 2 (Desktop) */}
      <div
        role="separator"
        tabIndex={0}
        aria-orientation="vertical"
        aria-valuenow={leftPanelWidth}
        aria-valuemin={260}
        aria-valuemax={520}
        aria-label="Resize conversation directory"
        onMouseDown={handleLeftResizeStart}
        onDoubleClick={() => setLeftPanelWidth(350)}
        onKeyDown={(e) => {
          if (e.key === "ArrowLeft") {
            e.preventDefault();
            setLeftPanelWidth((prev) => Math.max(prev - 10, 260));
          } else if (e.key === "ArrowRight") {
            e.preventDefault();
            setLeftPanelWidth((prev) => Math.min(prev + 10, 520));
          }
        }}
        title="Drag to resize panel (Double-click to reset)"
        className={`hidden md:flex w-2 -mx-1 shrink-0 cursor-col-resize group relative items-center justify-center transition-colors select-none z-20 outline-none focus-visible:ring-2 focus-visible:ring-brand focus-visible:bg-brand/20 ${
          isDraggingLeft ? "bg-brand/30" : "hover:bg-brand/20"
        }`}
      >
        <div
          className={`w-0.5 h-8 rounded-full transition-colors ${
            isDraggingLeft ? "bg-brand" : "bg-line group-hover:bg-brand"
          }`}
        />
      </div>

      {/* COLUMN 2: MESSENGER CHAT STREAM (Center Window) */}
      <main
        className={`flex-1 flex flex-col min-w-0 bg-surface ${
          !isMobileConversationOpen ? "hidden md:flex" : "flex"
        }`}
      >
        <ChatHeader
          activeConv={activeConv}
          isDetailsOpen={isDetailsOpen}
          isSearchInChatOpen={isSearchInChatOpen}
          inChatSearchTerm={inChatSearchTerm}
          callsEnabled={!isMaintenanceLocked}
          onBackMobile={() => setIsMobileConversationOpen(false)}
          onToggleSearchInChat={() => setIsSearchInChatOpen(!isSearchInChatOpen)}
          onSearchTermChange={setInChatSearchTerm}
          onStartCall={(type) => {
            if (isDemoMode || !currentUser?.id) {
              setToast({
                open: true,
                tone: "danger",
                message: "Sign in to Live Mode to place real audio calls or share your screen.",
              });
              return;
            }
            void callSignalingService.startCall({
              peerId: activeConv.id,
              peerName: activeConv.nickname || activeConv.name,
              threadId: buildCanonicalThreadId(currentUser.id, activeConv.id),
              withScreenShare: type === "screen",
            });
          }}
          onToggleDetails={() => setIsDetailsOpen(!isDetailsOpen)}
        />

        <MessageStream
          activeConv={activeConv}
          inChatSearchTerm={inChatSearchTerm}
          isTyping={isTyping}
          activeReactionMessageId={activeReactionMessageId}
          playingVoiceId={playingVoiceId}
          onHoverReaction={setActiveReactionMessageId}
          onToggleReaction={handleToggleReaction}
          onReplyTo={setReplyingToMessage}
          onTogglePin={handleTogglePinMessage}
          onCopyMessage={handleCopyMessage}
          onEditMessage={handleEditMessage}
          onDeleteMessage={handleDeleteMessage}
          onStartCallBack={() => {
            if (!activeConv || !currentUser?.id) return;
            const threadId = [currentUser.id, activeConv.id].sort().join("__");
            void callSignalingService.startCall({
              threadId,
              peerId: activeConv.id,
              peerName: activeConv.nickname || activeConv.name,
              withScreenShare: false,
            });
          }}
          onPlayVoice={setPlayingVoiceId}
          onOpenLightbox={setLightboxImage}
        />

        <MessageComposer
          activeConv={activeConv}
          replyingToMessage={replyingToMessage}
          disabled={isMaintenanceLocked}
          disabledReason={maintenanceReason}
          onClearReply={() => setReplyingToMessage(null)}
          onUploadFile={handleUploadFile}
          onUploadVoice={handleUploadVoice}
          onSendMessage={handleSendMessage}
        />
      </main>

      {/* COLUMN 3: MESSENGER CHAT DETAILS / PROFILE SIDEBAR */}
      <ThreadInfoDrawer
        activeConv={activeConv}
        isDetailsOpen={isDetailsOpen}
        rightPanelWidth={rightPanelWidth}
        isDraggingRight={isDraggingRight}
        onClose={() => setIsDetailsOpen(false)}
        onRightResizeStart={handleRightResizeStart}
        onResetRightWidth={() => setRightPanelWidth(320)}
        onStepRightWidth={(delta) =>
          setRightPanelWidth((prev) =>
            Math.min(Math.max(prev + delta, 260), 480)
          )
        }
        onToggleMute={() => handleToggleMute()}
        onOpenSearch={() => setIsSearchInChatOpen(true)}
        onChangeTheme={handleChangeTheme}
        onChangeQuickEmoji={handleChangeQuickEmoji}
        onSaveNickname={handleSaveNickname}
        onOpenLightbox={setLightboxImage}
      />

      {/* MODALS */}
      <LightboxModal
        imageUrl={lightboxImage}
        onClose={() => setLightboxImage(null)}
      />

      <NewChatModal
        isOpen={isNewChatModalOpen}
        conversations={conversations}
        onClose={() => setIsNewChatModalOpen(false)}
        onSelect={handleSelectConversation}
      />

      <Toast
        open={toast.open}
        tone={toast.tone || "success"}
        message={toast.message}
        durationMs={2800}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />
    </div>
  );
}
