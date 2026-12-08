import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

/// Left/right seek feedback circles (`-10 秒` / `+10 秒`), solid fill without blur, unmounts when idle.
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

  Widget _bubble(Key key, AnimationController ctrl, EvIconData icon, String label, EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    final d = scale.dp(156);
    final border = tokens.isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.14);
    final circle = Container(
      width: d, height: d, alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle, color: tokens.glass,
        border: Border.all(color: border),
        boxShadow: [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.42), offset: Offset(0, scale.dp(6)), blurRadius: scale.dp(12))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        EvIcon(icon, size: scale.dp(40), color: tokens.ink),
        SizedBox(height: scale.dp(6)),
        Text(label, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: tokens.ink)),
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
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), edge = scale.dp(230);
    return IgnorePointer(
      child: Stack(fit: StackFit.expand, children: [
        if (_leftOn) Positioned(left: edge, top: 0, bottom: 0, child: Center(child: _bubble(const Key('ev_tv_seek_fx_left'), _leftCtrl, EvIcons.back10, widget.leftLabel, theme, tokens, scale))),
        if (_rightOn) Positioned(right: edge, top: 0, bottom: 0, child: Center(child: _bubble(const Key('ev_tv_seek_fx_right'), _rightCtrl, EvIcons.fwd10, widget.rightLabel, theme, tokens, scale))),
      ]),
    );
  }
}

/// Floating notification toast centered at top `88du` (`proto.js:2249`), keeps last content during fade-out.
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
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final border = tokens.isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.14);
    return ValueListenableBuilder<EvTvPlayerToastData?>(
      valueListenable: widget.controller.toast,
      builder: (_, data, _) {
        final vis = data != null && data.message.isNotEmpty;
        if (vis) _lastData = data;
        final shown = vis ? data : _lastData;
        final pill = shown == null ? const SizedBox.shrink() : RepaintBoundary(
          child: DecoratedBox(
            key: const Key('ev_tv_player_toast'),
            decoration: BoxDecoration(color: tokens.glass, borderRadius: BorderRadius.circular(999), border: Border.all(color: border)),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: scale.dp(24), vertical: scale.dp(12)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (shown.icon != null) ...[EvIcon(shown.icon!, size: scale.type.icon(scale.type.body), color: tokens.accent), SizedBox(width: scale.dp(12))],
                Text(shown.message, key: const Key('ev_tv_player_toast_message'), maxLines: 1, softWrap: false,
                  style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: tokens.ink, height: 1.1)),
                if (shown.subtitle != null && shown.subtitle!.isNotEmpty) ...[
                  SizedBox(width: scale.dp(12)),
                  Text(shown.subtitle!, key: const Key('ev_tv_player_toast_subtitle'), maxLines: 1, softWrap: false,
                    style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted, height: 1.1)),
                ],
              ]),
            ),
          ),
        );
        return Positioned(
          left: scale.safeHorizontal, right: scale.safeHorizontal,
          top: shown?.bottomDu == null ? scale.dp(88) : null,
          bottom: shown?.bottomDu != null ? scale.dp(shown!.bottomDu!) : null,
          child: IgnorePointer(child: Center(child: EvTvVisibilityFade(visible: vis, duration: EvDurations.fast, curve: EvCurves.out, child: pill))),
        );
      },
    );
  }
}
