import 'dart:async';

import '../../contracts/playback.dart';

/// Independent of widgets, native engines and platform key codes.
enum PlayerBarSize { desktop, large, phone }

enum PlayerBarKey { left, right, up, down, ok, space, back, other }

enum PlayerBarFocus { hidden, progress, buttons }

enum PlayerBarOverlay { popup, drawer, sidePanel, information, nextEpisode }

enum PlayerBarButtonKind { action, popup, drawer, sidePanel }

enum PlayerBarButtonId {
  playPause,
  previousEpisode,
  nextEpisode,
  information,
  episodes,
  titles,
  chapters,
  people,
  more,
  learning,
  learningAutoPause,
  learningMask,
  learningPeek,
  learningVocab,
  anime4k,
  speed,
  subtitles,
  audio,
  volume,
  pictureInPicture,
  fullscreen,
  delete,
}

final class PlayerBarButton {
  const PlayerBarButton(this.id, this.kind, {this.showLabel = false});
  final PlayerBarButtonId id;
  final PlayerBarButtonKind kind;
  final bool showLabel;
}

final class PlayerBarButtons {
  PlayerBarButtons({
    required List<PlayerBarButton> left,
    required List<PlayerBarButton> right,
    List<PlayerBarButton> folded = const [],
  }) : left = List.unmodifiable(left),
       right = List.unmodifiable(right),
       folded = List.unmodifiable(folded);
  final List<PlayerBarButton> left, right;

  /// The inline replacement for `more`, in its original order.
  final List<PlayerBarButton> folded;
  List<PlayerBarButton> visible({bool expanded = false}) => List.unmodifiable([
    for (final b in left)
      if (b.id == PlayerBarButtonId.more && expanded) ...folded else b,
    ...right,
  ]);
}

/// The caller passes the session's existing Anime4K capability decision.
/// Lock belongs to the desktop surface, never to this button row.
PlayerBarButtons playerBarButtons({
  required bool canSelectEpisodes,
  required bool hasNextItem,
  required bool hasChapters,
  required bool hasPeople,
  required bool isAnime,
  required bool anime4kAvailable,
  required PlayerBarSize size,
  required bool learningMode,
  bool pictureInPictureSupported = true,
  bool canDelete = false,
  bool hasPreviousItem = false,
  bool hasTitles = false,
}) {
  const action = PlayerBarButtonKind.action;
  const popup = PlayerBarButtonKind.popup;
  const drawer = PlayerBarButtonKind.drawer;
  // Changing titles stays one press away, so learning mode does not fold it.
  const titles = PlayerBarButton(
    PlayerBarButtonId.titles,
    PlayerBarButtonKind.sidePanel,
  );
  final drawers = [
    if (canSelectEpisodes)
      const PlayerBarButton(
        PlayerBarButtonId.episodes,
        drawer,
        showLabel: true,
      ),
    if (hasChapters)
      const PlayerBarButton(
        PlayerBarButtonId.chapters,
        drawer,
        showLabel: true,
      ),
    if (hasPeople) const PlayerBarButton(PlayerBarButtonId.people, drawer),
  ];
  return PlayerBarButtons(
    left: [
      if (size != PlayerBarSize.phone)
        const PlayerBarButton(PlayerBarButtonId.playPause, action),
      if (hasPreviousItem && size != PlayerBarSize.phone)
        const PlayerBarButton(PlayerBarButtonId.previousEpisode, action),
      if (hasNextItem)
        const PlayerBarButton(PlayerBarButtonId.nextEpisode, action),
      if (size != PlayerBarSize.phone)
        const PlayerBarButton(PlayerBarButtonId.information, action),
      if (canDelete && !learningMode && size != PlayerBarSize.phone)
        const PlayerBarButton(PlayerBarButtonId.delete, action),
      if (hasTitles) titles,
      if (learningMode && drawers.isNotEmpty)
        const PlayerBarButton(PlayerBarButtonId.more, action)
      else
        ...drawers,
      const PlayerBarButton(PlayerBarButtonId.learning, popup),
      if (learningMode) ...const [
        PlayerBarButton(PlayerBarButtonId.learningAutoPause, action),
        PlayerBarButton(PlayerBarButtonId.learningMask, action),
        PlayerBarButton(PlayerBarButtonId.learningPeek, action),
        PlayerBarButton(PlayerBarButtonId.learningVocab, action),
      ],
    ],
    right: [
      if (isAnime && anime4kAvailable)
        const PlayerBarButton(PlayerBarButtonId.anime4k, action),
      PlayerBarButton(PlayerBarButtonId.speed, popup, showLabel: !learningMode),
      PlayerBarButton(
        PlayerBarButtonId.subtitles,
        popup,
        showLabel: !learningMode,
      ),
      PlayerBarButton(PlayerBarButtonId.audio, popup, showLabel: !learningMode),
      if (size == PlayerBarSize.desktop)
        const PlayerBarButton(PlayerBarButtonId.volume, action),
      if (size != PlayerBarSize.large && pictureInPictureSupported)
        const PlayerBarButton(PlayerBarButtonId.pictureInPicture, action),
      if (size == PlayerBarSize.desktop)
        const PlayerBarButton(PlayerBarButtonId.fullscreen, action),
    ],
    folded: learningMode ? drawers : const [],
  );
}

