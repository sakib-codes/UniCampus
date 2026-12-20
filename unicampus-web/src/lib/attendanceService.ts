/**
 * UniCampus Real-Time Attendance Engine
 *
 * Synchronizes concurrent per-course/section classroom attendance sessions between
 * Teacher side (/teacher/attendance) and Student side (/dashboard & scanner) using
 * Supabase Realtime + PostgreSQL RPC (`submit_attendance_checkin`) + BroadcastChannel
 * & keyed localStorage fallback for Demo Mode.
 *
 * Supports:
 * - Concurrent per-course/section/date sessions (`${courseCode}::${section}::${YYYY-MM-DD}`).
 * - 15-second rotating cryptographic tokens with anti-proxy grace window.
 * - Dual verification via Live QR Camera scanning or 6-digit classroom PIN.
 * - Real historical attendance aggregation & <75% alert surveillance.
 */

import { normalizeCourseCode } from "@/components/advising/advisingData";
import { ACTIVE_TERM, CANONICAL_STUDENT } from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";
import { advisingService } from "@/lib/services/advisingService";
import { getSupabaseClient } from "@/lib/supabase/client";
import {
  buildAttendanceSessionKey,
  extractShortSectionCode,
  getTodayAttendanceDateKey,
  matchesSectionName,
  normalizeAttendanceSection,
  supabaseSyncBridge,
  type SyncAttendanceRecordRow,
} from "@/lib/supabase/syncBridge";

export {
  buildAttendanceSessionKey,
  extractShortSectionCode,
  getTodayAttendanceDateKey,
  matchesSectionName,
  normalizeAttendanceSection,
};

export type AttendanceStatus =
  | "present"
  | "late"
  | "absent"
  | "excused"
  | "unscanned";
export type CheckInMethod = "QR" | "PIN" | "MANUAL" | "--";

export interface StudentRosterRecord {
  id: string;
  name: string;
  studentId: string;
  avatarText: string;
  avatarBg: string;
  avatarTextCol: string;
  rankBadge: string;
  checkInTime: string;
  checkInMethod: CheckInMethod;
  status: AttendanceStatus;
}

export interface ActiveAttendanceSession {
  dbSessionId?: string;
  sessionId: string;
  departmentId?: string | null;
  instructorId?: string | null;
  courseCode: string;
  courseName: string;
  section: string;
  room: string;
  instructor: string;
  topic: string;
  dateStr: string;
  currentToken: string;
  currentPin: string;
  validTokens: string[]; // Current + previous 2 tokens (for 30s jitter protection)
  rotationCount: number;
  expiresAt: number; // epoch ms
  totalSeconds: number; // e.g. 15s
  isRotating: boolean;
  isLive: boolean;
  totalEnrolled: number;
}

export interface CheckInPayload {
  studentId: string;
  name: string;
  method: "QR" | "PIN";
  token?: string;
  pin?: string;
  sessionId?: string;
  sessionKey?: string;
}

export interface AttendanceEvent {
  type:
    | "SESSION_INIT"
    | "SESSION_UPDATE"
    | "TOKEN_ROTATED"
    | "STUDENT_CHECKED_IN"
    | "STATUS_CHANGED"
    | "SESSION_ENDED";
  session?: ActiveAttendanceSession;
  student?: StudentRosterRecord;
  roster?: StudentRosterRecord[];
  timestamp: number;
}

interface StoredAttendanceEntry {
  session: ActiveAttendanceSession;
  roster: StudentRosterRecord[];
  updatedAt: number;
}

const STORAGE_SESSIONS_MAP_KEY = "unicampus_attendance_sessions_map_v3";
const STORAGE_ACTIVE_KEY = "unicampus_active_attendance_key_v3";
const CHANNEL_NAME = "unicampus_attendance_channel_v1";

export const DEFAULT_INITIAL_ROSTER: StudentRosterRecord[] = [];

/**
 * Generate a cryptographically structured attendance token
 */
export function generateToken(
  courseCode: string,
  section: string,
  rotationCount: number
): string {
  const nonce = Math.random().toString(36).substring(2, 8).toUpperCase();
  const timeBlock = Math.floor(Date.now() / 15000);
  const shortSec = extractShortSectionCode(section);
  return `UNICAMPUS:${courseCode}:${shortSec}:R${rotationCount}:${timeBlock}:${nonce}`;
}

export function generateSessionPin(): string {
  return String(Math.floor(100000 + Math.random() * 900000));
}

/**
 * Initialize default session data
 */
export function createDefaultSession(): ActiveAttendanceSession {
  const section = `Section A (${ACTIVE_TERM})`;
  const dbSessionId = buildAttendanceSessionKey("SESSION", section);
  const initialToken = generateToken("SESSION", "A", 1);
  return {
    dbSessionId,
    sessionId: "SES-LIVE",
    departmentId: null,
    instructorId: null,
    courseCode: "",
    courseName: "",
    section,
    room: "",
    instructor: "",
    topic: "",
    dateStr: `Today, ${new Date().toLocaleDateString("en-US", {
      month: "short",
      day: "numeric",
      year: "numeric",
    })}`,
    currentToken: initialToken,
    currentPin: generateSessionPin(),
    validTokens: [initialToken],
    rotationCount: 1,
    expiresAt: Date.now() + 90 * 60 * 1000,
    totalSeconds: 15,
    isRotating: true,
    isLive: false,
    totalEnrolled: 0,
  };
}

/**
 * Create a clean session object for a specific course + section
 */
export function createCourseSession(params: {
  courseCode: string;
  courseName: string;
  section: string;
  room?: string;
  instructor: string;
  instructorId?: string | null;
  departmentId?: string | null;
  topic?: string;
  dateStr?: string;
  totalEnrolled?: number;
  pin?: string;
}): ActiveAttendanceSession {
  const cleanCode = params.courseCode.trim().toUpperCase();
  const normalizedSec = normalizeAttendanceSection(params.section);
  const shortSec = extractShortSectionCode(normalizedSec);
  const dbSessionId = buildAttendanceSessionKey(cleanCode, normalizedSec);
  const initialToken = generateToken(cleanCode, shortSec, 1);
  const dateCompact = getTodayAttendanceDateKey().replace(/-/g, "");
  return {
    dbSessionId,
    sessionId: `SES-${cleanCode.replace(/[^A-Z0-9]/g, "")}-${shortSec}-${dateCompact}`,
    departmentId: params.departmentId ?? null,
    instructorId: params.instructorId ?? null,
    courseCode: cleanCode,
    courseName: params.courseName,
    section: normalizedSec,
    room: params.room || "Classroom",
    instructor: params.instructor,
    topic: params.topic || `${cleanCode}: ${params.courseName}`,
    dateStr:
      params.dateStr ||
      `Today, ${new Date().toLocaleDateString("en-US", {
        month: "short",
        day: "numeric",
        year: "numeric",
      })}`,
    currentToken: initialToken,
    currentPin: params.pin || generateSessionPin(),
    validTokens: [initialToken],
    rotationCount: 1,
    expiresAt: Date.now() + 90 * 60 * 1000,
    totalSeconds: 15,
    isRotating: true,
    isLive: true,
    totalEnrolled: params.totalEnrolled ?? 0,
  };
}

