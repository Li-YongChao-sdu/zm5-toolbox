import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/nine_tail_reward.dart';
import 'package:zm5/tasks/task.dart';

/// 白龙一次性奖励（九尾）：**背包预检要能算出「这次会发哪些道具」**。
///
/// 回归 2026-11-09 日志里的那次失败：九尾声明 `BagRewards.deferred()` →
/// 引擎放弃背包判定 → 包满时照发 → 服务端回「道具背包空间不足」→ 整任务中止、
/// 25 条一条没领。数据链其实一直都在：`WhiteDragonTask.rewardId` →
/// `Reward.subType`（逗号分隔的 9 位道具 id）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 三个一次性行（84 普通列）+ 一个每日行（resetType=1，不归这里）。
  final whiteDragonTask = <String, Object?>{
    '8440201': <String, Object?>{
      'id': 4220041,
      'rewardId': 11192,
      'resetType': 0,
      'taskClass': 84,
      'tabLabel': 2,
      'roleConditions': 0,
      'order': 1,
    },
    '8440202': <String, Object?>{
      'id': 4220042,
      'rewardId': 11193,
      'resetType': 0,
      'taskClass': 84,
      'tabLabel': 2,
      'roleConditions': 0,
      'order': 2,
    },
    '8440203': <String, Object?>{
      'id': 4220043,
      'rewardId': 11195,
      'resetType': 0,
      'taskClass': 84,
      'tabLabel': 2,
      'roleConditions': 0,
      'order': 3,
    },
    '8440301': <String, Object?>{
      'id': 4220099,
      'rewardId': 11194,
      'resetType': 1,
      'taskClass': 84,
      'tabLabel': 2,
      'roleConditions': 0,
      'order': 9,
    },
  };

  final reward = <String, Object?>{
    '11192': <String, Object?>{
      'type': 'item',
      'subType': '101022075,101001001',
      'count': '1,2',
    },
    '11193': <String, Object?>{'type': 'item', 'subType': '101022076'},
    // 非道具奖励（货币）→ 不占背包格，不该出现在 id 清单里。
    '11195': <String, Object?>{'type': 'coin', 'subType': 'energy'},
    '11194': <String, Object?>{'type': 'item', 'subType': '101022099'},
  };

  DailyContext ctx(
    Map<int, dynamic> questMap, {
    Map<String, Object?>? rewardTable,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 9, 12),
    catalog: FunctionOpenCatalog(),
    questMap: questMap,
    passedLevels: const {},
    monthCardData: null,
    liveness: 0,
    whiteDragon: <String, Object?>{},
    tables: (t) => switch (t) {
      'WhiteDragonTask' => whiteDragonTask,
      'Reward' => rewardTable ?? reward,
      _ => null,
    },
    rawInfo: const <String, Object?>{},
  );

  test('任务声明从 deferred 改成 itemsOf（引擎才做背包预检）', () {
    const task = NineTailRewardTask();
    expect(task.info.bagRewards?.kind, BagRewardsKind.itemsOf);
  });

  test('只算可领的（status==2）那几行，id 展开成 9 位 subType', () {
    final ids = nineTailRewardItemIds(
      ctx(<int, dynamic>{
        8440201: <String, Object?>{'status': 2},
        8440202: <String, Object?>{'status': 1},
        8440203: <String, Object?>{'status': 3},
      }),
    );
    expect(ids, <String>['101022075', '101001001']);
  });

  test('每日行（resetType==1）不参与一次性奖励的背包判定', () {
    final ids = nineTailRewardItemIds(
      ctx(<int, dynamic>{
        8440301: <String, Object?>{'status': 2},
      }),
    );
    expect(ids, isEmpty, reason: '每日任务由 white_dragon 那条任务负责');
  });

  test('非道具奖励（type != item）不占背包格 → 不计入', () {
    final ids = nineTailRewardItemIds(
      ctx(<int, dynamic>{
        8440201: <String, Object?>{'status': 3},
        8440203: <String, Object?>{'status': 2},
      }),
    );
    expect(ids, isEmpty);
  });

  test('Reward 表缺行 → 判不了 → 空（引擎当「没有道具奖励」不拦）', () {
    final ids = nineTailRewardItemIds(
      ctx(<int, dynamic>{
        8440201: <String, Object?>{'status': 2},
      }, rewardTable: <String, Object?>{}),
    );
    expect(ids, isEmpty);
  });
}
