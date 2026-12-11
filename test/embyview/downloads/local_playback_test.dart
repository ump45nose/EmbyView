import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/playback/phone_local_playback.dart';
import 'package:server_core/server_core.dart';

class _Client extends Mock implements MediaServerClient {}

void main() {
  test(
    'downloaded file and sidecar resolve offline without Emby calls',
    () async {
      final work = await Directory.current.createTemp('.local-download-test-');
      final db = OfflineDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await db.close();
        await work.delete(recursive: true);
      });
      final video = File('${work.path}/movie.mkv');
      await video.writeAsBytes([1, 2, 3]);
      final subtitle = File('${work.path}/movie_sub_2.srt');
      await subtitle.writeAsString('subtitle');
      final raw = {
        'Id': 'm',
        'Name': 'Movie',
        'Type': 'Movie',
        'RunTimeTicks': 1000000000,
        'EmbyViewDownloadMediaSource': 'downloaded-source',
        'MediaStreams': [
          {
            'Index': 2,
            'Type': 'Subtitle',
            'Codec': 'srt',
            'Language': 'zh',
            'IsExternal': true,
          },
        ],
      };
      final repo = PhoneOfflineRepository(db, 'server');
      await repo.upsertItem(
        DownloadedItemsCompanion(
          itemId: const Value('m'),
          serverId: const Value('server'),
          type: const Value('Movie'),
          name: const Value('Movie'),
          metadataJson: Value(jsonEncode(raw)),
          downloadStatus: const Value(2),
          localFilePath: Value(video.path),
          playbackPositionTicks: const Value(120000000),
        ),
      );
      final client = _Client();
      var stopped = 0;
      final local = PhoneLocalPlayback(
        repo,
        onStopped: () async {
          expect((await repo.getItem('m'))!.progressSynced, false);
          stopped++;
        },
      );
      final resolver = PhoneLocalStreamResolver(client, local);
      expect((await local.row('m'))!.playbackPositionTicks, 120000000);
      final result = await resolver.resolve(raw);
      expect(result.isLocalMedia, true);
      expect(result.streamUrl, video.uri.toString());
      expect(
        result.externalSubtitles.single.deliveryUrl,
        subtitle.uri.toString(),
      );
      final reports = PhoneLocalPlayerService(client, local);
      await reports.onPlaybackProgress(
        raw,
        result,
        const Duration(seconds: 20),
      );
      await reports.onPlaybackStop(raw, result, const Duration(seconds: 4));
      final row = (await repo.getItem('m'))!;
      expect(row.playbackPositionTicks, 40000000);
      expect(row.progressSynced, false);
      expect(stopped, 1);
      await local.afterSessionClosed();
      expect(stopped, 2);
      verifyNoMoreInteractions(client);
    },
  );
}
