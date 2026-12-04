import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_artwork.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_chapters_cast_drawers.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_player_drawer_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

class _PersonModalState {
  const _PersonModalState({
    this.loadingPerson = false,
    this.loadingWorks = true,
    this.person,
    this.detail,
    this.works = const [],
    this.error,
  });

  final bool loadingPerson;
  final bool loadingWorks;
  final PersonCredit? person;
  final PersonDetail? detail;
  final List<MediaCard> works;
  final String? error;
}

/// Centered actor bio & filmography modal (`p09-person-modal.png`) registered in [EvTvPlayerSlot.modal].
class EvTvPersonModal extends StatefulWidget {
  const EvTvPersonModal({
    super.key,
    required this.controller,
    required this.surface,
  });

  final EvTvPlayerController controller;
  final EvTvPlayerSurface surface;

  @override
  State<EvTvPersonModal> createState() => _EvTvPersonModalState();
}

class _EvTvPersonModalState extends State<EvTvPersonModal> {
  static const double _workWDu = 260;
  static const double _workHDu = 146;
  static const double _workGapDu = 18;
  static const int _maxWorks = 8;

  final _scope = FocusScopeNode(debugLabel: 'ev_tv_person_modal_scope');
  final _resumeFocus = FocusNode(debugLabel: 'ev_tv_person_modal_resume');
  final _retryFocus = FocusNode(debugLabel: 'ev_tv_person_modal_retry');
  final _worksScroll = ScrollController();
  final List<FocusNode> _workNodes = [];
  final ValueNotifier<_PersonModalState> _state = ValueNotifier(const _PersonModalState());

