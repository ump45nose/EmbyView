import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_chapters_tab.dart';

const _kTabular = [FontFeature.tabularFigures()];
const _kCinemaBg = Color.fromRGBO(22, 22, 27, 0.84);
const _kCinemaBorder = Color.fromRGBO(255, 255, 255, 0.07);
const _kCinemaEdge = Color.fromRGBO(255, 255, 255, 0.16);
const _kCinemaInk = Color(0xFFF5F5F7);
const _kCinemaInk2 = Color.fromRGBO(245, 245, 247, 0.78);
const _kCinemaInk3 = Color.fromRGBO(245, 245, 247, 0.54);
const _kCinemaLine = Color.fromRGBO(245, 245, 247, 0.10);
const _kCinemaFill = Color.fromRGBO(245, 245, 247, 0.07);
const _kCinemaFill2 = Color.fromRGBO(245, 245, 247, 0.13);

const _kPaperBg = Color.fromRGBO(250, 249, 245, 0.96);
const _kPaperInk = Color(0xFF141413);
const _kPaperInk2 = Color(0xFF3D3D3A);
const _kPaperInk3 = Color(0xFF66655F);
const _kPaperLine = Color(0xFFE8E6DC);
const _kPaperFill = Color.fromRGBO(20, 20, 19, 0.04);
const _kPaperFill2 = Color(0xFFF0EEE6);
const _kPaperAccent = Color(0xFFB5532F);
const _kPaperBrand = Color(0xFFD97757);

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

/// Floating player bottom drawer (`章节` | `演职人员`) anchored above the three
/// bottom glass control islands, supporting Cinema dark frosted glass and Paper
/// warm editorial themes. Film info is unified into [EvPauseOverlay].
class EvPlayerBottomSheet extends StatefulWidget {
  const EvPlayerBottomSheet({
    super.key,
    required this.open,
    required this.activeTab,
    required this.snapshot,
    this.art,
    this.people = const [],
    this.loadingPeople = false,
    required this.onSelectTab,
    required this.onClose,
    required this.onSeekChapter,
    this.onSelectPerson,
  });

  final bool open;
  final String activeTab;
  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final List<PersonCredit> people;
  final bool loadingPeople;
  final ValueChanged<String> onSelectTab;
  final VoidCallback onClose;
  final ValueChanged<ChapterMark> onSeekChapter;
  final ValueChanged<PersonCredit>? onSelectPerson;

  /// Distance from viewport bottom to the sheet bottom (just above the 3 glass islands).
  static double bottomOffset(EvScale s) => s.rem(5.875);

  /// Responsive drawer height clamped for both standard and compact desktop windows.
  static double resolveHeight(EvScale s, double viewportHeight) =>
      math.min(s.rem(20.5), math.max(s.rem(15.5), viewportHeight * 0.37));

  /// Total bottom margin reserved for the video frame when the sheet is open.
  static double videoReservedBottom(EvScale s, double viewportHeight) =>
      bottomOffset(s) + resolveHeight(s, viewportHeight) + s.rem(0.875);

  @override
  State<EvPlayerBottomSheet> createState() => _EvPlayerBottomSheetState();
}

class _EvPlayerBottomSheetState extends State<EvPlayerBottomSheet> {
  final _tabsRowKey = GlobalKey();
  final _tabKeys = <String, GlobalKey>{
    'chapters': GlobalKey(),
    'cast': GlobalKey(),
  };
  final _castScroll = ScrollController();
  final _chapterScroll = ScrollController();

  double _indLeft = 0;
  double _indWidth = 0;
  bool _indMeasured = false;

  String get _tab => widget.activeTab == 'cast' ? 'cast' : 'chapters';

  @override
  void initState() {
    super.initState();
    _scheduleIndicatorMeasure();
  }

