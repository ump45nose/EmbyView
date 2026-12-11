import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../../../contracts/common.dart';
import '../network/phone_cell_pill.dart';
import '../player/phone_player_controls.dart';
import '../player/phone_player_gestures.dart';
import '../player/phone_player_lookup.dart';
import '../player/phone_player_panels.dart';
import '../player/phone_player_subtitles.dart';
import 'phone_preview.dart';

const String _fixturesDir = String.fromEnvironment('EMBYVIEW_PHONE_FIXTURES');

ImageProvider<Object>? _fixtureImage(String kind, String id) {
  if (kIsWeb || _fixturesDir.isEmpty) return null;
  final ext = kind == 'l' ? 'png' : 'jpg';
  final file = File('$_fixturesDir/$kind/$id.$ext');
  if (!file.existsSync()) return null;
  return FileImage(file);
}

Widget _videoFrame({String kind = 'e', String id = '60735', double dim = 0.0}) {
  final provider = _fixtureImage(kind, id);
  return Stack(
    fit: StackFit.expand,
    children: [
      if (provider != null)
        Image(
          image: provider,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF141418)),
        )
      else
        const ColoredBox(color: Color(0xFF141418)),
      if (dim > 0) ColoredBox(color: Color.fromRGBO(0, 0, 0, dim)),
    ],
  );
}

const _kTitle = '绝命毒师';
const _kSubtitle = '第 3 季第 5 集 · 重操旧业';
const _kDuration = Duration(minutes: 48);
const _kIntro = TimeRange(start: Duration.zero, end: Duration(seconds: 98));

