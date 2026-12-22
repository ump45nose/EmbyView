import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

/// Zone shortcut chip metadata on the phone home page.
@immutable
class PhoneHomeZoneChip {
  const PhoneHomeZoneChip({
    required this.id,
    required this.label,
    required this.icon,
  });

  final String id;
  final String label;
  final EvIconData icon;
}

/// Full-bleed poster hero spotlight on the phone home / zone homepage.
@immutable
class PhoneHomeHero {
  const PhoneHomeHero({
    required this.card,
    this.target,
    this.title = '',
    this.score,
    this.metaItems = const [],
    this.overview = '',
    this.resumeLine = '',
    this.progress = 0,
    this.backdrop,
    this.fallbackThumb,
    this.logo,
    this.isFavorite = false,
    this.showDownload = true,
    this.downloadPhase = EvDownloadPhase.idle,
    this.downloadProgress = 0,
  });

  final MediaCard card;
  final PlayTarget? target;
  final String title;
  final String? score;
  final List<String> metaItems;
  final String overview;
  final String resumeLine;
  final double progress;
  final ImageProvider<Object>? backdrop;
  final ImageProvider<Object>? fallbackThumb;
  final ImageProvider<Object>? logo;
  final bool isFavorite;
  final bool showDownload;
  final EvDownloadPhase downloadPhase;
  final double downloadProgress;

  String get displayTitle => title.isNotEmpty ? title : card.title;

  String get metaLine => [
    if (score != null && score!.isNotEmpty) '★ $score',
    ...metaItems,
  ].join(' · ');
}

/// Continue-watching horizontal card item.
@immutable
class PhoneHomeResumeItem {
  const PhoneHomeResumeItem({
    required this.card,
    required this.subtitle,
    required this.progress,
    this.thumb,
  });

  final MediaCard card;
  final String subtitle;
  final double progress;
  final ImageProvider<Object>? thumb;
}

/// Newly added / curated shelf section on the phone home or zone page.
@immutable
class PhoneHomeShelf {
  const PhoneHomeShelf({
    required this.id,
    required this.title,
    required this.icon,
    required this.items,
  });

  final String id;
  final String title;
  final EvIconData icon;
  final List<MediaCard> items;
}

/// Immutable state for [PhoneHomePage], aligned with shared `HomeState`.
@immutable
class PhoneHomeState {
  const PhoneHomeState({
    this.loading = false,
    this.errorTitle,
    this.errorDetails,
    this.offlineDownloadCount = 0,
    this.emptyLibraries = false,
    this.emptySubtitle,
    this.profileId = 'sfw',
    this.zones = const [],
    this.selectedZoneId,
    this.hero,
    this.heroes = const [],
    this.selectedHeroIndex = 0,
    this.continueWatchingTitle = '继续观看',
    this.continueWatching = const [],
    this.shelves = const [],
    this.downloadBadge = 0,
    this.toastMessage,
    this.toastActionLabel,
  });

  final bool loading;
  final String? errorTitle;
  final String? errorDetails;
  final int offlineDownloadCount;
  final bool emptyLibraries;
  final String? emptySubtitle;
  final String profileId;
  final List<PhoneHomeZoneChip> zones;
  final String? selectedZoneId;
  final PhoneHomeHero? hero;
  final List<PhoneHomeHero> heroes;
  final int selectedHeroIndex;
  final String continueWatchingTitle;
  final List<PhoneHomeResumeItem> continueWatching;
  final List<PhoneHomeShelf> shelves;
  final int downloadBadge;
  final String? toastMessage;
  final String? toastActionLabel;

  /// Effective ordered hero list (falls back to `[hero]` when [heroes] is empty).
  List<PhoneHomeHero> get effectiveHeroes =>
      heroes.isNotEmpty ? heroes : (hero != null ? [hero!] : const []);

  bool get showingError => errorTitle != null;
}

/// Hero action triggered from a specific visible hero slide.
enum PhoneHeroActionKind {
  play,
  restart,
  info,
  toggleFavorite,
  startDownload,
  downloadingTap,
  confirmDeleteDownload,
}

typedef PhoneHeroActionCallback = void Function(
  PhoneHomeHero hero,
  PhoneHeroActionKind action, {
  bool? favoriteValue,
});

/// Computes the full-bleed phone hero height so the first row heading
/// ("继续观看") sits near 85–86% of full screen height on portrait screens
/// while keeping enough vertical room on compact landscape screens.
double phoneHomeHeroHeight(
  Size viewportSize, {
  required double topBarClearance,
}) {
  final proportional = viewportSize.height * 0.855;
  final isLandscape = viewportSize.width > viewportSize.height;
  if (!isLandscape && viewportSize.height >= 480) {
    return proportional;
  }
  return math.max(proportional, topBarClearance + 292.0);
}

