"use client";

import { useState, useEffect, useRef, useCallback, useMemo } from "react";
import { motion } from "framer-motion";
import {
  Camera,
  CameraOff,
  CheckCircle2,
  AlertCircle,
  ShieldCheck,
  KeyRound,
  RefreshCw,
  Zap,
  UserCheck,
  CalendarClock,
} from "lucide-react";
import jsQR from "jsqr";
import {
  getActiveSession,
  getLiveSessionsLocal,
  normalizeAttendanceSection,
  submitStudentCheckIn,
  subscribeToAttendance,
  ActiveAttendanceSession,
  StudentRosterRecord,
} from "@/lib/attendanceService";
import { supabaseSyncBridge } from "@/lib/supabase/syncBridge";
import { useAdminAuth } from "@/context/AdminAuthContext";
import { CANONICAL_STUDENT } from "@/lib/canonicalCampus";
import { Modal } from "@/components/ui/Modal";
import { Collapse } from "@/components/ui/Collapse";
import { Button } from "@/components/ui/Button";
import { Select } from "@/components/ui/Select";
import { EmptyState } from "@/components/ui/EmptyState";

interface AttendanceScannerModalProps {
  isOpen: boolean;
  onClose: () => void;
  onSuccess?: (
    student: StudentRosterRecord,
    session: ActiveAttendanceSession
  ) => void;
}