  int _token = 0;
  bool _pausedLocally = false;
  bool _switchingWork = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initLoad());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && evTvFocusUsable(_resumeFocus)) {
        _resumeFocus.requestFocus();
      }
    });
  }

  @override
  void didUpdateWidget(EvTvPersonModal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.surface.payload, widget.surface.payload) ||
        !identical(oldWidget.controller, widget.controller)) {
      unawaited(_initLoad());
    }
  }

  @override
  void dispose() {
    for (final n in _workNodes) {
      n.dispose();
    }
    _worksScroll.dispose();
    _resumeFocus.dispose();
    _retryFocus.dispose();
    _state.dispose();
    _scope.dispose();
    super.dispose();
  }

  Future<void> _initLoad() async {
    final tok = ++_token;
    final payload = widget.surface.payload;
    if (payload is PersonCredit) {
      _state.value = _PersonModalState(loadingPerson: false, loadingWorks: true, person: payload);
      await _loadPersonDetail(payload, tok);
      return;
    }

    // QA visual deep-link (`payload == null`): pause after frame if playing and resolve the first real person.
    final c = widget.controller;
    if (!widget.surface.pausedByOpen) {
      final phase = c.snapshot.value.phase;
      if (phase != PlaybackPhase.paused && phase != PlaybackPhase.ended) {
        _pausedLocally = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pausedLocally) {
            unawaited(c.session.pause());
          }
        });
      }
    }

    final dataSvc = c.services?.data;
    if (dataSvc == null) {
      _state.value = const _PersonModalState(loadingPerson: false, loadingWorks: false);
      return;
    }
    _state.value = const _PersonModalState(loadingPerson: true, loadingWorks: true);
    try {
      final snap = c.snapshot.value;
      final itemId = snap.item?.id ?? snap.target.itemId;
      var seriesId = snap.item?.seriesId ?? snap.target.seriesId;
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
      if (list.isEmpty) {
        _state.value = const _PersonModalState(loadingPerson: false, loadingWorks: false);
        return;
      }
      final first = list.first;
      _state.value = _PersonModalState(loadingPerson: false, loadingWorks: true, person: first);
      await _loadPersonDetail(first, tok);
    } catch (_) {
      if (!mounted || tok != _token) return;
      _state.value = const _PersonModalState(
        loadingPerson: false,
        loadingWorks: false,
        error: '加载演职人员信息失败',
      );
    }
  }

  Future<void> _loadPersonDetail(PersonCredit person, int tok) async {
    final dataSvc = widget.controller.services?.data;
    if (dataSvc == null) {
      evTvResizeFocusNodes(_workNodes, 0, 'ev_tv_person_work');
      _state.value = _PersonModalState(
        loadingPerson: false,
        loadingWorks: false,
        person: person,
      );
      return;
    }
    try {
      final snap = widget.controller.snapshot.value;
      final detail = await dataSvc.person(
        person.id,
        name: person.name,
        roleHint: evTvFormatPersonCreditRole(person),
        sourceItem: snap.item,
      );
      if (!mounted || tok != _token) return;
      final curItemId = snap.item?.id ?? snap.target.itemId;
      final curSeriesId = snap.item?.seriesId ?? snap.target.seriesId;
      final seen = <String>{};
      final filtered = <MediaCard>[];
      for (final w in detail.works) {
        final card = w.card;
        if (card.id.isEmpty || card.id == curItemId) continue;
        if (curSeriesId != null && curSeriesId.isNotEmpty && card.id == curSeriesId) continue;
        if (!seen.add(card.id)) continue;
        filtered.add(card);
        if (filtered.length >= _maxWorks) break;
      }
      evTvResizeFocusNodes(_workNodes, filtered.length, 'ev_tv_person_work');
      _state.value = _PersonModalState(
        loadingPerson: false,
        loadingWorks: false,
        person: person,
        detail: detail,
        works: filtered,
      );
    } catch (e) {
      if (!mounted || tok != _token) return;
      evTvResizeFocusNodes(_workNodes, 0, 'ev_tv_person_work');
      final reason = e is EmbyViewFailure && e.reason.trim().isNotEmpty
          ? '加载参演作品失败：${e.reason.trim()}'
          : '加载参演作品失败';
      _state.value = _PersonModalState(
        loadingPerson: false,
        loadingWorks: false,
        person: person,
        error: reason,
      );
    }
  }

  void _retry() {
    final cur = _state.value;
    if (cur.person != null) {
      final tok = ++_token;
      _state.value = _PersonModalState(
        loadingPerson: false,
        loadingWorks: true,
        person: cur.person,
        detail: cur.detail,
      );
      unawaited(_loadPersonDetail(cur.person!, tok));
    } else {
      unawaited(_initLoad());
    }
  }

  void _dismissAndResume() {
    final c = widget.controller;
    c.reportActivity();
    final resumeLocally = _pausedLocally && !widget.surface.pausedByOpen;
    _pausedLocally = false;
    c.back();
    if (resumeLocally) {
      unawaited(c.session.resume());
    }
  }

  Future<void> _playWork(MediaCard work) async {
    if (_switchingWork) return;
    _switchingWork = true;
    try {
      final c = widget.controller;
      c.reportActivity();
      _pausedLocally = false;
      final snap = c.snapshot.value;
      final curSeriesId = snap.item?.seriesId ?? snap.target.seriesId;

      PlayTarget? resolvedSeriesTarget;
      if (work.kind == MediaKind.series) {
        final dataSvc = c.services?.data;
        if (dataSvc != null) {
          try {
            final det = await dataSvc.detail(work.id);
            resolvedSeriesTarget = det.playTarget;
          } catch (_) {}
          if (!mounted) return;
        }
      }

      // Never call c.back() here (would mistakenly resume the old playback session).
      final session = evTvDrawerSessionOf(c);
      session.castPersonId = null;
      session.castScrollOffset = 0.0;
      c.close();

      if (work.kind == MediaKind.episode &&
          curSeriesId != null &&
          curSeriesId.isNotEmpty &&
          work.seriesId == curSeriesId &&
          c.session is PlaybackQueueControl) {
        final q = c.session as PlaybackQueueControl;
        try {
          final ok = await q.playEpisode(work.id);
          if (!ok) {
            c.showToast('未能切换到该集', icon: EvIcons.warn);
          }
        } catch (e) {
          c.showToast(e is EmbyViewFailure ? e.reason : '切集失败', icon: EvIcons.warn);
        }
        return;
      }

      final target = work.kind == MediaKind.series
          ? (resolvedSeriesTarget ?? PlayTarget(itemId: work.id, seriesId: work.id))
          : PlayTarget(
              itemId: work.id,
              seriesId: work.seriesId,
              seasonId: work.seasonId,
              episodeNumber: work.episodeNumber,
            );
      final replaced = c.onReplaceTarget?.call(target) ?? false;
      if (!replaced && mounted) {
        final openPlayer = c.services?.openPlayer;
        if (openPlayer != null) {
          await openPlayer(context, target, art: work.art);
        }
      }
    } finally {
      _switchingWork = false;
    }
  }

  void _scrollWorkTo(int i) {
    if (!mounted || !_worksScroll.hasClients) return;
    final target = math
        .max(0.0, (i - 1) * EvTvScale.of(context).dp(_workWDu + _workGapDu))
        .clamp(0.0, _worksScroll.position.maxScrollExtent);
    _worksScroll.animateTo(target, duration: EvDurations.normal, curve: EvCurves.out);
  }

  static String _formatBirthDate(DateTime? utc) {
    if (utc == null) return '';
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  KeyEventResult _handleResumeKey(KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.up) {
      if (_workNodes.isNotEmpty && evTvFocusUsable(_workNodes.first)) {
        _workNodes.first.requestFocus();
      } else if (_state.value.error != null && evTvFocusUsable(_retryFocus)) {
        _retryFocus.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left || a == EvTvAction.right || a == EvTvAction.down) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      _dismissAndResume();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleRetryKey(KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.down) {
      if (evTvFocusUsable(_resumeFocus)) _resumeFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left || a == EvTvAction.right || a == EvTvAction.up) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      _dismissAndResume();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleWorkKey(int i, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.left) {
      if (i > 0 && evTvFocusUsable(_workNodes[i - 1])) {
        _workNodes[i - 1].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right) {
      if (i + 1 < _workNodes.length && evTvFocusUsable(_workNodes[i + 1])) {
        _workNodes[i + 1].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      if (evTvFocusUsable(_resumeFocus)) _resumeFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      _dismissAndResume();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;
    final isPaper = tokens.isPaper;

    final panelBorder = isPaper
        ? const Color(0xFFDEDAD0)
        : const Color.fromRGBO(255, 255, 255, 0.14);
    final dividerColor = isPaper
        ? const Color(0xFFE5E2D7)
        : const Color.fromRGBO(255, 255, 255, 0.12);
    final placeholderBg = isPaper ? const Color(0xFFEBE8DE) : const Color(0xFF3A3A42);

    final maxCardW = math.min(
      scale.dp(980),
      scale.viewport.width - scale.safeHorizontal * 2,
    );

    return Positioned.fill(
      key: const Key('ev_tv_person_modal_backdrop'),
      child: ColoredBox(
        color: tokens.scrim,
        child: FocusScope(
          node: _scope,
          autofocus: true,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: math.min(scale.dp(820), maxCardW),
                maxWidth: maxCardW,
              ),
              child: DecoratedBox(
                key: const Key('ev_tv_person_modal'),
                decoration: BoxDecoration(
                  color: tokens.solid,
                  borderRadius: BorderRadius.circular(scale.dp(24)),
                  border: Border.all(color: panelBorder, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Color.fromRGBO(0, 0, 0, isPaper ? 0.18 : 0.56),
                      offset: Offset(0, scale.dp(14)),
                      blurRadius: scale.dp(28),
                    ),
                  ],
                ),
                child: Padding(
                  padding: EdgeInsets.all(scale.dp(36)),
                  child: ValueListenableBuilder<_PersonModalState>(
                    valueListenable: _state,
                    builder: (_, st, _) {
                      final person = st.person;
                      final detail = st.detail;
                      final name = detail?.name.trim().isNotEmpty == true
                          ? detail!.name.trim()
                          : (person?.name.trim().isNotEmpty == true
                                ? person!.name.trim()
                                : (st.loadingPerson ? '正在加载…' : '暂无演职人员信息'));
                      final portrait = detail?.portrait ?? person?.avatar;
                      final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';

                      final roleStr = person != null ? evTvFormatPersonCreditRole(person) : '';
                      final birthStr = _formatBirthDate(detail?.birthDateUtc);
                      final placeStr = detail?.birthPlace?.trim() ?? '';
                      final subParts = [
                        if (roleStr.isNotEmpty) roleStr,
                        if (birthStr.isNotEmpty) birthStr,
                        if (placeStr.isNotEmpty) placeStr,
                      ];
                      final subLine = subParts.join(' · ');

                      final bioRaw = detail?.overview?.trim() ?? '';
                      final bio = bioRaw.isNotEmpty ? bioRaw : 'Emby 暂无这位演职员的简介。';

                      final pausedAt = evFormatPlayerTime(c.snapshot.value.position);

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Top bio row
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: scale.dp(156),
                                height: scale.dp(208),
                                decoration: BoxDecoration(
                                  color: placeholderBg,
                                  borderRadius: BorderRadius.circular(scale.dp(14)),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: portrait != null
                                    ? EvTvArtwork.ref(
                                        source: portrait,
                                        width: scale.dp(156),
                                        height: scale.dp(208),
                                        designWidth: 156,
                                        borderRadius: BorderRadius.circular(scale.dp(14)),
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
                              SizedBox(width: scale.dp(28)),
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.bodyStyle(
                                        scale.type.title,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.ink,
                                        height: 1.15,
                                      ),
                                    ),
                                    if (subLine.isNotEmpty) ...[
                                      SizedBox(height: scale.dp(8)),
                                      Text(
                                        subLine,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.bodyStyle(
                                          scale.type.body,
                                          color: tokens.inkMuted,
                                          height: 1.25,
                                        ),
                                      ),
                                    ],
                                    SizedBox(height: scale.dp(14)),
                                    Text(
                                      bio,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.bodyStyle(
                                        scale.type.aux,
                                        color: tokens.inkMuted,
                                        height: 1.45,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          SizedBox(height: scale.dp(26)),

                          // Filmography header
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '片库中参演作品',
                                style: theme.bodyStyle(
                                  scale.type.body,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkMuted,
                                  height: 1.2,
                                ),
                              ),
                              SizedBox(width: scale.dp(16)),
                              Text(
                                '点击后切换播放',
                                style: theme.bodyStyle(
                                  scale.type.aux,
                                  color: tokens.inkMuted,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),

                          SizedBox(height: scale.dp(14)),

                          // Filmography body: loading / error+retry / empty / works rail
                          if (st.loadingWorks)
                            SizedBox(
                              key: const Key('ev_tv_person_modal_loading'),
                              height: scale.dp(180),
                              child: Center(
                                child: Text(
                                  '正在加载参演作品…',
                                  style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted),
                                ),
                              ),
                            )
                          else if (st.error != null)
                            SizedBox(
                              key: const Key('ev_tv_person_modal_error'),
                              height: scale.dp(140),
                              child: Row(
                                children: [
                                  EvIcon(
                                    EvIcons.warn,
                                    size: scale.dp(28),
                                    color: tokens.accent,
                                    forcePaper: isPaper,
                                  ),
                                  SizedBox(width: scale.dp(12)),
                                  Expanded(
                                    child: Text(
                                      st.error!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.bodyStyle(
                                        scale.type.body,
                                        color: tokens.inkMuted,
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: scale.dp(16)),
                                  EvTvFocusable(
                                    key: const Key('ev_tv_person_modal_retry_btn'),
                                    kind: EvTvFocusKind.button,
                                    enableScale: false,
                                    focusNode: _retryFocus,
                                    semanticLabel: '重试',
                                    onActivity: c.reportActivity,
                                    onKeyEvent: (_, e) => _handleRetryKey(e),
                                    onSelect: _retry,
                                    builder: (_, focused) => AnimatedContainer(
                                      duration: EvDurations.fast,
                                      curve: EvCurves.out,
                                      height: scale.dp(56),
                                      padding: EdgeInsets.symmetric(horizontal: scale.dp(24)),
                                      decoration: BoxDecoration(
                                        color: focused
                                            ? tokens.focusBg
                                            : (isPaper
                                                  ? const Color(0xFFEBE8DE)
                                                  : const Color.fromRGBO(255, 255, 255, 0.12)),
                                        borderRadius: BorderRadius.circular(999),
                                        boxShadow: focused ? tokens.focusRing(scale) : null,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          EvIcon(
                                            EvIcons.refresh,
                                            size: scale.dp(22),
                                            color: focused ? tokens.focusFg : tokens.ink,
                                            forcePaper: isPaper,
                                          ),
                                          SizedBox(width: scale.dp(8)),
                                          Text(
                                            '重试',
                                            maxLines: 1,
                                            softWrap: false,
                                            style: theme.bodyStyle(
                                              scale.type.body,
                                              fontWeight: FontWeight.w600,
                                              color: focused ? tokens.focusFg : tokens.ink,
                                              height: 1.05,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (st.works.isEmpty)
                            SizedBox(
                              key: const Key('ev_tv_person_modal_empty'),
                              height: scale.dp(120),
                              child: Center(
                                child: Text(
                                  '片库中暂无其他参演作品',
                                  style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted),
                                ),
                              ),
                            )
                          else
                            SizedBox(
                              height: scale.dp(252),
                              child: EvTvDrawerFadeRail(
                                controller: _worksScroll,
                                child: ListView.separated(
                                  key: const Key('ev_tv_person_modal_works_rail'),
                                  controller: _worksScroll,
                                  scrollDirection: Axis.horizontal,
                                  clipBehavior: Clip.none,
                                  padding: EdgeInsets.fromLTRB(
                                    scale.dp(24),
                                    scale.dp(18),
                                    scale.dp(24),
                                    scale.dp(14),
                                  ),
                                  itemCount: st.works.length,
                                  separatorBuilder: (_, _) =>
                                      SizedBox(width: scale.dp(_workGapDu)),
                                  itemBuilder: (_, i) {
                                    final work = st.works[i];
                                    final art = work.art.landscape.layers.isNotEmpty
                                        ? work.art.landscape
                                        : work.art.poster;
                                    final w = scale.dp(_workWDu);
                                    final h = scale.dp(_workHDu);
                                    final radius = BorderRadius.circular(scale.dp(12));

                                    return EvTvFocusable(
                                      key: Key('ev_tv_person_work_${work.id}'),
                                      kind: EvTvFocusKind.card,
                                      focusNode: _workNodes[i],
                                      semanticLabel: work.title,
                                      onActivity: c.reportActivity,
                                      onKeyEvent: (_, e) => _handleWorkKey(i, e),
                                      onFocusChange: (f) {
                                        if (f) _scrollWorkTo(i);
                                      },
                                      onSelect: () => unawaited(_playWork(work)),
                                      builder: (_, focused) => SizedBox(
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
                                                boxShadow:
                                                    focused ? tokens.focusRing(scale) : null,
                                              ),
                                              child: EvTvArtwork(
                                                plan: art,
                                                width: w,
                                                height: h,
                                                designWidth: _workWDu,
                                                borderRadius: radius,
                                                overrideFit: BoxFit.cover,
                                                showFallbackTitle: true,
                                              ),
                                            ),
                                            SizedBox(height: scale.dp(10)),
                                            Text(
                                              work.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.bodyStyle(
                                                scale.type.body,
                                                fontWeight:
                                                    focused ? FontWeight.w700 : FontWeight.w600,
                                                color: tokens.ink,
                                                height: 1.15,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),

                          SizedBox(height: scale.dp(20)),
                          Container(height: 1, color: dividerColor),
                          SizedBox(height: scale.dp(20)),

                          // Footer row: paused status + primary resume button
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '播放已自动暂停在 $pausedAt，关闭即无缝续播',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.bodyStyle(
                                    scale.type.aux,
                                    color: tokens.inkMuted,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                              SizedBox(width: scale.dp(24)),
                              EvTvFocusable(
                                key: const Key('ev_tv_person_modal_resume_btn'),
                                kind: EvTvFocusKind.button,
                                enableScale: false,
                                focusNode: _resumeFocus,
                                autofocus: true,
                                semanticLabel: '返回继续播放',
                                onActivity: c.reportActivity,
                                onKeyEvent: (_, e) => _handleResumeKey(e),
                                onSelect: _dismissAndResume,
                                builder: (_, focused) {
                                  final bg = focused
                                      ? tokens.focusBg
                                      : (isPaper
                                            ? tokens.activeBg
                                            : const Color(0xFFF5F5F7));
                                  final fg = focused
                                      ? tokens.focusFg
                                      : (isPaper
                                            ? tokens.activeFg
                                            : const Color(0xFF0B0B0D));
                                  return AnimatedContainer(
                                    duration: EvDurations.fast,
                                    curve: EvCurves.out,
                                    height: scale.dp(66),
                                    padding: EdgeInsets.symmetric(horizontal: scale.dp(28)),
                                    decoration: BoxDecoration(
                                      color: bg,
                                      borderRadius: BorderRadius.circular(999),
                                      boxShadow: focused ? tokens.focusRing(scale) : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        EvIcon(
                                          EvIcons.play,
                                          size: scale.dp(20),
                                          color: fg,
                                        ),
                                        SizedBox(width: scale.dp(10)),
                                        Text(
                                          '返回继续播放',
                                          maxLines: 1,
                                          softWrap: false,
                                          style: theme.bodyStyle(
                                            scale.type.body,
                                            fontWeight: FontWeight.w700,
                                            color: fg,
                                            height: 1.05,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
