import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Full-screen TV collection / franchise page aligned with tv4 (`b08-collection`).
class EvTvCollectionPage extends StatefulWidget {
  const EvTvCollectionPage({super.key, required this.collectionId});

  final String collectionId;

  @override
  State<EvTvCollectionPage> createState() => _EvTvCollectionPageState();
}

class _EvTvCollectionPageState extends State<EvTvCollectionPage> {
  final ScrollController _scroll = ScrollController();
  final FocusNode _backNode = FocusNode(debugLabel: 'ev_tv_coll_back');
  final List<FocusNode> _heroBtnNodes = List.generate(3, (i) => FocusNode(debugLabel: 'ev_tv_coll_btn_$i'));
  final EvTvFadeEdgeListController _railCtrl = EvTvFadeEdgeListController();
  final GlobalKey _railKey = GlobalKey(debugLabel: 'ev_tv_coll_rail_sec');

  EvTvScope? _scope;
  EmbyViewData? _attachedData;
  String? _attachedSessionId;
  int _loadToken = 0, _lastHeroBtnIdx = 0;
  bool _loading = true, _didInitialFocus = false, _savingAll = false;
  bool _sequentialPlay = false;
  String? _markAllError;
  Object? _error;
  CollectionDetail? _detail;
  final ValueNotifier<ArtworkPlan?> _overrideBackdrop = ValueNotifier<ArtworkPlan?>(null);
  Timer? _backdropTimer;

  bool get _isCurrentRoute {
    final cur = _scope?.nav.current;
    return cur == null || (cur is EvTvCollectionRoute && cur.collectionId == widget.collectionId);
  }

