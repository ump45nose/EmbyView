import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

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

/// Per-[EvTvPlayerController] TV appearance/focus/key coordinator around shared [LearningLogic].
class EvTvLearningController extends ChangeNotifier {
  EvTvLearningController._(this.player) {
    logic = LearningLogic(
      services: player.services,
      session: player.session,
      subtitlePanel: player.subtitlePanel,
      initialEnabled: player.learningMode.value,
      manageNativeCapture: false,
      autoEnableOnForeign: false,
      autoPairBilingualTrack: false,
      autoTranslateBilingual: false,
      autoAiSupplement: false,
    );
    logic.setSubtitleOffset(player.subtitleTimeOffset.value);
    _lastItemId = logic.state.itemId;
    _lastNoticeRev = logic.state.noticeRevision;
    logic.addListener(_onLogicChanged);
    player.addDisposeHook(_dispose);
  }

  static final Expando<EvTvLearningController> _byPlayer =
      Expando<EvTvLearningController>('ev_tv_learning');
  static EvTvLearningController of(EvTvPlayerController player) =>
      _byPlayer[player] ??= EvTvLearningController._(player);

  final EvTvPlayerController player;
  late final LearningLogic logic;

  LearningState get state => logic.state;
  VoiceInput? get voice => player.services?.voice;
  bool get isDisposed => _disposed;

  bool get wordSelectActive => _wordSelectActive;
  int get focusedWordIndex => _focusedWordIndex;
  bool get voiceLookupOpen => _voiceLookupOpen;
  bool get vocabOpen => state.notebookOpen || _closingVocab;

  BilingualCue? get displayCue {
    if (_wordSelectActive && _wordSelectCue != null) {
      final pinned = _wordSelectCue!;
      if (pinned.translation == null) {
        final refreshed = state.cues.where((c) => c.id == pinned.id).firstOrNull;
        if (refreshed != null && refreshed.translation != null) {
          _wordSelectCue = refreshed;
        }
      }
      return _wordSelectCue;
    }
    return state.displayCue;
  }

  bool get isVoicePillFocused =>
      _wordSelectActive && _focusedWordIndex == currentWordTokens().length;

  LearningToken? get focusedWordToken {
    final words = currentWordTokens();
    return _focusedWordIndex >= 0 && _focusedWordIndex < words.length
        ? words[_focusedWordIndex]
        : null;
  }

  int _hosts = 0;
  int _focusedWordIndex = 0;
  int _lastNoticeRev = 0;
  bool _attached = false;
  bool _disposed = false;
  bool _wordSelectActive = false;
  bool _voiceLookupOpen = false;
  bool _vocabPushedModal = false;
  bool _closingVocab = false;
  bool _suppressNotice = false;
  String? _lastItemId;
  BilingualCue? _wordSelectCue;
  FocusNode? _vocabReturnFocus;
  EvTvPlayerSurface _lastSurface = const EvTvPlayerSurface.none();

  void attachHost() {
    if (!_disposed && ++_hosts == 1 && !_attached) _attach();
  }

  void detachHost() {
    if (!_disposed && _hosts > 0 && --_hosts == 0 && _attached) _detach();
  }

  void _syncLearningModal() {
    if (!player.isDisposed) {
      player.learningModalActive.value = _wordSelectActive || state.notebookOpen;
    }
  }

  void _attach() {
    _attached = true;
    _lastSurface = player.surface.value;
    player.subtitleTimeOffset.addListener(_onSubtitleOffsetChanged);
    player.learningMode.addListener(_onLearningModeChanged);
    player.surface.addListener(_onPlayerSurfaceChanged);
    player.learningBackHook = handleBack;
    player.onPrepareDictModal = _prepareDictModal;
    player.onQaLeftLearnOpened = _onQaLeftLearnOpened;
    _onSubtitleOffsetChanged();
    _onLearningModeChanged();
  }