/// Computes continue-watching landscape card width matching `proto.js` `fit(15)`:
/// ~73–74% of portrait screen width so one card dominates and the next peeks
/// ~25% on the right, scaling cleanly to multi-card rows on landscape widths.
double phoneContinueCardWidth(double screenWidth) {
  const pagePad = PhoneMetrics.pagePadding;
  const gap = 12.0;
  final avail = math.max(120.0, screenWidth - pagePad);
  final n = math.max(1, ((avail / (240.0 + gap)) - 0.25).round());
  return (avail - n * gap) / (n + 0.25);
}

/// Phone home & zone browse page (pure presentation).
class PhoneHomePage extends StatelessWidget {
  const PhoneHomePage({
    super.key,
    required this.state,
    this.activeTabId = PhoneNavIds.home,
    this.showTopBar = true,
    this.initialScrollOffset = 0,
    this.onSelectTabId,
    this.onSelectZone,
    this.onTapUser,
    this.onPlayHero,
    this.onRestartHero,
    this.onTapHero,
    this.onToggleHeroFavorite,
    this.onStartHeroDownload,
    this.onHeroDownloadingTap,
    this.onConfirmDeleteHeroDownload,
    this.onHeroAction,
    this.onSelectHeroIndex,
    this.onTapContinueAll,
    this.onTapResumeItem,
    this.onTapShelf,
    this.onTapCard,
    this.onRetry,
    this.onOpenDownloads,
    this.onSwitchUser,
    this.onToastAction,
    this.heroPrecacheTimeout = const Duration(milliseconds: 300),
  });

  final PhoneHomeState state;
  final String activeTabId;
  final bool showTopBar;
  final double initialScrollOffset;
  final ValueChanged<String>? onSelectTabId;
  final ValueChanged<String>? onSelectZone;
  final VoidCallback? onTapUser;
  final VoidCallback? onPlayHero;
  final VoidCallback? onRestartHero;
  final VoidCallback? onTapHero;
  final ValueChanged<bool>? onToggleHeroFavorite;
  final VoidCallback? onStartHeroDownload;
  final VoidCallback? onHeroDownloadingTap;
  final VoidCallback? onConfirmDeleteHeroDownload;
  final PhoneHeroActionCallback? onHeroAction;
  final ValueChanged<int>? onSelectHeroIndex;
  final VoidCallback? onTapContinueAll;
  final ValueChanged<MediaCard>? onTapResumeItem;
  final ValueChanged<String>? onTapShelf;
  final ValueChanged<MediaCard>? onTapCard;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onSwitchUser;
  final VoidCallback? onToastAction;
  final Duration heroPrecacheTimeout;

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (state.loading) {
      content = _HomeLoadingBody(state: state);
    } else if (state.showingError) {
      content = _HomeErrorBody(
        state: state,
        onRetry: onRetry,
        onOpenDownloads: onOpenDownloads,
      );
    } else if (state.emptyLibraries) {
      content = _HomeEmptyBody(
        state: state,
        onSwitchUser: onSwitchUser,
      );
    } else {
      content = _HomeContentBody(
        state: state,
        initialScrollOffset: initialScrollOffset,
        onPlayHero: onPlayHero,
        onRestartHero: onRestartHero,
        onTapHero: onTapHero,
        onToggleHeroFavorite: onToggleHeroFavorite,
        onStartHeroDownload: onStartHeroDownload,
        onHeroDownloadingTap: onHeroDownloadingTap,
        onConfirmDeleteHeroDownload: onConfirmDeleteHeroDownload,
        onHeroAction: onHeroAction,
        onSelectHeroIndex: onSelectHeroIndex,
        onTapContinueAll: onTapContinueAll,
        onTapResumeItem: onTapResumeItem,
        onTapShelf: onTapShelf,
        onTapCard: onTapCard,
        heroPrecacheTimeout: heroPrecacheTimeout,
      );
    }

