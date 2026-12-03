import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';

import '../../auth/repositories/server_repository.dart';
import '../../auth/store/authentication_store.dart';
import '../../util/server_url.dart';
import '../data/diagnostics_exporter.dart';
import '../contracts/internal/media_directory.dart';
import 'store/media_directory_paths.dart';
import 'store/local_media_directory.dart';
import 'package:uuid/uuid.dart';
import 'dart:typed_data';
import '../embyview.dart';
import '../playback/playback_subtitle_input.dart';
import '../prefs/machine_preferences.dart';
import 'ai/subtitle_ai.dart';
import 'emby_subtitle_library.dart';
import 'jobs/subtitle_jobs.dart';
import 'sources/subtitle_sources.dart';
import 'store/subtitle_media.dart' show mapMedia, mediaMapping;
import 'store/subtitle_selection_store.dart';
import 'store/subtitle_store.dart';
import 'subtitle_panel.dart';

const _authorization = EmbyViewFailure('原 Emby 账户或媒体目录授权已变更。', retryable: true);
const _asrUnavailable = EmbyViewFailure('当前设备不支持本机 AI 听写。', code: 'subtitle_asr_unavailable');
const _expired = EmbyViewFailure('Emby 账户已变更。', retryable: true);

/// Device-owned transport, budget and job queue. Each authenticated session
/// gets a separate Emby client whose token cannot change under requests.
class SubtitleRuntime {
  SubtitleRuntime(this.preferences, this.accounts, this.servers, this.device, PlaybackManager playback, {required this.mediaDirectory, this.supportsLocalAsr = true}) {
    if (!supportsLocalAsr) { _playback = []; return; }
    void observe(bool _) {
      final state = playback.state;
      final active = state.isPlaying || state.isBuffering;
      var strm = false;
      if (active) {
        final item = playback.queueService.currentItem;
        final sourceId = playback.currentResolution?.mediaSourceId;
        final sources = (playbackItemData(item)['MediaSources'] as List? ?? []).whereType<Map>();
        final mediaPath = sources.where((source) => source['Id'] == sourceId).firstOrNull?['Path'];
        strm = [
          playbackItemPath(item),
          mediaPath,
        ].whereType<String>().any((path) => path.toLowerCase().endsWith('.strm'));
      }
      if (strm == _foregroundStrm) return;
      _foregroundStrm = strm;
      unawaited(queue.then<void>((queue) => queue.setForegroundStrm(_foregroundStrm), onError: (Object _) {}));
    }

    _playback = [playback.state.playingStream.listen(observe), playback.state.bufferingStream.listen(observe)];
    observe(false);
    unawaited(queue.then<void>((_) {}, onError: (Object _) {}));
    EvDiagnosticsLog.instance.record('subtitle', 'runtime_init');
  }

  final MachinePreferences preferences;
  final MediaDirectoryProvider mediaDirectory;
  final bool supportsLocalAsr;
  final AuthenticationStore accounts;
  final ServerRepository servers;
  final DeviceInfo device;
  late final local = getApplicationSupportDirectory().then(
    (root) => Directory(p.join(root.path, 'EmbyView', 'subtitles')),
  );
  late final sources = SubtitleSources(readSecret: preferences.readSecret);
  // The old tracks directory has no server or user identity.
  Future<Directory> _cache(String profileScopeId) async => Directory(
    p.join(
      (await local).path,
      'tracks_by_profile',
      Uri.encodeComponent(profileScopeId),
    ),
  );
  late final List<StreamSubscription<bool>> _playback;
  bool _foregroundStrm = false;

  Future<SubtitleUsageLedger> _openLedger() async => SubtitleUsageLedger(
    localDirectory: await local,
    mediaDirectory: mediaDirectory,
    machineName: (Platform.isAndroid ? 'android-${device.id}' : Platform.localHostname).replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_'),
    budgetMicros: () => preferences.current.monthlyBudgetMicros,
    checkGeneration: processor.checkGeneration,
    translationMetered: () => isSubtitleTranslationMetered(preferences.current),
  );
  late final ledger = _openLedger();
  late final processor = SubtitleAiProcessor(
    readTranslationKey: preferences.readTranslationKey,
    preferences: () => preferences.current,
    meter: <T>(cost, invoke) async => (await ledger).charge<T>(cost, invoke),
  );
  late final queue = _openQueue();
  Future<SubtitleSeasonQueue> _openQueue() async => SubtitleSeasonQueue.open(
    localDirectory: await local,
    ledger: await ledger,
    resolve: _resolve,
    generate: SubtitleSeasonGenerator(processor: processor).generate,
    preferences: () => preferences.current,
  );

