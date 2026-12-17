import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/quicklook/quicklook_logic.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart' as playback_rules;
import 'package:moonfin/embyview/ui/detail/ev_version_picker.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_port.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Target payload opened inside [EvQuickLookHost].
@immutable
class EvQuickLookTarget {
  const EvQuickLookTarget({required this.card, this.resume, this.origin});
  final MediaCard card;
  final ResumeCard? resume;
  final Rect? origin;
}

/// Exposes an existing custom card (which is not an [EvCard]) to the same
/// focus-based Space-bar QuickLook host without changing the card's layout.
class EvQuickLookAnchor extends StatelessWidget {
  const EvQuickLookAnchor({super.key, required this.card, this.resume, required this.child});

  final MediaCard card;
  final ResumeCard? resume;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Imperative controller for opening and closing the global QuickLook overlay.
class EvQuickLookController extends ChangeNotifier {
  EvQuickLookTarget? _current;
  bool _closing = false;
  int _hostCount = 0;

  bool get isOpen => _current != null && !_closing;
  bool get isClosing => _closing;
  EvQuickLookTarget? get current => _current;

  void open(EvQuickLookTarget target) {
    _current = target;
    _closing = false;
    notifyListeners();
  }

  void close({bool immediate = false}) {
    if (_current == null) return;
    if (!immediate && _hostCount > 0) {
      if (_closing) return;
      _closing = true;
      notifyListeners();
      return;
    }
    _closing = false;
    _current = null;
    notifyListeners();
  }

  void _completeClose() {
    if (_current == null && !_closing) return;
    _closing = false;
    _current = null;
    notifyListeners();
  }
}

/// Global Space-bar QuickLook host wrapping app content inside [EvThemeScope] + [EvScope].
class EvQuickLookHost extends StatefulWidget {
  const EvQuickLookHost({
    super.key, required this.child, this.controller, this.isSuppressed,
    this.resolveFocusTarget, this.onOpenDetail, this.onPlayTarget,
  });

  final Widget child;
  final EvQuickLookController? controller;
  final bool Function()? isSuppressed;
  final EvQuickLookTarget? Function(BuildContext focusContext)? resolveFocusTarget;
  final ValueChanged<String>? onOpenDetail;
  final void Function(PlayTarget target, CardArtwork art, Rect? origin)? onPlayTarget;

  @override State<EvQuickLookHost> createState() => _EvQuickLookHostState();
}

class _EvQuickLookHostState extends State<EvQuickLookHost> with SingleTickerProviderStateMixin {
  final _versions = EvVersionPicker();
  late EvQuickLookController _controller;
  late bool _ownsController;
  late final AnimationController _anim;
  late final CurvedAnimation _fadeAnim, _scaleCurve;
  late final Animation<double> _scaleAnim;

