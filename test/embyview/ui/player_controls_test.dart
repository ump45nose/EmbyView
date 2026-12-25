import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/chapter_label.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_scrub_bar.dart';
import 'package:moonfin/embyview/ui/player/open/ev_player_opening.dart';

// 1x1 valid PNG pixel for offline widget tests.
final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _TestArtworkRef implements ArtworkRef {
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  _TestArtworkRef(this.id) : image = MemoryImage(_kPngBytes);

  @override
  final String id;

  @override
  String get cacheKey => 'player_test_$id';

  @override
  final ImageProvider<Object> image;

  @override
  double? get aspectRatio => 16 / 9;

  @override
  int? get width => 1;

  @override
  int? get height => 1;
}

CardArtwork _sampleArt({bool withLogo = true}) => CardArtwork(
  stage: ArtworkPlan(
    layers: [ArtworkLayer(source: _TestArtworkRef('stage'))],
    fallbackTitle: '王者天下',
  ),
  logo: withLogo ? _TestArtworkRef('logo') : null,
);

MediaCard _sampleEpisode({
  String id = 'ep9',
  String title = '出征的号角',
  String? seasonId = 'sea1',
  int? episodeNumber = 9,
  MediaOrigin origin = MediaOrigin.direct115,
  bool withLogo = true,
}) => MediaCard(
  id: id,
  kind: MediaKind.episode,
  title: title,
  year: 2024,
  duration: const Duration(minutes: 24),
  seriesId: 'series_kingdom',
  seasonId: seasonId,
  episodeNumber: episodeNumber,
  quality: MediaQuality(
    origin: origin,
    resolution: '1080p',
    videoRange: 'SDR',
    audioLabel: '日语 AAC',
  ),
  art: _sampleArt(withLogo: withLogo),
);

MediaCard _sampleMovie({MediaOrigin origin = MediaOrigin.nasLocal}) =>
    MediaCard(
      id: 'mov1',
      kind: MediaKind.movie,
      title: '沙丘 2',
      year: 2024,
      duration: const Duration(minutes: 166),
      quality: MediaQuality(
        origin: origin,
        resolution: '4K',
        videoRange: 'Dolby Vision',
        audioLabel: 'Atmos',
      ),
      art: _sampleArt(),
    );

