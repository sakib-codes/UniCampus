export const CALL_LOG_PREFIX = "[UC_CALL_LOG]:";

export type CallLogStatus = "answered" | "missed" | "declined" | "cancelled";

export interface CallLogPayload {
  status: CallLogStatus;
  durationSec: number;
  screenShare: boolean;
}

const ALLOWED_STATUSES = new Set<CallLogStatus>([
  "answered",
  "missed",
  "declined",
  "cancelled",
]);

export function encodeCallLog(params: {
  status: CallLogStatus;
  durationSec?: number;
  screenShare?: boolean;
}): string {
  const safeDur = Math.max(0, Math.round(params.durationSec ?? 0));
  return `${CALL_LOG_PREFIX}${JSON.stringify({
    status: params.status,
    durationSec: safeDur,
    screenShare: Boolean(params.screenShare),
  })}`;
}

export function parseCallLog(content: string | null | undefined): CallLogPayload | null {
  if (!content) return null;
  const trimmed = content.trim();
  if (!trimmed.startsWith(CALL_LOG_PREFIX)) return null;
  const rawJson = trimmed.slice(CALL_LOG_PREFIX.length).trim();
  try {
    const parsed = JSON.parse(rawJson) as Record<string, unknown>;
    const rawStatus = String(parsed.status ?? "missed").toLowerCase() as CallLogStatus;
    const status: CallLogStatus = ALLOWED_STATUSES.has(rawStatus) ? rawStatus : "missed";
    const numDur = Number(parsed.durationSec ?? 0);
    const durationSec = Number.isFinite(numDur) ? Math.max(0, Math.min(Math.round(numDur), 86400 * 7)) : 0;
    return {
      status,
      durationSec,
      screenShare: parsed.screenShare === true,
    };
  } catch {
    return null;
  }
}

export function formatCallDuration(seconds: number): string {
  const safe = Math.max(0, Math.round(seconds));
  if (safe < 60) return `${safe}s`;
  const hours = Math.floor(safe / 3600);
  const mins = Math.floor((safe % 3600) / 60);
  const secs = safe % 60;
  if (hours > 0) {
    return `${hours}h ${String(mins).padStart(2, "0")}m`;
  }
  if (secs === 0) return `${mins}m`;
  return `${mins}m ${String(secs).padStart(2, "0")}s`;
}

export function formatCallLogTitle(log: CallLogPayload, isMe: boolean): string {
  const baseKind = log.screenShare ? "Screen share call" : "Voice call";
  switch (log.status) {
    case "answered":
      return baseKind;
    case "declined":
      return isMe ? "Call declined" : "Declined voice call";
    case "cancelled":
      return isMe ? "Cancelled voice call" : "Missed voice call";
    case "missed":
    default:
      return isMe ? "No answer" : "Missed voice call";
  }
}

export function formatCallLogPreview(log: CallLogPayload, isMe: boolean): string {
  if (log.status === "answered") {
    const kind = log.screenShare ? "Screen share call" : "Voice call";
    return log.durationSec > 0
      ? `${kind} · ${formatCallDuration(log.durationSec)}`
      : kind;
  }
  return formatCallLogTitle(log, isMe);
}
