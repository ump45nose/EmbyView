import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

enum TvDetailSubtitleMode { auto, track, off }

@immutable
class TvDetailSubtitleSelection {
  const TvDetailSubtitleSelection.auto() : mode = TvDetailSubtitleMode.auto, streamIndex = null, chipLabel = '中文';
  const TvDetailSubtitleSelection.off() : mode = TvDetailSubtitleMode.off, streamIndex = null, chipLabel = '关闭';
  const TvDetailSubtitleSelection.track({required this.streamIndex, required this.chipLabel}) : mode = TvDetailSubtitleMode.track;

  final TvDetailSubtitleMode mode;
  final int? streamIndex;
  final String chipLabel;
  bool get isAuto => mode == TvDetailSubtitleMode.auto;
  bool get isTrack => mode == TvDetailSubtitleMode.track;
  bool get isOff => mode == TvDetailSubtitleMode.off;
}

@immutable
class TvDetailSubtitleOption {
  const TvDetailSubtitleOption({
    required this.id, required this.title, required this.chipLabel,
    this.subtitle, this.tag, this.streamIndex, this.isAuto = false, this.isOff = false,
  });
  final String id, title, chipLabel;
  final String? subtitle, tag;
  final int? streamIndex;
  final bool isAuto, isOff;
}

String _langLabel(String raw) {
  final n = normalizePreferenceLanguageCode(raw);
  return n != null ? subtitleLanguageLabel(n) : (raw.trim().isEmpty ? '未知语言' : raw.trim());
}

String _shortSubChip(String title, String? lang) {
  final l = '${title.toLowerCase()} ${lang?.toLowerCase() ?? ''}';
  if (l.contains('双语') || l.contains('bilingual')) return '双语';
  if (l.contains('繁') || l.contains('hant') || l.contains('cht')) return '繁中';
  if (l.contains('简') || l.contains('中') || l.contains('chi') || l.contains('zho') || l.contains('zh')) return '中文';
  if (l.contains('英') || l.contains('eng') || l.contains('en')) return '英语';
  if (l.contains('日') || l.contains('jpn') || l.contains('ja')) return '日语';
  if (l.contains('韩') || l.contains('kor') || l.contains('ko')) return '韩语';
  final t = title.trim();
  return t.length <= 4 ? t : '${t.substring(0, 4)}…';
}

String? _subCodec(String? raw) {
  final c = raw?.trim().toLowerCase() ?? '';
  if (c.isEmpty) return null;
  if (c.contains('ass') || c.contains('ssa')) return 'ASS';
  if (c.contains('subrip') || c == 'srt') return 'SRT';
  if (c.contains('pgs')) return 'PGS';
  if (c.contains('vtt')) return 'VTT';
  return c.contains('dvd') ? 'VobSub' : c.toUpperCase();
}

List<TvDetailSubtitleOption> buildTvDetailSubtitleOptions({
  required List<MediaStreamDetail> streams,
  List<String> embeddedLanguages = const [],
}) {
  final out = <TvDetailSubtitleOption>[
    const TvDetailSubtitleOption(id: 'auto', title: '自动', chipLabel: '中文', subtitle: '中文优先', isAuto: true),
  ];
  final subs = streams.where((s) => s.type == MediaStreamType.subtitle).toList();
  for (final st in subs) {
    final lang = st.language?.trim().isNotEmpty == true ? _langLabel(st.language!) : null;
    final title = st.title?.trim().isNotEmpty == true ? st.title!.trim() : (lang ?? '字幕 #${st.index}');
    final codec = _subCodec(st.codec);
    out.add(TvDetailSubtitleOption(
      id: 'stream_${st.index}', title: title, chipLabel: _shortSubChip(title, st.language),
      subtitle: [?codec, st.isExternal ? 'NAS 同目录' : '内嵌'].join(' · '),
      tag: codec == 'ASS' ? '特效' : (st.isDefault ? '默认' : null), streamIndex: st.index,
    ));
  }
  if (subs.isEmpty && embeddedLanguages.isNotEmpty) {
    final seen = <String>{};
    for (var i = 0; i < embeddedLanguages.length; i++) {
      final label = _langLabel(embeddedLanguages[i]);
      if (!seen.add(label)) continue;
      out.add(TvDetailSubtitleOption(
        id: 'lang_$i', title: label, chipLabel: _shortSubChip(label, embeddedLanguages[i]),
        subtitle: '内嵌', streamIndex: null,
      ));
    }
  }
  out.add(const TvDetailSubtitleOption(id: 'off', title: '关闭字幕', chipLabel: '关闭', isOff: true));
  return out;
}

/// Circular TV icon action button supporting active solid highlight and focus caption.
class EvTvActionIconButton extends StatelessWidget {
  const EvTvActionIconButton({
    super.key, required this.icon, required this.focusCaption, this.active = false,
    this.focusNode, this.onPressed, this.onFocusChange, this.onActivity, this.onKeyEvent,
  });

