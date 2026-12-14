import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Unified navigation actions mapped from keyboard, TV remote, and gamepad keys.
enum EvNavAction {
  up,
  down,
  left,
  right,
  select,
  back,
  playPause,
  menu,
  search,
  prevZone,
  nextZone,
}

/// Intent: navigate back / dismiss current overlay or return one level.
class EvBackIntent extends Intent {
  const EvBackIntent();
}

/// Intent: long-press back -> return directly to Home.
class EvBackHoldIntent extends Intent {
  const EvBackHoldIntent();
}

/// Intent: switch to previous zone (`LB` / `[` / `PageUp` / `Channel-`).
class EvPrevZoneIntent extends Intent {
  const EvPrevZoneIntent();
}

/// Intent: switch to next zone (`RB` / `]` / `PageDown` / `Channel+`).
class EvNextZoneIntent extends Intent {
  const EvNextZoneIntent();
}

/// Intent: open contextual menu (e.g. poster wall filter; keyboard `F` / `Menu` / `Y`).
class EvMenuIntent extends Intent {
  const EvMenuIntent();
}

/// Default shortcut bindings for EmbyView navigation intents.
///
/// Single-character keys (`F`, `[`, `]`) are paired with actions that check
/// `!EvKeyMapper.isTextInputFocused()` in [Action.isEnabled] so typing in an
/// [EditableText] is never intercepted.
const Map<ShortcutActivator, Intent> evDefaultNavShortcuts =
    <ShortcutActivator, Intent>{
      SingleActivator(LogicalKeyboardKey.arrowUp):
          DirectionalFocusIntent(TraversalDirection.up),
      SingleActivator(LogicalKeyboardKey.navigatePrevious):
          DirectionalFocusIntent(TraversalDirection.up),
      SingleActivator(LogicalKeyboardKey.arrowDown):
          DirectionalFocusIntent(TraversalDirection.down),
      SingleActivator(LogicalKeyboardKey.navigateNext):
          DirectionalFocusIntent(TraversalDirection.down),
      SingleActivator(LogicalKeyboardKey.arrowLeft):
          DirectionalFocusIntent(TraversalDirection.left),
      SingleActivator(LogicalKeyboardKey.arrowRight):
          DirectionalFocusIntent(TraversalDirection.right),
      SingleActivator(LogicalKeyboardKey.escape): EvBackIntent(),
      SingleActivator(LogicalKeyboardKey.goBack): EvBackIntent(),
      SingleActivator(LogicalKeyboardKey.browserBack): EvBackIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonB): EvBackIntent(),
      SingleActivator(LogicalKeyboardKey.bracketLeft): EvPrevZoneIntent(),
      SingleActivator(LogicalKeyboardKey.pageUp): EvPrevZoneIntent(),
      SingleActivator(LogicalKeyboardKey.channelDown): EvPrevZoneIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonLeft1): EvPrevZoneIntent(),
      SingleActivator(LogicalKeyboardKey.bracketRight): EvNextZoneIntent(),
      SingleActivator(LogicalKeyboardKey.pageDown): EvNextZoneIntent(),
      SingleActivator(LogicalKeyboardKey.channelUp): EvNextZoneIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonRight1): EvNextZoneIntent(),
      SingleActivator(LogicalKeyboardKey.keyF): EvMenuIntent(),
      SingleActivator(LogicalKeyboardKey.contextMenu): EvMenuIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonY): EvMenuIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonStart): EvMenuIntent(),
    };

/// Navigation shortcuts excluding back keys, used when [EvFocusRoot] handles
/// short-press vs long-press back via KeyDown/KeyUp timing.
const Map<ShortcutActivator, Intent> evNavShortcutsWithoutBack =
    <ShortcutActivator, Intent>{
      SingleActivator(LogicalKeyboardKey.arrowUp):
          DirectionalFocusIntent(TraversalDirection.up),
      SingleActivator(LogicalKeyboardKey.navigatePrevious):
          DirectionalFocusIntent(TraversalDirection.up),
      SingleActivator(LogicalKeyboardKey.arrowDown):
          DirectionalFocusIntent(TraversalDirection.down),
      SingleActivator(LogicalKeyboardKey.navigateNext):
          DirectionalFocusIntent(TraversalDirection.down),
      SingleActivator(LogicalKeyboardKey.arrowLeft):
          DirectionalFocusIntent(TraversalDirection.left),
      SingleActivator(LogicalKeyboardKey.arrowRight):
          DirectionalFocusIntent(TraversalDirection.right),
      SingleActivator(LogicalKeyboardKey.bracketLeft): EvPrevZoneIntent(),
      SingleActivator(LogicalKeyboardKey.pageUp): EvPrevZoneIntent(),
      SingleActivator(LogicalKeyboardKey.channelDown): EvPrevZoneIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonLeft1): EvPrevZoneIntent(),
      SingleActivator(LogicalKeyboardKey.bracketRight): EvNextZoneIntent(),
      SingleActivator(LogicalKeyboardKey.pageDown): EvNextZoneIntent(),
      SingleActivator(LogicalKeyboardKey.channelUp): EvNextZoneIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonRight1): EvNextZoneIntent(),
      SingleActivator(LogicalKeyboardKey.keyF): EvMenuIntent(),
      SingleActivator(LogicalKeyboardKey.contextMenu): EvMenuIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonY): EvMenuIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonStart): EvMenuIntent(),
    };

