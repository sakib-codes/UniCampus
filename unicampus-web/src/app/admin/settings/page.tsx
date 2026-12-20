"use client";

import Link from "next/link";
import { useTheme } from "next-themes";
import { useEffect, useState, useMemo, useRef, useSyncExternalStore } from "react";
import { motion, AnimatePresence } from "framer-motion";
import { Switch } from "@/components/common/Switch";
import { executeThemeTransition } from "@/lib/themeTransition";
import {
  ALL_WEEKDAYS,
  DEFAULT_ADMIN_SETTINGS,
  WEEKDAY_FULL_NAMES,
  applyAdminDensity,
  clampSessionTimeout,
  hydrateAdminSettingsFromSupabase,
  readAdminSettings,
  saveAdminSettings,
  syncAdminDensityFromStorage,
  type AdminSettingsData,
  type WeekdayShort,
} from "@/lib/adminSettings";
import { INSTITUTION_PRESETS } from "@/lib/academicPrograms";
import {
  DEFAULT_ACADEMIC_YEAR,
  clampClassSlotDuration,
  formatAcademicTerm,
} from "@/lib/canonicalCampus";
import { adminService } from "@/lib/services/adminService";
import {
  DIAGNOSTIC_SCHEMA_TABLES,
  STORAGE_BUCKET_INVENTORY,
  supabaseSyncBridge,
  type SyncDatabaseDiagnostics,
} from "@/lib/supabase/syncBridge";
import {
  Monitor,
  Moon,
  Sun,
  ShieldCheck,
  Database,
  Key,
  ServerCrash,
  Save,
  Check,
  Lock,
  Sliders,
  CheckCircle2,
  AlertTriangle,
  Copy,
  Eye,
  EyeOff,
  Hash,
  Building2,
  Upload,
  Trash2,
  Layers,
  ArrowUpRight,
  Loader2,
  RefreshCw,
} from "lucide-react";
import { Button, PageHeader, Toast } from "@/components/ui";
import { AcademicIdFormatsPanel } from "@/components/admin/settings/AcademicIdFormatsPanel";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { SuperAdminGate } from "@/components/admin/SuperAdminGate";

type SettingsTab =
  | "branding"
  | "appearance"
  | "id_formats"
  | "security"
  | "database"
  | "api"
  | "maintenance";

const emptySubscribe = () => () => {};

export type { AdminSettingsData };
const DEFAULT_SETTINGS: AdminSettingsData = DEFAULT_ADMIN_SETTINGS;

