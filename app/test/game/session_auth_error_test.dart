import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/game/session.dart';

/// 登录态失效判定：决定「换凭据重登」还是「直接失败」。
/// 回归来源：旧 token 过期 → 服务端 ConnectionClosed，探测连挂 4 次没人管。
void main() {
  group('isAuthInvalidError', () {
    test('auth 阶段被断开 → 需要换凭据', () {
      expect(
        isAuthInvalidError(
            const SessionException('auth 失败：ConnectionClosed: 服务端断开')),
        isTrue,
      );
    });

    test('auth 返回非 200 code → 需要换凭据', () {
      expect(
        isAuthInvalidError(const SessionException('auth 返回 code=401：…')),
        isTrue,
      );
    });

    test('其它会话失败（entry/网络）→ 不换凭据，直接失败', () {
      expect(
        isAuthInvalidError(const SessionException('entry 失败：code=500')),
        isFalse,
      );
      expect(
        isAuthInvalidError(const SessionException('HandshakeException: …')),
        isFalse,
      );
      expect(isAuthInvalidError(Exception('随便'),), isFalse);
    });
  });
}
