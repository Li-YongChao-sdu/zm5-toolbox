/// 「获得了什么」的统一文案（**回包 → 中文名**，任务日志与背包页共用）。
///
/// 本文件原在 `tasks/gain_log.dart`；2026-11-12 下移到 `domain/` —— 背包页
/// 也要把「使用 / 一键入库」回包里的东西翻成人话，而 `ui/` 不许 import `tasks/`
/// （arch A7）。`tasks/gain_log.dart` 保留 re-export，任务调用零改动。
///
/// **认得的回包形状（官方查证）**：**只有 `give`**。
/// 官方是**全局**处理奖励的 —— `RequestProxy.updateSaveData`
/// （`models/proxys/RequestProxy.as:246`）见到回包带 `give` 就发 `CMD_GIVE_ITEM`，
/// `GiveItemCmd`（`controllers/item/GiveItemCmd.as:35-87`）逐项读
/// `{type, subType, count}`：`type=="coin"` 走货币、`ItemType.isSeven(type)`
/// 走背包（宠物 / 宠物蛋 / buff …）、其余类型各有分支。**所有领奖路由都吃这一套**。
///
/// 下面 [kGainKeys] 里除 `give` 外的几个键是**历史别名**（本仓自己造出来的形状，
/// 如刷图内部结果对象的 `rewardItems`），留着是为了不打断既有调用；
/// **新增键必须先在 `swf/decompiled/**` 找到官方字段名**，不许凭猜加。
/// 云梯的 `operate[].give` 走 [giveEntriesOf] 与顶层 `give` 合并（官方同样逐条发
/// `CMD_GIVE_ITEM`），不单列成键。
/// **故意不认** `drops` / `drop` / `reward`：那是"这一局会掉什么"或"哪些领过了"
/// 的清单（`GameOverView` / `E8998` / `WishPoolProxy`），**不是**这一笔到手的东西。
library;

import '../core/util.dart';
import 'mirror.dart' show giveEntriesOf, successBodyOf;

/// 「获得物」可能出现的键（**按优先级，只取第一个有货的**）。
const List<String> kGainKeys = <String>[
  'give', // ← 官方唯一字段（RequestProxy.updateSaveData / GiveItemCmd）
  'items', // 历史别名
  'rewardItems', // 历史别名（刷图内部结果对象）
  'gain', // 历史别名
  'rewards', // 历史别名
];

/// 币类/经验类的中文名（`type=coin` / `petAttr` 的 `subType`）。
///
/// 已查证的 `coin` 子类型来自 `GiveItemCmd.as:44-62`（`switch(_loc5_.subType)`）
/// 与本仓点券口径（`mirror.dart` 的 `coin/ticket`）；**没查到的退回原名**（不编）。
String _coinName(String type, String subType) => switch (subType) {
      'exp' => '经验',
      'spirit' => '灵魂',
      'ticket' => '点券',
      'petEXP' => '宠物经验',
      'chapterRoleEXP' => '章节经验',
      'fuIntegral' => '符能',
      'dailyTaskExp' => '日常任务经验',
      'growthExp' => '成长值',
      _ => subType.isEmpty ? type : subType,
    };

/// 把"获得物"汇总成一句人话（没有可展示的就返回 null）。
///
/// [gained] 的键 = `type|subType`，值 = 数量。
///
/// **限长**（用户 2026-10-31「日志要精简」）：一次刷图能掉 30+ 种材料，全列出来
/// 一行上百字，真正的信息被淹掉。所以道具**按数量降序最多列 [maxItems] 项**，
/// 其余折成「等 N 种」；币/经验类（灵魂、经验、宠物经验）**永远全列**——那是用户
/// 最关心的收益。
String? formatGains(
  Map<String, int> gained, {
  String? Function(String id)? itemName,
  int maxItems = 4,
}) {
  if (gained.isEmpty) return null;
  final items = <(String, int)>[];
  // 道具先列（更具体），币/经验类合并成 `+N`
  final coins = <String, int>{};
  for (final e in gained.entries) {
    final i = e.key.indexOf('|');
    final type = i < 0 ? e.key : e.key.substring(0, i);
    final sub = i < 0 ? '' : e.key.substring(i + 1);
    if (type == 'coin' || type == 'petAttr' || type == 'exp') {
      // 先查内置映射（已查证的常见币种：exp / spirit / ticket …）；查不到的
      // （如 `arenaMoney` / `dailyTaskMoney`）退回 [itemName] —— 生产里它经
      // `rewardItemName` 带 `ObjectType` 表（官方 `getNameByCoinType` 同源），
      // 别再往用户眼前打裸英文 id。
      var name = _coinName(type, sub);
      if (name == sub) name = itemName?.call(sub) ?? sub;
      coins[name] = (coins[name] ?? 0) + e.value;
    } else {
      items.add((itemName?.call(sub) ?? sub, e.value));
    }
  }
  final out = <String>[
    ..._itemParts(items, maxItems),
    for (final e in coins.entries) '${e.key}+${e.value}',
  ];
  return out.isEmpty ? null : out.join('、');
}

