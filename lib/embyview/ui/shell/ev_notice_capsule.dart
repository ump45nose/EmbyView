import 'dart:async';

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage_controller.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Display mode for [EvNoticeCapsule].
enum EvNoticeKind { offline, switched, exitConfirm, gamepadDisconnected }

/// Immutable state driving [EvNoticeCapsule], aligned with `notice()` in
/// `.spec/mockups/proto.js` L1584-1599.
@immutable
class EvNoticeState {
  const EvNoticeState.offline({
    this.serverName,
    this.initialCountdownSeconds = 8,
    this.retryIntervalSeconds = 10,
    this.triedAddressCount = 0,
    this.autoTick = true,
  }) : kind = EvNoticeKind.offline,
       message = null,
       autoDismissAfter = null;

  const EvNoticeState.switched({
    String? message,
    this.serverName,
    this.autoDismissAfter = const Duration(seconds: 8),
  }) : kind = EvNoticeKind.switched,
       message = message ?? defaultSwitchedMessage,
       initialCountdownSeconds = 0,
       retryIntervalSeconds = 0,
       triedAddressCount = 0,
       autoTick = false;

  const EvNoticeState.switchedTo({
    required String toLabel,
    this.serverName,
    this.autoDismissAfter = const Duration(seconds: 8),
  }) : kind = EvNoticeKind.switched,
       message = '已换到 $toLabel 地址',
       initialCountdownSeconds = 0,
       retryIntervalSeconds = 0,
       triedAddressCount = 0,
       autoTick = false;

  const EvNoticeState.recovered({
    this.serverName,
    this.autoDismissAfter = const Duration(seconds: 4),
  }) : kind = EvNoticeKind.switched,
       message = defaultRecoveredMessage,
       initialCountdownSeconds = 0,
       retryIntervalSeconds = 0,
       triedAddressCount = 0,
       autoTick = false;

  const EvNoticeState.exitConfirm({
    required String this.message,
    this.autoDismissAfter,
  }) : kind = EvNoticeKind.exitConfirm,
       serverName = null,
       initialCountdownSeconds = 0,
       retryIntervalSeconds = 0,
       triedAddressCount = 0,
       autoTick = false;

  const EvNoticeState.gamepadDisconnected({
    String this.message = defaultGamepadDisconnectedMessage,
    this.autoDismissAfter,
  }) : kind = EvNoticeKind.gamepadDisconnected,
       serverName = null,
       initialCountdownSeconds = 0,
       retryIntervalSeconds = 0,
       triedAddressCount = 0,
       autoTick = false;

  static const String defaultServerName = defaultFriendlyServerName;
  static const String defaultSwitchedMessage = '内网连不上，已换到 Tailscale 地址';
  static const String defaultRecoveredMessage = '已重新连接服务器';
  static const String defaultGamepadDisconnectedMessage = '手柄已断开 · 键盘也能操作';

  factory EvNoticeState.fromConnectionEvent(ConnectionNoticeEvent event) {
    switch (event.kind) {
      case ConnectionNoticeKind.offline:
        return EvNoticeState.offline(
          serverName: event.serverName,
          triedAddressCount: event.triedAddressCount,
        );
      case ConnectionNoticeKind.switched:
        final from = event.fromLabel?.trim() ?? '';
        final to = event.toLabel?.trim() ?? '';
        final String msg;
        if (from.isNotEmpty && to.isNotEmpty) {
          msg = '$from连不上，已换到 $to 地址';
        } else if (to.isNotEmpty) {
          msg = '已换到 $to 地址';
        } else {
          msg = defaultSwitchedMessage;
        }
        return EvNoticeState.switched(
          message: msg,
          serverName: event.serverName,
        );
      case ConnectionNoticeKind.recovered:
        return EvNoticeState.switched(
          message: '已重新连接服务器',
          serverName: event.serverName,
          autoDismissAfter: const Duration(seconds: 4),
        );
    }
  }

  final EvNoticeKind kind;
  final String? serverName;
  final String? message;
  final int initialCountdownSeconds;
  final int retryIntervalSeconds;
  final int triedAddressCount;
  final bool autoTick;
  final Duration? autoDismissAfter;

  String get displayServerName =>
      resolveServerDisplayName(reportedName: serverName);

