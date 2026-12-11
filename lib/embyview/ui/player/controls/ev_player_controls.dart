import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_popovers.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_scrub_bar.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

const _kClear = Color(0x00000000);
const _kOnVideoInk = Color(0xFFF5F5F7);
const _kTabular = [FontFeature.tabularFigures()];
const _kMs180 = Duration(milliseconds: 180);
const _kMs300 = Duration(milliseconds: 300);
const _kMs350 = Duration(milliseconds: 350);
const _kMs400 = Duration(milliseconds: 400);
const _kEaseOut = Cubic(0.2, 0.8, 0.2, 1.0);

/// Unified single-row player OSD control bar (A4-2):
/// - Top-left: Back button + Title logo (fallback text title; fades out when paused / info card open).
/// - Left-center (desktop only, fades out when paused): Floating lock button.
/// - Bottom: Episode meta line (episodes only: `S1E9 · 集名`), learning capsule (retained until A4-3),
///   full-width scrub bar with chapter ticks + hold-seek thumbnail preview, and a single flat row of
///   [EvPlayerBarButton] controls driven by [PlayerBarButtons].
class EvPlayerControls extends StatefulWidget {
  const EvPlayerControls({
    super.key,
    required this.snapshot,
    this.art,
    this.aiRun,
    this.flashAuroraTip = false,
    required this.visible,
    required this.panelOpen,
    this.sheetOpen = false,
    this.activePanelTab,
    this.activeSheetTab,
    this.activePopover,
    this.hasEpisodes = false,
    this.hasPeople = false,
    this.isAnime = false,
    this.pauseCardVisible = false,
    this.infoOpen = false,
    this.screenLocked = false,
    this.barButtons,
    this.barFocus = PlayerBarFocus.hidden,
    this.focusedButtonIndex = 0,
    this.moreExpanded = false,
    this.previewPosition,
    this.scrubFocusNode,
    this.buttonFocusNodes = const {},
    this.buttonKeys = const {},
    this.onActivateButton,
    this.onToggleLock,
    this.onToggleInfo,
    this.onToggleSheetTab,
    this.onTogglePopover,
    this.learningController,
    this.shortcuts = const ShortcutBindings.defaults(),
    this.onToggleLearning,
    this.vocabCount = 0,
    this.onOpenVocab,
    this.forcedScrubHoverFraction,
    this.clock = DateTime.now,
    this.onBack,
    this.onTogglePlay,
    required this.onSeek,
    this.onSetVolume,
    this.onToggleMute,
    this.onSetPlaybackSpeed,
    this.onPlayNext,
    this.onOpenPanelTab,
    this.onToggleAnime4k,
    this.onTogglePip,
    this.onToggleFullscreen,
    this.onThumbnailAt,
    this.onScrubHoverChanged,
    this.onScrubbingChanged,
    this.onBottomBarHoverChanged,
    this.onBackdropTap,
  });

  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final AiRun? aiRun;
  final bool flashAuroraTip, visible, panelOpen, sheetOpen, hasEpisodes, hasPeople, isAnime;
  final bool pauseCardVisible, infoOpen, screenLocked;
  final PlayerBarButtons? barButtons;
  final PlayerBarFocus barFocus;
  final int focusedButtonIndex;
  final bool moreExpanded;
  final Duration? previewPosition;
  final FocusNode? scrubFocusNode;
  final Map<PlayerBarButtonId, FocusNode> buttonFocusNodes;
  final Map<PlayerBarButtonId, GlobalKey> buttonKeys;
  final ValueChanged<int>? onActivateButton;
  final EvPlayerPopoverKind? activePopover;
  final VoidCallback? onToggleLock, onToggleInfo;
  final ValueChanged<String>? onToggleSheetTab;
  final ValueChanged<EvPlayerPopoverKind>? onTogglePopover;
  final LearningLogic? learningController;
  final ShortcutBindings shortcuts;
  final VoidCallback? onToggleLearning;
  final int vocabCount;
  final VoidCallback? onOpenVocab;
  final String? activePanelTab, activeSheetTab;
  final double? forcedScrubHoverFraction;
  final DateTime Function() clock;
  final VoidCallback? onBack, onTogglePlay, onToggleMute, onPlayNext;
  final VoidCallback? onToggleAnime4k, onTogglePip, onToggleFullscreen, onBackdropTap;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double>? onSetVolume, onSetPlaybackSpeed;
  final ValueChanged<String>? onOpenPanelTab;
  final Future<ThumbnailFrame?> Function(Duration position)? onThumbnailAt;
  final ValueChanged<bool>? onScrubHoverChanged, onScrubbingChanged, onBottomBarHoverChanged;

