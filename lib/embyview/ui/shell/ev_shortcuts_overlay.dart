import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_fence.dart';
import 'package:moonfin/embyview/ui/living_room/ev_gamepad_keycap.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// A single shortcut row shared between the quick-reference overlay (`shortcuts`)
/// and Settings -> Shortcuts (`settings:shortcuts`).
@immutable
class EvShortcutEntry {
  const EvShortcutEntry({required this.keys, required this.label});

  /// Space-separated tokens matching `KEYS` / `kcap()` in `.spec/mockups/proto.js`.
  /// Tokens `'或'`, `'…'`, and `'未设置'` render as muted text; all others render as keycaps.
  final String keys;
  final String label;
}

/// A column / group of related shortcuts.
@immutable
class EvShortcutGroup {
  const EvShortcutGroup({required this.title, required this.items});

  final String title;
  final List<EvShortcutEntry> items;
}

/// Fixed browse navigation shortcuts that cannot be remapped.
const List<EvShortcutEntry> evFixedBrowseShortcuts = [
  EvShortcutEntry(keys: '← → ↑ ↓', label: '移动焦点'),
  EvShortcutEntry(keys: '回车', label: '打开'),
  EvShortcutEntry(keys: '空格', label: '一瞥：预览选中的片子'),
  EvShortcutEntry(keys: 'Esc', label: '返回上一页、关掉弹层'),
  EvShortcutEntry(keys: '⌘ 1 … ⌘ 6', label: '首页和各分区'),
];

/// Fixed macOS window/system shortcuts that cannot be remapped.
const List<EvShortcutEntry> evFixedWindowShortcuts = [
  EvShortcutEntry(keys: '⌘ M', label: '最小化'),
  EvShortcutEntry(keys: '⌘ Q', label: '退出 EmbyView'),
];

/// Builds shortcut reference groups reflecting the user's active [shortcuts].
List<EvShortcutGroup> evBuildShortcutGroups([
  ShortcutBindings shortcuts = const ShortcutBindings.defaults(),
]) {
  String keysFor(ShortcutAction action) {
    final spec = shortcuts.keycapSpecFor(action);
    return spec.isEmpty ? '未设置' : spec;
  }

  EvShortcutEntry entryFor(ShortcutAction action, {String? keysOverride}) =>
      EvShortcutEntry(
        keys: keysOverride ?? keysFor(action),
        label: shortcutActionSpec(action).label,
      );

  final toggleKey = shortcuts.keycapSpecFor(ShortcutAction.toggleShortcuts);
  final shortcutsSpec = toggleKey.isEmpty ? '未设置' : '? 或 $toggleKey';

  return [
    EvShortcutGroup(
      title: '浏览',
      items: [
        ...evFixedBrowseShortcuts.take(4),
        entryFor(ShortcutAction.openSearch),
        entryFor(ShortcutAction.commandPalette),
        evFixedBrowseShortcuts[4],
        entryFor(ShortcutAction.navigateBack),
      ],
    ),
    EvShortcutGroup(
      title: '窗口',
      items: [
        entryFor(ShortcutAction.openSettings),
        entryFor(ShortcutAction.toggleShortcuts, keysOverride: shortcutsSpec),
        ...evFixedWindowShortcuts,
      ],
    ),
    EvShortcutGroup(
      title: '播放',
      items: [
        entryFor(ShortcutAction.playPause),
        entryFor(ShortcutAction.seekBackward),
        entryFor(ShortcutAction.seekForward),
        entryFor(ShortcutAction.previousEpisode),
        entryFor(ShortcutAction.nextEpisode),
        entryFor(ShortcutAction.toggleSubtitleMenu),
        entryFor(ShortcutAction.toggleAudioMenu),
        entryFor(ShortcutAction.volumeUp),
        entryFor(ShortcutAction.volumeDown),
        entryFor(ShortcutAction.toggleMute),
        entryFor(ShortcutAction.toggleFullscreen),
        entryFor(ShortcutAction.toggleLearningMode),
        entryFor(ShortcutAction.toggleScreenLock),
      ],
    ),
    EvShortcutGroup(
      title: '倍速',
      items: [
        entryFor(ShortcutAction.speedDown),
        entryFor(ShortcutAction.speedUp),
        entryFor(ShortcutAction.speedReset),
      ],
    ),
    EvShortcutGroup(
      title: '学习模式',
      items: [
        entryFor(ShortcutAction.previousCue),
        entryFor(ShortcutAction.nextCue),
        entryFor(ShortcutAction.learningLoopCue),
        entryFor(ShortcutAction.learningPeek),
        entryFor(ShortcutAction.learningCycleMask),
        entryFor(ShortcutAction.learningAutoPause),
        entryFor(ShortcutAction.learningWordFocus),
      ],
    ),
  ];
}

