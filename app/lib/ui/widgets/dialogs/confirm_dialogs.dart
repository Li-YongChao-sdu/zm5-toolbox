import 'package:flutter/material.dart';

import '../../../tasks/registry.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../../window_size.dart';
import '../zm5_button.dart';

/// 破坏性/覆盖类操作的统一确认框：必须有明确的「确定」按钮（产品要求）。
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String okLabel = '确定',
  bool danger = true,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      // 手机：正文较长时整体可滚，按钮固定。
      scrollable: MediaQuery.sizeOf(c).width < kCompactMaxWidth,
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Text(message, style: const TextStyle(fontSize: Zm5Text.body)),
      ),
      actions: [
        Zm5Button(
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(c, false),
        ),
        Zm5Button(
          label: okLabel,
          kind: danger ? Zm5ButtonKind.danger : Zm5ButtonKind.primary,
          onPressed: () => Navigator.pop(c, true),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// 跑前危险步骤总确认（命中 guard.json 时弹）。
Future<bool> confirmDangerSteps(
  BuildContext context, {
  required List<String> hits,
  required String action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      // 命中的危险步骤最多列 20 条，手机上可能超过一屏：整体可滚。
      scrollable: MediaQuery.sizeOf(c).width < kCompactMaxWidth,
      title: const Text('包含危险步骤'),
      content: SizedBox(
        width: Density.dialogContentMaxWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$action 会做这些撤不回来的操作：',
                style: const TextStyle(fontSize: Zm5Text.body)),
            const SizedBox(height: Gaps.sm),
            for (final h in hits.take(20))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $h',
                    style: TextStyle(
                        fontSize: Zm5Text.caption, color: context.zc.danger)),
              ),
            if (hits.length > 20) Text('… 共 ${hits.length} 项'),
            const SizedBox(height: Gaps.sm),
            Text('确定要继续吗？',
                style: TextStyle(fontSize: Zm5Text.body, color: context.zc.muted)),
          ],
        ),
      ),
      actions: [
        Zm5Button(
          label: '取消',
          kind: Zm5ButtonKind.ghost,
          onPressed: () => Navigator.pop(c, false),
        ),
        Zm5Button(
          label: '继续执行',
          kind: Zm5ButtonKind.primary,
          onPressed: () => Navigator.pop(c, true),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// 危险路由判断：步骤集合里会命中 guard 的任务说明列表。
List<String> dangerHitsOfSteps(
  Iterable<String> taskTypes, {
  required Set<String> spendTicket,
  required Set<String> irreversible,
}) {
  final out = <String>[];
  final seen = <String>{};
  for (final type in taskTypes) {
    if (!seen.add(type)) continue;
    final task = buildTask(type);
    if (task == null) continue;
    final bad = task.info.routes
        .where((r) => spendTicket.contains(r) || irreversible.contains(r))
        .toList(growable: false);
    if (bad.isNotEmpty) {
      out.add('${task.info.title}（${bad.join('、')}）');
    }
  }
  return out;
}