  String get displaySwitchedMessage {
    final trimmed = message?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : defaultSwitchedMessage;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EvNoticeState &&
          other.kind == kind &&
          other.serverName == serverName &&
          other.message == message &&
          other.initialCountdownSeconds == initialCountdownSeconds &&
          other.retryIntervalSeconds == retryIntervalSeconds &&
          other.triedAddressCount == triedAddressCount &&
          other.autoTick == autoTick &&
          other.autoDismissAfter == autoDismissAfter);

  @override
  int get hashCode => Object.hash(
    kind,
    serverName,
    message,
    initialCountdownSeconds,
    retryIntervalSeconds,
    triedAddressCount,
    autoTick,
    autoDismissAfter,
  );
}

/// Centered frosted-glass notice pill positioned directly beneath [EvTopBar]
/// (`top: 5.25rem`, never overlapping the top bar), mirroring `.notice.glass`
/// in `.spec/mockups/proto.css` L1304-1315.
class EvNoticeCapsule extends StatefulWidget {
  const EvNoticeCapsule({
    super.key,
    required this.notice,
    this.visible = true,
    this.onImageBackdrop,
    this.onRetry,
    this.onOpenServerSettings,
    this.onDismiss,
    this.onExitComplete,
  });

  final EvNoticeState notice;
  final bool visible;
  final bool? onImageBackdrop;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenServerSettings;
  final VoidCallback? onDismiss;
  final VoidCallback? onExitComplete;

  @override
  State<EvNoticeCapsule> createState() => _EvNoticeCapsuleState();
}

/// Keeps [EvNoticeCapsule] mounted across show/hide transitions so both
/// enter (fade + spring slide) and exit (reverse fade + slide) animate cleanly.
class EvNoticeCapsuleHost extends StatefulWidget {
  const EvNoticeCapsuleHost({
    super.key,
    required this.notice,
    this.onImageBackdrop,
    this.onRetry,
    this.onOpenServerSettings,
    this.onDismiss,
  });

  final EvNoticeState? notice;
  final bool? onImageBackdrop;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenServerSettings;
  final VoidCallback? onDismiss;

  @override
  State<EvNoticeCapsuleHost> createState() => _EvNoticeCapsuleHostState();
}

class _EvNoticeCapsuleHostState extends State<EvNoticeCapsuleHost> {
  EvNoticeState? _rendered;

  @override
  void initState() {
    super.initState();
    _rendered = widget.notice;
  }

  @override
  void didUpdateWidget(EvNoticeCapsuleHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.notice != null) {
      _rendered = widget.notice;
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final visible = widget.notice != null;
    if (!visible && disableAnim) {
      _rendered = null;
      return const SizedBox.shrink();
    }
    final current = _rendered;
    if (current == null) return const SizedBox.shrink();
    return IgnorePointer(
      ignoring: !visible,
      child: EvNoticeCapsule(
        notice: current,
        visible: visible,
        onImageBackdrop: widget.onImageBackdrop,
        onRetry: widget.onRetry,
        onOpenServerSettings: widget.onOpenServerSettings,
        onDismiss: widget.onDismiss,
        onExitComplete: () {
          if (mounted && widget.notice == null) {
            setState(() => _rendered = null);
          }
        },
      ),
    );
  }
}

