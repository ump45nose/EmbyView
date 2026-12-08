import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/ev_tv_home_support.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Full-bleed TV hero stage aligned with tv4 (`b01-home-cinema`, `b02-home-paper`, `b03-zone-anime`):
/// backdrop + theme-aware scrims, continue-watching percentage ring pill, logo/title,
/// score/meta/quality line, 2-line overview, focusable primary/detail/favorite buttons,
/// bottom-right BGM mute pill, and focusable multi-recommendation carousel dots.
class EvTvHomeStage extends StatefulWidget {
  const EvTvHomeStage({
    super.key,
    required this.recommendations,
    required this.preferences,
    this.themeController,
    this.pauseAutoRotate,
    this.enableAutoRotate = true,
    this.rotateInterval = const Duration(seconds: 9),
    this.onActiveChanged,
    this.onPlay,
    this.onDetail,
    this.onToggleFavorite,
    this.onToggleMute,
    this.onExitUp,
    this.onExitDown,
    this.onHeroFocusChange,
    this.onActivity,
  });

  final List<HomeRecommendation> recommendations;
  final LocalPreferences preferences;
  final EvTvHomeThemeController? themeController;
  final ValueListenable<bool>? pauseAutoRotate;
  final bool enableAutoRotate;
  final Duration rotateInterval;
  final ValueChanged<HomeRecommendation>? onActiveChanged;
  final ValueChanged<HomeRecommendation>? onPlay;
  final ValueChanged<MediaCard>? onDetail;
  final Future<bool> Function(MediaCard card, bool nextFavorite)? onToggleFavorite;
  final VoidCallback? onToggleMute;
  final VoidCallback? onExitUp, onExitDown, onActivity;
  final ValueChanged<bool>? onHeroFocusChange;

  @override
  State<EvTvHomeStage> createState() => EvTvHomeStageState();
}

class EvTvHomeStageState extends State<EvTvHomeStage> {
  final FocusNode _playNode = FocusNode(debugLabel: 'ev_tv_hero_play');
  final FocusNode _detailNode = FocusNode(debugLabel: 'ev_tv_hero_detail');
  final FocusNode _favNode = FocusNode(debugLabel: 'ev_tv_hero_fav');
  final FocusNode _bgmNode = FocusNode(debugLabel: 'ev_tv_hero_bgm');
  final Map<int, FocusNode> _dotNodes = {};
  final Map<String, bool> _favoriteOverrides = {};

  int _activeIndex = 0;
  bool _heroFocused = false;
  bool _bgmFocused = false;
  EvTvBrowseBgmState? _lastBgm;
  String? _lastBgmCardId;
  Timer? _rotateTimer;

  HomeRecommendation? get activeRecommendation =>
      widget.recommendations.isEmpty ? null : widget.recommendations[_activeIndex.clamp(0, widget.recommendations.length - 1)];

  int get activeIndex => _activeIndex;

  void focusPrimaryAction() {
    if (evTvFocusUsable(_playNode)) _playNode.requestFocus();
  }

  FocusNode _dotNode(int i) => _dotNodes.putIfAbsent(i, () => FocusNode(debugLabel: 'ev_tv_hero_dot_$i'));

  bool _isFavorite(MediaCard card) => _favoriteOverrides[card.id] ?? (card.favorite == true);

  @override
  void initState() {
    super.initState();
    _bgmNode.addListener(_onBgmFocusChanged);
    widget.pauseAutoRotate?.addListener(_syncRotateTimer);
    widget.themeController?.addListener(_onThemeCtrlChanged);
    _syncRotateTimer();
  }

