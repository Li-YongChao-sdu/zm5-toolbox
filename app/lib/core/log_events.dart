/// 用户可见日志（info / warn / error）的**统一句式**（唯一出处；规则见
/// `docs/STYLE.md` §9）。
///
/// 用户 2026-10-20 反馈「很多日志内容不统一，需要基于日志类型统一文字描述」，
/// 并要求**行首对齐、状态标记后置、按执行层级加前缀**。这里把**句式**收口到一处：
/// 调用方只给「事实」（名称、结果、原因、前缀），其余（标记位置、括号、净化）都由这里统一给。
///
/// 三条形态约定（用户 2026-10-20 拍板）：
/// 1. **标记后置** —— `✅ / ❌ / ⏭ / ⚠ / ▶ / ■` 一律放在**行尾**，行首留给
///    「层级前缀 + 名称 · 结果」，这样所有行正文左对齐、一眼能扫列；
/// 2. **层级前缀**（[layerPrefix]）—— 单任务不加；账号方案级加 `[3/7]`；
///    总方案级在前面再叠 `账号[X]`；只挂在**结果行 / 跳过行**上
///    （瞬时进度行不加 —— 那行只报当前进度，跑完就消失）；
/// 3. **获得 / 消耗只报一次** —— 全部汇总在**结果行**；进度行不掺掉落。
///
/// 用户可见行的固定形状：
/// * 层框·开始 [planStartLine] → `{前缀}开始{名称}：{N} 个{单位} ▶`
/// * 层框·结束 [planDoneLine]  → `{前缀}{名称}结束：{汇总} ■`
/// * 任务结束 [taskDoneLine]   → `{前缀}{名称} · {结果} {✅/❌}`（结果里**不重复名称**）
/// * 任务跳过 [taskSkipLine]   → `{前缀}{名称} 跳过：{原因} ⏭`
/// * 全局起止 [runStartLine] / [runDoneLine]、告警 [alertLine]
///
/// 另外 [userText] 是**净化器**：由 `core/logger.dart` 在写 info/warn/error 时统一
/// 调用（debug 不净化 —— 那是给内部排查用的原始事实）。
library;

import 'util.dart' show clip;

// ---------------------------------------------------------------------------
// 登录 / 启动摘要（用户可见行只在这里拼，调用方只给事实）
// ---------------------------------------------------------------------------

/// 登录开始：`{账号}：正在登录`。
String loginStartLine(String label) => '$label：正在登录';

/// 登录结束（成功/失败都走这一条）。
///
/// 一次登录只打这一条 INFO；`方式` = 免密 / 隐身 / HTTP / 窗口 / 复用。
/// 验证码原文是**一次性**的，不是密码/token；用户要能在日志里看到。
String loginDoneLine({
  required String label,
  required bool ok,
  required String method,
  String? captchaCode,
  int captchaAttempts = 0,
  bool captchaAuto = true,
  String? role,
  int? slots,
  required int ms,
  String? error,
}) {
  final parts = <String>[
    ok ? '登录成功' : '登录失败',
    if (method.isNotEmpty) '方式=$method',
    if (captchaCode != null && captchaCode.isNotEmpty)
      '验证码=$captchaCode（${captchaAuto ? '自动' : '手动'}'
          '${captchaAttempts > 0 ? '，第$captchaAttempts张' : ''}'
          '${ok ? '' : '，未通过'}）',
    if (!ok && error != null && error.isNotEmpty) clip(error, 120),
    if (ok && role != null && role.isNotEmpty) '角色=$role',
    if (ok && slots != null && slots >= 0) '$slots 个存档',
    tookText(ms),
  ];
  return '$label：${parts.join(' · ')}';
}

/// 启动完成：`启动完成 · 4 个账号 · 568ms`。
///
/// **不带配置版本**：版本要联网确认（几百毫秒到几秒），等它就等于让启动行
/// 迟迟不出现。版本确定后由 [configLine] 单独报一条。
String startupDoneLine({required int accounts, required int ms}) =>
    '启动完成 · $accounts 个账号 · ${tookText(ms)}';

