import { describe, expect, it } from "vitest";
import {
  resolveChatAutoScroll,
  type ChatScrollSnapshot,
} from "../hooks/useChatAutoScroll";

const baseSnapshot: ChatScrollSnapshot = {
  conversationId: "conv-1",
  messageCount: 12,
  lastMessageId: "msg-12",
  lastMessageSender: "them",
  isTyping: false,
  isActive: true,
};

describe("resolveChatAutoScroll", () => {
  it("scrolls instantly when opening a conversation or switching threads", () => {
    expect(
      resolveChatAutoScroll(
        { ...baseSnapshot, isActive: false },
        baseSnapshot,
        false
      )
    ).toBe("instant");

    expect(
      resolveChatAutoScroll(
        baseSnapshot,
        { ...baseSnapshot, conversationId: "conv-2", lastMessageId: "msg-20" },
        false
      )
    ).toBe("instant");
  });

  it("does not scroll when scrolled up and a background/profile sync re-renders the same messages", () => {
    expect(
      resolveChatAutoScroll(baseSnapshot, { ...baseSnapshot }, false)
    ).toBeNull();
  });

  it("does not scroll when scrolled up and an incoming message arrives from the peer", () => {
    expect(
      resolveChatAutoScroll(
        baseSnapshot,
        {
          ...baseSnapshot,
          messageCount: 13,
          lastMessageId: "msg-13",
          lastMessageSender: "them",
        },
        false
      )
    ).toBeNull();
  });

  it("scrolls smoothly on incoming message when user is near the bottom", () => {
    expect(
      resolveChatAutoScroll(
        baseSnapshot,
        {
          ...baseSnapshot,
          messageCount: 13,
          lastMessageId: "msg-13",
          lastMessageSender: "them",
        },
        true
      )
    ).toBe("smooth");
  });

  it("always scrolls smoothly when the current user sends a message, even if scrolled up", () => {
    expect(
      resolveChatAutoScroll(
        baseSnapshot,
        {
          ...baseSnapshot,
          messageCount: 13,
          lastMessageId: "msg-13",
          lastMessageSender: "me",
        },
        false
      )
    ).toBe("smooth");
  });

  it("only scrolls for typing indicator when near the bottom", () => {
    expect(
      resolveChatAutoScroll(
        baseSnapshot,
        { ...baseSnapshot, isTyping: true },
        false
      )
    ).toBeNull();

    expect(
      resolveChatAutoScroll(
        baseSnapshot,
        { ...baseSnapshot, isTyping: true },
        true
      )
    ).toBe("smooth");
  });

  it("does nothing when inactive", () => {
    expect(
      resolveChatAutoScroll(
        baseSnapshot,
        { ...baseSnapshot, isActive: false, messageCount: 13 },
        true
      )
    ).toBeNull();
  });
});