  void _detach() {
    _attached = false;
    player.subtitleTimeOffset.removeListener(_onSubtitleOffsetChanged);
    player.learningMode.removeListener(_onLearningModeChanged);
    player.surface.removeListener(_onPlayerSurfaceChanged);
    if (player.learningKeyHook == handleHiddenControlsKey) player.learningKeyHook = null;
    if (player.learningBackHook == handleBack) player.learningBackHook = null;
    if (player.onPrepareDictModal == _prepareDictModal) player.onPrepareDictModal = null;
    if (player.onQaLeftLearnOpened == _onQaLeftLearnOpened) player.onQaLeftLearnOpened = null;
    if (!player.isDisposed && player.learningModalActive.value) {
      player.learningModalActive.value = false;
    }
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    _hosts = 0;
    if (_attached) _detach();
    logic.removeListener(_onLogicChanged);
    logic.dispose();
    super.dispose();
  }

  void _onLogicChanged() {
    if (_disposed) return;
    final st = logic.state;
    if (_lastItemId != null && st.itemId != _lastItemId) {
      _wordSelectActive = false;
      _wordSelectCue = null;
      _focusedWordIndex = 0;
      _voiceLookupOpen = false;
      _vocabPushedModal = false;
      _vocabReturnFocus = null;
    }
    _lastItemId = st.itemId;
    if (st.notice != null && st.noticeRevision != _lastNoticeRev) {
      _lastNoticeRev = st.noticeRevision;
      final msg = st.notice!;
      logic.clearNotice();
      if (!_suppressNotice && !player.isDisposed) {
        player.showToast(msg, icon: _iconForNotice(msg), bottomDu: 475);
      }
    }
    _syncLearningModal();
    notifyListeners();
  }

  static EvIconData? _iconForNotice(String msg) {
    if (msg.startsWith('上一句') || msg.startsWith('已经是第一句')) return EvIcons.prev;
    if (msg.startsWith('下一句') || msg.startsWith('已经是最后一句')) return EvIcons.next;
    if (msg.startsWith('单句复读') || msg.startsWith('已关闭单句复读') || msg.startsWith('重播本句')) {
      return EvIcons.repeat;
    }
    if (msg.startsWith('跳转台词')) return EvIcons.play;
    if (msg.contains('没有可') || msg.contains('失败') || msg.contains('无法')) return EvIcons.warn;
    return null;
  }

  void _onSubtitleOffsetChanged() {
    if (_disposed) return;
    logic.setSubtitleOffset(player.subtitleTimeOffset.value);
  }

  void _onPlayerSurfaceChanged() {
    if (_disposed) return;
    final prev = _lastSurface, next = player.surface.value;
    _lastSurface = next;
    if (prev.kind == EvTvSurfaceKind.modal &&
        prev.modalKind == EvTvModalKind.dict &&
        next.isNone &&
        !state.notebookOpen) {
      logic.closeLookup(resumeIfPausedByLookup: true);
    }
  }

  void _onQaLeftLearnOpened() {
    if (_disposed) return;
    setSingleRepeat(true, announce: false);
  }

  void _prepareDictModal() {
    if (_disposed || vocabOpen || state.hasLookupOpen) return;
    final cue = displayCue ?? _fallbackCue();
    if (cue == null) return;
    final words = [for (final t in tokenizeLearningText(cue.foreignText)) if (t.isWord) t];
    if (words.isEmpty) return;
    var idx = words.indexWhere((t) => (t.lookupWord ?? t.text).length >= 3);
    if (idx < 0) idx = 0;
    _wordSelectCue = cue;
    _focusedWordIndex = idx;
    _wordSelectActive = true;
    _syncLearningModal();
    unawaited(logic.lookupWordInCue(words[idx].lookupWord ?? words[idx].text, cue));
  }

  void _onLearningModeChanged() {
    if (_disposed) return;
    final enabled = player.learningMode.value;
    logic.setEnabled(enabled);
    if (enabled) {
      player.learningKeyHook = handleHiddenControlsKey;
      player.learningBackHook = handleBack;
    } else {
      if (player.learningKeyHook == handleHiddenControlsKey) player.learningKeyHook = null;
      _resetInteractiveState(resume: false);
    }
  }

  void setSingleRepeat(bool enabled, {bool announce = true}) {
    player.reportActivity();
    if (!announce) _suppressNotice = true;
    try {
      logic.setSingleRepeat(enabled);
    } finally {
      _suppressNotice = false;
    }
  }

  void repeatCurrentCue({bool toggleLoop = true}) {
    player.reportActivity();
    if (toggleLoop) {
      logic.toggleSingleRepeat();
    } else {
      unawaited(logic.repeatCurrentCue());
    }
  }

