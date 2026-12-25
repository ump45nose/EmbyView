import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/downloads.dart';
import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/detail/detail_logic.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/downloads/phone_mobile_network.dart';
import '../../../logic/player/mobile_network_playback.dart';
import '../../../logic/shared/playback_rules.dart';
import '../../components/components.dart';
import '../../detail/ev_version_picker.dart';
import '../../icons/ev_icons.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../network/phone_mobile_network.dart';
import 'phone_detail_mapping.dart';
import 'phone_detail_page.dart';

({EvDownloadPhase phase, double progress}) _detailDownloadInfo(
  PhoneDownloadedEntry? record,
) {
  if (record == null) {
    return (phase: EvDownloadPhase.idle, progress: 0.0);
  }
  return switch (record.status) {
    PhoneDownloadStatus.complete => (
      phase: EvDownloadPhase.downloaded,
      progress: 1.0,
    ),
    PhoneDownloadStatus.downloading ||
    PhoneDownloadStatus.queued ||
    PhoneDownloadStatus.paused ||
    PhoneDownloadStatus.waitingWifi => (
      phase: EvDownloadPhase.downloading,
      progress: record.progress.clamp(0.0, 1.0),
    ),
    PhoneDownloadStatus.failed => (phase: EvDownloadPhase.idle, progress: 0.0),
  };
}

/// Stateful wiring view connecting [DetailLogic] to [PhoneDetailPage].
class PhoneDetailView extends StatefulWidget {
  const PhoneDetailView({
    super.key,
    required this.services,
    required this.itemId,
    this.seedCard,
    this.initialScrollOffset = 0,
    this.onBack,
    this.onPlayTarget,
    this.onOpenDetail,
    this.onOpenDetailCard,
    this.onOpenCollection,
    this.onOpenPerson,
    this.onOpenDownloads,
    this.onOpenDownloadSettings,
    this.networkMonitor,
    this.downloadQueue,
    this.downloadsLogic,
  });

  final EmbyViewServices services;
  final String itemId;
  final MediaCard? seedCard;
  final double initialScrollOffset;
  final VoidCallback? onBack;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})? onPlayTarget;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<MediaCard>? onOpenDetailCard;
  final ValueChanged<String>? onOpenCollection;
  final void Function(String personId, {String? name, String? roleHint})?
      onOpenPerson;
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onOpenDownloadSettings;
  final PhoneNetworkMonitor? networkMonitor;
  final PhoneDownloadQueue? downloadQueue;
  final DownloadsLogic? downloadsLogic;

  @override
  State<PhoneDetailView> createState() => _PhoneDetailViewState();
}

class _PhoneDetailViewState extends State<PhoneDetailView> {
  final _versions = EvVersionPicker();
  late DetailLogic _logic;
  PhoneWifiAskState? _pendingWifiAsk;
  PlayTarget? _pendingPlayTarget;
  CardArtwork? _pendingPlayArt;
  String? _downloadNotice;
  String? _noticeActionLabel;
  PhoneNoticeTone _noticeTone = PhoneNoticeTone.info;
  EvIconData? _noticeIcon;
  VoidCallback? _noticeAction;
  Timer? _noticeTimer;
  bool _reportedRouteReady = false;

