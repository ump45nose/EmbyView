import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../contracts/services.dart';
import '../icons/ev_icons.dart';
import '../theme/ev_theme.dart';
import 'home/phone_home_page.dart';
import 'shell/phone_shell.dart';
import 'wall/phone_wall_page.dart';

/// Top-level phone host for EmbyView Android phone (and macOS forced phone mode).
/// Locks orientation to portrait while mounted and restores on dispose.
/// Stage 1 renders the phone shell with tab switching; Stage 2 connects shared logic.
class EvPhoneHost extends StatefulWidget {
  const EvPhoneHost({
    super.key,
    required this.services,
    this.initialRoute,
    this.child,
  });

  final EmbyViewServices services;
  final String? initialRoute;
  final Widget? child;

  @override
  State<EvPhoneHost> createState() => _EvPhoneHostState();
}

class _EvPhoneHostState extends State<EvPhoneHost> {
  PhoneTab _tab = PhoneTab.home;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  Widget _buildTabContent() {
    if (widget.child != null) return widget.child!;
    return switch (_tab) {
      PhoneTab.home => PhoneHomePage(
          state: const PhoneHomeState(loading: true, downloadBadge: 0),
          onSelectTab: (tab) => setState(() => _tab = tab),
        ),
      PhoneTab.library => PhoneWallPage(
          state: const PhoneWallState(
            title: '片库',
            icon: EvIcons.navMovie,
            countLabel: '',
            loading: true,
            downloadBadge: 0,
          ),
          onSelectTab: (tab) => setState(() => _tab = tab),
        ),
      PhoneTab.search || PhoneTab.downloads => PhoneShellScaffold(
          currentTab: _tab,
          onSelectTab: (tab) => setState(() => _tab = tab),
          downloadBadge: 0,
          body: const SizedBox.expand(),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return EvThemeScope(
      preferences: widget.services.preferences,
      child: KeyedSubtree(
        key: const Key('ev_phone_host'),
        child: _buildTabContent(),
      ),
    );
  }
}
