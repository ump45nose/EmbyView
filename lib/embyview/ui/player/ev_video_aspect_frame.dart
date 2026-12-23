import 'package:flutter/widgets.dart';

/// Holds the video to a frame of [ratio] centred on the screen, or lets it take
/// the whole screen when null. The tree keeps one shape in every mode, so a
/// change resizes the native video view instead of rebuilding it.
class EvVideoAspectFrame extends StatelessWidget {
  const EvVideoAspectFrame({super.key, required this.ratio, required this.child});

  final double? ratio;
  final Widget child;

  /// Screens sold as 21:9 run from 2.33 to 2.4, so one that nearly matches takes
  /// the whole screen rather than showing slivers of black.
  static const _snap = 0.03;

  static Size frameSize(Size view, double? ratio) {
    if (ratio == null || view.isEmpty || (view.aspectRatio / ratio - 1).abs() < _snap) {
      return view;
    }
    return view.aspectRatio > ratio
        ? Size(view.height * ratio, view.height)
        : Size(view.width, view.width / ratio);
  }

  @override
  Widget build(BuildContext context) =>
      CustomSingleChildLayout(delegate: _FrameDelegate(ratio), child: child);
}

class _FrameDelegate extends SingleChildLayoutDelegate {
  const _FrameDelegate(this.ratio);

  final double? ratio;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(EvVideoAspectFrame.frameSize(constraints.biggest, ratio));

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset((size.width - childSize.width) / 2, (size.height - childSize.height) / 2);

  @override
  bool shouldRelayout(_FrameDelegate oldDelegate) => oldDelegate.ratio != ratio;
}
