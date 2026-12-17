"use client";

import React, { memo } from "react";
import { MessageSquare, Search, SquarePen } from "lucide-react";
import { Avatar } from "@/components/ui/Avatar";
import { Tabs } from "@/components/ui/Tabs";
import { ConversationRow } from "./ConversationRow";
import { Conversation } from "./types";

interface ConversationListProps {
  conversations: Conversation[];
  filteredConversations: Conversation[];
  activeConvId: string;
  activeCategory: "all" | "faculty" | "peers" | "office";
  searchQuery: string;
  isTyping: boolean;
  isMobileConversationOpen: boolean;
  onSearchChange: (val: string) => void;
  onCategoryChange: (cat: "all" | "faculty" | "peers" | "office") => void;
  onSelectConversation: (id: string) => void;
  onToggleMute: (id: string) => void;
  onOpenNewChatModal: () => void;
}

export const ConversationList = memo(function ConversationList({
  conversations,
  filteredConversations,
  activeConvId,
  activeCategory,
  searchQuery,
  isTyping,
  isMobileConversationOpen,
  onSearchChange,
  onCategoryChange,
  onSelectConversation,
  onToggleMute,
  onOpenNewChatModal,
}: ConversationListProps) {
  const activeContacts = conversations.filter((c) => c.isOnline);

  return (
    <aside
      className={`w-full md:w-[var(--left-panel-width)] border-r border-line bg-surface flex flex-col shrink-0 ${
        isMobileConversationOpen ? "hidden md:flex" : "flex"
      }`}
    >
      {/* Clean Header: Title + New Conversation */}
      <div className="px-4 pt-4 pb-3 border-b border-line">
        <div className="flex items-center justify-between mb-3">
          <h1 className="text-xl font-semibold tracking-tight text-fg">
            Chats
          </h1>

          <button
            type="button"
            onClick={onOpenNewChatModal}
            title="New Conversation"
            aria-label="New Conversation"
            className="w-9 h-9 rounded-xl bg-surface-2 hover:bg-surface-3 text-fg flex items-center justify-center transition-colors cursor-pointer"
          >
            <SquarePen className="w-4 h-4" />
          </button>
        </div>

        {/* Search Input (Single-Ring Focus) */}
        <div className="relative mb-2.5">
          <Search className="w-4 h-4 absolute left-3.5 top-1/2 -translate-y-1/2 text-fg-muted pointer-events-none" />
          <input
            type="text"
            value={searchQuery}
            onChange={(e) => onSearchChange(e.target.value)}
            placeholder="Search chats…"
            aria-label="Search chats"
            className="w-full h-10 pl-10 pr-3.5 text-sm rounded-xl bg-surface-2 border border-line focus:border-brand focus:ring-2 focus:ring-brand/15 text-fg placeholder:text-fg-muted outline-none transition-colors duration-150"
          />
        </div>

        {/* Shared Animated Segmented Tabs */}
        <Tabs
          tabs={[
            { id: "all", label: "Inbox" },
            { id: "faculty", label: "Faculty" },
            { id: "peers", label: "Peers" },
            { id: "office", label: "Offices" },
          ]}
          value={activeCategory}
          onChange={(val) => onCategoryChange(val as typeof activeCategory)}
          layoutId="messages-category-tabs"
          variant="segmented"
          size="sm"
          ariaLabel="Chat categories"
          className="w-full grid grid-cols-4"
          tabClassName="justify-center px-2"
        />
      </div>

      {/* Active Now Strip (clean, no My Note) */}
      {activeContacts.length > 0 && (
        <div className="px-4 py-2.5 border-b border-line">
          <div className="flex items-center justify-between mb-2">
            <span className="text-[11px] font-semibold text-fg-muted uppercase tracking-wider">
              Active Now
            </span>
            <span className="text-[11px] font-medium tabular-nums text-fg-muted">
              {activeContacts.length} online
            </span>
          </div>

          <div className="flex items-center gap-3 overflow-x-auto py-1 px-0.5 [scrollbar-width:none] [-ms-overflow-style:none] [&::-webkit-scrollbar]:hidden">
            {activeContacts.map((c) => {
              const cleanName = c.name.replace(
                /^(Dr\.|Prof\.|Engr\.|Ms\.|Mr\.)\s+/i,
                ""
              );
              const shortLabel = cleanName.split(" ")[0] || c.name;
              const isSelected = c.id === activeConvId;
              return (
                <button
                  key={c.id}
                  type="button"
                  onClick={() => onSelectConversation(c.id)}
                  className="flex flex-col items-center gap-1 shrink-0 cursor-pointer group focus-visible:ring-2 focus-visible:ring-brand rounded-xl focus:outline-none"
                  title={c.name}
                  aria-label={`Open chat with ${c.name}`}
                >
                  <div
                    className={`relative w-11 h-11 rounded-full p-0.5 transition-transform duration-150 group-hover:scale-105 flex items-center justify-center ${
                      isSelected ? "ring-2 ring-brand" : "ring-1 ring-line"
                    }`}
                  >
                    <Avatar name={c.name} size="md" className="w-full h-full" />
                    <span className="w-2.5 h-2.5 rounded-full bg-success border-2 border-surface absolute bottom-0 right-0" />
                  </div>
                  <span
                    className={`text-xs font-medium max-w-[54px] truncate text-center ${
                      isSelected ? "text-brand font-semibold" : "text-fg-muted"
                    }`}
                  >
                    {shortLabel}
                  </span>
                </button>
              );
            })}
          </div>
        </div>
      )}

      {/* Conversation Rows List */}
      <div className="flex-1 overflow-y-auto p-2 space-y-1">
        {filteredConversations.length === 0 ? (
          <div className="p-8 text-center">
            <MessageSquare className="w-9 h-9 text-line mx-auto mb-2" />
            <p className="text-xs font-medium text-fg-muted">
              No chats match your search.
            </p>
          </div>
        ) : (
          filteredConversations.map((conv) => {
            const isSelected = conv.id === activeConvId;
            const isCurrentTyping = isSelected && isTyping;

            return (
              <ConversationRow
                key={conv.id}
                conv={conv}
                isSelected={isSelected}
                isTyping={isCurrentTyping}
                onSelect={onSelectConversation}
                onToggleMute={onToggleMute}
              />
            );
          })
        )}
      </div>
    </aside>
  );
});
