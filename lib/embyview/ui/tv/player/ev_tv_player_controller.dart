import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/open/ev_player_opening.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

enum EvTvPlayerMenuKind { none, subtitles, audio, speed, learning }
enum EvTvPlayerDrawerKind { none, episodes, chapters, cast }
enum EvTvPlayerButtonId {
  prevEpisode, back10, playPause, fwd10, nextEpisode,
  subtitles, audio, speed, episodes, chapters, cast, audioOutput, learning,
}

@immutable
class EvTvPlayerToastData {
  const EvTvPlayerToastData({required this.message, this.subtitle, this.icon, this.bottomDu, this.nonce = 0});
  final String message;
  final String? subtitle;
  final EvIconData? icon;
  final double? bottomDu;
  final int nonce;
}

typedef EvTvPlayerKeyHook = bool Function(EvTvAction action, KeyEvent event);
typedef EvTvPlayerMenuBuilder = Widget? Function(BuildContext context, EvTvPlayerController controller, EvTvPlayerMenuKind menu);
typedef EvTvPlayerDrawerBuilder = Widget? Function(BuildContext context, EvTvPlayerController controller, EvTvPlayerDrawerKind drawer);
typedef EvTvPlayerLearningControlsBuilder = Widget Function(
  BuildContext context, EvTvPlayerController controller, FocusNode playFocusNode, VoidCallback onExitUp, VoidCallback onExitRight,
);
typedef EvTvPlayerLearningSubtitleBuilder = Widget Function(BuildContext context, EvTvPlayerController controller);
typedef EvTvPlayerLearningOverlayBuilder = Widget? Function(BuildContext context, EvTvPlayerController controller);
typedef EvTvPlayerLearningMenuContentBuilder = Widget Function(
  BuildContext context, EvTvPlayerController controller, VoidCallback onDismiss,
);

/// Global slot registry so W3.2 / W3.3 bind default menus, drawers & learning views cleanly.
abstract final class EvTvPlayerRegistry {
  static EvTvPlayerMenuBuilder? menuBuilder;
  static EvTvPlayerDrawerBuilder? drawerBuilder;
  static EvTvPlayerLearningControlsBuilder? learningControlsBuilder;
  static EvTvPlayerLearningSubtitleBuilder? learningSubtitleBuilder;
  static EvTvPlayerLearningOverlayBuilder? learningOverlayBuilder;
  static EvTvPlayerLearningMenuContentBuilder? learningMenuContentBuilder;
}

typedef EvTvCreditsState = ({bool active, String? nextEpisodeId, int generation});
typedef EvTvOpeningState = ({bool visible, PlaybackPhase phase, int generation, String? failureCode, String? failureReason, String? itemId});

/// Granular [ValueNotifier] state & command controller for [EvTvPlayerPage].
class EvTvPlayerController {
  EvTvPlayerController({
    required this.session, this.services,
    this.controlsAutoHideDelay = const Duration(seconds: 5),
    this.pauseCardDelay = const Duration(milliseconds: 1500),
    this.clock = DateTime.now,
    bool initialControlsVisible = true, bool initialLearningMode = false, bool skipOpeningOverlay = false,
  }) : _skipOpeningOverlay = skipOpeningOverlay,
       snapshot = ValueNotifier<PlaybackSnapshot>(session.snapshot),
       metaSnapshot = ValueNotifier<PlaybackSnapshot>(session.snapshot),
       creditsState = ValueNotifier<EvTvCreditsState>(_creditsOf(session.snapshot)),
       controlsVisible = ValueNotifier<bool>(initialControlsVisible),
       learningMode = ValueNotifier<bool>(initialLearningMode) {
    _hasFirstFrame = skipOpeningOverlay || _isReady(session.snapshot);
    openingState = ValueNotifier<EvTvOpeningState>(_openingOf(session.snapshot));
    _lastAudioOutputId = session.snapshot.audioOutput.current?.id;
    _lastAudioFailureReason = session.snapshot.audioOutput.failure?.reason;
    learningMode.addListener(_syncSubtitleCapture);
    learningModalActive.addListener(_onLearningModalChanged);
    _sessionSub = session.changes.listen(_onSnapshot);
    final subs = services?.subtitles;
    if (subs != null) {
      try {
        final panel = _subtitlePanel = subs.bind(session);
        subtitleSnapshot.value = panel.snapshot;
        _subSub = panel.changes.listen((n) {
          if (!_disposed) {
            _syncSubtitleCapture(null, n);
            subtitleSnapshot.value = n;
          }
        });
      } catch (_) {}
    }
    _syncSubtitleCapture();
    _syncTimers(session.snapshot);
  }

  final PlaybackSession session;
  final EmbyViewServices? services;
  final Duration controlsAutoHideDelay, pauseCardDelay;
  final DateTime Function() clock;

