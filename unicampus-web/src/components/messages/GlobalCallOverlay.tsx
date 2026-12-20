"use client";

import React, { useEffect, useRef, useState } from "react";
import dynamic from "next/dynamic";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  isDoNotDisturbStatus,
  readCachedPresenceStatus,
} from "@/lib/presenceStatus";
import {
  callSignalingService,
  type CallSessionState,
} from "@/lib/services/callSignalingService";

const ActiveCallModal = dynamic(
  () => import("./ActiveCallModal").then((mod) => mod.ActiveCallModal),
  { ssr: false }
);

/**
 * Mounted globally in AppShell so incoming WebRTC audio/screen-share calls
 * ring immediately on ANY page of the Web portal (not just /messages) and
 * also fire a single browser Notification per call when permitted.
 */
export function GlobalCallOverlay() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const [callState, setCallState] = useState<CallSessionState>(() =>
    callSignalingService.getState()
  );
  const notifiedCallIdRef = useRef<string | null>(null);
  const activeNotificationRef = useRef<Notification | null>(null);

  const currentUserId = currentUser?.id ?? null;
  const currentUserName =
    currentUser?.full_name || currentUser?.email || "UniCampus User";

  useEffect(() => {
    const unsub = callSignalingService.subscribe((next) => {
      setCallState(next);
      if (next.phase === "ringing_in" && next.callId) {
        if (
          !isDoNotDisturbStatus(readCachedPresenceStatus()) &&
          notifiedCallIdRef.current !== next.callId &&
          typeof window !== "undefined" &&
          "Notification" in window &&
          Notification.permission === "granted"
        ) {
          notifiedCallIdRef.current = next.callId;
          try {
            activeNotificationRef.current?.close();
            activeNotificationRef.current = new Notification(
              `Incoming Call from ${next.peerName}`,
              {
                body: next.incomingInvite?.withScreenShare
                  ? "Audio call with screen share"
                  : "UniCampus Audio Call",
                tag: `unicampus-call-${next.callId}`,
              }
            );
          } catch {
            // ignore notification errors
          }
        }
      } else {
        if (activeNotificationRef.current) {
          try {
            activeNotificationRef.current.close();
          } catch {
            // ignore
          }
          activeNotificationRef.current = null;
        }
        if (next.phase === "idle") {
          notifiedCallIdRef.current = null;
        }
      }
    });

    if (!isDemoMode && currentUserId) {
      callSignalingService.listenForIncomingCalls(
        currentUserId,
        currentUserName
      );
    } else {
      callSignalingService.stopListeningForIncomingCalls();
    }

    return () => {
      unsub();
      if (!isDemoMode && currentUserId) {
        callSignalingService.stopListeningForIncomingCalls();
      }
    };
  }, [currentUserId, currentUserName, isDemoMode]);

  if (callState.phase === "idle") {
    return null;
  }

  return (
    <ActiveCallModal
      callState={callState}
      onAccept={() => void callSignalingService.acceptIncomingCall()}
      onReject={() => void callSignalingService.rejectIncomingCall()}
      onEndCall={() => void callSignalingService.endCall()}
      onDismissEnded={() => callSignalingService.dismissEndedState()}
      onToggleMute={() => callSignalingService.toggleMute()}
      onToggleScreenShare={() => void callSignalingService.toggleScreenShare()}
    />
  );
}
