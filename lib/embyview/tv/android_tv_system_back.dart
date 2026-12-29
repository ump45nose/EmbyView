import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../entry.dart' show isEmbyViewRoutePath;
import '../ui/shell/ev_menu_channel.dart';

/// Keeps Android's system Back routed into the app on Android TV.
///
/// Since Android 13 the system asks up front whether the app handles Back. By
/// default Flutter answers from the [Navigator] stack, but the EmbyView shell
/// keeps detail, person, favorites and wall pages in its own stack, so the
/// answer on those pages was "no" and the system closed the activity without
/// ever delivering the key. The shell already decides every Back itself, down
/// to leaving the app from home, so on TV the answer is always "yes".
class AndroidTvSystemBackScope extends StatefulWidget {
  const AndroidTvSystemBackScope({
    super.key,
    required this.enabled,
    required this.child,
  });

  /// False keeps Flutter's default, which phones need for the Back gesture.
  final bool enabled;
  final Widget child;

  @override
  State<AndroidTvSystemBackScope> createState() =>
      _AndroidTvSystemBackScopeState();
}

class _AndroidTvSystemBackScopeState extends State<AndroidTvSystemBackScope>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _claimBack();
  }

  @override
  void didUpdateWidget(AndroidTvSystemBackScope old) {
    super.didUpdateWidget(old);
    if (widget.enabled && !old.enabled) _claimBack();
  }

  /// The engine outlives the activity, and a new activity starts unclaimed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _claimBack();
  }

  void _claimBack() {
    if (!widget.enabled) return;
    // No activity to tell yet; `resumed` follows once there is one.
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.detached) return;
    unawaited(SystemNavigator.setFrameworkHandlesBack(true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<NavigationNotification>(
        onNotification: (_) {
          if (!widget.enabled) return false;
          _claimBack();
          return true;
        },
        child: widget.child,
      );
}

/// Offers a system Back on the bottom route to the EmbyView page showing it.
///
/// A launcher card opens its item with nothing underneath and no shell to ask,
/// so there Back runs [goHome] instead of doing nothing.
void dispatchEmbyViewSystemBack(String path, {required VoidCallback goHome}) {
  final handled = EvMenuChannel.instance.dispatchAction(
    EvMenuAction.back,
    source: EvMenuActionSource.keyboard,
  );
  if (!handled && !isEmbyViewRoutePath(path)) goHome();
}
