import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

enum TvDetailSubtitleMode { auto, track, ai, off }

@immutable
class TvDetailSubtitleSelection {
  const TvDetailSubtitleSelection.auto() : mode = TvDetailSubtitleMode.auto, streamIndex = null, chipLabel = '中文';

  const TvDetailSubtitleSelection.ai() : mode = TvDetailSubtitleMode.ai, streamIndex = null, chipLabel = 'AI 中字';

  const TvDetailSubtitleSelection.off() : mode = TvDetailSubtitleMode.off, streamIndex = null, chipLabel = '关闭';

  const TvDetailSubtitleSelection.track({required this.streamIndex, required this.chipLabel})
    : mode = TvDetailSubtitleMode.track;

  final TvDetailSubtitleMode mode;
  final int? streamIndex;
  final String chipLabel;

  bool get isAuto => mode == TvDetailSubtitleMode.auto;
  bool get isAi => mode == TvDetailSubtitleMode.ai;
  bool get isTrack => mode == TvDetailSubtitleMode.track;
  bool get isOff => mode == TvDetailSubtitleMode.off;
}

@immutable
class TvDetailSubtitleOption {
  const TvDetailSubtitleOption({
    required this.id,
    required this.title,
    required this.chipLabel,
    this.subtitle,
    this.tag,
    this.streamIndex,
    this.isAuto = false,
    this.isAi = false,
    this.isOff = false,
  });

  final String id, title, chipLabel;
  final String? subtitle, tag;
  final int? streamIndex;
  final bool isAuto, isAi, isOff;
}

String _langLabel(String raw) {
  final n = normalizePreferenceLanguageCode(raw);
  return n != null ? subtitleLanguageLabel(n) : (raw.trim().isEmpty ? '未知语言' : raw.trim());
}

String _shortSubChip(String title, String? lang) {
  final l = '${title.toLowerCase()} ${lang?.toLowerCase() ?? ''}';
  if (l.contains('双语') || l.contains('bilingual')) return '双语';
  if (l.contains('繁') || l.contains('hant') || l.contains('cht')) return '繁中';
  if (l.contains('简') || l.contains('中') || l.contains('chi') || l.contains('zho') || l.contains('zh')) {
    return '中文';
  }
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
  bool hasAiReady = false,
}) {
  final out = <TvDetailSubtitleOption>[
    const TvDetailSubtitleOption(id: 'auto', title: '自动', chipLabel: '中文', subtitle: '中文优先', isAuto: true),
  ];
  final subs = streams.where((s) => s.type == MediaStreamType.subtitle).toList();
  for (final st in subs) {
    final lang = st.language?.trim().isNotEmpty == true ? _langLabel(st.language!) : null;
    final title = st.title?.trim().isNotEmpty == true ? st.title!.trim() : (lang ?? '字幕 #${st.index}');
    final codec = _subCodec(st.codec);
    out.add(
      TvDetailSubtitleOption(
        id: 'stream_${st.index}',
        title: title,
        chipLabel: _shortSubChip(title, st.language),
        subtitle: [?codec, st.isExternal ? 'NAS 同目录' : '内嵌'].join(' · '),
        tag: codec == 'ASS' ? '特效' : (st.isDefault ? '默认' : null),
        streamIndex: st.index,
      ),
    );
  }
  if (subs.isEmpty && embeddedLanguages.isNotEmpty) {
    final seen = <String>{};
    for (var i = 0; i < embeddedLanguages.length; i++) {
      final label = _langLabel(embeddedLanguages[i]);
      if (!seen.add(label)) continue;
      out.add(
        TvDetailSubtitleOption(
          id: 'lang_$i',
          title: label,
          chipLabel: _shortSubChip(label, embeddedLanguages[i]),
          subtitle: '内嵌',
          streamIndex: null,
        ),
      );
    }
  }
  if (hasAiReady) {
    out.add(
      const TvDetailSubtitleOption(id: 'ai', title: 'AI 中字', chipLabel: 'AI 中字', subtitle: 'NAS 同目录 · 已就绪', isAi: true),
    );
  }
  out.add(const TvDetailSubtitleOption(id: 'off', title: '关闭字幕', chipLabel: '关闭', isOff: true));
  return out;
}

