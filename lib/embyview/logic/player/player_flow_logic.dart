import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';
import '../../data/emby_media_data.dart';
import 'player_flow_state.dart';

/// Shared Mac / TV / phone player flow (one instance per playback session).
///
/// - Read [state] for intro eligibility, credits prompt/run, current chapters,
///   queue neighbours, season/episode lists, cast/person details and errors.
/// - The page supplies opening/overlay blockers to state.showSkipIntro and
///   calls skipIntro on manual activation. TV can call dismissIntroPrompt
///   to hide the current intro without seeking; state.introPromptDismissed
///   is reset on item or playback generation change.
/// - The page owns the countdown timer/animation: display 5 seconds and allow
///   Mac's 500 ms zero grace; capture state.creditsRun and pass it to
///   creditsElapsed or dismissCreditsPrompt/playNext. An old run cannot act.
/// - Session handles native seek, segment parsing, credits detection and
///   queue switching. No media reopen for these operations. For an episode
///   outside the queue, state.replacementTarget is a one-shot navigation
///   request: the host consumes it and replaces the active player route.
/// - loadEpisodes/selectSeason, loadCast, loadPerson/closePerson are lazy
///   drawer requests. seekChapter uses the session, not another fetch;
///   playPersonWork requests host replacement by work ID only.
/// - resumeTarget/episodeTarget preserve the start point and target hints;
///   fromBeginning explicitly overrides progress. resolveVersion uses the
///   account's rule/memory; rememberVersion persists an explicit choice,
///   without reopening the current session.
/// - Playback-ended events only invalidate/reload relevant opened drawers;
///   the playback host owns emission. Dispose on session/account replacement.
final class PlayerFlowLogic extends ChangeNotifier {
  PlayerFlowLogic({
    EmbyViewServices? services,
    required PlaybackSession session,
    this.isAnimeProbe,
  }) : _services = services,
       _session = session,
       _state = PlayerFlowState(
         playback: session.snapshot,
         serverAddress: _serverAddressOf(services?.accounts.snapshot),
         connectionState: services?.accounts.snapshot.connection,
         isAnime: _isAnimeFromGenres(session.snapshot.item?.genres),
       ) {
    _subscription = session.changes.listen(_onSnapshot);
    _events = services?.playbackEvents?.ended.listen(_onEnded);
    _accounts = services?.accounts.changes.listen(_onAccount);
    _maybeAutoSkipIntro();
    _scheduleItemProbes();
  }

  static const creditsCountdown = Duration(seconds: 5);
  static const creditsZeroGrace = Duration(milliseconds: 500);

  final EmbyViewServices? _services;
  final PlaybackSession _session;
  final Future<bool> Function(String itemId, {String? seriesId})? isAnimeProbe;
  late final StreamSubscription<PlaybackSnapshot> _subscription;
  StreamSubscription<PlaybackEnded>? _events;
  StreamSubscription<AccountSnapshot>? _accounts;
  PlayerFlowState _state;
  PlayerFlowState get state => _state;
  EmbyViewData? get _data => _services?.data;
  bool get hasData => _data != null;
  bool _disposed = false;
  int _epoch = 0, _episodesToken = 0, _castToken = 0, _personToken = 0;
  bool _episodesOpened = false, _castOpened = false, _castLoadDetail = true, _detailAttempted = false, _peopleProbed = false, _probingPeople = false, _animeProbed = false;
  Future<void>? _probeFuture;
  Future<MediaDetail?>? _detailFuture;
  String? _seriesId;
  final _seasonCache = <String, List<EpisodeCard>>{};
  // Like intro dismissal, identify a segment by its start. Keep this across
  // source reopens of the same item so seeking back remains a user choice.
  final _handledIntroStarts = <Duration>{};
  bool _autoSkipScheduled = false;

