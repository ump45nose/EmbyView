import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../embyview.dart';
import '../../learning/learning_ai_client.dart' show learningAiSettingsPathLabel;
import 'learning_state.dart';
export 'learning_state.dart';

/// Shared player learning controller for one account and one PlaybackSession.
///
/// Interface (read [state], never mutate its collections):
/// - generation/itemId, enabled/screenLocked, cues/hasCues/activeCueIndex/
///   activeCue/displayCue/foreignLanguageHint/subtitleOffset: live session and
///   subtitle panel projection. setEnabled/toggleEnabled, setSubtitleOffset,
///   jumpPreviousCue/jumpNextCue/jumpToCue/jumpToCueById/repeatCurrentCue,
///   filteredCues for dialogue search. Pending jumps update immediately and
///   anchor subsequent navigation until the session catches up.
/// - loopingCue/loopRange/singleRepeatEnabled, autoPause, hoverPause,
///   pauseOnLookup: toggleLoopCue/toggleLoopCurrent/setSingleRepeat,
///   toggleAutoPause/toggleHoverPause/togglePauseOnLookup/setSubtitleHovered.
/// - maskMode/peeking/translatingCurrentCue: setMaskMode/cycleMaskMode,
///   beginPeek/setPeeking/togglePeeking/ensureCueTranslated.
/// - wordTokens/wordFocusActive/focusedWordIndex; enter/step/confirm/exitWordFocus.
///   selectedWord/selectedCue/hasLookupOpen/lookupLoading/wordResult/lookupError,
///   aiSupplement/aiSupplementLoading/aiSupplementNote, showingSentenceAnalysis/
///   sentenceLoading/sentenceResult/sentenceError: lookupWordInCue,
///   requestAiExplain/analyzeCueSentence/switchLookupTab/closeLookup.
///   focusTags/autoSaveWordEnabled come from account preferences.
/// - voiceAvailable/voiceLookupOpen/voiceSnapshot: openVoiceLookup starts the
///   recognizer, stopVoiceLookup finishes it, closeVoiceLookup cancels it;
///   lookupSpokenWord also accepts a platform transcription.
/// - notebookOpen/vocab/syncStatus/savingWord/enrichingIds: loadVocab,
///   openNotebook/closeNotebook, saveCurrentWord (toggle), saveCueAsQuote,
///   removeVocabEntry/setMastered/enrichEntry/filteredVocab/exportVocab/speak,
///   isWordSaved/vocabForCurrentItem, targetForEntry.
/// - notice/noticeRevision: Mac status/failure text; consume once, clearNotice.
///   Focus, rendering, keyboard/remote bindings and navigation to another
///   PlayTarget belong to pages. This object never opens a new session.
///
/// SubtitlePanel is borrowed (shared with track controls); pass the existing
/// panel, or bind through services. Dispose cancels subscriptions, not the
/// session, service or shared panel. VocabSyncCapability is optional; adapters
/// may supply clipWriter and sync sources explicitly. Clip capture has one second
/// of context each side and runs in the background after a successful word save.
/// Optional shortcutLabels are platform-supplied, presentation-only key names. A generation change invalidates pending UI results.
final class LearningLogic extends ChangeNotifier {
  LearningLogic({
    EmbyViewServices? services,
    required PlaybackSession session,
    EmbyViewLearning? learning,
    LocalPreferences Function()? preferences,
    SubtitlePanel? subtitlePanel,
    ClipCapturer? clipCapturer,
    Future<String> Function(String, Uint8List)? clipWriter,
    Stream<VocabSyncStatus>? syncStatus,
    VocabSyncStatus? currentSyncStatus,
    Map<ShortcutAction, String> shortcutLabels = const {},
    bool initialEnabled = false,
    this.manageNativeCapture = true,
    this.autoEnableOnForeign = true,
    this.autoPairBilingualTrack = true,
    this.autoTranslateBilingual = true,
    this.autoAiSupplement = true,
  }) : _session = session,
       _learning = learning ?? services?.learning,
       _preferences =
           preferences ??
           (() => services?.preferences.current ?? const LocalPreferences()),
       _capturer = clipCapturer,
       _shortcutLabels = Map.unmodifiable(shortcutLabels),
       _voice = services?.voice,
       _enabled = initialEnabled {
    final svc = _learning;
    final capability = svc is VocabSyncCapability
        ? svc as VocabSyncCapability
        : null;
    _writeClip = clipWriter ?? capability?.writeClip;
    _syncStatus = currentSyncStatus ?? capability?.currentSyncStatus;
    _panel = subtitlePanel ?? services?.subtitles?.bind(session);
    _state = _snapshot();
    _subscribeLearning();
    _syncSub = (syncStatus ?? capability?.syncStatus)?.listen((status) {
      if (_disposed) return;
      _syncStatus = status;
      _notify();
    });
    _playSub = session.changes.listen((event) {
      if (_disposed || event.generation != session.snapshot.generation) return;
      _syncPlayback(session.snapshot, _panel?.snapshot);
    });
    _panelSub = _panel?.changes.listen((event) {
      if (_disposed || event.generation != session.snapshot.generation) return;
      _syncPlayback(session.snapshot, _panel.snapshot);
    });
    _syncPlayback(session.snapshot, _panel?.snapshot);
    _notify();
    unawaited(loadVocab());
  }

  final PlaybackSession _session;
  final EmbyViewLearning? _learning;
  final LocalPreferences Function() _preferences;
  final ClipCapturer? _capturer;
  final Map<ShortcutAction, String> _shortcutLabels;
  final VoiceInput? _voice;
  final bool manageNativeCapture;
  final bool autoEnableOnForeign;
  final bool autoPairBilingualTrack;
  final bool autoTranslateBilingual;
  final bool autoAiSupplement;
  StreamSubscription<VoiceSnapshot>? _voiceSub;
  VoiceSnapshot? _voiceSnapshot;
  int _voiceToken = 0;
  bool _voiceOwned = false;
  int? _voiceRevision;

  late final Future<String> Function(String, Uint8List)? _writeClip;
  late final SubtitlePanel? _panel;
  late final StreamSubscription<PlaybackSnapshot> _playSub;
  StreamSubscription<SubtitleSnapshot>? _panelSub;
  StreamSubscription<VocabSyncStatus>? _syncSub;
  VocabSyncStatus? _syncStatus;
  late LearningState _state;
  LearningState get state => _state;
  LocalPreferences get _prefs => _preferences();
  Set<ExamTag> get focusTags => _prefs.learningFocusTags;
  bool get autoSaveWordEnabled => _prefs.learningAutoSaveWord;
  bool _pauseOnLookup = true,
      _voiceLookupOpen = false,
      _pausedByNotebook = false;
  Duration _subtitleOffset = Duration.zero;
  int _epoch = 0;
  String? _notice;
  int _noticeRevision = 0;
  Future<bool>? _pendingPause;
  int _pauseRevision = 0;
  bool _current(int epoch) =>
      !_disposed &&
      epoch == _epoch &&
      _lastPlay?.generation == _session.snapshot.generation &&
      _lastPlay?.target.itemId == _session.snapshot.target.itemId;
  bool _lookupCurrent(int seq) =>
      !_disposed &&
      seq == _lookupSeq &&
      _lastPlay?.generation == _session.snapshot.generation &&
      _lastPlay?.target.itemId == _session.snapshot.target.itemId;
  void _message(String message) {
    if (!_disposed) {
      _notice = message;
      ++_noticeRevision;
      _notify();
    }
  }

  Future<bool> _command(Future<void> Function() action) async {
    final epoch = _epoch;
    if (!_current(epoch)) return false;
    try {
      await action();
      return _current(epoch);
    } catch (e) {
      if (_current(epoch)) {
        _message(e is EmbyViewFailure ? e.reason : '操作失败，请重试。');
      }
      return false;
    }
  }

  Future<bool> _pause() {
    ++_pauseRevision;
    return _pendingPause = _command(_session.pause);
  }

  Future<void> _resume() async {
    final epoch = _epoch, revision = _pauseRevision;
    final pending = _pendingPause;
    if (pending != null && !await pending) return;
    if (_current(epoch) &&
        revision == _pauseRevision &&
        !_notebookOpen &&
        !_wordFocusActive &&
        (!_pausedByLookup || !hasLookupOpen)) {
      await _command(_session.resume);
    }
  }

  Duration _seekTarget(Duration start) {
    final target = start + _subtitleOffset;
    return target.isNegative ? Duration.zero : target;
  }

  void setSubtitleOffset(Duration offset) {
    if (_disposed) return;
    _subtitleOffset = offset;
    _syncPlayback(_session.snapshot, _panel?.snapshot);
    _notify();
  }

  void togglePauseOnLookup() {
    _pauseOnLookup = !_pauseOnLookup;
    _message(_pauseOnLookup ? '已开启查词自动暂停' : '已关闭查词自动暂停');
  }

  Future<void> repeatCurrentCue() async {
    final cue = activeCue ?? _nearestCue();
    if (cue == null) {
      _message('当前没有可复读的字幕句');
      return;
    }
    await _jumpToCue(cue, label: '重播本句');
  }

