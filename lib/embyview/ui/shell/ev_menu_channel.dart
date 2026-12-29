import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';

/// Canonical macOS system menu and global shortcut action identifiers.
abstract final class EvMenuAction {
  static const about = 'about';
  static const settings = 'settings';
  static const signOut = 'signOut';
  static const search = 'search';
  static const goHome = 'goHome';
  static const goZone1 = 'goZone1';
  static const goZone2 = 'goZone2';
  static const goZone3 = 'goZone3';
  static const goZone4 = 'goZone4';
  static const goZone5 = 'goZone5';
  static const commandPalette = 'commandPalette';
  static const back = 'back';

  static const playPause = 'playPause';
  static const seekBack10 = 'seekBack10';
  static const seekForward10 = 'seekForward10';
  static const previousCue = 'previousCue';
  static const nextCue = 'nextCue';
  static const nextEpisode = 'nextEpisode';
  static const subtitlePanel = 'subtitlePanel';
  static const aiSubtitle = 'aiSubtitle';
  static const toggleAnime4k = 'toggleAnime4k';
  static const toggleFullscreen = 'toggleFullscreen';

  static const shortcuts = 'shortcuts';
  static const exportDiagnostics = 'exportDiagnostics';
  static const pickList = 'pickList';
  static const markForDeletion = 'markForDeletion';

  static const List<String> zoneActions = [
    goZone1,
    goZone2,
    goZone3,
    goZone4,
    goZone5,
  ];

  static const List<String> playbackActions = [
    playPause,
    seekBack10,
    seekForward10,
    previousCue,
    nextCue,
    nextEpisode,
    subtitlePanel,
    aiSubtitle,
    toggleAnime4k,
    toggleFullscreen,
  ];

  static int? zoneIndexFor(String action) {
    final idx = zoneActions.indexOf(action);
    return idx >= 0 ? idx : null;
  }

  static bool isPlaybackAction(String action) =>
      playbackActions.contains(action);
}

/// Origin of a dispatched menu / shortcut action, used for cross-source deduplication.
enum EvMenuActionSource { menu, keyboard, programmatic }

/// Active player control hooks invoked by the macOS "播放" menu bar actions.
@immutable
class EvPlayerMenuDelegate {
  const EvPlayerMenuDelegate({
    required this.togglePlayPause,
    required this.seekBack10,
    required this.seekForward10,
    this.previousCue,
    this.nextCue,
    required this.nextEpisode,
    required this.toggleSubtitlePanel,
    required this.triggerAiSubtitle,
    required this.toggleAnime4k,
    required this.toggleFullscreen,
    this.handleBack,
    this.closePlayer,
    this.isFailed,
    this.markForDeletion,
    this.togglePickList,
  });

  final VoidCallback togglePlayPause;
  final VoidCallback seekBack10;
  final VoidCallback seekForward10;
  final VoidCallback? previousCue;
  final VoidCallback? nextCue;
  final VoidCallback nextEpisode;
  final VoidCallback toggleSubtitlePanel;
  final VoidCallback triggerAiSubtitle;
  final VoidCallback toggleAnime4k;
  final VoidCallback toggleFullscreen;
  final VoidCallback? handleBack;
  final VoidCallback? closePlayer;
  final bool Function()? isFailed;
  final bool Function()? markForDeletion;
  final bool Function()? togglePickList;

  bool dispatch(String action) {
    if (isFailed?.call() == true && action != EvMenuAction.toggleFullscreen) {
      return false;
    }
    switch (action) {
      case EvMenuAction.playPause:
        togglePlayPause();
        return true;
      case EvMenuAction.seekBack10:
        seekBack10();
        return true;
      case EvMenuAction.seekForward10:
        seekForward10();
        return true;
      case EvMenuAction.previousCue:
        if (previousCue == null) return false;
        previousCue!();
        return true;
      case EvMenuAction.nextCue:
        if (nextCue == null) return false;
        nextCue!();
        return true;
      case EvMenuAction.nextEpisode:
        nextEpisode();
        return true;
      case EvMenuAction.subtitlePanel:
        toggleSubtitlePanel();
        return true;
      case EvMenuAction.aiSubtitle:
        triggerAiSubtitle();
        return true;
      case EvMenuAction.toggleAnime4k:
        toggleAnime4k();
        return true;
      case EvMenuAction.toggleFullscreen:
        toggleFullscreen();
        return true;
      default:
        return false;
    }
  }
}

typedef EvMenuActionHandler = bool Function(
  String action,
  EvMenuActionSource source,
);

/// Bridges macOS native menu bar (`embyview/menu`) and app-level shortcut
/// dispatch to the currently active EmbyView shell, with cross-source
/// deduplication so native menu key equivalents and Flutter key handlers
/// never fire twice for the same keypress.
class EvMenuChannel {
  EvMenuChannel._();

