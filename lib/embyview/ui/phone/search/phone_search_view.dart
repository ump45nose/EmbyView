import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/search/search_logic.dart';
import 'phone_search_mapping.dart';
import 'phone_search_page.dart';

/// Stateful wiring view connecting [SearchLogic] to [PhoneSearchPage].
class PhoneSearchView extends StatefulWidget {
  const PhoneSearchView({
    super.key,
    required this.services,
    this.logic,
    this.controller,
    this.zoneId,
    this.initialQuery,
    this.onOpenDetail,
    this.onOpenCollection,
    this.onOpenPerson,
    this.onOpenWallQuery,
    this.onPlayTarget,
    this.onBack,
    this.downloadsLogic,
  });

  final EmbyViewServices services;
  final SearchLogic? logic;
  final TextEditingController? controller;
  final String? zoneId;
  final String? initialQuery;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<String>? onOpenCollection;
  final void Function(String personId, {String? name, String? roleHint})?
      onOpenPerson;
  final void Function(WallQuery query, String title, String iconKey, String unit)?
      onOpenWallQuery;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})?
      onPlayTarget;
  final VoidCallback? onBack;
  final DownloadsLogic? downloadsLogic;

  @override
  State<PhoneSearchView> createState() => _PhoneSearchViewState();
}

class _PhoneSearchViewState extends State<PhoneSearchView> {
  late SearchLogic _logic;
  late TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();
  String _lastText = '';
  bool _lastComposing = false;
  bool _syncingController = false;

  bool get _ownsLogic => widget.logic == null;
  bool get _ownsController => widget.controller == null;