/// Circular TV icon action button using [EvTvTokens] dual-theme focus styling.
class EvTvActionIconButton extends StatelessWidget {
  const EvTvActionIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    this.active = false,
    this.onImage = false,
    this.diameterDu = 60.0,
    this.focusNode,
    this.autofocus = false,
    this.onPressed,
    this.onFocusChange,
    this.onActivity,
    this.onKeyEvent,
  });

  final EvIconData icon;
  final String semanticLabel;
  final bool active, onImage, autofocus;
  final double diameterDu;
  final FocusNode? focusNode;
  final VoidCallback? onPressed, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final enabled = onPressed != null;
    final h = scale.dp(diameterDu);

    return EvTvFocusable(
      kind: EvTvFocusKind.button,
      focusNode: focusNode,
      autofocus: autofocus,
      canRequestFocus: enabled,
      onSelect: onPressed,
      onFocusChange: onFocusChange,
      onActivity: onActivity,
      onKeyEvent: onKeyEvent,
      semanticLabel: semanticLabel,
      builder: (_, focused) {
        final alpha = enabled ? 1.0 : 0.45;
        final idleBg = onImage ? const Color.fromRGBO(24, 24, 29, 0.72) : theme.fill2;
        final idleFg = onImage ? const Color(0xFFFFFFFF) : tokens.ink;
        final rawBg = focused ? tokens.focusBg : (active ? tokens.accent : idleBg);
        final rawFg = focused ? tokens.focusFg : (active ? const Color(0xFFFAF9F5) : idleFg);
        final bg = alpha < 1.0 ? rawBg.withValues(alpha: rawBg.a * alpha) : rawBg;
        final fg = alpha < 1.0 ? rawFg.withValues(alpha: rawFg.a * alpha) : rawFg;
        final rawBorder = (focused || active)
            ? null
            : (onImage ? const Color.fromRGBO(255, 255, 255, 0.18) : theme.line);
        final border = rawBorder != null && alpha < 1.0 ? rawBorder.withValues(alpha: rawBorder.a * alpha) : rawBorder;

        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          width: h,
          height: h,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: border != null ? Border.all(color: border, width: math.max(1.0, scale.dp(1))) : null,
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: EvIcon(icon, size: scale.type.iconButton(h), color: fg),
        );
      },
    );
  }
}

/// Full-overview modal dialog (`展开全部`), dismissed with Back.
class EvTvOverviewModal extends StatefulWidget {
  const EvTvOverviewModal({
    super.key,
    required this.title,
    this.tagline,
    required this.overview,
    required this.onDismiss,
    this.onActivity,
  });

  final String title, overview;
  final String? tagline;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvOverviewModal> createState() => _EvTvOverviewModalState();
}

