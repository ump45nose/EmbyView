import 'dart:math' as math;

import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Responsive multi-column media track information section (Video / Audio / Subtitle)
/// with a top file summary bar and dual-theme Cinema / Paper styling.
class EvDetailMediaInfoSection extends StatefulWidget {
  const EvDetailMediaInfoSection({
    super.key,
    required this.detail,
    this.quality,
    this.subtitlesEnabled = false,
    this.subtitleAvailability,
    this.activeVersion,
    this.enableAnimations = true,
  });

  final MediaDetail detail;
  final MediaQuality? quality;
  final bool subtitlesEnabled;
  final SubtitleAvailability? subtitleAvailability;
  final MediaVersion? activeVersion;
  final bool enableAnimations;

  static int columnsForWidth(double width) {
    if (width >= 1080) return 4;
    if (width >= 560) return 2;
    return 1;
  }

  static String formatLanguage(String raw) => const {
    'zh': '简体中文', 'chi': '简体中文', 'zho': '简体中文', 'zh-cn': '简体中文', 'zh-hans': '简体中文', 'chs': '简体中文',
    'zh-tw': '繁体中文', 'zh-hk': '繁体中文', 'zh-hant': '繁体中文', 'cht': '繁体中文',
    'en': '英文', 'eng': '英文', 'ja': '日语', 'jpn': '日语', 'ko': '韩语', 'kor': '韩语',
    'fr': '法语', 'fra': '法语', 'fre': '法语', 'de': '德语', 'deu': '德语', 'ger': '德语',
    'es': '西班牙语', 'spa': '西班牙语', 'it': '意大利语', 'ita': '意大利语',
    'ru': '俄语', 'rus': '俄语', 'pt': '葡萄牙语', 'por': '葡萄牙语',
    'und': '未知语言',
  }[raw.trim().toLowerCase()] ?? raw.trim();

  static String? containerFromFileName(String? fileName) {
    final name = fileName?.trim();
    if (name == null || name.isEmpty) return null;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) return null;
    final ext = name.substring(dot + 1).trim().toUpperCase();
    if (ext.isEmpty || ext.length > 6 || !RegExp(r'^[A-Z0-9]+$').hasMatch(ext)) return null;
    return ext;
  }

  static String? formatSizeBytes(int? bytes) {
    if (bytes == null || bytes <= 0) return null;
    const gb = 1024.0 * 1024.0 * 1024.0;
    const mb = 1024.0 * 1024.0;
    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
    if (bytes >= mb) return '${(bytes / mb).round()} MB';
    return '${(bytes / 1024.0).round()} KB';
  }

  static String? formatBitrateBps(int? bps) {
    if (bps == null || bps <= 0) return null;
    if (bps >= 1000000) {
      final mbps = bps / 1000000.0;
      return mbps >= 10 ? '${mbps.round()} Mbps' : '${mbps.toStringAsFixed(1)} Mbps';
    }
    if (bps >= 1000) return '${(bps / 1000.0).round()} kbps';
    return '$bps bps';
  }

  static String? formatFrameRate(double? fps) {
    if (fps == null || fps <= 0) return null;
    if ((fps - fps.roundToDouble()).abs() < 0.005) return '${fps.round()} fps';
    final s = fps.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return '$s fps';
  }

  static String? formatLevel(double? level) {
    if (level == null || level <= 0) return null;
    if ((level - level.roundToDouble()).abs() < 0.005) return '${level.round()}';
    return level.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  }

  @override
  State<EvDetailMediaInfoSection> createState() => _EvDetailMediaInfoSectionState();
}

