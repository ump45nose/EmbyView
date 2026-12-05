import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';
import 'home_state.dart';

export 'home_state.dart';

/// Owned by the account host, and reused when rebuilding its HomeLogic.
/// A different session or data facade cannot read this entry.
final class HomeCache {
  String? _sessionId;
  EmbyViewData? _owner;
  HomeData? _home;
  StreamSubscription<PlaybackEnded>? _events;

  HomeData? cachedHomeFor(EmbyViewServices services) =>
      _sessionId == services.sessionId && identical(_owner, services.data)
      ? _home
      : null;

  void cacheHome(EmbyViewServices services, HomeData home) {
    clear();
    _sessionId = services.sessionId;
    _owner = services.data;
    _home = home;
    // The host may keep the cache when the HomeLogic itself is off-screen
    // and disposed. As with the Mac shell cache, playback invalidates it.
    _events = services.playbackEvents?.ended.listen((_) => clear());
  }

  void clear() {
    unawaited(_events?.cancel());
    _events = null;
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
      zones: cached?.zones ?? const [],
    );
    _accounts = services.accounts.changes.listen((account) {
      _emit(state.copyWith(account: account));
    });
    _notices = services.accounts.connectionNotices.listen((event) {
      if (_disposed || _connectionProbes != 0 || state.stale) return;
      if (event.kind != ConnectionNoticeKind.offline &&
          (state.error != null || state.home == null)) {
        unawaited(_load(allowFailover: false));
      }
    });
    _preferences = services.preferences.changes.listen(_onPreferences);
    _events = services.playbackEvents?.ended.listen((_) {
      if (_disposed) return;
      _cache._invalidate(_services);
      if (!state.stale) unawaited(load());
    });
  }

  final EmbyViewServices _services;
  final HomeCache _cache;
  final bool _ownsCache;
  final bool enableAutoRetry;
  final Duration autoRetryInterval;
  late HomeState _state;
  HomeState get state => _state;
  late LocalPreferences _prefs;
  late String _zonesSig;
  StreamSubscription<AccountSnapshot>? _accounts;
  StreamSubscription<ConnectionNoticeEvent>? _notices;
  StreamSubscription<LocalPreferences>? _preferences;
  StreamSubscription<PlaybackEnded>? _events;
  Timer? _retryTimer;
  bool _disposed = false;
  int _loadToken = 0, _themeToken = 0, _connectionProbes = 0;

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

  void _onPreferences(LocalPreferences next) {
    if (_disposed) return;
    final sig = _zonesSignature(next.zones);
    final reload = next.seriesSort != state.seriesSort || sig != _zonesSig;
    final musicChanged = next.browseBgmMode != _prefs.browseBgmMode;
    _prefs = next;
    _zonesSig = sig;
    if (musicChanged) clearThemeSongs();
    if (reload) {
      _cache._invalidate(_services);
      _emit(state.copyWith(seriesSort: next.seriesSort));
      if (!state.stale) unawaited(load());
    }
  }

  /// The page calls this when it wants to defer playback refresh until visible.
  /// A subsequent explicit load resumes normal automatic refresh.
  void markStale() {
    if (_disposed) return;
    _cache._invalidate(_services);
    ++_loadToken;
    _cancelRetryTimer();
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
      (home.uhdDolbyVision?.total ?? 0) > 0;

  bool _isEmpty(HomeData home) =>
      !_hasHomeContent(home) ||
      (state.account.current?.visibleLibraryCount == 0 && home.zones.isEmpty);

  Future<void> load({bool refreshZones = false}) =>
      _load(refreshZones: refreshZones);

  Future<void> _load({
    bool refreshZones = false,
    bool allowFailover = true,
  }) async {
    if (_disposed) return;
    final token = ++_loadToken;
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
    if (_current(token)) await _load(allowFailover: false);
  }

  void _cancelRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _restartRetryTimer() {
    _cancelRetryTimer();
    if (!enableAutoRetry || _disposed) return;
    final interval = autoRetryInterval > Duration.zero
        ? autoRetryInterval
        : const Duration(seconds: 10);
    _retryTimer = Timer.periodic(interval, (_) {
      if (_disposed || !state.showingError || state.stale) {
        _cancelRetryTimer();
        return;
      }
      unawaited(retry());
    });
  }

  /// The page supplies the hero/focused card at its own dwell time.
  /// Selection is first theme song, or the configured preset when unavailable.
  /// Preset file resolution and all audio playback remain with the host.
  Future<void> loadThemeSongs(String? itemId) async {
    if (_disposed) return;
    final token = ++_themeToken;
    final data = _services.data;
    final mode = _prefs.browseBgmMode;
    final lookup =
        mode == BrowseBgmMode.movieTheme && itemId != null && data != null;
    _emit(
      state.copyWith(
        themeItemId: itemId,
        themeSongs: const [],
        themeLoading: lookup,
        usePresetBgm: !lookup && mode != BrowseBgmMode.off,
      ),
    );
    if (!lookup || _disposed || token != _themeToken) return;
    List<PreviewRef> songs;
    try {
      songs = (await data.themeMedia(itemId)).songs;
    } catch (_) {
      songs = const [];
    }
    if (_disposed || token != _themeToken) return;
    _emit(
      state.copyWith(
        themeSongs: songs,
        themeLoading: false,
        usePresetBgm: songs.isEmpty,
      ),
    );
  }

  void clearThemeSongs() {
    if (_disposed) return;
    ++_themeToken;
    _emit(
      state.copyWith(
        themeItemId: null,
        themeSongs: const [],
        themeLoading: false,
        usePresetBgm: false,
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRetryTimer();
    unawaited(_accounts?.cancel());
    unawaited(_notices?.cancel());
    unawaited(_preferences?.cancel());
    unawaited(_events?.cancel());
    if (_ownsCache) _cache.clear();
    super.dispose();
  }
}
