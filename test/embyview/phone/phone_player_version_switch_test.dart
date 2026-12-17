import 'dart:async';

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_page.dart';

import 'shared_test_helpers.dart';

class _FakePlatformBridge extends PhonePlayerPlatformBridge {
  @override
  Future<void> enterLandscape() async {}
  @override
  Future<void> exitLandscape() async {}
  @override
  Future<double> getVolume() async => 0.5;
  @override
  Future<void> setVolume(double level) async {}
  @override
  Future<double> getBrightness() async => 0.5;
  @override
  Future<void> setBrightness(double level) async {}
  @override
  Future<void> resetBrightness() async {}
}

class _FakeNetworkMonitor implements PhoneNetworkMonitor {
  _FakeNetworkMonitor(this._kind);
  final PhoneNetworkKind _kind;
  final _ctrl = StreamController<PhoneNetworkKind>.broadcast();

  @override
  Future<PhoneNetworkKind> currentNetwork() async => _kind;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => _ctrl.stream;

  Future<void> dispose() => _ctrl.close();
}

class _FakeSession extends Fake implements PlaybackSession {
  _FakeSession(this._snapshot);
  final PlaybackSnapshot _snapshot;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast();

  @override
  PlaybackSnapshot get snapshot => _snapshot;

  @override
  Stream<PlaybackSnapshot> get changes => _ctrl.stream;

  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF000000));

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}

  @override
  Future<void> close() async {
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

class _VersionData extends Fake implements EmbyViewData {
  _VersionData(this._detail);
  final MediaDetail _detail;
  final List<String> detailCalls = [];
  final List<(String, String)> remembered = [];

  @override
  Future<MediaDetail> detail(String itemId) async {
    detailCalls.add(itemId);
    return _detail;
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async => const [];

  @override
  Future<void> rememberMediaVersion(String itemId, MediaVersion version) async {
    remembered.add((itemId, version.id));
  }
}

const _movie = MediaCard(
  id: 'm_phone',
  kind: MediaKind.movie,
  title: '星际穿越',
  year: 2014,
);

const _v4kLocal = MediaVersion(
  id: 'src_4k_local',
  name: '4K REMUX',
  resolution: '4K',
  videoRange: 'HDR',
  videoCodec: 'hevc',
  audioLabel: 'TrueHD 7.1',
  sizeBytes: 32212254720, // 30.0 GB
  origin: MediaOrigin.nasLocal,
);

const _v1080Cloud = MediaVersion(
  id: 'src_1080_115',
  name: '1080p 蓝光',
  resolution: '1080P',
  videoCodec: 'h264',
  audioLabel: 'AAC 2.0',
  origin: MediaOrigin.direct115,
);

Widget _wrapLandscape(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(844, 390)),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: EvScaleScope(
      sizeClass: EvSizeClass.phone,
      child: EvThemeScope(themeMode: ThemeMode.cinema, child: child),
    ),
  ),
);

