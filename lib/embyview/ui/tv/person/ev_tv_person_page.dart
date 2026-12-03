import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

class _PersonWorkGroup {
  const _PersonWorkGroup({required this.id, required this.title, required this.works, this.roleFilter});
  final String id, title;
  final List<PersonWork> works;
  final PersonWorkRole? roleFilter;
}

/// Full-screen TV actor / director / crew page mirroring Mac's `EvPersonPage`
/// scaled for TV with circular portrait, bio summary, and grouped work rails.
class EvTvPersonPage extends StatefulWidget {
  const EvTvPersonPage({
    super.key, required this.personId, this.personName, this.roleHint,
    this.sourceItem, this.now, this.birthdayLocalOffset,
  });

  final String personId;
  final String? personName, roleHint;
  final MediaCard? sourceItem;
  final DateTime Function()? now;
  final Duration? birthdayLocalOffset;

  @override
  State<EvTvPersonPage> createState() => _EvTvPersonPageState();
}

class _EvTvPersonPageState extends State<EvTvPersonPage> {
  final ScrollController _scroll = ScrollController();
  final List<EvTvHorizontalRailController> _railCtrls = [];
  final List<GlobalKey> _groupKeys = [];

  EvTvScope? _scope;
  EmbyViewData? _attachedData;
  String? _attachedSessionId;
  int _loadToken = 0;
  bool _loading = true, _didInitialFocus = false;
  Object? _error;
  PersonDetail? _person;
  List<_PersonWorkGroup> _groups = const [];
  final ValueNotifier<ArtworkPlan?> _backdrop = ValueNotifier<ArtworkPlan?>(null);
  Timer? _backdropTimer;