  final GlobalKey _mediaKey = GlobalKey();
  final FocusNode _playFocusNode = FocusNode(debugLabel: 'ev_quicklook_play');
  EvScope? _scope;
  EmbyViewServices? _boundServices;
  QuickLookLogic? _logic;
  FocusNode? _restoreFocus;
  String? _activeCardId, _failedLogoKey;
  bool? _favoriteOverride;
  bool _videoActive = false;
  bool _closingAnimActive = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? EvQuickLookController();
    _controller._hostCount++;
    _controller.addListener(_onControllerChanged);
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
      reverseDuration: const Duration(milliseconds: 500),
    )..addStatusListener(_onAnimStatus);
    _fadeAnim = CurvedAnimation(
      parent: _anim,
      curve: const Interval(0.0, 0.5, curve: EvCurves.soft),
      reverseCurve: Interval(0.5, 1.0, curve: EvCurves.soft.flipped),
    );
    _scaleCurve = CurvedAnimation(
      parent: _anim,
      curve: EvCurves.spring,
      reverseCurve: EvCurves.out.flipped,
    );
    _scaleAnim = Tween<double>(begin: 0.6, end: 1.0).animate(_scaleCurve);
    _QuickLookKeyDispatcher.add(_handleKeyMessage);
  }

  void _onLogicChanged() {
    if (!mounted || !_controller.isOpen) return;
    final state = _logic?.state;
    final video = state?.previewVideo;
    if (video == null ||
        _videoActive ||
        state?.cardId != _controller.current?.card.id) {
      return;
    }
    final scope = _scope;
    if (scope == null) return;
    _videoActive = true;
    unawaited(scope.immersion.showMutedVideo(video, label: ''));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.maybeOf(context);
    final servicesChanged = !identical(scope?.services, _boundServices);
    _scope = scope;
    if (servicesChanged) {
      _boundServices = scope?.services;
      _logic?.removeListener(_onLogicChanged);
      _logic?.dispose();
      _logic = scope == null
          ? null
          : (QuickLookLogic(services: scope.services)..addListener(_onLogicChanged));
    }
    if (_controller.isOpen) {
      if (_activeCardId != _controller.current!.card.id) {
        _onTargetOpened(_controller.current!);
      } else if (servicesChanged) {
        if (_videoActive) {
          _videoActive = false;
          unawaited(_scope?.immersion.stopVideo());
        }
        _logic?.open(_controller.current!.card);
      }
    }
  }

  @override
  void didUpdateWidget(EvQuickLookHost old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    _controller.removeListener(_onControllerChanged);
    _controller._hostCount--;
    if (_ownsController) _controller.dispose();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? EvQuickLookController();
    _controller._hostCount++;
    _controller.addListener(_onControllerChanged);
    _onControllerChanged();
  }

  @override
  void dispose() {
    _QuickLookKeyDispatcher.remove(_handleKeyMessage);
    _controller.removeListener(_onControllerChanged);
    _controller._hostCount--;
    if (_ownsController) _controller.dispose();
    _anim.removeStatusListener(_onAnimStatus);
    _fadeAnim.dispose(); _scaleCurve.dispose(); _anim.dispose();
    _playFocusNode.dispose();
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    if (_videoActive) { _videoActive = false; unawaited(_scope?.immersion.stopVideo()); }
    super.dispose();
  }

  void _onAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _controller.isClosing) {
      _closingAnimActive = false;
      _controller._completeClose();
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final target = _controller.current;
    if (target == null) {
      _onTargetClosed();
    } else if (_controller.isClosing) {
      _onTargetClosing();
    } else {
      _onTargetOpened(target);
    }
    if (mounted) setState(() {});
  }

  void _onTargetOpened(EvQuickLookTarget target) {
    final prevId = _activeCardId, wasClosing = _closingAnimActive, card = target.card;
    _closingAnimActive = false;
    if (_videoActive && prevId != card.id) { _videoActive = false; unawaited(_scope?.immersion.stopVideo()); }
    _activeCardId = card.id; _failedLogoKey = null; _favoriteOverride = null;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _anim.value = 1.0;
    } else if (wasClosing && prevId == card.id && _anim.value > 0.0) {
      _anim.forward();
    } else {
      _anim.forward(from: 0.0);
    }
    _logic?.open(card);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controller.isOpen && _playFocusNode.canRequestFocus) {
        _playFocusNode.requestFocus();
      }
    });
  }

  void _onTargetClosing() {
    if (_closingAnimActive) return;
    _closingAnimActive = true;
    _logic?.clear();
    if (_videoActive) { _videoActive = false; unawaited(_scope?.immersion.stopVideo()); }
    if ((MediaQuery.maybeDisableAnimationsOf(context) ?? false) || _anim.value <= 0.0) {
      _anim.value = 0.0;
      _closingAnimActive = false;
      _controller._completeClose();
      return;
    }
    _anim.reverse();
  }

  void _onTargetClosed() {
    _closingAnimActive = false;
    _logic?.clear();
    _activeCardId = _failedLogoKey = null;
    _anim.stop();
    if (_videoActive) { _videoActive = false; unawaited(_scope?.immersion.stopVideo()); }
    final restore = _restoreFocus; _restoreFocus = null;
    if (restore != null && restore.canRequestFocus && restore.context != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controller.current == null && restore.canRequestFocus && restore.context != null) restore.requestFocus();
      });
    }
  }

  // ignore: deprecated_member_use
  bool _handleKeyMessage(KeyMessage message) {
    if (!mounted ||
        _versions.pending ||
        EvMenuChannel.instance.isRecordingShortcut ||
        widget.isSuppressed?.call() == true ||
        (_scope?.immersion.isPlayerActive ?? false)) {
      return false;
    }

    if (_controller.isOpen) {
      for (final e in message.events) {
        final k = e.logicalKey;
        final isClose =
            k == LogicalKeyboardKey.space ||
            k == LogicalKeyboardKey.escape ||
            k == LogicalKeyboardKey.goBack ||
            k == LogicalKeyboardKey.browserBack ||
            k == LogicalKeyboardKey.gameButtonB;
        if (isClose) {
          if (e is KeyDownEvent) _controller.close();
          return true;
        }
        final isEnter = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
        if (isEnter) {
          // Let focused action buttons inside QuickLook handle Enter themselves;
          // only fall back to playing when focus is not on an interactive button.
          final primary = FocusManager.instance.primaryFocus;
          if (primary == null || primary == FocusManager.instance.rootScope) {
            if (e is KeyDownEvent) _playCurrent();
            return true;
          }
        }
      }
      return false;
    }

    if (_controller.isClosing) {
      final hw = HardwareKeyboard.instance;
      for (final e in message.events) {
        final k = e.logicalKey;
        if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
          if (e is KeyDownEvent) _playCurrent();
          return true;
        }
        if (k == LogicalKeyboardKey.space) {
          if (_scope?.services.preferences.current.quickLook == false) return false;
          if (hw.isMetaPressed || hw.isControlPressed || hw.isAltPressed) return false;
          if (e is KeyDownEvent) _reopenDuringClose();
          return true;
        }
        if (k == LogicalKeyboardKey.escape) {
          return true;
        }
      }
      return false;
    }

    if (_scope?.services.preferences.current.quickLook == false) return false;
    final hw = HardwareKeyboard.instance;
    if (hw.isMetaPressed || hw.isControlPressed || hw.isAltPressed) return false;
    if (!message.events.any((e) => e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.space)) return false;

    final primary = FocusManager.instance.primaryFocus, focusCtx = primary?.context;
    // Text entry always wins over a hovered card.
    if (focusCtx != null && focusCtx.mounted && _isEditableText(focusCtx)) return false;
    final focusedTarget = focusCtx != null && focusCtx.mounted && _isInSubtree(focusCtx)
        ? widget.resolveFocusTarget?.call(focusCtx) ?? _resolveEvCard(focusCtx)
        : null;
    final target = focusedTarget ?? _resolveHoveredCard();
    if (target == null) return false;
    _restoreFocus = primary;
    _controller.open(target);
    return true;
  }

  void _reopenDuringClose() {
    final primary = FocusManager.instance.primaryFocus, focusCtx = primary?.context;
    EvQuickLookTarget? target;
    FocusNode? focusToRestore = _restoreFocus;
    if (focusCtx != null && focusCtx.mounted && _isInSubtree(focusCtx) && !_isEditableText(focusCtx)) {
      target = widget.resolveFocusTarget?.call(focusCtx) ?? _resolveEvCard(focusCtx);
      if (target != null) focusToRestore = primary;
    }
    if (target == null) {
      final restoreCtx = _restoreFocus?.context;
      if (restoreCtx != null && restoreCtx.mounted && _isInSubtree(restoreCtx) && !_isEditableText(restoreCtx)) {
        target = widget.resolveFocusTarget?.call(restoreCtx) ?? _resolveEvCard(restoreCtx);
      }
    }
    target ??= _resolveHoveredCard();
    target ??= _controller.current;
    if (target == null) return;
    _restoreFocus = focusToRestore;
    _controller.open(target);
  }

  EvQuickLookTarget? _resolveHoveredCard() {
    final hovered = EvCard.hoveredContext;
    return hovered != null && hovered.mounted && _isInSubtree(hovered)
        ? _resolveEvCard(hovered)
        : null;
  }

  bool _isInSubtree(BuildContext target) {
    if (identical(target, context)) return true;
    var found = false;
    target.visitAncestorElements((el) { if (!identical(el, context)) return true; found = true; return false; });
    return found;
  }

  static bool _isEditableText(BuildContext ctx) =>
      ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;

  EvQuickLookTarget? _resolveEvCard(BuildContext focusCtx) {
    MediaCard? card;
    ResumeCard? resume;
    BuildContext cardCtx = focusCtx;
    bool resolve(Widget widget) {
      if (widget is EvCard) {
        card = widget.card;
        resume = widget.resume;
      } else if (widget is EvQuickLookAnchor) {
        card = widget.card;
        resume = widget.resume;
      }
      return card != null;
    }
    if (!resolve(focusCtx.widget)) {
      focusCtx.visitAncestorElements((el) {
        if (resolve(el.widget)) { cardCtx = el; return false; }
        return !identical(el, context);
      });
    }
    if (card == null) return null;
    final ro = cardCtx.findRenderObject();
    return EvQuickLookTarget(
      card: card!, resume: resume,
      origin: ro is RenderBox && ro.hasSize ? (ro.localToGlobal(Offset.zero) & ro.size) : null,
    );
  }

  Rect? _mediaRect() {
    final ro = _mediaKey.currentContext?.findRenderObject();
    return ro is RenderBox && ro.hasSize ? (ro.localToGlobal(Offset.zero) & ro.size) : null;
  }

  Future<void> _playCurrent() async {
    final target = _controller.current;
    if (target == null) return;
    final origin = _mediaRect();
    final playTarget = await _versions.choose(context, _scope?.services, target.resume?.target ?? PlayTarget(itemId: target.card.id));
    if (!mounted || playTarget == null || _controller.current != target) return;
    _restoreFocus = null;
    _controller.close(immediate: true);
    if (widget.onPlayTarget != null) { widget.onPlayTarget!(playTarget, target.card.art, origin); }
    else { unawaited(EvPlayer.open(context, playTarget, origin: origin, art: target.card.art)); }
  }

  Future<void> _restartCurrent() async {
    final target = _controller.current;
    if (target == null) return;
    final origin = _mediaRect();
    final base = target.resume?.target;
    final playTarget = await _versions.choose(context, _scope?.services, PlayTarget(
      itemId: base?.itemId ?? target.card.id,
      startAt: Duration.zero,
      seriesId: base?.seriesId ?? target.card.seriesId,
      seasonId: base?.seasonId ?? target.card.seasonId,
      episodeNumber: base?.episodeNumber ?? target.card.episodeNumber,
    ));
    if (!mounted || playTarget == null || _controller.current != target) return;
    _restoreFocus = null;
    _controller.close(immediate: true);
    if (widget.onPlayTarget != null) { widget.onPlayTarget!(playTarget, target.card.art, origin); }
    else { unawaited(EvPlayer.open(context, playTarget, origin: origin, art: target.card.art)); }
  }

  void _openDetail() {
    final target = _controller.current;
    if (target == null) return;
    _restoreFocus = null;
    _controller.close(immediate: true);
    if (target.card.kind == MediaKind.collection && _scope?.shell.onOpenCollection != null) {
      _scope!.shell.onOpenCollection!(target.card.id);
      return;
    }
    (widget.onOpenDetail ?? _scope?.shell.onOpenDetail)?.call(target.card.id);
  }

  @override
  Widget build(BuildContext context) {
    final target = _controller.current;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        ExcludeFocus(
          excluding: target != null,
          child: widget.child,
        ),
        if (target != null)
          Positioned.fill(
            child: EvFocusFence(
              debugLabel: 'ev_quicklook_fence',
              autofocus: false,
              onDismiss: _controller.close,
              child: _logic == null
                  ? _buildOverlay(context, target, const QuickLookState())
                  : ListenableBuilder(
                      listenable: _logic!,
                      builder: (ctx, _) => _buildOverlay(ctx, target, _logic!.state),
                    ),
            ),
          ),
      ],
    );
  }

  Widget _buildOverlay(BuildContext context, EvQuickLookTarget target, QuickLookState state) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final matchesCard = state.cardId == target.card.id;
    final quality = matchesCard ? (state.quality ?? target.card.quality) : target.card.quality;
    final availability = matchesCard ? state.availability : null;
    final showSubtitles = state.hasSubtitles;

    return IgnorePointer(
      ignoring: _controller.isClosing,
      child: LayoutBuilder(builder: (_, c) {
        final vw = c.hasBoundedWidth && c.maxWidth > 0 ? c.maxWidth : s.size.width;
        final vh = c.hasBoundedHeight && c.maxHeight > 0 ? c.maxHeight : s.size.height;
        final winW = s.isBig ? vw * 0.62 : math.min(s.rem(56.0), vw * 0.80);
        final maxH = math.max(0.0, vh - s.rem(3.0));
        final align = _originAlignment(target.origin, vw, vh, winW, math.min(maxH, s.rem(44.0)));
        final radius = BorderRadius.circular(s.rem(1.5));

        return Stack(key: const Key('ev_quicklook_overlay'), fit: StackFit.expand, children: [
          FadeTransition(
            opacity: _fadeAnim,
            child: MouseRegion(
              opaque: true,
              child: GestureDetector(
                key: const Key('ev_quicklook_backdrop'), behavior: HitTestBehavior.opaque, onTap: _controller.close,
                child: ColoredBox(color: t.isPaper ? const Color.fromRGBO(250, 249, 245, 0.60) : const Color.fromRGBO(0, 0, 0, 0.40)),
              ),
            ),
          ),
          Center(child: FadeTransition(opacity: _fadeAnim, child: ScaleTransition(
            scale: _scaleAnim, alignment: align,
            child: Semantics(
              scopesRoute: true, explicitChildNodes: true, label: '空格一瞥：${target.card.title}',
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: winW, minWidth: winW, maxHeight: maxH),
                child: DecoratedBox(
                  key: const Key('ev_quicklook_window'),
                  decoration: BoxDecoration(
                    color: t.glassSolid, borderRadius: radius, border: Border.all(color: t.glassBorder),
                    boxShadow: [...t.glassShadow, BoxShadow(offset: Offset(0, s.rem(2.0)), blurRadius: s.rem(5.0), color: Color.fromRGBO(0, 0, 0, t.isPaper ? 0.16 : 0.50))],
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: SingleChildScrollView(child: Column(
                      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [_buildMedia(s, target.card), _buildBody(t, s, target, quality, availability, showSubtitles)],
                    )),
                  ),
                ),
              ),
            ),
          ))),
        ]);
      }),
    );
  }

  static Alignment _originAlignment(Rect? origin, double vw, double vh, double winW, double winH) {
    if (origin == null || origin.isEmpty || vw <= 0 || vh <= 0 || winW <= 0 || winH <= 0) {
      return Alignment.center;
    }
    if (!Rect.fromLTWH(0, 0, vw, vh).overlaps(origin)) {
      return Alignment.center;
    }
    return Alignment(
      ((origin.center.dx - (vw - winW) / 2) / winW * 2 - 1).clamp(-1.5, 1.5),
      ((origin.center.dy - (vh - winH) / 2) / winH * 2 - 1).clamp(-1.5, 1.5),
    );
  }

  Widget _buildMedia(EvScale s, MediaCard card) {
    final immersion = _scope?.immersion, logo = card.art.logo, stage = card.art.stage;
    final bgPlan = ArtworkPlan(
      layers: [for (final l in stage.layers) ArtworkLayer(source: l.source, fit: l.fit, blurred: l.blurred)],
      fallbackColor: stage.fallbackColor,
    );
    return AspectRatio(
      key: _mediaKey, aspectRatio: 2.2,
      child: ColoredBox(color: const Color(0xFF000000), child: Stack(fit: StackFit.expand, children: [
        EvArtwork(key: const Key('ev_quicklook_artwork'), plan: bgPlan, overrideFit: BoxFit.cover, showFallbackTitle: false),
        if (immersion != null)
          ListenableBuilder(listenable: immersion, builder: (ctx, _) {
            final show = _videoActive && immersion.isVideoVisible && immersion.videoSurfaceBuilder != null;
            return AnimatedOpacity(
              key: const Key('ev_quicklook_video'), opacity: show ? 1.0 : 0.0,
              duration: EvDurations.normal, curve: EvCurves.soft,
              child: show ? immersion.videoSurfaceBuilder!(ctx) : const SizedBox.shrink(),
            );
          }),
        const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.bottomCenter, end: Alignment(0.0, -0.2),
          colors: [Color.fromRGBO(0, 0, 0, 0.62), Color.fromRGBO(0, 0, 0, 0.0)],
        )))),
        const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.centerLeft, end: Alignment.center,
          colors: [Color.fromRGBO(0, 0, 0, 0.35), Color.fromRGBO(0, 0, 0, 0.0)],
        )))),
        Positioned(
          right: s.rem(1.0),
          top: s.rem(1.0),
          child: EvOnImage(
            child: EvIconButton(
              key: const Key('ev_quicklook_close_btn'),
              icon: EvIcons.x,
              tooltip: '关闭',
              semanticLabel: '关闭一瞥',
              size: s.rem(s.isBig ? 2.25 : 2.25),
              iconSize: s.rem(1.0),
              onImage: true,
              backgroundColor: const Color.fromRGBO(0, 0, 0, 0.38),
              foregroundColor: const Color(0xFFFFFFFF),
              onPressed: _controller.close,
            ),
          ),
        ),
        Positioned(left: s.rem(2.0), right: s.rem(4.0), bottom: s.rem(1.25), child: EvOnImage(child: Builder(builder: (ctx) {
          final onImg = EvTheme.of(ctx);
          Widget fallback() => Text(
            card.title, key: const Key('ev_quicklook_title'), maxLines: 2, overflow: TextOverflow.ellipsis,
            style: onImg.displayStyle(s.font(s.isBig ? 2.0 : 2.5), color: onImg.ink, height: 1.12).copyWith(
              fontWeight: FontWeight.w700, shadows: const [Shadow(offset: Offset(0, 2), blurRadius: 12, color: Color.fromRGBO(0, 0, 0, 0.5))],
            ),
          );
          if (logo == null || _failedLogoKey == logo.cacheKey) return fallback();
          return Align(alignment: Alignment.bottomLeft, child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: s.rem(s.isBig ? 3.5 : 4.5), maxWidth: s.rem(s.isBig ? 14.0 : 18.0)),
            child: Image(
              key: ValueKey<String>('ev_quicklook_logo_${logo.cacheKey}'), image: logo.image,
              fit: BoxFit.contain, alignment: Alignment.bottomLeft, gaplessPlayback: true, filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _failedLogoKey != logo.cacheKey) setState(() => _failedLogoKey = logo.cacheKey); });
                return fallback();
              },
            ),
          ));
        }))),
      ])),
    );
  }

  Widget _buildBody(EvTheme t, EvScale s, EvQuickLookTarget target, MediaQuality? quality, SubtitleAvailability? availability, bool showSubtitles) {
    final overview = target.card.overview?.trim() ?? '';
    final subPill = showSubtitles ? _buildSubtitlePill(t, s, availability) : null;
    final resLine = playback_rules.resumeCaption(target.resume);
    final isSeries = target.card.kind == MediaKind.series;

    return Padding(
      padding: EdgeInsets.fromLTRB(s.rem(2.0), s.rem(1.25), s.rem(2.0), s.rem(1.75)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildMetaLine(t, s, target, quality, subPill: subPill),
          if (overview.isNotEmpty) ...[
            SizedBox(height: s.rem(0.75)),
            Text(
              overview,
              key: const Key('ev_quicklook_overview'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: t.bodyStyle(s.isBig ? s.fontBody : s.font(1.0), color: t.ink2, height: 1.6),
            ),
          ],
          if (isSeries && resLine.isNotEmpty) ...[
            SizedBox(height: s.rem(0.625)),
            Text(
              resLine,
              key: const Key('ev_quicklook_resume_line'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t
                  .bodyStyle(s.fontBody, fontWeight: FontWeight.w600, color: t.ink2)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
          SizedBox(height: s.rem(1.125)),
          _buildActions(t, s, target),
        ],
      ),
    );
  }

  Widget _buildMetaLine(EvTheme t, EvScale s, EvQuickLookTarget target, MediaQuality? q, {Widget? subPill}) {
    final card = target.card;
    final ts = t.bodyStyle(s.isBig ? s.fontBody : s.font(1.0), fontWeight: FontWeight.w500, color: t.ink2);
    final bits = <Widget>[];
    void add(Widget w) { if (bits.isNotEmpty) bits.add(SizedBox(width: 1, height: s.rem(0.875), child: ColoredBox(color: t.fill3))); bits.add(w); }

    if (card.score != null && card.score! > 0) add(EvScoreBadge(score: card.score!));
    if (card.year != null) add(Text('${card.year}', style: ts));
    if (card.genres.isNotEmpty) add(Text(card.genres.take(2).join(' / '), style: ts));
    if ((card.kind == MediaKind.movie || card.kind == MediaKind.episode) && (card.duration ?? Duration.zero) > Duration.zero) {
      final m = math.max(1, card.duration!.inMinutes);
      add(Text(m < 60 ? '$m 分钟' : (m % 60 == 0 ? '${m ~/ 60} 小时' : '${m ~/ 60} 小时 ${m % 60} 分'), style: ts));
      if (card.kind == MediaKind.movie && playback_rules.hasResumeProgress(target.resume)) {
        final rem = playback_rules.resumeCaption(target.resume);
        if (rem.isNotEmpty) {
          add(Text(rem, key: const Key('ev_quicklook_movie_remaining'), style: t.bodyStyle(s.isBig ? s.fontBody : s.font(1.0), fontWeight: FontWeight.w600, color: t.ink)));
        }
      }
    } else if (card.kind == MediaKind.series && (card.childCount ?? 0) > 0) { add(Text('${card.childCount} 季', style: ts)); }
    else if (card.kind == MediaKind.collection && (card.childCount ?? 0) > 0) { add(Text('${card.childCount} 部', style: ts)); }
    if (card.rating?.trim().isNotEmpty ?? false) add(Text(card.rating!.trim(), style: ts));

    final specBadges = q != null ? mediaSpecBadges(q) : const <MediaSpecBadge>[];
    final onDark = !t.isPaper;

    return Wrap(
      key: const Key('ev_quicklook_meta'),
      spacing: s.rem(0.75),
      runSpacing: s.rem(0.5),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...bits,
        if (specBadges.isNotEmpty)
          EvSpecBadgeRow(
            key: const Key('ev_quicklook_spec_badges'),
            badges: specBadges,
            onDark: onDark,
            spacing: s.rem(0.5),
          ),
        ?subPill,
      ],
    );
  }

  Widget? _buildSubtitlePill(EvTheme t, EvScale s, SubtitleAvailability? av) {
    if (av == null || av.chinese == ChineseSubtitleState.unknown) return null;
    final src = (av.nasTrackCount ?? 0) > 0 ? 'NAS 外挂' : av.hasAiChinese == true ? 'AI 中字' : av.hasEmbeddedChinese == true ? '内嵌' : null;
    final (icon, label, bg, fg) = switch (av.chinese) {
      ChineseSubtitleState.complete => (EvIcons.check, src == null ? '中字已就绪' : '中字已就绪 · $src', t.isPaper ? const Color.fromRGBO(95, 115, 70, 0.14) : const Color.fromRGBO(79, 191, 127, 0.16), t.isPaper ? const Color(0xFF5F7346) : const Color(0xFF4FBF7F)),
      ChineseSubtitleState.partial => (EvIcons.cc, '部分中字 · 可补全', t.isPaper ? const Color.fromRGBO(181, 125, 47, 0.14) : const Color.fromRGBO(255, 181, 71, 0.16), t.isPaper ? const Color(0xFF9E6418) : const Color(0xFFFFC86B)),
      ChineseSubtitleState.canGenerate => (EvIcons.spark, '没有中字 · 可一键 AI 生成', t.isPaper ? const Color.fromRGBO(217, 119, 87, 0.14) : const Color.fromRGBO(178, 140, 255, 0.18), t.isPaper ? const Color(0xFFB5532F) : const Color(0xFFB9A0FF)),
      ChineseSubtitleState.unknown => (EvIcons.cc, '', t.fill2, t.ink2),
    };
    return _pill(key: const Key('ev_quicklook_sub_pill'), t: t, s: s, icon: icon, label: label, bg: bg, fg: fg);
  }

  Widget _pill({required Key key, required EvTheme t, required EvScale s, EvIconData? icon, required String label, required Color bg, required Color fg}) =>
      Container(
        key: key, height: s.rem(1.875), padding: EdgeInsets.symmetric(horizontal: s.rem(0.75)),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[EvIcon(icon, size: s.rem(1.0), color: fg), SizedBox(width: s.rem(0.375))],
          Text(label, style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w600, color: fg, height: 1.0)),
        ]),
      );

  Widget _buildActions(EvTheme t, EvScale s, EvQuickLookTarget target) {
    final hasResume = playback_rules.hasResumeProgress(target.resume);
    final playProgress = hasResume ? (EvCard.resumeProgress(target.resume) ?? 0.0) : 0.0;
    final resLine = playback_rules.resumeCaption(target.resume);
    final isFavorite = _favoriteOverride ?? (target.card.favorite == true);
    final supportsDownloads = _scope?.services.supportsDownloads ?? true;
    final downloads = supportsDownloads ? evCurrentDownloadsPort() : null;
    final dlTarget = target.resume?.target ?? PlayTarget(itemId: target.card.id);
    final showDownload =
        supportsDownloads && target.card.kind != MediaKind.collection;

    Widget buildRow() {
      final dlEntry = downloads?.statusFor(dlTarget.itemId);
      return EvMediaActions(
        key: const Key('ev_quicklook_actions'),
        playButtonKey: const Key('ev_quicklook_play_btn'),
        playFocusNode: _playFocusNode,
        progress: playProgress,
        playTooltip: resLine.isNotEmpty ? resLine : '播放',
        onPlay: _playCurrent,
        onRestart: _restartCurrent,
        onInfo: _openDetail,
        isFavorite: isFavorite,
        onToggleFavorite: (next) => setState(() => _favoriteOverride = next),
        showDownload: showDownload,
        downloadPhase: evDownloadPhaseFor(dlEntry),
        downloadProgress: dlEntry?.progress ?? 0.0,
        downloadSizeLabel: evDownloadSizeLabel(dlEntry),
        onStartDownload: downloads != null
            ? () => unawaited(_versions.download(context, _scope?.services, dlTarget, downloads.download))
            : _openDetail,
        onDownloadingTap: _scope?.shell.onOpenDownloads ?? _openDetail,
        onConfirmDeleteDownload: downloads != null
            ? () => unawaited(downloads.delete(dlTarget.itemId))
            : null,
        onImage: false,
      );
    }

    if (downloads == null) return buildRow();
    return ListenableBuilder(
      listenable: downloads,
      builder: (_, _) => buildRow(),
    );
  }
}

