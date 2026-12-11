import 'dart:convert';

import 'package:drift/drift.dart';

part 'offline_database.g.dart';

extension DownloadedItemMetadata on DownloadedItem {
  Map<String, dynamic> get parsedMetadata {
    try {
      final raw = jsonDecode(metadataJson);
      if (raw is Map<String, dynamic>) return raw;
    } catch (_) {}
    return const {};
  }
}

class DownloadedItems extends Table {
  TextColumn get itemId => text()();
  TextColumn get serverId => text()();
  TextColumn get type => text()();
  TextColumn get name => text()();
  TextColumn get localFilePath => text().nullable()();
  TextColumn get metadataJson => text()();
  TextColumn get posterPath => text().nullable()();
  TextColumn get backdropPath => text().nullable()();
  TextColumn get logoPath => text().nullable()();
  TextColumn get thumbPath => text().nullable()();
  IntColumn get downloadStatus => integer()();
  // EmbyView: device-owned generation, separate from per-user playback.
  IntColumn get jobGeneration => integer().withDefault(const Constant(0))();
  BoolColumn get phoneProgressMigrated =>
      boolean().withDefault(const Constant(false))();
  RealColumn get downloadProgress => real().withDefault(const Constant(0.0))();
  TextColumn get errorMessage => text().nullable()();
  IntColumn get fileSizeBytes => integer().withDefault(const Constant(0))();
  IntColumn get playbackPositionTicks =>
      integer().withDefault(const Constant(0))();
  BoolColumn get progressSynced =>
      boolean().withDefault(const Constant(true))();
  DateTimeColumn get downloadedAt => dateTime().nullable()();
  TextColumn get qualityPreset =>
      text().withDefault(const Constant('original'))();
  TextColumn get seriesId => text().nullable()();
  TextColumn get seasonId => text().nullable()();
  TextColumn get seriesName => text().nullable()();
  TextColumn get seasonName => text().nullable()();
  IntColumn get indexNumber => integer().nullable()();
  IntColumn get parentIndexNumber => integer().nullable()();

  /// Who queued the download: `manual` for the user, `auto` for an
  /// auto-download subscription. Only auto rows are ever removed by the
  /// subscription's delete-after-watched rule.
  TextColumn get downloadSource =>
      text().withDefault(const Constant('manual'))();

  @override
  Set<Column> get primaryKey => {itemId, serverId};
}

/// A series the user asked to keep downloading new episodes for. One row per
/// series per server account; the keep/delete rules are global preferences.
class AutoDownloadSubscriptions extends Table {
  TextColumn get seriesId => text()();
  TextColumn get serverId => text()();
  TextColumn get userId => text()();
  TextColumn get seriesName => text()();
  TextColumn get qualityPreset => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get lastCheckedAt => dateTime().nullable()();
  IntColumn get lastQueuedCount => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column> get primaryKey => {seriesId, serverId, userId};
}

// EmbyView: keep the generation even after deleting the download row (ABA).
class PhoneJobEpochs extends Table {
  TextColumn get serverId => text()();
  TextColumn get itemId => text()();
  IntColumn get generation => integer()();
  @override
  Set<Column> get primaryKey => {serverId, itemId};
}

// EmbyView: downloads belong to the device; playback progress belongs to
// each authenticated user independently. Store a playback snapshot so a
// pending record remains pushable even if its media has been deleted.
class PhonePlaybackRecords extends Table {
  TextColumn get serverId => text()();
  TextColumn get itemId => text()();
  TextColumn get userId => text()();
  TextColumn get snapshotJson => text()();
  BoolColumn get synced => boolean()();
  @override
  Set<Column> get primaryKey => {serverId, itemId, userId};
}

@DriftDatabase(
  tables: [
    DownloadedItems,
    AutoDownloadSubscriptions,
    PhoneJobEpochs,
    PhonePlaybackRecords,
  ],
)
class OfflineDatabase extends _$OfflineDatabase {
  OfflineDatabase(super.e);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await _tolerateExisting(
          () => m.addColumn(downloadedItems, downloadedItems.downloadSource),
        );
        await _tolerateExisting(() => m.createTable(autoDownloadSubscriptions));
      }
      if (from < 3) {
        await _tolerateExisting(
          () => m.addColumn(downloadedItems, downloadedItems.jobGeneration),
        );
        await _tolerateExisting(
          () => m.addColumn(
            downloadedItems,
            downloadedItems.phoneProgressMigrated,
          ),
        );
        await _tolerateExisting(() => m.createTable(phoneJobEpochs));
        await _tolerateExisting(() => m.createTable(phonePlaybackRecords));
      }
    },
  );

  /// Runs one migration step, letting through only the failure that says the
  /// column or table is already there. A database from before the schema was
  /// versioned can already carry both, and adding them again throws.
  ///
  /// Anything else has to surface. Drift marks the upgrade done either way, so
  /// swallowing a locked file or a full disk would leave the schema half built
  /// and turn a startup failure into a query that fails much later with
  /// nothing to point at. The match is on the message because the database
  /// runs on a background isolate, which wraps whatever sqlite threw.
  static Future<void> _tolerateExisting(Future<void> Function() step) async {
    try {
      await step();
    } catch (e) {
      final message = e.toString().toLowerCase();
      if (!message.contains('duplicate column name') &&
          !message.contains('already exists')) {
        rethrow;
      }
    }
  }
}
