import { describe, expect, it } from "vitest";
import { buildIceServers } from "@/lib/services/callSignalingService";
import {
  computePresenceWithGrace,
  parseMessageTargetUrl,
  shouldSuppressMessageNotification,
} from "@/lib/services/messagesService";

describe("Call ICE server sanitization", () => {
  it("excludes TURN entries when username or credential is missing", () => {
    const servers = buildIceServers({
      turnUrls: [
        "turn:global.relay.metered.ca:80",
        "turns:global.relay.metered.ca:443?transport=tcp",
      ],
      username: "",
      credential: "",
    });
    expect(servers).toHaveLength(1);
    expect(servers[0].urls).toContain("stun:stun.relay.metered.ca:80");
  });

  it("includes TURN entry only when valid URL, username, and credential exist", () => {
    const servers = buildIceServers({
      turnUrls: [
        "turn:global.relay.metered.ca:80",
        "https://ignored.example.com",
      ],
      username: "relay-user",
      credential: "relay-secret",
    });
    expect(servers).toHaveLength(2);
    expect(servers[1]).toEqual({
      urls: ["turn:global.relay.metered.ca:80"],
      username: "relay-user",
      credential: "relay-secret",
    });
  });
});

describe("Message notification deep-link & open-chat suppression", () => {
  it("parses peer and thread query parameters from /messages URLs", () => {
    expect(
      parseMessageTargetUrl("/messages?peer=user-123&thread=user-123%3A%3Ame")
    ).toEqual({
      peerId: "user-123",
      threadId: "user-123::me",
    });
    expect(parseMessageTargetUrl("/notices")).toEqual({
      peerId: null,
      threadId: null,
    });
  });

  it("suppresses toast only when visibly viewing the exact peer chat on /messages", () => {
    expect(
      shouldSuppressMessageNotification({
        pathname: "/messages",
        visibilityState: "visible",
        activeChatPeerId: "siddique-id",
        targetPeerId: "siddique-id",
      })
    ).toBe(true);

    expect(
      shouldSuppressMessageNotification({
        pathname: "/messages",
        visibilityState: "visible",
        activeChatPeerId: "faiza-id",
        targetPeerId: "siddique-id",
      })
    ).toBe(false);

    expect(
      shouldSuppressMessageNotification({
        pathname: "/dashboard",
        visibilityState: "visible",
        activeChatPeerId: "siddique-id",
        targetPeerId: "siddique-id",
      })
    ).toBe(false);

    expect(
      shouldSuppressMessageNotification({
        pathname: "/messages",
        visibilityState: "hidden",
        activeChatPeerId: "siddique-id",
        targetPeerId: "siddique-id",
      })
    ).toBe(false);
  });
});

describe("Presence grace window smoothing", () => {
  it("keeps transiently dropped peers online within 5s grace and expires them afterward", () => {
    const lastSeen = new Map<string, number>([["peer-a", 10_000]]);

    const withinGrace = computePresenceWithGrace({
      rawOnlineIds: new Set<string>(),
      previousOnlineIds: new Set<string>(["peer-a"]),
      lastSeenOnlineAt: lastSeen,
      now: 13_000,
      graceMs: 5_000,
    });
    expect(withinGrace.mergedOnlineIds.has("peer-a")).toBe(true);
    expect(withinGrace.earliestExpiryMs).toBe(2_000);

    const afterGrace = computePresenceWithGrace({
      rawOnlineIds: new Set<string>(),
      previousOnlineIds: new Set<string>(["peer-a"]),
      lastSeenOnlineAt: lastSeen,
      now: 16_000,
      graceMs: 5_000,
    });
    expect(afterGrace.mergedOnlineIds.has("peer-a")).toBe(false);
    expect(afterGrace.earliestExpiryMs).toBeNull();
  });

  it("keeps active call peers online regardless of transient presence drops", () => {
    const lastSeen = new Map<string, number>();
    const res = computePresenceWithGrace({
      rawOnlineIds: new Set<string>(),
      previousOnlineIds: new Set<string>(),
      lastSeenOnlineAt: lastSeen,
      now: 20_000,
      graceMs: 5_000,
      protectedPeerIds: new Set<string>(["call-peer"]),
    });
    expect(res.mergedOnlineIds.has("call-peer")).toBe(true);
  });
});