/// Shared default shortcut catalog.
const List<EvShortcutGroup> evShortcutGroups = [
  EvShortcutGroup(
    title: '浏览',
    items: [
      EvShortcutEntry(keys: '← → ↑ ↓', label: '移动焦点'),
      EvShortcutEntry(keys: '回车', label: '打开'),
      EvShortcutEntry(keys: '空格', label: '一瞥：预览选中的片子'),
      EvShortcutEntry(keys: 'Esc', label: '返回上一页、关掉弹层'),
      EvShortcutEntry(keys: '⌘ F', label: '搜索'),
      EvShortcutEntry(keys: '⌘ K', label: '命令面板'),
      EvShortcutEntry(keys: '⌘ 1 … ⌘ 6', label: '首页和各分区'),
      EvShortcutEntry(keys: '⌘ [', label: '后退'),
    ],
  ),
  EvShortcutGroup(
    title: '窗口',
    items: [
      EvShortcutEntry(keys: '⌘ ,', label: '设置'),
      EvShortcutEntry(keys: '? 或 ⌘ /', label: '快捷键速查'),
      EvShortcutEntry(keys: '⌘ M', label: '最小化'),
      EvShortcutEntry(keys: '⌘ Q', label: '退出 EmbyView'),
    ],
  ),
  EvShortcutGroup(
    title: '播放',
    items: [
      EvShortcutEntry(keys: '空格', label: '播放 / 暂停'),
      EvShortcutEntry(keys: '←', label: '后退 10 秒'),
      EvShortcutEntry(keys: '→', label: '前进 10 秒'),
      EvShortcutEntry(keys: '⇧ N', label: '上一集'),
      EvShortcutEntry(keys: 'N', label: '下一集'),
      EvShortcutEntry(keys: 'C', label: '字幕'),
      EvShortcutEntry(keys: 'V', label: '音轨'),
      EvShortcutEntry(keys: '↑', label: '调大音量'),
      EvShortcutEntry(keys: '↓', label: '调小音量'),
      EvShortcutEntry(keys: 'M', label: '静音'),
      EvShortcutEntry(keys: 'F', label: '全屏'),
      EvShortcutEntry(keys: 'L', label: '学习模式'),
      EvShortcutEntry(keys: 'K', label: '锁定 / 解锁画面'),
    ],
  ),
  EvShortcutGroup(
    title: '倍速',
    items: [
      EvShortcutEntry(keys: '-', label: '减慢倍速'),
      EvShortcutEntry(keys: '=', label: '加快倍速'),
      EvShortcutEntry(keys: '0', label: '恢复原速'),
    ],
  ),
  EvShortcutGroup(
    title: '学习模式',
    items: [
      EvShortcutEntry(keys: '[', label: '上一句'),
      EvShortcutEntry(keys: ']', label: '下一句'),
      EvShortcutEntry(keys: 'R', label: '单句复读'),
      EvShortcutEntry(keys: 'P', label: '偷看字幕 / 切换仅外语'),
      EvShortcutEntry(keys: 'H', label: '切换字幕遮罩'),
      EvShortcutEntry(keys: 'A', label: '句末自动暂停'),
      EvShortcutEntry(keys: 'W', label: '键盘选词'),
    ],
  ),
];

