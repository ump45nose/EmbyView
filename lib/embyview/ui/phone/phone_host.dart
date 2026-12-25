import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../contracts/downloads.dart';
import '../../contracts/media.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';
import '../../logic/downloads/downloads_logic.dart';
import '../../logic/downloads/phone_mobile_network.dart';
import '../../logic/home/home_logic.dart';
import '../../logic/player/mobile_network_playback.dart';
import '../../logic/search/search_logic.dart';
import '../../logic/shell/current_profile_logic.dart';
import '../../logic/shell/nav_logic.dart';
import '../detail/ev_version_picker.dart';
import '../icons/ev_icons.dart';
import '../../logic/login/ev_login_models.dart';
import '../shell/ev_menu_channel.dart';
import '../theme/ev_motion.dart';
import '../theme/ev_scale.dart';
import '../theme/ev_theme.dart';
import 'collection/phone_collection_view.dart';
import 'detail/phone_detail_view.dart';
import 'downloads/phone_downloads_view.dart';
import 'home/phone_home_page.dart';
import 'home/phone_home_view.dart';
import 'kit/phone_motion.dart';
import 'kit/phone_tab_bar_cover.dart';
import 'kit/phone_widgets.dart';
import 'learning/phone_vocab_view.dart';
import 'login/phone_login_view.dart';
import 'network/phone_mobile_network.dart';
import 'network/phone_wifi_ask_sheet.dart';
import 'person/phone_person_view.dart';
import 'phone_portrait_orientation.dart';
import 'player/phone_player_page.dart';
import 'search/phone_search_view.dart';
import 'settings/phone_settings_page.dart';
import 'settings/phone_settings_view.dart';
import 'shell/phone_shell.dart';
import 'users/phone_users_view.dart';
import 'wall/phone_wall_view.dart';
import 'zone/phone_zone_view.dart';

sealed class _PhoneRoot {
  const _PhoneRoot();
}

final class _PhoneHomeRoot extends _PhoneRoot {
  const _PhoneHomeRoot();
}

final class _PhoneFavRoot extends _PhoneRoot {
  const _PhoneFavRoot();
}

final class _PhoneZoneHomeRoot extends _PhoneRoot {
  const _PhoneZoneHomeRoot(this.zoneId);
  final String zoneId;
}

final class _PhoneZoneWallRoot extends _PhoneRoot {
  const _PhoneZoneWallRoot(this.zoneId);
  final String zoneId;
}

final class _PhoneDownloadsRoot extends _PhoneRoot {
  const _PhoneDownloadsRoot();
}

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
  const _PhoneDetailRoute(this.itemId, {this.seedCard});
  final String itemId;
  final MediaCard? seedCard;
}

final class _PhoneCollectionRoute extends _PhoneRoute {
  const _PhoneCollectionRoute(this.collectionId);
  final String collectionId;
}

final class _PhonePersonRoute extends _PhoneRoute {
  const _PhonePersonRoute(this.personId, {this.name, this.roleHint});
  final String personId;
  final String? name;
  final String? roleHint;
}

final class _PhoneSearchRoute extends _PhoneRoute {
  const _PhoneSearchRoute({this.initialQuery});
  final String? initialQuery;
}

final class _PhoneVocabRoute extends _PhoneRoute {
  const _PhoneVocabRoute();
}

final class _PhoneSettingsRoute extends _PhoneRoute {
  const _PhoneSettingsRoute({this.initialSection, this.focusTarget});
  final PhoneSettingsSection? initialSection;
  final PhoneSettingsFocusTarget? focusTarget;
}

final class _PhoneMobileNetRoute extends _PhoneRoute {
  const _PhoneMobileNetRoute();
}

final class _PhoneStorageLimitRoute extends _PhoneRoute {
  const _PhoneStorageLimitRoute();
}

final class _PhoneUsersRoute extends _PhoneRoute {
  const _PhoneUsersRoute();
}

final class _PhoneLoginRoute extends _PhoneRoute {
  const _PhoneLoginRoute({required this.initialStep, this.serverId});
  final EvLoginStep initialStep;
  final String? serverId;
}

/// Top-level phone host for EmbyView Android phone (and macOS forced phone mode).
/// Owns a single [HomeCache], manages Navigation v3 chrome (top bar, bottom tab
/// bar, zone drawer) and pushed secondary routes, and locks orientation to
/// portrait while browsing.
class EvPhoneHost extends StatefulWidget {
  const EvPhoneHost({
    super.key,
    required this.services,
    this.initialRoute,
    this.child,
    this.networkMonitor,
    this.downloadQueue,
    this.downloadsLogic,
    this.loginBackendBuilder,
    this.onLoginSignedIn,
    this.onCloseActivePlayer,
  });

  final EmbyViewServices services;
  final String? initialRoute;
  final Widget? child;
  final PhoneNetworkMonitor? networkMonitor;
  final PhoneDownloadQueue? downloadQueue;
  final DownloadsLogic? downloadsLogic;
  final EvLoginBackend? Function()? loginBackendBuilder;
  final FutureOr<void> Function(BuildContext context)? onLoginSignedIn;
  final VoidCallback? onCloseActivePlayer;

  @override
  State<EvPhoneHost> createState() => _EvPhoneHostState();
}

class _EvPhoneHostState extends State<EvPhoneHost> {
  final _versions = EvVersionPicker();
  final HomeCache _homeCache = HomeCache();
  HomeLogic? _bootstrapHomeLogic;
  NavLogic? _navLogic;
  SearchLogic? _searchLogic;
  final TextEditingController _searchController = TextEditingController();
  _PhoneRoot _root = const _PhoneHomeRoot();
  final List<_PhoneRoute> _stack = [];

  /// Top-level pages kept mounted after they were shown, oldest first, so
  /// switching back is instant and keeps scroll position and filters. Values
  /// are the last built widgets: reusing the instance keeps hidden pages from
  /// rebuilding.
  final Map<Key, Widget> _keptRoots = {};
  static const _maxKeptRoots = 6;
  final PhoneTabBarCover _tabBarCover = PhoneTabBarCover();

  /// Counts account changes, so that no page survives one.
  int _sessionEpoch = 0;
  PhoneRouteDirection _navDirection = PhoneRouteDirection.push;
  List<ZoneTile> _zones = const [];
  String? _lastZoneId;
  late CurrentProfileLogic _currentProfile;
  bool _drawerOpen = false;
  bool _wallSheetOpen = false;
  ThemeMode? _routeThemeOverride;
  PhoneTabBarMode? _routeTabModeOverride;
  PhoneTabBarMode _prefTabMode = PhoneTabBarMode.iconAndText;
  StreamSubscription<LocalPreferences>? _prefsSub;
  double _routeScrollOffset = 0;
  String? _routeWallSheet;
  WallSort? _routeWallSort;
  WatchFilter? _routeWallWatched;
  YearRange? _routeWallYears;
  TechFilter? _routeWallTech;
  bool _routeWallError = false;
  bool _routeDownloadsOffline = false;
  String? _routePlayerItemId;
  String? _routePlayerSeriesId;
  String? _routePlayerState;
  Object? _menuToken;
  PlayTarget? _pendingWifiTarget;
  CardArtwork? _pendingWifiArt;
  String? _hostNotice;
  PhoneNoticeTone _hostNoticeTone = PhoneNoticeTone.info;
  EvIconData? _hostNoticeIcon;
  String? _hostNoticeActionLabel;
  VoidCallback? _hostNoticeAction;
  Timer? _hostNoticeTimer;
  bool _launchSplashVisible = false;
  bool _launchSplashMounted = false;
  bool _launchSplashAnimateEntrance = true;
  bool _launchContentReady = false;
  bool _launchMinElapsed = false;
  bool _launchPrecaching = false;
  DateTime? _launchStartedAt;
  Timer? _launchSplashMinTimer;
  Timer? _launchSplashMaxTimer;
  StreamSubscription<PhoneNetworkKind>? _networkSub;
  bool _offline = false;
  int _homeReconnectSequence = 0;
  int? _pendingHomeReconnect;
  final _usersKey = GlobalKey<PhoneUsersViewState>();
  final _loginKey = GlobalKey<PhoneLoginViewState>();

