import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/media.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';
import '../shared/playback_rules.dart';
import 'browse_music_selection.dart';
import 'home_state.dart';

export 'home_state.dart';

/// Owned by the account host, and reused when rebuilding its HomeLogic.
/// A different session or data facade cannot read this entry.
final class HomeCache {
  String? _sessionId;
  EmbyViewData? _owner;
  HomeData? _home;
  final _events = <StreamSubscription<Object>>[];

  HomeData? cachedHomeFor(EmbyViewServices services) =>
      cachedHomeForOwner(services.sessionId, services.data);

  HomeData? cachedHomeForOwner(String? sessionId, Object? dataOwner) =>
      _sessionId == sessionId && identical(_owner, dataOwner) ? _home : null;

  void cacheHome(EmbyViewServices services, HomeData home) {
    clear();
    _sessionId = services.sessionId;
    _owner = services.data;
    _home = home;
    // The host may keep the cache when the HomeLogic itself is off-screen
    // and disposed. As with the Mac shell cache, playback and marking an item
    // watched invalidate it.
    final events = services.playbackEvents;
    if (events != null) {
      _events.addAll([
        events.ended.listen((_) => clear()),
        events.watchedChanged.listen((_) => clear()),
      ]);
    }
  }

  void invalidateForOwner(String? sessionId, Object? dataOwner) {
    if (_sessionId == sessionId && identical(_owner, dataOwner)) clear();
  }

  void clear() {
    for (final sub in _events) {
      unawaited(sub.cancel());
    }
    _events.clear();
    _sessionId = null;
    _owner = null;
    _home = null;
  }

  void _invalidate(EmbyViewServices services) {
    if (cachedHomeFor(services) != null) clear();
  }
}

final class HomeLogic extends ChangeNotifier {
  HomeLogic({
    required EmbyViewServices services,
    HomeCache? cache,
    this.enableAutoRetry = true,
    this.autoRetryInterval = const Duration(seconds: 10),
  }) : _services = services,
       _ownsCache = cache == null,
       _cache = cache ?? HomeCache() {
    final prefs = services.preferences.current;
    _prefs = prefs;
    _zonesSig = _zonesSignature(prefs.zones);
    final cached = _cache.cachedHomeFor(services);
    _state = HomeState(
      home: cached,
      loading: cached == null && services.data != null,
      emptyLibraries: services.data == null,
      seriesSort: prefs.seriesSort,
      account: services.accounts.snapshot,
      zones: cached?.zones ?? services.data?.cachedZones() ?? const [],
    );
    _accounts = services.accounts.changes.listen((account) {
      _emit(state.copyWith(account: account));
    });
    _notices = services.accounts.connectionNotices.listen((event) {
      if (_disposed || _connectionProbes != 0) return;
      if (event.kind != ConnectionNoticeKind.offline &&
          (state.error != null || state.home == null)) {
        if (!_visible) {
          _deferRefresh(allowFailover: false);
          return;
        }
        if (!state.stale) unawaited(_load(allowFailover: false));
      }
    });
    _preferences = services.preferences.changes.listen(_onPreferences);
    final events = services.playbackEvents;
    if (events != null) {
      _events.addAll([
        events.ended.listen((_) => _onWatchProgress()),
        events.watchedChanged.listen((_) => _onWatchProgress()),
      ]);
    }
  }

  final EmbyViewServices _services;
  final HomeCache _cache;
  final bool _ownsCache;
  final bool enableAutoRetry;
  final Duration autoRetryInterval;
  late HomeState _state;
  HomeState get state => _state;

  String resumeLine(ResumeCard? resume) => resumeCaption(resume);

  PlayTarget? nextEpisodeAfter(
    MediaCard current, {
    required List<MediaCard> orderedEpisodes,
    bool serverNextUpKnown = false,
    MediaCard? serverNextUp,
  }) => nextEpisodeTarget(
    current: current,
    orderedEpisodes: orderedEpisodes,
    serverNextUpKnown: serverNextUpKnown,
    serverNextUp: serverNextUp,
  );
  late LocalPreferences _prefs;
  late String _zonesSig;
  StreamSubscription<AccountSnapshot>? _accounts;
  StreamSubscription<ConnectionNoticeEvent>? _notices;
  StreamSubscription<LocalPreferences>? _preferences;
  final _events = <StreamSubscription<Object>>[];
  Timer? _retryTimer;
  bool _disposed = false;
  bool _visible = true;
  bool _deferredAllowFailover = true;
  int _loadToken = 0, _connectionProbes = 0;

