import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/services/save_state.dart';

void main() {
  test('感恩节回包更新独立登录进度，保留原登录有礼', () {
    final save = SaveState(FakeClock(DateTime(2026, 12, 2)));
    save.enter(0, {
      'code': 200,
      'info': {
        'landingReward': {'day': 3},
        'landingRewardOther': {'day': 0},
      },
    });
    save.applyResponse('scene.activityHandler.getLandingRewardOther', {
      'code': 200,
      'landingReward': {'day': 1},
    });
    final info = save.info as Map;
    expect(info['landingReward'], {'day': 3});
    expect(info['landingRewardOther'], {'day': 1});
  });
  test('遗迹结算回包进度从权威回包更新', () {
    final save = SaveState(FakeClock(DateTime(2026, 12, 2)));
    save.enter(0, {
      'code': 200,
      'info': {
        'relicTreasure': {'curId': 0, 'progress': {}},
      },
    });
    save.applyResponse('scene.activityHandler.endRelicTreasure', {
      'code': 200,
      'relicTreasure': {
        'curId': 101,
        'progress': {
          '101': {'win': 1},
        },
      },
    });
    expect((save.info as Map)['relicTreasure'], {
      'curId': 101,
      'progress': {
        '101': {'win': 1},
      },
    });
  });
  test('遗迹收尾先于活跃，同时保留原步骤索引及普通步骤顺序', () {
    final steps = [
      PlanStep(taskType: 'liveness_reward'),
      PlanStep(taskType: 'ordinary1'),
      PlanStep(taskType: 'relic_task_reward'),
      PlanStep(taskType: 'ordinary2'),
    ];
    expect(seasonalExecutionOrder(steps), [1, 3, 2, 0]);
    expect(steps.first.taskType, 'liveness_reward');
    expect(
      seasonalExecutionOrder([
        PlanStep(taskType: 'a'),
        PlanStep(taskType: 'b'),
      ]),
      [0, 1],
    );
  });
}
