import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moonfin/embyview/embyview.dart';

/// Direction for subtitle sentence navigation.
enum CueJumpDirection { previous, next }

typedef CueJumpCallback = void Function(
  CueJumpDirection direction,
  BilingualCue cue, {
  required bool isBoundary,
  required bool replaying,
});

/// Coordinates Foreign Language Learning Mode state, playback loop/auto-pause
/// automation, sofa word-stepping, and AI lookup requests.
class EvLearningController extends ChangeNotifier {
  EvLearningController({
    required PlaybackSession session,
    EmbyViewLearning? learning,
    LocalPreferences Function()? preferences,
    this.onToast,
    this.onActionToast,
    this.onCueJump,
  }) : _session = session,
       _learning = learning,
       _preferences = preferences {
    _subscribeLearning();
  }

  PlaybackSession _session;
  EmbyViewLearning? _learning;
  LocalPreferences Function()? _preferences;
  final void Function(String message)? onToast;

  /// Toast with one action button (e.g. 撤销); falls back to [onToast].
  final void Function(String message, String actionLabel, VoidCallback onAction)?
      onActionToast;
  final CueJumpCallback? onCueJump;

  LocalPreferences get _prefs => _preferences?.call() ?? const LocalPreferences();
  ShortcutBindings get shortcuts => _prefs.shortcuts;
  Set<ExamTag> get focusTags => _prefs.learningFocusTags;
  bool get autoSaveWordEnabled => _prefs.learningAutoSaveWord;

  StreamSubscription<List<VocabEntry>>? _vocabSub;
  PlaybackSnapshot? _lastPlay;
  List<SubtitleCue>? _lastPrimaryCues;
  List<SubtitleCue>? _lastSecondaryCues;
  String? _lastPrimaryLang;
  String? _lastSecondaryLang;
  String? _lastSelectedTrackId;
  LiveNativeSubtitleCue? _lastNativeCue;
  String? _autoPairedTrackKey;

  final Map<String, String> _liveTranslations = {};
  final Set<String> _translatingKeys = {};
  Timer? _autoTranslateTimer;
  bool _autoTranslateAuthFailed = false;

  bool _enabled = false;
  /// Set once the user turns learning mode off by hand; blocks auto-enable for
  /// the rest of this player page, including later episodes.
  bool _manuallyDisabled = false;
  /// Item already evaluated for auto-enable, so each item auto-enters at most once.
  String? _autoEnabledItemId;
  bool _screenLocked = false;
  bool _notebookOpen = false;
  LearningMaskMode _maskMode = LearningMaskMode.bilingual;
  bool _peeking = false;
  bool _autoPause = false;
  bool _hoverPause = true;
  BilingualCue? _loopingCue;
  List<BilingualCue> _documentCues = const [];
  final List<BilingualCue> _liveCues = [];
  BilingualCue? _currentLiveCue;
  List<BilingualCue> _cues = const [];
  int _activeCueIndex = -1;

  bool _wordFocusActive = false;
  int _focusedWordIndex = 0;

  String? _selectedWord;
  BilingualCue? _selectedCue;
  bool _showingSentenceAnalysis = false;
  bool _lookupLoading = false;
  WordLookupResult? _wordResult;
  String? _lookupError;
  WordLookupResult? _aiSupplement;
  bool _aiSupplementLoading = false;
  String? _aiSupplementNote;
  bool _sentenceLoading = false;
  SentenceAnalysisResult? _sentenceResult;
  String? _sentenceError;
  int _lookupSeq = 0;
  int _sentenceSeq = 0;

  bool _pausedByHover = false;
  bool _pausedByLookup = false;
  bool _pausedByWordFocus = false;
  String? _autoPausedCueId;
  String? _lastPlayingCueId;
  DateTime? _lastLoopSeekAt;
  bool _captureEnabled = false;
  bool _nativeSuppressed = false;
  bool _disposed = false;

  bool get enabled => _enabled;
  bool get screenLocked => _screenLocked;
  LearningMaskMode get maskMode => _maskMode;
  bool get peeking => _peeking;
  bool get autoPause => _autoPause;
  bool get hoverPause => _hoverPause;
  BilingualCue? get loopingCue =>
      _loopingCue == null ? null : _withLiveTranslation(_loopingCue!);
  List<BilingualCue> get cues => _liveTranslations.isEmpty
      ? _cues
      : List<BilingualCue>.unmodifiable(_cues.map(_withLiveTranslation));
  bool get hasCues => _cues.isNotEmpty || _currentLiveCue != null;
  int get activeCueIndex => _activeCueIndex;
  BilingualCue? get activeCue {
    if (_activeCueIndex >= 0 && _activeCueIndex < _cues.length) {
      return _withLiveTranslation(_cues[_activeCueIndex]);
    }
    if (_documentCues.isEmpty && _currentLiveCue != null) {
      return _withLiveTranslation(_currentLiveCue!);
    }
    return null;
  }

  /// Cue shown by the interactive subtitle overlay: active cue if available, or
  /// the selected cue while inspecting a lookup/loop.
  BilingualCue? get displayCue {
    final base = activeCue ?? _loopingCue ?? _selectedCue;
    return base == null ? null : _withLiveTranslation(base);
  }

  bool get translatingCurrentCue {
    final cue = displayCue;
    if (cue == null) return false;
    if (cue.translation?.trim().isNotEmpty == true) return false;
    return _translatingKeys.contains(cue.foreignText.trim());
  }

  BilingualCue _withLiveTranslation(BilingualCue cue) {
    if (cue.translation?.trim().isNotEmpty == true) return cue;
    final translated = _liveTranslations[cue.foreignText.trim()];
    if (translated == null || translated.isEmpty) return cue;
    return BilingualCue(
      id: cue.id,
      start: cue.start,
      end: cue.end,
      foreignText: cue.foreignText,
      translation: translated,
    );
  }

  bool get wordFocusActive => _wordFocusActive;
  int get focusedWordIndex => _focusedWordIndex;

