import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import 'phone_player_controls.dart';

/// Capsule variant shown after collecting a word in the phone player.
enum PhonePlayerCollectCapsuleKind {
  /// Pushed (or queued for push) to AnkiDroid (`U7-collected`).
  pushed,

  /// Saved to NAS, but AnkiDroid database permission is missing (`U7-denied`).
  notAuthorized,

  /// Saved to NAS, but AnkiDroid is not installed.
  notInstalled,

  /// Saved to NAS, but AnkiDroid has not completed first-run setup.
  needsSetup,

  /// Saved to NAS, but the AnkiDroid push round failed.
  pushFailed,

  /// Saved to NAS, but the AnkiDroid push round timed out (>5s).
  pushDeferred,

  /// Saved locally/NAS when no AnkiDroid service is active (e.g. desktop preview).
  savedLocal,
}

/// Pure presentation model for [PhonePlayerLookupCard].
@immutable
class PhonePlayerLookupCardData {
  const PhonePlayerLookupCardData({
    required this.word,
    this.phonetic = '',
    this.partOfSpeech = '',
    this.meaning = '',
    this.examTags = const <String>[],
    this.sentenceMeaning = '',
    this.aiNote = '',
    this.loading = false,
    this.error,
    this.collected = false,
    this.saving = false,
    this.hasOriginalClip = false,
    this.playingOriginalClip = false,
    this.cardOpacity = 1.0,
  });

  final String word;
  final String phonetic;
  final String partOfSpeech;
  final String meaning;
  final List<String> examTags;
  final String sentenceMeaning;
  final String aiNote;
  final bool loading;
  final String? error;
  final bool collected;
  final bool saving;
  final bool hasOriginalClip;
  final bool playingOriginalClip;
  final double cardOpacity;
}

