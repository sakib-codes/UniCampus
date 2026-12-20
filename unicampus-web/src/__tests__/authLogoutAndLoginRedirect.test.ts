// @vitest-environment jsdom
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const mockUntrack = vi.fn(async () => {});
const mockRemoveChannel = vi.fn(async () => "ok");
const mockRemoveAllChannels = vi.fn(async () => []);

const mockSupabaseClient = {
  removeChannel: mockRemoveChannel,
  removeAllChannels: mockRemoveAllChannels,
  auth: {
    signOut: vi.fn(async () => ({ error: null })),
  },
};

vi.mock("@/lib/supabase/client", () => ({
  getSupabaseClient: () => mockSupabaseClient,
  isSupabaseConfigured: () => true,
}));

import { ADMIN_SETTINGS_STORAGE_KEY } from "@/lib/adminSettings";
import { adminService } from "@/lib/services/adminService";
import { messagesService } from "@/lib/services/messagesService";

describe("Login redirect & clean logout teardown (RES-081)", () => {
  beforeEach(() => {
    localStorage.clear();
    sessionStorage.clear();
    vi.clearAllMocks();
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("messagesService.disconnect() clears peer state, online users, and removes realtime channels", async () => {
    const fakePresenceChannel = { untrack: mockUntrack };
    const fakeDmChannel = { topic: "unicampus-dm-test" };

    const svc = messagesService as unknown as {
      presenceChannel: unknown;
      dmChannel: unknown;
      realtimeUserId: string | null;
      onlineUserIds: Set<string>;
      lastSeenOnlineAt: Map<string, number>;
    };

    messagesService.setActiveChatPeerId("peer-123");
    svc.presenceChannel = fakePresenceChannel;
    svc.dmChannel = fakeDmChannel;
    svc.realtimeUserId = "user-123";
    svc.onlineUserIds = new Set(["peer-123"]);
    svc.lastSeenOnlineAt.set("peer-123", Date.now());

    await messagesService.disconnect();

    expect(messagesService.getActiveChatPeerId()).toBeNull();
    expect(svc.realtimeUserId).toBeNull();
    expect(svc.presenceChannel).toBeNull();
    expect(svc.dmChannel).toBeNull();
    expect(svc.onlineUserIds.size).toBe(0);
    expect(svc.lastSeenOnlineAt.size).toBe(0);
    expect(mockUntrack).toHaveBeenCalledTimes(1);
    expect(mockRemoveChannel).toHaveBeenCalledWith(fakePresenceChannel);
    expect(mockRemoveChannel).toHaveBeenCalledWith(fakeDmChannel);
  });

  it("adminService.clearSessionCache() clears sensitive caches while preserving institution branding", () => {
    localStorage.setItem("unicampus_admin_profiles", JSON.stringify([{ id: "u1" }]));
    localStorage.setItem("unicampus_admin_transactions", JSON.stringify([{ id: "t1" }]));
    localStorage.setItem("unicampus_admin_wages", JSON.stringify([{ id: "w1" }]));
    localStorage.setItem("unicampus_admin_audit_logs", JSON.stringify([{ id: "a1" }]));
    localStorage.setItem("unicampus_admin_gradebook_policies", JSON.stringify({}));
    localStorage.setItem("unicampus_admin_notices", JSON.stringify([{ id: "n1" }]));
    localStorage.setItem("unicampus_admin_routines", JSON.stringify([{ id: "r1" }]));
    localStorage.setItem("unicampus:messenger-v2:u1", JSON.stringify([]));
    localStorage.setItem("unicampus:all-student-grades", JSON.stringify([]));
    localStorage.setItem("unicampus:course-advising", JSON.stringify([]));
    localStorage.setItem("unicampus:course-lessons-v1", JSON.stringify([]));
    localStorage.setItem("unicampus:saved-materials:u1", JSON.stringify([]));
    localStorage.setItem(
      ADMIN_SETTINGS_STORAGE_KEY,
      JSON.stringify({ institutionName: "UniCampus University" })
    );

    adminService.clearSessionCache();

    expect(localStorage.getItem("unicampus_admin_profiles")).toBeNull();
    expect(localStorage.getItem("unicampus_admin_transactions")).toBeNull();
    expect(localStorage.getItem("unicampus_admin_wages")).toBeNull();
    expect(localStorage.getItem("unicampus_admin_audit_logs")).toBeNull();
    expect(localStorage.getItem("unicampus_admin_gradebook_policies")).toBeNull();
    expect(localStorage.getItem("unicampus_admin_notices")).toBeNull();
    expect(localStorage.getItem("unicampus_admin_routines")).toBeNull();
    expect(localStorage.getItem("unicampus:messenger-v2:u1")).toBeNull();
    expect(localStorage.getItem("unicampus:all-student-grades")).toBeNull();
    expect(localStorage.getItem("unicampus:course-advising")).toBeNull();
    expect(localStorage.getItem("unicampus:course-lessons-v1")).toBeNull();
    expect(localStorage.getItem("unicampus:saved-materials:u1")).toBeNull();
    expect(localStorage.getItem(ADMIN_SETTINGS_STORAGE_KEY)).toContain(
      "UniCampus University"
    );
  });

  it("login page does not prefetch protected dashboards while unauthenticated and uses window.location.replace in live mode", () => {
    const loginSource = readFileSync(
      resolve(__dirname, "../app/login/page.tsx"),
      "utf8"
    );

    expect(loginSource).not.toContain('router.prefetch("/dashboard")');
    expect(loginSource).not.toContain('router.prefetch("/teacher/dashboard")');
    expect(loginSource).not.toContain('router.prefetch("/admin/dashboard")');
    expect(loginSource).toContain("window.location.replace(href)");
    expect(loginSource).toContain("await supabaseSyncBridge.signOut()");
  });
});
