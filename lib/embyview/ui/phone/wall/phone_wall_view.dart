import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/wall/wall_logic.dart';
import '../../icons/ev_icons.dart';
import 'phone_wall_mapping.dart';
import 'phone_wall_page.dart';

/// Stateful wiring view connecting [WallLogic] to [PhoneWallPage].
class PhoneWallView extends StatefulWidget {
  const PhoneWallView({
    super.key,
    required this.services,
    required this.initialQuery,
    required this.title,
    required this.iconKey,
    this.unit = '部',
    this.showBack = true,
    this.canSwitchZone = false,
    this.availableZones = const [],
    this.selectedZoneId,
    this.activeTabId,
    this.showTopBar,
    this.onBack,
    this.onSelectZone,
    this.onOpenDetail,
    this.onSelectTabId,
  });

  final EmbyViewServices services;
  final WallQuery initialQuery;
  final String title;
  final String iconKey;
  final String unit;
  final bool showBack;
  final bool canSwitchZone;
  final List<ZoneTile> availableZones;
  final String? selectedZoneId;
  final String? activeTabId;
  final bool? showTopBar;
  final VoidCallback? onBack;
  final ValueChanged<ZoneTile>? onSelectZone;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<String>? onSelectTabId;

  @override
  State<PhoneWallView> createState() => _PhoneWallViewState();
}

class _PhoneWallViewState extends State<PhoneWallView> {
  late WallLogic _logic;
  final ScrollController _scrollController = ScrollController();
  String? _activeLetter;
  String? _pinnedJumpLetter;
  double? _pinnedJumpOffset;
  bool _filterSheetOpen = false;
  bool _zoneSheetOpen = false;
  WallQuery? _draftQuery;

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  void _initLogic() {
    _logic = WallLogic(
      services: widget.services,
      initialQuery: widget.initialQuery,
    );
    unawaited(_logic.reload());
  }

  @override
  void didUpdateWidget(PhoneWallView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId ||
        !sameWallQuery(oldWidget.initialQuery, widget.initialQuery)) {
      _logic.dispose();
      _activeLetter = null;
      _pinnedJumpLetter = null;
      _pinnedJumpOffset = null;
      _filterSheetOpen = false;
      _zoneSheetOpen = false;
      _draftQuery = null;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _initLogic();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _logic.dispose();
    super.dispose();
  }

  void _onVisibleRangeChanged(int first, int last) {
    final ps = _logic.pageSize;
    final firstPage = first ~/ ps;
    final lastPage = last ~/ ps;
    for (var p = firstPage; p <= lastPage + 1; p++) {
      _logic.requestPage(p);
    }
    _logic.keepPagesNear((firstPage + lastPage) ~/ 2, radius: 3);
    if (_pinnedJumpLetter != null) {
      final offset = _scrollController.hasClients ? _scrollController.offset : null;
      final pinned = _pinnedJumpOffset;
      if (offset == null || pinned == null || (offset - pinned).abs() < 4.0) {
        return;
      }
      _pinnedJumpLetter = null;
      _pinnedJumpOffset = null;
    }
    final letter = _logic.letterForIndex(first);
    if (letter.isNotEmpty && letter != _activeLetter) {
      setState(() => _activeLetter = letter);
    }
  }

  void _jumpToLetter(String letter) {
    final idx = _logic.indexForLetter(letter);
    if (idx == null) return;
    final page = idx ~/ _logic.pageSize;
    _logic.requestPage(page);
    if (page > 0) _logic.requestPage(page - 1);
    _logic.requestPage(page + 1);
    if (!_scrollController.hasClients) {
      setState(() {
        _activeLetter = letter;
        _pinnedJumpLetter = letter;
        _pinnedJumpOffset = null;
      });
      return;
    }
    final gridWidth = math.max(100.0, MediaQuery.sizeOf(context).width - 56);
    final tileWidth = (gridWidth - 20) / 3;
    final rowExtent = tileWidth * 1.5 + 14;
    final targetOffset = ((idx ~/ 3) * rowExtent).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    setState(() {
      _activeLetter = letter;
      _pinnedJumpLetter = letter;
      _pinnedJumpOffset = targetOffset;
    });
    _scrollController.jumpTo(targetOffset);
  }