  @override
  void didUpdateWidget(EvTvHomeStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.pauseAutoRotate, widget.pauseAutoRotate)) {
      oldWidget.pauseAutoRotate?.removeListener(_syncRotateTimer);
      widget.pauseAutoRotate?.addListener(_syncRotateTimer);
    }
    if (!identical(oldWidget.themeController, widget.themeController)) {
      oldWidget.themeController?.removeListener(_onThemeCtrlChanged);
      widget.themeController?.addListener(_onThemeCtrlChanged);
    }
    if (widget.recommendations.isEmpty) {
      _activeIndex = 0;
    } else if (_activeIndex >= widget.recommendations.length) {
      _activeIndex = 0;
    }
    for (final k in _dotNodes.keys.where((i) => i >= widget.recommendations.length).toList()) {
      _dotNodes.remove(k)?.dispose();
    }
    _guardBgmFocusBeforeUnmount();
    _syncRotateTimer();
  }

  bool get _bgmAllowedByPrefs {
    final prefs = widget.preferences;
    if (prefs.browseBgmMode == BrowseBgmMode.off) return false;
    if (prefs.browseBgmMode == BrowseBgmMode.movieTheme && !prefs.themeMusic) return false;
    return true;
  }

  EvTvBrowseBgmState? _resolveEffectiveBgm(HomeRecommendation? rec, EvTvBrowseBgmState? liveBgm) {
    if (liveBgm != null && rec != null) {
      _lastBgm = liveBgm;
      _lastBgmCardId = rec.card.id;
      return liveBgm;
    }
    if (_bgmNode.hasFocus && _bgmAllowedByPrefs && rec != null && _lastBgm != null && _lastBgmCardId == rec.card.id) {
      return EvTvBrowseBgmState(
        prefix: _lastBgm!.prefix,
        title: _lastBgm!.title,
        muted: widget.themeController?.muted ?? _lastBgm!.muted,
        playing: false,
      );
    }
    if (!_bgmAllowedByPrefs || rec == null || _lastBgmCardId != rec.card.id) {
      _lastBgm = null;
      _lastBgmCardId = null;
    }
    return null;
  }

  void _moveFocusFromBgmToSafeTarget() {
    if (!_bgmNode.hasFocus) return;
    if (widget.recommendations.length > 1) {
      final firstDot = _dotNode(0);
      if (evTvFocusUsable(firstDot)) {
        firstDot.requestFocus();
        return;
      }
    }
    if (evTvFocusUsable(_playNode)) {
      _playNode.requestFocus();
    }
  }

  void _guardBgmFocusBeforeUnmount() {
    if (!_bgmNode.hasFocus) return;
    final rec = activeRecommendation;
    final liveBgm = widget.themeController?.resolveBgm(widget.preferences);
    if (_resolveEffectiveBgm(rec, liveBgm) == null) {
      _moveFocusFromBgmToSafeTarget();
    }
  }

  void _onBgmFocusChanged() {
    final focused = _bgmNode.hasFocus;
    if (_bgmFocused == focused) return;
    _bgmFocused = focused;
    if (!focused && mounted) {
      setState(() {});
    }
  }

  void _onThemeCtrlChanged() {
    if (!mounted) return;
    _guardBgmFocusBeforeUnmount();
    setState(() {});
  }

  bool get _shouldPauseRotate => _heroFocused || (widget.pauseAutoRotate?.value ?? false);

  void _syncRotateTimer() {
    _rotateTimer?.cancel();
    _rotateTimer = null;
    if (!mounted || !widget.enableAutoRotate || widget.recommendations.length <= 1 || _shouldPauseRotate) return;
    _rotateTimer = Timer(widget.rotateInterval, () {
      if (!mounted || _shouldPauseRotate || widget.recommendations.length <= 1) return;
      _selectIndex((_activeIndex + 1) % widget.recommendations.length);
    });
  }

  void _selectIndex(int next) {
    if (widget.recommendations.isEmpty) return;
    final clamped = next.clamp(0, widget.recommendations.length - 1);
    if (_activeIndex != clamped) {
      setState(() {
        _activeIndex = clamped;
        _guardBgmFocusBeforeUnmount();
      });
      final rec = activeRecommendation;
      if (rec != null) widget.onActiveChanged?.call(rec);
    }
    _syncRotateTimer();
  }

  Future<void> _handleToggleFavorite(MediaCard card) async {
    final prev = _isFavorite(card);
    final next = !prev;
    setState(() => _favoriteOverrides[card.id] = next);
    final ok = await widget.onToggleFavorite?.call(card, next);
    if (ok == false && mounted) {
      setState(() => _favoriteOverrides[card.id] = prev);
    }
  }

  List<FocusNode> _focusChain(bool hasBgm) => [
    _playNode,
    _detailNode,
    _favNode,
    if (hasBgm) _bgmNode,
    if (widget.recommendations.length > 1)
      for (var i = 0; i < widget.recommendations.length; i++) _dotNode(i),
  ];

  KeyEventResult _handleKey(FocusNode current, KeyEvent event, {required bool hasBgm}) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == null) return KeyEventResult.ignored;
    if (a == EvTvAction.playPause) {
      final rec = activeRecommendation;
      if (rec != null && widget.onPlay != null) {
        widget.onPlay!(rec);
        return KeyEventResult.handled;
      }
    }
    if (a == EvTvAction.up) {
      widget.onExitUp?.call();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      widget.onExitDown?.call();
      return KeyEventResult.handled;
    }
    final chain = _focusChain(hasBgm);
    final idx = chain.indexOf(current);
    if (a == EvTvAction.left) {
      for (var i = idx - 1; i >= 0; i--) {
        if (evTvFocusUsable(chain[i])) {
          chain[i].requestFocus();
          break;
        }
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right) {
      if (idx >= 0) {
        for (var i = idx + 1; i < chain.length; i++) {
          if (evTvFocusUsable(chain[i])) {
            chain[i].requestFocus();
            break;
          }
        }
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _rotateTimer?.cancel();
    _bgmNode.removeListener(_onBgmFocusChanged);
    widget.pauseAutoRotate?.removeListener(_syncRotateTimer);
    widget.themeController?.removeListener(_onThemeCtrlChanged);
    _playNode.dispose();
    _detailNode.dispose();
    _favNode.dispose();
    _bgmNode.dispose();
    for (final n in _dotNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final onImage = theme.toOnImage();
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final rec = activeRecommendation;
    final liveBgm = widget.themeController?.resolveBgm(widget.preferences);
    final bgm = _resolveEffectiveBgm(rec, liveBgm);
    final hasBgm = bgm != null;
    final heroHeight = EvTvRowCardLayout.heroHeightForViewport(scale.viewport);
    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);
    final stageBaseBg = theme.isPaper ? const Color(0xFF1F1E1C) : theme.bg;
    final backdropPlan = rec != null ? evTvBackdropPlan(rec.card, fallbackPoster: true) : const ArtworkPlan();

    return SizedBox(
      key: const Key('ev_tv_hero_stage'),
      height: heroHeight,
      width: double.infinity,
      child: Focus(
        skipTraversal: true,
        canRequestFocus: false,
        onFocusChange: (focused) {
          if (_heroFocused != focused) {
            _heroFocused = focused;
            widget.onHeroFocusChange?.call(focused);
            _syncRotateTimer();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: stageBaseBg),
            AnimatedSwitcher(
              duration: EvDurations.crossfade,
              switchInCurve: EvCurves.soft,
              switchOutCurve: EvCurves.soft,
              child: rec == null || backdropPlan.layers.isEmpty
                  ? ColoredBox(
                      key: ValueKey(rec == null ? 'ev_tv_stage_bg_empty' : 'ev_tv_stage_bg_${rec.card.id}'),
                      color: stageBaseBg,
                    )
                  : SizedBox.expand(
                      key: ValueKey('ev_tv_stage_bg_${rec.card.id}'),
                      child: EvTvArtwork(
                        plan: backdropPlan,
                        designWidth: EvTvScale.designWidth,
                        overrideFit: BoxFit.cover,
                        showFallbackTitle: false,
                        deferDuringFastScroll: true,
                      ),
                    ),
            ),
            // Left dark vignette so white hero typography & pills remain crisp in both Cinema & Paper.
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: theme.isPaper ? const [0.0, 0.48, 0.82] : const [0.0, 0.36, 0.72],
                    colors: theme.isPaper
                        ? const [
                            Color.fromRGBO(20, 20, 19, 0.86),
                            Color.fromRGBO(20, 20, 19, 0.58),
                            Color.fromRGBO(20, 20, 19, 0.0),
                          ]
                        : [
                            theme.bg.withValues(alpha: 0.92),
                            theme.bg.withValues(alpha: 0.58),
                            theme.bg.withValues(alpha: 0.0),
                          ],
                  ),
                ),
              ),
            ),
            // Subtle top scrim for floating top bar contrast.
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.24],
                    colors: [
                      Color.fromRGBO(9, 9, 11, 0.56),
                      Color.fromRGBO(9, 9, 11, 0.0),
                    ],
                  ),
                ),
              ),
            ),
            // Bottom blend into page background (warm paper #FAF9F5 in Paper, #09090B in Cinema).
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    stops: theme.isPaper ? const [0.0, 0.07, 0.16] : const [0.0, 0.18, 0.44],
                    colors: theme.isPaper
                        ? [
                            theme.bg,
                            theme.bg.withValues(alpha: 0.78),
                            theme.bg.withValues(alpha: 0.0),
                          ]
                        : [
                            theme.bg,
                            theme.bg.withValues(alpha: 0.84),
                            theme.bg.withValues(alpha: 0.0),
                          ],
                  ),
                ),
              ),
            ),
            if (rec != null)
              Positioned(
                left: gutter,
                bottom: scale.dp(46),
                width: scale.dp(960),
                child: _buildHeroInfo(theme, onImage, tokens, scale, rec, hasBgm: hasBgm),
              ),
            if (hasBgm || widget.recommendations.length > 1)
              Positioned(
                key: const Key('ev_tv_hero_bottom_right'),
                right: gutter,
                bottom: scale.dp(50),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasBgm) _buildBgmPill(theme, tokens, scale, bgm),
                    if (hasBgm && widget.recommendations.length > 1) SizedBox(width: scale.dp(14)),
                    if (widget.recommendations.length > 1) _buildCarouselDots(theme, tokens, scale, hasBgm: hasBgm),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroInfo(
    EvTheme theme,
    EvTheme onImage,
    EvTvTokens tokens,
    EvTvScale scale,
    HomeRecommendation rec, {
    required bool hasBgm,
  }) {
    final card = rec.card;
    final resume = rec.resume;
    final displayTitle = card.seriesName?.trim().isNotEmpty == true ? card.seriesName!.trim() : card.title;
    final overview = card.overview?.trim() ?? '';

    return Column(
      key: ValueKey('ev_tv_hero_info_${card.id}'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (resume != null) ...[
          _buildResumePill(theme, scale, resume),
          SizedBox(height: scale.dp(24)),
        ],
        EvTvLogoOrTitle(
          logo: card.art.logo,
          title: displayTitle,
          titleKey: const Key('ev_tv_stage_title_fallback'),
          maxWidthDu: 560,
          maxHeightDu: 156,
          paperShadow: false,
          titleStyle: theme.displayStyle(scale.display(68), color: onImage.ink, height: 1.08),
        ),
        SizedBox(height: scale.dp(20)),
        _buildMetaRow(theme, onImage, scale, card),
        if (overview.isNotEmpty) ...[
          SizedBox(height: scale.dp(16)),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: scale.dp(880)),
            child: Text(
              overview,
              key: const Key('ev_tv_stage_overview'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.type.body, color: onImage.ink2, height: 1.50),
            ),
          ),
        ],
        SizedBox(height: scale.dp(28)),
        _buildActionsRow(theme, tokens, scale, rec, hasBgm: hasBgm),
      ],
    );
  }

  Widget _buildResumePill(EvTheme theme, EvTvScale scale, ResumeCard resume) {
    final pct = evTvResumePercent(resume);
    final prog = evTvResumeProgress(resume) ?? 0.0;
    final sub = evTvFormatResumeSubtitle(resume);
    return Container(
      key: const Key('ev_tv_hero_resume_pill'),
      padding: EdgeInsets.fromLTRB(scale.dp(8), scale.dp(6), scale.dp(22), scale.dp(6)),
      decoration: BoxDecoration(
        color: const Color.fromRGBO(20, 20, 24, 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          EvTvProgressRing(
            key: const Key('ev_tv_hero_resume_ring'),
            progress: prog,
            percentText: '$pct%',
            diameterDu: 62,
            color: theme.isPaper ? const Color(0xFFD97757) : const Color(0xFFFFFFFF),
          ),
          SizedBox(width: scale.dp(12)),
          Text('继续观看', style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF), height: 1.0)),
          if (sub.isNotEmpty) ...[
            SizedBox(width: scale.dp(12)),
            Text(sub, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: const Color.fromRGBO(245, 245, 247, 0.76), height: 1.0)),
          ],
        ],
      ),
    );
  }

  Widget _buildMetaRow(EvTheme theme, EvTheme onImage, EvTvScale scale, MediaCard card) {
    final genres = evTvDisplayGenres(card.genres);
    final dur = card.kind == MediaKind.movie && card.duration != null ? evTvFormatDuration(card.duration!) : '';
    final rating = card.rating?.trim() ?? '';
    final chips = evTvSpecChips(card);
    final metaStyle = theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: onImage.ink2, height: 1.1);
    final sep = Container(width: scale.dp(1.5), height: scale.dp(20), color: const Color.fromRGBO(255, 255, 255, 0.28));

    final items = <Widget>[];
    void addItem(Widget w) {
      if (items.isNotEmpty) {
        items.add(Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [sep, SizedBox(width: scale.dp(14)), w],
        ));
      } else {
        items.add(w);
      }
    }

    if (card.score != null && card.score! > 0) {
      addItem(Container(
        padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(5)),
        decoration: BoxDecoration(
          color: const Color.fromRGBO(255, 255, 255, 0.14),
          borderRadius: BorderRadius.circular(scale.dp(8)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.star, size: scale.type.star(scale.type.body), color: theme.isPaper ? const Color(0xFFD97757) : const Color(0xFFF5C451)),
            SizedBox(width: scale.dp(6)),
            Text(
              card.score!.toStringAsFixed(1),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF), height: 1.0),
            ),
          ],
        ),
      ));
    }
    if (card.year != null) addItem(Text('${card.year}', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle));
    if (genres.isNotEmpty) addItem(Text(genres, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle));
    if (dur.isNotEmpty) addItem(Text(dur, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle));
    if (rating.isNotEmpty) addItem(Text(rating, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: metaStyle));

    return EvTvSingleLineRow(
      key: const Key('ev_tv_stage_meta'),
      spacing: scale.dp(14),
      stopOnFirstOverflow: true,
      children: [
        ...items,
        for (final c in chips)
          Container(
            key: Key('ev_tv_spec_chip_${c.label}'),
            padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(4)),
            decoration: BoxDecoration(
              color: c.highlighted ? const Color.fromRGBO(255, 255, 255, 0.18) : const Color.fromRGBO(255, 255, 255, 0.08),
              borderRadius: BorderRadius.circular(scale.dp(7)),
              border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.28)),
            ),
            child: Text(
              c.label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF), height: 1.0),
            ),
          ),
      ],
    );
  }

  Widget _buildActionsRow(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    HomeRecommendation rec, {
    required bool hasBgm,
  }) {
    final card = rec.card;
    final resume = rec.resume;
    final fav = _isFavorite(card);
    final btnRadius = BorderRadius.circular(theme.isPaper ? scale.dp(16) : 999);
    final h = scale.dp(72);

    final playLabels = resume != null ? evTvFormatHeroResumeButton(resume) : (label: '立即播放', secondary: '');
    final playProgress = resume != null ? evTvResumeProgress(resume) : null;

    return Row(
      key: const Key('ev_tv_hero_actions'),
      mainAxisSize: MainAxisSize.min,
      children: [
        EvTvFocusable(
          key: const Key('ev_tv_hero_play_btn'),
          kind: EvTvFocusKind.button,
          focusNode: _playNode,
          onSelect: () => widget.onPlay?.call(rec),
          onPlay: () => widget.onPlay?.call(rec),
          onKeyEvent: (n, e) => _handleKey(n, e, hasBgm: hasBgm),
          onActivity: widget.onActivity,
          semanticLabel: playLabels.label,
          builder: (_, focused) {
            final Color bg;
            final Color fg;
            if (theme.isPaper) {
              bg = focused ? tokens.focusBg : const Color(0xFFB5532F);
              fg = const Color(0xFFFAF9F5);
            } else {
              bg = const Color(0xFFF5F5F7);
              fg = const Color(0xFF0B0B0D);
            }
            return AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.out,
              height: h,
              padding: EdgeInsets.symmetric(horizontal: scale.dp(28)),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: btnRadius,
                boxShadow: focused ? tokens.focusRing(scale) : null,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      EvIcon(EvIcons.play, size: scale.type.icon(scale.type.label), color: fg),
                      SizedBox(width: scale.dp(10)),
                      Text(
                        playLabels.label,
                        maxLines: 1,
                        softWrap: false,
                        style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w700, color: fg, height: 1.0),
                      ),
                      if (playLabels.secondary.isNotEmpty) ...[
                        SizedBox(width: scale.dp(8)),
                        Text(
                          playLabels.secondary,
                          maxLines: 1,
                          softWrap: false,
                          style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: fg.withValues(alpha: 0.72), height: 1.0),
                        ),
                      ],
                    ],
                  ),
                  if (playProgress != null)
                    Positioned(
                      key: const Key('ev_tv_hero_play_progress'),
                      left: 0,
                      right: 0,
                      bottom: scale.dp(8),
                      height: scale.dp(3.5),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(scale.dp(2)),
                        child: ColoredBox(
                          color: fg.withValues(alpha: 0.22),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: playProgress.clamp(0.0, 1.0),
                              child: ColoredBox(color: fg.withValues(alpha: 0.85)),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        SizedBox(width: scale.dp(34)),
        EvTvFocusable(
          key: const Key('ev_tv_hero_detail_btn'),
          kind: EvTvFocusKind.button,
          focusNode: _detailNode,
          onSelect: () => widget.onDetail?.call(card),
          onPlay: () => widget.onPlay?.call(rec),
          onKeyEvent: (n, e) => _handleKey(n, e, hasBgm: hasBgm),
          onActivity: widget.onActivity,
          semanticLabel: '详情',
          builder: (_, focused) {
            final bg = focused ? tokens.focusBg : const Color.fromRGBO(24, 24, 29, 0.64);
            final fg = focused ? tokens.focusFg : const Color(0xFFFFFFFF);
            return AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.out,
              height: h,
              padding: EdgeInsets.symmetric(horizontal: scale.dp(26)),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: btnRadius,
                border: focused ? null : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.20)),
                boxShadow: focused ? tokens.focusRing(scale) : null,
              ),
              child: Center(
                child: Text('详情', style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w600, color: fg, height: 1.0)),
              ),
            );
          },
        ),
        SizedBox(width: scale.dp(24)),
        EvTvFocusable(
          key: const Key('ev_tv_hero_fav_btn'),
          kind: EvTvFocusKind.button,
          focusNode: _favNode,
          onSelect: () => unawaited(_handleToggleFavorite(card)),
          onPlay: () => widget.onPlay?.call(rec),
          onKeyEvent: (n, e) => _handleKey(n, e, hasBgm: hasBgm),
          onActivity: widget.onActivity,
          semanticLabel: fav ? '已收藏' : '加入收藏',
          builder: (_, focused) {
            final bg = focused ? tokens.focusBg : const Color.fromRGBO(24, 24, 29, 0.64);
            final fg = focused ? tokens.focusFg : const Color(0xFFFFFFFF);
            return AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.out,
              width: h,
              height: h,
              decoration: BoxDecoration(
                color: bg,
                shape: BoxShape.circle,
                border: focused ? null : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.20)),
                boxShadow: focused ? tokens.focusRing(scale) : null,
              ),
              child: Center(child: EvIcon(fav ? EvIcons.check : EvIcons.plus, size: scale.type.iconButton(h), color: fg)),
            );
          },
        ),
      ],
    );
  }

  Widget _buildBgmPill(EvTheme theme, EvTvTokens tokens, EvTvScale scale, EvTvBrowseBgmState bgm) {
    return EvTvFocusable(
      key: const Key('ev_tv_hero_bgm_pill'),
      kind: EvTvFocusKind.button,
      focusNode: _bgmNode,
      onSelect: widget.onToggleMute,
      onKeyEvent: (n, e) => _handleKey(n, e, hasBgm: true),
      onActivity: widget.onActivity,
      semanticLabel: bgm.fullLabel,
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : const Color.fromRGBO(24, 24, 29, 0.72);
        final fg = focused ? tokens.focusFg : const Color(0xFFFFFFFF);
        final mutedFg = focused ? tokens.focusFg.withValues(alpha: 0.78) : const Color.fromRGBO(245, 245, 247, 0.76);
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: scale.dp(56),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(18)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: focused ? null : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.18)),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (bgm.playing && !bgm.muted) ...[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final hFrac in const [0.45, 1.0, 0.65])
                      Container(
                        width: scale.dp(3.5),
                        height: scale.dp(18 * hFrac),
                        margin: EdgeInsets.only(right: scale.dp(3)),
                        decoration: BoxDecoration(
                          color: focused ? fg : theme.brand,
                          borderRadius: BorderRadius.circular(scale.dp(2)),
                        ),
                      ),
                  ],
                ),
                SizedBox(width: scale.dp(10)),
              ],
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: scale.dp(360)),
                child: Text(
                  bgm.fullLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: mutedFg, height: 1.0),
                ),
              ),
              SizedBox(width: scale.dp(12)),
              EvIcon(
                bgm.muted ? EvIcons.mute : EvIcons.vol,
                key: Key(bgm.muted ? 'ev_tv_bgm_icon_muted' : 'ev_tv_bgm_icon_vol'),
                size: scale.type.icon(scale.type.aux),
                color: fg,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCarouselDots(EvTheme theme, EvTvTokens tokens, EvTvScale scale, {required bool hasBgm}) {
    return Container(
      key: const Key('ev_tv_hero_dots'),
      height: scale.dp(56),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(14)),
      decoration: BoxDecoration(
        color: const Color.fromRGBO(24, 24, 29, 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < widget.recommendations.length; i++) ...[
            if (i > 0) SizedBox(width: scale.dp(8)),
            EvTvFocusable(
              key: Key('ev_tv_hero_dot_$i'),
              kind: EvTvFocusKind.tab,
              focusNode: _dotNode(i),
              enableScale: false,
              onSelect: () => _selectIndex(i),
              onKeyEvent: (n, e) => _handleKey(n, e, hasBgm: hasBgm),
              onActivity: widget.onActivity,
              semanticLabel: '第 ${i + 1} 部推荐',
              builder: (_, focused) {
                final active = i == _activeIndex;
                return Container(
                  padding: EdgeInsets.all(scale.dp(4)),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: focused ? Border.all(color: theme.isPaper ? const Color(0xFFD97757) : const Color(0xFFFFFFFF), width: scale.dp(2.5)) : null,
                  ),
                  child: AnimatedContainer(
                    duration: EvDurations.fast,
                    curve: EvCurves.out,
                    width: scale.dp(active ? 38 : 11),
                    height: scale.dp(11),
                    decoration: BoxDecoration(
                      color: (active || focused) ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.34),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
