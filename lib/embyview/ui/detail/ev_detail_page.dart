import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/detail/detail_logic.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_episodes.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_hero.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_popovers.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_sections.dart';
import 'package:moonfin/embyview/ui/detail/ev_theme_capsule.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_picker.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_popover.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_port.dart';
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
    this.collectionQueue = const [],
    this.enableAnimations = true,
    this.openVersionPopoverOnMount = false,
    this.onOpenItem,
    this.onOpenCollection,
    this.onOpenPerson,
    this.onOpenWall,
    this.onOpenExternalUrl,
    this.onOpenPlaySettings,
    this.onPlayTarget,
    this.returnSlot,
  });

  final String itemId;
  final List<String> collectionQueue;
  final bool enableAnimations;
  final bool openVersionPopoverOnMount;
  final ValueChanged<String>? onOpenItem;
  final ValueChanged<String>? onOpenCollection;
  final void Function(String personId, {String? name, String? roleHint, MediaCard? sourceItem})? onOpenPerson;
  final void Function(WallQuery query, {String? title})? onOpenWall;
  final FutureOr<void> Function(Uri url)? onOpenExternalUrl;
  final VoidCallback? onOpenPlaySettings;
  final void Function(PlayTarget target, CardArtwork art, Rect? origin)? onPlayTarget;

  /// Owned by the host, so it survives this page while another one covers it.
  final EvDetailReturnSlot? returnSlot;

  @override
  State<EvDetailPage> createState() => _EvDetailPageState();
}

/// Where a detail page was left for a cast member's page: its loaded content,
/// scroll offsets and the person opened, so Back lands on that same tile.
class EvDetailReturnSlot {
  ({DetailLogic logic, String personId, double offset, double castOffset})? _left;

  void dispose() {
    _left?.logic.dispose();
    _left = null;
  }
}

class _EvDetailPageState extends State<EvDetailPage> {
  final _versions = EvVersionPicker();
  late final ScrollController _scroll, _castScroll;
  final _playFocusNode = FocusNode(debugLabel: 'ev_detail_play');
  final _castFocusNode = FocusNode(debugLabel: 'ev_detail_return_person');
  DetailLogic? _returningLogic;
  String? _returnPersonId;
  final _versionBtnKey = GlobalKey();
  final _subtitleBtnKey = GlobalKey();
  EvScope? _scope;
  Immersion? _attachedImmersion;
  EmbyViewServices? _attachedServices;
  DetailLogic? _logic;
  String? _subError, _hoveredEpId;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<List<SeasonJob>>? _jobsSub;

  LocalPreferences _prefs = const LocalPreferences();
  int _bdIdx = 0, _stillIdx = 0, _cdSec = 0, _cdTotal = 0;
  bool _quoting = false, _trailerLive = false, _stillLive = false, _trailerStarting = false;
  bool _epHovering = false, _themeStarted = false, _ownsChrome = false;
  bool _detailInitialized = false, _countdownArmed = false;

  // Popover states
  bool _versionPopoverOpen = false;
  bool _didAutoOpenVersionPopover = false;
  Rect? _versionAnchorRect;

  bool _subtitlePopoverOpen = false;
  Rect? _subtitleAnchorRect;
  String? _subtitleTargetEpisodeId;

  EpisodeCard? _epInfoCard;
  Rect? _epInfoAnchorRect;

  Rect? _aiPopoverAnchorRect;

  List<SeasonJob> _jobs = const [];
  final Set<String> _doneJobEpIds = {};
  Timer? _bdT, _cdT, _stillT, _epT;

  DetailState get _state => _logic?.state ?? DetailState(loading: false);

