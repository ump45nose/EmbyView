import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';

/// Lets a mouse move a horizontal row by wheel or by dragging it.
///
/// For rows with nothing to scroll vertically around them, such as the player's
/// drawers; a shelf on a page leaves the wheel to the page.
class EvRailScroll extends StatefulWidget {
  const EvRailScroll({super.key, required this.builder});

  /// Builds the row, which must scroll with the given controller.
  final Widget Function(BuildContext context, ScrollController controller) builder;

  @override
  State<EvRailScroll> createState() => _EvRailScrollState();
}

class _EvRailScrollState extends State<EvRailScroll> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    final d = event.scrollDelta;
    if (d.dy.abs() <= d.dx.abs()) return;
    // A row that takes the event itself, as with Shift held, registers first.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_controller.hasClients) _controller.position.pointerScroll(d.dy);
    });
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return Listener(
      onPointerSignal: _onSignal,
      child: ScrollConfiguration(
        behavior: behavior.copyWith(
          scrollbars: false,
          dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
        ),
        child: Builder(builder: (context) => widget.builder(context, _controller)),
      ),
    );
  }
}

/// Item of a horizontal row that brings itself into view when focused.
class EvRailItem extends StatelessWidget {
  const EvRailItem({super.key, required this.child});

  final Widget child;

  /// Whether focus left the row's edge while it still scrolls for an earlier
  /// key, as when an arrow is held down.
  static bool _outrun(BuildContext context) {
    final position = Scrollable.of(context).position;
    final item = context.findRenderObject();
    if (item == null || !position.isScrollingNotifier.value) return false;
    final viewport = RenderAbstractViewport.of(item);
    return position.pixels > viewport.getOffsetToReveal(item, 0).offset ||
        position.pixels < viewport.getOffsetToReveal(item, 1).offset;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      if (!focused) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: _outrun(context) ? Duration.zero : EvDurations.normal,
        curve: EvCurves.out,
      );
    },
    child: child,
  );
}