void main() {
  testWidgets(
    'Phone speed popup shows origin/quality/audio/size, highlights actual playing version, and switches preserving position, queue and memory',
    (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final data = _VersionData(
        const MediaDetail(
          card: _movie,
          versions: [_v4kLocal, _v1080Cloud],
          rememberedVersionId: 'src_4k_local',
        ),
      );
      final services = EmbyViewServices(
        preferences: FakePreferences(),
        accounts: FakeAccounts(),
        data: data,
      );
      final net = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
      addTearDown(net.dispose);
      final session = _FakeSession(
        const PlaybackSnapshot(
          generation: 1,
          target: PlayTarget(
            itemId: 'm_phone',
            mediaSourceId: 'src_1080_115',
            queueItemIds: ['m_phone', 'm_next'],
          ),
          item: _movie,
          phase: PlaybackPhase.paused,
          firstFrameLatency: Duration(milliseconds: 80),
          position: Duration(minutes: 18, seconds: 40),
          duration: Duration(minutes: 169),
          mediaSourceId: 'src_1080_115',
        ),
      );
      PlayTarget? poppedTarget;

      await tester.pumpWidget(
        _wrapLandscape(
          Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (ctx, _, _) => GestureDetector(
                key: const Key('open_phone_player'),
                onTap: () async {
                  poppedTarget = await Navigator.of(ctx).push<PlayTarget>(
                    PageRouteBuilder<PlayTarget>(
                      pageBuilder: (_, _, _) => PhonePlayerPage(
                        session: session,
                        services: services,
                        platformBridge: _FakePlatformBridge(),
                        networkMonitor: net,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_phone_player')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('phone_player_speed')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('phone_player_speed_popup')), findsOneWidget);
      expect(find.byKey(const Key('phone_version_src_4k_local')), findsOneWidget);
      expect(find.byKey(const Key('phone_version_src_1080_115')), findsOneWidget);

      // Enriched metadata: origin (本地 / 115), quality, audio, and size (if present).
      expect(find.text('本地'), findsOneWidget);
      expect(find.text('115'), findsOneWidget);
      expect(find.textContaining('4K · HDR · HEVC · TrueHD 7.1 · 30.0 GB'), findsOneWidget);
      expect(find.textContaining('1080P · H.264 · AAC 2.0'), findsOneWidget);

      // Highlights actually playing version (src_1080_115), not default/remembered src_4k_local.
      expect(
        find.descendant(
          of: find.byKey(const Key('phone_version_src_1080_115')),
          matching: find.byWidgetPredicate((w) => w is EvIcon && w.icon == EvIcons.check),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('phone_version_src_4k_local')),
          matching: find.byWidgetPredicate((w) => w is EvIcon && w.icon == EvIcons.check),
        ),
        findsNothing,
      );

      // Switch to 4K local version: preserves current position, queue and remembers version.
      await tester.tap(find.byKey(const Key('phone_version_src_4k_local')));
      await tester.pumpAndSettle();

      expect(data.remembered, [('m_phone', 'src_4k_local')]);
      expect(poppedTarget, isNotNull);
      expect(poppedTarget!.itemId, 'm_phone');
      expect(poppedTarget!.mediaSourceId, 'src_4k_local');
      expect(poppedTarget!.startAt, const Duration(minutes: 18, seconds: 40));
      expect(poppedTarget!.queueItemIds, ['m_phone', 'm_next']);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    },
  );

  testWidgets('Phone speed popup hides versions for single-version or offline playback', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. Single version.
    final singleData = _VersionData(
      const MediaDetail(card: _movie, versions: [_v4kLocal]),
    );
    final wifi = _FakeNetworkMonitor(PhoneNetworkKind.wifi);
    addTearDown(wifi.dispose);
    final session1 = _FakeSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'm_phone'),
        item: _movie,
        phase: PlaybackPhase.paused,
        firstFrameLatency: Duration(milliseconds: 80),
        mediaSourceId: 'src_4k_local',
      ),
    );
    await tester.pumpWidget(
      _wrapLandscape(
        PhonePlayerPage(
          session: session1,
          services: EmbyViewServices(
            preferences: FakePreferences(),
            accounts: FakeAccounts(),
            data: singleData,
          ),
          platformBridge: _FakePlatformBridge(),
          networkMonitor: wifi,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('phone_player_speed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('phone_player_speed_popup')), findsOneWidget);
    expect(find.text('版本'), findsNothing);
    expect(find.byKey(const Key('phone_version_src_4k_local')), findsNothing);

    // 2. Offline with multi-version data.
    final offlineData = _VersionData(
      const MediaDetail(card: _movie, versions: [_v4kLocal, _v1080Cloud]),
    );
    final offlineNet = _FakeNetworkMonitor(PhoneNetworkKind.offline);
    addTearDown(offlineNet.dispose);
    final session2 = _FakeSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'm_phone'),
        item: _movie,
        phase: PlaybackPhase.paused,
        firstFrameLatency: Duration(milliseconds: 80),
        mediaSourceId: 'src_4k_local',
      ),
    );
    await tester.pumpWidget(
      _wrapLandscape(
        PhonePlayerPage(
          key: const ValueKey('offline_phone_player'),
          session: session2,
          services: EmbyViewServices(
            preferences: FakePreferences(),
            accounts: FakeAccounts(),
            data: offlineData,
          ),
          platformBridge: _FakePlatformBridge(),
          networkMonitor: offlineNet,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('phone_player_speed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('phone_player_speed_popup')), findsOneWidget);
    expect(find.text('版本'), findsNothing);
    expect(offlineData.detailCalls, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await session1.close();
    await session2.close();
  });
}
