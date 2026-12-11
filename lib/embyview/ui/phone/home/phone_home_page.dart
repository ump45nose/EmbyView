import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

/// Zone shortcut chip displayed at the top of the phone home page.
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

/// Hero spotlight item on the phone home page.
@immutable
class PhoneHomeHero {
  const PhoneHomeHero({
    required this.card,
    required this.metaLine,
    required this.actionLabel,
    this.progress = 0,
    this.backdrop,
    this.logo,
    this.inWatchlist = false,
  });

  final MediaCard card;
  final String metaLine;
  final String actionLabel;
  final double progress;
  final ImageProvider<Object>? backdrop;
  final ImageProvider<Object>? logo;
  final bool inWatchlist;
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

/// Newly added shelf section on the phone home page.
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
    this.heroCount = 5,
    this.heroIndex = 0,
    this.continueWatching = const [],
    this.shelves = const [],
    this.downloadBadge = 0,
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
  final int heroCount;
  final int heroIndex;
  final List<PhoneHomeResumeItem> continueWatching;
  final List<PhoneHomeShelf> shelves;
  final int downloadBadge;

  bool get showingError => errorTitle != null;
}

/// Phone home browse page (pure presentation).
class PhoneHomePage extends StatelessWidget {
  const PhoneHomePage({
    super.key,
    required this.state,
    this.onSelectTab,
    this.onSelectZone,
    this.onTapUser,
    this.onPlayHero,
    this.onTapHero,
    this.onSelectHeroIndex,
    this.onToggleHeroWatchlist,
    this.onTapContinueAll,
    this.onTapResumeItem,
    this.onTapShelf,
    this.onTapCard,
    this.onRetry,
    this.onOpenDownloads,
    this.onSwitchUser,
  });

  final PhoneHomeState state;
  final ValueChanged<PhoneTab>? onSelectTab;
  final ValueChanged<String>? onSelectZone;
  final VoidCallback? onTapUser;
  final VoidCallback? onPlayHero;
  final VoidCallback? onTapHero;
  final ValueChanged<int>? onSelectHeroIndex;
  final VoidCallback? onToggleHeroWatchlist;
  final VoidCallback? onTapContinueAll;
  final ValueChanged<MediaCard>? onTapResumeItem;
  final ValueChanged<String>? onTapShelf;
  final ValueChanged<MediaCard>? onTapCard;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onSwitchUser;

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (state.loading) {
      content = _HomeLoadingBody(state: state);
    } else if (state.showingError) {
      content = _HomeErrorBody(
        state: state,
        onTapUser: onTapUser,
        onRetry: onRetry,
        onOpenDownloads: onOpenDownloads,
      );
    } else if (state.emptyLibraries) {
      content = _HomeEmptyBody(
        state: state,
        onTapUser: onTapUser,
        onSwitchUser: onSwitchUser,
      );
    } else {
      content = _HomeContentBody(
        state: state,
        onSelectZone: onSelectZone,
        onTapUser: onTapUser,
        onPlayHero: onPlayHero,
        onTapHero: onTapHero,
        onSelectHeroIndex: onSelectHeroIndex,
        onToggleHeroWatchlist: onToggleHeroWatchlist,
        onTapContinueAll: onTapContinueAll,
        onTapResumeItem: onTapResumeItem,
        onTapShelf: onTapShelf,
        onTapCard: onTapCard,
      );
    }

    return PhoneShellScaffold(
      currentTab: PhoneTab.home,
      onSelectTab: onSelectTab,
      downloadBadge: state.downloadBadge,
      bottomFadeHeight: (state.loading || state.showingError || state.emptyLibraries) ? 0 : 90,
      hasDarkTopBackdrop:
          !state.loading &&
          !state.showingError &&
          !state.emptyLibraries &&
          state.hero?.backdrop != null,
      body: content,
    );
  }
}

class _HomeContentBody extends StatelessWidget {
  const _HomeContentBody({
    required this.state,
    this.onSelectZone,
    this.onTapUser,
    this.onPlayHero,
    this.onTapHero,
    this.onSelectHeroIndex,
    this.onToggleHeroWatchlist,
    this.onTapContinueAll,
    this.onTapResumeItem,
    this.onTapShelf,
    this.onTapCard,
  });