  @override
  void didUpdateWidget(EvPlayerBottomSheet old) {
    super.didUpdateWidget(old);
    if (old.activeTab != widget.activeTab ||
        old.open != widget.open ||
        old.snapshot.chapters.length != widget.snapshot.chapters.length ||
        old.people.length != widget.people.length) {
      _scheduleIndicatorMeasure();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleIndicatorMeasure();
  }

  @override
  void dispose() {
    _castScroll.dispose();
    _chapterScroll.dispose();
    super.dispose();
  }

  void _scheduleIndicatorMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final rowBox = _tabsRowKey.currentContext?.findRenderObject() as RenderBox?;
      final tabBox = _tabKeys[_tab]?.currentContext?.findRenderObject() as RenderBox?;
      if (rowBox == null || tabBox == null || !rowBox.hasSize || !tabBox.hasSize) return;
      final offset = tabBox.localToGlobal(Offset.zero, ancestor: rowBox);
      final nextLeft = offset.dx;
      final nextWidth = tabBox.size.width;
      if (!_indMeasured || (nextLeft - _indLeft).abs() > 0.5 || (nextWidth - _indWidth).abs() > 0.5) {
        setState(() {
          _indLeft = nextLeft;
          _indWidth = nextWidth;
          _indMeasured = true;
        });
      }
    });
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

  void _scrollCastBy(double delta) {
    if (!_castScroll.hasClients) return;
    final max = _castScroll.position.maxScrollExtent;
    final target = (_castScroll.offset + delta).clamp(0.0, max);
    _castScroll.animateTo(
      target,
      duration: const Duration(milliseconds: 360),
      curve: EvCurves.out,
    );
  }

  String _headerHint() {
    if (_tab == 'cast') {
      return widget.people.isNotEmpty ? '点击演职员浮层查看' : '';
    }
    return widget.snapshot.chapters.isNotEmpty ? '点击章节直接跳转' : '';
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final paper = t.isPaper;
    final sheetH = EvPlayerBottomSheet.resolveHeight(s, s.size.height);
    final radius = BorderRadius.circular(s.rem(paper ? 0.875 : 1.25));

    final bg = paper ? _kPaperBg : _kCinemaBg;
    final borderColor = paper ? _kPaperLine : _kCinemaBorder;
    final shadows = [
      BoxShadow(
        offset: Offset(0, s.rem(paper ? 0.875 : 1.0)),
        blurRadius: s.rem(paper ? 2.25 : 2.75),
        color: Color.fromRGBO(0, 0, 0, paper ? 0.25 : 0.52),
      ),
    ];

    return Positioned(
      left: s.gutter,
      right: s.gutter,
      bottom: EvPlayerBottomSheet.bottomOffset(s),
      height: sheetH,
      child: ExcludeFocus(
        excluding: !widget.open,
        child: IgnorePointer(
          ignoring: !widget.open,
          child: AnimatedOpacity(
            opacity: widget.open ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 350),
            curve: EvCurves.soft,
            child: AnimatedContainer(
              key: const Key('ev_player_bottom_sheet'),
              duration: const Duration(milliseconds: 640),
              curve: EvCurves.spring,
              transformAlignment: Alignment.bottomCenter,
              transform: widget.open
                  ? Matrix4.identity()
                  : (Matrix4.translationValues(0, sheetH + s.rem(4.5), 0)
                      ..multiply(Matrix4.diagonal3Values(0.975, 0.975, 1.0))),
              decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
              child: TickerMode(
                enabled: widget.open,
                child: ClipRRect(
                  borderRadius: radius,
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(
                      sigmaX: paper ? 28 : 42,
                      sigmaY: paper ? 28 : 42,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: radius,
                        border: Border.all(color: borderColor, width: 1),
                      ),
                      child: Stack(
                        children: [
                          if (!paper)
                            const Positioned(
                              left: 1,
                              right: 1,
                              top: 0,
                              height: 1,
                              child: IgnorePointer(child: ColoredBox(color: _kCinemaEdge)),
                            ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              s.rem(1.25),
                              0,
                              s.rem(1.25),
                              s.rem(0.9375),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildHeader(t, s, paper),
                                SizedBox(height: s.rem(0.75)),
                                Expanded(child: _buildBody(t, s, paper)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(EvTheme t, EvScale s, bool paper) {
    final line = paper ? _kPaperLine : _kCinemaLine;
    final ink = paper ? _kPaperInk : _kCinemaInk;
    final ink2 = paper ? _kPaperInk2 : _kCinemaInk2;
    final ink3 = paper ? _kPaperInk3 : _kCinemaInk3;
    final fill = paper ? _kPaperFill : _kCinemaFill;
    final fill2 = paper ? _kPaperFill2 : _kCinemaFill2;
    final hint = _headerHint();

    Widget tabBtn(String id, String label, int? count) {
      final active = _tab == id;
      return EvInteractive(
        key: Key('ev_sheet_tab_$id'),
        selected: active,
        label: label,
        onTap: () => widget.onSelectTab(id),
        builder: (_, hovered, focused) {
          final fg = active ? ink : (hovered ? ink2 : ink3);
          final style = paper
              ? t.serifStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: fg)
              : t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w600, color: fg);
          final badgeBg = active
              ? (paper ? const Color.fromRGBO(181, 83, 47, 0.12) : fill2)
              : fill;
          final badgeFg = active ? (paper ? _kPaperAccent : ink2) : ink3;
          return Container(
            key: _tabKeys[id],
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: s.rem(0.125)),
            decoration: focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(s.rem(0.375)),
                    border: Border.all(color: t.focusColor, width: 1.5),
                  )
                : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: s.rem(0.35),
              children: [
                Text(label, style: style),
                if (count != null && count > 0)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: EdgeInsets.symmetric(horizontal: s.rem(0.4), vertical: s.rem(0.0625)),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: t
                          .bodyStyle(s.rem(0.6875), fontWeight: FontWeight.w600, color: badgeFg)
                          .copyWith(fontFeatures: _kTabular),
                    ),
                  ),
              ],
            ),
          );
        },
      );
    }

    Widget railBtn(String keyId, String tip, EvIconData icon, VoidCallback onTap) {
      return EvInteractive(
        key: Key(keyId),
        label: tip,
        tooltip: tip,
        onTap: onTap,
        builder: (_, hov, foc) => AnimatedScale(
          scale: hov ? 1.08 : 1.0,
          duration: const Duration(milliseconds: 280),
          curve: EvCurves.spring,
          child: AnimatedContainer(
            duration: EvDurations.fast,
            width: s.rem(1.625),
            height: s.rem(1.625),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: hov ? fill2 : fill,
              border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
            ),
            child: EvIcon(icon, size: s.rem(0.8125), color: hov ? ink : ink2),
          ),
        ),
      );
    }

    return Container(
      height: s.rem(2.9375),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: line, width: 1))),
      child: Row(
        children: [
          Stack(
            key: _tabsRowKey,
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                height: s.rem(2.9375),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: s.rem(1.5),
                  children: [
                    tabBtn('chapters', '章节', widget.snapshot.chapters.length),
                    tabBtn('cast', '演职人员', widget.people.length),
                  ],
                ),
              ),
              if (_indMeasured && _indWidth > 0)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 480),
                  curve: EvCurves.spring,
                  left: _indLeft,
                  width: _indWidth,
                  bottom: -1,
                  height: 2.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: paper ? _kPaperAccent : _kCinemaInk,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: paper
                          ? const []
                          : const [BoxShadow(blurRadius: 10, color: Color.fromRGBO(255, 255, 255, 0.45))],
                    ),
                  ),
                ),
            ],
          ),
          const Spacer(),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: s.rem(0.5),
            children: [
              if (hint.isNotEmpty)
                Text(
                  hint,
                  key: const Key('ev_sheet_header_hint'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t
                      .bodyStyle(s.rem(0.75), color: ink3)
                      .copyWith(fontFeatures: _kTabular),
                ),
              if (_tab == 'cast' && widget.people.isNotEmpty) ...[
                railBtn('ev_sheet_cast_prev', '向左滚动', EvIcons.left, () => _scrollCastBy(-s.rem(18))),
                railBtn('ev_sheet_cast_next', '向右滚动', EvIcons.right, () => _scrollCastBy(s.rem(18))),
              ],
              EvInteractive(
                key: const Key('ev_sheet_close'),
                label: '收起',
                tooltip: '收起',
                onTap: widget.onClose,
                builder: (_, hov, foc) => AnimatedContainer(
                  duration: EvDurations.fast,
                  width: s.rem(1.75),
                  height: s.rem(1.75),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hov ? fill2 : evTransparent,
                    border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
                  ),
                  child: AnimatedRotation(
                    turns: hov ? 0.25 : 0.0,
                    duration: const Duration(milliseconds: 350),
                    curve: EvCurves.spring,
                    child: EvIcon(EvIcons.x, size: s.rem(0.875), color: hov ? ink : ink2),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBody(EvTheme t, EvScale s, bool paper) {
    final child = _tab == 'cast'
        ? _buildCastPane(t, s, paper)
        : _buildChaptersPane(t, s, paper);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: EvCurves.out,
      switchOutCurve: EvCurves.soft,
      transitionBuilder: (c, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.04), end: Offset.zero).animate(anim),
          child: c,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(_tab), child: child),
    );
  }

  Widget _buildChaptersPane(EvTheme t, EvScale s, bool paper) {
    final chapters = widget.snapshot.chapters;
    final ink3 = paper ? _kPaperInk3 : _kCinemaInk3;
    if (chapters.isEmpty) {
      return Center(
        key: const Key('ev_sheet_chapters_empty'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.chapters, size: s.rem(1.75), color: ink3, active: false),
            SizedBox(height: s.rem(0.5)),
            Text('当前影片没有章节信息', style: t.bodyStyle(s.font(0.875), color: ink3)),
          ],
        ),
      );
    }

    final activeIdx = EvChaptersTab.activeChapterIndex(chapters, widget.snapshot.position);
    final fallbackStill = _resolveFallbackStill();

    return LayoutBuilder(
      key: const Key('ev_sheet_pane_chapters'),
      builder: (_, constraints) {
        final availH = constraints.maxHeight > 0 ? constraints.maxHeight : s.rem(14.5);
        final thumbH = math.min(s.rem(8.5), math.max(s.rem(5.75), availH - s.rem(4.25)));
        final cardW = thumbH * 16 / 9;

        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: ListView.separated(
            controller: _chapterScroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: s.rem(0.25), vertical: s.rem(0.375)),
            itemCount: chapters.length,
            separatorBuilder: (_, _) => SizedBox(width: s.rem(0.875)),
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
                  paper: paper,
                  onTap: () => widget.onSeekChapter(ch),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildCastPane(EvTheme t, EvScale s, bool paper) {
    final people = widget.people;
    final ink3 = paper ? _kPaperInk3 : _kCinemaInk3;
    if (people.isEmpty) {
      return Center(
        key: const Key('ev_sheet_cast_empty'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.users, size: s.rem(1.75), color: ink3, active: false),
            SizedBox(height: s.rem(0.5)),
            Text(
              widget.loadingPeople ? '正在加载演职人员…' : '暂无演职人员信息',
              style: t.bodyStyle(s.font(0.875), color: ink3),
            ),
          ],
        ),
      );
    }

    final firstActorIdx = people.indexWhere(
      (p) => const {'actor', '主演', '演员'}.contains(p.role.trim().toLowerCase()),
    );

    return LayoutBuilder(
      key: const Key('ev_sheet_pane_cast'),
      builder: (_, constraints) {
        final availH = constraints.maxHeight > 0 ? constraints.maxHeight : s.rem(14.5);
        final portH = math.min(s.rem(9.75), math.max(s.rem(6.5), availH - s.rem(3.85)));
        final cardW = portH * 3 / 4;

        return ShaderMask(
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            stops: [0.0, 0.93, 1.0],
            colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
          ).createShader(rect),
          blendMode: BlendMode.dstIn,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: ListView.separated(
              controller: _castScroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(s.rem(0.25), s.rem(0.3), s.rem(2.0), s.rem(0.3)),
              itemCount: people.length,
              separatorBuilder: (_, _) => SizedBox(width: s.rem(0.75)),
              itemBuilder: (_, i) {
                final person = people[i];
                final roleLower = person.role.trim().toLowerCase();
                String? badge;
                if (roleLower == 'director' || roleLower == '导演') {
                  badge = '导演';
                } else if (roleLower == 'writer' || roleLower == '编剧') {
                  badge = '编剧';
                } else if (i == firstActorIdx) {
                  badge = '主演';
                }
                return Center(
                  child: _SheetCastCard(
                    key: Key('ev_sheet_cast_$i'),
                    index: i,
                    person: person,
                    roleBadge: badge,
                    width: cardW,
                    portraitHeight: portH,
                    paper: paper,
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

class _SheetChapterCard extends StatefulWidget {
  const _SheetChapterCard({
    super.key,
    required this.index,
    required this.chapter,
    required this.active,
    required this.width,
    required this.thumbHeight,
    required this.paper,
    this.fallbackStill,
    required this.onTap,
  });

  final int index;
  final ChapterMark chapter;
  final bool active, paper;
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
    final t = EvTheme.of(context), s = EvScale.of(context);
    final paper = widget.paper;
    final r = BorderRadius.circular(s.rem(paper ? 0.4375 : 0.625));
    final label = evFormatChapterLabel(widget.chapter.name, index: widget.index) ?? '第 ${widget.index + 1} 章';
    final timeStr = evFormatPlayerTime(widget.chapter.start);
    final hasThumb = widget.chapter.thumbnail != null && !_thumbFailed;
    final indexBadge = (widget.index + 1).toString().padLeft(2, '0');

    return EvInteractive(
      label: '$label · $timeStr',
      selected: widget.active,
      onTap: widget.onTap,
      builder: (_, hov, foc) {
        final hi = hov || foc || widget.active;
        final Matrix4 cardTransform = paper && hi
            ? Matrix4.translationValues(-2.0, -2.0, 0.0)
            : (!paper && hov ? Matrix4.translationValues(0.0, -2.0, 0.0) : Matrix4.identity());

        final BoxBorder border = paper
            ? Border.all(color: hi ? _kPaperInk : _kPaperLine, width: hi ? 1.5 : 1.0)
            : Border.all(
                color: widget.active
                    ? _kCinemaInk
                    : (foc ? t.focusColor : const Color.fromRGBO(255, 255, 255, 0.10)),
                width: widget.active ? 2.0 : (foc ? 1.5 : 1.0),
              );

        final shadows = paper && hi
            ? const [BoxShadow(offset: Offset(4, 4), color: _kPaperBrand)]
            : const <BoxShadow>[];

        return SizedBox(
          width: widget.width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 360),
                curve: EvCurves.spring,
                transform: cardTransform,
                width: widget.width,
                height: widget.thumbHeight,
                decoration: BoxDecoration(
                  color: paper ? _kPaperFill2 : const Color(0xFF18181D),
                  borderRadius: r,
                  border: border,
                  boxShadow: shadows,
                ),
                child: ClipRRect(
                  borderRadius: r,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasThumb)
                        AnimatedScale(
                          scale: hov ? 1.06 : 1.0,
                          duration: const Duration(milliseconds: 480),
                          curve: EvCurves.out,
                          child: Image(
                            key: ValueKey('ev_sheet_chapter_img_${widget.index}_${widget.chapter.thumbnail!.cacheKey}'),
                            image: widget.chapter.thumbnail!.image,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, _, _) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted && !_thumbFailed) setState(() => _thumbFailed = true);
                              });
                              return _buildBlurredFallback(t, s, paper, indexBadge);
                            },
                          ),
                        )
                      else
                        _buildBlurredFallback(t, s, paper, indexBadge),
                      Positioned(
                        right: s.rem(0.4),
                        bottom: s.rem(0.4),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(s.rem(0.3125)),
                          child: BackdropFilter(
                            filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: s.rem(0.4),
                                vertical: s.rem(0.125),
                              ),
                              color: const Color.fromRGBO(0, 0, 0, 0.64),
                              child: Text(
                                timeStr,
                                style: t
                                    .bodyStyle(
                                      s.rem(0.6875),
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFFFFFFFF),
                                    )
                                    .copyWith(fontFeatures: _kTabular),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: s.rem(0.4)),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyStyle(
                  s.rem(0.8125),
                  fontWeight: FontWeight.w600,
                  color: paper ? _kPaperInk : _kCinemaInk,
                ),
              ),
              Text(
                widget.active ? '正在播放' : '点击跳转',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyStyle(
                  s.rem(0.6875),
                  color: widget.active
                      ? (paper ? _kPaperAccent : _kCinemaInk2)
                      : (paper ? _kPaperInk3 : _kCinemaInk3),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBlurredFallback(EvTheme t, EvScale s, bool paper, String indexBadge) {
    final still = widget.fallbackStill;
    final hasStill = still != null && !_stillFailed;
    return Stack(
      key: Key('ev_sheet_chapter_fallback_${widget.index}'),
      fit: StackFit.expand,
      children: [
        if (hasStill)
          ClipRect(
            child: Transform.scale(
              scale: 1.16,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 11, sigmaY: 11),
                child: Opacity(
                  opacity: paper ? 0.28 : 0.45,
                  child: Image(
                    image: still.image,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.low,
                    errorBuilder: (_, _, _) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && !_stillFailed) setState(() => _stillFailed = true);
                      });
                      return _fallbackGradient(paper);
                    },
                  ),
                ),
              ),
            ),
          )
        else
          _fallbackGradient(paper),
        Center(
          child: Text(
            indexBadge,
            style: t
                .serifStyle(
                  s.rem(2.0),
                  fontWeight: FontWeight.w600,
                  color: paper ? _kPaperAccent : const Color.fromRGBO(255, 255, 255, 0.72),
                )
                .copyWith(fontFeatures: _kTabular),
          ),
        ),
      ],
    );
  }

  Widget _fallbackGradient(bool paper) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(-0.6, 0.8),
        radius: 1.25,
        colors: paper
            ? const [Color.fromRGBO(217, 119, 87, 0.24), Color(0xFFEBE8DF)]
            : const [Color.fromRGBO(160, 175, 210, 0.22), Color(0xFF1A1A21)],
      ),
    ),
  );
}

