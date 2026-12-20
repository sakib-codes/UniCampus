import {
  formatCallLogPreview,
  parseCallLog,
} from "@/components/messages/callLogFormat";
import {
  INITIAL_STUDENT_CONVERSATIONS,
  INITIAL_TEACHER_CONVERSATIONS,
  type Conversation,
  type FileAttachment,
  type MessageItem,
  type MessageReaction,
  type MessengerTheme,
} from "@/components/messages/types";
import {
  getMaintenanceLockdownReason,
  isMaintenanceLockdownActive,
} from "@/lib/adminSettings";
import {
  isPresenceActiveOnline,
  normalizePresenceStatus,
  PRESENCE_STATUS_CHANGED_EVENT,
  readCachedPresenceStatus,
  resolveEffectivePresenceStatus,
  type PresenceStatus,
} from "@/lib/presenceStatus";
import { adminService } from "@/lib/services/adminService";
import { callSignalingService } from "@/lib/services/callSignalingService";
import { getSupabaseClient } from "@/lib/supabase/client";
import {
  generateClientUuid,
  isUuid,
  normalizeReactionsMap,
  supabaseSyncBridge,
} from "@/lib/supabase/syncBridge";
import type { Profile } from "@/types/admin";

export function dbReactionsToUi(
  raw: unknown,
  currentUserId: string
): MessageReaction[] | undefined {
  const normalized = normalizeReactionsMap(raw);
  const entries = Object.entries(normalized)
    .map(([emoji, userIds]): MessageReaction => ({
      emoji,
      count: userIds.length,
      reactedByMe: Boolean(currentUserId && userIds.includes(currentUserId)),
    }))
    .filter((r) => r.count > 0);
  return entries.length > 0 ? entries : undefined;
}

export function toggleReactionInDbMap(
  currentMap: Record<string, string[]> | null | undefined,
  emoji: string,
  userId: string
): Record<string, string[]> {
  const next = normalizeReactionsMap(currentMap);
  if (!emoji || !userId) return next;
  const existing = next[emoji] ?? [];
  if (existing.includes(userId)) {
    const filtered = existing.filter((id) => id !== userId);
    if (filtered.length > 0) {
      next[emoji] = filtered;
    } else {
      delete next[emoji];
    }
  } else {
    next[emoji] = [...existing, userId];
  }
  return next;
}

export const MESSAGES_UPDATED_EVENT = "unicampus:messages-updated";
export const OPEN_CHAT_PEER_EVENT = "unicampus:open-chat-peer";
export const REMOTE_PRESENCE_GRACE_MS = 5_000;

export function parseMessageTargetUrl(href: string | null | undefined): {
  peerId: string | null;
  threadId: string | null;
} {
  if (!href) return { peerId: null, threadId: null };
  const trimmed = href.trim();
  if (!trimmed.startsWith("/messages")) {
    return { peerId: null, threadId: null };
  }
  const qIdx = trimmed.indexOf("?");
  if (qIdx === -1) return { peerId: null, threadId: null };
  const params = new URLSearchParams(trimmed.slice(qIdx + 1));
  const peer = params.get("peer")?.trim() || null;
  const thread = params.get("thread")?.trim() || null;
  return { peerId: peer, threadId: thread };
}

export function shouldSuppressMessageNotification(params: {
  pathname: string;
  visibilityState: string;
  activeChatPeerId: string | null;
  targetPeerId: string | null;
}): boolean {
  if (params.pathname !== "/messages") return false;
  if (params.visibilityState !== "visible") return false;
  if (!params.activeChatPeerId || !params.targetPeerId) return false;
  return params.activeChatPeerId === params.targetPeerId;
}

export function computePresenceWithGrace(params: {
  rawOnlineIds: Set<string>;
  previousOnlineIds: Set<string>;
  lastSeenOnlineAt: Map<string, number>;
  now: number;
  graceMs?: number;
  protectedPeerIds?: Set<string>;
}): { mergedOnlineIds: Set<string>; earliestExpiryMs: number | null } {
  const graceMs = params.graceMs ?? REMOTE_PRESENCE_GRACE_MS;
  const merged = new Set<string>(params.rawOnlineIds);
  for (const id of params.rawOnlineIds) {
    params.lastSeenOnlineAt.set(id, params.now);
  }
  if (params.protectedPeerIds) {
    for (const id of params.protectedPeerIds) {
      if (id) {
        merged.add(id);
        params.lastSeenOnlineAt.set(id, params.now);
      }
    }
  }

  let earliestExpiryMs: number | null = null;
  for (const prevId of params.previousOnlineIds) {
    if (merged.has(prevId)) continue;
    const lastSeen = params.lastSeenOnlineAt.get(prevId);
    if (lastSeen == null) continue;
    const elapsed = params.now - lastSeen;
    if (elapsed < graceMs) {
      merged.add(prevId);
      const remaining = graceMs - elapsed;
      if (earliestExpiryMs == null || remaining < earliestExpiryMs) {
        earliestExpiryMs = remaining;
      }
    } else {
      params.lastSeenOnlineAt.delete(prevId);
    }
  }

  return { mergedOnlineIds: merged, earliestExpiryMs };
}

function storageKeyFor(userKey: string): string {
  return `unicampus:messenger-v2:${userKey}`;
}

