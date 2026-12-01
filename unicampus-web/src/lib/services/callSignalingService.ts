"use client";

import type { RealtimeChannel } from "@supabase/supabase-js";
import { getSupabaseClient } from "@/lib/supabase/client";
import { generateClientUuid } from "@/lib/supabase/syncBridge";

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

function buildIceServers(): RTCIceServer[] {
  const servers: RTCIceServer[] = [
    { urls: ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"] },
  ];
  const turnUrl = process.env.NEXT_PUBLIC_TURN_URL?.trim();
  if (turnUrl) {
    servers.push({
      urls: turnUrl,
      username: process.env.NEXT_PUBLIC_TURN_USERNAME?.trim() || undefined,
      credential: process.env.NEXT_PUBLIC_TURN_CREDENTIAL?.trim() || undefined,
    });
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
  private signalChannel: RealtimeChannel | null = null;
  private processedSignalIds = new Set<string>();

  private pc: RTCPeerConnection | null = null;
  private localAudioStream: MediaStream | null = null;
  private localScreenStream: MediaStream | null = null;
  private screenSender: RTCRtpSender | null = null;
  private pendingIceCandidates: RTCIceCandidateInit[] = [];
  private remoteAudioEl: HTMLAudioElement | null = null;
  private pendingAutoScreenShare = false;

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
    for (const listener of this.listeners) {
      listener(this.state);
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
          void this.handleIncomingSignal(row);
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
    const { error } = await client.from("call_signals").insert({
      call_id: params.callId,
      thread_id: params.threadId ?? this.state.threadId ?? "",
      sender_id: this.currentUserId,
      sender_name: this.currentUserName,
      recipient_id: params.recipientId,
      signal_type: params.signalType,
      payload: params.payload ?? {},
    });
    if (error) {
      throw new Error(error.message || "Failed to send call signal.");
    }
  }

  private async handleIncomingSignal(row: CallSignalRow): Promise<void> {
    if (!this.currentUserId || row.sender_id === this.currentUserId) return;

    switch (row.signal_type) {
      case "invite": {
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
        return;
      }

      case "cancel": {
        if (this.state.phase === "ringing_in" && row.call_id === this.state.callId) {
          this.cleanupCall();
        }
        return;
      }

      case "accept": {
        if (row.call_id !== this.state.callId || this.state.isIncoming) return;
        this.setState({ phase: "connecting" });
        await this.createAndSendOffer();
        if (this.pendingAutoScreenShare) {
          this.pendingAutoScreenShare = false;
          await this.startScreenShare();
        }
        return;
      }

      case "reject": {
        if (row.call_id !== this.state.callId) return;
        const reason = String(row.payload?.reason || "");
        this.cleanupCall(
          reason === "busy" ? "User is currently on another call." : "Call declined."
        );
        return;
      }

      case "offer": {
        if (row.call_id !== this.state.callId || !this.pc) return;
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
          this.cleanupCall("Failed to negotiate call audio.");
        }
        return;
      }

      case "answer": {
        if (row.call_id !== this.state.callId || !this.pc) return;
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

    if (this.state.phase !== "idle") {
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

    try {
      await this.acquireLocalAudio();
      this.createPeerConnection(invite.callId, invite.callerId);
      await this.sendSignal({
        callId: invite.callId,
        threadId: invite.threadId,
        recipientId: invite.callerId,
        signalType: "accept",
      });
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
    if (invite && this.currentUserId) {
      await this.sendSignal({
        callId: invite.callId,
        threadId: invite.threadId,
        recipientId: invite.callerId,
        signalType: "reject",
        payload: { reason },
      }).catch(() => {});
    }
    this.cleanupCall();
  }

  async endCall(): Promise<void> {
    const { callId, peerId, phase } = this.state;
    if (callId && peerId && this.currentUserId) {
      const signalType = phase === "ringing_out" ? "cancel" : "hangup";
      await this.sendSignal({
        callId,
        recipientId: peerId,
        signalType,
      }).catch(() => {});
    }
    this.cleanupCall();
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
        error: "Microphone unavailable — connected in listen-only mode.",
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
        error: "Microphone permission denied — connected in listen-only mode.",
      });
    }
  }

  private createPeerConnection(callId: string, peerId: string): RTCPeerConnection {
    const pc = new RTCPeerConnection({ iceServers: buildIceServers() });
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
      if (pc.connectionState === "connected") {
        this.setState({ phase: "connected", error: null });
      } else if (
        pc.connectionState === "failed" ||
        pc.connectionState === "disconnected"
      ) {
        this.cleanupCall("Call disconnected.");
      }
    };

    this.pc = pc;
    return pc;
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

  private cleanupCall(errorMessage: string | null = null): void {
    this.pendingAutoScreenShare = false;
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

    this.setState({
      ...INITIAL_STATE,
      error: errorMessage,
    });
  }
}

export const callSignalingService = new CallSignalingService();
