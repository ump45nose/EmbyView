import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_edge_stop_group.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_pill.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// Action button descriptor for [EvTvStateBlock].
@immutable
class EvTvStateAction {
  const EvTvStateAction({
    required this.label,
    required this.onPressed,
    this.icon,
    this.key,
  });

  final String label;
  final VoidCallback onPressed;
  final EvIconData? icon;
  final Key? key;
}

enum _EvTvStateKind { loading, empty, error }

/// Unified loading / empty / error state block mirroring `.perr` and `.lempty`
/// in tv4.
///
/// In error state, autofocus lands on the retry button (`ev_tv_state_retry`).
class EvTvStateBlock extends StatelessWidget {
  const EvTvStateBlock.loading({
    super.key,
    String label = '正在加载…',
    this.maxWidthDu = 860.0,
  }) : _kind = _EvTvStateKind.loading,
       title = label,
       description = null,
       meta = null,
       icon = null,
       primaryAction = null,
       secondaryAction = null,
       autofocusPrimary = false;

  const EvTvStateBlock.empty({
    super.key,
    required this.title,
    required this.description,
    EvTvStateAction? action,
    this.icon = EvIcons.illEmpty,
    this.autofocusPrimary = true,
    this.maxWidthDu = 860.0,
  }) : _kind = _EvTvStateKind.empty,
       meta = null,
       primaryAction = action,
       secondaryAction = null;

  EvTvStateBlock.error({
    super.key,
    required EmbyViewFailure failure,
    required VoidCallback onRetry,
    String? title,
    String retryLabel = '立即重试',
    this.secondaryAction,
    this.icon = EvIcons.nowifi,
    this.autofocusPrimary = true,
    this.maxWidthDu = 920.0,
  }) : _kind = _EvTvStateKind.error,
       title = title ?? (failure.isRateLimited ? '播放受限' : '加载失败'),
       description = failure.reason,
       meta = _formatFailureMeta(failure),
       primaryAction = EvTvStateAction(
         key: const Key('ev_tv_state_retry'),
         label: retryLabel,
         icon: EvIcons.refresh,
         onPressed: onRetry,
       );

  final _EvTvStateKind _kind;
  final String title;
  final String? description;
  final String? meta;
  final EvIconData? icon;
  final EvTvStateAction? primaryAction;
  final EvTvStateAction? secondaryAction;
  final bool autofocusPrimary;
  final double maxWidthDu;

  static String? _formatFailureMeta(EmbyViewFailure failure) {
    final parts = <String>[
      if (failure.sourceLabel != null && failure.sourceLabel!.trim().isNotEmpty)
        failure.sourceLabel!.trim(),
      if (failure.httpStatus != null) '${failure.httpStatus}',
      if (failure.code != null && failure.code!.trim().isNotEmpty)
        failure.code!.trim(),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);

    if (_kind == _EvTvStateKind.loading) {
      return Center(
        child: Padding(
          padding: scale.safePadding,
          child: Column(
            key: const Key('ev_tv_state_loading'),
            mainAxisSize: MainAxisSize.min,
            children: [
              _EvTvLoadingSpinner(
                size: scale.dp(56),
                trackColor: theme.fill2,
                arcColor: tokens.accent,
                strokeWidth: math.max(3.0, scale.dp(4)),
              ),
              if (title.isNotEmpty) ...[
                SizedBox(height: scale.dp(20)),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.bodyStyle(
                    scale.type.body,
                    color: tokens.inkMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final actions = <EvTvStateAction>[
      ?primaryAction,
      ?secondaryAction,
    ];

    final rootKey = _kind == _EvTvStateKind.error
        ? const Key('ev_tv_state_error')
        : const Key('ev_tv_state_empty');

    return Center(
      child: Padding(
        padding: scale.safePadding,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: scale.dp(maxWidthDu)),
          child: Column(
            key: rootKey,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Container(
                  width: scale.dp(96),
                  height: scale.dp(96),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: theme.fill,
                    borderRadius: BorderRadius.circular(scale.dp(24)),
                    border: Border.all(
                      color: theme.line,
                      width: math.max(1.0, scale.dp(1)),
                    ),
                  ),
                  child: EvIcon(
                    icon!,
                    size: scale.dp(48),
                    color: _kind == _EvTvStateKind.error
                        ? tokens.accent
                        : tokens.inkMuted,
                  ),
                ),
                SizedBox(height: scale.dp(24)),
              ],
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.displayStyle(
                  scale.type.title,
                  color: tokens.ink,
                  height: 1.2,
                ),
              ),
              if (description != null && description!.isNotEmpty) ...[
                SizedBox(height: scale.dp(12)),
                Text(
                  description!,
                  textAlign: TextAlign.center,
                  style: theme.bodyStyle(
                    scale.type.body,
                    color: tokens.inkMuted,
                    height: 1.5,
                  ),
                ),
              ],
              if (meta != null && meta!.isNotEmpty) ...[
                SizedBox(height: scale.dp(10)),
                Text(
                  meta!,
                  textAlign: TextAlign.center,
                  style: theme
                      .bodyStyle(scale.type.aux, color: tokens.inkMuted)
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
              if (actions.isNotEmpty) ...[
                SizedBox(height: scale.dp(28)),
                EvTvEdgeStopGroup(
                  itemCount: actions.length,
                  spacingDu: 16.0,
                  itemBuilder: (_, i, node) {
                    final action = actions[i];
                    return EvTvPill(
                      key: action.key,
                      label: action.label,
                      icon: action.icon,
                      focusNode: node,
                      autofocus: autofocusPrimary && i == 0,
                      selected: i == 0,
                      onPressed: action.onPressed,
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EvTvLoadingSpinner extends StatefulWidget {
  const _EvTvLoadingSpinner({
    required this.size,
    required this.trackColor,
    required this.arcColor,
    required this.strokeWidth,
  });

  final double size;
  final Color trackColor;
  final Color arcColor;
  final double strokeWidth;

  @override
  State<_EvTvLoadingSpinner> createState() => _EvTvLoadingSpinnerState();
}

class _EvTvLoadingSpinnerState extends State<_EvTvLoadingSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _ctrl,
    builder: (_, _) => CustomPaint(
      size: Size.square(widget.size),
      painter: _SpinnerPainter(
        progress: _ctrl.value,
        trackColor: widget.trackColor,
        arcColor: widget.arcColor,
        strokeWidth: widget.strokeWidth,
      ),
    ),
  );
}

class _SpinnerPainter extends CustomPainter {
  const _SpinnerPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color trackColor;
  final Color arcColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final inset = rect.deflate(strokeWidth / 2);
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = trackColor;
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth
      ..color = arcColor;
    canvas.drawOval(inset, trackPaint);
    canvas.drawArc(inset, progress * math.pi * 2, math.pi * 0.72, false, arcPaint);
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.arcColor != arcColor ||
      old.strokeWidth != strokeWidth;
}
