import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/person/person_logic.dart';
import '../shell/phone_shell.dart';
import 'phone_person_mapping.dart';
import 'phone_person_page.dart';

/// Stateful wiring view connecting [PersonLogic] to [PhonePersonPage].
class PhonePersonView extends StatefulWidget {
  const PhonePersonView({
    super.key,
    required this.services,
    required this.personId,
    this.name,
    this.roleHint,
    this.sourceItem,
    this.onBack,
    this.onOpenDetail,
    this.onOpenCollection,
    this.onSelectTab,
    this.downloadsLogic,
  });

  final EmbyViewServices services;
  final String personId;
  final String? name;
  final String? roleHint;
  final MediaCard? sourceItem;
  final VoidCallback? onBack;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<String>? onOpenCollection;
  final ValueChanged<PhoneTab>? onSelectTab;
  final DownloadsLogic? downloadsLogic;

  @override
  State<PhonePersonView> createState() => _PhonePersonViewState();
}

class _PhonePersonViewState extends State<PhonePersonView> {
  late PersonLogic _logic;

  DownloadsLogic? get _downloads =>
      widget.downloadsLogic ?? DownloadsLogic.current;

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  void _initLogic() {
    _logic = PersonLogic(
      services: widget.services,
      personId: widget.personId,
      name: widget.name,
      roleHint: widget.roleHint,
      sourceItem: widget.sourceItem,
    );
    unawaited(_logic.load());
  }

  @override
  void didUpdateWidget(PhonePersonView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId ||
        oldWidget.personId != widget.personId) {
      _logic.dispose();
      _initLogic();
    }
  }

  @override
  void dispose() {
    _logic.dispose();
    super.dispose();
  }

  void _toggleSort() {
    final next = _logic.state.sort == PersonSort.year
        ? PersonSort.score
        : PersonSort.year;
    _logic.setSort(next);
  }

  void _openWork(MediaCard card) {
    if (card.kind == MediaKind.collection) {
      widget.onOpenCollection?.call(card.id);
    } else {
      widget.onOpenDetail?.call(card.seriesId ?? card.id);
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
        final pageState = mapPhonePersonState(
          person: s.person,
          loading: s.loading,
          error: s.error,
          filter: s.filter,
          sortByScore: s.sort == PersonSort.score,
          filteredWorks: s.works,
          fallbackName: widget.name,
          downloadBadge: downloads?.active.length ?? 0,
          devicePixelRatio: dpr,
        );
        return PhonePersonPage(
          state: pageState,
          onBack: widget.onBack,
          onSelectRole: _logic.setFilter,
          onToggleSort: _toggleSort,
          onTapWork: _openWork,
          onRetry: () => unawaited(_logic.load()),
          onSelectTab: widget.onSelectTab,
        );
      },
    );
  }
}
