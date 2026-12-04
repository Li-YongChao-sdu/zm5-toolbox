import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/forum_signin.dart' show SigninOutcome;
import 'package:zm5/services/forum_signin_record.dart';
import 'package:zm5/services/forum_signin_service.dart';

/// `services/forum_signin_service.dart`：只读刷新当日签到记录（服务层真实现）。
///
/// 全程**不联网** —— 除「空 cookie 直接返回」外，一律注入假 `reader`。
void main() {
  final date = DateTime(2026, 10, 16);

  SigninOutcome outcome({bool? signed, int cont = 0, int total = 0}) =>
      SigninOutcome(
        codeOk: true,
        loggedOut: false,
        msg: '',
        todaySigned: signed,
        continueDay: cont,
        totalDays: total,
      );

  test('空 webCookies → 不读、不写，返回 false', () async {
    final rec = ForumSigninRecord();
    final wrote = await refreshForumSigninRecord(
      record: rec,
      accountId: 'a',
      date: date,
      webCookies: const <String, String>{},
    );
    expect(wrote, isFalse);
    expect(rec.on('a', date), isNull);
  });

  test('当日已记已签 → 直接 false（不再读，reader 不被调用）', () async {
    final rec = ForumSigninRecord();
    await rec.mark(accountId: 'a', date: date, continueDay: 3, totalDays: 3);
    var called = false;
    final wrote = await refreshForumSigninRecord(
      record: rec,
      accountId: 'a',
      date: date,
      webCookies: const <String, String>{'c': '1'},
      reader: (_) async {
        called = true;
        return outcome(signed: true, cont: 4);
      },
    );
    expect(wrote, isFalse);
    expect(called, isFalse);
  });

  test('只读查到「今天已签」→ 写当日记录并返回 true', () async {
    final rec = ForumSigninRecord();
    final wrote = await refreshForumSigninRecord(
      record: rec,
      accountId: 'a',
      date: date,
      webCookies: const <String, String>{'c': '1'},
      reader: (_) async => outcome(signed: true, cont: 5, total: 8),
    );
    expect(wrote, isTrue);
    final d = rec.on('a', date);
    expect(d, isNotNull);
    expect(d!.signed, isTrue);
    expect(d.continueDay, 5);
    expect(d.totalDays, 8);
  });

  test('记录写入会发出 changes，供统一状态版本号刷新 UI', () async {
    final rec = ForumSigninRecord();
    var changes = 0;
    final sub = rec.changes.listen((_) => changes++);
    await rec.mark(accountId: 'a', date: date, continueDay: 2, totalDays: 2);
    await pumpEventQueue();
    expect(changes, 1);
    await refreshForumSigninRecord(
      record: rec,
      accountId: 'a',
      date: date,
      webCookies: const <String, String>{'c': '1'},
      reader: (_) async => outcome(signed: true, cont: 2, total: 2),
    );
    // 已有当日已签记录时刷新不会再写，也不应再次通知。
    await pumpEventQueue();
    expect(changes, 1);
    await sub.cancel();
  });

  test('reader 返回 null / 未签 / 认不出今天格 → 不写（不猜）', () async {
    final rec = ForumSigninRecord();
    Future<bool> run(SigninOutcome? o) => refreshForumSigninRecord(
          record: rec,
          accountId: 'a',
          date: date,
          webCookies: const <String, String>{'c': '1'},
          reader: (_) async => o,
        );

    expect(await run(null), isFalse);
    expect(await run(outcome(signed: false)), isFalse);
    expect(await run(outcome(signed: null)), isFalse);
    expect(rec.on('a', date), isNull);
  });

  test('只读查询必须走 POST + sign=0 —— GET 服务端会回「全零」状态', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final methods = <String>[];
    final bodies = <String>[];
    server.listen((req) async {
      methods.add(req.method);
      bodies.add(await utf8.decoder.bind(req).join());
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        '{"code":100,"result":{"totalDays":6,"userGrade":{"continueDay":2},'
        '"calendarHtml":"<td class=\\"t_today t_signed\\">20</td>"}}',
      );
      await req.response.close();
    });

    final o = await readForumSignin(
      const <String, String>{'Pauth': 'x'},
      url: 'http://127.0.0.1:${server.port}/forums/grade-signIn',
    );

    expect(methods, <String>['POST'], reason: 'GET 只回全零状态，读不到今天已签');
    expect(bodies.single, contains('tagid=83193'));
    expect(bodies.single, contains('_AJAX_=1'));
    expect(bodies.single, contains('sign=0'), reason: '官方读法 sign=0（sign=1 才是签到）');
    expect(bodies.single, isNot(contains('sign=1')), reason: '带 sign=1 就是签到，不能乱发');
    expect(o?.todaySigned, isTrue);
    expect(o?.continueDay, 2);
    expect(o?.totalDays, 6);
  });
}
