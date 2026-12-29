import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/shared/deletion_marks.dart';

class _Data implements EmbyViewData, DeletionQueueSource {
  final queued = <String>{};
  final writes = <(String, bool)>[];
  int reads = 0;
  Object? failure;
  Completer<void>? gate;

  DeletionQueue get _now => (itemIds: {...queued}, seriesIds: const {'whole-series'});

  @override
  Future<DeletionQueue> deletionQueue() async {
    reads++;
    if (failure != null) throw failure!;
    return _now;
  }

  @override
  Future<DeletionQueue> setQueuedForDeletion(String itemId, bool on) async {
    writes.add((itemId, on));
    await gate?.future;
    if (failure != null) throw failure!;
    on ? queued.add(itemId) : queued.remove(itemId);
    return _now;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PlainData implements EmbyViewData {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Preferences implements EmbyViewPreferences {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

EmbyViewServices _services(EmbyViewData data) =>
    EmbyViewServices(preferences: _Preferences(), accounts: _Accounts(), sessionId: 's', data: data);

MediaCard _card(String id, {bool canDelete = true, String? seriesId}) => MediaCard(
  id: id,
  kind: seriesId == null ? MediaKind.movie : MediaKind.episode,
  title: id,
  seriesId: seriesId,
  canDelete: canDelete,
);

void main() {
  test('one instance per session data, none when the server cannot queue', () {
    final data = _Data();
    expect(DeletionMarks.of(_services(data)), same(DeletionMarks.of(_services(data))));
    expect(DeletionMarks.of(_services(_Data())), isNot(same(DeletionMarks.of(_services(data)))));
    expect(DeletionMarks.of(_services(_PlainData())), isNull);
    expect(DeletionMarks.of(null), isNull);
  });

  test('a mark shows at once, survives the write and can be taken back', () async {
    final data = _Data()..gate = Completer();
    final marks = DeletionMarks.of(_services(data))!;
    final done = marks.toggle(_card('a'));
    expect(marks.isMarked(_card('a')), isTrue);
    data.gate!.complete();
    expect(await done, isNull);
    expect(marks.isMarked(_card('a')), isTrue);
    expect(await marks.toggle(_card('a')), isNull);
    expect(marks.isMarked(_card('a')), isFalse);
    expect(data.writes, [('a', true), ('a', false)]);
  });

  test('a refused write goes back and names the reason', () async {
    final data = _Data()..failure = const EmbyViewFailure('没有权限');
    final marks = DeletionMarks.of(_services(data))!;
    expect(await marks.toggle(_card('a')), '没有权限');
    expect(marks.isMarked(_card('a')), isFalse);
  });

  test('without permission nothing is sent', () async {
    final data = _Data();
    final marks = DeletionMarks.of(_services(data))!;
    expect(await marks.toggle(_card('a', canDelete: false)), isNotNull);
    expect(data.writes, isEmpty);
  });

  test('quick presses write in order and end on the last one', () async {
    final data = _Data()..gate = Completer();
    final marks = DeletionMarks.of(_services(data))!;
    final all = [marks.toggle(_card('a')), marks.toggle(_card('b')), marks.toggle(_card('a'))];
    expect(marks.isMarked(_card('a')), isFalse);
    data.gate!.complete();
    await Future.wait(all);
    expect(data.writes, [('a', true), ('b', true), ('a', false)]);
    expect((marks.isMarked(_card('a')), marks.isMarked(_card('b'))), (false, true));
  });

  test('a fully queued series counts as marked; a failed read is tried again', () async {
    final data = _Data()..failure = StateError('offline');
    final marks = DeletionMarks.of(_services(data))!;
    await marks.ensureLoaded();
    expect(marks.isMarked(_card('whole-series')), isFalse);
    data.failure = null;
    await marks.ensureLoaded();
    await marks.ensureLoaded();
    expect(marks.isMarked(_card('whole-series')), isTrue);
    expect(data.reads, 2);
  });
}
