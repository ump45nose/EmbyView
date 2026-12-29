import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/services.dart';

/// What the signed-in user has queued for the server's nightly delete.
///
/// One instance per account session, shared by every surface that shows a
/// title: walls, shelves, detail, quick look, the pick list and the player.
/// Marking only writes a list entry, so it is instant and safe during playback.
final class DeletionMarks extends ChangeNotifier {
  DeletionMarks._(this._source);

  static final _bySession = Expando<DeletionMarks>();

  /// Null while signed out or when the server binding cannot queue deletions.
  static DeletionMarks? of(EmbyViewServices? services) {
    final Object? data = services?.data;
    return data is DeletionQueueSource
        ? _bySession[data] ??= DeletionMarks._(data)
        : null;
  }

  final DeletionQueueSource _source;
  DeletionQueue _queue = (itemIds: const {}, seriesIds: const {});
  final _pending = <String, bool>{};
  Future<void>? _load;
  Future<void> _writes = Future.value();

  /// Reads the queue once; a failed read is retried on the next call.
  Future<void> ensureLoaded() => _load ??= () async {
    try {
      _queue = await _source.deletionQueue();
      notifyListeners();
    } catch (_) {
      _load = null;
    }
  }();

  bool isMarked(MediaCard card) =>
      _pending[card.id] ??
      (card.seriesId == null ? null : _pending[card.seriesId]) ??
      (_queue.itemIds.contains(card.id) || _queue.seriesIds.contains(card.id));

  /// Flips the mark at once and returns the reason when the server refused it.
  Future<String?> toggle(MediaCard card) {
    if (!card.canDelete) return Future.value('没有删除权限');
    final next = !isMarked(card);
    _pending[card.id] = next;
    notifyListeners();
    // Writes run in order, so quick marks never race on the same list.
    final done = _writes.then((_) async {
      try {
        _queue = await _source.setQueuedForDeletion(card.id, next);
        _load ??= Future.value();
        return null;
      } catch (error) {
        return error is EmbyViewFailure ? error.reason : '请稍后重试';
      } finally {
        if (_pending[card.id] == next) _pending.remove(card.id);
        notifyListeners();
      }
    });
    _writes = done;
    return done;
  }
}