  /// Canonical widget key for each [PlayerBarButtonId].
  static Key keyForButton(PlayerBarButtonId id) => switch (id) {
    PlayerBarButtonId.playPause => const Key('ev_player_play_pause'),
    PlayerBarButtonId.nextEpisode => const Key('ev_player_next'),
    PlayerBarButtonId.information => const Key('ev_player_info'),
    PlayerBarButtonId.episodes => const Key('ev_player_episodes'),
    PlayerBarButtonId.chapters => const Key('ev_player_chapters'),
    PlayerBarButtonId.people => const Key('ev_player_cast'),
    PlayerBarButtonId.more => const Key('ev_player_more'),
    PlayerBarButtonId.learning => const Key('ev_player_learning'),
    PlayerBarButtonId.anime4k => const Key('ev_player_a4k'),
    PlayerBarButtonId.speed => const Key('ev_player_speed'),
    PlayerBarButtonId.subtitles => const Key('ev_player_tab_subs'),
    PlayerBarButtonId.audio => const Key('ev_player_tab_audio'),
    PlayerBarButtonId.volume => const Key('ev_player_mute'),
    PlayerBarButtonId.pictureInPicture => const Key('ev_player_pip'),
    PlayerBarButtonId.fullscreen => const Key('ev_player_fullscreen'),
  };

  @override
  State<EvPlayerControls> createState() => _EvPlayerControlsState();
}

class _EvPlayerControlsState extends State<EvPlayerControls> {
  bool _volDrag = false;
  bool _logoFailed = false;
  bool get _a4kActive => widget.snapshot.anime4k.state == Anime4kState.active;

  @override
  void didUpdateWidget(EvPlayerControls old) {
    super.didUpdateWidget(old);
    final oldLogo = old.art?.logo ?? old.snapshot.item?.art.logo;
    final newLogo = widget.art?.logo ?? widget.snapshot.item?.art.logo;
    if (oldLogo?.cacheKey != newLogo?.cacheKey) {
      _logoFailed = false;
    }
  }

  PlayerBarButtons _resolveButtons(EvScale s, bool isLearning) {
    if (widget.barButtons != null) return widget.barButtons!;
    final snap = widget.snapshot;
    final item = snap.item;
    final isEp =
        widget.hasEpisodes ||
        item?.kind == MediaKind.episode ||
        (item?.episodeNumber ?? snap.target.episodeNumber) != null;
    final kind = isEp ? MediaKind.episode : (item?.kind ?? MediaKind.movie);
    return playerBarButtons(
      kind: kind,
      hasNextEpisode: snap.nextEpisode != null,
      hasChapters: snap.chapters.isNotEmpty,
      hasPeople: widget.hasPeople,
      isAnime: widget.isAnime,
      anime4kAvailable: snap.anime4k.supported || snap.anime4k.state != Anime4kState.unsupported,
      size: s.isBig ? PlayerBarSize.large : PlayerBarSize.desktop,
      learningMode: isLearning,
    );
  }

  String? _compactSeasonEpisode(PlaybackSnapshot snap) =>
      evFormatSeasonEpisodeCode(snap.item, snap.target);

  String? _episodeMetaLine(PlaybackSnapshot snap) =>
      evFormatPauseEpisodeTitle(snap.item, snap.target);

  Widget _vsep(EvScale s) => Container(
    width: 1,
    height: s.rem(1.5),
    margin: EdgeInsets.symmetric(horizontal: s.rem(0.5)),
    color: const Color.fromRGBO(255, 255, 255, 0.22),
  );

