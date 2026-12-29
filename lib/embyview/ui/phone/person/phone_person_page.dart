import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

@immutable
class PhonePersonRoleChip {
  const PhonePersonRoleChip({
    required this.id,
    required this.label,
    required this.count,
    this.selected = false,
  });

  final String id;
  final String label;
  final String count;
  final bool selected;
}

/// Immutable state for [PhonePersonPage].
@immutable
class PhonePersonState {
  const PhonePersonState({
    this.loading = false,
    this.errorTitle,
    this.errorDetails,
    this.name = '',
    this.metaLine = '',
    this.portrait,
    this.roleChips = const [],
    this.sortLabel,
    this.works = const [],
    this.singleWorkHint,
    this.downloadBadge = 2,
    this.favorite = false,
    this.favoriteKnown = true,
    this.actionError,
  });

  final bool loading;
  final String? errorTitle;
  final String? errorDetails;
  final String name;
  final String metaLine;
  final ImageProvider<Object>? portrait;
  final List<PhonePersonRoleChip> roleChips;
  final String? sortLabel;
  final List<MediaCard> works;
  final String? singleWorkHint;
  final int downloadBadge;
  final bool favorite;
  final bool favoriteKnown;
  final String? actionError;

  bool get showingError => !loading && errorTitle != null;
}

/// Phone person detail page (with portrait or no-photo placeholder).
class PhonePersonPage extends StatelessWidget {
  const PhonePersonPage({
    super.key,
    required this.state,
    this.onBack,
    this.onSelectRole,
    this.onToggleSort,
    this.onTapWork,
    this.onRetry,
    this.onToggleFavorite,
  });

  final PhonePersonState state;
  final VoidCallback? onBack;
  final ValueChanged<String>? onSelectRole;
  final VoidCallback? onToggleSort;
  final ValueChanged<MediaCard>? onTapWork;
  final VoidCallback? onRetry;
  final VoidCallback? onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (state.loading) {
      body = _PersonLoadingBody(onBack: onBack);
    } else if (state.showingError) {
      body = _PersonErrorBody(
        title: state.errorTitle!,
        details: state.errorDetails,
        onBack: onBack,
        onRetry: onRetry,
      );
    } else {
      body = _PersonContentBody(
        state: state,
        onBack: onBack,
        onSelectRole: onSelectRole,
        onToggleSort: onToggleSort,
        onTapWork: onTapWork,
        onToggleFavorite: onToggleFavorite,
      );
    }

    return PhoneShellScaffold(
      showTabBar: false,
      bottomFadeHeight: 0,
      overlay: state.actionError == null
          ? null
          : Positioned(
              left: 20,
              right: 20,
              bottom: 28,
              child: PhoneActionErrorBanner(
                key: const Key('ev_phone_person_action_error'),
                message: state.actionError!,
              ),
            ),
      body: body,
    );
  }
}

class _PersonContentBody extends StatefulWidget {
  const _PersonContentBody({
    required this.state,
    this.onBack,
    this.onSelectRole,
    this.onToggleSort,
    this.onTapWork,
    this.onToggleFavorite,
  });

  final PhonePersonState state;
  final VoidCallback? onBack;
  final ValueChanged<String>? onSelectRole;
  final VoidCallback? onToggleSort;
  final ValueChanged<MediaCard>? onTapWork;
  final VoidCallback? onToggleFavorite;

  @override
  State<_PersonContentBody> createState() => _PersonContentBodyState();
}

class _PersonContentBodyState extends State<_PersonContentBody> {
  final PhoneScrollOffsetTracker _scrollOffset = PhoneScrollOffsetTracker();

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.cardRadius(theme);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final posterWidth = math.max(120, (112 * dpr).round());
    final topInset = MediaQuery.paddingOf(context).top;
    final backTop = math.max(PhoneMetrics.topBarPaddingTop, topInset + 8.0);