class _EvTvOverviewModalState extends State<EvTvOverviewModal> {
  final FocusNode _closeNode = FocusNode(debugLabel: 'ev_tv_ov_close');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && evTvFocusUsable(_closeNode)) _closeNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _closeNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    return EvTvSolidPanel(
      key: const Key('ev_tv_detail_modal_overview_panel'),
      side: EvTvPanelSide.center,
      constraints: BoxConstraints(maxWidth: scale.dp(920), maxHeight: scale.dp(760)),
      padding: EdgeInsets.all(scale.dp(36)),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, e) {
          if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back) {
            widget.onDismiss();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.15)),
            if (widget.tagline?.trim().isNotEmpty == true) ...[
              SizedBox(height: scale.dp(10)),
              Text(
                widget.tagline!.trim(),
                style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: tokens.accent),
              ),
            ],
            SizedBox(height: scale.dp(20)),
            Flexible(
              child: SingleChildScrollView(
                child: Text(
                  widget.overview,
                  style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted, height: 1.6),
                ),
              ),
            ),
            SizedBox(height: scale.dp(28)),
            Align(
              alignment: Alignment.centerRight,
              child: EvTvPill(
                key: const Key('ev_tv_overview_close_btn'),
                focusNode: _closeNode,
                label: '关闭',
                selected: true,
                onActivity: widget.onActivity,
                onPressed: widget.onDismiss,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Multi-version picker modal (`proto.js:3155`) with per-version badges and
/// footer link to `EvTvSettingsRoute(initialSection: 'play')`.
class EvTvVersionPickerModal extends StatefulWidget {
  const EvTvVersionPickerModal({
    super.key,
    required this.versions,
    required this.activeVersionId,
    required this.defaultRule,
    required this.onPick,
    required this.onOpenRuleSettings,
    required this.onDismiss,
    this.onActivity,
  });

  final List<MediaVersion> versions;
  final String? activeVersionId;
  final DefaultVersionRule defaultRule;
  final ValueChanged<MediaVersion> onPick;
  final VoidCallback onOpenRuleSettings;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvVersionPickerModal> createState() => _EvTvVersionPickerModalState();
}

class _EvTvVersionPickerModalState extends State<EvTvVersionPickerModal> {
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'ev_tv_ver_scope');
  late final List<FocusNode> _nodes = List.generate(
    widget.versions.length + 1,
    (i) => FocusNode(debugLabel: 'ev_tv_ver_item_$i'),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _nodes.isEmpty) return;
      final sel = widget.versions.indexWhere((v) => v.id == widget.activeVersionId);
      final idx = sel >= 0 ? sel : 0;
      if (evTvFocusUsable(_nodes[idx])) _nodes[idx].requestFocus();
    });
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _scope.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(int idx, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.up && idx > 0) {
      _nodes[idx - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down && idx + 1 < _nodes.length) {
      _nodes[idx + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      widget.onDismiss();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _ruleLabel(DefaultVersionRule r) => switch (r) {
    DefaultVersionRule.bestQuality => '画质最高',
    DefaultVersionRule.smallestSize => '体积最小',
    DefaultVersionRule.lastSimilar => '上次选的同类版本',
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);

    return FocusScope(
      node: _scope,
      autofocus: true,
      child: EvTvSolidPanel(
        key: const Key('ev_tv_detail_modal_version_panel'),
        side: EvTvPanelSide.center,
        constraints: BoxConstraints(minWidth: scale.dp(760), maxWidth: scale.dp(860), maxHeight: scale.dp(780)),
        padding: EdgeInsets.all(scale.dp(28)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('选择版本', style: theme.displayStyle(scale.type.label, color: tokens.ink, height: 1.15)),
                SizedBox(width: scale.dp(16)),
                Expanded(
                  child: Text(
                    '${widget.versions.length} 个版本 · 选了会记在这部片上',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted),
                  ),
                ),
              ],
            ),
            SizedBox(height: scale.dp(18)),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < widget.versions.length; i++) ...[
                      if (i > 0) SizedBox(height: scale.dp(10)),
                      _buildVersionRow(theme, tokens, scale, i, widget.versions[i]),
                    ],
                  ],
                ),
              ),
            ),
            SizedBox(height: scale.dp(18)),
            Container(height: 1, color: theme.line),
            SizedBox(height: scale.dp(16)),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '没选过时默认：${_ruleLabel(widget.defaultRule)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted),
                  ),
                ),
                SizedBox(width: scale.dp(16)),
                EvTvPill(
                  key: const Key('ev_tv_ver_default_rule_btn'),
                  focusNode: _nodes.last,
                  label: '改默认规则',
                  onActivity: widget.onActivity,
                  onKeyEvent: (_, e) => _handleKey(widget.versions.length, e),
                  onPressed: widget.onOpenRuleSettings,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVersionRow(EvTheme theme, EvTvTokens tokens, EvTvScale scale, int index, MediaVersion v) {
    final active = v.id == widget.activeVersionId;
    final metaParts = <String>[
      if (v.videoRange?.trim().isNotEmpty == true) v.videoRange!.trim() else 'SDR',
      if (v.videoCodec?.trim().isNotEmpty == true) v.videoCodec!.trim(),
      if (v.audioLabel?.trim().isNotEmpty == true) v.audioLabel!.trim(),
      if (v.formattedSizeGb.isNotEmpty) v.formattedSizeGb,
      if (v.formattedBitrateMbps.isNotEmpty) v.formattedBitrateMbps,
      v.origin == MediaOrigin.direct115 ? '云盘直连' : '本地片库',
      if (v.isHighBitrate) '外网较慢时可能卡顿',
    ];
    final title = v.name.trim().isNotEmpty ? v.name.trim() : v.resolution;

    return EvTvRowTile(
      key: Key('ev_tv_ver_opt_${v.id}'),
      focusNode: _nodes[index],
      title: active ? '$title · 正在用' : title,
      subtitle: metaParts.join(' · '),
      valueText: v.resolution,
      selected: active,
      onActivity: widget.onActivity,
      onKeyEvent: (_, e) => _handleKey(index, e),
      onPressed: () => widget.onPick(v),
    );
  }
}

