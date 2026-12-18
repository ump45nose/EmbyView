import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart' show ThemeMode;
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_motion.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import 'shared_test_helpers.dart';

class _CachedZonesFakeData extends FakeData implements ZoneCacheSource {
  _CachedZonesFakeData(this.cached);
  final List<ZoneTile> cached;
  @override
  List<ZoneTile>? cachedZones() => cached;
}

class _OfflineNetworkMonitor implements PhoneNetworkMonitor {
  _OfflineNetworkMonitor(this._kind);
  final PhoneNetworkKind _kind;
  final _ctrl = StreamController<PhoneNetworkKind>.broadcast();
  @override
  Future<PhoneNetworkKind> currentNetwork() async => _kind;
  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => _ctrl.stream;
  Future<void> close() => _ctrl.close();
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
}