export default function AdminSettingsPage() {
  const { theme, setTheme } = useTheme();
  const mounted = useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false
  );
  const [activeTab, setActiveTab] = useState<SettingsTab>("appearance");
  const [toastState, setToastState] = useState<{
    message: string;
    tone: "success" | "danger";
  } | null>(null);
  const { currentUser, isDemoMode, switchUserRole } = useAdminAuth();

  // Settings State & Persistence
  const [settings, setSettings] = useState<AdminSettingsData>(DEFAULT_SETTINGS);
  const [savedSettings, setSavedSettings] = useState<AdminSettingsData>(DEFAULT_SETTINGS);

  // API keys tab state
  const [copiedField, setCopiedField] = useState<string | null>(null);
  const [showAnonKey, setShowAnonKey] = useState(false);
  const copyTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  // Database diagnostics state
  const [dbDiagnostics, setDbDiagnostics] = useState<SyncDatabaseDiagnostics | null>(null);
  const [isLoadingDiagnostics, setIsLoadingDiagnostics] = useState(false);

  const envSupabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL?.trim() || "";
  const envSupabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY?.trim() || "";
  const isEnvConfigured = Boolean(envSupabaseUrl && envSupabaseAnonKey);
  const maskedAnonKey = envSupabaseAnonKey
    ? showAnonKey
      ? envSupabaseAnonKey
      : `${envSupabaseAnonKey.slice(0, 12)}••••••••••••${envSupabaseAnonKey.slice(-6)}`
    : "Not configured (Demo Mode active)";

  const runDatabaseDiagnostics = async () => {
    setIsLoadingDiagnostics(true);
    try {
      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        const liveDiag = await supabaseSyncBridge.fetchDatabaseDiagnostics();
        setDbDiagnostics(liveDiag);
      } else {
        const demoCounts: Record<string, number> = {
          profiles: adminService.getProfiles().length,
          user_roles: adminService.getProfiles().length,
          departments: adminService.getDepartments().length,
          semesters: adminService.getSemesters().length,
          subjects: adminService.getSubjects().length,
          class_routines: adminService.getRoutines().length,
          notices: adminService.getNotices().length,
          payments: adminService.getTransactions().length,
          teacher_wages: adminService.getTeacherWages().length,
        };
        const tables = DIAGNOSTIC_SCHEMA_TABLES.map((table) => ({
          table,
          rows: demoCounts[table] ?? 0,
          ok: true,
        }));
        const totalRows = tables.reduce((sum, item) => sum + (item.rows ?? 0), 0);
        setDbDiagnostics({
          isLive: false,
          latencyMs: 0,
          totalRows,
          tableCount: DIAGNOSTIC_SCHEMA_TABLES.length,
          tables,
          buckets: STORAGE_BUCKET_INVENTORY,
        });
      }
    } finally {
      setIsLoadingDiagnostics(false);
    }
  };

  // Branding logo upload state
  const [isUploadingLogo, setIsUploadingLogo] = useState(false);
  const logoInputRef = useRef<HTMLInputElement | null>(null);
  const [enabledProgramCount, setEnabledProgramCount] = useState(0);

  const handleLogoFileChange = async (
    e: React.ChangeEvent<HTMLInputElement>
  ) => {
    const file = e.target.files?.[0];
    if (!file) return;
    if (file.size > 2 * 1024 * 1024) {
      setToastState({
        message: "Logo image must be under 2 MB.",
        tone: "danger",
      });
      e.target.value = "";
      return;
    }

    setIsUploadingLogo(true);
    try {
      if (isDemoMode || !supabaseSyncBridge.isLive()) {
        const reader = new FileReader();
        reader.onload = () => {
          if (typeof reader.result === "string") {
            setSettings((prev) => ({
              ...prev,
              institutionLogoUrl: reader.result as string,
            }));
            setToastState({
              message: "Logo preview ready. Click Save Changes to apply locally.",
              tone: "success",
            });
          }
        };
        reader.readAsDataURL(file);
        return;
      }

      const uploadedUrl = await supabaseSyncBridge.uploadInstitutionLogo(file);
      if (!uploadedUrl) {
        throw new Error("Failed to upload institution logo to storage.");
      }
      setSettings((prev) => ({ ...prev, institutionLogoUrl: uploadedUrl }));
      setToastState({
        message: "Institution logo uploaded. Click Save Changes to publish across portals.",
        tone: "success",
      });
    } catch (err) {
      setToastState({
        message:
          err instanceof Error
            ? err.message
            : "Failed to upload institution logo. Please check admin permissions.",
        tone: "danger",
      });
    } finally {
      setIsUploadingLogo(false);
      e.target.value = "";
    }
  };

  // Hydrate from localStorage + live Supabase without blank flash, and revert unsaved density previews on unmount
  useEffect(() => {
    const merged = readAdminSettings();
    queueMicrotask(() => {
      setSettings(merged);
      setSavedSettings(merged);
      setEnabledProgramCount(adminService.getEnabledPrograms().length);
    });
    applyAdminDensity(merged.highDensityTable);

    void hydrateAdminSettingsFromSupabase().then((remoteMerged) => {
      setSettings(remoteMerged);
      setSavedSettings(remoteMerged);
    });

    return () => {
      if (copyTimerRef.current) {
        clearTimeout(copyTimerRef.current);
      }
      syncAdminDensityFromStorage();
    };
  }, []);

  useEffect(() => {
    if (activeTab === "database" && !dbDiagnostics && !isLoadingDiagnostics) {
      queueMicrotask(() => {
        void runDatabaseDiagnostics();
      });
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activeTab]);

  const activeTheme = mounted ? theme : undefined;

  const isDirty = useMemo(
    () => JSON.stringify(settings) !== JSON.stringify(savedSettings),
    [settings, savedSettings]
  );

  const handleSave = () => {
    const normalized = saveAdminSettings(
      settings,
      currentUser?.full_name || "Admin"
    );
    setSettings(normalized);
    setSavedSettings(normalized);
    adminService.logAction({
      category: "Access",
      title: "System Settings Updated",
      description: `Saved global institutional settings (Maintenance: ${
        normalized.maintenanceMode ? "Active" : "Off"
      }, Holidays: ${normalized.weeklyHolidays.join(", ") || "None"}).`,
      actor_name: currentUser?.full_name || "Admin",
    });
    setToastState({
      message: "System settings saved and synced across portals.",
      tone: "success",
    });
  };

  const handleReset = () => {
    setSettings(savedSettings);
    applyAdminDensity(savedSettings.highDensityTable);
    setToastState({
      message: "Changes reverted.",
      tone: "success",
    });
  };

  const handleCopy = async (field: string, text: string) => {
    try {
      await navigator.clipboard?.writeText(text);
      setCopiedField(field);
      if (copyTimerRef.current) {
        clearTimeout(copyTimerRef.current);
      }
      copyTimerRef.current = setTimeout(() => {
        setCopiedField(null);
        copyTimerRef.current = null;
      }, 2000);
    } catch {}
  };

  const tabs = [
    { id: "branding", label: "Institution & Branding", icon: Building2, statusDot: null },
    { id: "appearance", label: "Appearance & Theme", icon: Monitor, statusDot: null },
    { id: "id_formats", label: "Academic ID Formats", icon: Hash, statusDot: null },
    { id: "security", label: "Security & Auth Gate", icon: ShieldCheck, statusDot: null },
    { id: "database", label: "Database & Storage", icon: Database, statusDot: null },
    { id: "api", label: "API Keys & Webhooks", icon: Key, statusDot: null },
    {
      id: "maintenance",
      label: "Maintenance & System",
      icon: ServerCrash,
      statusDot: settings.maintenanceMode ? "danger" : null,
    },
  ] as const;

  return (
    <SuperAdminGate featureName="System Settings & Infrastructure">
      <div className="space-y-6 w-full pb-28">
        <Toast
          open={Boolean(toastState)}
          message={toastState?.message ?? ""}
          tone={toastState?.tone ?? "success"}
          durationMs={3500}
          onClose={() => setToastState(null)}
        />

        {/* Page Header Directly on Canvas */}
        <PageHeader
          title="Administrative Settings"
          description="Configure institutional branding, data storage connections, role policies, and system controls."
        />

        {/* Main Settings Grid */}
        <div className="grid grid-cols-1 md:grid-cols-12 gap-6 items-start">
          {/* Clean Borderless Left Settings Rail (Linear / GitHub / Slack pattern) */}
          <nav aria-label="Settings sections" className="md:col-span-4 lg:col-span-3 space-y-1">
            {tabs.map((tab) => {
              const Icon = tab.icon;
              const isActive = activeTab === tab.id;
              return (
                <button
                  type="button"
                  key={tab.id}
                  onClick={() => setActiveTab(tab.id as SettingsTab)}
                  className={`relative w-full h-10 text-left px-3 rounded-xl text-sm font-medium flex items-center justify-between transition-colors cursor-pointer z-10 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                    isActive
                      ? "text-fg font-semibold"
                      : "text-fg-muted hover:text-fg hover:bg-surface-2/60"
                  }`}
                >
                  {isActive && (
                    <motion.div
                      layoutId="admin-settings-tab"
                      className="absolute inset-0 bg-surface border border-line rounded-xl -z-10 shadow-2xs"
                      transition={{ duration: 0.16, ease: [0.22, 1, 0.36, 1] }}
                    />
                  )}
                  <div className="flex items-center gap-2.5 min-w-0">
                    <Icon className={`w-4 h-4 shrink-0 ${isActive ? "text-brand" : "text-fg-muted"}`} />
                    <span className="truncate">{tab.label}</span>
                  </div>
                  {tab.statusDot === "danger" && (
                    <span
                      className="px-1.5 py-0.5 rounded-md bg-danger-light text-danger text-xs font-semibold shrink-0"
                      title="Maintenance lockdown active"
                    >
                      On
                    </span>
                  )}
                </button>
              );
            })}
          </nav>

          {/* Content Pane */}
          <div className="md:col-span-8 lg:col-span-9">
            <AnimatePresence mode="wait">
              <motion.div
                key={activeTab}
                initial={{ opacity: 0, y: 8 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, y: -8 }}
                transition={{ duration: 0.18, ease: "easeOut" }}
                className="space-y-6"
              >
                {/* TAB 0: INSTITUTION & BRANDING */}
                {activeTab === "branding" && (
                  <div className="space-y-6">
                    {/* Institution Identity Fields */}
                    <div className="p-6 space-y-5 rounded-2xl bg-surface border border-line">
                      <div>
                        <h3 className="text-sm font-semibold flex items-center gap-2 text-fg">
                          <Building2 className="w-4 h-4 text-brand" aria-hidden="true" />
                          White-Label Institution Identity
                        </h3>
                        <p className="text-xs text-fg-muted mt-1">
                          Customize your school, college, or university identity across Sidebar, Login, Registration, ID Cards, Receipts, and Notice Circulars.
                        </p>
                      </div>

                      <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
                        <div className="sm:col-span-2 space-y-1.5">
                          <label
                            htmlFor="branding-inst-name"
                            className="block text-xs font-semibold text-fg-muted"
                          >
                            Institution Full Name
                          </label>
                          <input
                            id="branding-inst-name"
                            type="text"
                            value={settings.institutionName}
                            onChange={(e) =>
                              setSettings((prev) => ({
                                ...prev,
                                institutionName: e.target.value,
                              }))
                            }
                            placeholder="e.g. Dhaka Model School & College"
                            className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-muted focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                          />
                        </div>

                        <div className="space-y-1.5">
                          <label
                            htmlFor="branding-inst-short"
                            className="block text-xs font-semibold text-fg-muted"
                          >
                            Short Acronym
                          </label>
                          <input
                            id="branding-inst-short"
                            type="text"
                            maxLength={8}
                            value={settings.institutionShortName}
                            onChange={(e) =>
                              setSettings((prev) => ({
                                ...prev,
                                institutionShortName: e.target.value.toUpperCase(),
                              }))
                            }
                            placeholder="e.g. DMSC"
                            className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 border border-line text-sm font-mono text-fg placeholder:text-fg-muted focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                          />
                        </div>
                      </div>

                      <div className="space-y-1.5">
                        <label
                          htmlFor="branding-inst-tagline"
                          className="block text-xs font-semibold text-fg-muted"
                        >
                          Portal Tagline / Subtitle
                        </label>
                        <input
                          id="branding-inst-tagline"
                          type="text"
                          value={settings.institutionTagline}
                          onChange={(e) =>
                            setSettings((prev) => ({
                              ...prev,
                              institutionTagline: e.target.value,
                            }))
                          }
                          placeholder="e.g. Unified Campus ERP"
                          className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-muted focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                        />
                      </div>

                      <div className="space-y-1.5">
                        <div className="flex items-center justify-between gap-2">
                          <label
                            htmlFor="branding-academic-year"
                            className="block text-xs font-semibold text-fg-muted"
                          >
                            Active Academic Year
                          </label>
                          {settings.activeAcademicYear.trim() && (
                            <button
                              type="button"
                              onClick={() =>
                                setSettings((prev) => ({
                                  ...prev,
                                  activeAcademicYear: "",
                                }))
                              }
                              className="text-xs font-semibold text-brand hover:underline cursor-pointer"
                            >
                              Use Auto ({DEFAULT_ACADEMIC_YEAR})
                            </button>
                          )}
                        </div>
                        <input
                          id="branding-academic-year"
                          type="text"
                          maxLength={32}
                          value={settings.activeAcademicYear}
                          onChange={(e) =>
                            setSettings((prev) => ({
                              ...prev,
                              activeAcademicYear: e.target.value,
                            }))
                          }
                          placeholder={`Auto (${DEFAULT_ACADEMIC_YEAR}) — or enter e.g. ${DEFAULT_ACADEMIC_YEAR}-${Number(DEFAULT_ACADEMIC_YEAR) + 1}`}
                          className="w-full min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 border border-line text-sm text-fg placeholder:text-fg-muted focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none"
                        />
                        <p className="text-xs text-fg-muted">
                          Currently displaying:{" "}
                          <span className="font-semibold text-fg">
                            {formatAcademicTerm(settings.activeAcademicYear)}
                          </span>
                          . Leave blank to update automatically with the calendar year.
                        </p>
                      </div>
                    </div>

                    {/* Logo Upload + Live Sidebar Preview */}
                    <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
                      {/* Logo Uploader */}
                      <div className="p-6 space-y-4 rounded-2xl bg-surface border border-line flex flex-col justify-between">
                        <div className="space-y-3">
                          <div>
                            <h3 className="text-sm font-semibold text-fg">
                              Institution Crest / Logo
                            </h3>
                            <p className="text-xs text-fg-muted mt-0.5">
                              PNG, JPG, or WebP (max 2 MB). Square transparent logos look sharpest.
                            </p>
                          </div>

                          <div className="flex items-center gap-4 p-4 rounded-xl bg-surface-2 border border-line">
                            <div className="w-14 h-14 rounded-xl bg-brand-soft border border-brand/30 flex items-center justify-center overflow-hidden shrink-0">
                              {settings.institutionLogoUrl ? (
                                /* eslint-disable-next-line @next/next/no-img-element */
                                <img
                                  src={settings.institutionLogoUrl}
                                  alt={settings.institutionName || "Institution logo"}
                                  className="w-full h-full object-contain p-1"
                                />
                              ) : (
                                <span className="text-base font-mono font-semibold text-brand">
                                  {(settings.institutionShortName || "UC").slice(0, 3)}
                                </span>
                              )}
                            </div>

                            <div className="min-w-0 flex-1 space-y-1">
                              <div className="text-xs font-semibold text-fg truncate">
                                {settings.institutionLogoUrl
                                  ? "Custom logo active"
                                  : "Using monogram emblem"}
                              </div>
                              <p className="text-xs text-fg-muted">
                                Synced to Supabase Storage &amp; rendered across all portals.
                              </p>
                            </div>
                          </div>
                        </div>

                        <div className="flex flex-wrap items-center gap-2.5 pt-2">
                          <input
                            ref={logoInputRef}
                            type="file"
                            accept="image/png,image/jpeg,image/webp"
                            onChange={handleLogoFileChange}
                            className="hidden"
                          />
                          <Button
                            variant="primary"
                            size="sm"
                            disabled={isUploadingLogo}
                            leftIcon={
                              isUploadingLogo ? (
                                <Loader2 className="w-4 h-4 animate-spin" />
                              ) : (
                                <Upload className="w-4 h-4" />
                              )
                            }
                            onClick={() => logoInputRef.current?.click()}
                          >
                            {isUploadingLogo ? "Uploading..." : "Upload Logo"}
                          </Button>
                          {settings.institutionLogoUrl && (
                            <Button
                              variant="danger"
                              size="sm"
                              leftIcon={<Trash2 className="w-4 h-4" />}
                              onClick={() =>
                                setSettings((prev) => ({
                                  ...prev,
                                  institutionLogoUrl: null,
                                }))
                              }
                            >
                              Remove
                            </Button>
                          )}
                        </div>
                      </div>

                      {/* Live Sidebar Preview */}
                      <div className="p-6 space-y-4 rounded-2xl bg-surface border border-line flex flex-col justify-between">
                        <div className="space-y-3">
                          <div>
                            <h3 className="text-sm font-semibold text-fg">
                              Live Sidebar Preview
                            </h3>
                            <p className="text-xs text-fg-muted mt-0.5">
                              Real-time preview of how your brand header appears in the navigation rail.
                            </p>
                          </div>

                          <div className="rounded-xl bg-canvas border border-line p-4 space-y-3">
                            <div className="flex items-center gap-3 p-3 rounded-xl bg-surface border border-line">
                              <div className="w-10 h-10 rounded-xl bg-brand text-on-brand flex items-center justify-center overflow-hidden shrink-0">
                                {settings.institutionLogoUrl ? (
                                  /* eslint-disable-next-line @next/next/no-img-element */
                                  <img
                                    src={settings.institutionLogoUrl}
                                    alt="Sidebar logo preview"
                                    className="w-full h-full object-contain bg-surface p-0.5"
                                  />
                                ) : (
                                  <span className="text-xs font-mono font-semibold">
                                    {(settings.institutionShortName || "UC").slice(0, 3)}
                                  </span>
                                )}
                              </div>
                              <div className="min-w-0">
                                <div className="text-sm font-semibold text-fg truncate">
                                  {settings.institutionName.trim() || "UniCampus"}
                                </div>
                                <div className="text-xs text-fg-muted truncate">
                                  {settings.institutionTagline.trim() || "Unified Campus ERP"}
                                </div>
                              </div>
                            </div>

                            <div className="space-y-1.5 px-1">
                              <div className="h-7 rounded-lg bg-brand-soft border border-brand/25 px-3 flex items-center text-xs font-semibold text-brand">
                                Dashboard Overview
                              </div>
                              <div className="h-7 rounded-lg bg-surface-2 px-3 flex items-center text-xs text-fg-muted">
                                Academic Programs &amp; Units
                              </div>
                            </div>
                          </div>
                        </div>

                        <div className="pt-2 border-t border-line flex items-center justify-between gap-3">
                          <div className="min-w-0">
                            <div className="text-xs font-semibold text-fg flex items-center gap-1.5">
                              <Layers className="w-3.5 h-3.5 text-brand" aria-hidden="true" />
                              <span className="truncate">
                                {INSTITUTION_PRESETS[settings.institutionPreset]?.label || "University"}
                              </span>
                            </div>
                            <p className="text-xs text-fg-muted tabular-nums">
                              {enabledProgramCount} active{" "}
                              {enabledProgramCount === 1 ? "program" : "programs"} configured
                            </p>
                          </div>
                          <Link
                            href="/admin/programs"
                            className="min-h-[40px] px-3.5 py-2 rounded-xl bg-brand-soft hover:bg-brand/15 text-brand border border-brand/30 text-xs font-semibold inline-flex items-center gap-1.5 shrink-0 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                          >
                            <span>Manage Programs</span>
                            <ArrowUpRight className="w-3.5 h-3.5" aria-hidden="true" />
                          </Link>
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* TAB 1B: ACADEMIC ID FORMATS */}
                {activeTab === "id_formats" && (
                  <AcademicIdFormatsPanel
                    settings={settings}
                    onChange={setSettings}
                    actorName={currentUser?.full_name || "Admin"}
                    onSettingsPersisted={(normalized) => {
                      setSettings(normalized);
                      setSavedSettings(normalized);
                    }}
                    onNotify={(msg) =>
                      setToastState({ message: msg, tone: "success" })
                    }
                  />
                )}

                {/* TAB 1: APPEARANCE */}
                {activeTab === "appearance" && (
                  <div className="space-y-6">
                    {/* Theme Preference */}
                    <div className="p-6 space-y-5 rounded-2xl bg-surface border border-line">
                      <div>
                        <h3 className="text-sm font-semibold flex items-center gap-2 text-fg">
                          <Monitor className="w-4 h-4 text-brand" />
                          Desktop Interface Color Theme
                        </h3>
                        <p className="text-xs text-fg-muted mt-1">
                          Choose between Dark and Light mode. Calibrated for low eye strain during long academic sessions.
                        </p>
                      </div>

                      <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                        {/* Dark Mode */}
                        <button
                          type="button"
                          suppressHydrationWarning
                          onClick={(e) =>
                            executeThemeTransition({ theme: "dark", event: e, setTheme, currentTheme: theme })
                          }
                          className={`p-4 rounded-xl border text-left flex flex-col gap-2 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                            activeTheme === "dark"
                              ? "border-brand ring-1 ring-brand/40 bg-surface-2 text-fg"
                              : "bg-surface border-line hover:border-fg-subtle"
                          }`}
                        >
                          {/* Miniature CSS wireframe UI preview for Dark Mode */}
                          <div
                            className="h-16 w-full rounded-lg border p-1.5 flex gap-1.5 overflow-hidden select-none"
                            style={{ backgroundColor: "rgb(11, 11, 16)", borderColor: "rgb(38, 38, 48)" }}
                            aria-hidden="true"
                          >
                            <div
                              className="w-4 h-full rounded flex flex-col gap-1 p-0.5 shrink-0"
                              style={{ backgroundColor: "rgb(21, 21, 29)" }}
                            >
                              <div className="w-full h-1 rounded-sm" style={{ backgroundColor: "rgb(124, 120, 255)" }} />
                              <div className="w-full h-1 rounded-sm" style={{ backgroundColor: "rgb(38, 38, 48)" }} />
                              <div className="w-full h-1 rounded-sm" style={{ backgroundColor: "rgb(38, 38, 48)" }} />
                            </div>
                            <div className="flex-1 flex flex-col gap-1 min-w-0">
                              <div
                                className="h-2.5 w-full rounded-sm border flex items-center justify-end px-1"
                                style={{ backgroundColor: "rgb(21, 21, 29)", borderColor: "rgb(38, 38, 48)" }}
                              >
                                <div className="w-1.5 h-1.5 rounded-full" style={{ backgroundColor: "rgb(124, 120, 255)" }} />
                              </div>
                              <div className="grid grid-cols-2 gap-1 flex-1">
                                <div className="h-full rounded-sm border" style={{ backgroundColor: "rgb(21, 21, 29)", borderColor: "rgb(38, 38, 48)" }} />
                                <div className="h-full rounded-sm border" style={{ backgroundColor: "rgb(21, 21, 29)", borderColor: "rgb(38, 38, 48)" }} />
                              </div>
                            </div>
                          </div>
                          <div className="flex items-center justify-between w-full">
                            <div className="flex items-center gap-2">
                              <div className="w-7 h-7 rounded-lg flex items-center justify-center text-brand border bg-surface border-line">
                                <Moon className="w-4 h-4" />
                              </div>
                              <span className="text-sm font-semibold text-fg">Dark Mode</span>
                            </div>
                            <Check
                              className={`w-4 h-4 text-brand transition-opacity ${
                                activeTheme === "dark" ? "opacity-100" : "opacity-0"
                              }`}
                              aria-hidden={activeTheme !== "dark"}
                            />
                          </div>
                          <p className="text-xs text-fg-muted">Calm Campus balanced dark contrast</p>
                        </button>

                        {/* Light Mode */}
                        <button
                          type="button"
                          suppressHydrationWarning
                          onClick={(e) =>
                            executeThemeTransition({ theme: "light", event: e, setTheme, currentTheme: theme })
                          }
                          className={`p-4 rounded-xl border text-left flex flex-col gap-2 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                            activeTheme === "light"
                              ? "border-brand ring-1 ring-brand/40 bg-surface-2 text-fg"
                              : "bg-surface border-line hover:border-fg-subtle"
                          }`}
                        >
                          {/* Miniature CSS wireframe UI preview for Light Mode */}
                          <div
                            className="h-16 w-full rounded-lg border p-1.5 flex gap-1.5 overflow-hidden select-none"
                            style={{ backgroundColor: "rgb(245, 245, 250)", borderColor: "rgb(231, 231, 240)" }}
                            aria-hidden="true"
                          >
                            <div
                              className="w-4 h-full rounded flex flex-col gap-1 p-0.5 shrink-0"
                              style={{ backgroundColor: "rgb(255, 255, 255)" }}
                            >
                              <div className="w-full h-1 rounded-sm" style={{ backgroundColor: "rgb(96, 91, 255)" }} />
                              <div className="w-full h-1 rounded-sm" style={{ backgroundColor: "rgb(231, 231, 240)" }} />
                              <div className="w-full h-1 rounded-sm" style={{ backgroundColor: "rgb(231, 231, 240)" }} />
                            </div>
                            <div className="flex-1 flex flex-col gap-1 min-w-0">
                              <div
                                className="h-2.5 w-full rounded-sm border flex items-center justify-end px-1"
                                style={{ backgroundColor: "rgb(255, 255, 255)", borderColor: "rgb(231, 231, 240)" }}
                              >
                                <div className="w-1.5 h-1.5 rounded-full" style={{ backgroundColor: "rgb(96, 91, 255)" }} />
                              </div>
                              <div className="grid grid-cols-2 gap-1 flex-1">
                                <div className="h-full rounded-sm border" style={{ backgroundColor: "rgb(255, 255, 255)", borderColor: "rgb(231, 231, 240)" }} />
                                <div className="h-full rounded-sm border" style={{ backgroundColor: "rgb(255, 255, 255)", borderColor: "rgb(231, 231, 240)" }} />
                              </div>
                            </div>
                          </div>
                          <div className="flex items-center justify-between w-full">
                            <div className="flex items-center gap-2">
                              <div className="w-7 h-7 rounded-lg flex items-center justify-center text-warning border bg-surface border-line">
                                <Sun className="w-4 h-4" />
                              </div>
                              <span className="text-sm font-semibold text-fg">Light Mode</span>
                            </div>
                            <Check
                              className={`w-4 h-4 text-brand transition-opacity ${
                                activeTheme === "light" ? "opacity-100" : "opacity-0"
                              }`}
                              aria-hidden={activeTheme !== "light"}
                            />
                          </div>
                          <p className="text-xs text-fg-muted">High clarity daytime presentation</p>
                        </button>

                        {/* System Synchronized */}
                        <button
                          type="button"
                          suppressHydrationWarning
                          onClick={(e) =>
                            executeThemeTransition({ theme: "system", event: e, setTheme, currentTheme: theme })
                          }
                          className={`p-4 rounded-xl border text-left flex flex-col gap-2 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                            activeTheme === "system"
                              ? "border-brand ring-1 ring-brand/40 bg-surface-2 text-fg"
                              : "bg-surface border-line hover:border-fg-subtle"
                          }`}
                        >
                          {/* Miniature CSS wireframe UI preview for System (split) */}
                          <div
                            className="h-16 w-full rounded-lg border overflow-hidden select-none flex"
                            style={{ borderColor: "rgb(231, 231, 240)" }}
                            aria-hidden="true"
                          >
                            {/* Light half */}
                            <div className="w-1/2 h-full p-1.5 flex gap-1" style={{ backgroundColor: "rgb(245, 245, 250)" }}>
                              <div className="w-3 h-full rounded p-0.5 shrink-0" style={{ backgroundColor: "rgb(255, 255, 255)" }}>
                                <div className="w-full h-1 rounded-sm" style={{ backgroundColor: "rgb(96, 91, 255)" }} />
                              </div>
                              <div className="flex-1 flex flex-col gap-1 min-w-0">
                                <div className="h-2 w-full rounded-sm" style={{ backgroundColor: "rgb(255, 255, 255)" }} />
                                <div className="h-full rounded-sm" style={{ backgroundColor: "rgb(255, 255, 255)" }} />
                              </div>
                            </div>
                            {/* Dark half */}
                            <div className="w-1/2 h-full p-1.5 flex gap-1 border-l" style={{ backgroundColor: "rgb(11, 11, 16)", borderColor: "rgb(38, 38, 48)" }}>
                              <div className="flex-1 flex flex-col gap-1 min-w-0">
                                <div className="h-2 w-full rounded-sm" style={{ backgroundColor: "rgb(21, 21, 29)" }} />
                                <div className="h-full rounded-sm" style={{ backgroundColor: "rgb(21, 21, 29)" }} />
                              </div>
                              <div className="w-3 h-full rounded p-0.5 shrink-0" style={{ backgroundColor: "rgb(21, 21, 29)" }}>
                                <div className="w-full h-1 rounded-sm" style={{ backgroundColor: "rgb(124, 120, 255)" }} />
                              </div>
                            </div>
                          </div>
                          <div className="flex items-center justify-between w-full">
                            <div className="flex items-center gap-2">
                              <div className="w-7 h-7 rounded-lg flex items-center justify-center border bg-surface border-line text-fg-muted">
                                <Monitor className="w-4 h-4" />
                              </div>
                              <span className="text-sm font-semibold text-fg">System Sync</span>
                            </div>
                            <Check
                              className={`w-4 h-4 text-brand transition-opacity ${
                                activeTheme === "system" ? "opacity-100" : "opacity-0"
                              }`}
                              aria-hidden={activeTheme !== "system"}
                            />
                          </div>
                          <p className="text-xs text-fg-muted">Follows system OS configuration</p>
                        </button>
                      </div>
                    </div>

                    {/* Data Density & Layout preferences */}
                    <div className="p-6 space-y-4 rounded-2xl bg-surface border border-line">
                      <h3 className="text-sm font-semibold flex items-center gap-2 text-fg">
                        <Sliders className="w-4 h-4 text-brand" />
                        Information Density &amp; Layout
                      </h3>

                      <div className="divide-y divide-line">
                        <div className="py-3 flex items-center justify-between gap-4">
                          <div>
                            <div className="text-sm font-medium text-fg">High-Density Data Tables</div>
                            <div className="text-xs text-fg-muted">
                              Compact row heights and tabular key values for high-volume transactions
                            </div>
                          </div>
                          <Switch
                            checked={settings.highDensityTable}
                            onChange={(val) => {
                              setSettings((prev) => ({ ...prev, highDensityTable: val }));
                              document.documentElement.setAttribute(
                                "data-density",
                                val ? "compact" : "comfortable"
                              );
                            }}
                            ariaLabel="Toggle high density data tables"
                          />
                        </div>

                        <div className="py-3 flex items-center justify-between gap-4">
                          <div>
                            <div className="text-sm font-medium text-fg">Instant Desktop Push Notifications</div>
                            <div className="text-xs text-fg-muted">
                              Receive toasts when new students submit approval requests or fee slips
                            </div>
                          </div>
                          <Switch
                            checked={settings.pushNotifications}
                            onChange={(val) =>
                              setSettings((prev) => ({ ...prev, pushNotifications: val }))
                            }
                            ariaLabel="Toggle instant push notifications"
                          />
                        </div>
                      </div>
                    </div>

                    {/* Weekly Holidays (Campus Off-Days) */}
                    <div className="p-6 space-y-4 rounded-2xl bg-surface border border-line">
                      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
                        <div>
                          <h3 className="text-sm font-semibold text-fg">
                            Weekly Holidays (Campus Off-Days)
                          </h3>
                          <p className="text-xs text-fg-muted mt-1">
                            Selected days are hidden across all Admin, Faculty, and Student timetables and schedules.
                          </p>
                        </div>
                        <span className="text-xs font-medium text-fg-muted tabular-nums shrink-0">
                          {7 - settings.weeklyHolidays.length} working days / week
                        </span>
                      </div>

                      <div className="grid grid-cols-4 sm:grid-cols-7 gap-2">
                        {ALL_WEEKDAYS.map((day: WeekdayShort) => {
                          const isHoliday = settings.weeklyHolidays.includes(day);
                          return (
                            <button
                              key={day}
                              type="button"
                              aria-pressed={isHoliday}
                              title={`${WEEKDAY_FULL_NAMES[day]}: ${isHoliday ? "Weekly Holiday" : "Working Day"}`}
                              onClick={() => {
                                setSettings((prev) => {
                                  const exists = prev.weeklyHolidays.includes(day);
                                  if (!exists && prev.weeklyHolidays.length >= 6) {
                                    setToastState({
                                      message:
                                        "At least 1 working day must remain active.",
                                      tone: "danger",
                                    });
                                    return prev;
                                  }
                                  const next = exists
                                    ? prev.weeklyHolidays.filter((d) => d !== day)
                                    : [...prev.weeklyHolidays, day];
                                  return { ...prev, weeklyHolidays: next };
                                });
                              }}
                              className={`h-12 rounded-xl border text-xs font-semibold flex flex-col items-center justify-center gap-0.5 transition-colors cursor-pointer focus:outline-none ${
                                isHoliday
                                  ? "bg-danger-light border-danger/35 text-danger"
                                  : "bg-surface-2 border-line text-fg hover:border-brand/40"
                              }`}
                            >
                              <span>{day}</span>
                              <span className="text-xs font-medium opacity-80">
                                {isHoliday ? "Holiday" : "Active"}
                              </span>
                            </button>
                          );
                        })}
                      </div>
                    </div>
                  </div>
                )}

                {/* TAB 2: SECURITY */}
                {activeTab === "security" && (
                  <div className="space-y-6">
                    <div className="p-6 space-y-5 rounded-2xl bg-surface border border-line">
                      <div className="flex flex-wrap items-center justify-between gap-3">
                        <div>
                          <h3 className="text-sm font-semibold flex items-center gap-2 text-fg">
                            <Lock className="w-4 h-4 text-success" />
                            Role-Based Access Control (RBAC) &amp; Gate
                          </h3>
                          <p className="text-xs text-fg-muted mt-1">
                            Role-based access control and identity verification.
                          </p>
                        </div>
                        <span className="px-3 py-1 rounded-full bg-success-light text-success border border-success/20 text-xs font-sans font-semibold">
                          RBAC Active
                        </span>
                      </div>

                      <div className="p-4 rounded-xl bg-canvas border border-line space-y-3">
                        <div className="flex items-center justify-between">
                          <span className="text-xs font-semibold text-fg-muted">Active Admin Identity</span>
                          <span className="text-xs font-sans text-brand font-semibold">
                            {currentUser?.role?.toUpperCase()}
                          </span>
                        </div>
                        <div className="flex items-center justify-between text-xs text-fg-muted">
                          <span>Full Name</span>
                          <span className="font-semibold text-fg">{currentUser?.full_name}</span>
                        </div>
                        <div className="flex items-center justify-between text-xs text-fg-muted">
                          <span>Email Address</span>
                          <span className="font-sans text-fg-muted">{currentUser?.email}</span>
                        </div>
                        <div className="flex items-center justify-between text-xs text-fg-muted">
                          <span>Approval Status</span>
                          <span className="text-success font-semibold flex items-center gap-1">
                            <CheckCircle2 className="w-3.5 h-3.5" /> Approved
                          </span>
                        </div>
                      </div>

                      {/* Session Timeout */}
                      <div className="pt-2 space-y-2">
                        <label
                          htmlFor="admin-session-timeout"
                          className="block text-sm font-medium text-fg"
                        >
                          Idle Session Expiration (Minutes)
                        </label>
                        <input
                          id="admin-session-timeout"
                          type="number"
                          min={5}
                          max={1440}
                          value={settings.sessionTimeoutMinutes}
                          onChange={(e) =>
                            setSettings((prev) => ({
                              ...prev,
                              sessionTimeoutMinutes: Number(e.target.value),
                            }))
                          }
                          onBlur={() =>
                            setSettings((prev) => ({
                              ...prev,
                              sessionTimeoutMinutes: clampSessionTimeout(prev.sessionTimeoutMinutes),
                            }))
                          }
                          className="w-full sm:w-48 min-h-[44px] px-3 py-2 font-sans tabular-nums rounded-xl bg-canvas border border-line text-fg placeholder:text-fg-muted text-sm focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                        />
                        <p className="text-xs text-fg-muted mt-1">
                          Administrators will be asked to re-authenticate after continuous inactivity (5–1440 minutes).
                        </p>
                      </div>

                      {/* Class Period Duration */}
                      <div className="pt-4 border-t border-line space-y-3">
                        <div className="space-y-1">
                          <label
                            htmlFor="admin-class-slot-duration"
                            className="block text-sm font-medium text-fg"
                          >
                            Class Period Duration (Minutes)
                          </label>
                          <p className="text-xs text-fg-muted">
                            Single theory class uses 1 slot; lab classes automatically span 2 consecutive slots.
                          </p>
                        </div>
                        <div className="flex flex-wrap gap-2">
                          {[30, 40, 45, 50, 60].map((mins) => {
                            const active = settings.classSlotDurationMinutes === mins;
                            return (
                              <button
                                key={mins}
                                type="button"
                                onClick={() =>
                                  setSettings((prev) => ({
                                    ...prev,
                                    classSlotDurationMinutes: mins,
                                  }))
                                }
                                className={`min-h-[44px] px-3.5 py-2 rounded-xl border text-xs font-semibold tabular-nums transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                                  active
                                    ? "bg-brand-soft border-brand text-brand"
                                    : "bg-canvas border-line text-fg hover:border-brand/50"
                                }`}
                              >
                                {mins}m
                              </button>
                            );
                          })}
                        </div>
                        <div className="flex flex-wrap items-center gap-3">
                          <input
                            id="admin-class-slot-duration"
                            type="number"
                            min={20}
                            max={180}
                            value={settings.classSlotDurationMinutes}
                            onChange={(e) =>
                              setSettings((prev) => ({
                                ...prev,
                                classSlotDurationMinutes: Number(e.target.value),
                              }))
                            }
                            onBlur={() =>
                              setSettings((prev) => ({
                                ...prev,
                                classSlotDurationMinutes: clampClassSlotDuration(
                                  prev.classSlotDurationMinutes
                                ),
                              }))
                            }
                            className="w-full sm:w-36 min-h-[44px] px-3 py-2 font-sans tabular-nums rounded-xl bg-canvas border border-line text-fg placeholder:text-fg-muted text-sm focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                          />
                          <p className="text-xs font-medium text-fg-muted tabular-nums">
                            Single Theory Class: {clampClassSlotDuration(settings.classSlotDurationMinutes)} min • Lab Class (2 slots): {clampClassSlotDuration(settings.classSlotDurationMinutes) * 2} min
                          </p>
                        </div>
                      </div>

                      {/* Role Preview Control */}
                      <div className="pt-4 border-t border-line space-y-3">
                        <div className="text-sm font-medium text-fg">
                          Switch Portal Preview Role
                        </div>
                        {isDemoMode ? (
                          <>
                            <p className="text-xs text-fg-muted mt-1">
                              Demo Mode only: switch your local preview persona to evaluate route gating and approval redirects.
                            </p>
                            <div className="flex flex-wrap gap-2">
                              <button
                                type="button"
                                onClick={() => switchUserRole("admin", true)}
                                className="min-h-[44px] px-3.5 py-2 rounded-xl bg-success-light border border-success/30 text-success text-xs font-semibold hover:opacity-90 transition-opacity cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                              >
                                System Administrator
                              </button>
                              <button
                                type="button"
                                onClick={() => switchUserRole("teacher", true)}
                                className="min-h-[44px] px-3.5 py-2 rounded-xl bg-brand-soft border border-brand/30 text-brand text-xs font-semibold hover:opacity-90 transition-opacity cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                              >
                                Faculty (Teacher)
                              </button>
                              <button
                                type="button"
                                onClick={() => switchUserRole("student", true)}
                                className="min-h-[44px] px-3.5 py-2 rounded-xl bg-surface-2 border border-line text-fg text-xs font-semibold hover:bg-canvas transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                              >
                                Student Account
                              </button>
                              <button
                                type="button"
                                onClick={() => switchUserRole("admin", false)}
                                className="min-h-[44px] px-3.5 py-2 rounded-xl bg-danger-light border border-danger/30 text-danger text-xs font-semibold hover:opacity-90 transition-opacity cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                              >
                                Restricted Admin (Pending Approval)
                              </button>
                            </div>
                          </>
                        ) : (
                          <div className="p-4 rounded-xl bg-canvas border border-line flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                            <div className="space-y-1 min-w-0">
                              <p className="text-xs font-semibold text-fg">
                                Live Mode Role Switcher Disabled
                              </p>
                              <p className="text-xs text-fg-muted">
                                Demo role switching is blocked when connected to Supabase Auth. Use{" "}
                                <strong className="text-fg">Role Preview</strong> on any verified account in User Accounts.
                              </p>
                            </div>
                            <Link
                              href="/admin/users"
                              className="min-h-[44px] px-4 py-2 rounded-xl bg-brand-soft hover:bg-brand/15 text-brand border border-brand/30 text-xs font-semibold inline-flex items-center gap-1.5 shrink-0 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                            >
                              <span>Open Role Preview</span>
                              <ArrowUpRight className="w-3.5 h-3.5" aria-hidden="true" />
                            </Link>
                          </div>
                        )}
                      </div>
                    </div>
                  </div>
                )}

                {/* TAB 3: DATABASE */}
                {activeTab === "database" && (
                  <div className="space-y-6">
                    <div className="p-6 space-y-5 rounded-2xl bg-surface border border-line">
                      <div className="flex flex-wrap items-center justify-between gap-3">
                        <div>
                          <h3 className="text-sm font-semibold flex items-center gap-2 text-fg">
                            <Database className="w-4 h-4 text-brand" />
                            PostgreSQL Database Cluster &amp; Storage
                          </h3>
                          <p className="text-xs text-fg-muted mt-1">
                            {dbDiagnostics?.isLive
                              ? "Live row counts, round-trip latency, and verified Supabase schemas."
                              : "Local Demo Mode counts across core institutional schemas and storage buckets."}
                          </p>
                        </div>
                        <div className="flex items-center gap-2">
                          <Button
                            variant="secondary"
                            size="sm"
                            loading={isLoadingDiagnostics}
                            leftIcon={<RefreshCw className="w-3.5 h-3.5" />}
                            onClick={() => void runDatabaseDiagnostics()}
                          >
                            Refresh
                          </Button>
                          <span className="flex items-center gap-1.5 text-xs font-semibold text-success bg-success-light border border-success/20 px-2.5 py-1 rounded-full">
                            <span className="w-1.5 h-1.5 rounded-full bg-success" />
                            {dbDiagnostics?.isLive ? "Live Connected" : "Demo Mode"}
                          </span>
                        </div>
                      </div>

                      <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                        <div className="p-4 rounded-xl bg-canvas border border-line">
                          <div className="text-xs font-sans text-fg-muted">Total Rows Indexed</div>
                          <div className="text-xl font-sans tabular-nums font-bold mt-1 text-fg">
                            {dbDiagnostics ? dbDiagnostics.totalRows.toLocaleString() : "—"}
                          </div>
                          <div className="text-xs text-success mt-1">
                            Across {dbDiagnostics?.tableCount ?? DIAGNOSTIC_SCHEMA_TABLES.length} core schemas
                          </div>
                        </div>
                        <div className="p-4 rounded-xl bg-canvas border border-line">
                          <div className="text-xs font-sans text-fg-muted">Storage Buckets</div>
                          <div className="text-xl font-sans tabular-nums font-bold mt-1 text-fg">
                            {STORAGE_BUCKET_INVENTORY.length} Provisioned
                          </div>
                          <div className="text-xs mt-1 text-fg-muted">Public &amp; Private Storage</div>
                        </div>
                        <div className="p-4 rounded-xl bg-canvas border border-line">
                          <div className="text-xs font-sans text-fg-muted">Query Latency</div>
                          <div className="text-xl font-sans tabular-nums font-bold mt-1 text-fg">
                            {isLoadingDiagnostics
                              ? "..."
                              : dbDiagnostics?.isLive
                              ? `${dbDiagnostics.latencyMs} ms`
                              : "Local Cache"}
                          </div>
                          <div className="text-xs text-success mt-1">
                            {dbDiagnostics?.isLive ? "Measured Supabase RTT" : "Offline Demo Storage"}
                          </div>
                        </div>
                      </div>

                      <div className="pt-2 space-y-3">
                        <div className="text-sm font-medium text-fg">
                          Supabase Storage Buckets ({STORAGE_BUCKET_INVENTORY.length})
                        </div>
                        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2.5 text-xs">
                          {(dbDiagnostics?.buckets ?? STORAGE_BUCKET_INVENTORY).map((bucket) => (
                            <div
                              key={bucket.name}
                              className="p-3 rounded-xl bg-canvas border border-line space-y-1"
                            >
                              <div className="flex items-center justify-between gap-2">
                                <span className="font-mono font-semibold text-fg truncate">
                                  {bucket.name}
                                </span>
                                <span
                                  className={`px-2 py-0.5 rounded-full text-xs font-semibold shrink-0 ${
                                    bucket.visibility === "Public"
                                      ? "bg-success-light text-success"
                                      : "bg-brand-soft text-brand"
                                  }`}
                                >
                                  {bucket.visibility}
                                </span>
                              </div>
                              <p className="text-xs text-fg-muted">{bucket.purpose}</p>
                            </div>
                          ))}
                        </div>
                      </div>

                      <div className="pt-2 space-y-3">
                        <div className="text-sm font-medium text-fg">Schema Integrity Check</div>
                        <div className="grid grid-cols-2 sm:grid-cols-3 gap-2 text-xs font-sans">
                          {(
                            dbDiagnostics?.tables ??
                            DIAGNOSTIC_SCHEMA_TABLES.map((table) => ({
                              table,
                              rows: null,
                              ok: true,
                            }))
                          ).map((item) => (
                            <div
                              key={item.table}
                              className="p-2.5 rounded-xl bg-canvas border border-line flex items-center justify-between gap-2 text-fg"
                            >
                              <span className="truncate font-mono text-xs">{item.table}</span>
                              <div className="flex items-center gap-1.5 shrink-0">
                                {item.rows !== null && (
                                  <span className="text-xs text-fg-muted tabular-nums">
                                    {item.rows}
                                  </span>
                                )}
                                {item.ok ? (
                                  <Check className="w-3.5 h-3.5 text-success shrink-0" />
                                ) : (
                                  <AlertTriangle className="w-3.5 h-3.5 text-warning shrink-0" />
                                )}
                              </div>
                            </div>
                          ))}
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* TAB 4: API KEYS */}
                {activeTab === "api" && (
                  <div className="space-y-6">
                    <div className="p-6 space-y-5 rounded-2xl bg-surface border border-line">
                      <div className="flex flex-wrap items-center justify-between gap-3">
                        <div>
                          <h3 className="text-sm font-semibold flex items-center gap-2 text-fg">
                            <Key className="w-4 h-4 text-brand" />
                            Database Project Credentials &amp; API Keys
                          </h3>
                          <p className="text-xs text-fg-muted mt-1">
                            Runtime environment status for public Supabase client keys.
                          </p>
                        </div>
                        <span
                          className={`px-3 py-1 rounded-full text-xs font-semibold border ${
                            isEnvConfigured
                              ? "bg-success-light text-success border-success/25"
                              : "bg-warning-light text-warning border-warning/25"
                          }`}
                        >
                          {isEnvConfigured ? "Configured (Live Mode)" : "Not configured (Demo Mode active)"}
                        </span>
                      </div>

                      <div className="space-y-4">
                        <div className="space-y-1.5">
                          <label
                            htmlFor="admin-db-endpoint"
                            className="block text-sm font-medium text-fg"
                          >
                            NEXT_PUBLIC_SUPABASE_URL
                          </label>
                          <div className="relative flex items-center">
                            <input
                              id="admin-db-endpoint"
                              type="text"
                              readOnly
                              value={envSupabaseUrl || "Not configured (Demo Mode active)"}
                              className="w-full min-h-[44px] px-3.5 pr-24 py-2.5 font-sans rounded-xl bg-canvas border border-line text-fg placeholder:text-fg-muted text-sm focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                            />
                            <div className="absolute right-2 flex items-center">
                              <button
                                type="button"
                                disabled={!envSupabaseUrl}
                                onClick={() => {
                                  if (envSupabaseUrl) {
                                    void handleCopy("endpoint", envSupabaseUrl);
                                  }
                                }}
                                className="h-8 px-2.5 rounded-lg inline-flex items-center justify-center gap-1 text-xs font-medium text-fg-muted hover:text-fg hover:bg-surface-2 disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer select-none focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                              >
                                {copiedField === "endpoint" ? (
                                  <span className="flex items-center gap-1 text-success">
                                    <Check className="w-3.5 h-3.5" />
                                    Copied!
                                  </span>
                                ) : (
                                  <span className="flex items-center gap-1">
                                    <Copy className="w-3.5 h-3.5" />
                                    Copy
                                  </span>
                                )}
                              </button>
                            </div>
                          </div>
                        </div>

                        <div className="space-y-1.5">
                          <label
                            htmlFor="admin-anon-key"
                            className="block text-sm font-medium text-fg"
                          >
                            NEXT_PUBLIC_SUPABASE_ANON_KEY
                          </label>
                          <div className="relative flex items-center">
                            <input
                              id="admin-anon-key"
                              type="text"
                              readOnly
                              value={maskedAnonKey}
                              className="w-full min-h-[44px] px-3.5 pr-32 py-2.5 font-sans rounded-xl bg-canvas border border-line text-fg placeholder:text-fg-muted text-sm focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                            />
                            <div className="absolute right-2 flex items-center gap-1">
                              <button
                                type="button"
                                disabled={!envSupabaseAnonKey}
                                onClick={() => setShowAnonKey((prev) => !prev)}
                                title={showAnonKey ? "Hide API key" : "Show API key"}
                                aria-label={showAnonKey ? "Hide API key" : "Show API key"}
                                className="h-8 w-8 rounded-lg flex items-center justify-center text-fg-muted hover:text-fg hover:bg-surface-2 disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                              >
                                {showAnonKey ? (
                                  <EyeOff className="w-4 h-4" />
                                ) : (
                                  <Eye className="w-4 h-4" />
                                )}
                              </button>
                              <button
                                type="button"
                                disabled={!envSupabaseAnonKey}
                                onClick={() => {
                                  if (envSupabaseAnonKey) {
                                    void handleCopy("anon_key", envSupabaseAnonKey);
                                  }
                                }}
                                className="h-8 px-2.5 rounded-lg inline-flex items-center justify-center gap-1 text-xs font-medium text-fg-muted hover:text-fg hover:bg-surface-2 disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer select-none focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                              >
                                {copiedField === "anon_key" ? (
                                  <span className="flex items-center gap-1 text-success">
                                    <Check className="w-3.5 h-3.5" />
                                    Copied!
                                  </span>
                                ) : (
                                  <span className="flex items-center gap-1">
                                    <Copy className="w-3.5 h-3.5" />
                                    Copy
                                  </span>
                                )}
                              </button>
                            </div>
                          </div>
                        </div>
                      </div>
                    </div>
                  </div>
                )}

                {/* TAB 5: MAINTENANCE & DANGER ZONE */}
                {activeTab === "maintenance" && (
                  <div className="space-y-6">
                    <div className="p-6 space-y-5 rounded-2xl bg-surface border border-danger/30">
                      <div className="flex flex-wrap items-center justify-between gap-3">
                        <div>
                          <h3 className="text-sm font-semibold text-danger flex items-center gap-2">
                            <AlertTriangle className="w-4 h-4 text-danger" />
                            Campus Maintenance Lockdown Mode
                          </h3>
                          <p className="text-xs text-fg-muted mt-1">
                            Locks student and faculty portals with a maintenance banner during grading periods or financial audits.
                          </p>
                        </div>
                        <span
                          className={`text-xs font-sans px-3 py-1 rounded-full font-semibold border ${
                            settings.maintenanceMode
                              ? "bg-danger-light text-danger border-danger/40"
                              : "bg-surface-2 text-fg-muted border-line"
                          }`}
                        >
                          {settings.maintenanceMode ? "Lockdown Enabled" : "Normal Operations"}
                        </span>
                      </div>

                      <div className="p-4 rounded-xl bg-canvas border border-line flex flex-col sm:flex-row sm:items-center justify-between gap-4">
                        <div>
                          <div className="text-sm font-medium text-fg">System Maintenance Toggle</div>
                          <div className="text-xs mt-0.5 text-fg-muted">
                            Only verified Administrators will retain console access.
                          </div>
                        </div>
                        <div className="flex items-center gap-3">
                          <span className="text-xs font-semibold text-fg-muted">
                            {settings.maintenanceMode ? "Lockdown Enabled" : "Normal Mode"}
                          </span>
                          <Switch
                            checked={settings.maintenanceMode}
                            onChange={(val) =>
                              setSettings((prev) => ({ ...prev, maintenanceMode: val }))
                            }
                            ariaLabel="Toggle campus maintenance lockdown mode"
                          />
                        </div>
                      </div>

                      {settings.maintenanceMode && (
                        <div className="space-y-2">
                          <label
                            htmlFor="admin-maintenance-msg"
                            className="block text-sm font-medium text-fg"
                          >
                            Public Maintenance Notice Message
                          </label>
                          <input
                            id="admin-maintenance-msg"
                            type="text"
                            value={settings.maintenanceReason}
                            onChange={(e) =>
                              setSettings((prev) => ({
                                ...prev,
                                maintenanceReason: e.target.value,
                              }))
                            }
                            className="w-full min-h-[44px] px-3.5 py-2.5 rounded-xl bg-canvas border border-danger/40 text-fg placeholder:text-fg-muted text-sm focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15"
                          />
                        </div>
                      )}
                    </div>
                  </div>
                )}
              </motion.div>
            </AnimatePresence>
          </div>
        </div>

        {/* Floating / Sticky Dirty-State Save Bar */}
        <AnimatePresence>
          {isDirty && (
            <motion.div
              initial={{ opacity: 0, y: 24, scale: 0.95 }}
              animate={{ opacity: 1, y: 0, scale: 1 }}
              exit={{ opacity: 0, y: 24, scale: 0.95 }}
              transition={{ duration: 0.16, ease: "easeOut" }}
              className="fixed bottom-6 left-1/2 -translate-x-1/2 z-50 w-[92%] max-w-xl bg-surface border border-warning/40 shadow-sm rounded-2xl p-3 sm:p-4 flex items-center justify-between gap-3 text-fg"
            >
              <div className="flex items-center gap-2.5 min-w-0">
                <span className="w-2.5 h-2.5 rounded-full bg-warning animate-pulse shrink-0" />
                <div className="min-w-0">
                  <p className="text-sm font-semibold text-fg truncate">
                    Unsaved changes
                  </p>
                  <p className="text-xs text-fg-muted truncate hidden sm:block">
                    You have unsaved changes in administrative settings.
                  </p>
                </div>
              </div>
              <div className="flex items-center gap-2 shrink-0">
                <Button
                  variant="ghost"
                  size="sm"
                  onClick={handleReset}
                >
                  Reset
                </Button>
                <Button
                  variant="primary"
                  size="sm"
                  leftIcon={<Save className="w-4 h-4" />}
                  onClick={handleSave}
                >
                  Save Changes
                </Button>
              </div>
            </motion.div>
          )}
        </AnimatePresence>
      </div>
    </SuperAdminGate>
  );
}