  void _onSelectQuickChip(String chipId) {
    final q = _logic.state.query;
    WallQuery? next;
    if (chipId == 'watch_all') {
      next = (
        scope: q.scope,
        sort: q.sort,
        sortOrder: q.sortOrder,
        watched: WatchFilter.all,
        genreId: q.genreId,
        years: q.years,
        technology: null,
      );
    } else if (chipId == 'watch_unplayed') {
      next = (
        scope: q.scope,
        sort: q.sort,
        sortOrder: q.sortOrder,
        watched: WatchFilter.unplayed,
        genreId: q.genreId,
        years: q.years,
        technology: q.technology,
      );
    } else if (chipId == 'watch_favorite') {
      next = (
        scope: q.scope,
        sort: q.sort,
        sortOrder: q.sortOrder,
        watched: WatchFilter.favorite,
        genreId: q.genreId,
        years: q.years,
        technology: q.technology,
      );
    } else if (chipId.startsWith('tech_')) {
      final name = chipId.substring('tech_'.length);
      final tech = TechFilter.values.where((t) => t.name == name).firstOrNull;
      if (tech != null) {
        next = (
          scope: q.scope,
          sort: q.sort,
          sortOrder: q.sortOrder,
          watched: q.watched,
          genreId: q.genreId,
          years: q.years,
          technology: q.technology == tech ? null : tech,
        );
      }
    } else if (chipId == 'clear_watched') {
      next = (
        scope: q.scope,
        sort: q.sort,
        sortOrder: q.sortOrder,
        watched: WatchFilter.all,
        genreId: q.genreId,
        years: q.years,
        technology: q.technology,
      );
    } else if (chipId == 'clear_genre') {
      next = (
        scope: q.scope,
        sort: q.sort,
        sortOrder: q.sortOrder,
        watched: q.watched,
        genreId: null,
        years: q.years,
        technology: q.technology,
      );
    } else if (chipId == 'clear_years') {
      next = (
        scope: q.scope,
        sort: q.sort,
        sortOrder: q.sortOrder,
        watched: q.watched,
        genreId: q.genreId,
        years: null,
        technology: q.technology,
      );
    } else if (chipId == 'clear_tech') {
      next = (
        scope: q.scope,
        sort: q.sort,
        sortOrder: q.sortOrder,
        watched: q.watched,
        genreId: q.genreId,
        years: q.years,
        technology: null,
      );
    }
    if (next != null) {
      _applyQuery(next);
    }
  }

  void _applyQuery(WallQuery next) {
    _activeLetter = null;
    _pinnedJumpLetter = null;
    _pinnedJumpOffset = null;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    unawaited(_logic.applyQuery(next));
  }

  void _openFilterSheet() {
    setState(() {
      _zoneSheetOpen = false;
      _filterSheetOpen = true;
      _draftQuery = _logic.state.query;
    });
  }

  void _applyDraft() {
    final draft = _draftQuery;
    setState(() {
      _filterSheetOpen = false;
      _draftQuery = null;
    });
    if (draft != null) {
      _applyQuery(draft);
    }
  }

