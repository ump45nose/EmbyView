import 'package:flutter/widgets.dart';

import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';

@immutable
class PhoneUserProfile {
  const PhoneUserProfile({
    required this.id,
    required this.name,
    required this.colorSlot,
    this.locked = false,
  });

  final String id;
  final String name;
  final int colorSlot;
  final bool locked;
}

/// Immutable state for [PhoneUsersPage] ("谁在看").
@immutable
class PhoneUsersState {
  const PhoneUsersState({
    this.loading = false,
    this.profiles = const [],
    this.serverName = '家里的 Emby',
  });

  final bool loading;
  final List<PhoneUserProfile> profiles;
  final String serverName;
}

/// Phone profile picker page ("谁在看", default / loading).
class PhoneUsersPage extends StatelessWidget {
  const PhoneUsersPage({
    super.key,
    required this.state,
    this.onSelectProfile,
    this.onAddProfile,
    this.onSwitchServer,
  });

  final PhoneUsersState state;
  final ValueChanged<PhoneUserProfile>? onSelectProfile;
  final VoidCallback? onAddProfile;
  final VoidCallback? onSwitchServer;

  Color _profileColor(EvTheme theme, int slot) => switch (slot % 5) {
    0 => PhoneColors.chart1(theme),
    1 => PhoneColors.chart2(theme),
    2 => PhoneColors.chart3(theme),
    3 => PhoneColors.chart4(theme),
    _ => PhoneColors.chart5(theme),
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return ColoredBox(
      color: theme.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const PhoneAmbient(),
          Positioned(
            left: 0,
            right: 0,
            top: 140,
            child: Text(
              '谁在看',
              textAlign: TextAlign.center,
              style: PhoneText.title(theme),
            ),
          ),
          Positioned(
            left: 40,
            right: 40,
            top: 236,
            child: GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 36,
              crossAxisSpacing: 16,
              childAspectRatio: 0.85,
              children: state.loading
                  ? [
                      for (var i = 0; i < 4; i++)
                        const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PhoneSkeleton(width: 120, height: 120, borderRadius: 60),
                            SizedBox(height: 12),
                            PhoneSkeleton(width: 70, height: 18, borderRadius: 6),
                          ],
                        ),
                    ]
                  : [
                      for (final p in state.profiles)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelectProfile?.call(p),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 120,
                                height: 120,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    PhoneAvatar(
                                      profileId: p.id,
                                      size: 120,
                                      backgroundColor: _profileColor(theme, p.colorSlot),
                                    ),
                                    if (p.locked)
                                      const Positioned(
                                        right: 0,
                                        bottom: 4,
                                        child: PhoneGlass(
                                          width: 36,
                                          height: 36,
                                          borderRadius: 18,
                                          child: Center(
                                            child: EvIcon(
                                              EvIcons.lock,
                                              size: 18,
                                              active: false,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PhoneText.body(theme, size: 18, weight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onAddProfile,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 120,
                              height: 120,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: PhoneColors.input(theme),
                                  width: 1.5,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: EvIcon(
                                EvIcons.plus,
                                size: 34,
                                color: PhoneColors.mutedFg(theme),
                                active: false,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '添加',
                              style: PhoneText.meta(theme, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 44,
            child: Center(
              child: PhoneChip(
                label: state.serverName,
                height: 44,
                glass: true,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                leading: EvIcon(EvIcons.server, size: 20, color: theme.ink, active: false),
                trailing: EvIcon(EvIcons.shuffle, size: 18, color: theme.ink, active: false),
                onTap: onSwitchServer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
