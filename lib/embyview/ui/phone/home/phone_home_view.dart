import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/preferences.dart';
import '../../../contracts/services.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/home/home_logic.dart';
import '../../components/components.dart';
import '../../detail/ev_version_picker.dart';
import 'phone_home_mapping.dart';
import 'phone_home_page.dart';

PhoneHeroDownloadInfo _downloadInfo(PhoneDownloadedEntry? record) {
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

/// Stateful wiring view connecting [HomeLogic] to [PhoneHomePage].
class PhoneHomeView extends StatefulWidget {
  const PhoneHomeView({
    super.key,
    required this.services,
    required this.homeCache,
    this.initialScrollOffset = 0,
    this.reconnectId,
    this.onReconnectFinished,
    this.downloadsLogic,
    this.onSelectTabId,
    this.onOpenZone,
    this.onOpenWallQuery,
    this.onOpenDetail,
    this.onOpenDetailCard,
    this.onOpenCollection,
    this.onPlayTarget,
    this.onZonesLoaded,
    this.onProfileLoaded,
    this.onOpenSettings,
    this.onOpenUsers,
    this.onOpenDownloads,
    this.onTapUser,
    this.onInitialContentReady,
  });

  final EmbyViewServices services;
  final HomeCache homeCache;
  final double initialScrollOffset;
  final int? reconnectId;
  final void Function(String? sessionId, int reconnectId)? onReconnectFinished;
  final DownloadsLogic? downloadsLogic;
  final ValueChanged<String>? onSelectTabId;
  final ValueChanged<ZoneTile>? onOpenZone;
  final void Function(WallQuery query, String title, String iconKey, String unit)? onOpenWallQuery;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<MediaCard>? onOpenDetailCard;
  final ValueChanged<String>? onOpenCollection;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})? onPlayTarget;
  final ValueChanged<List<ZoneTile>>? onZonesLoaded;
  final ValueChanged<String>? onProfileLoaded;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenUsers;
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onTapUser;
  final ValueChanged<ImageProvider<Object>?>? onInitialContentReady;

  @override
  State<PhoneHomeView> createState() => _PhoneHomeViewState();
}

class _PhoneHomeViewState extends State<PhoneHomeView> {
  final _versions = EvVersionPicker();
  late HomeLogic _logic;
  List<ZoneTile> _lastNotifiedZones = const [];
  String? _lastNotifiedProfileId;
  final Map<String, bool> _favoriteOverrides = {};
  String? _selectedHeroId;
  bool _initialContentNotified = false;
  String? _toast;
  String? _toastActionLabel;
  VoidCallback? _toastAction;
  Timer? _toastTimer;
  StreamSubscription<LocalPreferences>? _prefsSub;

  DownloadsLogic? get _downloads =>
      widget.downloadsLogic ?? DownloadsLogic.current;