class _SheetCastCard extends StatefulWidget {
  const _SheetCastCard({
    super.key,
    required this.index,
    required this.person,
    this.roleBadge,
    required this.width,
    required this.portraitHeight,
    required this.paper,
    this.onTap,
  });

  final int index;
  final PersonCredit person;
  final String? roleBadge;
  final double width, portraitHeight;
  final bool paper;
  final VoidCallback? onTap;

  @override
  State<_SheetCastCard> createState() => _SheetCastCardState();
}

class _SheetCastCardState extends State<_SheetCastCard> {
  bool _imgFailed = false;

  @override
  void didUpdateWidget(_SheetCastCard old) {
    super.didUpdateWidget(old);
    if (old.person.avatar?.cacheKey != widget.person.avatar?.cacheKey) {
      _imgFailed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final paper = widget.paper;
    final p = widget.person;
    final r = BorderRadius.circular(s.rem(paper ? 0.4375 : 0.625));
    final hasPhoto = p.avatar != null && !_imgFailed;
    final initial = p.name.trim().isNotEmpty ? p.name.trim().substring(0, 1) : '?';
    final charName = p.character?.trim() ?? '';
    final sub = charName.isNotEmpty ? '饰 $charName' : evLocalizePersonRole(p.role);

    return EvInteractive(
      label: sub.isNotEmpty ? '${p.name}，$sub' : p.name,
      onTap: widget.onTap,
      builder: (_, hov, foc) {
        final hi = hov || foc;
        final Matrix4 portTransform = hi
            ? (paper
                ? Matrix4.translationValues(-3.0, -3.0, 0.0)
                : (Matrix4.translationValues(0.0, -3.0, 0.0)..multiply(Matrix4.diagonal3Values(1.03, 1.03, 1.0))))
            : Matrix4.identity();

        final border = paper
            ? Border.all(color: hi ? _kPaperInk : _kPaperLine, width: hi ? 1.5 : 1.0)
            : Border.all(
                color: hi ? const Color.fromRGBO(255, 255, 255, 0.72) : const Color.fromRGBO(255, 255, 255, 0.10),
                width: hi ? 1.5 : 1.0,
              );

        final shadows = paper
            ? (hi ? const [BoxShadow(offset: Offset(5, 5), color: _kPaperBrand)] : const <BoxShadow>[])
            : [
                BoxShadow(
                  offset: Offset(0, hi ? 12 : 6),
                  blurRadius: hi ? 26 : 18,
                  color: Color.fromRGBO(0, 0, 0, hi ? 0.48 : 0.32),
                ),
              ];

        return SizedBox(
          width: widget.width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                curve: EvCurves.spring,
                transformAlignment: Alignment.center,
                transform: portTransform,
                width: widget.width,
                height: widget.portraitHeight,
                decoration: BoxDecoration(
                  borderRadius: r,
                  border: border,
                  boxShadow: shadows,
                  color: paper ? _kPaperFill2 : _kCinemaFill2,
                ),
                child: ClipRRect(
                  borderRadius: r,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasPhoto)
                        AnimatedScale(
                          scale: !paper && hi ? 1.07 : 1.0,
                          duration: const Duration(milliseconds: 520),
                          curve: EvCurves.out,
                          child: Image(
                            key: ValueKey('ev_sheet_cast_img_${widget.index}_${p.avatar!.cacheKey}'),
                            image: p.avatar!.image,
                            fit: BoxFit.cover,
                            alignment: const Alignment(0, -0.6),
                            gaplessPlayback: true,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, _, _) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted && !_imgFailed) setState(() => _imgFailed = true);
                              });
                              return _monogram(t, s, paper, initial);
                            },
                          ),
                        )
                      else
                        _monogram(t, s, paper, initial),
                      if (!paper)
                        AnimatedOpacity(
                          opacity: hi ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 350),
                          curve: EvCurves.soft,
                          child: const IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  stops: [0.0, 0.5],
                                  colors: [Color.fromRGBO(255, 255, 255, 0.22), Color(0x00FFFFFF)],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (widget.roleBadge != null)
                        Positioned(
                          left: s.rem(0.375),
                          top: s.rem(0.375),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(s.rem(0.3125)),
                            child: BackdropFilter(
                              filter: ui.ImageFilter.blur(sigmaX: paper ? 0 : 10, sigmaY: paper ? 0 : 10),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.rem(0.375),
                                  vertical: s.rem(0.1),
                                ),
                                decoration: BoxDecoration(
                                  color: paper ? _kPaperInk : const Color.fromRGBO(12, 12, 15, 0.64),
                                  borderRadius: BorderRadius.circular(s.rem(0.3125)),
                                  border: paper
                                      ? null
                                      : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.14)),
                                ),
                                child: Text(
                                  widget.roleBadge!,
                                  style: t.bodyStyle(
                                    s.rem(0.625),
                                    fontWeight: FontWeight.w600,
                                    color: paper ? const Color(0xFFFAF9F5) : const Color.fromRGBO(255, 255, 255, 0.92),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: s.rem(0.4)),
              AnimatedContainer(
                duration: const Duration(milliseconds: 350),
                curve: EvCurves.spring,
                transform: paper && hi ? Matrix4.translationValues(-2.0, 0.0, 0.0) : Matrix4.identity(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t
                          .bodyStyle(
                            s.rem(0.78),
                            fontWeight: FontWeight.w600,
                            color: paper ? _kPaperInk : _kCinemaInk,
                          )
                          .copyWith(
                            decoration: paper && hi ? TextDecoration.underline : TextDecoration.none,
                            decorationColor: _kPaperBrand,
                            decorationThickness: 1.5,
                          ),
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyStyle(
                          s.rem(0.6875),
                          color: paper ? _kPaperInk3 : _kCinemaInk3,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _monogram(EvTheme t, EvScale s, bool paper, String initial) => DecoratedBox(
    key: Key('ev_sheet_cast_monogram_${widget.index}'),
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(-0.7, 0.9),
        radius: 1.3,
        colors: paper
            ? const [Color.fromRGBO(217, 119, 87, 0.24), Color(0xFFEBE8DF)]
            : const [Color.fromRGBO(160, 175, 210, 0.26), Color.fromRGBO(255, 255, 255, 0.06)],
      ),
    ),
    child: Center(
      child: Text(
        initial,
        style: t.serifStyle(
          s.rem(2.0),
          fontWeight: FontWeight.w500,
          color: paper ? _kPaperAccent : _kCinemaInk3,
        ),
      ),
    ),
  );
}