    final theme = EvTheme.of(context);
    return PhoneShellScaffold(
      activeTabId: activeTabId,
      onSelectTabId: onSelectTabId,
      showTopBar: showTopBar,
      bottomFadeHeight:
          (state.loading || state.showingError || state.emptyLibraries)
              ? 0
              : 108,
      hasDarkTopBackdrop:
          !theme.isPaper &&
          !state.loading &&
          !state.showingError &&
          !state.emptyLibraries &&
          state.hero?.backdrop != null,
      overlay: state.toastMessage != null
          ? Positioned(
              left: 20,
              right: 20,
              bottom: PhoneMetrics.tabBarClearance,
              child: Center(
                child: PhoneNoticePill(
                  message: state.toastMessage!,
                  tone: state.toastActionLabel != null
                      ? PhoneNoticeTone.success
                      : PhoneNoticeTone.info,
                  icon: state.toastActionLabel != null ? EvIcons.download : null,
                  actionLabel: state.toastActionLabel,
                  onAction: onToastAction,
                ),
              ),
            )
          : null,
      body: content,
    );
  }
}

class _HomeContentBody extends StatefulWidget {
  const _HomeContentBody({
    required this.state,
    this.initialScrollOffset = 0,
    this.onPlayHero,
    this.onRestartHero,
    this.onTapHero,
    this.onToggleHeroFavorite,
    this.onStartHeroDownload,
    this.onHeroDownloadingTap,
    this.onConfirmDeleteHeroDownload,
    this.onHeroAction,
    this.onSelectHeroIndex,
    this.onTapContinueAll,
    this.onTapResumeItem,
    this.onTapShelf,
    this.onTapCard,
    this.heroPrecacheTimeout = const Duration(milliseconds: 300),
  });

  final PhoneHomeState state;
  final double initialScrollOffset;
  final VoidCallback? onPlayHero;
  final VoidCallback? onRestartHero;
  final VoidCallback? onTapHero;
  final ValueChanged<bool>? onToggleHeroFavorite;
  final VoidCallback? onStartHeroDownload;
  final VoidCallback? onHeroDownloadingTap;
  final VoidCallback? onConfirmDeleteHeroDownload;
  final PhoneHeroActionCallback? onHeroAction;
  final ValueChanged<int>? onSelectHeroIndex;
  final VoidCallback? onTapContinueAll;
  final ValueChanged<MediaCard>? onTapResumeItem;
  final ValueChanged<String>? onTapShelf;
  final ValueChanged<MediaCard>? onTapCard;
  final Duration heroPrecacheTimeout;

  @override
  State<_HomeContentBody> createState() => _HomeContentBodyState();
}

class _HomeContentBodyState extends State<_HomeContentBody> {
  late final ScrollController _scrollController;
  late PageController _heroPageController;
  late final ValueNotifier<double> _scrollOffsetNotifier;
  bool _overHeroBackdrop = true;
  int _localHeroIndex = 0;
  int _heroSwapDirection = 1;
  int _swapToken = 0;
  bool _programmaticJump = false;

