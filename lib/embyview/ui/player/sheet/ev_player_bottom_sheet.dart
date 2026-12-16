import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

const _kTabular = [FontFeature.tabularFigures()];
const _kEaseOut = EvCurves.osd;

/// Localized display label for a [PersonCredit] role when no character name is present.
String evLocalizePersonRole(String role) => switch (role.trim().toLowerCase()) {
  'director' || '导演' => '导演',
  'writer' || '编剧' => '编剧',
  'producer' || '制片' || '制片人' => '制片人',
  'actor' || '主演' || '演员' => '演员',
  'composer' || '配乐' => '配乐',
  'gueststar' || '客串' => '客串',
  _ => role.trim(),
};

String _formatSeasonLabel(SeasonSummary s) {
  final name = s.name.trim();
  final match = RegExp(r'^季\s*(\d+)$').firstMatch(name);
  if (match != null) return '第 ${match.group(1)} 季';
  if (name.isNotEmpty) return name;
  if (s.number != null) return '第 ${s.number} 季';
  return '正片';
}

/// Unified player bottom drawer (`episodes` | `chapters` | `cast`) anchored
/// directly above the scrub bar and bottom control islands.
///
/// Matches the v2 specification:
/// - No internal tab bar and no close button; the highlighted bottom-bar button
///   identifies the active pane, and clicking it again closes the drawer.
/// - `episodes` shows a season pill row (when > 1 season) and horizontal cards.
/// - `chapters` and `cast` have no header row.
/// - Slides up in 300ms / down in 200ms over the full video frame.
class EvPlayerBottomSheet extends StatefulWidget {
  const EvPlayerBottomSheet({
    super.key,
    required this.open,
    required this.activeTab,
    required this.snapshot,
    this.art,
    this.seasons = const [],
    this.selectedSeasonIndex = 0,
    this.episodes = const [],
    this.loadingEpisodes = false,
    this.people = const [],
    this.loadingPeople = false,
    this.returnFocusNode,
    required this.onSelectTab,
    required this.onClose,
    this.onDismiss,
    this.onSelectSeason,
    this.onSelectEpisode,
    required this.onSeekChapter,
    this.onSelectPerson,
  });

  final bool open;
  final String activeTab;
  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final List<SeasonSummary> seasons;
  final int selectedSeasonIndex;
  final List<EpisodeCard> episodes;
  final bool loadingEpisodes;
  final List<PersonCredit> people;
  final bool loadingPeople;
  final FocusNode? returnFocusNode;
  final ValueChanged<String> onSelectTab;
  final VoidCallback onClose;
  final VoidCallback? onDismiss;
  final ValueChanged<int>? onSelectSeason;
  final ValueChanged<EpisodeCard>? onSelectEpisode;
  final ValueChanged<ChapterMark> onSeekChapter;
  final ValueChanged<PersonCredit>? onSelectPerson;

  /// Distance from viewport bottom to drawer bottom (above scrub bar + episode meta + control row).
  static double bottomOffset(EvScale s) => s.rem(s.isBig ? 10.25 : 11.5);

  /// Responsive drawer height tailored to each pane and clamped for compact windows.
  static double resolveHeightForTab(
    EvScale s,
    String tab,
    double viewportHeight, {
    bool hasMultiSeason = true,
  }) {
    final desired = switch (tab) {
      'episodes' => s.rem(hasMultiSeason ? (s.isBig ? 16.0 : 17.5) : (s.isBig ? 13.0 : 14.0)),
      'cast' => s.rem(11.1),
      _ => s.rem(12.4),
    };
    final topReserve = s.rem(s.isBig ? 4.5 : 12.0);
    final maxAllowed = math.max(s.rem(10.5), viewportHeight - bottomOffset(s) - topReserve);
    return math.min(desired, maxAllowed);
  }

  /// Legacy helper kept for callers expecting a single viewport height calculation.
  static double resolveHeight(EvScale s, double viewportHeight) =>
      resolveHeightForTab(s, 'chapters', viewportHeight);

  /// Subtitle bottom offset so subtitles hug the top edge of the open drawer.
  static double subtitleBottomOffset(
    EvScale s,
    String tab,
    double viewportHeight, {
    bool hasMultiSeason = true,
  }) =>
      bottomOffset(s) +
      resolveHeightForTab(s, tab, viewportHeight, hasMultiSeason: hasMultiSeason) +
      s.rem(0.75);