  final PhoneHomeState state;
  final ValueChanged<String>? onSelectZone;
  final VoidCallback? onTapUser;
  final VoidCallback? onPlayHero;
  final VoidCallback? onTapHero;
  final ValueChanged<int>? onSelectHeroIndex;
  final VoidCallback? onToggleHeroWatchlist;
  final VoidCallback? onTapContinueAll;
  final ValueChanged<MediaCard>? onTapResumeItem;
  final ValueChanged<String>? onTapShelf;
  final ValueChanged<MediaCard>? onTapCard;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final hero = state.hero;

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 500,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hero?.backdrop != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 470,
                    child: Image(
                      image: hero!.backdrop!,
                      fit: BoxFit.cover,
                      alignment: const Alignment(0.24, 0),
                      errorBuilder: (_, _, _) => ColoredBox(color: PhoneColors.muted(theme)),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 120,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          theme.bg.withValues(alpha: 0.55),
                          theme.bg.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 230,
                  height: 250,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.45, 1.0],
                        colors: [
                          theme.bg.withValues(alpha: 0.0),
                          theme.bg.withValues(alpha: 0.70),
                          theme.bg,
                        ],
                      ),
                    ),
                  ),
                ),
                // Top bar: zone chips + avatar
                Positioned(
                  left: PhoneMetrics.topBarPaddingHorizontal,
                  right: PhoneMetrics.topBarPaddingHorizontal,
                  top: PhoneMetrics.topBarPaddingTop,
                  child: Row(
                    children: [
                      Expanded(
                        child: ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            stops: [0.0, 0.82, 1.0],
                            colors: [
                              Color(0xFFFFFFFF),
                              Color(0xFFFFFFFF),
                              Color(0x00FFFFFF),
                            ],
                          ).createShader(bounds),
                          blendMode: BlendMode.dstIn,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            child: Row(
                              children: [
                                for (var i = 0; i < state.zones.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  PhoneChip(
                                    label: state.zones[i].label,
                                    height: PhoneMetrics.topChipHeight,
                                    glass: true,
                                    selected: state.zones[i].id == state.selectedZoneId,
                                    padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
                                    leading: PhoneZoneIcon(
                                      state.zones[i].icon,
                                      size: 20,
                                      color: state.zones[i].id == state.selectedZoneId
                                          ? theme.bg
                                          : theme.ink,
                                    ),
                                    onTap: () => onSelectZone?.call(state.zones[i].id),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PhoneUserButton(
                        profileId: state.profileId,
                        size: 40,
                        onTap: onTapUser,
                      ),
                    ],
                  ),
                ),
                // Hero logo
                if (hero != null)
                  Positioned(
                    left: PhoneMetrics.pagePadding,
                    top: 300,
                    height: 76,
                    width: 250,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onTapHero,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: hero.logo != null
                            ? Image(
                                image: hero.logo!,
                                height: 76,
                                fit: BoxFit.contain,
                                alignment: Alignment.bottomLeft,
                                errorBuilder: (_, _, _) => Text(
                                  hero.card.title,
                                  maxLines: 2,
                                  style: PhoneText.title(theme, size: 32),
                                ),
                              )
                            : Text(
                                hero.card.title,
                                maxLines: 2,
                                style: PhoneText.title(theme, size: 32),
                              ),
                      ),
                    ),
                  ),
                // Hero meta line
                if (hero != null)
                  Positioned(
                    left: PhoneMetrics.pagePadding,
                    right: PhoneMetrics.pagePadding,
                    top: 388,
                    child: Text(
                      hero.metaLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.meta(theme, size: 15),
                    ),
                  ),
                // Hero action buttons
                if (hero != null)
                  Positioned(
                    left: PhoneMetrics.pagePadding,
                    right: PhoneMetrics.pagePadding,
                    top: 420,
                    child: Row(
                      children: [
                        Expanded(
                          child: PhoneButton(
                            label: hero.actionLabel,
                            icon: EvIcons.play,
                            iconSize: 20,
                            height: 48,
                            expand: true,
                            progress: hero.progress,
                            onTap: onPlayHero,
                          ),
                        ),
                        const SizedBox(width: 12),
                        PhoneIconButton(
                          icon: hero.inWatchlist ? EvIcons.check : EvIcons.plus,
                          size: 48,
                          iconSize: 22,
                          semanticLabel: '加入片单',
                          onTap: onToggleHeroWatchlist,
                        ),
                      ],
                    ),
                  ),
                // Hero carousel dots
                if (state.heroCount > 1)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 476,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < state.heroCount; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onSelectHeroIndex == null
                                ? null
                                : () => onSelectHeroIndex!(i),
                            child: Container(
                              width: i == state.heroIndex ? 18 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: theme.ink.withValues(
                                  alpha: i == state.heroIndex ? 0.90 : 0.30,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // Continue watching
          if (state.continueWatching.isNotEmpty) ...[
            PhoneSectionHeader(
              title: '继续观看',
              onTap: onTapContinueAll,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 146,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
                itemCount: state.continueWatching.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final item = state.continueWatching[index];
                  return GestureDetector(
                    onTap: () => onTapResumeItem?.call(item.card),
                    child: SizedBox(
                      width: 200,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PhoneThumb(
                            image: item.thumb ??
                                resolveArtworkImage(
                                  item.card.art.landscape,
                                  physicalWidth: (200 * MediaQuery.devicePixelRatioOf(context)).round(),
                                ),
                            fallbackTitle: item.card.art.landscape.fallbackTitle.isNotEmpty
                                ? item.card.art.landscape.fallbackTitle
                                : item.card.title,
                            fallbackColor: item.card.art.landscape.fallbackColor,
                            width: 200,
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
                                const TextSpan(text: ' '),
                                TextSpan(
                                  text: item.subtitle,
                                  style: PhoneText.meta(theme, size: 14),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          // Shelves
          for (final shelf in state.shelves) ...[
            const SizedBox(height: 18),
            PhoneSectionHeader(
              title: shelf.title,
              leadingIcon: shelf.icon,
              onTap: () => onTapShelf?.call(shelf.id),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 174,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
                itemCount: shelf.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final card = shelf.items[index];
                  return PhonePoster(
                    image: resolveArtworkImage(
                      card.art.poster,
                      physicalWidth: (116 * MediaQuery.devicePixelRatioOf(context)).round(),
                    ),
                    fallbackTitle: card.art.poster.fallbackTitle.isNotEmpty
                        ? card.art.poster.fallbackTitle
                        : card.title,
                    fallbackColor: card.art.poster.fallbackColor,
                    width: 116,
                    onTap: () => onTapCard?.call(card),
                  );
                },
              ),
            ),
          ],
        ],
      ),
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
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          right: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: Row(
            children: [
              const Expanded(
                child: Row(
                  children: [
                    PhoneSkeleton(width: 78, height: 40, borderRadius: 20),
                    SizedBox(width: 8),
                    PhoneSkeleton(width: 78, height: 40, borderRadius: 20),
                    SizedBox(width: 8),
                    PhoneSkeleton(width: 78, height: 40, borderRadius: 20),
                    SizedBox(width: 8),
                    Flexible(
                      child: PhoneSkeleton(width: 92, height: 40, borderRadius: 20),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const PhoneSkeleton(width: 40, height: 40, borderRadius: 20),
            ],
          ),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 300,
          child: PhoneSkeleton(width: 200, height: 70, borderRadius: 10),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 390,
          child: PhoneSkeleton(width: 150, height: 16, borderRadius: 6),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: 420,
          child: Row(
            children: [
              Expanded(child: PhoneSkeleton(height: 48, borderRadius: 24)),
              SizedBox(width: 12),
              PhoneSkeleton(width: 48, height: 48, borderRadius: 24),
            ],
          ),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 506,
          child: PhoneSkeleton(width: 110, height: 22, borderRadius: 6),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          right: 0,
          top: 542,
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
    this.onTapUser,
    this.onRetry,
    this.onOpenDownloads,
  });

  final PhoneHomeState state;
  final VoidCallback? onTapUser;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenDownloads;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const PhoneAmbient(),
        Positioned(
          right: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: PhoneUserButton(
            profileId: state.profileId,
            size: 40,
            onTap: onTapUser,
          ),
        ),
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
    this.onTapUser,
    this.onSwitchUser,
  });

  final PhoneHomeState state;
  final VoidCallback? onTapUser;
  final VoidCallback? onSwitchUser;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const PhoneAmbient(),
        Positioned(
          right: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: PhoneUserButton(
            profileId: state.profileId,
            size: 40,
            onTap: onTapUser,
          ),
        ),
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
