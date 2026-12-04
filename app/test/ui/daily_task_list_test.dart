import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/daily/task_list.dart';

/// 任务表的**判定次数**：搜索框每敲一个字只该重新过滤，不该把整组任务重跑引擎。
///
/// 判定结果只跟「任务清单 + 上下文」有关 —— 同一份入参（同一个对象）重建时复用，
/// 换了其中任何一个才重算。
void main() {
  DailyTaskInfo info(String type, String title) => DailyTaskInfo(
        type: type,
        title: title,
        description: '',
        group: '每日',
        sub: '每日领取',
        routes: const <String>[],
        params: const <TaskParam>[],
        executabilityRules: const <String>[],
      );

  /// 每次调用都是**新对象**（生产里也一样：页面重建会重算一份上下文）。
  DailyContext ctx() => DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 30),
        serverTime: DateTime(2026, 10, 24),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
      );

  Widget table({
    required List<DailyTaskInfo> infos,
    required DailyContext context,
    required ExecutabilityEngine engine,
  }) =>
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SizedBox(
            width: 640,
            height: 480,
            child: DailyTaskList(
              infos: infos,
              ctx: context,
              engine: engine,
              canRun: true,
              onAdd: (_) {},
              onRun: (_) {},
              onDetail: (_, _) {},
            ),
          ),
        ),
      );

  testWidgets('搜索框输入不重新判定：只过滤，evaluate 次数不变', (tester) async {
    final engine = _CountingEngine();
    final infos = <DailyTaskInfo>[
      info('a', '联盟贡献'),
      info('b', '师徒学艺'),
      info('c', '邮件'),
    ];
    await tester.pumpWidget(
      table(infos: infos, context: ctx(), engine: engine),
    );
    final first = engine.calls;
    expect(first, infos.length, reason: '首次构建每个任务判一次');

    // 展开本组搜索 → 连打三个字。
    await tester.tap(
      find.byKey(const ValueKey<String>('daily-task-search-toggle')),
    );
    await tester.pump();
    final field = find.byKey(const ValueKey<String>('daily-task-search'));
    expect(field, findsOneWidget);
    for (final q in <String>['联', '联盟', '联盟贡']) {
      await tester.enterText(field, q);
      await tester.pump();
    }

    expect(engine.calls, first, reason: '关键词只影响显示哪几行，不得重新 evaluate');
    expect(find.byKey(const ValueKey<String>('daily-task-item-a')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('daily-task-item-b')), findsNothing);
  });

  testWidgets('同一份入参复用结果；换 ctx 或换 infos 才重算', (tester) async {
    final engine = _CountingEngine();
    final infos = <DailyTaskInfo>[
      info('a', '联盟贡献'),
      info('b', '师徒学艺'),
    ];
    final c1 = ctx();
    await tester.pumpWidget(table(infos: infos, context: c1, engine: engine));
    expect(engine.calls, 2);

    // 入参没换（同一个 list + 同一个上下文）→ 重建也不重算。
    await tester.pumpWidget(table(infos: infos, context: c1, engine: engine));
    expect(engine.calls, 2, reason: '同一份入参不该重跑引擎');

    // 换上下文（新对象，内容相同）→ 重算。
    await tester.pumpWidget(table(infos: infos, context: ctx(), engine: engine));
    expect(engine.calls, 4, reason: '上下文换了 → 整组重算');

    // 换任务清单（新列表）→ 重算。
    final infos2 = <DailyTaskInfo>[
      info('a', '联盟贡献'),
      info('b', '师徒学艺'),
      info('c', '邮件'),
    ];
    await tester.pumpWidget(table(infos: infos2, context: ctx(), engine: engine));
    expect(engine.calls, 7, reason: '清单换了 → 整组重算');
  });

  testWidgets('同一批任务被重新过滤成新 List（元素相同）→ 不重算', (tester) async {
    final engine = _CountingEngine();
    final infos = <DailyTaskInfo>[
      info('a', '联盟贡献'),
      info('b', '师徒学艺'),
    ];
    final c = ctx();
    await tester.pumpWidget(table(infos: infos, context: c, engine: engine));
    expect(engine.calls, 2);

    // 生产里 `_content` 每次 build 都按分组现过滤出一份新 `List`；元素没变
    // 就不该把整组重跑引擎（搜索输入 / 执行进度刷新时尤其明显）。
    await tester.pumpWidget(
      table(infos: List<DailyTaskInfo>.of(infos), context: c, engine: engine),
    );
    expect(engine.calls, 2, reason: '内容相同的新 List 不该触发重算');
  });

  testWidgets('换检查引擎也要重算（缓存键含引擎实例）', (tester) async {
    final infos = <DailyTaskInfo>[
      info('a', '联盟贡献'),
      info('b', '师徒学艺'),
    ];
    final c = ctx();
    final e1 = _CountingEngine();
    await tester.pumpWidget(table(infos: infos, context: c, engine: e1));
    expect(e1.calls, 2);

    final e2 = _CountingEngine();
    await tester.pumpWidget(table(infos: infos, context: c, engine: e2));
    expect(e2.calls, 2, reason: '引擎换了，旧结果不能复用');
  });
}

/// 只数 `evaluate` 次数的引擎：判定走 [ExecutabilityEngine] 的真实实现。
class _CountingEngine extends ExecutabilityEngine {
  _CountingEngine() : super(FunctionOpenCatalog());

  int calls = 0;

  @override
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx) {
    calls++;
    return super.evaluate(task, ctx);
  }
}
