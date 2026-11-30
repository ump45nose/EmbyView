import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_learning_controller.dart';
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

/// Palette projection derived from [EvTheme] shared across all player chrome
/// surfaces (control islands, popovers, bottom drawer, lock pill, toast,
/// pause card, stats popover, learning lookup, and side panel).
class EvPanelPalette {
  const EvPanelPalette._(this.theme);
  factory EvPanelPalette.of(EvTheme theme) => EvPanelPalette._(theme);

  static const cinema = EvPanelPalette._(EvTheme.cinema);
  static const paper = EvPanelPalette._(EvTheme.paper);

  final EvTheme theme;
  bool get isPaper => theme.isPaper;

  // Typography & semantic ink on floating surfaces
  Color get ink => isPaper ? const Color(0xFF141413) : const Color(0xFFF5F5F7);
  Color get ink2 =>
      isPaper ? const Color(0xFF3D3D3A) : const Color.fromRGBO(245, 245, 247, 0.78);
  Color get ink3 =>
      isPaper ? const Color(0xFF66655F) : const Color.fromRGBO(245, 245, 247, 0.55);
  Color get subInk =>
      isPaper ? theme.ink3 : const Color.fromRGBO(255, 255, 255, 0.56);

  // Neutral fills & hairlines on floating surfaces
  Color get line =>
      isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.12);
  Color get fill =>
      isPaper ? const Color.fromRGBO(20, 20, 19, 0.05) : const Color.fromRGBO(255, 255, 255, 0.08);
  Color get fill2 =>
      isPaper ? const Color(0xFFF0EEE6) : const Color.fromRGBO(255, 255, 255, 0.14);

  // Accent tokens (terracotta on paper surfaces / video overlays; peach in cinema)
  Color get accent => isPaper ? const Color(0xFFB5532F) : const Color(0xFFF3B48F);
  Color get videoAccent => isPaper ? const Color(0xFFD97757) : const Color(0xFFF3B48F);

  // Translucent glass pills (islands, round buttons, lock pill, toast)
  Color get glassBg =>
      isPaper ? const Color.fromRGBO(250, 249, 245, 0.92) : const Color.fromRGBO(30, 30, 36, 0.56);
  Color get glassHoverBg =>
      isPaper ? const Color.fromRGBO(250, 249, 245, 0.98) : const Color.fromRGBO(38, 38, 46, 0.72);
  Color get glassActiveBg =>
      isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(46, 46, 56, 0.82);
  Color get glassBorder =>
      isPaper ? const Color.fromRGBO(20, 20, 19, 0.08) : const Color.fromRGBO(255, 255, 255, 0.08);
  Color get glassActiveBorder =>
      isPaper ? const Color.fromRGBO(20, 20, 19, 0.16) : const Color.fromRGBO(255, 255, 255, 0.24);
  Color get glassEdgeTop =>
      isPaper ? const Color(0x00000000) : const Color.fromRGBO(255, 255, 255, 0.14);

  // Solid paper / dark popovers & drawers
  Color get solidBg =>
      isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(26, 26, 31, 0.95);
  Color get solidBorder =>
      isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.10);
  Color get paperCardBg =>
      isPaper ? const Color(0xFFFAF9F5) : const Color.fromRGBO(26, 26, 31, 0.95);
  double get blurSigma => isPaper ? 18.0 : 32.0;

  // Player primary / active control fills
  Color get playBtnBg => isPaper ? const Color(0xFFB5532F) : const Color(0xFFF5F5F7);
  Color get playBtnHoverBg => isPaper ? const Color(0xFF9F4829) : const Color(0xFFFFFFFF);
  Color get playBtnFg => isPaper ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D);
  Color get selectedChipBg =>
      isPaper ? const Color(0xFF141413) : const Color.fromRGBO(255, 255, 255, 0.14);
  Color get selectedChipFg =>
      isPaper ? const Color(0xFFFAF9F5) : const Color(0xFFF5F5F7);
  Color get speedSelectedBg =>
      isPaper ? const Color(0xFF141413) : const Color(0xFFF5F5F7);
  Color get speedSelectedFg =>
      isPaper ? const Color(0xFFFAF9F5) : const Color(0xFF0B0B0D);
  Color get seasonActiveBg =>
      isPaper ? const Color(0xFFB5532F) : const Color(0xFFF5F5F7);
  Color get seasonActiveFg =>
      isPaper ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D);

  // Volume & scrub bar tokens
  Color get volTrackBg =>
      isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.25);
  Color get volTrackFill =>
      isPaper ? const Color(0xFF141413) : const Color(0xFFFFFFFF);
  Color get scrubPlayed =>
      isPaper ? const Color(0xFFD97757) : const Color(0xFFFFFFFF);
  Color get scrubKnobBg =>
      isPaper ? const Color(0xFFFAF9F5) : const Color(0xFFFFFFFF);
  Color get scrubKnobHalo =>
      isPaper ? const Color.fromRGBO(217, 119, 87, 0.35) : const Color.fromRGBO(255, 255, 255, 0.18);

  // Radii & drawer card tokens
  double get popoverRadiusRem => isPaper ? 0.75 : 1.0;
  double get drawerRadiusRem => isPaper ? 0.75 : 1.25;
  double get drawerCardRadiusRem => isPaper ? 0.375 : 0.625;
  Color get drawerActiveFrame =>
      isPaper ? const Color(0xFF141413) : const Color(0xFFFFFFFF);
  Color get drawerThumbBg =>
      isPaper ? const Color(0xFFF0EEE6) : const Color(0xFF18181D);
  Color get drawerThumbBorder =>
      isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.10);
  Color get drawerThumbHoverBorder =>
      isPaper ? const Color.fromRGBO(20, 20, 19, 0.35) : const Color.fromRGBO(255, 255, 255, 0.45);

  List<BoxShadow> softShadow(EvScale s) => [
    BoxShadow(
      offset: Offset(0, s.rem(isPaper ? 0.5 : 0.75)),
      blurRadius: s.rem(isPaper ? 2.0 : 2.5),
      color: Color.fromRGBO(0, 0, 0, isPaper ? 0.28 : 0.45),
    ),
  ];

  // Side panel tokens
  Color get cardBg =>
      isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.05);
  Color get cardBorder =>
      isPaper ? theme.line : const Color.fromRGBO(255, 255, 255, 0.08);
  Color get rowHover =>
      isPaper ? theme.fill2 : const Color.fromRGBO(255, 255, 255, 0.07);
  Color get rowSelected =>
      isPaper ? theme.fill2 : const Color.fromRGBO(255, 255, 255, 0.10);
  Color get badgeBg =>
      isPaper ? theme.fill2 : const Color.fromRGBO(255, 255, 255, 0.10);
  Color get badgeFg =>
      isPaper ? theme.ink2 : const Color.fromRGBO(255, 255, 255, 0.85);
  Color get checkColor =>
      isPaper ? const Color(0xFFB5532F) : const Color(0xFFFFFFFF);
  Color get segBg =>
      isPaper ? theme.fill2 : const Color.fromRGBO(255, 255, 255, 0.08);
  Color get segActiveBg =>
      isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.18);
  Color get segActiveFg => isPaper ? theme.ink : const Color(0xFFFFFFFF);
  Color get segInactiveFg =>
      isPaper ? theme.ink3 : const Color.fromRGBO(255, 255, 255, 0.72);
  Color get primaryBg => theme.priBg;
  Color get primaryFg => theme.priFg;
  Color get ghostBg =>
      isPaper ? theme.fill2 : const Color.fromRGBO(255, 255, 255, 0.10);
  Color get ghostFg => isPaper ? theme.ink : const Color(0xFFFFFFFF);
  Color get toggleOff =>
      isPaper ? const Color(0xFFD1CFC5) : const Color.fromRGBO(255, 255, 255, 0.20);
  Color get toggleOn =>
      isPaper ? const Color(0xFFB5532F) : const Color(0xFF34C759);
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
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    return Container(
      height: s.rem(1.0625),
      padding: EdgeInsets.symmetric(horizontal: s.rem(0.35)),
      decoration: BoxDecoration(
        color: pal.isPaper ? const Color(0xFFF0EEE6) : const Color(0x00000000),
        borderRadius: BorderRadius.circular(s.rem(0.25)),
        border: Border.all(
          color: pal.isPaper ? const Color(0xFFE2DFD4) : const Color.fromRGBO(245, 245, 247, 0.22),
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
                color: pal.isPaper ? const Color(0xFF3D3D3A) : const Color.fromRGBO(245, 245, 247, 0.84),
                height: 1.0,
              )
              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    );
  }
}

