import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/components/ev_component_glyphs.dart';
import 'package:moonfin/embyview/ui/components/ev_icon_button.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Visual & logical phase of [EvDownloadButton].
enum EvDownloadPhase { idle, downloading, downloaded, armedDelete }

/// Pure, unit-testable state machine for [EvDownloadButton]'s two-step delete
/// confirmation:
/// - `idle` -> press calls `onStartDownload`
/// - `downloading` -> press calls `onCancelOrOpen`
/// - `downloaded` -> first press enters `armedDelete` for [confirmDuration] (3 s)
/// - `armedDelete` -> second press within 3 s emits `onConfirmDelete` and resets;
///   otherwise reverts to `downloaded` when the timer expires.
class EvDownloadButtonMachine extends ChangeNotifier {
  EvDownloadButtonMachine({
    EvDownloadPhase basePhase = EvDownloadPhase.idle,
    this.confirmDuration = const Duration(seconds: 3),
    Timer Function(Duration, void Function())? timerFactory,
  }) : _basePhase = basePhase == EvDownloadPhase.armedDelete
           ? EvDownloadPhase.downloaded
           : basePhase,
       _timerFactory = timerFactory ?? Timer.new;

  final Duration confirmDuration;
  final Timer Function(Duration, void Function()) _timerFactory;

  EvDownloadPhase _basePhase;
  bool _armed = false;
  Timer? _armTimer;
  bool _disposed = false;

  /// Effective phase taking the local delete-confirmation arm state into account.
  EvDownloadPhase get phase =>
      _basePhase == EvDownloadPhase.downloaded && _armed
      ? EvDownloadPhase.armedDelete
      : _basePhase;

  bool get isArmed => phase == EvDownloadPhase.armedDelete;

  /// Updates the externally supplied base phase (idle / downloading / downloaded).
  /// Leaving `downloaded` automatically clears any pending delete arm timer.
  void setBasePhase(EvDownloadPhase next) {
    final normalized = next == EvDownloadPhase.armedDelete
        ? EvDownloadPhase.downloaded
        : next;
    final armedFromParam = next == EvDownloadPhase.armedDelete;
    if (_basePhase == normalized && _armed == armedFromParam) return;
    _basePhase = normalized;
    if (normalized != EvDownloadPhase.downloaded) {
      _disarm(notify: false);
    } else if (armedFromParam) {
      _arm(notify: false);
    }
    _notify();
  }

  /// Handles a button activation and invokes the corresponding callback.
  void press({
    VoidCallback? onStartDownload,
    VoidCallback? onDownloadingTap,
    VoidCallback? onConfirmDelete,
  }) {
    switch (phase) {
      case EvDownloadPhase.idle:
        onStartDownload?.call();
      case EvDownloadPhase.downloading:
        onDownloadingTap?.call();
      case EvDownloadPhase.downloaded:
        _arm();
      case EvDownloadPhase.armedDelete:
        _disarm();
        onConfirmDelete?.call();
    }
  }

  void _arm({bool notify = true}) {
    _armTimer?.cancel();
    _armed = true;
    _armTimer = _timerFactory(confirmDuration, () {
      if (_disposed || !_armed) return;
      _armed = false;
      _armTimer = null;
      _notify();
    });
    if (notify) _notify();
  }

  void _disarm({bool notify = true}) {
    _armTimer?.cancel();
    _armTimer = null;
    if (_armed) {
      _armed = false;
      if (notify) _notify();
    }
  }

  void cancelArm() => _disarm();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _armTimer?.cancel();
    _armTimer = null;
    super.dispose();
  }
}

/// Download action button (`.btn.ib.dl`) with progress ring, green completed
/// state, and 3-second two-step red trash delete confirmation that keeps focus
/// intact across state transitions.
class EvDownloadButton extends StatefulWidget {
  const EvDownloadButton({
    super.key,
    required this.phase,
    this.progress = 0.0,
    this.sizeLabel,
    this.confirmDuration = const Duration(seconds: 3),
    this.onStartDownload,
    this.onDownloadingTap,
    this.onConfirmDelete,
    this.focusNode,
    this.onImage,
    this.previewFocused = false,
  });

  final EvDownloadPhase phase;

