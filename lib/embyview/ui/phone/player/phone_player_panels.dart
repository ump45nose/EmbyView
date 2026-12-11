import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/subtitles.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import 'phone_player_controls.dart';

/// Pure view model for a subtitle or audio track row in [PhonePlayerTracksPanel].
@immutable
class PhoneTrackRowData {
  const PhoneTrackRowData({
    required this.id,
    required this.title,
    this.meta,
    required this.selected,
    this.isAi = false,
    this.saveFailed = false,
    this.trailingActionLabel,
  });

  final String id;
  final String title;
  final String? meta;
  final bool selected;
  final bool isAi;
  final bool saveFailed;
  final String? trailingActionLabel;
}

/// Pure view model for the AI subtitle action row in [PhonePlayerTracksPanel].
@immutable
class PhoneAiSubtitleRowData {
  const PhoneAiSubtitleRowData({
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.selected = false,
    this.active = false,
    this.failed = false,
  });

  final String title;
  final String subtitle;
  final String? actionLabel;
  final bool selected;
  final bool active;
  final bool failed;
}

enum PhoneTracksTab { subtitles, audio }

/// Right-side frosted glass sheet for subtitles, subtitle search, and audio tracks (`U3-tracks`).
class PhonePlayerTracksPanel extends StatefulWidget {
  const PhonePlayerTracksPanel({
    super.key,
    this.initialTab = PhoneTracksTab.subtitles,
    required this.subtitlesOff,
    required this.subtitleRows,
    required this.audioRows,
    this.aiRow,
    this.showOverlayToggle = false,
    this.overlayEnabled = false,
    this.overlayLabel = '叠加外语',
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
    this.onSelectAudio,
    this.onToggleOverlay,
    this.onAiTap,
    this.onRetrySave,
    this.onSearch,
    this.onUseCandidate,
  });

  final PhoneTracksTab initialTab;
  final bool subtitlesOff;
  final List<PhoneTrackRowData> subtitleRows;
  final List<PhoneTrackRowData> audioRows;
  final PhoneAiSubtitleRowData? aiRow;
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
  final ValueChanged<String>? onSelectAudio;
  final ValueChanged<bool>? onToggleOverlay;
  final VoidCallback? onAiTap;
  final ValueChanged<String>? onRetrySave;
  final ValueChanged<String>? onSearch;
  final ValueChanged<SubtitleCandidate>? onUseCandidate;

  @override
  State<PhonePlayerTracksPanel> createState() => _PhonePlayerTracksPanelState();
}

