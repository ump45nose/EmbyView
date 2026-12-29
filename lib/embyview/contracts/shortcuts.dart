import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Functional area where a keyboard shortcut is active.
enum ShortcutScope { browse, playback, learning }

/// All user-configurable keyboard shortcut actions in EmbyView.
enum ShortcutAction {
  // Playback (active in player at all times)
  playPause,
  seekBackward,
  seekForward,
  previousEpisode,
  nextEpisode,
  previousCue,
  nextCue,
  volumeUp,
  volumeDown,
  toggleMute,
  toggleSubtitleMenu,
  toggleAudioMenu,
  speedDown,
  speedUp,
  speedReset,
  toggleFullscreen,
  toggleScreenLock,
  toggleLearningMode,

  // Learning mode (active in player; learningPeek also enters foreign-only mode)
  learningPeek,
  learningLoopCue,
  learningCycleMask,
  learningAutoPause,
  learningWordFocus,

  // Browse & Window (active outside player)
  openSearch,
  commandPalette,
  navigateBack,
  openSettings,
  toggleShortcuts,
  togglePickList,
  markForDeletion,
}

/// Static metadata describing a configurable [ShortcutAction].
@immutable
class ShortcutActionSpec {
  const ShortcutActionSpec({
    required this.action,
    required this.scope,
    required this.label,
    required this.defaultBinding,
    this.subtitle,
  });

  final ShortcutAction action;
  final ShortcutScope scope;
  final String label;
  final String? subtitle;
  final ShortcutBinding defaultBinding;
}

/// Returns `true` if [key] is a modifier key that cannot stand alone as a shortcut.
bool evIsModifierKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.meta ||
    key == LogicalKeyboardKey.metaLeft ||
    key == LogicalKeyboardKey.metaRight ||
    key == LogicalKeyboardKey.control ||
    key == LogicalKeyboardKey.controlLeft ||
    key == LogicalKeyboardKey.controlRight ||
    key == LogicalKeyboardKey.alt ||
    key == LogicalKeyboardKey.altLeft ||
    key == LogicalKeyboardKey.altRight ||
    key == LogicalKeyboardKey.shift ||
    key == LogicalKeyboardKey.shiftLeft ||
    key == LogicalKeyboardKey.shiftRight ||
    key == LogicalKeyboardKey.capsLock ||
    key == LogicalKeyboardKey.fn ||
    key == LogicalKeyboardKey.fnLock ||
    key == LogicalKeyboardKey.hyper ||
    key == LogicalKeyboardKey.superKey;

/// Maps shifted symbol logical keys back to their base key when Shift is held
/// so recording and matching behave consistently across keyboard layouts.
LogicalKeyboardKey _normalizeLogicalKey(LogicalKeyboardKey key, bool shift) {
  if (key == LogicalKeyboardKey.numpadEnter) return LogicalKeyboardKey.enter;
  if (!shift) return key;
  if (key == LogicalKeyboardKey.question) return LogicalKeyboardKey.slash;
  if (key == LogicalKeyboardKey.braceLeft) return LogicalKeyboardKey.bracketLeft;
  if (key == LogicalKeyboardKey.braceRight) return LogicalKeyboardKey.bracketRight;
  if (key == LogicalKeyboardKey.less) return LogicalKeyboardKey.comma;
  if (key == LogicalKeyboardKey.greater) return LogicalKeyboardKey.period;
  if (key == LogicalKeyboardKey.colon) return LogicalKeyboardKey.semicolon;
  if (key == LogicalKeyboardKey.quote) return LogicalKeyboardKey.quoteSingle;
  if (key == LogicalKeyboardKey.underscore) return LogicalKeyboardKey.minus;
  if (key == LogicalKeyboardKey.add) return LogicalKeyboardKey.equal;
  if (key == LogicalKeyboardKey.bar) return LogicalKeyboardKey.backslash;
  if (key == LogicalKeyboardKey.tilde) return LogicalKeyboardKey.backquote;
  return key;
}

/// A single keyboard shortcut chord (key + modifier flags).
@immutable
class ShortcutBinding {
  const ShortcutBinding({
    required this.keyId,
    this.meta = false,
    this.control = false,
    this.alt = false,
    this.shift = false,
  });

