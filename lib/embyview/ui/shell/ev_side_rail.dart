import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/ui/components/ev_genre_item.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_avatar_menu.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Flush-left morphing vertical glass navigation capsule (`.siderail`, `.c1`)
/// with side-by-side frosted genre panel (`.c2`), scrim (`.railscrim`),
/// left-edge hover trigger (`.redge`), and quiet-nav auto-fade.
///
/// Follows `mockups/proto/proto.css` L2267–2330, L2610–2632, L2811–2820,
/// L2891–2898, L3281–3284, L3368–3369 and `requirements.md` U1–U4.
class EvSideRail extends StatefulWidget {
  const EvSideRail({
    super.key,
    required this.navLogic,
    this.currentProfile,
    this.hidden = false,
    this.showDownloads = true,
    this.downloadProgress = 0.0,
    this.awakeSignal,
    this.onSelectRow,
    this.onOpenAllZone,
    this.onOpenGenre,
    this.onShuffleZone,
    this.onOpenAvatarMenu,
    this.onRailCollapsed,
  });

  final NavLogic navLogic;
  final AccountProfile? currentProfile;
  final bool hidden;
  final bool showDownloads;
  final double downloadProgress;

  /// Optional listenable incremented by the shell on scroll / directional keys /
  /// pointer near left edge to wake the quiet rail for 2 seconds.
  final Listenable? awakeSignal;

  final ValueChanged<NavRailRow>? onSelectRow;
  final ValueChanged<ZoneTile>? onOpenAllZone;
  final void Function(ZoneTile zone, NamedRef genre)? onOpenGenre;
  final ValueChanged<ZoneTile>? onShuffleZone;
  final ValueChanged<Rect?>? onOpenAvatarMenu;
  final VoidCallback? onRailCollapsed;

  @override
  State<EvSideRail> createState() => _EvSideRailState();
}

