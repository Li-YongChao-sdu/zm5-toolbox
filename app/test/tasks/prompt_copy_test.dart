import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/registry.dart';
import 'package:zm5/tasks/task.dart';

/// **提示文案不许带账号数据**（用户 2026-11-08 拍板）。
///
/// 「提示文案」= `TaskInfo.description`（任务名右侧问号 / 参数弹窗副标题）
/// + `TaskParam.hint`（输入框下面那句）。它们是**说明规则**的，属于任务定义，
/// 换账号、换存档、上午下午都不该变。以前镇妖塔的「挑战轮数」提示会把
/// 「能打第 16 层」拼进去、刷图次数提示会拼「还剩 N 次」—— 同一个任务在不同
/// 账号上文案不一样，模板/缓存也容易串。
///
/// 账号相关信息**只放状态芯片的后缀**（规则 `inlineDetail`，如「第 1 层 · 剩余 5 次」），
/// 那里本来就是随存档变的，且要求 ≤14 字。这里两道闸长期钉死：
/// * **静态**：源码里 `hint:` / `description:` 一句不许有字符串插值（连常量数值也不拼，
///   免得常量改了文案不跟着改）；
/// * **上下文无关**：同一任务在两份差别很大的存档上，文案必须逐字相同
///   （防「用变量 / 函数把账号数据透传进 hint」绕过第一道）。
void main() {
  test('提示文案里不许有字符串插值（hint / description 一律静态）', () {
    final bad = <String>[];
    final dir = Directory('lib/tasks');
    final files = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      final lines = f.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (!RegExp(r'^\s*(hint|description)\s*:').hasMatch(lines[i])) continue;
        // 一句提示可以由几行相邻字符串字面量拼成（`'a' 'b'`），都算这一句。
        final block = StringBuffer(lines[i]);
        for (var j = i + 1; j < lines.length && j <= i + 8; j++) {
          if (!RegExp(r'''^\s*['"]''').hasMatch(lines[j])) break;
          block.writeln(lines[j]);
        }
        if (block.toString().contains(r'$')) {
          bad.add('${f.path.replaceAll(r'\', '/')}:${i + 1}');
        }
      }
    }
    expect(
      bad,
      isEmpty,
      reason:
          '这些提示文案拼了内容（插值）：\n  ${bad.join('\n  ')}\n'
          '提示只讲规则、不拼账号数据也不拼常量数值；能打第几层 / 剩几次放「可执行」后缀。',
    );
  });

  test('换一份存档，提示文案必须逐字不变（不许透传账号数据）', () {
    DailyContext ctxOf({
      required int power,
      required int demonTowerCount,
      required Object? demonTower,
      required Map<int, int> dungeonDaily,
      required int roleLevel,
    }) =>
        DailyContext(
          slot: SlotInfo(index: 0, roleLevel: roleLevel),
          serverTime: DateTime(2026, 11, 8, 12),
          catalog: FunctionOpenCatalog(),
          questMap: const <int, dynamic>{},
          passedLevels: const <int, int>{},
          monthCardData: null,
          liveness: 0,
          power: power,
          demonTowerCount: demonTowerCount,
          demonTower: demonTower,
          dungeonDaily: dungeonDaily,
          tables: (_) => null,
        );

    // 小号：战力只够低层、塔刚开；大号：战力拉满、塔打到 16 层、次数快用完。
    final small = ctxOf(
      power: 300000,
      demonTowerCount: 5,
      demonTower: const <String, Object?>{
        'count': 5,
        'cur': <String, Object?>{'layer': 1, 'index': -1},
        'bestRecord': <String, Object?>{'layer': 1, 'index': -1},
      },
      dungeonDaily: const <int, int>{4: 0},
      roleLevel: 100,
    );
    final big = ctxOf(
      power: 900000,
      demonTowerCount: 1,
      demonTower: const <String, Object?>{
        'count': 1,
        'cur': <String, Object?>{'layer': 16, 'index': 4},
        'bestRecord': <String, Object?>{'layer': 16, 'index': 4},
      },
      dungeonDaily: const <int, int>{4: 2},
      roleLevel: 168,
    );

    List<String> promptsOf(TaskInfo info, DailyContext ctx) => <String>[
          info.description,
          if (info.paramsFor != null)
            for (final p in info.paramsFor!(ctx)) p.hint,
        ];

    for (final info in allTaskInfos()) {
      final a = promptsOf(info, small);
      final b = promptsOf(info, big);
      expect(
        b,
        a,
        reason:
            '${info.type} 的提示文案随存档变了：\n  小号 $a\n  大号 $b\n'
            '提示只讲规则；账号相关的数字放到「可执行」后缀（inlineDetail）。',
      );
    }
  });
}
