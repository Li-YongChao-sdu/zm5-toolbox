import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/tasks/mail.dart';
import 'package:zm5/tasks/task.dart';

/// 邮件（批次 2 #4）：`getAllMail {}` → 有附件的逐封 `getAndRemoveMail {mailId}`。
///
/// 官方 `MailProxy.getRewardAndRemoveMail`（`MailProxy.as:35-39`）；
/// 「有附件」判据 = `vo.subType != ""`（`MailListView.setData`，`:168`）。
/// 官方「领附件」= **删邮件**（不可逆，用户已知并接受）；空列表 = 「无邮件可领」。
/// 回包 `give[]` 要说人话（领到啥）——道具查 `itemName`，货币直接用 `subType`。
void main() {
  Future<(TaskResult, List<(String, Object?)>)> run(
    Object? Function(String route) resp, {
    String? Function(String)? itemName,
  }) async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        return resp(route);
      },
      log: Logger()..minLevel = LogLevel.error,
      itemName: itemName,
    );
    final res = await MailTask().run(ctx);
    return (res, calls);
  }

  Map<String, Object?> mails(List<Map<String, Object?>> list) =>
      <String, Object?>{'code': 200, 'mails': list};

  test('只领有附件的（subType 非空），逐封发 mailId', () async {
    final (res, calls) = await run((r) => r.endsWith('getAllMail')
        ? mails([
            <String, Object?>{'id': 'm1', 'subType': 'item;coin', 'count': '1;5'},
            <String, Object?>{'id': 'm2', 'subType': ''},
            <String, Object?>{'id': 'm3', 'subType': 'item'},
          ])
        : <String, Object?>{'code': 200});
    expect(res.ok, isTrue, reason: res.message);
    expect(calls.map((c) => c.$1).toList(), <String>[
      'scene.mailHandler.getAllMail',
      'scene.mailHandler.getAndRemoveMail',
      'scene.mailHandler.getAndRemoveMail',
    ]);
    expect(calls[0].$2, <String, Object?>{});
    expect(calls[1].$2, <String, Object?>{'mailId': 'm1'});
    expect(calls[2].$2, <String, Object?>{'mailId': 'm3'});
  });

  test('提示「领到啥」：道具查名、货币用 subType', () async {
    final (res, _) = await run(
      (r) => r.endsWith('getAllMail')
          ? mails([
              <String, Object?>{'id': 'm1', 'subType': 'item;coin'},
            ])
          : <String, Object?>{
              'code': 200,
              'give': <Object?>[
                <String, Object?>{'type': 'item', 'subType': '101026001', 'count': 5},
                <String, Object?>{'type': 'coin', 'subType': 'holidayMoney', 'count': 5},
              ],
            },
      itemName: (id) => id == '101026001' ? '宝石结晶' : null,
    );
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('宝石结晶×5'));
    expect(res.message, contains('holidayMoney+5'));
  });

  test('无邮件 / 全无附件 → 「无邮件可领」且不发领邮件', () async {
    final (res, calls) = await run((_) => mails(const []));
    expect(res.ok, isTrue);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.mailHandler.getAllMail']);
  });

  test('getAllMail 非 200 → 失败、不发领邮件', () async {
    final (res, calls) = await run((_) => <String, Object?>{'code': 500});
    expect(res.ok, isFalse);
    expect(calls.map((c) => c.$1).toList(),
        <String>['scene.mailHandler.getAllMail']);
  });

  test('describeGive：无 give / 坏结构 → 空串', () {
    expect(describeGive(null, null), '');
    expect(describeGive(<String, Object?>{'code': 200}, null), '');
    expect(describeGive(<String, Object?>{'give': 'x'}, null), '');
  });
}
