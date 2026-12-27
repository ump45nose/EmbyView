import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_avatar_menu.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage_controller.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Whether a remote or keyboard user has no place on the page yet: focus is on
/// a bare scope, or still on the top bar that outlives page changes.
bool evFocusAwaitsPage(BuildContext context) {
  if (EvFocusModality.maybeControllerOf(context, listen: false)?.value != true) {
    return false;
  }
  final primary = FocusManager.instance.primaryFocus;
  return primary == null ||
      primary is FocusScopeNode ||
      primary.context?.findAncestorWidgetOfExactType<EvTopBar>() != null;
}

/// Top chrome bar hosting the scroll-triggered frosted backdrop, optional back
/// button / title plate, page-scoped right actions (e.g. detail theme capsule),
/// and the three top-right entry buttons: Search, Downloads, Avatar.
///
/// Top-bar zone tabs were removed in A2 (replaced by [EvSideRail]).
class EvTopBar extends StatelessWidget {
  const EvTopBar({
    super.key,
    this.scrolled = false,
    this.topFade = 0.0,
    this.onImageBackdrop,
    this.showBack = false,
    this.titlePlate,
    this.rightActions = const [],
    this.hideAvatar = false,
    this.activeTopRight,
    this.showDownloads = true,
    this.downloading = false,
    this.downloadProgress = 0.0,
    this.currentProfile,
    this.avatarMenuOpen = false,
    this.enableWindowDrag = true,
    this.windowDragBuilder,
    this.onBack,
    this.onSearchTap,
    this.onDownloadsTap,
    this.onAvatarTap,
    this.onDownToPrimary,
    this.searchFocusNode,
  });

  final bool scrolled, showBack, hideAvatar, showDownloads, downloading, avatarMenuOpen, enableWindowDrag;
  final bool? onImageBackdrop;
  final double topFade;
  final double downloadProgress;
  final EvChromeTitlePlate? titlePlate;
  final List<Widget> rightActions;

  /// Active top-right button id (`'search'` or `'downloads'`), if currently on that page.
  final String? activeTopRight;
  final AccountProfile? currentProfile;
  final WidgetBuilder? windowDragBuilder;
  final VoidCallback? onBack, onSearchTap, onDownloadsTap, onAvatarTap;

  /// Invoked when pressing ↓ from one of the top-right 3 buttons to jump
  /// directly to the page's primary play button (e.g. hero ▶). Returns `true`
  /// if focus was moved.
  final bool Function()? onDownToPrimary;
  final FocusNode? searchFocusNode;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final barOpacity = topFade > 0.005 ? topFade.clamp(0.0, 1.0) : (scrolled ? 1.0 : 0.0);
    final hasBackdrop = onImageBackdrop ?? (EvScope.maybeOf(context)?.stage.mode != EvStageMode.ambient);
    final onImage = hasBackdrop && topFade < 0.75;
    final onImageChrome = onImage && !theme.isPaper;
    final btnSize = scale.rem(scale.isBig ? 2.25 : 2.5);
    final iconSize = scale.rem(scale.isBig ? 1.0 : 1.125);
    final gap = scale.rem(0.625);