  String? get selectedWord => _selectedWord;
  BilingualCue? get selectedCue => _selectedCue;
  bool get showingSentenceAnalysis => _showingSentenceAnalysis;
  bool get lookupLoading => _lookupLoading;
  WordLookupResult? get wordResult => _wordResult;
  String? get lookupError => _lookupError;

  /// AI explanation added below a local dictionary result.
  WordLookupResult? get aiSupplement => _aiSupplement;
  bool get aiSupplementLoading => _aiSupplementLoading;

  /// Short reason shown when the AI supplement is unavailable.
  String? get aiSupplementNote => _aiSupplementNote;
  bool get sentenceLoading => _sentenceLoading;
  SentenceAnalysisResult? get sentenceResult => _sentenceResult;
  String? get sentenceError => _sentenceError;
  bool get hasLookupOpen =>
      _selectedCue != null && (_selectedWord != null || _showingSentenceAnalysis);

  EmbyViewLearning? get learning => _learning;
  List<VocabEntry> get vocab => _learning?.vocab ?? const [];

  TimeRange? get loopRange => _enabled && _loopingCue != null
      ? TimeRange(start: _loopingCue!.start, end: _loopingCue!.end)
      : null;

  String? get foreignLanguageHint {
    final play = _lastPlay;
    if (play == null) return null;
    final primary = play.subtitleTracks
        .where((t) => t.id == play.selectedSubtitleId)
        .firstOrNull;
    final secondary = play.subtitleTracks
        .where((t) => t.id == play.secondarySubtitleId)
        .firstOrNull;
    if (primary != null && !isChineseLanguageCode(primary.language)) {
      return primary.language;
    }
    if (secondary != null && !isChineseLanguageCode(secondary.language)) {
      return secondary.language;
    }
    return primary?.language ?? secondary?.language;
  }

  void rebind({
    PlaybackSession? session,
    EmbyViewLearning? learning,
    LocalPreferences Function()? preferences,
  }) {
    if (preferences != null) {
      _preferences = preferences;
    }
    final sessionChanged = session != null && !identical(session, _session);
    if (sessionChanged) {
      _session = session;
      _captureEnabled = false;
      _nativeSuppressed = false;
    }
    if (!identical(learning, _learning)) {
      _learning = learning;
      _subscribeLearning();
      _notify();
    }
    // Snapshots seen before preferences were bound may already qualify.
    final play = _lastPlay;
    if (!sessionChanged && play != null) _maybeAutoEnable(play);
  }

  void _subscribeLearning() {
    unawaited(_vocabSub?.cancel());
    _vocabSub = _learning?.vocabChanges.listen((_) => _notify());
  }

  bool isWordSaved(String word, {bool currentItemOnly = false}) {
    final l = _learning;
    if (l == null) return false;
    final itemId = currentItemOnly ? _lastPlay?.target.itemId : null;
    if (currentItemOnly && itemId == null) return false;
    final lemma = _selectedWord != null &&
            normalizeLearningWord(word) == normalizeLearningWord(_selectedWord!)
        ? _wordResult?.lemma
        : null;
    return l.containsWord(word, itemId: itemId) ||
        (lemma?.isNotEmpty == true && l.containsWord(lemma!, itemId: itemId));
  }

  List<VocabEntry> vocabForCurrentItem() {
    final itemId = _lastPlay?.target.itemId;
    if (itemId == null || itemId.isEmpty) return const [];
    return [for (final e in vocab) if (e.itemId == itemId) e];
  }

  void resetForGeneration() {
    _documentCues = const [];
    _liveCues.clear();
    _currentLiveCue = null;
    _lastNativeCue = null;
    _lastSelectedTrackId = null;
    _cues = const [];
    _lastPrimaryCues = null;
    _lastSecondaryCues = null;
    _activeCueIndex = -1;
    _loopingCue = null;
    _peeking = false;
    _wordFocusActive = false;
    _focusedWordIndex = 0;
    _pausedByHover = false;
    _pausedByLookup = false;
    _pausedByWordFocus = false;
    _autoPausedCueId = null;
    _lastPlayingCueId = null;
    _captureEnabled = false;
    _nativeSuppressed = false;
    _autoPairedTrackKey = null;
    _liveTranslations.clear();
    _translatingKeys.clear();
    _autoTranslateTimer?.cancel();
    _autoTranslateTimer = null;
    _autoTranslateAuthFailed = false;
    closeLookup(resumeIfPausedByLookup: false);
    _notify();
  }

