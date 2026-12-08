import 'dart:typed_data';

import 'package:flutter/services.dart';

enum AnkiAvailability { notInstalled, needsSetup, notAuthorized, available }

abstract interface class AnkiChannel {
  Future<AnkiAvailability> status();
  Future<AnkiAvailability> requestPermission();
  Future<void> ensureDeckAndModel();

  /// Null means a successful query confirmed no matching note. Errors throw.
  Future<int?> findNote(String key);

  /// False means a successful query confirmed the recorded note is absent.
  /// Query errors or mismatched Key/model identities throw.
  Future<bool> noteExists(int noteId, String key);
  /// For an existing note, an empty Translation (field 5) preserves the
  /// provider's current value. Nonempty incoming Translation replaces it.
  Future<int> upsertNote(int? noteId, List<String> fields, List<String> tags);
  Future<String> storeMedia(Uint8List bytes);
  Future<void> addTag(int noteId, String tag);
}

class MethodChannelAnki implements AnkiChannel {
  const MethodChannelAnki();

  static const _channel = MethodChannel('embyview/ankidroid');

  Future<AnkiAvailability> _availability(String method) async =>
      AnkiAvailability.values.byName(
        (await _channel.invokeMethod<String>(method))!,
      );

  @override
  Future<AnkiAvailability> status() => _availability('status');

  @override
  Future<AnkiAvailability> requestPermission() =>
      _availability('requestPermission');

  @override
  Future<void> ensureDeckAndModel() =>
      _channel.invokeMethod<void>('ensureDeckAndModel');

  @override
  Future<int?> findNote(String key) =>
      _channel.invokeMethod<int>('findNote', {'key': key});

  @override
  Future<bool> noteExists(int noteId, String key) async => (await _channel
      .invokeMethod<bool>('noteExists', {'noteId': noteId, 'key': key}))!;

  @override
  Future<int> upsertNote(
    int? noteId,
    List<String> fields,
    List<String> tags,
  ) async => (await _channel.invokeMethod<int>('upsertNote', {
    'noteId': noteId,
    'fields': fields,
    'tags': tags,
  }))!;

  @override
  Future<String> storeMedia(Uint8List bytes) async =>
      (await _channel.invokeMethod<String>('storeMedia', {'bytes': bytes}))!;

  @override
  Future<void> addTag(int noteId, String tag) =>
      _channel.invokeMethod<void>('addTag', {'noteId': noteId, 'tag': tag});
}