class _EvNoticeCapsuleState extends State<EvNoticeCapsule>
    with TickerProviderStateMixin {
  late final AnimationController _enter;
  late final CurvedAnimation _fade, _slide;
  late final AnimationController _pulse;
  Timer? _tickTimer;
  Timer? _dismissTimer;
  late int _countdown;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
      reverseDuration: const Duration(milliseconds: 275),
    );
    _enter.addStatusListener(_handleAnimationStatus);
    if (widget.visible) {
      _enter.forward();
    }
    _fade = CurvedAnimation(
      parent: _enter,
      curve: const Interval(0.0, 0.64, curve: EvCurves.soft),
      reverseCurve: EvCurves.soft,
    );
    _slide = CurvedAnimation(
      parent: _enter,
      curve: EvCurves.spring,
      reverseCurve: EvCurves.soft,
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _configureForNotice();
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.visible && _enter.status == AnimationStatus.dismissed) {
          widget.onExitComplete?.call();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _enter.value = widget.visible ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(EvNoticeCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (widget.visible) {
        if (disableAnim) {
          _enter.value = 1.0;
        } else {
          _enter.forward();
        }
      } else {
        if (disableAnim) {
          _enter.value = 0.0;
        } else {
          _enter.reverse();
        }
      }
    }
    if (oldWidget.notice != widget.notice || oldWidget.visible != widget.visible) {
      _configureForNotice();
    }
  }

  void _configureForNotice() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _dismissTimer?.cancel();
    _dismissTimer = null;

    final notice = widget.notice;
    if (!widget.visible) {
      if (_pulse.isAnimating) _pulse.stop();
      return;
    }
    if (notice.kind == EvNoticeKind.offline) {
      _countdown = notice.initialCountdownSeconds > 0
          ? notice.initialCountdownSeconds
          : 8;
      if (!_pulse.isAnimating) {
        _pulse.repeat();
      }
      if (notice.autoTick) {
        _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          if (_countdown > 1) {
            setState(() => _countdown--);
          } else {
            final resetTo = notice.retryIntervalSeconds > 0
                ? notice.retryIntervalSeconds
                : 10;
            setState(() => _countdown = resetTo);
            widget.onRetry?.call();
          }
        });
      }
    } else {
      _countdown = 0;
      if (_pulse.isAnimating) _pulse.stop();
      final dismissAfter = notice.autoDismissAfter;
      if (dismissAfter != null) {
        _dismissTimer = Timer(dismissAfter, () {
          if (mounted) widget.onDismiss?.call();
        });
      }
    }
  }

  void _handleRetryTap() {
    final resetTo = widget.notice.retryIntervalSeconds > 0
        ? widget.notice.retryIntervalSeconds
        : 10;
    setState(() => _countdown = resetTo);
    widget.onRetry?.call();
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _dismissTimer?.cancel();
    _enter.removeStatusListener(_handleAnimationStatus);
    _fade.dispose();
    _slide.dispose();
    _enter.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = EvScope.maybeOf(context);
    final listenable = scope != null
        ? Listenable.merge([scope.stage, scope.shell])
        : const AlwaysStoppedAnimation<int>(0);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final onImage =
            widget.onImageBackdrop ??
            (scope != null &&
                scope.stage.mode != EvStageMode.ambient &&
                scope.stage.mode != EvStageMode.person &&
                scope.shell.topFade < 0.75);
        return EvOnImage(
          enabled: onImage,
          child: Builder(builder: _buildCapsule),
        );
      },
    );
  }

  Widget _buildCapsule(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final notice = widget.notice;
    final isSwitched = notice.kind == EvNoticeKind.switched;
    final isExitConfirm = notice.kind == EvNoticeKind.exitConfirm;
    final isGamepadDisconnected =
        notice.kind == EvNoticeKind.gamepadDisconnected;
    final isSimpleMessage =
        isSwitched || isExitConfirm || isGamepadDisconnected;

    final dotColor = isSwitched
        ? (t.isPaper && !t.onImage
              ? const Color(0xFF5F8A4E)
              : const Color(0xFF34C759))
        : (t.isPaper ? const Color(0xFFD97757) : const Color(0xFFFFB547));

    final dotSize = s.rem(0.5);
    final Widget? dot = isExitConfirm
        ? null
        : (isSwitched || isGamepadDisconnected)
        ? Container(
            key: Key(
              isSwitched ? 'ev_notice_dot_ok' : 'ev_notice_dot_gamepad_off',
            ),
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          )
        : AnimatedBuilder(
            animation: _pulse,
            builder: (_, _) {
              final progress = _pulse.value;
              final spread = progress < 0.7
                  ? (progress / 0.7) * s.rem(0.5)
                  : s.rem(0.5);
              final alpha = progress < 0.7
                  ? 0.55 * (1.0 - progress / 0.7)
                  : 0.0;
              return Container(
                key: const Key('ev_notice_dot_offline'),
                width: dotSize,
                height: dotSize,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  boxShadow: alpha > 0
                      ? [
                          BoxShadow(
                            color: dotColor.withValues(alpha: alpha),
                            spreadRadius: spread,
                            blurRadius: 0,
                          ),
                        ]
                      : null,
                ),
              );
            },
          );

    final padding = EdgeInsets.fromLTRB(
      isExitConfirm ? s.rem(1.25) : s.rem(1.125),
      s.rem(0.375),
      isSimpleMessage ? s.rem(1.25) : s.rem(0.375),
      s.rem(0.375),
    );

    final pillKey = switch (notice.kind) {
      EvNoticeKind.switched => const Key('ev_notice_switched'),
      EvNoticeKind.offline => const Key('ev_notice_offline'),
      EvNoticeKind.exitConfirm => const Key('ev_notice_exit_confirm'),
      EvNoticeKind.gamepadDisconnected =>
        const Key('ev_notice_gamepad_disconnected'),
    };

    final pill = EvGlass(
      key: pillKey,
      borderRadius: BorderRadius.circular(999),
      padding: padding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            dot,
            SizedBox(width: s.rem(0.75)),
          ],
          if (isSimpleMessage)
            Text(
              isSwitched
                  ? notice.displaySwitchedMessage
                  : (notice.message ?? ''),
              key: const Key('ev_notice_message'),
              maxLines: 1,
              softWrap: false,
              style: t.bodyStyle(
                s.font(0.9375),
                fontWeight: FontWeight.w600,
                color: t.ink,
              ),
            )
          else ...[
            Text(
              '连不上${notice.displayServerName}',
              key: const Key('ev_notice_title'),
              maxLines: 1,
              softWrap: false,
              style: t.bodyStyle(
                s.font(0.9375),
                fontWeight: FontWeight.w600,
                color: t.ink,
              ),
            ),
            SizedBox(width: s.rem(0.375)),
            Text(
              '· $_countdown 秒后重试',
              key: const Key('ev_notice_countdown'),
              maxLines: 1,
              softWrap: false,
              style: t
                  .bodyStyle(s.font(0.9375), color: t.ink3)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            SizedBox(width: s.rem(0.75)),
            _NoticePillButton(
              key: const Key('ev_notice_retry'),
              label: '立即重试',
              primary: true,
              onPressed: _handleRetryTap,
            ),
            SizedBox(width: s.rem(0.5)),
            _NoticePillButton(
              key: const Key('ev_notice_server_settings'),
              label: '服务器设置',
              primary: false,
              onPressed: widget.onOpenServerSettings,
            ),
          ],
        ],
      ),
    );

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: s.rem(5.25)),
        child: FadeTransition(
          opacity: _fade,
          child: AnimatedBuilder(
            animation: _slide,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, -s.rem(0.75) * (1.0 - _slide.value)),
              child: child,
            ),
            child: Semantics(liveRegion: true, child: pill),
          ),
        ),
      ),
    );
  }
}