  final EvIconData icon;
  final String focusCaption;
  final bool active;
  final FocusNode? focusNode;
  final VoidCallback? onPressed, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), enabled = onPressed != null, h = scale.dp(60);
    return EvTvFocusable(
      kind: EvTvFocusKind.button, focusNode: focusNode, canRequestFocus: enabled,
      onSelect: onPressed, onFocusChange: onFocusChange, onActivity: onActivity, onKeyEvent: onKeyEvent, semanticLabel: focusCaption,
      builder: (_, focused) {
        final alpha = enabled ? 1.0 : 0.45;
        final rawBg = focused ? EvTvFocusStyle.invertedBg(theme) : (active ? theme.brand : theme.fill2);
        final rawFg = focused ? EvTvFocusStyle.invertedFg(theme) : (active ? const Color(0xFFFFFFFF) : theme.ink);
        final bg = alpha < 1.0 ? rawBg.withValues(alpha: rawBg.a * alpha) : rawBg;
        final fg = alpha < 1.0 ? rawFg.withValues(alpha: rawFg.a * alpha) : rawFg;
        final rawBorder = focused || active ? null : (theme.isPaper ? const Color(0xFFE2DFD3) : const Color.fromRGBO(255, 255, 255, 0.08));
        final border = rawBorder != null && alpha < 1.0 ? rawBorder.withValues(alpha: rawBorder.a * alpha) : rawBorder;
        final capHeight = scale.auxFont(19) * 1.3;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedContainer(
            duration: EvDurations.fast, curve: EvCurves.out, width: h, height: h, alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg, borderRadius: BorderRadius.circular(999),
              border: border != null ? Border.all(color: border, width: math.max(1.0, scale.dp(1))) : null,
              boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null,
            ),
            child: EvIcon(icon, size: scale.dp(26), color: fg),
          ),
          SizedBox(height: scale.dp(8)),
          SizedBox(
            height: capHeight,
            child: EvTvVisibilityFade(
              visible: focused,
              child: Text(focusCaption, maxLines: 1, softWrap: false,
                style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w500, color: theme.ink2)),
            ),
          ),
        ]);
      },
    );
  }
}

class TvPopupOption {
  const TvPopupOption({this.key, required this.title, this.subtitle, this.tag, this.selected = false, this.leadingIcon, required this.onSelect, this.sectionHeader});
  final Key? key;
  final String title;
  final String? subtitle, tag, sectionHeader;
  final bool selected;
  final EvIconData? leadingIcon;
  final VoidCallback onSelect;
}

/// Modal D-pad popup menu for detail subtitle picker and more menu (version + BGM).
class EvTvDetailPopupMenu extends StatelessWidget {
  const EvTvDetailPopupMenu({super.key, required this.title, required this.options, required this.onDismiss, this.onActivity, this.widthDu = 560});
  final String title;
  final List<TvPopupOption> options;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;
  final double widthDu;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final sel = options.indexWhere((o) => o.selected);
    return EvTvPopupMenu(
      title: title, itemCount: options.length, initialFocusIndex: sel >= 0 ? sel : 0,
      maxWidthDu: widthDu, maxHeightDu: 720, onDismiss: onDismiss,
      itemBuilder: (_, i, node, onKey) {
        final opt = options[i];
        final row = EvTvMenuRow(
          key: opt.key, focusNode: node, onSelect: opt.onSelect, onKeyEvent: onKey, onActivity: onActivity,
          semanticLabel: opt.title, minHeightDu: 58,
          builder: (_, focused, fg) {
            final subFg = focused ? fg.withValues(alpha: 0.65) : theme.ink3;
            final accent = focused ? fg : (theme.isPaper ? theme.brand : const Color(0xFFF3B48F));
            return Row(children: [
              SizedBox(width: scale.dp(30), child: opt.leadingIcon != null
                  ? EvIcon(opt.leadingIcon!, size: scale.dp(24), color: opt.selected ? accent : fg)
                  : (opt.selected ? EvIcon(EvIcons.check, size: scale.dp(24), color: accent) : null)),
              SizedBox(width: scale.dp(12)),
              Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(opt.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(scale.bodyFont(23), fontWeight: focused || opt.selected ? FontWeight.w600 : FontWeight.w500, color: opt.selected && !focused ? accent : fg)),
                if (opt.subtitle?.isNotEmpty == true) ...[SizedBox(height: scale.dp(3)), Text(opt.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: subFg))],
              ])),
              if (opt.tag?.isNotEmpty == true) ...[
                SizedBox(width: scale.dp(10)),
                Container(padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(3)),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(scale.dp(8)), border: Border.all(color: subFg.withValues(alpha: 0.45))),
                  child: Text(opt.tag!, style: theme.bodyStyle(scale.auxFont(19), color: subFg))),
              ],
            ]);
          },
        );
        if (opt.sectionHeader == null) return row;
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (i > 0) Container(height: 1, margin: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(8)), color: theme.line),
          Padding(padding: EdgeInsets.fromLTRB(scale.dp(16), scale.dp(6), scale.dp(16), scale.dp(8)),
            child: Text(opt.sectionHeader!, style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600, color: theme.ink3))),
          row,
        ]);
      },
    );
  }
}
