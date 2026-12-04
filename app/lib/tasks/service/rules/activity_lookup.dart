import '../../../domain/function_open.dart';
import '../../daily_task.dart';

/// 取任务**当前这一期**的活动行。
///
/// 活动返场时游戏可能新开一条 `Activity`（新 id / 新名字），并把
/// `FunctionOpen[name].activityId` 指过去。任务文件里的 `activityId` 是上一期
/// 写死的值（如龙宫 2044 / 登高 2066），**不能直接拿它判活动窗**；否则配置
/// 已经更新到新一期，我们仍会被旧 id 判「活动已结束」。
///
/// 解析顺序：
/// 1. `functionOpenName` 能从 catalog 现取当期 id（[FunctionOpenActivityLookup]）→ 用它；
/// 2. 否则退回任务声明的 `activityId`（周末在线这类没有 FunctionOpen 行的任务）。
///
/// 认不出 → null（不猜）。
ActivityEntry? currentActivity(
  FunctionOpenCatalogBase catalog,
  DailyTaskInfo task,
) {
  final name = task.functionOpenName;
  int? id;
  if (name != null && catalog is FunctionOpenActivityLookup) {
    id = (catalog as FunctionOpenActivityLookup)
        .activityIdForFunctionOpen(name);
  }
  id ??= task.activityId;
  return id == null ? null : catalog.getActivity(id);
}