/// Renders a single keycap (`kbd`) mirroring `.spec/mockups/proto.css` L1283-1284.
class EvKeycap extends StatelessWidget {
  const EvKeycap(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final bg = t.isPaper ? const Color(0xFFFFFFFF) : t.fill2;
    final borderColor = t.isPaper ? const Color(0xFFDEDBCF) : t.line;
    final bottomEdge = t.isPaper ? const Color(0xFFE8E6DC) : t.fill3;
    final radius = BorderRadius.circular(s.rem(0.4375));

    return Container(
      constraints: BoxConstraints(
        minWidth: s.rem(1.875),
        minHeight: s.rem(1.875),
      ),
      height: s.rem(1.875),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 2,
            child: ColoredBox(color: bottomEdge),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: s.rem(0.5)),
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: t.bodyStyle(
                s.font(0.875),
                fontWeight: FontWeight.w600,
                color: t.ink,
                height: 1.0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Renders a sequence of keycaps and connector words (`.kc`) matching `kcap()` in `proto.js`.
class EvKeycapSequence extends StatelessWidget {
  const EvKeycapSequence(this.spec, {super.key});

  final String spec;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final tokens = spec.split(' ').where((tok) => tok.isNotEmpty).toList();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < tokens.length; i++) ...[
          if (i > 0) SizedBox(width: s.rem(0.3125)),
          if (tokens[i] == '或' || tokens[i] == '…' || tokens[i] == '未设置')
            Padding(
              padding: EdgeInsets.symmetric(horizontal: s.rem(0.125)),
              child: Text(
                tokens[i],
                maxLines: 1,
                softWrap: false,
                style: t.bodyStyle(s.font(0.875), color: t.ink3),
              ),
            )
          else
            EvKeycap(tokens[i]),
        ],
      ],
    );
  }
}

/// Active tab inside [EvShortcutsOverlay].
enum EvShortcutsTab { keyboard, gamepad }

/// Full-screen centered keyboard / gamepad shortcut quick-reference card
/// (`shortcuts`) matching `.keys`, `.kcard`, `.kcard.pad`, `.khead`, `.kcols`,
/// `.krow`, and `.kfoot` in `proto.css`.
class EvShortcutsOverlay extends StatefulWidget {
  const EvShortcutsOverlay({
    super.key,
    required this.onClose,
    this.visible = true,
    this.onExitComplete,
    this.groups,
    this.shortcuts,
    this.initialTab = EvShortcutsTab.keyboard,
    this.showGamepadTab = false,
    this.gamepadProfile = EvGamepadProfile.ds5,
  });

  final VoidCallback onClose;
  final bool visible;
  final VoidCallback? onExitComplete;
  final List<EvShortcutGroup>? groups;
  final ShortcutBindings? shortcuts;
  final EvShortcutsTab initialTab;
  final bool showGamepadTab;
  final EvGamepadProfile gamepadProfile;

  @override
  State<EvShortcutsOverlay> createState() => _EvShortcutsOverlayState();
}

/// Keeps [EvShortcutsOverlay] mounted across open/close transitions so both
/// enter (fade + spring scale) and exit (reverse fade + scale) animate cleanly.
class EvShortcutsOverlayHost extends StatefulWidget {
  const EvShortcutsOverlayHost({
    super.key,
    required this.open,
    required this.onClose,
    this.fenceFocus = false,
    this.onExitComplete,
    this.groups,
    this.shortcuts,
    this.initialTab = EvShortcutsTab.keyboard,
    this.showGamepadTab = false,
    this.gamepadProfile = EvGamepadProfile.ds5,
  });

  final bool open;
  final VoidCallback onClose;
  final bool fenceFocus;
  final VoidCallback? onExitComplete;
  final List<EvShortcutGroup>? groups;
  final ShortcutBindings? shortcuts;
  final EvShortcutsTab initialTab;
  final bool showGamepadTab;
  final EvGamepadProfile gamepadProfile;

  @override
  State<EvShortcutsOverlayHost> createState() => _EvShortcutsOverlayHostState();
}

class _EvShortcutsOverlayHostState extends State<EvShortcutsOverlayHost> {
  bool _mountedOverlay = false;

  @override
  void initState() {
    super.initState();
    _mountedOverlay = widget.open;
  }

  @override
  void didUpdateWidget(EvShortcutsOverlayHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open) {
      _mountedOverlay = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!widget.open && disableAnim) {
      _mountedOverlay = false;
      return const SizedBox.shrink();
    }
    if (!_mountedOverlay) return const SizedBox.shrink();
    final overlay = IgnorePointer(
      ignoring: !widget.open,
      child: EvShortcutsOverlay(
        visible: widget.open,
        onClose: widget.onClose,
        groups: widget.groups,
        shortcuts: widget.shortcuts,
        initialTab: widget.initialTab,
        showGamepadTab: widget.showGamepadTab,
        gamepadProfile: widget.gamepadProfile,
        onExitComplete: () {
          if (mounted && !widget.open) {
            setState(() => _mountedOverlay = false);
            widget.onExitComplete?.call();
          }
        },
      ),
    );
    if (!widget.fenceFocus) return overlay;
    return EvFocusFence(
      debugLabel: 'ev_shortcuts_fence',
      onDismiss: widget.onClose,
      child: overlay,
    );
  }
}

