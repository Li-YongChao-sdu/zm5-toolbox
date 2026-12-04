import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/formation_flag.dart';

/// 阵法旗存档解析：`info.formation` 是 `{位置: 条目}`，位置号第一位 = 部件。
void main() {
  Map<String, Object?> node({
    required String entityId,
    required String id,
    required String part,
    String name = '',
    String partName = '',
    Map<String, Object?> attrs = const <String, Object?>{},
  }) => <String, Object?>{
    'entityId': entityId,
    'id': id,
    'part': part,
    if (name.isNotEmpty) 'name': name,
    if (partName.isNotEmpty) 'partName': partName,
    ...attrs,
  };

  group('formationFlagsOf', () {
    test('Map 形态：解析词条 / 部件 / 阵盘 / 普通与阵眼', () {
      final info = <String, Object?>{
        'formation': <String, Object?>{
          '101': node(
            entityId: 'a1',
            id: '220030101',
            part: '101',
            name: '天气血魄',
            attrs: <String, Object?>{'hpMax': 100, 'reHP': 2, 'atk': 0},
          ),
          '201': node(
            entityId: 'a2',
            id: '220030201',
            part: '201',
            partName: '智魄·天气阵眼',
            attrs: <String, Object?>{'mpMax': 50},
          ),
          '505': node(
            entityId: 'b1',
            id: '220030105',
            part: '505',
            partName: '天气阵眼·阴',
            attrs: <String, Object?>{'atk': 30, 'critical': 8},
          ),
          '605': node(
            entityId: 'b2',
            id: '220030106',
            part: '605',
            partName: '天气阵眼·阳',
            attrs: <String, Object?>{'atk': 40},
          ),
        },
      };
      final state = formationFlagsOf(info);
      expect(state.known, isTrue);
      expect(state.flags, hasLength(4));
      // 普通在前、阵眼在后；组内按位置号。
      expect(state.flags.map((f) => f.entityId).toList(), <String>[
        'a1',
        'a2',
        'b1',
        'b2',
      ]);

      final a1 = state.flags.first;
      expect(a1.part, '101');
      expect(a1.slotLabel, '血魄');
      expect(a1.isYan, isFalse);
      expect(a1.formationKey, 'g1');
      expect(a1.formationLabel, '第1阵盘');
      expect(a1.attrs, <String, int>{'hpMax': 100, 'reHP': 2});
      expect(a1.attrValue('atk'), 0);

      final a2 = state.flags[1];
      expect(a2.slotLabel, '智魄');
      expect(a2.formationLabel, '天气阵盘');

      final b1 = state.flags[2];
      expect(b1.slotLabel, '阴');
      expect(b1.isYan, isTrue);
      expect(b1.formationKey, 'g5');
      expect(b1.formationLabel, '天气阵盘');

      final b2 = state.flags[3];
      expect(b2.slotLabel, '阳');
      expect(b2.isYan, isTrue);
    });

    test('List 形态 + 同一 entityId 去重', () {
      final info = <String, Object?>{
        'formation': <Object?>[
          node(entityId: 'a1', id: '220030101', part: '101'),
          node(entityId: 'a1', id: '220030101', part: '101'),
          node(entityId: 'b1', id: '220030105', part: '501'),
        ],
      };
      final state = formationFlagsOf(info);
      expect(state.known, isTrue);
      expect(state.flags.map((f) => f.entityId).toList(), <String>['a1', 'b1']);
    });

    test('没有 formation = 认得但没有精魄；形状坏 = unknown', () {
      final empty = formationFlagsOf(<String, Object?>{'p1': 1});
      expect(empty.known, isTrue);
      expect(empty.flags, isEmpty);

      final bad = formationFlagsOf(<String, Object?>{'formation': 'oops'});
      expect(bad.known, isFalse);
      expect(bad.flags, isEmpty);

      final badList = formationFlagsOf(<String, Object?>{
        'formation': <Object?>[1, 2],
      });
      expect(badList.known, isFalse);

      final nullInfo = formationFlagsOf(null);
      expect(nullInfo.known, isFalse);
    });
  });

  test('存档没带 partName：用配置表按 id 补，阵盘叫真名（不是「第N阵盘」）', () {
    // 配置表里 `partName` 是**阵眼物品名**（`极金阵眼`），阵盘名把「阵眼」换成「阵盘」。
    final table = <String, Object?>{
      '220030101': <String, Object?>{
        'id': 110015001,
        'name': '极金血魄',
        'partName': '血魄·极金阵眼',
        'isWash': 1,
      },
      '220030105': <String, Object?>{
        'id': 110015005,
        'name': '极金阵眼·阴',
        'partName': '极金阵眼·阴',
        'isWash': 2,
      },
    };
    final info = <String, Object?>{
      'formation': <String, Object?>{
        '101': <String, Object?>{'entityId': 'a1', 'id': '220030101', 'atk': 10},
        '501': <String, Object?>{'entityId': 'b1', 'id': '220030105', 'atk': 20},
      },
    };
    final state = formationFlagsOf(info, table: table);
    expect(state.flags.map((f) => f.entityId), <String>['a1', 'b1']);
    // 普通精魄与阵眼归到同一个阵盘，名字是配置表里的真名。
    expect(state.flags.map((f) => f.formationKey).toSet(), <String>{'g1'});
    expect(state.flags.map((f) => f.formationLabel).toSet(), <String>{'极金阵盘'});

    // 表也查不到才回落「第N阵盘」。
    final noTable = formationFlagsOf(info);
    expect(noTable.flags.first.formationLabel, '第1阵盘');
  });

  group('formationFlagFromNode', () {
    test('回包只带词条 → 沿用 fallback 的身份字段', () {
      const fallback = OwnedFormationFlag(
        entityId: 'a1',
        id: '220030101',
        name: '天气血魄',
        attrs: <String, int>{'hpMax': 10},
        part: '101',
        formationKey: 'g1',
        formationLabel: '第1阵盘',
        slotLabel: '血魄',
        isYan: false,
      );
      final f = formationFlagFromNode(<String, Object?>{
        'atk': 66,
        'critical': 20,
      }, fallback: fallback);
      expect(f, isNotNull);
      expect(f!.entityId, 'a1');
      expect(f.id, '220030101');
      expect(f.part, '101');
      expect(f.name, '天气血魄');
      expect(f.attrs, <String, int>{'atk': 66, 'critical': 20});
    });

    test('缺 entityId / id / part → null', () {
      expect(formationFlagFromNode(<String, Object?>{'atk': 1}), isNull);
      expect(formationFlagFromNode('x'), isNull);
    });
  });

  group('applyFormationFlagUpdate', () {
    test('Map：整组替换词条、保留位置，找不到按 part 新建', () {
      final info = <String, Object?>{
        'formation': <String, Object?>{
          '101': <String, Object?>{
            'entityId': 'a1',
            'id': '220030101',
            'part': '101',
            'hpMax': 100,
            'atk': 10,
          },
        },
      };
      final changed = applyFormationFlagUpdate(info, <String, Object?>{
        'entityId': 'a1',
        'id': '220030101',
        'atk': 88,
        'critical': 20,
      });
      expect(changed, isTrue);
      final map = (info['formation'] as Map).cast<Object?, Object?>();
      final entry = (map['101'] as Map).cast<Object?, Object?>();
      expect(entry['part'], '101');
      expect(entry['atk'], 88);
      expect(entry['critical'], 20);
      expect(entry.containsKey('hpMax'), isFalse, reason: '回包没带的旧词条要删掉');

      final added = applyFormationFlagUpdate(info, <String, Object?>{
        'entityId': 'b1',
        'id': '220030105',
        'part': '505',
        'atk': 30,
      });
      expect(added, isTrue);
      expect((map['505'] as Map)['entityId'], 'b1');

      // 回包没带 part：按 entityId 找原位置。
      applyFormationFlagUpdate(info, <String, Object?>{
        'entityId': 'a1',
        'id': '220030101',
        'atk': 99,
      });
      expect((map['101'] as Map)['atk'], 99);
      expect((map['101'] as Map)['part'], '101');
    });

    test('List：按 entityId 写回，找不到才追加', () {
      final info = <String, Object?>{
        'formation': <Object?>[
          <String, Object?>{
            'entityId': 'a1',
            'id': '220030101',
            'part': '101',
            'hpMax': 1,
          },
        ],
      };
      applyFormationFlagUpdate(info, <String, Object?>{
        'entityId': 'a1',
        'id': '220030101',
        'atk': 7,
      });
      final list = (info['formation'] as List).cast<Map>();
      expect(list, hasLength(1));
      expect(list.first['atk'], 7);
      expect(list.first['part'], '101');

      applyFormationFlagUpdate(info, <String, Object?>{
        'entityId': 'b1',
        'id': '220030105',
        'part': '501',
        'atk': 8,
      });
      expect((info['formation'] as List), hasLength(2));
    });

    test('formationFlagNodeOf 按 entityId 找节点', () {
      final info = <String, Object?>{
        'formation': <String, Object?>{
          '101': <String, Object?>{'entityId': 'a1', 'id': 'x', 'part': '101'},
        },
      };
      expect(formationFlagNodeOf(info, 'a1')?['part'], '101');
      expect(formationFlagNodeOf(info, 'nope'), isNull);
    });
  });

  group('formationIsYan / formationCanWash', () {
    const normal = OwnedFormationFlag(
      entityId: 'a1',
      id: 'x',
      name: '',
      attrs: <String, int>{},
      part: '101',
      formationKey: 'g1',
      formationLabel: '第1阵盘',
      slotLabel: '血魄',
      isYan: false,
    );
    test('配置表 isWash==2 优先，其次 part>=500', () {
      expect(formationIsYan(normal, <String, Object?>{'isWash': 2}), isTrue);
      expect(formationIsYan(normal, <String, Object?>{'isWash': 1}), isFalse);
      expect(formationIsYan(normal, null), isFalse);
    });

    test('isWash == 0 不能洗；配置缺失按不能洗处理', () {
      expect(formationCanWash(<String, Object?>{'isWash': 0}), isFalse);
      expect(formationCanWash(<String, Object?>{'isWash': 1}), isTrue);
      expect(formationCanWash(<String, Object?>{'isWash': 2}), isTrue);
      expect(formationCanWash(null), isFalse);
    });
  });
}