function readSessionsMap(): Record<string, StoredAttendanceEntry> {
  if (typeof window === "undefined") return {};
  try {
    const raw = localStorage.getItem(STORAGE_SESSIONS_MAP_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw);
    return parsed && typeof parsed === "object"
      ? (parsed as Record<string, StoredAttendanceEntry>)
      : {};
  } catch {
    return {};
  }
}

function writeSessionsMap(map: Record<string, StoredAttendanceEntry>): void {
  if (typeof window === "undefined") return;
  try {
    localStorage.setItem(STORAGE_SESSIONS_MAP_KEY, JSON.stringify(map));
  } catch {
    // ignore quota errors
  }
}

export function getActiveSessionKey(): string | null {
  if (typeof window === "undefined") return null;
  try {
    return localStorage.getItem(STORAGE_ACTIVE_KEY);
  } catch {
    return null;
  }
}

export function setActiveSessionKey(sessionKey: string): void {
  if (typeof window === "undefined" || !sessionKey) return;
  try {
    localStorage.setItem(STORAGE_ACTIVE_KEY, sessionKey);
  } catch {
    // ignore
  }
}

export function hasStoredSession(sessionKey: string): boolean {
  if (typeof window === "undefined" || !sessionKey) return false;
  const map = readSessionsMap();
  return Boolean(map[sessionKey]?.session);
}

let broadcastChannel: BroadcastChannel | null = null;
function getChannel(): BroadcastChannel | null {
  if (typeof window === "undefined") return null;
  if (!broadcastChannel && "BroadcastChannel" in window) {
    try {
      broadcastChannel = new BroadcastChannel(CHANNEL_NAME);
    } catch (e) {
      console.warn("BroadcastChannel initialization fallback:", e);
    }
  }
  return broadcastChannel;
}

/**
 * Broadcast event to other browser tabs
 */
export function broadcastAttendanceEvent(event: AttendanceEvent) {
  const channel = getChannel();
  if (channel) {
    try {
      channel.postMessage(event);
    } catch {
      // Fallback
    }
  }
  if (typeof window !== "undefined") {
    window.dispatchEvent(new CustomEvent("unicampus:attendance", { detail: event }));
  }
}

function resolveEntryKey(
  map: Record<string, StoredAttendanceEntry>,
  sessionKey?: string
): string | null {
  if (sessionKey && map[sessionKey]) return sessionKey;
  const activeKey = getActiveSessionKey();
  if (!sessionKey && activeKey && map[activeKey]) return activeKey;
  if (!sessionKey) {
    const entries = Object.entries(map).sort(
      (a, b) => (b[1].updatedAt || 0) - (a[1].updatedAt || 0)
    );
    if (entries.length > 0) return entries[0][0];
  }
  return sessionKey || activeKey || null;
}

/**
 * Get active session from keyed storage or create fresh default
 */
export function getActiveSession(sessionKey?: string): ActiveAttendanceSession {
  if (typeof window === "undefined") return createDefaultSession();
  const map = readSessionsMap();
  const targetKey = resolveEntryKey(map, sessionKey);
  if (targetKey && map[targetKey]?.session) {
    return map[targetKey].session;
  }

  const fresh = createDefaultSession();
  const freshKey = sessionKey || fresh.dbSessionId || buildAttendanceSessionKey(fresh.courseCode, fresh.section);
  const seeded: ActiveAttendanceSession = { ...fresh, dbSessionId: freshKey };
  const initialRoster = supabaseSyncBridge.isLive() ? [] : DEFAULT_INITIAL_ROSTER;
  map[freshKey] = {
    session: seeded,
    roster: initialRoster,
    updatedAt: Date.now(),
  };
  writeSessionsMap(map);
  setActiveSessionKey(freshKey);
  return seeded;
}

/**
 * Get all locally cached live attendance sessions
 */
export function getLiveSessionsLocal(): ActiveAttendanceSession[] {
  if (typeof window === "undefined") return [];
  const map = readSessionsMap();
  return Object.values(map)
    .filter((entry) => entry.session?.isLive)
    .sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0))
    .map((entry) => entry.session);
}

/**
 * Save active session into keyed map (and Supabase in Live Mode)
 */
export async function saveActiveSession(
  session: ActiveAttendanceSession,
  rosterOverride?: StudentRosterRecord[],
  options?: { skipRemoteSync?: boolean }
): Promise<boolean> {
  if (typeof window === "undefined") return false;
  const sessionKey =
    session.dbSessionId?.trim() ||
    buildAttendanceSessionKey(session.courseCode, session.section);
  const normalizedSession: ActiveAttendanceSession = {
    ...session,
    dbSessionId: sessionKey,
  };

  const map = readSessionsMap();
  const existingRoster = map[sessionKey]?.roster;
  const resolvedRoster =
    rosterOverride ??
    (Array.isArray(existingRoster) && existingRoster.length > 0
      ? existingRoster
      : supabaseSyncBridge.isLive()
      ? []
      : DEFAULT_INITIAL_ROSTER);

  map[sessionKey] = {
    session: normalizedSession,
    roster: resolvedRoster,
    updatedAt: Date.now(),
  };
  writeSessionsMap(map);
  setActiveSessionKey(sessionKey);

  if (supabaseSyncBridge.isLive() && !options?.skipRemoteSync) {
    return await supabaseSyncBridge.upsertActiveAttendanceSession(
      normalizedSession,
      resolvedRoster
    );
  }
  return true;
}

/**
 * Build live student roster scoped to department (and enrolled advising submissions if present)
 */
