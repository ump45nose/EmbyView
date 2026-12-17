import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';

class _VersionSession extends Fake implements PlaybackSession {
  _VersionSession(this._snapshot);

  final PlaybackSnapshot _snapshot;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast();
  int closeCalls = 0;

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
    closeCalls++;
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

class _StubPrefs extends Fake implements EmbyViewPreferences {
  final _ctrl = StreamController<LocalPreferences>.broadcast();
  @override
  LocalPreferences get current => const LocalPreferences();
  @override
  Stream<LocalPreferences> get changes => _ctrl.stream;
  @override
  Future<void> update(LocalPreferences value) async {}
}

class _StubAccounts extends Fake implements EmbyViewAccounts {
  _StubAccounts([
    this._snapshot = const AccountSnapshot(
      phase: AccountPhase.signedIn,
      connection: ConnectionState.connected,
    ),
  ]);
  final AccountSnapshot _snapshot;
  final _ctrl = StreamController<AccountSnapshot>.broadcast();

  @override
  AccountSnapshot get snapshot => _snapshot;
  @override
  Stream<AccountSnapshot> get changes => _ctrl.stream;
}

class _StubData extends Fake implements EmbyViewData {
  _StubData(this._detail);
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

class _RecordingPlayback extends Fake implements EmbyViewPlayback {
  _RecordingPlayback(this._factory);
  final PlaybackSession Function(PlayTarget target) _factory;
  final List<PlayTarget> openedTargets = [];

  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}

  @override
  PlaybackSession open(PlayTarget target) {
    openedTargets.add(target);
    return _factory(target);
  }
}

const _movie = MediaCard(
  id: 'm_multi',
  kind: MediaKind.movie,
  title: '盗梦空间',
  year: 2010,
);

const _v4kLocal = MediaVersion(
  id: 'src_4k_local',
  name: '4K REMUX',
  resolution: '4K',
  videoRange: '杜比视界',
  videoCodec: 'hevc',
  audioLabel: 'Atmos 7.1',
  sizeBytes: 26414048870,
  origin: MediaOrigin.nasLocal,
);

const _v1080Cloud = MediaVersion(
  id: 'src_1080_115',
  name: '1080p WEB-DL',
  resolution: '1080P',
  videoCodec: 'h264',
  audioLabel: 'AAC 2.0',
  origin: MediaOrigin.direct115,
);

Widget _wrap(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(1440, 900)),
    child: EvThemeScope(themeMode: ThemeMode.cinema, child: child),
  ),
);