  @override
  void initState() {
    super.initState();
    _initLogic();
    _prefsSub = widget.services.preferences.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  void _initLogic() {
    _logic = HomeLogic(
      services: widget.services,
      cache: widget.homeCache,
    );
    _logic.addListener(_onLogicChanged);
    final reconnectId = widget.reconnectId;
    if (reconnectId != null) {
      unawaited(_refreshAfterReconnect(reconnectId));
    } else if (_logic.state.home == null) {
      unawaited(_logic.load(refreshZones: true));
    } else {
      _notifyZonesIfChanged(_logic.state.zones);
    }
    _notifyProfileIfChanged(_logic.state.account.current?.id);
  }

  Future<void> _refreshAfterReconnect(int reconnectId) async {
    final sessionId = widget.services.sessionId;
    await _logic.load(refreshZones: true);
    // A disposed home leaves the refresh pending for its next mount.
    if (!mounted) return;
    widget.onReconnectFinished?.call(sessionId, reconnectId);
  }

  void _notifyInitialContentReady(ImageProvider<Object>? heroBackdrop) {
    if (_initialContentNotified) return;
    _initialContentNotified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onInitialContentReady?.call(heroBackdrop);
    });
  }

  @override
  void didUpdateWidget(PhoneHomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reconnectId = widget.reconnectId;
    if (oldWidget.services.sessionId != widget.services.sessionId) {
      _logic.removeListener(_onLogicChanged);
      _logic.dispose();
      _favoriteOverrides.clear();
      _selectedHeroId = null;
      _initLogic();
      _prefsSub?.cancel();
      _prefsSub = widget.services.preferences.changes.listen((_) {
        if (mounted) setState(() {});
      });
    } else if (reconnectId != null && reconnectId != oldWidget.reconnectId) {
      unawaited(_refreshAfterReconnect(reconnectId));
    }
  }

  void _onLogicChanged() {
    final s = _logic.state;
    final zones = s.zones.isNotEmpty ? s.zones : (s.home?.zones ?? const <ZoneTile>[]);
    _notifyZonesIfChanged(zones);
    _notifyProfileIfChanged(s.account.current?.id);
  }

  void _notifyProfileIfChanged(String? profileId) {
    final id = profileId?.trim() ?? '';
    if (id.isEmpty || id == _lastNotifiedProfileId) return;
    _lastNotifiedProfileId = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onProfileLoaded?.call(id);
    });
  }

  void _notifyZonesIfChanged(List<ZoneTile> zones) {
    if (zones.isEmpty) return;
    if (_lastNotifiedZones.length == zones.length) {
      var identicalOrder = true;
      for (var i = 0; i < zones.length; i++) {
        final a = _lastNotifiedZones[i], b = zones[i];
        if (a.id != b.id ||
            a.name != b.name ||
            a.iconKey != b.iconKey ||
            a.colorSlot != b.colorSlot) {
          identicalOrder = false;
          break;
        }
      }
      if (identicalOrder) return;
    }
    _lastNotifiedZones = List<ZoneTile>.unmodifiable(zones);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onZonesLoaded?.call(zones);
    });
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

  @override
  void dispose() {
    _toastTimer?.cancel();
    _prefsSub?.cancel();
    _logic.removeListener(_onLogicChanged);
    _logic.dispose();
    super.dispose();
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
    final msg = await downloads.download(selected);
    final isAdded = msg.contains('已加入下载');
    _showToast(
      msg,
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

  void _openZoneById(HomeState s, String zoneId) {
    final zones = s.zones.isNotEmpty ? s.zones : (s.home?.zones ?? const <ZoneTile>[]);
    final hit = zones.where((z) => z.id == zoneId).firstOrNull;
    if (hit != null) {
      widget.onOpenZone?.call(hit);
    }
  }

  void _openShelf(HomeState s, String shelfId) {
    final home = s.home;
    if (home == null) return;
    final candidates = [
      (home.anime, 'nav_anime', '部'),
      (home.recentMovies, 'nav_movie', '部'),
      (home.series, 'nav_tv', '部'),
      (home.documentaries, 'nav_doc', '部'),
      (home.collections, 'nav_box', '个'),
    ];
    for (final (shelf, iconKey, unit) in candidates) {
      if (shelf != null && (shelf.id == shelfId || shelf.more != null && iconKey.endsWith(shelfId))) {
        if (shelf.more != null) {
          widget.onOpenWallQuery?.call(shelf.more!, shelf.title, iconKey, unit);
          return;
        }
      }
    }
    _openZoneById(s, shelfId);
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
        final s = _logic.state;
        final pageState = mapPhoneHomeState(
          home: s.home,
          loading: s.loading,
          error: s.error,
          isConnectionFailure: s.isConnectionFailure,
          showingError: s.showingError,
          emptyLibraries: s.emptyLibraries,
          account: s.account,
          zones: s.zones,
          triedAddressCount: s.triedAddressCount,
          devicePixelRatio: dpr,
          resumeLineOf: _logic.resumeLine,
          preferences: widget.services.preferences.current,
          favoriteOverrides: _favoriteOverrides,
          downloadStatusFor: downloads == null
              ? null
              : (id) => _downloadInfo(downloads.statusFor(id)),
          selectedHeroId: _selectedHeroId,
          toastMessage: _toast,
          toastActionLabel: _toastActionLabel,
        );
        final hero = pageState.hero;
        if (!pageState.loading) {
          _notifyInitialContentReady(hero?.backdrop);
        }
        return PhoneHomePage(
          state: pageState,
          initialScrollOffset: widget.initialScrollOffset,
          onSelectTabId: widget.onSelectTabId,
          onSelectZone: (zoneId) => _openZoneById(s, zoneId),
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
          onTapUser: widget.onTapUser ?? widget.onOpenSettings,
          onOpenDownloads: widget.onOpenDownloads,
          onSwitchUser: widget.onOpenUsers,
          onRetry: () => unawaited(_logic.retry()),
        );
      },
    );
  }
}
