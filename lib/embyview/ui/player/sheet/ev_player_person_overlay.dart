import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_flow_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/sheet/ev_player_bottom_sheet.dart';

const _kCinemaBox = Color.fromRGBO(24, 24, 29, 0.94);
const _kCinemaInk = Color(0xFFF5F5F7);
const _kCinemaInk2 = Color.fromRGBO(245, 245, 247, 0.78);
const _kCinemaInk3 = Color.fromRGBO(245, 245, 247, 0.54);
const _kCinemaLine = Color.fromRGBO(245, 245, 247, 0.10);
const _kCinemaFill = Color.fromRGBO(245, 245, 247, 0.07);
const _kCinemaFill2 = Color.fromRGBO(245, 245, 247, 0.13);

/// In-player centered floating person card opened from the bottom sheet's cast
/// rail or director link. Playback is paused by the host player while visible
/// and seamlessly resumed when closed.
class EvPlayerPersonOverlay extends StatefulWidget {
  const EvPlayerPersonOverlay({
    super.key,
    required this.credit,
    required this.pausedAt,
    required this.flowLogic,
    required this.onClose,
    this.onSelectWork,
  });

  final PersonCredit credit;
  final Duration pausedAt;
  final PlayerFlowLogic flowLogic;
  final VoidCallback onClose;
  final ValueChanged<MediaCard>? onSelectWork;

  @override
  State<EvPlayerPersonOverlay> createState() => _EvPlayerPersonOverlayState();
}

