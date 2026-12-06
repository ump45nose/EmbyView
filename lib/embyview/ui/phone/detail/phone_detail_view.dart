import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/detail/detail_logic.dart';
import '../shell/phone_shell.dart';
import 'phone_detail_mapping.dart';
import 'phone_detail_page.dart';

/// Stateful wiring view connecting [DetailLogic] to [PhoneDetailPage].
class PhoneDetailView extends StatefulWidget {
  const PhoneDetailView({
    super.key,
    required this.services,
    required this.itemId,
    this.onBack,
    this.onPlayTarget,
    this.onSelectTab,
  });

  final EmbyViewServices services;
  final String itemId;
  final VoidCallback? onBack;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})? onPlayTarget;
  final ValueChanged<PhoneTab>? onSelectTab;

  @override
  State<PhoneDetailView> createState() => _PhoneDetailViewState();
}

class _PhoneDetailViewState extends State<PhoneDetailView> {
  late DetailLogic _logic;

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  void _initLogic() {
    _logic = DetailLogic(services: widget.services, itemId: widget.itemId);
    unawaited(_logic.load());
  }

  @override
  void didUpdateWidget(PhoneDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId ||
        oldWidget.itemId != widget.itemId) {
      _logic.dispose();
      _initLogic();
    }
  }

  @override
  void dispose() {
    _logic.dispose();
    super.dispose();
  }

  void _onAction(String actionId) {
    switch (actionId) {
      case 'watchlist':
        unawaited(_logic.toggleFavorite());
      case 'played':
        unawaited(_logic.togglePlayed());
    }
  }

  void _onTapEpisode(PhoneDetailEpisode ep) {
    final eps = _logic.state.currentEpisodes?.episodes ?? const <EpisodeCard>[];
    final match = eps.where((e) => e.card.id == ep.id).firstOrNull;
    if (match == null) return;
    unawaited(widget.onPlayTarget?.call(_logic.episodeTarget(match), art: match.card.art));
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ListenableBuilder(
      listenable: _logic,
      builder: (context, _) {
        final s = _logic.state;
        final nextEp = _logic.nextUpEpisode;
        final pageState = mapPhoneDetailState(
          detail: s.detail,
          loading: s.loading,
          error: s.error,
          people: s.people,
          quality: s.quality,
          seasons: s.seasons,
          seasonIndex: s.seasonIndex,
          episodesBySeason: s.episodesBySeason,
          loadingEpisodes: s.loadingEpisodes,
          favorite: s.favorite,
          played: s.played,
          subtitleChipLabel: s.subtitleSelection.chipLabel,
          actionError: s.actionError,
          nextUpEpisodeId: nextEp?.card.id,
          nextUpSeasonNumber: _logic.nextUpSeasonNumber,
          nextUpEpisodeNumber: nextEp?.episodeNumber ??
              s.detail?.resume?.target.episodeNumber ??
              s.detail?.playTarget?.episodeNumber,
          nextUpResumePosition: nextEp?.resumePosition ?? s.detail?.resume?.position,
          nextUpDuration: nextEp?.card.duration ?? s.detail?.resume?.duration,
          devicePixelRatio: dpr,
        );
        return PhoneDetailPage(
          state: pageState,
          onBack: widget.onBack,
          onPlay: () => unawaited(
            widget.onPlayTarget?.call(
              _logic.primaryTarget(),
              art: s.detail?.card.art,
            ),
          ),
          onAction: _onAction,
          onSelectSeason: (index) => unawaited(_logic.selectSeason(index)),
          onTapEpisode: _onTapEpisode,
          onRetry: () => unawaited(_logic.load()),
          onSelectTab: widget.onSelectTab,
        );
      },
    );
  }
}