export function buildCanonicalThreadId(userA: string, userB: string): string {
  return [userA, userB].sort().join("::");
}

const IMAGE_EXTENSIONS = new Set(["jpg", "jpeg", "png", "webp", "gif"]);
const AUDIO_EXTENSIONS = new Set(["m4a", "mp3", "webm", "ogg", "wav", "aac"]);

function extractVoiceDuration(body?: string): string | undefined {
  if (!body) return undefined;
  const match = body.match(/\((\d+:\d{2})\)/);
  return match?.[1];
}

export function classifyAttachmentUrl(
  url?: string | null,
  body?: string
): {
  imageAttachment?: string;
  fileAttachment?: FileAttachment;
  audioAttachment?: string;
  isVoiceNote?: boolean;
  voiceDuration?: string;
} {
  if (!url) return {};
  const cleanUrl = url.split("?")[0];
  const rawSegment = cleanUrl.split("/").pop() || "attachment";
  let decodedName = rawSegment;
  try {
    decodedName = decodeURIComponent(rawSegment);
  } catch {
    // keep rawSegment
  }
  // Strip leading timestamp prefix (`1732900000000_filename.pdf` -> `filename.pdf`)
  const strippedName = decodedName.replace(/^\d{10,}_/, "");
  const bodyName = body?.startsWith("📎 ") ? body.slice(2).trim() : "";
  const displayName = bodyName || strippedName || "Attachment";
  const extMatch = displayName.match(/\.([a-zA-Z0-9]{1,8})$/);
  const ext = extMatch ? extMatch[1].toLowerCase() : undefined;

  if (ext && IMAGE_EXTENSIONS.has(ext)) {
    return { imageAttachment: url };
  }
  if ((ext && AUDIO_EXTENSIONS.has(ext)) || (body?.startsWith("🎤") && url)) {
    return {
      isVoiceNote: true,
      audioAttachment: url,
      voiceDuration: extractVoiceDuration(body) || "0:00",
    };
  }
  return {
    fileAttachment: {
      url,
      name: displayName,
      ext: ext?.toUpperCase(),
    },
  };
}

function formatMessageTime(iso: string): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return iso;
  return d.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
}

function profileToCategory(p: Profile): "faculty" | "peers" | "office" {
  if (p.role === "teacher") return "faculty";
  if (p.role === "admin") return "office";
  return "peers";
}

function profileToRoleLabel(p: Profile): string {
  if (p.role === "teacher") {
    const des = p.teacher_qualifications?.designation || "Faculty";
    return `${des} • ${p.department_name || "Academic Dept"}`;
  }
  if (p.role === "admin") {
    return p.admin_role === "super_admin"
      ? "Central Administration • Super Admin"
      : `Department Admin • ${p.department_name || "Administration"}`;
  }
  return `Student (${p.student_id || "ID Pending"}) • ${p.semester_name || p.department_name || "Campus"}`;
}

class MessagesService {
  private realtimeUserId: string | null = null;
  private dmChannel: ReturnType<
    NonNullable<ReturnType<typeof getSupabaseClient>>["channel"]
  > | null = null;
  private presenceChannel: ReturnType<
    NonNullable<ReturnType<typeof getSupabaseClient>>["channel"]
  > | null = null;
  private presenceListenerAttached = false;
  private visibilityListenerAttached = false;
  private activeChatPeerId: string | null = null;
  private onlineUserIds = new Set<string>();
  private lastSeenOnlineAt = new Map<string, number>();
  private remotePresenceGraceTimer: ReturnType<typeof setTimeout> | null = null;
  private messageReactionMaps = new Map<string, Record<string, string[]>>();
  private pendingPinByPeer = new Map<
    string,
    { pinnedMessageId: string | undefined; expiresAt: number }
  >();
  private pendingDeletedIds = new Map<string, number>();
  private pendingSentIds = new Map<string, number>();

  setActiveChatPeerId(peerId: string | null): void {
    this.activeChatPeerId = peerId && peerId.trim() ? peerId.trim() : null;
  }

  getActiveChatPeerId(): string | null {
    return this.activeChatPeerId;
  }

  async disconnect(): Promise<void> {
    if (this.remotePresenceGraceTimer) {
      clearTimeout(this.remotePresenceGraceTimer);
      this.remotePresenceGraceTimer = null;
    }
    const client = getSupabaseClient();
    const presenceCh = this.presenceChannel;
    const dmCh = this.dmChannel;
    this.presenceChannel = null;
    this.dmChannel = null;
    this.realtimeUserId = null;
    this.activeChatPeerId = null;
    this.onlineUserIds = new Set();
    this.lastSeenOnlineAt.clear();
    this.pendingPinByPeer.clear();

    if (client) {
      if (presenceCh) {
        try {
          await presenceCh.untrack();
        } catch {
          // ignore offline untrack errors
        }
        try {
          await client.removeChannel(presenceCh);
        } catch {
          // ignore
        }
      }
      if (dmCh) {
        try {
          await client.removeChannel(dmCh);
        } catch {
          // ignore
        }
      }
    }

    if (typeof window !== "undefined") {
      window.dispatchEvent(new Event(MESSAGES_UPDATED_EVENT));
    }
  }

