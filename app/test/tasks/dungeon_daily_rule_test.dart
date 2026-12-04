import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/function_open.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 刷图六面（`rules/dungeon.dart` 的 `dungeonDaily`）：**如实汇报每档还剩几次**
/// （用户 2026-10-15 拍板）。
/// * 精英 →「本关剩 N 次」；噩梦 →「噩梦剩 N 次」；新玩法档 →「{档名}剩 N 次」；
/// * **普通关不限次 → 不表态**；
/// * 剩余 0 → 已完成 ·「今日次数已用完」；判不了（没选关 / 池没读到）→ 不表态。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const dungeon = <String, Object?>{
    // 普通主线关：**没有 dailyCountMax** → 不限次。
    '1': <String, Object?>{'id': 1, 'name': '碧玉阁', 'difficult': 0},
    // 精英关：逐关上限 2。
    '30060': <String, Object?>{'id': 30060, 'name': '天墉城', 'difficult': 1, 'dailyCountMax': 2},
    // 新玩法哨兵：`268435455` = 不限次（走共享宝箱 `1400600`）。
    '300113': <String, Object?>{
      'id': 300113,
      'name': '丹熏山',
      'difficult': 41,
      'dailyCountMax': 268435455,
      'treasureShareId': 1400600,
    },
    // 噩梦：次数在共享宝箱池（`DungeonGrade.treasureShareId = 1400200`）。
    '40010': <String, Object?>{'id': 40010, 'name': '噩梦昆仑', 'difficult': 2},
    // 新玩法档「九宫玄塔」的成员关：整组共享 3 次。
    '100011': <String, Object?>{'id': 100011, 'name': '九宫玄塔一层', 'difficult': 3, 'dailyCountMax': 3},
    '100021': <String, Object?>{'id': 100021, 'name': '九宫玄塔二层', 'difficult': 3, 'dailyCountMax': 3},
  };
  const dungeonGrade = <String, Object?>{
    '40010': <String, Object?>{'id': 40010, 'treasureShareId': 1400200},
  };
  const dungeonHelper = <String, Object?>{
    '100011': <String, Object?>{
      'id': 100011,
      'type': 1,
      'shareDailyDungeonId': '100011;100021',
    },
    '100021': <String, Object?>{
      'id': 100021,
      'type': 1,
      'shareDailyDungeonId': '100011;100021',
    },
    '300113': <String, Object?>{'id': 300113, 'type': 27, 'shareDailyDungeonId': '-1'},
  };

  Object? tables(String t) => switch (t) {
        'Dungeon' => dungeon,
        'DungeonGrade' => dungeonGrade,
        'DungeonHelper' => dungeonHelper,
        _ => null,
      };

  final engine = ExecutabilityEngine(_Catalog());

  final task = DailyTaskInfo(
    type: 'dungeon_run',
    title: '刷图',
    description: '',
    group: '刷图',
    routes: const <String>[],
    params: const <TaskParam>[],
    executabilityRules: const <String>['dungeonDaily'],
    statusCopy: TaskStatusCopy.plain,
  );

  DailyContext ctx({
    int? mid,
    Map<int, int>? daily,
    Map<int, int>? treasure,
    Set<int> freeExhausted = const <int>{},
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 15),
        catalog: _Catalog(),
        questMap: const <int, dynamic>{},
        passedLevels: null,
        monthCardData: null,
        liveness: 0,
        tables: tables,
        dungeonDaily: daily,
        dungeonTreasure: treasure,
        freeExhaustedMids: freeExhausted,
        stepParams:
            mid == null ? const <String, Object?>{} : <String, Object?>{'mid': mid},
      );

  group('普通关 / 判不了 → 不表态', () {
    test('普通关（无每日次数）→ 可执行、无后缀（用户拍板：普通刷图不限制）', () {
      final r = engine.evaluate(task, ctx(mid: 1));
      expect(r.executable, isTrue);
      expect(r.completed, isFalse);
      expect(r.suffix, isEmpty, reason: '不限次的关不该给「剩余 N 次」');
    });

    test('没选关卡（stepParams 空）→ 不表态', () {
      final r = engine.evaluate(task, ctx(daily: const <int, int>{30060: 2}));
      expect(r.completed, isFalse);
      expect(r.suffix, isEmpty);
    });

    test('噩梦但宝箱池还没读到（未进档）→ 不表态（不是「没次数」）', () {
      final r = engine.evaluate(task, ctx(mid: 40010));
      expect(r.completed, isFalse);
      expect(r.suffix, isEmpty);
    });
  });

  group('精英关 →「本关剩 N 次」', () {
    test('还有剩余', () {
      final r = engine.evaluate(task, ctx(mid: 30060, daily: const <int, int>{30060: 1}));
      expect(r.completed, isFalse);
      expect(r.stateWord, '可执行');
      expect(r.suffix, '本关剩 1 次');
    });

    test('已用完 → 已完成 ·「今日次数已用完」', () {
      final r = engine.evaluate(task, ctx(mid: 30060, daily: const <int, int>{30060: 2}));
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日次数已用完');
    });

    test('一次都没刷（used=0）不会误报「已完成」', () {
      final r = engine.evaluate(task, ctx(mid: 30060));
      expect(r.completed, isFalse);
      expect(r.suffix, '本关剩 2 次');
    });

    test('服务端确认免费次数已用完（本地 dailyCount 还是旧值）→ 不可执行', () {
      final r = engine.evaluate(
        task,
        ctx(
          mid: 30060,
          daily: const <int, int>{30060: 1},
          freeExhausted: const <int>{30060},
        ),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日次数已用完');
    });
  });

  group('噩梦关 →「噩梦剩 N 次」（共享宝箱池）', () {
    test('池里还剩 3 次', () {
      final r = engine.evaluate(
        task,
        ctx(mid: 40010, treasure: const <int, int>{1400200: 3}),
      );
      expect(r.completed, isFalse);
      expect(r.suffix, '噩梦剩 3 次');
    });

    test('池已空 → 已完成 ·「今日次数已用完」', () {
      final r = engine.evaluate(
        task,
        ctx(mid: 40010, treasure: const <int, int>{1400200: 0}),
      );
      expect(r.completed, isTrue);
      expect(r.suffix, '今日次数已用完');
    });
  });

  group('新玩法档 →「{档名}剩 N 次」', () {
    test('九宫玄塔整组共享 3 次、已刷 1 次 → 剩 2 次', () {
      final r = engine.evaluate(
        task,
        ctx(mid: 100011, daily: const <int, int>{100011: 1}),
      );
      expect(r.completed, isFalse);
      expect(r.suffix, '九宫玄塔剩 2 次');
    });

    test('万象古树（该组不共享每日次数）→ 走共享宝箱，报档名', () {
      final r = engine.evaluate(
        task,
        ctx(mid: 300113, treasure: const <int, int>{1400600: 5}),
      );
      expect(r.completed, isFalse);
      expect(r.suffix, '万象古树剩 5 次');
    });

    test('服务端确认用完（标记在组内另一关）→ 整组都按 0 报', () {
      // 本地 dailyCount 只记了 2 次（还剩 1），但服务端已经拒过同组另一关：
      // 整组共享同一份额度 → 不能再显示「还剩 1 次」（九宫塔 2026-11-13）。
      final r = engine.evaluate(
        task,
        ctx(
          mid: 100011,
          daily: const <int, int>{100021: 2},
          freeExhausted: const <int>{100021},
        ),
      );
      expect(r.completed, isTrue);
      expect(r.stateWord, '已完成');
      expect(r.suffix, '今日次数已用完');
    });
  });
  group('道具消耗够不够（`dungeonConsumable`）', () {
    final ctask = DailyTaskInfo(
      type: 'dungeon_run',
      title: '刷图',
      description: '',
      group: '刷图',
      routes: const <String>[],
      params: const <TaskParam>[],
      executabilityRules: const <String>['dungeonConsumable'],
      statusCopy: TaskStatusCopy.plain,
    );
    DailyContext cctx({
      required Map<String, Object?> step,
      int? Function(String)? bag,
    }) =>
        DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 10, 15),
          catalog: _Catalog(),
          questMap: const <int, dynamic>{},
          passedLevels: null,
          monthCardData: null,
          liveness: 0,
          tables: tables,
          bagCount: bag,
          itemName: (id) => '道具$id',
          stepParams: step,
        );

    test('够 → 可执行；不够 → 不可执行 + 原因（按「次数 × 数量抖动上限」算）', () {
      final step = <String, Object?>{
        'times': 2,
        'consumptions': <Object?>[
          <String, Object?>{'itemId': '101009006', 'count': 2},
        ],
      };
      final ok = engine.evaluate(ctask, cctx(step: step, bag: (id) => 4));
      expect(ok.executable, isTrue, reason: '需 4 有 4 → 够');
      final bad = engine.evaluate(ctask, cctx(step: step, bag: (id) => 3));
      expect(bad.executable, isFalse);
      expect(bad.stateWord, '不可执行');
      expect(bad.suffix, contains('道具不足'));
    });

    test('没配消耗 → 不表态；拿不到背包 → 红色「数据未就绪」（不再当"够"放过）', () {
      final none = engine.evaluate(
          ctask, cctx(step: const <String, Object?>{'times': 2}, bag: (id) => 0));
      expect(none.executable, isTrue);
      final noBag = engine.evaluate(
        ctask,
        cctx(
          step: <String, Object?>{
            'times': 1,
            'consumptions': <Object?>[
              <String, Object?>{'itemId': 'a', 'count': 9},
            ],
          },
          bag: null,
        ),
      );
      // 用户 2026-11-06 拍板：判不了 → **不可执行**（红色），但不许说成"道具不足"。
      expect(noBag.executable, isFalse);
      expect(noBag.suffix, contains('数据未就绪'));
    });
  });
}

class _Catalog implements FunctionOpenCatalogBase {
  @override
  Future<void> load() async {}

  @override
  ActivityEntry? getActivity(int activityId) => null;

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) =>
      UnlockResult.unlocked();
}
