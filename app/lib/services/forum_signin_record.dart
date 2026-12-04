import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/forum_signin.dart';

/// 纯类型（`ForumSigninDay` / `ForumSigninRecordBase`）已迁到 `domain/forum_signin.dart`
/// （tasks/engine 只认 domain，不再反向依赖 services）。**re-export** 这**两个本记录
/// 相关的类型**，保持原有 `import '.../services/forum_signin_record.dart'` 的调用方不变；
/// 解析函数 / 端点常量（`parseSignin` 等）留在 domain，需要者直接 import domain。
export '../domain/forum_signin.dart' show ForumSigninDay, ForumSigninRecordBase;

/// 论坛群组签到的**当日状态记录**（本机 JSON 落盘，键 = `账号id|yyyy-MM-dd`）。
///
/// 起因（用户拍板**方案 B**）：今天签到后，芯片要在**没重跑任务**时也能显示
/// 「已完成 · 连续 N 天」。所以把最近一次签到结果**按当日记下来**，状态规则读它
/// （`tasks/service/rules/social.dart` 的 `ForumSigninRule`）。
///
/// **P0**：这里**不额外读服务端** —— 记录只在**本任务真跑成功**时写入（本机落盘），
/// 没有任何「为读状态而多发的网页请求」。所以不涉及 `docs/DEV.md` §0 的
/// 「凭空多读服务端」偏差登记。
///
/// [path] 为 null = 只在内存里记（单测用）；落盘失败不打断任务（当作没记）。
class ForumSigninRecord implements ForumSigninRecordBase {
  ForumSigninRecord({this.path});

  /// 落盘路径（数据目录下 `store/forum_signin.json`）；null = 不落盘。
  final String? path;

  final Map<String, ForumSigninDay> _days = <String, ForumSigninDay>{};
  bool _loaded = false;

  /// 状态变化通知：`mark` / `load` 写入后发一次。
  ///
  /// 日常页的 `stateRevision` 会监听它，避免「签到记录已写、页面仍可执行」。
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  /// 载入本机记录（幂等；文件不存在 / 坏掉 → 当作没有记录，**不猜**）。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final p = path;
    if (p == null) return;
    try {
      final f = File(p);
      if (!await f.exists()) return;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) return;
      for (final e in decoded.entries) {
        final v = e.value;
        if (v is! Map) continue;
        _days['${e.key}'] = ForumSigninDay(
          signed: v['signed'] == true,
          continueDay: _intOf(v['continueDay']),
          totalDays: _intOf(v['totalDays']),
        );
      }
      _changes.add(null);
    } on Object {
      // 记录坏掉不影响运行：当作没有记录（不猜）。
    }
  }

  /// 这个账号在 [date]（取年月日）当天的记录；没有 → null。
  @override
  ForumSigninDay? on(String accountId, DateTime date) => _days[_key(accountId, date)];

  /// 记一次「今天已签」（任务跑成功时调用），并落盘。
  @override
  Future<void> mark({
    required String accountId,
    required DateTime date,
    required int continueDay,
    required int totalDays,
  }) async {
    _days[_key(accountId, date)] = ForumSigninDay(
      signed: true,
      continueDay: continueDay,
      totalDays: totalDays,
    );
    await save();
    _changes.add(null);
  }

  /// 落盘（失败只忽略）。
  Future<void> save() async {
    final p = path;
    if (p == null) return;
    final out = <String, Object?>{
      for (final e in _days.entries)
        e.key: <String, Object?>{
          'signed': e.value.signed,
          'continueDay': e.value.continueDay,
          'totalDays': e.value.totalDays,
        },
    };
    try {
      final f = File(p);
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(out), flush: true);
    } on Object {
      // 落盘失败不打断任务。
    }
  }

  static String _key(String accountId, DateTime date) =>
      '$accountId|${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

int _intOf(Object? v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);
