import 'common.dart';

enum VoicePhase { idle, listening, finishing, completed, failed }

enum VoiceFailureKind { permissionDenied, unavailable, recognitionFailed }

class VoiceLocale {
  const VoiceLocale({required this.id, required this.label});
  final String id;
  final String label;
}

class VoiceSnapshot {
  const VoiceSnapshot({
    this.revision = 0,
    this.phase = VoicePhase.idle,
    this.partialText = '',
    this.finalText,
    this.soundLevel,
    this.failureKind,
    this.failure,
  });
  final int revision;
  final VoicePhase phase;
  final String partialText;
  final String? finalText;

  /// Normalized to [0,1]. Null until the device reports a sample.
  final double? soundLevel;
  final VoiceFailureKind? failureKind;
  final EmbyViewFailure? failure;
}

abstract interface class VoiceInput {
  VoiceSnapshot get snapshot;
  Stream<VoiceSnapshot> get changes;
  Future<List<VoiceLocale>> locales();
  Future<void> start({String? localeId});

  /// End recording and wait for the recognizer's definitive transcription.
  Future<void> stop();

  /// Discard pending results, including callbacks after cancellation.
  Future<void> cancel();
}