  void _emit(PlayerFlowState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  bool _current(int epoch) =>
      !_disposed &&
      epoch == _epoch &&
      _session.snapshot.generation == state.playback.generation &&
      _session.snapshot.target.itemId == state.itemId;

  static String? _serverAddressOf(AccountSnapshot? account) =>
      account?.activeAddress?.url ?? account?.serverAddress;

  void _onAccount(AccountSnapshot account) {
    if (_disposed) return;
    final addr = _serverAddressOf(account);
    if (addr == state.serverAddress && account.connection == state.connectionState) {
      return;
    }
    _emit(state.copyWith(serverAddress: addr, connectionState: account.connection));
  }

  static bool _isAnimeFromGenres(Iterable<String>? genres) =>
      genres != null && EmbyMediaData.isAnimeGenres(genres);

  void _scheduleItemProbes() {
    final epoch = _epoch;
    if (state.itemId.isEmpty) return;
    scheduleMicrotask(() {
      if (!_current(epoch)) return;
      if (!_peopleProbed && !_castOpened) unawaited(probePeople());
      if (!_animeProbed && !state.isAnime) unawaited(_probeAnime());
    });
  }

  Future<void> _probeAnime() async {
    if (!_current(_epoch) || _animeProbed || state.isAnime) return;
    final itemId = state.itemId;
    if (itemId.isEmpty) return;
    final probe =
        isAnimeProbe ??
        (_data is EmbyMediaData ? (_data as EmbyMediaData).isAnimeItem : null);
    if (probe == null) return;
    _animeProbed = true;
    final epoch = _epoch;
    try {
      final result = await probe(itemId, seriesId: state.seriesId);
      if (_current(epoch) && result && !state.isAnime) {
        _emit(state.copyWith(isAnime: true));
      }
    } catch (_) {
      if (_current(epoch)) _animeProbed = false;
    }
  }

  void _onSnapshot(PlaybackSnapshot snapshot) {
    if (_disposed) return;
    final old = state;
    final changed =
        old.playback.generation != snapshot.generation ||
        old.itemId != snapshot.target.itemId;
    if (changed) {
      if (old.itemId != snapshot.target.itemId) _handledIntroStarts.clear();
      _epoch++;
      _episodesToken++;
      _castToken++;
      _personToken++;
      _episodesOpened = _castOpened = _detailAttempted = _peopleProbed = _probingPeople = _animeProbed = false;
      _probeFuture = null;
      _detailFuture = null;
      _seriesId = null;
      _seasonCache.clear();
      _emit(
        PlayerFlowState(
          playback: snapshot,
          creditsRun: old.creditsRun + 1,
          serverAddress: old.serverAddress,
          connectionState: old.connectionState,
          isAnime: _isAnimeFromGenres(snapshot.item?.genres),
        ),
      );
      _scheduleItemProbes();
    } else {
      final animeByGenre =
          old.isAnime || _isAnimeFromGenres(snapshot.item?.genres);
      final next = old.copyWith(playback: snapshot, isAnime: animeByGenre);
      final newRun =
          next.creditsActive != old.creditsActive ||
          snapshot.nextEpisode?.id != old.playback.nextEpisode?.id;
      _emit(
        next.copyWith(
          creditsRun: newRun ? old.creditsRun + 1 : old.creditsRun,
          creditsHandled: newRun ? false : old.creditsHandled,
        ),
      );
      if (!next.isAnime &&
          old.seriesId == null &&
          next.seriesId != null) {
        _animeProbed = false;
        unawaited(_probeAnime());
      }
    }
    _maybeAutoSkipIntro();
  }

  bool get _canAutoSkipIntro =>
      _current(_epoch) &&
      !state.actionBusy &&
      state.replacementTarget == null &&
      state.canSkipIntro &&
      _services?.preferences.current.autoSkipIntro == true &&
      !_handledIntroStarts.contains(state.playback.introRange!.start);

  void _maybeAutoSkipIntro() {
    if (_autoSkipScheduled || !_canAutoSkipIntro) return;
    _autoSkipScheduled = true;
    // Defer until listeners have received the snapshot and the host has
    // finished binding. Recheck eligibility before issuing a seek.
    scheduleMicrotask(() {
      _autoSkipScheduled = false;
      if (!_canAutoSkipIntro) return;
      final latest = _session.snapshot;
      if (!latest.canSkipIntro ||
          latest.introRange!.start != state.playback.introRange!.start ||
          (latest.creditsPrompt == CreditsPromptState.countingDown &&
              latest.nextEpisode != null)) {
        return;
      }
      unawaited(skipIntro());
    });
  }

  Future<bool> _action(
    Future<void> Function() run,
    String failure, {
    bool credits = false,
  }) async {
    if (!_current(_epoch) ||
        state.actionBusy ||
        state.replacementTarget != null) {
      return false;
    }
    final epoch = _epoch, creditRun = state.creditsRun;
    _emit(
      state.copyWith(
        actionBusy: true,
        actionError: null,
        creditsHandled: credits ? true : state.creditsHandled,
      ),
    );
    var succeeded = false;
    try {
      if (!_current(epoch)) return false;
      await run();
      succeeded = _current(epoch);
    } catch (error) {
      if (_current(epoch)) {
        _emit(
          state.copyWith(
            actionError: _message(error, failure),
            creditsHandled: credits && state.creditsRun == creditRun
                ? false
                : state.creditsHandled,
          ),
        );
      }
    } finally {
      if (_current(epoch)) {
        _emit(state.copyWith(actionBusy: false));
        _maybeAutoSkipIntro();
      }
    }
    return succeeded;
  }

  /// Hide this intro prompt without moving playback. Like TV, remember its
  /// start so leaving and re-entering the same range does not show it again.
  void dismissIntroPrompt() {
    if (!_current(_epoch) || !state.canSkipIntro) return;
    _emit(
      state.copyWith(dismissedIntroStart: state.playback.introRange!.start),
    );
  }

  Future<void> skipIntro() async {
    if (!state.canSkipIntro) return;
    final start = state.playback.introRange!.start;
    await _action(() {
      // Claim before seeking, including failed attempts: never retry
      // automatically, but the manual button may still be used.
      _handledIntroStarts.add(start);
      return _session.skipIntro();
    }, '跳过片头失败');
  }

  bool _canHandleCredits(int run) =>
      state.creditsActive && !state.creditsHandled && run == state.creditsRun;

  Future<void> creditsElapsed(int run, Duration elapsed) async {
    if (elapsed < creditsCountdown + creditsZeroGrace ||
        !_canHandleCredits(run)) {
      return;
    }
    await playNext(creditsRun: run);
  }

  Future<void> playNext({int? creditsRun}) async {
    // The session owns queue neighbours, including movies in a collection.
    if (state.playback.nextEpisode == null ||
        (creditsRun != null && !_canHandleCredits(creditsRun)) ||
        (state.creditsActive && state.creditsHandled)) {
      return;
    }
    await _action(
      () => _session.playNext(finishCurrent: true),
      '切集失败',
      credits: state.creditsActive,
    );
  }

  Future<void> dismissCreditsPrompt({required int creditsRun}) async {
    if (!_canHandleCredits(creditsRun)) return;
    await _action(_session.dismissCreditsPrompt, '取消下一集失败', credits: true);
  }

  Future<void> playPrevious() async {
    if (state.playback.previousEpisode == null) return;
    final session = _session;
    if (session is PlaybackQueueControl) {
      await _action((session as PlaybackQueueControl).playPrevious, '切集失败');
    }
  }

  Future<void> playEpisode(
    EpisodeCard episode, {
    bool fromBeginning = false,
  }) async {
    if (episode.card.id == state.itemId) {
      if (fromBeginning) {
        await _action(() => _session.seek(Duration.zero), '跳转失败');
      }
      return;
    }
    final epoch = _epoch;
    final target = episodeTarget(
      episode,
      seriesId: _seriesId ?? state.seriesId,
      seasonId: state.currentSeason?.id,
      fromBeginning: fromBeginning,
    );
    await _action(() async {
      final session = _session;
      // A queue switch cannot guarantee an explicit zero start. Use the host
      // replacement path for restart; normal selection follows Mac queue-first.
      if (!fromBeginning &&
          session is PlaybackQueueControl &&
          await (session as PlaybackQueueControl).playEpisode(
            episode.card.id,
          )) {
        return;
      }
      if (_current(epoch)) _emit(state.copyWith(replacementTarget: target));
    }, '切集失败');
  }

  PlayTarget? takeReplacementTarget() {
    if (!_current(_epoch)) return null;
    final target = state.replacementTarget;
    if (target != null) _emit(state.copyWith(replacementTarget: null));
    return target;
  }

  Future<bool> seekChapter(ChapterMark chapter) =>
      _action(() => _session.seek(chapter.start), '跳转失败');

  static PlayTarget resumeTarget(
    PlayTarget base, {
    ResumeCard? resume,
    bool fromBeginning = false,
    String? mediaSourceId,
  }) => PlayTarget(
    itemId: base.itemId,
    startAt: fromBeginning
        ? Duration.zero
        : base.startAt ??
              (resume != null &&
                      resume.target.itemId == base.itemId &&
                      resume.position > Duration.zero
                  ? resume.position
                  : null),
    seriesId: base.seriesId,
    seasonId: base.seasonId,
    episodeNumber: base.episodeNumber,
    mediaSourceId: mediaSourceId ?? base.mediaSourceId,
    queueItemIds: List.unmodifiable(base.queueItemIds),
    preferredSubtitleStreamIndex: base.preferredSubtitleStreamIndex,
    preferredSubtitleOff: base.preferredSubtitleOff,
    startAiSubtitle: base.startAiSubtitle,
    openSubtitleSearch: base.openSubtitleSearch,
  );

  static PlayTarget episodeTarget(
    EpisodeCard episode, {
    String? seriesId,
    String? seasonId,
    bool fromBeginning = false,
  }) => PlayTarget(
    itemId: episode.card.id,
    startAt: fromBeginning ? Duration.zero : episode.resumePosition,
    seriesId: episode.card.seriesId ?? seriesId,
    seasonId: episode.card.seasonId ?? seasonId,
    episodeNumber: episode.episodeNumber,
  );

  Future<void> loadEpisodes({bool refresh = false}) async {
    if (!_current(_epoch)) return;
    _episodesOpened = true;
    if (!refresh && (state.loadingEpisodes || state.seasons.isNotEmpty)) {
      if (!state.loadingEpisodes && state.episodesError != null) {
        await selectSeason(state.seasonIndex);
      }
      return;
    }
    final token = ++_episodesToken, epoch = _epoch;
    final data = _data;
    final oldSeasonId = state.currentSeason?.id;
    bool valid() => _current(epoch) && token == _episodesToken;
    _seasonCache.clear();
    _emit(state.copyWith(loadingEpisodes: true, episodesError: null));
    try {
      var seriesId = state.seriesId;
      var seasonId =
          state.playback.item?.seasonId ?? state.playback.target.seasonId;
      var seasonNumber = state.playback.item?.seasonNumber;
      if (data != null && (seriesId == null || seriesId.isEmpty)) {
        final detail = await data.detail(state.itemId);
        if (!valid()) return;
        seriesId = detail.card.seriesId;
        seasonId ??= detail.card.seasonId;
        seasonNumber ??= detail.card.seasonNumber;
      }
      if (data == null || seriesId == null || seriesId.isEmpty) {
        if (valid()) _episodeFallback();
        return;
      }
      _seriesId = seriesId;
      final seasons = await data.seasons(seriesId);
      if (!valid()) return;
      if (seasons.isEmpty) {
        _episodeFallback();
        return;
      }
      var index = seasons.indexWhere((s) => s.id == (oldSeasonId ?? seasonId));
      if (index < 0 && seasonNumber != null) {
        index = seasons.indexWhere((s) => s.number == seasonNumber);
      }
      if (index < 0) index = 0;
      _emit(state.copyWith(seasons: seasons, seasonIndex: index, episodes: []));
      await _loadSeason(index, initial: true);
    } catch (error) {
      if (valid()) _episodeFallback(error: _message(error, '加载剧集列表失败'));
    }
  }

  List<EpisodeCard> _queueEpisodes() {
    final seen = <String>{};
    final snap = state.playback;
    return <EpisodeCard>[
      for (final card in [snap.previousEpisode, snap.item, snap.nextEpisode])
        if (card != null && card.kind == MediaKind.episode && seen.add(card.id))
          EpisodeCard(
            card: card,
            episodeNumber: card.episodeNumber,
            still: card.art.landscape,
          ),
    ];
  }

  void _episodeFallback({String? error}) {
    _emit(
      state.copyWith(
        seasons: [],
        seasonIndex: 0,
        episodes: _queueEpisodes(),
        loadingEpisodes: false,
        episodesError: error,
      ),
    );
  }

  Future<void> selectSeason(int index) async {
    if (!_current(_epoch) || index < 0 || index >= state.seasons.length) return;
    await _loadSeason(index);
  }

  Future<void> _loadSeason(int index, {bool initial = false}) async {
    final token = ++_episodesToken, epoch = _epoch;
    final season = state.seasons[index];
    final seriesId = _seriesId;
    final cached = _seasonCache[season.id];
    _emit(
      state.copyWith(
        seasonIndex: index,
        episodes: cached ?? [],
        loadingEpisodes: cached == null,
        episodesError: null,
      ),
    );
    if (cached != null) return;
    try {
      if (!_current(epoch) || token != _episodesToken) return;
      final result = await _data!.episodes(seriesId!, season.id);
      if (!_current(epoch) || token != _episodesToken) return;
      _seasonCache[season.id] = List.unmodifiable(result.episodes);
      _emit(state.copyWith(episodes: result.episodes, loadingEpisodes: false));
    } catch (error) {
      if (_current(epoch) && token == _episodesToken) {
        _emit(
          state.copyWith(
            episodes: initial ? _queueEpisodes() : [],
            loadingEpisodes: false,
            episodesError: _message(error, '加载该季剧集失败'),
          ),
        );
      }
    }
  }

  /// Lightweight startup probe so the player bar can display the cast button
  /// immediately without eagerly loading full item details.
  Future<void> probePeople() {
    if (!_current(_epoch) || _peopleProbed || _castOpened) {
      return _probeFuture ?? Future<void>.value();
    }
    final data = _data;
    if (data == null || state.itemId.isEmpty) return Future<void>.value();
    _peopleProbed = true;
    _probingPeople = true;
    final token = ++_castToken, epoch = _epoch, itemId = state.itemId;
    bool valid() => _current(epoch) && token == _castToken;
    final future = () async {
      try {
        var people = await data.people(itemId);
        if (!valid()) return;
        if (people.isEmpty) {
          final series = state.seriesId;
          if (series != null && series.isNotEmpty && series != itemId) {
            people = await data.people(series);
          }
        }
        if (valid() && people.isNotEmpty) {
          _emit(state.copyWith(people: people));
        }
      } catch (_) {
        if (valid()) _peopleProbed = false;
      } finally {
        if (valid()) _probingPeople = false;
      }
    }();
    _probeFuture = future;
    return future;
  }

  /// Share one request between the version menu and cast panel.
  Future<void> loadDetail() async {
    if (!state.isOffline) await _loadDetail();
  }

  Future<MediaDetail?> _loadDetail({bool refresh = false}) async {
    final data = _data;
    final epoch = _epoch, itemId = state.itemId;
    if (!_current(epoch) || data == null || itemId.isEmpty) return null;
    if (!refresh && state.detail != null) return state.detail;
    if (!refresh && _detailFuture != null) return _detailFuture;
    _detailAttempted = true;
    Future<MediaDetail?> fetch() async {
      try {
        return await data.detail(itemId);
      } catch (_) {
        return null;
      }
    }
    final request = fetch();
    _detailFuture = request;
    try {
      final detail = await request;
      if (detail != null && _current(epoch) && identical(_detailFuture, request)) {
        _emit(state.copyWith(
          detail: detail,
          isAnime: state.isAnime || _isAnimeFromGenres(detail.card.genres),
        ));
      }
      return detail;
    } finally {
      if (identical(_detailFuture, request)) _detailFuture = null;
    }
  }

  Future<void> loadCast({bool refresh = false, bool loadDetail = true}) async {
    if (!_current(_epoch)) return;
    if (!refresh && _probingPeople && _probeFuture != null) {
      _emit(state.copyWith(loadingPeople: true, peopleError: null));
      await _probeFuture;
      if (!_current(_epoch)) return;
      if (state.people.isNotEmpty) {
        _emit(state.copyWith(loadingPeople: false));
      }
    } else if (!refresh && _probeFuture != null) {
      await _probeFuture;
      if (!_current(_epoch)) return;
    }
    if (!refresh && _castOpened && state.peopleError == null) {
      if (!loadDetail || _detailAttempted) return;
    }
    final skipPeopleFetch = !refresh && _peopleProbed && state.people.isNotEmpty;
    _castOpened = true;
    _castLoadDetail = loadDetail;
    if (loadDetail) _detailAttempted = true;
    final data = _data;
    if (data == null) return;
    final token = ++_castToken, epoch = _epoch, itemId = state.itemId;
    bool valid() => _current(epoch) && token == _castToken;
    if (!skipPeopleFetch) {
      _emit(state.copyWith(loadingPeople: true, peopleError: null));
    }
    // Mac loads detail independently: a detail failure must not hide cast.
    // TV cast drawer does not display detail, so it passes loadDetail: false
    // and only fetches detail if people is empty and seriesId is missing.
    final detailFuture = loadDetail ? _loadDetail(refresh: refresh) : null;
    if (!skipPeopleFetch) {
      try {
        var people = await data.people(itemId);
        if (!valid()) return;
        if (people.isEmpty) {
          var series = state.seriesId;
          if (series == null || series.isEmpty) {
            series = (detailFuture != null
                    ? await detailFuture
                    : await data.detail(itemId))
                ?.card
                .seriesId;
          }
          if (!valid()) return;
          if (series != null && series.isNotEmpty && series != itemId) {
            people = await data.people(series);
          }
        }
        if (valid()) _emit(state.copyWith(people: people, loadingPeople: false));
      } catch (error) {
        if (valid()) {
          _emit(
            state.copyWith(
              loadingPeople: false,
              peopleError: _message(error, '加载演职人员信息失败'),
            ),
          );
        }
      }
    }
    if (detailFuture != null) await detailFuture;
  }

  Future<({bool ok, bool value, String? error})> toggleFavorite() async {
    final data = _data;
    final itemId = state.itemId;
    if (!_current(_epoch) || data == null || itemId.isEmpty || state.favoriteBusy) {
      return (ok: false, value: state.isFavorite, error: null);
    }
    final epoch = _epoch;
    final prev = state.isFavorite;
    final next = !prev;
    _emit(state.copyWith(favoriteOverride: next, favoriteBusy: true));
    try {
      await data.setFavorite(itemId, next);
      if (!_current(epoch)) return (ok: false, value: prev, error: null);
      _emit(state.copyWith(favoriteBusy: false));
      return (ok: true, value: next, error: null);
    } catch (error) {
      if (!_current(epoch)) return (ok: false, value: prev, error: null);
      final msg = _message(error, '收藏状态更新失败，请重试');
      _emit(state.copyWith(favoriteOverride: prev, favoriteBusy: false));
      return (ok: false, value: prev, error: msg);
    }
  }

  Future<({bool ok, bool value, String? error})> togglePlayed() async {
    final data = _data;
    final itemId = state.itemId;
    if (!_current(_epoch) || data == null || itemId.isEmpty || state.playedBusy) {
      return (ok: false, value: state.isPlayed, error: null);
    }
    final epoch = _epoch;
    final prev = state.isPlayed;
    final next = !prev;
    _emit(state.copyWith(playedOverride: next, playedBusy: true));
    try {
      await data.setPlayed(itemId, next);
      if (!_current(epoch)) return (ok: false, value: prev, error: null);
      _emit(state.copyWith(playedBusy: false));
      return (ok: true, value: next, error: null);
    } catch (error) {
      if (!_current(epoch)) return (ok: false, value: prev, error: null);
      final msg = _message(error, '观看状态更新失败，请重试');
      _emit(state.copyWith(playedOverride: prev, playedBusy: false));
      return (ok: false, value: prev, error: msg);
    }
  }

  Future<void> loadPerson(PersonCredit person) async {
    if (!_current(_epoch)) return;
    final data = _data, token = ++_personToken, epoch = _epoch;
    _emit(
      state.copyWith(
        person: person,
        personDetail: null,
        loadingPerson: data != null,
        personError: null,
      ),
    );
    if (data == null) return;
    try {
      final detail = await data.person(
        person.id,
        name: person.name,
        roleHint: person.role,
        sourceItem: state.playback.item,
      );
      if (_current(epoch) && token == _personToken) {
        _emit(state.copyWith(personDetail: detail, loadingPerson: false));
      }
    } catch (error) {
      if (_current(epoch) && token == _personToken) {
        _emit(
          state.copyWith(
            loadingPerson: false,
            personError: _message(error, '加载参演作品失败'),
          ),
        );
      }
    }
  }

  void closePerson() {
    if (_disposed) return;
    _personToken++;
    _emit(
      state.copyWith(
        person: null,
        personDetail: null,
        loadingPerson: false,
        personError: null,
      ),
    );
  }

  /// Mac keeps playing while viewing a person. Selecting another work
  /// requests host replacement using only the work ID (or resolves TV's
  /// series playTarget / same-series queue switch when [resolveSeriesTarget] is true).
  Future<void> playPersonWork(
    MediaCard work, {
    bool resolveSeriesTarget = false,
  }) async {
    if (!_current(_epoch)) return;
    if (work.id == state.itemId) {
      _emit(state.copyWith(actionError: '当前正在播放《${work.title}》'));
      return;
    }
    final epoch = _epoch, visit = _personToken;
    await _action(() async {
      if (resolveSeriesTarget) {
        final curSeriesId = state.seriesId;
        if (work.kind == MediaKind.episode &&
            curSeriesId != null &&
            curSeriesId.isNotEmpty &&
            work.seriesId == curSeriesId &&
            _session is PlaybackQueueControl) {
          final ok = await (_session as PlaybackQueueControl).playEpisode(
            work.id,
          );
          if (!ok && _current(epoch) && visit == _personToken) {
            _emit(state.copyWith(actionError: '未能切换到该集'));
          }
          return;
        }
        PlayTarget? resolvedSeriesTarget;
        if (work.kind == MediaKind.series && _data != null) {
          try {
            final det = await _data!.detail(work.id);
            resolvedSeriesTarget = det.playTarget;
          } catch (_) {}
          if (!_current(epoch) || visit != _personToken) return;
        }
        final target = work.kind == MediaKind.series
            ? (resolvedSeriesTarget ??
                  PlayTarget(itemId: work.id, seriesId: work.id))
            : PlayTarget(
                itemId: work.id,
                seriesId: work.seriesId,
                seasonId: work.seasonId,
                episodeNumber: work.episodeNumber,
              );
        if (_current(epoch) && visit == _personToken) {
          _emit(state.copyWith(replacementTarget: target));
        }
        return;
      }
      if (_current(epoch) && visit == _personToken) {
        _emit(state.copyWith(replacementTarget: PlayTarget(itemId: work.id)));
      }
    }, '当前无法切换播放《${work.title}》');
  }

  MediaVersion? resolveVersion(MediaDetail detail) =>
      detail.versions.length <= 1
      ? null
      : selectDefaultMediaVersion(
          detail.versions,
          ruleName: (_services?.preferences.current ?? const LocalPreferences())
              .defaultVersionRule
              .name,
          rememberedId: detail.card.id == state.itemId
              ? state.rememberedVersionId ?? detail.rememberedVersionId
              : detail.rememberedVersionId,
          lastTaste: detail.lastVersionTaste,
        );

  /// Returns the ID of the version actually playing right now, falling back to
  /// target source ID and then default/remembered resolution.
  String? activeVersionId({MediaDetail? detail}) {
    final effectiveDetail = detail ?? state.detail;
    final versions = effectiveDetail?.versions ?? const <MediaVersion>[];
    String? match(String? id) {
      final trimmed = id?.trim();
      if (trimmed == null || trimmed.isEmpty) return null;
      if (versions.isEmpty || versions.any((v) => v.id == trimmed)) {
        return trimmed;
      }
      return null;
    }

    return match(state.playback.mediaSourceId) ??
        match(state.playback.target.mediaSourceId) ??
        (effectiveDetail != null ? resolveVersion(effectiveDetail)?.id : null) ??
        match(state.rememberedVersionId) ??
        match(effectiveDetail?.rememberedVersionId);
  }

  /// Switches to [version] while preserving current playback position, queue,
  /// item metadata, and persisting per-item version memory.
  Future<PlayTarget?> switchVersion(MediaVersion version) async {
    if (!_current(_epoch)) return null;
    if (state.isOffline || state.savingVersion) return null;
    if (version.id == activeVersionId()) return null;
    final epoch = _epoch;
    final snap = state.playback;
    final base = snap.target;
    final target = PlayTarget(
      itemId: base.itemId,
      startAt: snap.phase == PlaybackPhase.preparing || snap.phase == PlaybackPhase.opening
          ? (snap.position > Duration.zero ? snap.position : base.startAt)
          : snap.position,
      seriesId: base.seriesId ?? snap.item?.seriesId ?? state.detail?.card.seriesId,
      seasonId: base.seasonId ?? snap.item?.seasonId ?? state.detail?.card.seasonId,
      episodeNumber: base.episodeNumber ?? snap.item?.episodeNumber,
      mediaSourceId: version.id,
      queueItemIds: List.unmodifiable(base.queueItemIds),
      preferredSubtitleStreamIndex: base.preferredSubtitleStreamIndex,
      preferredSubtitleOff: base.preferredSubtitleOff,
      startAiSubtitle: base.startAiSubtitle,
      openSubtitleSearch: base.openSubtitleSearch,
    );
    await rememberVersion(version);
    if (!_current(epoch)) return null;
    _emit(state.copyWith(replacementTarget: target));
    return target;
  }

  Future<void> rememberVersion(MediaVersion version) async {
    if (!_current(_epoch) || state.savingVersion || _data == null) return;
    final epoch = _epoch, itemId = state.itemId;
    _emit(state.copyWith(savingVersion: true, actionError: null));
    try {
      if (!_current(epoch)) return;
      await _data!.rememberMediaVersion(itemId, version);
      if (_current(epoch)) {
        _emit(state.copyWith(rememberedVersionId: version.id));
      }
    } catch (error) {
      if (_current(epoch)) {
        _emit(state.copyWith(actionError: _message(error, '保存版本失败')));
      }
    } finally {
      if (_current(epoch)) _emit(state.copyWith(savingVersion: false));
    }
  }

  void _onEnded(PlaybackEnded event) {
    if (!_current(_epoch)) return;
    if (!event.touches(state.itemId) &&
        !event.touches(_seriesId ?? state.seriesId ?? state.itemId)) {
      return;
    }
    if (_episodesOpened) unawaited(loadEpisodes(refresh: true));
    if (_castOpened) {
      unawaited(loadCast(refresh: true, loadDetail: _castLoadDetail));
    }
  }

  static String _message(Object error, String fallback) =>
      error is EmbyViewFailure ? error.reason : fallback;

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription.cancel());
    unawaited(_events?.cancel());
    unawaited(_accounts?.cancel());
    super.dispose();
  }
}

