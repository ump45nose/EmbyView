import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';
import 'phone_wall_mapping.dart';

/// Applied filter chip shown under the wall header when filters are active.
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

/// Poster entry in the phone wall grid (poster + 2-line caption: title + year/rating).
@immutable
class PhoneWallItem {
  const PhoneWallItem({
    required this.card,
    this.posterImage,
    this.subline = '',
    this.progress,
    this.played = false,
    this.unwatchedDot = false,
  });

  final MediaCard card;
  final ImageProvider<Object>? posterImage;
  final String subline;
  final double? progress;
  final bool played;
  final bool unwatchedDot;
}

/// Option inside the zone switcher bottom sheet.
@immutable
class PhoneWallZoneOption {
  const PhoneWallZoneOption({
    required this.id,
    required this.name,
    required this.icon,
    this.countLabel = '',
  });

  final String id;
  final String name;
  final EvIconData icon;
  final String countLabel;
}

/// Option for genre/year chips inside [PhoneWallFilterSheetState].
@immutable
class PhoneWallFacetChip {
  const PhoneWallFacetChip({
    required this.id,
    required this.label,
    this.count,
  });

  final String id;
  final String label;
  final int? count;
}

/// Option for quality/audio chips inside [PhoneWallFilterSheetState].
@immutable
class PhoneWallTechChip {
  const PhoneWallTechChip({
    required this.value,
    required this.label,
    this.count,
  });

  final TechFilter value;
  final String label;
  final int? count;
}

/// Sort bottom drawer state for [PhoneWallPage].
@immutable
class PhoneWallSortSheetState {
  const PhoneWallSortSheetState({
    this.sort = WallSort.title,
    this.descending = false,
  });

  final WallSort sort;
  final bool descending;
}

/// Filter bottom drawer state for [PhoneWallPage].
@immutable
class PhoneWallFilterSheetState {
  const PhoneWallFilterSheetState({
    this.sort = WallSort.title,
    this.descending = false,
    this.watchFilter = WatchFilter.all,
    this.watchCounts = const {},
    this.genres = const [],
    this.selectedGenreId,
    this.decades = const [],
    this.selectedDecadeId,
    this.technologies = const [],
    this.selectedTechnology,
    this.resultCount = 0,
    this.unit = '部',
  });

  final WallSort sort;
  final bool descending;
  final WatchFilter watchFilter;
  final Map<WatchFilter, int> watchCounts;
  final List<PhoneWallFacetChip> genres;
  final String? selectedGenreId;
  final List<PhoneWallFacetChip> decades;
  final String? selectedDecadeId;
  final List<PhoneWallTechChip> technologies;
  final TechFilter? selectedTechnology;
  final int resultCount;
  final String unit;
}

PhoneWallItem? _emptyItemAt(int _) => null;

/// Extra vertical height below each 2:3 poster for the 2-line caption (title + year/rating).
const double phoneWallCaptionHeight = 46.0;

/// Immutable state for [PhoneWallPage], using lazy [itemCount] + [itemAt]
/// so large Emby libraries paginate cleanly without holding the full list.
@immutable
class PhoneWallState {
  const PhoneWallState({
    required this.title,
    required this.icon,
    this.countLabel = '',
    this.sort = WallSort.title,
    this.sortDescending = false,
    this.activeFilterCount = 0,
    this.loading = false,
    this.errorTitle,
    this.errorDetails,
    this.chips = const [],
    this.itemCount = 0,
    this.itemAt = _emptyItemAt,
    this.hasPageErrorAt,
    this.emptySummary,
    this.activeLetter = 'A',
    this.availableLetters,
    this.showAzRail = true,
    this.showBack = true,
    this.canSwitchZone = false,
    this.sortSheet,
    this.filterSheet,
    this.zoneSheetOptions,
    this.selectedZoneId,
    this.downloadBadge = 0,
    this.people = const [],
    this.peopleLoading = false,
    this.showsPeople = false,
    this.emptyTitle,
    this.peopleError,
  });

