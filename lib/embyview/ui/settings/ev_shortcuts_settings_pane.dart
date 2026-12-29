import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_widgets.dart';

/// Interactive keyboard shortcuts configuration pane (`settings:shortcuts`).
///
/// Users can click any configurable shortcut to record a new key chord, clear
/// a binding, resolve conflicts inline, or reset individual / all shortcuts back
/// to defaults. Fixed navigation and macOS system shortcuts remain visible for
/// quick reference.
class EvShortcutsSettingsPane extends StatefulWidget {
  const EvShortcutsSettingsPane({
    super.key,
    this.prefs = const LocalPreferences(),
    this.onUpdatePrefs,
    this.groups,
    this.onOpenShortcutsOverlay,
  });

  final LocalPreferences prefs;
  final ValueChanged<LocalPreferences>? onUpdatePrefs;

  /// Optional static groups override (used by read-only previews/tests).
  final List<EvShortcutGroup>? groups;
  final VoidCallback? onOpenShortcutsOverlay;

  @override
  State<EvShortcutsSettingsPane> createState() =>
      _EvShortcutsSettingsPaneState();
}

class _EvShortcutsSettingsPaneState extends State<EvShortcutsSettingsPane> {
  ShortcutAction? _recordingAction;
  ShortcutAction? _errorAction;
  String? _errorMessage;
  ({
    ShortcutAction action,
    ShortcutBinding candidate,
    ShortcutAction conflict,
  })? _pendingConflict;
  EvShellController? _modalShell;
  Object? _modalToken;

