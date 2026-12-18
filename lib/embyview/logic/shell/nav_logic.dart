// dart format width=120
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/media.dart';
import '../../contracts/services.dart';

/// Page descriptions only; hosts render these using their existing routes.
/// Use [NavLogic.selectChannel] for left-rail channels, [NavLogic.openPanelWall]
/// for its genre panel, and [NavLogic.push] for links inside a page.
sealed class NavDestination {
  const NavDestination();
}

final class NavHome extends NavDestination {
  const NavHome();
}

final class NavZone extends NavDestination {
  const NavZone(this.zoneId);
  final String zoneId;
}

final class NavSearch extends NavDestination {
  const NavSearch();
}

/// Global favorites channel identity; it has no zone and LB/RB does nothing.
/// Pass [query] to the normal wall logic for listing/facets. The favorites
/// scope is always locked, including after [NavLogic.updateWallQuery]; the
/// watched filter remains available to narrow these favorites further.
final class NavFavorites extends NavDestination {
  const NavFavorites({this._query = initialQuery});
  static const WallQuery initialQuery = (
    scope: WallScope.favorites(),
    sort: WallSort.title,
    sortOrder: null,
    watched: WatchFilter.all,
    genreId: null,
    years: null,
    technology: null,
  );
  final WallQuery _query;
  WallQuery get query => (
    scope: const WallScope.favorites(),
    sort: _query.sort,
    sortOrder: _query.sortOrder,
    watched: _query.watched,
    genreId: _query.genreId,
    years: _query.years,
    technology: _query.technology,
  );
}

final class NavWall extends NavDestination {
  const NavWall(this.query, {this.title});
  final WallQuery query;
  final String? title;
}

final class NavDetail extends NavDestination {
  const NavDetail(this.itemId);
  final String itemId;
}

final class NavCollection extends NavDestination {
  const NavCollection(this.collectionId);
  final String collectionId;
}

final class NavPerson extends NavDestination {
  const NavPerson(this.personId, {this.name, this.roleHint, this.sourceItem});
  final String personId;
  final String? name, roleHint;
  final MediaCard? sourceItem;
}

/// Other existing secondary pages (settings, downloads, vocabulary, etc.).
/// [key] belongs to the host's route table, never a server address.
final class NavPage extends NavDestination {
  const NavPage(this.key);
  final String key;
}

String? _destinationZone(NavDestination page) => switch (page) {
  NavZone(:final zoneId) => zoneId,
  NavWall(:final query) => switch (query.scope) {
    ZoneWallScope(:final zoneId) => zoneId,
    _ => null,
  },
  _ => null,
};

enum NavRailMode { collapsed, dots, expanded }

enum NavFocusArea { page, rail, genres }

enum NavRowKind { search, home, favorites, zone, downloads, avatar }

enum NavDot { none, added, downloading }

/// Stable rail row identity. Order is search, home, favorites, configured zones,
/// downloads, avatar. Focusing/hovering a row never changes the page.
final class NavRailRow {
  const NavRailRow(this.kind, {this.zoneId});
  final NavRowKind kind;
  final String? zoneId;
  @override
  bool operator ==(Object other) => other is NavRailRow && other.kind == kind && other.zoneId == zoneId;
  @override
  int get hashCode => Object.hash(kind, zoneId);
}

/// Back is an explicit UI instruction: for [scrollWallToTop], scroll the wall
/// and focus its sort/filter controls, then report the new top position on the
/// next press. This result never changes the stack itself.
enum NavBackResult { popped, scrollWallToTop, railExpanded, railCollapsed, confirmExit, none }

/// Host choice for Back at a channel root with the rail already expanded.
/// Secondary pages and search retain their existing collapse/pop behavior.
enum RootBackPolicy { collapseRail, confirmExit, system }

/// One event for each successful adjacent-zone step. Display for approximately
/// [displayDuration], restarting the host's timer when another event arrives.
/// Events are not retained in state and cannot replay during widget rebuilds.
final class NavZoneHint {
  const NavZoneHint(this.zoneId, this.name);
  final String zoneId, name;
  Duration get displayDuration => const Duration(milliseconds: 1400);
}

