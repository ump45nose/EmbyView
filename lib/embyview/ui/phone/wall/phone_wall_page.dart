import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

/// Quick filter chip shown under the wall header.
@immutable
class PhoneWallChip {
  const PhoneWallChip({
    required this.id,
    required this.label,
    this.count,
    this.selected = false,
    this.removable = false,
  });

  final String id;
  final String label;
  final String? count;
  final bool selected;
  final bool removable;
}

/// Poster entry in the phone wall grid.
@immutable
class PhoneWallItem {
  const PhoneWallItem({
    required this.card,
    this.progress,
    this.played = false,
    this.unwatchedDot = false,
  });

  final MediaCard card;
  final double? progress;
  final bool played;
  final bool unwatchedDot;
}

/// Filter sheet state for [PhoneWallPage].
@immutable
class PhoneWallFilterSheetState {
  const PhoneWallFilterSheetState({
    this.sort = WallSort.added,
    this.descending = true,
    this.watchFilter = WatchFilter.unplayed,
    this.genres = const ['动作', '科幻', '剧情', '犯罪', '喜剧', '冒险', '惊悚', '爱情', '动画'],
    this.selectedGenre = '科幻',
    this.decades = const ['2020s', '2010s', '2000s', '更早'],
    this.selectedDecade,
    this.resultCount = 48,
  });

  final WallSort sort;
  final bool descending;
  final WatchFilter watchFilter;
  final List<String> genres;
  final String? selectedGenre;
  final List<String> decades;
  final String? selectedDecade;
  final int resultCount;
}

/// Immutable state for [PhoneWallPage], aligned with shared `WallState`.
@immutable
class PhoneWallState {
  const PhoneWallState({
    required this.title,
    required this.icon,
    required this.countLabel,
    this.loading = false,
    this.errorTitle,
    this.errorDetails,
    this.chips = const [],
    this.items = const [],
    this.emptySummary,
    this.activeLetter = 'D',
    this.showAzRail = true,
    this.filterSheet,
    this.downloadBadge = 2,
  });

  final String title;
  final EvIconData icon;
  final String countLabel;
  final bool loading;
  final String? errorTitle;
  final String? errorDetails;
  final List<PhoneWallChip> chips;
  final List<PhoneWallItem> items;
  final String? emptySummary;
  final String? activeLetter;
  final bool showAzRail;
  final PhoneWallFilterSheetState? filterSheet;
  final int downloadBadge;

  bool get showingError => errorTitle != null;
  bool get showingEmpty => !loading && !showingError && items.isEmpty;
}

/// Phone poster wall page (3-column grid + A–Z rail + sort/filter sheet).
class PhoneWallPage extends StatelessWidget {
  const PhoneWallPage({
    super.key,
    required this.state,
    this.onBack,
    this.onOpenSort,
    this.onOpenFilter,
    this.onSelectChip,
    this.onSelectLetter,
    this.onTapItem,
    this.onClearFilters,
    this.onRetry,
    this.onDismissFilter,
    this.onResetFilter,
    this.onApplyFilter,
    this.onSelectTab,
  });

  final PhoneWallState state;
  final VoidCallback? onBack;
  final VoidCallback? onOpenSort;
  final VoidCallback? onOpenFilter;
  final ValueChanged<String>? onSelectChip;
  final ValueChanged<String>? onSelectLetter;
  final ValueChanged<MediaCard>? onTapItem;
  final VoidCallback? onClearFilters;
  final VoidCallback? onRetry;
  final VoidCallback? onDismissFilter;
  final VoidCallback? onResetFilter;
  final VoidCallback? onApplyFilter;
  final ValueChanged<PhoneTab>? onSelectTab;

  static const _letters = 'ABCDEFGHJKLMNOPQRSTWXYZ#';

