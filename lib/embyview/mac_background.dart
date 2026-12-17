import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

import '../util/platform_detection.dart';
import 'contracts/playback.dart';
import 'logic/downloads/downloads_logic.dart';
import 'ui/shell/ev_menu_channel.dart';

Future<bool> handleMacWindowClose(PlaybackSession? session) async {
  if (!PlatformDetection.isMacOS) return false;
  final phase = session?.snapshot.phase;
  if (phase == PlaybackPhase.playing || phase == PlaybackPhase.buffering) {
    try {
      await session!.pause();
    } catch (_) {
      // 播放器可能已在关窗期间结束，仍要隐藏窗口。
    }
  }
  await windowManager.hide();
  return true;
}

/// 退出确认在原生主线程同步执行，提前把当前账号的下载数交给它。
VoidCallback bindMacDownloads(DownloadsLogic downloads) {
  int? lastCount;
  void update(int count) {
    if (count == lastCount) return;
    lastCount = count;
    unawaited(EvMenuChannel.instance.syncActiveDownloads(count));
  }

  void changed() => update(
    downloads.active
        .where(
          (entry) =>
              entry.status == PhoneDownloadStatus.queued ||
              entry.status == PhoneDownloadStatus.downloading,
        )
        .length,
  );

  downloads.addListener(changed);
  changed();
  return () {
    downloads.removeListener(changed);
    update(0);
  };
}
