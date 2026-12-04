import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/widgets/daily/plan_summary.dart';

/// 方案步骤的配置摘要（`planStepSummary`）——纯文案，不依赖 UI / 网络。
///
/// 用户 2026-10-19 拍板：
/// * 默认 → `默认`；
/// * 数字 / 开关只显示改过的；选项始终显示；
/// * 高级项不展开，只标 `高级`；
/// * 最多 3 个 token，超出 → 前 2 个 + `+N`；
/// * 尊重 visibleWhen / enabledWhen。
void main() {
  TaskInfo infoOf(List<TaskParam> params,
          {String Function(Map<String, Object?>)? summarize}) =>
      TaskInfo(
        type: 'demo',
        title: '示例',
        description: '',
        params: params,
        summarize: summarize,
      );

  TaskParam intP(
    String key,
    String label, {
    int def = 0,
    int min = 0,
    int max = 99,
    bool advanced = false,
    bool Function(Map<String, Object?>)? visibleWhen,
    bool Function(Map<String, Object?>)? enabledWhen,
  }) =>
      TaskParam(
        key: key,
        label: label,
        def: def,
        min: min,
        max: max,
        advanced: advanced,
        visibleWhen: visibleWhen,
        enabledWhen: enabledWhen,
      );

  test('没有参数 / 全部默认 → 默认', () {
    expect(planStepSummary(infoOf(const []), const {}), '默认');
    final info = infoOf([
      intP('times', '刷图次数', def: 1, min: 1),
      intP('clearSec', '刷图时间', def: 30, min: 1, max: 3600),
      intP('jitterSec', '时间抖动', def: 5, advanced: true),
    ]);
    expect(planStepSummary(info, const {}), '默认');
  });

  test('选项始终显示（即使等于默认）：灵魂 / 第 12 层', () {
    const devote = TaskParam(
      key: 'devoteId',
      label: '捐献类型',
      kind: TaskParamKind.choice,
      def: 1,
      options: <String>['灵魂', '点券'],
      optionValues: <Object?>[1, 2],
    );
    expect(planStepSummary(infoOf(const [devote]), const {}), '灵魂');

    final layer = TaskParam(
      key: 'layer',
      label: '挑战层数',
      kind: TaskParamKind.choice,
      def: 12,
      options: const <String>['第 12 层（需战力 75w）', '第 11 层（需战力 60w）'],
      optionValues: const <Object?>[12, 11],
      shortOptions: const <String>['第 12 层', '第 11 层'],
    );
    expect(planStepSummary(infoOf([layer]), const {}), '第 12 层');
  });

  test('数字只显示改过的，并用短单位', () {
    final info = infoOf([
      intP('times', '刷图次数', def: 1, min: 1),
      intP('clearSec', '刷图时间', def: 30, min: 1, max: 3600),
      intP('jitterSec', '时间抖动', def: 5, advanced: true),
      const TaskParam(
        key: 'intervalSec',
        label: '刷图间隔',
        def: 1,
      ),
    ]);
    expect(
      planStepSummary(info, const {'times': 3, 'clearSec': 45}),
      '3 次 · 45 秒',
    );
    expect(
      planStepSummary(info, const {'times': 3, 'clearSec': 45, 'jitterSec': 8}),
      '3 次 · 45 秒 · 高级',
      reason: '高级项不展开，只标「高级」',
    );
    expect(
      planStepSummary(info, const {'intervalSec': 10}),
      '间隔 10 秒',
    );
  });

  test('开关：默认开被关 → shortOff；默认关被开 → shortLabel', () {
    const autoNext = TaskParam(
      key: 'autoNext',
      label: '自动挑战下一层',
      kind: TaskParamKind.bool,
      def: true,
      shortLabel: '自动下一层',
      shortOff: '仅当前层',
    );
    const nightmare = TaskParam(
      key: 'nightmare',
      label: '挑战噩梦',
      kind: TaskParamKind.bool,
      def: false,
      shortLabel: '噩梦',
    );
    final info = infoOf(const [autoNext, nightmare]);
    expect(planStepSummary(info, const {'autoNext': false}), '仅当前层');
    expect(planStepSummary(info, const {'nightmare': true}), '噩梦');
    expect(planStepSummary(info, const {'autoNext': true}), '默认');
  });

  test('可见 / 启用的参数才进摘要（扫荡开启后不再列时间抖动）', () {
    final info = infoOf([
      intP('times', '刷图次数', def: 1, min: 1),
      intP('clearSec', '刷图时间', def: 30, min: 1, max: 3600,
          enabledWhen: (v) => v['sweep'] != true),
      intP('jitterSec', '时间抖动', def: 5, advanced: true,
          visibleWhen: (v) => v['hidden'] == true),
    ]);
    expect(
      planStepSummary(info, const {'times': 3, 'clearSec': 45, 'sweep': true}),
      '3 次',
      reason: 'clearSec 被 enabledWhen 过滤；jitterSec 既高级又不可见，不标「高级」',
    );
  });

  test('道具消耗：条数', () {
    final info = infoOf([
      const TaskParam(
        key: 'consumptions',
        label: '道具消耗',
        kind: TaskParamKind.consumptions,
      ),
    ]);
    expect(
      planStepSummary(info, const {
        'consumptions': [
          {'itemId': '1'},
          {'itemId': '2'},
        ],
      }),
      '消耗 2 条',
    );
  });

  test('最多 3 个 token：超出 → 前 2 个 + +N', () {
    final info = infoOf([
      intP('times', '刷图次数', def: 1, min: 1),
      intP('clearSec', '刷图时间', def: 30, min: 1, max: 3600),
      intP('jitterSec', '时间抖动', def: 5),
      intP('intervalSec', '刷图间隔', def: 1),
    ]);
    expect(
      planStepSummary(
        info,
        const {'times': 3, 'clearSec': 45, 'jitterSec': 8, 'intervalSec': 10},
      ),
      '3 次 · 45 秒 · +2',
    );
  });

  test('任务自带 summarize 钩子优先（刷图），不再通用拼接', () {
    final info = infoOf(
      [
        intP('times', '刷图次数', def: 1, min: 1),
        intP('clearSec', '刷图时间', def: 30, min: 1, max: 3600),
      ],
      summarize: (v) => '自定义 ${v['times']}',
    );
    expect(planStepSummary(info, const {'times': 7}), '自定义 7');
  });
}
