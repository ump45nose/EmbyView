import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/search/search_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/search/ev_search_top_match.dart';

/// Instant search page aligned with `.spec/mockups/proto.js` (`vSearch`) and `proto.css`.
class EvSearchPage extends StatefulWidget {
  const EvSearchPage({
    super.key,
    this.logic,
    this.initialQuery,
    this.zoneId,
    this.onOpenItem,
    this.onOpenPalette,
    this.onPlayTarget,
  });

  final SearchLogic? logic;
  final String? initialQuery, zoneId;
  final ValueChanged<String>? onOpenItem;
  final VoidCallback? onOpenPalette;
  final void Function(PlayTarget target, CardArtwork art, Rect? origin)? onPlayTarget;

  @override
  State<EvSearchPage> createState() => _EvSearchPageState();
}

class _EvSearchPageState extends State<EvSearchPage> {
  late final _controller = TextEditingController(text: widget.initialQuery ?? '');
  final _inputFocus = FocusNode(debugLabel: 'ev_search_input');
  final _micFocus = FocusNode(debugLabel: 'ev_search_mic');
  final _scrollController = ScrollController();
  final Map<String, FocusNode> _resultFocusNodes = <String, FocusNode>{};

  EvScope? _scope;
  EmbyViewServices? _boundServices;
  String? _boundSessionId;
  SearchLogic? _logic;
  bool _ownsLogic = false;
  VoiceInput? _boundVoice;
  StreamSubscription<VoiceSnapshot>? _voiceSub;
  late TextEditingValue _lastInput = _controller.value;
  bool get _isComposing => _controller.value.composing.isValid && !_controller.value.composing.isCollapsed;
  int _playSeq = 0;
  bool _inputFocused = false;
  bool _didRequestInitialFocus = false;
  bool _voiceListening = false;
  String _initials = '';

  bool _isQueryMode(SearchState state) =>
      _controller.text.trim().isNotEmpty || _initials.isNotEmpty || state.activeQuery.isNotEmpty;

  FocusNode _focusNodeFor(String key) => _resultFocusNodes.putIfAbsent(
    key,
    () => FocusNode(debugLabel: 'ev_search_item_$key'),
  );

  void _disposeResultFocusNodes() {
    for (final node in _resultFocusNodes.values) {
      node.dispose();
    }
    _resultFocusNodes.clear();
  }

  SearchLogic _createLogic(EmbyViewServices services) =>
      SearchLogic(services: services, zoneId: widget.zoneId, supplementPeople: false);

  void _bindLogic(EmbyViewServices services, {required bool reset}) {
    if (_ownsLogic) {
      _logic?.dispose();
    }
    if (widget.logic != null && !reset) {
      _logic = widget.logic;
      _ownsLogic = false;
    } else {
      _logic = _createLogic(services);
      _ownsLogic = true;
    }
  }