  Future<void> openVoiceLookup() async {
    if (_disposed || _voiceLookupOpen) return;
    final voice = _voice;
    if (voice == null) {
      _message('当前设备不支持语音搜索');
      return;
    }
    final token = ++_voiceToken;
    _voiceLookupOpen = _voiceOwned = true;
    _voiceRevision = voice.snapshot.revision;
    _voiceSnapshot = voice.snapshot;
    _voiceSub = voice.changes.listen((snap) {
      if (_disposed ||
          token != _voiceToken ||
          snap.revision == _voiceRevision) {
        return;
      }
      _voiceRevision = snap.revision;
      _voiceSnapshot = snap;
      _notify();
      if (snap.phase == VoicePhase.completed) {
        final text = (snap.finalText ?? snap.partialText).trim();
        _finishVoice(cancel: false);
        if (text.isNotEmpty) unawaited(lookupSpokenWord(text));
      } else if (snap.phase == VoicePhase.failed) {
        _finishVoice(cancel: false);
        _message(snap.failure?.reason ?? '语音识别失败，请重试。');
      }
    });
    _notify();
    try {
      await voice.start(localeId: foreignLanguageHint ?? 'en-US');
    } catch (e) {
      if (!_disposed && token == _voiceToken) {
        _finishVoice(cancel: false);
        _message(e is EmbyViewFailure ? e.reason : '语音识别失败，请重试。');
      }
    }
  }

  Future<void> stopVoiceLookup() async {
    if (_voiceOwned && _voice != null && !await _command(_voice.stop)) {
      _finishVoice(cancel: true);
    }
  }

  void closeVoiceLookup() => _finishVoice(cancel: true);

  void _finishVoice({required bool cancel, bool notify = true}) {
    ++_voiceToken;
    unawaited(_voiceSub?.cancel());
    _voiceSub = null;
    final owned = _voiceOwned;
    _voiceOwned = _voiceLookupOpen = false;
    _voiceSnapshot = null;
    if (owned && cancel && _voice != null) {
      unawaited(Future<void>.sync(_voice.cancel).catchError((_) {}));
    }
    if (notify) _notify();
  }

  Future<void> lookupSpokenWord(String text) async {
    final word = text.trim();
    if (_disposed || word.isEmpty) return;
    if (_voiceLookupOpen) _finishVoice(cancel: true);
    final cue = displayCue ?? _nearestCue();
    await lookupWordInCue(
      word,
      cue ??
          BilingualCue(
            id: '',
            start: _lastPlay?.position ?? Duration.zero,
            end: _lastPlay?.position ?? Duration.zero,
            foreignText: word,
          ),
    );
  }

  Future<void> requestAiExplain() async {
    final word = _selectedWord, cue = _selectedCue, result = _wordResult;
    if (_disposed ||
        word == null ||
        cue == null ||
        _aiSupplementLoading ||
        _lookupLoading) {
      return;
    }
    if (result == null && autoAiSupplement) {
      await lookupWordInCue(word, cue);
      return;
    }
    _aiSupplementLoading = true;
    _aiSupplementNote = null;
    _notify();
    await _loadAiSupplement(_lookupSeq, word, cue, result, stepping: false);
  }

  Future<void> loadVocab() async {
    final svc = _learning;
    if (svc == null) return;
    await _command(svc.load);
    _notify();
  }

  Future<void> setMastered(String id, bool mastered) async {
    final svc = _learning;
    if (svc != null) await _command(() => svc.setMastered(id, mastered));
    _notify();
  }

  List<BilingualCue> filteredCues(String query) {
    final q = query.trim().toLowerCase();
    return List.unmodifiable(
      state.cues.where(
        (c) =>
            q.isEmpty ||
            c.foreignText.toLowerCase().contains(q) ||
            (c.translation?.toLowerCase().contains(q) ?? false),
      ),
    );
  }

  List<VocabEntry> filteredVocab({
    bool? mastered,
    ExamTag? tag,
    String? itemId,
    String query = '',
    bool byFrequency = false,
  }) {
    final q = query.trim().toLowerCase();
    final rows = state.vocab
        .where(
          (e) =>
              (mastered == null || e.mastered == mastered) &&
              (tag == null || e.examTags.contains(tag)) &&
              (itemId == null || e.itemId == itemId) &&
              (q.isEmpty ||
                  [
                    e.word,
                    e.meaning,
                    e.contextMeaning,
                    e.sentenceForeign,
                    e.sentenceTranslation ?? '',
                    e.itemTitle,
                  ].any((t) => t.toLowerCase().contains(q))),
        )
        .toList();
    rows.sort((a, b) {
      if (byFrequency && a.frequencyRank != b.frequencyRank) {
        if (a.frequencyRank == null) return 1;
        if (b.frequencyRank == null) return -1;
        return a.frequencyRank!.compareTo(b.frequencyRank!);
      }
      return b.createdAt.compareTo(a.createdAt);
    });
    return List.unmodifiable(rows);
  }

  final _enrichingIds = <String>{};
  Future<void> enrichEntry(VocabEntry entry) async {
    final svc = _learning;
    if (_disposed || svc == null || !_enrichingIds.add(entry.id)) return;
    _notify();
    var localDone = entry.hasLocalDetails;
    try {
      if (!localDone) {
        final local = await svc.lookupWordFast(entry.word);
        if (_disposed) return;
        if (local != null) {
          await svc.updateVocab(entry.id, (e) => e.withLookup(local));
          localDone = true;
        }
      }
      if (_disposed) return;
      final ai = await svc.lookupWord(
        entry.word,
        sentence: entry.sentenceForeign,
        translation: entry.sentenceTranslation,
        mediaTitle: entry.itemTitle,
      );
      if (!_disposed) await svc.updateVocab(entry.id, (e) => e.withLookup(ai));
    } catch (error) {
      final reason = error is EmbyViewFailure ? error.reason : '请稍后重试。';
      _message(localDone ? '已用本机词库补全；AI 讲解未完成：$reason' : '补全失败：$reason');
    } finally {
      _enrichingIds.remove(entry.id);
      _notify();
    }
  }

  String exportVocab(Iterable<VocabEntry> entries, {required bool anki}) =>
      (anki
          ? _learning?.exportAnkiTsv(entries)
          : _learning?.exportMarkdown(entries)) ??
      '';

  PlayTarget targetForEntry(VocabEntry entry) => PlayTarget(
    itemId: entry.itemId,
    startAt: entry.timestamp,
    episodeNumber: entry.episodeNumber,
  );

  Future<VocabEntry> _saveWithClip(
    VocabEntry entry,
    BilingualCue cue,
    int epoch,
  ) async {
    final svc = _learning!;
    final saved = await svc.saveVocab(entry);
    final capturer = _capturer, writer = _writeClip;
    if (saved.clip != null ||
        capturer == null ||
        writer == null ||
        !_current(epoch)) {
      return saved;
    }
    final start = _seekTarget(cue.start) - const Duration(seconds: 1);
    final end = _seekTarget(cue.end) + const Duration(seconds: 1);
    final duration = _lastPlay?.duration;
    final captureStart = start.isNegative ? Duration.zero : start;
    final captureEnd = duration != null && end > duration ? duration : end;
    // The save future (and savingWord) must complete before any platform
    // capture, disk I/O or NAS write. Capture is tied to the original session;
    // once valid bytes exist, attaching them to the saved ID is independent
    // of the UI/card lifetime.
    unawaited(
      Future<void>(() async {
        if (!_current(epoch)) return;
        try {
          final bytes = await capturer.capture(
            start: captureStart,
            end: captureEnd,
          );
          if (bytes == null || bytes.isEmpty) {
            debugPrint('Learning clip capture unavailable');
            return;
          }
          if (!_current(epoch)) return;
          final file = await writer(saved.id, bytes);
          await svc.updateVocab(saved.id, (e) => e.copyWith(clip: file));
        } catch (error) {
          debugPrint(
            'Learning clip capture/write failed: ${error.runtimeType}',
          );
        }
      }),
    );
    return saved;
  }

  StreamSubscription<List<VocabEntry>>? _vocabSub;
  PlaybackSnapshot? _lastPlay;
  List<SubtitleCue>? _lastPrimaryCues;
  List<SubtitleCue>? _lastSecondaryCues;
  String? _lastPrimaryLang;
  String? _lastSecondaryLang;
  String? _lastSelectedTrackId, _lastSecondaryTrackId;
  List<SubtitleCue>? _lastPairedZhCues;
  bool _lastFollowPlayer = false;
  LiveNativeSubtitleCue? _lastNativeCue;
  String? _autoPairedTrackKey;
  bool _autoPairing = false;
  PlaybackTrack? _awaitingPairText;
  VoidCallback? _afterEntryHint;
  List<SubtitleTrackState> _panelTracks = const [];

  /// What the paired Chinese track has really delivered so far: a Chinese
  /// line, or only foreign ones (a mislabeled track).
  bool _pairedChineseSeen = false;
  bool _pairedChineseAbsent = false;
  final Set<String> _pairedForeignLines = {};

