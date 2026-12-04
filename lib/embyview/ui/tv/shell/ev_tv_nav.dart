import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';

/// Destinations hosted inside [EvTvShellHost].
sealed class EvTvRoute {
  const EvTvRoute();

  bool get showsTopBar =>
      this is EvTvHomeRoute ||
      this is EvTvZoneRoute ||
      this is EvTvWallRoute ||
      this is EvTvSearchRoute ||
      this is EvTvSettingsRoute ||
      this is EvTvVocabRoute;

  String? get topTabId => switch (this) {
    EvTvHomeRoute() => 'home',
    EvTvZoneRoute(:final zoneId) => zoneId,
    EvTvSearchRoute() => 'search',
    EvTvWallRoute(:final zoneId, :final query) =>
        zoneId ?? switch (query.scope) { ZoneWallScope(:final zoneId) => zoneId, _ => null },
    _ => null,
  };

  String get routeKey => switch (this) {
    EvTvHomeRoute() => 'tv_home',
    EvTvZoneRoute(:final zoneId) => 'tv_zone:$zoneId',
    EvTvWallRoute(:final title) => 'tv_wall:${topTabId ?? ''}:${title ?? ''}',
    EvTvDetailRoute(:final itemId) => 'tv_detail:$itemId',
    EvTvCollectionRoute(:final collectionId) => 'tv_collection:$collectionId',
    EvTvPersonRoute(:final personId) => 'tv_person:$personId',
    EvTvSearchRoute(:final zoneId) => 'tv_search:${zoneId ?? ''}',
    EvTvSettingsRoute(:final initialSection) => 'tv_settings:${initialSection ?? ''}',
    EvTvUsersRoute() => 'tv_users',
    EvTvLoginRoute(:final initialStep) => 'tv_login:${initialStep ?? ''}',
    EvTvVocabRoute() => 'tv_vocab',
  };
}

final class EvTvHomeRoute extends EvTvRoute { const EvTvHomeRoute(); }
final class EvTvZoneRoute extends EvTvRoute { const EvTvZoneRoute(this.zoneId, {this.title}); final String zoneId; final String? title; }
final class EvTvWallRoute extends EvTvRoute { const EvTvWallRoute(this.query, {this.zoneId, this.title}); final WallQuery query; final String? zoneId, title; }
final class EvTvDetailRoute extends EvTvRoute { const EvTvDetailRoute(this.itemId); final String itemId; }
final class EvTvCollectionRoute extends EvTvRoute { const EvTvCollectionRoute(this.collectionId); final String collectionId; }
final class EvTvPersonRoute extends EvTvRoute { const EvTvPersonRoute(this.personId, {this.name, this.roleHint, this.sourceItem}); final String personId; final String? name, roleHint; final MediaCard? sourceItem; }
final class EvTvSearchRoute extends EvTvRoute { const EvTvSearchRoute({this.zoneId, this.initialQuery}); final String? zoneId, initialQuery; }
final class EvTvSettingsRoute extends EvTvRoute { const EvTvSettingsRoute({this.initialSection}); final String? initialSection; }
final class EvTvUsersRoute extends EvTvRoute { const EvTvUsersRoute(); }
final class EvTvLoginRoute extends EvTvRoute { const EvTvLoginRoute({this.initialStep, this.serverId}); final String? initialStep, serverId; }
final class EvTvVocabRoute extends EvTvRoute { const EvTvVocabRoute(); }

/// Page-scoped action widgets and focus nodes rendered on the right of [EvTvTopBar].
@immutable
class EvTvTopBarActions {
  const EvTvTopBarActions({
    this.actions = const [],
    this.focusNodes = const [],
  });

  static const EvTvTopBarActions empty = EvTvTopBarActions();

  final List<Widget> actions;
  final List<FocusNode> focusNodes;

  bool get isEmpty => actions.isEmpty;
  bool get isNotEmpty => actions.isNotEmpty;
}

/// Live entry on [EvTvNavController]'s page stack with per-route focus memory.
class EvTvRouteEntry {
  EvTvRouteEntry({required this.id, required this.route})
    : scopeNode = FocusScopeNode(debugLabel: 'ev_tv_route_${id}_${route.routeKey}');

  final int id;
  final EvTvRoute route;
  final FocusScopeNode scopeNode;
  FocusNode? savedFocus, lastContentFocus;
  bool Function()? onLocalBack;
  EvTvTopBarActions topBarActions = EvTvTopBarActions.empty;
  void dispose() => scopeNode.dispose();
}

