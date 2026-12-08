import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_voice_field.dart';

/// Voice-first search/input field wrapping [EvTvVoiceTextField] with an
/// explicit `voiceFocus` handle and high-contrast `×` clear button.
///
/// Mirrors `.srch` / `.sfind` in tv4: defaults initial focus to the voice input
/// and uses [EvTvTokens.inkMuted] (`#3D3D3A` in Paper) for the unfocused clear
/// icon so it stays legible on warm light surfaces.
class EvTvVoiceFirstField extends StatefulWidget {
  const EvTvVoiceFirstField({
    super.key,
    this.voice,
    this.controller,
    this.voiceFocus,
    this.label,
    this.hintText,
    this.obscureText = false,
    this.autoStartVoice = false,
    this.switchToKeyboardOnRight = true,
    this.localeId,
    this.autofocus = true,
    this.onChanged,
    this.onSubmitted,
    this.onCleared,
    this.onModeChanged,
    this.onActivity,
  });

  final VoiceInput? voice;
  final TextEditingController? controller;
  final FocusNode? voiceFocus;
  final String? label;
  final String? hintText;
  final bool obscureText;
  final bool autoStartVoice;
  final bool switchToKeyboardOnRight;
  final String? localeId;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onCleared;
  final ValueChanged<EvTvVoiceFieldMode>? onModeChanged;
  final VoidCallback? onActivity;

  @override
  State<EvTvVoiceFirstField> createState() => EvTvVoiceFirstFieldState();
}

class EvTvVoiceFirstFieldState extends State<EvTvVoiceFirstField> {
  late TextEditingController _ctrl =
      widget.controller ?? TextEditingController();
  late FocusNode _voiceNode =
      widget.voiceFocus ?? FocusNode(debugLabel: 'ev_tv_voice_first_voice');
  final FocusNode _clearNode = FocusNode(debugLabel: 'ev_tv_voice_first_clear');

  FocusNode get voiceFocus => _voiceNode;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(EvTvVoiceFirstField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _ctrl.removeListener(_onTextChanged);
      if (oldWidget.controller == null) {
        _ctrl.dispose();
      }
      _ctrl = widget.controller ?? TextEditingController();
      _ctrl.addListener(_onTextChanged);
    }
    if (!identical(oldWidget.voiceFocus, widget.voiceFocus)) {
      if (oldWidget.voiceFocus == null) {
        _voiceNode.dispose();
      }
      _voiceNode =
          widget.voiceFocus ?? FocusNode(debugLabel: 'ev_tv_voice_first_voice');
    }
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  void _handleClear() {
    widget.onActivity?.call();
    _ctrl.clear();
    widget.onChanged?.call('');
    widget.onCleared?.call();
    if (_voiceNode.canRequestFocus) {
      _voiceNode.requestFocus();
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onTextChanged);
    if (widget.controller == null) {
      _ctrl.dispose();
    }
    if (widget.voiceFocus == null) {
      _voiceNode.dispose();
    }
    _clearNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final hasText = _ctrl.text.isNotEmpty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: EvTvVoiceTextField(
            key: const Key('ev_tv_voice_first_input'),
            voice: widget.voice,
            controller: _ctrl,
            focusNode: _voiceNode,
            label: widget.label,
            hintText: widget.hintText,
            obscureText: widget.obscureText,
            autoStartVoice: widget.autoStartVoice,
            switchToKeyboardOnRight: widget.switchToKeyboardOnRight,
            localeId: widget.localeId,
            autofocus: widget.autofocus,
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
            onModeChanged: widget.onModeChanged,
            onActivity: widget.onActivity,
          ),
        ),
        if (hasText) ...[
          SizedBox(width: scale.dp(12)),
          EvTvFocusable(
            key: const Key('ev_tv_voice_first_clear'),
            kind: EvTvFocusKind.button,
            focusNode: _clearNode,
            onSelect: _handleClear,
            onActivity: widget.onActivity,
            semanticLabel: '清空',
            builder: (_, focused) {
              final bg = focused ? tokens.focusBg : theme.fill2;
              final fg = focused ? tokens.focusFg : tokens.inkMuted;
              return AnimatedContainer(
                duration: EvDurations.fast,
                curve: EvCurves.out,
                width: scale.dp(56),
                height: scale.dp(56),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  border: focused
                      ? null
                      : Border.all(
                          color: theme.line,
                          width: math.max(1.0, scale.dp(1)),
                        ),
                  boxShadow: focused ? tokens.focusRing(scale) : null,
                ),
                child: EvIcon(
                  EvIcons.x,
                  key: const Key('ev_tv_voice_first_clear_icon'),
                  size: scale.type.iconButton(scale.dp(56)),
                  color: fg,
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}
