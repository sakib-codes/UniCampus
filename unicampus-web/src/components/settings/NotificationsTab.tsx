"use client";

import { Select } from "@/components/ui/Select";

import { memo, useEffect, useState } from "react";
import { BellRing, Send } from "lucide-react";
import { Switch } from "@/components/common/Switch";
import { Button } from "@/components/ui/Button";
import {
  isWebPushSupported,
  sendPushNotification,
  showBrowserNotification,
  subscribeToWebPush,
  unsubscribeFromWebPush,
} from "@/lib/pushNotifications";
import { notifySystem } from "@/lib/systemNotifications";
import { type SettingsFormState } from "./settingsTypes";

interface NotificationsTabProps {
  form: SettingsFormState;
  isTeacher: boolean;
  onUpdateField: <K extends keyof SettingsFormState>(
    key: K,
    value: SettingsFormState[K]
  ) => void;
}

export const NotificationsTab = memo(function NotificationsTab({
  form,
  isTeacher,
  onUpdateField,
}: NotificationsTabProps) {
  const [pushSupported, setPushSupported] = useState(false);
  const [pushEnabled, setPushEnabled] = useState(false);
  const [pushBusy, setPushBusy] = useState(false);
  const [testBusy, setTestBusy] = useState(false);

  useEffect(() => {
    const supported = isWebPushSupported();
    setPushSupported(supported);
    if (supported) {
      setPushEnabled(Notification.permission === "granted");
    }
  }, []);

  const handleTogglePush = async (next: boolean) => {
    setPushBusy(true);
    try {
      if (next) {
        const result = await subscribeToWebPush();
        if (result.ok) {
          setPushEnabled(true);
          notifySystem({
            title: "Push notifications enabled",
            message: result.webPushSubscribed
              ? "Subscribed to background Web Push and live campus alerts."
              : "Browser notifications enabled for live campus alerts.",
            tone: "success",
          });
        } else {
          setPushEnabled(false);
          notifySystem({
            title: "Permission required",
            message: result.error || "Allow notifications in your browser settings.",
            tone: "warning",
          });
        }
      } else {
        await unsubscribeFromWebPush();
        setPushEnabled(false);
        notifySystem({
          title: "Push notifications paused",
          message: "This browser will no longer receive background push alerts.",
          tone: "neutral",
        });
      }
    } finally {
      setPushBusy(false);
    }
  };

  const handleSendTest = async () => {
    setTestBusy(true);
    try {
      const res = await sendPushNotification({
        title: "UniCampus Push Verified",
        body: "Push notifications are active and delivering to your account.",
        category: "system",
        action_url: "/notices",
        target_type: "user",
      });
      if (res.ok) {
        await showBrowserNotification(
          "UniCampus Push Verified",
          "Push notifications are active and delivering to your account.",
          "/notices"
        );
        notifySystem({
          title: "Test push sent",
          message: "Delivered to your account channel.",
          tone: "success",
        });
      } else {
        notifySystem({
          title: "Could not send test push",
          message: res.error || "Please try again.",
          tone: "danger",
        });
      }
    } finally {
      setTestBusy(false);
    }
  };

  return (
    <div className="rounded-2xl bg-surface border border-line p-6 space-y-5 max-w-3xl">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="text-base font-semibold text-fg">
          Notification Channels &amp; Triggers
        </h2>
        {pushEnabled && (
          <Button
            type="button"
            variant="secondary"
            size="sm"
            loading={testBusy}
            onClick={handleSendTest}
            className="min-h-[44px]"
          >
            <Send className="w-3.5 h-3.5" />
            Send Test Push
          </Button>
        )}
      </div>

      <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
        <div className="flex items-start gap-3 min-w-0">
          <div className="w-9 h-9 rounded-xl bg-brand-soft text-brand flex items-center justify-center shrink-0">
            <BellRing className="w-4 h-4" />
          </div>
          <div className="space-y-0.5 min-w-0">
            <h3 className="text-sm font-medium text-fg">
              Browser &amp; Desktop Push Alerts
            </h3>
            <p className="text-xs text-fg-muted">
              {pushSupported
                ? "Receive targeted, group, and campus-wide alerts even when switching tabs."
                : "Your current browser does not support desktop push notifications."}
            </p>
          </div>
        </div>
        <Switch
          checked={pushEnabled}
          disabled={!pushSupported || pushBusy}
          onChange={handleTogglePush}
          ariaLabel="Toggle browser push notifications"
        />
      </div>

      {isTeacher ? (
        <div className="space-y-3">
          <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
            <div className="space-y-0.5">
              <h3 className="text-sm font-medium text-fg">
                Student Direct Messages
              </h3>
              <p className="text-xs text-fg-muted">
                Notify when enrolled students send course questions or advising requests.
              </p>
            </div>
            <Switch
              checked={form.studentDirectMessages}
              onChange={(val) => onUpdateField("studentDirectMessages", val)}
              ariaLabel="Toggle student direct messages"
            />
          </div>

          <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
            <div className="space-y-0.5">
              <h3 className="text-sm font-medium text-fg">
                Exam Controller &amp; Admin Circulars
              </h3>
              <p className="text-xs text-fg-muted">
                Immediate alerts for official institutional notices and pinned mandates.
              </p>
            </div>
            <Switch
              checked={form.examControllerCirculars}
              onChange={(val) => onUpdateField("examControllerCirculars", val)}
              ariaLabel="Toggle exam controller and admin circulars"
            />
          </div>

          <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
            <div className="space-y-0.5">
              <h3 className="text-sm font-medium text-fg">
                Upcoming Class Reminders (15 min before)
              </h3>
              <p className="text-xs text-fg-muted">
                Receive a prompt with room number and attendance launch shortcut.
              </p>
            </div>
            <Switch
              checked={form.upcomingClassReminders}
              onChange={(val) => onUpdateField("upcomingClassReminders", val)}
              ariaLabel="Toggle upcoming class reminders"
            />
          </div>

          <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
            <div className="space-y-0.5">
              <h3 className="text-sm font-medium text-fg">
                Grade Submission Deadlines
              </h3>
              <p className="text-xs text-fg-muted">
                Reminders 48 hours and 12 hours before registrar gradebook lock.
              </p>
            </div>
            <Switch
              checked={form.gradeSubmissionDeadlines}
              onChange={(val) => onUpdateField("gradeSubmissionDeadlines", val)}
              ariaLabel="Toggle grade submission deadlines"
            />
          </div>

          <div className="pt-4 border-t border-line space-y-1.5 max-w-xs">
            <label
              htmlFor="settings-email-digest"
              className="block text-xs font-medium text-fg"
            >
              Email Digest Frequency
            </label>
            <Select
              id="settings-email-digest"
              ariaLabel="Email Digest Frequency"
              value={form.emailDigest}
              onChange={(val) =>
                onUpdateField(
                  "emailDigest",
                  val as SettingsFormState["emailDigest"]
                )
              }
              options={[
                { value: "Instant", label: "Instant" },
                { value: "Daily", label: "Daily Summary" },
                { value: "Off", label: "Off" },
              ]}
              size="md"
              variant="surface2"
            />
          </div>
        </div>
      ) : (
        <div className="space-y-3">
          <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
            <div className="space-y-0.5">
              <h3 className="text-sm font-medium text-fg">
                Email Announcements
              </h3>
              <p className="text-xs text-fg-muted">
                Receive official institutional notices and emergency alerts via institutional email.
              </p>
            </div>
            <Switch
              checked={form.emailAlerts}
              onChange={(val) => onUpdateField("emailAlerts", val)}
              ariaLabel="Toggle email announcements"
            />
          </div>

          <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
            <div className="space-y-0.5">
              <h3 className="text-sm font-medium text-fg">
                SMS Urgent Notifications
              </h3>
              <p className="text-xs text-fg-muted">
                Get instant SMS messages for class cancellations, exams, and payment deadlines.
              </p>
            </div>
            <Switch
              checked={form.smsAlerts}
              onChange={(val) => onUpdateField("smsAlerts", val)}
              ariaLabel="Toggle SMS urgent alerts"
            />
          </div>

          <div className="flex items-center justify-between gap-4 p-4 rounded-xl bg-canvas border border-line">
            <div className="space-y-0.5">
              <h3 className="text-sm font-medium text-fg">
                Routine &amp; Timetable Alerts
              </h3>
              <p className="text-xs text-fg-muted">
                Notify 15 minutes before active lectures start.
              </p>
            </div>
            <Switch
              checked={form.routineUpdates}
              onChange={(val) => onUpdateField("routineUpdates", val)}
              ariaLabel="Toggle routine alerts"
            />
          </div>
        </div>
      )}
    </div>
  );
});