  /// Convenience constructor from an eager list (used by preview fixtures & tests).
  factory PhoneWallState.fromList({
    required String title,
    required EvIconData icon,
    String countLabel = '',
    WallSort sort = WallSort.title,
    bool sortDescending = false,
    int activeFilterCount = 0,
    bool loading = false,
    String? errorTitle,
    String? errorDetails,
    List<PhoneWallChip> chips = const [],
    List<PhoneWallItem> items = const [],
    String? emptySummary,
    String? activeLetter = 'A',
    bool showAzRail = true,
    bool showBack = true,
    bool canSwitchZone = false,
    PhoneWallSortSheetState? sortSheet,
    PhoneWallFilterSheetState? filterSheet,
    List<PhoneWallZoneOption>? zoneSheetOptions,
    String? selectedZoneId,
    int downloadBadge = 0,
  }) => PhoneWallState(
    title: title,
    icon: icon,
    countLabel: countLabel,
    sort: sort,
    sortDescending: sortDescending,
    activeFilterCount: activeFilterCount,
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
    sortSheet: sortSheet,
    filterSheet: filterSheet,
    zoneSheetOptions: zoneSheetOptions,
    selectedZoneId: selectedZoneId,
    downloadBadge: downloadBadge,
  );

  final String title;
  final EvIconData icon;
  final String countLabel;
  final WallSort sort;
  final bool sortDescending;
  final int activeFilterCount;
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
  final PhoneWallSortSheetState? sortSheet;
  final PhoneWallFilterSheetState? filterSheet;
  final List<PhoneWallZoneOption>? zoneSheetOptions;
  final String? selectedZoneId;
  final int downloadBadge;

  /// Favorite actors and directors shown above the grid.
  final List<PersonCredit> people;
  final bool peopleLoading;
  final bool showsPeople;
  final String? peopleError;

  /// Replaces the generic empty title and drops the hint below it.
  final String? emptyTitle;

  bool get showingError => errorTitle != null;
  bool get showingEmpty => !loading && !showingError && itemCount == 0;
  bool get hasActiveFilters => activeFilterCount > 0 || chips.isNotEmpty;
  bool get hasOverlay =>
      sortSheet != null || filterSheet != null || zoneSheetOptions != null;
}

/// Phone poster wall page:
/// - Sticky title + Sort/Filter pill toolbar below the top bar (no item count)
/// - Applied filter chips only when filters are active (no default chip bar)
/// - 3-column lazy poster grid with 2-line captions (title + year or rating)
/// - Always-visible A–Z rail when sorted by title
/// - Full-width bottom drawers for Sort and Filter covering the bottom tab bar
class PhoneWallPage extends StatefulWidget {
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
    this.onOpenPerson,
    this.onRetryPeople,
    this.onClearFilters,
    this.onRetry,
    this.onDismissSort,
    this.onDismissFilter,
    this.onSelectSort,
    this.onToggleSortOrder,
    this.onSelectWatchFilter,
    this.onSelectGenre,
    this.onSelectDecade,
    this.onSelectTechnology,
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
  final ValueChanged<PersonCredit>? onOpenPerson;
  final VoidCallback? onRetryPeople;
  final VoidCallback? onClearFilters;
  final VoidCallback? onRetry;
  final VoidCallback? onDismissSort;
  final VoidCallback? onDismissFilter;
  final ValueChanged<WallSort>? onSelectSort;
  final VoidCallback? onToggleSortOrder;
  final ValueChanged<WatchFilter>? onSelectWatchFilter;
  final ValueChanged<String?>? onSelectGenre;
  final ValueChanged<String?>? onSelectDecade;
  final ValueChanged<TechFilter?>? onSelectTechnology;
  final VoidCallback? onResetFilter;
  final VoidCallback? onApplyFilter;
  final VoidCallback? onDismissZoneSheet;
  final ValueChanged<String>? onSelectZoneOption;
  final ValueChanged<String>? onSelectTabId;
  final String? activeTabId;
  final bool? showTopBar;

