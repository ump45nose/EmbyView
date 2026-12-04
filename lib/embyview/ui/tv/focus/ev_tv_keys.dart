import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum EvTvAction { up, down, left, right, select, back, playPause, menu, search, pagePrev, pageNext }

/// Maps TV remote, keyboard, and gamepad keys to unified [EvTvAction]s.
abstract final class EvTvGamepadMapper {
  static final Map<LogicalKeyboardKey, EvTvAction> _map = {
    LogicalKeyboardKey.arrowUp: EvTvAction.up, LogicalKeyboardKey.navigatePrevious: EvTvAction.up,
    LogicalKeyboardKey.arrowDown: EvTvAction.down, LogicalKeyboardKey.navigateNext: EvTvAction.down,
    LogicalKeyboardKey.arrowLeft: EvTvAction.left, LogicalKeyboardKey.arrowRight: EvTvAction.right,
    LogicalKeyboardKey.select: EvTvAction.select, LogicalKeyboardKey.enter: EvTvAction.select,
    LogicalKeyboardKey.numpadEnter: EvTvAction.select, LogicalKeyboardKey.gameButtonA: EvTvAction.select,
    LogicalKeyboardKey.goBack: EvTvAction.back, LogicalKeyboardKey.escape: EvTvAction.back,
    LogicalKeyboardKey.browserBack: EvTvAction.back, LogicalKeyboardKey.gameButtonB: EvTvAction.back,
    LogicalKeyboardKey.mediaPlayPause: EvTvAction.playPause, LogicalKeyboardKey.mediaPlay: EvTvAction.playPause,
    LogicalKeyboardKey.mediaPause: EvTvAction.playPause, LogicalKeyboardKey.gameButtonX: EvTvAction.playPause,
    LogicalKeyboardKey.contextMenu: EvTvAction.menu, LogicalKeyboardKey.gameButtonY: EvTvAction.menu,
    LogicalKeyboardKey.gameButtonStart: EvTvAction.menu,
    LogicalKeyboardKey.find: EvTvAction.search, LogicalKeyboardKey.gameButtonSelect: EvTvAction.search,
    LogicalKeyboardKey.channelUp: EvTvAction.pagePrev, LogicalKeyboardKey.pageUp: EvTvAction.pagePrev,
    LogicalKeyboardKey.gameButtonLeft1: EvTvAction.pagePrev,
    LogicalKeyboardKey.mediaRewind: EvTvAction.pagePrev,
    LogicalKeyboardKey.channelDown: EvTvAction.pageNext, LogicalKeyboardKey.pageDown: EvTvAction.pageNext,
    LogicalKeyboardKey.gameButtonRight1: EvTvAction.pageNext,
    LogicalKeyboardKey.mediaFastForward: EvTvAction.pageNext,
  };

  static EvTvAction? resolve(LogicalKeyboardKey key, {bool isEditingText = false}) =>
      _map[key] ??
      (!isEditingText && key == LogicalKeyboardKey.space
          ? EvTvAction.select
          : (!isEditingText && key == LogicalKeyboardKey.backspace ? EvTvAction.back : null));

  static EvTvAction? resolveEvent(KeyEvent event, {bool isEditingText = false, bool allowRepeat = false}) =>
      event is KeyDownEvent || (allowRepeat && event is KeyRepeatEvent)
      ? resolve(event.logicalKey, isEditingText: isEditingText)
      : null;

  static bool isDirectionalKey(LogicalKeyboardKey key) => switch (resolve(key)) {
    EvTvAction.up || EvTvAction.down || EvTvAction.left || EvTvAction.right => true,
    _ => false,
  };

  static bool isBackEvent(KeyEvent event, {bool isEditingText = false}) =>
      resolveEvent(event, isEditingText: isEditingText) == EvTvAction.back;

  static bool isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null && (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null);
  }
}