  factory ShortcutBinding.key(
    LogicalKeyboardKey key, {
    bool meta = false,
    bool control = false,
    bool alt = false,
    bool shift = false,
  }) => ShortcutBinding(
    keyId: _normalizeLogicalKey(key, shift).keyId,
    meta: meta,
    control: control,
    alt: alt,
    shift: shift,
  );

  final int keyId;
  final bool meta;
  final bool control;
  final bool alt;
  final bool shift;

  LogicalKeyboardKey get logicalKey =>
      LogicalKeyboardKey.findKeyByKeyId(keyId) ?? LogicalKeyboardKey(keyId);

  /// Creates a binding from a hardware [KeyDownEvent], or returns `null` if the
  /// key is a standalone modifier or otherwise unbindable.
  static ShortcutBinding? fromKeyEvent(
    KeyEvent event, {
    HardwareKeyboard? keyboard,
  }) {
    if (event is! KeyDownEvent) return null;
    final rawKey = event.logicalKey;
    if (evIsModifierKey(rawKey)) return null;
    final hw = keyboard ?? HardwareKeyboard.instance;
    final shift = hw.isShiftPressed;
    final key = _normalizeLogicalKey(rawKey, shift);
    return ShortcutBinding(
      keyId: key.keyId,
      meta: hw.isMetaPressed,
      control: hw.isControlPressed,
      alt: hw.isAltPressed,
      shift: shift,
    );
  }