/// Maps keyboard, TV remote, and gamepad keys to unified [EvNavAction]s.
abstract final class EvKeyMapper {
  static final Map<LogicalKeyboardKey, EvNavAction> _map = {
    LogicalKeyboardKey.arrowUp: EvNavAction.up,
    LogicalKeyboardKey.navigatePrevious: EvNavAction.up,
    LogicalKeyboardKey.arrowDown: EvNavAction.down,
    LogicalKeyboardKey.navigateNext: EvNavAction.down,
    LogicalKeyboardKey.arrowLeft: EvNavAction.left,
    LogicalKeyboardKey.arrowRight: EvNavAction.right,
    LogicalKeyboardKey.select: EvNavAction.select,
    LogicalKeyboardKey.enter: EvNavAction.select,
    LogicalKeyboardKey.numpadEnter: EvNavAction.select,
    LogicalKeyboardKey.gameButtonA: EvNavAction.select,
    LogicalKeyboardKey.goBack: EvNavAction.back,
    LogicalKeyboardKey.escape: EvNavAction.back,
    LogicalKeyboardKey.browserBack: EvNavAction.back,
    LogicalKeyboardKey.gameButtonB: EvNavAction.back,
    LogicalKeyboardKey.mediaPlayPause: EvNavAction.playPause,
    LogicalKeyboardKey.mediaPlay: EvNavAction.playPause,
    LogicalKeyboardKey.mediaPause: EvNavAction.playPause,
    LogicalKeyboardKey.gameButtonX: EvNavAction.playPause,
    LogicalKeyboardKey.contextMenu: EvNavAction.menu,
    LogicalKeyboardKey.gameButtonY: EvNavAction.menu,
    LogicalKeyboardKey.gameButtonStart: EvNavAction.menu,
    LogicalKeyboardKey.find: EvNavAction.search,
    LogicalKeyboardKey.gameButtonSelect: EvNavAction.search,
    LogicalKeyboardKey.channelDown: EvNavAction.prevZone,
    LogicalKeyboardKey.pageUp: EvNavAction.prevZone,
    LogicalKeyboardKey.gameButtonLeft1: EvNavAction.prevZone,
    LogicalKeyboardKey.channelUp: EvNavAction.nextZone,
    LogicalKeyboardKey.pageDown: EvNavAction.nextZone,
    LogicalKeyboardKey.gameButtonRight1: EvNavAction.nextZone,
  };

  static EvNavAction? resolve(
    LogicalKeyboardKey key, {
    bool isEditingText = false,
  }) {
    final direct = _map[key];
    if (direct != null) return direct;
    if (isEditingText) return null;
    if (key == LogicalKeyboardKey.space) return EvNavAction.select;
    if (key == LogicalKeyboardKey.backspace) return EvNavAction.back;
    if (key == LogicalKeyboardKey.keyF) return EvNavAction.menu;
    if (key == LogicalKeyboardKey.bracketLeft) return EvNavAction.prevZone;
    if (key == LogicalKeyboardKey.bracketRight) return EvNavAction.nextZone;
    return null;
  }

  static EvNavAction? resolveEvent(
    KeyEvent event, {
    bool isEditingText = false,
    bool allowRepeat = false,
  }) => event is KeyDownEvent || (allowRepeat && event is KeyRepeatEvent)
      ? resolve(event.logicalKey, isEditingText: isEditingText)
      : null;

  static TraversalDirection? directionFor(LogicalKeyboardKey key) =>
      switch (resolve(key)) {
        EvNavAction.up => TraversalDirection.up,
        EvNavAction.down => TraversalDirection.down,
        EvNavAction.left => TraversalDirection.left,
        EvNavAction.right => TraversalDirection.right,
        _ => null,
      };

  static bool isDirectionalKey(LogicalKeyboardKey key) =>
      directionFor(key) != null;

  /// Returns `true` for keys that indicate keyboard / remote / gamepad focus
  /// navigation and should reveal the focus ring immediately.
  static bool isNavigationInputKey(LogicalKeyboardKey key) {
    if (isDirectionalKey(key)) return true;
    if (key == LogicalKeyboardKey.tab) return true;
    return switch (resolve(key)) {
      EvNavAction.select ||
      EvNavAction.back ||
      EvNavAction.menu ||
      EvNavAction.prevZone ||
      EvNavAction.nextZone ||
      EvNavAction.search => true,
      _ => false,
    };
  }

  static bool isBackKey(LogicalKeyboardKey key, {bool isEditingText = false}) =>
      resolve(key, isEditingText: isEditingText) == EvNavAction.back;

  static bool isBackEvent(KeyEvent event, {bool isEditingText = false}) =>
      resolveEvent(event, isEditingText: isEditingText) == EvNavAction.back;

  static bool isActivateKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.space ||
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.gameButtonA;

  static bool isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null || !ctx.mounted) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }
}
