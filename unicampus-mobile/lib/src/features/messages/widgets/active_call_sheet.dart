import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../services/call_signaling_service.dart';

/// Full-screen overlay for WebRTC Audio Calls & Screen Sharing (zero video calling).
class ActiveCallOverlay extends StatefulWidget {
  const ActiveCallOverlay({super.key});

  @override
  State<ActiveCallOverlay> createState() => _ActiveCallOverlayState();
}

class _ActiveCallOverlayState extends State<ActiveCallOverlay> {
  Timer? _timer;
  int _elapsedSeconds = 0;
  bool _wasActiveOverlay = false;

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      SystemChannels.textInput
          .invokeMethod<void>('TextInput.hide')
          .catchError((_) {}),
    );
  }

  @override
  void initState() {
    super.initState();
    _wasActiveOverlay = CallSignalingService.instance.hasActiveOverlay;
    if (_wasActiveOverlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _dismissKeyboard());
    }
    CallSignalingService.instance.addListener(_onCallStateChanged);
    _syncTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    CallSignalingService.instance.removeListener(_onCallStateChanged);
    super.dispose();
  }

  void _onCallStateChanged() {
    if (!mounted) return;
    final isActive = CallSignalingService.instance.hasActiveOverlay;
    if (isActive && !_wasActiveOverlay) {
      _dismissKeyboard();
    }
    _wasActiveOverlay = isActive;
    _syncTimer();
    setState(() {});
  }

  void _syncTimer() {
    final phase = CallSignalingService.instance.phase;
    if (phase == CallPhase.connected) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsedSeconds++);
      });
    } else {
      _timer?.cancel();
      _timer = null;
      _elapsedSeconds = 0;
    }
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final call = CallSignalingService.instance;
    if (!call.hasActiveOverlay) return const SizedBox.shrink();

    final colors = context.appColors;
    final hasScreen = call.isRemoteScreenSharing || call.isLocalScreenSharing;
    final renderer = call.isRemoteScreenSharing
        ? call.remoteScreenRenderer
        : call.localScreenRenderer;

    final isEnded = call.phase == CallPhase.ended;
    final statusColor = isEnded ? colors.danger : colors.success;
    final statusBg = isEnded ? colors.dangerSoft : colors.successSoft;
    final statusText = switch (call.phase) {
      CallPhase.ringingIn => call.incomingInvite?.withScreenShare == true
          ? 'Incoming Audio + Screen Share'
          : 'Incoming Audio Call',
      CallPhase.ringingOut => 'Ringing...',
      CallPhase.connecting => 'Connecting encrypted audio...',
      CallPhase.connected => hasScreen
          ? 'Screen Share • ${_formatDuration(_elapsedSeconds)}'
          : 'Audio Call • ${_formatDuration(_elapsedSeconds)}',
      CallPhase.ended => call.error ?? 'Call ended',
      _ => '',
    };

    return Material(
      color: colors.canvas,
      child: SafeArea(
        child: Column(
          children: [
            // Top Status Pill
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          statusText,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Center Stage: Live Screen Share OR Audio Avatar
            Expanded(
              child: hasScreen
                  ? Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        child: Container(
                          color: Colors.black,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RTCVideoView(
                                renderer,
                                objectFit: RTCVideoViewObjectFit
                                    .RTCVideoViewObjectFitContain,
                              ),
                              Positioned(
                                top: 12,
                                left: 12,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius:
                                        BorderRadius.circular(AppRadius.pill),
                                  ),
                                  child: Text(
                                    call.isRemoteScreenSharing
                                        ? "${call.peerName}'s screen"
                                        : 'Sharing your screen',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xl,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colors.brand,
                                  width: 3,
                                ),
                              ),
                              child: UcAvatar(
                                name: call.peerName.isNotEmpty
                                    ? call.peerName
                                    : 'Campus Member',
                                size: 96,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            Text(
                              call.peerName.isNotEmpty
                                  ? call.peerName
                                  : 'Campus Member',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: colors.fg,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              statusText,
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.fgMuted,
                              ),
                            ),
                            if (call.error != null) ...[
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                call.error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.danger,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
            ),

            // Bottom Control Bar (Audio + Screen Share Only — Zero Video Call)
            AnimatedPadding(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.xl,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(top: BorderSide(color: colors.line)),
              ),
              child: isEnded
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _CallCircleButton(
                          icon: Icons.close_rounded,
                          label: 'Close',
                          bg: colors.surface2,
                          fg: colors.fg,
                          onTap: () => call.dismissEndedState(),
                        ),
                      ],
                    )
                  : call.phase == CallPhase.ringingIn
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _CallCircleButton(
                          icon: Icons.call_end_rounded,
                          label: 'Decline',
                          bg: colors.danger,
                          fg: Colors.white,
                          onTap: () => call.rejectIncomingCall(),
                        ),
                        _CallCircleButton(
                          icon: Icons.call_rounded,
                          label: 'Accept',
                          bg: colors.success,
                          fg: Colors.white,
                          onTap: () => call.acceptIncomingCall(),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _CallCircleButton(
                          icon: call.isMuted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          label: call.isMuted ? 'Unmute' : 'Mute',
                          bg: call.isMuted
                              ? colors.dangerSoft
                              : colors.surface2,
                          fg: call.isMuted ? colors.danger : colors.fg,
                          onTap: call.toggleMute,
                        ),
                        _CallCircleButton(
                          icon: call.isSpeakerOn
                              ? Icons.volume_up_rounded
                              : Icons.volume_down_rounded,
                          label: 'Speaker',
                          bg: call.isSpeakerOn
                              ? colors.brandSoft
                              : colors.surface2,
                          fg: call.isSpeakerOn ? colors.brand : colors.fg,
                          onTap: () => call.toggleSpeaker(),
                        ),
                        _CallCircleButton(
                          icon: call.isLocalScreenSharing
                              ? Icons.stop_screen_share_rounded
                              : Icons.screen_share_rounded,
                          label: call.isLocalScreenSharing ? 'Stop' : 'Share',
                          bg: call.isLocalScreenSharing
                              ? colors.brand
                              : colors.surface2,
                          fg: call.isLocalScreenSharing
                              ? Colors.white
                              : colors.fg,
                          onTap: call.phase == CallPhase.connected
                              ? () => call.toggleScreenShare()
                              : null,
                        ),
                        _CallCircleButton(
                          icon: Icons.call_end_rounded,
                          label: 'End',
                          bg: colors.danger,
                          fg: Colors.white,
                          onTap: () => call.endCall(),
                        ),
                      ],
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallCircleButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback? onTap;

  const _CallCircleButton({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final disabled = onTap == null;
    return Opacity(
      opacity: disabled ? 0.45 : 1.0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: bg,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 56,
                height: 56,
                child: Icon(icon, color: fg, size: 24),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.fgMuted,
            ),
          ),
        ],
      ),
    );
  }
}