  final Map<String, String> _liveTranslations = {};
  final Set<String> _translatingKeys = {};
  Timer? _autoTranslateTimer;
  bool _autoTranslateAuthFailed = false;

  bool _enabled;

  /// Set once the user turns learning mode off by hand; blocks auto-enable for
  /// the rest of this player page, including later episodes.
  bool _manuallyDisabled = false;

  /// Item already evaluated for auto-enable, so each item auto-enters at most once.
  String? _autoEnabledItemId;
  bool _screenLocked = false;
  bool _notebookOpen = false;
  bool _notebookClosing = false;
  LearningMaskMode _maskMode = LearningMaskMode.bilingual;
  bool _peeking = false;
  bool _autoPause = false;
  bool _hoverPause = true;
  BilingualCue? _loopingCue;
  bool _singleRepeatEnabled = false;
  List<BilingualCue> _documentCues = const [];
  final List<BilingualCue> _liveCues = [];
  BilingualCue? _currentLiveCue;
  List<BilingualCue> _cues = const [];
  int _activeCueIndex = -1;
  String? _pendingCueId;
  DateTime? _pendingCueSetAt;

  int? get _pendingCueIndex {
    final id = _pendingCueId;
    if (id == null) return null;
    final idx = _cues.indexWhere((c) => c.id == id);
    return idx < 0 ? null : idx;
  }

  void _clearPendingCue() {
    _pendingCueId = null;
    _pendingCueSetAt = null;
  }