  DownloadsLogic? get _downloads =>
      widget.downloadsLogic ?? DownloadsLogic.current;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? TextEditingController();
    _lastText = _controller.text;
    _lastComposing = _controller.value.composing.isValid &&
        !_controller.value.composing.isCollapsed;
    _controller.addListener(_onControllerChanged);
    _initLogic();
  }

  void _initLogic() {
    if (widget.logic != null) {
      _logic = widget.logic!;
      if (_logic.state.landing == null &&
          !_logic.state.loadingLanding &&
          _logic.state.query.trim().isEmpty) {
        unawaited(Future<void>.microtask(_logic.loadLanding));
      }
      return;
    }
    _logic = SearchLogic(
      services: widget.services,
      zoneId: widget.zoneId,
      includeGenres: true,
    );
    unawaited(_logic.loadLanding());
    final initial = widget.initialQuery?.trim() ?? '';
    if (initial.isNotEmpty) {
      _syncControllerText(initial);
      unawaited(_logic.searchNow(initial, recordHistory: true));
    }
  }

  @override
  void didUpdateWidget(PhoneSearchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _controller.removeListener(_onControllerChanged);
      if (oldWidget.controller == null) {
        _controller.dispose();
      }
      _controller = widget.controller ?? TextEditingController();
      _lastText = _controller.text;
      _lastComposing = _controller.value.composing.isValid &&
          !_controller.value.composing.isCollapsed;
      _controller.addListener(_onControllerChanged);
    }
    if (oldWidget.logic != widget.logic) {
      if (oldWidget.logic == null) {
        _logic.dispose();
      }
      _initLogic();
    } else if (_ownsLogic &&
        (oldWidget.services.sessionId != widget.services.sessionId ||
            oldWidget.zoneId != widget.zoneId)) {
      _logic.dispose();
      _syncControllerText('');
      _initLogic();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    _focusNode.dispose();
    if (_ownsLogic) {
      _logic.dispose();
    }
    super.dispose();
  }

  void _syncControllerText(String value) {
    _syncingController = true;
    _lastText = value;
    _lastComposing = false;
    _controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _syncingController = false;
  }

  /// 组字区里只有字母数字：英文联想词，或还没选字的拼音（两者在文本上分不出来）。
  /// 只做临时预览查询，不提交、不记历史、不动组字区与焦点。
  static bool _asciiComposing(TextEditingValue v) =>
      v.composing.isValid &&
      !v.composing.isCollapsed &&
      RegExp(r'^[A-Za-z0-9]+$').hasMatch(v.composing.textInside(v.text));

  void _onControllerChanged() {
    if (_syncingController) return;
    final val = _controller.value;
    final text = val.text;
    final composing = val.composing.isValid && !val.composing.isCollapsed;
    if (text == _lastText && composing == _lastComposing) return;
    _lastText = text;
    _lastComposing = composing;
    _logic.updateInput(
      text,
      composing: composing,
      previewWhileComposing: _asciiComposing(val),
    );
  }

  void _onSubmitted(String value) {
    final val = _controller.value;
    final composing = val.composing.isValid && !val.composing.isCollapsed;
    if (composing) return;
    unawaited(_logic.submit(value));
  }

  void _onClear() {
    _syncControllerText('');
    _logic.updateInput('');
  }

  void _onTapRecent(String term) {
    _focusNode.unfocus();
    _syncControllerText(term);
    unawaited(_logic.submit(term));
  }

  void _onTapGenre(PhoneSearchGenreTile tile) {
    _focusNode.unfocus();
    if (tile.more != null && widget.onOpenWallQuery != null) {
      widget.onOpenWallQuery!(tile.more!, tile.name, 'grid', '部');
      return;
    }
    _syncControllerText(tile.name);
    unawaited(_logic.submit(tile.name));
  }

  void _onTapPerson(PhoneSearchPersonResult person) {
    _logic.beginPreviewNavigation();
    _focusNode.unfocus();
    unawaited(_logic.selectResult());
    widget.onOpenPerson?.call(
      person.id,
      name: person.name,
      roleHint: person.subtitle.isEmpty ? null : person.subtitle,
    );
  }

  void _onTapMedia(MediaCard card) {
    _logic.beginPreviewNavigation();
    _focusNode.unfocus();
    unawaited(_logic.selectResult());
    if (card.kind == MediaKind.collection) {
      widget.onOpenCollection?.call(card.id);
    } else {
      widget.onOpenDetail?.call(card.seriesId ?? card.id);
    }
  }

  Future<void> _onPlayBestMatch(MediaCard card) async {
    _logic.beginPreviewNavigation();
    _focusNode.unfocus();
    await _logic.prepareBestMatch(card);
    if (!mounted) return;
    final target = _logic.takePlayTarget();
    if (target != null) {
      await widget.onPlayTarget?.call(target, art: card.art);
    }
  }

  void _onLoadMore() {
    final results = _logic.state.results;
    if (results == null) return;
    final offset = results.nextOffset ??
        results.groups
            .where((g) => g.nextOffset != null)
            .firstOrNull
            ?.nextOffset;
    if (offset != null) {
      unawaited(_logic.loadMore(offset));
    }
  }

  void _onRetry() {
    final s = _logic.state;
    if (s.query.trim().isEmpty) {
      unawaited(_logic.loadLanding());
    } else {
      unawaited(_logic.searchNow(s.query));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final downloads = _downloads;
    final listenable = downloads == null
        ? _logic
        : Listenable.merge([_logic, downloads]);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final s = _logic.state;
        final pageState = mapPhoneSearchState(
          query: s.query,
          activeQuery: s.activeQuery,
          resultQuery: s.resultQuery,
          composing: s.composing,
          landing: s.landing,
          results: s.results,
          people: s.people,
          loadingLanding: s.loadingLanding,
          searching: s.searching,
          loadingMore: s.loadingMore,
          landingError: s.landingError,
          searchError: s.searchError,
          playingCardId: s.playingCardId,
          playError: s.playError,
          resultIsPreview: s.resultIsPreview,
          downloadBadge: downloads?.active.length ?? 0,
          devicePixelRatio: dpr,
        );
        return PhoneSearchPage(
          state: pageState,
          controller: _controller,
          focusNode: _focusNode,
          onSubmitted: _onSubmitted,
          onClearQuery: _onClear,
          onVoiceSearch: () => _focusNode.requestFocus(),
          onTapRecent: _onTapRecent,
          onTapGenre: _onTapGenre,
          onTapPerson: _onTapPerson,
          onTapMedia: _onTapMedia,
          onPlayBestMatch: (card) => unawaited(_onPlayBestMatch(card)),
          onLoadMore: _onLoadMore,
          onRetry: _onRetry,
          onBack: widget.onBack,
        );
      },
    );
  }
}