class _NoticePillButton extends StatefulWidget {
  const _NoticePillButton({
    super.key,
    required this.label,
    required this.primary,
    this.onPressed,
  });

  final String label;
  final bool primary;
  final VoidCallback? onPressed;

  @override
  State<_NoticePillButton> createState() => _NoticePillButtonState();
}

class _NoticePillButtonState extends State<_NoticePillButton> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final hi = _hovered || _focused;
    final radius = BorderRadius.circular(t.isPaper ? s.rem(0.625) : 999.0);
    final Color bg;
    final Color fg;
    Color? border;
    if (widget.primary) {
      fg = t.priFg;
      bg = hi && t.isPaper ? const Color(0xFF9F4829) : t.priBg;
    } else if (t.isPaper && t.onImage) {
      fg = const Color(0xFFFFFFFF);
      bg = Color.fromRGBO(255, 255, 255, hi ? 0.24 : 0.14);
      border = const Color.fromRGBO(255, 255, 255, 0.26);
    } else if (t.isPaper) {
      fg = t.ink;
      bg = hi ? const Color(0xFFF0EEE6) : const Color(0xFFFFFFFF);
      border = const Color(0xFFD1CFC5);
    } else {
      fg = t.ink;
      bg = hi ? t.fill3 : t.glass;
      border = t.glassBorder;
    }
    return Semantics(
      button: true,
      enabled: widget.onPressed != null,
      label: widget.label,
      child: Focus(
        canRequestFocus: widget.onPressed != null,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (widget.onPressed == null || !evIsActivateKey(e)) {
            return KeyEventResult.ignored;
          }
          widget.onPressed!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: widget.onPressed != null
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            child: AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.soft,
              height: s.rem(2.125),
              padding: EdgeInsets.symmetric(horizontal: s.rem(0.875)),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: radius,
                border: _focused
                    ? Border.all(
                        color: widget.primary && !t.isPaper
                            ? const Color(0xFFFFFFFF)
                            : t.focusColor,
                        width: 2,
                      )
                    : border != null
                    ? Border.all(color: border, width: 1)
                    : null,
                boxShadow: _focused
                    ? [
                        BoxShadow(
                          color: t.focusColor.withValues(alpha: 0.35),
                          blurRadius: 10,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                widget.label,
                maxLines: 1,
                softWrap: false,
                style: t.bodyStyle(
                  s.font(0.875),
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
