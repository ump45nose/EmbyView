import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const _kMaxRememberedItems = 500;

/// User's remembered subtitle choice for a single media item / media source.
@immutable
class RememberedSubtitleChoice {
  const RememberedSubtitleChoice({
    this.off = false,
    this.streamIndex,
    this.language,
    this.title,
    this.codec,
    this.contentKey,
    this.filename,
    this.secondaryStreamIndex,
    this.secondaryContentKey,
    required this.updatedAt,
  });

  factory RememberedSubtitleChoice.off({DateTime? updatedAt}) =>
      RememberedSubtitleChoice(
        off: true,
        updatedAt: (updatedAt ?? DateTime.now()).toUtc(),
      );

  final bool off;
  final int? streamIndex;
  final String? language;
  final String? title;
  final String? codec;
  final String? contentKey;
  final String? filename;
  final int? secondaryStreamIndex;
  final String? secondaryContentKey;
  final DateTime updatedAt;

  bool get isExternal => contentKey != null && contentKey!.isNotEmpty;

  RememberedSubtitleChoice copyWith({
    bool? off,
    int? streamIndex,
    bool clearStreamIndex = false,
    String? language,
    String? title,
    String? codec,
    String? contentKey,
    bool clearContentKey = false,
    String? filename,
    int? secondaryStreamIndex,
    bool clearSecondaryStreamIndex = false,
    String? secondaryContentKey,
    bool clearSecondaryContentKey = false,
    DateTime? updatedAt,
  }) => RememberedSubtitleChoice(
    off: off ?? this.off,
    streamIndex: clearStreamIndex ? null : (streamIndex ?? this.streamIndex),
    language: language ?? this.language,
    title: title ?? this.title,
    codec: codec ?? this.codec,
    contentKey: clearContentKey ? null : (contentKey ?? this.contentKey),
    filename: filename ?? this.filename,
    secondaryStreamIndex: clearSecondaryStreamIndex
        ? null
        : (secondaryStreamIndex ?? this.secondaryStreamIndex),
    secondaryContentKey: clearSecondaryContentKey
        ? null
        : (secondaryContentKey ?? this.secondaryContentKey),
    updatedAt: (updatedAt ?? this.updatedAt).toUtc(),
  );

  Map<String, dynamic> toJson() => {
    'off': off,
    if (streamIndex != null) 'streamIndex': streamIndex,
    if (language != null) 'language': language,
    if (title != null) 'title': title,
    if (codec != null) 'codec': codec,
    if (contentKey != null) 'contentKey': contentKey,
    if (filename != null) 'filename': filename,
    if (secondaryStreamIndex != null) 'secondaryStreamIndex': secondaryStreamIndex,
    if (secondaryContentKey != null) 'secondaryContentKey': secondaryContentKey,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory RememberedSubtitleChoice.fromJson(Map<String, dynamic> json) =>
      RememberedSubtitleChoice(
        off: json['off'] == true,
        streamIndex: (json['streamIndex'] as num?)?.toInt(),
        language: json['language'] as String?,
        title: json['title'] as String?,
        codec: json['codec'] as String?,
        contentKey: json['contentKey'] as String?,
        filename: json['filename'] as String?,
        secondaryStreamIndex: (json['secondaryStreamIndex'] as num?)?.toInt(),
        secondaryContentKey: json['secondaryContentKey'] as String?,
        updatedAt:
            DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
}

/// Persistent per-(server, user) store remembering each movie/episode's chosen
/// primary and secondary subtitles (including embedded, Emby external, NAS,
/// locally downloaded tracks, and explicit "Off").
final class SubtitleSelectionMemory {
  SubtitleSelectionMemory({
    required String profileScopeId,
    Future<Directory> Function()? storageDirectory,
  }) : _profileScopeId = profileScopeId,
       _storageDirectory = storageDirectory {
    unawaited(ensureLoaded());
  }

  final String _profileScopeId;
  final Future<Directory> Function()? _storageDirectory;
  final Map<String, RememberedSubtitleChoice> _entries = {};
  Future<void>? _loadFuture;
  Future<void> _writes = Future.value();

  static String _key(String itemId, String? mediaSourceId) =>
      mediaSourceId == null || mediaSourceId.isEmpty
          ? itemId
          : '$itemId|$mediaSourceId';

  Future<File> _file() async {
    final dir = _storageDirectory != null
        ? await _storageDirectory()
        : Directory(
            p.join(
              (await getApplicationSupportDirectory()).path,
              'EmbyView',
              'subtitles',
            ),
          );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final safeProfile = Uri.encodeComponent(_profileScopeId);
    return File(p.join(dir.path, 'selection_memory_$safeProfile.json'));
  }

  Future<void> ensureLoaded() => _loadFuture ??= _load();

  Future<void> _load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      final items = decoded['items'];
      if (items is! Map) return;
      for (final entry in items.entries) {
        if (entry.value is Map) {
          _entries[entry.key.toString()] = RememberedSubtitleChoice.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    } catch (_) {
      // Corrupt selection memory falls back to defaults and self-heals on write.
    }
  }

  RememberedSubtitleChoice? get(String itemId, {String? mediaSourceId}) {
    if (itemId.isEmpty) return null;
    if (mediaSourceId != null && mediaSourceId.isNotEmpty) {
      final exact = _entries[_key(itemId, mediaSourceId)];
      if (exact != null) return exact;
    }
    return _entries[itemId];
  }

  Future<RememberedSubtitleChoice?> getLoaded(
    String itemId, {
    String? mediaSourceId,
  }) async {
    await ensureLoaded();
    return get(itemId, mediaSourceId: mediaSourceId);
  }

  Future<void> save(
    String itemId,
    RememberedSubtitleChoice choice, {
    String? mediaSourceId,
  }) async {
    if (itemId.isEmpty) return;
    await ensureLoaded();
    if (mediaSourceId != null && mediaSourceId.isNotEmpty) {
      _entries[_key(itemId, mediaSourceId)] = choice;
    }
    _entries[itemId] = choice;
    _trim();
    await _persist();
  }

  Future<void> updateSecondary(
    String itemId, {
    String? mediaSourceId,
    int? secondaryStreamIndex,
    String? secondaryContentKey,
  }) async {
    if (itemId.isEmpty) return;
    await ensureLoaded();
    final existing = get(itemId, mediaSourceId: mediaSourceId);
    if (existing == null || existing.off) return;
    final updated = existing.copyWith(
      secondaryStreamIndex: secondaryStreamIndex,
      clearSecondaryStreamIndex: secondaryStreamIndex == null,
      secondaryContentKey: secondaryContentKey,
      clearSecondaryContentKey: secondaryContentKey == null,
      updatedAt: DateTime.now().toUtc(),
    );
    await save(itemId, updated, mediaSourceId: mediaSourceId);
  }

  void _trim() {
    if (_entries.length <= _kMaxRememberedItems) return;
    final sorted = _entries.entries.toList()
      ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
    _entries
      ..clear()
      ..addEntries(sorted.take(_kMaxRememberedItems));
  }

  Future<void> _persist() {
    final snapshot = {
      'version': 1,
      'items': {
        for (final e in _entries.entries) e.key: e.value.toJson(),
      },
    };
    final pending = _writes.then((_) async {
      try {
        final file = await _file();
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(snapshot), flush: true);
        await tmp.rename(file.path);
      } catch (_) {
        // Best-effort persistence.
      }
    });
    _writes = pending.catchError((Object _) {});
    return pending;
  }
}
