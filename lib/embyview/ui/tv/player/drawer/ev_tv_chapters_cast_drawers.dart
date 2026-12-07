import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/sheet/ev_player_bottom_sheet.dart'
    show evLocalizePersonRole;
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_artwork.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_player_drawer_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

/// Formats a person's character or localized role for the cast drawer & person modal.
String evTvFormatPersonCreditRole(PersonCredit p) {
  final rawChar = p.character?.trim() ?? '';
  if (rawChar.isNotEmpty) {
    final cleaned = rawChar
        .replaceAll(RegExp(r'\s*\((?:voice|uncredited)\)', caseSensitive: false), '')
        .trim();
    if (cleaned.isNotEmpty) return '饰 $cleaned';
  }
  return evLocalizePersonRole(p.role);
}

/// Top slide-down Chapters horizontal card drawer.
class EvTvChaptersDrawer extends StatefulWidget {
  const EvTvChaptersDrawer({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvChaptersDrawer> createState() => _EvTvChaptersDrawerState();
}

class _EvTvChaptersDrawerState extends State<EvTvChaptersDrawer> {
  static const double _cardWDu = 320;
  static const double _cardHDu = 180;
  static const double _gapDu = 22;

  final _scope = FocusScopeNode(debugLabel: 'ev_tv_drawer_chapters_scope');
  final _shellKey = GlobalKey<EvTvPlayerDrawerShellState>();
  final _scroll = ScrollController();
  final List<FocusNode> _nodes = [];
  bool _initialFocusHandled = false;
  int _lastFocusedIdx = 0;

  void _scrollTo(int i, {bool animate = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final target = math
        .max(0.0, (i - 1) * EvTvScale.of(context).dp(_cardWDu + _gapDu))
        .clamp(0.0, _scroll.position.maxScrollExtent);
    animate
        ? _scroll.animateTo(target, duration: EvDurations.normal, curve: EvCurves.out)
        : _scroll.jumpTo(target);
  }

  void _focusRail() {
    if (_nodes.isEmpty) return;
    final idx = _lastFocusedIdx.clamp(0, _nodes.length - 1);
    if (evTvFocusUsable(_nodes[idx])) _nodes[idx].requestFocus();
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _scroll.dispose();
    _scope.dispose();
    super.dispose();
  }

  ArtworkRef? _fallbackArt(PlaybackSnapshot s) {
    final a = s.item?.art;
    if (a == null) return null;
    if (a.backdrops.isNotEmpty) return a.backdrops.first;
    return a.landscape.layers.isNotEmpty ? a.landscape.layers.first.source : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;
    final isPaper = tokens.isPaper;

    return FocusScope(
      node: _scope,
      autofocus: true,
      child: ValueListenableBuilder<PlaybackSnapshot>(
        valueListenable: c.metaSnapshot,
        builder: (_, _, _) {
          final st = c.flowLogic.state;
          final snap = st.playback;
          final chapters = st.chapters;
          final activeIdx = st.activeChapterIndex;
          final resized = evTvResizeFocusNodes(_nodes, chapters.length, 'ev_tv_chapter_card');
          if (!_initialFocusHandled || resized) {
            _initialFocusHandled = true;
            final init = activeIdx >= 0
                ? activeIdx.clamp(0, math.max(0, chapters.length - 1)).toInt()
                : 0;
            _lastFocusedIdx = init;
            final session = evTvDrawerSessionOf(c);
            final keepTab = session.keepTabFocus;
            session.keepTabFocus = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (chapters.isNotEmpty) _scrollTo(init, animate: false);
              if (keepTab || chapters.isEmpty) {
                _shellKey.currentState?.focusActiveTab();
              } else if (init < _nodes.length && evTvFocusUsable(_nodes[init])) {
                _nodes[init].requestFocus();
              }
            });
          }

          final fallback = _fallbackArt(snap);
          final w = scale.dp(_cardWDu);
          final h = scale.dp(_cardHDu);
          final radius = BorderRadius.circular(scale.dp(14));

          return EvTvPlayerDrawerShell(
            key: _shellKey,
            surfaceKey: const Key('ev_tv_drawer_chapters'),
            controller: c,
            activeKind: EvTvPlayerDrawerKind.chapters,
            onFocusContent: _focusRail,
            child: chapters.isEmpty
                ? SizedBox(
                    height: scale.dp(200),
                    child: Center(
                      child: Text(
                        '当前影片没有章节信息',
                        style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted),
                      ),
                    ),
                  )
                : SizedBox(
                    height: scale.dp(292),
                    child: EvTvDrawerFadeRail(
                      controller: _scroll,
                      child: ListView.separated(
                        key: const Key('ev_tv_drawer_chapters_rail'),
                        controller: _scroll,
                        scrollDirection: Axis.horizontal,
                        clipBehavior: Clip.none,
                        padding: EdgeInsets.fromLTRB(
                          scale.dp(24),
                          scale.dp(20),
                          scale.dp(24),
                          scale.dp(16),
                        ),
                        itemCount: chapters.length,
                        separatorBuilder: (_, _) => SizedBox(width: scale.dp(_gapDu)),
                        itemBuilder: (_, i) {
                          final ch = chapters[i];
                          final isCur = i == activeIdx;
                          final rawLabel = evFormatChapterLabel(ch.name, index: i);
                          final namePart = (rawLabel != null && rawLabel.trim().isNotEmpty)
                              ? rawLabel.trim()
                              : '第 ${i + 1} 章';
                          final title = '${i + 1} · $namePart';
                          final time = evFormatPlayerTime(ch.start);

                          return EvTvFocusable(
                            key: Key('ev_tv_drawer_chapter_$i'),
                            kind: EvTvFocusKind.card,
                            focusNode: _nodes[i],
                            semanticLabel: '$title，$time',
                            onActivity: c.reportActivity,
                            onKeyEvent: (_, e) => evTvDrawerRailKey(
                              context,
                              _nodes,
                              i,
                              e,
                              onExit: c.back,
                              onUp: () => _shellKey.currentState?.focusActiveTab(),
                            ),
                            onFocusChange: (f) {
                              if (f) {
                                _lastFocusedIdx = i;
                                _scrollTo(i);
                              }
                            },
                            onSelect: () {
                              unawaited(c.flowLogic.seekChapter(ch));
                              c.back();
                            },
                            builder: (_, focused) {
                              final curBorder = isCur && !focused
                                  ? Border.all(
                                      color: isPaper ? tokens.ink : const Color(0xFFFFFFFF),
                                      width: math.max(2.0, scale.dp(2.5)),
                                    )
                                  : null;
                              return SizedBox(
                                width: w,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: w,
                                      height: h,
                                      decoration: BoxDecoration(
                                        color: theme.cardBg,
                                        borderRadius: radius,
                                        border: curBorder,
                                        boxShadow: focused ? tokens.focusRing(scale) : null,
                                      ),
                                      child: EvTvArtwork.ref(
                                        source: ch.thumbnail ?? fallback,
                                        width: w,
                                        height: h,
                                        designWidth: _cardWDu,
                                        borderRadius: radius,
                                        overlay: Stack(
                                          children: [
                                            Positioned(
                                              right: scale.dp(10),
                                              bottom: scale.dp(10),
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: scale.dp(10),
                                                  vertical: scale.dp(4),
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color.fromRGBO(0, 0, 0, 0.72),
                                                  borderRadius: BorderRadius.circular(scale.dp(6)),
                                                ),
                                                child: Text(
                                                  time,
                                                  style: theme.bodyStyle(
                                                    scale.type.aux,
                                                    fontWeight: FontWeight.w600,
                                                    color: const Color(0xFFFFFFFF),
                                                    height: 1.0,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    SizedBox(height: scale.dp(12)),
                                    Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.bodyStyle(
                                        scale.type.body,
                                        fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                                        color: focused ? tokens.ink : tokens.ink,
                                        height: 1.15,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }
}

/// Top slide-down Cast & Crew horizontal avatar drawer aligned with `p08-drawer-cast.png`.
/// Persists selected `personId` + `scrollOffset` in [evTvDrawerSessionOf] across unmount/remount
/// when opening & returning from [EvTvPersonModal].
class EvTvCastDrawer extends StatefulWidget {
  const EvTvCastDrawer({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvCastDrawer> createState() => _EvTvCastDrawerState();
}

class _EvTvCastDrawerState extends State<EvTvCastDrawer> {
  static const double _diamDu = 160;
  static const double _itemWDu = 176;
  static const double _gapDu = 26;

  final _scope = FocusScopeNode(debugLabel: 'ev_tv_drawer_cast_scope');
  final _shellKey = GlobalKey<EvTvPlayerDrawerShellState>();
  final _scroll = ScrollController();
  final List<FocusNode> _nodes = [];
  int _lastFocusedIdx = 0;
  bool _suppressNextFocusScroll = false;
  bool _appliedInitialFocus = false;
  List<PersonCredit>? _lastPeople;
  bool? _lastLoadingPeople;
  String? _lastPeopleError;

  @override
  void initState() {
    super.initState();
    final flow = widget.controller.flowLogic;
    _captureCastViewState();
    flow.addListener(_onFlowChanged);
    scheduleMicrotask(() {
      if (!mounted || !identical(widget.controller.flowLogic, flow)) return;
      unawaited(flow.loadCast(loadDetail: false));
      _syncFromFlow();
    });
  }

  @override
  void didUpdateWidget(EvTvCastDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.flowLogic.removeListener(_onFlowChanged);
      _appliedInitialFocus = false;
      _lastPeople = null;
      _lastLoadingPeople = null;
      _lastPeopleError = null;
      final flow = widget.controller.flowLogic;
      _captureCastViewState();
      flow.addListener(_onFlowChanged);
      scheduleMicrotask(() {
        if (!mounted || !identical(widget.controller.flowLogic, flow)) return;
        unawaited(flow.loadCast(loadDetail: false));
        _syncFromFlow();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.flowLogic.removeListener(_onFlowChanged);
    for (final n in _nodes) {
      n.dispose();
    }
    _scroll.dispose();
    _scope.dispose();
    super.dispose();
  }

  void _focusRail() {
    if (_nodes.isEmpty) return;
    final idx = _lastFocusedIdx.clamp(0, _nodes.length - 1);
    if (evTvFocusUsable(_nodes[idx])) _nodes[idx].requestFocus();
  }

  void _closeDrawerAndResetMemory() {
    final session = evTvDrawerSessionOf(widget.controller);
    session.castPersonId = null;
    session.castScrollOffset = 0.0;
    widget.controller.back();
  }

  bool _captureCastViewState() {
    final st = widget.controller.flowLogic.state;
    final changed =
        _lastLoadingPeople != st.loadingPeople ||
        !identical(_lastPeople, st.people) ||
        _lastPeopleError != st.peopleError;
    _lastLoadingPeople = st.loadingPeople;
    _lastPeopleError = st.peopleError;
    return changed;
  }

  void _onFlowChanged() {
    if (!mounted) return;
    final changed = _captureCastViewState();
    _syncFromFlow();
    if (changed) setState(() {});
  }

  void _syncFromFlow() {
    final st = widget.controller.flowLogic.state;
    if (st.loadingPeople) return;
    final list = st.people;
    if (_appliedInitialFocus && identical(list, _lastPeople)) return;
    _lastPeople = list;
    _appliedInitialFocus = true;
    evTvResizeFocusNodes(_nodes, list.length, 'ev_tv_cast_card');

    final session = evTvDrawerSessionOf(widget.controller);
    final keepTab = session.keepTabFocus;
    session.keepTabFocus = false;

    if (keepTab || list.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _shellKey.currentState?.focusActiveTab();
      });
      return;
    }

    final savedId = session.castPersonId;
    final savedIdx = savedId != null ? list.indexWhere((p) => p.id == savedId) : -1;
    final targetIdx = savedIdx >= 0 ? savedIdx : 0;
    final savedOffset = savedIdx >= 0 ? session.castScrollOffset : null;
    _lastFocusedIdx = targetIdx;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || targetIdx >= _nodes.length) return;
      if (savedOffset != null && _scroll.hasClients) {
        final maxExt = _scroll.position.maxScrollExtent;
        _scroll.jumpTo(savedOffset.clamp(0.0, maxExt));
        _suppressNextFocusScroll = true;
      }
      if (evTvFocusUsable(_nodes[targetIdx])) {
        _nodes[targetIdx].requestFocus();
      }
    });
  }

  void _openPerson(PersonCredit p, int index) {
    final c = widget.controller;
    c.reportActivity();
    final session = evTvDrawerSessionOf(c);
    session.castPersonId = p.id;
    session.castScrollOffset = _scroll.hasClients ? _scroll.offset : 0.0;
    _lastFocusedIdx = index;

    if (EvTvPlayerRegistry.builderFor(EvTvPlayerSlot.modal) == null) {
      evTvRegisterPlayerDrawerSlots();
    }

    final phase = c.snapshot.value.phase;
    final wasPlaying = phase != PlaybackPhase.paused && phase != PlaybackPhase.ended;
    if (wasPlaying) {
      unawaited(c.session.pause());
    }
    c.open(
      EvTvPlayerSurface.modal(
        EvTvModalKind.person,
        payload: p,
        pausedByOpen: wasPlaying,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;
    final isPaper = tokens.isPaper;

    final d = scale.dp(_diamDu);
    final itemW = scale.dp(_itemWDu);
    final placeholderBg = isPaper ? const Color(0xFFEBE8DE) : const Color(0xFF3A3A42);

    final st = c.flowLogic.state;
    evTvResizeFocusNodes(_nodes, st.people.length, 'ev_tv_cast_card');

    return FocusScope(
      node: _scope,
      autofocus: true,
      child: EvTvPlayerDrawerShell(
            key: _shellKey,
            surfaceKey: const Key('ev_tv_drawer_cast'),
            controller: c,
            activeKind: EvTvPlayerDrawerKind.cast,
            onFocusContent: _focusRail,
            onClose: _closeDrawerAndResetMemory,
            child: st.loadingPeople || st.people.isEmpty
                ? SizedBox(
                    height: scale.dp(220),
                    child: Center(
                      child: Text(
                        st.loadingPeople ? '正在加载演职人员…' : (st.peopleError ?? '暂无演职人员信息'),
                        style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted),
                      ),
                    ),
                  )
              : SizedBox(
                  height: scale.dp(310),
                  child: EvTvDrawerFadeRail(
                    controller: _scroll,
                    child: ListView.separated(
                      key: const Key('ev_tv_drawer_cast_rail'),
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      padding: EdgeInsets.fromLTRB(
                        scale.dp(24),
                        scale.dp(20),
                        scale.dp(24),
                        scale.dp(16),
                      ),
                      itemCount: st.people.length,
                      separatorBuilder: (_, _) => SizedBox(width: scale.dp(_gapDu)),
                      itemBuilder: (_, i) {
                        final p = st.people[i];
                        final role = evTvFormatPersonCreditRole(p);
                        final initial = p.name.trim().isNotEmpty
                            ? p.name.trim().characters.first.toUpperCase()
                            : '?';

                        return EvTvFocusable(
                          key: Key('ev_tv_drawer_person_${p.id}'),
                          kind: EvTvFocusKind.card,
                          focusNode: _nodes[i],
                          semanticLabel: role.isNotEmpty ? '${p.name}，$role' : p.name,
                          onActivity: c.reportActivity,
                          onKeyEvent: (_, e) => evTvDrawerRailKey(
                            context,
                            _nodes,
                            i,
                            e,
                            onExit: _closeDrawerAndResetMemory,
                            onUp: () => _shellKey.currentState?.focusActiveTab(),
                          ),
                          onFocusChange: (f) {
                            if (!f) return;
                            _lastFocusedIdx = i;
                            if (_suppressNextFocusScroll) {
                              _suppressNextFocusScroll = false;
                              return;
                            }
                            if (mounted && _scroll.hasClients) {
                              final t = math
                                  .max(0.0, (i - 2) * scale.dp(_itemWDu + _gapDu))
                                  .clamp(0.0, _scroll.position.maxScrollExtent);
                              _scroll.animateTo(
                                t,
                                duration: EvDurations.normal,
                                curve: EvCurves.out,
                              );
                            }
                          },
                          onSelect: () => _openPerson(p, i),
                          builder: (_, focused) => SizedBox(
                            width: itemW,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: d,
                                  height: d,
                                  decoration: BoxDecoration(
                                    color: placeholderBg,
                                    shape: BoxShape.circle,
                                    border: isPaper && !focused
                                        ? Border.all(color: const Color(0xFFE0DDD2), width: 1)
                                        : null,
                                    boxShadow: focused ? tokens.focusRing(scale) : null,
                                  ),
                                  child: ClipOval(
                                    child: p.avatar != null
                                        ? EvTvArtwork.ref(
                                            source: p.avatar,
                                            width: d,
                                            height: d,
                                            designWidth: _diamDu,
                                          )
                                        : Center(
                                            child: Text(
                                              initial,
                                              style: theme.displayStyle(
                                                scale.type.title,
                                                color: tokens.inkMuted,
                                              ),
                                            ),
                                          ),
                                  ),
                                ),
                                SizedBox(height: scale.dp(12)),
                                Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: theme.bodyStyle(
                                    scale.type.body,
                                    fontWeight: focused ? FontWeight.w700 : FontWeight.w600,
                                    color: focused ? tokens.ink : tokens.ink,
                                    height: 1.15,
                                  ),
                                ),
                                if (role.isNotEmpty) ...[
                                  SizedBox(height: scale.dp(4)),
                                  Text(
                                    role,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: theme.bodyStyle(
                                      scale.type.aux,
                                      color: tokens.inkMuted,
                                      height: 1.15,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
      ),
    );
  }
}
