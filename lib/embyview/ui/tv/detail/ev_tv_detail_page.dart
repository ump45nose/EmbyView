import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/detail/ev_tv_detail_modals.dart';
import 'package:moonfin/embyview/ui/tv/detail/ev_tv_detail_sections.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

enum _DetailBand { hero, seasons, episodes, similar, cast, collection }
enum _DetailModal { subtitle, more }

/// Full-screen TV media detail page for movies and series (Cinema & Paper themes).
class EvTvDetailPage extends StatefulWidget {
  const EvTvDetailPage({super.key, required this.itemId, this.themeDelay = const Duration(milliseconds: 1500)});
  final String itemId;
  final Duration themeDelay;
  @override State<EvTvDetailPage> createState() => _EvTvDetailPageState();
}

class _EvTvDetailPageState extends State<EvTvDetailPage> {
  final _scroll = ScrollController();
  final _heroBtnNodes = List.generate(5, (i) => FocusNode(debugLabel: 'ev_tv_detail_hero_btn_$i'));
  final _seasonNodes = <FocusNode>[];
  final _epRetryNode = FocusNode(debugLabel: 'ev_tv_detail_ep_retry');
  final Map<String, EvTvHorizontalRailController> _epRailCtrls = {};
  final _simRailCtrl = EvTvHorizontalRailController();
  final _castRailCtrl = EvTvHorizontalRailController(), _collRailCtrl = EvTvHorizontalRailController();
  final _bandKeys = {for (final b in _DetailBand.values) b: GlobalKey(debugLabel: 'ev_tv_detail_band_${b.name}')};

  EvTvScope? _scope;
  EmbyViewData? _attachedData;
  String? _attachedSessionId, _selectedVersionId;
  StreamSubscription<LocalPreferences>? _prefsSub;
  LocalPreferences _prefs = const LocalPreferences();

  int _loadToken = 0, _seasonIdx = 0, _lastHeroBtnIdx = 0;
  bool _loading = true, _loadingEps = false, _didInitialFocus = false, _wasCurrentRoute = true;
  bool _favorite = false, _played = false, _savingFavorite = false, _savingPlayed = false, _themePlaying = false;
  Object? _error;
  MediaDetail? _detail, _sampleEpDetail;
  MediaQuality? _quality;
  ThemeMedia _themeMedia = const ThemeMedia();
  List<PersonCredit> _people = const [];
  List<MediaCard> _similar = const [];
  List<SeasonSummary> _seasons = const [];
  final Map<String, SeasonEpisodes> _epCache = {};
  final Map<String, String> _epErrors = {};

  _DetailBand _activeBand = _DetailBand.hero;
  final ValueNotifier<EpisodeCard?> _focusedEpisodeNotifier = ValueNotifier<EpisodeCard?>(null);
  TvDetailSubtitleSelection _subtitleSelection = const TvDetailSubtitleSelection.auto();
  _DetailModal? _openModal;
  Object? _modalToken;
  Timer? _themeTimer;

  EpisodeCard? get _focusedEpisode => _focusedEpisodeNotifier.value;

  bool get _isCurrentRoute {
    final cur = _scope?.nav.current;
    return cur == null || (cur is EvTvDetailRoute && cur.itemId == widget.itemId);
  }
  static bool _isThemeEnabledFor(LocalPreferences p) => p.themeMusic && p.browseBgmMode != BrowseBgmMode.off;
  bool get _isThemeEnabled => _isThemeEnabledFor(_prefs);
  bool get _isIdle => _scope?.services.idle?.snapshot.isIdle == true;
  bool get _isSeries => _detail?.card.kind == MediaKind.series;
  SeasonSummary? get _curSeason => _seasons.isNotEmpty ? _seasons[_seasonIdx.clamp(0, _seasons.length - 1)] : null;
  SeasonEpisodes? get _curEps => _curSeason == null ? null : _epCache[_curSeason!.id];
  EvTvHorizontalRailController _epCtrlFor(String seasonId) => _epRailCtrls.putIfAbsent(seasonId, EvTvHorizontalRailController.new);
  bool get _compactHeader => _isSeries && _activeBand != _DetailBand.hero;

  MediaVersion? get _activeVersion {
    final d = _detail;
    if (d == null || d.versions.isEmpty) return null;
    if (_selectedVersionId != null) {
      for (final v in d.versions) { if (v.id == _selectedVersionId) return v; }
    }
    return selectDefaultMediaVersion(d.versions, ruleName: _prefs.defaultVersionRule.name, rememberedId: d.rememberedVersionId, lastTaste: d.lastVersionTaste);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    final changed = _scope == null || !identical(_attachedData, scope.services.data) || _attachedSessionId != scope.services.sessionId;
    if (!identical(_scope?.nav, scope.nav)) { _scope?.nav.removeListener(_onNavChanged); scope.nav.addListener(_onNavChanged); }
    _scope = scope;
    if (!changed) return;
    _attachedData = scope.services.data; _attachedSessionId = scope.services.sessionId;
    unawaited(_prefsSub?.cancel());
    _prefs = scope.services.preferences.current;
    _prefsSub = scope.services.preferences.changes.listen((next) {
      if (!mounted) return;
      final wasOn = _isThemeEnabled, nowOn = _isThemeEnabledFor(next);
      setState(() => _prefs = next);
      if (wasOn && !nowOn) { _stopTheme(force: true); } else if (!wasOn && nowOn) { _scheduleTheme(); }
    });
    unawaited(_loadAll());
  }

