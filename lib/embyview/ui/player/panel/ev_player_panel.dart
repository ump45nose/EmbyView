import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_audio_video_tabs.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_learning_tab.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_subtitle_tab.dart';

/// Focus-aware clickable wrapper used across player panel controls.
Widget evPanelTap({
  Key? key,
  VoidCallback? onTap,
  String? label,
  String? tooltip,
  bool? selected,
  bool canRequestFocus = true,
  BorderRadius? focusRadius,
  required Widget child,
}) => EvInteractive(
  key: key,
  onTap: onTap,
  label: label,
  tooltip: tooltip,
  selected: selected,
  canRequestFocus: canRequestFocus,
  builder: (ctx, _, focused) => focused
      ? DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: focusRadius ?? BorderRadius.circular(6),
            border: Border.all(
              color: EvTheme.of(ctx).focusColor,
              width: 1.5,
            ),
          ),
          child: child,
        )
      : child,
);

/// Fixed cinema palette shared across all player chrome surfaces (control
/// islands, popovers, bottom drawer, lock pill, toast, pause card, stats
/// popover, learning lookup, and side panel).
class EvPanelPalette {
  const EvPanelPalette._();
  factory EvPanelPalette.of(EvTheme _) => cinema;

  static const cinema = EvPanelPalette._();

  // Typography & semantic ink on floating surfaces
  Color get ink => const Color(0xFFF5F5F7);
  Color get ink2 => const Color.fromRGBO(245, 245, 247, 0.78);
  Color get ink3 => const Color.fromRGBO(245, 245, 247, 0.55);
  Color get subInk => const Color.fromRGBO(255, 255, 255, 0.56);

  // Neutral fills & hairlines on floating surfaces
  Color get line => const Color.fromRGBO(255, 255, 255, 0.12);
  Color get fill => const Color.fromRGBO(255, 255, 255, 0.08);
  Color get fill2 => const Color.fromRGBO(255, 255, 255, 0.14);

  // Accent tokens
  Color get accent => const Color(0xFFF3B48F);
  Color get videoAccent => const Color(0xFFF3B48F);

  // Translucent glass pills (islands, round buttons, lock pill, toast)
  Color get glassBg => const Color.fromRGBO(30, 30, 36, 0.56);
  Color get glassHoverBg => const Color.fromRGBO(38, 38, 46, 0.72);
  Color get glassActiveBg => const Color.fromRGBO(46, 46, 56, 0.82);
  Color get glassBorder => const Color.fromRGBO(255, 255, 255, 0.08);
  Color get glassActiveBorder => const Color.fromRGBO(255, 255, 255, 0.24);
  Color get glassEdgeTop => const Color.fromRGBO(255, 255, 255, 0.14);

  // Solid dark popovers & drawers
  Color get solidBg => const Color.fromRGBO(26, 26, 31, 0.95);
  Color get solidBorder => const Color.fromRGBO(255, 255, 255, 0.10);
  double get blurSigma => 32.0;

  // Player primary / active control fills
  Color get playBtnBg => const Color(0xFFF5F5F7);
  Color get playBtnHoverBg => const Color(0xFFFFFFFF);
  Color get playBtnFg => const Color(0xFF0B0B0D);
  Color get selectedChipBg => const Color.fromRGBO(255, 255, 255, 0.14);
  Color get selectedChipFg => const Color(0xFFF5F5F7);
  Color get speedSelectedBg => const Color(0xFFF5F5F7);
  Color get speedSelectedFg => const Color(0xFF0B0B0D);
  Color get seasonActiveBg => const Color(0xFFF5F5F7);
  Color get seasonActiveFg => const Color(0xFF0B0B0D);