/// Track selection row (`.trk`) shared by subtitle, audio, and chapter tabs.
class EvPanelTrackRow extends StatelessWidget {
  const EvPanelTrackRow({
    super.key,
    required this.badge,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    required this.selected,
    required this.onTap,
    this.trailingAction,
  });

  final Widget badge;
  final String title;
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
                    borderRadius: BorderRadius.circular(pal.isPaper ? s.rem(0.625) : 999),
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
    this.learningController, this.onStartAiSubtitles, this.onOpenVocab,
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
  final EvLearningController? learningController;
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
    final dimFg = pal.isPaper ? pal.subInk : const Color.fromRGBO(255, 255, 255, 0.62);
    return Padding(
      padding: EdgeInsets.fromLTRB(s.rem(1.125), s.rem(1.125), s.rem(1.125), s.rem(0.75)),
      child: Row(children: [
        Expanded(
          child: Container(
            padding: EdgeInsets.all(s.rem(0.2)),
            decoration: BoxDecoration(
              color: pal.isPaper ? const Color(0xFFF0EEE6) : const Color.fromRGBO(255, 255, 255, 0.07),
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
                            color: pal.isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.16),
                            borderRadius: BorderRadius.circular(s.rem(0.625)),
                            border: focused ? Border.all(color: t.focusColor, width: 1.5) : null,
                            boxShadow: [
                              BoxShadow(
                                offset: const Offset(0, 1),
                                blurRadius: pal.isPaper ? 3 : 4,
                                color: pal.isPaper
                                    ? const Color.fromRGBO(20, 20, 19, 0.12)
                                    : const Color.fromRGBO(0, 0, 0, 0.25),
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
                              ? (pal.isPaper
                                    ? const Color.fromRGBO(20, 20, 19, 0.06)
                                    : const Color.fromRGBO(255, 255, 255, 0.08))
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
                  ? (pal.isPaper ? const Color(0xFFF0EEE6) : const Color.fromRGBO(255, 255, 255, 0.12))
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
              boxShadow: [BoxShadow(offset: Offset(0, s.rem(pal.isPaper ? 0.5 : 1.0)), blurRadius: s.rem(pal.isPaper ? 2.0 : 3.0), color: Color.fromRGBO(0, 0, 0, pal.isPaper ? 0.25 : 0.40))],
            ),
            child: TickerMode(
              enabled: widget.open,
              child: ClipRRect(
                borderRadius: radius,
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: pal.isPaper ? 30 : 40, sigmaY: pal.isPaper ? 30 : 40),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: pal.isPaper ? const Color.fromRGBO(250, 249, 245, 0.94) : const Color.fromRGBO(26, 26, 31, 0.78),
                      borderRadius: radius,
                      border: Border.all(color: pal.isPaper ? const Color.fromRGBO(20, 20, 19, 0.08) : const Color.fromRGBO(255, 255, 255, 0.07)),
                    ),
                    child: Stack(children: [
                      if (!pal.isPaper)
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