/// Immutable snapshot: root-first stack, rail presentation/focus, panel target,
/// lightweight data/loading/errors, and download placeholders for A5.
/// [genreColumn] is remembered across rail row changes; [genreRow] resets when
/// the panel target changes. Column indices are 0..2; top-row merged cells and
/// actual genre-list bounds are laid out/clamped by the host.
final class NavState {
  NavState._({
    required List<NavDestination> stack,
    required List<ZoneTile> zones,
    required this.railMode,
    required this.focusedRow,
    required this.focusArea,
    required this.genreColumn,
    required this.genreRow,
    required Map<String, ZoneRailInfo> rails,
    required Set<String> loadingRails,
    required Map<String, String> railErrors,
    required this.downloading,
    required Set<String> downloadingZoneIds,
  }) : stack = List.unmodifiable(stack),
       zones = List.unmodifiable(zones),
       rails = Map.unmodifiable(rails),
       loadingRails = Set.unmodifiable(loadingRails),
       railErrors = Map.unmodifiable(railErrors),
       downloadingZoneIds = Set.unmodifiable(downloadingZoneIds);

  final List<NavDestination> stack;
  final List<ZoneTile> zones;
  final NavRailMode railMode;
  final int focusedRow, genreColumn, genreRow;
  final NavFocusArea focusArea;
  final Map<String, ZoneRailInfo> rails;
  final Set<String> loadingRails;
  final Map<String, String> railErrors;
  final bool downloading;
  final Set<String> downloadingZoneIds;
  NavDestination get current => stack.last;
  bool get canPop => stack.length > 1;
  bool get isQuiet => current is! NavHome && current is! NavZone;
  List<NavRailRow> get rows => List.unmodifiable([
    const NavRailRow(NavRowKind.search),
    const NavRailRow(NavRowKind.home),
    const NavRailRow(NavRowKind.favorites),
    for (final zone in zones) NavRailRow(NavRowKind.zone, zoneId: zone.id),
    const NavRailRow(NavRowKind.downloads),
    const NavRailRow(NavRowKind.avatar),
  ]);

  /// Nearest enclosing channel/zone for the current-item icon, even on details.
  NavRailRow get activeRow {
    for (final page in stack.reversed) {
      switch (page) {
        case NavZone(:final zoneId):
          return NavRailRow(NavRowKind.zone, zoneId: zoneId);
        case NavWall(:final query):
          if (query.scope case ZoneWallScope(:final zoneId)) {
            return NavRailRow(NavRowKind.zone, zoneId: zoneId);
          }
        case NavSearch():
          return const NavRailRow(NavRowKind.search);
        case NavFavorites():
          return const NavRailRow(NavRowKind.favorites);
        case NavPage(key: 'downloads'):
          return const NavRailRow(NavRowKind.downloads);
        case NavHome():
          return const NavRailRow(NavRowKind.home);
        default:
          break;
      }
    }
    return const NavRailRow(NavRowKind.home);
  }

  String? get genreZoneId => railMode == NavRailMode.expanded ? rows[focusedRow].zoneId : null;

  /// Downloading takes visual precedence (thin spinning ring); the independent
  /// [rails] count remains available for expanded +N labels alongside it.
  NavDot dotFor(NavRailRow row) {
    if ((row.kind == NavRowKind.downloads && downloading) || downloadingZoneIds.contains(row.zoneId)) {
      return NavDot.downloading;
    }
    return (rails[row.zoneId]?.addedLast7Days ?? 0) > 0 ? NavDot.added : NavDot.none;
  }
}

/// Shared navigation rules, without widgets, input bindings, timers or routes.
/// Read [state], subscribe via ChangeNotifier, and send operations below.
///
/// The host must let an open overlay's focus fence consume short/held Back and
/// Left before calling this logic. [back] does not inspect/close overlays.
/// Recreate and dispose this object with its authorized server/user facade;
/// never carry its stack or rail snapshots across an account binding change.
/// Supply zones in Settings -> Zones order and call [setZones] after reordering.
/// Data failures never prevent expanding, focusing or collapsing the rail.
final class NavLogic extends ChangeNotifier {
  NavLogic({List<ZoneTile> zones = const [], EmbyViewData? data, this.rootBackPolicy = RootBackPolicy.collapseRail})
    : _data = data {
    _zones = List.of(zones);
  }

