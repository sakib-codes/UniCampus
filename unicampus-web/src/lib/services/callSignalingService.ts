"use client";

import type { RealtimeChannel } from "@supabase/supabase-js";
import {
  isDoNotDisturbStatus,
  readCachedPresenceStatus,
} from "@/lib/presenceStatus";
import { getSupabaseClient } from "@/lib/supabase/client";
import {
  generateClientUuid,
  supabaseSyncBridge,
} from "@/lib/supabase/syncBridge";
import { callTonePlayer } from "@/lib/services/callTones";
import {
  encodeCallLog,
  type CallLogStatus,
} from "@/components/messages/callLogFormat";

export type CallPhase =
  | "idle"
  | "ringing_out"
  | "ringing_in"
  | "connecting"
  | "connected"
  | "ended";

export interface IncomingCallInvite {
  callId: string;
  threadId: string;
  callerId: string;
  callerName: string;
  withScreenShare?: boolean;
}

export interface CallSessionState {
  phase: CallPhase;
  callId: string | null;
  threadId: string | null;
  peerId: string | null;
  peerName: string;
  isIncoming: boolean;
  isMuted: boolean;
  isLocalScreenSharing: boolean;
  isRemoteScreenSharing: boolean;
  localScreenStream: MediaStream | null;
  remoteScreenStream: MediaStream | null;
  remoteAudioStream: MediaStream | null;
  error: string | null;
  incomingInvite: IncomingCallInvite | null;
}

type StateListener = (state: CallSessionState) => void;

interface CallSignalRow {
  id: string;
  call_id: string;
  thread_id: string;
  sender_id: string;
  sender_name: string;
  recipient_id: string;
  signal_type: string;
  payload: Record<string, unknown>;
  created_at: string;
}

const INITIAL_STATE: CallSessionState = {
  phase: "idle",
  callId: null,
  threadId: null,
  peerId: null,
  peerName: "",
  isIncoming: false,
  isMuted: false,
  isLocalScreenSharing: false,
  isRemoteScreenSharing: false,
  localScreenStream: null,
  remoteScreenStream: null,
  remoteAudioStream: null,
  error: null,
  incomingInvite: null,
};

/** Comma-separated list, e.g. `turn:a.example.com:80,turns:a.example.com:443?transport=tcp` */
const TURN_URLS = (process.env.NEXT_PUBLIC_TURN_URL || "")
  .split(",")
  .map((u) => u.trim())
  .filter((u) => u.startsWith("turn:") || u.startsWith("turns:"));
const TURN_USERNAME = process.env.NEXT_PUBLIC_TURN_USERNAME?.trim() || "";
const TURN_CREDENTIAL = process.env.NEXT_PUBLIC_TURN_CREDENTIAL?.trim() || "";
const HAS_TURN_RELAY =
  TURN_URLS.length > 0 &&
  TURN_USERNAME.length > 0 &&
  TURN_CREDENTIAL.length > 0;

/** Max wait for the callee to answer before auto-cancelling. */
const RING_TIMEOUT_MS = 45_000;
/** Max wait for ICE/DTLS to connect after the call is accepted. */
const CONNECT_TIMEOUT_MS = 30_000;
/** `disconnected` is often transient on mobile networks; allow it to recover. */
const DISCONNECT_GRACE_MS = 8_000;

const NO_RELAY_FAILURE_MESSAGE =
  "Could not connect audio because the network blocks direct calls. Configure a TURN relay server.";

export function buildIceServers(config?: {
  turnUrls?: string[];
  username?: string;
  credential?: string;
}): RTCIceServer[] {
  const urls = (config?.turnUrls ?? TURN_URLS)
    .map((u) => u.trim())
    .filter((u) => u.startsWith("turn:") || u.startsWith("turns:"));
  const username = (config?.username ?? TURN_USERNAME).trim();
  const credential = (config?.credential ?? TURN_CREDENTIAL).trim();

  const servers: RTCIceServer[] = [
    {
      urls: [
        "stun:stun.l.google.com:19302",
        "stun:stun1.l.google.com:19302",
        "stun:stun.relay.metered.ca:80",
      ],
    },
  ];
  if (urls.length > 0 && username.length > 0 && credential.length > 0) {
    servers.push({ urls, username, credential });
  }
  return servers;
}

