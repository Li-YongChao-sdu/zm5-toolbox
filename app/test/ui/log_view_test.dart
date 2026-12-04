import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/log_view.dart';

/// 日志面板的「进行中」行：**同一 id 原地刷新**（替换，不追加历史行）；
/// 收尾（[Logger.progressEnd]）后**整行删掉** —— 任务结束后只留引擎那一条结果行。
void main() {
  Future<void> pump(WidgetTester tester, Logger log) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(body: LogView(logger: log)),
    ));
  }

  testWidgets('进行中行原地刷新；收尾后整行删除（不追加、不残留）', (tester) async {
    final log = Logger()..minLevel = LogLevel.debug;
    await pump(tester, log);

    log.info('task', '普通行一');
    await tester.pumpAndSettle();
    expect(find.textContaining('普通行一'), findsOneWidget);

    log.progress('p1', '进行中 A');
    await tester.pumpAndSettle();
    expect(find.textContaining('进行中 A'), findsOneWidget);

    log.progress('p1', '进行中 B');
    await tester.pumpAndSettle();
    expect(find.textContaining('进行中 B'), findsOneWidget);
    expect(find.textContaining('进行中 A'), findsNothing,
        reason: '同一个 id 是"同一行"，要原地替换而不是再加一行');

    log.info('task', '普通行二');
    await tester.pumpAndSettle();
    log.progressEnd('p1');
    await tester.pumpAndSettle();
    expect(find.textContaining('进行中 B'), findsNothing,
        reason: '任务结束后删掉瞬时行，只留结果行');

    // 普通行照常追加（没被进行中通道影响）。
    expect(find.textContaining('普通行一'), findsOneWidget);
    expect(find.textContaining('普通行二'), findsOneWidget);
  });

  testWidgets('进度行在上、结算行在下：各自刷新，收尾按角色各删各的', (tester) async {
    final log = Logger()..minLevel = LogLevel.debug;
    await pump(tester, log);

    double topOf(String text) =>
        tester.getTopLeft(find.textContaining(text)).dy;

    // 结算行先到、进度行后到 → 进度行仍要落在它上面（用户 2026-11-12）。
    log.settle('p1', '获得 甲×1');
    await tester.pumpAndSettle();
    log.progress('p1', '进度 A');
    await tester.pumpAndSettle();
    expect(topOf('进度 A'), lessThan(topOf('获得 甲×1')),
        reason: '进度条在上、结算行在下');

    // 两行各自原地刷新。
    log.progress('p1', '进度 B');
    log.settle('p1', '获得 甲×2');
    await tester.pumpAndSettle();
    expect(find.textContaining('进度 B'), findsOneWidget);
    expect(find.textContaining('获得 甲×2'), findsOneWidget);
    expect(find.textContaining('进度 A'), findsNothing);
    expect(find.textContaining('获得 甲×1'), findsNothing);
    expect(topOf('进度 B'), lessThan(topOf('获得 甲×2')));

    // 进度行收尾 → 只删它，结算行留着（后到的结果行接手前不留空）。
    log.progressEnd('p1');
    await tester.pumpAndSettle();
    expect(find.textContaining('进度 B'), findsNothing);
    expect(find.textContaining('获得 甲×2'), findsOneWidget);

    // 结算行收尾 → 也删掉（引擎那条结果行已接上）。
    log.settleEnd('p1');
    await tester.pumpAndSettle();
    expect(find.textContaining('获得 甲×2'), findsNothing);
  });

  testWidgets('不可见级别的记录照常入库（切到 DEBUG 能看见）', (tester) async {
    final log = Logger()..minLevel = LogLevel.debug;
    await pump(tester, log);

    // 默认只看 info 及以上 → debug 行不进眼前，但仍要进列表（供切级别查看）。
    log.debug('gate', '内部明细 debug 行');
    await tester.pumpAndSettle();
    expect(find.textContaining('内部明细 debug 行'), findsNothing);

    // 工具条级别切到 DEBUG → 之前被过滤的行都在。
    await tester.tap(find.text('INFO'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DEBUG').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('内部明细 debug 行'), findsOneWidget);
  });
}