class _PhonePlayerTracksPanelState extends State<PhonePlayerTracksPanel> {
  late PhoneTracksTab _tab;
  bool _inSearch = false;
  late TextEditingController _searchCtrl;
  final FocusNode _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _searchCtrl = TextEditingController(text: widget.defaultSearchQuery);
  }

  @override
  void didUpdateWidget(PhonePlayerTracksPanel oldWidget) {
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
    return Positioned(
      top: 12,
      right: 12,
      bottom: 12,
      width: 360,
      child: GestureDetector(
        // Absorb taps inside panel so backdrop tap doesn't dismiss it.
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: PhonePlayerGlass(
          key: const Key('phone_player_tracks_panel'),
          borderRadius: 22,
          color: const Color.fromRGBO(28, 28, 33, 0.72),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: _inSearch ? _buildSearchPage(context) : _buildMainPage(context),
        ),
      ),
    );
  }

  Widget _buildMainPage(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top segmented control (.seg)
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color.fromRGBO(255, 255, 255, 0.10),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            children: [
              _SegmentButton(
                key: const Key('phone_tracks_tab_subtitles'),
                label: '字幕',
                active: _tab == PhoneTracksTab.subtitles,
                onTap: () => setState(() => _tab = PhoneTracksTab.subtitles),
              ),
              const SizedBox(width: 2),
              _SegmentButton(
                key: const Key('phone_tracks_tab_audio'),
                label: '音轨',
                active: _tab == PhoneTracksTab.audio,
                onTap: () => setState(() => _tab = PhoneTracksTab.audio),
              ),
            ],
          ),
        ),
        if (widget.noticeMessage != null && widget.noticeMessage!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              widget.noticeMessage!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(
                14,
                color: const Color(0xFFFF9F0A),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Expanded(
          child: _tab == PhoneTracksTab.subtitles
              ? _buildSubtitleList(context)
              : _buildAudioList(context),
        ),
        if (_tab == PhoneTracksTab.subtitles &&
            (widget.showOverlayToggle ||
                (!widget.offline && widget.showSearchEntry) ||
                widget.offline)) ...[
          Container(
            height: 1,
            color: const Color.fromRGBO(255, 255, 255, 0.10),
          ),
          if (widget.showOverlayToggle)
            GestureDetector(
              key: const Key('phone_tracks_overlay_toggle'),
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onToggleOverlay?.call(!widget.overlayEnabled),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
                child: Row(
                  children: [
                    const EvIcon(
                      EvIcons.stack,
                      size: 22,
                      color: Color.fromRGBO(235, 235, 245, 0.70),
                      forcePaper: false,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.overlayLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(
                          16,
                          color: const Color(0xFFF5F5F7),
                        ),
                      ),
                    ),
                    _CinemaSwitch(on: widget.overlayEnabled),
                  ],
                ),
              ),
            ),
          if (!widget.offline && widget.showSearchEntry)
            GestureDetector(
              key: const Key('phone_tracks_search_entry'),
              behavior: HitTestBehavior.opaque,
              onTap: _openSearch,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
                child: Row(
                  children: [
                    const EvIcon(
                      EvIcons.search,
                      size: 20,
                      color: Color.fromRGBO(235, 235, 245, 0.70),
                      forcePaper: false,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '搜索字幕',
                        style: theme.bodyStyle(
                          16,
                          color: const Color(0xFFF5F5F7),
                        ),
                      ),
                    ),
                    const EvIcon(
                      EvIcons.right,
                      size: 18,
                      color: Color.fromRGBO(235, 235, 245, 0.40),
                      forcePaper: false,
                    ),
                  ],
                ),
              ),
            ),
          if (widget.offline)
            Padding(
              key: const Key('phone_tracks_offline_notice'),
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
              child: Row(
                children: [
                  const EvIcon(
                    EvIcons.airplane,
                    size: 18,
                    color: Color(0xFFFF9F0A),
                    forcePaper: false,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '离线不可用：AI 翻译、搜索字幕',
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

  Widget _buildSubtitleList(BuildContext context) {
    final theme = EvTheme.of(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 10),
      physics: const AlwaysScrollableScrollPhysics(),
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
            trailing: row.saveFailed
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onRetrySave?.call(row.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color.fromRGBO(255, 69, 58, 0.22),
                        borderRadius: BorderRadius.circular(12),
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
                  )
                : row.isAi
                    ? const EvIcon(
                        EvIcons.aisub,
                        size: 22,
                        color: Color(0xFF64D2FF),
                        forcePaper: false,
                      )
                    : null,
            onTap: () => widget.onSelectSubtitle?.call(row.id),
          ),
        if (!widget.offline && widget.aiRow != null)
          _TrackRowWidget(
            key: const Key('phone_sub_row_ai'),
            selected: widget.aiRow!.selected,
            title: widget.aiRow!.title,
            meta: widget.aiRow!.subtitle,
            metaColor: widget.aiRow!.failed
                ? const Color(0xFFFF453A)
                : const Color.fromRGBO(235, 235, 245, 0.60),
            trailing: widget.aiRow!.actionLabel != null
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color.fromRGBO(100, 210, 255, 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      widget.aiRow!.actionLabel!,
                      style: theme.bodyStyle(
                        14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF64D2FF),
                      ),
                    ),
                  )
                : const EvIcon(
                    EvIcons.aisub,
                    size: 22,
                    color: Color(0xFF64D2FF),
                    forcePaper: false,
                  ),
            onTap: widget.onAiTap,
          ),
      ],
    );
  }

  Widget _buildAudioList(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        for (final row in widget.audioRows)
          _TrackRowWidget(
            key: Key('phone_audio_row_${row.id}'),
            selected: row.selected,
            title: row.title,
            meta: row.meta,
            onTap: () => widget.onSelectAudio?.call(row.id),
          ),
      ],
    );
  }

  Widget _buildSearchPage(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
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
                16,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFF5F5F7),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color.fromRGBO(255, 255, 255, 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.centerLeft,
                child: EditableText(
                  key: const Key('phone_sub_search_input'),
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  style: theme.bodyStyle(15, color: const Color(0xFFF5F5F7)),
                  cursorColor: const Color(0xFF64D2FF),
                  backgroundCursorColor: const Color(0xFF64D2FF),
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
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F7),
                  borderRadius: BorderRadius.circular(12),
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
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '正在下载并保存到 NAS…',
              style: theme.bodyStyle(14, color: const Color(0xFF64D2FF)),
            ),
          ),
        if (widget.useCandidateError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              widget.useCandidateError!,
              style: theme.bodyStyle(14, color: const Color(0xFFFF453A)),
            ),
          ),
        const SizedBox(height: 10),
        Expanded(
          child: widget.searchPending
              ? Center(
                  child: Text(
                    '正在搜索字幕…',
                    style: theme.bodyStyle(
                      15,
                      color: const Color.fromRGBO(235, 235, 245, 0.70),
                    ),
                  ),
                )
              : widget.searchError != null
                  ? Center(
                      child: Text(
                        widget.searchError!,
                        textAlign: TextAlign.center,
                        style: theme.bodyStyle(
                          14,
                          color: const Color(0xFFFF453A),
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
      return Center(
        child: Text(
          widget.searchGroups.isEmpty ? '输入片名搜索在线字幕' : '没有找到匹配的字幕',
          style: theme.bodyStyle(
            14,
            color: const Color.fromRGBO(235, 235, 245, 0.60),
          ),
        ),
      );
    }
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        for (final group in nonEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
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
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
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
                        if (cand.language != null && cand.language!.isNotEmpty)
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
    );
  }

  static String _sourceLabel(SubtitleSource source) => switch (source) {
        SubtitleSource.xunlei => '迅雷字幕',
        SubtitleSource.assrt => '射手字幕',
        SubtitleSource.openSubtitles => 'OpenSubtitles',
        SubtitleSource.anime => '动漫字幕',
      };
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    super.key,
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
          height: 40,
          decoration: BoxDecoration(
            color: active
                ? const Color.fromRGBO(255, 255, 255, 0.20)
                : const Color(0x00000000),
            borderRadius: BorderRadius.circular(18),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: theme.bodyStyle(
              15,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active
                  ? const Color(0xFFFFFFFF)
                  : const Color.fromRGBO(235, 235, 245, 0.70),
            ),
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
    this.metaColor = const Color.fromRGBO(235, 235, 245, 0.60),
    this.trailing,
    this.onTap,
  });

  final bool selected;
  final String title;
  final String? meta;
  final Color metaColor;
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
                      size: 22,
                      color: Color(0xFF64D2FF),
                      forcePaper: false,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(14, color: metaColor),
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

class _CinemaSwitch extends StatelessWidget {
  const _CinemaSwitch({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 52,
      height: 32,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: on
            ? const Color(0xFF30D158)
            : const Color.fromRGBO(255, 255, 255, 0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 180),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 26,
          height: 26,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFFFFFFF),
            boxShadow: [
              BoxShadow(
                offset: Offset(0, 1),
                blurRadius: 3,
                color: Color.fromRGBO(0, 0, 0, 0.25),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sub-section for the "More" (`...`) right-side sheet.
enum PhoneMoreSection { menu, episodes, chapters, cast, person, speed, versions }

/// Right-side "More" panel matching the `U3-tracks` sheet styling.
/// Houses: 选集、章节、演职员、倍速、从头播放、版本.
class PhonePlayerMorePanel extends StatefulWidget {
  const PhonePlayerMorePanel({
    super.key,
    this.initialSection = PhoneMoreSection.menu,
    required this.currentItemId,
    required this.playbackSpeed,
    required this.hasEpisodes,
    required this.seasons,
    required this.seasonIndex,
    required this.episodes,
    required this.loadingEpisodes,
    this.episodesError,
    required this.chapters,
    required this.activeChapterIndex,
    required this.people,
    required this.loadingPeople,
    this.peopleError,
    this.selectedPerson,
    this.personDetail,
    this.loadingPerson = false,
    this.personError,
    required this.versions,
    this.selectedVersionId,
    this.offline = false,
    this.onLoadEpisodes,
    this.onSelectSeason,
    this.onPlayEpisode,
    this.onSeekChapter,
    this.onLoadCast,
    this.onLoadPerson,
    this.onClosePerson,
    this.onPlayPersonWork,
    this.onSelectSpeed,
    this.onFromBeginning,
    this.onSelectVersion,
  });

  final PhoneMoreSection initialSection;
  final String currentItemId;
  final double playbackSpeed;
  final bool hasEpisodes;
  final List<SeasonSummary> seasons;
  final int seasonIndex;
  final List<EpisodeCard> episodes;
  final bool loadingEpisodes;
  final String? episodesError;
  final List<ChapterMark> chapters;
  final int activeChapterIndex;
  final List<PersonCredit> people;
  final bool loadingPeople;
  final String? peopleError;
  final PersonCredit? selectedPerson;
  final PersonDetail? personDetail;
  final bool loadingPerson;
  final String? personError;
  final List<MediaVersion> versions;
  final String? selectedVersionId;
  final bool offline;
  final VoidCallback? onLoadEpisodes;
  final ValueChanged<int>? onSelectSeason;
  final ValueChanged<EpisodeCard>? onPlayEpisode;
  final ValueChanged<ChapterMark>? onSeekChapter;
  final VoidCallback? onLoadCast;
  final ValueChanged<PersonCredit>? onLoadPerson;
  final VoidCallback? onClosePerson;
  final ValueChanged<MediaCard>? onPlayPersonWork;
  final ValueChanged<double>? onSelectSpeed;
  final VoidCallback? onFromBeginning;
  final ValueChanged<MediaVersion>? onSelectVersion;

  @override
  State<PhonePlayerMorePanel> createState() => _PhonePlayerMorePanelState();
}

class _PhonePlayerMorePanelState extends State<PhonePlayerMorePanel> {
  static const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  late PhoneMoreSection _section;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
    if (_section == PhoneMoreSection.episodes) widget.onLoadEpisodes?.call();
    if (_section == PhoneMoreSection.cast) widget.onLoadCast?.call();
  }

  void _go(PhoneMoreSection next) {
    setState(() => _section = next);
    if (next == PhoneMoreSection.episodes) widget.onLoadEpisodes?.call();
    if (next == PhoneMoreSection.cast || next == PhoneMoreSection.versions) {
      widget.onLoadCast?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeSection =
        widget.selectedPerson != null ? PhoneMoreSection.person : _section;
    return Positioned(
      top: 12,
      right: 12,
      bottom: 12,
      width: 360,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: PhonePlayerGlass(
          key: const Key('phone_player_more_panel'),
          borderRadius: 22,
          color: const Color.fromRGBO(28, 28, 33, 0.72),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: switch (activeSection) {
            PhoneMoreSection.menu => _buildMenu(context),
            PhoneMoreSection.episodes => _buildEpisodes(context),
            PhoneMoreSection.chapters => _buildChapters(context),
            PhoneMoreSection.cast => _buildCast(context),
            PhoneMoreSection.person => _buildPerson(context),
            PhoneMoreSection.speed => _buildSpeed(context),
            PhoneMoreSection.versions => _buildVersions(context),
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context, String title, {VoidCallback? onBack}) {
    final theme = EvTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          if (onBack != null) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onBack,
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
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(
                16,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFF5F5F7),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenu(BuildContext context) {
    final theme = EvTheme.of(context);
    Widget row({
      required Key key,
      required EvIconData icon,
      required String label,
      String? value,
      bool chevron = true,
      required VoidCallback onTap,
    }) {
      return GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
          child: Row(
            children: [
              EvIcon(
                icon,
                size: 22,
                color: const Color.fromRGBO(235, 235, 245, 0.80),
                forcePaper: false,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: theme.bodyStyle(16, color: const Color(0xFFF5F5F7)),
                ),
              ),
              if (value != null)
                Text(
                  value,
                  style: theme
                      .bodyStyle(
                        15,
                        color: const Color.fromRGBO(235, 235, 245, 0.60),
                      )
                      .copyWith(fontFeatures: PhoneMetrics.tabularNums),
                ),
              if (chevron) ...[
                const SizedBox(width: 6),
                const EvIcon(
                  EvIcons.right,
                  size: 18,
                  color: Color.fromRGBO(235, 235, 245, 0.40),
                  forcePaper: false,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, '更多'),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              if (widget.hasEpisodes && (!widget.offline || widget.episodes.isNotEmpty))
                row(
                  key: const Key('phone_more_episodes'),
                  icon: EvIcons.eps,
                  label: '选集',
                  onTap: () => _go(PhoneMoreSection.episodes),
                ),
              if (widget.chapters.isNotEmpty)
                row(
                  key: const Key('phone_more_chapters'),
                  icon: EvIcons.chapters,
                  label: '章节',
                  value: '${widget.chapters.length}',
                  onTap: () => _go(PhoneMoreSection.chapters),
                ),
              if (!widget.offline)
                row(
                  key: const Key('phone_more_cast'),
                  icon: EvIcons.users,
                  label: '演职员',
                  onTap: () => _go(PhoneMoreSection.cast),
                ),
              row(
                key: const Key('phone_more_speed'),
                icon: EvIcons.speed,
                label: '倍速',
                value: formatSpeedLabel(widget.playbackSpeed),
                onTap: () => _go(PhoneMoreSection.speed),
              ),
              row(
                key: const Key('phone_more_from_beginning'),
                icon: EvIcons.refresh,
                label: '从头播放',
                chevron: false,
                onTap: () => widget.onFromBeginning?.call(),
              ),
              if (!widget.offline || widget.versions.length > 1)
                row(
                  key: const Key('phone_more_versions'),
                  icon: EvIcons.film,
                  label: '版本',
                  value: widget.versions.length > 1
                      ? '${widget.versions.length} 个'
                      : null,
                  onTap: () => _go(PhoneMoreSection.versions),
                ),
            ],
          ),
        ),
        if (widget.offline) ...[
          Container(
            height: 1,
            color: const Color.fromRGBO(255, 255, 255, 0.10),
          ),
          Padding(
            key: const Key('phone_more_offline_notice'),
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
            child: Row(
              children: [
                const EvIcon(
                  EvIcons.airplane,
                  size: 18,
                  color: Color(0xFFFF9F0A),
                  forcePaper: false,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '离线不可用：演职员',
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

  Widget _buildEpisodes(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, '选集', onBack: () => _go(PhoneMoreSection.menu)),
        if (widget.seasons.length > 1)
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.seasons.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final s = widget.seasons[i];
                final active = i == widget.seasonIndex;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onSelectSeason?.call(i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: active
                          ? const Color(0xFFF5F5F7)
                          : const Color.fromRGBO(255, 255, 255, 0.12),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      s.name,
                      style: theme.bodyStyle(
                        14,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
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
        const SizedBox(height: 8),
        Expanded(
          child: widget.loadingEpisodes
              ? Center(
                  child: Text(
                    '加载剧集中…',
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.70),
                    ),
                  ),
                )
              : widget.episodesError != null && widget.episodes.isEmpty
                  ? Center(
                      child: Text(
                        widget.episodesError!,
                        style: theme.bodyStyle(
                          14,
                          color: const Color(0xFFFF453A),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.zero,
                      itemCount: widget.episodes.length,
                      itemBuilder: (_, i) {
                        final ep = widget.episodes[i];
                        final active = ep.card.id == widget.currentItemId;
                        final prefix = ep.episodeNumber != null
                            ? '第 ${ep.episodeNumber} 集 · '
                            : '';
                        return _TrackRowWidget(
                          selected: active,
                          title: '$prefix${ep.card.title}',
                          meta: ep.card.duration != null
                              ? '${ep.card.duration!.inMinutes} 分钟'
                              : null,
                          onTap: () => widget.onPlayEpisode?.call(ep),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildChapters(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, '章节', onBack: () => _go(PhoneMoreSection.menu)),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.zero,
            itemCount: widget.chapters.length,
            itemBuilder: (_, i) {
              final ch = widget.chapters[i];
              final chName = ch.name?.trim() ?? '';
              return _TrackRowWidget(
                selected: i == widget.activeChapterIndex,
                title: chName.isNotEmpty ? chName : '章节 ${i + 1}',
                meta: formatPlayerTime(ch.start),
                onTap: () => widget.onSeekChapter?.call(ch),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCast(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, '演职员', onBack: () => _go(PhoneMoreSection.menu)),
        Expanded(
          child: widget.loadingPeople
              ? Center(
                  child: Text(
                    '加载演职员中…',
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.70),
                    ),
                  ),
                )
              : widget.peopleError != null
                  ? Center(
                      child: Text(
                        widget.peopleError!,
                        style: theme.bodyStyle(
                          14,
                          color: const Color(0xFFFF453A),
                        ),
                      ),
                    )
                  : widget.people.isEmpty
                      ? Center(
                          child: Text(
                            '暂无演职员信息',
                            style: theme.bodyStyle(
                              14,
                              color: const Color.fromRGBO(235, 235, 245, 0.60),
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.zero,
                          itemCount: widget.people.length,
                          itemBuilder: (_, i) {
                            final p = widget.people[i];
                            return _TrackRowWidget(
                              selected: false,
                              title: p.name,
                              meta: p.role,
                              trailing: const EvIcon(
                                EvIcons.right,
                                size: 18,
                                color: Color.fromRGBO(235, 235, 245, 0.40),
                                forcePaper: false,
                              ),
                              onTap: () => widget.onLoadPerson?.call(p),
                            );
                          },
                        ),
        ),
      ],
    );
  }

  Widget _buildPerson(BuildContext context) {
    final theme = EvTheme.of(context);
    final person = widget.selectedPerson!;
    final works = widget.personDetail?.works ?? const <PersonWork>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(
          context,
          person.name,
          onBack: () {
            widget.onClosePerson?.call();
            setState(() => _section = PhoneMoreSection.cast);
          },
        ),
        Expanded(
          child: widget.loadingPerson
              ? Center(
                  child: Text(
                    '加载作品中…',
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.70),
                    ),
                  ),
                )
              : widget.personError != null
                  ? Center(
                      child: Text(
                        widget.personError!,
                        style: theme.bodyStyle(
                          14,
                          color: const Color(0xFFFF453A),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.zero,
                      itemCount: works.length,
                      itemBuilder: (_, i) {
                        final w = works[i].card;
                        return _TrackRowWidget(
                          selected: w.id == widget.currentItemId,
                          title: w.title,
                          meta: w.year != null ? '${w.year}' : null,
                          onTap: () => widget.onPlayPersonWork?.call(w),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildSpeed(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, '倍速', onBack: () => _go(PhoneMoreSection.menu)),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              for (final s in _speeds)
                _TrackRowWidget(
                  key: Key('phone_speed_$s'),
                  selected: (widget.playbackSpeed - s).abs() < 0.01,
                  title: formatSpeedLabel(s),
                  onTap: () => widget.onSelectSpeed?.call(s),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVersions(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, '版本', onBack: () => _go(PhoneMoreSection.menu)),
        Expanded(
          child: widget.versions.isEmpty
              ? Center(
                  child: Text(
                    widget.loadingPeople ? '加载版本信息…' : '当前只有单一版本',
                    style: theme.bodyStyle(
                      14,
                      color: const Color.fromRGBO(235, 235, 245, 0.60),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: widget.versions.length,
                  itemBuilder: (_, i) {
                    final v = widget.versions[i];
                    final meta = [
                      if (v.resolution.isNotEmpty) v.resolution,
                      if (v.videoRange != null && v.videoRange!.isNotEmpty)
                        v.videoRange!,
                      if (v.videoCodec != null && v.videoCodec!.isNotEmpty)
                        v.videoCodec!,
                      if (v.audioLabel != null && v.audioLabel!.isNotEmpty)
                        v.audioLabel!,
                    ].join(' · ');
                    return _TrackRowWidget(
                      selected: v.id == widget.selectedVersionId,
                      title: v.name,
                      meta: meta.isNotEmpty ? meta : null,
                      onTap: () => widget.onSelectVersion?.call(v),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