  void syncPlayback(PlaybackSnapshot play, SubtitleSnapshot? sub) {
    final prevPlay = _lastPlay;
    _lastPlay = play;

    if (prevPlay != null && prevPlay.generation != play.generation) {
      resetForGeneration();
      _lastPlay = play;
    }

    var changed = false;
    if (play.selectedSubtitleId != _lastSelectedTrackId) {
      _lastSelectedTrackId = play.selectedSubtitleId;
      _liveCues.clear();
      _currentLiveCue = null;
      _lastNativeCue = null;
      changed = true;
    }

    final validSub = sub != null && sub.generation == play.generation ? sub : null;
    final primaryCues = validSub?.cues;
    final secondaryCues = validSub?.secondaryCues;
    final primaryTrack = play.subtitleTracks
        .where((t) => t.id == play.selectedSubtitleId)
        .firstOrNull;
    final secondaryTrack = play.subtitleTracks
        .where((t) => t.id == play.secondarySubtitleId)
        .firstOrNull;
    final primaryLang = primaryTrack?.language ?? primaryTrack?.name;
    final secondaryLang = secondaryTrack?.language ?? secondaryTrack?.name;

    if (!identical(primaryCues, _lastPrimaryCues) ||
        !identical(secondaryCues, _lastSecondaryCues) ||
        primaryLang != _lastPrimaryLang ||
        secondaryLang != _lastSecondaryLang) {
      _lastPrimaryCues = primaryCues;
      _lastSecondaryCues = secondaryCues;
      _lastPrimaryLang = primaryLang;
      _lastSecondaryLang = secondaryLang;
      _documentCues = buildBilingualCues(
        primaryCues: primaryCues,
        secondaryCues: secondaryCues,
        primaryLanguage: primaryLang,
        secondaryLanguage: secondaryLang,
      );
      changed = true;
    }

    final nativeCue = play.liveNativeSubtitle;
    if (!identical(nativeCue, _lastNativeCue)) {
      _lastNativeCue = nativeCue;
      if (nativeCue == null) {
        if (_currentLiveCue != null) {
          _currentLiveCue = null;
          changed = true;
        }
      } else {
        final built = _bilingualFromNativeCue(nativeCue, primaryLang, secondaryLang);
        _currentLiveCue = built;
        if (built != null) {
          final existing = _liveCues.indexWhere((c) => c.id == built.id);
          if (existing >= 0) {
            _liveCues[existing] = built;
          } else {
            _liveCues.add(built);
            _liveCues.sort((a, b) => a.start.compareTo(b.start));
          }
        }
        changed = true;
      }
    }

    final nextCues = _documentCues.isNotEmpty
        ? _documentCues
        : List<BilingualCue>.unmodifiable(_liveCues);
    if (!identical(nextCues, _cues) &&
        (nextCues.length != _cues.length ||
            (nextCues.isNotEmpty && _cues.isNotEmpty && nextCues.first.id != _cues.first.id) ||
            changed)) {
      _cues = nextCues;
      if (_loopingCue != null && !_cues.any((c) => c.id == _loopingCue!.id)) {
        _loopingCue = null;
      }
      changed = true;
    }

    final nextActive = activeBilingualCueIndex(_cues, play.position);
    if (nextActive != _activeCueIndex) {
      _activeCueIndex = nextActive;
      if (_peeking) _peeking = false;
      if (_wordFocusActive) _focusedWordIndex = 0;
      changed = true;
    }

    if (play.phase == PlaybackPhase.playing) {
      _pausedByHover = false;
      _pausedByLookup = false;
      _pausedByWordFocus = false;
    }

    _maybeAutoEnable(play);
    _syncNativeSuppression();

    if (_enabled) {
      _tryAutoPairBilingualTrack(play);
      if (_maskMode == LearningMaskMode.bilingual) {
        _scheduleBilingualAutoTranslate();
      }
      if (!_notebookOpen && play.phase == PlaybackPhase.playing) {
        _enforceLoopAndAutoPause(play);
      }
    }

    if (changed) _notify();
  }

  /// Enters learning mode once per item when the playing content is foreign
  /// and a subtitle is selected. Default subtitle tracks often arrive after
  /// playback starts, so this runs on every playback snapshot.
  void _maybeAutoEnable(PlaybackSnapshot play) {
    // Wait for the page to bind preferences so the toast shows the user's key.
    if (_manuallyDisabled || _preferences == null) return;
    final itemId = play.target.itemId;
    if (_autoEnabledItemId == itemId) return;
    if (!_isForeignWithSubtitles(play)) return;
    _autoEnabledItemId = itemId;
    if (_enabled) return;
    setEnabled(true);
    final key = shortcuts.shortLabelFor(ShortcutAction.toggleLearningMode);
    onToast?.call(key == null
        ? '外语片已自动进入学习模式 · 点控制栏学习按钮退出'
        : '外语片已自动进入学习模式 · 按 $key 退出');
  }

  static bool _isForeignWithSubtitles(PlaybackSnapshot play) {
    PlaybackTrack? find(String? id) => id == null
        ? null
        : play.subtitleTracks.where((t) => t.id == id).firstOrNull;
    final selected = [
      find(play.selectedSubtitleId),
      find(play.secondarySubtitleId),
    ].whereType<PlaybackTrack>().toList();
    if (selected.isEmpty) return false;
    if (selected.any((t) => _isKnownForeign(t.language) ?? _isKnownForeign(t.name) ?? false)) {
      return true;
    }
    final audio = play.audioTracks
        .where((t) => t.id == play.selectedAudioId)
        .firstOrNull;
    return _isKnownForeign(audio?.language) ?? false;
  }

  /// true = clearly not Chinese, false = Chinese, null = unknown.
  static bool? _isKnownForeign(String? language) {
    final norm = language?.trim().toLowerCase() ?? '';
    if (norm.isEmpty || norm == 'und' || norm == 'unknown') return null;
    return !isChineseLanguageCode(norm);
  }

  static bool _isBitmapFormat(String? format) {
    final f = (format ?? '').trim().toLowerCase();
    return f.contains('pgs') ||
        f.contains('dvdsub') ||
        f.contains('vobsub') ||
        f.contains('dvbsub') ||
        f == 'xsub' ||
        f == 'sup';
  }

  void _tryAutoPairBilingualTrack(PlaybackSnapshot? play) {
    if (!_enabled || play == null) return;
    final primaryId = play.selectedSubtitleId;
    if (primaryId == null) return;
    final pairKey = '${play.generation}:$primaryId';
    if (_autoPairedTrackKey == pairKey) return;
    _autoPairedTrackKey = pairKey;
    // A second subtitle chosen or cleared by the user is left as is.
    if (play.secondarySubtitleId != null) return;

    final primary = play.subtitleTracks
        .where((t) => t.id == primaryId)
        .firstOrNull;
    if (primary == null || _isBitmapFormat(primary.format)) return;

    final primaryIsZh =
        isChineseLanguageCode(primary.language) ||
        isChineseLanguageCode(primary.name);
    final candidates = play.subtitleTracks.where((t) {
      if (t.id == primaryId || _isBitmapFormat(t.format)) return false;
      final isZh =
          isChineseLanguageCode(t.language) || isChineseLanguageCode(t.name);
      return primaryIsZh ? !isZh : isZh;
    });
    final pick = candidates.firstOrNull;
    if (pick == null) return;
    unawaited(_session.selectSecondarySubtitle(pick.id));
    onToast?.call('已自动组合双语字幕：${pick.name}');
  }