export function buildLiveRosterFromProfiles(
  departmentId?: string | null,
  courseCode?: string | null,
  sectionName?: string | null
): StudentRosterRecord[] {
  const approvedStudents = adminService
    .getProfiles()
    .filter((p) => {
      if (
        p.role !== "student" ||
        !p.is_approved ||
        p.account_status === "rejected" ||
        p.account_status === "suspended"
      ) {
        return false;
      }
      const nameLower = (p.full_name || "").trim().toLowerCase();
      const emailLower = (p.email || "").trim().toLowerCase();
      return !nameLower.startsWith("e2e ") && !emailLower.includes("e2e");
    });

  const deptScoped = departmentId
    ? approvedStudents.filter((p) => p.department_id === departmentId)
    : approvedStudents;

  let targetStudents = deptScoped.length > 0 || departmentId ? deptScoped : approvedStudents;

  let matchedAdvisingRoster = false;
  if (courseCode) {
    const cleanCode = normalizeCourseCode(courseCode) || courseCode.trim().toUpperCase();
    const approvedSubmissions = advisingService
      .getSubmissions()
      .filter(
        (sub) =>
          sub.status === "approved" &&
          sub.items.some(
            (item) =>
              (normalizeCourseCode(item.courseCode) || item.courseCode.trim().toUpperCase()) ===
                cleanCode && matchesSectionName(item.sectionId, sectionName)
          )
      );
    if (approvedSubmissions.length > 0) {
      const enrolledIds = new Set(
        approvedSubmissions.map((sub) => sub.studentId.trim().toLowerCase())
      );
      const enrolledMatches = targetStudents.filter(
        (p) => p.student_id && enrolledIds.has(p.student_id.trim().toLowerCase())
      );
      if (enrolledMatches.length > 0) {
        targetStudents = enrolledMatches;
        matchedAdvisingRoster = true;
      }
    }
  }

  const cleanSection = sectionName?.trim().toLowerCase();
  const hasExplicitSection =
    Boolean(cleanSection) && cleanSection !== "all" && cleanSection !== "all sections";
  if (!matchedAdvisingRoster && hasExplicitSection) {
    targetStudents = targetStudents.filter((p) =>
      matchesSectionName(p.section_name, sectionName)
    );
  }

  return targetStudents.map((p, idx) => {
    const initials =
      p.full_name
        .split(/\s+/)
        .map((w) => w[0])
        .slice(0, 2)
        .join("")
        .toUpperCase() || "ST";
    const sectionLabel = p.section_name
      ? normalizeAttendanceSection(p.section_name)
      : "Section A";
    return {
      id: p.id,
      name: p.full_name,
      studentId: p.student_id || `STU-${String(idx + 1).padStart(4, "0")}`,
      avatarText: initials,
      avatarBg: idx % 2 === 0 ? "bg-brand/20" : "bg-surface-2",
      avatarTextCol: idx % 2 === 0 ? "text-brand" : "text-fg",
      rankBadge: p.semester_name ? `${sectionLabel} • ${p.semester_name}` : sectionLabel,
      checkInTime: "--:--:--",
      checkInMethod: "--",
      status: "unscanned",
    };
  });
}

/**
 * Get roster from keyed storage or initialize with live Supabase students (or demo default)
 */
export function getRoster(
  sessionKey?: string,
  departmentId?: string | null,
  courseCode?: string | null,
  sectionName?: string | null
): StudentRosterRecord[] {
  const isLive = supabaseSyncBridge.isLive();
  if (typeof window === "undefined") {
    return isLive ? [] : DEFAULT_INITIAL_ROSTER;
  }

  const map = readSessionsMap();
  const targetKey = resolveEntryKey(map, sessionKey);
  const stored = targetKey ? map[targetKey]?.roster : undefined;

  if (Array.isArray(stored) && stored.length > 0) {
    const hasDemoLeak =
      isLive &&
      stored.some((r) => r.studentId === CANONICAL_STUDENT.studentId) &&
      !adminService.getProfiles().some((p) => p.student_id === CANONICAL_STUDENT.studentId);
    if (!hasDemoLeak) return stored;
  }

  const sessionDept =
    departmentId ?? (targetKey ? map[targetKey]?.session?.departmentId : undefined);
  const sessionCourse =
    courseCode ?? (targetKey ? map[targetKey]?.session?.courseCode : undefined);
  const sessionSection =
    sectionName ?? (targetKey ? map[targetKey]?.session?.section : undefined);
  const liveRoster = buildLiveRosterFromProfiles(
    sessionDept,
    sessionCourse,
    sessionSection
  );
  if (liveRoster.length > 0 && targetKey && map[targetKey]) {
    map[targetKey] = {
      ...map[targetKey],
      roster: liveRoster,
      updatedAt: Date.now(),
    };
    writeSessionsMap(map);
  }
  return liveRoster;
}

/**
 * Save roster into keyed map (and Supabase in Live Mode)
 */
export async function saveRoster(
  roster: StudentRosterRecord[],
  sessionKey?: string,
  options?: { skipRemoteSync?: boolean }
): Promise<boolean> {
  if (typeof window === "undefined") return false;
  const map = readSessionsMap();
  const targetKey = resolveEntryKey(map, sessionKey);
  if (!targetKey) return false;

  const existingSession = map[targetKey]?.session || getActiveSession(targetKey);
  map[targetKey] = {
    session: { ...existingSession, dbSessionId: targetKey },
    roster,
    updatedAt: Date.now(),
  };
  writeSessionsMap(map);

  if (supabaseSyncBridge.isLive() && !options?.skipRemoteSync) {
    return await supabaseSyncBridge.upsertActiveAttendanceSession(
      map[targetKey].session,
      roster
    );
  }
  return true;
}

function mergeRecordsIntoRoster(
  baseRoster: StudentRosterRecord[],
  records: SyncAttendanceRecordRow[]
): StudentRosterRecord[] {
  if (records.length === 0) return baseRoster;
  const merged = [...baseRoster];

  for (const rec of records) {
    const normalizedStatus: AttendanceStatus =
      rec.status === "present" ||
      rec.status === "late" ||
      rec.status === "absent" ||
      rec.status === "excused" ||
      rec.status === "unscanned"
        ? rec.status
        : "unscanned";
    const idx = merged.findIndex(
      (r) =>
        r.id === rec.studentProfileId ||
        (rec.studentId && r.studentId.toLowerCase() === rec.studentId.toLowerCase())
    );
    if (idx >= 0) {
      merged[idx] = {
        ...merged[idx],
        status: normalizedStatus,
        checkInTime: rec.checkInTime || merged[idx].checkInTime,
        checkInMethod: rec.checkInMethod || merged[idx].checkInMethod,
      };
    } else {
      const displayName = rec.studentName || "Student";
      const initials =
        displayName
          .split(/\s+/)
          .map((w) => w[0])
          .slice(0, 2)
          .join("")
          .toUpperCase() || "ST";
      merged.push({
        id: rec.studentProfileId,
        name: displayName,
        studentId: rec.studentId || rec.studentProfileId,
        avatarText: initials,
        avatarBg: "bg-brand/20",
        avatarTextCol: "text-brand",
        rankBadge: normalizeAttendanceSection(rec.section),
        checkInTime: rec.checkInTime || "--:--:--",
        checkInMethod: rec.checkInMethod || "--",
        status: normalizedStatus,
      });
    }
  }
  return merged;
}

/**
 * Hydrate live attendance session & roster from Supabase Postgres (merging attendance_records)
 */
export async function hydrateAttendanceFromSupabase(sessionKey?: string): Promise<{
  session: ActiveAttendanceSession;
  roster: StudentRosterRecord[];
} | null> {
  if (typeof window === "undefined" || !supabaseSyncBridge.isLive()) return null;
  const remote = await supabaseSyncBridge.fetchActiveAttendanceSession(sessionKey);
  if (!remote) return null;

  const targetKey =
    remote.dbSessionId ||
    remote.session.dbSessionId ||
    sessionKey ||
    buildAttendanceSessionKey(remote.session.courseCode, remote.session.section);

  const session: ActiveAttendanceSession = {
    ...remote.session,
    dbSessionId: targetKey,
  };

  const remoteRoster = (remote.roster as StudentRosterRecord[]) || [];
  const baseRoster =
    remoteRoster.length > 0
      ? remoteRoster
      : buildLiveRosterFromProfiles(
          session.departmentId,
          session.courseCode,
          session.section
        );

  const records = await supabaseSyncBridge.fetchAttendanceRecords({
    sessionId: targetKey,
  });
  const mergedRoster = mergeRecordsIntoRoster(baseRoster, records);

  const map = readSessionsMap();
  map[targetKey] = {
    session,
    roster: mergedRoster,
    updatedAt: Date.now(),
  };
  writeSessionsMap(map);
  if (!sessionKey || sessionKey === targetKey) {
    setActiveSessionKey(targetKey);
  }

  return { session, roster: mergedRoster };
}

