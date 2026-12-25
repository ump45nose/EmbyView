import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/data/services/download_service.dart';
import 'package:moonfin/data/services/sync_service.dart';
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart'
    show LocalPreferences, SubtitleAutoMode, ThemeMode;
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/data/diagnostics_exporter.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_motion.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_subpages.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_view.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shared_test_helpers.dart';

class _FakeClient extends Fake implements MediaServerClient {
  @override
  String get baseUrl => 'http://192.0.2.1:8096';
  @override
  String? get userId => 'u1';
  @override
  String? get accessToken => 'tok';
}

class _FakeOfflineRepo extends Fake implements PhoneOfflineRepository {
  @override
  String get serverId => 'srv1';
}

class _FakeDownloadService extends Fake implements DownloadService {
  @override
  void removeListener(VoidCallback listener) {}
}

class _FakeTransferHook extends Fake implements PhoneTransferHook {
  @override
  Future<void> Function()? refreshNetworkPolicy;
}

class _FakeUserPrefs extends Fake implements UserPreferences {
  @override
  T get<T>(Preference<T> pref) {
    if (pref == UserPreferences.downloadStorageLimitMb) return (40 * 1024) as T;
    if (pref == UserPreferences.downloadRemoveWatchedAfterHours) return (-1) as T;
    if (pref == UserPreferences.downloadWifiOnly) return true as T;
    return pref.defaultValue;
  }

  @override
  void removeListener(VoidCallback listener) {}
}

class _FakeSyncService extends Fake implements SyncService {}

class _StubDiagnosticsExporter extends EvDiagnosticsExporter {
  const _StubDiagnosticsExporter();
  @override
  Future<int> estimateRecentLogsBytes({
    DateTime? now,
    Duration window = EvDiagnosticsExporter.defaultWindow,
    List<Directory>? logDirectories,
  }) async => 1024 * 1024;
}

class _SwitchableHomeFakeData extends FakeData implements ZoneCacheSource {
  _SwitchableHomeFakeData(this.cached, this.responses);
  final List<ZoneTile> cached;
  final List<Future<HomeData> Function()> responses;
  int homeCalls = 0;

  @override
  List<ZoneTile>? cachedZones() => cached;

  @override
  Future<HomeData> home({ShelfSort seriesSort = ShelfSort.added}) {
    final idx = homeCalls < responses.length ? homeCalls : responses.length - 1;
    homeCalls++;
    return responses[idx]();
  }
}

class _CachedZonesFakeData extends FakeData implements ZoneCacheSource {
  _CachedZonesFakeData(this.cached);
  final List<ZoneTile> cached;
  @override
  List<ZoneTile>? cachedZones() => cached;
}

class _OfflineNetworkMonitor implements PhoneNetworkMonitor {
  _OfflineNetworkMonitor(this._kind);
  PhoneNetworkKind _kind;
  final _ctrl = StreamController<PhoneNetworkKind>.broadcast();
  void emit(PhoneNetworkKind next) {
    _kind = next;
    _ctrl.add(next);
  }

  @override
  Future<PhoneNetworkKind> currentNetwork() async => _kind;
  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => _ctrl.stream;
  Future<void> close() => _ctrl.close();
}

HomeData _makeHomeData(String heroTitle, List<ZoneTile> zones) {
  final card = MediaCard(
    id: 'item_$heroTitle',
    title: heroTitle,
    kind: MediaKind.movie,
    year: 2026,
    overview: 'Overview for $heroTitle',
    rating: '8.1',
  );
  return HomeData(
    zones: zones,
    recommendations: [
      HomeRecommendation(
        card: card,
        reason: RecommendationReason.daily,
      ),
    ],
    recentMovies: HomeShelf(
      id: 'recent_movies',
      title: '最近电影',
      items: [card],
    ),
  );
}