  void previousCue() {
    player.reportActivity();
    unawaited(logic.jumpPreviousCue());
  }

  void nextCue() {
    player.reportActivity();
    unawaited(logic.jumpNextCue());
  }

  void toggleAutoPause() {
    player.reportActivity();
    logic.toggleAutoPause();
  }

  void togglePauseOnLookup() {
    player.reportActivity();
    logic.togglePauseOnLookup();
  }

  void toggleSingleRepeat() {
    player.reportActivity();
    logic.toggleSingleRepeat();
  }

  void setMaskMode(LearningMaskMode mode) {
    player.reportActivity();
    logic.setMaskMode(mode);
  }

  void cycleMaskMode() {
    player.reportActivity();
    logic.cycleMaskMode();
  }

  void togglePeeking() {
    player.reportActivity();
    logic.togglePeeking();
  }

  void jumpToCueById(String cueId) {
    player.reportActivity();
    unawaited(logic.jumpToCueById(cueId));
  }

  List<LearningToken> currentWordTokens() {
    final cue = displayCue ?? _fallbackCue();
    return cue == null
        ? const []
        : [for (final t in tokenizeLearningText(cue.foreignText)) if (t.isWord) t];
  }

  BilingualCue? _fallbackCue() {
    final list = state.cues;
    if (list.isEmpty) return state.displayCue;
    final idx = state.activeCueIndex >= 0
        ? state.activeCueIndex
        : nearestBilingualCueIndex(list, player.effectiveSubtitlePosition);
    return idx >= 0 && idx < list.length ? list[idx] : list.first;
  }

  void enterWordSelect({int? initialWordIndex}) {
    player.reportActivity();
    if (!player.surface.value.isNone && !_wordSelectActive) return;
    final cue = displayCue ?? _fallbackCue();
    if (cue == null) {
      player.showToast('当前没有可选字幕句', icon: EvIcons.warn, bottomDu: 475);
      return;
    }
    final words = [for (final t in tokenizeLearningText(cue.foreignText)) if (t.isWord) t];
    if (words.isEmpty) {
      player.showToast('当前句没有可选单词', icon: EvIcons.warn, bottomDu: 475);
      return;
    }
    _wordSelectCue = cue;
    _focusedWordIndex = (initialWordIndex ?? 0).clamp(0, words.length);
    _wordSelectActive = true;
    _syncLearningModal();
    notifyListeners();
  }

  bool stepWord(int delta) {
    final words = currentWordTokens();
    final next = _focusedWordIndex + delta;
    if (words.isEmpty || next < 0 || next > words.length) return false;
    _focusedWordIndex = next;
    notifyListeners();
    return true;
  }

  Future<bool> openWordLookup({int? wordIndex, String? rawWord}) async {
    player.reportActivity();
    final cue = displayCue ?? _fallbackCue();
    final words = cue == null
        ? const <LearningToken>[]
        : [for (final t in tokenizeLearningText(cue.foreignText)) if (t.isWord) t];
    var targetWord = rawWord?.trim();
    if (targetWord == null || targetWord.isEmpty) {
      final idx = wordIndex ?? _focusedWordIndex;
      if (idx < 0 || idx >= words.length) return false;
      _focusedWordIndex = idx;
      targetWord = words[idx].lookupWord ?? words[idx].text;
    } else if (wordIndex != null && wordIndex >= 0 && wordIndex <= words.length) {
      _focusedWordIndex = wordIndex;
    }
    if (cue != null) _wordSelectCue = cue;
    _wordSelectActive = true;
    _syncLearningModal();
    notifyListeners();
    final targetCue =
        cue ??
        BilingualCue(
          id: '',
          start: player.snapshot.value.position,
          end: player.snapshot.value.position,
          foreignText: targetWord,
        );
    final lookupFuture = logic.lookupWordInCue(targetWord, targetCue);
    player.open(const EvTvPlayerSurface.modal(EvTvModalKind.dict));
    await lookupFuture;
    return true;
  }

  void exitWordSelect({bool resume = true}) => _resetInteractiveState(resume: resume);

