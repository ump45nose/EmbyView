import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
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
    this.posterImage,
    this.progress,
    this.played = false,
    this.unwatchedDot = false,
  });

  final MediaCard card;
  final ImageProvider<Object>? posterImage;
  final double? progress;
  final bool played;
  final bool unwatchedDot;
}

/// Option inside the Library-tab zone switcher bottom sheet.
@immutable
class PhoneWallZoneOption {
  const PhoneWallZoneOption({
    required this.id,
    required this.name,
    required this.icon,
    required this.countLabel,
  });

  final String id;
  final String name;
  final EvIconData icon;
  final String countLabel;
}

/// Option for genre/decade chips inside [PhoneWallFilterSheetState].
@immutable
class PhoneWallFacetChip {
  const PhoneWallFacetChip({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;
}

/// Filter sheet state for [PhoneWallPage].
@immutable
class PhoneWallFilterSheetState {
  const PhoneWallFilterSheetState({
    this.sort = WallSort.title,
    this.descending = false,
    this.watchFilter = WatchFilter.all,
    this.genres = const [],
    this.selectedGenreId,
    this.decades = const [],
    this.selectedDecadeId,
    this.resultCount = 0,
    this.unit = '部',
  });

  final WallSort sort;
  final bool descending;
  final WatchFilter watchFilter;
  final List<PhoneWallFacetChip> genres;
  final String? selectedGenreId;
  final List<PhoneWallFacetChip> decades;
  final String? selectedDecadeId;
  final int resultCount;
  final String unit;
}

PhoneWallItem? _emptyItemAt(int _) => null;

/// Immutable state for [PhoneWallPage], using lazy [itemCount] + [itemAt]
/// so large Emby libraries paginate cleanly without holding the full list.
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
    this.itemCount = 0,
    this.itemAt = _emptyItemAt,
    this.hasPageErrorAt,
    this.emptySummary,
    this.activeLetter = 'D',
    this.availableLetters,
    this.showAzRail = true,
    this.showBack = true,
    this.canSwitchZone = false,
    this.filterSheet,
    this.zoneSheetOptions,
    this.selectedZoneId,
    this.downloadBadge = 2,
  });

  /// Convenience constructor from an eager list (used by preview fixtures & tests).
  factory PhoneWallState.fromList({
    required String title,
    required EvIconData icon,
    required String countLabel,
    bool loading = false,
    String? errorTitle,
    String? errorDetails,
    List<PhoneWallChip> chips = const [],
    List<PhoneWallItem> items = const [],
    String? emptySummary,
    String? activeLetter = 'D',
    bool showAzRail = true,
    bool showBack = true,
    bool canSwitchZone = false,
    PhoneWallFilterSheetState? filterSheet,
    List<PhoneWallZoneOption>? zoneSheetOptions,
    String? selectedZoneId,
    int downloadBadge = 2,
  }) => PhoneWallState(
    title: title,
    icon: icon,
    countLabel: countLabel,
    loading: loading,
    errorTitle: errorTitle,
    errorDetails: errorDetails,
    chips: chips,
    itemCount: items.length,
    itemAt: (i) => i >= 0 && i < items.length ? items[i] : null,
    emptySummary: emptySummary,
    activeLetter: activeLetter,
    showAzRail: showAzRail,
    showBack: showBack,
    canSwitchZone: canSwitchZone,
    filterSheet: filterSheet,
    zoneSheetOptions: zoneSheetOptions,
    selectedZoneId: selectedZoneId,
    downloadBadge: downloadBadge,
  );

  final String title;
  final EvIconData icon;
  final String countLabel;
  final bool loading;
  final String? errorTitle;
  final String? errorDetails;
  final List<PhoneWallChip> chips;
  final int itemCount;
  final PhoneWallItem? Function(int index) itemAt;
  final bool Function(int index)? hasPageErrorAt;
  final String? emptySummary;
  final String? activeLetter;
  final Set<String>? availableLetters;
  final bool showAzRail;
  final bool showBack;
  final bool canSwitchZone;
  final PhoneWallFilterSheetState? filterSheet;
  final List<PhoneWallZoneOption>? zoneSheetOptions;
  final String? selectedZoneId;
  final int downloadBadge;

  bool get showingError => errorTitle != null;
  bool get showingEmpty => !loading && !showingError && itemCount == 0;
  bool get hasOverlay => filterSheet != null || zoneSheetOptions != null;
}

