import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

/// Top title block & technical specification capsule mirroring `.pv-top` / `.pv-cap`.
class EvTvPlayerTopBar extends StatelessWidget {
  const EvTvPlayerTopBar({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return RepaintBoundary(
      child: ValueListenableBuilder<PlaybackSnapshot>(
        valueListenable: controller.metaSnapshot,
        builder: (_, snap, _) {
          final item = snap.item;
          final isEp = item?.kind == MediaKind.episode || (item?.episodeNumber ?? snap.target.episodeNumber) != null;
          final mainTitle = isEp && (item?.seriesName?.trim().isNotEmpty == true)
              ? item!.seriesName!.trim()
              : (item?.title.trim().isNotEmpty == true ? item!.title.trim() : snap.target.itemId);
          final meta = _meta(item, snap.target);
          final tech = evTvPlayerTechCapsuleText(snap);
          final dotColor = (snap.audioOutput.failure != null || snap.phase == PlaybackPhase.failed)
              ? evTvErrorColor(theme)
              : (snap.audioOutput.pendingDeviceId != null || snap.phase == PlaybackPhase.buffering)
                  ? evTvWarnColor(theme) : evTvOkColor(theme);

          return Row(
            key: const Key('ev_tv_player_top_bar'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(mainTitle, key: const Key('ev_tv_player_title'), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: theme.displayStyle(scale.displayFont(32), color: const Color(0xFFFFFFFF), height: 1.1)),
                    if (meta.primary.isNotEmpty || meta.secondary.isNotEmpty) ...[
                      SizedBox(height: scale.dp(6)),
                      Text.rich(
                        TextSpan(children: [
                          if (meta.primary.isNotEmpty) TextSpan(text: meta.primary, style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF))),
                          if (meta.primary.isNotEmpty && meta.secondary.isNotEmpty) const TextSpan(text: '　'),
                          if (meta.secondary.isNotEmpty) TextSpan(text: meta.secondary, style: theme.bodyStyle(scale.bodyFont(22), color: const Color.fromRGBO(255, 255, 255, 0.78))),
                        ]),
                        key: const Key('ev_tv_player_subtitle_meta'), maxLines: 1, overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (tech.isNotEmpty) ...[
                SizedBox(width: scale.dp(24)),
                EvTvGlass(
                  key: const Key('ev_tv_player_tech_capsule'),
                  borderRadius: BorderRadius.circular(999),
                  padding: EdgeInsets.only(left: scale.dp(16), right: scale.dp(22)),
                  child: SizedBox(
                    height: scale.dp(52),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      EvIcon(EvIcons.info, size: scale.dp(23), color: const Color.fromRGBO(255, 255, 255, 0.70), forcePaper: false),
                      SizedBox(width: scale.dp(11)),
                      Container(width: scale.dp(9), height: scale.dp(9), decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor)),
                      SizedBox(width: scale.dp(11)),
                      Text(tech, key: const Key('ev_tv_player_tech_capsule_text'), maxLines: 1, softWrap: false,
                        style: theme.bodyStyle(scale.auxFont(20), color: const Color.fromRGBO(255, 255, 255, 0.90))),
                    ]),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  static ({String primary, String secondary}) _meta(MediaCard? item, PlayTarget target) {
    final epNum = item?.episodeNumber ?? target.episodeNumber;
    if (item?.kind == MediaKind.episode || epNum != null) {
      final sNum = item?.seasonNumber;
      final parts = [if (sNum != null && sNum > 0) '第 $sNum 季', if (epNum != null && epNum > 0) '第 $epNum 集'];
      final raw = item?.title.trim() ?? '';
      return (
        primary: parts.isNotEmpty ? parts.join(' · ') : evPlayerEpisodeMeta(item, target).primary,
        secondary: epNum != null && evIsGenericEpisodeTitle(raw, episodeNumber: epNum) ? '' : raw,
      );
    }
    return evPlayerEpisodeMeta(item, target);
  }
}