  /// Returns a human-readable validation error if this binding is reserved by
  /// the OS or core navigation, or `null` when allowed for [scope].
  String? validationError(ShortcutScope scope) {
    final key = logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      return 'Esc 用于取消和返回，不能设置为快捷键。';
    }
    if (key == LogicalKeyboardKey.f1) {
      return 'F1 为系统保留键，不能设置为快捷键。';
    }
    if (meta && !control && !alt && !shift) {
      if (key == LogicalKeyboardKey.keyQ ||
          key == LogicalKeyboardKey.keyM ||
          key == LogicalKeyboardKey.keyH) {
        return '「$shortLabel」为系统保留快捷键，不能修改。';
      }
      if (scope == ShortcutScope.browse &&
          (key == LogicalKeyboardKey.keyC ||
              key == LogicalKeyboardKey.keyV ||
              key == LogicalKeyboardKey.keyX ||
              key == LogicalKeyboardKey.keyZ ||
              key == LogicalKeyboardKey.keyA)) {
        return '「$shortLabel」用于文本编辑，不能分配给浏览快捷键。';
      }
      if (scope == ShortcutScope.browse &&
          (key == LogicalKeyboardKey.digit1 ||
              key == LogicalKeyboardKey.digit2 ||
              key == LogicalKeyboardKey.digit3 ||
              key == LogicalKeyboardKey.digit4 ||
              key == LogicalKeyboardKey.digit5 ||
              key == LogicalKeyboardKey.digit6)) {
        return '「$shortLabel」已固定用于切换首页和分区。';
      }
    }
    if (scope == ShortcutScope.browse && !meta && !control && !alt) {
      if (key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.space) {
        return '浏览页的「$shortLabel」用于焦点导航和一瞥，请搭配修饰键（如 ⌘）。';
      }
    }
    return null;
  }

  /// Matches a [KeyEvent] against this chord.
  ///
  /// When [acceptControlAsMeta] is true and this binding uses `⌘` without `⌃`,
  /// `⌃` is also accepted as an alias for `⌘` (supporting tests and non-macOS
  /// keyboards).
  bool matches(
    KeyEvent event, {
    HardwareKeyboard? keyboard,
    bool acceptControlAsMeta = false,
  }) {
    final hw = keyboard ?? HardwareKeyboard.instance;
    final evMeta = hw.isMetaPressed;
    final evCtrl = hw.isControlPressed;
    final evAlt = hw.isAltPressed;
    final evShift = hw.isShiftPressed;
    final evKey = _normalizeLogicalKey(event.logicalKey, evShift);
    if (evKey.keyId != keyId) return false;
    if (evAlt != alt || evShift != shift) return false;
    if (acceptControlAsMeta && meta && !control) {
      return (evMeta && !evCtrl) || (evCtrl && !evMeta);
    }
    return evMeta == meta && evCtrl == control;
  }

  /// Space-separated keycap tokens consumed by `EvKeycapSequence`.
  String toKeycapSpec() {
    final tokens = <String>[
      if (control) '⌃',
      if (alt) '⌥',
      if (shift) '⇧',
      if (meta) '⌘',
      _keyDisplayLabel(logicalKey),
    ];
    return tokens.join(' ');
  }

  /// Compact single-string label for tooltips and toast messages, e.g. `⌘F` or `[`.
  String get shortLabel {
    final mods = [
      if (control) '⌃',
      if (alt) '⌥',
      if (shift) '⇧',
      if (meta) '⌘',
    ].join();
    return '$mods${_keyDisplayLabel(logicalKey)}';
  }

  /// Native macOS `NSMenuItem.keyEquivalent` string if representable, else `null`.
  String? get macMenuKeyEquivalent {
    final key = logicalKey;
    final id = key.keyId;
    // ASCII letters a-z
    if (id >= LogicalKeyboardKey.keyA.keyId &&
        id <= LogicalKeyboardKey.keyZ.keyId) {
      return String.fromCharCode(id);
    }
    // ASCII digits 0-9
    if (id >= LogicalKeyboardKey.digit0.keyId &&
        id <= LogicalKeyboardKey.digit9.keyId) {
      return String.fromCharCode(id);
    }
    const map = <int, String>{
      0x0000002c: ',',
      0x0000002e: '.',
      0x0000002f: '/',
      0x0000003b: ';',
      0x00000027: "'",
      0x0000005b: '[',
      0x0000005d: ']',
      0x0000002d: '-',
      0x0000003d: '=',
      0x0000005c: '\\',
      0x00000060: '`',
      0x00000020: ' ',
    };
    return map[id];
  }

  Map<String, Object?> toJson() => {
    'keyId': keyId,
    if (meta) 'meta': true,
    if (control) 'control': true,
    if (alt) 'alt': true,
    if (shift) 'shift': true,
  };

  static ShortcutBinding? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['keyId'];
    if (id is! int || id <= 0) return null;
    final shift = raw['shift'] == true;
    final key = _normalizeLogicalKey(
      LogicalKeyboardKey.findKeyByKeyId(id) ?? LogicalKeyboardKey(id),
      shift,
    );
    if (evIsModifierKey(key)) return null;
    return ShortcutBinding(
      keyId: key.keyId,
      meta: raw['meta'] == true,
      control: raw['control'] == true,
      alt: raw['alt'] == true,
      shift: shift,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ShortcutBinding &&
          other.keyId == keyId &&
          other.meta == meta &&
          other.control == control &&
          other.alt == alt &&
          other.shift == shift);

  @override
  int get hashCode => Object.hash(keyId, meta, control, alt, shift);

  @override
  String toString() => 'ShortcutBinding($shortLabel)';
}

String _keyDisplayLabel(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.space) return '空格';
  if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
    return '回车';
  }
  if (key == LogicalKeyboardKey.escape) return 'Esc';
  if (key == LogicalKeyboardKey.tab) return 'Tab';
  if (key == LogicalKeyboardKey.backspace) return '⌫';
  if (key == LogicalKeyboardKey.delete) return '⌦';
  if (key == LogicalKeyboardKey.arrowLeft) return '←';
  if (key == LogicalKeyboardKey.arrowRight) return '→';
  if (key == LogicalKeyboardKey.arrowUp) return '↑';
  if (key == LogicalKeyboardKey.arrowDown) return '↓';
  if (key == LogicalKeyboardKey.bracketLeft) return '[';
  if (key == LogicalKeyboardKey.bracketRight) return ']';
  if (key == LogicalKeyboardKey.comma) return ',';
  if (key == LogicalKeyboardKey.period) return '.';
  if (key == LogicalKeyboardKey.slash) return '/';
  if (key == LogicalKeyboardKey.question) return '?';
  if (key == LogicalKeyboardKey.semicolon) return ';';
  if (key == LogicalKeyboardKey.quoteSingle) return "'";
  if (key == LogicalKeyboardKey.minus) return '-';
  if (key == LogicalKeyboardKey.equal) return '=';
  if (key == LogicalKeyboardKey.backslash) return '\\';
  if (key == LogicalKeyboardKey.backquote) return '`';
  if (key == LogicalKeyboardKey.home) return 'Home';
  if (key == LogicalKeyboardKey.end) return 'End';
  if (key == LogicalKeyboardKey.pageUp) return 'PgUp';
  if (key == LogicalKeyboardKey.pageDown) return 'PgDn';
  final label = key.keyLabel;
  if (label.isNotEmpty) {
    return label.length == 1 ? label.toUpperCase() : label;
  }
  return key.debugName ?? 'Key';
}

