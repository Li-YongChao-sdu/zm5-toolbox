import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/rules/pet_collect.dart';
import 'package:zm5/tasks/task.dart';

/// 灵宠采集的状态规则（用户 2026-10-23 口径）：
/// * 可执行：能领，或有空位且背包里有没在采集的宠物 —— **与配置填没填无关**；
/// * 不可执行：有空位，但没有一只能上的宠物；
/// * 待完成：3 个位都在采集且一个都不能领 → 后缀给出每位剩余分钟；
/// * 后缀：可领 →「N 只可领」；有空位 →「可开 N 位」（四态不读配置，不提配置）；
/// * 不设每日完成态。
void main() {
  const now = 1792723655219;
  final rule = PetCollectRule();

  final collect = <String, Object?>{
    '101002001': <String, Object?>{
      'id': 50501001,
      'name': '金木',
      'propType': 1002,
      'propTypeName': '木',
      'dungeonId': 1,
      'order': 1,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0;49_54,1;55_999,2',
      'levelBonusName': '弱;中;强',
    },
  };
  final dungeons = <String, Object?>{
    '1': <String, Object?>{'name': '汤谷'},
  };
  final vip = <String, Object?>{
    '0': <String, Object?>{'collectGear': 0},
  };
  Object? Function(String) tables() => (t) => switch (t) {
        'Collect' => collect,
        'Dungeon' => dungeons,
        'VIP' => vip,
        _ => null,
      };

  final taskInfo = DailyTaskInfo(
    type: 'pet_collect',
    title: '灵宠采集',
    description: '',
    group: '宠物',
    routes: const <String>[],
    params: const <TaskParam>[],
    executabilityRules: const <String>['petCollect'],
  );

  Map<String, Object?> pet(String eid) => <String, Object?>{
        'id': '170121101',
        'name': '天马$eid',
        'level': 37,
      };

  DailyContext ctx({
    Object? rawInfo,
    Map<String, Object?> params = const <String, Object?>{},
    Map<String, Map<String, Object?>> byType = const <String, Map<String, Object?>>{},
  }) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime.fromMillisecondsSinceEpoch(now),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{1: 1},
        monthCardData: null,
        liveness: 0,
        rawInfo: rawInfo,
        stepParams: params,
        stepParamsByType: byType,
        tables: tables(),
      );

  Map<String, Object?> info({
    Map<String, Object?>? pets,
    Map<String, Object?>? collectData,
  }) =>
      <String, Object?>{
        'bag': <String, Object?>{
          'pet': pets ??
              <String, Object?>{
                'e1': pet('e1'),
                'e2': pet('e2'),
                'e3': pet('e3'),
              },
        },
        'collectData': collectData ?? const <String, Object?>{},
      };

  Map<String, Object?> slot(String eid, int finishTime) => <String, Object?>{
        'collectId': 101002001,
        'petEntityId': eid,
        'reward': 0,
        'finishTime': finishTime,
      };

  final validConfig = <String, Object?>{
    'rows': <Object?>[
      <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 101002001},
    ],
  };

  group('可执行 / 不可执行', () {
    test('没有可采集的宠物 → 不可执行', () {
      expect(
        rule.check(ctx(rawInfo: info(pets: const <String, Object?>{})), taskInfo),
        '没有可采集的宠物',
      );
    });

    test('1 个位在采集、宠物都在采集 → 待完成，显示剩余时间', () {
      final c = ctx(
        rawInfo: info(
          pets: <String, Object?>{'e1': pet('e1')},
          collectData: <String, Object?>{'0': slot('e1', now + 120000)},
        ),
      );
      expect(rule.check(c, taskInfo), isNull);
      expect(rule.pending(c, taskInfo), '还剩 2 分钟');
      expect(rule.inlineDetail(c, taskInfo), '还剩 2 分钟');
    });

    test('1 个位在采集、还有可上宠物 → 可执行，可开 N 位', () {
      final c = ctx(
        rawInfo: info(
          collectData: <String, Object?>{'0': slot('e1', now + 120000)},
        ),
      );
      expect(rule.check(c, taskInfo), isNull);
      expect(rule.pending(c, taskInfo), isNull);
      expect(rule.inlineDetail(c, taskInfo), '可开 2 位');
    });

    test('配置行对应位在采集 → 不算可开；换到空闲位才算', () {
      final busy = ctx(
        rawInfo: info(
          collectData: <String, Object?>{'0': slot('e1', now + 120000)},
        ),
        params: <String, Object?>{
          'petCollect': <String, Object?>{
            'rows': <Object?>[
              <String, Object?>{'pos': 0, 'pet': 'e2', 'gear': 0, 'collectId': 101002001},
            ],
          },
        },
      );
      expect(rule.inlineDetail(busy, taskInfo), '可开 2 位');

      final free = ctx(
        rawInfo: info(
          collectData: <String, Object?>{'0': slot('e1', now + 120000)},
        ),
        params: <String, Object?>{
          'petCollect': <String, Object?>{
            'rows': <Object?>[
              <String, Object?>{'pos': 1, 'pet': 'e2', 'gear': 0, 'collectId': 101002001},
            ],
          },
        },
      );
      expect(rule.inlineDetail(free, taskInfo), '可开 1 位');
    });

    test('配置为空 / 半填 / 重复都不再判不可执行（能上宠物就放行）', () {
      expect(rule.check(ctx(rawInfo: info()), taskInfo), isNull);
      expect(
        rule.check(
          ctx(
            rawInfo: info(),
            params: <String, Object?>{
              'petCollect': <String, Object?>{
                'rows': <Object?>[
                  <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 0},
                ],
              },
            },
          ),
          taskInfo,
        ),
        isNull,
      );
      expect(
        rule.check(
          ctx(
            rawInfo: info(),
            params: <String, Object?>{
              'petCollect': <String, Object?>{
                'rows': <Object?>[
                  <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 101002001},
                  <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 101002001},
                ],
              },
            },
          ),
          taskInfo,
        ),
        isNull,
      );
    });

    test('有可领的位时，即使没有宠物也放行', () {
      expect(
        rule.check(
          ctx(
            rawInfo: info(
              pets: const <String, Object?>{},
              collectData: <String, Object?>{'0': slot('e1', now - 1)},
            ),
          ),
          taskInfo,
        ),
        isNull,
      );
    });

    test('按任务类型取配置：有可用行 → 后缀「可开 N 位」', () {
      final c = ctx(
        rawInfo: info(),
        byType: <String, Map<String, Object?>>{
          'pet_collect': <String, Object?>{'petCollect': validConfig},
        },
      );
      expect(rule.check(c, taskInfo), isNull);
      expect(rule.inlineDetail(c, taskInfo), '可开 1 位');
    });
  });

  group('待完成 / 后缀', () {
    test('3 个位都在采集且都不能领 → 还剩 N/N/N 分钟（没配置也一样）', () {
      final c = ctx(
        rawInfo: info(
          collectData: <String, Object?>{
            '0': slot('e1', now + 120000),
            '1': slot('e2', now + 180000),
            '2': slot('e3', now + 240000),
          },
        ),
      );
      expect(rule.check(c, taskInfo), isNull);
      expect(rule.pending(c, taskInfo), '还剩 2/3/4 分钟');
      expect(rule.inlineDetail(c, taskInfo), '还剩 2/3/4 分钟');
    });

    test('有一个位能领 → 不算待完成，后缀说「N 只可领」', () {
      final c = ctx(
        rawInfo: info(
          collectData: <String, Object?>{
            '0': slot('e1', now - 1),
            '1': slot('e2', now + 180000),
            '2': slot('e3', now + 240000),
          },
        ),
      );
      expect(rule.pending(c, taskInfo), isNull);
      expect(rule.inlineDetail(c, taskInfo), '1 只可领');
    });

    test('有空位但没配置 → 可执行，后缀只报地块事实（四态不读配置）', () {
      final c = ctx(rawInfo: info());
      expect(rule.check(c, taskInfo), isNull);
      expect(rule.pending(c, taskInfo), isNull);
      expect(rule.inlineDetail(c, taskInfo), '可开 3 位');
    });

    test('有空位且配置可用 → 可开 N 位（受空位与配置行数较小者限制）', () {
      final c = ctx(
        rawInfo: info(
          collectData: <String, Object?>{'0': slot('e1', now + 120000)},
        ),
        params: <String, Object?>{
          'petCollect': <String, Object?>{
            'rows': <Object?>[
              // 第 2 位空着，配一只没在采集的宠物 e2。
              <String, Object?>{
                'pos': 1,
                'pet': 'e2',
                'gear': 0,
                'collectId': 101002001,
              },
            ],
          },
        },
      );
      expect(rule.pending(c, taskInfo), isNull);
      expect(rule.inlineDetail(c, taskInfo), '可开 1 位');
    });

    test('不设每日完成态', () {
      expect(rule.isCompleted(ctx(rawInfo: info()), taskInfo), isFalse);
    });
  });

  group('后台下一次检查', () {
    test('有可领的位 → 现在', () {
      final c = ctx(
        rawInfo: info(
          collectData: <String, Object?>{'0': slot('e1', now - 1000)},
        ),
      );
      expect(rule.nextCheckAt(c, taskInfo), c.serverTime);
    });

    test('在采集中 → 最近一个 finishTime', () {
      final c = ctx(
        rawInfo: info(
          collectData: <String, Object?>{
            '0': slot('e1', now + 120000),
            '1': slot('e2', now + 60000),
          },
        ),
      );
      expect(
        rule.nextCheckAt(c, taskInfo),
        DateTime.fromMillisecondsSinceEpoch(now + 60000),
      );
    });

    test('没有在采集、也没有可领 → null（不猜）', () {
      expect(rule.nextCheckAt(ctx(rawInfo: info()), taskInfo), isNull);
    });
  });
}