/**
 * Cross-platform WebRTC Audio Call + Screen Share signaling service backed by
 * `public.call_signals` + Supabase `postgres_changes` Realtime (the same proven
 * pipeline powering `direct_messages` across Web and Mobile).
 */
class CallSignalingService {
  private state: CallSessionState = { ...INITIAL_STATE };
  private listeners = new Set<StateListener>();

  private currentUserId: string | null = null;
  private currentUserName = "UniCampus User";
  private readonly deviceId = generateClientUuid();
  private remoteDeviceId: string | null = null;
  private handledCallIds = new Set<string>();
  private signalChannel: RealtimeChannel | null = null;
  private processedSignalIds = new Set<string>();

  private pc: RTCPeerConnection | null = null;
  private localAudioStream: MediaStream | null = null;
  private localScreenStream: MediaStream | null = null;
  private screenSender: RTCRtpSender | null = null;
  private pendingIceCandidates: RTCIceCandidateInit[] = [];
  private connectedAt: number | null = null;
  private hadScreenShare = false;
  private loggedCallIds = new Set<string>();
  private remoteAudioEl: HTMLAudioElement | null = null;
  private pendingAutoScreenShare = false;
  /** Serializes realtime signal handling so ICE never races the offer/answer. */
  private signalQueue: Promise<void> = Promise.resolve();
  private ringTimer: ReturnType<typeof setTimeout> | null = null;
  private connectTimer: ReturnType<typeof setTimeout> | null = null;
  private disconnectTimer: ReturnType<typeof setTimeout> | null = null;
  private pollTimer: ReturnType<typeof setInterval> | null = null;
  private endedTimer: ReturnType<typeof setTimeout> | null = null;

  getState(): CallSessionState {
    return this.state;
  }

  subscribe(listener: StateListener): () => void {
    this.listeners.add(listener);
    listener(this.state);
    return () => {
      this.listeners.delete(listener);
    };
  }

  private setState(patch: Partial<CallSessionState>) {
    this.state = { ...this.state, ...patch };
    this.syncTones();
    for (const listener of this.listeners) {
      listener(this.state);
    }
  }

  private syncTones(): void {
    if (this.state.phase === "ringing_out") {
      callTonePlayer.play("ringback");
    } else if (this.state.phase === "ringing_in") {
      callTonePlayer.play("ringtone");
    } else {
      callTonePlayer.stop();
    }
  }

  private clearTimer(name: "ringTimer" | "connectTimer" | "disconnectTimer" | "endedTimer"): void {
    const t = this[name];
    if (t) clearTimeout(t);
    this[name] = null;
  }

  private clearPollTimer(): void {
    if (this.pollTimer) {
      clearInterval(this.pollTimer);
      this.pollTimer = null;
    }
  }

  dismissEndedState(): void {
    if (this.state.phase !== "ended") return;
    this.clearTimer("endedTimer");
    this.setState({ ...INITIAL_STATE });
  }

  private startOutgoingPoll(callId: string): void {
    this.clearPollTimer();
    this.pollTimer = setInterval(() => {
      if (this.state.callId !== callId || this.state.phase !== "ringing_out") {
        this.clearPollTimer();
        return;
      }
      const supabase = getSupabaseClient();
      const uid = this.currentUserId;
      if (!supabase || !uid) return;
      void (async () => {
        try {
          const { data } = await supabase
            .from("call_signals")
            .select("*")
            .eq("call_id", callId)
            .eq("recipient_id", uid)
            .in("signal_type", ["reject", "accept", "hangup"])
            .order("created_at", { ascending: true });
          for (const row of (data ?? []) as CallSignalRow[]) {
            if (!row.id || this.processedSignalIds.has(row.id)) continue;
            this.processedSignalIds.add(row.id);
            await this.handleIncomingSignal(row);
          }
        } catch {
          // Ignore transient poll errors
        }
      })();
    }, 3000);
  }

