@TestOn('mac-os')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs the Mac player's own rule for showing the second subtitle together with
/// the first one. Times are seconds.
void main() {
  late Directory temp;
  late String tool;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('subtitle_timing_');
    final main = File('${temp.path}/main.swift');
    await main.writeAsString('''
import Foundation
let input = try! JSONDecoder().decode([[[Double]]].self, from: Data(CommandLine.arguments[1].utf8))
let tracks = input.map { \$0.map { SubtitleSpan(start: \$0[0], end: \$0[1]) } }
let result = SecondarySubtitleTiming.aligned(tracks[1], to: tracks[0])
print(String(data: try! JSONEncoder().encode(result.map { [\$0.start, \$0.end] }), encoding: .utf8)!)
''');
    tool = '${temp.path}/timing';
    final build = await Process.run('xcrun', [
      'swiftc', '-o', tool,
      'macos/Runner/Playback/SecondarySubtitleTiming.swift', main.path,
    ]);
    expect(build.exitCode, 0, reason: '${build.stderr}');
  });
  tearDownAll(() => temp.delete(recursive: true));

  Future<List<List<double>>> aligned(List<List<double>> first, List<List<double>> second) async {
    final run = await Process.run(tool, [jsonEncode([first, second])]);
    expect(run.exitCode, 0, reason: '${run.stderr}');
    return [
      for (final line in jsonDecode(run.stdout as String) as List)
        [for (final time in line as List) (time as num).toDouble()],
    ];
  }

  test('a late or early line shows and hides with its counterpart', () async {
    expect(
      await aligned([[17.98, 20.14], [20.14, 21.81]], [[18.10, 20.35], [20.35, 21.86]]),
      [[17.98, 20.14], [20.14, 21.81]],
    );
  });

  test('two lines under one sentence still follow each other', () async {
    expect(
      await aligned([[42.38, 45.17]], [[42.29, 43.42], [43.42, 44.60]]),
      [[42.38, 43.42], [43.42, 45.17]],
    );
  });

  test('a line does not stay on alone, but is not cut into the next sentence', () async {
    expect(await aligned([[207.33, 208.88]], [[207.67, 209.92]]), [[207.33, 208.88]]);
    expect(await aligned([[14.51, 16.18], [16.23, 19.39]], [[15.02, 17.40]]), [[14.51, 17.40]]);
  });

  test('a line lasts as long as the longest of several speakers', () async {
    expect(await aligned([[10, 13], [11, 12]], [[10, 13]]), [[10, 13]]);
    expect(await aligned([[10, 13], [11, 12]], [[10.4, 12.5]]), [[10, 13]]);
  });

  test('one line for two sentences spans both', () async {
    expect(await aligned([[348.10, 349.14], [349.14, 351.18]], [[348.51, 351.00]]), [[348.10, 351.18]]);
  });

  test('a line without a clear counterpart keeps its own time', () async {
    // No overlap, a slight overlap, edges too far apart, and halfway between two.
    expect(await aligned([[10, 12]], [[12.5, 14]]), [[12.5, 14]]);
    expect(await aligned([[213.09, 214.96]], [[214.30, 217.84]]), [[214.30, 217.84]]);
    expect(await aligned([[10, 20]], [[13, 16]]), [[13, 16]]);
    expect(await aligned([[1, 2], [2, 3]], [[1.5, 2.5]]), [[1.5, 2.5]]);
    expect(await aligned([[10.30, 11.10], [11.10, 11.90]], [[10.70, 11.50]]), [[10.70, 11.50]]);
    expect(await aligned([], [[1, 2]]), [[1, 2]]);
  });

  test('lines shown together stay together, and none is lost or reordered', () async {
    expect(
      await aligned([[5, 8]], [[5.4, 7.5], [5.4, 7.5]]),
      [[5, 8], [5, 8]],
    );
    final result = await aligned([[1, 3], [3, 5]], [[3.2, 4.6], [1.3, 3.1]]);
    expect(result, [[3, 5], [1, 3]]);
  });
}
