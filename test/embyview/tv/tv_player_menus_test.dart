import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

import 'tv_test_helpers.dart';

PlaybackSnapshot _richSnapshot({
  List<PlaybackTrack>? audioTracks,
  List<PlaybackTrack>? subtitleTracks,
  String? selectedAudioId = 'a_en',
  String? selectedSubtitleId = 'sub_zh',
  String? secondarySubtitleId,
  double playbackSpeed = 1.0,
  AudioOutputSnapshot? audioOutput,
}) {
  const hdmi = AudioOutputDevice(
    id: 'hdmi_1',
    name: '功放',
    kind: AudioOutputKind.hdmi,
  );
  const bt = AudioOutputDevice(
    id: 'bt_xm5',
    name: 'Sony WH-1000XM5',
    kind: AudioOutputKind.bluetooth,
  );
  final base = sampleTvEpisodeSnapshot(
    audioOutput:
        audioOutput ??
        const AudioOutputSnapshot(
          switchingSupported: true,
          current: hdmi,
          devices: [hdmi, bt],
          delivery: AudioDelivery.passthrough,
          lastBluetoothDeviceId: 'bt_xm5',
          lastBluetoothDeviceName: 'Sony WH-1000XM5',
        ),
  );
  return PlaybackSnapshot(
    generation: base.generation,
    target: base.target,
    item: base.item,
    phase: base.phase,
    position: base.position,
    duration: base.duration,
    bufferedUntil: base.bufferedUntil,
    quality: base.quality,
    chapters: base.chapters,
    audioTracks:
        audioTracks ??
        const [
          PlaybackTrack(
            id: 'a_en',
            name: '英语 TrueHD 5.1',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'TrueHD',
            layout: '5.1',
          ),
          PlaybackTrack(
            id: 'a_comm',
            name: '英语 导演评论',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'AC3',
            layout: '2.0',
          ),
          PlaybackTrack(
            id: 'a_ja',
            name: '日语',
            language: 'jpn',
            source: PlaybackTrackSource.embedded,
            format: 'AAC',
            layout: '1.0',
          ),
        ],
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
            id: 'sub_bi',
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
            isForced: true,
          ),
        ],
    selectedAudioId: selectedAudioId,
    selectedSubtitleId: selectedSubtitleId,
    secondarySubtitleId: secondarySubtitleId,
    playbackSpeed: playbackSpeed,
    audioOutput: base.audioOutput,
  );
}

Widget _buildMenuHostHarness(
  EvTvPlayerController controller, {
  ThemeMode themeMode = ThemeMode.cinema,
}) {
  return wrapTvPlayerTest(
    Stack(
      children: [
        const SizedBox.expand(),
        EvTvPlayerMenuHost(
          controller: controller,
          builder: evTvDefaultPlayerMenuBuilder,
        ),
        ValueListenableBuilder<EvTvPlayerSurface>(
          valueListenable: controller.surface,
          builder: (ctx, s, _) {
            if (s.kind != EvTvSurfaceKind.rightPanel) {
              return const SizedBox.shrink();
            }
            final b = EvTvPlayerRegistry.builderFor(EvTvPlayerSlot.rightPanel);
            return b?.call(ctx, controller, s) ?? const SizedBox.shrink();
          },
        ),
      ],
    ),
    themeMode: themeMode,
  );
}

void _expectPaperDeepInkFocus(WidgetTester tester, Finder target) {
  final containers = tester
      .widgetList<AnimatedContainer>(
        find.descendant(of: target, matching: find.byType(AnimatedContainer)),
      )
      .toList();
  final hasDeepInkBg = containers.any((c) {
    final dec = c.decoration;
    return dec is BoxDecoration && dec.color == EvTvTokens.paper.focusBg;
  });
  expect(
    hasDeepInkBg,
    isTrue,
    reason: 'Paper focused menu option must use EvTvTokens.paper.focusBg (#141413)',
  );

  final texts = tester
      .widgetList<Text>(
        find.descendant(of: target, matching: find.byType(Text)),
      )
      .toList();
  final hasLightFg = texts.any((t) => t.style?.color == EvTvTokens.paper.focusFg);
  expect(
    hasLightFg,
    isTrue,
    reason: 'Paper focused menu option must use EvTvTokens.paper.focusFg (#FAF9F5)',
  );
}

