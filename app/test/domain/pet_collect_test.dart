import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/pet_collect.dart';

/// 灵宠采集的纯数据层：
/// * 材料只留已解锁主线图（`passNum > 0`），按 `order` 排序；
/// * 宠物 / 采集位 Map、List 两种存档形状都兼容；
/// * 产量 = `(1 + 等级档 + 同系) × 小时数`（`CollectSelectPetView.as:188-198`）；
/// * VIP `collectGear`：0 → 只 3h，1~2 → 3h+6h，3+ → 全开。
void main() {
  final Map<String, Object?> collect = <String, Object?>{
    '101002001': <String, Object?>{
      'id': 50501001,
      'name': '金木',
      'propType': 1002,
      'propTypeName': '木',
      'dungeonId': 1,
      'order': 8,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0;49_54,1;55_999,2',
      'levelBonusName': '弱;中;强',
    },
    '101003001': <String, Object?>{
      'id': 50501501,
      'name': '玄铁',
      'propType': 1003,
      'propTypeName': '矿',
      'dungeonId': 2,
      'order': 3,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0;49_54,1;55_999,2',
      'levelBonusName': '弱;中;强',
    },
    '101003999': <String, Object?>{
      'id': 50501599,
      'name': '未开图矿',
      'propType': 1003,
      'propTypeName': '矿',
      'dungeonId': 99,
      'order': 1,
      'basisCollect': '3;6;12',
      'levelBonus': '1_48,0',
      'levelBonusName': '弱',
    },
  };
  final Map<String, Object?> dungeons = <String, Object?>{
    '1': <String, Object?>{'name': '汤谷'},
    '2': <String, Object?>{'name': '晓春园'},
    '99': <String, Object?>{'name': '未开图'},
  };
  const Map<int, int> passed = <int, int>{1: 1, 2: 3};

  group('材料', () {
    test('只留已解锁地图的材料，按 order 排序', () {
      final list = petCollectMaterials(
        collectTable: collect,
        dungeonTable: dungeons,
        passedLevels: passed,
      );
      expect(list.map((m) => m.key).toList(), <int>[101003001, 101002001]);
      expect(list.first.mapName, '晓春园');
      expect(list.first.typeName, '矿');
      expect(list.last.mapName, '汤谷');
    });

    test('没进档（passedLevels 为 null）→ 一种都不可选', () {
      expect(
        petCollectMaterials(
          collectTable: collect,
          dungeonTable: dungeons,
          passedLevels: null,
        ),
        isEmpty,
      );
    });

    test('等级档解析 + 档名', () {
      final m = petCollectMaterials(
        collectTable: collect,
        dungeonTable: dungeons,
        passedLevels: passed,
      ).last;
      expect(m.tierOf(1), 0);
      expect(m.tierOf(48), 0);
      expect(m.tierOf(49), 1);
      expect(m.tierOf(54), 1);
      expect(m.tierOf(55), 2);
      expect(m.tierNameOf(50), '中');
      expect(m.hoursAt(2), 12);
    });
  });

  group('宠物', () {
    test('bag.pet Map：键是 entityId，正在采集由 collectData 判', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'pet': <String, Object?>{
            'e1': <String, Object?>{'id': '170121101', 'name': '天马', 'level': 37},
            'e2': <String, Object?>{'id': '170121102', 'name': '白虎', 'level': 50},
          },
        },
        'collectData': <String, Object?>{
          '0': <String, Object?>{
            'collectId': 101002001,
            'petEntityId': 'e2',
            'reward': 0,
            'finishTime': 1,
          },
        },
      };
      final pets = petCollectPets(info);
      expect(pets.map((p) => p.entityId).toList(), <String>['e1', 'e2']);
      expect(pets.first.collecting, isFalse);
      expect(pets.last.collecting, isTrue);
      expect(pets.first.level, 37);
    });

    test('bag.pet List + 回包 collectData 覆盖判「正在采集」', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'pet': <Object?>[
            <String, Object?>{
              'entityId': 'e1',
              'id': '170121101',
              'name': '天马',
              'level': 37,
            },
          ],
        },
      };
      final override = <String, Object?>{
        '1': <String, Object?>{
          'collectId': 101002001,
          'petEntityId': 'e1',
          'reward': 0,
          'finishTime': 1,
        },
      };
      expect(petCollectPets(info).single.collecting, isFalse);
      expect(petCollectPets(info, collectData: override).single.collecting, isTrue);
    });

    test('1p / 2p 装备中的宠物也算持有（官方 PetHorseManager.initEquipmentPet）', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'pet': <String, Object?>{
            'e1': <String, Object?>{'id': '170121101', 'name': '天马', 'level': 37},
          },
        },
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'pet': <String, Object?>{
              'entityId': 'e2',
              'id': '170121102',
              'name': '战神白虎',
              'level': 168,
            },
          },
        },
        'p2': <String, Object?>{
          'equipments': <String, Object?>{
            'pet': <String, Object?>{
              'entityId': 'e3',
              'id': '170121103',
              'name': '瑶池仙狐',
              'level': 120,
            },
          },
        },
      };

      final pets = petCollectPets(info);

      expect(
        pets.map((p) => p.entityId).toList(),
        <String>['e1', 'e2', 'e3'],
        reason: '背包 + 1p 装备 + 2p 装备都要算持有',
      );
      expect(pets[1].name, '战神白虎');
      expect(pets[1].level, 168);
    });

    test('装备中的宠物与背包重复时只保留一个', () {
      final info = <String, Object?>{
        'bag': <String, Object?>{
          'pet': <String, Object?>{
            'e1': <String, Object?>{'id': '170121101', 'name': '天马', 'level': 37},
          },
        },
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'pet': <String, Object?>{
              'entityId': 'e1',
              'id': '170121101',
              'name': '天马',
              'level': 37,
            },
          },
        },
      };

      expect(petCollectPets(info).map((p) => p.entityId).toList(), <String>['e1']);
    });
  });

  group('采集位 / VIP / 分钟', () {
    test('空位与已领取都算「空着」，reward=0 才算正在采集', () {
      final info = <String, Object?>{
        'collectData': <String, Object?>{
          '0': <String, Object?>{
            'collectId': 101002001,
            'petEntityId': 'e1',
            'reward': 0,
            'finishTime': 10,
          },
          '1': <String, Object?>{
            'collectId': 101002001,
            'petEntityId': 'e2',
            'reward': 2,
            'finishTime': 10,
          },
        },
      };
      final slots = petCollectSlots(info);
      expect(slots, hasLength(3));
      expect(slots[0].active, isTrue);
      expect(slots[1].active, isFalse);
      expect(slots[2].active, isFalse);
    });

    test('VIP 档位从 VIP 表读：0 → 3h，1~2 → +6h，3+ → 全开', () {
      final vip = <String, Object?>{
        '0': <String, Object?>{'collectGear': 0},
        '1': <String, Object?>{'collectGear': 1},
        '2': <String, Object?>{'collectGear': 1},
        '3': <String, Object?>{'collectGear': 2},
      };
      expect(petCollectVipGear(vip, 0), 0);
      expect(petCollectVipGear(vip, 1), 1);
      expect(petCollectVipGear(vip, 2), 1);
      expect(petCollectVipGear(vip, 3), 2);
    });

    test('VIP 表键不是等级时按行内 id 反查；表缺失 / 查不到 → 0', () {
      final byId = <String, Object?>{
        'row-a': <String, Object?>{'id': 3, 'collectGear': 2},
      };
      expect(petCollectVipGear(byId, 3), 2);
      expect(petCollectVipGear(byId, 1), 0);
      expect(petCollectVipGear(null, 3), 0);
      expect(petCollectVipGear(const <String, Object?>{}, 3), 0);
    });

    test('剩余分钟：不足 1 分钟按 1 分钟；已结束 / 空位 = 0', () {
      const now = 1000000;
      final active = PetCollectSlot(
        pos: 0,
        collectId: 1,
        petEntityId: 'e1',
        gear: 0,
        finishTime: now + 61000,
        reward: 0,
        outputCount: 3,
      );
      // 61 秒 → 四舍五入 1 分钟（旧写法向上取整会报 2）。
      expect(petCollectRemainMinutes(active, now), 1);
      // 3 小时 + 40 秒（刚开一位、会话钟比服务端慢几秒）→ 180，不是 181。
      expect(
        petCollectRemainMinutes(
          PetCollectSlot(
            pos: 0,
            collectId: 1,
            petEntityId: 'e1',
            gear: 0,
            finishTime: now + 3 * 3600 * 1000 + 40000,
            reward: 0,
            outputCount: 3,
          ),
          now,
        ),
        180,
      );
      // 剩 30 秒 → 1 分钟（不显示 0）。
      expect(
        petCollectRemainMinutes(
          PetCollectSlot(
            pos: 0,
            collectId: 1,
            petEntityId: 'e1',
            gear: 0,
            finishTime: now + 30000,
            reward: 0,
            outputCount: 3,
          ),
          now,
        ),
        1,
      );
      expect(
        petCollectRemainMinutes(
          const PetCollectSlot(
            pos: 0,
            collectId: 1,
            petEntityId: 'e1',
            gear: 0,
            finishTime: 999999,
            reward: 0,
            outputCount: 3,
          ),
          now,
        ),
        0,
      );
      expect(petCollectRemainMinutes(const PetCollectSlot.empty(1), now), 0);
    });

    test('可领数量只数「到点且没领」的位', () {
      const now = 1000000;
      final info = <String, Object?>{
        'collectData': <String, Object?>{
          '0': <String, Object?>{
            'collectId': 1,
            'petEntityId': 'e1',
            'reward': 0,
            'finishTime': now - 1,
          },
          '1': <String, Object?>{
            'collectId': 1,
            'petEntityId': 'e2',
            'reward': 0,
            'finishTime': now + 1,
          },
        },
      };
      expect(petCollectClaimableCount(info, now), 1);
    });
  });

  group('产量', () {
    final m = petCollectMaterials(
      collectTable: collect,
      dungeonTable: dungeons,
      passedLevels: passed,
    ).last; // 金木（木，3/6/12h，等级档 1_48=0 / 49_54=1）

    test('(1 + 等级档 + 同系) × 小时数', () {
      expect(
        petCollectOutput(material: m, petLevel: 37, collectGood: 1002, gear: 0),
        6,
      );
      expect(
        petCollectOutput(material: m, petLevel: 37, collectGood: 1003, gear: 0),
        3,
      );
      expect(
        petCollectOutput(material: m, petLevel: 50, collectGood: 1002, gear: 2),
        36,
      );
    });
  });

  group('配置行 / 回包合并', () {
    test('半填行保留在配置里（校验才能报「第 N 行没选完」）', () {
      final rows = petCollectRowsOf(<String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'pet': 'e1', 'gear': 0, 'collectId': 0},
          <String, Object?>{'pet': '', 'gear': 0, 'collectId': 0},
        ],
      });
      expect(rows, hasLength(2));
      expect(rows.first.isTouched, isTrue);
      expect(rows.first.isComplete, isFalse);
      expect(rows.last.isTouched, isFalse);
    });

    test('回包 collectData 按位覆盖，null = 清空该位', () {
      final merged = petCollectApplyCollectData(
        <String, Object?>{
          '0': <String, Object?>{'collectId': 1},
          '1': <String, Object?>{'collectId': 2},
        },
        <String, Object?>{
          '0': null,
          '2': <String, Object?>{'collectId': 3},
        },
      );
      expect(merged.containsKey('0'), isFalse);
      expect(merged.containsKey('1'), isTrue);
      expect(merged.containsKey('2'), isTrue);
    });
  });

  group('配置校验', () {
    final materials = petCollectMaterials(
      collectTable: collect,
      dungeonTable: dungeons,
      passedLevels: passed,
    );
    const pets = <PetCollectPet>[
      PetCollectPet(
        entityId: 'e1',
        configId: '170121101',
        name: '天马',
        level: 37,
        collecting: false,
      ),
      PetCollectPet(
        entityId: 'e2',
        configId: '170121102',
        name: '白虎',
        level: 50,
        collecting: true,
      ),
    ];

    test('空配置 / 半填 / 重复 / 未解锁 / 超 VIP', () {
      expect(
        petCollectConfigError(
          rows: const <PetCollectRow>[],
          pets: pets,
          materials: materials,
          maxGear: 0,
        ),
        '未配置采集方案',
      );
      expect(
        petCollectConfigError(
          rows: const <PetCollectRow>[
            PetCollectRow(pet: 'e1', gear: 0, collectId: 0),
          ],
          pets: pets,
          materials: materials,
          maxGear: 0,
        ),
        '第 1 行没选完',
      );
      expect(
        petCollectConfigError(
          rows: const <PetCollectRow>[
            PetCollectRow(pet: 'e1', gear: 0, collectId: 101002001),
            PetCollectRow(pet: 'e1', gear: 0, collectId: 101003001),
          ],
          pets: pets,
          materials: materials,
          maxGear: 0,
        ),
        '宠物不能重复',
      );
      expect(
        petCollectConfigError(
          rows: const <PetCollectRow>[
            PetCollectRow(pet: 'e2', gear: 0, collectId: 101002001),
          ],
          pets: pets,
          materials: materials,
          maxGear: 0,
        ),
        '宠物「白虎」正在采集',
      );
      expect(
        petCollectConfigError(
          rows: const <PetCollectRow>[
            PetCollectRow(pet: 'e1', gear: 0, collectId: 101003999),
          ],
          pets: pets,
          materials: materials,
          maxGear: 0,
        ),
        '第 1 行的材料还没解锁',
      );
      expect(
        petCollectConfigError(
          rows: const <PetCollectRow>[
            PetCollectRow(pet: 'e1', gear: 2, collectId: 101002001),
          ],
          pets: pets,
          materials: materials,
          maxGear: 0,
        ),
        '第 1 行的时长超出 VIP 上限',
      );
    });

    test('这一位正在采集的宠物可以原样保留（编辑器预填当前状态）', () {
      const slots = <PetCollectSlot>[
        PetCollectSlot(
          pos: 0,
          collectId: 101002001,
          petEntityId: 'e2',
          gear: 0,
          finishTime: 2000000000000,
          reward: 0,
          outputCount: 6,
        ),
      ];
      expect(
        petCollectConfigError(
          rows: const <PetCollectRow>[
            PetCollectRow(pos: 0, pet: 'e2', gear: 0, collectId: 101002001),
          ],
          pets: pets,
          materials: materials,
          maxGear: 0,
          slots: slots,
        ),
        isNull,
      );
      // 同一只宠物配到别的位仍然算冲突。
      expect(
        petCollectConfigError(
          rows: const <PetCollectRow>[
            PetCollectRow(pos: 1, pet: 'e2', gear: 0, collectId: 101002001),
          ],
          pets: pets,
          materials: materials,
          maxGear: 0,
          slots: slots,
        ),
        '宠物「白虎」正在采集',
      );
    });
  });
}