/// 配置版本确定后的一行（启动检查 / 手动检查共用）。
///
/// * 本来就最新 → `配置 V47.8（已是最新）`
/// * 刚下载了新版 → `配置 V47.5 → V47.8（已更新）`
/// * 检查失败（离线等） → `配置 V47.5（检查更新失败，用本地表）`
String configLine({
  required String version,
  String? from,
  bool failed = false,
}) {
  if (failed) return '配置 $version（检查更新失败，用本地表）';
  if (from != null && from.isNotEmpty && from != version) {
    return '配置 $from → $version（已更新）';
  }
  return '配置 $version（已是最新）';
}

// ---------------------------------------------------------------------------
// 净化
// ---------------------------------------------------------------------------

/// 传输层异常串（整串换掉，别把主机 / 端口 / errno 摊给用户）。
///
/// 只认**确实来自网络栈**的那几个异常名；`OS Error` 之类的通用尾巴不单独认，
/// 免得误伤别的错误文案。
final RegExp _transport = RegExp(
  r'(?:ConnectionClosed|SocketException|HandshakeException|HttpException'
  r'|TimeoutException)[^\n]*',
);

/// 裸路由名（`scene.copyHandler.finishSingleCopy`）及其后面的 `被拒：` / `：`。
final RegExp _routeWithSuffix = RegExp(r'scene(?:\.\w+)+ *(?:被拒|失败|异常)?[:：] *');

/// `scene.xxx → `（失败串常见的前缀）。
final RegExp _routeArrow = RegExp(r'scene(?:\.\w+)+ *→ *');

/// 兜底：裸剩的路由名。
final RegExp _routeBare = RegExp(r'scene(?:\.\w+)+');

String _networkFriendly(Match m) {
  final s = m.group(0)!;
  final timeout = s.contains('timeout') ||
      s.contains('timed out') ||
      s.contains('超时');
  return timeout ? '网络连接超时' : '网络连接中断';
}

/// 把 [s] 里**用户看不懂的内部说法**剥掉，只留人话：
/// * 传输层异常 → 「网络连接超时 / 网络连接中断」；
/// * 裸路由名（含 `被拒：` 后缀）→ 去掉；
/// * 顺手收拾因删除留下的多余空格 / 悬空标点。
///
/// **只给用户可见行用**（info/warn/error）。debug 保留原始串，方便排查。
String userText(String s) {
  if (s.isEmpty) return s;
  var out = s.replaceAllMapped(_transport, _networkFriendly);
  out = out.replaceAll(_routeWithSuffix, '');
  out = out.replaceAll(_routeArrow, '');
  out = out.replaceAll(_routeBare, '');
  out = out.replaceAll(RegExp(r'\s+'), ' ');
  out = out.replaceAll(RegExp(r'[:：]\s*[:：]'), '：');
  return out.trim();
}

/// 结束行里如果**又写了一遍任务名**，去掉它（引擎那行已经有名称了）。
///
/// 例：名称「刷图」、结果「刷图 1/1 轮」→「1/1 轮」。
String stripTitle(String name, String result) {
  if (name.isEmpty || result.isEmpty || !result.startsWith(name)) return result;
  final rest = result.substring(name.length);
  // 名称与正文之间通常是空格 / `·` / `：` / `-` 之一，一并去掉。
  final cleaned = rest.replaceFirst(RegExp(r'^ *[·：:—\-]? *'), '');
  return cleaned.isEmpty ? result : cleaned;
}

// ---------------------------------------------------------------------------
// 句式（**标记后置**：✅ ❌ ⏭ ⚠ ▶ ■ 一律在行尾；行首留给「前缀 + 名称 · 结果」）
// ---------------------------------------------------------------------------

/// **层级前缀**：只有**总方案级**才有 `账号[X]`；**账号方案级及以上**（非单任务）
/// 才有 `[3/7]`；两者用空格相连，末尾补一个空格。单任务（无账号、无步骤号）返回空串。
///
/// 例：`账号[test] [3/7] ` · `[3/7] ` · `''`。
String layerPrefix({String? account, int? step, int? total}) {
  final parts = <String>[
    if (account != null && account.isNotEmpty) '账号[$account]',
    if (step != null && total != null && total > 0) '[$step/$total]',
  ];
  return parts.isEmpty ? '' : '${parts.join(' ')} ';
}

