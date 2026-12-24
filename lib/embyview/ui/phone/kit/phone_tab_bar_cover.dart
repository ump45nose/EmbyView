import 'package:flutter/widgets.dart';

import 'phone_motion.dart';

/// Counts what currently needs the bottom of the screen for itself (an open
/// bottom sheet, a page without tabs) so the host's tab bar can step aside.
class PhoneTabBarCover extends ChangeNotifier {
  final Set<Object> _owners = {};
  bool _notifyScheduled = false, _disposed = false;

  bool get covered => _owners.isNotEmpty;

  void _set(Object owner, bool covering) {
    final before = covered;
    covering ? _owners.add(owner) : _owners.remove(owner);
    if (covered == before || _notifyScheduled) return;
    // Reported while pages build or unmount, when nothing may be rebuilt yet.
    _notifyScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Present when the host draws the tab bar itself, above all pages. Page
/// scaffolds then leave theirs out and only report when it must step aside.
class PhoneTabBarCoverScope extends InheritedWidget {
  const PhoneTabBarCoverScope({
    super.key,
    required this.cover,
    required super.child,
  });

  final PhoneTabBarCover cover;

  static PhoneTabBarCover? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PhoneTabBarCoverScope>()
      ?.cover;

  @override
  bool updateShouldNotify(PhoneTabBarCoverScope oldWidget) =>
      !identical(cover, oldWidget.cover);
}

/// Moves the host tab bar out of the way while [covering] is true and the
/// enclosing page is on screen. No-op without a host tab bar.
class PhoneTabBarCovering extends StatefulWidget {
  const PhoneTabBarCovering({
    super.key,
    required this.covering,
    required this.child,
  });

  final bool covering;
  final Widget child;

  @override
  State<PhoneTabBarCovering> createState() => _PhoneTabBarCoveringState();
}

class _PhoneTabBarCoveringState extends State<PhoneTabBarCovering> {
  PhoneTabBarCover? _cover;

  void _sync() {
    final next = PhoneTabBarCoverScope.maybeOf(context);
    if (!identical(next, _cover)) _cover?._set(this, false);
    _cover = next;
    final visible = context
            .dependOnInheritedWidgetOfExactType<PhoneRouteVisibility>()
            ?.visible ??
        true;
    next?._set(this, widget.covering && visible);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PhoneTabBarCovering oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _cover?._set(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
