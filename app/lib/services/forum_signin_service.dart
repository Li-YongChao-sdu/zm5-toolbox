/// 论坛群组签到的「当日记录**只读刷新**」——服务层**真实现**。
///
/// 语义（P0）：**只读查询**（`POST`，`sign=0`）查「今天签没签」，按当日缓存；
/// 查到已签才写本机当日记录（`services/forum_signin_record.dart`；类型
/// 见 `domain/forum_signin.dart`），**不触发签到、不代替用户动作**。
///
/// 端点常量 / 回包解析（[SigninOutcome] / [parseSignin]）是**纯函数**，在
/// `domain/forum_signin.dart`；任务玩法在 `tasks/forum_signin.dart`。UI 经本文件
/// 取只读刷新入口，不必直接 import `tasks/`。
library;

import '../auth/http_session.dart';
import '../domain/forum_signin.dart';

/// **只读**查「今日签到状态」（不触发签到、不代替用户动作）。
///
/// 必须走官方读法：`POST` + `sign=0`（官方 `sign.js` 的 `forumsSign(tagid, false)`；
/// 只有 `sign=1` 才是签到）。**不能改成 GET**：实测（2026-10-20，三个账号 + 刚签完
/// 的账号）`GET` 同一路径只会回「全零」状态 —— `totalDays=0`、`continueDay=0`、
/// 日历今天格恒为 `t_unsign`，哪怕今天已经签过；`sign=0` 的 POST 才回真实状态，
/// 且不会改服务端状态（连续两次读，`totalDays/continueDay` 不变）。凭账号
/// `webCookies` 鉴权；失败 / 认不出 → null（不猜）。
///
/// [url] 仅供单测指向本地假服务端，生产用默认值。
Future<SigninOutcome?> readForumSignin(
  Map<String, String> webCookies, {
  String url = kForumSigninUrl,
}) async {
  if (webCookies.isEmpty) return null;
  final s = HttpSession();
  webCookies.forEach(s.setCookie);
  try {
    final r = await s.post(
      url,
      body: 'sign=0&tagid=$kForumSigninTagid&_AJAX_=1',
      headers: const <String, String>{
        'Content-Type': 'application/x-www-form-urlencoded',
      },
    );
    if (!r.ok) return null;
    return parseSignin(r.body);
  } on Object {
    return null;
  } finally {
    await s.close();
  }
}

/// 只读刷新当日签到记录：进日常页/账号页时 fire-and-forget 调一次 ——
/// 若「今天已签」就写进 [record]，状态芯片据此显示「已完成 · 连续 N 天」。
///
/// **只写本机、不代替用户动作**：[reader] 是**只读**查询（默认 [readForumSignin]）。
/// 当日已有正面记录 → 不再读（**按当日缓存**）；未签 / 认不出 → 不写（不猜）。
/// 返回是否新写了记录（UI 据此重建）。
Future<bool> refreshForumSigninRecord({
  required ForumSigninRecordBase record,
  required String accountId,
  required DateTime date,
  required Map<String, String> webCookies,
  Future<SigninOutcome?> Function(Map<String, String> webCookies)? reader,
}) async {
  final existing = record.on(accountId, date);
  if (existing != null && existing.signed) return false; // 当日已记 → 不再读
  if (webCookies.isEmpty) return false;
  final o = await (reader ?? readForumSignin)(webCookies);
  if (o == null || o.todaySigned != true) return false; // 认不出 / 未签 → 不写
  await record.mark(
    accountId: accountId,
    date: date,
    continueDay: o.continueDay,
    totalDays: o.totalDays,
  );
  return true;
}
