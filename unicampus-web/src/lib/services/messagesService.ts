import {
  INITIAL_STUDENT_CONVERSATIONS,
  INITIAL_TEACHER_CONVERSATIONS,
  type Conversation,
  type MessageItem,
  type MessengerTheme,
} from "@/components/messages/types";
import {
  getMaintenanceLockdownReason,
  isMaintenanceLockdownActive,
} from "@/lib/adminSettings";
import { adminService } from "@/lib/services/adminService";
import { getSupabaseClient } from "@/lib/supabase/client";
import { generateClientUuid, supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import type { Profile } from "@/types/admin";

export const MESSAGES_UPDATED_EVENT = "unicampus:messages-updated";

function storageKeyFor(userKey: string): string {
  return `unicampus:messenger-v2:${userKey}`;
}

export function buildCanonicalThreadId(userA: string, userB: string): string {
  return [userA, userB].sort().join("::");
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

    // Live Mode: merge real Supabase profiles with cached message history
    const profiles = adminService
      .getProfiles()
      .filter((p) => p.id !== currentUser.id && p.account_status !== "rejected");

    const cachedById = new Map((cached || []).map((c) => [c.id, c]));
    const liveConvs: Conversation[] = profiles.map((p) => {
      const existing = cachedById.get(p.id);
      if (existing) {
        return {
          ...existing,
          name: p.full_name || existing.name,
          role: profileToRoleLabel(p),
          category: profileToCategory(p),
          email: p.email || existing.email,
        };
      }
      return {
        id: p.id,
        name: p.full_name || p.email || "Campus User",
        role: profileToRoleLabel(p),
        category: profileToCategory(p),
        avatar: "",
        isOnline: p.account_status === "active" || Boolean(p.is_approved),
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
    const base = this.getConversations(currentUser, false);
    const byId = new Map(base.map((c) => [c.id, { ...c, messages: [...c.messages] }]));

    for (const row of remoteRows) {
      const isMe = row.senderId === currentUser.id;
      const peerId = isMe ? row.recipientId : row.senderId;
      const peerName = isMe ? row.recipientName : row.senderName;
      if (!peerId) continue;

      let conv = byId.get(peerId);
      if (!conv) {
        conv = {
          id: peerId,
          name: peerName || "Campus Member",
          role: "UniCampus Member",
          category: "peers",
          avatar: "",
          isOnline: true,
          lastActive: "Active",
          unreadCount: 0,
          lastMessage: row.body,
          lastTime: formatMessageTime(row.createdAt),
          themeColor: "classic",
          quickEmoji: "👍",
          messages: [],
        };
        byId.set(peerId, conv);
      }

      if (!conv.messages.some((m) => m.id === row.id)) {
        conv.messages.push({
          id: row.id,
          sender: isMe ? "me" : "them",
          text: row.body,
          time: formatMessageTime(row.createdAt),
          status: isMe ? (row.isRead ? "seen" : "delivered") : "seen",
          imageAttachment: row.attachmentUrl || undefined,
        });
      }
      conv.lastMessage = row.attachmentUrl ? "📷 Sent a photo" : row.body;
      conv.lastTime = formatMessageTime(row.createdAt);
      if (!isMe && !row.isRead) {
        conv.unreadCount = (conv.unreadCount || 0) + 1;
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
    this.realtimeUserId = currentUser.id;
    client
      .channel(`unicampus-dm-${currentUser.id}`)
      .on(
        "postgres_changes",
        { event: "INSERT", schema: "public", table: "direct_messages" },
        () => {
          void this.hydrateFromSupabase(currentUser);
        }
      )
      .subscribe();
  }

  saveConversations(currentUser: Profile | null, isDemoMode: boolean, convs: Conversation[]): void {
    const isTeacher = currentUser?.role === "teacher";
    const userKey = currentUser?.id || (isTeacher ? "demo-teacher" : "demo-student");
    this.writeLocal(userKey, convs);
    if (isDemoMode) return;
  }

  sendMessage(params: {
    currentUser: Profile | null;
    isDemoMode: boolean;
    peerId: string;
    text: string;
    isThumbsUp?: boolean;
    imageAttachment?: string;
    isVoiceNote?: boolean;
    voiceDuration?: string;
    replyTo?: MessageItem["replyTo"];
  }): Conversation[] {
    const { currentUser, isDemoMode, peerId, text, isThumbsUp, imageAttachment, isVoiceNote, voiceDuration, replyTo } =
      params;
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
          : text,
        lastTime: timeStr,
        unreadCount: 0,
        messages: [...c.messages, newMsg],
      };
    });

    this.saveConversations(currentUser, isDemoMode, updated);

    if (!isDemoMode && supabaseSyncBridge.isLive() && currentUser?.id) {
      void supabaseSyncBridge.sendDirectMessage({
        id: msgId,
        threadId: buildCanonicalThreadId(currentUser.id, peerId),
        senderId: currentUser.id,
        senderName: currentUser.full_name || currentUser.email || "UniCampus User",
        recipientId: peerId,
        recipientName: target.name,
        body: text,
        attachmentUrl: imageAttachment || null,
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
}

export const messagesService = new MessagesService();