  Widget _volumeBar(EvScale s, double vol) {
    void emit(double dx, double w) {
      if (w > 0) widget.onSetVolume?.call((dx / w).clamp(0.0, 1.0));
    }

    return Padding(
      padding: EdgeInsets.only(left: s.rem(0.25), right: s.rem(0.5)),
      child: SizedBox(
        width: s.rem(5.0),
        height: s.rem(2.4),
        child: LayoutBuilder(
          builder: (_, c) {
            final cw = c.maxWidth;
            if (cw <= 1) return const SizedBox.shrink();
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: const Key('ev_player_volume_slider'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => emit(d.localPosition.dx, cw),
                onHorizontalDragStart: (d) {
                  setState(() => _volDrag = true);
                  emit(d.localPosition.dx, cw);
                },
                onHorizontalDragUpdate: (d) => emit(d.localPosition.dx, cw),
                onHorizontalDragEnd: (_) => setState(() => _volDrag = false),
                onHorizontalDragCancel: () => setState(() => _volDrag = false),
                child: Center(
                  child: AnimatedContainer(
                    duration: _kMs180,
                    width: cw,
                    height: _volDrag ? s.rem(0.375) : s.rem(0.25),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: const Color.fromRGBO(255, 255, 255, 0.25),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: FractionallySizedBox(
                      widthFactor: vol.clamp(0.0, 1.0),
                      heightFactor: 1.0,
                      child: const SizedBox.expand(
                        child: ColoredBox(color: Color(0xFFFFFFFF)),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _topBar(EvTheme t, EvScale s, EvPanelPalette pal) {
    final snap = widget.snapshot;
    final item = snap.item;
    final logo = widget.art?.logo ?? item?.art.logo;
    final isEp =
        item?.kind == MediaKind.episode ||
        (item?.episodeNumber ?? snap.target.episodeNumber) != null;
    final mainTitle = isEp
        ? (item?.seriesName?.trim().isNotEmpty == true
              ? item!.seriesName!.trim()
              : (item?.title.trim() ?? ''))
        : (item?.title.trim() ?? '');
    final leftPad = s.isBig
        ? s.rem(1.5)
        : (snap.fullscreen ? s.rem(1.5) : s.rem(5.75));
    final hideTitle = widget.pauseCardVisible || widget.infoOpen;

    return AnimatedPositioned(
      duration: _kMs350,
      curve: _kEaseOut,
      left: 0,
      right: widget.panelOpen ? s.rem(s.isBig ? 23.0 : 29.0) : 0,
      top: 0,
      child: AnimatedContainer(
        duration: _kMs350,
        curve: _kEaseOut,
        transform: Matrix4.translationValues(
          0,
          widget.visible ? 0 : -s.rem(0.6),
          0,
        ),
        padding: EdgeInsets.fromLTRB(leftPad, s.rem(1.25), s.rem(1.5), 0),
        child: Row(
          children: [
            _RoundBtn(
              key: const Key('ev_player_back'),
              size: s.rem(2.75),
              icon: EvIcons.left,
              iconSize: s.rem(1.25),
              label: '返回详情',
              tooltip: s.isBig ? null : '返回详情 · Esc',
              preferBelow: true,
              onTap: widget.onBack,
            ),
            SizedBox(width: s.rem(1.0)),
            Flexible(
              child: AnimatedOpacity(
                key: const Key('ev_player_top_brand_opacity'),
                opacity: hideTitle ? 0.0 : 1.0,
                duration: _kMs400,
                curve: EvCurves.soft,
                child: logo != null && !_logoFailed
                    ? ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: s.rem(s.isBig ? 2.25 : 2.75),
                          maxWidth: s.rem(14.0),
                        ),
                        child: Image(
                          key: const Key('ev_player_top_logo'),
                          image: logo.image,
                          fit: BoxFit.contain,
                          alignment: Alignment.centerLeft,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.medium,
                          errorBuilder: (_, _, _) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted && !_logoFailed) {
                                setState(() => _logoFailed = true);
                              }
                            });
                            return const SizedBox.shrink();
                          },
                        ),
                      )
                    : mainTitle.isNotEmpty
                    ? Text(
                        mainTitle,
                        key: const Key('ev_player_top_title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t
                            .displayStyle(s.font(1.25), color: _kOnVideoInk)
                            .copyWith(
                              fontWeight: FontWeight.w700,
                              shadows: const [
                                Shadow(
                                  offset: Offset(0, 2),
                                  blurRadius: 10,
                                  color: Color(0x80000000),
                                ),
                              ],
                            ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lockFloatingButton(EvScale s, ShortcutBindings sc) {
    if (s.isBig || widget.panelOpen || widget.onToggleLock == null) {
      return const SizedBox.shrink();
    }
    final showLock =
        widget.visible &&
        !widget.screenLocked &&
        !widget.pauseCardVisible &&
        !widget.infoOpen;
    return Positioned(
      left: s.rem(1.5),
      top: 0,
      bottom: 0,
      child: Center(
        child: IgnorePointer(
          ignoring: !showLock,
          child: AnimatedOpacity(
            key: const Key('ev_player_lock_opacity'),
            opacity: showLock ? 1.0 : 0.0,
            duration: _kMs300,
            curve: EvCurves.soft,
            child: _RoundBtn(
              key: const Key('ev_player_lock'),
              size: s.rem(3.0),
              icon: EvIcons.lock,
              iconSize: s.rem(1.375),
              label: '锁定画面',
              tooltip: sc.tooltipDotKey('锁定画面', ShortcutAction.toggleScreenLock),
              onTap: widget.onToggleLock,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLearningCapsule(
    EvTheme t,
    EvScale s,
    EvPanelPalette pal,
    LearningLogic ctrl,
    ShortcutBindings sc,
  ) {
    final st = ctrl.state;
    final maskSecondary = switch (st.maskMode) {
      LearningMaskMode.bilingual => null,
      LearningMaskMode.foreignOnly => '译文',
      LearningMaskMode.blind => '盲听',
    };
    return _SurfacePill(
      key: const Key('ev_player_learning_capsule'),
      height: s.rem(2.875),
      padding: EdgeInsets.symmetric(horizontal: s.rem(0.35)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: s.rem(0.12),
        children: [
          _CapsuleChip(
            key: const Key('ev_learn_osd_autopause'),
            label: '句末自动暂停',
            tooltip: s.isBig
                ? null
                : sc.tooltipDotKey('句末自动暂停', ShortcutAction.learningAutoPause),
            icon: EvIcons.endpause,
            text: '句末停',
            active: st.autoPause,
            onTap: ctrl.toggleAutoPause,
          ),
          _CapsuleChip(
            key: const Key('ev_learn_osd_mask'),
            label: '字幕遮罩',
            tooltip: s.isBig
                ? null
                : sc.tooltipDotKey('字幕遮罩', ShortcutAction.learningCycleMask),
            icon: EvIcons.mask,
            text: '遮罩',
            text2: maskSecondary,
            active: st.maskMode != LearningMaskMode.bilingual,
            onTap: ctrl.cycleMaskMode,
          ),
          _CapsuleChip(
            key: const Key('ev_learn_osd_peek'),
            label: '偷看译文',
            tooltip: s.isBig
                ? null
                : sc.tooltipDotKey('偷看译文', ShortcutAction.learningPeek),
            icon: EvIcons.eye,
            text: '偷看',
            active: st.peeking,
            onTap: () {
              if (st.maskMode == LearningMaskMode.bilingual) {
                ctrl.beginPeek();
              } else {
                ctrl.togglePeeking();
              }
            },
          ),
          Container(
            width: 1,
            height: s.rem(1.375),
            margin: EdgeInsets.symmetric(horizontal: s.rem(0.25)),
            color: pal.line,
          ),
          _CapsuleChip(
            key: const Key('ev_learn_osd_vocab'),
            label: '生词本 ${widget.vocabCount}',
            tooltip: s.isBig ? null : '生词本',
            icon: EvIcons.book,
            text: '${widget.vocabCount}',
            tabular: true,
            onTap: widget.onOpenVocab,
          ),
        ],
      ),
    );
  }

  void _fallbackActivate(PlayerBarButton button, bool isLearning) {
    final snap = widget.snapshot;
    switch (button.id) {
      case PlayerBarButtonId.playPause:
        widget.onTogglePlay?.call();
      case PlayerBarButtonId.nextEpisode:
        widget.onPlayNext?.call();
      case PlayerBarButtonId.information:
        widget.onToggleInfo?.call();
      case PlayerBarButtonId.episodes:
        widget.onToggleSheetTab?.call('episodes');
      case PlayerBarButtonId.chapters:
        widget.onToggleSheetTab?.call('chapters');
      case PlayerBarButtonId.people:
        widget.onToggleSheetTab?.call('cast');
      case PlayerBarButtonId.more:
        break;
      case PlayerBarButtonId.learning:
        if (isLearning && widget.onTogglePopover != null) {
          widget.onTogglePopover!(EvPlayerPopoverKind.learn);
        } else {
          (widget.onToggleLearning ??
              () => widget.learningController?.toggleEnabled())();
        }
      case PlayerBarButtonId.anime4k:
        widget.onToggleAnime4k?.call();
      case PlayerBarButtonId.speed:
        if (widget.onTogglePopover != null) {
          widget.onTogglePopover!(EvPlayerPopoverKind.speed);
        } else if (widget.onSetPlaybackSpeed != null) {
          widget.onSetPlaybackSpeed!(evNextPlaybackSpeed(snap.playbackSpeed));
        }
      case PlayerBarButtonId.subtitles:
        if (widget.onTogglePopover != null) {
          widget.onTogglePopover!(EvPlayerPopoverKind.subs);
        } else {
          widget.onOpenPanelTab?.call('subs');
        }
      case PlayerBarButtonId.audio:
        if (widget.onTogglePopover != null) {
          widget.onTogglePopover!(EvPlayerPopoverKind.audio);
        } else {
          widget.onOpenPanelTab?.call('audio');
        }
      case PlayerBarButtonId.volume:
        widget.onToggleMute?.call();
      case PlayerBarButtonId.pictureInPicture:
        widget.onTogglePip?.call();
      case PlayerBarButtonId.fullscreen:
        widget.onToggleFullscreen?.call();
    }
  }

  Widget _buildBarButton({
    required PlayerBarButton button,
    required int flatIndex,
    required EvScale s,
    required bool isLearning,
    required String? epCode,
    required ({int index, String code, String title})? chInfo,
    required String speedLabel,
    required String subLabel,
    required String audioLabel,
  }) {
    final snap = widget.snapshot;
    final sc = widget.shortcuts;
    final playing = snap.phase == PlaybackPhase.playing;
    final isFocused =
        widget.barFocus == PlayerBarFocus.buttons &&
        widget.focusedButtonIndex == flatIndex;
    final focusNode = widget.buttonFocusNodes[button.id];
    final anchorKey = widget.buttonKeys[button.id];

    VoidCallback? onPressed() => widget.onActivateButton != null
        ? () => widget.onActivateButton!(flatIndex)
        : () => _fallbackActivate(button, isLearning);

    final EvIconData icon;
    String? label;
    String semanticLabel;
    String? tooltip;
    var active = false;
    var primary = false;
    var highlighted = false;

    switch (button.id) {
      case PlayerBarButtonId.playPause:
        icon = playing ? EvIcons.pause : EvIcons.play;
        semanticLabel = playing ? '暂停' : '播放';
        tooltip = sc.tooltipDotKey('播放 / 暂停', ShortcutAction.playPause);
        primary = true;
      case PlayerBarButtonId.nextEpisode:
        icon = EvIcons.next;
        semanticLabel = '下一集';
        tooltip = sc.tooltipDotKey('下一集', ShortcutAction.nextEpisode);
      case PlayerBarButtonId.information:
        icon = EvIcons.info;
        semanticLabel = '影片信息';
        tooltip = '信息 · I';
        active = widget.infoOpen;
      case PlayerBarButtonId.episodes:
        icon = EvIcons.eps;
        label = button.showLabel ? epCode : null;
        semanticLabel = '选集';
        tooltip = '选集';
        highlighted = widget.sheetOpen && widget.activeSheetTab == 'episodes';
      case PlayerBarButtonId.chapters:
        icon = EvIcons.chapters;
        label = button.showLabel && chInfo != null
            ? '${chInfo.index + 1}/${snap.chapters.length}'
            : null;
        semanticLabel = '章节';
        tooltip = chInfo != null ? '章节 · ${chInfo.title}' : '章节';
        highlighted = widget.sheetOpen && widget.activeSheetTab == 'chapters';
      case PlayerBarButtonId.people:
        icon = EvIcons.users;
        semanticLabel = '人物';
        tooltip = '人物';
        highlighted = widget.sheetOpen && widget.activeSheetTab == 'cast';
      case PlayerBarButtonId.more:
        icon = EvIcons.more;
        semanticLabel = '更多';
        tooltip = '选集、章节、人物';
      case PlayerBarButtonId.learning:
        icon = EvIcons.learn;
        semanticLabel = '外语学习';
        tooltip = sc.tooltipDotKey(
          isLearning ? '学习菜单' : '外语学习',
          ShortcutAction.toggleLearningMode,
        );
        active = isLearning && widget.activePopover != EvPlayerPopoverKind.learn;
        highlighted = widget.activePopover == EvPlayerPopoverKind.learn;
      case PlayerBarButtonId.anime4k:
        icon = EvIcons.a4k;
        semanticLabel = 'Anime4K 画质增强';
        tooltip = _a4kActive ? 'Anime4K 已开' : 'Anime4K';
        active = _a4kActive;
      case PlayerBarButtonId.speed:
        icon = EvIcons.slowSpeed;
        label = button.showLabel ? speedLabel : null;
        semanticLabel = '播放倍速 $speedLabel';
        tooltip = '倍速';
        active = (snap.playbackSpeed - 1.0).abs() > 0.01;
        highlighted = widget.activePopover == EvPlayerPopoverKind.speed;
      case PlayerBarButtonId.subtitles:
        icon = EvIcons.cc;
        label = button.showLabel ? subLabel : null;
        semanticLabel = '字幕 $subLabel';
        tooltip = sc.tooltipDotKey('字幕', ShortcutAction.toggleSubtitleMenu);
        highlighted =
            widget.activePopover == EvPlayerPopoverKind.subs ||
            (widget.panelOpen && widget.activePanelTab == 'subs');
      case PlayerBarButtonId.audio:
        icon = EvIcons.audio;
        label = button.showLabel ? audioLabel : null;
        semanticLabel = '音轨 $audioLabel';
        tooltip = sc.tooltipDotKey('音轨', ShortcutAction.toggleAudioMenu);
        highlighted =
            widget.activePopover == EvPlayerPopoverKind.audio ||
            (widget.panelOpen && widget.activePanelTab == 'audio');
      case PlayerBarButtonId.volume:
        icon = snap.muted || snap.volume <= 0 ? EvIcons.mute : EvIcons.vol;
        semanticLabel = snap.muted ? '取消静音' : '静音';
        tooltip = sc.tooltipDotKey(
          snap.muted ? '取消静音' : '静音',
          ShortcutAction.toggleMute,
        );
      case PlayerBarButtonId.pictureInPicture:
        icon = EvIcons.pip;
        semanticLabel = '画中画';
        tooltip = '画中画';
        active = snap.pictureInPicture;
      case PlayerBarButtonId.fullscreen:
        icon = EvIcons.full;
        semanticLabel = snap.fullscreen ? '退出全屏' : '全屏';
        tooltip = sc.tooltipDotKey(
          snap.fullscreen ? '退出全屏' : '全屏',
          ShortcutAction.toggleFullscreen,
        );
        active = snap.fullscreen;
    }

    final btn = EvPlayerBarButton(
      key: EvPlayerControls.keyForButton(button.id),
      icon: icon,
      label: label,
      active: active,
      primary: primary,
      highlighted: highlighted,
      tooltip: s.isBig ? null : tooltip,
      semanticLabel: semanticLabel,
      focusNode: focusNode,
      previewFocused: isFocused,
      onPressed: onPressed(),
    );

    return anchorKey != null ? KeyedSubtree(key: anchorKey, child: btn) : btn;
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final snap = widget.snapshot;
    final ctrl = widget.learningController;
    final learnState = ctrl?.state;
    final isLearning = learnState?.enabled == true;
    final sc = widget.shortcuts;

    final buttons = _resolveButtons(s, isLearning);
    final leftVisible = [
      for (final b in buttons.left)
        if (b.id == PlayerBarButtonId.more && widget.moreExpanded)
          ...buttons.folded
        else
          b,
    ];
    final rightVisible = buttons.right;

    final epCode = _compactSeasonEpisode(snap);
    final epMeta = _episodeMetaLine(snap);
    final chInfo = evActiveChapterInfo(snap.chapters, snap.position);
    final subLabel = evFormatSubtitleChipLabel(snap);
    final audioLabel = evFormatAudioChipLabel(snap);
    final speedLabel = evFormatPlaybackSpeed(snap.playbackSpeed);

    final pgx = s.isBig ? s.rem(5.75) : s.rem(3.0);
    final bottomLeft = widget.panelOpen ? s.rem(2.0) : pgx;
    final bottomRight = widget.panelOpen
        ? s.rem(s.isBig ? 24.0 : 31.0)
        : pgx;
    final previewOnly = !widget.visible && widget.previewPosition != null;
    final showBottom = widget.visible || previewOnly;
    final hideMeta = widget.pauseCardVisible || widget.infoOpen;

    var flatIdx = 0;
    final leftChildren = <Widget>[];
    for (var i = 0; i < leftVisible.length; i++) {
      final b = leftVisible[i];
      if (b.id == PlayerBarButtonId.information && i > 0) {
        leftChildren.add(_vsep(s));
      }
      leftChildren.add(
        _buildBarButton(
          button: b,
          flatIndex: flatIdx++,
          s: s,
          isLearning: isLearning,
          epCode: epCode,
          chInfo: chInfo,
          speedLabel: speedLabel,
          subLabel: subLabel,
          audioLabel: audioLabel,
        ),
      );
      if (i < leftVisible.length - 1 &&
          leftVisible[i + 1].id != PlayerBarButtonId.information) {
        leftChildren.add(SizedBox(width: s.rem(0.25)));
      }
    }

    final rightChildren = <Widget>[];
    for (var i = 0; i < rightVisible.length; i++) {
      final b = rightVisible[i];
      if (b.id == PlayerBarButtonId.volume && i > 0) {
        rightChildren.add(_vsep(s));
      }
      rightChildren.add(
        _buildBarButton(
          button: b,
          flatIndex: flatIdx++,
          s: s,
          isLearning: isLearning,
          epCode: epCode,
          chInfo: chInfo,
          speedLabel: speedLabel,
          subLabel: subLabel,
          audioLabel: audioLabel,
        ),
      );
      if (b.id == PlayerBarButtonId.volume && !s.isBig) {
        rightChildren.add(_volumeBar(s, snap.muted ? 0.0 : snap.volume));
      }
      if (i < rightVisible.length - 1 &&
          rightVisible[i + 1].id != PlayerBarButtonId.volume) {
        rightChildren.add(SizedBox(width: s.rem(0.25)));
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: !widget.visible,
          child: AnimatedOpacity(
            opacity: widget.visible ? 1.0 : 0.0,
            duration: _kMs350,
            curve: Curves.ease,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    key: const Key('ev_player_osd_backdrop'),
                    behavior: HitTestBehavior.translucent,
                    onTap: widget.onBackdropTap,
                    child: AnimatedOpacity(
                      opacity: (widget.panelOpen || widget.sheetOpen)
                          ? 0.55
                          : 1.0,
                      duration: _kMs350,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            height: s.rem(10.0),
                            child: const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0x99000000), _kClear],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: s.rem(22.0),
                            child: const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  stops: [0.0, 0.5, 1.0],
                                  colors: [
                                    Color(0xC7000000),
                                    Color(0x59000000),
                                    _kClear,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                _topBar(t, s, pal),
                _lockFloatingButton(s, sc),
              ],
            ),
          ),
        ),
        AnimatedPositioned(
          duration: _kMs350,
          curve: _kEaseOut,
          left: bottomLeft,
          right: bottomRight,
          bottom: s.rem(1.75),
          child: IgnorePointer(
            ignoring: !widget.visible,
            child: AnimatedOpacity(
              opacity: showBottom ? 1.0 : 0.0,
              duration: _kMs350,
              curve: Curves.ease,
              child: MouseRegion(
                onEnter: (_) => widget.onBottomBarHoverChanged?.call(true),
                onExit: (_) => widget.onBottomBarHoverChanged?.call(false),
                child: AnimatedContainer(
                  duration: _kMs350,
                  curve: _kEaseOut,
                  transform: Matrix4.translationValues(
                    0,
                    showBottom ? 0 : s.rem(0.8),
                    0,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.visible && isLearning && ctrl != null) ...[
                        Align(
                          alignment: Alignment.centerRight,
                          child: _buildLearningCapsule(t, s, pal, ctrl, sc),
                        ),
                        SizedBox(height: s.rem(0.5)),
                      ],
                      if (widget.visible && epMeta != null)
                        AnimatedOpacity(
                          opacity: hideMeta ? 0.0 : 1.0,
                          duration: _kMs300,
                          curve: EvCurves.soft,
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: s.rem(0.125),
                              bottom: s.rem(0.875),
                            ),
                            child: Text(
                              epMeta,
                              key: const Key('ev_player_episode_meta'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodyStyle(
                                s.isBig ? s.font(0.875) : s.font(1.0),
                                fontWeight: FontWeight.w500,
                                color: const Color.fromRGBO(255, 255, 255, 0.72),
                              ),
                            ),
                          ),
                        ),
                      EvPlayerScrubBar(
                        position: snap.position,
                        duration: snap.duration,
                        bufferedUntil: snap.bufferedUntil,
                        chapters: snap.chapters,
                        aiRun: widget.aiRun,
                        loopRange: learnState?.loopRange,
                        flashAuroraTip: widget.flashAuroraTip,
                        visible: showBottom,
                        generation: snap.generation,
                        focused: widget.barFocus == PlayerBarFocus.progress,
                        focusNode: widget.scrubFocusNode,
                        previewPosition: widget.previewPosition,
                        onThumbnailAt: widget.onThumbnailAt,
                        onSeek: widget.onSeek,
                        onHoverChanged: widget.onScrubHoverChanged,
                        onScrubbingChanged: widget.onScrubbingChanged,
                        forcedHoverFraction: widget.forcedScrubHoverFraction,
                        clock: widget.clock,
                      ),
                      if (widget.visible) ...[
                        SizedBox(height: s.rem(0.875)),
                        LayoutBuilder(
                          builder: (_, constraints) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.center,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: constraints.maxWidth,
                              ),
                              child: Row(
                                key: const Key('ev_player_button_row'),
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: leftChildren,
                                  ),
                                  SizedBox(width: s.rem(1.0)),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: rightChildren,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundBtn extends StatefulWidget {
  const _RoundBtn({
    super.key,
    required this.size,
    required this.icon,
    required this.iconSize,
    required this.label,
    this.tooltip,
    this.preferBelow = false,
    required this.onTap,
  });

  final double size, iconSize;
  final EvIconData icon;
  final String label;
  final String? tooltip;
  final bool preferBelow;
  final VoidCallback? onTap;

  @override
  State<_RoundBtn> createState() => _RoundBtnState();
}

class _RoundBtnState extends State<_RoundBtn> {
  bool _hov = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(EvTheme.of(context));
    final tip = widget.tooltip;
    final bg = s.isBig
        ? (_hov ? const Color(0xF52A2A32) : const Color(0xF21A1A1F))
        : (_hov ? pal.glassHoverBg : pal.glassBg);

    Widget pill = AnimatedContainer(
      duration: _kMs180,
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(color: pal.glassBorder),
        boxShadow: pal.softShadow(s),
      ),
      child: Center(
        child: EvIcon(
          widget.icon,
          size: widget.iconSize,
          color: pal.ink,
          forcePaper: false,
        ),
      ),
    );
    if (!s.isBig) {
      pill = ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: pal.blurSigma,
            sigmaY: pal.blurSigma,
          ),
          child: pill,
        ),
      );
    }

    Widget child = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hov = true),
      onExit: (_) => setState(() {
        _hov = false;
        _down = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.94 : (_hov ? 1.05 : 1.0),
          duration: _kMs300,
          curve: EvCurves.spring,
          child: pill,
        ),
      ),
    );
    if (tip != null && tip.isNotEmpty && Overlay.maybeOf(context) != null) {
      child = Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 350),
        preferBelow: widget.preferBelow,
        verticalOffset: s.rem(1.85),
        child: child,
      );
    }
    return Semantics(button: true, label: widget.label, child: child);
  }
}

class _SurfacePill extends StatelessWidget {
  const _SurfacePill({
    super.key,
    this.height,
    this.padding,
    required this.child,
  });

  final double? height;
  final EdgeInsetsGeometry? padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(EvTheme.of(context));
    final r = BorderRadius.circular(999);
    final inner = Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: s.isBig ? const Color(0xF51A1A1F) : pal.glassBg,
        borderRadius: r,
        border: Border.all(color: pal.glassBorder),
      ),
      child: child,
    );
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: pal.softShadow(s),
      ),
      child: s.isBig
          ? inner
          : ClipRRect(
              borderRadius: r,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: pal.blurSigma,
                  sigmaY: pal.blurSigma,
                ),
                child: inner,
              ),
            ),
    );
  }
}

class _CapsuleChip extends StatefulWidget {
  const _CapsuleChip({
    super.key,
    required this.label,
    this.tooltip,
    required this.icon,
    this.text,
    this.text2,
    this.tabular = false,
    this.active = false,
    this.onTap,
  });

  final String label;
  final String? tooltip, text, text2;
  final EvIconData icon;
  final bool tabular, active;
  final VoidCallback? onTap;

  @override
  State<_CapsuleChip> createState() => _CapsuleChipState();
}

class _CapsuleChipState extends State<_CapsuleChip> {
  bool _hov = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final bg = widget.active
        ? pal.selectedChipBg
        : (_hov ? pal.fill2 : _kClear);
    final fg = widget.active ? pal.selectedChipFg : pal.ink;
    final fg2 = widget.active ? pal.selectedChipFg : pal.ink2;

    Widget child = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hov = true),
      onExit: (_) => setState(() => _hov = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _kMs180,
          height: s.rem(2.4),
          padding: EdgeInsets.symmetric(horizontal: s.rem(0.7)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: s.rem(0.4),
            children: [
              EvIcon(widget.icon, size: s.rem(1.15), color: fg, forcePaper: false),
              if (widget.text != null && widget.text!.isNotEmpty)
                Text(
                  widget.text!,
                  maxLines: 1,
                  softWrap: false,
                  style: t
                      .bodyStyle(
                        s.font(0.9375),
                        fontWeight: FontWeight.w500,
                        color: fg,
                      )
                      .copyWith(fontFeatures: widget.tabular ? _kTabular : null),
                ),
              if (widget.text2 != null && widget.text2!.isNotEmpty)
                Text(
                  widget.text2!,
                  maxLines: 1,
                  softWrap: false,
                  style: t.bodyStyle(
                    s.font(0.875),
                    fontWeight: FontWeight.w500,
                    color: fg2,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (widget.tooltip != null &&
        widget.tooltip!.isNotEmpty &&
        Overlay.maybeOf(context) != null) {
      child = Tooltip(message: widget.tooltip!, child: child);
    }
    return Semantics(
      button: true,
      selected: widget.active,
      label: widget.label,
      child: child,
    );
  }
}
