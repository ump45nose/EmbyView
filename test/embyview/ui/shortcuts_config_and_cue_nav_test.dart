import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart' show buildStageFourTestShell;
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePreferences implements EmbyViewPreferences {
  _FakePreferences([LocalPreferences initial = const LocalPreferences()])
      : _current = initial;

  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast(sync: true);

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  @override
  Future<void> saveZone(ZonePreference value) async {}
  @override
  Future<void> removeCustomZone(String zoneId) async {}
  @override
  Future<void> reorderZones(List<String> ids) async {}
  @override
  Future<void> resetZones() async {}
  @override
  Future<bool> authorizeMediaFolder({required String embyRoot}) async => false;
  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => _current.mediaFolder;
  @override
  Future<Set<SecretKind>> configuredSecrets() async => const {};
  @override
  Future<void> setSecret(SecretKind kind, String? value) async {}

  Future<void> dispose() => _changes.close();
  @override Future<MediaFolderStatus> configureSmbMediaFolder(SmbMediaFolderConfig config, {required String username, required String password}) async => current.mediaFolder;
  @override Future<void> clearSmbMediaFolder() async {}

}

class _FakeAccounts implements EmbyViewAccounts {
  final _changes = StreamController<AccountSnapshot>.broadcast();
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast();

  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    sessionId: 'sess-1',
    current: AccountProfile(id: 'u1', serverId: 's1', displayName: 'Alice'),
    profiles: [AccountProfile(id: 'u1', serverId: 's1', displayName: 'Alice')],
  );

  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;

  @override
  Future<void> restore() async {}
  @override
  Future<void> signIn(Uri server, String username, String password) async {}
  @override
  Future<void> switchTo(String profileId, {String? password}) async {}
  @override
  Future<void> signOut() async {}
  @override
  Future<void> removeLocalAccount(String profileId) async {}
  @override
  Future<void> removeCurrentServer() async {}
  @override
  Future<Uri?> probeAndFailover({
    Duration timeout = const Duration(seconds: 5),
  }) async => null;
  @override
  Future<void> retryConnection() async {}
  @override
  Future<void> setServerAddresses(List<ServerAddressEntry> entries) async {}
  @override
  Future<void> addServerAddress(ServerAddressEntry entry) async {}
  @override
  Future<void> updateServerAddress(ServerAddressEntry entry) async {}
  @override
  Future<void> removeServerAddress(String addressId) async {}
  @override
  Future<void> reorderServerAddresses(List<String> addressIds) async {}
  @override
  Future<void> activateServerAddress(String addressId) async {}

  Future<void> dispose() async {
    await _changes.close();
    await _notices.close();
  }
}

class _FakePlaybackSession implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  @override
  Future<void> skipIntro() async {}
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}

  _FakePlaybackSession(this._snapshot);

  PlaybackSnapshot _snapshot;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  final List<Duration> seekCalls = [];
  final List<Duration> seekByCalls = [];
  int pauseCalls = 0;
  int resumeCalls = 0;
  final List<bool> muteCalls = [];

  @override
  PlaybackSnapshot get snapshot => _snapshot;

  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;

  void setPosition(Duration pos) {
    _snapshot = _copy(position: pos);
    _changes.add(_snapshot);
  }

  PlaybackSnapshot _copy({
    PlaybackPhase? phase,
    Duration? position,
    bool? muted,
  }) => PlaybackSnapshot(
    generation: _snapshot.generation,
    target: _snapshot.target,
    phase: phase ?? _snapshot.phase,
    position: position ?? _snapshot.position,
    duration: _snapshot.duration,
    bufferedUntil: _snapshot.bufferedUntil,
    volume: _snapshot.volume,
    muted: muted ?? _snapshot.muted,
    playbackSpeed: _snapshot.playbackSpeed,
    subtitleTracks: _snapshot.subtitleTracks,
    selectedSubtitleId: _snapshot.selectedSubtitleId,
    secondarySubtitleId: _snapshot.secondarySubtitleId,
    firstFrameLatency: _snapshot.firstFrameLatency,
  );

  @override
  Widget videoSurface({Key? key}) => SizedBox.expand(key: key);
  @override
  Future<void> pause() async {
    pauseCalls++;
    _snapshot = _copy(phase: PlaybackPhase.paused);
    _changes.add(_snapshot);
  }
  @override
  Future<void> resume() async {
    resumeCalls++;
    _snapshot = _copy(phase: PlaybackPhase.playing);
    _changes.add(_snapshot);
  }
  @override
  Future<void> seek(Duration position) async {
    seekCalls.add(position);
    _snapshot = _copy(position: position);
    _changes.add(_snapshot);
  }
  @override
  Future<void> seekBy(Duration delta) async {
    seekByCalls.add(delta);
    final next = _snapshot.position + delta;
    _snapshot = _copy(position: next.isNegative ? Duration.zero : next);
    _changes.add(_snapshot);
  }
  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setMuted(bool muted) async {
    muteCalls.add(muted);
    _snapshot = _copy(muted: muted);
    _changes.add(_snapshot);
  }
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
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {}
  @override
  Future<void> dismissCreditsPrompt() async {}
  @override
  Future<void> retryOpen() async {}
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override
  Future<void> close() async => _changes.close();
}