class _EvShortcutsOverlayState extends State<EvShortcutsOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enter;
  late final CurvedAnimation _fade, _spring;
  final _focusNode = FocusNode(debugLabel: 'ev_shortcuts_overlay');
  late EvShortcutsTab _tab;

  bool get _hasTabs =>
      widget.showGamepadTab || widget.initialTab == EvShortcutsTab.gamepad;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _enter = AnimationController(
      vsync: this,
      duration: EvDurations.medium,
      reverseDuration: const Duration(milliseconds: 160),
    );
    _enter.addStatusListener(_handleAnimationStatus);
    if (widget.visible) {
      _enter.forward();
    }
    _fade = CurvedAnimation(
      parent: _enter,
      curve: const Interval(0.0, 0.65, curve: EvCurves.soft),
      reverseCurve: EvCurves.soft,
    );
    _spring = CurvedAnimation(
      parent: _enter,
      curve: EvCurves.spring,
      reverseCurve: EvCurves.soft,
    );
    if (widget.visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.visible && _focusNode.canRequestFocus) {
          _focusNode.requestFocus();
        }
      });
    }
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.visible && _enter.status == AnimationStatus.dismissed) {
          widget.onExitComplete?.call();
        }
      });
    }
  }

  @override
  void didUpdateWidget(EvShortcutsOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tab = widget.initialTab;
    }
    if (oldWidget.visible != widget.visible) {
      final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (widget.visible) {
        if (disableAnim) {
          _enter.value = 1.0;
        } else {
          _enter.forward();
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.visible && _focusNode.canRequestFocus) {
            _focusNode.requestFocus();
          }
        });
      } else {
        if (disableAnim) {
          _enter.value = 0.0;
        } else {
          _enter.reverse();
        }
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _enter.value = widget.visible ? 1.0 : 0.0;
    }
  }

  @override
  void dispose() {
    _enter.removeStatusListener(_handleAnimationStatus);
    _fade.dispose();
    _spring.dispose();
    _enter.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.browserBack ||
        key == LogicalKeyboardKey.gameButtonB) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    if (_hasTabs &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.gameButtonLeft1)) {
      if (_tab != EvShortcutsTab.keyboard) {
        setState(() => _tab = EvShortcutsTab.keyboard);
      }
      return KeyEventResult.handled;
    }
    if (_hasTabs &&
        (key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.gameButtonRight1)) {
      if (_tab != EvShortcutsTab.gamepad) {
        setState(() => _tab = EvShortcutsTab.gamepad);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final isPad = _tab == EvShortcutsTab.gamepad;
    final scrimColor = t.isPaper
        ? const Color.fromRGBO(250, 249, 245, 0.45)
        : const Color.fromRGBO(0, 0, 0, 0.55);
    final cardWidth = math.max(
      280.0,
      math.min(
        s.rem(isPad ? 52.0 : 70.0),
        s.size.width - s.rem(s.isBig ? 3.0 : 6.0),
      ),
    );
    final cardRadius = BorderRadius.circular(s.rem(1.75));
    final shadows = t.isPaper
        ? t.glassShadow
        : [
            BoxShadow(
              offset: Offset(0, s.rem(2.0)),
              blurRadius: s.rem(5.0),
              color: const Color.fromRGBO(0, 0, 0, 0.40),
            ),
          ];

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: FadeTransition(
        opacity: _fade,
        child: Stack(
          key: const Key('ev_shortcuts_overlay'),
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const Key('ev_shortcuts_scrim'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onClose,
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: ColoredBox(color: scrimColor),
                ),
              ),
            ),
            Center(
              child: AnimatedBuilder(
                animation: _spring,
                builder: (_, child) => Transform.scale(
                  scale: 0.97 + 0.03 * _spring.value,
                  child: child,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: cardWidth,
                    maxHeight: math.max(240.0, s.size.height - s.rem(4.0)),
                  ),
                  child: Container(
                    key: const Key('ev_shortcuts_card'),
                    width: cardWidth,
                    decoration: BoxDecoration(
                      color: t.glassSolid,
                      borderRadius: cardRadius,
                      border: Border.all(color: t.glassBorder, width: 1),
                      boxShadow: shadows,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      children: [
                        if (t.glassEdge.a > 0)
                          Positioned(
                            left: 1,
                            right: 1,
                            top: 0,
                            height: 1,
                            child: IgnorePointer(
                              child: ColoredBox(color: t.glassEdge),
                            ),
                          ),
                        SingleChildScrollView(
                          padding: isPad
                              ? EdgeInsets.fromLTRB(
                                  s.rem(s.isBig ? 1.5 : 2.0),
                                  s.rem(1.5),
                                  s.rem(s.isBig ? 1.5 : 2.0),
                                  s.rem(1.25),
                                )
                              : EdgeInsets.fromLTRB(
                                  s.rem(s.isBig ? 1.5 : 2.25),
                                  s.rem(s.isBig ? 1.5 : 2.0),
                                  s.rem(s.isBig ? 1.5 : 2.25),
                                  s.rem(s.isBig ? 1.5 : 1.75),
                                ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeader(t, s, isPad: isPad),
                              SizedBox(height: s.rem(isPad ? 0.75 : 1.25)),
                              if (isPad) ...[
                                _buildGamepadColumns(t, s),
                                SizedBox(height: s.rem(0.75)),
                                Text(
                                  evGamepadGuideFootnote,
                                  key: const Key('ev_shortcuts_gamepad_footnote'),
                                  style: t.bodyStyle(
                                    s.font(0.875),
                                    color: t.ink3,
                                    height: 1.6,
                                  ),
                                ),
                              ] else
                                _buildColumns(
                                  t,
                                  s,
                                  widget.groups ??
                                      evBuildShortcutGroups(
                                        widget.shortcuts ??
                                            EvScope.maybeOf(context)
                                                ?.services
                                                .preferences
                                                .current
                                                .shortcuts ??
                                            const ShortcutBindings.defaults(),
                                      ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(EvTheme t, EvScale s, {required bool isPad}) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Expanded(child: Text('快捷键', style: t.displayStyle(s.font(1.875)))),
      if (_hasTabs) ...[
        _ShortcutsTabSegment(
          selected: _tab,
          onSelect: (next) {
            if (_tab != next) setState(() => _tab = next);
          },
        ),
        SizedBox(width: s.rem(1.25)),
      ],
      _CloseShortcutHint(
        key: const Key('ev_shortcuts_close'),
        isPad: isPad,
        gamepadProfile: widget.gamepadProfile,
        onClose: widget.onClose,
      ),
    ],
  );

  Widget _buildGamepadColumns(EvTheme t, EvScale s) => Row(
    key: const Key('ev_shortcuts_gamepad_columns'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: _buildGroupColumn(
          t,
          s,
          evGamepadShortcutGroups[0],
          isGamepad: true,
        ),
      ),
      SizedBox(width: s.rem(2.5)),
      Expanded(
        child: _buildGroupColumn(
          t,
          s,
          evGamepadShortcutGroups[1],
          isGamepad: true,
        ),
      ),
    ],
  );

  Widget _buildColumns(
    EvTheme t,
    EvScale s,
    List<EvShortcutGroup> groups,
  ) {
    final colGap = s.rem(s.isBig ? 1.5 : 2.5);
    if (groups.length == 5) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildGroupColumn(t, s, groups[0]),
                SizedBox(height: s.rem(1.5)),
                _buildGroupColumn(t, s, groups[1]),
              ],
            ),
          ),
          SizedBox(width: colGap),
          Expanded(child: _buildGroupColumn(t, s, groups[2])),
          SizedBox(width: colGap),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildGroupColumn(t, s, groups[3]),
                SizedBox(height: s.rem(1.5)),
                _buildGroupColumn(t, s, groups[4]),
              ],
            ),
          ),
        ],
      );
    }
    if (groups.length == 4) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _buildGroupColumn(t, s, groups[0])),
          SizedBox(width: colGap),
          Expanded(child: _buildGroupColumn(t, s, groups[1])),
          SizedBox(width: colGap),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildGroupColumn(t, s, groups[2]),
                SizedBox(height: s.rem(1.5)),
                _buildGroupColumn(t, s, groups[3]),
              ],
            ),
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < groups.length; i++) ...[
          if (i > 0) SizedBox(width: colGap),
          Expanded(child: _buildGroupColumn(t, s, groups[i])),
        ],
      ],
    );
  }

  Widget _buildGroupColumn(
    EvTheme t,
    EvScale s,
    EvShortcutGroup group, {
    bool isGamepad = false,
  }) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: s.rem(0.5)),
            child: Text(
              group.title,
              style: t.bodyStyle(
                s.font(0.9375),
                fontWeight: FontWeight.w600,
                color: t.ink3,
              ),
            ),
          ),
          for (var i = 0; i < group.items.length; i++)
            Container(
              constraints: BoxConstraints(
                minHeight: s.rem(isGamepad ? 2.375 : 2.875),
              ),
              decoration: i == 0
                  ? null
                  : BoxDecoration(
                      border: Border(top: BorderSide(color: t.line, width: 1)),
                    ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      group.items[i].label,
                      style: t.bodyStyle(s.font(0.9375), color: t.ink),
                    ),
                  ),
                  SizedBox(width: s.rem(1.0)),
                  if (isGamepad)
                    EvGamepadKeycapSequence(
                      group.items[i].keys,
                      profile: widget.gamepadProfile,
                    )
                  else
                    EvKeycapSequence(group.items[i].keys),
                ],
              ),
            ),
        ],
      );
}