final class PlayerBarState {
  PlayerBarState({
    this.focus = PlayerBarFocus.hidden,
    this.buttonIndex = 0,
    this.previewPosition,
    this.moreExpanded = false,
    List<PlayerBarOverlay> overlays = const [],
  }) : overlays = List.unmodifiable(overlays);
  final PlayerBarFocus focus;
  final int buttonIndex;
  final Duration? previewPosition;
  final bool moreExpanded;
  final List<PlayerBarOverlay> overlays;
  bool get visible => focus != PlayerBarFocus.hidden;
  bool get hasOpenThing => overlays.isNotEmpty;
  PlayerBarOverlay? get overlay => overlays.lastOrNull;
}

/// One controller per playback session. UI maps keys/repeats to [keyDown],
/// sends releases to [keyUp], and uses previewPosition for thumbnailAt.
/// A true result consumes the key. False lets an open focus fence handle it.
/// UI owns popup/drawer contents and the non-playback action callbacks.
final class PlayerBarLogic {
  PlayerBarLogic({
    required PlaybackSession session,
    required this._buttons,
    this.size = PlayerBarSize.large,
    required this.onButton,
    required this.onExit,
    this.onCloseOverlay,
    this.onStep,
    this.autoHideDelay = const Duration(seconds: 3),
  }) : _session = session,
       _snapshot = session.snapshot {
    _subscription = session.changes.listen(_onSnapshot);
  }
  final PlaybackSession _session;
  PlayerBarButtons _buttons;
  final PlayerBarSize size;
  final FutureOr<void> Function(PlayerBarButton button) onButton;
  final FutureOr<void> Function() onExit;
  final FutureOr<void> Function(PlayerBarOverlay overlay)? onCloseOverlay;

  /// Moves to the item before (-1) or after (1). Without it the session's own
  /// queue decides.
  final FutureOr<void> Function(int delta)? onStep;
  final Duration autoHideDelay;
  final _changes = StreamController<PlayerBarState>.broadcast(sync: true);
  late final StreamSubscription<PlaybackSnapshot> _subscription;
  PlaybackSnapshot _snapshot;
  var _state = PlayerBarState();
  Timer? _hideTimer;
  final _heldSeekKeys = <PlayerBarKey>{};
  final _overlayFocus = <PlayerBarFocus>[];
  bool _disposed = false;
  int _epoch = 0;
  PlayerBarState get state => _state;
  Stream<PlayerBarState> get changes => _changes.stream;
  List<PlayerBarButton> get buttons =>
      _buttons.visible(expanded: state.moreExpanded);

