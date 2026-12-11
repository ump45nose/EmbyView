import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

/// Bottom-right frosted-glass 「跳过片头」 pill shown during an episode's intro
/// range on Mac. Reuses [EvPanelPalette] glass pill tokens across Cinema and
/// Paper themes, shifts cleanly above the OSD control bar or away from the
/// side panel, and unmounts once its exit animation finishes.
class EvSkipIntroOverlay extends StatefulWidget {
  const EvSkipIntroOverlay({
    super.key,
    required this.visible,
    required this.onSkip,
    this.controlsVisible = false,
    this.panelOpen = false,
  });

  final bool visible;
  final bool controlsVisible;
  final bool panelOpen;
  final VoidCallback onSkip;

  @override
  State<EvSkipIntroOverlay> createState() => _EvSkipIntroOverlayState();
}

class _EvSkipIntroOverlayState extends State<EvSkipIntroOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: EvDurations.normal,
    reverseDuration: EvDurations.fast,
    value: widget.visible ? 1.0 : 0.0,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _anim,
    curve: EvCurves.out,
    reverseCurve: EvCurves.soft,
  );

  bool _animating = false;
  bool _hovered = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener(_onStatus);
  }

  @override
  void didUpdateWidget(EvSkipIntroOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      if (!widget.visible) {
        _hovered = false;
        _pressed = false;
      }
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _animating = false;
        _anim.value = widget.visible ? 1.0 : 0.0;
      } else {
        _animating = true;
        widget.visible ? _anim.forward() : _anim.reverse();
      }
    }
  }

  void _onStatus(AnimationStatus status) {
    if ((status == AnimationStatus.completed ||
            status == AnimationStatus.dismissed) &&
        _animating &&
        mounted) {
      setState(() => _animating = false);
    }
  }

  @override
  void dispose() {
    _anim.removeStatusListener(_onStatus);
    _curve.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && !_animating) return const SizedBox.shrink();

    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final pal = EvPanelPalette.of(theme);
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final pillRadius = BorderRadius.circular(999);

    final pillInner = AnimatedContainer(
      duration: disableAnimations ? Duration.zero : EvDurations.fast,
      height: scale.rem(3.0),
      padding: EdgeInsets.symmetric(horizontal: scale.rem(1.125)),
      decoration: BoxDecoration(
        color: scale.isBig
            ? (_hovered ? const Color(0xF52A2A32) : const Color(0xF21A1A1F))
            : (_hovered ? pal.glassHoverBg : pal.glassBg),
        borderRadius: pillRadius,
        border: Border.all(
          color: _hovered ? pal.glassActiveBorder : pal.glassBorder,
          width: 1,
        ),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        alignment: Alignment.center,
        children: [
          if (pal.glassEdgeTop.a > 0)
            Positioned(
              left: 14,
              right: 14,
              top: 0,
              height: 1,
              child: IgnorePointer(
                      child: ColoredBox(color: pal.glassEdgeTop),
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvIcon(
                      EvIcons.next,
                      size: scale.rem(1.125),
                      color: pal.ink,
                      forcePaper: false,
                    ),
                    SizedBox(width: scale.rem(0.5)),
                    Text(
                      '跳过片头',
                      maxLines: 1,
                      softWrap: false,
                      style: theme.bodyStyle(
                        scale.font(0.9375),
                        fontWeight: FontWeight.w600,
                        color: pal.ink,
                      ),
                    ),
                    SizedBox(width: scale.rem(0.625)),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: scale.rem(0.45),
                        vertical: scale.rem(0.15),
                      ),
                      decoration: BoxDecoration(
                        color: pal.fill,
                        borderRadius: BorderRadius.circular(scale.rem(0.375)),
                        border: Border.all(
                          color: pal.ink.withValues(alpha: 0.28),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        '⏎',
                        style: theme.bodyStyle(
                          scale.font(0.75),
                          fontWeight: FontWeight.w600,
                          color: pal.ink2,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
    final pill = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: pillRadius,
        boxShadow: pal.softShadow(scale),
      ),
      child: scale.isBig
          ? pillInner
          : ClipRRect(
              borderRadius: pillRadius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: pal.blurSigma,
                  sigmaY: pal.blurSigma,
                ),
                child: pillInner,
              ),
            ),
    );

    Widget interactive = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        key: const Key('ev_player_skip_intro'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onSkip,
        child: AnimatedScale(
          scale: _pressed ? 0.94 : (_hovered ? 1.03 : 1.0),
          duration: disableAnimations ? Duration.zero : EvDurations.normal,
          curve: _pressed ? EvCurves.soft : EvCurves.spring,
          child: pill,
        ),
      ),
    );

    if (Overlay.maybeOf(context) != null) {
      interactive = Tooltip(
        message: '跳过片头 · Return',
        waitDuration: const Duration(milliseconds: 350),
        preferBelow: false,
        verticalOffset: scale.rem(2.0),
        padding: EdgeInsets.symmetric(
          horizontal: scale.rem(0.65),
          vertical: scale.rem(0.4),
        ),
        decoration: BoxDecoration(
          color: const Color.fromRGBO(20, 20, 24, 0.94),
          borderRadius: BorderRadius.circular(scale.rem(0.5)),
        ),
        textStyle: TextStyle(
          color: const Color(0xFFF5F5F7),
          fontSize: scale.font(0.8125),
          fontWeight: FontWeight.w500,
          decoration: TextDecoration.none,
        ),
        child: interactive,
      );
    }

    final content = Semantics(
      button: true,
      label: '跳过片头',
      tooltip: '跳过片头 · Return',
      child: interactive,
    );

    final animated = !_animating
        ? content
        : AnimatedBuilder(
            animation: _curve,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, scale.rem(0.5) * (1 - _curve.value)),
              child: child,
            ),
            child: FadeTransition(opacity: _curve, child: content),
          );

    return Align(
      alignment: Alignment.bottomRight,
      child: AnimatedPadding(
        key: const Key('ev_player_skip_intro_pos'),
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 350),
        curve: EvCurves.out,
        padding: EdgeInsets.only(
          right: widget.panelOpen ? scale.rem(31.0) : scale.rem(3.0),
          bottom: widget.controlsVisible ? scale.rem(8.75) : scale.rem(3.0),
        ),
        child: IgnorePointer(
          ignoring: !widget.visible,
          child: animated,
        ),
      ),
    );
  }
}