/// Complete catalog of all configurable shortcuts with their defaults and labels.
final List<ShortcutActionSpec> evShortcutActionSpecs = List.unmodifiable([
  // Playback
  ShortcutActionSpec(
    action: ShortcutAction.playPause,
    scope: ShortcutScope.playback,
    label: '播放 / 暂停',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.space),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.seekBackward,
    scope: ShortcutScope.playback,
    label: '后退 10 秒',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.arrowLeft),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.seekForward,
    scope: ShortcutScope.playback,
    label: '前进 10 秒',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.arrowRight),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.previousEpisode,
    scope: ShortcutScope.playback,
    label: '上一集 / 上一部',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyN, shift: true),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.nextEpisode,
    scope: ShortcutScope.playback,
    label: '下一集 / 下一部',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyN),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.previousCue,
    scope: ShortcutScope.playback,
    label: '上一句',
    subtitle: '回退到上一句字幕（当前句播放超过 1.2 秒先重播本句）',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.bracketLeft),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.nextCue,
    scope: ShortcutScope.playback,
    label: '下一句',
    subtitle: '跳转到下一句字幕',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.bracketRight),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.volumeUp,
    scope: ShortcutScope.playback,
    label: '调大音量',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.arrowUp),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.volumeDown,
    scope: ShortcutScope.playback,
    label: '调小音量',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.arrowDown),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.toggleMute,
    scope: ShortcutScope.playback,
    label: '静音',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyM),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.toggleSubtitleMenu,
    scope: ShortcutScope.playback,
    label: '字幕',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyC),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.toggleAudioMenu,
    scope: ShortcutScope.playback,
    label: '音轨',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyV),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.speedDown,
    scope: ShortcutScope.playback,
    label: '减慢倍速',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.minus),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.speedUp,
    scope: ShortcutScope.playback,
    label: '加快倍速',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.equal),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.speedReset,
    scope: ShortcutScope.playback,
    label: '恢复原速',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.digit0),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.toggleFullscreen,
    scope: ShortcutScope.playback,
    label: '全屏',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyF),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.toggleLearningMode,
    scope: ShortcutScope.playback,
    label: '外语学习',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyL),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.toggleScreenLock,
    scope: ShortcutScope.playback,
    label: '锁定 / 解锁画面',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyK),
  ),

  // Learning mode
  ShortcutActionSpec(
    action: ShortcutAction.learningPeek,
    scope: ShortcutScope.learning,
    label: '偷看字幕 / 切换仅外语',
    subtitle: '仅外语或盲听时按住偷看；其余状态下按下直接切到仅外语',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyP),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.learningLoopCue,
    scope: ShortcutScope.learning,
    label: '单句复读',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyR),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.learningCycleMask,
    scope: ShortcutScope.learning,
    label: '切换字幕遮罩',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyH),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.learningAutoPause,
    scope: ShortcutScope.learning,
    label: '句末自动暂停',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyA),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.learningWordFocus,
    scope: ShortcutScope.learning,
    label: '键盘选词',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyW),
  ),

  // Browse & Window
  ShortcutActionSpec(
    action: ShortcutAction.openSearch,
    scope: ShortcutScope.browse,
    label: '搜索',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyF, meta: true),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.commandPalette,
    scope: ShortcutScope.browse,
    label: '命令面板',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyK, meta: true),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.navigateBack,
    scope: ShortcutScope.browse,
    label: '后退',
    defaultBinding: ShortcutBinding.key(
      LogicalKeyboardKey.bracketLeft,
      meta: true,
    ),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.openSettings,
    scope: ShortcutScope.browse,
    label: '设置',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.comma, meta: true),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.toggleShortcuts,
    scope: ShortcutScope.browse,
    label: '快捷键速查',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.slash, meta: true),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.togglePickList,
    scope: ShortcutScope.browse,
    label: '片单',
    subtitle: '在影视墙和播放时列出片名；播剧集时打开选集',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.keyL, meta: true),
  ),
  ShortcutActionSpec(
    action: ShortcutAction.markForDeletion,
    scope: ShortcutScope.browse,
    label: '删除 / 撤销删除',
    subtitle: '对选中的片子生效，播放时对正在播的片子生效',
    defaultBinding: ShortcutBinding.key(LogicalKeyboardKey.backspace, meta: true),
  ),
]);

