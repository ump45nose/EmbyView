import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _root = 'lib/embyview';
final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

Iterable<File> _files(String folder) =>
    Directory('$_root/$folder')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

String _code(File file) => file
    .readAsStringSync()
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');

void main() {
  test('页面逻辑、数据和契约不引用界面', () {
    final offenders = <String>[];
    for (final folder in ['logic', 'data', 'contracts']) {
      for (final file in _files(folder)) {
        for (final match in _directive.allMatches(_code(file))) {
          final target = match[1]!;
          final path = file.uri.resolve(target).path;
          if (path.contains('/embyview/ui/')) {
            offenders.add('${file.path} → $target');
          }
        }
      }
    }
    expect(offenders, isEmpty, reason: '将共用数据和规则放到契约或逻辑层');
  });

  test('界面和页面逻辑统一使用 remainingLabel', () {
    final remaining = RegExp(r'''剩\s*[^'"\n]*(?:分钟|小时)''');
    final offenders = <String>[];
    for (final file in [..._files('ui'), ..._files('logic')]) {
      final path = file.path;
      if (path == '$_root/logic/shared/playback_rules.dart' ||
          path.contains('/preview/') ||
          path.contains('/gallery/')) {
        continue;
      }
      for (final match in remaining.allMatches(_code(file))) {
        offenders.add('$path → ${match[0]}');
      }
    }
    expect(offenders, isEmpty, reason: '请用 remainingLabel 格式化剩余时间');
  });

  test('单片片长只由 runtimeLabel 写', () {
    // 合集页把多部的分钟数相加（取不到时记 0），那是总和，不是单片片长。
    final minutes = RegExp(
      r'\bcard\.duration[!?]*\.in(?:Minutes|Seconds)\b(?!\s*:\s*0\))',
    );
    expect(
      [
        for (final file in [..._files('ui'), ..._files('logic')])
          if (file.path != '$_root/logic/shared/playback_rules.dart' &&
              !file.path.contains('/preview/') &&
              !file.path.contains('/gallery/') &&
              minutes.hasMatch(_code(file)))
            file.path,
      ],
      isEmpty,
      reason: '请用 runtimeLabel 写片长',
    );
  });

  test('有没有下一项只看 hasNextItem', () {
    final next = RegExp(r'\.nextEpisode\s*[!=]=\s*null');
    expect(
      [
        for (final file in [..._files('ui'), ..._files('logic')])
          if (next.hasMatch(_code(file))) file.path,
      ],
      isEmpty,
      reason: '请用 PlaybackSnapshot.hasNextItem 或 creditsCountingDown',
    );
  });

  test('界面按下载状态判断结果，不匹配提示文字', () {
    final messageCheck = RegExp(
      r'''(?:\.(?:contains|startsWith|endsWith)\s*\(|[!=]=)\s*['"][^'"\n]*(?:已加入下载|已下载|等 Wi-Fi)''',
    );
    expect(
      [
        for (final file in _files('ui'))
          if (messageCheck.hasMatch(_code(file))) file.path,
      ],
      isEmpty,
      reason: '请用下载结果的状态决定是否显示「去查看」',
    );
  });

  test('首页货架的先后只由 orderedHomeShelves 决定', () {
    final shelf = RegExp(
      r'(?:\.(?:recentMovies|documentaries)|\b(?:home|data)[!?]?\.(?:series|anime|collections))\b',
    );
    final offenders = [
      for (final file in [..._files('ui'), ..._files('logic')])
        if (file.path != '$_root/logic/home/home_state.dart' &&
            // 开发用的播放器预览只挑电影，与货架先后无关。
            !file.path.endsWith('/player_gallery_preview_loader.dart') &&
            shelf.hasMatch(_code(file).replaceAll(RegExp(r'ZoneKind\.\w+'), '')))
          file.path,
    ];
    expect(offenders, isEmpty, reason: '请遍历 orderedHomeShelves，不要在页面里自己排货架');
  });
}
