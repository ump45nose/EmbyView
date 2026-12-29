import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../../contracts/services.dart';
import '../../contracts/subtitles.dart';
import '../shared/playback_rules.dart' hide hasResumeProgress;
import '../shared/playback_rules.dart' as playback_rules;
import 'detail_state.dart';

export 'detail_state.dart';

final class DetailLogic extends ChangeNotifier {
  DetailLogic({
    required EmbyViewServices services,
    required this.itemId,
    this.fetchSafeStills = true,
    this.fetchEpisodeAvailability = true,
  }) : _services = services {
    _events = services.playbackEvents?.ended.listen((event) {
      unawaited(_refreshPlayback(event));
    });
  }

  final EmbyViewServices _services;
  final String itemId;
  final bool fetchSafeStills;
  final bool fetchEpisodeAvailability;
  DetailState _state = DetailState();
  DetailState get state => _state;
  EmbyViewData? get _data => _services.data;
  StreamSubscription<PlaybackEnded>? _events;
  Timer? _actionTimer;
  bool _disposed = false;
  int _loadToken = 0, _selectionToken = 0, _refreshToken = 0;
  int _requestToken = 0, _favoriteRevision = 0, _playedRevision = 0;
  int _sampleRequest = 0;
  final _seasonRequests = <String, int>{};
  final _episodeWrites = <String, (int, EpisodeCard)>{};
  final _availabilityRequests = <String, int>{};
  final _episodeDetailRequests = <String, int>{};

  bool _current(int token) => !_disposed && token == _loadToken;