/// Phone poster wall page (3-column lazy grid + A–Z rail + sort/filter & zone sheets).
class PhoneWallPage extends StatelessWidget {
  const PhoneWallPage({
    super.key,
    required this.state,
    this.scrollController,
    this.onBack,
    this.onTapTitle,
    this.onOpenSort,
    this.onOpenFilter,
    this.onSelectChip,
    this.onSelectLetter,
    this.onTapItem,
    this.onRetryIndex,
    this.onVisibleRangeChanged,
    this.onClearFilters,
    this.onRetry,
    this.onDismissFilter,
    this.onSelectSort,
    this.onToggleSortOrder,
    this.onSelectWatchFilter,
    this.onSelectGenre,
    this.onSelectDecade,
    this.onResetFilter,
    this.onApplyFilter,
    this.onDismissZoneSheet,
    this.onSelectZoneOption,
    this.onSelectTabId,
    this.activeTabId,
    this.showTopBar,
  });

  final PhoneWallState state;
  final ScrollController? scrollController;
  final VoidCallback? onBack;
  final VoidCallback? onTapTitle;
  final VoidCallback? onOpenSort;
  final VoidCallback? onOpenFilter;
  final ValueChanged<String>? onSelectChip;
  final ValueChanged<String>? onSelectLetter;
  final ValueChanged<MediaCard>? onTapItem;
  final ValueChanged<int>? onRetryIndex;
  final void Function(int firstIndex, int lastIndex)? onVisibleRangeChanged;
  final VoidCallback? onClearFilters;
  final VoidCallback? onRetry;
  final VoidCallback? onDismissFilter;
  final ValueChanged<WallSort>? onSelectSort;
  final VoidCallback? onToggleSortOrder;
  final ValueChanged<WatchFilter>? onSelectWatchFilter;
  final ValueChanged<String?>? onSelectGenre;
  final ValueChanged<String?>? onSelectDecade;
  final VoidCallback? onResetFilter;
  final VoidCallback? onApplyFilter;
  final VoidCallback? onDismissZoneSheet;
  final ValueChanged<String>? onSelectZoneOption;
  final ValueChanged<String>? onSelectTabId;
  final String? activeTabId;
  final bool? showTopBar;

  static const _letters = 'ABCDEFGHJKLMNOPQRSTWXYZ#';

  @override
  Widget build(BuildContext context) {
    final isTopLevel = !state.showBack;
    final showTabBar = isTopLevel && !state.hasOverlay;
    final resolvedShowTopBar = showTopBar ?? isTopLevel;
    final hasGrid = !state.loading && !state.showingError && !state.showingEmpty;

    Widget? overlay;
    if (state.filterSheet != null) {
      overlay = PhoneBottomSheetOverlay(
        onDismiss: onDismissFilter,
        child: _WallFilterSheetContent(
          sheet: state.filterSheet!,
          onSelectSort: onSelectSort,
          onToggleSortOrder: onToggleSortOrder,
          onSelectWatchFilter: onSelectWatchFilter,
          onSelectGenre: onSelectGenre,
          onSelectDecade: onSelectDecade,
          onReset: onResetFilter,
          onApply: onApplyFilter,
        ),
      );
    } else if (state.zoneSheetOptions != null) {
      overlay = PhoneBottomSheetOverlay(
        onDismiss: onDismissZoneSheet,
        child: _WallZoneSheetContent(
          options: state.zoneSheetOptions!,
          selectedId: state.selectedZoneId,
          onSelect: onSelectZoneOption,
        ),
      );
    }

    return PhoneShellScaffold(
      activeTabId: activeTabId,
      onSelectTabId: onSelectTabId,
      showTabBar: showTabBar,
      showTopBar: resolvedShowTopBar,
      bottomFadeHeight: (showTabBar && hasGrid) ? 108 : 0,
      overlay: overlay,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _WallHeader(
            state: state,
            onBack: onBack,
            onTapTitle: onTapTitle,
            onOpenSort: onOpenSort,
            onOpenFilter: onOpenFilter,
          ),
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
                  return withPhoneComponentScale(
                    context,
                    EvChip(
                      label: chip.removable ? '${chip.label} ×' : chip.label,
                      count: chip.count,
                      selected: chip.selected,
                      onPressed: () => onSelectChip?.call(chip.id),
                    ),
                  );
                },
              ),
            ),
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final tileWidth = (constraints.maxWidth - 20) / 3;
                  final rowExtent = tileWidth * 1.5 + 14;
                  final dpr = MediaQuery.devicePixelRatioOf(context);
                  final physWidth = math.max(120, (tileWidth * dpr).round());
                  return NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (onVisibleRangeChanged != null && rowExtent > 0) {
                        final firstRow = math.max(0, (n.metrics.pixels / rowExtent).floor());
                        final lastRow = ((n.metrics.pixels + n.metrics.viewportDimension) / rowExtent).ceil();
                        final first = math.min(state.itemCount - 1, firstRow * 3);
                        final last = math.min(state.itemCount - 1, lastRow * 3 + 2);
                        if (first <= last) {
                          onVisibleRangeChanged!(first, last);
                        }
                      }
                      return false;
                    },
                    child: GridView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 10,
                        childAspectRatio: 2 / 3,
                      ),
                      itemCount: state.itemCount,
                      itemBuilder: (context, index) {
                        final item = state.itemAt(index);
                        if (item != null) {
                          return PhonePoster(
                            image: item.posterImage ??
                                resolveArtworkImage(
                                  item.card.art.poster,
                                  physicalWidth: physWidth,
                                ),
                            fallbackTitle: item.card.art.poster.fallbackTitle.isNotEmpty
                                ? item.card.art.poster.fallbackTitle
                                : item.card.title,
                            fallbackColor: item.card.art.poster.fallbackColor,
                            progress: item.progress,
                            played: item.played,
                            unwatchedDot: item.unwatchedDot,
                            onTap: () => onTapItem?.call(item.card),
                          );
                        }
                        if (state.hasPageErrorAt?.call(index) == true) {
                          return _PageErrorPosterCell(
                            onRetry: () => onRetryIndex?.call(index),
                          );
                        }
                        return PhoneSkeleton(
                          height: tileWidth * 1.5,
                          borderRadius: PhoneMetrics.posterRadius(EvTheme.of(context)),
                        );
                      },
                    ),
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
                  availableLetters: state.availableLetters,
                  onSelect: onSelectLetter,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _PageErrorPosterCell extends StatelessWidget {
  const _PageErrorPosterCell({this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onRetry,
      child: Container(
        decoration: BoxDecoration(
          color: PhoneColors.muted(theme),
          borderRadius: BorderRadius.circular(PhoneMetrics.posterRadius(theme)),
          border: Border.all(color: theme.line, width: 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            EvIcon(
              EvIcons.refresh,
              size: 20,
              color: PhoneColors.mutedFg(theme),
              active: false,
            ),
            const SizedBox(height: 6),
            Text('重试', style: PhoneText.meta(theme, size: 14)),
          ],
        ),
      ),
    );
  }
}