class _FakeSubtitlePanel implements SubtitlePanel {
  _FakeSubtitlePanel(this._snapshot);

  final SubtitleSnapshot _snapshot;
  final _changes = StreamController<SubtitleSnapshot>.broadcast();

  @override
  SubtitleSnapshot get snapshot => _snapshot;
  @override
  Stream<SubtitleSnapshot> get changes => _changes.stream;
  @override
  Future<List<SubtitleSearchGroup>> search(String? text) async => const [];
  @override
  Future<void> useCandidate(SubtitleCandidate candidate) async {}
  @override
  Future<void> startAi() async {}
  @override
  Future<void> cancelAi() async {}
  @override
  Future<void> translate(String trackId) async {}
  @override
  Future<void> align(String trackId) async {}
  @override
  Future<void> retrySave(String trackId) async {}
  @override
  Future<void> close() async => _changes.close();
}

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles(this.panel);
  final _FakeSubtitlePanel panel;

  @override
  SubtitlePanel bind(PlaybackSession session) => panel;
  @override
  Future<SubtitleAvailability> availability(String itemId) async =>
      const SubtitleAvailability();
  @override
  Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) =>
      throw UnimplementedError();
  @override
  Future<String> queueSeason(SeasonQuote quote) => throw UnimplementedError();
  @override
  Future<AiUsage> usage() async => const AiUsage(month: '2026-11');
  @override
  Stream<List<SeasonJob>> get jobs => const Stream.empty();
  @override
  Future<void> cancelJob(String jobId, {String? episodeId}) async {}
  @override bool get supportsLocalAsr => true;
  @override Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async => const MediaDirectoryVerification();

}

Widget _app(Widget child) => WidgetsApp(
  color: const Color(0xFF000000),
  pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (context, _, _) => builder(context),
  ),
  home: child,
);