  @override
  void initState() {
    super.initState();
    final slot = widget.returnSlot, left = slot?._left;
    slot?._left = null;
    _returningLogic = left?.logic;
    _returnPersonId = left?.personId;
    _scroll = ScrollController(initialScrollOffset: left?.offset ?? 0)..addListener(_onScroll);
    _castScroll = ScrollController(initialScrollOffset: left?.castOffset ?? 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context);
    final changed = _scope == null || !identical(_attachedServices, scope.services);
    if (!identical(_scope?.shell, scope.shell)) {
      _scope?.shell.unregisterPrimaryActionFocus(this);
      scope.shell.registerPrimaryActionFocus(this, _focusPrimaryPlay);
    }
    _scope = scope;
    if (!changed) return;
    _attachedServices = scope.services;
    _attachServices(scope);
    _ownsChrome = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scope.shell.updateChrome(hideTabs: false, hideAvatar: false, showBack: true, clearTitlePlate: true, rightActions: const [], topFade: 0, scrolled: false);
      scope.stage..setMode(EvStageMode.detail, detailNoBlur: false)..setScrollProgress(0)..setVeilLifted(false)..clearPreviewBackdrop();
    });
    _rebuildLogic(scope.services);
  }

  @override
  void didUpdateWidget(EvDetailPage old) {
    super.didUpdateWidget(old);
    if (old.itemId == widget.itemId) return;
    _stopTimers(stopMedia: true);
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
    final scope = _scope;
    if (scope != null) _rebuildLogic(scope.services);
  }

  void _rebuildLogic(EmbyViewServices services) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _resetUiForLoad(stopMedia: false);
    final returning = _returningLogic;
    _returningLogic = null;
    if (returning != null) {
      _logic = returning..addListener(_onLogicChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(_logic, returning)) return;
        _onLogicChanged();
        _onScroll();
        unawaited(returning.refresh());
        WidgetsBinding.instance.ensureVisualUpdate();
      });
      return;
    }
    _logic = DetailLogic(services: services, itemId: widget.itemId)..addListener(_onLogicChanged);
    unawaited(_logic!.load());
  }

  void _reload() {
    _resetUiForLoad(stopMedia: false);
    unawaited(_logic?.load());
  }

  void _resetUiForLoad({required bool stopMedia}) {
    _stopTimers(stopMedia: stopMedia);
    _detailInitialized = false;
    _countdownArmed = false;
    _subError = null;
    _versionPopoverOpen = false;
    _versionAnchorRect = null;
    _subtitlePopoverOpen = false;
    _subtitleAnchorRect = null;
    _subtitleTargetEpisodeId = null;
    _epInfoCard = null;
    _epInfoAnchorRect = null;
    _aiPopoverAnchorRect = null;
    _doneJobEpIds.clear();
    _bdIdx = 0;
    _themeStarted = false;
    _syncTopBarThemeCapsule();
  }

  void _onLogicChanged() {
    if (!mounted) return;
    final state = _state;
    final d = state.detail;
    if (d != null && !_detailInitialized) {
      _detailInitialized = true;
      final isSeries = d.card.kind == MediaKind.series;
      if (widget.openVersionPopoverOnMount && !_didAutoOpenVersionPopover && d.versions.length > 1) {
        _didAutoOpenVersionPopover = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _state.detail?.card.id != d.card.id) return;
          final box = _versionBtnKey.currentContext?.findRenderObject() as RenderBox?;
          final s = EvScale.of(context);
          final rect = box != null && box.hasSize
              ? (box.localToGlobal(Offset.zero) & box.size)
              : Rect.fromLTWH(s.quietGutter + s.rem(8), s.vh(68), s.rem(14), s.rem(3.0));
          setState(() {
            _versionAnchorRect = rect;
            _versionPopoverOpen = true;
          });
        });
      }
      if (!widget.openVersionPopoverOnMount) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              !_ownsChrome ||
              _versionPopoverOpen ||
              _subtitlePopoverOpen ||
              _epInfoCard != null ||
              _aiPopoverAnchorRect != null ||
              _scope?.shell.shortcutsOpen == true ||
              _scope?.shell.navLogic?.state.railMode.name == 'expanded') {
            return;
          }
          if (!_focusReturnPerson()) _focusPrimaryPlay();
        });
      }
      _scope?.stage
        ?..setMode(EvStageMode.detail, detailNoBlur: isSeries)
        ..setScrollProgress(0)
        ..setVeilLifted(false)
        ..clearPreviewBackdrop()
        ..setBaseBackdrop(_bdPlan(0));
      _startBdRotation();
    }
    if (!_themeStarted && state.themeMedia.songs.isNotEmpty && _prefs.themeMusic) {
      _startThemeIfEnabled();
    }
    if (!_countdownArmed && _canTrailer) {
      _countdownArmed = true;
      _resetCountdown();
    }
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
      if (!prev.themeMusic && next.themeMusic && _state.themeMedia.songs.isNotEmpty) _startThemeIfEnabled();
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
        unawaited(_logic?.loadEpisodeAvailability(id, force: true));
      }
    });
    if (subs == null) _jobs = const [];
  }

  void _syncTopBarThemeCapsule() {
    final scope = _scope, d = _state.detail;
    if (scope == null || !_ownsChrome) return;
    final isBig = mounted && EvScale.of(context).isBig;
    final showTheme =
        !isBig &&
        d != null &&
        _trailerLive &&
        _themeStarted &&
        _state.themeMedia.songs.isNotEmpty &&
        _prefs.themeMusic;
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

  List<ArtworkRef> get _backdrops => _state.detail?.card.art.backdrops ?? const [];
  ArtworkPlan _bdPlan(int i) {
    final d = _state.detail;
    if (d == null) return const ArtworkPlan();
    return _backdrops.isEmpty
        ? d.card.art.stage
        : ArtworkPlan(layers: [ArtworkLayer(source: _backdrops[i.clamp(0, _backdrops.length - 1)], fit: ArtworkFit.cover)], fallbackTitle: d.card.title);
  }

  Future<void> _selectSeason(int idx) async {
    if (idx < 0 || idx >= _state.seasons.length || idx == _state.seasonIndex) return;
    setState(() {
      _subError = null;
      _aiPopoverAnchorRect = null;
      _epInfoCard = null;
    });
    await _logic?.selectSeason(idx);
  }

  SeasonSummary? get _curSeason => _state.currentSeason;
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

  EpisodeCard _latestEpisodeCard(DetailState state, EpisodeCard card) =>
      state.episodesBySeason.values
          .expand((s) => s.episodes)
          .where((e) => e.card.id == card.card.id)
          .firstOrNull ??
      card;

  Future<void> _requestQuote() async {
    final subs = _scope?.services.subtitles, s = _curSeason, logic = _logic;
    if (subs == null || s == null || logic == null || _quoting) return;
    setState(() {
      _quoting = true;
      _subError = null;
    });
    try {
      final q = await subs.quoteSeason(widget.itemId, s.id);
      if (!mounted || !identical(_logic, logic)) return;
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
      if (mounted && identical(_logic, logic)) {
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
    final songs = _state.themeMedia.songs;
    if (songs.isEmpty || !_prefs.themeMusic || _scope == null) return;
    _themeStarted = true;
    unawaited(_scope!.immersion.playTheme(songs.first));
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

  bool get _hasTrailer => _state.themeMedia.trailer != null;
  bool get _hasSafeStills => !_hasTrailer && _state.detail?.card.kind == MediaKind.series && _state.safeStills.length >= 3;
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
      final logic = _logic;
      setState(() {
        _trailerLive = true;
        _stillLive = false;
        _trailerStarting = true;
        _cdSec = 0;
      });
      _syncTopBarThemeCapsule();
      unawaited((_scope?.immersion.showMutedVideo(_state.themeMedia.trailer, label: '预告片 · 静音') ?? Future<void>.value()).whenComplete(() {
        _trailerStarting = false;
        if (mounted && identical(_logic, logic)) _onImmersionChanged();
      }));
      return;
    }
    _stillIdx = 0;
    setState(() {
      _trailerLive = _stillLive = true;
      _cdSec = 0;
    });
    _syncTopBarThemeCapsule();
    void show() {
      final stills = _state.safeStills;
      if (stills.isEmpty) return;
      _scope?.stage.setBaseBackdrop(
        ArtworkPlan(
          layers: [ArtworkLayer(source: stills[_stillIdx % stills.length].image, fit: ArtworkFit.cover)],
          fallbackTitle: _state.detail?.card.title ?? '',
        ),
      );
    }
    show();
    _stillT?.cancel();
    _stillT = Timer.periodic(const Duration(milliseconds: 3200), (_) {
      final stills = _state.safeStills;
      if (!mounted || !_stillLive || stills.isEmpty) return;
      setState(() => _stillIdx = (_stillIdx + 1) % stills.length);
      show();
    });
  }

  String _safeStillShortLabel() {
    final stills = _state.safeStills;
    if (stills.isEmpty) return '正片片段';
    final still = stills[_stillIdx % stills.length];
    final sn = still.seasonNumber, ep = still.episodeNumber;
    if (sn != null && ep != null) return '正片片段 · S${sn}E$ep';
    if (ep != null) return '正片片段 · E$ep';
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
      _syncTopBarThemeCapsule();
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

  PlayTarget _withPlayFlags(
    PlayTarget base, {
    bool startAiSubtitle = false,
    bool openSubtitleSearch = false,
  }) {
    final fromCollection = base.itemId == widget.itemId && widget.collectionQueue.isNotEmpty;
    if (!startAiSubtitle && !openSubtitleSearch && !fromCollection) return base;
    return PlayTarget(
      itemId: base.itemId,
      startAt: base.startAt,
      seriesId: base.seriesId,
      seasonId: base.seasonId,
      episodeNumber: base.episodeNumber,
      mediaSourceId: base.mediaSourceId,
      queueItemIds: fromCollection ? widget.collectionQueue : base.queueItemIds,
      preferredSubtitleStreamIndex: base.preferredSubtitleStreamIndex,
      preferredSubtitleOff: base.preferredSubtitleOff,
      startAiSubtitle: startAiSubtitle || base.startAiSubtitle,
      openSubtitleSearch: openSubtitleSearch || base.openSubtitleSearch,
    );
  }

  Future<void> _playTarget(
    PlayTarget target,
    CardArtwork art,
    Rect? origin, {
    bool startAiSubtitle = false,
    bool openSubtitleSearch = false,
  }) async {
    if (_logic?.needsVersionLookup(target) == true && evCurrentDownloadsPort()?.offline != true) {
      final selected = await _versions.choose(context, _scope?.services, target, page: _logic);
      if (!mounted || selected == null) return;
      target = selected;
    }
    _stopLive();
    final im = _scope?.immersion;
    if (im != null) {
      unawaited(im.stopTheme());
      unawaited(im.stopVideo());
    }
    final resolved = _withPlayFlags(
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
    final logic = _logic, d = _state.detail;
    if (logic == null || d == null) return;
    final epId = _subtitleTargetEpisodeId;
    setState(() {
      _subtitlePopoverOpen = false;
      _subtitleTargetEpisodeId = null;
    });
    if (epId != null && _epInfoCard != null && _epInfoCard!.card.id == epId) {
      final ep = _latestEpisodeCard(_state, _epInfoCard!);
      setState(() => _epInfoCard = null);
      _playTarget(
        logic.episodeTarget(ep),
        ep.card.art,
        null,
        startAiSubtitle: startAi,
        openSubtitleSearch: openSearch,
      );
      return;
    }
    _playTarget(
      logic.primaryTarget(),
      d.card.art,
      null,
      startAiSubtitle: startAi,
      openSubtitleSearch: openSearch,
    );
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
    setState(() {
      _versionPopoverOpen = false;
      _subtitlePopoverOpen = false;
      _aiPopoverAnchorRect = null;
      _epInfoCard = ep;
      _epInfoAnchorRect = anchorRect;
    });
    unawaited(_logic?.loadEpisodeDetail(ep.card.id));
  }

  void _stopTimers({required bool stopMedia}) {
    _bdT?.cancel();
    _cdT?.cancel();
    _stillT?.cancel();
    _epT?.cancel();
    _bdT = _cdT = _stillT = _epT = null;
    _trailerLive = _stillLive = _trailerStarting = _epHovering = false;
    _hoveredEpId = null;
    if (stopMedia) {
      _themeStarted = false;
      unawaited(_scope?.immersion.stopTheme());
      unawaited(_scope?.immersion.stopVideo());
      _syncTopBarThemeCapsule();
    }
  }

  bool _focusPrimaryPlay() {
    if (!mounted || !_playFocusNode.canRequestFocus) return false;
    _playFocusNode.requestFocus();
    return true;
  }

  /// With a mouse the page just comes back scrolled; nothing lights up.
  bool _focusReturnPerson() {
    if (_returnPersonId == null ||
        _castFocusNode.context == null ||
        !_castFocusNode.canRequestFocus ||
        !EvFocusModality.isKeyboardMode(context, listen: false)) {
      return false;
    }
    _castFocusNode.requestFocus();
    return true;
  }

  @override
  void dispose() {
    _scope?.shell.unregisterPrimaryActionFocus(this);
    _playFocusNode.dispose();
    _castFocusNode.dispose();
    _castScroll.dispose();
    _logic?.removeListener(_onLogicChanged);
    // A page left for a cast member hands its logic to the slot.
    if (!identical(widget.returnSlot?._left?.logic, _logic)) _logic?.dispose();
    _logic = null;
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
    setState(() => _versionPopoverOpen = false);
    _logic?.selectVersion(version);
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
    final source = _state.detail?.card;
    if (widget.onOpenPerson != null) {
      widget.onOpenPerson!(credit.id, name: credit.name, roleHint: credit.role, sourceItem: source);
      return;
    }
    _scope?.shell.onOpenPerson?.call(credit.id, name: credit.name, roleHint: credit.role, sourceItem: source);
  }

  void _openCastPerson(PersonCredit credit) {
    final logic = _logic, slot = widget.returnSlot;
    if (logic != null && slot != null && credit.id.isNotEmpty) {
      slot._left = (
        logic: logic,
        personId: credit.id,
        offset: _scroll.hasClients ? _scroll.offset : 0,
        castOffset: _castScroll.hasClients ? _castScroll.offset : 0,
      );
    }
    _openPerson(credit);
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
    final logic = _logic;
    if (logic == null) return const SizedBox.shrink();
    final supportsDownloads = _scope?.services.supportsDownloads ?? true;
    final downloads = supportsDownloads ? evCurrentDownloadsPort() : null;
    final listenable = downloads != null
        ? Listenable.merge([logic, downloads])
        : logic;
    return EvGutterScope.quiet(
      child: ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final state = logic.state;
        final t = EvTheme.of(context), s = EvScale.of(context), d = state.detail;
        final activeVer = logic.activeVersion;
        final curJob = _curJob;
        final activeJob = curJob != null && EvDetailEpisodesSection.isJobActive(curJob) ? curJob : null;
        final subsEnabled = _scope?.services.subtitles != null;
        final epInfoCard = _epInfoCard != null ? _latestEpisodeCard(state, _epInfoCard!) : null;
        final epInfoDetail = epInfoCard != null ? state.episodeDetails[epInfoCard.card.id] : null;

        List<MediaStreamDetail> subtitleStreams() {
          if (_subtitleTargetEpisodeId != null) {
            final targetDetail = state.episodeDetails[_subtitleTargetEpisodeId!];
            if (targetDetail != null) return targetDetail.streams;
          }
          if (activeVer != null && activeVer.streams.isNotEmpty) {
            return activeVer.streams;
          }
          return d?.streams ?? const [];
        }

        final currentSubSelection = _subtitleTargetEpisodeId != null
            ? (state.subtitleSelectionByEpisode[_subtitleTargetEpisodeId!] ?? state.subtitleSelection)
            : state.subtitleSelection;

        return Stack(
          key: const Key('ev_detail_page'),
          fit: StackFit.expand,
          children: [
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                key: const Key('ev_detail_scroller'),
                controller: _scroll,
                child: _buildBody(t, s, logic, state),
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
            if (epInfoCard != null && _epInfoAnchorRect != null)
              Positioned.fill(
                child: EvEpisodeInfoPopover(
                  episode: epInfoCard,
                  episodeDetail: epInfoDetail,
                  seasonLabel: state.currentSeason != null ? EvDetailEpisodesSection.formatSeasonName(state.currentSeason!) : null,
                  availability: state.episodeAvailability[epInfoCard.card.id],
                  anchorRect: _epInfoAnchorRect!,
                  playedBusy: state.episodeSavingIds.contains(epInfoCard.card.id),
                  onPlay: () {
                    setState(() => _epInfoCard = null);
                    _playTarget(logic.episodeTarget(epInfoCard), epInfoCard.card.art, null);
                  },
                  onDownload: downloads == null || downloads.statusFor(epInfoCard.card.id) != null
                      ? null
                      : () {
                          setState(() => _epInfoCard = null);
                          unawaited(_versions.download(context, _scope?.services,
                              logic.episodeTarget(epInfoCard), downloads.download, page: logic));
                        },
                  onTogglePlayed: () => unawaited(logic.toggleEpisodePlayed(epInfoCard)),
                  onOpenSubtitlePicker: (rect) => _openSubtitlePopover(rect, episodeId: epInfoCard.card.id),
                  onDismiss: () => setState(() => _epInfoCard = null),
                ),
              ),
            if (_subtitlePopoverOpen && d != null && _subtitleAnchorRect != null)
              Positioned.fill(
                child: EvDetailSubtitlePopover(
                  options: buildDetailSubtitleOptions(
                    streams: subtitleStreams(),
                    embeddedLanguages: activeVer?.embeddedSubtitleLanguages ?? d.embeddedSubtitleLanguages,
                    availability: _subtitleTargetEpisodeId != null
                        ? state.episodeAvailability[_subtitleTargetEpisodeId!]
                        : state.itemAvailability,
                  ),
                  selection: currentSubSelection,
                  anchorRect: _subtitleAnchorRect!,
                  isMovie: d.card.kind == MediaKind.movie,
                  subtitlesEnabled: subsEnabled,
                  onSelect: (sel) {
                    final targetEpId = _subtitleTargetEpisodeId;
                    setState(() {
                      _subtitlePopoverOpen = false;
                      _subtitleTargetEpisodeId = null;
                    });
                    logic.selectSubtitle(sel, episodeId: targetEpId);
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
                  seasonLabel: state.currentSeason != null ? EvDetailEpisodesSection.formatSeasonName(state.currentSeason!) : activeJob.seasonName,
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
      },
      ),
    );
  }

  Widget _buildBody(EvTheme t, EvScale s, DetailLogic logic, DetailState state) {
    final d = state.detail;
    if (state.error != null && d == null) {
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
                  state.error is EmbyViewFailure ? (state.error as EmbyViewFailure).reason : '${state.error}',
                  style: t.bodyStyle(s.font(0.9375), color: t.ink3),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: s.rem(1.5)),
                EvButton.ghost(key: const Key('ev_detail_retry_btn'), label: '重试', small: true, onPressed: _reload),
              ],
            ),
          ),
        ),
      );
    }
    if (state.loading && d == null) {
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
    final activeVer = logic.activeVersion;
    // A series has no media of its own; show the specs of the episode Play starts.
    final sample = d.card.kind == MediaKind.series ? state.sampleEpisodeDetail : null;
    final effectiveQuality = [
      activeVer?.toQuality(),
      state.quality,
      d.card.quality,
      // Files name every audio layout; the card leaves plain stereo out.
      (sample?.versions.where((v) => v.id == sample.rememberedVersionId).firstOrNull ??
              sample?.versions.firstOrNull)
          ?.toQuality(),
      sample?.card.quality,
    ].nonNulls.where(_hasSpecs).firstOrNull;
    final nextUpEp = logic.nextUpEpisode;
    final curSeasonError = state.currentSeason != null ? state.seasonErrors[state.currentSeason!.id] : null;
    final primaryTarget = logic.primaryTarget();
    final supportsDownloads = _scope?.services.supportsDownloads ?? true;
    final downloads = supportsDownloads ? evCurrentDownloadsPort() : null;
    final showDownload =
        supportsDownloads && d.card.kind != MediaKind.collection;

    void open(MediaCard c) {
      if (c.kind == MediaKind.collection && (widget.onOpenCollection != null || _scope?.shell.onOpenCollection != null)) {
        _openCollection(c.id);
        return;
      }
      (widget.onOpenItem ?? _scope?.shell.onOpenDetail)?.call(c.id);
    }

    Widget buildDetailHero() {
      final dlEntry = downloads?.statusFor(primaryTarget.itemId);
      return EvDetailHero(
        detail: d,
        people: state.people,
        seasonsCount: state.seasons.isNotEmpty ? state.seasons.length : d.card.childCount,
        quality: effectiveQuality,
        nextUpSeasonNumber: logic.nextUpSeasonNumber,
        nextUpEpisode: nextUpEp,
        resumeLine: logic.resumeLine,
        hasResumeProgress: logic.hasResumeProgress,
        subtitleChipLabel: state.subtitleSelection.chipLabel,
        showSubtitlePicker: d.card.kind != MediaKind.collection,
        subtitleButtonKey: _subtitleBtnKey,
        onOpenSubtitlePicker: (rect) => _openSubtitlePopover(rect),
        backdropCount: _backdrops.length,
        backdropIndex: _bdIdx,
        onSelectBackdrop: _selectBd,
        canTrailer: _canTrailer,
        isTrailerClip: _hasTrailer,
        trailerLive: _trailerLive,
        trailerShortLabel: _safeStillShortLabel(),
        countdownSeconds: _cdSec,
        countdownTotalSeconds: _cdTotal,
        onToggleTrailer: () => _trailerLive ? _stopLive() : _startLive(),
        onPlay: (_, art, origin) => _playTarget(primaryTarget, art, origin),
        onRestart: (origin) => _playTarget(
          PlayTarget(
            itemId: primaryTarget.itemId,
            startAt: Duration.zero,
            seriesId: primaryTarget.seriesId,
            seasonId: primaryTarget.seasonId,
            episodeNumber: primaryTarget.episodeNumber,
            mediaSourceId: primaryTarget.mediaSourceId,
            queueItemIds: primaryTarget.queueItemIds,
            preferredSubtitleStreamIndex: primaryTarget.preferredSubtitleStreamIndex,
            preferredSubtitleOff: primaryTarget.preferredSubtitleOff,
          ),
          d.card.art,
          origin,
        ),
        isFavorite: state.favorite,
        isPlayed: state.played,
        favoriteBusy: state.savingFavorite,
        playedBusy: state.savingPlayed,
        showDownload: showDownload,
        downloadPhase: evDownloadPhaseFor(dlEntry),
        downloadProgress: dlEntry?.progress ?? 0.0,
        downloadSizeLabel: evDownloadSizeLabel(dlEntry),
        onStartDownload: downloads != null
            ? () => unawaited(_versions.download(context, _scope?.services, primaryTarget, downloads.download, page: logic))
            : _scope?.shell.onOpenDownloads,
        onDownloadingTap: _scope?.shell.onOpenDownloads,
        onConfirmDeleteDownload: downloads != null
            ? () => unawaited(downloads.delete(primaryTarget.itemId))
            : null,
        actionError: state.actionError,
        onDismissActionError: logic.clearActionError,
        onToggleFavorite: () => unawaited(logic.toggleFavorite()),
        onTogglePlayed: () => unawaited(logic.togglePlayed()),
        activeVersion: activeVer,
        versionCount: d.versions.length,
        versionButtonKey: _versionBtnKey,
        onOpenVersionPicker: _toggleVersionPopover,
        onOpenCollection: _openCollection,
        onOpenPerson: _openPerson,
        playFocusNode: _playFocusNode,
        onUpToTopRight: () => _scope?.shell.onFocusTopRightSearch?.call() ?? false,
        onLeftAtStart: () => _scope?.shell.navLogic?.expandRail(),
        enableAnimations: widget.enableAnimations,
      );
    }

    final bodyColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (downloads != null)
          ListenableBuilder(
            listenable: downloads,
            builder: (_, _) => buildDetailHero(),
          )
        else
          buildDetailHero(),
        if (d.card.kind == MediaKind.series && (state.seasons.isNotEmpty || state.loadingEpisodes))
          EvStaggerRise(
            key: ValueKey('ev_detail_stagger_episodes_${widget.itemId}'),
            index: 4,
            enabled: widget.enableAnimations,
            child: EvDetailEpisodesSection(
              seriesId: widget.itemId,
              seriesTitle: d.card.title,
              seasons: state.seasons,
              selectedSeasonIndex: state.seasonIndex,
              seasonEpisodes: state.currentEpisodes,
              episodesBySeason: state.episodesBySeason,
              seasonProgress: logic.seasonProgress,
              nextUpEpisodeId: nextUpEp?.card.id ?? d.resume?.target.itemId ?? d.playTarget?.itemId,
              seasonLoadError: curSeasonError,
              onRetrySeason: () => unawaited(logic.retrySeason()),
              loadingEpisodes: state.loadingEpisodes,
              hideUnwatchedOverview: _prefs.hideUnwatchedOverview,
              subtitlesEnabled: subsOn,
              availabilityByEpisode: state.episodeAvailability,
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
              onPlayEpisode: (ep, o) => _playTarget(logic.episodeTarget(ep), ep.card.art, o),
              onOpenEpisodeInfo: _openEpisodeInfo,
              onEpisodeHoverChanged: _onEpHover,
              onEpisodeFocusChanged: _onEpHover,
            ),
          ),
        if (d.collection != null && d.collection!.items.isNotEmpty)
          EvStaggerRise(
            key: ValueKey('ev_detail_stagger_collection_${widget.itemId}'),
            index: 4,
            enabled: widget.enableAnimations,
            child: EvDetailCollectionStrip(
              membership: d.collection!,
              currentItemId: d.card.id,
              onOpenItem: open,
              onOpenCollection: () => _openCollection(d.collection!.id),
              onPlayItem: (c) => _playTarget(logic.applySubtitlePreference(PlayTarget(itemId: c.id)), c.art, null),
            ),
          ),
        if (d.collectionItems.isNotEmpty)
          EvShelf(
            key: const Key('ev_detail_collection_shelf'),
            title: '合集内容',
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
                onPlay: () => _playTarget(logic.applySubtitlePreference(PlayTarget(itemId: item.id)), item.art, null),
              );
            },
          ),
        if (state.similar.isNotEmpty)
          EvShelf(
            key: const Key('ev_detail_similar_shelf'),
            title: '相似推荐',
            itemCount: state.similar.length,
            style: EvCardStyle.poster,
            itemBuilder: (_, i) {
              final item = state.similar[i];
              return EvCard(
                card: item,
                style: EvCardStyle.poster,
                alwaysShowLabel: true,
                accentColor: t.isPaper ? t.brand : null,
                restingShadows: t.isPaper
                    ? [BoxShadow(offset: Offset(s.rem(0.25), s.rem(0.25)), color: const Color.fromRGBO(20, 20, 19, 0.12))]
                    : null,
                onTap: () => open(item),
                onPlay: () => _playTarget(logic.applySubtitlePreference(PlayTarget(itemId: item.id)), item.art, null),
              );
            },
          ),
        EvDetailPeopleShelf(
          people: state.people,
          onOpenPerson: _openCastPerson,
          controller: _castScroll,
          focusPersonId: _returnPersonId,
          personFocusNode: _castFocusNode,
        ),
        EvDetailFactsSection(
          detail: d,
          people: state.people,
          seasons: state.seasons,
          quality: effectiveQuality,
          subtitlesEnabled: subsOn,
          subtitleAvailability: state.itemAvailability,
          activeVersion: activeVer,
          sampleEpisodeDetail: state.sampleEpisodeDetail,
          sampleEpisodeCode: logic.nextUpCode,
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

bool _hasSpecs(MediaQuality q) =>
    (q.resolution?.isNotEmpty ?? false) ||
    (q.videoRange?.isNotEmpty ?? false) ||
    (q.audioLabel?.isNotEmpty ?? false);