class _CloseShortcutHint extends StatefulWidget {
  const _CloseShortcutHint({
    super.key,
    required this.isPad,
    required this.gamepadProfile,
    required this.onClose,
  });

  final bool isPad;
  final EvGamepadProfile gamepadProfile;
  final VoidCallback onClose;

  @override
  State<_CloseShortcutHint> createState() => _CloseShortcutHintState();
}

class _CloseShortcutHintState extends State<_CloseShortcutHint> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return Semantics(
      button: true,
      label: '关闭快捷键速查卡',
      child: Focus(
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onClose();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onClose,
            child: AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.soft,
              padding: EdgeInsets.symmetric(
                horizontal: s.rem(0.375),
                vertical: s.rem(0.1875),
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(s.rem(0.5)),
                border: _focused
                    ? Border.all(color: t.focusColor, width: 1.5)
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.isPad)
                    EvGamepadKeycapSequence('○', profile: widget.gamepadProfile)
                  else
                    const EvKeycapSequence('Esc'),
                  SizedBox(width: s.rem(0.5)),
                  Text('关闭', style: t.bodyStyle(s.font(0.875), color: t.ink3)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShortcutsTabSegment extends StatelessWidget {
  const _ShortcutsTabSegment({
    required this.selected,
    required this.onSelect,
  });

  final EvShortcutsTab selected;
  final ValueChanged<EvShortcutsTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return Container(
      key: const Key('ev_shortcuts_tab_segment'),
      padding: EdgeInsets.all(s.rem(0.1875)),
      decoration: BoxDecoration(
        color: t.fill2,
        borderRadius: BorderRadius.circular(s.rem(0.625)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TabPillButton(
            key: const Key('ev_shortcuts_tab_keyboard'),
            label: '键盘',
            active: selected == EvShortcutsTab.keyboard,
            onTap: () => onSelect(EvShortcutsTab.keyboard),
          ),
          _TabPillButton(
            key: const Key('ev_shortcuts_tab_gamepad'),
            label: '手柄',
            active: selected == EvShortcutsTab.gamepad,
            onTap: () => onSelect(EvShortcutsTab.gamepad),
          ),
        ],
      ),
    );
  }
}

class _TabPillButton extends StatefulWidget {
  const _TabPillButton({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_TabPillButton> createState() => _TabPillButtonState();
}

class _TabPillButtonState extends State<_TabPillButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final activeBg = t.isPaper ? const Color(0xFFFFFFFF) : t.glassSolid;
    return Semantics(
      button: true,
      selected: widget.active,
      label: widget.label,
      child: Focus(
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.soft,
              height: s.rem(1.875),
              padding: EdgeInsets.symmetric(horizontal: s.rem(0.8125)),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.active ? activeBg : const Color(0x00000000),
                borderRadius: BorderRadius.circular(s.rem(0.4375)),
                border: _focused
                    ? Border.all(color: t.focusColor, width: 1.5)
                    : null,
                boxShadow: widget.active
                    ? [
                        BoxShadow(
                          offset: const Offset(0, 1),
                          blurRadius: t.isPaper ? 2 : 3,
                          color: t.isPaper
                              ? const Color.fromRGBO(20, 20, 19, 0.12)
                              : const Color.fromRGBO(0, 0, 0, 0.15),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                widget.label,
                maxLines: 1,
                softWrap: false,
                style: t.bodyStyle(
                  s.font(0.875),
                  fontWeight: widget.active ? FontWeight.w600 : FontWeight.w500,
                  color: widget.active ? t.ink : t.ink2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
