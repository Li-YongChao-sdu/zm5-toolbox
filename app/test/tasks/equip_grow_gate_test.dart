import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/daily_registry.dart';
import 'package:zm5/tasks/service/executability_engine.dart';

/// 装备养成门槛（原「装备洗练」门槛，2026-11-07 合并后归到 `equip_grow`）：
/// 看穿戴 + `EquReset` 材料够不够。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  const equipId = '110000001';
  const strongId = '110000002';
  const materialId = '101002001';

  /// 战力权重（`equipmentPowerOf` 取第 1 行）；只给 hpMax 一项就够比较大小。
  final powerTable = <String, Object?>{
    '1': <String, Object?>{'hpMax': 1},
  };
  final equipmentTable = <String, Object?>{
    equipId: <String, Object?>{
      'type': 'equipment',
      'name': '甲',
      'part': 'hat',
    },
    strongId: <String, Object?>{
      'type': 'equipment',
      'name': '强甲',
      'part': 'hat',
    },
  };
  final equResetTable = <String, Object?>{
    equipId: <String, Object?>{
      'consume_subType': materialId,
      'consume_count': '2',
    },
  };

  DailyContext ctx(Object? rawInfo) => DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 11, 5, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        vipLevel: 0,
        spirit: 0,
        spiritKnown: true,
        inUnion: false,
        everyDay: const {},
        everyWeek: const {},
        shopBuy: null,
        tables: (t) => switch (t) {
          'Equipment' => equipmentTable,
          'EquReset' => equResetTable,
          'PowerAttribute' => powerTable,
          _ => null,
        },
        panel: null,
        rawInfo: rawInfo,
        bagCount: (id) => bagItemCount(rawInfo, id),
      );

  Map<String, Object?> infoWith({
    bool worn = true,
    int wornHp = 1,
    int material = 0,
    String? bagEquipId,
    int bagHp = 1,
  }) => <String, Object?>{
        'p1': <String, Object?>{
          'charId': '1001',
          'equipments': <String, Object?>{
            if (worn)
              'hat': <String, Object?>{
                'id': equipId,
                'entityId': 'e1',
                'hpMax': wornHp,
              },
          },
        },
        'bag': <String, Object?>{
          'item': <String, Object?>{
            'm': <String, Object?>{'id': materialId, 'count': material},
          },
          if (bagEquipId != null)
            'equip': <String, Object?>{
              'b1': <String, Object?>{
                'id': bagEquipId,
                'entityId': 'b1',
                'hpMax': bagHp,
              },
            },
        },
      };

  group('装备穿戴 equip_wear', () {
    test('没穿装备、背包里有 → 可执行「1 件可穿」', () {
      // 用户 2026-11-09：穿戴的本意是「没穿就穿上，穿了才比战力」。
      final info = dailyTaskRegistry['equip_wear']!();
      final r = engine.evaluate(
        info,
        ctx(infoWith(worn: false, bagEquipId: equipId)),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.suffix, '1 件可穿');
    });

    test('没穿装备、背包里也没有 → 不可执行「背包里没有可穿装备」', () {
      final info = dailyTaskRegistry['equip_wear']!();
      final r = engine.evaluate(info, ctx(infoWith(worn: false)));
      expect(r.executable, isFalse);
      expect(r.reasons.single, '背包里没有可穿装备');
    });

    test('已穿、背包里同战力 → 已完成「已是最强」', () {
      final info = dailyTaskRegistry['equip_wear']!();
      final r = engine.evaluate(
        info,
        ctx(infoWith(wornHp: 10, bagEquipId: equipId, bagHp: 10)),
      );
      expect(r.completed, isTrue);
      expect(r.suffix, '已是最强');
    });

    test('已穿、背包里有更强 → 可执行「1 件可换」', () {
      final info = dailyTaskRegistry['equip_wear']!();
      final r = engine.evaluate(
        info,
        ctx(infoWith(wornHp: 1, bagEquipId: strongId, bagHp: 100)),
      );
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
      expect(r.suffix, '1 件可换');
    });
  });

  group('装备强化 / 进阶：槽空只看在穿（用户 2026-11-09）', () {
    test('强化：槽空 + 背包里有装备 → 不可执行「没有在穿装备」', () {
      final info = dailyTaskRegistry['equip_strengthen']!();
      final r = engine.evaluate(
        info,
        ctx(infoWith(worn: false, bagEquipId: equipId)),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '没有在穿装备');
    });

    test('进阶：槽空 + 背包里有装备 → 不可执行「没有在穿装备」', () {
      final info = dailyTaskRegistry['equip_advance']!();
      final r = engine.evaluate(
        info,
        ctx(infoWith(worn: false, bagEquipId: equipId)),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '没有在穿装备');
    });
  });

  group('装备洗练 equip_wash', () {
    test('注册表挂上 equipWash', () {
      final info = dailyTaskRegistry['equip_wash']!();
      expect(info.executabilityRules, contains('equipWash'));
    });

    test('槽空 → 不可执行「没有在穿装备」', () {
      final info = dailyTaskRegistry['equip_wash']!();
      final r = engine.evaluate(info, ctx(infoWith(worn: false, material: 9)));
      expect(r.executable, isFalse);
      expect(r.reasons.single, '没有在穿装备');
    });

    test('槽空但背包里有装备 → 不可执行「没有在穿装备」（只看在穿，用户 2026-11-09）', () {
      final info = dailyTaskRegistry['equip_wash']!();
      final r = engine.evaluate(
        info,
        ctx(infoWith(worn: false, material: 2, bagEquipId: equipId)),
      );
      expect(r.executable, isFalse);
      expect(r.reasons.single, '没有在穿装备');
    });

    test('有穿戴且材料够 → 可执行', () {
      final info = dailyTaskRegistry['equip_wash']!();
      final r = engine.evaluate(info, ctx(infoWith(material: 2)));
      expect(r.executable, isTrue, reason: r.reasons.join(';'));
    });

    test('有穿戴但材料不足 → 不可执行', () {
      final info = dailyTaskRegistry['equip_wash']!();
      final r = engine.evaluate(info, ctx(infoWith(material: 1)));
      expect(r.executable, isFalse);
      expect(r.reasons.single, '洗练材料不足');
    });
  });
}
