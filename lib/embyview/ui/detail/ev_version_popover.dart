import 'dart:math' as math;

import 'package:flutter/material.dart' show Colors, Tooltip;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Version selector trigger button placed next to Play on multi-version movies
/// (`.verbtn` in `.spec/mockups/proto.css`).
class EvVersionButton extends StatefulWidget {
  const EvVersionButton({
    super.key,
    required this.activeVersion,
    required this.totalCount,
    required this.onPressed,
    this.focusNode,
  });

  final MediaVersion activeVersion;
  final int totalCount;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  State<EvVersionButton> createState() => _EvVersionButtonState();
}

class _EvVersionButtonState extends State<EvVersionButton> {
  bool _hovered = false, _focused = false, _pressed = false;
  bool get _hi => _hovered || _focused;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final v = widget.activeVersion;
    final height = s.buttonHeight;
    final radius = BorderRadius.circular(t.isPaper ? s.rem(0.625) : 999.0);

    final Color fgColor;
    final Color bgColor;
    final Color borderColor;
    List<BoxShadow>? shadows;
    var useGlass = false;

    if (t.isPaper && t.onImage) {
      fgColor = Colors.white;
      bgColor = Color.fromRGBO(255, 255, 255, _hi ? 0.24 : 0.14);
      borderColor = const Color.fromRGBO(255, 255, 255, 0.28);
      useGlass = true;
    } else if (t.isPaper) {
      fgColor = t.ink;
      bgColor = _hi ? const Color(0xFFF0EEE6) : Colors.white;
      borderColor = const Color(0xFFD1CFC5);
    } else {
      fgColor = t.ink;
      bgColor = _hi ? t.fill3 : t.glass;
      borderColor = t.glassBorder;
      shadows = t.glassShadow;
      useGlass = !_hi;
    }

    final onDark = !t.isPaper || t.onImage;
    final videoBadges = [
      for (final b in loadingSpecBadges(v))
        if (b != MediaSpecBadge.dolbyAtmos) b,
    ];
    final has4k = videoBadges.contains(MediaSpecBadge.uhd4k);
    final hasRangeBadge = videoBadges.any(
      (b) =>
          b == MediaSpecBadge.dolbyVision ||
          b == MediaSpecBadge.hdr10Plus ||
          b == MediaSpecBadge.hdr,
    );
    final resLabel = v.resolution.trim();
    final rawRange = v.videoRange?.trim() ?? '';
    final codec = v.videoCodec?.trim().toUpperCase() ?? '';
    final fallbackTag = !hasRangeBadge && rawRange.isNotEmpty
        ? rawRange
        : (!hasRangeBadge && !has4k && codec.isNotEmpty
            ? switch (codec) {
                'H265' || 'HEVC' => 'HEVC',
                'H264' || 'AVC' => 'H.264',
                _ => codec,
              }
            : '');

    final badgeWidgets = <Widget>[
      if (has4k)
        EvSpecBadge(badge: MediaSpecBadge.uhd4k, onDark: onDark)
      else if (resLabel.isNotEmpty)
        EvNeutralSpecBadge(label: resLabel, onDark: onDark),
      for (final b in videoBadges)
        if (b != MediaSpecBadge.uhd4k) EvSpecBadge(badge: b, onDark: onDark),
      if (fallbackTag.isNotEmpty &&
          fallbackTag.toLowerCase() != resLabel.toLowerCase())
        EvNeutralSpecBadge(label: fallbackTag, onDark: onDark),
    ];
    if (badgeWidgets.isEmpty) {
      final fallbackName = v.name.trim().isNotEmpty ? v.name.trim() : '默认';
      badgeWidgets.add(EvNeutralSpecBadge(label: fallbackName, onDark: onDark));
    }

    final semanticRes = has4k ? '4K' : resLabel;
    final semanticRange = videoBadges.contains(MediaSpecBadge.dolbyVision)
        ? '杜比视界'
        : videoBadges.contains(MediaSpecBadge.hdr10Plus)
            ? 'HDR10+'
            : videoBadges.contains(MediaSpecBadge.hdr)
                ? 'HDR'
                : rawRange;
    final semanticSpec = [
      if (semanticRes.isNotEmpty) semanticRes,
      if (semanticRange.isNotEmpty &&
          semanticRange.toLowerCase() != semanticRes.toLowerCase())
        semanticRange,
    ].join(' ');
    final semanticLabel =
        '版本：${semanticSpec.isNotEmpty ? semanticSpec : v.name}，共 ${widget.totalCount} 个版本';

