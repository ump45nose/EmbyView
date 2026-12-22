import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../data/database/offline_database.dart';
import '../../data/repositories/offline_repository.dart';
import 'mac_original_migration.dart';

/// Captured once. The epoch ledger survives deletion of its download row.
class PhoneDownloadJob {
  const PhoneDownloadJob(
    this.serverId,
    this.itemId,
    this.generation,
    this.previous,
  );
  final String serverId, itemId;
  final int generation;
  final DownloadedItem? previous;
  Directory directory(Directory root) => Directory(
    p.join(
      root.path,
      'EmbyViewPhone',
      Uri.encodeComponent(serverId),
      Uri.encodeComponent(itemId),
      'job-$generation',
    ),
  );
}

/// Moonfin's repository still has item-id-only mutations. The phone bridge
/// uses the same table, but binds those operations to its current server.
class PhoneOfflineRepository extends OfflineRepository {
  PhoneOfflineRepository(this.db, this.serverId, {this.userId}) : super(db);
  final String? userId;
  static final _jobZone = Object();
  static final _repoZone = Object();
  static PhoneOfflineRepository? get activeJobRepository =>
      Zone.current[_repoZone] as PhoneOfflineRepository?;
  PhoneDownloadJob? get job => Zone.current[_jobZone] as PhoneDownloadJob?;
  final OfflineDatabase db;
  final String serverId;

  // Only successful migration releases the hold for this account and item.
  final macMigrations = <String, MacOriginalMigration>{};
  Iterable<String> get pendingMacMigrations => macMigrations.keys;

  Expression<bool> _server($DownloadedItemsTable t) =>
      t.serverId.equals(serverId);
  Expression<bool> _item($DownloadedItemsTable t, String id) =>
      _server(t) & t.itemId.equals(id);

  Future<DownloadedItem?> _rawItem(String id) => (db.select(
    db.downloadedItems,
  )..where((t) => _item(t, id))).getSingleOrNull();

  Future<int> generation(String id) async {
    final epoch =
        await (db.select(db.phoneJobEpochs)
              ..where((t) => t.serverId.equals(serverId) & t.itemId.equals(id)))
            .getSingleOrNull();
    return epoch?.generation ?? (await _rawItem(id))?.jobGeneration ?? 0;
  }

  Future<void> _setEpoch(String id, int next) async {
    await db
        .into(db.phoneJobEpochs)
        .insertOnConflictUpdate(
          PhoneJobEpochsCompanion.insert(
            serverId: serverId,
            itemId: id,
            generation: next,
          ),
        );
  }

  Future<PhoneDownloadJob?> beginJob(
    String id, {
    bool Function()? allowed,
    Future<Directory> Function()? macRoot,
  }) =>
      db.transaction(() async {
        if (allowed?.call() == false) return null;
        final previous = await _rawItem(id);
        var next = await generation(id) + 1;
        // The directory layout predates user ownership. Skip occupied
        // generations so even later cleanup stays away from another account.
        if (macRoot != null) {
          final root = await macRoot();
          while (await PhoneDownloadJob(serverId, id, next, previous).directory(root).exists()) {
            next++;
          }
        }
        if (allowed?.call() == false) return null;
        await _setEpoch(id, next);
        await (db.update(db.downloadedItems)..where((t) => _item(t, id))).write(
          DownloadedItemsCompanion(jobGeneration: Value(next)),
        );
        return PhoneDownloadJob(serverId, id, next, previous);
      });

  Future<T> inJob<T>(PhoneDownloadJob lease, Future<T> Function() work) =>
      runZoned(work, zoneValues: {_jobZone: lease, _repoZone: this});
  Future<bool> isCurrent(PhoneDownloadJob lease) async {
    if (lease.serverId != serverId ||
        await generation(lease.itemId) != lease.generation)
      return false;
    final row = await _rawItem(lease.itemId);
    return row == null || row.jobGeneration == lease.generation;
  }

  Future<bool> _jobAllowed() async => job == null || await isCurrent(job!);