class _EvDetailMediaInfoSectionState extends State<EvDetailMediaInfoSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _swapCtrl;

  String get _versionKey =>
      widget.activeVersion?.id ??
      (widget.detail.versions.length == 1 ? widget.detail.versions.first.id : widget.detail.card.id);

  @override
  void initState() {
    super.initState();
    _swapCtrl = AnimationController(
      vsync: this,
      duration: EvDurations.medium,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(EvDetailMediaInfoSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = oldWidget.activeVersion?.id ??
        (oldWidget.detail.versions.length == 1 ? oldWidget.detail.versions.first.id : oldWidget.detail.card.id);
    if (oldKey != _versionKey) {
      final animate = widget.enableAnimations && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
      if (animate) {
        _swapCtrl
          ..value = 0.0
          ..forward();
      } else {
        _swapCtrl.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _swapCtrl.dispose();
    super.dispose();
  }

  MediaVersion? get _effectiveVersion =>
      widget.activeVersion ?? (widget.detail.versions.length == 1 ? widget.detail.versions.first : null);

  List<MediaStreamDetail> _resolvedStreams(MediaVersion? v) {
    final raw = (v != null && v.streams.isNotEmpty) ? v.streams : widget.detail.streams;
    if (raw.isEmpty) return const [];
    final sorted = [...raw];
    sorted.sort((a, b) {
      final t = a.type.index.compareTo(b.type.index);
      return t != 0 ? t : a.index.compareTo(b.index);
    });
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final v = _effectiveVersion;
    final q = v != null ? v.toQuality() : (widget.quality ?? widget.detail.card.quality);
    final streams = _resolvedStreams(v);

    final origin = v?.origin ?? q?.origin;
    final originLabel = switch (origin) {
      MediaOrigin.direct115 => '云盘直连',
      MediaOrigin.nasLocal => '本地片库',
      null => null,
    };
    final container = EvDetailMediaInfoSection.containerFromFileName(v?.fileName);
    final sizeLabel = EvDetailMediaInfoSection.formatSizeBytes(v?.sizeBytes);
    final bitrateLabel = EvDetailMediaInfoSection.formatBitrateBps(v?.bitrateBps);
    final fileName = v?.fileName?.trim().isNotEmpty == true ? v!.fileName!.trim() : null;
    final subStatus = _subtitleStatusPill();

    final hasSummary = originLabel != null || container != null || sizeLabel != null || bitrateLabel != null || fileName != null || subStatus != null;
    final fallbackEntries = streams.isEmpty ? _buildFallbackEntries(t, s, v, q) : const <(String, Widget)>[];

    if (!hasSummary && streams.isEmpty && fallbackEntries.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      key: const Key('ev_detail_media_info'),
      padding: EdgeInsets.only(top: s.rem(2.75)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: s.rem(0.875)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('媒体信息', style: t.shelfStyle(s.font(1.5))),
                if (streams.isNotEmpty) ...[
                  SizedBox(width: s.rem(0.75)),
                  Text(
                    _streamCountSummary(streams),
                    style: t.bodyStyle(s.font(0.875), color: t.ink3)
                        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ],
            ),
          ),
          if (hasSummary) ...[
            _buildSummaryBar(
              t, s,
              originLabel: originLabel,
              container: container,
              sizeLabel: sizeLabel,
              bitrateLabel: bitrateLabel,
              fileName: fileName,
              subStatus: subStatus,
            ),
            SizedBox(height: s.rem(1.0)),
          ],
          if (streams.isNotEmpty)
            _buildTrackGrid(t, s, streams)
          else if (fallbackEntries.isNotEmpty)
            _buildFallbackCard(t, s, fallbackEntries),
        ],
      ),
    );
  }

  String _streamCountSummary(List<MediaStreamDetail> streams) {
    final vCount = streams.where((x) => x.type == MediaStreamType.video).length;
    final aCount = streams.where((x) => x.type == MediaStreamType.audio).length;
    final sCount = streams.where((x) => x.type == MediaStreamType.subtitle).length;
    return [
      if (vCount > 0) '$vCount 视频',
      if (aCount > 0) '$aCount 音频',
      if (sCount > 0) '$sCount 字幕',
    ].join(' · ');
  }

  ({String label, bool highlight})? _subtitleStatusPill() {
    if (!widget.subtitlesEnabled || widget.subtitleAvailability == null) return null;
    final av = widget.subtitleAvailability!;
    if ((av.nasTrackCount ?? 0) > 0) return (label: 'NAS 外挂 ${av.nasTrackCount} 条', highlight: true);
    if (av.hasAiChinese == true) return (label: 'AI 中字已就绪', highlight: true);
    if (av.chinese == ChineseSubtitleState.partial) return (label: '部分字幕', highlight: false);
    if (av.chinese == ChineseSubtitleState.complete) return (label: '中文字幕已就绪', highlight: true);
    return null;
  }

  Widget _buildSummaryBar(
    EvTheme t,
    EvScale s, {
    required String? originLabel,
    required String? container,
    required String? sizeLabel,
    required String? bitrateLabel,
    required String? fileName,
    required ({String label, bool highlight})? subStatus,
  }) {
    final okColor = t.isPaper ? const Color(0xFF5F7346) : const Color(0xFF4FBF7F);
    final okBg = t.isPaper
        ? const Color.fromRGBO(95, 115, 70, 0.14)
        : const Color.fromRGBO(79, 191, 127, 0.14);
    final pillRadius = BorderRadius.circular(s.rem(0.375));
    final numStyle = t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w500, color: t.ink2)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    Widget badge(String label, {Color? bg, Color? fg, Color? border}) => Container(
      padding: EdgeInsets.symmetric(horizontal: s.rem(0.5625), vertical: s.rem(0.22)),
      decoration: BoxDecoration(
        color: bg ?? t.fill2,
        borderRadius: pillRadius,
        border: border != null ? Border.all(color: border, width: 1) : null,
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: t.bodyStyle(s.font(0.8125), fontWeight: FontWeight.w600, color: fg ?? t.ink)
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );

    final bg = t.isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(32, 32, 38, 0.56);
    final borderColor = t.isPaper ? t.line : t.glassBorder;
    final radius = BorderRadius.circular(s.rem(t.radius));

    return Container(
      key: const Key('ev_detail_media_summary'),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: 1),
        boxShadow: t.isPaper ? t.cardShadow : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (!t.isPaper && t.glassEdge.a > 0)
            Positioned(
              left: 1, right: 1, top: 0, height: 1,
              child: IgnorePointer(child: ColoredBox(color: t.glassEdge)),
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: s.rem(1.0), vertical: s.rem(0.75)),
            child: Wrap(
              spacing: s.rem(0.75),
              runSpacing: s.rem(0.5),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (originLabel != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('来源', style: t.bodyStyle(s.font(0.8125), color: t.ink3)),
                      SizedBox(width: s.rem(0.375)),
                      badge(
                        originLabel,
                        bg: t.isPaper ? t.fill2 : t.fill2,
                        border: t.isPaper ? t.line : null,
                      ),
                    ],
                  ),
                if (container != null)
                  badge(
                    container,
                    bg: t.isPaper ? const Color(0xFFF0EEE6) : t.fill,
                    fg: t.ink2,
                    border: t.isPaper ? const Color(0xFFE8E6DC) : t.line,
                  ),
                if (sizeLabel != null) Text(sizeLabel, style: numStyle),
                if (bitrateLabel != null) Text(bitrateLabel, style: numStyle),
                if (subStatus != null)
                  badge(
                    subStatus.label,
                    bg: subStatus.highlight ? okBg : t.fill2,
                    fg: subStatus.highlight ? okColor : t.ink2,
                  ),
                if (fileName != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: s.rem(36)),
                    child: Overlay.maybeOf(context) != null
                        ? Tooltip(
                            message: fileName,
                            child: Text(
                              fileName,
                              key: const Key('ev_detail_media_filename'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodyStyle(s.font(0.8125), color: t.ink3),
                            ),
                          )
                        : Text(
                            fileName,
                            key: const Key('ev_detail_media_filename'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodyStyle(s.font(0.8125), color: t.ink3),
                          ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackGrid(EvTheme t, EvScale s, List<MediaStreamDetail> streams) {
    final typeTotals = <MediaStreamType, int>{};
    for (final st in streams) {
      typeTotals[st.type] = (typeTotals[st.type] ?? 0) + 1;
    }
    final typeCounters = <MediaStreamType, int>{};
    final trackOrdinals = <int>[];
    for (final st in streams) {
      final n = (typeCounters[st.type] ?? 0) + 1;
      typeCounters[st.type] = n;
      trackOrdinals.add(n);
    }

    return LayoutBuilder(
      key: const Key('ev_detail_media_grid'),
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth && constraints.maxWidth > 0
            ? constraints.maxWidth
            : s.size.width;
        final cols = EvDetailMediaInfoSection.columnsForWidth(width);
        final gap = s.rem(1.0);
        final rowCount = (streams.length + cols - 1) ~/ cols;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var r = 0; r < rowCount; r++) ...[
              if (r > 0) SizedBox(height: gap),
              Row(
                key: Key('ev_detail_media_row_$r'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var c = 0; c < cols; c++) ...[
                    if (c > 0) SizedBox(width: gap),
                    Expanded(
                      child: (r * cols + c) < streams.length
                          ? _buildStaggeredCard(
                              index: r * cols + c,
                              stream: streams[r * cols + c],
                              ordinal: trackOrdinals[r * cols + c],
                              typeTotal: typeTotals[streams[r * cols + c].type] ?? 1,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildStaggeredCard({
    required int index,
    required MediaStreamDetail stream,
    required int ordinal,
    required int typeTotal,
  }) {
    final card = _EvMediaTrackCard(
      key: Key('ev_detail_media_card_${stream.type.name}_${stream.index}'),
      stream: stream,
      ordinal: ordinal,
      typeTotal: typeTotal,
    );
    return AnimatedBuilder(
      animation: _swapCtrl,
      builder: (context, child) {
        final raw = _swapCtrl.value;
        if (raw >= 1.0) return child!;
        final step = math.min(index, 6);
        final start = (step * 0.08).clamp(0.0, 0.48);
        final end = (start + 0.52).clamp(start + 0.1, 1.0);
        final local = ((raw - start) / (end - start)).clamp(0.0, 1.0);
        final curved = EvCurves.out.transform(local);
        return Opacity(
          opacity: curved,
          child: Transform.translate(
            offset: Offset(0, (1.0 - curved) * 8.0),
            child: child,
          ),
        );
      },
      child: card,
    );
  }

  List<(String, Widget)> _buildFallbackEntries(
    EvTheme t,
    EvScale s,
    MediaVersion? v,
    MediaQuality? q,
  ) {
    final base = t.bodyStyle(s.font(0.9375), color: t.ink, height: 1.5);
    final ok = base.copyWith(
      color: t.isPaper ? const Color(0xFF5F7346) : const Color(0xFF4FBF7F),
      fontWeight: FontWeight.w500,
    );
    final videoLabel = [
      if (q?.resolution?.trim().isNotEmpty ?? false) q!.resolution!.trim(),
      if (q?.videoRange?.trim().isNotEmpty ?? false) q!.videoRange!.trim(),
    ].join(' · ');
    final audioLabel = q?.audioLabel?.trim() ?? '';

    final subSpans = <InlineSpan>[];
    final rawEmb = (v != null && v.embeddedSubtitleLanguages.isNotEmpty)
        ? v.embeddedSubtitleLanguages
        : widget.detail.embeddedSubtitleLanguages;
    final emb = rawEmb.map(EvDetailMediaInfoSection.formatLanguage).where((x) => x.isNotEmpty).toSet().toList();
    if (emb.isNotEmpty) subSpans.add(TextSpan(text: '内嵌 ${emb.join('、')}', style: base));
    if (widget.subtitlesEnabled && widget.subtitleAvailability != null) {
      final av = widget.subtitleAvailability!;
      void add(String text, TextStyle st) {
        if (subSpans.isNotEmpty) subSpans.add(TextSpan(text: ' · ', style: base));
        subSpans.add(TextSpan(text: text, style: st));
      }
      if ((av.nasTrackCount ?? 0) > 0) {
        add('NAS 外挂 ${av.nasTrackCount} 条', ok);
      } else if (av.hasAiChinese == true) {
        add('AI 中字已就绪', ok);
      } else if (av.chinese == ChineseSubtitleState.partial) {
        add('部分字幕', base);
      } else if (av.chinese == ChineseSubtitleState.complete && emb.isEmpty) {
        add('中文字幕已就绪', ok);
      }
    }

    return [
      if (videoLabel.isNotEmpty) ('视频', Text(videoLabel, style: base)),
      if (audioLabel.isNotEmpty) ('音频', Text(audioLabel, style: base)),
      if (subSpans.isNotEmpty) ('字幕', Text.rich(TextSpan(children: subSpans))),
    ];
  }

  Widget _buildFallbackCard(EvTheme t, EvScale s, List<(String, Widget)> entries) {
    final bg = t.isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(32, 32, 38, 0.56);
    final borderColor = t.isPaper ? t.line : t.glassBorder;
    final radius = BorderRadius.circular(s.rem(t.radius));
    return Container(
      key: const Key('ev_detail_media_fallback'),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: 1),
        boxShadow: t.isPaper ? t.cardShadow : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (!t.isPaper && t.glassEdge.a > 0)
            Positioned(
              left: 1, right: 1, top: 0, height: 1,
              child: IgnorePointer(child: ColoredBox(color: t.glassEdge)),
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: s.rem(1.125), vertical: s.rem(0.375)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < entries.length; i++)
                  Container(
                    padding: EdgeInsets.symmetric(vertical: s.rem(0.5625)),
                    decoration: i < entries.length - 1
                        ? BoxDecoration(border: Border(bottom: BorderSide(color: t.line)))
                        : null,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: s.rem(4.25),
                          child: Text(
                            entries[i].$1,
                            style: t.bodyStyle(s.font(0.875), color: t.ink3, height: 1.5),
                          ),
                        ),
                        SizedBox(width: s.rem(0.75)),
                        Expanded(child: entries[i].$2),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EvMediaTrackCard extends StatefulWidget {
  const _EvMediaTrackCard({
    super.key,
    required this.stream,
    required this.ordinal,
    required this.typeTotal,
  });

  final MediaStreamDetail stream;
  final int ordinal;
  final int typeTotal;

  @override
  State<_EvMediaTrackCard> createState() => _EvMediaTrackCardState();
}

class _EvMediaTrackCardState extends State<_EvMediaTrackCard> {
  static const _paperInk = Color(0xFF141413);
  static const _paperTerracotta = Color(0xFFD97757);

  bool _hovered = false;

  EvIconData get _icon => switch (widget.stream.type) {
    MediaStreamType.video => EvIcons.film,
    MediaStreamType.audio => EvIcons.audio,
    MediaStreamType.subtitle => EvIcons.cc,
  };

  String get _typeTitle => switch (widget.stream.type) {
    MediaStreamType.video => '视频',
    MediaStreamType.audio => '音频',
    MediaStreamType.subtitle => '字幕',
  };

  List<(String, String)> _buildRows() {
    final st = widget.stream;
    final rows = <(String, String)>[];
    void add(String label, String? value) {
      final trimmed = value?.trim();
      if (trimmed != null && trimmed.isNotEmpty) rows.add((label, trimmed));
    }

    final res = st.width != null && st.height != null ? '${st.width}×${st.height}' : null;
    final codec = st.codec?.trim().isNotEmpty == true ? st.codec!.trim().toUpperCase() : null;
    final lang = st.language?.trim().isNotEmpty == true
        ? EvDetailMediaInfoSection.formatLanguage(st.language!)
        : null;
    final embedded = (st.embeddedTitle?.trim().isNotEmpty == true && st.embeddedTitle?.trim() != st.title?.trim())
        ? st.embeddedTitle!.trim()
        : null;

    switch (st.type) {
      case MediaStreamType.video:
        add('标题', st.title);
        add('编解码器', codec);
        add('配置', st.profile);
        add('等级', EvDetailMediaInfoSection.formatLevel(st.level));
        add('分辨率', res);
        add('宽高比', st.aspectRatio);
        add('隔行', st.isInterlaced ? '是' : '否');
        add('帧率', EvDetailMediaInfoSection.formatFrameRate(st.frameRate));
        add('比特率', EvDetailMediaInfoSection.formatBitrateBps(st.bitrateBps));
        add('基色', st.colorPrimaries);
        add('色域', st.colorSpace);
        add('色彩转换', st.colorTransfer);
        add('位深度', st.bitDepth != null ? '${st.bitDepth} bit' : null);
        add('像素格式', st.pixelFormat);
        add('参考帧', st.refFrames != null ? '${st.refFrames}' : null);
      case MediaStreamType.audio:
        add('标题', st.title);
        add('内嵌标题', embedded);
        add('语言', lang);
        add('编解码器', codec);
        add('配置', st.profile);
        add('布局', st.channelLayout);
        add('频道', st.channels != null ? '${st.channels} ch' : null);
        add('采样率', st.sampleRate != null ? '${st.sampleRate} Hz' : null);
        add('位深度', st.bitDepth != null ? '${st.bitDepth} bit' : null);
        add('比特率', EvDetailMediaInfoSection.formatBitrateBps(st.bitrateBps));
        if (st.isDefault) add('默认', '是');
      case MediaStreamType.subtitle:
        add('标题', st.title);
        add('内嵌标题', embedded);
        add('语言', lang);
        add('编解码器', codec);
        add('分辨率', res);
        if (st.isDefault) add('默认', '是');
        if (st.isForced) add('强制', '是');
        if (st.isHearingImpaired) add('听力障碍', '是');
        if (st.isExternal) add('外部', '是');
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final rows = _buildRows();
    final isPaper = t.isPaper;
    final radius = BorderRadius.circular(s.rem(isPaper ? 0.5 : t.radius));

    final bgColor = isPaper
        ? const Color(0xFFFFFFFF)
        : (_hovered ? const Color.fromRGBO(44, 44, 52, 0.72) : const Color.fromRGBO(30, 30, 36, 0.56));
    final borderColor = isPaper
        ? (_hovered ? _paperInk : const Color(0xFFE8E6DC))
        : (_hovered ? t.glassEdge : t.glassBorder);
    final shadows = isPaper
        ? (_hovered
            ? [BoxShadow(offset: Offset(s.rem(0.3125), s.rem(0.3125)), color: _paperTerracotta)]
            : t.cardShadow)
        : (_hovered
            ? const [BoxShadow(offset: Offset(0, 12), blurRadius: 28, color: Color.fromRGBO(0, 0, 0, 0.36))]
            : const [BoxShadow(offset: Offset(0, 4), blurRadius: 16, color: Color.fromRGBO(0, 0, 0, 0.18))]);
    final translateOffset = _hovered
        ? (isPaper ? Offset(-s.rem(0.1875), -s.rem(0.1875)) : Offset(0, -s.rem(0.1875)))
        : Offset.zero;

    final labelStyle = t.bodyStyle(s.font(0.8125), color: t.ink3, height: 1.45);
    final valueStyle = t.bodyStyle(s.font(0.8125), fontWeight: FontWeight.w500, color: t.ink, height: 1.45)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TweenAnimationBuilder<Offset>(
        tween: Tween<Offset>(end: translateOffset),
        duration: EvDurations.normal,
        curve: EvCurves.out,
        builder: (_, offset, child) => Transform.translate(offset: offset, child: child),
        child: AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.soft,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: radius,
            border: Border.all(color: borderColor, width: 1),
            boxShadow: shadows,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (!isPaper && t.glassEdge.a > 0)
                Positioned(
                  left: 1, right: 1, top: 0, height: 1,
                  child: IgnorePointer(child: ColoredBox(color: t.glassEdge)),
                ),
              Padding(
                padding: EdgeInsets.all(s.rem(1.0)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        EvIcon(
                          _icon,
                          size: s.rem(1.0625),
                          color: isPaper ? _paperInk : t.ink,
                          accentColor: isPaper ? _paperTerracotta : t.ink,
                        ),
                        SizedBox(width: s.rem(0.5)),
                        Text(
                          _typeTitle,
                          style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w600, color: t.ink),
                        ),
                        if (widget.typeTotal > 1) ...[
                          SizedBox(width: s.rem(0.375)),
                          Text(
                            '#${widget.ordinal}',
                            style: t.bodyStyle(s.font(0.8125), color: t.ink4)
                                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                        ],
                      ],
                    ),
                    if (rows.isNotEmpty) ...[
                      SizedBox(height: s.rem(0.625)),
                      Container(height: 1, color: t.line),
                      SizedBox(height: s.rem(0.5)),
                      for (var i = 0; i < rows.length; i++)
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: s.rem(0.22)),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: s.rem(4.375),
                                child: Text(
                                  rows[i].$1,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: labelStyle,
                                ),
                              ),
                              SizedBox(width: s.rem(0.5)),
                              Expanded(
                                child: Text(
                                  rows[i].$2,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: valueStyle,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