    final inner = SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.fromLTRB(s.rem(1.125), 0, s.rem(1.0), 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < badgeWidgets.length; i++) ...[
              if (i > 0) SizedBox(width: s.rem(0.375)),
              badgeWidgets[i],
            ],
            SizedBox(width: s.rem(0.5)),
            EvIcon(
              EvIcons.down,
              size: s.rem(0.75),
              color: fgColor.withValues(alpha: fgColor.a * 0.5),
            ),
          ],
        ),
      ),
    );

    final surface = useGlass
        ? EvGlass(
            borderRadius: radius,
            color: bgColor,
            borderColor: borderColor,
            shadows: shadows,
            blurSigma: t.isPaper ? 20 : null,
            child: inner,
          )
        : AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.soft,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: radius,
              border: Border.all(color: borderColor, width: 1),
              boxShadow: shadows,
            ),
            child: inner,
          );

    return Semantics(
      button: true,
      label: semanticLabel,
      child: Tooltip(
        message: '选择版本',
        child: Focus(
          focusNode: widget.focusNode,
          onFocusChange: (val) => setState(() => _focused = val),
          onKeyEvent: (_, event) {
            if (!evIsActivateKey(event)) return KeyEventResult.ignored;
            widget.onPressed();
            return KeyEventResult.handled;
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() { _hovered = false; _pressed = false; }),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              onTap: widget.onPressed,
              child: AnimatedScale(
                scale: _pressed ? 0.96 : _hi ? 1.04 : 1.0,
                duration: EvDurations.normal,
                curve: EvCurves.spring,
                child: surface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Anchored popover listing all available [MediaVersion] entries for a movie
/// (`.pop.glass.verpop` in `.spec/mockups/proto.css` & `openVer` in `proto.js`).
class EvVersionPopover extends StatelessWidget {
  const EvVersionPopover({
    super.key,
    required this.versions,
    required this.activeVersion,
    required this.defaultRule,
    required this.warnHighBitrate,
    required this.anchorRect,
    required this.onSelect,
    required this.onOpenPlaySettings,
    required this.onDismiss,
  });

  final List<MediaVersion> versions;
  final MediaVersion activeVersion;
  final DefaultVersionRule defaultRule;
  final bool warnHighBitrate;
  final Rect anchorRect;
  final ValueChanged<MediaVersion> onSelect;
  final VoidCallback onOpenPlaySettings;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final vw = s.size.width > 0 ? s.size.width : 1440.0;
    final vh = s.size.height > 0 ? s.size.height : 900.0;
    final margin = s.rem(1);
    final popW = math.min(s.rem(34), math.max(s.rem(20), vw - s.rem(2)));
    final left = anchorRect.left.clamp(margin, math.max(margin, vw - popW - margin)).toDouble();
    final spaceAbove = anchorRect.top - margin;
    final spaceBelow = vh - anchorRect.bottom - margin;
    final openDownward = spaceAbove < s.rem(18) && spaceBelow > spaceAbove;
    final top = openDownward
        ? (anchorRect.bottom + 10.0).clamp(margin, math.max(margin, vh - s.rem(8))).toDouble()
        : null;
    final bottom = openDownward
        ? null
        : (vh - anchorRect.top + 10.0).clamp(margin, math.max(margin, vh - s.rem(8))).toDouble();
    final availVertical = openDownward
        ? (vh - (top ?? margin) - margin)
        : (vh - (bottom ?? margin) - margin);
    final listMaxHeight = math.max(
      s.rem(7.5),
      math.min(vh * 0.55, availVertical - s.rem(7.5)),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onDismiss,
      },
      child: FocusScope(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: EvModalScrim(
                key: const Key('ev_version_popover_scrim'),
                onDismiss: onDismiss,
              ),
            ),
            Positioned(
              left: left,
              top: top,
              bottom: bottom,
              width: popW,
              child: EvGlass(
                key: const Key('ev_version_popover'),
                solid: t.isPaper,
                borderRadius: BorderRadius.circular(s.rem(1.125)),
                padding: EdgeInsets.all(s.rem(0.5)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: listMaxHeight),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final v in versions)
                              EvVersionRow(
                                key: Key('ev_version_row_${v.id}'),
                                version: v,
                                selected: v.id == activeVersion.id,
                                autofocus: v.id == activeVersion.id,
                                warnHighBitrate: warnHighBitrate,
                                onTap: () => onSelect(v),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      margin: EdgeInsets.only(top: s.rem(0.375)),
                      padding: EdgeInsets.fromLTRB(s.rem(0.75), s.rem(0.75), s.rem(0.75), s.rem(0.375)),
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: t.line))),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                style: t.bodyStyle(s.font(0.875), color: t.ink3),
                                children: [
                                  const TextSpan(text: '没选过时默认 '),
                                  TextSpan(
                                    text: defaultVersionRuleSentenceLabel(defaultRule),
                                    style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w600, color: t.ink),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(width: s.rem(1)),
                          EvButton.ghost(
                            key: const Key('ev_version_open_settings'),
                            small: true,
                            glass: false,
                            label: '改默认规则',
                            onPressed: onOpenPlaySettings,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EvVersionRow extends StatefulWidget {
  const EvVersionRow({
    super.key,
    required this.version,
    required this.selected,
    this.autofocus = false,
    required this.warnHighBitrate,
    required this.onTap,
  });

  final MediaVersion version;
  final bool selected;
  final bool autofocus;
  final bool warnHighBitrate;
  final VoidCallback onTap;

  @override
  State<EvVersionRow> createState() => _EvVersionRowState();
}

class _EvVersionRowState extends State<EvVersionRow> {
  bool _hovered = false, _focused = false;
  bool get _hi => _hovered || _focused;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), v = widget.version;
    final rowBg = _hi
        ? (widget.selected && t.isPaper ? const Color(0xFFE8E6DC) : t.fill2)
        : widget.selected
        ? (t.isPaper ? const Color(0xFFF0EEE6) : t.fill)
        : Colors.transparent;

    final specBadges = loadingSpecBadges(v);
    final is4k = specBadges.contains(MediaSpecBadge.uhd4k);
    final hasAtmos = specBadges.contains(MediaSpecBadge.dolbyAtmos);
    final hasHdrBadge = specBadges.any(
      (b) =>
          b == MediaSpecBadge.dolbyVision ||
          b == MediaSpecBadge.hdr10Plus ||
          b == MediaSpecBadge.hdr,
    );
    final secondarySpecBadges = [
      for (final b in specBadges)
        if (b != MediaSpecBadge.uhd4k) b,
    ];
    final onDark = !t.isPaper;

    final badge = SizedBox(
      width: s.rem(4),
      child: Center(
        child: is4k
            ? EvSpecBadge(badge: MediaSpecBadge.uhd4k, onDark: onDark, scaleFactor: 1.15)
            : EvNeutralSpecBadge(label: v.resolution, onDark: onDark, scaleFactor: 1.15),
      ),
    );

    final metaParts = <String>[
      if (v.formattedSizeGb.isNotEmpty) v.formattedSizeGb,
      if (v.formattedBitrateMbps.isNotEmpty) v.formattedBitrateMbps,
      v.origin == MediaOrigin.direct115 ? '115 云盘直连' : '本地片库',
    ];
    final showWarn = widget.warnHighBitrate && v.isHighBitrate;

    return Semantics(
      button: true,
      selected: widget.selected,
      label: '${v.resolution} ${v.name}',
      child: Focus(
        autofocus: widget.autofocus,
        onFocusChange: (val) => setState(() => _focused = val),
        onKeyEvent: (_, event) {
          if (!evIsActivateKey(event)) return KeyEventResult.ignored;
          widget.onTap();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.875)),
              decoration: BoxDecoration(
                color: rowBg,
                borderRadius: BorderRadius.circular(s.rem(0.875)),
                border: _focused ? Border.all(color: t.focusColor, width: 1.5) : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  badge,
                  SizedBox(width: s.rem(1)),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyStyle(s.font(1.0625), fontWeight: FontWeight.w600, color: t.ink),
                        ),
                        SizedBox(height: s.rem(0.4375)),
                        Wrap(
                          spacing: s.rem(0.5),
                          runSpacing: s.rem(0.35),
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final b in secondarySpecBadges)
                              EvSpecBadge(badge: b, onDark: onDark),
                            if (!hasHdrBadge)
                              EvNeutralSpecBadge(
                                label: (v.videoRange != null && v.videoRange!.isNotEmpty) ? v.videoRange! : 'SDR',
                                onDark: onDark,
                              ),
                            if (v.videoCodec != null && v.videoCodec!.isNotEmpty)
                              EvNeutralSpecBadge(label: v.videoCodec!, onDark: onDark),
                            if (!hasAtmos && v.audioLabel != null && v.audioLabel!.isNotEmpty)
                              EvNeutralSpecBadge(label: v.audioLabel!, onDark: onDark),
                          ],
                        ),
                        SizedBox(height: s.rem(0.4375)),
                        Text.rich(
                          TextSpan(
                            style: t.bodyStyle(s.font(0.875), color: t.ink3),
                            children: [
                              TextSpan(text: metaParts.join(' · ')),
                              if (showWarn) ...[
                                const TextSpan(text: ' · '),
                                TextSpan(
                                  text: '外网较慢时可能卡顿',
                                  style: t.bodyStyle(
                                    s.font(0.875),
                                    fontWeight: FontWeight.w500,
                                    color: t.isPaper ? const Color(0xFFB56B12) : const Color(0xFFF0A64A),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: s.rem(1)),
                  SizedBox(
                    width: s.rem(1.5),
                    child: widget.selected
                        ? Center(child: EvIcon(EvIcons.check, size: s.rem(1.25), color: t.ink))
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
