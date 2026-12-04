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

class _EpisodesData {
  const _EpisodesData({
    this.loading = true,
    this.seasons = const [],
    this.seasonIdx = 0,
    this.episodes = const [],
    this.error,
  });

  final bool loading;
  final List<SeasonSummary> seasons;
  final int seasonIdx;
  final List<EpisodeCard> episodes;
  final String? error;
}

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
  final _data = ValueNotifier(const _EpisodesData());
  final Map<String, List<EpisodeCard>> _cache = {};
  final List<FocusNode> _epNodes = [];
  final List<FocusNode> _seasonNodes = [];
  String? _seriesId;
  int _lastFocusedEpIdx = 0;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadInitial());
  }

  @override
  void dispose() {
    for (final n in _epNodes) {
      n.dispose();
    }
    for (final n in _seasonNodes) {
      n.dispose();
    }
    _scroll.dispose();
    _data.dispose();
    _scope.dispose();
    super.dispose();
  }

  String get _playingId =>
      widget.controller.snapshot.value.item?.id ??
      widget.controller.snapshot.value.target.itemId;

  List<EpisodeCard> _fallback() {
    final s = widget.controller.snapshot.value;
    final list = <EpisodeCard>[];
    for (final card in [s.previousEpisode, s.item, s.nextEpisode]) {
      if (card == null || list.any((e) => e.card.id == card.id)) continue;
      list.add(
        EpisodeCard(
          card: card,
          episodeNumber: card.episodeNumber,
          still: card.art.landscape,
        ),
      );
    }
    return list;
  }

  Future<void> _loadInitial() async {
    final tok = ++_token;
    final snap = widget.controller.snapshot.value;
    final dataSvc = widget.controller.services?.data;
    if (dataSvc == null) {
      _apply(const [], 0, _fallback());
      return;
    }
    try {
      var sid = snap.item?.seriesId ?? snap.target.seriesId;
      var seasonId = snap.item?.seasonId ?? snap.target.seasonId;
      if (sid == null || sid.isEmpty) {
        final d = await dataSvc.detail(_playingId);
        if (!mounted || tok != _token) return;
        sid = d.card.seriesId;
        seasonId ??= d.card.seasonId;
      }
      if (sid == null || sid.isEmpty) {
        _apply(const [], 0, _fallback());
        return;
      }
      _seriesId = sid;
      final seasons = await dataSvc.seasons(sid);
      if (!mounted || tok != _token) return;
      if (seasons.isEmpty) {
        _apply(const [], 0, _fallback());
        return;
      }
      var sIdx = seasonId != null ? seasons.indexWhere((s) => s.id == seasonId) : -1;
      if (sIdx < 0 && snap.item?.seasonNumber != null) {
        sIdx = seasons.indexWhere((s) => s.number == snap.item!.seasonNumber);
      }
      if (sIdx < 0) sIdx = 0;
      final res = await dataSvc.episodes(sid, seasons[sIdx].id);
      if (!mounted || tok != _token) return;
      _cache[seasons[sIdx].id] = res.episodes;
      _apply(seasons, sIdx, res.episodes);
    } catch (_) {
      if (!mounted || tok != _token) return;
      final fb = _fallback();
      if (fb.isNotEmpty) {
        _apply(const [], 0, fb);
      } else {
        _data.value = const _EpisodesData(loading: false, error: '加载剧集列表失败');
        _focusTabIfRequested();
      }
    }
  }

  Future<void> _selectSeason(int idx) async {
    final cur = _data.value;
    if (idx < 0 || idx >= cur.seasons.length || idx == cur.seasonIdx) return;
    final season = cur.seasons[idx];
    final cached = _cache[season.id];
    if (cached != null) {
      _apply(cur.seasons, idx, cached, focusRail: false);
      return;
    }
    final dataSvc = widget.controller.services?.data;
    final sid = _seriesId;
    if (dataSvc == null || sid == null) return;
    final tok = ++_token;
    _data.value = _EpisodesData(
      loading: true,
      seasons: cur.seasons,
      seasonIdx: idx,
      episodes: cur.episodes,
    );
    try {
      final res = await dataSvc.episodes(sid, season.id);
      if (!mounted || tok != _token) return;
      _cache[season.id] = res.episodes;
      _apply(cur.seasons, idx, res.episodes, focusRail: false);
    } catch (_) {
      if (mounted && tok == _token) {
        _data.value = _EpisodesData(
          loading: false,
          seasons: cur.seasons,
          seasonIdx: idx,
          error: '加载该季剧集失败',
        );
      }
    }
  }

  void _focusTabIfRequested() {
    final session = evTvDrawerSessionOf(widget.controller);
    if (!session.keepTabFocus) return;
    session.keepTabFocus = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _shellKey.currentState?.focusActiveTab();
    });
  }

  void _apply(
    List<SeasonSummary> seasons,
    int sIdx,
    List<EpisodeCard> eps, {
    bool focusRail = true,
  }) {
    evTvResizeFocusNodes(_epNodes, eps.length, 'ev_tv_ep_card');
    evTvResizeFocusNodes(_seasonNodes, seasons.length, 'ev_tv_ep_season');
    final curIdx = eps.indexWhere((e) => e.card.id == _playingId);
    final initIdx = curIdx >= 0 ? curIdx : 0;
    _lastFocusedEpIdx = initIdx;
    _data.value = _EpisodesData(
      loading: false,
      seasons: seasons,
      seasonIdx: sIdx,
      episodes: eps,
    );
    final session = evTvDrawerSessionOf(widget.controller);
    if (session.keepTabFocus) {
      session.keepTabFocus = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (eps.isNotEmpty) _scrollTo(initIdx, animate: false);
        _shellKey.currentState?.focusActiveTab();
      });
      return;
    }
    if (focusRail && eps.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || initIdx >= _epNodes.length) return;
        _scrollTo(initIdx, animate: false);
        if (evTvFocusUsable(_epNodes[initIdx])) _epNodes[initIdx].requestFocus();
      });
    } else if (eps.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _shellKey.currentState?.focusActiveTab();
      });
    }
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
    if (c.session case final PlaybackQueueControl q) {
      try {
        if (await q.playEpisode(ep.card.id)) {
          c.close();
        } else {
          c.showToast('未能切换到该集', icon: EvIcons.warn);
        }
      } catch (e) {
        c.showToast(e is EmbyViewFailure ? e.reason : '切集失败', icon: EvIcons.warn);
      }
    } else {
      c.showToast('当前播放会话不支持直接切集', icon: EvIcons.info);
    }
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

    return FocusScope(
      node: _scope,
      autofocus: true,
      child: ValueListenableBuilder<_EpisodesData>(
        valueListenable: _data,
        builder: (_, st, _) {
          final snap = c.snapshot.value;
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
                                final on = i == st.seasonIdx;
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

          final Widget body = st.loading || st.episodes.isEmpty
              ? SizedBox(
                  height: scale.dp(220),
                  child: Center(
                    child: Text(
                      st.loading ? '正在加载剧集…' : (st.error ?? '暂无剧集信息'),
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
                                final sNode = _seasonNodes[st.seasonIdx.clamp(0, _seasonNodes.length - 1)];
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
                                                  size: scale.dp(20),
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
                                                      size: scale.dp(16),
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

          return EvTvPlayerDrawerShell(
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
          );
        },
      ),
    );
  }
}
