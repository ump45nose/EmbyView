import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/detail/detail_logic.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../network/phone_mobile_network.dart';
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
    this.onOpenPerson,
    this.onSelectTab,
    this.networkMonitor,
    this.downloadQueue,
    this.downloadsLogic,
  });

  final EmbyViewServices services;
  final String itemId;
  final VoidCallback? onBack;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})? onPlayTarget;
  final void Function(String personId, {String? name, String? roleHint})?
      onOpenPerson;
  final ValueChanged<PhoneTab>? onSelectTab;
  final PhoneNetworkMonitor? networkMonitor;
  final PhoneDownloadQueue? downloadQueue;
  final DownloadsLogic? downloadsLogic;

  @override
  State<PhoneDetailView> createState() => _PhoneDetailViewState();
}

class _PhoneDetailViewState extends State<PhoneDetailView> {
  late DetailLogic _logic;
  PhoneWifiAskState? _pendingWifiAsk;
  PlayTarget? _pendingPlayTarget;
  CardArtwork? _pendingPlayArt;
  String? _downloadNotice;
  Timer? _noticeTimer;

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

  void _showNotice(String message) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _downloadNotice = message);
    _noticeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _downloadNotice = null);
    });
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
          _showNotice('已加入下载 · 等 Wi-Fi');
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
    final msg = await downloads.download(target);
    _showNotice(msg);
  }

  void _onAction(String actionId) {
    switch (actionId) {
      case 'watchlist':
        unawaited(_logic.toggleFavorite());
      case 'played':
        unawaited(_logic.togglePlayed());
      case 'download':
        final target = _logic.primaryTarget();
        unawaited(_handleDownloadTarget(target.itemId, target));
    }
  }

  int? _resolveBitrateBps(PlayTarget target) {
    final detail = _logic.state.detail;
    if (detail == null) return null;
    if (detail.card.kind == MediaKind.series) {
      return _logic.state.episodesBySeason.values
          .expand((season) => season.episodes)
          .where((episode) => episode.card.id == target.itemId)
          .firstOrNull?.bitrateBps;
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
    final decision = decideMobileNetworkPlayback(
      network: network,
      policy: policy,
    );
    if (decision == PhonePlaybackStartDecision.askWifiOnly) {
      final bitrateBps = _resolveBitrateBps(target);
      setState(() {
        _pendingPlayTarget = target;
        _pendingPlayArt = art;
        _pendingWifiAsk = PhoneWifiAskState(
          playAnywayLabel: formatWifiOnlyPlayAnywayLabel(bitrateBps),
        );
      });
      return;
    }
    await widget.onPlayTarget?.call(target, art: art);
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
    final message = await queue.enqueueWhenWifi(target);
    _showNotice(message);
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
        final baseState = mapPhoneDetailState(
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
          downloadStatuses: _collectDownloadStatuses(s),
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
                metaLine: baseState.metaLine,
                techTags: baseState.techTags,
                primaryLabel: baseState.primaryLabel,
                primaryProgress: baseState.primaryProgress,
                actions: baseState.actions,
                overview: baseState.overview,
                seasons: baseState.seasons,
                selectedSeasonIndex: baseState.selectedSeasonIndex,
                loadingEpisodes: baseState.loadingEpisodes,
                episodes: baseState.episodes,
                cast: baseState.cast,
                actionError: baseState.actionError,
                toastMessage: _downloadNotice,
                wifiAsk: _pendingWifiAsk,
                downloadBadge: baseState.downloadBadge,
              );
        return PhoneDetailPage(
          state: pageState,
          onBack: widget.onBack,
          onPlay: () => unawaited(
            _requestPlay(
              _logic.primaryTarget(),
              art: s.detail?.card.art,
            ),
          ),
          onAction: _onAction,
          onSelectSeason: (index) => unawaited(_logic.selectSeason(index)),
          onTapEpisode: _onTapEpisode,
          onDownloadEpisode: _onDownloadEpisode,
          onTapCast: (member) => widget.onOpenPerson?.call(
            member.id,
            name: member.name,
            roleHint: member.role.isEmpty ? null : member.role,
          ),
          onRetry: () => unawaited(_logic.load()),
          onSelectTab: widget.onSelectTab,
          onWifiPlayAnyway: () => unawaited(_onPlayAnyway()),
          onWifiQueueDownload: () => unawaited(_onQueueDownload()),
          onWifiCancel: _dismissWifiAsk,
        );
      },
    );
  }
}
