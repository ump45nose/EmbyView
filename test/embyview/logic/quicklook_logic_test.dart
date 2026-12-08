import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/logic/quicklook/quicklook_logic.dart';

class _FakePreview implements PreviewRef {
  const _FakePreview(this.id);
  @override
  final String id;
  @override
  String get name => id;
  @override
  Duration? get duration => null;
}

class _FakePrefs implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences(backgroundVideo: true);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeAccounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeData implements EmbyViewData {
  final qualityPending = <String, Completer<MediaQuality?>>{};
  final themePending = <String, Completer<ThemeMedia>>{};

  @override
  Future<MediaQuality?> quality(String itemId) {
    final c = Completer<MediaQuality?>();
    qualityPending[itemId] = c;
    return c.future;
  }

  @override
  Future<ThemeMedia> themeMedia(String itemId) {
    final c = Completer<ThemeMedia>();
    themePending[itemId] = c;
    return c.future;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeSubtitles implements EmbyViewSubtitles {
  final availabilityPending = <String, Completer<SubtitleAvailability>>{};

  @override
  Future<SubtitleAvailability> availability(String itemId) {
    final c = Completer<SubtitleAvailability>();
    availabilityPending[itemId] = c;
    return c.future;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

MediaCard _card(String id, {MediaQuality? quality}) => MediaCard(
  id: id,
  title: 'Title $id',
  kind: MediaKind.movie,
  quality: quality,
);

Future<void> _flushMicrotasks() async {
  await Future<void>.delayed(Duration.zero);
}

void main() {
  late _FakeData data;
  late _FakeSubtitles subtitles;
  late QuickLookLogic logic;

  setUp(() {
    data = _FakeData();
    subtitles = _FakeSubtitles();
    logic = QuickLookLogic(
      services: EmbyViewServices(
        preferences: _FakePrefs(),
        accounts: _FakeAccounts(),
        data: data,
        subtitles: subtitles,
      ),
    );
  });

  test('switching cards discards stale in-flight results from previous card', () async {
    final cardA = _card('a', quality: const MediaQuality(resolution: '1080p'));
    final cardB = _card('b', quality: const MediaQuality(resolution: '720p'));
    final videoA = const _FakePreview('vid_a');
    final videoB = const _FakePreview('vid_b');

    logic.open(cardA);
    logic.open(cardB);

    var notifications = 0;
    logic.addListener(() => notifications++);

    // Complete stale card A requests after switching to card B.
    data.qualityPending['a']!.complete(
      const MediaQuality(resolution: '4K', audioLabel: 'Atmos'),
    );
    data.themePending['a']!.complete(ThemeMedia(backgroundVideo: videoA));
    subtitles.availabilityPending['a']!.complete(
      const SubtitleAvailability(chinese: ChineseSubtitleState.complete),
    );
    await _flushMicrotasks();

    expect(notifications, 0);
    expect(logic.state.cardId, 'b');
    expect(logic.state.quality?.resolution, '720p');
    expect(logic.state.quality?.audioLabel, isNull);
    expect(logic.state.previewVideo, isNull);
    expect(logic.state.availability, isNull);

    // Completing active card B requests updates state normally.
    data.qualityPending['b']!.complete(
      const MediaQuality(videoRange: 'HDR'),
    );
    data.themePending['b']!.complete(ThemeMedia(trailer: videoB));
    subtitles.availabilityPending['b']!.complete(
      const SubtitleAvailability(chinese: ChineseSubtitleState.partial),
    );
    await _flushMicrotasks();

    expect(notifications, 3);
    expect(logic.state.cardId, 'b');
    expect(logic.state.quality?.resolution, '720p');
    expect(logic.state.quality?.videoRange, 'HDR');
    expect(logic.state.previewVideo, same(videoB));
    expect(logic.state.availability?.chinese, ChineseSubtitleState.partial);

    logic.dispose();
  });

  test('clear() discards in-flight results and does not notify', () async {
    logic.open(_card('a'));
    logic.clear();

    var notifications = 0;
    logic.addListener(() => notifications++);

    data.qualityPending['a']!.complete(const MediaQuality(resolution: '4K'));
    data.themePending['a']!.complete(
      const ThemeMedia(backgroundVideo: _FakePreview('vid_a')),
    );
    subtitles.availabilityPending['a']!.complete(
      const SubtitleAvailability(chinese: ChineseSubtitleState.canGenerate),
    );
    await _flushMicrotasks();

    expect(notifications, 0);
    expect(logic.state.cardId, isNull);
    expect(logic.state.quality, isNull);
    expect(logic.state.previewVideo, isNull);
    expect(logic.state.availability, isNull);

    logic.dispose();
  });

  test('dispose() discards in-flight results without notifying or throwing', () async {
    var notifications = 0;
    logic.addListener(() => notifications++);

    logic.open(_card('a'));
    final beforeDispose = notifications;
    logic.dispose();

    data.qualityPending['a']!.complete(const MediaQuality(resolution: '4K'));
    data.themePending['a']!.complete(
      const ThemeMedia(backgroundVideo: _FakePreview('vid_a')),
    );
    subtitles.availabilityPending['a']!.complete(
      const SubtitleAvailability(chinese: ChineseSubtitleState.complete),
    );
    await _flushMicrotasks();

    expect(notifications, beforeDispose);
    expect(logic.state.quality, isNull);
    expect(logic.state.previewVideo, isNull);
    expect(logic.state.availability, isNull);
  });
}