  final ValueNotifier<PlaybackSnapshot> snapshot, metaSnapshot;
  final ValueNotifier<EvTvCreditsState> creditsState;
  late final ValueNotifier<EvTvOpeningState> openingState;
  final ValueNotifier<SubtitleSnapshot?> subtitleSnapshot = ValueNotifier(null);
  final ValueNotifier<bool> controlsVisible, learningMode;
  final ValueNotifier<bool> learningModalActive = ValueNotifier(false);
  final ValueNotifier<bool> scrubFocused = ValueNotifier(false), scrubFast = ValueNotifier(false), pauseCardVisible = ValueNotifier(false);
  final ValueNotifier<Duration?> scrubTarget = ValueNotifier(null), scrubOrigin = ValueNotifier(null);
  final ValueNotifier<EvTvPlayerMenuKind> activeMenu = ValueNotifier(EvTvPlayerMenuKind.none);
  final ValueNotifier<EvTvPlayerDrawerKind> activeDrawer = ValueNotifier(EvTvPlayerDrawerKind.none);
  final ValueNotifier<EvTvPlayerToastData?> toast = ValueNotifier(null);
  final ValueNotifier<int> seekLeftNonce = ValueNotifier(0), seekRightNonce = ValueNotifier(0), retryAttempt = ValueNotifier(1), retryNonce = ValueNotifier(0);
  final ValueNotifier<double> subtitleRightOffsetDu = ValueNotifier(0.0), subtitleFontScale = ValueNotifier(1.0);
  final ValueNotifier<double?> subtitleBottomOverrideDu = ValueNotifier(null);
  final ValueNotifier<Duration> subtitleTimeOffset = ValueNotifier(Duration.zero);

  EvTvPlayerButtonId lastControlButtonId = EvTvPlayerButtonId.playPause;
  EvTvPlayerButtonId? _menuOpener, _drawerOpener;
  void Function(EvTvPlayerButtonId id)? onRequestFocusButton;
  VoidCallback? onRequestFocusScrub, onRequestFocusRoot, onRequestClosePlayer, onRequestFocusLearningTail;
  bool Function(PlayTarget target)? onReplaceTarget;
  EvTvNavController? nav;
  EvTvPlayerKeyHook? learningKeyHook;
  bool Function()? learningBackHook, menuBackHook;

  SubtitlePanel? _subtitlePanel;
  StreamSubscription<PlaybackSnapshot>? _sessionSub;
  StreamSubscription<SubtitleSnapshot>? _subSub;
  Timer? _autoHideTimer, _pauseCardTimer, _toastTimer, _scrubSettleTimer;
  final List<VoidCallback> _disposeHooks = [];
  int _toastNonce = 0, _scrubStepStreak = 0, _lastScrubDir = 0, _lastSubNoticeRev = -1;
  DateTime? _lastScrubStepAt;
  String? _lastAudioOutputId, _lastAudioFailureReason;
  bool _skipOpeningOverlay, _hasFirstFrame = false, _customTextSubtitleActive = false, _captureActive = false, _disposed = false;

  SubtitlePanel? get subtitlePanel => _subtitlePanel;
  bool get isDisposed => _disposed;
  bool get hasFirstFrame => _hasFirstFrame;
  bool get customTextSubtitleActive => _customTextSubtitleActive;
  bool get isOpeningOverlayActive => openingState.value.visible;
  bool get isOpeningPhase => snapshot.value.phase == PlaybackPhase.preparing || snapshot.value.phase == PlaybackPhase.opening;
  bool get isFailedPhase => snapshot.value.phase == PlaybackPhase.failed;
  bool get isCreditsActive => creditsState.value.active;
  Duration get effectiveSubtitlePosition => snapshot.value.position - subtitleTimeOffset.value;
  bool get hasOpenMenu => activeMenu.value != EvTvPlayerMenuKind.none;
  bool get hasOpenDrawer => activeDrawer.value != EvTvPlayerDrawerKind.none;
  bool get hasActiveScrub => scrubTarget.value != null;
  bool get hasChapters => metaSnapshot.value.chapters.isNotEmpty;
  bool get hasEpisodes => (metaSnapshot.value.item?.seriesId ?? metaSnapshot.value.target.seriesId)?.isNotEmpty == true ||
      metaSnapshot.value.item?.kind == MediaKind.episode || metaSnapshot.value.nextEpisode != null || metaSnapshot.value.previousEpisode != null;
  bool get showAudioOutputButton =>
      metaSnapshot.value.audioOutput.switchingSupported || metaSnapshot.value.audioOutput.current != null || metaSnapshot.value.audioOutput.devices.isNotEmpty;
  bool get _timersBlocked => hasOpenMenu || hasOpenDrawer || scrubFocused.value || hasActiveScrub || isCreditsActive || learningModalActive.value;

