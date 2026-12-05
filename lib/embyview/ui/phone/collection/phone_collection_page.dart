import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

@immutable
class PhoneCollectionEntry {
  const PhoneCollectionEntry({
    required this.card,
    required this.displayTitle,
    required this.metaLine,
    this.played = false,
  });

  final MediaCard card;
  final String displayTitle;
  final String metaLine;
  final bool played;
}

/// Immutable state for [PhoneCollectionPage].
@immutable
class PhoneCollectionState {
  const PhoneCollectionState({
    this.loading = false,
    this.title = '',
    this.metaLine = '',
    this.backdrop,
    this.logo,
    this.entries = const [],
    this.downloadBadge = 2,
  });

  final bool loading;
  final String title;
  final String metaLine;
  final ImageProvider<Object>? backdrop;
  final ImageProvider<Object>? logo;
  final List<PhoneCollectionEntry> entries;
  final int downloadBadge;
}

/// Phone collection detail page. Uses the collection Logo for the title when
/// available, falling back to monochrome `nav_box` icon + title text.
class PhoneCollectionPage extends StatelessWidget {
  const PhoneCollectionPage({
    super.key,
    required this.state,
    this.onBack,
    this.onShuffle,
    this.onTapEntry,
    this.onSelectTab,
  });

  final PhoneCollectionState state;
  final VoidCallback? onBack;
  final VoidCallback? onShuffle;
  final ValueChanged<MediaCard>? onTapEntry;
  final ValueChanged<PhoneTab>? onSelectTab;

  @override
  Widget build(BuildContext context) {
    return PhoneShellScaffold(
      currentTab: PhoneTab.library,
      onSelectTab: onSelectTab,
      downloadBadge: state.downloadBadge,
      bottomFadeHeight: state.loading ? 0 : 80,
      body: state.loading
          ? _CollectionLoadingBody(onBack: onBack)
          : _CollectionContentBody(
              state: state,
              onBack: onBack,
              onShuffle: onShuffle,
              onTapEntry: onTapEntry,
            ),
    );
  }
}

class _CollectionContentBody extends StatelessWidget {
  const _CollectionContentBody({
    required this.state,
    this.onBack,
    this.onShuffle,
    this.onTapEntry,
  });

  final PhoneCollectionState state;
  final VoidCallback? onBack;
  final VoidCallback? onShuffle;
  final ValueChanged<MediaCard>? onTapEntry;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        PhoneAmbientImage(image: state.backdrop, top: 0, height: 700, opacity: 0.50),
        SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 236,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (state.backdrop != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: 219,
                        child: Image(
                          image: state.backdrop!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(color: PhoneColors.muted(theme)),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 80,
                      height: 140,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [theme.bg.withValues(alpha: 0.0), theme.bg],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: PhoneMetrics.topBarPaddingHorizontal,
                      right: PhoneMetrics.topBarPaddingHorizontal,
                      top: PhoneMetrics.topBarPaddingTop,
                      child: Row(
                        children: [
                          PhoneIconButton(icon: EvIcons.left, semanticLabel: '返回', onTap: onBack),
                          const Spacer(),
                          PhoneIconButton(icon: EvIcons.shuffle, semanticLabel: '随机播放', onTap: onShuffle),
                        ],
                      ),
                    ),
                    Positioned(
                      left: PhoneMetrics.pagePadding,
                      right: PhoneMetrics.pagePadding,
                      top: 164,
                      height: 62,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: state.logo != null
                            ? Image(
                                image: state.logo!,
                                height: 62,
                                fit: BoxFit.contain,
                                alignment: Alignment.bottomLeft,
                                errorBuilder: (_, _, _) => _CollectionTitleFallback(title: state.title),
                              )
                            : _CollectionTitleFallback(title: state.title),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
                child: Text(
                  state.metaLine,
                  style: PhoneText.meta(theme, size: 15),
                ),
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < state.entries.length; i++)
                _CollectionRow(
                  index: i + 1,
                  entry: state.entries[i],
                  onTap: () => onTapEntry?.call(state.entries[i].card),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CollectionTitleFallback extends StatelessWidget {
  const _CollectionTitleFallback({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PhoneZoneIcon(EvIcons.navBox, size: 28, color: theme.ink),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PhoneText.title(theme),
          ),
        ),
      ],
    );
  }
}

class _CollectionRow extends StatelessWidget {
  const _CollectionRow({
    required this.index,
    required this.entry,
    this.onTap,
  });

  final int index;
  final PhoneCollectionEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: PhoneMetrics.pagePadding,
          vertical: 8,
        ),
        child: Row(
          children: [
            PhonePoster(
              image: resolveArtworkImage(entry.card.art.poster),
              width: 64,
              played: entry.played,
              compactBadge: true,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(theme, size: 16, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    entry.metaLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              index.toString().padLeft(2, '0'),
              style: PhoneText.title(
                theme,
                size: 26,
                color: PhoneColors.faint(theme),
              ).copyWith(fontFeatures: PhoneMetrics.tabularNums),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollectionLoadingBody extends StatelessWidget {
  const _CollectionLoadingBody({this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: PhoneSkeleton(height: 219, borderRadius: 0),
        ),
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: PhoneIconButton(icon: EvIcons.left, semanticLabel: '返回', onTap: onBack),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 190,
          child: PhoneSkeleton(width: 180, height: 32, borderRadius: 8),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 238,
          child: PhoneSkeleton(width: 200, height: 15, borderRadius: 6),
        ),
        for (var i = 0; i < 5; i++)
          Positioned(
            left: PhoneMetrics.pagePadding,
            top: 280.0 + i * 112,
            child: const Row(
              children: [
                PhoneSkeleton(width: 64, height: 96, borderRadius: 6),
                SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PhoneSkeleton(width: 140, height: 16, borderRadius: 6),
                    SizedBox(height: 8),
                    PhoneSkeleton(width: 180, height: 14, borderRadius: 6),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
