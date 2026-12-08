import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Single-row full-pill (`999px`) voice-first search bar for `EvTvSearchPage` (`b10-search`).
class EvTvSearchPillBar extends StatefulWidget {
  const EvTvSearchPillBar({
    super.key,
    required this.controller,
    required this.voiceFocusNode,
    required this.clearFocusNode,
    this.voice,
    this.hintText = '电影、剧集、番剧、演员',
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    required this.onExitUp,
    required this.onExitDown,
    this.onActivity,
  });

  final TextEditingController controller;
  final FocusNode voiceFocusNode;
  final FocusNode clearFocusNode;
  final VoiceInput? voice;
  final String hintText;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onExitUp;
  final VoidCallback onExitDown;
  final VoidCallback? onActivity;

  @override
  State<EvTvSearchPillBar> createState() => _EvTvSearchPillBarState();
}

class _EvTvSearchPillBarState extends State<EvTvSearchPillBar> with SingleTickerProviderStateMixin {
  static const _waveWeights = [0.30, 0.64, 1.00, 0.72, 0.44, 0.86, 0.58, 0.26, 0.70, 0.40];

  final FocusNode _kbBtnFocus = FocusNode(debugLabel: 'ev_tv_search_keyboard_btn');
  final FocusNode _kbInputFocus = FocusNode(debugLabel: 'ev_tv_search_keyboard_input');
  late final AnimationController _ambient = AnimationController(vsync: this, duration: EvDurations.ambient);

  StreamSubscription<VoiceSnapshot>? _voiceSub;
  bool _listening = false;
  bool _keyboardMode = false;
  String _partial = '';
  double _soundLevel = 0.0;
  String? _failure;
  int? _rev;

  @override
  void initState() {
    super.initState();
    _kbInputFocus.addListener(_onKbInputFocusChanged);
  }