  void _set({
    PlayerBarFocus? focus,
    int? buttonIndex,
    Duration? preview,
    bool clearPreview = false,
    bool? expanded,
    List<PlayerBarOverlay>? overlays,
    bool activity = true,
  }) {
    if (_disposed) return;
    _state = PlayerBarState(
      focus: focus ?? state.focus,
      buttonIndex: buttonIndex ?? state.buttonIndex,
      previewPosition: clearPreview ? null : preview ?? state.previewPosition,
      moreExpanded: expanded ?? state.moreExpanded,
      overlays: overlays ?? state.overlays,
    );
    _changes.add(state);
    if (activity) _armHide();
  }

  void _armHide() {
    _hideTimer?.cancel();
    _hideTimer = null;
    if (_disposed ||
        !state.visible ||
        state.hasOpenThing ||
        state.previewPosition != null ||
        _snapshot.phase != PlaybackPhase.playing) {
      return;
    }
    _hideTimer = Timer(autoHideDelay, () => _set(focus: PlayerBarFocus.hidden));
  }

  void _onSnapshot(PlaybackSnapshot next) {
    if (_disposed) return;
    final changed =
        next.target.itemId != _snapshot.target.itemId ||
        next.generation != _snapshot.generation;
    final phaseChanged = next.phase != _snapshot.phase;
    _snapshot = next;
    if (changed) {
      _epoch++;
      _overlayFocus.clear();
      _heldSeekKeys.clear();
      _set(
        focus: PlayerBarFocus.hidden,
        buttonIndex: 0,
        clearPreview: true,
        expanded: false,
        overlays: [],
      );
    } else if (phaseChanged) {
      _armHide();
    }
  }

  /// Keep focus on the same button when capabilities or next-up change.
  void updateButtons(PlayerBarButtons value) {
    if (_disposed) return;
    final previous = buttons.elementAtOrNull(state.buttonIndex)?.id;
    _buttons = value;
    final nextExpanded = value.folded.isEmpty ? false : state.moreExpanded;
    final nextVisible = value.visible(expanded: nextExpanded);
    final index = nextVisible.indexWhere((b) => b.id == previous);
    _set(
      expanded: nextExpanded,
      buttonIndex: index >= 0
          ? index
          : state.buttonIndex.clamp(0, nextVisible.length - 1),
      activity: false,
    );
  }

  void show() => _set(focus: PlayerBarFocus.progress);
  void mouseMoved() {
    if (size == PlayerBarSize.desktop) {
      _set(focus: state.visible ? state.focus : PlayerBarFocus.progress);
    }
  }

  /// Push each newly opened surface once. Back pops the innermost first and
  /// restores the row focus; the host restores its matching widget FocusNode.
  void openOverlay(PlayerBarOverlay overlay) {
    if (_disposed) return;
    _heldSeekKeys.clear();
    _overlayFocus.add(state.focus);
    _set(
      overlays: [...state.overlays, overlay],
      clearPreview: true,
      focus:
          overlay == PlayerBarOverlay.sidePanel && size != PlayerBarSize.desktop
          ? PlayerBarFocus.hidden
          : state.focus,
    );
  }

  Future<void> closeOverlay() async {
    if (_disposed || !state.hasOpenThing) return;
    final overlay = state.overlay!;
    _set(
      overlays: state.overlays.sublist(0, state.overlays.length - 1),
      focus: _overlayFocus.removeLast(),
    );
    await onCloseOverlay?.call(overlay);
  }

