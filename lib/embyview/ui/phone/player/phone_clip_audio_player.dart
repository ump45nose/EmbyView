import 'dart:async';
import 'dart:io' show Directory, File, Platform;

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:media_kit/media_kit.dart';

/// Lightweight one-shot audio player for playing captured m4a original-audio
/// clips inside the phone word lookup card.
abstract interface class PhoneClipAudioPlayer {
  Future<void> prepare();
  Future<void> play(Uint8List bytes);
  Future<void> stop();
  Future<void> dispose();
}

/// Default Android/Linux/Windows implementation backed by a single `media_kit`
/// audio [Player] playing from a dedicated subdirectory under `systemTemp`.
final class MediaKitPhoneClipAudioPlayer implements PhoneClipAudioPlayer {
  MediaKitPhoneClipAudioPlayer({Directory? previewDirectory})
    : _previewDirOverride = previewDirectory;

  static const String previewSubdirName = 'embyview_clip_preview';

  final Directory? _previewDirOverride;
  Player? _player;
  File? _tempFile;
  bool _disposed = false;
  int _serial = 0;

  static bool get _supported =>
      !kIsWeb && !Platform.isMacOS && !Platform.isIOS;

  Directory get previewDirectory =>
      _previewDirOverride ??
      Directory('${Directory.systemTemp.path}/$previewSubdirName');

  /// Clears any stale temp clip files left behind by a previously killed process.
  @override
  Future<void> prepare() async {
    if (kIsWeb) return;
    try {
      final dir = previewDirectory;
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  @override
  Future<void> play(Uint8List bytes) async {
    if (_disposed || !_supported || bytes.isEmpty) return;
    final serial = ++_serial;
    await _cleanupTempFile();
    try {
      final dir = previewDirectory;
      await dir.create(recursive: true);
      final file = File(
        '${dir.path}/ev_phone_clip_${DateTime.now().microsecondsSinceEpoch}_$serial.m4a',
      );
      await file.writeAsBytes(bytes, flush: true);
      if (_disposed || serial != _serial) {
        unawaited(file.delete().catchError((_) => file));
        return;
      }
      _tempFile = file;
      final player = _player ??= Player();
      await player.open(Media(file.path), play: true);
    } catch (_) {
      // Ignore transient playback failure on unsupported/test environments.
    }
  }

  @override
  Future<void> stop() async {
    _serial++;
    final player = _player;
    if (player != null) {
      try {
        await player.stop();
      } catch (_) {}
    }
    await _cleanupTempFile();
  }

  Future<void> _cleanupTempFile() async {
    final file = _tempFile;
    _tempFile = null;
    if (file != null) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _serial++;
    final player = _player;
    _player = null;
    if (player != null) {
      try {
        await player.dispose();
      } catch (_) {}
    }
    await _cleanupTempFile();
  }
}