  private readLocal(userKey: string): Conversation[] | null {
    if (typeof window === "undefined") return null;
    try {
      const raw = localStorage.getItem(storageKeyFor(userKey));
      if (!raw) return null;
      const parsed = JSON.parse(raw);
      return Array.isArray(parsed) ? (parsed as Conversation[]) : null;
    } catch {
      return null;
    }
  }

  private writeLocal(userKey: string, conversations: Conversation[]): void {
    if (typeof window === "undefined") return;
    try {
      localStorage.setItem(storageKeyFor(userKey), JSON.stringify(conversations));
      window.dispatchEvent(new Event(MESSAGES_UPDATED_EVENT));
    } catch {
      // ignore storage quota errors
    }
  }

  getConversations(currentUser: Profile | null, isDemoMode: boolean): Conversation[] {
    const isTeacher = currentUser?.role === "teacher";
    const userKey = currentUser?.id || (isTeacher ? "demo-teacher" : "demo-student");
    const cached = this.readLocal(userKey);

    if (isDemoMode || !supabaseSyncBridge.isLive() || !currentUser?.id) {
      if (cached && cached.length > 0) return cached;
      return isTeacher ? INITIAL_TEACHER_CONVERSATIONS : INITIAL_STUDENT_CONVERSATIONS;
    }

    // Live Mode: merge real Supabase profiles with cached message history,
    // excluding automated E2E test accounts and deduplicating by ID.
    const seenProfileIds = new Set<string>();
    const profiles = adminService
      .getProfiles()
      .filter((p) => {
        if (!p.id || p.id === currentUser.id || p.account_status === "rejected") {
          return false;
        }
        if (seenProfileIds.has(p.id)) return false;
        const nameLower = (p.full_name || "").trim().toLowerCase();
        const emailLower = (p.email || "").trim().toLowerCase();
        if (nameLower.startsWith("e2e ") || emailLower.includes("e2e")) {
          return false;
        }
        seenProfileIds.add(p.id);
        return true;
      });

    const cachedById = new Map((cached || []).map((c) => [c.id, c]));
    const liveConvs: Conversation[] = profiles.map((p) => {
      const existing = cachedById.get(p.id);
      const realtimeOnline = this.onlineUserIds.has(p.id);
      const effectivePresence = resolveEffectivePresenceStatus(
        p.availability_status,
        p.role,
        realtimeOnline
      );
      const isOnline = isPresenceActiveOnline(
        p.availability_status,
        p.role,
        realtimeOnline
      );
      if (existing) {
        return {
          ...existing,
          name: p.full_name || existing.name,
          role: profileToRoleLabel(p),
          category: profileToCategory(p),
          isOnline,
          presenceStatus: effectivePresence,
          email: p.email || existing.email,
        };
      }
      return {
        id: p.id,
        name: p.full_name || p.email || "Campus User",
        role: profileToRoleLabel(p),
        category: profileToCategory(p),
        avatar: "",
        isOnline,
        presenceStatus: effectivePresence,
        lastActive: p.role === "teacher" ? "Faculty Portal" : "Campus Member",
        unreadCount: 0,
        lastMessage: "Start a direct conversation...",
        lastTime: "",
        email: p.email,
        themeColor: "classic",
        quickEmoji: "👍",
        isMuted: false,
        messages: [],
        sharedFiles: [],
        sharedPhotos: [],
      };
    });

    // Preserve hydrated/cached threads even if a peer is not currently in adminService.getProfiles()
    const seenIds = new Set(liveConvs.map((c) => c.id));
    for (const existing of cached || []) {
      if (!existing?.id || existing.id === currentUser.id || seenIds.has(existing.id)) {
        continue;
      }
      const existingName = (existing.name || "").trim().toLowerCase();
      const existingEmail = (existing.email || "").trim().toLowerCase();
      if (existingName.startsWith("e2e ") || existingEmail.includes("e2e")) {
        continue;
      }
      seenIds.add(existing.id);
      const realtimeOnline = this.onlineUserIds.has(existing.id);
      const fallbackRole =
        existing.category === "faculty"
          ? "teacher"
          : existing.category === "office"
          ? "admin"
          : "student";
      const nextPresenceStatus = realtimeOnline
        ? existing.presenceStatus && existing.presenceStatus !== "Offline"
          ? existing.presenceStatus
          : resolveEffectivePresenceStatus("Active", fallbackRole, true)
        : "Offline";
      liveConvs.push({
        ...existing,
        name: existing.name || "Campus Member",
        role: existing.role || "UniCampus Member",
        category: existing.category || "peers",
        avatar: existing.avatar ?? "",
        isOnline: realtimeOnline && nextPresenceStatus !== "Offline",
        presenceStatus: nextPresenceStatus,
        lastActive: existing.lastActive || "Campus Member",
        unreadCount: existing.unreadCount ?? 0,
        lastMessage: existing.lastMessage || "",
        lastTime: existing.lastTime || "",
        themeColor: existing.themeColor || "classic",
        quickEmoji: existing.quickEmoji || "👍",
        isMuted: Boolean(existing.isMuted),
        messages: Array.isArray(existing.messages) ? existing.messages : [],
        sharedFiles: Array.isArray(existing.sharedFiles) ? existing.sharedFiles : [],
        sharedPhotos: Array.isArray(existing.sharedPhotos) ? existing.sharedPhotos : [],
      });
    }

    // Sort threads with messages first
    return liveConvs.sort((a, b) => {
      if (a.messages.length > 0 && b.messages.length === 0) return -1;
      if (b.messages.length > 0 && a.messages.length === 0) return 1;
      return a.name.localeCompare(b.name);
    });
  }

