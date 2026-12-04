import '../../daily_task.dart';

/// 任务状态 → 详情右侧文案（1 进行中 / 2 可领 / 3 已领 / 其余 未开始）。
String activityStatusText(int status) => switch (status) {
  3 => '已领',
  2 => '可领',
  1 => '进行中',
  _ => '未开始',
};

/// 任务状态 → 详情行色调。
DetailTone activityStatusTone(int status) => switch (status) {
  3 => DetailTone.done,
  2 => DetailTone.claimable,
  _ => DetailTone.plain,
};
