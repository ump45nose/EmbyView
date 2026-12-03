import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

/// TV pause info card mirroring `.pv-dim` + `.pv-pause` in `tv.html` (unmounts when hidden).
class EvTvPauseOverlay extends StatelessWidget {
  const EvTvPauseOverlay({super.key, required this.controller, this.art});
  final EvTvPlayerController controller;
  final CardArtwork? art;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([controller.pauseCardVisible, controller.learningModalActive]),
      builder: (_, _) {
        if (controller.learningModalActive.value) return const SizedBox.shrink();
        final visible = controller.pauseCardVisible.value;
        return IgnorePointer(
        child: EvTvVisibilityFade(
          visible: visible, duration: EvDurations.normal, curve: EvCurves.soft,
          child: ValueListenableBuilder<PlaybackSnapshot>(
            valueListenable: controller.snapshot,
            builder: (_, snap, _) {
              final item = snap.item, logo = art?.logo ?? item?.art.logo;
              final isEp = item?.kind == MediaKind.episode || (item?.episodeNumber ?? snap.target.episodeNumber) != null;
              final fallback = isEp && (item?.seriesName?.trim().isNotEmpty == true)
                  ? item!.seriesName!.trim()
                  : (item?.title.trim().isNotEmpty == true ? item!.title.trim() : snap.target.itemId);
              final heading = _heading(item, snap.target, hasLogo: logo != null);
              final overview = item?.overview?.trim() ?? '';
              final totalMs = snap.duration?.inMilliseconds ?? item?.duration?.inMilliseconds ?? 0;
              final remText = totalMs > 0
                  ? evFormatPauseRemainingLine(Duration(milliseconds: math.max(0, totalMs - snap.position.inMilliseconds)), controller.clock())
                  : '';

              return RepaintBoundary(
                child: Stack(key: const Key('ev_tv_player_pause_overlay'), fit: StackFit.expand, children: [
                  const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.50)),
                  Positioned(
                    left: scale.dp(108), bottom: scale.dp(280), width: scale.dp(880),
                    child: Column(key: const Key('ev_tv_player_pause_card'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('已暂停', key: const Key('ev_tv_player_pause_kicker'),
                        style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w700, color: const Color(0xFFF3B48F)).copyWith(letterSpacing: scale.dp(2.4))),
                      SizedBox(height: scale.dp(14)),
                      if (logo != null) ...[
                        EvTvLogoOrTitle(logo: logo, title: fallback, maxWidthDu: 440, maxHeightDu: 78, paperShadow: false,
                          titleStyle: theme.displayStyle(scale.displayFont(46), color: const Color(0xFFFFFFFF), height: 1.12)),
                        SizedBox(height: scale.dp(18)),
                      ],
                      if (heading.isNotEmpty)
                        Text(heading, key: const Key('ev_tv_player_pause_heading'), maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: theme.displayStyle(scale.displayFont(40), color: const Color(0xFFFFFFFF), height: 1.15)),
                      if (overview.isNotEmpty) ...[
                        SizedBox(height: scale.dp(15)),
                        Text(overview, key: const Key('ev_tv_player_pause_overview'), maxLines: 3, overflow: TextOverflow.ellipsis,
                          style: theme.bodyStyle(scale.bodyFont(24), color: const Color.fromRGBO(255, 255, 255, 0.80), height: 1.6)),
                      ],
                      if (remText.isNotEmpty) ...[
                        SizedBox(height: scale.dp(15)),
                        Text(remText, key: const Key('ev_tv_player_pause_remaining'),
                          style: theme.bodyStyle(scale.auxFont(21), color: const Color.fromRGBO(255, 255, 255, 0.62))),
                      ],
                    ]),
                  ),
                ]),
              );
            },
          ),
        ),
      );
      },
    );
  }

  static String _heading(MediaCard? item, PlayTarget target, {required bool hasLogo}) {
    final epNum = item?.episodeNumber ?? target.episodeNumber;
    if (item?.kind == MediaKind.episode || epNum != null) {
      final sNum = item?.seasonNumber;
      final prefix = [if (sNum != null && sNum > 0) '第 $sNum 季', if (epNum != null && epNum > 0) '第 $epNum 集'].join('');
      final raw = item?.title.trim() ?? '';
      final distinct = raw.isNotEmpty && !evIsGenericEpisodeTitle(raw, episodeNumber: epNum);
      if (prefix.isNotEmpty) return distinct ? '$prefix · $raw' : prefix;
      return evFormatPauseEpisodeTitle(item, target) ?? raw;
    }
    return hasLogo ? '' : (item?.title.trim() ?? target.itemId);
  }
}