  async hydrateFromSupabase(currentUser: Profile | null): Promise<Conversation[]> {
    if (!currentUser?.id || !supabaseSyncBridge.isLive()) {
      return this.getConversations(currentUser, !supabaseSyncBridge.isLive());
    }

    this.ensureRealtime(currentUser);
    const remoteRows = await supabaseSyncBridge.fetchDirectMessages(currentUser.id);
    const now = Date.now();
    for (const [id, expiresAt] of this.pendingDeletedIds.entries()) {
      if (now >= expiresAt) this.pendingDeletedIds.delete(id);
    }
    for (const [id, expiresAt] of this.pendingSentIds.entries()) {
      if (now >= expiresAt) this.pendingSentIds.delete(id);
    }

    const remoteIds = new Set(
      remoteRows
        .filter((r) => !this.pendingDeletedIds.has(r.id))
        .map((r) => r.id)
    );

    const base = this.getConversations(currentUser, false);
    const byId = new Map<string, Conversation>(
      base.map((c) => [
        c.id,
        {
          ...c,
          unreadCount: 0,
          pinnedMessageId: undefined,
          messages: c.messages.filter(
            (m) =>
              !this.pendingDeletedIds.has(m.id) &&
              (!isUuid(m.id) ||
                remoteIds.has(m.id) ||
                this.pendingSentIds.has(m.id))
          ),
        },
      ])
    );

    for (const row of remoteRows) {
      if (this.pendingDeletedIds.has(row.id)) continue;
      const isMe = row.senderId === currentUser.id;
      const peerId = isMe ? row.recipientId : row.senderId;
      const peerName = isMe ? row.recipientName : row.senderName;
      if (!peerId) continue;

      this.messageReactionMaps.set(row.id, row.reactions);
      const uiReactions = dbReactionsToUi(row.reactions, currentUser.id);

      let conv = byId.get(peerId);
      if (!conv) {
        const realtimeOnline = this.onlineUserIds.has(peerId);
        conv = {
          id: peerId,
          name: peerName || "Campus Member",
          role: "UniCampus Member",
          category: "peers",
          avatar: "",
          isOnline: realtimeOnline,
          presenceStatus: realtimeOnline ? "Active" : "Offline",
          lastActive: realtimeOnline ? "Active" : "Offline",
          unreadCount: 0,
          lastMessage: row.body,
          lastTime: formatMessageTime(row.createdAt),
          themeColor: "classic",
          quickEmoji: "👍",
          messages: [],
        };
        byId.set(peerId, conv);
      }

      const nextStatus: MessageItem["status"] = isMe
        ? row.isRead
          ? "seen"
          : "delivered"
        : "seen";

      const parsedAttachment = classifyAttachmentUrl(row.attachmentUrl, row.body);
      const existingIdx = conv.messages.findIndex((m) => m.id === row.id);
      if (existingIdx >= 0) {
        conv.messages[existingIdx] = {
          ...conv.messages[existingIdx],
          text: row.body,
          status: nextStatus,
          reactions: uiReactions,
          createdAt: row.createdAt,
          editedAt: row.editedAt ?? conv.messages[existingIdx].editedAt,
          imageAttachment:
            parsedAttachment.imageAttachment ||
            conv.messages[existingIdx].imageAttachment,
          fileAttachment:
            parsedAttachment.fileAttachment ||
            conv.messages[existingIdx].fileAttachment,
          audioAttachment:
            parsedAttachment.audioAttachment ||
            conv.messages[existingIdx].audioAttachment,
          isVoiceNote:
            parsedAttachment.isVoiceNote ||
            conv.messages[existingIdx].isVoiceNote,
          voiceDuration:
            parsedAttachment.voiceDuration ||
            conv.messages[existingIdx].voiceDuration,
        };
      } else {
        conv.messages.push({
          id: row.id,
          sender: isMe ? "me" : "them",
          text: row.body,
          time: formatMessageTime(row.createdAt),
          status: nextStatus,
          reactions: uiReactions,
          createdAt: row.createdAt,
          editedAt: row.editedAt ?? null,
          imageAttachment: parsedAttachment.imageAttachment,
          fileAttachment: parsedAttachment.fileAttachment,
          audioAttachment: parsedAttachment.audioAttachment,
          isVoiceNote: parsedAttachment.isVoiceNote,
          voiceDuration: parsedAttachment.voiceDuration,
        });
      }

      if (row.isPinned) {
        conv.pinnedMessageId = row.id;
      }
      const callLog = parseCallLog(row.body);
      conv.lastMessage = callLog
        ? formatCallLogPreview(callLog, isMe)
        : parsedAttachment.imageAttachment
        ? "📷 Sent a photo"
        : parsedAttachment.isVoiceNote
        ? "🎤 Voice message"
        : parsedAttachment.fileAttachment
        ? `📎 ${parsedAttachment.fileAttachment.name}`
        : row.body;
      conv.lastTime = formatMessageTime(row.createdAt);
      if (!isMe && !row.isRead) {
        conv.unreadCount = (conv.unreadCount || 0) + 1;
      }
    }

    for (const [peerId, pending] of this.pendingPinByPeer.entries()) {
      if (now < pending.expiresAt) {
        const conv = byId.get(peerId);
        if (conv) {
          conv.pinnedMessageId = pending.pinnedMessageId;
        }
      } else {
        this.pendingPinByPeer.delete(peerId);
      }
    }

    for (const conv of byId.values()) {
      const last = conv.messages[conv.messages.length - 1];
      if (last) {
        conv.lastMessage = last.imageAttachment
          ? "📷 Sent a photo"
          : last.fileAttachment
          ? `📎 ${last.fileAttachment.name}`
          : last.text;
        conv.lastTime = last.time;
      } else {
        conv.lastMessage = "";
      }
    }

    const merged = Array.from(byId.values()).sort((a, b) => {
      if (a.messages.length > 0 && b.messages.length === 0) return -1;
      if (b.messages.length > 0 && a.messages.length === 0) return 1;
      return a.name.localeCompare(b.name);
    });

    this.writeLocal(currentUser.id, merged);
    return merged;
  }

