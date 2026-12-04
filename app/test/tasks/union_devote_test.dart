import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/union_devote.dart';

/// 回归（线上）：联盟贡献运行时
/// ①`type` 参数是 String 触发 `String is not int` 崩溃；
/// ②body `{type}` 被服务端拒（"贡献配置不存在"）。
/// 官方 `UnionProxy.devote` → `scene.leagueHandler.leagueDevote` 的 body 是
/// `{"devoteId": vo.id}`（`UnionDevoteView` 的 `sendMessage`）。
void main() {
  Future<List<(String, Object?)>> run(Map<String, Object?> params) async {
    final calls = <(String, Object?)>[];
    final ctx = TaskContext(
      onRequest: (route, body) async {
        calls.add((route, body));
        return <String, Object?>{'code': 200};
      },
      log: Logger()..minLevel = LogLevel.error,
      params: params,
    );
    final res = await UnionDevoteTask().run(ctx);
    expect(res.ok, isTrue, reason: res.message);
    return calls;
  }

  test('默认 body = {devoteId: 1}（灵魂）', () async {
    final calls = await run(const <String, Object?>{});
    expect(calls.single.$1, 'scene.leagueHandler.leagueDevote');
    expect(calls.single.$2, <String, Object?>{'devoteId': 1});
  });

  test('旧的点券参数不再透传：始终捐灵魂（devoteId 1）', () async {
    for (final old in <Object?>[2, '点券']) {
      final calls = await run(<String, Object?>{'devoteId': old});
      expect(calls.single.$2, <String, Object?>{'devoteId': 1});
    }
  });
}