  Future<bool> keyDown(PlayerBarKey key) async {
    if (_disposed) return false;
    // Space works even when another surface owns the directional keys.
    if (key == PlayerBarKey.space) {
      mouseMoved();
      _armHide();
      await _togglePlayback();
      return true;
    }
    if (key == PlayerBarKey.back) {
      if (state.hasOpenThing) {
        await closeOverlay();
      } else if (state.visible || state.previewPosition != null) {
        _heldSeekKeys.clear();
        _set(focus: PlayerBarFocus.hidden, clearPreview: true);
      } else {
        await onExit();
      }
      return true;
    }
    if (state.hasOpenThing) return false;
    final wasVisible = state.visible;
    if (!wasVisible) {
      switch (key) {
        case PlayerBarKey.ok || PlayerBarKey.down:
          show();
          return true;
        case PlayerBarKey.left || PlayerBarKey.right:
          _previewSeek(key);
          return true;
        case PlayerBarKey.up:
        default:
          return false;
      }
    }
    _armHide();
    if (state.focus == PlayerBarFocus.progress) {
      switch (key) {
        case PlayerBarKey.left || PlayerBarKey.right:
          _previewSeek(key);
        case PlayerBarKey.ok:
          await _togglePlayback();
        case PlayerBarKey.down:
          _set(focus: PlayerBarFocus.buttons);
        default:
          break;
      }
    } else {
      switch (key) {
        case PlayerBarKey.left:
          _set(
            buttonIndex: (state.buttonIndex - 1).clamp(0, buttons.length - 1),
          );
        case PlayerBarKey.right:
          _set(
            buttonIndex: (state.buttonIndex + 1).clamp(0, buttons.length - 1),
          );
        case PlayerBarKey.up:
          _set(focus: PlayerBarFocus.progress);
        case PlayerBarKey.ok:
          await activateButton(state.buttonIndex);
        default:
          break;
      }
    }
    return key != PlayerBarKey.other;
  }

  void _previewSeek(PlayerBarKey key) {
    _heldSeekKeys.add(key);
    final base = state.previewPosition ?? _snapshot.position;
    final target =
        base + Duration(seconds: key == PlayerBarKey.left ? -10 : 10);
    final duration = _snapshot.duration;
    _set(
      preview: target < Duration.zero
          ? Duration.zero
          : duration != null && duration > Duration.zero && target > duration
          ? duration
          : target,
    );
  }

  Future<bool> keyUp(PlayerBarKey key) async {
    if (_disposed || !_heldSeekKeys.remove(key)) return false;
    if (_heldSeekKeys.isNotEmpty) return true;
    final target = state.previewPosition;
    _set(clearPreview: true);
    if (target != null && !state.hasOpenThing) await _session.seek(target);
    return true;
  }

  Future<void> _togglePlayback() => _snapshot.phase == PlaybackPhase.paused
      ? _session.resume()
      : _session.pause();

  Future<void> activateButton(int index) async {
    if (_disposed ||
        state.hasOpenThing ||
        index < 0 ||
        index >= buttons.length) {
      return;
    }
    final button = buttons[index];
    _set(buttonIndex: index, focus: PlayerBarFocus.buttons);
    final epoch = _epoch;
    switch (button.id) {
      case PlayerBarButtonId.playPause:
        await _togglePlayback();
      case PlayerBarButtonId.previousEpisode:
        await onStep?.call(-1);
      case PlayerBarButtonId.nextEpisode:
        await (onStep == null ? _session.playNext() : onStep!(1));
      case PlayerBarButtonId.more:
        _set(expanded: true);
      case PlayerBarButtonId.information:
        await _session.pause();
        if (!_disposed && epoch == _epoch) {
          openOverlay(PlayerBarOverlay.information);
          await onButton(button);
        }
      default:
        switch (button.kind) {
          case PlayerBarButtonKind.popup:
            openOverlay(PlayerBarOverlay.popup);
          case PlayerBarButtonKind.drawer:
            openOverlay(PlayerBarOverlay.drawer);
          case PlayerBarButtonKind.sidePanel:
            openOverlay(PlayerBarOverlay.sidePanel);
          case PlayerBarButtonKind.action:
            break;
        }
        await onButton(button);
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _hideTimer?.cancel();
    await _subscription.cancel();
    await _changes.close();
  }
}