  private ensureRealtime(currentUser: Profile): void {
    if (
      typeof window === "undefined" ||
      !supabaseSyncBridge.isLive() ||
      this.realtimeUserId === currentUser.id
    ) {
      return;
    }
    const client = getSupabaseClient();
    if (!client) return;
    if (this.dmChannel) {
      void client.removeChannel(this.dmChannel);
      this.dmChannel = null;
    }
    this.realtimeUserId = currentUser.id;
    this.dmChannel = client
      .channel(`unicampus-dm-${currentUser.id}`)
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "direct_messages" },
        () => {
          void this.hydrateFromSupabase(currentUser);
        }
      )
      .subscribe();

    if (this.presenceChannel) {
      void client.removeChannel(this.presenceChannel);
      this.presenceChannel = null;
    }

    // Real-time presence channel shared with Mobile (`unicampus-presence`)
    const presenceChannel = client.channel("unicampus-presence", {
      config: { presence: { key: currentUser.id } },
    });
    this.presenceChannel = presenceChannel;

    if (!this.presenceListenerAttached) {
      this.presenceListenerAttached = true;
      window.addEventListener(PRESENCE_STATUS_CHANGED_EVENT, (ev: Event) => {
        const custom = ev as CustomEvent<{
          userId?: string | null;
          status: PresenceStatus;
        }>;
        const ch = this.presenceChannel;
        const activeUid = this.realtimeUserId;
        if (!ch || !activeUid) return;
        if (custom.detail?.userId && custom.detail.userId !== activeUid) return;
        if (custom.detail?.status === "Offline") {
          void ch.untrack();
        } else {
          void ch.track({
            user_id: activeUid,
            online_at: new Date().toISOString(),
          });
        }
      });
    }

    if (!this.visibilityListenerAttached) {
      this.visibilityListenerAttached = true;
      document.addEventListener("visibilitychange", () => {
        if (document.visibilityState !== "visible") return;
        const ch = this.presenceChannel;
        const activeUid = this.realtimeUserId;
        if (!ch || !activeUid) return;
        const myStatus = readCachedPresenceStatus(currentUser.role);
        if (myStatus !== "Offline") {
          void ch.track({
            user_id: activeUid,
            online_at: new Date().toISOString(),
          });
        }
      });
    }

    const applyPresenceSnapshot = () => {
      const state = presenceChannel.presenceState<{ user_id?: string }>();
      const rawIds = new Set<string>();
      for (const [key, entries] of Object.entries(state)) {
        if (isUuid(key)) rawIds.add(key);
        for (const entry of entries) {
          if (entry?.user_id) rawIds.add(entry.user_id);
        }
      }
      const callState = callSignalingService.getState();
      const protectedPeerIds = new Set<string>();
      if (
        callState.peerId &&
        (callState.phase === "ringing_out" ||
          callState.phase === "ringing_in" ||
          callState.phase === "connecting" ||
          callState.phase === "connected")
      ) {
        protectedPeerIds.add(callState.peerId);
      }

      const { mergedOnlineIds, earliestExpiryMs } = computePresenceWithGrace({
        rawOnlineIds: rawIds,
        previousOnlineIds: this.onlineUserIds,
        lastSeenOnlineAt: this.lastSeenOnlineAt,
        now: Date.now(),
        graceMs: REMOTE_PRESENCE_GRACE_MS,
        protectedPeerIds,
      });
      this.onlineUserIds = mergedOnlineIds;

      if (this.remotePresenceGraceTimer) {
        clearTimeout(this.remotePresenceGraceTimer);
        this.remotePresenceGraceTimer = null;
      }
      if (earliestExpiryMs != null) {
        this.remotePresenceGraceTimer = setTimeout(() => {
          this.remotePresenceGraceTimer = null;
          if (this.presenceChannel === presenceChannel) {
            applyPresenceSnapshot();
          }
        }, earliestExpiryMs + 60);
      }

      // Also refresh cached local conversations immediately so UI updates without waiting for a full profile fetch
      if (typeof window !== "undefined") {
        const cached = this.readLocal(currentUser.id);
        if (cached) {
          const refreshed = cached.map((c) => {
            const online = mergedOnlineIds.has(c.id);
            const nextStatus = online
              ? c.presenceStatus && c.presenceStatus !== "Offline"
                ? c.presenceStatus
                : resolveEffectivePresenceStatus(
                    "Active",
                    c.category === "faculty"
                      ? "teacher"
                      : c.category === "office"
                      ? "admin"
                      : "student",
                    true
                  )
              : "Offline";
            return {
              ...c,
              isOnline: online && nextStatus !== "Offline",
              presenceStatus: nextStatus,
            };
          });
          this.writeLocal(currentUser.id, refreshed);
        }
        window.dispatchEvent(new Event(MESSAGES_UPDATED_EVENT));
      }
    };

    presenceChannel
      .on("presence", { event: "sync" }, applyPresenceSnapshot)
      .subscribe(async (status) => {
        if (status === "SUBSCRIBED") {
          const myStatus = currentUser.availability_status
            ? normalizePresenceStatus(currentUser.availability_status, currentUser.role)
            : readCachedPresenceStatus(currentUser.role);
          if (myStatus !== "Offline") {
            await presenceChannel.track({
              user_id: currentUser.id,
              online_at: new Date().toISOString(),
            });
          } else {
            await presenceChannel.untrack();
          }
        }
      });
  }

  saveConversations(currentUser: Profile | null, isDemoMode: boolean, convs: Conversation[]): void {
    const isTeacher = currentUser?.role === "teacher";
    const userKey = currentUser?.id || (isTeacher ? "demo-teacher" : "demo-student");
    this.writeLocal(userKey, convs);
    if (isDemoMode) return;
  }

  async uploadChatAttachment(
    file: File,
    userId: string,
    peerId: string
  ): Promise<{ url: string; fileName: string; isImage: boolean; ext?: string }> {
    const safeName = file.name.replace(/[^a-zA-Z0-9._-]/g, "_");
    const extMatch = safeName.match(/\.([a-zA-Z0-9]{1,8})$/);
    const ext = extMatch ? extMatch[1].toLowerCase() : undefined;
    const isImage = Boolean(ext && IMAGE_EXTENSIONS.has(ext));

    const client = getSupabaseClient();
    if (!client || !supabaseSyncBridge.isLive() || !isUuid(userId)) {
      const localUrl = URL.createObjectURL(file);
      return { url: localUrl, fileName: file.name, isImage, ext: ext?.toUpperCase() };
    }

    const threadId = buildCanonicalThreadId(userId, peerId);
    const objectPath = `${userId}/${threadId}/${Date.now()}_${safeName}`;
    const { error } = await client.storage
      .from("chat-attachments")
      .upload(objectPath, file, {
        contentType: file.type || "application/octet-stream",
        cacheControl: "31536000",
        upsert: false,
      });

    if (error) {
      throw new Error(error.message || "Failed to upload attachment.");
    }

    const { data } = client.storage
      .from("chat-attachments")
      .getPublicUrl(objectPath);

    return {
      url: data.publicUrl,
      fileName: file.name,
      isImage,
      ext: ext?.toUpperCase(),
    };
  }

  sendMessage(params: {
    currentUser: Profile | null;
    isDemoMode: boolean;
    peerId: string;
    text: string;
    isThumbsUp?: boolean;
    imageAttachment?: string;
    fileAttachment?: FileAttachment;
    audioAttachment?: string;
    isVoiceNote?: boolean;
    voiceDuration?: string;
    replyTo?: MessageItem["replyTo"];
  }): Conversation[] {
    const {
      currentUser,
      isDemoMode,
      peerId,
      text,
      isThumbsUp,
      imageAttachment,
      fileAttachment,
      audioAttachment,
      isVoiceNote,
      voiceDuration,
      replyTo,
    } = params;
    if (isMaintenanceLockdownActive(currentUser?.role)) {
      const reason = getMaintenanceLockdownReason();
      if (typeof window !== "undefined") {
        window.dispatchEvent(
          new CustomEvent("unicampus:messenger-toast", { detail: reason })
        );
      }
      throw new Error(reason);
    }
    const convs = this.getConversations(currentUser, isDemoMode);
    const target = convs.find((c) => c.id === peerId);
    if (!target) return convs;

    const msgId = supabaseSyncBridge.isLive() ? generateClientUuid() : `msg-${Date.now()}`;
    const timeStr = new Date().toLocaleTimeString([], {
      hour: "2-digit",
      minute: "2-digit",
    });

    const newMsg: MessageItem = {
      id: msgId,
      sender: "me",
      text,
      time: timeStr,
      status: "delivered",
      isThumbsUp,
      thumbsUpEmoji: isThumbsUp ? text : undefined,
      replyTo,
      imageAttachment,
      fileAttachment,
      audioAttachment,
      isVoiceNote,
      voiceDuration,
    };

    const updated = convs.map((c) => {
      if (c.id !== peerId) return c;
      return {
        ...c,
        lastMessage: isThumbsUp
          ? `Sent a reaction: ${text}`
          : isVoiceNote
          ? "🎤 Sent a voice message"
          : imageAttachment
          ? "📷 Sent a photo"
          : fileAttachment
          ? `📎 ${fileAttachment.name}`
          : text,
        lastTime: timeStr,
        unreadCount: 0,
        messages: [...c.messages, newMsg],
      };
    });

    this.saveConversations(currentUser, isDemoMode, updated);

    if (!isDemoMode && supabaseSyncBridge.isLive() && currentUser?.id) {
      this.pendingSentIds.set(msgId, Date.now() + 10_000);
      void supabaseSyncBridge
        .sendDirectMessage({
          id: msgId,
          threadId: buildCanonicalThreadId(currentUser.id, peerId),
          senderId: currentUser.id,
          senderName: currentUser.full_name || currentUser.email || "UniCampus User",
          recipientId: peerId,
          recipientName: target.name,
          body: text,
          attachmentUrl: audioAttachment || imageAttachment || fileAttachment?.url || null,
        })
        .finally(() => {
          setTimeout(() => this.pendingSentIds.delete(msgId), 1000);
        });
    }

    return updated;
  }

  updateConversationMeta(
    currentUser: Profile | null,
    isDemoMode: boolean,
    peerId: string,
    updater: (conv: Conversation) => Conversation
  ): Conversation[] {
    const convs = this.getConversations(currentUser, isDemoMode);
    const updated = convs.map((c) => (c.id === peerId ? updater(c) : c));
    this.saveConversations(currentUser, isDemoMode, updated);
    return updated;
  }

  setTheme(currentUser: Profile | null, isDemoMode: boolean, peerId: string, theme: MessengerTheme) {
    return this.updateConversationMeta(currentUser, isDemoMode, peerId, (c) => ({
      ...c,
      themeColor: theme,
    }));
  }

  markThreadAsRead(
    currentUser: Profile | null,
    isDemoMode: boolean,
    peerId: string
  ): Conversation[] {
    const convs = this.getConversations(currentUser, isDemoMode);
    const updated = convs.map((c) =>
      c.id === peerId ? { ...c, unreadCount: 0 } : c
    );
    this.saveConversations(currentUser, isDemoMode, updated);

    if (!isDemoMode && supabaseSyncBridge.isLive() && currentUser?.id && isUuid(peerId)) {
      void supabaseSyncBridge.markDirectMessagesRead(
        buildCanonicalThreadId(currentUser.id, peerId),
        currentUser.id
      );
    }
    return updated;
  }

  toggleReaction(
    currentUser: Profile | null,
    isDemoMode: boolean,
    peerId: string,
    messageId: string,
    emoji: string
  ): Conversation[] {
    if (isMaintenanceLockdownActive(currentUser?.role)) {
      const reason = getMaintenanceLockdownReason();
      if (typeof window !== "undefined") {
        window.dispatchEvent(
          new CustomEvent("unicampus:messenger-toast", { detail: reason })
        );
      }
      return this.getConversations(currentUser, isDemoMode);
    }

    const userId = currentUser?.id || "demo-user";
    let nextDbMap: Record<string, string[]> | null = null;

    if (!isDemoMode && supabaseSyncBridge.isLive() && currentUser?.id && isUuid(messageId)) {
      const existingMap = this.messageReactionMaps.get(messageId) ?? {};
      nextDbMap = toggleReactionInDbMap(existingMap, emoji, currentUser.id);
      this.messageReactionMaps.set(messageId, nextDbMap);
    }

    const updated = this.updateConversationMeta(currentUser, isDemoMode, peerId, (c) => ({
      ...c,
      messages: c.messages.map((m) => {
        if (m.id !== messageId) return m;
        if (nextDbMap) {
          return { ...m, reactions: dbReactionsToUi(nextDbMap, userId) };
        }
        const existing = m.reactions || [];
        const found = existing.find((r) => r.emoji === emoji);
        let nextReactions: MessageReaction[];
        if (found) {
          if (found.reactedByMe) {
            nextReactions = existing
              .map((r) =>
                r.emoji === emoji
                  ? { ...r, count: Math.max(0, r.count - 1), reactedByMe: false }
                  : r
              )
              .filter((r) => r.count > 0);
          } else {
            nextReactions = existing.map((r) =>
              r.emoji === emoji
                ? { ...r, count: r.count + 1, reactedByMe: true }
                : r
            );
          }
        } else {
          nextReactions = [...existing, { emoji, count: 1, reactedByMe: true }];
        }
        return { ...m, reactions: nextReactions };
      }),
    }));

    if (nextDbMap) {
      void supabaseSyncBridge.updateDirectMessageReactions(messageId, nextDbMap);
    }
    return updated;
  }

  togglePinMessage(
    currentUser: Profile | null,
    isDemoMode: boolean,
    peerId: string,
    messageId: string
  ): { conversations: Conversation[]; isNowPinned: boolean } {
    if (isMaintenanceLockdownActive(currentUser?.role)) {
      const reason = getMaintenanceLockdownReason();
      if (typeof window !== "undefined") {
        window.dispatchEvent(
          new CustomEvent("unicampus:messenger-toast", { detail: reason })
        );
      }
      return {
        conversations: this.getConversations(currentUser, isDemoMode),
        isNowPinned: false,
      };
    }

    const convs = this.getConversations(currentUser, isDemoMode);
    const target = convs.find((c) => c.id === peerId);
    const isNowPinned = target?.pinnedMessageId !== messageId;

    const nextPinnedId = isNowPinned ? messageId : undefined;
    this.pendingPinByPeer.set(peerId, {
      pinnedMessageId: nextPinnedId,
      expiresAt: Date.now() + 2500,
    });

    const updated = convs.map((c) =>
      c.id === peerId
        ? { ...c, pinnedMessageId: nextPinnedId }
        : c
    );
    this.saveConversations(currentUser, isDemoMode, updated);

    if (
      !isDemoMode &&
      supabaseSyncBridge.isLive() &&
      currentUser?.id &&
      isUuid(peerId) &&
      isUuid(messageId)
    ) {
      void supabaseSyncBridge
        .toggleDirectMessagePin(
          buildCanonicalThreadId(currentUser.id, peerId),
          messageId,
          isNowPinned
        )
        .finally(() => {
          setTimeout(() => {
            const current = this.pendingPinByPeer.get(peerId);
            if (current && current.pinnedMessageId === nextPinnedId) {
              this.pendingPinByPeer.delete(peerId);
            }
          }, 400);
        });
    }

    return { conversations: updated, isNowPinned };
  }

  editMessage(
    currentUser: Profile | null,
    isDemoMode: boolean,
    peerId: string,
    messageId: string,
    newText: string
  ): { conversations: Conversation[]; edited: boolean } {
    const cleanText = newText.trim();
    if (!cleanText) {
      return { conversations: this.getConversations(currentUser, isDemoMode), edited: false };
    }
    const convs = this.getConversations(currentUser, isDemoMode);
    let edited = false;
    const nowIso = new Date().toISOString();

    const updated = convs.map((c) => {
      if (c.id !== peerId) return c;
      const messages = c.messages.map((m) => {
        if (m.id !== messageId || m.sender !== "me") return m;
        if (m.isVoiceNote || m.imageAttachment || m.fileAttachment) return m;
        if (parseCallLog(m.text)) return m;
        if (m.createdAt) {
          const ageMs = Date.now() - Date.parse(m.createdAt);
          if (Number.isFinite(ageMs) && ageMs > 15 * 60 * 1000) return m;
        }
        edited = true;
        return { ...m, text: cleanText, editedAt: nowIso };
      });
      if (!edited) return c;
      const last = messages[messages.length - 1];
      return {
        ...c,
        messages,
        lastMessage: last && last.id === messageId ? cleanText : c.lastMessage,
      };
    });

    if (!edited) {
      return { conversations: convs, edited: false };
    }

    this.saveConversations(currentUser, isDemoMode, updated);

    if (
      !isDemoMode &&
      supabaseSyncBridge.isLive() &&
      currentUser?.id &&
      isUuid(peerId) &&
      isUuid(messageId)
    ) {
      void supabaseSyncBridge.editDirectMessage(messageId, cleanText, currentUser.id);
    }

    return { conversations: updated, edited: true };
  }

  deleteMessage(
    currentUser: Profile | null,
    isDemoMode: boolean,
    peerId: string,
    messageId: string
  ): { conversations: Conversation[]; deleted: boolean } {
    if (isMaintenanceLockdownActive(currentUser?.role)) {
      const reason = getMaintenanceLockdownReason();
      if (typeof window !== "undefined") {
        window.dispatchEvent(
          new CustomEvent("unicampus:messenger-toast", { detail: reason })
        );
      }
      return {
        conversations: this.getConversations(currentUser, isDemoMode),
        deleted: false,
      };
    }

    const convs = this.getConversations(currentUser, isDemoMode);
    let deleted = false;
    let deletedAttachmentUrl: string | null = null;

    const updated = convs.map((c) => {
      if (c.id !== peerId) return c;
      const targetMsg = c.messages.find((m) => m.id === messageId);
      if (!targetMsg || targetMsg.sender !== "me") return c;
      deleted = true;
      deletedAttachmentUrl =
        targetMsg.audioAttachment ||
        targetMsg.imageAttachment ||
        targetMsg.fileAttachment?.url ||
        null;
      const remaining = c.messages.filter((m) => m.id !== messageId);
      const last = remaining[remaining.length - 1];
      return {
        ...c,
        messages: remaining,
        lastMessage: last ? last.text : "",
        lastTime: last ? last.time : c.lastTime,
        pinnedMessageId:
          c.pinnedMessageId === messageId ? undefined : c.pinnedMessageId,
      };
    });

    if (!deleted) {
      return { conversations: convs, deleted: false };
    }

    this.pendingDeletedIds.set(messageId, Date.now() + 10_000);
    this.saveConversations(currentUser, isDemoMode, updated);

    if (
      !isDemoMode &&
      supabaseSyncBridge.isLive() &&
      currentUser?.id &&
      isUuid(peerId) &&
      isUuid(messageId)
    ) {
      void supabaseSyncBridge
        .deleteDirectMessage(messageId, deletedAttachmentUrl)
        .finally(() => {
          setTimeout(() => this.pendingDeletedIds.delete(messageId), 1000);
        });
    }

    return { conversations: updated, deleted: true };
  }
}

export const messagesService = new MessagesService();