void main() {
  group('ShortcutBindings model & MachinePreferences persistence', () {
    test('persists custom bindings, unbound actions, and resets cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final prefs = await MachinePreferences.open(store: store);
      addTearDown(prefs.close);

      expect(prefs.current.shortcuts.hasCustomizations, isFalse);
      expect(
        prefs.current.shortcuts.bindingFor(ShortcutAction.previousCue),
        ShortcutBinding.key(LogicalKeyboardKey.bracketLeft),
      );
      expect(
        prefs.current.shortcuts.bindingFor(ShortcutAction.nextCue),
        ShortcutBinding.key(LogicalKeyboardKey.bracketRight),
      );

      final custom = prefs.current.shortcuts
          .withBinding(
            ShortcutAction.previousCue,
            ShortcutBinding.key(LogicalKeyboardKey.keyJ),
          )
          .withBinding(
            ShortcutAction.nextCue,
            ShortcutBinding.key(LogicalKeyboardKey.keyN),
          )
          .withBinding(ShortcutAction.toggleMute, null);

      await prefs.update(prefs.current.copyWith(shortcuts: custom));

      final reopened = await MachinePreferences.open(store: store);
      addTearDown(reopened.close);
      expect(reopened.current.shortcuts.hasCustomizations, isTrue);
      expect(
        reopened.current.shortcuts.bindingFor(ShortcutAction.previousCue),
        ShortcutBinding.key(LogicalKeyboardKey.keyJ),
      );
      expect(
        reopened.current.shortcuts.bindingFor(ShortcutAction.nextCue),
        ShortcutBinding.key(LogicalKeyboardKey.keyN),
      );
      expect(
        reopened.current.shortcuts.bindingFor(ShortcutAction.toggleMute),
        isNull,
      );
      expect(reopened.current.shortcuts.isCustomized(ShortcutAction.toggleMute), isTrue);

      // Conflict detection across playback + learning domains, but isolated from browse
      expect(
        reopened.current.shortcuts.findConflict(
          ShortcutAction.learningLoopCue,
          ShortcutBinding.key(LogicalKeyboardKey.keyJ),
        ),
        ShortcutAction.previousCue,
      );
      expect(
        reopened.current.shortcuts.findConflict(
          ShortcutAction.openSearch,
          ShortcutBinding.key(LogicalKeyboardKey.keyJ),
        ),
        isNull,
      );
      // The list and the delete mark also work in the player.
      expect(
        const ShortcutBindings.defaults().findConflict(
          ShortcutAction.markForDeletion,
          ShortcutBinding.key(LogicalKeyboardKey.keyN),
        ),
        ShortcutAction.nextEpisode,
      );
      expect(
        const ShortcutBindings.defaults().findConflict(
          ShortcutAction.nextEpisode,
          ShortcutBinding.key(LogicalKeyboardKey.backspace, meta: true),
        ),
        ShortcutAction.markForDeletion,
      );

      // Clear conflict on replace
      final replaced = reopened.current.shortcuts.withBinding(
        ShortcutAction.learningLoopCue,
        ShortcutBinding.key(LogicalKeyboardKey.keyJ),
        clearConflicts: true,
      );
      expect(
        replaced.bindingFor(ShortcutAction.learningLoopCue),
        ShortcutBinding.key(LogicalKeyboardKey.keyJ),
      );
      expect(replaced.bindingFor(ShortcutAction.previousCue), isNull);

      // Reset all restores defaults
      expect(replaced.resetAll().hasCustomizations, isFalse);
      expect(
        replaced.resetAll().bindingFor(ShortcutAction.previousCue),
        ShortcutBinding.key(LogicalKeyboardKey.bracketLeft),
      );
    });

    test('validates reserved system and browse navigation shortcuts', () {
      expect(
        ShortcutBinding.key(LogicalKeyboardKey.keyQ, meta: true)
            .validationError(ShortcutScope.playback),
        isNotNull,
      );
      expect(
        ShortcutBinding.key(LogicalKeyboardKey.escape)
            .validationError(ShortcutScope.playback),
        isNotNull,
      );
      expect(
        ShortcutBinding.key(LogicalKeyboardKey.space)
            .validationError(ShortcutScope.browse),
        isNotNull,
      );
      expect(
        ShortcutBinding.key(LogicalKeyboardKey.space)
            .validationError(ShortcutScope.playback),
        isNull,
      );
      expect(
        ShortcutBinding.key(LogicalKeyboardKey.keyG, meta: true)
            .validationError(ShortcutScope.browse),
        isNull,
      );
    });

    test('safely ignores removed legacy shortcut keys such as learningSlowMode on JSON load', () {
      final parsed = ShortcutBindings.fromJson({
        'learningSlowMode': {'keyId': LogicalKeyboardKey.keyS.keyId},
        'unknownFutureAction': {'keyId': LogicalKeyboardKey.keyQ.keyId},
        'previousCue': {'keyId': LogicalKeyboardKey.keyJ.keyId},
      });
      expect(parsed.hasCustomizations, isTrue);
      expect(
        parsed.bindingFor(ShortcutAction.previousCue),
        ShortcutBinding.key(LogicalKeyboardKey.keyJ),
      );
      expect(parsed.overrides.length, 1);
      expect(
        ShortcutAction.values.any((a) => a.name == 'learningSlowMode'),
        isFalse,
      );
      expect(
        evShortcutGroups.expand((g) => g.items).any((i) => i.label.contains('0.75x')),
        isFalse,
      );
    });
  });

  group('EvShortcutsSettingsPane interactive configuration', () {
    testWidgets('records, detects conflicts, replaces, clears, resets, and syncs browse shortcuts', (tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        EvMenuChannel.instance.setRecordingShortcut(false);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final prefs = _FakePreferences();
      final accounts = _FakeAccounts();
      addTearDown(() async {
        await prefs.dispose();
        await accounts.dispose();
      });
      final services = EmbyViewServices(
        accounts: accounts,
        preferences: prefs,
        sessionId: 'sess-1',
      );

      await tester.pumpWidget(
        _app(
          buildStageFourTestShell(
            services: services,
            initialSettings: EvSettingsSection.shortcuts,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Click previousCue binding to enter recording mode
      await tester.ensureVisible(find.byKey(const Key('ev_shortcut_bind_previousCue')));
      await tester.tap(find.byKey(const Key('ev_shortcut_bind_previousCue')));
      await tester.pump();
      expect(find.byKey(const Key('ev_shortcut_recording_previousCue')), findsOneWidget);
      expect(EvMenuChannel.instance.isRecordingShortcut, isTrue);

      // Esc cancels recording WITHOUT closing Settings page
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('ev_shortcut_recording_previousCue')), findsNothing);
      expect(find.byKey(const Key('ev_settings_shortcuts_pane')), findsOneWidget);
      expect(EvMenuChannel.instance.isRecordingShortcut, isFalse);

      // 2. Re-enter recording for previousCue and press 'J' (unused) -> saves immediately
      await tester.tap(find.byKey(const Key('ev_shortcut_bind_previousCue')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.pump();
      expect(
        prefs.current.shortcuts.bindingFor(ShortcutAction.previousCue),
        ShortcutBinding.key(LogicalKeyboardKey.keyJ),
      );
      expect(find.byKey(const Key('ev_shortcut_reset_previousCue')), findsOneWidget);

      // 3. Re-enter recording for nextCue and press 'J' -> shows conflict banner, then replace clears previousCue
      await tester.ensureVisible(find.byKey(const Key('ev_shortcut_bind_nextCue')));
      await tester.tap(find.byKey(const Key('ev_shortcut_bind_nextCue')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.pump();
      expect(find.byKey(const Key('ev_shortcut_conflict_nextCue')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_shortcut_conflict_replace_nextCue')));
      await tester.pump();
      expect(
        prefs.current.shortcuts.bindingFor(ShortcutAction.nextCue),
        ShortcutBinding.key(LogicalKeyboardKey.keyJ),
      );
      expect(prefs.current.shortcuts.bindingFor(ShortcutAction.previousCue), isNull);

      // 4. Rebind browse openSearch to ⌘G (recording blocks global ⌘K / ⌘F)
      await tester.ensureVisible(find.byKey(const Key('ev_shortcut_bind_openSearch')));
      await tester.tap(find.byKey(const Key('ev_shortcut_bind_openSearch')));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(
        prefs.current.shortcuts.bindingFor(ShortcutAction.openSearch),
        ShortcutBinding.key(LogicalKeyboardKey.keyG, meta: true),
      );

      // Pressing ⌘G now opens Search!
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_search_input')), findsOneWidget);

      // Esc pops Search back to Settings -> Shortcuts, then reset all restores defaults
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('ev_shortcuts_reset_all')));
      await tester.tap(find.byKey(const Key('ev_shortcuts_reset_all')));
      await tester.pump();
      expect(prefs.current.shortcuts.hasCustomizations, isFalse);
    });
  });

  group('Player previous / next sentence navigation & custom shortcuts', () {
    final sampleCues = [
      const SubtitleCue(
        id: 'c0',
        start: Duration(seconds: 10),
        end: Duration(seconds: 13),
        text: 'First sentence.',
      ),
      const SubtitleCue(
        id: 'c1',
        start: Duration(seconds: 15),
        end: Duration(seconds: 18),
        text: 'Second sentence.',
      ),
      const SubtitleCue(
        id: 'c2',
        start: Duration(seconds: 22),
        end: Duration(seconds: 25),
        text: 'Third sentence.',
      ),
    ];

    testWidgets('works in normal playback mode (learning mode OFF) with smart prev/next sentence logic', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final session = _FakePlaybackSession(
        const PlaybackSnapshot(
          generation: 1,
          target: PlayTarget(itemId: 'm1'),
          phase: PlaybackPhase.playing,
          position: Duration(seconds: 17), // 2.0s into c1 (15s..18s)
          duration: Duration(minutes: 60),
          selectedSubtitleId: '1:1',
          subtitleTracks: [
            PlaybackTrack(
              id: '1:1',
              name: 'English',
              language: 'en',
              source: PlaybackTrackSource.embyExternal,
            ),
          ],
          firstFrameLatency: Duration(milliseconds: 20),
        ),
      );
      final subPanel = _FakeSubtitlePanel(
        SubtitleSnapshot(
          generation: 1,
          selectedTrackId: '1:1',
          cues: sampleCues,
        ),
      );

      await tester.pumpWidget(
        _app(
          EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(
              session: session,
              subtitles: _FakeSubtitles(subPanel),
              initialLearningEnabled: false,
            ),
          ),
        ),
      );
      await tester.pump();
      // English subtitles auto-enter learning mode; show bar to verify inline learning tools, then exit by hand.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.byKey(const Key('ev_learn_osd_autopause')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pump();
      expect(find.byKey(const Key('ev_learn_osd_autopause')), findsNothing);

      // 1. Inside c1 at 17s (>1.2s from start 15s) -> '[' replays c1 from 15s
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.pump();
      expect(session.seekCalls.last, const Duration(seconds: 15));
      expect(find.textContaining('重播本句'), findsOneWidget);

      // 2. Now at 15s (0s into c1 <= 1.2s) -> '[' jumps back to c0 (10s)
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.pump();
      expect(session.seekCalls.last, const Duration(seconds: 10));
      expect(find.textContaining('上一句'), findsOneWidget);

      // 3. In silent gap AFTER c1 ended (at 19s, before c2 at 22s) -> '[' goes back to c1 (15s), not c0!
      session.setPosition(const Duration(seconds: 19));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.pump();
      expect(session.seekCalls.last, const Duration(seconds: 15));

      // 4. ']' jumps forward to next sentence c2 (22s)
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.pump();
      expect(session.seekCalls.last, const Duration(seconds: 22));
      expect(find.textContaining('下一句'), findsOneWidget);

      // 5. At last sentence c2 -> ']' shows boundary toast and does NOT seek
      final seeksBeforeBoundary = session.seekCalls.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.pump();
      expect(session.seekCalls.length, seeksBeforeBoundary);
      expect(find.text('已经是最后一句'), findsOneWidget);

      // 6. Menu actions also invoke previousCue / nextCue
      expect(
        EvPlayer.activePlayerActions?.dispatch(EvMenuAction.previousCue),
        isTrue,
      );
      await tester.pump();
      expect(session.seekCalls.last, const Duration(seconds: 15));

      await session.close();
      await subPanel.close();
    });

    testWidgets('honors custom player shortcuts and stops old defaults from firing', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final customShortcuts = const ShortcutBindings.defaults()
          .withBinding(
            ShortcutAction.previousCue,
            ShortcutBinding.key(LogicalKeyboardKey.keyZ),
          )
          .withBinding(
            ShortcutAction.nextCue,
            ShortcutBinding.key(LogicalKeyboardKey.keyX),
          )
          .withBinding(
            ShortcutAction.toggleMute,
            ShortcutBinding.key(LogicalKeyboardKey.keyU),
          );

      final session = _FakePlaybackSession(
        const PlaybackSnapshot(
          generation: 1,
          target: PlayTarget(itemId: 'm1'),
          phase: PlaybackPhase.playing,
          position: Duration(seconds: 15),
          duration: Duration(minutes: 60),
          selectedSubtitleId: '1:1',
          firstFrameLatency: Duration(milliseconds: 20),
        ),
      );
      final subPanel = _FakeSubtitlePanel(
        SubtitleSnapshot(
          generation: 1,
          selectedTrackId: '1:1',
          cues: sampleCues,
        ),
      );

      await tester.pumpWidget(
        _app(
          EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerPage(
              session: session,
              subtitles: _FakeSubtitles(subPanel),
              preferences: () => LocalPreferences(shortcuts: customShortcuts),
            ),
          ),
        ),
      );
      await tester.pump();

      // Old defaults '[' / ']' / 'M' do nothing now
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(session.seekCalls, isEmpty);
      expect(session.muteCalls, isEmpty);

      // Custom keys 'Z' (prev), 'X' (next), 'U' (mute) work!
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.pump();
      expect(session.seekCalls, [const Duration(seconds: 10)]);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      expect(session.seekCalls.last, const Duration(seconds: 15));

      await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
      await tester.pump();
      expect(session.muteCalls, [true]);

      await session.close();
      await subPanel.close();
    });
  });
}
