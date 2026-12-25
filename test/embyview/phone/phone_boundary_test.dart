import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _importRe = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''', multiLine: true);

void main() {
  test('C2.2 手机端边界：禁止 import data/，且仅 *_view.dart 与 phone_host.dart 可 import 有状态的页面逻辑', () {
    final root = Directory('lib/embyview/ui/phone');
    final files = root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();

    final violations = <String>[];
    for (final file in files) {
      final path = file.path.replaceAll('\\', '/');
      // 仅 *_view.dart、phone_host.dart（持有共用 HomeCache）与
      // phone_player_page.dart（持有播放器共用逻辑）允许依赖 *_logic.dart。
      // 纯规则和状态（playback_rules、*_state 等）谁都能用，不然只能各抄一份。
      final canImportLogic = path.endsWith('_view.dart') ||
          path.endsWith('/phone_host.dart') ||
          path.endsWith('/phone_player_page.dart');
      final content = file.readAsStringSync();
      for (final m in _importRe.allMatches(content)) {
        final target = m.group(1)!;
        if (target.contains('embyview/data/') || target.contains('/data/')) {
          violations.add('$path imports data: $target');
        }
        if (!canImportLogic && target.contains('/logic/') && target.endsWith('_logic.dart')) {
          violations.add('$path imports logic: $target');
        }
      }
    }

    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
