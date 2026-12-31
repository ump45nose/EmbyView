import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../../contracts/services.dart';

const _unset = Object();

final class CollectionState {
  const CollectionState({
    this.detail,
    this.loading = true,
    this.error,
    this.saving = false,
    this.actionError,
  });
  final CollectionDetail? detail;
  final bool loading, saving;
  final Object? error;
  final String? actionError;
  CollectionNextTarget? get next =>
      selectCollectionNextTarget(detail?.items ?? const []);
  CollectionState copyWith({
    Object? detail = _unset,
    bool? loading,
    Object? error = _unset,
    bool? saving,
    Object? actionError = _unset,
  }) => CollectionState(
    detail: identical(detail, _unset)
        ? this.detail
        : detail as CollectionDetail?,
    loading: loading ?? this.loading,
    error: identical(error, _unset) ? this.error : error,
    saving: saving ?? this.saving,
    actionError: identical(actionError, _unset)
        ? this.actionError
        : actionError as String?,
  );
}

/// Loads a collection using [load] and exposes its immutable [state]: detail,
/// loading, error, saving, actionError and the computed next target.
/// [toggleAllPlayed] updates the collection, [primaryTarget] and [itemTarget]
/// build playback targets, and [clearActionError] dismisses an action error.
/// Playback endings touching an item refresh the collection.
final class CollectionLogic extends ChangeNotifier {
  CollectionLogic({
    required EmbyViewServices services,
    required this.collectionId,
  }) : _data = services.data,
       _events = services.playbackEvents {
    _subscription = services.playbackEvents?.ended.listen((event) {
      final d = state.detail;
      if (d == null || d.items.any((item) => event.touches(item.card.id))) {
        unawaited(load(silent: true));
      }
    });
  }
  final String collectionId;
  final EmbyViewData? _data;
  final PlaybackEvents? _events;
  StreamSubscription<PlaybackEnded>? _subscription;
  Timer? _errorTimer;
  int _generation = 0;
  bool _disposed = false;
  CollectionState _state = const CollectionState();
  CollectionState get state => _state;
  void _emit(CollectionState value) {
    if (!_disposed) {
      _state = value;
      notifyListeners();
    }
  }

  Future<void> load({bool silent = false}) async {
    if (_disposed) return;
    final token = ++_generation, data = _data;
    if (data == null) {
      _emit(state.copyWith(loading: false, error: null));
      return;
    }
    // A background refresh with nothing on screen yet must still surface
    // its failure, or the page would sit on the placeholder forever.
    final quiet = silent && state.detail != null;
    if (!quiet) {
      _emit(state.copyWith(detail: null, loading: true, error: null));
    }
    try {
      final result = await data.collection(collectionId);
      if (_disposed || token != _generation) return;
      final snapshot = CollectionDetail(
        card: result.card,
        rawName: result.rawName,
        items: List.unmodifiable(result.items),
      );
      _emit(state.copyWith(detail: snapshot, loading: false, error: null));
    } catch (e) {
      if (!_disposed && token == _generation && !quiet) {
        _emit(state.copyWith(loading: false, error: e));
      }
    }
  }

  List<String> queueFrom(String id) {
    final items = state.detail?.items ?? const <CollectionItem>[];
    final index = items.indexWhere((item) => item.card.id == id);
    if (index < 0) return [id];
    return [for (final item in items.skip(index)) item.card.id];
  }

  PlayTarget? primaryTarget({bool sequential = false}) {
    final d = state.detail, next = state.next;
    if (d == null || next == null) return null;
    return PlayTarget(
      itemId: next.item.card.id,
      startAt: next.item.isInProgress ? next.item.resume?.position : null,
      queueItemIds: sequential ? queueFrom(next.item.card.id) : [next.item.card.id],
    );
  }

  /// A single film resumes only while it is in progress, as on TV.
  PlayTarget itemTarget(CollectionItem item) {
    return PlayTarget(
      itemId: item.card.id,
      startAt: item.isInProgress ? item.resume?.position : null,
    );
  }

  Future<void> toggleAllPlayed() async {
    final d = state.detail, data = _data;
    if (_disposed ||
        d == null ||
        data == null ||
        state.saving ||
        d.items.isEmpty) {
      return;
    }
    final next = !d.items.every((item) => item.isDone);
    _errorTimer?.cancel();
    _emit(state.copyWith(saving: true, actionError: null));
    final written = <String>[];
    try {
      for (final item in d.items) {
        if (item.isDone != next) {
          await data.setPlayed(item.card.id, next);
          written.add(item.card.id);
        }
      }
      if (_disposed) return;
      _emit(state.copyWith(saving: false));
      await load(silent: true);
    } catch (e) {
      if (_disposed) return;
      final reason = e is EmbyViewFailure ? e.reason : '请稍后重试';
      _emit(
        state.copyWith(
          saving: false,
          actionError: next ? '全部标为已看失败：$reason' : '取消全部已看失败：$reason',
        ),
      );
      _errorTimer = Timer(const Duration(seconds: 5), clearActionError);
      await load(silent: true);
    } finally {
      // Home's continue watching refreshes from this, as after playback.
      if (written.isNotEmpty) {
        _events?.reportWatchedChanged(WatchedChanged(written));
      }
    }
  }

  void clearActionError() {
    _errorTimer?.cancel();
    if (!_disposed && state.actionError != null) {
      _emit(state.copyWith(actionError: null));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    _errorTimer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