  void _resetInteractiveState({required bool resume}) {
    _voiceLookupOpen = false;
    _wordSelectActive = false;
    _wordSelectCue = null;
    _focusedWordIndex = 0;
    logic.closeLookup(resumeIfPausedByLookup: resume);
    logic.setPeeking(false);
    _syncLearningModal();
    notifyListeners();
  }

  void openVoiceLookup() {
    player.reportActivity();
    if (!_wordSelectActive) enterWordSelect();
    _voiceLookupOpen = true;
    notifyListeners();
  }

  void closeVoiceLookup() {
    if (!_voiceLookupOpen) return;
    _voiceLookupOpen = false;
    notifyListeners();
  }

  Future<void> lookupSpokenWord(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    _voiceLookupOpen = false;
    final words = currentWordTokens(), norm = normalizeLearningWord(trimmed);
    final match = words.indexWhere((t) => normalizeLearningWord(t.lookupWord ?? t.text) == norm);
    if (match >= 0) _focusedWordIndex = match;
    notifyListeners();
    await openWordLookup(rawWord: trimmed);
  }

  void openVocab() {
    player.reportActivity();
    if (state.notebookOpen) return;
    _vocabReturnFocus = FocusManager.instance.primaryFocus;
    unawaited(logic.openNotebook());
    if (state.notebookOpen && player.surface.value.kind != EvTvSurfaceKind.modal) {
      _vocabPushedModal = player.open(const EvTvPlayerSurface.modal(EvTvModalKind.dict));
    }
  }

  Future<void> closeVocab({bool resume = true, VocabEntry? clip}) async {
    if (!state.notebookOpen || _closingVocab) return;
    _closingVocab = true;
    final savedFocus = _vocabReturnFocus;
    final pushedModal = _vocabPushedModal;
    _vocabReturnFocus = null;
    _vocabPushedModal = false;
    try {
      if (clip != null && clip.itemId != player.snapshot.value.target.itemId) {
        await logic.closeNotebook(resume: false);
      } else {
        await logic.closeNotebook(resume: resume, clip: clip);
      }
      if (!_disposed && !player.isDisposed && pushedModal && player.surface.value.kind == EvTvSurfaceKind.modal) {
        player.back();
      }
    } finally {
      _closingVocab = false;
    }
    if (_disposed || player.isDisposed) return;
    _syncLearningModal();
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || player.isDisposed) return;
      if (savedFocus != null &&
          savedFocus.canRequestFocus &&
          savedFocus.context != null &&
          savedFocus.context!.mounted &&
          savedFocus.parent != null) {
        savedFocus.requestFocus();
      } else {
        player.onRequestDefaultFocus?.call(player.surface.value);
      }
    });
  }

  bool handleHiddenControlsKey(EvTvAction action, KeyEvent event) {
    if (!player.learningMode.value || state.notebookOpen) return false;
    if (_wordSelectActive) {
      if (_voiceLookupOpen) return false;
      if (action == EvTvAction.left) {
        stepWord(-1);
        return true;
      }
      if (action == EvTvAction.right) {
        stepWord(1);
        return true;
      }
      if (action == EvTvAction.select && event is KeyDownEvent) {
        if (isVoicePillFocused) {
          openVoiceLookup();
        } else {
          unawaited(openWordLookup());
        }
        return true;
      }
      if (action == EvTvAction.down && event is KeyDownEvent) {
        exitWordSelect(resume: true);
        return true;
      }
      return false;
    }
    return switch (action) {
      EvTvAction.left => (() {
        previousCue();
        return true;
      }()),
      EvTvAction.right => (() {
        nextCue();
        return true;
      }()),
      EvTvAction.up when event is KeyDownEvent => (() {
        enterWordSelect();
        return true;
      }()),
      EvTvAction.menu when event is KeyDownEvent => (() {
        player.rememberFocus(EvTvPlayerButtonId.learning);
        player.openMenu(EvTvPlayerMenuKind.learning, opener: EvTvPlayerButtonId.learning);
        return true;
      }()),
      _ => false,
    };
  }

  bool handleBack() {
    if (state.notebookOpen && !_closingVocab) {
      unawaited(closeVocab(resume: true));
      return true;
    }
    if (_voiceLookupOpen) {
      closeVoiceLookup();
      return true;
    }
    if (player.surface.value.isNone && _wordSelectActive) {
      exitWordSelect(resume: true);
      return true;
    }
    return false;
  }
}