  static const Set<String> _kTextSubtitleFormats = {
    'srt', 'subrip', 'ass', 'ssa', 'vtt', 'webvtt', 'mov_text', 'tx3g', 'ttml', 'smi', 'sami',
  };

  static bool _isBitmapSubtitleFormat(String? format) {
    final f = format?.trim().toLowerCase() ?? '';
    if (f.isEmpty) return false;
    return f == 'pgs' || f == 'hdmv_pgs' || f == 'hdmv_pgs_subtitle' || f == 'pgssub' ||
        f == 'dvdsub' || f == 'dvd_subtitle' || f == 'vobsub' || f == 'dvbsub' || f == 'dvb_subtitle' ||
        f.contains('pgs') || f.contains('dvdsub') || f.contains('vobsub') || f.contains('dvbsub');
  }

  static bool _isSelectedTextSubtitle(PlaybackSnapshot snap, SubtitleSnapshot? sub) {
    final selId = snap.selectedSubtitleId;
    if (selId == null || selId.isEmpty) return false;
    final tr = snap.subtitleTracks.where((t) => t.id == selId).firstOrNull;
    final fmt = tr?.format?.trim().toLowerCase() ?? '';
    if (_isBitmapSubtitleFormat(fmt)) return false;
    if (sub != null && sub.generation == snap.generation && sub.cues != null &&
        (sub.selectedTrackId == null || sub.selectedTrackId == selId)) {
      return true;
    }
    return _kTextSubtitleFormats.contains(fmt);
  }

  void _syncSubtitleCapture([PlaybackSnapshot? snap, SubtitleSnapshot? sub]) {
    if (_disposed) return;
    _customTextSubtitleActive = _isSelectedTextSubtitle(snap ?? snapshot.value, sub ?? subtitleSnapshot.value);
    final wantCapture = learningMode.value || _customTextSubtitleActive;
    if (wantCapture == _captureActive) return;
    _captureActive = wantCapture;
    unawaited(session.setLearningCapture(enabled: wantCapture, hideNative: wantCapture).catchError((_) {}));
  }

  void _onLearningModalChanged() {
    if (_disposed) return;
    if (learningModalActive.value) {
      _cancelTimers();
      _clearScrubState();
      if (hasOpenMenu) _setMenu(EvTvPlayerMenuKind.none);
      if (hasOpenDrawer) activeDrawer.value = EvTvPlayerDrawerKind.none;
      if (pauseCardVisible.value) pauseCardVisible.value = false;
      if (controlsVisible.value) controlsVisible.value = false;
    }
  }

  void addDisposeHook(VoidCallback hook) { if (!_disposed && !_disposeHooks.contains(hook)) _disposeHooks.add(hook); }
  void removeDisposeHook(VoidCallback hook) => _disposeHooks.remove(hook);

  void setSkipOpeningOverlay(bool skip) {
    if (_disposed || _skipOpeningOverlay == skip) return;
    _skipOpeningOverlay = skip;
    if (skip) _hasFirstFrame = true;
    openingState.value = _openingOf(snapshot.value);
  }

  static bool _isReady(PlaybackSnapshot s) =>
      EvFirstFrameTracker.isVideoReady(s) || s.phase == PlaybackPhase.paused || s.phase == PlaybackPhase.ended;

  static EvTvCreditsState _creditsOf(PlaybackSnapshot s) => (
    active: s.creditsPrompt == CreditsPromptState.countingDown && s.nextEpisode != null,
    nextEpisodeId: s.nextEpisode?.id, generation: s.generation,
  );

  EvTvOpeningState _openingOf(PlaybackSnapshot s) => (
    visible: s.phase == PlaybackPhase.failed ||
        (!_skipOpeningOverlay && !_hasFirstFrame &&
            (s.phase == PlaybackPhase.preparing || s.phase == PlaybackPhase.opening || s.phase == PlaybackPhase.buffering)),
    phase: s.phase, generation: s.generation,
    failureCode: s.failure?.code, failureReason: s.failure?.reason, itemId: s.item?.id ?? s.target.itemId,
  );