  (String, String, String) _credentials(String account) {
    final ids = account.split('/').map(Uri.decodeComponent).toList();
    if (ids.length != 2) throw _authorization;
    final server = servers.getServer(ids.first), user = accounts.getUser(ids.first, ids.last);
    if (server?.serverType != ServerType.emby || user == null || user.accessToken.isEmpty) {
      throw _authorization;
    }
    return (normalizeServerBaseUrl(server!.address), user.id, user.accessToken);
  }

  Future<SubtitleEpisodeContext> _resolve(String account, SubtitleEpisodeRequest request) async {
    final (_, user, token) = _credentials(account);
    String currentUrl() {
      final (curUrl, curUser, curToken) = _credentials(account);
      if (curUser != user || curToken != token) throw _authorization;
      return curUrl;
    }

    EmbyMediaServerClient client() => EmbyMediaServerClient(baseUrl: currentUrl(), deviceInfo: device)
      ..accessToken = token
      ..userId = user;
    final library = EmbySubtitleLibrary(client(), resolveBaseUrl: currentUrl);
    try {
      final item = await library.item(request.episodeId, request.mediaSourceId);
      final media = SubtitleMedia.fromPlayback(item.source, duration: item.duration);
      Future<(MediaDirectory, String)> authorization(String? expectedId) async {
        currentUrl();
        final folder = await mediaDirectory();
        final mapped = await mapMedia(media, folder);
        final identity = sha256
            .convert(
              utf8.encode(
                jsonEncode([
                  account,
                  folder.authorizationIdentity,
                  media.mediaSourceId,
                  media.embyFilePath,
                  mapped.directory,
                  mapped.baseName,
                ]),
              ),
            )
            .toString();
        if (expectedId != null && identity != expectedId) {
          // Jobs persisted before the directory port used the existing Mac
          // bookmark's real path. Do not invalidate them merely by upgrading.
          final legacyRoot = folder is LocalMediaDirectory ? folder.legacyRoot : null;
          final legacy = legacyRoot == null ? null : sha256.convert(utf8.encode(jsonEncode([
            account, folder.status.embyRoot, legacyRoot, media.embyFilePath,
            p.join(legacyRoot, mapped.directory), mapped.baseName,
          ]))).toString();
          if (legacy != expectedId) throw _authorization;
          return (folder, expectedId);
        }
        return (folder, identity);
      }

      final (_, identity) = await authorization(request.authorizationId);
      final store = SubtitleStore(
        mediaDirectory: () async => (await authorization(identity)).$1,
        localDirectory: () => _cache(account),
      );
      return SubtitleEpisodeContext(
        source: item.source,
        store: store,
        duration: item.duration ?? Duration.zero,
        authorizationId: identity,
        checkAuthorization: () async {
          currentUrl();
          // A fresh connection uses the current mTLS configuration. Item metadata
          // confirms visibility without negotiating or opening another 115 stream.
          final verification = client();
          try {
            final current = await verification.itemsApi.getItem(
              request.episodeId,
              mediaSourceId: media.mediaSourceId,
              fields: 'Path,MediaSources',
            );
            final source = (current['MediaSources'] as List? ?? [])
                .whereType<Map>()
                .where((row) => row['Id'] == media.mediaSourceId)
                .firstOrNull;
            final rawSourcePath = source?['Path'] as String?;
            final sourceItemId = playbackMediaSourceItemId(source, media.mediaSourceId);
            var resolvedSourcePath = rawSourcePath;
            if (!isEmbyPosixFilePath(rawSourcePath) &&
                sourceItemId != null &&
                sourceItemId != request.episodeId) {
              final versionItem = await verification.itemsApi.getItem(sourceItemId, fields: 'Path');
              final versionPath = versionItem['Path'] as String?;
              if (isEmbyPosixFilePath(versionPath)) {
                resolvedSourcePath = versionPath;
              }
            }
            final fresh = SubtitleMedia(
              itemId: request.episodeId,
              mediaSourceId: media.mediaSourceId,
              itemFilePath: playbackItemPath(current),
              mediaSourceFilePath: resolvedSourcePath,
              mediaSourceItemId: sourceItemId,
            );
            if (current['Id'] != request.episodeId ||
                (source == null && media.mediaSourceFilePath != null) ||
                fresh.embyFilePath != media.embyFilePath) {
              throw _authorization;
            }
          } catch (_) {
            throw _authorization;
          } finally {
            verification.dispose();
          }
          await authorization(identity);
        },
        availability: await library.availability(item, store),
        mediaContext: subtitleTranslationContext(item.item),
        streamIndex: item.audioIndex,
        language:
            item.streams
                    .where((row) => row['Type'] == 'Audio' && row['Index'] == item.audioIndex)
                    .firstOrNull?['Language']
                as String?,
      );
    } finally {
      library.close();
    }
  }