  /// Download progress in `[0.0, 1.0]` when [phase] is [EvDownloadPhase.downloading].
  final double progress;
  final String? sizeLabel;
  final Duration confirmDuration;
  final VoidCallback? onStartDownload;
  final VoidCallback? onDownloadingTap;
  final VoidCallback? onConfirmDelete;
  final FocusNode? focusNode;
  final bool? onImage;
  final bool previewFocused;

  static const Color activeGreen = Color(0xFF30D158);
  static const Color armedRed = Color(0xFFD84A3A);

  @override
  State<EvDownloadButton> createState() => _EvDownloadButtonState();
}

class _EvDownloadButtonState extends State<EvDownloadButton> {
  late final EvDownloadButtonMachine _machine = EvDownloadButtonMachine(
    basePhase: widget.phase,
    confirmDuration: widget.confirmDuration,
  );

  @override
  void didUpdateWidget(EvDownloadButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      _machine.setBasePhase(widget.phase);
    }
  }

  @override
  void dispose() {
    _machine.dispose();
    super.dispose();
  }

  void _handlePress() {
    _machine.press(
      onStartDownload: widget.onStartDownload,
      onDownloadingTap: widget.onDownloadingTap,
      onConfirmDelete: widget.onConfirmDelete,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);

    return ListenableBuilder(
      listenable: _machine,
      builder: (context, _) {
        final effectivePhase = widget.phase == EvDownloadPhase.armedDelete
            ? EvDownloadPhase.armedDelete
            : _machine.phase;
        final pct = (widget.progress.clamp(0.0, 1.0) * 100).round();
        final sizeSuffix =
            widget.sizeLabel != null ? ' · ${widget.sizeLabel}' : '';

        final tooltip = switch (effectivePhase) {
          EvDownloadPhase.idle => '下载',
          EvDownloadPhase.downloading => '下载中 $pct%',
          EvDownloadPhase.downloaded => '已下载 · 再按删除离线文件',
          EvDownloadPhase.armedDelete => '再按一次删除离线文件$sizeSuffix',
        };
        final semantic = switch (effectivePhase) {
          EvDownloadPhase.idle => '下载',
          EvDownloadPhase.downloading => '下载中 $pct%',
          EvDownloadPhase.downloaded => '已下载',
          EvDownloadPhase.armedDelete => '再按一次删除离线文件',
        };

        final hasAction = switch (effectivePhase) {
          EvDownloadPhase.idle => widget.onStartDownload != null,
          EvDownloadPhase.downloading => widget.onDownloadingTap != null,
          EvDownloadPhase.downloaded || EvDownloadPhase.armedDelete =>
            widget.onConfirmDelete != null,
        };

        return EvIconButton(
          tooltip: tooltip,
          semanticLabel: semantic,
          focusNode: widget.focusNode,
          onImage: widget.onImage,
          previewFocused: widget.previewFocused,
          backgroundColor:
              effectivePhase == EvDownloadPhase.armedDelete ? EvDownloadButton.armedRed : null,
          foregroundColor: switch (effectivePhase) {
            EvDownloadPhase.downloaded => EvDownloadButton.activeGreen,
            EvDownloadPhase.armedDelete => const Color(0xFFFFFFFF),
            EvDownloadPhase.idle || EvDownloadPhase.downloading => null,
          },
          iconSize: effectivePhase == EvDownloadPhase.downloading
              ? s.rem(0.875)
              : null,
          overlay: effectivePhase == EvDownloadPhase.downloading
              ? Padding(
                  padding: EdgeInsets.all(s.rem(0.1875)),
                  child: CustomPaint(
                    painter: _EvDownloadRingPainter(
                      progress: widget.progress.clamp(0.0, 1.0),
                      trackColor: t.fill3,
                      arcColor: EvDownloadButton.activeGreen,
                    ),
                  ),
                )
              : null,
          icon: effectivePhase == EvDownloadPhase.armedDelete ? null : EvIcons.download,
          iconBuilder: effectivePhase == EvDownloadPhase.armedDelete
              ? (_, color, size) => EvTrashGlyph(size: size, color: color)
              : null,
          onPressed: hasAction ? _handlePress : null,
        );
      },
    );
  }
}

class _EvDownloadRingPainter extends CustomPainter {
  const _EvDownloadRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  final double progress;
  final Color trackColor;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = math.max(2.0, size.shortestSide * 0.085);
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..color = arcColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_EvDownloadRingPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.arcColor != arcColor;
}
