import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';

/// Shows [title] when a logo is slow to load, so the space is not left blank.
///
/// The wait keeps the text from flashing before a logo that arrives normally.
class EvLateTitle extends StatefulWidget {
  const EvLateTitle({super.key, required this.title});

  static const Duration wait = Duration(milliseconds: 700);

  /// An [Image.frameBuilder] that stands in for a logo still loading.
  static ImageFrameBuilder standIn(Widget Function() title) =>
      (_, child, frame, _) => frame == null ? EvLateTitle(title: title()) : child;

  final Widget title;

  @override
  State<EvLateTitle> createState() => _EvLateTitleState();
}

class _EvLateTitleState extends State<EvLateTitle> with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: EvLateTitle.wait + EvDurations.medium,
  )..forward();
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _reveal,
    curve: Interval(
      EvLateTitle.wait.inMilliseconds / _reveal.duration!.inMilliseconds,
      1.0,
    ),
  );

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _opacity, child: widget.title);
}
