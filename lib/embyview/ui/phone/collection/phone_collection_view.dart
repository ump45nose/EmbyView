import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/collection/collection_logic.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../shell/phone_shell.dart';
import 'phone_collection_mapping.dart';
import 'phone_collection_page.dart';

/// Stateful wiring view connecting [CollectionLogic] to [PhoneCollectionPage].
class PhoneCollectionView extends StatefulWidget {
  const PhoneCollectionView({
    super.key,
    required this.services,
    required this.collectionId,
    this.onBack,
    this.onOpenDetail,
    this.onPlayTarget,
    this.onSelectTab,
    this.downloadsLogic,
  });

  final EmbyViewServices services;
  final String collectionId;
  final VoidCallback? onBack;
  final ValueChanged<String>? onOpenDetail;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})?
      onPlayTarget;
  final ValueChanged<PhoneTab>? onSelectTab;
  final DownloadsLogic? downloadsLogic;

  @override
  State<PhoneCollectionView> createState() => _PhoneCollectionViewState();
}

class _PhoneCollectionViewState extends State<PhoneCollectionView> {
  late CollectionLogic _logic;
  final math.Random _random = math.Random();

  DownloadsLogic? get _downloads =>
      widget.downloadsLogic ?? DownloadsLogic.current;

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  void _initLogic() {
    _logic = CollectionLogic(
      services: widget.services,
      collectionId: widget.collectionId,
    );
    unawaited(_logic.load());
  }

  @override
  void didUpdateWidget(PhoneCollectionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId ||
        oldWidget.collectionId != widget.collectionId) {
      _logic.dispose();
      _initLogic();
    }
  }

  @override
  void dispose() {
    _logic.dispose();
    super.dispose();
  }

  void _playNext() {
    final target = _logic.primaryTarget(sequential: true);
    if (target == null) return;
    unawaited(
      widget.onPlayTarget?.call(
        target,
        art: _logic.state.next?.item.card.art,
      ),
    );
  }

  void _playShuffle() {
    final items = _logic.state.detail?.items ?? const <CollectionItem>[];
    if (items.isEmpty) return;
    final unwatched = items.where((item) => !item.isDone).toList();
    final pool = unwatched.isNotEmpty ? unwatched : items;
    final picked = pool[_random.nextInt(pool.length)];
    unawaited(
      widget.onPlayTarget?.call(
        _logic.itemTarget(picked),
        art: picked.card.art,
      ),
    );
  }

  void _playEntry(MediaCard card) {
    final items = _logic.state.detail?.items ?? const <CollectionItem>[];
    final match = items.where((item) => item.card.id == card.id).firstOrNull;
    if (match == null) return;
    unawaited(
      widget.onPlayTarget?.call(
        _logic.itemTarget(match),
        art: match.card.art,
      ),
    );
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
        final pageState = mapPhoneCollectionState(
          detail: s.detail,
          loading: s.loading,
          error: s.error,
          next: s.next,
          saving: s.saving,
          actionError: s.actionError,
          downloadBadge: downloads?.active.length ?? 0,
          devicePixelRatio: dpr,
        );
        return PhoneCollectionPage(
          state: pageState,
          onBack: widget.onBack,
          onShuffle: _playShuffle,
          onPlayNext: _playNext,
          onToggleAllPlayed: () => unawaited(_logic.toggleAllPlayed()),
          onTapEntry: (card) =>
              widget.onOpenDetail?.call(card.seriesId ?? card.id),
          onPlayEntry: _playEntry,
          onRetry: () => unawaited(_logic.load()),
          onSelectTab: widget.onSelectTab,
        );
      },
    );
  }
}
