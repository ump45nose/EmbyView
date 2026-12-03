import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/ev_tv_home_stage.dart';
import 'package:moonfin/embyview/ui/tv/home/ev_tv_home_support.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

enum _HomeRowStyle { continueWatching, poster, thumb }

class _HomeRowData {
  const _HomeRowData({required this.id, required this.title, required this.style, this.countLabel, this.resumeItems = const [], this.cards = const []});
  final String id, title;
  final _HomeRowStyle style;
  final String? countLabel;
  final List<ResumeCard> resumeItems;
  final List<MediaCard> cards;
  int get length => style == _HomeRowStyle.continueWatching ? resumeItems.length : cards.length;
  MediaCard cardAt(int index) => style == _HomeRowStyle.continueWatching ? resumeItems[index].card : cards[index];
  bool get isPoster => style == _HomeRowStyle.poster;
}

/// TV Home page aligning with `.spec/mockups/tv.html` (`home`, `homeDown`, `homeNav`).
class EvTvHomePage extends StatefulWidget {
  const EvTvHomePage({super.key, this.route = const EvTvHomeRoute(), this.themeController, this.saverFeed, this.themeDelay = const Duration(milliseconds: 1500)});

  final EvTvHomeRoute route;
  final EvTvHomeThemeController? themeController;
  final EvTvSaverFeed? saverFeed;
  final Duration themeDelay;

  @override
  State<EvTvHomePage> createState() => _EvTvHomePageState();
}

class _EvTvHomePageState extends State<EvTvHomePage> {
  final FocusNode _contentFocus = FocusNode(debugLabel: 'ev_tv_home_content');
  final Map<String, EvTvHorizontalRailController> _rails = {};
  final Set<String> _loadedCardIds = {};

  EvTvScope? _scope;
  EvTvRouteEntry? _homeEntry;
  String? _boundSessionId;
  EmbyViewData? _boundData;
  ShelfSort? _lastSeriesSort;
  StreamSubscription<LocalPreferences>? _prefSub;
  StreamSubscription<ImmersionSnapshot>? _immSub;

  List<_HomeRowData> _rows = const [];
  bool _loading = true, _contentFocused = true, _initialFocusPending = true, _wasHomeActive = true;
  Object? _error;
  int _loadToken = 0, _activeRow = 0, _themeReqToken = 0;
  final ValueNotifier<MediaCard?> _stageCardNotifier = ValueNotifier<MediaCard?>(null);
  Timer? _themeTimer;
  String? _playingThemeItemId;

  MediaCard? get _stageCard => _stageCardNotifier.value;

  bool get _isHomeActive => mounted && (_scope?.nav.current is EvTvHomeRoute);
  bool get _isThemeEnabled {
    final p = _scope?.services.preferences.current;
    return p != null && p.themeMusic && p.browseBgmMode != BrowseBgmMode.off;
  }