  AccountSubtitles bind(
    String account,
    EmbyViewData data,
    EmbyMediaServerClient active, {
    SubtitleSelectionMemory? subtitleMemory,
  }) => AccountSubtitles(
    this,
    account,
    data,
    EmbySubtitleLibrary(
      EmbyMediaServerClient(baseUrl: active.baseUrl, deviceInfo: active.deviceInfo)
        ..userId = active.userId
        ..accessToken = active.accessToken,
      resolveBaseUrl: () => active.baseUrl,
    ),
    subtitleMemory: subtitleMemory,
  );

  Future<void> close() async {
    await Future.wait(_playback.map((subscription) => subscription.cancel()));
    sources.close();
    if (supportsLocalAsr) {
      final jobs = await queue.then<SubtitleSeasonQueue?>((value) => value, onError: (Object _) => null);
      await jobs?.close();
    }
  }
}

class AccountSubtitles implements EmbyViewSubtitles {
  AccountSubtitles(this.runtime, this.account, this.data, this.library, {this.subtitleMemory});
  final SubtitleRuntime runtime;
  final String account;
  final EmbyViewData data;
  final EmbySubtitleLibrary library;
  final SubtitleSelectionMemory? subtitleMemory;
  late final store = SubtitleStore(
    mediaDirectory: () async {
      if (_closed.isCompleted) throw _expired;
      final root = await runtime.mediaDirectory();
      if (_closed.isCompleted) throw _expired;
      return root;
    },
    localDirectory: () => runtime._cache(account),
    index: library,
  );
  final _closed = Completer<void>();
  final _panels = <PlaybackSession, BoundSubtitlePanel>{};

  Future<T> _guard<T>(Future<T> Function() work) {
    if (_closed.isCompleted) return Future.error(_expired);
    return Future.any([
      Future.sync(work).onError(
        (Object error, _) =>
            throw error is EmbyViewFailure ? error : const EmbyViewFailure('暂时无法读取字幕资料，请重试。', retryable: true),
      ),
      _closed.future.then<T>((_) => throw _expired),
    ]);
  }

  @override bool get supportsLocalAsr => runtime.supportsLocalAsr;

  @override
  Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async {
    try {
      return await _guard(() async {
        final item = await library.item(itemId, mediaSourceId);
        if (_closed.isCompleted) throw _expired;
        if (mediaSourceId != null && item.source.mediaSourceId != mediaSourceId) {
          throw const EmbyViewFailure('所选媒体版本已不存在，请重新选择。', code: 'subtitle_media_source_unavailable');
        }
        final media = SubtitleMedia.fromPlayback(item.source, duration: item.duration);
        final root = await runtime.mediaDirectory();
        if (_closed.isCompleted) throw _expired;
        return verifyMappedMediaDirectory(media, root);
      });
    } on EmbyViewFailure catch (failure) { return MediaDirectoryVerification(failure: failure); }
  }

  @override
  Future<SubtitleAvailability> availability(String itemId) => _guard(() async {
    final result = await library.availability(await library.item(itemId), store);
    EvDiagnosticsLog.instance.record(
      'subtitle',
      'availability',
      details: {'itemId': itemId, 'chinese': result.chinese.name},
    );
    return result;
  });

  @override
  SubtitlePanel bind(PlaybackSession session) {
    if (_closed.isCompleted) throw _expired;
    if (session is! PlaybackSubtitleInput) {
      throw const EmbyViewFailure('当前播放器未提供字幕输入。');
    }
    final input = session as PlaybackSubtitleInput;
    return _panels.putIfAbsent(
      session,
      () {
        EvDiagnosticsLog.instance.record(
          'subtitle',
          'panel_bound',
          details: {'itemId': session.snapshot.target.itemId},
        );
        return BoundSubtitlePanel(
          session: session,
          input: input,
          store: store,
          loadItem: library.item,
          loadDocument: library.document,
          sources: runtime.sources,
          processor: runtime.processor,
          preferences: () => runtime.preferences.current,
          subtitleMemory: subtitleMemory,
          supportsLocalAsr: supportsLocalAsr,
          checkAi: () async {
            final (budget, reason) = await (await runtime.ledger).episodeBudget();
            if (budget != BudgetState.available) {
              EvDiagnosticsLog.instance.record(
                'subtitle',
                'ai_budget_blocked',
                level: 'WARN',
                details: {'state': budget.name},
              );
              throw EmbyViewFailure(reason ?? '暂时无法启动 AI 字幕。', retryable: true, code: budget.name);
            }
          },
          onClosed: () => _panels.remove(session),
        );
      },
    );
  }