  private startRingTimeout(callId: string): void {
    this.clearTimer("ringTimer");
    this.ringTimer = setTimeout(() => {
      if (this.state.callId !== callId) return;
      if (this.state.phase === "ringing_out") {
        void this.endCall("No answer.", "missed");
      } else if (this.state.phase === "ringing_in") {
        this.cleanupCall("Missed call.");
      }
    }, RING_TIMEOUT_MS);
  }

  private startConnectTimeout(callId: string): void {
    this.clearTimer("ringTimer");
    this.clearTimer("connectTimer");
    this.connectTimer = setTimeout(() => {
      if (this.state.callId !== callId || this.state.phase !== "connecting") return;
      void this.endCall(
        HAS_TURN_RELAY
          ? "Could not connect audio. Please check your network and try again."
          : NO_RELAY_FAILURE_MESSAGE
      );
    }, CONNECT_TIMEOUT_MS);
  }

  private markConnected(): void {
    this.clearTimer("connectTimer");
    this.clearTimer("disconnectTimer");
    if (this.state.phase === "connected") return;
    if (this.connectedAt === null) {
      this.connectedAt = Date.now();
    }
    this.setState({ phase: "connected", error: null });
    if (this.pendingAutoScreenShare && !this.state.isIncoming) {
      this.pendingAutoScreenShare = false;
      void this.startScreenShare();
    }
  }

  listenForIncomingCalls(userId: string, userName: string): void {
    if (typeof window === "undefined" || !userId) return;
    this.currentUserName = userName || "UniCampus User";
    if (this.currentUserId === userId && this.signalChannel) return;

    this.stopListeningForIncomingCalls();
    const client = getSupabaseClient();
    if (!client) return;

    this.currentUserId = userId;
    callTonePlayer.installUnlockListeners();
    const channel = client
      .channel(`unicampus-call-signals-${userId}`)
      .on(
        "postgres_changes",
        {
          event: "INSERT",
          schema: "public",
          table: "call_signals",
          filter: `recipient_id=eq.${userId}`,
        },
        (payload) => {
          const row = payload.new as CallSignalRow | undefined;
          if (!row?.id || this.processedSignalIds.has(row.id)) return;
          this.processedSignalIds.add(row.id);
          this.signalQueue = this.signalQueue
            .then(() => this.handleIncomingSignal(row))
            .catch(() => {});
        }
      )
      .subscribe();

    this.signalChannel = channel;
  }

  stopListeningForIncomingCalls(): void {
    const client = getSupabaseClient();
    if (this.signalChannel && client) {
      void client.removeChannel(this.signalChannel);
    }
    this.signalChannel = null;
    this.currentUserId = null;
    this.processedSignalIds.clear();
    this.handledCallIds.clear();
    this.loggedCallIds.clear();
  }

  private async sendSignal(params: {
    callId: string;
    threadId?: string;
    recipientId: string;
    signalType: string;
    payload?: Record<string, unknown>;
  }): Promise<void> {
    const client = getSupabaseClient();
    if (!client || !this.currentUserId) return;
    const enrichedPayload: Record<string, unknown> = {
      ...(params.payload ?? {}),
      deviceId: this.deviceId,
    };
    const { error } = await client.from("call_signals").insert({
      call_id: params.callId,
      thread_id: params.threadId ?? this.state.threadId ?? "",
      sender_id: this.currentUserId,
      sender_name: this.currentUserName,
      recipient_id: params.recipientId,
      signal_type: params.signalType,
      payload: enrichedPayload,
    });
    if (error) {
      throw new Error(error.message || "Failed to send call signal.");
    }
    if (
      params.signalType === "invite" ||
      params.signalType === "cancel" ||
      params.signalType === "call_handled"
    ) {
      void client.functions
        .invoke("send-call-push", {
          body: {
            type:
              params.signalType === "invite" ? "call_invite" : "call_cancel",
            callId: params.callId,
            threadId: params.threadId ?? this.state.threadId ?? "",
            recipientId: params.recipientId,
            callerName: this.currentUserName,
            withScreenShare: params.payload?.withScreenShare === true,
          },
        })
        .catch(() => {});
    }
  }

