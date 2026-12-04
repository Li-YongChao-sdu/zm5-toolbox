import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/spend_decl.dart';
import 'package:zm5/tasks/registry.dart';

/// **消耗声明守卫**（2026-11-08）。
///
/// 病根：任务会花道具，但"花什么"只写在配置表里，代码不读 —— 于是
/// ① 材料在仓库时不会先取进背包（用户 2026-11-07 报的翅膀解锁失败）；
/// ② 四态判不出材料够不够，芯片一直是绿的。
///
/// 这里守四件事：
/// 1. `assets/routes/spend.json` 能解析，且每条路由**真有任务在用**（防空行）；
/// 2. **会扣背包道具的路由**，所属任务必须显式表态 `spends`（none / table / runtime）；
/// 3. 声明成 `table` 的任务，它的路由必须在表里有对应行（防空声明）；
/// 4. 每条规则都有 table + row，且 scope 合法。
void main() {
  final file = File('assets/routes/spend.json');
  final decoded = jsonDecode(file.readAsStringSync());
  final catalog = SpendCatalog.fromJson(
    Map<String, Object?>.from(decoded as Map),
  );

  /// **会扣背包道具**的路由（人工白名单，每条一行依据）。
  ///
  /// 新增一条任务时如果它发了这里面的路由却没写 `spends`，第 2 条会红 ——
  /// 这正是"翅膀漏了半年没人发现"要防的。
  const consuming = <String, String>{
    'scene.wingHandler.upgrade': '翅膀激活/进阶扣 Wing 表材料',
    'scene.recordHandler.openPack': '开格扣仙织革（OpenPack 表）',
    'scene.itemHandler.batchUseItem': '批量使用消耗品',
    'scene.characterHandler.useMedical': '服用丹药扣背包里的丹药',
    'scene.gardenHandler.fertilization': '药园浇琼浆',
    'scene.titleHandler.activeTitle': '称号激活/进阶扣 TitleOpen 条件道具',
  };

  test('声明表能解析，且每条路由都有任务在用（防空行）', () {
    expect(catalog.isEmpty, isFalse, reason: 'spend.json 没读出来');
    final taskRoutes = <String>{for (final i in allTaskInfos()) ...i.routes};
    final orphans = catalog.routes.where((r) => !taskRoutes.contains(r));
    expect(orphans, isEmpty,
        reason: '这些路由在 spend.json 里，但没有任务声明会用到：\n'
            '${orphans.join('\n')}');
  });

  test('每条规则都有 table + row（空规则等于没声明）', () {
    final bad = <String>[];
    catalog.rules.forEach((route, rule) {
      if (rule.table.isEmpty || rule.row.isEmpty) bad.add(route);
    });
    expect(bad, isEmpty, reason: '缺 table/row：${bad.join('、')}');
  });

  test('会扣道具的路由，所属任务必须表态 spends', () {
    final bad = <String>[];
    for (final info in allTaskInfos()) {
      if (info.spends != null) continue;
      final hit = info.routes.where(consuming.containsKey).toList();
      if (hit.isNotEmpty) {
        bad.add('${info.type} → ${hit.join('、')}'
            '（${hit.map((r) => consuming[r]).join('；')}）');
      }
    }
    expect(
      bad,
      isEmpty,
      reason: '这些任务会扣道具但没声明 spends：\n${bad.join('\n')}\n'
          '加 `spends: SpendSpec.none()/table()/runtime()`，并在 spend.json 补行。',
    );
  });

  test('声明成 table 的任务，路由必须在表里有行（防空声明）', () {
    final bad = <String>[];
    for (final info in allTaskInfos()) {
      if (info.spends?.kind != SpendKind.table) continue;
      final hasRow = info.routes.any((r) => catalog.ruleOf(r) != null);
      if (!hasRow) bad.add(info.type);
    }
    expect(bad, isEmpty,
        reason: '这些任务声明了 table，但 routes 在 spend.json 里查不到：\n'
            '${bad.join('\n')}');
  });

  test('声明成 none 的任务不该发"会扣道具"的路由', () {
    final bad = <String>[];
    for (final info in allTaskInfos()) {
      if (info.spends?.kind != SpendKind.none) continue;
      final hit = info.routes.where(consuming.containsKey);
      if (hit.isNotEmpty) bad.add('${info.type} → ${hit.join('、')}');
    }
    expect(bad, isEmpty, reason: '声明"不花道具"却发扣道具路由：${bad.join('、')}');
  });
}
