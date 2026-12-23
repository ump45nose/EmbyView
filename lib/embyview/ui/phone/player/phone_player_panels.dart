import 'dart:math' as math;

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../contracts/learning.dart';
import '../../../contracts/media.dart';
import '../../../contracts/subtitles.dart';
import '../../icons/ev_icons.dart';
import '../../player/controls/ev_player_format.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import 'phone_player_controls.dart';

const Color _kSurfaceSolidBg = Color.fromRGBO(24, 24, 29, 0.96);
const Color _kSurfaceBorder = Color.fromRGBO(255, 255, 255, 0.08);
const Color _kWarmAccent = Color(0xFFF3B48F);
const List<BoxShadow> _kPopupShadow = [
  BoxShadow(
    offset: Offset(0, 12),
    blurRadius: 32,
    color: Color.fromRGBO(0, 0, 0, 0.45),
  ),
];

/// Pure view model for a subtitle or audio track row in player popups.
@immutable
class PhoneTrackRowData {
  const PhoneTrackRowData({
    required this.id,
    required this.title,
    this.meta,
    required this.selected,
    this.badge,
    this.isAi = false,
    this.saveFailed = false,
  });

  final String id;
  final String title;
  final String? meta;
  final bool selected;
  final String? badge;
  final bool isAi;
  final bool saveFailed;
}

/// Wraps a scrollable child with a subtle bottom-edge fade mask so overflowing
/// popup lists visually indicate more content below (G6).
class _FadingScrollBox extends StatelessWidget {
  const _FadingScrollBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.84, 1.0],
        colors: [
          Color(0xFFFFFFFF),
          Color(0xFFFFFFFF),
          Color(0x00FFFFFF),
        ],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }
}

