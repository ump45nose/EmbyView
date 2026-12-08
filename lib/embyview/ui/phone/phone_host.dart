import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../contracts/media.dart';
import '../../contracts/services.dart';
import '../../logic/downloads/downloads_logic.dart';
import '../../logic/home/home_logic.dart';
import '../shell/ev_menu_channel.dart';
import '../theme/ev_theme.dart';
import 'detail/phone_detail_view.dart';
import 'downloads/phone_downloads_view.dart';
import 'home/phone_home_view.dart';
import 'kit/phone_metrics.dart';
import 'kit/phone_widgets.dart';
import 'network/phone_mobile_network.dart';
import 'network/phone_wifi_ask_sheet.dart';
import 'search/phone_search_page.dart';
import 'settings/phone_settings_page.dart';
import 'settings/phone_settings_view.dart';
import 'shell/phone_shell.dart';
import 'wall/phone_wall_view.dart';

sealed class _PhoneRoute {
  const _PhoneRoute();
}

final class _PhoneWallRoute extends _PhoneRoute {
  const _PhoneWallRoute({
    required this.query,
    required this.title,
    required this.iconKey,
    this.unit = '部',
    this.zoneId,
  });

  final WallQuery query;
  final String title;
  final String iconKey;
  final String unit;
  final String? zoneId;
}

final class _PhoneDetailRoute extends _PhoneRoute {
  const _PhoneDetailRoute(this.itemId);
  final String itemId;
}

final class _PhoneSettingsRoute extends _PhoneRoute {
  const _PhoneSettingsRoute({this.initialSection});
  final PhoneSettingsSection? initialSection;
}

final class _PhoneMobileNetRoute extends _PhoneRoute {
  const _PhoneMobileNetRoute();
}

final class _PhoneStorageLimitRoute extends _PhoneRoute {
  const _PhoneStorageLimitRoute();
}

/// Top-level phone host for EmbyView Android phone (and macOS forced phone mode).
/// Owns a single [HomeCache], manages tab/push navigation, locks orientation to
/// portrait while browsing (unlocking during playback and restoring on return).
class EvPhoneHost extends StatefulWidget {
  const EvPhoneHost({
    super.key,
    required this.services,
    this.initialRoute,
    this.child,
    this.networkMonitor,
    this.downloadQueue,
  });

  final EmbyViewServices services;
  final String? initialRoute;
  final Widget? child;
  final PhoneNetworkMonitor? networkMonitor;
  final PhoneDownloadQueue? downloadQueue;

  @override
  State<EvPhoneHost> createState() => _EvPhoneHostState();
}

class _EvPhoneHostState extends State<EvPhoneHost> {
  final HomeCache _homeCache = HomeCache();
  PhoneTab _tab = PhoneTab.home;
  final List<_PhoneRoute> _stack = [];
  List<ZoneTile> _zones = const [];
  String? _lastZoneId;
  Object? _menuToken;
  PlayTarget? _pendingWifiTarget;
  CardArtwork? _pendingWifiArt;
  String? _hostToast;
  Timer? _hostToastTimer;
  StreamSubscription<PhoneNetworkKind>? _networkSub;
  bool _offline = false;

  PhoneNetworkMonitor get _networkMonitor =>
      widget.networkMonitor ?? ConnectivityPhoneNetworkMonitor.shared;
  PhoneDownloadQueue? get _downloadQueue =>
      widget.downloadQueue ?? DownloadsLogic.current;

  @override
  void initState() {
    super.initState();
    _lockPortrait();
    _applyInitialRoute(widget.initialRoute);
    _offline = DownloadsLogic.current?.offline ?? false;
    unawaited(_initNetwork());
    _networkSub = _networkMonitor.onNetworkChanged.listen((kind) {
      final nextOffline = kind == PhoneNetworkKind.offline;
      if (mounted && nextOffline != _offline) {
        setState(() => _offline = nextOffline);
      }
    });
    _menuToken = EvMenuChannel.instance.registerHandler(
      (action, _) => action == EvMenuAction.back ? _handleBack() : false,
    );
  }

