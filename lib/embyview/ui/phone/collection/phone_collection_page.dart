import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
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
    this.progress,
    this.posterImage,
  });

  final MediaCard card;
  final String displayTitle;
  final String metaLine;
  final bool played;
  final double? progress;
  final ImageProvider<Object>? posterImage;
}

/// Immutable state for [PhoneCollectionPage].
@immutable
class PhoneCollectionState {
  const PhoneCollectionState({
    this.loading = false,
    this.errorTitle,
    this.errorDetails,
    this.title = '',
    this.metaLine = '',
    this.backdrop,
    this.logo,
    this.entries = const [],
    this.nextActionLabel,
    this.allPlayedLabel,
    this.allPlayed = false,
    this.saving = false,
    this.actionError,
    this.downloadBadge = 2,
  });

  final bool loading;
  final String? errorTitle;
  final String? errorDetails;
  final String title;
  final String metaLine;
  final ImageProvider<Object>? backdrop;
  final ImageProvider<Object>? logo;
  final List<PhoneCollectionEntry> entries;
  final String? nextActionLabel;
  final String? allPlayedLabel;
  final bool allPlayed;
  final bool saving;
  final String? actionError;
  final int downloadBadge;

  bool get showingError => !loading && errorTitle != null;
}

/// Phone collection detail page. Uses the collection Logo for the title when
/// available, falling back to monochrome `nav_box` icon + title text.
class PhoneCollectionPage extends StatelessWidget {
  const PhoneCollectionPage({
    super.key,
    required this.state,
    this.onBack,
    this.onShuffle,
    this.onPlayNext,
    this.onToggleAllPlayed,
    this.onTapEntry,
    this.onPlayEntry,
    this.onRetry,
  });

  final PhoneCollectionState state;
  final VoidCallback? onBack;
  final VoidCallback? onShuffle;
  final VoidCallback? onPlayNext;
  final VoidCallback? onToggleAllPlayed;
  final ValueChanged<MediaCard>? onTapEntry;
  final ValueChanged<MediaCard>? onPlayEntry;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (state.loading) {
      body = _CollectionLoadingBody(onBack: onBack);
    } else if (state.showingError) {
      body = _CollectionErrorBody(
        title: state.errorTitle!,
        details: state.errorDetails,
        onBack: onBack,
        onRetry: onRetry,
      );
    } else {
      body = _CollectionContentBody(
        state: state,
        onBack: onBack,
        onShuffle: onShuffle,
        onPlayNext: onPlayNext,
        onToggleAllPlayed: onToggleAllPlayed,
        onTapEntry: onTapEntry,
        onPlayEntry: onPlayEntry,
      );
    }