    return SizedBox(
      height: scale.rem(4.75),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: -scale.rem(0.75),
            child: IgnorePointer(
              child: AnimatedOpacity(
                key: const Key('ev_topbar_frosted_bar'),
                opacity: barOpacity,
                duration: const Duration(milliseconds: 300),
                curve: EvCurves.soft,
                child: barOpacity > 0.0
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.55, 1.0],
                            colors: [
                              theme.bg.withValues(alpha: theme.isPaper ? 0.92 : 0.88),
                              theme.bg.withValues(alpha: theme.isPaper ? 0.62 : 0.54),
                              theme.bg.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
          if (enableWindowDrag && windowDragBuilder != null)
            Positioned.fill(child: windowDragBuilder!(context)),
          if (showBack && !scale.isBig)
            Positioned(
              // Every page with a back button uses the quiet gutter, so the
              // button shares its left edge with the content below.
              left: scale.quietGutter,
              top: scale.rem(0.875),
              child: EvOnImage(enabled: onImageChrome, child: _EvBackButton(onTap: onBack)),
            )
          else if (titlePlate != null)
            Positioned(
              left: scale.rem(5.75),
              top: scale.rem(0.875),
              child: IgnorePointer(
                child: EvOnImage(enabled: onImage, child: _EvTitlePlate(plate: titlePlate!)),
              ),
            ),
          if (!hideAvatar || rightActions.isNotEmpty)
            Positioned(
              right: scale.rem(1.5),
              top: scale.rem(0.875),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (rightActions.isNotEmpty)
                    EvOnImage(
                      enabled: onImageChrome,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < rightActions.length; i++) ...[
                            if (i > 0) SizedBox(width: scale.rem(0.5)),
                            rightActions[i],
                          ],
                        ],
                      ),
                    ),
                  if (rightActions.isNotEmpty && !hideAvatar) SizedBox(width: scale.rem(0.75)),
                  if (!hideAvatar)
                    Focus(
                      skipTraversal: true,
                      canRequestFocus: false,
                      onKeyEvent: (_, e) {
                        if (onDownToPrimary == null) return KeyEventResult.ignored;
                        if (e is KeyDownEvent &&
                            EvKeyMapper.directionFor(e.logicalKey) == TraversalDirection.down) {
                          return onDownToPrimary!()
                              ? KeyEventResult.handled
                              : KeyEventResult.ignored;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: Row(
                        key: const Key('ev_topbar_right_entries'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          EvOnImage(
                            enabled: onImageChrome,
                            child: _EvTopRightCircleButton(
                              key: const Key('ev_topbar_search'),
                              focusNode: searchFocusNode,
                              icon: EvIcons.navSearch,
                              label: '搜索',
                              size: btnSize,
                              iconSize: iconSize,
                              active: activeTopRight == 'search',
                              onTap: onSearchTap,
                            ),
                          ),
                          if (showDownloads) ...[
                            SizedBox(width: gap),
                            EvOnImage(
                              enabled: onImageChrome,
                              child: _EvTopRightCircleButton(
                                key: const Key('ev_topbar_downloads'),
                                icon: EvIcons.download,
                                label: downloading
                                    ? '下载中 ${(downloadProgress.clamp(0.0, 1.0) * 100).round()}%'
                                    : '下载',
                                size: btnSize,
                                iconSize: downloading ? iconSize * 0.88 : iconSize,
                                active: activeTopRight == 'downloads',
                                downloading: downloading,
                                downloadProgress: downloadProgress,
                                onTap: onDownloadsTap,
                              ),
                            ),
                          ],
                          SizedBox(width: gap),
                          EvAvatarButton(
                            key: const Key('ev_topbar_avatar'),
                            profile: currentProfile,
                            size: btnSize,
                            menuOpen: avatarMenuOpen,
                            onTap: onAvatarTap,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Circular top-right entry button (`.trb.glass` from `proto.css` L2498-2509, L3407).
class _EvTopRightCircleButton extends StatefulWidget {
  const _EvTopRightCircleButton({
    super.key,
    required this.icon,
    required this.label,
    required this.size,
    required this.iconSize,
    this.active = false,
    this.downloading = false,
    this.downloadProgress = 0.0,
    this.onTap,
    this.focusNode,
  });

  final EvIconData icon;
  final String label;
  final double size;
  final double iconSize;
  final bool active;
  final bool downloading;
  final double downloadProgress;
  final VoidCallback? onTap;
  final FocusNode? focusNode;

  @override
  State<_EvTopRightCircleButton> createState() => _EvTopRightCircleButtonState();
}

class _EvTopRightCircleButtonState extends State<_EvTopRightCircleButton> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final showFocus = _focused && EvFocusModality.isKeyboardMode(context);
    final fg = showFocus
        ? theme.indFg
        : widget.active
            ? theme.priFg
            : theme.ink;
    final bgOverride = showFocus
        ? theme.indBg
        : widget.active
            ? theme.priBg
            : (_hovered ? theme.fill3 : null);

    final inner = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.downloading)
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(2.0),
                child: CustomPaint(
                  key: const Key('ev_topbar_downloads_ring'),
                  painter: _TopBarDownloadRingPainter(
                    progress: widget.downloadProgress.clamp(0.0, 1.0),
                    trackColor: showFocus
                        ? theme.indFg.withValues(alpha: 0.25)
                        : theme.fill3,
                    arcColor: showFocus
                        ? theme.indFg
                        : (theme.isPaper
                            ? const Color(0xFF4B8A3A)
                            : const Color(0xFF30D158)),
                  ),
                ),
              ),
            ),
          EvIcon(
            widget.icon,
            size: widget.iconSize,
            color: fg,
            active: widget.active || (theme.isPaper && widget.icon == EvIcons.navSearch),
          ),
        ],
      ),
    );

    final surface = bgOverride != null
        ? AnimatedContainer(
            duration: disableAnimations ? Duration.zero : EvDurations.fast,
            curve: EvCurves.soft,
            decoration: BoxDecoration(
              color: bgOverride,
              shape: BoxShape.circle,
            ),
            child: inner,
          )
        : EvGlass(
            borderRadius: BorderRadius.circular(999),
            child: inner,
          );

    return Semantics(
      button: true,
      selected: widget.active,
      focused: _focused,
      label: widget.label,
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (widget.onTap == null || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            child: AnimatedScale(
              scale: _pressed ? 0.94 : (_hovered || showFocus ? 1.06 : 1.0),
              duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 250),
              curve: EvCurves.out,
              child: surface,
            ),
          ),
        ),
      ),
    );
  }
}

