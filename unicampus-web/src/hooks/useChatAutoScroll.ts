"use client";

import { useCallback, useEffect, useRef } from "react";

const NEAR_BOTTOM_THRESHOLD_PX = 120;

export interface ChatScrollSnapshot {
  conversationId: string | null | undefined;
  messageCount: number;
  lastMessageId: string | null;
  lastMessageSender?: string;
  isTyping: boolean;
  isActive: boolean;
}

export type ChatScrollMode = "instant" | "smooth" | null;

/**
 * Pure decision helper for chat auto-scrolling:
 * - Scrolls immediately on conversation switch or drawer open.
 * - Scrolls smoothly when the current user sends a message.
 * - Scrolls smoothly on incoming messages / typing indicator ONLY when already near the bottom.
 * - Never scrolls on reference-only re-renders (e.g. profile sync, reactions, read receipts).
 */
export function resolveChatAutoScroll(
  prev: ChatScrollSnapshot,
  next: ChatScrollSnapshot,
  isNearBottom: boolean
): ChatScrollMode {
  if (!next.isActive) return null;

  if (next.conversationId !== prev.conversationId || !prev.isActive) {
    return "instant";
  }

  const hasNewMessage =
    next.messageCount > prev.messageCount ||
    (next.lastMessageId !== null &&
      next.lastMessageId !== prev.lastMessageId &&
      next.messageCount >= prev.messageCount);

  if (hasNewMessage) {
    if (next.lastMessageSender === "me") return "smooth";
    return isNearBottom ? "smooth" : null;
  }

  if (next.isTyping && !prev.isTyping) {
    return isNearBottom ? "smooth" : null;
  }

  return null;
}

interface UseChatAutoScrollOptions {
  conversationId: string | null | undefined;
  messages: readonly { id: string; sender?: string }[];
  isTyping?: boolean;
  isActive?: boolean;
}

/**
 * Manages scroll-to-bottom behavior for a chat message list without hijacking
 * the user's scroll position when they scroll up to read older messages.
 */
export function useChatAutoScroll({
  conversationId,
  messages,
  isTyping = false,
  isActive = true,
}: UseChatAutoScrollOptions) {
  const scrollContainerRef = useRef<HTMLDivElement>(null);
  const messagesEndRef = useRef<HTMLDivElement>(null);
  const isNearBottomRef = useRef<boolean>(true);
  const prevSnapshotRef = useRef<ChatScrollSnapshot>({
    conversationId: undefined,
    messageCount: 0,
    lastMessageId: null,
    lastMessageSender: undefined,
    isTyping: false,
    isActive: false,
  });

  const handleScroll = useCallback(() => {
    const el = scrollContainerRef.current;
    if (!el) return;
    const distanceFromBottom = el.scrollHeight - el.scrollTop - el.clientHeight;
    isNearBottomRef.current = distanceFromBottom <= NEAR_BOTTOM_THRESHOLD_PX;
  }, []);

  const lastMessage =
    messages.length > 0 ? messages[messages.length - 1] : undefined;
  const messageCount = messages.length;
  const lastMessageId = lastMessage?.id ?? null;
  const lastMessageSender = lastMessage?.sender;

  useEffect(() => {
    const nextSnapshot: ChatScrollSnapshot = {
      conversationId,
      messageCount,
      lastMessageId,
      lastMessageSender,
      isTyping,
      isActive,
    };

    const mode = resolveChatAutoScroll(
      prevSnapshotRef.current,
      nextSnapshot,
      isNearBottomRef.current
    );

    prevSnapshotRef.current = nextSnapshot;

    if (!mode) return;

    if (mode === "instant" || lastMessageSender === "me") {
      isNearBottomRef.current = true;
    }

    const container = scrollContainerRef.current;
    if (container) {
      if (mode === "instant") {
        container.scrollTop = container.scrollHeight;
      } else if (typeof container.scrollTo === "function") {
        container.scrollTo({ top: container.scrollHeight, behavior: "smooth" });
      } else {
        container.scrollTop = container.scrollHeight;
      }
      return;
    }

    messagesEndRef.current?.scrollIntoView({
      behavior: mode === "instant" ? "auto" : "smooth",
    });
  }, [
    conversationId,
    messageCount,
    lastMessageId,
    lastMessageSender,
    isTyping,
    isActive,
  ]);

  return {
    scrollContainerRef,
    messagesEndRef,
    handleScroll,
  };
}
