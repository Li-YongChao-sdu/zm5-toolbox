import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/save_state.dart';

/// `SaveState` 门面新增的 `serverTimeOf`：离线 / 未进档时从整档取服务器时间。
void main() {
  test('serverTimeOf：整档 serverTime → DateTime', () {
    final at = DateTime(2026, 10, 16, 9, 30);
    expect(serverTimeOf(<String, Object?>{'serverTime': at.millisecondsSinceEpoch}),
        at);
  });

  test('serverTimeOf：缺字段 / null → 退回「现在」（不炸）', () {
    for (final info in <Object?>[const <String, Object?>{}, null]) {
      final now = serverTimeOf(info);
      expect(now.difference(DateTime.now()).inSeconds.abs(), lessThan(5));
    }
  });
}
