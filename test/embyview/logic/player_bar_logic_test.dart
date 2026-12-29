import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';

class _Session extends Fake implements PlaybackSession {
  var value = const PlaybackSnapshot(
    generation: 1,
    target: PlayTarget(itemId: 'e1'),
    phase: PlaybackPhase.playing,
    position: Duration(seconds: 50),
    duration: Duration(seconds: 100),
  );
  final events = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  final seeks = <Duration>[];
  int pauses = 0, resumes = 0, nexts = 0;
  @override
  PlaybackSnapshot get snapshot => value;
  @override
  Stream<PlaybackSnapshot> get changes => events.stream;
  @override
  Future<void> seek(Duration value) async {
    seeks.add(value);
  }

  @override
  Future<void> pause() async {
    pauses++;
    update(PlaybackPhase.paused);
  }

  @override
  Future<void> resume() async {
    resumes++;
    update(PlaybackPhase.playing);
  }

  @override
  Future<void> playNext({bool finishCurrent = false}) async {
    nexts++;
  }

  void update(PlaybackPhase phase, {String id = 'e1'}) {
    value = PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(itemId: id),
      phase: phase,
      position: const Duration(seconds: 50),
      duration: const Duration(seconds: 100),
    );
    events.add(value);
  }
}

PlayerBarButtons table({
  bool canSelectEpisodes = true,
  bool next = true,
  bool chapters = true,
  bool people = true,
  bool anime = true,
  bool available = true,
  bool learning = false,
  PlayerBarSize size = PlayerBarSize.large,
}) => playerBarButtons(
  canSelectEpisodes: canSelectEpisodes,
  hasNextItem: next,
  hasChapters: chapters,
  hasPeople: people,
  isAnime: anime,
  anime4kAvailable: available,
  size: size,
  learningMode: learning,
);

