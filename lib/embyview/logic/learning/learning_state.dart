import '../../embyview.dart';

/// Immutable projection of learning controls; each notification replaces it.
final class LearningState {
  const LearningState({
    required this.enabled,
    required this.screenLocked,
    required this.maskMode,
    required this.peeking,
    required this.autoPause,
    required this.hoverPause,
    required this.loopingCue,
    required this.singleRepeatEnabled,
    required this.cues,
    required this.hasCues,
    required this.activeCueIndex,
    required this.activeCue,
    required this.displayCue,
    required this.translatingCurrentCue,
    required this.wordFocusActive,
    required this.focusedWordIndex,
    required this.selectedWord,
    required this.selectedCue,
    required this.showingSentenceAnalysis,
    required this.lookupLoading,
    required this.wordResult,
    required this.lookupError,
    required this.aiSupplement,
    required this.aiSupplementLoading,
    required this.aiSupplementNote,
    required this.sentenceLoading,
    required this.sentenceResult,
    required this.sentenceError,
    required this.hasLookupOpen,
    required this.vocab,
    required this.loopRange,
    required this.foreignLanguageHint,
    required this.focusTags,
    required this.autoSaveWordEnabled,
    required this.notebookOpen,
    required this.pauseOnLookup,
    required this.voiceLookupOpen,
    required this.voiceSnapshot,
    required this.voiceAvailable,
    required this.enrichingIds,
    required this.subtitleOffset,
    required this.noticeRevision,
    required this.savingWord,
    required this.syncStatus,
    required this.notice,
    required this.generation,
    required this.itemId,
    required this.wordTokens,
  });
  final bool enabled;
  final bool screenLocked;
  final LearningMaskMode maskMode;
  final bool peeking;
  final bool autoPause;
  final bool hoverPause;
  final BilingualCue? loopingCue;
  final bool singleRepeatEnabled;
  final List<BilingualCue> cues;
  final bool hasCues;
  final int activeCueIndex;
  final BilingualCue? activeCue;
  final BilingualCue? displayCue;
  final bool translatingCurrentCue;
  final bool wordFocusActive;
  final int focusedWordIndex;
  final String? selectedWord;
  final BilingualCue? selectedCue;
  final bool showingSentenceAnalysis;
  final bool lookupLoading;
  final WordLookupResult? wordResult;
  final String? lookupError;
  final WordLookupResult? aiSupplement;
  final bool aiSupplementLoading;
  final String? aiSupplementNote;
  final bool sentenceLoading;
  final SentenceAnalysisResult? sentenceResult;
  final String? sentenceError;
  final bool hasLookupOpen;
  final List<VocabEntry> vocab;
  final TimeRange? loopRange;
  final String? foreignLanguageHint;
  final Set<ExamTag> focusTags;
  final bool autoSaveWordEnabled;
  final bool notebookOpen;
  final bool pauseOnLookup;
  final bool voiceLookupOpen;
  final VoiceSnapshot? voiceSnapshot;
  final bool voiceAvailable;
  final Set<String> enrichingIds;
  final Duration subtitleOffset;
  final int noticeRevision;
  final bool savingWord;
  final VocabSyncStatus? syncStatus;
  final String? notice;
  final int? generation;
  final String? itemId;
  final List<LearningToken> wordTokens;

  /// Clear or replace the one-shot notice without rebuilding derived cue state.
  LearningState copyWith({required String? notice}) => LearningState(
    enabled: enabled,
    screenLocked: screenLocked,
    maskMode: maskMode,
    peeking: peeking,
    autoPause: autoPause,
    hoverPause: hoverPause,
    loopingCue: loopingCue,
    singleRepeatEnabled: singleRepeatEnabled,
    cues: cues,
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
    vocab: vocab,
    loopRange: loopRange,
    foreignLanguageHint: foreignLanguageHint,
    focusTags: focusTags,
    autoSaveWordEnabled: autoSaveWordEnabled,
    notebookOpen: notebookOpen,
    pauseOnLookup: pauseOnLookup,
    voiceLookupOpen: voiceLookupOpen,
    voiceSnapshot: voiceSnapshot,
    voiceAvailable: voiceAvailable,
    enrichingIds: enrichingIds,
    subtitleOffset: subtitleOffset,
    noticeRevision: noticeRevision,
    savingWord: savingWord,
    syncStatus: syncStatus,
    notice: notice,
    generation: generation,
    itemId: itemId,
    wordTokens: wordTokens,
  );
}