Widget _wrapPhone(
  Widget child, {
  ThemeMode themeMode = ThemeMode.cinema,
  bool glassBlur = true,
  bool disableAnimations = false,
  Size size = const Size(390, 844),
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      disableAnimations: disableAnimations,
    ),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: EvScaleScope(
        sizeClass: EvSizeClass.phone,
        child: EvThemeScope(
          themeMode: themeMode,
          glassBlur: glassBlur,
          sizeClass: EvSizeClass.phone,
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('W4.3 #1 Settings controls motion & transitions', () {
    testWidgets(
      'PhoneSwitch stretches thumb on press (extending left when on) and scales to 0.94',
      (tester) async {
        var value = false;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => _wrapPhone(
              Center(
                child: PhoneSwitch(
                  value: value,
                  onChanged: (v) => setState(() => value = v),
                ),
              ),
            ),
          ),
        );

        // Idle off state: scale 1.0, thumb width 26, left 3.
        final scaleFinder = find.byKey(const Key('ev_phone_switch_scale'));
        final posFinder = find.byKey(const Key('ev_phone_switch_thumb_pos'));
        final thumbFinder = find.byKey(const Key('ev_phone_switch_thumb'));

        expect(tester.widget<AnimatedScale>(scaleFinder).scale, 1.0);
        expect(tester.widget<AnimatedPositioned>(posFinder).left, 3.0);
        expect(
          tester.widget<AnimatedContainer>(thumbFinder).constraints?.maxWidth ??
              tester.getSize(thumbFinder).width,
          closeTo(PhoneSwitch.thumbSize, 0.5),
        );

        // Press and hold while OFF: scale 0.94, thumb stretches to 32.2, left stays 3.
        final gestureOff = await tester.startGesture(
          tester.getCenter(find.byType(PhoneSwitch)),
        );
        await tester.pump();
        expect(
          tester.widget<AnimatedScale>(scaleFinder).scale,
          PhoneSwitch.pressedScale,
        );
        expect(tester.widget<AnimatedPositioned>(posFinder).left, 3.0);
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.getSize(thumbFinder).width,
          closeTo(PhoneSwitch.stretchedThumbWidth, 0.5),
        );

        // Release toggles ON.
        await gestureOff.up();
        await tester.pumpAndSettle();
        expect(value, isTrue);
        expect(tester.widget<AnimatedPositioned>(posFinder).left, 23.0);

        // Press and hold while ON: thumb stretches leftward (left = 52 - 3 - 32.2 = 16.8).
        final gestureOn = await tester.startGesture(
          tester.getCenter(find.byType(PhoneSwitch)),
        );
        await tester.pump();
        expect(
          tester.widget<AnimatedScale>(scaleFinder).scale,
          PhoneSwitch.pressedScale,
        );
        expect(
          tester.widget<AnimatedPositioned>(posFinder).left,
          closeTo(16.8, 0.05),
        );
        await gestureOn.cancel();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'PhoneSwitch uses theme active colors, dims disabled to 0.4, and animates with glassBlur off',
      (tester) async {
        // Paper theme active color #B5532F with glassBlur disabled.
        await tester.pumpWidget(
          _wrapPhone(
            Center(child: PhoneSwitch(value: true, onChanged: (_) {})),
            themeMode: ThemeMode.paper,
            glassBlur: false,
          ),
        );
        final trackPaper = tester.widget<AnimatedContainer>(
          find.byKey(const Key('ev_phone_switch_track')),
        );
        final paperDeco = trackPaper.decoration! as BoxDecoration;
        expect(paperDeco.color, const Color(0xFFB5532F));
        expect(trackPaper.duration, PhoneSwitch.bgDuration);

        // Cinema theme active color #34C759.
        await tester.pumpWidget(
          _wrapPhone(
            Center(child: PhoneSwitch(value: true, onChanged: (_) {})),
            themeMode: ThemeMode.cinema,
            glassBlur: false,
          ),
        );
        final trackCinema = tester.widget<AnimatedContainer>(
          find.byKey(const Key('ev_phone_switch_track')),
        );
        expect(
          (trackCinema.decoration! as BoxDecoration).color,
          const Color(0xFF34C759),
        );

        // Disabled switch wraps Opacity(0.4).
        await tester.pumpWidget(
          _wrapPhone(
            const Center(child: PhoneSwitch(value: false, onChanged: null)),
          ),
        );
        final opacity = tester.widget<Opacity>(
          find.ancestor(
            of: find.byKey(const Key('ev_phone_switch_track')),
            matching: find.byType(Opacity),
          ),
        );
        expect(opacity.opacity, 0.4);
      },
    );

    testWidgets(
      'PhoneSegmented slides indicator with 280ms EvCurves.out, scales pressed item 0.96, dims disabled 0.4',
      (tester) async {
        var selected = 'a';
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => _wrapPhone(
              Center(
                child: SizedBox(
                  width: 300,
                  child: PhoneSegmented<String>(
                    items: const [('a', '影院'), ('b', '纸面'), ('c', '自动')],
                    selected: selected,
                    onChanged: (v) => setState(() => selected = v),
                  ),
                ),
              ),
              themeMode: ThemeMode.paper,
              glassBlur: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final indicatorFinder = find.byKey(const Key('ev_phone_seg_indicator'));
        final before = tester.widget<AnimatedPositioned>(indicatorFinder);
        expect(before.duration, PhoneSegmented.indicatorDuration);
        expect(before.curve, EvCurves.out);
        final leftBefore = before.left!;

        await tester.tap(find.text('自动'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final after = tester.widget<AnimatedPositioned>(indicatorFinder);
        expect(after.left!, greaterThan(leftBefore));

        // Disabled segmented dims to 0.4.
        await tester.pumpWidget(
          _wrapPhone(
            const Center(
              child: SizedBox(
                width: 300,
                child: PhoneSegmented<String>(
                  items: [('a', '影院'), ('b', '纸面')],
                  selected: 'a',
                  onChanged: null,
                ),
              ),
            ),
          ),
        );
        final opacity = tester.widget<Opacity>(
          find.descendant(
            of: find.byType(PhoneSegmented<String>),
            matching: find.byType(Opacity),
          ),
        );
        expect(opacity.opacity, 0.4);
      },
    );

    testWidgets(
      'PhoneSettingsPaneTransition animates enter (200ms out) and leave (140ms soft) even with glassBlur off',
      (tester) async {
        var page = 'list';
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => _wrapPhone(
              Column(
                children: [
                  Expanded(
                    child: PhoneSettingsPaneTransition(
                      paneKey: ValueKey(page),
                      child: Center(child: Text('Pane:$page')),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('go_sub'),
                    onTap: () => setState(() => page = 'look'),
                    child: const Text('Go'),
                  ),
                ],
              ),
              glassBlur: false,
            ),
          ),
        );

        expect(find.text('Pane:list'), findsOneWidget);
        await tester.tap(find.byKey(const Key('go_sub')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        // Mid-transition both leaving and entering panes are mounted.
        expect(find.text('Pane:list'), findsOneWidget);
        expect(find.text('Pane:look'), findsOneWidget);
        expect(
          find.byKey(const Key('ev_phone_settings_pane_enter')),
          findsOneWidget,
        );

        await tester.pumpAndSettle();
        expect(find.text('Pane:list'), findsNothing);
        expect(find.text('Pane:look'), findsOneWidget);
      },
    );

    testWidgets(
      'PhoneButton and PhoneSettingsRow scale 0.97 and dim disabled to 0.4; PhoneSettingsToast matches themes',
      (tester) async {
        await tester.pumpWidget(
          _wrapPhone(
            Column(
              children: [
                PhoneButton(label: '保存', onTap: () {}),
                const PhoneButton(label: '不可点', onTap: null),
                PhoneSettingsRow(
                  icon: EvIcons.info,
                  label: '可点行',
                  onTap: () {},
                ),
                const PhoneSettingsRow(
                  icon: EvIcons.info,
                  label: '禁用行',
                  enabled: false,
                ),
                const PhoneSettingsToast(text: '已保存'),
              ],
            ),
            themeMode: ThemeMode.paper,
          ),
        );
        await tester.pumpAndSettle();

        final pressScales = tester
            .widgetList<PhonePressScale>(find.byType(PhonePressScale))
            .toList();
        expect(pressScales.any((p) => p.pressedScale == 0.97), isTrue);
        expect(find.text('已保存'), findsOneWidget);

        final disabledBtnOpacity = tester.widget<Opacity>(
          find.descendant(
            of: find.widgetWithText(PhoneButton, '不可点'),
            matching: find.byType(Opacity),
          ),
        );
        expect(disabledBtnOpacity.opacity, 0.4);
      },
    );
  });

  group('W4.3 #2 Background download battery optimization guidance', () {
    testWidgets(
      'PhoneDownloadsSettingsPage hides row on non-Android and shows status/hint/tap on Android',
      (tester) async {
        // Non-Android: showBackgroundDownload == false -> row hidden.
        await tester.pumpWidget(
          _wrapPhone(
            const PhoneDownloadsSettingsPage(
              autoDeleteWatched: false,
              storageLimit: '40 GB',
              wifiOnlyDownload: true,
              showBackgroundDownload: false,
            ),
          ),
        );
        expect(
          find.byKey(const Key('ev_phone_settings_background_download')),
          findsNothing,
        );

        // Android, not exempt: shows status, Xiaomi hint, and opens battery settings on tap.
        var openedBattery = 0;
        await tester.pumpWidget(
          _wrapPhone(
            PhoneDownloadsSettingsPage(
              autoDeleteWatched: false,
              storageLimit: '40 GB',
              wifiOnlyDownload: true,
              showBackgroundDownload: true,
              batteryOptimizationExempt: false,
              notificationsEnabled: false,
              onOpenBatterySettings: () => openedBattery++,
            ),
          ),
        );
        expect(
          find.byKey(const Key('ev_phone_settings_background_download')),
          findsOneWidget,
        );
        expect(find.text('电池优化未放行 · 通知未开'), findsOneWidget);
        expect(find.textContaining('小米手机请在省电策略里选「无限制」'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('ev_phone_settings_background_download')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('ev_phone_settings_background_download')),
        );
        await tester.pump();
        expect(openedBattery, 1);

        // After exempting battery & enabling notifications, hint disappears.
        await tester.pumpWidget(
          _wrapPhone(
            const PhoneDownloadsSettingsPage(
              autoDeleteWatched: false,
              storageLimit: '40 GB',
              wifiOnlyDownload: true,
              showBackgroundDownload: true,
              batteryOptimizationExempt: true,
              notificationsEnabled: true,
            ),
          ),
        );
        expect(find.text('电池优化已放行 · 通知已开'), findsOneWidget);
        expect(find.byKey(const Key('ev_phone_settings_bg_dl_hint')), findsNothing);
      },
    );

    testWidgets(
      'PhoneDownloadsPage shows dismissible top battery guide banner that jumps to settings or dismisses',
      (tester) async {
        var tapped = 0;
        var dismissed = 0;
        await tester.pumpWidget(
          _wrapPhone(
            PhoneDownloadsPage(
              state: const PhoneDownloadsState(
                usedGb: 1.2,
                limitGb: 40,
                showBackgroundDownloadBanner: true,
                activeTasks: [
                  PhoneDownloadTask(
                    id: 'item-1',
                    title: '测试影片',
                    status: PhoneDownloadTaskStatus.active,
                    subtitle: '下载中 40%',
                    progress: 0.4,
                  ),
                ],
              ),
              onTapBackgroundDownloadBanner: () => tapped++,
              onDismissBackgroundDownloadBanner: () => dismissed++,
            ),
          ),
        );

        expect(
          find.byKey(const Key('ev_phone_downloads_bg_guide_banner')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('ev_phone_downloads_bg_guide_banner')),
        );
        await tester.pump();
        expect(tapped, 1);

        await tester.tap(
          find.byKey(const Key('ev_phone_downloads_bg_guide_dismiss')),
        );
        await tester.pump();
        expect(dismissed, 1);
      },
    );
  });

  group('W4.3 #3 Cold-start splash alignment & API 33+ themed splash', () {
    tearDown(() {
      PhoneLaunchSplashOverlay.debugOverrideIsAndroid = null;
      PhoneLaunchSplashOverlay.debugOverrideSupportsThemedSplash = null;
      PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
    });

    testWidgets(
      'First frame uses 288dp icon canvas inside 192dp circle and light bg on API 33+ paper theme',
      (tester) async {
        PhoneLaunchSplashOverlay.debugOverrideIsAndroid = false;
        PhoneLaunchSplashOverlay.debugOverrideSupportsThemedSplash = true;
        PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);

        await tester.pumpWidget(
          _wrapPhone(
            const Stack(
              children: [
                PhoneLaunchSplashOverlay(visible: true, animateEntrance: true),
              ],
            ),
            themeMode: ThemeMode.paper,
          ),
        );

        final icon = tester.widget<EvAppIcon>(
          find.byKey(const Key('ev_phone_splash_icon')),
        );
        expect(icon.size, PhoneLaunchSplashOverlay.systemSplashCanvasDp);
        expect(icon.size, 288.0);

        final colored = tester.widget<ColoredBox>(
          find
              .descendant(
                of: find.byKey(const Key('ev_phone_launch_splash')),
                matching: find.byType(ColoredBox),
              )
              .first,
        );
        expect(colored.color, EvTheme.paper.bg);
      },
    );

    testWidgets(
      'syncSystemSplashTheme sends setSplashTheme over embyview/phone_splash on Android',
      (tester) async {
        PhoneLaunchSplashOverlay.debugOverrideIsAndroid = true;
        PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);

        final calls = <MethodCall>[];
        const channel = MethodChannel('embyview/phone_splash');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              return true;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        await PhoneLaunchSplashOverlay.syncSystemSplashTheme(ThemeMode.paper);
        expect(calls, hasLength(1));
        expect(calls.first.method, 'setSplashTheme');
        expect(calls.first.arguments, 'paper');
      },
    );
  });

  group('W4.3 #4 Offline cached home below existing offline notice', () {
    testWidgets(
      'EvPhoneHost keeps offline notice and shows cached zones below when cold-starting offline',
      (tester) async {
        final prefs = FakePreferences();
        final accounts = FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        final fakeData = _CachedZonesFakeData(const [
          ZoneTile(
            id: 'z-movies',
            name: '电影',
            iconKey: 'nav_movie',
            colorSlot: 0,
            total: 42,
            unit: '部',
            kind: ZoneKind.movies,
          ),
          ZoneTile(
            id: 'z-series',
            name: '剧集',
            iconKey: 'nav_tv',
            colorSlot: 1,
            total: 18,
            unit: '部',
            kind: ZoneKind.series,
          ),
        ]);
        final services = EmbyViewServices(
          sessionId: 'sess_offline_1',
          preferences: prefs,
          accounts: accounts,
          data: fakeData,
        );
        final net = _OfflineNetworkMonitor(PhoneNetworkKind.offline);
        addTearDown(net.close);

        await tester.pumpWidget(
          _wrapPhone(
            EvPhoneHost(
              services: services,
              networkMonitor: net,
              initialRoute: '/embyview/home',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_phone_offline_notice')), findsOneWidget);
        expect(
          find.byKey(const Key('ev_phone_offline_cached_home')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('ev_phone_offline_cached_zone_z-movies')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('ev_phone_offline_cached_zone_z-series')),
          findsOneWidget,
        );
      },
    );
  });

  group('W4.3 R1 regressions (Items 1-5)', () {
    test(
      'R1-1: download and enqueueWhenWifi do not mark download started when permission denied',
      () async {
        SharedPreferences.setMockInitialValues({});
        final net = _OfflineNetworkMonitor(PhoneNetworkKind.wifi);
        addTearDown(net.close);
        final logic = DownloadsLogic(
          client: _FakeClient(),
          repository: _FakeOfflineRepo(),
          service: _FakeDownloadService(),
          transfer: _FakeTransferHook(),
          prefs: _FakeUserPrefs(),
          sync: _FakeSyncService(),
          isAnime: (_) => false,
          canDownload: () => false,
          network: net,
          backgroundDownloadAdapter: PhoneBackgroundDownloadAdapter(
            isSupported: () => true,
            isIgnoringBatteryOptimizations: () async => false,
            notificationsEnabled: () async => true,
          ),
        );
        await logic.refreshBackgroundDownloadStatus();
        expect(logic.batteryOptimizationExempt, isFalse);
        expect(logic.hasStartedDownload, isFalse);
        expect(logic.showBackgroundDownloadBanner, isFalse);

        const target = PlayTarget(itemId: 'movie-1');
        final r1 = await logic.download(target);
        final r2 = await logic.enqueueWhenWifi(target);
        for (final result in [r1, r2]) {
          expect(result.status, DownloadResultStatus.failed);
          expect(result.message, '当前用户没有下载权限');
          expect(result.isAdded, isFalse);
        }
        expect(logic.hasStartedDownload, isFalse);
        expect(logic.showBackgroundDownloadBanner, isFalse);
        final sp = await SharedPreferences.getInstance();
        expect(sp.getBool('embyview_phone_has_started_download'), isNull);
      },
    );

    testWidgets(
      'R1-2: on 360x640 tapping downloads banner scrolls background download row into view while gear opens at top',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.binding.setSurfaceSize(const Size(360, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final prefs = FakePreferences();
        final accounts = FakeAccounts();
        final net = _OfflineNetworkMonitor(PhoneNetworkKind.wifi);
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
          await net.close();
        });

        var openedBattery = 0;
        final downloads = DownloadsLogic(
          client: _FakeClient(),
          repository: _FakeOfflineRepo(),
          service: _FakeDownloadService(),
          transfer: _FakeTransferHook(),
          prefs: _FakeUserPrefs(),
          sync: _FakeSyncService(),
          isAnime: (_) => false,
          network: net,
          backgroundDownloadAdapter: PhoneBackgroundDownloadAdapter(
            isSupported: () => true,
            isIgnoringBatteryOptimizations: () async => false,
            notificationsEnabled: () async => true,
            openBatterySettings: () async {
              openedBattery++;
              return true;
            },
          ),
        );
        downloads.active = const [
          PhoneDownloadedEntry(
            itemId: 'ep-1',
            title: '测试影片',
            category: DownloadCategory.movie,
            status: PhoneDownloadStatus.downloading,
            bytes: 1024 * 1024 * 200,
            totalBytes: 1024 * 1024 * 500,
            progress: 0.4,
          ),
        ];
        await downloads.refreshBackgroundDownloadStatus();
        DownloadsLogic.current = downloads;
        addTearDown(() {
          if (identical(DownloadsLogic.current, downloads)) {
            DownloadsLogic.current = null;
          }
          downloads.dispose();
        });

        final services = EmbyViewServices(
          sessionId: 'sess_dl_banner_360',
          preferences: prefs,
          accounts: accounts,
          data: FakeData(),
        );

        await tester.pumpWidget(
          _wrapPhone(
            EvPhoneHost(
              services: services,
              downloadsLogic: downloads,
              networkMonitor: net,
              initialRoute: '/embyview/downloads',
            ),
            size: const Size(360, 640),
          ),
        );
        await tester.pumpAndSettle();

        // 1) Tap the top battery-optimization guide banner on Downloads page.
        expect(
          find.byKey(const Key('ev_phone_downloads_bg_guide_banner')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('ev_phone_downloads_bg_guide_banner')),
        );
        await tester.pumpAndSettle();

        final rowFinder = find.byKey(
          const Key('ev_phone_settings_background_download'),
        );
        final bannerRect = tester.getRect(rowFinder);
        expect(bannerRect.top, greaterThanOrEqualTo(0.0));
        expect(bannerRect.bottom, lessThanOrEqualTo(640.0));

        // Directly tappable without tester.ensureVisible.
        await tester.tap(rowFinder);
        await tester.pump();
        expect(openedBattery, 1);

        // 2) Go back to Downloads page and tap the normal gear icon.
        await tester.tap(
          find.byKey(const Key('ev_phone_settings_section_back')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_phone_downloads_settings')));
        await tester.pumpAndSettle();

        final scrollable = tester.state<ScrollableState>(
          find.descendant(
            of: find.byKey(const Key('ev_phone_settings_page_downloads')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(scrollable.position.pixels, 0.0);
        final gearRect = tester.getRect(rowFinder);
        expect(gearRect.bottom, greaterThan(640.0));
      },
    );

    testWidgets(
      'R1-3: subtitle language controls physically scale to 0.97 on hold and real log export dims row & blocks repeat taps',
      (tester) async {
        // Part A: hold each subtitle language control and measure actual rendered scale.
        await tester.pumpWidget(
          _wrapPhone(
            PhoneSubtitleLangSettingsPage(
              autoMode: SubtitleAutoMode.always,
              languages: const ['zh', 'en'],
              onLanguagesChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final key in [
          const Key('ev_phone_sub_lang_down_zh'),
          const Key('ev_phone_sub_lang_up_en'),
          const Key('ev_phone_sub_lang_remove_zh'),
          const Key('ev_phone_sub_lang_add_ja'),
        ]) {
          final finder = find.byKey(key);
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          final beforeWidth = tester.getRect(finder).width;
          final gesture = await tester.startGesture(tester.getCenter(finder));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          final pressedWidth = tester.getRect(finder).width;
          expect(
            pressedWidth / beforeWidth,
            closeTo(0.97, 0.01),
            reason: 'Control $key should physically scale to 0.97 while held',
          );
          await gesture.cancel();
          await tester.pumpAndSettle();
          expect(tester.getRect(finder).width, closeTo(beforeWidth, 0.5));
        }

        // Part B: tap real "导出诊断日志" in PhoneSettingsView while simulated save dialog is pending.
        FilePickerMacOS.registerWith();
        final saveCompleter = Completer<String?>();
        var saveCalls = 0;
        const pickerChannel = MethodChannel(
          'miguelruivo.flutter.plugins.filepicker',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, (call) async {
              if (call.method == 'saveFile' || call.method == 'save') {
                saveCalls++;
                if (saveCompleter.isCompleted) {
                  throw PlatformException(code: 'save_failed');
                }
                return saveCompleter.future;
              }
              return null;
            });
        addTearDown(() {
          if (!saveCompleter.isCompleted) saveCompleter.complete(null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(pickerChannel, null);
        });

        final prefs = FakePreferences();
        final accounts = FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        final services = EmbyViewServices(
          sessionId: 'sess_about_export',
          preferences: prefs,
          accounts: accounts,
          data: FakeData(),
        );
        final settingsLogic = SettingsLogic(
          services: services,
          diagnosticsExporter: const _StubDiagnosticsExporter(),
        );
        await settingsLogic.load();
        addTearDown(settingsLogic.dispose);

        await tester.pumpWidget(
          _wrapPhone(
            PhoneSettingsView(
              services: services,
              settingsLogic: settingsLogic,
              initialSection: PhoneSettingsSection.about,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final exportRow = find.byKey(const Key('ev_phone_settings_export_logs'));
        expect(exportRow, findsOneWidget);

        // Tap once -> export enters pending state while saveFile dialog awaits.
        await tester.tap(exportRow);
        await tester.pump();
        expect(saveCalls, 1);
        expect(find.text('导出中…'), findsOneWidget);

        // Export row dimmed to 0.4, version row stays full brightness.
        final exportOpacity = tester.widget<Opacity>(
          find.descendant(of: exportRow, matching: find.byType(Opacity)),
        );
        expect(exportOpacity.opacity, 0.4);
        final versionRow = find.byKey(const Key('ev_phone_settings_version'));
        expect(versionRow, findsOneWidget);
        expect(
          find.descendant(of: versionRow, matching: find.byType(Opacity)),
          findsNothing,
        );

        // Tapping again while exporting does not start a duplicate export.
        await tester.tap(exportRow);
        await tester.pump();
        expect(saveCalls, 1);

        // Dismiss save dialog -> exits exporting state cleanly.
        saveCompleter.complete(null);
        await tester.pumpAndSettle();
        expect(find.text('导出中…'), findsNothing);
        expect(
          find.descendant(of: exportRow, matching: find.byType(Opacity)),
          findsNothing,
        );
        expect(settingsLogic.state.error, isNull);
        expect(settingsLogic.state.notice, isNull);

        await tester.tap(exportRow);
        await tester.pumpAndSettle();
        expect(saveCalls, 2);
        expect(find.text('导出诊断日志失败，请重试。'), findsOneWidget);
        expect(find.text('导出中…'), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets(
      'R1-4: switching sessions on same EvPhoneHost keeps syncing setSplashTheme on theme changes',
      (tester) async {
        PhoneLaunchSplashOverlay.debugOverrideIsAndroid = true;
        PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
        addTearDown(() {
          PhoneLaunchSplashOverlay.debugOverrideIsAndroid = null;
          PhoneLaunchSplashOverlay.clearStartupTimeline(resetSystemSplash: true);
        });

        final syncedThemes = <String>[];
        const channel = MethodChannel('embyview/phone_splash');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'setSplashTheme') {
                syncedThemes.add(call.arguments as String);
                return true;
              }
              if (call.method == 'isSystemSplashExited') return true;
              if (call.method == 'supportsThemedSplash') return true;
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final prefsA = FakePreferences(
          const LocalPreferences(theme: ThemeMode.cinema),
        );
        final accountsA = FakeAccounts();
        final prefsB = FakePreferences(
          const LocalPreferences(theme: ThemeMode.paper),
        );
        final accountsB = FakeAccounts();
        addTearDown(() async {
          await prefsA.close();
          await accountsA.close();
          await prefsB.close();
          await accountsB.close();
        });

        final servicesA = EmbyViewServices(
          sessionId: 'sess_A',
          preferences: prefsA,
          accounts: accountsA,
          data: FakeData(),
        );
        final servicesB = EmbyViewServices(
          sessionId: 'sess_B',
          preferences: prefsB,
          accounts: accountsB,
          data: FakeData(),
        );

        var activeServices = servicesA;
        late StateSetter hostSetState;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              hostSetState = setState;
              return _wrapPhone(
                EvPhoneHost(
                  services: activeServices,
                  child: const SizedBox.shrink(),
                ),
              );
            },
          ),
        );
        await tester.pump();
        expect(syncedThemes, ['cinema']);

        // Session A switches cinema -> paper.
        await prefsA.update(const LocalPreferences(theme: ThemeMode.paper));
        await tester.pump();
        expect(syncedThemes, ['cinema', 'paper']);

        // Switch to Session B on the same EvPhoneHost, then switch back to cinema.
        hostSetState(() => activeServices = servicesB);
        await tester.pump();
        await prefsB.update(const LocalPreferences(theme: ThemeMode.cinema));
        await tester.pump();
        expect(syncedThemes.last, 'cinema');
      },
    );

    testWidgets(
      'R1-5a: going offline mid-session then reconnecting refreshes cached home (and keeps cache on failure)',
      (tester) async {
        final prefs = FakePreferences();
        final accounts = FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        const zones = [
          ZoneTile(
            id: 'z-movies',
            name: '电影',
            iconKey: 'nav_movie',
            colorSlot: 0,
            total: 10,
            unit: '部',
            kind: ZoneKind.movies,
          ),
        ];
        final data = _SwitchableHomeFakeData(zones, [
          () async => _makeHomeData('HomeA', zones),
          () async => throw Exception('temporary network error'),
          () async => _makeHomeData('HomeB', zones),
        ]);
        final services = EmbyViewServices(
          sessionId: 'sess_reconnect_mid',
          preferences: prefs,
          accounts: accounts,
          data: data,
        );
        final net = _OfflineNetworkMonitor(PhoneNetworkKind.wifi);
        addTearDown(net.close);

        await tester.pumpWidget(
          _wrapPhone(
            EvPhoneHost(
              services: services,
              networkMonitor: net,
              initialRoute: '/embyview/home',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(data.homeCalls, 1);
        expect(find.text('HomeA'), findsWidgets);

        // Drop network -> offline notice + cached home shown.
        net.emit(PhoneNetworkKind.offline);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_offline_notice')), findsOneWidget);

        // Reconnect #1: refresh fails -> cached HomeA is preserved.
        net.emit(PhoneNetworkKind.wifi);
        await tester.pumpAndSettle();
        expect(data.homeCalls, 2);
        expect(find.text('HomeA'), findsWidgets);

        // Drop and reconnect #2: refresh succeeds -> HomeB replaces HomeA.
        net.emit(PhoneNetworkKind.offline);
        await tester.pumpAndSettle();
        net.emit(PhoneNetworkKind.wifi);
        await tester.pumpAndSettle();
        expect(data.homeCalls, 3);
        expect(find.text('HomeB'), findsWidgets);
        expect(find.text('HomeA'), findsNothing);
      },
    );

    testWidgets(
      'R1-5b: cold-starting offline then connecting fetches fresh home instead of stale cache',
      (tester) async {
        final prefs = FakePreferences();
        final accounts = FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        const zones = [
          ZoneTile(
            id: 'z-movies',
            name: '电影',
            iconKey: 'nav_movie',
            colorSlot: 0,
            total: 10,
            unit: '部',
            kind: ZoneKind.movies,
          ),
        ];
        final data = _SwitchableHomeFakeData(zones, [
          () async => _makeHomeData('ColdHomeA', zones),
          () async => _makeHomeData('FreshHomeB', zones),
        ]);
        final services = EmbyViewServices(
          sessionId: 'sess_reconnect_cold',
          preferences: prefs,
          accounts: accounts,
          data: data,
        );
        final net = _OfflineNetworkMonitor(PhoneNetworkKind.offline);
        addTearDown(net.close);

        await tester.pumpWidget(
          _wrapPhone(
            EvPhoneHost(
              services: services,
              networkMonitor: net,
              initialRoute: '/embyview/home',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_offline_notice')), findsOneWidget);
        expect(
          find.byKey(const Key('ev_phone_offline_cached_home')),
          findsOneWidget,
        );

        // Connect to Wi-Fi -> requests fresh home and renders FreshHomeB.
        net.emit(PhoneNetworkKind.wifi);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_offline_notice')), findsNothing);
        expect(data.homeCalls, greaterThanOrEqualTo(2));
        expect(find.text('FreshHomeB'), findsWidgets);
      },
    );

    testWidgets('W5.1 离线冷启动只有分区缓存，恢复联网请求失败后可重试', (tester) async {
      final prefs = FakePreferences();
      final accounts = FakeAccounts();
      final net = _OfflineNetworkMonitor(PhoneNetworkKind.offline);
      addTearDown(prefs.close);
      addTearDown(accounts.close);
      addTearDown(net.close);

      const cached = ZoneTile(
        id: 'cached',
        name: '旧分区',
        iconKey: 'nav_movie',
        colorSlot: 0,
        total: 10,
        unit: '部',
        kind: ZoneKind.movies,
      );
      const fresh = ZoneTile(
        id: 'fresh',
        name: '新分区',
        iconKey: 'nav_tv',
        colorSlot: 1,
        total: 8,
        unit: '部',
        kind: ZoneKind.series,
      );
      var recovered = false;
      final data = _SwitchableHomeFakeData(const [cached], [
        () async {
          if (!recovered) throw TimeoutException('加载超时');
          return _makeHomeData('新推荐', const [fresh]);
        },
      ]);
      await tester.pumpWidget(
        _wrapPhone(
          EvPhoneHost(
            services: EmbyViewServices(
              sessionId: 'cold_cached_zones',
              preferences: prefs,
              accounts: accounts,
              data: data,
            ),
            networkMonitor: net,
            initialRoute: '/embyview/home',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cachedZone = find.byKey(
        const Key('ev_phone_offline_cached_zone_cached'),
      );
      expect(cachedZone, findsOneWidget);
      final offlineCalls = data.homeCalls;

      net.emit(PhoneNetworkKind.wifi);
      await tester.pumpAndSettle();
      expect(data.homeCalls, offlineCalls + 1);
      expect(find.byKey(const Key('ev_phone_offline_notice')), findsNothing);
      expect(find.text('重试'), findsOneWidget);
      // 恢复联网后正文显示重试，底栏分区继续使用离线缓存。
      final cachedTab = find.byKey(const Key('ev_phone_tab_cached'));
      expect(cachedTab.hitTestable(), findsOneWidget);
      expect(
        find.descendant(of: cachedTab, matching: find.text('旧分区')),
        findsOneWidget,
      );

      recovered = true;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(data.homeCalls, offlineCalls + 2);
      expect(find.text('重试'), findsNothing);
      expect(find.text('旧分区'), findsNothing);
      expect(cachedTab, findsNothing);
      expect(find.byKey(const Key('ev_phone_tab_fresh')), findsOneWidget);
      expect(find.text('新分区'), findsWidgets);
      expect(find.text('新推荐'), findsWidgets);
    });

    testWidgets(
      'R1-5c: switching to Downloads while reconnect refresh is in-flight still shows fresh HomeB upon returning (mid-session offline)',
      (tester) async {
        final prefs = FakePreferences();
        final accounts = FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        const zones = [
          ZoneTile(
            id: 'z-movies',
            name: '电影',
            iconKey: 'nav_movie',
            colorSlot: 0,
            total: 10,
            unit: '部',
            kind: ZoneKind.movies,
          ),
        ];
        final secondReq = Completer<HomeData>();
        final data = _SwitchableHomeFakeData(zones, [
          () async => _makeHomeData('HomeA', zones),
          () => secondReq.future,
          () async => _makeHomeData('HomeB', zones),
        ]);
        final services = EmbyViewServices(
          sessionId: 'sess_reconnect_switch_mid',
          preferences: prefs,
          accounts: accounts,
          data: data,
        );
        final net = _OfflineNetworkMonitor(PhoneNetworkKind.wifi);
        addTearDown(net.close);

        await tester.pumpWidget(
          _wrapPhone(
            EvPhoneHost(
              services: services,
              networkMonitor: net,
              initialRoute: '/embyview/home',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('HomeA'), findsWidgets);

        // Drop network, then reconnect while 2nd home request stays pending.
        net.emit(PhoneNetworkKind.offline);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_offline_notice')), findsOneWidget);

        net.emit(PhoneNetworkKind.wifi);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_offline_notice')), findsNothing);
        expect(data.homeCalls, 2);

        // Switch away to Downloads while request is still in-flight.
        await tester.tap(find.byKey(const Key('ev_phone_tab_downloads')));
        await tester.pumpAndSettle();

        // In-flight request completes with HomeB while user is on Downloads.
        secondReq.complete(_makeHomeData('HomeB', zones));
        await tester.pumpAndSettle();

        // Return to Home -> must display HomeB, not stale HomeA.
        await tester.tap(find.byKey(const Key('ev_phone_tab_home')));
        await tester.pumpAndSettle();
        expect(find.text('HomeB'), findsWidgets);
        expect(find.text('HomeA'), findsNothing);
      },
    );

    testWidgets(
      'R1-5d: switching to Downloads while reconnect refresh is in-flight still shows fresh HomeB upon returning (cold-start offline)',
      (tester) async {
        final prefs = FakePreferences();
        final accounts = FakeAccounts();
        addTearDown(() async {
          await prefs.close();
          await accounts.close();
        });
        const zones = [
          ZoneTile(
            id: 'z-movies',
            name: '电影',
            iconKey: 'nav_movie',
            colorSlot: 0,
            total: 10,
            unit: '部',
            kind: ZoneKind.movies,
          ),
        ];
        final secondReq = Completer<HomeData>();
        final data = _SwitchableHomeFakeData(zones, [
          () async => _makeHomeData('ColdHomeA', zones),
          () => secondReq.future,
          () async => _makeHomeData('FreshHomeB', zones),
        ]);
        final services = EmbyViewServices(
          sessionId: 'sess_reconnect_switch_cold',
          preferences: prefs,
          accounts: accounts,
          data: data,
        );
        final net = _OfflineNetworkMonitor(PhoneNetworkKind.offline);
        addTearDown(net.close);

        await tester.pumpWidget(
          _wrapPhone(
            EvPhoneHost(
              services: services,
              networkMonitor: net,
              initialRoute: '/embyview/home',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_offline_notice')), findsOneWidget);

        // Reconnect while 2nd home request stays pending.
        net.emit(PhoneNetworkKind.wifi);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_phone_offline_notice')), findsNothing);
        expect(data.homeCalls, 2);

        // Switch away to Downloads while request is in-flight.
        await tester.tap(find.byKey(const Key('ev_phone_tab_downloads')));
        await tester.pumpAndSettle();

        // In-flight request completes with FreshHomeB.
        secondReq.complete(_makeHomeData('FreshHomeB', zones));
        await tester.pumpAndSettle();

        // Return to Home -> must display FreshHomeB, not ColdHomeA.
        await tester.tap(find.byKey(const Key('ev_phone_tab_home')));
        await tester.pumpAndSettle();
        expect(find.text('FreshHomeB'), findsWidgets);
        expect(find.text('ColdHomeA'), findsNothing);
      },
    );

    for (final coldStart in [true, false]) {
      final start = coldStart ? 'cold-start offline' : 'mid-session offline';
      for (final sameFrame in [false, true]) {
        final timing = sameFrame
            ? 'offline and online between frames'
            : 'old request fails before the next frame';
        testWidgets('R3: second reconnect refreshes home ($start, $timing)',
            (tester) async {
          final prefs = FakePreferences();
          final accounts = FakeAccounts();
          final net = _OfflineNetworkMonitor(
            coldStart ? PhoneNetworkKind.offline : PhoneNetworkKind.wifi,
          );
          addTearDown(net.close);
          addTearDown(prefs.close);
          addTearDown(accounts.close);
          const zones = [
            ZoneTile(
              id: 'z-movies',
              name: '电影',
              iconKey: 'nav_movie',
              colorSlot: 0,
              total: 10,
              unit: '部',
              kind: ZoneKind.movies,
            ),
          ];
          final lateReq = Completer<HomeData>();
          final data = _SwitchableHomeFakeData(zones, [
            () async => _makeHomeData('HomeA', zones),
            () => lateReq.future,
            () async => _makeHomeData('HomeC', zones),
          ]);
          await tester.pumpWidget(
            _wrapPhone(
              EvPhoneHost(
                services: EmbyViewServices(
                  sessionId: 'sess_reconnect_twice',
                  preferences: prefs,
                  accounts: accounts,
                  data: data,
                ),
                networkMonitor: net,
                initialRoute: '/embyview/home',
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (!coldStart) {
            net.emit(PhoneNetworkKind.offline);
            await tester.pumpAndSettle();
          }
          final notice = find.byKey(const Key('ev_phone_offline_notice'));
          expect(notice, findsOneWidget);
          expect(data.homeCalls, 1);
          expect(find.text('HomeA'), findsWidgets);

          net.emit(PhoneNetworkKind.wifi);
          await tester.pumpAndSettle();
          expect(notice, findsNothing);
          expect(data.homeCalls, 2);

          net.emit(PhoneNetworkKind.offline);
          if (!sameFrame) {
            // Keep the outgoing home mounted during its exit animation.
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 80));
            expect(notice, findsOneWidget);
          }
          net.emit(PhoneNetworkKind.wifi);
          await tester.idle();
          if (sameFrame) await tester.pump();
          lateReq.completeError(const SocketException('network interrupted'));
          await tester.pumpAndSettle();
          expect(notice, findsNothing);
          expect(data.homeCalls, 3);
          expect(find.text('HomeC'), findsWidgets);
          expect(find.text('HomeA'), findsNothing);

          await tester.pump(const Duration(seconds: 35));
          await tester.tap(find.byKey(const Key('ev_phone_tab_downloads')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('ev_phone_tab_home')));
          await tester.pumpAndSettle();
          expect(data.homeCalls, 3);
          expect(find.text('HomeC'), findsWidgets);
        });
      }
    }
  });
}
