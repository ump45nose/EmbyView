import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../../contracts/services.dart';
import '../shared/deletion_marks.dart';
import '../wall/wall_logic.dart';

/// The list a playing film belongs to, for stepping to its neighbours and for
/// opening the pick list over the picture.
///
/// One per player visit: it outlives reopening another version, so the place
/// in the list is kept. A film opened from a wall uses that wall's order and
/// filters; any other film uses the title wall of its own zone.
final class PlayerTitlesLogic extends ChangeNotifier {
  PlayerTitlesLogic({EmbyViewServices? services, WallLogic? wall})
    : _services = services,
      _wall = wall?.share(),
      _ownsOrder = wall != null,
      _marks = DeletionMarks.of(services) {
    _wall?.addListener(_onWall);
    _marks?.addListener(_syncQueue);
  }

  final EmbyViewServices? _services;
  final DeletionMarks? _marks;
  WallLogic? _wall;
  PlaybackSession? _session;
  StreamSubscription<PlaybackSnapshot>? _changes;
  MediaCard? _item;

  /// The title the place refers to: the one playing, or the one on its way.
  String? _placeId;
  int? _place;
  int _turn = 0;
  String? _pendingId, _searchedFor, _reloadedFor;
  bool _fixedQueue = false, _pickAccepted = false;
  bool _ownsOrder, _searching = false, _started = false, _disposed = false;

  /// Titles that did not load since the last one that did, such as files
  /// deleted on the server; stepping goes past them.
  final _unavailable = <String>{};

  /// What the session was last told to play after which title.
  (String, List<String>)? _queued;

  /// The list to show; null while there is none for what is playing.
  WallLogic? get wall => _place == null ? null : _wall;
  int get place => _place ?? 0;

  /// Whether the list of the playing film is still on its way.
  bool get opening {
    final item = _item;
    final Object? data = _services?.data;
    return wall == null &&
        item?.kind == MediaKind.movie &&
        data is TitleWallSource &&
        (_searching || _searchedFor != item!.id);
  }

  /// Whether this list decides what comes next. A film started from another
  /// queue, such as a collection, keeps that queue's order until a title is
  /// chosen here.
  bool get ownsOrder => wall != null && _ownsOrder;

  /// A browsable zone must not supply missing neighbours at a collection edge.
  bool get followsSessionQueue => _fixedQueue && !_ownsOrder;

  /// Whether another title was asked for and is not playing yet.
  bool get switching => _pendingId != null;

  MediaCard? get previous => _cardAt(_neighbour(-1));
  MediaCard? get next => _cardAt(_neighbour(1));

  void attach(PlaybackSession session) {
    if (_disposed || identical(session, _session)) return;
    unawaited(_changes?.cancel());
    _session = session;
    _pickAccepted = false;
    // An explicit list without a wall belongs to the session (e.g. a
    // collection). Its last title is a boundary, even for a one-film list.
    _fixedQueue = !_ownsOrder && session.snapshot.target.queueItemIds.isNotEmpty;
    _pendingId = null;
    _queued = null;
    _started = false;
    _changes = session.changes.listen(_onSnapshot);
    _onSnapshot(session.snapshot);
  }

  /// Plays the title before or after the current one and returns why it could
  /// not. Repeated steps count from the title last asked for.
  Future<String?> step(int delta) async {
    final index = _neighbour(delta), wall = _wall;
    if (index == null || wall == null) return null;
    final target = wall.playTargetAt(index);
    return target == null ? null : play(target, index);
  }

  /// Plays [target], the title at [index].
  Future<String?> play(PlayTarget target, int index) async {
    final Object? session = _session;
    if (session is! PlaybackTitleControl) return '当前不能换片';
    final turn = ++_turn;
    _pickAccepted = false;
    _pendingId = target.itemId;
    _setPlace(target.itemId, index);
    try {
      await session.playTitle(target);
      if (_disposed || turn != _turn || !identical(session, _session)) return null;
      // A completed command can still be waiting for video, or have failed
      // through the playback stream. Only the chosen film's first frame counts.
      final snapshot = _session!.snapshot;
      _pickAccepted = true;
      _queued = null;
      _finishPick(snapshot);
      _syncQueue();
      return snapshot.phase == PlaybackPhase.failed ? snapshot.failure?.reason : null;
    } catch (error) {
      if (_disposed || turn != _turn || !identical(session, _session)) return null;
      _unavailable.add(target.itemId);
      _pendingId = null;
      _locate();
      _syncQueue();
      notifyListeners();
      return error is EmbyViewFailure ? error.reason : '换片失败，请重试';
    }
  }

  static bool _hasPicture(PlaybackSnapshot snapshot) =>
      snapshot.firstFrameLatency != null &&
      (snapshot.phase == PlaybackPhase.playing ||
          snapshot.phase == PlaybackPhase.paused ||
          snapshot.phase == PlaybackPhase.buffering);

  void _finishPick(PlaybackSnapshot snapshot) {
    if (_pendingId == null || _pendingId != snapshot.target.itemId) return;
    if (snapshot.phase == PlaybackPhase.failed || snapshot.phase == PlaybackPhase.ended) {
      _pendingId = null;
    } else {
      if (!_pickAccepted || snapshot.item?.id != _pendingId || !_hasPicture(snapshot)) return;
      _pendingId = null;
      _ownsOrder = true;
    }
    notifyListeners();
  }