/// 层框·开始：`{前缀}开始{名称}：{N} 个{单位} ▶`。
String planStartLine(String prefix, String name, int count,
        {String unit = '任务'}) =>
    '$prefix开始$name：$count 个$unit ▶';

/// 层框·结束：`{前缀}{名称}结束：{汇总} ■`。
String planDoneLine(String prefix, String name, String summary) =>
    '$prefix$name结束：$summary ■';

/// 全局框·开始：`开始一键日常：{N} 个账号存档 ▶`。
String runStartLine(int targets) => '开始一键日常：$targets 个账号存档 ▶';

/// 全局框·结束：`一键日常结束：{N} 个目标，{X} 个成功、{Y} 个有失败 ■`
/// （有失败时在括号里点名，`test1` 这种就是账号名）。
///
/// [stopped] = 用户中途停止 → 尾巴补「已停止，剩余 N 个未开始」（剩余按目标数算，
/// 不是按步数 —— 没轮到的账号/档一个都没跑）。
String runDoneLine(
  int targets,
  int okCount,
  int failCount, {
  List<String> failedLabels = const <String>[],
  bool stopped = false,
  int remaining = 0,
}) =>
    '一键日常结束：$targets 个目标，$okCount 个成功、$failCount 个有失败'
    '${failedLabels.isEmpty ? '' : '（失败：${failedLabels.join('、')}）'}'
    '${stopped ? '（已停止，剩余 $remaining 个未开始）' : ''} ■';

/// 任务结束：`{前缀}{名称} · {结果} {✅ / ❌}`（结果里**不重复名称**）。
///
/// [stopped] = 这一步是**被用户停止**收掉的 → 标记换成 `⏹`（不是失败，别用 ❌）。
String taskDoneLine(String prefix, String name, String message,
        {required bool ok, bool stopped = false}) =>
    '$prefix$name · ${stripTitle(name, message)} '
    '${stopped ? '⏹' : (ok ? '✅' : '❌')}';

/// 轮边界退出：`{前缀}{名称}：已停止，不再开始下一轮（已完成 1/2 轮） ⏹`。
///
/// 「一轮」由各任务自己定义（刷图一轮 = 一次进本；镇妖塔一轮 = 5 座塔跑完）——
/// 这里只负责句式，不解释规则。
String roundStopLine(String prefix, String label, {int done = 0, int? total}) =>
    '$prefix$label：已停止，不再开始下一轮'
    '${total == null || total <= 0 ? '' : '（已完成 $done/$total 轮）'} ⏹';

/// 普通关中途退出地图：`{前缀}{名称}：已停止，已退出地图（未结算） ⏹`。
String exitMapLine(String prefix, String label) =>
    '$prefix$label：已停止，已退出地图（未结算） ⏹';

/// 任务跳过：`{前缀}{名称} 跳过：{原因} ⏭`。
String taskSkipLine(String prefix, String name, String reason) =>
    '$prefix$name 跳过：$reason ⏭';

/// 告警：`{内容} ⚠`。
String alertLine(String message) => '$message ⚠';

// ---------------------------------------------------------------------------
// 尾巴（耗时 / 停止标记）
// ---------------------------------------------------------------------------

/// 耗时 → `842ms` / `13.8s` / `2m14s`。
///
/// 结果行尾巴专用：以前直接摊 `13835ms`，用户要自己换算，还和「（已停止）」
/// 挤成两组括号（用户 2026-10-31：日志不精简）。
String tookText(int ms) {
  if (ms < 1000) return '${ms}ms';
  if (ms < 60000) return '${(ms / 1000).toStringAsFixed(1)}s';
  final m = ms ~/ 60000;
  final s = (ms % 60000) ~/ 1000;
  return s == 0 ? '${m}m' : '${m}m${s}s';
}

/// 去掉结果句末尾的「（已停止）」。
///
/// 引擎的日志行会把「已停止」和耗时合成一组括号
/// （`（已停止 · 13.8s）`），结果句里那份要去掉，否则同一行说两遍。
String withoutStopTag(String s) =>
    s.endsWith('（已停止）') ? s.substring(0, s.length - 5).trimRight() : s;