  static Object _metaKey(PlaybackSnapshot s) => (
    s.generation, s.phase, s.duration, s.playbackSpeed, s.selectedAudioId, s.selectedSubtitleId,
    s.secondarySubtitleId, s.subtitleOverlayId, s.canSkipIntro, s.previousEpisode?.id, s.nextEpisode?.id,
    s.target.itemId, s.target.seriesId, s.target.seasonId, s.target.episodeNumber,
    s.item?.id, s.item?.title, s.item?.seriesName, s.item?.seasonNumber, s.item?.episodeNumber,
    evActiveChapterInfo(s.chapters, s.position)?.index, s.chapters.length,
    Object.hashAll(s.audioTracks.map((t) => Object.hash(t.id, t.name, t.language))),
    Object.hashAll(s.subtitleTracks.map((t) => Object.hash(t.id, t.name, t.language))),
    s.audioOutput.current?.id, s.audioOutput.delivery, s.audioOutput.pendingDeviceId,
    s.audioOutput.failure?.reason, s.audioOutput.switchingSupported, s.audioOutput.devices.length,
    s.quality?.resolution, s.quality?.videoRange, s.quality?.audioLabel, s.quality?.origin,
    s.stats?.origin, s.stats?.videoWidth, s.stats?.videoHeight, s.stats?.videoRange,
    s.stats?.audioCodec, s.stats?.audioChannelLayout,
  );

  void reportActivity() { if (!_disposed) services?.idle?.activity(); }
  void rememberFocus(EvTvPlayerButtonId id) => lastControlButtonId = id;
  void _cancelTimers() { _autoHideTimer?.cancel(); _autoHideTimer = null; _pauseCardTimer?.cancel(); _pauseCardTimer = null; }

  void _onSnapshot(PlaybackSnapshot next) {
    if (_disposed) return;
    final prev = snapshot.value;
    if (prev.generation != next.generation) {
      _hasFirstFrame = _skipOpeningOverlay || _isReady(next);
      _captureActive = false;
      _clearScrubState(); pauseCardVisible.value = false; activeMenu.value = EvTvPlayerMenuKind.none;
      activeDrawer.value = EvTvPlayerDrawerKind.none; subtitleRightOffsetDu.value = 0.0; retryAttempt.value = 1;
    } else if (!_hasFirstFrame && _isReady(next)) {
      _hasFirstFrame = true;
    }
    _syncSubtitleCapture(next);
    snapshot.value = next;
    creditsState.value = _creditsOf(next);
    openingState.value = _openingOf(next);
    if (_metaKey(metaSnapshot.value) != _metaKey(next)) metaSnapshot.value = next;
    final dev = next.audioOutput.current, devId = dev?.id;
    if (devId != _lastAudioOutputId) {
      final hadPrev = _lastAudioOutputId != null;
      _lastAudioOutputId = devId;
      if (hadPrev && dev != null) _showAudioToast(dev, next.audioOutput.delivery);
    }
    final fail = next.audioOutput.failure?.reason;
    if (fail != null && fail.isNotEmpty && fail != _lastAudioFailureReason) { _lastAudioFailureReason = fail; showToast(fail, icon: EvIcons.warn); }
    else if (fail == null) { _lastAudioFailureReason = null; }
    final subNotice = next.subtitleSelectionNotice;
    if (subNotice != null && subNotice.revision != _lastSubNoticeRev) { _lastSubNoticeRev = subNotice.revision; showToast(subNotice.message, icon: EvIcons.warn); }
    if (isCreditsActive) {
      _cancelTimers(); pauseCardVisible.value = false;
      if (hasOpenMenu) _setMenu(EvTvPlayerMenuKind.none);
      if (hasOpenDrawer) activeDrawer.value = EvTvPlayerDrawerKind.none;
      if (hasActiveScrub) _clearScrubState();
      if (controlsVisible.value) controlsVisible.value = false;
      return;
    }
    if (prev.phase != next.phase) _syncTimers(next);
  }

  void _showAudioToast(AudioOutputDevice dev, AudioDelivery delivery) {
    if (dev.kind == AudioOutputKind.bluetooth) {
      showToast('已切到 ${dev.name}', subtitle: '本机解码为立体声 · 再按一下切回功放', icon: EvTvPlayerIcons.headphones);
    } else if (dev.kind == AudioOutputKind.hdmi) {
      final name = dev.name.trim().isNotEmpty ? dev.name.trim() : '功放';
      showToast('已切到 $name', subtitle: delivery == AudioDelivery.passthrough ? 'HDMI 原码直通 · 再按一下切回耳机' : '本机解码 · 再按一下切回耳机', icon: EvTvPlayerIcons.amp);
    } else {
      final raw = dev.name.trim();
      final speakerName = (dev.kind == AudioOutputKind.speaker || raw.isEmpty || raw.toLowerCase().contains('sdk_google')) ? '扬声器' : raw;
      showToast('已切到 $speakerName', subtitle: '本机解码', icon: EvIcons.vol);
    }
  }

