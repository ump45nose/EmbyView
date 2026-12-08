import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

enum EvTvVoiceFieldMode { voiceReady, listening, keyboard }

/// Voice-first TV input field mirroring `.fld` / `.vs-field` in `tv.html`.
class EvTvVoiceTextField extends StatefulWidget {
  const EvTvVoiceTextField({
    super.key, this.voice, this.controller, this.label, this.hintText,
    this.obscureText = false, this.autoStartVoice = false,
    this.switchToKeyboardOnRight = true, this.localeId, this.focusNode,
    this.autofocus = false, this.onChanged, this.onSubmitted, this.onModeChanged, this.onActivity,
  });

  final VoiceInput? voice;
  final TextEditingController? controller;
  final String? label, hintText, localeId;
  final bool obscureText, autoStartVoice, switchToKeyboardOnRight, autofocus;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged, onSubmitted;
  final ValueChanged<EvTvVoiceFieldMode>? onModeChanged;
  final VoidCallback? onActivity;

  @override
  State<EvTvVoiceTextField> createState() => _EvTvVoiceTextFieldState();
}

class _EvTvVoiceTextFieldState extends State<EvTvVoiceTextField> with SingleTickerProviderStateMixin {
  late final TextEditingController _ctrl = widget.controller ?? TextEditingController();
  late final FocusNode _fieldNode = widget.focusNode ?? FocusNode(debugLabel: 'ev_tv_voice_field');
  final FocusNode _kbNode = FocusNode(debugLabel: 'ev_tv_voice_keyboard');
  late final AnimationController _ambient = AnimationController(vsync: this, duration: EvDurations.ambient);
  StreamSubscription<VoiceSnapshot>? _sub;
  EvTvVoiceFieldMode _mode = EvTvVoiceFieldMode.voiceReady;
  bool _focused = false;
  String _partial = '';
  double _level = 0.0;
  String? _failure;
  int? _rev;

