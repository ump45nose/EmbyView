import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_button.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_credits_overlay.dart';

/// TV opening preparation & failure-retry overlay (zero real-time blur, unmounts on ready).
class EvTvPlayerOpeningOverlay extends StatefulWidget {
  const EvTvPlayerOpeningOverlay({
    super.key, required this.snapshot, this.art, required this.visible,
    this.retryAttempt = 1, this.retryNonce = 0, this.retryCountdownSeconds = 30,
    this.autoTickRetry = true, this.onRetry, this.onBack, this.onActivity,
  });

  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final bool visible, autoTickRetry;
  final int retryAttempt, retryNonce, retryCountdownSeconds;
  final VoidCallback? onRetry, onBack, onActivity;

  static bool isRateLimitedFailure(EmbyViewFailure? f) => f != null && (f.isRateLimited || f.code == 'rateLimited115');

  @override
  State<EvTvPlayerOpeningOverlay> createState() => EvTvPlayerOpeningOverlayState();
}

class EvTvPlayerOpeningOverlayState extends State<EvTvPlayerOpeningOverlay> {
  final FocusNode _retryFocus = FocusNode(debugLabel: 'ev_tv_player_opening_retry');
  final FocusNode _backFocus = FocusNode(debugLabel: 'ev_tv_player_opening_back');
  Animation<double>? _routeAnimation;
  bool _reclaimingFocus = false;
  Timer? _timer;
  late int _remaining = _totalSec;

