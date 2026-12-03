import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';

final Uint8List kTvTestPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class SpyArtworkRef implements ArtworkRef {
  SpyArtworkRef(this.id) : cacheKey = 'tv_test_$id', image = MemoryImage(kTvTestPng);
  @override final String id, cacheKey;
  @override final ImageProvider<Object> image;
  final List<int> requestedWidths = [];
  int get fetchCount => requestedWidths.length;

  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) {
    requestedWidths.add(physicalWidth);
    return image;
  }

  @override double? get aspectRatio => 16 / 9;
  @override int? get width => 1920;
  @override int? get height => 1080;
}

class FailingArtworkRef implements ArtworkRef {
  FailingArtworkRef(this.id) : cacheKey = 'tv_fail_$id', image = MemoryImage(Uint8List.fromList(const [0, 1, 2, 3]));
  @override final String id, cacheKey;
  @override final ImageProvider<Object> image;
  @override ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override double? get aspectRatio => 1.0;
  @override int? get width => 128;
  @override int? get height => 128;
}

class FakeTvPreferences extends Fake implements EmbyViewPreferences {
  FakeTvPreferences([this._current = const LocalPreferences()]);
  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast(sync: true);
  @override LocalPreferences get current => _current;
  @override Stream<LocalPreferences> get changes => _changes.stream;
  @override Future<void> update(LocalPreferences value) async { _current = value; _changes.add(value); }
  Future<void> close() => _changes.close();
}

class FakeTvAccounts extends Fake implements EmbyViewAccounts {
  FakeTvAccounts({AccountSnapshot? initial})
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

class FakeTvData extends Fake implements EmbyViewData {
  FakeTvData({List<ZoneTile>? zones})
    : _zones = zones ?? const [
        ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 100, unit: '部'),
        ZoneTile(id: 'tv', name: '剧集', iconKey: 'nav_tv', colorSlot: 2, total: 40, unit: '部'),
      ];
  final List<ZoneTile> _zones;
  @override Future<List<ZoneTile>> zones() async => _zones;
}

class FakeTvIdle extends Fake implements IdleService {
  IdleSnapshot _snapshot = const IdleSnapshot();
  final _changes = StreamController<IdleSnapshot>.broadcast(sync: true);
  final Set<IdleBlock> _blockers = {};
  int activityCount = 0;

  @override bool get enabled => true;
  @override Duration get timeout => const Duration(minutes: 5);
  @override IdleSnapshot get snapshot => _snapshot;
  @override Stream<IdleSnapshot> get changes => _changes.stream;

  @override
  void activity() {
    activityCount++;
    if (_snapshot.isIdle) {
      _snapshot = IdleSnapshot(isIdle: false, blockers: Set.of(_blockers));
      _changes.add(_snapshot);
    }
  }

  @override
  void setBlocked(IdleBlock block, bool blocked) {
    blocked ? _blockers.add(block) : _blockers.remove(block);
    _snapshot = IdleSnapshot(isIdle: _blockers.isEmpty ? _snapshot.isIdle : false, blockers: Set.of(_blockers));
    _changes.add(_snapshot);
  }

  void triggerIdle() {
    if (_blockers.isNotEmpty) return;
    _snapshot = const IdleSnapshot(isIdle: true);
    _changes.add(_snapshot);
  }

  @override void reset() {}
  Future<void> close() => _changes.close();
}

class FakeTvVoice extends Fake implements VoiceInput {
  VoiceSnapshot _snapshot = const VoiceSnapshot();
  final _changes = StreamController<VoiceSnapshot>.broadcast(sync: true);
  int startCalls = 0, stopCalls = 0, cancelCalls = 0, _rev = 0;
  VoiceFailureKind? failOnStart;
  String? failReasonOnStart;

  @override VoiceSnapshot get snapshot => _snapshot;
  @override Stream<VoiceSnapshot> get changes => _changes.stream;
  @override Future<List<VoiceLocale>> locales() async => const [VoiceLocale(id: 'zh-CN', label: '中文')];

  @override
  Future<void> start({String? localeId}) async {
    startCalls++; _rev++;
    if (failOnStart != null) {
      _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.failed, failureKind: failOnStart,
          failure: failReasonOnStart != null ? EmbyViewFailure(failReasonOnStart!) : null));
      return;
    }
    _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.listening));
  }

  @override Future<void> stop() async { stopCalls++; _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.finishing, partialText: _snapshot.partialText)); }
  @override Future<void> cancel() async { cancelCalls++; _rev++; _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.idle)); }
  void emitPartial(String text, {double? soundLevel}) => _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.listening, partialText: text, soundLevel: soundLevel));
  void emitFinal(String text) => _emit(VoiceSnapshot(revision: _rev, phase: VoicePhase.completed, partialText: text, finalText: text));
  void _emit(VoiceSnapshot next) { _snapshot = next; if (!_changes.isClosed) _changes.add(next); }
  Future<void> close() => _changes.close();
}

class FakeTvImmersion extends Fake implements ImmersionPlayback {
  int stopCalls = 0;
  @override Future<void> stop() async { stopCalls++; }
}
