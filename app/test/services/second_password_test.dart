import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/game/session.dart' as session;
import 'package:zm5/services/second_password.dart';

/// `services/second_password.dart` 门面：**只给「值 + 动作」，不交出实例**。
///
/// 这是修 2026-10-17 事故（登出 → 重登后「点解锁不生效、上不了锁」）的**结构性约束**：
/// 旧版用一个 `Provider.family` 按 uid 缓存**实例**；登出把实例删掉、重登又新建一条后，
/// provider 仍返回被淘汰的旧实例 → 解锁写进旧实例，而发包判定用新实例 → 永远"未解锁"。
/// 现在门面每次调用都**现查当前那条**，没有实例可缓存。
void main() {
  const uid = 77001;
  tearDown(() => session.forgetSecondPassword(uid));

  test('门面：解锁 / 上锁都作用在"当前那条"上', () {
    expect(secondPasswordGate.unlocked(uid), isFalse);
    secondPasswordGate.unlock(uid, 'pwd');
    expect(secondPasswordGate.unlocked(uid), isTrue);
    secondPasswordGate.lock(uid);
    expect(secondPasswordGate.unlocked(uid), isFalse);
  });

  test('空串不算解锁（官方 `SecondPasswordCmd.as` 里仍会弹输入框）', () {
    secondPasswordGate.unlock(uid, '');
    expect(secondPasswordGate.unlocked(uid), isFalse);
  });

  test('hasPassword：现查（登录回包设的那个标志）', () {
    expect(secondPasswordGate.hasPassword(uid), isFalse);
    session.secondPasswordOf(uid).hasPassword = true;
    expect(secondPasswordGate.hasPassword(uid), isTrue);
  });

  test('删档路由受保护：未解锁拦截，已解锁注入 password', () {
    final sp = session.secondPasswordOf(uid)..hasPassword = true;
    expect(
      session.kSecondPasswordRoutes,
      contains('connector.roleHandler.deleteRecord'),
      reason: 'SecondPassword 表里有「删除存档记录」这一行，漏了会让已解锁的删档回 502',
    );
    expect(
      sp.blockReason('connector.roleHandler.deleteRecord'),
      '需要二级密码，请到账号页解锁',
    );

    sp.unlock('pwd');
    final body = sp.before(
      'connector.roleHandler.deleteRecord',
      <String, Object?>{'index': 2},
    );
    expect((body as Map)['password'], 'pwd');
  });

  test('回归：登出（丢弃）后再登录 —— 门面的值/动作都在**新那条**上', () {
    session.secondPasswordOf(uid).hasPassword = true;
    secondPasswordGate.unlock(uid, 'pwd');
    expect(secondPasswordGate.unlocked(uid), isTrue);

    // 登出 = 丢弃该 uid 的会话态；下次现查会新建一条（干净的「上锁」态，对齐官方）。
    session.forgetSecondPassword(uid);
    expect(secondPasswordGate.unlocked(uid), isFalse, reason: '新那条是干净的上锁态');

    // 关键断言：门面写的就是**会话正在用的那条**（旧版会写进被淘汰的旧实例）。
    secondPasswordGate.unlock(uid, 'pwd2');
    expect(session.secondPasswordOf(uid).unlocked, isTrue,
        reason: '若门面持有旧实例，这里会是 false —— 就是用户报的「点了解锁不生效」');
  });
}
