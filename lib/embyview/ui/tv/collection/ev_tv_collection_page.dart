import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Full-screen TV collection / franchise page mirroring Mac's `EvCollectionPage`
/// scaled for TV with D-pad focus and dual Cinema/Paper theme support.
class EvTvCollectionPage extends StatefulWidget {
  const EvTvCollectionPage({super.key, required this.collectionId});
  final String collectionId;

  @override
  State<EvTvCollectionPage> createState() => _EvTvCollectionPageState();
}

class _EvTvCollectionPageState extends State<EvTvCollectionPage> {
  final List<FocusNode> _heroBtnNodes = List.generate(3, (i) => FocusNode(debugLabel: 'ev_tv_coll_btn_$i'));
  final EvTvHorizontalRailController _railCtrl = EvTvHorizontalRailController();

  EvTvScope? _scope;
  EmbyViewData? _attachedData;
  String? _attachedSessionId;
  int _loadToken = 0, _lastHeroBtnIdx = 0;
  bool _loading = true, _didInitialFocus = false, _savingAll = false;
  Object? _error;
  CollectionDetail? _detail;
  final ValueNotifier<ArtworkPlan?> _overrideBackdrop = ValueNotifier<ArtworkPlan?>(null);
  Timer? _backdropTimer;

  bool get _isCurrentRoute {
    final cur = _scope?.nav.current;
    return cur == null || (cur is EvTvCollectionRoute && cur.collectionId == widget.collectionId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    final changed = _scope == null || !identical(_attachedData, scope.services.data) || _attachedSessionId != scope.services.sessionId;
    _scope = scope;
    if (!changed) return;
    _attachedData = scope.services.data; _attachedSessionId = scope.services.sessionId;
    unawaited(_load());
  }

  @override
  void didUpdateWidget(EvTvCollectionPage old) {
    super.didUpdateWidget(old);
    if (old.collectionId == widget.collectionId) return;
    _backdropTimer?.cancel(); _overrideBackdrop.value = null; _didInitialFocus = false;
    unawaited(_load());
  }

  Future<void> _load({bool silent = false}) async {
    final data = _scope?.services.data, id = widget.collectionId, token = ++_loadToken;
    _backdropTimer?.cancel();
    if (data == null) { if (mounted) setState(() { _loading = false; _error = null; }); return; }
    if (!silent && mounted) { _overrideBackdrop.value = null; setState(() { _loading = true; _error = null; _detail = null; }); }
    try {
      final loaded = await data.collection(id);
      if (!mounted || token != _loadToken) return;
      setState(() { _detail = loaded; _loading = false; _error = null; });
      if (!_didInitialFocus) {
        _didInitialFocus = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _isCurrentRoute && evTvFocusUsable(_heroBtnNodes.first)) _heroBtnNodes.first.requestFocus();
        });
      }
    } catch (e) {
      if (mounted && token == _loadToken && !silent) setState(() { _error = e; _loading = false; });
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

  Future<void> _playNext(CollectionNextTarget next, {bool sequential = false}) async {
    final d = _detail;
    if (d == null) return;
    await _launchPlayer(PlayTarget(
      itemId: next.item.card.id,
      startAt: next.item.isInProgress ? next.item.resume?.position : null,
      queueItemIds: sequential ? [for (var i = next.index; i < d.items.length; i++) d.items[i].card.id] : const [],
    ), next.item.card.art);
  }

  Future<void> _toggleAllPlayed() async {
    final d = _detail, data = _scope?.services.data;
    if (d == null || data == null || _savingAll || d.items.isEmpty) return;
    final nextPlayed = !d.items.every((x) => x.isDone);
    setState(() => _savingAll = true);
    try {
      for (final item in d.items) { if (item.isDone != nextPlayed) await data.setPlayed(item.card.id, nextPlayed); }
      if (!mounted) return;
      setState(() => _savingAll = false);
      await _load(silent: true);
    } catch (_) { if (mounted) setState(() => _savingAll = false); }
  }

  @override
  void dispose() {
    _backdropTimer?.cancel();
    _overrideBackdrop.dispose();
    for (final n in _heroBtnNodes) { n.dispose(); }
    _railCtrl.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), d = _detail;
    if (_error != null && d == null) {
      return ColoredBox(color: theme.bg, child: EvTvErrorCard(
        title: '无法加载合集', description: _error is EmbyViewFailure ? (_error as EmbyViewFailure).reason : '$_error',
        onPrimaryAction: () => unawaited(_load()),
      ));
    }
    if (_loading && d == null) {
      return ColoredBox(key: const Key('ev_tv_collection_loading'), color: theme.bg,
        child: Center(child: Text('正在加载合集…', style: theme.bodyStyle(scale.bodyFont(24), color: theme.ink3))));
    }
    if (d == null) {
      return ColoredBox(color: theme.bg, child: const EvTvEmptyState(title: '未找到合集信息', description: '当前合集不可用或已被移除。'));
    }

    final bg = theme.bg, p = theme.isPaper;
    return Stack(key: const Key('ev_tv_collection_page'), fit: StackFit.expand, children: [
      RepaintBoundary(
        child: ValueListenableBuilder<ArtworkPlan?>(
          valueListenable: _overrideBackdrop,
          builder: (_, override, _) {
            final backdropPlan = _resolveBackdrop(d, override);
            return Stack(fit: StackFit.expand, children: [
              ColoredBox(color: bg),
              if (backdropPlan.layers.isNotEmpty) EvTvArtwork(plan: backdropPlan, designWidth: 1920, overrideFit: BoxFit.cover, showFallbackTitle: false, deferDuringFastScroll: false),
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, stops: p ? const [0.0, 0.30, 0.64] : const [0.0, 0.28, 0.62], colors: [bg.withValues(alpha: p ? 0.96 : 0.92), bg.withValues(alpha: p ? 0.82 : 0.70), bg.withValues(alpha: 0.0)]))),
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: const [0.0, 0.34, 0.66], colors: [bg, bg.withValues(alpha: 0.92), bg.withValues(alpha: 0.0)]))),
            ]);
          },
        ),
      ),
      SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.only(bottom: scale.dp(80)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _buildHero(theme, scale, d),
          if (d.items.isEmpty) Padding(padding: EdgeInsets.only(top: scale.dp(24)), child: const EvTvEmptyState(title: '合集里还没有影片', description: '向 Emby 合集添加影片后会显示在这里。'))
          else _buildFilmRail(theme, scale, d),
        ]),
      ),
    ]);
  }

  Widget _buildHero(EvTheme theme, EvTvScale scale, CollectionDetail d) {
    final items = d.items, seen = items.where((x) => x.isDone).length, next = selectCollectionNextTarget(items);
    final allDone = items.isNotEmpty && seen == items.length, act = _scope?.reportActivity;
    final years = [for (final x in items) if (x.card.year != null) x.card.year!];
    final yearSpan = years.isEmpty ? '' : (years.reduce(math.min) == years.reduce(math.max) ? '${years.first}' : '${years.reduce(math.min)}–${years.reduce(math.max)}');
    final totalMins = items.fold<int>(0, (s, x) => s + (x.card.duration?.inMinutes ?? 0));
    final scores = [for (final x in items) if (x.card.score != null && x.card.score! > 0) x.card.score!];
    final avgScore = scores.isEmpty ? null : scores.reduce((a, b) => a + b) / scores.length;

    final totalDur = evTvFormatDuration(Duration(minutes: totalMins));
    final titleArt = EvTvLogoOrTitle(
      logo: d.card.art.logo, title: d.displayName, titleKey: const Key('ev_tv_collection_title'),
      maxWidthDu: 540, maxHeightDu: 135,
      titleStyle: theme.displayStyle(scale.displayFont(54), color: theme.ink, height: 1.08),
    );
    final scoreColor = evTvScoreColor(theme);
    final segActive = theme.isPaper ? theme.brand : theme.ink, barW = math.min(items.length * scale.dp(44), scale.dp(420));
    final visibleBtns = <int>[if (next != null) 0, if (next != null && items.length > 1) 1, if (items.isNotEmpty) 2];

    KeyEventResult heroKey(int btnIdx, KeyEvent e) {
      final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true), pos = visibleBtns.indexOf(btnIdx);
      if (a == EvTvAction.left && pos > 0) { _heroBtnNodes[visibleBtns[pos - 1]].requestFocus(); return KeyEventResult.handled; }
      if (a == EvTvAction.right && pos >= 0 && pos + 1 < visibleBtns.length) { _heroBtnNodes[visibleBtns[pos + 1]].requestFocus(); return KeyEventResult.handled; }
      if (a == EvTvAction.down && items.isNotEmpty) { _railCtrl.focusRemembered(); return KeyEventResult.handled; }
      return KeyEventResult.ignored;
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(92), scale.safeHorizontal, scale.dp(34)),
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: scale.dp(1060)), child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EvTvGlass(borderRadius: BorderRadius.circular(999), padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              EvIcon(EvIcons.navBox, size: scale.dp(20), color: theme.ink2), SizedBox(width: scale.dp(8)),
              Text(['系列', if (items.isNotEmpty) '${items.length} 部', if (yearSpan.isNotEmpty) yearSpan].join(' · '),
                style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600, color: theme.ink2)),
            ])),
          SizedBox(height: scale.dp(18)), titleArt, SizedBox(height: scale.dp(18)),
          Wrap(spacing: scale.dp(18), runSpacing: scale.dp(8), crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (avgScore != null) Row(mainAxisSize: MainAxisSize.min, children: [
              EvIcon(EvIcons.star, size: scale.dp(21), color: scoreColor), SizedBox(width: scale.dp(5)),
              Text(avgScore.toStringAsFixed(1), style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w700, color: scoreColor)),
            ]),
            if (totalDur.isNotEmpty) Text('共 $totalDur', style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink2)),
            Text('按上映顺序', style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink3)),
          ]),
          if (d.card.overview?.trim().isNotEmpty == true) ...[
            SizedBox(height: scale.dp(16)),
            ConstrainedBox(constraints: BoxConstraints(maxWidth: scale.dp(820)), child: Text(d.card.overview!.trim(),
              maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink2, height: 1.55))),
          ],
          if (items.isNotEmpty) ...[
            SizedBox(height: scale.dp(20)),
            Row(key: const Key('ev_tv_collection_progress'), mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: barW, child: Row(children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) SizedBox(width: scale.dp(5)),
                  Expanded(child: Container(height: scale.dp(7), decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: items[i].isDone ? segActive : (items[i].isInProgress ? null : theme.fill3),
                    gradient: items[i].isInProgress ? LinearGradient(colors: [segActive, segActive, theme.fill3, theme.fill3], stops: const [0.0, 0.5, 0.5, 1.0]) : null,
                  ))),
                ],
              ])),
              SizedBox(width: scale.dp(16)),
              Text('看过 $seen / ${items.length} 部', key: const Key('ev_tv_collection_progress_text'), style: theme.bodyStyle(scale.auxFont(20), color: theme.ink2)),
            ]),
          ],
          SizedBox(height: scale.dp(26)),
          Wrap(spacing: scale.dp(16), runSpacing: scale.dp(12), crossAxisAlignment: WrapCrossAlignment.start, children: [
            if (next != null) EvTvButton.primary(
              key: const Key('ev_tv_collection_play_btn'), focusNode: _heroBtnNodes[0], icon: EvIcons.play,
              label: next.buttonLabel, secondaryLabel: '· ${next.item.card.title}',
              progress: next.item.isInProgress ? next.item.resumeFraction : null,
              onFocusChange: (f) { if (f) _lastHeroBtnIdx = 0; }, onKeyEvent: (_, e) => heroKey(0, e), onActivity: act, onPressed: () => unawaited(_playNext(next)),
            ),
            if (next != null && items.length > 1) EvTvButton.secondary(
              key: const Key('ev_tv_collection_seq_btn'), focusNode: _heroBtnNodes[1], icon: EvIcons.stack, label: '按顺序连播',
              onFocusChange: (f) { if (f) _lastHeroBtnIdx = 1; }, onKeyEvent: (_, e) => heroKey(1, e), onActivity: act, onPressed: () => unawaited(_playNext(next, sequential: true)),
            ),
            if (items.isNotEmpty) EvTvButton.icon(
              key: const Key('ev_tv_collection_mark_all_btn'), focusNode: _heroBtnNodes[2],
              icon: allDone ? EvIcons.ok : EvIcons.check, focusCaption: allDone ? '全部标未看' : '全部标已看',
              onFocusChange: (f) { if (f) _lastHeroBtnIdx = 2; }, onKeyEvent: (_, e) => heroKey(2, e), onActivity: act, onPressed: _savingAll ? null : () => unawaited(_toggleAllPlayed()),
            ),
          ]),
        ],
      )),
    );
  }

  Widget _buildFilmRail(EvTheme theme, EvTvScale scale, CollectionDetail d) {
    final nav = _scope?.nav, act = _scope?.reportActivity, items = d.items;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal), child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic,
        children: [
          Text('按上映顺序', style: theme.displayStyle(scale.displayFont(26), color: theme.ink)),
          SizedBox(width: scale.dp(14)),
          Text('${items.length} 部', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
        ],
      )),
      EvTvHorizontalRail(
        key: const Key('ev_tv_collection_film_rail'), controller: _railCtrl,
        itemCount: items.length, itemExtent: scale.dp(320), height: scale.dp(300),
        onExitUp: () {
          final n = _heroBtnNodes[_lastHeroBtnIdx.clamp(0, _heroBtnNodes.length - 1)];
          if (evTvFocusUsable(n)) { n.requestFocus(); } else if (evTvFocusUsable(_heroBtnNodes.first)) { _heroBtnNodes.first.requestFocus(); }
        },
        itemBuilder: (_, i, node, _) {
          final item = items[i], card = item.card, seq = (i + 1).toString().padLeft(2, '0');
          final sub = [if (card.year != null) '${card.year}', if (card.duration != null && card.duration!.inMinutes > 0) '${card.duration!.inMinutes} 分钟', if (item.isDone) '已看'].join(' · ');
          return EvTvCard.thumb(
            key: Key('ev_tv_collection_film_${card.id}'), focusNode: node,
            artwork: card.art.landscape.layers.isNotEmpty ? card.art.landscape : card.art.stage,
            title: '$seq · ${card.title}', subtitle: sub, watched: item.isDone,
            progress: item.isInProgress ? item.resumeFraction : null, onActivity: act,
            onFocusChange: (f) { if (f) _scheduleFilmBackdrop(item); },
            onSelect: () => nav?.push(EvTvDetailRoute(card.id)),
            onPlay: () => unawaited(_launchPlayer(PlayTarget(itemId: card.id, startAt: item.isInProgress ? item.resume?.position : null), card.art)),
          );
        },
      ),
    ]);
  }
}
