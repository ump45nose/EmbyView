import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

import 'tv_test_helpers.dart';

class _SpySubtitlePanel extends FakeTvSubtitlePanel {
  _SpySubtitlePanel(
    super.initial, {
    this.searchGroups = const [],
    this.searchError,
  });

  List<SubtitleSearchGroup> searchGroups;
  Object? searchError;
  Object? translateError;
  Completer<List<SubtitleSearchGroup>>? pendingSearch;
  Future<void> Function(SubtitleCandidate candidate)? onUseCandidate;

  final List<String?> searchQueries = [];
  final List<String> translatedTrackIds = [];
  final List<String> retriedTrackIds = [];
  final List<SubtitleCandidate> usedCandidates = [];
  int cancelAiCalls = 0;

  @override
  Future<List<SubtitleSearchGroup>> search(String? text) async {
    searchQueries.add(text);
    if (pendingSearch != null) return pendingSearch!.future;
    if (searchError != null) throw searchError!;
    return searchGroups;
  }

  @override
  Future<void> useCandidate(SubtitleCandidate candidate) async {
    usedCandidates.add(candidate);
    if (onUseCandidate != null) await onUseCandidate!(candidate);
  }

  @override
  Future<void> translate(String trackId) async {
    translatedTrackIds.add(trackId);
    if (translateError != null) throw translateError!;
  }

  @override
  Future<void> cancelAi() async {
    cancelAiCalls++;
  }

  @override
  Future<void> retrySave(String trackId) async {
    retriedTrackIds.add(trackId);
  }
}

class _CaptureEchoPlaybackSession extends FakeTvPlaybackSession {
  _CaptureEchoPlaybackSession(super.snapshot);

  @override
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {
    await super.setLearningCapture(enabled: enabled, hideNative: hideNative);
    final cur = snapshot;
    emit(
      PlaybackSnapshot(
        generation: cur.generation,
        target: cur.target,
        item: cur.item,
        phase: cur.phase,
        firstFrameLatency: cur.firstFrameLatency,
        position: cur.position,
        duration: cur.duration,
        bufferedUntil: cur.bufferedUntil,
        mediaSourceId: cur.mediaSourceId,
        quality: cur.quality,
        chapters: cur.chapters,
        audioTracks: cur.audioTracks,
        subtitleTracks: cur.subtitleTracks,
        selectedAudioId: cur.selectedAudioId,
        selectedSubtitleId: cur.selectedSubtitleId,
        secondarySubtitleId: cur.secondarySubtitleId,
        subtitleOverlayId: cur.subtitleOverlayId,
        nativeSubtitlesSuppressed: hideNative,
        liveNativeSubtitle: cur.liveNativeSubtitle,
        playbackSpeed: cur.playbackSpeed,
        stats: cur.stats,
        previousEpisode: cur.previousEpisode,
        nextEpisode: cur.nextEpisode,
        creditsPrompt: cur.creditsPrompt,
        creditsStart: cur.creditsStart,
        introRange: cur.introRange,
        audioOutput: cur.audioOutput,
        failure: cur.failure,
      ),
    );
  }
}

PlaybackSnapshot _panelSnapshot({
  int? generation,
  String? itemId,
  List<PlaybackTrack>? subtitleTracks,
  String? selectedSubtitleId = 'sub_zh',
  String? secondarySubtitleId,
  PlaybackPhase phase = PlaybackPhase.playing,
  Duration position = const Duration(minutes: 10),
  Duration duration = const Duration(minutes: 45),
  int? downloadSpeedBytesPerSec,
  LiveNativeSubtitleCue? liveNativeSubtitle,
  bool nativeSubtitlesSuppressed = false,
}) {
  final base = sampleTvEpisodeSnapshot(
    phase: phase,
    position: position,
    duration: duration,
  );
  final target = itemId == null
      ? base.target
      : PlayTarget(
          itemId: itemId,
          seriesId: base.target.seriesId,
          seasonId: base.target.seasonId,
          episodeNumber: base.target.episodeNumber,
        );
  return PlaybackSnapshot(
    generation: generation ?? base.generation,
    target: target,
    item: base.item,
    phase: phase,
    position: position,
    duration: duration,
    bufferedUntil: base.bufferedUntil,
    downloadSpeedBytesPerSec: downloadSpeedBytesPerSec,
    quality: base.quality,
    chapters: base.chapters,
    audioTracks: base.audioTracks,
    subtitleTracks:
        subtitleTracks ??
        const [
          PlaybackTrack(
            id: 'sub_zh',
            name: '中文（简体）',
            language: 'chi',
            source: PlaybackTrackSource.embedded,
            format: 'srt',
            supportsSecondarySubtitle: true,
          ),
          PlaybackTrack(
            id: 'sub_nas_ass',
            name: '中英双语',
            language: 'chi',
            source: PlaybackTrackSource.nas,
            format: 'ass',
            supportsSecondarySubtitle: false,
          ),
          PlaybackTrack(
            id: 'sub_en_srt',
            name: '英语',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'srt',
            qualifiers: ['SDH'],
            supportsSecondarySubtitle: true,
          ),
          PlaybackTrack(
            id: 'sub_en_pgs',
            name: '英语 PGS',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'pgs',
            supportsSecondarySubtitle: false,
          ),
        ],
    selectedAudioId: base.selectedAudioId,
    selectedSubtitleId: selectedSubtitleId,
    secondarySubtitleId: secondarySubtitleId,
    nativeSubtitlesSuppressed: nativeSubtitlesSuppressed,
    liveNativeSubtitle: liveNativeSubtitle,
    audioOutput: base.audioOutput,
  );
}