  /// Creates a [NavLogic] bound to [services]'s session-scoped data facade.
  factory NavLogic.forServices(
    EmbyViewServices services, {
    List<ZoneTile> zones = const [],
    RootBackPolicy rootBackPolicy = RootBackPolicy.collapseRail,
  }) => NavLogic(
    zones: zones.isNotEmpty ? zones : (services.data?.cachedZones() ?? const []),
    data: services.data,
    rootBackPolicy: rootBackPolicy,
  );

  final EmbyViewData? _data;
  final RootBackPolicy rootBackPolicy;
  final _stack = <NavDestination>[const NavHome()];
  late List<ZoneTile> _zones;
  final _rails = <String, ZoneRailInfo>{};
  final _loads = <String, Future<void>>{};
  final _errors = <String, String>{};
  final _hints = StreamController<NavZoneHint>.broadcast();
  bool _expanded = false, _disposed = false, _downloading = false;
  int _focusedRow = 1, _genreColumn = 0, _genreRow = 0;
  NavFocusArea _focusArea = NavFocusArea.page;
  Set<String> _downloadingZoneIds = {};
  // Only a panel-created wall's root follows it when LB/RB switches zones.
  bool _panelWall = false;

  NavState get state => NavState._(
    stack: _stack,
    zones: _zones,
    railMode: _expanded
        ? NavRailMode.expanded
        : _stack.last is NavHome
        ? NavRailMode.collapsed
        : NavRailMode.dots,
    focusedRow: _focusedRow,
    focusArea: _focusArea,
    genreColumn: _genreColumn,
    genreRow: _genreRow,
    rails: _rails,
    loadingRails: _loads.keys.toSet(),
    railErrors: _errors,
    downloading: _downloading,
    downloadingZoneIds: _downloadingZoneIds,
  );
  Stream<NavZoneHint> get zoneHints => _hints.stream;
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void _closeRail() {
    _expanded = false;
    _focusArea = NavFocusArea.page;
  }

  void _focusActiveRow() {
    final snapshot = state;
    final index = snapshot.rows.indexOf(snapshot.activeRow);
    _focusedRow = index < 0 ? 1 : index;
    _genreRow = 0;
  }

  /// Replaces the entire return history with home, zone, search or favorites.
  /// Call only when a left-rail channel is confirmed, never on focus/hover.
  void selectChannel(NavDestination channel) {
    if (_disposed) return;
    if (channel is! NavHome && channel is! NavZone && channel is! NavSearch && channel is! NavFavorites) {
      throw ArgumentError.value(channel, 'channel', 'Expected a rail channel');
    }
    _stack
      ..clear()
      ..add(channel);
    _panelWall = false;
    _closeRail();
    _focusActiveRow();
    _emit();
  }

  /// Opens a genre-panel wall as [owning zone, wall], discarding old channels
  /// and secondary history. [query.scope] must be ZoneWallScope. Back lands on
  /// that zone, including after an LB/RB step. Use null genreId for "全部".
  void openPanelWall(WallQuery query, {String? title}) {
    if (_disposed) return;
    final scope = query.scope;
    if (scope is! ZoneWallScope) throw ArgumentError('A panel wall needs a zone scope');
    _stack
      ..clear()
      ..add(NavZone(scope.zoneId))
      ..add(NavWall(query, title: title));
    _panelWall = true;
    _closeRail();
    _focusActiveRow();
    _emit();
  }

  /// Pushes page links (detail, collection, person, wall, or another secondary
  /// route). Back restores the exact preceding destination and query.
  void push(NavDestination page) {
    if (_disposed) return;
    _stack.add(page);
    _closeRail();
    _focusActiveRow();
    _emit();
  }