class _EvBackButton extends StatefulWidget {
  const _EvBackButton({this.onTap});
  final VoidCallback? onTap;
  @override
  State<_EvBackButton> createState() => _EvBackButtonState();
}

class _EvBackButtonState extends State<_EvBackButton> {
  bool _hovered = false, _focused = false, _pressed = false;
  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context), sz = scale.rem(2.5);
    final showFocus = _focused && EvFocusModality.isKeyboardMode(context);
    return Semantics(
      key: const Key('ev_topbar_back'),
      button: true,
      label: '返回',
      child: Focus(
        skipTraversal: true,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (widget.onTap == null || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            child: AnimatedScale(
              scale: _pressed ? 0.92 : (_hovered || showFocus ? 1.08 : 1.0),
              duration: const Duration(milliseconds: 300),
              curve: EvCurves.spring,
              child: showFocus
                  ? Container(
                      width: sz,
                      height: sz,
                      decoration: BoxDecoration(color: theme.indBg, shape: BoxShape.circle),
                      child: Center(
                        child: EvIcon(EvIcons.left, size: scale.rem(1.125), color: theme.indFg),
                      ),
                    )
                  : EvGlass(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        width: sz,
                        height: sz,
                        child: Center(
                          child: EvIcon(EvIcons.left, size: scale.rem(1.125), color: theme.ink),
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

class _EvTitlePlate extends StatelessWidget {
  const _EvTitlePlate({required this.plate});
  final EvChromeTitlePlate plate;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context), accent = theme.zoneColor(plate.colorSlot);
    final sub = theme
        .bodyStyle(scale.font(0.8125), fontWeight: FontWeight.w500, color: theme.ink3)
        .copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]);
    final paperOnImg = theme.isPaper && theme.onImage;
    return Row(
      key: const Key('ev_topbar_title_plate'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: scale.rem(2.75),
          height: scale.rem(2.75),
          padding: EdgeInsets.all(scale.rem(0.625)),
          decoration: BoxDecoration(
            color: paperOnImg
                ? const Color.fromRGBO(20, 20, 19, 0.48)
                : (theme.isPaper ? const Color(0xFFFAF9F5) : accent.withValues(alpha: 0.16)),
            borderRadius: BorderRadius.circular(scale.rem(0.8125)),
            border: Border.all(
              color: paperOnImg
                  ? const Color.fromRGBO(255, 255, 255, 0.24)
                  : (theme.isPaper ? const Color(0xFF141413) : accent.withValues(alpha: 0.32)),
              width: theme.isPaper && !paperOnImg ? 1.25 : 1.0,
            ),
            boxShadow: theme.isPaper
                ? [BoxShadow(offset: Offset(scale.rem(0.1875), scale.rem(0.1875)), color: accent)]
                : null,
          ),
          child: EvIcon(
            EvIcons.byKey(plate.iconKey),
            size: scale.rem(1.5),
            color: paperOnImg
                ? const Color(0xFFFAF9F5)
                : (theme.isPaper ? const Color(0xFF141413) : accent),
          ),
        ),
        SizedBox(width: scale.rem(0.75)),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(plate.title, style: theme.displayStyle(scale.font(1.375), color: theme.ink, height: 1.1)),
            SizedBox(height: scale.rem(0.25)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${evFormatCount(plate.total)} ${plate.unit}', style: sub),
                if (plate.addedThisMonth > 0) ...[
                  Container(
                    width: 1,
                    height: scale.rem(0.6875),
                    margin: EdgeInsets.symmetric(horizontal: scale.rem(0.5)),
                    color: theme.fill3,
                  ),
                  Text('本月新增 ${plate.addedThisMonth}', style: sub),
                ],
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _TopBarDownloadRingPainter extends CustomPainter {
  const _TopBarDownloadRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  final double progress;
  final Color trackColor;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final strokeW = math.max(1.75, size.shortestSide * 0.055);
    final radius = (size.shortestSide - strokeW) / 2;
    if (radius <= 0) return;

    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW;
    canvas.drawCircle(center, radius, track);

    final sweep = math.pi * 2 * (progress <= 0 ? 0.08 : progress.clamp(0.0, 1.0));
    final arc = Paint()
      ..color = arcColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_TopBarDownloadRingPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.arcColor != arcColor;
}