  bool get _canPop => _scope?.nav.canPop == true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    final changed =
        _scope == null ||
        !identical(_attachedData, scope.services.data) ||
        _attachedSessionId != scope.services.sessionId;
    _scope = scope;
    if (!changed) return;
    _attachedData = scope.services.data;
    _attachedSessionId = scope.services.sessionId;
    unawaited(_load());
  }

  @override
  void didUpdateWidget(EvTvCollectionPage old) {
    super.didUpdateWidget(old);
    if (old.collectionId == widget.collectionId) return;
    _backdropTimer?.cancel();
    _overrideBackdrop.value = null;
    _didInitialFocus = false;
    _sequentialPlay = false;
    _markAllError = null;
    unawaited(_load());
  }

  Future<void> _load({bool silent = false}) async {
    final data = _scope?.services.data;
    final id = widget.collectionId;
    final token = ++_loadToken;
    _backdropTimer?.cancel();
    if (data == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!silent && mounted) {
      _overrideBackdrop.value = null;
      setState(() {
        _loading = true;
        _error = null;
        _detail = null;
        _markAllError = null;
      });
    }
    try {
      final loaded = await data.collection(id);
      if (!mounted || token != _loadToken) return;
      setState(() {
        _detail = loaded;
        _loading = false;
        _error = null;
      });
      if (!_didInitialFocus) {
        _didInitialFocus = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _isCurrentRoute && evTvFocusUsable(_heroBtnNodes.first)) {
            _heroBtnNodes.first.requestFocus();
          }
        });
      }
    } catch (e) {
      if (mounted && token == _loadToken && !silent) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  void _scheduleFilmBackdrop(CollectionItem item) {
    _backdropTimer?.cancel();
    final plan = evTvBackdropPlan(item.card);
    if (plan.layers.isEmpty) return;
    _backdropTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _overrideBackdrop.value = plan;
    });
  }

  ArtworkPlan _resolveBackdrop(CollectionDetail d, ArtworkPlan? override) {
    if (override != null) return override;
    final own = evTvBackdropPlan(d.card);
    if (own.layers.isNotEmpty) return own;
    for (final item in d.items) {
      final p = evTvBackdropPlan(item.card);
      if (p.layers.isNotEmpty) return p;
    }
    return d.card.art.stage;
  }

  Future<void> _launchPlayer(PlayTarget target, CardArtwork art) async {
    unawaited(_scope?.services.immersion?.stop());
    final opener = _scope?.services.openPlayer;
    if (opener == null || !mounted) return;
    await opener(context, target, art: art);
    if (mounted) await _load(silent: true);
  }

  Future<void> _playNext(CollectionNextTarget next, {required bool sequential}) async {
    final d = _detail;
    if (d == null) return;
    await _launchPlayer(
      PlayTarget(
        itemId: next.item.card.id,
        startAt: next.item.isInProgress ? next.item.resume?.position : null,
        queueItemIds: sequential ? [for (var i = next.index; i < d.items.length; i++) d.items[i].card.id] : const [],
      ),
      next.item.card.art,
    );
  }

  Future<void> _toggleAllPlayed() async {
    final d = _detail;
    final data = _scope?.services.data;
    if (d == null || data == null || _savingAll || d.items.isEmpty) return;
    final nextPlayed = !d.items.every((x) => x.isDone);
    setState(() {
      _savingAll = true;
      _markAllError = null;
    });
    String? firstFailure;
    var failedCount = 0;
    for (final item in d.items) {
      if (item.isDone != nextPlayed) {
        try {
          await data.setPlayed(item.card.id, nextPlayed);
        } catch (e) {
          failedCount++;
          firstFailure ??= e is EmbyViewFailure ? e.reason : '$e';
        }
      }
    }
    // Always re-read true server state, especially on partial or full failure (C3.3.1).
    await _load(silent: true);
    if (!mounted) return;
    setState(() {
      _savingAll = false;
      if (failedCount > 0) {
        final action = nextPlayed ? '全部标为已看' : '全部标为未看';
        _markAllError = '$action失败（$failedCount 部未更新）：${firstFailure ?? '请稍后重试'}';
      } else {
        _markAllError = null;
      }
    });
  }

  void _scrollToTop() {
    if (_scroll.hasClients && _scroll.offset > 0.5) {
      unawaited(_scroll.animateTo(0, duration: EvDurations.medium, curve: EvCurves.out));
    }
  }

  void _scrollToRail() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _railKey.currentContext;
      if (ctx != null) {
        unawaited(Scrollable.ensureVisible(ctx, alignment: 0.25, duration: EvDurations.medium, curve: EvCurves.out));
      }
    });
  }

  @override
  void dispose() {
    _backdropTimer?.cancel();
    _overrideBackdrop.dispose();
    _backNode.dispose();
    for (final n in _heroBtnNodes) {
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
              child: EvTvStateBlock.error(title: '无法加载合集', failure: failure, onRetry: () => unawaited(_load())),
            ),
          ),
          if (_canPop) _buildTopLeftBackButton(theme, scale, onImage: false),
        ],
      );
    }
    if (_loading && d == null) {
      return Stack(
        key: const Key('ev_tv_collection_loading'),
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: theme.bg,
            child: const EvTvStateBlock.loading(label: '正在加载合集…'),
          ),
          if (_canPop) _buildTopLeftBackButton(theme, scale, onImage: false),
        ],
      );
    }
    if (d == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: theme.bg,
            child: const EvTvStateBlock.empty(title: '未找到合集信息', description: '当前合集不可用或已被移除。'),
          ),
          if (_canPop) _buildTopLeftBackButton(theme, scale, onImage: false),
        ],
      );
    }

    final bg = theme.bg;
    final p = theme.isPaper;
    final baseBg = p ? const Color(0xFF1F1E1C) : bg;
    return Stack(
      key: const Key('ev_tv_collection_page'),
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: ValueListenableBuilder<ArtworkPlan?>(
            valueListenable: _overrideBackdrop,
            builder: (_, override, _) {
              final backdropPlan = _resolveBackdrop(d, override);
              return Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: baseBg),
                  if (backdropPlan.layers.isNotEmpty)
                    EvTvArtwork(
                      plan: backdropPlan,
                      designWidth: 1920,
                      overrideFit: BoxFit.cover,
                      showFallbackTitle: false,
                      deferDuringFastScroll: false,
                    ),
                  // Left dark scrim so white hero typography remains legible in both themes.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: p ? const [0.0, 0.46, 0.80] : const [0.0, 0.34, 0.68],
                        colors: p
                            ? const [
                                Color.fromRGBO(20, 20, 19, 0.88),
                                Color.fromRGBO(20, 20, 19, 0.58),
                                Color.fromRGBO(20, 20, 19, 0.0),
                              ]
                            : [bg.withValues(alpha: 0.92), bg.withValues(alpha: 0.64), bg.withValues(alpha: 0.0)],
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        stops: p ? const [0.0, 0.24, 0.50] : const [0.0, 0.28, 0.58],
                        colors: [
                          bg,
                          bg.withValues(alpha: p ? 0.90 : 0.88),
                          bg.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        SingleChildScrollView(
          controller: _scroll,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: scale.dp(100)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHero(theme, scale, d),
              if (d.items.isEmpty)
                Padding(
                  padding: EdgeInsets.only(top: scale.dp(24)),
                  child: const EvTvStateBlock.empty(title: '合集里还没有影片', description: '向 Emby 合集添加影片后会显示在这里。'),
                )
              else ...[
                _buildFilmRail(theme, scale, d),
                _buildInfoStats(theme, scale, d),
              ],
            ],
          ),
        ),
        if (_canPop) _buildTopLeftBackButton(theme, scale, onImage: true),
      ],
    );
  }

  Widget _buildTopLeftBackButton(EvTheme theme, EvTvScale scale, {required bool onImage}) {
    final tokens = EvTvTokens.of(context);
    final h = scale.dp(60);
    return Positioned(
      left: scale.dp(36),
      top: scale.dp(28),
      child: EvTvFocusable(
        key: const Key('ev_tv_collection_back_btn'),
        kind: EvTvFocusKind.button,
        focusNode: _backNode,
        semanticLabel: '返回',
        onActivity: _scope?.reportActivity,
        onFocusChange: (f) {
          if (f) _scrollToTop();
        },
        onKeyEvent: (_, e) {
          if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.down && evTvFocusUsable(_heroBtnNodes.first)) {
            _heroBtnNodes.first.requestFocus();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        onSelect: () => _scope?.nav.pop(),
        builder: (_, focused) {
          final bg = focused ? tokens.focusBg : (onImage ? const Color.fromRGBO(24, 24, 29, 0.72) : theme.fill2);
          final fg = focused ? tokens.focusFg : (onImage ? const Color(0xFFFFFFFF) : tokens.ink);
          return AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.out,
            width: h,
            height: h,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: focused
                  ? null
                  : Border.all(color: onImage ? const Color.fromRGBO(255, 255, 255, 0.18) : theme.line),
              boxShadow: focused ? tokens.focusRing(scale) : null,
            ),
            child: EvIcon(EvIcons.left, size: scale.dp(26), color: fg),
          );
        },
      ),
    );
  }

  Widget _buildHero(EvTheme theme, EvTvScale scale, CollectionDetail d) {
    final onImage = theme.toOnImage();
    final tokens = EvTvTokens.of(context);
    final items = d.items;
    final seen = items.where((x) => x.isDone).length;
    final next = selectCollectionNextTarget(items);
    final allDone = items.isNotEmpty && seen == items.length;
    final act = _scope?.reportActivity;
    final years = [
      for (final x in items)
        if (x.card.year != null) x.card.year!,
    ];
    final yearSpan = years.isEmpty
        ? ''
        : (years.reduce(math.min) == years.reduce(math.max)
              ? '${years.first}'
              : '${years.reduce(math.min)}–${years.reduce(math.max)}');
    final totalMins = items.fold<int>(0, (s, x) => s + (x.card.duration?.inMinutes ?? 0));
    final scores = [
      for (final x in items)
        if (x.card.score != null && x.card.score! > 0) x.card.score!,
    ];
    final avgScore = scores.isEmpty ? null : scores.reduce((a, b) => a + b) / scores.length;

    final totalDur = evTvFormatDuration(Duration(minutes: totalMins));
    final scoreColor = evTvScoreColor(onImage);
    final segActive = theme.isPaper ? const Color(0xFFD97757) : const Color(0xFFFFFFFF);
    final barW = math.min(items.length * scale.dp(48), scale.dp(440));
    final visibleBtns = <int>[if (next != null) 0, if (next != null && items.length > 1) 1, if (items.isNotEmpty) 2];

    KeyEventResult heroKey(int btnIdx, KeyEvent e) {
      final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
      final pos = visibleBtns.indexOf(btnIdx);
      if (a == EvTvAction.left && pos > 0) {
        _heroBtnNodes[visibleBtns[pos - 1]].requestFocus();
        return KeyEventResult.handled;
      }
      if (a == EvTvAction.right && pos >= 0 && pos + 1 < visibleBtns.length) {
        _heroBtnNodes[visibleBtns[pos + 1]].requestFocus();
        return KeyEventResult.handled;
      }
      if (a == EvTvAction.up && _canPop && evTvFocusUsable(_backNode)) {
        _backNode.requestFocus();
        return KeyEventResult.handled;
      }
      if (a == EvTvAction.down && items.isNotEmpty) {
        _scrollToRail();
        _railCtrl.focusIndex(0);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(74), scale.safeHorizontal, scale.dp(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: scale.dp(1080)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(8)),
              decoration: BoxDecoration(
                color: const Color.fromRGBO(24, 24, 29, 0.72),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.16)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvIcon(EvIcons.navBox, size: scale.dp(22), color: onImage.ink),
                  SizedBox(width: scale.dp(10)),
                  Text(
                    ['系列', if (items.isNotEmpty) '${items.length} 部', if (yearSpan.isNotEmpty) yearSpan].join(' · '),
                    style: theme.bodyStyle(
                      scale.type.aux,
                      fontWeight: FontWeight.w600,
                      color: onImage.ink,
                      height: 1.0,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: scale.dp(12)),
            EvTvLogoOrTitle(
              logo: d.card.art.logo,
              title: d.displayName,
              titleKey: const Key('ev_tv_collection_title'),
              maxWidthDu: 820,
              maxHeightDu: 260,
              paperShadow: false,
              titleStyle: theme.displayStyle(scale.display(72), color: onImage.ink, height: 1.08),
            ),
            SizedBox(height: scale.dp(12)),
            Wrap(
              spacing: scale.dp(20),
              runSpacing: scale.dp(8),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (avgScore != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EvIcon(EvIcons.star, size: scale.dp(24), color: scoreColor),
                      SizedBox(width: scale.dp(6)),
                      Text(
                        avgScore.toStringAsFixed(1),
                        style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w700, color: scoreColor),
                      ),
                    ],
                  ),
                if (totalDur.isNotEmpty)
                  Text('共 $totalDur', style: theme.bodyStyle(scale.type.body, color: onImage.ink2)),
                Text('按上映顺序', style: theme.bodyStyle(scale.type.body, color: onImage.ink2)),
              ],
            ),
            if (d.card.overview?.trim().isNotEmpty == true) ...[
              SizedBox(height: scale.dp(10)),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: scale.dp(880)),
                child: Text(
                  d.card.overview!.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(scale.type.body, color: onImage.ink2, height: 1.5),
                ),
              ),
            ],
            if (items.isNotEmpty) ...[
              SizedBox(height: scale.dp(14)),
              Row(
                key: const Key('ev_tv_collection_progress'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: barW,
                    child: Row(
                      children: [
                        for (var i = 0; i < items.length; i++) ...[
                          if (i > 0) SizedBox(width: scale.dp(6)),
                          Expanded(
                            child: Container(
                              height: scale.dp(8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                color: items[i].isDone
                                    ? segActive
                                    : (items[i].isInProgress ? null : const Color.fromRGBO(255, 255, 255, 0.24)),
                                gradient: items[i].isInProgress
                                    ? LinearGradient(
                                        colors: [
                                          segActive,
                                          segActive,
                                          const Color.fromRGBO(255, 255, 255, 0.24),
                                          const Color.fromRGBO(255, 255, 255, 0.24),
                                        ],
                                        stops: const [0.0, 0.5, 0.5, 1.0],
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: scale.dp(18)),
                  Text(
                    '看过 $seen / ${items.length} 部',
                    key: const Key('ev_tv_collection_progress_text'),
                    style: theme.bodyStyle(scale.type.aux, color: onImage.ink2),
                  ),
                ],
              ),
            ],
            SizedBox(height: scale.dp(18)),
            Wrap(
              spacing: scale.dp(24),
              runSpacing: scale.dp(12),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (next != null)
                  Padding(
                    padding: EdgeInsets.only(right: scale.dp(12)),
                    child: _buildPrimaryPlayButton(
                      theme,
                      tokens,
                      scale,
                      next,
                      heroKey: (e) => heroKey(0, e),
                      onActivity: act,
                    ),
                  ),
                if (next != null && items.length > 1)
                  EvTvPill(
                    key: const Key('ev_tv_collection_seq_btn'),
                    focusNode: _heroBtnNodes[1],
                    icon: _sequentialPlay ? EvIcons.check : EvIcons.stack,
                    label: '按顺序连播',
                    selected: _sequentialPlay,
                    minHeightDu: 60,
                    onFocusChange: (f) {
                      if (f) {
                        _lastHeroBtnIdx = 1;
                        _scrollToTop();
                      }
                    },
                    onKeyEvent: (_, e) => heroKey(1, e),
                    onActivity: act,
                    onPressed: () => setState(() => _sequentialPlay = !_sequentialPlay),
                  ),
                if (items.isNotEmpty)
                  _buildMarkAllButton(
                    theme,
                    tokens,
                    scale,
                    allDone: allDone,
                    heroKey: (e) => heroKey(2, e),
                    onActivity: act,
                  ),
              ],
            ),
            if (_markAllError != null && _markAllError!.isNotEmpty) ...[
              SizedBox(height: scale.dp(14)),
              Text(
                _markAllError!,
                key: const Key('ev_tv_collection_mark_all_error'),
                style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: evTvErrorColor(theme)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryPlayButton(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    CollectionNextTarget next, {
    required KeyEventResult Function(KeyEvent) heroKey,
    VoidCallback? onActivity,
  }) {
    final h = scale.dp(64);
    final prog = next.item.isInProgress ? next.item.resumeFraction : null;
    return EvTvFocusable(
      key: const Key('ev_tv_collection_play_btn'),
      kind: EvTvFocusKind.button,
      focusNode: _heroBtnNodes[0],
      onSelect: () => unawaited(_playNext(next, sequential: _sequentialPlay)),
      onFocusChange: (f) {
        if (f) {
          _lastHeroBtnIdx = 0;
          _scrollToTop();
        }
      },
      onKeyEvent: (_, e) => heroKey(e),
      onActivity: onActivity,
      semanticLabel: '${next.buttonLabel} ${next.item.card.title}',
      builder: (_, focused) {
        final bg = theme.isPaper ? (focused ? tokens.focusBg : const Color(0xFFB5532F)) : tokens.focusBg;
        final fg = theme.isPaper ? const Color(0xFFFAF9F5) : tokens.focusFg;
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: h,
          padding: EdgeInsets.symmetric(horizontal: scale.dp(24)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvIcon(EvIcons.play, size: scale.dp(26), color: fg),
                  SizedBox(width: scale.dp(10)),
                  Text(
                    next.buttonLabel,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w700, color: fg, height: 1.0),
                  ),
                  SizedBox(width: scale.dp(8)),
                  Flexible(
                    child: Text(
                      '· ${next.item.card.title}',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(
                        scale.type.aux,
                        fontWeight: FontWeight.w500,
                        color: fg.withValues(alpha: 0.78),
                        height: 1.0,
                      ),
                    ),
                  ),
                ],
              ),
              if (prog != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: scale.dp(6),
                  height: scale.dp(4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(scale.dp(2)),
                    child: ColoredBox(
                      color: fg.withValues(alpha: 0.25),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: prog.clamp(0.0, 1.0),
                          child: ColoredBox(color: fg.withValues(alpha: 0.85)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMarkAllButton(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale, {
    required bool allDone,
    required KeyEventResult Function(KeyEvent) heroKey,
    VoidCallback? onActivity,
  }) {
    final h = scale.dp(60);
    final enabled = !_savingAll;
    return EvTvFocusable(
      key: const Key('ev_tv_collection_mark_all_btn'),
      kind: EvTvFocusKind.button,
      focusNode: _heroBtnNodes[2],
      canRequestFocus: enabled,
      semanticLabel: allDone ? '全部标为未看' : '全部标为已看',
      onFocusChange: (f) {
        if (f) {
          _lastHeroBtnIdx = 2;
          _scrollToTop();
        }
      },
      onKeyEvent: (_, e) => heroKey(e),
      onActivity: onActivity,
      onSelect: enabled ? () => unawaited(_toggleAllPlayed()) : null,
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (allDone ? tokens.accent : const Color.fromRGBO(24, 24, 29, 0.72));
        final fg = focused ? tokens.focusFg : const Color(0xFFFFFFFF);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.out,
              width: h,
              height: h,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: enabled ? bg : bg.withValues(alpha: 0.45),
                shape: BoxShape.circle,
                border: (focused || allDone) ? null : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.18)),
                boxShadow: focused ? tokens.focusRing(scale) : null,
              ),
              child: EvIcon(allDone ? EvIcons.ok : EvIcons.check, size: scale.dp(26), color: fg),
            ),
            if (focused) ...[
              SizedBox(width: scale.dp(12)),
              Text(
                allDone ? '全部标为未看' : '全部标为已看',
                style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF)),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildFilmRail(EvTheme theme, EvTvScale scale, CollectionDetail d) {
    final tokens = EvTvTokens.of(context);
    final nav = _scope?.nav;
    final act = _scope?.reportActivity;
    final items = d.items;

    return Column(
      key: _railKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(8), scale.safeHorizontal, scale.dp(16)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text('按上映顺序', style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.1)),
              SizedBox(width: scale.dp(16)),
              Text('${items.length} 部', style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted)),
            ],
          ),
        ),
        EvTvFadeEdgeList(
          key: const Key('ev_tv_collection_film_rail'),
          controller: _railCtrl,
          itemCount: items.length,
          itemExtent: scale.dp(804),
          height: scale.dp(504),
          spacingDu: 40,
          padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
          onActivity: act,
          onExitUp: () {
            _scrollToTop();
            final n = _heroBtnNodes[_lastHeroBtnIdx.clamp(0, _heroBtnNodes.length - 1)];
            if (evTvFocusUsable(n)) {
              n.requestFocus();
            } else if (evTvFocusUsable(_heroBtnNodes.first)) {
              _heroBtnNodes.first.requestFocus();
            }
          },
          itemBuilder: (_, i, node) {
            final item = items[i];
            final card = item.card;
            final seq = (i + 1).toString().padLeft(2, '0');
            final sub = [
              if (card.year != null) '${card.year}',
              if (card.duration != null && card.duration!.inMinutes > 0) evTvFormatDuration(card.duration!),
              if (card.score != null && card.score! > 0) '★ ${card.score!.toStringAsFixed(1)}',
            ].join(' · ');
            final cardW = scale.dp(680);
            final cardH = scale.dp(382);
            final radius = BorderRadius.circular(scale.dp(16));
            final progress = item.isInProgress ? item.resumeFraction : null;
            return Padding(
              padding: EdgeInsets.only(top: scale.dp(14)),
              child: EvTvFocusable(
                key: Key('ev_tv_collection_film_${card.id}'),
                kind: EvTvFocusKind.card,
                enableScale: false,
                focusNode: node,
                semanticLabel: '$seq ${card.title}',
                onActivity: act,
                onFocusChange: (f) {
                  if (f) {
                    _scrollToRail();
                    _scheduleFilmBackdrop(item);
                  }
                },
                onSelect: () => nav?.push(EvTvDetailRoute(card.id)),
                onPlay: () => unawaited(
                  _launchPlayer(
                    PlayTarget(itemId: card.id, startAt: item.isInProgress ? item.resume?.position : null),
                    card.art,
                  ),
                ),
                builder: (_, focused) => Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: scale.dp(104),
                      child: Text(
                        seq,
                        maxLines: 1,
                        softWrap: false,
                        style: theme
                            .displayStyle(
                              scale.display(84),
                              color: focused ? tokens.ink : theme.ink4,
                              height: 0.9,
                            )
                            .copyWith(
                              fontWeight: theme.isPaper ? FontWeight.w500 : FontWeight.w800,
                              letterSpacing: -scale.dp(3),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                      ),
                    ),
                    SizedBox(width: scale.dp(20)),
                    SizedBox(
                      width: cardW,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnimatedScale(
                            scale: focused ? 1.03 : 1.0,
                            duration: EvDurations.fast,
                            curve: EvCurves.out,
                            child: Container(
                              width: cardW,
                              height: cardH,
                              decoration: BoxDecoration(
                                color: theme.cardBg,
                                borderRadius: radius,
                                boxShadow: focused ? tokens.focusRing(scale) : null,
                              ),
                              child: EvTvArtwork(
                                plan: card.art.landscape.layers.isNotEmpty ? card.art.landscape : card.art.stage,
                                width: cardW,
                                height: cardH,
                                designWidth: 680,
                                borderRadius: radius,
                                showFallbackTitle: false,
                                overlay: (item.isDone || progress != null)
                                    ? Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (item.isDone)
                                            Positioned(
                                              right: scale.dp(14),
                                              top: scale.dp(14),
                                              child: Container(
                                                width: scale.dp(34),
                                                height: scale.dp(34),
                                                alignment: Alignment.center,
                                                decoration: const BoxDecoration(
                                                  color: Color.fromRGBO(0, 0, 0, 0.55),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: EvIcon(
                                                  EvIcons.check,
                                                  size: scale.dp(20),
                                                  color: const Color(0xFFFFFFFF),
                                                ),
                                              ),
                                            ),
                                          if (progress != null)
                                            Positioned(
                                              left: scale.dp(16),
                                              right: scale.dp(16),
                                              bottom: scale.dp(16),
                                              height: scale.dp(5),
                                              child: ClipRRect(
                                                borderRadius: BorderRadius.circular(scale.dp(3)),
                                                child: ColoredBox(
                                                  color: const Color.fromRGBO(255, 255, 255, 0.30),
                                                  child: Align(
                                                    alignment: Alignment.centerLeft,
                                                    child: FractionallySizedBox(
                                                      widthFactor: progress.clamp(0.0, 1.0),
                                                      child: const ColoredBox(color: Color(0xFFFFFFFF)),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      )
                                    : null,
                              ),
                            ),
                          ),
                          SizedBox(height: scale.dp(14)),
                          Text(
                            card.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyStyle(
                              scale.type.label,
                              fontWeight: FontWeight.w600,
                              color: focused ? tokens.ink : theme.ink2,
                              height: 1.15,
                            ),
                          ),
                          if (sub.isNotEmpty) ...[
                            SizedBox(height: scale.dp(4)),
                            Text(
                              sub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted, height: 1.15),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildInfoStats(EvTheme theme, EvTvScale scale, CollectionDetail d) {
    final tokens = EvTvTokens.of(context);
    final items = d.items;
    final years = [
      for (final x in items)
        if (x.card.year != null) x.card.year!,
    ];
    final yearSpan = years.isEmpty
        ? '—'
        : (years.reduce(math.min) == years.reduce(math.max)
              ? '${years.first}'
              : '${years.reduce(math.min)} – ${years.reduce(math.max)}');
    final totalMins = items.fold<int>(0, (s, x) => s + (x.card.duration?.inMinutes ?? 0));
    final totalDur = totalMins > 0 ? evTvFormatDuration(Duration(minutes: totalMins)) : '—';
    final scores = [
      for (final x in items)
        if (x.card.score != null && x.card.score! > 0) x.card.score!,
    ];
    final avg = scores.isEmpty ? '—' : '★ ${(scores.reduce((a, b) => a + b) / scores.length).toStringAsFixed(1)}';

    final facts = <(String, String)>[
      ('部数', '${items.length} 部'),
      ('年代', yearSpan),
      ('总片长', totalDur),
      ('平均评分', avg),
      ('来源', 'Emby 合集「${d.rawName.isNotEmpty ? d.rawName : d.displayName}」'),
      ('排序', '按上映年份，同年按片名'),
    ];

    return Padding(
      key: const Key('ev_tv_collection_info'),
      padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(32), scale.safeHorizontal, scale.dp(32)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(height: 1, color: theme.line),
          SizedBox(height: scale.dp(24)),
          Text('信息', style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.1)),
          SizedBox(height: scale.dp(18)),
          Wrap(
            spacing: scale.dp(48),
            runSpacing: scale.dp(18),
            children: [
              for (final (k, v) in facts)
                SizedBox(
                  width: scale.dp(460),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(k, style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted)),
                      SizedBox(height: scale.dp(4)),
                      Text(
                        v,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: tokens.ink),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