class _EvPlayerPersonOverlayState extends State<EvPlayerPersonOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entryCtrl;
  bool _portraitFailed = false;

  @override
  void initState() {
    super.initState();
    _entryCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    )..forward();
    if (widget.flowLogic.state.person?.id != widget.credit.id) {
      scheduleMicrotask(() {
        if (mounted) unawaited(widget.flowLogic.loadPerson(widget.credit));
      });
    }
  }

  @override
  void didUpdateWidget(EvPlayerPersonOverlay old) {
    super.didUpdateWidget(old);
    if (old.credit.id != widget.credit.id || !identical(old.flowLogic, widget.flowLogic)) {
      _portraitFailed = false;
      scheduleMicrotask(() {
        if (mounted) unawaited(widget.flowLogic.loadPerson(widget.credit));
      });
    }
  }

  @override
  void dispose() {
    _entryCtrl.dispose();
    super.dispose();
  }

  String _subtitleLine(PersonDetail? d) {
    final c = widget.credit;
    final charName = c.character?.trim() ?? '';
    final rolePart = charName.isNotEmpty ? '饰 $charName' : evLocalizePersonRole(c.role);
    final birth = d?.birthDateUtc;
    final birthStr = birth != null
        ? '${birth.year}-${birth.month.toString().padLeft(2, '0')}-${birth.day.toString().padLeft(2, '0')}'
        : '';
    final place = d?.birthPlace?.trim() ?? '';
    return [
      if (rolePart.isNotEmpty) rolePart,
      if (birthStr.isNotEmpty) birthStr,
      if (place.isNotEmpty) place,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);

    final boxBg = s.isBig ? const Color(0xF518181D) : _kCinemaBox;
    const ink = _kCinemaInk;
    const ink2 = _kCinemaInk2;
    const ink3 = _kCinemaInk3;
    const line = _kCinemaLine;
    const fill = _kCinemaFill;
    const fill2 = _kCinemaFill2;
    final radius = BorderRadius.circular(s.rem(1.25));
    final maxBoxW = math.min(
      s.rem(s.isBig ? 44.0 : 36.0),
      math.max(s.rem(20.0), s.size.width - s.rem(3.0)),
    );

    return Positioned.fill(
      child: AnimatedBuilder(
        animation: _entryCtrl,
        builder: (_, child) {
          final fade = EvCurves.soft.transform(_entryCtrl.value).clamp(0.0, 1.0);
          final spring = EvCurves.spring.transform(_entryCtrl.value);
          final scrim = EvModalScrim(
            key: const Key('ev_person_overlay_scrim'),
            color: s.isBig
                ? const Color.fromRGBO(0, 0, 0, 0.72)
                : const Color.fromRGBO(0, 0, 0, 0.56),
            onDismiss: widget.onClose,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: fade,
                child: s.isBig
                    ? scrim
                    : BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: scrim,
                      ),
              ),
              Center(
                child: Opacity(
                  opacity: fade,
                  child: Transform.translate(
                    offset: Offset(0, (1 - spring) * 18.0),
                    child: Transform.scale(scale: 0.94 + 0.06 * spring, child: child),
                  ),
                ),
              ),
            ],
          );
        },
        child: ListenableBuilder(
          listenable: widget.flowLogic,
          builder: (_, _) {
            final st = widget.flowLogic.state;
            final detail = st.personDetail;
            final loading = st.loadingPerson;
            final error = st.personError;
            final name = (detail?.name.trim().isNotEmpty == true) ? detail!.name.trim() : widget.credit.name;
            final initial = name.isNotEmpty ? name.substring(0, 1) : '?';
            final portrait = detail?.portrait ?? widget.credit.avatar;
            final hasPortrait = portrait != null && !_portraitFailed;
            final sub = _subtitleLine(detail);
            final bio = detail?.overview?.trim() ?? '';
            final works = detail?.works ?? const <PersonWork>[];

            return Container(
          key: const Key('ev_person_overlay'),
          width: maxBoxW,
          constraints: BoxConstraints(maxHeight: math.max(s.rem(20.0), s.size.height - s.rem(4.0))),
          decoration: BoxDecoration(
            color: boxBg,
            borderRadius: radius,
            border: Border.all(
              color: const Color.fromRGBO(255, 255, 255, 0.08),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                offset: Offset(0, s.rem(1.25)),
                blurRadius: s.rem(3.5),
                color: const Color.fromRGBO(0, 0, 0, 0.58),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                const Positioned(
                  left: 1,
                  right: 1,
                  top: 0,
                  height: 1,
                  child: IgnorePointer(
                    child: ColoredBox(color: Color.fromRGBO(255, 255, 255, 0.16)),
                  ),
                ),
                SingleChildScrollView(
                  padding: EdgeInsets.all(s.rem(1.25)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            key: const Key('ev_person_overlay_portrait'),
                            width: s.rem(6.0),
                            height: s.rem(8.0),
                            decoration: BoxDecoration(
                              color: fill2,
                              borderRadius: BorderRadius.circular(s.rem(0.75)),
                              border: Border.all(color: line),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: hasPortrait
                                ? Image(
                                    image: portrait.image,
                                    fit: BoxFit.cover,
                                    alignment: const Alignment(0, -0.6),
                                    gaplessPlayback: true,
                                    filterQuality: FilterQuality.medium,
                                    errorBuilder: (_, _, _) {
                                      WidgetsBinding.instance.addPostFrameCallback((_) {
                                        if (mounted && !_portraitFailed) {
                                          setState(() => _portraitFailed = true);
                                        }
                                      });
                                      return _monogram(t, s, initial);
                                    },
                                  )
                                : _monogram(t, s, initial),
                          ),
                          SizedBox(width: s.rem(1.0)),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            name,
                                            key: const Key('ev_person_overlay_name'),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.serifStyle(
                                              s.font(1.375),
                                              fontWeight: FontWeight.w600,
                                              color: ink,
                                              height: 1.15,
                                            ),
                                          ),
                                          if (sub.isNotEmpty) ...[
                                            SizedBox(height: s.rem(0.25)),
                                            Text(
                                              sub,
                                              key: const Key('ev_person_overlay_sub'),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: t.bodyStyle(
                                                s.isBig ? s.font(0.875) : s.rem(0.78),
                                                color: ink3,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    SizedBox(width: s.rem(0.5)),
                                    EvInteractive(
                                      key: const Key('ev_person_overlay_close'),
                                      label: '关闭并继续播放',
                                      tooltip: '关闭并继续播放',
                                      onTap: widget.onClose,
                                      builder: (_, hov, foc) => AnimatedContainer(
                                        duration: EvDurations.fast,
                                        width: s.rem(1.875),
                                        height: s.rem(1.875),
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: hov ? fill2 : evTransparent,
                                          border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
                                        ),
                                        child: AnimatedRotation(
                                          turns: hov ? 0.25 : 0.0,
                                          duration: const Duration(milliseconds: 350),
                                          curve: EvCurves.spring,
                                          child: EvIcon(EvIcons.x, size: s.rem(0.9375), color: hov ? ink : ink2),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: s.rem(0.5)),
                                if (loading && bio.isEmpty)
                                  Text(
                                    '正在加载人物资料…',
                                    style: t.bodyStyle(
                                      s.isBig ? s.font(0.9375) : s.rem(0.8125),
                                      color: ink3,
                                    ),
                                  )
                                else if (bio.isNotEmpty)
                                  Text(
                                    bio,
                                    key: const Key('ev_person_overlay_bio'),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.bodyStyle(
                                      s.isBig ? s.font(0.9375) : s.rem(0.8125),
                                      color: ink2,
                                      height: 1.58,
                                    ),
                                  )
                                else
                                  Text(
                                    'Emby 暂无这位演职员的简介。',
                                    style: t.bodyStyle(
                                      s.isBig ? s.font(0.9375) : s.rem(0.8125),
                                      color: ink3,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Container(
                        margin: EdgeInsets.only(top: s.rem(1.0)),
                        padding: EdgeInsets.only(top: s.rem(0.875)),
                        decoration: BoxDecoration(border: Border(top: BorderSide(color: line, width: 1))),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '片库中参演作品',
                                  style: t.bodyStyle(
                                    s.isBig ? s.font(0.875) : s.rem(0.75),
                                    fontWeight: FontWeight.w600,
                                    color: ink3,
                                  ),
                                ),
                                if (works.isNotEmpty)
                                  Text(
                                    '点击后切换播放',
                                    style: t.bodyStyle(
                                      s.isBig ? s.font(0.875) : s.rem(0.75),
                                      color: ink3,
                                    ),
                                  ),
                              ],
                            ),
                            SizedBox(height: s.rem(0.6)),
                            if (error != null && detail == null)
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      error,
                                      style: t.bodyStyle(
                                        s.isBig ? s.font(0.9375) : s.rem(0.8125),
                                        color: ink3,
                                      ),
                                    ),
                                  ),
                                  EvButton.ghost(
                                    key: const Key('ev_person_overlay_retry'),
                                    label: '重试',
                                    small: true,
                                    glass: !s.isBig,
                                    onPressed: () => unawaited(widget.flowLogic.loadPerson(widget.credit)),
                                  ),
                                ],
                              )
                            else if (loading && works.isEmpty)
                              Text(
                                '正在读取片库作品…',
                                style: t.bodyStyle(
                                  s.isBig ? s.font(0.9375) : s.rem(0.8125),
                                  color: ink3,
                                ),
                              )
                            else if (works.isEmpty)
                              Text(
                                '片库中暂无其他参演作品',
                                style: t.bodyStyle(
                                  s.isBig ? s.font(0.9375) : s.rem(0.8125),
                                  color: ink3,
                                ),
                              )
                            else
                              SizedBox(
                                height: s.rem(s.isBig ? 4.5 : 3.875),
                                child: ScrollConfiguration(
                                  behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: math.min(works.length, 8),
                                    separatorBuilder: (_, _) => SizedBox(width: s.rem(0.5625)),
                                    itemBuilder: (_, i) => _WorkMiniCard(
                                      key: Key('ev_person_overlay_work_${works[i].card.id}'),
                                      work: works[i],
                                      fill: fill,
                                      fill2: fill2,
                                      ink: ink,
                                      ink3: ink3,
                                      onTap: widget.onSelectWork != null
                                          ? () => widget.onSelectWork!(works[i].card)
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(height: s.rem(1.0)),
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: s.rem(0.375),
                              children: [
                                EvIcon(EvIcons.clock, size: s.rem(0.875), color: ink3),
                                Flexible(
                                  child: Text(
                                    '播放已自动暂停在 ${evFormatPlayerTime(widget.pausedAt)}，关闭即无缝续播',
                                    key: const Key('ev_person_overlay_pause_note'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t
                                        .bodyStyle(
                                          s.isBig ? s.font(0.875) : s.rem(0.75),
                                          color: ink3,
                                        )
                                        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: s.rem(0.75)),
                          EvInteractive(
                            key: const Key('ev_person_overlay_resume'),
                            label: '返回继续播放',
                            onTap: widget.onClose,
                            builder: (_, hov, foc) => AnimatedScale(
                              scale: hov ? 1.03 : 1.0,
                              duration: const Duration(milliseconds: 280),
                              curve: EvCurves.spring,
                              child: Container(
                                height: s.rem(s.isBig ? 2.5 : 2.0),
                                padding: EdgeInsets.symmetric(horizontal: s.rem(0.875)),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _kCinemaInk,
                                  borderRadius: BorderRadius.circular(999),
                                  border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
                                ),
                                child: Text(
                                  '返回继续播放',
                                  style: t.bodyStyle(
                                    s.isBig ? s.font(0.875) : s.rem(0.78),
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF0B0B0D),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
          },
        ),
      ),
    );
  }

  Widget _monogram(EvTheme t, EvScale s, String initial) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(-0.7, 0.9),
        radius: 1.3,
        colors: [Color.fromRGBO(160, 175, 210, 0.26), Color.fromRGBO(255, 255, 255, 0.06)],
      ),
    ),
    child: Center(
      child: Text(
        initial,
        style: t.serifStyle(
          s.rem(2.25),
          fontWeight: FontWeight.w500,
          color: _kCinemaInk3,
        ),
      ),
    ),
  );
}

class _WorkMiniCard extends StatelessWidget {
  const _WorkMiniCard({
    super.key,
    required this.work,
    required this.fill,
    required this.fill2,
    required this.ink,
    required this.ink3,
    this.onTap,
  });

  final PersonWork work;
  final Color fill, fill2, ink, ink3;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final card = work.card;
    final plan = card.art.poster.layers.isNotEmpty
        ? card.art.poster
        : (card.art.stage.layers.isNotEmpty
            ? card.art.stage
            : ArtworkPlan(fallbackTitle: card.title));

    return EvInteractive(
      label: card.year != null ? '${card.title} (${card.year})' : card.title,
      onTap: onTap,
      builder: (_, hov, foc) => AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: EvCurves.spring,
        transform: hov ? Matrix4.translationValues(0, -1.5, 0) : Matrix4.identity(),
        width: s.rem(s.isBig ? 12.5 : 9.75),
        padding: EdgeInsets.all(s.rem(0.375)),
        decoration: BoxDecoration(
          color: hov ? fill2 : fill,
          borderRadius: BorderRadius.circular(s.rem(0.5625)),
          border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
        ),
        child: Row(
          children: [
            EvArtwork(
              plan: plan,
              width: s.rem(2.0),
              height: s.rem(3.0),
              borderRadius: BorderRadius.circular(s.rem(0.3125)),
              overrideFit: BoxFit.cover,
              animateFade: false,
              showFallbackTitle: false,
            ),
            SizedBox(width: s.rem(0.45)),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyStyle(
                      s.isBig ? s.font(0.875) : s.rem(0.72),
                      fontWeight: FontWeight.w600,
                      color: ink,
                      height: 1.2,
                    ),
                  ),
                  if (card.year != null)
                    Text(
                      '${card.year}',
                      style: t
                          .bodyStyle(
                            s.isBig ? s.font(0.8125) : s.rem(0.65),
                            color: ink3,
                          )
                          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