/// Subtitle picker modal shared by detail hero and single-episode info modal.
class EvTvSubtitlePickerModal extends StatefulWidget {
  const EvTvSubtitlePickerModal({
    super.key,
    required this.options,
    required this.selection,
    required this.isMovie,
    this.isEpisodeScoped = false,
    required this.onPick,
    this.onStartAi,
    this.onSearchOnline,
    required this.onDismiss,
    this.onActivity,
  });

  final List<TvDetailSubtitleOption> options;
  final TvDetailSubtitleSelection selection;
  final bool isMovie, isEpisodeScoped;
  final ValueChanged<TvDetailSubtitleOption> onPick;
  final VoidCallback? onStartAi, onSearchOnline;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvSubtitlePickerModal> createState() => _EvTvSubtitlePickerModalState();
}

class _EvTvSubtitlePickerModalState extends State<EvTvSubtitlePickerModal> {
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'ev_tv_sub_scope');
  late final List<FocusNode> _nodes;

  int get _extraCount => (widget.isMovie && widget.onStartAi != null ? 1 : 0) + (widget.onSearchOnline != null ? 1 : 0);

  bool _isSelected(TvDetailSubtitleOption o) {
    final s = widget.selection;
    if (o.isAuto) return s.isAuto;
    if (o.isAi) return s.isAi;
    if (o.isOff) return s.isOff;
    if (!s.isTrack) return false;
    return o.streamIndex != null ? s.streamIndex == o.streamIndex : s.streamIndex == null && s.chipLabel == o.chipLabel;
  }

  @override
  void initState() {
    super.initState();
    _nodes = List.generate(widget.options.length + _extraCount, (i) => FocusNode(debugLabel: 'ev_tv_sub_item_$i'));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _nodes.isEmpty) return;
      final sel = widget.options.indexWhere(_isSelected);
      final idx = sel >= 0 ? sel : 0;
      if (evTvFocusUsable(_nodes[idx])) _nodes[idx].requestFocus();
    });
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _scope.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(int idx, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.up && idx > 0) {
      _nodes[idx - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down && idx + 1 < _nodes.length) {
      _nodes[idx + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      widget.onDismiss();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    var extraIdx = widget.options.length;
    final showAiGo = widget.isMovie && widget.onStartAi != null;
    final showSearchGo = widget.onSearchOnline != null;

    return FocusScope(
      node: _scope,
      autofocus: true,
      child: EvTvSolidPanel(
        key: const Key('ev_tv_detail_modal_subtitle_panel'),
        side: EvTvPanelSide.center,
        constraints: BoxConstraints(minWidth: scale.dp(620), maxWidth: scale.dp(720), maxHeight: scale.dp(880)),
        padding: EdgeInsets.all(scale.dp(24)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('字幕', style: theme.displayStyle(scale.type.label, color: tokens.ink, height: 1.15)),
                if (widget.isEpisodeScoped) ...[
                  SizedBox(width: scale.dp(14)),
                  Text('只记在这一集', style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted)),
                ],
              ],
            ),
            SizedBox(height: scale.dp(16)),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < widget.options.length; i++) ...[
                      if (i > 0) SizedBox(height: scale.dp(6)),
                      EvTvRowTile(
                        key: Key('ev_tv_sub_opt_${widget.options[i].id}'),
                        focusNode: _nodes[i],
                        title: widget.options[i].title,
                        subtitle: widget.options[i].subtitle,
                        valueText: widget.options[i].tag,
                        selected: _isSelected(widget.options[i]),
                        onActivity: widget.onActivity,
                        onKeyEvent: (_, e) => _handleKey(i, e),
                        onPressed: () => widget.onPick(widget.options[i]),
                      ),
                    ],
                    if (showAiGo || showSearchGo) ...[
                      SizedBox(height: scale.dp(12)),
                      Container(height: 1, color: theme.line),
                      SizedBox(height: scale.dp(12)),
                    ],
                    if (showAiGo)
                      () {
                        final idx = extraIdx++;
                        return EvTvRowTile(
                          key: const Key('ev_tv_sub_go_ai'),
                          focusNode: _nodes[idx],
                          icon: EvIcons.aisub,
                          title: '生成 AI 中字',
                          subtitle: '起播后自动翻译并保存至 NAS 同目录',
                          onActivity: widget.onActivity,
                          onKeyEvent: (_, e) => _handleKey(idx, e),
                          onPressed: widget.onStartAi,
                        );
                      }(),
                    if (showAiGo && showSearchGo) SizedBox(height: scale.dp(6)),
                    if (showSearchGo)
                      () {
                        final idx = extraIdx++;
                        return EvTvRowTile(
                          key: const Key('ev_tv_sub_go_search'),
                          focusNode: _nodes[idx],
                          icon: EvIcons.search,
                          title: '在线搜索字幕…',
                          subtitle: '起播并打开字幕搜索面板',
                          onActivity: widget.onActivity,
                          onKeyEvent: (_, e) => _handleKey(idx, e),
                          onPressed: widget.onSearchOnline,
                        );
                      }(),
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

/// Season AI Chinese subtitle cost estimate dialog (`C3.2.3`).
class EvTvSeasonAiQuoteModal extends StatefulWidget {
  const EvTvSeasonAiQuoteModal({
    super.key,
    required this.seriesTitle,
    required this.quote,
    required this.submitting,
    this.errorText,
    required this.onConfirm,
    required this.onDismiss,
    this.onActivity,
  });

  final String seriesTitle;
  final SeasonQuote quote;
  final bool submitting;
  final String? errorText;
  final VoidCallback onConfirm, onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvSeasonAiQuoteModal> createState() => _EvTvSeasonAiQuoteModalState();
}

class _EvTvSeasonAiQuoteModalState extends State<EvTvSeasonAiQuoteModal> {
  final FocusNode _cancelNode = FocusNode(debugLabel: 'ev_tv_ai_quote_cancel');
  final FocusNode _confirmNode = FocusNode(debugLabel: 'ev_tv_ai_quote_go');

  bool get _canConfirm =>
      !widget.submitting && widget.quote.budget == BudgetState.available && widget.quote.pendingCount > 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _canConfirm ? _confirmNode : _cancelNode;
      if (evTvFocusUsable(target)) target.requestFocus();
    });
  }

  @override
  void dispose() {
    _cancelNode.dispose();
    _confirmNode.dispose();
    super.dispose();
  }

  ({String label, Color color, String defaultWhy}) _budgetInfo(EvTheme theme) => switch (widget.quote.budget) {
    BudgetState.available => (label: '预算可用', color: evTvOkColor(theme), defaultWhy: ''),
    BudgetState.exceeded => (label: '已超出本月预算', color: evTvErrorColor(theme), defaultWhy: '本月 AI 翻译费用已达上限，请下月再试或调整预算'),
    BudgetState.missingCredentials => (
      label: '缺少所需 API 密钥',
      color: evTvWarnColor(theme),
      defaultWhy: '请先在「设置 · AI 字幕」里填写翻译接口密钥',
    ),
    BudgetState.unknown => (label: '无法确认本月预算', color: evTvWarnColor(theme), defaultWhy: '计费接口暂时没有回应，请稍后重试'),
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final q = widget.quote;
    final budget = _budgetInfo(theme);
    final usd = (q.estimatedCostMicros / 1000000.0).toStringAsFixed(2);
    final why = q.reason?.trim().isNotEmpty == true
        ? q.reason!.trim()
        : (q.pendingCount <= 0 ? '本季所有剧集均已有完整中文字幕，无需生成' : budget.defaultWhy);

    Widget kvRow(String k, String v, {Color? valueColor}) => Padding(
      padding: EdgeInsets.symmetric(vertical: scale.dp(8)),
      child: Row(
        children: [
          SizedBox(
            width: scale.dp(180),
            child: Text(k, style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted)),
          ),
          Expanded(
            child: Text(
              v,
              style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: valueColor ?? tokens.ink),
            ),
          ),
        ],
      ),
    );

    return EvTvSolidPanel(
      key: const Key('ev_tv_detail_modal_ai_quote_panel'),
      side: EvTvPanelSide.center,
      constraints: BoxConstraints(minWidth: scale.dp(740), maxWidth: scale.dp(820)),
      padding: EdgeInsets.all(scale.dp(32)),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, e) {
          if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back) {
            widget.onDismiss();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('AI 中字 · 整季费用估算', style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.15)),
            SizedBox(height: scale.dp(8)),
            Text(
              '${widget.seriesTitle} · ${q.seasonName}',
              style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted),
            ),
            SizedBox(height: scale.dp(20)),
            kvRow('待生成集数', '${q.pendingCount} 集（已有完整中字 ${q.completedCount} 集）'),
            kvRow('预估费用', '\$$usd'),
            kvRow('预算状态', budget.label, valueColor: budget.color),
            if (why.isNotEmpty) ...[
              SizedBox(height: scale.dp(12)),
              Text(
                why,
                key: const Key('ev_tv_ai_quote_reason'),
                style: theme.bodyStyle(scale.type.aux, color: budget.color, height: 1.4),
              ),
            ],
            if (widget.errorText != null && widget.errorText!.isNotEmpty) ...[
              SizedBox(height: scale.dp(12)),
              Text(widget.errorText!, style: theme.bodyStyle(scale.type.aux, color: evTvErrorColor(theme))),
            ],
            SizedBox(height: scale.dp(26)),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                EvTvPill(
                  key: const Key('ev_tv_ai_quote_cancel'),
                  focusNode: _cancelNode,
                  label: '取消',
                  onActivity: widget.onActivity,
                  onKeyEvent: (_, e) {
                    final a = EvTvGamepadMapper.resolveEvent(e);
                    if (a == EvTvAction.right && _canConfirm) {
                      _confirmNode.requestFocus();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  onPressed: widget.onDismiss,
                ),
                SizedBox(width: scale.dp(16)),
                EvTvPill(
                  key: const Key('ev_tv_ai_quote_confirm'),
                  focusNode: _confirmNode,
                  label: widget.submitting ? '提交中…' : '确认生成',
                  selected: _canConfirm,
                  onActivity: widget.onActivity,
                  onKeyEvent: (_, e) {
                    final a = EvTvGamepadMapper.resolveEvent(e);
                    if (a == EvTvAction.left) {
                      _cancelNode.requestFocus();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  onPressed: _canConfirm ? widget.onConfirm : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Active season AI job queue modal with 2-step cancel confirmation (`C3.2.3`).
class EvTvSeasonAiQueueModal extends StatefulWidget {
  const EvTvSeasonAiQueueModal({
    super.key,
    required this.job,
    required this.onCancelJob,
    required this.onDismiss,
    this.onActivity,
  });

  final SeasonJob job;
  final Future<void> Function(String jobId) onCancelJob;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvSeasonAiQueueModal> createState() => _EvTvSeasonAiQueueModalState();
}

class _EvTvSeasonAiQueueModalState extends State<EvTvSeasonAiQueueModal> {
  final FocusNode _cancelTriggerNode = FocusNode(debugLabel: 'ev_tv_aiq_trig');
  final FocusNode _confirmCancelNode = FocusNode(debugLabel: 'ev_tv_aiq_ok');
  final FocusNode _keepNode = FocusNode(debugLabel: 'ev_tv_aiq_keep');
  bool _confirming = false;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && evTvFocusUsable(_cancelTriggerNode)) {
        _cancelTriggerNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _cancelTriggerNode.dispose();
    _confirmCancelNode.dispose();
    _keepNode.dispose();
    super.dispose();
  }

  String _stateLabel(EpisodeJobState s) => switch (s) {
    EpisodeJobState.queued => '排队',
    EpisodeJobState.reading => '读取中',
    EpisodeJobState.transcribing => '听写中',
    EpisodeJobState.translating => '翻译中',
    EpisodeJobState.completed => '完成',
    EpisodeJobState.failed => '失败',
    EpisodeJobState.cancelled => '已取消',
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final j = widget.job;

    return EvTvSolidPanel(
      key: const Key('ev_tv_detail_modal_ai_queue_panel'),
      side: EvTvPanelSide.center,
      constraints: BoxConstraints(minWidth: scale.dp(700), maxWidth: scale.dp(800), maxHeight: scale.dp(780)),
      padding: EdgeInsets.all(scale.dp(30)),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, e) {
          if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back) {
            if (_confirming) {
              setState(() => _confirming = false);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && evTvFocusUsable(_cancelTriggerNode)) {
                  _cancelTriggerNode.requestFocus();
                }
              });
            } else {
              widget.onDismiss();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'AI 中字 · ${j.seasonName}',
                    style: theme.displayStyle(scale.type.label, color: tokens.ink),
                  ),
                ),
                Text(
                  '${j.completedCount} / ${j.total}',
                  style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w700, color: tokens.accent),
                ),
              ],
            ),
            SizedBox(height: scale.dp(16)),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final ep in j.episodes.take(8))
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: scale.dp(8)),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                ep.episodeNumber != null ? '第 ${ep.episodeNumber} 集 · ${ep.name}' : ep.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.bodyStyle(scale.type.body, color: tokens.ink),
                              ),
                            ),
                            SizedBox(width: scale.dp(16)),
                            Text(
                              _stateLabel(ep.state),
                              style: theme.bodyStyle(
                                scale.type.aux,
                                fontWeight: FontWeight.w600,
                                color: ep.state == EpisodeJobState.completed
                                    ? evTvOkColor(theme)
                                    : ep.state == EpisodeJobState.failed
                                    ? evTvErrorColor(theme)
                                    : tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SizedBox(height: scale.dp(18)),
            Container(height: 1, color: theme.line),
            SizedBox(height: scale.dp(18)),
            if (_confirming) ...[
              Text(
                '确定取消本季 AI 中字生成？已完成的 ${j.completedCount} 集将保留。',
                style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted),
              ),
              SizedBox(height: scale.dp(18)),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  EvTvPill(
                    key: const Key('ev_tv_ai_queue_keep'),
                    focusNode: _keepNode,
                    label: '继续生成',
                    onActivity: widget.onActivity,
                    onKeyEvent: (_, e) {
                      if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.right) {
                        _confirmCancelNode.requestFocus();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    onPressed: () {
                      setState(() => _confirming = false);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && evTvFocusUsable(_cancelTriggerNode)) {
                          _cancelTriggerNode.requestFocus();
                        }
                      });
                    },
                  ),
                  SizedBox(width: scale.dp(16)),
                  EvTvPill(
                    key: const Key('ev_tv_ai_queue_cancel_confirm'),
                    focusNode: _confirmCancelNode,
                    label: _cancelling ? '取消中…' : '确认取消整季',
                    accent: true,
                    onActivity: widget.onActivity,
                    onKeyEvent: (_, e) {
                      if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.left) {
                        _keepNode.requestFocus();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    onPressed: _cancelling
                        ? null
                        : () async {
                            setState(() => _cancelling = true);
                            await widget.onCancelJob(j.id);
                            if (mounted) widget.onDismiss();
                          },
                  ),
                ],
              ),
            ] else
              Align(
                alignment: Alignment.centerRight,
                child: EvTvPill(
                  key: const Key('ev_tv_ai_queue_cancel_btn'),
                  focusNode: _cancelTriggerNode,
                  icon: EvIcons.x,
                  label: '取消整季…',
                  onActivity: widget.onActivity,
                  onPressed: () {
                    setState(() => _confirming = true);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && evTvFocusUsable(_confirmCancelNode)) {
                        _confirmCancelNode.requestFocus();
                      }
                    });
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Single-episode detail modal (`C3.2.3`) with play, mark watched, and subtitle selection.
class EvTvEpisodeInfoModal extends StatefulWidget {
  const EvTvEpisodeInfoModal({
    super.key,
    required this.episode,
    required this.seasonLabel,
    required this.watched,
    required this.subtitleLabel,
    required this.onPlay,
    required this.onToggleWatched,
    required this.onOpenSubtitles,
    required this.onDismiss,
    this.onActivity,
  });