/**
 * Rotate session token (Called by teacher interval)
 */
export function rotateToken(sessionKey?: string): ActiveAttendanceSession {
  const current = getActiveSession(sessionKey);
  const nextRotation = current.rotationCount + 1;
  const shortSection = extractShortSectionCode(current.section);
  const newToken = generateToken(current.courseCode, shortSection, nextRotation);

  // Keep up to 3 previous tokens for a 45s grace period against network lag
  const updatedValidTokens = [newToken, ...current.validTokens.slice(0, 2)];

  const updated: ActiveAttendanceSession = {
    ...current,
    dbSessionId:
      current.dbSessionId ||
      sessionKey ||
      buildAttendanceSessionKey(current.courseCode, current.section),
    rotationCount: nextRotation,
    currentToken: newToken,
    validTokens: updatedValidTokens,
    expiresAt: Date.now() + 90 * 60 * 1000,
  };

  void saveActiveSession(updated, undefined, { skipRemoteSync: true });
  if (supabaseSyncBridge.isLive() && updated.dbSessionId) {
    void supabaseSyncBridge.updateAttendanceSessionToken({
      sessionKey: updated.dbSessionId,
      currentToken: updated.currentToken,
      validTokens: updated.validTokens,
      rotationCount: updated.rotationCount,
      expiresAt: updated.expiresAt,
      isRotating: updated.isRotating,
      isLive: updated.isLive,
    });
  }
  broadcastAttendanceEvent({
    type: "TOKEN_ROTATED",
    session: updated,
    timestamp: Date.now(),
  });

  return updated;
}

/**
 * Validate a student's scanned QR token or 6-digit PIN locally (Demo Mode)
 */
export function validateCheckInToken(
  tokenOrPin: string,
  method: "QR" | "PIN",
  sessionKey?: string
): { valid: boolean; error?: string; session: ActiveAttendanceSession } {
  const session = getActiveSession(sessionKey);

  if (!session.isLive) {
    return { valid: false, error: "The attendance session has ended.", session };
  }

  if (method === "PIN") {
    const cleanPin = tokenOrPin.trim();
    if (cleanPin === session.currentPin) {
      return { valid: true, session };
    }
    return { valid: false, error: "Invalid 6-digit session PIN.", session };
  }

  const cleanToken = tokenOrPin.trim();
  const isDirectMatch = session.currentToken === cleanToken;
  const isGraceMatch = session.validTokens.includes(cleanToken);

  let isJsonMatch = false;
  try {
    if (cleanToken.startsWith("{") && cleanToken.endsWith("}")) {
      const parsed = JSON.parse(cleanToken);
      if (parsed.token && session.validTokens.includes(parsed.token)) {
        isJsonMatch = true;
      }
    }
  } catch {}

  if (isDirectMatch || isGraceMatch || isJsonMatch) {
    return { valid: true, session };
  }

  return {
    valid: false,
    error: "Token has expired or rotated. Please scan the current QR code on the projector.",
    session,
  };
}

/**
 * Record local student check-in (Demo Mode / offline fallback)
 */
export function recordCheckIn(payload: CheckInPayload): {
  success: boolean;
  student?: StudentRosterRecord;
  error?: string;
} {
  const targetKey = payload.sessionKey || payload.sessionId;
  const verification = validateCheckInToken(
    payload.method === "PIN" ? payload.pin || "" : payload.token || "",
    payload.method,
    targetKey
  );

  if (!verification.valid) {
    return { success: false, error: verification.error };
  }

  const resolvedKey =
    verification.session.dbSessionId ||
    targetKey ||
    buildAttendanceSessionKey(verification.session.courseCode, verification.session.section);

  const roster = getRoster(resolvedKey);
  const now = new Date();
  const timeFormatted = now.toLocaleTimeString([], {
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  });

  let targetStudent = roster.find(
    (s) =>
      s.studentId === payload.studentId ||
      s.name.toLowerCase() === payload.name.toLowerCase()
  );

  let updatedRoster: StudentRosterRecord[];

  if (targetStudent) {
    targetStudent = {
      ...targetStudent,
      status: "present",
      checkInTime: timeFormatted,
      checkInMethod: payload.method,
    };
    updatedRoster = roster.map((s) =>
      s.id === targetStudent!.id ? targetStudent! : s
    );
  } else {
    const initials = payload.name
      .split(" ")
      .map((p) => p[0])
      .join("")
      .substring(0, 2)
      .toUpperCase();

    targetStudent = {
      id: `stud-${Date.now()}`,
      name: payload.name,
      studentId: payload.studentId,
      avatarText: initials || "ST",
      avatarBg: "bg-brand/20",
      avatarTextCol: "text-brand",
      rankBadge: normalizeAttendanceSection(verification.session.section),
      checkInTime: timeFormatted,
      checkInMethod: payload.method,
      status: "present",
    };
    updatedRoster = [targetStudent, ...roster];
  }

  void saveRoster(updatedRoster, resolvedKey);

  broadcastAttendanceEvent({
    type: "STUDENT_CHECKED_IN",
    student: targetStudent,
    roster: updatedRoster,
    session: verification.session,
    timestamp: Date.now(),
  });

  return { success: true, student: targetStudent };
}

/**
 * Submit student check-in:
 * - Live Mode: invokes `public.submit_attendance_checkin` RPC & hydrates session/roster
 * - Demo Mode: delegates to local `recordCheckIn`
 */