  static final EvMenuChannel instance = EvMenuChannel._();
  static const String channelName = 'embyview/menu';
  static const MethodChannel _channel = MethodChannel(channelName);
  static const Duration defaultDedupeWindow = Duration(milliseconds: 180);

  bool _attached = false;
  bool _recordingShortcut = false;
  final _handlers = <Object, EvMenuActionHandler>{};
  Object? _rootToken;
  DateTime Function() _clock = DateTime.now;
  String? _lastAction;
  EvMenuActionSource? _lastSource;
  DateTime? _lastAt;
  KeyEvent? _lastKeyEvent;

  /// True while the user is actively recording a new key binding in Settings.
  /// Global shortcut dispatchers ignore key events while recording.
  bool get isRecordingShortcut => _recordingShortcut;

  void setRecordingShortcut(bool recording) {
    if (_recordingShortcut == recording) return;
    _recordingShortcut = recording;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    _ensureAttached();
    unawaited(
      _channel
          .invokeMethod<void>('setRecordingShortcut', <String, Object>{
            'recording': recording,
          })
          .catchError((_) {}),
    );
  }

  void _ensureAttached() {
    if (_attached) return;
    _attached = true;
    _channel.setMethodCallHandler(_onMethodCall);
  }

  /// Registers the active menu action receiver. A temporary child (phone
  /// player or downloads) can retain the mounted shell underneath it.
  /// A new root replaces only the root binding, below all live children.
  Object registerHandler(
    EvMenuActionHandler handler, {
    bool restorePrevious = false,
  }) {
    _ensureAttached();
    final token = Object();
    if (!restorePrevious) {
      _handlers.remove(_rootToken);
      _rootToken = token;
    }
    _handlers[token] = handler;
    return token;
  }

  void unregisterHandler(Object token) {
    _handlers.remove(token);
    if (identical(token, _rootToken)) _rootToken = null;
  }

  bool get hasHandler => _handlers.isNotEmpty;

  @visibleForTesting
  void configureClockForTesting(DateTime Function()? clock) {
    _clock = clock ?? DateTime.now;
    _lastAction = null;
    _lastSource = null;
    _lastAt = null;
    _lastKeyEvent = null;
  }

  bool _shouldDedupe(
    String action,
    EvMenuActionSource source,
    KeyEvent? keyEvent,
  ) {
    if (source == EvMenuActionSource.programmatic) return false;
    if (keyEvent != null &&
        _lastAction == action &&
        identical(keyEvent, _lastKeyEvent)) {
      return true;
    }
    final lastAt = _lastAt;
    if (lastAt == null || _lastAction != action || _lastSource == null) {
      return false;
    }
    if (_lastSource == source || _lastSource == EvMenuActionSource.programmatic) {
      return false;
    }
    return _clock().difference(lastAt) < defaultDedupeWindow;
  }

  /// Dispatches from the top child down to the root until handled.
  /// Returns `true` if handled or intentionally deduplicated.
  bool dispatchAction(
    String action, {
    EvMenuActionSource source = EvMenuActionSource.programmatic,
    KeyEvent? keyEvent,
  }) {
    if (_shouldDedupe(action, source, keyEvent)) {
      return true;
    }
    if (source != EvMenuActionSource.programmatic) {
      _lastAction = action;
      _lastSource = source;
      _lastAt = _clock();
      _lastKeyEvent = keyEvent;
    }
    final tokens = [
      ..._handlers.keys.where((token) => token != _rootToken).toList().reversed,
      ?_rootToken,
    ];
    for (final token in tokens) {
      // A handler can unregister another layer while handling an action.
      if (_handlers[token]?.call(action, source) == true) return true;
    }
    return false;
  }

  Future<dynamic> _onMethodCall(MethodCall call) async {
    if (call.method != 'menuAction') return null;
    final args = call.arguments;
    final action = args is Map ? args['action']?.toString() : args?.toString();
    if (action == null || action.isEmpty) return false;
    return dispatchAction(action, source: EvMenuActionSource.menu);
  }

  /// A null value restores the menu's default outside playback.
  Future<void> syncNextEpisode(bool? enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    try {
      await _channel.invokeMethod<void>('setNextEpisodeEnabled', enabled);
    } catch (_) {}
  }

  Future<void> syncActiveDownloads(int count) async {
    try {
      await _channel.invokeMethod<void>('updateActiveDownloads', count);
    } catch (_) {}
  }