  static const _lettersAsc = '#ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const _lettersDesc = 'ZYXWVUTSRQPONMLKJIHGFEDCBA#';

  @override
  State<PhoneWallPage> createState() => _PhoneWallPageState();
}

class _PhoneWallPageState extends State<PhoneWallPage> {
  bool _scrolled = false;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = EvTheme.of(context);
    final isTopLevel = !state.showBack;
    final showTabBar = isTopLevel;
    final resolvedShowTopBar = widget.showTopBar ?? isTopLevel;
    final hasGrid = !state.loading && !state.showingError && !state.showingEmpty;

    final topInset = MediaQuery.paddingOf(context).top;
    final barTop = topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop;
    final headerTop = resolvedShowTopBar ? barTop + 66.0 : barTop;
    const headerHeight = 52.0;
    final hasChips = !state.loading && !state.showingError && state.chips.isNotEmpty;
    final chipsTop = headerTop + headerHeight + 8.0;
    final contentTop = hasChips
        ? chipsTop + 52.0
        // The portraits sit 8 px below the 44 px toolbar buttons.
        : headerTop + headerHeight + (state.showsPeople ? 0.0 : 10.0);

    final peopleRow = state.showsPeople
        ? EvFavoritePeopleRow(
            key: const Key('ev_phone_wall_people'),
            people: state.people,
            loading: state.peopleLoading,
            onOpen: widget.onOpenPerson,
          )
        : null;
    final peopleHeight = state.showsPeople
        ? EvFavoritePeopleMetrics.of(context, people: state.people).height
        : 0.0;

    Widget? sheetContent;
    VoidCallback? sheetDismiss;
    if (state.sortSheet != null) {
      sheetDismiss = widget.onDismissSort;
      sheetContent = _WallSortSheetContent(
        sheet: state.sortSheet!,
        onSelectSort: widget.onSelectSort,
        onToggleSortOrder: widget.onToggleSortOrder,
      );
    } else if (state.filterSheet != null) {
      sheetDismiss = widget.onDismissFilter;
      sheetContent = _WallFilterSheetContent(
        sheet: state.filterSheet!,
        onSelectWatchFilter: widget.onSelectWatchFilter,
        onSelectGenre: widget.onSelectGenre,
        onSelectDecade: widget.onSelectDecade,
        onSelectTechnology: widget.onSelectTechnology,
        onReset: widget.onResetFilter,
        onApply: widget.onApplyFilter,
      );
    } else if (state.zoneSheetOptions != null) {
      sheetDismiss = widget.onDismissZoneSheet;
      sheetContent = _WallZoneSheetContent(
        options: state.zoneSheetOptions!,
        selectedId: state.selectedZoneId,
        onSelect: widget.onSelectZoneOption,
      );
    }
    final overlay = PhoneBottomSheetHost(
      onDismiss: sheetDismiss,
      child: sheetContent,
    );

    final letters = state.sortDescending
        ? PhoneWallPage._lettersDesc
        : PhoneWallPage._lettersAsc;