final Map<ShortcutAction, ShortcutActionSpec> _kSpecsByAction = {
  for (final spec in evShortcutActionSpecs) spec.action: spec,
};

/// Returns the static specification for [action].
ShortcutActionSpec shortcutActionSpec(ShortcutAction action) =>
    _kSpecsByAction[action]!;

/// Immutable map of user shortcut overrides layered over defaults.
///
/// Only non-default entries are stored in [overrides]; a `null` value inside
/// [overrides] explicitly marks that action as unbound.
@immutable
class ShortcutBindings {
  const ShortcutBindings._(this.overrides);

  const ShortcutBindings.defaults() : overrides = const {};

  factory ShortcutBindings.fromOverrides(
    Map<ShortcutAction, ShortcutBinding?> overrides,
  ) {
    if (overrides.isEmpty) return const ShortcutBindings.defaults();
    final cleaned = <ShortcutAction, ShortcutBinding?>{};
    for (final entry in overrides.entries) {
      final spec = shortcutActionSpec(entry.key);
      if (entry.value != spec.defaultBinding) {
        cleaned[entry.key] = entry.value;
      }
    }
    return cleaned.isEmpty
        ? const ShortcutBindings.defaults()
        : ShortcutBindings._(Map.unmodifiable(cleaned));
  }

  final Map<ShortcutAction, ShortcutBinding?> overrides;

  bool get hasCustomizations => overrides.isNotEmpty;

  bool isCustomized(ShortcutAction action) => overrides.containsKey(action);

  /// Effective binding for [action], or `null` when explicitly unbound.
  ShortcutBinding? bindingFor(ShortcutAction action) {
    if (overrides.containsKey(action)) return overrides[action];
    return shortcutActionSpec(action).defaultBinding;
  }

  /// Keycap spec for [action], or `''` when unbound.
  String keycapSpecFor(ShortcutAction action) =>
      bindingFor(action)?.toKeycapSpec() ?? '';

  /// Compact tooltip label for [action], or `null` when unbound.
  String? shortLabelFor(ShortcutAction action) =>
      bindingFor(action)?.shortLabel;

  /// Appends ` (KEY)` to [base] when [action] has an active binding.
  String tooltipWithKey(String base, ShortcutAction action) {
    final key = shortLabelFor(action);
    return key == null || key.isEmpty ? base : '$base ($key)';
  }

  /// Appends ` · KEY` to [base] when [action] has an active binding (v2 style).
  String tooltipDotKey(String base, ShortcutAction action) {
    final key = shortLabelFor(action);
    return key == null || key.isEmpty ? base : '$base · $key';
  }

  /// Whether two scopes share the same live input domain and thus can conflict.
  static bool scopesConflict(ShortcutScope a, ShortcutScope b) {
    if (a == b) return true;
    final aPlayer = a == ShortcutScope.playback || a == ShortcutScope.learning;
    final bPlayer = b == ShortcutScope.playback || b == ShortcutScope.learning;
    return aPlayer && bPlayer;
  }

  /// Browse actions the player answers to as well.
  static const _alsoInPlayer = {
    ShortcutAction.togglePickList,
    ShortcutAction.markForDeletion,
  };

  static bool _actionsConflict(ShortcutAction a, ShortcutAction b) {
    final aScope = shortcutActionSpec(a).scope, bScope = shortcutActionSpec(b).scope;
    return scopesConflict(aScope, bScope) ||
        (_alsoInPlayer.contains(a) && bScope != ShortcutScope.browse) ||
        (_alsoInPlayer.contains(b) && aScope != ShortcutScope.browse);
  }

