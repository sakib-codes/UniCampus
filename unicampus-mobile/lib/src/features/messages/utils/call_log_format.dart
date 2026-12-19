import 'dart:convert';

const String kCallLogPrefix = '[UC_CALL_LOG]:';

/// Structured call-log event embedded inside `direct_messages.content`
/// so call history renders natively in chat threads and inbox previews
/// on both Web and Mobile without requiring a separate table.
class CallLogPayload {
  final String status; // 'answered' | 'missed' | 'declined' | 'cancelled'
  final int durationSec;
  final bool screenShare;

  const CallLogPayload({
    required this.status,
    this.durationSec = 0,
    this.screenShare = false,
  });

  bool get isAnswered => status == 'answered';
  bool get isMissed => status == 'missed';
  bool get isDeclined => status == 'declined';
  bool get isCancelled => status == 'cancelled';
}

String encodeCallLog({
  required String status,
  int durationSec = 0,
  bool screenShare = false,
}) {
  final safeDuration = durationSec < 0 ? 0 : durationSec;
  return '$kCallLogPrefix${jsonEncode({
    'status': status,
    'durationSec': safeDuration,
    'screenShare': screenShare,
  })}';
}

CallLogPayload? tryParseCallLog(String content) {
  final trimmed = content.trim();
  if (!trimmed.startsWith(kCallLogPrefix)) return null;
  final jsonPart = trimmed.substring(kCallLogPrefix.length).trim();
  try {
    final decoded = jsonDecode(jsonPart);
    if (decoded is! Map) return null;
    final rawStatus = (decoded['status'] ?? 'missed').toString().toLowerCase();
    const allowed = {'answered', 'missed', 'declined', 'cancelled'};
    final status = allowed.contains(rawStatus) ? rawStatus : 'missed';
    final rawDur = decoded['durationSec'];
    final durationSec = rawDur is num
        ? rawDur.toInt().clamp(0, 86400 * 7)
        : (int.tryParse(rawDur?.toString() ?? '') ?? 0).clamp(0, 86400 * 7);
    final screenShare = decoded['screenShare'] == true;
    return CallLogPayload(
      status: status,
      durationSec: durationSec,
      screenShare: screenShare,
    );
  } catch (_) {
    return null;
  }
}

String formatCallDuration(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  if (safe < 60) return '${safe}s';
  final hours = safe ~/ 3600;
  final mins = (safe % 3600) ~/ 60;
  final secs = safe % 60;
  if (hours > 0) {
    return '${hours}h ${mins.toString().padLeft(2, '0')}m';
  }
  if (secs == 0) return '${mins}m';
  return '${mins}m ${secs.toString().padLeft(2, '0')}s';
}

String formatCallLogTitle(CallLogPayload log, {required bool isMe}) {
  final baseKind = log.screenShare ? 'Screen share call' : 'Voice call';
  switch (log.status) {
    case 'answered':
      return baseKind;
    case 'declined':
      return isMe ? 'Call declined' : 'Declined voice call';
    case 'cancelled':
      return isMe ? 'Cancelled voice call' : 'Missed voice call';
    case 'missed':
    default:
      return isMe ? 'No answer' : 'Missed voice call';
  }
}

String formatCallLogPreview(CallLogPayload log, {required bool isMe}) {
  if (log.isAnswered) {
    final kind = log.screenShare ? 'Screen share call' : 'Voice call';
    return log.durationSec > 0
        ? '$kind · ${formatCallDuration(log.durationSec)}'
        : kind;
  }
  return formatCallLogTitle(log, isMe: isMe);
}
