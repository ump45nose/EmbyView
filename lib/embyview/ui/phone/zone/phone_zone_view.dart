import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/shared/playback_rules.dart';
import '../../../logic/zone/zone_logic.dart';
import '../../components/components.dart';
import '../../detail/ev_version_picker.dart';
import '../../icons/ev_icons.dart';
import '../home/phone_home_mapping.dart';
import '../home/phone_home_page.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';

PhoneHeroDownloadInfo _zoneDownloadInfo(PhoneDownloadedEntry? record) {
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

/// Stateful wiring view for a phone zone homepage (`主页` segment of a zone),
/// driven by shared [ZoneLogic].
class PhoneZoneView extends StatefulWidget {
  const PhoneZoneView({
    super.key,
    required this.services,
    required this.zoneId,
    this.initialScrollOffset = 0,
    this.downloadsLogic,
    this.onOpenWallQuery,
    this.onOpenDetail,
    this.onOpenDetailCard,
    this.onOpenCollection,
    this.onPlayTarget,
    this.onOpenSettings,
    this.onOpenUsers,
    this.onOpenDownloads,
  });

  final EmbyViewServices services;
  final String zoneId;
  final double initialScrollOffset;
  final DownloadsLogic? downloadsLogic;
  final void Function(WallQuery query, String title, String iconKey, String unit)?
      onOpenWallQuery;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<MediaCard>? onOpenDetailCard;
  final ValueChanged<String>? onOpenCollection;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})?
      onPlayTarget;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenUsers;
  final VoidCallback? onOpenDownloads;

  @override
  State<PhoneZoneView> createState() => _PhoneZoneViewState();
}

class _PhoneZoneViewState extends State<PhoneZoneView> with PhoneRouteAware {
  final _versions = EvVersionPicker();
  late ZoneLogic _logic;
  final Map<String, bool> _favoriteOverrides = {};
  String? _selectedHeroId;
  String? _toast;
  String? _toastActionLabel;
  VoidCallback? _toastAction;
  Timer? _toastTimer;
  bool _reportedRouteReady = false;
  Widget? _shownPage;