  /// Returns another action in the same conflict domain currently bound to
  /// [candidate], or `null` if there is no conflict.
  ShortcutAction? findConflict(ShortcutAction action, ShortcutBinding candidate) {
    for (final spec in evShortcutActionSpecs) {
      if (spec.action == action) continue;
      if (!_actionsConflict(action, spec.action)) continue;
      if (bindingFor(spec.action) == candidate) {
        return spec.action;
      }
    }
    return null;
  }

  bool matches(
    ShortcutAction action,
    KeyEvent event, {
    HardwareKeyboard? keyboard,
    bool acceptControlAsMeta = false,
  }) {
    final binding = bindingFor(action);
    if (binding == null) return false;
    return binding.matches(
      event,
      keyboard: keyboard,
      acceptControlAsMeta: acceptControlAsMeta,
    );
  }

  /// Resolves a player-domain shortcut action for [event].
  ///
  /// Learning-only actions (other than `learningPeek`, which can enter
  /// foreign-only mode directly) only match when [learningEnabled] is true.
  ShortcutAction? matchPlayerAction(
    KeyEvent event, {
    required bool learningEnabled,
    HardwareKeyboard? keyboard,
  }) {
    for (final spec in evShortcutActionSpecs) {
      if (spec.scope == ShortcutScope.browse) continue;
      if (spec.scope == ShortcutScope.learning &&
          spec.action != ShortcutAction.learningPeek &&
          !learningEnabled) {
        continue;
      }
      if (matches(spec.action, event, keyboard: keyboard)) {
        return spec.action;
      }
    }
    return null;
  }

  /// Resolves a browse-domain shortcut action for [event].
  ShortcutAction? matchBrowseAction(
    KeyEvent event, {
    HardwareKeyboard? keyboard,
  }) {
    for (final spec in evShortcutActionSpecs) {
      if (spec.scope != ShortcutScope.browse) continue;
      if (matches(
        spec.action,
        event,
        keyboard: keyboard,
        acceptControlAsMeta: true,
      )) {
        return spec.action;
      }
    }
    return null;
  }

  ShortcutBindings withBinding(
    ShortcutAction action,
    ShortcutBinding? binding, {
    bool clearConflicts = false,
  }) {
    final next = Map<ShortcutAction, ShortcutBinding?>.of(overrides);
    if (clearConflicts && binding != null) {
      for (final spec in evShortcutActionSpecs) {
        if (spec.action == action) continue;
        if (!_actionsConflict(action, spec.action)) continue;
        if (bindingFor(spec.action) == binding) {
          next[spec.action] = null;
        }
      }
    }
    if (binding == shortcutActionSpec(action).defaultBinding) {
      next.remove(action);
    } else {
      next[action] = binding;
    }
    return ShortcutBindings.fromOverrides(next);
  }

  ShortcutBindings resetAction(ShortcutAction action) {
    if (!overrides.containsKey(action)) return this;
    final next = Map<ShortcutAction, ShortcutBinding?>.of(overrides)
      ..remove(action);
    return ShortcutBindings.fromOverrides(next);
  }

  ShortcutBindings resetAll() => const ShortcutBindings.defaults();

  Map<String, Object?> toJson() => {
    for (final entry in overrides.entries)
      entry.key.name: entry.value?.toJson(),
  };

  static ShortcutBindings fromJson(Object? raw) {
    if (raw is! Map) return const ShortcutBindings.defaults();
    final overrides = <ShortcutAction, ShortcutBinding?>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final action = ShortcutAction.values
          .where((a) => a.name == key)
          .firstOrNull;
      if (action == null) continue;
      final value = entry.value;
      if (value == null) {
        overrides[action] = null;
        continue;
      }
      final binding = ShortcutBinding.fromJson(value);
      if (binding != null &&
          binding.validationError(shortcutActionSpec(action).scope) == null) {
        overrides[action] = binding;
      }
    }
    return ShortcutBindings.fromOverrides(overrides);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ShortcutBindings && mapEquals(other.overrides, overrides));

  @override
  int get hashCode => Object.hashAllUnordered([
    for (final e in overrides.entries) Object.hash(e.key, e.value),
  ]);
}