/// Top-left paused pill shown while a word lookup card is open (`U7-lookup`).
class PhonePlayerPausedHud extends StatelessWidget {
  const PhonePlayerPausedHud({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Positioned(
      left: 20,
      top: 18,
      child: IgnorePointer(
        child: PhonePlayerGlass(
          key: const Key('phone_lookup_paused_hud'),
          height: 48,
          borderRadius: 24,
          color: const Color.fromRGBO(28, 28, 33, 0.46),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EvIcon(
                EvIcons.pause,
                size: 18,
                color: Color(0xFFF5F5F7),
              ),
              const SizedBox(width: 10),
              Text(
                '已暂停',
                style: theme.bodyStyle(
                  15,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFFF5F5F7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Top capsule shown after collecting a word (`U7-collected` / `U7-denied` /
/// AnkiDroid not installed / AnkiDroid needs setup).
class PhonePlayerCollectCapsule extends StatelessWidget {
  const PhonePlayerCollectCapsule({
    super.key,
    required this.word,
    required this.kind,
    this.onAuthorize,
    this.rightInset = 372,
  });

  final String word;
  final PhonePlayerCollectCapsuleKind kind;
  final VoidCallback? onAuthorize;
  final double rightInset;

  static String messageFor(String word, PhonePlayerCollectCapsuleKind kind) {
    return switch (kind) {
      PhonePlayerCollectCapsuleKind.pushed => '$word → AnkiDroid',
      PhonePlayerCollectCapsuleKind.notAuthorized => '已收 $word · AnkiDroid 未授权',
      PhonePlayerCollectCapsuleKind.notInstalled => '已收 $word · 装 AnkiDroid 后自动推送',
      PhonePlayerCollectCapsuleKind.needsSetup => '已收 $word · 请先打开一次 AnkiDroid',
      PhonePlayerCollectCapsuleKind.pushFailed => '已收 $word · AnkiDroid 推送失败',
      PhonePlayerCollectCapsuleKind.pushDeferred => '已收 $word · 稍后推送到 AnkiDroid',
      PhonePlayerCollectCapsuleKind.savedLocal => '已收 $word',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final showAuth = kind == PhonePlayerCollectCapsuleKind.notAuthorized;
    final (icon, iconColor) = switch (kind) {
      PhonePlayerCollectCapsuleKind.pushed => (
        EvIcons.push,
        const Color(0xFF30D158),
      ),
      PhonePlayerCollectCapsuleKind.savedLocal => (
        EvIcons.check,
        const Color(0xFF30D158),
      ),
      PhonePlayerCollectCapsuleKind.notAuthorized ||
      PhonePlayerCollectCapsuleKind.notInstalled ||
      PhonePlayerCollectCapsuleKind.needsSetup ||
      PhonePlayerCollectCapsuleKind.pushFailed ||
      PhonePlayerCollectCapsuleKind.pushDeferred => (
        EvIcons.alert,
        const Color(0xFFFF9F0A),
      ),
    };
    final message = messageFor(word, kind);

    return Positioned(
      top: 20,
      left: 16,
      right: rightInset > 0 ? rightInset : 16,
      child: Center(
        child: PhonePlayerGlass(
          key: Key('phone_collect_capsule_${kind.name}'),
          height: 48,
          borderRadius: 24,
          color: const Color.fromRGBO(28, 28, 33, 0.78),
          padding: EdgeInsets.fromLTRB(16, 0, showAuth ? 8 : 20, 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(icon, size: 20, color: iconColor),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  message,
                  key: const Key('phone_collect_capsule_text'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(
                    15,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFFF5F5F7),
                  ),
                ),
              ),
              if (showAuth) ...[
                const SizedBox(width: 10),
                GestureDetector(
                  key: const Key('phone_collect_capsule_authorize'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onAuthorize,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F7),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '授权',
                      style: theme.bodyStyle(
                        15,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF0B0B0D),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Right-hand word lookup card in the phone landscape player (`U7-lookup`,
/// `U7-collected`, `U7-denied`).
class PhonePlayerLookupCard extends StatelessWidget {
  const PhonePlayerLookupCard({
    super.key,
    required this.data,
    this.onSpeak,
    this.onCollect,
    this.onPlayOriginalClip,
  });

  final PhonePlayerLookupCardData data;
  final VoidCallback? onSpeak;
  final VoidCallback? onCollect;
  final VoidCallback? onPlayOriginalClip;

  static const double cardWidth = 360;
  static const double cardMargin = 12;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final resolvedWidth = math.min(cardWidth, math.max(260.0, screenWidth - 48));
    final canPlayClip = data.hasOriginalClip && onPlayOriginalClip != null;
    final canCollect = !data.saving && onCollect != null;

    return Positioned(
      top: cardMargin,
      right: cardMargin,
      bottom: cardMargin,
      width: resolvedWidth,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        opacity: data.cardOpacity.clamp(0.0, 1.0),
        child: PhonePlayerGlass(
          key: const Key('phone_player_lookup_card'),
          borderRadius: 22,
          color: const Color.fromRGBO(28, 28, 33, 0.74),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: word + phonetic + pos + speak button
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 6,
                      children: [
                        Text(
                          data.word,
                          key: const Key('phone_lookup_word'),
                          style: theme.bodyStyle(
                            30,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFF5F5F7),
                            height: 1.15,
                          ),
                        ),
                        if (data.phonetic.isNotEmpty)
                          Text(
                            data.phonetic,
                            key: const Key('phone_lookup_phonetic'),
                            style: theme.bodyStyle(
                              17,
                              fontWeight: FontWeight.w400,
                              color: const Color.fromRGBO(235, 235, 245, 0.70),
                            ),
                          ),
                        if (data.partOfSpeech.isNotEmpty)
                          DecoratedBox(
                            key: const Key('phone_lookup_pos'),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color.fromRGBO(255, 255, 255, 0.30),
                              ),
                            ),
                            child: SizedBox(
                              height: 24,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: Center(
                                  widthFactor: 1.0,
                                  child: Text(
                                    data.partOfSpeech,
                                    style: theme.bodyStyle(
                                      14,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFFFFFFFF),
                                      height: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    label: '朗读',
                    button: true,
                    child: GestureDetector(
                      key: const Key('phone_lookup_speak_btn'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onSpeak,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.fromRGBO(255, 255, 255, 0.12),
                        ),
                        alignment: Alignment.center,
                        child: const EvIcon(
                          EvIcons.vol,
                          size: 22,
                          color: Color(0xFFFFFFFF),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              // Body: meaning, exam tags, sentence translation
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 10, bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (data.loading)
                        Text(
                          '正在查词…',
                          key: const Key('phone_lookup_loading'),
                          style: theme.bodyStyle(
                            15,
                            color: const Color.fromRGBO(235, 235, 245, 0.70),
                          ),
                        )
                      else if (data.error != null && data.error!.isNotEmpty)
                        Text(
                          data.error!,
                          key: const Key('phone_lookup_error'),
                          style: theme.bodyStyle(
                            15,
                            color: const Color(0xFFFF6961),
                            height: 1.4,
                          ),
                        )
                      else ...[
                        if (data.meaning.isNotEmpty)
                          Text(
                            data.meaning,
                            key: const Key('phone_lookup_meaning'),
                            style: theme.bodyStyle(
                              18,
                              fontWeight: FontWeight.w400,
                              color: const Color(0xFFF5F5F7),
                              height: 1.4,
                            ),
                          ),
                        if (data.examTags.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            key: const Key('phone_lookup_tags'),
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final tag in data.examTags)
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color.fromRGBO(255, 255, 255, 0.22),
                                    ),
                                  ),
                                  child: SizedBox(
                                    height: 24,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      child: Center(
                                        widthFactor: 1.0,
                                        child: Text(
                                          tag,
                                          style: theme.bodyStyle(
                                            14,
                                            fontWeight: FontWeight.w600,
                                            color: const Color.fromRGBO(235, 235, 245, 0.85),
                                            height: 1.0,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (data.sentenceMeaning.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Text.rich(
                            key: const Key('phone_lookup_sentence'),
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '本句\u3000',
                                  style: theme.bodyStyle(
                                    15,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFFFFFFF),
                                    height: 1.4,
                                  ),
                                ),
                                TextSpan(
                                  text: data.sentenceMeaning,
                                  style: theme.bodyStyle(
                                    15,
                                    fontWeight: FontWeight.w400,
                                    color: const Color.fromRGBO(235, 235, 245, 0.75),
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else if (data.aiNote.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Text(
                            data.aiNote,
                            key: const Key('phone_lookup_ai_note'),
                            style: theme.bodyStyle(
                              14,
                              color: const Color.fromRGBO(235, 235, 245, 0.55),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),

              // Bottom action bar: collect button + original clip button
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      label: data.collected ? '已收' : '收词',
                      button: true,
                      enabled: canCollect,
                      child: GestureDetector(
                        key: const Key('phone_lookup_collect_btn'),
                        behavior: HitTestBehavior.opaque,
                        onTap: canCollect ? onCollect : null,
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          decoration: BoxDecoration(
                            color: data.collected
                                ? const Color.fromRGBO(255, 255, 255, 0.14)
                                : const Color(0xFFF5F5F7),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              EvIcon(
                                data.collected ? EvIcons.check : EvIcons.plus,
                                size: 20,
                                color: data.collected
                                    ? const Color(0xFFF5F5F7)
                                    : const Color(0xFF0B0B0D),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                data.collected ? '已收' : '收词',
                                style: theme.bodyStyle(
                                  16,
                                  fontWeight: FontWeight.w600,
                                  color: data.collected
                                      ? const Color(0xFFF5F5F7)
                                      : const Color(0xFF0B0B0D),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Semantics(
                    label: '原声',
                    button: true,
                    enabled: canPlayClip,
                    child: Opacity(
                      opacity: canPlayClip ? 1.0 : 0.42,
                      child: GestureDetector(
                        key: const Key('phone_lookup_clip_btn'),
                        behavior: HitTestBehavior.opaque,
                        onTap: canPlayClip ? onPlayOriginalClip : null,
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          decoration: BoxDecoration(
                            color: const Color.fromRGBO(255, 255, 255, 0.14),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const EvIcon(
                                EvIcons.play,
                                size: 18,
                                color: Color(0xFFF5F5F7),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '原声',
                                style: theme.bodyStyle(
                                  16,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFFF5F5F7),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
