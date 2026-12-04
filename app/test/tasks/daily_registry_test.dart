import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/registry.dart';
import 'package:zm5/tasks/task.dart';

/// `daily_registry` 只该补「可执行性规则」，其余元数据一律取自任务文件
/// （`TaskInfo`）——否则同一份信息两处各写一遍会漂移，且 **`bagRewards` 一旦
/// 在手抄的条目里漏掉，运行期的背包保护就会静默失效**（P0）。
void main() {
  test('daily_registry 的元数据与任务文件一致（含 bagRewards）', () {
    for (final e in taskRegistry.entries) {
      final info = e.value().info;
      final daily = getDailyTaskInfo(e.key);
      expect(daily, isNotNull, reason: '${e.key} 不在日常注册表里');
      expect(daily!.title, info.title, reason: '${e.key} title 漂移');
      expect(daily.routes, info.routes, reason: '${e.key} routes 漂移');
      expect(daily.bagRewards, isNotNull,
          reason: '${e.key} 丢了 bagRewards → 运行期背包保护失效');
      expect(daily.bagRewards!.kind, info.bagRewards!.kind,
          reason: '${e.key} bagRewards 形态漂移');
    }
  });
}
