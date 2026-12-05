import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

@immutable
class PhonePersonRoleChip {
  const PhonePersonRoleChip({
    required this.id,
    required this.label,
    required this.count,
    this.selected = false,
  });

  final String id;
  final String label;
  final String count;
  final bool selected;
}

/// Immutable state for [PhonePersonPage].
@immutable
class PhonePersonState {
  const PhonePersonState({
    required this.name,
    required this.metaLine,
    this.portrait,
    this.roleChips = const [],
    this.works = const [],
    this.singleWorkHint,
    this.downloadBadge = 2,
  });

  final String name;
  final String metaLine;
  final ImageProvider<Object>? portrait;
  final List<PhonePersonRoleChip> roleChips;
  final List<MediaCard> works;
  final String? singleWorkHint;
  final int downloadBadge;
}

/// Phone person detail page (with portrait or no-photo placeholder).
class PhonePersonPage extends StatelessWidget {
  const PhonePersonPage({
    super.key,
    required this.state,
    this.onBack,
    this.onSelectRole,
    this.onTapWork,
    this.onSelectTab,
  });

  final PhonePersonState state;
  final VoidCallback? onBack;
  final ValueChanged<String>? onSelectRole;
  final ValueChanged<MediaCard>? onTapWork;
  final ValueChanged<PhoneTab>? onSelectTab;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.cardRadius(theme);

    return PhoneShellScaffold(
      currentTab: PhoneTab.library,
      onSelectTab: onSelectTab,
      downloadBadge: state.downloadBadge,
      bottomFadeHeight: 80,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (state.portrait != null)
            PhoneAmbientImage(image: state.portrait, top: -40, height: 560, opacity: 0.55)
          else
            const PhoneAmbient(),
          SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 304,
                  child: Stack(
                    children: [
                      Positioned(
                        left: PhoneMetrics.topBarPaddingHorizontal,
                        top: PhoneMetrics.topBarPaddingTop,
                        child: PhoneIconButton(
                          icon: EvIcons.left,
                          semanticLabel: '返回',
                          onTap: onBack,
                        ),
                      ),
                      Positioned(
                        left: PhoneMetrics.pagePadding,
                        top: 100,
                        width: 120,
                        height: 180,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(r),
                          child: Container(
                            color: PhoneColors.muted(theme),
                            alignment: Alignment.center,
                            child: state.portrait != null
                                ? Image(
                                    image: state.portrait!,
                                    width: 120,
                                    height: 180,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => EvIcon(
                                      EvIcons.user,
                                      size: 56,
                                      color: PhoneColors.mutedFg(theme),
                                      active: false,
                                    ),
                                  )
                                : EvIcon(
                                    EvIcons.user,
                                    size: 56,
                                    color: PhoneColors.mutedFg(theme),
                                    active: false,
                                  ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 156,
                        right: PhoneMetrics.pagePadding,
                        top: 150,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.name,
                              style: PhoneText.title(theme, size: 26),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              state.metaLine,
                              style: PhoneText.meta(theme, size: 15),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Role chips
                if (state.roleChips.isNotEmpty)
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(left: PhoneMetrics.pagePadding, right: 16),
                      itemCount: state.roleChips.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final chip = state.roleChips[index];
                        return PhoneChip(
                          label: chip.label,
                          count: chip.count,
                          selected: chip.selected,
                          onTap: () => onSelectRole?.call(chip.id),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 18),
                // 3-column works grid
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 10,
                      childAspectRatio: 2 / 3,
                    ),
                    itemCount: state.works.length,
                    itemBuilder: (context, index) {
                      final work = state.works[index];
                      return PhonePoster(
                        image: resolveArtworkImage(work.art.poster),
                        onTap: () => onTapWork?.call(work),
                      );
                    },
                  ),
                ),
                if (state.singleWorkHint != null) ...[
                  const SizedBox(height: 36),
                  Center(
                    child: Text(
                      state.singleWorkHint!,
                      style: PhoneText.meta(theme, size: 15),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