  @override
  void initState() {
    super.initState();
    if (widget.autoStartVoice) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) unawaited(_startVoice()); });
  }

  @override
  void didUpdateWidget(EvTvVoiceTextField old) {
    super.didUpdateWidget(old);
    if (old.voice != widget.voice && _mode == EvTvVoiceFieldMode.listening) _clearVoice(cancel: true, target: old.voice);
  }

  void _setMode(EvTvVoiceFieldMode next) {
    if (_mode == next) return;
    _mode = next;
    next == EvTvVoiceFieldMode.listening ? (_ambient.isAnimating ? null : _ambient.repeat(reverse: true)) : (_ambient..stop()..value = 0.0);
    widget.onModeChanged?.call(next);
  }

  void _clearVoice({bool cancel = false, VoiceInput? target}) {
    unawaited(_sub?.cancel()); _sub = null; _partial = ''; _level = 0.0; _rev = null;
    if (cancel) unawaited((target ?? widget.voice)?.cancel());
  }

  Future<void> _startVoice() async {
    final voice = widget.voice;
    if (voice == null) { _enterKeyboard(failure: '当前设备无语音识别服务，已切回屏幕键盘'); return; }
    _clearVoice();
    if (!mounted) return;
    setState(() { _failure = null; _setMode(EvTvVoiceFieldMode.listening); });
    _sub = voice.changes.listen(_onSnapshot);
    try {
      await voice.start(localeId: widget.localeId);
      if (mounted && _mode == EvTvVoiceFieldMode.listening) _onSnapshot(voice.snapshot);
    } catch (e) {
      if (mounted) _enterKeyboard(cancelVoice: false, failure: e is EmbyViewFailure ? e.reason : '无法启动语音输入，已切回屏幕键盘');
    }
  }

  void _onSnapshot(VoiceSnapshot snap) {
    if (!mounted || _mode != EvTvVoiceFieldMode.listening) return;
    _rev ??= snap.revision;
    if (snap.revision < _rev!) return;
    _rev = snap.revision;
    if (snap.phase == VoicePhase.listening || snap.phase == VoicePhase.finishing) {
      setState(() { _partial = snap.partialText; _level = (snap.soundLevel ?? 0.0).clamp(0.0, 1.0); });
    } else if (snap.phase == VoicePhase.completed) {
      final text = (snap.finalText ?? snap.partialText).trim();
      _clearVoice(); setState(() { _failure = null; _setMode(EvTvVoiceFieldMode.voiceReady); });
      if (text.isNotEmpty) {
        _ctrl..text = text..selection = TextSelection.collapsed(offset: text.length);
        widget.onChanged?.call(text); widget.onSubmitted?.call(text);
      }
    } else if (snap.phase == VoicePhase.failed) {
      _clearVoice();
      final msg = snap.failure?.reason.trim() ?? '';
      _enterKeyboard(cancelVoice: false, failure: msg.isNotEmpty ? msg : switch (snap.failureKind) {
        VoiceFailureKind.permissionDenied => '未授予麦克风权限，已切回屏幕键盘',
        VoiceFailureKind.unavailable => '当前设备无语音识别服务，已切回屏幕键盘',
        VoiceFailureKind.recognitionFailed || null => '未能识别语音，已切回屏幕键盘',
      });
    }
  }

  void _enterKeyboard({String? failure, bool clearFailure = false, bool cancelVoice = true}) {
    _clearVoice(cancel: cancelVoice && _mode == EvTvVoiceFieldMode.listening);
    if (!mounted) return;
    setState(() { if (failure != null) _failure = failure; if (clearFailure) _failure = null; _setMode(EvTvVoiceFieldMode.keyboard); });
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _mode == EvTvVoiceFieldMode.keyboard && _kbNode.canRequestFocus) _kbNode.requestFocus(); });
  }

  void _exitMode({bool cancelVoice = false, bool refocus = false}) {
    if (cancelVoice) _clearVoice(cancel: true);
    if (!mounted) return;
    setState(() => _setMode(EvTvVoiceFieldMode.voiceReady));
    if (refocus) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _fieldNode.canRequestFocus) _fieldNode.requestFocus(); });
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent e) {
    if (e is KeyDownEvent || e is KeyRepeatEvent) widget.onActivity?.call();
    final a = EvTvGamepadMapper.resolveEvent(e, isEditingText: _mode == EvTvVoiceFieldMode.keyboard);
    if (a == null) return KeyEventResult.ignored;
    if (_mode == EvTvVoiceFieldMode.keyboard) return a == EvTvAction.back ? (() { _exitMode(refocus: true); return KeyEventResult.handled; }()) : KeyEventResult.ignored;
    if (a == EvTvAction.select) { _mode == EvTvVoiceFieldMode.listening ? unawaited(widget.voice?.stop()) : unawaited(_startVoice()); return KeyEventResult.handled; }
    if (a == EvTvAction.back && _mode == EvTvVoiceFieldMode.listening) { _exitMode(cancelVoice: true); return KeyEventResult.handled; }
    if (a == EvTvAction.right && widget.switchToKeyboardOnRight) { _enterKeyboard(clearFailure: true); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _clearVoice(cancel: _mode == EvTvVoiceFieldMode.listening);
    _ambient.dispose(); _kbNode.dispose();
    if (widget.focusNode == null) _fieldNode.dispose();
    if (widget.controller == null) _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final listening = _mode == EvTvVoiceFieldMode.listening, kbMode = _mode == EvTvVoiceFieldMode.keyboard;
    final hintStyle = theme.bodyStyle(scale.type.aux, color: theme.ink3);
    final raw = _ctrl.text, committed = widget.obscureText && raw.isNotEmpty ? '•' * raw.length : raw, hasPartial = listening && _partial.isNotEmpty;

    return Focus(
      focusNode: _fieldNode, autofocus: widget.autofocus, onKeyEvent: _handleKey,
      onFocusChange: (f) { if (!f && _mode != EvTvVoiceFieldMode.voiceReady) _exitMode(cancelVoice: listening); if (_focused != f && mounted) setState(() => _focused = f); },
      child: AnimatedScale(
        scale: _focused ? EvTvFocusStyle.scaleFor(EvTvFocusKind.field) : 1.0, duration: EvDurations.fast, curve: EvCurves.out,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: kbMode ? null : () { widget.onActivity?.call(); if (_fieldNode.canRequestFocus) _fieldNode.requestFocus(); listening ? unawaited(widget.voice?.stop()) : unawaited(_startVoice()); },
          child: AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, padding: EdgeInsets.fromLTRB(scale.dp(22), scale.dp(14), scale.dp(22), scale.dp(16)),
          decoration: BoxDecoration(
            color: _focused ? (theme.isPaper ? const Color(0xFFFAF9F5) : const Color(0xFF1A1A1F)) : theme.fill,
            borderRadius: BorderRadius.circular(scale.dp(16)), boxShadow: _focused ? tokens.focusRing(scale) : null,
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: widget.label != null && widget.label!.isNotEmpty ? Text(widget.label!, maxLines: 1, overflow: TextOverflow.ellipsis, style: hintStyle) : const SizedBox.shrink()),
              if (_focused || listening) kbMode ? Text('屏幕键盘', style: hintStyle) : Row(mainAxisSize: MainAxisSize.min, children: [
                const EvTvKeyCap(label: 'OK'), SizedBox(width: scale.dp(6)), Text(listening ? '完成' : '说话', style: hintStyle),
                if (listening || widget.switchToKeyboardOnRight) ...[SizedBox(width: scale.dp(12)), EvTvKeyCap(label: listening ? '返回' : '▶'), SizedBox(width: scale.dp(6)), Text(listening ? '取消' : '屏幕键盘', style: hintStyle)],
              ]),
            ]),
            SizedBox(height: scale.dp(8)),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: scale.dp(40)),
              child: Row(children: [
                AnimatedBuilder(
                  animation: _ambient,
                  builder: (_, child) {
                    final lv = listening ? math.max(_level, 0.25 + 0.35 * _ambient.value) : 0.0;
                    return Container(key: const Key('ev_tv_voice_mic_badge'), width: scale.dp(38), height: scale.dp(38), alignment: Alignment.center,
                      decoration: BoxDecoration(color: listening ? theme.brand : theme.fill2, shape: BoxShape.circle, boxShadow: listening ? [
                        BoxShadow(color: theme.brand.withValues(alpha: 0.22 + 0.12 * lv), spreadRadius: scale.dp(12 + 10 * lv)),
                        BoxShadow(color: theme.brand.withValues(alpha: 0.45), spreadRadius: scale.dp(6 + 6 * lv)),
                      ] : null), child: child);
                  },
                  child: EvIcon(EvIcons.mic, size: scale.type.iconButton(scale.dp(38)), color: listening ? const Color(0xFFFFFFFF) : theme.ink2),
                ),
                SizedBox(width: scale.dp(14)),
                Expanded(child: kbMode
                    ? Stack(alignment: Alignment.centerLeft, children: [
                        if (_ctrl.text.isEmpty) IgnorePointer(child: Text(widget.hintText ?? '输入内容', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.body, color: theme.ink4))),
                        EditableText(key: const Key('ev_tv_voice_keyboard_input'), controller: _ctrl, focusNode: _kbNode, obscureText: widget.obscureText,
                          style: theme.displayStyle(scale.type.body, color: theme.ink, height: 1.2), cursorColor: theme.brand, backgroundCursorColor: theme.fill2,
                          selectionColor: theme.brand.withValues(alpha: 0.28), onChanged: (v) { setState(() {}); widget.onChanged?.call(v); },
                          onSubmitted: (v) { widget.onSubmitted?.call(v); _exitMode(refocus: true); }),
                      ])
                    : Row(children: [
                        Expanded(child: committed.isEmpty && !hasPartial
                            ? Text(listening ? '请说话…' : (widget.hintText ?? '按 OK 语音输入'), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.body, color: theme.ink4, fontWeight: FontWeight.w500))
                            : Text.rich(TextSpan(children: [
                                if (committed.isNotEmpty) TextSpan(text: committed, style: theme.displayStyle(scale.type.body, color: theme.ink, height: 1.2)),
                                if (hasPartial) TextSpan(text: committed.isNotEmpty ? ' $_partial' : _partial, style: theme.displayStyle(scale.type.body, color: theme.ink4, height: 1.2)),
                              ]), key: const Key('ev_tv_voice_text'), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        if (listening) Container(key: const Key('ev_tv_voice_caret'), width: scale.dp(3), height: scale.dp(30), margin: EdgeInsets.only(left: scale.dp(4)), color: theme.brand),
                      ])),
                if (_focused || kbMode) ...[
                  SizedBox(width: scale.dp(10)),
                  GestureDetector(key: const Key('ev_tv_voice_keyboard_btn'), behavior: HitTestBehavior.opaque,
                    onTap: () { widget.onActivity?.call(); kbMode ? _exitMode(refocus: true) : _enterKeyboard(clearFailure: true); },
                    child: Container(width: scale.dp(40), height: scale.dp(40), alignment: Alignment.center,
                      decoration: BoxDecoration(color: kbMode ? tokens.focusBg : theme.fill2, borderRadius: BorderRadius.circular(scale.dp(10))),
                      child: EvIcon(EvIcons.keyboard, size: scale.type.iconButton(scale.dp(40)), color: kbMode ? tokens.focusFg : theme.ink2))),
                ],
              ]),
            ),
            if (_failure != null && _failure!.isNotEmpty) ...[
              SizedBox(height: scale.dp(8)),
              Text(_failure!, key: const Key('ev_tv_voice_failure'), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: theme.brand, fontWeight: FontWeight.w500)),
            ],
          ]),
        ),
        ),
      ),
    );
  }
}