  static String _cueTime(Duration time) {
    final seconds = time.isNegative ? 0 : time.inSeconds;
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }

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
    if (cue == null || _hasReadyChineseTrack) return false;
    if (cue.translation?.trim().isNotEmpty == true) return false;
    return _translatingKeys.contains(cue.foreignText.trim());
  }

  /// A finished Chinese track is chosen next to a foreign one. Its lines may
  /// start later, end sooner or be missing for a sentence; such a gap is not
  /// a reason to ask AI for a translation. AI tracks that do not cover the
  /// whole media yet and forced tracks, which only cover signs, do not count;
  /// picture tracks count once their text has been read.
  bool get _hasReadyChineseTrack {
    if (_autoPairing) return true;
    final play = _lastPlay;
    final tracks = [
      for (final id in [play?.selectedSubtitleId, play?.secondarySubtitleId])
        play?.subtitleTracks.where((t) => t.id == id).firstOrNull,
    ].nonNulls.toList();
    if (tracks.length < 2) return false;
    final chinese = tracks
        .where(
          (t) =>
              isChineseLanguageCode(t.language) ||
              isChineseLanguageCode(t.name),
        )
        .toList();
    if (chinese.length != 1) return false;
    final track = chinese.single;
    final state = _panelTracks.where((t) => t.trackId == track.id).firstOrNull;
    final complete = state?.isComplete ?? track.source != PlaybackTrackSource.ai;
    if (!complete || track.isForced) return false;
    return _pairedChineseSeen ||
        (!_pairedChineseAbsent && !_isBitmapFormat(track.format));
  }

  void _resetPairedTrack() {
    _afterEntryHint = null;
    _autoPairing = false;
    _pairedChineseSeen = false;
    _pairedChineseAbsent = false;
    _pairedForeignLines.clear();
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
      translation: distinctSubtitleText(cue.foreignText, translated),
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
      _selectedCue != null &&
      (_selectedWord != null || _showingSentenceAnalysis);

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

  void _subscribeLearning() {
    unawaited(_vocabSub?.cancel());
    _vocabSub = _learning?.vocabChanges.listen((_) => _notify());
  }

  bool isWordSaved(String word, {bool currentItemOnly = false}) {
    final l = _learning;
    if (l == null) return false;
    final itemId = currentItemOnly ? _lastPlay?.target.itemId : null;
    if (currentItemOnly && itemId == null) return false;
    final lemma =
        _selectedWord != null &&
            normalizeLearningWord(word) == normalizeLearningWord(_selectedWord!)
        ? (_wordResult?.lemma.isNotEmpty == true
              ? _wordResult!.lemma
              : _aiSupplement?.lemma)
        : null;
    return l.containsWord(word, itemId: itemId) ||
        (lemma?.isNotEmpty == true && l.containsWord(lemma!, itemId: itemId));
  }

  List<VocabEntry> vocabForCurrentItem() {
    final itemId = _lastPlay?.target.itemId;
    if (itemId == null || itemId.isEmpty) return const [];
    return [
      for (final e in vocab)
        if (e.itemId == itemId) e,
    ];
  }

  void _resetForGeneration({bool itemChanged = true}) {
    ++_epoch;
    _pendingPause = null;
    _notebookOpen = _notebookClosing = false;
    _pausedByNotebook = false;
    _finishVoice(cancel: true, notify: false);
    _lastLoopSeekAt = null;
    _notice = null;
    _documentCues = const [];
    _liveCues.clear();
    _currentLiveCue = null;
    _lastNativeCue = null;
    _lastSelectedTrackId = null;
    _cues = const [];
    _lastPrimaryCues = null;
    _lastSecondaryCues = null;
    _lastPairedZhCues = null;
    _lastSecondaryTrackId = null;
    _activeCueIndex = -1;
    _clearPendingCue();
    _loopingCue = null;
    if (itemChanged) _singleRepeatEnabled = false;
    _pendingWordSaves.clear();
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
    _awaitingPairText = null;
    _resetPairedTrack();
    _liveTranslations.clear();
    _translatingKeys.clear();
    _autoTranslateTimer?.cancel();
    _autoTranslateTimer = null;
    _autoTranslateAuthFailed = false;
    closeLookup(resumeIfPausedByLookup: false);
    _notify();
  }

  void _syncPlayback(PlaybackSnapshot play, SubtitleSnapshot? sub) {
    final prevPlay = _lastPlay;
    _lastPlay = play;

    if (prevPlay != null &&
        (prevPlay.generation != play.generation ||
            prevPlay.target.itemId != play.target.itemId)) {
      _resetForGeneration(
        itemChanged: prevPlay.target.itemId != play.target.itemId,
      );
      _lastPlay = play;
    }

    var changed = false;
    if (play.selectedSubtitleId != _lastSelectedTrackId ||
        play.secondarySubtitleId != _lastSecondaryTrackId) {
      final primarySwitched =
          prevPlay != null &&
          _lastSelectedTrackId != null &&
          play.selectedSubtitleId != _lastSelectedTrackId;
      _clearPendingCue();
      _lastSecondaryTrackId = play.secondarySubtitleId;
      _lastSelectedTrackId = play.selectedSubtitleId;
      _liveCues.clear();
      _currentLiveCue = null;
      _lastNativeCue = null;
      _resetPairedTrack();
      if (primarySwitched) {
        _awaitingPairText = null;
        ++_epoch;
        _pendingWordSaves.clear();
        _autoTranslateTimer?.cancel();
        _autoTranslateTimer = null;
        _liveTranslations.clear();
        _translatingKeys.clear();
        _autoTranslateAuthFailed = false;
        closeLookup(resumeIfPausedByLookup: false);
      }
      changed = true;
    }

    final validSub =
        sub != null &&
            sub.generation == play.generation &&
            (sub.selectedTrackId == null ||
                sub.selectedTrackId == play.selectedSubtitleId) &&
            (sub.secondaryTrackId == null ||
                sub.secondaryTrackId == play.secondarySubtitleId)
        ? sub
        : null;
    _panelTracks = validSub?.tracks ?? const [];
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

    final pairedZhCues =
        primaryCues == null &&
            primaryTrack != null &&
            !isChineseLanguageCode(primaryLang) &&
            secondaryCues != null &&
            isChineseLanguageCode(secondaryLang)
        ? secondaryCues
        : secondaryCues == null &&
              secondaryTrack != null &&
              !isChineseLanguageCode(secondaryLang) &&
              primaryCues != null &&
              isChineseLanguageCode(primaryLang)
        ? primaryCues
        : null;
    // Only one of two chosen tracks has a full document; the player supplies
    // the other line by line. A foreign document keeps its sentence list and
    // takes the Chinese line as its translation. In any other pairing the
    // document alone would hide the second track, so follow the player.
    final halfDocumented =
        primaryTrack != null &&
        secondaryTrack != null &&
        (primaryCues == null) != (secondaryCues == null);
    final documentIsForeign = primaryCues != null
        ? !isChineseLanguageCode(primaryLang) &&
              isChineseLanguageCode(secondaryLang)
        : !isChineseLanguageCode(secondaryLang) &&
              isChineseLanguageCode(primaryLang);
    final followPlayer = halfDocumented && !documentIsForeign;
    final pairedChanged = !identical(pairedZhCues, _lastPairedZhCues);
    _lastPairedZhCues = pairedZhCues;
    if (!identical(primaryCues, _lastPrimaryCues) ||
        !identical(secondaryCues, _lastSecondaryCues) ||
        primaryLang != _lastPrimaryLang ||
        secondaryLang != _lastSecondaryLang ||
        followPlayer != _lastFollowPlayer) {
      _lastFollowPlayer = followPlayer;
      _lastPrimaryCues = primaryCues;
      _lastSecondaryCues = secondaryCues;
      _lastPrimaryLang = primaryLang;
      _lastSecondaryLang = secondaryLang;
      _documentCues = pairedZhCues != null || followPlayer
          ? const []
          : buildBilingualCues(
              primaryCues: primaryCues,
              secondaryCues: secondaryCues,
              primaryLanguage: primaryLang,
              secondaryLanguage: secondaryLang,
            );
      if (primaryCues != null && secondaryCues != null) {
        // Judge the track by its own text, not by how well the times line up.
        final chinese = isChineseLanguageCode(primaryLang)
            ? primaryCues
            : secondaryCues;
        _pairedChineseSeen = chinese.any(
          (c) => _isChineseText(chineseSubtitleCueText(c)),
        );
        _pairedChineseAbsent = !_pairedChineseSeen;
      }
      changed = true;
    }

    if (pairedChanged && pairedZhCues != null) {
      for (var i = 0; i < _liveCues.length; i++) {
        final cue = _liveCues[i];
        if (cue.translation != null) continue;
        final trans = _matchPairedTranslation(pairedZhCues, cue.start, cue.end);
        if (trans != null) {
          _liveCues[i] = BilingualCue(
            id: cue.id,
            start: cue.start,
            end: cue.end,
            foreignText: cue.foreignText,
            translation: distinctSubtitleText(cue.foreignText, trans),
          );
          changed = true;
        }
      }
    }
    final nativeCue = play.liveNativeSubtitle;
    if (!identical(nativeCue, _lastNativeCue) ||
        (pairedChanged && nativeCue != null)) {
      _lastNativeCue = nativeCue;
      if (nativeCue == null) {
        if (_currentLiveCue != null) {
          _currentLiveCue = null;
          changed = true;
        }
      } else {
        final line = _bilingualFromNativeCue(
          nativeCue,
          primaryLang,
          secondaryLang,
          pairedZhCues: pairedZhCues,
        );
        final chineseSide = cleanSubtitleCueText(
          (isChineseLanguageCode(primaryLang)
                  ? nativeCue.primaryText
                  : nativeCue.secondaryText) ??
              '',
        );
        if (_isChineseText(chineseSide)) {
          _pairedChineseSeen = true;
        } else if (tokenizeLearningText(chineseSide).any((t) => t.isWord)) {
          // Music notes and punctuation say nothing about the language, and
          // the player may report one line several times.
          _pairedForeignLines.add(chineseSide);
          if (_pairedForeignLines.length >= 3) _pairedChineseAbsent = true;
        }
        final built = line == null ? null : _keepEndedTranslation(line);
        _currentLiveCue = built;
        final pairedLine = built?.translation?.trim() ?? '';
        if (halfDocumented && documentIsForeign && pairedLine.isNotEmpty) {
          _liveTranslations[built!.foreignText.trim()] = pairedLine;
        }
        if (built != null) {
          final existing = _liveCues.indexWhere(
            (c) =>
                c.id == built.id ||
                (c.foreignText == built.foreignText &&
                    (c.start - built.start).abs() < const Duration(seconds: 2)),
          );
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
            (nextCues.isNotEmpty &&
                _cues.isNotEmpty &&
                nextCues.first.id != _cues.first.id) ||
            changed)) {
      _cues = nextCues;
      if (_loopingCue != null && !_cues.any((c) => c.id == _loopingCue!.id)) {
        _loopingCue = null;
      } else if (_loopingCue != null) {
        _loopingCue = _cues.firstWhere((c) => c.id == _loopingCue!.id);
      }
      changed = true;
    }

    final resolved = activeBilingualCueIndex(
      _cues,
      play.position - _subtitleOffset,
    );
    final pendingIndex = _pendingCueIndex;
    if (_pendingCueId != null &&
        (pendingIndex == null ||
            resolved == pendingIndex ||
            (_pendingCueSetAt != null &&
                play.phase == PlaybackPhase.playing &&
                DateTime.now().difference(_pendingCueSetAt!) >
                    const Duration(milliseconds: 900) &&
                resolved >= 0))) {
      _clearPendingCue();
    }
    final nextActive = _pendingCueIndex ?? resolved;
    if (nextActive != _activeCueIndex) {
      _activeCueIndex = nextActive;
      if (_peeking) _peeking = false;
      if (_wordFocusActive) _focusedWordIndex = 0;
      changed = true;
    }

    if (play.phase == PlaybackPhase.playing &&
        prevPlay?.phase != PlaybackPhase.playing) {
      ++_pauseRevision;
      _pausedByHover = false;
      _pausedByLookup = false;
      _pausedByWordFocus = false;
    }

    if (_enabled &&
        _singleRepeatEnabled &&
        _loopingCue == null &&
        activeCue != null) {
      _loopingCue = activeCue;
      changed = true;
    }
    _maybeAutoEnable(play);
    _syncNativeSuppression();

    if (_enabled) {
      _tryAutoPairBilingualTrack(play);
      _confirmPairText(play, validSub);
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
    if (!autoEnableOnForeign || _manuallyDisabled) return;
    final itemId = play.target.itemId;
    if (_autoEnabledItemId == itemId) return;
    if (!_isForeignWithSubtitles(play)) return;
    _autoEnabledItemId = itemId;
    if (_enabled) return;
    _setEnabled(true, autoEntering: true);
    final key = _shortcutLabels[ShortcutAction.toggleLearningMode];
    _message(
      key == null ? '外语片已自动进入学习模式 · 点控制栏学习按钮退出' : '外语片已自动进入学习模式 · 按 $key 退出',
    );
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
    if (selected.any(
      (t) => _isKnownForeign(t.language) ?? _isKnownForeign(t.name) ?? false,
    )) {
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

  void _tryAutoPairBilingualTrack(
    PlaybackSnapshot? play, {
    bool autoEntering = false,
  }) {
    if (!autoPairBilingualTrack || !_enabled || play == null) return;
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
    if (primary == null) {
      _autoPairedTrackKey = null;
      return;
    }

    final primaryIsZh =
        isChineseLanguageCode(primary.language) ||
        isChineseLanguageCode(primary.name);
    final candidates = play.subtitleTracks.where((t) {
      if (t.id == primaryId || !t.supportsSecondarySubtitle || _isBitmapFormat(t.format)) {
        return false;
      }
      final isZh =
          isChineseLanguageCode(t.language) || isChineseLanguageCode(t.name);
      return primaryIsZh ? !isZh : isZh;
    });
    final pick = _isBitmapFormat(primary.format) ? null : candidates.firstOrNull;
    final epoch = _epoch;
    bool stillCurrent() => _current(epoch) && _enabled &&
        _autoPairedTrackKey == pairKey &&
        _session.snapshot.selectedSubtitleId == primaryId;
    if (pick == null) {
      void reportUnavailable() {
        if (!stillCurrent()) return;
        final current = _session.snapshot;
        if (current.secondarySubtitleId != null ||
            current.phase == PlaybackPhase.ended ||
            current.phase == PlaybackPhase.failed) return;
        _message('没有可叠加的双语字幕');
      }

      // Only the exit hint's own expiry may surface this follow-up. A second
      // timer would overwrite a newer playback error or user action.
      if (autoEntering) {
        _afterEntryHint = reportUnavailable;
      } else {
        scheduleMicrotask(reportUnavailable);
      }
      return;
    }
    _autoPairing = true;
    unawaited(
      _command(() => _session.selectSecondarySubtitle(pick.id)).then((ok) {
        if (_disposed || _autoPairedTrackKey != pairKey) return;
        _autoPairing = false;
        if (!stillCurrent()) return;
        if (ok && _session.snapshot.secondarySubtitleId == pick.id) {
          _awaitingPairText = pick;
          _confirmPairText(_session.snapshot, _panel?.snapshot);
        }
        // A failed pairing falls back to live translation, also while paused.
        _scheduleBilingualAutoTranslate();
      }),
    );
  }

  // A renderer may accept a selection while the stream is still loading.
  // Only the selected track's own dialogue confirms a successful pairing.
  void _confirmPairText(PlaybackSnapshot play, SubtitleSnapshot? sub) {
    final pick = _awaitingPairText;
    if (pick == null) return;
    if (play.secondarySubtitleId != pick.id ||
        _autoPairedTrackKey != '${play.generation}:${play.selectedSubtitleId}' ||
        play.phase == PlaybackPhase.failed || play.phase == PlaybackPhase.ended) {
      _awaitingPairText = null;
      return;
    }
    // Wait for the same two lines the learning overlay can show. A loaded
    // document can contain dialogue minutes before the first matching cue.
    // activeCue can retain the last native line while a seek is in flight.
    // It must not confirm a pair at the new position.
    final position = play.position - _subtitleOffset;
    final cue = activeCue;
    if (cue == null ||
        position < cue.start || position >= cue.end ||
        cue.foreignText.trim().isEmpty ||
        cue.translation?.trim().isNotEmpty != true) {
      return;
    }
    final fromDocument = sub != null &&
        sub.generation == play.generation &&
        sub.secondaryTrackId == pick.id &&
        _matchPairedTranslation(sub.secondaryCues, cue.start, cue.end) != null;
    final native = play.liveNativeSubtitle;
    final fromNative = native != null &&
        position >= native.start && position < _nativeCueEnd(native) &&
        native.secondaryText?.trim().isNotEmpty == true;
    if (!fromDocument && !fromNative) return;
    _awaitingPairText = null;
    _message('已自动组合双语字幕：${pick.name}');
  }

  void _scheduleBilingualAutoTranslate() {
    if (!autoTranslateBilingual ||
        !_enabled ||
        _maskMode != LearningMaskMode.bilingual) {
      return;
    }
    if (_autoTranslateAuthFailed ||
        _learning == null ||
        _hasReadyChineseTrack) {
      return;
    }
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
    if (_disposed ||
        _hasReadyChineseTrack ||
        cue.translation?.trim().isNotEmpty == true) {
      return;
    }
    final key = cue.foreignText.trim();
    if (key.isEmpty || _liveTranslations.containsKey(key)) return;
    if (_translatingKeys.contains(key)) return;
    final service = _learning;
    if (service == null) return;
    final epoch = _epoch;

    _translatingKeys.add(key);
    _notify();
    try {
      final translated = await service.translateSentence(
        key,
        language: foreignLanguageHint,
        mediaTitle: _currentMediaTitle(),
      );
      if (!_current(epoch)) return;
      _translatingKeys.remove(key);
      if (translated.trim().isNotEmpty && !_hasReadyChineseTrack) {
        _liveTranslations.putIfAbsent(key, translated.trim);
      }
      _notify();
    } catch (err) {
      if (!_current(epoch)) return;
      _translatingKeys.remove(key);
      if (err is EmbyViewFailure &&
          (err.code == 'learning_ai_credentials' ||
              err.code == 'learning_ai_url' ||
              err.code == 'learning_ai_model' ||
              err.code == 'learning_ai_auth')) {
        _autoTranslateAuthFailed = true;
      }
      if (notifyError) {
        _message(err is EmbyViewFailure ? err.reason : '实时翻译失败，请稍后重试');
      }
      _notify();
    }
  }

  /// The Chinese line often ends just before the foreign one. Keep it when the
  /// player reports the very same foreign cue again, unless it was the previous
  /// sentence's line still on screen.
  BilingualCue _keepEndedTranslation(BilingualCue cue) {
    if (cue.translation != null) return cue;
    final index = _liveCues.indexWhere(
      (c) => c.id == cue.id && c.foreignText == cue.foreignText,
    );
    final kept = index < 0 ? null : _liveCues[index].translation;
    if (kept == null ||
        (index > 0 && _liveCues[index - 1].translation == kept)) {
      return cue;
    }
    return BilingualCue(
      id: cue.id,
      start: cue.start,
      end: cue.end,
      foreignText: cue.foreignText,
      translation: kept,
    );
  }

  static bool _isChineseText(String? text) =>
      nativeSubtitleTranslation(null, text) != null;

  static String? _matchPairedTranslation(
    List<SubtitleCue>? zhCues,
    Duration start,
    Duration end,
  ) {
    if (zhCues == null || zhCues.isEmpty) return null;
    final mid = start + (end - start) ~/ 2;
    SubtitleCue? best;
    var bestGap = const Duration(milliseconds: 1500);
    for (final c in zhCues) {
      if (c.start <= end && c.end >= start) {
        final t = chineseSubtitleCueText(c);
        if (t.isNotEmpty) return t;
      }
      final cMid = c.start + (c.end - c.start) ~/ 2;
      final gap = (cMid - mid).abs();
      if (gap < bestGap) {
        bestGap = gap;
        best = c;
      }
    }
    final text = best == null ? '' : chineseSubtitleCueText(best);
    return text.isEmpty ? null : text;
  }

  static Duration _nativeCueEnd(LiveNativeSubtitleCue cue) => cue.end > cue.start
      ? cue.end
      : cue.start + const Duration(seconds: 3);

  BilingualCue? _bilingualFromNativeCue(
    LiveNativeSubtitleCue cue,
    String? priLang,
    String? secLang, {
    List<SubtitleCue>? pairedZhCues,
  }) {
    final pRaw = cue.primaryText?.trim() ?? '',
        sRaw = cue.secondaryText?.trim() ?? '';
    if (pRaw.isEmpty && sRaw.isEmpty) return null;
    final end = _nativeCueEnd(cue);
    if (pRaw.isNotEmpty && sRaw.isNotEmpty) {
      final pZh = isChineseLanguageCode(priLang),
          sZh = isChineseLanguageCode(secLang);
      final foreign = cleanSubtitleCueText(pZh && !sZh ? sRaw : pRaw);
      final trans = cleanSubtitleCueText(pZh && !sZh ? pRaw : sRaw);
      return foreign.isEmpty
          ? null
          : BilingualCue(
              id: cue.id,
              start: cue.start,
              end: end,
              foreignText: foreign,
              translation: distinctSubtitleText(foreign, trans),
            );
    }
    if (pRaw.isEmpty &&
        isChineseLanguageCode(secLang) &&
        !isChineseLanguageCode(priLang)) {
      return null;
    }
    if (sRaw.isEmpty &&
        isChineseLanguageCode(priLang) &&
        !isChineseLanguageCode(secLang)) {
      return null;
    }
    final split = splitBilingualLines(pRaw.isNotEmpty ? pRaw : sRaw);
    final trans =
        split.translation ??
        _matchPairedTranslation(pairedZhCues, cue.start, end);
    return split.foreign.isEmpty
        ? null
        : BilingualCue(
            id: cue.id,
            start: cue.start,
            end: end,
            foreignText: split.foreign,
            translation: distinctSubtitleText(split.foreign, trans),
          );
  }

  void _syncNativeSuppression() {
    if (!manageNativeCapture) return;
    final wantCapture = _enabled;
    final hasSelectedTrack = _lastPlay?.selectedSubtitleId != null;
    final wantHide =
        _enabled &&
        (hasCues ||
            _maskMode == LearningMaskMode.blind ||
            (_maskMode == LearningMaskMode.foreignOnly && hasSelectedTrack));
    if (wantCapture == _captureEnabled && wantHide == _nativeSuppressed) return;
    final previousCapture = _captureEnabled, previousHide = _nativeSuppressed;
    final epoch = _epoch;
    _captureEnabled = wantCapture;
    _nativeSuppressed = wantHide;
    unawaited(
      _command(
        () => _session.setLearningCapture(
          enabled: wantCapture,
          hideNative: wantHide,
        ),
      ).then((ok) {
        if (!ok &&
            _current(epoch) &&
            _captureEnabled == wantCapture &&
            _nativeSuppressed == wantHide) {
          _captureEnabled = previousCapture;
          _nativeSuppressed = previousHide;
        }
      }),
    );
  }

  void _enforceLoopAndAutoPause(PlaybackSnapshot play) {
    final loop = _loopingCue;
    if (loop != null) {
      final threshold = loop.end - const Duration(milliseconds: 60);
      if ((play.position - _subtitleOffset) >= threshold) {
        final now = DateTime.now();
        if (_lastLoopSeekAt == null ||
            now.difference(_lastLoopSeekAt!) >
                const Duration(milliseconds: 250)) {
          _lastLoopSeekAt = now;
          unawaited(_command(() => _session.seek(_seekTarget(loop.start))));
        }
      }
      return;
    }

    if (!_autoPause) return;
    final idx = activeBilingualCueIndex(_cues, play.position - _subtitleOffset);
    final cue = idx >= 0 ? _cues[idx] : null;
    if (cue != null) {
      _lastPlayingCueId = cue.id;
      if (_autoPausedCueId != null && _autoPausedCueId != cue.id) {
        _autoPausedCueId = null;
      }
      final threshold = cue.end - const Duration(milliseconds: 80);
      if ((play.position - _subtitleOffset) >= threshold &&
          _autoPausedCueId != cue.id) {
        _autoPausedCueId = cue.id;
        unawaited(_command(_session.pause));
      }
    } else if (_lastPlayingCueId != null &&
        _autoPausedCueId != _lastPlayingCueId) {
      // Playhead stepped right past the end of the previous cue between ticks.
      final prev = _cues.where((c) => c.id == _lastPlayingCueId).firstOrNull;
      if (prev != null &&
          (play.position - _subtitleOffset) >= prev.end &&
          (play.position - _subtitleOffset) - prev.end <
              const Duration(milliseconds: 500)) {
        _autoPausedCueId = prev.id;
        unawaited(_command(_session.pause));
      }
    }
  }

  /// The notebook owns the playback pause while it is visible. Pointer exit
  /// and learning automation must not resume or seek the hidden video.
  Future<void> openNotebook() async {
    if (_disposed || _notebookOpen || _notebookClosing) return;
    final phase = _lastPlay?.phase;
    if (phase != PlaybackPhase.playing &&
        phase != PlaybackPhase.paused &&
        phase != PlaybackPhase.buffering) {
      return;
    }
    final epoch = _epoch;
    _notebookOpen = true;
    _pausedByNotebook = phase == PlaybackPhase.playing;
    if (phase == PlaybackPhase.paused) _pendingPause = null;
    _pausedByHover = _pausedByLookup = _pausedByWordFocus = false;
    _peeking = false;
    _notify();
    if (phase != PlaybackPhase.paused) {
      final ok = await _pause();
      if (!ok && _current(epoch)) {
        _notebookOpen = _pausedByNotebook = false;
        _message('暂时无法暂停播放，请重试。');
      }
    }
    if (_current(epoch)) await loadVocab();
  }

  Future<void> closeNotebook({bool resume = true, VocabEntry? clip}) async {
    if (_disposed || !_notebookOpen || _notebookClosing) return;
    final epoch = _epoch;
    if (clip != null && clip.itemId != _lastPlay?.target.itemId) {
      // Page owns route replacement; never open a second session here.
      _message('片段属于其他影片，请切换播放目标。');
      return;
    }
    _notebookClosing = true;
    try {
      final pending = _pendingPause;
      if (pending != null && !await pending) return;
      if (!_current(epoch) || !_notebookOpen) return;
      final shouldResume = resume && (_pausedByNotebook || clip != null);
      _notebookOpen = _pausedByNotebook = false;
      if (clip != null) {
        _loopingCue = null;
        _clearPendingCue();
        _singleRepeatEnabled = false;
        _autoPausedCueId = _lastPlayingCueId = null;
        closeLookup(resumeIfPausedByLookup: false, exitWordFocusToo: true);
        final ok = await _command(() => _session.seek(clip.timestamp));
        if (!ok) {
          if (_current(epoch)) _message('无法跳转到片段，请重试。');
          return;
        }
      }
      if (_current(epoch) && shouldResume) {
        final ok = await _command(_session.resume);
        if (!ok && _current(epoch)) _message('无法恢复播放，请重试。');
      }
    } finally {
      if (_current(epoch)) {
        _notebookClosing = false;
        _notify();
      }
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

  void setEnabled(bool value) => _setEnabled(value);

  void _setEnabled(bool value, {bool autoEntering = false}) {
    if (_disposed || _enabled == value) return;
    _enabled = value;
    if (!_enabled) {
      ++_epoch;
      _afterEntryHint = null;
      _awaitingPairText = null;
      _finishVoice(cancel: true, notify: false);
      _pendingPause = null;
      _clearPendingCue();
      _activeCueIndex = activeBilingualCueIndex(
        _cues,
        (_lastPlay?.position ?? Duration.zero) - _subtitleOffset,
      );
      _notebookOpen = _notebookClosing = false;
      _pausedByNotebook = false;
      _liveTranslations.clear();
      _translatingKeys.clear();
      _loopingCue = null;
      _singleRepeatEnabled = false;
      _pendingWordSaves.clear();
      _peeking = false;
      _wordFocusActive = false;
      _focusedWordIndex = 0;
      _lastPlayingCueId = null;
      _lastLoopSeekAt = null;
      _pausedByHover = false;
      _pausedByLookup = false;
      _pausedByWordFocus = false;
      _autoPausedCueId = null;
      _autoTranslateTimer?.cancel();
      _autoTranslateTimer = null;
      closeLookup(resumeIfPausedByLookup: false);
    } else {
      _autoTranslateAuthFailed = false;
      _tryAutoPairBilingualTrack(_lastPlay, autoEntering: autoEntering);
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
    _message(_enabled ? '已开启学习模式' : '已退出学习模式');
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
    final key = _shortcutLabels[ShortcutAction.learningPeek];
    final peekHint = key == null ? '' : '（按 $key 偷看中文）';
    final blindHint = key == null ? '' : '（按 $key 偷看）';
    _message(switch (next) {
      LearningMaskMode.bilingual => '双语字幕',
      LearningMaskMode.foreignOnly => '仅显示外语$peekHint',
      LearningMaskMode.blind => '盲听模式$blindHint',
    });
  }

  /// Begin peek: enter foreign-only mode first, otherwise reveal temporarily.
  void beginPeek() {
    if (!_enabled || _maskMode == LearningMaskMode.bilingual) {
      if (!hasCues && _lastPlay?.selectedSubtitleId == null) {
        _message('当前没有可用字幕，无法切换仅外语');
        return;
      }
      setMaskMode(LearningMaskMode.foreignOnly);
      setEnabled(true);
      final key = _shortcutLabels[ShortcutAction.learningPeek];
      final hint = key == null ? '' : '（按住 $key 偷看中文）';
      _message('仅显示外语$hint');
    } else {
      setPeeking(true);
    }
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
    _message(_autoPause ? '已开启句末自动暂停' : '已关闭句末自动暂停');
    _notify();
  }

  void toggleHoverPause() {
    _hoverPause = !_hoverPause;
    if (!_hoverPause) _pausedByHover = false;
    _notify();
  }

  int _loopRevision = 0;
  void toggleLoopCue(BilingualCue cue) {
    if (_disposed) return;
    final revision = ++_loopRevision;
    final epoch = _epoch;
    final previous = _loopingCue;
    if (_loopingCue?.id == cue.id) {
      _loopingCue = null;
      _singleRepeatEnabled = false;
      _message('已关闭单句复读');
      _notify();
      return;
    }
    _loopingCue = cue;
    _autoPausedCueId = null;
    final pos = (_lastPlay?.position ?? Duration.zero) - _subtitleOffset;
    if (pos < cue.start || pos >= cue.end) {
      unawaited(
        _command(() => _session.seek(_seekTarget(cue.start))).then((ok) {
          if (!ok && _current(epoch) && revision == _loopRevision) {
            _loopingCue = previous;
            _notify();
          }
        }),
      );
    }
    _message('单句复读中');
    _notify();
  }

  void setSingleRepeat(bool enabled) {
    if (_disposed) return;
    _singleRepeatEnabled = enabled;
    if (enabled) {
      final cue = _loopingCue == null ? (activeCue ?? _nearestCue()) : null;
      if (cue != null) {
        toggleLoopCue(cue);
      } else {
        _message('单句复读中');
      }
    } else {
      ++_loopRevision;
      _loopingCue = null;
      _message('已关闭单句复读');
    }
  }

  void toggleSingleRepeat() =>
      setSingleRepeat(!(_singleRepeatEnabled || _loopingCue != null));

  Future<void> jumpToCueById(String id) async {
    final cue = _cues.where((c) => c.id == id).firstOrNull;
    if (cue != null) await jumpToCue(cue);
  }

  void toggleLoopCurrent() {
    final cue = _loopingCue ?? activeCue ?? _nearestCue();
    if (cue == null) {
      _message('当前没有可复读的字幕句');
      return;
    }
    toggleLoopCue(cue);
  }

  BilingualCue? _nearestCue() {
    final pos = (_lastPlay?.position ?? Duration.zero) - _subtitleOffset;
    final idx = nearestBilingualCueIndex(_cues, pos);
    return idx >= 0 && idx < _cues.length ? _cues[idx] : null;
  }

  Future<void> jumpPreviousCue() async {
    if (_cues.isEmpty) {
      _message('当前没有可跳转的文本字幕');
      return;
    }
    final pos = (_lastPlay?.position ?? Duration.zero) - _subtitleOffset;
    final pendingIndex = _pendingCueIndex;
    final activeIdx = pendingIndex ?? activeBilingualCueIndex(_cues, pos);
    final nearestIdx = activeIdx >= 0
        ? activeIdx
        : nearestBilingualCueIndex(_cues, pos);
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
    } else if (pendingIndex == null &&
        pos - _cues[activeIdx].start > const Duration(milliseconds: 1200)) {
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
    final time = _cueTime(_cues[targetIdx].start);
    final pending = _jumpToCueIndex(targetIdx);
    final label = isBoundary
        ? '已经是第一句'
        : replaying
        ? '重播本句'
        : '上一句';
    _message('$label · $time');
    await pending;
  }

  Future<void> jumpNextCue() async {
    if (_cues.isEmpty) {
      _message('当前没有可跳转的文本字幕');
      return;
    }
    final pos = (_lastPlay?.position ?? Duration.zero) - _subtitleOffset;
    final curIdx = _pendingCueIndex ?? nearestBilingualCueIndex(_cues, pos);
    if (curIdx >= _cues.length - 1) {
      _message('已经是最后一句');
      return;
    }
    final targetIdx = curIdx + 1;
    final time = _cueTime(_cues[targetIdx].start);
    final pending = _jumpToCueIndex(targetIdx);
    _message('下一句 · $time');
    await pending;
  }

  Future<void> jumpToCue(BilingualCue cue) => _jumpToCue(cue, label: '跳转台词');

  Future<void> _jumpToCue(BilingualCue cue, {required String label}) async {
    final idx = _cues.indexWhere((c) => c.id == cue.id);
    final pending = idx >= 0
        ? _jumpToCueIndex(idx)
        : _command(() => _session.seek(_seekTarget(cue.start)));
    _message('$label · ${_cueTime(cue.start)}');
    await pending;
  }

  Future<void> _jumpToCueIndex(int index) async {
    if (_disposed) return;
    final epoch = _epoch, revision = ++_loopRevision;
    final previousLoop = _loopingCue;
    final cue = _cues[index];
    _pendingCueId = cue.id;
    _pendingCueSetAt = DateTime.now();
    _activeCueIndex = index;
    if (_wordFocusActive) _focusedWordIndex = 0;
    if (_loopingCue != null || _singleRepeatEnabled) {
      _loopingCue = cue;
    }
    _autoPausedCueId = null;
    _lastPlayingCueId = cue.id;
    _peeking = false;
    _notify();
    final ok = await _command(() => _session.seek(_seekTarget(cue.start)));
    if (!ok && _current(epoch) && revision == _loopRevision) {
      _loopingCue = previousLoop;
      _clearPendingCue();
      _activeCueIndex = activeBilingualCueIndex(
        _cues,
        _session.snapshot.position - _subtitleOffset,
      );
      _notify();
    }
  }

  void setSubtitleHovered(bool hovered) {
    if (!_enabled || !_hoverPause || _screenLocked || _notebookOpen) return;
    final playing = _lastPlay?.phase == PlaybackPhase.playing;
    if (hovered) {
      if (playing &&
          !_pausedByHover &&
          !_pausedByLookup &&
          !_pausedByWordFocus) {
        _pausedByHover = true;
        final epoch = _epoch, revision = _pauseRevision + 1;
        unawaited(
          _pause().then((ok) {
            if (!ok && epoch == _epoch && revision == _pauseRevision) {
              _pausedByHover = false;
            }
          }),
        );
      }
    } else {
      // A lookup started during a hover pause takes that pause over (see
      // _pauseForLookup), so any hover pause left here is safe to undo even
      // while a lookup card stays open.
      if (_pausedByHover && !_wordFocusActive) {
        _pausedByHover = false;
        unawaited(_resume());
      }
    }
  }

  /// Lookups pause playback (except in Lock mode). A pause the hover caused
  /// becomes the lookup's pause, so leaving the subtitle no longer resumes.
  void _pauseForLookup() {
    if (!_pauseOnLookup ||
        _notebookOpen ||
        _pausedByLookup ||
        _pausedByWordFocus) {
      return;
    }
    if (_pausedByHover) {
      _pausedByHover = false;
      _pausedByLookup = true;
    } else if (!_screenLocked && _lastPlay?.phase == PlaybackPhase.playing) {
      _pausedByLookup = true;
      final epoch = _epoch, revision = _pauseRevision + 1;
      unawaited(
        _pause().then((ok) {
          if (!ok && epoch == _epoch && revision == _pauseRevision) {
            _pausedByLookup = false;
          }
        }),
      );
    }
  }

  // --- Sofa / Gamepad word-by-word selection ---

  List<LearningToken> _activeWordTokens() {
    final cue = displayCue;
    if (cue == null) return const [];
    return [
      for (final t in tokenizeLearningText(cue.foreignText))
        if (t.isWord) t,
    ];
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
      _message('当前句没有可选单词');
      return;
    }
    if (!_screenLocked &&
        !_notebookOpen &&
        !_pausedByLookup &&
        !_pausedByHover &&
        _lastPlay?.phase == PlaybackPhase.playing) {
      _pausedByWordFocus = true;
      final epoch = _epoch, revision = _pauseRevision + 1;
      unawaited(
        _pause().then((ok) {
          if (!ok && epoch == _epoch && revision == _pauseRevision) {
            _pausedByWordFocus = false;
          }
        }),
      );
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
        unawaited(
          lookupWordInCue(token.lookupWord ?? token.text, cue, stepping: true),
        );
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
    if (hasLookupOpen && _pausedByWordFocus) {
      _pausedByWordFocus = false;
      _pausedByLookup = true;
    }
    if (!_notebookOpen &&
        resumeIfPaused &&
        _pausedByWordFocus &&
        !hasLookupOpen) {
      _pausedByWordFocus = false;
      unawaited(_resume());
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
    if (_disposed || trimmed.isEmpty) return;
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
    ++_sentenceSeq;
    _sentenceLoading = false;
    _sentenceResult = null;
    _sentenceError = null;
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
      if (!_lookupCurrent(seq)) return;
      if (local != null) {
        _lookupLoading = false;
        _wordResult = local;
        if (autoAiSupplement) {
          _aiSupplementLoading = true;
          _notify();
          unawaited(
            _loadAiSupplement(
              seq,
              trimmed,
              selectedCue,
              local,
              stepping: stepping,
            ),
          );
        } else {
          _notify();
        }
        if (autoSaveWordEnabled) {
          await _autoSaveWordIfNeeded(trimmed, selectedCue, local);
        }
        return;
      }

      if (!autoAiSupplement) {
        _lookupLoading = false;
        _lookupError = '本地词典未收录，可点「AI 讲解」查看语境释义';
        _notify();
        return;
      }

      final result = await service.lookupWord(
        trimmed,
        sentence: cue.foreignText,
        translation: selectedCue.translation,
        language: foreignLanguageHint,
        mediaTitle: _currentMediaTitle(),
      );
      if (!_lookupCurrent(seq)) return;
      _lookupLoading = false;
      _wordResult = result;
      _notify();
      if (autoSaveWordEnabled) {
        await _autoSaveWordIfNeeded(trimmed, selectedCue, result);
      }
    } catch (err) {
      if (!_lookupCurrent(seq)) return;
      _lookupLoading = false;
      _lookupError = err is EmbyViewFailure ? err.reason : '查词失败，请重试。';
      _notify();
    }
  }

  Future<void> _loadAiSupplement(
    int seq,
    String word,
    BilingualCue cue,
    WordLookupResult? local, {
    required bool stepping,
  }) async {
    final service = _learning;
    final itemId = _lastPlay?.target.itemId;
    final epoch = _epoch;
    if (service == null) return;
    if (stepping) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!_lookupCurrent(seq)) return;
    }
    try {
      final ai = await service.lookupWord(
        word,
        sentence: cue.foreignText,
        translation: cue.translation,
        language: foreignLanguageHint,
        mediaTitle: _currentMediaTitle(),
      );
      if (!_current(epoch)) return;
      if (seq == _lookupSeq) {
        _aiSupplement = ai;
        _aiSupplementLoading = false;
        _lookupError = null;
        _notify();
      }
      // The card may have moved on; a saved word still gets the explanation.
      final saved = itemId == null
          ? null
          : (local != null ? service.findWord(local.lemma, itemId: itemId) : null) ??
                service.findWord(word, itemId: itemId);
      if (saved != null && !saved.hasAiDetails) {
        await service.updateVocab(saved.id, (e) => e.withLookup(ai));
      }
    } catch (err) {
      if (!_lookupCurrent(seq)) return;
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
      return 'AI 未配置，语境讲解不可用（${learningAiSettingsPathLabel()}）';
    }
    return err is EmbyViewFailure ? 'AI 补充失败：${err.reason}' : 'AI 补充失败，可稍后重新点词';
  }

  /// Entry for the open lookup, including an AI supplement that is ready.
  VocabEntry _entryFor(
    String word,
    BilingualCue cue,
    WordLookupResult? res,
    PlaybackSnapshot play,
  ) {
    final now = DateTime.now().toUtc();
    final ai = identical(res, _wordResult) ? _aiSupplement : null;
    final targetWord = res?.lemma.isNotEmpty == true
        ? res!.lemma
        : (ai?.lemma.isNotEmpty == true ? ai!.lemma : word);
    var entry = VocabEntry(
      id: '${play.target.itemId}_${normalizeLearningWord(targetWord)}_${now.microsecondsSinceEpoch}',
      kind: VocabKind.word,
      word: targetWord,
      meaning: '',
      sentenceForeign: cue.foreignText,
      sentenceTranslation: nativeSubtitleTranslation(cue.foreignText, cue.translation),
      itemId: play.target.itemId,
      itemTitle: _currentMediaTitle(),
      seasonNumber: play.item?.seasonNumber,
      episodeNumber: play.target.episodeNumber ?? play.item?.episodeNumber,
      timestamp: cue.start,
      createdAt: now,
      updatedAt: now,
    );
    if (res != null) entry = entry.withLookup(res);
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
    if (_disposed || service == null || play == null) return;
    final epoch = _epoch;
    final entry = _entryFor(word, cue, res, play);
    final key = (entry.itemId, entry.normalizedWord);
    if (!_pendingWordSaves.add(key)) return;
    var released = false;
    _notify();
    try {
      await service.load();
      if (!_current(epoch)) return;
      if (service.containsWord(entry.word, itemId: play.target.itemId) ||
          service.containsWord(word, itemId: play.target.itemId)) {
        return;
      }
      final saved = await _saveWithClip(entry, cue, epoch);
      if (!_current(epoch)) return;
      _pendingWordSaves.remove(key);
      released = true;
      _notify();
      // An AI supplement that arrived while saving goes into the new entry.
      final ai = identical(res, _wordResult) ? _aiSupplement : null;
      if (ai != null && !saved.hasAiDetails) {
        await service.updateVocab(saved.id, (e) => e.withLookup(ai));
      }
      _notify();
    } catch (error) {
      // Keep the successful word lookup visible; the user can save it again.
      if (_current(epoch)) _showVocabWriteFailure(error);
    } finally {
      if (!released && _current(epoch)) {
        _pendingWordSaves.remove(key);
        _notify();
      }
    }
  }

  /// Removes a notebook entry (移出生词本, 本片生词 list).
  Future<void> removeVocabEntry(VocabEntry entry) => _removeSaved(entry);

  Future<void> _removeSaved(VocabEntry entry) async {
    if (_disposed) return;
    final service = _learning;
    if (service == null) return;
    try {
      await service.removeVocab(entry.id);
      if (!_disposed) {
        _message('已从生词本移除「${entry.word}」');
      }
      _notify();
    } catch (error) {
      _showVocabWriteFailure(error);
    }
  }

  Future<void> analyzeCueSentence(BilingualCue cue) async {
    if (_disposed) return;
    _pauseForLookup();
    final sameCue = _selectedCue?.id == cue.id;
    if (!sameCue) {
      ++_lookupSeq;
      _selectedWord = null;
      _wordResult = _aiSupplement = null;
      _lookupLoading = _aiSupplementLoading = false;
      _lookupError = _aiSupplementNote = null;
    }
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
      if (_disposed ||
          seq != _sentenceSeq ||
          _lastPlay?.generation != _session.snapshot.generation) {
        return;
      }
      _sentenceLoading = false;
      _sentenceResult = result;
      _notify();
    } catch (err) {
      if (_disposed ||
          seq != _sentenceSeq ||
          _lastPlay?.generation != _session.snapshot.generation) {
        return;
      }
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
    if (!_notebookOpen &&
        resumeIfPausedByLookup &&
        (_pausedByLookup ||
            _pausedByHover ||
            (exitWordFocusToo && _pausedByWordFocus)) &&
        !_wordFocusActive) {
      _pausedByLookup = false;
      _pausedByHover = false;
      _pausedByWordFocus = false;
      unawaited(_resume());
    }
    _notify();
  }

  /// Toggles the open word: saves it, or removes it if already saved.
  final _pendingWordSaves = <(String, String)>{};
  bool get _savingWord {
    final word = _selectedWord;
    if (word == null) return false;
    final lemma = _wordResult?.lemma;
    final key = (
      _lastPlay?.target.itemId ?? '',
      normalizeLearningWord(lemma?.isNotEmpty == true ? lemma! : word),
    );
    return _pendingWordSaves.contains(key);
  }

  Future<void> saveCurrentWord() async {
    if (_disposed || _savingWord) return;
    final service = _learning;
    final cue = _selectedCue;
    final word = _selectedWord;
    final play = _lastPlay;
    if (service == null || cue == null || word == null || play == null) return;

    final epoch = _epoch;
    final entry = _entryFor(word, cue, _wordResult, play);
    final key = (entry.itemId, entry.normalizedWord);
    if (!_pendingWordSaves.add(key)) return;
    var released = false;
    _notify();
    try {
      await service.load();
      if (!_current(epoch)) return;
      final matches = <VocabEntry>[];
      final byLemma = service.findWord(entry.word, itemId: play.target.itemId);
      if (byLemma != null) matches.add(byLemma);
      final bySurface = service.findWord(word, itemId: play.target.itemId);
      if (bySurface != null && !matches.any((e) => e.id == bySurface.id)) {
        matches.add(bySurface);
      }
      if (matches.isNotEmpty) {
        for (final existing in matches) {
          await service.removeVocab(existing.id);
        }
        if (_current(epoch)) _message('已从生词本移除「$word」');
      } else {
        await _saveWithClip(entry, cue, epoch);
        if (_current(epoch)) {
          _pendingWordSaves.remove(key);
          released = true;
          _message('已加入生词本「${entry.word}」');
        }
      }
      _notify();
    } catch (error) {
      if (_current(epoch)) _showVocabWriteFailure(error);
    } finally {
      if (!released && _current(epoch)) {
        _pendingWordSaves.remove(key);
        _notify();
      }
    }
  }

  Future<void> saveCueAsQuote(BilingualCue cue) async {
    final service = _learning;
    final play = _lastPlay;
    if (_disposed || service == null || play == null) return;
    final epoch = _epoch;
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
      sentenceTranslation: nativeSubtitleTranslation(cue.foreignText, cue.translation),
      itemId: play.target.itemId,
      itemTitle: _currentMediaTitle(),
      seasonNumber: play.item?.seasonNumber,
      episodeNumber: play.target.episodeNumber ?? play.item?.episodeNumber,
      timestamp: cue.start,
      createdAt: now,
      updatedAt: now,
    );
    try {
      await _saveWithClip(entry, cue, epoch);
      if (_current(epoch)) _message('已收藏金句到生词本');
      _notify();
    } catch (error) {
      _showVocabWriteFailure(error);
    }
  }

  void _showVocabWriteFailure(Object error) {
    if (_disposed) return;
    _message(error is EmbyViewFailure ? error.reason : '生词本保存失败，请重试。');
  }

  Future<void> speak(String text) async {
    final service = _learning;
    if (service == null) return;
    await _command(() => service.speak(text, language: foreignLanguageHint));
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

  /// The caller may run the follow-up if this notice expires uninterrupted.
  VoidCallback? clearNotice() {
    if (_disposed || _notice == null) return null;
    final followUp = _afterEntryHint;
    _afterEntryHint = null;
    _notice = null;
    _state = _state.copyWith(notice: null);
    notifyListeners();
    return followUp;
  }

  void _notify() {
    if (_disposed) return;
    _state = _snapshot();
    notifyListeners();
  }

  LearningState _snapshot() => LearningState(
    enabled: enabled,
    screenLocked: screenLocked,
    maskMode: maskMode,
    peeking: peeking,
    autoPause: autoPause,
    hoverPause: hoverPause,
    loopingCue: loopingCue,
    singleRepeatEnabled: _singleRepeatEnabled || _loopingCue != null,
    cues: List.unmodifiable(cues),
    hasCues: hasCues,
    activeCueIndex: activeCueIndex,
    activeCue: activeCue,
    displayCue: displayCue,
    translatingCurrentCue: translatingCurrentCue,
    wordFocusActive: wordFocusActive,
    focusedWordIndex: focusedWordIndex,
    selectedWord: selectedWord,
    selectedCue: selectedCue,
    showingSentenceAnalysis: showingSentenceAnalysis,
    lookupLoading: lookupLoading,
    wordResult: wordResult,
    lookupError: lookupError,
    aiSupplement: aiSupplement,
    aiSupplementLoading: aiSupplementLoading,
    aiSupplementNote: aiSupplementNote,
    sentenceLoading: sentenceLoading,
    sentenceResult: sentenceResult,
    sentenceError: sentenceError,
    hasLookupOpen: hasLookupOpen,
    vocab: List.unmodifiable(vocab),
    loopRange: loopRange,
    foreignLanguageHint: foreignLanguageHint,
    focusTags: Set.unmodifiable(focusTags),
    autoSaveWordEnabled: autoSaveWordEnabled,
    notebookOpen: _notebookOpen,
    pauseOnLookup: _pauseOnLookup,
    voiceLookupOpen: _voiceLookupOpen,
    voiceSnapshot: _voiceSnapshot,
    voiceAvailable: _voice != null,
    enrichingIds: Set.unmodifiable(_enrichingIds),
    subtitleOffset: _subtitleOffset,
    savingWord: _savingWord,
    syncStatus: _syncStatus,
    notice: _notice,
    noticeRevision: _noticeRevision,
    generation: _lastPlay?.generation,
    itemId: _lastPlay?.target.itemId,
    wordTokens: List.unmodifiable(_activeWordTokens()),
  );

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_epoch;
    _afterEntryHint = null;
    _autoTranslateTimer?.cancel();
    _finishVoice(cancel: true);
    unawaited(_playSub.cancel());
    unawaited(_panelSub?.cancel());
    unawaited(_vocabSub?.cancel());
    unawaited(_syncSub?.cancel());
    if (manageNativeCapture && (_captureEnabled || _nativeSuppressed)) {
      unawaited(
        Future<void>.sync(
          () => _session.setLearningCapture(enabled: false, hideNative: false),
        ).catchError((_) {}),
      );
    }
    unawaited(
      Future<void>.sync(() async {
        await _learning?.stopSpeaking();
      }).catchError((_) {}),
    );
    _enabled = false;
    _resetForGeneration();
    _state = _snapshot();
    super.dispose();
  }
}
