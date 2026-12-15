import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/playback/media3_native_playback.dart';
import 'package:moonfin/playback/media3_player_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'TV keeps the loaded native host when the resolved source generation reaches the page',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      PlatformDetection.setTvMode(true);
      PlatformDetection.setSupportsTouchLayout(false);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const control = MethodChannel('moonfin/media3_video_control');
      const events = MethodChannel('moonfin/media3_video_events');
      const tvSurface = MethodChannel('moonfin/media3_tv_surface');
      final calls = <MethodCall>[];
      final surfaceCalls = <MethodCall>[];
      messenger.setMockMethodCallHandler(control, (call) async {
        calls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(events, (_) async => null);
      messenger.setMockMethodCallHandler(tvSurface, (call) async {
        surfaceCalls.add(call);
        return null;
      });
      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      final prefs = UserPreferences(store);
      final backend = Media3PlayerBackend(prefs);
      final native = Media3NativePlayback(backend);
      addTearDown(() async {
        await native.dispose();
        backend.dispose();
        prefs.dispose();
        for (final channel in [control, events, tvSurface]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
        PlatformDetection.setTvMode(false);
        PlatformDetection.setSupportsTouchLayout(true);
        debugDefaultTargetPlatformOverride = null;
      });
      Widget page(int generation, {VideoZoomMode zoom = VideoZoomMode.fit}) =>
          Directionality(
            textDirection: TextDirection.ltr,
            child: native.videoSurface(
              key: ValueKey('ev_video_$generation'),
              zoomMode: zoom,
            ),
          );
      await tester.pumpWidget(page(0));
      await tester.pump();
      expect(surfaceCalls.where((c) => c.method == 'layout'), hasLength(1));
      final owner = (surfaceCalls.single.arguments as Map)['id'];

      // A warm detail page can deliver setSource before Flutter paints the
      // generation update. Detaching that host discards the prepared media.
      native.configureNextSource(sourceGeneration: 1);
      await backend.play({'url': 'file:///movie.mkv', 'audioTrackOrdinal': 1});
      await tester.pumpWidget(page(1));
      await tester.pump();
      expect(surfaceCalls.where((c) => c.method == 'detach'), isEmpty);
      expect(
        surfaceCalls
            .where((c) => c.method == 'layout')
            .map((c) => (c.arguments as Map)['id']),
        everyElement(owner),
      );
      expect(calls.where((c) => c.method == 'setSource'), hasLength(1));

      // Audio/source changes still reach the same backend; layout and zoom must
      // not destroy its native host or silently reload a signed URL.
      native.configureNextSource(sourceGeneration: 2);
      await backend.play({'url': 'file:///movie.mkv', 'audioTrackOrdinal': 2});
      await tester.pumpWidget(page(2, zoom: VideoZoomMode.fill));
      await tester.pump();
      expect(surfaceCalls.where((c) => c.method == 'detach'), isEmpty);
      expect(calls.where((c) => c.method == 'setSource'), hasLength(2));
      expect(
        calls.lastWhere((c) => c.method == 'setZoomMode').arguments['mode'],
        'zoomToFill',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(surfaceCalls.where((c) => c.method == 'detach'), hasLength(1));
    },
  );
}
