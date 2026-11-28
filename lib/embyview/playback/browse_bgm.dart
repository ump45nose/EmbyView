import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../contracts/common.dart';
import '../contracts/internal/authorized_resources.dart';
import '../contracts/media.dart';
import '../contracts/preferences.dart';

typedef BrowseBgmImportedFile = ({String path, String name});

/// Resolves built-in ambient BGM presets and manages imported local audio files
/// for Home and Zone pages.
class EvBrowseBgmStore {
  EvBrowseBgmStore({
    Future<Directory> Function()? supportDirectory,
    Future<ByteData> Function(String key)? loadAsset,
    Future<String?> Function()? pickAudioPath,
  }) : _supportDirectory = supportDirectory ?? getApplicationSupportDirectory,
       _loadAsset = loadAsset ?? rootBundle.load,
       _pickAudioPath = pickAudioPath ?? _defaultPickAudioPath;

  static final EvBrowseBgmStore instance = EvBrowseBgmStore();

  static const List<String> allowedExtensions = [
    'mp3',
    'm4a',
    'aac',
    'wav',
    'flac',
    'ogg',
    'aiff',
  ];

  static const Map<BrowseBgmPreset, ({String asset, String fileName, Duration duration})>
      _builtInSpecs = {
        BrowseBgmPreset.cinemaNight: (
          asset: 'assets/audio/ev_bgm_cinema_night.m4a',
          fileName: 'ev_bgm_cinema_night.m4a',
          duration: Duration(seconds: 24),
        ),
        BrowseBgmPreset.warmPaper: (
          asset: 'assets/audio/ev_bgm_warm_paper.m4a',
          fileName: 'ev_bgm_warm_paper.m4a',
          duration: Duration(seconds: 24),
        ),
      };

  final Future<Directory> Function() _supportDirectory;
  final Future<ByteData> Function(String key) _loadAsset;
  final Future<String?> Function() _pickAudioPath;
  final Map<BrowseBgmPreset, AuthorizedPreviewRef> _presetCache = {};

  static Future<String?> _defaultPickAudioPath() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: '选择背景音乐文件',
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      allowMultiple: false,
      withData: false,
    );
    return result?.files.singleOrNull?.path;
  }

  Future<Directory> _bgmDir() async {
    final base = await _supportDirectory();
    final dir = Directory(p.join(base.path, 'embyview_bgm'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Resolves the active preset (built-in or imported local audio) into a
  /// playable local `file://` [PreviewRef]. Falls back to [BrowseBgmPreset.cinemaNight]
  /// if custom audio is selected but missing on disk.
  Future<PreviewRef?> resolvePreset(LocalPreferences prefs) async {
    if (prefs.browseBgmPreset == BrowseBgmPreset.custom) {
      final rawPath = prefs.browseBgmCustomPath?.trim();
      if (rawPath != null && rawPath.isNotEmpty) {
        final file = File(rawPath);
        if (await file.exists()) {
          final label = browseBgmPresetLabel(
            BrowseBgmPreset.custom,
            customName: prefs.browseBgmCustomName ?? p.basenameWithoutExtension(rawPath),
          );
          return AuthorizedPreviewRef(
            id: 'bgm:custom:${file.path}',
            name: label,
            uri: Uri.file(file.path),
          );
        }
      }
      return _resolveBuiltIn(BrowseBgmPreset.cinemaNight);
    }
    return _resolveBuiltIn(prefs.browseBgmPreset);
  }

  Future<PreviewRef?> _resolveBuiltIn(BrowseBgmPreset preset) async {
    final cached = _presetCache[preset];
    if (cached != null) {
      final file = File.fromUri(cached.uri);
      if (await file.exists()) return cached;
      _presetCache.remove(preset);
    }
    final spec = _builtInSpecs[preset] ?? _builtInSpecs[BrowseBgmPreset.cinemaNight]!;
    final data = await _loadAsset(spec.asset);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final dir = await _bgmDir();
    final target = File(p.join(dir.path, spec.fileName));
    if (!await target.exists() || await target.length() != bytes.length) {
      await target.writeAsBytes(bytes, flush: true);
    }
    final ref = AuthorizedPreviewRef(
      id: 'bgm:preset:${preset.name}',
      name: browseBgmPresetLabel(preset),
      uri: Uri.file(target.path),
      duration: spec.duration,
    );
    _presetCache[preset] = ref;
    return ref;
  }

  /// Opens the native file picker, copies the selected audio file into
  /// Application Support so it remains playable even if the original moves,
  /// and returns its managed path + display name (or `null` if cancelled).
  Future<BrowseBgmImportedFile?> importLocalAudio() async {
    final pickedPath = await _pickAudioPath();
    if (pickedPath == null || pickedPath.trim().isEmpty) return null;
    final source = File(pickedPath);
    if (!await source.exists()) {
      throw const EmbyViewFailure('找不到所选音频文件，请重新选择。');
    }
    final ext = p.extension(pickedPath).toLowerCase().replaceFirst('.', '');
    if (!allowedExtensions.contains(ext)) {
      throw const EmbyViewFailure('不支持该音频格式，请选择 MP3、M4A、WAV、FLAC 或 AAC 文件。');
    }
    final dir = await _bgmDir();
    final targetName = 'custom_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final target = File(p.join(dir.path, targetName));
    await source.copy(target.path);
    await _cleanupOldCustomFiles(dir, keepPath: target.path);
    final displayName = p.basenameWithoutExtension(pickedPath).trim();
    return (
      path: target.path,
      name: displayName.isNotEmpty ? displayName : '本地音频',
    );
  }

  /// Deletes managed custom BGM files in Application Support (best-effort).
  Future<void> clearCustomAudio({String? currentPath}) async {
    try {
      final dir = await _bgmDir();
      await _cleanupOldCustomFiles(dir, keepPath: null);
      if (currentPath != null && currentPath.isNotEmpty) {
        final file = File(currentPath);
        if (file.parent.path == dir.path && await file.exists()) {
          await file.delete();
        }
      }
    } catch (_) {
      // Best-effort cleanup; preferences still clear cleanly.
    }
  }

  Future<void> _cleanupOldCustomFiles(Directory dir, {required String? keepPath}) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        if (keepPath != null && entity.path == keepPath) continue;
        if (p.basename(entity.path).startsWith('custom_')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}