  // Volume & scrub bar tokens
  Color get volTrackBg => const Color.fromRGBO(255, 255, 255, 0.25);
  Color get volTrackFill => const Color(0xFFFFFFFF);
  Color get scrubPlayed => const Color(0xFFFFFFFF);
  Color get scrubKnobBg => const Color(0xFFFFFFFF);
  Color get scrubKnobHalo => const Color.fromRGBO(255, 255, 255, 0.18);

  // Radii & drawer card tokens
  double get popoverRadiusRem => 1.0;
  double get drawerRadiusRem => 1.25;
  double get drawerCardRadiusRem => 0.625;
  Color get drawerActiveFrame => const Color(0xFFFFFFFF);
  Color get drawerThumbBg => const Color(0xFF18181D);
  Color get drawerThumbBorder => const Color.fromRGBO(255, 255, 255, 0.10);
  Color get drawerThumbHoverBorder => const Color.fromRGBO(255, 255, 255, 0.45);

  List<BoxShadow> softShadow(EvScale s) => [
    BoxShadow(
      offset: Offset(0, s.rem(0.75)),
      blurRadius: s.rem(2.5),
      color: const Color.fromRGBO(0, 0, 0, 0.45),
    ),
  ];

  // Side panel tokens
  Color get cardBg => const Color.fromRGBO(255, 255, 255, 0.05);
  Color get cardBorder => const Color.fromRGBO(255, 255, 255, 0.08);
  Color get rowHover => const Color.fromRGBO(255, 255, 255, 0.07);
  Color get rowSelected => const Color.fromRGBO(255, 255, 255, 0.10);
  Color get badgeBg => const Color.fromRGBO(255, 255, 255, 0.10);
  Color get badgeFg => const Color.fromRGBO(255, 255, 255, 0.85);
  Color get checkColor => const Color(0xFFFFFFFF);
  Color get segBg => const Color.fromRGBO(255, 255, 255, 0.08);
  Color get segActiveBg => const Color.fromRGBO(255, 255, 255, 0.18);
  Color get segActiveFg => const Color(0xFFFFFFFF);
  Color get segInactiveFg => const Color.fromRGBO(255, 255, 255, 0.72);
  Color get primaryBg => EvTheme.cinema.priBg;
  Color get primaryFg => EvTheme.cinema.priFg;
  Color get ghostBg => const Color.fromRGBO(255, 255, 255, 0.10);
  Color get ghostFg => const Color(0xFFFFFFFF);
  Color get toggleOff => const Color.fromRGBO(255, 255, 255, 0.20);
  Color get toggleOn => const Color(0xFF34C759);
}

/// Section heading (`h5`) inside the player side panel.
class EvPanelHeading extends StatelessWidget {
  const EvPanelHeading(this.title, {super.key, this.trailing, this.topMargin = 1.375});
  final String title;
  final String? trailing;
  final double topMargin;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    return Padding(
      padding: EdgeInsets.fromLTRB(s.rem(0.25), s.rem(topMargin), s.rem(0.25), s.rem(0.625)),
      child: Row(children: [
        Text(title, style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w600, color: pal.subInk)),
        if (trailing?.isNotEmpty == true) ...[
          const Spacer(),
          Text(trailing!, style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w500, color: pal.subInk)),
        ],
      ]),
    );
  }
}

/// Compact EmbyView `.q` hairline metadata tag used for subtitle file types
/// (`ASS`, `SRT`, `ZIP`) and track role pills (`原声`, `评论`).
class EvPanelHairlineTag extends StatelessWidget {
  const EvPanelHairlineTag(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return Container(
      height: s.rem(1.0625),
      padding: EdgeInsets.symmetric(horizontal: s.rem(0.35)),
      decoration: BoxDecoration(
        color: const Color(0x00000000),
        borderRadius: BorderRadius.circular(s.rem(0.25)),
        border: Border.all(
          color: const Color.fromRGBO(245, 245, 247, 0.22),
        ),
      ),
      child: Center(
        widthFactor: 1.0,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: t
              .bodyStyle(
                s.font(0.6875),
                fontWeight: FontWeight.w600,
                color: const Color.fromRGBO(245, 245, 247, 0.84),
                height: 1.0,
              )
              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    );
  }
}

/// Track title row with optional ordinal badge (`1`, `2`, `3`) for duplicate
/// tracks sharing language/format/source and optional extra descriptor
/// (`SDH`, `简体`, `Commentary`, etc.).
class EvTrackTitleRow extends StatelessWidget {
  const EvTrackTitleRow({
    super.key,
    required this.title,
    this.ordinal,
    this.extra,
    required this.fontSize,
    this.fontWeight = FontWeight.w400,
  });

