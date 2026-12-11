import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_solid_panel.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// Semantic face button on a living-room gamepad.
enum EvTvGamepadFaceButton { confirm, back, playPause, menu }

const TextHeightBehavior _kEvenSingleLineTextHeightBehavior = TextHeightBehavior(
  applyHeightToFirstAscent: true,
  applyHeightToLastDescent: true,
  leadingDistribution: TextLeadingDistribution.even,
);

StrutStyle _evenStrut(double fontSize) => StrutStyle(
  fontSize: fontSize,
  height: 1.0,
  forceStrutHeight: true,
);

/// Circular face-button keycap: draws DS5 geometric glyphs (`×○□△`) or
/// displays Xbox letter badges (`A B X Y`) at `>= 28du` effective font size.
class EvTvGamepadFaceKeycap extends StatelessWidget {
  const EvTvGamepadFaceKeycap({
    super.key,
    required this.profile,
    required this.button,
    this.color,
    this.sizePx4k = 72,
  });

  final EvGamepadProfile profile;
  final EvTvGamepadFaceButton button;
  final Color? color;
  final double sizePx4k;

  String get _xboxLetter => switch (button) {
    EvTvGamepadFaceButton.confirm => 'A',
    EvTvGamepadFaceButton.back => 'B',
    EvTvGamepadFaceButton.playPause => 'X',
    EvTvGamepadFaceButton.menu => 'Y',
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final fg = color ?? tokens.ink;
    final stroke = math.max(1.5, scale.px4k(4));
    // Xbox letter keycaps use `scale.type.aux` (28du), so ensure at least 40du
    // diameter for comfortable breathing room without shrinking text.
    final diameter = profile == EvGamepadProfile.xbox
        ? math.max(scale.px4k(sizePx4k), scale.dp(40))
        : scale.px4k(sizePx4k);
    final glyphSize = scale.px4k(sizePx4k * (43.0 / 72.0));

    return Container(
      width: diameter,
      height: diameter,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: fg, width: stroke),
      ),
      child: profile == EvGamepadProfile.ds5
          ? CustomPaint(
              size: Size.square(glyphSize),
              painter: _Ds5GlyphPainter(button: button, color: fg),
            )
          : Text(
              _xboxLetter,
              maxLines: 1,
              softWrap: false,
              strutStyle: _evenStrut(scale.type.aux),
              textHeightBehavior: _kEvenSingleLineTextHeightBehavior,
              style: theme.bodyStyle(
                scale.type.aux,
                fontWeight: FontWeight.w700,
                color: fg,
                height: 1.0,
              ),
            ),
    );
  }
}

/// Pill-shaped keycap for shoulder buttons (`L1`/`R1` or `LB`/`RB`) and `左摇杆`.
class EvTvGamepadPillKeycap extends StatelessWidget {
  const EvTvGamepadPillKeycap({
    super.key,
    required this.label,
    this.minWidthDu,
    this.horizontalPaddingDu = 8,
  });

  final String label;
  final double? minWidthDu;
  final double horizontalPaddingDu;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final stroke = math.max(1.5, scale.px4k(4));
    return Container(
      height: scale.dp(40),
      constraints: minWidthDu == null
          ? null
          : BoxConstraints(
              minWidth: scale.dp(minWidthDu!),
            ),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(horizontalPaddingDu)),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.ink.withValues(alpha: 0.50),
          width: stroke,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        strutStyle: _evenStrut(scale.type.aux),
        textHeightBehavior: _kEvenSingleLineTextHeightBehavior,
        style: theme.bodyStyle(
          scale.type.aux,
          fontWeight: FontWeight.w700,
          color: tokens.ink,
          height: 1.0,
        ),
      ),
    );
  }
}

/// E1: Root-page double-back confirmation capsule (`E1-back.dc.html`).
class EvTvBackConfirmCapsule extends StatelessWidget {
  const EvTvBackConfirmCapsule({
    super.key,
    required this.profile,
    this.launcherName,
  });

  final EvGamepadProfile profile;
  final String? launcherName;

