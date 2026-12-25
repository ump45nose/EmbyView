import 'package:flutter/material.dart' show Dialog, showDialog;
import 'package:flutter/widgets.dart';

import '../../contracts/downloads.dart';
import '../../contracts/media.dart';
import '../../contracts/services.dart';
import '../../logic/detail/detail_logic.dart';
import '../../logic/shared/version_choice.dart';
import '../kit.dart';
import 'ev_version_popover.dart';

/// One pending choice per view, including the initial lookup for a single episode.
class EvVersionPicker {
  bool _pending = false;
  bool get pending => _pending;

  Future<PlayTarget?> choose(
    BuildContext context,
    EmbyViewServices? services,
    PlayTarget target, {
    bool download = false,
    DetailLogic? page,
  }) async {
    if (services == null) return target;
    if (_pending) return null;
    _pending = true;
    final route = ModalRoute.of(context);
    bool current() => context.mounted && (route?.isCurrent ?? true);
    try {
      final result = await chooseVersion(
        services: services,
        target: target,
        page: page,
        ask: (versions, active) async {
          if (!current()) return null;
          final sizeClass = EvScaleScope.of(context);
          final picked = await showDialog<MediaVersion>(
            context: context,
            builder: (ctx) => EvScaleScope(
              sizeClass: sizeClass,
              child: _VersionDialog(
                versions: versions,
                active: active,
                download: download,
              ),
            ),
          );
          return current() ? picked : null;
        },
      );
      return current() ? result : null;
    } on Exception {
      if (context.mounted && current()) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
            backgroundColor: EvTheme.of(ctx).glassSolid,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                '暂时无法读取版本，请重试。',
                style: EvTheme.of(ctx).bodyStyle(16),
              ),
            ),
          ),
        );
      }
      return null;
    } finally {
      _pending = false;
    }
  }

  Future<void> download(
    BuildContext context,
    EmbyViewServices? services,
    PlayTarget target,
    Future<DownloadResult> Function(PlayTarget) start, {
    DetailLogic? page,
  }) async {
    final selected = await choose(
      context,
      services,
      target,
      download: true,
      page: page,
    );
    if (selected != null && context.mounted) await start(selected);
  }
}

class _VersionDialog extends StatelessWidget {
  const _VersionDialog({
    required this.versions,
    required this.active,
    required this.download,
  });
  final List<MediaVersion> versions;
  final MediaVersion active;
  final bool download;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context), t = EvTheme.of(context);
    return Dialog(
      alignment: s.isPhone ? Alignment.bottomCenter : Alignment.center,
      insetPadding: EdgeInsets.all(s.rem(0.75)),
      backgroundColor: t.glassSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(s.rem(1.125)),
      ),
      child: SizedBox(
        width: s.rem(34),
        child: Padding(
          padding: EdgeInsets.all(s.rem(0.5)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  left: s.rem(0.75),
                  bottom: s.rem(0.25),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        download ? '选择下载版本' : '选择播放版本',
                        style: t.bodyStyle(
                          s.font(1.125),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    EvButton.ghost(
                      label: '取消',
                      small: true,
                      glass: false,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final version in versions)
                        EvVersionRow(
                          key: Key('ev_version_row_${version.id}'),
                          version: version,
                          autofocus: version.id == active.id,
                          selected: version.id == active.id,
                          warnHighBitrate: false,
                          onTap: () => Navigator.pop(context, version),
                        ),
                    ],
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
