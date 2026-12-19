"use client";

import React, { memo } from "react";
import { ArrowLeft, BellOff, Info, Monitor, Phone, Search, X } from "lucide-react";
import { Avatar } from "@/components/ui/Avatar";
import { Collapse } from "@/components/ui/Collapse";
import { PresenceDot } from "@/components/ui/PresenceDot";
import { normalizePresenceStatus } from "@/lib/presenceStatus";
import { Conversation } from "./types";

interface ChatHeaderProps {
  activeConv: Conversation;
  isDetailsOpen: boolean;
  isSearchInChatOpen: boolean;
  inChatSearchTerm: string;
  callsEnabled?: boolean;
  onBackMobile: () => void;
  onToggleSearchInChat: () => void;
  onSearchTermChange: (val: string) => void;
  onStartCall: (type: "audio" | "screen") => void;
  onToggleDetails: () => void;
}

export const ChatHeader = memo(function ChatHeader({
  activeConv,
  isDetailsOpen,
  isSearchInChatOpen,
  inChatSearchTerm,
  callsEnabled = false,
  onBackMobile,
  onToggleSearchInChat,
  onSearchTermChange,
  onStartCall,
  onToggleDetails,
}: ChatHeaderProps) {
  const matchCount = inChatSearchTerm
    ? activeConv.messages.filter((m) =>
        m.text.toLowerCase().includes(inChatSearchTerm.toLowerCase())
      ).length
    : 0;

  return (
    <div className="shrink-0 z-10">
      {/* Messenger Chat Header */}
      <div className="h-16 px-4 border-b border-line bg-surface flex items-center justify-between shadow-2xs">
        <div className="flex items-center gap-3 min-w-0">
          <button
            type="button"
            onClick={onBackMobile}
            className="p-2 rounded-full text-fg-muted hover:bg-surface-2 md:hidden cursor-pointer"
            title="Back to conversation list"
            aria-label="Back to conversation list"
          >
            <ArrowLeft className="w-5 h-5" />
          </button>

          <div className="relative shrink-0">
            <Avatar
              name={activeConv.nickname || activeConv.name}
              size="md"
            />
            <PresenceDot
              status={activeConv.presenceStatus}
              size="md"
              className="absolute -bottom-0.5 -right-0.5"
            />
          </div>

          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <h2 className="text-sm sm:text-base font-semibold text-fg truncate">
                {activeConv.nickname || activeConv.name}
              </h2>
              {activeConv.isMuted && (
                <BellOff className="w-3.5 h-3.5 text-warning shrink-0" />
              )}
            </div>
            <p className="text-xs text-fg-muted truncate">
              {normalizePresenceStatus(activeConv.presenceStatus)} • {activeConv.role}
            </p>
          </div>
        </div>

        {/* Action Icons: In-chat Search, Audio Call, Video Call, Details Toggle */}
        <div className="flex items-center gap-1 shrink-0">
          <button
            type="button"
            onClick={onToggleSearchInChat}
            className={`w-11 h-11 min-w-[44px] min-h-[44px] sm:w-9 sm:h-9 sm:min-w-0 sm:min-h-0 rounded-full flex items-center justify-center transition-colors cursor-pointer ${
              isSearchInChatOpen
                ? "bg-brand/10 text-brand"
                : "text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
            title="Search in conversation"
            aria-label="Search in conversation"
          >
            <Search className="w-[18px] h-[18px]" />
          </button>

          {callsEnabled && (
            <>
              <button
                type="button"
                onClick={() => onStartCall("audio")}
                className="w-11 h-11 min-w-[44px] min-h-[44px] sm:w-9 sm:h-9 sm:min-w-0 sm:min-h-0 rounded-full flex items-center justify-center text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer"
                title="Start voice call"
                aria-label="Start voice call"
              >
                <Phone className="w-[18px] h-[18px]" />
              </button>

              <button
                type="button"
                onClick={() => onStartCall("screen")}
                className="w-11 h-11 min-w-[44px] min-h-[44px] sm:w-9 sm:h-9 sm:min-w-0 sm:min-h-0 rounded-full flex items-center justify-center text-fg-muted hover:text-fg hover:bg-surface-2 transition-colors cursor-pointer"
                title="Start audio call with screen share"
                aria-label="Start audio call with screen share"
              >
                <Monitor className="w-[18px] h-[18px]" />
              </button>
            </>
          )}

          <button
            type="button"
            onClick={onToggleDetails}
            className={`w-11 h-11 min-w-[44px] min-h-[44px] sm:w-9 sm:h-9 sm:min-w-0 sm:min-h-0 rounded-full flex items-center justify-center transition-colors cursor-pointer ${
              isDetailsOpen
                ? "bg-brand/10 text-brand"
                : "text-fg-muted hover:text-fg hover:bg-surface-2"
            }`}
            title="Conversation information"
            aria-label="Conversation information"
          >
            <Info className="w-[18px] h-[18px]" />
          </button>
        </div>
      </div>

      {/* IN-CHAT SEARCH BAR (Animated Collapse + Single-Ring Focus) */}
      <Collapse open={isSearchInChatOpen}>
        <div className="px-4 py-2.5 bg-surface-2 border-b border-line flex items-center gap-2">
          <div className="relative flex-1">
            <Search className="w-4 h-4 text-fg-muted absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
            <input
              type="text"
              value={inChatSearchTerm}
              onChange={(e) => onSearchTermChange(e.target.value)}
              placeholder="Search in this conversation…"
              aria-label="Search in this conversation"
              className="w-full h-9 pl-9 pr-3 text-sm bg-surface border border-line rounded-xl text-fg placeholder:text-fg-muted outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
              autoFocus={isSearchInChatOpen}
            />
          </div>
          {inChatSearchTerm && (
            <span className="text-xs text-fg-muted font-sans tabular-nums shrink-0">
              {matchCount} {matchCount === 1 ? "match" : "matches"}
            </span>
          )}
          <button
            type="button"
            onClick={() => {
              onToggleSearchInChat();
              onSearchTermChange("");
            }}
            className="w-8 h-8 rounded-lg hover:bg-surface text-fg-muted hover:text-fg flex items-center justify-center cursor-pointer transition-colors shrink-0"
            title="Close search"
            aria-label="Close search"
          >
            <X className="w-4 h-4" />
          </button>
        </div>
      </Collapse>
    </div>
  );
});

