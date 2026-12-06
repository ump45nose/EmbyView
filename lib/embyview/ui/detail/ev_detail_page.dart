import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_episodes.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_hero.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_popovers.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_sections.dart';
import 'package:moonfin/embyview/ui/detail/ev_theme_capsule.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_popover.dart';
import 'package:moonfin/embyview/ui/kit.dart';

export 'ev_episode_card.dart';

/// Complete EmbyView movie & series detail page implementing v2 specification:
/// - Series exposes episode strip on first screen; movie exposes franchise strip.
/// - Compact theme capsule integrated into [EvTopBar] rightActions.
/// - Pre-play subtitle picker, episode info popover, AI progress + confirm popover,
///   season error retry card, and unwatched hover backdrop spoiler blur.
class EvDetailPage extends StatefulWidget {
  const EvDetailPage({
    super.key,
    required this.itemId,
    this.enableAnimations = true,
    this.openVersionPopoverOnMount = false,
    this.onOpenItem,
    this.onOpenCollection,
    this.onOpenPerson,
    this.onOpenWall,
    this.onOpenExternalUrl,
    this.onOpenPlaySettings,
    this.onPlayTarget,
  });

  final String itemId;
  final bool enableAnimations;
  final bool openVersionPopoverOnMount;
  final ValueChanged<String>? onOpenItem;
  final ValueChanged<String>? onOpenCollection;
  final void Function(String personId, {String? name, String? roleHint, MediaCard? sourceItem})? onOpenPerson;
  final void Function(WallQuery query, {String? title})? onOpenWall;
  final FutureOr<void> Function(Uri url)? onOpenExternalUrl;
  final VoidCallback? onOpenPlaySettings;
  final void Function(PlayTarget target, CardArtwork art, Rect? origin)? onPlayTarget;

  @override
  State<EvDetailPage> createState() => _EvDetailPageState();
}

class _EvDetailPageState extends State<EvDetailPage> {
  final _scroll = ScrollController();
  final _versionBtnKey = GlobalKey();
  final _subtitleBtnKey = GlobalKey();
  EvScope? _scope;
  StreamSubscription<EvPlaybackEnded>? _playbackEndedSub;
  Immersion? _attachedImmersion;
  EmbyViewData? _attachedData;
  String? _attachedSessionId, _subError, _actionError, _hoveredEpId;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<List<SeasonJob>>? _jobsSub;

  LocalPreferences _prefs = const LocalPreferences();
  int _playbackRefreshToken = 0;
  int _loadToken = 0, _seasonIdx = 0, _bdIdx = 0, _stillIdx = 0, _cdSec = 0, _cdTotal = 0;
  bool _loading = true, _loadingEps = false, _quoting = false, _trailerLive = false, _stillLive = false, _trailerStarting = false;
  bool _epHovering = false, _themeStarted = false, _ownsChrome = false;
  bool _favorite = false, _played = false, _savingFavorite = false, _savingPlayed = false;

  // Popover states
  bool _versionPopoverOpen = false;
  bool _didAutoOpenVersionPopover = false;
  Rect? _versionAnchorRect;
  String? _selectedVersionId;

  bool _subtitlePopoverOpen = false;
  Rect? _subtitleAnchorRect;
  String? _subtitleTargetEpisodeId;
  DetailSubtitleSelection _subtitleSelection = const DetailSubtitleSelection.auto();
  final Map<String, DetailSubtitleSelection> _subtitleSelectionByEpisode = {};

  EpisodeCard? _epInfoCard;
  MediaDetail? _epInfoDetail;
  Rect? _epInfoAnchorRect;
  bool _epInfoPlayedBusy = false;
  int _epInfoLoadToken = 0;

  Rect? _aiPopoverAnchorRect;

  Object? _error;