  void _syncTimers(PlaybackSnapshot s) {
    if (learningModalActive.value) {
      _cancelTimers();
      if (pauseCardVisible.value) pauseCardVisible.value = false;
      if (controlsVisible.value) controlsVisible.value = false;
      return;
    }
    if (s.phase == PlaybackPhase.paused) {
      _autoHideTimer?.cancel(); _autoHideTimer = null;
      if (!isCreditsActive) { controlsVisible.value = true; _schedulePauseCard(); }
    } else {
      _pauseCardTimer?.cancel(); _pauseCardTimer = null;
      if (pauseCardVisible.value) pauseCardVisible.value = false;
      if (s.phase == PlaybackPhase.playing && controlsVisible.value) { _scheduleAutoHide(); }
      else { _autoHideTimer?.cancel(); _autoHideTimer = null; }
    }
  }

  void _scheduleAutoHide() {
    _autoHideTimer?.cancel(); _autoHideTimer = null;
    if (_disposed || !controlsVisible.value || snapshot.value.phase != PlaybackPhase.playing || _timersBlocked) return;
    _autoHideTimer = Timer(controlsAutoHideDelay, () {
      if (!_disposed && snapshot.value.phase == PlaybackPhase.playing && !_timersBlocked) hideControls();
    });
  }

  void _schedulePauseCard() {
    _pauseCardTimer?.cancel(); _pauseCardTimer = null;
    if (_disposed || snapshot.value.phase != PlaybackPhase.paused || _timersBlocked) return;
    _pauseCardTimer = Timer(pauseCardDelay, () {
      if (!_disposed && snapshot.value.phase == PlaybackPhase.paused && !_timersBlocked) pauseCardVisible.value = true;
    });
  }

  void pokeInteraction({bool suppressPauseCard = false}) {
    if (_disposed || learningModalActive.value) return;
    reportActivity();
    if (suppressPauseCard && pauseCardVisible.value) pauseCardVisible.value = false;
    snapshot.value.phase == PlaybackPhase.paused ? _schedulePauseCard() : (controlsVisible.value ? _scheduleAutoHide() : null);
  }

