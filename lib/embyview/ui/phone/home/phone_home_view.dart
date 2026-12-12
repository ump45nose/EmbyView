import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/home/home_logic.dart';
import 'phone_home_mapping.dart';
import 'phone_home_page.dart';

/// Stateful wiring view connecting [HomeLogic] to [PhoneHomePage].
class PhoneHomeView extends StatefulWidget {
  const PhoneHomeView({
    super.key,
    required this.services,
    required this.homeCache,
    this.onSelectTabId,
    this.onOpenZone,
    this.onOpenWallQuery,
    this.onOpenDetail,
    this.onOpenCollection,
    this.onPlayTarget,
    this.onZonesLoaded,
    this.onProfileLoaded,
    this.onOpenSettings,
    this.onOpenUsers,
    this.onTapUser,
  });

  final EmbyViewServices services;
  final HomeCache homeCache;
  final ValueChanged<String>? onSelectTabId;
  final ValueChanged<ZoneTile>? onOpenZone;
  final void Function(WallQuery query, String title, String iconKey, String unit)? onOpenWallQuery;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<String>? onOpenCollection;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})? onPlayTarget;
  final ValueChanged<List<ZoneTile>>? onZonesLoaded;
  final ValueChanged<String>? onProfileLoaded;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenUsers;
  final VoidCallback? onTapUser;

  @override
  State<PhoneHomeView> createState() => _PhoneHomeViewState();
}

class _PhoneHomeViewState extends State<PhoneHomeView> {
  late HomeLogic _logic;
  int _heroIndex = 0;
  List<ZoneTile> _lastNotifiedZones = const [];
  String? _lastNotifiedProfileId;

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  void _initLogic() {
    _logic = HomeLogic(
      services: widget.services,
      cache: widget.homeCache,
    );
    _logic.addListener(_onLogicChanged);
    if (_logic.state.home == null) {
      unawaited(_logic.load(refreshZones: true));
    } else {
      _notifyZonesIfChanged(_logic.state.zones);
    }
    _notifyProfileIfChanged(_logic.state.account.current?.id);
  }

  @override
  void didUpdateWidget(PhoneHomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId) {
      _logic.removeListener(_onLogicChanged);
      _logic.dispose();
      _heroIndex = 0;
      _initLogic();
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
    if (_lastNotifiedZones.length == zones.length &&
        _lastNotifiedZones.every((z) => zones.any((o) => o.id == z.id))) {
      return;
    }
    _lastNotifiedZones = zones;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onZonesLoaded?.call(zones);
    });
  }

  @override
  void dispose() {
    _logic.removeListener(_onLogicChanged);
    _logic.dispose();
    super.dispose();
  }

  void _playHero(HomeState s) {
    final recs = s.home?.recommendations ?? const <HomeRecommendation>[];
    if (recs.isNotEmpty) {
      final rec = recs[_heroIndex.clamp(0, recs.length - 1)];
      final target = rec.resume?.target ?? PlayTarget(itemId: rec.card.id);
      unawaited(widget.onPlayTarget?.call(target, art: rec.card.art));
      return;
    }
    final cw = s.home?.continueWatching ?? const <ResumeCard>[];
    if (cw.isNotEmpty) {
      unawaited(widget.onPlayTarget?.call(cw.first.target, art: cw.first.card.art));
    }
  }

  void _openHeroDetail(HomeState s) {
    final recs = s.home?.recommendations ?? const <HomeRecommendation>[];
    if (recs.isNotEmpty) {
      final rec = recs[_heroIndex.clamp(0, recs.length - 1)];
      widget.onOpenDetail?.call(rec.card.seriesId ?? rec.card.id);
      return;
    }
    final cw = s.home?.continueWatching ?? const <ResumeCard>[];
    if (cw.isNotEmpty) {
      widget.onOpenDetail?.call(cw.first.card.seriesId ?? cw.first.card.id);
    }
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

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ListenableBuilder(
      listenable: _logic,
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
          heroIndex: _heroIndex,
          devicePixelRatio: dpr,
        );
        return PhoneHomePage(
          state: pageState,
          onSelectTabId: widget.onSelectTabId,
          onSelectZone: (zoneId) => _openZoneById(s, zoneId),
          onPlayHero: () => _playHero(s),
          onTapHero: () => _openHeroDetail(s),
          onSelectHeroIndex: (i) => setState(() => _heroIndex = i),
          onTapResumeItem: (card) => widget.onOpenDetail?.call(card.seriesId ?? card.id),
          onTapShelf: (id) => _openShelf(s, id),
          onTapCard: (card) {
            if (card.kind == MediaKind.collection) {
              widget.onOpenCollection?.call(card.id);
            } else {
              widget.onOpenDetail?.call(card.seriesId ?? card.id);
            }
          },
          onTapUser: widget.onTapUser ?? widget.onOpenSettings,
          onSwitchUser: widget.onOpenUsers,
          onRetry: () => unawaited(_logic.retry()),
        );
      },
    );
  }
}
