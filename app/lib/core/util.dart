/// 基础工具。零业务、零 Flutter 依赖。
library;

int _seq = 0;

/// 生成一个单调、可读的短 id。
String genId([String prefix = '']) {
  _seq = (_seq + 1) & 0x7fffffff;
  final ms = DateTime.now().microsecondsSinceEpoch;
  return '$prefix${ms.toRadixString(36)}${_seq.toRadixString(36)}';
}

String two(int n) => n < 10 ? '0$n' : '$n';

/// 大数字压缩成「万」的英文缩写：`750000` → `75w`，`1102000` → `110.2w`。
///
/// 只用于**面向用户的短文案**（战力门槛等）；配置 / 计算仍用原始整数。
/// 不到 1 万不缩写（直接给原数），避免 `9999` 变 `0.9w` 反而难读。
String compactWan(int n) {
  if (n.abs() < 10000) return '$n';
  final w = n / 10000;
  final text =
      w == w.roundToDouble() ? w.toStringAsFixed(0) : w.toStringAsFixed(1);
  return '${text}w';
}

/// `22:41:33`
String clockOf(DateTime t) =>
    '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';

/// `2024-12-16`
String dateOf(DateTime t) => '${t.year}-${two(t.month)}-${two(t.day)}';

/// `2024-12-16 22:41:33`
String dateTimeOf(DateTime t) =>
    '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';

/// 服务器字段安全转 int：num 直取，数字串（含小数串）解析，其余回退 [orElse]。
///
/// 真实服务器会把 uid / 存档槽等数值字段下发成**字符串**，直接 `as num?`
/// 会抛 `type 'String' is not a subtype of type 'num?'`（线上事故，见
/// test/domain/auth_payload_test.dart）。
int asInt(Object? v, {int orElse = 0}) {
  if (v is num) return v.toInt();
  if (v is String) {
    return int.tryParse(v) ?? double.tryParse(v)?.toInt() ?? orElse;
  }
  return orElse;
}

/// 配置里的「无 / 不限」哨兵：真值是 `-1`。
///
/// 旧解析器把 U29 第 4 字节只取 7 位，`-1` 被导出成 `268435455`，
/// 其它负值也偏成 `268435xxx`；这些历史写法一并按「无」处理。
bool isNoLimit(Object? v) {
  final n = asInt(v);
  return n < 0 || (n >= 268435000 && n <= 268435456);
}

/// 服务器字段安全转 double（同 [asInt]，用于 `star_hpPercent` 这类小数配置）。
double asDouble(Object? v, {double orElse = 0}) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? orElse;
  return orElse;
}

/// 服务器字段安全转 bool：**宽容读**，对齐官方 AS3 的 `Boolean` 强制转换。
///
/// 为什么需要：同一类逻辑字段，服务端可能下发 `true` / `1` / `"1"` 三种形态
/// 里的任意一种（4399 那套会把数字下发成字符串，见 [asInt]）；官方把它赋给
/// `Boolean` 型变量时本就会转换 —— `SecondPasswordManager.as:28-40` 的
/// `havePwd = _loc2_.havePwd` 就是 `1` / `"1"` / `true` 都算真。
///
/// **线上事故**：`auth.user.secondPassword.havePwd` 真机下发的是**布尔 `true`**，
/// 早先用 `asInt(...) == 1` 会回退成 `0` → 「账号有二级密码」被误判成「没设置」
/// → 解锁按钮不出现、出售时也不带密码（实测结构见 `app/tool/probe_2ndpwd.dart`）。
///
/// 语义：`bool` 原样；`num` → `!= 0`；`String` 去掉首尾空白、转小写后，
/// 空串 / `0` / `false` / `null` → false，其余非空 → true；
/// 其它（null / List / Map …）→ false。
///
/// 同类窄版实现在 `battle/dungeon_route.dart` 的 `isMixedLevelOf`
/// （只认 `true` / 非零数字）；新代码一律走本函数，口径统一。
bool asBool(Object? v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    return s.isNotEmpty && s != '0' && s != 'false' && s != 'null';
  }
  return false;
}

