import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/feather_wash.dart';
import 'package:zm5/tasks/formation_wash.dart';
import 'package:zm5/tasks/magic_weapon_wash.dart';
import 'package:zm5/tasks/rune_wash.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/widgets/daily/task_row.dart';

/// 四个洗练任务的**机制说明**走和其他任务同一条路（用户 2026-10-22）：
///
/// * 写在 `TaskInfo.description` 里；
/// * 任务行标题旁的问号显示它（点一下 / 悬停）；
/// * 参数弹窗标题下的副标题也显示同一份（`param_dialog` 的
///   `subtitle ?? info.description`）——两处一致，不再为洗练单独开字段。
void main() {
  /// 四个洗练任务 + 名称，用来遍历断言。
  final tasks = <String, TaskInfo>{
    '羽毛': FeatherWashTask().info,
    '阵法': FormationWashTask().info,
    '法宝': MagicWeaponWashTask().info,
    '符魂': RuneWashTask().info,
  };

  DailyTaskInfo rowInfo(String type, {String desc = ''}) => DailyTaskInfo(
    type: type,
    title: '洗练',
    description: desc,
    group: '其他',
    routes: const <String>[],
    params: const <TaskParam>[],
    executabilityRules: const <String>[],
  );

  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: SizedBox(width: 900, height: 200, child: child)),
  );

  DailyTaskRow row(DailyTaskInfo info) => DailyTaskRow(
    info: info,
    eval: const ExecutabilityResult(
      executable: false,
      reasons: <String>['VIP8 才有免费次数'],
      stateWord: '不可执行',
      suffix: 'VIP8 才有免费次数',
    ),
    canRun: true,
    onAdd: () {},
    onRun: () {},
    onDetail: (context, detail) {},
  );

  group('四个洗练任务的说明', () {
    for (final e in tasks.entries) {
      test('${e.key}洗练：description 写了机制说明', () {
        expect(e.value.description.trim(), isNotEmpty);
        // 一句话说得清：不含「今日剩 N 次」这类实时额度（三态芯片已经显示）。
        expect(e.value.description, isNot(contains('今日剩')));
      });
    }

    test('保留策略写清：羽毛分 VIP8 上下，法宝明确不能保留', () {
      expect(tasks['羽毛']!.description, contains('VIP8 以下直接替换'));
      expect(tasks['法宝']!.description, contains('无法保留原属性'));
      expect(tasks['符魂']!.description, contains('保留原属性'));
      expect(tasks['阵法']!.description, contains('保留原属性'));
    });
  });

  testWidgets('任务行：问号的 tooltip 就是 description 全文', (tester) async {
    const desc = '只用免费次数，按顺序逐根洗';
    await tester.pumpWidget(host(row(rowInfo('feather_wash', desc: desc))));
    await tester.pumpAndSettle();

    final icon = find.byKey(
      const ValueKey<String>('daily-task-hint-feather_wash'),
    );
    expect(icon, findsOneWidget);
    final tip = tester.widget<Tooltip>(
      find.descendant(of: icon, matching: find.byType(Tooltip)),
    );
    expect(tip.message, desc);
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有说明的任务：标题旁不出现问号', (tester) async {
    await tester.pumpWidget(host(row(rowInfo('vip_gift'))));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('daily-task-hint-vip_gift')),
      findsNothing,
    );
  });
}