  dismissIncomingCall(callId: string): void {
    if (!callId) return;
    this.handledCallIds.add(callId);
    if (this.state.callId === callId && this.state.phase === "ringing_in") {
      this.cleanupCall();
    }
  }

  private isFromBoundRemoteDevice(senderDeviceId: string): boolean {
    if (!this.remoteDeviceId || !senderDeviceId) return true;
    return senderDeviceId === this.remoteDeviceId;
  }

  private async handleIncomingSignal(row: CallSignalRow): Promise<void> {
    if (!this.currentUserId) return;
    const senderDeviceId = String(row.payload?.deviceId || "");
    if (row.sender_id === this.currentUserId) {
      if (row.signal_type === "call_handled") {
        if (senderDeviceId && senderDeviceId === this.deviceId) return;
        this.dismissIncomingCall(row.call_id);
      }
      return;
    }

    switch (row.signal_type) {
      case "invite": {
        if (this.handledCallIds.has(row.call_id)) return;
        if (isDoNotDisturbStatus(readCachedPresenceStatus())) {
          void this.sendSignal({
            callId: row.call_id,
            threadId: row.thread_id,
            recipientId: row.sender_id,
            signalType: "reject",
            payload: { reason: "dnd" },
          });
          return;
        }
        if (this.state.phase !== "idle") {
          void this.sendSignal({
            callId: row.call_id,
            threadId: row.thread_id,
            recipientId: row.sender_id,
            signalType: "reject",
            payload: { reason: "busy" },
          });
          return;
        }
        const invite: IncomingCallInvite = {
          callId: row.call_id,
          threadId: row.thread_id,
          callerId: row.sender_id,
          callerName: row.sender_name || "Campus Member",
          withScreenShare: row.payload?.withScreenShare === true,
        };
        this.remoteDeviceId = senderDeviceId || null;
        this.setState({
          phase: "ringing_in",
          callId: invite.callId,
          threadId: invite.threadId,
          peerId: invite.callerId,
          peerName: invite.callerName,
          isIncoming: true,
          incomingInvite: invite,
          error: null,
        });
        this.startRingTimeout(invite.callId);
        return;
      }

      case "cancel": {
        this.handledCallIds.add(row.call_id);
        if (this.state.phase === "ringing_in" && row.call_id === this.state.callId) {
          this.cleanupCall();
        }
        return;
      }

      case "accept": {
        if (row.call_id !== this.state.callId || this.state.isIncoming) return;
        if (this.state.phase !== "ringing_out") return;
        this.remoteDeviceId = senderDeviceId || null;
        this.setState({ phase: "connecting" });
        this.startConnectTimeout(row.call_id);
        try {
          await this.createAndSendOffer();
        } catch {
          await this.endCall("Failed to start call audio.");
        }
        return;
      }

      case "reject": {
        if (
          row.call_id !== this.state.callId ||
          this.state.isIncoming ||
          this.state.phase !== "ringing_out"
        ) {
          return;
        }
        const reason = String(row.payload?.reason || "");
        this.cleanupCall(
          reason === "dnd"
            ? "User is on Do Not Disturb."
            : reason === "busy"
            ? "User is currently on another call."
            : "Call declined.",
          reason === "busy" ? "missed" : "declined"
        );
        return;
      }

      case "offer": {
        if (
          row.call_id === this.state.callId &&
          this.state.phase === "ringing_in"
        ) {
          this.dismissIncomingCall(row.call_id);
          return;
        }
        if (row.call_id !== this.state.callId || !this.pc) return;
        if (!this.isFromBoundRemoteDevice(senderDeviceId)) return;
        const sdp = String(row.payload?.sdp || "");
        const type = (row.payload?.type as RTCSdpType) || "offer";
        if (!sdp) return;
        try {
          await this.pc.setRemoteDescription(new RTCSessionDescription({ type, sdp }));
          await this.flushPendingIce();
          const answer = await this.pc.createAnswer();
          await this.pc.setLocalDescription(answer);
          await this.sendSignal({
            callId: row.call_id,
            recipientId: row.sender_id,
            signalType: "answer",
            payload: { sdp: answer.sdp, type: answer.type },
          });
        } catch {
          await this.endCall("Failed to negotiate call audio.");
        }
        return;
      }

      case "answer": {
        if (row.call_id !== this.state.callId || !this.pc) return;
        if (!this.isFromBoundRemoteDevice(senderDeviceId)) return;
        const sdp = String(row.payload?.sdp || "");
        const type = (row.payload?.type as RTCSdpType) || "answer";
        if (!sdp) return;
        try {
          await this.pc.setRemoteDescription(new RTCSessionDescription({ type, sdp }));
          await this.flushPendingIce();
        } catch {
          // ignore duplicate answer
        }
        return;
      }

      case "ice": {
        if (row.call_id !== this.state.callId || !this.pc) return;
        if (!this.isFromBoundRemoteDevice(senderDeviceId)) return;
        const candidate = String(row.payload?.candidate || "");
        if (!candidate) return;
        const init: RTCIceCandidateInit = {
          candidate,
          sdpMid: (row.payload?.sdpMid as string | null) ?? undefined,
          sdpMLineIndex:
            typeof row.payload?.sdpMLineIndex === "number"
              ? row.payload.sdpMLineIndex
              : undefined,
        };
        if (this.pc.remoteDescription) {
          await this.pc.addIceCandidate(new RTCIceCandidate(init)).catch(() => {});
        } else {
          this.pendingIceCandidates.push(init);
        }
        return;
      }

      case "screen_state": {
        if (row.call_id !== this.state.callId) return;
        if (!this.isFromBoundRemoteDevice(senderDeviceId)) return;
        if (row.payload?.sharing !== true) {
          this.setState({
            isRemoteScreenSharing: false,
            remoteScreenStream: null,
          });
        }
        return;
      }

      case "hangup": {
        if (row.call_id !== this.state.callId) return;
        if (!this.isFromBoundRemoteDevice(senderDeviceId)) return;
        this.cleanupCall();
        return;
      }
    }
  }