  final String title;
  final int? ordinal;
  final String? extra;
  final double fontSize;
  final FontWeight fontWeight;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final hasOrdinal = ordinal != null;
    final hasExtra = extra != null && extra!.isNotEmpty;
    if (!hasOrdinal && !hasExtra) {
      return Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t.bodyStyle(fontSize, fontWeight: fontWeight, color: pal.ink),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          flex: hasExtra ? 0 : 1,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodyStyle(fontSize, fontWeight: fontWeight, color: pal.ink),
          ),
        ),
        if (hasOrdinal) ...[
          SizedBox(width: s.rem(0.4)),
          Container(
            constraints: BoxConstraints(minWidth: s.rem(1.375)),
            height: s.rem(1.25),
            padding: EdgeInsets.symmetric(horizontal: s.rem(0.375)),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: pal.fill2,
              borderRadius: BorderRadius.circular(s.rem(0.375)),
            ),
            child: Text(
              '$ordinal',
              maxLines: 1,
              softWrap: false,
              style: t
                  .bodyStyle(s.font(0.8125), fontWeight: FontWeight.w700, color: pal.ink2, height: 1.0)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
        if (hasExtra) ...[
          SizedBox(width: s.rem(0.4)),
          Flexible(
            child: Text(
              extra!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodyStyle(fontSize, fontWeight: FontWeight.w500, color: pal.ink2),
            ),
          ),
        ],
      ],
    );
  }
}

/// Track selection row (`.trk`) shared by subtitle, audio, and chapter tabs.
class EvPanelTrackRow extends StatelessWidget {
  const EvPanelTrackRow({
    super.key,
    required this.badge,
    required this.title,
    this.titleWidget,
    this.subtitle,
    this.subtitleWidget,
    required this.selected,
    required this.onTap,
    this.trailingAction,
  });

