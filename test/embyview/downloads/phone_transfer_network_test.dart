import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:moonfin/embyview/downloads/phone_foreground.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/downloads/download_source.dart';
import 'package:moonfin/embyview/downloads/phone_transfer_hook.dart';
import 'package:moonfin/embyview/downloads/segmented_transfer.dart';
import 'package:moonfin/embyview/subtitles/store/media_directory_paths.dart';
import 'package:moonfin/embyview/subtitles/subtitle_service.dart';
import 'package:playback_core/playback_core.dart';

class _Resolver extends Mock implements PhoneDownloadSourceResolver {}

class _Subtitles extends Mock implements AccountSubtitles {}

void main() {
  late Directory root;
  late PhoneTransferHook hook;
  late HttpServer server;
  var rejectedProbes = 0;
  late StreamResolutionResult address;
  final item = AggregatedItem(
    id: 'ep',
    serverId: 's',
    rawData: const {'Type': 'Movie'},
  );

  setUp(() async {
    root = await Directory.current.createTemp('.phone-policy-');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    rejectedProbes = 0;
    server.listen((request) async {
      if (rejectedProbes > 0) {
        rejectedProbes--;
        request.response.statusCode = 403;
        await request.response.close();
        return;
      }
      request.response.statusCode = 206;
      request.response.headers.set('content-range', 'bytes 0-0/12');
      request.response.add([0]);
      await request.response.close();
    });
    address = StreamResolutionResult(
      streamUrl: 'http://127.0.0.1:${server.port}/media',
      mediaSourceId: 'source',
      playMethod: StreamPlayMethod.directPlay,
    );
  });
  tearDown(() async {
    hook.dispose();
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  Future<PhoneTransferPlan> prepare(SegmentedTransfer transfer) async {
    final resolver = _Resolver(), subtitles = _Subtitles();
    when(
      () => resolver.resolve(any(), mediaSourceId: any(named: 'mediaSourceId')),
    ).thenAnswer((_) async => address);
    when(() => subtitles.library).thenThrow(folderUnavailable);
    hook = PhoneTransferHook(
      resolver: resolver,
      subtitles: subtitles,
      isAnime: (_) => false,
      segmentedTransfer: transfer,
    );
    return (await hook.prepare(item, null))!;
  }

  test('expired size probe renews once using the resolved version', () async {
    rejectedProbes = 1;
    final plan = await prepare(SegmentedTransfer());
    expect(plan.total, 12);
    verify(() => hook.resolver.resolve(item.rawData, mediaSourceId: 'source'))
        .called(1);
  });

  test('a second 403 stops the size probe and reports the cause', () async {
    rejectedProbes = 3;
    await expectLater(
      prepare(SegmentedTransfer()),
      throwsA(
        isA<EmbyViewFailure>().having((e) => e.httpStatus, 'status', 403),
      ),
    );
    expect(rejectedProbes, 1);
  });

  test(
    'reconnect cannot enqueue a segment until foreground is acknowledged',
    () async {
      final entered = Completer<void>(), stopped = Completer<void>();
      final ranges = <int>[];
      final plan = await prepare(
        SegmentedTransfer(
          partBytes: 4,
          downloadPart:
              (_, file, start, end, total, token, wifi, report) async {
                ranges.add(start);
                if (ranges.length == 2) {
                  entered.complete();
                  final pause = await token.whenCancel;
                  stopped.complete();
                  throw pause;
                }
                await file.writeAsBytes(
                  List.generate(end - start + 1, (i) => start + i),
                );
              },
        ),
      );
      var denied = false;
      final owner = Object();
      final host = PhoneForeground((percent) async {
        if (percent != null && denied) throw StateError('denied');
      });
      await host.begin(
        owner,
        'ep',
        gate: (v) => hook.setForegroundBlocked('ep', v),
      );
      final file = File('${root.path}/video');
      final run = plan.transfer(
        file.path,
        CancelToken(),
        () => true,
        (received, total, {bytesPerSecond}) {},
      );
      await entered.future;
      await host.networkBlocked('ep', true);
      await stopped.future;
      denied = true;
      await host.networkBlocked('ep', false);
      await Future<void>.delayed(Duration.zero);
      expect(host.waitingFor('ep'), isTrue);
      expect(hook.isTransferPaused('ep'), isTrue);
      expect(ranges, [0, 4]);
      expect(await SegmentedTransfer.committedBytes(file.path), 4);
      denied = false;
      host.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await run;
      expect(ranges, [0, 4, 4, 8]);
      expect(await file.readAsBytes(), List.generate(12, (i) => i));
      await host.finish(owner);
    },
  );

  test(
    'disconnect during address refresh waits for the network before retry',
    () async {
      final offline = Completer<void>();
      final plan = await prepare(
        SegmentedTransfer(
          downloadPart:
              (_, file, start, end, total, token, wifi, report) async {
                await file.writeAsBytes(List.filled(total, 7));
              },
        ),
      );
      var resolutions = 0;
      when(
        () => hook.resolver.resolve(
          any(),
          mediaSourceId: any(named: 'mediaSourceId'),
        ),
      ).thenAnswer((_) async {
        if (++resolutions == 1) {
          throw const EmbyViewFailure('offline', retryable: true);
        }
        return address;
      });
      hook.refreshNetworkPolicy = () async {
        hook.setWifiPolicy('ep', needsWifi: false, blocked: true);
        offline.complete();
      };
      final file = File('${root.path}/video');
      final run = plan.transfer(
        file.path,
        CancelToken(),
        () => false,
        (received, total, {bytesPerSecond}) {},
      );
      await offline.future;
      expect(resolutions, 1);
      expect(file.existsSync(), false);
      hook.setWifiPolicy('ep', needsWifi: false, blocked: false);
      await run;
      expect(resolutions, 2);
      expect(await file.length(), 12);
    },
  );

  for (final needsWifi in [false, true]) {
    test(
      'network pause keeps checkpoints and resumes ranges, Wi-Fi only=$needsWifi',
      () async {
        final entered = Completer<void>(), paused = Completer<void>();
        final ranges = <int>[];
        final plan = await prepare(
          SegmentedTransfer(
            partBytes: 4,
            downloadPart:
                (_, file, start, end, total, token, wifi, report) async {
                  expect(wifi, needsWifi);
                  ranges.add(start);
                  if (start == 4 && ranges.length == 2) {
                    await file.writeAsBytes([4]);
                    report(1, 100);
                    entered.complete();
                    throw await token.whenCancel;
                  }
                  await file.writeAsBytes(
                    List.generate(end - start + 1, (i) => start + i),
                  );
                },
          ),
        );
        hook.setWifiPolicy('ep', needsWifi: needsWifi, blocked: false);
        final file = File('${root.path}/video');
        final run = plan.transfer(file.path, CancelToken(), () => needsWifi, (
          received,
          total, {
          bytesPerSecond,
        }) {
          if (received == 4 && bytesPerSecond == 0) paused.complete();
        });
        await entered.future;
        // needsWifi=false models airplane mode; true models Wi-Fi -> cellular.
        hook.setWifiPolicy('ep', needsWifi: needsWifi, blocked: true);
        await paused.future;
        expect(await SegmentedTransfer.committedBytes(file.path), 4);
        expect(ranges, [0, 4]);
        expect(await file.exists(), false);
        hook.setWifiPolicy('ep', needsWifi: needsWifi, blocked: false);
        await run;
        expect(ranges, [0, 4, 4, 8]);
        expect(await file.readAsBytes(), List.generate(12, (i) => i));
      },
    );
  }

  test('four network failures before connectivity events do not exhaust the range retry budget', () async {
    final offline = List.generate(4, (_) => Completer<void>());
    var attempts = 0, outages = 0;
    final plan = await prepare(
      SegmentedTransfer(
        partBytes: 4,
        downloadPart: (_, file, start, end, total, token, wifi, report) async {
          if (start == 0 && attempts++ < 4)
            throw const SocketException('network unavailable');
          await file.writeAsBytes(
            List.generate(end - start + 1, (i) => start + i),
          );
        },
      ),
    );
    hook.refreshNetworkPolicy = () async {
      hook.setWifiPolicy('ep', needsWifi: false, blocked: true);
      offline[outages++].complete();
    };
    final file = File('${root.path}/video');
    final run = plan.transfer(
      file.path,
      CancelToken(),
      () => false,
      (_, _, {bytesPerSecond}) {},
    );
    for (var i = 0; i < 4; i++) {
      await offline[i].future;
      expect(attempts, i + 1);
      hook.setWifiPolicy('ep', needsWifi: false, blocked: false);
    }
    await run;
    expect(attempts, 5);
    expect(await file.readAsBytes(), List.generate(12, (i) => i));
  });

  for (final timing in ['assembly', 'publishing file', 'after completion']) {
    test(
      'disconnect $timing permits local finalization without redownloading',
      () async {
        final entered = Completer<void>(), release = Completer<void>();
        var downloads = 0;
        final plan = await prepare(
          SegmentedTransfer(
            partBytes: 4,
            downloadPart:
                (_, file, start, end, total, token, wifi, report) async {
                  downloads++;
                  await file.writeAsBytes(
                    List.generate(end - start + 1, (i) => start + i),
                  );
                },
            writeChunk: (out, bytes) async {
              if (timing == 'assembly' && !entered.isCompleted) {
                entered.complete();
                await release.future;
              }
              await out.writeFrom(bytes);
            },
          ),
        );
        hook.setWifiPolicy('ep', needsWifi: true, blocked: false);
        final file = File('${root.path}/video');
        final run = plan.transfer(
          file.path,
          CancelToken(),
          () => true,
          (_, _, {bytesPerSecond}) {},
          publish: (draft, target) async {
            if (timing == 'publishing file' && target.path == file.path) {
              entered.complete();
              await release.future;
            }
            draft.renameSync(target.path);
            return true;
          },
        );
        if (timing == 'after completion') {
          await run;
        } else {
          await entered.future;
        }
        hook.setWifiPolicy('ep', needsWifi: true, blocked: true);
        if (!release.isCompleted) release.complete();
        await run.timeout(const Duration(seconds: 3));
        expect(downloads, 3);
        expect(await file.readAsBytes(), List.generate(12, (i) => i));
      },
    );
  }

  test(
    'unreachable network still associated with Wi-Fi does not exhaust retries',
    () async {
      var attempts = 0;
      final file = File('${root.path}/unreachable');
      final plan = await prepare(
        SegmentedTransfer(
          partBytes: 12,
          downloadPart:
              (_, path, start, end, total, token, wifi, report) async {
                if (attempts++ < 4)
                  throw const SocketException('network unreachable');
                await path.writeAsBytes(List.generate(12, (i) => i));
              },
        ),
      );
      // Connectivity continues reporting a Wi-Fi association throughout.
      hook.refreshNetworkPolicy = () async {};
      await plan.transfer(
        file.path,
        CancelToken(),
        () => false,
        (_, _, {bytesPerSecond}) {},
      );
      expect(attempts, 5);
      expect(await file.length(), 12);
    },
  );
}