  async startCall(params: {
    peerId: string;
    peerName: string;
    threadId: string;
    withScreenShare?: boolean;
  }): Promise<void> {
    if (!this.currentUserId) {
      this.setState({
        error: "Live Supabase connection is required for real calls.",
      });
      return;
    }

    this.clearTimer("endedTimer");
    if (this.state.phase !== "idle" && this.state.phase !== "ended") {
      await this.endCall();
    }

    const callId = generateClientUuid();
    this.pendingAutoScreenShare = Boolean(params.withScreenShare);
    this.setState({
      phase: "ringing_out",
      callId,
      threadId: params.threadId,
      peerId: params.peerId,
      peerName: params.peerName,
      isIncoming: false,
      isMuted: false,
      isLocalScreenSharing: false,
      isRemoteScreenSharing: false,
      error: null,
      incomingInvite: null,
    });
    this.startOutgoingPoll(callId);

    try {
      await this.acquireLocalAudio();
      this.createPeerConnection(callId, params.peerId);
      await this.sendSignal({
        callId,
        threadId: params.threadId,
        recipientId: params.peerId,
        signalType: "invite",
        payload: { withScreenShare: Boolean(params.withScreenShare) },
      });
      this.startRingTimeout(callId);
    } catch (err) {
      const msg =
        err instanceof Error
          ? err.message
          : "Could not access microphone. Check browser permissions.";
      this.cleanupCall(msg);
    }
  }