  void _scheduleBilingualAutoTranslate() {
    if (!_enabled || _maskMode != LearningMaskMode.bilingual) return;
    if (_autoTranslateAuthFailed || _learning == null) return;
    final cue = activeCue;
    if (cue == null || cue.translation?.trim().isNotEmpty == true) return;
    final key = cue.foreignText.trim();
    if (key.isEmpty ||
        _liveTranslations.containsKey(key) ||
        _translatingKeys.contains(key)) {
      return;
    }
    if (isChineseLanguageCode(foreignLanguageHint)) return;
    _autoTranslateTimer?.cancel();
    _autoTranslateTimer = Timer(const Duration(milliseconds: 180), () {
      if (_disposed || !_enabled || _maskMode != LearningMaskMode.bilingual) {
        return;
      }
      final current = activeCue;
      if (current != null && current.foreignText.trim() == key) {
        unawaited(ensureCueTranslated(current));
      }
    });
  }

  Future<void> ensureCueTranslated(
    BilingualCue cue, {
    bool notifyError = false,
  }) async {
    if (cue.translation?.trim().isNotEmpty == true) return;
    final key = cue.foreignText.trim();
    if (key.isEmpty || _liveTranslations.containsKey(key)) return;
    if (_translatingKeys.contains(key)) return;
    final service = _learning;
    if (service == null) return;

    _translatingKeys.add(key);
    _notify();
    try {
      final translated = await service.translateSentence(
        key,
        language: foreignLanguageHint,
        mediaTitle: _currentMediaTitle(),
      );
      if (_disposed) return;
      _translatingKeys.remove(key);
      if (translated.trim().isNotEmpty) {
        _liveTranslations[key] = translated.trim();
      }
      _notify();
    } catch (err) {
      if (_disposed) return;
      _translatingKeys.remove(key);
      if (err is EmbyViewFailure &&
          (err.code == 'learning_ai_credentials' ||
              err.code == 'learning_ai_url' ||
              err.code == 'learning_ai_model' ||
              err.code == 'learning_ai_auth')) {
        _autoTranslateAuthFailed = true;
      }
      if (notifyError) {
        onToast?.call(err is EmbyViewFailure ? err.reason : '实时翻译失败，请稍后重试');
      }
      _notify();
    }
  }

  BilingualCue? _bilingualFromNativeCue(
    LiveNativeSubtitleCue cue,
    String? primaryLang,
    String? secondaryLang,
  ) {
    final pRaw = cue.primaryText?.trim() ?? '';
    final sRaw = cue.secondaryText?.trim() ?? '';
    if (pRaw.isEmpty && sRaw.isEmpty) return null;
    if (pRaw.isNotEmpty && sRaw.isNotEmpty) {
      final pZh = isChineseLanguageCode(primaryLang);
      final sZh = isChineseLanguageCode(secondaryLang);
      final foreign = pZh && !sZh ? cleanSubtitleCueText(sRaw) : cleanSubtitleCueText(pRaw);
      final trans = pZh && !sZh ? cleanSubtitleCueText(pRaw) : cleanSubtitleCueText(sRaw);
      return BilingualCue(
        id: cue.id,
        start: cue.start,
        end: cue.end > cue.start ? cue.end : cue.start + const Duration(seconds: 3),
        foreignText: foreign,
        translation: trans.isEmpty ? null : trans,
      );
    }
    final single = pRaw.isNotEmpty ? pRaw : sRaw;
    final split = splitBilingualLines(single);
    if (split.foreign.isEmpty) return null;
    return BilingualCue(
      id: cue.id,
      start: cue.start,
      end: cue.end > cue.start ? cue.end : cue.start + const Duration(seconds: 3),
      foreignText: split.foreign,
      translation: split.translation,
    );
  }

  void _syncNativeSuppression() {
    final wantCapture = _enabled;
    final hasSelectedTrack = _lastPlay?.selectedSubtitleId != null;
    final wantHide = _enabled &&
        (hasCues ||
            _maskMode == LearningMaskMode.blind ||
            (_maskMode == LearningMaskMode.foreignOnly && hasSelectedTrack));
    if (wantCapture == _captureEnabled && wantHide == _nativeSuppressed) return;
    _captureEnabled = wantCapture;
    _nativeSuppressed = wantHide;
    unawaited(_session.setLearningCapture(enabled: wantCapture, hideNative: wantHide));
  }

  void _enforceLoopAndAutoPause(PlaybackSnapshot play) {
    final loop = _loopingCue;
    if (loop != null) {
      final threshold = loop.end - const Duration(milliseconds: 60);
      if (play.position >= threshold) {
        final now = DateTime.now();
        if (_lastLoopSeekAt == null ||
            now.difference(_lastLoopSeekAt!) > const Duration(milliseconds: 250)) {
          _lastLoopSeekAt = now;
          unawaited(_session.seek(loop.start));
        }
      }
      return;
    }

    if (!_autoPause) return;
    final cue = activeCue;
    if (cue != null) {
      _lastPlayingCueId = cue.id;
      if (_autoPausedCueId != null && _autoPausedCueId != cue.id) {
        _autoPausedCueId = null;
      }
      final threshold = cue.end - const Duration(milliseconds: 80);
      if (play.position >= threshold && _autoPausedCueId != cue.id) {
        _autoPausedCueId = cue.id;
        unawaited(_session.pause());
      }
    } else if (_lastPlayingCueId != null && _autoPausedCueId != _lastPlayingCueId) {
      // Playhead stepped right past the end of the previous cue between ticks.
      final prev = _cues.where((c) => c.id == _lastPlayingCueId).firstOrNull;
      if (prev != null &&
          play.position >= prev.end &&
          play.position - prev.end < const Duration(milliseconds: 500)) {
        _autoPausedCueId = prev.id;
        unawaited(_session.pause());
      }
    }
  }

  /// The notebook owns the playback pause while it is visible. Pointer exit
  /// and learning automation must not resume or seek the hidden video.
  void setNotebookOpen(bool value, {bool jumpingToClip = false}) {
    if (_notebookOpen == value) return;
    _notebookOpen = value;
    if (value) {
      _pausedByHover = _pausedByLookup = _pausedByWordFocus = false;
      _peeking = false;
    } else if (jumpingToClip) {
      _loopingCue = null;
      _autoPausedCueId = _lastPlayingCueId = null;
      closeLookup(resumeIfPausedByLookup: false, exitWordFocusToo: true);
    }
  }

