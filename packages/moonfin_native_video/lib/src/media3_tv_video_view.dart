import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A layout-only video region for EmbyView TV. Media3 owns the real SurfaceView
/// and native bitmap subtitle layer in the Activity under the Flutter surface.
class Media3TvVideoView extends StatefulWidget {
  const Media3TvVideoView({super.key, required this.onAttached});

  final VoidCallback onAttached;

  @override
  State<Media3TvVideoView> createState() => _Media3TvVideoViewState();
}

class _Media3TvVideoViewState extends State<Media3TvVideoView> {
  static const _channel = MethodChannel('moonfin/media3_tv_surface');
  static int _nextId = 0;
  final int _id = ++_nextId;
  Rect? _lastRect;
  bool _attached = false;

  Future<void> _layout(Rect rect) async {
    if (!mounted || rect.isEmpty || rect == _lastRect) return;
    _lastRect = rect;
    await _channel.invokeMethod<void>('layout', {
      'id': _id,
      'left': rect.left.round(),
      'top': rect.top.round(),
      'width': rect.width.round(),
      'height': rect.height.round(),
    });
    if (mounted && !_attached) {
      _attached = true;
      widget.onAttached();
    }
  }

  @override
  Widget build(BuildContext context) => _VideoRegion(
    devicePixelRatio: View.of(context).devicePixelRatio,
    onLayout: (rect) => unawaited(_layout(rect)),
  );

  @override
  void dispose() {
    unawaited(_channel.invokeMethod<void>('detach', {'id': _id}));
    super.dispose();
  }
}

class _VideoRegion extends LeafRenderObjectWidget {
  const _VideoRegion({required this.devicePixelRatio, required this.onLayout});
  final double devicePixelRatio;
  final ValueChanged<Rect> onLayout;

  @override
  _RenderVideoRegion createRenderObject(BuildContext context) =>
      _RenderVideoRegion(devicePixelRatio, onLayout);

  @override
  void updateRenderObject(BuildContext context, _RenderVideoRegion renderObject) {
    renderObject
      ..devicePixelRatio = devicePixelRatio
      ..onLayout = onLayout;
    renderObject.markNeedsPaint();
  }
}

class _RenderVideoRegion extends RenderBox {
  _RenderVideoRegion(this.devicePixelRatio, this.onLayout);
  double devicePixelRatio;
  ValueChanged<Rect> onLayout;
  bool _scheduled = false;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!attached || !hasSize) return;
      // In particular AnimatedPositioned changes the mini-player's position
      // without necessarily changing its dimensions.
      final origin = localToGlobal(Offset.zero);
      final end = localToGlobal(size.bottomRight(Offset.zero));
      onLayout(Rect.fromLTRB(
        origin.dx * devicePixelRatio,
        origin.dy * devicePixelRatio,
        end.dx * devicePixelRatio,
        end.dy * devicePixelRatio,
      ));
    });
  }
}
