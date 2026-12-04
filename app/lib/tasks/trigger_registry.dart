/// 任务**触发 / 只读读取**注册表 —— 调度器与任务之间的唯一接口。
///
/// 为什么单独一张表：`services/background_service.dart` 只按 `taskType` 查这里，
/// **不认识任何具体任务的路由与字段**（契约见 `tasks/trigger.dart`）。加任务时：
///
/// 1. 在任务文件里写一个 `TaskTrigger`（需要问服务器才知道状态时再写 `TaskProbe`）；
/// 2. 在下面 [_builtinTriggers] / [_builtinProbes] 加一行。
///
/// **没登记的任务保持旧行为**：调度器仍用引擎聚合出来的 `nextCheckAt`，任何信号都叫醒它
/// —— 所以「只接入两个任务」不等于其它后台任务失效（用户要求：其它任务行为不变）。
library;

import 'elite_daily_quest.dart';
import 'holiday_welfare.dart';
import 'trigger.dart';
import 'white_dragon.dart';

/// 内置触发声明（只放**已经接好后台自动执行**的任务）。
const Map<String, TaskTrigger> _builtinTriggers = <String, TaskTrigger>{
  'holiday_welfare': HolidayWelfareTrigger(),
  'white_dragon': WhiteDragonTrigger(),
  // 精英日常：只接取 + 领取，进度靠外部（刷图/手动）推 → 不排时刻，只等信号。
  'elite_daily_quest': EliteDailyQuestTrigger(),
};

/// 需要「必须问服务器才知道状态」的任务。
///
/// **现在是空的**：盛典福利与新手养成的状态都能从会话存档镜像判出来（`info.quest` 的
/// `status` / `info.holidayWelfare`），按红线②「不凭空多读服务端」不给它们登记 probe。
/// 以后真出现这类任务（例如状态只在某个面板回包里）再登记，且**先登记
/// `docs/DEVIATIONS.md`** 说明这条读取与官方客户端的对应关系。
const Map<String, TaskProbe> _builtinProbes = <String, TaskProbe>{};

/// 运行期可变的查表（`for test` 登记会临时改它）。
final Map<String, TaskTrigger> _triggers = Map<String, TaskTrigger>.of(
  _builtinTriggers,
);
final Map<String, TaskProbe> _probes = Map<String, TaskProbe>.of(_builtinProbes);

/// 这个任务的触发声明；没登记 → null（调度器退回旧行为）。
TaskTrigger? triggerOf(String taskType) => _triggers[taskType];

/// 这个任务的只读读取；没登记 → null（判定只用会话存档镜像）。
TaskProbe? probeOf(String taskType) => _probes[taskType];

/// 测试专用：临时登记一条触发声明（用完调 [resetTriggerRegistryForTest]）。
void registerTriggerForTest(String taskType, TaskTrigger trigger) =>
    _triggers[taskType] = trigger;

/// 测试专用：临时登记一条只读读取。
void registerProbeForTest(String taskType, TaskProbe probe) =>
    _probes[taskType] = probe;

/// 测试专用：复原成内置表（避免用例之间互相污染）。
void resetTriggerRegistryForTest() {
  _triggers
    ..clear()
    ..addAll(_builtinTriggers);
  _probes
    ..clear()
    ..addAll(_builtinProbes);
}
