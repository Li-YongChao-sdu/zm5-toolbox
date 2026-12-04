import 'package:flutter/material.dart';

import '../../services/run_trace.dart';
import '../theme.dart';

/// 单步执行状态图标：待执行（占位）/ 运行中（转圈）/ 已完成 / 失败 / 跳过。
///
/// 「日常」的方案步骤行与「一键」的任务行共用，保证两处观感一致。
class StepStatusIcon extends StatelessWidget {
  const StepStatusIcon(this.status, {super.key, this.size = 16});

  final StepStatus status;
  final double size;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case StepStatus.pending:
        // 占位（不画东西），保持行左右对齐不乱跳。
        return SizedBox(width: size, height: size);
      case StepStatus.running:
        return SizedBox(
          width: size,
          height: size,
          child: const CircularProgressIndicator(strokeWidth: 2),
        );
      case StepStatus.done:
        return Icon(Icons.check_circle, size: size, color: context.zc.ok);
      case StepStatus.failed:
        return Icon(Icons.cancel, size: size, color: context.zc.danger);
      case StepStatus.skipped:
        return Icon(
          Icons.remove_circle_outline,
          size: size,
          color: context.zc.muted,
        );
    }
  }
}

/// 状态文字（已完成 / 运行中 / 失败 / 跳过）—— 没状态时返回空。
String stepStatusLabel(StepStatus status) => switch (status) {
  StepStatus.pending => '',
  StepStatus.running => '运行中',
  StepStatus.done => '已完成',
  StepStatus.failed => '失败',
  StepStatus.skipped => '跳过',
};

/// 状态文字颜色。
Color stepStatusColor(BuildContext context, StepStatus status) =>
    switch (status) {
      StepStatus.pending => context.zc.muted,
      StepStatus.running => context.zc.info,
      StepStatus.done => context.zc.ok,
      StepStatus.failed => context.zc.danger,
      StepStatus.skipped => context.zc.muted,
    };
