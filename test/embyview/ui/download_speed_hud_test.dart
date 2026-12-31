import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_download_speed_overlays.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_playback_stats_popover.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_sections.dart';

class _FakeSession implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  _FakeSession(this._snapshot);

  PlaybackSnapshot _snapshot;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();

  void emit(PlaybackSnapshot next) {
    _snapshot = next;
    _changes.add(next);
  }

  @override
  PlaybackSnapshot get snapshot => _snapshot;
  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) => SizedBox.expand(key: key);
  @override
  Future<void> resume() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> seekBy(Duration delta) async {}
  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override
  Future<void> setLearningCapture({
    required bool enabled,
    required bool hideNative,
  }) async {}
  @override
  Future<void> selectAudio(String trackId) async {}
  @override
  Future<void> selectSubtitle(String? trackId) async {}
  @override
  Future<void> selectSecondarySubtitle(String? trackId) async {}
  @override
  Future<void> setAnime4k(bool enabled) async {}
  @override
  Future<void> setAnime4kComparison(double? split) async {}
  @override
  Future<void> skipIntro() async {}
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}
  @override
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {}
  @override
  Future<void> dismissCreditsPrompt() async {}
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override
  Future<void> retryOpen() async {}
  @override
  Future<void> close() async {
    await _changes.close();
  }
}

PlaybackSnapshot _snap({
  PlaybackPhase phase = PlaybackPhase.playing,
  int? downloadSpeedBytesPerSec,
  PlaybackStats? stats,
}) => PlaybackSnapshot(
  generation: 1,
  target: const PlayTarget(itemId: 'm1'),
  item: const MediaCard(
    id: 'm1',
    kind: MediaKind.movie,
    title: '千与千寻',
    year: 2001,
    duration: Duration(minutes: 125),
  ),
  phase: phase,
  firstFrameLatency: const Duration(milliseconds: 420),
  position: const Duration(minutes: 12),
  duration: const Duration(minutes: 125),
  bufferedUntil: const Duration(minutes: 15),
  downloadSpeedBytesPerSec: downloadSpeedBytesPerSec,
  stats: stats,
);

Widget _shell(Widget child, {ThemeMode theme = ThemeMode.cinema}) => MediaQuery(
  data: const MediaQueryData(size: Size(1440, 900)),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: EvThemeScope(
      themeMode: theme,
      child: SizedBox(width: 1440, height: 900, child: child),
    ),
  ),
);