  String get _actionLabel {
    final trimmed = launcherName?.trim();
    return (trimmed != null && trimmed.isNotEmpty)
        ? '返回 $trimmed'
        : '退出 EmbyView';
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final borderColor = tokens.isPaper
        ? theme.line
        : tokens.ink.withValues(alpha: 0.14);
    final shadowColor = tokens.isPaper
        ? const Color.fromRGBO(20, 20, 19, 0.14)
        : const Color.fromRGBO(0, 0, 0, 0.42);

    return RepaintBoundary(
      child: Container(
        key: const Key('ev_tv_back_confirm_capsule'),
        height: scale.px4k(128),
        padding: EdgeInsets.fromLTRB(
          scale.px4k(40),
          0,
          scale.px4k(56),
          0,
        ),
        decoration: BoxDecoration(
          color: tokens.solid,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: borderColor,
            width: math.max(1.0, scale.dp(1)),
          ),
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              offset: Offset(0, scale.dp(10)),
              blurRadius: scale.dp(24),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '再按',
              maxLines: 1,
              softWrap: false,
              strutStyle: _evenStrut(scale.type.aux),
              textHeightBehavior: _kEvenSingleLineTextHeightBehavior,
              style: theme.bodyStyle(
                scale.type.aux,
                fontWeight: FontWeight.w500,
                color: tokens.inkMuted,
                height: 1.0,
              ),
            ),
            SizedBox(width: scale.px4k(24)),
            EvTvGamepadFaceKeycap(
              key: const Key('ev_tv_back_confirm_keycap'),
              profile: profile,
              button: EvTvGamepadFaceButton.back,
              color: tokens.ink,
              sizePx4k: 72,
            ),
            SizedBox(width: scale.px4k(24)),
            Text(
              _actionLabel,
              key: const Key('ev_tv_back_confirm_label'),
              maxLines: 1,
              softWrap: false,
              strutStyle: _evenStrut(scale.type.aux),
              textHeightBehavior: _kEvenSingleLineTextHeightBehavior,
              style: theme.bodyStyle(
                scale.type.aux,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
                height: 1.0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// E2: First-run and About-reopenable gamepad guide modal (`E2-pad-guide.dc.html`).
class EvTvGamepadGuideModal extends StatefulWidget {
  const EvTvGamepadGuideModal({
    super.key,
    required this.profile,
    required this.onDismiss,
    this.onActivity,
  });

  final EvGamepadProfile profile;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvGamepadGuideModal> createState() => _EvTvGamepadGuideModalState();
}

class _EvTvGamepadGuideModalState extends State<EvTvGamepadGuideModal> {
  final FocusScopeNode _scopeNode = FocusScopeNode(debugLabel: 'ev_tv_gamepad_guide_scope');
  final FocusNode _confirmNode = FocusNode(debugLabel: 'ev_tv_gamepad_guide_confirm');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _confirmNode.canRequestFocus) {
        _confirmNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _confirmNode.dispose();
    _scopeNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    final action = EvTvGamepadMapper.resolveEvent(event);
    if (action == null) return KeyEventResult.ignored;
    widget.onActivity?.call();
    if (action == EvTvAction.select || action == EvTvAction.back) {
      widget.onDismiss();
      return KeyEventResult.handled;
    }
    // Trap directional keys inside the modal while it is open.
    if (action == EvTvAction.up ||
        action == EvTvAction.down ||
        action == EvTvAction.left ||
        action == EvTvAction.right) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final isDs5 = widget.profile == EvGamepadProfile.ds5;
    final scrimColor = tokens.isPaper
        ? const Color.fromRGBO(20, 20, 19, 0.42)
        : const Color.fromRGBO(9, 9, 11, 0.78);

    Widget bindingRow({
      required Key key,
      required Widget badge,
      required String label,
    }) => SizedBox(
      key: key,
      height: scale.px4k(112),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          badge,
          SizedBox(width: scale.px4k(36)),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            strutStyle: _evenStrut(scale.type.body),
            textHeightBehavior: _kEvenSingleLineTextHeightBehavior,
            style: theme.bodyStyle(
              scale.type.body,
              fontWeight: FontWeight.w500,
              color: tokens.ink,
              height: 1.0,
            ),
          ),
        ],
      ),
    );

    return FocusScope(
      node: _scopeNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Stack(
        key: const Key('ev_tv_gamepad_guide_modal'),
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onDismiss,
            child: ColoredBox(color: scrimColor),
          ),
          Center(
            child: EvTvSolidPanel(
              side: EvTvPanelSide.center,
              width: scale.px4k(2800),
              borderRadius: BorderRadius.circular(scale.px4k(72)),
              padding: EdgeInsets.fromLTRB(
                scale.px4k(130),
                scale.px4k(110),
                scale.px4k(130),
                scale.px4k(120),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '用手柄操作 EmbyView',
                    key: const Key('ev_tv_gamepad_guide_title'),
                    maxLines: 1,
                    softWrap: false,
                    style: theme.displayStyle(
                      scale.type.title,
                      color: tokens.ink,
                      height: 1.1,
                    ),
                  ),
                  SizedBox(height: scale.px4k(70)),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      CustomPaint(
                        key: const Key('ev_tv_gamepad_guide_art'),
                        size: Size(scale.px4k(1040), scale.px4k(668)),
                        painter: _GamepadWireframePainter(ink: tokens.ink),
                      ),
                      SizedBox(width: scale.px4k(150)),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            bindingRow(
                              key: const Key('ev_tv_gamepad_guide_row_confirm'),
                              badge: EvTvGamepadFaceKeycap(
                                profile: widget.profile,
                                button: EvTvGamepadFaceButton.confirm,
                              ),
                              label: '确认',
                            ),
                            SizedBox(height: scale.px4k(6)),
                            bindingRow(
                              key: const Key('ev_tv_gamepad_guide_row_back'),
                              badge: EvTvGamepadFaceKeycap(
                                profile: widget.profile,
                                button: EvTvGamepadFaceButton.back,
                              ),
                              label: '返回',
                            ),
                            SizedBox(height: scale.px4k(6)),
                            bindingRow(
                              key: const Key('ev_tv_gamepad_guide_row_play_pause'),
                              badge: EvTvGamepadFaceKeycap(
                                profile: widget.profile,
                                button: EvTvGamepadFaceButton.playPause,
                              ),
                              label: '播放 / 暂停',
                            ),
                            SizedBox(height: scale.px4k(6)),
                            bindingRow(
                              key: const Key('ev_tv_gamepad_guide_row_menu'),
                              badge: EvTvGamepadFaceKeycap(
                                profile: widget.profile,
                                button: EvTvGamepadFaceButton.menu,
                              ),
                              label: '菜单',
                            ),
                            SizedBox(height: scale.px4k(6)),
                            bindingRow(
                              key: const Key('ev_tv_gamepad_guide_row_page'),
                              badge: SizedBox(
                                width: scale.dp(135),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: EvTvGamepadPillKeycap(
                                        label: isDs5 ? 'L1' : 'LB',
                                      ),
                                    ),
                                    SizedBox(width: scale.dp(7)),
                                    Expanded(
                                      child: EvTvGamepadPillKeycap(
                                        label: isDs5 ? 'R1' : 'RB',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              label: '翻页',
                            ),
                            SizedBox(height: scale.px4k(16)),
                            bindingRow(
                              key: const Key('ev_tv_gamepad_guide_row_stick'),
                              badge: SizedBox(
                                width: scale.dp(135),
                                child: const EvTvGamepadPillKeycap(
                                  label: '左摇杆',
                                ),
                              ),
                              label: '移动焦点',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: scale.px4k(60)),
                  Center(
                    child: EvTvFocusable(
                      key: const Key('ev_tv_gamepad_guide_dismiss_btn'),
                      kind: EvTvFocusKind.button,
                      focusNode: _confirmNode,
                      autofocus: true,
                      onActivity: widget.onActivity,
                      onSelect: widget.onDismiss,
                      semanticLabel: '知道了',
                      builder: (_, focused) {
                        final bg = focused
                            ? tokens.focusBg
                            : (theme.isPaper ? tokens.accent : tokens.focusBg);
                        final fg = focused
                            ? tokens.focusFg
                            : (theme.isPaper ? const Color(0xFFFAF9F5) : tokens.focusFg);
                        return AnimatedContainer(
                          duration: EvDurations.fast,
                          curve: EvCurves.out,
                          height: scale.px4k(120),
                          padding: EdgeInsets.symmetric(horizontal: scale.px4k(52)),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: focused ? tokens.focusRing(scale) : null,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              EvTvGamepadFaceKeycap(
                                profile: widget.profile,
                                button: EvTvGamepadFaceButton.confirm,
                                color: fg,
                                sizePx4k: 64,
                              ),
                              SizedBox(width: scale.px4k(22)),
                              Text(
                                '知道了',
                                maxLines: 1,
                                softWrap: false,
                                strutStyle: _evenStrut(scale.type.body),
                                textHeightBehavior: _kEvenSingleLineTextHeightBehavior,
                                style: theme.bodyStyle(
                                  scale.type.body,
                                  fontWeight: FontWeight.w600,
                                  color: fg,
                                  height: 1.0,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// E3: Top-centered solid toast for gamepad disconnection (`E3-pad-off.dc.html`).
class EvTvGamepadDisconnectToast extends StatefulWidget {
  const EvTvGamepadDisconnectToast({
    super.key,
    required this.visible,
    required this.subtitle,
  });

  final bool visible;
  final String subtitle;

  @override
  State<EvTvGamepadDisconnectToast> createState() => _EvTvGamepadDisconnectToastState();
}

class _EvTvGamepadDisconnectToastState extends State<EvTvGamepadDisconnectToast> {
  String _lastSubtitle = '';

  @override
  void initState() {
    super.initState();
    _lastSubtitle = widget.subtitle;
  }

  @override
  void didUpdateWidget(EvTvGamepadDisconnectToast oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && widget.subtitle.isNotEmpty) {
      _lastSubtitle = widget.subtitle;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final borderColor = tokens.isPaper
        ? theme.line
        : const Color.fromRGBO(255, 255, 255, 0.14);
    final shadowColor = tokens.isPaper
        ? const Color.fromRGBO(20, 20, 19, 0.14)
        : const Color.fromRGBO(0, 0, 0, 0.42);
    final subtitle = widget.visible ? widget.subtitle : _lastSubtitle;

    final subtitleColor = tokens.isPaper
        ? tokens.inkMuted
        : const Color.fromRGBO(255, 255, 255, 0.65);

    final pill = RepaintBoundary(
      child: Container(
        key: const Key('ev_tv_gamepad_disconnect_toast_pill'),
        height: scale.px4k(124),
        padding: EdgeInsets.fromLTRB(
          scale.px4k(40),
          0,
          scale.px4k(52),
          0,
        ),
        decoration: BoxDecoration(
          color: tokens.solid,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: borderColor,
            width: math.max(1.0, scale.dp(1)),
          ),
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              offset: Offset(0, scale.dp(8)),
              blurRadius: scale.dp(20),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CustomPaint(
              key: const Key('ev_tv_gamepad_disconnect_icon'),
              size: Size.square(scale.px4k(60)),
              painter: _GamepadDisconnectedIconPainter(
                color: tokens.ink,
                backgroundColor: tokens.solid,
              ),
            ),
            SizedBox(width: scale.px4k(26)),
            Text(
              '手柄已断开',
              key: const Key('ev_tv_gamepad_disconnect_title'),
              maxLines: 1,
              softWrap: false,
              strutStyle: _evenStrut(scale.type.body),
              textHeightBehavior: _kEvenSingleLineTextHeightBehavior,
              style: theme.bodyStyle(
                scale.type.body,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
                height: 1.0,
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              SizedBox(width: scale.px4k(36)),
              Text(
                subtitle,
                key: const Key('ev_tv_gamepad_disconnect_subtitle'),
                maxLines: 1,
                softWrap: false,
                strutStyle: _evenStrut(scale.type.aux),
                textHeightBehavior: _kEvenSingleLineTextHeightBehavior,
                style: theme.bodyStyle(
                  scale.type.aux,
                  color: subtitleColor,
                  height: 1.0,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return EvTvVisibilityFade(
      visible: widget.visible,
      duration: EvDurations.fast,
      curve: EvCurves.out,
      child: pill,
    );
  }
}

class _Ds5GlyphPainter extends CustomPainter {
  const _Ds5GlyphPainter({required this.button, required this.color});

  final EvTvGamepadFaceButton button;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * ((sx + sy) * 0.5)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (button) {
      case EvTvGamepadFaceButton.confirm:
        canvas.drawLine(Offset(7.5 * sx, 7.5 * sy), Offset(16.5 * sx, 16.5 * sy), paint);
        canvas.drawLine(Offset(16.5 * sx, 7.5 * sy), Offset(7.5 * sx, 16.5 * sy), paint);
      case EvTvGamepadFaceButton.back:
        canvas.drawCircle(Offset(12 * sx, 12 * sy), 5.6 * ((sx + sy) * 0.5), paint);
      case EvTvGamepadFaceButton.playPause:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(6.8 * sx, 6.8 * sy, 10.4 * sx, 10.4 * sy),
            Radius.circular(0.6 * ((sx + sy) * 0.5)),
          ),
          paint,
        );
      case EvTvGamepadFaceButton.menu:
        final path = Path()
          ..moveTo(12 * sx, 6.6 * sy)
          ..lineTo(18 * sx, 16.6 * sy)
          ..lineTo(6 * sx, 16.6 * sy)
          ..close();
        canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_Ds5GlyphPainter oldDelegate) =>
      oldDelegate.button != button || oldDelegate.color != color;
}

class _GamepadWireframePainter extends CustomPainter {
  const _GamepadWireframePainter({required this.ink});

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 560.0;
    final sy = size.height / 360.0;
    final s = (sx + sy) * 0.5;

    final bodyPath = Path()
      ..moveTo(150 * sx, 60 * sy)
      ..lineTo(410 * sx, 60 * sy)
      ..cubicTo(456 * sx, 60 * sy, 488 * sx, 88 * sy, 502 * sx, 140 * sy)
      ..lineTo(542 * sx, 290 * sy)
      ..cubicTo(552 * sx, 330 * sy, 530 * sx, 356 * sy, 498 * sx, 356 * sy)
      ..cubicTo(472 * sx, 356 * sy, 458 * sx, 340 * sy, 440 * sx, 312 * sy)
      ..lineTo(414 * sx, 272 * sy)
      ..cubicTo(406 * sx, 260 * sy, 396 * sx, 254 * sy, 382 * sx, 254 * sy)
      ..lineTo(178 * sx, 254 * sy)
      ..cubicTo(164 * sx, 254 * sy, 154 * sx, 260 * sy, 146 * sx, 272 * sy)
      ..lineTo(120 * sx, 312 * sy)
      ..cubicTo(102 * sx, 340 * sy, 88 * sx, 356 * sy, 62 * sx, 356 * sy)
      ..cubicTo(30 * sx, 356 * sy, 8 * sx, 330 * sy, 18 * sx, 290 * sy)
      ..lineTo(58 * sx, 140 * sy)
      ..cubicTo(72 * sx, 88 * sy, 104 * sx, 60 * sy, 150 * sx, 60 * sy)
      ..close();

    canvas.drawPath(
      bodyPath,
      Paint()
        ..color = ink.withValues(alpha: 0.04)
        ..style = PaintingStyle.fill,
    );

    final mainStroke = Paint()
      ..color = ink.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, 3.0 * s)
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(bodyPath, mainStroke);

    // Touchpad
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(210 * sx, 76 * sy, 140 * sx, 64 * sy),
        Radius.circular(14 * s),
      ),
      Paint()
        ..color = ink.withValues(alpha: 0.40)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, 3.0 * s),
    );

    // D-pad
    final dpadPaint = Paint()
      ..color = ink.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, 10.0 * s)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(128 * sx, 132 * sy), Offset(128 * sx, 184 * sy), dpadPaint);
    canvas.drawLine(Offset(102 * sx, 158 * sy), Offset(154 * sx, 158 * sy), dpadPaint);

    // Face buttons
    for (final center in const [
      Offset(432, 128),
      Offset(404, 156),
      Offset(460, 156),
      Offset(432, 184),
    ]) {
      canvas.drawCircle(Offset(center.dx * sx, center.dy * sy), 13 * s, mainStroke);
    }

    // Thumbsticks
    final stickPaint = Paint()
      ..color = ink.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, 3.0 * s);
    canvas.drawCircle(Offset(214 * sx, 222 * sy), 30 * s, stickPaint);
    canvas.drawCircle(Offset(346 * sx, 222 * sy), 30 * s, stickPaint);

    // Shoulder bumpers
    final bumperPaint = Paint()
      ..color = ink.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, 6.0 * s)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(196 * sx, 50 * sy), Offset(168 * sx, 50 * sy), bumperPaint);
    canvas.drawLine(Offset(392 * sx, 50 * sy), Offset(364 * sx, 50 * sy), bumperPaint);
  }

  @override
  bool shouldRepaint(_GamepadWireframePainter oldDelegate) => oldDelegate.ink != ink;
}

class _GamepadDisconnectedIconPainter extends CustomPainter {
  const _GamepadDisconnectedIconPainter({
    required this.color,
    required this.backgroundColor,
  });

  final Color color;
  final Color backgroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    final s = (sx + sy) * 0.5;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // D-pad
    canvas.drawLine(Offset(6 * sx, 11 * sy), Offset(10 * sx, 11 * sy), paint);
    canvas.drawLine(Offset(8 * sx, 9 * sy), Offset(8 * sx, 13 * sy), paint);

    // Face button dots
    final dotPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(15 * sx, 12 * sy), 0.9 * s, dotPaint);
    canvas.drawCircle(Offset(18 * sx, 10 * sy), 0.9 * s, dotPaint);

    // Controller outline matching Lucide gamepad-2 silhouette from E3-pad-off.dc.html
    final body = Path()
      ..moveTo(17.32 * sx, 5 * sy)
      ..lineTo(6.68 * sx, 5 * sy)
      ..cubicTo(4.62 * sx, 5 * sy, 2.9 * sx, 6.55 * sy, 2.7 * sx, 8.59 * sy)
      ..cubicTo(2.6 * sx, 9.42 * sy, 2 * sx, 14.46 * sy, 2 * sx, 16 * sy)
      ..cubicTo(2 * sx, 17.66 * sy, 3.34 * sx, 19 * sy, 5 * sx, 19 * sy)
      ..cubicTo(6 * sx, 19 * sy, 6.5 * sx, 18.5 * sy, 7 * sx, 18 * sy)
      ..lineTo(8.41 * sx, 16.59 * sy)
      ..cubicTo(8.79 * sx, 16.21 * sy, 9.3 * sx, 16 * sy, 9.83 * sx, 16 * sy)
      ..lineTo(14.17 * sx, 16 * sy)
      ..cubicTo(14.7 * sx, 16 * sy, 15.21 * sx, 16.21 * sy, 15.58 * sx, 16.59 * sy)
      ..lineTo(17 * sx, 18 * sy)
      ..cubicTo(17.5 * sx, 18.5 * sy, 18 * sx, 19 * sy, 19 * sx, 19 * sy)
      ..cubicTo(20.66 * sx, 19 * sy, 22 * sx, 17.66 * sy, 22 * sx, 16 * sy)
      ..cubicTo(22 * sx, 14.45 * sy, 21.4 * sx, 9.42 * sy, 21.32 * sx, 8.59 * sy)
      ..cubicTo(21.1 * sx, 6.55 * sy, 19.38 * sx, 5 * sy, 17.32 * sx, 5 * sy)
      ..close();
    canvas.drawPath(body, paint);

    // Diagonal disconnect slash with background knockout gap
    final gapPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(3 * sx, 3 * sy), Offset(21 * sx, 21 * sy), gapPaint);
    canvas.drawLine(Offset(3 * sx, 3 * sy), Offset(21 * sx, 21 * sy), paint);
  }

  @override
  bool shouldRepaint(_GamepadDisconnectedIconPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.backgroundColor != backgroundColor;
}
