import 'dart:async';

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
    _invalidator?.invalidateBrowseCache();
    _controller.add(event);
  }

  Future<void> close() => _controller.close();
}