/// Concise source label for in-player version menus: `'115'` or `'本地'`.
String playerVersionOriginLabel(MediaVersion version) =>
    version.origin == MediaOrigin.direct115 ? '115' : '本地';

/// Human-readable file size for in-player version menus, or empty when absent.
String playerVersionSizeLabel(MediaVersion version) {
  final bytes = version.sizeBytes;
  if (bytes == null || bytes <= 0) return '';
  const gb = 1024.0 * 1024.0 * 1024.0;
  if (bytes >= gb) return version.formattedSizeGb;
  const mb = 1024.0 * 1024.0;
  if (bytes >= mb) return '${(bytes / mb).round()} MB';
  return '${(bytes / 1024.0).round()} KB';
}

String _normalizePlayerVersionCodec(String? raw) {
  final codec = raw?.trim().toUpperCase() ?? '';
  if (codec.isEmpty) return '';
  return switch (codec) {
    'H265' || 'HEVC' => 'HEVC',
    'H264' || 'AVC' => 'H.264',
    _ => codec,
  };
}

/// Joins quality (resolution, range, codec), audio, and optional size into a
/// single subtitle line for both Mac and Phone player version menus.
String playerVersionSubtitle(MediaVersion version) {
  final parts = <String>[];
  final seen = <String>{};
  void addPart(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return;
    if (seen.add(trimmed.toLowerCase())) parts.add(trimmed);
  }

  addPart(version.resolution);
  addPart(version.videoRange);
  addPart(_normalizePlayerVersionCodec(version.videoCodec));
  addPart(version.audioLabel);
  addPart(playerVersionSizeLabel(version));
  return parts.join(' · ');
}