  async acceptIncomingCall(): Promise<void> {
    const invite = this.state.incomingInvite;
    if (!invite || !this.currentUserId) return;

    this.setState({ phase: "connecting", error: null });
    this.startConnectTimeout(invite.callId);

    try {
      await this.acquireLocalAudio();
      this.createPeerConnection(invite.callId, invite.callerId);
      await this.sendSignal({
        callId: invite.callId,
        threadId: invite.threadId,
        recipientId: invite.callerId,
        signalType: "accept",
      });
      void this.sendSignal({
        callId: invite.callId,
        threadId: invite.threadId,
        recipientId: this.currentUserId,
        signalType: "call_handled",
        payload: { action: "accepted" },
      }).catch(() => {});
    } catch (err) {
      const msg =
        err instanceof Error
          ? err.message
          : "Could not access microphone. Check browser permissions.";
      this.cleanupCall(msg);
    }
  }

  async rejectIncomingCall(reason = "declined"): Promise<void> {
    const invite = this.state.incomingInvite;
    if (invite?.callId) {
      this.handledCallIds.add(invite.callId);
    }
    if (invite && this.currentUserId) {
      await this.sendSignal({
        callId: invite.callId,
        threadId: invite.threadId,
        recipientId: invite.callerId,
        signalType: "reject",
        payload: { reason },
      }).catch(() => {});
      if (reason === "declined") {
        void this.sendSignal({
          callId: invite.callId,
          threadId: invite.threadId,
          recipientId: this.currentUserId,
          signalType: "call_handled",
          payload: { action: "rejected" },
        }).catch(() => {});
      }
    }
    this.cleanupCall();
  }

  async endCall(
    errorMessage: string | null = null,
    logStatusOverride?: CallLogStatus
  ): Promise<void> {
    const { callId, peerId, phase } = this.state;
    if (callId && peerId && this.currentUserId) {
      const signalType = phase === "ringing_out" ? "cancel" : "hangup";
      await this.sendSignal({
        callId,
        recipientId: peerId,
        signalType,
      }).catch(() => {});
    }
    this.cleanupCall(errorMessage, logStatusOverride);
  }

  toggleMute(): void {
    const nextMuted = !this.state.isMuted;
    if (this.localAudioStream) {
      for (const track of this.localAudioStream.getAudioTracks()) {
        track.enabled = !nextMuted;
      }
    }
    this.setState({ isMuted: nextMuted });
  }

  async toggleScreenShare(): Promise<void> {
    if (this.state.isLocalScreenSharing) {
      await this.stopScreenShare();
      return;
    }
    await this.startScreenShare();
  }

  private async startScreenShare(): Promise<void> {
    if (!this.pc || !this.state.callId || !this.state.peerId || !this.currentUserId) {
      return;
    }
    if (!navigator.mediaDevices?.getDisplayMedia) {
      this.setState({ error: "Screen sharing is not supported in this browser." });
      return;
    }

    try {
      const screenStream = await navigator.mediaDevices.getDisplayMedia({
        video: { frameRate: { ideal: 15, max: 30 } },
        audio: false,
      });
      const videoTrack = screenStream.getVideoTracks()[0];
      if (!videoTrack) return;

      videoTrack.onended = () => {
        void this.stopScreenShare();
      };

      this.localScreenStream = screenStream;
      this.screenSender = this.pc.addTrack(videoTrack, screenStream);

      this.setState({
        isLocalScreenSharing: true,
        localScreenStream: screenStream,
        error: null,
      });

      await this.sendSignal({
        callId: this.state.callId,
        recipientId: this.state.peerId,
        signalType: "screen_state",
        payload: { sharing: true },
      });

      await this.createAndSendOffer();
    } catch {
      // User cancelled browser screen picker
    }
  }

  private async stopScreenShare(): Promise<void> {
    if (this.localScreenStream) {
      for (const track of this.localScreenStream.getTracks()) {
        track.stop();
      }
      this.localScreenStream = null;
    }

    if (this.pc && this.screenSender) {
      try {
        this.pc.removeTrack(this.screenSender);
      } catch {
        // ignore
      }
      this.screenSender = null;
    }

    const wasSharing = this.state.isLocalScreenSharing;
    this.setState({
      isLocalScreenSharing: false,
      localScreenStream: null,
    });

    if (wasSharing && this.state.callId && this.state.peerId && this.currentUserId) {
      await this.sendSignal({
        callId: this.state.callId,
        recipientId: this.state.peerId,
        signalType: "screen_state",
        payload: { sharing: false },
      }).catch(() => {});
      if (this.pc && this.pc.signalingState === "stable") {
        await this.createAndSendOffer();
      }
    }
  }

