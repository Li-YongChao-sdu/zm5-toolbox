import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/fairy.dart';

/// 幻兽解析 / 回包合并（官方 `FairyManager.getAllActiveFairy` / `updateFairyItemVo`）。
void main() {
  group('ownedFairiesOf', () {
    test('背包 + 已装备都列出来，同一 entityId 去重并标 equipped', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'fairy': <String, Object?>{
            'e1': <String, Object?>{
              'entityId': 'e1',
              'id': '190010001',
              'level': 10,
              'exp': 3,
              'step': 1,
            },
            'e2': <String, Object?>{
              'entityId': 'e2',
              'id': '190040001',
              'level': 20,
              'exp': 0,
              'step': 2,
            },
          },
        },
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'fairy': <String, Object?>{
              'entityId': 'e2',
              'id': '190040001',
              'level': 21,
              'exp': 1,
              'step': 2,
            },
          },
        },
      };

      final fs = ownedFairiesOf(info);
      expect(fs.map((f) => f.entityId).toList(), <String>['e2', 'e1']);
      final e2 = fs.first;
      expect(e2.level, 20, reason: '背包条目保留原等级，装备标记来自 p1');
      expect(e2.equipped, isTrue);
      expect(fs.last.equipped, isFalse);
    });

    test('认不出的形状 → 空列表（不猜）', () {
      expect(ownedFairiesOf(null), isEmpty);
      expect(ownedFairiesOf(<String, Object?>{'bag': 1}), isEmpty);
      expect(
        ownedFairiesOf(<String, Object?>{
          'bag': <String, Object?>{
            'fairy': <String, Object?>{
              'x': <String, Object?>{'id': '190010001'},
            },
          },
        }),
        isEmpty,
        reason: '没有 entityId 无法喂养',
      );
    });
  });

  group('applyFairyUpdate', () {
    test('按 entityId 写回背包桶 + p1 装备条目', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'fairy': <String, Object?>{
            'e1': <String, Object?>{
              'entityId': 'e1',
              'id': '190010001',
              'level': 10,
              'exp': 3,
              'step': 1,
            },
          },
        },
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'fairy': <String, Object?>{
              'entityId': 'e1',
              'id': '190010001',
              'level': 10,
              'exp': 3,
              'step': 1,
            },
          },
        },
      };

      final changed = applyFairyUpdate(info, <String, Object?>{
        'entityId': 'e1',
        'id': '190010001',
        'level': 12,
        'exp': 7,
        'step': 1,
      });
      expect(changed, isTrue);
      final bag = (info['bag'] as Map)['fairy'] as Map;
      expect((bag['e1'] as Map)['level'], 12);
      expect((bag['e1'] as Map)['exp'], 7);
      final p1 = ((info['p1'] as Map)['equipments'] as Map)['fairy'] as Map;
      expect(p1['level'], 12);
    });

    test('背包是 List 形态也能更新；新幻兽追加', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'fairy': <Object?>[
            <String, Object?>{'entityId': 'e1', 'level': 1},
          ],
        },
      };
      applyFairyUpdate(info, <String, Object?>{'entityId': 'e1', 'level': 2});
      applyFairyUpdate(info, <String, Object?>{
        'entityId': 'e2',
        'id': '190040001',
        'level': 3,
      });
      final bag = (info['bag'] as Map)['fairy'] as List;
      expect(bag.length, 2);
      expect((bag.first as Map)['level'], 2);
      expect((bag.last as Map)['entityId'], 'e2');
    });
  });
}