  bool _current(int token) => !_disposed && token == _loadToken;

  void _emit(HomeState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  static String _zonesSignature(List<ZonePreference> zones) => [
    for (final z in zones)
      '${z.id}:${z.name}:${z.iconKey}:${z.colorSlot}:${switch (z.rule) {
        LibraryZoneRule(:final libraryId) => 'l:$libraryId',
        GenreZoneRule(:final genreId) => 'g:$genreId',
        TechnologyZoneRule(:final technology) => 't:${technology.name}',
      }}',
  ].join('|');

  /// Playback ended or an item was marked watched: continue watching and the
  /// recommendations change. While hidden (e.g. under the detail page) the
  /// reload waits until home is visible again.
  void _onWatchProgress() {
    if (_disposed) return;
    if (!_visible) {
      _deferRefresh(allowFailover: true);
      return;
    }
    _cache._invalidate(_services);
    if (!state.stale) unawaited(load());
  }

  void _onPreferences(LocalPreferences next) {
    if (_disposed) return;
    final sig = _zonesSignature(next.zones);
    final reload = next.seriesSort != state.seriesSort || sig != _zonesSig;
    _prefs = next;
    _zonesSig = sig;
    if (reload) {
      if (!_visible) {
        _deferRefresh(allowFailover: true, seriesSort: next.seriesSort);
        return;
      }
      _cache._invalidate(_services);
      _emit(state.copyWith(seriesSort: next.seriesSort));
      if (!state.stale) unawaited(load());
    }
  }

  void _deferRefresh({required bool allowFailover, ShelfSort? seriesSort}) {
    if (_disposed) return;
    _cache._invalidate(_services);
    ++_loadToken;
    _cancelRetryTimer();
    if (!state.stale) {
      _deferredAllowFailover = allowFailover;
    } else if (allowFailover) {
      _deferredAllowFailover = true;
    }
    _emit(state.copyWith(stale: true, loading: false, seriesSort: seriesSort));
  }

  /// Tells the logic whether the home page is currently visible.
  /// Hiding does not clear cached data or mark stale; instead, playback,
  /// preference, or connection-recovery refreshes that arrive while hidden
  /// invalidate in-flight requests, mark [HomeState.stale], and wait until
  /// visible again.
  void setVisible(bool visible) {
    if (_disposed || _visible == visible) return;
    _visible = visible;
    if (!visible) {
      _cancelRetryTimer();
      return;
    }
    if (state.stale) {
      final allowFailover = _deferredAllowFailover;
      _deferredAllowFailover = true;
      unawaited(load(allowFailover: allowFailover));
    } else if (state.showingError) {
      _restartRetryTimer();
    }
  }

  /// The page calls this when it wants to defer playback refresh until visible.
  /// A subsequent explicit load resumes normal automatic refresh.
  void markStale() {
    if (_disposed) return;
    _cache._invalidate(_services);
    ++_loadToken;
    _cancelRetryTimer();
    _deferredAllowFailover = true;
    _emit(state.copyWith(stale: true, loading: false));
  }

  static bool _hasHomeContent(HomeData home) =>
      home.zones.isNotEmpty ||
      home.recommendations.isNotEmpty ||
      home.continueWatching.isNotEmpty ||
      (home.recentMovies?.items.isNotEmpty ?? false) ||
      (home.anime?.items.isNotEmpty ?? false) ||
      (home.series?.items.isNotEmpty ?? false) ||
      (home.collections?.items.isNotEmpty ?? false) ||
      (home.documentaries?.items.isNotEmpty ?? false) ||
      (home.shortHighRated?.total ?? 0) > 0 ||
      (home.uhdDolbyVision?.total ?? 0) > 0 ||
      home.featuredGroups.any((g) => g.total > 0 || g.posters.isNotEmpty);

  bool _isEmpty(HomeData home) =>
      !_hasHomeContent(home) ||
      (state.account.current?.visibleLibraryCount == 0 && home.zones.isEmpty);

  Future<void> load({bool refreshZones = false, bool allowFailover = true}) =>
      _load(refreshZones: refreshZones, allowFailover: allowFailover);

  Future<void> _load({
    bool refreshZones = false,
    bool allowFailover = true,
  }) async {
    if (_disposed) return;
    final token = ++_loadToken;
    _deferredAllowFailover = true;
    _cancelRetryTimer();
    final data = _services.data;
    if (data == null) {
      _cache._invalidate(_services);
      _emit(
        state.copyWith(
          home: null,
          loading: false,
          error: null,
          stale: false,
          emptyLibraries: true,
          zones: const [],
        ),
      );
      return;
    }
    _emit(
      state.copyWith(
        stale: false,
        loading: state.home == null,
        error: state.home == null ? null : state.error,
      ),
    );
    if (!_current(token)) return;
    try {
      final home = await data.home(seriesSort: state.seriesSort);
      if (!_current(token)) return;
      final empty = _isEmpty(home);
      if (empty) {
        _cache._invalidate(_services);
      } else {
        _cache.cacheHome(_services, home);
      }
      _emit(
        state.copyWith(
          home: home,
          loading: false,
          error: null,
          emptyLibraries: empty,
          zones: empty
              ? const []
              : (home.zones.isNotEmpty ? home.zones : state.zones),
        ),
      );
      if (_current(token) && !empty && refreshZones && home.zones.isEmpty) {
        try {
          final zones = await data.zones();
          if (_current(token) && zones.isNotEmpty) {
            _emit(state.copyWith(zones: zones));
          }
        } catch (_) {
          // A secondary zone-catalog failure must not hide the loaded home.
        }
      }
    } catch (error) {
      if (!_current(token)) return;
      if (allowFailover &&
          HomeState.connectionFailure(error) &&
          _services.preferences.current.autoSwitchServerAddress) {
        _connectionProbes++;
        Uri? address;
        try {
          address = await _services.accounts.probeAndFailover();
        } catch (_) {
          // Keep the original home failure.
        } finally {
          _connectionProbes--;
        }
        if (!_current(token)) return;
        if (address != null) {
          if (!_visible) {
            _deferRefresh(allowFailover: false);
            return;
          }
          await _load(refreshZones: refreshZones, allowFailover: false);
          return;
        }
      }
      _emit(state.copyWith(error: error, loading: false));
      if (_current(token) && state.showingError) _restartRetryTimer();
    }
  }

  Future<void> retry() async {
    if (_disposed || _connectionProbes != 0) return;
    if (!_visible) {
      _deferRefresh(allowFailover: false);
      return;
    }
    final token = ++_loadToken;
    _cancelRetryTimer();
    _connectionProbes++;
    try {
      await _services.accounts.retryConnection();
    } catch (_) {
      // As on Mac, try loading even if the probe failed.
    } finally {
      _connectionProbes--;
    }
    if (!_current(token)) return;
    if (!_visible) {
      _deferRefresh(allowFailover: false);
      return;
    }
    await _load(allowFailover: false);
  }

  void _cancelRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _restartRetryTimer() {
    _cancelRetryTimer();
    if (!enableAutoRetry || _disposed || !_visible) return;
    final interval = autoRetryInterval > Duration.zero
        ? autoRetryInterval
        : const Duration(seconds: 10);
    _retryTimer = Timer.periodic(interval, (_) {
      if (_disposed || !_visible || !state.showingError || state.stale) {
        _cancelRetryTimer();
        return;
      }
      unawaited(retry());
    });
  }

  /// Resolves the theme song for a focused hero card without mutating home state.
  Future<PreviewRef?> themeSongFor(String itemId) async {
    if (_disposed) return null;
    final selection = await BrowseMusicQuery(
      data: _services.data,
      mode: _prefs.browseBgmMode,
      itemId: itemId,
    ).resolve();
    return _disposed ? null : selection.themeSong;
  }

  /// Toggles favorite status for a hero item (used by TV home hero action).
  /// Catches failures internally and returns whether the update succeeded.
  Future<bool> setFavorite(String itemId, bool favorite) async {
    final data = _services.data;
    if (_disposed || data == null) return false;
    try {
      await data.setFavorite(itemId, favorite);
      _cache._invalidate(_services);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRetryTimer();
    unawaited(_accounts?.cancel());
    unawaited(_notices?.cancel());
    unawaited(_preferences?.cancel());
    for (final sub in _events) {
      unawaited(sub.cancel());
    }
    if (_ownsCache) _cache.clear();
    super.dispose();
  }
}
