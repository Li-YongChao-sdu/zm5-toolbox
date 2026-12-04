import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/garden.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/rules/garden.dart';
import 'package:zm5/tasks/task.dart';

/// 联盟药园的状态规则（用户 2026-10-28 口径）。
///
/// **两侧分开判**：
/// * **右侧任务库 / 积木**（`ctx.taskCatalog`）—— 只报地块事实：
///   熟 → `可收取 N 块`；在长 → `还剩 90/30 分钟`；空地有种子 → `待种植 N 块`；
///   空地没种子 → `没有可种的种子`。**绝不读方案配置**，也**不出现「等盟友」**。
/// * **左侧方案步骤 / 后台队列 / 一键方案** —— 按 `params.garden` 说话：
///   勾了琼浆浇灌 → 够浇 `可浇 N 次琼浆`（下一次检查=现在）/ 一次都不够 `琼浆不够`（待完成）；
///   没勾（含没配置）→ `等盟友 N 块`（+10 分钟）。
const int _nowMs = 1793000000000;
const int _plant = 180000001;

/// 真实道具 id（表里的 505 段是废弃 id；种子 = 101033000+order，琼浆 = 官方常量）。
const String _seed = '101033001';
const String _pulpProp = '101026003';

final Map<String, Object?> _props = <String, Object?>{
  '101033001': <String, Object?>{'name': '经验瑶草种子'},
  '101026003': <String, Object?>{'name': '琼浆'},
};