export async function submitStudentCheckIn(payload: CheckInPayload): Promise<{
  success: boolean;
  student?: StudentRosterRecord;
  session?: ActiveAttendanceSession;
  error?: string;
}> {
  if (!supabaseSyncBridge.isLive()) {
    const res = recordCheckIn(payload);
    return {
      ...res,
      session: getActiveSession(payload.sessionKey || payload.sessionId),
    };
  }

  const fallbackSession = getActiveSession(payload.sessionKey);
  let targetKey =
    payload.sessionKey?.trim() ||
    fallbackSession.dbSessionId ||
    buildAttendanceSessionKey(fallbackSession.courseCode, fallbackSession.section);

  if (!payload.sessionKey?.trim() || !targetKey || targetKey.startsWith("SESSION::")) {
    try {
      const liveRows = await supabaseSyncBridge.fetchLiveAttendanceSessions();
      const cleanPin = (payload.pin || "").trim();
      const rawToken = (payload.token || "").trim();
      const extractedToken = (() => {
        if (rawToken.startsWith("{") && rawToken.endsWith("}")) {
          try {
            const parsed = JSON.parse(rawToken) as { token?: string };
            if (parsed.token) return String(parsed.token).trim();
          } catch {
            // ignore
          }
        }
        return rawToken;
      })();
      const matched = liveRows.find((r) => {
        if (!r.session.isLive) return false;
        if (cleanPin && String(r.session.currentPin || "").trim() === cleanPin) {
          return true;
        }
        if (extractedToken) {
          if (String(r.session.currentToken || "").trim() === extractedToken) {
            return true;
          }
          if (
            Array.isArray(r.session.validTokens) &&
            r.session.validTokens.some((t) => String(t).trim() === extractedToken)
          ) {
            return true;
          }
          if (extractedToken.startsWith("UNICAMPUS:")) {
            const parts = extractedToken.split(":");
            if (parts.length >= 2) {
              const coursePart = parts[1].trim().toUpperCase();
              if (r.session.courseCode.trim().toUpperCase() === coursePart) {
                return true;
              }
            }
          }
        }
        return false;
      });
      if (matched?.dbSessionId) {
        targetKey = matched.dbSessionId;
        const profiles = adminService.getProfiles();
        const studentProfile = profiles.find(
          (p) =>
            (payload.studentId &&
              p.student_id?.trim().toLowerCase() === payload.studentId.trim().toLowerCase()) ||
            (payload.name && p.full_name.trim().toLowerCase() === payload.name.trim().toLowerCase())
        );
        const subjects = adminService.getSubjects();
        if (studentProfile) {
          const check = checkStudentSessionEnrollment({
            student: {
              id: studentProfile.id,
              studentId: studentProfile.student_id,
              departmentId: studentProfile.department_id,
              semesterId: studentProfile.semester_id,
              sectionName: studentProfile.section_name,
              role: studentProfile.role,
            },
            session: {
              courseCode: matched.session.courseCode,
              section: matched.session.section,
              departmentId: matched.session.departmentId,
              isLive: matched.session.isLive,
              expiresAt: matched.session.expiresAt,
            },
            subjects,
            advisingSubmissions: advisingService.getSubmissions().map((sub) => ({
              studentProfileId: sub.studentProfileId,
              studentId: sub.studentId,
              status: sub.status,
              selectedCourses: (sub.items || []).map((item) => ({
                code: item.courseCode,
              })),
            })),
          });
          if (!check.allowed) {
            return {
              success: false,
              error: check.error || "You are not enrolled in this subject or section.",
            };
          }
        }
      }
    } catch {
      // fall through to existing targetKey
    }
  }

  const rpcRes = await supabaseSyncBridge.submitAttendanceCheckIn({
    sessionKey: targetKey,
    token: payload.method === "QR" ? payload.token : undefined,
    pin: payload.method === "PIN" ? payload.pin : undefined,
  });

  if (!rpcRes.success) {
    return {
      success: false,
      error: rpcRes.error || "Attendance verification failed.",
    };
  }

  const resolvedSessionId = rpcRes.sessionId || targetKey;
  const hydrated = await hydrateAttendanceFromSupabase(resolvedSessionId);
  const activeSession = hydrated?.session || getActiveSession(resolvedSessionId);
  const roster = hydrated?.roster || getRoster(resolvedSessionId);

  const matchedStudent =
    roster.find(
      (s) =>
        (rpcRes.studentId && s.studentId === rpcRes.studentId) ||
        s.studentId === payload.studentId ||
        s.name.toLowerCase() === (rpcRes.studentName || payload.name).toLowerCase()
    ) || {
      id: payload.studentId || "live-student",
      name: rpcRes.studentName || payload.name,
      studentId: rpcRes.studentId || payload.studentId,
      avatarText: (rpcRes.studentName || payload.name)
        .split(/\s+/)
        .map((w) => w[0])
        .slice(0, 2)
        .join("")
        .toUpperCase() || "ST",
      avatarBg: "bg-brand/20",
      avatarTextCol: "text-brand",
      rankBadge: normalizeAttendanceSection(activeSession.section),
      checkInTime: rpcRes.checkInTime || new Date().toLocaleTimeString(),
      checkInMethod: rpcRes.method || payload.method,
      status: "present" as const,
    };

  broadcastAttendanceEvent({
    type: "STUDENT_CHECKED_IN",
    student: matchedStudent,
    roster,
    session: activeSession,
    timestamp: Date.now(),
  });

  return {
    success: true,
    student: matchedStudent,
    session: activeSession,
  };
}

/**
 * Subscribe to attendance events (BroadcastChannel, custom events, localStorage, Supabase Realtime)
 */
export function subscribeToAttendance(
  callback: (event: AttendanceEvent) => void,
  options?: { sessionKey?: string }
): () => void {
  const channel = getChannel();
  const targetSessionKey = options?.sessionKey?.trim();

  const matchesSession = (event: AttendanceEvent): boolean => {
    if (!targetSessionKey || !event.session?.dbSessionId) return true;
    return event.session.dbSessionId === targetSessionKey;
  };

  const handleChannelMsg = (e: MessageEvent) => {
    if (e.data && e.data.type && matchesSession(e.data as AttendanceEvent)) {
      callback(e.data as AttendanceEvent);
    }
  };

  const handleCustomEvent = (e: Event) => {
    const detail = (e as CustomEvent).detail as AttendanceEvent | undefined;
    if (detail && detail.type && matchesSession(detail)) {
      callback(detail);
    }
  };

  const handleStorageEvent = (e: StorageEvent) => {
    if (e.key === STORAGE_SESSIONS_MAP_KEY && e.newValue) {
      try {
        const parsedMap = JSON.parse(e.newValue) as Record<
          string,
          StoredAttendanceEntry
        >;
        const key = resolveEntryKey(parsedMap, targetSessionKey);
        const entry = key ? parsedMap[key] : undefined;
        if (!entry) return;
        callback({
          type: "SESSION_UPDATE",
          session: entry.session,
          roster: entry.roster,
          timestamp: Date.now(),
        });
        callback({
          type: "STATUS_CHANGED",
          session: entry.session,
          roster: entry.roster,
          timestamp: Date.now(),
        });
      } catch {}
    }
  };

  if (channel) {
    channel.addEventListener("message", handleChannelMsg);
  }
  if (typeof window !== "undefined") {
    window.addEventListener("unicampus:attendance", handleCustomEvent);
    window.addEventListener("storage", handleStorageEvent);
  }

  let realtimeChannel: ReturnType<
    NonNullable<ReturnType<typeof getSupabaseClient>>["channel"]
  > | null = null;

  if (typeof window !== "undefined" && supabaseSyncBridge.isLive()) {
    const client = getSupabaseClient();
    if (client) {
      const handleRemoteChange = () => {
        void hydrateAttendanceFromSupabase(targetSessionKey).then((res) => {
          if (!res) return;
          callback({
            type: "SESSION_UPDATE",
            session: res.session,
            roster: res.roster,
            timestamp: Date.now(),
          });
          callback({
            type: "STATUS_CHANGED",
            roster: res.roster,
            session: res.session,
            timestamp: Date.now(),
          });
        });
      };

      const channelBuilder = client.channel(
        `unicampus-attendance-live-${Date.now()}-${Math.random()
          .toString(36)
          .slice(2, 7)}`
      );

      channelBuilder.on(
        "postgres_changes",
        targetSessionKey
          ? {
              event: "*",
              schema: "public",
              table: "attendance_sessions",
              filter: `id=eq.${targetSessionKey}`,
            }
          : { event: "*", schema: "public", table: "attendance_sessions" },
        handleRemoteChange
      );

      channelBuilder.on(
        "postgres_changes",
        targetSessionKey
          ? {
              event: "*",
              schema: "public",
              table: "attendance_records",
              filter: `session_id=eq.${targetSessionKey}`,
            }
          : { event: "*", schema: "public", table: "attendance_records" },
        handleRemoteChange
      );

      realtimeChannel = channelBuilder.subscribe();
    }
  }

  return () => {
    if (channel) {
      channel.removeEventListener("message", handleChannelMsg);
    }
    if (typeof window !== "undefined") {
      window.removeEventListener("unicampus:attendance", handleCustomEvent);
      window.removeEventListener("storage", handleStorageEvent);
    }
    if (realtimeChannel) {
      const client = getSupabaseClient();
      if (client) void client.removeChannel(realtimeChannel);
    }
  };
}