  /// Keeps a wall's current sort/filter edits in navigation before LB/RB.
  /// Does not push history. The host calls this when WallLogic applies edits.
  void updateWallQuery(WallQuery query, {String? title}) {
    if (_disposed) return;
    final current = _stack.last;
    if (current is! NavWall && current is! NavFavorites) return;
    _stack[_stack.length - 1] = current is NavFavorites ? NavFavorites(query: query) : NavWall(query, title: title);
    _emit();
  }

  /// Short Back after overlay fences: expanded rail follows [rootBackPolicy]
  /// only at a home/zone/favorites root, otherwise collapses first; a deep
  /// wall requests scrolling first; otherwise pop one secondary page. At a
  /// channel root it expands the rail (also gives search/favorites a way out).
  /// The host must supply the wall's actual [wallAtTop] on every wall press.
  NavBackResult back({bool wallAtTop = true}) {
    if (_disposed) return NavBackResult.none;
    if (_expanded) {
      final root = _stack.last;
      if (_stack.length == 1 && (root is NavHome || root is NavZone || root is NavFavorites)) {
        switch (rootBackPolicy) {
          case RootBackPolicy.confirmExit:
            return NavBackResult.confirmExit;
          case RootBackPolicy.system:
            return NavBackResult.none;
          case RootBackPolicy.collapseRail:
            break;
        }
      }
      collapseRail();
      return NavBackResult.railCollapsed;
    }
    if ((_stack.last is NavWall || _stack.last is NavFavorites) && !wallAtTop) return NavBackResult.scrollWallToTop;
    if (_stack.length > 1) {
      _stack.removeLast();
      if (_stack.length == 1) _panelWall = false;
      _focusActiveRow();
      _emit();
      return NavBackResult.popped;
    }
    expandRail();
    return NavBackResult.railExpanded;
  }

  /// Held Back clears history and rail selection, then returns home.
  void holdBack() {
    if (_disposed) return;
    _genreColumn = 0;
    selectChannel(const NavHome());
  }

  /// Called for Back at a root, Left at the page's leftmost column, or pointer
  /// entry at the left edge. Initially focuses the active channel/zone row.
  void expandRail() {
    if (_disposed || _expanded) return;
    _expanded = true;
    _focusArea = NavFocusArea.rail;
    _focusActiveRow();
    _emit();
  }

  /// Pointer exit/Back hides the panel and restores page focus presentation.
  void collapseRail() {
    if (_disposed || !_expanded) return;
    _closeRail();
    _emit();
  }

  /// Up/Down or hover selects a row for browsing. The panel follows its zone;
  /// the remembered three-column position survives moving between rail rows.
  void focusRailRow(int index) {
    if (_disposed || !_expanded) return;
    if (index < 0 || index >= state.rows.length) return;
    if (index != _focusedRow) _genreRow = 0;
    _focusedRow = index;
    _focusArea = NavFocusArea.rail;
    _emit();
  }

  /// Right from a zone row enters its panel, including an empty/loading panel
  /// (whose "全部" action must remain available). Non-zone rows return false.
  bool enterGenres() {
    if (_disposed || state.genreZoneId == null) return false;
    _focusArea = NavFocusArea.genres;
    _emit();
    return true;
  }

  /// Report the panel's resolved grid cell after directional movement.
  void focusGenreCell({required int row, required int column}) {
    if (_disposed || _focusArea != NavFocusArea.genres) return;
    if (row < 0 || column < 0 || column > 2) throw RangeError('Invalid genre grid cell');
    _genreRow = row;
    _genreColumn = column;
    _emit();
  }

  /// Left at the panel edge returns to its rail row without forgetting column.
  void leaveGenres() {
    if (_disposed || !_expanded) return;
    _focusArea = NavFocusArea.rail;
    _emit();
  }

