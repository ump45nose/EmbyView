import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/ev_video_aspect_frame.dart';

class _Session extends Fake implements PlaybackSession {
  _Session(this._zoom);

  VideoZoomMode _zoom;
  final _changes = StreamController<PlaybackSnapshot>.broadcast(sync: true);

  @override
  PlaybackSnapshot get snapshot => PlaybackSnapshot(
    generation: 1,
    target: const PlayTarget(itemId: 'film'),
    phase: PlaybackPhase.playing,
    position: const Duration(minutes: 5),
    duration: const Duration(minutes: 90),
    zoomMode: _zoom,
  );
  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF224466));
  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {
    _zoom = mode;
    _changes.add(snapshot);
  }
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> close() => _changes.close();
}

Future<void> _pump(WidgetTester tester, _Session session, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: EvThemeScope(themeMode: ThemeMode.cinema, child: EvPlayerPage(session: session)),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 900));
}

void main() {
  test('ratio frame crops to shape and snaps on a matching screen', () {
    const wide = Size(3440, 1440), mac = Size(1728, 1080);
    Size frame(Size view, VideoZoomMode mode) =>
        EvVideoAspectFrame.frameSize(view, mode.frameRatio);
    expect(frame(wide, VideoZoomMode.fit), wide);
    expect(frame(wide, VideoZoomMode.fill), wide);
    expect(frame(wide, VideoZoomMode.ratio21x9), wide);
    expect(frame(const Size(2560, 1080), VideoZoomMode.ratio21x9), const Size(2560, 1080));
    expect(frame(wide, VideoZoomMode.ratio16x9), const Size(2560, 1440));
    expect(frame(wide, VideoZoomMode.ratio4x3), const Size(1920, 1440));
    expect(frame(mac, VideoZoomMode.ratio21x9), const Size(1728, 729));
  });

  testWidgets('pointer hides with the controls and returns on movement', (tester) async {
    final session = _Session(VideoZoomMode.fit);
    await _pump(tester, session, const Size(1440, 900));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 300));
    addTearDown(mouse.removePointer);
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

    await mouse.moveTo(const Offset(720, 320));
    await tester.pump(const Duration(milliseconds: 100));
    expect(cursor(), isNot(SystemMouseCursors.none));

    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.none);

    await mouse.moveTo(const Offset(760, 340));
    await tester.pump(const Duration(milliseconds: 100));
    expect(cursor(), isNot(SystemMouseCursors.none));

    // An open popover keeps the pointer on screen.
    await tester.tap(find.byKey(const Key('ev_player_speed')));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byKey(const Key('ev_player_popover_speed')), findsOneWidget);
    expect(cursor(), isNot(SystemMouseCursors.none));

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('picture ratio is one click from the speed popover and keeps the surface', (tester) async {
    final session = _Session(VideoZoomMode.fit);
    await _pump(tester, session, const Size(1720, 720));
    final surface = find.byKey(const ValueKey('ev_video_1'));
    final element = tester.element(surface);
    expect(tester.getSize(surface), const Size(1720, 720));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_player_speed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_pop_zoom_ratio16x9')));
    await tester.pumpAndSettle();
    expect(tester.getSize(surface), const Size(1280, 720));
    expect(tester.element(surface), same(element));
    expect(find.text('画面比例 · 16:9'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });
}