export interface CourseAttendanceBreakdown {
  courseCode: string;
  courseTitle: string;
  totalClasses: number;
  attendedClasses: number;
  absentClasses: number;
  pct: number;
}

export interface StudentAttendanceSummary {
  totalClasses: number;
  attendedClasses: number;
  overallPct: number | null;
  byCourse: Record<string, CourseAttendanceBreakdown>;
}

/**
 * Pure aggregation helper over attendance_records rows:
 * ignores `unscanned`, treats `present | late | excused` as attended.
 */
export function computeAttendanceSummary(
  records: SyncAttendanceRecordRow[]
): StudentAttendanceSummary {
  const byCourse: Record<string, CourseAttendanceBreakdown> = {};
  let totalClasses = 0;
  let attendedClasses = 0;

  for (const rec of records) {
    if (rec.status === "unscanned") continue;
    const code = (rec.courseCode || "").trim().toUpperCase();
    if (!code) continue;

    const attended =
      rec.status === "present" || rec.status === "late" || rec.status === "excused";

    if (!byCourse[code]) {
      byCourse[code] = {
        courseCode: code,
        courseTitle: rec.courseTitle || code,
        totalClasses: 0,
        attendedClasses: 0,
        absentClasses: 0,
        pct: 0,
      };
    } else if (!byCourse[code].courseTitle && rec.courseTitle) {
      byCourse[code].courseTitle = rec.courseTitle;
    }

    byCourse[code].totalClasses += 1;
    if (attended) {
      byCourse[code].attendedClasses += 1;
      attendedClasses += 1;
    } else {
      byCourse[code].absentClasses += 1;
    }
    totalClasses += 1;
  }

  for (const entry of Object.values(byCourse)) {
    entry.pct =
      entry.totalClasses > 0
        ? Math.round((entry.attendedClasses / entry.totalClasses) * 100)
        : 0;
  }

  return {
    totalClasses,
    attendedClasses,
    overallPct:
      totalClasses > 0
        ? Number(((attendedClasses / totalClasses) * 100).toFixed(1))
        : null,
    byCourse,
  };
}

/**
 * Fetch & compute real historical attendance summary for a student from `attendance_records`
 */
export async function fetchStudentAttendanceSummary(params: {
  studentProfileId?: string;
  studentId?: string;
}): Promise<StudentAttendanceSummary> {
  if (!supabaseSyncBridge.isLive()) {
    if (typeof window === "undefined") {
      return {
        totalClasses: 0,
        attendedClasses: 0,
        overallPct: null,
        byCourse: {},
      };
    }
    const map = readSessionsMap();
    const targetProfileId = params.studentProfileId?.trim();
    const targetStudentId = params.studentId?.trim().toLowerCase();
    const localRecords: SyncAttendanceRecordRow[] = [];
    for (const [entryKey, entry] of Object.entries(map)) {
      const roster = Array.isArray(entry?.roster) ? entry.roster : [];
      const sess = entry?.session;
      if (!sess) continue;
      for (const rec of roster) {
        const matchesProfile = Boolean(targetProfileId && rec.id === targetProfileId);
        const matchesStudentId = Boolean(
          targetStudentId &&
            rec.studentId &&
            rec.studentId.trim().toLowerCase() === targetStudentId
        );
        if (!matchesProfile && !matchesStudentId) continue;
        localRecords.push({
          id: `${entryKey}:${rec.id}`,
          sessionId: sess.dbSessionId || entryKey,
          courseCode: sess.courseCode,
          courseTitle: sess.courseName,
          section: sess.section,
          dateStr: sess.dateStr,
          attendanceDate: sess.dateStr,
          studentProfileId: rec.id,
          studentId: rec.studentId,
          studentName: rec.name,
          status: rec.status,
          checkInMethod: rec.checkInMethod,
          checkInTime: rec.checkInTime,
          checkedInAt: sess.dateStr,
        });
      }
    }
    return computeAttendanceSummary(localRecords);
  }
  const records = await supabaseSyncBridge.fetchAttendanceRecords({
    studentProfileId: params.studentProfileId,
    studentId: params.studentId,
    limit: 1000,
  });
  return computeAttendanceSummary(records);
}

export interface AttendanceAlertItem {
  courseCode: string;
  courseName: string;
  section: string;
  departmentId: string;
  averageAttendance: number;
  lowAttendanceCount: number;
  atRiskStudents: string[];
}

export function getAttendanceAlerts(_departmentId?: string): AttendanceAlertItem[] {
  void _departmentId;
  return [];
}

/**
 * Fetch real <75% attendance alerts aggregated from `attendance_records` in Live Mode
 * (falls back to Demo alerts when Supabase is not configured).
 */