/// Shared floating frosted-glass container for popups, bottom drawers, and
/// right side panel with entrance animation (`ppin`: 220ms `EvCurves.osd`
/// translateY 10px→0 + scale 0.96→1 + fade; or slide-from-right for the 20rem
/// learning side panel). Respects [EvTheme.blurEnabledOf]: renders real
/// [BackdropFilter] when enabled and high-opacity solid surface when disabled.
class _PopupCard extends StatelessWidget {
  const _PopupCard({
    super.key,
    required this.child,
    this.borderRadius = 16,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 12),
    this.slideFromRight = false,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final bool slideFromRight;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final card = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: _kPopupShadow,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: _kSurfaceSolidBg,
              borderRadius: radius,
              border: Border.all(
                color: _kSurfaceBorder,
                width: 1,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
    if (PhoneMotion.isDisabled(context)) return card;
    final duration = slideFromRight
        ? EvDurations.drawerOpen
        : const Duration(milliseconds: 220);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: duration,
      curve: EvCurves.osd,
      child: card,
      builder: (_, t, child) {
        if (slideFromRight) {
          return Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(32.0 * (1.0 - t), 0),
              child: child,
            ),
          );
        }
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 10.0 * (1.0 - t)),
            child: Transform.scale(
              scale: 0.96 + 0.04 * t,
              alignment: Alignment.bottomCenter,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Separate subtitle popup (no tabs, G6). Local AI generation entry removed;
/// already-ready AI subtitle tracks in [subtitleRows] remain selectable.
class PhonePlayerSubtitlePopup extends StatefulWidget {
  const PhonePlayerSubtitlePopup({
    super.key,
    required this.subtitlesOff,
    required this.subtitleRows,
    this.showOverlayToggle = false,
    this.overlayEnabled = false,
    this.overlayLabel = '第二字幕',
    this.showSearchEntry = true,
    this.offline = false,
    this.defaultSearchQuery = '',
    this.searchPending = false,
    this.searchError,
    this.searchGroups = const [],
    this.useCandidatePending = false,
    this.useCandidateError,
    this.noticeMessage,
    this.onSelectSubtitle,
    this.onToggleOverlay,
    this.onRetrySave,
    this.onSearch,
    this.onUseCandidate,
  });

  final bool subtitlesOff;
  final List<PhoneTrackRowData> subtitleRows;
  final bool showOverlayToggle;
  final bool overlayEnabled;
  final String overlayLabel;
  final bool showSearchEntry;
  final bool offline;
  final String defaultSearchQuery;
  final bool searchPending;
  final String? searchError;
  final List<SubtitleSearchGroup> searchGroups;
  final bool useCandidatePending;
  final String? useCandidateError;
  final String? noticeMessage;
  final ValueChanged<String?>? onSelectSubtitle;
  final ValueChanged<bool>? onToggleOverlay;
  final ValueChanged<String>? onRetrySave;
  final ValueChanged<String>? onSearch;
  final ValueChanged<SubtitleCandidate>? onUseCandidate;

  @override
  State<PhonePlayerSubtitlePopup> createState() =>
      _PhonePlayerSubtitlePopupState();
}

class _PhonePlayerSubtitlePopupState extends State<PhonePlayerSubtitlePopup> {
  bool _inSearch = false;
  late final TextEditingController _searchCtrl;
  final FocusNode _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController(text: widget.defaultSearchQuery);
  }

  @override
  void didUpdateWidget(PhonePlayerSubtitlePopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.defaultSearchQuery != widget.defaultSearchQuery &&
        _searchCtrl.text.isEmpty) {
      _searchCtrl.text = widget.defaultSearchQuery;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() => _inSearch = true);
    if (widget.searchGroups.isEmpty && !widget.searchPending) {
      widget.onSearch?.call(_searchCtrl.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final bottomOffset = math.max(10.0, pad.bottom + 4.0) + 64.0;
    final maxH = math.max(180.0, size.height - bottomOffset - 18.0);
    final rightPad = math.max(20.0, pad.right + 8.0);

    return Positioned(
      right: rightPad,
      bottom: bottomOffset,
      width: math.min(352.0, size.width - 40.0),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: _PopupCard(
          key: const Key('phone_player_subtitle_popup'),
          child: _inSearch ? _buildSearchPage(context) : _buildMainPage(context),
        ),
      ),
    );
  }

  Widget _buildMainPage(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header: 字幕 + optional 第二字幕 toggle
        Row(
          children: [
            Text(
              '字幕',
              style: theme.bodyStyle(
                14,
                fontWeight: FontWeight.w500,
                color: const Color.fromRGBO(235, 235, 245, 0.65),
              ),
            ),
            const Spacer(),
            if (widget.showOverlayToggle)
              GestureDetector(
                key: const Key('phone_tracks_overlay_toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onToggleOverlay?.call(!widget.overlayEnabled),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.overlayLabel,
                      style: theme.bodyStyle(
                        14,
                        color: const Color.fromRGBO(235, 235, 245, 0.80),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _MiniSwitch(on: widget.overlayEnabled),
                  ],
                ),
              ),
          ],
        ),
        if (widget.noticeMessage != null && widget.noticeMessage!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              widget.noticeMessage!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(14, color: const Color(0xFFFF9F0A)),
            ),
          ),
        const SizedBox(height: 6),
        Flexible(
          child: _FadingScrollBox(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 18),
              children: [
                _TrackRowWidget(
                  key: const Key('phone_sub_row_off'),
                  selected: widget.subtitlesOff,
                  title: '关闭',
                  onTap: () => widget.onSelectSubtitle?.call(null),
                ),
                for (final row in widget.subtitleRows)
                  _TrackRowWidget(
                    key: Key('phone_sub_row_${row.id}'),
                    selected: row.selected,
                    title: row.title,
                    meta: row.meta,
                    trailing: _buildTrailing(theme, row),
                    onTap: () => widget.onSelectSubtitle?.call(row.id),
                  ),
              ],
            ),
          ),
        ),
        if (!widget.offline && widget.showSearchEntry) ...[
          Container(
            height: 1,
            color: const Color.fromRGBO(255, 255, 255, 0.10),
          ),
          GestureDetector(
            key: const Key('phone_tracks_search_entry'),
            behavior: HitTestBehavior.opaque,
            onTap: _openSearch,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
              child: Row(
                children: [
                  const EvIcon(
                    EvIcons.search,
                    size: 18,
                    color: Color.fromRGBO(235, 235, 245, 0.72),
                    forcePaper: false,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '搜索字幕',
                      style: theme.bodyStyle(
                        15,
                        color: const Color(0xFFF5F5F7),
                      ),
                    ),
                  ),
                  const EvIcon(
                    EvIcons.right,
                    size: 18,
                    color: Color.fromRGBO(235, 235, 245, 0.45),
                    forcePaper: false,
                  ),
                ],
              ),
            ),
          ),
        ] else if (widget.offline) ...[
          Container(
            height: 1,
            color: const Color.fromRGBO(255, 255, 255, 0.10),
          ),
          Padding(
            key: const Key('phone_tracks_offline_notice'),
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
            child: Row(
              children: [
                const EvIcon(
                  EvIcons.airplane,
                  size: 18,
                  color: Color(0xFFFF9F0A),
                  forcePaper: false,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '离线不可用：搜索字幕',
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.60),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget? _buildTrailing(EvTheme theme, PhoneTrackRowData row) {
    if (row.saveFailed) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onRetrySave?.call(row.id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color.fromRGBO(255, 69, 58, 0.22),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '重试保存',
            style: theme.bodyStyle(
              14,
              fontWeight: FontWeight.w600,
              color: const Color(0xFFFF453A),
            ),
          ),
        ),
      );
    }
    if (row.isAi) {
      return const EvIcon(
        EvIcons.aisub,
        size: 20,
        color: Color(0xFF64D2FF),
        forcePaper: false,
      );
    }
    if (row.badge != null && row.badge!.isNotEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.18)),
        ),
        child: Text(
          row.badge!,
          style: theme.bodyStyle(
            14,
            color: const Color.fromRGBO(235, 235, 245, 0.72),
          ),
        ),
      );
    }
    return null;
  }

  Widget _buildSearchPage(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            GestureDetector(
              key: const Key('phone_sub_search_back'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _inSearch = false),
              child: const SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: EvIcon(
                    EvIcons.left,
                    size: 20,
                    color: Color(0xFFF5F5F7),
                    forcePaper: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '搜索字幕',
              style: theme.bodyStyle(
                15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFF5F5F7),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color.fromRGBO(255, 255, 255, 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.centerLeft,
                child: EditableText(
                  key: const Key('phone_sub_search_input'),
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  style: theme.bodyStyle(15, color: const Color(0xFFF5F5F7)),
                  cursorColor: _kWarmAccent,
                  backgroundCursorColor: _kWarmAccent,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (q) => widget.onSearch?.call(q),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              key: const Key('phone_sub_search_submit'),
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onSearch?.call(_searchCtrl.text),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F7),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  '搜',
                  style: theme.bodyStyle(
                    15,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF0B0B0D),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (widget.useCandidatePending)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '正在下载字幕…',
              style: theme.bodyStyle(14, color: _kWarmAccent),
            ),
          ),
        if (widget.useCandidateError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              widget.useCandidateError!,
              style: theme.bodyStyle(14, color: const Color(0xFFFF453A)),
            ),
          ),
        const SizedBox(height: 8),
        Flexible(
          child: widget.searchPending
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      '正在搜索字幕…',
                      style: theme.bodyStyle(
                        14,
                        color: const Color.fromRGBO(235, 235, 245, 0.70),
                      ),
                    ),
                  ),
                )
              : widget.searchError != null
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          widget.searchError!,
                          textAlign: TextAlign.center,
                          style: theme.bodyStyle(
                            14,
                            color: const Color(0xFFFF453A),
                          ),
                        ),
                      ),
                    )
                  : _buildSearchResults(context),
        ),
      ],
    );
  }

  Widget _buildSearchResults(BuildContext context) {
    final theme = EvTheme.of(context);
    final nonEmpty =
        widget.searchGroups.where((g) => g.candidates.isNotEmpty).toList();
    if (nonEmpty.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            widget.searchGroups.isEmpty ? '输入片名搜索在线字幕' : '没有找到匹配的字幕',
            style: theme.bodyStyle(
              14,
              color: const Color.fromRGBO(235, 235, 245, 0.60),
            ),
          ),
        ),
      );
    }
    return _FadingScrollBox(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          for (final group in nonEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
              child: Text(
                _sourceLabel(group.source),
                style: theme.bodyStyle(
                  14,
                  fontWeight: FontWeight.w600,
                  color: const Color.fromRGBO(235, 235, 245, 0.56),
                ),
              ),
            ),
            for (final cand in group.candidates)
              GestureDetector(
                key: Key('phone_sub_cand_${cand.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.useCandidatePending
                    ? null
                    : () => widget.onUseCandidate?.call(cand),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cand.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(
                          15,
                          color: const Color(0xFFF5F5F7),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (cand.language != null &&
                              cand.language!.isNotEmpty)
                            cand.language!,
                          if (cand.format != null && cand.format!.isNotEmpty)
                            cand.format!.toUpperCase(),
                          if (cand.releaseGroup != null &&
                              cand.releaseGroup!.isNotEmpty)
                            cand.releaseGroup!,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(
                          14,
                          color: const Color.fromRGBO(235, 235, 245, 0.56),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  static String _sourceLabel(SubtitleSource source) => switch (source) {
        SubtitleSource.xunlei => '迅雷字幕',
        SubtitleSource.assrt => '射手字幕',
        SubtitleSource.openSubtitles => 'OpenSubtitles',
        SubtitleSource.anime => '动漫字幕',
      };
}

/// Separate audio tracks popup (no tabs, G6).
class PhonePlayerAudioPopup extends StatelessWidget {
  const PhonePlayerAudioPopup({
    super.key,
    required this.audioRows,
    this.onSelectAudio,
  });

  final List<PhoneTrackRowData> audioRows;
  final ValueChanged<String>? onSelectAudio;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final bottomOffset = math.max(10.0, pad.bottom + 4.0) + 64.0;
    final maxH = math.max(160.0, size.height - bottomOffset - 18.0);
    final rightPad = math.max(20.0, pad.right + 8.0);

    return Positioned(
      right: rightPad,
      bottom: bottomOffset,
      width: math.min(336.0, size.width - 40.0),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: _PopupCard(
          key: const Key('phone_player_audio_popup'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '音轨',
                style: theme.bodyStyle(
                  14,
                  fontWeight: FontWeight.w500,
                  color: const Color.fromRGBO(235, 235, 245, 0.65),
                ),
              ),
              const SizedBox(height: 6),
              if (audioRows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text(
                      '暂无音轨',
                      style: theme.bodyStyle(
                        14,
                        color: const Color.fromRGBO(235, 235, 245, 0.60),
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: _FadingScrollBox(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 18),
                      children: [
                        for (final row in audioRows)
                          _TrackRowWidget(
                            key: Key('phone_audio_row_${row.id}'),
                            selected: row.selected,
                            title: row.title,
                            meta: row.meta,
                            trailing: row.badge != null && row.badge!.isNotEmpty
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color.fromRGBO(
                                          255,
                                          255,
                                          255,
                                          0.18,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      row.badge!,
                                      style: theme.bodyStyle(
                                        14,
                                        color: const Color.fromRGBO(
                                          235,
                                          235,
                                          245,
                                          0.72,
                                        ),
                                      ),
                                    ),
                                  )
                                : null,
                            onTap: () => onSelectAudio?.call(row.id),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Speed popup matching `playA:p-speed` (horizontal speed pills + optional from-beginning / versions).
class PhonePlayerSpeedPopup extends StatelessWidget {
  const PhonePlayerSpeedPopup({
    super.key,
    required this.playbackSpeed,
    this.versions = const [],
    this.selectedVersionId,
    this.onSelectSpeed,
    this.onFromBeginning,
    this.onSelectVersion,
  });

  static const List<double> speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  final double playbackSpeed;
  final List<MediaVersion> versions;
  final String? selectedVersionId;
  final ValueChanged<double>? onSelectSpeed;
  final VoidCallback? onFromBeginning;
  final ValueChanged<MediaVersion>? onSelectVersion;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final bottomOffset = math.max(10.0, pad.bottom + 4.0) + 64.0;
    final rightPad = math.max(20.0, pad.right + 8.0);

    return Positioned(
      right: rightPad,
      bottom: bottomOffset,
      width: math.min(368.0, size.width - 40.0),
      child: _PopupCard(
        key: const Key('phone_player_speed_popup'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '倍速',
              style: theme.bodyStyle(
                14,
                fontWeight: FontWeight.w500,
                color: const Color.fromRGBO(235, 235, 245, 0.65),
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final s in speeds) ...[
                    _SpeedPill(
                      key: Key('phone_speed_$s'),
                      label: s == 2.0 ? '2×' : formatSpeedLabel(s),
                      selected: (playbackSpeed - s).abs() < 0.01,
                      onTap: () => onSelectSpeed?.call(s),
                    ),
                    const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
            if (onFromBeginning != null || versions.length > 1) ...[
              const SizedBox(height: 10),
              Container(
                height: 1,
                color: const Color.fromRGBO(255, 255, 255, 0.10),
              ),
            ],
            if (onFromBeginning != null)
              GestureDetector(
                key: const Key('phone_speed_from_beginning'),
                behavior: HitTestBehavior.opaque,
                onTap: onFromBeginning,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
                  child: Row(
                    children: [
                      const EvIcon(
                        EvIcons.refresh,
                        size: 18,
                        color: Color.fromRGBO(235, 235, 245, 0.80),
                        forcePaper: false,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '从头播放',
                        style: theme.bodyStyle(
                          15,
                          color: const Color(0xFFF5F5F7),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (versions.length > 1) ...[
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text(
                  '版本',
                  style: theme.bodyStyle(
                    14,
                    color: const Color.fromRGBO(235, 235, 245, 0.56),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(120.0, size.height * 0.35),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final v in versions)
                        _TrackRowWidget(
                          key: Key('phone_version_${v.id}'),
                          selected: v.id == selectedVersionId,
                          title: v.name,
                          meta: playerVersionSubtitle(v),
                          trailing: _VersionOriginBadge(
                            label: playerVersionOriginLabel(v),
                          ),
                          onTap: () => onSelectVersion?.call(v),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VersionOriginBadge extends StatelessWidget {
  const _VersionOriginBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color.fromRGBO(255, 255, 255, 0.08),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.16)),
      ),
      child: Text(
        label,
        style: theme.bodyStyle(
          12,
          fontWeight: FontWeight.w500,
          color: const Color.fromRGBO(235, 235, 245, 0.80),
        ),
      ),
    );
  }
}

class _SpeedPill extends StatelessWidget {
  const _SpeedPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF5F5F7) : const Color(0x00000000),
          borderRadius: BorderRadius.circular(22),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: theme
              .bodyStyle(
                15,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? const Color(0xFF0B0B0D)
                    : const Color(0xFFF5F5F7),
              )
              .copyWith(fontFeatures: PhoneMetrics.tabularNums),
        ),
      ),
    );
  }
}

/// Learning quick menu popup shown when tapping learning button while learning mode is on.
class PhonePlayerLearningMenuPopup extends StatelessWidget {
  const PhonePlayerLearningMenuPopup({
    super.key,
    required this.vocabCount,
    this.onOpenPanel,
    this.onExitLearning,
  });

  final int vocabCount;
  final VoidCallback? onOpenPanel;
  final VoidCallback? onExitLearning;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final bottomOffset = math.max(10.0, pad.bottom + 4.0) + 64.0;

    return Positioned(
      left: math.max(140.0, pad.left + 120.0),
      bottom: bottomOffset,
      width: 260,
      child: _PopupCard(
        key: const Key('phone_player_learning_menu_popup'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '外语学习',
              style: theme.bodyStyle(
                14,
                fontWeight: FontWeight.w500,
                color: const Color.fromRGBO(235, 235, 245, 0.65),
              ),
            ),
            const SizedBox(height: 8),
            GestureDetector(
              key: const Key('phone_learn_menu_panel'),
              behavior: HitTestBehavior.opaque,
              onTap: onOpenPanel,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    const EvIcon(
                      EvIcons.book,
                      size: 18,
                      color: Color(0xFFF5F5F7),
                      forcePaper: false,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '学习面板',
                        style: theme.bodyStyle(
                          15,
                          color: const Color(0xFFF5F5F7),
                        ),
                      ),
                    ),
                    if (vocabCount > 0) ...[
                      Text(
                        '$vocabCount',
                        style: theme
                            .bodyStyle(
                              14,
                              color: const Color.fromRGBO(235, 235, 245, 0.60),
                            )
                            .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                      ),
                      const SizedBox(width: 6),
                    ],
                    const EvIcon(
                      EvIcons.right,
                      size: 18,
                      color: Color.fromRGBO(235, 235, 245, 0.45),
                      forcePaper: false,
                    ),
                  ],
                ),
              ),
            ),
            Container(
              height: 1,
              color: const Color.fromRGBO(255, 255, 255, 0.10),
            ),
            GestureDetector(
              key: const Key('phone_learn_menu_exit'),
              behavior: HitTestBehavior.opaque,
              onTap: onExitLearning,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    const EvIcon(
                      EvIcons.x,
                      size: 18,
                      color: Color(0xFFF5F5F7),
                      forcePaper: false,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '退出外语学习',
                      style: theme.bodyStyle(
                        15,
                        color: const Color(0xFFF5F5F7),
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

/// Floating horizontal Episodes drawer above progress bar (`playA:p-eps`).
class PhonePlayerEpisodesDrawer extends StatelessWidget {
  const PhonePlayerEpisodesDrawer({
    super.key,
    required this.currentItemId,
    required this.seasons,
    required this.seasonIndex,
    required this.episodes,
    required this.loading,
    this.error,
    this.onSelectSeason,
    this.onPlayEpisode,
  });

  final String currentItemId;
  final List<SeasonSummary> seasons;
  final int seasonIndex;
  final List<EpisodeCard> episodes;
  final bool loading;
  final String? error;
  final ValueChanged<int>? onSelectSeason;
  final ValueChanged<EpisodeCard>? onPlayEpisode;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final horizPad = math.max(36.0, math.max(pad.left, pad.right) + 8.0);
    final bottomOffset = math.max(6.0, pad.bottom + 4.0) + 74.0;

    return Positioned(
      left: horizPad,
      right: horizPad,
      bottom: bottomOffset,
      child: _PopupCard(
        key: const Key('phone_player_episodes_drawer'),
        borderRadius: 20,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (seasons.isNotEmpty) ...[
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: seasons.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final s = seasons[i];
                    final active = i == seasonIndex;
                    return GestureDetector(
                      key: Key('phone_ep_season_$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onSelectSeason?.call(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFFF5F5F7)
                              : const Color.fromRGBO(255, 255, 255, 0.10),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          s.name,
                          style: theme.bodyStyle(
                            14,
                            fontWeight:
                                active ? FontWeight.w600 : FontWeight.w400,
                            color: active
                                ? const Color(0xFF0B0B0D)
                                : const Color(0xFFF5F5F7),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
            SizedBox(
              height: 146,
              child: loading
                  ? Center(
                      child: Text(
                        '加载剧集中…',
                        style: theme.bodyStyle(
                          14,
                          color: const Color.fromRGBO(235, 235, 245, 0.70),
                        ),
                      ),
                    )
                  : error != null && episodes.isEmpty
                      ? Center(
                          child: Text(
                            error!,
                            style: theme.bodyStyle(
                              14,
                              color: const Color(0xFFFF453A),
                            ),
                          ),
                        )
                      : episodes.isEmpty
                          ? Center(
                              child: Text(
                                '暂无剧集',
                                style: theme.bodyStyle(
                                  14,
                                  color: const Color.fromRGBO(
                                    235,
                                    235,
                                    245,
                                    0.60,
                                  ),
                                ),
                              ),
                            )
                          : ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: episodes.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (_, i) {
                                final ep = episodes[i];
                                final active = ep.card.id == currentItemId;
                                final thumb =
                                    resolveBackdropProvider(ep.card.art);
                                final prefix = ep.episodeNumber != null
                                    ? '${ep.episodeNumber} · '
                                    : '';
                                final mins = ep.card.duration != null
                                    ? '${ep.card.duration!.inMinutes} 分钟'
                                    : null;
                                return GestureDetector(
                                  key: Key('phone_ep_card_${ep.card.id}'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => onPlayEpisode?.call(ep),
                                  child: SizedBox(
                                    width: 172,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          width: 172,
                                          height: 96,
                                          clipBehavior: Clip.antiAlias,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF1C1C21),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: active
                                                ? Border.all(
                                                    color:
                                                        const Color(0xFFFFFFFF),
                                                    width: 2,
                                                  )
                                                : null,
                                          ),
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              if (thumb != null)
                                                Image(
                                                  image: thumb,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, _, _) =>
                                                      const ColoredBox(
                                                    color: Color(0xFF1C1C21),
                                                  ),
                                                ),
                                              if (ep.card.played == true)
                                                Positioned(
                                                  top: 6,
                                                  right: 6,
                                                  child: Container(
                                                    width: 22,
                                                    height: 22,
                                                    decoration:
                                                        const BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: Color.fromRGBO(
                                                        0,
                                                        0,
                                                        0,
                                                        0.65,
                                                      ),
                                                    ),
                                                    child: const Center(
                                                      child: EvIcon(
                                                        EvIcons.check,
                                                        size: 13,
                                                        color:
                                                            Color(0xFFFFFFFF),
                                                        forcePaper: false,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '$prefix${ep.card.title}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.bodyStyle(
                                            14,
                                            fontWeight: active
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                            color: const Color(0xFFF5F5F7),
                                          ),
                                        ),
                                        if (mins != null)
                                          Text(
                                            mins,
                                            maxLines: 1,
                                            style: theme
                                                .bodyStyle(
                                                  14,
                                                  color: const Color.fromRGBO(
                                                    235,
                                                    235,
                                                    245,
                                                    0.56,
                                                  ),
                                                )
                                                .copyWith(
                                                  fontFeatures:
                                                      PhoneMetrics.tabularNums,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Computes the horizontal scroll offset that places [activeIndex] centered
/// within a viewport of [viewportWidth], clamped to `[0, maxScrollExtent]`.
double computeCenteredChapterOffset({
  required int activeIndex,
  required int itemCount,
  required double viewportWidth,
  double cardWidth = 172.0,
  double gap = 12.0,
}) {
  if (itemCount <= 0 ||
      activeIndex < 0 ||
      activeIndex >= itemCount ||
      viewportWidth <= 0) {
    return 0.0;
  }
  final totalWidth = itemCount * cardWidth + (itemCount - 1) * gap;
  final maxExtent = math.max(0.0, totalWidth - viewportWidth);
  final itemCenter = activeIndex * (cardWidth + gap) + cardWidth / 2.0;
  return (itemCenter - viewportWidth / 2.0).clamp(0.0, maxExtent);
}

/// Floating horizontal Chapters drawer above progress bar (`playA:p-chap`).
/// Centers [activeChapterIndex] in the visible area on open without animation.
class PhonePlayerChaptersDrawer extends StatefulWidget {
  const PhonePlayerChaptersDrawer({
    super.key,
    required this.chapters,
    required this.activeChapterIndex,
    this.fallbackBackdrop,
    this.onSeekChapter,
  });

  final List<ChapterMark> chapters;
  final int activeChapterIndex;
  final ImageProvider<Object>? fallbackBackdrop;
  final ValueChanged<ChapterMark>? onSeekChapter;

  @override
  State<PhonePlayerChaptersDrawer> createState() =>
      _PhonePlayerChaptersDrawerState();
}

class _PhonePlayerChaptersDrawerState extends State<PhonePlayerChaptersDrawer> {
  static const double _cardWidth = 172.0;
  static const double _gap = 12.0;

  ScrollController? _scrollController;
  double _lastViewportWidth = 0.0;

  ScrollController _ensureController(double viewportWidth) {
    final existing = _scrollController;
    if (existing != null) {
      if ((viewportWidth - _lastViewportWidth).abs() > 1.0 &&
          viewportWidth > 0) {
        _lastViewportWidth = viewportWidth;
      }
      return existing;
    }
    _lastViewportWidth = viewportWidth;
    final initialOffset = computeCenteredChapterOffset(
      activeIndex: widget.activeChapterIndex,
      itemCount: widget.chapters.length,
      viewportWidth: viewportWidth,
      cardWidth: _cardWidth,
      gap: _gap,
    );
    final controller = ScrollController(initialScrollOffset: initialOffset);
    _scrollController = controller;
    return controller;
  }

  @override
  void dispose() {
    _scrollController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final horizPad = math.max(36.0, math.max(pad.left, pad.right) + 8.0);
    final bottomOffset = math.max(6.0, pad.bottom + 4.0) + 74.0;
    final chapters = widget.chapters;

    return Positioned(
      left: horizPad,
      right: horizPad,
      bottom: bottomOffset,
      child: _PopupCard(
        key: const Key('phone_player_chapters_drawer'),
        borderRadius: 20,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: SizedBox(
          height: 128,
          child: chapters.isEmpty
              ? Center(
                  child: Text(
                    '暂无章节',
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.60),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final controller = _ensureController(constraints.maxWidth);
                    return ListView.separated(
                      key: const Key('phone_player_chapters_list'),
                      controller: controller,
                      scrollDirection: Axis.horizontal,
                      itemCount: chapters.length,
                      separatorBuilder: (_, _) => const SizedBox(width: _gap),
                      itemBuilder: (_, i) {
                        final ch = chapters[i];
                        final active = i == widget.activeChapterIndex;
                        final label = formatChapterDrawerLabel(ch.name, i);
                        final thumb =
                            ch.thumbnail?.image ?? widget.fallbackBackdrop;
                        return GestureDetector(
                          key: Key('phone_chapter_card_$i'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => widget.onSeekChapter?.call(ch),
                          child: SizedBox(
                            width: _cardWidth,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: _cardWidth,
                                  height: 96,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1C1C21),
                                    borderRadius: BorderRadius.circular(10),
                                    border: active
                                        ? Border.all(
                                            color: const Color(0xFFFFFFFF),
                                            width: 2,
                                          )
                                        : null,
                                  ),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (thumb != null)
                                        Image(
                                          image: thumb,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              const ColoredBox(
                                            color: Color(0xFF1C1C21),
                                          ),
                                        ),
                                      Positioned(
                                        left: 6,
                                        bottom: 6,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color.fromRGBO(
                                              0,
                                              0,
                                              0,
                                              0.68,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            formatPlayerTime(ch.start),
                                            style: theme
                                                .bodyStyle(
                                                  14,
                                                  fontWeight: FontWeight.w500,
                                                  color:
                                                      const Color(0xFFF5F5F7),
                                                )
                                                .copyWith(
                                                  fontFeatures: PhoneMetrics
                                                      .tabularNums,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.bodyStyle(
                                    14,
                                    fontWeight: active
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: const Color(0xFFF5F5F7),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// Floating horizontal People drawer above progress bar (`playA:p-cast`).
class PhonePlayerPeopleDrawer extends StatelessWidget {
  const PhonePlayerPeopleDrawer({
    super.key,
    required this.people,
    required this.loading,
    this.error,
    this.selectedPerson,
    this.personDetail,
    this.loadingPerson = false,
    this.personError,
    this.currentItemId = '',
    this.onLoadPerson,
    this.onClosePerson,
    this.onPlayPersonWork,
  });

  final List<PersonCredit> people;
  final bool loading;
  final String? error;
  final PersonCredit? selectedPerson;
  final PersonDetail? personDetail;
  final bool loadingPerson;
  final String? personError;
  final String currentItemId;
  final ValueChanged<PersonCredit>? onLoadPerson;
  final VoidCallback? onClosePerson;
  final ValueChanged<MediaCard>? onPlayPersonWork;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final horizPad = math.max(36.0, math.max(pad.left, pad.right) + 8.0);
    final bottomOffset = math.max(6.0, pad.bottom + 4.0) + 74.0;

    return Positioned(
      left: horizPad,
      right: horizPad,
      bottom: bottomOffset,
      child: _PopupCard(
        key: const Key('phone_player_people_drawer'),
        borderRadius: 20,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: selectedPerson != null
            ? _buildPersonWorks(context, theme)
            : _buildPeopleRow(theme),
      ),
    );
  }

  Widget _buildPeopleRow(EvTheme theme) {
    return SizedBox(
      height: 132,
      child: loading
          ? Center(
              child: Text(
                '加载演职员中…',
                style: theme.bodyStyle(
                  14,
                  color: const Color.fromRGBO(235, 235, 245, 0.70),
                ),
              ),
            )
          : error != null
              ? Center(
                  child: Text(
                    error!,
                    style: theme.bodyStyle(14, color: const Color(0xFFFF453A)),
                  ),
                )
              : people.isEmpty
                  ? Center(
                      child: Text(
                        '暂无演职员信息',
                        style: theme.bodyStyle(
                          14,
                          color: const Color.fromRGBO(235, 235, 245, 0.60),
                        ),
                      ),
                    )
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: people.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 18),
                      itemBuilder: (_, i) {
                        final p = people[i];
                        final photo = p.avatar?.image;
                        final initial = p.name.trim().isNotEmpty
                            ? p.name.trim().substring(0, 1).toUpperCase()
                            : '?';
                        return GestureDetector(
                          key: Key('phone_person_card_${p.id}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onLoadPerson?.call(p),
                          child: SizedBox(
                            width: 104,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 74,
                                  height: 74,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xFF3A3A40),
                                  ),
                                  child: photo != null
                                      ? Image(
                                          image: photo,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Center(
                                            child: Text(
                                              initial,
                                              style: theme.bodyStyle(
                                                24,
                                                fontWeight: FontWeight.w500,
                                                color: const Color.fromRGBO(
                                                  235,
                                                  235,
                                                  245,
                                                  0.72,
                                                ),
                                              ),
                                            ),
                                          ),
                                        )
                                      : Center(
                                          child: Text(
                                            initial,
                                            style: theme.bodyStyle(
                                              24,
                                              fontWeight: FontWeight.w500,
                                              color: const Color.fromRGBO(
                                                235,
                                                235,
                                                245,
                                                0.72,
                                              ),
                                            ),
                                          ),
                                        ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: theme.bodyStyle(
                                    14,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFFF5F5F7),
                                  ),
                                ),
                                if ((p.character ?? p.role).isNotEmpty)
                                  Text(
                                    p.character ?? evLocalizePersonRole(p.role),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: theme.bodyStyle(
                                      14,
                                      color: const Color.fromRGBO(
                                        235,
                                        235,
                                        245,
                                        0.56,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
    );
  }

  Widget _buildPersonWorks(BuildContext context, EvTheme theme) {
    final person = selectedPerson!;
    final works = personDetail?.works ?? const <PersonWork>[];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            GestureDetector(
              key: const Key('phone_person_works_back'),
              behavior: HitTestBehavior.opaque,
              onTap: onClosePerson,
              child: const SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: EvIcon(
                    EvIcons.left,
                    size: 20,
                    color: Color(0xFFF5F5F7),
                    forcePaper: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                person.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(
                  15,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFF5F5F7),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 112,
          child: loadingPerson
              ? Center(
                  child: Text(
                    '加载作品中…',
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.70),
                    ),
                  ),
                )
              : personError != null
                  ? Center(
                      child: Text(
                        personError!,
                        style: theme.bodyStyle(
                          14,
                          color: const Color(0xFFFF453A),
                        ),
                      ),
                    )
                  : works.isEmpty
                      ? Center(
                          child: Text(
                            '片库暂无其他作品',
                            style: theme.bodyStyle(
                              14,
                              color: const Color.fromRGBO(235, 235, 245, 0.60),
                            ),
                          ),
                        )
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: works.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: 12),
                          itemBuilder: (_, i) {
                            final w = works[i].card;
                            final thumb = resolveBackdropProvider(w.art);
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onPlayPersonWork?.call(w),
                              child: SizedBox(
                                width: 150,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 150,
                                      height: 82,
                                      clipBehavior: Clip.antiAlias,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1C1C21),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: thumb != null
                                          ? Image(
                                              image: thumb,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  const ColoredBox(
                                                color: Color(0xFF1C1C21),
                                              ),
                                            )
                                          : null,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      w.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.bodyStyle(
                                        14,
                                        color: const Color(0xFFF5F5F7),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}

/// 20rem (320px) right-side Learning panel (`playlearn` in unified design).
/// When open, the control bar hides and subtitles shift left.
class PhonePlayerLearningPanel extends StatefulWidget {
  const PhonePlayerLearningPanel({
    super.key,
    required this.enabled,
    required this.maskMode,
    required this.singleRepeat,
    required this.autoPause,
    required this.cues,
    required this.activeCueIndex,
    required this.vocab,
    this.onClose,
    this.onToggleEnabled,
    this.onSelectMaskMode,
    this.onToggleSingleRepeat,
    this.onToggleAutoPause,
    this.onJumpCue,
  });

  final bool enabled;
  final LearningMaskMode maskMode;
  final bool singleRepeat;
  final bool autoPause;
  final List<BilingualCue> cues;
  final int activeCueIndex;
  final List<VocabEntry> vocab;
  final VoidCallback? onClose;
  final VoidCallback? onToggleEnabled;
  final ValueChanged<LearningMaskMode>? onSelectMaskMode;
  final VoidCallback? onToggleSingleRepeat;
  final VoidCallback? onToggleAutoPause;
  final ValueChanged<BilingualCue>? onJumpCue;

  @override
  State<PhonePlayerLearningPanel> createState() =>
      _PhonePlayerLearningPanelState();
}

class _PhonePlayerLearningPanelState extends State<PhonePlayerLearningPanel> {
  bool _showVocab = false;
  final TextEditingController _queryCtrl = TextEditingController();
  final FocusNode _queryFocus = FocusNode();
  String _query = '';

  @override
  void dispose() {
    _queryCtrl.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final rightPad = math.max(8.0, pad.right);

    return Positioned(
      top: 8,
      right: rightPad,
      bottom: 8,
      width: 320, // 20rem
      child: _PopupCard(
        key: const Key('phone_player_learning_panel'),
        borderRadius: 20,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        slideFromRight: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Text(
                  '外语学习',
                  style: theme.bodyStyle(
                    18,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFF5F5F7),
                  ),
                ),
                const Spacer(),
                Semantics(
                  button: true,
                  label: '关闭学习面板',
                  child: GestureDetector(
                    key: const Key('phone_learning_panel_close'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onClose,
                    child: const SizedBox(
                      width: 36,
                      height: 36,
                      child: Center(
                        child: EvIcon(
                          EvIcons.x,
                          size: 18,
                          color: Color(0xFFF5F5F7),
                          forcePaper: false,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Enable learning mode card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color.fromRGBO(255, 255, 255, 0.06),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _kSurfaceBorder),
              ),
              child: Row(
                children: [
                  const EvIcon(
                    EvIcons.book,
                    size: 18,
                    color: Color.fromRGBO(235, 235, 245, 0.80),
                    forcePaper: false,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '开启学习模式，在画面点词与盲听',
                      maxLines: 2,
                      style: theme.bodyStyle(
                        14,
                        color: const Color(0xFFF5F5F7),
                        height: 1.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    key: const Key('phone_learning_toggle_mode'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onToggleEnabled,
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: widget.enabled
                            ? const Color.fromRGBO(255, 255, 255, 0.16)
                            : const Color(0xFFF5F5F7),
                        borderRadius: BorderRadius.circular(17),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        widget.enabled ? '已开启' : '开启',
                        style: theme.bodyStyle(
                          14,
                          fontWeight: FontWeight.w600,
                          color: widget.enabled
                              ? const Color(0xFFF5F5F7)
                              : const Color(0xFF0B0B0D),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // Mask mode segmented bar
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color.fromRGBO(255, 255, 255, 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  _ModeTab(
                    label: '双语显示',
                    active: widget.maskMode == LearningMaskMode.bilingual,
                    onTap: () => widget.onSelectMaskMode
                        ?.call(LearningMaskMode.bilingual),
                  ),
                  _ModeTab(
                    label: '仅外语',
                    active: widget.maskMode == LearningMaskMode.foreignOnly,
                    onTap: () => widget.onSelectMaskMode
                        ?.call(LearningMaskMode.foreignOnly),
                  ),
                  _ModeTab(
                    label: '盲听',
                    active: widget.maskMode == LearningMaskMode.blind,
                    onTap: () =>
                        widget.onSelectMaskMode?.call(LearningMaskMode.blind),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Quick chips: 单句复读 / 句末暂停
            Row(
              children: [
                _ToggleChip(
                  icon: EvIcons.repeat,
                  label: '单句复读',
                  active: widget.singleRepeat,
                  onTap: widget.onToggleSingleRepeat,
                ),
                const SizedBox(width: 8),
                _ToggleChip(
                  icon: EvIcons.pauseCue,
                  label: '句末暂停',
                  active: widget.autoPause,
                  onTap: widget.onToggleAutoPause,
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Tabs: 全片对白 / 本片生词
            Row(
              children: [
                _UnderlineTab(
                  label: '全片对白 (${widget.cues.length})',
                  active: !_showVocab,
                  onTap: () => setState(() => _showVocab = false),
                ),
                const SizedBox(width: 14),
                _UnderlineTab(
                  label: '本片生词 (${widget.vocab.length})',
                  active: _showVocab,
                  onTap: () => setState(() => _showVocab = true),
                ),
              ],
            ),
            Container(
              height: 1,
              color: const Color.fromRGBO(255, 255, 255, 0.10),
            ),
            const SizedBox(height: 8),
            // Search input
            Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: const Color.fromRGBO(255, 255, 255, 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const EvIcon(
                    EvIcons.search,
                    size: 16,
                    color: Color.fromRGBO(235, 235, 245, 0.56),
                    forcePaper: false,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        if (_query.isEmpty)
                          Text(
                            '搜索台词或单词…',
                            style: theme.bodyStyle(
                              14,
                              color: const Color.fromRGBO(235, 235, 245, 0.45),
                            ),
                          ),
                        EditableText(
                          controller: _queryCtrl,
                          focusNode: _queryFocus,
                          style: theme.bodyStyle(
                            14,
                            color: const Color(0xFFF5F5F7),
                          ),
                          cursorColor: _kWarmAccent,
                          backgroundCursorColor: _kWarmAccent,
                          onChanged: (v) => setState(() => _query = v.trim()),
                        ),
                      ],
                    ),
                  ),
                  if (_query.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        _queryCtrl.clear();
                        setState(() => _query = '');
                      },
                      child: const EvIcon(
                        EvIcons.x,
                        size: 15,
                        color: Color.fromRGBO(235, 235, 245, 0.60),
                        forcePaper: false,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Scrollable cues / vocab list
            Expanded(
              child: _showVocab
                  ? _buildVocabList(theme)
                  : _buildCueList(theme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCueList(EvTheme theme) {
    final q = _query.toLowerCase();
    final filtered = q.isEmpty
        ? widget.cues
        : [
            for (final c in widget.cues)
              if (c.foreignText.toLowerCase().contains(q) ||
                  (c.translation?.toLowerCase().contains(q) ?? false))
                c,
          ];
    if (filtered.isEmpty) {
      return Center(
        child: Text(
          widget.cues.isEmpty ? '暂无可解析对白' : '没有匹配的台词',
          style: theme.bodyStyle(
            14,
            color: const Color.fromRGBO(235, 235, 245, 0.56),
          ),
        ),
      );
    }
    return _FadingScrollBox(
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 18),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (_, i) {
          final cue = filtered[i];
          final active = q.isEmpty && i == widget.activeCueIndex;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onJumpCue?.call(cue),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: active
                    ? const Color.fromRGBO(255, 255, 255, 0.12)
                    : const Color.fromRGBO(255, 255, 255, 0.05),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatPlayerTime(cue.start),
                    style: theme
                        .bodyStyle(
                          14,
                          color: const Color.fromRGBO(235, 235, 245, 0.56),
                        )
                        .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    cue.foreignText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(
                      14,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: const Color(0xFFF5F5F7),
                    ),
                  ),
                  if (cue.translation != null &&
                      cue.translation!.trim().isNotEmpty)
                    Text(
                      cue.translation!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(
                        14,
                        color: const Color.fromRGBO(235, 235, 245, 0.60),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildVocabList(EvTheme theme) {
    final q = _query.toLowerCase();
    final filtered = q.isEmpty
        ? widget.vocab
        : [
            for (final v in widget.vocab)
              if (v.word.toLowerCase().contains(q) ||
                  v.meaning.toLowerCase().contains(q))
                v,
          ];
    if (filtered.isEmpty) {
      return Center(
        child: Text(
          widget.vocab.isEmpty ? '本片暂无生词' : '没有匹配的生词',
          style: theme.bodyStyle(
            14,
            color: const Color.fromRGBO(235, 235, 245, 0.56),
          ),
        ),
      );
    }
    return _FadingScrollBox(
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 18),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (_, i) {
          final v = filtered[i];
          return Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color.fromRGBO(255, 255, 255, 0.05),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  v.word,
                  style: theme.bodyStyle(
                    15,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFF5F5F7),
                  ),
                ),
                if (v.meaning.isNotEmpty)
                  Text(
                    v.meaning,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.65),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 32,
          decoration: BoxDecoration(
            color: active
                ? const Color.fromRGBO(255, 255, 255, 0.20)
                : const Color(0x00000000),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: theme.bodyStyle(
              14,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active
                  ? const Color(0xFFFFFFFF)
                  : const Color.fromRGBO(235, 235, 245, 0.72),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.icon,
    required this.label,
    required this.active,
    this.onTap,
  });

  final EvIconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active
              ? const Color.fromRGBO(232, 168, 124, 0.22)
              : const Color.fromRGBO(255, 255, 255, 0.08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? _kWarmAccent : _kSurfaceBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(
              icon,
              size: 16,
              color: active ? _kWarmAccent : const Color(0xFFF5F5F7),
              forcePaper: false,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.bodyStyle(
                14,
                color: active ? _kWarmAccent : const Color(0xFFF5F5F7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnderlineTab extends StatelessWidget {
  const _UnderlineTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: active ? const Color(0xFFFFFFFF) : const Color(0x00000000),
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: theme.bodyStyle(
            14,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active
                ? const Color(0xFFF5F5F7)
                : const Color.fromRGBO(235, 235, 245, 0.58),
          ),
        ),
      ),
    );
  }
}

class _TrackRowWidget extends StatelessWidget {
  const _TrackRowWidget({
    super.key,
    required this.selected,
    required this.title,
    this.meta,
    this.trailing,
    this.onTap,
  });

  final bool selected;
  final String title;
  final String? meta;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 22,
              child: selected
                  ? const EvIcon(
                      EvIcons.check,
                      size: 20,
                      color: _kWarmAccent,
                      forcePaper: false,
                    )
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(
                      16,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: const Color(0xFFF5F5F7),
                    ),
                  ),
                  if (meta != null && meta!.isNotEmpty)
                    Text(
                      meta!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(
                        14,
                        color: const Color.fromRGBO(235, 235, 245, 0.58),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniSwitch extends StatelessWidget {
  const _MiniSwitch({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 44,
      height: 26,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: on
            ? _kWarmAccent
            : const Color.fromRGBO(255, 255, 255, 0.18),
        borderRadius: BorderRadius.circular(13),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 160),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 20,
          height: 20,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFFFFFFF),
          ),
        ),
      ),
    );
  }
}
