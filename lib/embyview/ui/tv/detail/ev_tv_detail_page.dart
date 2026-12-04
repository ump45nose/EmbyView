import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/detail/ev_tv_detail_modals.dart';
import 'package:moonfin/embyview/ui/tv/detail/ev_tv_detail_sections.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

enum _DetailBand { back, collLink, overviewMore, actions, seasons, episodes, collection, similar, cast, facts }

enum _DetailModal { overview, version, subtitle, aiQuote, aiQueue, aiUnsupported, epInfo, epSubtitle }

/// Full-screen TV movie & series detail page aligned with tv4 (`b06`/`b07`).
class EvTvDetailPage extends StatefulWidget {
  const EvTvDetailPage({super.key, required this.itemId, this.themeDelay = const Duration(milliseconds: 1500)});

  final String itemId;
  final Duration themeDelay;

  @override
  State<EvTvDetailPage> createState() => _EvTvDetailPageState();
}

class _EvTvDetailPageState extends State<EvTvDetailPage> {
  final _scroll = ScrollController();
  final _backNode = FocusNode(debugLabel: 'ev_tv_detail_back');
  final _collLinkNode = FocusNode(debugLabel: 'ev_tv_detail_coll_link');
  final _overviewMoreNode = FocusNode(debugLabel: 'ev_tv_detail_ov_more');
  final _playBtnNode = FocusNode(debugLabel: 'ev_tv_detail_play');
  final _versionBtnNode = FocusNode(debugLabel: 'ev_tv_detail_ver');
  final _subBtnNode = FocusNode(debugLabel: 'ev_tv_detail_sub');
  final _favBtnNode = FocusNode(debugLabel: 'ev_tv_detail_fav');
  final _playedBtnNode = FocusNode(debugLabel: 'ev_tv_detail_played');
  final _aiSeasonBtnNode = FocusNode(debugLabel: 'ev_tv_detail_ai_season');
  final _epRetryNode = FocusNode(debugLabel: 'ev_tv_detail_ep_retry');
  final _collAllBtnNode = FocusNode(debugLabel: 'ev_tv_detail_coll_all');
  final _tracksToggleNode = FocusNode(debugLabel: 'ev_tv_detail_tracks');

  final List<FocusNode> _seasonNodes = [];
  final Map<String, FocusNode> _epInfoNodes = {};
  final Map<String, EvTvFadeEdgeListController> _epRailCtrls = {};
  final _collRailCtrl = EvTvFadeEdgeListController();
  final _simRailCtrl = EvTvFadeEdgeListController();
  final _castRailCtrl = EvTvFadeEdgeListController();
  final _bandKeys = {for (final b in _DetailBand.values) b: GlobalKey(debugLabel: 'ev_tv_detail_band_${b.name}')};

  EvTvScope? _scope;
  EmbyViewData? _attachedData;
  EmbyViewSubtitles? _attachedSubtitles;
  String? _attachedSessionId, _selectedVersionId;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<List<SeasonJob>>? _jobsSub;
  LocalPreferences _prefs = const LocalPreferences();

  int _loadToken = 0, _seasonIdx = 0, _lastActionIdx = 0, _backdropIdx = 0;
  int _trailerCountdown = 12;
  bool _loading = true, _loadingEps = false, _didInitialFocus = false;
  bool _wasCurrentRoute = true, _tracksExpanded = false, _trailerLive = false;
  bool _favorite = false, _played = false;
  bool _savingFavorite = false, _savingPlayed = false, _themePlaying = false;
  bool _quotingSeason = false, _submittingSeasonAi = false;
  bool _overviewOverflows = false;

  Object? _error;
  MediaDetail? _detail, _sampleEpDetail;
  MediaQuality? _quality;
  SubtitleAvailability? _subtitleAvail;
  ThemeMedia _themeMedia = const ThemeMedia();
  List<PersonCredit> _people = const [];
  List<MediaCard> _similar = const [];
  List<SeasonSummary> _seasons = const [];
  List<SeasonJob> _seasonJobs = const [];
  final Map<String, SeasonEpisodes> _epCache = {};
  final Map<String, String> _epErrors = {};
  final Map<String, bool> _epWatchedOverrides = {};
  final Map<String, TvDetailSubtitleSelection> _epSubSelections = {};

  TvDetailSubtitleSelection _subtitleSelection = const TvDetailSubtitleSelection.auto();
  _DetailModal? _openModal;
  Object? _modalToken;
  SeasonQuote? _activeQuote;
  String? _quoteSubmitError, _seasonAiError;
  EpisodeCard? _modalEpisode;
  FocusNode? _modalEpOpener;
  Timer? _themeTimer, _backdropTimer, _trailerTimer;

  bool get _isCurrentRoute {
    final cur = _scope?.nav.current;
    return cur == null || (cur is EvTvDetailRoute && cur.itemId == widget.itemId);
  }

  bool get _canPop => _scope?.nav.canPop == true;
  bool get _isSeries => _detail?.card.kind == MediaKind.series;
  bool get _isMovie => !_isSeries && _detail?.card.kind != MediaKind.collection;
  bool get _hasMultiVersion => (_detail?.versions.length ?? 0) > 1;
  SeasonSummary? get _curSeason => _seasons.isNotEmpty ? _seasons[_seasonIdx.clamp(0, _seasons.length - 1)] : null;
  SeasonEpisodes? get _curEps => _curSeason == null ? null : _epCache[_curSeason!.id];

  EvTvFadeEdgeListController _epCtrlFor(String seasonId) =>
      _epRailCtrls.putIfAbsent(seasonId, EvTvFadeEdgeListController.new);

  FocusNode _epInfoNode(String epId) =>
      _epInfoNodes.putIfAbsent(epId, () => FocusNode(debugLabel: 'ev_tv_ep_info_$epId'));

  int? _seasonNumberForId(String? seasonId) {
    if (seasonId == null || seasonId.isEmpty) return null;
    for (final s in _seasons) {
      if (s.id == seasonId) return s.number;
    }
    return null;
  }

  static bool _isThemeEnabledFor(LocalPreferences p) => p.themeMusic && p.browseBgmMode != BrowseBgmMode.off;
  bool get _isThemeEnabled => _isThemeEnabledFor(_prefs);
  bool get _isIdle => _scope?.services.idle?.snapshot.isIdle == true;

  MediaVersion? get _activeVersion {
    final d = _detail;
    if (d == null || d.versions.isEmpty) return null;
    if (_selectedVersionId != null) {
      for (final v in d.versions) {
        if (v.id == _selectedVersionId) return v;
      }
    }
    return selectDefaultMediaVersion(
      d.versions,
      ruleName: _prefs.defaultVersionRule.name,
      rememberedId: d.rememberedVersionId,
      lastTaste: d.lastVersionTaste,
    );
  }

  SeasonJob? get _activeSeasonJob {
    final s = _curSeason;
    if (s == null) return null;
    for (final j in _seasonJobs) {
      if (j.seriesId == widget.itemId && j.seasonId == s.id) {
        final hasActive = j.episodes.any(
          (e) =>
              e.state == EpisodeJobState.queued ||
              e.state == EpisodeJobState.reading ||
              e.state == EpisodeJobState.transcribing ||
              e.state == EpisodeJobState.translating,
        );
        if (hasActive || j.episodes.isEmpty) return j;
      }
    }
    return null;
  }

  List<MediaStreamDetail> get _effectiveStreams {
    final av = _activeVersion;
    if (av != null && av.streams.isNotEmpty) return av.streams;
    if (_detail != null && _detail!.streams.isNotEmpty) return _detail!.streams;
    return _sampleEpDetail?.streams ?? const [];
  }

  List<String> get _effectiveEmbeddedSubLangs {
    final av = _activeVersion;
    if (av != null && av.embeddedSubtitleLanguages.isNotEmpty) {
      return av.embeddedSubtitleLanguages;
    }
    if (_detail != null && _detail!.embeddedSubtitleLanguages.isNotEmpty) {
      return _detail!.embeddedSubtitleLanguages;
    }
    return _sampleEpDetail?.embeddedSubtitleLanguages ?? const [];
  }

  List<FocusNode> _actionNodes() => [
    _playBtnNode,
    if (_hasMultiVersion) _versionBtnNode,
    _subBtnNode,
    _favBtnNode,
    _playedBtnNode,
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    final changed =
        _scope == null ||
        !identical(_attachedData, scope.services.data) ||
        !identical(_attachedSubtitles, scope.services.subtitles) ||
        _attachedSessionId != scope.services.sessionId;
    if (!identical(_scope?.nav, scope.nav)) {
      _scope?.nav.removeListener(_onNavChanged);
      scope.nav.addListener(_onNavChanged);
    }
    _scope = scope;
    if (!changed) return;
    _attachedData = scope.services.data;
    _attachedSubtitles = scope.services.subtitles;
    _attachedSessionId = scope.services.sessionId;
    unawaited(_prefsSub?.cancel());
    _prefs = scope.services.preferences.current;
    _prefsSub = scope.services.preferences.changes.listen((next) {
      if (!mounted) return;
      final wasOn = _isThemeEnabled, nowOn = _isThemeEnabledFor(next);
      setState(() => _prefs = next);
      if (wasOn && !nowOn) {
        _stopTheme(force: true);
      } else if (!wasOn && nowOn) {
        _scheduleTheme();
      }
    });
    unawaited(_jobsSub?.cancel());
    final subs = scope.services.subtitles;
    if (subs != null) {
      _jobsSub = subs.jobs.listen((jobs) {
        if (mounted) setState(() => _seasonJobs = jobs);
      });
    }
    unawaited(_loadAll());
  }

