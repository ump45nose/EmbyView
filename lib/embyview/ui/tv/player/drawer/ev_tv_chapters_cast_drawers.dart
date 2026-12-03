import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_chapters_tab.dart';
import 'package:moonfin/embyview/ui/player/sheet/ev_player_bottom_sheet.dart' show evLocalizePersonRole;
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_artwork.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_cards.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_player_drawer_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

/// Chapters horizontal card drawer above bottom bar.
class EvTvChaptersDrawer extends StatefulWidget {
  const EvTvChaptersDrawer({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvChaptersDrawer> createState() => _EvTvChaptersDrawerState();
}

class _EvTvChaptersDrawerState extends State<EvTvChaptersDrawer> {
  static const double _cardWDu = 280, _cardHDu = 158, _gapDu = 22;
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_drawer_chapters_scope');
  final _scroll = ScrollController();
  final List<FocusNode> _nodes = [];

  void _scrollTo(int i, {bool animate = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final target = math.max(0.0, (i - 1) * EvTvScale.of(context).dp(_cardWDu + _gapDu)).clamp(0.0, _scroll.position.maxScrollExtent);
    animate ? _scroll.animateTo(target, duration: EvDurations.normal, curve: EvCurves.out) : _scroll.jumpTo(target);
  }

  @override
  void dispose() {
    for (final n in _nodes) { n.dispose(); }
    _scroll.dispose(); _scope.dispose();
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
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return FocusScope(
      node: _scope, autofocus: true,
      child: ValueListenableBuilder<PlaybackSnapshot>(
        valueListenable: c.metaSnapshot,
        builder: (_, snap, _) {
          final chapters = snap.chapters, activeIdx = EvChaptersTab.activeChapterIndex(chapters, snap.position);
          if (evTvResizeFocusNodes(_nodes, chapters.length, 'ev_tv_chapter_card') && chapters.isNotEmpty) {
            final init = activeIdx >= 0 ? activeIdx.clamp(0, chapters.length - 1) : 0;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || init >= _nodes.length) return;
              _scrollTo(init, animate: false);
              if (evTvFocusUsable(_nodes[init])) _nodes[init].requestFocus();
            });
          }
          final fallback = _fallbackArt(snap), w = scale.dp(_cardWDu), h = scale.dp(_cardHDu), radius = BorderRadius.circular(scale.dp(14));

          return EvTvPlayerDrawerShell(
            surfaceKey: const Key('ev_tv_drawer_chapters'), hintText: '回到底栏换选集、人物',
            leadingHeader: Text(chapters.isNotEmpty ? '章节 · ${chapters.length} 章' : '章节',
              style: theme.bodyStyle(scale.bodyFont(24), fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF))),
            child: chapters.isEmpty
                ? SizedBox(height: scale.dp(180), child: Center(child: Text('当前影片没有章节信息', style: theme.bodyStyle(scale.bodyFont(22), color: const Color.fromRGBO(255, 255, 255, 0.58)))))
                : SizedBox(
                    height: scale.dp(236),
                    child: ListView.separated(
                      key: const Key('ev_tv_drawer_chapters_rail'), controller: _scroll, scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none, padding: EdgeInsets.symmetric(horizontal: scale.dp(8), vertical: scale.dp(10)),
                      itemCount: chapters.length, separatorBuilder: (_, _) => SizedBox(width: scale.dp(_gapDu)),
                      itemBuilder: (_, i) {
                        final ch = chapters[i], isCur = i == activeIdx;
                        final title = evFormatChapterLabel(ch.name, index: i) ?? '第 ${i + 1} 章', time = evFormatPlayerTime(ch.start);
                        return EvTvFocusable(
                          key: Key('ev_tv_drawer_chapter_$i'), kind: EvTvFocusKind.card, focusNode: _nodes[i], semanticLabel: '$title，$time',
                          onActivity: c.reportActivity,
                          onKeyEvent: (_, e) => evTvDrawerRailKey(context, _nodes, i, e, onExit: c.closeDrawer),
                          onFocusChange: (f) { if (f) _scrollTo(i); },
                          onSelect: () { unawaited(c.seekTo(ch.start)); c.closeDrawer(); },
                          builder: (_, focused) => SizedBox(
                            width: w,
                            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Container(
                                width: w, height: h,
                                decoration: BoxDecoration(color: theme.cardBg, borderRadius: radius, boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
                                child: EvTvArtwork.ref(
                                  source: ch.thumbnail ?? fallback, width: w, height: h, designWidth: _cardWDu, borderRadius: radius,
                                  overlay: Stack(children: [
                                    if (isCur) Positioned(left: scale.dp(10), top: scale.dp(10), child: Container(
                                      padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(4)),
                                      decoration: BoxDecoration(color: const Color(0xFFF5F5F7), borderRadius: BorderRadius.circular(999)),
                                      child: Text('当前', style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w700, color: const Color(0xFF0B0B0D), height: 1.0)),
                                    )),
                                    Positioned(right: scale.dp(10), bottom: scale.dp(10), child: Container(
                                      padding: EdgeInsets.symmetric(horizontal: scale.dp(9), vertical: scale.dp(3)),
                                      decoration: BoxDecoration(color: const Color.fromRGBO(0, 0, 0, 0.72), borderRadius: BorderRadius.circular(scale.dp(6))),
                                      child: Text(time, style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF), height: 1.0)),
                                    )),
                                  ]),
                                ),
                              ),
                              SizedBox(height: scale.dp(12)),
                              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.bodyFont(22),
                                fontWeight: focused ? FontWeight.w600 : FontWeight.w500, color: focused ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.78))),
                            ]),
                          ),
                        );
                      },
                    ),
                  ),
          );
        },
      ),
    );
  }
}

