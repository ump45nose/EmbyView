import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_cards.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_player_drawer_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

class _EpisodesData {
  const _EpisodesData({this.loading = true, this.seasons = const [], this.seasonIdx = 0, this.episodes = const [], this.error});
  final bool loading;
  final List<SeasonSummary> seasons;
  final int seasonIdx;
  final List<EpisodeCard> episodes;
  final String? error;
}

/// Episodes drawer above bottom bar (`playerEps` in `tv.html`).
/// Focused episode overview refreshes locally via [ValueNotifier] without rebuilding the drawer.
class EvTvEpisodesDrawer extends StatefulWidget {
  const EvTvEpisodesDrawer({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvEpisodesDrawer> createState() => _EvTvEpisodesDrawerState();
}

class _EvTvEpisodesDrawerState extends State<EvTvEpisodesDrawer> {
  static const double _cardWDu = 300, _cardHDu = 169, _gapDu = 22;

  final _scope = FocusScopeNode(debugLabel: 'ev_tv_drawer_eps_scope');
  final _scroll = ScrollController();
  final _data = ValueNotifier(const _EpisodesData());
  final _focusedEp = ValueNotifier<EpisodeCard?>(null);
  final Map<String, List<EpisodeCard>> _cache = {};
  final List<FocusNode> _epNodes = [], _seasonNodes = [];
  String? _seriesId;
  int _token = 0;

  @override void initState() { super.initState(); unawaited(_loadInitial()); }

  @override
  void dispose() {
    for (final n in _epNodes) { n.dispose(); }
    for (final n in _seasonNodes) { n.dispose(); }
    _scroll.dispose(); _data.dispose(); _focusedEp.dispose(); _scope.dispose();
    super.dispose();
  }

  String get _playingId => widget.controller.snapshot.value.item?.id ?? widget.controller.snapshot.value.target.itemId;

  List<EpisodeCard> _fallback() {
    final s = widget.controller.snapshot.value, list = <EpisodeCard>[];
    for (final card in [s.previousEpisode, s.item, s.nextEpisode]) {
      if (card == null || list.any((e) => e.card.id == card.id)) continue;
      list.add(EpisodeCard(card: card, episodeNumber: card.episodeNumber, still: card.art.landscape));
    }
    return list;
  }

  Future<void> _loadInitial() async {
    final tok = ++_token, snap = widget.controller.snapshot.value, dataSvc = widget.controller.services?.data;
    if (dataSvc == null) { _apply(const [], 0, _fallback()); return; }
    try {
      var sid = snap.item?.seriesId ?? snap.target.seriesId;
      var seasonId = snap.item?.seasonId ?? snap.target.seasonId;
      if (sid == null || sid.isEmpty) {
        final d = await dataSvc.detail(_playingId);
        if (!mounted || tok != _token) return;
        sid = d.card.seriesId; seasonId ??= d.card.seasonId;
      }
      if (sid == null || sid.isEmpty) { _apply(const [], 0, _fallback()); return; }
      _seriesId = sid;
      final seasons = await dataSvc.seasons(sid);
      if (!mounted || tok != _token) return;
      if (seasons.isEmpty) { _apply(const [], 0, _fallback()); return; }
      var sIdx = seasonId != null ? seasons.indexWhere((s) => s.id == seasonId) : -1;
      if (sIdx < 0 && snap.item?.seasonNumber != null) sIdx = seasons.indexWhere((s) => s.number == snap.item!.seasonNumber);
      if (sIdx < 0) sIdx = 0;
      final res = await dataSvc.episodes(sid, seasons[sIdx].id);
      if (!mounted || tok != _token) return;
      _cache[seasons[sIdx].id] = res.episodes;
      _apply(seasons, sIdx, res.episodes);
    } catch (_) {
      if (!mounted || tok != _token) return;
      final fb = _fallback();
      fb.isNotEmpty ? _apply(const [], 0, fb) : _data.value = const _EpisodesData(loading: false, error: '加载剧集列表失败');
    }
  }

  Future<void> _selectSeason(int idx) async {
    final cur = _data.value;
    if (idx < 0 || idx >= cur.seasons.length || idx == cur.seasonIdx) return;
    final season = cur.seasons[idx], cached = _cache[season.id];
    if (cached != null) { _apply(cur.seasons, idx, cached, focusRail: false); return; }
    final dataSvc = widget.controller.services?.data, sid = _seriesId;
    if (dataSvc == null || sid == null) return;
    final tok = ++_token;
    _data.value = _EpisodesData(loading: true, seasons: cur.seasons, seasonIdx: idx, episodes: cur.episodes);
    try {
      final res = await dataSvc.episodes(sid, season.id);
      if (!mounted || tok != _token) return;
      _cache[season.id] = res.episodes;
      _apply(cur.seasons, idx, res.episodes, focusRail: false);
    } catch (_) {
      if (mounted && tok == _token) _data.value = _EpisodesData(loading: false, seasons: cur.seasons, seasonIdx: idx, error: '加载该季剧集失败');
    }
  }

  void _apply(List<SeasonSummary> seasons, int sIdx, List<EpisodeCard> eps, {bool focusRail = true}) {
    evTvResizeFocusNodes(_epNodes, eps.length, 'ev_tv_ep_card');
    evTvResizeFocusNodes(_seasonNodes, seasons.length, 'ev_tv_ep_season');
    final curIdx = eps.indexWhere((e) => e.card.id == _playingId), initIdx = curIdx >= 0 ? curIdx : 0;
    _focusedEp.value = eps.isNotEmpty ? eps[initIdx] : null;
    _data.value = _EpisodesData(loading: false, seasons: seasons, seasonIdx: sIdx, episodes: eps);
    if (focusRail && eps.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || initIdx >= _epNodes.length) return;
        _scrollTo(initIdx, animate: false);
        if (evTvFocusUsable(_epNodes[initIdx])) _epNodes[initIdx].requestFocus();
      });
    }
  }

  void _scrollTo(int i, {bool animate = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final target = math.max(0.0, (i - 1) * EvTvScale.of(context).dp(_cardWDu + _gapDu)).clamp(0.0, _scroll.position.maxScrollExtent);
    animate ? _scroll.animateTo(target, duration: EvDurations.normal, curve: EvCurves.out) : _scroll.jumpTo(target);
  }

  Future<void> _playEpisode(EpisodeCard ep) async {
    final c = widget.controller;
    c.reportActivity();
    if (ep.card.id == _playingId) { c.closeDrawer(); return; }
    if (c.session case final PlaybackQueueControl q) {
      try {
        if (await q.playEpisode(ep.card.id)) { c.closeDrawer(restoreFocus: false); }
        else { c.showToast('未能切换到该集', icon: EvIcons.warn); }
      } catch (e) { c.showToast(e is EmbyViewFailure ? e.reason : '切集失败', icon: EvIcons.warn); }
    } else { c.showToast('当前播放会话不支持直接切集', icon: EvIcons.info); }
  }

  KeyEventResult _seasonKey(int i, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.left && i > 0) { if (evTvFocusUsable(_seasonNodes[i - 1])) _seasonNodes[i - 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right && i + 1 < _seasonNodes.length) { if (evTvFocusUsable(_seasonNodes[i + 1])) _seasonNodes[i + 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) {
      if (_epNodes.isNotEmpty) {
        final cur = _data.value.episodes.indexWhere((ep) => ep.card.id == _focusedEp.value?.card.id);
        final t = _epNodes[cur >= 0 ? cur : 0];
        if (evTvFocusUsable(t)) t.requestFocus();
      } else { widget.controller.closeDrawer(); }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) { widget.controller.closeDrawer(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  static String _seasonLabel(SeasonSummary s) {
    final name = s.name.trim(), m = RegExp(r'^季\s*(\d+)$').firstMatch(name);
    if (m != null) return '第 ${m.group(1)} 季';
    return name.isNotEmpty ? name : (s.number != null ? '第 ${s.number} 季' : '正片');
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return FocusScope(
      node: _scope, autofocus: true,
      child: ValueListenableBuilder<_EpisodesData>(
        valueListenable: _data,
        builder: (_, st, _) {
          final snap = c.snapshot.value;
          final playFrac = (snap.duration != null && snap.duration!.inMilliseconds > 0)
              ? (snap.position.inMilliseconds / snap.duration!.inMilliseconds).clamp(0.0, 1.0) : null;

          final header = st.seasons.length > 1
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Container(
                    padding: EdgeInsets.all(scale.dp(5)),
                    decoration: BoxDecoration(color: const Color.fromRGBO(255, 255, 255, 0.08), borderRadius: BorderRadius.circular(999)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < st.seasons.length; i++)
                        EvTvFocusable(
                          key: Key('ev_tv_drawer_season_${st.seasons[i].id}'), kind: EvTvFocusKind.tab, enableScale: false,
                          focusNode: _seasonNodes[i], onActivity: c.reportActivity,
                          onKeyEvent: (_, e) => _seasonKey(i, e), onSelect: () => unawaited(_selectSeason(i)),
                          builder: (_, focused) {
                            final on = i == st.seasonIdx;
                            return AnimatedContainer(
                              duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(42),
                              padding: EdgeInsets.symmetric(horizontal: scale.dp(18)), alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: focused ? const Color(0xFFFFFFFF) : (on ? const Color(0xFFF5F5F7) : const Color(0x00000000)),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(_seasonLabel(st.seasons[i]), style: theme.bodyStyle(scale.auxFont(20),
                                fontWeight: (on || focused) ? FontWeight.w700 : FontWeight.w500,
                                color: (on || focused) ? const Color(0xFF0B0B0D) : const Color.fromRGBO(255, 255, 255, 0.78))),
                            );
                          },
                        ),
                    ]),
                  ),
                )
              : Text(st.seasons.isNotEmpty ? _seasonLabel(st.seasons.first) : '选集',
                  style: theme.bodyStyle(scale.bodyFont(24), fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF)));

          final Widget body = st.loading || st.episodes.isEmpty
              ? SizedBox(height: scale.dp(200), child: Center(child: Text(st.loading ? '正在加载剧集…' : (st.error ?? '暂无可选剧集'),
                  style: theme.bodyStyle(scale.bodyFont(22), color: const Color.fromRGBO(255, 255, 255, 0.6)))))
              : SizedBox(
                  height: scale.dp(268),
                  child: ListView.separated(
                    key: const Key('ev_tv_drawer_eps_rail'), controller: _scroll, scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none, padding: EdgeInsets.symmetric(horizontal: scale.dp(8), vertical: scale.dp(10)),
                    itemCount: st.episodes.length, separatorBuilder: (_, _) => SizedBox(width: scale.dp(_gapDu)),
                    itemBuilder: (_, i) {
                      final ep = st.episodes[i], isCur = ep.card.id == _playingId, dur = ep.card.duration;
                      final prog = isCur ? playFrac
                          : (ep.resumePosition != null && dur != null && dur.inMilliseconds > 0
                              ? (ep.resumePosition!.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0) : null);
                      final epNo = ep.episodeNumber ?? ep.card.episodeNumber;
                      return EvTvCard.episode(
                        key: Key('ev_tv_drawer_ep_${ep.card.id}'),
                        still: ep.still.layers.isNotEmpty ? ep.still : ep.card.art.landscape,
                        title: ep.card.title, episodeNumberLabel: epNo != null ? 'E${epNo.toString().padLeft(2, '0')}' : null,
                        subtitle: dur != null ? evTvFormatDuration(dur) : null, tag: isCur ? '正在播放' : null,
                        watched: ep.played == true && !isCur, progress: prog,
                        designWidth: _cardWDu, designHeight: _cardHDu, focusNode: _epNodes[i], onActivity: c.reportActivity,
                        onKeyEvent: (_, e) => evTvDrawerRailKey(context, _epNodes, i, e, onExit: c.closeDrawer,
                          onUp: _seasonNodes.length > 1 ? () {
                            final t = _seasonNodes[_data.value.seasonIdx.clamp(0, _seasonNodes.length - 1)];
                            if (evTvFocusUsable(t)) t.requestFocus();
                          } : null),
                        onFocusChange: (f) { if (f) { _focusedEp.value = ep; _scrollTo(i); } },
                        onSelect: () => unawaited(_playEpisode(ep)),
                      );
                    },
                  ),
                );

          return EvTvPlayerDrawerShell(
            surfaceKey: const Key('ev_tv_drawer_episodes'), leadingHeader: header,
            footer: ValueListenableBuilder<EpisodeCard?>(
              valueListenable: _focusedEp,
              builder: (_, ep, _) {
                if (ep == null) return const SizedBox.shrink();
                final num = ep.episodeNumber ?? ep.card.episodeNumber;
                final head = [
                  if (num != null) '第 $num 集',
                  if (ep.card.title.trim().isNotEmpty) ep.card.title.trim(),
                  if (ep.card.duration != null && evTvFormatDuration(ep.card.duration!).isNotEmpty) evTvFormatDuration(ep.card.duration!),
                ].join(' · ');
                final ov = ep.card.overview?.trim() ?? '';
                return Padding(
                  key: const Key('ev_tv_drawer_ep_overview'), padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(6)),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(head, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF))),
                    if (ov.isNotEmpty) ...[
                      SizedBox(height: scale.dp(4)),
                      Text(ov, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.68), height: 1.35)),
                    ],
                  ]),
                );
              },
            ),
            child: body,
          );
        },
      ),
    );
  }
}