  @override
  void didUpdateWidget(EvTvDetailPage old) {
    super.didUpdateWidget(old);
    if (old.itemId == widget.itemId) return;
    _stopTheme();
    _stopBgTimers();
    _didInitialFocus = false;
    unawaited(_loadAll());
  }

  void _onNavChanged() {
    final currentNow = _isCurrentRoute;
    if (_wasCurrentRoute && !currentNow) {
      _stopTheme(force: true);
      _stopBgTimers();
    }
    _wasCurrentRoute = currentNow;
  }

  Future<T> _safe<T>(Future<T> Function() fn, T fallback) async {
    try {
      return await fn();
    } catch (_) {
      return fallback;
    }
  }

  void _syncSeasonNodes(int n) {
    while (_seasonNodes.length < n) {
      _seasonNodes.add(FocusNode(debugLabel: 'ev_tv_season_${_seasonNodes.length}'));
    }
    while (_seasonNodes.length > n) {
      _seasonNodes.removeLast().dispose();
    }
  }

  Future<void> _loadAll() async {
    final data = _scope?.services.data;
    final subs = _scope?.services.subtitles;
    final id = widget.itemId;
    final token = ++_loadToken;
    _stopTheme();
    _stopBgTimers();
    if (data == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _detail = null;
        _sampleEpDetail = null;
        _quality = null;
        _subtitleAvail = null;
        _themeMedia = const ThemeMedia();
        _people = const [];
        _similar = const [];
        _seasons = const [];
        _epCache.clear();
        _epErrors.clear();
        _epWatchedOverrides.clear();
        _epSubSelections.clear();
        _seasonIdx = 0;
        _backdropIdx = 0;
        _trailerCountdown = 12;
        _trailerLive = false;
        _tracksExpanded = false;
        _selectedVersionId = null;
        _seasonAiError = null;
        _subtitleSelection = const TvDetailSubtitleSelection.auto();
      });
    }

    final detailF = data.detail(id);
    final peopleF = _safe(() => data.people(id), const <PersonCredit>[]);
    final simF = _safe(() => data.similar(id, limit: 16), const <MediaCard>[]);
    final themeF = _safe(() => data.themeMedia(id), const ThemeMedia());
    final qualF = _safe<MediaQuality?>(() => data.quality(id), null);
    final availF = subs != null
        ? _safe<SubtitleAvailability?>(() => subs.availability(id), null)
        : Future<SubtitleAvailability?>.value(null);

    late final MediaDetail detail;
    try {
      detail = await detailF;
    } catch (e) {
      if (mounted && token == _loadToken) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
      return;
    }
    if (!mounted || token != _loadToken) return;

    final isSeries = detail.card.kind == MediaKind.series;
    setState(() {
      _detail = detail;
      _favorite = detail.card.favorite == true;
      _played = detail.card.played == true;
      _quality = detail.card.quality;
      _loading = false;
      _loadingEps = isSeries;
    });
    if (!_didInitialFocus) {
      _didInitialFocus = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isCurrentRoute && evTvFocusUsable(_playBtnNode)) {
          _playBtnNode.requestFocus();
        }
      });
    }

    final (people, sim, tm, qual, avail) = await (peopleF, simF, themeF, qualF, availF).wait;
    if (!mounted || token != _loadToken) return;
    setState(() {
      _people = people;
      _similar = sim;
      _themeMedia = tm;
      if (qual != null) _quality = qual;
      _subtitleAvail = avail;
    });
    _scheduleTheme();
    _startBgTimers();
    if (isSeries) await _loadSeries(data, id, token);
  }

  Future<void> _loadSeries(EmbyViewData data, String seriesId, int token) async {
    final seasons = await _safe(() => data.seasons(seriesId), const <SeasonSummary>[]);
    if (!mounted || token != _loadToken) return;
    _syncSeasonNodes(seasons.length);
    setState(() => _seasons = seasons);
    if (seasons.isEmpty) {
      setState(() => _loadingEps = false);
      return;
    }

    final targetSeasonId = _detail?.resume?.target.seasonId ?? _detail?.playTarget?.seasonId;
    var chosen = targetSeasonId != null ? seasons.indexWhere((s) => s.id == targetSeasonId) : -1;
    if (chosen >= 0) {
      await _fetchSeason(data, seriesId, seasons[chosen].id, token);
      if (!mounted || token != _loadToken) return;
      for (var i = 0; i < chosen; i++) {
        unawaited(_fetchSeason(data, seriesId, seasons[i].id, token, silent: true));
      }
    } else {
      chosen = 0;
      for (var i = 0; i < seasons.length; i++) {
        final se = await _fetchSeason(data, seriesId, seasons[i].id, token);
        if (!mounted || token != _loadToken) return;
        if (se != null && se.episodes.any((e) => e.played != true)) {
          chosen = i;
          break;
        }
      }
    }
    if (!mounted || token != _loadToken) return;
    setState(() {
      _seasonIdx = chosen;
      _loadingEps = false;
    });
    final sampleEpId = _resolveNextUpEpisode()?.card.id ?? _epCache[seasons[chosen].id]?.episodes.firstOrNull?.card.id;
    if (sampleEpId != null && sampleEpId.isNotEmpty && (_detail?.streams.isEmpty ?? true)) {
      final epDetail = await _safe<MediaDetail?>(() => data.detail(sampleEpId), null);
      if (mounted && token == _loadToken && epDetail != null) {
        setState(() => _sampleEpDetail = epDetail);
      }
    }
  }

  Future<SeasonEpisodes?> _fetchSeason(
    EmbyViewData data,
    String seriesId,
    String seasonId,
    int token, {
    bool silent = false,
  }) async {
    try {
      final se = await data.episodes(seriesId, seasonId);
      if (!mounted || token != _loadToken) return null;
      _epCache[seasonId] = se;
      _epErrors.remove(seasonId);
      if (silent && mounted) setState(() {});
      return se;
    } catch (e) {
      if (mounted && token == _loadToken && !silent) {
        _epErrors[seasonId] = e is EmbyViewFailure ? e.reason : '$e';
      }
      return null;
    }
  }

  Future<void> _selectSeason(int index) async {
    if (index < 0 || index >= _seasons.length) return;
    final s = _seasons[index];
    if (index == _seasonIdx && _epCache.containsKey(s.id)) return;
    setState(() {
      _seasonIdx = index;
      _seasonAiError = null;
    });
    if (_epCache.containsKey(s.id)) return;
    final data = _scope?.services.data;
    if (data == null) return;
    final token = _loadToken;
    setState(() {
      _loadingEps = true;
      _epErrors.remove(s.id);
    });
    await _fetchSeason(data, widget.itemId, s.id, token);
    if (mounted && token == _loadToken) {
      setState(() => _loadingEps = false);
    }
  }

  Future<void> _refreshAfterPlayback() async {
    final data = _scope?.services.data;
    final token = _loadToken;
    if (data == null) return;
    final updated = await _safe<MediaDetail?>(() => data.detail(widget.itemId), null);
    if (!mounted || token != _loadToken) return;
    if (updated != null) {
      setState(() {
        _detail = updated;
        if (!_savingPlayed) _played = updated.card.played == true;
        if (!_savingFavorite) _favorite = updated.card.favorite == true;
      });
    }
    if (!_isSeries) return;
    final seasons = await _safe(() => data.seasons(widget.itemId), _seasons);
    if (!mounted || token != _loadToken) return;
    _syncSeasonNodes(seasons.length);
    final cachedIds = {..._epCache.keys, if (_curSeason != null) _curSeason!.id};
    final refreshed = await Future.wait([
      for (final s in seasons.where((s) => cachedIds.contains(s.id)))
        _safe<SeasonEpisodes?>(() => data.episodes(widget.itemId, s.id), null),
    ]);
    if (!mounted || token != _loadToken) return;
    setState(() {
      _seasons = seasons;
      for (final se in refreshed.whereType<SeasonEpisodes>()) {
        _epCache[se.season.id] = se;
        _epErrors.remove(se.season.id);
      }
    });
  }

  void _startBgTimers() {
    _stopBgTimers();
    final backdrops = _detail?.card.art.backdrops ?? const <ArtworkRef>[];
    if (backdrops.length > 1) {
      _backdropTimer = Timer.periodic(const Duration(seconds: 8), (_) {
        if (!mounted || _trailerLive || _openModal != null) return;
        setState(() => _backdropIdx = (_backdropIdx + 1) % backdrops.length);
      });
    }
    if (_hasTrailerOrClips) {
      _trailerTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _trailerLive || _openModal != null) return;
        if (_scroll.hasClients && _scroll.offset > 120) return;
        if (_trailerCountdown > 1) {
          setState(() => _trailerCountdown--);
        } else {
          setState(() {
            _trailerCountdown = 0;
            _trailerLive = true;
          });
        }
      });
    }
  }

  void _stopBgTimers() {
    _backdropTimer?.cancel();
    _backdropTimer = null;
    _trailerTimer?.cancel();
    _trailerTimer = null;
  }

  bool get _hasTrailer => _themeMedia.trailer != null || _themeMedia.backgroundVideo != null;

  bool get _hasTrailerOrClips {
    if (_hasTrailer) return true;
    if (!_isSeries) return false;
    final stillsCount = _epCache.values
        .expand((s) => s.episodes)
        .where((e) => e.still.layers.isNotEmpty && e.played == true)
        .length;
    return stillsCount >= 3;
  }

  void _scheduleTheme() {
    _themeTimer?.cancel();
    if (!_isThemeEnabled || _themeMedia.songs.isEmpty || !_isCurrentRoute || _isIdle) {
      return;
    }
    _themeTimer = Timer(widget.themeDelay, () {
      if (!mounted || !_isCurrentRoute || !_isThemeEnabled || _themeMedia.songs.isEmpty || _isIdle) {
        return;
      }
      _themePlaying = true;
      unawaited(_scope?.services.immersion?.playTheme(_themeMedia.songs.first));
    });
  }

  void _stopTheme({bool force = false}) {
    _themeTimer?.cancel();
    _themeTimer = null;
    if (force || _themePlaying) {
      _themePlaying = false;
      unawaited(_scope?.services.immersion?.stop());
    }
  }

  EpisodeCard? _resolveNextUpEpisode() {
    final d = _detail;
    if (d == null || !_isSeries) return null;
    final targetId = d.resume?.target.itemId ?? d.playTarget?.itemId;
    if (targetId != null && targetId.isNotEmpty) {
      for (final se in _epCache.values) {
        for (final ep in se.episodes) {
          if (ep.card.id == targetId) return ep;
        }
      }
    }
    final eps = _curEps?.episodes;
    if (eps == null || eps.isEmpty) return null;
    return eps.where((e) => (e.resumePosition ?? Duration.zero) > Duration.zero && e.played != true).firstOrNull ??
        eps.where((e) => e.played != true).firstOrNull ??
        eps.first;
  }

  ({String label, String? secondary, double? progress}) _primaryButtonInfo(MediaDetail d) {
    final resume = d.resume;
    final nextEp = _resolveNextUpEpisode();
    final resuming = resume != null && resume.position > Duration.zero;
    final dur = resume?.duration ?? resume?.card.duration ?? nextEp?.card.duration ?? d.card.duration;
    double? prog;
    String? rem;
    if (resuming && dur != null && dur > Duration.zero) {
      prog = (resume.position.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
      final left = dur - resume.position;
      if (left > Duration.zero) rem = '· ${evTvFormatRemaining(left)}';
    }
    if (d.card.kind == MediaKind.series) {
      final targetSeasonId = resume?.target.seasonId ?? d.playTarget?.seasonId ?? nextEp?.card.seasonId;
      final sn =
          resume?.card.seasonNumber ??
          nextEp?.card.seasonNumber ??
          _seasonNumberForId(targetSeasonId) ??
          _curSeason?.number;
      final en =
          resume?.target.episodeNumber ??
          resume?.card.episodeNumber ??
          d.playTarget?.episodeNumber ??
          nextEp?.episodeNumber;
      final epTag = sn != null && en != null ? '第 $sn 季第 $en 集' : (en != null ? '第 $en 集' : null);
      if (resuming) return (label: epTag ?? '继续播放', secondary: rem, progress: prog);
      return (label: epTag ?? '播放', secondary: null, progress: null);
    }
    return resuming ? (label: '播放', secondary: rem, progress: prog) : (label: '播放', secondary: null, progress: null);
  }

  PlayTarget _applyPreferences(
    PlayTarget base, {
    Duration? startAtOverride,
    TvDetailSubtitleSelection? subOverride,
    bool startAiSubtitle = false,
    bool openSubtitleSearch = false,
  }) {
    final vid = _activeVersion?.id ?? base.mediaSourceId;
    final sub = subOverride ?? _subtitleSelection;
    return PlayTarget(
      itemId: base.itemId,
      startAt: startAtOverride ?? base.startAt,
      seriesId: base.seriesId,
      seasonId: base.seasonId,
      episodeNumber: base.episodeNumber,
      mediaSourceId: vid != null && vid.isNotEmpty ? vid : null,
      queueItemIds: base.queueItemIds,
      preferredSubtitleStreamIndex: sub.isTrack ? sub.streamIndex : null,
      preferredSubtitleOff: sub.isOff,
      startAiSubtitle: startAiSubtitle,
      openSubtitleSearch: openSubtitleSearch,
    );
  }

  Future<void> _playPrimary({bool startAiSubtitle = false, bool openSubtitleSearch = false}) async {
    final d = _detail;
    if (d == null) return;
    final resume = d.resume;
    final nextEp = _resolveNextUpEpisode();
    final base =
        resume?.target ??
        d.playTarget ??
        (nextEp != null
            ? PlayTarget(
                itemId: nextEp.card.id,
                startAt: nextEp.resumePosition,
                seriesId: d.card.id,
                seasonId: _curSeason?.id,
                episodeNumber: nextEp.episodeNumber,
              )
            : PlayTarget(itemId: d.card.id));
    final startAt =
        base.startAt ??
        (resume != null && resume.target.itemId == base.itemId && resume.position > Duration.zero
            ? resume.position
            : null);
    await _launchPlayer(
      _applyPreferences(
        base,
        startAtOverride: startAt,
        startAiSubtitle: startAiSubtitle,
        openSubtitleSearch: openSubtitleSearch,
      ),
      d.card.art,
    );
  }

  Future<void> _playEpisode(EpisodeCard ep, {bool openSubtitleSearch = false}) async {
    final d = _detail;
    if (d == null) return;
    final resume = d.resume;
    final isResumeEp = resume != null && resume.target.itemId == ep.card.id;
    final startAt = isResumeEp
        ? (resume.target.startAt ?? (resume.position > Duration.zero ? resume.position : null))
        : ((ep.resumePosition ?? Duration.zero) > Duration.zero && !_isEpisodeWatched(ep) ? ep.resumePosition : null);
    await _launchPlayer(
      _applyPreferences(
        PlayTarget(
          itemId: ep.card.id,
          startAt: startAt,
          seriesId: d.card.id,
          seasonId: _curSeason?.id ?? ep.card.seasonId,
          episodeNumber: ep.episodeNumber,
        ),
        subOverride: _epSubSelections[ep.card.id],
        openSubtitleSearch: openSubtitleSearch,
      ),
      ep.card.art,
    );
  }

  Future<void> _launchPlayer(PlayTarget target, CardArtwork art) async {
    _stopTheme(force: true);
    final opener = _scope?.services.openPlayer;
    if (opener == null || !mounted) return;
    await opener(context, target, art: art);
    if (mounted) await _refreshAfterPlayback();
  }

  bool _isEpisodeWatched(EpisodeCard ep) => _epWatchedOverrides[ep.card.id] ?? (ep.played == true);

  Future<void> _toggleEpisodeWatched(EpisodeCard ep) async {
    final data = _scope?.services.data;
    if (data == null) return;
    final next = !_isEpisodeWatched(ep);
    setState(() => _epWatchedOverrides[ep.card.id] = next);
    try {
      await data.setPlayed(ep.card.id, next);
    } catch (_) {
      if (mounted) setState(() => _epWatchedOverrides[ep.card.id] = !next);
    }
  }

  Future<void> _toggleFlag({required bool isFavorite}) async {
    final data = _scope?.services.data;
    if (data == null || (isFavorite ? _savingFavorite : _savingPlayed)) return;
    final next = !(isFavorite ? _favorite : _played);
    setState(() {
      if (isFavorite) {
        _favorite = next;
        _savingFavorite = true;
      } else {
        _played = next;
        _savingPlayed = true;
      }
    });
    try {
      isFavorite ? await data.setFavorite(widget.itemId, next) : await data.setPlayed(widget.itemId, next);
      if (mounted) {
        setState(() {
          if (isFavorite) {
            _savingFavorite = false;
          } else {
            _savingPlayed = false;
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          if (isFavorite) {
            _favorite = !next;
            _savingFavorite = false;
          } else {
            _played = !next;
            _savingPlayed = false;
          }
        });
      }
    }
  }

  Future<void> _handleSeasonAiButton() async {
    final subs = _scope?.services.subtitles;
    final s = _curSeason;
    if (subs == null || s == null || _quotingSeason) return;
    if (!subs.supportsLocalAsr) {
      _showModal(_DetailModal.aiUnsupported, _aiSeasonBtnNode);
      return;
    }
    final job = _activeSeasonJob;
    if (job != null) {
      _showModal(_DetailModal.aiQueue, _aiSeasonBtnNode);
      return;
    }
    setState(() {
      _quotingSeason = true;
      _seasonAiError = null;
      _quoteSubmitError = null;
    });
    try {
      final quote = await subs.quoteSeason(widget.itemId, s.id);
      if (!mounted) return;
      setState(() {
        _quotingSeason = false;
        _activeQuote = quote;
      });
      _showModal(_DetailModal.aiQuote, _aiSeasonBtnNode);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _quotingSeason = false;
        _seasonAiError = e is EmbyViewFailure ? e.reason : '$e';
      });
    }
  }

  Future<void> _confirmSeasonAiQuote() async {
    final subs = _scope?.services.subtitles;
    final quote = _activeQuote;
    if (subs == null ||
        quote == null ||
        _submittingSeasonAi ||
        quote.budget != BudgetState.available ||
        quote.pendingCount <= 0) {
      return;
    }
    setState(() {
      _submittingSeasonAi = true;
      _quoteSubmitError = null;
    });
    try {
      await subs.queueSeason(quote);
      if (!mounted) return;
      setState(() => _submittingSeasonAi = false);
      _closeModal();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submittingSeasonAi = false;
        _quoteSubmitError = e is EmbyViewFailure ? e.reason : '$e';
      });
    }
  }

  void _showModal(_DetailModal kind, FocusNode opener) {
    final nav = _scope?.nav;
    if (nav == null || _openModal != null) return;
    final token = nav.openModal(
      openerFocus: opener,
      onClose: () {
        if (mounted && _openModal != null) {
          setState(() {
            _openModal = null;
            _modalToken = null;
          });
        }
      },
    );
    setState(() {
      _openModal = kind;
      _modalToken = token;
    });
  }

  void _closeModal({bool restoreFocus = true}) {
    final token = _modalToken;
    if (token == null) return;
    setState(() {
      _openModal = null;
      _modalToken = null;
    });
    _scope?.nav.closeModal(token: token, restoreFocus: restoreFocus);
  }

  List<_DetailBand> _availableBands() {
    final d = _detail;
    if (d == null) return const [];
    return [
      if (_canPop) _DetailBand.back,
      if (_isMovie && d.collection != null) _DetailBand.collLink,
      if (_overviewOverflows) _DetailBand.overviewMore,
      _DetailBand.actions,
      if (_isSeries && _seasons.isNotEmpty) _DetailBand.seasons,
      if (_isSeries && (_curEps?.episodes.isNotEmpty == true || _epErrors[_curSeason?.id] != null))
        _DetailBand.episodes,
      if (_isMovie && d.collection != null) _DetailBand.collection,
      if (_similar.isNotEmpty) _DetailBand.similar,
      if (_people.isNotEmpty) _DetailBand.cast,
      _DetailBand.facts,
    ];
  }

  void _scrollToBand(_DetailBand band) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (band == _DetailBand.back ||
          band == _DetailBand.collLink ||
          band == _DetailBand.overviewMore ||
          band == _DetailBand.actions ||
          band == _DetailBand.seasons ||
          band == _DetailBand.episodes) {
        if (_scroll.offset > 0.5) {
          unawaited(_scroll.animateTo(0, duration: EvDurations.medium, curve: EvCurves.out));
        }
        return;
      }
      final ctx = _bandKeys[band]?.currentContext;
      if (ctx != null) {
        unawaited(Scrollable.ensureVisible(ctx, alignment: 0.25, duration: EvDurations.medium, curve: EvCurves.out));
      }
    });
  }

  void _moveBand(_DetailBand from, int delta) {
    final bands = _availableBands();
    final idx = bands.indexOf(from);
    final next = idx + delta;
    if (idx < 0 || next < 0 || next >= bands.length) return;
    final band = bands[next];
    _scrollToBand(band);
    switch (band) {
      case _DetailBand.back:
        if (evTvFocusUsable(_backNode)) _backNode.requestFocus();
      case _DetailBand.collLink:
        if (evTvFocusUsable(_collLinkNode)) _collLinkNode.requestFocus();
      case _DetailBand.overviewMore:
        if (evTvFocusUsable(_overviewMoreNode)) {
          _overviewMoreNode.requestFocus();
        }
      case _DetailBand.actions:
        final nodes = _actionNodes();
        final n = nodes[_lastActionIdx.clamp(0, nodes.length - 1)];
        if (evTvFocusUsable(n)) n.requestFocus();
      case _DetailBand.seasons:
        if (_seasonNodes.isNotEmpty) {
          final n = _seasonNodes[_seasonIdx.clamp(0, _seasonNodes.length - 1)];
          if (evTvFocusUsable(n)) n.requestFocus();
        }
      case _DetailBand.episodes:
        if (_curSeason != null && _curEps?.episodes.isNotEmpty == true) {
          _epCtrlFor(_curSeason!.id).focusIndex(0);
        } else if (evTvFocusUsable(_epRetryNode)) {
          _epRetryNode.requestFocus();
        }
      case _DetailBand.collection:
        _collRailCtrl.focusIndex(0);
      case _DetailBand.similar:
        _simRailCtrl.focusIndex(0);
      case _DetailBand.cast:
        _castRailCtrl.focusIndex(0);
      case _DetailBand.facts:
        if (evTvFocusUsable(_tracksToggleNode)) {
          _tracksToggleNode.requestFocus();
        }
    }
  }

  ArtworkPlan _currentBackdropPlan(MediaDetail d) {
    final backdrops = d.card.art.backdrops;
    if (backdrops.length > 1) {
      final ref = backdrops[_backdropIdx % backdrops.length];
      return ArtworkPlan(
        layers: [ArtworkLayer(source: ref, fit: ArtworkFit.cover)],
        fallbackColor: d.card.art.stage.fallbackColor,
      );
    }
    return evTvBackdropPlan(d.card);
  }

  @override
  void dispose() {
    _stopTheme();
    _stopBgTimers();
    if (_modalToken != null) {
      final t = _modalToken;
      _modalToken = null;
      _scope?.nav.closeModal(token: t, restoreFocus: false);
    }
    _scope?.nav.removeListener(_onNavChanged);
    unawaited(_prefsSub?.cancel());
    unawaited(_jobsSub?.cancel());
    _backNode.dispose();
    _collLinkNode.dispose();
    _overviewMoreNode.dispose();
    _playBtnNode.dispose();
    _versionBtnNode.dispose();
    _subBtnNode.dispose();
    _favBtnNode.dispose();
    _playedBtnNode.dispose();
    _aiSeasonBtnNode.dispose();
    _epRetryNode.dispose();
    _collAllBtnNode.dispose();
    _tracksToggleNode.dispose();
    for (final n in _seasonNodes) {
      n.dispose();
    }
    for (final n in _epInfoNodes.values) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvTvScale.of(context);
    final d = _detail;

    if (_error != null && d == null) {
      final failure = _error is EmbyViewFailure ? _error as EmbyViewFailure : EmbyViewFailure('$_error');
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: theme.bg,
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, e) {
                if (_canPop && EvTvGamepadMapper.resolveEvent(e) == EvTvAction.up && evTvFocusUsable(_backNode)) {
                  _backNode.requestFocus();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: EvTvStateBlock.error(title: '无法加载详情', failure: failure, onRetry: () => unawaited(_loadAll())),
            ),
          ),
          if (_canPop) _buildTopLeftBackButton(scale, onImage: false),
        ],
      );
    }

    if (_loading && d == null) {
      return _buildLoadingSkeleton(theme, scale);
    }

    if (d == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: theme.bg,
            child: const EvTvStateBlock.empty(title: '未找到影片信息', description: '当前条目不可用或已被移除。'),
          ),
          if (_canPop) _buildTopLeftBackButton(scale, onImage: false),
        ],
      );
    }

    return Stack(
      key: const Key('ev_tv_detail_page'),
      fit: StackFit.expand,
      children: [
        EvTvDetailBackdrop(plan: _currentBackdropPlan(d)),
        SingleChildScrollView(
          controller: _scroll,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: scale.dp(120)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeroBlock(theme, scale, d),
              if (_isSeries) _buildSeriesBlock(theme, scale, d),
              if (_isMovie && d.collection != null) _buildCollectionStrip(theme, scale, d, d.collection!),
              if (_similar.isNotEmpty) _buildSimilarRow(scale),
              if (_people.isNotEmpty) _buildCastRow(scale, d),
              KeyedSubtree(
                key: _bandKeys[_DetailBand.facts],
                child: EvTvDetailFactsSection(
                  detail: d,
                  streams: _effectiveStreams,
                  activeVersion: _activeVersion,
                  quality: _quality,
                  expanded: _tracksExpanded,
                  toggleFocusNode: _tracksToggleNode,
                  onActivity: _scope?.reportActivity,
                  onExitUp: () => _moveBand(_DetailBand.facts, -1),
                  onToggleTracks: () {
                    setState(() => _tracksExpanded = !_tracksExpanded);
                    if (_tracksExpanded) _scrollToBand(_DetailBand.facts);
                  },
                ),
              ),
            ],
          ),
        ),
        if (_canPop) _buildTopLeftBackButton(scale, onImage: true),
        if (_openModal != null) _buildModalOverlay(scale, d),
      ],
    );
  }

  Widget _buildTopLeftBackButton(EvTvScale scale, {required bool onImage}) {
    return Positioned(
      left: scale.dp(36),
      top: scale.dp(28),
      child: EvTvActionIconButton(
        key: const Key('ev_tv_detail_back_btn'),
        focusNode: _backNode,
        icon: EvIcons.left,
        semanticLabel: '返回',
        onImage: onImage,
        onActivity: _scope?.reportActivity,
        onFocusChange: (f) {
          if (f) _scrollToBand(_DetailBand.back);
        },
        onKeyEvent: (_, e) {
          if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.down && _detail != null) {
            _moveBand(_DetailBand.back, 1);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        onPressed: () => _scope?.nav.pop(),
      ),
    );
  }

  Widget _buildLoadingSkeleton(EvTheme theme, EvTvScale scale) {
    Widget bar(double w, double h) => Container(
      width: scale.dp(w),
      height: scale.dp(h),
      decoration: BoxDecoration(color: theme.fill2, borderRadius: BorderRadius.circular(scale.dp(12))),
    );
    return Stack(
      key: const Key('ev_tv_detail_loading'),
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: theme.bg,
          child: Padding(
            padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(130), scale.safeHorizontal, scale.dp(48)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(420, 72),
                SizedBox(height: scale.dp(24)),
                bar(620, 32),
                SizedBox(height: scale.dp(18)),
                bar(780, 28),
                SizedBox(height: scale.dp(12)),
                bar(640, 28),
                SizedBox(height: scale.dp(36)),
                Row(
                  children: [
                    bar(220, 60),
                    SizedBox(width: scale.dp(16)),
                    bar(160, 60),
                    SizedBox(width: scale.dp(16)),
                    bar(60, 60),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    for (var i = 0; i < 4; i++) ...[if (i > 0) SizedBox(width: scale.dp(24)), bar(340, 200)],
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_canPop) _buildTopLeftBackButton(scale, onImage: false),
      ],
    );
  }

  Widget _buildHeroBlock(EvTheme theme, EvTvScale scale, MediaDetail d) {
    final onImage = theme.toOnImage();
    final tokens = EvTvTokens.of(context);
    final overview = d.card.overview?.trim() ?? '';
    final primary = _primaryButtonInfo(d);
    final act = _scope?.reportActivity;
    final totalEps = _seasons.isNotEmpty
        ? _seasons.fold<int>(0, (s, x) => s + (_epCache[x.id]?.episodes.length ?? x.total))
        : d.episodeCount;
    final activeVer = _activeVersion;
    final actionNodes = _actionNodes();

    KeyEventResult actionKey(int idx, KeyEvent e) {
      final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
      if (a == EvTvAction.left) {
        if (idx > 0 && evTvFocusUsable(actionNodes[idx - 1])) {
          actionNodes[idx - 1].requestFocus();
        }
        return KeyEventResult.handled;
      }
      if (a == EvTvAction.right) {
        if (idx + 1 < actionNodes.length && evTvFocusUsable(actionNodes[idx + 1])) {
          actionNodes[idx + 1].requestFocus();
        }
        return KeyEventResult.handled;
      }
      if (a == EvTvAction.up) {
        _moveBand(_DetailBand.actions, -1);
        return KeyEventResult.handled;
      }
      if (a == EvTvAction.down) {
        _moveBand(_DetailBand.actions, 1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    var actionIdx = 0;
    final playIdx = actionIdx++;
    final verIdx = _hasMultiVersion ? actionIdx++ : -1;
    final subIdx = actionIdx++;
    final favIdx = actionIdx++;
    final playedIdx = actionIdx++;

    final backdrops = d.card.art.backdrops;
    final showBgCtl = backdrops.length > 1 || _hasTrailerOrClips;

    return Padding(
      key: _bandKeys[_DetailBand.actions],
      padding: EdgeInsets.fromLTRB(
        scale.safeHorizontal,
        scale.dp(106),
        scale.safeHorizontal,
        scale.dp(_isSeries ? 24 : 36),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: scale.dp(1060)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EvTvDetailTitleAndMeta(
                  detail: d,
                  seasonsCount: _seasons.length,
                  totalEpisodes: totalEps != null && totalEps > 0 ? totalEps : null,
                  quality: _quality,
                  activeVersion: activeVer,
                  collectionLinkFocusNode: _collLinkNode,
                  onActivity: act,
                  onOpenCollection: d.collection == null
                      ? null
                      : () => _scope?.nav.push(EvTvCollectionRoute(d.collection!.id)),
                  onCollectionLinkKeyEvent: (_, e) {
                    final a = EvTvGamepadMapper.resolveEvent(e);
                    if (a == EvTvAction.up) {
                      _moveBand(_DetailBand.collLink, -1);
                      return KeyEventResult.handled;
                    }
                    if (a == EvTvAction.down) {
                      _moveBand(_DetailBand.collLink, 1);
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                ),
                if (overview.isNotEmpty) ...[
                  SizedBox(height: scale.dp(16)),
                  _buildOverviewBlock(theme, onImage, tokens, scale, overview),
                ],
                SizedBox(height: scale.dp(24)),
                Wrap(
                  key: const Key('ev_tv_detail_actions'),
                  spacing: scale.dp(24),
                  runSpacing: scale.dp(12),
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(right: scale.dp(12)),
                      child: EvTvButton.primary(
                        key: const Key('ev_tv_detail_play_btn'),
                        focusNode: _playBtnNode,
                        icon: EvIcons.play,
                        label: primary.label,
                        secondaryLabel: primary.secondary,
                        progress: primary.progress,
                        onFocusChange: (f) {
                          if (f) {
                            _lastActionIdx = playIdx;
                            _scrollToBand(_DetailBand.actions);
                          }
                        },
                        onKeyEvent: (_, e) => actionKey(playIdx, e),
                        onActivity: act,
                        onPressed: () => unawaited(_playPrimary()),
                      ),
                    ),
                    if (_hasMultiVersion && activeVer != null)
                      _buildHeroPill(
                        key: const Key('ev_tv_detail_version_btn'),
                        focusNode: _versionBtnNode,
                        icon: EvIcons.stack,
                        label: formatTvVersionPillLabel(activeVer),
                        onFocusChange: (f) {
                          if (f) _lastActionIdx = verIdx;
                        },
                        onKeyEvent: (_, e) => actionKey(verIdx, e),
                        onActivity: act,
                        onPressed: () => _showModal(_DetailModal.version, _versionBtnNode),
                      ),
                    _buildHeroPill(
                      key: const Key('ev_tv_detail_sub_btn'),
                      focusNode: _subBtnNode,
                      icon: _subtitleSelection.isOff ? EvIcons.ccOff : EvIcons.cc,
                      label: _subtitleSelection.chipLabel,
                      onFocusChange: (f) {
                        if (f) _lastActionIdx = subIdx;
                      },
                      onKeyEvent: (_, e) => actionKey(subIdx, e),
                      onActivity: act,
                      onPressed: () => _showModal(_DetailModal.subtitle, _subBtnNode),
                    ),
                    EvTvActionIconButton(
                      key: const Key('ev_tv_detail_fav_btn'),
                      focusNode: _favBtnNode,
                      icon: _favorite ? EvIcons.star : EvIcons.plus,
                      active: _favorite,
                      onImage: true,
                      semanticLabel: _favorite ? '已加入片单' : '加入片单',
                      onFocusChange: (f) {
                        if (f) _lastActionIdx = favIdx;
                      },
                      onKeyEvent: (_, e) => actionKey(favIdx, e),
                      onActivity: act,
                      onPressed: _savingFavorite ? null : () => unawaited(_toggleFlag(isFavorite: true)),
                    ),
                    EvTvActionIconButton(
                      key: const Key('ev_tv_detail_played_btn'),
                      focusNode: _playedBtnNode,
                      icon: _played ? EvIcons.ok : EvIcons.check,
                      active: _played,
                      onImage: true,
                      semanticLabel: _played ? '已看' : '标为已看',
                      onFocusChange: (f) {
                        if (f) _lastActionIdx = playedIdx;
                      },
                      onKeyEvent: (_, e) => actionKey(playedIdx, e),
                      onActivity: act,
                      onPressed: _savingPlayed ? null : () => unawaited(_toggleFlag(isFavorite: false)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (showBgCtl)
            Positioned(
              key: const Key('ev_tv_detail_bgctl'),
              right: 0,
              bottom: scale.dp(6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (backdrops.length > 1)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < backdrops.length; i++) ...[
                          if (i > 0) SizedBox(width: scale.dp(8)),
                          GestureDetector(
                            key: Key('ev_tv_detail_bdot_$i'),
                            onTap: () => setState(() {
                              _backdropIdx = i;
                              _trailerLive = false;
                            }),
                            child: AnimatedContainer(
                              duration: EvDurations.fast,
                              width: scale.dp(i == _backdropIdx ? 28 : 10),
                              height: scale.dp(10),
                              decoration: BoxDecoration(
                                color: i == _backdropIdx
                                    ? const Color(0xFFFFFFFF)
                                    : const Color.fromRGBO(255, 255, 255, 0.40),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  if (backdrops.length > 1 && _hasTrailerOrClips) SizedBox(width: scale.dp(16)),
                  if (_hasTrailerOrClips)
                    GestureDetector(
                      key: const Key('ev_tv_detail_trailer_pill'),
                      onTap: () => setState(() {
                        _trailerLive = !_trailerLive;
                        if (!_trailerLive) _trailerCountdown = 12;
                      }),
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(8)),
                        decoration: BoxDecoration(
                          color: const Color.fromRGBO(24, 24, 29, 0.72),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.16)),
                        ),
                        child: Text(
                          _trailerLive
                              ? (_hasTrailer ? '预告片播放中' : '正片片段播放中')
                              : '$_trailerCountdown 秒后播放${_hasTrailer ? '预告' : '片段'}',
                          style: theme.bodyStyle(
                            scale.type.aux,
                            color: const Color.fromRGBO(255, 255, 255, 0.88),
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeroPill({
    required Key key,
    required FocusNode focusNode,
    required EvIconData icon,
    required String label,
    required ValueChanged<bool> onFocusChange,
    required FocusOnKeyEventCallback onKeyEvent,
    required VoidCallback onPressed,
    VoidCallback? onActivity,
  }) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    return EvTvFocusable(
      key: key,
      kind: EvTvFocusKind.button,
      focusNode: focusNode,
      onSelect: onPressed,
      onFocusChange: onFocusChange,
      onKeyEvent: onKeyEvent,
      onActivity: onActivity,
      semanticLabel: label,
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : const Color.fromRGBO(24, 24, 29, 0.72);
        final fg = focused ? tokens.focusFg : const Color(0xFFFFFFFF);
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          constraints: BoxConstraints(minHeight: scale.dp(60)),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(22), vertical: scale.dp(10)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: focused
                ? null
                : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.18), width: math.max(1.0, scale.dp(1))),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(icon, size: scale.dp(24), color: fg),
              SizedBox(width: scale.dp(10)),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: theme.bodyStyle(
                  scale.type.label,
                  fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                  height: 1.0,
                ),
              ),
              SizedBox(width: scale.dp(8)),
              EvIcon(EvIcons.down, size: scale.dp(20), color: fg),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOverviewBlock(EvTheme theme, EvTheme onImage, EvTvTokens tokens, EvTvScale scale, String overview) {
    final style = theme.bodyStyle(scale.type.body, color: onImage.ink2, height: 1.48);
    final maxW = scale.dp(880);
    return LayoutBuilder(
      builder: (ctx, _) {
        final tp = TextPainter(
          text: TextSpan(text: overview, style: style),
          maxLines: 2,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: maxW);
        final overflows = tp.didExceedMaxLines;
        if (overflows != _overviewOverflows) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _overviewOverflows != overflows) {
              setState(() => _overviewOverflows = overflows);
            }
          });
        }
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                overview,
                key: const Key('ev_tv_detail_overview'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
              if (overflows) ...[
                SizedBox(height: scale.dp(8)),
                EvTvFocusable(
                  key: const Key('ev_tv_detail_overview_more'),
                  kind: EvTvFocusKind.button,
                  focusNode: _overviewMoreNode,
                  onActivity: _scope?.reportActivity,
                  onFocusChange: (f) {
                    if (f) _scrollToBand(_DetailBand.overviewMore);
                  },
                  onKeyEvent: (_, e) {
                    final a = EvTvGamepadMapper.resolveEvent(e);
                    if (a == EvTvAction.up) {
                      _moveBand(_DetailBand.overviewMore, -1);
                      return KeyEventResult.handled;
                    }
                    if (a == EvTvAction.down) {
                      _moveBand(_DetailBand.overviewMore, 1);
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  onSelect: () => _showModal(_DetailModal.overview, _overviewMoreNode),
                  builder: (_, focused) => AnimatedContainer(
                    duration: EvDurations.fast,
                    curve: EvCurves.out,
                    padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(5)),
                    decoration: BoxDecoration(
                      color: focused ? tokens.focusBg : const Color(0x00000000),
                      borderRadius: BorderRadius.circular(scale.dp(10)),
                      boxShadow: focused ? tokens.focusRing(scale) : null,
                    ),
                    child: Text(
                      '展开全部',
                      style: theme.bodyStyle(
                        scale.type.aux,
                        fontWeight: FontWeight.w600,
                        color: focused ? tokens.focusFg : onImage.ink,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildSeriesBlock(EvTheme theme, EvTvScale scale, MediaDetail d) {
    final tokens = EvTvTokens.of(context);
    final curSeason = _curSeason;
    final eps = _curEps?.episodes ?? const <EpisodeCard>[];
    final epErr = curSeason != null ? _epErrors[curSeason.id] : null;
    final nextUpId = d.resume?.target.itemId ?? d.playTarget?.itemId ?? _resolveNextUpEpisode()?.card.id;
    final act = _scope?.reportActivity;
    final hasSubService = _scope?.services.subtitles != null;
    final activeJob = _activeSeasonJob;

    String? aiLabel;
    double? aiProg;
    if (hasSubService && curSeason != null && epErr == null) {
      if (_quotingSeason) {
        aiLabel = '估算中…';
      } else if (activeJob != null) {
        aiLabel = 'AI 中字 ${activeJob.completedCount} / ${activeJob.total}';
        aiProg = activeJob.total > 0 ? activeJob.completedCount / activeJob.total : 0.0;
      } else {
        aiLabel = 'AI 中字';
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_seasons.isNotEmpty)
          KeyedSubtree(
            key: _bandKeys[_DetailBand.seasons],
            child: EvTvSeasonTabsBar(
              seasons: _seasons,
              selectedIndex: _seasonIdx,
              episodesBySeason: _epCache,
              nodes: _seasonNodes,
              aiButtonLabel: aiLabel,
              aiButtonProgress: aiProg,
              aiButtonEnabled: !_quotingSeason,
              aiButtonFocusNode: _aiSeasonBtnNode,
              onAiButtonPressed: () => unawaited(_handleSeasonAiButton()),
              onActivity: act,
              onSelect: (i) => unawaited(_selectSeason(i)),
              onFocusChanged: (_, focused) {
                if (focused) _scrollToBand(_DetailBand.seasons);
              },
              onExitUp: () => _moveBand(_DetailBand.seasons, -1),
              onExitDown: (focusedIdx) {
                if (focusedIdx != _seasonIdx) {
                  unawaited(_selectSeason(focusedIdx));
                }
                _moveBand(_DetailBand.seasons, 1);
              },
            ),
          ),
        if (_seasonAiError != null && _seasonAiError!.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(12), scale.safeHorizontal, 0),
            child: Text(
              _seasonAiError!,
              key: const Key('ev_tv_detail_ai_season_error'),
              style: theme.bodyStyle(scale.type.aux, color: evTvErrorColor(theme)),
            ),
          ),
        SizedBox(height: scale.dp(18)),
        KeyedSubtree(
          key: _bandKeys[_DetailBand.episodes],
          child: epErr != null
              ? _buildSeasonErrorCard(theme, scale, curSeason, epErr)
              : (_loadingEps && eps.isEmpty)
              ? _buildEpisodeSkeletonRow(theme, scale)
              : EvTvFadeEdgeList(
                  key: ValueKey('ev_tv_detail_eps_${curSeason?.id ?? 'none'}'),
                  controller: curSeason != null ? _epCtrlFor(curSeason.id) : null,
                  itemCount: eps.length,
                  itemExtent: scale.dp(340),
                  height: scale.dp(310),
                  spacingDu: 24,
                  padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
                  onActivity: act,
                  onExitUp: () => _moveBand(_DetailBand.episodes, -1),
                  onExitDown: () => _moveBand(_DetailBand.episodes, 1),
                  itemBuilder: (_, i, node) {
                    final ep = eps[i];
                    final watched = _isEpisodeWatched(ep);
                    final pos = ep.resumePosition ?? Duration.zero;
                    final dur = ep.card.duration;
                    final inProg = !watched && pos > Duration.zero && dur != null && dur > Duration.zero;
                    final sub = watched
                        ? '已看'
                        : inProg
                        ? evTvFormatRemaining(dur - pos)
                        : (dur != null && dur > Duration.zero ? '${dur.inMinutes} 分钟' : null);
                    final infoNode = _epInfoNode(ep.card.id);
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        EvTvCard.episode(
                          key: Key('ev_tv_ep_${ep.card.id}'),
                          focusNode: node,
                          still: ep.still.layers.isNotEmpty ? ep.still : ep.card.art.landscape,
                          episodeNumberLabel: ep.episodeNumber != null ? '${ep.episodeNumber} ·' : null,
                          title: ep.card.title,
                          subtitle: sub,
                          tag: ep.card.id == nextUpId ? '下一集' : null,
                          watched: watched,
                          progress: inProg ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0) : null,
                          designWidth: 340,
                          designHeight: 192,
                          onActivity: act,
                          onKeyEvent: (_, e) {
                            if (e is KeyDownEvent &&
                                (e.logicalKey == LogicalKeyboardKey.info ||
                                    e.logicalKey == LogicalKeyboardKey.contextMenu)) {
                              _openEpisodeInfo(ep, node);
                              return KeyEventResult.handled;
                            }
                            if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.down && evTvFocusUsable(infoNode)) {
                              infoNode.requestFocus();
                              return KeyEventResult.handled;
                            }
                            return KeyEventResult.ignored;
                          },
                          onSelect: () => unawaited(_playEpisode(ep)),
                          onPlay: () => unawaited(_playEpisode(ep)),
                          onFocusChange: (f) {
                            if (f) _scrollToBand(_DetailBand.episodes);
                          },
                        ),
                        Positioned(
                          right: scale.dp(10),
                          bottom: scale.dp(128),
                          child: EvTvFocusable(
                            key: Key('ev_tv_ep_info_${ep.card.id}'),
                            kind: EvTvFocusKind.button,
                            focusNode: infoNode,
                            semanticLabel: '${ep.card.title} 单集详情',
                            onActivity: act,
                            onFocusChange: (f) {
                              if (f) _scrollToBand(_DetailBand.episodes);
                            },
                            onSelect: () => _openEpisodeInfo(ep, infoNode),
                            onKeyEvent: (_, e) {
                              final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                              if (a == EvTvAction.up) {
                                if (evTvFocusUsable(node)) node.requestFocus();
                                return KeyEventResult.handled;
                              }
                              if (a == EvTvAction.down) {
                                _moveBand(_DetailBand.episodes, 1);
                                return KeyEventResult.handled;
                              }
                              if (a == EvTvAction.left) {
                                if (i > 0) {
                                  final prevId = eps[i - 1].card.id;
                                  final prevInfo = _epInfoNode(prevId);
                                  if (evTvFocusUsable(prevInfo)) {
                                    prevInfo.requestFocus();
                                  } else if (curSeason != null) {
                                    _epCtrlFor(curSeason.id).focusIndex(i - 1);
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (mounted && evTvFocusUsable(_epInfoNode(prevId))) {
                                        _epInfoNode(prevId).requestFocus();
                                      }
                                    });
                                  }
                                }
                                return KeyEventResult.handled;
                              }
                              if (a == EvTvAction.right) {
                                if (i + 1 < eps.length) {
                                  final nextId = eps[i + 1].card.id;
                                  final nextInfo = _epInfoNode(nextId);
                                  if (evTvFocusUsable(nextInfo)) {
                                    nextInfo.requestFocus();
                                  } else if (curSeason != null) {
                                    _epCtrlFor(curSeason.id).focusIndex(i + 1);
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (mounted && evTvFocusUsable(_epInfoNode(nextId))) {
                                        _epInfoNode(nextId).requestFocus();
                                      }
                                    });
                                  }
                                }
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            builder: (_, focused) => AnimatedContainer(
                              duration: EvDurations.fast,
                              curve: EvCurves.out,
                              width: scale.dp(36),
                              height: scale.dp(36),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: focused ? tokens.focusBg : const Color.fromRGBO(18, 18, 22, 0.78),
                                shape: BoxShape.circle,
                                boxShadow: focused ? tokens.focusRing(scale) : null,
                              ),
                              child: EvIcon(
                                EvIcons.info,
                                size: scale.dp(focused ? 22 : 20),
                                color: focused ? tokens.focusFg : const Color(0xFFFFFFFF),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
        SizedBox(height: scale.dp(28)),
      ],
    );
  }

  void _openEpisodeInfo(EpisodeCard ep, FocusNode opener) {
    _modalEpisode = ep;
    _modalEpOpener = opener;
    _showModal(_DetailModal.epInfo, opener);
  }

  Widget _buildSeasonErrorCard(EvTheme theme, EvTvScale scale, SeasonSummary? season, String err) {
    final tokens = EvTvTokens.of(context);
    final label = season != null ? formatTvSeasonLabel(season, _seasonIdx) : '本季';
    return Padding(
      key: const Key('ev_tv_detail_season_error'),
      padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
      child: Container(
        padding: EdgeInsets.all(scale.dp(24)),
        decoration: BoxDecoration(
          color: theme.fill2,
          borderRadius: BorderRadius.circular(scale.dp(18)),
          border: Border.all(color: theme.line),
        ),
        child: Row(
          children: [
            EvIcon(EvIcons.warn, size: scale.dp(36), color: evTvWarnColor(theme)),
            SizedBox(width: scale.dp(18)),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$label加载失败',
                    style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: tokens.ink),
                  ),
                  SizedBox(height: scale.dp(4)),
                  Text(
                    err,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted),
                  ),
                ],
              ),
            ),
            SizedBox(width: scale.dp(18)),
            EvTvPill(
              key: const Key('ev_tv_detail_season_retry_btn'),
              focusNode: _epRetryNode,
              icon: EvIcons.retry,
              label: '重试',
              selected: true,
              onKeyEvent: (_, e) {
                final a = EvTvGamepadMapper.resolveEvent(e);
                if (a == EvTvAction.up) {
                  _moveBand(_DetailBand.episodes, -1);
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.down) {
                  _moveBand(_DetailBand.episodes, 1);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              onPressed: season != null ? () => unawaited(_selectSeason(_seasonIdx)) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEpisodeSkeletonRow(EvTheme theme, EvTvScale scale) {
    return SizedBox(
      height: scale.dp(260),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
        child: Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) SizedBox(width: scale.dp(24)),
              Container(
                width: scale.dp(340),
                height: scale.dp(192),
                decoration: BoxDecoration(color: theme.fill2, borderRadius: BorderRadius.circular(scale.dp(14))),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCollectionStrip(EvTheme theme, EvTvScale scale, MediaDetail d, CollectionMembership coll) {
    final items = coll.items.isNotEmpty ? coll.items : (d.collectionItems.isNotEmpty ? d.collectionItems : [d.card]);
    final tokens = EvTvTokens.of(context);
    return Padding(
      key: _bandKeys[_DetailBand.collection],
      padding: EdgeInsets.only(top: scale.dp(12), bottom: scale.dp(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EvTvDetailRowHeader(
            title: '${coll.displayName} 系列',
            subtitle: '第 ${coll.position} / ${coll.total} 部',
            trailing: EvTvPill(
              key: const Key('ev_tv_detail_coll_all_btn'),
              focusNode: _collAllBtnNode,
              label: '查看全部 ›',
              minHeightDu: 48,
              horizontalPaddingDu: 18,
              onActivity: _scope?.reportActivity,
              onKeyEvent: (_, e) {
                final a = EvTvGamepadMapper.resolveEvent(e);
                if (a == EvTvAction.up) {
                  _moveBand(_DetailBand.collection, -1);
                  return KeyEventResult.handled;
                }
                if (a == EvTvAction.down) {
                  _collRailCtrl.focusIndex(0);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              onPressed: () => _scope?.nav.push(EvTvCollectionRoute(coll.id)),
            ),
          ),
          EvTvFadeEdgeList(
            controller: _collRailCtrl,
            itemCount: items.length,
            itemExtent: scale.dp(210),
            height: scale.dp(410),
            spacingDu: 24,
            padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
            onActivity: _scope?.reportActivity,
            onExitUp: () => _moveBand(_DetailBand.collection, -1),
            onExitDown: () => _moveBand(_DetailBand.collection, 1),
            itemBuilder: (_, i, node) {
              final item = items[i];
              final isCurrent = item.id == d.card.id;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  EvTvCard.poster(
                    key: Key('ev_tv_detail_coll_item_${item.id}'),
                    focusNode: node,
                    artwork: item.art.poster.layers.isNotEmpty ? item.art.poster : item.art.landscape,
                    title: item.title,
                    subtitle: ['第 ${i + 1} 部', if (item.year != null) '${item.year}'].join(' · '),
                    watched: item.played == true,
                    designWidth: 210,
                    designHeight: 300,
                    onActivity: _scope?.reportActivity,
                    onFocusChange: (f) {
                      if (f) _scrollToBand(_DetailBand.collection);
                    },
                    onSelect: isCurrent ? null : () => _scope?.nav.openCard(item),
                    onPlay: () => unawaited(_launchPlayer(PlayTarget(itemId: item.id), item.art)),
                  ),
                  Positioned(
                    left: scale.dp(10),
                    top: scale.dp(10),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(3)),
                      decoration: BoxDecoration(
                        color: const Color.fromRGBO(12, 12, 16, 0.78),
                        borderRadius: BorderRadius.circular(scale.dp(8)),
                      ),
                      child: Text(
                        (i + 1).toString().padLeft(2, '0'),
                        style: theme.bodyStyle(
                          scale.type.aux,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFFFFFFF),
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
                  if (isCurrent)
                    Positioned(
                      key: const Key('ev_tv_detail_coll_current'),
                      right: scale.dp(10),
                      top: scale.dp(10),
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(3)),
                        decoration: BoxDecoration(
                          color: tokens.accent,
                          borderRadius: BorderRadius.circular(scale.dp(8)),
                        ),
                        child: Text(
                          '本片',
                          style: theme.bodyStyle(
                            scale.type.aux,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFFAF9F5),
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSimilarRow(EvTvScale scale) {
    return Padding(
      key: _bandKeys[_DetailBand.similar],
      padding: EdgeInsets.only(top: scale.dp(12), bottom: scale.dp(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EvTvDetailRowHeader(title: '相似推荐', subtitle: '${_similar.length} 部'),
          EvTvFadeEdgeList(
            controller: _simRailCtrl,
            itemCount: _similar.length,
            itemExtent: scale.dp(210),
            height: scale.dp(400),
            spacingDu: 24,
            padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
            onActivity: _scope?.reportActivity,
            onExitUp: () => _moveBand(_DetailBand.similar, -1),
            onExitDown: () => _moveBand(_DetailBand.similar, 1),
            itemBuilder: (_, i, node) {
              final item = _similar[i];
              return EvTvCard.poster(
                key: Key('ev_tv_similar_${item.id}'),
                focusNode: node,
                artwork: item.art.poster.layers.isNotEmpty ? item.art.poster : item.art.landscape,
                title: item.title,
                subtitle: item.year != null ? '${item.year}' : null,
                watched: item.played == true,
                designWidth: 210,
                designHeight: 300,
                onActivity: _scope?.reportActivity,
                onFocusChange: (f) {
                  if (f) _scrollToBand(_DetailBand.similar);
                },
                onSelect: () => _scope?.nav.openCard(item),
                onPlay: () => unawaited(_launchPlayer(PlayTarget(itemId: item.id), item.art)),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCastRow(EvTvScale scale, MediaDetail d) {
    return Padding(
      key: _bandKeys[_DetailBand.cast],
      padding: EdgeInsets.only(top: scale.dp(12), bottom: scale.dp(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EvTvDetailRowHeader(title: '演职员', subtitle: '${_people.length} 位'),
          EvTvFadeEdgeList(
            controller: _castRailCtrl,
            itemCount: _people.length,
            itemExtent: scale.dp(160),
            height: scale.dp(260),
            spacingDu: 32,
            padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
            onActivity: _scope?.reportActivity,
            onExitUp: () => _moveBand(_DetailBand.cast, -1),
            onExitDown: () => _moveBand(_DetailBand.cast, 1),
            itemBuilder: (_, i, node) {
              final p = _people[i];
              return EvTvPersonCard(
                key: Key('ev_tv_cast_${p.id}'),
                focusNode: node,
                name: p.name,
                avatar: p.avatar,
                designDiameter: 148,
                role: (p.character?.trim().isNotEmpty ?? false) ? p.character!.trim() : p.role,
                onActivity: _scope?.reportActivity,
                onFocusChange: (f) {
                  if (f) _scrollToBand(_DetailBand.cast);
                },
                onSelect: () =>
                    _scope?.nav.push(EvTvPersonRoute(p.id, name: p.name, roleHint: p.role, sourceItem: d.card)),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildModalOverlay(EvTvScale scale, MediaDetail d) {
    final kind = _openModal!;
    final act = _scope?.reportActivity;
    final Widget panel;
    switch (kind) {
      case _DetailModal.overview:
        panel = EvTvOverviewModal(
          title: d.card.title,
          tagline: d.tagline,
          overview: d.card.overview?.trim() ?? '',
          onActivity: act,
          onDismiss: _closeModal,
        );
      case _DetailModal.version:
        panel = EvTvVersionPickerModal(
          versions: d.versions,
          activeVersionId: _activeVersion?.id,
          defaultRule: _prefs.defaultVersionRule,
          onActivity: act,
          onPick: (v) {
            setState(() {
              _selectedVersionId = v.id;
              _quality = v.toQuality();
            });
            final data = _scope?.services.data;
            if (data != null) {
              unawaited(data.rememberMediaVersion(widget.itemId, v));
            }
            _closeModal();
          },
          onOpenRuleSettings: () {
            _closeModal(restoreFocus: false);
            _scope?.nav.push(const EvTvSettingsRoute(initialSection: 'play'));
          },
          onDismiss: _closeModal,
        );
      case _DetailModal.subtitle:
        panel = EvTvSubtitlePickerModal(
          options: buildTvDetailSubtitleOptions(
            streams: _effectiveStreams,
            embeddedLanguages: _effectiveEmbeddedSubLangs,
            hasAiReady: _subtitleAvail?.hasAiChinese == true,
          ),
          selection: _subtitleSelection,
          isMovie: _isMovie,
          onActivity: act,
          onPick: (o) {
            setState(() {
              _subtitleSelection = o.isAuto
                  ? const TvDetailSubtitleSelection.auto()
                  : o.isAi
                  ? const TvDetailSubtitleSelection.ai()
                  : o.isOff
                  ? const TvDetailSubtitleSelection.off()
                  : TvDetailSubtitleSelection.track(streamIndex: o.streamIndex, chipLabel: o.chipLabel);
            });
            _closeModal();
          },
          onStartAi: _isMovie
              ? () {
                  _closeModal(restoreFocus: false);
                  unawaited(_playPrimary(startAiSubtitle: true));
                }
              : null,
          onSearchOnline: () {
            _closeModal(restoreFocus: false);
            unawaited(_playPrimary(openSubtitleSearch: true));
          },
          onDismiss: _closeModal,
        );
      case _DetailModal.aiQuote:
        panel = EvTvSeasonAiQuoteModal(
          seriesTitle: d.card.title,
          quote: _activeQuote!,
          submitting: _submittingSeasonAi,
          errorText: _quoteSubmitError,
          onActivity: act,
          onConfirm: () => unawaited(_confirmSeasonAiQuote()),
          onDismiss: _closeModal,
        );
      case _DetailModal.aiQueue:
        final job = _activeSeasonJob;
        if (job == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _closeModal());
          return const SizedBox.shrink();
        }
        panel = EvTvSeasonAiQueueModal(
          job: job,
          onActivity: act,
          onCancelJob: (jobId) async {
            await _scope?.services.subtitles?.cancelJob(jobId);
          },
          onDismiss: _closeModal,
        );
      case _DetailModal.aiUnsupported:
        panel = EvTvSeasonAiUnsupportedModal(
          onActivity: act,
          onDismiss: _closeModal,
        );
      case _DetailModal.epInfo:
        final ep = _modalEpisode!;
        final epSub = _epSubSelections[ep.card.id] ?? const TvDetailSubtitleSelection.auto();
        panel = EvTvEpisodeInfoModal(
          episode: ep,
          seasonLabel: _curSeason != null ? formatTvSeasonLabel(_curSeason!, _seasonIdx) : '',
          watched: _isEpisodeWatched(ep),
          subtitleLabel: epSub.chipLabel,
          onActivity: act,
          onPlay: () {
            _closeModal(restoreFocus: false);
            unawaited(_playEpisode(ep));
          },
          onToggleWatched: () => unawaited(_toggleEpisodeWatched(ep)),
          onOpenSubtitles: () => setState(() => _openModal = _DetailModal.epSubtitle),
          onDismiss: _closeModal,
        );
      case _DetailModal.epSubtitle:
        final ep = _modalEpisode!;
        final epSub = _epSubSelections[ep.card.id] ?? const TvDetailSubtitleSelection.auto();
        panel = EvTvSubtitlePickerModal(
          options: buildTvDetailSubtitleOptions(
            streams: _effectiveStreams,
            embeddedLanguages: _effectiveEmbeddedSubLangs,
          ),
          selection: epSub,
          isMovie: false,
          isEpisodeScoped: true,
          onActivity: act,
          onPick: (o) {
            setState(() {
              _epSubSelections[ep.card.id] = o.isAuto
                  ? const TvDetailSubtitleSelection.auto()
                  : o.isOff
                  ? const TvDetailSubtitleSelection.off()
                  : TvDetailSubtitleSelection.track(streamIndex: o.streamIndex, chipLabel: o.chipLabel);
              _openModal = _DetailModal.epInfo;
            });
          },
          onSearchOnline: () {
            _closeModal(restoreFocus: false);
            unawaited(_playEpisode(ep, openSubtitleSearch: true));
          },
          onDismiss: () {
            if (_modalEpOpener != null) {
              setState(() => _openModal = _DetailModal.epInfo);
            } else {
              _closeModal();
            }
          },
        );
    }

    return Stack(
      key: Key('ev_tv_detail_modal_${kind.name}'),
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _closeModal,
          child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.52)),
        ),
        Align(alignment: Alignment.center, child: panel),
      ],
    );
  }
}
