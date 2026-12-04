import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/forum_signin.dart';
import 'package:zm5/services/forum_signin_record.dart';
import 'package:zm5/services/forum_signin_service.dart';
import 'package:zm5/tasks/forum_signin.dart';
import 'package:zm5/tasks/task.dart';

/// 4399 论坛群组签到：grade-signIn → 看 calendarHtml 今天格；
/// t_unsign（未成员静默忽略）→ joinMtag → 再签一次。单测不联网，webPost 注入假队列。
void main() {
  String signResp(
      {required bool signed, int continueDay = 0, int totalDays = 0}) {
    final cal = signed
        ? "<td class='t_day t_today t_signed'>14</td>"
        : "<td class='t_day t_today t_unsign'>14</td>";
    return '{"code":100,"result":{"result":"success",'
        '"userGrade":{"continueDay":$continueDay},"totalDays":$totalDays,'
        '"calendarHtml":"$cal"}}';
  }

  Future<(TaskResult, List<(String, Map<String, String>)>)> run(
    List<String> queue,
  ) async {
    final calls = <(String, Map<String, String>)>[];
    final idx = [0];
    final ctx = TaskContext(
      onRequest: (route, body) async => throw StateError('论坛签到不发游戏路由'),
      log: Logger()..minLevel = LogLevel.error,
      webPost: (url, form) async {
        calls.add((url, form));
        return queue[idx[0]++];
      },
    );
    return (await ForumSigninTask().run(ctx), calls);
  }

  test('已成员且已签：只发一次签到、不加入，结果 ok', () async {
    final (res, calls) = await run([
      signResp(signed: true, continueDay: 5, totalDays: 12),
    ]);
    expect(res.ok, isTrue, reason: res.message);
    expect(calls, hasLength(1));
    expect(calls.single.$1, 'https://my.4399.com/forums/grade-signIn');
    expect(calls.single.$2['sign'], '1');
    expect(calls.single.$2['tagid'], '83193');
    expect(res.message, contains('连续 5 天'));
  });

  test('未成员：首签 t_unsign → join → 再签 t_signed，断言三条请求', () async {
    final (res, calls) = await run([
      signResp(signed: false, continueDay: 0, totalDays: 0),
      '{"code":100,"result":{"result":"success"}}',
      signResp(signed: true, continueDay: 1, totalDays: 1),
    ]);
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.map((c) => c.$1).toList(), <String>[
      'https://my.4399.com/forums/grade-signIn',
      'https://my.4399.com/forums/operate-joinMtag',
      'https://my.4399.com/forums/grade-signIn',
    ]);
    expect(calls[1].$2['tagid'], '83193');
    expect(res.message, contains('已加入群组并签到'));
  });

  test('未登录/登录态失效：fail 且不发加入', () async {
    final (res, calls) = await run(['<html>请先登录4399账号</html>']);
    expect(res.ok, isFalse);
    expect(res.message, contains('网页登录态失效'));
    expect(calls, hasLength(1), reason: '绝不发加入路由');
  });

  test('加入后仍 t_unsign：fail 如实', () async {
    final (res, calls) = await run([
      signResp(signed: false),
      '{"code":100,"result":{"result":"success"}}',
      signResp(signed: false),
    ]);
    expect(res.ok, isFalse);
    expect(calls, hasLength(3));
  });

  test('日历纯函数：t_signed / t_unsign 判定正确', () {
    expect(todaySignedIn('<td class="t_today t_signed">14</td>'), isTrue);
    expect(todaySignedIn('<td class="t_today t_unsign">14</td>'), isFalse);
    expect(todaySignedIn('<td class="t_day">14</td>'), isNull);
  });

  // ---------------------------------------------------------------- 以下为新增

  test('详情带本月累计天数（用户要看「签到情况」）', () async {
    final (res, _) = await run([
      signResp(signed: true, continueDay: 6, totalDays: 14),
    ]);
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('本月累计 14 天'));
  });

  test('回包 code=100 但没有日历 → 不谎报成功，也不去加入群组', () async {
    final (res, calls) = await run([
      '{"code":100,"result":{"result":"success"}}',
    ]);
    expect(res.ok, isFalse);
    expect(res.message, contains('没带签到日历'));
    expect(calls, hasLength(1), reason: '认不出就不该自作主张去加入群组');
  });

  test('服务端明确报错：如实带出 msg', () async {
    final (res, calls) = await run([
      '{"code":150,"msg":"签到活动暂未开放"}',
    ]);
    expect(res.ok, isFalse);
    expect(res.message, contains('签到活动暂未开放'));
    expect(calls, hasLength(1));
  });

  test('网页请求抛异常 → 友好失败，不向上冒泡', () async {
    final ctx = TaskContext(
      onRequest: (route, body) async => throw StateError('论坛签到不发游戏路由'),
      log: Logger()..minLevel = LogLevel.error,
      webPost: (url, form) async => throw const _NetDown(),
    );
    final res = await ForumSigninTask().run(ctx);
    expect(res.ok, isFalse);
    expect(res.message, contains('连不上'));
  });

  test('parseSignin：code=100 无日历 → todaySigned 为 null（不是已签也不是未签）', () {
    final o = parseSignin('{"code":100,"result":{"result":"success"}}');
    expect(o.codeOk, isTrue);
    expect(o.todaySigned, isNull);
    expect(o.continueDay, 0);
  });

  test('parseSignin：非 JSON / 非对象 = 登录态失效', () {
    expect(parseSignin('not json').loggedOut, isTrue);
    expect(parseSignin('[1,2]').loggedOut, isTrue);
    expect(parseSignin('{"code":151,"msg":"请先登录"}').loggedOut, isTrue);
  });

  // ------------------------------------------- 只读查状态并写当日记录（方案 B）

  group('refreshForumSigninRecord（只读查一次 → 若已签写当日记录）', () {
    final now = DateTime(2026, 10, 14, 12);
    SigninOutcome outcome(bool? signed, {int cont = 6, int total = 14}) =>
        SigninOutcome(
          codeOk: true,
          loggedOut: false,
          msg: '',
          todaySigned: signed,
          continueDay: cont,
          totalDays: total,
        );

    test('无网页登录态（webCookies 空）→ 不读、不写', () async {
      var called = false;
      final rec = ForumSigninRecord();
      final wrote = await refreshForumSigninRecord(
        record: rec,
        accountId: 'acc1',
        date: now,
        webCookies: const <String, String>{},
        reader: (_) async {
          called = true;
          return outcome(true);
        },
      );
      expect(wrote, isFalse);
      expect(called, isFalse, reason: '没有 cookie 就不该发请求');
      expect(rec.on('acc1', now), isNull);
    });

    test('查到今天已签 → 写当日记录（连续 N 天 / 本月累计），返回 true', () async {
      final rec = ForumSigninRecord();
      final wrote = await refreshForumSigninRecord(
        record: rec,
        accountId: 'acc1',
        date: now,
        webCookies: const <String, String>{'Pauth': 'x'},
        reader: (_) async => outcome(true, cont: 6, total: 14),
      );
      expect(wrote, isTrue);
      final d = rec.on('acc1', now)!;
      expect(d.signed, isTrue);
      expect(d.continueDay, 6);
      expect(d.totalDays, 14);
    });

    test('查到未签 / 认不出（null）→ 不写（不猜）', () async {
      final rec = ForumSigninRecord();
      for (final o in <SigninOutcome?>[outcome(false), null]) {
        final wrote = await refreshForumSigninRecord(
          record: rec,
          accountId: 'acc1',
          date: now,
          webCookies: const <String, String>{'Pauth': 'x'},
          reader: (_) async => o,
        );
        expect(wrote, isFalse);
      }
      expect(rec.on('acc1', now), isNull);
    });

    test('当日已有正面记录 → 不再读（按当日缓存）', () async {
      final rec = ForumSigninRecord();
      await rec.mark(accountId: 'acc1', date: now, continueDay: 3, totalDays: 3);
      var called = false;
      final wrote = await refreshForumSigninRecord(
        record: rec,
        accountId: 'acc1',
        date: now,
        webCookies: const <String, String>{'Pauth': 'x'},
        reader: (_) async {
          called = true;
          return outcome(true);
        },
      );
      expect(wrote, isFalse);
      expect(called, isFalse, reason: '当天已记 → 省一次只读请求');
    });
  });
}

class _NetDown implements Exception {
  const _NetDown();
  @override
  String toString() => '连不上 4399';
}