class _CastState {
  const _CastState({this.loading = true, this.people = const [], this.error});
  final bool loading;
  final List<PersonCredit> people;
  final String? error;
}

/// Cast & crew horizontal avatar drawer above bottom bar.
class EvTvCastDrawer extends StatefulWidget {
  const EvTvCastDrawer({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvCastDrawer> createState() => _EvTvCastDrawerState();
}

class _EvTvCastDrawerState extends State<EvTvCastDrawer> {
  static const double _diamDu = 132, _gapDu = 26;
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_drawer_cast_scope');
  final _scroll = ScrollController();
  final _state = ValueNotifier(const _CastState());
  final List<FocusNode> _nodes = [];
  int _token = 0;

  @override void initState() { super.initState(); unawaited(_load()); }

  @override
  void dispose() {
    for (final n in _nodes) { n.dispose(); }
    _scroll.dispose(); _state.dispose(); _scope.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final tok = ++_token, dataSvc = widget.controller.services?.data;
    if (dataSvc == null) { _state.value = const _CastState(loading: false); return; }
    final snap = widget.controller.snapshot.value, itemId = snap.item?.id ?? snap.target.itemId;
    var seriesId = snap.item?.seriesId ?? snap.target.seriesId;
    try {
      var list = await dataSvc.people(itemId);
      if (!mounted || tok != _token) return;
      if (list.isEmpty) {
        if (seriesId == null || seriesId.isEmpty) {
          seriesId = (await dataSvc.detail(itemId)).card.seriesId;
          if (!mounted || tok != _token) return;
        }
        if (seriesId != null && seriesId.isNotEmpty) {
          list = await dataSvc.people(seriesId);
          if (!mounted || tok != _token) return;
        }
      }
      evTvResizeFocusNodes(_nodes, list.length, 'ev_tv_cast_card');
      _state.value = _CastState(loading: false, people: list);
      if (_nodes.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && evTvFocusUsable(_nodes.first)) _nodes.first.requestFocus(); });
      }
    } catch (_) {
      if (mounted && tok == _token) _state.value = const _CastState(loading: false, error: '加载演职员信息失败');
    }
  }

  void _openPerson(PersonCredit p) {
    final c = widget.controller;
    c.reportActivity();
    c.closeDrawer(restoreFocus: false);
    final nav = c.nav ?? EvTvScope.maybeOf(context)?.nav;
    c.onRequestClosePlayer?.call();
    if (nav != null) {
      final role = p.character?.trim().isNotEmpty == true ? p.character!.trim() : evLocalizePersonRole(p.role);
      nav.push(EvTvPersonRoute(p.id, name: p.name, roleHint: role, sourceItem: c.snapshot.value.item));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return FocusScope(
      node: _scope, autofocus: true,
      child: ValueListenableBuilder<_CastState>(
        valueListenable: _state,
        builder: (_, st, _) => EvTvPlayerDrawerShell(
          surfaceKey: const Key('ev_tv_drawer_cast'), hintText: '回到底栏换选集、章节',
          leadingHeader: Text(st.people.isNotEmpty ? '演职员 · ${st.people.length} 人' : '演职员',
            style: theme.bodyStyle(scale.bodyFont(24), fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF))),
          child: st.loading || st.people.isEmpty
              ? SizedBox(height: scale.dp(180), child: Center(child: Text(st.loading ? '正在加载演职员…' : (st.error ?? '暂无演职员信息'),
                  style: theme.bodyStyle(scale.bodyFont(22), color: const Color.fromRGBO(255, 255, 255, 0.58)))))
              : SizedBox(
                  height: scale.dp(228),
                  child: ListView.separated(
                    key: const Key('ev_tv_drawer_cast_rail'), controller: _scroll, scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none, padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(10)),
                    itemCount: st.people.length, separatorBuilder: (_, _) => SizedBox(width: scale.dp(_gapDu)),
                    itemBuilder: (_, i) {
                      final p = st.people[i], role = p.character?.trim().isNotEmpty == true ? p.character!.trim() : evLocalizePersonRole(p.role);
                      return EvTvPersonCard(
                        key: Key('ev_tv_drawer_person_${p.id}'), name: p.name, role: role, avatar: p.avatar,
                        designDiameter: _diamDu, focusNode: _nodes[i], onActivity: c.reportActivity,
                        onKeyEvent: (_, e) => evTvDrawerRailKey(context, _nodes, i, e, onExit: c.closeDrawer),
                        onFocusChange: (f) {
                          if (f && mounted && _scroll.hasClients) {
                            final t = math.max(0.0, (i - 2) * scale.dp(_diamDu + _gapDu)).clamp(0.0, _scroll.position.maxScrollExtent);
                            _scroll.animateTo(t, duration: EvDurations.normal, curve: EvCurves.out);
                          }
                        },
                        onSelect: () => _openPerson(p),
                      );
                    },
                  ),
                ),
        ),
      ),
    );
  }
}