  // All phone job DB writes, including delayed resource tasks, compare within
  // the same SQLite transaction. No read/check gap and no resurrected row.
  Future<T?> mutateJob<T>(Future<T> Function() write) =>
      db.transaction(() async => await _jobAllowed() ? await write() : null);

  Future<bool> publishJobFile(File draft, File target) async {
    final published = job == null
        ? false
        : await mutateJob(() async {
            if (!draft.existsSync()) return false;
            draft.renameSync(target.path);
            return true;
          });
    if (published != true) {
      try {
        if (await draft.exists()) await draft.delete();
      } catch (_) {}
    }
    return published == true;
  }

  Future<bool> upsertIfGeneration(
    DownloadedItemsCompanion item,
    int expected,
  ) => db.transaction(() async {
    if (await generation(item.itemId.value) != expected) return false;
    await upsertItem(item.copyWith(jobGeneration: Value(expected)));
    return true;
  });

  // A pause is a patch, not a replacement row. Do not overwrite a
  // concurrent checkpoint, completion or per-user playback position.
  Future<void> patchQueue(String id, void Function(Map<String, dynamic>) patch,
      {int? status}) => db.transaction(() async {
    final row = await _rawItem(id);
    if (row == null || row.downloadStatus == 2) return;
    final raw = rowToRawData(row);
    patch(raw);
    await _write(id, DownloadedItemsCompanion(
      metadataJson: Value(jsonEncode(raw)),
      downloadStatus: status == null ? const Value.absent() : Value(status),
      errorMessage: status == 0 ? const Value(null) : const Value.absent(),
    ));
  });

  /// The device row is shared. Do not use the current user's synthesized
  /// playback overlay as proof that they own a file in a generation folder.
  Future<Set<String>> ownedMacOriginalPaths(
    DownloadedItem previous,
    Iterable<String> pluginPaths,
  ) async {
    final owned = pluginPaths.map(macOriginalPathKey).toSet();
    final protected = <String>{};
    for (final row in await allDeviceRows()) {
      for (final asset in [row.posterPath, row.backdropPath, row.logoPath, row.thumbPath]) {
        if (asset != null) protected.add(macOriginalPathKey(asset));
      }
      final path = row.localFilePath;
      if (path == null || path.isEmpty) continue;
      final key = macOriginalPathKey(path);
      final owner = row.parsedMetadata[evMacOriginalOwnerKey];
      if (row.serverId != serverId || row.itemId != previous.itemId ||
          (owner != null && owner != userId)) {
        protected.add(key);
      } else if (owner == userId && row.jobGeneration == previous.jobGeneration) {
        owned.add(key);
      }
    }
    // Playback snapshots survive deletion and can reference the same file
    // across accounts, including another account on this very server.
    for (final record in await db.select(db.phonePlaybackRecords).get()) {
      final snapshot = _snapshot(record);
      final path = snapshot.localFilePath;
      if (path == null || path.isEmpty) continue;
      final key = macOriginalPathKey(path);
      if (record.serverId != serverId || record.userId != userId ||
          record.itemId != previous.itemId) {
        protected.add(key);
      } else if (snapshot.jobGeneration == previous.jobGeneration) {
        owned.add(key);
      }
    }
    return owned..removeAll(protected);
  }

