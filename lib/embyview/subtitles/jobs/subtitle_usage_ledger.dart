import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../contracts/common.dart';
import '../../contracts/internal/media_directory.dart';
import '../../contracts/subtitles.dart';
import '../ai/subtitle_ai_types.dart';
import 'subtitle_job_files.dart';

final class SubtitleBudgetBlocked extends EmbyViewFailure {
  const SubtitleBudgetBlocked(super.reason, BudgetState state)
    : super(
        retryable: true,
        code: state == BudgetState.unknown ? 'subtitle_budget_unknown' : 'subtitle_budget_exceeded',
      );
}

final class SubtitleUsageLedger {
  SubtitleUsageLedger({
    required this.localDirectory,
    required this.mediaDirectory,
    required this.machineName,
    required this.budgetMicros,
    required this.checkGeneration,
    this.translationMetered,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    if (machineName.isEmpty ||
        machineName == '.' ||
        machineName == '..' ||
        machineName.contains(RegExp(r'[/\\:\x00-\x1f]'))) {
      throw ArgumentError('Invalid usage ledger machine name');
    }
  }

  final Directory localDirectory;
  final MediaDirectoryProvider mediaDirectory;
  final String machineName;
  final int Function() budgetMicros;
  final FutureOr<void> Function() checkGeneration;
  final bool Function()? translationMetered;
  final DateTime Function() _clock;
  final _serial = SubtitleJobSerial();
  final _episodeZoneKey = Object();
  final _reserved = <String, int>{};
  Completer<void> _settled = Completer<void>();
  Set<String>? _dirtyMonths;
  String? _sharedIdentity;

  String get _month {
    final date = _clock().toUtc();
    return '${date.year}-${date.month.toString().padLeft(2, '0')}';
  }

  Directory get _local => Directory(p.join(localDirectory.path, 'usage'));
  File _localFile(String month) => File(p.join(_local.path, '$month.json'));
  Future<AiUsage> usage() => _serial.run(() => _usage(_month));

  Future<(BudgetState, String?)> episodeBudget() async {
    try {
      await checkGeneration();
    } on EmbyViewFailure catch (failure) {
      return (
        failure.code == 'subtitle_ai_credentials' ? BudgetState.missingCredentials : BudgetState.unknown,
        failure.reason,
      );
    }
    if (translationMetered?.call() == false) return (BudgetState.available, null);
    return _budget(await usage());
  }

  (BudgetState, String?) _budget(AiUsage current) {
    if (current.state != AiUsageState.available) {
      return (BudgetState.unknown, current.reason);
    }
    if (current.usedMicros! >= current.budgetMicros) {
      return (BudgetState.exceeded, '已达到本月 AI 字幕预算。');
    }
    return (BudgetState.available, null);
  }

  /// Associates requests with the episode for the completed-episode average.
  Future<T> duringEpisode<T>(String episode, Future<T> Function() run, {Future<void> Function()? checkAuthorization}) =>
      runZoned(run, zoneValues: {_episodeZoneKey: (id: episode, checkAuthorization: checkAuthorization)});

  Future<T> charge<T>(int estimatedCostMicros, Future<SubtitleAiCharge<T>> Function() invoke) async {
    if (estimatedCostMicros < 0) throw ArgumentError.value(estimatedCostMicros);
    final episode = Zone.current[_episodeZoneKey] as ({String id, Future<void> Function()? checkAuthorization})?;
    late String month;
    while (true) {
      Future<void>? wait;
      await _serial.run(() async {
        month = _month;
        if (estimatedCostMicros == 0) {
          await _readLocal(month);
          return;
        }
        final usage = await _usage(month);
        final (state, reason) = _budget(usage);
        if (state != BudgetState.available) throw SubtitleBudgetBlocked(reason!, state);
        final reserved = _reserved[month] ?? 0;
        // The existing budget permits one final call to cross the limit. While
        // others are outstanding, admit another only when both estimates fit.
        if (reserved > 0 && usage.usedMicros! + reserved + estimatedCostMicros > usage.budgetMicros) {
          wait = _settled.future;
        } else {
          _reserved[month] = reserved + estimatedCostMicros;
        }
      });
      if (wait == null) break;
      await wait;
    }
    try {
      await episode?.checkAuthorization?.call();
      final response = await invoke();
      await _serial.run(() async {
        final own = await _readLocal(month);
        final requestId = response.requestId?.trim();
        final id = requestId == null || requestId.isEmpty ? const Uuid().v4() : requestId;
        final key = response.unmetered ? 'unmetered:$id' : id;
        own.calls.putIfAbsent(
          key,
          () => (response.costMicros >= 0 ? response.costMicros : estimatedCostMicros, episode?.id),
        );
        await _writeLocal(month, own);
        await _sync();
      });
      return response.value;
    } finally {
      if (estimatedCostMicros > 0) {
        await _serial.run(() async {
          final remaining = _reserved[month]! - estimatedCostMicros;
          if (remaining == 0) {
            _reserved.remove(month);
          } else {
            _reserved[month] = remaining;
          }
          final previous = _settled;
          _settled = Completer<void>();
          previous.complete();
        });
      }
    }
  }

  Future<void> completeEpisode(String episode) => _serial.run(() async {
    final month = _month;
    final own = await _readLocal(month);
    if (own.completed.add(episode)) await _writeLocal(month, own);
    await _sync();
  });

  Future<_UsageRecords> _readLocal(String month) async => _UsageRecords.fromJson(await readJobJson(_localFile(month)));
  Future<Set<String>> _dirty() async => _dirtyMonths ??= {
    if (await _local.exists())
      await for (final file in _local.list(followLinks: false))
        if (file is File && RegExp(r'^\d{4}-\d{2}\.json$').hasMatch(p.basename(file.path)))
          p.basenameWithoutExtension(file.path),
  };

  Future<void> _writeLocal(String month, _UsageRecords records) async {
    final dirty = await _dirty();
    await _local.create(recursive: true);
    await writeJobJson(_localFile(month), records.toJson());
    dirty.add(month);
  }

  Future<String> _sharedMonth(MediaDirectory root, String month) async {
    var path = '';
    for (final part in ['.embyview', 'usage', month]) {
      path = p.posix.join(path, part);
      final type = await root.type(path);
      if (type == MediaEntryKind.missing) {
        await root.createDirectory(path);
      } else if (type != MediaEntryKind.directory) {
        throw const FormatException('Invalid subtitle usage directory');
      }
    }
    return path;
  }

  Future<_UsageRecords> _readShared(MediaDirectory root, String path) async {
    final type = await root.type(path);
    if (type == MediaEntryKind.missing) return _UsageRecords();
    if (type != MediaEntryKind.file) throw const FormatException('Invalid subtitle usage file');
    return _UsageRecords.fromJson(jsonDecode(utf8.decode(await root.read(path))) as Map<String, dynamic>);
  }

  Future<void> _sync() async {
    try {
      final root = await mediaDirectory();
      if (_sharedIdentity != root.authorizationIdentity) {
        _sharedIdentity = root.authorizationIdentity;
        _dirtyMonths = null;
      }
      final dirty = await _dirty();
      for (final month in dirty.toList()) {
        final directory = await _sharedMonth(root, month);
        final file = p.posix.join(directory, '$machineName.json');
        final own = await _readLocal(month);
        final remote = await _readShared(root, file);
        if (remote.merge(own)) await root.writeAtomic(file, Uint8List.fromList(utf8.encode(jsonEncode(remote.toJson()))));
        dirty.remove(month);
      }
    } on Exception {
      // The local copy remains queued for the next successful refresh.
    }
  }

  Future<AiUsage> _usage(String month) async {
    AiUsage result(AiUsageState state, _UsageRecords? records, [String? reason]) {
      final completed = records?.completed ?? const <String>{};
      final calls = records?.calls.values;
      int sum(Iterable<(int, String?)> rows) => rows.fold(0, (total, call) => total + call.$1);
      return AiUsage(
        month: month,
        state: state,
        budgetMicros: budgetMicros(),
        usedMicros: calls == null ? null : sum(calls),
        completedEpisodes: completed.length,
        unmeteredCalls: records?.calls.keys.where((key) => key.startsWith('unmetered:')).length ?? 0,
        averageEpisodeMicros: completed.isEmpty
            ? null
            : sum(calls!.where((call) => completed.contains(call.$2))) ~/ completed.length,
        reason: reason,
      );
    }

    final _UsageRecords local;
    try {
      local = await _readLocal(month);
    } on Exception {
      return result(AiUsageState.unavailable, null, '无法读取本机 AI 用量。');
    }
    await _sync();
    try {
      final total = _UsageRecords()..merge(local);
      final root = await mediaDirectory();
      final directory = await _sharedMonth(root, month);
      for (final entry in await root.list(directory)) {
        if (p.posix.extension(entry.name) != '.json') continue;
        if (entry.kind != MediaEntryKind.file) throw const FormatException('Invalid subtitle usage file');
        total.merge(await _readShared(root, p.posix.join(directory, entry.name)));
      }
      return result(AiUsageState.available, total);
    } on Exception {
      return result(AiUsageState.localOnly, local, '暂时无法读取 NAS 共享用量。');
    }
  }
}

final class _UsageRecords {
  _UsageRecords();
  factory _UsageRecords.fromJson(Map<String, dynamic>? data) {
    final result = _UsageRecords();
    if (data == null) return result;
    if (data['calls'] case final Map<String, dynamic> calls) {
      for (final row in calls.entries) {
        if (row.value case [final int cost, final String? episode] when cost >= 0) {
          result.calls[row.key] = (cost, episode);
        } else {
          throw const FormatException('Invalid AI usage call');
        }
      }
      if (data['completed'] case final List rows when rows.every((row) => row is String)) {
        result.completed.addAll(rows.cast<String>());
        return result;
      }
    }
    throw const FormatException('Invalid AI usage ledger');
  }

  final calls = <String, (int, String?)>{};
  final completed = <String>{};
  bool merge(_UsageRecords other) {
    var changed = false;
    for (final row in other.calls.entries) {
      final original = calls[row.key];
      if (original == null || row.value.$1 > original.$1 || original.$2 == null && row.value.$2 != null) {
        final cost = original == null || row.value.$1 >= original.$1 ? row.value.$1 : original.$1;
        calls[row.key] = (cost, original?.$2 ?? row.value.$2);
        changed = true;
      }
    }
    for (final episode in other.completed) {
      if (completed.add(episode)) changed = true;
    }
    return changed;
  }

  Map<String, dynamic> toJson() => {
    'calls': {
      for (final row in calls.entries) row.key: [row.value.$1, row.value.$2],
    },
    'completed': completed.toList(),
  };
}
