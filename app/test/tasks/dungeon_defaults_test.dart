import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_defaults.dart';
import 'package:zm5/tasks/dungeon_run_params.dart';
import 'package:zm5/tasks/task.dart';

/// 刷图**默认值**的唯一出处（2026-10-25 重构）。
///
/// 口径：
/// * 除「次数」外的默认值都**只依赖配置表** → 按关卡预先算好
///   （`dungeonLevelDefaults`，见 `DungeonLevelDefaults`）；
/// * 「次数」按**今天剩余免费次数**走（`dungeonTimesDefault`），所以单独；
/// * 编辑器 `def` / 执行层缺键回退 / 关卡行 `DungeonLevelRow.defaults` **同源**。
void main() {
  /// 最小配置表：
  /// * 关 1 三星时间 100s → 默认 80±10、法宝 1±1；
  /// * 关 2 三星时间 200s → 默认 160±20、法宝 3±2（≥150 档）；
  /// * 关 3 没有 `DungeonGrade` 行 → 走玩法兜底 60±10；
  /// * 关 4 每日 2 次（`dailyCountMax: 2`）；关 1 是不限次（哨兵）。
  Object? tables(String name) => switch (name) {
    'DungeonGrade' => <String, Object?>{
      '1': <String, Object?>{'id': 1, 'star_time': 100},
      '2': <String, Object?>{'id': 2, 'star_time': 200},
    },
    'Dungeon' => <String, Object?>{
      '1': <String, Object?>{'id': 1, 'name': '碧玉径', 'dailyCountMax': 268435455},
      '2': <String, Object?>{'id': 2, 'name': '邀月廊', 'dailyCountMax': 268435455},
      '4': <String, Object?>{'id': 4, 'name': '护城弱水', 'dailyCountMax': 2},
    },
    _ => null,
  };

  DailyContext ctx({
    Map<int, int>? dungeonDaily,
    Map<String, Object?> stepParams = const <String, Object?>{},
  }) => DailyContext(
    slot: SlotInfo(index: 0, roleLevel: 30),
    serverTime: DateTime(2026, 10, 25),
    catalog: FunctionOpenCatalog(),
    questMap: const {},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    dungeonDaily: dungeonDaily,
    stepParams: stepParams,
    tables: tables,
  );

  group('dungeonLevelDefaults：按关卡预先算好的那份', () {
    test('三星时间不同的两关 → 默认值就是不同（80±10 vs 160±20）', () {
      final a = dungeonLevelDefaults(tables, 1);
      final b = dungeonLevelDefaults(tables, 2);
      expect(a.clearSec, 80);
      expect(a.jitterSec, 10);
      expect(b.clearSec, 160);
      expect(b.jitterSec, 20);
      expect(a.clearSec, isNot(b.clearSec), reason: '每关默认值本来就不一样');
    });

    test('战绩四项跟着默认时长的档位走（80 → 1±1；160 → 3±2）', () {
      final a = dungeonLevelDefaults(tables, 1);
      expect((a.magicBase, a.magicJitter), (1, 1), reason: '≥60 秒档');
      final b = dungeonLevelDefaults(tables, 2);
      expect((b.magicBase, b.magicJitter), (3, 2), reason: '≥150 秒档');
    });

    test('没有星级概念的关 → 玩法兜底 60±10；mid<=0 / 缺表 → fallback', () {
      final c = dungeonLevelDefaults(tables, 3);
      expect(c.clearSec, 60);
      expect(c.jitterSec, 10);
      expect(c.hpPct, 90);
      expect(c.hpJitterPct, 5);

      final empty = dungeonLevelDefaults(tables, 0);
      expect(empty.clearSec, DungeonLevelDefaults.fallback().clearSec);
      expect(dungeonLevelDefaults(null, 1).clearSec, 60);
    });

    test('intervalSec 默认 1，生命 90±5（所有关卡一致）', () {
      final d = dungeonLevelDefaults(tables, 1);
      expect(d.intervalSec, 1);
      expect(d.hpPct, 90);
      expect(d.hpJitterPct, 5);
    });
  });

  group('dungeonTimesDefault：唯一不预先算的默认值（按今日剩余）', () {
    test('剩 1 次 → 1；剩 2 次 → 2', () {
      expect(dungeonTimesDefault(ctx(dungeonDaily: <int, int>{4: 1}), 4), 1);
      expect(dungeonTimesDefault(ctx(dungeonDaily: <int, int>{4: 0}), 4), 2);
    });

    test('今天打满了（剩余 0）→ 给 1（能显示），执行层再按剩余收口', () {
      expect(dungeonTimesDefault(ctx(dungeonDaily: <int, int>{4: 2}), 4), 1);
    });

    test('不限次 / 读不到表 → 1', () {
      expect(dungeonTimesDefault(ctx(), 1), 1);
    });

    test('次数提示是静态的（不写「还剩 N 次」这种账号数据）', () {
      expect(kDungeonTimesHint, contains('今天还剩的免费次数'));
      expect(kDungeonTimesHint, isNot(contains(r'$')));
    });
  });

  group('三处同源：schema 的 def 就是这份默认值', () {
    test('clearSec / jitterSec / 战绩 / 间隔 全等于 dungeonLevelDefaults', () {
      final params = dungeonRunParams(
        ctx(stepParams: <String, Object?>{'mid': 2}),
      );
      TaskParam p(String key) => params.firstWhere((e) => e.key == key);
      final d = dungeonLevelDefaults(tables, 2);

      expect(p('clearSec').def, d.clearSec);
      expect(p('jitterSec').def, d.jitterSec);
      expect(p('intervalSec').def, d.intervalSec);
      expect(p('hpPct').def, d.hpPct);
      expect(p('hpJitterPct').def, d.hpJitterPct);
      expect(p('useMagicWeaponCnt').def, d.magicBase);
      expect(p('useMagicWeaponCntJitter').def, d.magicJitter);
      expect(p('useBossCardCnt').def, d.bossBase);
      expect(p('useBossCardCntJitter').def, d.bossJitter);
    });

    test('次数取的是「剩余」而不是固定值', () {
      final params = dungeonRunParams(
        ctx(
          dungeonDaily: const <int, int>{4: 1},
          stepParams: const <String, Object?>{'mid': 4},
        ),
      );
      expect(params.firstWhere((e) => e.key == 'times').def, 1);

      final fresh = dungeonRunParams(
        ctx(stepParams: const <String, Object?>{'mid': 4}),
      );
      expect(fresh.firstWhere((e) => e.key == 'times').def, 2, reason: '一次没打 → 2 次');
    });

    test('ctx.stepParams 只带 mid 时，未选关不会读到任何历史值（mid=0 → 兜底）', () {
      final params = dungeonRunParams(ctx());
      expect(params.firstWhere((e) => e.key == 'clearSec').def, 60);
    });
  });
}