  /// Retained for compatibility; v2 drawer floats over the video without shrinking it.
  static double videoReservedBottom(EvScale s, double viewportHeight) =>
      bottomOffset(s) + resolveHeight(s, viewportHeight) + s.rem(0.875);

  @override
  State<EvPlayerBottomSheet> createState() => _EvPlayerBottomSheetState();
}

class _EvPlayerBottomSheetState extends State<EvPlayerBottomSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  final _episodesScroll = ScrollController();
  final _chapterScroll = ScrollController();
  final _castScroll = ScrollController();
  String _renderedTab = 'chapters';

  String get _tab {
    if (widget.activeTab == 'episodes') return 'episodes';
    if (widget.activeTab == 'cast') return 'cast';
    return 'chapters';
  }

  @override
  void initState() {
    super.initState();
    _renderedTab = _tab;
    _anim = AnimationController(
      vsync: this,
      duration: EvDurations.drawerOpen,
      reverseDuration: EvDurations.fast,
      value: widget.open ? 1.0 : 0.0,
    )..addStatusListener(_onAnimStatus);
  }

  void _onAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.open && mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(EvPlayerBottomSheet old) {
    super.didUpdateWidget(old);
    if (widget.open) {
      _renderedTab = _tab;
      if (!old.open) {
        if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
          _anim.value = 1.0;
        } else {
          _anim.forward();
        }
      }
    } else if (old.open) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _anim.value = 0.0;
      } else {
        _anim.reverse();
      }
    }
  }

  @override
  void dispose() {
    _anim.removeStatusListener(_onAnimStatus);
    _anim.dispose();
    _episodesScroll.dispose();
    _chapterScroll.dispose();
    _castScroll.dispose();
    super.dispose();
  }

  ArtworkRef? _resolveFallbackStill() {
    final itemArt = widget.snapshot.item?.art;
    final propArt = widget.art;
    for (final art in [propArt, itemArt]) {
      if (art == null) continue;
      if (art.backdrops.isNotEmpty) return art.backdrops.first;
      if (art.stage.layers.isNotEmpty) return art.stage.layers.first.source;
      if (art.landscape.layers.isNotEmpty) return art.landscape.layers.first.source;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.open && _anim.isDismissed) {
      return const SizedBox.shrink();
    }
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final tab = widget.open ? _tab : _renderedTab;
    final hasMultiSeason = widget.seasons.length > 1;
    final sheetH = EvPlayerBottomSheet.resolveHeightForTab(
      s,
      tab,
      s.size.height,
      hasMultiSeason: hasMultiSeason,
    );
    final radius = BorderRadius.circular(s.rem(pal.drawerRadiusRem));
    final slideDist = s.rem(0.6);
    final pgx = s.isBig ? s.rem(5.75) : s.rem(3.0);

    final innerSurface = DecoratedBox(
      decoration: BoxDecoration(
        color: s.isBig ? const Color(0xF51A1A1F) : pal.solidBg,
        borderRadius: radius,
        border: Border.all(color: pal.solidBorder, width: 1),
      ),
      child: Stack(
        children: [
          if (pal.glassEdgeTop.a > 0)
            Positioned(
              left: 1,
              right: 1,
              top: 0,
              height: 1,
              child: IgnorePointer(child: ColoredBox(color: pal.glassEdgeTop)),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              s.rem(1.25),
              s.rem(1.0),
              s.rem(1.25),
              s.rem(1.1),
            ),
            child: _buildBody(t, s, pal, tab),
          ),
        ],
      ),
    );

    Widget drawerCard = Container(
      key: const Key('ev_player_bottom_sheet'),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: pal.softShadow(s),
      ),
      child: TickerMode(
        enabled: widget.open,
        child: s.isBig
            ? innerSurface
            : ClipRRect(
                borderRadius: radius,
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: pal.blurSigma, sigmaY: pal.blurSigma),
                  child: innerSurface,
                ),
              ),
      ),
    );

    return AnimatedPositioned(
      duration: EvDurations.drawerOpen,
      curve: _kEaseOut,
      left: pgx,
      right: pgx,
      bottom: EvPlayerBottomSheet.bottomOffset(s),
      height: sheetH,
      child: EvFocusFence(
        key: ValueKey('ev_player_bottom_sheet_fence_$tab'),
        onDismiss: widget.open ? (widget.onDismiss ?? widget.onClose) : () {},
        autofocus: widget.open,
        returnFocusNode: widget.returnFocusNode,
        debugLabel: 'ev_player_bottom_sheet_$tab',
        child: IgnorePointer(
          ignoring: !widget.open,
          child: AnimatedBuilder(
            animation: _anim,
            builder: (_, child) {
              final raw = _anim.value;
              if (raw <= 0.001 && !widget.open) {
                return const SizedBox.shrink();
              }
              final curved = _anim.status == AnimationStatus.reverse
                  ? _kEaseOut.flipped.transform(raw)
                  : _kEaseOut.transform(raw);
              return Opacity(
                opacity: curved.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, (1.0 - curved) * slideDist),
                  child: Transform.scale(
                    scale: 0.96 + 0.04 * curved,
                    alignment: Alignment.bottomCenter,
                    child: child,
                  ),
                ),
              );
            },
            child: drawerCard,
          ),
        ),
      ),
    );
  }

  Widget _buildBody(EvTheme t, EvScale s, EvPanelPalette pal, String tab) {
    final Widget child = switch (tab) {
      'episodes' => _buildEpisodesPane(t, s, pal),
      'cast' => _buildCastPane(t, s, pal),
      _ => _buildChaptersPane(t, s, pal),
    };
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: _kEaseOut,
      switchOutCurve: Curves.easeIn,
      child: KeyedSubtree(key: ValueKey(tab), child: child),
    );
  }

  Widget _withRightFade(Widget child) => ShaderMask(
    shaderCallback: (rect) => const LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      stops: [0.0, 0.93, 1.0],
      colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
    ).createShader(rect),
    blendMode: BlendMode.dstIn,
    child: child,
  );

  Widget _buildEpisodesPane(EvTheme t, EvScale s, EvPanelPalette pal) {
    final seasons = widget.seasons;
    final episodes = widget.episodes;
    final curItemId = widget.snapshot.target.itemId;
    final fallbackStill = _resolveFallbackStill();

    return Column(
      key: const Key('ev_sheet_pane_episodes'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (seasons.length > 1) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Container(
              padding: EdgeInsets.all(s.rem(0.25)),
              decoration: BoxDecoration(
                color: pal.fill,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: s.rem(0.3),
                children: [
                  for (var i = 0; i < seasons.length; i++)
                    _SeasonPillTab(
                      key: Key('ev_sheet_season_$i'),
                      label: _formatSeasonLabel(seasons[i]),
                      active: i == widget.selectedSeasonIndex,
                      onTap: () => widget.onSelectSeason?.call(i),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: s.rem(0.85)),
        ],
        Expanded(
          child: widget.loadingEpisodes && episodes.isEmpty
              ? Center(
                  child: Text(
                    '正在加载剧集…',
                    style: t.bodyStyle(s.font(0.875), color: pal.ink3),
                  ),
                )
              : episodes.isEmpty
                  ? Center(
                      key: const Key('ev_sheet_episodes_empty'),
                      child: Text(
                        '暂无剧集信息',
                        style: t.bodyStyle(s.font(0.875), color: pal.ink3),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (_, constraints) {
                        final availH = constraints.maxHeight > 0 ? constraints.maxHeight : s.rem(11.5);
                        final maxThumbH = math.max(s.rem(3.5), availH - s.rem(3.6));
                        final cardW = math.min(s.rem(14.5), maxThumbH * 16 / 9);
                        final thumbH = cardW * 9 / 16;
                        return _withRightFade(
                          ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                            child: ListView.separated(
                              controller: _episodesScroll,
                              scrollDirection: Axis.horizontal,
                              padding: EdgeInsets.only(right: s.rem(2.5)),
                              itemCount: episodes.length,
                              separatorBuilder: (_, _) => SizedBox(width: s.rem(1.0)),
                              itemBuilder: (_, i) {
                                final ep = episodes[i];
                                final isCurrent = ep.card.id == curItemId;
                                return Center(
                                  child: _SheetEpisodeCard(
                                    key: Key('ev_sheet_ep_${ep.card.id}'),
                                    episode: ep,
                                    isCurrent: isCurrent,
                                    width: cardW,
                                    thumbHeight: thumbH,
                                    fallbackStill: fallbackStill,
                                    onTap: () => widget.onSelectEpisode?.call(ep),
                                  ),
                                );
                              },
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildChaptersPane(EvTheme t, EvScale s, EvPanelPalette pal) {
    final chapters = widget.snapshot.chapters;
    if (chapters.isEmpty) {
      return Center(
        key: const Key('ev_sheet_chapters_empty'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.chapters, size: s.rem(1.6), color: pal.ink3, active: false, forcePaper: false),
            SizedBox(height: s.rem(0.45)),
            Text('当前影片没有章节信息', style: t.bodyStyle(s.font(0.875), color: pal.ink3)),
          ],
        ),
      );
    }

    final activeIdx = evActiveChapterInfo(chapters, widget.snapshot.position)?.index ?? -1;
    final fallbackStill = _resolveFallbackStill();

    return LayoutBuilder(
      key: const Key('ev_sheet_pane_chapters'),
      builder: (_, constraints) {
        final availH = constraints.maxHeight > 0 ? constraints.maxHeight : s.rem(10.0);
        final maxThumbH = math.max(s.rem(3.5), availH - s.rem(2.7));
        final cardW = math.min(s.rem(14.5), maxThumbH * 16 / 9);
        final thumbH = cardW * 9 / 16;

        return _withRightFade(
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: ListView.separated(
              controller: _chapterScroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.only(right: s.rem(2.5)),
              itemCount: chapters.length,
              separatorBuilder: (_, _) => SizedBox(width: s.rem(1.0)),
              itemBuilder: (_, i) {
                final ch = chapters[i];
                return Center(
                  child: _SheetChapterCard(
                    key: Key('ev_sheet_chapter_$i'),
                    index: i,
                    chapter: ch,
                    active: i == activeIdx,
                    width: cardW,
                    thumbHeight: thumbH,
                    fallbackStill: fallbackStill,
                    onTap: () => widget.onSeekChapter(ch),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildCastPane(EvTheme t, EvScale s, EvPanelPalette pal) {
    final people = widget.people;
    if (people.isEmpty) {
      return Center(
        key: const Key('ev_sheet_cast_empty'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.users, size: s.rem(1.6), color: pal.ink3, active: false, forcePaper: false),
            SizedBox(height: s.rem(0.45)),
            Text(
              widget.loadingPeople ? '正在加载演职人员…' : '暂无演职人员信息',
              style: t.bodyStyle(s.font(0.875), color: pal.ink3),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      key: const Key('ev_sheet_pane_cast'),
      builder: (_, constraints) {
        final availH = constraints.maxHeight > 0 ? constraints.maxHeight : s.rem(8.8);
        final avatarSize = math.min(s.rem(6.0), math.max(s.rem(4.0), availH - s.rem(3.4)));
        final colW = math.max(s.rem(6.5), avatarSize + s.rem(1.0));

        return _withRightFade(
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: ListView.separated(
              controller: _castScroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.only(right: s.rem(2.5)),
              itemCount: people.length,
              separatorBuilder: (_, _) => SizedBox(width: s.rem(1.3)),
              itemBuilder: (_, i) {
                final person = people[i];
                return Center(
                  child: _SheetCastAvatar(
                    key: Key('ev_sheet_cast_$i'),
                    person: person,
                    width: colW,
                    avatarSize: avatarSize,
                    onTap: widget.onSelectPerson != null
                        ? () => widget.onSelectPerson!(person)
                        : null,
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _SeasonPillTab extends StatelessWidget {
  const _SeasonPillTab({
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
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    return EvInteractive(
      label: label,
      selected: active,
      onTap: onTap,
      builder: (_, hov, foc) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: s.rem(2.25),
        padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: (active || foc) ? pal.seasonActiveBg : (hov ? pal.fill2 : const Color(0x00000000)),
          borderRadius: BorderRadius.circular(999),
          border: foc ? Border.all(color: t.focusColor, width: 2.0) : null,
        ),
        child: Text(
          label,
          maxLines: 1,
          style: t.bodyStyle(
            s.font(0.9375),
            fontWeight: FontWeight.w500,
            color: (active || foc) ? pal.seasonActiveFg : pal.ink2,
          ),
        ),
      ),
    );
  }
}

class _SheetEpisodeCard extends StatefulWidget {
  const _SheetEpisodeCard({
    super.key,
    required this.episode,
    required this.isCurrent,
    required this.width,
    required this.thumbHeight,
    this.fallbackStill,
    required this.onTap,
  });

  final EpisodeCard episode;
  final bool isCurrent;
  final double width;
  final double thumbHeight;
  final ArtworkRef? fallbackStill;
  final VoidCallback onTap;

  @override
  State<_SheetEpisodeCard> createState() => _SheetEpisodeCardState();
}

class _SheetEpisodeCardState extends State<_SheetEpisodeCard> {
  bool _stillFailed = false;

  ArtworkRef? _episodeStill(EpisodeCard ep) =>
      ep.still.layers.isNotEmpty ? ep.still.layers.first.source : null;

  @override
  void didUpdateWidget(_SheetEpisodeCard old) {
    super.didUpdateWidget(old);
    if (_episodeStill(old.episode)?.cacheKey != _episodeStill(widget.episode)?.cacheKey) {
      _stillFailed = false;
    }
  }

  double _progress(EpisodeCard ep) {
    final pos = ep.resumePosition;
    final dur = ep.card.duration;
    if (pos == null || pos <= Duration.zero || dur == null || dur <= Duration.zero) {
      return 0.0;
    }
    return (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
  }

  String _subtitle() {
    final ep = widget.episode;
    final dur = ep.card.duration;
    final prog = _progress(ep);
    if (widget.isCurrent) {
      if (dur != null && prog > 0 && prog < 0.99) {
        final remMin = math.max(1, ((1.0 - prog) * dur.inMinutes).round());
        return '剩 $remMin 分钟';
      }
      return '正在播放';
    }
    if (ep.played == true) return '已看';
    if (dur != null && dur.inMinutes > 0) {
      return '${dur.inMinutes} 分钟';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final ep = widget.episode;
    final cardR = s.rem(pal.drawerCardRadiusRem);
    final r = BorderRadius.circular(cardR);
    final epStill = _episodeStill(ep);
    final still = (!_stillFailed ? epStill : null) ?? widget.fallbackStill;
    final played = ep.played == true;
    final prog = _progress(ep);
    final sub = _subtitle();
    final epNum = ep.episodeNumber;

    return EvInteractive(
      label: epNum != null ? '第 $epNum 集 ${ep.card.title}' : ep.card.title,
      selected: widget.isCurrent,
      onTap: widget.onTap,
      builder: (_, hov, foc) {
        return SizedBox(
          width: widget.width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: _kEaseOut,
                transform: hov ? Matrix4.translationValues(0, -2.0, 0) : Matrix4.identity(),
                width: widget.width,
                height: widget.thumbHeight,
                decoration: BoxDecoration(
                  color: pal.drawerThumbBg,
                  borderRadius: r,
                  border: Border.all(
                    color: foc
                        ? pal.drawerActiveFrame
                        : (widget.isCurrent
                            ? pal.drawerActiveFrame
                            : (hov ? pal.drawerThumbHoverBorder : pal.drawerThumbBorder)),
                    width: foc ? 2.5 : (widget.isCurrent ? 2.0 : 1.0),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(math.max(0.0, cardR - (widget.isCurrent ? 1.5 : 0.5))),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (still != null)
                        Opacity(
                          opacity: played && !widget.isCurrent ? 0.55 : 1.0,
                          child: Image(
                            image: still.image,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, _, _) {
                              if (still == epStill && !_stillFailed) {
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted) setState(() => _stillFailed = true);
                                });
                              }
                              return ColoredBox(color: pal.drawerThumbBg);
                            },
                          ),
                        )
                      else
                        ColoredBox(color: pal.drawerThumbBg),
                      if (widget.isCurrent)
                        Positioned(
                          left: s.rem(0.5),
                          top: s.rem(0.5),
                          child: Container(
                            height: s.rem(s.isBig ? 1.75 : 1.5),
                            padding: EdgeInsets.symmetric(horizontal: s.rem(0.55)),
                            decoration: BoxDecoration(
                              color: pal.seasonActiveBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: s.rem(0.25),
                              children: [
                                EvIcon(EvIcons.play, size: s.rem(0.75), color: pal.seasonActiveFg, active: true),
                                Text(
                                  '正在播放',
                                  style: t.bodyStyle(
                                    s.font(0.75),
                                    fontWeight: FontWeight.w700,
                                    color: pal.seasonActiveFg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else if (played)
                        Positioned(
                          right: s.rem(0.45),
                          top: s.rem(0.45),
                          child: Container(
                            width: s.rem(1.45),
                            height: s.rem(1.45),
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color.fromRGBO(0, 0, 0, 0.58),
                            ),
                            child: EvIcon(EvIcons.check, size: s.rem(0.8), color: const Color(0xFFFFFFFF), forcePaper: false),
                          ),
                        ),
                      if (prog > 0.02 && prog < 0.99)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 4,
                          child: Stack(
                            children: [
                              const Positioned.fill(
                                child: ColoredBox(color: Color.fromRGBO(255, 255, 255, 0.25)),
                              ),
                              FractionallySizedBox(
                                widthFactor: prog.clamp(0.0, 1.0),
                                child: ColoredBox(color: pal.videoAccent),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: s.rem(0.5)),
              Text.rich(
                TextSpan(
                  children: [
                    if (epNum != null) ...[
                      TextSpan(text: '$epNum'),
                      TextSpan(text: ' · ', style: TextStyle(color: pal.ink3, fontWeight: FontWeight.w500)),
                    ],
                    TextSpan(text: ep.card.title),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyStyle(
                  s.font(0.9),
                  fontWeight: FontWeight.w600,
                  color: pal.ink,
                ),
              ),
              if (sub.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: s.rem(0.15)),
                  child: Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyStyle(s.font(0.8125), color: pal.ink3).copyWith(fontFeatures: _kTabular),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SheetChapterCard extends StatefulWidget {
  const _SheetChapterCard({
    super.key,
    required this.index,
    required this.chapter,
    required this.active,
    required this.width,
    required this.thumbHeight,
    this.fallbackStill,
    required this.onTap,
  });

  final int index;
  final ChapterMark chapter;
  final bool active;
  final double width, thumbHeight;
  final ArtworkRef? fallbackStill;
  final VoidCallback onTap;

  @override
  State<_SheetChapterCard> createState() => _SheetChapterCardState();
}

class _SheetChapterCardState extends State<_SheetChapterCard> {
  bool _thumbFailed = false;
  bool _stillFailed = false;

  @override
  void didUpdateWidget(_SheetChapterCard old) {
    super.didUpdateWidget(old);
    if (old.chapter.thumbnail?.cacheKey != widget.chapter.thumbnail?.cacheKey) {
      _thumbFailed = false;
    }
    if (old.fallbackStill?.cacheKey != widget.fallbackStill?.cacheKey) {
      _stillFailed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final cardR = s.rem(pal.drawerCardRadiusRem);
    final r = BorderRadius.circular(cardR);
    final rawLabel = evFormatChapterLabel(widget.chapter.name, index: widget.index) ?? '第 ${widget.index + 1} 章';
    final displayTitle = '${widget.index + 1} · $rawLabel';
    final timeStr = evFormatPlayerTime(widget.chapter.start);
    final hasThumb = widget.chapter.thumbnail != null && !_thumbFailed;

    return EvInteractive(
      label: '$displayTitle · $timeStr',
      selected: widget.active,
      onTap: widget.onTap,
      builder: (_, hov, foc) => SizedBox(
        width: widget.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: _kEaseOut,
              transform: hov ? Matrix4.translationValues(0, -2.0, 0) : Matrix4.identity(),
              width: widget.width,
              height: widget.thumbHeight,
              decoration: BoxDecoration(
                color: pal.drawerThumbBg,
                borderRadius: r,
                border: Border.all(
                  color: foc
                      ? pal.drawerActiveFrame
                      : (widget.active
                          ? pal.drawerActiveFrame
                          : (hov ? pal.drawerThumbHoverBorder : pal.drawerThumbBorder)),
                  width: foc ? 2.5 : (widget.active ? 2.0 : 1.0),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(math.max(0.0, cardR - (widget.active ? 1.5 : 0.5))),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasThumb)
                      Image(
                        key: ValueKey('ev_sheet_chapter_img_${widget.index}_${widget.chapter.thumbnail!.cacheKey}'),
                        image: widget.chapter.thumbnail!.image,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && !_thumbFailed) setState(() => _thumbFailed = true);
                          });
                          return _buildBlurredFallback(s, pal);
                        },
                      )
                    else
                      _buildBlurredFallback(s, pal),
                    Positioned(
                      left: s.rem(0.45),
                      bottom: s.rem(0.45),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: s.rem(0.4),
                          vertical: s.rem(0.1),
                        ),
                        decoration: BoxDecoration(
                          color: const Color.fromRGBO(0, 0, 0, 0.65),
                          borderRadius: BorderRadius.circular(s.rem(0.3)),
                        ),
                        child: Text(
                          timeStr,
                          style: t
                              .bodyStyle(
                                s.font(0.75),
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFFFFFFF),
                              )
                              .copyWith(fontFeatures: _kTabular),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: s.rem(0.45)),
            Text(
              displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodyStyle(
                s.font(0.9),
                fontWeight: FontWeight.w500,
                color: pal.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlurredFallback(EvScale s, EvPanelPalette pal) {
    final still = widget.fallbackStill;
    final hasStill = still != null && !_stillFailed;
    return Stack(
      key: Key('ev_sheet_chapter_fallback_${widget.index}'),
      fit: StackFit.expand,
      children: [
        if (hasStill)
          s.isBig
              ? Opacity(
                  opacity: 0.35,
                  child: Image(
                    image: still.image,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.low,
                    errorBuilder: (_, _, _) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && !_stillFailed) setState(() => _stillFailed = true);
                      });
                      return ColoredBox(color: pal.drawerThumbBg);
                    },
                  ),
                )
              : ClipRect(
                  child: Transform.scale(
                    scale: 1.12,
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Opacity(
                        opacity: 0.45,
                        child: Image(
                          image: still.image,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.low,
                          errorBuilder: (_, _, _) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted && !_stillFailed) setState(() => _stillFailed = true);
                            });
                            return ColoredBox(color: pal.drawerThumbBg);
                          },
                        ),
                      ),
                    ),
                  ),
                )
        else
          ColoredBox(color: pal.drawerThumbBg),
      ],
    );
  }
}

class _SheetCastAvatar extends StatefulWidget {
  const _SheetCastAvatar({
    super.key,
    required this.person,
    required this.width,
    required this.avatarSize,
    this.onTap,
  });

  final PersonCredit person;
  final double width;
  final double avatarSize;
  final VoidCallback? onTap;

  @override
  State<_SheetCastAvatar> createState() => _SheetCastAvatarState();
}

class _SheetCastAvatarState extends State<_SheetCastAvatar> {
  bool _photoFailed = false;

  @override
  void didUpdateWidget(_SheetCastAvatar old) {
    super.didUpdateWidget(old);
    if (old.person.avatar?.cacheKey != widget.person.avatar?.cacheKey) {
      _photoFailed = false;
    }
  }

  String _initial() {
    final name = widget.person.name.trim();
    return name.isEmpty ? '?' : name.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final p = widget.person;
    final hasPhoto = p.avatar != null && !_photoFailed;
    final subtitle = (p.character?.trim().isNotEmpty == true)
        ? p.character!.trim()
        : evLocalizePersonRole(p.role);

    return EvInteractive(
      label: subtitle.isNotEmpty ? '${p.name} · $subtitle' : p.name,
      onTap: widget.onTap,
      builder: (_, hov, foc) => SizedBox(
        width: widget.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: _kEaseOut,
              transform: hov ? Matrix4.translationValues(0, -2.0, 0) : Matrix4.identity(),
              width: widget.avatarSize,
              height: widget.avatarSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: pal.fill2,
              ),
              foregroundDecoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: foc
                      ? pal.drawerActiveFrame
                      : (hov ? pal.drawerThumbHoverBorder : pal.solidBorder),
                  width: foc ? 2.5 : (hov ? 1.5 : 1.0),
                ),
              ),
              child: ClipOval(
                child: hasPhoto
                    ? Image(
                        key: ValueKey('ev_sheet_cast_img_${p.id}_${p.avatar!.cacheKey}'),
                        image: p.avatar!.image,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0, -0.25),
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && !_photoFailed) setState(() => _photoFailed = true);
                          });
                          return Center(
                            child: Text(
                              _initial(),
                              style: t.displayStyle(s.font(1.6), color: pal.ink3),
                            ),
                          );
                        },
                      )
                    : Center(
                        child: Text(
                          _initial(),
                          style: t.displayStyle(s.font(1.6), color: pal.ink3),
                        ),
                      ),
              ),
            ),
            SizedBox(height: s.rem(0.5)),
            Text(
              p.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: t.bodyStyle(
                s.font(0.875),
                fontWeight: FontWeight.w500,
                color: pal.ink,
              ),
            ),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: t.bodyStyle(s.font(0.8125), color: pal.ink3),
              ),
          ],
        ),
      ),
    );
  }
}
