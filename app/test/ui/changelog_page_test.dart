/// 更新日志页：窄屏（411dp，手机竖屏基准）必须能滚动、不溢出，
/// 并如实列出「版本号 + 日期 + 标题 + 条目」。
///
/// 页面的数据来自 `assets/changelog.json`（自己异步读 `readAsset`）。这里把
/// 读取器换成**直接读文件**：`rootBundle` 的 `CachingAssetBundle` 会把第一次
/// 加载的 Future 缓存在上一个测试的 FakeAsync 区里，第二个用例起永远不返回
/// （恒转圈），换成文件读取每个用例都是新的 Future。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/app_version.dart';
import 'package:zm5/core/asset_reader.dart';
import 'package:zm5/core/changelog.dart';
import 'package:zm5/platform/asset_reader.dart';
import 'package:zm5/ui/pages/changelog_page.dart';
import 'package:zm5/ui/theme.dart';

/// 直接从磁盘读资产（[readAsset] 的测试替身）。
Future<String> _readFromDisk(String path) async => File(path).readAsStringSync();

void main() {
  setUp(() {
    assetReader = _readFromDisk;
  });

  tearDown(installRootBundleAssetReader);

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(), home: const ChangelogPage()),
    );
    // 读盘是同步的，只需两帧：一帧发起、一帧用数据重建。
    await tester.pump();
    await tester.pump();
  }

  testWidgets('411x914：能滚动、无溢出', (tester) async {
    await pumpAt(tester, const Size(411, 914));

    final releases = await loadChangelog();
    expect(releases, isNotEmpty);
    expect(find.text('v${releases.first.version}'), findsOneWidget);
    expect(find.text(releases.first.title), findsOneWidget);

    // 一路滚到底：每条都渲染得出来，且没有任何布局异常。
    final list = find.byType(Scrollable).first;
    await tester.fling(list, const Offset(0, -400), 1200);
    await tester.pumpAndSettle();
    await tester.fling(list, const Offset(0, -4000), 2000);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull, reason: '411dp 宽下不应溢出');
  });

  testWidgets('三节都非空时，三个小节标题都渲染', (tester) async {
    // 用「三节都非空」的**假数据**钉渲染契约 —— 不去假设真实数据里当前版本
    // 恰好三节都有：那会随每次发版的分类而变（只有 bug 修复的补丁版就没有
    // 「新增功能」节，而契约恰恰是「空的节不画」，见下一条用例）。
    // 真实数据的版本顺序由「版本倒序渲染」那条守着。
    assetReader = (path) async => jsonEncode({
          'releases': [
            {
              'version': kAppVersion,
              'date': '2026-10-14',
              'title': '测试标题',
              'features': ['新增甲'],
              'fixes': ['修复乙'],
              'improvements': ['优化丙'],
            },
          ],
        });
    await pumpAt(tester, const Size(411, 914));

    expect(find.text('新增功能'), findsOneWidget);
    expect(find.text('bug修复'), findsOneWidget);
    expect(find.text('功能优化'), findsOneWidget);
    expect(find.text('新增甲'), findsOneWidget);
    expect(find.text('修复乙'), findsOneWidget);
    expect(find.text('优化丙'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空的节不画标题（只画有内容的那几节）', (tester) async {
    // 三条：① 只有「新增功能 + bug修复」；② 只有「功能优化」；
    // ③ 旧格式 items（按兼容规则算「功能优化」）。
    // 所以「新增功能」「bug修复」各只出现 1 次 —— 第一条的「功能优化」是空的，不画；
    // 「功能优化」出现 2 次，分别来自第二条和第三条（旧格式）。
    assetReader = (path) async => jsonEncode({
          'releases': [
            {
              'version': kAppVersion,
              'date': '2026-10-14',
              'title': '测试标题',
              'features': ['新功能甲'],
              'fixes': ['修掉一个 bug'],
              'improvements': <String>[],
            },
            {
              'version': '0.0.2',
              'date': '2026-01-02',
              'title': '只有优化',
              'improvements': ['优化一条'],
            },
            {
              'version': '0.0.1',
              'date': '2026-01-01',
              'title': '旧格式',
              'items': ['旧格式一条'],
            },
          ],
        });
    await pumpAt(tester, const Size(411, 914));

    expect(find.text('新增功能'), findsOneWidget);
    expect(find.text('bug修复'), findsOneWidget);
    expect(find.text('功能优化'), findsNWidgets(2),
        reason: '第一条的「功能优化」是空的 → 不该画标题；另两条各画一次');

    expect(find.text('新功能甲'), findsOneWidget);
    expect(find.text('修掉一个 bug'), findsOneWidget);
    expect(find.text('优化一条'), findsOneWidget);
    expect(find.text('旧格式一条'), findsOneWidget, reason: '旧格式条目也渲染出来');

    expect(tester.takeException(), isNull);
  });

  testWidgets('版本倒序渲染，首条是当前版本', (tester) async {
    await pumpAt(tester, const Size(411, 914));

    final releases = await loadChangelog();
    expect(releases.first.version, kAppVersion, reason: '日志首条就是当前程序版本');

    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .where((s) => s.startsWith('v'))
        .toList(growable: false);
    expect(texts.first, 'v${releases.first.version}');
  });

  testWidgets('宽屏 1200x800：也不溢出', (tester) async {
    await pumpAt(tester, const Size(1200, 800));
    expect(tester.takeException(), isNull);
  });

  testWidgets('日志读不出来时给空态，不崩（坏资产）', (tester) async {
    assetReader = (path) => Future<String>.value('not json');
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 914);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(), home: const ChangelogPage()),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('没有可显示的更新日志'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