/// 一组「id → 数量」→ 人话（名字查不到就原样打 id）；空 → null。
///
/// 一键同步回包的 `moved: [{id, count}]` 就是这种形状（仓库里搬了几种、各几个）。
String? formatIdCounts(
  Map<String, int> counts, {
  String? Function(String id)? itemName,
  int maxItems = 4,
}) {
  if (counts.isEmpty) return null;
  final out = _itemParts(<(String, int)>[
    for (final e in counts.entries) (itemName?.call(e.key) ?? e.key, e.value),
  ], maxItems);
  return out.isEmpty ? null : out.join('、');
}

/// 道具清单的公共排版：按数量降序最多 [maxItems] 项，其余折成「等 N 种」。
List<String> _itemParts(List<(String, int)> items, int maxItems) {
  // 数量多的在前（用户先看大件）；同数量保持原顺序（稳定排序）。
  final sorted = <(String, int)>[...items]
    ..sort((a, b) => b.$2.compareTo(a.$2));
  final out = <String>[];
  if (sorted.length > maxItems && maxItems > 0) {
    for (final it in sorted.take(maxItems)) {
      out.add('${it.$1}×${it.$2}');
    }
    out.add('等 ${sorted.length} 种');
  } else {
    for (final it in sorted) {
      out.add('${it.$1}×${it.$2}');
    }
  }
  return out;
}

/// 从回包里挖出"获得了什么"（`type|subType` → 数量）；挖不到返回**空表**
/// （**保守**：形状不像就不说）。同一回包只取 [kGainKeys] 里**第一个**有货的键。
Map<String, int> gainsOfResponseEntries(Object? resp) {
  if (resp is! Map) return const <String, int>{};
  // `give` 与 `operate[].give`（云梯落点奖励）是同一条入账路，合成一份；
  // 都没有才退到历史别名。
  final candidates = <Object?>[
    giveEntriesOf(resp),
    for (final k in kGainKeys)
      if (k != 'give') resp[k],
  ];
  for (final v in candidates) {
    if (v is! List || v.isEmpty) continue;
    final gained = <String, int>{};
    for (final e in v) {
      final g = _entryOf(e);
      if (g != null) {
        gained[g.$1] = (gained[g.$1] ?? 0) + g.$2;
      }
    }
    if (gained.isNotEmpty) return gained;
  }
  return const <String, int>{};
}

/// 这条**发奖类**回包到底回没回奖励（`give` / `items` … 有货就算）。
///
/// 与 [gainsOfResponseEntries] 的区别：那个要逐项解析成「什么×几个」（解析不出就不算），
/// 这里只问「有没有」—— 领取任务的判据是**有没有回奖**，不是回奖能不能翻译成中文名。
/// 典型：周末在线首档只发 buff（`give:[{type:"buff"}]`），解析不出道具名，但它确实回奖了。
///
/// **只给发奖路由用**（`commitQuest` / `getCollectReward` / `getHolidayWelfare` …）；
/// 签到、改配置这类回包本来就没有 `give`，拿它判会把成功当失败。
bool responseGaveReward(Object? resp) {
  final m = successBodyOf(resp);
  if (m == null) return false;
  if (giveEntriesOf(m).isNotEmpty) return true;
  for (final k in kGainKeys) {
    if (k == 'give') continue;
    final v = m[k];
    if (v is List && v.isNotEmpty) return true;
  }
  return false;
}

/// 从回包里挖出"获得了什么"→ 文案；挖不到返回 null（**保守**：形状不像就不说）。
String? gainsOfResponse(
  Object? resp, {
  String? Function(String id)? itemName,
}) =>
    formatGains(gainsOfResponseEntries(resp), itemName: itemName);

/// 一条获得物 → `('type|subType', count)`；形状不像返回 null。
(String, int)? _entryOf(Object? e) {
  if (e is! Map) return null;
  final count = asInt(e['count'], orElse: 0);
  if (count <= 0) return null;
  final type = '${e['type'] ?? ''}';
  final sub = '${e['subType'] ?? e['itemId'] ?? ''}';
  if (sub.isEmpty) return null;
  return ('${type.isEmpty ? 'item' : type}|$sub', count);
}
