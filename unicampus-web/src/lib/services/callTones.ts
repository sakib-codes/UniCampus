"use client";

/**
 * Asset-free call tones synthesized with the Web Audio API.
 *  - `ringback`: caller hears a classic double-ring while waiting for answer.
 *  - `ringtone`: callee hears a louder alternating chirp for incoming calls.
 *
 * Browsers start an AudioContext "suspended" until a user gesture, so
 * `installUnlockListeners()` resumes it on the first pointer/key interaction
 * (sticky activation keeps it unlocked for later incoming calls).
 */
export type CallToneKind = "ringback" | "ringtone";

type AudioContextCtor = typeof AudioContext;

class CallTonePlayer {
  private ctx: AudioContext | null = null;
  private master: GainNode | null = null;
  private timer: ReturnType<typeof setInterval> | null = null;
  private current: CallToneKind | null = null;
  private unlockInstalled = false;

  private getContext(): AudioContext | null {
    if (typeof window === "undefined") return null;
    if (this.ctx) return this.ctx;
    const Ctor: AudioContextCtor | undefined =
      window.AudioContext ||
      (window as unknown as { webkitAudioContext?: AudioContextCtor })
        .webkitAudioContext;
    if (!Ctor) return null;
    try {
      this.ctx = new Ctor();
    } catch {
      this.ctx = null;
    }
    return this.ctx;
  }

  installUnlockListeners(): void {
    if (this.unlockInstalled || typeof window === "undefined") return;
    this.unlockInstalled = true;
    const unlock = () => {
      const ctx = this.getContext();
      if (ctx && ctx.state === "suspended") {
        void ctx.resume().catch(() => {});
      }
    };
    for (const evt of ["pointerdown", "keydown", "touchstart"] as const) {
      window.addEventListener(evt, unlock, { passive: true });
    }
  }

  play(kind: CallToneKind): void {
    if (this.current === kind) return;
    this.stop();
    const ctx = this.getContext();
    if (!ctx) return;
    if (ctx.state === "suspended") {
      void ctx.resume().catch(() => {});
    }

    const master = ctx.createGain();
    master.gain.value = kind === "ringtone" ? 0.22 : 0.12;
    master.connect(ctx.destination);
    this.master = master;
    this.current = kind;

    const schedule = () => {
      if (this.current !== kind || !this.master) return;
      const t = ctx.currentTime + 0.05;
      if (kind === "ringback") {
        this.burst(t, 0.4, [400, 450]);
        this.burst(t + 0.6, 0.4, [400, 450]);
      } else {
        for (let i = 0; i < 6; i++) {
          this.burst(t + i * 0.16, 0.12, [i % 2 === 0 ? 1046 : 784]);
        }
      }
    };

    schedule();
    this.timer = setInterval(schedule, kind === "ringback" ? 3000 : 2000);
  }

  private burst(start: number, duration: number, freqs: number[]): void {
    const ctx = this.ctx;
    const master = this.master;
    if (!ctx || !master) return;

    const env = ctx.createGain();
    env.gain.setValueAtTime(0, start);
    env.gain.linearRampToValueAtTime(1, start + 0.02);
    env.gain.setValueAtTime(1, Math.max(start + 0.02, start + duration - 0.03));
    env.gain.linearRampToValueAtTime(0, start + duration);
    env.connect(master);

    freqs.forEach((freq, idx) => {
      const osc = ctx.createOscillator();
      osc.type = "sine";
      osc.frequency.value = freq;
      osc.connect(env);
      osc.start(start);
      osc.stop(start + duration + 0.02);
      if (idx === freqs.length - 1) {
        osc.onended = () => env.disconnect();
      }
    });
  }

  stop(): void {
    if (this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
    if (this.master) {
      try {
        this.master.disconnect();
      } catch {
        // already disconnected
      }
      this.master = null;
    }
    this.current = null;
  }
}

export const callTonePlayer = new CallTonePlayer();