export async function fetchAttendanceAlerts(
  departmentId?: string
): Promise<AttendanceAlertItem[]> {
  if (!supabaseSyncBridge.isLive()) {
    return getAttendanceAlerts(departmentId);
  }

  const scopedDeptId =
    departmentId && departmentId !== "all" ? departmentId : undefined;
  const records = await supabaseSyncBridge.fetchAttendanceRecords({
    departmentId: scopedDeptId,
    limit: 2000,
  });

  if (records.length === 0) return [];

  const subjectsByCode = new Map(
    adminService.getSubjects().map((s) => [s.code.trim().toUpperCase(), s])
  );

  interface GroupAgg {
    courseCode: string;
    courseName: string;
    section: string;
    departmentId: string;
    total: number;
    attended: number;
    students: Map<string, { name: string; total: number; attended: number }>;
  }

  const groups = new Map<string, GroupAgg>();

  for (const rec of records) {
    if (rec.status === "unscanned") continue;
    const courseCode = (rec.courseCode || "").trim().toUpperCase();
    if (!courseCode) continue;
    const section = normalizeAttendanceSection(rec.section);
    const groupKey = `${courseCode}::${section}`;
    const subjectMeta = subjectsByCode.get(courseCode);

    let group = groups.get(groupKey);
    if (!group) {
      group = {
        courseCode,
        courseName: rec.courseTitle || subjectMeta?.title || courseCode,
        section,
        departmentId: rec.departmentId || subjectMeta?.department_id || "",
        total: 0,
        attended: 0,
        students: new Map(),
      };
      groups.set(groupKey, group);
    }

    const isAttended =
      rec.status === "present" || rec.status === "late" || rec.status === "excused";
    group.total += 1;
    if (isAttended) group.attended += 1;

    const studentKey = rec.studentProfileId || rec.studentId || rec.studentName || "";
    if (studentKey) {
      const existingStudent = group.students.get(studentKey) || {
        name: rec.studentName || rec.studentId || "Student",
        total: 0,
        attended: 0,
      };
      existingStudent.total += 1;
      if (isAttended) existingStudent.attended += 1;
      group.students.set(studentKey, existingStudent);
    }
  }

  const alerts: AttendanceAlertItem[] = [];
  for (const group of groups.values()) {
    if (group.total === 0) continue;
    const avg = Number(((group.attended / group.total) * 100).toFixed(1));
    const atRiskStudents: string[] = [];
    for (const stu of group.students.values()) {
      if (stu.total >= 1 && (stu.attended / stu.total) * 100 < 75) {
        atRiskStudents.push(stu.name);
      }
    }

    if (avg < 75 || atRiskStudents.length > 0) {
      alerts.push({
        courseCode: group.courseCode,
        courseName: group.courseName,
        section: group.section,
        departmentId: group.departmentId,
        averageAttendance: avg,
        lowAttendanceCount: atRiskStudents.length,
        atRiskStudents,
      });
    }
  }

  return alerts.sort((a, b) => a.averageAttendance - b.averageAttendance);
}

// ============================================================================
// Smart Teacher Section <-> Subject Auto-Selection Helpers
// ============================================================================

export interface TeacherAssignedSlot {
  courseCode: string;
  courseTitle: string;
  section: string;
  semesterName: string;
  departmentName: string;
  room: string;
  dayOfWeek: number | null;
  startTime: string | null;
  endTime: string | null;
}

function parseSlotTimeMinutes(raw?: string | null): number | null {
  if (!raw) return null;
  const clean = raw.trim().toUpperCase();
  const m12 = clean.match(/^(\d{1,2}):(\d{2})\s*(AM|PM)$/);
  if (m12) {
    let h = parseInt(m12[1], 10);
    const min = parseInt(m12[2], 10);
    if (m12[3] === "PM" && h !== 12) h += 12;
    if (m12[3] === "AM" && h === 12) h = 0;
    return h * 60 + min;
  }
  const m24 = clean.match(/^(\d{1,2}):(\d{2})$/);
  if (m24) {
    return parseInt(m24[1], 10) * 60 + parseInt(m24[2], 10);
  }
  return null;
}

export function resolveTeacherAssignedSlots(params: {
  routines: ReadonlyArray<{
    subject_code: string;
    subject_title?: string | null;
    section?: string | null;
    semester_name?: string | null;
    department_name?: string | null;
    room?: string | null;
    teacher_id?: string | null;
    teacher_name?: string | null;
    day_of_week?: number | null;
    start_time?: string | null;
    end_time?: string | null;
  }>;
  subjects: ReadonlyArray<{
    code: string;
    title: string;
    department_id?: string | null;
    assigned_teacher_id?: string | null;
    assigned_teacher_name?: string | null;
  }>;
  teacherId?: string | null;
  teacherName?: string | null;
  departmentId?: string | null;
}): TeacherAssignedSlot[] {
  const tid = (params.teacherId || "").trim();
  const tName = (params.teacherName || "").trim().toLowerCase();
  const slots: TeacherAssignedSlot[] = [];

  const matchedRoutines = params.routines.filter((r) => {
    if (tid && r.teacher_id && r.teacher_id.trim() === tid) return true;
    if (tName && r.teacher_name && r.teacher_name.trim().toLowerCase() === tName) {
      return true;
    }
    return false;
  });

  for (const r of matchedRoutines) {
    const code = (r.subject_code || "").trim().toUpperCase();
    if (!code) continue;
    slots.push({
      courseCode: code,
      courseTitle: (r.subject_title || code).trim(),
      section: normalizeAttendanceSection(r.section || "Section A"),
      semesterName: (r.semester_name || "").trim(),
      departmentName: (r.department_name || "").trim(),
      room: (r.room || "Classroom").trim(),
      dayOfWeek:
        typeof r.day_of_week === "number" && r.day_of_week >= 0 && r.day_of_week <= 6
          ? r.day_of_week
          : null,
      startTime: r.start_time || null,
      endTime: r.end_time || null,
    });
  }

  const assignedSubjects = params.subjects.filter((s) => {
    if (tid && s.assigned_teacher_id && s.assigned_teacher_id.trim() === tid) {
      return true;
    }
    if (
      tName &&
      s.assigned_teacher_name &&
      s.assigned_teacher_name.trim().toLowerCase() === tName
    ) {
      return true;
    }
    return false;
  });

  const existingCodes = new Set(slots.map((s) => s.courseCode.toUpperCase()));
  for (const s of assignedSubjects) {
    const code = (s.code || "").trim().toUpperCase();
    if (!code || existingCodes.has(code)) continue;
    slots.push({
      courseCode: code,
      courseTitle: (s.title || code).trim(),
      section: "Section A",
      semesterName: "",
      departmentName: "",
      room: "Classroom",
      dayOfWeek: null,
      startTime: null,
      endTime: null,
    });
  }

  return slots;
}

export function isRoutineSlotLiveNow(
  slot: {
    day_of_week: number;
    start_time?: string | null;
    end_time?: string | null;
  },
  now: Date = new Date()
): boolean {
  if (slot.day_of_week !== now.getDay()) return false;
  const start = parseSlotTimeMinutes(slot.start_time);
  const end = parseSlotTimeMinutes(slot.end_time);
  if (start === null || end === null || end <= start) return false;
  const nowMinutes = now.getHours() * 60 + now.getMinutes();
  return nowMinutes >= start && nowMinutes <= end;
}

