"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import {
  Bell,
  BookOpen,
  Check,
  Languages,
  RotateCcw,
  Save,
  ShieldCheck,
  User,
} from "lucide-react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { useLanguage } from "@/context/LanguageContext";
import { getDictionary } from "@/lib/i18n";
import { BilingualToggle } from "@/components/ui/BilingualToggle";
import { Button } from "@/components/ui/Button";
import { Card } from "@/components/ui/Card";
import { Tabs, TabPanel, TabOption } from "@/components/ui/Tabs";
import { Toast } from "@/components/ui/Toast";
import { resolveFacultyIdentity, resolveStudentIdentity } from "@/lib/activeIdentity";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import {
  adminService,
  PROGRAMS_UPDATED_EVENT,
} from "@/lib/services/adminService";
import { supabaseSyncBridge, type SyncMfaStatus } from "@/lib/supabase/syncBridge";
import {
  GeneralTab,
  TeachingTab,
  NotificationsTab,
  SecurityTab,
  type SettingsTab,
  type SettingsFormState,
} from "@/components/settings";

function extractNotificationPrefs(
  raw: Record<string, unknown> | null | undefined
): Partial<SettingsFormState> {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const out: Partial<SettingsFormState> = {};
  if (typeof raw.studentDirectMessages === "boolean") {
    out.studentDirectMessages = raw.studentDirectMessages;
  }
  if (typeof raw.examControllerCirculars === "boolean") {
    out.examControllerCirculars = raw.examControllerCirculars;
  }
  if (typeof raw.upcomingClassReminders === "boolean") {
    out.upcomingClassReminders = raw.upcomingClassReminders;
  }
  if (typeof raw.gradeSubmissionDeadlines === "boolean") {
    out.gradeSubmissionDeadlines = raw.gradeSubmissionDeadlines;
  }
  if (
    raw.emailDigest === "Instant" ||
    raw.emailDigest === "Daily" ||
    raw.emailDigest === "Off"
  ) {
    out.emailDigest = raw.emailDigest;
  }
  if (typeof raw.emailAlerts === "boolean") out.emailAlerts = raw.emailAlerts;
  if (typeof raw.smsAlerts === "boolean") out.smsAlerts = raw.smsAlerts;
  if (typeof raw.routineUpdates === "boolean") out.routineUpdates = raw.routineUpdates;
  return out;
}

function buildNotificationPrefsPayload(form: SettingsFormState): Record<string, unknown> {
  return {
    studentDirectMessages: form.studentDirectMessages,
    examControllerCirculars: form.examControllerCirculars,
    upcomingClassReminders: form.upcomingClassReminders,
    gradeSubmissionDeadlines: form.gradeSubmissionDeadlines,
    emailDigest: form.emailDigest,
    emailAlerts: form.emailAlerts,
    smsAlerts: form.smsAlerts,
    routineUpdates: form.routineUpdates,
  };
}