void main() {
  test('playerVersionOriginLabel and playerVersionSubtitle format origin, quality, audio and optional size', () {
    const local4k = MediaVersion(
      id: 'v_local',
      name: '4K REMUX',
      resolution: '4K',
      videoRange: '杜比视界',
      videoCodec: 'hevc',
      audioLabel: 'Atmos 7.1',
      sizeBytes: 26414048870, // ~24.6 GB
      origin: MediaOrigin.nasLocal,
    );
    const cloud1080 = MediaVersion(
      id: 'v_115',
      name: '1080p WEB-DL',
      resolution: '1080P',
      videoCodec: 'h264',
      audioLabel: 'AAC 2.0',
      origin: MediaOrigin.direct115,
    );

    expect(playerVersionOriginLabel(local4k), '本地');
    expect(playerVersionOriginLabel(cloud1080), '115');
    expect(
      playerVersionSubtitle(local4k),
      '4K · 杜比视界 · HEVC · Atmos 7.1 · 24.6 GB',
    );
    expect(
      playerVersionSubtitle(cloud1080),
      '1080P · H.264 · AAC 2.0',
    );
  });

  testWidgets(
    'Mac speed popover shows multi-version details, highlights actual playing version, and switches preserving position, queue and memory',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final sessions = <_VersionSession>[];
      final playback = _RecordingPlayback((target) {
        final s = _VersionSession(
          PlaybackSnapshot(
            generation: 1,
            target: target,
            item: _movie,
            phase: PlaybackPhase.playing,
            firstFrameLatency: const Duration(milliseconds: 50),
            position: target.startAt ?? const Duration(minutes: 21, seconds: 15),
            duration: const Duration(minutes: 148),
            mediaSourceId: target.mediaSourceId ?? _v1080Cloud.id,
          ),
        );
        sessions.add(s);
        return s;
      });
      final data = _StubData(
        const MediaDetail(
          card: _movie,
          versions: [_v4kLocal, _v1080Cloud],
          rememberedVersionId: 'src_4k_local',
        ),
      );
      final services = EmbyViewServices(
        preferences: _StubPrefs(),
        accounts: _StubAccounts(),
        data: data,
        playback: playback,
      );
      final stage = EvStageController();
      final immersion = Immersion(stage: stage, services: services);
      final shell = EvShellController();
      addTearDown(() {
        immersion.dispose();
        stage.dispose();
        shell.dispose();
      });

      await tester.pumpWidget(
        _wrap(
          EvScope(
            services: services,
            stage: stage,
            immersion: immersion,
            shell: shell,
            child: Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => GestureDetector(
                  key: const Key('launch_mac_player'),
                  onTap: () => unawaited(
                    EvPlayer.open(
                      ctx,
                      const PlayTarget(
                        itemId: 'm_multi',
                        mediaSourceId: 'src_1080_115',
                        queueItemIds: ['m_multi', 'm_next'],
                      ),
                      builder: (_, session, {origin, art}) => EvPlayerPage(
                        session: session,
                        services: services,
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('launch_mac_player')));
      await tester.pumpAndSettle();

      // Show controls and open speed popover.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_player_speed')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_player_popover_speed')), findsOneWidget);
      expect(find.byKey(const Key('ev_pop_version_src_4k_local')), findsOneWidget);
      expect(find.byKey(const Key('ev_pop_version_src_1080_115')), findsOneWidget);

      // Shows origin (本地 / 115), quality, audio, and optional size.
      expect(find.text('本地'), findsOneWidget);
      expect(find.text('115'), findsOneWidget);
      expect(find.textContaining('4K · 杜比视界 · HEVC · Atmos 7.1 · 24.6 GB'), findsOneWidget);
      expect(find.textContaining('1080P · H.264 · AAC 2.0'), findsOneWidget);

      // Highlights actually playing version (src_1080_115), not remembered/default src_4k_local.
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_pop_version_src_1080_115')),
          matching: find.byWidgetPredicate((w) => w is EvIcon && w.icon == EvIcons.check),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_pop_version_src_4k_local')),
          matching: find.byWidgetPredicate((w) => w is EvIcon && w.icon == EvIcons.check),
        ),
        findsNothing,
      );

      // Switch to 4K local version: preserves position, queue, and remembers version.
      await tester.tap(find.byKey(const Key('ev_pop_version_src_4k_local')));
      await tester.pumpAndSettle();

      expect(data.remembered, [('m_multi', 'src_4k_local')]);
      expect(playback.openedTargets.length, 2);
      final switched = playback.openedTargets.last;
      expect(switched.itemId, 'm_multi');
      expect(switched.mediaSourceId, 'src_4k_local');
      expect(switched.startAt, const Duration(minutes: 21, seconds: 15));
      expect(switched.queueItemIds, ['m_multi', 'm_next']);

      await tester.pumpWidget(const SizedBox.shrink());
      for (final s in sessions) {
        await s.close();
      }
    },
  );

  testWidgets('Mac speed popover hides version section for single-version or offline playback', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 1. Single version: no version section.
    final singleSession = _VersionSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'm_multi'),
        item: _movie,
        phase: PlaybackPhase.playing,
        firstFrameLatency: Duration(milliseconds: 50),
        mediaSourceId: 'src_4k_local',
      ),
    );
    final singleServices = EmbyViewServices(
      preferences: _StubPrefs(),
      accounts: _StubAccounts(),
      data: _StubData(const MediaDetail(card: _movie, versions: [_v4kLocal])),
    );

    await tester.pumpWidget(
      _wrap(EvPlayerPage(session: singleSession, services: singleServices)),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_player_speed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_popover_speed')), findsOneWidget);
    expect(find.byKey(const Key('ev_pop_version_src_4k_local')), findsNothing);
    expect(find.text('版本'), findsNothing);

    // 2. Offline with multi-version data: no version section and no detail fetch.
    final offlineData = _StubData(
      const MediaDetail(card: _movie, versions: [_v4kLocal, _v1080Cloud]),
    );
    final offlineServices = EmbyViewServices(
      preferences: _StubPrefs(),
      accounts: _StubAccounts(
        const AccountSnapshot(
          phase: AccountPhase.signedIn,
          connection: ConnectionState.disconnected,
        ),
      ),
      data: offlineData,
    );
    final offlineSession = _VersionSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'm_multi'),
        item: _movie,
        phase: PlaybackPhase.playing,
        firstFrameLatency: Duration(milliseconds: 50),
        mediaSourceId: 'src_4k_local',
      ),
    );

    await tester.pumpWidget(
      _wrap(EvPlayerPage(session: offlineSession, services: offlineServices)),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_player_speed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_popover_speed')), findsOneWidget);
    expect(find.text('版本'), findsNothing);
    expect(offlineData.detailCalls, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await singleSession.close();
    await offlineSession.close();
  });
}