List<SubtitleSearchGroup> _sampleSearchGroups() => const [
  SubtitleSearchGroup(
    source: SubtitleSource.xunlei,
    candidates: [
      SubtitleCandidate(
        id: 'cand_xl_1',
        source: SubtitleSource.xunlei,
        name: '绝命毒师 第一季 第05集 · 中英双语',
        language: '简体中文',
        format: 'srt',
        releaseGroup: '人人影视',
      ),
    ],
  ),
  SubtitleSearchGroup(
    source: SubtitleSource.assrt,
    candidates: [
      SubtitleCandidate(
        id: 'cand_as_1',
        source: SubtitleSource.assrt,
        name: 'Breaking.Bad.S01E05.1080p.ASS',
        language: '简繁双语',
        format: 'ass',
        releaseGroup: '射手',
      ),
    ],
  ),
];

Future<({
  FakeTvPlaybackSession session,
  _SpySubtitlePanel subPanel,
  EvTvPlayerController controller,
  FakeTvPreferences prefs,
})> _mountPlayer(
  WidgetTester tester, {
  PlaybackSnapshot? snapshot,
  SubtitleSnapshot? subtitleSnapshot,
  List<SubtitleSearchGroup>? searchGroups,
  Object? searchError,
  ThemeMode themeMode = ThemeMode.cinema,
  bool initialControlsVisible = false,
  bool registerLeftPanel = false,
  bool settle = true,
}) async {
  configureTvTestViewport(tester);
  EvTvPlayerRegistry.resetForTest();
  evTvRegisterPlayerPanelSlots();
  if (registerLeftPanel) {
    EvTvPlayerRegistry.register(
      EvTvPlayerSlot.leftPanel,
      (_, _, s) => s.kind == EvTvSurfaceKind.leftPanel
          ? const SizedBox(key: Key('fake_left_panel'), width: 672, height: 1000)
          : const SizedBox.shrink(),
    );
  }
  addTearDown(EvTvPlayerRegistry.resetForTest);

  final prefs = FakeTvPreferences(LocalPreferences(theme: themeMode));
  addTearDown(prefs.close);
  final session = FakeTvPlaybackSession(snapshot ?? _panelSnapshot());
  addTearDown(session.close);
  final subPanel = _SpySubtitlePanel(
    subtitleSnapshot ??
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          cues: [
            SubtitleCue(
              id: 'c1',
              start: Duration(minutes: 9, seconds: 50),
              end: Duration(minutes: 9, seconds: 58),
              text: 'I promised him I would come back.',
              translation: '我答应过他，一定会回来的',
            ),
            SubtitleCue(
              id: 'c2',
              start: Duration(minutes: 10, seconds: 2),
              end: Duration(minutes: 10, seconds: 9),
              text: 'We only have three days left.',
              translation: '粮草只够撑三天了',
            ),
          ],
        ),
    searchGroups: searchGroups ?? _sampleSearchGroups(),
    searchError: searchError,
  );
  addTearDown(subPanel.close);
  final services = EmbyViewServices(
    preferences: prefs,
    accounts: FakeTvAccounts(),
    data: FakeTvData(),
    subtitles: FakeTvSubtitles(subPanel),
  );
  final controller = EvTvPlayerController(
    session: session,
    services: services,
    initialControlsVisible: initialControlsVisible,
    skipOpeningOverlay: true,
  );
  addTearDown(controller.dispose);

  await tester.pumpWidget(
    wrapTvPlayerTest(
      EvTvPlayerPage(
        session: session,
        services: services,
        controller: controller,
        skipOpeningOverlay: true,
        initialControlsVisible: initialControlsVisible,
      ),
      themeMode: themeMode,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  return (session: session, subPanel: subPanel, controller: controller, prefs: prefs);
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  group('W6.1 右栏外壳与「字幕」页 (C6.1.1–C6.1.4)', () {
    testWidgets('C6.1.1 双页签、无音轨页签与关闭钮、边缘防误关、三条返回栈路径、顶栏隐藏', (tester) async {
      final h = await _mountPlayer(
        tester,
        snapshot: _panelSnapshot(
          phase: PlaybackPhase.buffering,
          downloadSpeedBytesPerSec: 8 * 1024 * 1024,
        ),
        registerLeftPanel: true,
        settle: false,
      );

      // Buffering top bar visible at none.
      expect(find.byKey(const Key('ev_tv_player_top_bar')), findsOneWidget);

      // Path 1: none -> rightPanel(subs) -> Back -> none.
      expect(h.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)), isTrue);
      await tester.pumpAndSettle();

      // Top bar hidden when rightPanel is open; panel is 672du wide with zero BackdropFilter.
      expect(find.byKey(const Key('ev_tv_player_top_bar')), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.getSize(find.byKey(const Key('ev_tv_right_panel'))).width, closeTo(672.0, 1.0));
      expect(find.byKey(const Key('ev_tv_right_tab_subs')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_tab_play')), findsOneWidget);
      expect(find.text('音轨'), findsNothing);

      // Focus top tab `字幕`, clamp left edge, switch right to `播放`, clamp right edge.
      await _press(tester, LogicalKeyboardKey.arrowUp); // sub_zh -> off
      await _press(tester, LogicalKeyboardKey.arrowUp); // off -> subs tab
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_tab_subs');

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(h.controller.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(h.controller.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_tab_play');

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(h.controller.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));

      // Back from Path 1 returns to none (buffering spinner resumes -> pump instead of pumpAndSettle).
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.controller.surface.value, const EvTvPlayerSurface.none());
      expect(find.byKey(const Key('ev_tv_player_top_bar')), findsOneWidget);

      // Switch to playing so subsequent pumpAndSettle calls finish cleanly.
      h.session.emit(_panelSnapshot(phase: PlaybackPhase.playing));
      await tester.pumpAndSettle();

      // Path 2: ↓ 字幕 popup -> 在线搜索字幕… -> rightPanel(subs, focusSearch: true) -> Back -> bottomPopup(subs) restoring focus.
      h.controller.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_sub_menu_online_search')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_sub_menu_online_search')));
      await tester.pumpAndSettle();
      expect(h.controller.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_subs_voice_btn');

      await _press(tester, LogicalKeyboardKey.escape);
      expect(
        h.controller.surface.value,
        const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs),
      );
      final focusedCtx = FocusManager.instance.primaryFocus?.context;
      final onlineFinder = find.byKey(const Key('ev_tv_sub_menu_online_search'));
      expect(onlineFinder, findsOneWidget);
      expect(
        focusedCtx != null &&
            (focusedCtx == tester.element(onlineFinder) ||
                find.descendant(of: onlineFinder, matching: find.byElementPredicate((e) => e == focusedCtx)).evaluate().isNotEmpty),
        isTrue,
      );

      // Close back to none.
      await _press(tester, LogicalKeyboardKey.escape); // -> bottomBar
      await _press(tester, LogicalKeyboardKey.escape); // -> none
      expect(h.controller.surface.value, const EvTvPlayerSurface.none());

      // Path 3: leftPanel -> rightPanel(subs) -> Back -> leftPanel.
      expect(h.controller.open(const EvTvPlayerSurface.leftPanel()), isTrue);
      await tester.pumpAndSettle();
      expect(h.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)), isTrue);
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.escape);
      expect(h.controller.surface.value, const EvTvPlayerSurface.leftPanel());
    });

    testWidgets('C6.1.2 整行圆角焦点框、常驻叠加/取消叠加按钮、NAS 保存失败重试', (tester) async {
      final h = await _mountPlayer(
        tester,
        subtitleSnapshot: const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          tracks: [
            SubtitleTrackState(
              trackId: 'sub_nas_ass',
              origin: SubtitleOrigin.nas,
              save: SubtitleSaveState.failed,
              failure: EmbyViewFailure('写入 NAS 权限不足'),
            ),
          ],
        ),
      );

      h.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      await tester.pumpAndSettle();

      // Primary role badge on sub_zh; overlay button on sub_en_srt; NOT on PGS or ASS.
      expect(find.byKey(const Key('ev_tv_right_sub_role_primary_sub_zh')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_sub_overlay_sub_en_srt')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_sub_overlay_sub_en_pgs')), findsNothing);
      expect(find.byKey(const Key('ev_tv_right_sub_overlay_sub_nas_ass')), findsNothing);
      expect(find.byKey(const Key('ev_tv_right_sub_retry_sub_nas_ass')), findsOneWidget);

      // Whole row of sub_zh is focused on mount with Cinema white border.
      final rowBox = tester.widget<AnimatedContainer>(
        find.byKey(const Key('ev_tv_right_sub_row_sub_zh')),
      );
      final dec = rowBox.decoration as BoxDecoration;
      expect(dec.border, isNotNull);

      // Move down to sub_nas_ass -> right to 重试 -> OK invokes retrySave.
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.select);
      expect(h.subPanel.retriedTrackIds, ['sub_nas_ass']);

      // Move down to sub_en_srt -> right to 叠加 -> OK invokes selectSecondarySubtitle('sub_en_srt').
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      // Right edge clamp must not close panel.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(h.controller.surface.value.kind, EvTvSurfaceKind.rightPanel);

      await _press(tester, LogicalKeyboardKey.select);
      expect(h.session.selectedSecondarySubs, ['sub_en_srt']);

      // Emit secondarySubtitleId = 'sub_en_srt' -> shows `副` + `取消叠加`.
      h.session.emit(_panelSnapshot(secondarySubtitleId: 'sub_en_srt'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_right_sub_role_secondary_sub_en_srt')), findsOneWidget);
      expect(find.text('取消叠加'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_right_sub_overlay_sub_en_srt')));
      await tester.pumpAndSettle();
      expect(h.session.selectedSecondarySubs, ['sub_en_srt', null]);
    });

    testWidgets('C6.1.3 AI 翻译全状态与 completed + save failed 严禁误报已存 NAS，无听写/校正/整季/样式入口', (tester) async {
      final h = await _mountPlayer(tester);
      h.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      await tester.pumpAndSettle();

      // Idle with foreign text track (sub_en_srt).
      expect(find.text('可翻译'), findsOneWidget);
      expect(find.textContaining('English（SRT） → 简体中文'), findsOneWidget);
      expect(find.text('翻译外语字幕为中文'), findsOneWidget);

      // Forbidden features must NOT exist.
      expect(find.textContaining('听写'), findsNothing);
      expect(find.textContaining('Whisper'), findsNothing);
      expect(find.textContaining('校正'), findsNothing);
      expect(find.textContaining('整季'), findsNothing);
      expect(find.textContaining('样式'), findsNothing);
      expect(find.textContaining('偏移'), findsNothing);

      // Tap translate -> calls panel.translate('sub_en_srt').
      await tester.tap(find.byKey(const Key('ev_tv_right_ai_start_btn')));
      await tester.pumpAndSettle();
      expect(h.subPanel.translatedTrackIds, ['sub_en_srt']);

      // preparing
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          ai: AiRun(generation: 1, state: AiRunState.preparing, startedAt: Duration.zero),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('准备中'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_ai_cancel_btn')), findsOneWidget);

      // generating + cancelAi
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          ai: AiRun(
            generation: 1,
            state: AiRunState.generating,
            startedAt: Duration.zero,
            coverageStart: Duration.zero,
            coverageEnd: Duration(minutes: 15),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('翻译中'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_ai_lane')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_right_ai_cancel_btn')));
      await tester.pumpAndSettle();
      expect(h.subPanel.cancelAiCalls, 1);

      // catchingUp
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          ai: AiRun(generation: 1, state: AiRunState.catchingUp, startedAt: Duration.zero),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('追赶中'), findsOneWidget);

      // cancelled
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          ai: AiRun(generation: 1, state: AiRunState.cancelled, startedAt: Duration.zero),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('已取消'), findsOneWidget);
      expect(find.text('重新翻译'), findsOneWidget);

      // failed
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          ai: AiRun(
            generation: 1,
            state: AiRunState.failed,
            startedAt: Duration.zero,
            failure: EmbyViewFailure('翻译接口返回 429'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('翻译中断'), findsOneWidget);
      expect(find.text('翻译接口返回 429'), findsOneWidget);

      // CRITICAL: completed + save == failed MUST NOT show '已存 NAS'!
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          tracks: [
            SubtitleTrackState(
              trackId: 'sub_ai_zh',
              origin: SubtitleOrigin.ai,
              save: SubtitleSaveState.failed,
              failure: EmbyViewFailure('NAS 磁盘已满'),
            ),
          ],
          ai: AiRun(
            generation: 1,
            state: AiRunState.completed,
            startedAt: Duration.zero,
            coverageStart: Duration.zero,
            coverageEnd: Duration(minutes: 45),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('已存 NAS'), findsNothing);
      expect(find.text('保存失败'), findsOneWidget);
      expect(find.text('NAS 磁盘已满'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_ai_retry_save_btn')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('ev_tv_right_ai_retry_save_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_right_ai_retry_save_btn')));
      await tester.pumpAndSettle();
      expect(h.subPanel.retriedTrackIds, ['sub_ai_zh']);

      // completed + save == saved -> shows '已存 NAS'.
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          tracks: [
            SubtitleTrackState(
              trackId: 'sub_ai_zh',
              origin: SubtitleOrigin.ai,
              save: SubtitleSaveState.saved,
            ),
          ],
          ai: AiRun(
            generation: 1,
            state: AiRunState.completed,
            startedAt: Duration.zero,
            coverageStart: Duration.zero,
            coverageEnd: Duration(minutes: 45),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_tv_right_ai_badge')),
          matching: find.text('已存 NAS'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('C6.1.4 对白跳句、在线搜索筛选与使用、focusSearch 直达语音按钮', (tester) async {
      final h = await _mountPlayer(tester);
      h.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      await tester.pumpAndSettle();

      // Dialogue cue visible and OK seeks to cue.start.
      expect(find.text('我答应过他，一定会回来的'), findsOneWidget);
      expect(find.text('选那一句按 OK，直接跳回去重听'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('ev_tv_right_dlg_cue_c2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_right_dlg_cue_c2')));
      await tester.pumpAndSettle();
      expect(h.session.seeks, [const Duration(minutes: 10, seconds: 2)]);

      // Switch to 在线搜索.
      await tester.ensureVisible(find.byKey(const Key('ev_tv_right_lower_search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_right_lower_search')));
      await tester.pumpAndSettle();

      // Default query pre-filled and results rendered.
      final editable = tester.widget<EditableText>(
        find.byKey(const Key('ev_tv_right_subs_input')),
      );
      expect(editable.controller.text, contains('S02E05'));
      final allChipFinder = find.byKey(const Key('ev_tv_right_search_chip_all'));
      final xunleiChipFinder = find.byKey(const Key('ev_tv_right_search_chip_xunlei'));
      expect(allChipFinder, findsOneWidget);
      expect(xunleiChipFinder, findsOneWidget);
      // Chips must wrap compactly on the same row, not stretch full width.
      final allRect = tester.getRect(allChipFinder);
      final xunleiRect = tester.getRect(xunleiChipFinder);
      expect(allRect.width, lessThan(240.0));
      expect(xunleiRect.width, lessThan(240.0));
      expect(xunleiRect.top, closeTo(allRect.top, 2.0));
      expect(xunleiRect.left, greaterThan(allRect.right));
      expect(find.byKey(const Key('ev_tv_right_search_hit_cand_xl_1')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_search_hit_cand_as_1')), findsOneWidget);

      // Filter by xunlei -> only xunlei candidate remains.
      await tester.ensureVisible(find.byKey(const Key('ev_tv_right_search_chip_xunlei')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_right_search_chip_xunlei')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_right_search_hit_cand_xl_1')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_search_hit_cand_as_1')), findsNothing);

      // Click 使用 calls useCandidate.
      await tester.ensureVisible(find.byKey(const Key('ev_tv_right_search_use_cand_xl_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_right_search_use_cand_xl_1')));
      await tester.pumpAndSettle();
      expect(h.subPanel.usedCandidates.map((c) => c.id), ['cand_xl_1']);

      // Active candidate shows 使用中.
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_online_1',
          tracks: [
            SubtitleTrackState(
              trackId: 'sub_online_1',
              origin: SubtitleOrigin.online,
              active: true,
              candidateId: 'cand_xl_1',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('使用中'), findsOneWidget);

      // Cinema font floor check.
      expectTvMinFont(tester);
    });

    testWidgets('在线搜索单源报错在全部且有候选时隐藏，切到该源或总候选为空时显示', (tester) async {
      final h = await _mountPlayer(
        tester,
        searchGroups: const [
          SubtitleSearchGroup(
            source: SubtitleSource.xunlei,
            candidates: [
              SubtitleCandidate(
                id: 'cand_xl_1',
                source: SubtitleSource.xunlei,
                name: '一线希望 2025',
                language: 'zh-CN',
                format: 'srt',
              ),
            ],
          ),
          SubtitleSearchGroup(
            source: SubtitleSource.assrt,
            candidates: [],
            failure: EmbyViewFailure('缺少 ASSRT_TOKEN'),
          ),
        ],
      );
      h.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: true));
      await tester.pumpAndSettle();

      // In '全部' with non-empty candidates, unconfigured source error is hidden.
      expect(find.byKey(const Key('ev_tv_right_search_src_err_assrt')), findsNothing);
      expect(find.byKey(const Key('ev_tv_right_search_hit_cand_xl_1')), findsOneWidget);

      // Switching to '射手' reveals its error.
      await tester.ensureVisible(find.byKey(const Key('ev_tv_right_search_chip_assrt')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_right_search_chip_assrt')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_right_search_src_err_assrt')), findsOneWidget);
      expect(find.textContaining('缺少 ASSRT_TOKEN'), findsOneWidget);
    });

    testWidgets('双主题字号底线与纸面深墨焦点及清空钮可见性、零旧字号方法', (tester) async {
      final h = await _mountPlayer(tester, themeMode: ThemeMode.paper);
      h.controller.open(
        const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: true),
      );
      await tester.pumpAndSettle();

      // Voice button focused in Paper theme -> dark ink #141413 bg + #FAF9F5 fg.
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_subs_voice_btn');
      final voiceBtnContainer = tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(const Key('ev_tv_right_subs_voice_btn')),
              matching: find.byType(Container),
            )
            .first,
      );
      expect((voiceBtnContainer.decoration as BoxDecoration).color, EvTvTokens.paper.focusBg);

      // Clear button `×` unfocused in Paper theme -> visible dark grey #66655F.
      final clearIcon = tester.widget<EvIcon>(
        find.descendant(
          of: find.byKey(const Key('ev_tv_right_subs_clear_btn')),
          matching: find.byType(EvIcon),
        ),
      );
      expect(clearIcon.color, const Color(0xFF66655F));

      // Paper font floor check (all >= 28du).
      expectTvMinFont(tester);

      // Verify zero legacy font calls in panel/**.
      final panelDir = Directory('lib/embyview/ui/tv/player/panel');
      for (final file in panelDir.listSync().whereType<File>()) {
        final content = file.readAsStringSync();
        expect(content.contains('auxFont('), isFalse, reason: file.path);
        expect(content.contains('bodyFont('), isFalse, reason: file.path);
        expect(content.contains('displayFont('), isFalse, reason: file.path);
      }
    });

    testWidgets('embyExternal 外挂字幕轨渲染绿色文件夹图标且从 focusSearch 切回时重置滚动与焦点', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      addTearDown(prefs.close);
      final session = FakeTvPlaybackSession(
        _panelSnapshot(
          selectedSubtitleId: 'sub_ext_zh',
          subtitleTracks: const [
            PlaybackTrack(
              id: 'sub_en_srt',
              name: '英语',
              language: 'eng',
              source: PlaybackTrackSource.embedded,
              format: 'srt',
              supportsSecondarySubtitle: true,
            ),
            PlaybackTrack(
              id: 'sub_ext_zh',
              name: '中文（简体）',
              language: 'chi',
              source: PlaybackTrackSource.embyExternal,
              format: 'srt',
              supportsSecondarySubtitle: true,
            ),
          ],
        ),
      );
      addTearDown(session.close);
      final subPanel = _SpySubtitlePanel(
        const SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_ext_zh'),
        searchGroups: _sampleSearchGroups(),
      );
      addTearDown(subPanel.close);
      final controller = EvTvPlayerController(
        session: session,
        services: EmbyViewServices(
          preferences: prefs,
          accounts: FakeTvAccounts(),
          data: FakeTvData(),
          subtitles: FakeTvSubtitles(subPanel),
        ),
        initialControlsVisible: false,
        skipOpeningOverlay: true,
      );
      addTearDown(controller.dispose);

      Widget buildTab({required bool focusSearch}) => wrapTvPlayerTest(
        SizedBox(
          width: 672,
          height: 980,
          child: EvTvRightSubsTab(
            controller: controller,
            focusSearch: focusSearch,
            onExitUp: () {},
            onBack: () {},
          ),
        ),
        themeMode: ThemeMode.cinema,
      );

      // Mount with focusSearch: true -> focuses voice button and scrolls down.
      await tester.pumpWidget(buildTab(focusSearch: true));
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_subs_voice_btn');

      // Update focusSearch true -> false via didUpdateWidget -> resets to dialogue, offset 0, focuses primary track.
      await tester.pumpWidget(buildTab(focusSearch: false));
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_rsub_main_sub_ext_zh');
      final scroll = tester.widget<SingleChildScrollView>(
        find.byKey(const Key('ev_tv_right_subs_scroll')),
      );
      expect(scroll.controller!.offset, 0.0);
      expect(find.text('字幕轨'), findsOneWidget);

      // embyExternal track renders green folder icon (EvIcons.folder), while embedded renders EvIcons.cc.
      final extIcon = tester.widget<EvIcon>(
        find.descendant(
          of: find.byKey(const Key('ev_tv_right_sub_track_sub_ext_zh')),
          matching: find.byType(EvIcon),
        ),
      );
      expect(extIcon.icon, EvIcons.folder);
      expect(extIcon.color, const Color(0xFF9FF0CC));

      final embIcon = tester.widget<EvIcon>(
        find.descendant(
          of: find.byKey(const Key('ev_tv_right_sub_track_sub_en_srt')),
          matching: find.byType(EvIcon),
        ),
      );
      expect(embIcon.icon, EvIcons.cc);
    });

    testWidgets('外挂主字幕 + 内嵌副字幕在 Layer 4 双行居中于左侧空余区，且切副字幕重申 capture 不死循环', (tester) async {
      configureTvTestViewport(tester);
      EvTvPlayerRegistry.resetForTest();
      evTvRegisterPlayerPanelSlots();
      addTearDown(EvTvPlayerRegistry.resetForTest);

      const tracks = [
        PlaybackTrack(
          id: 'sub_ext_zh',
          name: '中文（简体）',
          language: 'chi',
          source: PlaybackTrackSource.embyExternal,
          format: 'srt',
          supportsSecondarySubtitle: true,
        ),
        PlaybackTrack(
          id: 'sub_en_srt',
          name: '英语',
          language: 'eng',
          source: PlaybackTrackSource.embedded,
          format: 'srt',
          supportsSecondarySubtitle: true,
        ),
      ];
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      addTearDown(prefs.close);
      final session = _CaptureEchoPlaybackSession(
        _panelSnapshot(
          subtitleTracks: tracks,
          selectedSubtitleId: 'sub_ext_zh',
          secondarySubtitleId: null,
          position: const Duration(minutes: 10, seconds: 5),
        ),
      );
      addTearDown(session.close);
      final subPanel = _SpySubtitlePanel(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_ext_zh',
          cues: [
            SubtitleCue(
              id: 'zh_1',
              start: Duration(minutes: 10, seconds: 2),
              end: Duration(minutes: 10, seconds: 9),
              text: '寻你寻到天涯海角',
            ),
          ],
        ),
      );
      addTearDown(subPanel.close);
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: FakeTvAccounts(),
        data: FakeTvData(),
        subtitles: FakeTvSubtitles(subPanel),
      );
      final controller = EvTvPlayerController(
        session: session,
        services: services,
        initialControlsVisible: false,
        skipOpeningOverlay: true,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapTvPlayerTest(
          EvTvPlayerPage(
            session: session,
            services: services,
            controller: controller,
            skipOpeningOverlay: true,
            initialControlsVisible: false,
          ),
          themeMode: ThemeMode.cinema,
        ),
      );
      await tester.pumpAndSettle();

      // Open rightPanel(subs) and clear initial mount capture calls.
      expect(controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)), isTrue);
      await tester.pumpAndSettle();
      session.captureCalls.clear();

      // Switch secondarySubtitleId to embedded English track (secondaryCues == null, text from liveNativeSubtitle).
      session.emit(
        _panelSnapshot(
          subtitleTracks: tracks,
          selectedSubtitleId: 'sub_ext_zh',
          secondarySubtitleId: 'sub_en_srt',
          position: const Duration(minutes: 10, seconds: 5),
          liveNativeSubtitle: const LiveNativeSubtitleCue(
            id: 'native_en_1',
            start: Duration(minutes: 10, seconds: 4),
            end: Duration(minutes: 10, seconds: 8),
            secondaryText: "It wasn't here earlier",
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify capture reassert ran exactly once (false -> true) with no infinite loop.
      expect(
        session.captureCalls,
        const [
          (enabled: false, hideNative: false),
          (enabled: true, hideNative: true),
        ],
      );

      // Both primary Chinese (from SubtitleSnapshot.cues) and secondary English (from liveNativeSubtitle.secondaryText)
      // render in Layer 4, centered in the left free area (1920 - 672) / 2 = 624du.
      final primaryFinder = find.byKey(const Key('ev_tv_player_subtitle_primary'));
      final secondaryFinder = find.byKey(const Key('ev_tv_player_subtitle_secondary'));
      expect(primaryFinder, findsOneWidget);
      expect(secondaryFinder, findsOneWidget);
      expect(tester.widget<Text>(primaryFinder).data, '寻你寻到天涯海角');
      expect(tester.widget<Text>(secondaryFinder).data, "It wasn't here earlier");

      const expectedCenterX = (1920.0 - 672.0) / 2.0;
      final primaryRect = tester.getRect(primaryFinder);
      final secondaryRect = tester.getRect(secondaryFinder);
      expect(primaryRect.center.dx, closeTo(expectedCenterX, 1.0));
      expect(secondaryRect.center.dx, closeTo(expectedCenterX, 1.0));
      expect(primaryRect.bottom, lessThanOrEqualTo(secondaryRect.top));
    });

    testWidgets('双语字幕在单轨空档只显示一行', (tester) async {
      const zh = SubtitleCue(id: 'zh', start: Duration.zero, end: Duration(minutes: 20), text: '你好');
      PlaybackSnapshot snapshot(String? primary) => _panelSnapshot(
        selectedSubtitleId: 'en', secondarySubtitleId: 'zh', nativeSubtitlesSuppressed: true,
        liveNativeSubtitle: LiveNativeSubtitleCue(id: 'live', start: Duration.zero,
          end: const Duration(minutes: 20), primaryText: primary, secondaryText: '你好'),
      );
      final h = await _mountPlayer(tester, snapshot: snapshot('Hello'),
        subtitleSnapshot: const SubtitleSnapshot(generation: 1, selectedTrackId: 'en',
          secondaryTrackId: 'zh', secondaryCues: [zh]));
      final primary = find.byKey(const Key('ev_tv_player_subtitle_primary'));
      final secondary = find.byKey(const Key('ev_tv_player_subtitle_secondary'));
      expect(tester.widget<Text>(primary).data, 'Hello');
      expect(tester.widget<Text>(secondary).data, '你好');
      for (final value in ['', null]) {
        h.session.emit(snapshot(value));
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(primary).data, '你好');
        expect(secondary, findsNothing);
      }
    });

    testWidgets('主字幕文档空档时显示内嵌副字幕一次', (tester) async {
      await _mountPlayer(tester,
        snapshot: _panelSnapshot(selectedSubtitleId: 'zh', secondarySubtitleId: 'en',
          nativeSubtitlesSuppressed: true,
          liveNativeSubtitle: const LiveNativeSubtitleCue(id: 'live', start: Duration.zero,
            end: Duration(minutes: 20), secondaryText: 'Hello')),
        subtitleSnapshot: const SubtitleSnapshot(generation: 1, selectedTrackId: 'zh',
          cues: [SubtitleCue(id: 'earlier', start: Duration.zero, end: Duration(seconds: 5), text: '你好')]));
      expect(tester.widget<Text>(find.byKey(const Key('ev_tv_player_subtitle_primary'))).data, 'Hello');
      expect(find.byKey(const Key('ev_tv_player_subtitle_secondary')), findsNothing);
    });

    testWidgets('同片源 generation 自增保留右栏与 D3 返回栈，真跨片 itemId 变化清空栈回 none', (tester) async {
      final h = await _mountPlayer(tester);

      // Open bottomPopup(subs) -> 在线搜索字幕… -> rightPanel(subs, focusSearch: true).
      h.controller.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_sub_menu_online_search')));
      await tester.pumpAndSettle();
      expect(h.controller.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      expect(find.byKey(const Key('ev_tv_right_search_use_cand_xl_1')), findsOneWidget);

      // Simulate stream reopen on useCandidate: same itemId, generation + 1, online track active.
      h.subPanel.onUseCandidate = (cand) async {
        h.session.emit(
          _panelSnapshot(
            generation: 2,
            selectedSubtitleId: 'sub_online_1',
          ),
        );
        h.subPanel.emit(
          SubtitleSnapshot(
            generation: 2,
            selectedTrackId: 'sub_online_1',
            tracks: [
              SubtitleTrackState(
                trackId: 'sub_online_1',
                origin: SubtitleOrigin.online,
                active: true,
                candidateId: cand.id,
              ),
            ],
          ),
        );
      };

      await tester.ensureVisible(find.byKey(const Key('ev_tv_right_search_use_cand_xl_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_right_search_use_cand_xl_1')));
      await tester.pumpAndSettle();

      // Right panel stays open, search results stay intact, candidate shows 使用中.
      expect(h.controller.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      expect(find.text('使用中'), findsOneWidget);

      // Pressing Back once returns to bottomPopup(subs) with focus restored to 在线搜索字幕….
      await _press(tester, LogicalKeyboardKey.escape);
      expect(
        h.controller.surface.value,
        const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs),
      );
      final focusedCtx = FocusManager.instance.primaryFocus?.context;
      final onlineFinder = find.byKey(const Key('ev_tv_sub_menu_online_search'));
      expect(onlineFinder, findsOneWidget);
      expect(
        focusedCtx != null &&
            (focusedCtx == tester.element(onlineFinder) ||
                find.descendant(of: onlineFinder, matching: find.byElementPredicate((e) => e == focusedCtx)).evaluate().isNotEmpty),
        isTrue,
      );

      // Reopen rightPanel(subs) and simulate true cross-episode switch (different itemId).
      await tester.tap(onlineFinder);
      await tester.pumpAndSettle();
      expect(h.controller.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));

      h.session.emit(_panelSnapshot(generation: 3, itemId: 'ep_next_999'));
      await tester.pumpAndSettle();
      expect(h.controller.surface.value, const EvTvPlayerSurface.none());
    });

    testWidgets('对白窗口滑动后从对白分段按 ↓ 稳定落焦跳句，且 cues 为空时回退 liveNativeSubtitle', (tester) async {
      final cues = [
        for (var i = 0; i < 20; i++)
          SubtitleCue(
            id: 'c_$i',
            start: Duration(seconds: 10 + i * 5),
            end: Duration(seconds: 14 + i * 5),
            text: 'Line $i',
            translation: '第 $i 句对白',
          ),
      ];
      final h = await _mountPlayer(
        tester,
        snapshot: _panelSnapshot(position: const Duration(seconds: 12)),
        subtitleSnapshot: SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          cues: cues,
        ),
      );

      h.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      await tester.pumpAndSettle();

      // Advance playback position across many cues so the dialogue window slides multiple times.
      for (final sec in [35, 55, 72]) {
        h.session.emit(_panelSnapshot(position: Duration(seconds: sec)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // Focus `对白` segment tab, then press ↓ -> must land on current cue and OK seeks to its start.
      await tester.ensureVisible(find.byKey(const Key('ev_tv_right_lower_dlg')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_right_lower_dlg')));
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_right_lower_dlg');

      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus?.debugLabel, startsWith('ev_tv_right_cue_'));

      await _press(tester, LogicalKeyboardKey.select);
      // Position 72s falls in cue 12 (start = 10 + 12*5 = 70s).
      expect(h.session.seeks, [const Duration(seconds: 70)]);

      // Now clear cues (e.g. large MKV embedded track extraction timeout) and emit liveNativeSubtitle history.
      h.subPanel.emit(
        const SubtitleSnapshot(
          generation: 1,
          selectedTrackId: 'sub_zh',
          cues: null,
        ),
      );
      await tester.pumpAndSettle();

      h.session.emit(
        _panelSnapshot(
          position: const Duration(seconds: 80),
          liveNativeSubtitle: const LiveNativeSubtitleCue(
            id: 'live_1',
            start: Duration(seconds: 78),
            end: Duration(seconds: 82),
            primaryText: '实时内嵌台词一',
          ),
        ),
      );
      h.session.emit(
        _panelSnapshot(
          position: const Duration(seconds: 86),
          liveNativeSubtitle: const LiveNativeSubtitleCue(
            id: 'live_2',
            start: Duration(seconds: 85),
            end: Duration(seconds: 89),
            primaryText: '实时内嵌台词二',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dlgList = find.byKey(const Key('ev_tv_right_dlg_list'));
      expect(find.descendant(of: dlgList, matching: find.text('实时内嵌台词一')), findsOneWidget);
      expect(find.descendant(of: dlgList, matching: find.text('实时内嵌台词二')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_right_lower_dlg')));
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus?.debugLabel, startsWith('ev_tv_right_cue_'));
      await _press(tester, LogicalKeyboardKey.select);
      expect(h.session.seeks.last, const Duration(seconds: 85));
    });

    testWidgets('AI 翻译优先选非内嵌外语轨，panel.translate 抛错切换为翻译中断并可聚焦重试', (tester) async {
      final h = await _mountPlayer(
        tester,
        snapshot: _panelSnapshot(
          selectedSubtitleId: 'sub_zh',
          subtitleTracks: const [
            PlaybackTrack(
              id: 'sub_zh',
              name: '中文（简体）',
              language: 'chi',
              source: PlaybackTrackSource.embedded,
              format: 'srt',
            ),
            PlaybackTrack(
              id: 'sub_en_emb',
              name: '英语内嵌',
              language: 'eng',
              source: PlaybackTrackSource.embedded,
              format: 'srt',
            ),
            PlaybackTrack(
              id: 'sub_en_ext',
              name: '英语外挂',
              language: 'eng',
              source: PlaybackTrackSource.embyExternal,
              format: 'srt',
            ),
          ],
        ),
      );
      h.subPanel.translateError = const EmbyViewFailure('此轨没有可取得的文本原文。');

      h.controller.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      await tester.pumpAndSettle();

      // Focus AI start button via tap/focus and press OK.
      final startFinder = find.byKey(const Key('ev_tv_right_ai_start_btn'));
      await tester.ensureVisible(startFinder);
      await tester.pumpAndSettle();
      await tester.tap(startFinder);
      await tester.pumpAndSettle();

      // Must prefer non-embedded foreign text track (sub_en_ext over sub_en_emb).
      expect(h.subPanel.translatedTrackIds, ['sub_en_ext']);

      // Card transitions to failed error state with 重新翻译 button.
      expect(find.text('翻译中断'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_right_ai_error')), findsOneWidget);
      expect(find.text('此轨没有可取得的文本原文。'), findsOneWidget);
      expect(find.text('重新翻译'), findsOneWidget);

      // Focus retry button and press OK -> calls panel.translate again.
      final retryFinder = find.byKey(const Key('ev_tv_right_ai_start_btn'));
      final retryNode = tester.widget<EvTvFocusable>(retryFinder).focusNode!;
      retryNode.requestFocus();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, retryNode);

      await _press(tester, LogicalKeyboardKey.select);
      expect(h.subPanel.translatedTrackIds, ['sub_en_ext', 'sub_en_ext']);
      expect(FocusManager.instance.primaryFocus, retryNode);
    });
  });
}