  void showControls({bool restoreFocus = true, EvTvPlayerButtonId? focusButton}) {
    if (_disposed || isCreditsActive || isOpeningOverlayActive || learningModalActive.value) return;
    reportActivity();
    final target = focusButton ?? lastControlButtonId;
    if (focusButton != null) lastControlButtonId = focusButton;
    final wasHidden = !controlsVisible.value;
    controlsVisible.value = true; _scheduleAutoHide();
    if (restoreFocus || wasHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (!_disposed && controlsVisible.value && !hasOpenMenu && !hasOpenDrawer) onRequestFocusButton?.call(target); });
    }
  }

  void hideControls() {
    if (_disposed) return;
    _autoHideTimer?.cancel(); _autoHideTimer = null; _clearScrubState();
    if (hasOpenMenu) _setMenu(EvTvPlayerMenuKind.none);
    if (hasOpenDrawer) activeDrawer.value = EvTvPlayerDrawerKind.none;
    if (pauseCardVisible.value) pauseCardVisible.value = false;
    if (controlsVisible.value) { controlsVisible.value = false; onRequestFocusRoot?.call(); }
  }

  Future<void> togglePlayPause() async {
    reportActivity();
    if (snapshot.value.phase == PlaybackPhase.paused) {
      pauseCardVisible.value = false; _pauseCardTimer?.cancel(); _pauseCardTimer = null;
      await session.resume();
    } else {
      await session.pause();
    }
  }

  Future<void> seekBy(Duration delta, {bool showFeedback = true}) async {
    reportActivity();
    if (showFeedback) { delta.isNegative ? seekLeftNonce.value++ : seekRightNonce.value++; }
    if (controlsVisible.value) pokeInteraction(suppressPauseCard: true);
    await session.seekBy(delta);
  }

  Future<void> seekTo(Duration position) async { reportActivity(); await session.seek(position); }
  Future<void> skipIntro() async { reportActivity(); await session.skipIntro(); }
  Future<void> playPrevious() async { reportActivity(); if (session case final PlaybackQueueControl q) await q.playPrevious(); }
  Future<void> playNext({bool finishCurrent = true}) async { reportActivity(); await session.playNext(finishCurrent: finishCurrent); }
  Future<void> dismissCreditsPrompt() async { reportActivity(); await session.dismissCreditsPrompt(); }
  Future<void> retryOpen() async { reportActivity(); retryAttempt.value++; retryNonce.value++; await session.retryOpen(); }

  Future<void> toggleAudioOutput() async {
    reportActivity(); pokeInteraction(suppressPauseCard: true);
    final before = snapshot.value.audioOutput;
    final hadBt = before.devices.any((d) => d.kind == AudioOutputKind.bluetooth);
    final wasBt = before.current?.kind == AudioOutputKind.bluetooth;
    try {
      await session.toggleAudioOutput();
      final after = snapshot.value.audioOutput;
      if (!wasBt && !hadBt && after.current?.id == before.current?.id && after.failure == null) {
        showToast('未发现已连接的蓝牙耳机', subtitle: '正在打开系统蓝牙设置', icon: EvTvPlayerIcons.bt);
      }
    } on EmbyViewFailure catch (f) { showToast(f.reason, icon: EvIcons.warn); }
    catch (_) { showToast('切换声音输出失败', icon: EvIcons.warn); }
  }

  void setScrubFocused(bool focused) {
    if (_disposed || scrubFocused.value == focused) return;
    scrubFocused.value = focused;
    if (focused) { _cancelTimers(); pauseCardVisible.value = false; scrubOrigin.value ??= snapshot.value.position; }
    else { _clearScrubState(); _syncTimers(snapshot.value); }
  }

  void stepScrub(int direction, {bool isRepeat = false}) {
    if (_disposed || direction == 0) return;
    reportActivity(); _cancelTimers(); pauseCardVisible.value = false;
    final now = clock();
    final rapid = isRepeat || (_lastScrubDir == direction && _lastScrubStepAt != null && now.difference(_lastScrubStepAt!) <= const Duration(milliseconds: 320));
    _scrubStepStreak = rapid ? _scrubStepStreak + 1 : 1;
    scrubFast.value = rapid; _lastScrubDir = direction; _lastScrubStepAt = now;
    final stepSec = switch (_scrubStepStreak) { <= 3 => 10, <= 7 => 30, <= 12 => 60, _ => 120 };
    final total = snapshot.value.duration ?? Duration.zero, origin = scrubOrigin.value ??= snapshot.value.position;
    final rawMs = (scrubTarget.value ?? origin).inMilliseconds + direction * stepSec * 1000;
    scrubTarget.value = Duration(milliseconds: total > Duration.zero ? rawMs.clamp(0, total.inMilliseconds) : math.max(0, rawMs));
    _scrubSettleTimer?.cancel();
    _scrubSettleTimer = Timer(const Duration(milliseconds: 220), () { if (!_disposed) scrubFast.value = false; });
  }

  Future<void> commitScrub() async {
    if (_disposed) return;
    final target = scrubTarget.value;
    _clearScrubState(); scrubFocused.value = false;
    if (target != null) await session.seek(target);
    showControls(restoreFocus: true);
  }

  void cancelScrub({bool restoreControlFocus = true}) {
    if (_disposed) return;
    _clearScrubState(); scrubFocused.value = false; _syncTimers(snapshot.value);
    if (restoreControlFocus) onRequestFocusButton?.call(lastControlButtonId);
  }

  void _clearScrubState() {
    _scrubSettleTimer?.cancel(); _scrubSettleTimer = null;
    _scrubStepStreak = 0; _lastScrubDir = 0; _lastScrubStepAt = null;
    scrubFast.value = false; scrubTarget.value = null; scrubOrigin.value = null;
  }

  void openMenu(EvTvPlayerMenuKind kind, {EvTvPlayerButtonId? opener}) {
    if (_disposed || kind == EvTvPlayerMenuKind.none || isCreditsActive || learningModalActive.value) return;
    reportActivity(); _cancelTimers(); pauseCardVisible.value = false;
    if (hasOpenDrawer) activeDrawer.value = EvTvPlayerDrawerKind.none;
    if (!controlsVisible.value) controlsVisible.value = true;
    _menuOpener = opener ?? _btnForMenu(kind); _setMenu(kind);
  }

  void toggleMenu(EvTvPlayerMenuKind k, {EvTvPlayerButtonId? opener}) => activeMenu.value == k ? closeMenu() : openMenu(k, opener: opener);
  void switchMenu(EvTvPlayerMenuKind k) { if (!_disposed && k != EvTvPlayerMenuKind.none) { _menuOpener = _btnForMenu(k); _setMenu(k); } }

  void closeMenu({bool restoreFocus = true}) {
    if (_disposed || !hasOpenMenu) return;
    final opener = _menuOpener ?? lastControlButtonId;
    _menuOpener = null; _setMenu(EvTvPlayerMenuKind.none); _syncTimers(snapshot.value);
    if (restoreFocus && controlsVisible.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (!_disposed && controlsVisible.value && !hasOpenMenu) onRequestFocusButton?.call(opener); });
    }
  }

  void _setMenu(EvTvPlayerMenuKind k) {
    activeMenu.value = k;
    subtitleRightOffsetDu.value = switch (k) {
      EvTvPlayerMenuKind.subtitles || EvTvPlayerMenuKind.audio => 686.0,
      EvTvPlayerMenuKind.speed || EvTvPlayerMenuKind.learning => 480.0,
      EvTvPlayerMenuKind.none => 0.0,
    };
  }

  void openDrawer(EvTvPlayerDrawerKind kind, {EvTvPlayerButtonId? opener}) {
    if (_disposed || kind == EvTvPlayerDrawerKind.none || isCreditsActive || learningModalActive.value) return;
    reportActivity(); _cancelTimers(); pauseCardVisible.value = false;
    if (hasOpenMenu) _setMenu(EvTvPlayerMenuKind.none);
    if (!controlsVisible.value) controlsVisible.value = true;
    _drawerOpener = opener ?? _btnForDrawer(kind); activeDrawer.value = kind;
  }

  void toggleDrawer(EvTvPlayerDrawerKind k, {EvTvPlayerButtonId? opener}) => activeDrawer.value == k ? closeDrawer() : openDrawer(k, opener: opener);

  void closeDrawer({bool restoreFocus = true}) {
    if (_disposed || !hasOpenDrawer) return;
    final opener = _drawerOpener ?? lastControlButtonId;
    _drawerOpener = null; activeDrawer.value = EvTvPlayerDrawerKind.none; _syncTimers(snapshot.value);
    if (restoreFocus && controlsVisible.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (!_disposed && controlsVisible.value && !hasOpenDrawer) onRequestFocusButton?.call(opener); });
    }
  }

  void setLearningMode(bool enabled) {
    if (_disposed || learningMode.value == enabled) return;
    learningMode.value = enabled;
    if (enabled) {
      if (activeMenu.value == EvTvPlayerMenuKind.speed) _setMenu(EvTvPlayerMenuKind.none);
      showControls(restoreFocus: true, focusButton: EvTvPlayerButtonId.playPause);
    }
  }

  void showToast(String message, {String? subtitle, EvIconData? icon, Duration duration = const Duration(seconds: 3), double? bottomDu}) {
    if (_disposed || message.trim().isEmpty) return;
    _toastTimer?.cancel();
    toast.value = EvTvPlayerToastData(message: message, subtitle: subtitle, icon: icon, bottomDu: bottomDu, nonce: ++_toastNonce);
    _toastTimer = Timer(duration, clearToast);
  }

  void clearToast() { _toastTimer?.cancel(); _toastTimer = null; if (!_disposed && toast.value != null) toast.value = null; }

  bool handleBack() {
    if (_disposed) return false;
    reportActivity();
    if (isOpeningOverlayActive) return false;
    if (learningBackHook?.call() == true) return true;
    if (scrubFocused.value || hasActiveScrub) { cancelScrub(); return true; }
    if (hasOpenMenu) { if (menuBackHook?.call() == true) return true; closeMenu(); return true; }
    if (hasOpenDrawer) { closeDrawer(); return true; }
    if (isCreditsActive) { unawaited(dismissCreditsPrompt()); return true; }
    if (controlsVisible.value) { hideControls(); return true; }
    return false;
  }

  static EvTvPlayerButtonId _btnForMenu(EvTvPlayerMenuKind k) => switch (k) {
    EvTvPlayerMenuKind.subtitles => EvTvPlayerButtonId.subtitles, EvTvPlayerMenuKind.audio => EvTvPlayerButtonId.audio,
    EvTvPlayerMenuKind.speed => EvTvPlayerButtonId.speed, EvTvPlayerMenuKind.learning => EvTvPlayerButtonId.learning,
    EvTvPlayerMenuKind.none => EvTvPlayerButtonId.playPause,
  };

  static EvTvPlayerButtonId _btnForDrawer(EvTvPlayerDrawerKind k) => switch (k) {
    EvTvPlayerDrawerKind.episodes => EvTvPlayerButtonId.episodes, EvTvPlayerDrawerKind.chapters => EvTvPlayerButtonId.chapters,
    EvTvPlayerDrawerKind.cast => EvTvPlayerButtonId.cast, EvTvPlayerDrawerKind.none => EvTvPlayerButtonId.playPause,
  };

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final hooks = List<VoidCallback>.of(_disposeHooks);
    _disposeHooks.clear();
    for (final hook in hooks) { hook(); }
    learningMode.removeListener(_syncSubtitleCapture);
    learningModalActive.removeListener(_onLearningModalChanged);
    _cancelTimers(); _toastTimer?.cancel(); _scrubSettleTimer?.cancel();
    unawaited(_sessionSub?.cancel()); unawaited(_subSub?.cancel());
    if (_subtitlePanel != null) { unawaited(_subtitlePanel!.close().catchError((_) {})); _subtitlePanel = null; }
    for (final n in <ChangeNotifier>[
      snapshot, metaSnapshot, creditsState, openingState, subtitleSnapshot, controlsVisible, scrubFocused,
      scrubTarget, scrubOrigin, scrubFast, pauseCardVisible, activeMenu, activeDrawer, learningMode, learningModalActive, toast,
      seekLeftNonce, seekRightNonce, retryAttempt, retryNonce, subtitleRightOffsetDu, subtitleBottomOverrideDu,
      subtitleFontScale, subtitleTimeOffset,
    ]) { n.dispose(); }
  }
}