  EvTvHorizontalRailController _railFor(String id) => _rails.putIfAbsent(id, EvTvHorizontalRailController.new);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    final first = _scope == null;
    final changed = _boundSessionId != scope.services.sessionId || !identical(_boundData, scope.services.data);
    if (!identical(_scope?.holdScroll, scope.holdScroll)) {
      _scope?.holdScroll.removeListener(_onHoldScroll);
      scope.holdScroll.addListener(_onHoldScroll);
    }
    if (!identical(_scope?.nav, scope.nav)) {
      _scope?.nav.removeListener(_onNavChanged);
      scope.nav.addListener(_onNavChanged);
    }
    _scope = scope;
    _bindHomeBack(scope.nav);
    if (first || changed) {
      _boundSessionId = scope.services.sessionId;
      _boundData = scope.services.data;
      _lastSeriesSort = scope.services.preferences.current.seriesSort;
      _attachStreams(scope.services);
      unawaited(_load());
    }
  }

  void _bindHomeBack(EvTvNavController nav) {
    final entry = nav.stack.where((e) => e.route is EvTvHomeRoute).lastOrNull;
    if (identical(_homeEntry, entry)) {
      if (entry != null && entry.onLocalBack == null) entry.onLocalBack = _handleLocalBack;
      return;
    }
    if (_homeEntry?.onLocalBack == _handleLocalBack) _homeEntry!.onLocalBack = null;
    _homeEntry = entry;
    _homeEntry?.onLocalBack = _handleLocalBack;
  }

  bool _handleLocalBack() {
    if (_activeRow <= 0) return false;
    _moveRow(0);
    return true;
  }

  void _syncTopBarHidden() {
    final nav = _scope?.nav;
    if (nav == null || !mounted || !_isHomeActive) return;
    final shouldHide = !_loading && _error == null && _rows.isNotEmpty && _activeRow > 0 && _contentFocused;
    nav.setTopBarHidden(shouldHide);
  }

  void _attachStreams(EmbyViewServices services) {
    unawaited(_prefSub?.cancel());
    unawaited(_immSub?.cancel());
    _prefSub = services.preferences.changes.listen((prefs) {
      if (!mounted) return;
      if (!prefs.themeMusic || prefs.browseBgmMode == BrowseBgmMode.off) _stopTheme();
      if (_lastSeriesSort != prefs.seriesSort) { _lastSeriesSort = prefs.seriesSort; unawaited(_load()); }
    });
    _immSub = services.immersion?.changes.listen((snap) { if (mounted) widget.themeController?.syncImmersion(snap); });
  }

  void _onNavChanged() {
    if (!mounted) return;
    final nav = _scope?.nav;
    if (nav != null) _bindHomeBack(nav);
    final homeNow = _isHomeActive;
    if (_wasHomeActive && !homeNow) { _stopTheme(); }
    else if (!_wasHomeActive && homeNow) {
      if (_stageCard != null) _armThemeTimer(_stageCard!, delay: widget.themeDelay);
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncTopBarHidden());
    }
    _wasHomeActive = homeNow;
  }

  void _onHoldScroll() {
    final hold = _scope?.holdScroll;
    if (!mounted || hold == null) return;
    if (hold.isFastScrolling) { _themeTimer?.cancel(); _themeTimer = null; return; }
    final settled = hold.settledStageItem;
    if (settled is MediaCard && _loadedCardIds.contains(settled.id) && _stageCard?.id != settled.id) {
      _stageCardNotifier.value = settled;
      final rem = widget.themeDelay - hold.stageSettleDelay;
      _armThemeTimer(settled, delay: rem > Duration.zero ? rem : Duration.zero);
    }
  }

  Future<void> _load() async {
    final scope = _scope, data = scope?.services.data;
    if (scope == null || data == null) { if (mounted) setState(() { _loading = false; _rows = const []; _error = null; }); return; }
    final token = ++_loadToken;
    setState(() { _loading = true; _error = null; });
    try {
      final home = await data.home(seriesSort: scope.services.preferences.current.seriesSort);
      if (!mounted || token != _loadToken) return;
      if (home.zones.isNotEmpty && scope.nav.zones.isEmpty) scope.nav.setZones(home.zones);
      widget.saverFeed?.updateFromHome(home);
      final rows = _buildRows(home);
      _loadedCardIds..clear()..addAll(rows.expand((r) => [for (var i = 0; i < r.length; i++) r.cardAt(i).id]));
      final initial = rows.isNotEmpty ? rows.first.cardAt(0) : (home.recommendations.isNotEmpty ? home.recommendations.first.card : null);
      _stageCardNotifier.value = initial;
      setState(() {
        _rows = rows; _activeRow = 0;
        _loading = false; _error = null; _initialFocusPending = rows.isNotEmpty;
      });
      _syncTopBarHidden();
      if (initial != null) {
        scope.holdScroll.reportStageCandidate(initial, immediate: true);
        _armThemeTimer(initial, delay: widget.themeDelay);
      }
      if (rows.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _rows.isEmpty) return;
          if (_isHomeActive && !scope.nav.hasOpenModal) {
            _initialFocusPending = false;
            _railFor(_rows.first.id).focusRemembered();
          } else {
            setState(() {
              _initialFocusPending = false;
              _contentFocused = _contentFocus.hasFocus;
            });
            _syncTopBarHidden();
          }
        });
      }
    } catch (e) {
      if (!mounted || token != _loadToken) return;
      setState(() { _loading = false; _error = e; _rows = const []; });
      _syncTopBarHidden();
    }
  }

  List<_HomeRowData> _buildRows(HomeData home) {
    final rows = <_HomeRowData>[];
    if (home.continueWatching.isNotEmpty) {
      rows.add(_HomeRowData(
        id: 'continue_watching', title: '继续观看', style: _HomeRowStyle.continueWatching,
        countLabel: '${home.continueWatching.length} 部', resumeItems: home.continueWatching,
      ));
    }
    void addShelf(HomeShelf? s, String fallback, _HomeRowStyle style) {
      if (s == null || s.items.isEmpty) return;
      rows.add(_HomeRowData(id: s.id, title: s.title.isNotEmpty ? s.title : fallback, style: style, countLabel: '${s.total ?? s.items.length} 部', cards: s.items));
    }
    addShelf(home.recentMovies, '最近添加 · 电影', _HomeRowStyle.poster);
    addShelf(home.anime, '番剧', _HomeRowStyle.thumb);
    addShelf(home.series, '剧集', _HomeRowStyle.thumb);
    addShelf(home.documentaries, '纪录', _HomeRowStyle.thumb);
    addShelf(home.collections, '合集', _HomeRowStyle.poster);
    void addSpread(FeatureSpread? sp, String title) {
      if (sp == null || sp.posters.isEmpty) return;
      rows.add(_HomeRowData(id: 'feature_${sp.feature.name}', title: title, style: _HomeRowStyle.poster, countLabel: '${sp.total} 部', cards: sp.posters));
    }
    addSpread(home.shortHighRated, '短小精悍 · 高分');
    addSpread(home.uhdDolbyVision, '4K · 杜比视界');
    return rows;
  }

  void _onCardFocused(int rowIdx, int cardIdx) {
    if (rowIdx < 0 || rowIdx >= _rows.length) return;
    final row = _rows[rowIdx];
    if (cardIdx < 0 || cardIdx >= row.length) return;
    final card = row.cardAt(cardIdx);
    if (_activeRow != rowIdx) { setState(() => _activeRow = rowIdx); _syncTopBarHidden(); }
    if (_stageCard?.id != card.id) {
      _themeTimer?.cancel(); _themeTimer = null;
      _scope?.holdScroll.reportStageCandidate(card);
    } else if (_playingThemeItemId != card.id && _themeTimer == null) {
      _armThemeTimer(card, delay: widget.themeDelay);
    }
  }

  void _moveRow(int nextRow) {
    if (nextRow < 0) {
      if (_contentFocused) {
        setState(() => _contentFocused = false);
        _syncTopBarHidden();
      }
      _scope?.requestTopBarFocus();
      return;
    }
    if (nextRow >= _rows.length) return;
    setState(() => _activeRow = nextRow);
    _syncTopBarHidden();
    final row = _rows[nextRow];
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _railFor(row.id).focusRemembered(); });
  }

  void _openDetail(MediaCard card) {
    _stopTheme();
    final nav = _scope?.nav;
    if (nav == null) return;
    if (card.kind == MediaKind.episode && card.seriesId?.isNotEmpty == true) { nav.push(EvTvDetailRoute(card.seriesId!)); return; }
    nav.openCard(card);
  }

  void _openPlayerForResume(ResumeCard resume) {
    _stopTheme();
    final opener = _scope?.services.openPlayer;
    opener != null ? unawaited(opener(context, resume.target, art: resume.card.art)) : _openDetail(resume.card);
  }

  void _openPlayerForCard(MediaCard card) {
    final opener = _scope?.services.openPlayer;
    if (opener != null && (card.kind == MediaKind.movie || card.kind == MediaKind.episode)) {
      _stopTheme(); unawaited(opener(context, PlayTarget(itemId: card.id), art: card.art)); return;
    }
    _openDetail(card);
  }

  bool get _isIdle => _scope?.services.idle?.snapshot.isIdle == true;

  void _armThemeTimer(MediaCard card, {required Duration delay}) {
    _themeTimer?.cancel(); _themeTimer = null;
    if (!_isHomeActive || !_isThemeEnabled || _isIdle || _scope?.holdScroll.isFastScrolling == true) return;
    _themeTimer = Timer(delay, () => unawaited(_fetchAndPlayTheme(card)));
  }

  Future<void> _fetchAndPlayTheme(MediaCard card) async {
    final scope = _scope, data = scope?.services.data, imm = scope?.services.immersion;
    if (!mounted || scope == null || data == null || imm == null) return;
    if (!_isHomeActive || !_isThemeEnabled || _isIdle || scope.holdScroll.isFastScrolling || _stageCard?.id != card.id) return;
    final token = ++_themeReqToken;
    try {
      final media = await data.themeMedia(card.id);
      if (!mounted || token != _themeReqToken || !_isHomeActive || !_isThemeEnabled || _isIdle || scope.holdScroll.isFastScrolling) return;
      if (media.songs.isEmpty) { _playingThemeItemId = null; widget.themeController?.clear(); await imm.stop(); return; }
      _playingThemeItemId = card.id;
      await imm.playTheme(media.songs.first);
      if (mounted && token == _themeReqToken && _isHomeActive) {
        widget.themeController?.setPlaying(itemId: card.id, title: card.title, muted: imm.snapshot.themeMuted);
      }
    } catch (_) {
      if (mounted && token == _themeReqToken) { _playingThemeItemId = null; widget.themeController?.clear(); }
    }
  }

  void _stopTheme() {
    _themeTimer?.cancel(); _themeTimer = null; _themeReqToken++; _playingThemeItemId = null;
    widget.themeController?.clear();
    final imm = _scope?.services.immersion;
    if (imm != null) unawaited(imm.stop());
  }

  @override
  void dispose() {
    _stopTheme();
    if (_homeEntry?.onLocalBack == _handleLocalBack) _homeEntry!.onLocalBack = null;
    _scope?.holdScroll.removeListener(_onHoldScroll);
    _scope?.nav.removeListener(_onNavChanged);
    unawaited(_prefSub?.cancel());
    unawaited(_immSub?.cancel());
    for (final c in _rails.values) { c.dispose(); }
    _stageCardNotifier.dispose();
    _contentFocus.dispose();
    super.dispose();
  }

  Widget _upToTopBar(EvTvScope scope, Widget child) => Focus(
    skipTraversal: true,
    onKeyEvent: (_, e) {
      if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.up) { scope.requestTopBarFocus(); return KeyEventResult.handled; }
      return KeyEventResult.ignored;
    },
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context);
    if (_loading) {
      return ColoredBox(key: const Key('ev_tv_home_loading'), color: theme.bg,
        child: Center(child: Text('正在载入片库…', style: theme.bodyStyle(scale.bodyFont(24), color: theme.ink3))));
    }
    if (_error != null) {
      final msg = _error is EmbyViewFailure ? (_error! as EmbyViewFailure).reason : '无法连接媒体库，请稍后重试。';
      return ColoredBox(color: theme.bg, child: _upToTopBar(scope, EvTvErrorCard(title: '首页加载失败', description: msg, onPrimaryAction: () => unawaited(_load()))));
    }
    if (_rows.isEmpty) {
      return ColoredBox(color: theme.bg, child: _upToTopBar(scope, EvTvEmptyState(
        title: '片库里还没有影片', description: '可以在 Emby 服务器添加媒体库，或从右上角头像切换账号。',
        actionLabel: '重新加载', actionIcon: EvIcons.refresh, onAction: () => unawaited(_load()),
      )));
    }

    final compact = _activeRow > 0, dimmed = !_contentFocused && !_initialFocusPending, row = _rows[_activeRow];
    final activeTopDu = compact ? 445.0 : (row.isPoster ? 545.0 : 645.0);
    final nextTopDu = compact ? (row.isPoster ? 930.0 : 820.0) : (row.isPoster ? 1015.0 : 990.0);

    return Focus(
      focusNode: _contentFocus, skipTraversal: true, canRequestFocus: false,
      onFocusChange: (f) {
        if (_contentFocused != f && mounted) {
          setState(() => _contentFocused = f);
          _syncTopBarHidden();
        }
      },
      child: ColoredBox(
        key: const Key('ev_tv_home_page'), color: theme.bg,
        child: Stack(fit: StackFit.expand, clipBehavior: Clip.hardEdge, children: [
          ValueListenableBuilder<MediaCard?>(
            valueListenable: _stageCardNotifier,
            builder: (_, stageCard, _) => EvTvHomeStage(
              card: stageCard, compact: compact, dimmed: dimmed, showResumeHint: row.style == _HomeRowStyle.continueWatching,
            ),
          ),
          if (_activeRow > 0)
            Positioned(
              key: Key('ev_tv_home_prev_row_${_rows[_activeRow - 1].id}'), left: 0, right: 0, top: scale.dp(380),
              child: IgnorePointer(child: _buildRowHeader(
                theme, scale, _rows[_activeRow - 1], showCount: false,
                titleColor: theme.ink.withValues(alpha: dimmed ? 0.25 : 0.45),
              )),
            ),
          AnimatedPositioned(
            key: const Key('ev_tv_home_active_row_pos'), duration: EvDurations.medium, curve: EvCurves.out,
            left: 0, right: 0, top: scale.dp(activeTopDu),
            child: _buildShelf(theme, scale, scope, _activeRow, isActive: true),
          ),
          if (_activeRow + 1 < _rows.length)
            AnimatedPositioned(
              key: Key('ev_tv_home_peek_row_${_rows[_activeRow + 1].id}'), duration: EvDurations.medium, curve: EvCurves.out,
              left: 0, right: 0, top: scale.dp(nextTopDu),
              child: IgnorePointer(child: ExcludeFocus(child: Stack(children: [
                _buildShelf(theme, scale, scope, _activeRow + 1, isActive: false),
                if (!dimmed)
                  Positioned.fill(child: ColoredBox(color: theme.bg.withValues(alpha: 0.08))),
              ]))),
            ),
          if (dimmed)
            Positioned.fill(
              key: const Key('ev_tv_home_dim_scrim'),
              child: IgnorePointer(child: ColoredBox(color: theme.bg.withValues(alpha: 0.42))),
            ),
        ]),
      ),
    );
  }

  Widget _buildRowHeader(EvTheme theme, EvTvScale scale, _HomeRowData row, {bool showCount = true, Color? titleColor}) => Padding(
    padding: EdgeInsets.only(left: scale.safeHorizontal),
    child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
      Text(row.title, style: theme.shelfStyle(scale.displayFont(26), color: titleColor ?? theme.ink)),
      if (showCount && row.countLabel != null) ...[
        SizedBox(width: scale.dp(14)),
        Text(row.countLabel!, style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w500, color: theme.ink3)),
      ],
    ]),
  );

  Widget _buildShelf(EvTheme theme, EvTvScale scale, EvTvScope scope, int rowIndex, {required bool isActive}) {
    final row = _rows[rowIndex], isPoster = row.isPoster, ctrl = _railFor(row.id);
    return Column(
      key: Key('ev_tv_home_row_${row.id}'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildRowHeader(theme, scale, row),
        EvTvHorizontalRail(
          key: ValueKey('ev_tv_home_rail_${row.id}'), controller: isActive ? ctrl : null, initialFocusedIndex: ctrl.focusedIndex,
          itemCount: row.length, itemExtent: scale.dp(isPoster ? 200 : 320), itemSpacing: scale.dp(32),
          height: scale.dp(isPoster ? 440 : 320),
          padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(28), scale.safeHorizontal, scale.dp(24)),
          onFocusedIndexChanged: isActive ? (i) => _onCardFocused(rowIndex, i) : null,
          onExitUp: isActive ? () => _moveRow(rowIndex - 1) : null,
          onExitDown: isActive ? () => _moveRow(rowIndex + 1) : null,
          itemBuilder: (_, i, node, _) => _buildCard(row, i, node, scope),
        ),
      ],
    );
  }

  Widget _buildCard(_HomeRowData row, int index, FocusNode node, EvTvScope scope) {
    if (row.style == _HomeRowStyle.continueWatching) {
      final r = row.resumeItems[index];
      final t = r.card.seriesName?.trim().isNotEmpty == true ? r.card.seriesName!.trim() : r.card.title;
      return EvTvCard.thumb(
        key: Key('ev_tv_home_resume_${r.card.id}'), artwork: r.card.art.landscape, title: t,
        subtitle: evTvFormatResumeSubtitle(r), progress: evTvResumeProgress(r), focusNode: node,
        onActivity: scope.reportActivity, onSelect: () => _openDetail(r.card), onPlay: () => _openPlayerForResume(r),
      );
    }
    final card = row.cards[index], sub = card.year != null ? '${card.year}' : null;
    if (row.isPoster) {
      return EvTvCard.poster(
        key: Key('ev_tv_home_card_${row.id}_${card.id}'), artwork: card.art.poster, title: card.title, subtitle: sub,
        watched: card.played == true, showLabelsOnlyWhenFocused: true, focusNode: node,
        onActivity: scope.reportActivity, onSelect: () => _openDetail(card), onPlay: () => _openPlayerForCard(card),
      );
    }
    return EvTvCard.thumb(
      key: Key('ev_tv_home_card_${row.id}_${card.id}'), artwork: card.art.landscape, title: card.title, subtitle: sub,
      watched: card.played == true, showLabelsOnlyWhenFocused: true, focusNode: node,
      onActivity: scope.reportActivity, onSelect: () => _openDetail(card), onPlay: () => _openPlayerForCard(card),
    );
  }
}
