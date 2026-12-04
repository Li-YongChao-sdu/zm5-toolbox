import '../../domain/plan.dart';
import '../registry.dart';
import '../task.dart';

/// 危险路由检查服务（原 registry.dart 中的 dangerousStepsOf）。
///
/// 扫描方案里所有启用的步骤，找出命中「点券路由」或「不可逆路由」的任务，
/// 返回给 UI 做「危险确认」弹窗。
List<String> dangerousStepsOf(
  Plan plan, {
  required Set<String> spendTicket,
  required Set<String> irreversible,
}) {
  final out = <String>[];
  for (final step in plan.steps) {
    if (!step.enabled) continue;
    final task = buildTask(step.taskType);
    if (task == null) continue;
    final bad = task.info.routes
        .where((r) => spendTicket.contains(r) || irreversible.contains(r))
        .toList(growable: false);
    // 按参数才危险的（如联盟贡献选点券档）——路由名本身是安全的，补在这里。
    final params = taskParamRisksOf(task.info, step.params);
    if (bad.isNotEmpty || params.isNotEmpty) {
      final parts = <String>[...bad, ...params];
      out.add('${task.info.title}（${parts.join('、')}）');
    }
  }
  return out;
}

/// 步骤参数命中的「按参数危险」说明（未命中返回空）。
List<String> taskParamRisksOf(TaskInfo info, Map<String, Object?> params) => <String>[
      for (final r in info.paramRisks)
        if ('${params[r.key]}' == '${r.value}') r.note,
    ];