// ignore: deprecated_member_use
typedef _KeyMsgHandler = bool Function(KeyMessage message);

/// Global static dispatcher around [KeyEventManager.keyMessageHandler] so
/// overlapping [EvQuickLookHost] lifetimes never leak handlers or break chains.
class _QuickLookKeyDispatcher {
  static final List<_KeyMsgHandler> _handlers = [];
  // ignore: deprecated_member_use
  static KeyMessageHandler? _original;
  static bool _installed = false;

  static void add(_KeyMsgHandler handler) {
    if (_handlers.contains(handler)) return;
    if (!_installed) {
      // ignore: deprecated_member_use
      final m = ServicesBinding.instance.keyEventManager;
      // ignore: deprecated_member_use
      _original = m.keyMessageHandler; m.keyMessageHandler = _dispatch; _installed = true;
    }
    _handlers.add(handler);
  }

  static void remove(_KeyMsgHandler handler) {
    _handlers.remove(handler);
    if (_handlers.isNotEmpty || !_installed) return;
    // ignore: deprecated_member_use
    final m = ServicesBinding.instance.keyEventManager;
    // ignore: deprecated_member_use
    if (identical(m.keyMessageHandler, _dispatch)) m.keyMessageHandler = _original;
    _original = null; _installed = false;
  }

  // ignore: deprecated_member_use
  static bool _dispatch(KeyMessage message) {
    for (final h in _handlers.reversed.toList()) { if (h(message)) return true; }
    return _original?.call(message) ?? false;
  }
}