    return PhoneSystemUiRegion(
      hasDarkTopBackdrop: false,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (state.portrait != null)
            PhonePosterBackdrop(
              image: state.portrait,
              scrollOffsetListenable: _scrollOffset,
              baseBlur: 28,
              blurMax: 16,
              paperFadeStart: 0.0,
              paperFadeEnd: 0.36,
              cinemaFadeStart: 0.0,
              cinemaFadeEnd: 0.52,
            )
          else
            const PhoneAmbient(),
          PhoneScrollOffsetObserver(
            tracker: _scrollOffset,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      PhoneMetrics.pagePadding,
                      backTop + 56,
                      PhoneMetrics.pagePadding,
                      18,
                    ),
                    child: Row(
                      // Name, facts and heart share the portrait's bottom edge.
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(r),
                          child: Container(
                            key: const Key('ev_phone_person_portrait'),
                            width: 120,
                            height: 180,
                            color: PhoneColors.muted(theme),
                            alignment: Alignment.center,
                            child: state.portrait != null
                                ? Image(
                                    image: state.portrait!,
                                    width: 120,
                                    height: 180,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => EvIcon(
                                      EvIcons.user,
                                      size: 56,
                                      color: PhoneColors.mutedFg(theme),
                                      active: false,
                                    ),
                                  )
                                : EvIcon(
                                    EvIcons.user,
                                    size: 56,
                                    color: PhoneColors.mutedFg(theme),
                                    active: false,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                state.name,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: PhoneText.title(theme, size: 26),
                              ),
                              if (state.metaLine.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  state.metaLine,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: PhoneText.meta(theme, size: 15),
                                ),
                              ],
                              if (state.favoriteKnown) ...[
                                const SizedBox(height: 14),
                                PhoneMorphTransition(
                                  trigger: state.favorite,
                                  child: EvToggleIconButton.favorite(
                                    key: const Key('ev_phone_person_favorite'),
                                    value: state.favorite,
                                    size: 44,
                                    onImage: !theme.isPaper,
                                    onChanged: (_) => widget.onToggleFavorite?.call(),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Role chips
                  if (state.roleChips.isNotEmpty)
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.only(
                          left: PhoneMetrics.pagePadding,
                          right: 16,
                        ),
                        itemCount: state.roleChips.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final chip = state.roleChips[index];
                          return EvChip(
                            key: Key('ev_phone_person_role_${chip.id}'),
                            label: chip.label,
                            count: chip.count,
                            selected: chip.selected,
                            onPressed: () => widget.onSelectRole?.call(chip.id),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 18),
                  if (state.works.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 64),
                      child: PhoneEmptyState(
                        illustration: EvIcons.illEmpty,
                        illustrationSize: 88,
                        title: '片库里还没有相关作品',
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: PhoneMetrics.pagePadding,
                      ),
                      child: GridView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 10,
                          childAspectRatio: 2 / 3,
                        ),
                        itemCount: state.works.length,
                        itemBuilder: (context, index) {
                          final work = state.works[index];
                          return PhonePoster(
                            key: Key('ev_phone_person_work_${work.id}'),
                            image: resolveArtworkImage(
                              work.art.poster,
                              physicalWidth: posterWidth,
                            ),
                            fallbackTitle: work.title,
                            onTap: () => widget.onTapWork?.call(work),
                          );
                        },
                      ),
                    ),
                  if (state.singleWorkHint != null) ...[
                    const SizedBox(height: 36),
                    Center(
                      child: Text(
                        state.singleWorkHint!,
                        style: PhoneText.meta(theme, size: 15),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          PhoneTopBarBackdropShield(scrollOffsetListenable: _scrollOffset),
          Positioned(
            left: PhoneMetrics.topBarPaddingHorizontal,
            right: PhoneMetrics.topBarPaddingHorizontal,
            top: backTop,
            child: Row(
              children: [
                PhoneBackButton(
                  key: const Key('ev_phone_person_back'),
                  onPressed: widget.onBack,
                ),
                const Spacer(),
                if (state.sortLabel != null)
                  EvChip(
                    key: const Key('ev_phone_person_sort'),
                    label: state.sortLabel!,
                    onPressed: widget.onToggleSort,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonLoadingBody extends StatelessWidget {
  const _PersonLoadingBody({this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          left: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: PhoneBackButton(
            onPressed: onBack,
          ),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 100,
          child: PhoneSkeleton(width: 120, height: 180, borderRadius: 12),
        ),
        const Positioned(
          left: 156,
          top: 154,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhoneSkeleton(width: 160, height: 26, borderRadius: 8),
              SizedBox(height: 12),
              PhoneSkeleton(width: 120, height: 15, borderRadius: 6),
            ],
          ),
        ),
        const Positioned(
          left: PhoneMetrics.pagePadding,
          top: 304,
          child: Row(
            children: [
              PhoneSkeleton(width: 72, height: 36, borderRadius: 18),
              SizedBox(width: 8),
              PhoneSkeleton(width: 72, height: 36, borderRadius: 18),
              SizedBox(width: 8),
              PhoneSkeleton(width: 72, height: 36, borderRadius: 18),
            ],
          ),
        ),
        Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: 358,
          child: GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 14,
              crossAxisSpacing: 10,
              childAspectRatio: 2 / 3,
            ),
            itemCount: 6,
            itemBuilder: (_, _) => const PhoneSkeleton(height: 165, borderRadius: 8),
          ),
        ),
      ],
    );
  }
}

class _PersonErrorBody extends StatelessWidget {
  const _PersonErrorBody({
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
          child: PhoneBackButton(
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
                  key: const Key('ev_phone_person_retry'),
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
