import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';

/// Compact inline voice note player for [ChatThreadScreen].
///
/// Coordinates playback globally so starting one voice note automatically
/// pauses any other playing note.
class VoiceMessageBubble extends StatefulWidget {
  final String source;
  final String? fallbackDurationLabel;
  final bool isMe;

  const VoiceMessageBubble({
    super.key,
    required this.source,
    this.fallbackDurationLabel,
    required this.isMe,
  });

  @override
  State<VoiceMessageBubble> createState() => _VoiceMessageBubbleState();
}

class _VoiceMessageBubbleState extends State<VoiceMessageBubble> {
  static _VoiceMessageBubbleState? _activeState;

  static const List<double> _barHeights = [
    0.35, 0.60, 0.85, 0.50, 0.95, 0.70, 0.45, 0.80,
    1.00, 0.65, 0.40, 0.75, 0.90, 0.55, 0.45, 0.70,
    0.60, 0.35, 0.80, 0.50,
  ];

  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Duration>? _positionSub;

  PlayerState _playerState = PlayerState.stopped;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _isStarting = false;

  bool get _isPlaying => _playerState == PlayerState.playing;

  @override
  void initState() {
    super.initState();
    _stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      if (state == PlayerState.completed) {
        if (identical(_activeState, this)) _activeState = null;
        setState(() {
          _playerState = PlayerState.stopped;
          _position = Duration.zero;
        });
        return;
      }
      setState(() => _playerState = state);
    });
    _durationSub = _player.onDurationChanged.listen((d) {
      if (!mounted) return;
      setState(() => _duration = d);
    });
    _positionSub = _player.onPositionChanged.listen((p) {
      if (!mounted) return;
      setState(() => _position = p);
    });
  }

  @override
  void dispose() {
    if (identical(_activeState, this)) _activeState = null;
    _stateSub?.cancel();
    _durationSub?.cancel();
    _positionSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _pauseFromCoordinator() async {
    if (!mounted) return;
    try {
      await _player.pause();
    } catch (_) {}
  }

  Future<void> _togglePlay() async {
    if (_isStarting) return;

    if (_isPlaying) {
      try {
        await _player.pause();
      } catch (_) {}
      if (identical(_activeState, this)) _activeState = null;
      return;
    }

    if (_activeState != null && !identical(_activeState, this)) {
      await _activeState!._pauseFromCoordinator();
    }
    _activeState = this;

    if (mounted) setState(() => _isStarting = true);
    try {
      if (_playerState == PlayerState.paused) {
        await _player.resume();
      } else {
        final raw = widget.source.trim();
        final isRemote =
            raw.startsWith('http://') || raw.startsWith('https://');
        await _player.play(
          isRemote ? UrlSource(raw) : DeviceFileSource(raw),
        );
      }
    } catch (e) {
      if (identical(_activeState, this)) _activeState = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Unable to play voice message. Check your connection and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isStarting = false);
    }
  }

  String _formatDuration(Duration d) {
    final total = d.inSeconds;
    final mins = total ~/ 60;
    final secs = (total % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isMe = widget.isMe;
    final activeColor = isMe ? Colors.white : colors.brand;
    final trackColor = isMe
        ? Colors.white.withValues(alpha: 0.30)
        : colors.line;
    final buttonBg = isMe
        ? Colors.white.withValues(alpha: 0.20)
        : colors.brandSoft;
    final labelColor = isMe ? Colors.white70 : colors.fgMuted;

    final progress = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    final durationText = _isPlaying || _position.inSeconds > 0
        ? _formatDuration(_position)
        : (_duration.inSeconds > 0
            ? _formatDuration(_duration)
            : (widget.fallbackDurationLabel ?? '0:00'));

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 188, maxWidth: 232),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: buttonBg,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _togglePlay,
              child: SizedBox(
                width: 44,
                height: 44,
                child: _isStarting
                    ? Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: activeColor,
                          ),
                        ),
                      )
                    : Icon(
                        _isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 24,
                        color: activeColor,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 22,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: List.generate(_barHeights.length, (i) {
                      final threshold = (i + 1) / _barHeights.length;
                      final filled = progress >= threshold;
                      return Container(
                        width: 2.5,
                        height: 6 + (14 * _barHeights[i]),
                        decoration: BoxDecoration(
                          color: filled ? activeColor : trackColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  durationText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: labelColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