  private async acquireLocalAudio(): Promise<void> {
    if (!navigator.mediaDevices?.getUserMedia) {
      this.localAudioStream = null;
      this.setState({
        error: "Microphone unavailable. Connected in listen-only mode.",
      });
      return;
    }
    try {
      this.localAudioStream = await navigator.mediaDevices.getUserMedia({
        audio: {
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
        },
        video: false,
      });
    } catch {
      this.localAudioStream = null;
      this.setState({
        error: "Microphone permission denied. Connected in listen-only mode.",
      });
    }
  }

  private createPeerConnection(callId: string, peerId: string): RTCPeerConnection {
    let pc: RTCPeerConnection;
    try {
      pc = new RTCPeerConnection({ iceServers: buildIceServers() });
    } catch {
      pc = new RTCPeerConnection({
        iceServers: buildIceServers({ turnUrls: [], username: "", credential: "" }),
      });
    }
    this.pendingIceCandidates = [];

    if (this.localAudioStream) {
      for (const track of this.localAudioStream.getAudioTracks()) {
        pc.addTrack(track, this.localAudioStream);
      }
    }

    pc.onicecandidate = (event) => {
      if (!event.candidate || !this.currentUserId) return;
      void this.sendSignal({
        callId,
        recipientId: peerId,
        signalType: "ice",
        payload: {
          candidate: event.candidate.candidate,
          sdpMid: event.candidate.sdpMid,
          sdpMLineIndex: event.candidate.sdpMLineIndex,
        },
      }).catch(() => {});
    };

    pc.ontrack = (event) => {
      const stream = event.streams[0] || new MediaStream([event.track]);
      if (event.track.kind === "audio") {
        this.attachRemoteAudio(stream);
        this.setState({ remoteAudioStream: stream });
      } else if (event.track.kind === "video") {
        event.track.onended = () => {
          this.setState({
            isRemoteScreenSharing: false,
            remoteScreenStream: null,
          });
        };
        this.setState({
          isRemoteScreenSharing: true,
          remoteScreenStream: stream,
        });
      }
    };

    pc.onconnectionstatechange = () => {
      if (this.pc !== pc) return;
      switch (pc.connectionState) {
        case "connected":
          this.markConnected();
          break;
        case "disconnected":
          this.scheduleDisconnect(pc);
          break;
        case "failed":
          void this.endCall(
            this.state.phase === "connected" || HAS_TURN_RELAY
              ? "Call connection lost."
              : NO_RELAY_FAILURE_MESSAGE
          );
          break;
      }
    };

    // Fallback for browsers that don't fire `connectionstatechange` reliably.
    pc.oniceconnectionstatechange = () => {
      if (this.pc !== pc) return;
      const ice = pc.iceConnectionState;
      if (ice === "connected" || ice === "completed") {
        this.markConnected();
      } else if (ice === "disconnected") {
        this.scheduleDisconnect(pc);
      }
    };

    this.pc = pc;
    return pc;
  }

  private scheduleDisconnect(pc: RTCPeerConnection): void {
    if (this.disconnectTimer) return;
    this.disconnectTimer = setTimeout(() => {
      this.disconnectTimer = null;
      if (this.pc !== pc) return;
      const recovered =
        pc.connectionState === "connected" ||
        pc.iceConnectionState === "connected" ||
        pc.iceConnectionState === "completed";
      if (!recovered) {
        void this.endCall("Call disconnected.");
      }
    }, DISCONNECT_GRACE_MS);
  }

  private attachRemoteAudio(stream: MediaStream): void {
    if (typeof document === "undefined") return;
    if (!this.remoteAudioEl) {
      this.remoteAudioEl = document.createElement("audio");
      this.remoteAudioEl.autoplay = true;
      this.remoteAudioEl.setAttribute("playsinline", "true");
    }
    this.remoteAudioEl.srcObject = stream;
    void this.remoteAudioEl.play().catch(() => {});
  }