/// Formats top-right technical capsule (`115 直连 · 1080p · TrueHD 5.1 → 功放直通`).
String evTvPlayerTechCapsuleText(PlaybackSnapshot snap) {
  final origin = snap.stats?.origin ?? snap.quality?.origin, rawRes = snap.quality?.resolution?.trim();
  final h = snap.stats?.videoHeight ?? 0, w = snap.stats?.videoWidth ?? 0;
  final res = (rawRes != null && rawRes.isNotEmpty) ? rawRes : (h >= 2000 || w >= 3800 ? '4K' : h >= 1000 || w >= 1900 ? '1080p' : h >= 680 || w >= 1200 ? '720p' : null);
  final vr = evNormalizeVideoRange(snap.quality?.videoRange ?? snap.stats?.videoRange);
  final audio = _audioSpec(snap), dest = _audioDest(snap.audioOutput);
  final audioLine = audio != null && dest != null ? '$audio → $dest' : (audio ?? dest);
  return [
    if (origin == MediaOrigin.direct115) '115 直连' else if (origin == MediaOrigin.nasLocal) '本地',
    ?res, ?vr, ?audioLine,
  ].join(' · ');
}

String? _audioSpec(PlaybackSnapshot snap) {
  final q = snap.quality?.audioLabel?.trim();
  if (q != null && q.isNotEmpty) return q;
  final tr = (snap.selectedAudioId != null ? snap.audioTracks.where((t) => t.id == snap.selectedAudioId).firstOrNull : null) ?? snap.audioTracks.firstOrNull;
  final c = (snap.stats?.audioCodec ?? tr?.format)?.trim() ?? '', l = (snap.stats?.audioChannelLayout ?? tr?.layout)?.trim() ?? '';
  final s = [if (c.isNotEmpty) c, if (l.isNotEmpty) l].join(' ').trim();
  return s.isNotEmpty ? s : (tr != null && tr.name.trim().isNotEmpty ? tr.name.trim() : null);
}

