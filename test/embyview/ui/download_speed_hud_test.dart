import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_download_speed_overlays.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_playback_stats_popover.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_sections.dart';

class _FakeSession implements PlaybackSession {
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
      for (final pal in const [EvPanelPalette.cinema, EvPanelPalette.paper]) {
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
      }
    });
  });

  group('EvPlayerControls download speed pill', () {
    testWidgets('uses half-arrow icon, omits buffered text, and toggles stats on tap', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var statsToggles = 0;

      await tester.pumpWidget(
        _shell(
          EvPlayerControls(
            snapshot: _snap(downloadSpeedBytesPerSec: (18.4 * 1024 * 1024).round()),
            visible: true,
            panelOpen: false,
            downloadSpeedDisplay: DownloadSpeedDisplayMode.always,
            onToggleStats: () => statsToggles++,
            onSeek: (_) {},
          ),
        ),
      );
      await tester.pump();

      final pill = find.byKey(const Key('ev_player_speed_pill'));
      expect(pill, findsOneWidget);
      expect(find.text('18.4 MB/s'), findsOneWidget);
      expect(find.textContaining('已缓冲'), findsNothing);

      final icons = tester
          .widgetList<EvIcon>(find.descendant(of: pill, matching: find.byType(EvIcon)))
          .toList();
      expect(icons.map((i) => i.icon), [EvIcons.halfArrowDown]);

      await tester.tap(pill);
      await tester.pump();
      expect(statsToggles, 1);
    });

    testWidgets('respects bufferingOnly and off display modes', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _shell(
          EvPlayerControls(
            snapshot: _snap(
              phase: PlaybackPhase.playing,
              downloadSpeedBytesPerSec: 5 * 1024 * 1024,
            ),
            visible: true,
            panelOpen: false,
            downloadSpeedDisplay: DownloadSpeedDisplayMode.bufferingOnly,
            onSeek: (_) {},
          ),
        ),
      );
      expect(find.byKey(const Key('ev_player_speed_pill')), findsNothing);

      await tester.pumpWidget(
        _shell(
          EvPlayerControls(
            snapshot: _snap(
              phase: PlaybackPhase.buffering,
              downloadSpeedBytesPerSec: 680 * 1024,
            ),
            visible: true,
            panelOpen: false,
            downloadSpeedDisplay: DownloadSpeedDisplayMode.bufferingOnly,
            onSeek: (_) {},
          ),
        ),
      );
      expect(find.byKey(const Key('ev_player_speed_pill')), findsOneWidget);
      expect(find.text('680 KB/s'), findsOneWidget);

      await tester.pumpWidget(
        _shell(
          EvPlayerControls(
            snapshot: _snap(
              phase: PlaybackPhase.buffering,
              downloadSpeedBytesPerSec: 680 * 1024,
            ),
            visible: true,
            panelOpen: false,
            downloadSpeedDisplay: DownloadSpeedDisplayMode.off,
            onSeek: (_) {},
          ),
        ),
      );
      expect(find.byKey(const Key('ev_player_speed_pill')), findsNothing);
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

  group('EvPlayerPage collapsed speed pill & buffering pill', () {
    testWidgets('EvCollapsedDownloadSpeedPill rests at 0.78 opacity, rises to 1.0 on hover, and triggers onTap', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var tapped = 0;

      await tester.pumpWidget(
        _shell(
          EvCollapsedDownloadSpeedPill(
            visible: true,
            bytesPerSec: (18.4 * 1024 * 1024).round(),
            phase: PlaybackPhase.playing,
            onTap: () => tapped++,
          ),
        ),
      );
      await tester.pump();

      final pill = find.byKey(const Key('ev_player_collapsed_speed_pill'));
      expect(pill, findsOneWidget);
      expect(find.text('18.4 MB/s'), findsOneWidget);
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const Key('ev_player_collapsed_speed_opacity')),
            )
            .opacity,
        closeTo(0.78, 0.01),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      await mouse.moveTo(tester.getCenter(pill));
      await tester.pump();
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(const Key('ev_player_collapsed_speed_opacity')),
            )
            .opacity,
        1.0,
      );
      await mouse.removePointer();

      await tester.tap(pill);
      await tester.pump();
      expect(tapped, 1);
    });

    testWidgets('shows collapsed top-right speed pill when OSD hides and suppresses duplicate during buffering', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _FakeSession(
        _snap(
          phase: PlaybackPhase.playing,
          downloadSpeedBytesPerSec: (18.4 * 1024 * 1024).round(),
        ),
      );
      addTearDown(session.close);

      await tester.pumpWidget(
        _shell(
          EvPlayerPage(
            session: session,
            preferences: () => const LocalPreferences(
              downloadSpeedDisplay: DownloadSpeedDisplayMode.always,
            ),
          ),
        ),
      );
      // Let opening finish and OSD auto-hide after idle timer.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 400));

      final collapsedPill = find.byKey(const Key('ev_player_collapsed_speed_pill'));
      expect(collapsedPill, findsOneWidget);
      final opacityWidget = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('ev_player_collapsed_speed_opacity')),
      );
      expect(opacityWidget.opacity, closeTo(0.78, 0.01));

      // Transition to buffering while OSD is collapsed:
      // collapsed top-right pill hides (opacity 0), top-center buffering pill shows speed.
      session.emit(
        _snap(
          phase: PlaybackPhase.buffering,
          downloadSpeedBytesPerSec: 680 * 1024,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final collapsedWhenBuffering = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('ev_player_collapsed_speed_opacity')),
      );
      expect(collapsedWhenBuffering.opacity, 0.0);

      final bufferingOpacity = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('ev_player_buffering_opacity')),
      );
      expect(bufferingOpacity.opacity, 1.0);
      expect(find.text('正在缓冲 · 680 KB/s'), findsOneWidget);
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
      expect(find.byKey(const Key('ev_player_collapsed_speed_pill')), findsNothing);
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
      expect(find.text('在播放画面显示实时下载速度'), findsOneWidget);
      expect(find.byKey(const Key('ev_speed_display_off')), findsOneWidget);
      expect(find.byKey(const Key('ev_speed_display_buffering')), findsOneWidget);
      expect(find.byKey(const Key('ev_speed_display_always')), findsOneWidget);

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