  @override
  Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) =>
      _guard(() async {
        if (!supportsLocalAsr) throw _asrUnavailable;
        return (await runtime.queue).quoteSeason(await _season(seriesId, seasonId));
      });
  @override
  Future<String> queueSeason(SeasonQuote quote) => _guard(() async {
    if (!supportsLocalAsr) throw _asrUnavailable;
    final request = await _season(quote.seriesId, quote.seasonId);
    if (_closed.isCompleted) throw _expired;
    final jobId = await (await runtime.queue).queueSeason(request, quote);
    EvDiagnosticsLog.instance.record(
      'subtitle',
      'ai_season_queued',
      details: {
        'seriesId': quote.seriesId,
        'seasonId': quote.seasonId,
        'episodes': request.episodes.length,
      },
    );
    return jobId;
  });

  Future<SubtitleSeasonRequest> _season(String seriesId, String seasonId) async {
    final season = await data.episodes(seriesId, seasonId);
    return SubtitleSeasonRequest(
      accountId: account,
      seriesId: seriesId,
      seasonId: seasonId,
      seasonName: season.season.name,
      episodes: [
        for (final episode in season.episodes)
          SubtitleEpisodeRequest(
            episodeId: episode.card.id,
            name: episode.card.title,
            episodeNumber: episode.episodeNumber,
          ),
      ],
    );
  }

  @override
  Future<AiUsage> usage() => _guard(() async => (await runtime.ledger).usage());
  @override
  Stream<List<SeasonJob>> get jobs async* {
    if (!supportsLocalAsr) { yield const <SeasonJob>[]; return; }
    yield* (await runtime.queue).jobs;
  }

  @override
  Future<void> cancelJob(String jobId, {String? episodeId}) => _guard(() async {
    if (!supportsLocalAsr) throw _asrUnavailable;
    await (await runtime.queue).cancelJob(jobId, episodeId: episodeId);
    EvDiagnosticsLog.instance.record(
      'subtitle',
      'ai_job_cancelled',
      details: {'jobId': jobId, 'episodeId': ?episodeId},
    );
  });

  Future<void> close() async {
    if (_closed.isCompleted) return;
    _closed.complete();
    library.close();
    await runtime.preferences.invalidateMediaDirectory();
    await Future.wait(_panels.values.toList().map((panel) => panel.close()));
  }
}

/// Tests the selected mapped media without starting playback or touching the
/// media itself. Only a unique, app-owned sibling is ever written or removed.
Future<MediaDirectoryVerification> verifyMappedMediaDirectory(SubtitleMedia media, MediaDirectory root) async {
  String? directory;
  var readable = false;
  String? probe;
  var created = false;
  try {
    directory = displayMediaDirectory(root, mediaMapping(media, root).directory);
    final mapped = await mapMedia(media, root);
    directory = displayMediaDirectory(root, mapped.directory);
    await root.list(mapped.directory);
    await root.read(mapped.mediaPath, maxBytes: 4096);
    readable = true;
    probe = p.posix.join(mapped.directory, '.embyview-verify-${const Uuid().v4()}.tmp');
    final bytes = Uint8List.fromList([11, 21, 65, 91]);
    await root.writeAtomic(probe, bytes);
    created = true;
    final actual = await root.read(probe);
    if (actual.length != bytes.length || !actual.indexed.every((entry) => entry.$2 == bytes[entry.$1])) {
      throw const EmbyViewFailure('测试文件读回内容不一致。', retryable: true);
    }
    await root.delete(probe);
    created = false;
    return MediaDirectoryVerification(mappedDirectory: directory, readable: true, writable: true);
  } catch (error) {
    if (created && probe != null) { try { await root.delete(probe); } catch (_) {} }
    return MediaDirectoryVerification(mappedDirectory: directory, readable: readable,
      failure: error is EmbyViewFailure ? error : const EmbyViewFailure('无法完成媒体目录读写验证，请检查目录权限。', retryable: true));
  }
}