  /// Commit the engine handoff and any recovered completion together. Keep
  /// the destination so an older whole-file job can still adopt its .partial.
  Future<void> recoverMacOriginal(
    DownloadedItem previous, {
    ({String path, int size})? completed,
    Map<String, FileStat> quarantine = const {},
    bool clearPath = false,
  }) =>
      db.transaction(() async {
        final row = await _rawItem(previous.itemId);
        if (row == null ||
            row.jobGeneration != previous.jobGeneration ||
            row.downloadStatus > 1 ||
            row.localFilePath != previous.localFilePath) {
          return;
        }
        // The worker has stopped. Check the generation and file again before
        // moving anything, so a retry cannot quarantine a newer publication.
        for (final entry in quarantine.entries) {
          final file = File(entry.key);
          final stat = file.statSync();
          if (FileSystemEntity.typeSync(file.path, followLinks: false) != FileSystemEntityType.file ||
              stat.changed != entry.value.changed || stat.size != entry.value.size) {
            throw MacOriginalFileFailure.unavailable;
          }
          final isolated = p.join(
            file.parent.path, 'invalid-${DateTime.now().microsecondsSinceEpoch}.quarantine',
          );
          if (FileSystemEntity.typeSync(isolated, followLinks: false) != FileSystemEntityType.notFound) {
            throw MacOriginalFileFailure.unavailable;
          }
          file.renameSync(isolated);
        }
        final raw = rowToRawData(row)..[evMacNativeOriginalKey] = true;
        if (completed == null) {
          raw['EmbyViewDownloadQueued'] = true;
        } else {
          raw.remove('EmbyViewDownloadQueued');
        }
        await _write(
          row.itemId,
          DownloadedItemsCompanion(
            metadataJson: Value(jsonEncode(raw)),
            localFilePath: !clearPath && completed == null && quarantine.isEmpty
                ? const Value.absent()
                : Value(completed?.path),
            fileSizeBytes: Value(completed?.size ?? 0),
            downloadStatus: Value(completed == null ? 0 : 2),
            downloadProgress: Value(completed == null ? 0 : 1),
            downloadedAt: completed == null ? const Value.absent() : Value(DateTime.now()),
          ),
        );
      });

  Future<void> recordJobFailure(String id, String error, int? shortfall) =>
      mutateJob(() async {
        final row = await _rawItem(id);
        if (row == null) return;
        final raw = rowToRawData(row)
          ..['EmbyViewDownloadShortfall'] = shortfall;
        await _write(
          id,
          DownloadedItemsCompanion(
            downloadStatus: const Value(3),
            errorMessage: Value(error),
            metadataJson: Value(jsonEncode(raw)),
          ),
        );
      });

  Future<({bool removed, DownloadedItem? row, List<DownloadedItem> containers})>
  invalidateAndDelete(
    String id, {
    int? expectedGeneration,
    bool Function()? allowed,
  }) => db.transaction(() async {
    final current = await generation(id);
    if (allowed?.call() == false ||
        (expectedGeneration != null && expectedGeneration != current)) {
      return (removed: false, row: null, containers: <DownloadedItem>[]);
    }
    final row = await _rawItem(id);
    if (row != null) await _claimLegacy(row);
    if (allowed?.call() == false)
      return (removed: false, row: null, containers: <DownloadedItem>[]);
    await _setEpoch(id, current + 1);
    await (db.delete(db.downloadedItems)..where((t) => _item(t, id))).go();
    final containers = <DownloadedItem>[];
    if (row?.type == 'Episode') {
      for (final parentId in [
        row!.seasonId,
        row.seriesId,
      ].whereType<String>()) {
        final parent = await _rawItem(parentId);
        if (parent == null || !const {'Series', 'Season'}.contains(parent.type))
          continue;
        final children =
            await (db.select(db.downloadedItems)..where(
                  (t) =>
                      _server(t) &
                      t.type.equals('Episode') &
                      (parent.type == 'Series'
                          ? t.seriesId.equals(parentId)
                          : t.seasonId.equals(parentId)),
                ))
                .get();
        if (children.isEmpty) {
          await _setEpoch(parentId, await generation(parentId) + 1);
          await (db.delete(
            db.downloadedItems,
          )..where((t) => _item(t, parentId))).go();
          containers.add(parent);
        }
      }
    }
    return (removed: true, row: row, containers: containers);
  });

  Future<void> _write(String id, DownloadedItemsCompanion fields) async {
    await mutateJob(
      () => (db.update(
        db.downloadedItems,
      )..where((t) => _item(t, id))).write(fields),
    );
  }

