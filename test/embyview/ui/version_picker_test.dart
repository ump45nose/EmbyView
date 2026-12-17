import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_picker.dart';
import 'package:moonfin/embyview/ui/kit.dart';

const local = MediaVersion(
  id: 'disk',
  name: '本地版',
  resolution: '4K',
  audioLabel: 'DTS',
  sizeBytes: 2147483648,
);
const cloud = MediaVersion(
  id: 'cloud',
  name: '云盘版',
  resolution: '1080p',
  origin: MediaOrigin.direct115,
  audioLabel: 'AAC',
);
const target = PlayTarget(
  itemId: 'episode',
  seriesId: 'show',
  seasonId: 'season',
  episodeNumber: 2,
  startAt: Duration(minutes: 3),
  queueItemIds: ['next'],
  preferredSubtitleOff: true,
);

class _Data implements EmbyViewData, MediaVersionSource {
  List<MediaVersion> versions = [local, cloud];
  final remembered = <(String, String)>[];
  @override
  Future<MediaVersionOptions> versionOptions(String itemId) async => (
    lastVersionTaste: null,
    versions: versions,
    rememberedVersionId: 'cloud',
  );
  @override
  Future<void> rememberMediaVersion(String itemId, MediaVersion v) async =>
      remembered.add((itemId, v.id));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Prefs implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  for (final phone in [false, true]) {
    testWidgets('选择单集版本、取消、记忆与单版直达 phone=$phone', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = phone
          ? const Size(375, 700)
          : const Size(1280, 720);
      addTearDown(tester.view.reset);
      final data = _Data();
      final services = EmbyViewServices(
        accounts: _Accounts(),
        preferences: _Prefs(),
        data: data,
      );
      final picker = EvVersionPicker();
      final started = <PlayTarget>[];
      await tester.pumpWidget(
        MaterialApp(
          home: EvScaleScope(
            sizeClass: phone ? EvSizeClass.phone : EvSizeClass.desk,
            child: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () async {
                    final picked = await picker.choose(
                      context,
                      services,
                      target,
                      download: phone,
                    );
                    if (picked != null) started.add(picked);
                  },
                  child: const Text('开始'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await tester.tap(find.text('开始'));
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.text(phone ? '选择下载版本' : '选择播放版本'), findsOneWidget);
      expect(find.textContaining('115'), findsOneWidget);
      expect(find.textContaining('本地片库'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_version_row_cloud')),
          matching: find.byType(EvIcon),
        ),
        findsWidgets,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(started, isEmpty);
      expect(data.remembered, isEmpty);
      await open();
      await tester.tap(find.byKey(const Key('ev_version_row_disk')));
      await tester.pumpAndSettle();
      expect(data.remembered, [('episode', 'disk')]);
      expect(started.single.mediaSourceId, 'disk');
      expect(started.single.startAt, target.startAt);
      expect(started.single.queueItemIds, target.queueItemIds);
      expect(started.single.preferredSubtitleOff, isTrue);
      expect(started.single.episodeNumber, 2);
      data.versions = [cloud];
      await open();
      expect(started.last.mediaSourceId, 'cloud');
      expect(data.remembered, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }
}
