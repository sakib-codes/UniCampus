"use client";

import React, { memo, useEffect, useRef, useState } from "react";
import {
  Maximize2,
  Mic,
  MicOff,
  Monitor,
  MonitorOff,
  Phone,
  PhoneOff,
} from "lucide-react";
import { Modal } from "@/components/ui";
import ProfileAvatar from "@/components/common/ProfileAvatar";
import type { CallSessionState } from "@/lib/services/callSignalingService";
import { formatTimer } from "./types";

interface ActiveCallModalProps {
  callState: CallSessionState;
  onAccept: () => void;
  onReject: () => void;
  onEndCall: () => void;
  onDismissEnded?: () => void;
  onToggleMute: () => void;
  onToggleScreenShare: () => void;
}

export const ActiveCallModal = memo(function ActiveCallModal({
  callState,
  onAccept,
  onReject,
  onEndCall,
  onDismissEnded,
  onToggleMute,
  onToggleScreenShare,
}: ActiveCallModalProps) {
  const [callDuration, setCallDuration] = useState(0);
  const videoRef = useRef<HTMLVideoElement | null>(null);

  const isEnded = callState.phase === "ended";
  const isOpen = callState.phase !== "idle";
  const activeScreenStream =
    callState.remoteScreenStream || callState.localScreenStream;
  const hasScreenStream = Boolean(activeScreenStream);

  useEffect(() => {
    if (callState.phase !== "connected") {
      queueMicrotask(() => setCallDuration(0));
      return;
    }
    const timer = setInterval(() => {
      setCallDuration((prev) => prev + 1);
    }, 1000);
    return () => clearInterval(timer);
  }, [callState.phase]);

  useEffect(() => {
    if (videoRef.current) {
      videoRef.current.srcObject = activeScreenStream;
    }
  }, [activeScreenStream]);

  const statusLabel = (() => {
    switch (callState.phase) {
      case "ringing_in":
        return "Incoming Audio Call";
      case "ringing_out":
        return "Ringing...";
      case "connecting":
        return "Connecting...";
      case "connected":
        return `${hasScreenStream ? "Screen Share" : "Audio Call"} • ${formatTimer(callDuration)}`;
      case "ended":
        return callState.error || "Call ended";
      default:
        return "Audio Call";
    }
  })();

  const handleFullscreen = () => {
    if (videoRef.current?.requestFullscreen) {
      void videoRef.current.requestFullscreen();
    }
  };

  return (
    <Modal
      open={isOpen}
      onClose={
        isEnded
          ? onDismissEnded ?? onEndCall
          : callState.phase === "ringing_in"
          ? onReject
          : onEndCall
      }
      className={hasScreenStream ? "max-w-3xl" : "max-w-md"}
      bodyClassName="p-0 overflow-hidden text-center"
      title={
        <span
          className={`inline-flex items-center gap-1.5 px-3 py-1 rounded-full text-xs font-sans font-semibold tabular-nums ${
            isEnded
              ? "bg-danger-light text-danger"
              : "bg-success-light text-success"
          }`}
        >
          <span
            className={`w-2 h-2 rounded-full ${
              isEnded ? "bg-danger" : "bg-success"
            }`}
          />
          <span>{statusLabel}</span>
        </span>
      }
    >
      {isOpen && (
        <div className="flex flex-col">
          {/* Screen Share Stage OR Audio Avatar Stage */}
          {hasScreenStream ? (
            <div className="relative w-full aspect-video bg-black flex items-center justify-center overflow-hidden">
              <video
                ref={videoRef}
                autoPlay
                playsInline
                muted={Boolean(
                  callState.localScreenStream && !callState.remoteScreenStream
                )}
                className="w-full h-full object-contain"
              />
              <div className="absolute top-3 left-3 bg-black/65 px-3 py-1 rounded-full text-xs font-medium text-white">
                {callState.remoteScreenStream
                  ? `${callState.peerName}'s screen`
                  : "Sharing your screen"}
              </div>
              <button
                type="button"
                onClick={handleFullscreen}
                className="absolute top-3 right-3 w-9 h-9 rounded-full bg-black/65 hover:bg-black/80 text-white flex items-center justify-center cursor-pointer"
                title="Fullscreen screen share"
                aria-label="Fullscreen screen share"
              >
                <Maximize2 className="w-4 h-4" />
              </button>
            </div>
          ) : (
            <div className="py-10 px-6">
              <div className="relative w-24 h-24 mx-auto mb-4">
                <ProfileAvatar
                  className="w-full h-full border-4 border-brand relative z-10"
                  iconClassName="w-12 h-12"
                />
              </div>

              <h3 className="text-lg font-semibold mb-1 text-fg">
                {callState.peerName || "Campus Member"}
              </h3>
              <p className="text-xs text-fg-muted font-sans">
                {callState.phase === "ringing_in"
                  ? callState.incomingInvite?.withScreenShare
                    ? "Inviting you to an audio call with screen share"
                    : "Voice call via UniCampus WebRTC"
                  : callState.phase === "ringing_out"
                  ? "Waiting for answer..."
                  : callState.phase === "connecting"
                  ? "Establishing encrypted audio channel..."
                  : isEnded
                  ? callState.error || "Call ended"
                  : "Connected • WebRTC Audio"}
              </p>

              {callState.error && (
                <p className="mt-3 text-xs text-danger font-medium">
                  {callState.error}
                </p>
              )}
            </div>
          )}

          {/* Bottom Call Controls (Audio + Screen Share Only — No Video Call) */}
          <div className="p-4 bg-surface-2 border-t border-line flex items-center justify-center gap-4">
            {isEnded ? (
              <button
                type="button"
                onClick={onDismissEnded ?? onEndCall}
                className="h-11 px-6 rounded-full bg-surface hover:bg-surface-2 text-fg border border-line font-semibold text-sm cursor-pointer transition-colors"
                aria-label="Close call dialog"
              >
                Close
              </button>
            ) : callState.phase === "ringing_in" ? (
              <>
                <button
                  type="button"
                  onClick={onReject}
                  className="h-12 px-6 rounded-full bg-danger hover:bg-danger/90 text-on-brand font-semibold text-sm flex items-center gap-2 cursor-pointer"
                  aria-label="Decline call"
                >
                  <PhoneOff className="w-4 h-4" />
                  <span>Decline</span>
                </button>
                <button
                  type="button"
                  onClick={onAccept}
                  className="h-12 px-6 rounded-full bg-success hover:bg-success/90 text-on-brand font-semibold text-sm flex items-center gap-2 cursor-pointer"
                  aria-label="Accept call"
                >
                  <Phone className="w-4 h-4" />
                  <span>Accept</span>
                </button>
              </>
            ) : (
              <>
                <button
                  type="button"
                  onClick={onToggleMute}
                  className={`w-12 h-12 rounded-full flex items-center justify-center cursor-pointer transition-colors ${
                    callState.isMuted
                      ? "bg-danger-light text-danger"
                      : "bg-surface hover:bg-surface-2 text-fg border border-line"
                  }`}
                  title={callState.isMuted ? "Unmute microphone" : "Mute microphone"}
                  aria-label={callState.isMuted ? "Unmute microphone" : "Mute microphone"}
                >
                  {callState.isMuted ? (
                    <MicOff className="w-5 h-5" />
                  ) : (
                    <Mic className="w-5 h-5" />
                  )}
                </button>

                <button
                  type="button"
                  disabled={callState.phase !== "connected"}
                  onClick={onToggleScreenShare}
                  className={`w-12 h-12 rounded-full flex items-center justify-center cursor-pointer transition-colors disabled:opacity-40 disabled:cursor-not-allowed ${
                    callState.isLocalScreenSharing
                      ? "bg-brand text-on-brand"
                      : "bg-surface hover:bg-surface-2 text-fg border border-line"
                  }`}
                  title={
                    callState.isLocalScreenSharing
                      ? "Stop screen share"
                      : "Share screen"
                  }
                  aria-label={
                    callState.isLocalScreenSharing
                      ? "Stop screen share"
                      : "Share screen"
                  }
                >
                  {callState.isLocalScreenSharing ? (
                    <MonitorOff className="w-5 h-5" />
                  ) : (
                    <Monitor className="w-5 h-5" />
                  )}
                </button>

                <button
                  type="button"
                  onClick={onEndCall}
                  className="w-14 h-12 rounded-full bg-danger hover:bg-danger/90 text-on-brand flex items-center justify-center shadow-lg transition-transform hover:scale-105 cursor-pointer"
                  title="End call"
                  aria-label="End call"
                >
                  <PhoneOff className="w-5 h-5" />
                </button>
              </>
            )}
          </div>
        </div>
      )}
    </Modal>
  );
});
