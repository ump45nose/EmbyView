import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/shared/deletion_marks.dart';
import '../../../logic/wall/wall_logic.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../shell/ev_menu_channel.dart';
import '../kit/phone_motion.dart';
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
    this.initialSheet,
    this.forceError = false,
    this.onBack,
    this.onSelectZone,
    this.onOpenDetail,
    this.onOpenDetailCard,
    this.onSelectTabId,
    this.onModalSheetOpenChanged,
    this.onOpenPerson,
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

  /// Optional initial bottom drawer (`'sort'` or `'filter'`) for deep-link capture.
  final String? initialSheet;

  /// Forces the wall error state (for deterministic error-state verification).
  final bool forceError;

  final VoidCallback? onBack;
  final ValueChanged<ZoneTile>? onSelectZone;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<MediaCard>? onOpenDetailCard;
  final ValueChanged<String>? onSelectTabId;
  final ValueChanged<bool>? onModalSheetOpenChanged;
  final ValueChanged<PersonCredit>? onOpenPerson;

  @override
  State<PhoneWallView> createState() => _PhoneWallViewState();
}

class _PhoneWallViewState extends State<PhoneWallView> with PhoneRouteAware {
  late WallLogic _logic;
  final ScrollController _scrollController = ScrollController();
  String? _activeLetter;
  String? _pinnedJumpLetter;
  double? _pinnedJumpOffset;
  bool _sortSheetOpen = false;
  bool _filterSheetOpen = false;
  bool _zoneSheetOpen = false;
  bool _lastReportedSheetOpen = false;
  bool _forcedError = false;
  WallQuery? _draftQuery;
  bool _reportedRouteReady = false;
  late final Object _menuToken;

  bool get _canShowSheets => !_forcedError && _logic.state.info != null;

