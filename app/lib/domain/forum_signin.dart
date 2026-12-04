/// 论坛群组签到的**当日状态** + **回包解析** —— 纯类型 / 纯函数（无 IO，DEV.md §3.1）。
///
/// 这里含：当日记录类型 / 接口（[ForumSigninDay] / [ForumSigninRecordBase]）、
/// 签到回包的纯解析（[SigninOutcome] / [parseSignin] / [todaySignedIn]）与端点常量。
/// **读网页 / 写记录的 IO** 在 `services/`（`forum_signin_record.dart`、
/// `forum_signin_service.dart`）。**P0**：解析无网络、无副作用，可单测。
///
/// 为什么放 `domain/`（2026-10-15 架构审计）：它被 **tasks/**（`daily_task.dart`、
/// `task.dart`、`forum_signin.dart`）与 **engine/**（`pipeline.dart`）读，
/// 而**读写本机 JSON 文件**的实现必须留在 `services/`（`forum_signin_record.dart`，
/// 那里 `implements` [ForumSigninRecordBase] 并 re-export 本文件）。
///
/// 起因（用户拍板**方案 B**）：今天签到后，芯片要在**没重跑任务**时也能显示
/// 「已完成 · 连续 N 天」。所以把最近一次签到结果**按当日记下来**（本机落盘）。
/// **P0**：不额外读服务端 —— 记录只在**本任务真跑成功**时写入，没有任何
/// 「为读状态而多发的网页请求」。
library;

import 'dart:async';
import 'dart:convert';

import '../core/util.dart';

/// 某账号某一天的签到记录。
class ForumSigninDay {
  const ForumSigninDay({
    required this.signed,
    this.continueDay = 0,
    this.totalDays = 0,
  });

  /// 今天是否已签。
  final bool signed;

  /// 连续签到天数（`result.userGrade.continueDay`）。
  final int continueDay;

  /// 本月累计天数（`result.totalDays`）。
  final int totalDays;
}

/// 当日签到记录的**只读 + 记录**接口（生产 = 本机 JSON 落盘）。
abstract class ForumSigninRecordBase {
  /// 记录变化流；默认没有变化（单测 / 空实现可直接用）。
  ///
  /// UI 的 `DailyContext` 会直接读这条记录，所以记录变化必须能触发同一个
  /// 状态版本号，否则会出现「任务已执行，但页面仍显示可执行」。
  Stream<void> get changes => Stream<void>.empty();

  /// 这个账号在 [date]（取年月日）当天的记录；没有 → null。
  ForumSigninDay? on(String accountId, DateTime date);

  /// 记一次「今天已签」（任务跑成功时调用）。
  Future<void> mark({
    required String accountId,
    required DateTime date,
    required int continueDay,
    required int totalDays,
  });
}

/// 4399 论坛「上古天帝篇」群组签到（tagid=83193）的端点。
///
/// 均 `application/x-www-form-urlencoded`（已真跑验证）：
///  * 签到：`POST` [kForumSigninUrl] body `sign=1&tagid=83193&_AJAX_=1`。
///  * 加入群组（未成员才需要）：`POST` [kForumJoinUrl] body `tagid=83193&_AJAX_=1`。
///  * 只读查状态：`POST` `kForumSigninUrl` body `sign=0&tagid=83193&_AJAX_=1`
///    —— 官方 `sign.js` 的 `forumsSign(tagid, false)` 就是这个读法，只渲染状态、
///    不签到（见 `services/forum_signin_service.dart`）。
///    **不能改成 GET**：实测 GET 恒回全零状态（今天格恒 `t_unsign`）。
const String kForumSigninUrl = 'https://my.4399.com/forums/grade-signIn';
const String kForumJoinUrl = 'https://my.4399.com/forums/operate-joinMtag';
const int kForumSigninTagid = 83193;

/// grade-signIn 回包的纯解析结果（无网络、无副作用，可单测）。
class SigninOutcome {
  /// `code==100`。
  final bool codeOk;

  /// 网页登录态丢失（回包是登录墙 HTML，或 msg 提示登录）。
  final bool loggedOut;

  /// 服务端 msg。
  final String msg;

  /// 日历今天格：true=已签 `t_signed`，false=未签 `t_unsign`，null=认不出今天格。
  final bool? todaySigned;

  /// 连续签到天数（`result.userGrade.continueDay`）。
  final int continueDay;

  /// 本月累计天数（`result.totalDays`）。
  final int totalDays;

  const SigninOutcome({
    required this.codeOk,
    required this.loggedOut,
    required this.msg,
    required this.todaySigned,
    required this.continueDay,
    required this.totalDays,
  });
}

/// 解析 grade-signIn 回包字符串。非 JSON（登录墙 HTML）一律按登录态丢失。
SigninOutcome parseSignin(String raw) {
  Object? d;
  try {
    d = jsonDecode(raw);
  } on Object {
    return const SigninOutcome(
        codeOk: false, loggedOut: true, msg: '', todaySigned: null,
        continueDay: 0, totalDays: 0);
  }
  if (d is! Map) {
    return const SigninOutcome(
        codeOk: false, loggedOut: true, msg: '', todaySigned: null,
        continueDay: 0, totalDays: 0);
  }
  final msg = (d['msg'] ?? '').toString();
  // 宽容读（与游戏回包同一口径；官方 JS 也是宽松比较 `code == 100`）。
  final code = asInt(d['code'], orElse: -1);
  if (code != 100) {
    return SigninOutcome(
      codeOk: false,
      loggedOut: msg.contains('登录') || msg.contains('登陆'),
      msg: msg,
      todaySigned: null,
      continueDay: 0,
      totalDays: 0,
    );
  }

  var continueDay = 0;
  var totalDays = 0;
  String? calendarHtml;
  if (d['result'] is Map) {
    final r = d['result'] as Map;
    if (r['userGrade'] is Map && (r['userGrade'] as Map)['continueDay'] is num) {
      continueDay = ((r['userGrade'] as Map)['continueDay'] as num).toInt();
    }
    if (r['totalDays'] is num) totalDays = (r['totalDays'] as num).toInt();
    if (r['calendarHtml'] is String) calendarHtml = r['calendarHtml'] as String;
  }
  return SigninOutcome(
    codeOk: true,
    loggedOut: false,
    msg: msg,
    todaySigned: calendarHtml == null ? null : todaySignedIn(calendarHtml),
    continueDay: continueDay,
    totalDays: totalDays,
  );
}

/// 日历 HTML 里今天那格是否已签：class 同时带 `t_today` 与 `t_signed`（true）/
/// `t_unsign`（false）；认不出今天格返回 null。
bool? todaySignedIn(String calendarHtml) {
  final i = calendarHtml.indexOf('t_today');
  if (i < 0) return null;
  // 从 t_today 往后扫到该 class 属性结束（下一个引号 / 标签右尖括号）。
  var end = -1;
  for (final ch in <String>['"', "'", '>']) {
    final q = calendarHtml.indexOf(ch, i + 1);
    if (q >= 0 && (end < 0 || q < end)) end = q;
  }
  final window =
      end < 0 ? calendarHtml.substring(i) : calendarHtml.substring(i, end);
  if (window.contains('t_signed')) return true;
  if (window.contains('t_unsign')) return false;
  return null;
}
