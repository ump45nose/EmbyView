import 'package:flutter/widgets.dart';

/// [AnimatedSwitcher.layoutBuilder] for full pages: the leaving page fades out
/// underneath, without pointer or remote focus.
///
/// Every page keeps the same wrappers and its key while entering and leaving.
/// Wrapping only the leaving one would make Flutter rebuild that page from
/// scratch, so it would load again and claim the entry focus of the new page.
Widget evSwitchLayers(Widget? current, List<Widget> previous) {
  Widget layer(Widget page, {required bool leaving}) => IgnorePointer(
    key: page.key,
    ignoring: leaving,
    child: ExcludeFocus(excluding: leaving, child: page),
  );
  return Stack(
    fit: StackFit.expand,
    children: [
      for (final page in previous) layer(page, leaving: true),
      if (current != null) layer(current, leaving: false),
    ],
  );
}