  void setScreenLocked(bool value) {
    if (_screenLocked == value) return;
    _screenLocked = value;
    if (_screenLocked) {
      _pausedByHover = false;
      _pausedByLookup = false;
      _pausedByWordFocus = false;
    }
    _notify();
  }

  void setEnabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    if (!_enabled) {
      _loopingCue = null;
      _peeking = false;
      _wordFocusActive = false;
      _pausedByHover = false;
      _pausedByLookup = false;
      _pausedByWordFocus = false;
      _autoPausedCueId = null;
      _autoTranslateTimer?.cancel();
      _autoTranslateTimer = null;
      closeLookup(resumeIfPausedByLookup: false);
    } else {
      _autoTranslateAuthFailed = false;
      _tryAutoPairBilingualTrack(_lastPlay);
      if (_maskMode == LearningMaskMode.bilingual) {
        _scheduleBilingualAutoTranslate();
      }
    }
    _syncNativeSuppression();
    _notify();
  }

  void toggleEnabled() {
    setEnabled(!_enabled);
    _manuallyDisabled = !_enabled;
    onToast?.call(_enabled ? '已开启学习模式' : '已退出学习模式');
  }

  void setMaskMode(LearningMaskMode mode) {
    if (_maskMode == mode) return;
    _maskMode = mode;
    _peeking = false;
    _syncNativeSuppression();
    if (_enabled && mode == LearningMaskMode.bilingual) {
      _scheduleBilingualAutoTranslate();
    }
    _notify();
  }

  void cycleMaskMode() {
    const order = LearningMaskMode.values;
    final next = order[(_maskMode.index + 1) % order.length];
    setMaskMode(next);
    final peekKey = shortcuts.shortLabelFor(ShortcutAction.learningPeek);
    final peekHint = peekKey == null ? '' : '（按 $peekKey 偷看中文）';
    final blindHint = peekKey == null ? '' : '（按 $peekKey 偷看）';
    onToast?.call(switch (next) {
      LearningMaskMode.bilingual => '双语字幕',
      LearningMaskMode.foreignOnly => '仅显示外语$peekHint',
      LearningMaskMode.blind => '盲听模式$blindHint',
    });
  }

  /// Pressing `P` (or custom peek shortcut) directly enters foreign-only learning
  /// mode when learning mode is off or currently in bilingual mode; once already
  /// in foreign-only or blind mode, holding it peeks the hidden subtitle/translation.
  void handlePeekKeyDown() {
    final peekKey = shortcuts.shortLabelFor(ShortcutAction.learningPeek);
    final peekHint = peekKey == null ? '' : '（按住 $peekKey 偷看中文）';
    final enteringForeignOnly = !_enabled || _maskMode == LearningMaskMode.bilingual;
    if (enteringForeignOnly && !hasCues && _lastPlay?.selectedSubtitleId == null) {
      onToast?.call('当前没有可用字幕，无法切换仅外语');
      return;
    }
    if (!_enabled) {
      setMaskMode(LearningMaskMode.foreignOnly);
      setEnabled(true);
      onToast?.call('仅显示外语$peekHint');
      return;
    }
    if (_maskMode == LearningMaskMode.bilingual) {
      setMaskMode(LearningMaskMode.foreignOnly);
      onToast?.call('仅显示外语$peekHint');
      return;
    }
    setPeeking(true);
  }

  void setPeeking(bool value) {
    if (_peeking == value) return;
    _peeking = value;
    if (value) {
      final cue = displayCue;
      if (cue != null && cue.translation == null) {
        unawaited(ensureCueTranslated(cue, notifyError: true));
      }
    }
    _notify();
  }

  void togglePeeking() => setPeeking(!_peeking);

  void toggleAutoPause() {
    _autoPause = !_autoPause;
    _autoPausedCueId = null;
    onToast?.call(_autoPause ? '已开启句末自动暂停' : '已关闭句末自动暂停');
    _notify();
  }

  void toggleHoverPause() {
    _hoverPause = !_hoverPause;
    if (!_hoverPause) _pausedByHover = false;
    _notify();
  }

  void toggleLoopCue(BilingualCue cue) {
    if (_loopingCue?.id == cue.id) {
      _loopingCue = null;
      onToast?.call('已关闭单句复读');
      _notify();
      return;
    }
    _loopingCue = cue;
    _autoPausedCueId = null;
    final pos = _lastPlay?.position ?? Duration.zero;
    if (pos < cue.start || pos >= cue.end) {
      unawaited(_session.seek(cue.start));
    }
    onToast?.call('单句复读中');
    _notify();
  }

  void toggleLoopCurrent() {
    final cue = activeCue ?? _nearestCue();
    if (cue == null) {
      onToast?.call('当前没有可复读的字幕句');
      return;
    }
    toggleLoopCue(cue);
  }

  BilingualCue? _nearestCue() {
    final pos = _lastPlay?.position ?? Duration.zero;
    final idx = nearestBilingualCueIndex(_cues, pos);
    return idx >= 0 && idx < _cues.length ? _cues[idx] : null;
  }

  void jumpPreviousCue() {
    if (_cues.isEmpty) {
      onToast?.call('当前没有可跳转的文本字幕');
      return;
    }
    final pos = _lastPlay?.position ?? Duration.zero;
    final activeIdx = activeBilingualCueIndex(_cues, pos);
    final nearestIdx =
        activeIdx >= 0 ? activeIdx : nearestBilingualCueIndex(_cues, pos);
    final int targetIdx;
    final bool replaying;
    final bool isBoundary;
    if (nearestIdx < 0) {
      targetIdx = 0;
      replaying = false;
      isBoundary = false;
    } else if (activeIdx < 0) {
      // Currently in a silent gap after nearestIdx finished -> jump back to that line.
      targetIdx = nearestIdx;
      replaying = false;
      isBoundary = false;
    } else if (pos - _cues[activeIdx].start > const Duration(milliseconds: 1200)) {
      // More than 1.2s into the current line -> replay it from the start.
      targetIdx = activeIdx;
      replaying = true;
      isBoundary = false;
    } else if (activeIdx > 0) {
      targetIdx = activeIdx - 1;
      replaying = false;
      isBoundary = false;
    } else {
      targetIdx = 0;
      replaying = false;
      isBoundary = true;
    }
    _jumpToCueIndex(targetIdx);
    onCueJump?.call(
      CueJumpDirection.previous,
      _cues[targetIdx],
      isBoundary: isBoundary,
      replaying: replaying,
    );
  }

  void jumpNextCue() {
    if (_cues.isEmpty) {
      onToast?.call('当前没有可跳转的文本字幕');
      return;
    }
    final pos = _lastPlay?.position ?? Duration.zero;
    final curIdx = nearestBilingualCueIndex(_cues, pos);
    if (curIdx >= _cues.length - 1) {
      onCueJump?.call(
        CueJumpDirection.next,
        _cues.last,
        isBoundary: true,
        replaying: false,
      );
      return;
    }
    final targetIdx = curIdx + 1;
    _jumpToCueIndex(targetIdx);
    onCueJump?.call(
      CueJumpDirection.next,
      _cues[targetIdx],
      isBoundary: false,
      replaying: false,
    );
  }

  void jumpToCue(BilingualCue cue) {
    final idx = _cues.indexWhere((c) => c.id == cue.id);
    if (idx >= 0) {
      _jumpToCueIndex(idx);
    } else {
      unawaited(_session.seek(cue.start));
    }
  }

  void _jumpToCueIndex(int index) {
    final cue = _cues[index];
    if (_loopingCue != null) {
      _loopingCue = cue;
    }
    _autoPausedCueId = null;
    _lastPlayingCueId = cue.id;
    unawaited(_session.seek(cue.start));
    _notify();
  }

  void setSubtitleHovered(bool hovered) {
    if (!_enabled || !_hoverPause || _screenLocked || _notebookOpen) return;
    final playing = _lastPlay?.phase == PlaybackPhase.playing;
    if (hovered) {
      if (playing) {
        _pausedByHover = true;
        unawaited(_session.pause());
      }
    } else {
      // A lookup started during a hover pause takes that pause over (see
      // _pauseForLookup), so any hover pause left here is safe to undo even
      // while a lookup card stays open.
      if (_pausedByHover && !_wordFocusActive) {
        _pausedByHover = false;
        unawaited(_session.resume());
      }
    }
  }

  /// Lookups pause playback (except in Lock mode). A pause the hover caused
  /// becomes the lookup's pause, so leaving the subtitle no longer resumes.
  void _pauseForLookup() {
    if (_pausedByHover) {
      _pausedByHover = false;
      _pausedByLookup = true;
    } else if (!_screenLocked && _lastPlay?.phase == PlaybackPhase.playing) {
      _pausedByLookup = true;
      unawaited(_session.pause());
    }
  }

  // --- Sofa / Gamepad word-by-word selection ---

  List<LearningToken> _activeWordTokens() {
    final cue = displayCue;
    if (cue == null) return const [];
    return [for (final t in tokenizeLearningText(cue.foreignText)) if (t.isWord) t];
  }

  void toggleWordFocus() {
    if (_wordFocusActive) {
      exitWordFocus();
    } else {
      enterWordFocus();
    }
  }

  void enterWordFocus() {
    final words = _activeWordTokens();
    if (words.isEmpty) {
      onToast?.call('当前句没有可选单词');
      return;
    }
    if (!_screenLocked && _lastPlay?.phase == PlaybackPhase.playing) {
      _pausedByWordFocus = true;
      unawaited(_session.pause());
    }
    _wordFocusActive = true;
    _focusedWordIndex = 0;
    _notify();
  }

  void stepWordFocus(int delta) {
    final words = _activeWordTokens();
    if (words.isEmpty) return;
    if (!_wordFocusActive) {
      _wordFocusActive = true;
      _focusedWordIndex = 0;
    } else {
      _focusedWordIndex = (_focusedWordIndex + delta) % words.length;
      if (_focusedWordIndex < 0) _focusedWordIndex += words.length;
    }
    _notify();
    if (hasLookupOpen && !_showingSentenceAnalysis) {
      final cue = displayCue;
      if (cue != null) {
        final token = words[_focusedWordIndex.clamp(0, words.length - 1)];
        unawaited(lookupWordInCue(token.lookupWord ?? token.text, cue, stepping: true));
      }
    }
  }

  void confirmWordFocus() {
    final cue = displayCue;
    final words = _activeWordTokens();
    if (cue == null || words.isEmpty) return;
    final token = words[_focusedWordIndex.clamp(0, words.length - 1)];
    final word = token.lookupWord ?? token.text;
    if (hasLookupOpen &&
        !_showingSentenceAnalysis &&
        _selectedCue?.id == cue.id &&
        _selectedWord != null &&
        normalizeLearningWord(_selectedWord!) == normalizeLearningWord(word)) {
      unawaited(saveCurrentWord());
      return;
    }
    unawaited(lookupWordInCue(word, cue));
  }

  void exitWordFocus({bool resumeIfPaused = true}) {
    if (!_wordFocusActive) return;
    _wordFocusActive = false;
    _focusedWordIndex = 0;
    if (resumeIfPaused && _pausedByWordFocus && !hasLookupOpen) {
      _pausedByWordFocus = false;
      unawaited(_session.resume());
    }
    _notify();
  }

  // --- Fast Dictionary & AI Lookup / Sentence Analysis ---

  /// Local dictionary first (shown at once, AI supplement follows in the
  /// background); AI alone only when no local dictionary knows the word.
  /// While [stepping] through words, the AI supplement waits until the
  /// selection rests so skipped words cost no AI requests.
  Future<void> lookupWordInCue(
    String word,
    BilingualCue cue, {
    bool stepping = false,
  }) async {
    final trimmed = word.trim();
    if (trimmed.isEmpty) return;
    _pauseForLookup();
    final words = _activeWordTokens();
    final matchIdx = words.indexWhere(
      (t) =>
          normalizeLearningWord(t.lookupWord ?? t.text) ==
          normalizeLearningWord(trimmed),
    );
    if (matchIdx >= 0) {
      _focusedWordIndex = matchIdx;
    }
    _selectedWord = trimmed;
    _selectedCue = _withLiveTranslation(cue);
    _showingSentenceAnalysis = false;
    _lookupLoading = true;
    _lookupError = null;
    _wordResult = null;
    _aiSupplement = null;
    _aiSupplementLoading = false;
    _aiSupplementNote = null;
    final seq = ++_lookupSeq;
    _notify();

    final service = _learning;
    if (service == null) {
      _lookupLoading = false;
      _lookupError = '当前未启用学习服务。';
      _notify();
      return;
    }

    final selectedCue = _selectedCue!;
    try {
      final local = await service.lookupWordFast(
        trimmed,
        language: foreignLanguageHint,
      );
      if (_disposed || seq != _lookupSeq) return;
      if (local != null) {
        _lookupLoading = false;
        _wordResult = local;
        _aiSupplementLoading = true;
        _notify();
        unawaited(_loadAiSupplement(seq, trimmed, selectedCue, local, stepping: stepping));
        if (autoSaveWordEnabled) {
          await _autoSaveWordIfNeeded(trimmed, selectedCue, local);
        }
        return;
      }

      final result = await service.lookupWord(
        trimmed,
        sentence: cue.foreignText,
        translation: selectedCue.translation,
        language: foreignLanguageHint,
        mediaTitle: _currentMediaTitle(),
      );
      if (_disposed || seq != _lookupSeq) return;
      _lookupLoading = false;
      _wordResult = result;
      _notify();
      if (autoSaveWordEnabled) {
        await _autoSaveWordIfNeeded(trimmed, selectedCue, result);
      }
    } catch (err) {
      if (_disposed || seq != _lookupSeq) return;
      _lookupLoading = false;
      _lookupError = err is EmbyViewFailure ? err.reason : '查词失败，请重试。';
      _notify();
    }
  }

  Future<void> _loadAiSupplement(
    int seq,
    String word,
    BilingualCue cue,
    WordLookupResult local, {
    required bool stepping,
  }) async {
    final service = _learning;
    final itemId = _lastPlay?.target.itemId;
    if (service == null) return;
    if (stepping) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (_disposed || seq != _lookupSeq) return;
    }
    try {
      final ai = await service.lookupWord(
        word,
        sentence: cue.foreignText,
        translation: cue.translation,
        language: foreignLanguageHint,
        mediaTitle: _currentMediaTitle(),
      );
      if (_disposed) return;
      if (seq == _lookupSeq) {
        _aiSupplement = ai;
        _aiSupplementLoading = false;
        _notify();
      }
      // The card may have moved on; a saved word still gets the explanation.
      final saved = itemId == null
          ? null
          : service.findWord(local.lemma, itemId: itemId) ??
                service.findWord(word, itemId: itemId);
      if (saved != null && !saved.hasAiDetails) {
        await service.updateVocab(saved.id, (e) => e.withLookup(ai));
      }
    } catch (err) {
      if (_disposed || seq != _lookupSeq) return;
      _aiSupplementLoading = false;
      _aiSupplementNote = _aiUnavailableNote(err);
      _notify();
    }
  }

  static String _aiUnavailableNote(Object err) {
    if (err is EmbyViewFailure &&
        const {
          'learning_ai_credentials',
          'learning_ai_url',
          'learning_ai_model',
        }.contains(err.code)) {
      return 'AI 未配置，语境讲解不可用（设置 → AI 字幕）';
    }
    return err is EmbyViewFailure
        ? 'AI 补充失败：${err.reason}'
        : 'AI 补充失败，可稍后重新点词';
  }

  /// Entry for the open lookup, including an AI supplement that is ready.
  VocabEntry _entryFor(
    String word,
    BilingualCue cue,
    WordLookupResult? res,
    PlaybackSnapshot play,
  ) {
    final now = DateTime.now().toUtc();
    final targetWord = res?.lemma.isNotEmpty == true ? res!.lemma : word;
    var entry = VocabEntry(
      id: '${play.target.itemId}_${normalizeLearningWord(targetWord)}_${now.microsecondsSinceEpoch}',
      kind: VocabKind.word,
      word: targetWord,
      meaning: '',
      sentenceForeign: cue.foreignText,
      sentenceTranslation: cue.translation,
      itemId: play.target.itemId,
      itemTitle: _currentMediaTitle(),
      seasonNumber: play.item?.seasonNumber,
      episodeNumber: play.target.episodeNumber ?? play.item?.episodeNumber,
      timestamp: cue.start,
      createdAt: now,
      updatedAt: now,
    );
    if (res != null) entry = entry.withLookup(res);
    final ai = identical(res, _wordResult) ? _aiSupplement : null;
    if (ai != null) entry = entry.withLookup(ai);
    return entry;
  }

  Future<void> _autoSaveWordIfNeeded(
    String word,
    BilingualCue cue,
    WordLookupResult res,
  ) async {
    final service = _learning;
    final play = _lastPlay;
    if (service == null || play == null) return;
    final entry = _entryFor(word, cue, res, play);
    try {
      await service.load();
      if (service.containsWord(entry.word, itemId: play.target.itemId) ||
          service.containsWord(word, itemId: play.target.itemId)) {
        return;
      }
      final saved = await service.saveVocab(entry);
      if (_disposed) return;
      // An AI supplement that arrived while saving goes into the new entry.
      final ai = identical(res, _wordResult) ? _aiSupplement : null;
      if (ai != null && !saved.hasAiDetails) {
        await service.updateVocab(saved.id, (e) => e.withLookup(ai));
      }
      final message = '已自动加入生词本「${saved.word}」';
      final undo = onActionToast;
      if (undo != null) {
        undo(message, '撤销', () => unawaited(_removeSaved(saved, undone: true)));
      } else {
        onToast?.call(message);
      }
      _notify();
    } catch (error) {
      // Keep the successful word lookup visible; the user can save it again.
      _showVocabWriteFailure(error);
    }
  }

  /// Removes a notebook entry (undo, 移出生词本, 本片生词 list).
  Future<void> removeVocabEntry(VocabEntry entry) => _removeSaved(entry);

  Future<void> _removeSaved(VocabEntry entry, {bool undone = false}) async {
    final service = _learning;
    if (service == null) return;
    try {
      await service.removeVocab(entry.id);
      if (!_disposed) {
        onToast?.call(undone ? '已撤销，「${entry.word}」移出生词本' : '已从生词本移除「${entry.word}」');
      }
      _notify();
    } catch (error) {
      _showVocabWriteFailure(error);
    }
  }

  Future<void> analyzeCueSentence(BilingualCue cue) async {
    _pauseForLookup();
    final sameCue = _selectedCue?.id == cue.id;
    _selectedCue = cue;
    _showingSentenceAnalysis = true;
    if (sameCue && _sentenceResult != null && _sentenceError == null) {
      _notify();
      return;
    }
    _sentenceLoading = true;
    _sentenceError = null;
    _sentenceResult = null;
    final seq = ++_sentenceSeq;
    _notify();

    final service = _learning;
    if (service == null) {
      _sentenceLoading = false;
      _sentenceError = '当前未启用 AI 学习服务。';
      _notify();
      return;
    }

    try {
      final result = await service.analyzeSentence(
        cue.foreignText,
        translation: cue.translation,
        language: foreignLanguageHint,
        mediaTitle: _currentMediaTitle(),
      );
      if (_disposed || seq != _sentenceSeq) return;
      _sentenceLoading = false;
      _sentenceResult = result;
      _notify();
    } catch (err) {
      if (_disposed || seq != _sentenceSeq) return;
      _sentenceLoading = false;
      _sentenceError = err is EmbyViewFailure ? err.reason : '整句精讲失败，请重试。';
      _notify();
    }
  }

  void switchLookupTab({required bool sentence}) {
    final cue = _selectedCue ?? displayCue;
    if (cue == null) return;
    if (sentence) {
      unawaited(analyzeCueSentence(cue));
    } else {
      _showingSentenceAnalysis = false;
      _notify();
    }
  }

  void closeLookup({
    bool resumeIfPausedByLookup = true,
    bool exitWordFocusToo = false,
  }) {
    if (!hasLookupOpen && _selectedCue == null && !exitWordFocusToo) return;
    _lookupSeq++;
    _sentenceSeq++;
    _selectedWord = null;
    _selectedCue = null;
    _showingSentenceAnalysis = false;
    _lookupLoading = false;
    _wordResult = null;
    _lookupError = null;
    _aiSupplement = null;
    _aiSupplementLoading = false;
    _aiSupplementNote = null;
    _sentenceLoading = false;
    _sentenceResult = null;
    _sentenceError = null;
    if (exitWordFocusToo) {
      _wordFocusActive = false;
      _focusedWordIndex = 0;
    }
    if (resumeIfPausedByLookup &&
        (_pausedByLookup || _pausedByHover || (exitWordFocusToo && _pausedByWordFocus)) &&
        !_wordFocusActive) {
      _pausedByLookup = false;
      _pausedByHover = false;
      _pausedByWordFocus = false;
      unawaited(_session.resume());
    }
    _notify();
  }

  /// Toggles the open word: saves it, or removes it if already saved.
  Future<void> saveCurrentWord() async {
    final service = _learning;
    final cue = _selectedCue;
    final word = _selectedWord;
    final play = _lastPlay;
    if (service == null || cue == null || word == null || play == null) return;

    final entry = _entryFor(word, cue, _wordResult, play);
    try {
      await service.load();
      final existing = service.findWord(entry.word, itemId: play.target.itemId) ??
          service.findWord(word, itemId: play.target.itemId);
      if (existing != null) {
        await service.removeVocab(existing.id);
        if (!_disposed) onToast?.call('已从生词本移除「$word」');
      } else {
        await service.saveVocab(entry);
        if (!_disposed) onToast?.call('已加入生词本「${entry.word}」');
      }
      _notify();
    } catch (error) {
      _showVocabWriteFailure(error);
    }
  }

  Future<void> saveCueAsQuote(BilingualCue cue) async {
    final service = _learning;
    final play = _lastPlay;
    if (service == null || play == null) return;
    final now = DateTime.now().toUtc();
    final entry = VocabEntry(
      id: 'quote_${play.target.itemId}_${cue.start.inMilliseconds}_${now.microsecondsSinceEpoch}',
      kind: VocabKind.quote,
      word: cue.foreignText,
      meaning: _sentenceResult?.translation.isNotEmpty == true
          ? _sentenceResult!.translation
          : (cue.translation ?? ''),
      notes: _sentenceResult?.structure ?? '',
      sentenceForeign: cue.foreignText,
      sentenceTranslation: cue.translation,
      itemId: play.target.itemId,
      itemTitle: _currentMediaTitle(),
      seasonNumber: play.item?.seasonNumber,
      episodeNumber: play.target.episodeNumber ?? play.item?.episodeNumber,
      timestamp: cue.start,
      createdAt: now,
      updatedAt: now,
    );
    try {
      await service.saveVocab(entry);
      if (!_disposed) onToast?.call('已收藏金句到生词本');
      _notify();
    } catch (error) {
      _showVocabWriteFailure(error);
    }
  }

  void _showVocabWriteFailure(Object error) {
    if (_disposed) return;
    onToast?.call(error is EmbyViewFailure
        ? error.reason
        : '生词本保存失败，请重试。');
  }

  void speak(String text) {
    final service = _learning;
    if (service == null) return;
    unawaited(service.speak(text, language: foreignLanguageHint));
  }

  String _currentMediaTitle() {
    final item = _lastPlay?.item;
    if (item == null) return '影片';
    if (item.kind == MediaKind.episode &&
        item.seriesName != null &&
        item.seriesName!.trim().isNotEmpty) {
      return item.seriesName!.trim();
    }
    return item.title.trim().isNotEmpty ? item.title.trim() : '影片';
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _autoTranslateTimer?.cancel();
    unawaited(_vocabSub?.cancel());
    if (_captureEnabled || _nativeSuppressed) {
      _captureEnabled = false;
      _nativeSuppressed = false;
      unawaited(_session.setLearningCapture(enabled: false, hideNative: false));
    }
    unawaited(_learning?.stopSpeaking() ?? Future.value());
    super.dispose();
  }
}