    return PhoneShellScaffold(
      showTabBar: false,
      bottomFadeHeight: 0,
      overlay: state.actionError != null
          ? Positioned(
              left: 20,
              right: 20,
              bottom: 24,
              child: Center(
                child: PhoneGlass(
                  borderRadius: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Builder(
                    builder: (ctx) => Text(
                      state.actionError!,
                      style: PhoneText.body(EvTheme.of(ctx), size: 14),
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: body,
    );
  }
}

class _CollectionContentBody extends StatefulWidget {
  const _CollectionContentBody({
    required this.state,
    this.onBack,
    this.onShuffle,
    this.onPlayNext,
    this.onToggleAllPlayed,
    this.onTapEntry,
    this.onPlayEntry,
  });

  final PhoneCollectionState state;
  final VoidCallback? onBack;
  final VoidCallback? onShuffle;
  final VoidCallback? onPlayNext;
  final VoidCallback? onToggleAllPlayed;
  final ValueChanged<MediaCard>? onTapEntry;
  final ValueChanged<MediaCard>? onPlayEntry;

  @override
  State<_CollectionContentBody> createState() => _CollectionContentBodyState();
}

class _CollectionContentBodyState extends State<_CollectionContentBody> {
  double _scrollOffset = 0;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final hasActions =
        state.nextActionLabel != null || state.allPlayedLabel != null;
    final backdropThreshold = math.max(30.0, 110.0 - topInset);
    final hasDarkTopBackdrop =
        state.backdrop != null && _scrollOffset < backdropThreshold;
    return PhoneSystemUiRegion(
      hasDarkTopBackdrop: hasDarkTopBackdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PhoneAmbientImage(image: state.backdrop, top: 0, height: 700, opacity: 0.50),
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.axis == Axis.vertical) {
                final next = n.metrics.pixels.clamp(0.0, 240.0);
                if ((next - _scrollOffset).abs() > 1.0) {
                  setState(() => _scrollOffset = next);
                }
              }
              return false;
            },
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom:
                    PhoneMetrics.tabBarClearance +
                    MediaQuery.paddingOf(context).bottom,
              ),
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
                          EvIconButton(
                            key: const Key('ev_phone_collection_back'),
                            icon: EvIcons.left,
                            size: PhoneMetrics.iconBtnSize,
                            iconSize: 22,
                            semanticLabel: '返回',
                            onPressed: widget.onBack,
                          ),
                          const Spacer(),
                          if (state.entries.isNotEmpty)
                            EvIconButton(
                              key: const Key('ev_phone_collection_shuffle'),
                              icon: EvIcons.shuffle,
                              size: PhoneMetrics.iconBtnSize,
                              iconSize: 22,
                              semanticLabel: '随机播放',
                              onPressed: widget.onShuffle,
                            ),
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
                                errorBuilder: (_, _, _) =>
                                    _CollectionTitleFallback(title: state.title),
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
              if (hasActions) ...[
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: PhoneMetrics.pagePadding,
                  ),
                  child: Row(
                    children: [
                      if (state.nextActionLabel != null)
                        Expanded(
                          child: PhoneButton(
                            key: const Key('ev_phone_collection_next'),
                            label: state.nextActionLabel!,
                            icon: EvIcons.play,
                            height: 44,
                            expand: true,
                            style: PhoneButtonStyle.primary,
                            onTap: widget.onPlayNext,
                          ),
                        ),
                      if (state.nextActionLabel != null &&
                          state.allPlayedLabel != null)
                        const SizedBox(width: 10),
                      if (state.allPlayedLabel != null)
                        PhoneButton(
                          key: const Key('ev_phone_collection_all_played'),
                          label: state.saving ? '处理中…' : state.allPlayedLabel!,
                          icon: state.allPlayed ? EvIcons.ok : EvIcons.check,
                          height: 44,
                          style: PhoneButtonStyle.secondary,
                          textColor: state.allPlayed
                              ? PhoneColors.success(theme)
                              : null,
                          onTap: state.saving ? null : widget.onToggleAllPlayed,
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (state.entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 64),
                  child: PhoneEmptyState(
                    illustration: EvIcons.illEmpty,
                    illustrationSize: 88,
                    title: '这个合集里还没有影片',
                  ),
                )
              else
                for (var i = 0; i < state.entries.length; i++)
                  _CollectionRow(
                    index: i + 1,
                    entry: state.entries[i],
                    onTap: () => widget.onTapEntry?.call(state.entries[i].card),
                    onPlay: widget.onPlayEntry == null
                        ? null
                        : () => widget.onPlayEntry!.call(state.entries[i].card),
                  ),
            ],
          ),
        ),
        ),
      ],
      ),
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
    this.onPlay,
  });

  final int index;
  final PhoneCollectionEntry entry;
  final VoidCallback? onTap;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      key: Key('ev_phone_collection_entry_${entry.card.id}'),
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
              image: entry.posterImage ?? resolveArtworkImage(entry.card.art.poster),
              fallbackTitle: entry.displayTitle,
              width: 64,
              played: entry.played,
              progress: entry.progress,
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
            if (onPlay != null) ...[
              const SizedBox(width: 8),
              EvIconButton(
                key: Key('ev_phone_collection_play_${entry.card.id}'),
                icon: EvIcons.play,
                size: 36,
                iconSize: 16,
                semanticLabel: '播放 ${entry.displayTitle}',
                onPressed: onPlay,
              ),
            ],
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
          child: EvIconButton(
            icon: EvIcons.left,
            size: PhoneMetrics.iconBtnSize,
            iconSize: 22,
            semanticLabel: '返回',
            onPressed: onBack,
          ),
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

class _CollectionErrorBody extends StatelessWidget {
  const _CollectionErrorBody({
    required this.title,
    this.details,
    this.onBack,
    this.onRetry,
  });

  final String title;
  final String? details;
  final VoidCallback? onBack;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const PhoneAmbient(),
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: EvIconButton(
            icon: EvIcons.left,
            size: PhoneMetrics.iconBtnSize,
            iconSize: 22,
            semanticLabel: '返回',
            onPressed: onBack,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 240,
          child: PhoneEmptyState(
            illustration: EvIcons.illPlug,
            illustrationSize: 96,
            title: title,
            message: details,
            actions: [
              if (onRetry != null)
                PhoneButton(
                  key: const Key('ev_phone_collection_retry'),
                  label: '重试',
                  icon: EvIcons.retry,
                  style: PhoneButtonStyle.primary,
                  onTap: onRetry,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