PlaybackSnapshot _sampleSnapshot({
  int generation = 1,
  PlaybackPhase phase = PlaybackPhase.playing,
  MediaCard? item,
  Duration position = const Duration(minutes: 6, seconds: 12),
  Duration? duration = const Duration(minutes: 24),
  Duration bufferedUntil = const Duration(minutes: 13),
  Duration? firstFrameLatency,
  MediaQuality? quality,
  List<ChapterMark> chapters = const [
    ChapterMark(start: Duration(minutes: 2), name: '片头曲'),
    ChapterMark(start: Duration(minutes: 8), name: '城墙夜战'),
    ChapterMark(start: Duration(minutes: 18), name: '反击时刻'),
  ],
  MediaCard? nextEpisode,
  double volume = 0.7,
  bool muted = false,
  bool pip = false,
  bool pipSupported = true,
  bool fullscreen = false,
  Anime4kSnapshot anime4k = const Anime4kSnapshot(),
  EmbyViewFailure? failure,
}) {
  final card = item ?? _sampleEpisode();
  return PlaybackSnapshot(
    generation: generation,
    target: PlayTarget(
      itemId: card.id,
      seriesId: card.seriesId,
      seasonId: card.seasonId,
      episodeNumber: card.episodeNumber,
    ),
    item: card,
    phase: phase,
    firstFrameLatency: firstFrameLatency,
    position: position,
    duration: duration,
    bufferedUntil: bufferedUntil,
    quality: quality ?? card.quality,
    chapters: chapters,
    nextEpisode: nextEpisode,
    volume: volume,
    muted: muted,
    pictureInPictureSupported: pipSupported,
    pictureInPicture: pip,
    fullscreen: fullscreen,
    anime4k: anime4k,
    failure: failure,
  );
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _harness({
  required Widget child,
  Size size = const Size(1440, 900),
  ThemeMode mode = ThemeMode.cinema,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size, devicePixelRatio: 1.0),
      child: EvThemeScope(
        themeMode: mode,
        child: Scaffold(
          backgroundColor: const Color(0xFF000000),
          body: SizedBox(width: size.width, height: size.height, child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('ev_player_format', () {
    test('formats playback timestamps, clock times, and lead durations', () {
      expect(evFormatPlayerTime(const Duration(seconds: -5)), '0:00');
      expect(evFormatPlayerTime(Duration.zero), '0:00');
      expect(evFormatPlayerTime(const Duration(seconds: 9)), '0:09');
      expect(
        evFormatPlayerTime(const Duration(minutes: 12, seconds: 5)),
        '12:05',
      );
      expect(
        evFormatPlayerTime(const Duration(hours: 1, minutes: 3, seconds: 7)),
        '1:03:07',
      );

      expect(evFormatClockTime(DateTime(2026, 11, 25, 21, 42)), '21:42');
      expect(evFormatClockTime(DateTime(2026, 11, 25, 9, 5)), '9:05');

      expect(
        evFormatLeadDuration(const Duration(minutes: 3, seconds: 32)),
        '3 分 32 秒',
      );
      expect(evFormatLeadDuration(const Duration(seconds: 45)), '45 秒');
      expect(evFormatLeadDuration(const Duration(minutes: 2)), '2 分');
      expect(evFormatLeadDuration(const Duration(seconds: -3)), '0 秒');
    });

    test('formats remaining lines, tech summary, and episode/movie meta', () {
      final now = DateTime(2026, 11, 25, 21, 0);
      expect(
        evFormatRemainingLine(const Duration(minutes: 17, seconds: 48), now),
        '-17:48 · 21:17 结束',
      );
      expect(
        evFormatPauseRemainingLine(
          const Duration(minutes: 17, seconds: 1),
          now,
        ),
        '剩 18 分钟 · 21:17 结束',
      );
      expect(
        evFormatPauseRemainingLine(Duration.zero, now),
        '即将看完 · 21:00 结束',
      );
      expect(
        evFormatPauseRemainingLine(const Duration(hours: 1, seconds: 1), now),
        '剩 1 小时 01 分 · 22:00 结束',
      );

      expect(
        evPlayerTechSummary(
          const MediaQuality(
            origin: MediaOrigin.nasLocal,
            resolution: '4K',
            videoRange: 'Dolby Vision',
            audioLabel: 'Atmos',
          ),
        ),
        '4K · 杜比视界 · Atmos',
      );
      expect(
        evPlayerTechSummary(
          const MediaQuality(
            origin: MediaOrigin.direct115,
            resolution: '1080p',
            videoRange: 'SDR',
            audioLabel: 'TrueHD 5.1',
          ),
        ),
        '1080p · TrueHD 5.1',
      );
      expect(
        evPlayerTechSummary(
          const MediaQuality(origin: MediaOrigin.direct115, resolution: '1080p'),
        ),
        '1080p',
      );
      expect(evPlayerTechSummary(null), isEmpty);

      final ep = _sampleEpisode(title: '出征的号角', seasonId: 'sea1', episodeNumber: 9);
      final epMeta = evPlayerEpisodeMeta(
        ep,
        const PlayTarget(itemId: 'ep9', seasonId: 'sea1', episodeNumber: 9),
      );
      expect(epMeta.primary, 'S1E9');
      expect(epMeta.secondary, '出征的号角');

      final genericEp = _sampleEpisode(title: '第 9 集', seasonId: 'opaque_uuid');
      final genericMeta = evPlayerEpisodeMeta(
        genericEp,
        const PlayTarget(itemId: 'ep9', episodeNumber: 9),
      );
      expect(genericMeta.primary, 'E9');
      expect(genericMeta.secondary, '');

      final unnumbered = evPlayerEpisodeMeta(
        _sampleEpisode(seasonId: '20804', episodeNumber: null, title: '第 2 集'), const PlayTarget(itemId: '20806'),
      );
      expect(unnumbered, (primary: '', secondary: '第 2 集'));
      final nonDuplicate = evPlayerEpisodeMeta(
        _sampleEpisode(seasonId: '12', episodeNumber: 2, title: '第 3 集'), const PlayTarget(itemId: '20806'),
      );
      expect(nonDuplicate, (primary: 'E2', secondary: '第 3 集'));

      final movie = _sampleMovie();
      final movieMeta = evPlayerEpisodeMeta(
        movie,
        const PlayTarget(itemId: 'mov1'),
      );
      expect(movieMeta.primary, '2024');
      expect(movieMeta.secondary, '166 分钟');
      expect(
        evPlayerEpisodeMeta(
          const MediaCard(id: 'short', kind: MediaKind.movie, title: '短片', duration: Duration(seconds: 8)),
          const PlayTarget(itemId: 'short'),
        ).secondary,
        '1 分钟',
      );

      expect(evFormatPlaybackSpeed(0.5), '0.5×');
      expect(evFormatPlaybackSpeed(0.75), '0.75×');
      expect(evFormatPlaybackSpeed(1.0), '1.0×');
      expect(evFormatPlaybackSpeed(1.25), '1.25×');
      expect(evFormatPlaybackSpeed(1.5), '1.5×');
      expect(evFormatPlaybackSpeed(2.0), '2.0×');
      expect(evStepPlaybackSpeed(1.0, 1), 1.25);
      expect(evStepPlaybackSpeed(1.0, -1), 0.75);
      expect(evStepPlaybackSpeed(0.5, -1), 0.5);
      expect(evStepPlaybackSpeed(2.0, 1), 2.0);
      expect(evNextPlaybackSpeed(1.0), 1.25);
      expect(evNextPlaybackSpeed(2.0), 0.5);
      expect(evNextPlaybackSpeed(0.75), 1.0);
      expect(
        evActiveChapterInfo(
          const [
            ChapterMark(start: Duration(minutes: 2), name: '片头曲'),
            ChapterMark(start: Duration(minutes: 8), name: '城墙夜战'),
          ],
          const Duration(minutes: 9),
        ),
        (index: 1, code: 'CH02', title: '城墙夜战'),
      );
      expect(evFormatSubtitleChipLabel(_sampleSnapshot()), '关闭');
      expect(
        evFormatSubtitleChipLabel(
          PlaybackSnapshot(
            generation: 1,
            target: const PlayTarget(itemId: 'ep9'),
            selectedSubtitleId: 'zh',
            subtitleTracks: const [
              PlaybackTrack(id: 'zh', name: '简体中文', language: 'chi', source: PlaybackTrackSource.embedded),
            ],
          ),
        ),
        '中文',
      );
      expect(
        evFormatAudioChipLabel(
          PlaybackSnapshot(
            generation: 1,
            target: const PlayTarget(itemId: 'ep9'),
            selectedAudioId: 'en',
            audioTracks: const [
              PlaybackTrack(id: 'en', name: 'English', language: 'eng', layout: '5.1', source: PlaybackTrackSource.embedded),
            ],
          ),
        ),
        '英语 5.1',
      );
      expect(evZoomModeLabel(VideoZoomMode.fit), '适应');
      expect(evZoomModeLabel(VideoZoomMode.fill), '铺满');
      expect(evZoomModeLabel(VideoZoomMode.stretch), '拉伸');
      expect(evZoomModeLabel(VideoZoomMode.ratio16x9), '16:9');
      expect(evZoomModeLabel(VideoZoomMode.ratio21x9), '21:9');
      expect(evZoomModeLabel(VideoZoomMode.ratio4x3), '4:3');
      expect(evPlaybackMethodLabel(PlaybackMethod.directPlay), '直放');
      expect(evPlaybackMethodLabel(PlaybackMethod.directStream), '直接流');
      expect(evPlaybackMethodLabel(PlaybackMethod.transcode), '转码');
      expect(evFormatBitrateBps(24500000), '24.5 Mbps');
      expect(evFormatBitrateBps(640000), '640 kbps');
      expect(evFormatBitrateBps(null), isNull);
      expect(evFormatFileSizeBytes(45 * 1024 * 1024 * 1024), '45.0 GB');
      expect(evFormatFileSizeBytes(800 * 1024 * 1024), '800 MB');
      expect(evFormatFrameRate(23.976), '23.976 fps');
      expect(evFormatFrameRate(24.0), '24 fps');
      expect(evFormatSampleRate(48000), '48 kHz');
      expect(evFormatSampleRate(44100), '44.1 kHz');
    });
  });

  group('C5.1: EvFirstFrameTracker & EvPlayerOpeningOverlay', () {
    testWidgets(
      'records UI first-frame latency on post-frame callback and logs native latency',
      (tester) async {
        var now = DateTime(2026, 11, 25, 21, 0, 0, 0);
        final logs = <String>[];
        final tracker = EvFirstFrameTracker(
          clock: () => now,
          log: logs.add,
        );
        addTearDown(tracker.dispose);

        var recordedCount = 0;
        final preparing = _sampleSnapshot(phase: PlaybackPhase.preparing);
        tracker.observe(preparing, onRecorded: () => recordedCount++);
        await tester.pump();
        expect(tracker.recorded, isFalse);
        expect(recordedCount, 0);

        now = now.add(const Duration(milliseconds: 1700));
        final playing = _sampleSnapshot(
          phase: PlaybackPhase.playing,
          firstFrameLatency: const Duration(milliseconds: 1420),
        );
        tracker.observe(playing, onRecorded: () => recordedCount++);
        await tester.pump();

        expect(tracker.recorded, isTrue);
        expect(
          tracker.uiFirstFrameLatency,
          const Duration(milliseconds: 1700),
        );
        expect(
          tracker.nativeFirstFrameLatency,
          const Duration(milliseconds: 1420),
        );
        expect(recordedCount, 1);
        expect(logs, hasLength(1));
        expect(logs.single, contains('uiFirstFrameLatency=1700ms'));
        expect(logs.single, contains('nativeFirstFrameLatency=1420ms'));

        // Generation change resets tracker for next episode.
        now = now.add(const Duration(milliseconds: 500));
        final nextGenPrep = _sampleSnapshot(
          generation: 2,
          phase: PlaybackPhase.opening,
        );
        tracker.observe(nextGenPrep);
        expect(tracker.recorded, isFalse);
      },
    );

    testWidgets(
      'EvPlayerOpeningOverlay shows calm loading copy, fades when done, and supports failed retry/back',
      (tester) async {
        final directPrep = _sampleSnapshot(
          phase: PlaybackPhase.preparing,
          item: _sampleEpisode(origin: MediaOrigin.direct115),
        );
        await tester.pumpWidget(
          _harness(
            child: EvPlayerOpeningOverlay(
              snapshot: directPrep,
              uiFirstFrameLatency: null,
              done: false,
            ),
          ),
        );
        expect(find.byKey(const Key('ev_player_opening')), findsOneWidget);
        expect(find.text('正在准备播放…'), findsOneWidget);

        // First frame ready
        await tester.pumpWidget(
          _harness(
            child: EvPlayerOpeningOverlay(
              snapshot: _sampleSnapshot(
                phase: PlaybackPhase.playing,
                item: _sampleEpisode(origin: MediaOrigin.direct115),
              ),
              uiFirstFrameLatency: const Duration(milliseconds: 1700),
              done: false,
            ),
          ),
        );
        expect(find.text('已就绪'), findsOneWidget);

        // Opening phase copy + wordmark fallback without logo
        final nasMovie = _sampleMovie(origin: MediaOrigin.nasLocal);
        await tester.pumpWidget(
          _harness(
            child: EvPlayerOpeningOverlay(
              snapshot: _sampleSnapshot(
                phase: PlaybackPhase.opening,
                item: MediaCard(
                  id: nasMovie.id,
                  kind: MediaKind.movie,
                  title: '沙丘 2',
                  quality: nasMovie.quality,
                  art: _sampleArt(withLogo: false),
                ),
              ),
              uiFirstFrameLatency: null,
              done: false,
            ),
          ),
        );
        expect(find.text('正在加载影片…'), findsOneWidget);
        expect(find.text('沙丘 2'), findsOneWidget);

        await tester.pumpWidget(
          _harness(
            child: EvPlayerOpeningOverlay(
              snapshot: _sampleSnapshot(
                phase: PlaybackPhase.playing,
                item: nasMovie,
              ),
              uiFirstFrameLatency: const Duration(milliseconds: 1100),
              done: true,
              holdVisible: false,
            ),
          ),
        );
        expect(find.text('已就绪'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 900));
        final opacity = tester.widget<AnimatedOpacity>(
          find.byKey(const Key('ev_player_opening')),
        );
        expect(opacity.opacity, 0.0);

        // Failed state shows failure reason + working back & retry buttons
        var backTapped = false;
        var retryTapped = false;
        await tester.pumpWidget(
          _harness(
            child: EvPlayerOpeningOverlay(
              snapshot: _sampleSnapshot(
                phase: PlaybackPhase.failed,
                failure: const EmbyViewFailure('115 直连地址解析超时', retryable: true),
              ),
              uiFirstFrameLatency: null,
              done: false,
              onBack: () => backTapped = true,
              onRetry: () => retryTapped = true,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('115 直连地址解析超时'), findsOneWidget);
        await tester.tap(find.byKey(const Key('ev_player_opening_retry')));
        await tester.tap(find.byKey(const Key('ev_player_opening_back')));
        await tester.pump();
        expect(retryTapped, isTrue);
        expect(backTapped, isTrue);
      },
    );

    testWidgets('EvPlayerOpeningClip clips at 0.0 and removes clip at 1.0', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          child: const EvPlayerOpeningClip(
            origin: Rect.fromLTWH(100, 120, 320, 180),
            expandProgress: 0.0,
            child: ColoredBox(color: Colors.red),
          ),
        ),
      );
      expect(find.byType(ClipRRect), findsOneWidget);

      await tester.pumpWidget(
        _harness(
          child: const EvPlayerOpeningClip(
            origin: Rect.fromLTWH(100, 120, 320, 180),
            expandProgress: 1.0,
            child: ColoredBox(color: Colors.red),
          ),
        ),
      );
      expect(find.byType(ClipRRect), findsNothing);
    });
  });

  group('C5.2: EvPlayerScrubBar', () {
    testWidgets(
      'remote previews reject older requests during debounce and clear an image when the current chapter has none',
      (tester) async {
        final pending = <Completer<ThumbnailFrame?>>[];
        Future<ThumbnailFrame?> load(Duration _) {
          final result = Completer<ThumbnailFrame?>();
          pending.add(result);
          return result.future;
        }

        Future<void> showPreview(int seconds) => tester.pumpWidget(
          _harness(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(72),
                child: EvPlayerScrubBar(
                  position: Duration.zero,
                  duration: const Duration(minutes: 24),
                  bufferedUntil: Duration.zero,
                  previewPosition: Duration(seconds: seconds),
                  onThumbnailAt: load,
                  onSeek: (_) {},
                ),
              ),
            ),
          ),
        );

        await showPreview(10);
        pending.single.complete(ThumbnailFrame(
          image: _TestArtworkRef('current'),
          position: const Duration(seconds: 10),
        ));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ev_trick_img_player_test_current')), findsOneWidget);

        await showPreview(20);
        await tester.pump(const Duration(milliseconds: 31));
        expect(pending, hasLength(2));
        await showPreview(30);
        pending[1].complete(ThumbnailFrame(
          image: _TestArtworkRef('stale'),
          position: const Duration(seconds: 20),
        ));
        await tester.pump();
        expect(find.byKey(const ValueKey('ev_trick_img_player_test_stale')), findsNothing);

        await tester.pump(const Duration(milliseconds: 31));
        expect(pending, hasLength(3));
        pending.last.complete(null);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_player_trick_card')), findsNothing);
        expect(find.byKey(const Key('ev_player_trick_compact')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await showPreview(40);
        pending.last.complete(ThumbnailFrame(
          image: _TestArtworkRef('recovered'),
          position: const Duration(seconds: 40),
        ));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_player_trick_card')), findsOneWidget);
        await showPreview(50);
        await tester.pump(const Duration(milliseconds: 31));
        pending.last.completeError(StateError('preview unavailable'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_player_trick_card')), findsNothing);
        expect(find.byKey(const Key('ev_player_trick_compact')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'hovering and dragging invokes thumbnailAt, discards stale callbacks, shows chapter/time, and commits seek',
      (tester) async {
        final requestedPositions = <Duration>[];
        final pending = <Completer<ThumbnailFrame?>>[];
        Duration? soughtTo;
        final fixedNow = DateTime(2026, 11, 25, 21, 0);

        await tester.pumpWidget(
          _harness(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(72),
                child: EvPlayerScrubBar(
                  position: const Duration(minutes: 6),
                  duration: const Duration(minutes: 24),
                  bufferedUntil: const Duration(minutes: 14),
                  chapters: const [
                    ChapterMark(start: Duration(minutes: 2), name: '片头曲'),
                    ChapterMark(start: Duration(minutes: 8), name: '城墙夜战'),
                  ],
                  onThumbnailAt: (pos) {
                    requestedPositions.add(pos);
                    final c = Completer<ThumbnailFrame?>();
                    pending.add(c);
                    return c.future;
                  },
                  onSeek: (d) => soughtTo = d,
                  clock: () => fixedNow,
                ),
              ),
            ),
          ),
        );

        expect(find.text('6:00'), findsOneWidget);
        expect(find.text('-18:00 · 21:18 结束'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Hover at ~50% (12:00, inside chapter '城墙夜战')
        final barRect = tester.getRect(
          find.byKey(const Key('ev_player_scrub_bar')),
        );
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        await gesture.moveTo(Offset(barRect.left + barRect.width * 0.5, barRect.top + 10));
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byKey(const Key('ev_player_trick_preview')), findsOneWidget);
        // Before thumbnail arrives: compact time+chapter pill only, NO 16:9 black box!
        expect(find.byKey(const Key('ev_player_trick_compact')), findsOneWidget);
        expect(find.byKey(const Key('ev_player_trick_card')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_player_trick_preview')),
            matching: find.byType(AspectRatio),
          ),
          findsNothing,
        );
        expect(find.text('12:00'), findsOneWidget);
        expect(find.text('城墙夜战'), findsOneWidget);
        expect(requestedPositions, isNotEmpty);

        // Move again to trigger a second request and resolve them out-of-order
        await gesture.moveTo(Offset(barRect.left + barRect.width * 0.25, barRect.top + 10));
        await tester.pump(const Duration(milliseconds: 50));
        expect(pending.length, greaterThanOrEqualTo(2));

        final newestThumb = ThumbnailFrame(
          image: _TestArtworkRef('thumb_new'),
          position: const Duration(minutes: 6),
        );
        final staleThumb = ThumbnailFrame(
          image: _TestArtworkRef('thumb_stale'),
          position: const Duration(minutes: 12),
        );
        pending.last.complete(newestThumb);
        await tester.pumpAndSettle();
        pending.first.complete(staleThumb);
        await tester.pump();

        expect(find.byKey(const Key('ev_player_trick_card')), findsOneWidget);
        expect(find.byKey(const Key('ev_player_trick_compact')), findsNothing);
        expect(
          find.byKey(const ValueKey('ev_trick_img_player_test_thumb_new')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ev_trick_img_player_test_thumb_stale')),
          findsNothing,
        );

        // Tap at ~75% commits seek (~18:00)
        await tester.tapAt(
          Offset(barRect.left + barRect.width * 0.75, barRect.top + 10),
        );
        await tester.pump();
        expect(soughtTo, isNotNull);
        expect(soughtTo!.inMinutes, closeTo(18, 1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AI aurora bar preserves seek coverage gaps and shows exact lead or catchingUp copy',
      (tester) async {
        // Pure coverage gap verification
        final gappedRun = AiRun(
          generation: 1,
          state: AiRunState.generating,
          startedAt: Duration.zero,
          coverageEnd: const Duration(minutes: 9, seconds: 32),
          coverage: const [
            TimeRange(start: Duration.zero, end: Duration(minutes: 2)),
            TimeRange(
              start: Duration(minutes: 6),
              end: Duration(minutes: 9, seconds: 32),
            ),
          ],
        );
        final segments = EvPlayerScrubBar.computeAuroraSegments(
          gappedRun,
          const Duration(minutes: 6),
          const Duration(minutes: 24),
        );
        expect(segments, hasLength(2));
        expect(segments[0].$2, lessThan(segments[1].$1));

        // Widget renders aurora bar and exact lead duration tip (coverageEnd - position = 3m32s)
        await tester.pumpWidget(
          _harness(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(72),
                child: EvPlayerScrubBar(
                  position: const Duration(minutes: 6),
                  duration: const Duration(minutes: 24),
                  bufferedUntil: const Duration(minutes: 12),
                  aiRun: gappedRun,
                  flashAuroraTip: true,
                  onSeek: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const Key('ev_player_aurora')), findsOneWidget);
        expect(find.text('AI 中字已领先 3 分 32 秒'), findsOneWidget);

        // Catching up state shows catchingUp copy without fabricating lead time
        const catchingUpRun = AiRun(
          generation: 1,
          state: AiRunState.catchingUp,
          startedAt: Duration(minutes: 6),
          coverageEnd: Duration(minutes: 5, seconds: 50),
        );
        await tester.pumpWidget(
          _harness(
            mode: ThemeMode.paper,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(72),
                child: EvPlayerScrubBar(
                  position: const Duration(minutes: 6),
                  duration: const Duration(minutes: 24),
                  bufferedUntil: const Duration(minutes: 12),
                  aiRun: catchingUpRun,
                  flashAuroraTip: true,
                  onSeek: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const Key('ev_player_aurora')), findsOneWidget);
        expect(find.text('AI 中字追赶中'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('C5.3: EvPlayerControls (A4-2 single bar)', () {
    testWidgets('top-left shows logo or title fallback (fading when paused) and bottom shows episode meta only for episodes', (tester) async {
      _setViewport(tester, const Size(1440, 900));
      const series = '北斗神拳 拳王军杂兵们的挽歌';
      Future<void> show(String title, {bool logo = false, bool paused = false}) async {
        final card = MediaCard(
          id: '20806', kind: MediaKind.episode, title: title, seriesId: '20800', seriesName: series,
          seasonId: '20804', seasonNumber: 1, episodeNumber: 2, art: _sampleArt(withLogo: logo),
        );
        await tester.pumpWidget(_harness(child: EvPlayerControls(
          visible: true, panelOpen: false, pauseCardVisible: paused,
          snapshot: _sampleSnapshot(item: card, quality: const MediaQuality(
            origin: MediaOrigin.direct115, resolution: '1080p', videoRange: 'SDR', audioLabel: 'DD+ 2.0',
          )),
          onSeek: (_) {},
        )));
        await tester.pump(const Duration(milliseconds: 650));
      }

      await show('第2集');
      expect(find.byKey(const Key('ev_player_top_title')), findsOneWidget);
      expect(find.text(series), findsOneWidget);
      expect(find.byKey(const Key('ev_player_episode_meta')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('ev_player_episode_meta'))).data,
        'S1E2',
      );
      expect(find.byKey(const Key('ev_player_tech_pill')), findsNothing);
      expect(find.byKey(const Key('ev_player_prev')), findsNothing);

      await show('挽歌', logo: true);
      expect(find.byKey(const Key('ev_player_top_logo')), findsOneWidget);
      expect(find.text('S1E2 · 挽歌'), findsOneWidget);

      await show('挽歌', logo: true, paused: true);
      final brandOp = tester.widget<AnimatedOpacity>(
        find.byKey(const Key('ev_player_top_brand_opacity')),
      );
      expect(brandOp.opacity, 0.0);
    });

    for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
      for (final size in const [Size(1440, 900), Size(2560, 1440)]) {
        testWidgets(
          'renders without overflow in ${mode.name} at ${size.width.toInt()}x${size.height.toInt()} (closed & panel open)',
          (tester) async {
            _setViewport(tester, size);
            final snap = _sampleSnapshot(
              nextEpisode: _sampleEpisode(id: 'ep10', episodeNumber: 10),
              anime4k: const Anime4kSnapshot(
                supported: true,
                requested: true,
                state: Anime4kState.active,
              ),
            );
            await tester.pumpWidget(
              _harness(
                size: size,
                mode: mode,
                child: EvPlayerControls(
                  snapshot: snap,
                  visible: true,
                  panelOpen: false,
                  isAnime: true,
                  hasPeople: true,
                  forcedScrubHoverFraction: 0.45,
                  onToggleLock: () {},
                  onSeek: (_) {},
                  clock: () => DateTime(2026, 11, 25, 21, 0),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 100));
            expect(tester.takeException(), isNull);
            expect(find.byKey(const Key('ev_player_back')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_lock')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_top_logo')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_play_pause')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_next')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_info')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_episodes')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_chapters')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_cast')), findsOneWidget);
            expect(find.byKey(const Key('ev_player_a4k')), findsOneWidget);
            expect(find.text('1/3'), findsOneWidget);

            // Switch to panelOpen = true
            await tester.pumpWidget(
              _harness(
                size: size,
                mode: mode,
                child: EvPlayerControls(
                  snapshot: snap,
                  visible: true,
                  panelOpen: true,
                  activePanelTab: 'subs',
                  onSeek: (_) {},
                  clock: () => DateTime(2026, 11, 25, 21, 0),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 650));
            expect(tester.takeException(), isNull);
            final scale = EvScale.fromSize(size);
            final scrubRect = tester.getRect(
              find.byKey(const Key('ev_player_scrub_bar')),
            );
            expect(scrubRect.left, closeTo(scale.rem(2.0), 1.5));
            expect(
              scrubRect.right,
              closeTo(size.width - scale.rem(31.0), 1.5),
            );
          },
        );
      }
    }

    testWidgets(
      'all buttons use EvPlayerBarButton and fire callbacks; big-screen hides lock/volume/pip/fullscreen with zero BackdropFilter',
      (tester) async {
        _setViewport(tester, const Size(1440, 900));
        var backCalls = 0;
        var togglePlayCalls = 0;
        var muteCalls = 0;
        var nextCalls = 0;
        var infoCalls = 0;
        final panelTabs = <String>[];
        var a4kCalls = 0;
        var pipCalls = 0;
        var fullCalls = 0;
        var backdropCalls = 0;

        await tester.pumpWidget(
          _harness(
            child: EvPlayerControls(
              snapshot: _sampleSnapshot(
                nextEpisode: _sampleEpisode(id: 'ep10', episodeNumber: 10),
                anime4k: const Anime4kSnapshot(
                  supported: true,
                  requested: true,
                  state: Anime4kState.active,
                ),
              ),
              visible: true,
              panelOpen: false,
              isAnime: true,
              hasPeople: true,
              onBack: () => backCalls++,
              onTogglePlay: () => togglePlayCalls++,
              onToggleInfo: () => infoCalls++,
              onSeek: (_) {},
              onToggleMute: () => muteCalls++,
              onPlayNext: () => nextCalls++,
              onOpenPanelTab: panelTabs.add,
              onToggleAnime4k: () => a4kCalls++,
              onTogglePip: () => pipCalls++,
              onToggleFullscreen: () => fullCalls++,
              onBackdropTap: () => backdropCalls++,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.byKey(const Key('ev_player_back')));
        await tester.tap(find.byKey(const Key('ev_player_play_pause')));
        await tester.tap(find.byKey(const Key('ev_player_next')));
        await tester.tap(find.byKey(const Key('ev_player_info')));
        await tester.tap(find.byKey(const Key('ev_player_mute')));
        await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
        await tester.tap(find.byKey(const Key('ev_player_tab_audio')));
        await tester.tap(find.byKey(const Key('ev_player_a4k')));
        await tester.tap(find.byKey(const Key('ev_player_pip')));
        await tester.tap(find.byKey(const Key('ev_player_fullscreen')));
        await tester.tapAt(const Offset(720, 400));
        await tester.pump(const Duration(milliseconds: 200));

        expect(backCalls, 1);
        expect(togglePlayCalls, 1);
        expect(nextCalls, 1);
        expect(infoCalls, 1);
        expect(muteCalls, 1);
        expect(panelTabs, const ['subs', 'audio']);
        expect(a4kCalls, 1);
        expect(pipCalls, 1);
        expect(fullCalls, 1);
        expect(backdropCalls, 1);

        // Big-screen mode: zero BackdropFilter / ImageFiltered, no lock / volume / pip / fullscreen.
        _setViewport(tester, const Size(1920, 1080));
        await tester.pumpWidget(
          _harness(
            size: const Size(1920, 1080),
            child: EvScaleScope(
              sizeClass: EvSizeClass.big,
              child: EvPlayerControls(
                snapshot: _sampleSnapshot(
                  nextEpisode: _sampleEpisode(id: 'ep10', episodeNumber: 10),
                ),
                visible: true,
                panelOpen: false,
                onToggleLock: () {},
                onSeek: (_) {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byKey(const Key('ev_player_lock')), findsNothing);
        expect(find.byKey(const Key('ev_player_mute')), findsNothing);
        expect(find.byKey(const Key('ev_player_pip')), findsNothing);
        expect(find.byKey(const Key('ev_player_fullscreen')), findsNothing);
      },
    );

    testWidgets('player stays cinema chrome even in paper theme with tooltips in 名字 · 键 format', (
      tester,
    ) async {
      _setViewport(tester, const Size(1440, 900));
      await tester.pumpWidget(
        _harness(
          mode: ThemeMode.paper,
          child: EvPlayerControls(
            snapshot: _sampleSnapshot(
              anime4k: const Anime4kSnapshot(
                supported: true,
                requested: true,
                state: Anime4kState.active,
              ),
            ),
            visible: true,
            panelOpen: true,
            isAnime: true,
            activePanelTab: 'subs',
            onSeek: (_) {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final playBox = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byKey(const Key('ev_player_play_pause')),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(
        (playBox.decoration as BoxDecoration).color,
        const Color(0xFFF5F5F7),
      );

      final volFill = find.descendant(
        of: find.byKey(const Key('ev_player_volume_slider')),
        matching: find.byType(ColoredBox),
      );
      expect(tester.getSize(volFill).width, greaterThan(10));
      expect(tester.getSize(volFill).height, greaterThanOrEqualTo(4));

      final fullTip = tester.widget<Tooltip>(
        find.descendant(
          of: find.byKey(const Key('ev_player_fullscreen')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(fullTip.message, '全屏 · F');
    });

    test('章节编号一律按位置，真实名称修复乱码并翻译通用英文名', () {
      for (final raw in ['Chapter 15', '第 15 章', '15', '绗?15 绔?', ' ', null]) {
        expect(chapterLabel(raw, 1), (title: '第 2 章', numbered: true));
      }
      expect(chapterLabel(String.fromCharCodes(utf8.encode('暗夜')), 1),
          (title: '暗夜', numbered: false));
      expect(chapterLabel('Chapter 1', 0).title, '第 1 章');
      expect(chapterLabel('chapter 12', 11).title, '第 12 章');
      expect(chapterLabel('Chapter 18', 17).title, '第 18 章');
      expect(chapterLabel('Intro', 0).title, '片头');
      expect(chapterLabel('Opening Credits', 0).title, '片头');
      expect(chapterLabel('Credits', 0).title, '片尾');
      expect(chapterLabel('Ending', 0).title, '片尾');
      expect(chapterLabel('Prologue', 0).title, '序幕');
      expect(chapterLabel('Epilogue', 0).title, '尾声');
      expect(chapterLabel('Part 2', 0).title, '第 2 部分');
      expect(chapterLabel('   ', 2).title, '第 3 章');
      expect(chapterLabel(null, 0).title, '第 1 章');

      expect(chapterLabel('绗?18 绔?', 17).title, '第 18 章');
      expect(chapterLabel('绗?1 绔?', 0).title, '第 1 章');
      expect(chapterLabel('绗\uFFFD12 绔\uFFFD', 11).title, '第 12 章');
      expect(chapterLabel('绗?3 闆?', 0).title, '第 3 集');
      expect(chapterLabel('绗?2 骞?', 0).title, '第 2 幕');

      expect(chapterLabel('鐗囧ご', 0).title, '片头');
      expect(chapterLabel('鐗囧熬', 0).title, '片尾');
      expect(chapterLabel('搴忓箷', 0).title, '序幕');
      expect(chapterLabel('灏惧０', 0).title, '尾声');
      expect(chapterLabel('姝ｇ墖', 0).title, '正片');

      expect(chapterLabel('绗?未知绔?', 4).title, '第 5 章');
      expect(chapterLabel('损坏\uFFFD标题', 0).title, '第 1 章');

      expect(chapterLabel('序幕', 0).title, '序幕');
      expect(chapterLabel('片头', 0).title, '片头');
      expect(chapterLabel('片尾', 0).title, '片尾');
      expect(chapterLabel('城墙夜战', 0).title, '城墙夜战');
      expect(chapterLabel('第 3 章：密室', 0).title, '第 3 章：密室');
      expect(chapterLabel('什么是魔法？', 0).title, '什么是魔法？');
      expect(chapterLabel('什么是魔法?', 0).title, '什么是魔法?');
      expect(chapterLabel('Tokyo Rain', 0).title, 'Tokyo Rain');
      expect(chapterLabel('她是董璇?', 1).title, '她是董璇?');
      expect(chapterLabel('Really??', 1).title, 'Really??');
    });

    testWidgets('shows drawer buttons conditionally and highlights speed when non-1.0×', (tester) async {
      _setViewport(tester, const Size(1440, 900));

      for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
        final toggledTabs = <String>[];
        final speeds = <double>[];
        double rate = 1.0;

        await tester.pumpWidget(
          _harness(
            mode: mode,
            child: StatefulBuilder(
              builder: (_, update) => EvPlayerControls(
                snapshot: PlaybackSnapshot(
                  generation: 1,
                  target: const PlayTarget(itemId: 'ep9'),
                  item: _sampleEpisode(),
                  phase: PlaybackPhase.playing,
                  quality: _sampleMovie().quality,
                  playbackSpeed: rate,
                  chapters: const [
                    ChapterMark(start: Duration.zero, name: '片头'),
                  ],
                ),
                visible: true,
                panelOpen: false,
                sheetOpen: true,
                activeSheetTab: 'chapters',
                hasPeople: true,
                onSeek: (_) {},
                onToggleSheetTab: toggledTabs.add,
                onSetPlaybackSpeed: (next) {
                  speeds.add(next);
                  update(() => rate = next);
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const Key('ev_player_episodes')), findsOneWidget);
        expect(find.byKey(const Key('ev_player_chapters')), findsOneWidget);
        expect(find.byKey(const Key('ev_player_cast')), findsOneWidget);
        expect(find.byKey(const Key('ev_player_scrub_bar')), findsOneWidget);
        expect(find.byKey(const Key('ev_player_speed')), findsOneWidget);
        expect(find.text('1.0×'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ev_player_episodes')));
        await tester.tap(find.byKey(const Key('ev_player_chapters')));
        await tester.tap(find.byKey(const Key('ev_player_cast')));
        await tester.tap(find.byKey(const Key('ev_player_speed')));
        await tester.pump();
        expect(toggledTabs, ['episodes', 'chapters', 'cast']);
        expect(speeds.last, 1.25);
        expect(find.text('1.25×'), findsOneWidget);
      }
    });
  });
}