export default function AttendanceScannerModal({
  isOpen,
  onClose,
  onSuccess,
}: AttendanceScannerModalProps) {
  const { currentUser, isDemoMode } = useAdminAuth();

  const studentName =
    currentUser?.full_name || (isDemoMode ? CANONICAL_STUDENT.name : "Student");
  const studentId =
    (currentUser as unknown as { student_id?: string })?.student_id ||
    (isDemoMode ? CANONICAL_STUDENT.studentId : "Pending ID");

  const [activeTab, setActiveTab] = useState<"camera" | "pin" | "sync">("camera");
  const effectiveTab: "camera" | "pin" | "sync" =
    !isDemoMode && activeTab === "sync" ? "camera" : activeTab;
  const [liveSessions, setLiveSessions] = useState<ActiveAttendanceSession[]>(
    () => (isDemoMode ? [getActiveSession()] : [])
  );
  const [selectedSessionKey, setSelectedSessionKey] = useState<string>("");
  const [isLoadingSessions, setIsLoadingSessions] = useState(false);

  const session = useMemo<ActiveAttendanceSession>(() => {
    if (liveSessions.length > 0) {
      const matched = liveSessions.find(
        (s) => (s.dbSessionId || s.sessionId) === selectedSessionKey
      );
      if (matched) return matched;
      return liveSessions[0];
    }
    return getActiveSession();
  }, [liveSessions, selectedSessionKey]);

  const activeSessionKey = session.dbSessionId || "";

  // Camera State
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const animationFrameRef = useRef<number | null>(null);
  const [cameraActive, setCameraActive] = useState(false);
  const [cameraError, setCameraError] = useState<string | null>(null);

  // PIN Input
  const [pinDigits, setPinDigits] = useState<string[]>(["", "", "", "", "", ""]);
  const pinInputRefs = useRef<(HTMLInputElement | null)[]>([]);

  // Verification & Status
  const [isVerifying, setIsVerifying] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [verifiedStudent, setVerifiedStudent] =
    useState<StudentRosterRecord | null>(null);
  const [isSuccess, setIsSuccess] = useState(false);

  const loadLiveSessions = useCallback(async () => {
    if (!isDemoMode && supabaseSyncBridge.isLive()) {
      setIsLoadingSessions(true);
      try {
        const rows = await supabaseSyncBridge.fetchLiveAttendanceSessions();
        const mapped = rows.map((r) => ({
          ...r.session,
          dbSessionId: r.dbSessionId,
        })) as ActiveAttendanceSession[];
        setLiveSessions(mapped);
        setSelectedSessionKey((prev) => {
          if (prev && mapped.some((s) => (s.dbSessionId || s.sessionId) === prev)) {
            return prev;
          }
          return mapped[0]?.dbSessionId || mapped[0]?.sessionId || "";
        });
      } finally {
        setIsLoadingSessions(false);
      }
      return;
    }

    const local = getLiveSessionsLocal();
    const list = local.length > 0 ? local : [getActiveSession()];
    setLiveSessions(list);
    setSelectedSessionKey((prev) => {
      if (prev && list.some((s) => (s.dbSessionId || s.sessionId) === prev)) {
        return prev;
      }
      return list[0]?.dbSessionId || list[0]?.sessionId || "";
    });
  }, [isDemoMode]);

  useEffect(() => {
    if (!isOpen) return;
    queueMicrotask(() => {
      void loadLiveSessions();
    });

    const unsubscribe = subscribeToAttendance(
      (event) => {
        if (event.session) {
          const updatedSession = event.session;
          setLiveSessions((prev) => {
            const key = updatedSession.dbSessionId || updatedSession.sessionId;
            const exists = prev.some(
              (s) => (s.dbSessionId || s.sessionId) === key
            );
            if (!exists) return [updatedSession, ...prev];
            return prev.map((s) =>
              (s.dbSessionId || s.sessionId) === key ? updatedSession : s
            );
          });
        }
      },
      activeSessionKey ? { sessionKey: activeSessionKey } : undefined
    );

    return () => {
      unsubscribe();
    };
  }, [activeSessionKey, isOpen, loadLiveSessions]);

  const stopCamera = useCallback(() => {
    if (animationFrameRef.current) {
      cancelAnimationFrame(animationFrameRef.current);
      animationFrameRef.current = null;
    }
    if (streamRef.current) {
      streamRef.current.getTracks().forEach((track) => track.stop());
      streamRef.current = null;
    }
    if (videoRef.current) {
      videoRef.current.srcObject = null;
    }
    setCameraActive(false);
  }, []);

  const handleSuccess = useCallback(
    (
      student: StudentRosterRecord,
      activeSession: ActiveAttendanceSession
    ) => {
      setVerifiedStudent(student);
      setIsSuccess(true);
      setIsVerifying(false);
      setErrorMessage(null);
      stopCamera();
      if (onSuccess) {
        onSuccess(student, activeSession);
      }
    },
    [onSuccess, stopCamera]
  );

  const executeVerification = useCallback(
    async (payload: { token?: string; pin?: string; method: "QR" | "PIN" }) => {
      setIsVerifying(true);
      setErrorMessage(null);

      try {
        const result = await submitStudentCheckIn({
          sessionKey: activeSessionKey || undefined,
          studentId,
          name: studentName,
          method: payload.method,
          token: payload.token,
          pin: payload.pin,
        });

        if (result.success && result.student) {
          handleSuccess(result.student, result.session || session);
        } else {
          setIsVerifying(false);
          setErrorMessage(result.error || "Attendance verification failed.");
        }
      } catch {
        setIsVerifying(false);
        setErrorMessage("Attendance verification failed. Please try again.");
      }
    },
    [activeSessionKey, handleSuccess, session, studentId, studentName]
  );

  // Self-contained camera frame scanning loop
  useEffect(() => {
    let animId: number | null = null;

    const runScan = () => {
      if (!videoRef.current || !canvasRef.current || !cameraActive) return;

      const video = videoRef.current;
      const canvas = canvasRef.current;
      const ctx = canvas.getContext("2d", { willReadFrequently: true });

      if (video.readyState === video.HAVE_ENOUGH_DATA && ctx) {
        canvas.width = video.videoWidth;
        canvas.height = video.videoHeight;
        ctx.drawImage(video, 0, 0, canvas.width, canvas.height);

        const imageData = ctx.getImageData(0, 0, canvas.width, canvas.height);
        const code = jsQR(imageData.data, imageData.width, imageData.height, {
          inversionAttempts: "dontInvert",
        });

        if (code && code.data) {
          void executeVerification({ token: code.data, method: "QR" });
          return;
        }
      }

      animId = requestAnimationFrame(runScan);
    };

    if (cameraActive) {
      animId = requestAnimationFrame(runScan);
    }

    return () => {
      if (animId !== null) {
        cancelAnimationFrame(animId);
      }
    };
  }, [cameraActive, executeVerification]);

  const startCamera = useCallback(async () => {
    setCameraError(null);
    try {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        throw new Error("WebRTC not supported on this browser");
      }

      const stream = await navigator.mediaDevices.getUserMedia({
        video: {
          facingMode: "environment",
          width: { ideal: 640 },
          height: { ideal: 480 },
        },
      });

      streamRef.current = stream;
      if (videoRef.current) {
        videoRef.current.srcObject = stream;
        videoRef.current.play();
        setCameraActive(true);
      }
    } catch (err: unknown) {
      console.warn("Camera start fallback:", err);
      setCameraActive(false);
      setCameraError(
        (err as { name?: string }).name === "NotAllowedError"
          ? isDemoMode
            ? "Camera permission was denied. Please allow camera access or use the 1-Click Sync tab."
            : "Camera permission was denied. Please allow camera access or enter the 6-Digit PIN."
          : isDemoMode
          ? "No camera device detected. Use 1-Click Classroom Sync or PIN below."
          : "No camera device detected. Use the 6-Digit PIN tab to check in."
      );
    }
  }, [isDemoMode]);

  const hasAvailableLiveSession = isDemoMode || liveSessions.length > 0;

  useEffect(() => {
    if (
      isOpen &&
      effectiveTab === "camera" &&
      !isSuccess &&
      hasAvailableLiveSession
    ) {
      queueMicrotask(() => {
        void startCamera();
      });
    } else {
      queueMicrotask(() => {
        stopCamera();
      });
    }

    return () => {
      stopCamera();
    };
  }, [
    isOpen,
    effectiveTab,
    isSuccess,
    hasAvailableLiveSession,
    startCamera,
    stopCamera,
  ]);

  const handlePinChange = (index: number, value: string) => {
    if (!/^[0-9]?$/.test(value)) return;
    const newDigits = [...pinDigits];
    newDigits[index] = value;
    setPinDigits(newDigits);
    setErrorMessage(null);

    if (value && index < 5) {
      pinInputRefs.current[index + 1]?.focus();
    }

    if (value && index === 5) {
      const fullPin = newDigits.join("");
      if (fullPin.length === 6) {
        void executeVerification({ pin: fullPin, method: "PIN" });
      }
    }
  };

  const handlePinKeyDown = (
    index: number,
    e: React.KeyboardEvent<HTMLInputElement>
  ) => {
    if (e.key === "Backspace" && !pinDigits[index] && index > 0) {
      pinInputRefs.current[index - 1]?.focus();
    }
  };

  const handleResetModal = () => {
    setIsSuccess(false);
    setVerifiedStudent(null);
    setErrorMessage(null);
    setPinDigits(["", "", "", "", "", ""]);
    onClose();
  };

  const tabItems = useMemo(() => {
    const base = [
      {
        id: "camera" as const,
        label: "Camera",
        icon: <Camera className="w-3.5 h-3.5" />,
      },
      {
        id: "pin" as const,
        label: "6-Digit PIN",
        icon: <KeyRound className="w-3.5 h-3.5 text-brand" />,
      },
    ];
    if (isDemoMode) {
      return [
        base[0],
        {
          id: "sync" as const,
          label: "1-Click Sync",
          icon: <Zap className="w-3.5 h-3.5 text-warning" />,
        },
        base[1],
      ];
    }
    return base;
  }, [isDemoMode]);

  const sessionSelectOptions = useMemo(
    () =>
      liveSessions.map((s) => ({
        value: s.dbSessionId || s.sessionId,
        label: `${s.courseCode} • ${normalizeAttendanceSection(s.section)} (${s.room})`,
      })),
    [liveSessions]
  );

  const modalDescription =
    !isDemoMode && liveSessions.length === 0
      ? "Check in using your instructor's live QR code or 6-digit PIN"
      : `${session.courseCode} · ${session.room} · Live Session`;

  return (
    <Modal
      open={isOpen}
      onClose={handleResetModal}
      title="Classroom Attendance"
      description={modalDescription}
      size="md"
    >
      {/* Hidden processing canvas for QR decode */}
      <canvas ref={canvasRef} className="hidden" />

      {isSuccess && verifiedStudent ? (
        <div className="py-4 flex flex-col items-center text-center space-y-4">
          <div className="w-16 h-16 rounded-full bg-success-light border border-success/20 flex items-center justify-center text-success">
            <CheckCircle2 className="w-10 h-10" />
          </div>

          <div className="space-y-1">
            <h3 className="font-semibold text-lg text-fg">
              Attendance Verified
            </h3>
            <p className="text-xs text-fg-muted max-w-xs">
              Your presence has been recorded for today&apos;s session.
            </p>
          </div>

          {/* Pass Card */}
          <div className="w-full rounded-2xl bg-canvas border border-line p-4 text-left space-y-2.5 text-xs">
            <div className="flex items-center justify-between gap-3 border-b border-line pb-2">
              <span className="text-fg-muted font-medium shrink-0">Student</span>
              <span className="font-semibold text-fg text-right">
                {verifiedStudent.name} (
                <span className="font-mono">{verifiedStudent.studentId}</span>)
              </span>
            </div>
            <div className="flex items-center justify-between gap-3 border-b border-line pb-2">
              <span className="text-fg-muted font-medium shrink-0">Course</span>
              <span className="font-semibold text-fg text-right">
                <span className="font-mono">{session.courseCode}</span> ·{" "}
                {normalizeAttendanceSection(session.section)}
              </span>
            </div>
            <div className="flex items-center justify-between gap-3 border-b border-line pb-2">
              <span className="text-fg-muted font-medium shrink-0">
                Recorded At
              </span>
              <span className="font-semibold text-success tabular-nums text-right">
                {verifiedStudent.checkInTime}
              </span>
            </div>
            <div className="flex items-center justify-between gap-3">
              <span className="text-fg-muted font-medium shrink-0">Method</span>
              <span className="inline-flex items-center gap-1.5 px-2.5 py-0.5 rounded-full bg-brand/10 text-brand font-semibold text-xs">
                <ShieldCheck className="w-3.5 h-3.5" />
                {verifiedStudent.checkInMethod === "QR"
                  ? "QR Scan"
                  : "Classroom PIN"}
              </span>
            </div>
          </div>

          <Button
            variant="primary"
            className="w-full min-h-[44px]"
            onClick={handleResetModal}
          >
            Done &amp; Return to Dashboard
          </Button>
        </div>
      ) : !isDemoMode && isLoadingSessions && liveSessions.length === 0 ? (
        <div className="py-12 flex flex-col items-center justify-center gap-3 text-center">
          <RefreshCw className="w-6 h-6 text-brand animate-spin" />
          <p className="text-xs text-fg-muted">
            Checking for active classroom attendance sessions...
          </p>
        </div>
      ) : !isDemoMode && liveSessions.length === 0 ? (
        <EmptyState
          icon={<CalendarClock className="w-5 h-5" />}
          title="No live attendance sessions"
          description="Your instructors haven't opened a live QR or PIN check-in session yet. Ask your instructor to start a session, then refresh."
          action={
            <Button
              variant="secondary"
              className="min-h-[44px]"
              onClick={() => void loadLiveSessions()}
              leftIcon={<RefreshCw className="w-4 h-4" />}
            >
              Refresh Live Sessions
            </Button>
          }
        />
      ) : (
        <div className="space-y-4 pt-1">
          {/* Concurrent Session Picker when >1 live session is open */}
          {liveSessions.length > 1 && (
            <div className="space-y-1.5">
              <label
                htmlFor="scanner-session-select"
                className="block text-xs font-semibold text-fg-muted"
              >
                Active Classroom Session ({liveSessions.length} live)
              </label>
              <Select
                id="scanner-session-select"
                ariaLabel="Select live classroom session"
                value={selectedSessionKey || session.dbSessionId || session.sessionId}
                onChange={(val) => {
                  setSelectedSessionKey(val);
                  setErrorMessage(null);
                }}
                options={sessionSelectOptions}
                size="lg"
                variant="surface2"
                className="w-full"
              />
            </div>
          )}

          {/* Spring-Animated Tabs */}
          <div
            className={`grid gap-1.5 p-1 rounded-xl bg-canvas border border-line ${
              tabItems.length === 3 ? "grid-cols-3" : "grid-cols-2"
            }`}
          >
            {tabItems.map((tab) => {
              const isActive = effectiveTab === tab.id;
              return (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => {
                    setActiveTab(tab.id);
                    setErrorMessage(null);
                  }}
                  className={`relative min-h-[44px] px-3 rounded-lg text-xs font-medium flex items-center justify-center gap-1.5 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand z-10 ${
                    isActive
                      ? "text-fg font-semibold"
                      : "text-fg-muted hover:text-fg"
                  }`}
                >
                  {isActive && (
                    <motion.div
                      layoutId="attendance-scanner-tab"
                      transition={{
                        type: "spring",
                        stiffness: 460,
                        damping: 30,
                        mass: 0.7,
                      }}
                      className="absolute inset-0 bg-surface border border-line rounded-lg shadow-2xs -z-10"
                    />
                  )}
                  {tab.icon}
                  <span>{tab.label}</span>
                </button>
              );
            })}
          </div>

          <Collapse
            open={Boolean(errorMessage)}
            suppressStackMargin
            spacingClassName="pt-3"
          >
            <div
              role="alert"
              className="flex items-center gap-2 p-3 rounded-xl bg-danger-light border border-danger/20 text-danger text-xs"
            >
              <AlertCircle className="w-4 h-4 shrink-0" />
              <span>{errorMessage}</span>
            </div>
          </Collapse>

          {effectiveTab === "camera" && (
            <div className="space-y-3">
              <div className="relative w-full aspect-4/3 rounded-2xl bg-black overflow-hidden flex flex-col items-center justify-center border border-line">
                {cameraActive ? (
                  <>
                    <video
                      ref={videoRef}
                      playsInline
                      muted
                      className="w-full h-full object-cover"
                    />
                    <div className="absolute inset-0 pointer-events-none flex items-center justify-center">
                      <div className="relative w-48 h-48 border-2 border-brand/70 rounded-2xl">
                        <div className="absolute -top-0.5 -left-0.5 w-4 h-4 border-t-2 border-l-2 border-brand rounded-tl" />
                        <div className="absolute -top-0.5 -right-0.5 w-4 h-4 border-t-2 border-r-2 border-brand rounded-tr" />
                        <div className="absolute -bottom-0.5 -left-0.5 w-4 h-4 border-b-2 border-l-2 border-brand rounded-bl" />
                        <div className="absolute -bottom-0.5 -right-0.5 w-4 h-4 border-b-2 border-r-2 border-brand rounded-br" />
                      </div>
                    </div>
                    <div className="absolute bottom-3 px-3 py-1 rounded-full bg-surface/95 text-fg text-xs font-medium flex items-center gap-1.5 border border-line">
                      <span className="w-2 h-2 rounded-full bg-success" />
                      <span>Scanning for classroom QR...</span>
                    </div>
                  </>
                ) : (
                  <div className="p-6 text-center space-y-3">
                    <div className="w-12 h-12 rounded-xl bg-surface-2 text-fg-muted mx-auto flex items-center justify-center">
                      <CameraOff className="w-6 h-6" />
                    </div>
                    <p className="text-xs text-fg-muted max-w-xs">
                      {cameraError ||
                        (isDemoMode
                          ? "Point camera at classroom screen or use 1-Click Sync."
                          : "Point camera at the classroom QR or enter the 6-Digit PIN.")}
                    </p>
                    <Button
                      variant="secondary"
                      size="sm"
                      className="min-h-[44px]"
                      onClick={startCamera}
                    >
                      Retry Camera
                    </Button>
                  </div>
                )}
              </div>

              {isDemoMode && (
                <div className="flex items-center justify-between text-xs text-fg-muted px-1">
                  <span>Testing without webcam?</span>
                  <button
                    type="button"
                    onClick={() => {
                      void executeVerification({
                        token: session.currentToken,
                        method: "QR",
                      });
                    }}
                    className="text-brand hover:underline font-semibold cursor-pointer min-h-[44px] px-2"
                  >
                    Simulate QR Scan →
                  </button>
                </div>
              )}
            </div>
          )}

          {isDemoMode && effectiveTab === "sync" && (
            <div className="p-4 rounded-2xl bg-canvas border border-line space-y-4">
              <div className="flex items-start gap-3">
                <div className="w-9 h-9 rounded-xl bg-warning-light text-warning flex items-center justify-center shrink-0">
                  <Zap className="w-4 h-4" />
                </div>
                <div>
                  <h4 className="font-semibold text-sm text-fg">
                    Active Classroom Broadcast
                  </h4>
                  <p className="text-xs text-fg-muted mt-0.5">
                    Connected to campus network near {session.room}.
                  </p>
                </div>
              </div>

              <div className="rounded-xl bg-surface p-3 border border-line space-y-2 text-xs">
                <div className="flex justify-between gap-3">
                  <span className="text-fg-muted shrink-0">Course:</span>
                  <span className="font-semibold text-fg text-right">
                    {session.courseCode} · {session.courseName}
                  </span>
                </div>
                <div className="flex justify-between gap-3">
                  <span className="text-fg-muted shrink-0">Instructor:</span>
                  <span className="text-fg text-right">{session.instructor}</span>
                </div>
              </div>

              <Button
                variant="primary"
                className="w-full min-h-[44px]"
                disabled={isVerifying}
                onClick={() => {
                  void executeVerification({
                    token: session.currentToken,
                    method: "QR",
                  });
                }}
              >
                {isVerifying ? (
                  <>
                    <RefreshCw className="w-4 h-4 animate-spin" />
                    <span>Verifying Session...</span>
                  </>
                ) : (
                  <>
                    <UserCheck className="w-4 h-4" />
                    <span>Confirm Attendance for {session.courseCode}</span>
                  </>
                )}
              </Button>
            </div>
          )}

          {effectiveTab === "pin" && (
            <div className="p-4 rounded-2xl bg-canvas border border-line space-y-4 text-center">
              <div className="space-y-1">
                <h4 className="font-semibold text-sm text-fg">
                  Enter 6-Digit Classroom PIN
                </h4>
                <p className="text-xs text-fg-muted">
                  Enter the code displayed beneath the QR on the teacher&apos;s
                  screen.
                </p>
              </div>

              <div className="flex justify-center items-center gap-2">
                {pinDigits.map((digit, idx) => (
                  <input
                    key={idx}
                    ref={(el) => {
                      pinInputRefs.current[idx] = el;
                    }}
                    type="text"
                    inputMode="numeric"
                    aria-label={`PIN digit ${idx + 1}`}
                    maxLength={1}
                    value={digit}
                    onChange={(e) => handlePinChange(idx, e.target.value)}
                    onKeyDown={(e) => handlePinKeyDown(idx, e)}
                    className="w-10 h-12 text-center text-lg font-mono font-bold rounded-xl bg-surface border border-line focus:border-brand text-fg outline-hidden focus-visible:ring-2 focus-visible:ring-brand transition-colors shadow-2xs"
                    autoFocus={idx === 0}
                  />
                ))}
              </div>

              {isDemoMode && (
                <div className="flex items-center justify-between text-xs text-fg-muted px-2 pt-1">
                  <span>Teacher PIN preview:</span>
                  <button
                    type="button"
                    onClick={() => {
                      setPinDigits(session.currentPin.split(""));
                      void executeVerification({
                        pin: session.currentPin,
                        method: "PIN",
                      });
                    }}
                    className="text-brand font-semibold hover:underline cursor-pointer min-h-[44px] px-2"
                  >
                    Auto-fill (
                    <span className="font-mono">{session.currentPin}</span>)
                  </button>
                </div>
              )}
            </div>
          )}
        </div>
      )}
    </Modal>
  );
}
