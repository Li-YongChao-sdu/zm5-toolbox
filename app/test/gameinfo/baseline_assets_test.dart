import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zm5/gameinfo/cg1.dart';

import 'repo_root.dart';

/// 内置资产（`app/assets/gameinfo/`）的边界。
///
/// 新方案：程序离线本就不可用（必须联网登录），所以 **hotTables 不再内置**，
/// 运行时完全靠在线快照；内置只留在线没有的 generatedTables + `_meta.json`。
/// 用文件系统直接检查（rootBundle 在测试环境读不到真实文件，会假绿）。
void main() {
  final dir = Directory(p.join(repoRoot().path, 'app', 'assets', 'gameinfo'));

  Map<String, Object?>? readJson(String name) {
    final f = File(p.join(dir.path, '$name.json'));
    if (!f.existsSync()) return null;
    try {
      final v = jsonDecode(f.readAsStringSync());
      return v is Map ? v.cast<String, Object?>() : null;
    } on Object {
      return null;
    }
  }

  test('每张生成物表都内置且解析成表', () {
    final missing = <String>[];
    for (final t in Cg1Bundle.generatedTables) {
      final v = readJson(t);
      if (v == null || v.isEmpty) missing.add(t);
    }
    expect(missing, isEmpty,
        reason: 'generatedTables 是内置唯一保留的表，必须随包且非空：$missing');
  });

  test('hotTables 不再内置（靠在线快照）', () {
    final built = <String>[];
    for (final t in Cg1Bundle.hotTables) {
      if (File(p.join(dir.path, '$t.json')).existsSync()) built.add(t);
    }
    expect(built, isEmpty,
        reason: '这些 hotTables 仍被内置，与「只留 generated」方案冲突：$built');
  });

  test('hotTables 与 gen_gameinfo.py 的 HOT_TABLES 一致（含 EquRefine）', () {
    // 两边清单必须同步（cg1.dart 注释明说）；历史上加新功能读新表漏白名单，
    // 运行时静默取不到表（如精英「补强化石」漏 EquRefine），测试全绿 —— 这里堵住。
    final py = File(p.join(repoRoot().path, 'swf', 'scripts', 'gen_gameinfo.py'))
        .readAsStringSync();
    final m = RegExp(r'HOT_TABLES = \[(.*?)\]', dotAll: true).firstMatch(py);
    expect(m, isNotNull, reason: 'gen_gameinfo.py 里找不到 HOT_TABLES');
    final pyTables = RegExp('"([A-Za-z_0-9]+)"')
        .allMatches(m!.group(1)!)
        .map((e) => e.group(1)!)
        .toSet();
    final dartTables = Cg1Bundle.hotTables.toSet();
    expect(dartTables.difference(pyTables), isEmpty,
        reason: 'Dart 侧有、Python 快照解码侧没有：${dartTables.difference(pyTables)}');
    expect(pyTables.difference(dartTables), isEmpty,
        reason: 'Python 侧有、Dart 运行时取不到：${pyTables.difference(dartTables)}');
    expect(dartTables, contains('EquRefine'),
        reason: '精英「补强化石」按 series+refineLev 读 EquRefine，漏白名单则恒判不出阶段');
  });

  test('_meta.json 内置（内置版本信息）', () {
    final f = File(p.join(dir.path, '_meta.json'));
    expect(f.existsSync(), isTrue);
    final meta = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    expect(meta['version'], isNotNull);
  });
}