void main() {
  final rule = GardenRule();

  // 经验瑶草：一轮 5 个果实 = 保底 1 + 浇 4 次，每次吃 2 个琼浆。
  final plants = <String, Object?>{
    '180000001': <String, Object?>{
      'id': 90000001,
      'name': '经验瑶草',
      'seedPropId': 50516521,
      'fruiCount': 5,
      'fertilizePropId': 50512979,
      'fertilizePropNum': 2,
      'order': 1,
    },
  };

  final task = DailyTaskInfo(
    type: 'garden',
    title: '联盟药园',
    description: '',
    group: '其他',
    routes: const <String>[],
    params: const <TaskParam>[],
    executabilityRules: const <String>['garden'],
    statusCopy: const TaskStatusCopy(blocked: '没有可种的种子'),
  );

  Map<String, Object?> soil({
    int? finishTime,
    int pickNum = 0,
    int fertilizeNum = 0,
  }) => <String, Object?>{
    'plantId': _plant,
    'finishTime': finishTime ?? _nowMs - 1000,
    'needTime': 7200000,
    'pickNum': pickNum,
    'fertilizeNum': fertilizeNum,
  };

  Map<String, Object?> info({
    int soilCnt = 1,
    Map<String, Object?>? soils,
  }) => <String, Object?>{
    'garden': <String, Object?>{
      'uid': 4242,
      'soilCnt': soilCnt,
      'serverTime': _nowMs,
      'soil': soils ?? const <String, Object?>{},
    },
  };

  /// 一份药园配置（`params.garden`）。
  Map<String, Object?> gardenCfg({bool pulp = false}) => <String, Object?>{
    'rows': <Object?>[
      <String, Object?>{'pos': 0, 'plantId': _plant},
    ],
    kGardenPulpParam: pulp,
    kGardenOnlyHarvestParam: false,
  };

  DailyContext ctx(
    Object? rawInfo, {
    int seedCount = 9,
    int pulpCount = 9,
    bool taskCatalog = false,
    Map<String, Object?>? gardenParams,
    bool bagKnown = true,
  }) {
    final stepParams = gardenParams == null
        ? const <String, Object?>{}
        : <String, Object?>{'garden': gardenParams};
    return DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: DateTime.fromMillisecondsSinceEpoch(_nowMs),
      catalog: FunctionOpenCatalog(),
      questMap: const <int, dynamic>{},
      passedLevels: const <int, int>{},
      monthCardData: null,
      liveness: 0,
      rawInfo: rawInfo,
      tables: (t) => switch (t) {
        'GardenPlant' => plants,
        'Prop' => _props,
        _ => null,
      },
      // 背包按**道具 id 字符串**查（`info.bag.item` 的键就是字符串）。
      bagCount: bagKnown
          ? (id) => switch (id) {
              _seed => seedCount,
              _pulpProp => pulpCount,
              _ => 0,
            }
          : null,
      stepParams: stepParams,
      stepParamsByType: gardenParams == null
          ? const <String, Map<String, Object?>>{}
          : <String, Map<String, Object?>>{
              'garden': stepParams,
            },
      taskCatalog: taskCatalog,
    );
  }

  group('右侧积木（只报地块事实，不读配置）', () {
    test('熟了 → 可执行「可收取 1 块」（琼浆满不满都一样）', () {
      for (final f in <int>[0, 4]) {
        final c = ctx(
          info(soils: <String, Object?>{'0': soil(fertilizeNum: f)}),
          taskCatalog: true,
        );
        expect(rule.check(c, task), isNull);
        expect(rule.pending(c, task), isNull);
        expect(rule.inlineDetail(c, task), '可收取 1 块');
      }
    });

    test('在长 → 待完成「还剩 90/30 分钟」', () {
      final c = ctx(
        info(
          soilCnt: 2,
          soils: <String, Object?>{
            '0': soil(finishTime: _nowMs + 90 * 60000),
            '1': soil(finishTime: _nowMs + 30 * 60000),
          },
        ),
        seedCount: 0,
        taskCatalog: true,
      );
      expect(rule.check(c, task), isNull);
      expect(rule.pending(c, task), '还剩 90/30 分钟');
      expect(rule.inlineDetail(c, task), isNull);
    });

    test('全空地 + 有种子 → 可执行「待种植 2 块」', () {
      final c = ctx(info(soilCnt: 2), taskCatalog: true);
      expect(rule.check(c, task), isNull);
      expect(rule.pending(c, task), isNull);
      expect(rule.inlineDetail(c, task), '待种植 2 块');
    });

    test('全空地 + 一颗种子都没有 → 不可执行', () {
      final c = ctx(info(soilCnt: 1), seedCount: 0, taskCatalog: true);
      expect(rule.check(c, task), '没有可种的种子');
    });

    test('到点已收、只剩铲 → 「待铲除 1 块」', () {
      final c = ctx(
        info(soils: <String, Object?>{'0': soil(pickNum: 1)}),
        taskCatalog: true,
      );
      expect(rule.check(c, task), isNull);
      expect(rule.inlineDetail(c, task), '待铲除 1 块');
    });

    test('护栏：右侧就算被塞了方案配置（pulp 开）也只报事实，绝不出现「等盟友」', () {
      final c = ctx(
        info(soils: <String, Object?>{'0': soil(fertilizeNum: 1)}),
        taskCatalog: true,
        // 故意把方案的配置塞进来：右侧是积木，读它就是架构倒置。
        gardenParams: gardenCfg(pulp: true),
        pulpCount: 99,
      );
      expect(rule.check(c, task), isNull);
      expect(rule.pending(c, task), isNull, reason: '熟地 = 可执行，不该落进待完成');
      expect(rule.inlineDetail(c, task), '可收取 1 块');
    });
  });

  group('左侧（按配置说话）', () {
    test('熟地琼浆已满 → 可执行「可收 1 块」（两种配置都一样）', () {
      for (final pulp in <bool>[false, true]) {
        final c = ctx(
          info(soils: <String, Object?>{'0': soil(fertilizeNum: 4)}),
          gardenParams: gardenCfg(pulp: pulp),
        );
        expect(rule.check(c, task), isNull);
        expect(rule.pending(c, task), isNull);
        expect(rule.inlineDetail(c, task), '可收 1 块');
        expect(rule.nextCheckAt(c, task)!.millisecondsSinceEpoch, _nowMs);
      }
    });

    test('勾了浇灌 + 琼浆够 → 可执行「可浇 3 次琼浆」，下一次检查=现在', () {
      final c = ctx(
        info(soils: <String, Object?>{'0': soil(fertilizeNum: 1)}), // 还差 3 次
        gardenParams: gardenCfg(pulp: true),
        pulpCount: 9, // 9 ÷ 2 = 4 ≥ 3
      );
      expect(rule.check(c, task), isNull);
      expect(rule.pending(c, task), isNull);
      expect(rule.inlineDetail(c, task), '可浇 3 次琼浆');
      expect(rule.nextCheckAt(c, task)!.millisecondsSinceEpoch, _nowMs);
    });

    test('勾了浇灌但一次都浇不起 → 待完成「琼浆不够」，不排定时', () {
      final c = ctx(
        info(soils: <String, Object?>{'0': soil(fertilizeNum: 1)}),
        gardenParams: gardenCfg(pulp: true),
        pulpCount: 1, // 每次要 2 个
      );
      expect(rule.check(c, task), isNull);
      expect(rule.pending(c, task), '琼浆不够');
      expect(rule.nextCheckAt(c, task), isNull);
    });

    test('没勾浇灌 → 待完成「等盟友 1 块」，+10 分钟回来看', () {
      final c = ctx(
        info(soils: <String, Object?>{'0': soil(fertilizeNum: 1)}),
        gardenParams: gardenCfg(),
        pulpCount: 9,
      );
      expect(rule.check(c, task), isNull);
      expect(rule.pending(c, task), '等盟友 1 块');
      expect(
        rule.nextCheckAt(c, task)!.millisecondsSinceEpoch,
        _nowMs + kGardenRecheckMinutes * 60000,
      );
      expect(kGardenRecheckMinutes, 10);
    });

    test('没配置（老方案 / 直接加一步）→ 按默认值「等盟友」', () {
      final c = ctx(info(soils: <String, Object?>{'0': soil(fertilizeNum: 1)}));
      expect(rule.pending(c, task), '等盟友 1 块');
    });

    test('多块地能浇几次：按每块自己的消耗从前往后贪心', () {
      final c = ctx(
        info(
          soilCnt: 2,
          soils: <String, Object?>{
            '0': soil(fertilizeNum: 0), // 还差 4 次
            '1': soil(fertilizeNum: 0), // 还差 4 次
          },
        ),
        gardenParams: gardenCfg(pulp: true),
        pulpCount: 10, // 10 ÷ 2 = 5 次
      );
      expect(rule.inlineDetail(c, task), '可浇 5 次琼浆');
      expect(rule.pending(c, task), isNull);
    });

    test('背包数量判不了（没有背包回调）→ 不拦，交给服务端', () {
      final c = ctx(
        info(soils: <String, Object?>{'0': soil(fertilizeNum: 1)}),
        gardenParams: gardenCfg(pulp: true),
        bagKnown: false,
      );
      expect(rule.check(c, task), isNull);
      expect(rule.inlineDetail(c, task), '可浇 3 次琼浆');
    });

    test('有能收的块 + 还有待浇的块 → 可执行（先收能收的）', () {
      final c = ctx(
        info(
          soilCnt: 2,
          soils: <String, Object?>{
            '0': soil(fertilizeNum: 4),
            '1': soil(fertilizeNum: 1),
          },
        ),
        gardenParams: gardenCfg(),
      );
      expect(rule.check(c, task), isNull);
      expect(rule.pending(c, task), isNull);
      expect(rule.inlineDetail(c, task), '可收 1 块');
    });

    test('空地 + 有种子 → 可执行「可种 2 块」', () {
      final c = ctx(info(soilCnt: 2));
      expect(rule.check(c, task), isNull);
      expect(rule.inlineDetail(c, task), '可种 2 块');
    });

    test('全空地 + 没种子 → 不可执行', () {
      final c = ctx(info(soilCnt: 1), seedCount: 0);
      expect(rule.check(c, task), '没有可种的种子');
    });

    test('一块地都没开垦 → 「药园没有地块」', () {
      expect(rule.check(ctx(info(soilCnt: 0)), task), '药园没有地块');
    });

    test('还没读到药园（镜像里没有 garden）→ 不表态', () {
      expect(rule.check(ctx(const <String, Object?>{}), task), isNull);
      expect(rule.pending(ctx(const <String, Object?>{}), task), isNull);
    });

    test('在长的 → 下一次检查 = 现在 + 10 分钟（盟友可能浇仙露提前成熟）', () {
      final c = ctx(
        info(
          soilCnt: 2,
          soils: <String, Object?>{
            '0': soil(finishTime: _nowMs + 90 * 60000),
            '1': soil(finishTime: _nowMs + 30 * 60000),
          },
        ),
        seedCount: 0,
      );
      expect(rule.pending(c, task), '还剩 90/30 分钟');
      expect(
        rule.nextCheckAt(c, task)!.millisecondsSinceEpoch,
        _nowMs + kGardenRecheckMinutes * 60000,
      );
    });

    test('右侧积木在长的 → 同样 10 分钟轮询（发现仙露提前与配置无关）', () {
      final c = ctx(
        info(soils: <String, Object?>{
          '0': soil(finishTime: _nowMs + 60 * 60000),
        }),
        taskCatalog: true,
      );
      expect(
        rule.nextCheckAt(c, task)!.millisecondsSinceEpoch,
        _nowMs + kGardenRecheckMinutes * 60000,
      );
    });

    test('在长的被浇仙露、finishTime 提前到点且琼浆已满 → 立刻可收（不再等）', () {
      // 下一趟读到服务端已把 finishTime 提前到过去、盟友也把琼浆浇满（fertilizeNum=4）。
      final c = ctx(
        info(soils: <String, Object?>{'0': soil(fertilizeNum: 4)}),
      );
      expect(rule.check(c, task), isNull);
      expect(rule.nextCheckAt(c, task)!.millisecondsSinceEpoch, _nowMs);
    });

    test('等盟友 + 另有在长的 → 统一 10 分钟回来看', () {
      final c = ctx(
        info(
          soilCnt: 2,
          soils: <String, Object?>{
            '0': soil(fertilizeNum: 1),
            '1': soil(finishTime: _nowMs + 5 * 60000),
          },
        ),
        seedCount: 0,
      );
      expect(
        rule.nextCheckAt(c, task)!.millisecondsSinceEpoch,
        _nowMs + kGardenRecheckMinutes * 60000,
      );
    });
  });

  test('循环型：不设每日完成态', () {
    final c = ctx(info(soils: <String, Object?>{'0': soil(fertilizeNum: 4)}));
    expect(rule.isCompleted(c, task), isFalse);
  });
}