  bool get _isCurrentRoute {
    final cur = _scope?.nav.current;
    return cur == null || (cur is EvTvPersonRoute && cur.personId == widget.personId);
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
  void didUpdateWidget(EvTvPersonPage old) {
    super.didUpdateWidget(old);
    if (old.personId == widget.personId) return;
    _backdropTimer?.cancel(); _didInitialFocus = false; unawaited(_load());
  }

  void _syncRailControllers(int count) {
    while (_railCtrls.length < count) { _railCtrls.add(EvTvHorizontalRailController()); _groupKeys.add(GlobalKey(debugLabel: 'ev_tv_person_group_${_groupKeys.length}')); }
    while (_railCtrls.length > count) { _railCtrls.removeLast().dispose(); _groupKeys.removeLast(); }
  }

  static List<PersonWork> _sorted(Iterable<PersonWork> input) => input.toList()
    ..sort((a, b) {
      final yr = (b.card.year ?? 0).compareTo(a.card.year ?? 0);
      if (yr != 0) return yr;
      final sc = (b.card.score ?? 0).compareTo(a.card.score ?? 0);
      return sc != 0 ? sc : a.card.title.compareTo(b.card.title);
    });

  static List<_PersonWorkGroup> _buildGroups(List<PersonWork> works) {
    if (works.isEmpty) return const [];
    final roles = personWorkFilterKinds(works);
    if (roles.length > 1) {
      return [for (final r in roles) _PersonWorkGroup(id: 'role_${r.name}', title: personRoleFilterLabel(r), roleFilter: r, works: _sorted(works.where((w) => w.hasRole(r))))];
    }
    final movies = works.where((w) => w.card.kind != MediaKind.series).toList();
    final series = works.where((w) => w.card.kind == MediaKind.series).toList();
    if (movies.isNotEmpty && series.isNotEmpty) {
      return [_PersonWorkGroup(id: 'kind_movie', title: '电影', works: _sorted(movies)), _PersonWorkGroup(id: 'kind_series', title: '剧集', works: _sorted(series))];
    }
    return [_PersonWorkGroup(id: 'all', title: roles.isNotEmpty ? '${personRoleFilterLabel(roles.first)}作品' : '片库作品', roleFilter: roles.firstOrNull, works: _sorted(works))];
  }

  Future<void> _load() async {
    final data = _scope?.services.data, id = widget.personId, token = ++_loadToken;
    _backdropTimer?.cancel();
    if (data == null) { if (mounted) setState(() { _loading = false; _error = null; }); return; }
    if (mounted) { _backdrop.value = null; setState(() { _loading = true; _error = null; _person = null; _groups = const []; }); }
    try {
      final loaded = await data.person(id, name: widget.personName, roleHint: widget.roleHint, sourceItem: widget.sourceItem);
      if (!mounted || token != _loadToken) return;
      final groups = _buildGroups(loaded.works);
      _syncRailControllers(groups.length);
      final ranked = [...loaded.works]..sort((a, b) => (b.card.score ?? 0).compareTo(a.card.score ?? 0));
      ArtworkPlan? bd;
      for (final w in ranked) {
        final p = evTvBackdropPlan(w.card);
        if (p.layers.isNotEmpty) { bd = p; break; }
      }
      _backdrop.value = bd;
      setState(() { _person = loaded; _groups = groups; _loading = false; _error = null; });
      if (!_didInitialFocus && _railCtrls.isNotEmpty) {
        _didInitialFocus = true;
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _isCurrentRoute && _railCtrls.isNotEmpty) _railCtrls.first.focusIndex(0); });
      }
    } catch (e) {
      if (mounted && token == _loadToken) setState(() { _error = e; _loading = false; });
    }
  }

  void _scheduleWorkBackdrop(MediaCard card) {
    _backdropTimer?.cancel();
    final plan = evTvBackdropPlan(card);
    if (plan.layers.isEmpty) return;
    _backdropTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _backdrop.value = plan;
    });
  }

  void _ensureGroupVisible(int groupIndex) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) return;
    if (groupIndex == 0) {
      if (_scroll.offset > 0.5) unawaited(_scroll.animateTo(0, duration: EvDurations.medium, curve: EvCurves.out));
      return;
    }
    final ctx = groupIndex < _groupKeys.length ? _groupKeys[groupIndex].currentContext : null;
    if (ctx != null) unawaited(Scrollable.ensureVisible(ctx, alignment: 0.30, duration: EvDurations.medium, curve: EvCurves.out));
  });

  @override
  void dispose() {
    _backdropTimer?.cancel();
    _backdrop.dispose();
    for (final c in _railCtrls) { c.dispose(); }
    _scroll.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), p = _person;
    if (_error != null && p == null) {
      return ColoredBox(color: theme.bg, child: EvTvErrorCard(
        title: '无法加载人物资料', description: _error is EmbyViewFailure ? (_error as EmbyViewFailure).reason : '$_error',
        onPrimaryAction: () => unawaited(_load()),
      ));
    }
    if (_loading && p == null) {
      return ColoredBox(key: const Key('ev_tv_person_loading'), color: theme.bg,
        child: Center(child: Text('正在加载人物资料…', style: theme.bodyStyle(scale.bodyFont(24), color: theme.ink3))));
    }
    if (p == null) {
      return ColoredBox(color: theme.bg, child: const EvTvEmptyState(title: '未找到人物信息', description: '当前人物资料不可用。'));
    }

    final bg = theme.bg;
    return Stack(key: const Key('ev_tv_person_page'), fit: StackFit.expand, children: [
      RepaintBoundary(
        child: ValueListenableBuilder<ArtworkPlan?>(
          valueListenable: _backdrop,
          builder: (_, backdrop, _) => Stack(fit: StackFit.expand, children: [
            ColoredBox(color: bg),
            if (backdrop?.layers.isNotEmpty == true) ...[
              EvTvArtwork(plan: backdrop!, designWidth: 1920, overrideFit: BoxFit.cover, showFallbackTitle: false, deferDuringFastScroll: false),
              ColoredBox(color: bg.withValues(alpha: theme.isPaper ? 0.82 : 0.72)),
            ],
            DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: const [0.0, 0.45, 1.0], colors: [bg, bg.withValues(alpha: 0.85), bg.withValues(alpha: 0.45)]))),
          ]),
        ),
      ),
      SingleChildScrollView(
        controller: _scroll, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.only(bottom: scale.dp(160)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _buildHeader(theme, scale, p),
          if (_groups.isEmpty) Padding(padding: EdgeInsets.only(top: scale.dp(32)), child: const EvTvEmptyState(title: '片库里还没有相关作品', description: '当前片库中未找到与这位人物关联的影片或剧集。'))
          else for (var g = 0; g < _groups.length; g++) _buildWorkGroup(theme, scale, g, _groups[g]),
        ]),
      ),
    ]);
  }

  Widget _buildHeader(EvTheme theme, EvTvScale scale, PersonDetail p) {
    final name = p.name.trim().isNotEmpty ? p.name.trim() : (widget.personName?.trim() ?? '');
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';
    final birth = p.birthDateUtc != null ? formatPersonBirthDate(p.birthDateUtc!, now: widget.now?.call(), localOffset: widget.birthdayLocalOffset) : '';
    final place = p.birthPlace?.trim() ?? '', facts = [if (birth.isNotEmpty) birth, if (place.isNotEmpty) place];
    final works = p.works, seenCount = works.where((w) => w.card.played == true).length;
    final years = [for (final w in works) if (w.card.year != null) w.card.year!];
    final yearSpan = years.isEmpty ? null : (years.reduce(math.min) == years.reduce(math.max) ? '${years.first}' : '${years.reduce(math.min)}–${years.reduce(math.max)}');
    final diameter = scale.dp(188), overview = p.overview?.trim() ?? '';

    return Padding(
      key: const Key('ev_tv_person_header'),
      padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(88), scale.safeHorizontal, scale.dp(36)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          key: const Key('ev_tv_person_avatar'), width: diameter, height: diameter,
          decoration: BoxDecoration(
            color: theme.fill2, shape: BoxShape.circle,
            border: Border.all(color: theme.isPaper ? const Color(0xFF141413) : theme.line, width: scale.dp(theme.isPaper ? 2 : 1.5)),
            boxShadow: theme.isPaper
                ? [BoxShadow(offset: Offset(scale.dp(8), scale.dp(8)), color: theme.brand)]
                : [BoxShadow(offset: Offset(0, scale.dp(8)), blurRadius: scale.dp(12), color: const Color.fromRGBO(0, 0, 0, 0.45))],
          ),
          child: ClipOval(child: p.portrait != null
              ? EvTvArtwork.ref(source: p.portrait, width: diameter, height: diameter, designWidth: 188, deferDuringFastScroll: false)
              : Center(child: Text(initial, key: const Key('ev_tv_person_avatar_fallback'), style: theme.displayStyle(scale.displayFont(72), color: theme.ink3)))),
        ),
        SizedBox(width: scale.dp(48)),
        Expanded(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: scale.dp(1100)), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(personIdentityLabel(p), key: const Key('ev_tv_person_role'),
              style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w700, color: theme.isPaper ? theme.priBg : theme.brand)),
            SizedBox(height: scale.dp(8)),
            Text(name, key: const Key('ev_tv_person_name'), maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.displayStyle(scale.displayFont(48), color: theme.ink, height: 1.08)),
            if (facts.isNotEmpty) ...[SizedBox(height: scale.dp(12)), Text(facts.join(' · '), style: theme.bodyStyle(scale.auxFont(20), color: theme.ink2))],
            SizedBox(height: scale.dp(12)),
            Wrap(spacing: scale.dp(24), runSpacing: scale.dp(6), children: [
              Text('${works.length} 部在片库里', style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w600, color: theme.ink)),
              Text('$seenCount 部看过', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
              if (yearSpan != null) Text('作品年代 $yearSpan', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
            ]),
            if (overview.isNotEmpty) ...[
              SizedBox(height: scale.dp(14)),
              Text(overview, key: const Key('ev_tv_person_bio'), maxLines: 3, overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink2, height: 1.55)),
            ],
          ],
        ))),
      ]),
    );
  }

  Widget _buildWorkGroup(EvTheme theme, EvTvScale scale, int groupIdx, _PersonWorkGroup group) {
    final nav = _scope?.nav, act = _scope?.reportActivity;
    return Padding(
      key: _groupKeys[groupIdx], padding: EdgeInsets.only(top: scale.dp(12), bottom: scale.dp(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal), child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic,
          children: [
            Text(group.title, style: theme.displayStyle(scale.displayFont(26), color: theme.ink)),
            SizedBox(width: scale.dp(14)),
            Text('${group.works.length} 部', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
          ],
        )),
        EvTvHorizontalRail(
          key: Key('ev_tv_person_rail_$groupIdx'), controller: _railCtrls[groupIdx],
          itemCount: group.works.length, itemExtent: scale.dp(200), itemSpacing: scale.dp(28), height: scale.dp(415),
          onExitUp: groupIdx > 0 ? () => _railCtrls[groupIdx - 1].focusRemembered() : null,
          onExitDown: groupIdx + 1 < _groups.length ? () => _railCtrls[groupIdx + 1].focusRemembered() : null,
          itemBuilder: (_, i, node, _) {
            final work = group.works[i], sub = formatPersonWorkSubtitle(work, activeFilter: group.roleFilter);
            return EvTvCard.poster(
              key: Key('ev_tv_person_work_${group.id}_${work.card.id}'), focusNode: node,
              artwork: work.card.art.poster.layers.isNotEmpty ? work.card.art.poster : work.card.art.landscape,
              title: work.card.title, subtitle: sub.isNotEmpty ? sub : null, watched: work.card.played == true,
              onActivity: act,
              onFocusChange: (f) { if (f) { _ensureGroupVisible(groupIdx); _scheduleWorkBackdrop(work.card); } },
              onSelect: () => nav?.openCard(work.card),
              onPlay: () {
                final opener = _scope?.services.openPlayer;
                if (opener != null) { unawaited(_scope?.services.immersion?.stop()); unawaited(opener(context, PlayTarget(itemId: work.card.id), art: work.card.art)); }
              },
            );
          },
        ),
      ]),
    );
  }
}