  final EpisodeCard episode;
  final String seasonLabel, subtitleLabel;
  final bool watched;
  final VoidCallback onPlay, onToggleWatched, onOpenSubtitles, onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvEpisodeInfoModal> createState() => _EvTvEpisodeInfoModalState();
}

class _EvTvEpisodeInfoModalState extends State<EvTvEpisodeInfoModal> {
  final FocusNode _playNode = FocusNode(debugLabel: 'ev_tv_epinfo_play');
  final FocusNode _seenNode = FocusNode(debugLabel: 'ev_tv_epinfo_seen');
  final FocusNode _subNode = FocusNode(debugLabel: 'ev_tv_epinfo_sub');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && evTvFocusUsable(_playNode)) _playNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _playNode.dispose();
    _seenNode.dispose();
    _subNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(int idx, KeyEvent e) {
    final nodes = [_playNode, _seenNode, _subNode];
    final a = EvTvGamepadMapper.resolveEvent(e);
    if (a == EvTvAction.left && idx > 0) {
      nodes[idx - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right && idx + 1 < nodes.length) {
      nodes[idx + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      widget.onDismiss();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final ep = widget.episode;
    final heading = ep.episodeNumber != null ? '第 ${ep.episodeNumber} 集 · ${ep.card.title}' : ep.card.title;
    final dur = ep.card.duration != null && ep.card.duration!.inMinutes > 0 ? '${ep.card.duration!.inMinutes} 分钟' : '';
    final meta = [widget.seasonLabel, if (dur.isNotEmpty) dur, if (ep.card.year != null) '${ep.card.year}'].join(' · ');
    final overview = ep.card.overview?.trim() ?? '';

    return EvTvSolidPanel(
      key: const Key('ev_tv_detail_modal_epinfo_panel'),
      side: EvTvPanelSide.center,
      constraints: BoxConstraints(maxWidth: scale.dp(880), maxHeight: scale.dp(820)),
      padding: EdgeInsets.all(scale.dp(32)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ep.still.layers.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(scale.dp(16)),
              child: SizedBox(
                height: scale.dp(260),
                child: EvTvArtwork(
                  plan: ep.still,
                  designWidth: 820,
                  overrideFit: BoxFit.cover,
                  showFallbackTitle: false,
                ),
              ),
            ),
            SizedBox(height: scale.dp(22)),
          ],
          Text(
            heading,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.15),
          ),
          if (meta.isNotEmpty) ...[
            SizedBox(height: scale.dp(8)),
            Text(meta, style: theme.bodyStyle(scale.type.aux, color: tokens.inkMuted)),
          ],
          if (overview.isNotEmpty) ...[
            SizedBox(height: scale.dp(16)),
            Text(
              overview,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted, height: 1.5),
            ),
          ],
          SizedBox(height: scale.dp(26)),
          Row(
            children: [
              EvTvPill(
                key: const Key('ev_tv_epinfo_play'),
                focusNode: _playNode,
                icon: EvIcons.play,
                label: '播放',
                selected: true,
                onActivity: widget.onActivity,
                onKeyEvent: (_, e) => _handleKey(0, e),
                onPressed: widget.onPlay,
              ),
              SizedBox(width: scale.dp(14)),
              EvTvPill(
                key: const Key('ev_tv_epinfo_seen'),
                focusNode: _seenNode,
                icon: widget.watched ? EvIcons.ok : EvIcons.check,
                label: widget.watched ? '已看' : '标为已看',
                selected: widget.watched,
                onActivity: widget.onActivity,
                onKeyEvent: (_, e) => _handleKey(1, e),
                onPressed: widget.onToggleWatched,
              ),
              SizedBox(width: scale.dp(14)),
              EvTvPill(
                key: const Key('ev_tv_epinfo_sub'),
                focusNode: _subNode,
                icon: EvIcons.cc,
                label: widget.subtitleLabel,
                onActivity: widget.onActivity,
                onKeyEvent: (_, e) => _handleKey(2, e),
                onPressed: widget.onOpenSubtitles,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// TV guidance modal when local Whisper ASR is unavailable (Android TV runtime, `C3.2.3`).
class EvTvSeasonAiUnsupportedModal extends StatefulWidget {
  const EvTvSeasonAiUnsupportedModal({
    super.key,
    required this.onDismiss,
    this.onActivity,
  });

  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvSeasonAiUnsupportedModal> createState() => _EvTvSeasonAiUnsupportedModalState();
}

class _EvTvSeasonAiUnsupportedModalState extends State<EvTvSeasonAiUnsupportedModal> {
  final FocusNode _okNode = FocusNode(debugLabel: 'ev_tv_ai_unsupported_ok');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && evTvFocusUsable(_okNode)) _okNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _okNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    return EvTvSolidPanel(
      key: const Key('ev_tv_season_ai_unsupported_modal'),
      side: EvTvPanelSide.center,
      constraints: BoxConstraints(minWidth: scale.dp(720), maxWidth: scale.dp(820)),
      padding: EdgeInsets.all(scale.dp(32)),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, e) {
          if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back) {
            widget.onDismiss();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('整季 AI 中字', style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.15)),
            SizedBox(height: scale.dp(18)),
            Text(
              '电视端未内置本机语音听写引擎，暂不支持后台批量生成整季字幕。播放单集时可按遥控器 → 打开右侧「字幕」面板，将外语字幕 AI 翻译为简体中文并保存至 NAS；也可在 Mac 桌面端发起整季生成。',
              style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted, height: 1.55),
            ),
            SizedBox(height: scale.dp(28)),
            Align(
              alignment: Alignment.centerRight,
              child: EvTvPill(
                key: const Key('ev_tv_season_ai_unsupported_ok'),
                focusNode: _okNode,
                label: '知道了',
                selected: true,
                onActivity: widget.onActivity,
                onPressed: widget.onDismiss,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