  void _syncSheetOpen(bool open, {bool postFrame = false}) {
    if (open == _lastReportedSheetOpen) return;
    _lastReportedSheetOpen = open;
    if (postFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onModalSheetOpenChanged?.call(open);
      });
    } else {
      widget.onModalSheetOpenChanged?.call(open);
    }
  }

  void _reportRouteReadyIfNeeded() {
    if (_reportedRouteReady) return;
    _reportedRouteReady = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) PhoneRouteReadyScope.markReady(context);
    });
  }

  @override
  void initState() {
    super.initState();
    _forcedError = widget.forceError;
    _sortSheetOpen = widget.initialSheet == 'sort';
    _filterSheetOpen = widget.initialSheet == 'filter';
    _initLogic();
    _menuToken = EvMenuChannel.instance.registerHandler(
      (action, _) => action == EvMenuAction.back && _closeSheet(),
      restorePrevious: true,
    );
  }

  /// Back closes an open sheet before it leaves the page.
  bool _closeSheet() {
    if (routeHidden || !_lastReportedSheetOpen) return false;
    setState(() {
      _sortSheetOpen = false;
      _filterSheetOpen = false;
      _zoneSheetOpen = false;
      _draftQuery = null;
    });
    return true;
  }

  @override
  void onRouteHidden() {}

  /// The wall may have changed meanwhile (watched, unliked, newly added).
  @override
  void onRouteShown() => unawaited(_logic.refreshQuietly());

  void _initLogic() {
    _logic = WallLogic(
      services: widget.services,
      initialQuery: widget.initialQuery,
    );
    if (!_forcedError) {
      unawaited(_logic.reload());
    }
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
      _sortSheetOpen = widget.initialSheet == 'sort';
      _filterSheetOpen = widget.initialSheet == 'filter';
      _zoneSheetOpen = false;
      _syncSheetOpen(false, postFrame: true);
      _forcedError = widget.forceError;
      _draftQuery = null;
      _reportedRouteReady = false;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _initLogic();
    }
  }

  @override
  void dispose() {
    EvMenuChannel.instance.unregisterHandler(_menuToken);
    if (_lastReportedSheetOpen) {
      _lastReportedSheetOpen = false;
      final cb = widget.onModalSheetOpenChanged;
      if (cb != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => cb(false));
      }
    }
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
    final gridWidth = math.max(100.0, MediaQuery.sizeOf(context).width - 54);
    final tileWidth = (gridWidth - 20) / 3;
    final rowExtent = tileWidth * 1.5 + phoneWallCaptionHeight + 14;
    final state = _logic.state;
    // The first row jumps to the very top so the people stay in view.
    final peopleHeight = state.showsPeople && idx >= 3
        ? EvFavoritePeopleMetrics.of(context, people: state.people).height
        : 0.0;
    final targetOffset = (peopleHeight + (idx ~/ 3) * rowExtent).clamp(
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

  void _onSelectChip(String chipId) {
    final q = _logic.state.query;
    WallQuery? next;
    if (chipId == 'clear_watched') {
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

  void _openSortSheet() {
    if (!_canShowSheets) return;
    setState(() {
      _zoneSheetOpen = false;
      _filterSheetOpen = false;
      _sortSheetOpen = true;
    });
  }

  void _openFilterSheet() {
    if (!_canShowSheets) return;
    setState(() {
      _zoneSheetOpen = false;
      _sortSheetOpen = false;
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
      _sortSheetOpen = false;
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
            (s.info?.letterOffsets.isNotEmpty == true
                ? _logic.letterForIndex(0)
                : null);
        final pageState = mapPhoneWallState(
          title: widget.title,
          icon: EvIcons.byKey(widget.iconKey),
          unit: widget.unit,
          query: s.query,
          info: _forcedError ? null : s.info,
          facets: s.facets,
          pages: s.pages,
          pageErrors: s.pageErrors,
          pageSize: _logic.pageSize,
          loading: _forcedError ? false : s.loading,
          error: _forcedError
              ? const EmbyViewFailure(
                  '网络连接异常，无法读取片库',
                  retryable: true,
                )
              : s.error,
          activeLetter: activeLetter,
          showBack: widget.showBack,
          canSwitchZone: widget.canSwitchZone && widget.availableZones.length > 1,
          sortSheetOpen: _sortSheetOpen,
          filterSheetOpen: _filterSheetOpen,
          draftQuery: _draftQuery,
          zoneSheetOpen: _zoneSheetOpen,
          availableZones: widget.availableZones,
          selectedZoneId: widget.selectedZoneId,
          devicePixelRatio: dpr,
          people: s.people,
          peopleLoading: s.peopleLoading,
          showsPeople: !_forcedError && s.showsPeople,
          peopleError: s.peopleError?.reason,
          emptyTitle: s.isUnfilteredFavorites ? '还没有收藏影片' : null,
        );
        final effectiveSheetOpen =
            pageState.sortSheet != null ||
            pageState.filterSheet != null ||
            pageState.zoneSheetOptions != null;
        _syncSheetOpen(effectiveSheetOpen, postFrame: true);
        if (!pageState.loading &&
            (pageState.showingError ||
                pageState.showingEmpty ||
                s.pages.isNotEmpty)) {
          _reportRouteReadyIfNeeded();
        }
        return EvDeletionScope(
          marks: DeletionMarks.of(widget.services),
          child: PhoneWallPage(
            state: pageState,
            scrollController: _scrollController,
            onBack: widget.onBack,
            onTapTitle: widget.canSwitchZone && widget.availableZones.length > 1
                ? () {
                    if (!_canShowSheets) return;
                    setState(() {
                      _sortSheetOpen = false;
                      _filterSheetOpen = false;
                      _zoneSheetOpen = true;
                    });
                  }
                : null,
            onOpenSort: _openSortSheet,
            onOpenFilter: _openFilterSheet,
            onSelectChip: _onSelectChip,
            onSelectLetter: _jumpToLetter,
            onTapItem: (card) {
              if (widget.onOpenDetailCard != null) {
                widget.onOpenDetailCard!(card);
              } else {
                widget.onOpenDetail?.call(card.seriesId ?? card.id);
              }
            },
            onRetryIndex: (idx) => unawaited(_logic.retryPage(idx ~/ _logic.pageSize)),
            onVisibleRangeChanged: _onVisibleRangeChanged,
            onOpenPerson: widget.onOpenPerson,
            onRetryPeople: () => unawaited(_logic.retryPeople()),
            onClearFilters: _resetFilters,
            onRetry: () {
              if (_forcedError) {
                setState(() => _forcedError = false);
              }
              unawaited(_logic.reload());
            },
            onDismissSort: () => setState(() => _sortSheetOpen = false),
            onDismissFilter: () => setState(() {
              _filterSheetOpen = false;
              _draftQuery = null;
            }),
            onSelectSort: (sort) {
              final cur = _logic.state.query;
              final nextOrder = sort.defaultOrder;
              setState(() => _sortSheetOpen = false);
              _applyQuery((
                scope: cur.scope,
                sort: sort,
                sortOrder: nextOrder,
                watched: cur.watched,
                genreId: cur.genreId,
                years: cur.years,
                technology: cur.technology,
              ));
            },
            onToggleSortOrder: () {
              final cur = _logic.state.query;
              final nextOrder = cur.effectiveSortOrder == WallSortOrder.descending
                  ? WallSortOrder.ascending
                  : WallSortOrder.descending;
              setState(() => _sortSheetOpen = false);
              _applyQuery((
                scope: cur.scope,
                sort: cur.sort,
                sortOrder: nextOrder,
                watched: cur.watched,
                genreId: cur.genreId,
                years: cur.years,
                technology: cur.technology,
              ));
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
            onSelectTechnology: (tech) {
              final cur = _draftQuery ?? _logic.state.query;
              setState(() {
                _draftQuery = (
                  scope: cur.scope,
                  sort: cur.sort,
                  sortOrder: cur.sortOrder,
                  watched: cur.watched,
                  genreId: cur.genreId,
                  years: cur.years,
                  technology: tech,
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
          ),
        );
      },
    );
  }
}
