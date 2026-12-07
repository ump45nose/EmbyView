import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_live_subtitle_layer.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

typedef _TvSubViewState = ({
  bool active,
  String? keyId,
  String? primary,
  String? secondary,
  bool visible,
  double bottomDu,
  EdgeInsets safeInsetsDu,
  double fontScale,
});

/// TV normal-playback subtitle overlay mirroring `.pv-sub` in `tv.html`.
/// Diffs resolved cue text and layout state so 4Hz playback position ticks
/// schedule zero Flutter frames when the visible subtitle is unchanged.
class EvTvPlayerSubtitleLayer extends StatefulWidget {
  const EvTvPlayerSubtitleLayer({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvPlayerSubtitleLayer> createState() => _EvTvPlayerSubtitleLayerState();
}

class _EvTvPlayerSubtitleLayerState extends State<EvTvPlayerSubtitleLayer> {
  late _TvSubViewState _state;

  @override
  void initState() {
    super.initState();
    _state = _compute();
    _attach(widget.controller);
  }

  @override
  void didUpdateWidget(EvTvPlayerSubtitleLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detach(oldWidget.controller);
      _attach(widget.controller);
      _state = _compute();
    }
  }

  void _attach(EvTvPlayerController c) {
    c.snapshot.addListener(_onChanged);
    c.subtitleSnapshot.addListener(_onChanged);
    c.surface.addListener(_onChanged);
    c.introPrompt.addListener(_onChanged);
    c.pauseCardVisible.addListener(_onChanged);
    c.openingState.addListener(_onChanged);
    c.scrubTarget.addListener(_onChanged);
    c.learningMode.addListener(_onChanged);
    c.creditsState.addListener(_onChanged);
    c.subtitleSafeInsetsDu.addListener(_onChanged);
    c.subtitleBottomOverrideDu.addListener(_onChanged);
    c.subtitleFontScale.addListener(_onChanged);
    c.subtitleTimeOffset.addListener(_onChanged);
  }

  void _detach(EvTvPlayerController c) {
    if (c.isDisposed) return;
    c.snapshot.removeListener(_onChanged);
    c.subtitleSnapshot.removeListener(_onChanged);
    c.surface.removeListener(_onChanged);
    c.introPrompt.removeListener(_onChanged);
    c.pauseCardVisible.removeListener(_onChanged);
    c.openingState.removeListener(_onChanged);
    c.scrubTarget.removeListener(_onChanged);
    c.learningMode.removeListener(_onChanged);
    c.creditsState.removeListener(_onChanged);
    c.subtitleSafeInsetsDu.removeListener(_onChanged);
    c.subtitleBottomOverrideDu.removeListener(_onChanged);
    c.subtitleFontScale.removeListener(_onChanged);
    c.subtitleTimeOffset.removeListener(_onChanged);
  }

  void _onChanged() {
    if (!mounted) return;
    final next = _compute();
    if (next != _state) setState(() => _state = next);
  }

  @override
  void dispose() {
    _detach(widget.controller);
    super.dispose();
  }

  SubtitleCue? _resolveSecondary(PlaybackSnapshot snap, SubtitleSnapshot? sub, Duration pos) {
    if ((snap.secondarySubtitleId?.isEmpty ?? true) || sub == null || sub.generation != snap.generation ||
        sub.secondaryTrackId != snap.secondarySubtitleId) {
      return null;
    }
    final cues = sub.secondaryCues;
    return (cues == null || cues.isEmpty) ? null : EvLiveSubtitleLayer.activeCueAt(cues, pos);
  }

  ({String? keyId, String? primary, String? secondary}) _resolveTexts(
    PlaybackSnapshot snap, SubtitleSnapshot? sub, Duration pos,
  ) {
    final selId = snap.selectedSubtitleId;
    if (selId == null || selId.isEmpty) return (keyId: null, primary: null, secondary: null);
    final allowed = snap.subtitleOverlayId != null ||
        widget.controller.customTextSubtitleActive ||
        (snap.nativeSubtitlesSuppressed && sub?.selectedTrackId == selId);
    if (!allowed) return (keyId: null, primary: null, secondary: null);

    final validSub = sub != null && sub.generation == snap.generation ? sub : null;
    final sec = _resolveSecondary(snap, validSub, pos);
    final hasDocCues = validSub != null &&
        validSub.cues != null &&
        validSub.cues!.isNotEmpty &&
        validSub.selectedTrackId == selId;

    if (hasDocCues) {
      final pri = EvLiveSubtitleLayer.activeCueAt(validSub.cues!, pos);
      final priRaw = pri == null ? '' : cleanSubtitleCueText(pri.text);
      final priTrans = pri?.translation == null ? '' : cleanSubtitleCueText(pri!.translation!);
      final secRaw = sec == null ? '' : cleanSubtitleCueText(sec.text);
      final live = snap.liveNativeSubtitle;
      final effectiveSec = secRaw.isNotEmpty
          ? secRaw
          : ((snap.secondarySubtitleId?.isNotEmpty ?? false) && live != null && !live.isBitmap
                ? cleanSubtitleCueText(live.secondaryText ?? '')
                : '');
      final priText = pri == null ? null : (priTrans.isNotEmpty ? priTrans : (priRaw.isNotEmpty ? priRaw : null));
      final secText = effectiveSec.isNotEmpty
          ? effectiveSec
          : (priTrans.isNotEmpty && priRaw.isNotEmpty && priRaw != priTrans ? priRaw : null);
      if (priText == null && effectiveSec.isNotEmpty) {
        return (keyId: sec?.id ?? live?.id, primary: effectiveSec, secondary: null);
      }
      return (keyId: pri?.id, primary: priText, secondary: secText != priText ? secText : null);
    }

    final live = snap.liveNativeSubtitle;
    final pRaw = live != null && !live.isBitmap ? cleanSubtitleCueText(live.primaryText ?? '') : '';
    final sRaw = live != null && !live.isBitmap && snap.secondarySubtitleId != null
        ? cleanSubtitleCueText(live.secondaryText ?? '') : '';
    final docSecRaw = sec == null ? '' : cleanSubtitleCueText(sec.text);
    final effectiveSec = docSecRaw.isNotEmpty ? docSecRaw : sRaw;
    if (pRaw.isNotEmpty) {
      return (keyId: live!.id, primary: pRaw,
          secondary: effectiveSec.isNotEmpty && effectiveSec != pRaw ? effectiveSec : null);
    }
    if (effectiveSec.isNotEmpty) {
      return (keyId: sec?.id ?? live?.id, primary: effectiveSec, secondary: null);
    }
    return (keyId: null, primary: null, secondary: null);
  }

  _TvSubViewState _compute() {
    final c = widget.controller;
    if (c.learningMode.value || c.isCreditsActive || c.isOpeningOverlayActive) {
      return (active: false, keyId: null, primary: null, secondary: null, visible: false, bottomDu: 64.0, safeInsetsDu: EdgeInsets.zero, fontScale: 1.0);
    }
    final snap = c.snapshot.value, sub = c.subtitleSnapshot.value;
    final resolved = _resolveTexts(snap, sub, c.effectiveSubtitlePosition);
    final hasText = resolved.primary != null && resolved.primary!.isNotEmpty;
    final surf = c.surface.value;
    final pausedClean = snap.phase == PlaybackPhase.paused && surf.kind == EvTvSurfaceKind.none;
    final visible = hasText && !c.pauseCardVisible.value && !pausedClean && surf.kind != EvTvSurfaceKind.scrub && !c.hasActiveScrub;
    final showControls = surf.kind == EvTvSurfaceKind.scrub ||
        surf.kind == EvTvSurfaceKind.bottomBar ||
        surf.kind == EvTvSurfaceKind.bottomPopup;
    final bottomDu = c.subtitleBottomOverrideDu.value ?? (showControls ? 220.0 : 64.0);
    final baseSafe = c.subtitleSafeInsetsDu.value;
    final avoidSkipIntro = c.introPromptActive &&
        (surf.isNone || surf.kind == EvTvSurfaceKind.bottomBar) &&
        baseSafe.left == 0 &&
        baseSafe.right == 0;
    final safeInsetsDu = avoidSkipIntro
        ? EdgeInsets.fromLTRB(380.0, baseSafe.top, 380.0, baseSafe.bottom)
        : baseSafe;
    return (
      active: true,
      keyId: resolved.keyId,
      primary: resolved.primary,
      secondary: resolved.secondary,
      visible: visible,
      bottomDu: bottomDu,
      safeInsetsDu: safeInsetsDu,
      fontScale: c.subtitleFontScale.value,
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    if (!st.active) return const SizedBox.shrink();
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final priText = st.primary, secText = st.secondary, fScale = st.fontScale;
    final hasText = priText != null && priText.isNotEmpty;
    final edge = scale.dp(1.5);
    final shadows = [
      Shadow(offset: Offset(-edge, -edge), blurRadius: scale.dp(2), color: const Color.fromRGBO(0, 0, 0, 0.88)),
      Shadow(offset: Offset(edge, -edge), blurRadius: scale.dp(2), color: const Color.fromRGBO(0, 0, 0, 0.88)),
      Shadow(offset: Offset(-edge, edge), blurRadius: scale.dp(2), color: const Color.fromRGBO(0, 0, 0, 0.88)),
      Shadow(offset: Offset(edge, edge), blurRadius: scale.dp(2), color: const Color.fromRGBO(0, 0, 0, 0.88)),
      Shadow(offset: Offset(0, scale.dp(2.5)), blurRadius: scale.dp(8), color: const Color.fromRGBO(0, 0, 0, 0.85)),
    ];
    final safe = st.safeInsetsDu;

    return AnimatedPositioned(
      key: const Key('ev_tv_player_subtitle_pos'), duration: EvDurations.normal, curve: EvCurves.out,
      left: scale.dp(48 + safe.left), right: scale.dp(48 + safe.right), bottom: scale.dp(st.bottomDu + safe.bottom),
      child: IgnorePointer(
        child: RepaintBoundary(
          child: EvTvVisibilityFade(
            visible: st.visible, duration: EvDurations.fast, curve: EvCurves.soft,
            child: hasText
                ? Column(key: ValueKey('ev_tv_sub_${st.keyId}_$priText'), mainAxisSize: MainAxisSize.min, children: [
                    Text(priText, key: const Key('ev_tv_player_subtitle_primary'), textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(scale.display(50 * fScale), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF), height: 1.35).copyWith(shadows: shadows)),
                    if (secText != null && secText.isNotEmpty) ...[
                      SizedBox(height: scale.dp(4)),
                      Text(secText, key: const Key('ev_tv_player_subtitle_secondary'), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(math.max(scale.type.aux, scale.dp(33 * fScale)), fontWeight: FontWeight.w500, color: const Color.fromRGBO(255, 255, 255, 0.88), height: 1.35).copyWith(shadows: shadows)),
                    ],
                  ])
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
