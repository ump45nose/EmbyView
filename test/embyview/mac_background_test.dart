import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/mac_background.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';

class _Session extends Mock implements PlaybackSession {}

class _Downloads extends ChangeNotifier implements DownloadsLogic {
  @override
  List<PhoneDownloadedEntry> active = [];

  void setStatuses(Iterable<PhoneDownloadStatus> statuses) {
    active = [
      for (final status in statuses)
        PhoneDownloadedEntry(
          itemId: status.name,
          title: status.name,
          category: DownloadCategory.movie,
          status: status,
          bytes: 0,
        ),
    ];
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const window = MethodChannel('window_manager');
  const menu = MethodChannel(EvMenuChannel.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> events;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    events = [];
    messenger.setMockMethodCallHandler(window, (call) async {
      events.add(call.method);
      return null;
    });
    messenger.setMockMethodCallHandler(menu, (call) async {
      events.add('${call.method} ${call.arguments}');
      return null;
    });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(window, null);
    messenger.setMockMethodCallHandler(menu, null);
  });

  test('Mac 关窗前先暂停播放，再隐藏，已暂停和没有播放时只隐藏', () async {
    final session = _Session();
    for (final phase in [PlaybackPhase.playing, PlaybackPhase.paused]) {
      when(() => session.snapshot).thenReturn(
        PlaybackSnapshot(
          generation: 1,
          target: const PlayTarget(itemId: 'film'),
          phase: phase,
        ),
      );
      when(() => session.pause()).thenAnswer((_) async {
        events.add('pause');
      });
      expect(await handleMacWindowClose(session), true);
    }
    expect(await handleMacWindowClose(null), true);
    expect(events, ['pause', 'hide', 'hide', 'hide']);
    verifyNever(() => session.close());
  });
  test('其他桌面平台沿用原有关闭流程', () async {
    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(await handleMacWindowClose(null), false);
    }
    expect(events, isEmpty);
  });

  test('只向菜单发送排队和下载中的数量变化，解绑时清零', () {
    final downloads = _Downloads();
    final unbind = bindMacDownloads(downloads);
    downloads.setStatuses(PhoneDownloadStatus.values);
    downloads.setStatuses(PhoneDownloadStatus.values);
    downloads.setStatuses([PhoneDownloadStatus.downloading]);
    unbind();
    downloads.setStatuses([PhoneDownloadStatus.queued]);
    downloads.dispose();
    expect(events, [
      'updateActiveDownloads 0',
      'updateActiveDownloads 2',
      'updateActiveDownloads 1',
      'updateActiveDownloads 0',
    ]);
  });
}