  Future<void> _initNetwork() async {
    final kind = await _networkMonitor.currentNetwork();
    final nextOffline = kind == PhoneNetworkKind.offline;
    if (mounted && nextOffline != _offline) {
      setState(() => _offline = nextOffline);
    }
  }

  @override
  void didUpdateWidget(EvPhoneHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId) {
      PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
      _homeCache.clear();
      _stack.clear();
      _zones = const [];
      _lastZoneId = null;
      _tab = PhoneTab.home;
    }
  }

  @override
  void dispose() {
    _hostToastTimer?.cancel();
    unawaited(_networkSub?.cancel());
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    _homeCache.clear();
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  void _lockPortrait() {
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  }

  void _applyInitialRoute(String? raw) {
    if (raw == null || raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    final segs = uri.pathSegments;
    final idx = segs.indexOf('embyview');
    final rest = idx >= 0 ? segs.sublist(idx + 1) : segs;
    if (rest.isEmpty) return;
    switch (rest.first) {
      case 'wall':
        final zoneId = uri.queryParameters['zone'] ?? '';
        if (zoneId.isNotEmpty) {
          _lastZoneId = zoneId;
          _stack.add(
            _PhoneWallRoute(
              query: _defaultWallQuery(ZoneWallScope(zoneId)),
              title: uri.queryParameters['title'] ?? '片库',
              iconKey: 'nav_movie',
              zoneId: zoneId,
            ),
          );
        }
      case 'detail':
        if (rest.length > 1 && rest[1].isNotEmpty) {
          _stack.add(_PhoneDetailRoute(rest[1]));
        }
      case 'search':
        _tab = PhoneTab.search;
      case 'downloads':
        _tab = PhoneTab.downloads;
      case 'settings':
        _stack.add(const _PhoneSettingsRoute());
        if (uri.queryParameters['section'] == 'mobile') {
          _stack.add(const _PhoneMobileNetRoute());
        }
    }
  }

  bool _handleBack() {
    if (_pendingWifiTarget != null) {
      PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
      setState(() {
        _pendingWifiTarget = null;
        _pendingWifiArt = null;
      });
      return true;
    }
    if (_stack.isNotEmpty) {
      setState(() => _stack.removeLast());
      return true;
    }
    if (_tab != PhoneTab.home) {
      setState(() => _tab = PhoneTab.home);
      return true;
    }
    return false;
  }

  static WallQuery _defaultWallQuery(WallScope scope) => (
    scope: scope,
    sort: WallSort.title,
    sortOrder: WallSortOrder.ascending,
    watched: WatchFilter.all,
    genreId: null,
    years: null,
    technology: null,
  );

  void _selectTab(PhoneTab next) {
    if (_offline && next != PhoneTab.downloads) return;
    setState(() {
      _stack.clear();
      _tab = next;
    });
  }

  void _openZoneWall(ZoneTile zone) {
    setState(() {
      _lastZoneId = zone.id;
      _stack.add(
        _PhoneWallRoute(
          query: _defaultWallQuery(ZoneWallScope(zone.id)),
          title: zone.name,
          iconKey: zone.iconKey,
          unit: zone.unit,
          zoneId: zone.id,
        ),
      );
    });
  }

  void _openWallQuery(WallQuery query, String title, String iconKey, String unit) {
    setState(() {
      _stack.add(
        _PhoneWallRoute(
          query: query,
          title: title,
          iconKey: iconKey,
          unit: unit,
        ),
      );
    });
  }

  void _openDetail(String itemId) {
    if (itemId.isEmpty) return;
    setState(() {
      _stack.add(_PhoneDetailRoute(itemId));
    });
  }

  void _openSettings({PhoneSettingsSection? section}) {
    setState(() {
      _stack.add(_PhoneSettingsRoute(initialSection: section));
    });
  }

  void _openMobileNetSettings() {
    setState(() {
      _stack.add(const _PhoneMobileNetRoute());
    });
  }

  void _openStorageLimitSettings() {
    setState(() {
      _stack.add(const _PhoneStorageLimitRoute());
    });
  }

  Future<void> _openPlayer(
    PlayTarget target, {
    CardArtwork? art,
    bool bypassWifiCheck = false,
  }) async {
    if (!bypassWifiCheck) {
      final network = await _networkMonitor.currentNetwork();
      if (!mounted) return;
      final policy =
          widget.services.preferences.current.mobileNetworkPlaybackPolicy;
      if (decideMobileNetworkPlayback(network: network, policy: policy) ==
          PhonePlaybackStartDecision.askWifiOnly) {
        setState(() {
          _pendingWifiTarget = target;
          _pendingWifiArt = art;
        });
        return;
      }
    }
    final opener = widget.services.openPlayer;
    if (opener == null || !mounted) return;
    await opener(context, target, art: art);
  }

  Future<void> _confirmHostWifiPlayAnyway() async {
    final target = _pendingWifiTarget;
    final art = _pendingWifiArt;
    setState(() {
      _pendingWifiTarget = null;
      _pendingWifiArt = null;
    });
    if (target != null) {
      PhoneMobilePlaybackPermit.armPendingLaunchGrant(target.itemId);
      try {
        await _openPlayer(target, art: art, bypassWifiCheck: true);
      } finally {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
      }
    }
  }

  Future<void> _confirmHostWifiQueueDownload() async {
    final target = _pendingWifiTarget;
    setState(() {
      _pendingWifiTarget = null;
      _pendingWifiArt = null;
    });
    if (target == null) return;
    final queue = _downloadQueue;
    final msg = queue == null
        ? '下载服务未就绪'
        : await queue.enqueueWhenWifi(target);
    if (!mounted) return;
    _hostToastTimer?.cancel();
    setState(() => _hostToast = msg);
    _hostToastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _hostToast = null);
    });
  }

  ZoneTile? _resolveLibraryRootZone() {
    if (_zones.isEmpty) return null;
    if (_lastZoneId != null) {
      final hit = _zones.where((z) => z.id == _lastZoneId).firstOrNull;
      if (hit != null) return hit;
    }
    return _zones.first;
  }

  Widget _buildActiveView() {
    if (widget.child != null) return widget.child!;
    if (_stack.isNotEmpty) {
      final top = _stack.last;
      if (_offline &&
          top is! _PhoneSettingsRoute &&
          top is! _PhoneMobileNetRoute &&
          top is! _PhoneStorageLimitRoute) {
        return PhoneOfflineNoticePage(
          currentTab: _tab,
          onSelectTab: _selectTab,
          onOpenDownloads: () => _selectTab(PhoneTab.downloads),
        );
      }
      return switch (top) {
        _PhoneWallRoute() => PhoneWallView(
            key: ValueKey('wall_${top.zoneId ?? top.title}_${_stack.length}'),
            services: widget.services,
            initialQuery: top.query,
            title: top.title,
            iconKey: top.iconKey,
            unit: top.unit,
            showBack: true,
            canSwitchZone: false,
            onBack: _handleBack,
            onOpenDetail: _openDetail,
            onSelectTab: _selectTab,
          ),
        _PhoneDetailRoute(:final itemId) => PhoneDetailView(
            key: ValueKey('detail_${itemId}_${_stack.length}'),
            services: widget.services,
            itemId: itemId,
            onBack: _handleBack,
            onPlayTarget: (t, {art}) =>
                _openPlayer(t, art: art, bypassWifiCheck: true),
            onSelectTab: _selectTab,
            networkMonitor: _networkMonitor,
            downloadQueue: _downloadQueue,
          ),
        _PhoneSettingsRoute(:final initialSection) => PhoneSettingsView(
            key: ValueKey('settings_${_stack.length}'),
            services: widget.services,
            initialSection: initialSection,
            onBack: _handleBack,
            onOpenMobileNet: _openMobileNetSettings,
            onOpenStorageLimit: _openStorageLimitSettings,
          ),
        _PhoneMobileNetRoute() => PhoneMobileNetSettingsView(
            key: ValueKey('settings_mobile_${_stack.length}'),
            services: widget.services,
            onBack: _handleBack,
          ),
        _PhoneStorageLimitRoute() => PhoneStorageLimitSettingsView(
            key: ValueKey('settings_storage_limit_${_stack.length}'),
            onBack: _handleBack,
          ),
      };
    }

    if (_offline && _tab != PhoneTab.downloads) {
      return PhoneOfflineNoticePage(
        currentTab: _tab,
        onSelectTab: _selectTab,
        onOpenDownloads: () => _selectTab(PhoneTab.downloads),
      );
    }

    return switch (_tab) {
      PhoneTab.home => PhoneHomeView(
          services: widget.services,
          homeCache: _homeCache,
          onSelectTab: _selectTab,
          onOpenZone: _openZoneWall,
          onOpenWallQuery: _openWallQuery,
          onOpenDetail: _openDetail,
          onPlayTarget: _openPlayer,
          onOpenSettings: _openSettings,
          onZonesLoaded: (zones) {
            if (!mounted) return;
            setState(() {
              _zones = zones;
              _lastZoneId ??= zones.firstOrNull?.id;
            });
          },
        ),
      PhoneTab.library => _buildLibraryRoot(),
      PhoneTab.search => PhoneSearchPage(
          state: const PhoneSearchState(downloadBadge: 0),
          onSelectTab: _selectTab,
        ),
      PhoneTab.downloads => PhoneDownloadsView(
          networkMonitor: _networkMonitor,
          onOpenSettings: () =>
              _openSettings(section: PhoneSettingsSection.downloads),
          onPlayTarget: (t, {art}) =>
              _openPlayer(t, art: art, bypassWifiCheck: true),
          onGoLibrary: () => _selectTab(PhoneTab.library),
          onSelectTab: _selectTab,
        ),
    };
  }

  Widget _buildLibraryRoot() {
    final zone = _resolveLibraryRootZone();
    if (zone == null) {
      return PhoneHomeView(
        services: widget.services,
        homeCache: _homeCache,
        onSelectTab: _selectTab,
        onOpenZone: _openZoneWall,
        onOpenWallQuery: _openWallQuery,
        onOpenDetail: _openDetail,
        onPlayTarget: _openPlayer,
        onOpenSettings: _openSettings,
        onZonesLoaded: (zones) {
          if (!mounted) return;
          setState(() {
            _zones = zones;
            _lastZoneId ??= zones.firstOrNull?.id;
          });
        },
      );
    }
    return PhoneWallView(
      key: ValueKey('lib_root_${zone.id}'),
      services: widget.services,
      initialQuery: _defaultWallQuery(ZoneWallScope(zone.id)),
      title: zone.name,
      iconKey: zone.iconKey,
      unit: zone.unit,
      showBack: false,
      canSwitchZone: true,
      availableZones: _zones,
      selectedZoneId: zone.id,
      onSelectZone: (next) => setState(() => _lastZoneId = next.id),
      onOpenDetail: _openDetail,
      onSelectTab: _selectTab,
    );
  }

  @override
  Widget build(BuildContext context) {
    return EvThemeScope(
      preferences: widget.services.preferences,
      child: PopScope(
        canPop: _stack.isEmpty && _tab == PhoneTab.home,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _handleBack();
        },
        child: KeyedSubtree(
          key: const Key('ev_phone_host'),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildActiveView(),
              if (_pendingWifiTarget != null)
                PhoneBottomSheetOverlay(
                  onDismiss: _handleBack,
                  child: PhoneWifiAskSheetContent(
                    data: PhoneWifiAskSheetData(
                      playAnywayLabel: formatWifiOnlyPlayAnywayLabel(null),
                    ),
                    onPlayAnyway: () => unawaited(_confirmHostWifiPlayAnyway()),
                    onQueueDownload: () =>
                        unawaited(_confirmHostWifiQueueDownload()),
                    onCancel: _handleBack,
                  ),
                ),
              if (_hostToast != null)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 96,
                  child: Center(
                    child: PhoneGlass(
                      borderRadius: 22,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      child: Builder(
                        builder: (ctx) => Text(
                          _hostToast!,
                          style: PhoneText.body(EvTheme.of(ctx), size: 15),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