  bool get _failed => widget.snapshot.phase == PlaybackPhase.failed;
  bool get _rateLimited => EvTvPlayerOpeningOverlay.isRateLimitedFailure(widget.snapshot.failure);
  int get _totalSec => widget.retryCountdownSeconds > 0 ? widget.retryCountdownSeconds : 30;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onGlobalFocusChanged);
    FocusManager.instance.addLateKeyEventHandler(_handleFallbackKey);
    _syncFailure();
  }

  void _onGlobalFocusChanged() {
    if (!mounted || !widget.visible || !_failed || _reclaimingFocus) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (_retryFocus.hasFocus || _backFocus.hasFocus) return;
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return;
    // Reclaim focus if a background route (e.g. async-loaded Detail page under the player)
    // stole primaryFocus while this failure overlay is on the current route.
    final routeScope = FocusScope.of(context);
    var insideRoute = identical(primary, routeScope);
    if (!insideRoute) {
      for (final ancestor in primary.ancestors) {
        if (identical(ancestor, routeScope)) {
          insideRoute = true;
          break;
        }
      }
    }
    if (insideRoute) return;
    _reclaimingFocus = true;
    scheduleMicrotask(() {
      _reclaimingFocus = false;
      if (!mounted || !widget.visible || !_failed) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (_retryFocus.hasFocus || _backFocus.hasFocus) return;
      _requestPrimaryActionFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final anim = ModalRoute.of(context)?.animation;
    if (!identical(anim, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
      _routeAnimation = anim;
      _routeAnimation?.addStatusListener(_onRouteAnimationStatus);
    }
  }

  void _onRouteAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (!mounted || !widget.visible || !_failed) return;
    if (_retryFocus.hasFocus || _backFocus.hasFocus) return;
    _requestPrimaryActionFocus();
  }

  void _requestPrimaryActionFocus() {
    if (!mounted || !widget.visible || !_failed) return;
    if (widget.onRetry != null && evTvFocusUsable(_retryFocus)) {
      _retryFocus.requestFocus();
    } else if (widget.onBack != null && evTvFocusUsable(_backFocus)) {
      _backFocus.requestFocus();
    }
  }

  @override
  void didUpdateWidget(EvTvPlayerOpeningOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible ||
        oldWidget.snapshot.phase != widget.snapshot.phase ||
        oldWidget.retryNonce != widget.retryNonce ||
        oldWidget.retryAttempt != widget.retryAttempt ||
        oldWidget.retryCountdownSeconds != widget.retryCountdownSeconds ||
        oldWidget.autoTickRetry != widget.autoTickRetry ||
        oldWidget.snapshot.failure?.code != widget.snapshot.failure?.code) {
      _syncFailure();
    }
  }

  void _syncFailure() {
    _timer?.cancel(); _timer = null; _remaining = _totalSec;
    if (!widget.visible || !_failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(_requestPrimaryActionFocus);
    });
    if (_rateLimited && widget.autoTickRetry) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !widget.visible || !_failed) { _timer?.cancel(); _timer = null; return; }
        if (_remaining > 1) { setState(() => _remaining--); }
        else { _timer?.cancel(); _timer = null; setState(() => _remaining = _totalSec); widget.onRetry?.call(); }
      });
    }
  }

  KeyEventResult handlePageKeyEvent(EvTvAction action, KeyEvent event) {
    if (!mounted || !widget.visible || !_failed) return KeyEventResult.ignored;
    if (_retryFocus.hasFocus || _backFocus.hasFocus) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    switch (action) {
      case EvTvAction.left:
      case EvTvAction.up:
      case EvTvAction.down:
        widget.onActivity?.call();
        if (widget.onRetry != null && evTvFocusUsable(_retryFocus)) {
          _retryFocus.requestFocus();
          return KeyEventResult.handled;
        }
        if (widget.onBack != null && evTvFocusUsable(_backFocus)) {
          _backFocus.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      case EvTvAction.right:
        widget.onActivity?.call();
        if (widget.onBack != null && evTvFocusUsable(_backFocus)) {
          _backFocus.requestFocus();
          return KeyEventResult.handled;
        }
        if (widget.onRetry != null && evTvFocusUsable(_retryFocus)) {
          _retryFocus.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      case EvTvAction.select:
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        widget.onActivity?.call();
        if (widget.onRetry != null) {
          if (evTvFocusUsable(_retryFocus)) _retryFocus.requestFocus();
          _timer?.cancel();
          _timer = null;
          widget.onRetry?.call();
          return KeyEventResult.handled;
        }
        if (widget.onBack != null) {
          if (evTvFocusUsable(_backFocus)) _backFocus.requestFocus();
          widget.onBack?.call();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      default:
        return KeyEventResult.ignored;
    }
  }

  KeyEventResult _handleFallbackKey(KeyEvent event) {
    if (!mounted || !widget.visible || !_failed || ModalRoute.of(context)?.isCurrent == false) {
      return KeyEventResult.ignored;
    }
    if (_retryFocus.hasFocus || _backFocus.hasFocus) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == null) return KeyEventResult.ignored;
    return handlePageKeyEvent(a, event);
  }

  KeyEventResult _handleKey(bool isRetry, FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    widget.onActivity?.call();
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.right) {
      if (isRetry && widget.onBack != null && evTvFocusUsable(_backFocus)) {
        _backFocus.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left) {
      if (!isRetry && widget.onRetry != null && evTvFocusUsable(_retryFocus)) {
        _retryFocus.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up || a == EvTvAction.down) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back && event is KeyDownEvent) {
      widget.onBack?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _routeAnimation = null;
    FocusManager.instance.removeListener(_onGlobalFocusChanged);
    FocusManager.instance.removeLateKeyEventHandler(_handleFallbackKey);
    _timer?.cancel();
    _retryFocus.dispose();
    _backFocus.dispose();
    super.dispose();
  }

  String? _codeLine() {
    final f = widget.snapshot.failure, attempt = math.max(1, widget.retryAttempt);
    if (_rateLimited) {
      final src = (f?.sourceLabel?.trim().isNotEmpty == true) ? f!.sourceLabel!.trim() : '115 网盘';
      return 'HTTP ${f?.httpStatus ?? 403} · $src · 第 $attempt 次自动重试';
    }
    final parts = [
      if (f?.httpStatus != null) 'HTTP ${f!.httpStatus}',
      if (f?.sourceLabel?.trim().isNotEmpty == true) f!.sourceLabel!.trim(),
      if (f?.httpStatus == null && f?.code?.trim().isNotEmpty == true) f!.code!.trim(),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), s = widget.snapshot;
    final bg = widget.art?.stage.layers.firstOrNull?.source ?? s.item?.art.stage.layers.firstOrNull?.source ??
        widget.art?.backdrops.firstOrNull ?? s.item?.art.backdrops.firstOrNull ??
        widget.art?.landscape.layers.firstOrNull?.source ?? s.item?.art.landscape.layers.firstOrNull?.source;
    final logo = tokens.isPaper ? null : (widget.art?.logo ?? s.item?.art.logo);
    final title = s.item?.title.trim().isNotEmpty == true ? s.item!.title : s.target.itemId;
    final code = _failed ? _codeLine() : null;
    final ringSz = scale.dp(84);
    final bgColor = tokens.isPaper ? tokens.solid : const Color(0xFF000000);
    final veilColor = tokens.isPaper ? tokens.solid.withValues(alpha: 0.90) : const Color.fromRGBO(0, 0, 0, 0.72);
    final ringTrack = tokens.isPaper ? tokens.ink.withValues(alpha: 0.14) : const Color.fromRGBO(255, 255, 255, 0.18);
    final ringArc = tokens.isPaper ? tokens.accent : const Color(0xFFFFB547);

    return EvTvVisibilityFade(
      visible: widget.visible, duration: EvDurations.slow, curve: EvCurves.soft,
      child: RepaintBoundary(
        child: ColoredBox(
          key: const Key('ev_tv_player_opening'), color: bgColor,
          child: Stack(fit: StackFit.expand, children: [
            if (bg != null) Image(
              key: ValueKey('ev_tv_opening_bg_${bg.cacheKey}'),
              image: ResizeImage.resizeIfNeeded(64, null, bg.imageForWidth(64)),
              fit: BoxFit.cover, filterQuality: FilterQuality.low, errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
            ColoredBox(color: veilColor),
            Center(child: Padding(
              padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                EvTvLogoOrTitle(
                  logo: logo, title: title, maxWidthDu: 520, maxHeightDu: 130, paperShadow: false,
                  titleStyle: tokens.isPaper
                      ? theme.serifStyle(scale.display(54), fontWeight: FontWeight.w500, color: tokens.ink, height: 1.1)
                      : theme.displayStyle(scale.display(54), color: tokens.ink, height: 1.1),
                ),
                SizedBox(height: scale.dp(28)),
                if (!_failed)
                  Text(
                    s.phase == PlaybackPhase.opening ||
                            s.phase == PlaybackPhase.buffering ||
                            s.phase == PlaybackPhase.paused
                        ? '正在加载影片…'
                        : '正在准备播放…',
                    key: const Key('ev_tv_player_opening_status'), textAlign: TextAlign.center,
                    style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted))
                else
                  ConstrainedBox(
                    key: const Key('ev_tv_player_error_card'), constraints: BoxConstraints(maxWidth: scale.dp(920)),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (_rateLimited) ...[
                        SizedBox(key: const Key('ev_tv_player_error_countdown_ring'), width: ringSz, height: ringSz, child: Stack(alignment: Alignment.center, children: [
                          CustomPaint(size: Size.square(ringSz), painter: EvTvCountdownRingPainter(progress: (_remaining / _totalSec).clamp(0.0, 1.0), trackColor: ringTrack, arcColor: ringArc, strokeWidth: math.max(2.5, scale.dp(4)))),
                          Text('$_remaining', key: const Key('ev_tv_player_error_countdown_value'), style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: tokens.ink).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                        ])),
                        SizedBox(height: scale.dp(18)),
                      ],
                      Text(_rateLimited ? '115 暂时限制了播放' : (s.failure?.reason.trim().isNotEmpty == true ? s.failure!.reason.trim() : '无法开始播放'),
                        key: const Key('ev_tv_player_error_title'), textAlign: TextAlign.center,
                        style: theme.displayStyle(scale.type.label, color: tokens.ink, height: 1.2)),
                      SizedBox(height: scale.dp(14)),
                      Text(_rateLimited ? '短时间内请求太多，被片源方临时限流，通常 1 分钟内恢复。倒计时结束会自动再试一次。' : '播放地址未能打开，请检查网络或服务器连接后再试。',
                        key: const Key('ev_tv_player_error_desc'), textAlign: TextAlign.center,
                        style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted, height: 1.5)),
                      if (code != null) ...[
                        SizedBox(height: scale.dp(14)),
                        Text(code, key: const Key('ev_tv_player_error_code'), textAlign: TextAlign.center,
                          style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted.withValues(alpha: tokens.isPaper ? 0.78 : 0.68)).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                      if (widget.onRetry != null || widget.onBack != null) ...[
                        SizedBox(height: scale.dp(30)),
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          if (widget.onRetry != null)
                            EvTvButton.primary(key: const Key('ev_tv_player_opening_retry'), focusNode: _retryFocus, autofocus: widget.visible && _failed, icon: EvIcons.refresh, label: '立即重试',
                              onActivity: widget.onActivity, onKeyEvent: (n, e) => _handleKey(true, n, e),
                              onPressed: () { _timer?.cancel(); _timer = null; widget.onRetry?.call(); }),
                          if (widget.onRetry != null && widget.onBack != null) SizedBox(width: scale.dp(18)),
                          if (widget.onBack != null)
                            EvTvButton.secondary(key: const Key('ev_tv_player_opening_back'), focusNode: _backFocus, autofocus: widget.visible && _failed && widget.onRetry == null, label: '返回详情',
                              onActivity: widget.onActivity, onKeyEvent: (n, e) => _handleKey(false, n, e), onPressed: widget.onBack),
                        ]),
                      ],
                    ]),
                  ),
              ]),
            )),
          ]),
        ),
      ),
    );
  }
}
