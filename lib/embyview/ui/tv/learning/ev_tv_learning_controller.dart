import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

const Object _kKeep = Object();

/// Jumps to [entry]'s clip: seeks + resumes in-place for the current film, or
/// replaces the active player target via [EvPlayer.replaceActiveTarget] for another film.
void evTvJumpToVocabClip(BuildContext? fallbackContext, EvTvPlayerController c, VocabEntry entry) {
  if (entry.itemId.isEmpty) return;
  if (entry.itemId == c.snapshot.value.target.itemId) {
    unawaited(c.seekTo(entry.timestamp));
    unawaited(c.session.resume());
    return;
  }
  final target = PlayTarget(itemId: entry.itemId, startAt: entry.timestamp, episodeNumber: entry.episodeNumber);
  if (c.onReplaceTarget?.call(target) == true) return;
  if (fallbackContext != null && fallbackContext.mounted) {
    if (EvPlayer.replaceActiveTarget(fallbackContext, c.session, target)) return;
    final open = c.services?.openPlayer;
    if (open != null) unawaited(open(fallbackContext, target));
  }
}

/// Formats a cue or playback timestamp as `MM:SS` or `H:MM:SS`.
String evTvFormatCueTime(Duration d) {
  final secs = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = secs ~/ 3600, m = (secs % 3600) ~/ 60, s = secs % 60;
  final mm = m.toString().padLeft(2, '0'), ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// Immutable state for the floating TV word lookup card.
@immutable
class EvTvLearningLookupState {
  const EvTvLearningLookupState({
    required this.word, this.cue, this.loading = false, this.fastResult,
    this.aiResult, this.aiLoading = false, this.aiError, this.sentenceAnalysis, this.error,
  });

  final String word;
  final BilingualCue? cue;
  final bool loading, aiLoading;
  final WordLookupResult? fastResult, aiResult;
  final SentenceAnalysisResult? sentenceAnalysis;
  final String? aiError, error;

  String get displayWord => fastResult?.lemma.isNotEmpty == true
      ? fastResult!.lemma : (aiResult?.lemma.isNotEmpty == true ? aiResult!.lemma : word);
  String get phonetic => fastResult?.phonetic.isNotEmpty == true ? fastResult!.phonetic : (aiResult?.phonetic ?? '');
  String get partOfSpeech => fastResult?.partOfSpeech.isNotEmpty == true ? fastResult!.partOfSpeech : (aiResult?.partOfSpeech ?? '');

  EvTvLearningLookupState copyWith({
    bool? loading, bool? aiLoading, Object? fastResult = _kKeep, Object? aiResult = _kKeep,
    Object? aiError = _kKeep, Object? sentenceAnalysis = _kKeep, Object? error = _kKeep,
  }) => EvTvLearningLookupState(
    word: word, cue: cue, loading: loading ?? this.loading, aiLoading: aiLoading ?? this.aiLoading,
    fastResult: identical(fastResult, _kKeep) ? this.fastResult : fastResult as WordLookupResult?,
    aiResult: identical(aiResult, _kKeep) ? this.aiResult : aiResult as WordLookupResult?,
    aiError: identical(aiError, _kKeep) ? this.aiError : aiError as String?,
    sentenceAnalysis: identical(sentenceAnalysis, _kKeep) ? this.sentenceAnalysis : sentenceAnalysis as SentenceAnalysisResult?,
    error: identical(error, _kKeep) ? this.error : error as String?,
  );
}

/// Per-[EvTvPlayerController] TV Foreign Language Learning coordinator.
class EvTvLearningController {
  EvTvLearningController._(this.player) {
    player.addDisposeHook(_dispose);
  }

  static final Expando<EvTvLearningController> _byPlayer = Expando<EvTvLearningController>('ev_tv_learning');
  static EvTvLearningController of(EvTvPlayerController player) => _byPlayer[player] ??= EvTvLearningController._(player);

  final EvTvPlayerController player;
  final ValueNotifier<List<BilingualCue>> cues = ValueNotifier(const []);
  final ValueNotifier<int> activeCueIndex = ValueNotifier(-1), focusedWordIndex = ValueNotifier(0), vocabVersion = ValueNotifier(0);
  final ValueNotifier<BilingualCue?> displayCue = ValueNotifier(null);
  final ValueNotifier<LearningMaskMode> maskMode = ValueNotifier(LearningMaskMode.foreignOnly);
  final ValueNotifier<bool> peeking = ValueNotifier(false), autoPause = ValueNotifier(false), wordSelectActive = ValueNotifier(false), voiceLookupOpen = ValueNotifier(false), vocabOpen = ValueNotifier(false);
  final ValueNotifier<String?> loopingCueId = ValueNotifier(null);
  final ValueNotifier<EvTvLearningLookupState?> lookup = ValueNotifier(null);

  EmbyViewLearning? get learning => player.services?.learning;
  EmbyViewPreferences? get preferences => player.services?.preferences;
  VoiceInput? get voice => player.services?.voice;
  Set<ExamTag> get focusTags => preferences?.current.learningFocusTags ?? defaultLearningFocusTags;
  List<VocabEntry> get vocab => learning?.vocab ?? const [];
  bool get isDisposed => _disposed;

  int _hosts = 0, _lastGeneration = -1, _lookupSeq = 0;
  bool _attached = false, _disposed = false, _pausedByWordSelect = false, _pausedByVocab = false;
  String? _lastSelectedSubId, _autoPausedCueId, _lastPlayingCueId, _lastPrimaryLang, _lastSecondaryLang;
  List<SubtitleCue>? _lastPrimaryCues, _lastSecondaryCues;
  LiveNativeSubtitleCue? _lastNativeCue;
  List<BilingualCue> _documentCues = const [];
  final List<BilingualCue> _liveCues = [];
  BilingualCue? _currentLiveCue;
  int? _pendingCueIndex;
  DateTime? _pendingCueSetAt, _lastLoopSeekAt;
  Duration? _lastLoopSeekPos;
  StreamSubscription<List<VocabEntry>>? _vocabSub;

  void attachHost() { if (!_disposed && ++_hosts == 1 && !_attached) _attach(); }
  void detachHost() { if (!_disposed && _hosts > 0 && --_hosts == 0 && _attached) _detach(); }

  void _syncLearningModal() {
    if (!player.isDisposed) {
      player.learningModalActive.value = wordSelectActive.value || vocabOpen.value;
    }
  }

  void _attach() {
    _attached = true;
    player.snapshot.addListener(_syncFromPlayer);
    player.subtitleSnapshot.addListener(_syncFromPlayer);
    player.subtitleTimeOffset.addListener(_syncFromPlayer);
    player.learningMode.addListener(_onLearningModeChanged);
    _vocabSub = learning?.vocabChanges.listen((_) { if (_attached && !_disposed) vocabVersion.value++; });
    if (learning != null) unawaited(learning!.load().catchError((_) {}));
    _syncFromPlayer();
    _onLearningModeChanged();
  }

  void _detach() {
    _attached = false;
    player.snapshot.removeListener(_syncFromPlayer);
    player.subtitleSnapshot.removeListener(_syncFromPlayer);
    player.subtitleTimeOffset.removeListener(_syncFromPlayer);
    player.learningMode.removeListener(_onLearningModeChanged);
    unawaited(_vocabSub?.cancel()); _vocabSub = null;
    if (player.learningKeyHook == handleHiddenControlsKey) player.learningKeyHook = null;
    if (player.learningBackHook == handleBack) player.learningBackHook = null;
    if (!player.isDisposed && player.learningModalActive.value) {
      player.learningModalActive.value = false;
    }
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    _hosts = 0;
    if (_attached) _detach();
    for (final n in <ChangeNotifier>[
      cues, activeCueIndex, displayCue, maskMode, peeking, autoPause, loopingCueId,
      wordSelectActive, focusedWordIndex, lookup, voiceLookupOpen, vocabOpen, vocabVersion,
    ]) { n.dispose(); }
  }

  void _onLearningModeChanged() {
    if (_disposed) return;
    if (player.learningMode.value) {
      player.learningKeyHook = handleHiddenControlsKey;
      player.learningBackHook = handleBack;
      if (learning != null) unawaited(learning!.load().catchError((_) {}));
      _syncFromPlayer();
    } else {
      if (player.learningKeyHook == handleHiddenControlsKey) player.learningKeyHook = null;
      if (player.learningBackHook == handleBack) player.learningBackHook = null;
      _resetInteractiveState(resume: false);
      loopingCueId.value = null; _pendingCueIndex = null; _autoPausedCueId = null;
    }
  }

  String? get foreignLanguageHint {
    final play = player.snapshot.value;
    final pri = play.subtitleTracks.where((t) => t.id == play.selectedSubtitleId).firstOrNull;
    final sec = play.subtitleTracks.where((t) => t.id == play.secondarySubtitleId).firstOrNull;
    if (pri != null && !isChineseLanguageCode(pri.language)) return pri.language;
    if (sec != null && !isChineseLanguageCode(sec.language)) return sec.language;
    return pri?.language ?? sec?.language;
  }

  String _currentMediaTitle() {
    final snap = player.snapshot.value, item = snap.item;
    final series = item?.seriesName?.trim() ?? '', title = item?.title.trim() ?? '';
    return series.isNotEmpty ? series : (title.isNotEmpty ? title : snap.target.itemId);
  }

  void _syncFromPlayer() {
    if (_disposed) return;
    final play = player.snapshot.value, sub = player.subtitleSnapshot.value;
    if (_lastGeneration >= 0 && _lastGeneration != play.generation) {
      _documentCues = const []; _liveCues.clear(); _currentLiveCue = null; _lastNativeCue = null;
      _lastPrimaryCues = _lastSecondaryCues = null; _lastSelectedSubId = null;
      _pendingCueIndex = null; _autoPausedCueId = _lastPlayingCueId = null; loopingCueId.value = null;
      _resetInteractiveState(resume: false);
    }
    _lastGeneration = play.generation;

    if (play.selectedSubtitleId != _lastSelectedSubId) {
      _lastSelectedSubId = play.selectedSubtitleId;
      _liveCues.clear(); _currentLiveCue = null; _lastNativeCue = null; _pendingCueIndex = null;
    }

    final validSub = sub != null && sub.generation == play.generation ? sub : null;
    final priCues = validSub?.cues, secCues = validSub?.secondaryCues;
    final priTr = play.subtitleTracks.where((t) => t.id == play.selectedSubtitleId).firstOrNull;
    final secTr = play.subtitleTracks.where((t) => t.id == play.secondarySubtitleId).firstOrNull;
    final priLang = priTr?.language ?? priTr?.name, secLang = secTr?.language ?? secTr?.name;

    var cuesChanged = false;
    if (!identical(priCues, _lastPrimaryCues) || !identical(secCues, _lastSecondaryCues) ||
        priLang != _lastPrimaryLang || secLang != _lastSecondaryLang) {
      _lastPrimaryCues = priCues; _lastSecondaryCues = secCues; _lastPrimaryLang = priLang; _lastSecondaryLang = secLang;
      _documentCues = buildBilingualCues(primaryCues: priCues, secondaryCues: secCues, primaryLanguage: priLang, secondaryLanguage: secLang);
      cuesChanged = true;
    }

    final nativeCue = play.liveNativeSubtitle;
    if (!identical(nativeCue, _lastNativeCue)) {
      _lastNativeCue = nativeCue;
      if (nativeCue == null) {
        if (_currentLiveCue != null) { _currentLiveCue = null; if (_documentCues.isEmpty) cuesChanged = true; }
      } else {
        final built = _fromNativeCue(nativeCue, priLang, secLang);
        _currentLiveCue = built;
        if (built != null) {
          final i = _liveCues.indexWhere((c) => c.id == built.id);
          if (i >= 0) { _liveCues[i] = built; } else { _liveCues..add(built)..sort((a, b) => a.start.compareTo(b.start)); }
        }
        if (_documentCues.isEmpty) cuesChanged = true;
      }
    }

    final list = _documentCues.isNotEmpty ? _documentCues : List<BilingualCue>.unmodifiable(_liveCues);
    if (cuesChanged || list.length != cues.value.length) {
      cues.value = list;
      if (loopingCueId.value != null && !list.any((c) => c.id == loopingCueId.value)) loopingCueId.value = null;
    }

    final effPos = player.effectiveSubtitlePosition;
    final resolvedIdx = activeBilingualCueIndex(list, effPos);
    if (_pendingCueIndex != null) {
      final pIdx = _pendingCueIndex!;
      if (pIdx < 0 || pIdx >= list.length || resolvedIdx == pIdx ||
          (_pendingCueSetAt != null && play.phase == PlaybackPhase.playing &&
              player.clock().difference(_pendingCueSetAt!) > const Duration(milliseconds: 900) && resolvedIdx >= 0)) {
        _pendingCueIndex = null;
      }
    }

    final effectiveIdx = _pendingCueIndex ?? resolvedIdx;
    if (effectiveIdx != activeCueIndex.value) {
      activeCueIndex.value = effectiveIdx;
      if (!wordSelectActive.value && peeking.value) peeking.value = false;
    }

    final nextDisplay = wordSelectActive.value && displayCue.value != null
        ? displayCue.value
        : ((effectiveIdx >= 0 && effectiveIdx < list.length)
            ? list[effectiveIdx]
            : (_documentCues.isEmpty ? _currentLiveCue : null));
    if (nextDisplay?.id != displayCue.value?.id || nextDisplay?.foreignText != displayCue.value?.foreignText ||
        nextDisplay?.translation != displayCue.value?.translation) {
      displayCue.value = nextDisplay;
    }

    if (player.learningMode.value && play.phase == PlaybackPhase.playing && !wordSelectActive.value && !vocabOpen.value) {
      _enforceLoopAndAutoPause(effPos, list, resolvedIdx);
    }
  }

  BilingualCue? _fromNativeCue(LiveNativeSubtitleCue cue, String? priLang, String? secLang) {
    final pRaw = cue.primaryText?.trim() ?? '', sRaw = cue.secondaryText?.trim() ?? '';
    if (pRaw.isEmpty && sRaw.isEmpty) return null;
    final end = cue.end > cue.start ? cue.end : cue.start + const Duration(seconds: 3);
    if (pRaw.isNotEmpty && sRaw.isNotEmpty) {
      final pZh = isChineseLanguageCode(priLang), sZh = isChineseLanguageCode(secLang);
      final foreign = cleanSubtitleCueText(pZh && !sZh ? sRaw : pRaw);
      final trans = cleanSubtitleCueText(pZh && !sZh ? pRaw : sRaw);
      return foreign.isEmpty ? null : BilingualCue(id: cue.id, start: cue.start, end: end, foreignText: foreign, translation: trans.isEmpty ? null : trans);
    }
    final split = splitBilingualLines(pRaw.isNotEmpty ? pRaw : sRaw);
    return split.foreign.isEmpty ? null : BilingualCue(id: cue.id, start: cue.start, end: end, foreignText: split.foreign, translation: split.translation);
  }

  Duration _cueSeekTarget(Duration cueStart) {
    final target = cueStart + player.subtitleTimeOffset.value;
    return target.isNegative ? Duration.zero : target;
  }

  void _enforceLoopAndAutoPause(Duration effPos, List<BilingualCue> list, int resolvedIdx) {
    final loopId = loopingCueId.value;
    if (loopId != null) {
      final loopCue = list.where((c) => c.id == loopId).firstOrNull;
      if (loopCue != null && effPos >= loopCue.end - const Duration(milliseconds: 60)) {
        final now = player.clock(), target = _cueSeekTarget(loopCue.start);
        if (_lastLoopSeekAt == null || _lastLoopSeekPos != target || now.difference(_lastLoopSeekAt!) > const Duration(milliseconds: 250)) {
          _lastLoopSeekAt = now; _lastLoopSeekPos = target;
          scheduleMicrotask(() { if (_attached && !_disposed) unawaited(player.session.seek(target)); });
        }
      }
      return;
    }
    if (!autoPause.value) return;
    final cue = (resolvedIdx >= 0 && resolvedIdx < list.length) ? list[resolvedIdx] : null;
    if (cue != null) {
      _lastPlayingCueId = cue.id;
      if (_autoPausedCueId != null && _autoPausedCueId != cue.id) _autoPausedCueId = null;
      if (effPos >= cue.end - const Duration(milliseconds: 80) && _autoPausedCueId != cue.id) {
        _autoPausedCueId = cue.id;
        scheduleMicrotask(() { if (_attached && !_disposed) unawaited(player.session.pause()); });
      }
    } else if (_lastPlayingCueId != null && _autoPausedCueId != _lastPlayingCueId) {
      final prev = list.where((c) => c.id == _lastPlayingCueId).firstOrNull;
      if (prev != null && effPos >= prev.end && effPos - prev.end < const Duration(milliseconds: 500)) {
        _autoPausedCueId = prev.id;
        scheduleMicrotask(() { if (_attached && !_disposed) unawaited(player.session.pause()); });
      }
    }
  }

  int _anchorCueIndex(List<BilingualCue> list) {
    if (_pendingCueIndex != null && _pendingCueIndex! >= 0 && _pendingCueIndex! < list.length) return _pendingCueIndex!;
    final pos = player.effectiveSubtitlePosition, active = activeBilingualCueIndex(list, pos);
    return active >= 0 ? active : nearestBilingualCueIndex(list, pos);
  }

  void previousCue() {
    player.reportActivity();
    final list = cues.value;
    if (list.isEmpty) { player.showToast('当前没有可跳转的字幕句', icon: EvIcons.warn, bottomDu: 475); return; }
    final active = _pendingCueIndex ?? activeBilingualCueIndex(list, player.effectiveSubtitlePosition);
    final anchor = _anchorCueIndex(list);
    final int target;
    final bool boundary;
    if (anchor < 0) { target = 0; boundary = false; }
    else if (_pendingCueIndex == null && active < 0) { target = anchor; boundary = false; }
    else if (anchor > 0) { target = anchor - 1; boundary = false; }
    else { target = 0; boundary = true; }
    _jumpToCueIndex(target, label: boundary ? '已是第一句' : '上一句', icon: EvIcons.prev);
  }

  void nextCue() {
    player.reportActivity();
    final list = cues.value;
    if (list.isEmpty) { player.showToast('当前没有可跳转的字幕句', icon: EvIcons.warn, bottomDu: 475); return; }
    final anchor = _anchorCueIndex(list);
    final target = anchor < 0 ? 0 : (anchor < list.length - 1 ? anchor + 1 : list.length - 1);
    final boundary = anchor >= list.length - 1;
    _jumpToCueIndex(target, label: boundary ? '已是最后一句' : '下一句', icon: EvIcons.next);
  }

  void repeatCurrentCue({bool toggleLoop = true}) {
    player.reportActivity();
    final list = cues.value;
    if (list.isEmpty) { player.showToast('当前没有可复读的字幕句', icon: EvIcons.warn, bottomDu: 475); return; }
    final anchor = _anchorCueIndex(list), idx = anchor < 0 ? 0 : anchor, cue = list[idx];
    if (toggleLoop) {
      final wasLooping = loopingCueId.value == cue.id;
      loopingCueId.value = wasLooping ? null : cue.id;
      _jumpToCueIndex(idx, label: wasLooping ? '重播本句' : '单句复读', icon: EvIcons.repeat);
    } else {
      _jumpToCueIndex(idx, label: '重播本句', icon: EvIcons.repeat);
    }
  }

  void _jumpToCueIndex(int idx, {required String label, required EvIconData icon}) {
    final cue = cues.value[idx];
    _pendingCueIndex = idx; _pendingCueSetAt = player.clock();
    _autoPausedCueId = null; _lastPlayingCueId = cue.id;
    if (loopingCueId.value != null && icon != EvIcons.repeat) loopingCueId.value = cue.id;
    activeCueIndex.value = idx; displayCue.value = cue; peeking.value = false;
    final target = _cueSeekTarget(cue.start);
    unawaited(player.session.seek(target));
    player.showToast('$label · ${evTvFormatCueTime(target)}', icon: icon, bottomDu: 475);
  }

  void toggleAutoPause() {
    player.reportActivity(); autoPause.value = !autoPause.value; _autoPausedCueId = null;
    player.showToast(autoPause.value ? '已开启句末自动暂停' : '已关闭句末自动暂停', bottomDu: 475);
  }

  void setMaskMode(LearningMaskMode mode) { player.reportActivity(); maskMode.value = mode; peeking.value = false; }

  void cycleMaskMode() {
    const order = [LearningMaskMode.foreignOnly, LearningMaskMode.blind, LearningMaskMode.bilingual];
    final next = order[(order.indexOf(maskMode.value) + 1) % order.length];
    setMaskMode(next);
    player.showToast(switch (next) {
      LearningMaskMode.foreignOnly => '遮罩译文 · 点偷看显示中文',
      LearningMaskMode.blind => '盲听模式 · 点偷看显示双语',
      LearningMaskMode.bilingual => '双语显示',
    }, bottomDu: 475);
  }

  void togglePeeking() { player.reportActivity(); peeking.value = !peeking.value; }

  List<LearningToken> currentWordTokens() {
    final cue = displayCue.value ?? _fallbackCue();
    return cue == null ? const [] : [for (final t in tokenizeLearningText(cue.foreignText)) if (t.isWord) t];
  }

  BilingualCue? _fallbackCue() {
    final list = cues.value;
    if (list.isEmpty) return _currentLiveCue;
    final idx = _anchorCueIndex(list);
    return idx >= 0 && idx < list.length ? list[idx] : list.first;
  }

  void enterWordSelect({int? initialWordIndex}) {
    player.reportActivity();
    final cue = displayCue.value ?? _fallbackCue();
    if (cue == null) { player.showToast('当前没有可选字幕句', icon: EvIcons.warn, bottomDu: 475); return; }
    final words = [for (final t in tokenizeLearningText(cue.foreignText)) if (t.isWord) t];
    if (words.isEmpty) { player.showToast('当前句没有可选单词', icon: EvIcons.warn, bottomDu: 475); return; }
    displayCue.value = cue;
    peeking.value = true;
    final idx = (initialWordIndex ?? 0).clamp(0, words.length - 1);
    focusedWordIndex.value = idx;
    wordSelectActive.value = true;
    _syncLearningModal();
    if (player.snapshot.value.phase == PlaybackPhase.playing) { _pausedByWordSelect = true; unawaited(player.session.pause()); }
    unawaited(lookupWord(words[idx].lookupWord ?? words[idx].text, cue: cue));
  }

  bool stepWord(int delta) {
    final words = currentWordTokens(), next = focusedWordIndex.value + delta;
    if (words.isEmpty || next < 0 || next >= words.length) return false;
    focusedWordIndex.value = next;
    unawaited(lookupWord(words[next].lookupWord ?? words[next].text, cue: displayCue.value));
    return true;
  }

  void exitWordSelect({bool resume = true}) => _resetInteractiveState(resume: resume && _pausedByWordSelect);

  void _resetInteractiveState({required bool resume}) {
    _lookupSeq++; voiceLookupOpen.value = false; lookup.value = null; wordSelectActive.value = false;
    focusedWordIndex.value = 0; peeking.value = false; _pausedByWordSelect = false;
    _syncLearningModal();
    if (resume) unawaited(player.session.resume());
  }

  void openVoiceLookup() { player.reportActivity(); if (!wordSelectActive.value) enterWordSelect(); voiceLookupOpen.value = true; }
  void closeVoiceLookup() => voiceLookupOpen.value = false;

  Future<void> lookupSpokenWord(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    voiceLookupOpen.value = false;
    final words = currentWordTokens(), norm = normalizeLearningWord(trimmed);
    final match = words.indexWhere((t) => normalizeLearningWord(t.lookupWord ?? t.text) == norm);
    if (match >= 0) focusedWordIndex.value = match;
    await lookupWord(trimmed, cue: displayCue.value ?? _fallbackCue());
  }

  Future<void> lookupWord(String rawWord, {BilingualCue? cue}) async {
    final trimmed = rawWord.trim();
    if (trimmed.isEmpty) return;
    final seq = ++_lookupSeq, targetCue = cue ?? displayCue.value, svc = learning;
    lookup.value = EvTvLearningLookupState(word: trimmed, cue: targetCue, loading: true);
    if (svc == null) { lookup.value = lookup.value?.copyWith(loading: false, error: '当前未启用学习服务'); return; }
    try {
      final fast = await svc.lookupWordFast(trimmed, language: foreignLanguageHint);
      if (_disposed || seq != _lookupSeq) return;
      if (fast != null) {
        lookup.value = lookup.value?.copyWith(loading: false, fastResult: fast, error: null);
      } else {
        lookup.value = lookup.value?.copyWith(loading: false, fastResult: null, error: '本地词典未收录，可点「AI 讲解」查看语境释义');
      }
    } catch (e) {
      if (_disposed || seq != _lookupSeq) return;
      lookup.value = lookup.value?.copyWith(loading: false, error: e is EmbyViewFailure ? e.reason : '本地词典查询失败，可点「AI 讲解」');
    }
  }

  Future<void> requestAiExplain() async {
    final cur = lookup.value, svc = learning;
    if (_disposed || cur == null || svc == null || cur.aiLoading) return;
    final seq = _lookupSeq;
    lookup.value = cur.copyWith(aiLoading: true, aiError: null);
    try {
      final ai = await svc.lookupWord(cur.word, sentence: cur.cue?.foreignText ?? cur.word, translation: cur.cue?.translation, language: foreignLanguageHint, mediaTitle: _currentMediaTitle());
      SentenceAnalysisResult? analysis;
      if (cur.cue != null && cur.cue!.foreignText.trim().isNotEmpty) {
        try { analysis = await svc.analyzeSentence(cur.cue!.foreignText, translation: cur.cue!.translation, language: foreignLanguageHint, mediaTitle: _currentMediaTitle()); } catch (_) {}
      }
      if (_disposed || seq != _lookupSeq) return;
      lookup.value = lookup.value?.copyWith(aiLoading: false, aiResult: ai, sentenceAnalysis: analysis, error: null, aiError: null);
    } catch (e) {
      if (_disposed || seq != _lookupSeq) return;
      lookup.value = lookup.value?.copyWith(
        aiLoading: false,
        aiError: e is EmbyViewFailure ? e.reason : 'AI 讲解不可用，请检查设置',
      );
    }
  }

  bool isWordSaved(String word) {
    final svc = learning;
    if (svc == null) return false;
    if (svc.containsWord(word)) return true;
    final st = lookup.value;
    return st != null && normalizeLearningWord(st.word) == normalizeLearningWord(word) && st.displayWord.isNotEmpty && svc.containsWord(st.displayWord);
  }

  Future<bool> toggleSaveCurrentWord() async {
    final st = lookup.value, svc = learning;
    if (st == null || svc == null) return false;
    final targetWord = st.displayWord.trim().isNotEmpty ? st.displayWord.trim() : st.word.trim();
    final existing = svc.findWord(targetWord) ?? svc.findWord(st.word);
    if (existing != null) { await svc.removeVocab(existing.id); vocabVersion.value++; return false; }
    final play = player.snapshot.value, now = player.clock().toUtc();
    var entry = VocabEntry(
      id: '${play.target.itemId}_${normalizeLearningWord(targetWord)}_${now.microsecondsSinceEpoch}',
      kind: VocabKind.word, word: targetWord, phonetic: st.phonetic, partOfSpeech: st.partOfSpeech,
      meaning: st.fastResult?.commonMeaning.isNotEmpty == true ? st.fastResult!.commonMeaning : (st.fastResult?.contextMeaning ?? st.aiResult?.contextMeaning ?? ''),
      sentenceForeign: st.cue?.foreignText ?? targetWord, sentenceTranslation: st.cue?.translation,
      itemId: play.target.itemId, itemTitle: _currentMediaTitle(),
      seasonNumber: play.item?.seasonNumber, episodeNumber: play.item?.episodeNumber ?? play.target.episodeNumber,
      timestamp: st.cue?.start ?? play.position, createdAt: now, updatedAt: now,
    );
    if (st.fastResult != null) entry = entry.withLookup(st.fastResult!);
    if (st.aiResult != null) entry = entry.withLookup(st.aiResult!);
    await svc.saveVocab(entry);
    vocabVersion.value++;
    return true;
  }

  Future<void> speakWord(String word) async {
    final svc = learning;
    if (svc != null && word.trim().isNotEmpty) await svc.speak(word.trim(), language: foreignLanguageHint ?? 'en');
  }

  void openVocab() {
    player.reportActivity();
    vocabOpen.value = true;
    _syncLearningModal();
    if (player.snapshot.value.phase == PlaybackPhase.playing) { _pausedByVocab = true; unawaited(player.session.pause()); }
  }

  void closeVocab({bool resume = true}) {
    if (!vocabOpen.value) return;
    vocabOpen.value = false;
    _syncLearningModal();
    final shouldResume = resume && _pausedByVocab; _pausedByVocab = false;
    if (shouldResume) unawaited(player.session.resume());
  }

  bool handleHiddenControlsKey(EvTvAction action, KeyEvent event) {
    if (!player.learningMode.value || vocabOpen.value) return false;
    if (wordSelectActive.value) {
      if (voiceLookupOpen.value) return false;
      if (action == EvTvAction.left) { stepWord(-1); return true; }
      if (action == EvTvAction.right) { stepWord(1); return true; }
      if (action == EvTvAction.down && event is KeyDownEvent) { exitWordSelect(resume: true); return true; }
      return false;
    }
    return switch (action) {
      EvTvAction.left => (() { previousCue(); return true; }()),
      EvTvAction.right => (() { nextCue(); return true; }()),
      EvTvAction.up when event is KeyDownEvent => (() { enterWordSelect(); return true; }()),
      _ => false,
    };
  }

  bool handleBack() {
    if (vocabOpen.value) { closeVocab(resume: true); return true; }
    if (voiceLookupOpen.value) { closeVoiceLookup(); return true; }
    if (wordSelectActive.value) { exitWordSelect(resume: true); return true; }
    return false;
  }
}