  PhoneNetworkMonitor get _networkMonitor =>
      widget.networkMonitor ?? ConnectivityPhoneNetworkMonitor.shared;
  DownloadsLogic? get _downloadsLogic =>
      widget.downloadsLogic ?? DownloadsLogic.current;
  PhoneDownloadQueue? get _downloadQueue =>
      widget.downloadQueue ?? _downloadsLogic;

  @override
  void initState() {
    super.initState();
    _bindCurrentProfile();
    PhonePortraitOrientation.acquire(this);
    _navLogic = NavLogic.forServices(widget.services);
    final cachedZones = _navLogic?.state.zones ?? const <ZoneTile>[];
    if (cachedZones.isNotEmpty) {
      _zones = cachedZones;
      _lastZoneId ??= cachedZones.first.id;
    }
    _bindPreferences();
    final platformRoute = WidgetsBinding.instance.platformDispatcher.defaultRouteName;
    final effectiveInitialRoute = widget.initialRoute ??
        (platformRoute.startsWith('/embyview/') ? platformRoute : null);
    _applyInitialRoute(effectiveInitialRoute);
    _offline = _downloadsLogic?.offline ?? false;
    unawaited(_initNetwork());
    _networkSub = _networkMonitor.onNetworkChanged.listen((kind) {
      final nextOffline = kind == PhoneNetworkKind.offline;
      final wasOffline = _offline;
      if (mounted && nextOffline != _offline) {
        setState(() {
          _offline = nextOffline;
          if (!nextOffline && wasOffline) {
            _pendingHomeReconnect = ++_homeReconnectSequence;
          }
        });
      }
      if (!mounted) return;
      if (nextOffline && !wasOffline) {
        _showNotice(
          '已断开连接 · 仅可看已下载',
          tone: PhoneNoticeTone.warning,
          icon: EvIcons.airplane,
          actionLabel: _root is _PhoneDownloadsRoot ? null : '去下载',
          onAction: _root is _PhoneDownloadsRoot
              ? null
              : () => _selectNavId(PhoneNavIds.downloads),
          persistent: true,
        );
      } else if (!nextOffline && wasOffline) {
        _showNotice(
          '已重新连接',
          tone: PhoneNoticeTone.success,
        );
      } else if (kind == PhoneNetworkKind.cellular) {
        _showNotice(
          '正在使用移动网络',
          tone: PhoneNoticeTone.warning,
          icon: EvIcons.cell,
          actionLabel: '改',
          onAction: () => _openSettings(section: PhoneSettingsSection.downloads),
          duration: const Duration(seconds: 4),
        );
      }
    });
    _menuToken = EvMenuChannel.instance.registerHandler(
      (action, _) => action == EvMenuAction.back ? _handleBack() : false,
    );
    if (_root is! _PhoneHomeRoot || _stack.isNotEmpty) {
      _bootstrapZonesIfNeeded();
    } else if (widget.child == null && effectiveInitialRoute == null) {
      final handedOff = PhoneLaunchSplashOverlay.consumeStartupHandoff();
      final startedAt = handedOff
          ? (PhoneLaunchSplashOverlay.entranceStartedAt ?? DateTime.now())
          : DateTime.now();
      _launchStartedAt = startedAt;
      final elapsed = DateTime.now().difference(startedAt);
      const maxSplashDuration = Duration(milliseconds: 1500);
      const minSplashDuration = Duration(milliseconds: 700);
      final remainingMax = maxSplashDuration - elapsed;
      if ((handedOff && PhoneLaunchSplashOverlay.hasTimedOut) ||
          remainingMax <= Duration.zero) {
        _launchSplashVisible = false;
        _launchSplashMounted = false;
        _launchContentReady = true;
        _launchMinElapsed = true;
        PhoneLaunchSplashOverlay.clearStartupTimeline();
      } else {
        _launchSplashVisible = true;
        _launchSplashMounted = true;
        // Keep entrance animation running continuously from startup handoff
        // instead of snapping straight to 1.0.
        _launchSplashAnimateEntrance = true;
        final remainingMin = minSplashDuration - elapsed;
        if (remainingMin <= Duration.zero) {
          _launchMinElapsed = true;
        } else {
          _launchSplashMinTimer = Timer(remainingMin, () {
            _launchMinElapsed = true;
            _maybeDismissLaunchSplash();
          });
        }
        _launchSplashMaxTimer = Timer(remainingMax, () {
          _launchContentReady = true;
          _launchMinElapsed = true;
          _maybeDismissLaunchSplash();
        });
      }
    }
    if (_routePlayerItemId != null && _routePlayerItemId!.isNotEmpty) {
      final itemId = _routePlayerItemId!;
      final seriesId = _routePlayerSeriesId;
      final demoState = _routePlayerState;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        PhonePlayerPage.pendingDemoState = demoState;
        unawaited(
          _openPlayer(
            PlayTarget(itemId: itemId, seriesId: seriesId),
            bypassWifiCheck: true,
          ),
        );
      });
    }
  }

  void _bootstrapZonesIfNeeded() {
    if (_zones.isNotEmpty || _bootstrapHomeLogic != null) return;
    final logic = HomeLogic(services: widget.services, cache: _homeCache);
    _bootstrapHomeLogic = logic;
    void onUpdate() {
      final s = logic.state;
      final zones = s.zones.isNotEmpty ? s.zones : (s.home?.zones ?? const <ZoneTile>[]);
      if (zones.isNotEmpty && mounted) {
        _onZonesLoaded(zones);
      }
    }

    logic.addListener(onUpdate);
    if (logic.state.home == null) {
      unawaited(logic.load(refreshZones: true));
    } else {
      onUpdate();
    }
  }

  void _onZonesLoaded(List<ZoneTile> zones) {
    if (zones.isEmpty) return;
    _applyUpdatedZones(zones, allowEmpty: false);
  }

  void _onZonesUpdated(List<ZoneTile> zones) {
    _homeCache.clear();
    // Edited zones may list different titles: only the page beneath settings
    // stays, and it refreshes itself when shown again.
    final current = _rootRouteKey();
    _keptRoots.removeWhere((key, _) => key != current);
    _applyUpdatedZones(zones, allowEmpty: true);
  }

  void _applyUpdatedZones(List<ZoneTile> zones, {required bool allowEmpty}) {
    if (zones.isEmpty && !allowEmpty) return;
    final nav = _navLogic;
    if (nav != null) {
      nav.setZones(zones);
      if (zones.isNotEmpty) {
        unawaited(nav.prefetchZoneRails());
      }
    }
    final validIds = {for (final z in zones) z.id};
    setState(() {
      _zones = List<ZoneTile>.unmodifiable(zones);
      if (_lastZoneId != null && !validIds.contains(_lastZoneId)) {
        _lastZoneId = zones.firstOrNull?.id;
      } else {
        _lastZoneId ??= zones.firstOrNull?.id;
      }

      // If the active root zone was deleted, fall back cleanly to Home instead
      // of leaving a dead or blank screen when returning from Settings.
      switch (_root) {
        case _PhoneZoneHomeRoot(:final zoneId):
          if (zoneId.isEmpty && zones.isNotEmpty) {
            _root = _PhoneZoneHomeRoot(zones.first.id);
          } else if (zoneId.isNotEmpty && !validIds.contains(zoneId)) {
            _root = const _PhoneHomeRoot();
          }
        case _PhoneZoneWallRoot(:final zoneId):
          if (zoneId.isEmpty && zones.isNotEmpty) {
            _root = _PhoneZoneWallRoot(zones.first.id);
          } else if (zoneId.isNotEmpty && !validIds.contains(zoneId)) {
            _root = const _PhoneHomeRoot();
          }
        case _PhoneHomeRoot() || _PhoneFavRoot() || _PhoneDownloadsRoot():
          break;
      }

      final keepable = {
        const ValueKey('route_root_home'),
        const ValueKey('route_root_fav'),
        const ValueKey('route_root_downloads'),
        for (final id in validIds) ...[
          ValueKey('route_root_zone_home_$id'),
          ValueKey('route_root_zone_wall_$id'),
        ],
      };
      _keptRoots.removeWhere((key, _) => !keepable.contains(key));

      // Drop any pushed wall routes beneath settings that pointed to a deleted zone.
      _stack.removeWhere(
        (route) =>
            route is _PhoneWallRoute &&
            route.zoneId != null &&
            !validIds.contains(route.zoneId),
      );
    });
  }

  void _bindCurrentProfile() {
    _currentProfile = CurrentProfileLogic(widget.services)
      ..addListener(() {
        if (mounted) setState(() {});
      });
  }

  void _bindPreferences() {
    unawaited(_prefsSub?.cancel());
    final current = widget.services.preferences.current;
    _prefTabMode = current.phoneTabBarMode;
    unawaited(PhoneLaunchSplashOverlay.syncSystemSplashTheme(current.theme));
    _prefsSub = widget.services.preferences.changes.listen((p) {
      unawaited(PhoneLaunchSplashOverlay.syncSystemSplashTheme(p.theme));
      if (mounted && p.phoneTabBarMode != _prefTabMode) {
        setState(() => _prefTabMode = p.phoneTabBarMode);
      }
    });
  }

  Future<void> _initNetwork() async {
    final kind = await _networkMonitor.currentNetwork();
    final nextOffline = kind == PhoneNetworkKind.offline;
    if (mounted && nextOffline != _offline) {
      final wasOffline = _offline;
      setState(() {
        _offline = nextOffline;
        if (!nextOffline && wasOffline) {
          _pendingHomeReconnect = ++_homeReconnectSequence;
        }
      });
    }
    if (nextOffline) {
      _markLaunchContentReady(null);
    }
  }

  void _markLaunchContentReady(ImageProvider<Object>? heroBackdrop) {
    if (_launchContentReady || _launchPrecaching) return;
    if (heroBackdrop != null && _launchSplashVisible && mounted) {
      final startedAt = _launchStartedAt;
      final remaining = startedAt == null
          ? const Duration(milliseconds: 1500)
          : const Duration(milliseconds: 1500) - DateTime.now().difference(startedAt);
      if (remaining > Duration.zero) {
        _launchPrecaching = true;
        unawaited(
          precacheImage(heroBackdrop, context)
              .timeout(remaining)
              .catchError((Object _) {})
              .whenComplete(() {
                _launchPrecaching = false;
                _launchContentReady = true;
                _maybeDismissLaunchSplash();
              }),
        );
        return;
      }
    }
    _launchContentReady = true;
    _maybeDismissLaunchSplash();
  }

  void _maybeDismissLaunchSplash() {
    if (!_launchSplashVisible || !_launchContentReady || !_launchMinElapsed) {
      return;
    }
    _launchSplashMinTimer?.cancel();
    _launchSplashMaxTimer?.cancel();
    if (mounted) {
      setState(() => _launchSplashVisible = false);
    }
  }

  @override
  void didUpdateWidget(EvPhoneHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId) {
      widget.onCloseActivePlayer?.call();
      PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
      _launchSplashMinTimer?.cancel();
      _launchSplashMaxTimer?.cancel();
      _launchSplashVisible = false;
      _launchSplashMounted = false;
      PhoneLaunchSplashOverlay.clearStartupTimeline();
      _bootstrapHomeLogic?.dispose();
      _bootstrapHomeLogic = null;
      _navLogic?.dispose();
      _navLogic = NavLogic.forServices(widget.services);
      _bindPreferences();
      _currentProfile.dispose();
      _bindCurrentProfile();
      _homeCache.clear();
      _pendingHomeReconnect = null;
      _searchLogic?.dispose();
      _searchLogic = null;
      _searchController.clear();
      _stack.clear();
      _keptRoots.clear();
      _wallSheetOpen = false;
      _sessionEpoch++;
      _zones = _navLogic?.state.zones ?? const [];
      _lastZoneId = _zones.firstOrNull?.id;
      _drawerOpen = false;
      _root = const _PhoneHomeRoot();
    }
  }

  @override
  void dispose() {
    _hostNoticeTimer?.cancel();
    _launchSplashMinTimer?.cancel();
    _launchSplashMaxTimer?.cancel();
    _currentProfile.dispose();
    unawaited(_prefsSub?.cancel());
    unawaited(_networkSub?.cancel());
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    _bootstrapHomeLogic?.dispose();
    _bootstrapHomeLogic = null;
    _navLogic?.dispose();
    _navLogic = null;
    _homeCache.clear();
    _searchLogic?.dispose();
    _searchLogic = null;
    _searchController.dispose();
    _tabBarCover.dispose();
    PhonePortraitOrientation.release(this);
    super.dispose();
  }

  void _applyInitialRoute(String? raw) {
    if (raw == null || raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;

    final themeParam = uri.queryParameters['theme']?.trim().toLowerCase();
    if (themeParam == 'paper' || themeParam == 'anthropic') {
      _routeThemeOverride = ThemeMode.paper;
    } else if (themeParam == 'cinema') {
      _routeThemeOverride = ThemeMode.cinema;
    }

    final tabModeParam = uri.queryParameters['tabMode'];
    if (tabModeParam != null && tabModeParam.isNotEmpty) {
      _routeTabModeOverride = parsePhoneTabBarMode(tabModeParam);
    }

    if (uri.queryParameters['drawer'] == '1') {
      _drawerOpen = true;
    }

    final scrollParam = double.tryParse(uri.queryParameters['scroll'] ?? '');
    if (scrollParam != null && scrollParam > 0) {
      _routeScrollOffset = scrollParam;
    }

    final noticeParam = uri.queryParameters['notice']?.trim().toLowerCase();
    if (noticeParam == 'offline') {
      _hostNotice = '连不上 Emby · 10 秒后重试';
      _hostNoticeTone = PhoneNoticeTone.warning;
      _hostNoticeIcon = EvIcons.airplane;
      _hostNoticeActionLabel = '立即重试';
      _hostNoticeAction = () => _showNotice('正在重试连接…');
    } else if (noticeParam == 'cellular') {
      _hostNotice = '正在使用移动网络 · 原画';
      _hostNoticeTone = PhoneNoticeTone.warning;
      _hostNoticeIcon = EvIcons.cell;
      _hostNoticeActionLabel = '改';
      _hostNoticeAction = () =>
          _openSettings(section: PhoneSettingsSection.downloads);
    } else if (noticeParam == 'cellular_blocked') {
      _hostNotice = '当前为移动网络，已设为不播';
      _hostNoticeTone = PhoneNoticeTone.warning;
      _hostNoticeIcon = EvIcons.cell;
      _hostNoticeActionLabel = '去设置';
      _hostNoticeAction = () =>
          _openSettings(section: PhoneSettingsSection.downloads);
    } else if (noticeParam == 'switched') {
      _hostNotice = '内网连不上，已换到备用地址';
      _hostNoticeTone = PhoneNoticeTone.success;
    } else if (noticeParam == 'recovered') {
      _hostNotice = '已重新连接';
      _hostNoticeTone = PhoneNoticeTone.success;
    }

    final sheetParam = uri.queryParameters['sheet']?.trim().toLowerCase();
    if (sheetParam == 'sort' || sheetParam == 'filter') {
      _routeWallSheet = sheetParam;
    }
    final sortParam = uri.queryParameters['sort']?.trim().toLowerCase();
    if (sortParam != null && sortParam.isNotEmpty) {
      _routeWallSort = WallSort.values
          .where((s) => s.name == sortParam)
          .firstOrNull;
    }
    final filterParam = uri.queryParameters['filter']?.trim().toLowerCase();
    if (filterParam != null && filterParam.isNotEmpty) {
      _routeWallWatched = WatchFilter.values
          .where((w) => w.name == filterParam)
          .firstOrNull;
    }
    final yearParam = int.tryParse(uri.queryParameters['year'] ?? '');
    if (yearParam != null && yearParam > 0) {
      _routeWallYears = YearRange(from: yearParam, to: yearParam);
    }
    final techParam = uri.queryParameters['tech']?.trim();
    if (techParam != null && techParam.isNotEmpty) {
      _routeWallTech = TechFilter.values
          .where((t) => t.name == techParam)
          .firstOrNull;
    }
    if (uri.queryParameters['error'] == '1') {
      _routeWallError = true;
    }
    if (uri.queryParameters['offline'] == '1') {
      _routeDownloadsOffline = true;
    }

    final segs = uri.pathSegments;
    final idx = segs.indexOf('embyview');
    final rest = idx >= 0 ? segs.sublist(idx + 1) : segs;
    if (rest.isEmpty) return;
    switch (rest.first) {
      case 'home':
        _root = const _PhoneHomeRoot();
      case 'zone':
        final zoneId = uri.queryParameters['zone'] ?? '';
        if (zoneId.isNotEmpty) _lastZoneId = zoneId;
        _root = _PhoneZoneHomeRoot(zoneId);
      case 'wall':
        if (uri.queryParameters['fav'] == '1') {
          _root = const _PhoneFavRoot();
        } else {
          final zoneId = uri.queryParameters['zone'] ?? '';
          if (zoneId.isNotEmpty) _lastZoneId = zoneId;
          if (uri.queryParameters['pushed'] == '1' && zoneId.isNotEmpty) {
            _stack.add(
              _PhoneWallRoute(
                query: _defaultWallQuery(ZoneWallScope(zoneId)),
                title: uri.queryParameters['title'] ?? '片库',
                iconKey: 'nav_movie',
                zoneId: zoneId,
              ),
            );
          } else {
            _root = _PhoneZoneWallRoot(zoneId);
          }
        }
      case 'detail':
        if (rest.length > 1 && rest[1].isNotEmpty) {
          _stack.add(_PhoneDetailRoute(rest[1]));
        }
      case 'collection':
        if (rest.length > 1 && rest[1].isNotEmpty) {
          _stack.add(_PhoneCollectionRoute(rest[1]));
        }
      case 'person':
        if (rest.length > 1 && rest[1].isNotEmpty) {
          _stack.add(
            _PhonePersonRoute(
              rest[1],
              name: uri.queryParameters['name'],
              roleHint: uri.queryParameters['role'],
            ),
          );
        }
      case 'search':
        _stack.add(_PhoneSearchRoute(initialQuery: uri.queryParameters['q']));
      case 'vocab':
        _stack.add(const _PhoneVocabRoute());
      case 'downloads':
        _root = const _PhoneDownloadsRoot();
      case 'settings':
        final secParam = uri.queryParameters['section'];
        if (secParam == 'mobile') {
          _stack.add(const _PhoneSettingsRoute());
          _stack.add(const _PhoneMobileNetRoute());
        } else {
          final section = PhoneSettingsSection.values
              .where((s) => s.name == secParam)
              .firstOrNull;
          _stack.add(_PhoneSettingsRoute(initialSection: section));
        }
      case 'users':
        _stack.add(const _PhoneUsersRoute());
      case 'player':
        _routePlayerItemId = uri.queryParameters['itemId']?.trim();
        _routePlayerSeriesId = uri.queryParameters['seriesId']?.trim();
        _routePlayerState = uri.queryParameters['state']?.trim();
    }
  }

  bool _handleBack() {
    if (_drawerOpen) {
      setState(() => _drawerOpen = false);
      return true;
    }
    if (_pendingWifiTarget != null) {
      PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
      setState(() {
        _pendingWifiTarget = null;
        _pendingWifiArt = null;
      });
      return true;
    }
    if (_stack.isNotEmpty) {
      final top = _stack.last;
      if (top is _PhoneUsersRoute &&
          (_usersKey.currentState?.handleBack() ?? false)) {
        return true;
      }
      if (top is _PhoneLoginRoute &&
          (_loginKey.currentState?.handleBack() ?? false)) {
        return true;
      }
      setState(() {
        _navDirection = PhoneRouteDirection.pop;
        _stack.removeLast();
      });
      return true;
    }
    if (_root is! _PhoneHomeRoot) {
      setState(() {
        _navDirection = PhoneRouteDirection.pop;
        _root = const _PhoneHomeRoot();
      });
      return true;
    }
    return false;
  }

  static WallQuery _defaultWallQuery(
    WallScope scope, {
    WatchFilter watched = WatchFilter.all,
  }) => (
    scope: scope,
    sort: WallSort.title,
    sortOrder: WallSortOrder.ascending,
    watched: watched,
    genreId: null,
    years: null,
    technology: null,
  );

  void _selectNavId(String id) {
    if (_offline && id != PhoneNavIds.downloads) return;
    _forgetRootWithOpenSheet();
    setState(() {
      _drawerOpen = false;
      _navDirection = PhoneRouteDirection.switchTab;
      _stack.clear();
      if (id == PhoneNavIds.home) {
        _root = const _PhoneHomeRoot();
      } else if (id == PhoneNavIds.favorites) {
        _root = const _PhoneFavRoot();
      } else if (id == PhoneNavIds.downloads) {
        _root = const _PhoneDownloadsRoot();
      } else {
        // 点分区默认进「全部」海报墙（首页除外）
        _lastZoneId = id;
        _root = _PhoneZoneWallRoot(id);
      }
    });
  }

  /// A page left with its sheet open starts over instead of coming back so.
  void _forgetRootWithOpenSheet() {
    if (_wallSheetOpen) _keptRoots.remove(_rootRouteKey());
  }

  void _selectTopSegment(String segId) {
    _forgetRootWithOpenSheet();
    setState(() {
      _navDirection = PhoneRouteDirection.switchTab;
      if (segId == PhoneNavIds.home) {
        _root = const _PhoneHomeRoot();
      } else if (segId == PhoneNavIds.favorites) {
        _root = const _PhoneFavRoot();
      } else if (segId == 'zone') {
        final zoneId = _activeZoneId;
        if (zoneId != null && zoneId.isNotEmpty) {
          _root = _PhoneZoneHomeRoot(zoneId);
        }
      } else if (segId == 'wall') {
        final zoneId = _activeZoneId;
        if (zoneId != null && zoneId.isNotEmpty) {
          _root = _PhoneZoneWallRoot(zoneId);
        }
      }
    });
  }

  String? get _activeZoneId => switch (_root) {
    _PhoneZoneHomeRoot(:final zoneId) => zoneId.isNotEmpty ? zoneId : _lastZoneId ?? _zones.firstOrNull?.id,
    _PhoneZoneWallRoot(:final zoneId) => zoneId.isNotEmpty ? zoneId : _lastZoneId ?? _zones.firstOrNull?.id,
    _ => _lastZoneId ?? _zones.firstOrNull?.id,
  };

  String get _activeNavId => switch (_root) {
    _PhoneHomeRoot() => PhoneNavIds.home,
    _PhoneFavRoot() => PhoneNavIds.favorites,
    _PhoneZoneHomeRoot(:final zoneId) => zoneId.isNotEmpty ? zoneId : (_zones.firstOrNull?.id ?? PhoneNavIds.home),
    _PhoneZoneWallRoot(:final zoneId) => zoneId.isNotEmpty ? zoneId : (_zones.firstOrNull?.id ?? PhoneNavIds.home),
    _PhoneDownloadsRoot() => PhoneNavIds.downloads,
  };

  double? _activeDownloadProgress() {
    final dl = _downloadsLogic;
    if (dl == null) return null;
    for (final entry in dl.active) {
      if (entry.status == PhoneDownloadStatus.downloading) {
        return entry.progress.clamp(0.0, 1.0);
      }
    }
    return null;
  }

  List<PhoneNavTabItem> _buildNavTabs() => [
    const PhoneNavTabItem(
      id: PhoneNavIds.home,
      label: '首页',
      icon: EvIcons.navHome,
    ),
    for (final z in _zones.where((z) => z.kind != ZoneKind.documentaries).take(3))
      PhoneNavTabItem(
        id: z.id,
        label: z.name,
        icon: EvIcons.byKey(z.iconKey),
        isZone: true,
      ),
    const PhoneNavTabItem(
      id: PhoneNavIds.downloads,
      label: '下载',
      icon: EvIcons.download,
    ),
  ];

  List<PhoneDrawerItem> _buildDrawerItems(double? downloadProgress) => [
    const PhoneDrawerItem(
      id: PhoneNavIds.home,
      label: '首页',
      icon: EvIcons.navHome,
    ),
    const PhoneDrawerItem(
      id: PhoneNavIds.favorites,
      label: '收藏',
      icon: EvIcons.heart,
    ),
    for (var i = 0; i < _zones.length; i++)
      PhoneDrawerItem(
        id: _zones[i].id,
        label: _zones[i].name,
        icon: EvIcons.byKey(_zones[i].iconKey),
        isZone: true,
        gapBefore: i == 0,
        newCount: _navLogic?.state.rails[_zones[i].id]?.addedLast7Days ?? 0,
      ),
    PhoneDrawerItem(
      id: PhoneNavIds.downloads,
      label: '下载',
      icon: EvIcons.download,
      gapBefore: true,
      downloadProgress: downloadProgress,
    ),
  ];

  PhoneTopBarConfig? _buildTopBarConfig() {
    if (_stack.isNotEmpty) return null;
    if (_offline || _root is _PhoneDownloadsRoot) return null;

    final profile = _currentProfile.profile;
    final List<PhoneTopBarSegment> segments;
    final bool showBackdropFade;
    switch (_root) {
      case _PhoneHomeRoot():
        segments = const [
          PhoneTopBarSegment(id: PhoneNavIds.home, label: '首页', selected: true),
          PhoneTopBarSegment(id: PhoneNavIds.favorites, label: '收藏', selected: false),
        ];
        showBackdropFade = false;
      case _PhoneFavRoot():
        segments = const [
          PhoneTopBarSegment(id: PhoneNavIds.home, label: '首页', selected: false),
          PhoneTopBarSegment(id: PhoneNavIds.favorites, label: '收藏', selected: true),
        ];
        showBackdropFade = true;
      case _PhoneZoneHomeRoot():
        segments = const [
          PhoneTopBarSegment(id: 'zone', label: '主页', selected: true),
          PhoneTopBarSegment(id: 'wall', label: '全部', selected: false),
        ];
        showBackdropFade = false;
      case _PhoneZoneWallRoot():
        segments = const [
          PhoneTopBarSegment(id: 'zone', label: '主页', selected: false),
          PhoneTopBarSegment(id: 'wall', label: '全部', selected: true),
        ];
        showBackdropFade = true;
      case _PhoneDownloadsRoot():
        return null;
    }

    return PhoneTopBarConfig(
      segments: segments,
      onSelectSegment: _selectTopSegment,
      onOpenDrawer: () => setState(() => _drawerOpen = true),
      onOpenSearch: _openSearch,
      onOpenSettings: _openSettings,
      profileId: profile?.id ?? '',
      profileImage: profile?.avatar?.imageForWidth(
        (32 * MediaQuery.devicePixelRatioOf(context)).round(),
      ),
      showBackdropFade: showBackdropFade,
    );
  }

  void _openZoneWall(ZoneTile zone) {
    _selectNavId(zone.id);
  }

  void _pushRoute(_PhoneRoute route) {
    setState(() {
      _navDirection = PhoneRouteDirection.push;
      _stack.add(route);
    });
  }

  void _openWallQuery(WallQuery query, String title, String iconKey, String unit) {
    _pushRoute(
      _PhoneWallRoute(
        query: query,
        title: title,
        iconKey: iconKey,
        unit: unit,
      ),
    );
  }

  void _openDetail(String itemId, {MediaCard? seedCard}) {
    if (itemId.isEmpty) return;
    _pushRoute(_PhoneDetailRoute(itemId, seedCard: seedCard));
  }

  void _openDetailCard(MediaCard card) {
    final targetId = card.seriesId ?? card.id;
    if (targetId.isEmpty) return;
    _pushRoute(_PhoneDetailRoute(targetId, seedCard: card));
  }

  void _openCollection(String collectionId) {
    if (collectionId.isEmpty) return;
    _pushRoute(_PhoneCollectionRoute(collectionId));
  }

  void _openPerson(String personId, {String? name, String? roleHint}) {
    if (personId.isEmpty) return;
    _pushRoute(_PhonePersonRoute(personId, name: name, roleHint: roleHint));
  }

  void _openSearch() {
    _pushRoute(const _PhoneSearchRoute());
  }

  void _openVocab() {
    _pushRoute(const _PhoneVocabRoute());
  }

  void _openSettings({
    PhoneSettingsSection? section,
    PhoneSettingsFocusTarget? focusTarget,
  }) {
    _pushRoute(
      _PhoneSettingsRoute(
        initialSection: section,
        focusTarget: focusTarget,
      ),
    );
  }

  void _openMobileNetSettings() {
    _pushRoute(const _PhoneMobileNetRoute());
  }

  void _openStorageLimitSettings() {
    _pushRoute(const _PhoneStorageLimitRoute());
  }

  void _openUsers() {
    _pushRoute(const _PhoneUsersRoute());
  }

  void _openLogin(EvLoginStep step, {String? serverId}) {
    _pushRoute(_PhoneLoginRoute(initialStep: step, serverId: serverId));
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
      final decision = mobileNetworkPlaybackDecision(
        isCellular: network == PhoneNetworkKind.cellular,
        policy: policy,
      );
      if (network != PhoneNetworkKind.offline && decision != MobileNetworkPlaybackDecision.block) {
        final selected = await _versions.choose(context, widget.services, target);
        if (!mounted || selected == null) return;
        target = selected;
      }
      switch (decision) {
        case MobileNetworkPlaybackDecision.block:
          _showNotice(
            '当前为移动网络，已设为不播',
            tone: PhoneNoticeTone.warning,
            icon: EvIcons.cell,
            actionLabel: '去设置',
            onAction: () =>
                _openSettings(section: PhoneSettingsSection.downloads),
            duration: const Duration(seconds: 4),
          );
          return;
        case MobileNetworkPlaybackDecision.ask:
          setState(() {
            _pendingWifiTarget = target;
            _pendingWifiArt = art;
          });
          return;
        case MobileNetworkPlaybackDecision.play:
          break;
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

  void _showNotice(
    String message, {
    PhoneNoticeTone tone = PhoneNoticeTone.info,
    EvIconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    bool persistent = false,
    Duration duration = const Duration(seconds: 3),
  }) {
    _hostNoticeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _hostNotice = message;
      _hostNoticeTone = tone;
      _hostNoticeIcon = icon;
      _hostNoticeActionLabel = actionLabel;
      _hostNoticeAction = onAction;
    });
    if (!persistent) {
      _hostNoticeTimer = Timer(duration, () {
        if (mounted) {
          setState(() {
            _hostNotice = null;
            _hostNoticeActionLabel = null;
            _hostNoticeAction = null;
            _hostNoticeIcon = null;
          });
        }
      });
    }
  }

  void _showDownloadNotice(DownloadResult result) {
    final isAdded = result.isAdded;
    _showNotice(
      result.message,
      tone: isAdded ? PhoneNoticeTone.success : PhoneNoticeTone.info,
      icon: isAdded ? EvIcons.download : null,
      actionLabel: isAdded ? '去查看' : null,
      onAction: isAdded
          ? () {
              _hostNoticeTimer?.cancel();
              if (mounted) {
                setState(() {
                  _hostNotice = null;
                  _hostNoticeActionLabel = null;
                  _hostNoticeAction = null;
                  _hostNoticeIcon = null;
                });
              }
              _selectNavId(PhoneNavIds.downloads);
            }
          : null,
    );
  }

  Future<void> _confirmHostWifiQueueDownload() async {
    final target = _pendingWifiTarget;
    setState(() {
      _pendingWifiTarget = null;
      _pendingWifiArt = null;
    });
    if (target == null) return;
    final queue = _downloadQueue;
    final result = queue == null
        ? const DownloadResult.failed('下载服务未就绪')
        : await queue.enqueueWhenWifi(target);
    if (!mounted) return;
    _showDownloadNotice(result);
  }

  SearchLogic _ensureSearchLogic() {
    final existing = _searchLogic;
    if (existing != null) return existing;
    final created = SearchLogic(services: widget.services, includeGenres: true);
    _searchLogic = created;
    unawaited(Future<void>.microtask(created.loadLanding));
    return created;
  }

  ZoneTile? _findZone(String zoneId) {
    if (_zones.isEmpty) return null;
    if (zoneId.isNotEmpty) {
      final hit = _zones
          .where(
            (z) =>
                z.id == zoneId ||
                z.name == zoneId ||
                z.iconKey == zoneId ||
                z.iconKey == 'nav_$zoneId',
          )
          .firstOrNull;
      if (hit != null) return hit;
    }
    return _zones.first;
  }

  Key _wallRouteKey(_PhoneWallRoute route, int depth) =>
      ValueKey('route_wall_${route.zoneId ?? route.title}_$depth');

  Key _rootRouteKey() => switch (_root) {
    _PhoneHomeRoot() => const ValueKey('route_root_home'),
    _PhoneFavRoot() => const ValueKey('route_root_fav'),
    _PhoneZoneHomeRoot(:final zoneId) =>
      ValueKey('route_root_zone_home_${_findZone(zoneId)?.id ?? zoneId}'),
    _PhoneZoneWallRoot(:final zoneId) =>
      ValueKey('route_root_zone_wall_${_findZone(zoneId)?.id ?? zoneId}'),
    _PhoneDownloadsRoot() => const ValueKey('route_root_downloads'),
  };

  Widget _buildWallRoute(_PhoneWallRoute route, int depth) {
    return PhoneWallView(
      services: widget.services,
      initialQuery: route.query,
      title: route.title,
      iconKey: route.iconKey,
      unit: route.unit,
      showBack: true,
      showTopBar: false,
      canSwitchZone: false,
      onBack: _handleBack,
      onOpenDetail: route.iconKey == 'nav_box' ? _openCollection : _openDetail,
      onOpenDetailCard: route.iconKey == 'nav_box' ? null : _openDetailCard,
    );
  }

  bool get _showsRoot => widget.child == null && !_offline && _stack.isEmpty;

  bool get _rootKeepable => switch (_root) {
    _PhoneHomeRoot() || _PhoneFavRoot() => true,
    _PhoneZoneHomeRoot(:final zoneId) ||
    _PhoneZoneWallRoot(:final zoneId) => _findZone(zoneId) != null,
    _PhoneDownloadsRoot() => true,
  };

  /// Every page is wrapped the same way whether it is on top or kept beneath,
  /// so moving between the two keeps its state; the key drops that state when
  /// the account changes.
  Widget _framePage(PhoneShellChromeData chrome, Widget page) => KeyedSubtree(
    key: ValueKey(_sessionEpoch),
    child: PhoneShellChromeScope(data: chrome, child: page),
  );

  Map<Key, Widget> _buildPreservedLayers(
    PhoneShellChromeData chrome,
    Key activeRouteKey,
    Widget activeView,
  ) {
    if (widget.child != null || _offline) {
      _keptRoots.clear();
      return const {};
    }
    if (_showsRoot && _rootKeepable) {
      _keptRoots
        ..remove(activeRouteKey)
        ..[activeRouteKey] = activeView;
      while (_keptRoots.length > _maxKeptRoots) {
        _keptRoots.remove(_keptRoots.keys.first);
      }
    }
    final layers = {..._keptRoots};
    // Keep the nearest wall route beneath the top of the stack mounted.
    for (var i = _stack.length - 2; i >= 0; i--) {
      final candidate = _stack[i];
      if (candidate is _PhoneWallRoute) {
        layers[_wallRouteKey(candidate, i + 1)] = _framePage(
          chrome,
          _buildWallRoute(candidate, i + 1),
        );
        break;
      }
    }
    return layers;
  }

  Widget? _buildOfflineCachedHomeContent() {
    final cachedHome = _homeCache.cachedHomeFor(widget.services);
    final cachedZones = cachedHome != null && cachedHome.zones.isNotEmpty
        ? cachedHome.zones
        : (_zones.isNotEmpty
              ? _zones
              : (_navLogic?.state.zones ?? const <ZoneTile>[]));
    final shelves = <HomeShelf>[
      if (cachedHome != null) ...[
        if (cachedHome.recentMovies != null &&
            cachedHome.recentMovies!.items.isNotEmpty)
          cachedHome.recentMovies!,
        if (cachedHome.series != null && cachedHome.series!.items.isNotEmpty)
          cachedHome.series!,
        if (cachedHome.anime != null && cachedHome.anime!.items.isNotEmpty)
          cachedHome.anime!,
        if (cachedHome.documentaries != null &&
            cachedHome.documentaries!.items.isNotEmpty)
          cachedHome.documentaries!,
      ],
    ];
    if (cachedZones.isEmpty && shelves.isEmpty) return null;
    return PhoneOfflineCachedHomeContent(
      zones: cachedZones,
      shelves: shelves,
    );
  }

  /// Whether [route] is replaced by the offline notice without a network.
  static bool _needsNetwork(_PhoneRoute route) => switch (route) {
    _PhoneSettingsRoute() ||
    _PhoneMobileNetRoute() ||
    _PhoneStorageLimitRoute() ||
    _PhoneUsersRoute() ||
    _PhoneLoginRoute() ||
    _PhoneVocabRoute() => false,
    _ => true,
  };

  Widget _buildActiveView() {
    if (widget.child != null) return widget.child!;
    if (_stack.isNotEmpty) {
      final top = _stack.last;
      if (_needsNetwork(top) && _offline) {
        return PhoneOfflineNoticePage(
          activeTabId: _activeNavId,
          onSelectTabId: _selectNavId,
          onOpenDownloads: () => _selectNavId(PhoneNavIds.downloads),
        );
      }
      return switch (top) {
        _PhoneWallRoute() => _buildWallRoute(top, _stack.length),
        _PhoneDetailRoute(:final itemId, :final seedCard) => PhoneDetailView(
            key: ValueKey('detail_${itemId}_${_stack.length}'),
            services: widget.services,
            itemId: itemId,
            seedCard: seedCard,
            initialScrollOffset: _stack.length == 1 ? _routeScrollOffset : 0,
            onBack: _handleBack,
            onPlayTarget: (t, {art}) =>
                _openPlayer(t, art: art, bypassWifiCheck: true),
            onOpenDetail: _openDetail,
            onOpenDetailCard: _openDetailCard,
            onOpenCollection: _openCollection,
            onOpenPerson: _openPerson,
            onOpenDownloads: () => _selectNavId(PhoneNavIds.downloads),
            onOpenDownloadSettings: () =>
                _openSettings(section: PhoneSettingsSection.downloads),
            networkMonitor: _networkMonitor,
            downloadQueue: _downloadQueue,
          ),
        _PhoneCollectionRoute(:final collectionId) => PhoneCollectionView(
            key: ValueKey('collection_${collectionId}_${_stack.length}'),
            services: widget.services,
            collectionId: collectionId,
            onBack: _handleBack,
            onOpenDetail: _openDetail,
            onPlayTarget: _openPlayer,
          ),
        _PhonePersonRoute(:final personId, :final name, :final roleHint) =>
          PhonePersonView(
            key: ValueKey('person_${personId}_${_stack.length}'),
            services: widget.services,
            personId: personId,
            name: name,
            roleHint: roleHint,
            onBack: _handleBack,
            onOpenDetail: _openDetail,
            onOpenCollection: _openCollection,
          ),
        _PhoneSearchRoute(:final initialQuery) => (initialQuery != null &&
                initialQuery.trim().isNotEmpty)
            ? PhoneSearchView(
                key: ValueKey('search_${initialQuery}_${_stack.length}'),
                services: widget.services,
                initialQuery: initialQuery,
                onBack: _handleBack,
                onOpenDetail: _openDetail,
                onOpenCollection: _openCollection,
                onOpenPerson: _openPerson,
                onOpenWallQuery: _openWallQuery,
                onPlayTarget: _openPlayer,
              )
            : PhoneSearchView(
                key: ValueKey('search_${_stack.length}'),
                services: widget.services,
                logic: _ensureSearchLogic(),
                controller: _searchController,
                onBack: _handleBack,
                onOpenDetail: _openDetail,
                onOpenCollection: _openCollection,
                onOpenPerson: _openPerson,
                onOpenWallQuery: _openWallQuery,
                onPlayTarget: _openPlayer,
              ),
        _PhoneVocabRoute() => PhoneVocabView(
            key: ValueKey('vocab_${_stack.length}'),
            services: widget.services,
            onBack: _handleBack,
          ),
        _PhoneSettingsRoute(:final initialSection, :final focusTarget) =>
          PhoneSettingsView(
            key: ValueKey('settings_${_stack.length}'),
            services: widget.services,
            initialSection: initialSection,
            initialFocusTarget: focusTarget,
            onBack: _handleBack,
            onOpenVocab: _openVocab,
            onSwitchUser: _openUsers,
            onAddAccount: () => _openLogin(EvLoginStep.users),
            onSwitchServer: () => _openLogin(EvLoginStep.server),
            onZonesChanged: _onZonesUpdated,
            onSignedOut: () {
              if (!mounted) return;
              setState(() {
                _navDirection = PhoneRouteDirection.pop;
                _stack.clear();
                _root = const _PhoneHomeRoot();
              });
            },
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
        _PhoneUsersRoute() => PhoneUsersView(
            key: _usersKey,
            services: widget.services,
            onBack: _handleBack,
            onSelected: (_) {
              if (!mounted) return;
              setState(() {
                _stack.clear();
                _root = const _PhoneHomeRoot();
              });
            },
            onSignedOut: () {
              if (!mounted) return;
              setState(() => _stack.clear());
            },
            onAddUser: () => _openLogin(EvLoginStep.users),
            onSwitchServer: () => _openLogin(EvLoginStep.server),
            onCloseActivePlayer: widget.onCloseActivePlayer,
          ),
        _PhoneLoginRoute(:final initialStep, :final serverId) => PhoneLoginView(
            key: _loginKey,
            services: widget.services,
            backend: widget.loginBackendBuilder?.call(),
            initialStep: initialStep,
            initialServerId: serverId,
            onExit: () {
              if (!mounted) return;
              setState(() {
                _navDirection = PhoneRouteDirection.pop;
                if (_stack.isNotEmpty) _stack.removeLast();
              });
            },
            onSignedIn: () {
              if (!mounted) return;
              final cb = widget.onLoginSignedIn;
              if (cb != null) {
                unawaited(Future.sync(() => cb(context)));
              }
              setState(() {
                _navDirection = PhoneRouteDirection.switchTab;
                _stack.clear();
                _root = const _PhoneHomeRoot();
              });
            },
          ),
      };
    }

    if (_offline && _root is! _PhoneDownloadsRoot) {
      return PhoneOfflineNoticePage(
        activeTabId: _activeNavId,
        onSelectTabId: _selectNavId,
        onOpenDownloads: () => _selectNavId(PhoneNavIds.downloads),
        cachedContent: _root is _PhoneHomeRoot
            ? _buildOfflineCachedHomeContent()
            : null,
      );
    }

    return switch (_root) {
      _PhoneHomeRoot() => PhoneHomeView(
          services: widget.services,
          homeCache: _homeCache,
          initialScrollOffset: _routeScrollOffset,
          reconnectId: _pendingHomeReconnect,
          onReconnectFinished: (sessionId, reconnectId) {
            if (mounted &&
                widget.services.sessionId == sessionId &&
                _pendingHomeReconnect == reconnectId) {
              setState(() => _pendingHomeReconnect = null);
            }
          },
          onSelectTabId: _selectNavId,
          onOpenZone: _openZoneWall,
          onOpenWallQuery: _openWallQuery,
          onOpenDetail: _openDetail,
          onOpenDetailCard: _openDetailCard,
          onOpenCollection: _openCollection,
          onPlayTarget: _openPlayer,
          onOpenSettings: _openSettings,
          onOpenUsers: _openUsers,
          onOpenDownloads: () => _selectNavId(PhoneNavIds.downloads),
          onTapUser: _openSettings,
          onZonesLoaded: _onZonesLoaded,
          onInitialContentReady: _markLaunchContentReady,
        ),
      _PhoneFavRoot() => _buildFavoritesWall(),
      _PhoneZoneHomeRoot(:final zoneId) => _buildZoneHome(zoneId),
      _PhoneZoneWallRoot(:final zoneId) => _buildZoneWall(zoneId),
      _PhoneDownloadsRoot() => PhoneDownloadsView(
          networkMonitor: _networkMonitor,
          forceOffline: _routeDownloadsOffline,
          onOpenSettings: () =>
              _openSettings(section: PhoneSettingsSection.downloads),
          onOpenBackgroundDownloadSettings: () => _openSettings(
            section: PhoneSettingsSection.downloads,
            focusTarget: PhoneSettingsFocusTarget.backgroundDownload,
          ),
          onPlayTarget: (t, {art}) =>
              _openPlayer(t, art: art, bypassWifiCheck: true),
          onGoLibrary: () {
            final first = _zones.firstOrNull;
            if (first != null) {
              _selectNavId(first.id);
            } else {
              _selectNavId(PhoneNavIds.home);
            }
          },
          onSelectTabId: _selectNavId,
          onNotice: (msg) => _showNotice(msg),
        ),
    };
  }

  Widget _buildFavoritesWall() {
    return PhoneWallView(
      services: widget.services,
      initialQuery: _defaultWallQuery(const WallScope.favorites()),
      title: '收藏',
      iconKey: 'heart',
      unit: '部',
      showBack: false,
      showTopBar: true,
      activeTabId: PhoneNavIds.home,
      canSwitchZone: false,
      onOpenDetail: _openDetail,
      onOpenDetailCard: _openDetailCard,
      onSelectTabId: _selectNavId,
      onModalSheetOpenChanged: _onWallSheetOpenChanged,
    );
  }

  Widget _buildZoneHome(String zoneId) {
    final zone = _findZone(zoneId);
    final effectiveId = zone?.id ?? zoneId;
    if (effectiveId.isEmpty) {
      return PhoneHomeView(
        services: widget.services,
        homeCache: _homeCache,
        onSelectTabId: _selectNavId,
        onOpenZone: _openZoneWall,
        onOpenWallQuery: _openWallQuery,
        onOpenDetail: _openDetail,
        onPlayTarget: _openPlayer,
        onOpenSettings: _openSettings,
        onZonesLoaded: _onZonesLoaded,
      );
    }
    return PhoneZoneView(
      services: widget.services,
      zoneId: effectiveId,
      initialScrollOffset: _routeScrollOffset,
      onOpenWallQuery: _openWallQuery,
      onOpenDetail: _openDetail,
      onOpenDetailCard: _openDetailCard,
      onOpenCollection: _openCollection,
      onPlayTarget: _openPlayer,
      onOpenSettings: _openSettings,
      onOpenUsers: _openUsers,
      onOpenDownloads: () => _selectNavId(PhoneNavIds.downloads),
    );
  }

  Widget _buildZoneWall(String zoneId) {
    final zone = _findZone(zoneId);
    if (zone == null) {
      return PhoneHomeView(
        services: widget.services,
        homeCache: _homeCache,
        onSelectTabId: _selectNavId,
        onOpenZone: _openZoneWall,
        onOpenWallQuery: _openWallQuery,
        onOpenDetail: _openDetail,
        onPlayTarget: _openPlayer,
        onOpenSettings: _openSettings,
        onZonesLoaded: _onZonesLoaded,
      );
    }
    final sort = _routeWallSort ?? WallSort.title;
    final initialQuery = (
      scope: WallScope.zone(zone.id),
      sort: sort,
      sortOrder: sort.defaultOrder,
      watched: _routeWallWatched ?? WatchFilter.all,
      genreId: null,
      years: _routeWallYears,
      technology: _routeWallTech,
    );
    return PhoneWallView(
      services: widget.services,
      initialQuery: initialQuery,
      title: zone.name,
      iconKey: zone.iconKey,
      unit: zone.unit,
      showBack: false,
      showTopBar: true,
      activeTabId: zone.id,
      canSwitchZone: false,
      initialSheet: _routeWallSheet,
      forceError: _routeWallError,
      onOpenDetail: zone.iconKey == 'nav_box' ? _openCollection : _openDetail,
      onOpenDetailCard: zone.iconKey == 'nav_box' ? null : _openDetailCard,
      onSelectTabId: _selectNavId,
      onModalSheetOpenChanged: _onWallSheetOpenChanged,
    );
  }

  void _onWallSheetOpenChanged(bool open) {
    if (mounted && _wallSheetOpen != open) {
      setState(() => _wallSheetOpen = open);
    }
  }

  Key _activeRouteKey() {
    if (widget.child != null) return const ValueKey('phone_custom_child');
    if (_stack.isNotEmpty) {
      final top = _stack.last;
      if (_needsNetwork(top) && _offline) {
        return ValueKey('phone_offline_stack_${_stack.length}');
      }
      final depth = _stack.length;
      return switch (top) {
        _PhoneWallRoute() => _wallRouteKey(top, depth),
        _PhoneDetailRoute(:final itemId) => ValueKey('route_detail_${itemId}_$depth'),
        _PhoneCollectionRoute(:final collectionId) =>
          ValueKey('route_collection_${collectionId}_$depth'),
        _PhonePersonRoute(:final personId) => ValueKey('route_person_${personId}_$depth'),
        _PhoneSearchRoute(:final initialQuery) =>
          ValueKey('route_search_${initialQuery ?? ''}_$depth'),
        _PhoneVocabRoute() => ValueKey('route_vocab_$depth'),
        _PhoneSettingsRoute(:final initialSection) =>
          ValueKey('route_settings_${initialSection?.name ?? 'root'}_$depth'),
        _PhoneMobileNetRoute() => ValueKey('route_mobile_net_$depth'),
        _PhoneStorageLimitRoute() => ValueKey('route_storage_limit_$depth'),
        _PhoneUsersRoute() => ValueKey('route_users_$depth'),
        _PhoneLoginRoute(:final initialStep, :final serverId) =>
          ValueKey('route_login_${initialStep.name}_${serverId ?? ''}_$depth'),
      };
    }
    if (_offline && _root is! _PhoneDownloadsRoot) {
      return ValueKey('route_offline_$_activeNavId');
    }
    return _rootRouteKey();
  }

  bool _activeRouteWaitsForReady() {
    if (widget.child != null || _offline) return false;
    if (_stack.isNotEmpty) {
      final top = _stack.last;
      return top is _PhoneDetailRoute || top is _PhoneWallRoute;
    }
    // A kept page is complete already; only a first visit waits for content.
    return (_root is _PhoneZoneWallRoot ||
            _root is _PhoneFavRoot ||
            _root is _PhoneZoneHomeRoot) &&
        !_keptRoots.containsKey(_rootRouteKey());
  }

  /// Pages that belong to a tab: the roots, and the offline notice that stands
  /// in for a pushed page.
  bool get _showsTabBar =>
      _stack.isEmpty || (_offline && _needsNetwork(_stack.last));

  @override
  Widget build(BuildContext context) {
    final downloads = _downloadsLogic;
    final nav = _navLogic;
    final listenables = <Listenable>[
      ?nav,
      ?downloads,
    ];

    return EvScaleScope(
      sizeClass: EvSizeClass.phone,
      child: EvThemeScope(
        themeMode: _routeThemeOverride,
        sizeClass: EvSizeClass.phone,
        preferences: _routeThemeOverride == null ? widget.services.preferences : null,
        child: PopScope(
          canPop: _stack.isEmpty && _root is _PhoneHomeRoot && !_drawerOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            // An open sheet belongs to the wall, which gets Back first there.
            if (_wallSheetOpen) {
              EvMenuChannel.instance.dispatchAction(EvMenuAction.back);
            } else {
              _handleBack();
            }
          },
          child: ListenableBuilder(
            listenable: Listenable.merge(listenables),
            builder: (context, _) {
              final dlProgress = _activeDownloadProgress();
              final chrome = PhoneShellChromeData(
                tabs: _buildNavTabs(),
                activeTabId: _activeNavId,
                tabBarMode: _routeTabModeOverride ?? _prefTabMode,
                downloadProgress: dlProgress,
                offlineDim: _offline,
                onSelectTabId: _selectNavId,
                topBar: _buildTopBarConfig(),
              );

              final activeRouteKey = _activeRouteKey();
              final waitForReady = _activeRouteWaitsForReady();
              final activeView = _framePage(chrome, _buildActiveView());
              final preservedLayers = _buildPreservedLayers(
                chrome,
                activeRouteKey,
                activeView,
              );
              final hostTabBar = widget.child == null;

            final transition = PhonePageTransition(
              key: const Key('ev_phone_page_transition'),
              routeKey: activeRouteKey,
              direction: _navDirection,
              waitForReady: waitForReady,
              // A tap on a tab must show its page soon, even if that means a
              // skeleton first.
              readyTimeout: Duration(milliseconds: _stack.isEmpty ? 120 : 300),
              preservedLayers: preservedLayers,
              child: activeView,
            );

            return KeyedSubtree(
              key: const Key('ev_phone_host'),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PhoneDrawerSwipeDetector(
                    enabled:
                        _stack.isEmpty &&
                        !_drawerOpen &&
                        !_wallSheetOpen &&
                        !_launchSplashVisible &&
                        _pendingWifiTarget == null,
                    onOpenDrawer: () {
                      if (mounted && !_drawerOpen) {
                        setState(() => _drawerOpen = true);
                      }
                    },
                    child: hostTabBar
                        ? PhoneTabBarCoverScope(
                            cover: _tabBarCover,
                            child: transition,
                          )
                        : transition,
                  ),
                  if (hostTabBar)
                    PhoneHostTabBar(
                      visible: _showsTabBar,
                      cover: _tabBarCover,
                      chrome: chrome,
                    ),
                  PhoneZoneDrawer(
                    open: _drawerOpen,
                    items: _buildDrawerItems(dlProgress),
                    activeId: _activeNavId,
                    onSelect: _selectNavId,
                    onDismiss: () => setState(() => _drawerOpen = false),
                  ),
                  PhoneBottomSheetHost(
                    onDismiss: _handleBack,
                    child: _pendingWifiTarget == null
                        ? null
                        : PhoneWifiAskSheetContent(
                            data: PhoneWifiAskSheetData(
                              playAnywayLabel: formatWifiOnlyPlayAnywayLabel(null),
                            ),
                            onPlayAnyway: () => unawaited(_confirmHostWifiPlayAnyway()),
                            onQueueDownload: () =>
                                unawaited(_confirmHostWifiQueueDownload()),
                            onCancel: _handleBack,
                          ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: _stack.isEmpty ? 104 : 28,
                    child: IgnorePointer(
                      ignoring: _hostNotice == null,
                      child: AnimatedSwitcher(
                        duration: PhoneMotion.resolve(context, EvDurations.fast),
                        switchInCurve: PhoneMotion.emphasizedCurve(context),
                        switchOutCurve: EvCurves.soft,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.25),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: _hostNotice == null
                            ? const SizedBox.shrink(key: ValueKey('no_notice'))
                            : Center(
                                key: ValueKey('notice_$_hostNotice'),
                                child: PhoneNoticePill(
                                  message: _hostNotice!,
                                  tone: _hostNoticeTone,
                                  icon: _hostNoticeIcon,
                                  actionLabel: _hostNoticeActionLabel,
                                  onAction: _hostNoticeAction,
                                ),
                              ),
                      ),
                    ),
                  ),
                  if (_launchSplashMounted)
                    PhoneLaunchSplashOverlay(
                      visible: _launchSplashVisible,
                      animateEntrance: _launchSplashAnimateEntrance,
                      onDismissed: () {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && _launchSplashMounted) {
                            setState(() => _launchSplashMounted = false);
                          }
                        });
                        WidgetsBinding.instance.ensureVisualUpdate();
                      },
                    ),
                ],
              ),
            );
          },
        ),
      ),
      ),
    );
  }
}
