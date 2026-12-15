import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';

class FakePreferences extends Fake implements EmbyViewPreferences {
  FakePreferences([this._current = const LocalPreferences()]);
  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast(sync: true);
  @override LocalPreferences get current => _current;
  @override Stream<LocalPreferences> get changes => _changes.stream;
  @override Future<void> update(LocalPreferences value) async { _current = value; _changes.add(value); }
  Future<void> close() => _changes.close();
}


class FakeAccounts extends Fake implements EmbyViewAccounts {
  FakeAccounts({AccountSnapshot? initial})
    : _snapshot = initial ?? const AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: AccountProfile(id: 'sfw', displayName: 'SFW'),
        serverName: '家里 Emby',
        serverAddress: 'http://192.0.2.10:8096',
        connection: ConnectionState.connected,
        sessionId: 'sess_1',
      );
  final AccountSnapshot _snapshot;
  final _changes = StreamController<AccountSnapshot>.broadcast(sync: true);
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast(sync: true);
  int signOutCalls = 0;

  @override AccountSnapshot get snapshot => _snapshot;
  @override Stream<AccountSnapshot> get changes => _changes.stream;
  @override Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;
  void emitNotice(ConnectionNoticeEvent event) => _notices.add(event);
  @override Future<void> signOut() async { signOutCalls++; }
  Future<void> close() async { await _changes.close(); await _notices.close(); }
}


class FakeData extends Fake implements EmbyViewData {
  FakeData({List<ZoneTile>? zones})
    : _zones = zones ?? const [
        ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 100, unit: '部'),
        ZoneTile(id: 'tv', name: '剧集', iconKey: 'nav_tv', colorSlot: 2, total: 40, unit: '部'),
      ];
  final List<ZoneTile> _zones;
  final List<String> recordedSearchTerms = [];
  @override Future<List<ZoneTile>> zones() async => _zones;
  @override Future<void> recordSearchTerm(String text) async => recordedSearchTerms.add(text);
}


class FakeImmersion extends Fake implements ImmersionPlayback {
  int stopCalls = 0;
  @override Future<void> stop() async { stopCalls++; }
}
