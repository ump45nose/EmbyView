import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

/// Top-right single locked-screen capsule mirroring `.plock` in tv4 (2.4s fade, toast on unlock).
class EvTvLockCapsule extends StatefulWidget {
  const EvTvLockCapsule({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvLockCapsule> createState() => _EvTvLockCapsuleState();
}

class _EvTvLockCapsuleState extends State<EvTvLockCapsule> {
  static const _visibleDuration = Duration(milliseconds: 2400);
  Timer? _fadeTimer;
  bool _wasLocked = false, _visible = false;
  int _lastPokeNonce = 0;

  @override
  void initState() {
    super.initState();
    _syncController(widget.controller);
  }

  @override
  void didUpdateWidget(EvTvLockCapsule old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      _detach(old.controller);
      _fadeTimer?.cancel();
      _syncController(widget.controller);
    }
  }

  void _syncController(EvTvPlayerController c) {
    _wasLocked = c.surface.value.isLocked;
    _lastPokeNonce = c.lockPokeNonce.value;
    _visible = _wasLocked;
    c.surface.addListener(_onSurface);
    c.lockPokeNonce.addListener(_onPoke);
    c.qaFlags.addListener(_onQa);
    if (_wasLocked) _scheduleFade();
  }

  void _detach(EvTvPlayerController c) {
    c.surface.removeListener(_onSurface);
    c.lockPokeNonce.removeListener(_onPoke);
    c.qaFlags.removeListener(_onQa);
  }

  void _onSurface() {
    final locked = widget.controller.surface.value.isLocked;
    if (!_wasLocked && locked) {
      _wasLocked = true;
      _showAndSchedule();
    } else if (_wasLocked && !locked) {
      _wasLocked = false;
      _fadeTimer?.cancel();
      if (_visible && mounted) setState(() => _visible = false);
      if (!widget.controller.isDisposed) widget.controller.showToast('已解除锁定', icon: EvIcons.unlock);
    }
  }

  void _onPoke() {
    if (widget.controller.lockPokeNonce.value == _lastPokeNonce) return;
    _lastPokeNonce = widget.controller.lockPokeNonce.value;
    if (widget.controller.surface.value.isLocked) _showAndSchedule();
  }

  void _onQa() {
    if (!widget.controller.surface.value.isLocked) return;
    if (widget.controller.qaFlags.value.pinTransient) {
      _fadeTimer?.cancel();
      if (!_visible && mounted) setState(() => _visible = true);
    } else if (_visible) {
      _scheduleFade();
    }
  }

  void _showAndSchedule() {
    if (!_visible && mounted) setState(() => _visible = true);
    _scheduleFade();
  }

  void _scheduleFade() {
    _fadeTimer?.cancel();
    if (widget.controller.qaFlags.value.pinTransient) return;
    _fadeTimer = Timer(_visibleDuration, () {
      if (mounted && widget.controller.surface.value.isLocked && !widget.controller.qaFlags.value.pinTransient) {
        setState(() => _visible = false);
      }
    });
  }

  @override
  void dispose() {
    _fadeTimer?.cancel();
    if (!widget.controller.isDisposed) _detach(widget.controller);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.controller.surface.value.isLocked) return const SizedBox.shrink();
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final border = tokens.isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.14);
    return Positioned(
      top: scale.safeVertical, right: scale.safeHorizontal,
      child: IgnorePointer(
        child: EvTvVisibilityFade(
          visible: _visible, duration: EvDurations.normal, curve: EvCurves.out,
          child: RepaintBoundary(
            child: DecoratedBox(
              key: const Key('ev_tv_lock_capsule'),
              decoration: BoxDecoration(color: tokens.glass, borderRadius: BorderRadius.circular(999), border: Border.all(color: border)),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: scale.dp(22), vertical: scale.dp(12)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  EvIcon(EvIcons.lock, size: scale.type.icon(scale.type.aux), color: tokens.ink),
                  SizedBox(width: scale.dp(10)),
                  Text('已锁定 · 连按两次返回解锁', maxLines: 1, softWrap: false,
                    style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: tokens.ink, height: 1.1)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
