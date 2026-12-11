import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../network/phone_wifi_ask_sheet.dart';
import '../shell/phone_shell.dart';

enum PhoneEpisodeDownloadState {
  none,
  queued,
  downloading,
  paused,
  waitingWifi,
  downloaded,
  failed,
}

@immutable
class PhoneDetailAction {
  const PhoneDetailAction({
    required this.id,
    required this.icon,
    required this.label,
    this.highlightedSuccess = false,
  });

  final String id;
  final EvIconData icon;
  final String label;
  final bool highlightedSuccess;
}

@immutable
class PhoneDetailSeason {
  const PhoneDetailSeason({
    required this.id,
    required this.label,
    this.progressText,
    this.completed = false,
  });

  final String id;
  final String label;
  final String? progressText;
  final bool completed;
}

@immutable
class PhoneDetailEpisode {
  const PhoneDetailEpisode({
    required this.id,
    required this.number,
    required this.title,
    required this.meta,
    this.still,
    this.played = false,
    this.isCurrent = false,
    this.progress,
    this.downloadState = PhoneEpisodeDownloadState.none,
    this.downloadPercent = 0,
  });

  final String id;
  final int number;
  final String title;
  final String meta;
  final ImageProvider<Object>? still;
  final bool played;
  final bool isCurrent;
  final double? progress;
  final PhoneEpisodeDownloadState downloadState;
  final int downloadPercent;
}

@immutable
class PhoneDetailCastMember {
  const PhoneDetailCastMember({
    required this.id,
    required this.name,
    required this.role,
    this.portrait,
  });

  final String id;
  final String name;
  final String role;
  final ImageProvider<Object>? portrait;
}

@immutable
class PhoneWifiAskState {
  const PhoneWifiAskState({
    this.title = '正在用移动网络',
    this.subtitle = '设置 · 只在 Wi-Fi 播放',
    this.playAnywayLabel = '这次照样播 · 约 6.3 GB / 时',
    this.queueDownloadLabel = '加入下载 · 连上 Wi-Fi 再下',
  });

  final String title;
  final String subtitle;
  final String playAnywayLabel;
  final String queueDownloadLabel;
}

/// Immutable state for [PhoneDetailPage], aligned with shared `DetailState`.
@immutable
class PhoneDetailState {
  const PhoneDetailState({
    this.loading = false,
    this.errorTitle,
    this.errorDetails,
    this.card,
    this.backdrop,
    this.logo,
    this.metaLine = '',
    this.techTags = const [],
    this.primaryLabel = '',
    this.primaryProgress,
    this.actions = const [],
    this.overview = '',
    this.seasons = const [],
    this.selectedSeasonIndex = 0,
    this.loadingEpisodes = false,
    this.episodes = const [],
    this.cast = const [],
    this.actionError,
    this.toastMessage,
    this.wifiAsk,
    this.downloadBadge = 2,
  });

  final bool loading;
  final String? errorTitle;
  final String? errorDetails;
  final MediaCard? card;
  final ImageProvider<Object>? backdrop;
  final ImageProvider<Object>? logo;
  final String metaLine;
  final List<String> techTags;
  final String primaryLabel;
  final double? primaryProgress;
  final List<PhoneDetailAction> actions;
  final String overview;
  final List<PhoneDetailSeason> seasons;
  final int selectedSeasonIndex;
  final bool loadingEpisodes;
  final List<PhoneDetailEpisode> episodes;
  final List<PhoneDetailCastMember> cast;
  final String? actionError;
  final String? toastMessage;
  final PhoneWifiAskState? wifiAsk;
  final int downloadBadge;

  bool get showingError => errorTitle != null;
  bool get isMovie => card?.kind == MediaKind.movie;
}

/// Phone media detail page (series / movie / loading / error / wifi-ask sheet).
class PhoneDetailPage extends StatelessWidget {
  const PhoneDetailPage({
    super.key,
    required this.state,
    this.onBack,
    this.onMore,
    this.onPlay,
    this.onAction,
    this.onSelectSeason,
    this.onTapEpisode,
    this.onDownloadEpisode,
    this.onTapCast,
    this.onRetry,
    this.onWifiPlayAnyway,
    this.onWifiQueueDownload,
    this.onWifiCancel,
    this.onSelectTab,
  });