  static const _progressKeys = [
    'UserData',
    'EmbyViewOfflineRecordedAt',
    'EmbyViewOfflinePlayed',
    'EmbyViewOfflineUserId',
  ];
  static Map<String, dynamic> _withoutProgress(Map<String, dynamic> raw) =>
      {...raw}..removeWhere((k, _) => _progressKeys.contains(k));
  static Map<String, dynamic> _progressFields(Map<String, dynamic> raw) => {
    for (final k in _progressKeys)
      if (raw.containsKey(k)) k: raw[k],
  };
  Future<PhonePlaybackRecord?> _userRecord(String id) =>
      (db.select(db.phonePlaybackRecords)..where(
            (t) =>
                t.serverId.equals(serverId) &
                t.itemId.equals(id) &
                t.userId.equals(userId!),
          ))
          .getSingleOrNull();
  DownloadedItem _snapshot(PhonePlaybackRecord record) =>
      DownloadedItem.fromJson(
        jsonDecode(record.snapshotJson) as Map<String, dynamic>,
      );
  Future<void> _saveUser(DownloadedItem row) async {
    final raw = rowToRawData(row)..['EmbyViewOfflineUserId'] = userId;
    final owned = row.copyWith(metadataJson: jsonEncode(raw));
    await db
        .into(db.phonePlaybackRecords)
        .insertOnConflictUpdate(
          PhonePlaybackRecordsCompanion.insert(
            serverId: serverId,
            itemId: row.itemId,
            userId: userId!,
            snapshotJson: jsonEncode(owned.toJson()),
            synced: row.progressSynced,
          ),
        );
  }

  // Legacy rows predate user ownership. Claim once for the first signed-in
  // account, then remove those user-specific values from the device row.
  Future<DownloadedItem> _claimLegacy(DownloadedItem row) async {
    if (userId == null || row.phoneProgressMigrated) return row;
    if (await _userRecord(row.itemId) == null) {
      // The legacy tracker wrote the position column only: a pending zero
      // means watched, and a positive position means partially watched.
      final raw = rowToRawData(row);
      if (!row.progressSynced && raw['EmbyViewOfflineRecordedAt'] == null) {
        raw['UserData'] = {
          ...?raw['UserData'] as Map?,
          'Played': row.playbackPositionTicks == 0,
          'PlaybackPositionTicks': row.playbackPositionTicks,
        };
      }
      await _saveUser(row.copyWith(metadataJson: jsonEncode(raw)));
    }
    final clean = row.copyWith(
      phoneProgressMigrated: true,
      playbackPositionTicks: 0,
      progressSynced: true,
      metadataJson: jsonEncode(_withoutProgress(rowToRawData(row))),
    );
    await (db.update(
      db.downloadedItems,
    )..where((t) => _item(t, row.itemId))).write(clean.toCompanion(false));
    return clean;
  }

  DownloadedItem _overlay(DownloadedItem media, DownloadedItem? progress) =>
      media.copyWith(
        playbackPositionTicks: progress?.playbackPositionTicks ?? 0,
        progressSynced: progress?.progressSynced ?? true,
        metadataJson: jsonEncode({
          ..._withoutProgress(rowToRawData(media)),
          if (progress != null) ..._progressFields(rowToRawData(progress)),
          if (userId != null) 'EmbyViewOfflineUserId': userId,
        }),
      );

  Future<DownloadedItem> _forUser(DownloadedItem row) async {
    if (userId == null) return row;
    return db.transaction(() async {
      final fresh = await _rawItem(row.itemId);
      if (fresh == null) return _overlay(row, null);
      final media = await _claimLegacy(fresh);
      final record = await _userRecord(row.itemId);
      return _overlay(media, record == null ? null : _snapshot(record));
    });
  }

  @override
  Future<void> upsertItem(DownloadedItemsCompanion item) async {
    await mutateJob(() async {
      final id = item.itemId.value;
      var previous = await _rawItem(id);
      if (previous != null) previous = await _claimLegacy(previous);
      final epoch = job?.itemId == id ? job!.generation : await generation(id);
      if (item.jobGeneration.present && item.jobGeneration.value != epoch) {
        return;
      }
      var fields = item.copyWith(
        serverId: Value(serverId),
        jobGeneration: Value(epoch),
      );
      if (userId != null) {
        // Seed this user's server state only once. A stale job can never
        // replace a recorded position, nor put user data on the device row.
        final raw = item.metadataJson.present
            ? jsonDecode(item.metadataJson.value) as Map<String, dynamic>
            : null;
        fields = fields.copyWith(
          phoneProgressMigrated: const Value(true),
          playbackPositionTicks: const Value(0),
          progressSynced: const Value(true),
          metadataJson: raw == null
              ? const Value.absent()
              : Value(jsonEncode(_withoutProgress(raw))),
        );
        await super.upsertItem(fields);
        if (raw != null &&
            raw.containsKey('UserData') &&
            await _userRecord(id) == null) {
          final row = await _rawItem(id);
          if (row != null) {
            final data = raw['UserData'] as Map?;
            await _saveUser(
              row.copyWith(
                metadataJson: jsonEncode(raw),
                playbackPositionTicks:
                    (data?['PlaybackPositionTicks'] as num?)?.toInt() ?? 0,
                progressSynced: true,
              ),
            );
          }
        }
      } else {
        await super.upsertItem(fields);
      }
    });
  }

