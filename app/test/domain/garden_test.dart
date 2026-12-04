import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/garden.dart';

/// 联盟药园的纯数据层（2026-10-27）：
/// * `GardenPlant` 表 → 作物清单（按 `order`）；
/// * `info.garden` / 回包 `garden` 两种来源都能解析出 4 个地块；
/// * 一块地的五种状态：未开垦 / 空地 / 成长中 / 等琼浆 / 可收 / 待铲除；
/// * 琼浆剩余次数 = `fruiCount - 1 - fertilizeNum`；
/// * 回包 `garden` 整块换（`soil` 给了就换），铲除成功后本地清那一位。
void main() {
  const now = 1793000000000;

  final plants = gardenPlants(<String, Object?>{
    '180000002': <String, Object?>{
      'id': 90000002,
      'name': '去灵花',
      'seedPropId': 50516522,
      'fruiCount': 5,
      'fertilizePropId': 50512979,
      'fertilizePropNum': 2,
      'order': 2,
    },
    '180000001': <String, Object?>{
      'id': 90000001,
      'name': '经验瑶草',
      'seedPropId': 50516521,
      'fruiCount': 5,
      'fertilizePropId': 50512979,
      'fertilizePropNum': 2,
      'order': 1,
    },
  });

  Map<String, Object?> soil({
    required int plantId,
    int finishTime = now - 1000,
    int pickNum = 0,
    int fertilizeNum = 0,
  }) => <String, Object?>{
    'plantId': plantId,
    'createTime': now - 3600000,
    'finishTime': finishTime,
    'needTime': 3600000,
    'pickNum': pickNum,
    'fertilizeNum': fertilizeNum,
    'wateringNum': 0,
  };

  Map<String, Object?> garden({
    int soilCnt = 1,
    Map<String, Object?>? soils,
  }) => <String, Object?>{
    'uid': 4242,
    'soilCnt': soilCnt,
    'serverTime': now,
    'soil': soils ?? const <String, Object?>{},
  };

  group('作物配置', () {
    test('按 order 升序；表键 = 服务端认的那个 id', () {
      expect(plants.map((p) => p.key).toList(), <int>[180000001, 180000002]);
      expect(plants.first.name, '经验瑶草');
      expect(plants.first.rowId, 90000001);
      expect(plants.first.maxPulpTimes, 4); // fruiCount 5 - 1
      expect(gardenPlantOf(plants, 180000002)?.name, '去灵花');
      expect(gardenPlantOf(plants, 1), isNull);
    });

    test('表没加载 → 空清单（不猜）', () {
      expect(gardenPlants(null), isEmpty);
      expect(gardenPlants(const <String, Object?>{}), isEmpty);
    });
  });

  group('解析', () {
    test('info 里的 garden 与 garden 节点本身都能解析', () {
      final g = garden(
        soilCnt: 2,
        soils: <String, Object?>{'0': soil(plantId: 180000001)},
      );
      final fromInfo = gardenStateOf(<String, Object?>{'garden': g});
      final fromNode = gardenStateOf(g);
      expect(fromInfo?.uid, 4242);
      expect(fromNode?.soilCnt, 2);
      expect(fromInfo?.at(0)?.plantId, 180000001);
      expect(fromInfo?.at(1), isNull);
      expect(fromNode?.opened, 2);
    });

    test('读不到 / 空 map → null（不猜）', () {
      expect(gardenStateOf(null), isNull);
      expect(gardenStateOf(const <String, Object?>{}), isNull);
      expect(gardenStateOf(<String, Object?>{'garden': 'x'}), isNull);
    });

    test('soilCnt 超过 4 也只会开 4 块', () {
      final st = gardenStateOf(garden(soilCnt: 9));
      expect(st?.opened, kGardenSlots);
      expect(st?.isOpened(3), isTrue);
      expect(st?.isOpened(4), isFalse);
    });
  });

  group('地块状态', () {
    test('没开垦 / 空地 / 成长中', () {
      final st = gardenStateOf(
        garden(
          soilCnt: 2,
          soils: <String, Object?>{
            '1': soil(plantId: 180000001, finishTime: now + 90 * 60000),
          },
        ),
      );
      expect(gardenSlotState(st!, 0, now), GardenSoilState.empty);
      expect(
        gardenSlotState(st, 1, now),
        GardenSoilState.growing,
      );
      expect(gardenSlotState(st, 2, now), GardenSoilState.unopened);
      expect(st.at(1)!.remainMinutes(now), 90);
    });

    test('到点但琼浆没满 = 等琼浆；满了 = 可收', () {
      final waiting = gardenStateOf(
        garden(
          soils: <String, Object?>{
            '0': soil(plantId: 180000001, fertilizeNum: 1),
          },
        ),
      );
      expect(
        gardenSlotState(waiting!, 0, now, plants: plants),
        GardenSoilState.waitingPulp,
      );
      expect(gardenPulpRemain(waiting, 0, plants), 3); // 4 - 1

      final ready = gardenStateOf(
        garden(
          soils: <String, Object?>{
            '0': soil(plantId: 180000001, fertilizeNum: 4),
          },
        ),
      );
      expect(
        gardenSlotState(ready!, 0, now, plants: plants),
        GardenSoilState.readyPick,
      );
      expect(gardenPulpRemain(ready, 0, plants), 0);
    });

    test('已收保底 = 待铲除（琼浆再没浇也不该再等）', () {
      final st = gardenStateOf(
        garden(
          soils: <String, Object?>{
            '0': soil(plantId: 180000001, pickNum: 1),
          },
        ),
      );
      expect(
        gardenSlotState(st!, 0, now, plants: plants),
        GardenSoilState.picked,
      );
    });

    test('作物表没加载 → 到点就按可收走（不拦住收获）', () {
      final st = gardenStateOf(
        garden(
          soils: <String, Object?>{'0': soil(plantId: 180000001)},
        ),
      );
      expect(
        gardenSlotState(st!, 0, now),
        GardenSoilState.readyPick,
      );
      expect(gardenPulpRemain(st, 0, const <GardenPlantRow>[]), 0);
    });

    test('不足 1 分钟按 1 分钟（与灵宠采集同口径）', () {
      final st = gardenStateOf(
        garden(
          soils: <String, Object?>{
            '0': soil(plantId: 180000001, finishTime: now + 20000),
          },
        ),
      );
      expect(st!.at(0)!.remainMinutes(now), 1);
    });
  });

  group('回包合并', () {
    test('soil 给了就整块换（铲掉的位跟着消失）', () {
      final cur = garden(
        soilCnt: 2,
        soils: <String, Object?>{
          '0': soil(plantId: 180000001),
          '1': soil(plantId: 180000002),
        },
      );
      final merged = gardenApplyGarden(cur, garden(
        soilCnt: 2,
        soils: <String, Object?>{'0': soil(plantId: 180000001, pickNum: 1)},
      ));
      final soilMap = merged['soil']! as Map;
      expect(soilMap.keys, <String>['0']);
      expect(asIntOf(soilMap['0'], 'pickNum'), 1);
    });

    test('回包只带 serverTime 时不动 soil', () {
      final cur = garden(
        soils: <String, Object?>{'0': soil(plantId: 180000001)},
      );
      final merged = gardenApplyGarden(cur, <String, Object?>{
        'serverTime': now + 5000,
      });
      expect((merged['soil']! as Map).keys, <String>['0']);
      expect(merged['serverTime'], now + 5000);
    });

    test('铲除后在本地把这一位清掉（官方 REMOVE_PLANT 口径）', () {
      final cur = garden(
        soils: <String, Object?>{
          '0': soil(plantId: 180000001),
          '1': soil(plantId: 180000002),
        },
      );
      final patched = gardenRemoveSoil(cur, 0)! as Map;
      expect((patched['soil']! as Map).keys, <String>['1']);
      // 已经是空的了 → 原样返回（identical，不制造新对象）
      expect(identical(gardenRemoveSoil(patched, 0), patched), isTrue);
    });
  });

  group('参数配置', () {
    test('rows 按下标补齐，旧配置没 pos 也能读', () {
      final rows = gardenConfigOf(<String, Object?>{
        'rows': <Object?>[
          <String, Object?>{'plantId': 180000002},
        ],
        'pulp': true,
      });
      expect(rows, hasLength(kGardenSlots));
      expect(rows[0].plantId, 180000002);
      expect(rows[1].plantId, 0);
      expect(gardenPulpFirstOf(<String, Object?>{'pulp': true}), isTrue);
      expect(gardenPulpFirstOf(const <String, Object?>{}), isFalse);
      expect(gardenPulpFirstOf(null), isFalse);
    });

    test('只编码填了的行', () {
      final json = gardenConfigJson(<GardenSlotConfig>[
        const GardenSlotConfig(pos: 0, plantId: 180000001),
        const GardenSlotConfig(pos: 1, plantId: 0),
      ]);
      expect((json['rows']! as List), hasLength(1));
    });

    test('校验：一个都没选 / 作物失效 / 没种子', () {
      expect(
        gardenConfigError(
          rows: gardenConfigOf(null),
          plants: plants,
          seedCount: (_) => 9,
        ),
        '至少给一块地选个种子',
      );
      expect(
        gardenConfigError(
          rows: gardenConfigOf(<String, Object?>{
            'rows': <Object?>[
              <String, Object?>{'pos': 0, 'plantId': 123},
            ],
          }),
          plants: plants,
          seedCount: (_) => 9,
        ),
        contains('已失效'),
      );
      expect(
        gardenConfigError(
          rows: gardenConfigOf(<String, Object?>{
            'rows': <Object?>[
              <String, Object?>{'pos': 0, 'plantId': 180000001},
            ],
          }),
          plants: plants,
          seedCount: (_) => 0,
        ),
        contains('种子一个都没有'),
      );
      expect(
        gardenConfigError(
          rows: gardenConfigOf(<String, Object?>{
            'rows': <Object?>[
              <String, Object?>{'pos': 0, 'plantId': 180000001},
            ],
          }),
          plants: plants,
          seedCount: (_) => 3,
        ),
        isNull,
      );
    });

    test('种子数读不到背包 → null（判不了，不当成 0）', () {
      expect(gardenSeedCountOf(null, plants.first), isNull);
      // 没给 Prop 表 → 退回表里的 seedPropId（老口径）。
      expect(
        gardenSeedCountOf((id) => id == '50516521' ? 7 : 0, plants.first),
        7,
      );
      // 给了 Prop 表 → 按**真实种子 id**（101033000+order）查。
      expect(
        gardenSeedCountOf(
          (id) => id == '101033001' ? 2 : 0,
          plants.first,
          propTable: const {
            '101033001': {'name': '经验瑶草种子'},
          },
        ),
        2,
      );
    });
  });
}

/// 测试里读一个 map 字段（避免把 `core/util` 的 asInt 拖进来当公共 API）。
int asIntOf(Object? map, String key) =>
    map is Map ? (map[key] is num ? (map[key] as num).toInt() : 0) : 0;