  final PhoneDetailState state;
  final VoidCallback? onBack;
  final VoidCallback? onMore;
  final VoidCallback? onPlay;
  final ValueChanged<String>? onAction;
  final ValueChanged<int>? onSelectSeason;
  final ValueChanged<PhoneDetailEpisode>? onTapEpisode;
  final ValueChanged<PhoneDetailEpisode>? onDownloadEpisode;
  final ValueChanged<PhoneDetailCastMember>? onTapCast;
  final VoidCallback? onRetry;
  final VoidCallback? onWifiPlayAnyway;
  final VoidCallback? onWifiQueueDownload;
  final VoidCallback? onWifiCancel;
  final ValueChanged<PhoneTab>? onSelectTab;

  @override
  Widget build(BuildContext context) {
    final showTabBar = state.wifiAsk == null;
    final Widget body;
    if (state.loading) {
      body = _DetailLoadingBody(onBack: onBack);
    } else if (state.showingError) {
      body = _DetailErrorBody(
        title: state.errorTitle ?? '详情没加载出来',
        details: state.errorDetails,
        onBack: onBack,
        onRetry: onRetry,
      );
    } else if (state.isMovie) {
      body = _DetailMovieBody(
        state: state,
        onBack: onBack,
        onMore: onMore,
        onPlay: onPlay,
        onAction: onAction,
        onTapCast: onTapCast,
      );
    } else {
      body = _DetailSeriesBody(
        state: state,
        onBack: onBack,
        onMore: onMore,
        onPlay: onPlay,
        onAction: onAction,
        onSelectSeason: onSelectSeason,
        onTapEpisode: onTapEpisode,
        onDownloadEpisode: onDownloadEpisode,
      );
    }

    return PhoneShellScaffold(
      currentTab: PhoneTab.library,
      onSelectTab: onSelectTab,
      downloadBadge: state.downloadBadge,
      showTabBar: showTabBar,
      bottomFadeHeight: (state.loading || state.showingError) ? 0 : (state.isMovie ? 70 : 80),
      overlay: state.wifiAsk != null
          ? PhoneBottomSheetOverlay(
              onDismiss: onWifiCancel,
              child: _WifiAskSheetContent(
                ask: state.wifiAsk!,
                onPlayAnyway: onWifiPlayAnyway,
                onQueueDownload: onWifiQueueDownload,
                onCancel: onWifiCancel,
              ),
            )
          : state.toastMessage != null
          ? Positioned(
              left: 20,
              right: 20,
              bottom: showTabBar
                  ? PhoneMetrics.tabBarBottom +
                      PhoneMetrics.tabItemHeight +
                      PhoneMetrics.tabBarPadding * 2 +
                      12
                  : 20,
              child: Center(
                child: PhoneGlass(
                  borderRadius: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Builder(
                    builder: (ctx) => Text(
                      state.toastMessage!,
                      style: PhoneText.body(EvTheme.of(ctx), size: 15),
                    ),
                  ),
                ),
              ),
            )
          : state.actionError != null
          ? Positioned(
              left: 20,
              right: 20,
              bottom: 92,
              child: _ActionErrorBanner(message: state.actionError!),
            )
          : null,
      body: body,
    );
  }
}

class _DetailSeriesBody extends StatefulWidget {
  const _DetailSeriesBody({
    required this.state,
    this.onBack,
    this.onMore,
    this.onPlay,
    this.onAction,
    this.onSelectSeason,
    this.onTapEpisode,
    this.onDownloadEpisode,
  });

  final PhoneDetailState state;
  final VoidCallback? onBack;
  final VoidCallback? onMore;
  final VoidCallback? onPlay;
  final ValueChanged<String>? onAction;
  final ValueChanged<int>? onSelectSeason;
  final ValueChanged<PhoneDetailEpisode>? onTapEpisode;
  final ValueChanged<PhoneDetailEpisode>? onDownloadEpisode;

