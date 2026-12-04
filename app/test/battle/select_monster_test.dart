import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/select_monster.dart';

void main() {
  // 回包形状的真身来自 2026-10-28 真服探针（`app/tool/probe_forest.dart`）：
  // `{"code":200,"selectMonster":{"300101":{"700103":[100,1]},…,"time":…}}`
  group('selectedMonsterIdsOf', () {
    test('正常形状：外层按关卡 id，内层 `{怪id: [出生点, 序号]}`', () {
      final resp = <String, Object?>{
        'code': 200,
        'selectMonster': <String, Object?>{
          '300101': <String, Object?>{
            '700103': <Object?>[100, 1],
          },
          '300102': <String, Object?>{
            '700204': <Object?>[100, 1],
          },
          'time': 1761600000,
        },
      };
      expect(selectedMonsterIdsOf(resp, 300101), <int>{700103});
      expect(selectedMonsterIdsOf(resp, 300102), <int>{700204});
    });

    test('没有本关这一行 → null（调用方据此一件都不领）', () {
      final resp = <String, Object?>{
        'code': 200,
        'selectMonster': <String, Object?>{
          '300102': <String, Object?>{
            '700204': <Object?>[100, 1],
          },
        },
      };
      expect(selectedMonsterIdsOf(resp, 300101), isNull);
    });

    test('code 非 200 → null', () {
      final resp = <String, Object?>{
        'code': 500,
        'selectMonster': <String, Object?>{
          '300101': <String, Object?>{
            '700103': <Object?>[100, 1],
          },
        },
      };
      expect(selectedMonsterIdsOf(resp, 300101), isNull);
    });

    test('结构认不出（不是 Map / 空集合）→ null', () {
      expect(selectedMonsterIdsOf(null, 300101), isNull);
      expect(selectedMonsterIdsOf('oops', 300101), isNull);
      expect(selectedMonsterIdsOf(<String, Object?>{'code': 200}, 300101), isNull);
      expect(
        selectedMonsterIdsOf(<String, Object?>{
          'code': 200,
          'selectMonster': <String, Object?>{'300101': <String, Object?>{}},
        }, 300101),
        isNull,
      );
    });

    test('列表形状也认（万一服务端改成 `[怪id,…]`）', () {
      final resp = <String, Object?>{
        'code': 200,
        'selectMonster': <String, Object?>{
          '300101': <Object?>[700103],
        },
      };
      expect(selectedMonsterIdsOf(resp, 300101), <int>{700103});
    });

    test('怪 id 是字符串也认', () {
      final resp = <String, Object?>{
        'code': 200,
        'selectMonster': <String, Object?>{
          '300101': <String, Object?>{
            '700103': <Object?>[100, 1],
          },
        },
      };
      expect(selectedMonsterIdsOf(resp, 300101), contains(700103));
    });
  });

  test('dropMonsterIdOf', () {
    expect(dropMonsterIdOf(<String, Object?>{'monsterId': 700103}), 700103);
    expect(dropMonsterIdOf(<String, Object?>{'monsterId': '700103'}), 700103);
    expect(dropMonsterIdOf(<String, Object?>{}), 0);
    expect(dropMonsterIdOf(null), 0);
    expect(dropMonsterIdOf('oops'), 0);
  });
}