  void _reportRouteReadyIfNeeded() {
    if (_reportedRouteReady) return;
    _reportedRouteReady = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) PhoneRouteReadyScope.markReady(context);
    });
  }

  DownloadsLogic? get _downloads =>
      widget.downloadsLogic ?? DownloadsLogic.current;

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  @override
  void onRouteHidden() =>
      unawaited(_logic.setPlaybackRefreshDeferred(true));

  @override
  void onRouteShown() => unawaited(_refreshShown());

  /// Favorites and progress may have changed on other pages meanwhile.
  Future<void> _refreshShown() async {
    final logic = _logic;
    final overrides = {..._favoriteOverrides};
    if (logic.state.stale) {
      await logic.setPlaybackRefreshDeferred(false);
    } else {
      unawaited(logic.setPlaybackRefreshDeferred(false));
      await logic.load();
    }
    if (!mounted || logic != _logic || logic.state.error != null) return;
    setState(
      () => _favoriteOverrides.removeWhere((id, v) => overrides[id] == v),
    );
  }

  void _initLogic() {
    _logic = ZoneLogic(services: widget.services, zoneId: widget.zoneId);
    unawaited(_logic.load());
  }

  @override
  void didUpdateWidget(PhoneZoneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId ||
        oldWidget.zoneId != widget.zoneId) {
      _logic.dispose();
      _favoriteOverrides.clear();
      _selectedHeroId = null;
      _reportedRouteReady = false;
      _initLogic();
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _logic.dispose();
    super.dispose();
  }

  void _showToast(
    String msg, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    _toastTimer?.cancel();
    setState(() {
      _toast = msg;
      _toastActionLabel = actionLabel;
      _toastAction = onAction;
    });
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _toast = null;
          _toastActionLabel = null;
          _toastAction = null;
        });
      }
    });
  }

  void _playHero(PhoneHomeHero? hero, {bool restart = false}) {
    if (hero == null) return;
    final base = hero.target ?? PlayTarget(itemId: hero.card.id);
    final target = restart
        ? PlayTarget(
            itemId: base.itemId,
            startAt: Duration.zero,
            seriesId: base.seriesId,
            seasonId: base.seasonId,
            episodeNumber: base.episodeNumber,
            mediaSourceId: base.mediaSourceId,
            queueItemIds: base.queueItemIds,
          )
        : base;
    unawaited(widget.onPlayTarget?.call(target, art: hero.card.art));
  }

  void _openHeroDetail(PhoneHomeHero? hero) {
    if (hero == null) return;
    if (widget.onOpenDetailCard != null) {
      widget.onOpenDetailCard!(hero.card);
    } else {
      widget.onOpenDetail?.call(hero.card.seriesId ?? hero.card.id);
    }
  }

  Future<void> _toggleHeroFavorite(PhoneHomeHero? hero, bool next) async {
    if (hero == null) return;
    final id = hero.card.seriesId ?? hero.card.id;
    final prev = _favoriteOverrides[id] ?? hero.isFavorite;
    setState(() => _favoriteOverrides[id] = next);
    final ok = await _logic.setFavorite(id, next);
    if (!mounted) return;
    if (!ok) {
      setState(() => _favoriteOverrides[id] = prev);
      _showToast(next ? '收藏失败' : '取消收藏失败');
    }
  }

  Future<void> _startHeroDownload(PhoneHomeHero? hero) async {
    if (hero == null) return;
    final downloads = _downloads;
    if (downloads == null) {
      _showToast('下载服务未就绪');
      return;
    }
    final target = hero.target ?? PlayTarget(itemId: hero.card.id);
    final selected = await _versions.choose(context, widget.services, target, download: true);
    if (!mounted || selected == null) return;
    final result = await downloads.download(selected);
    final isAdded = result.isAdded;
    _showToast(
      result.message,
      actionLabel: isAdded && widget.onOpenDownloads != null ? '去查看' : null,
      onAction: isAdded && widget.onOpenDownloads != null
          ? () {
              _toastTimer?.cancel();
              if (mounted) {
                setState(() {
                  _toast = null;
                  _toastActionLabel = null;
                  _toastAction = null;
                });
              }
              widget.onOpenDownloads?.call();
            }
          : null,
    );
  }

  Future<void> _deleteHeroDownload(PhoneHomeHero? hero) async {
    if (hero == null) return;
    final downloads = _downloads;
    if (downloads == null) return;
    final target = hero.target ?? PlayTarget(itemId: hero.card.id);
    await downloads.delete(target.itemId);
    _showToast('已删除离线文件');
  }

  void _openShelf(ZoneState s, String shelfId) {
    final z = s.zone;
    if (z == null) return;
    final candidates = <HomeShelf>[
      if (z.latest != null) z.latest!,
      if (z.highRated != null) z.highRated!,
      ...z.genres,
    ];
    for (final shelf in candidates) {
      if (shelf.id == shelfId && shelf.more != null) {
        widget.onOpenWallQuery?.call(
          shelf.more!,
          shelf.title,
          z.zone.iconKey,
          z.zone.unit,
        );
        return;
      }
    }
    widget.onOpenWallQuery?.call(z.all, z.zone.name, z.zone.iconKey, z.zone.unit);
  }

  PhoneHomeState _mapZoneState(ZoneState s, double dpr) {
    const profileId = 'sfw';
    final zone = s.zone;
    if (s.loading && zone == null) {
      return const PhoneHomeState(loading: true, profileId: profileId, downloadBadge: 0);
    }
    if (s.error != null && zone == null) {
      return PhoneHomeState(
        errorTitle: '分区没加载出来',
        errorDetails: s.error is EmbyViewFailure
            ? (s.error! as EmbyViewFailure).reason
            : '${s.error}',
        profileId: profileId,
        downloadBadge: 0,
      );
    }
    if (zone == null) {
      return const PhoneHomeState(
        emptyLibraries: true,
        emptySubtitle: '这个分区暂时没有内容',
        profileId: profileId,
        downloadBadge: 0,
      );
    }

    final thumbW = math.max(220, (220 * dpr).round());
    final fallbackCard =
        zone.latest?.items.firstOrNull ??
        zone.highRated?.items.firstOrNull ??
        zone.genres.expand((g) => g.items).firstOrNull;
    final selection = selectPhoneHero(
      continueWatching: zone.continueWatching,
      recommendations: s.recommendations,
      fallbackCard: fallbackCard,
      resumeLineOf: resumeCaption,
      devicePixelRatio: dpr,
      favoriteOverrides: _favoriteOverrides,
      downloadStatusFor: _downloads == null
          ? null
          : (id) => _zoneDownloadInfo(_downloads!.statusFor(id)),
      selectedHeroId: _selectedHeroId,
    );

    final continueItems = [
      for (final r in selection.remainingContinue)
        PhoneHomeResumeItem(
          card: MediaCard(
            id: r.card.id,
            kind: r.card.kind,
            title: (r.card.seriesName?.isNotEmpty ?? false)
                ? r.card.seriesName!
                : r.card.title,
            libraryId: r.card.libraryId,
            year: r.card.year,
            score: r.card.score,
            genres: r.card.genres,
            duration: r.duration ?? r.card.duration,
            art: r.card.art,
            seriesId: r.card.seriesId,
            seriesName: r.card.seriesName,
            seasonId: r.card.seasonId,
            seasonNumber: r.card.seasonNumber,
            episodeNumber: r.card.episodeNumber,
          ),
          subtitle: resumeCaption(r),
          progress: _progressFraction(r.position, r.duration ?? r.card.duration),
          thumb:
              resolveArtworkImage(r.card.art.landscape, physicalWidth: thumbW) ??
              resolveArtworkImage(r.card.art.stage, physicalWidth: thumbW),
        ),
    ];

    final shelves = <PhoneHomeShelf>[];
    void addShelf(HomeShelf? shelf, EvIconData icon) {
      if (shelf == null || shelf.items.isEmpty) return;
      shelves.add(
        PhoneHomeShelf(
          id: shelf.id,
          title: shelf.title,
          icon: icon,
          items: shelf.items,
        ),
      );
    }

    final zoneIcon = EvIcons.byKey(zone.zone.iconKey);
    addShelf(zone.latest, zoneIcon);
    addShelf(zone.highRated, EvIcons.ratingStar);
    for (final g in zone.genres) {
      addShelf(g, zoneIcon);
    }

    return PhoneHomeState(
      hero: selection.hero,
      heroes: selection.heroes,
      selectedHeroIndex: selection.selectedIndex,
      continueWatchingTitle: zone.zone.iconKey == 'nav_anime' ? '继续追番' : '继续观看',
      continueWatching: continueItems,
      shelves: shelves,
      profileId: profileId,
      downloadBadge: 0,
      toastMessage: _toast,
      toastActionLabel: _toastActionLabel,
    );
  }

  static double _progressFraction(Duration position, Duration? duration) {
    if (duration == null || duration <= Duration.zero || position <= Duration.zero) {
      return 0;
    }
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  void _handleHeroAction(
    PhoneHomeHero hero,
    PhoneHeroActionKind action, {
    bool? favoriteValue,
  }) {
    switch (action) {
      case PhoneHeroActionKind.play:
        _playHero(hero);
      case PhoneHeroActionKind.restart:
        _playHero(hero, restart: true);
      case PhoneHeroActionKind.info:
        _openHeroDetail(hero);
      case PhoneHeroActionKind.toggleFavorite:
        unawaited(_toggleHeroFavorite(hero, favoriteValue ?? !hero.isFavorite));
      case PhoneHeroActionKind.startDownload:
        unawaited(_startHeroDownload(hero));
      case PhoneHeroActionKind.downloadingTap:
        widget.onOpenDownloads?.call();
      case PhoneHeroActionKind.confirmDeleteDownload:
        unawaited(_deleteHeroDownload(hero));
    }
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
        // Download progress and the like must not rebuild a hidden page.
        final shown = _shownPage;
        if (routeHidden && shown != null) return shown;
        final s = _logic.state;
        final pageState = _mapZoneState(s, dpr);
        if (!pageState.loading) {
          _reportRouteReadyIfNeeded();
        }
        return _shownPage = PhoneHomePage(
          key: Key('ev_phone_zone_page_${widget.zoneId}'),
          state: pageState,
          activeTabId: widget.zoneId,
          showTopBar: true,
          initialScrollOffset: widget.initialScrollOffset,
          onHeroAction: _handleHeroAction,
          onSelectHeroIndex: (idx) {
            if (idx >= 0 && idx < pageState.heroes.length && mounted) {
              final nextId = phoneHeroIdentity(pageState.heroes[idx].card);
              if (nextId != _selectedHeroId) {
                setState(() => _selectedHeroId = nextId);
              }
            }
          },
          onTapResumeItem: (card) {
            final targetKey = phoneHeroIdentity(card);
            final idx = pageState.heroes.indexWhere(
              (h) =>
                  h.card.id == card.id ||
                  phoneHeroIdentity(h.card) == targetKey,
            );
            if (idx >= 0 && mounted) {
              final nextId = phoneHeroIdentity(pageState.heroes[idx].card);
              if (nextId != _selectedHeroId) {
                setState(() => _selectedHeroId = nextId);
              }
            }
          },
          onToastAction: _toastAction,
          onTapShelf: (id) => _openShelf(s, id),
          onTapCard: (card) {
            if (card.kind == MediaKind.collection) {
              widget.onOpenCollection?.call(card.id);
            } else if (widget.onOpenDetailCard != null) {
              widget.onOpenDetailCard!(card);
            } else {
              widget.onOpenDetail?.call(card.seriesId ?? card.id);
            }
          },
          onTapUser: widget.onOpenSettings,
          onOpenDownloads: widget.onOpenDownloads,
          onSwitchUser: widget.onOpenUsers,
          onRetry: () => unawaited(_logic.load()),
        );
      },
    );
  }
}