/// Registers all 6 landscape player preview states for stage 3 (C3.1).
void registerW31PlayerPreviews() {
  registerPhonePreview(
    'player',
    'controls',
    (_) => ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _videoFrame(),
          const PhonePlayerControlsOverlay(
            title: _kTitle,
            subtitle: _kSubtitle,
            isPlaying: true,
            position: Duration(minutes: 1, seconds: 10),
            duration: _kDuration,
            bufferedUntil: Duration(minutes: 5, seconds: 30),
            playbackSpeed: 1.0,
            introRange: _kIntro,
            showSkipIntro: true,
          ),
        ],
      ),
    ),
    landscape: true,
  );

  registerPhonePreview(
    'player',
    'seek',
    (_) => ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _videoFrame(),
          PhonePlayerSeekOverlay(
            title: _kTitle,
            subtitle: _kSubtitle,
            targetPosition: const Duration(minutes: 24, seconds: 30),
            delta: const Duration(minutes: 8, seconds: 12),
            duration: _kDuration,
            bufferedUntil: const Duration(minutes: 28, seconds: 50),
            introRange: _kIntro,
            thumbnail: _fixtureImage('e', '60736'),
          ),
        ],
      ),
    ),
    landscape: true,
  );

  registerPhonePreview(
    'player',
    'gesture',
    (_) => ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _videoFrame(),
          const PhonePlayerGestureHud(
            state: PhonePlayerGestureHudState(
              seekDeltaSeconds: -10,
              volumeLevel: 0.68,
            ),
          ),
        ],
      ),
    ),
    landscape: true,
  );

  registerPhonePreview(
    'player',
    'tracks',
    (_) => ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _videoFrame(dim: 0.45),
          const PhonePlayerSubtitleLayer(
            primaryText: '你确定要这么做吗？',
            secondaryText: 'Are you sure you want to do this?',
            panelOpen: true,
          ),
          const PhonePlayerTracksPanel(
            subtitlesOff: false,
            subtitleRows: [
              PhoneTrackRowData(
                id: 'zh_nas',
                title: '中文',
                meta: 'NAS · 同目录 srt',
                selected: true,
              ),
              PhoneTrackRowData(
                id: 'en_pgs',
                title: 'English',
                meta: '内嵌 · PGS',
                selected: false,
              ),
            ],
            audioRows: [
              PhoneTrackRowData(
                id: 'en_dts',
                title: 'English',
                meta: 'DTS-HD · 5.1 · 原声',
                selected: true,
              ),
            ],
            aiRow: PhoneAiSubtitleRowData(
              title: 'AI 中文',
              subtitle: '由英文翻译',
            ),
            showOverlayToggle: true,
            overlayEnabled: true,
            overlayLabel: '叠加 English',
            showSearchEntry: false,
          ),
        ],
      ),
    ),
    landscape: true,
  );

  registerPhonePreview(
    'player',
    'loading',
    (_) => ColoredBox(
      color: const Color(0xFF000000),
      child: PhonePlayerLoadingOverlay(
        title: _kTitle,
        subtitle: _kSubtitle,
        bufferPercent: 42,
        backdrop: _fixtureImage('b', '60077'),
        animate: false,
      ),
    ),
    landscape: true,
  );

  registerPhonePreview(
    'player',
    'error',
    (_) => ColoredBox(
      color: const Color(0xFF000000),
      child: PhonePlayerErrorOverlay(
        title: _kTitle,
        subtitle: _kSubtitle,
        reason: '直连地址过期 · 403 · 已重取 1 次',
        backdrop: _fixtureImage('b', '60077'),
      ),
    ),
    landscape: true,
  );

  registerPhonePreview(
    'player',
    'cell-pill',
    (_) => ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _videoFrame(id: '60734'),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.0, 0.30, 0.58, 1.0],
                  colors: [
                    Color.fromRGBO(0, 0, 0, 0.31),
                    Color.fromRGBO(0, 0, 0, 0.0),
                    Color.fromRGBO(0, 0, 0, 0.0),
                    Color.fromRGBO(0, 0, 0, 0.36),
                  ],
                ),
              ),
            ),
          ),
          const Positioned(
            top: 20,
            left: 20,
            right: 20,
            child: Center(
              child: PhoneCellPill(text: '移动网络 · 原画 · 约 6.3 GB / 时'),
            ),
          ),
          const PhonePlayerSubtitleLayer(
            primaryText: '我们得谈谈。',
            secondaryText: 'We need to talk.',
          ),
        ],
      ),
    ),
    landscape: true,
  );

  // Stage 6 (C6.5): word lookup, collected -> AnkiDroid, and AnkiDroid denied.
  PhonePlayerLookupCardData lookupData({
    required bool collected,
    double cardOpacity = 1.0,
  }) => PhonePlayerLookupCardData(
    word: 'ridge',
    phonetic: '/rɪdʒ/',
    partOfSpeech: 'n.',
    meaning: '山脊，山脉；狭长的隆起',
    examTags: const ['托福', '雅思', '六级', '考研'],
    sentenceMeaning: '城外那道高地的山脊线',
    collected: collected,
    hasOriginalClip: true,
    cardOpacity: cardOpacity,
  );

  Widget lookupPreviewFrame({
    required bool collected,
    double cardOpacity = 1.0,
    PhonePlayerCollectCapsuleKind? capsuleKind,
  }) {
    return ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _videoFrame(id: '20826', dim: 0.30),
          const PhonePlayerScrim(opacity: 0.5),
          const PhonePlayerSubtitleLayer(
            primaryText: 'We must cross that ridge before reinforcements arrive.',
            secondaryText: '我们必须在援军赶到前越过那道山脊。',
            lookupOpen: true,
            highlightedWord: 'ridge',
          ),
          if (capsuleKind == null)
            const PhonePlayerPausedHud()
          else
            PhonePlayerCollectCapsule(
              word: 'ridge',
              kind: capsuleKind,
            ),
          PhonePlayerLookupCard(
            data: lookupData(collected: collected, cardOpacity: cardOpacity),
            onSpeak: () {},
            onCollect: () {},
            onPlayOriginalClip: () {},
          ),
        ],
      ),
    );
  }

  registerPhonePreview(
    'player',
    'lookup',
    (_) => lookupPreviewFrame(collected: false),
    landscape: true,
  );

  registerPhonePreview(
    'player',
    'collected',
    (_) => lookupPreviewFrame(
      collected: true,
      cardOpacity: 0.45,
      capsuleKind: PhonePlayerCollectCapsuleKind.pushed,
    ),
    landscape: true,
  );

  registerPhonePreview(
    'player',
    'denied',
    (_) => lookupPreviewFrame(
      collected: true,
      cardOpacity: 1.0,
      capsuleKind: PhonePlayerCollectCapsuleKind.notAuthorized,
    ),
    landscape: true,
  );
}