void main() {
  tearDown(EvTvPlayerRegistry.resetForTest);

  group('C5.2.1 弹层外壳、返回还焦与边缘停住', () {
    testWidgets('实底零 BackdropFilter，返回精确还焦底栏对应按钮', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(_richSnapshot());
      final ctrl = EvTvPlayerController(
        session: session,
        skipOpeningOverlay: true,
      );
      final subsBtn = FocusNode(debugLabel: 'btn_subs');
      final audioBtn = FocusNode(debugLabel: 'btn_audio');
      final speedBtn = FocusNode(debugLabel: 'btn_speed');
      addTearDown(() async {
        subsBtn.dispose();
        audioBtn.dispose();
        speedBtn.dispose();
        ctrl.dispose();
        await session.close();
      });

      final btnMap = {
        EvTvPlayerButtonId.subtitles: subsBtn,
        EvTvPlayerButtonId.audio: audioBtn,
        EvTvPlayerButtonId.speed: speedBtn,
      };
      ctrl.onRequestFocusButton = (id) => btnMap[id]?.requestFocus();

      await tester.pumpWidget(
        wrapTvPlayerTest(
          Stack(
            children: [
              Row(
                children: [
                  Focus(focusNode: subsBtn, child: const SizedBox(width: 40, height: 40)),
                  Focus(focusNode: audioBtn, child: const SizedBox(width: 40, height: 40)),
                  Focus(focusNode: speedBtn, child: const SizedBox(width: 40, height: 40)),
                ],
              ),
              EvTvPlayerMenuHost(
                controller: ctrl,
                builder: evTvDefaultPlayerMenuBuilder,
              ),
            ],
          ),
          themeMode: ThemeMode.cinema,
        ),
      );

      for (final entry in [
        (EvTvPlayerMenuKind.subtitles, EvTvPlayerButtonId.subtitles, subsBtn),
        (EvTvPlayerMenuKind.audio, EvTvPlayerButtonId.audio, audioBtn),
        (EvTvPlayerMenuKind.speed, EvTvPlayerButtonId.speed, speedBtn),
      ]) {
        entry.$3.requestFocus();
        await tester.pump();
        expect(entry.$3.hasFocus, isTrue);

        ctrl.openMenu(entry.$1, opener: entry.$2);
        await tester.pumpAndSettle();

        expect(find.byType(BackdropFilter), findsNothing);
        expect(ctrl.surface.value.kind, EvTvSurfaceKind.bottomPopup);
        expect(entry.$3.hasFocus, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(ctrl.surface.value.kind, EvTvSurfaceKind.bottomBar);
        expect(entry.$3.hasFocus, isTrue);
      }
    });

    testWidgets('字幕与音轨弹层按 ←/→ 不横跳也不误关弹层', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(_richSnapshot());
      final ctrl = EvTvPlayerController(
        session: session,
        skipOpeningOverlay: true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await session.close();
      });

      await tester.pumpWidget(_buildMenuHostHarness(ctrl));

      ctrl.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.subtitles);

      ctrl.openMenu(EvTvPlayerMenuKind.audio);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.audio);
    });
  });

  group('C5.2.2 ↓ 字幕弹层', () {
    testWidgets('主字幕切换、第二字幕开关叠加与清除、底部仅留两项', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(_richSnapshot());
      final ctrl = EvTvPlayerController(
        session: session,
        skipOpeningOverlay: true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await session.close();
      });

      await tester.pumpWidget(_buildMenuHostHarness(ctrl));
      ctrl.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();

      // Header + no legacy entries
      expect(find.text('字幕'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_sub_menu_secondary_toggle')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_sub_menu_online_search')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_sub_menu_ai_panel')), findsOneWidget);
      expect(find.text('样式与偏移'), findsNothing);
      expect(find.textContaining('听写'), findsNothing);
      expect(find.byType(EvTvPlayerMenuFooter), findsNothing);

      // Select primary subtitle track
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.selectedSubs, ['sub_bi']);
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.none);

      // Reopen, toggle secondary subtitle mode via ↑ from first row
      ctrl.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();
      // Current focus is on sub_zh (index 1); press ↑ to index 0 ('关闭'), then ↑ to secondary toggle
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      // Secondary mode shows 关闭第二字幕 + tracks with supportsSecondarySubtitle == true
      // (excludes primary sub_zh, ASS sub_bi with supportsSecondarySubtitle == false, & bitmap sub_en_pgs)
      expect(find.text('关闭第二字幕'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_sub_sec_sub_en_srt')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_sub_sec_sub_bi')), findsNothing);
      expect(find.byKey(const Key('ev_tv_sub_sec_sub_zh')), findsNothing);
      expect(find.byKey(const Key('ev_tv_sub_sec_sub_en_pgs')), findsNothing);
      // Bottom actions hidden in secondary mode
      expect(find.byKey(const Key('ev_tv_sub_menu_online_search')), findsNothing);

      // Select secondary track sub_en_srt
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // 关闭第二字幕
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // sub_en_srt
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.selectedSecondarySubs, ['sub_en_srt']);

      // Reopen when secondarySubtitleId is active: toggle defaults to ON and sub_en_srt is checked.
      session.emit(_richSnapshot(secondarySubtitleId: 'sub_en_srt'));
      ctrl.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();

      expect(find.text('关闭第二字幕'), findsOneWidget);
      expect(find.bySemanticsLabel('关闭第二字幕'), findsWidgets);
      final secOpt = tester.widget<EvTvPlayerMenuOption>(
        find.byKey(const Key('ev_tv_sub_sec_sub_en_srt')),
      );
      expect(secOpt.checked, isTrue);

      // Navigate up from sub_en_srt -> 关闭第二字幕 -> top-right toggle, then press Select to turn OFF
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // 关闭第二字幕
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // secondary toggle
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select); // turn off secondary mode & clear
      await tester.pumpAndSettle();

      expect(session.selectedSecondarySubs.last, isNull);
      // Returned to primary subtitle list and focus landed safely on primary track option
      expect(find.byKey(const Key('ev_tv_sub_opt_sub_zh')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_sub_menu_online_search')), findsOneWidget);
      final primaryOpt = tester.widget<EvTvPlayerMenuOption>(
        find.byKey(const Key('ev_tv_sub_opt_sub_zh')),
      );
      expect(primaryOpt.focusNode?.hasFocus, isTrue);
    });

    testWidgets('无可叠加第二字幕轨（仅主轨与 ASS/PGS）时不显示第二字幕开关', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(
        _richSnapshot(
          subtitleTracks: const [
            PlaybackTrack(
              id: 'sub_zh',
              name: '中文（简体）',
              language: 'chi',
              source: PlaybackTrackSource.embedded,
              format: 'srt',
              supportsSecondarySubtitle: true,
            ),
            PlaybackTrack(
              id: 'sub_ass',
              name: '中英双语 ASS',
              language: 'chi',
              source: PlaybackTrackSource.nas,
              format: 'ass',
              supportsSecondarySubtitle: false,
            ),
            PlaybackTrack(
              id: 'sub_pgs',
              name: '英语 PGS',
              language: 'eng',
              source: PlaybackTrackSource.embedded,
              format: 'pgs',
              supportsSecondarySubtitle: false,
            ),
          ],
          selectedSubtitleId: 'sub_zh',
        ),
      );
      final ctrl = EvTvPlayerController(
        session: session,
        skipOpeningOverlay: true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await session.close();
      });

      await tester.pumpWidget(_buildMenuHostHarness(ctrl));
      ctrl.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_sub_menu_secondary_toggle')), findsNothing);
    });

    testWidgets('在线搜索与 AI 翻译打开 rightPanel(subs) 并按返回恢复原行焦点', (tester) async {
      configureTvTestViewport(tester);
      EvTvPlayerRegistry.register(
        EvTvPlayerSlot.rightPanel,
        (_, _, _) => const SizedBox(key: Key('test_right_panel_stub')),
      );

      final session = FakeTvPlaybackSession(_richSnapshot());
      final ctrl = EvTvPlayerController(
        session: session,
        skipOpeningOverlay: true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await session.close();
      });

      await tester.pumpWidget(_buildMenuHostHarness(ctrl));
      ctrl.openMenu(EvTvPlayerMenuKind.subtitles);
      await tester.pumpAndSettle();

      // Tap 在线搜索字幕…
      await tester.tap(find.byKey(const Key('ev_tv_sub_menu_online_search')));
      await tester.pumpAndSettle();
      expect(ctrl.surface.value.kind, EvTvSurfaceKind.rightPanel);
      expect(ctrl.surface.value.rightTab, EvTvRightTab.subs);
      expect(ctrl.surface.value.focusSearch, isTrue);

      // Back -> remounts subtitles menu and restores focus to ev_tv_sub_menu_online_search
      ctrl.back();
      await tester.pumpAndSettle();
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.subtitles);
      final searchOpt = tester.widget<EvTvPlayerMenuOption>(
        find.byKey(const Key('ev_tv_sub_menu_online_search')),
      );
      expect(searchOpt.focusNode?.hasFocus, isTrue);

      // Tap AI 翻译与对白列表
      await tester.tap(find.byKey(const Key('ev_tv_sub_menu_ai_panel')));
      await tester.pumpAndSettle();
      expect(ctrl.surface.value.kind, EvTvSurfaceKind.rightPanel);
      expect(ctrl.surface.value.rightTab, EvTvRightTab.subs);
      expect(ctrl.surface.value.focusSearch, isFalse);

      // Back -> restores focus to ev_tv_sub_menu_ai_panel
      ctrl.back();
      await tester.pumpAndSettle();
      final aiOpt = tester.widget<EvTvPlayerMenuOption>(
        find.byKey(const Key('ev_tv_sub_menu_ai_panel')),
      );
      expect(aiOpt.focusNode?.hasFocus, isTrue);
    });
  });

  group('C5.2.3 ↓ 音轨与声音输出弹层', () {
    testWidgets('有蓝牙设备时切换音轨与 selectAudioOutput，无音画同步', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(_richSnapshot());
      final ctrl = EvTvPlayerController(
        session: session,
        skipOpeningOverlay: true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await session.close();
      });

      await tester.pumpWidget(_buildMenuHostHarness(ctrl));
      ctrl.openMenu(EvTvPlayerMenuKind.audio);
      await tester.pumpAndSettle();

      expect(find.text('音轨'), findsOneWidget);
      expect(find.text('声音输出'), findsOneWidget);
      expect(find.text('功放'), findsOneWidget);
      expect(find.text('TrueHD 5.1 · 原码直通'), findsOneWidget);
      expect(find.text('蓝牙耳机'), findsOneWidget);
      expect(find.text('WH-1000XM5 · 电视解码为 2.0'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_audio_menu_bt_settings')), findsNothing);
      expect(find.textContaining('音画同步'), findsNothing);
      expect(find.byType(EvTvPlayerMenuFooter), findsNothing);

      // Switch audio output to bluetooth
      await tester.tap(find.byKey(const Key('ev_tv_audio_output_bt_xm5')));
      await tester.pumpAndSettle();
      expect(session.selectedOutputs, ['bt_xm5']);

      // Switch audio track
      await tester.tap(find.byKey(const Key('ev_tv_audio_track_a_comm')));
      await tester.pumpAndSettle();
      expect(session.selectedAudios, ['a_comm']);
    });

    testWidgets('无蓝牙设备时展示连接蓝牙引导并调 openAudioOutputSettings，无音轨显示空态', (tester) async {
      configureTvTestViewport(tester);
      const hdmi = AudioOutputDevice(
        id: 'hdmi_1',
        name: '功放',
        kind: AudioOutputKind.hdmi,
      );
      final session = FakeTvPlaybackSession(
        _richSnapshot(
          audioTracks: const [],
          selectedAudioId: null,
          audioOutput: const AudioOutputSnapshot(
            switchingSupported: true,
            current: hdmi,
            devices: [hdmi],
            delivery: AudioDelivery.passthrough,
          ),
        ),
      );
      final ctrl = EvTvPlayerController(
        session: session,
        skipOpeningOverlay: true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await session.close();
      });

      await tester.pumpWidget(_buildMenuHostHarness(ctrl));
      ctrl.openMenu(EvTvPlayerMenuKind.audio);
      await tester.pumpAndSettle();

      expect(find.text('无可选音轨'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_audio_menu_bt_settings')), findsOneWidget);
      expect(find.text('连接蓝牙耳机…'), findsOneWidget);
      expect(find.text('未连接耳机 · 打开系统蓝牙设置'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_audio_menu_bt_settings')));
      await tester.pumpAndSettle();
      expect(session.openBtSettingsCalls, 1);
    });
  });

  group('C5.2.4 ↓ 自适应倍速弹层', () {
    testWidgets('六档横向胶囊单行不溢出，←/→ 到头停住，选 0.75× 生效', (tester) async {
      configureTvTestViewport(tester);
      final session = FakeTvPlaybackSession(_richSnapshot(playbackSpeed: 1.0));
      final ctrl = EvTvPlayerController(
        session: session,
        skipOpeningOverlay: true,
      );
      addTearDown(() async {
        ctrl.dispose();
        await session.close();
      });

      await tester.pumpWidget(_buildMenuHostHarness(ctrl));
      ctrl.openMenu(EvTvPlayerMenuKind.speed);
      await tester.pumpAndSettle();

      expect(find.byType(EvTvPlayerMenuFooter), findsNothing);
      for (final label in const ['0.5×', '0.75×', '1.0×', '1.25×', '1.5×', '2×']) {
        final f = find.text(label);
        expect(f, findsOneWidget);
        final rp = tester.renderObject<RenderParagraph>(f);
        expect(rp.didExceedMaxLines, isFalse, reason: '$label must not truncate');
      }

      // Clamp at left edge without closing
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
      }
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.speed);

      // Step right once to 0.75× and confirm
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.setSpeeds, [0.75]);
      expect(ctrl.activeMenu.value, EvTvPlayerMenuKind.none);
    });
  });

  group('C5.2.5 旧字号清零、双主题字号门禁与纸面深墨焦点', () {
    test('menus 4 个重构文件零 auxFont / bodyFont / displayFont 调用', () {
      const files = [
        'lib/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart',
        'lib/embyview/ui/tv/player/menus/ev_tv_subtitles_menu.dart',
        'lib/embyview/ui/tv/player/menus/ev_tv_audio_menu.dart',
        'lib/embyview/ui/tv/player/menus/ev_tv_speed_menu.dart',
      ];
      final legacy = RegExp(r'\b(auxFont|bodyFont|displayFont)\s*\(');
      for (final path in files) {
        final src = File(path).readAsStringSync();
        expect(
          legacy.allMatches(src),
          isEmpty,
          reason: '$path must have 0 legacy font calls',
        );
      }
    });

    for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
      testWidgets('${mode.name} 主题三大弹层通过 expectTvMinFont 与焦点对比度校验', (
        tester,
      ) async {
        configureTvTestViewport(tester);
        final session = FakeTvPlaybackSession(_richSnapshot());
        final ctrl = EvTvPlayerController(
          session: session,
          skipOpeningOverlay: true,
        );
        addTearDown(() async {
          ctrl.dispose();
          await session.close();
        });

        await tester.pumpWidget(_buildMenuHostHarness(ctrl, themeMode: mode));

        // 1. Subtitles menu
        ctrl.openMenu(EvTvPlayerMenuKind.subtitles);
        await tester.pumpAndSettle();
        expectTvMinFont(tester);
        if (mode == ThemeMode.paper) {
          _expectPaperDeepInkFocus(
            tester,
            find.byKey(const Key('ev_tv_sub_opt_sub_zh')),
          );
        }

        // 2. Audio menu
        ctrl.openMenu(EvTvPlayerMenuKind.audio);
        await tester.pumpAndSettle();
        expectTvMinFont(tester);
        if (mode == ThemeMode.paper) {
          _expectPaperDeepInkFocus(
            tester,
            find.byKey(const Key('ev_tv_audio_track_a_en')),
          );
        }

        // 3. Speed menu
        ctrl.openMenu(EvTvPlayerMenuKind.speed);
        await tester.pumpAndSettle();
        expectTvMinFont(tester);
        if (mode == ThemeMode.paper) {
          _expectPaperDeepInkFocus(
            tester,
            find.byKey(const Key('ev_tv_speed_opt_1.0')),
          );
        }
      });
    }
  });
}