void main() {
  group('evFormatDownloadSpeed', () {
    test('formats null, zero, KB/s, and MB/s cleanly', () {
      expect(evFormatDownloadSpeed(null), isNull);
      expect(evFormatDownloadSpeed(-10), isNull);
      expect(evFormatDownloadSpeed(0), '0 KB/s');
      expect(evFormatDownloadSpeed(512), '1 KB/s');
      expect(evFormatDownloadSpeed(680 * 1024), '680 KB/s');
      expect(evFormatDownloadSpeed(1024 * 1024 - 1), '1.0 MB/s');
      expect(
        evFormatDownloadSpeed((18.4 * 1024 * 1024).round()),
        '18.4 MB/s',
      );
      expect(
        evFormatDownloadSpeed((125.6 * 1024 * 1024).round()),
        '126 MB/s',
      );
    });
  });

  group('Half-arrow icon & palette colors', () {
    test('registers EvIcons.halfArrowDown and distinguishes arrow color from ink', () {
      expect(EvIcons.all, contains(EvIcons.halfArrowDown));
      const pal = EvPanelPalette.cinema;
      final normalColor = evDownloadSpeedArrowColor(
        pal,
        bytesPerSec: 18 * 1024 * 1024,
        phase: PlaybackPhase.playing,
      );
      final lowColor = evDownloadSpeedArrowColor(
        pal,
        bytesPerSec: 680 * 1024,
        phase: PlaybackPhase.playing,
      );
      final zeroColor = evDownloadSpeedArrowColor(
        pal,
        bytesPerSec: 0,
        phase: PlaybackPhase.playing,
      );
      expect(normalColor, isNot(pal.ink));
      expect(lowColor, pal.accent);
      expect(lowColor, isNot(pal.ink));
      expect(zeroColor, pal.ink3);
      expect(zeroColor, isNot(pal.ink));
    });
  });

  group('EvPlaybackStatsPopover download speed row', () {
    testWidgets('shows 下载速度 under 播放 without 预读缓冲', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _shell(
          Stack(
            fit: StackFit.expand,
            children: [
              EvPlaybackStatsPopover(
                open: true,
                snapshot: _snap(
                  downloadSpeedBytesPerSec: (12.6 * 1024 * 1024).round(),
                  stats: const PlaybackStats(
                    playMethod: PlaybackMethod.directPlay,
                    videoBitrateBps: 24000000,
                    origin: MediaOrigin.direct115,
                  ),
                ),
                onClose: () {},
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('下载速度'), findsOneWidget);
      expect(find.text('12.6 MB/s'), findsOneWidget);
      expect(find.text('预读缓冲'), findsNothing);
      expect(find.textContaining('已缓冲'), findsNothing);
    });
  });

  group('EvPlayerPage speed pill & buffering ring', () {
    testWidgets('speed pill comes and goes with the control bar and gives way to the stall ring', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _FakeSession(
        _snap(downloadSpeedBytesPerSec: (18.4 * 1024 * 1024).round()),
      );
      addTearDown(session.close);

      await tester.pumpWidget(
        _shell(
          EvPlayerPage(
            session: session,
            preferences: () => const LocalPreferences(
              downloadSpeedDisplay: DownloadSpeedDisplayMode.withControls,
            ),
          ),
        ),
      );
      double opacity(String key) =>
          tester.widget<AnimatedOpacity>(find.byKey(Key(key))).opacity;

      // Bare picture: no speed.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity('ev_player_speed_opacity'), 0.0);

      // Control bar up: speed in the corner, and it opens the statistics.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity('ev_player_speed_opacity'), 1.0);
      expect(find.text('18.4 MB/s'), findsOneWidget);

      session.emit(
        _snap(
          phase: PlaybackPhase.buffering,
          downloadSpeedBytesPerSec: 680 * 1024,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // A skip pauses this long; neither may flash.
      expect(opacity('ev_player_speed_opacity'), 1.0);
      expect(opacity('ev_player_buffering_opacity'), 0.0);

      await tester.pump(const Duration(milliseconds: 200));
      expect(opacity('ev_player_speed_opacity'), 0.0);
      expect(opacity('ev_player_buffering_opacity'), 1.0);
      expect(find.text('正在缓冲 · 680 KB/s'), findsOneWidget);
      expect(
        tester.getCenter(find.byKey(const Key('ev_player_buffering_ring'))),
        const Offset(720, 450),
      );

      session.emit(
        _snap(downloadSpeedBytesPerSec: (18.4 * 1024 * 1024).round()),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('ev_player_speed_pill')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('下载速度'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stall ring centers on the picture beside an open side panel', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _shell(
          const EvBufferingPill(
            visible: true,
            displayMode: DownloadSpeedDisplayMode.bufferingOnly,
            bytesPerSec: 680 * 1024,
            panelOpen: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final center = tester.getCenter(
        find.byKey(const Key('ev_player_buffering_ring')),
      );
      expect(center.dx, lessThan(600));
      expect(center.dy, 450);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('hides speed on buffering pill when downloadSpeedDisplay is off', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _FakeSession(
        _snap(
          phase: PlaybackPhase.playing,
          downloadSpeedBytesPerSec: 10 * 1024 * 1024,
        ),
      );
      addTearDown(session.close);

      await tester.pumpWidget(
        _shell(
          EvPlayerPage(
            session: session,
            preferences: () => const LocalPreferences(
              downloadSpeedDisplay: DownloadSpeedDisplayMode.off,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      session.emit(
        _snap(
          phase: PlaybackPhase.buffering,
          downloadSpeedBytesPerSec: 680 * 1024,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('ev_player_speed_pill')), findsNothing);
      expect(find.text('正在缓冲'), findsOneWidget);
      expect(find.textContaining('680 KB/s'), findsNothing);
    });
  });

  group('EvPlaySettingsPane download speed setting', () {
    testWidgets('renders segmented control next to read-ahead and updates preference', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var current = const LocalPreferences();

      await tester.pumpWidget(
        _shell(
          SingleChildScrollView(
            child: StatefulBuilder(
              builder: (_, setState) => EvPlaySettingsPane(
                prefs: current,
                onUpdatePrefs: (next) => setState(() => current = next),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('预读缓存'), findsOneWidget);
      expect(find.text('下载速度'), findsOneWidget);
      expect(find.text('播放时在什么时候显示实时下载速度'), findsOneWidget);
      expect(find.byKey(const Key('ev_speed_display_off')), findsOneWidget);
      expect(find.byKey(const Key('ev_speed_display_buffering')), findsOneWidget);
      expect(find.byKey(const Key('ev_speed_display_with_controls')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_speed_display_buffering')));
      await tester.pump();
      expect(
        current.downloadSpeedDisplay,
        DownloadSpeedDisplayMode.bufferingOnly,
      );

      await tester.tap(find.byKey(const Key('ev_speed_display_off')));
      await tester.pump();
      expect(current.downloadSpeedDisplay, DownloadSpeedDisplayMode.off);
    });
  });
}