export function checkStudentSessionEnrollment(params: {
  student: {
    id?: string | null;
    studentId?: string | null;
    departmentId?: string | null;
    semesterId?: string | null;
    sectionName?: string | null;
    role?: string | null;
  };
  session: {
    courseCode: string;
    section?: string | null;
    departmentId?: string | null;
    isLive?: boolean;
    expiresAt?: number;
  };
  subjects?: ReadonlyArray<{
    code: string;
    department_id?: string | null;
    semester_id?: string | null;
  }>;
  advisingSubmissions?: ReadonlyArray<{
    studentProfileId?: string | null;
    studentId?: string | null;
    status?: string | null;
    selectedCourses?: ReadonlyArray<string | { code?: string; course_code?: string }>;
  }>;
  nowMs?: number;
}): { allowed: boolean; error?: string } {
  const { student, session, subjects = [], advisingSubmissions = [] } = params;
  const nowMs = params.nowMs ?? Date.now();

  if (session.isLive === false) {
    return {
      allowed: false,
      error: "This attendance session is no longer live.",
    };
  }
  if (
    typeof session.expiresAt === "number" &&
    session.expiresAt > 0 &&
    session.expiresAt + 30000 < nowMs
  ) {
    return {
      allowed: false,
      error: "This attendance QR session has ended or expired.",
    };
  }

  const role = (student.role || "student").trim().toLowerCase();
  if (role !== "student") return { allowed: true };

  const normCourse = normalizeCourseCode(session.courseCode || "");
  if (!normCourse) {
    return { allowed: false, error: "Invalid course code on attendance session." };
  }

  const studentPid = (student.id || "").trim();
  const studentSid = (student.studentId || "").trim().toLowerCase();

  // (a) Check approved/submitted advising submissions containing this course
  const enrolledByAdvising = advisingSubmissions.some((sub) => {
    const status = (sub.status || "").trim().toLowerCase();
    if (status !== "submitted" && status !== "approved") return false;
    const matchesStudent =
      (studentPid && sub.studentProfileId && sub.studentProfileId.trim() === studentPid) ||
      (studentSid && sub.studentId && sub.studentId.trim().toLowerCase() === studentSid);
    if (!matchesStudent) return false;
    const courses = sub.selectedCourses || [];
    return courses.some((c) => {
      const code =
        typeof c === "string"
          ? c
          : c?.code || c?.course_code || "";
      return normalizeCourseCode(code) === normCourse;
    });
  });

  if (enrolledByAdvising) return { allowed: true };

  // Defer to server RPC if local subject catalog is empty (cold offline start)
  if (subjects.length === 0) {
    return { allowed: true };
  }

  // (b) Closed-credit curriculum match (department + semester + section when present)
  const matchedSubject = subjects.find((subj) => {
    if (normalizeCourseCode(subj.code || "") !== normCourse) return false;
    if (
      session.departmentId &&
      subj.department_id &&
      subj.department_id !== session.departmentId
    ) {
      return false;
    }
    return true;
  });

  if (!matchedSubject) {
    return {
      allowed: false,
      error: "You are not enrolled in this subject or section.",
    };
  }

  const sameDept =
    Boolean(student.departmentId) &&
    Boolean(matchedSubject.department_id) &&
    student.departmentId === matchedSubject.department_id;
  const sameSemester =
    !matchedSubject.semester_id ||
    !student.semesterId ||
    matchedSubject.semester_id === student.semesterId;

  const normalizeSecSlug = (val?: string | null) =>
    (val || "")
      .trim()
      .toLowerCase()
      .replace(/^section\s+/i, "")
      .replace(/[^a-z0-9]+/g, "");
  const sessionSec = normalizeSecSlug(session.section);
  const studentSec = normalizeSecSlug(student.sectionName);
  const sameSection =
    !sessionSec ||
    sessionSec === "all" ||
    sessionSec === "gen" ||
    sessionSec === "general" ||
    sessionSec === "combined" ||
    !studentSec ||
    studentSec === sessionSec;

  if (sameDept && sameSemester && sameSection) {
    return { allowed: true };
  }

  return {
    allowed: false,
    error: "You are not enrolled in this subject or section.",
  };
}

export function pickLiveOrNextTeachingSlot(
  slots: ReadonlyArray<TeacherAssignedSlot>,
  now: Date = new Date()
): { slot: TeacherAssignedSlot | null; isLive: boolean } {
  if (slots.length === 0) return { slot: null, isLive: false };
  const todayDow = now.getDay();
  const nowMin = now.getHours() * 60 + now.getMinutes();

  for (const slot of slots) {
    if (slot.dayOfWeek !== todayDow) continue;
    const start = parseSlotTimeMinutes(slot.startTime);
    const end = parseSlotTimeMinutes(slot.endTime);
    if (start !== null && end !== null && nowMin >= start - 15 && nowMin <= end) {
      return { slot, isLive: true };
    }
  }

  const upcomingToday = slots
    .filter((s) => {
      if (s.dayOfWeek !== todayDow) return false;
      const start = parseSlotTimeMinutes(s.startTime);
      return start !== null && start > nowMin;
    })
    .sort(
      (a, b) =>
        (parseSlotTimeMinutes(a.startTime) ?? 9999) -
        (parseSlotTimeMinutes(b.startTime) ?? 9999)
    );
  if (upcomingToday.length > 0) {
    return { slot: upcomingToday[0], isLive: false };
  }

  return { slot: slots[0], isLive: false };
}

export function resolveSelectionOnSectionChange(
  slots: ReadonlyArray<TeacherAssignedSlot>,
  nextSection: string,
  currentCourseCode: string,
  now: Date = new Date()
): { courseCode: string; section: string; autoMatched: boolean } {
  const normSec = normalizeAttendanceSection(nextSection);
  const inSection = slots.filter(
    (s) => normalizeAttendanceSection(s.section) === normSec
  );
  if (inSection.length === 0) {
    return {
      courseCode: currentCourseCode,
      section: normSec,
      autoMatched: false,
    };
  }
  const keepsCurrent = inSection.some(
    (s) => s.courseCode.toUpperCase() === currentCourseCode.trim().toUpperCase()
  );
  if (keepsCurrent) {
    return {
      courseCode: currentCourseCode,
      section: normSec,
      autoMatched: false,
    };
  }
  const best = pickLiveOrNextTeachingSlot(inSection, now).slot || inSection[0];
  return {
    courseCode: best.courseCode,
    section: normSec,
    autoMatched: true,
  };
}

export function resolveSelectionOnCourseChange(
  slots: ReadonlyArray<TeacherAssignedSlot>,
  nextCourseCode: string,
  currentSection: string,
  now: Date = new Date()
): { courseCode: string; section: string; autoMatched: boolean } {
  const normCourse = nextCourseCode.trim().toUpperCase();
  const normSec = normalizeAttendanceSection(currentSection);
  const forCourse = slots.filter(
    (s) => s.courseCode.toUpperCase() === normCourse
  );
  if (forCourse.length === 0) {
    return { courseCode: nextCourseCode, section: normSec, autoMatched: false };
  }
  const keepsSection = forCourse.some(
    (s) => normalizeAttendanceSection(s.section) === normSec
  );
  if (keepsSection) {
    return { courseCode: nextCourseCode, section: normSec, autoMatched: false };
  }
  const best = pickLiveOrNextTeachingSlot(forCourse, now).slot || forCourse[0];
  return {
    courseCode: nextCourseCode,
    section: normalizeAttendanceSection(best.section),
    autoMatched: true,
  };
}
