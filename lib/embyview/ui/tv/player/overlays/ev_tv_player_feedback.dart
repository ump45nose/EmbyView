import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

/// Left/right seek feedback circles (`-10 秒` / `+10 秒`), zero `BackdropFilter`, unmounts when idle.
class EvTvSeekFeedbackOverlay extends StatefulWidget {
  const EvTvSeekFeedbackOverlay({super.key, required this.controller, this.leftLabel = '-10 秒', this.rightLabel = '+10 秒'});
  final EvTvPlayerController controller;
  final String leftLabel, rightLabel;

  @override
  State<EvTvSeekFeedbackOverlay> createState() => _EvTvSeekFeedbackOverlayState();
}

class _EvTvSeekFeedbackOverlayState extends State<EvTvSeekFeedbackOverlay> with TickerProviderStateMixin {
  late final _leftCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  late final _rightCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  int _lastL = 0, _lastR = 0;
  bool _leftOn = false, _rightOn = false;

  @override
  void initState() {
    super.initState();
    _lastL = widget.controller.seekLeftNonce.value;
    _lastR = widget.controller.seekRightNonce.value;
    _leftCtrl.addStatusListener((s) { if (s == AnimationStatus.completed && _leftOn && mounted) setState(() => _leftOn = false); });
    _rightCtrl.addStatusListener((s) { if (s == AnimationStatus.completed && _rightOn && mounted) setState(() => _rightOn = false); });
    _attach(widget.controller);
  }

  @override
  void didUpdateWidget(EvTvSeekFeedbackOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) { _detach(oldWidget.controller); _attach(widget.controller); }
  }

  void _attach(EvTvPlayerController c) { c.seekLeftNonce.addListener(_onL); c.seekRightNonce.addListener(_onR); }
  void _detach(EvTvPlayerController c) { c.seekLeftNonce.removeListener(_onL); c.seekRightNonce.removeListener(_onR); }
  void _onL() { if (widget.controller.seekLeftNonce.value != _lastL) { _lastL = widget.controller.seekLeftNonce.value; if (!_leftOn && mounted) setState(() => _leftOn = true); _leftCtrl.forward(from: 0); } }
  void _onR() { if (widget.controller.seekRightNonce.value != _lastR) { _lastR = widget.controller.seekRightNonce.value; if (!_rightOn && mounted) setState(() => _rightOn = true); _rightCtrl.forward(from: 0); } }

  static final _fadeSeq = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: EvCurves.out)), weight: 30),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: EvCurves.out)), weight: 70),
  ]);
  static final _scaleSeq = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.72, end: 1.0).chain(CurveTween(curve: EvCurves.out)), weight: 30),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.08).chain(CurveTween(curve: EvCurves.out)), weight: 70),
  ]);

  @override
  void dispose() { if (!widget.controller.isDisposed) _detach(widget.controller); _leftCtrl.dispose(); _rightCtrl.dispose(); super.dispose(); }

  Widget _bubble(Key key, AnimationController ctrl, EvIconData icon, String label, EvTheme theme, EvTvScale scale) {
    final d = scale.dp(150);
    final circle = Container(
      width: d, height: d, alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle, color: const Color.fromRGBO(28, 28, 33, 0.84),
        border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.14)),
        boxShadow: [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.42), offset: Offset(0, scale.dp(6)), blurRadius: scale.dp(12))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        EvIcon(icon, size: scale.dp(42), color: const Color(0xFFFFFFFF), forcePaper: false),
        SizedBox(height: scale.dp(6)),
        Text(label, style: theme.bodyStyle(scale.auxFont(21), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF))),
      ]),
    );
    return ScaleTransition(
      key: key,
      scale: _scaleSeq.animate(ctrl),
      child: FadeTransition(opacity: _fadeSeq.animate(ctrl), child: RepaintBoundary(child: circle)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_leftOn && !_rightOn) return const SizedBox.shrink();
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), edge = scale.dp(230);
    return IgnorePointer(
      child: Stack(fit: StackFit.expand, children: [
        if (_leftOn) Positioned(left: edge, top: 0, bottom: 0, child: Center(child: _bubble(const Key('ev_tv_seek_fx_left'), _leftCtrl, EvIcons.back10, widget.leftLabel, theme, scale))),
        if (_rightOn) Positioned(right: edge, top: 0, bottom: 0, child: Center(child: _bubble(const Key('ev_tv_seek_fx_right'), _rightCtrl, EvIcons.fwd10, widget.rightLabel, theme, scale))),
      ]),
    );
  }
}

/// Floating glass notification toast mirroring `.pv-toast` (keeps last content during fade-out, unmounts when hidden).
class EvTvPlayerToast extends StatefulWidget {
  const EvTvPlayerToast({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvPlayerToast> createState() => _EvTvPlayerToastState();
}

class _EvTvPlayerToastState extends State<EvTvPlayerToast> {
  EvTvPlayerToastData? _lastData;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return ValueListenableBuilder<EvTvPlayerToastData?>(
      valueListenable: widget.controller.toast,
      builder: (_, data, _) {
        final vis = data != null && data.message.isNotEmpty;
        if (vis) _lastData = data;
        final shown = vis ? data : _lastData;
        final pill = shown == null ? const SizedBox.shrink() : RepaintBoundary(
          child: EvTvGlass(
            key: const Key('ev_tv_player_toast'), borderRadius: BorderRadius.circular(999),
            padding: EdgeInsets.only(left: scale.dp(20), right: scale.dp(26)),
            child: SizedBox(
              height: scale.dp(62),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (shown.icon != null) ...[EvIcon(shown.icon!, size: scale.dp(28), color: const Color(0xFFFFFFFF), forcePaper: false), SizedBox(width: scale.dp(13))],
                Text(shown.message, key: const Key('ev_tv_player_toast_message'), maxLines: 1, softWrap: false,
                  style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w500, color: const Color(0xFFFFFFFF))),
                if (shown.subtitle != null && shown.subtitle!.isNotEmpty) ...[
                  SizedBox(width: scale.dp(10)),
                  Text(shown.subtitle!, key: const Key('ev_tv_player_toast_subtitle'), maxLines: 1, softWrap: false,
                    style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.65))),
                ],
              ]),
            ),
          ),
        );
        return Positioned(
          left: scale.safeHorizontal, right: scale.safeHorizontal,
          top: shown?.bottomDu == null ? scale.dp(165) : null,
          bottom: shown?.bottomDu != null ? scale.dp(shown!.bottomDu!) : null,
          child: IgnorePointer(child: Center(child: EvTvVisibilityFade(visible: vis, duration: EvDurations.fast, curve: EvCurves.out, child: pill))),
        );
      },
    );
  }
}