  @override
  State<_DetailSeriesBody> createState() => _DetailSeriesBodyState();
}

class _DetailSeriesBodyState extends State<_DetailSeriesBody> {
  double _scrollOffset = 0;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final topBarTop = math.max(PhoneMetrics.topBarPaddingTop, topInset + 8);
    final shieldOpacity = (_scrollOffset / 60.0).clamp(0.0, 1.0);
    final hasDarkTopBackdrop =
        state.backdrop != null &&
        (topInset > 0 ? shieldOpacity < 0.5 : _scrollOffset < 120.0);
    return PhoneSystemUiRegion(
      hasDarkTopBackdrop: hasDarkTopBackdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PhoneAmbientImage(image: state.backdrop, top: 0, height: 760, opacity: 0.55),
        NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.axis == Axis.vertical) {
              final next = n.metrics.pixels.clamp(0.0, 120.0);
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
                        top: 100,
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
                        top: topBarTop,
                        child: Row(
                          children: [
                            PhoneIconButton(icon: EvIcons.left, semanticLabel: '返回', onTap: widget.onBack),
                            const Spacer(),
                            PhoneIconButton(icon: EvIcons.more, semanticLabel: '更多', onTap: widget.onMore),
                          ],
                        ),
                      ),
                      Positioned(
                        left: PhoneMetrics.pagePadding,
                        top: 150,
                        height: 70,
                        width: 200,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: state.logo != null
                              ? Image(
                                  image: state.logo!,
                                  height: 70,
                                  fit: BoxFit.contain,
                                  alignment: Alignment.bottomLeft,
                                  errorBuilder: (_, _, _) => Text(
                                    state.card?.title ?? '',
                                    style: PhoneText.title(theme),
                                  ),
                                )
                              : Text(
                                  state.card?.title ?? '',
                                  style: PhoneText.title(theme),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        state.metaLine,
                        style: PhoneText.body(
                          theme,
                          size: 15,
                          color: PhoneColors.subtle(theme),
                          tabular: true,
                        ),
                      ),
                      const SizedBox(height: 16),
                      PhoneButton(
                        label: state.primaryLabel,
                        icon: EvIcons.play,
                        iconSize: 20,
                        height: PhoneMetrics.buttonLargeHeight,
                        expand: true,
                        progress: state.primaryProgress,
                        onTap: widget.onPlay,
                      ),
                      const SizedBox(height: 14),
                      _ActionRow(
                        actions: state.actions,
                        iconSize: 24,
                        onAction: widget.onAction,
                      ),
                      if (state.overview.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          state.overview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PhoneText.body(
                            theme,
                            size: 15,
                            color: PhoneColors.subtle(theme),
                            height: 1.45,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (state.seasons.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(left: PhoneMetrics.pagePadding, right: 16),
                      itemCount: state.seasons.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final s = state.seasons[index];
                        final selected = index == state.selectedSeasonIndex;
                        return PhoneChip(
                          label: s.label,
                          count: s.progressText,
                          selected: selected,
                          trailing: s.completed
                              ? EvIcon(
                                  EvIcons.check,
                                  size: 16,
                                  color: selected ? theme.bg : theme.ink,
                                  active: false,
                                )
                              : null,
                          onTap: () => widget.onSelectSeason?.call(index),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (state.loadingEpisodes && state.episodes.isEmpty)
                  for (var i = 0; i < 3; i++)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: PhoneMetrics.pagePadding,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          PhoneSkeleton(width: 144, height: 81, borderRadius: 12),
                          SizedBox(width: 14),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              PhoneSkeleton(width: 130, height: 16, borderRadius: 6),
                              SizedBox(height: 8),
                              PhoneSkeleton(width: 70, height: 14, borderRadius: 6),
                            ],
                          ),
                        ],
                      ),
                    )
                else
                  for (final ep in state.episodes)
                    _EpisodeRow(
                      episode: ep,
                      onTap: () => widget.onTapEpisode?.call(ep),
                      onDownload: () => widget.onDownloadEpisode?.call(ep),
                    ),
              ],
            ),
          ),
        ),
        if (topInset > 0 && shieldOpacity > 0)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: topInset + 14,
            child: IgnorePointer(
              child: Opacity(
                opacity: shieldOpacity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, topInset / (topInset + 14), 1.0],
                      colors: [
                        theme.bg,
                        theme.bg,
                        theme.bg.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
      ),
    );
  }
}

