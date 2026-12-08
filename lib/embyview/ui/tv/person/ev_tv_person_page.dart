import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/person/person_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

@immutable
class _PersonChipDef {
  const _PersonChipDef({required this.id, required this.label, required this.count, this.role, this.isTv = false});

  final String id, label;
  final int count;
  final PersonWorkRole? role;
  final bool isTv;
}

/// Full-screen TV actor / director / crew page aligned with tv4 (`b09-person`).
class EvTvPersonPage extends StatefulWidget {
  const EvTvPersonPage({
    super.key,
    required this.personId,
    this.personName,
    this.roleHint,
    this.sourceItem,
    this.now,
    this.birthdayLocalOffset,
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
  static const int _gridCols = 6;

  final ScrollController _scroll = ScrollController();
  final FocusNode _backNode = FocusNode(debugLabel: 'ev_tv_person_back');
  final FocusNode _bioToggleNode = FocusNode(debugLabel: 'ev_tv_person_bio');
  final List<FocusNode> _chipNodes = [];
  final List<FocusNode> _sortNodes = [
    FocusNode(debugLabel: 'ev_tv_person_sort_year'),
    FocusNode(debugLabel: 'ev_tv_person_sort_score'),
  ];
  final List<FocusNode> _workNodes = [];
  final GlobalKey _worksKey = GlobalKey(debugLabel: 'ev_tv_person_works');

  EvTvScope? _scope;
  EmbyViewServices? _attachedServices;
  PersonLogic? _logic;
  PersonDetail? _lastLoadedPerson;
  bool _didInitialFocus = false;
  bool _bioExpanded = false, _bioOverflows = false;
  final ValueNotifier<ArtworkPlan?> _backdrop = ValueNotifier<ArtworkPlan?>(null);
  Timer? _backdropTimer;

  bool get _isCurrentRoute {
    final cur = _scope?.nav.current;
    return cur == null || (cur is EvTvPersonRoute && cur.personId == widget.personId);
  }

  bool get _canPop => _scope?.nav.canPop == true;

  void _attachLogic(EmbyViewServices services) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _lastLoadedPerson = null;
    _backdropTimer?.cancel();
    _backdrop.value = null;
    _bioExpanded = false;
    final logic = PersonLogic(
      services: services,
      personId: widget.personId,
      name: widget.personName,
      roleHint: widget.roleHint,
      sourceItem: widget.sourceItem,
    );
    logic.addListener(_onLogicChanged);
    _logic = logic;
    unawaited(logic.load());
  }

  void _onLogicChanged() {
    final logic = _logic;
    final p = logic?.state.person;
    if (logic == null || p == null || identical(_lastLoadedPerson, p)) return;
    _lastLoadedPerson = p;
    final chips = _buildChips(p.works);
    final works = logic.state.works;
    _syncNodes(_chipNodes, chips.length, 'ev_tv_person_chip');
    _syncNodes(_workNodes, works.length, 'ev_tv_person_work');

    final ranked = [...p.works]..sort((a, b) => (b.card.score ?? 0).compareTo(a.card.score ?? 0));
    ArtworkPlan? bd;
    for (final w in ranked) {
      final plan = evTvBackdropPlan(w.card);
      if (plan.layers.isNotEmpty) {
        bd = plan;
        break;
      }
    }
    _backdrop.value = bd;
    if (!_didInitialFocus) {
      _didInitialFocus = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_isCurrentRoute) return;
        if (_chipNodes.isNotEmpty && evTvFocusUsable(_chipNodes.first)) {
          _chipNodes.first.requestFocus();
        } else if (_workNodes.isNotEmpty && evTvFocusUsable(_workNodes.first)) {
          _workNodes.first.requestFocus();
        } else if (_canPop && evTvFocusUsable(_backNode)) {
          _backNode.requestFocus();
        }
      });
    }
  }

  void _retryLoad() {
    _backdropTimer?.cancel();
    _backdrop.value = null;
    _lastLoadedPerson = null;
    _bioExpanded = false;
    unawaited(_logic?.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    final changed = _scope == null || !identical(_attachedServices, scope.services);
    _scope = scope;
    if (!changed) return;
    _attachedServices = scope.services;
    _attachLogic(scope.services);
  }

  @override
  void didUpdateWidget(EvTvPersonPage old) {
    super.didUpdateWidget(old);
    if (old.personId == widget.personId) return;
    _didInitialFocus = false;
    final services = _attachedServices;
    if (services != null) _attachLogic(services);
  }

  void _syncNodes(List<FocusNode> list, int count, String prefix) {
    while (list.length < count) {
      list.add(FocusNode(debugLabel: '${prefix}_${list.length}'));
    }
    while (list.length > count) {
      list.removeLast().dispose();
    }
  }

  List<_PersonChipDef> _buildChips(List<PersonWork> works) {
    if (works.isEmpty) return const [];
    final roles = personWorkFilterKinds(works);
    final hasSeries =
        works.any((w) => w.card.kind == MediaKind.series) && works.any((w) => w.card.kind != MediaKind.series);
    return [
      _PersonChipDef(id: 'all', label: '全部', count: works.length),
      if (roles.length > 1)
        for (final r in roles)
          _PersonChipDef(
            id: r.name,
            label: personRoleFilterLabel(r),
            count: works.where((w) => w.hasRole(r)).length,
            role: r,
          ),
      if (hasSeries)
        _PersonChipDef(
          id: 'tv',
          label: '剧集',
          count: works.where((w) => w.card.kind == MediaKind.series).length,
          isTv: true,
        ),
    ];
  }

  PersonWorkRole? _activeRoleFilter(List<_PersonChipDef> chips, String filterId) {
    for (final c in chips) {
      if (c.id == filterId) return c.role;
    }
    return null;
  }

  void _scheduleWorkBackdrop(MediaCard card) {
    _backdropTimer?.cancel();
    final plan = evTvBackdropPlan(card);
    if (plan.layers.isEmpty) return;
    _backdropTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _backdrop.value = plan;
    });
  }

  int? _lastWorkRow;
  int? _lastFocusedWorkIndex;
  Size? _lastViewportSize;

  void _handleViewportChange(Size viewport) {
    if (_lastViewportSize == viewport) return;
    final hadPrev = _lastViewportSize != null;
    _lastViewportSize = viewport;
    if (!hadPrev) return;
    final workIdx = _lastFocusedWorkIndex;
    _lastWorkRow = null;
    if (workIdx != null) {
      _scrollToWorkAt(workIdx, force: true);
    } else {
      _scrollToTop();
    }
  }

  void _scrollToTop() {
    _lastWorkRow = null;
    _lastFocusedWorkIndex = null;
    if (_scroll.hasClients && _scroll.offset > 0.5) {
      unawaited(_scroll.animateTo(0, duration: EvDurations.medium, curve: EvCurves.out));
    }
  }

  void _scrollToWorkAt(int index, {bool force = false}) {
    final row = index ~/ _gridCols;
    _lastFocusedWorkIndex = index;
    if (!force && _lastWorkRow == row) return;
    _lastWorkRow = row;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cardCtx = index < _workNodes.length ? _workNodes[index].context : null;
      final ctx = cardCtx ?? _worksKey.currentContext;
      if (ctx != null) {
        unawaited(Scrollable.ensureVisible(ctx, alignment: 0.5, duration: EvDurations.medium, curve: EvCurves.out));
      }
    });
  }

  void _focusControlsOrAbove() {
    _scrollToTop();
    if (_chipNodes.isNotEmpty && evTvFocusUsable(_chipNodes.first)) {
      _chipNodes.first.requestFocus();
    } else if (_bioOverflows && evTvFocusUsable(_bioToggleNode)) {
      _bioToggleNode.requestFocus();
    } else if (_canPop && evTvFocusUsable(_backNode)) {
      _backNode.requestFocus();
    }
  }

  @override
  void dispose() {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _backdropTimer?.cancel();
    _backdrop.dispose();
    _backNode.dispose();
    _bioToggleNode.dispose();
    for (final n in _chipNodes) {
      n.dispose();
    }
    for (final n in _sortNodes) {
      n.dispose();
    }
    for (final n in _workNodes) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvTvScale.of(context);
    _handleViewportChange(scale.viewport);
    final logic = _logic!;
    return ListenableBuilder(
      listenable: logic,
      builder: (context, _) => _buildContent(theme, scale, logic.state),
    );
  }

  Widget _buildContent(EvTheme theme, EvTvScale scale, PersonState state) {
    final p = state.person;
    final error = state.error;

    if (error != null && p == null) {
      final failure = error is EmbyViewFailure ? error : EmbyViewFailure('$error');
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
              child: EvTvStateBlock.error(title: '无法加载人物资料', failure: failure, onRetry: _retryLoad),
            ),
          ),
          if (_canPop) _buildTopLeftBackButton(theme, scale),
        ],
      );
    }
    if (state.loading && p == null) {
      return Stack(
        key: const Key('ev_tv_person_loading'),
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: theme.bg,
            child: const EvTvStateBlock.loading(label: '正在加载人物资料…'),
          ),
          if (_canPop) _buildTopLeftBackButton(theme, scale),
        ],
      );
    }
    if (p == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: theme.bg,
            child: const EvTvStateBlock.empty(title: '未找到人物信息', description: '当前人物资料不可用。'),
          ),
          if (_canPop) _buildTopLeftBackButton(theme, scale),
        ],
      );
    }

    final chips = _buildChips(p.works);
    final works = state.works;
    _syncNodes(_chipNodes, chips.length, 'ev_tv_person_chip');
    _syncNodes(_workNodes, works.length, 'ev_tv_person_work');

    final bg = theme.bg;
    return Stack(
      key: const Key('ev_tv_person_page'),
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: ValueListenableBuilder<ArtworkPlan?>(
            valueListenable: _backdrop,
            builder: (_, backdrop, _) => Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: bg),
                if (backdrop?.layers.isNotEmpty == true) ...[
                  EvTvArtwork(
                    plan: backdrop!,
                    designWidth: 1920,
                    overrideFit: BoxFit.cover,
                    showFallbackTitle: false,
                    deferDuringFastScroll: false,
                  ),
                  ColoredBox(color: bg.withValues(alpha: theme.isPaper ? 0.86 : 0.72)),
                ],
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      stops: const [0.0, 0.45, 1.0],
                      colors: [bg, bg.withValues(alpha: 0.88), bg.withValues(alpha: 0.48)],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SingleChildScrollView(
          controller: _scroll,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: scale.dp(120)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(theme, scale, p),
              if (p.works.isEmpty)
                Padding(
                  padding: EdgeInsets.only(top: scale.dp(24)),
                  child: const EvTvStateBlock.empty(title: '片库里还没有相关作品', description: '当前片库中未找到与这位人物关联的影片或剧集。'),
                )
              else
                _buildWorksSection(theme, scale, state, p, chips, works),
            ],
          ),
        ),
        if (_canPop) _buildTopLeftBackButton(theme, scale),
      ],
    );
  }

  Widget _buildTopLeftBackButton(EvTheme theme, EvTvScale scale) {
    final tokens = EvTvTokens.of(context);
    final h = scale.dp(60);
    return Positioned(
      left: scale.dp(36),
      top: scale.dp(28),
      child: EvTvFocusable(
        key: const Key('ev_tv_person_back_btn'),
        kind: EvTvFocusKind.button,
        focusNode: _backNode,
        semanticLabel: '返回',
        onActivity: _scope?.reportActivity,
        onFocusChange: (f) {
          if (f) _scrollToTop();
        },
        onKeyEvent: (_, e) {
          if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.down) {
            if (_bioOverflows && evTvFocusUsable(_bioToggleNode)) {
              _bioToggleNode.requestFocus();
            } else if (_chipNodes.isNotEmpty && evTvFocusUsable(_chipNodes.first)) {
              _chipNodes.first.requestFocus();
            } else if (_workNodes.isNotEmpty && evTvFocusUsable(_workNodes.first)) {
              _workNodes.first.requestFocus();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        onSelect: () => _scope?.nav.pop(),
        builder: (_, focused) {
          final bg = focused ? tokens.focusBg : theme.fill2;
          final fg = focused ? tokens.focusFg : tokens.ink;
          return AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.out,
            width: h,
            height: h,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: focused ? null : Border.all(color: theme.line),
              boxShadow: focused ? tokens.focusRing(scale) : null,
            ),
            child: EvIcon(EvIcons.left, size: scale.type.iconButton(h), color: fg),
          );
        },
      ),
    );
  }

  Widget _buildHeader(EvTheme theme, EvTvScale scale, PersonDetail p) {
    final tokens = EvTvTokens.of(context);
    final name = p.name.trim().isNotEmpty ? p.name.trim() : (widget.personName?.trim() ?? '');
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';
    final birth = p.birthDateUtc != null
        ? formatPersonBirthDate(p.birthDateUtc!, now: widget.now?.call(), localOffset: widget.birthdayLocalOffset)
        : '';
    final place = p.birthPlace?.trim() ?? '';
    final facts = [if (birth.isNotEmpty) birth, if (place.isNotEmpty) place];
    final works = p.works;
    final seenCount = works.where((w) => w.card.played == true).length;
    final years = [
      for (final w in works)
        if (w.card.year != null) w.card.year!,
    ];
    final yearSpan = years.isEmpty
        ? null
        : (years.reduce(math.min) == years.reduce(math.max)
              ? '${years.first}'
              : '${years.reduce(math.min)}–${years.reduce(math.max)}');
    final overview = p.overview?.trim() ?? '';
    final heroHeight = EvTvRowCardLayout.heroHeightForViewport(scale.viewport);
    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);
    final topPad = scale.dp(96);
    final bottomPad = scale.dp(36);
    final availH = math.max(scale.dp(220), heroHeight - topPad - bottomPad);
    final portH = math.min(scale.dp(596), availH);
    final portW = portH * (404.0 / 596.0);

    Widget statBlock(String value, String label) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.05)),
        SizedBox(height: scale.dp(4)),
        Text(label, style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted, height: 1.1)),
      ],
    );

    final inner = Padding(
      padding: EdgeInsets.fromLTRB(gutter, topPad, gutter, bottomPad),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
          Container(
            key: const Key('ev_tv_person_avatar'),
            width: portW,
            height: portH,
            decoration: BoxDecoration(
              color: theme.fill2,
              borderRadius: BorderRadius.circular(scale.dp(24)),
              border: Border.all(
                color: theme.isPaper ? const Color(0xFF141413) : theme.line,
                width: scale.dp(theme.isPaper ? 2 : 1.5),
              ),
              boxShadow: theme.isPaper
                  ? [BoxShadow(offset: Offset(scale.dp(8), scale.dp(8)), color: const Color(0xFFD97757))]
                  : [
                      BoxShadow(
                        offset: Offset(0, scale.dp(16)),
                        blurRadius: scale.dp(36),
                        color: const Color.fromRGBO(0, 0, 0, 0.45),
                      ),
                    ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(scale.dp(22)),
              child: p.portrait != null
                  ? EvTvArtwork.ref(
                      source: p.portrait,
                      width: portW,
                      height: portH,
                      designWidth: 404,
                      deferDuringFastScroll: false,
                    )
                  : Center(
                      child: Text(
                        initial,
                        key: const Key('ev_tv_person_avatar_fallback'),
                        style: theme.displayStyle(scale.display(120), color: tokens.inkMuted),
                      ),
                    ),
            ),
          ),
          SizedBox(width: scale.dp(60)),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    key: const Key('ev_tv_person_stats'),
                    spacing: scale.dp(44),
                    runSpacing: scale.dp(12),
                    children: [
                      statBlock('${works.length}', '部在片库里'),
                      statBlock('$seenCount', '部看过'),
                      if (yearSpan != null) statBlock(yearSpan, '作品年代'),
                    ],
                  ),
                ),
                SizedBox(height: scale.dp(28)),
                Text(
                  personIdentityLabel(p),
                  key: const Key('ev_tv_person_role'),
                  style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: tokens.accent),
                ),
                SizedBox(height: scale.dp(8)),
                Text(
                  name,
                  key: const Key('ev_tv_person_name'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.displayStyle(scale.display(84), color: tokens.ink, height: 1.06),
                ),
                if (facts.isNotEmpty) ...[
                  SizedBox(height: scale.dp(14)),
                  Text(
                    facts.join('  |  '),
                    key: const Key('ev_tv_person_facts'),
                    style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted),
                  ),
                ],
                SizedBox(height: scale.dp(18)),
                if (overview.isNotEmpty)
                  _buildBioBlock(theme, tokens, scale, overview)
                else
                  Text('Emby 里没有这位的简介。', style: theme.bodyStyle(scale.type.label, color: tokens.inkMuted, height: 1.7)),
              ],
            ),
          ),
        ],
      ),
    ),
    );
    return _bioExpanded
        ? ConstrainedBox(key: const Key('ev_tv_person_header'), constraints: BoxConstraints(minHeight: heroHeight), child: inner)
        : SizedBox(key: const Key('ev_tv_person_header'), height: heroHeight, width: double.infinity, child: inner);
  }

  Widget _buildBioBlock(EvTheme theme, EvTvTokens tokens, EvTvScale scale, String overview) {
    final style = theme.bodyStyle(scale.type.label, color: tokens.inkMuted, height: 1.7);
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : scale.dp(1200);
        final tp = TextPainter(
          text: TextSpan(text: overview, style: style),
          maxLines: 3,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: maxW);
        final overflows = tp.didExceedMaxLines;
        if (overflows != _bioOverflows) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _bioOverflows != overflows) {
              setState(() => _bioOverflows = overflows);
            }
          });
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              overview,
              key: const Key('ev_tv_person_bio'),
              maxLines: _bioExpanded ? null : 3,
              overflow: _bioExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
              style: style,
            ),
            if (overflows) ...[
              SizedBox(height: scale.dp(10)),
              EvTvFocusable(
                key: const Key('ev_tv_person_bio_toggle'),
                kind: EvTvFocusKind.button,
                focusNode: _bioToggleNode,
                onActivity: _scope?.reportActivity,
                onFocusChange: (f) {
                  if (f) _scrollToTop();
                },
                onKeyEvent: (_, e) {
                  final a = EvTvGamepadMapper.resolveEvent(e);
                  if (a == EvTvAction.up && _canPop && evTvFocusUsable(_backNode)) {
                    _backNode.requestFocus();
                    return KeyEventResult.handled;
                  }
                  if (a == EvTvAction.down) {
                    if (_chipNodes.isNotEmpty && evTvFocusUsable(_chipNodes.first)) {
                      _chipNodes.first.requestFocus();
                    } else if (_workNodes.isNotEmpty && evTvFocusUsable(_workNodes.first)) {
                      _workNodes.first.requestFocus();
                    }
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                onSelect: () => setState(() => _bioExpanded = !_bioExpanded),
                builder: (_, focused) => AnimatedContainer(
                  duration: EvDurations.fast,
                  curve: EvCurves.out,
                  padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(6)),
                  decoration: BoxDecoration(
                    color: focused ? tokens.focusBg : const Color(0x00000000),
                    borderRadius: BorderRadius.circular(scale.dp(10)),
                    boxShadow: focused ? tokens.focusRing(scale) : null,
                  ),
                    child: Text(
                      _bioExpanded ? '收起' : '展开全部',
                      style: theme.bodyStyle(
                        scale.type.body,
                        fontWeight: FontWeight.w600,
                        color: focused ? tokens.focusFg : tokens.ink,
                        height: 1.1,
                      ),
                    ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildWorksSection(
    EvTheme theme,
    EvTvScale scale,
    PersonState state,
    PersonDetail p,
    List<_PersonChipDef> chips,
    List<PersonWork> works,
  ) {
    final tokens = EvTvTokens.of(context);
    final nav = _scope?.nav;
    final act = _scope?.reportActivity;
    final activeRole = _activeRoleFilter(chips, state.filter);

    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);

    return Padding(
      key: _worksKey,
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text('在你的片库里', style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.1)),
              SizedBox(width: scale.dp(16)),
              Text('${p.works.length} 部', style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted)),
              const Spacer(),
              if (chips.isNotEmpty)
                EvTvEdgeStopGroup(
                  key: const Key('ev_tv_person_filter_chips'),
                  itemCount: chips.length,
                  focusNodes: _chipNodes,
                  spacingDu: 10,
                  onActivity: act,
                  onExitUp: () {
                    if (_bioOverflows && evTvFocusUsable(_bioToggleNode)) {
                      _bioToggleNode.requestFocus();
                    } else if (_canPop && evTvFocusUsable(_backNode)) {
                      _backNode.requestFocus();
                    }
                  },
                  onExitDown: () {
                    if (_workNodes.isNotEmpty && evTvFocusUsable(_workNodes.first)) {
                      _workNodes.first.requestFocus();
                    }
                  },
                  itemBuilder: (_, i, node) {
                    final c = chips[i];
                    return EvTvPill(
                      key: Key('ev_tv_person_chip_${c.id}'),
                      focusNode: node,
                      label: '${c.label} ${c.count}',
                      selected: state.filter == c.id,
                      minHeightDu: 50,
                      horizontalPaddingDu: 18,
                      onActivity: act,
                      onKeyEvent: (_, e) {
                        if (i == chips.length - 1 &&
                            EvTvGamepadMapper.resolveEvent(e) == EvTvAction.right &&
                            evTvFocusUsable(_sortNodes.first)) {
                          _sortNodes.first.requestFocus();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      onPressed: () => _logic?.setFilter(c.id),
                    );
                  },
                ),
              SizedBox(width: scale.dp(18)),
              EvTvSegmented<PersonSort>(
                key: const Key('ev_tv_person_sort_seg'),
                value: state.sort,
                focusNodes: _sortNodes,
                onActivity: act,
                onExitUp: () {
                  if (_bioOverflows && evTvFocusUsable(_bioToggleNode)) {
                    _bioToggleNode.requestFocus();
                  } else if (_canPop && evTvFocusUsable(_backNode)) {
                    _backNode.requestFocus();
                  }
                },
                onExitDown: () {
                  if (_workNodes.isNotEmpty && evTvFocusUsable(_workNodes.first)) {
                    _workNodes.first.requestFocus();
                  }
                },
                onChanged: (next) => _logic?.setSort(next),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_person_sort_year'), value: PersonSort.year, label: '按年份'),
                  EvTvSegmentOption(key: Key('ev_tv_person_sort_score'), value: PersonSort.score, label: '按评分'),
                ],
              ),
            ],
          ),
          SizedBox(height: scale.dp(24)),
          if (works.isEmpty)
            const EvTvStateBlock.empty(title: '这一类没有作品', description: '切换其他筛选标签查看这位人物的其他作品。')
          else
            Wrap(
              key: const Key('ev_tv_person_works_grid'),
              spacing: scale.dp(28),
              runSpacing: scale.dp(32),
              children: [
                for (var i = 0; i < works.length; i++)
                  () {
                    final w = works[i];
                    final sub = formatPersonWorkSubtitle(w, activeFilter: activeRole);
                    return EvTvCard.poster(
                      key: Key('ev_tv_person_work_${w.card.id}'),
                      focusNode: _workNodes[i],
                      artwork: w.card.art.poster.layers.isNotEmpty ? w.card.art.poster : w.card.art.landscape,
                      title: w.card.title,
                      subtitle: sub.isNotEmpty ? sub : null,
                      watched: w.card.played == true,
                      designWidth: 260,
                      designHeight: 378,
                      onActivity: act,
                      onFocusChange: (f) {
                        if (f) {
                          _scrollToWorkAt(i);
                          _scheduleWorkBackdrop(w.card);
                        }
                      },
                      onKeyEvent: (_, e) {
                        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                        if (a == EvTvAction.left) {
                          if (i % _gridCols > 0 && evTvFocusUsable(_workNodes[i - 1])) {
                            _workNodes[i - 1].requestFocus();
                          }
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.right) {
                          if ((i % _gridCols) < _gridCols - 1 &&
                              i + 1 < _workNodes.length &&
                              evTvFocusUsable(_workNodes[i + 1])) {
                            _workNodes[i + 1].requestFocus();
                          }
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.up) {
                          if (i >= _gridCols && evTvFocusUsable(_workNodes[i - _gridCols])) {
                            _workNodes[i - _gridCols].requestFocus();
                          } else {
                            _focusControlsOrAbove();
                          }
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.down) {
                          final next = i + _gridCols;
                          if (next < _workNodes.length && evTvFocusUsable(_workNodes[next])) {
                            _workNodes[next].requestFocus();
                          }
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      onSelect: () => nav?.openCard(w.card),
                      onPlay: () {
                        final opener = _scope?.services.openPlayer;
                        if (opener != null) {
                          unawaited(_scope?.services.immersion?.stop());
                          unawaited(opener(context, PlayTarget(itemId: w.card.id), art: w.card.art));
                        }
                      },
                    );
                  }(),
              ],
            ),
        ],
      ),
    );
  }
}