class _EvSideRailState extends State<EvSideRail> with TickerProviderStateMixin {
  final FocusScopeNode _railScope = FocusScopeNode(debugLabel: 'ev_side_rail_scope');
  final GlobalKey _avatarRowKey = GlobalKey();
  bool _suppressCollapseFocusRestore = false;
  late final AnimationController _spinCtrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );
  late final AnimationController _labelCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    reverseDuration: EvDurations.fast,
  );

  bool _hoverOpened = false;
  bool _pointerInsideRail = false;
  bool _quietAwake = false;
  Timer? _quietTimer;
  Timer? _hoverCloseTimer;
  String? _lastGenreZoneId;
  bool _wasExpanded = false;
  NavDestination? _destWhenExpanded;
  FocusNode? _returnFocus;

  static const int _maxVisibleGenres = 15;
  static const double _kExpandedRailWidthRem = 13.0;
  static const double _kCollapsedRailWidthRem = 3.5;
  static const double _kExpandedRailPadRem = 0.5;
  static const double _kCollapsedRailPadRem = 0.375;
  static const double _kRailBorderWidth = 1.0;

  @override
  void initState() {
    super.initState();
    widget.navLogic.addListener(_onNavChanged);
    widget.awakeSignal?.addListener(_wakeQuiet);
    _wasExpanded = widget.navLogic.state.railMode == NavRailMode.expanded;
    _labelCtrl.value = _wasExpanded ? 1.0 : 0.0;
    _syncSpin();
    if (_wasExpanded) {
      _maybeLoadGenreZone(widget.navLogic.state);
    }
  }

  @override
  void didUpdateWidget(EvSideRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.navLogic, widget.navLogic)) {
      oldWidget.navLogic.removeListener(_onNavChanged);
      widget.navLogic.addListener(_onNavChanged);
      _wasExpanded = widget.navLogic.state.railMode == NavRailMode.expanded;
      _lastGenreZoneId = null;
      _syncSpin();
    }
    if (!identical(oldWidget.awakeSignal, widget.awakeSignal)) {
      oldWidget.awakeSignal?.removeListener(_wakeQuiet);
      widget.awakeSignal?.addListener(_wakeQuiet);
    }
  }

  @override
  void dispose() {
    widget.navLogic.removeListener(_onNavChanged);
    widget.awakeSignal?.removeListener(_wakeQuiet);
    _quietTimer?.cancel();
    _hoverCloseTimer?.cancel();
    _spinCtrl.dispose();
    _labelCtrl.dispose();
    _railScope.dispose();
    super.dispose();
  }

  void _syncSpin() {
    final active = widget.navLogic.state.downloading;
    if (active && !_spinCtrl.isAnimating) {
      unawaited(_spinCtrl.repeat());
    } else if (!active && _spinCtrl.isAnimating) {
      _spinCtrl.stop();
    }
  }

  void _wakeQuiet() {
    if (!mounted) return;
    _quietTimer?.cancel();
    if (!_quietAwake) setState(() => _quietAwake = true);
    _quietTimer = Timer(const Duration(seconds: 2), () {
      _quietTimer = null;
      if (mounted && !_pointerInsideRail) {
        setState(() => _quietAwake = false);
      }
    });
  }

  static bool _sameNavDest(NavDestination? a, NavDestination? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.runtimeType != b.runtimeType) return false;
    return switch ((a, b)) {
      (NavHome(), NavHome()) => true,
      (NavZone(zoneId: final za), NavZone(zoneId: final zb)) => za == zb,
      (NavSearch(), NavSearch()) => true,
      (NavFavorites(), NavFavorites()) => true,
      (NavWall(query: final qa, title: final ta), NavWall(query: final qb, title: final tb)) =>
        qa.scope == qb.scope && ta == tb,
      (NavDetail(itemId: final da), NavDetail(itemId: final db)) => da == db,
      (NavCollection(collectionId: final ca), NavCollection(collectionId: final cb)) => ca == cb,
      (NavPerson(personId: final pa), NavPerson(personId: final pb)) => pa == pb,
      (NavPage(key: final ka), NavPage(key: final kb)) => ka == kb,
      _ => false,
    };
  }

  void _onNavChanged() {
    if (!mounted) return;
    final state = widget.navLogic.state;
    final expanded = state.railMode == NavRailMode.expanded;
    _syncSpin();

    if (expanded && !_wasExpanded) {
      _destWhenExpanded = state.current;
      final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      final rowCount = math.max(1, state.rows.length);
      final int totalMs =
          EvDurations.railLabelBase.inMilliseconds +
          EvDurations.railLabelStep.inMilliseconds * math.max<int>(0, rowCount - 1) +
          EvDurations.railLabelExpand.inMilliseconds;
      _labelCtrl.duration = Duration(milliseconds: totalMs);
      if (disableAnim) {
        _labelCtrl.value = 1.0;
      } else {
        unawaited(_labelCtrl.forward(from: 0.0));
      }
      final primary = FocusManager.instance.primaryFocus;
      if (primary != null &&
          primary != FocusManager.instance.rootScope &&
          !primary.ancestors.contains(_railScope)) {
        _returnFocus = primary;
      }
      if (!_hoverOpened) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.navLogic.state.railMode == NavRailMode.expanded) {
            _railScope.requestFocus();
          }
        });
      }
    } else if (!expanded && _wasExpanded) {
      final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (disableAnim) {
        _labelCtrl.value = 0.0;
      } else {
        unawaited(_labelCtrl.reverse());
      }
      _hoverOpened = false;
      _hoverCloseTimer?.cancel();
      _hoverCloseTimer = null;
      final ret = _returnFocus;
      final prevDest = _destWhenExpanded;
      final suppressRestore = _suppressCollapseFocusRestore;
      _suppressCollapseFocusRestore = false;
      _returnFocus = null;
      _destWhenExpanded = null;
      final destChanged = !_sameNavDest(prevDest, state.current);
      if (suppressRestore) {
        // Focus is intentionally moving into a rail-triggered modal (e.g. avatar menu).
      } else if (!destChanged && ret != null && ret.canRequestFocus && ret.context != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.navLogic.state.railMode == NavRailMode.expanded) return;
          if (ret.canRequestFocus && ret.context != null && ret.context!.mounted) {
            ret.requestFocus();
          } else {
            widget.onRailCollapsed?.call();
          }
        });
      } else {
        widget.onRailCollapsed?.call();
      }
    }
    _wasExpanded = expanded;
    _maybeLoadGenreZone(state);
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  void _maybeLoadGenreZone(NavState state) {
    final zoneId = state.genreZoneId;
    if (zoneId == null || zoneId == _lastGenreZoneId) return;
    _lastGenreZoneId = zoneId;
    if (!state.rails.containsKey(zoneId) && !state.loadingRails.contains(zoneId)) {
      unawaited(widget.navLogic.loadZoneRail(zoneId));
    }
  }

  void _openByHover() {
    if (widget.hidden) return;
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = null;
    _pointerInsideRail = true;
    _wakeQuiet();
    if (widget.navLogic.state.railMode != NavRailMode.expanded) {
      _hoverOpened = true;
      widget.navLogic.expandRail();
    }
  }

  void _scheduleHoverClose() {
    _pointerInsideRail = false;
    _wakeQuiet();
    if (!_hoverOpened) return;
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = Timer(const Duration(milliseconds: 120), () {
      _hoverCloseTimer = null;
      if (mounted && !_pointerInsideRail && _hoverOpened) {
        _hoverOpened = false;
        widget.navLogic.collapseRail();
      }
    });
  }

  List<NamedRef> _visibleGenresFor(NavState state, String zoneId) {
    final info = state.rails[zoneId];
    if (info == null || info.genres.isEmpty) return const [];
    final list = info.genres;
    return list.length > _maxVisibleGenres ? list.sublist(0, _maxVisibleGenres) : list;
  }

  ZoneTile? _zoneById(NavState state, String? zoneId) {
    if (zoneId == null) return null;
    for (final z in state.zones) {
      if (z.id == zoneId) return z;
    }
    return null;
  }

  Rect? _avatarRowRect() {
    final ro = _avatarRowKey.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize) return null;
    final rowRect = ro.localToGlobal(Offset.zero) & ro.size;
    final scale = EvScale.of(context);
    final railBox = context.findRenderObject();
    final railLeft = railBox is RenderBox && railBox.hasSize
        ? railBox.localToGlobal(Offset.zero).dx
        : 0.0;
    final collapsedPad = scale.rem(_kCollapsedRailPadRem);
    final collapsedLeft = railLeft + collapsedPad;
    final collapsedRight =
        railLeft + scale.rem(_kCollapsedRailWidthRem) - collapsedPad - _kRailBorderWidth;
    return Rect.fromLTRB(
      collapsedLeft,
      rowRect.top,
      math.max(collapsedLeft, collapsedRight),
      rowRect.bottom,
    );
  }

  void _activateRailRow(NavState state, NavRailRow row) {
    _hoverOpened = false;
    if (row.kind == NavRowKind.avatar) {
      final anchorRect = _avatarRowRect();
      _suppressCollapseFocusRestore = true;
      widget.navLogic.collapseRail();
      widget.onOpenAvatarMenu?.call(anchorRect);
      return;
    }
    widget.onSelectRow?.call(row);
  }

  void _activateGenreCell(NavState state, ZoneTile zone, List<NamedRef> genres) {
    _hoverOpened = false;
    if (state.genreRow == 0) {
      if (state.genreColumn == 2) {
        widget.onShuffleZone?.call(zone);
      } else {
        widget.onOpenAllZone?.call(zone);
      }
      return;
    }
    final idx = (state.genreRow - 1) * 3 + state.genreColumn;
    if (idx >= 0 && idx < genres.length) {
      widget.onOpenGenre?.call(zone, genres[idx]);
    }
  }

  KeyEventResult _handleRailKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final state = widget.navLogic.state;
    if (state.railMode != NavRailMode.expanded) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final dir = EvKeyMapper.directionFor(key);
    final activate = EvKeyMapper.isActivateKey(key);
    if (dir == null && !activate) return KeyEventResult.ignored;

    _hoverOpened = false;
    final rows = state.rows;
    final visibleIndices = <int>[
      for (var i = 0; i < rows.length; i++)
        if (widget.showDownloads || rows[i].kind != NavRowKind.downloads) i,
    ];
    final zoneId = state.genreZoneId;
    final zone = _zoneById(state, zoneId);
    final genres = zoneId != null ? _visibleGenresFor(state, zoneId) : const <NamedRef>[];

    if (state.focusArea == NavFocusArea.rail) {
      if (activate && event is KeyDownEvent) {
        final curRow = rows[state.focusedRow];
        if (widget.showDownloads || curRow.kind != NavRowKind.downloads) {
          _activateRailRow(state, curRow);
        }
        return KeyEventResult.handled;
      }
      switch (dir) {
        case TraversalDirection.up:
          final prev = visibleIndices.where((i) => i < state.focusedRow).lastOrNull;
          if (prev != null) {
            widget.navLogic.focusRailRow(prev);
          }
          return KeyEventResult.handled;
        case TraversalDirection.down:
          final next = visibleIndices.where((i) => i > state.focusedRow).firstOrNull;
          if (next != null) {
            widget.navLogic.focusRailRow(next);
          }
          return KeyEventResult.handled;
        case TraversalDirection.right:
          if (zone != null) {
            widget.navLogic.enterGenres();
            // Always start on top row "全部××" (row 0, col 0) when entering panel
            widget.navLogic.focusGenreCell(row: 0, column: 0);
          } else {
            widget.navLogic.collapseRail();
          }
          return KeyEventResult.handled;
        case TraversalDirection.left:
          return KeyEventResult.handled;
        case null:
          return KeyEventResult.ignored;
      }
    }

    // Focus is inside the 3-column genre panel.
    if (zone == null) {
      widget.navLogic.leaveGenres();
      return KeyEventResult.handled;
    }
    if (activate && event is KeyDownEvent) {
      _activateGenreCell(state, zone, genres);
      return KeyEventResult.handled;
    }
    final r = state.genreRow;
    final c = state.genreColumn;
    final totalGenreRows = genres.isEmpty ? 0 : (genres.length + 2) ~/ 3;

    switch (dir) {
      case TraversalDirection.up:
        if (r == 1) {
          widget.navLogic.focusGenreCell(row: 0, column: c == 2 ? 2 : 0);
        } else if (r > 1) {
          widget.navLogic.focusGenreCell(row: r - 1, column: c);
        }
        return KeyEventResult.handled;
      case TraversalDirection.down:
        if (r == 0) {
          if (totalGenreRows > 0) {
            final row1Count = math.min(3, genres.length);
            final targetCol = c == 2 ? math.min(2, row1Count - 1) : math.min(c, row1Count - 1);
            widget.navLogic.focusGenreCell(row: 1, column: targetCol);
          }
        } else if (r < totalGenreRows) {
          final nextStart = r * 3;
          final nextCount = math.min(3, genres.length - nextStart);
          widget.navLogic.focusGenreCell(row: r + 1, column: math.min(c, nextCount - 1));
        }
        return KeyEventResult.handled;
      case TraversalDirection.left:
        if (r == 0) {
          if (c == 2) {
            widget.navLogic.focusGenreCell(row: 0, column: 0);
          } else {
            widget.navLogic.leaveGenres();
          }
        } else {
          if (c == 0) {
            widget.navLogic.leaveGenres();
          } else {
            widget.navLogic.focusGenreCell(row: r, column: c - 1);
          }
        }
        return KeyEventResult.handled;
      case TraversalDirection.right:
        if (r == 0) {
          if (c != 2) {
            widget.navLogic.focusGenreCell(row: 0, column: 2);
          }
        } else {
          final nextIdx = (r - 1) * 3 + (c + 1);
          if (c < 2 && nextIdx < genres.length) {
            widget.navLogic.focusGenreCell(row: r, column: c + 1);
          }
        }
        return KeyEventResult.handled;
      case null:
        return KeyEventResult.ignored;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hidden) return const SizedBox.shrink();

    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final state = widget.navLogic.state;
    final mode = state.railMode;
    final expanded = mode == NavRailMode.expanded;
    final tucked = mode == NavRailMode.dots;
    final rows = state.rows;
    final visibleEntries = <(int, NavRailRow)>[
      for (var i = 0; i < rows.length; i++)
        if (widget.showDownloads || rows[i].kind != NavRowKind.downloads) (i, rows[i]),
    ];
    final activeRow = state.activeRow;
    final zoneId = state.genreZoneId;
    final focusedZone = _zoneById(state, zoneId);
    final okColor = theme.isPaper ? const Color(0xFF4B8A3A) : const Color(0xFF30D158);

    final quietOpacity = (state.isQuiet && tucked && !_quietAwake && !_pointerInsideRail)
        ? 0.14
        : 1.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportH = constraints.maxHeight > 0 ? constraints.maxHeight : 900.0;
        final railWidth = scale.rem(
          expanded ? _kExpandedRailWidthRem : _kCollapsedRailWidthRem,
        );
        final railPad = scale.rem(
          expanded ? _kExpandedRailPadRem : _kCollapsedRailPadRem,
        );
        final railRadius = scale.rem(expanded ? 1.5 : 1.75);

        // Compute expanded geometry to align the genre panel vertically with the focused zone row.
        final rowUnit = scale.isBig ? 2.45 : 2.75;
        final rowGapUnit = scale.isBig ? 0.125 : 0.25;
        final groupGapUnit = scale.isBig ? 0.375 : 0.625;
        final n = visibleEntries.length;
        final focusedVisiblePos = math.max(
          0,
          visibleEntries.indexWhere((e) => e.$1 == state.focusedRow),
        );
        final dlIndex = visibleEntries.indexWhere((e) => e.$2.kind == NavRowKind.downloads);
        final meIndex = n - 1;
        final gapGroups = (dlIndex >= 0 ? 1 : 0) + (meIndex >= 0 ? 1 : 0);
        final expandedC1H = (1.0 + n * rowUnit + (n - 1) * rowGapUnit + gapGroups * (groupGapUnit - rowGapUnit)) * scale.remSize;
        final top0 = math.max(scale.rem(0.5), (viewportH - expandedC1H) / 2.0);
        final rowOff = (0.5 +
                focusedVisiblePos * (rowUnit + rowGapUnit) +
                (focusedVisiblePos >= dlIndex && dlIndex >= 0 ? (groupGapUnit - rowGapUnit) : 0.0) +
                (focusedVisiblePos >= meIndex && meIndex >= 0 ? (groupGapUnit - rowGapUnit) : 0.0) -
                0.5) *
            scale.remSize;
        final panelMaxH = math.max(scale.rem(8.0), viewportH - scale.rem(1.5));
        final genres = zoneId != null ? _visibleGenresFor(state, zoneId) : const <NamedRef>[];
        final estGenreRows = genres.isEmpty ? 0 : (genres.length + 2) ~/ 3;
        final estPanelH = math.min(
          panelMaxH,
          scale.rem(1.5 + 2.75 + (estGenreRows > 0 ? 0.7 + estGenreRows * 2.75 : 0.0)),
        );
        final panelTop = (top0 + rowOff).clamp(
          scale.rem(0.75),
          math.max(scale.rem(0.75), viewportH - estPanelH - scale.rem(0.75)),
        ).toDouble();

        final capsule = _buildCapsule(
          theme: theme,
          scale: scale,
          state: state,
          visibleEntries: visibleEntries,
          activeRow: activeRow,
          expanded: expanded,
          tucked: tucked,
          railWidth: railWidth,
          railPad: railPad,
          railRadius: railRadius,
          maxHeight: math.max(scale.rem(8.0), viewportH - scale.rem(1.0)),
          okColor: okColor,
          disableAnimations: disableAnimations,
        );

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // Translucent scrim when expanded
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !expanded,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _hoverOpened = false;
                    widget.navLogic.collapseRail();
                  },
                  child: AnimatedOpacity(
                    key: const Key('ev_side_rail_scrim'),
                    opacity: expanded ? 1.0 : 0.0,
                    duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 350),
                    curve: EvCurves.soft,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          stops: [0.0, 0.45, 1.0],
                          colors: [
                            Color.fromRGBO(0, 0, 0, 0.50),
                            Color.fromRGBO(0, 0, 0, 0.18),
                            Color.fromRGBO(0, 0, 0, 0.06),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Left-edge hover strip (.redge, U4)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: scale.rem(0.75),
              child: MouseRegion(
                key: const Key('ev_side_rail_edge'),
                opaque: false,
                onEnter: (_) => _openByHover(),
              ),
            ),
            // Focus scope owning rail + genre panel keyboard navigation
            Positioned.fill(
              child: FocusScope(
                node: _railScope,
                canRequestFocus: expanded,
                descendantsAreFocusable: expanded,
                onKeyEvent: _handleRailKey,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Morphing vertical glass capsule (.c1), flush left, vertically centered
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: MouseRegion(
                          key: const Key('ev_side_rail_capsule_region'),
                          onEnter: (_) => _openByHover(),
                          onExit: (_) => _scheduleHoverClose(),
                          child: AnimatedOpacity(
                            key: const Key('ev_side_rail_quiet_opacity'),
                            opacity: quietOpacity,
                            duration: disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 500),
                            curve: EvCurves.soft,
                            child: capsule,
                          ),
                        ),
                      ),
                    ),
                    // Independent side-by-side frosted genre panel (.c2), 8px (0.5rem) gap
                    if (expanded && focusedZone != null)
                      AnimatedPositioned(
                        key: const Key('ev_genre_panel_positioner'),
                        left: scale.rem(_kExpandedRailWidthRem) + scale.rem(0.5),
                        top: panelTop,
                        duration: disableAnimations ? Duration.zero : EvDurations.medium,
                        curve: EvCurves.out,
                        child: MouseRegion(
                          key: const Key('ev_genre_panel_region'),
                          onEnter: (_) {
                            _hoverCloseTimer?.cancel();
                            _hoverCloseTimer = null;
                            _pointerInsideRail = true;
                          },
                          onExit: (_) => _scheduleHoverClose(),
                          child: _buildGenrePanel(
                            theme: theme,
                            scale: scale,
                            state: state,
                            zone: focusedZone,
                            genres: genres,
                            maxHeight: panelMaxH,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCapsule({
    required EvTheme theme,
    required EvScale scale,
    required NavState state,
    required List<(int, NavRailRow)> visibleEntries,
    required NavRailRow activeRow,
    required bool expanded,
    required bool tucked,
    required double railWidth,
    required double railPad,
    required double railRadius,
    required double maxHeight,
    required Color okColor,
    required bool disableAnimations,
  }) {
    final borderRadius = BorderRadius.only(
      topRight: Radius.circular(railRadius),
      bottomRight: Radius.circular(railRadius),
    );
    final bgColor = (expanded || !theme.glassBlur) ? theme.glassSolid : theme.glass;
    final shadows = expanded && !theme.isPaper
        ? const [
            BoxShadow(
              offset: Offset(0, 24),
              blurRadius: 64,
              color: Color.fromRGBO(0, 0, 0, 0.40),
            ),
          ]
        : theme.glassShadow;

    return AnimatedContainer(
      key: const Key('ev_side_rail_capsule'),
      duration: disableAnimations ? Duration.zero : EvDurations.slow,
      curve: EvCurves.out,
      width: railWidth,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: evBackdropBlur(
          context,
          sigma: theme.blurSigma,
          child: AnimatedContainer(
            duration: disableAnimations ? Duration.zero : EvDurations.medium,
            curve: EvCurves.soft,
            padding: EdgeInsets.all(railPad),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: borderRadius,
              border: Border(
                top: BorderSide(color: theme.glassBorder),
                right: BorderSide(color: theme.glassBorder),
                bottom: BorderSide(color: theme.glassBorder),
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: math.max(0.0, maxHeight - railPad * 2)),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var k = 0; k < visibleEntries.length; k++)
                      _buildRailRow(
                        index: visibleEntries[k].$1,
                        visibleIndex: k,
                        row: visibleEntries[k].$2,
                        state: state,
                        activeRow: activeRow,
                        expanded: expanded,
                        tucked: tucked,
                        theme: theme,
                        scale: scale,
                        okColor: okColor,
                        disableAnimations: disableAnimations,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRailRow({
    required int index,
    required int visibleIndex,
    required NavRailRow row,
    required NavState state,
    required NavRailRow activeRow,
    required bool expanded,
    required bool tucked,
    required EvTheme theme,
    required EvScale scale,
    required Color okColor,
    required bool disableAnimations,
  }) {
    final isCur = row == activeRow;
    final isFocused = expanded && state.focusArea == NavFocusArea.rail && state.focusedRow == index;
    final isPath = expanded && state.focusArea == NavFocusArea.genres && state.focusedRow == index;
    final isAvatar = row.kind == NavRowKind.avatar;
    final isGap = row.kind == NavRowKind.downloads || isAvatar;
    final showAsDot = tucked && !isCur;
    final dot = state.dotFor(row);
    final addedCount = row.zoneId != null ? (state.rails[row.zoneId]?.addedLast7Days ?? 0) : 0;

    final double topMargin;
    if (index == 0) {
      topMargin = 0;
    } else if (isGap) {
      topMargin = scale.rem(showAsDot ? 0.375 : (scale.isBig ? 0.375 : 0.625));
    } else {
      topMargin = scale.rem(expanded ? (scale.isBig ? 0.125 : 0.25) : 0.125);
    }

    final double rowH = scale.rem(showAsDot ? 1.0 : (scale.isBig ? 2.45 : 2.75));
    final Color bg = isFocused
        ? theme.indBg
        : (isCur || isPath)
            ? theme.fill2
            : const Color(0x00000000);
    final Color fg = isFocused
        ? theme.indFg
        : (isCur || isPath)
            ? theme.ink
            : theme.ink2;

    final String label = switch (row.kind) {
      NavRowKind.search => '搜索',
      NavRowKind.home => '首页',
      NavRowKind.favorites => '收藏',
      NavRowKind.zone => _zoneById(state, row.zoneId)?.name ?? row.zoneId ?? '',
      NavRowKind.downloads => '下载',
      NavRowKind.avatar => widget.currentProfile?.displayName.trim().isNotEmpty == true
          ? widget.currentProfile!.displayName.trim()
          : '用户',
    };

    final EvIconData? iconData = switch (row.kind) {
      NavRowKind.search => EvIcons.navSearch,
      NavRowKind.home => EvIcons.navHome,
      NavRowKind.favorites => EvIcons.heart,
      NavRowKind.zone => EvIcons.byKey(_zoneById(state, row.zoneId)?.iconKey ?? 'film'),
      NavRowKind.downloads => EvIcons.download,
      NavRowKind.avatar => null,
    };

    final rowKey = row.kind == NavRowKind.zone
        ? Key('ev_rail_row_zone_${row.zoneId}')
        : Key('ev_rail_row_${row.kind.name}');

    Widget leading;
    if (isAvatar) {
      leading = EvAvatarButton(
        profile: widget.currentProfile,
        size: scale.rem(1.875),
      );
    } else if (row.kind == NavRowKind.downloads && state.downloading) {
      final ringSz = scale.rem(1.875);
      leading = SizedBox(
        width: ringSz,
        height: ringSz,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CustomPaint(
                key: const Key('ev_rail_downloads_ring'),
                painter: _RailDownloadProgressPainter(
                  progress: widget.downloadProgress.clamp(0.0, 1.0),
                  trackColor: isFocused
                      ? fg.withValues(alpha: 0.25)
                      : theme.fill3,
                  arcColor: isFocused ? fg : okColor,
                ),
              ),
            ),
            EvIcon(
              iconData!,
              size: scale.rem(1.05),
              color: fg,
              active: isCur,
            ),
          ],
        ),
      );
    } else {
      // Paper theme: only the current active item's icon has terracotta fill.
      leading = EvIcon(
        iconData!,
        size: scale.rem(1.25),
        color: fg,
        active: isCur,
      );
    }

    Widget dotWidget;
    if (dot == NavDot.downloading) {
      dotWidget = RotationTransition(
        turns: _spinCtrl,
        child: CustomPaint(
          size: Size.square(scale.rem(0.625)),
          painter: _SpinRingPainter(color: okColor),
        ),
      );
    } else {
      dotWidget = Container(
        width: scale.rem(0.375),
        height: scale.rem(0.375),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: dot == NavDot.added ? okColor : fg.withValues(alpha: 0.42),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(top: topMargin),
      child: Semantics(
        key: rowKey,
        button: true,
        selected: isCur,
        focused: isFocused,
        label: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (_) {
            if (expanded && (state.focusArea != NavFocusArea.rail || state.focusedRow != index)) {
              widget.navLogic.focusRailRow(index);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _activateRailRow(state, row),
            child: AnimatedContainer(
              key: isAvatar ? _avatarRowKey : null,
              duration: disableAnimations ? Duration.zero : EvDurations.slow,
              curve: EvCurves.out,
              height: rowH,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  // Centered dot in dots mode for non-active items
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: AnimatedOpacity(
                          opacity: showAsDot ? 1.0 : 0.0,
                          duration: disableAnimations
                              ? Duration.zero
                              : const Duration(milliseconds: 300),
                          curve: EvCurves.soft,
                          child: AnimatedScale(
                            scale: showAsDot ? 1.0 : 0.2,
                            duration: disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 500),
                            curve: EvCurves.out,
                            child: dotWidget,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Icon + sliding label + tail badge (+N / gear)
                  LayoutBuilder(
                    builder: (context, rowBox) {
                      final leadingAnimated = AnimatedOpacity(
                        opacity: showAsDot ? 0.0 : 1.0,
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 300),
                        curve: EvCurves.soft,
                        child: AnimatedScale(
                          scale: showAsDot ? 0.3 : 1.0,
                          duration: disableAnimations ? Duration.zero : EvDurations.slow,
                          curve: EvCurves.out,
                          child: leading,
                        ),
                      );
                      if (!expanded) {
                        return Center(
                          child: OverflowBox(
                            minWidth: 0,
                            maxWidth: double.infinity,
                            child: leadingAnimated,
                          ),
                        );
                      }
                      final expandedInnerW = math.max(0.0, scale.rem(12.0) - 1.0);
                      final totalMs =
                          (_labelCtrl.duration?.inMilliseconds ?? 900).toDouble();
                      final delayMs =
                          EvDurations.railLabelBase.inMilliseconds +
                          EvDurations.railLabelStep.inMilliseconds * visibleIndex;
                      final fadeStart = (delayMs / totalMs).clamp(0.0, 0.95);
                      final fadeEnd = ((delayMs + EvDurations.fast.inMilliseconds) / totalMs).clamp(fadeStart + 0.01, 1.0);
                      final slideEnd = ((delayMs + EvDurations.medium.inMilliseconds) / totalMs).clamp(fadeStart + 0.01, 1.0);
                      final widthEnd = ((delayMs + EvDurations.railLabelExpand.inMilliseconds) / totalMs).clamp(fadeStart + 0.01, 1.0);
                      final slidePx = scale.rem(0.5);

                      final labelWidget = AnimatedBuilder(
                        animation: _labelCtrl,
                        builder: (_, child) {
                          final v = _labelCtrl.value;
                          final isCollapsing = _labelCtrl.status == AnimationStatus.reverse;
                          if (isCollapsing) {
                            final op = EvCurves.soft.transform(v).clamp(0.0, 1.0);
                            return Opacity(opacity: op, child: child);
                          }
                          final op = Interval(fadeStart, fadeEnd, curve: EvCurves.soft).transform(v).clamp(0.0, 1.0);
                          final slide = Interval(fadeStart, slideEnd, curve: EvCurves.out).transform(v);
                          final widthF = Interval(fadeStart, widthEnd, curve: EvCurves.out).transform(v).clamp(0.0, 1.0);
                          return Opacity(
                            opacity: op,
                            child: Transform.translate(
                              offset: Offset(-(1.0 - slide) * slidePx, 0),
                              child: ClipRect(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: widthF,
                                  child: child,
                                ),
                              ),
                            ),
                          );
                        },
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodyStyle(
                            scale.fontBody,
                            fontWeight: FontWeight.w500,
                            color: fg,
                          ),
                        ),
                      );

                      final rowChild = Padding(
                        padding: EdgeInsets.only(
                          left: scale.rem(isAvatar ? 0.4375 : 0.75),
                          right: scale.rem(0.75),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            leadingAnimated,
                            SizedBox(width: scale.rem(0.875)),
                            Expanded(child: labelWidget),
                            if (addedCount > 0)
                              FadeTransition(
                                opacity: _labelCtrl,
                                child: Text(
                                  '+$addedCount',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: theme
                                      .bodyStyle(
                                        scale.fontAux,
                                        fontWeight: FontWeight.w600,
                                        color: isFocused ? fg.withValues(alpha: 0.65) : okColor,
                                      )
                                      .copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]),
                                ),
                              )
                            else if (isAvatar)
                              FadeTransition(
                                opacity: _labelCtrl,
                                child: EvIcon(
                                  EvIcons.gear,
                                  size: scale.rem(1.0),
                                  color: fg.withValues(alpha: 0.50),
                                  active: false,
                                ),
                              ),
                          ],
                        ),
                      );
                      if (rowBox.maxWidth < expandedInnerW) {
                        return OverflowBox(
                          alignment: Alignment.centerLeft,
                          minWidth: expandedInnerW,
                          maxWidth: expandedInnerW,
                          child: rowChild,
                        );
                      }
                      return rowChild;
                    },
                  ),
                  // Corner green dot in collapsed mode (Home) when zone has recent additions
                  if (!expanded && !tucked && addedCount > 0)
                    Positioned(
                      left: scale.rem(1.75),
                      top: scale.rem(0.5),
                      child: Container(
                        width: scale.rem(0.4375),
                        height: scale.rem(0.4375),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: okColor,
                          border: Border.all(
                            color: theme.bg.withValues(alpha: 0.85),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGenrePanel({
    required EvTheme theme,
    required EvScale scale,
    required NavState state,
    required ZoneTile zone,
    required List<NamedRef> genres,
    required double maxHeight,
  }) {
    final inGenres = state.focusArea == NavFocusArea.genres;
    final allFocused = inGenres && state.genreRow == 0 && state.genreColumn != 2;
    final shuffleFocused = inGenres && state.genreRow == 0 && state.genreColumn == 2;

    final allItem = EvGenreItem.all(
      key: Key('ev_genre_all_${zone.id}'),
      label: '全部${zone.name}',
      previewFocused: allFocused,
      onPressed: () {
        _hoverOpened = false;
        widget.onOpenAllZone?.call(zone);
      },
    );

    final shuffleItem = EvGenreItem.shuffle(
      key: Key('ev_genre_shuffle_${zone.id}'),
      previewFocused: shuffleFocused,
      onPressed: () {
        _hoverOpened = false;
        widget.onShuffleZone?.call(zone);
      },
    );

    final genreWidgets = <Widget>[
      for (var i = 0; i < genres.length; i++)
        EvGenreItem(
          key: Key('ev_genre_item_${zone.id}_${genres[i].id}'),
          label: genres[i].name,
          previewFocused: inGenres &&
              state.genreRow == (i ~/ 3) + 1 &&
              state.genreColumn == i % 3,
          onPressed: () {
            _hoverOpened = false;
            widget.onOpenGenre?.call(zone, genres[i]);
          },
        ),
    ];

    return ConstrainedBox(
      key: Key('ev_genre_panel_${zone.id}'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        child: EvGenrePanel(
          allItem: allItem,
          shuffleItem: shuffleItem,
          genreItems: genreWidgets,
        ),
      ),
    );
  }
}

class _SpinRingPainter extends CustomPainter {
  const _SpinRingPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: (size.shortestSide - 2.0) / 2,
    );
    canvas.drawArc(rect, 0, math.pi * 1.5, false, stroke);
  }

  @override
  bool shouldRepaint(_SpinRingPainter old) => old.color != color;
}

class _RailDownloadProgressPainter extends CustomPainter {
  const _RailDownloadProgressPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  final double progress;
  final Color trackColor;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final strokeW = math.max(1.75, size.shortestSide * 0.065);
    final radius = (size.shortestSide - strokeW) / 2;
    if (radius <= 0) return;

    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW;
    canvas.drawCircle(center, radius, track);

    final sweep = math.pi * 2 * (progress <= 0 ? 0.08 : progress.clamp(0.0, 1.0));
    final arc = Paint()
      ..color = arcColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_RailDownloadProgressPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.arcColor != arcColor;
}