/// 从响应里安全取一个键。
T? pick<T>(Object? body, String key) {
  if (body is Map && body.containsKey(key)) {
    final v = body[key];
    if (v is T) return v;
  }
  return null;
}

/// 解析 `Activity` 表的 `weekDay` 串（如 `"0;1;2;3;4;5;6"`）→ 开放星期集合
/// （**0=周日 … 6=周六**，与 `DateTime.weekday % 7` 同口径）。
///
/// **必须宽容**：资源表 / 服务端下发的串可能是空串、尾随 `;`、带空格或含非数字段，
/// 用 `int.parse` 会抛 `FormatException`，把整条任务的状态判定一起带崩
/// （2026-10-15 审计：`ActivityEntry.isActive` 与 `WeekendOnlyRule` 两处曾用 `int.parse`）。
/// 认不出的段一律跳过；整串都认不出 → **空集合**（调用方各自决定「空 = 不开放 / 不拦」）。
///
/// 放在 `core/`：三个调用方（`services/function_open_catalog.dart` 与
/// `tasks/service/` 的两条规则）跨层共用，**口径必须只有一处**。
Set<int> parseWeekDays(String raw) {
  final out = <int>{};
  for (final part in raw.split(';')) {
    final v = int.tryParse(part.trim());
    if (v != null) out.add(v);
  }
  return out;
}

/// 回包里的 `code`（**宽容读**：服务端把数字下发成字符串也认）。
///
/// 依据（官方源码）：官方判 `code` 用的是 AS3 的**宽松相等** ——
/// `controllers/RequestServerCmd.as:82-91` 的 `param1.code == 501` / `!= 200`、
/// `org/idream/pomelo/Pomelo.as:212` 的 `_loc2_.code == 200`。AS3 的 `==`
/// 在 (String, Number) 之间会把字符串转成数字（`"200" == 200` 为真），
/// 所以**官方天然容忍「数字下发成字符串」**。用 `v is int` 这种严格读法会把
/// `"200"` 判成失败 —— 与官方不等价（2026-10-15 审计发现）。
///
/// 拿不到 / 解析不出 → [orElse]。**任何调用方都别把 [orElse] 当成功**。
int codeOf(Object? resp, {int orElse = -1}) =>
    resp is Map ? asInt(resp['code'], orElse: orElse) : orElse;

/// 截断长文本，日志友好。
String clip(String s, [int max = 400]) =>
    s.length <= max ? s : '${s.substring(0, max)}…(${s.length})';

/// 「只有一行」的配置表 → 那一行（键是 `"1"` 或 `1`）。
///
/// **为什么需要它**：`Common` 表在配置包里是 `{"1": {...}}` —— 所有字段
/// （`sweepEnergyTicket` / `blackMarketActivityId` / `equipLevelSell`…）都写在
/// `"1"` 那一行里，**树顶只有这一个键**。直接 `common['字段名']` 取永远是 undefined，
/// 而 `undefined` 一旦被 `asInt` 兜成 0 / -1，就会静默改变行为。
///
/// 2026-10-31 审计发现：全仓 10 多处读 `Common` 都走 `common['1']`，
/// 只有黑市两处漏了（`black_market.dart` / `panel_facts.dart`）→
/// `blackMarketActivityId` 恒 -1、活动判定永远 false。
///
/// 表本身是平的（字段就在表顶，没有 `"1"` 行）也照样返回它 —— 两种形状都认，
/// 免得以后配置生成方式变了又要改一轮。
Map<Object?, Object?>? singleRowOf(Object? table) {
  if (table is! Map) return null;
  final one = table['1'] ?? table[1];
  if (one is Map) return one.cast<Object?, Object?>();
  return table.cast<Object?, Object?>();
}