class _WallHeader extends StatelessWidget {
  const _WallHeader({
    required this.state,
    this.onBack,
    this.onTapTitle,
    this.onOpenSort,
    this.onOpenFilter,
  });

  final PhoneWallState state;
  final VoidCallback? onBack;
  final VoidCallback? onTapTitle;
  final VoidCallback? onOpenSort;
  final VoidCallback? onOpenFilter;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final titleRow = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: PhoneZoneIcon(state.icon, size: 32, color: theme.ink),
        ),
        Flexible(
          child: Text(
            state.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PhoneText.title(theme),
          ),
        ),
        if (state.canSwitchZone) ...[
          const SizedBox(width: 6),
          EvIcon(
            EvIcons.down,
            size: 18,
            color: PhoneColors.mutedFg(theme),
            active: false,
          ),
        ],
        if (state.countLabel.isNotEmpty) ...[
          const SizedBox(width: 10),
          Text(
            state.countLabel,
            style: PhoneText.meta(theme, size: 15),
          ),
        ],
      ],
    );

    return Stack(
      children: [
        if (state.showBack)
          Positioned(
            left: PhoneMetrics.topBarPaddingHorizontal,
            right: PhoneMetrics.topBarPaddingHorizontal,
            top: PhoneMetrics.topBarPaddingTop,
            child: Row(
              children: [
                EvIconButton(
                  icon: EvIcons.left,
                  size: PhoneMetrics.iconBtnSize,
                  iconSize: 22,
                  semanticLabel: '返回',
                  onPressed: onBack,
                ),
                const Spacer(),
                EvIconButton(
                  icon: EvIcons.sortud,
                  size: PhoneMetrics.iconBtnSize,
                  iconSize: 22,
                  semanticLabel: '排序',
                  onPressed: onOpenSort,
                ),
                const SizedBox(width: 10),
                EvIconButton(
                  icon: EvIcons.funnel,
                  size: PhoneMetrics.iconBtnSize,
                  iconSize: 22,
                  semanticLabel: '筛选',
                  onPressed: onOpenFilter,
                ),
              ],
            ),
          ),
        Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: state.showBack ? 98 : 106,
          child: Row(
            children: [
              Expanded(
                child: state.canSwitchZone
                    ? GestureDetector(
                        key: const Key('ev_phone_wall_zone_trigger'),
                        behavior: HitTestBehavior.opaque,
                        onTap: onTapTitle,
                        child: titleRow,
                      )
                    : titleRow,
              ),
              if (!state.showBack) ...[
                const SizedBox(width: 10),
                EvIconButton(
                  icon: EvIcons.sortud,
                  size: 40,
                  iconSize: 20,
                  semanticLabel: '排序',
                  onPressed: onOpenSort,
                ),
                const SizedBox(width: 8),
                EvIconButton(
                  icon: EvIcons.funnel,
                  size: 40,
                  iconSize: 20,
                  semanticLabel: '筛选',
                  onPressed: onOpenFilter,
                ),
              ],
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
    this.availableLetters,
    this.onSelect,
  });

  final String letters;
  final String? activeLetter;
  final Set<String>? availableLetters;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < letters.length; i++)
          Builder(
            builder: (_) {
              final ch = letters[i];
              final isActive = ch == activeLetter;
              final available = availableLetters == null || availableLetters!.contains(ch);
              return GestureDetector(
                key: Key('ev_phone_wall_az_$ch'),
                behavior: HitTestBehavior.opaque,
                onTap: available ? () => onSelect?.call(ch) : null,
                child: Opacity(
                  opacity: available ? 1.0 : 0.35,
                  child: Container(
                    width: 22,
                    height: 21,
                    alignment: Alignment.center,
                    decoration: isActive
                        ? BoxDecoration(
                            color: theme.ink,
                            borderRadius: BorderRadius.circular(11),
                          )
                        : null,
                    child: Text(
                      ch,
                      style: PhoneText.body(
                        theme,
                        size: 14,
                        weight: FontWeight.w600,
                        color: isActive ? theme.bg : PhoneColors.mutedFg(theme),
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _WallZoneSheetContent extends StatelessWidget {
  const _WallZoneSheetContent({
    required this.options,
    required this.selectedId,
    this.onSelect,
  });

  final List<PhoneWallZoneOption> options;
  final String? selectedId;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('分区', style: PhoneText.listHead(theme)),
        const SizedBox(height: 12),
        PhoneListCard(
          margin: EdgeInsets.zero,
          children: [
            for (final opt in options)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect?.call(opt.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      PhoneZoneIcon(opt.icon, size: 22, color: theme.ink),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          opt.name,
                          style: PhoneText.body(
                            theme,
                            size: 16,
                            weight: opt.id == selectedId ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                      Text(opt.countLabel, style: PhoneText.meta(theme, size: 15)),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 20,
                        child: opt.id == selectedId
                            ? EvIcon(EvIcons.check, size: 18, color: theme.ink, active: false)
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _WallFilterSheetContent extends StatelessWidget {
  const _WallFilterSheetContent({
    required this.sheet,
    this.onSelectSort,
    this.onToggleSortOrder,
    this.onSelectWatchFilter,
    this.onSelectGenre,
    this.onSelectDecade,
    this.onReset,
    this.onApply,
  });

  final PhoneWallFilterSheetState sheet;
  final ValueChanged<WallSort>? onSelectSort;
  final VoidCallback? onToggleSortOrder;
  final ValueChanged<WatchFilter>? onSelectWatchFilter;
  final ValueChanged<String?>? onSelectGenre;
  final ValueChanged<String?>? onSelectDecade;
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
                onChanged: onSelectSort,
              ),
            ),
            const SizedBox(width: 10),
            EvIconButton(
              icon: sheet.descending ? EvIcons.down : EvIcons.arrowUp,
              size: PhoneMetrics.iconBtnSize,
              iconSize: 20,
              semanticLabel: sheet.descending ? '倒序' : '正序',
              onPressed: onToggleSortOrder,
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
              withPhoneComponentScale(
                context,
                EvChip(
                  label: label,
                  selected: sheet.watchFilter == wf,
                  onPressed: () => onSelectWatchFilter?.call(wf),
                ),
              ),
          ],
        ),
        if (sheet.genres.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text('类型', style: PhoneText.listHead(theme)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final genre in sheet.genres.take(12))
                withPhoneComponentScale(
                  context,
                  EvChip(
                    label: genre.label,
                    selected: sheet.selectedGenreId == genre.id,
                    onPressed: () => onSelectGenre?.call(
                      sheet.selectedGenreId == genre.id ? null : genre.id,
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (sheet.decades.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text('年代', style: PhoneText.listHead(theme)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final decade in sheet.decades)
                withPhoneComponentScale(
                  context,
                  EvChip(
                    label: decade.label,
                    selected: sheet.selectedDecadeId == decade.id,
                    onPressed: () => onSelectDecade?.call(
                      sheet.selectedDecadeId == decade.id ? null : decade.id,
                    ),
                  ),
                ),
            ],
          ),
        ],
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
                label: '显示 ${sheet.resultCount} ${sheet.unit}',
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