/// Manages the TV page stack, per-route focus memory, modal idle blocking, and Back unwinding.
class EvTvNavController extends ChangeNotifier {
  EvTvNavController({EvTvRoute initialRoute = const EvTvHomeRoute(), List<ZoneTile> zones = const [], IdleService? idle})
    : _zones = List<ZoneTile>.unmodifiable(zones) {
    _idle = idle;
    _stack.add(EvTvRouteEntry(id: _nextId++, route: initialRoute));
  }

  final List<EvTvRouteEntry> _stack = [];
  final List<({Object token, VoidCallback onClose, FocusNode? opener})> _modals = [];
  List<ZoneTile> _zones;
  IdleService? _idle;
  int _nextId = 1;
  bool _disposed = false;
  final ValueNotifier<bool> _topBarHidden = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _returnArtworkDeferred = ValueNotifier<bool>(false);
  Timer? _returnArtworkTimer;
  ValueListenable<bool> get returnArtworkDeferred => _returnArtworkDeferred;

  List<EvTvRouteEntry> get stack => List<EvTvRouteEntry>.unmodifiable(_stack);
  EvTvRouteEntry get currentEntry => _stack.last;
  EvTvRoute get current => _stack.last.route;
  bool get canPop => _stack.length > 1;
  bool get hasOpenModal => _modals.isNotEmpty;
  bool get topBarHidden => _topBarHidden.value;
  ValueListenable<bool> get topBarHiddenListenable => _topBarHidden;
  List<ZoneTile> get zones => _zones;
  EvTvTopBarActions get currentTopBarActions => _stack.last.topBarActions;

  void setTopBarHidden(bool hidden) {
    if (_disposed || _topBarHidden.value == hidden) return;
    _topBarHidden.value = hidden;
  }

  void setTopBarActions(
    int layerId,
    List<Widget> actions, {
    List<FocusNode> focusNodes = const [],
  }) {
    if (_disposed) return;
    for (final e in _stack) {
      if (e.id == layerId) {
        e.topBarActions = EvTvTopBarActions(
          actions: List<Widget>.unmodifiable(actions),
          focusNodes: List<FocusNode>.unmodifiable(focusNodes),
        );
        if (e.id == _stack.last.id) notifyListeners();
        break;
      }
    }
  }

  void clearTopBarActions(int layerId) {
    if (_disposed) return;
    for (final e in _stack) {
      if (e.id == layerId) {
        if (e.topBarActions.isEmpty) return;
        e.topBarActions = EvTvTopBarActions.empty;
        if (e.id == _stack.last.id) notifyListeners();
        break;
      }
    }
  }

  void attachIdle(IdleService? idle) {
    if (identical(_idle, idle)) return;
    if (_modals.isNotEmpty) _idle?.setBlocked(IdleBlock.modal, false);
    _idle = idle;
    if (_modals.isNotEmpty) _idle?.setBlocked(IdleBlock.modal, true);
  }

  void setZones(List<ZoneTile> next) { _zones = List<ZoneTile>.unmodifiable(next); if (!_disposed) notifyListeners(); }

  void recordContentFocus(int layerId, FocusNode? node) {
    if (node == null) return;
    for (final e in _stack) { if (e.id == layerId) { e.lastContentFocus = node; break; } }
  }

  void push(EvTvRoute route, {bool preferContentFocus = false}) {
    if (_disposed) return;
    final cur = _stack.last;
    cur.savedFocus = preferContentFocus ? (cur.lastContentFocus ?? FocusManager.instance.primaryFocus) : (FocusManager.instance.primaryFocus ?? cur.lastContentFocus);
    final next = EvTvRouteEntry(id: _nextId++, route: route);
    _topBarHidden.value = false;
    _stack.add(next); notifyListeners(); _focusLater(next);
  }

  void selectTopTab(EvTvRoute route) {
    if (_disposed) return;
    if (route is EvTvHomeRoute) { goHome(); return; }
    if (current.routeKey == route.routeKey) return;
    if (_stack.length == 1) { push(route, preferContentFocus: true); return; }
    _topBarHidden.value = false;
    _stack.removeLast().dispose();
    final next = EvTvRouteEntry(id: _nextId++, route: route);
    _stack.add(next); notifyListeners(); _focusLater(next);
  }