  @override
  void didUpdateWidget(EvTvSearchPillBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.voice, widget.voice) && _listening) {
      _clearVoice(cancel: true, target: oldWidget.voice);
      setState(() => _listening = false);
    }
  }

  void _onKbInputFocusChanged() {
    if (!_kbInputFocus.hasFocus && _keyboardMode && mounted) {
      setState(() => _keyboardMode = false);
    }
  }

  void _clearVoice({bool cancel = false, VoiceInput? target}) {
    unawaited(_voiceSub?.cancel());
    _voiceSub = null;
    _partial = '';
    _soundLevel = 0.0;
    _rev = null;
    _ambient
      ..stop()
      ..value = 0.0;
    if (cancel) unawaited((target ?? widget.voice)?.cancel());
  }

  Future<void> _startVoice() async {
    final voice = widget.voice;
    if (voice == null) {
      _enterKeyboardMode(failure: '当前设备无语音识别服务，已切回屏幕键盘');
      return;
    }
    _clearVoice();
    if (!mounted) return;
    setState(() {
      _failure = null;
      _keyboardMode = false;
      _listening = true;
    });
    if (!_ambient.isAnimating) unawaited(_ambient.repeat(reverse: true));
    _voiceSub = voice.changes.listen(_onVoiceSnapshot);
    try {
      await voice.start();
      if (mounted && _listening) _onVoiceSnapshot(voice.snapshot);
    } catch (e) {
      if (mounted) {
        _enterKeyboardMode(
          cancelVoice: false,
          failure: e is EmbyViewFailure ? e.reason : '无法启动语音输入，已切回屏幕键盘',
        );
      }
    }
  }

  void _onVoiceSnapshot(VoiceSnapshot snap) {
    if (!mounted || !_listening) return;
    _rev ??= snap.revision;
    if (snap.revision < _rev!) return;
    _rev = snap.revision;
    if (snap.phase == VoicePhase.listening || snap.phase == VoicePhase.finishing) {
      setState(() {
        _partial = snap.partialText;
        _soundLevel = (snap.soundLevel ?? 0.35).clamp(0.0, 1.0);
      });
    } else if (snap.phase == VoicePhase.completed) {
      final text = (snap.finalText ?? snap.partialText).trim();
      _clearVoice();
      setState(() {
        _listening = false;
        _failure = null;
      });
      if (text.isNotEmpty) {
        widget.controller
          ..text = text
          ..selection = TextSelection.collapsed(offset: text.length);
        widget.onChanged(text);
        widget.onSubmitted(text);
      }
    } else if (snap.phase == VoicePhase.failed) {
      _clearVoice();
      final msg = snap.failure?.reason.trim() ?? '';
      _enterKeyboardMode(
        cancelVoice: false,
        failure: msg.isNotEmpty
            ? msg
            : switch (snap.failureKind) {
                VoiceFailureKind.permissionDenied => '未授予麦克风权限，已切回屏幕键盘',
                VoiceFailureKind.unavailable => '当前设备无语音识别服务，已切回屏幕键盘',
                VoiceFailureKind.recognitionFailed || null => '未能识别语音，已切回屏幕键盘',
              },
      );
    }
  }

  void _enterKeyboardMode({String? failure, bool clearFailure = false, bool cancelVoice = true}) {
    if (cancelVoice && _listening) _clearVoice(cancel: true);
    if (!mounted) return;
    setState(() {
      _listening = false;
      _keyboardMode = true;
      if (failure != null) _failure = failure;
      if (clearFailure) _failure = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _keyboardMode && _kbInputFocus.canRequestFocus) {
        _kbInputFocus.requestFocus();
      }
    });
  }

  void _exitKeyboardMode({FocusNode? focusTarget}) {
    if (!mounted) return;
    // Removing a focused field does not end IME composing; commit it like a
    // blur would, or the page waits on "composing" forever.
    widget.controller.clearComposing();
    setState(() => _keyboardMode = false);
    if (focusTarget != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && focusTarget.canRequestFocus) focusTarget.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _kbInputFocus.removeListener(_onKbInputFocusChanged);
    _clearVoice(cancel: _listening);
    _ambient.dispose();
    _kbBtnFocus.dispose();
    _kbInputFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final hasText = widget.controller.text.isNotEmpty;
    final hasPartial = _listening && _partial.isNotEmpty;
    final lv = math.max(0.25, _soundLevel);
    final pillBg = theme.isPaper ? const Color(0xFFFFFFFF) : const Color(0xE0232226);
    final pillBorder = _keyboardMode
        ? theme.brand.withValues(alpha: 0.72)
        : (theme.isPaper ? const Color(0xFFDAD6CA) : const Color.fromRGBO(255, 255, 255, 0.14));

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: scale.dp(1060)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedContainer(
                key: const Key('ev_tv_search_bar_shell'),
                duration: EvDurations.fast,
                curve: EvCurves.out,
                height: scale.dp(90),
                padding: EdgeInsets.symmetric(horizontal: scale.dp(14)),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: pillBorder, width: math.max(1.0, scale.dp(_keyboardMode ? 1.8 : 1.0))),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    EvTvFocusable(
                      key: const Key('ev_tv_search_voice_btn'),
                      kind: EvTvFocusKind.button,
                      focusNode: widget.voiceFocusNode,
                      autofocus: true,
                      enableScale: false,
                      onActivity: widget.onActivity,
                      semanticLabel: _listening ? '正在听写，按确认完成' : '语音搜索',
                      onFocusChange: (f) {
                        if (!f && _listening) {
                          _clearVoice(cancel: true);
                          if (mounted) setState(() => _listening = false);
                        }
                      },
                      onSelect: () {
                        if (_listening) {
                          unawaited(widget.voice?.stop());
                        } else {
                          unawaited(_startVoice());
                        }
                      },
                      onKeyEvent: (_, e) {
                        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                        if (a == EvTvAction.back && _listening) {
                          _clearVoice(cancel: true);
                          setState(() => _listening = false);
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.right) {
                          if (evTvFocusUsable(_kbBtnFocus)) _kbBtnFocus.requestFocus();
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.left) return KeyEventResult.handled;
                        if (a == EvTvAction.up) {
                          widget.onExitUp();
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.down) {
                          widget.onExitDown();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      builder: (_, focused) {
                        final bg = _listening ? theme.brand : (focused ? tokens.focusBg : theme.fill2);
                        final fg = _listening ? const Color(0xFFFFFFFF) : (focused ? tokens.focusFg : theme.ink2);
                        return AnimatedBuilder(
                          animation: _ambient,
                          builder: (_, child) {
                            final pulse = _listening ? math.max(_soundLevel, 0.25 + 0.35 * _ambient.value) : 0.0;
                            final shadows = <BoxShadow>[
                              if (_listening)
                                BoxShadow(
                                  color: theme.brand.withValues(alpha: 0.35 + 0.15 * pulse),
                                  blurRadius: scale.dp(18 + 10 * pulse),
                                  spreadRadius: scale.dp(2 + 3 * pulse),
                                ),
                              if (focused) ...tokens.focusRing(scale),
                            ];
                            return AnimatedContainer(
                              duration: EvDurations.fast,
                              curve: EvCurves.out,
                              height: scale.dp(62),
                              padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
                              decoration: BoxDecoration(
                                color: bg,
                                borderRadius: BorderRadius.circular(999),
                                border: (focused || _listening)
                                    ? null
                                    : Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
                                boxShadow: shadows.isEmpty ? null : shadows,
                              ),
                              child: child,
                            );
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EvIcon(EvIcons.mic, size: scale.type.icon(scale.type.body), color: fg),
                              SizedBox(width: scale.dp(10)),
                              Text(
                                _listening ? '正在听…' : '语音',
                                maxLines: 1,
                                softWrap: false,
                                style: theme.bodyStyle(
                                  scale.type.body,
                                  fontWeight: FontWeight.w600,
                                  color: fg,
                                  height: 1.0,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    SizedBox(width: scale.dp(22)),
                    Expanded(
                      child: _keyboardMode
                          ? Focus(
                              skipTraversal: true,
                              onKeyEvent: (_, e) {
                                final a = EvTvGamepadMapper.resolveEvent(e, isEditingText: true);
                                if (a == EvTvAction.back) {
                                  _exitKeyboardMode(focusTarget: _kbBtnFocus);
                                  return KeyEventResult.handled;
                                }
                                if (a == EvTvAction.up) {
                                  _exitKeyboardMode();
                                  widget.onExitUp();
                                  return KeyEventResult.handled;
                                }
                                if (a == EvTvAction.down) {
                                  _exitKeyboardMode();
                                  widget.onExitDown();
                                  return KeyEventResult.handled;
                                }
                                if (e is KeyDownEvent &&
                                    e.logicalKey == LogicalKeyboardKey.arrowRight &&
                                    widget.controller.selection.baseOffset >= widget.controller.text.length) {
                                  _exitKeyboardMode(focusTarget: hasText ? widget.clearFocusNode : _kbBtnFocus);
                                  return KeyEventResult.handled;
                                }
                                return KeyEventResult.ignored;
                              },
                              child: Stack(
                                alignment: Alignment.centerLeft,
                                children: [
                                  if (!hasText)
                                    IgnorePointer(
                                      child: Text(
                                        widget.hintText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.bodyStyle(scale.type.body, color: theme.ink3),
                                      ),
                                    ),
                                  EditableText(
                                    key: const Key('ev_tv_voice_keyboard_input'),
                                    controller: widget.controller,
                                    focusNode: _kbInputFocus,
                                    style: theme.displayStyle(scale.type.body, color: theme.ink, height: 1.2),
                                    cursorColor: theme.brand,
                                    backgroundCursorColor: theme.fill2,
                                    selectionColor: theme.brand.withValues(alpha: 0.28),
                                    onChanged: (v) {
                                      setState(() {});
                                      widget.onChanged(v);
                                    },
                                    onSubmitted: (v) {
                                      _exitKeyboardMode();
                                      widget.onSubmitted(v);
                                    },
                                  ),
                                ],
                              ),
                            )
                          : GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                widget.onActivity?.call();
                                _enterKeyboardMode(clearFailure: true);
                              },
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: !hasText && !hasPartial
                                          ? Text(
                                              _listening ? '请说话…' : widget.hintText,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.bodyStyle(
                                                scale.type.body,
                                                color: theme.ink3,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            )
                                          : Text.rich(
                                              TextSpan(
                                                children: [
                                                  if (hasText)
                                                    TextSpan(
                                                      text: widget.controller.text,
                                                      style: theme.displayStyle(
                                                        scale.type.body,
                                                        color: theme.ink,
                                                        height: 1.2,
                                                      ),
                                                    ),
                                                  if (hasPartial)
                                                    TextSpan(
                                                      text: hasText ? ' $_partial' : _partial,
                                                      style: theme.displayStyle(
                                                        scale.type.body,
                                                        color: theme.ink3,
                                                        height: 1.2,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              key: const Key('ev_tv_voice_text'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                    ),
                                    if (_listening)
                                      Container(
                                        key: const Key('ev_tv_voice_caret'),
                                        width: scale.dp(3),
                                        height: scale.dp(30),
                                        margin: EdgeInsets.only(left: scale.dp(4)),
                                        color: theme.brand,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                    if (_listening) ...[
                      SizedBox(width: scale.dp(14)),
                      SizedBox(
                        key: const Key('ev_tv_search_waveform'),
                        height: scale.dp(44),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < _waveWeights.length; i++)
                              AnimatedContainer(
                                duration: EvDurations.fast,
                                width: scale.dp(5),
                                height: scale.dp(44 * (_waveWeights[i] * (0.45 + 0.55 * lv)).clamp(0.18, 1.0)),
                                margin: EdgeInsets.only(left: i == 0 ? 0 : scale.dp(5)),
                                decoration: BoxDecoration(
                                  color: tokens.accent,
                                  borderRadius: BorderRadius.circular(scale.dp(4)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    SizedBox(width: scale.dp(14)),
                    EvTvFocusable(
                      key: const Key('ev_tv_search_keyboard_btn'),
                      kind: EvTvFocusKind.button,
                      focusNode: _kbBtnFocus,
                      enableScale: false,
                      onActivity: widget.onActivity,
                      semanticLabel: '屏幕键盘输入',
                      onSelect: () => _keyboardMode
                          ? _exitKeyboardMode(focusTarget: _kbBtnFocus)
                          : _enterKeyboardMode(clearFailure: true),
                      onKeyEvent: (_, e) {
                        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                        if (a == EvTvAction.left) {
                          if (evTvFocusUsable(widget.voiceFocusNode)) widget.voiceFocusNode.requestFocus();
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.right) {
                          if (hasText && evTvFocusUsable(widget.clearFocusNode)) widget.clearFocusNode.requestFocus();
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.up) {
                          widget.onExitUp();
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.down) {
                          widget.onExitDown();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      builder: (_, focused) {
                        final active = focused || _keyboardMode;
                        final bg = active ? tokens.focusBg : theme.fill2;
                        final fg = active ? tokens.focusFg : (theme.isPaper ? tokens.inkMuted : theme.ink2);
                        return AnimatedContainer(
                          duration: EvDurations.fast,
                          curve: EvCurves.out,
                          width: scale.dp(60),
                          height: scale.dp(60),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: bg,
                            shape: BoxShape.circle,
                            border: active ? null : Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
                            boxShadow: focused ? tokens.focusRing(scale) : null,
                          ),
                          child: EvIcon(EvIcons.keyboard, size: scale.type.iconButton(scale.dp(60)), color: fg),
                        );
                      },
                    ),
                    if (hasText) ...[
                      SizedBox(width: scale.dp(10)),
                      EvTvFocusable(
                        key: const Key('ev_tv_search_clear'),
                        kind: EvTvFocusKind.button,
                        focusNode: widget.clearFocusNode,
                        enableScale: false,
                        onSelect: widget.onClear,
                        onActivity: widget.onActivity,
                        semanticLabel: '清除搜索',
                        onKeyEvent: (_, e) {
                          final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                          if (a == EvTvAction.left) {
                            if (evTvFocusUsable(_kbBtnFocus)) _kbBtnFocus.requestFocus();
                            return KeyEventResult.handled;
                          }
                          if (a == EvTvAction.right) return KeyEventResult.handled;
                          if (a == EvTvAction.up) {
                            widget.onExitUp();
                            return KeyEventResult.handled;
                          }
                          if (a == EvTvAction.down) {
                            widget.onExitDown();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        builder: (_, focused) {
                          final bg = focused ? tokens.focusBg : theme.fill2;
                          final fg = focused ? tokens.focusFg : tokens.inkMuted;
                          return AnimatedContainer(
                            duration: EvDurations.fast,
                            curve: EvCurves.out,
                            width: scale.dp(60),
                            height: scale.dp(60),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: bg,
                              shape: BoxShape.circle,
                              border: focused
                                  ? null
                                  : Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
                              boxShadow: focused ? tokens.focusRing(scale) : null,
                            ),
                            child: EvIcon(
                              EvIcons.x,
                              key: const Key('ev_tv_search_clear_icon'),
                              size: scale.type.iconButton(scale.dp(60)),
                              color: fg,
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              if (_failure != null && _failure!.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: scale.dp(10), left: scale.dp(24), right: scale.dp(24)),
                  child: Text(
                    _failure!,
                    key: const Key('ev_tv_voice_failure'),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.aux, color: theme.brand, fontWeight: FontWeight.w500),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