class _DetailMovieBody extends StatefulWidget {
  const _DetailMovieBody({
    required this.state,
    this.onBack,
    this.onMore,
    this.onPlay,
    this.onAction,
    this.onTapCast,
  });

  final PhoneDetailState state;
  final VoidCallback? onBack;
  final VoidCallback? onMore;
  final VoidCallback? onPlay;
  final ValueChanged<String>? onAction;
  final ValueChanged<PhoneDetailCastMember>? onTapCast;

  @override
  State<_DetailMovieBody> createState() => _DetailMovieBodyState();
}

class _DetailMovieBodyState extends State<_DetailMovieBody> {
  double _scrollOffset = 0;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final topBarTop = math.max(PhoneMetrics.topBarPaddingTop, topInset + 8);
    final shieldOpacity = (_scrollOffset / 60.0).clamp(0.0, 1.0);
    final hasDarkTopBackdrop =
        state.backdrop != null &&
        (topInset > 0 ? shieldOpacity < 0.5 : _scrollOffset < 120.0);
    return PhoneSystemUiRegion(
      hasDarkTopBackdrop: hasDarkTopBackdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!theme.isPaper)
            PhoneAmbientImage(image: state.backdrop, top: 0, height: 700, opacity: 0.45),
        NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.axis == Axis.vertical) {
              final next = n.metrics.pixels.clamp(0.0, 120.0);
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
                  height: 219,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (state.backdrop != null)
                        Image(
                          image: state.backdrop!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(color: PhoneColors.muted(theme)),
                        ),
                      Positioned(
                        left: PhoneMetrics.topBarPaddingHorizontal,
                        right: PhoneMetrics.topBarPaddingHorizontal,
                        top: topBarTop,
                        child: Row(
                          children: [
                            PhoneIconButton(icon: EvIcons.left, semanticLabel: '返回', onTap: widget.onBack),
                            const Spacer(),
                            PhoneIconButton(icon: EvIcons.more, semanticLabel: '更多', onTap: widget.onMore),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  PhoneMetrics.pagePadding,
                  21,
                  PhoneMetrics.pagePadding,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.card?.title ?? '',
                      style: PhoneText.title(theme, size: 34),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      state.metaLine,
                      style: PhoneText.body(
                        theme,
                        size: 15,
                        color: PhoneColors.subtle(theme),
                        tabular: true,
                      ),
                    ),
                    if (state.techTags.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final t in state.techTags) PhoneTag(t),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),
                    PhoneButton(
                      label: state.primaryLabel,
                      icon: EvIcons.play,
                      iconSize: 20,
                      height: PhoneMetrics.buttonLargeHeight,
                      expand: true,
                      progress: state.primaryProgress,
                      onTap: widget.onPlay,
                    ),
                    const SizedBox(height: 14),
                    _ActionRow(
                      actions: state.actions,
                      iconSize: 26,
                      onAction: widget.onAction,
                    ),
                    if (state.overview.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text(
                        state.overview,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: PhoneText.body(
                          theme,
                          size: 15,
                          color: PhoneColors.subtle(theme),
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (state.cast.isNotEmpty) ...[
                const SizedBox(height: 28),
                const PhoneSectionHeader(title: '演员'),
                const SizedBox(height: 12),
                SizedBox(
                  height: 132,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
                    itemCount: state.cast.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final member = state.cast[index];
                      return GestureDetector(
                        onTap: () => widget.onTapCast?.call(member),
                        child: SizedBox(
                          width: 76,
                          child: Column(
                            children: [
                              ClipOval(
                                child: Container(
                                  width: 76,
                                  height: 76,
                                  color: PhoneColors.muted(theme),
                                  child: member.portrait != null
                                      ? Image(
                                          image: member.portrait!,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Center(
                                            child: EvIcon(
                                              EvIcons.user,
                                              size: 32,
                                              color: PhoneColors.mutedFg(theme),
                                              active: false,
                                            ),
                                          ),
                                        )
                                      : Center(
                                          child: EvIcon(
                                            EvIcons.user,
                                            size: 32,
                                            color: PhoneColors.mutedFg(theme),
                                            active: false,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                member.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: PhoneText.body(theme, size: 14),
                              ),
                              Text(
                                member.role,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: PhoneText.meta(theme, size: 14),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        ),
        if (topInset > 0 && shieldOpacity > 0)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: topInset + 14,
            child: IgnorePointer(
              child: Opacity(
                opacity: shieldOpacity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, topInset / (topInset + 14), 1.0],
                      colors: [
                        theme.bg,
                        theme.bg,
                        theme.bg.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.actions,
    required this.iconSize,
    this.onAction,
  });

  final List<PhoneDetailAction> actions;
  final double iconSize;
  final ValueChanged<String>? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Row(
      children: [
        for (final a in actions)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onAction?.call(a.id),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvIcon(
                    a.icon,
                    size: iconSize,
                    color: a.highlightedSuccess
                        ? PhoneColors.success(theme)
                        : PhoneColors.subtle(theme),
                    active: false,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    a.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(
                      theme,
                      size: 14,
                      color: a.highlightedSuccess
                          ? PhoneColors.success(theme)
                          : PhoneColors.subtle(theme),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _EpisodeDownloadRing extends StatelessWidget {
  const _EpisodeDownloadRing({
    required this.percent,
    required this.paused,
  });

  final int percent;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return SizedBox(
      width: 34,
      height: 34,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(34, 34),
            painter: _EpisodeRingPainter(
              progress: (percent / 100.0).clamp(0.0, 1.0),
              trackColor: PhoneColors.track(theme),
              arcColor: theme.ink,
            ),
          ),
          if (paused)
            EvIcon(
              EvIcons.play,
              size: 14,
              color: theme.ink,
              active: false,
            )
          else
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: theme.ink,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}

class _EpisodeRingPainter extends CustomPainter {
  const _EpisodeRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  final double progress;
  final Color trackColor;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 2.6;
    final rect = Offset.zero & size;
    final paintRect = rect.deflate(stroke / 2);
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawOval(paintRect, trackPaint);
    if (progress > 0) {
      final arcPaint = Paint()
        ..color = arcColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        paintRect,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_EpisodeRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.arcColor != arcColor;
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.episode,
    this.onTap,
    this.onDownload,
  });

  final PhoneDetailEpisode episode;
  final VoidCallback? onTap;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final Widget trailing = switch (episode.downloadState) {
      PhoneEpisodeDownloadState.queued => GestureDetector(
          key: Key('ev_phone_ep_dl_${episode.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onDownload,
          child: Semantics(
            label: '排队中',
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: EvIcon(
                EvIcons.clock,
                size: 24,
                color: PhoneColors.mutedFg(theme),
                active: false,
              ),
            ),
          ),
        ),
      PhoneEpisodeDownloadState.downloading => GestureDetector(
          key: Key('ev_phone_ep_dl_${episode.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onDownload,
          child: _EpisodeDownloadRing(
            percent: episode.downloadPercent,
            paused: false,
          ),
        ),
      PhoneEpisodeDownloadState.paused => GestureDetector(
          key: Key('ev_phone_ep_dl_${episode.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onDownload,
          child: _EpisodeDownloadRing(
            percent: episode.downloadPercent,
            paused: true,
          ),
        ),
      PhoneEpisodeDownloadState.waitingWifi => GestureDetector(
          key: Key('ev_phone_ep_dl_${episode.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onDownload,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: EvIcon(
              EvIcons.wifi,
              size: 24,
              color: PhoneColors.warning(theme),
              active: false,
            ),
          ),
        ),
      PhoneEpisodeDownloadState.downloaded => GestureDetector(
          key: Key('ev_phone_ep_dl_${episode.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onDownload,
          child: EvIcon(
            EvIcons.ok,
            size: 26,
            color: PhoneColors.success(theme),
            active: false,
          ),
        ),
      PhoneEpisodeDownloadState.failed => GestureDetector(
          key: Key('ev_phone_ep_dl_${episode.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onDownload,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: EvIcon(
              EvIcons.refresh,
              size: 24,
              color: PhoneColors.destructive(theme),
              active: false,
            ),
          ),
        ),
      PhoneEpisodeDownloadState.none => GestureDetector(
          key: Key('ev_phone_ep_dl_${episode.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onDownload,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: EvIcon(
              EvIcons.download,
              size: 24,
              color: PhoneColors.mutedFg(theme),
              active: false,
            ),
          ),
        ),
    };

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 96,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
          child: Row(
            children: [
              PhoneThumb(
                image: episode.still,
                width: 144,
                played: episode.played,
                progress: episode.progress,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${episode.number} · ${episode.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.body(
                        theme,
                        size: 16,
                        weight: FontWeight.w600,
                        tabular: true,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      episode.meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.meta(
                        theme,
                        size: 14,
                        color: episode.isCurrent ? theme.ink : PhoneColors.mutedFg(theme),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailLoadingBody extends StatelessWidget {
  const _DetailLoadingBody({this.onBack});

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
          top: 160,
          child: PhoneSkeleton(width: 180, height: 56, borderRadius: 8),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 238,
          child: PhoneSkeleton(width: 260, height: 16, borderRadius: 6),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: 274,
          child: PhoneSkeleton(height: 52, borderRadius: 26),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: 350,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhoneSkeleton(width: 350, height: 14, borderRadius: 6),
              SizedBox(height: 8),
              PhoneSkeleton(width: 280, height: 14, borderRadius: 6),
            ],
          ),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 476,
          child: Row(
            children: [
              PhoneSkeleton(width: 88, height: 36, borderRadius: 18),
              SizedBox(width: 8),
              PhoneSkeleton(width: 88, height: 36, borderRadius: 18),
              SizedBox(width: 8),
              PhoneSkeleton(width: 110, height: 36, borderRadius: 18),
            ],
          ),
        ),
        for (var i = 0; i < 3; i++)
          Positioned(
            left: PhoneMetrics.pagePadding,
            top: 534.0 + i * 96,
            child: const Row(
              children: [
                PhoneSkeleton(width: 144, height: 81, borderRadius: 12),
                SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PhoneSkeleton(width: 130, height: 16, borderRadius: 6),
                    SizedBox(height: 8),
                    PhoneSkeleton(width: 70, height: 14, borderRadius: 6),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DetailErrorBody extends StatelessWidget {
  const _DetailErrorBody({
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
      children: [
        const PhoneAmbient(),
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: PhoneIconButton(icon: EvIcons.left, semanticLabel: '返回', onTap: onBack),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 250,
          child: PhoneEmptyState(
            illustration: EvIcons.illPlug,
            illustrationSize: 96,
            title: title,
            message: details,
            actions: [
              PhoneButton(
                label: '重试',
                icon: EvIcons.refresh,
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

class _WifiAskSheetContent extends StatelessWidget {
  const _WifiAskSheetContent({
    required this.ask,
    this.onPlayAnyway,
    this.onQueueDownload,
    this.onCancel,
  });

  final PhoneWifiAskState ask;
  final VoidCallback? onPlayAnyway;
  final VoidCallback? onQueueDownload;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return PhoneWifiAskSheetContent(
      data: PhoneWifiAskSheetData(
        title: ask.title,
        subtitle: ask.subtitle,
        playAnywayLabel: ask.playAnywayLabel,
        queueDownloadLabel: ask.queueDownloadLabel,
      ),
      onPlayAnyway: onPlayAnyway,
      onQueueDownload: onQueueDownload,
      onCancel: onCancel,
    );
  }
}

class _ActionErrorBanner extends StatelessWidget {
  const _ActionErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final danger = PhoneColors.destructive(theme);
    return PhoneGlass(
      borderRadius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          EvIcon(EvIcons.alert, size: 18, color: danger, active: false),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(theme, size: 14),
            ),
          ),
        ],
      ),
    );
  }
}
