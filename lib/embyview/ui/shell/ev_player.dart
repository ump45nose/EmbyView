import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_titles_logic.dart';
import 'package:moonfin/embyview/logic/wall/wall_logic.dart';
import 'package:moonfin/embyview/playback/playback_events.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/stage/immersion.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// External player page builder registered by stage five on [EvPlayer.pageBuilder].
/// Returning `null` falls back to the built-in minimal player page with Back/Esc exit.
typedef EvPlayerPageBuilder = Widget? Function(
  BuildContext context, PlaybackSession session, {Rect? origin, CardArtwork? art}
);

/// Persistent top-center notice displayed in the player toast slot (e.g.
/// gamepad disconnected while playing).
@immutable
class EvPlayerNotice {
  const EvPlayerNotice({
    required this.message,
    this.icon,
    this.iconColor,
  });

  final String message;
  final EvIconData? icon;
  final Color? iconColor;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EvPlayerNotice &&
          other.message == message &&
          other.icon == icon &&
          other.iconColor == iconColor;

  @override
  int get hashCode => Object.hash(message, icon, iconColor);
}

/// Hands the player page the list its film belongs to.
class EvPlayerTitles extends InheritedWidget {
  const EvPlayerTitles({super.key, required this.titles, required super.child});

  final PlayerTitlesLogic titles;

  static PlayerTitlesLogic? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EvPlayerTitles>()?.titles;

  @override
  bool updateShouldNotify(EvPlayerTitles old) => !identical(titles, old.titles);
}

/// Single playback entry point used by browse, detail, and search pages.
abstract final class EvPlayer {
  static EvPlayerPageBuilder? pageBuilder;
  static bool _isOpening = false;
  static bool get isOpening => _isOpening;
  static DateTime? _lastOpenedAt;
  static DateTime? get lastOpenedAt => _lastOpenedAt;
  static EvPlayerMenuDelegate? _activePlayerActions;
  static EvPlayerMenuDelegate? get activePlayerActions => _activePlayerActions;

  static PlaybackSession? _activeSession;
  static final ValueNotifier<PlaybackSession?> _activeSessionNotifier =
      ValueNotifier<PlaybackSession?>(null);
  static ValueListenable<PlaybackSession?> get activeSessionListenable =>
      _activeSessionNotifier;

  static final ValueNotifier<EvPlayerNotice?> _persistentNotice =
      ValueNotifier<EvPlayerNotice?>(null);
  static ValueListenable<EvPlayerNotice?> get persistentNoticeListenable =>
      _persistentNotice;

  static void setPersistentNotice(EvPlayerNotice? notice) {
    if (_persistentNotice.value == notice) return;
    _persistentNotice.value = notice;
  }

  static Future<void>? _closingSession;
  static bool _externalCloseRequested = false;

  static bool isClosingSession(PlaybackSession session) =>
      identical(_activeSession, session) && _closingSession != null;