  void openCard(MediaCard card) => push(card.kind == MediaKind.collection ? EvTvCollectionRoute(card.id) : EvTvDetailRoute(card.id));

  void goHome() => pop(toRoot: true);

  bool pop({bool toRoot = false}) {
    if (_disposed || _stack.length <= 1) return false;
    // Restore focus and draw the already-resident page before starting a new
    // image decode/upload. Consecutive Back presses extend the same gate.
    _returnArtworkTimer?.cancel();
    _returnArtworkDeferred.value = true;
    _returnArtworkTimer = Timer(EvDurations.medium, () {
      if (!_disposed) _returnArtworkDeferred.value = false;
    });
    _topBarHidden.value = false;
    if (toRoot) { while (_stack.length > 1) { _stack.removeLast().dispose(); } }
    else { _stack.removeLast().dispose(); }
    notifyListeners();
    final e = _stack.last;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || _stack.isEmpty || _stack.last.id != e.id) return;
      if (evTvFocusUsable(e.savedFocus)) { e.savedFocus!.requestFocus(); }
      else if (evTvFocusUsable(e.lastContentFocus)) { e.lastContentFocus!.requestFocus(); }
      else if (e.scopeNode.canRequestFocus) {
        (e.scopeNode.traversalDescendants.where(evTvFocusUsable).firstOrNull ?? e.scopeNode).requestFocus();
      }
    });
    return true;
  }

  Object openModal({required VoidCallback onClose, FocusNode? openerFocus}) {
    final token = Object();
    _modals.add((token: token, onClose: onClose, opener: openerFocus ?? FocusManager.instance.primaryFocus));
    _idle?.setBlocked(IdleBlock.modal, true);
    notifyListeners();
    return token;
  }

  bool closeModal({Object? token, bool restoreFocus = true}) {
    final idx = token == null ? _modals.length - 1 : _modals.indexWhere((m) => identical(m.token, token));
    if (idx < 0) return false;
    final removed = _modals.removeAt(idx);
    if (_modals.isEmpty) _idle?.setBlocked(IdleBlock.modal, false);
    if (token == null) removed.onClose();
    if (!_disposed) notifyListeners();
    if (restoreFocus && removed.opener != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (!_disposed && evTvFocusUsable(removed.opener)) removed.opener!.requestFocus(); });
    }
    return true;
  }

  bool handleBack() => closeModal() || (_stack.last.onLocalBack?.call() ?? false) || pop();

  void resetForAccountSwitch({EvTvRoute initial = const EvTvHomeRoute()}) {
    if (_disposed) return;
    if (_modals.isNotEmpty) {
      final copy = [..._modals]; _modals.clear(); _idle?.setBlocked(IdleBlock.modal, false);
      for (final m in copy) { m.onClose(); }
    }
    for (final e in _stack) { e.dispose(); }
    _topBarHidden.value = false;
    _stack..clear()..add(EvTvRouteEntry(id: _nextId++, route: initial));
    notifyListeners(); _focusLater(_stack.last);
  }

  void _focusLater(EvTvRouteEntry e) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_disposed && _stack.isNotEmpty && _stack.last.id == e.id && !e.scopeNode.hasFocus && e.scopeNode.canRequestFocus) e.scopeNode.requestFocus();
  });

  @override
  void dispose() {
    _disposed = true;
    _returnArtworkTimer?.cancel();
    _returnArtworkDeferred.dispose();
    if (_modals.isNotEmpty) { _idle?.setBlocked(IdleBlock.modal, false); _modals.clear(); }
    for (final e in _stack) { e.dispose(); }
    _stack.clear();
    _topBarHidden.dispose();
    super.dispose();
  }
}

/// Exposes TV services, navigation, hold-scroll, and top-bar handoff to pages.
class EvTvScope extends InheritedWidget {
  const EvTvScope({
    super.key, required this.services, required this.nav, required this.holdScroll,
    required this.requestTopBarFocus, required this.reportActivity, required super.child,
  });

  final EmbyViewServices services;
  final EvTvNavController nav;
  final EvTvHoldScrollController holdScroll;
  final VoidCallback requestTopBarFocus, reportActivity;

  static EvTvScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<EvTvScope>();
  static EvTvScope of(BuildContext context) => maybeOf(context)!;

  @override
  bool updateShouldNotify(EvTvScope old) =>
      !identical(old.services, services) || !identical(old.nav, nav) || !identical(old.holdScroll, holdScroll);
}