  void _restorePreservedScrollAndFocus(SearchState state, {required bool isBig}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (state.scrollOffset > 0 && _scrollController.hasClients) {
        final max = _scrollController.position.maxScrollExtent;
        _scrollController.jumpTo(state.scrollOffset.clamp(0.0, max));
      }
      final focusKey = state.focusedItemKey;
      if (focusKey != null) {
        final target = _resultFocusNodes[focusKey];
        if (target != null && target.canRequestFocus) {
          target.requestFocus();
          return;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final retry = _resultFocusNodes[focusKey];
          if (retry != null && retry.canRequestFocus) {
            retry.requestFocus();
          } else if (isBig) {
            _micFocus.requestFocus();
          } else {
            _inputFocus.requestFocus();
          }
        });
        return;
      }
      if (isBig) {
        _micFocus.requestFocus();
      } else {
        _inputFocus.requestFocus();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _lastInput = _controller.value;
    _controller.addListener(_onInputValue);
    _inputFocus.addListener(_onInputFocus);
    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context), first = _scope == null;
    final switched = _boundSessionId != scope.services.sessionId || !identical(_boundServices, scope.services);
    final isBig = EvScale.of(context).isBig;
    _scope = scope;
    _boundSessionId = scope.services.sessionId;
    _boundServices = scope.services;
    _bindVoice(scope.services.voice);
    if (first) {
      _bindLogic(scope.services, reset: false);
      _syncStageAndChrome(scope);
      final preserved = _logic!.state;
      if (preserved.hasPreservedSession) {
        final restoredText = preserved.query.isNotEmpty
            ? preserved.query
            : (preserved.initials.isNotEmpty ? '' : preserved.activeQuery);
        if (_controller.text != restoredText) {
          _controller.value = TextEditingValue(
            text: restoredText,
            selection: TextSelection.collapsed(offset: restoredText.length),
          );
          _lastInput = _controller.value;
        }
        _initials = preserved.initials;
        if (!_didRequestInitialFocus) {
          _didRequestInitialFocus = true;
          _restorePreservedScrollAndFocus(preserved, isBig: isBig);
        }
        return;
      }
      if (!_didRequestInitialFocus) {
        _didRequestInitialFocus = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (isBig) {
            _micFocus.requestFocus();
          } else {
            _inputFocus.requestFocus();
          }
        });
      }
      final q = _controller.text.trim();
      if (_isComposing) return;
      if (q.isNotEmpty) {
        unawaited(_logic!.searchNow(q, recordHistory: true));
      } else {
        unawaited(_logic!.loadLanding());
      }
    } else if (switched) {
      _playSeq++;
      _initials = '';
      _bindLogic(scope.services, reset: true);
      _controller.clear();
      _lastInput = _controller.value;
      _syncStageAndChrome(scope);
      unawaited(_logic!.loadLanding());
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(EvSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.logic, widget.logic) && widget.logic != null) {
      if (_ownsLogic) _logic?.dispose();
      _logic = widget.logic;
      _ownsLogic = false;
      return;
    }
    if (oldWidget.zoneId == widget.zoneId || _boundServices == null) return;
    _playSeq++;
    _bindLogic(_boundServices!, reset: true);
    final q = _controller.text.trim();
    if (_isComposing) return;
    if (q.isNotEmpty) {
      unawaited(_logic!.searchNow(q, recordHistory: true));
    } else {
      unawaited(_logic!.loadLanding());
    }
  }

  @override
  void dispose() {
    _cancelVoiceIfActive();
    unawaited(_voiceSub?.cancel());
    if (_ownsLogic) _logic?.dispose();
    _disposeResultFocusNodes();
    _inputFocus..removeListener(_onInputFocus)..dispose();
    _micFocus.dispose();
    _scrollController..removeListener(_onScroll)..dispose();
    _controller..removeListener(_onInputValue)..dispose();
    super.dispose();
  }

  void _bindVoice(VoiceInput? voice) {
    if (identical(_boundVoice, voice)) return;
    _cancelVoiceIfActive(_boundVoice);
    unawaited(_voiceSub?.cancel());
    _voiceSub = null;
    _boundVoice = voice;
    if (voice != null) {
      _voiceSub = voice.changes.listen(_onVoiceSnapshot);
    }
  }

  void _cancelVoiceIfActive([VoiceInput? target]) {
    final v = target ?? _boundVoice;
    if (v != null &&
        (v.snapshot.phase == VoicePhase.listening ||
            v.snapshot.phase == VoicePhase.finishing)) {
      unawaited(v.cancel());
    }
    _voiceListening = false;
  }

  void _onVoiceSnapshot(VoiceSnapshot snap) {
    if (!mounted) return;
    final listening =
        snap.phase == VoicePhase.listening || snap.phase == VoicePhase.finishing;
    if (_voiceListening != listening) {
      setState(() => _voiceListening = listening);
    }
    final spoken = (snap.finalText ?? snap.partialText).trim();
    if (spoken.isNotEmpty &&
        (snap.phase == VoicePhase.listening ||
            snap.phase == VoicePhase.completed)) {
      _initials = '';
      _controller.value = TextEditingValue(
        text: spoken,
        selection: TextSelection.collapsed(offset: spoken.length),
      );
      _lastInput = _controller.value;
      if (snap.phase == VoicePhase.completed) {
        _submitNow(spoken);
      } else {
        _onQueryChanged(spoken);
      }
    }
  }

  void _toggleVoice() {
    final voice = _boundVoice;
    if (voice == null) return;
    if (_voiceListening) {
      unawaited(voice.stop());
    } else {
      unawaited(voice.start());
    }
  }

  void _onInputFocus() { if (mounted && _inputFocused != _inputFocus.hasFocus) setState(() => _inputFocused = _inputFocus.hasFocus); }
  void _onScroll() {
    if (_scrollController.hasClients) {
      final offset = _scrollController.offset;
      _scope?.shell.setScrollOffset(offset);
      _logic?.saveScrollOffset(offset);
    }
  }

  void _syncStageAndChrome(EvScope scope) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    scope.immersion.onCardHoverEnd();
    scope.stage..setMode(EvStageMode.ambient)..setScrollProgress(0.4)..setVeilLifted(false)..setAmbientColor(null);
    scope.shell..updateChrome(clearTitlePlate: true, rightActions: const [], hideTabs: false, hideAvatar: false)..setScrollOffset(0.0);
  });

  // EditableText.onChanged does not fire when only the composing range changes.
  void _onInputValue() {
    final previous = _lastInput;
    _lastInput = _controller.value;
    if (previous.text == _lastInput.text && previous.composing != _lastInput.composing) {
      _onQueryChanged(_lastInput.text);
    }
  }

  void _onQueryChanged(String value) {
    _playSeq++;
    if (_initials.isNotEmpty) setState(() => _initials = '');
    _logic?.updateInput(value, composing: _isComposing);
  }

  void _submitNow([String? overrideTerm]) {
    if (_isComposing) return;
    final term = (overrideTerm ?? _controller.text).trim();
    if (term.isEmpty) { _clearQuery(); return; }
    _playSeq++;
    if (_initials.isNotEmpty) setState(() => _initials = '');
    if (_logic?.state.composing == true) _logic?.updateInput(term, composing: false);
    unawaited(_logic?.submit(term));
  }

  void _pickRecentTerm(String term) {
    _initials = '';
    _controller.value = TextEditingValue(text: term, selection: TextSelection.collapsed(offset: term.length));
    _lastInput = _controller.value;
    _submitNow(term);
  }

  void _appendInitial(String letter) {
    _playSeq++;
    if (_controller.text.isNotEmpty) {
      _controller.clear();
      _lastInput = _controller.value;
    }
    if (_initials.length >= 8) return;
    final next = '$_initials$letter';
    setState(() => _initials = next);
    _logic?.setInitials(next);
    unawaited(_logic?.searchNow(next));
  }

  void _backspaceInitial() {
    if (_initials.isEmpty) return;
    _playSeq++;
    final next = _initials.substring(0, _initials.length - 1);
    setState(() => _initials = next);
    if (next.isEmpty) {
      _logic?.updateInput('', composing: false);
    } else {
      _logic?.setInitials(next);
      unawaited(_logic?.searchNow(next));
    }
  }

  void _clearQuery() {
    _playSeq++;
    _controller.clear();
    _lastInput = _controller.value;
    if (_initials.isNotEmpty) setState(() => _initials = '');
    _logic?.updateInput('', composing: false);
    if (EvScale.of(context).isBig) {
      _micFocus.requestFocus();
    } else {
      _inputFocus.requestFocus();
    }
  }

  void _openCard(MediaCard card, {String? focusKey}) {
    _logic?.saveFocusedItem(focusKey ?? 'card:${card.id}');
    if (_scrollController.hasClients) {
      _logic?.saveScrollOffset(_scrollController.offset);
    }
    unawaited(_logic?.selectResult());
    _playSeq++;
    _logic?.cancelPlay();
    if (card.kind == MediaKind.collection) {
      final openCol = EvScope.maybeOf(context)?.shell.onOpenCollection;
      if (openCol != null) {
        openCol(card.id);
        return;
      }
    }
    if (widget.onOpenItem != null) { widget.onOpenItem!(card.id); }
    else { EvScope.of(context).shell.openCard(card); }
  }
  void _playTarget(PlayTarget target, CardArtwork art, {Rect? origin}) => widget.onPlayTarget != null
      ? widget.onPlayTarget!(target, art, origin) : unawaited(EvPlayer.open(context, target, origin: origin, art: art));
  void _playCard(MediaCard card) {
    unawaited(_logic?.selectResult());
    _playTarget(PlayTarget(itemId: card.id), card.art);
  }

  Future<void> _playBestMatch(MediaCard card, {Rect? origin}) async {
    final logic = _logic;
    if (logic == null) return;
    final seq = ++_playSeq;
    await logic.prepareBestMatch(card);
    if (!mounted || !identical(logic, _logic) || seq != _playSeq) return;
    final target = logic.takePlayTarget();
    if (target != null) _playTarget(target, card.art, origin: origin);
  }

  @override
  Widget build(BuildContext context) {
    final logic = _logic!;
    return EvGutterScope.quiet(
      child: ListenableBuilder(
        listenable: logic,
        builder: (context, _) {
          final t = EvTheme.of(context), s = EvScale.of(context);
          final state = logic.state;
          return ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              key: const Key('ev_search_scroller'), controller: _scrollController, padding: EdgeInsets.only(top: s.rem(7.0), bottom: s.rem(6.0)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: EdgeInsets.symmetric(horizontal: s.gutter), child: _buildSearchField(t, s)),
                if (s.isBig)
                  Padding(padding: EdgeInsets.symmetric(horizontal: s.gutter), child: _buildInitialsKeyboard(t, s)),
                _isQueryMode(state) ? _buildResults(t, s, state) : _buildLanding(t, s, state),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchField(EvTheme t, EvScale s) {
    final hasText = _controller.text.isNotEmpty || _initials.isNotEmpty;
    final showKbdHint = !s.isBig && !s.isPhone;
    return Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: s.rem(46.0)), child: GestureDetector(
      behavior: HitTestBehavior.opaque, onTap: _inputFocus.requestFocus,
      child: EvGlass(
        key: const Key('ev_search_field'), borderRadius: BorderRadius.circular(999),
        borderColor: _inputFocused ? t.focusColor : null, padding: EdgeInsets.symmetric(horizontal: s.rem(1.5)),
        child: SizedBox(height: s.rem(4.25), child: Row(children: [
          EvIcon(EvIcons.search, size: s.rem(1.5), color: t.ink.withValues(alpha: 0.65)),
          SizedBox(width: s.rem(1.0)),
          Expanded(child: Stack(alignment: Alignment.centerLeft, children: [
            if (_controller.text.isEmpty) IgnorePointer(child: Text('电影、剧集、番剧、演员', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: t.bodyStyle(s.font(1.5), fontWeight: FontWeight.w500, color: t.ink3))),
            Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: (_, event) => evHandleTextFieldDirectionalKey(
                _inputFocus,
                event,
                value: _controller.value,
              ),
              child: EditableText(
                key: const Key('ev_search_input'), controller: _controller, focusNode: _inputFocus, autofocus: !s.isBig,
                maxLines: 1, textInputAction: TextInputAction.search, onChanged: _onQueryChanged, onSubmitted: (_) => _submitNow(),
                style: t.bodyStyle(s.font(1.5), fontWeight: FontWeight.w500, color: t.ink),
                cursorColor: t.isPaper ? t.brand : t.ink, backgroundCursorColor: t.ink4,
                selectionColor: (t.isPaper ? t.brand : t.accent).withValues(alpha: 0.28),
              ),
            ),
          ])),
          if (hasText) ...[
            SizedBox(width: s.rem(0.5)),
            _EvSearchAction(key: const Key('ev_search_clear'), label: '清除搜索', onTap: _clearQuery, builder: (_, hi, _, _) =>
              AnimatedContainer(duration: EvDurations.fast, curve: EvCurves.soft, width: s.rem(2.0), height: s.rem(2.0),
                decoration: BoxDecoration(shape: BoxShape.circle, color: hi ? t.fill2 : const Color(0x00000000)),
                alignment: Alignment.center, child: EvIcon(EvIcons.x, size: s.rem(1.0), color: hi ? t.ink : t.ink2))),
          ],
          if (showKbdHint) ...[
            SizedBox(width: s.rem(0.75)),
            _EvSearchAction(key: const Key('ev_search_palette_kbd'), label: '命令面板', onTap: widget.onOpenPalette, builder: (_, hi, _, _) =>
              AnimatedContainer(duration: EvDurations.fast, curve: EvCurves.soft, padding: EdgeInsets.symmetric(horizontal: s.rem(0.5), vertical: s.rem(0.2)),
                decoration: BoxDecoration(color: hi ? t.fill2 : const Color(0x00000000), borderRadius: BorderRadius.circular(s.rem(0.375)), border: Border.all(color: hi ? t.ink3 : t.fill3)),
                child: Text('⌘ K 命令', maxLines: 1, softWrap: false, style: t.bodyStyle(s.font(0.8125), color: hi ? t.ink : t.ink3)))),
          ],
          if (s.isBig) ...[
            SizedBox(width: s.rem(0.75)),
            _EvSearchAction(
              key: const Key('ev_search_mic'),
              focusNode: _micFocus,
              label: _voiceListening ? '停止语音搜索' : '语音搜索',
              onTap: _toggleVoice,
              builder: (_, hi, focused, pressed) {
                final active = focused || _voiceListening;
                final bg = active
                    ? (t.isPaper ? const Color(0xFF141413) : const Color(0xFFF5F5F7))
                    : (hi ? t.fill3 : t.fill2);
                final fg = active
                    ? (t.isPaper ? const Color(0xFFFAF9F5) : const Color(0xFF0B0B0D))
                    : t.ink;
                final ringColor = t.isPaper
                    ? const Color.fromRGBO(20, 20, 19, 0.16)
                    : const Color.fromRGBO(255, 255, 255, 0.30);
                return AnimatedScale(
                  scale: pressed ? 0.95 : (focused ? 1.08 : 1.0),
                  duration: EvDurations.normal,
                  curve: EvCurves.spring,
                  child: AnimatedContainer(
                    duration: EvDurations.fast,
                    curve: EvCurves.soft,
                    width: s.rem(2.5),
                    height: s.rem(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: bg,
                      boxShadow: focused
                          ? [BoxShadow(color: ringColor, spreadRadius: s.rem(0.25))]
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: EvIcon(EvIcons.mic, size: s.rem(1.125), color: fg),
                  ),
                );
              },
            ),
          ],
        ])),
      ),
    )));
  }

  Widget _buildInitialsKeyboard(EvTheme t, EvScale s) {
    const row1 = 'ABCDEFGHIJKLMN';
    const row2 = 'OPQRSTUVWXYZ';
    final gap = s.rem(0.25);
    Widget buildKey(String letter) => Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gap / 2),
        child: _EvSearchAction(
          key: Key('ev_search_key_$letter'),
          label: letter,
          onTap: () => _appendInitial(letter),
          builder: (_, hi, focused, pressed) => AnimatedScale(
            scale: pressed ? 0.94 : 1.0,
            duration: EvDurations.fast,
            curve: EvCurves.spring,
            child: AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.soft,
              height: s.rem(2.25),
              decoration: BoxDecoration(
                color: (hi || focused) ? t.indBg : const Color(0x00000000),
                borderRadius: BorderRadius.circular(s.rem(0.625)),
              ),
              alignment: Alignment.center,
              child: Text(
                letter,
                maxLines: 1,
                softWrap: false,
                style: t.bodyStyle(
                  s.font(0.875),
                  fontWeight: FontWeight.w600,
                  color: (hi || focused) ? t.indFg : t.ink2,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Center(
      child: ConstrainedBox(
        key: const Key('ev_search_soft_keyboard'),
        constraints: BoxConstraints(maxWidth: s.rem(48.0)),
        child: Padding(
          padding: EdgeInsets.only(top: s.rem(1.0)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: s.rem(1.5)),
                child: Center(
                  child: Text(
                    _initials,
                    key: const Key('ev_search_initials_display'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyStyle(
                      s.font(1.25),
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ).copyWith(letterSpacing: s.rem(0.4)),
                  ),
                ),
              ),
              SizedBox(height: gap),
              Row(children: [for (var i = 0; i < row1.length; i++) buildKey(row1[i])]),
              SizedBox(height: gap),
              Row(
                children: [
                  for (var i = 0; i < row2.length; i++) buildKey(row2[i]),
                  Expanded(
                    flex: 2,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: gap / 2),
                      child: _EvSearchAction(
                        key: const Key('ev_search_key_bksp'),
                        label: '删一个',
                        onTap: _backspaceInitial,
                        builder: (_, hi, focused, pressed) => AnimatedScale(
                          scale: pressed ? 0.94 : 1.0,
                          duration: EvDurations.fast,
                          curve: EvCurves.spring,
                          child: AnimatedContainer(
                            duration: EvDurations.fast,
                            curve: EvCurves.soft,
                            height: s.rem(2.25),
                            decoration: BoxDecoration(
                              color: (hi || focused) ? t.indBg : const Color(0x00000000),
                              borderRadius: BorderRadius.circular(s.rem(0.625)),
                            ),
                            alignment: Alignment.center,
                            child: CustomPaint(
                              size: Size.square(s.rem(1.25)),
                              painter: _EvBackspaceIconPainter(
                                color: (hi || focused) ? t.indFg : t.ink2,
                              ),
                            ),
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

  /// Display cap only; the stored history keeps every term.
  static const _maxRecentChips = 6;

  Widget _buildLanding(EvTheme t, EvScale s, SearchState state) {
    if (state.loadingLanding && state.landing == null) return Padding(padding: EdgeInsets.only(top: s.rem(3.0)), child: const EvShelf(title: '', loading: true));
    if (state.landingError != null && state.landing == null) return _buildMessage(t, s, title: state.landingError!, subtitle: '检查服务器连接后重试', actionLabel: '重试', onAction: () => unawaited(_logic?.loadLanding()));
    final landing = state.landing;
    if (landing == null) return const SizedBox.shrink();
    return Column(key: const Key('ev_search_landing'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (landing.recentTerms.isNotEmpty)
        Padding(padding: EdgeInsets.fromLTRB(s.gutter, s.rem(1.5), s.gutter, s.rem(2.5)), child: Wrap(
          key: const Key('ev_search_recent_terms'), alignment: WrapAlignment.center, spacing: s.rem(0.5), runSpacing: s.rem(0.5),
          children: [for (final (i, term) in landing.recentTerms.take(_maxRecentChips).indexed) _buildRecentChip(t, s, i, term)],
        ))
      else SizedBox(height: s.rem(2.5)),
      for (final sh in landing.shelves.where((sh) => sh.items.isNotEmpty))
        EvShelf(key: ValueKey<String>('ev_search_landing_shelf_${sh.id}'), title: sh.title,
          items: sh.items, onCardTap: _openCard, onCardPlay: _playCard),
    ]);
  }

  Widget _buildRecentChip(EvTheme t, EvScale s, int i, String term) => _EvSearchAction(
    key: Key('ev_search_recent_$i'), label: term, onTap: () => _pickRecentTerm(term),
    builder: (_, hi, focused, pressed) => AnimatedScale(scale: pressed ? 0.95 : 1.0, duration: EvDurations.normal, curve: EvCurves.spring,
      child: AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.soft, height: s.rem(2.375), padding: EdgeInsets.symmetric(horizontal: s.rem(1.0625)),
        decoration: BoxDecoration(color: hi ? t.fill2 : (t.isPaper ? const Color(0xFFFFFFFF) : t.fill),
          borderRadius: BorderRadius.circular(999), border: Border.all(color: focused ? t.focusColor : t.line, width: focused ? 1.5 : 1.0)),
        child: Center(
          widthFactor: 1.0,
          child: Text(term, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
            style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: hi ? t.ink : t.ink2)),
        ),
      )),
  );

  Widget _buildResults(EvTheme t, EvScale s, SearchState state) {
    if (state.searching && state.results == null) return Padding(padding: EdgeInsets.only(top: s.rem(2.5)), child: const EvShelf(title: '', loading: true));
    if (state.searchError != null && state.results == null) return _buildMessage(t, s, title: state.searchError!, subtitle: '请稍后重试', actionLabel: '重试', onAction: () => unawaited(_logic?.searchNow(state.activeQuery)));
    final res = state.results;
    if (res == null) return const SizedBox.shrink();
    final groups = res.groups.where((g) => g.items.isNotEmpty).toList();
    if (res.bestMatch == null && groups.isEmpty) {
      return _buildMessage(t, s, key: const Key('ev_search_empty'), title: '没有找到“${state.activeQuery}”', subtitle: '换个片名、原名或演员试试');
    }
    return Padding(
      key: const Key('ev_search_results'), padding: EdgeInsets.symmetric(horizontal: s.gutter),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (res.bestMatch != null) ...[
          _heading(t, s, '最佳匹配'),
          EvSearchTopMatch(
            card: res.bestMatch!,
            query: state.activeQuery,
            detailFocusNode: _focusNodeFor('best_match:${res.bestMatch!.id}'),
            playing: state.playingCardId == res.bestMatch!.id,
            playError: state.playError,
            onPlay: (origin) => unawaited(_playBestMatch(res.bestMatch!, origin: origin)),
            onOpenDetail: () => _openCard(res.bestMatch!, focusKey: 'best_match:${res.bestMatch!.id}'),
          ),
        ],
        for (final g in groups) ...[
          _heading(t, s, g.name),
          _buildGroupGrid(s, g),
          if (g.items.length < g.total && g.nextOffset != null)
            Padding(padding: EdgeInsets.only(top: s.rem(1.5)), child: Align(alignment: Alignment.centerLeft, child: EvButton.ghost(
              key: Key('ev_search_more_${g.libraryId}'), small: true, glass: true,
              label: state.loadingMore ? '正在加载…' : '加载更多', onPressed: state.loadingMore ? null : () => unawaited(_logic?.loadMore(g.nextOffset!)),
            ))),
        ],
      ]),
    );
  }

  Widget _heading(EvTheme t, EvScale s, String title) => Padding(
    padding: EdgeInsets.only(top: s.rem(2.5), bottom: s.rem(1.0)),
    child: Text(title, style: t.shelfStyle(s.font(1.5))),
  );

  Widget _buildGroupGrid(EvScale s, SearchGroup group) {
    final gap = s.cardGap;
    final runGap = s.isBig ? s.rem(1.25) : s.rem(1.75);
    final minW = s.isBig ? s.wallMinTileWidth : s.rem(10.5);
    return LayoutBuilder(key: Key('ev_search_group_${group.libraryId}'), builder: (_, c) {
      final avail = c.maxWidth > 0 ? c.maxWidth : s.size.width - s.gutter * 2;
      final cols = math.max(1, ((avail + gap) / (minW + gap)).floor());
      final cardW = math.max(1.0, (avail - (cols - 1) * gap) / cols);
      return Wrap(spacing: gap, runSpacing: runGap, children: [
        for (final card in group.items)
          EvCard(
            key: ValueKey<String>('ev_search_card_${group.libraryId}_${card.id}'),
            focusNode: _focusNodeFor('card:${group.libraryId}:${card.id}'),
            card: card,
            style: card.kind == MediaKind.collection ? EvCardStyle.collection : EvCardStyle.poster,
            width: cardW, posterHeight: cardW * 1.5, alwaysShowLabel: true,
            onTap: () => _openCard(card, focusKey: 'card:${group.libraryId}:${card.id}'),
            onPlay: () => _playCard(card),
          ),
      ]);
    });
  }

  Widget _buildMessage(EvTheme t, EvScale s, {Key? key, required String title, required String subtitle, String? actionLabel, VoidCallback? onAction}) =>
      Padding(key: key, padding: EdgeInsets.symmetric(horizontal: s.gutter, vertical: s.rem(5.0)), child: Column(mainAxisSize: MainAxisSize.min, children: [
        EvIcon(EvIcons.illEmpty, size: s.rem(9.0), color: t.ink2),
        SizedBox(height: s.rem(1.25)),
        Text(title, textAlign: TextAlign.center, style: t.displayStyle(s.font(1.625), color: t.ink)),
        SizedBox(height: s.rem(0.5)),
        Text(subtitle, textAlign: TextAlign.center, style: t.bodyStyle(s.font(1.0), color: t.ink3)),
        if (actionLabel != null && onAction != null) ...[SizedBox(height: s.rem(1.5)), EvButton.ghost(small: true, glass: true, label: actionLabel, onPressed: onAction)],
      ]));
}

class _EvSearchAction extends StatefulWidget {
  const _EvSearchAction({super.key, this.focusNode, required this.label, required this.onTap, required this.builder});
  final FocusNode? focusNode;
  final String label; final VoidCallback? onTap;
  final Widget Function(BuildContext context, bool highlighted, bool focused, bool pressed) builder;
  @override State<_EvSearchAction> createState() => _EvSearchActionState();
}

class _EvSearchActionState extends State<_EvSearchAction> {
  bool _hovered = false, _focused = false, _pressed = false;
  bool get _enabled => widget.onTap != null;
  @override
  Widget build(BuildContext context) => Semantics(button: true, enabled: _enabled, focused: _focused, label: widget.label,
    child: Focus(focusNode: widget.focusNode, canRequestFocus: _enabled, onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (_, e) { if (!_enabled || !evIsActivateKey(e)) return KeyEventResult.ignored; widget.onTap!(); return KeyEventResult.handled; },
      child: MouseRegion(cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true), onExit: (_) => setState(() { _hovered = false; _pressed = false; }),
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap,
          onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
          child: widget.builder(context, _enabled && (_hovered || _focused), _focused, _pressed)))));
}

class _EvBackspaceIconPainter extends CustomPainter {
  const _EvBackspaceIconPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75 * ((sx + sy) / 2)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final outline = Path()
      ..moveTo(9 * sx, 5.5 * sy)
      ..lineTo(20 * sx, 5.5 * sy)
      ..lineTo(20 * sx, 18.5 * sy)
      ..lineTo(9 * sx, 18.5 * sy)
      ..lineTo(3.5 * sx, 12 * sy)
      ..close();
    canvas.drawPath(outline, paint);
    canvas.drawLine(Offset(11.6 * sx, 9.6 * sy), Offset(16.4 * sx, 14.4 * sy), paint);
    canvas.drawLine(Offset(16.4 * sx, 9.6 * sy), Offset(11.6 * sx, 14.4 * sy), paint);
  }

  @override
  bool shouldRepaint(_EvBackspaceIconPainter oldDelegate) => oldDelegate.color != color;
}