  void _resetFilters() {
    setState(() {
      _activeLetter = null;
      _pinnedJumpLetter = null;
      _pinnedJumpOffset = null;
      _filterSheetOpen = false;
      _draftQuery = null;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    unawaited(_logic.resetFilters());
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ListenableBuilder(
      listenable: _logic,
      builder: (context, _) {
        final s = _logic.state;
        final activeLetter = _activeLetter ??
            (s.info?.letterOffsets.isNotEmpty == true ? _logic.letterForIndex(0) : null);
        final pageState = mapPhoneWallState(
          title: widget.title,
          icon: EvIcons.byKey(widget.iconKey),
          unit: widget.unit,
          query: s.query,
          info: s.info,
          facets: s.facets,
          pages: s.pages,
          pageErrors: s.pageErrors,
          pageSize: _logic.pageSize,
          loading: s.loading,
          error: s.error,
          activeLetter: activeLetter,
          showBack: widget.showBack,
          canSwitchZone: widget.canSwitchZone && widget.availableZones.length > 1,
          filterSheetOpen: _filterSheetOpen,
          draftQuery: _draftQuery,
          zoneSheetOpen: _zoneSheetOpen,
          availableZones: widget.availableZones,
          selectedZoneId: widget.selectedZoneId,
          devicePixelRatio: dpr,
        );
        return PhoneWallPage(
          state: pageState,
          scrollController: _scrollController,
          onBack: widget.onBack,
          onTapTitle: widget.canSwitchZone && widget.availableZones.length > 1
              ? () => setState(() {
                    _filterSheetOpen = false;
                    _zoneSheetOpen = true;
                  })
              : null,
          onOpenSort: _openFilterSheet,
          onOpenFilter: _openFilterSheet,
          onSelectChip: _onSelectQuickChip,
          onSelectLetter: _jumpToLetter,
          onTapItem: (card) => widget.onOpenDetail?.call(card.seriesId ?? card.id),
          onRetryIndex: (idx) => unawaited(_logic.retryPage(idx ~/ _logic.pageSize)),
          onVisibleRangeChanged: _onVisibleRangeChanged,
          onClearFilters: _resetFilters,
          onRetry: () => unawaited(_logic.reload()),
          onDismissFilter: () => setState(() {
            _filterSheetOpen = false;
            _draftQuery = null;
          }),
          onSelectSort: (sort) {
            final cur = _draftQuery ?? _logic.state.query;
            final nextOrder = sort != cur.sort ? sort.defaultOrder : cur.effectiveSortOrder;
            setState(() {
              _draftQuery = (
                scope: cur.scope,
                sort: sort,
                sortOrder: nextOrder,
                watched: cur.watched,
                genreId: cur.genreId,
                years: cur.years,
                technology: cur.technology,
              );
            });
          },
          onToggleSortOrder: () {
            final cur = _draftQuery ?? _logic.state.query;
            final nextOrder = cur.effectiveSortOrder == WallSortOrder.descending
                ? WallSortOrder.ascending
                : WallSortOrder.descending;
            setState(() {
              _draftQuery = (
                scope: cur.scope,
                sort: cur.sort,
                sortOrder: nextOrder,
                watched: cur.watched,
                genreId: cur.genreId,
                years: cur.years,
                technology: cur.technology,
              );
            });
          },
          onSelectWatchFilter: (wf) {
            final cur = _draftQuery ?? _logic.state.query;
            setState(() {
              _draftQuery = (
                scope: cur.scope,
                sort: cur.sort,
                sortOrder: cur.sortOrder,
                watched: wf,
                genreId: cur.genreId,
                years: cur.years,
                technology: cur.technology,
              );
            });
          },
          onSelectGenre: (genreId) {
            final cur = _draftQuery ?? _logic.state.query;
            setState(() {
              _draftQuery = (
                scope: cur.scope,
                sort: cur.sort,
                sortOrder: cur.sortOrder,
                watched: cur.watched,
                genreId: genreId,
                years: cur.years,
                technology: cur.technology,
              );
            });
          },
          onSelectDecade: (decadeId) {
            final cur = _draftQuery ?? _logic.state.query;
            setState(() {
              _draftQuery = (
                scope: cur.scope,
                sort: cur.sort,
                sortOrder: cur.sortOrder,
                watched: cur.watched,
                genreId: cur.genreId,
                years: phoneWallDecadeRange(decadeId),
                technology: cur.technology,
              );
            });
          },
          onResetFilter: _resetFilters,
          onApplyFilter: _applyDraft,
          onDismissZoneSheet: () => setState(() => _zoneSheetOpen = false),
          onSelectZoneOption: (zoneId) {
            setState(() => _zoneSheetOpen = false);
            final hit = widget.availableZones.where((z) => z.id == zoneId).firstOrNull;
            if (hit != null) widget.onSelectZone?.call(hit);
          },
          onSelectTabId: widget.onSelectTabId,
          activeTabId: widget.activeTabId,
          showTopBar: widget.showTopBar,
        );
      },
    );
  }
}