  @override
  void initState() {
    super.initState();
    _localHeroIndex = widget.state.selectedHeroIndex;
    _scrollOffsetNotifier = ValueNotifier<double>(widget.initialScrollOffset);
    _overHeroBackdrop = widget.initialScrollOffset < 56.0;
    _scrollController = ScrollController(
      initialScrollOffset: widget.initialScrollOffset,
    );
    _heroPageController = PageController(initialPage: _localHeroIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _prefetchAdjacentHeroes(_localHeroIndex);
    });
  }

  void _prefetchAdjacentHeroes(int centerIdx) {
    final heroes = widget.state.effectiveHeroes;
    if (heroes.isEmpty || !mounted) return;
    for (final offset in const [-1, 1]) {
      final idx = centerIdx + offset;
      if (idx >= 0 && idx < heroes.length) {
        final img = heroes[idx].backdrop;
        if (img != null) {
          unawaited(precacheImage(img, context).catchError((Object _) {}));
        }
      }
    }
  }

  void _recreatePageController(int initialPage) {
    final old = _heroPageController;
    _heroPageController = PageController(initialPage: initialPage);
    old.dispose();
  }

  void _syncPageControllerToLocalHero() {
    final heroes = widget.state.effectiveHeroes;
    if (heroes.length <= 1) return;
    final target = _localHeroIndex.clamp(0, heroes.length - 1);
    if (_heroPageController.hasClients) {
      final currentPage = _heroPageController.page?.round() ?? 0;
      if (currentPage != target) {
        _programmaticJump = true;
        _heroPageController.jumpToPage(target);
        _programmaticJump = false;
      }
    } else {
      _recreatePageController(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_heroPageController.hasClients) return;
        final currentHeroes = widget.state.effectiveHeroes;
        if (currentHeroes.length <= 1) return;
        final clamped = _localHeroIndex.clamp(0, currentHeroes.length - 1);
        final currentPage = _heroPageController.page?.round() ?? 0;
        if (currentPage != clamped) {
          _programmaticJump = true;
          _heroPageController.jumpToPage(clamped);
          _programmaticJump = false;
        }
      });
    }
  }

  void _commitHeroSwitch(int nextIdx) {
    if (!mounted) return;
    final heroes = widget.state.effectiveHeroes;
    if (heroes.isEmpty) return;
    final clamped = nextIdx.clamp(0, heroes.length - 1);
    final prevIdx = _localHeroIndex;
    setState(() {
      _heroSwapDirection = clamped >= prevIdx ? 1 : -1;
      _localHeroIndex = clamped;
    });
    if (_heroPageController.hasClients) {
      final currentPage = _heroPageController.page?.round() ?? 0;
      if (currentPage != clamped) {
        final dur = PhoneMotion.resolve(context, EvDurations.normal);
        // Jump directly when skipping > 1 page so PageView never fires
        // intermediate onPageChanged callbacks; PhonePosterBackdrop performs
        // a single clean horizontal slide from prevIdx to clamped.
        if (dur == Duration.zero || (clamped - currentPage).abs() > 1) {
          _programmaticJump = true;
          _heroPageController.jumpToPage(clamped);
          _programmaticJump = false;
        } else {
          unawaited(
            _heroPageController.animateToPage(
              clamped,
              duration: dur,
              curve: EvCurves.out,
            ),
          );
        }
      }
    } else if (heroes.length > 1) {
      _syncPageControllerToLocalHero();
    }
    if (_scrollController.hasClients && _scrollController.offset > 4.0) {
      final dur = PhoneMotion.resolve(context, EvDurations.normal);
      if (dur == Duration.zero) {
        _scrollController.jumpTo(0);
      } else {
        unawaited(
          _scrollController.animateTo(0, duration: dur, curve: EvCurves.out),
        );
      }
    }
    _prefetchAdjacentHeroes(clamped);
  }

  @override
  void didUpdateWidget(_HomeContentBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    final heroes = widget.state.effectiveHeroes;
    final oldHeroes = oldWidget.state.effectiveHeroes;
    final nextIdx = heroes.isEmpty
        ? 0
        : widget.state.selectedHeroIndex.clamp(0, heroes.length - 1);
    if (nextIdx != _localHeroIndex) {
      final token = ++_swapToken;
      final oldHero = (_localHeroIndex >= 0 && _localHeroIndex < oldHeroes.length)
          ? oldHeroes[_localHeroIndex]
          : null;
      final nextHero = heroes.isNotEmpty ? heroes[nextIdx] : null;
      final sameIdentity =
          oldHero != null &&
          nextHero != null &&
          (oldHero.card.seriesId ?? oldHero.card.id) ==
              (nextHero.card.seriesId ?? nextHero.card.id);
      if (sameIdentity) {
        _localHeroIndex = nextIdx;
        _syncPageControllerToLocalHero();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _prefetchAdjacentHeroes(_localHeroIndex);
        });
        return;
      }
      final targetBackdrop = nextHero?.backdrop;
      if (targetBackdrop != null && widget.heroPrecacheTimeout > Duration.zero) {
        unawaited(
          precacheImage(targetBackdrop, context)
              .timeout(widget.heroPrecacheTimeout)
              .catchError((Object _) {})
              .whenComplete(() {
                if (!mounted || token != _swapToken) return;
                final currentHeroes = widget.state.effectiveHeroes;
                final currentSelected = currentHeroes.isEmpty
                    ? 0
                    : widget.state.selectedHeroIndex
                        .clamp(0, currentHeroes.length - 1);
                if (currentSelected == nextIdx) {
                  _commitHeroSwitch(nextIdx);
                }
              }),
        );
      } else {
        _commitHeroSwitch(nextIdx);
      }
    } else {
      // Cancel any in-flight precache swap when selection returns to the
      // currently displayed hero (e.g. A -> B -> A before B finishes loading).
      ++_swapToken;
      if (oldHeroes.length <= 1 && heroes.length > 1) {
        _syncPageControllerToLocalHero();
      }
      if (oldHeroes.length != heroes.length) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _prefetchAdjacentHeroes(_localHeroIndex);
        });
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _heroPageController.dispose();
    _scrollOffsetNotifier.dispose();
    super.dispose();
  }

  Widget _buildHeroSlide(
    EvTheme theme,
    PhoneHomeHero hero, {
    required double heroMinHeight,
    required double topBarClearance,
    required bool isActive,
  }) {
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: heroMinHeight),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          PhoneMetrics.pagePadding,
          topBarClearance,
          PhoneMetrics.pagePadding,
          12,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhoneStaggeredEntrance(
              index: 0,
              child: GestureDetector(
                key: isActive ? const Key('ev_phone_hero_title') : null,
                behavior: HitTestBehavior.opaque,
                onTap: widget.onHeroAction != null
                    ? () => widget.onHeroAction!(hero, PhoneHeroActionKind.info)
                    : widget.onTapHero,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 260,
                    maxHeight: 74,
                  ),
                  child: hero.logo != null
                      ? Stack(
                          alignment: Alignment.bottomLeft,
                          children: [
                            // White title art would vanish into the pale fog.
                            if (theme.isPaper) _HeroLogoShadow(logo: hero.logo!),
                            Image(
                              image: hero.logo!,
                              height: 68,
                              fit: BoxFit.contain,
                              alignment: Alignment.bottomLeft,
                              errorBuilder: (_, _, _) => Text(
                                hero.displayTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: PhoneText.title(theme, size: 30),
                              ),
                            ),
                          ],
                        )
                      : Text(
                          hero.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PhoneText.title(theme, size: 30),
                        ),
                ),
              ),
            ),
            if (hero.score != null || hero.metaItems.isNotEmpty) ...[
              const SizedBox(height: 10),
              PhoneStaggeredEntrance(
                index: 1,
                child: _HeroMetaRow(
                  score: hero.score,
                  items: hero.metaItems,
                ),
              ),
            ],
            if (hero.overview.isNotEmpty) ...[
              const SizedBox(height: 8),
              PhoneStaggeredEntrance(
                index: 2,
                child: Text(
                  hero.overview,
                  key: isActive ? const Key('ev_phone_hero_overview') : null,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PhoneText.body(
                    theme,
                    size: 15,
                    color: PhoneColors.subtle(theme),
                    height: 1.4,
                  ),
                ),
              ),
            ],
            if (hero.resumeLine.isNotEmpty) ...[
              const SizedBox(height: 10),
              PhoneStaggeredEntrance(
                index: 2,
                child: Text(
                  hero.resumeLine,
                  key: isActive ? const Key('ev_phone_hero_resume_line') : null,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PhoneText.body(
                    theme,
                    size: 15,
                    weight: FontWeight.w600,
                    color: theme.ink,
                    tabular: true,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            PhoneStaggeredEntrance(
              index: 3,
              child: EvMediaActions(
                key: isActive ? const Key('ev_phone_hero_actions') : null,
                progress: hero.progress,
                onPlay: widget.onHeroAction != null
                    ? () => widget.onHeroAction!(hero, PhoneHeroActionKind.play)
                    : widget.onPlayHero,
                onRestart: widget.onHeroAction != null
                    ? () => widget.onHeroAction!(hero, PhoneHeroActionKind.restart)
                    : widget.onRestartHero,
                onInfo: widget.onHeroAction != null
                    ? () => widget.onHeroAction!(hero, PhoneHeroActionKind.info)
                    : widget.onTapHero,
                isFavorite: hero.isFavorite,
                onToggleFavorite: widget.onHeroAction != null
                    ? (next) => widget.onHeroAction!(
                          hero,
                          PhoneHeroActionKind.toggleFavorite,
                          favoriteValue: next,
                        )
                    : widget.onToggleHeroFavorite,
                showDownload: hero.showDownload,
                downloadPhase: hero.downloadPhase,
                downloadProgress: hero.downloadProgress,
                onStartDownload: widget.onHeroAction != null
                    ? () => widget.onHeroAction!(
                          hero,
                          PhoneHeroActionKind.startDownload,
                        )
                    : widget.onStartHeroDownload,
                onDownloadingTap: widget.onHeroAction != null
                    ? () => widget.onHeroAction!(
                          hero,
                          PhoneHeroActionKind.downloadingTap,
                        )
                    : widget.onHeroDownloadingTap,
                onConfirmDeleteDownload: widget.onHeroAction != null
                    ? () => widget.onHeroAction!(
                          hero,
                          PhoneHeroActionKind.confirmDeleteDownload,
                        )
                    : widget.onConfirmDeleteHeroDownload,
                onImage: !theme.isPaper,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = EvTheme.of(context);
    final heroes = state.effectiveHeroes;
    final activeIdx = heroes.isEmpty
        ? 0
        : _localHeroIndex.clamp(0, heroes.length - 1);
    final hero = heroes.isNotEmpty ? heroes[activeIdx] : state.hero;
    final screenSize = MediaQuery.sizeOf(context);
    final screenW = screenSize.width;
    final topInset = MediaQuery.paddingOf(context).top;
    final topBarClearance =
        (topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop) + 64.0;
    // Proportional hero height so "继续观看" lands near ~85.5–86% of full
    // screen height across portrait viewports without overflowing landscape.
    final heroMinHeight = phoneHomeHeroHeight(
      screenSize,
      topBarClearance: topBarClearance,
    );
    final continueCardW = phoneContinueCardWidth(screenW);
    final continueRailH = continueCardW * 9.0 / 16.0 + 34.0;
    // Paper theme paints a warm light brightening layer across the status bar
    // and top bar, so status bar icons remain dark in paper theme and light in
    // cinema theme.
    final hasDarkTopBackdrop =
        !theme.isPaper && hero?.backdrop != null && _overHeroBackdrop;

    return PhoneSystemUiRegion(
      hasDarkTopBackdrop: hasDarkTopBackdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PhonePosterBackdrop(
            image: hero?.backdrop,
            fallbackImage: hero?.fallbackThumb,
            scrollOffsetListenable: _scrollOffsetNotifier,
            paperFadeStart: 0.36,
            paperFadeEnd: 0.68,
            cinemaFadeStart: 0.38,
            cinemaFadeEnd: 0.76,
            swapDirection: _heroSwapDirection,
            pageController: heroes.length > 1 ? _heroPageController : null,
            pageImages: heroes.length > 1
                ? [for (final h in heroes) h.backdrop]
                : null,
            pageFallbackImages: heroes.length > 1
                ? [for (final h in heroes) h.fallbackThumb]
                : null,
          ),
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollUpdateNotification && n.metrics.axis == Axis.vertical) {
                final next = math.max(0.0, n.metrics.pixels);
                if ((next - _scrollOffsetNotifier.value).abs() > 0.5) {
                  _scrollOffsetNotifier.value = next;
                  final over = next < 56.0;
                  if (over != _overHeroBackdrop) {
                    setState(() => _overHeroBackdrop = over);
                  }
                }
              }
              return false;
            },
            child: SingleChildScrollView(
              key: const Key('ev_phone_home_scroll'),
              controller: _scrollController,
              padding: EdgeInsets.only(
                bottom:
                    PhoneMetrics.tabBarClearance +
                    MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (heroes.length > 1)
                    SizedBox(
                      height: heroMinHeight,
                      child: PageView.builder(
                        key: const Key('ev_phone_hero_pager'),
                        controller: _heroPageController,
                        itemCount: heroes.length,
                        onPageChanged: (idx) {
                          if (_programmaticJump) return;
                          if (idx != _localHeroIndex) {
                            _swapToken++;
                            setState(() {
                              _heroSwapDirection =
                                  idx >= _localHeroIndex ? 1 : -1;
                              _localHeroIndex = idx;
                            });
                            widget.onSelectHeroIndex?.call(idx);
                            _prefetchAdjacentHeroes(idx);
                          }
                        },
                        itemBuilder: (context, index) => _buildHeroSlide(
                          theme,
                          heroes[index],
                          heroMinHeight: heroMinHeight,
                          topBarClearance: topBarClearance,
                          isActive: index == activeIdx,
                        ),
                      ),
                    )
                  else if (hero != null)
                    _buildHeroSlide(
                      theme,
                      hero,
                      heroMinHeight: heroMinHeight,
                      topBarClearance: topBarClearance,
                      isActive: true,
                    )
                  else
                    SizedBox(height: topBarClearance),
                  // Continue watching (excluding hero item)
                  if (state.continueWatching.isNotEmpty)
                    PhoneStaggeredEntrance(
                      index: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PhoneSectionHeader(
                            title: state.continueWatchingTitle,
                            showChevron: widget.onTapContinueAll != null,
                            onTap: widget.onTapContinueAll,
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: continueRailH,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: PhoneMetrics.pagePadding,
                              ),
                              itemCount: state.continueWatching.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 12),
                              itemBuilder: (context, index) {
                                final item = state.continueWatching[index];
                                return PhonePressScale(
                                  child: GestureDetector(
                                    key: Key('ev_phone_continue_card_$index'),
                                    onTap: () => widget.onTapResumeItem?.call(item.card),
                                    child: SizedBox(
                                      width: continueCardW,
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          PhoneThumb(
                                            image:
                                                item.thumb ??
                                                resolveArtworkImage(
                                                  item.card.art.landscape,
                                                  physicalWidth:
                                                      (continueCardW *
                                                              MediaQuery.devicePixelRatioOf(
                                                                context,
                                                              ))
                                                          .round(),
                                                ),
                                            fallbackTitle:
                                                item.card.art.landscape.fallbackTitle
                                                        .isNotEmpty
                                                    ? item
                                                        .card
                                                        .art
                                                        .landscape
                                                        .fallbackTitle
                                                    : item.card.title,
                                            fallbackColor:
                                                item.card.art.landscape.fallbackColor,
                                            width: continueCardW,
                                            progress: item.progress,
                                          ),
                                          const SizedBox(height: 8),
                                          Text.rich(
                                            TextSpan(
                                              children: [
                                                TextSpan(
                                                  text: item.card.title,
                                                  style: PhoneText.body(
                                                    theme,
                                                    size: 15,
                                                    weight: FontWeight.w600,
                                                  ),
                                                ),
                                                if (item.subtitle.isNotEmpty) ...[
                                                  const TextSpan(text: ' '),
                                                  TextSpan(
                                                    text: item.subtitle,
                                                    style: PhoneText.meta(
                                                      theme,
                                                      size: 14,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  // Shelves
                  for (final shelf in state.shelves) ...[
                    const SizedBox(height: 18),
                    PhoneSectionHeader(
                      title: shelf.title,
                      leadingIcon: shelf.icon,
                      onTap: () => widget.onTapShelf?.call(shelf.id),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 174,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: PhoneMetrics.pagePadding,
                        ),
                        itemCount: shelf.items.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final card = shelf.items[index];
                          return PhonePoster(
                            image: resolveArtworkImage(
                              card.art.poster,
                              physicalWidth:
                                  (116 * MediaQuery.devicePixelRatioOf(context))
                                      .round(),
                            ),
                            fallbackTitle:
                                card.art.poster.fallbackTitle.isNotEmpty
                                    ? card.art.poster.fallbackTitle
                                    : card.title,
                            fallbackColor: card.art.poster.fallbackColor,
                            width: 116,
                            onTap: () => widget.onTapCard?.call(card),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          PhoneTopBarBackdropShield(
            scrollOffsetListenable: _scrollOffsetNotifier,
          ),
        ],
      ),
    );
  }
}

class _HeroLogoShadow extends StatelessWidget {
  const _HeroLogoShadow({required this.logo});

  final ImageProvider<Object> logo;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Transform.translate(
      offset: const Offset(0, 1),
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 4, sigmaY: 4),
        child: ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Color.fromRGBO(20, 20, 19, 0.60),
            BlendMode.srcIn,
          ),
          child: Image(
            image: logo,
            height: 68,
            fit: BoxFit.contain,
            alignment: Alignment.bottomLeft,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
}

class _HeroMetaRow extends StatelessWidget {
  const _HeroMetaRow({
    this.score,
    this.items = const [],
  });

  final String? score;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final dividerColor = theme.isPaper
        ? const Color(0xFFD1CFC5)
        : theme.ink.withValues(alpha: 0.24);
    final starColor = theme.isPaper
        ? const Color(0xFFD97757)
        : const Color(0xFFF5B73B);
    final pillBg = theme.isPaper
        ? const Color(0xFFF0EEE6)
        : const Color.fromRGBO(255, 255, 255, 0.14);

    final children = <Widget>[];
    if (score != null && score!.isNotEmpty) {
      children.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(EvIcons.star, size: 13, color: starColor, active: false),
              const SizedBox(width: 4),
              Text(
                score!,
                style: PhoneText.body(
                  theme,
                  size: 14,
                  weight: FontWeight.w700,
                  color: theme.ink,
                  tabular: true,
                ),
              ),
            ],
          ),
        ),
      );
    }
    for (final item in items) {
      if (children.isNotEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Container(
              width: 1,
              height: 12,
              color: dividerColor,
            ),
          ),
        );
      }
      children.add(
        Text(
          item,
          style: PhoneText.body(
            theme,
            size: 14,
            color: PhoneColors.subtle(theme),
            tabular: true,
          ),
        ),
      );
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 6,
      children: children,
    );
  }
}

class _HomeLoadingBody extends StatelessWidget {
  const _HomeLoadingBody({required this.state});

  final PhoneHomeState state;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 340,
          child: PhoneSkeleton(width: 200, height: 64, borderRadius: 10),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 416,
          child: PhoneSkeleton(width: 220, height: 18, borderRadius: 6),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: 446,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhoneSkeleton(width: 340, height: 14, borderRadius: 6),
              SizedBox(height: 6),
              PhoneSkeleton(width: 240, height: 14, borderRadius: 6),
            ],
          ),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 496,
          child: Row(
            children: [
              PhoneSkeleton(width: 52, height: 52, borderRadius: 26),
              SizedBox(width: 10),
              PhoneSkeleton(width: 44, height: 44, borderRadius: 22),
              SizedBox(width: 10),
              PhoneSkeleton(width: 44, height: 44, borderRadius: 22),
              SizedBox(width: 10),
              PhoneSkeleton(width: 44, height: 44, borderRadius: 22),
            ],
          ),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 576,
          child: PhoneSkeleton(width: 110, height: 22, borderRadius: 6),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          right: 0,
          top: 612,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: NeverScrollableScrollPhysics(),
            child: Row(
              children: [
                PhoneSkeleton(width: 200, height: 113, borderRadius: 12),
                SizedBox(width: 10),
                PhoneSkeleton(width: 200, height: 113, borderRadius: 12),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HomeErrorBody extends StatelessWidget {
  const _HomeErrorBody({
    required this.state,
    this.onRetry,
    this.onOpenDownloads,
  });

  final PhoneHomeState state;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenDownloads;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const PhoneAmbient(),
        Positioned(
          left: 0,
          right: 0,
          top: 230,
          child: PhoneEmptyState(
            illustration: EvIcons.illPlug,
            illustrationSize: 96,
            title: state.errorTitle ?? '连不上服务器',
            message: state.errorDetails,
            actions: [
              PhoneButton(
                label: '重试',
                icon: EvIcons.refresh,
                style: PhoneButtonStyle.primary,
                expand: true,
                onTap: onRetry,
              ),
              if (state.offlineDownloadCount > 0) ...[
                const SizedBox(height: 12),
                PhoneButton(
                  label: '看已下载 · ${state.offlineDownloadCount}',
                  icon: EvIcons.download,
                  style: PhoneButtonStyle.ghost,
                  expand: true,
                  onTap: onOpenDownloads,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HomeEmptyBody extends StatelessWidget {
  const _HomeEmptyBody({
    required this.state,
    this.onSwitchUser,
  });

  final PhoneHomeState state;
  final VoidCallback? onSwitchUser;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const PhoneAmbient(),
        Positioned(
          left: 0,
          right: 0,
          top: 250,
          child: PhoneEmptyState(
            illustration: EvIcons.illSofa,
            illustrationSize: 104,
            title: '片库还是空的',
            message: state.emptySubtitle,
            actions: [
              PhoneButton(
                label: '换个用户',
                icon: EvIcons.users,
                style: PhoneButtonStyle.ghost,
                onTap: onSwitchUser,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Read-only cached home preview rendered below [PhoneOfflineNoticePage] when
/// the device is offline and cached zones or cached home shelves are available.
class PhoneOfflineCachedHomeContent extends StatelessWidget {
  const PhoneOfflineCachedHomeContent({
    super.key,
    this.zones = const [],
    this.shelves = const [],
  });

  final List<ZoneTile> zones;
  final List<HomeShelf> shelves;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Opacity(
      opacity: 0.78,
      child: Column(
        key: const Key('ev_phone_offline_cached_home'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (zones.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: PhoneMetrics.pagePadding,
              ),
              child: Text(
                '片库分区（离线缓存）',
                key: const Key('ev_phone_offline_cached_zones_header'),
                style: PhoneText.listHead(theme),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: PhoneMetrics.pagePadding,
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final z in zones)
                    Container(
                      key: Key('ev_phone_offline_cached_zone_${z.id}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: PhoneColors.card(theme),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: theme.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PhoneZoneIcon(
                            EvIcons.byKey(z.iconKey),
                            size: 16,
                            color: PhoneColors.mutedFg(theme),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            z.name,
                            style: PhoneText.body(
                              theme,
                              size: 14,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
          for (final shelf in shelves)
            if (shelf.items.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: PhoneMetrics.pagePadding,
                ),
                child: Text(
                  shelf.title,
                  style: PhoneText.listHead(theme),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 196,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: PhoneMetrics.pagePadding,
                  ),
                  itemCount: shelf.items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final card = shelf.items[index];
                    return SizedBox(
                      width: 112,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PhonePoster(
                            width: 112,
                            fallbackTitle: card.title,
                            fallbackColor: card.art.poster.fallbackColor,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            card.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PhoneText.body(theme, size: 13),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
            ],
        ],
      ),
    );
  }
}
