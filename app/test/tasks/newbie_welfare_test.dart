import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/growth_reward.dart';
import 'package:zm5/tasks/newbie_welfare.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/service/rules/activity_growth.dart';
import 'package:zm5/tasks/task.dart';

void main() {
  group('活动已结束识别', () {
    test('只认「已结束」，不认未开放 / 仅周末 / 配置失败', () {
      expect(isActivityEndedReason('活动已结束'), isTrue);
      expect(isActivityEndedReason('新手活动已结束'), isTrue);
      expect(isActivityEndedReason('活动未开放'), isFalse);
      expect(isActivityEndedReason('仅周末开放'), isFalse);
      expect(isActivityEndedReason('活动配置加载失败'), isFalse);
      expect(isActivityEndedReason('材料不足'), isFalse);
    });
  });

  group('新手有礼过期', () {
    Map<Object?, Object?> common({int base = 6, int add = 8}) =>
        <Object?, Object?>{
          '1': <String, Object?>{
            'newPlayerTask': base,
            'newPlayerTaskAdd': add,
          },
        };

    DailyContext ctx({
      required DateTime now,
      int start = 0,
      Map<Object?, Object?>? commonTable,
    }) =>
        DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: now,
          catalog: FunctionOpenCatalog(),
          questMap: const <int, dynamic>{},
          passedLevels: const <int, int>{},
          monthCardData: null,
          liveness: 0,
          rawInfo: <String, Object?>{'newPlayerStartTime': start},
          tables: (name) => name == 'Common' ? commonTable : null,
        );

    test('总天数 = newPlayerTask + newPlayerTaskAdd + 1', () {
      expect(newPlayerTotalDaysOf((_) => common()), 15);
      expect(newPlayerTotalDaysOf((_) => <Object?, Object?>{}), isNull);
      expect(
        newPlayerTotalDaysOf((_) => common(base: 0, add: 0)),
        isNull,
        reason: '只有 +1 本身不算有效配置',
      );
    });

    test('超过起始时间 + 总天数才算过期；边界当天不算', () {
      final start = DateTime(2026, 1, 1);
      final startMs = start.millisecondsSinceEpoch;
      const day = kOneDayMilliseconds;

      final before = ctx(
        now: start.add(const Duration(days: 14)),
        start: startMs,
        commonTable: common(),
      );
      expect(newPlayerGiftExpired(before), isFalse);

      final boundary = ctx(
        now: start.add(const Duration(days: 15)),
        start: startMs,
        commonTable: common(),
      );
      expect(newPlayerGiftExpired(boundary), isFalse);

      final after = ctx(
        now: DateTime.fromMillisecondsSinceEpoch(startMs + 15 * day + 1),
        start: startMs,
        commonTable: common(),
      );
      expect(newPlayerGiftExpired(after), isTrue);
    });

    test('缺起始时间 / 缺总天数 → 判不了（null，不删）', () {
      expect(
        newPlayerGiftExpired(ctx(
          now: DateTime(2026, 1, 20),
          commonTable: common(),
        )),
        isNull,
      );
      expect(
        newPlayerGiftExpired(ctx(
          now: DateTime(2026, 1, 20),
          start: DateTime(2026, 1, 1).millisecondsSinceEpoch,
        )),
        isNull,
      );
    });

    test('规则把过期表达成「活动已结束」', () {
      final start = DateTime(2026, 1, 1).millisecondsSinceEpoch;
      final c = ctx(
        now: DateTime.fromMillisecondsSinceEpoch(
          start + 16 * kOneDayMilliseconds,
        ),
        start: start,
        commonTable: common(),
      );
      final task = getDailyTaskInfo('new_player_gift')!;
      expect(NewPlayerGiftRule().check(c, task), '活动已结束');
    });
  });

  group('从方案裁掉过期新手福利', () {
    test('只删已结束的六类步骤；其他任务和其他方案保留', () {
      final slot = SlotInfo(
        index: 0,
        plans: <SlotPlan>[
          SlotPlan(
            id: 'a',
            name: '方案A',
            steps: <PlanStep>[
              PlanStep(taskType: 'white_dragon'),
              PlanStep(taskType: 'mail'),
              PlanStep(taskType: 'white_dragon'),
            ],
          ),
          SlotPlan(
            id: 'b',
            name: '方案B',
            steps: <PlanStep>[
              PlanStep(taskType: 'new_player_gift'),
              PlanStep(taskType: 'dungeon_main'),
              PlanStep(taskType: 'white_dragon'),
            ],
          ),
        ],
      );

      final removed = pruneExpiredNewbieWelfare(
        slot,
        const <String>{'white_dragon'},
      );

      expect(removed, 3);
      expect(
        slot.plans[0].steps.map((s) => s.taskType),
        <String>['mail'],
      );
      expect(
        slot.plans[1].steps.map((s) => s.taskType),
        <String>['new_player_gift', 'dungeon_main'],
      );
    });

    test('没有已结束的类型 → 一个都不动', () {
      final slot = SlotInfo(
        index: 0,
        plans: <SlotPlan>[
          SlotPlan(
            id: 'a',
            name: '方案A',
            steps: <PlanStep>[PlanStep(taskType: 'white_dragon')],
          ),
        ],
      );
      expect(pruneExpiredNewbieWelfare(slot, const <String>{}), 0);
      expect(slot.plans[0].steps, hasLength(1));
    });
  });
}
