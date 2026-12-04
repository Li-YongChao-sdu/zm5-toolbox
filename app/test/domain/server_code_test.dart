import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/server_code.dart';

/// 服务端错误码 → 中文人话（官方 `RequestServerCmd.as` / `RequestProxy.as`）。
///
/// 用户原话：「完善弹出的日志，当前 502 的日志会让用户摸不着头脑」。
void main() {
  group('错误码语义（每条都有官方源码依据）', () {
    test('502 = 二级密码不对或未解锁，并给出下一步', () {
      final t = serverCodeText(502);
      expect(t, contains('二级密码'));
      expect(t, contains('解锁'));
    });

    test('501 = 服务端静默丢弃，客户端不提示', () {
      final t = serverCodeText(501);
      expect(t, contains('忽略'));
      expect(t, contains('未生效'));
    });

    test('503 = 该功能维护中', () {
      expect(serverCodeText(503), contains('维护'));
    });

    test('201 = 背包满，这件没领到', () {
      final t = serverCodeText(201);
      expect(t, contains('背包'));
      expect(t, contains('没领到'));
    });

    test('500 = 通用失败', () {
      expect(serverCodeText(500), contains('失败'));
    });

    test('未知码：兜底带 code 且给出人能懂的下一步（不只丢光秃秃的数字）', () {
      final t = serverCodeText(418);
      expect(t, contains('418'));
      expect(t, contains('日志'));
      expect(serverCodeText(null), isNot(contains('null')));
    });
  });

  group('回包里的错误文案字段', () {
    test('优先读官方的 error 字段（RequestServerCmd.as:92-98 只用 error）', () {
      expect(
        serverFailureText(const {
          'code': 502,
          'error': '二级密码错误',
          'message': '不该读我',
        }),
        '二级密码错误',
      );
    });

    test('error 缺失时回落 message / msg', () {
      expect(
        serverFailureText(const {'code': 500, 'message': '背包已满'}),
        '背包已满',
      );
      expect(
        serverFailureText(const {'code': 500, 'msg': '次数已用完'}),
        '次数已用完',
      );
    });

    test('都没有 → 用中文映射（带 code 语义）', () {
      expect(serverFailureText(const {'code': 502}), contains('二级密码'));
      expect(serverFailureText(const {'code': 999}), contains('999'));
    });

    test('回包不是 Map / 没有 code → 也给一句人话，不返回 null', () {
      expect(serverFailureText(null), contains('操作失败'));
      expect(serverFailureText('boom'), contains('操作失败'));
    });
  });

  group('二级密码', () {
    test('只认 502', () {
      expect(isSecondPasswordCode(502), isTrue);
      expect(isSecondPasswordCode(500), isFalse);
      expect(isSecondPasswordCode(null), isFalse);
    });

    test('502 提示里指明去账号页解锁', () {
      expect(serverCodeText(502), contains('账号'));
    });
  });
}