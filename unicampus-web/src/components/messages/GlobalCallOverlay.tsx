"use client";

import React, { useEffect, useState } from "react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  callSignalingService,
  type CallSessionState,
} from "@/lib/services/callSignalingService";
import { ActiveCallModal } from "./ActiveCallModal";

/**
 * Mounted globally in AppShell so incoming WebRTC audio/screen-share calls
 * ring immediately on ANY page of the Web portal (not just /messages) and
 * also fire a browser Notification when permitted.
 */
export function GlobalCallOverlay() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const [callState, setCallState] = useState<CallSessionState>(() =>
    callSignalingService.getState()
  );

  useEffect(() => {
    const unsub = callSignalingService.subscribe((next) => {
      setCallState(next);
      if (
        next.phase === "ringing_in" &&
        typeof window !== "undefined" &&
        "Notification" in window &&
        Notification.permission === "granted"
      ) {
        try {
          new Notification(`Incoming Call from ${next.peerName}`, {
            body: next.incomingInvite?.withScreenShare
              ? "Audio call with screen share"
              : "UniCampus Audio Call",
          });
        } catch {
          // ignore notification errors
        }
      }
    });

    if (!isDemoMode && currentUser?.id) {
      callSignalingService.listenForIncomingCalls(
        currentUser.id,
        currentUser.full_name || currentUser.email || "UniCampus User"
      );
    }

    return () => {
      unsub();
    };
  }, [currentUser, isDemoMode]);

  return (
    <ActiveCallModal
      callState={callState}
      onAccept={() => void callSignalingService.acceptIncomingCall()}
      onReject={() => void callSignalingService.rejectIncomingCall()}
      onEndCall={() => void callSignalingService.endCall()}
      onToggleMute={() => callSignalingService.toggleMute()}
      onToggleScreenShare={() => void callSignalingService.toggleScreenShare()}
    />
  );
}