String? _audioDest(AudioOutputSnapshot out) {
  final dev = out.current;
  if (dev == null) return null;
  return switch (dev.kind) {
    AudioOutputKind.hdmi => out.delivery == AudioDelivery.decoded ? '本机解码 · 功放' : '功放直通',
    AudioOutputKind.bluetooth => out.delivery == AudioDelivery.passthrough ? '蓝牙直通' : '本机解码 · 蓝牙耳机',
    AudioOutputKind.speaker => '本机解码 · 扬声器',
    AudioOutputKind.other || AudioOutputKind.unknown =>
      out.delivery == AudioDelivery.passthrough ? '${dev.name.isNotEmpty ? dev.name : '外接输出'}直通' : '本机解码 · ${dev.name.isNotEmpty ? dev.name : '默认输出'}',
  };
}

final RegExp _kBtBrandPrefix = RegExp(
  r'^(?:Sony|Apple|Bose|Samsung|JBL|Sennheiser|Xiaomi|Huawei|Edifier|Anker|Marshall|Beats)\s+',
  caseSensitive: false,
);

String evTvAudioOutputButtonLabel(AudioOutputSnapshot out) {
  final dev = out.current;
  if (dev == null) return '功放';
  return switch (dev.kind) {
    AudioOutputKind.speaker => '扬声器',
    AudioOutputKind.hdmi => '功放',
    AudioOutputKind.bluetooth => () {
      final short = dev.name.trim().replaceFirst(_kBtBrandPrefix, '').trim();
      return short.isNotEmpty ? short : '蓝牙耳机';
    }(),
    AudioOutputKind.other || AudioOutputKind.unknown => () {
      final raw = dev.name.trim();
      return raw.isEmpty || raw.toLowerCase().contains('sdk_google') ? '输出' : raw;
    }(),
  };
}

({EvIconData icon, String label, bool highlighted}) evTvAudioOutputButtonInfo(AudioOutputSnapshot out) {
  final dev = out.current;
  final label = evTvAudioOutputButtonLabel(out);
  if (dev == null) return (icon: EvTvPlayerIcons.amp, label: label, highlighted: false);
  return switch (dev.kind) {
    AudioOutputKind.bluetooth => (icon: EvTvPlayerIcons.headphones, label: label, highlighted: true),
    AudioOutputKind.hdmi => (icon: EvTvPlayerIcons.amp, label: label, highlighted: false),
    AudioOutputKind.speaker => (icon: EvIcons.vol, label: label, highlighted: false),
    AudioOutputKind.other || AudioOutputKind.unknown => (icon: EvTvPlayerIcons.amp, label: label, highlighted: false),
  };
}
