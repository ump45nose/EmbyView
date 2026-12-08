import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_artwork.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_player_drawer_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

/// Top slide-down Episodes tab content aligned with `p07-drawer-eps.png`.
class EvTvEpisodesDrawer extends StatefulWidget {
  const EvTvEpisodesDrawer({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvEpisodesDrawer> createState() => _EvTvEpisodesDrawerState();
}

class _EvTvEpisodesDrawerState extends State<EvTvEpisodesDrawer> {
  static const double _cardWDu = 336;
  static const double _cardHDu = 189;
  static const double _gapDu = 22;

  final _scope = FocusScopeNode(debugLabel: 'ev_tv_drawer_eps_scope');
  final _shellKey = GlobalKey<EvTvPlayerDrawerShellState>();
  final _scroll = ScrollController();
  final List<FocusNode> _epNodes = [];
  final List<FocusNode> _seasonNodes = [];
  int _lastFocusedEpIdx = 0;
  bool _appliedInitialFocus = false;
  bool _focusRailOnNextApply = true;
  List<EpisodeCard>? _lastEpisodes;
  List<SeasonSummary>? _lastSeasons;
  int? _lastSeasonIdx;
  bool? _lastLoadingEpisodes;
  String? _lastEpisodesError;
  String? _lastItemId;

  @override
  void initState() {
    super.initState();
    final flow = widget.controller.flowLogic;
    _captureEpisodesViewState();
    flow.addListener(_onFlowChanged);
    scheduleMicrotask(() {
      if (!mounted || !identical(widget.controller.flowLogic, flow)) return;
      unawaited(flow.loadEpisodes());
      _syncFromFlow();
    });
  }

  @override
  void didUpdateWidget(EvTvEpisodesDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.flowLogic.removeListener(_onFlowChanged);
      _appliedInitialFocus = false;
      _focusRailOnNextApply = true;
      _lastEpisodes = null;
      _lastSeasons = null;
      _lastSeasonIdx = null;
      _lastLoadingEpisodes = null;
      _lastEpisodesError = null;
      _lastItemId = null;
      final flow = widget.controller.flowLogic;
      _captureEpisodesViewState();
      flow.addListener(_onFlowChanged);
      scheduleMicrotask(() {
        if (!mounted || !identical(widget.controller.flowLogic, flow)) return;
        unawaited(flow.loadEpisodes());
        _syncFromFlow();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.flowLogic.removeListener(_onFlowChanged);
    for (final n in _epNodes) {
      n.dispose();
    }
    for (final n in _seasonNodes) {
      n.dispose();
    }
    _scroll.dispose();
    _scope.dispose();
    super.dispose();
  }

  String get _playingId =>
      widget.controller.flowLogic.state.playback.item?.id ??
      widget.controller.flowLogic.state.itemId;

  bool _captureEpisodesViewState() {
    final st = widget.controller.flowLogic.state;
    final changed =
        _lastLoadingEpisodes != st.loadingEpisodes ||
        !identical(_lastSeasons, st.seasons) ||
        _lastSeasonIdx != st.seasonIndex ||
        !identical(_lastEpisodes, st.episodes) ||
        _lastEpisodesError != st.episodesError ||
        _lastItemId != st.itemId;
    _lastLoadingEpisodes = st.loadingEpisodes;
    _lastSeasons = st.seasons;
    _lastEpisodesError = st.episodesError;
    _lastItemId = st.itemId;
    return changed;
  }

  void _onFlowChanged() {
    if (!mounted) return;
    final changed = _captureEpisodesViewState();
    _syncFromFlow();
    if (changed) setState(() {});
  }

  void _syncFromFlow() {
    final st = widget.controller.flowLogic.state;
    if (st.loadingEpisodes) return;
    if (_appliedInitialFocus &&
        identical(st.episodes, _lastEpisodes) &&
        st.seasonIndex == _lastSeasonIdx) {
      return;
    }
    _lastEpisodes = st.episodes;
    _lastSeasonIdx = st.seasonIndex;
    _appliedInitialFocus = true;
    final focusRail = _focusRailOnNextApply;
    _focusRailOnNextApply = true;

    evTvResizeFocusNodes(_epNodes, st.episodes.length, 'ev_tv_ep_card');
    evTvResizeFocusNodes(_seasonNodes, st.seasons.length, 'ev_tv_ep_season');
    final curIdx = st.episodes.indexWhere((e) => e.card.id == _playingId);
    final initIdx = curIdx >= 0 ? curIdx : 0;
    _lastFocusedEpIdx = initIdx;

    final session = evTvDrawerSessionOf(widget.controller);
    if (session.keepTabFocus) {
      session.keepTabFocus = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (st.episodes.isNotEmpty) _scrollTo(initIdx, animate: false);
        _shellKey.currentState?.focusActiveTab();
      });
      return;
    }
    if (focusRail && st.episodes.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || initIdx >= _epNodes.length) return;
        _scrollTo(initIdx, animate: false);
        if (evTvFocusUsable(_epNodes[initIdx])) _epNodes[initIdx].requestFocus();
      });
    } else if (st.episodes.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _shellKey.currentState?.focusActiveTab();
      });
    }
  }

  Future<void> _selectSeason(int idx) async {
    final flow = widget.controller.flowLogic;
    if (idx == flow.state.seasonIndex) return;
    _focusRailOnNextApply = false;
    await flow.selectSeason(idx);
  }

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
    if (_epNodes.isEmpty) return;
    final idx = _lastFocusedEpIdx.clamp(0, _epNodes.length - 1);
    if (evTvFocusUsable(_epNodes[idx])) _epNodes[idx].requestFocus();
  }

  Future<void> _playEpisode(EpisodeCard ep) async {
    final c = widget.controller;
    c.reportActivity();
    if (ep.card.id == _playingId) {
      c.back();
      return;
    }
    await c.flowLogic.playEpisode(ep);
    if (!mounted) return;
    final target = c.flowLogic.takeReplacementTarget();
    if (target != null) {
      if (c.onReplaceTarget?.call(target) == true) {
        c.close();
      } else if (c.session is PlaybackQueueControl) {
        c.showToast('未能切换到该集', icon: EvIcons.warn);
      } else {
        c.showToast('当前播放会话不支持直接切集', icon: EvIcons.info);
      }
      return;
    }
    final err = c.flowLogic.state.actionError;
    if (err != null) {
      c.showToast(err, icon: EvIcons.warn);
      return;
    }
    c.close();
  }

  KeyEventResult _seasonKey(int i, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.left) {
      if (i > 0) {
        if (evTvFocusUsable(_seasonNodes[i - 1])) _seasonNodes[i - 1].requestFocus();
      } else {
        _shellKey.currentState?.focusLastTab();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right) {
      if (i + 1 < _seasonNodes.length && evTvFocusUsable(_seasonNodes[i + 1])) {
        _seasonNodes[i + 1].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      _focusRail();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      widget.controller.back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static String _seasonLabel(SeasonSummary s) {
    final name = s.name.trim();
    final m = RegExp(r'^季\s*(\d+)$').firstMatch(name);
    if (m != null) return '第 ${m.group(1)} 季';
    return name.isNotEmpty ? name : (s.number != null ? '第 ${s.number} 季' : '正片');
  }

  static String _episodeAuxText({
    required bool isCur,
    required bool watched,
    required PlaybackSnapshot snap,
    required Duration? epDuration,
  }) {
    if (isCur) {
      final total = snap.duration ?? epDuration;
      if (total != null && total > Duration.zero && snap.position > const Duration(seconds: 60)) {
        final remSec = (total - snap.position).inSeconds;
        if (remSec > 0) {
          final remMin = math.max(1, (remSec / 60).ceil());
          return '剩 $remMin 分钟';
        }
      }
      return '正在播放';
    }
    if (watched) return '已看';
    if (epDuration != null && epDuration > Duration.zero) {
      return '${math.max(1, epDuration.inMinutes)} 分钟';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;
    final isPaper = tokens.isPaper;

    final st = c.flowLogic.state;
    evTvResizeFocusNodes(_epNodes, st.episodes.length, 'ev_tv_ep_card');
    evTvResizeFocusNodes(_seasonNodes, st.seasons.length, 'ev_tv_ep_season');
    final snap = st.playback;
    final playFrac =
        (snap.duration != null && snap.duration!.inMilliseconds > 0)
            ? (snap.position.inMilliseconds / snap.duration!.inMilliseconds).clamp(0.0, 1.0)
            : null;

    final pillTrackBg = isPaper
        ? const Color.fromRGBO(20, 20, 19, 0.07)
        : const Color.fromRGBO(255, 255, 255, 0.08);

    final Widget? seasonBar = st.seasons.length > 1
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Container(
                      key: const Key('ev_tv_drawer_seasons'),
                      padding: EdgeInsets.all(scale.dp(6)),
                      decoration: BoxDecoration(
                        color: pillTrackBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < st.seasons.length; i++)
                            EvTvFocusable(
                              key: Key('ev_tv_drawer_season_${st.seasons[i].id}'),
                              kind: EvTvFocusKind.tab,
                              enableScale: false,
                              focusNode: _seasonNodes[i],
                              semanticLabel: _seasonLabel(st.seasons[i]),
                              onActivity: c.reportActivity,
                              onKeyEvent: (_, e) => _seasonKey(i, e),
                              onSelect: () => unawaited(_selectSeason(i)),
                              builder: (_, focused) {
                                final on = i == st.seasonIndex;
                                final Color bg;
                                final Color fg;
                                if (focused) {
                                  bg = tokens.focusBg;
                                  fg = tokens.focusFg;
                                } else if (on) {
                                  bg = isPaper ? tokens.activeBg : const Color(0xFFF5F5F7);
                                  fg = isPaper ? tokens.activeFg : const Color(0xFF0B0B0D);
                                } else {
                                  bg = const Color(0x00000000);
                                  fg = tokens.inkMuted;
                                }
                                return AnimatedContainer(
                                  duration: EvDurations.fast,
                                  curve: EvCurves.out,
                                  height: scale.dp(56),
                                  padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: bg,
                                    borderRadius: BorderRadius.circular(999),
                                    boxShadow: focused ? tokens.focusRing(scale) : null,
                                  ),
                                  child: Text(
                                    _seasonLabel(st.seasons[i]),
                                    maxLines: 1,
                                    softWrap: false,
                                    style: theme.bodyStyle(
                                      scale.type.body,
                                      fontWeight: (on || focused) ? FontWeight.w700 : FontWeight.w500,
                                      color: fg,
                                      height: 1.05,
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              : null;

          final w = scale.dp(_cardWDu);
          final h = scale.dp(_cardHDu);
          final radius = BorderRadius.circular(scale.dp(14));

          final Widget body = st.loadingEpisodes || st.episodes.isEmpty
              ? SizedBox(
                  height: scale.dp(220),
                  child: Center(
                    child: Text(
                      st.loadingEpisodes ? '正在加载剧集…' : (st.episodesError ?? '暂无剧集信息'),
                      style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted),
                    ),
                  ),
                )
              : SizedBox(
                  height: scale.dp(336),
                  child: EvTvDrawerFadeRail(
                    controller: _scroll,
                    child: ListView.separated(
                      key: const Key('ev_tv_drawer_eps_rail'),
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      padding: EdgeInsets.fromLTRB(
                        scale.dp(24),
                        scale.dp(20),
                        scale.dp(24),
                        scale.dp(16),
                      ),
                      itemCount: st.episodes.length,
                      separatorBuilder: (_, _) => SizedBox(width: scale.dp(_gapDu)),
                      itemBuilder: (_, i) {
                        final ep = st.episodes[i];
                        final isCur = ep.card.id == _playingId;
                        final watched = ep.played == true && !isCur;
                        final dur = ep.card.duration;
                        final epNo = ep.episodeNumber ?? ep.card.episodeNumber;
                        final titleText = epNo != null
                            ? '$epNo · ${ep.card.title}'
                            : ep.card.title;
                        final auxText = _episodeAuxText(
                          isCur: isCur,
                          watched: watched,
                          snap: snap,
                          epDuration: dur,
                        );
                        final still = ep.still.layers.isNotEmpty
                            ? ep.still
                            : ep.card.art.landscape;

                        return EvTvFocusable(
                          key: Key('ev_tv_drawer_ep_${ep.card.id}'),
                          kind: EvTvFocusKind.card,
                          focusNode: _epNodes[i],
                          semanticLabel: auxText.isNotEmpty ? '$titleText，$auxText' : titleText,
                          onActivity: c.reportActivity,
                          onKeyEvent: (_, e) => evTvDrawerRailKey(
                            context,
                            _epNodes,
                            i,
                            e,
                            onExit: c.back,
                            onUp: () {
                              if (_seasonNodes.length > 1) {
                                final sNode = _seasonNodes[st.seasonIndex.clamp(0, _seasonNodes.length - 1)];
                                if (evTvFocusUsable(sNode)) {
                                  sNode.requestFocus();
                                  return;
                                }
                              }
                              _shellKey.currentState?.focusActiveTab();
                            },
                          ),
                          onFocusChange: (f) {
                            if (f) {
                              _lastFocusedEpIdx = i;
                              _scrollTo(i);
                            }
                          },
                          onSelect: () => unawaited(_playEpisode(ep)),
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
                                    child: EvTvArtwork(
                                      plan: still,
                                      width: w,
                                      height: h,
                                      designWidth: _cardWDu,
                                      borderRadius: radius,
                                      overrideFit: BoxFit.cover,
                                      showFallbackTitle: false,
                                      overlay: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (watched)
                                            const ColoredBox(
                                              color: Color.fromRGBO(0, 0, 0, 0.38),
                                            ),
                                          if (watched)
                                            Positioned(
                                              right: scale.dp(10),
                                              top: scale.dp(10),
                                              child: Container(
                                                key: Key('ev_tv_drawer_ep_watched_${ep.card.id}'),
                                                width: scale.dp(34),
                                                height: scale.dp(34),
                                                alignment: Alignment.center,
                                                decoration: const BoxDecoration(
                                                  color: Color.fromRGBO(0, 0, 0, 0.60),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: EvIcon(
                                                  EvIcons.check,
                                                  size: scale.type.marker(scale.type.aux),
                                                  color: const Color(0xFFFFFFFF),
                                                ),
                                              ),
                                            ),
                                          if (isCur)
                                            Positioned(
                                              left: scale.dp(10),
                                              top: scale.dp(10),
                                              child: Container(
                                                key: const Key('ev_tv_drawer_ep_playing_badge'),
                                                height: scale.dp(40),
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: scale.dp(14),
                                                ),
                                                decoration: BoxDecoration(
                                                  color: isPaper
                                                      ? tokens.accent
                                                      : const Color(0xFFF5F5F7),
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    EvIcon(
                                                      EvIcons.play,
                                                      size: scale.type.icon(scale.type.aux),
                                                      color: isPaper
                                                          ? const Color(0xFFFFFFFF)
                                                          : const Color(0xFF0B0B0D),
                                                    ),
                                                    SizedBox(width: scale.dp(6)),
                                                    Text(
                                                      '正在播放',
                                                      maxLines: 1,
                                                      softWrap: false,
                                                      style: theme.bodyStyle(
                                                        scale.type.aux,
                                                        fontWeight: FontWeight.w700,
                                                        color: isPaper
                                                            ? const Color(0xFFFFFFFF)
                                                            : const Color(0xFF0B0B0D),
                                                        height: 1.0,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          if (isCur && playFrac != null)
                                            Positioned(
                                              left: 0,
                                              right: 0,
                                              bottom: 0,
                                              height: scale.dp(5),
                                              child: ColoredBox(
                                                key: const Key('ev_tv_drawer_ep_progress'),
                                                color: const Color.fromRGBO(255, 255, 255, 0.28),
                                                child: Align(
                                                  alignment: Alignment.centerLeft,
                                                  child: FractionallySizedBox(
                                                    widthFactor: playFrac,
                                                    heightFactor: 1.0,
                                                    child: const ColoredBox(
                                                      color: Color(0xFFFFFFFF),
                                                    ),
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
                                    titleText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.bodyStyle(
                                      scale.type.body,
                                      fontWeight: FontWeight.w600,
                                      color: focused ? tokens.ink : tokens.ink,
                                      height: 1.15,
                                    ),
                                  ),
                                  if (auxText.isNotEmpty) ...[
                                    SizedBox(height: scale.dp(4)),
                                    Text(
                                      auxText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.bodyStyle(
                                        scale.type.aux,
                                        color: tokens.inkMuted,
                                        height: 1.15,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                );

          return FocusScope(
            node: _scope,
            autofocus: true,
            child: EvTvPlayerDrawerShell(
              key: _shellKey,
              surfaceKey: const Key('ev_tv_drawer_episodes'),
              controller: c,
              activeKind: EvTvPlayerDrawerKind.episodes,
              trailingHeader: seasonBar,
              onFocusContent: _focusRail,
              onTabsExitRight: _seasonNodes.length > 1
                  ? () {
                      if (evTvFocusUsable(_seasonNodes.first)) {
                        _seasonNodes.first.requestFocus();
                      }
                    }
                  : null,
              child: body,
            ),
          );
  }
}