  @override
  Widget build(BuildContext context) {
    final showTabBar = state.filterSheet == null;
    final hasGrid = !state.loading && !state.showingError && !state.showingEmpty;

    return PhoneShellScaffold(
      currentTab: PhoneTab.library,
      onSelectTab: onSelectTab,
      downloadBadge: state.downloadBadge,
      showTabBar: showTabBar,
      bottomFadeHeight: hasGrid ? 70 : 0,
      overlay: state.filterSheet != null
          ? PhoneBottomSheetOverlay(
              onDismiss: onDismissFilter,
              child: _WallFilterSheetContent(
                sheet: state.filterSheet!,
                onReset: onResetFilter,
                onApply: onApplyFilter,
              ),
            )
          : null,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Header (back, sortud, funnel + icon/title/count)
          _WallHeader(
            state: state,
            onBack: onBack,
            onOpenSort: onOpenSort,
            onOpenFilter: onOpenFilter,
          ),
          // Filter chips (shown in default, loading, empty)
          if (state.loading)
            const Positioned(
              left: PhoneMetrics.pagePadding,
              top: 152,
              child: Row(
                children: [
                  PhoneSkeleton(width: 92, height: 36, borderRadius: 18),
                  SizedBox(width: 8),
                  PhoneSkeleton(width: 82, height: 36, borderRadius: 18),
                  SizedBox(width: 8),
                  PhoneSkeleton(width: 82, height: 36, borderRadius: 18),
                ],
              ),
            )
          else if (!state.showingError && state.chips.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              top: 152,
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: PhoneMetrics.pagePadding, right: 16),
                itemCount: state.chips.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final chip = state.chips[index];
                  return PhoneChip(
                    label: chip.label,
                    count: chip.count,
                    selected: chip.selected,
                    trailing: chip.removable
                        ? EvIcon(
                            EvIcons.x,
                            size: 16,
                            color: chip.selected
                                ? EvTheme.of(context).bg
                                : EvTheme.of(context).ink,
                            active: false,
                          )
                        : null,
                    onTap: () => onSelectChip?.call(chip.id),
                  );
                },
              ),
            ),
          // Main body
          if (state.loading)
            Positioned(
              left: PhoneMetrics.pagePadding,
              right: 36,
              top: 206,
              bottom: 0,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 10,
                  childAspectRatio: 2 / 3,
                ),
                itemCount: 12,
                itemBuilder: (_, _) => const PhoneSkeleton(height: 156, borderRadius: 10),
              ),
            )
          else if (state.showingError)
            Positioned(
              left: 0,
              right: 0,
              top: 270,
              child: PhoneEmptyState(
                illustration: EvIcons.illPlug,
                illustrationSize: 96,
                title: state.errorTitle,
                message: state.errorDetails,
                actions: [
                  PhoneButton(
                    label: '重试',
                    icon: EvIcons.refresh,
                    style: PhoneButtonStyle.primary,
                    onTap: onRetry,
                  ),
                ],
              ),
            )
          else if (state.showingEmpty)
            Positioned(
              left: 0,
              right: 0,
              top: 290,
              child: PhoneEmptyState(
                illustration: EvIcons.illEmpty,
                illustrationSize: 96,
                title: '没有符合的片子',
                message: state.emptySummary,
                actions: [
                  PhoneButton(
                    label: '清除筛选',
                    icon: EvIcons.x,
                    iconSize: 18,
                    style: PhoneButtonStyle.ghost,
                    onTap: onClearFilters,
                  ),
                ],
              ),
            )
          else ...[
            Positioned(
              left: PhoneMetrics.pagePadding,
              right: 36,
              top: 206,
              bottom: 0,
              child: GridView.builder(
                padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 10,
                  childAspectRatio: 2 / 3,
                ),
                itemCount: state.items.length,
                itemBuilder: (context, index) {
                  final item = state.items[index];
                  return PhonePoster(
                    image: resolveArtworkImage(item.card.art.poster),
                    progress: item.progress,
                    played: item.played,
                    unwatchedDot: item.unwatchedDot,
                    onTap: () => onTapItem?.call(item.card),
                  );
                },
              ),
            ),
            if (state.showAzRail)
              Positioned(
                right: 4,
                top: 200,
                width: 28,
                child: _AzRail(
                  letters: _letters,
                  activeLetter: state.activeLetter,
                  onSelect: onSelectLetter,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _WallHeader extends StatelessWidget {
  const _WallHeader({
    required this.state,
    this.onBack,
    this.onOpenSort,
    this.onOpenFilter,
  });

  final PhoneWallState state;
  final VoidCallback? onBack;
  final VoidCallback? onOpenSort;
  final VoidCallback? onOpenFilter;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Stack(
      children: [
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          right: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: Row(
            children: [
              PhoneIconButton(
                icon: EvIcons.left,
                semanticLabel: '返回',
                onTap: onBack,
              ),
              const Spacer(),
              PhoneIconButton(
                icon: EvIcons.sortud,
                semanticLabel: '排序',
                onTap: onOpenSort,
              ),
              const SizedBox(width: 10),
              PhoneIconButton(
                icon: EvIcons.funnel,
                semanticLabel: '筛选',
                onTap: onOpenFilter,
              ),
            ],
          ),
        ),
        Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: 98,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: PhoneZoneIcon(state.icon, size: 32, color: theme.ink),
              ),
              Text(state.title, style: PhoneText.title(theme)),
              const SizedBox(width: 10),
              Text(
                state.countLabel,
                style: PhoneText.meta(theme, size: 15),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AzRail extends StatelessWidget {
  const _AzRail({
    required this.letters,
    required this.activeLetter,
    this.onSelect,
  });

  final String letters;
  final String? activeLetter;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < letters.length; i++)
          GestureDetector(
            onTap: () => onSelect?.call(letters[i]),
            child: Container(
              width: 22,
              height: 21,
              alignment: Alignment.center,
              decoration: letters[i] == activeLetter
                  ? BoxDecoration(
                      color: theme.ink,
                      borderRadius: BorderRadius.circular(11),
                    )
                  : null,
              child: Text(
                letters[i],
                style: PhoneText.body(
                  theme,
                  size: 14,
                  weight: FontWeight.w600,
                  color: letters[i] == activeLetter
                      ? theme.bg
                      : PhoneColors.mutedFg(theme),
                  height: 1.0,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _WallFilterSheetContent extends StatelessWidget {
  const _WallFilterSheetContent({
    required this.sheet,
    this.onReset,
    this.onApply,
  });

  final PhoneWallFilterSheetState sheet;
  final VoidCallback? onReset;
  final VoidCallback? onApply;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('排序', style: PhoneText.listHead(theme)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: PhoneSegmented<WallSort>(
                items: const [
                  (WallSort.title, '片名'),
                  (WallSort.added, '添加'),
                  (WallSort.score, '评分'),
                  (WallSort.year, '年份'),
                ],
                selected: sheet.sort,
                onChanged: (_) {},
              ),
            ),
            const SizedBox(width: 10),
            PhoneIconButton(
              icon: sheet.descending ? EvIcons.down : EvIcons.arrowUp,
              iconSize: 20,
              glass: false,
              semanticLabel: sheet.descending ? '倒序' : '正序',
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text('状态', style: PhoneText.listHead(theme)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (wf, label) in const [
              (WatchFilter.all, '全部'),
              (WatchFilter.unplayed, '未看'),
              (WatchFilter.played, '看过'),
              (WatchFilter.favorite, '收藏'),
            ])
              PhoneChip(label: label, selected: sheet.watchFilter == wf),
          ],
        ),
        const SizedBox(height: 22),
        Text('类型', style: PhoneText.listHead(theme)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final genre in sheet.genres)
              PhoneChip(label: genre, selected: sheet.selectedGenre == genre),
          ],
        ),
        const SizedBox(height: 22),
        Text('年代', style: PhoneText.listHead(theme)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final decade in sheet.decades)
              PhoneChip(label: decade, selected: sheet.selectedDecade == decade),
          ],
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            PhoneButton(
              label: '重置',
              style: PhoneButtonStyle.ghost,
              onTap: onReset,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PhoneButton(
                label: '显示 ${sheet.resultCount} 部',
                style: PhoneButtonStyle.primary,
                expand: true,
                onTap: onApply,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
