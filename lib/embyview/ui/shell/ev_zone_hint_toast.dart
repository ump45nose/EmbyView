import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/platform_mode.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Top-center frosted glass toast shown briefly (~1.4s) when switching zones
/// via LB / RB (`[` / `]` / PageUp / PageDown / Channel ±).
/// Mirrors `.railtoast` from `mockups/proto/proto.css` L2331-2336.
class EvZoneHintToast extends StatefulWidget {
  const EvZoneHintToast({
    super.key,
    required this.navLogic,
    this.previewHint,
  });

  final NavLogic navLogic;

  /// Optional forced hint for screenshot / preview harnesses.
  final NavZoneHint? previewHint;

  @override
  State<EvZoneHintToast> createState() => _EvZoneHintToastState();
}

class _EvZoneHintToastState extends State<EvZoneHintToast> {
  StreamSubscription<NavZoneHint>? _sub;
  Timer? _hideTimer;
  NavZoneHint? _activeHint;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    if (widget.previewHint != null) {
      _activeHint = widget.previewHint;
      _visible = true;
    }
    _attach(widget.navLogic);
  }

  @override
  void didUpdateWidget(EvZoneHintToast oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.navLogic, widget.navLogic)) {
      _detach();
      _attach(widget.navLogic);
    }
    if (oldWidget.previewHint != widget.previewHint) {
      if (widget.previewHint != null) {
        _hideTimer?.cancel();
        _hideTimer = null;
        _activeHint = widget.previewHint;
        _visible = true;
      } else {
        _visible = false;
      }
    }
  }

  void _attach(NavLogic logic) {
    _sub = logic.zoneHints.listen(_onHint);
  }

  void _detach() {
    unawaited(_sub?.cancel());
    _sub = null;
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  int _hintSerial = 0;

  void _onHint(NavZoneHint hint) {
    if (!mounted) return;
    final serial = ++_hintSerial;
    _hideTimer?.cancel();
    _hideTimer = null;
    setState(() {
      _activeHint = hint;
      _visible = true;
    });
    // Start the 1.4s auto-hide countdown after the visible frame paints so
    // heavy zone transitions on slower TV hardware never eat into display time.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || serial != _hintSerial || widget.previewHint != null) return;
      _hideTimer?.cancel();
      _hideTimer = Timer(hint.displayDuration, () {
        _hideTimer = null;
        if (mounted && serial == _hintSerial && widget.previewHint == null) {
          setState(() => _visible = false);
        }
      });
    });
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hint = widget.previewHint ?? _activeHint;
    final visible = widget.previewHint != null || _visible;
    if (hint == null) return const SizedBox.shrink();

    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final zones = widget.navLogic.state.zones;

    final sideReserve = scale.rem(scale.isBig ? 10.5 : 11.25);

    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(sideReserve, scale.rem(1.0), sideReserve, 0),
          child: AnimatedSlide(
            offset: visible ? Offset.zero : const Offset(0, -0.3),
            duration: disableAnimations ? Duration.zero : EvDurations.medium,
            curve: EvCurves.out,
            child: AnimatedOpacity(
              key: const Key('ev_zone_hint_toast'),
              opacity: visible ? 1.0 : 0.0,
              duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 300),
              curve: EvCurves.soft,
              child: EvGlass(
                borderRadius: BorderRadius.circular(999),
                padding: EdgeInsets.all(scale.rem(0.3125)),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _KeyCap(label: isEmbyViewAndroidTv ? 'CH−' : 'LB', theme: theme, scale: scale),
                      for (var i = 0; i < zones.length; i++) ...[
                        if (i > 0) SizedBox(width: scale.rem(0.25)),
                        _ZoneChip(
                          zone: zones[i],
                          active: zones[i].id == hint.zoneId,
                          theme: theme,
                          scale: scale,
                          disableAnimations: disableAnimations,
                        ),
                      ],
                      _KeyCap(label: isEmbyViewAndroidTv ? 'CH+' : 'RB', theme: theme, scale: scale),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap({required this.label, required this.theme, required this.scale});
  final String label;
  final EvTheme theme;
  final EvScale scale;

  @override
  Widget build(BuildContext context) {
    final borderColor = theme.isPaper
        ? theme.ink.withValues(alpha: 0.24)
        : theme.fg.withValues(alpha: 0.22);
    return Container(
      key: Key('ev_zone_hint_keycap_${label.toLowerCase()}'),
      margin: EdgeInsets.symmetric(horizontal: scale.rem(0.5)),
      padding: EdgeInsets.symmetric(
        horizontal: scale.rem(0.5),
        vertical: scale.rem(0.1875),
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(scale.rem(0.375)),
        border: Border.all(
          color: borderColor,
          width: scale.isBig ? 1.5 : 1.0,
        ),
      ),
      child: Text(
        label,
        style: theme.bodyStyle(
          scale.fontAux,
          fontWeight: FontWeight.w600,
          color: theme.ink3,
        ),
      ),
    );
  }
}

class _ZoneChip extends StatelessWidget {
  const _ZoneChip({
    required this.zone,
    required this.active,
    required this.theme,
    required this.scale,
    required this.disableAnimations,
  });

  final ZoneTile zone;
  final bool active;
  final EvTheme theme;
  final EvScale scale;
  final bool disableAnimations;

  @override
  Widget build(BuildContext context) {
    final fg = active ? theme.indFg : theme.ink3;
    return AnimatedContainer(
      duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 300),
      curve: EvCurves.out,
      height: scale.rem(2.5),
      padding: EdgeInsets.symmetric(horizontal: scale.rem(active ? 1.0 : 0.75)),
      decoration: BoxDecoration(
        color: active ? theme.indBg : const Color(0x00000000),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          EvIcon(
            EvIcons.byKey(zone.iconKey),
            size: scale.rem(1.25),
            color: fg,
            active: active,
          ),
          if (active) ...[
            SizedBox(width: scale.rem(0.5)),
            Text(
              zone.name,
              maxLines: 1,
              softWrap: false,
              style: theme.bodyStyle(
                scale.font(1.0),
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
