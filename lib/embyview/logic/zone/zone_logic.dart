import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';
import '../home/browse_music_selection.dart';

const _unchanged = Object();

final class ZoneState {
  const ZoneState({
    this.zone,
    this.loading = true,
    this.error,
    this.openingRandom = false,
    this.randomCard,
    this.randomError,
    this.stale = false,
  });

  final ZoneData? zone;
  final bool loading;
  final Object? error;
  final bool openingRandom;
  final MediaCard? randomCard;
  final Object? randomError;
  final bool stale;

  // The choice of which recommendation is currently visible remains in the UI.
  List<HomeRecommendation> get recommendations {
    final data = zone;
    if (data == null) return const [];
    if (data.recommendations.isNotEmpty) {
      return List.unmodifiable(data.recommendations);
    }
    if (data.continueWatching.isNotEmpty) {
      final r = data.continueWatching.first;
      return List.unmodifiable([
        HomeRecommendation(
          card: r.card,
          reason: RecommendationReason.continueWatching,
          resume: r,
        ),
      ]);
    }
    final fallback =
        data.latest?.items.firstOrNull ??
        data.highRated?.items.firstOrNull ??
        data.genres.expand((g) => g.items).firstOrNull;
    return fallback == null
        ? const []
        : List.unmodifiable([
            HomeRecommendation(
              card: fallback,
              reason: RecommendationReason.daily,
            ),
          ]);
  }

  ZoneState copyWith({
    ZoneData? zone,
    bool? loading,
    Object? error = _unchanged,
    bool? openingRandom,
    Object? randomCard = _unchanged,
    Object? randomError = _unchanged,
    bool? stale,
  }) => ZoneState(
    zone: zone ?? this.zone,
    loading: loading ?? this.loading,
    error: identical(error, _unchanged) ? this.error : error,
    openingRandom: openingRandom ?? this.openingRandom,
    randomCard: identical(randomCard, _unchanged)
        ? this.randomCard
        : randomCard as MediaCard?,
    randomError: identical(randomError, _unchanged)
        ? this.randomError
        : randomError,
    stale: stale ?? this.stale,
  );
}

/// Zone landing data is independent of a wall listing. Opening "browse all"
/// uses [ZoneState.zone]'s all query to create a separate WallLogic.
final class ZoneLogic extends ChangeNotifier {
  ZoneLogic({required EmbyViewServices services, required this.zoneId})
    : _data = services.data,
      _preferences = services.preferences {
    _signature = _prefSignature(services.preferences.current.zones);
    _prefs = services.preferences.changes.listen((prefs) {
      final sig = _prefSignature(prefs.zones);
      if (_disposed || sig == _signature) return;
      _signature = sig;
      unawaited(load());
    });
    _playback = services.playbackEvents?.ended.listen((_) {
      if (_disposed) return;
      if (_deferPlaybackRefresh) {
        _emit(state.copyWith(stale: true));
      } else {
        unawaited(load());
      }
    });
  }

  final String zoneId;
  final EmbyViewData? _data;
  final EmbyViewPreferences _preferences;
  late final StreamSubscription<LocalPreferences> _prefs;
  StreamSubscription<PlaybackEnded>? _playback;
  late String _signature;
  ZoneState _state = const ZoneState();
  ZoneState get state => _state;
  int _generation = 0;
  bool _disposed = false, _deferPlaybackRefresh = false;

  void _emit(ZoneState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  /// The page owns visibility; a covered Mac page defers playback refresh.
  Future<void> setPlaybackRefreshDeferred(bool deferred) async {
    if (_disposed) return;
    _deferPlaybackRefresh = deferred;
    if (!deferred && state.stale) await load();
  }

  Future<void> load() async {
    if (_disposed) return;
    final gen = ++_generation;
    final data = _data;
    if (data == null) {
      _emit(const ZoneState(loading: false));
      return;
    }
    _emit(
      state.copyWith(loading: state.zone == null, error: null, stale: false),
    );
    try {
      final zone = await data.zone(zoneId);
      if (_disposed || gen != _generation) return;
      _emit(
        state.copyWith(
          zone: zone,
          loading: false,
          error: null,
          randomError: null,
        ),
      );
    } catch (e) {
      if (_disposed || gen != _generation) return;
      // Refresh failure retains the previous zone, like the Mac page.
      _emit(state.copyWith(loading: false, error: e));
    }
  }

  /// The page opens the resulting card, if any. No routing or player UI here.
  Future<void> openRandom() async {
    final data = _data;
    if (_disposed || data == null || state.openingRandom) return;
    _emit(
      state.copyWith(openingRandom: true, randomCard: null, randomError: null),
    );
    try {
      final card = await data.randomInZone(zoneId);
      if (!_disposed) {
        _emit(state.copyWith(openingRandom: false, randomCard: card));
      }
    } catch (e) {
      if (!_disposed) {
        _emit(state.copyWith(openingRandom: false, randomError: e));
      }
    }
  }

  WallQuery? genreQuery(String genreId) {
    final q = state.zone?.all;
    if (q == null) return null;
    return (
      scope: q.scope,
      sort: q.sort,
      sortOrder: q.sortOrder,
      watched: q.watched,
      genreId: genreId,
      years: q.years,
      technology: q.technology,
    );
  }

  String _prefSignature(List<ZonePreference> zones) {
    for (final z in zones) {
      if (z.id != zoneId) continue;
      final rule = switch (z.rule) {
        LibraryZoneRule(:final libraryId) => 'l:$libraryId',
        GenreZoneRule(:final genreId) => 'g:$genreId',
        TechnologyZoneRule(:final technology) => 't:${technology.name}',
      };
      return '${z.id}:${z.name}:${z.iconKey}:${z.colorSlot}:$rule';
    }
    return '';
  }

  /// Resolves the theme song for a focused hero card without mutating zone state.
  Future<PreviewRef?> themeSongFor(String itemId) async {
    if (_disposed) return null;
    final selection = await BrowseMusicQuery(
      data: _data,
      mode: _preferences.current.browseBgmMode,
      itemId: itemId,
    ).resolve();
    return _disposed ? null : selection.themeSong;
  }

  /// Toggles favorite status for a hero item (used by TV zone hero action).
  /// Catches failures internally and returns whether the update succeeded.
  Future<bool> setFavorite(String itemId, bool favorite) async {
    final data = _data;
    if (_disposed || data == null) return false;
    try {
      await data.setFavorite(itemId, favorite);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    unawaited(_prefs.cancel());
    unawaited(_playback?.cancel());
    super.dispose();
  }
}
