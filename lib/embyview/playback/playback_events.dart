import 'dart:async';

import 'package:flutter/foundation.dart';

import '../contracts/media.dart';
import '../contracts/playback.dart';

/// Account-scoped playback notifications and browse cache invalidation.
final class PlaybackEventBus implements PlaybackEvents {
  PlaybackEventBus([this._invalidator]);

  final BrowseCacheInvalidator? _invalidator;
  final _controller = StreamController<PlaybackEnded>.broadcast();

  @override
  Stream<PlaybackEnded> get ended => _controller.stream;

  void emit(PlaybackEnded event) {
    if (_controller.isClosed) return;
    // A failed cache clear must not swallow the event: pages still refresh.
    try {
      _invalidator?.invalidateBrowseCache();
    } catch (e, st) {
      debugPrint('[PlaybackEventBus] Invalidating browse cache failed: $e\n$st');
    }
    _controller.add(event);
  }

  Future<void> close() => _controller.close();
}