  bool get _canEdit => widget.onUpdatePrefs != null && widget.groups == null;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = EvScope.maybeOf(context)?.shell;
    if (!identical(next, _modalShell)) {
      _releaseModalBlock();
      _modalShell = next;
      if (_recordingAction != null) _modalToken ??= _modalShell?.acquireModalBlock();
    }
  }

  void _releaseModalBlock() {
    if (_modalToken == null) return;
    _modalShell?.releaseModalBlock(_modalToken);
    _modalToken = null;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _releaseModalBlock();
    _modalShell = null;
    if (_recordingAction != null) {
      EvMenuChannel.instance.setRecordingShortcut(false);
    }
    super.dispose();
  }

  void _startRecording(ShortcutAction action) {
    if (!_canEdit) return;
    if (_recordingAction == action) {
      _stopRecording();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _recordingAction = action;
      _errorAction = null;
      _errorMessage = null;
      _pendingConflict = null;
    });
    _modalToken ??= _modalShell?.acquireModalBlock();
    EvMenuChannel.instance.setRecordingShortcut(true);
  }

  void _stopRecording({bool clearMessages = true}) {
    final wasRecording = _recordingAction != null;
    _releaseModalBlock();
    if (wasRecording) {
      EvMenuChannel.instance.setRecordingShortcut(false);
    }
    if (!mounted) return;
    setState(() {
      _recordingAction = null;
      if (clearMessages) {
        _errorAction = null;
        _errorMessage = null;
        _pendingConflict = null;
      }
    });
  }

  void _applyShortcuts(ShortcutBindings next) {
    final onUpdate = widget.onUpdatePrefs;
    if (onUpdate == null) return;
    onUpdate(widget.prefs.copyWith(shortcuts: next));
  }

  bool _onHardwareKey(KeyEvent event) {
    final action = _recordingAction;
    if (!mounted || action == null) return false;
    if (_modalShell?.screensaverActive == true) return false;

    if (event is KeyUpEvent) {
      if (evIsModifierKey(event.logicalKey)) {
        setState(() {});
        return true;
      }
      return false;
    }

    if (event is KeyRepeatEvent) return true;
    if (event is! KeyDownEvent) return false;

    if (evIsModifierKey(event.logicalKey)) {
      setState(() {});
      return true;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _stopRecording();
      return true;
    }

    final candidate = ShortcutBinding.fromKeyEvent(event);
    if (candidate == null) return true;

    final spec = shortcutActionSpec(action);
    final err = candidate.validationError(spec.scope);
    if (err != null) {
      setState(() {
        _errorAction = action;
        _errorMessage = err;
        _pendingConflict = null;
      });
      return true;
    }

    final conflict = widget.prefs.shortcuts.findConflict(action, candidate);
    if (conflict != null) {
      setState(() {
        _pendingConflict = (
          action: action,
          candidate: candidate,
          conflict: conflict,
        );
        _errorAction = null;
        _errorMessage = null;
      });
      return true;
    }

    _applyShortcuts(widget.prefs.shortcuts.withBinding(action, candidate));
    _stopRecording();
    return true;
  }

  String _liveModifierPreview() {
    final hw = HardwareKeyboard.instance;
    final mods = <String>[
      if (hw.isControlPressed) '⌃',
      if (hw.isAltPressed) '⌥',
      if (hw.isShiftPressed) '⇧',
      if (hw.isMetaPressed) '⌘',
    ];
    return mods.isEmpty ? '请按下按键…' : '${mods.join(' ')} …';
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    if (widget.groups != null) {
      return _buildReadOnlyGroups(t, s, widget.groups!);
    }

    final shortcuts = widget.prefs.shortcuts;
    final toggleKeySpec = shortcuts.keycapSpecFor(
      ShortcutAction.toggleShortcuts,
    );

    const playbackActions = [
      ShortcutAction.playPause,
      ShortcutAction.seekBackward,
      ShortcutAction.seekForward,
      ShortcutAction.previousEpisode,
      ShortcutAction.nextEpisode,
      ShortcutAction.toggleSubtitleMenu,
      ShortcutAction.toggleAudioMenu,
      ShortcutAction.volumeUp,
      ShortcutAction.volumeDown,
      ShortcutAction.toggleMute,
      ShortcutAction.toggleFullscreen,
      ShortcutAction.toggleLearningMode,
      ShortcutAction.toggleScreenLock,
    ];
    const speedActions = [
      ShortcutAction.speedDown,
      ShortcutAction.speedUp,
      ShortcutAction.speedReset,
    ];
    const learningActions = [
      ShortcutAction.previousCue,
      ShortcutAction.nextCue,
      ShortcutAction.learningLoopCue,
      ShortcutAction.learningPeek,
      ShortcutAction.learningCycleMask,
      ShortcutAction.learningAutoPause,
      ShortcutAction.learningWordFocus,
    ];
    const browseActions = [
      ShortcutAction.openSearch,
      ShortcutAction.commandPalette,
      ShortcutAction.navigateBack,
      ShortcutAction.togglePickList,
      ShortcutAction.markForDeletion,
    ];
    const windowActions = [
      ShortcutAction.openSettings,
      ShortcutAction.toggleShortcuts,
    ];

    return Column(
      key: const Key('ev_settings_shortcuts_pane'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(top: s.rem(0.5), bottom: s.rem(1.75)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text('快捷键', style: t.displayStyle(s.font(2.25))),
                  ),
                  if (widget.onOpenShortcutsOverlay != null ||
                      EvScope.maybeOf(context)?.shell != null)
                    EvButton.ghost(
                      key: const Key('ev_settings_open_shortcuts_overlay'),
                      small: true,
                      label: '查看速查卡',
                      onPressed: () {
                        if (widget.onOpenShortcutsOverlay != null) {
                          widget.onOpenShortcutsOverlay!();
                          return;
                        }
                        final scope = EvScope.maybeOf(context);
                        scope?.shell.showShortcuts(
                          gamepad: scope.services.host?.gamepadConnected ?? false,
                        );
                      },
                    ),
                ],
              ),
              SizedBox(height: s.rem(0.375)),
              Text(
                '点击任意快捷键即可重新录制，按 Esc 取消；「上一句 / 下一句」在普通播放与学习模式均可使用。',
                style: t.bodyStyle(
                  s.font(0.9375),
                  color: t.ink3,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        EvSettingsGroup(
          title: '播放',
          children: [
            for (final action in playbackActions)
              _buildConfigurableRow(t, s, action, shortcuts),
          ],
        ),
        EvSettingsGroup(
          title: '倍速',
          children: [
            for (final action in speedActions)
              _buildConfigurableRow(t, s, action, shortcuts),
          ],
        ),
        EvSettingsGroup(
          title: '学习模式',
          children: [
            for (final action in learningActions)
              _buildConfigurableRow(t, s, action, shortcuts),
          ],
        ),
        EvSettingsGroup(
          title: '浏览',
          children: [
            for (final action in browseActions)
              _buildConfigurableRow(t, s, action, shortcuts),
            for (final entry in evFixedBrowseShortcuts)
              _buildFixedRow(t, s, entry),
          ],
        ),
        EvSettingsGroup(
          title: '窗口',
          children: [
            for (final action in windowActions)
              _buildConfigurableRow(t, s, action, shortcuts),
            for (final entry in evFixedWindowShortcuts)
              _buildFixedRow(t, s, entry),
          ],
        ),
        if (_canEdit)
          EvSettingsGroup(
            children: [
              EvSettingsRow(
                title: '恢复默认快捷键',
                subtitle: '将所有自定义按键恢复为初始设置',
                trailing: EvButton.ghost(
                  key: const Key('ev_shortcuts_reset_all'),
                  small: true,
                  icon: EvIcons.refresh,
                  label: '全部恢复默认',
                  onPressed: shortcuts.hasCustomizations
                      ? () {
                          _stopRecording();
                          _applyShortcuts(shortcuts.resetAll());
                        }
                      : null,
                ),
              ),
            ],
          ),
        Padding(
          padding: EdgeInsets.only(top: s.rem(0.25)),
          child: Wrap(
            key: const Key('ev_settings_shortcuts_note'),
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: s.rem(0.375),
            runSpacing: s.rem(0.375),
            children: [
              Text('随时按', style: t.bodyStyle(s.font(0.9375), color: t.ink3)),
              const EvKeycapSequence('?'),
              if (toggleKeySpec.isNotEmpty) ...[
                Text('或', style: t.bodyStyle(s.font(0.9375), color: t.ink3)),
                EvKeycapSequence(toggleKeySpec),
              ],
              Text('打开速查卡。', style: t.bodyStyle(s.font(0.9375), color: t.ink3)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConfigurableRow(
    EvTheme t,
    EvScale s,
    ShortcutAction action,
    ShortcutBindings shortcuts,
  ) {
    final spec = shortcutActionSpec(action);
    final binding = shortcuts.bindingFor(action);
    final customized = shortcuts.isCustomized(action);
    final isRecording = _recordingAction == action;
    final hasError = _errorAction == action && _errorMessage != null;
    final conflict =
        _pendingConflict?.action == action ? _pendingConflict : null;
    final accent = t.isPaper ? const Color(0xFFB5532F) : t.accent;

    Widget? bottom;
    if (hasError) {
      bottom = Padding(
        key: Key('ev_shortcut_error_${action.name}'),
        padding: EdgeInsets.only(top: s.rem(0.5)),
        child: Text(
          _errorMessage!,
          style: t.bodyStyle(
            s.font(0.8125),
            color: t.isPaper ? const Color(0xFFC8463A) : evDangerColor,
          ),
        ),
      );
    } else if (conflict != null) {
      final conflictLabel = shortcutActionSpec(conflict.conflict).label;
      bottom = Container(
        key: Key('ev_shortcut_conflict_${action.name}'),
        margin: EdgeInsets.only(top: s.rem(0.625)),
        padding: EdgeInsets.symmetric(
          horizontal: s.rem(0.75),
          vertical: s.rem(0.5),
        ),
        decoration: BoxDecoration(
          color: t.isPaper
              ? const Color(0xFFFBF3EE)
              : const Color.fromRGBO(255, 181, 71, 0.12),
          borderRadius: BorderRadius.circular(s.rem(0.625)),
          border: Border.all(
            color: t.isPaper
                ? const Color(0xFFE7C5B5)
                : const Color.fromRGBO(255, 181, 71, 0.40),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '「${conflict.candidate.shortLabel}」已被「$conflictLabel」占用，是否替换并清空原快捷键？',
                style: t.bodyStyle(
                  s.font(0.8125),
                  color: t.isPaper ? const Color(0xFF8C3B1E) : t.ink,
                  height: 1.4,
                ),
              ),
            ),
            SizedBox(width: s.rem(0.625)),
            EvButton.ghost(
              key: Key('ev_shortcut_conflict_cancel_${action.name}'),
              small: true,
              label: '取消',
              onPressed: () => setState(() => _pendingConflict = null),
            ),
            SizedBox(width: s.rem(0.375)),
            EvButton.primary(
              key: Key('ev_shortcut_conflict_replace_${action.name}'),
              small: true,
              label: '替换',
              onPressed: () {
                _applyShortcuts(
                  shortcuts.withBinding(
                    action,
                    conflict.candidate,
                    clearConflicts: true,
                  ),
                );
                _stopRecording();
              },
            ),
          ],
        ),
      );
    }

    final Widget trailing;
    if (isRecording) {
      trailing = Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: s.rem(0.375),
        runSpacing: s.rem(0.375),
        children: [
          Container(
            key: Key('ev_shortcut_recording_${action.name}'),
            height: s.rem(2.125),
            padding: EdgeInsets.symmetric(horizontal: s.rem(0.75)),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.isPaper
                  ? const Color(0xFFFBF3EE)
                  : const Color.fromRGBO(245, 245, 247, 0.14),
              borderRadius: BorderRadius.circular(s.rem(0.5)),
              border: Border.all(
                color: t.isPaper ? const Color(0xFFB5532F) : t.focusColor,
                width: 1.5,
              ),
            ),
            child: Text(
              _liveModifierPreview(),
              maxLines: 1,
              softWrap: false,
              style: t.bodyStyle(
                s.font(0.875),
                fontWeight: FontWeight.w600,
                color: t.isPaper ? const Color(0xFFB5532F) : t.ink,
              ),
            ),
          ),
          EvButton.ghost(
            key: Key('ev_shortcut_clear_${action.name}'),
            small: true,
            label: '清空',
            onPressed: () {
              _applyShortcuts(shortcuts.withBinding(action, null));
              _stopRecording();
            },
          ),
          EvButton.ghost(
            key: Key('ev_shortcut_cancel_${action.name}'),
            small: true,
            label: '取消',
            onPressed: _stopRecording,
          ),
        ],
      );
    } else {
      final keySpec = binding?.toKeycapSpec() ?? '';
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (customized && _canEdit) ...[
            EvButton.ghost(
              key: Key('ev_shortcut_reset_${action.name}'),
              small: true,
              label: '恢复默认',
              onPressed: () {
                _stopRecording();
                _applyShortcuts(shortcuts.resetAction(action));
              },
            ),
            SizedBox(width: s.rem(0.5)),
          ],
          if (_canEdit)
            EvInteractive(
              key: Key('ev_shortcut_bind_${action.name}'),
              label: '${spec.label}：${binding?.shortLabel ?? '未设置'}，点击修改快捷键',
              onTap: () => _startRecording(action),
              builder: (_, hovered, focused) => AnimatedContainer(
                duration: EvDurations.fast,
                curve: EvCurves.soft,
                padding: EdgeInsets.symmetric(
                  horizontal: s.rem(0.4375),
                  vertical: s.rem(0.25),
                ),
                decoration: BoxDecoration(
                  color: hovered
                      ? (t.isPaper ? const Color(0xFFF3F1E8) : t.fill2)
                      : evTransparent,
                  borderRadius: BorderRadius.circular(s.rem(0.625)),
                  border: Border.all(
                    color: focused
                        ? t.focusColor
                        : hovered
                        ? t.line
                        : customized
                        ? accent.withValues(alpha: 0.45)
                        : evTransparent,
                    width: focused ? 1.5 : 1.0,
                  ),
                ),
                child: keySpec.isEmpty
                    ? Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: s.rem(0.375),
                          vertical: s.rem(0.1875),
                        ),
                        child: Text(
                          '未设置',
                          style: t.bodyStyle(s.font(0.875), color: t.ink3),
                        ),
                      )
                    : EvKeycapSequence(keySpec),
              ),
            )
          else
            EvKeycapSequence(keySpec.isEmpty ? '未设置' : keySpec),
        ],
      );
    }

    return EvSettingsRow(
      key: Key('ev_shortcut_row_${action.name}'),
      title: spec.label,
      subtitle: spec.subtitle,
      bottom: bottom,
      trailing: trailing,
    );
  }

  Widget _buildFixedRow(EvTheme t, EvScale s, EvShortcutEntry entry) =>
      EvSettingsRow(
        title: entry.label,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('固定', style: t.bodyStyle(s.font(0.75), color: t.ink4)),
            SizedBox(width: s.rem(0.625)),
            EvKeycapSequence(entry.keys),
          ],
        ),
      );

  Widget _buildReadOnlyGroups(
    EvTheme t,
    EvScale s,
    List<EvShortcutGroup> groups,
  ) => Column(
    key: const Key('ev_settings_shortcuts_pane'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      evPaneTitle(t, s, '快捷键'),
      for (final group in groups)
        EvSettingsGroup(
          title: group.title,
          children: [
            for (final item in group.items)
              EvSettingsRow(
                title: item.label,
                trailing: EvKeycapSequence(item.keys),
              ),
          ],
        ),
      Padding(
        padding: EdgeInsets.only(top: s.rem(0.25)),
        child: Wrap(
          key: const Key('ev_settings_shortcuts_note'),
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: s.rem(0.375),
          runSpacing: s.rem(0.375),
          children: [
            Text('随时按', style: t.bodyStyle(s.font(0.9375), color: t.ink3)),
            const EvKeycapSequence('?'),
            Text('或', style: t.bodyStyle(s.font(0.9375), color: t.ink3)),
            const EvKeycapSequence('⌘ /'),
            Text('打开速查卡。', style: t.bodyStyle(s.font(0.9375), color: t.ink3)),
          ],
        ),
      ),
    ],
  );
}