  bool _canFollow(MediaCard card) =>
      card.kind == MediaKind.movie &&
      !_unavailable.contains(card.id) &&
      !(_marks?.isMarked(card) ?? false);

  /// Keeps what plays by itself in line with the list: marks and further pages
  /// arrive while a title is playing.
  void _syncQueue() {
    final Object? session = _session;
    final wall = _wall, place = _place, id = _item?.id;
    if (_disposed ||
        !_started ||
        !ownsOrder ||
        switching ||
        id == null ||
        id != _placeId ||
        session is! PlaybackTitleControl) {
      return;
    }
    final ids = <String>[];
    final here = wall!.cardAt(place!);
    if (here == null) return;
    for (
      var i = here.id == id ? place + 1 : place;
      ids.length < WallLogic.maxQueuedTitles - 1;
      i++
    ) {
      final card = wall.cardAt(i);
      if (card == null) break;
      if (card.id != id && _canFollow(card)) ids.add(card.id);
    }
    final last = _queued;
    if (last != null && last.$1 == id && listEquals(last.$2, ids)) return;
    final sent = _queued = (id, ids);
    unawaited(
      session.queueTitles(id, ids).catchError((_) {
        // The next change of the list tries again.
        if (identical(_queued, sent)) _queued = null;
      }),
    );
  }

  MediaCard? _cardAt(int? index) => index == null ? null : _wall?.cardAt(index);

  int? _neighbour(int step) {
    if (followsSessionQueue) return null;
    final wall = _wall, place = _place;
    if (wall == null || place == null) return null;
    final total = wall.state.info?.total ?? 0;
    final here = wall.cardAt(place);
    // A watched film may leave an "unwatched" wall; the next one then stands
    // in its place.
    final gone = here != null && here.id != _placeId;
    for (
      var i = gone && step > 0 ? place : place + step;
      i >= 0 && i < total;
      i += step
    ) {
      final card = wall.cardAt(i);
      if (card == null) {
        wall.requestPage(i ~/ wall.pageSize);
        return null;
      }
      if (_canFollow(card)) return i;
    }
    return null;
  }

  void _onSnapshot(PlaybackSnapshot snapshot) {
    final item = snapshot.item;
    if (_disposed || item == null) return;
    if (item.id != _item?.id) {
      _item = item;
      _started = false;
      _queued = null;
      if (_pendingId == null && _placeId != item.id) {
        _locate();
        notifyListeners();
      }
    }
    _finishPick(snapshot);
    if (!_started && _hasPicture(snapshot)) {
      _started = true;
      _unavailable.clear();
      _syncQueue();
    }
    // Looking the zone up may read the whole catalogue, so the picture goes
    // first.
    if (_place == null &&
        _wall?.state.loading != true &&
        snapshot.firstFrameLatency != null) {
      unawaited(_openZoneWall(item));
    }
  }

  void _locate() {
    final item = _item;
    final index = item == null || item.kind != MediaKind.movie
        ? null
        : _wall?.indexOf(item.id);
    if (index == null) {
      _place = _placeId = null;
    } else {
      _setPlace(item!.id, index);
    }
  }

  void _setPlace(String id, int index) {
    _placeId = id;
    _place = index;
    _loadAround();
    notifyListeners();
  }

  void _loadAround() {
    final wall = _wall, place = _place;
    if (wall == null || place == null) return;
    for (final i in [
      place,
      place + WallLogic.maxQueuedTitles,
      place - WallLogic.maxQueuedTitles,
    ]) {
      if (i >= 0) wall.requestPage(i ~/ wall.pageSize);
    }
  }

  Future<void> _openZoneWall(MediaCard item) async {
    final services = _services;
    final Object? data = services?.data;
    if (item.kind != MediaKind.movie ||
        _searchedFor == item.id ||
        data is! TitleWallSource) {
      return;
    }
    _searchedFor = item.id;
    _searching = true;
    try {
      final query = await data.titleWallFor(item.id);
      if (query == null || _disposed || _item?.id != item.id || _place != null) {
        return;
      }
      final wall = WallLogic(services: services!, initialQuery: query);
      _wall
        ?..removeListener(_onWall)
        ..dispose();
      _wall = wall..addListener(_onWall);
      _ownsOrder = false;
      await wall.reload();
    } catch (_) {
      // Playing goes on without a list; the next film looks again.
    } finally {
      if (_searchedFor == item.id) {
        _searching = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  void _onWall() {
    final wall = _wall;
    if (_disposed || wall == null || wall.state.info == null) return;
    if (_place == null) {
      _locate();
    } else if (wall.cardAt(_place!)?.id != _placeId) {
      // Reloaded: the order may have moved under the title.
      final index = wall.indexOf(_placeId!);
      if (index != null) _place = index;
      _loadAround();
    }
    final failed = wall.state.pageErrors.keys.firstOrNull;
    if (failed != null && _reloadedFor != _placeId) {
      _reloadedFor = _placeId;
      unawaited(wall.retryPage(failed));
    }
    _syncQueue();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _marks?.removeListener(_syncQueue);
    unawaited(_changes?.cancel());
    _wall
      ?..removeListener(_onWall)
      ..dispose();
    super.dispose();
  }
}