void main() {
  test('movie queues show next without episode selection on every screen', () {
    for (final size in PlayerBarSize.values) {
      for (final next in [false, true]) {
        final ids = table(canSelectEpisodes: false, next: next, size: size)
            .left.map((b) => b.id);
        expect(ids, isNot(contains(PlayerBarButtonId.episodes)));
        expect(ids.contains(PlayerBarButtonId.nextEpisode), next);
      }
    }
  });

  test('A3-2c phone button table removes only four controls and retains PiP', () {
    for (final learning in [false, true]) {
      final desktop = table(size: PlayerBarSize.desktop, learning: learning);
      final phone = table(size: PlayerBarSize.phone, learning: learning);
      const removed = {
        PlayerBarButtonId.playPause,
        PlayerBarButtonId.information,
        PlayerBarButtonId.volume,
        PlayerBarButtonId.fullscreen,
      };
      for (final expanded in [false, true]) {
        expect(phone.visible(expanded: expanded).map((b) => b.id),
          desktop.visible(expanded: expanded).map((b) => b.id)
              .where((id) => !removed.contains(id)));
      }
      expect(phone.right.map((b) => b.id), contains(PlayerBarButtonId.pictureInPicture));
      expect(table(size: PlayerBarSize.large).right.map((b) => b.id),
          isNot(contains(PlayerBarButtonId.pictureInPicture)));
    }
    expect(playerBarButtons(
      canSelectEpisodes: false, hasNextItem: false, hasChapters: false,
      hasPeople: false, isAnime: false, anime4kAvailable: false,
      size: PlayerBarSize.phone, learningMode: false,
      pictureInPictureSupported: false,
    ).right.map((b) => b.id), isNot(contains(PlayerBarButtonId.pictureInPicture)));
  });

  for (final size in PlayerBarSize.values) {
    test('A3-2c $size side panel hides phone/large bar and restores focus', () async {
      final session = _Session();
      final logic = PlayerBarLogic(session: session, buttons: table(size: size),
        size: size, onButton: (_) {}, onExit: () {});
      logic.show();
      logic.openOverlay(PlayerBarOverlay.sidePanel);
      expect(logic.state.visible, size == PlayerBarSize.desktop);
      await logic.closeOverlay();
      expect(logic.state.focus, PlayerBarFocus.progress);
      await logic.dispose();
      await session.events.close();
    });
  }

  test(
    'button order, availability and interaction types match both size profiles',
    () {
      final movie = table(
        canSelectEpisodes: false,
        chapters: false,
        people: false,
        anime: false,
        size: PlayerBarSize.desktop,
      );
      expect(movie.left.map((b) => b.id), [
        PlayerBarButtonId.playPause,
        PlayerBarButtonId.nextEpisode,
        PlayerBarButtonId.information,
        PlayerBarButtonId.learning,
      ]);
      expect(movie.right.map((b) => b.id), [
        PlayerBarButtonId.speed,
        PlayerBarButtonId.subtitles,
        PlayerBarButtonId.audio,
        PlayerBarButtonId.volume,
        PlayerBarButtonId.pictureInPicture,
        PlayerBarButtonId.fullscreen,
      ]);
      final tv = table();
      expect(tv.left.map((b) => b.id), [
        PlayerBarButtonId.playPause,
        PlayerBarButtonId.nextEpisode,
        PlayerBarButtonId.information,
        PlayerBarButtonId.episodes,
        PlayerBarButtonId.chapters,
        PlayerBarButtonId.people,
        PlayerBarButtonId.learning,
      ]);
      expect(tv.right.map((b) => b.id), [
        PlayerBarButtonId.anime4k,
        PlayerBarButtonId.speed,
        PlayerBarButtonId.subtitles,
        PlayerBarButtonId.audio,
      ]);
      expect(
        tv.left
            .where((b) => b.kind == PlayerBarButtonKind.drawer)
            .map((b) => b.id),
        [
          PlayerBarButtonId.episodes,
          PlayerBarButtonId.chapters,
          PlayerBarButtonId.people,
        ],
      );
      expect(
        tv
            .visible()
            .where((b) => b.kind == PlayerBarButtonKind.popup)
            .map((b) => b.id),
        [
          PlayerBarButtonId.learning,
          PlayerBarButtonId.speed,
          PlayerBarButtonId.subtitles,
          PlayerBarButtonId.audio,
        ],
      );
      expect(
        table(next: false, available: false).visible().map((b) => b.id),
        isNot(
          anyOf(
            contains(PlayerBarButtonId.nextEpisode),
            contains(PlayerBarButtonId.anime4k),
          ),
        ),
      );
    },
  );

  test('learning folds drawers inline and right group has no text', () {
    final t = table(learning: true);
    expect(t.left.map((b) => b.id), contains(PlayerBarButtonId.more));
    expect(
      t.visible().map((b) => b.id),
      isNot(contains(PlayerBarButtonId.episodes)),
    );
    expect(
      t.visible(expanded: true).map((b) => b.id),
      containsAllInOrder([
        PlayerBarButtonId.information,
        PlayerBarButtonId.episodes,
        PlayerBarButtonId.chapters,
        PlayerBarButtonId.people,
        PlayerBarButtonId.learning,
      ]),
    );
    expect(t.right.every((b) => !b.showLabel), isTrue);
    expect(
      table(
        canSelectEpisodes: false,
        chapters: false,
        people: false,
        learning: true,
      ).left.map((b) => b.id),
      isNot(contains(PlayerBarButtonId.more)),
    );
  });

  late _Session session;
  late PlayerBarLogic logic;
  late List<PlayerBarButtonId> activated;
  late List<PlayerBarOverlay> closed;
  int exited = 0;
  setUp(() {
    session = _Session();
    activated = [];
    closed = [];
    exited = 0;
    logic = PlayerBarLogic(
      session: session,
      buttons: table(),
      onButton: (b) => activated.add(b.id),
      onCloseOverlay: closed.add,
      onExit: () {
        exited++;
      },
    );
  });
  tearDown(() async {
    await logic.dispose();
    await session.events.close();
  });

  test('hidden arrows accumulate repeats and commit once on release, clamp both ends', () async {
    await logic.keyDown(PlayerBarKey.up);
    expect(logic.state.visible, isFalse);
    for (var i = 0; i < 7; i++) {
      await logic.keyDown(PlayerBarKey.right);
    }
    expect(logic.state.visible, isFalse);
    expect(logic.state.previewPosition, const Duration(seconds: 100));
    expect(session.seeks, isEmpty);
    await logic.keyUp(PlayerBarKey.right);
    await logic.keyUp(PlayerBarKey.right);
    expect(session.seeks, [const Duration(seconds: 100)]);
    expect(logic.state.previewPosition, isNull);
    for (var i = 0; i < 7; i++) {
      await logic.keyDown(PlayerBarKey.left);
    }
    await logic.keyUp(PlayerBarKey.left);
    expect(session.seeks.last, Duration.zero);
  });

  test('OK/down reveals progress, progress OK toggles, row navigates and activates', () async {
    await logic.keyDown(PlayerBarKey.ok);
    expect(logic.state.focus, PlayerBarFocus.progress);
    expect(session.pauses, 0);
    await logic.keyDown(PlayerBarKey.ok);
    expect(session.pauses, 1);
    await logic.keyDown(PlayerBarKey.ok);
    expect(session.resumes, 1);
    await logic.keyDown(PlayerBarKey.left);
    await logic.keyUp(PlayerBarKey.left);
    expect(session.seeks, [const Duration(seconds: 40)]);
    await logic.keyDown(PlayerBarKey.down);
    expect(logic.state.focus, PlayerBarFocus.buttons);
    await logic.keyDown(PlayerBarKey.left);
    expect(logic.state.buttonIndex, 0);
    await logic.keyDown(PlayerBarKey.right);
    await logic.keyDown(PlayerBarKey.down);
    expect(logic.state.buttonIndex, 1);
    await logic.keyDown(PlayerBarKey.ok);
    expect(session.nexts, 1);
    for (var i = 0; i < 40; i++) {
      await logic.keyDown(PlayerBarKey.right);
    }
    expect(logic.state.buttonIndex, logic.buttons.length - 1);
    await logic.keyDown(PlayerBarKey.ok);
    expect(activated, [PlayerBarButtonId.audio]);
    await logic.keyDown(PlayerBarKey.back);
    await logic.keyDown(PlayerBarKey.up);
    expect(logic.state.focus, PlayerBarFocus.progress);
  });

  test('all open surface kinds fence direction/OK, space always toggles, back unwinds', () async {
    await logic.keyDown(PlayerBarKey.down);
    for (final overlay in PlayerBarOverlay.values) {
      logic.openOverlay(overlay);
    }
    for (final key in [
      PlayerBarKey.left,
      PlayerBarKey.right,
      PlayerBarKey.up,
      PlayerBarKey.down,
      PlayerBarKey.ok,
    ]) {
      expect(await logic.keyDown(key), isFalse);
    }
    await logic.keyUp(PlayerBarKey.right);
    expect(session.seeks, isEmpty);
    await logic.keyDown(PlayerBarKey.space);
    expect(session.pauses, 1);
    for (var i = 0; i < PlayerBarOverlay.values.length; i++) {
      await logic.keyDown(PlayerBarKey.back);
    }
    expect(closed, PlayerBarOverlay.values.reversed);
    expect(logic.state.visible, isTrue);
    await logic.keyDown(PlayerBarKey.back);
    expect(logic.state.visible, isFalse);
    expect(exited, 0);
    await logic.keyDown(PlayerBarKey.back);
    expect(exited, 1);
  });

  test('information pauses, popup and drawer publish state and restore button focus', () async {
    await logic.activateButton(2);
    expect(session.pauses, 1);
    expect(logic.state.overlay, PlayerBarOverlay.information);
    expect(activated, [PlayerBarButtonId.information]);
    await logic.closeOverlay();
    expect(logic.state.buttonIndex, 2);
    await logic.activateButton(3);
    expect(logic.state.overlay, PlayerBarOverlay.drawer);
    await logic.closeOverlay();
    final learning = logic.buttons.indexWhere(
      (b) => b.id == PlayerBarButtonId.learning,
    );
    await logic.activateButton(learning);
    expect(logic.state.overlay, PlayerBarOverlay.popup);
  });

  test('learning more expands in place; capability update preserves button identity', () async {
    logic.updateButtons(table(learning: true));
    final more = logic.buttons.indexWhere(
      (b) => b.id == PlayerBarButtonId.more,
    );
    await logic.activateButton(more);
    expect(logic.state.moreExpanded, isTrue);
    expect(
      logic.buttons[logic.state.buttonIndex].id,
      PlayerBarButtonId.episodes,
    );
    logic.updateButtons(table(learning: true, next: false));
    expect(
      logic.buttons[logic.state.buttonIndex].id,
      PlayerBarButtonId.episodes,
    );
  });

  test('playing hides after idle, paused/open/holding does not; position updates do not extend timer', () {
    fakeAsync((clock) {
      logic.show();
      clock.elapse(const Duration(seconds: 2));
      session.update(PlaybackPhase.playing);
      clock.elapse(const Duration(seconds: 1));
      expect(logic.state.visible, isFalse);
      session.update(PlaybackPhase.paused);
      logic.show();
      clock.elapse(const Duration(seconds: 30));
      expect(logic.state.visible, isTrue);
      session.update(PlaybackPhase.playing);
      logic.openOverlay(PlayerBarOverlay.popup);
      clock.elapse(const Duration(seconds: 30));
      expect(logic.state.visible, isTrue);
      logic.closeOverlay();
      logic.keyDown(PlayerBarKey.right);
      clock.elapse(const Duration(seconds: 30));
      expect(logic.state.visible, isTrue);
      logic.keyUp(PlayerBarKey.right);
      clock.elapse(const Duration(seconds: 3));
      expect(logic.state.visible, isFalse);
    });
  });

  test('desktop mouse reveals, hidden up/left/right do not reveal bar, item changes discard pending gestures and overlays', () async {
    await logic.dispose();
    logic = PlayerBarLogic(
      session: session,
      buttons: table(),
      size: PlayerBarSize.desktop,
      onButton: (b) {},
      onExit: () {},
    );
    // F1: hidden bar on desktop behaves identically to large for keys.
    expect(await logic.keyDown(PlayerBarKey.up), isFalse);
    expect(logic.state.visible, isFalse);
    expect(await logic.keyDown(PlayerBarKey.other), isFalse);
    expect(logic.state.visible, isFalse);
    expect(await logic.keyDown(PlayerBarKey.right), isTrue);
    expect(logic.state.visible, isFalse);
    expect(logic.state.previewPosition, const Duration(seconds: 60));
    await logic.keyUp(PlayerBarKey.right);
    expect(logic.state.visible, isFalse);
    expect(session.seeks, [const Duration(seconds: 60)]);
    expect(await logic.keyDown(PlayerBarKey.left), isTrue);
    expect(logic.state.visible, isFalse);
    await logic.keyUp(PlayerBarKey.left);
    expect(logic.state.visible, isFalse);
    session.seeks.clear();

    // Mouse move reveals bar on desktop; OK/down also reveal.
    logic.mouseMoved();
    expect(logic.state.focus, PlayerBarFocus.progress);
    await logic.keyDown(PlayerBarKey.back);
    expect(logic.state.visible, isFalse);
    await logic.keyDown(PlayerBarKey.down);
    expect(logic.state.focus, PlayerBarFocus.progress);
    await logic.keyDown(PlayerBarKey.right);
    session.update(PlaybackPhase.playing, id: 'e2');
    await logic.keyUp(PlayerBarKey.right);
    expect(session.seeks, isEmpty);
    expect(logic.state.visible, isFalse);
    logic.openOverlay(PlayerBarOverlay.drawer);
    session.update(PlaybackPhase.playing, id: 'e3');
    expect(logic.state.hasOpenThing, isFalse);
  });

  test('delete shows only with permission, and never on phones or while learning', () {
    bool shown(PlayerBarSize size, {bool canDelete = true, bool learning = false}) {
      final bar = playerBarButtons(
        canSelectEpisodes: false, hasNextItem: false, hasChapters: false,
        hasPeople: false, isAnime: false, anime4kAvailable: false,
        size: size, learningMode: learning, canDelete: canDelete,
      );
      return [...bar.left, ...bar.right].any((b) => b.id == PlayerBarButtonId.delete);
    }

    expect(shown(PlayerBarSize.desktop), isTrue);
    expect(shown(PlayerBarSize.large), isTrue);
    expect(shown(PlayerBarSize.phone), isFalse);
    expect(shown(PlayerBarSize.desktop, canDelete: false), isFalse);
    expect(shown(PlayerBarSize.desktop, learning: true), isFalse);
  });

  test('F9: pictureInPicture button omitted when pictureInPictureSupported is false', () {
    final supported = playerBarButtons(
      canSelectEpisodes: false,
      hasNextItem: false,
      hasChapters: false,
      hasPeople: false,
      isAnime: false,
      anime4kAvailable: false,
      size: PlayerBarSize.desktop,
      learningMode: false,
      pictureInPictureSupported: true,
    );
    final unsupported = playerBarButtons(
      canSelectEpisodes: false,
      hasNextItem: false,
      hasChapters: false,
      hasPeople: false,
      isAnime: false,
      anime4kAvailable: false,
      size: PlayerBarSize.desktop,
      learningMode: false,
      pictureInPictureSupported: false,
    );
    expect(
      supported.right.map((b) => b.id),
      contains(PlayerBarButtonId.pictureInPicture),
    );
    expect(
      unsupported.right.map((b) => b.id),
      isNot(contains(PlayerBarButtonId.pictureInPicture)),
    );
  });

  test('loading uses selected version quality, UHD crop rule, exclusive HDR logo and Atmos', () {
    expect(
      loadingSpecBadges(
        const MediaVersion(
          id: 'v',
          name: 'v',
          resolution: '1080p',
          width: 3840,
          height: 1600,
          videoRange: '杜比视界',
          audioLabel: 'TrueHD 全景声 7.1',
        ),
      ),
      [
        MediaSpecBadge.uhd4k,
        MediaSpecBadge.dolbyVision,
        MediaSpecBadge.dolbyAtmos,
      ],
    );
    expect(
      loadingSpecBadges(
        const MediaVersion(
          id: 'v2',
          name: 'v2',
          resolution: '4K',
          videoRange: 'HDR10+',
        ),
      ),
      [MediaSpecBadge.uhd4k, MediaSpecBadge.hdr10Plus],
    );
    expect(
      loadingSpecBadges(
        const MediaVersion(
          id: 'v3',
          name: 'v3',
          resolution: '1080p',
          videoRange: 'HDR10',
        ),
      ),
      [MediaSpecBadge.hdr],
    );
    expect(
      loadingSpecBadges(
        const MediaVersion(
          id: 'v4',
          name: 'v4',
          resolution: '1080p',
          videoRange: 'SDR',
          audioLabel: 'AAC 2.0',
        ),
      ),
      isEmpty,
    );
  });

  test('playbackSpecBadges yields identical sequence for loading and info card when Atmos is only on version', () {
    const version = MediaVersion(
      id: 'src-4k',
      name: '4K DoVi',
      resolution: '4K',
      width: 3840,
      height: 1600,
      videoRange: 'Dolby Vision',
      audioLabel: 'TrueHD 7.1',
      streams: [
        MediaStreamDetail(
          type: MediaStreamType.audio,
          index: 1,
          codec: 'truehd',
          profile: 'Dolby TrueHD + Atmos',
          channelLayout: '7.1',
          isDefault: true,
        ),
      ],
    );
    const detail = MediaDetail(
      card: MediaCard(
        id: 'm1',
        kind: MediaKind.movie,
        title: 'Spider-Man',
        quality: MediaQuality(
          resolution: '4K',
          videoRange: 'DOVI',
          audioLabel: '7.1',
        ),
      ),
      versions: [version],
    );
    final snap = PlaybackSnapshot(
      generation: 1,
      target: const PlayTarget(itemId: 'm1', mediaSourceId: 'src-4k'),
      item: detail.card,
      phase: PlaybackPhase.paused,
      quality: const MediaQuality(
        resolution: '4K',
        videoRange: 'DOVI',
        audioLabel: '7.1',
      ),
    );

    final forLoading = playbackSpecBadges(snapshot: snap, version: version);
    final forInfoCard = playbackSpecBadges(snapshot: snap, detail: detail);
    expect(forLoading, [
      MediaSpecBadge.uhd4k,
      MediaSpecBadge.dolbyVision,
      MediaSpecBadge.dolbyAtmos,
    ]);
    expect(forInfoCard, equals(forLoading));
  });

  test('playbackSpecBadges never leaks 4K from card quality when a 1080p version is selected', () {
    const v4k = MediaVersion(
      id: 'src-4k',
      name: '4K',
      resolution: '4K',
      videoRange: 'Dolby Vision',
      audioLabel: 'TrueHD Atmos 7.1',
    );
    const v1080 = MediaVersion(
      id: 'src-1080',
      name: '1080p',
      resolution: '1080p',
      videoRange: 'SDR',
      audioLabel: 'AAC 2.0',
    );
    const detail = MediaDetail(
      card: MediaCard(
        id: 'm2',
        kind: MediaKind.movie,
        title: 'Dual Version',
        quality: MediaQuality(
          resolution: '4K',
          videoRange: 'Dolby Vision',
          audioLabel: 'Atmos',
        ),
      ),
      versions: [v4k, v1080],
    );
    final snap = PlaybackSnapshot(
      generation: 1,
      target: const PlayTarget(itemId: 'm2', mediaSourceId: 'src-1080'),
      item: detail.card,
      phase: PlaybackPhase.playing,
      quality: const MediaQuality(
        resolution: '1080p',
        videoRange: 'SDR',
        audioLabel: '2.0',
      ),
    );

    expect(playbackSpecBadges(snapshot: snap, version: v1080), isEmpty);
    expect(playbackSpecBadges(snapshot: snap, detail: detail), isEmpty);
  });
}
