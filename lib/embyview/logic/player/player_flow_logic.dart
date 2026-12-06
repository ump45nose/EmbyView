import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../../contracts/services.dart';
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
    required EmbyViewServices services,
    required PlaybackSession session,
  }) : _services = services,
       _session = session,
       _state = PlayerFlowState(playback: session.snapshot) {
    _subscription = session.changes.listen(_onSnapshot);
    _events = services.playbackEvents?.ended.listen(_onEnded);
  }

  static const creditsCountdown = Duration(seconds: 5);
  static const creditsZeroGrace = Duration(milliseconds: 500);

  final EmbyViewServices _services;
  final PlaybackSession _session;
  late final StreamSubscription<PlaybackSnapshot> _subscription;
  StreamSubscription<PlaybackEnded>? _events;
  PlayerFlowState _state;
  PlayerFlowState get state => _state;
  EmbyViewData? get _data => _services.data;
  bool _disposed = false;
  int _epoch = 0, _episodesToken = 0, _castToken = 0, _personToken = 0;
  bool _episodesOpened = false, _castOpened = false;
  String? _seriesId;
  final _seasonCache = <String, List<EpisodeCard>>{};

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

  void _onSnapshot(PlaybackSnapshot snapshot) {
    if (_disposed) return;
    final old = state;
    final changed =
        old.playback.generation != snapshot.generation ||
        old.itemId != snapshot.target.itemId;
    if (changed) {
      _epoch++;
      _episodesToken++;
      _castToken++;
      _personToken++;
      _episodesOpened = _castOpened = false;
      _seriesId = null;
      _seasonCache.clear();
      _emit(
        PlayerFlowState(playback: snapshot, creditsRun: old.creditsRun + 1),
      );
    } else {
      final next = old.copyWith(playback: snapshot);
      final newRun =
          next.creditsActive != old.creditsActive ||
          snapshot.nextEpisode?.id != old.playback.nextEpisode?.id;
      _emit(
        next.copyWith(
          creditsRun: newRun ? old.creditsRun + 1 : old.creditsRun,
          creditsHandled: newRun ? false : old.creditsHandled,
        ),
      );
    }
  }

  Future<void> _action(
    Future<void> Function() run,
    String failure, {
    bool credits = false,
  }) async {
    if (!_current(_epoch) ||
        state.actionBusy ||
        state.replacementTarget != null) {
      return;
    }
    final epoch = _epoch, creditRun = state.creditsRun;
    _emit(
      state.copyWith(
        actionBusy: true,
        actionError: null,
        creditsHandled: credits ? true : state.creditsHandled,
      ),
    );
    try {
      if (!_current(epoch)) return;
      await run();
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
      if (_current(epoch)) _emit(state.copyWith(actionBusy: false));
    }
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
    await _action(_session.skipIntro, '跳过片头失败');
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

  Future<void> seekChapter(ChapterMark chapter) =>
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

  Future<void> loadCast({bool refresh = false}) async {
    if (!_current(_epoch)) return;
    if (!refresh && _castOpened && state.peopleError == null) return;
    _castOpened = true;
    final data = _data;
    if (data == null) return;
    final token = ++_castToken, epoch = _epoch, itemId = state.itemId;
    bool valid() => _current(epoch) && token == _castToken;
    _emit(state.copyWith(loadingPeople: true, peopleError: null));
    // Mac loads detail independently: a detail failure must not hide cast.
    final detailFuture = () async {
      try {
        final detail = await data.detail(itemId);
        if (valid()) _emit(state.copyWith(detail: detail));
        return detail;
      } catch (_) {
        return null;
      }
    }();
    try {
      var people = await data.people(itemId);
      if (!valid()) return;
      if (people.isEmpty) {
        var series = state.seriesId;
        if (series == null || series.isEmpty) {
          series = (await detailFuture)?.card.seriesId;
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
    await detailFuture;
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
  /// requests host replacement using only the work ID.
  Future<void> playPersonWork(MediaCard work) async {
    if (!_current(_epoch)) return;
    if (work.id == state.itemId) {
      _emit(state.copyWith(actionError: '当前正在播放《${work.title}》'));
      return;
    }
    final epoch = _epoch, visit = _personToken;
    await _action(() async {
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
          ruleName: _services.preferences.current.defaultVersionRule.name,
          rememberedId: detail.card.id == state.itemId
              ? state.rememberedVersionId ?? detail.rememberedVersionId
              : detail.rememberedVersionId,
          lastTaste: detail.lastVersionTaste,
        );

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
    if (_castOpened) unawaited(loadCast(refresh: true));
  }

  static String _message(Object error, String fallback) =>
      error is EmbyViewFailure ? error.reason : fallback;

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription.cancel());
    unawaited(_events?.cancel());
    super.dispose();
  }
}