  /// Updates the native "前往" zone menu item titles (⌘2–⌘6) to reflect the
  /// active user's configured zones. Safe no-op outside macOS or in unit tests.
  Future<void> syncZones(List<ZoneTile> zones) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    _ensureAttached();
    try {
      await _channel.invokeMethod<void>('updateZones', <String, Object>{
        'names': [for (final z in zones.take(5)) z.name],
      });
    } catch (_) {}
  }

  /// Syncs configurable browse menu key equivalents to the macOS menu bar.
  Future<void> syncShortcuts(ShortcutBindings shortcuts) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
    _ensureAttached();
    const menuMapped = [
      (ShortcutAction.openSettings, 'settings'),
      (ShortcutAction.openSearch, 'search'),
      (ShortcutAction.commandPalette, 'commandPalette'),
      (ShortcutAction.navigateBack, 'back'),
      (ShortcutAction.toggleShortcuts, 'shortcuts'),
    ];
    final payload = <String, Object?>{};
    for (final (action, menuKey) in menuMapped) {
      final b = shortcuts.bindingFor(action);
      final eq = b?.macMenuKeyEquivalent;
      if (b == null || eq == null) {
        payload[menuKey] = null;
      } else {
        payload[menuKey] = <String, Object>{
          'key': eq,
          'meta': b.meta,
          'control': b.control,
          'alt': b.alt,
          'shift': b.shift,
        };
      }
    }
    try {
      await _channel.invokeMethod<void>('updateShortcuts', payload);
    } catch (_) {}
  }
}

/// Returns `true` when the primary focus is inside an [EditableText] field.
bool evIsTextInputFocused() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null || !ctx.mounted) return false;
  if (ctx.widget is EditableText) return true;
  return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Maps a hardware [KeyDownEvent] to an [EvMenuAction] identifier for EmbyView
/// browsing screens. Explicitly ignores `F1` (macOS brightness key) and suppresses
/// bare `?` while a text input is focused.
String? evResolveShellMenuAction(
  KeyEvent event, {
  required bool isEditingText,
  ShortcutBindings shortcuts = const ShortcutBindings.defaults(),
  HardwareKeyboard? keyboard,
}) {
  if (event is! KeyDownEvent) return null;
  if (EvMenuChannel.instance.isRecordingShortcut) return null;
  final key = event.logicalKey;
  if (key == LogicalKeyboardKey.f1) return null;

  final hw = keyboard ?? HardwareKeyboard.instance;
  final primary = hw.isMetaPressed || hw.isControlPressed;
  final alt = hw.isAltPressed;
  final shift = hw.isShiftPressed;

  if (key == LogicalKeyboardKey.escape) {
    return EvMenuAction.back;
  }

  // Configurable browse/window shortcuts (skip single-key non-modifier bindings
  // while typing in a text field so text entry is never hijacked).
  final matched = shortcuts.matchBrowseAction(event, keyboard: hw);
  if (matched != null) {
    final binding = shortcuts.bindingFor(matched);
    final hasMod = binding != null && (binding.meta || binding.control || binding.alt);
    if (hasMod || !isEditingText) {
      return switch (matched) {
        ShortcutAction.openSettings => EvMenuAction.settings,
        ShortcutAction.openSearch => EvMenuAction.search,
        ShortcutAction.commandPalette => EvMenuAction.commandPalette,
        ShortcutAction.navigateBack => EvMenuAction.back,
        ShortcutAction.toggleShortcuts => EvMenuAction.shortcuts,
        ShortcutAction.togglePickList => EvMenuAction.pickList,
        // ⌘⌫ clears the line while typing.
        ShortcutAction.markForDeletion => isEditingText ? null : EvMenuAction.markForDeletion,
        _ => null,
      };
    }
  }

  // Fixed zone shortcuts (⌘1..⌘6).
  if (primary && !alt && !shift) {
    if (key == LogicalKeyboardKey.digit1) return EvMenuAction.goHome;
    if (key == LogicalKeyboardKey.digit2) return EvMenuAction.goZone1;
    if (key == LogicalKeyboardKey.digit3) return EvMenuAction.goZone2;
    if (key == LogicalKeyboardKey.digit4) return EvMenuAction.goZone3;
    if (key == LogicalKeyboardKey.digit5) return EvMenuAction.goZone4;
    if (key == LogicalKeyboardKey.digit6) return EvMenuAction.goZone5;
  }

  // Bare `?` remains a convenient quick alias for the shortcuts overlay unless
  // editing text or `toggleShortcuts` was explicitly unbound.
  if (!primary &&
      !alt &&
      !isEditingText &&
      shortcuts.bindingFor(ShortcutAction.toggleShortcuts) != null) {
    final isQuestion = key == LogicalKeyboardKey.question ||
        event.character == '?' ||
        (key == LogicalKeyboardKey.slash && shift);
    if (isQuestion) {
      return EvMenuAction.shortcuts;
    }
  }

  return null;
}
