import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/ui/components/ev_delete_mark.dart';
import 'package:moonfin/embyview/ui/components/ev_download_button.dart';
import 'package:moonfin/embyview/ui/components/ev_icon_button.dart';
import 'package:moonfin/embyview/ui/components/ev_play_button.dart';
import 'package:moonfin/embyview/ui/components/ev_toggle_icon_button.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';

/// Shared media action row (`.bb-actions`):
/// `▶` · `[↺ when progress > 0]` · `ⓘ` · `♥` · `[⬇ when showDownload]` ·
/// `[delete when the user may delete deleteCard]`
///
/// Arrow-left / arrow-right traverse sequentially across the buttons; pressing
/// arrow-left while focus is on `▶` delegates to [onLeftAtStart] (so the left
/// navigation rail can open in stage A2).
class EvMediaActions extends StatefulWidget {
  const EvMediaActions({
    super.key,
    this.progress = 0.0,
    this.playTooltip,
    this.onPlay,
    this.onRestart,
    this.onInfo,
    this.isFavorite = false,
    this.onToggleFavorite,
    this.showDownload = true,
    this.downloadPhase = EvDownloadPhase.idle,
    this.downloadProgress = 0.0,
    this.downloadSizeLabel,
    this.onStartDownload,
    this.onDownloadingTap,
    this.onConfirmDeleteDownload,
    this.deleteCard,
    this.onLeftAtStart,
    this.onImage,
    this.playFocusNode,
    this.playButtonKey,
  });

  final double progress;
  final String? playTooltip;
  final VoidCallback? onPlay;
  final VoidCallback? onRestart;
  final VoidCallback? onInfo;
  final bool isFavorite;
  final ValueChanged<bool>? onToggleFavorite;
  final bool showDownload;
  final EvDownloadPhase downloadPhase;
  final double downloadProgress;
  final String? downloadSizeLabel;
  final VoidCallback? onStartDownload;
  final VoidCallback? onDownloadingTap;
  final VoidCallback? onConfirmDeleteDownload;
  final MediaCard? deleteCard;
  final VoidCallback? onLeftAtStart;
  final bool? onImage;
  final FocusNode? playFocusNode;
  final Key? playButtonKey;

  @override
  State<EvMediaActions> createState() => _EvMediaActionsState();
}

class _EvMediaActionsState extends State<EvMediaActions> {
  FocusNode? _ownedPlayNode;
  final FocusNode _restartNode = FocusNode(debugLabel: 'ev_media_restart');
  final FocusNode _infoNode = FocusNode(debugLabel: 'ev_media_info');
  final FocusNode _favNode = FocusNode(debugLabel: 'ev_media_fav');
  final FocusNode _dlNode = FocusNode(debugLabel: 'ev_media_dl');

  FocusNode get _playNode =>
      widget.playFocusNode ?? (_ownedPlayNode ??= FocusNode(debugLabel: 'ev_media_play'));

  final FocusNode _deleteNode = FocusNode(debugLabel: 'ev_media_delete');

  bool get _hasProgress => widget.progress > 0;

  List<FocusNode> get _activeNodes => [
    _playNode,
    if (_hasProgress) _restartNode,
    _infoNode,
    _favNode,
    if (widget.showDownload) _dlNode,
    if (evCanDelete(context, widget.deleteCard)) _deleteNode,
  ];

  @override
  void didUpdateWidget(EvMediaActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playFocusNode == null && widget.playFocusNode != null) {
      _ownedPlayNode?.dispose();
      _ownedPlayNode = null;
    }
  }

  @override
  void dispose() {
    _ownedPlayNode?.dispose();
    _restartNode.dispose();
    _infoNode.dispose();
    _favNode.dispose();
    _dlNode.dispose();
    _deleteNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.arrowLeft && key != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    final nodes = _activeNodes;
    final idx = nodes.indexWhere((n) => n.hasFocus);
    if (idx < 0) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.arrowLeft) {
      if (idx == 0) {
        if (widget.onLeftAtStart != null) {
          widget.onLeftAtStart!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }
      nodes[idx - 1].requestFocus();
      return KeyEventResult.handled;
    }

    if (idx + 1 < nodes.length) {
      nodes[idx + 1].requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    final gap = s.rem(0.625);

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _handleKey,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          EvPlayButton(
            key: widget.playButtonKey,
            progress: widget.progress,
            tooltip: widget.playTooltip,
            focusNode: _playNode,
            onImage: widget.onImage,
            onPressed: widget.onPlay,
          ),
          if (_hasProgress) ...[
            SizedBox(width: gap),
            EvIconButton.restart(
              focusNode: _restartNode,
              onImage: widget.onImage,
              onPressed: widget.onRestart,
            ),
          ],
          SizedBox(width: gap),
          EvIconButton(
            icon: EvIcons.info,
            tooltip: '详情',
            focusNode: _infoNode,
            onImage: widget.onImage,
            onPressed: widget.onInfo,
          ),
          SizedBox(width: gap),
          EvToggleIconButton.favorite(
            value: widget.isFavorite,
            focusNode: _favNode,
            onImage: widget.onImage,
            onChanged: widget.onToggleFavorite,
          ),
          if (widget.showDownload) ...[
            SizedBox(width: gap),
            EvDownloadButton(
              phase: widget.downloadPhase,
              progress: widget.downloadProgress,
              sizeLabel: widget.downloadSizeLabel,
              focusNode: _dlNode,
              onImage: widget.onImage,
              onStartDownload: widget.onStartDownload,
              onDownloadingTap: widget.onDownloadingTap,
              onConfirmDelete: widget.onConfirmDeleteDownload,
            ),
          ],
          if (evCanDelete(context, widget.deleteCard)) ...[
            SizedBox(width: gap),
            EvDeleteMarkButton(card: widget.deleteCard!, focusNode: _deleteNode, onImage: widget.onImage),
          ],
        ],
      ),
    );
  }
}