  void _emit(DetailState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  static Future<T> _safe<T>(Future<T> Function() fn, T fallback) async {
    try {
      return await fn();
    } catch (_) {
      return fallback;
    }
  }

  Future<void> load() async {
    if (_disposed) return;
    final token = ++_loadToken;
    ++_selectionToken;
    ++_refreshToken;
    _seasonRequests.clear();
    _episodeWrites.clear();
    _availabilityRequests.clear();
    _episodeDetailRequests.clear();
    _actionTimer?.cancel();
    final data = _data;
    _emit(DetailState(loading: data != null));
    if (data == null) return;
    final people = _safe(() => data.people(itemId), const <PersonCredit>[]);
    final similar = _safe(
      () => data.similar(itemId, limit: 16),
      const <MediaCard>[],
    );
    final theme = _safe(() => data.themeMedia(itemId), const ThemeMedia());
    final quality = _safe<MediaQuality?>(() => data.quality(itemId), null);

    late final MediaDetail detail;
    try {
      detail = await data.detail(itemId);
    } catch (error) {
      if (_current(token)) _emit(state.copyWith(loading: false, error: error));
      return;
    }
    if (!_current(token)) return;
    final series = detail.card.kind == MediaKind.series;
    _emit(
      state.copyWith(
        detail: detail,
        loading: false,
        loadingEpisodes: series,
        favorite: detail.card.favorite == true,
        played: detail.card.played == true,
        quality: _qualityVersion(detail)?.toQuality() ?? detail.card.quality,
      ),
    );
    _prepare(activeVersion?.id);
    final subs = _services.subtitles;
    if (subs != null) {
      unawaited(
        _safe<SubtitleAvailability?>(
          () => subs.availability(itemId),
          null,
        ).then((value) {
          if (_current(token) && value != null) {
            _emit(state.copyWith(itemAvailability: value));
          }
        }),
      );
    }
    final (p, s, t, q) = await (people, similar, theme, quality).wait;
    if (!_current(token)) return;
    _emit(
      state.copyWith(
        people: p,
        similar: s,
        themeMedia: t,
        quality:
            _qualityVersion(detail)?.toQuality() ??
            _mergeQuality(detail.card.quality, q),
      ),
    );
    if (series) await _loadSeries(data, token);
  }

  Future<void> _loadSeries(EmbyViewData data, int token) async {
    final selection = _selectionToken;
    final refresh = _refreshToken;
    final (seasons, stills) = await (
      _safe(() => data.seasons(itemId), const <SeasonSummary>[]),
      fetchSafeStills
          ? _safe(() => data.safeEpisodeStills(itemId), const <SafeEpisodeStill>[])
          : Future.value(const <SafeEpisodeStill>[]),
    ).wait;
    if (!_current(token) || refresh != _refreshToken) return;
    final target = state.detail?.resume?.target ?? state.detail?.playTarget;
    var chosen = seasons.indexWhere((s) => s.id == target?.seasonId);
    // Grouped shows can expose a different season Id in NextUp. Its episode
    // identity still supplies the season number; do not fall back to season 1.
    if (chosen < 0 && state.detail?.resume?.card.seasonNumber != null) {
      chosen = seasons.indexWhere(
        (s) => s.number == state.detail!.resume!.card.seasonNumber,
      );
    }
    final preferred = chosen >= 0;
    if (!preferred) chosen = 0;
    _emit(
      state.copyWith(
        seasons: seasons,
        safeStills: stills,
        seasonIndex: chosen,
        loadingEpisodes: seasons.isNotEmpty,
      ),
    );
    if (seasons.isEmpty) return;
    bool current() =>
        _current(token) &&
        selection == _selectionToken &&
        refresh == _refreshToken;
    if (!current()) return;
    if (preferred) {
      await _fetchSeason(seasons[chosen].id, token, selection: selection);
      if (!current()) return;
      for (var i = 0; i < chosen; i++) {
        unawaited(_fetchSeason(seasons[i].id, token, silent: true));
      }
    } else {
      for (var i = 0; i < seasons.length; i++) {
        final episodes = await _fetchSeason(
          seasons[i].id,
          token,
          selection: selection,
        );
        if (!current()) return;
        if (episodes?.episodes.any((e) => e.played != true) ?? false) {
          chosen = i;
          break;
        }
      }
    }
    if (!current()) return;
    _emit(state.copyWith(seasonIndex: chosen, loadingEpisodes: false));
    _queryAvailability();
    await _loadSample(token);
  }

  Future<void> _loadSample(int token) async {
    final data = _data;
    if (data == null) return;
    // The episode Play starts, which moves on once an episode is finished.
    final target = (state.detail?.resume?.target ?? state.detail?.playTarget)
        ?.itemId;
    final id = target != null && target.isNotEmpty && target != itemId
        ? target
        : nextUpEpisode?.card.id;
    if (id == null || id.isEmpty) return;
    final request = _sampleRequest = ++_requestToken;
    if (state.sampleEpisodeDetail?.card.id == id) return;
    final sample = await _safe<MediaDetail?>(() => data.detail(id), null);
    if (_current(token) && request == _sampleRequest && sample != null) {
      _emit(state.copyWith(sampleEpisodeDetail: sample));
    }
  }

  /// A later request for the same season supersedes an older one. Foreground
  /// requests also belong to a selection, so a late result cannot change it.
  Future<SeasonEpisodes?> _fetchSeason(
    String id,
    int token, {
    int? selection,
    bool silent = false,
    int? refresh,
  }) async {
    final data = _data;
    if (data == null || !_current(token)) return null;
    final request = _seasonRequests[id] = ++_requestToken;
    bool current() =>
        _current(token) &&
        _seasonRequests[id] == request &&
        (selection == null || selection == _selectionToken) &&
        (refresh == null || refresh == _refreshToken);
    try {
      final result = await data.episodes(itemId, id);
      if (!current()) return null;
      final episodes = <EpisodeCard>[
        for (final ep in result.episodes)
          if ((_episodeWrites[ep.card.id]?.$1 ?? 0) > request)
            _episodeWrites[ep.card.id]!.$2
          else
            ep,
      ];
      var playedCount = result.playedCount;
      for (var i = 0; i < episodes.length; i++) {
        playedCount += (episodes[i].played == true ? 1 : 0) -
            (result.episodes[i].played == true ? 1 : 0);
      }
      final snapshot = SeasonEpisodes(
        season: result.season,
        episodes: List.unmodifiable(episodes),
        playedCount: playedCount.clamp(0, result.season.total),
      );
      _emit(
        state.copyWith(
          episodesBySeason: {...state.episodesBySeason, id: snapshot},
          seasonErrors: {...state.seasonErrors}..remove(id),
        ),
      );
      return snapshot;
    } catch (error) {
      if (current() && !silent) {
        _emit(
          state.copyWith(
            seasonErrors: {
              ...state.seasonErrors,
              id: error is EmbyViewFailure ? error.reason : '$error',
            },
          ),
        );
      }
      return null;
    }
  }

  Future<void> selectSeason(int index) async {
    if (_disposed || index < 0 || index >= state.seasons.length) return;
    if (index == state.seasonIndex && state.loadingEpisodes) return;
    final id = state.seasons[index].id;
    final cached = state.episodesBySeason.containsKey(id);
    final selection = ++_selectionToken;
    _emit(
      state.copyWith(
        seasonIndex: index,
        loadingEpisodes: !cached,
        seasonErrors: cached
            ? state.seasonErrors
            : ({...state.seasonErrors}..remove(id)),
      ),
    );
    if (!cached) {
      await _loadSelectedSeason(id, selection);
    } else {
      _queryAvailability();
    }
  }

  Future<void> retrySeason() async {
    final id = state.currentSeason?.id;
    if (_disposed || id == null) return;
    final selection = ++_selectionToken;
    _emit(
      state.copyWith(
        loadingEpisodes: true,
        seasonErrors: {...state.seasonErrors}..remove(id),
      ),
    );
    await _loadSelectedSeason(id, selection);
  }

  Future<void> _loadSelectedSeason(String id, int selection) async {
    final token = _loadToken;
    await _fetchSeason(id, token, selection: selection);
    if (!_current(token) || selection != _selectionToken) return;
    _emit(state.copyWith(loadingEpisodes: false));
    _queryAvailability();
    await _loadSample(token);
  }

  Future<void> _refreshPlayback(PlaybackEnded event) async {
    if (_disposed) return;
    final detail = state.detail;
    if (!event.touches(itemId) &&
        !event.targets.any(
          (target) =>
              target.itemId == detail?.playTarget?.itemId ||
              target.itemId == detail?.resume?.target.itemId ||
              (detail?.collectionItems.any(
                    (card) => card.id == target.itemId,
                  ) ??
                  false) ||
              (detail?.collection?.items.any(
                    (card) => card.id == target.itemId,
                  ) ??
                  false),
        )) {
      return;
    }
    await _refresh(event);
  }

  /// Brings a page up to date in place after another page covered it.
  Future<void> refresh() => _refresh(null);

  Future<void> _refresh(PlaybackEnded? ended) async {
    if (_disposed) return;
    final detail = state.detail;
    if (detail == null ||
        (detail.card.kind == MediaKind.series &&
            state.loadingEpisodes &&
            state.seasons.isEmpty)) {
      await load();
      return;
    }
    final data = _data;
    if (data == null) return;
    final token = _loadToken, refresh = ++_refreshToken;
    final favoriteRevision = _favoriteRevision,
        playedRevision = _playedRevision;
    final selection = state.selectedVersionId;
    final updated = await _safe<MediaDetail?>(() => data.detail(itemId), null);
    if (!_current(token) || refresh != _refreshToken) return;
    if (updated != null) {
      // The player may have changed the version while this page was covered.
      // Preserve a newer selection made while the refresh was in flight.
      final remembered = selection == state.selectedVersionId &&
              (ended?.targets.any((target) => target.itemId == itemId) ?? false)
          ? updated.versions.where((v) => v.id == updated.rememberedVersionId).firstOrNull
          : null;
      _emit(
        state.copyWith(
          detail: updated,
          selectedVersionId: remembered?.id ?? state.selectedVersionId,
          quality: remembered?.toQuality() ?? state.quality,
          favorite:
              !state.savingFavorite && favoriteRevision == _favoriteRevision
              ? updated.card.favorite == true
              : state.favorite,
          played: !state.savingPlayed && playedRevision == _playedRevision
              ? updated.card.played == true
              : state.played,
        ),
      );
    }
    if (detail.card.kind == MediaKind.series) {
      await _refreshSeries(token, refresh, invalidate: false);
    }
  }

  Future<void> _refreshSeries(
    int token,
    int refresh, {
    required bool invalidate,
  }) async {
    final data = _data;
    if (data == null) return;
    final (seasons, stills) = await (
      _safe(() => data.seasons(itemId), state.seasons),
      fetchSafeStills
          ? _safe(() => data.safeEpisodeStills(itemId), state.safeStills)
          : Future.value(state.safeStills),
    ).wait;
    if (!_current(token) || refresh != _refreshToken) return;
    final selected = state.currentSeason?.id;
    final index = seasons.indexWhere((s) => s.id == selected);
    final nextIndex = index >= 0 ? index : 0;
    final currentId = seasons.isEmpty ? null : seasons[nextIndex].id;
    final cached = invalidate
        ? <String, SeasonEpisodes>{}
        : {
            for (final s in seasons)
              if (state.episodesBySeason.containsKey(s.id))
                s.id: state.episodesBySeason[s.id]!,
          };
    final ids = {...cached.keys, ?currentId};
    // Invalidate old season requests before replacing lists. Preserve the
    // selection the user has made while the server was responding.
    _seasonRequests.clear();
    final selection = ++_selectionToken;
    _emit(
      state.copyWith(
        seasons: seasons,
        safeStills: stills,
        seasonIndex: nextIndex,
        episodesBySeason: cached,
        seasonErrors: invalidate ? {} : state.seasonErrors,
        loadingEpisodes: currentId != null && !cached.containsKey(currentId),
      ),
    );
    await Future.wait([
      for (final id in ids)
        _fetchSeason(
          id,
          token,
          refresh: refresh,
          silent: !invalidate && cached.containsKey(id),
        ),
    ]);
    if (!_current(token) ||
        refresh != _refreshToken ||
        selection != _selectionToken) {
      return;
    }
    _emit(state.copyWith(loadingEpisodes: false));
    _queryAvailability();
    await _loadSample(token);
  }

  /// Home and other pages refresh watch progress from this, as after playback.
  void _reportWatched(List<String> itemIds) =>
      _services.playbackEvents?.reportWatchedChanged(WatchedChanged(itemIds));

  Future<void> toggleFavorite() => _toggle(favorite: true);
  Future<void> togglePlayed() => _toggle(favorite: false);

  Future<void> _toggle({required bool favorite}) async {
    final data = _data, detail = state.detail;
    if (_disposed ||
        data == null ||
        detail == null ||
        (favorite ? state.savingFavorite : state.savingPlayed)) {
      return;
    }
    final token = _loadToken;
    final prev = favorite ? state.favorite : state.played;
    final next = !prev;
    if (favorite) {
      ++_favoriteRevision;
    } else {
      ++_playedRevision;
    }
    _actionTimer?.cancel();
    _emit(
      favorite
          ? state.copyWith(
              favorite: next,
              savingFavorite: true,
              actionError: null,
            )
          : state.copyWith(played: next, savingPlayed: true, actionError: null),
    );
    try {
      if (favorite) {
        await data.setFavorite(itemId, next);
      } else {
        await data.setPlayed(itemId, next);
      }
    } catch (error) {
      if (!_current(token)) return;
      if (favorite) {
        ++_favoriteRevision;
      } else {
        ++_playedRevision;
      }
      _emit(
        favorite
            ? state.copyWith(favorite: prev, savingFavorite: false)
            : state.copyWith(played: prev, savingPlayed: false),
      );
      final reason = error is EmbyViewFailure ? error.reason : '请稍后重试';
      _showActionError(
        '${favorite ? (next ? "收藏" : "取消收藏") : (next ? "标为已看" : "取消已看")}失败：$reason',
      );
      return;
    }
    if (!favorite) _reportWatched([itemId]);
    if (!_current(token)) return;
    if (favorite) {
      ++_favoriteRevision;
      _emit(state.copyWith(savingFavorite: false));
    } else {
      ++_playedRevision;
      _emit(state.copyWith(savingPlayed: false));
      if (detail.card.kind == MediaKind.series) {
        await _refreshSeries(token, ++_refreshToken, invalidate: true);
      }
    }
  }

  Future<void> toggleEpisodePlayed(EpisodeCard ep) async {
    final data = _data, id = ep.card.id, token = _loadToken;
    if (_disposed || data == null || state.episodeSavingIds.contains(id)) {
      return;
    }
    // Use the current cached card rather than a stale card held by a view.
    final original =
        state.episodesBySeason.values
            .expand((s) => s.episodes)
            .where((e) => e.card.id == id)
            .firstOrNull ??
        ep;
    final next = original.played != true;
    _emit(state.copyWith(episodeSavingIds: {...state.episodeSavingIds, id}));
    try {
      await data.setPlayed(id, next);
      _reportWatched([id]);
      if (!_current(token)) return;
      final updated = EpisodeCard(
        card: original.card,
        episodeNumber: original.episodeNumber,
        played: next,
        resumePosition: next ? null : original.resumePosition,
        still: original.still,
        bitrateBps: original.bitrateBps,
      );
      _episodeWrites[id] = (++_requestToken, updated);
      final cache = {...state.episodesBySeason};
      for (final entry in cache.entries.toList()) {
        if (!entry.value.episodes.any((e) => e.card.id == id)) continue;
        final episodes = List<EpisodeCard>.unmodifiable([
          for (final e in entry.value.episodes) e.card.id == id ? updated : e,
        ]);
        cache[entry.key] = SeasonEpisodes(
          season: entry.value.season,
          episodes: episodes,
          playedCount: (entry.value.playedCount +
            (next ? 1 : 0) -
            (entry.value.episodes.firstWhere((e) => e.card.id == id).played == true ? 1 : 0)
          ).clamp(0, entry.value.season.total),
        );
      }
      _emit(
        state.copyWith(
          episodesBySeason: cache,
          episodeSavingIds: {...state.episodeSavingIds}..remove(id),
        ),
      );
    } catch (error) {
      if (!_current(token)) return;
      _emit(
        state.copyWith(
          episodeSavingIds: {...state.episodeSavingIds}..remove(id),
        ),
      );
      _showActionError(error is EmbyViewFailure ? error.reason : '更新观看状态失败');
    }
  }

  void _showActionError(String message) {
    _actionTimer?.cancel();
    _emit(state.copyWith(actionError: message));
    _actionTimer = Timer(const Duration(seconds: 5), clearActionError);
  }

  void clearActionError() {
    _actionTimer?.cancel();
    if (!_disposed && state.actionError != null) {
      _emit(state.copyWith(actionError: null));
    }
  }

  MediaVersion? _resolveVersion(MediaDetail? detail) {
    if (detail == null || detail.versions.length <= 1) return null;
    return selectDefaultMediaVersion(
      detail.versions,
      ruleName: _services.preferences.current.defaultVersionRule.name,
      rememberedId: state.selectedVersionId ?? detail.rememberedVersionId,
      lastTaste: detail.lastVersionTaste,
    );
  }

  // The title itself has a version button. Episodes and related movies need
  // their own lookup, independent of the enclosing page's selection.
  bool needsVersionLookup(PlayTarget target) =>
      target.itemId != itemId && _data is MediaVersionSource;

  MediaVersion? get activeVersion => _resolveVersion(state.detail);

  /// The version whose labels the header shows. A single version is not
  /// selectable, but its file-level labels (e.g. "DTS 5.1") are richer than
  /// the item-level quality.
  MediaVersion? _qualityVersion(MediaDetail detail) =>
      _resolveVersion(detail) ??
      (detail.versions.length == 1 ? detail.versions.single : null);

  void _prepare(String? versionId) {
    final playback = _services.playback;
    if (playback != null) {
      unawaited(
        _safe(() => playback.prepare(itemId, mediaSourceId: versionId), null),
      );
    }
  }

  void selectVersion(MediaVersion version) {
    if (_disposed) return;
    _emit(
      state.copyWith(
        selectedVersionId: version.id,
        quality: version.toQuality(),
      ),
    );
    final data = _data;
    if (data != null) {
      unawaited(_safe(() => data.rememberMediaVersion(itemId, version), null));
    }
    _prepare(version.id);
  }

  void selectSubtitle(DetailSubtitleSelection selection, {String? episodeId}) {
    if (_disposed) return;
    _emit(
      episodeId == null
          ? state.copyWith(subtitleSelection: selection)
          : state.copyWith(
              subtitleSelectionByEpisode: {
                ...state.subtitleSelectionByEpisode,
                episodeId: selection,
              },
            ),
    );
  }

  DetailNextUp get _nextUp {
    final detail = state.detail;
    if (detail?.card.kind != MediaKind.series) {
      return DetailNextUp(seasonNumber: detail?.resume?.card.seasonNumber);
    }
    return selectDetailNextUp(
      seasons: state.episodesBySeason.values,
      currentSeasonId: state.currentSeason?.id,
      preferredEpisodeId:
          detail?.resume?.target.itemId ?? detail?.playTarget?.itemId,
      fallbackSeasonNumber: detail?.resume?.card.seasonNumber,
    );
  }

  EpisodeCard? get nextUpEpisode => _nextUp.episode;
  int? get nextUpSeasonNumber => _nextUp.seasonNumber;

  String get resumeLine => resumeCaption(state.detail?.resume);

  bool get hasResumeProgress =>
      playback_rules.hasResumeProgress(state.detail?.resume);

  ({bool allWatched, String? progressLabel}) seasonProgress(
    SeasonSummary season,
  ) => seasonWatchProgress(
    season,
    current: state.currentSeason?.id == season.id,
    loaded: state.episodesBySeason[season.id],
  );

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

  String? get nextUpCode {
    final season = nextUpSeasonNumber;
    final ep =
        state.detail?.resume?.target.episodeNumber ??
        state.detail?.playTarget?.episodeNumber ??
        nextUpEpisode?.episodeNumber;
    return season == null || ep == null
        ? null
        : 'S${season.toString().padLeft(2, '0')}E${ep.toString().padLeft(2, '0')}';
  }

  PlayTarget _episodeBase(EpisodeCard ep) => PlayTarget(
    itemId: ep.card.id,
    startAt: ep.resumePosition,
    seriesId: itemId,
    seasonId:
        ep.card.seasonId ??
        state.episodesBySeason.values
            .where((s) => s.episodes.any((e) => e.card.id == ep.card.id))
            .firstOrNull
            ?.season
            .id ??
        state.currentSeason?.id,
    episodeNumber: ep.episodeNumber,
  );

  PlayTarget primaryTarget() {
    final detail = state.detail, ep = nextUpEpisode;
    final base =
        detail?.resume?.target ??
        detail?.playTarget ??
        (ep != null ? _episodeBase(ep) : PlayTarget(itemId: itemId));
    final resume = detail?.resume;
    // Follow TV: fill a missing start point from a matching positive resume, regardless of version.
    final startAt =
        base.startAt ??
        (resume != null &&
                resume.target.itemId == base.itemId &&
                resume.position > Duration.zero
            ? resume.position
            : null);
    return _applySubtitle(base, versionId: activeVersion?.id, startAt: startAt);
  }

  PlayTarget episodeTarget(EpisodeCard ep) => _applySubtitle(_episodeBase(ep));

  /// Applies the page's active subtitle preference to a raw play target
  /// (such as collection members or similar recommendations).
  PlayTarget applySubtitlePreference(PlayTarget target) =>
      _applySubtitle(target);

  PlayTarget _applySubtitle(
    PlayTarget base, {
    String? versionId,
    Duration? startAt,
  }) {
    final selection =
        state.subtitleSelectionByEpisode[base.itemId] ??
        state.subtitleSelection;
    return PlayTarget(
      itemId: base.itemId,
      startAt: startAt ?? base.startAt,
      seriesId: base.seriesId,
      seasonId: base.seasonId,
      episodeNumber: base.episodeNumber,
      mediaSourceId: versionId ?? base.mediaSourceId,
      queueItemIds: base.queueItemIds,
      preferredSubtitleStreamIndex: selection.mode == DetailSubtitleMode.track
          ? selection.streamIndex
          : null,
      preferredSubtitleOff: selection.mode == DetailSubtitleMode.off,
      startAiSubtitle: base.startAiSubtitle,
      openSubtitleSearch: base.openSubtitleSearch,
    );
  }

  void _queryAvailability() {
    if (!fetchEpisodeAvailability) return;
    for (final ep in state.currentEpisodes?.episodes ?? const <EpisodeCard>[]) {
      unawaited(loadEpisodeAvailability(ep.card.id));
    }
  }

  Future<void> loadEpisodeAvailability(
    String episodeId, {
    bool force = false,
  }) async {
    final subs = _services.subtitles, token = _loadToken;
    if (_disposed ||
        !fetchEpisodeAvailability ||
        subs == null ||
        (!force &&
            (state.episodeAvailability.containsKey(episodeId) ||
                _availabilityRequests.containsKey(episodeId)))) {
      return;
    }
    final request = _availabilityRequests[episodeId] = ++_requestToken;
    final value = await _safe<SubtitleAvailability?>(
      () => subs.availability(episodeId),
      null,
    );
    if (!_current(token) || _availabilityRequests[episodeId] != request) return;
    _availabilityRequests.remove(episodeId);
    if (value != null) {
      _emit(
        state.copyWith(
          episodeAvailability: {...state.episodeAvailability, episodeId: value},
        ),
      );
    }
  }

  /// Data for the episode information popup; the view owns the popup itself.
  Future<void> loadEpisodeDetail(String episodeId) async {
    final data = _data, token = _loadToken;
    if (_disposed || data == null) return;
    final request = _episodeDetailRequests[episodeId] = ++_requestToken;
    final detail = await _safe<MediaDetail?>(
      () => data.detail(episodeId),
      null,
    );
    if (_current(token) &&
        _episodeDetailRequests[episodeId] == request &&
        detail != null) {
      _emit(
        state.copyWith(
          episodeDetails: {...state.episodeDetails, episodeId: detail},
        ),
      );
    }
  }

  static MediaQuality? _mergeQuality(
    MediaQuality? base,
    MediaQuality? fetched,
  ) => fetched == null
      ? base
      : base == null
      ? fetched
      : MediaQuality(
          resolution: fetched.resolution ?? base.resolution,
          videoRange: fetched.videoRange ?? base.videoRange,
          audioLabel: fetched.audioLabel ?? base.audioLabel,
          origin: fetched.origin ?? base.origin,
        );

  @override
  void dispose() {
    _disposed = true;
    _actionTimer?.cancel();
    unawaited(_events?.cancel());
    super.dispose();
  }
}
