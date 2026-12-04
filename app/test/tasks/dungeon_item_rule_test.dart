import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_item_config.dart';
import 'package:zm5/tasks/dungeon_items.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 刷图项四态：**方案里有进不去的关 → 明说「没解锁」，不能只报「已完成」**
/// （用户 2026-11-04：加到方案的未解锁关卡，执行日志只提示「跳过：已完成」）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());
  final info = getDailyTaskInfo('dungeon_nightmare')!;

  const dungeon = <String, Object?>{
    // 噩梦：前置普通关 9 未通关 → 进不去。
    '40010': <String, Object?>{
      'id': 40010,
      'name': '噩梦昆仑',
      'difficult': 2,
      'isShowList': 1,
      'needLevel': 1,
      'prevId': '9',
    },
    '40020': <String, Object?>{
      'id': 40020,
      'name': '噩梦瑶池',
      'difficult': 2,
      'isShowList': 1,
      'needLevel': 1,
      'prevId': '-1',
    },
    '9': <String, Object?>{
      'id': 9,
      'name': '玉英宫',
      'difficult': 0,
      'isShowList': 1,
      'needLevel': 1,
      'prevId': '-1',
    },
  };
  const dungeonGrade = <String, Object?>{
    '40010': <String, Object?>{'id': 40010, 'treasureShareId': 1400200},
    '40020': <String, Object?>{'id': 40020, 'treasureShareId': 1400200},
  };

  Object? tables(String t) => switch (t) {
        'Dungeon' => dungeon,
        'DungeonGrade' => dungeonGrade,
        _ => null,
      };

  DailyContext ctx({
    Map<int, int> passed = const <int, int>{},
    int treasureLeft = 0,
    Map<String, Object?>? levels,
    Set<int> freeExhausted = const <int>{},
  }) => DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 30),
        serverTime: DateTime(2026, 11, 4),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: passed,
        dungeonTreasure: <int, int>{1400200: treasureLeft},
        freeExhaustedMids: freeExhausted,
        monthCardData: null,
        liveness: 0,
        tables: tables,
        stepParams: <String, Object?>{
          kDungeonItemCfgKey: <String, Object?>{
            'mode': 'custom',
            'levels': levels ??
                <String, Object?>{
                  '40010': <String, Object?>{'times': 1},
                },
          },
        },
      );

  test('次数用完 + 只配了未解锁关 → 不可执行「没有能跑的关卡」，不是「已完成」', () {
    final r = engine.evaluate(info, ctx());
    expect(r.completed, isFalse, reason: '不能把「没解锁」说成「已完成」');
    expect(r.stateWord, '不可执行');
    expect(r.suffix, contains('没有能跑的关卡'));
    expect(r.suffix, contains('噩梦昆仑'));
    expect(r.skipReason, contains('没有能跑的关卡'));
  });

  test('次数用完 + 选中的关都已解锁 → 才判「已完成」', () {
    final r = engine.evaluate(info, ctx(passed: const <int, int>{9: 1}));
    expect(r.completed, isTrue);
    expect(r.stateWord, '已完成');
    expect(r.suffix, '今日次数已用完');
  });

  test('已解锁但次数还有 → 可执行（不会被未解锁误拦）', () {
    final r = engine.evaluate(
      info,
      ctx(passed: const <int, int>{9: 1}, treasureLeft: 3),
    );
    expect(r.executable, isTrue);
    expect(r.completed, isFalse);
    expect(r.suffix, '噩梦剩 3 次');
  });

  test('服务端确认免费次数用完（池里还显示有次数）→ 已完成「今日次数已用完」', () {
    final r = engine.evaluate(
      info,
      ctx(
        passed: const <int, int>{9: 1},
        treasureLeft: 3,
        freeExhausted: const <int>{40020},
      ),
    );
    expect(r.completed, isTrue, reason: '服务端结论优先于本地镜像的剩余数');
    expect(r.stateWord, '已完成');
    expect(r.suffix, '今日次数已用完');
  });

  test('一关未解锁 + 一关已解锁 → 仍可执行，只跳过没解锁的并在选关结果里写明', () {
    final c = ctx(
      treasureLeft: 3,
      levels: <String, Object?>{
        '40010': <String, Object?>{'times': 1}, // 前置 9 未通
        '40020': <String, Object?>{'times': 1}, // 已解锁
      },
    );
    final r = engine.evaluate(info, c);
    expect(r.executable, isTrue, reason: '还有能跑的关 → 不整条停');
    expect(r.completed, isFalse);

    final item = dungeonItemOf('dungeon_nightmare')!;
    final plan = dungeonItemTargets(
      c,
      item,
      DungeonItemCfg.fromParams(c.stepParams),
      forRun: true,
    );
    expect(plan.targets.map((t) => t.mid), <int>[40020]);
    expect(plan.note, contains('跳过 1 关未解锁'));
    expect(plan.note, contains('噩梦昆仑'));
  });

  test('没配关卡（任务库 / 空方案）→ 不表态，不影响原有四态', () {
    final c = DailyContext(
      slot: SlotInfo(index: 0, roleLevel: 30),
      serverTime: DateTime(2026, 11, 4),
      catalog: FunctionOpenCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: const <int, int>{},
      dungeonTreasure: const <int, int>{1400200: 0},
      monthCardData: null,
      liveness: 0,
      tables: tables,
    );
    final r = engine.evaluate(info, c);
    expect(r.completed, isTrue, reason: '没配置 → 只按共享次数判');
    expect(r.stateWord, '已完成');
  });
}