  MediaDetail? _detail;
  MediaDetail? _sampleEpisodeDetail;
  MediaQuality? _quality;
  SubtitleAvailability? _itemAvail;
  ThemeMedia _themeMedia = const ThemeMedia();
  List<PersonCredit> _people = const [];
  List<MediaCard> _similar = const [];
  List<SafeEpisodeStill> _safeStills = const [];
  List<SeasonSummary> _seasons = const [];
  List<SeasonJob> _jobs = const [];
  final Map<String, SeasonEpisodes> _epCache = {};
  final Map<String, String> _epErrors = {};
  final Map<String, SubtitleAvailability> _epAvail = {};
  final Set<String> _doneJobEpIds = {};
  Timer? _bdT, _cdT, _stillT, _epT, _actionErrT;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context);
    final changed = _scope == null || !identical(_attachedData, scope.services.data) || _attachedSessionId != scope.services.sessionId;
    if (!identical(_scope?.shell, scope.shell)) {
      unawaited(_playbackEndedSub?.cancel());
      _playbackEndedSub = scope.shell.playbackEnded.listen((event) {
        final services = _scope?.services;
        if (!mounted || services == null || !event.matches(services)) return;
        unawaited(_refreshPlaybackProgress(event));
      });
    }
    _scope = scope;
    if (!changed) return;
    _attachedData = scope.services.data;
    _attachedSessionId = scope.services.sessionId;
    _attachServices(scope);
    _ownsChrome = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scope.shell.updateChrome(hideTabs: false, hideAvatar: false, showBack: true, clearTitlePlate: true, rightActions: const [], topFade: 0, scrolled: false);
      scope.stage..setMode(EvStageMode.detail, detailNoBlur: false)..setScrollProgress(0)..setVeilLifted(false)..clearPreviewBackdrop();
    });
    unawaited(_loadAll());
  }

  @override
  void didUpdateWidget(EvDetailPage old) {
    super.didUpdateWidget(old);
    if (old.itemId == widget.itemId) return;
    _stopTimers(stopMedia: true);
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
    unawaited(_loadAll());
  }

  void _attachServices(EvScope scope) {
    _attachedImmersion?.removeListener(_onImmersionChanged);
    _attachedImmersion = scope.immersion..addListener(_onImmersionChanged);
    unawaited(_prefsSub?.cancel());
    unawaited(_jobsSub?.cancel());
    _prefs = scope.services.preferences.current;
    _prefsSub = scope.services.preferences.changes.listen((next) {
      if (!mounted) return;
      final prev = _prefs;
      _prefs = next;
      if (prev.detailTrailerDelay != next.detailTrailerDelay) _resetCountdown();
      if (!prev.themeMusic && next.themeMusic && _themeMedia.songs.isNotEmpty) _startThemeIfEnabled();
      if (prev.themeMusic && !next.themeMusic) {
        _themeStarted = false;
        unawaited(_scope?.immersion.stopTheme());
        _syncTopBarThemeCapsule();
      }
      setState(() {});
    });
    final subs = scope.services.subtitles;
    _jobsSub = subs?.jobs.listen((jobs) {
      if (!mounted) return;
      final done = <String>[];
      for (final j in jobs) {
        if (j.seriesId != widget.itemId) continue;
        for (final ep in j.episodes) {
          if (ep.state == EpisodeJobState.completed && _doneJobEpIds.add(ep.episodeId)) done.add(ep.episodeId);
        }
      }
      setState(() => _jobs = jobs);
      for (final id in done) {
        unawaited(_loadEpAvail(id, force: true));
      }
    });
    if (subs == null) _jobs = const [];
  }

  void _syncTopBarThemeCapsule() {
    final scope = _scope, d = _detail;
    if (scope == null || !_ownsChrome) return;
    final showTheme = d != null && _themeStarted && _themeMedia.songs.isNotEmpty && _prefs.themeMusic;
    final actions = showTheme
        ? <Widget>[
            ListenableBuilder(
              key: const Key('ev_detail_theme_topbar_slot'),
              listenable: scope.immersion,
              builder: (_, _) {
                final snap = scope.immersion.snapshot;
                if (snap.theme == PreviewState.failed) return const SizedBox.shrink();
                return EvThemeCapsule(
                  title: d.card.title,
                  snapshot: snap,
                  enableAnimations: widget.enableAnimations,
                  onToggleMute: () => unawaited(scope.immersion.setThemeMuted(!snap.themeMuted)),
                );
              },
            ),
          ]
        : const <Widget>[];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_ownsChrome) return;
      try {
        scope.shell.updateChrome(rightActions: actions);
      } catch (_) {}
    });
  }

  List<ArtworkRef> get _backdrops => _detail?.card.art.backdrops ?? const [];
  ArtworkPlan _bdPlan(int i) {
    final d = _detail;
    if (d == null) return const ArtworkPlan();
    return _backdrops.isEmpty
        ? d.card.art.stage
        : ArtworkPlan(layers: [ArtworkLayer(source: _backdrops[i.clamp(0, _backdrops.length - 1)], fit: ArtworkFit.cover)], fallbackTitle: d.card.title);
  }

  Future<void> _refreshPlaybackProgress(EvPlaybackEnded event) async {
    final data = _attachedData, id = widget.itemId, token = _loadToken;
    final current = _detail;
    if (data == null) return;
    if (!event.targets.any((target) =>
        target.itemId == id ||
        target.seriesId == id ||
        target.itemId == current?.playTarget?.itemId ||
        (current?.collectionItems.any((card) => card.id == target.itemId) ?? false))) {
      return;
    }
    if (current == null) {
      await _loadAll();
      return;
    }

    final refresh = ++_playbackRefreshToken;
    bool isCurrent() => mounted && token == _loadToken && refresh == _playbackRefreshToken;
    final updated = await _safe<MediaDetail?>(() => data.detail(id), null);
    if (!isCurrent()) return;
    if (updated != null) {
      setState(() {
        _detail = updated;
        if (!_savingPlayed) _played = updated.card.played == true;
      });
    }
    if (current.card.kind == MediaKind.series) {
      final seasons = await _safe(() => data.seasons(id), _seasons);
      if (!isCurrent()) return;
      final cachedIds = {..._epCache.keys, if (_curSeason != null) _curSeason!.id};
      final refreshed = await Future.wait([
        for (final season in seasons.where((s) => cachedIds.contains(s.id)))
          _safe<SeasonEpisodes?>(() => data.episodes(id, season.id), null),
      ]);
      if (!isCurrent()) return;
      setState(() {
        final selectedId = _curSeason?.id;
        _seasons = seasons;
        for (final episodes in refreshed.whereType<SeasonEpisodes>()) {
          _epCache[episodes.season.id] = episodes;
          _epErrors.remove(episodes.season.id);
        }
        final index = seasons.indexWhere((s) => s.id == selectedId);
        _seasonIdx = index >= 0 ? index : 0;
      });
    }
  }

  Future<void> _loadAll() async {
    final scope = _scope, data = scope?.services.data, id = widget.itemId, token = ++_loadToken;
    _stopTimers(stopMedia: false);
    _detail = null;
    _sampleEpisodeDetail = null;
    _quality = null;
    _itemAvail = null;
    _subError = null;
    _actionError = null;
    _favorite = false;
    _played = false;
    _savingFavorite = false;
    _savingPlayed = false;
    _versionPopoverOpen = false;
    _versionAnchorRect = null;
    _selectedVersionId = null;
    _subtitlePopoverOpen = false;
    _subtitleAnchorRect = null;
    _subtitleTargetEpisodeId = null;
    _subtitleSelection = const DetailSubtitleSelection.auto();
    _subtitleSelectionByEpisode.clear();
    _epInfoCard = null;
    _epInfoDetail = null;
    _epInfoAnchorRect = null;
    _aiPopoverAnchorRect = null;
    _people = const [];
    _similar = const [];
    _themeMedia = const ThemeMedia();
    _safeStills = const [];
    _seasons = const [];
    _epCache.clear();
    _epErrors.clear();
    _epAvail.clear();
    _doneJobEpIds.clear();
    _seasonIdx = _bdIdx = 0;
    _themeStarted = false;
    _syncTopBarThemeCapsule();

    if (scope == null || data == null) {
      if (mounted) setState(() { _loading = false; _error = null; });
      return;
    }
    if (mounted) setState(() { _loading = true; _error = null; });

    final detailF = data.detail(id),
        peopleF = _safe(() => data.people(id), const <PersonCredit>[]),
        simF = _safe(() => data.similar(id, limit: 16), const <MediaCard>[]),
        themeF = _safe(() => data.themeMedia(id), const ThemeMedia()),
        qualF = _safe<MediaQuality?>(() => data.quality(id), null);

    late final MediaDetail detail;
    try {
      detail = await detailF;
    } catch (e) {
      if (mounted && token == _loadToken) setState(() { _error = e; _loading = false; });
      return;
    }
    if (!mounted || token != _loadToken) return;

    final isSeries = detail.card.kind == MediaKind.series;
    final initialVersion = _resolveActiveVersion(detail, null);
    if (scope.services.playback != null) {
      unawaited(_safe(() => scope.services.playback!.prepare(id, mediaSourceId: initialVersion?.id), null));
    }
    setState(() {
      _detail = detail;
      _quality = initialVersion?.toQuality() ?? detail.card.quality;
      _favorite = detail.card.favorite == true;
      _played = detail.card.played == true;
      _loading = false;
      _error = null;
      _loadingEps = isSeries;
    });
    if (widget.openVersionPopoverOnMount && !_didAutoOpenVersionPopover && detail.versions.length > 1) {
      _didAutoOpenVersionPopover = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || token != _loadToken) return;
        final box = _versionBtnKey.currentContext?.findRenderObject() as RenderBox?;
        final s = EvScale.of(context);
        final rect = box != null && box.hasSize
            ? (box.localToGlobal(Offset.zero) & box.size)
            : Rect.fromLTWH(s.gutter + s.rem(8), s.vh(68), s.rem(14), s.rem(3.0));
        setState(() {
          _versionAnchorRect = rect;
          _versionPopoverOpen = true;
        });
      });
    }
    scope.stage
      ..setMode(EvStageMode.detail, detailNoBlur: isSeries)
      ..setScrollProgress(0)
      ..setVeilLifted(false)
      ..clearPreviewBackdrop()
      ..setBaseBackdrop(_bdPlan(0));
    _startBdRotation();

    if (scope.services.subtitles != null) {
      unawaited(_safe<SubtitleAvailability?>(() => scope.services.subtitles!.availability(id), null).then((av) {
        if (mounted && token == _loadToken && av != null) setState(() => _itemAvail = av);
      }));
    }

    final (people, sim, tm, qual) = await (peopleF, simF, themeF, qualF).wait;
    if (!mounted || token != _loadToken) return;
    setState(() {
      _people = people;
      _similar = sim;
      _themeMedia = tm;
      _quality = _mergeQuality(_detail?.card.quality, qual);
    });
    _startThemeIfEnabled();

    if (isSeries) await _loadSeries(data, id, token);
    if (mounted && token == _loadToken) _resetCountdown();
  }

  Future<void> _loadSeries(EmbyViewData data, String seriesId, int token) async {
    final (seasons, stills) = await (
      _safe(() => data.seasons(seriesId), const <SeasonSummary>[]),
      _safe(() => data.safeEpisodeStills(seriesId), const <SafeEpisodeStill>[]),
    ).wait;
    if (!mounted || token != _loadToken) return;
    setState(() {
      _seasons = seasons;
      _safeStills = stills;
    });
    if (seasons.isEmpty) {
      setState(() => _loadingEps = false);
      return;
    }

    // Prefer the season containing server next-up / resume target if known.
    final targetSeasonId = _detail?.resume?.target.seasonId ?? _detail?.playTarget?.seasonId;
    var chosen = targetSeasonId != null ? seasons.indexWhere((s) => s.id == targetSeasonId) : -1;

    if (chosen >= 0) {
      await _fetchSeasonEpisodes(data, seriesId, seasons[chosen].id, token);
      if (!mounted || token != _loadToken) return;
      // Also opportunistically fetch prior seasons in background for season tab progress.
      for (var i = 0; i < chosen; i++) {
        unawaited(_fetchSeasonEpisodes(data, seriesId, seasons[i].id, token, silent: true));
      }
    } else {
      chosen = 0;
      for (var i = 0; i < seasons.length; i++) {
        final se = await _fetchSeasonEpisodes(data, seriesId, seasons[i].id, token);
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
    _querySeasonAvail();
    final sampleEpId = _resolveNextUpInfo().episode?.card.id ??
        _detail?.resume?.target.itemId ??
        _detail?.playTarget?.itemId;
    unawaited(_loadSampleEpisodeDetail(data, sampleEpId, token));
  }

  Future<void> _loadSampleEpisodeDetail(EmbyViewData data, String? epId, int token) async {
    if (epId == null || epId.isEmpty) return;
    final epDetail = await _safe<MediaDetail?>(() => data.detail(epId), null);
    if (!mounted || token != _loadToken || epDetail == null) return;
    setState(() => _sampleEpisodeDetail = epDetail);
  }

  Future<SeasonEpisodes?> _fetchSeasonEpisodes(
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
      if (!mounted || token != _loadToken) return null;
      if (!silent) {
        _epErrors[seasonId] = e is EmbyViewFailure ? e.reason : '$e';
      }
      return null;
    }
  }

  Future<void> _selectSeason(int idx) async {
    if (idx < 0 || idx >= _seasons.length || idx == _seasonIdx) return;
    setState(() {
      _seasonIdx = idx;
      _subError = null;
      _aiPopoverAnchorRect = null;
      _epInfoCard = null;
    });
    final s = _seasons[idx];
    if (_epCache.containsKey(s.id)) {
      _querySeasonAvail();
      return;
    }
    final data = _scope?.services.data;
    if (data == null) return;
    final token = _loadToken;
    setState(() {
      _loadingEps = true;
      _epErrors.remove(s.id);
    });
    await _fetchSeasonEpisodes(data, widget.itemId, s.id, token);
    if (!mounted || token != _loadToken) return;
    setState(() => _loadingEps = false);
    _querySeasonAvail();
  }

  Future<void> _retrySeason() async {
    final s = _curSeason;
    final data = _scope?.services.data;
    if (s == null || data == null) return;
    final token = _loadToken;
    setState(() {
      _loadingEps = true;
      _epErrors.remove(s.id);
    });
    await _fetchSeasonEpisodes(data, widget.itemId, s.id, token);
    if (!mounted || token != _loadToken) return;
    setState(() => _loadingEps = false);
    _querySeasonAvail();
  }

  SeasonSummary? get _curSeason => _seasons.isNotEmpty ? _seasons[_seasonIdx.clamp(0, _seasons.length - 1)] : null;
  SeasonEpisodes? get _curEps => _curSeason == null ? null : _epCache[_curSeason!.id];
  SeasonJob? get _curJob {
    final s = _curSeason;
    if (s == null) return null;
    SeasonJob? last;
    for (final j in _jobs) {
      if (j.seriesId == widget.itemId && j.seasonId == s.id) {
        if (EvDetailEpisodesSection.isJobActive(j)) return j;
        last = j;
      }
    }
    return last;
  }

  ({EpisodeCard? episode, int? seasonNumber, String? code}) _resolveNextUpInfo() {
    final d = _detail;
    if (d == null || d.card.kind != MediaKind.series) {
      return (episode: null, seasonNumber: null, code: null);
    }
    final targetId = d.resume?.target.itemId ?? d.playTarget?.itemId;
    EpisodeCard? foundEp;
    int? foundSeasonNum;

    if (targetId != null && targetId.isNotEmpty) {
      for (final entry in _epCache.entries) {
        final hit = entry.value.episodes.where((e) => e.card.id == targetId).firstOrNull;
        if (hit != null) {
          foundEp = hit;
          foundSeasonNum = entry.value.season.number ?? hit.card.seasonNumber;
          break;
        }
      }
    }

    if (foundEp == null && _curEps != null && _curEps!.episodes.isNotEmpty) {
      final eps = _curEps!.episodes;
      foundEp = eps.where((e) => (e.resumePosition ?? Duration.zero) > Duration.zero && e.played != true).firstOrNull ??
          eps.where((e) => e.played != true).firstOrNull ??
          eps.first;
      foundSeasonNum = _curEps!.season.number ?? foundEp.card.seasonNumber;
    }

    final sn = foundSeasonNum ?? d.resume?.card.seasonNumber;
    final en = d.resume?.target.episodeNumber ?? d.playTarget?.episodeNumber ?? foundEp?.episodeNumber;
    final code = (sn != null && en != null)
        ? 'S${sn.toString().padLeft(2, '0')}E${en.toString().padLeft(2, '0')}'
        : null;
    return (episode: foundEp, seasonNumber: sn, code: code);
  }

  void _querySeasonAvail() {
    if (_scope?.services.subtitles == null || _curEps == null) return;
    for (final ep in _curEps!.episodes) {
      unawaited(_loadEpAvail(ep.card.id));
    }
  }

  Future<void> _loadEpAvail(String epId, {bool force = false}) async {
    final subs = _scope?.services.subtitles;
    if (subs == null || (!force && _epAvail.containsKey(epId))) return;
    final token = _loadToken;
    try {
      final av = await subs.availability(epId);
      if (mounted && token == _loadToken) setState(() => _epAvail[epId] = av);
    } catch (_) {}
  }

  Future<void> _requestQuote() async {
    final subs = _scope?.services.subtitles, s = _curSeason;
    if (subs == null || s == null || _quoting) return;
    setState(() {
      _quoting = true;
      _subError = null;
    });
    final token = _loadToken;
    try {
      final q = await subs.quoteSeason(widget.itemId, s.id);
      if (!mounted || token != _loadToken) return;
      setState(() => _quoting = false);
      await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭费用估算',
        transitionDuration: EvDurations.fast,
        barrierColor: EvTheme.of(context).isPaper
            ? const Color.fromRGBO(250, 249, 245, 0.65)
            : const Color.fromRGBO(0, 0, 0, 0.55),
        pageBuilder: (_, _, _) => EvSeasonQuoteDialog(quote: q, onConfirm: (quote) async { await subs.queueSeason(quote); }),
      );
    } catch (e) {
      if (mounted && token == _loadToken) {
        setState(() {
          _quoting = false;
          _subError = e is EmbyViewFailure ? e.reason : '暂时无法估算整季费用：$e';
        });
      }
    }
  }

  Future<void> _cancelJob(String jobId, {String? epId}) async {
    try {
      await _scope?.services.subtitles?.cancelJob(jobId, episodeId: epId);
    } catch (e) {
      if (mounted) setState(() => _subError = e is EmbyViewFailure ? e.reason : '取消失败：$e');
    }
  }

  void _startThemeIfEnabled() {
    if (_themeMedia.songs.isEmpty || !_prefs.themeMusic || _scope == null) return;
    _themeStarted = true;
    unawaited(_scope!.immersion.playTheme(_themeMedia.songs.first));
    _syncTopBarThemeCapsule();
  }

  void _startBdRotation() {
    _bdT?.cancel();
    if (_backdrops.length < 2) return;
    _bdT = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted || _trailerLive || _epHovering || _backdrops.length < 2) return;
      setState(() => _bdIdx = (_bdIdx + 1) % _backdrops.length);
      _scope?.stage.setBaseBackdrop(_bdPlan(_bdIdx));
    });
  }

  void _selectBd(int i) {
    if (i < 0 || i >= _backdrops.length) return;
    if (_trailerLive) _stopLive();
    setState(() => _bdIdx = i);
    _scope?.stage.setBaseBackdrop(_bdPlan(i));
    _startBdRotation();
  }

  bool get _hasTrailer => _themeMedia.trailer != null;
  bool get _hasSafeStills => !_hasTrailer && _detail?.card.kind == MediaKind.series && _safeStills.length >= 3;
  bool get _canTrailer => (_prefs.detailTrailerDelay ?? Duration.zero) > Duration.zero && (_hasTrailer || _hasSafeStills);

  void _resetCountdown() {
    _cdT?.cancel();
    _cdT = null;
    if (_trailerLive) _stopLive(restartCountdown: false);
    final delay = _prefs.detailTrailerDelay;
    if (!_canTrailer || delay == null) {
      if (mounted) setState(() { _cdSec = _cdTotal = 0; });
      return;
    }
    final total = math.max(1, delay.inSeconds);
    if (mounted) setState(() { _cdTotal = _cdSec = total; });
    _cdT = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _trailerLive || _epHovering || (_scope?.immersion.isPlayerActive ?? false)) return;
      if (_scroll.hasClients && _scroll.position.pixels > (_scroll.position.hasViewportDimension ? _scroll.position.viewportDimension : 900.0) * 0.3) return;
      if (_cdSec <= 1) {
        _startLive();
      } else {
        setState(() => _cdSec--);
      }
    });
  }

  void _startLive() {
    if (!_canTrailer) return;
    _cdT?.cancel();
    _cdT = null;
    if (_hasTrailer) {
      final token = _loadToken;
      setState(() {
        _trailerLive = true;
        _stillLive = false;
        _trailerStarting = true;
        _cdSec = 0;
      });
      unawaited((_scope?.immersion.showMutedVideo(_themeMedia.trailer, label: '预告片 · 静音') ?? Future<void>.value()).whenComplete(() {
        _trailerStarting = false;
        if (mounted && token == _loadToken) _onImmersionChanged();
      }));
      return;
    }
    _stillIdx = 0;
    setState(() {
      _trailerLive = _stillLive = true;
      _cdSec = 0;
    });
    void show() => _scope?.stage.setBaseBackdrop(
      ArtworkPlan(
        layers: [ArtworkLayer(source: _safeStills[_stillIdx % _safeStills.length].image, fit: ArtworkFit.cover)],
        fallbackTitle: _detail?.card.title ?? '',
      ),
    );
    show();
    _stillT?.cancel();
    _stillT = Timer.periodic(const Duration(milliseconds: 3200), (_) {
      if (!mounted || !_stillLive || _safeStills.isEmpty) return;
      setState(() => _stillIdx = (_stillIdx + 1) % _safeStills.length);
      show();
    });
  }

  String _safeStillLabel() {
    if (_safeStills.isEmpty) return '正片片段';
    final still = _safeStills[_stillIdx % _safeStills.length];
    final sn = still.seasonNumber, ep = still.episodeNumber;
    if (sn != null && ep != null) return '正片片段 · 第 $sn 季 第 $ep 集';
    final rawName = still.seasonName?.trim();
    if (rawName != null && rawName.isNotEmpty && ep != null) {
      return '正片片段 · ${EvDetailEpisodesSection.formatSeasonName(SeasonSummary(id: '', name: rawName, total: 0))} 第 $ep 集';
    }
    if (ep != null) return '正片片段 · 第 $ep 集';
    return '正片片段';
  }

  void _stopLive({bool restartCountdown = true}) {
    _stillT?.cancel();
    _stillT = null;
    final wasLive = _trailerLive, wasStill = _stillLive;
    _trailerLive = _stillLive = _trailerStarting = false;
    if (wasLive) {
      if (!wasStill) unawaited(_scope?.immersion.stopVideo());
      _scope?.stage.setBaseBackdrop(_bdPlan(_bdIdx));
    }
    if (restartCountdown) {
      _resetCountdown();
    } else if (wasLive && mounted) {
      setState(() {});
    }
  }

  void _onImmersionChanged() {
    if (!mounted || !_trailerLive || _stillLive || _trailerStarting) return;
    final im = _scope?.immersion;
    if (im != null && (!im.isVideoVisible || im.snapshot.video == PreviewState.idle || im.snapshot.video == PreviewState.failed)) {
      _stopLive();
    }
  }

  void _onScroll() {
    final s = _scope;
    if (s == null || !_scroll.hasClients) return;
    final p = _scroll.position, vh = p.hasViewportDimension && p.viewportDimension > 0 ? p.viewportDimension : 900.0;
    s.shell.setScrollOffset(p.pixels);
    s.stage.setScrollProgress((p.pixels / (vh * 0.6)).clamp(0.0, 1.0));
  }

  void _onEpHover(EpisodeCard ep, bool active) {
    _epT?.cancel();
    _epT = null;
    if (active) {
      _hoveredEpId = ep.card.id;
      _epT = Timer(const Duration(milliseconds: 100), () {
        if (!mounted || _hoveredEpId != ep.card.id) return;
        _epHovering = true;
        if (_trailerLive) _stopLive();
        final st = _scope?.stage;
        if (st != null) {
          final isUnwatched = ep.played != true && (ep.resumePosition ?? Duration.zero) <= Duration.zero;
          final plan = ep.still.layers.isNotEmpty
              ? ArtworkPlan(layers: [ArtworkLayer(source: ep.still.layers.first.source, fit: ArtworkFit.cover)], fallbackTitle: ep.card.title)
              : _bdPlan(_bdIdx);
          st
            ..setDetailNoBlur(true)
            ..setVeilLifted(true)
            ..setPreviewBackdrop(plan, blurred: isUnwatched);
        }
      });
    } else if (_hoveredEpId == ep.card.id) {
      _hoveredEpId = null;
      _epT = Timer(const Duration(milliseconds: 600), () {
        if (!mounted || _hoveredEpId != null) return;
        _epHovering = false;
        final st = _scope?.stage;
        if (st != null) {
          st
            ..setVeilLifted(false)
            ..clearPreviewBackdrop();
        }
      });
    }
  }

  PlayTarget _applySubtitleSelection(
    PlayTarget base, {
    bool startAiSubtitle = false,
    bool openSubtitleSearch = false,
  }) {
    final sel = _subtitleSelectionByEpisode[base.itemId] ?? _subtitleSelection;
    return PlayTarget(
      itemId: base.itemId,
      startAt: base.startAt,
      seriesId: base.seriesId,
      seasonId: base.seasonId,
      episodeNumber: base.episodeNumber,
      mediaSourceId: base.mediaSourceId,
      queueItemIds: base.queueItemIds,
      preferredSubtitleStreamIndex: sel.mode == DetailSubtitleMode.track ? sel.streamIndex : null,
      preferredSubtitleOff: sel.mode == DetailSubtitleMode.off,
      startAiSubtitle: startAiSubtitle || base.startAiSubtitle,
      openSubtitleSearch: openSubtitleSearch || base.openSubtitleSearch,
    );
  }

  void _playTarget(
    PlayTarget target,
    CardArtwork art,
    Rect? origin, {
    bool startAiSubtitle = false,
    bool openSubtitleSearch = false,
  }) {
    _stopLive();
    final im = _scope?.immersion;
    if (im != null) {
      unawaited(im.stopTheme());
      unawaited(im.stopVideo());
    }
    final resolved = _applySubtitleSelection(
      target,
      startAiSubtitle: startAiSubtitle,
      openSubtitleSearch: openSubtitleSearch,
    );
    if (widget.onPlayTarget != null) {
      widget.onPlayTarget!(resolved, art, origin);
      return;
    }
    unawaited(EvPlayer.open(context, resolved, origin: origin, art: art));
  }

  void _openPlayerFromSubtitlePopover({bool startAi = false, bool openSearch = false}) {
    final d = _detail;
    if (d == null) return;
    final epId = _subtitleTargetEpisodeId;
    setState(() {
      _subtitlePopoverOpen = false;
      _subtitleTargetEpisodeId = null;
    });
    if (epId != null && _epInfoCard != null && _epInfoCard!.card.id == epId) {
      final ep = _epInfoCard!;
      setState(() => _epInfoCard = null);
      _playTarget(
        PlayTarget(
          itemId: ep.card.id,
          startAt: ep.resumePosition,
          seriesId: widget.itemId,
          seasonId: _curSeason?.id,
          episodeNumber: ep.episodeNumber,
        ),
        ep.card.art,
        null,
        startAiSubtitle: startAi,
        openSubtitleSearch: openSearch,
      );
      return;
    }
    final nextInfo = _resolveNextUpInfo();
    final base = d.resume?.target ??
        d.playTarget ??
        (nextInfo.episode != null
            ? PlayTarget(
                itemId: nextInfo.episode!.card.id,
                startAt: nextInfo.episode!.resumePosition,
                seriesId: d.card.id,
                seasonId: _curSeason?.id,
                episodeNumber: nextInfo.episode!.episodeNumber,
              )
            : PlayTarget(itemId: d.card.id, mediaSourceId: _activeVersion?.id));
    _playTarget(base, d.card.art, null, startAiSubtitle: startAi, openSubtitleSearch: openSearch);
  }

  void _openSubtitlePopover(Rect anchorRect, {String? episodeId}) {
    setState(() {
      _versionPopoverOpen = false;
      _aiPopoverAnchorRect = null;
      _subtitleAnchorRect = anchorRect;
      _subtitleTargetEpisodeId = episodeId;
      _subtitlePopoverOpen = true;
    });
  }

  void _openEpisodeInfo(EpisodeCard ep, Rect anchorRect) {
    final token = ++_epInfoLoadToken;
    setState(() {
      _versionPopoverOpen = false;
      _subtitlePopoverOpen = false;
      _aiPopoverAnchorRect = null;
      _epInfoCard = ep;
      _epInfoDetail = null;
      _epInfoAnchorRect = anchorRect;
      _epInfoPlayedBusy = false;
    });
    final data = _scope?.services.data;
    if (data != null) {
      unawaited(
        _safe<MediaDetail?>(() => data.detail(ep.card.id), null).then((loaded) {
          if (mounted && token == _epInfoLoadToken && loaded != null) {
            setState(() => _epInfoDetail = loaded);
          }
        }),
      );
    }
  }

  Future<void> _toggleEpisodePlayed(EpisodeCard ep) async {
    final data = _scope?.services.data;
    if (data == null || _epInfoPlayedBusy) return;
    final nextPlayed = ep.played != true;
    setState(() => _epInfoPlayedBusy = true);
    try {
      await data.setPlayed(ep.card.id, nextPlayed);
      if (!mounted) return;
      final updatedCard = EpisodeCard(
        card: ep.card,
        episodeNumber: ep.episodeNumber,
        played: nextPlayed,
        resumePosition: nextPlayed ? null : ep.resumePosition,
        still: ep.still,
      );
      setState(() {
        _epInfoPlayedBusy = false;
        if (_epInfoCard?.card.id == ep.card.id) {
          _epInfoCard = updatedCard;
        }
        final seasonId = _curSeason?.id;
        if (seasonId != null && _epCache.containsKey(seasonId)) {
          final old = _epCache[seasonId]!;
          final newEps = [for (final item in old.episodes) item.card.id == ep.card.id ? updatedCard : item];
          final newPlayedCount = newEps.where((e) => e.played == true).length;
          _epCache[seasonId] = SeasonEpisodes(season: old.season, episodes: newEps, playedCount: newPlayedCount);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _epInfoPlayedBusy = false);
      _showActionError(e is EmbyViewFailure ? e.reason : '更新观看状态失败');
    }
  }

  void _showActionError(String message) {
    _actionErrT?.cancel();
    setState(() => _actionError = message);
    _actionErrT = Timer(const Duration(seconds: 5), () {
      if (mounted && _actionError == message) setState(() => _actionError = null);
    });
  }

  Future<void> _toggleFavorite() async {
    final data = _scope?.services.data, d = _detail;
    if (data == null || d == null || _savingFavorite) return;
    final token = _loadToken, prev = _favorite, next = !prev;
    _actionErrT?.cancel();
    setState(() { _favorite = next; _savingFavorite = true; _actionError = null; });
    try {
      await data.setFavorite(widget.itemId, next);
      if (!mounted || token != _loadToken) return;
      setState(() => _savingFavorite = false);
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() { _favorite = prev; _savingFavorite = false; });
      final reason = e is EmbyViewFailure ? e.reason : '请稍后重试';
      _showActionError(next ? '加入片单失败：$reason' : '移出片单失败：$reason');
    }
  }

  Future<void> _togglePlayed() async {
    final data = _scope?.services.data, d = _detail;
    if (data == null || d == null || _savingPlayed) return;
    final token = _loadToken, prev = _played, next = !prev;
    _actionErrT?.cancel();
    setState(() { _played = next; _savingPlayed = true; _actionError = null; });
    try {
      await data.setPlayed(widget.itemId, next);
      if (!mounted || token != _loadToken) return;
      setState(() => _savingPlayed = false);
      if (d.card.kind == MediaKind.series) {
        await _refreshSeriesAfterPlayed(data, widget.itemId, token);
      }
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() { _played = prev; _savingPlayed = false; });
      final reason = e is EmbyViewFailure ? e.reason : '请稍后重试';
      _showActionError(next ? '标为已看失败：$reason' : '取消已看失败：$reason');
    }
  }

  Future<void> _refreshSeriesAfterPlayed(EmbyViewData data, String seriesId, int token) async {
    final curSeasonId = _curSeason?.id;
    final (seasons, stills) = await (
      _safe(() => data.seasons(seriesId), _seasons),
      _safe(() => data.safeEpisodeStills(seriesId), _safeStills),
    ).wait;
    if (!mounted || token != _loadToken) return;
    _epCache.clear();
    _epErrors.clear();
    var nextIdx = _seasonIdx;
    if (curSeasonId != null) {
      final found = seasons.indexWhere((s) => s.id == curSeasonId);
      if (found >= 0) nextIdx = found;
    }
    if (seasons.isNotEmpty) {
      nextIdx = nextIdx.clamp(0, seasons.length - 1);
      await _fetchSeasonEpisodes(data, seriesId, seasons[nextIdx].id, token);
      if (!mounted || token != _loadToken) return;
    }
    setState(() { _seasons = seasons; _safeStills = stills; _seasonIdx = nextIdx; });
    _querySeasonAvail();
  }

  void _stopTimers({required bool stopMedia}) {
    _bdT?.cancel();
    _cdT?.cancel();
    _stillT?.cancel();
    _epT?.cancel();
    _actionErrT?.cancel();
    _bdT = _cdT = _stillT = _epT = _actionErrT = null;
    _trailerLive = _stillLive = _trailerStarting = _epHovering = false;
    _hoveredEpId = null;
    if (stopMedia) {
      _themeStarted = false;
      unawaited(_scope?.immersion.stopTheme());
      unawaited(_scope?.immersion.stopVideo());
      _syncTopBarThemeCapsule();
    }
  }

  @override
  void dispose() {
    unawaited(_playbackEndedSub?.cancel());
    _attachedImmersion?.removeListener(_onImmersionChanged);
    _attachedImmersion = null;
    unawaited(_prefsSub?.cancel());
    unawaited(_jobsSub?.cancel());
    _stopTimers(stopMedia: false);
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    final scope = _scope, restore = _ownsChrome;
    if (scope != null) {
      unawaited(scope.immersion.stopTheme());
      scheduleMicrotask(() {
        try { unawaited(scope.immersion.stopVideo()); } catch (_) {}
        try { scope.stage..setVeilLifted(false)..clearPreviewBackdrop(); } catch (_) {}
        if (restore) {
          try { scope.shell.updateChrome(hideTabs: false, hideAvatar: false, clearShowBack: true, rightActions: const []); } catch (_) {}
        }
      });
    }
    super.dispose();
  }

  static MediaQuality? _mergeQuality(MediaQuality? base, MediaQuality? fetched) => fetched == null
      ? base
      : base == null
          ? fetched
          : MediaQuality(
              resolution: fetched.resolution ?? base.resolution,
              videoRange: fetched.videoRange ?? base.videoRange,
              audioLabel: fetched.audioLabel ?? base.audioLabel,
              origin: fetched.origin ?? base.origin,
            );

  static Future<T> _safe<T>(Future<T> Function() fn, T fb) async {
    try { return await fn(); } catch (_) { return fb; }
  }

  MediaVersion? _resolveActiveVersion(MediaDetail? d, String? overrideId) {
    if (d == null || d.versions.length <= 1) return null;
    return selectDefaultMediaVersion(
      d.versions,
      ruleName: _prefs.defaultVersionRule.name,
      rememberedId: overrideId ?? d.rememberedVersionId,
      lastTaste: d.lastVersionTaste,
    );
  }

  MediaVersion? get _activeVersion => _resolveActiveVersion(_detail, _selectedVersionId);

  void _toggleVersionPopover(Rect anchorRect) {
    setState(() {
      _subtitlePopoverOpen = false;
      _epInfoCard = null;
      _aiPopoverAnchorRect = null;
      if (_versionPopoverOpen) {
        _versionPopoverOpen = false;
      } else {
        _versionAnchorRect = anchorRect;
        _versionPopoverOpen = true;
      }
    });
  }

  void _selectVersion(MediaVersion version) {
    final data = _scope?.services.data, playback = _scope?.services.playback;
    setState(() {
      _selectedVersionId = version.id;
      _quality = version.toQuality();
      _versionPopoverOpen = false;
    });
    if (data != null) {
      unawaited(_safe(() => data.rememberMediaVersion(widget.itemId, version), null));
    }
    if (playback != null) {
      unawaited(_safe(() => playback.prepare(widget.itemId, mediaSourceId: version.id), null));
    }
  }

  void _openPlaySettings() {
    setState(() => _versionPopoverOpen = false);
    if (widget.onOpenPlaySettings != null) {
      widget.onOpenPlaySettings!();
      return;
    }
    final shell = _scope?.shell;
    if (shell?.onOpenPlaySettings != null) {
      shell!.onOpenPlaySettings!();
    } else {
      shell?.onOpenSettings?.call();
    }
  }

  void _openCollection(String collectionId) {
    if (widget.onOpenCollection != null) {
      widget.onOpenCollection!(collectionId);
      return;
    }
    _scope?.shell.onOpenCollection?.call(collectionId);
  }

  void _openPerson(PersonCredit credit) {
    final source = _detail?.card;
    if (widget.onOpenPerson != null) {
      widget.onOpenPerson!(credit.id, name: credit.name, roleHint: credit.role, sourceItem: source);
      return;
    }
    _scope?.shell.onOpenPerson?.call(credit.id, name: credit.name, roleHint: credit.role, sourceItem: source);
  }

  void _openWall(WallQuery query, {String? title}) {
    if (widget.onOpenWall != null) {
      widget.onOpenWall!(query, title: title);
      return;
    }
    final shell = _scope?.shell;
    if (shell?.onOpenWall != null) {
      shell!.onOpenWall!(query, title: title);
      return;
    }
    shell?.openWall(query, title: title);
  }

  void _openGenre(NamedRef ref) => _openWall(
    (
      scope: WallScope.genre(ref.id, name: ref.name),
      sort: WallSort.title,
      sortOrder: null,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    ),
    title: ref.name,
  );

  void _openStudio(NamedRef ref) => _openWall(
    (
      scope: WallScope.studio(ref.id, name: ref.name),
      sort: WallSort.title,
      sortOrder: null,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    ),
    title: ref.name,
  );

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), d = _detail;
    final activeVer = _activeVersion;
    final curJob = _curJob;
    final activeJob = curJob != null && EvDetailEpisodesSection.isJobActive(curJob) ? curJob : null;
    final subsEnabled = _scope?.services.subtitles != null;

    List<MediaStreamDetail> subtitleStreams() {
      if (_subtitleTargetEpisodeId != null && _epInfoDetail != null) {
        return _epInfoDetail!.streams;
      }
      if (activeVer != null && activeVer.streams.isNotEmpty) {
        return activeVer.streams;
      }
      return d?.streams ?? const [];
    }

    final currentSubSelection = _subtitleTargetEpisodeId != null
        ? (_subtitleSelectionByEpisode[_subtitleTargetEpisodeId!] ?? _subtitleSelection)
        : _subtitleSelection;

    return Stack(
      key: const Key('ev_detail_page'),
      fit: StackFit.expand,
      children: [
        ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: SingleChildScrollView(
            key: const Key('ev_detail_scroller'),
            controller: _scroll,
            child: _buildBody(t, s, d),
          ),
        ),
        if (_stillLive)
          Positioned(
            left: 0,
            right: 0,
            top: s.rem(4.75),
            child: IgnorePointer(
              child: Center(
                child: ClipRRect(
                  key: const Key('ev_detail_safe_still_label'),
                  borderRadius: BorderRadius.circular(999),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: Container(
                      height: s.rem(2),
                      padding: EdgeInsets.symmetric(horizontal: s.rem(0.875)),
                      color: const Color.fromRGBO(0, 0, 0, 0.42),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          EvIcon(EvIcons.film, size: s.rem(0.875), color: const Color(0xFFFFFFFF)),
                          SizedBox(width: s.rem(0.5)),
                          Text(
                            _safeStillLabel(),
                            style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w500, color: const Color(0xFFFFFFFF)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_versionPopoverOpen && d != null && d.versions.length > 1 && activeVer != null && _versionAnchorRect != null)
          Positioned.fill(
            child: EvVersionPopover(
              versions: d.versions,
              activeVersion: activeVer,
              defaultRule: _prefs.defaultVersionRule,
              warnHighBitrate: _prefs.warnHighBitrateOnExternalNetwork,
              anchorRect: _versionAnchorRect!,
              onSelect: _selectVersion,
              onOpenPlaySettings: _openPlaySettings,
              onDismiss: () => setState(() => _versionPopoverOpen = false),
            ),
          ),
        if (_epInfoCard != null && _epInfoAnchorRect != null)
          Positioned.fill(
            child: EvEpisodeInfoPopover(
              episode: _epInfoCard!,
              episodeDetail: _epInfoDetail,
              seasonLabel: _curSeason != null ? EvDetailEpisodesSection.formatSeasonName(_curSeason!) : null,
              availability: _epAvail[_epInfoCard!.card.id],
              anchorRect: _epInfoAnchorRect!,
              playedBusy: _epInfoPlayedBusy,
              onPlay: () {
                final ep = _epInfoCard!;
                setState(() => _epInfoCard = null);
                _playTarget(
                  PlayTarget(
                    itemId: ep.card.id,
                    startAt: ep.resumePosition,
                    seriesId: widget.itemId,
                    seasonId: _curSeason?.id,
                    episodeNumber: ep.episodeNumber,
                  ),
                  ep.card.art,
                  null,
                );
              },
              onTogglePlayed: () => unawaited(_toggleEpisodePlayed(_epInfoCard!)),
              onOpenSubtitlePicker: (rect) => _openSubtitlePopover(rect, episodeId: _epInfoCard!.card.id),
              onDismiss: () => setState(() => _epInfoCard = null),
            ),
          ),
        if (_subtitlePopoverOpen && d != null && _subtitleAnchorRect != null)
          Positioned.fill(
            child: EvDetailSubtitlePopover(
              options: buildDetailSubtitleOptions(
                streams: subtitleStreams(),
                embeddedLanguages: activeVer?.embeddedSubtitleLanguages ?? d.embeddedSubtitleLanguages,
                availability: _subtitleTargetEpisodeId != null ? _epAvail[_subtitleTargetEpisodeId!] : _itemAvail,
              ),
              selection: currentSubSelection,
              anchorRect: _subtitleAnchorRect!,
              isMovie: d.card.kind == MediaKind.movie,
              subtitlesEnabled: subsEnabled,
              onSelect: (sel) {
                setState(() {
                  if (_subtitleTargetEpisodeId != null) {
                    _subtitleSelectionByEpisode[_subtitleTargetEpisodeId!] = sel;
                  } else {
                    _subtitleSelection = sel;
                  }
                  _subtitlePopoverOpen = false;
                  _subtitleTargetEpisodeId = null;
                });
              },
              onStartAiSubtitle: d.card.kind == MediaKind.movie && subsEnabled
                  ? () => _openPlayerFromSubtitlePopover(startAi: true)
                  : null,
              onOpenSubtitleSearch: subsEnabled
                  ? () => _openPlayerFromSubtitlePopover(openSearch: true)
                  : null,
              onDismiss: () => setState(() {
                _subtitlePopoverOpen = false;
                _subtitleTargetEpisodeId = null;
              }),
            ),
          ),
        if (_aiPopoverAnchorRect != null && activeJob != null)
          Positioned.fill(
            child: EvAiSeasonPopover(
              job: activeJob,
              seasonLabel: _curSeason != null ? EvDetailEpisodesSection.formatSeasonName(_curSeason!) : activeJob.seasonName,
              anchorRect: _aiPopoverAnchorRect!,
              onConfirmCancel: () {
                setState(() => _aiPopoverAnchorRect = null);
                unawaited(_cancelJob(activeJob.id));
              },
              onDismiss: () => setState(() => _aiPopoverAnchorRect = null),
            ),
          ),
      ],
    );
  }

  Widget _buildBody(EvTheme t, EvScale s, MediaDetail? d) {
    if (_error != null && d == null) {
      return SizedBox(
        height: math.max(0.0, s.vh(100)),
        child: Center(
          child: Padding(
            key: const Key('ev_detail_error'),
            padding: EdgeInsets.symmetric(horizontal: s.gutter),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('无法加载详情', style: t.shelfStyle(s.font(1.5))),
                SizedBox(height: s.rem(0.75)),
                Text(
                  _error is EmbyViewFailure ? (_error as EmbyViewFailure).reason : '$_error',
                  style: t.bodyStyle(s.font(0.9375), color: t.ink3),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: s.rem(1.5)),
                EvButton.ghost(key: const Key('ev_detail_retry_btn'), label: '重试', small: true, onPressed: () => unawaited(_loadAll())),
              ],
            ),
          ),
        ),
      );
    }
    if (_loading && d == null) {
      return Column(
        key: const Key('ev_detail_loading'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: math.max(0.0, s.vh(100) - s.peek)),
          const EvShelfSkeleton(style: EvCardStyle.poster, count: 6),
        ],
      );
    }
    if (d == null) {
      return SizedBox(
        height: math.max(0.0, s.vh(100)),
        child: Center(child: Text('未找到条目信息', style: t.shelfStyle(s.font(1.25)))),
      );
    }

    final subsOn = _scope?.services.subtitles != null;
    final activeVer = _activeVersion;
    final effectiveQuality = activeVer?.toQuality() ?? _quality ?? d.card.quality;
    final nextUp = _resolveNextUpInfo();
    final curSeasonError = _curSeason != null ? _epErrors[_curSeason!.id] : null;

    void open(MediaCard c) {
      if (c.kind == MediaKind.collection && (widget.onOpenCollection != null || _scope?.shell.onOpenCollection != null)) {
        _openCollection(c.id);
        return;
      }
      (widget.onOpenItem ?? _scope?.shell.onOpenDetail)?.call(c.id);
    }

    final bodyColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EvDetailHero(
          detail: d,
          people: _people,
          seasonsCount: _seasons.isNotEmpty ? _seasons.length : d.card.childCount,
          quality: effectiveQuality,
          nextUpSeasonNumber: nextUp.seasonNumber,
          nextUpEpisode: nextUp.episode,
          subtitleChipLabel: _subtitleSelection.chipLabel,
          showSubtitlePicker: d.card.kind != MediaKind.collection,
          subtitleButtonKey: _subtitleBtnKey,
          onOpenSubtitlePicker: (rect) => _openSubtitlePopover(rect),
          backdropCount: _backdrops.length,
          backdropIndex: _bdIdx,
          onSelectBackdrop: _selectBd,
          canTrailer: _canTrailer,
          isTrailerClip: _hasTrailer,
          trailerLive: _trailerLive,
          countdownSeconds: _cdSec,
          countdownTotalSeconds: _cdTotal,
          onToggleTrailer: () => _trailerLive ? _stopLive() : _startLive(),
          onPlay: _playTarget,
          isFavorite: _favorite,
          isPlayed: _played,
          favoriteBusy: _savingFavorite,
          playedBusy: _savingPlayed,
          actionError: _actionError,
          onDismissActionError: () {
            _actionErrT?.cancel();
            setState(() => _actionError = null);
          },
          onToggleFavorite: () => unawaited(_toggleFavorite()),
          onTogglePlayed: () => unawaited(_togglePlayed()),
          activeVersion: activeVer,
          versionCount: d.versions.length,
          versionButtonKey: _versionBtnKey,
          onOpenVersionPicker: _toggleVersionPopover,
          onOpenCollection: _openCollection,
          onOpenPerson: _openPerson,
        ),
        if (d.card.kind == MediaKind.series && (_seasons.isNotEmpty || _loadingEps))
          EvDetailEpisodesSection(
            seriesId: widget.itemId,
            seriesTitle: d.card.title,
            seasons: _seasons,
            selectedSeasonIndex: _seasonIdx,
            seasonEpisodes: _curEps,
            episodesBySeason: _epCache,
            nextUpEpisodeId: nextUp.episode?.card.id ?? d.resume?.target.itemId ?? d.playTarget?.itemId,
            seasonLoadError: curSeasonError,
            onRetrySeason: () => unawaited(_retrySeason()),
            loadingEpisodes: _loadingEps,
            hideUnwatchedOverview: _prefs.hideUnwatchedOverview,
            navigationStyle: _prefs.navigation,
            subtitlesEnabled: subsOn,
            availabilityByEpisode: _epAvail,
            activeSeasonJob: _curJob,
            completedJobEpisodeIds: _doneJobEpIds,
            quotingSeason: _quoting,
            subtitleError: _subError,
            onDismissSubtitleError: () => setState(() => _subError = null),
            onSelectSeason: (i) => unawaited(_selectSeason(i)),
            onRequestSeasonQuote: () => unawaited(_requestQuote()),
            onOpenAiPopover: (rect) => setState(() {
              _versionPopoverOpen = false;
              _subtitlePopoverOpen = false;
              _epInfoCard = null;
              _aiPopoverAnchorRect = rect;
            }),
            onCancelSeasonJob: (id) => unawaited(_cancelJob(id)),
            onCancelEpisodeJob: (j, e) => unawaited(_cancelJob(j, epId: e)),
            onPlayEpisode: (ep, o) => _playTarget(
              PlayTarget(
                itemId: ep.card.id,
                startAt: ep.resumePosition,
                seriesId: widget.itemId,
                seasonId: _curSeason?.id,
                episodeNumber: ep.episodeNumber,
              ),
              ep.card.art,
              o,
            ),
            onOpenEpisodeInfo: _openEpisodeInfo,
            onEpisodeHoverChanged: _onEpHover,
            onEpisodeFocusChanged: _onEpHover,
          ),
        if (d.collection != null && d.collection!.items.isNotEmpty)
          EvDetailCollectionStrip(
            membership: d.collection!,
            currentItemId: d.card.id,
            onOpenItem: open,
            onOpenCollection: () => _openCollection(d.collection!.id),
            onPlayItem: (c) => _playTarget(PlayTarget(itemId: c.id), c.art, null),
          ),
        if (d.collectionItems.isNotEmpty)
          EvShelf(
            key: const Key('ev_detail_collection_shelf'),
            title: '合集内容',
            badge: '${d.collectionItems.length} 部',
            itemCount: d.collectionItems.length,
            style: EvCardStyle.poster,
            itemBuilder: (_, i) {
              final item = d.collectionItems[i];
              return EvCard(
                card: item,
                style: EvCardStyle.poster,
                alwaysShowLabel: true,
                accentColor: t.isPaper ? t.brand : null,
                restingShadows: t.isPaper
                    ? [BoxShadow(offset: Offset(s.rem(0.25), s.rem(0.25)), color: const Color.fromRGBO(20, 20, 19, 0.12))]
                    : null,
                onTap: () => open(item),
                onPlay: () => _playTarget(PlayTarget(itemId: item.id), item.art, null),
              );
            },
          ),
        if (_similar.isNotEmpty)
          EvShelf(
            key: const Key('ev_detail_similar_shelf'),
            title: '相似推荐',
            itemCount: _similar.length,
            style: EvCardStyle.poster,
            itemBuilder: (_, i) {
              final item = _similar[i];
              return EvCard(
                card: item,
                style: EvCardStyle.poster,
                alwaysShowLabel: true,
                accentColor: t.isPaper ? t.brand : null,
                restingShadows: t.isPaper
                    ? [BoxShadow(offset: Offset(s.rem(0.25), s.rem(0.25)), color: const Color.fromRGBO(20, 20, 19, 0.12))]
                    : null,
                onTap: () => open(item),
                onPlay: () => _playTarget(PlayTarget(itemId: item.id), item.art, null),
              );
            },
          ),
        EvDetailPeopleShelf(people: _people, onOpenPerson: _openPerson),
        EvDetailFactsSection(
          detail: d,
          people: _people,
          seasons: _seasons,
          quality: effectiveQuality,
          subtitlesEnabled: subsOn,
          subtitleAvailability: _itemAvail,
          activeVersion: activeVer,
          sampleEpisodeDetail: _sampleEpisodeDetail,
          sampleEpisodeCode: nextUp.code,
          onOpenGenre: _openGenre,
          onOpenStudio: _openStudio,
          onOpenPerson: _openPerson,
          onOpenExternalUrl: widget.onOpenExternalUrl,
          enableAnimations: widget.enableAnimations,
        ),
      ],
    );
    return t.isPaper ? ColoredBox(color: t.bg, child: bodyColumn) : bodyColumn;
  }
}