  @override
  void didUpdateWidget(EvTvDetailPage old) {
    super.didUpdateWidget(old);
    if (old.itemId == widget.itemId) return;
    _stopTheme(); _didInitialFocus = false; unawaited(_loadAll());
  }

  void _onNavChanged() {
    final currentNow = _isCurrentRoute;
    if (_wasCurrentRoute && !currentNow) _stopTheme(force: true);
    _wasCurrentRoute = currentNow;
  }
  Future<T> _safe<T>(Future<T> Function() fn, T fallback) async { try { return await fn(); } catch (_) { return fallback; } }
  void _syncSeasonNodes(int n) {
    while (_seasonNodes.length < n) { _seasonNodes.add(FocusNode(debugLabel: 'ev_tv_season_${_seasonNodes.length}')); }
    while (_seasonNodes.length > n) { _seasonNodes.removeLast().dispose(); }
  }

  Future<void> _loadAll() async {
    final data = _scope?.services.data, id = widget.itemId, token = ++_loadToken;
    _stopTheme();
    if (data == null) { if (mounted) setState(() { _loading = false; _error = null; }); return; }
    if (mounted) {
      setState(() {
        _loading = true; _error = null; _detail = null; _sampleEpDetail = null; _quality = null; _themeMedia = const ThemeMedia();
        _people = const []; _similar = const []; _seasons = const []; _epCache.clear(); _epErrors.clear();
        _seasonIdx = 0; _activeBand = _DetailBand.hero; _focusedEpisodeNotifier.value = null; _selectedVersionId = null;
        _subtitleSelection = const TvDetailSubtitleSelection.auto();
      });
    }

    final detailF = data.detail(id), peopleF = _safe(() => data.people(id), const <PersonCredit>[]),
        simF = _safe(() => data.similar(id, limit: 16), const <MediaCard>[]),
        themeF = _safe(() => data.themeMedia(id), const ThemeMedia()), qualF = _safe<MediaQuality?>(() => data.quality(id), null);
    late final MediaDetail detail;
    try { detail = await detailF; } catch (e) { if (mounted && token == _loadToken) setState(() { _error = e; _loading = false; }); return; }
    if (!mounted || token != _loadToken) return;

    final isSeries = detail.card.kind == MediaKind.series;
    setState(() {
      _detail = detail; _favorite = detail.card.favorite == true; _played = detail.card.played == true;
      _quality = detail.card.quality; _loading = false; _loadingEps = isSeries;
    });
    if (!_didInitialFocus) {
      _didInitialFocus = true;
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _isCurrentRoute && evTvFocusUsable(_heroBtnNodes.first)) _heroBtnNodes.first.requestFocus(); });
    }

    final (people, sim, tm, qual) = await (peopleF, simF, themeF, qualF).wait;
    if (!mounted || token != _loadToken) return;
    setState(() { _people = people; _similar = sim; _themeMedia = tm; if (qual != null) _quality = qual; });
    _scheduleTheme();
    if (isSeries) await _loadSeries(data, id, token);
  }

  Future<void> _loadSeries(EmbyViewData data, String seriesId, int token) async {
    final seasons = await _safe(() => data.seasons(seriesId), const <SeasonSummary>[]);
    if (!mounted || token != _loadToken) return;
    _syncSeasonNodes(seasons.length);
    setState(() => _seasons = seasons);
    if (seasons.isEmpty) { setState(() => _loadingEps = false); return; }

    final targetSeasonId = _detail?.resume?.target.seasonId ?? _detail?.playTarget?.seasonId;
    var chosen = targetSeasonId != null ? seasons.indexWhere((s) => s.id == targetSeasonId) : -1;
    if (chosen >= 0) {
      await _fetchSeason(data, seriesId, seasons[chosen].id, token);
      if (!mounted || token != _loadToken) return;
      for (var i = 0; i < chosen; i++) { unawaited(_fetchSeason(data, seriesId, seasons[i].id, token, silent: true)); }
    } else {
      chosen = 0;
      for (var i = 0; i < seasons.length; i++) {
        final se = await _fetchSeason(data, seriesId, seasons[i].id, token);
        if (!mounted || token != _loadToken) return;
        if (se != null && se.episodes.any((e) => e.played != true)) { chosen = i; break; }
      }
    }
    if (!mounted || token != _loadToken) return;
    _focusedEpisodeNotifier.value = _resolveNextUpEpisode() ?? _epCache[seasons[chosen].id]?.episodes.firstOrNull;
    setState(() { _seasonIdx = chosen; _loadingEps = false; });
    final sampleEpId = _focusedEpisode?.card.id ?? _detail?.resume?.target.itemId ?? _detail?.playTarget?.itemId;
    if (sampleEpId != null && sampleEpId.isNotEmpty && (_detail?.streams.isEmpty ?? true)) {
      final epDetail = await _safe<MediaDetail?>(() => data.detail(sampleEpId), null);
      if (mounted && token == _loadToken && epDetail != null) setState(() => _sampleEpDetail = epDetail);
    }
  }

  Future<SeasonEpisodes?> _fetchSeason(EmbyViewData data, String seriesId, String seasonId, int token, {bool silent = false}) async {
    try {
      final se = await data.episodes(seriesId, seasonId);
      if (!mounted || token != _loadToken) return null;
      _epCache[seasonId] = se; _epErrors.remove(seasonId);
      if (silent && mounted) setState(() {});
      return se;
    } catch (e) {
      if (mounted && token == _loadToken && !silent) _epErrors[seasonId] = e is EmbyViewFailure ? e.reason : '$e';
      return null;
    }
  }

  Future<void> _selectSeason(int index) async {
    if (index < 0 || index >= _seasons.length) return;
    final s = _seasons[index];
    if (index == _seasonIdx && _epCache.containsKey(s.id)) return;
    _focusedEpisodeNotifier.value = _epCache[s.id]?.episodes.firstOrNull;
    setState(() { _seasonIdx = index; });
    if (_epCache.containsKey(s.id)) return;
    final data = _scope?.services.data;
    if (data == null) return;
    final token = _loadToken;
    setState(() { _loadingEps = true; _epErrors.remove(s.id); });
    final se = await _fetchSeason(data, widget.itemId, s.id, token);
    if (mounted && token == _loadToken) {
      _focusedEpisodeNotifier.value = se?.episodes.firstOrNull;
      setState(() { _loadingEps = false; });
    }
  }

  Future<void> _refreshAfterPlayback() async {
    final data = _scope?.services.data, token = _loadToken;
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
    final refreshed = await Future.wait([for (final s in seasons.where((s) => cachedIds.contains(s.id))) _safe<SeasonEpisodes?>(() => data.episodes(widget.itemId, s.id), null)]);
    if (!mounted || token != _loadToken) return;
    setState(() {
      _seasons = seasons;
      for (final se in refreshed.whereType<SeasonEpisodes>()) { _epCache[se.season.id] = se; _epErrors.remove(se.season.id); }
    });
  }

  void _scheduleTheme() {
    _themeTimer?.cancel();
    if (!_isThemeEnabled || _themeMedia.songs.isEmpty || !_isCurrentRoute || _isIdle) return;
    _themeTimer = Timer(widget.themeDelay, () {
      if (!mounted || !_isCurrentRoute || !_isThemeEnabled || _themeMedia.songs.isEmpty || _isIdle) return;
      _themePlaying = true; unawaited(_scope?.services.immersion?.playTheme(_themeMedia.songs.first));
    });
  }

  void _stopTheme({bool force = false}) {
    _themeTimer?.cancel(); _themeTimer = null;
    if (force || _themePlaying) { _themePlaying = false; unawaited(_scope?.services.immersion?.stop()); }
  }

  EpisodeCard? _resolveNextUpEpisode() {
    final d = _detail;
    if (d == null || !_isSeries) return null;
    final targetId = d.resume?.target.itemId ?? d.playTarget?.itemId;
    if (targetId != null && targetId.isNotEmpty) {
      for (final se in _epCache.values) { for (final ep in se.episodes) { if (ep.card.id == targetId) return ep; } }
    }
    final eps = _curEps?.episodes;
    if (eps == null || eps.isEmpty) return null;
    return eps.where((e) => (e.resumePosition ?? Duration.zero) > Duration.zero && e.played != true).firstOrNull ?? eps.where((e) => e.played != true).firstOrNull ?? eps.first;
  }

  ({String label, String? secondary, double? progress}) _primaryButtonInfo(MediaDetail d) {
    final resume = d.resume, nextEp = _resolveNextUpEpisode(), resuming = resume != null && resume.position > Duration.zero;
    final dur = resume?.duration ?? resume?.card.duration ?? nextEp?.card.duration ?? d.card.duration;
    double? prog;
    String? rem;
    if (resuming && dur != null && dur > Duration.zero) {
      prog = (resume.position.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
      final left = dur - resume.position;
      if (left > Duration.zero) rem = '· ${evTvFormatRemaining(left)}';
    }
    if (d.card.kind == MediaKind.series) {
      final sn = resume?.card.seasonNumber ?? _curSeason?.number ?? nextEp?.card.seasonNumber;
      final en = resume?.target.episodeNumber ?? resume?.card.episodeNumber ?? d.playTarget?.episodeNumber ?? nextEp?.episodeNumber;
      final epTag = sn != null && en != null ? '第 $sn 季第 $en 集' : (en != null ? '第 $en 集' : null);
      if (resuming) return (label: epTag ?? '继续播放', secondary: rem, progress: prog);
      return (label: '播放', secondary: epTag != null ? '· $epTag' : null, progress: null);
    }
    return resuming ? (label: '继续播放', secondary: rem, progress: prog) : (label: '播放', secondary: null, progress: null);
  }

  PlayTarget _applyPreferences(PlayTarget base, {Duration? startAtOverride}) {
    final vid = _activeVersion?.id ?? base.mediaSourceId;
    return PlayTarget(
      itemId: base.itemId, startAt: startAtOverride ?? base.startAt, seriesId: base.seriesId, seasonId: base.seasonId,
      episodeNumber: base.episodeNumber, mediaSourceId: vid != null && vid.isNotEmpty ? vid : null, queueItemIds: base.queueItemIds,
      preferredSubtitleStreamIndex: _subtitleSelection.isTrack ? _subtitleSelection.streamIndex : null, preferredSubtitleOff: _subtitleSelection.isOff,
    );
  }

  Future<void> _playPrimary() async {
    final d = _detail;
    if (d == null) return;
    final resume = d.resume, nextEp = _resolveNextUpEpisode();
    final base = resume?.target ?? d.playTarget ?? (nextEp != null
        ? PlayTarget(itemId: nextEp.card.id, startAt: nextEp.resumePosition, seriesId: d.card.id, seasonId: _curSeason?.id, episodeNumber: nextEp.episodeNumber)
        : PlayTarget(itemId: d.card.id));
    final startAt = base.startAt ?? (resume != null && resume.target.itemId == base.itemId && resume.position > Duration.zero ? resume.position : null);
    await _launchPlayer(_applyPreferences(base, startAtOverride: startAt), d.card.art);
  }

  Future<void> _playEpisode(EpisodeCard ep) async {
    final d = _detail;
    if (d == null) return;
    final resume = d.resume, isResumeEp = resume != null && resume.target.itemId == ep.card.id;
    final startAt = isResumeEp ? (resume.target.startAt ?? (resume.position > Duration.zero ? resume.position : null))
        : ((ep.resumePosition ?? Duration.zero) > Duration.zero && ep.played != true ? ep.resumePosition : null);
    await _launchPlayer(_applyPreferences(PlayTarget(
      itemId: ep.card.id, startAt: startAt, seriesId: d.card.id, seasonId: _curSeason?.id ?? ep.card.seasonId, episodeNumber: ep.episodeNumber,
    )), ep.card.art);
  }

  Future<void> _launchPlayer(PlayTarget target, CardArtwork art) async {
    _stopTheme(force: true);
    final opener = _scope?.services.openPlayer;
    if (opener == null || !mounted) return;
    await opener(context, target, art: art);
    if (mounted) await _refreshAfterPlayback();
  }

  Future<void> _toggleFlag({required bool isFavorite}) async {
    final data = _scope?.services.data;
    if (data == null || (isFavorite ? _savingFavorite : _savingPlayed)) return;
    final next = !(isFavorite ? _favorite : _played);
    setState(() { if (isFavorite) { _favorite = next; _savingFavorite = true; } else { _played = next; _savingPlayed = true; } });
    try {
      isFavorite ? await data.setFavorite(widget.itemId, next) : await data.setPlayed(widget.itemId, next);
      if (mounted) setState(() { if (isFavorite) { _savingFavorite = false; } else { _savingPlayed = false; } });
    } catch (_) {
      if (mounted) setState(() { if (isFavorite) { _favorite = !next; _savingFavorite = false; } else { _played = !next; _savingPlayed = false; } });
    }
  }

  void _showModal(_DetailModal kind, FocusNode opener) {
    final nav = _scope?.nav;
    if (nav == null || _openModal != null) return;
    final token = nav.openModal(openerFocus: opener, onClose: () { if (mounted && _openModal != null) setState(() { _openModal = null; _modalToken = null; }); });
    setState(() { _openModal = kind; _modalToken = token; });
  }

  void _closeModal({bool restoreFocus = true}) {
    final token = _modalToken;
    if (token == null) return;
    setState(() { _openModal = null; _modalToken = null; });
    _scope?.nav.closeModal(token: token, restoreFocus: restoreFocus);
  }

  List<_DetailBand> _availableBands() {
    final d = _detail;
    if (d == null) return const [];
    return [
      _DetailBand.hero,
      if (_isSeries && _seasons.isNotEmpty) _DetailBand.seasons,
      if (_isSeries && (_curEps?.episodes.isNotEmpty == true || _epErrors[_curSeason?.id] != null)) _DetailBand.episodes,
      if (_similar.isNotEmpty) _DetailBand.similar,
      if (_people.isNotEmpty) _DetailBand.cast,
      if (d.collection != null || d.collectionItems.isNotEmpty) _DetailBand.collection,
    ];
  }

  void _activateBand(_DetailBand band) {
    if (_activeBand != band && mounted) setState(() => _activeBand = band);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (band == _DetailBand.hero || band == _DetailBand.seasons || band == _DetailBand.episodes) {
        if (_scroll.offset > 0.5) unawaited(_scroll.animateTo(0, duration: EvDurations.medium, curve: EvCurves.out));
        return;
      }
      final ctx = _bandKeys[band]?.currentContext;
      if (ctx != null) unawaited(Scrollable.ensureVisible(ctx, alignment: 0.30, duration: EvDurations.medium, curve: EvCurves.out));
    });
  }

  void _moveBand(_DetailBand from, int delta) {
    final bands = _availableBands(), idx = bands.indexOf(from), next = idx + delta;
    if (idx < 0 || next < 0 || next >= bands.length) return;
    final band = bands[next];
    _activateBand(band);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (band) {
        case _DetailBand.hero:
          final n = _heroBtnNodes[_lastHeroBtnIdx.clamp(0, _heroBtnNodes.length - 1)];
          if (evTvFocusUsable(n)) n.requestFocus();
        case _DetailBand.seasons:
          if (_seasonNodes.isNotEmpty) { final n = _seasonNodes[_seasonIdx.clamp(0, _seasonNodes.length - 1)]; if (evTvFocusUsable(n)) n.requestFocus(); }
        case _DetailBand.episodes:
          if (_curSeason != null && _curEps?.episodes.isNotEmpty == true) { _epCtrlFor(_curSeason!.id).focusRemembered(); } else if (evTvFocusUsable(_epRetryNode)) { _epRetryNode.requestFocus(); }
        case _DetailBand.similar: _simRailCtrl.focusRemembered();
        case _DetailBand.cast: _castRailCtrl.focusRemembered();
        case _DetailBand.collection: _collRailCtrl.focusRemembered();
      }
    });
  }

  @override
  void dispose() {
    _stopTheme();
    if (_modalToken != null) { final t = _modalToken; _modalToken = null; _scope?.nav.closeModal(token: t, restoreFocus: false); }
    _scope?.nav.removeListener(_onNavChanged); unawaited(_prefsSub?.cancel());
    for (final n in _heroBtnNodes) { n.dispose(); }
    for (final n in _seasonNodes) { n.dispose(); }
    for (final c in _epRailCtrls.values) { c.dispose(); }
    _epRetryNode.dispose(); _simRailCtrl.dispose(); _castRailCtrl.dispose(); _collRailCtrl.dispose(); _focusedEpisodeNotifier.dispose(); _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), d = _detail;
    if (_error != null && d == null) {
      return ColoredBox(color: theme.bg, child: EvTvErrorCard(
        title: '无法加载详情', description: _error is EmbyViewFailure ? (_error as EmbyViewFailure).reason : '$_error',
        onPrimaryAction: () => unawaited(_loadAll()),
      ));
    }
    if (_loading && d == null) {
      return ColoredBox(key: const Key('ev_tv_detail_loading'), color: theme.bg,
        child: Center(child: Text('正在加载…', style: theme.bodyStyle(scale.bodyFont(24), color: theme.ink3))));
    }
    if (d == null) return ColoredBox(color: theme.bg, child: const EvTvEmptyState(title: '未找到影片信息', description: '当前条目不可用或已被移除。'));

    return Stack(key: const Key('ev_tv_detail_page'), fit: StackFit.expand, children: [
      EvTvDetailBackdrop(plan: evTvBackdropPlan(d.card)),
      SingleChildScrollView(
        controller: _scroll, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.only(bottom: scale.dp(180)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _buildHeroBlock(theme, scale, d),
          if (_isSeries) _buildSeriesBlock(theme, scale, d),
          if (_similar.isNotEmpty) _buildShelf(scale, _DetailBand.similar, '相似推荐', '${_similar.length} 部', _simRailCtrl, _similar.length, 320, 300, (_, i, node, _) {
            final item = _similar[i];
            return EvTvCard.thumb(
              key: Key('ev_tv_similar_${item.id}'), focusNode: node, artwork: item.art.landscape,
              title: item.title, subtitle: item.year != null ? '${item.year}' : null, watched: item.played == true,
              onActivity: _scope?.reportActivity, onFocusChange: (f) { if (f) _activateBand(_DetailBand.similar); },
              onSelect: () => _scope?.nav.openCard(item), onPlay: () => unawaited(_launchPlayer(PlayTarget(itemId: item.id), item.art)),
            );
          }),
          if (_people.isNotEmpty) _buildShelf(scale, _DetailBand.cast, '演员与主创', '${_people.length} 位', _castRailCtrl, _people.length, 140, 280, (_, i, node, _) {
            final p = _people[i];
            return EvTvPersonCard(
              key: Key('ev_tv_cast_${p.id}'), focusNode: node, name: p.name, avatar: p.avatar,
              role: (p.character?.trim().isNotEmpty ?? false) ? p.character!.trim() : p.role,
              onActivity: _scope?.reportActivity, onFocusChange: (f) { if (f) _activateBand(_DetailBand.cast); },
              onSelect: () => _scope?.nav.push(EvTvPersonRoute(p.id, name: p.name, roleHint: p.role, sourceItem: d.card)),
            );
          }, spacingDu: 36),
          if (d.collection != null || d.collectionItems.isNotEmpty) _buildCollectionRow(scale, d),
        ]),
      ),
      if (_openModal != null) _buildModalOverlay(scale, d),
    ]);
  }

  Widget _buildShelf(
    EvTvScale scale, _DetailBand band, String title, String subtitle, EvTvHorizontalRailController ctrl,
    int count, double extentDu, double heightDu, Widget Function(BuildContext, int, FocusNode, bool) builder, {double? spacingDu}
  ) => Padding(key: _bandKeys[band], padding: EdgeInsets.only(top: scale.dp(12), bottom: scale.dp(24)), child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      EvTvDetailRowHeader(title: title, subtitle: subtitle),
      EvTvHorizontalRail(
        controller: ctrl, itemCount: count, itemExtent: scale.dp(extentDu), height: scale.dp(heightDu),
        itemSpacing: spacingDu != null ? scale.dp(spacingDu) : null,
        onExitUp: () => _moveBand(band, -1), onExitDown: () => _moveBand(band, 1), itemBuilder: builder,
      ),
    ],
  ));

  Widget _buildHeroBlock(EvTheme theme, EvTvScale scale, MediaDetail d) {
    final compact = _compactHeader, overview = d.card.overview?.trim() ?? '', primary = _primaryButtonInfo(d), act = _scope?.reportActivity;
    final totalEps = _seasons.isNotEmpty ? _seasons.fold<int>(0, (s, x) => s + (_epCache[x.id]?.episodes.length ?? x.total)) : d.episodeCount;

    KeyEventResult heroKey(int idx, KeyEvent e) {
      final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
      if (a == EvTvAction.left && idx > 0) { _heroBtnNodes[idx - 1].requestFocus(); return KeyEventResult.handled; }
      if (a == EvTvAction.right && idx + 1 < _heroBtnNodes.length) { _heroBtnNodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
      if (a == EvTvAction.down) { _moveBand(_DetailBand.hero, 1); return KeyEventResult.handled; }
      return KeyEventResult.ignored;
    }
    void onHeroFocus(int idx, bool f) { if (f) { _lastHeroBtnIdx = idx; _activateBand(_DetailBand.hero); } }

    final heroDetails = ExcludeFocus(excluding: compact, child: Column(
      key: const Key('ev_tv_detail_hero_full'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (overview.isNotEmpty) ...[
          SizedBox(height: scale.dp(18)),
          ConstrainedBox(constraints: BoxConstraints(maxWidth: scale.dp(820)), child: Text(
            overview, key: const Key('ev_tv_detail_overview'), maxLines: 3, overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(scale.bodyFont(23), color: theme.ink2, height: 1.55),
          )),
        ],
        SizedBox(height: scale.dp(30)),
        Wrap(key: const Key('ev_tv_detail_actions'), spacing: scale.dp(16), runSpacing: scale.dp(12), crossAxisAlignment: WrapCrossAlignment.start, children: [
          EvTvButton.primary(
            key: const Key('ev_tv_detail_play_btn'), focusNode: _heroBtnNodes[0], icon: EvIcons.play,
            label: primary.label, secondaryLabel: primary.secondary, progress: primary.progress,
            onFocusChange: (f) => onHeroFocus(0, f), onKeyEvent: (_, e) => heroKey(0, e), onActivity: act, onPressed: () => unawaited(_playPrimary()),
          ),
          EvTvButton.secondary(
            key: const Key('ev_tv_detail_sub_btn'), focusNode: _heroBtnNodes[1],
            icon: _subtitleSelection.isOff ? EvIcons.ccOff : EvIcons.cc, label: _subtitleSelection.chipLabel,
            onFocusChange: (f) => onHeroFocus(1, f), onKeyEvent: (_, e) => heroKey(1, e), onActivity: act, onPressed: () => _showModal(_DetailModal.subtitle, _heroBtnNodes[1]),
          ),
          EvTvActionIconButton(
            key: const Key('ev_tv_detail_fav_btn'), focusNode: _heroBtnNodes[2],
            icon: _favorite ? EvIcons.heart : EvIcons.plus, active: _favorite, focusCaption: _favorite ? '已加片单' : '加片单',
            onFocusChange: (f) => onHeroFocus(2, f), onKeyEvent: (_, e) => heroKey(2, e),
            onActivity: act, onPressed: _savingFavorite ? null : () => unawaited(_toggleFlag(isFavorite: true)),
          ),
          EvTvActionIconButton(
            key: const Key('ev_tv_detail_played_btn'), focusNode: _heroBtnNodes[3],
            icon: _played ? EvIcons.ok : EvIcons.check, active: _played, focusCaption: _played ? '已看' : '标已看',
            onFocusChange: (f) => onHeroFocus(3, f), onKeyEvent: (_, e) => heroKey(3, e),
            onActivity: act, onPressed: _savingPlayed ? null : () => unawaited(_toggleFlag(isFavorite: false)),
          ),
          EvTvActionIconButton(
            key: const Key('ev_tv_detail_more_btn'), focusNode: _heroBtnNodes[4],
            icon: EvIcons.more, focusCaption: '更多', onFocusChange: (f) => onHeroFocus(4, f),
            onKeyEvent: (_, e) => heroKey(4, e), onActivity: act, onPressed: () => _showModal(_DetailModal.more, _heroBtnNodes[4]),
          ),
        ]),
      ],
    ));

    return AnimatedPadding(
      key: _bandKeys[_DetailBand.hero], duration: EvDurations.normal, curve: EvCurves.out,
      padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(compact ? 68 : 120), scale.safeHorizontal, scale.dp(compact ? 26 : 44)),
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: scale.dp(1080)), child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EvTvDetailTitleAndMeta(
            detail: d, compact: compact, seasonsCount: _seasons.length,
            totalEpisodes: totalEps != null && totalEps > 0 ? totalEps : null, quality: _quality, activeVersion: _activeVersion,
          ),
          AnimatedCrossFade(
            duration: EvDurations.normal, firstCurve: EvCurves.out, secondCurve: EvCurves.out, sizeCurve: EvCurves.out,
            alignment: Alignment.topLeft, crossFadeState: compact ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: heroDetails,
            secondChild: Padding(
              key: const Key('ev_tv_detail_ep_header_slot'),
              padding: EdgeInsets.only(top: scale.dp(24)),
              child: ValueListenableBuilder<EpisodeCard?>(
                valueListenable: _focusedEpisodeNotifier,
                builder: (_, focusedEp, _) => EvTvEpisodeSynopsis(episode: focusedEp ?? _curEps?.episodes.firstOrNull),
              ),
            ),
          ),
        ],
      )),
    );
  }

  Widget _buildSeriesBlock(EvTheme theme, EvTvScale scale, MediaDetail d) {
    final curSeason = _curSeason, eps = _curEps?.episodes ?? const <EpisodeCard>[], epErr = curSeason != null ? _epErrors[curSeason.id] : null;
    final nextUpId = d.resume?.target.itemId ?? d.playTarget?.itemId ?? _resolveNextUpEpisode()?.card.id, act = _scope?.reportActivity;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_seasons.isNotEmpty) KeyedSubtree(key: _bandKeys[_DetailBand.seasons], child: EvTvSeasonTabsBar(
        seasons: _seasons, selectedIndex: _seasonIdx, episodesBySeason: _epCache, nodes: _seasonNodes,
        dimmed: _activeBand == _DetailBand.hero, onActivity: act, onSelect: (i) => unawaited(_selectSeason(i)),
        onFocusChanged: (_, focused) { if (focused) _activateBand(_DetailBand.seasons); },
        onExitUp: () => _moveBand(_DetailBand.seasons, -1),
        onExitDown: (focusedIdx) { if (focusedIdx != _seasonIdx) unawaited(_selectSeason(focusedIdx)); _moveBand(_DetailBand.seasons, 1); },
      )),
      SizedBox(height: scale.dp(16)),
      KeyedSubtree(key: _bandKeys[_DetailBand.episodes], child: epErr != null
          ? Padding(padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal, vertical: scale.dp(24)), child: Row(children: [
              Text('剧集加载失败：$epErr', style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink3)), SizedBox(width: scale.dp(20)),
              EvTvButton.secondary(focusNode: _epRetryNode, label: '重试', onPressed: curSeason != null ? () => unawaited(_selectSeason(_seasonIdx)) : null),
            ]))
          : (_loadingEps && eps.isEmpty)
              ? SizedBox(height: scale.dp(280), child: Padding(padding: EdgeInsets.only(left: scale.safeHorizontal, top: scale.dp(40)),
                  child: Text('正在加载分集…', style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink3))))
              : EvTvHorizontalRail(
                  key: ValueKey('ev_tv_detail_eps_${curSeason?.id ?? 'none'}'),
                  controller: curSeason != null ? _epCtrlFor(curSeason.id) : null,
                  itemCount: eps.length, itemExtent: scale.dp(320), height: scale.dp(300),
                  onExitUp: () => _moveBand(_DetailBand.episodes, -1), onExitDown: () => _moveBand(_DetailBand.episodes, 1),
                  onFocusedIndexChanged: (i) { if (i >= 0 && i < eps.length && _focusedEpisode?.card.id != eps[i].card.id) _focusedEpisodeNotifier.value = eps[i]; },
                  itemBuilder: (_, i, node, _) {
                    final ep = eps[i], watched = ep.played == true, pos = ep.resumePosition ?? Duration.zero, dur = ep.card.duration;
                    final inProg = !watched && pos > Duration.zero && dur != null && dur > Duration.zero;
                    final sub = watched ? '已看' : inProg ? evTvFormatRemaining(dur - pos) : (dur != null && dur > Duration.zero ? '${dur.inMinutes} 分钟' : null);
                    return EvTvCard.episode(
                      key: Key('ev_tv_ep_${ep.card.id}'), focusNode: node, still: ep.still.layers.isNotEmpty ? ep.still : ep.card.art.landscape,
                      episodeNumberLabel: ep.episodeNumber != null ? '${ep.episodeNumber}' : null, title: ep.card.title, subtitle: sub,
                      tag: ep.card.id == nextUpId ? '下一集' : null, watched: watched, progress: inProg ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0) : null,
                      onActivity: act, onSelect: () => unawaited(_playEpisode(ep)), onPlay: () => unawaited(_playEpisode(ep)),
                      onFocusChange: (f) { if (f) { _activateBand(_DetailBand.episodes); if (_focusedEpisode?.card.id != ep.card.id) _focusedEpisodeNotifier.value = ep; } },
                    );
                  },
                )),
      SizedBox(height: scale.dp(24)),
    ]);
  }

  Widget _buildCollectionRow(EvTvScale scale, MediaDetail d) {
    final coll = d.collection, siblings = [for (final c in (coll != null && coll.items.isNotEmpty ? coll.items : d.collectionItems)) if (c.id != d.card.id) c];
    final hasColl = coll != null, total = (hasColl ? 1 : 0) + siblings.length;
    if (total == 0) return const SizedBox.shrink();
    return _buildShelf(scale, _DetailBand.collection, '所属合集', coll != null ? '${coll.displayName} · 共 ${coll.total} 部' : '${siblings.length} 部', _collRailCtrl, total, 320, 300, (_, i, node, _) {
      if (hasColl && i == 0) {
        final art = coll.artwork != null ? ArtworkPlan(layers: [ArtworkLayer(source: coll.artwork!, fit: ArtworkFit.cover)], fallbackTitle: coll.displayName) : d.card.art.landscape;
        return EvTvCard.thumb(
          key: const Key('ev_tv_detail_collection_card'), focusNode: node, artwork: art, title: coll.displayName, subtitle: '进入合集 · 共 ${coll.total} 部',
          onActivity: _scope?.reportActivity, onFocusChange: (f) { if (f) _activateBand(_DetailBand.collection); }, onSelect: () => _scope?.nav.push(EvTvCollectionRoute(coll.id)),
        );
      }
      final item = siblings[hasColl ? i - 1 : i];
      return EvTvCard.thumb(
        key: Key('ev_tv_detail_coll_item_${item.id}'), focusNode: node, artwork: item.art.landscape, title: item.title,
        subtitle: item.year != null ? '${item.year}' : null, watched: item.played == true, onActivity: _scope?.reportActivity,
        onFocusChange: (f) { if (f) _activateBand(_DetailBand.collection); },
        onSelect: () => _scope?.nav.openCard(item), onPlay: () => unawaited(_launchPlayer(PlayTarget(itemId: item.id), item.art)),
      );
    });
  }

  Widget _buildModalOverlay(EvTvScale scale, MediaDetail d) {
    final kind = _openModal!, activeVer = _activeVersion;
    final options = kind == _DetailModal.subtitle ? [
      for (final o in buildTvDetailSubtitleOptions(
        streams: activeVer?.streams.isNotEmpty == true ? activeVer!.streams : (d.streams.isNotEmpty ? d.streams : (_sampleEpDetail?.streams ?? const [])),
        embeddedLanguages: activeVer?.embeddedSubtitleLanguages.isNotEmpty == true ? activeVer!.embeddedSubtitleLanguages
            : (d.embeddedSubtitleLanguages.isNotEmpty ? d.embeddedSubtitleLanguages : (_sampleEpDetail?.embeddedSubtitleLanguages ?? const [])),
      )) TvPopupOption(
        key: Key('ev_tv_sub_opt_${o.id}'), title: o.title, subtitle: o.subtitle, tag: o.tag,
        selected: (o.isAuto && _subtitleSelection.isAuto) || (o.isOff && _subtitleSelection.isOff) ||
            (_subtitleSelection.isTrack && (o.streamIndex != null ? _subtitleSelection.streamIndex == o.streamIndex : _subtitleSelection.streamIndex == null && _subtitleSelection.chipLabel == o.chipLabel)),
        onSelect: () {
          setState(() => _subtitleSelection = o.isAuto ? const TvDetailSubtitleSelection.auto()
              : (o.isOff ? const TvDetailSubtitleSelection.off() : TvDetailSubtitleSelection.track(streamIndex: o.streamIndex, chipLabel: o.chipLabel)));
          _closeModal();
        },
      ),
    ] : [
      for (var i = 0; i < d.versions.length; i++) () {
        final v = d.versions[i], desc = [if (v.videoRange?.trim().isNotEmpty == true) v.videoRange!.trim(), if (v.audioLabel?.trim().isNotEmpty == true) v.audioLabel!.trim(), if (v.formattedSizeGb.isNotEmpty) v.formattedSizeGb, if (v.formattedBitrateMbps.isNotEmpty) v.formattedBitrateMbps].join(' · ');
        return TvPopupOption(
          key: Key('ev_tv_ver_opt_${v.id}'), sectionHeader: i == 0 ? '片源版本' : null,
          title: v.name.trim().isNotEmpty ? v.name.trim() : v.resolution, subtitle: desc.isNotEmpty ? desc : v.resolution, tag: v.resolution, selected: activeVer?.id == v.id,
          onSelect: () { setState(() { _selectedVersionId = v.id; _quality = v.toQuality(); }); if (_scope?.services.data != null) unawaited(_scope!.services.data!.rememberMediaVersion(widget.itemId, v)); _closeModal(); },
        );
      }(),
      TvPopupOption(
        key: const Key('ev_tv_more_theme_toggle'), sectionHeader: d.versions.isNotEmpty ? '背景音乐' : null,
        title: '背景主题曲', subtitle: _isThemeEnabled ? '进入详情 1.5 秒后自动播放' : '已关闭详情页背景音乐',
        tag: _isThemeEnabled ? '开启' : '关闭', leadingIcon: EvIcons.music, selected: _isThemeEnabled,
        onSelect: () {
          final next = !_isThemeEnabled, p = _scope?.services.preferences;
          if (p != null) unawaited(p.update(p.current.copyWith(themeMusic: next, browseBgmMode: next ? BrowseBgmMode.movieTheme : BrowseBgmMode.off)));
          next ? _scheduleTheme() : _stopTheme(force: true);
          _closeModal();
        },
      ),
    ];

    return Stack(key: Key('ev_tv_detail_modal_${kind.name}'), fit: StackFit.expand, children: [
      GestureDetector(behavior: HitTestBehavior.opaque, onTap: _closeModal, child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.42))),
      Align(alignment: Alignment.center, child: EvTvDetailPopupMenu(title: kind == _DetailModal.subtitle ? '开播前选择字幕' : '更多选项', options: options, onDismiss: _closeModal, onActivity: _scope?.reportActivity)),
    ]);
  }
}