  /// A clip in a different film replaces, rather than nests inside, the
  /// active player. [open] receives the next target and drains the old session.
  static bool replaceActiveTarget(BuildContext context, PlaybackSession session, PlayTarget target) {
    if (!identical(_activeSession, session) ||
        _closingSession != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    Navigator.of(context).pop<PlayTarget>(target);
    return true;
  }

  /// Shared by returning from the player and application teardown. Keep the
  /// session registered until its final stop report has drained.
  static Future<void> closeActiveSession() {
    _externalCloseRequested = true;
    return _drainActiveSession();
  }

  static Future<void> _drainActiveSession() {
    final session = _activeSession;
    if (session == null) return Future<void>.value();
    return _closingSession ??= Future<void>.sync(session.close);
  }

  /// Registers the currently active player's menu bar control callbacks.
  static void registerActivePlayer(EvPlayerMenuDelegate delegate) {
    _activePlayerActions = delegate;
  }

  /// Unregisters [delegate] if it is still the active player delegate.
  static void unregisterActivePlayer(EvPlayerMenuDelegate delegate) {
    if (identical(_activePlayerActions, delegate)) {
      _activePlayerActions = null;
      unawaited(EvMenuChannel.instance.syncNextEpisode(null));
    }
  }

  /// Opens [target], pauses [Immersion], pushes the player route, and guarantees
  /// closing the [PlaybackSession] and resuming immersion when returning or failing.
  ///
  /// [wall] is the list the target was picked from. Without it, and unless the
  /// target brings its own queue, the wall on screen that lists it is used.
  static Future<void> open(
    BuildContext context, PlayTarget target, {
    Rect? origin, CardArtwork? art,
    EmbyViewPlayback? playback, Immersion? immersion, EvPlayerPageBuilder? builder,
    PlaybackEventBus? events,
    WallLogic? wall,
  }) async {
    if (_isOpening) return;
    final scope = EvScope.maybeOf(context);
    final inheritedAndroidTv =
        context.findAncestorWidgetOfExactType<EvThemeScope>()?.isAndroidTv ?? false;
    final resolvedPlayback = playback ?? scope?.services.playback;
    final resolvedImmersion = immersion ?? scope?.immersion;
    final navigator = Navigator.maybeOf(context, rootNavigator: true);
    if (resolvedPlayback == null || navigator == null) return;

    _isOpening = true;
    _externalCloseRequested = false;
    _lastOpenedAt = DateTime.now();
    var entered = false;
    final titles = PlayerTitlesLogic(
      services: scope?.services,
      wall: wall ?? (target.queueItemIds.length > 1 ? null : scope?.shell.wallListing(target.itemId)),
    );
    try {
      resolvedImmersion?.enterPlayer();
      entered = resolvedImmersion != null;
      PlayTarget? nextTarget = target;
      while (nextTarget != null) {
        final openingTarget = nextTarget;
        nextTarget = null;
        PlaybackSession? session;
        try {
          session = resolvedPlayback.open(openingTarget);
          _activeSession = session;
          _activeSessionNotifier.value = session;
          final active = session;
          final customBuilder = builder ?? pageBuilder;
          final isOriginalTarget = identical(openingTarget, target);
          final layeredTv = PlatformDetection.isAndroid && PlatformDetection.isTV &&
              !PlatformDetection.canUsePhoneLayout;
          final route = PageRouteBuilder<PlayTarget>(
            opaque: true,
            barrierColor: (PlatformDetection.isWindows || layeredTv)
                ? null
                : const Color(0xFF000000),
            transitionDuration: EvDurations.normal, reverseTransitionDuration: EvDurations.normal,
            pageBuilder: (ctx, _, _) {
              Widget buildPage(BuildContext innerCtx) => EvPlayerTitles(
                titles: titles,
                child: customBuilder?.call(innerCtx, active,
                      origin: isOriginalTarget ? origin : null, art: isOriginalTarget ? art : null) ??
                  _defaultPage(innerCtx, active,
                      origin: isOriginalTarget ? origin : null, art: isOriginalTarget ? art : null),
              );
              if (scope != null && EvScope.maybeOf(ctx) == null) {
                return EvThemeScope(
                  preferences: scope.services.preferences,
                  host: scope.services.host,
                  isAndroidTv: inheritedAndroidTv,
                  child: EvScope(
                    services: scope.services,
                    stage: scope.stage,
                    immersion: scope.immersion,
                    shell: scope.shell,
                    child: Builder(builder: buildPage),
                  ),
                );
              }
              return buildPage(ctx);
            },
            transitionsBuilder: (_, anim, _, child) => FadeTransition(
              opacity: CurvedAnimation(parent: anim, curve: EvCurves.soft), child: child,
            ),
          );
          nextTarget = await navigator.push<PlayTarget>(route);
          if (nextTarget != null) await route.completed;
        } finally {
          if (session != null) {
            var targets = <PlayTarget>[openingTarget];
            try {
              final snapshot = session.snapshot;
              final current = snapshot.target;
              targets = [openingTarget, PlayTarget(
                itemId: current.itemId,
                seriesId: current.seriesId ?? snapshot.item?.seriesId,
                seasonId: current.seasonId,
                episodeNumber: current.episodeNumber,
              )];
            } catch (e, st) {
              debugPrint('[EvPlayer] Reading playback snapshot failed: $e\n$st');
            }
            try {
              await _drainActiveSession();
              if (_externalCloseRequested) nextTarget = null;
            } catch (e, st) {
              nextTarget = null;
              debugPrint('[EvPlayer] Closing playback session failed: $e\n$st');
            } finally {
              _activeSession = null;
              _activeSessionNotifier.value = null;
              _closingSession = null;
              final eventBus = events ?? scope?.services.playbackEvents;
              if (eventBus is PlaybackEventBus) {
                eventBus.emit(PlaybackEnded(targets));
              }
            }
          }
        }
        if (nextTarget != null) {
          // A sign-out or changed user scope invalidates an old notebook jump.
          if (!context.mounted || !navigator.mounted ||
              !identical(EvScope.maybeOf(context)?.services, scope?.services)) {
            break;
          }
          _lastOpenedAt = DateTime.now();
        }
      }
    } finally {
      titles.dispose();
      if (entered) resolvedImmersion?.exitPlayer();
      _lastOpenedAt = null;
      _isOpening = false;
      _externalCloseRequested = false;
    }
  }

  static Widget _defaultPage(BuildContext context, PlaybackSession session, {Rect? origin, CardArtwork? art}) {
    final scale = EvScale.of(context);
    final theme = EvTheme.of(context);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop()},
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          key: const Key('ev_minimal_player_page'), color: const Color(0xFF000000),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: session.videoSurface()),
              Positioned(
                left: scale.rem(5.75), top: scale.rem(0.875),
                child: EvOnImage(
                  child: Semantics(
                    button: true, label: '返回',
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        key: const Key('ev_player_close'), behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(context).maybePop(),
                        child: EvGlass(
                          borderRadius: BorderRadius.circular(999),
                          child: SizedBox(
                            width: scale.rem(2.5), height: scale.rem(2.5),
                            child: Center(
                              child: EvIcon(EvIcons.left, size: scale.rem(1.125),
                                  color: theme.isPaper ? const Color(0xFFFAF9F5) : const Color(0xFFF5F5F7)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