    return PhoneShellScaffold(
      activeTabId: widget.activeTabId,
      onSelectTabId: widget.onSelectTabId,
      showTabBar: showTabBar,
      showTopBar: resolvedShowTopBar,
      bottomFadeHeight: (showTabBar && hasGrid) ? 108 : 0,
      overlay: overlay,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (state.loading)
            Positioned(
              left: 0,
              right: 34,
              top: contentTop,
              bottom: 0,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final tileWidth = math.max(60.0, (constraints.maxWidth - PhoneMetrics.pagePadding - 20) / 3);
                  final posterHeight = tileWidth * 1.5;
                  final grid = GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(
                      left: PhoneMetrics.pagePadding,
                      bottom: PhoneMetrics.tabBarClearance,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 10,
                      mainAxisExtent: posterHeight + phoneWallCaptionHeight,
                    ),
                    itemCount: 12,
                    itemBuilder: (_, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PhoneSkeleton(
                          height: posterHeight,
                          borderRadius: PhoneMetrics.posterRadius(theme),
                        ),
                        const SizedBox(height: 6),
                        const PhoneSkeleton(width: 76, height: 14, borderRadius: 4),
                        const SizedBox(height: 6),
                        const PhoneSkeleton(width: 40, height: 12, borderRadius: 4),
                      ],
                    ),
                  );
                  if (peopleRow == null) return grid;
                  return Column(children: [peopleRow, Expanded(child: grid)]);
                },
              ),
            )
          else if (state.showingError)
            Positioned(
              left: 24,
              right: 24,
              top: contentTop + 72,
              child: Column(
                key: const Key('ev_phone_wall_error'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    state.errorTitle ?? '加载海报墙失败，请重试',
                    textAlign: TextAlign.center,
                    style: PhoneText.title(theme, size: 22),
                  ),
                  if (state.errorDetails != null &&
                      state.errorDetails!.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      state.errorDetails!,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.meta(theme, size: 14),
                    ),
                  ],
                  const SizedBox(height: 20),
                  PhoneButton(
                    key: const Key('ev_phone_wall_retry'),
                    label: '重试',
                    style: PhoneButtonStyle.secondary,
                    onTap: widget.onRetry,
                  ),
                ],
              ),
            )
          else if (state.showingEmpty) ...[
            if (peopleRow != null)
              Positioned(
                left: 0,
                right: PhoneMetrics.pagePadding,
                top: contentTop,
                child: peopleRow,
              ),
            Positioned(
              left: 24,
              right: 24,
              top: contentTop + 68 + peopleHeight,
              child: Column(
                key: const Key('ev_phone_wall_empty'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvIcon(
                    state.hasActiveFilters ? EvIcons.search : EvIcons.film,
                    size: 44,
                    color: PhoneColors.mutedFg(theme),
                    active: false,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    state.emptyTitle ??
                        (state.hasActiveFilters
                            ? '没有符合条件的${state.title}'
                            : '暂无${state.title}'),
                    textAlign: TextAlign.center,
                    style: PhoneText.title(theme, size: 22),
                  ),
                  if (state.emptyTitle == null) ...[
                    const SizedBox(height: 8),
                    Text(
                      state.hasActiveFilters
                          ? '试试放宽筛选条件'
                          : '片库里还没有可显示的条目',
                      textAlign: TextAlign.center,
                      style: PhoneText.meta(theme, size: 15),
                    ),
                  ],
                  if (state.hasActiveFilters) ...[
                    const SizedBox(height: 22),
                    PhoneButton(
                      key: const Key('ev_phone_wall_clear_filters'),
                      label: '清除全部筛选',
                      style: PhoneButtonStyle.secondary,
                      onTap: widget.onClearFilters,
                    ),
                  ],
                ],
              ),
            ),
          ] else ...[
            Positioned(
              left: 0,
              right: state.showAzRail ? 34 : PhoneMetrics.pagePadding,
              top: contentTop,
              bottom: 0,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final tileWidth = math.max(60.0, (constraints.maxWidth - PhoneMetrics.pagePadding - 20) / 3);
                  final posterHeight = tileWidth * 1.5;
                  final cellExtent = posterHeight + phoneWallCaptionHeight;
                  final rowExtent = cellExtent + 14;
                  final dpr = MediaQuery.devicePixelRatioOf(context);
                  final physWidth = math.max(120, (tileWidth * dpr).round());
                  return NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      // The people row scrolls sideways inside this one.
                      if (n.metrics.axis != Axis.vertical) return false;
                      final nextScrolled = n.metrics.pixels > 12;
                      if (nextScrolled != _scrolled) {
                        setState(() => _scrolled = nextScrolled);
                      }
                      if (widget.onVisibleRangeChanged != null && rowExtent > 0) {
                        final top = n.metrics.pixels - peopleHeight;
                        final firstRow = math.max(0, (top / rowExtent).floor());
                        final lastRow = math.max(
                          0,
                          ((top + n.metrics.viewportDimension) / rowExtent).ceil(),
                        );
                        final first = math.min(state.itemCount - 1, firstRow * 3);
                        final last = math.min(state.itemCount - 1, lastRow * 3 + 2);
                        if (first <= last) {
                          widget.onVisibleRangeChanged!(first, last);
                        }
                      }
                      return false;
                    },
                    child: CustomScrollView(
                      controller: widget.scrollController,
                      slivers: [
                        if (peopleRow != null)
                          SliverToBoxAdapter(child: peopleRow),
                        SliverPadding(
                          padding: const EdgeInsets.only(
                            left: PhoneMetrics.pagePadding,
                            bottom: PhoneMetrics.tabBarClearance,
                          ),
                          sliver: SliverGrid.builder(
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 14,
                              crossAxisSpacing: 10,
                              mainAxisExtent: cellExtent,
                            ),
                            itemCount: state.itemCount,
                            itemBuilder: (context, index) {
                              final item = state.itemAt(index);
                              if (item != null) {
                                return _WallPosterCell(
                                  item: item,
                                  posterWidth: physWidth,
                                  posterHeight: posterHeight,
                                  onTap: () => widget.onTapItem?.call(item.card),
                                );
                              }
                              if (state.hasPageErrorAt?.call(index) == true) {
                                return _PageErrorPosterCell(
                                  onRetry: () => widget.onRetryIndex?.call(index),
                                );
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  PhoneSkeleton(
                                    height: posterHeight,
                                    borderRadius: PhoneMetrics.posterRadius(theme),
                                  ),
                                  const SizedBox(height: 6),
                                  const PhoneSkeleton(width: 72, height: 14, borderRadius: 4),
                                  const SizedBox(height: 4),
                                  const PhoneSkeleton(width: 36, height: 12, borderRadius: 4),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (state.showAzRail)
              Positioned(
                right: 4,
                top: contentTop + 4,
                bottom: PhoneMetrics.tabBarClearance,
                width: 26,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: _AzRail(
                      letters: letters,
                      activeLetter: state.activeLetter,
                      availableLetters: state.availableLetters,
                      onSelect: widget.onSelectLetter,
                    ),
                  ),
                ),
              ),
          ],
          if (state.peopleError != null && !state.showingError)
            Positioned(
              left: 20,
              right: 20,
              bottom: PhoneMetrics.tabBarClearance,
              child: Center(
                child: PhoneNoticePill(
                  key: const Key('ev_phone_wall_people_error'),
                  message: state.peopleError!,
                  tone: PhoneNoticeTone.warning,
                  icon: EvIcons.alert,
                  actionLabel: '重试',
                  onAction: widget.onRetryPeople,
                ),
              ),
            ),
          // Sticky header bar (solid bg + subtle bottom fade when scrolled > 12px)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: IgnorePointer(
              ignoring: false,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: _scrolled ? const [0.0, 0.86, 1.0] : const [0.0, 1.0, 1.0],
                    colors: [
                      theme.bg,
                      theme.bg,
                      _scrolled ? theme.bg.withValues(alpha: 0.0) : theme.bg,
                    ],
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    PhoneMetrics.pagePadding,
                    headerTop,
                    PhoneMetrics.pagePadding,
                    _scrolled ? 14 : 6,
                  ),
                  child: _WallToolbarRow(
                    state: state,
                    onBack: widget.onBack,
                    onTapTitle: widget.onTapTitle,
                    onOpenSort: widget.onOpenSort,
                    onOpenFilter: widget.onOpenFilter,
                  ),
                ),
              ),
            ),
          ),
          // Applied filter chips row (only visible when filters are active)
          if (hasChips)
            Positioned(
              left: 0,
              right: 0,
              top: chipsTop,
              height: 44,
              child: ListView.separated(
                key: const Key('ev_phone_wall_applied_chips'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: PhoneMetrics.pagePadding,
                ),
                itemCount: state.chips.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final chip = state.chips[index];
                  return EvChip(
                    key: Key('ev_phone_wall_chip_${chip.id}'),
                    label: chip.removable ? '${chip.label} ×' : chip.label,
                    count: chip.count,
                    selected: chip.selected,
                    onPressed: () => widget.onSelectChip?.call(chip.id),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _WallPosterCell extends StatelessWidget {
  const _WallPosterCell({
    required this.item,
    required this.posterWidth,
    required this.posterHeight,
    required this.onTap,
  });

  final PhoneWallItem item;
  final int posterWidth;
  final double posterHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: posterHeight,
            width: double.infinity,
            child: PhonePoster(
              image: item.posterImage ??
                  resolveArtworkImage(
                    item.card.art.poster,
                    physicalWidth: posterWidth,
                  ),
              fallbackTitle: item.card.art.poster.fallbackTitle.isNotEmpty
                  ? item.card.art.poster.fallbackTitle
                  : item.card.title,
              fallbackColor: item.card.art.poster.fallbackColor,
              progress: item.progress,
              played: item.played,
              unwatchedDot: item.unwatchedDot,
              statusCard: item.card,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.card.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PhoneText.body(
              theme,
              size: 14,
              weight: FontWeight.w500,
              color: theme.ink,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            item.subline,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PhoneText.meta(
              theme,
              size: 14,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _WallToolbarRow extends StatelessWidget {
  const _WallToolbarRow({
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

  EvIconData _sortIcon(WallSort sort) => switch (sort) {
    WallSort.title => EvIcons.sortTitle,
    WallSort.added => EvIcons.clock,
    WallSort.year => EvIcons.calendar,
    WallSort.score => EvIcons.ratingStar,
    WallSort.random => EvIcons.shuffle,
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pillBg = theme.isPaper
        ? theme.fill2
        : const Color.fromRGBO(255, 255, 255, 0.06);
    final pillBorder = theme.line;
    final badgeBg = theme.isPaper
        ? const Color(0xFFC6613F)
        : const Color(0xFFD6A85A);
    final badgeFg = theme.isPaper ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D);

    final titleWidget = Text(
      state.title,
      key: const Key('ev_phone_wall_title'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: PhoneText.title(theme, size: 22),
    );

    return SizedBox(
      height: 44,
      child: Row(
        children: [
          if (state.showBack) ...[
            PhoneBackButton(
              key: const Key('ev_phone_wall_back'),
              onPressed: onBack,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: state.canSwitchZone
                ? GestureDetector(
                    key: const Key('ev_phone_wall_zone_trigger'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onTapTitle,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: titleWidget),
                        const SizedBox(width: 4),
                        EvIcon(
                          EvIcons.down,
                          size: 18,
                          color: PhoneColors.mutedFg(theme),
                          active: false,
                        ),
                      ],
                    ),
                  )
                : titleWidget,
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: '排序',
            child: GestureDetector(
              key: const Key('ev_phone_wall_sort_btn'),
              behavior: HitTestBehavior.opaque,
              onTap: onOpenSort,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: pillBorder, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvIcon(
                      _sortIcon(state.sort),
                      size: 16,
                      color: theme.ink,
                      active: false,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      phoneWallSortLabel(state.sort),
                      style: PhoneText.body(
                        theme,
                        size: 14,
                        weight: FontWeight.w500,
                      ),
                    ),
                    if (state.sort != WallSort.random) ...[
                      const SizedBox(width: 4),
                      EvIcon(
                        state.sortDescending
                            ? EvIcons.arrowDown
                            : EvIcons.arrowUp,
                        size: 14,
                        color: PhoneColors.mutedFg(theme),
                        active: false,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: '筛选',
            child: GestureDetector(
              key: const Key('ev_phone_wall_filter_btn'),
              behavior: HitTestBehavior.opaque,
              onTap: onOpenFilter,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: pillBorder, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvIcon(
                      EvIcons.filter,
                      size: 16,
                      color: theme.ink,
                      active: false,
                      forcePaper: theme.isPaper ? false : null,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '筛选',
                      style: PhoneText.body(
                        theme,
                        size: 14,
                        weight: FontWeight.w500,
                      ),
                    ),
                    if (state.activeFilterCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: const Key('ev_phone_wall_filter_badge'),
                        constraints: const BoxConstraints(minWidth: 20),
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${state.activeFilterCount}',
                          style: PhoneText.body(
                            theme,
                            size: 14,
                            weight: FontWeight.w700,
                            color: badgeFg,
                            height: 1.0,
                            tabular: true,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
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
    final activeBg = theme.isPaper ? const Color(0xFFC6613F) : theme.ink;
    final activeFg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.bg;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < letters.length; i++)
          Builder(
            builder: (_) {
              final ch = letters[i];
              final isActive = ch == activeLetter;
              final available =
                  availableLetters == null || availableLetters!.contains(ch);
              return GestureDetector(
                key: Key('ev_phone_wall_az_$ch'),
                behavior: HitTestBehavior.opaque,
                onTap: available ? () => onSelect?.call(ch) : null,
                child: Opacity(
                  opacity: available ? 1.0 : 0.32,
                  child: Container(
                    width: 22,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: isActive
                        ? BoxDecoration(
                            color: activeBg,
                            borderRadius: BorderRadius.circular(10),
                          )
                        : null,
                    child: Text(
                      ch,
                      style: PhoneText.body(
                        theme,
                        size: 14,
                        weight: FontWeight.w600,
                        color: isActive ? activeFg : PhoneColors.mutedFg(theme),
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

class _WallSortSheetContent extends StatelessWidget {
  const _WallSortSheetContent({
    required this.sheet,
    this.onSelectSort,
    this.onToggleSortOrder,
  });

  final PhoneWallSortSheetState sheet;
  final ValueChanged<WallSort>? onSelectSort;
  final VoidCallback? onToggleSortOrder;

  static const _options = <(WallSort, String, EvIconData)>[
    (WallSort.title, '标题', EvIcons.sortTitle),
    (WallSort.added, '最近添加', EvIcons.clock),
    (WallSort.year, '年份', EvIcons.calendar),
    (WallSort.score, '评分', EvIcons.ratingStar),
    (WallSort.random, '随机', EvIcons.shuffle),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final activeBg = theme.isPaper
        ? theme.fill2
        : const Color.fromRGBO(255, 255, 255, 0.10);
    return Column(
      key: const Key('ev_phone_wall_sort_sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (sort, label, icon) in _options)
          Builder(
            builder: (_) {
              final selected = sheet.sort == sort;
              return GestureDetector(
                key: Key('ev_phone_wall_sort_opt_${sort.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (selected && sort != WallSort.random) {
                    onToggleSortOrder?.call();
                  } else {
                    onSelectSort?.call(sort);
                  }
                },
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: selected ? activeBg : const Color(0x00000000),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      EvIcon(
                        icon,
                        size: 20,
                        color: theme.ink,
                        active: selected,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          label,
                          style: PhoneText.body(
                            theme,
                            size: 16,
                            weight: selected ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (selected && sort != WallSort.random)
                        Container(
                          key: const Key('ev_phone_wall_sort_dir'),
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: theme.isPaper
                                ? theme.fill3
                                : const Color.fromRGBO(255, 255, 255, 0.14),
                          ),
                          alignment: Alignment.center,
                          child: EvIcon(
                            sheet.descending
                                ? EvIcons.arrowDown
                                : EvIcons.arrowUp,
                            size: 16,
                            color: theme.ink,
                            active: false,
                          ),
                        ),
                    ],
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
                            weight: opt.id == selectedId
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 20,
                        child: opt.id == selectedId
                            ? EvIcon(
                                EvIcons.check,
                                size: 18,
                                color: theme.ink,
                                active: false,
                              )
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
    this.onSelectWatchFilter,
    this.onSelectGenre,
    this.onSelectDecade,
    this.onSelectTechnology,
    this.onReset,
    this.onApply,
  });

  final PhoneWallFilterSheetState sheet;
  final ValueChanged<WatchFilter>? onSelectWatchFilter;
  final ValueChanged<String?>? onSelectGenre;
  final ValueChanged<String?>? onSelectDecade;
  final ValueChanged<TechFilter?>? onSelectTechnology;
  final VoidCallback? onReset;
  final VoidCallback? onApply;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final maxBodyHeight = MediaQuery.sizeOf(context).height * 0.62;
    final applyBg = theme.isPaper ? const Color(0xFFC6613F) : theme.indBg;
    final applyFg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.indFg;

    Widget sectionTitle(EvIconData icon, String title) => Row(
      children: [
        EvIcon(icon, size: 16, color: PhoneColors.mutedFg(theme), active: false),
        const SizedBox(width: 8),
        Text(
          title,
          style: PhoneText.meta(theme, size: 14),
        ),
      ],
    );

    return Column(
      key: const Key('ev_phone_wall_filter_sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxBodyHeight),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionTitle(EvIcons.grid, '观看状态'),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (wf, label) in const [
                      (WatchFilter.all, '全部'),
                      (WatchFilter.unplayed, '未看'),
                      (WatchFilter.played, '已看'),
                      (WatchFilter.favorite, '收藏'),
                    ])
                      EvChip(
                        key: Key('ev_phone_wall_filter_watch_${wf.name}'),
                        label: label,
                        count: sheet.watchCounts[wf],
                        selected: sheet.watchFilter == wf,
                        onPressed: () => onSelectWatchFilter?.call(wf),
                      ),
                  ],
                ),
                if (sheet.genres.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  sectionTitle(EvIcons.tag, '类型'),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final genre in sheet.genres.take(15))
                        EvChip(
                          key: Key('ev_phone_wall_filter_genre_${genre.id}'),
                          label: genre.label,
                          count: genre.count,
                          selected: sheet.selectedGenreId == genre.id,
                          onPressed: () => onSelectGenre?.call(
                            sheet.selectedGenreId == genre.id ? null : genre.id,
                          ),
                        ),
                    ],
                  ),
                ],
                if (sheet.decades.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  sectionTitle(EvIcons.calendar, '年份'),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final decade in sheet.decades)
                        EvChip(
                          key: Key('ev_phone_wall_filter_year_${decade.id}'),
                          label: decade.label,
                          count: decade.count,
                          selected: sheet.selectedDecadeId == decade.id,
                          onPressed: () => onSelectDecade?.call(
                            sheet.selectedDecadeId == decade.id
                                ? null
                                : decade.id,
                          ),
                        ),
                    ],
                  ),
                ],
                if (sheet.technologies.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  sectionTitle(EvIcons.spark, '画质 / 音轨'),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final tech in sheet.technologies)
                        EvChip(
                          key: Key('ev_phone_wall_filter_tech_${tech.value.name}'),
                          label: tech.label,
                          count: tech.count,
                          selected: sheet.selectedTechnology == tech.value,
                          onPressed: tech.count == 0
                              ? null
                              : () => onSelectTechnology?.call(
                                    sheet.selectedTechnology == tech.value
                                        ? null
                                        : tech.value,
                                  ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Container(height: 1, color: theme.line),
        const SizedBox(height: 14),
        Row(
          children: [
            PhoneButton(
              key: const Key('ev_phone_wall_filter_reset'),
              label: '清除',
              icon: EvIcons.refresh,
              style: PhoneButtonStyle.ghost,
              onTap: onReset,
            ),
            const Spacer(),
            GestureDetector(
              key: const Key('ev_phone_wall_filter_apply'),
              behavior: HitTestBehavior.opaque,
              onTap: onApply,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                decoration: BoxDecoration(
                  color: applyBg,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvIcon(EvIcons.check, size: 18, color: applyFg, active: false),
                    const SizedBox(width: 8),
                    Text(
                      '显示 ${sheet.resultCount} ${sheet.unit}',
                      style: PhoneText.body(
                        theme,
                        size: 15,
                        weight: FontWeight.w600,
                        color: applyFg,
                        tabular: true,
                      ),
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