  void _reportRouteReadyIfNeeded() {
    if (_reportedRouteReady) return;
    _reportedRouteReady = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) PhoneRouteReadyScope.markReady(context);
    });
  }

  PhoneNetworkMonitor get _networkMonitor =>
      widget.networkMonitor ?? ConnectivityPhoneNetworkMonitor.shared;
  DownloadsLogic? get _downloads =>
      widget.downloadsLogic ?? DownloadsLogic.current;
  PhoneDownloadQueue? get _downloadQueue =>
      widget.downloadQueue ?? _downloads;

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
      _pendingWifiAsk = null;
      _pendingPlayTarget = null;
      _pendingPlayArt = null;
      _reportedRouteReady = false;
      _logic.dispose();
      _initLogic();
    }
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _logic.dispose();
    super.dispose();
  }

  void _showNotice(
    String message, {
    PhoneNoticeTone tone = PhoneNoticeTone.info,
    EvIconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
  }) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() {
      _downloadNotice = message;
      _noticeTone = tone;
      _noticeIcon = icon;
      _noticeActionLabel = actionLabel;
      _noticeAction = onAction;
    });
    _noticeTimer = Timer(duration, () {
      if (mounted) {
        setState(() {
          _downloadNotice = null;
          _noticeActionLabel = null;
          _noticeIcon = null;
          _noticeAction = null;
        });
      }
    });
  }

  void _showDownloadNotice(DownloadResult result) {
    final isAdded = result.isAdded;
    _showNotice(
      result.message,
      tone: isAdded ? PhoneNoticeTone.success : PhoneNoticeTone.info,
      icon: isAdded ? EvIcons.download : null,
      actionLabel: isAdded && widget.onOpenDownloads != null ? '去查看' : null,
      onAction: isAdded && widget.onOpenDownloads != null
          ? () {
              _noticeTimer?.cancel();
              if (mounted) {
                setState(() {
                  _downloadNotice = null;
                  _noticeActionLabel = null;
                  _noticeIcon = null;
                  _noticeAction = null;
                });
              }
              widget.onOpenDownloads?.call();
            }
          : null,
    );
  }

  Future<void> _handleDownloadTarget(String itemId, PlayTarget target) async {
    final downloads = _downloads;
    if (downloads == null) {
      _showNotice('下载服务未就绪');
      return;
    }
    final current = downloads.statusFor(itemId);
    if (current != null) {
      switch (current.status) {
        case PhoneDownloadStatus.complete:
          _showNotice('已下载');
          return;
        case PhoneDownloadStatus.failed:
          await downloads.retry(itemId);
          _showNotice('正在重试下载');
          return;
        case PhoneDownloadStatus.waitingWifi:
          _showDownloadNotice(DownloadResult.waitingWifi);
          return;
        case PhoneDownloadStatus.paused:
          await downloads.resume(itemId);
          _showNotice('已继续下载');
          return;
        case PhoneDownloadStatus.queued:
          _showNotice('排队中');
          return;
        case PhoneDownloadStatus.downloading:
          await downloads.pause(itemId);
          _showNotice('已暂停下载');
          return;
      }
    }
    final selected = await _versions.choose(context, widget.services, target, download: true, page: _logic);
    if (!mounted || selected == null) return;
    _showDownloadNotice(await downloads.download(selected));
  }

  Future<void> _deletePrimaryDownload() async {
    final downloads = _downloads;
    if (downloads == null) return;
    final target = _logic.primaryTarget();
    await downloads.delete(target.itemId);
    _showNotice('已删除离线文件');
  }

  PlayTarget _restartTarget() {
    final base = _logic.primaryTarget();
    return PlayTarget(
      itemId: base.itemId,
      startAt: Duration.zero,
      seriesId: base.seriesId,
      seasonId: base.seasonId,
      episodeNumber: base.episodeNumber,
      mediaSourceId: base.mediaSourceId,
      queueItemIds: base.queueItemIds,
      preferredSubtitleStreamIndex: base.preferredSubtitleStreamIndex,
      preferredSubtitleOff: base.preferredSubtitleOff,
    );
  }

  int? _resolveBitrateBps(PlayTarget target) {
    final detail = _logic.state.detail;
    if (detail == null) return null;
    if (detail.card.kind == MediaKind.series) {
      return _logic.state.episodesBySeason.values
          .expand((season) => season.episodes)
          .where((episode) => episode.card.id == target.itemId)
          .firstOrNull
          ?.bitrateBps;
    }
    if (detail.versions.isNotEmpty) {
      final byId = target.mediaSourceId == null
          ? null
          : detail.versions
              .where((v) => v.id == target.mediaSourceId)
              .firstOrNull;
      if (byId?.bitrateBps != null && byId!.bitrateBps! > 0) {
        return byId.bitrateBps;
      }
      final preferred = selectDefaultMediaVersion(
        detail.versions,
        ruleName: widget.services.preferences.current.defaultVersionRule.name,
      );
      if (preferred?.bitrateBps != null && preferred!.bitrateBps! > 0) {
        return preferred.bitrateBps;
      }
      final first = detail.versions
          .where((v) => (v.bitrateBps ?? 0) > 0)
          .firstOrNull;
      if (first != null) return first.bitrateBps;
    }
    final streamVideo = detail.streams
        .where((s) => s.type == MediaStreamType.video && (s.bitrateBps ?? 0) > 0)
        .firstOrNull
        ?.bitrateBps;
    final streamAudio = detail.streams
        .where((s) => s.type == MediaStreamType.audio && (s.bitrateBps ?? 0) > 0)
        .firstOrNull
        ?.bitrateBps;
    return resolveTotalBitrateBps(
      videoBitrateBps: streamVideo,
      audioBitrateBps: streamAudio,
    );
  }

  Future<void> _requestPlay(PlayTarget target, {CardArtwork? art}) async {
    final downloads = _downloads;
    if (downloads != null &&
        downloads.statusFor(target.itemId)?.status ==
            PhoneDownloadStatus.complete) {
      final localTarget = await downloads.openDownloaded(target.itemId);
      if (!mounted) return;
      if (localTarget != null) {
        await widget.onPlayTarget?.call(localTarget, art: art);
        return;
      }
      _showNotice('这一集的文件不在手机上了');
      if (downloads.offline) return;
    }
    final network = await _networkMonitor.currentNetwork();
    if (!mounted) return;
    if (network == PhoneNetworkKind.offline) return;
    final policy = widget.services.preferences.current.mobileNetworkPlaybackPolicy;
    final decision = mobileNetworkPlaybackDecision(
      isCellular: network == PhoneNetworkKind.cellular,
      policy: policy,
    );
    if (decision != MobileNetworkPlaybackDecision.block) {
      final selected = await _versions.choose(context, widget.services, target, page: _logic);
      if (!mounted || selected == null) return;
      target = selected;
    }
    switch (decision) {
      case MobileNetworkPlaybackDecision.block:
        _showNotice(
          '当前为移动网络，已设为不播',
          tone: PhoneNoticeTone.warning,
          icon: EvIcons.cell,
          actionLabel: widget.onOpenDownloadSettings != null ? '去设置' : null,
          onAction: widget.onOpenDownloadSettings,
          duration: const Duration(seconds: 4),
        );
        return;
      case MobileNetworkPlaybackDecision.ask:
        final bitrateBps = _resolveBitrateBps(target);
        setState(() {
          _pendingPlayTarget = target;
          _pendingPlayArt = art;
          _pendingWifiAsk = PhoneWifiAskState(
            playAnywayLabel: formatWifiOnlyPlayAnywayLabel(bitrateBps),
          );
        });
        return;
      case MobileNetworkPlaybackDecision.play:
        await widget.onPlayTarget?.call(target, art: art);
    }
  }

  void _dismissWifiAsk() {
    PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
    setState(() {
      _pendingWifiAsk = null;
      _pendingPlayTarget = null;
      _pendingPlayArt = null;
    });
  }

  Future<void> _onPlayAnyway() async {
    final target = _pendingPlayTarget;
    final art = _pendingPlayArt;
    _dismissWifiAsk();
    if (target != null) {
      PhoneMobilePlaybackPermit.armPendingLaunchGrant(target.itemId);
      try {
        await widget.onPlayTarget?.call(target, art: art);
      } finally {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
      }
    }
  }

  Future<void> _onQueueDownload() async {
    final target = _pendingPlayTarget;
    _dismissWifiAsk();
    if (target == null) return;
    final queue = _downloadQueue;
    if (queue == null) {
      _showNotice('下载服务未就绪');
      return;
    }
    _showDownloadNotice(await queue.enqueueWhenWifi(target));
  }

  void _onTapEpisode(PhoneDetailEpisode ep) {
    final eps = _logic.state.currentEpisodes?.episodes ?? const <EpisodeCard>[];
    final match = eps.where((e) => e.card.id == ep.id).firstOrNull;
    if (match == null) return;
    unawaited(_requestPlay(_logic.episodeTarget(match), art: match.card.art));
  }

  void _onDownloadEpisode(PhoneDetailEpisode ep) {
    final eps = _logic.state.currentEpisodes?.episodes ?? const <EpisodeCard>[];
    final match = eps.where((e) => e.card.id == ep.id).firstOrNull;
    if (match == null) return;
    final target = _logic.episodeTarget(match);
    unawaited(_handleDownloadTarget(ep.id, target));
  }

  Map<String, PhoneDetailDownloadStatus> _collectDownloadStatuses(
    DetailState s,
  ) {
    final downloads = _downloads;
    if (downloads == null) return const {};
    final map = <String, PhoneDetailDownloadStatus>{};
    void put(String id) {
      final entry = downloads.statusFor(id);
      if (entry == null) return;
      final state = switch (entry.status) {
        PhoneDownloadStatus.complete => PhoneEpisodeDownloadState.downloaded,
        PhoneDownloadStatus.failed => PhoneEpisodeDownloadState.failed,
        PhoneDownloadStatus.waitingWifi => PhoneEpisodeDownloadState.waitingWifi,
        PhoneDownloadStatus.paused => PhoneEpisodeDownloadState.paused,
        PhoneDownloadStatus.queued => PhoneEpisodeDownloadState.queued,
        PhoneDownloadStatus.downloading => PhoneEpisodeDownloadState.downloading,
      };
      map[id] = (
        state: state,
        percent: (entry.progress * 100).round().clamp(0, 100),
        waitingWifi: entry.status == PhoneDownloadStatus.waitingWifi,
      );
    }

    final detailId = s.detail?.card.id;
    if (detailId != null) put(detailId);
    for (final ep in s.currentEpisodes?.episodes ?? const <EpisodeCard>[]) {
      put(ep.card.id);
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final downloads = _downloads;
    final listenable = downloads == null
        ? _logic
        : Listenable.merge([_logic, downloads]);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final s = _logic.state;
        final nextEp = _logic.nextUpEpisode;
        final primaryTarget = s.detail != null ? _logic.primaryTarget() : null;
        final primaryDl = primaryTarget != null
            ? _detailDownloadInfo(downloads?.statusFor(primaryTarget.itemId))
            : null;
        final subMode = switch (s.subtitleSelection.mode) {
          DetailSubtitleMode.auto => PhoneDetailSubtitleMode.auto,
          DetailSubtitleMode.track => PhoneDetailSubtitleMode.track,
          DetailSubtitleMode.off => PhoneDetailSubtitleMode.off,
        };
        final effectiveDetail =
            s.detail ??
            (s.error == null && widget.seedCard != null
                ? MediaDetail(card: widget.seedCard!)
                : null);
        final effectiveLoading = s.loading && effectiveDetail == null;
        if (!effectiveLoading || s.error != null) {
          _reportRouteReadyIfNeeded();
        }
        final baseState = mapPhoneDetailState(
          detail: effectiveDetail,
          loading: effectiveLoading,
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
          subtitleMode: subMode,
          subtitleStreamIndex: s.subtitleSelection.streamIndex,
          sampleEpisodeDetail: s.sampleEpisodeDetail,
          similar: s.similar,
          resumeLine: _logic.resumeLine,
          seasonProgressOf: _logic.seasonProgress,
          episodeResumeLineOf: (ep) => resumeCaption(
            ResumeCard(
              card: ep.card,
              target: PlayTarget(itemId: ep.card.id),
              position: ep.resumePosition ?? Duration.zero,
              duration: ep.card.duration,
            ),
          ),
          actionError: s.actionError,
          nextUpEpisodeId: nextEp?.card.id,
          nextUpDuration:
              (nextEp?.card.duration != null &&
                      nextEp!.card.duration! > Duration.zero)
                  ? nextEp.card.duration
                  : s.detail?.resume?.duration,
          downloadStatuses: _collectDownloadStatuses(s),
          primaryDownloadPhase: primaryDl?.phase,
          primaryDownloadProgress: primaryDl?.progress ?? 0.0,
          downloadBadge: downloads?.active.length ?? 0,
          devicePixelRatio: dpr,
        );
        final pageState = (_pendingWifiAsk == null && _downloadNotice == null)
            ? baseState
            : PhoneDetailState(
                loading: baseState.loading,
                errorTitle: baseState.errorTitle,
                errorDetails: baseState.errorDetails,
                card: baseState.card,
                backdrop: baseState.backdrop,
                logo: baseState.logo,
                tagline: baseState.tagline,
                score: baseState.score,
                metaLine: baseState.metaLine,
                metaItems: baseState.metaItems,
                contentRating: baseState.contentRating,
                techTags: baseState.techTags,
                resumeLine: baseState.resumeLine,
                primaryProgress: baseState.primaryProgress,
                favorite: baseState.favorite,
                played: baseState.played,
                downloadPhase: baseState.downloadPhase,
                downloadProgress: baseState.downloadProgress,
                subtitleChipLabel: baseState.subtitleChipLabel,
                subtitleOptions: baseState.subtitleOptions,
                overview: baseState.overview,
                seasons: baseState.seasons,
                selectedSeasonIndex: baseState.selectedSeasonIndex,
                nextUpIndexInSeason: baseState.nextUpIndexInSeason,
                loadingEpisodes: baseState.loadingEpisodes,
                episodes: baseState.episodes,
                collection: baseState.collection,
                collectionItems: baseState.collectionItems,
                similar: baseState.similar,
                cast: baseState.cast,
                infoRows: baseState.infoRows,
                languageRows: baseState.languageRows,
                actionError: baseState.actionError,
                toastMessage: _downloadNotice,
                toastActionLabel: _noticeActionLabel,
                toastTone: _noticeTone,
                toastIcon: _noticeIcon,
                wifiAsk: _pendingWifiAsk,
                downloadBadge: baseState.downloadBadge,
              );
        final detailReady = s.detail != null;
        return PhoneDetailPage(
          state: pageState,
          initialScrollOffset: widget.initialScrollOffset,
          onBack: widget.onBack,
          onPlay: detailReady
              ? () => unawaited(
                    _requestPlay(
                      _logic.primaryTarget(),
                      art: s.detail?.card.art,
                    ),
                  )
              : null,
          onRestart: detailReady
              ? () => unawaited(
                    _requestPlay(
                      _restartTarget(),
                      art: s.detail?.card.art,
                    ),
                  )
              : null,
          onToggleFavorite: detailReady
              ? (_) => unawaited(_logic.toggleFavorite())
              : null,
          onTogglePlayed: detailReady
              ? (_) => unawaited(_logic.togglePlayed())
              : null,
          onStartDownload: detailReady
              ? () {
                  final target = _logic.primaryTarget();
                  unawaited(_handleDownloadTarget(target.itemId, target));
                }
              : null,
          onDownloadingTap: detailReady
              ? (widget.onOpenDownloads ??
                    () {
                      final target = _logic.primaryTarget();
                      unawaited(_handleDownloadTarget(target.itemId, target));
                    })
              : null,
          onConfirmDeleteDownload: detailReady
              ? () => unawaited(_deletePrimaryDownload())
              : null,
          onSelectSubtitle: detailReady
              ? (opt) {
                  final sel = switch (opt.mode) {
                    PhoneDetailSubtitleMode.auto =>
                      const DetailSubtitleSelection.auto(),
                    PhoneDetailSubtitleMode.off =>
                      const DetailSubtitleSelection.off(),
                    PhoneDetailSubtitleMode.track => DetailSubtitleSelection.track(
                      streamIndex: opt.streamIndex ?? 0,
                      chipLabel: opt.chipLabel,
                    ),
                  };
                  _logic.selectSubtitle(sel);
                }
              : null,
          onSelectSeason: (index) => unawaited(_logic.selectSeason(index)),
          onTapEpisode: _onTapEpisode,
          onDownloadEpisode: _onDownloadEpisode,
          onTapCollection: s.detail?.collection == null
              ? null
              : () => widget.onOpenCollection?.call(s.detail!.collection!.id),
          onTapCard: (card) {
            if (widget.onOpenDetailCard != null) {
              widget.onOpenDetailCard!(card);
            } else {
              widget.onOpenDetail?.call(card.seriesId ?? card.id);
            }
          },
          onTapCast: (member) => widget.onOpenPerson?.call(
            member.id,
            name: member.name,
            roleHint: member.role.isEmpty ? null : member.role,
          ),
          onRetry: () => unawaited(_logic.load()),
          onWifiPlayAnyway: () => unawaited(_onPlayAnyway()),
          onWifiQueueDownload: () => unawaited(_onQueueDownload()),
          onWifiCancel: _dismissWifiAsk,
          onToastAction: _noticeAction,
        );
      },
    );
  }
}
