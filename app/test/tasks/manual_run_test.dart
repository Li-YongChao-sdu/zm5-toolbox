import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/manual_run.dart';

/// 「已完成也能手动再跑」的许可（用户 2026-11-11）：
/// * 动作类任务：永远可点；
/// * 能兑换次数的副本：看配置表里有没有兑换行，不看开关 / 当前能量；
/// * 其它任务：已完成就是置灰。
void main() {
  Map<String, Object?> timeEnergy({bool withRows = true}) => <String, Object?>{
    if (withRows) ...<String, Object?>{
      '1': <String, Object?>{
        'id': 1,
        'type': 0,
        'consume_count': 2,
        'weekChangeNum': 3,
        'dungeonId': '31010;31020',
      },
      '2': <String, Object?>{
        'id': 2,
        'type': 1,
        'consume_count': 5,
        'weekChangeNum': 2,
      },
      '3': <String, Object?>{
        'id': 3,
        'type': 2,
        'consume_count': 2,
        'weekChangeNum': 1,
      },
    },
  };

  Object? Function(String) tables({bool withRows = true}) => (String name) =>
      switch (name) {
        'TimeEnergy' => timeEnergy(withRows: withRows),
        'Dungeon' => <String, Object?>{
          // 主线链：`id=1` 顺 `nextId` 走到 31010（让主线也列得出关卡）。
          '1': <String, Object?>{'id': 1, 'nextId': 31010},
          // 带 `difficult / isShowList`：让「精英」也能列出关卡，才能验到
          // 「主线 / 精英没有兑换入口」这一条（不是靠空列表碰巧为 false）。
          '31010': <String, Object?>{
            'id': 31010,
            'name': '十殿一',
            'difficult': 1,
            'isShowList': 1,
          },
          '31020': <String, Object?>{
            'id': 31020,
            'name': '十殿二',
            'difficult': 1,
            'isShowList': 1,
          },
        },
        'DungeonHelper' => <String, Object?>{
          '31010': <String, Object?>{
            'id': 31010,
            'type': 3,
            'name': '十殿',
            'levelIds': '31010;31020',
          },
        },
        _ => null,
      };

  DailyContext ctx({bool withRows = true}) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 11),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    tables: tables(withRows: withRows),
  );

  DailyTaskInfo task(String type) => DailyTaskInfo(
    type: type,
    title: '',
    description: '',
    group: '',
    routes: const <String>[],
    params: const [],
    executabilityRules: const <String>[],
  );

  test('动作类任务：已完成也允许手动再跑', () {
    for (final type in kManualRerunWhenCompletedTypes) {
      expect(
        manualRunAllowedOnCompleted(task(type), ctx(withRows: false)),
        isTrue,
        reason: type,
      );
    }
  });

  test('能兑换次数的副本：有兑换行 → 允许（不看开关 / 能量）', () {
    for (final type in <String>[
      'dungeon_ten_yama',
      'card_house',
      'demon_tower',
    ]) {
      expect(manualRunAllowedOnCompleted(task(type), ctx()), isTrue, reason: type);
    }
  });

  test('主线 / 精英没有兑换入口：即使表里有兑换行也不放开', () {
    expect(manualRunAllowedOnCompleted(task('dungeon_elite'), ctx()), isFalse,
        reason: '精英只有每日 2 次，不烧共享次数、不能兑换');
    expect(manualRunAllowedOnCompleted(task('dungeon_main'), ctx()), isFalse);
  });

  test('没有兑换行 / 不可兑换的任务：不允许', () {
    expect(
      manualRunAllowedOnCompleted(task('dungeon_ten_yama'), ctx(withRows: false)),
      isFalse,
    );
    expect(
      manualRunAllowedOnCompleted(task('card_house'), ctx(withRows: false)),
      isFalse,
    );
    expect(manualRunAllowedOnCompleted(task('mail'), ctx()), isFalse);
  });

  test('许可不改变四态与跳过原因', () {
    const r = ExecutabilityResult(
      executable: true,
      reasons: <String>[],
      completed: true,
      manualRunOnCompleted: true,
    );
    expect(r.state, ExecState.completed);
    expect(r.skipReason, '已完成');
  });
}
