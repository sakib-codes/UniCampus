import 'package:audioplayers/audioplayers.dart';

enum CallToneKind { ringback, ringtone }

/// Plays audible call progress tones from bundled assets:
///  - [CallToneKind.ringback]: caller hears a looping double-ring while waiting.
///  - [CallToneKind.ringtone]: callee hears a looping chirp for incoming calls.
class CallTonePlayer {
  CallTonePlayer._();
  static final CallTonePlayer instance = CallTonePlayer._();

  static const Map<CallToneKind, String> _assets = {
    CallToneKind.ringback: 'sounds/ringback.wav',
    CallToneKind.ringtone: 'sounds/ringtone.wav',
  };

  AudioPlayer? _player;
  CallToneKind? _current;

  Future<void> play(CallToneKind kind) async {
    if (_current == kind) return;
    await stop();
    _current = kind;
    try {
      final player = _player ??= AudioPlayer(playerId: 'unicampus-call-tones');
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(kind == CallToneKind.ringtone ? 1.0 : 0.6);
      // Guard: a stop() may have happened while awaiting.
      if (_current != kind) return;
      await player.play(AssetSource(_assets[kind]!));
    } catch (_) {
      // Tone playback is best-effort; never block call signaling.
    }
  }

  Future<void> stop() async {
    if (_current == null) return;
    _current = null;
    try {
      await _player?.stop();
    } catch (_) {}
  }
}
