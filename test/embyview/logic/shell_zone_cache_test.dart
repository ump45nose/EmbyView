// dart format width=120
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/shell_logic.dart';

class _CachedZonesData extends Fake implements EmbyViewData, ZoneCacheSource {
  _CachedZonesData({this.cached, required this.onZones});

  List<ZoneTile>? cached;
  Future<List<ZoneTile>> Function() onZones;

  @override
  List<ZoneTile>? cachedZones() => cached;

  @override
  Future<List<ZoneTile>> zones() => onZones();
}

class _FakeAccounts extends Fake implements EmbyViewAccounts {
  final _changes = StreamController<AccountSnapshot>.broadcast();
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast();

  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'u1', displayName: 'Alice'),
    profiles: [AccountProfile(id: 'u1', displayName: 'Alice')],
    sessionId: 'sess-1',
  );

  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;

  void dispose() {
    _changes.close();
    _notices.close();
  }
}

class _FakePrefs extends Fake implements EmbyViewPreferences {
  final _changes = StreamController<LocalPreferences>.broadcast();
  LocalPreferences _current = const LocalPreferences();

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  void dispose() => _changes.close();
}

class _FakePlayback extends Fake implements EmbyViewPlayback {}

const _kCached = <ZoneTile>[
  ZoneTile(
    id: 'm',
    name: '电影',
    iconKey: 'nav_movie',
    colorSlot: 0,
    kind: ZoneKind.movies,
    total: 10,
    unit: '部',
  ),
  ZoneTile(
    id: 's',
    name: '剧集',
    iconKey: 'nav_tv',
    colorSlot: 1,
    kind: ZoneKind.series,
    total: 5,
    unit: '部剧',
  ),
];

void main() {
  test('ShellLogic seeds cached zones synchronously, skips duplicate notify when unchanged, notifies on change, and retains cache on error', () async {
    final accounts = _FakeAccounts();
    final prefs = _FakePrefs();
    addTearDown(() {
      accounts.dispose();
      prefs.dispose();
    });

    final firstLoad = Completer<List<ZoneTile>>();
    final data = _CachedZonesData(
      cached: _kCached,
      onZones: () => firstLoad.future,
    );
    final services = EmbyViewServices(
      sessionId: 'sess-1',
      accounts: accounts,
      data: data,
      playback: _FakePlayback(),
      preferences: prefs,
    );

    final logic = ShellLogic(services: services);
    addTearDown(logic.dispose);

    // First frame already has full cached zones before network resolves.
    expect(logic.state.zones.map((z) => z.id).toList(), ['m', 's']);

    var notifications = 0;
    logic.addListener(() => notifications++);

    // Start background refresh returning identical navigation metadata.
    final pendingSame = logic.loadZones();
    expect(notifications, 0);
    firstLoad.complete(const [
      ZoneTile(
        id: 'm',
        name: '电影',
        iconKey: 'nav_movie',
        colorSlot: 0,
        kind: ZoneKind.movies,
        total: 10,
        unit: '部',
      ),
      ZoneTile(
        id: 's',
        name: '剧集',
        iconKey: 'nav_tv',
        colorSlot: 1,
        kind: ZoneKind.series,
        total: 5,
        unit: '部剧',
      ),
    ]);
    await pendingSame;
    // Unchanged refresh does not push again.
    expect(notifications, 0);

    // Refresh with changed zones pushes once.
    data.onZones = () async => const [
      ZoneTile(
        id: 'm',
        name: '电影',
        iconKey: 'nav_movie',
        colorSlot: 0,
        kind: ZoneKind.movies,
        total: 10,
        unit: '部',
      ),
      ZoneTile(
        id: 's',
        name: '剧集',
        iconKey: 'nav_tv',
        colorSlot: 1,
        kind: ZoneKind.series,
        total: 5,
        unit: '部剧',
      ),
      ZoneTile(
        id: 'a',
        name: '番剧',
        iconKey: 'nav_anime',
        colorSlot: 2,
        kind: ZoneKind.anime,
        total: 8,
        unit: '部剧',
      ),
    ];
    await logic.loadZones();
    expect(notifications, 1);
    expect(logic.state.zones.map((z) => z.id).toList(), ['m', 's', 'a']);

    // Failed refresh retains cached zones even when forced.
    data.cached = logic.state.zones;
    data.onZones = () async => throw StateError('offline');
    await logic.loadZones(force: true);
    expect(logic.state.zones.map((z) => z.id).toList(), ['m', 's', 'a']);
  });
}
