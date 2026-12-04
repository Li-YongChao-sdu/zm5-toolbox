/// 任务目录 / 奖励文本 / 可执行性 —— UI 读取「任务领域」的**唯一入口**（DEV.md §3.1）。
///
/// UI 只认本文件，不再直接 import 下层（`tasks/` 的具体文件）。这里**不重复实现**
/// 任何逻辑（P4 单一事实源）：纯类型 / 常量 / 纯函数一律从原实现**转出**。
///
/// 注：任务清单视图（`allDailyTaskInfos` / `getDailyTaskInfo` / `buildTask`）属**顶层契约**
/// （`tasks/task.dart`、`tasks/registry.dart`），UI 仍可直接 import，不在此收口
/// —— 与 `app/test/arch/arch_test.dart` A2 对 engine 的口径一致。
library;

// 奖励 / 获得物的显示名（**纯函数**，已下移到 domain）。
export '../domain/reward_text.dart';

// 可执行性引擎（实现仍在 `tasks/service/`；此处只把**类型**暴露给 UI，
// 实例由 `bootstrap.dart` 的 `executabilityEngineProvider` 提供）。
export '../tasks/service/executability_engine.dart' show ExecutabilityEngine;