  // The offline client uses these virtual repository methods too. Never
  // write user progress back into the neutral device row on a phone.
  @override
  Future<void> updatePlaybackPosition(String itemId, int positionTicks) =>
      userId == null
      ? _write(
          itemId,
          DownloadedItemsCompanion(
            playbackPositionTicks: Value(positionTicks),
            progressSynced: const Value(false),
          ),
        )
      : recordUserPosition(
          itemId,
          positionTicks,
          positionTicks == 0,
          DateTime.now().toUtc().toIso8601String(),
        );

  @override
  Future<void> patchUserData(String itemId, Map<String, dynamic> patch) =>
      db.transaction(() async {
        final row = await getItem(itemId);
        if (row == null) return;
        final raw = rowToRawData(row);
        final data = <String, dynamic>{...?raw['UserData'] as Map?};
        patch.forEach((key, value) {
          if (value == null) {
            data.remove(key);
          } else {
            data[key] = value;
          }
        });
        raw['UserData'] = data;
        if (userId != null) {
          await _saveUser(row.copyWith(metadataJson: jsonEncode(raw)));
        } else {
          await _write(
            itemId,
            DownloadedItemsCompanion(metadataJson: Value(jsonEncode(raw))),
          );
        }
      });

  Future<void> recordUserPosition(
    String id,
    int ticks,
    bool played,
    String now,
  ) => db.transaction(() async {
    final rawRow = await _rawItem(id);
    if (rawRow == null || rawRow.downloadStatus != 2) return;
    final row = await _forUser(rawRow);
    final raw = rowToRawData(row);
    raw['EmbyViewOfflineRecordedAt'] = now;
    raw['EmbyViewOfflinePlayed'] = played;
    raw['UserData'] = {
      ...?raw['UserData'] as Map?,
      'Played': played,
      'PlaybackPositionTicks': ticks,
      'LastPlayedDate': now,
    };
    await _saveUser(
      row.copyWith(
        metadataJson: jsonEncode(raw),
        playbackPositionTicks: ticks,
        progressSynced: false,
      ),
    );
  });

  bool _sameProgress(DownloadedItem a, DownloadedItem b) =>
      a.progressSynced == b.progressSynced &&
      a.playbackPositionTicks == b.playbackPositionTicks &&
      jsonEncode(_progressFields(rowToRawData(a))) ==
          jsonEncode(_progressFields(rowToRawData(b)));

  Future<bool> _commitUser(
    DownloadedItem expected,
    String metadata,
    int? ticks, {
    required bool commitPending,
  }) => db.transaction(() async {
    if (expected.serverId != serverId ||
        rowToRawData(expected)['EmbyViewOfflineUserId'] != userId)
      return false;
    final record = await _userRecord(expected.itemId);
    if (record == null) {
      if (commitPending || !expected.progressSynced) return false;
      await _saveUser(
        expected.copyWith(
          metadataJson: metadata,
          playbackPositionTicks: ticks ?? expected.playbackPositionTicks,
        ),
      );
      return true;
    }
    final current = _snapshot(record);
    if (!_sameProgress(current, expected) ||
        (commitPending && current.progressSynced))
      return false;
    final owned = (jsonDecode(metadata) as Map<String, dynamic>)
      ..['EmbyViewOfflineUserId'] = userId;
    final next = current.copyWith(
      metadataJson: jsonEncode(owned),
      playbackPositionTicks: ticks ?? current.playbackPositionTicks,
      progressSynced: commitPending ? true : current.progressSynced,
    );
    final changed =
        await (db.update(db.phonePlaybackRecords)..where(
              (t) =>
                  t.serverId.equals(serverId) &
                  t.itemId.equals(expected.itemId) &
                  t.userId.equals(userId!) &
                  t.snapshotJson.equals(record.snapshotJson) &
                  t.synced.equals(record.synced),
            ))
            .write(
              PhonePlaybackRecordsCompanion(
                snapshotJson: Value(jsonEncode(next.toJson())),
                synced: Value(next.progressSynced),
              ),
            );
    return changed == 1;
  });

