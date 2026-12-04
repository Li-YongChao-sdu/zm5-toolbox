import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/wing.dart' show pickedWingIdsOf;

/// **选择器读数口径**（2026-11-08，翅膀解锁 / 进阶改多选）。
///
/// 任务侧（run）、四态规则、摘要文案都从这里读选中了哪几只翅膀 ——
/// 以前各写各的 `asInt(cfg['series'])`，改成 List 之后就会各自崩。
///
/// 这一组钉死三件事：
/// * 老方案（int / 数字串）照旧能读；
/// * 多选（List）按顺序读全；
/// * 脏值（0 / 负数 / null / 非数字）**跳过而不是猜**，重复的只留第一次。
void main() {
  test('单选：int 与数字串都读成一只', () {
    expect(pickedWingIdsOf(<String, Object?>{'series': 150010001}), <int>[150010001]);
    expect(
      pickedWingIdsOf(<String, Object?>{'series': '150010001'}),
      <int>[150010001],
    );
  });

  test('多选：List 按顺序读全（int / 数字串混着也行）', () {
    expect(
      pickedWingIdsOf(<String, Object?>{
        'series': <Object?>[150010001, '150010002', 150010003],
      }),
      <int>[150010001, 150010002, 150010003],
    );
  });

  test('脏值跳过：0 / 负数 / null / 非数字都不进结果', () {
    expect(
      pickedWingIdsOf(<String, Object?>{
        'series': <Object?>[0, -5, null, 'abc', 150010001, ''],
      }),
      <int>[150010001],
      reason: '读不出来就不选它，不能拿 0 当 id 去查表',
    );
  });

  test('重复只留第一次（顺序保持不变）', () {
    expect(
      pickedWingIdsOf(<String, Object?>{
        'series': <Object?>[150010002, 150010001, 150010002],
      }),
      <int>[150010002, 150010001],
    );
  });

  test('没有 series / 不是 Map / 空 List → 空（未选择，不是"默认第一只"）', () {
    expect(pickedWingIdsOf(const <String, Object?>{}), isEmpty);
    expect(pickedWingIdsOf(null), isEmpty);
    expect(pickedWingIdsOf('150010001'), isEmpty);
    expect(
      pickedWingIdsOf(<String, Object?>{'series': const <Object?>[]}),
      isEmpty,
    );
  });
}
