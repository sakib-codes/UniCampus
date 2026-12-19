import type { PresenceStatus } from "@/lib/presenceStatus";

export type MessengerTheme = "classic" | "violet" | "sunset" | "emerald";

export interface MessageReaction {
  emoji: string;
  count: number;
  reactedByMe?: boolean;
}

export interface SharedFile {
  id: string;
  name: string;
  size: string;
  date: string;
  type: "pdf" | "image" | "doc";
}

export interface FileAttachment {
  url: string;
  name: string;
  ext?: string;
}

export interface MessageItem {
  id: string;
  sender: "me" | "them";
  text: string;
  time: string;
  status?: "sent" | "delivered" | "seen";
  reactions?: MessageReaction[];
  isThumbsUp?: boolean;
  thumbsUpEmoji?: string;
  replyTo?: { id: string; text: string; sender: string };
  isVoiceNote?: boolean;
  voiceDuration?: string;
  audioAttachment?: string;
  imageAttachment?: string;
  fileAttachment?: FileAttachment;
  createdAt?: string;
  editedAt?: string | null;
}

export interface Conversation {
  id: string;
  name: string;
  role: string;
  category: "faculty" | "peers" | "office";
  avatar: string;
  isOnline: boolean;
  presenceStatus?: PresenceStatus;
  lastActive: string;
  userNote?: string;
  unreadCount: number;
  lastMessage: string;
  lastTime: string;
  consultationHours?: string;
  cabin?: string;
  email?: string;
  themeColor: MessengerTheme;
  quickEmoji: string;
  nickname?: string;
  isMuted?: boolean;
  pinnedMessageId?: string;
  messages: MessageItem[];
  sharedFiles?: SharedFile[];
  sharedPhotos?: string[];
}

export const THEME_GRADIENTS: Record<MessengerTheme, { bubble: string; ring: string; label: string }> = {
  classic: {
    bubble: "bg-brand text-on-brand",
    ring: "from-brand to-brand",
    label: "Brand Indigo"
  },
  violet: {
    bubble: "bg-brand text-on-brand",
    ring: "from-brand to-brand/70",
    label: "Cyber Violet"
  },
  sunset: {
    bubble: "bg-warning text-on-brand",
    ring: "from-warning to-warning",
    label: "Sunset Flare"
  },
  emerald: {
    bubble: "bg-success text-on-brand",
    ring: "from-success to-success",
    label: "Emerald Campus"
  }
};

export const EMOJI_REACTIONS_LIST = ["❤️", "👍", "😆", "😮", "😢", "🔥"];

export const playMessengerChime = (type: "pop" | "ding") => {
  try {
    const AudioContextClass = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    if (!AudioContextClass) return;
    const ctx = new AudioContextClass();
    const now = ctx.currentTime;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();

    if (type === "pop") {
      osc.type = "sine";
      osc.frequency.setValueAtTime(600, now);
      osc.frequency.exponentialRampToValueAtTime(880, now + 0.08);
      gain.gain.setValueAtTime(0.12, now);
      gain.gain.exponentialRampToValueAtTime(0.01, now + 0.08);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      osc.stop(now + 0.08);
    } else {
      osc.type = "sine";
      osc.frequency.setValueAtTime(523.25, now);
      osc.frequency.setValueAtTime(659.25, now + 0.08);
      gain.gain.setValueAtTime(0.1, now);
      gain.gain.exponentialRampToValueAtTime(0.01, now + 0.2);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      osc.stop(now + 0.2);
    }
  } catch {
    // Ignore audio restrictions
  }
};

export const formatTimer = (seconds: number) => {
  const mins = Math.floor(seconds / 60);
  const secs = seconds % 60;
  return `${mins}:${secs < 10 ? '0' : ''}${secs}`;
};

export const INITIAL_STUDENT_CONVERSATIONS: Conversation[] = [];

export const INITIAL_TEACHER_CONVERSATIONS: Conversation[] = [];