  @override
  Future<bool> commitPhoneProgress(
    DownloadedItem expected,
    int ticks,
    String metadataJson,
  ) => userId == null
      ? super.commitPhoneProgress(expected, ticks, metadataJson)
      : _commitUser(expected, metadataJson, ticks, commitPending: true);

  @override
  Future<bool> refreshPhoneMetadata(
    DownloadedItem expected,
    String metadata,
    int? ticks,
  ) => userId == null
      ? super.refreshPhoneMetadata(expected, metadata, ticks)
      : _commitUser(expected, metadata, ticks, commitPending: false);

  @override
  Future<List<DownloadedItem>> getUnsyncedProgress() async {
    if (userId == null)
      return (await super.getUnsyncedProgress())
          .where((r) => r.serverId == serverId)
          .toList();
    await getItems(); // claim legacy rows once for this account
    final records =
        await (db.select(db.phonePlaybackRecords)..where(
              (t) =>
                  t.serverId.equals(serverId) &
                  t.userId.equals(userId!) &
                  t.synced.equals(false),
            ))
            .get();
    return [for (final record in records) _snapshot(record)];
  }

  @override
  Stream<void> watchItemChanges() => db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(db.downloadedItems),
          TableUpdateQuery.onTable(db.phonePlaybackRecords),
        ]),
      )
      .map((_) {});

  @override
  Future<List<DownloadedItem>> getItems({
    String? type,
    bool onlyCompleted = false,
  }) {
    final q = db.select(db.downloadedItems)..where(_server);
    if (type != null) q.where((t) => t.type.equals(type));
    if (onlyCompleted) q.where((t) => t.downloadStatus.equals(2));
    return q.get().then((rows) => Future.wait(rows.map(_forUser)));
  }

  @override
  Future<DownloadedItem?> getItem(String itemId) async {
    if (!await _jobAllowed()) return null;
    final row = await _rawItem(itemId);
    return row == null ? null : _forUser(row);
  }

  @override
  Future<List<DownloadedItem>> getItemsWithId(String itemId) async => [
    if (await getItem(itemId) case final row?) row,
  ];

  @override
  Future<List<DownloadedItem>> getSeriesEpisodes(String seriesId) =>
      (db.select(db.downloadedItems)..where(
            (t) =>
                _server(t) &
                t.seriesId.equals(seriesId) &
                t.type.equals('Episode'),
          ))
          .get()
          .then((rows) => Future.wait(rows.map(_forUser)));

  @override
  Future<List<DownloadedItem>> getSeasonEpisodes(String seasonId) =>
      (db.select(db.downloadedItems)..where(
            (t) =>
                _server(t) &
                t.seasonId.equals(seasonId) &
                t.type.equals('Episode'),
          ))
          .get()
          .then((rows) => Future.wait(rows.map(_forUser)));

  @override
  Future<void> updateDownloadStatus(
    String itemId,
    int status, {
    double? progress,
    String? error,
  }) => mutateJob(() async {
    // A delayed progress callback belongs to this generation, but must not
    // put an already completed row back into the recoverable download queue.
    if (status == 1 && (await _rawItem(itemId))?.downloadStatus == 2) return;
    await _write(
      itemId,
      DownloadedItemsCompanion(
        downloadStatus: Value(status),
        downloadProgress: progress == null
            ? const Value.absent()
            : Value(progress),
        errorMessage: Value(error),
        downloadedAt: status == 2
            ? Value(DateTime.now())
            : const Value.absent(),
      ),
    );
  });

  @override
  Future<void> setLocalFilePath(String itemId, String path, {int? fileSize}) =>
      _write(
        itemId,
        DownloadedItemsCompanion(
          localFilePath: Value(path),
          fileSizeBytes: fileSize == null
              ? const Value.absent()
              : Value(fileSize),
        ),
      );

  @override
  Future<void> setImagePaths(
    String itemId, {
    String? poster,
    String? backdrop,
    String? logo,
    String? thumb,
  }) => _write(
    itemId,
    DownloadedItemsCompanion(
      posterPath: poster == null ? const Value.absent() : Value(poster),
      backdropPath: backdrop == null ? const Value.absent() : Value(backdrop),
      logoPath: logo == null ? const Value.absent() : Value(logo),
      thumbPath: thumb == null ? const Value.absent() : Value(thumb),
    ),
  );

  @override
  Future<void> deleteItem(String itemId) async {
    await mutateJob(
      () => invalidateAndDelete(
        itemId,
        expectedGeneration: job?.itemId == itemId ? job!.generation : null,
      ),
    );
  }

  @override
  Future<void> deleteSeriesItems(String seriesId) async {
    await mutateJob(() async {
      final rows = await getSeriesEpisodes(seriesId);
      for (final row in rows) {
        await invalidateAndDelete(
          row.itemId,
          expectedGeneration: row.jobGeneration,
        );
      }
      await invalidateAndDelete(seriesId);
    });
  }

  @override
  Future<void> deleteSeasonItems(String seasonId) async {
    await mutateJob(() async {
      final rows = await getSeasonEpisodes(seasonId);
      for (final row in rows) {
        await invalidateAndDelete(
          row.itemId,
          expectedGeneration: row.jobGeneration,
        );
      }
      await invalidateAndDelete(seasonId);
    });
  }

  @override
  Future<void> deleteAllItems() async {
    await mutateJob(() async {
      for (final row in await getItems()) {
        await invalidateAndDelete(
          row.itemId,
          expectedGeneration: row.jobGeneration,
        );
      }
    });
  }

  @override
  Future<void> addMediaStreams(
    String itemId,
    List<Map<String, dynamic>> streams,
  ) async {
    await mutateJob(() async {
      final row = await _rawItem(itemId);
      if (row == null || streams.isEmpty) return;
      final raw = rowToRawData(row);
      List<dynamic> append(Object? value) {
        final existing = [...(value as List? ?? [])];
        final indices = existing
            .whereType<Map>()
            .map((s) => s['Index'])
            .toSet();
        return [
          ...existing,
          ...streams.where((s) => !indices.contains(s['Index'])),
        ];
      }

      raw['MediaStreams'] = append(raw['MediaStreams']);
      final sources = raw['MediaSources'] as List?;
      if (sources != null && sources.isNotEmpty && sources.first is Map) {
        final first = sources.first as Map;
        first['MediaStreams'] = append(first['MediaStreams']);
      }
      await _write(
        itemId,
        DownloadedItemsCompanion(metadataJson: Value(jsonEncode(raw))),
      );
    });
  }

  Future<List<DownloadedItem>> allDeviceRows() => super.getItems();

  /// Storage limit is device-wide; the visible list is server-scoped.
  @override
  Future<int> getTotalStorageUsed() async {
    var bytes = 0;
    for (final row in await super.getItems(onlyCompleted: true)) {
      bytes += await physicalSize(row);
    }
    return bytes;
  }

  static Future<int> physicalSize(DownloadedItem row) async {
    final path = row.localFilePath;
    if (path == null) return row.fileSizeBytes;
    final file = File(path);
    if (!await file.exists()) return 0;
    var result = await file.length();
    final prefix = '${p.basenameWithoutExtension(path)}_sub_';
    await for (final entity in file.parent.list()) {
      if (entity is File && p.basename(entity.path).startsWith(prefix)) {
        result += await entity.length();
      }
    }
    return result;
  }
}
