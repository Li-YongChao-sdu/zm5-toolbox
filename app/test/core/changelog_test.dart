import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/app_version.dart';
import 'package:zm5/core/changelog.dart';

/// 更新日志是**面向普通用户**的说明：不该出现给开发者看的内容。
/// 这几条是典型的「开发相关」词 —— 出现在日志里等于对用户说废话。
const List<String> kJargon = [
  '架构',
  '重构',
  '开发文档',
  '部署说明',
  '内部整理',
  '解析',
];

/// 更新日志：内置资产必须能解析成非空版本列表（设置页「更新日志」靠它），
/// 并且**格式是三段式**（新增功能 / bug修复 / 功能优化）。
///
/// 坏输入一律降级成空列表 —— 日志是锦上添花，读不出来不能让设置页崩。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<String> assetText() => rootBundle.loadString(kChangelogAsset);

  Future<List<String>> versions() async =>
      parseChangelog(await assetText()).map((r) => r.version).toList(
            growable: false,
          );

  test('内置 changelog.json 能解析：版本三段、日期齐全、至少一节有内容', () async {
    final releases = parseChangelog(await assetText());
    expect(releases, isNotEmpty, reason: '至少要有当前版本那一条');

    for (final r in releases) {
      expect(r.version, matches(RegExp(r'^\d+\.\d+\.\d+$')),
          reason: '${r.version} 版本号要形如 x.y.z（精确到三段）');
      expect(r.date, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
          reason: '${r.version} 日期要形如 yyyy-MM-dd');
      expect(r.title.trim(), isNotEmpty, reason: '${r.version} 缺标题');
      expect(r.totalCount, greaterThan(0),
          reason: '${r.version} 三节（新增功能/bug修复/功能优化）至少要有一节有内容');
    }
  });

  test('内置日志每条都是独立一句话，不夹内部黑话 / 提交前缀', () async {
    for (final r in parseChangelog(await assetText())) {
      for (final i in [...r.features, ...r.fixes, ...r.improvements]) {
        expect(i.trim(), isNotEmpty);
        expect(i, isNot(startsWith('feat')),
            reason: '面向用户：不该出现 feat:/fix: 这类提交前缀');
        expect(i, isNot(startsWith('fix')));
        for (final w in kJargon) {
          expect(i.contains(w), isFalse,
              reason: '${r.version}：只写功能变化，别写「$w」这类给开发者看的内容 —— $i');
        }
      }
    }
  });

  test('新版数据一律用 features/fixes/improvements，不留旧的扁平 items', () async {
    final decoded = jsonDecode(await assetText());
    expect(decoded, isA<Map>());
    final raw = (decoded as Map)['releases'];
    expect(raw, isA<List>());
    for (final e in (raw as List).cast<Map<Object?, Object?>>()) {
      expect(e.containsKey('items'), isFalse,
          reason: '${e['version']} 还在用旧格式 items，应拆成三节');
      for (final k in const ['features', 'fixes', 'improvements']) {
        expect(e.containsKey(k), isTrue,
            reason: '${e['version']} 缺 $k —— 三节显式写出来，缺的就是空的');
      }
    }
  });

  test('版本按新→旧、首条 = 当前版本（kAppVersion）', () async {
    final vs = await versions();
    expect(vs.first, kAppVersion,
        reason: '日志首条就是当前版本（与 app_version.dart 一致）—— UI 顺序渲染不做二次排序');
    expect(vs.toSet().length, vs.length, reason: '版本号不重复');
    for (var i = 1; i < vs.length; i++) {
      expect(_compare(vs[i - 1], vs[i]), greaterThan(0),
          reason: '${vs[i - 1]} 应比 ${vs[i]} 新（列表必须倒序）');
    }
  });

  test('loadChangelog 走 assets 读到同样的内容', () async {
    final fromAsset = await loadChangelog();
    expect(fromAsset.length, parseChangelog(await assetText()).length);
    expect(fromAsset.first.version, parseChangelog(await assetText()).first.version);
  });

  test('三节字段分别解析到 features / fixes / improvements', () {
    final text = jsonEncode({
      'releases': [
        {
          'version': '1.2.0',
          'date': '2026-10-14',
          'title': '三节',
          'features': ['加了甲', '加了乙'],
          'fixes': ['修了丙'],
          'improvements': ['优化了丁'],
        },
      ],
    });
    final r = parseChangelog(text).single;
    expect(r.features, ['加了甲', '加了乙']);
    expect(r.fixes, ['修了丙']);
    expect(r.improvements, ['优化了丁']);
    expect(r.totalCount, 4);
  });

  test('旧格式（只有 items）仍能读，一律算作「功能优化」', () {
    final text = jsonEncode({
      'releases': [
        {
          'version': '1.0.0',
          'date': '2026-10-14',
          'title': '旧写法',
          'items': ['老条目一', '老条目二'],
        },
      ],
    });
    final r = parseChangelog(text).single;
    expect(r.features, isEmpty);
    expect(r.fixes, isEmpty);
    expect(r.improvements, ['老条目一', '老条目二']);
  });

  test('坏输入 → 空列表，不抛', () {
    expect(parseChangelog('不是 JSON'), isEmpty);
    expect(parseChangelog('[]'), isEmpty, reason: '顶层不是对象');
    expect(parseChangelog('{"releases": "x"}'), isEmpty, reason: 'releases 不是数组');
    expect(parseChangelog('{"releases": [1, "x", null]}'), isEmpty,
        reason: '元素不是对象全部跳过');
    expect(parseChangelog('{}'), isEmpty);
    expect(parseChangelog(''), isEmpty);
  });

  test('缺字段 / 字段类型不符的条目被跳过，其余照收', () {
    final text = jsonEncode({
      'releases': [
        {
          'version': '1.0.0',
          'date': '2026-10-14',
          'title': '好条目',
          'features': ['a'],
        },
        {'version': '1.0.1', 'title': '缺日期'},
        {'date': '2026-10-14', 'title': '缺版本'},
        {
          'version': '1.0.2',
          'date': '2026-10-14',
          'title': '三节类型不对',
          'features': 'x',
          'fixes': 42,
          'improvements': [null, 1, '  ', 'ok'],
        },
      ],
    });
    final rs = parseChangelog(text);
    expect(rs.map((r) => r.version), ['1.0.0', '1.0.2']);
    final bad = rs.last;
    expect(bad.features, isEmpty, reason: 'features 不是数组 → 空列表，不抛');
    expect(bad.fixes, isEmpty, reason: 'fixes 不是数组 → 空列表，不抛');
    expect(bad.improvements, ['ok'], reason: '非字符串 / 空白项丢掉，剩下的照收');
  });
}

/// 三段版本号比较：`a > b` 返回正数。
int _compare(String a, String b) {
  final x = a.split('.').map(int.parse).toList(growable: false);
  final y = b.split('.').map(int.parse).toList(growable: false);
  for (var i = 0; i < 3; i++) {
    final d = x[i] - y[i];
    if (d != 0) return d;
  }
  return 0;
}