export default function SettingsPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { locale, setLocale, t } = useLanguage();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const isTeacher = currentUser?.role === "teacher";
  const isAdmin = currentUser?.role === "admin";
  const [metaTick, setMetaTick] = useState(0);

  useEffect(() => {
    const bump = () => setMetaTick((v) => v + 1);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, bump);
    window.addEventListener("unicampus:departments-updated", bump);
    return () => {
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, bump);
      window.removeEventListener("unicampus:departments-updated", bump);
    };
  }, []);

  const departments = useMemo(() => {
    void metaTick;
    return adminService.getDepartments();
  }, [metaTick]);
  const programs = useMemo(() => {
    void metaTick;
    return adminService.getPrograms();
  }, [metaTick]);
  const subjects = useMemo(() => {
    void metaTick;
    return adminService.getSubjects();
  }, [metaTick]);

  const student = useMemo(
    () => resolveStudentIdentity(currentUser, isDemoMode, departments, programs, subjects),
    [currentUser, isDemoMode, departments, programs, subjects]
  );
  const faculty = useMemo(
    () => resolveFacultyIdentity(currentUser, isDemoMode, departments, subjects, programs),
    [currentUser, isDemoMode, departments, subjects, programs]
  );

  const resolvedName = isTeacher
    ? faculty.name
    : isAdmin
    ? currentUser?.full_name || "Administrator"
    : student.name;
  const resolvedEmail = isTeacher
    ? faculty.email
    : isAdmin
    ? currentUser?.email || ""
    : student.email;
  const resolvedDepartment = isTeacher
    ? faculty.departmentName
    : isAdmin
    ? currentUser?.department_name || "Central Administration"
    : student.departmentName;
  const resolvedPhone = isTeacher ? faculty.phone : student.phone;
  const resolvedEmergency = isTeacher
    ? currentUser?.emergency_phone || "Next of Kin: Not provided"
    : student.emergencyPhone;

  const isLiveMfa = !isDemoMode && supabaseSyncBridge.isLive();
  const initialForm = useMemo<SettingsFormState>(
    () => ({
      displayName: resolvedName,
      phone: resolvedPhone,
      officeRoom: faculty.office,
      campus: "permanent",
      emergencyContact: resolvedEmergency,
      defaultAvailability: "In Office",
      autoInClassStatus: true,
      qrInterval: "15s",
      lateGracePeriod: "10 min",
      enableBackupPin: true,
      allowAdvisingRequests: true,
      autoSaveGradebook: true,
      studentDirectMessages: true,
      examControllerCirculars: true,
      upcomingClassReminders: true,
      gradeSubmissionDeadlines: true,
      emailDigest: "Daily",
      emailAlerts: true,
      smsAlerts: false,
      routineUpdates: true,
      twoFactor: isDemoMode,
      ...extractNotificationPrefs(currentUser?.notification_preferences),
    }),
    [
      currentUser?.notification_preferences,
      faculty.office,
      isDemoMode,
      resolvedEmergency,
      resolvedName,
      resolvedPhone,
    ]
  );

  const [savedSnapshot, setSavedSnapshot] = useState<SettingsFormState>(initialForm);
  const [form, setForm] = useState<SettingsFormState>(initialForm);
  const [activeTab, setActiveTab] = useState<SettingsTab>("general");
  const [mfaStatus, setMfaStatus] = useState<SyncMfaStatus | null>(null);
  const [mfaLoading, setMfaLoading] = useState<boolean>(isLiveMfa);

  const settingsStorageKey = useMemo(
    () => `unicampus:user-settings:${currentUser?.id || "default"}`,
    [currentUser?.id]
  );

  const refreshMfaStatus = useCallback(async () => {
    if (!isLiveMfa) {
      setMfaLoading(false);
      return;
    }
    setMfaLoading(true);
    try {
      const status = await supabaseSyncBridge.getMfaStatus();
      setMfaStatus(status);
      setForm((prev) => ({ ...prev, twoFactor: status.enabled }));
      setSavedSnapshot((prev) => ({ ...prev, twoFactor: status.enabled }));
    } finally {
      setMfaLoading(false);
    }
  }, [isLiveMfa]);

  useEffect(() => {
    const dbPrefs = extractNotificationPrefs(currentUser?.notification_preferences);
    try {
      const raw = localStorage.getItem(settingsStorageKey);
      if (raw) {
        const parsed = JSON.parse(raw) as Partial<SettingsFormState>;
        const merged: SettingsFormState = {
          ...initialForm,
          ...parsed,
          ...dbPrefs,
          displayName: parsed.displayName || initialForm.displayName,
          phone: parsed.phone || initialForm.phone,
          emergencyContact: parsed.emergencyContact || initialForm.emergencyContact,
          twoFactor: isLiveMfa ? initialForm.twoFactor : Boolean(parsed.twoFactor ?? initialForm.twoFactor),
        };
        queueMicrotask(() => {
          setForm((prev) => ({
            ...merged,
            twoFactor: isLiveMfa ? prev.twoFactor : merged.twoFactor,
          }));
          setSavedSnapshot((prev) => ({
            ...merged,
            twoFactor: isLiveMfa ? prev.twoFactor : merged.twoFactor,
          }));
        });
        return;
      }
    } catch {
      // ignore storage errors
    }
    queueMicrotask(() => {
      setForm((prev) => ({
        ...initialForm,
        twoFactor: isLiveMfa ? prev.twoFactor : initialForm.twoFactor,
      }));
      setSavedSnapshot((prev) => ({
        ...initialForm,
        twoFactor: isLiveMfa ? prev.twoFactor : initialForm.twoFactor,
      }));
    });
  }, [currentUser?.notification_preferences, initialForm, isLiveMfa, settingsStorageKey]);

  useEffect(() => {
    queueMicrotask(() => {
      void refreshMfaStatus();
    });
  }, [refreshMfaStatus]);

  const [currentPassword, setCurrentPassword] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [hasPassword, setHasPassword] = useState(true);
  const [otherSessionsActive, setOtherSessionsActive] = useState(true);

  useEffect(() => {
    if (isDemoMode || !supabaseSyncBridge.isLive()) return;
    let active = true;
    void supabaseSyncBridge.getPasswordStatus().then((res) => {
      if (active) setHasPassword(res.hasPassword);
    });
    return () => {
      active = false;
    };
  }, [isDemoMode]);
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone?: "success" | "danger";
  }>({
    open: false,
    message: "",
    tone: "success",
  });

  const isDirty = useMemo(() => {
    if (isLiveMfa) {
      return (
        JSON.stringify({ ...form, twoFactor: false }) !==
        JSON.stringify({ ...savedSnapshot, twoFactor: false })
      );
    }
    return JSON.stringify(form) !== JSON.stringify(savedSnapshot);
  }, [form, isLiveMfa, savedSnapshot]);

  const updateField = useCallback(
    <K extends keyof SettingsFormState>(key: K, value: SettingsFormState[K]) => {
      setForm((prev) => ({ ...prev, [key]: value }));
    },
    []
  );

  const handleSave = async () => {
    if (isMaintenanceLocked) {
      setToast({
        open: true,
        tone: "danger",
        message: maintenanceReason,
      });
      return;
    }
    setSavedSnapshot(form);
    try {
      localStorage.setItem(settingsStorageKey, JSON.stringify(form));
    } catch {
      // ignore storage errors
    }
    if (currentUser?.id) {
      const notificationPrefs = buildNotificationPrefsPayload(form);
      adminService.updateProfile(
        currentUser.id,
        {
          full_name: form.displayName.trim() || currentUser.full_name,
          phone: form.phone.trim() || currentUser.phone,
          emergency_phone: form.emergencyContact.trim() || currentUser.emergency_phone,
          notification_preferences: notificationPrefs,
        },
        form.displayName.trim() || currentUser.full_name
      );
      if (isLiveMfa) {
        const ok = await supabaseSyncBridge.updateSelfProfile(currentUser.id, {
          full_name: form.displayName.trim() || currentUser.full_name,
          phone: form.phone.trim() || currentUser.phone,
          emergency_phone: form.emergencyContact.trim() || currentUser.emergency_phone,
          notification_preferences: notificationPrefs,
        });
        if (!ok) {
          setToast({
            open: true,
            tone: "danger",
            message: t.settings.savedLocallyToast,
          });
          return;
        }
      }
    }
    setToast({
      open: true,
      tone: "success",
      message: t.settings.savedSyncedToast,
    });
  };

  const handleDiscard = () => {
    setForm(savedSnapshot);
    setToast({ open: true, tone: "success", message: t.settings.discardedToast });
  };

  const handleNotifyPhotoSync = useCallback(() => {
    if (isMaintenanceLocked) {
      setToast({
        open: true,
        tone: "danger",
        message: maintenanceReason,
      });
      return;
    }
    setToast({
      open: true,
      tone: "success",
      message: "Photo upload is synced with the Institutional ID Portal.",
    });
  }, [isMaintenanceLocked, maintenanceReason]);

  const handlePasswordSubmit = useCallback(
    async (e: React.FormEvent) => {
      e.preventDefault();
      if (isMaintenanceLocked) {
        setToast({
          open: true,
          tone: "danger",
          message: maintenanceReason,
        });
        return;
      }
      if (hasPassword && !currentPassword) {
        setToast({
          open: true,
          tone: "danger",
          message: "Enter your current password to confirm this change.",
        });
        return;
      }
      if (
        newPassword.length < 8 ||
        !/\d/.test(newPassword) ||
        !/[A-Z]/.test(newPassword)
      ) {
        setToast({
          open: true,
          tone: "danger",
          message:
            "Password must be at least 8 characters. Include a number and a capital letter.",
        });
        return;
      }
      if (newPassword !== confirmPassword) {
        setToast({
          open: true,
          tone: "danger",
          message: "New password entries do not match. Re-enter the same password twice.",
        });
        return;
      }
      if (!isDemoMode && supabaseSyncBridge.isLive()) {
        if (hasPassword) {
          if (!resolvedEmail) {
            setToast({
              open: true,
              tone: "danger",
              message: "Unable to resolve your account email for password verification.",
            });
            return;
          }
          const verifyRes = await supabaseSyncBridge.verifyCurrentPassword(
            resolvedEmail,
            currentPassword
          );
          if (!verifyRes.ok) {
            setToast({
              open: true,
              tone: "danger",
              message: verifyRes.error || "Current password is incorrect.",
            });
            return;
          }
        }
        const res = await supabaseSyncBridge.updateUserPassword(newPassword);
        if (!res.ok) {
          setToast({
            open: true,
            tone: "danger",
            message: res.error || "Could not update password on Supabase Auth.",
          });
          return;
        }
      }
      const wasSettingFirstPassword = !hasPassword;
      setHasPassword(true);
      setCurrentPassword("");
      setNewPassword("");
      setConfirmPassword("");
      setToast({
        open: true,
        tone: "success",
        message: wasSettingFirstPassword
          ? "Account password set successfully. You can now sign in with your email and password."
          : "Account password updated successfully.",
      });
    },
    [
      confirmPassword,
      currentPassword,
      hasPassword,
      isDemoMode,
      isMaintenanceLocked,
      maintenanceReason,
      newPassword,
      resolvedEmail,
    ]
  );

  const handleSignOutOtherSessions = useCallback(async () => {
    if (isMaintenanceLocked) {
      setToast({
        open: true,
        tone: "danger",
        message: maintenanceReason,
      });
      return;
    }
    if (!isDemoMode && supabaseSyncBridge.isLive()) {
      const res = await supabaseSyncBridge.signOutOtherSessions();
      if (!res.ok) {
        setToast({
          open: true,
          tone: "danger",
          message: res.error || "Failed to revoke other active sessions.",
        });
        return;
      }
    }
    setOtherSessionsActive(false);
    setToast({
      open: true,
      tone: "success",
      message: "Signed out of all other sessions.",
    });
  }, [isDemoMode, isMaintenanceLocked, maintenanceReason]);

  const tabs: TabOption<SettingsTab>[] = isTeacher
    ? [
        { id: "general", label: t.settings.tabGeneral, icon: <User className="w-3.5 h-3.5" /> },
        {
          id: "teaching",
          label: t.settings.tabTeaching,
          icon: <BookOpen className="w-3.5 h-3.5" />,
        },
        {
          id: "notifications",
          label: t.settings.tabNotifications,
          icon: <Bell className="w-3.5 h-3.5" />,
        },
        {
          id: "security",
          label: t.settings.tabSecurity,
          icon: <ShieldCheck className="w-3.5 h-3.5" />,
        },
      ]
    : [
        { id: "general", label: t.settings.tabGeneral, icon: <User className="w-3.5 h-3.5" /> },
        {
          id: "notifications",
          label: t.settings.tabNotifications,
          icon: <Bell className="w-3.5 h-3.5" />,
        },
        {
          id: "security",
          label: t.settings.tabSecurity,
          icon: <ShieldCheck className="w-3.5 h-3.5" />,
        },
      ];

  return (
    <div className="w-full space-y-6 pb-16">
      {/* Header with Dirty-State Save Bar */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl md:text-3xl font-semibold text-fg tracking-tight">
            {t.settings.pageTitle}
          </h1>
          <p className="text-xs sm:text-sm text-fg-muted mt-1 font-sans">
            {isTeacher
              ? t.settings.teacherSubtitle
              : t.settings.defaultSubtitle}
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2.5 self-start md:self-auto">
          {!isDirty ? (
            <span className="inline-flex items-center gap-1.5 text-xs font-medium text-fg-muted mr-1">
              <Check className="w-3.5 h-3.5 text-success" />
              <span>{t.settings.allChangesSaved}</span>
            </span>
          ) : (
            <Button variant="secondary" size="sm" onClick={handleDiscard}>
              <RotateCcw className="w-3.5 h-3.5" />
              <span>{t.settings.discard}</span>
            </Button>
          )}

          <Button
            variant="primary"
            size="sm"
            disabled={!isDirty || isMaintenanceLocked}
            onClick={() => void handleSave()}
            className={
              isDirty && !isMaintenanceLocked
                ? "bg-brand text-on-brand hover:bg-brand-hover"
                : "opacity-50 cursor-not-allowed"
            }
          >
            <Save className="w-3.5 h-3.5" />
            <span>{t.settings.savePreferences}</span>
          </Button>
        </div>
      </div>

      {/* Tabs */}
      <div className="w-full max-w-full overflow-x-auto">
        <Tabs<SettingsTab>
          tabs={tabs}
          value={activeTab}
          onChange={setActiveTab}
          variant="segmented"
          size="sm"
          ariaLabel="Settings sections"
        />
      </div>

      <TabPanel tabKey={activeTab}>
        {activeTab === "general" && (
          <div className="space-y-6">
            <Card className="p-5 sm:p-6">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
                <div className="flex items-start gap-3">
                  <div className="w-10 h-10 rounded-xl bg-brand-soft text-brand flex items-center justify-center shrink-0">
                    <Languages className="w-5 h-5" aria-hidden="true" />
                  </div>
                  <div>
                    <h2 className="text-base font-semibold text-fg">
                      {t.settings.languageTitle}
                    </h2>
                    <p className="text-xs sm:text-sm text-fg-muted mt-0.5">
                      {t.settings.languageSubtitle}
                    </p>
                  </div>
                </div>
                <div className="flex items-center gap-3 self-start sm:self-center shrink-0">
                  <span className="text-xs font-medium text-fg-muted">
                    {t.settings.languageLabel}
                  </span>
                  <BilingualToggle
                    value={locale}
                    onChange={(next) => {
                      setLocale(next);
                      setToast({
                        open: true,
                        tone: "success",
                        message: getDictionary(next).settings.languageSavedToast,
                      });
                    }}
                    layoutId="settings-bilingual-toggle"
                  />
                </div>
              </div>
            </Card>
            <GeneralTab
              form={form}
              isTeacher={isTeacher}
              isAdmin={isAdmin}
              isMaintenanceLocked={isMaintenanceLocked}
              resolvedEmail={resolvedEmail}
              resolvedDepartment={resolvedDepartment}
              teacherCode={faculty.facultyCode}
              studentId={student.studentId}
              designation={faculty.designation}
              batch={student.batch}
              onUpdateField={updateField}
              onNotifyPhotoSync={handleNotifyPhotoSync}
            />
          </div>
        )}

        {activeTab === "teaching" && isTeacher && (
          <TeachingTab
            form={form}
            gradingScale={faculty.gradingScale}
            onUpdateField={updateField}
          />
        )}

        {activeTab === "notifications" && (
          <NotificationsTab
            form={form}
            isTeacher={isTeacher}
            onUpdateField={updateField}
          />
        )}

        {activeTab === "security" && (
          <SecurityTab
            twoFactor={isLiveMfa ? Boolean(mfaStatus?.enabled) : form.twoFactor}
            currentPassword={currentPassword}
            newPassword={newPassword}
            confirmPassword={confirmPassword}
            hasPassword={hasPassword}
            otherSessionsActive={otherSessionsActive}
            isDemoMode={isDemoMode}
            isLiveMfa={isLiveMfa}
            mfaLoading={mfaLoading}
            mfaStatus={mfaStatus}
            isMaintenanceLocked={isMaintenanceLocked}
            onToggleTwoFactor={(val) => {
              updateField("twoFactor", val);
              if (isLiveMfa) {
                setSavedSnapshot((prev) => ({ ...prev, twoFactor: val }));
              }
            }}
            onRefreshMfa={refreshMfaStatus}
            onNotify={(message, tone = "success") =>
              setToast({ open: true, message, tone })
            }
            onCurrentPasswordChange={setCurrentPassword}
            onNewPasswordChange={setNewPassword}
            onConfirmPasswordChange={setConfirmPassword}
            onPasswordSubmit={handlePasswordSubmit}
            onSignOutOtherSessions={handleSignOutOtherSessions}
          />
        )}
      </TabPanel>

      <Toast
        open={toast.open}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
        tone={toast.tone || "success"}
        message={toast.message}
        durationMs={3500}
      />
    </div>
  );
}
