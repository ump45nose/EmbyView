import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

import '../contracts/common.dart';
import '../contracts/voice.dart';

/// Device-owned recognizer, deliberately independent of an Emby account.
/// Native operations are serialized; revisions are revoked synchronously.
class SpeechVoiceInput implements VoiceInput {
  SpeechVoiceInput({SpeechToText? speech, this.beforeStart})
    : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;
  final Future<void> Function()? beforeStart;
  final _changes = StreamController<VoiceSnapshot>.broadcast(sync: true);
  VoiceSnapshot _snapshot = const VoiceSnapshot();
  Future<void> _tail = Future.value();
  Timer? _deadline;
  int _revision = 0;
  bool _initialized = false, _closed = false;
  Future<void>? _closeFuture;

  @override
  VoiceSnapshot get snapshot => _snapshot;
  @override
  Stream<VoiceSnapshot> get changes => _changes.stream;

  bool _current(int revision) =>
      !_closed &&
      revision == _revision &&
      (_snapshot.phase == VoicePhase.listening ||
          _snapshot.phase == VoicePhase.finishing);

  void _publish(VoiceSnapshot value) {
    _snapshot = value;
    _changes.add(value);
  }

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<VoiceFailureKind?> _initialize() async {
    try {
      if (!_initialized) {
        _initialized = await _speech.initialize(
          options: [SpeechToText.androidNoBluetooth],
          // Do not let the plugin promote a partial result to a fake final.
          finalTimeout: Duration.zero,
        );
      }
      if (!await _speech.hasPermission) {
        return VoiceFailureKind.permissionDenied;
      }
      return _initialized ? null : VoiceFailureKind.unavailable;
    } catch (_) {
      try {
        if (!await _speech.hasPermission) {
          return VoiceFailureKind.permissionDenied;
        }
      } catch (_) {}
      return VoiceFailureKind.unavailable;
    }
  }

  static EmbyViewFailure _failure(VoiceFailureKind kind) => EmbyViewFailure(
    switch (kind) {
      VoiceFailureKind.permissionDenied => '未获得麦克风权限，请使用键盘或在系统设置中授权。',
      VoiceFailureKind.unavailable => '系统语音识别服务不可用，请使用键盘。',
      VoiceFailureKind.recognitionFailed => '未能识别语音，请重试或使用键盘。',
    },
    code: kind.name,
    retryable: true,
  );

  @override
  Future<List<VoiceLocale>> locales() => _serial(() async {
    if (_closed) return [];
    final kind = await _initialize();
    if (kind != null) throw _failure(kind);
    try {
      // The Android on-device support callback may never complete on devices
      // without a local recognizer. Do not hold the device operation queue.
      return List.unmodifiable(
        (await _speech.locales().timeout(const Duration(seconds: 5)))
            .map((value) => VoiceLocale(id: value.localeId, label: value.name)),
      );
    } catch (_) {
      throw _failure(VoiceFailureKind.unavailable);
    }
  });

  @override
  Future<void> start({String? localeId}) {
    if (_closed) return Future.value();
    final revision = ++_revision;
    _deadline?.cancel();
    _publish(VoiceSnapshot(revision: revision, phase: VoicePhase.listening));
    return _serial(() async {
      try {
        // Cancel and drain the previous recognition before registering the new
        // callbacks. All callbacks capture their original revision.
        if (_initialized) await _speech.cancel();
        if (!_current(revision)) return;
        await beforeStart?.call();
        if (!_current(revision)) return;
        final kind = await _initialize();
        if (!_current(revision)) return;
        if (kind != null) {
          _fail(revision, kind);
          return;
        }
        _speech.errorListener = (error) =>
            _fail(revision, switch (error.errorMsg) {
              'error_permission' => VoiceFailureKind.permissionDenied,
              _ => VoiceFailureKind.recognitionFailed,
            });
        _speech.statusListener = (status) {
          if (!_current(revision)) return;
          if (status == SpeechToText.notListeningStatus) {
            _finish(revision);
          } else if (status == SpeechToText.doneStatus) {
            // Android may send done (including doneNoResult) immediately
            // after stop, before its native final transcription arrives.
            _finish(revision);
          }
        };
        _deadline?.cancel();
        _deadline = Timer(
          _snapshot.phase == VoicePhase.finishing
              ? const Duration(seconds: 5)
              : const Duration(seconds: 35),
          () => _fail(revision, VoiceFailureKind.recognitionFailed),
        );
        await _speech.listen(
          listenOptions: SpeechListenOptions(
            localeId: localeId,
            listenFor: const Duration(seconds: 30),
            partialResults: true,
          ),
          onResult: (result) {
            if (!_current(revision)) return;
            if (result.finalResult) {
              _deadline?.cancel();
              final text = result.recognizedWords.trim();
              if (text.isEmpty) {
                _fail(revision, VoiceFailureKind.recognitionFailed);
              } else {
                _publish(
                  VoiceSnapshot(
                    revision: revision,
                    phase: VoicePhase.completed,
                    partialText: text,
                    finalText: text,
                  ),
                );
              }
            } else {
              _publish(
                VoiceSnapshot(
                  revision: revision,
                  phase: _snapshot.phase,
                  partialText: result.recognizedWords,
                  soundLevel: _snapshot.soundLevel,
                ),
              );
            }
          },
          onSoundLevelChange: (level) {
            if (!_current(revision) || !level.isFinite) return;
            _publish(
              VoiceSnapshot(
                revision: revision,
                phase: _snapshot.phase,
                partialText: _snapshot.partialText,
                soundLevel: ((level + 2) / 12).clamp(0.0, 1.0),
              ),
            );
          },
        );
      } catch (_) {
        _fail(revision, VoiceFailureKind.recognitionFailed);
      }
    });
  }

  void _fail(int revision, VoiceFailureKind kind) {
    if (!_current(revision)) return;
    _deadline?.cancel();
    _publish(
      VoiceSnapshot(
        revision: revision,
        phase: VoicePhase.failed,
        failureKind: kind,
        failure: _failure(kind),
      ),
    );
    unawaited(
      _serial(() async {
        if (_revision == revision && _initialized) await _speech.cancel();
      }).catchError((_) {}),
    );
  }

  void _finish(int revision) {
    if (!_current(revision)) return;
    if (_snapshot.phase == VoicePhase.finishing) return;
    _publish(
      VoiceSnapshot(
        revision: revision,
        phase: VoicePhase.finishing,
        partialText: _snapshot.partialText,
        soundLevel: _snapshot.soundLevel,
      ),
    );
    _deadline?.cancel();
    _deadline = Timer(
      const Duration(seconds: 5),
      () => _fail(revision, VoiceFailureKind.recognitionFailed),
    );
  }

  @override
  Future<void> stop() {
    final revision = _revision;
    if (!_current(revision)) return Future.value();
    _finish(revision);
    return _serial(() async {
      if (!_current(revision) || !_initialized) return;
      try {
        await _speech.stop();
      } catch (_) {
        _fail(revision, VoiceFailureKind.recognitionFailed);
      }
    });
  }

  @override
  Future<void> cancel() {
    if (_closed) return Future.value();
    _deadline?.cancel();
    _publish(VoiceSnapshot(revision: ++_revision));
    return _serial(() async {
      if (_initialized) await _speech.cancel();
    });
  }

  Future<void> close() => _closeFuture ??= _close();
  Future<void> _close() async {
    final cancellation = cancel();
    _closed = true;
    try {
      await cancellation;
    } finally {
      await _changes.close();
    }
  }
}
