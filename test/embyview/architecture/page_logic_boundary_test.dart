// 结构检查：界面（lib/embyview/ui/，含 tv/ 与 phone/）只写外观，
// 不直接调用数据门面（EmbyViewData、WallListing、EmbyViewAccounts，以及
// lib/embyview/data/ 下的实现）去加载或写数据，只能经页面逻辑层。
//
// 还没迁移的文件列在 _pending 里，迁一页删一页；迁完后仍留在清单里的条目
// 也会让检查失败，保证清单只减不增。约定见仓库 AGENTS.md。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _uiRoot = 'lib/embyview/ui';
const _dataRoot = 'lib/embyview/data/';

/// 永久例外：只定义会话身份、不取数据的接线文件。
const _wiring = <String, String>{
  'shell/ev_scope.dart': '播完事件按数据门面实例判断归属，只比较身份不调用',
};

/// 待迁移：按页面逻辑分组，迁完一组就删掉对应条目。
const _pending = <String, String>{
  // 首页
  'home/ev_home_page.dart': '首页',
  'tv/home/ev_tv_home_page.dart': '首页',
  'tv/home/ev_tv_home_support.dart': '首页',
  // 分区墙与分区
  'wall/ev_wall_page.dart': '分区墙',
  'tv/wall/ev_tv_wall_page.dart': '分区墙',
  'zone/ev_zone_page.dart': '分区',
  'tv/home/ev_tv_zone_page.dart': '分区',
  // 详情
  'detail/ev_detail_page.dart': '详情',
  'tv/detail/ev_tv_detail_page.dart': '详情',
  // 合集、演员、搜索
  'collection/ev_collection_page.dart': '合集',
  'tv/collection/ev_tv_collection_page.dart': '合集',
  'person/ev_person_page.dart': '演员',
  'tv/person/ev_tv_person_page.dart': '演员',
  'search/ev_search_page.dart': '搜索',
  'tv/search/ev_tv_search_page.dart': '搜索',
  // 谁在看、设置
  'users/ev_users_page.dart': '谁在看',
  'tv/users/ev_tv_users_page.dart': '谁在看',
  'settings/ev_settings_page.dart': '设置',
  'settings/ev_zone_editor.dart': '设置',
  'settings/ev_settings_sections.dart': '设置（版本信息、诊断导出）',
  'tv/settings/ev_tv_settings_page.dart': '设置',
  'tv/settings/ev_tv_settings_account_pane.dart': '设置',
  'tv/settings/ev_tv_settings_sub_ai_panes.dart': '设置（版本信息、诊断导出）',
  'tv/settings/ev_tv_settings_zone_editor.dart': '设置',
  // 播放器（会话控制部分）
  'player/ev_player_page.dart': '播放器',
  'player/sheet/ev_player_person_overlay.dart': '播放器',
  'tv/player/drawer/ev_tv_chapters_cast_drawers.dart': '播放器',
  'tv/player/drawer/ev_tv_episodes_drawer.dart': '播放器',
  'tv/player/drawer/ev_tv_person_modal.dart': '播放器',
  'tv/player/panel/ev_tv_right_play_tab.dart': '播放器',
  // TV QA 验收入口
  'tv/qa/ev_tv_qa.dart': 'TV QA 验收入口',
  // 外壳：登录态路由、退出、播完刷新、背景音乐、屏保
  'shell/ev_shell.dart': '外壳',
  'shell/ev_player.dart': '外壳',
  'shell/ev_avatar_menu.dart': '外壳',
  'shell/ev_screensaver.dart': '外壳',
  'stage/immersion.dart': '外壳',
  'tv/shell/ev_tv_app.dart': '外壳',
  'tv/shell/ev_tv_shell_host.dart': '外壳',
  'tv/shell/ev_tv_avatar_menu.dart': '外壳',
  'tv/saver/ev_tv_screensaver.dart': '外壳',
  // Mac 独有入口
  'palette/ev_command_palette.dart': 'Mac 命令面板',
  'quicklook/ev_quicklook.dart': 'Mac 快速预览',
};

final _facadeType = RegExp(r'\b(EmbyViewData|WallListing|EmbyViewAccounts)\b');
final _facadeAccess = RegExp(r'\w*(?:[Ss]ervices|svc)\s*[?!]?\s*\.\s*(data|accounts)\b');
final _import = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''', multiLine: true);
final _blockComment = RegExp(r'/\*[\s\S]*?\*/');
final _lineComment = RegExp(r'(^|[^:])//.*$', multiLine: true);

/// 返回一个界面文件里所有直连数据门面的位置（行号: 内容）。
List<String> _violations(File file) {
  final source = file.readAsStringSync();
  final code = source
      .replaceAllMapped(_blockComment, (m) => '\n' * '\n'.allMatches(m[0]!).length)
      .replaceAllMapped(_lineComment, (m) => m[1]!);
  final found = <String>[];
  final lines = code.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final hit = _facadeType.firstMatch(line) ?? _facadeAccess.firstMatch(line);
    if (hit != null) found.add('${i + 1}: ${hit[0]}');
  }
  for (final m in _import.allMatches(code)) {
    final target = m[1]!;
    final resolved = target.startsWith('package:moonfin/')
        ? 'lib/${target.substring('package:moonfin/'.length)}'
        : target.startsWith('package:') || target.startsWith('dart:')
            ? null
            : File('${file.parent.path}/$target').uri.normalizePath().path;
    if (resolved != null && resolved.contains(_dataRoot)) found.add('import $target');
  }
  return found;
}

void main() {
  final root = Directory(_uiRoot);
  final files = {
    for (final f in root.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
      f.path.substring(_uiRoot.length + 1): f,
  };

  test('界面不直接调用数据门面，只经页面逻辑层', () {
    final offenders = <String>[];
    for (final MapEntry(key: path, value: file) in files.entries) {
      if (_wiring.containsKey(path) || _pending.containsKey(path)) continue;
      final hits = _violations(file);
      if (hits.isNotEmpty) offenders.add('$_uiRoot/$path\n    ${hits.join('\n    ')}');
    }
    expect(
      offenders,
      isEmpty,
      reason: '这些界面文件直接调用了数据门面。把取数据、写数据和播完刷新放进页面逻辑层，'
          '界面只读状态、发操作（见 AGENTS.md「页面逻辑层」）：\n${offenders.join('\n')}',
    );
  });

  test('允许清单只减不增：迁完的页面要从清单里删掉', () {
    final stale = <String>[
      for (final path in {..._wiring.keys, ..._pending.keys})
        if (files[path] == null || _violations(files[path]!).isEmpty) '$_uiRoot/$path',
    ];
    expect(stale, isEmpty, reason: '这些文件已不存在或已不再直连数据门面，请从 page_logic_boundary_test.dart 的清单中删除：\n${stale.join('\n')}');
  });
}
