import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:moonfin/embyview/contracts/internal/authorized_resources.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/playback/android_immersion.dart';

class _Preferences implements EmbyViewPreferences {
  @override
  LocalPreferences current = const LocalPreferences();
  final events = StreamController<LocalPreferences>.broadcast();
  @override
  Stream<LocalPreferences> get changes => events.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Audio extends PlatformPlayer {
  _Audio() : super(configuration: const PlayerConfiguration());
  final loading = Completer<void>();
  final entered = Completer<void>();
  int starts = 0, stops = 0;
  double volume = 0;
  Media? resource;
  void emitPosition(Duration value) => positionController.add(value);
  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    expect(play, isFalse);
    resource = playable as Media;
    entered.complete();
    await loading.future;
  }

  @override
  Future<void> play() async {
    starts++;
  }

  @override
  Future<void> setVolume(double value) async {
    volume = value;
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'C1.23 stop revokes an opening sound; disposed account cannot restart it',
    () async {
      final prefs = _Preferences();
      final audio = _Audio();
      final mainPlayback = StreamController<bool>.broadcast();
      final service = AndroidImmersionPlayback(
        preferences: prefs,
        mainPlaybackChanges: mainPlayback.stream,
        createPlayer: () => Player(platformPlayer: audio),
        disposePlayer: (_) async {},
      );
      final song = AuthorizedPreviewRef(
        id: 'song',
        name: 'song',
        uri: Uri.parse('http://example.test/song'),
        headers: {'X-Emby-Token': 'token'},
      );
      final first = service.playTheme(song);
      await audio.entered.future;
      expect(service.snapshot.theme, PreviewState.loading);
      expect(audio.resource!.httpHeaders, {'X-Emby-Token': 'token'});
      await service.stop();
      audio.loading.complete();
      await first;
      expect(audio.starts, 0);
      expect(audio.stops, 1);
      expect(service.snapshot.theme, PreviewState.idle);
      await service.close();
      await service.playTheme(song);
      expect(audio.starts, 0);
      await prefs.events.close();
      await mainPlayback.close();
      await audio.dispose();
    },
  );
  test('C1.23 real position sets ready, preferences control mute, and main playback releases theme', () async {
    final prefs = _Preferences();
    final audio = _Audio();
    final mainPlayback = StreamController<bool>.broadcast(sync: true);
    final service = AndroidImmersionPlayback(
      preferences: prefs,
      mainPlaybackChanges: mainPlayback.stream,
      createPlayer: () => Player(platformPlayer: audio),
      disposePlayer: (_) async {},
    );
    final song = AuthorizedPreviewRef(
      id: 'song',
      name: 'song',
      uri: Uri.parse('http://example.test/audio'),
    );
    final opening = service.playTheme(song);
    await audio.entered.future;
    audio.loading.complete();
    await opening;
    expect(audio.starts, 1);
    audio.emitPosition(const Duration(seconds: 1));
    await Future<void>.delayed(Duration.zero);
    expect(service.snapshot.theme, PreviewState.ready);
    expect(service.snapshot.themePosition, const Duration(seconds: 1));
    await service.setThemeMuted(true);
    expect(audio.volume, 0);
    expect(service.snapshot.themeMuted, true);
    mainPlayback.add(true);
    await service.stop();
    expect(service.snapshot.theme, PreviewState.idle);
    expect(audio.stops, 1);
    await service.playTheme(song);
    expect(audio.starts, 1);
    await service.close();
    await prefs.events.close();
    await mainPlayback.close();
    await audio.dispose();
  });
}
