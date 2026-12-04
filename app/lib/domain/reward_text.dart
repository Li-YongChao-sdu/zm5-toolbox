/// 奖励配置行 → 显示用「奖励内容」（**三处详情共用的唯一解析**，P3）。
///
/// 本文件原在 `tasks/reward_text.dart`；2026-10-16 下移到 `domain/` —— 它是**纯展示函数**
/// （不读 IO、不依赖任务实现），被 `services/`（`run_service.dart`）与 UI 共用，
/// 按 DEV.md §3.1 放到最底层更合适。`tasks/reward_text.dart` 保留 re-export，
/// 让尚未迁移的调用方零改动。
///
/// 官方 `GiveItemCmd.as:35-87` 认的奖励形状都是 `{type, subType, count}`：
/// `Reward` 表（键 = `rewardId`，如龙宫任务的 `10862`、在线奖励的 `12002`）
/// 与 `LivenessReward` 行**都是这个形状**。本文件把它展开成给人看的
/// 「道具名×N、秋枫积分+5」。**纯展示、不参与发包**。
///
/// 字段可能是「分号分组、逗号并列」的串，逐组展开，例：
/// `type:"item;coin"`, `subType:"101026001,101051001;holidayMoney"`,
/// `count:"10,1;5"`。
///
/// 名字来源（**一律不编**）：
/// * 道具 —— [itemName]（`PropsCatalog`）优先，其次 `Prop` 表行的 `name`；
/// * buff —— `BuffScene` 表行的 `name`（官方 buff 奖励的 subType 就是它的 id）；
/// * 币 —— `ObjectType` 表 `type=="coin"` 行的 `describe`；
/// * 都认不出 → **退回 id 原样**（不自己起名）。
///
/// 解析不出任何一项（缺表 / 缺行 / 形状不对）→ 返回 null。
library;

import '../core/util.dart';

/// 一条奖励配置行 → 给用户看的「奖励内容」；解析不出 → null（不编）。
String? rewardText(
  Object? row, {
  String? Function(String id)? itemName,
  Object? Function(String table)? tables,
}) {
  if (row is! Map) return null;
  final type = '${row['type'] ?? ''}';
  final subType = '${row['subType'] ?? ''}';
  final count = '${row['count'] ?? ''}';
  if (subType.trim().isEmpty || subType == 'null') return null;

  final types = type.split(';');
  final subs = subType.split(';');
  final counts = count.split(';');

  final out = <String>[];
  for (var i = 0; i < subs.length; i++) {
    final gtype = _at(types, i).trim();
    final subParts = subs[i].split(',');
    final cntParts = _partsAt(counts, i);
    for (var j = 0; j < subParts.length; j++) {
      final sub = subParts[j].trim();
      if (sub.isEmpty || sub == 'null') continue;
      final c = asInt(
        j < cntParts.length ? cntParts[j] : (cntParts.isEmpty ? '' : cntParts.last),
        orElse: 1,
      );
      if (c <= 0) continue;
      if (gtype == 'coin') {
        // 币类用 `+N`（与 `gain_log.dart` 的口径一致），名字取自 `ObjectType`。
        out.add('${_coinName(tables, sub)}+$c');
      } else {
        final name = itemName?.call(sub) ??
            _rowName(tables?.call(gtype == 'buff' ? 'BuffScene' : 'Prop'), sub) ??
            sub;
        out.add('$name×$c');
      }
    }
  }
  return out.isEmpty ? null : out.join('、');
}

/// 通过 `Reward` 表的 `rewardId` 取奖励行再 [rewardText]。
///
/// 缺 `Reward` 表 / 缺该 id 行 → null（**不编**：调用方保留原有文案、不显示奖励）。
String? rewardTextById(
  Object? rewardTable,
  Object? rewardId, {
  String? Function(String id)? itemName,
  Object? Function(String table)? tables,
}) {
  if (rewardTable is! Map || rewardId == null) return null;
  final row = rewardTable['$rewardId'];
  if (row is! Map) return null;
  return rewardText(row, itemName: itemName, tables: tables);
}

/// 第 [i] 组（越界取最后一组；空 = 空串）。
String _at(List<String> groups, int i) =>
    groups.isEmpty ? '' : groups[i < groups.length ? i : groups.length - 1];

/// 第 [i] 组里的逗号并列项（去掉空白）。
List<String> _partsAt(List<String> groups, int i) {
  final g = _at(groups, i);
  return g.split(',').map((e) => e.trim()).toList();
}

/// 配置表里某 id 行的 `name`（`Prop` / `BuffScene`）；查不到 → null。
String? _rowName(Object? table, String id) {
  if (table is! Map) return null;
  final row = table[id];
  if (row is! Map) return null;
  final n = '${row['name'] ?? ''}';
  return (n.isEmpty || n == 'null') ? null : n;
}

/// 奖励 / 获得物的**显示名**（id → 中文名）：`Prop` 表行 `name` 优先，其次
/// `BuffScene` 表行 `name`（buff 奖励的 `subType` 就是它的 id，如 `101021`）。
/// 都查不到 → null（调用方退回 id 原样，**不编**）。
///
/// 用途 = `TaskContext.itemName` / `DailyContext.itemName` 的**收口实现**：
/// 领奖回包 `give` 的末项常是 `type=="buff"`（在线奖励），日志**不能打裸 id**
/// （用户第 6 项：`101021×1` 要显示成「名字×1」）。
String? rewardItemName(
  String id, {
  required Object? Function(String table)? tables,
  String? Function(String id)? propName,
}) {
  final n = propName?.call(id);
  if (n != null && n.isNotEmpty) return n;
  return _rowName(tables?.call('Prop'), id) ??
      _rowName(tables?.call('BuffScene'), id) ??
      // 币类 subType（`give` 里 `type=="coin"` 项）：名字在 `ObjectType` 表
      // （官方 `ItemVoManager.getNameByCoinType` 同源）—— 如 `arenaMoney` → 擂台币，
      // 免得「获得」文案里打裸英文 id。
      _coinDescribeOrNull(tables, id);
}

/// 币类 subType 的中文名（`ObjectType` 表 `type=="coin"` 行的 `describe`）；
/// 查不到 → 原样返回 subType（不编）。
String _coinName(Object? Function(String table)? tables, String sub) =>
    _coinDescribeOrNull(tables, sub) ?? sub;

/// 币类 subType 的中文名；查不到 → null（供 [rewardItemName] 复用）。
String? _coinDescribeOrNull(Object? Function(String table)? tables, String sub) {
  final t = tables?.call('ObjectType');
  if (t is Map) {
    for (final v in t.values) {
      if (v is Map && '${v['type']}' == 'coin' && '${v['subType']}' == sub) {
        final d = '${v['describe'] ?? ''}';
        if (d.isNotEmpty && d != 'null') return d;
      }
    }
  }
  return null;
}
