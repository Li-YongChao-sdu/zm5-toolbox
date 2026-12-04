import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/stars.dart';

void main() {
  // 一行分表：默认「完成 / 时间(60s) / 血量(80%) / 连击哨兵」四字段。
  Map<String, Object?> grade({
    Object? complete = 1,
    Object? time = 60,
    Object? hpPercent = 0.8,
    Object? hitCombo = kStarSentinel,
  }) =>
      <String, Object?>{
        'star_complete': complete,
        'star_time': time,
        'star_hpPercent': hpPercent,
        'star_hitCombo': hitCombo,
      };

  group('starInfoForGrade：逐位算', () {
    test('grade == null（无分表）→ 只声称「完成」= 1', () {
      expect(starInfoForGrade(null, clearSec: 999, hpFrac: 0.0), 1);
    });

    test('非 map（认不出）→ 同样只声称「完成」= 1', () {
      expect(starInfoForGrade(42, clearSec: 999, hpFrac: 0.0), 1);
    });

    test('四个字段全 0 的行 → 0（一声不吭）', () {
      final g = grade(complete: 0, time: 0, hpPercent: 0, hitCombo: 0);
      expect(starInfoForGrade(g, clearSec: 0, hpFrac: 0.0), 0);
      expect(starInfoForGrade(g, clearSec: 1, hpFrac: 1.0), 0);
    });

    test('star_complete = 1 → bit1（完成位）', () {
      final g = grade(time: 0, hpPercent: 0);
      expect(starInfoForGrade(g, clearSec: 999, hpFrac: 0.0), 1);
    });

    test('用时 = star_time → 有时间位；star_time + 1 → 没有；star_time = 0 → 没有', () {
      final g = grade(hpPercent: 0);
      // 正好等于阈值 → 有（判据是 <=）
      expect(starInfoForGrade(g, clearSec: 60, hpFrac: 0.0), 1 | 2);
      // 超一秒 → 掉时间位
      expect(starInfoForGrade(g, clearSec: 61, hpFrac: 0.0), 1);
      // 阈值本身为 0 → 永远不给时间位
      expect(
        starInfoForGrade(grade(time: 0, hpPercent: 0), clearSec: 1, hpFrac: 0.0),
        1,
      );
    });

    test('hpFrac = star_hpPercent → 有血量位；略低 → 没有；阈值 0 → 没有', () {
      final g = grade(time: 0);
      // 正好等于阈值 0.8 → 有（判据是 >=）
      expect(starInfoForGrade(g, clearSec: 999, hpFrac: 0.8), 1 | 4);
      // 0.79 < 0.8 → 掉血量位
      expect(starInfoForGrade(g, clearSec: 999, hpFrac: 0.79), 1);
      // 阈值 0 → 永远不给血量位
      expect(
        starInfoForGrade(grade(time: 0, hpPercent: 0), clearSec: 999, hpFrac: 1.0),
        1,
      );
    });

    test('star_hitCombo = 268435455（哨兵）→ 永远不加连击位（最多 3 星）', () {
      final g = grade(); // 哨兵连击
      final info = starInfoForGrade(g, clearSec: 1, hpFrac: 1.0);
      expect(info & 8, 0, reason: '连击位（bit8）恒不置位');
      expect(info, 1 | 2 | 4, reason: '完成/时间/血量三颗，恰好 3 星');
      expect(starCountOf(info), 3);
    });

    test('三颗全掉（阈值全 0 + 完成 0）→ 0', () {
      expect(
        starInfoForGrade(
          grade(complete: 0, time: 0, hpPercent: 0),
          clearSec: 1,
          hpFrac: 1.0,
        ),
        0,
      );
    });
  });

  group('starCountOf：1 的位数', () {
    test('0→0、1→1、3→2、5→2、7→3', () {
      expect(starCountOf(0), 0);
      expect(starCountOf(1), 1);
      expect(starCountOf(3), 2);
      expect(starCountOf(5), 2);
      expect(starCountOf(7), 3);
    });

    test('高位（连击 bit8）也算一位，但我们不会置它', () {
      expect(starCountOf(8), 1);
      expect(starCountOf(15), 4);
    });
  });
}