  final Widget badge;
  final String title;
  final Widget? titleWidget;
  final String? subtitle;
  final Widget? subtitleWidget;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    return EvInteractive(
      selected: selected,
      label: title,
      onTap: onTap,
      builder: (_, hov, focused) {
        final bg = selected
            ? pal.rowSelected
            : (hov ? pal.rowHover : evTransparent);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.625)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(s.rem(0.75)),
            border: focused ? Border.all(color: t.focusColor, width: 1.5) : null,
          ),
          child: Row(children: [
            badge,
            SizedBox(width: s.rem(0.75)),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                titleWidget ??
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStyle(s.font(1.0), fontWeight: selected ? FontWeight.w600 : FontWeight.w400, color: pal.ink)),
                if (subtitleWidget != null)
                  Padding(
                    padding: EdgeInsets.only(top: s.rem(0.1875)),
                    child: subtitleWidget!,
                  )
                else if (subtitle?.isNotEmpty == true)
                  Padding(
                    padding: EdgeInsets.only(top: s.rem(0.125)),
                    child: Text(subtitle!, style: t.bodyStyle(s.font(0.8125), color: pal.subInk)),
                  ),
              ]),
            ),
            if (trailingAction != null) ...[SizedBox(width: s.rem(0.5)), trailingAction!],
            SizedBox(width: s.rem(0.5)),
            AnimatedOpacity(
              opacity: selected ? 1.0 : 0.0, duration: const Duration(milliseconds: 250),
              child: AnimatedScale(
                scale: selected ? 1.0 : 0.4, duration: const Duration(milliseconds: 450), curve: EvCurves.spring,
                child: EvIcon(EvIcons.check, size: s.rem(1.375), color: pal.checkColor),
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// Compact pill button styled specifically for the player side panel.
class EvPanelButton extends StatefulWidget {
  const EvPanelButton({super.key, required this.label, this.icon, this.primary = false, this.enabled = true, this.onPressed});
  final String label;
  final EvIconData? icon;
  final bool primary, enabled;
  final VoidCallback? onPressed;
  @override State<EvPanelButton> createState() => _EvPanelButtonState();
}

class _EvPanelButtonState extends State<EvPanelButton> {
  bool _hov = false, _foc = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final on = widget.enabled && widget.onPressed != null;
    final fg = widget.primary ? pal.primaryFg : pal.ghostFg;
    return Semantics(
      button: true, enabled: on, label: widget.label,
      child: Focus(
        canRequestFocus: on,
        onFocusChange: (v) => setState(() => _foc = v),
        onKeyEvent: (_, e) {
          if (!on || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onPressed!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hov = true),
          onExit: (_) => setState(() { _hov = false; _down = false; }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: on ? (_) => setState(() => _down = true) : null,
            onTapUp: on ? (_) => setState(() => _down = false) : null,
            onTapCancel: on ? () => setState(() => _down = false) : null,
            onTap: on ? widget.onPressed : null,
            child: Opacity(
              opacity: on ? 1.0 : 0.42,
              child: AnimatedScale(
                scale: !on ? 1.0 : (_down ? 0.96 : (_hov || _foc ? 1.01 : 1.0)),
                duration: const Duration(milliseconds: 250), curve: EvCurves.spring,
                child: Container(
                  height: s.rem(2.375), padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
                  decoration: BoxDecoration(
                    color: widget.primary ? pal.primaryBg : pal.ghostBg,
                    borderRadius: BorderRadius.circular(999),
                    border: _foc ? Border.all(color: t.focusColor, width: 1.5) : null,
                  ),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (widget.icon != null) ...[EvIcon(widget.icon!, size: s.rem(1.0625), color: fg), SizedBox(width: s.rem(0.45))],
                    Flexible(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w600, color: fg))),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Right-hand player side panel (`.panel` in `proto.css`) with animated spring
/// slide-in, 4 adaptive tabs (`字幕` / `音频` / `画面` / `学习` — active
/// tab expands icon+label, inactive tabs show icon + hover tooltip), keyboard
/// focus rings, and dual themes.
class EvPlayerPanel extends StatefulWidget {
  const EvPlayerPanel({
    super.key, required this.open, required this.activeTab, required this.snapshot,
    this.subtitleSnapshot, this.subtitlePanel, this.subtitles, this.initialLowerTab,
    this.learningController, this.shortcuts = const ShortcutBindings.defaults(),
    this.onStartAiSubtitles, this.onOpenVocab,
    required this.onSelectTab, required this.onClose, required this.onSelectSubtitle,
    this.onSelectSecondarySubtitle,
    required this.onSelectAudio, required this.onSeek, required this.onToggleAnime4k,
    required this.onStartCompare, this.onSetPlaybackSpeed, this.onSetZoomMode, this.onToast,
  });

  final bool open;
  final String activeTab;
  final PlaybackSnapshot snapshot;
  final SubtitleSnapshot? subtitleSnapshot;
  final SubtitlePanel? subtitlePanel;
  final EmbyViewSubtitles? subtitles;
  final String? initialLowerTab;
  final LearningLogic? learningController;
  final ShortcutBindings shortcuts;
  final VoidCallback? onStartAiSubtitles, onOpenVocab;
  final ValueChanged<String> onSelectTab, onSelectAudio;
  final ValueChanged<String?> onSelectSubtitle;
  final ValueChanged<String?>? onSelectSecondarySubtitle;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double>? onSetPlaybackSpeed;
  final ValueChanged<VideoZoomMode>? onSetZoomMode;
  final VoidCallback onClose, onToggleAnime4k, onStartCompare;
  final void Function(String message, {EvIconData? icon})? onToast;

  @override State<EvPlayerPanel> createState() => _EvPlayerPanelState();
}

class _EvPlayerPanelState extends State<EvPlayerPanel> {
  static const _tabs = [
    ('subs', '字幕', EvIcons.cc, Key('ev_panel_tab_subs')),
    ('audio', '音频', EvIcons.audio, Key('ev_panel_tab_audio')),
    ('video', '画面', EvIcons.image, Key('ev_panel_tab_video')),
    ('learn', '学习', EvIcons.book, Key('ev_panel_tab_learn')),
  ];

  String get _tab => widget.activeTab == 'pic' ? 'video' : widget.activeTab;

  Widget _header(EvTheme t, EvScale s, EvPanelPalette pal) {
    const dimFg = Color.fromRGBO(255, 255, 255, 0.62);
    return Padding(
      padding: EdgeInsets.fromLTRB(s.rem(1.125), s.rem(1.125), s.rem(1.125), s.rem(0.75)),
      child: Row(children: [
        Expanded(
          child: Container(
            padding: EdgeInsets.all(s.rem(0.2)),
            decoration: BoxDecoration(
              color: const Color.fromRGBO(255, 255, 255, 0.07),
              borderRadius: BorderRadius.circular(s.rem(0.8125)),
            ),
            child: Row(
              spacing: s.rem(0.15),
              children: [
                for (final (id, label, icon, key) in _tabs)
                  if (_tab == id)
                    Expanded(
                      child: EvInteractive(
                        key: key,
                        selected: true,
                        label: label,
                        onTap: () => widget.onSelectTab(id),
                        builder: (_, _, focused) => AnimatedContainer(
                          duration: EvDurations.fast,
                          curve: EvCurves.soft,
                          height: s.rem(2.125),
                          padding: EdgeInsets.symmetric(horizontal: s.rem(0.55)),
                          decoration: BoxDecoration(
                            color: const Color.fromRGBO(255, 255, 255, 0.16),
                            borderRadius: BorderRadius.circular(s.rem(0.625)),
                            border: focused ? Border.all(color: t.focusColor, width: 1.5) : null,
                            boxShadow: const [
                              BoxShadow(
                                offset: Offset(0, 1),
                                blurRadius: 4,
                                color: Color.fromRGBO(0, 0, 0, 0.25),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: s.rem(0.32),
                            children: [
                              EvIcon(icon, size: s.rem(0.9375), color: pal.ink),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.bodyStyle(
                                    s.font(0.8125),
                                    fontWeight: FontWeight.w600,
                                    color: pal.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    EvInteractive(
                      key: key,
                      selected: false,
                      label: label,
                      tooltip: label,
                      onTap: () => widget.onSelectTab(id),
                      builder: (_, hovered, focused) => AnimatedContainer(
                        duration: EvDurations.fast,
                        curve: EvCurves.soft,
                        width: s.rem(2.5),
                        height: s.rem(2.125),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: hovered
                              ? const Color.fromRGBO(255, 255, 255, 0.08)
                              : evTransparent,
                          borderRadius: BorderRadius.circular(s.rem(0.625)),
                          border: focused ? Border.all(color: t.focusColor, width: 1.5) : null,
                        ),
                        child: EvIcon(
                          icon,
                          size: s.rem(0.9375),
                          color: (hovered || focused) ? pal.ink : dimFg,
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
        SizedBox(width: s.rem(0.45)),
        EvInteractive(
          key: const Key('ev_panel_close'),
          label: '关闭',
          tooltip: '关闭',
          onTap: widget.onClose,
          builder: (_, hov, foc) => AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: s.rem(2.25),
            height: s.rem(2.25),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: hov
                  ? const Color.fromRGBO(255, 255, 255, 0.12)
                  : evTransparent,
              border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
            ),
            child: Center(
              child: AnimatedRotation(
                turns: hov ? 0.25 : 0.0,
                duration: const Duration(milliseconds: 300),
                curve: EvCurves.spring,
                child: EvIcon(EvIcons.x, size: s.rem(0.9375), color: pal.ink),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final panelW = s.rem(28.0), radius = BorderRadius.circular(s.rem(1.75));
    final body = switch (_tab) {
      'audio' => EvAudioTab(snapshot: widget.snapshot, onSelectAudio: widget.onSelectAudio),
      'video' => EvVideoTab(
          snapshot: widget.snapshot,
          onToggleAnime4k: widget.onToggleAnime4k,
          onStartCompare: widget.onStartCompare,
          onSetPlaybackSpeed: widget.onSetPlaybackSpeed,
          onSetZoomMode: widget.onSetZoomMode,
        ),
      'learn' when widget.learningController != null => EvLearningTab(
          controller: widget.learningController!,
          shortcuts: widget.shortcuts,
          onSeek: widget.onSeek,
          onOpenSubtitlesTab: () => widget.onSelectTab('subs'),
          onStartAiSubtitles: widget.onStartAiSubtitles,
          onOpenVocab: widget.onOpenVocab,
        ),
      _ => EvSubtitleTab(
          snapshot: widget.snapshot, subtitleSnapshot: widget.subtitleSnapshot, subtitlePanel: widget.subtitlePanel,
          subtitles: widget.subtitles, initialLowerTab: widget.initialLowerTab,
          onSelectSubtitle: widget.onSelectSubtitle, onSelectSecondarySubtitle: widget.onSelectSecondarySubtitle, onSeek: widget.onSeek, onToast: widget.onToast,
        ),
    };
    final isFixedLayoutTab = _tab == 'learn' && widget.learningController != null;

    return Positioned(
      top: s.rem(1.0), right: s.rem(1.0), bottom: s.rem(1.0), width: panelW,
      child: ExcludeFocus(
        excluding: !widget.open,
        child: IgnorePointer(
          ignoring: !widget.open,
          child: AnimatedContainer(
            key: const Key('ev_player_panel'), duration: const Duration(milliseconds: 700), curve: EvCurves.spring, transformAlignment: Alignment.center,
            transform: widget.open ? Matrix4.identity() : (Matrix4.translationValues(panelW + s.rem(2.0), 0, 0)..multiply(Matrix4.diagonal3Values(0.98, 0.98, 1.0))),
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [BoxShadow(offset: Offset(0, s.rem(1.0)), blurRadius: s.rem(3.0), color: const Color.fromRGBO(0, 0, 0, 0.40))],
            ),
            child: TickerMode(
              enabled: widget.open,
              child: ClipRRect(
                borderRadius: radius,
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color.fromRGBO(26, 26, 31, 0.78),
                      borderRadius: radius,
                      border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.07)),
                    ),
                    child: Stack(children: [
                      const Positioned(left: 1, right: 1, top: 0, height: 1, child: IgnorePointer(child: ColoredBox(color: Color.fromRGBO(255, 255, 255, 0.14)))),
                      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _header(t, s, pal),
                        Expanded(
                          child: isFixedLayoutTab
                              ? Padding(
                                  padding: EdgeInsets.fromLTRB(s.rem(1.125), s.rem(0.25), s.rem(1.125), s.rem(1.0)),
                                  child: body,
                                )
                              : ScrollConfiguration(
                                  behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                                  child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(s.rem(1.125), s.rem(0.25), s.rem(1.125), s.rem(1.5)), child: body),
                                ),
                        ),
                      ]),
                    ]),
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