  /// Previous/next configured zone; no wrap and no action on other page kinds.
  bool previousZone() => _stepZone(-1);
  bool nextZone() => _stepZone(1);
  bool _stepZone(int delta) {
    if (_disposed) return false;
    final page = _stack.last;
    final id = _destinationZone(page);
    final index = _zones.indexWhere((z) => z.id == id), next = index + delta;
    if (id == null || index < 0 || next < 0 || next >= _zones.length) return false;
    final zone = _zones[next];
    _stack[_stack.length - 1] = switch (page) {
      NavWall(:final query) => NavWall((
        scope: WallScope.zone(zone.id),
        sort: query.sort,
        sortOrder: query.sortOrder,
        watched: query.watched,
        genreId: null,
        years: query.years,
        technology: zone.supportsTechnologyFilters ? query.technology : null,
      )),
      _ => NavZone(zone.id),
    };
    // Genre and title are zone-specific. Keep sorting, watched/year and any
    // technical condition accepted by the target; Series/BoxSet-only zones
    // cannot apply a technical condition, so clear it there.
    if (_panelWall && _stack.length == 2) _stack[0] = NavZone(zone.id);
    _closeRail();
    _focusActiveRow();
    _emit();
    _hints.add(NavZoneHint(zone.id, zone.name));
    return true;
  }

  /// Replaces the ordered catalog without turning focus into navigation.
  /// Removed zone data is dropped; removing a zone still referenced by history
  /// returns home so the host never opens a now-inaccessible zone.
  void setZones(List<ZoneTile> zones) {
    if (_disposed) return;
    final focused = state.rows[_focusedRow];
    _zones = List.of(zones);
    final ids = zones.map((z) => z.id).toSet();
    _rails.removeWhere((id, _) => !ids.contains(id));
    _errors.removeWhere((id, _) => !ids.contains(id));
    final missing = _stack.any((p) {
      final id = _destinationZone(p);
      return id != null && !ids.contains(id);
    });
    if (missing) {
      holdBack();
      return;
    }
    final index = state.rows.indexOf(focused);
    _focusedRow = index < 0 ? 1 : index;
    if (index < 0) {
      _genreRow = 0;
      _focusArea = _expanded ? NavFocusArea.rail : NavFocusArea.page;
    }
    _emit();
  }

  /// Loads/retries one panel without blocking navigation. Errors are display
  /// text, successful results live in [NavState.rails]. Session ownership and
  /// refresh/concurrent-query semantics stay in EmbyViewData.zoneRail.
  Future<void> loadZoneRail(String zoneId, {bool refresh = false}) {
    if (_disposed || _data == null || !_zones.any((z) => z.id == zoneId)) return Future.value();
    final pending = _loads[zoneId];
    if (pending != null) return pending;
    _errors.remove(zoneId);
    late final Future<void> load;
    load = Future<void>(() async {
      try {
        final rail = await _data.zoneRail(zoneId, refresh: refresh);
        if (!_disposed && _zones.any((z) => z.id == zoneId)) _rails[zoneId] = rail;
      } catch (_) {
        if (!_disposed && _zones.any((z) => z.id == zoneId)) _errors[zoneId] = '分区类型加载失败，请重试';
      } finally {
        if (!_disposed && identical(_loads[zoneId], load)) {
          _loads.remove(zoneId);
          _emit();
        }
      }
    });
    _loads[zoneId] = load;
    _emit();
    return load;
  }

  /// Call after the home page becomes idle. Per-zone failures stay separate,
  /// so one unavailable zone does not hide other panels or block navigation.
  Future<void> prefetchZoneRails() => Future.wait([for (final zone in _zones) loadZoneRail(zone.id)]);

  /// Picks one random item from [zoneId] for the genre panel's 🔀 shuffle button.
  Future<MediaCard?> randomInZone(String zoneId) async {
    if (_disposed || _data == null) return null;
    try {
      return await _data.randomInZone(zoneId);
    } catch (_) {
      return null;
    }
  }

  /// A5 hook only; this class never starts or observes a download itself.
  void setDownloadActivity({required bool active, Set<String> zoneIds = const {}}) {
    if (_disposed) return;
    _downloading = active;
    _downloadingZoneIds = active ? Set.of(zoneIds) : {};
    _emit();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _loads.clear();
    _rails.clear();
    _errors.clear();
    unawaited(_hints.close());
    super.dispose();
  }
}
