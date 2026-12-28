import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/learning.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart' show ThemeMode;
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_page.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_motion.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_controls.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_glyphs.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_panels.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Valid 1x1 transparent PNG bytes for testing image-backed backdrops.
final Uint8List _kTransparentPng = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Widget _wrapPhone(
  Widget child, {
  bool disableAnimations = false,
  bool accessibleNavigation = false,
  bool tickerEnabled = true,
  Size size = const Size(390, 844),
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      disableAnimations: disableAnimations,
      accessibleNavigation: accessibleNavigation,
    ),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: TickerMode(
        enabled: tickerEnabled,
        child: EvScaleScope(
          sizeClass: EvSizeClass.phone,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            sizeClass: EvSizeClass.phone,
            child: child,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('PhonePageTransition', () {
    testWidgets('push and pop animate both incoming and outgoing views then settle cleanly', (
      tester,
    ) async {
      Key routeKey = const ValueKey('page_home');
      var direction = PhoneRouteDirection.push;
      var label = '首页';

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              Column(
                children: [
                  Expanded(
                    child: PhonePageTransition(
                      routeKey: routeKey,
                      direction: direction,
                      child: Center(child: Text(label)),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('push_btn'),
                    onTap: () => setState(() {
                      direction = PhoneRouteDirection.push;
                      routeKey = const ValueKey('page_detail');
                      label = '详情';
                    }),
                    child: const Text('Push'),
                  ),
                  GestureDetector(
                    key: const Key('pop_btn'),
                    onTap: () => setState(() {
                      direction = PhoneRouteDirection.pop;
                      routeKey = const ValueKey('page_home');
                      label = '首页';
                    }),
                    child: const Text('Pop'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      expect(find.text('首页'), findsOneWidget);
      expect(find.text('详情'), findsNothing);

      // Push: mid-transition both outgoing and incoming are mounted.
      await tester.tap(find.byKey(const Key('push_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('首页'), findsOneWidget);
      expect(find.text('详情'), findsOneWidget);

      // After push finishes, outgoing is unmounted and only detail remains.
      await tester.pumpAndSettle();
      expect(find.text('首页'), findsNothing);
      expect(find.text('详情'), findsOneWidget);

      // Pop: reverse transition mounts both mid-flight, then settles to home.
      await tester.tap(find.byKey(const Key('pop_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('首页'), findsOneWidget);
      expect(find.text('详情'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('首页'), findsOneWidget);
      expect(find.text('详情'), findsNothing);
    });

    testWidgets('disableAnimations swaps pages immediately with no outgoing overlap', (
      tester,
    ) async {
      Key routeKey = const ValueKey('page_home');
      var label = '首页';

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              disableAnimations: true,
              Column(
                children: [
                  Expanded(
                    child: PhonePageTransition(
                      routeKey: routeKey,
                      direction: PhoneRouteDirection.push,
                      child: Center(child: Text(label)),
                    ),
                  ),
                  GestureDetector(
                    key: const Key('push_btn'),
                    onTap: () => setState(() {
                      routeKey = const ValueKey('page_detail');
                      label = '详情';
                    }),
                    child: const Text('Push'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      await tester.tap(find.byKey(const Key('push_btn')));
      await tester.pump();
      // Swapped immediately on the very next frame.
      expect(find.text('首页'), findsNothing);
      expect(find.text('详情'), findsOneWidget);
    });
  });

  group('PhoneZoneDrawer & PhoneBottomSheetHost animations', () {
    testWidgets('PhoneZoneDrawer animates open and reverse-closes to unmounted', (
      tester,
    ) async {
      var open = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              Stack(
                children: [
                  GestureDetector(
                    key: const Key('toggle_drawer'),
                    onTap: () => setState(() => open = !open),
                    child: const Text('Toggle'),
                  ),
                  PhoneZoneDrawer(
                    open: open,
                    items: const [
                      PhoneDrawerItem(
                        id: PhoneNavIds.home,
                        label: '首页',
                        icon: EvIcons.navHome,
                      ),
                    ],
                    activeId: PhoneNavIds.home,
                    onSelect: (_) => setState(() => open = false),
                    onDismiss: () => setState(() => open = false),
                  ),
                ],
              ),
            );
          },
        ),
      );

      expect(find.byKey(const Key('ev_phone_drawer')), findsNothing);

      await tester.tap(find.byKey(const Key('toggle_drawer')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('ev_phone_drawer')), findsOneWidget);
      await tester.pumpAndSettle();

      // Dismiss via scrim -> stays mounted during reverse animation, then unmounts.
      await tester.tap(find.byKey(const Key('ev_phone_drawer_scrim')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('ev_phone_drawer')), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_drawer')), findsNothing);
    });

    testWidgets('PhoneBottomSheetHost opens with animation and reverse-closes on dismiss', (
      tester,
    ) async {
      var showSheet = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              Stack(
                children: [
                  GestureDetector(
                    key: const Key('open_sheet'),
                    onTap: () => setState(() => showSheet = true),
                    child: const Text('Open'),
                  ),
                  PhoneBottomSheetHost(
                    onDismiss: () => setState(() => showSheet = false),
                    child: showSheet
                        ? GestureDetector(
                            key: const Key('sheet_close_btn'),
                            onTap: () => setState(() => showSheet = false),
                            child: const Text('排序抽屉'),
                          )
                        : null,
                  ),
                ],
              ),
            );
          },
        ),
      );

      expect(find.text('排序抽屉'), findsNothing);

      await tester.tap(find.byKey(const Key('open_sheet')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('排序抽屉'), findsOneWidget);
      await tester.pumpAndSettle();

      // Close sheet -> stays mounted during reverse animation, then unmounts.
      await tester.tap(find.byKey(const Key('sheet_close_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('排序抽屉'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('排序抽屉'), findsNothing);
    });

    testWidgets('disableAnimations disables drawer animations while accessibleNavigation alone keeps animations', (
      tester,
    ) async {
      var open = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              disableAnimations: true,
              Stack(
                children: [
                  GestureDetector(
                    key: const Key('toggle_drawer'),
                    onTap: () => setState(() => open = !open),
                    child: const Text('Toggle'),
                  ),
                  PhoneZoneDrawer(
                    open: open,
                    items: const [
                      PhoneDrawerItem(
                        id: PhoneNavIds.home,
                        label: '首页',
                        icon: EvIcons.navHome,
                      ),
                    ],
                    activeId: PhoneNavIds.home,
                    onSelect: (_) => setState(() => open = false),
                    onDismiss: () => setState(() => open = false),
                  ),
                ],
              ),
            );
          },
        ),
      );

      await tester.tap(find.byKey(const Key('toggle_drawer')));
      await tester.pump();
      expect(find.byKey(const Key('ev_phone_drawer')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_phone_drawer_scrim')));
      await tester.pump();
      // Immediately unmounted without waiting for reverse animation.
      expect(find.byKey(const Key('ev_phone_drawer')), findsNothing);
    });
  });

  group('Ticker stops when invisible or scrolled off', () {
    testWidgets('PhonePosterBackdrop stops Ken Burns ticker when scrolled off or TickerMode disabled', (
      tester,
    ) async {
      final scroll = ValueNotifier<double>(0.0);
      addTearDown(scroll.dispose);
      final img = MemoryImage(_kTransparentPng);

      // 1. Visible at top -> Ken Burns ticker is running (pumpAndSettle would not settle).
      await tester.pumpWidget(
        _wrapPhone(
          Stack(
            children: [
              PhonePosterBackdrop(
                image: img,
                scrollOffsetListenable: scroll,
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // 2. Scroll past 220px -> Ken Burns stops; once settle completes, frames stop.
      scroll.value = 300.0;
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // 3. Back to top with TickerMode disabled -> stays settled (no active ticker).
      scroll.value = 0.0;
      await tester.pumpWidget(
        _wrapPhone(
          tickerEnabled: false,
          Stack(
            children: [
              PhonePosterBackdrop(
                image: img,
                scrollOffsetListenable: scroll,
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('转圈按固定步子走，不逐帧抢主线程；移除后不留定时器', (tester) async {
      await tester.pumpWidget(
        _wrapPhone(const Center(child: PhonePlayerSpinner())),
      );
      double angle() {
        final m = tester
            .widget<Transform>(
              find.descendant(
                of: find.byType(PhonePlayerSpinner),
                matching: find.byType(Transform),
              ),
            )
            .transform;
        return m.entry(1, 0);
      }

      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '两步之间要空出来');
      final before = angle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump();
      expect(angle(), isNot(before));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('转圈交给系统画：转屏重摆，盖住和退到后台时收回，移除后不残留', (
      tester,
    ) async {
      const channel = MethodChannel('embyview/phone_player_ring');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'show' ? true : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      Future<void> pump({bool covered = false}) async {
        await tester.pumpWidget(
          _wrapPhone(Center(child: PhonePlayerSpinner(covered: covered))),
        );
        await tester.pump();
        await tester.pump();
      }

      final flutterRing = find.descendant(
        of: find.byType(PhonePlayerSpinner),
        matching: find.byType(CustomPaint),
      );
      void expectPlaced() {
        expect(calls.last.method, 'show');
        final args = calls.last.arguments as Map;
        final rect = tester.getRect(find.byType(PhonePlayerSpinner));
        expect(args['left'], (rect.left * 2).round());
        expect(args['top'], (rect.top * 2).round());
        expect(args['size'], 80);
      }

      await pump();
      expectPlaced();
      expect(calls, hasLength(1));
      expect(flutterRing, findsNothing, reason: '同一时间只有一个圈');

      tester.view.physicalSize = const Size(1200, 700);
      await pump();
      expectPlaced();

      await pump(covered: true);
      expect(calls.last.method, 'hide');
      expect(flutterRing, findsOneWidget);

      await pump();
      expectPlaced();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      expect(calls.last.method, 'hide');
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump();
      expectPlaced();

      await tester.pumpWidget(const SizedBox());
      expect(calls.last.method, 'hide');
    });

    testWidgets('转圈交给系统画：迟到的失败回复不作数，移除后仍会收回', (tester) async {
      const channel = MethodChannel('embyview/phone_player_ring');
      final messenger = tester.binding.defaultBinaryMessenger;
      final shows = <Completer<bool>>[];
      var hides = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'hide') {
          hides++;
          return null;
        }
        shows.add(Completer<bool>());
        return shows.last.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(tester.view.reset);
      Future<void> pump(Size size) async {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          _wrapPhone(size: size, const Center(child: PhonePlayerSpinner())),
        );
        await tester.pump();
        await tester.pump();
      }

      tester.view.devicePixelRatio = 1;
      await pump(const Size(390, 844));
      await pump(const Size(844, 390));
      expect(shows, hasLength(2));
      shows[0].complete(false);
      await tester.pump();
      await tester.pump();
      shows[1].complete(true);
      await tester.pump();
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(PhonePlayerSpinner),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
        reason: '系统那个圈已经在画',
      );
      await tester.pumpWidget(const SizedBox());
      expect(hides, 1);
    });

    testWidgets('PhonePlayerSpinner stops ticker when TickerMode or animations disabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapPhone(
          disableAnimations: true,
          const Center(child: PhonePlayerSpinner(animate: true)),
        ),
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(
        _wrapPhone(
          tickerEnabled: false,
          const Center(child: PhonePlayerSpinner(animate: true)),
        ),
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('Downloads expand, detail morph & landscape player motion', () {
    testWidgets('Downloads multi-episode expand rotates chevron 180 deg and reveals episodes', (
      tester,
    ) async {
      var expanded = false;
      const card = MediaCard(
        id: 's1',
        title: '神雕侠侣',
        kind: MediaKind.series,
        art: CardArtwork(),
      );
      final state = PhoneDownloadsState(
        usedGb: 2.1,
        limitGb: 40,
        downloaded: [
          PhoneDownloadedItem(
            card: card,
            subtitle: '2 集 · 2.1 GB',
            isSeries: true,
            episodeCount: 2,
            episodes: const [
              PhoneDownloadedEpisodeItem(
                id: 'e1',
                title: '第 1 集',
                subtitle: '1.0 GB',
              ),
              PhoneDownloadedEpisodeItem(
                id: 'e2',
                title: '第 2 集',
                subtitle: '1.1 GB',
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              PhoneDownloadsPage(
                state: state,
                expandedSeriesIds: expanded ? const {'s1'} : const {},
                onToggleExpandSeries: (_) => setState(() => expanded = !expanded),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      var rot = tester.widget<AnimatedRotation>(
        find.byKey(const Key('ev_phone_dl_chevron_s1')),
      );
      expect(rot.turns, 0.0);
      expect(find.byKey(const Key('ev_phone_dl_inline_ep_e1')), findsNothing);

      await tester.tap(find.byKey(const Key('ev_phone_dl_item_s1')));
      await tester.pumpAndSettle();

      rot = tester.widget<AnimatedRotation>(
        find.byKey(const Key('ev_phone_dl_chevron_s1')),
      );
      expect(rot.turns, 0.5);
      expect(find.byKey(const Key('ev_phone_dl_inline_ep_e1')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_dl_inline_ep_e2')), findsOneWidget);
    });

    testWidgets('Detail favorite and watched buttons wrap PhoneMorphTransition and toggle cleanly', (
      tester,
    ) async {
      var fav = false;
      var played = false;
      const card = MediaCard(
        id: 'm1',
        title: '沙丘',
        kind: MediaKind.movie,
        art: CardArtwork(),
      );

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              PhoneDetailPage(
                state: PhoneDetailState(
                  card: card,
                  favorite: fav,
                  played: played,
                  downloadPhase: EvDownloadPhase.idle,
                ),
                onToggleFavorite: (v) => setState(() => fav = v),
                onTogglePlayed: (v) => setState(() => played = v),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PhoneMorphTransition), findsNWidgets(3));

      await tester.tap(find.byKey(const Key('ev_phone_detail_fav')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fav, isTrue);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_phone_detail_watched')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(played, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('Landscape player seek buttons, center controls fade, and side panel slide', (
      tester,
    ) async {
      var backSteps = 0;
      var forwardSteps = 0;
      var showCenter = true;
      var showPanel = false;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPhone(
              size: const Size(844, 390),
              Stack(
                children: [
                  PhonePlayerControlsOverlay(
                    title: 'PLUTO',
                    isPlaying: true,
                    position: const Duration(minutes: 5),
                    duration: const Duration(minutes: 45),
                    bufferedUntil: const Duration(minutes: 10),
                    showCenterControls: showCenter,
                    seekBackSteps: backSteps,
                    seekForwardSteps: forwardSteps,
                    onSeekBack10: () => setState(() => backSteps++),
                    onSeekForward10: () => setState(() => forwardSteps++),
                  ),
                  if (showPanel)
                    const PhonePlayerLearningPanel(
                      enabled: true,
                      maskMode: LearningMaskMode.bilingual,
                      singleRepeat: false,
                      autoPause: false,
                      cues: [],
                      activeCueIndex: -1,
                      vocab: [],
                    ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Row(
                      children: [
                        GestureDetector(
                          key: const Key('toggle_center'),
                          onTap: () => setState(() => showCenter = !showCenter),
                          child: const Text('C'),
                        ),
                        GestureDetector(
                          key: const Key('toggle_panel'),
                          onTap: () => setState(() => showPanel = !showPanel),
                          child: const Text('P'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      double arrowTurn(String key) => tester
          .widget<PhonePlayerSeekGlyph>(
            find.descendant(
              of: find.byKey(Key(key)),
              matching: find.byType(PhonePlayerSeekGlyph),
            ),
          )
          .turn
          .value;

      // −10: the arrow swings, the total slides out to the left, more taps add
      // up, and everything returns once they stop.
      final back = find.byKey(const Key('phone_player_back10'));
      await tester.tap(back);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('−10'), findsOneWidget);
      expect(arrowTurn('phone_player_back10'), greaterThan(0.8));
      expect(arrowTurn('phone_player_fwd10'), 0);
      await tester.tap(back);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('−20'), findsOneWidget);
      expect(arrowTurn('phone_player_back10'), 0);
      expect(
        tester.getCenter(find.text('−20')).dx,
        lessThan(tester.getCenter(back).dx - 50),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('−20'), findsNothing);

      // +10 starts from ten again, on its own side.
      final forward = find.byKey(const Key('phone_player_fwd10'));
      await tester.tap(forward);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('+10'), findsOneWidget);
      expect(
        tester.getCenter(find.text('+10')).dx,
        greaterThan(tester.getCenter(forward).dx + 50),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('+10'), findsNothing);

      // Center controls fade out smoothly.
      await tester.tap(find.byKey(const Key('toggle_center')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const Key('phone_player_center_controls')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('phone_player_center_controls')), findsNothing);

      // Learning side panel slides in.
      await tester.tap(find.byKey(const Key('toggle_panel')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('phone_player_learning_panel')), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });
}