  private async createAndSendOffer(): Promise<void> {
    if (!this.pc || !this.state.callId || !this.state.peerId || !this.currentUserId) {
      return;
    }
    const offer = await this.pc.createOffer();
    await this.pc.setLocalDescription(offer);
    await this.sendSignal({
      callId: this.state.callId,
      recipientId: this.state.peerId,
      signalType: "offer",
      payload: { sdp: offer.sdp, type: offer.type },
    });
  }

  private async flushPendingIce(): Promise<void> {
    if (!this.pc || !this.pc.remoteDescription) return;
    const queued = [...this.pendingIceCandidates];
    this.pendingIceCandidates = [];
    for (const c of queued) {
      await this.pc.addIceCandidate(new RTCIceCandidate(c)).catch(() => {});
    }
  }

  private cleanupCall(
    errorMessage: string | null = null,
    logStatusOverride?: CallLogStatus
  ): void {
    const wasActive =
      this.state.phase !== "idle" && this.state.phase !== "ended";
    const lastPeerName = this.state.peerName;
    const endedCallId = this.state.callId;
    const endedPeerId = this.state.peerId;
    const endedThreadId = this.state.threadId;
    const wasIncoming = this.state.isIncoming;
    const prevPhase = this.state.phase;
    const connectedAt = this.connectedAt;
    const hadScreenShare =
      this.hadScreenShare ||
      this.state.isLocalScreenSharing ||
      this.state.isRemoteScreenSharing;

    if (
      !wasIncoming &&
      this.currentUserId &&
      endedCallId &&
      endedPeerId &&
      endedThreadId &&
      !this.loggedCallIds.has(endedCallId)
    ) {
      let logStatus: CallLogStatus | null = null;
      let durationSec = 0;
      if (connectedAt !== null) {
        logStatus = "answered";
        durationSec = Math.max(0, Math.round((Date.now() - connectedAt) / 1000));
      } else if (logStatusOverride) {
        logStatus = logStatusOverride;
      } else if (prevPhase === "ringing_out") {
        logStatus = "cancelled";
      }
      if (logStatus) {
        this.loggedCallIds.add(endedCallId);
        void supabaseSyncBridge
          .sendDirectMessage({
            threadId: endedThreadId,
            senderId: this.currentUserId,
            senderName: this.currentUserName,
            recipientId: endedPeerId,
            recipientName: lastPeerName || "Campus Member",
            body: encodeCallLog({
              status: logStatus,
              durationSec,
              screenShare: hadScreenShare,
            }),
          })
          .catch(() => {});
      }
    }

    this.connectedAt = null;
    this.hadScreenShare = false;
    this.pendingAutoScreenShare = false;
    this.remoteDeviceId = null;
    this.clearTimer("ringTimer");
    this.clearTimer("connectTimer");
    this.clearTimer("disconnectTimer");
    this.clearTimer("endedTimer");
    this.clearPollTimer();
    if (this.localAudioStream) {
      for (const t of this.localAudioStream.getTracks()) t.stop();
      this.localAudioStream = null;
    }
    if (this.localScreenStream) {
      for (const t of this.localScreenStream.getTracks()) t.stop();
      this.localScreenStream = null;
    }
    this.screenSender = null;
    if (this.pc) {
      this.pc.close();
      this.pc = null;
    }
    if (this.remoteAudioEl) {
      this.remoteAudioEl.srcObject = null;
    }
    this.pendingIceCandidates = [];

    if (wasActive && errorMessage) {
      this.setState({
        ...INITIAL_STATE,
        phase: "ended",
        peerName: lastPeerName,
        error: errorMessage,
      });
      this.endedTimer = setTimeout(() => {
        if (this.state.phase !== "ended") return;
        this.setState({ ...INITIAL_STATE });
      }, 1800);
      return;
    }

    this.setState({
      ...INITIAL_STATE,
      error: errorMessage,
    });
  }
}

export const callSignalingService = new CallSignalingService();
