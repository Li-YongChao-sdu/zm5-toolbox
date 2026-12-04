import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/mirror.dart';
import 'package:zm5/domain/wing.dart';

/// **翅膀回包 → 镜像**（2026-11-08，用户报「翅膀穿戴/进阶必须重登才正常」）。
///
/// 病根：`wingHandler.upgrade` / `putOnEquip(wing)` / `inlay` 三条回包都没写回
/// 镜像，同一次会话里后面的步骤看到的还是**进档那一刻**的状态：
/// * 解锁完 level 仍是 0 → 穿戴说「翅膀未解锁」、进阶按 0 级那一行算材料；
/// * 穿戴完 `p1.equipments.wing` 仍是空 → 羽毛镶嵌再穿一次 → 服务端「翅膀不存在!」。
///
/// 这组测试钉的是「回包一进来，镜像立刻是新状态」。
void main() {
  Map<String, Object?> info({
    Map<String, Object?>? wingBag,
    Map<String, Object?>? worn,
    List<String> featherBag = const <String>[],
  }) => <String, Object?>{
    'bag': <String, Object?>{
      'wing': wingBag ?? <String, Object?>{},
      'feather': <String, Object?>{
        for (final id in featherBag)
          id: <String, Object?>{'entityId': id, 'id': '160000001', 'atk': 5},
      },
    },
    'p1': <String, Object?>{
      'equipments': <String, Object?>{'wing': ?worn},
    },
  };

  Map<String, Object?> wingNode({
    required String entityId,
    int level = 0,
    Object? inlay,
  }) => <String, Object?>{
    'id': '150010001',
    'entityId': entityId,
    'level': level,
    'inlay': ?inlay,
  };

  group('applyWingUpdate：升级 / 进阶 / 镶嵌共用', () {
    test('解锁（背包里还没有）→ 按 entityId 落一条，level/entityId 都要有', () {
      final m = info();
      final ok = applyWingUpdate(
        m,
        wingNode(entityId: 'w1', level: 1),
        addIfMissing: true,
      );
      expect(ok, isTrue);
      final bag = (m['bag'] as Map)['wing'] as Map;
      expect((bag['w1'] as Map)['level'], 1);
      // 这两条就是线上 bug 的根：没有 entityId → 穿戴说「未解锁」；
      // level 还是 0 → 进阶按 0 级算材料。
      expect(wingOwnedOf(m, '150010001'), isTrue);
      expect(wingLevelOf(m, '150010001'), 1);
    });

    test('进阶（give 无 data 时只有 level 变）→ 就地更新那一条', () {
      final m = info(wingBag: {'w1': wingNode(entityId: 'w1', level: 1)});
      applyWingUpdate(m, wingNode(entityId: 'w1', level: 2));
      expect(wingLevelOf(m, '150010001'), 2);
      expect(
        ((m['bag'] as Map)['wing'] as Map).length,
        1,
        reason: '就地更新，不许变成两条',
      );
    });

    test('穿着的优先（官方先 p1 后 p2）：背包那条不动', () {
      final m = info(
        wingBag: {'w1': wingNode(entityId: 'w1', level: 1)},
        worn: wingNode(entityId: 'w1', level: 1),
      );
      applyWingUpdate(m, wingNode(entityId: 'w1', level: 3));
      final p1 = (((m['p1'] as Map)['equipments']) as Map)['wing'] as Map;
      expect(p1['level'], 3);
      final bag = ((m['bag'] as Map)['wing'] as Map)['w1'] as Map;
      expect(bag['level'], 1, reason: '官方 updateWingItemVo 命中穿戴即返回');
    });

    test('镶嵌 → inlay 写回', () {
      final m = info(
        worn: wingNode(entityId: 'w1', level: 1, inlay: <String, Object?>{}),
      );
      applyWingUpdate(m, wingNode(entityId: 'w1', level: 1, inlay: {
        '0': <String, Object?>{'entityId': 'f1', 'id': '160000001', 'atk': 9},
      }));
      final p1 = (((m['p1'] as Map)['equipments']) as Map)['wing'] as Map;
      expect((p1['inlay'] as Map)['0'], isA<Map>());
    });
  });

  group('applyWingPutOn：穿上翅膀', () {
    test('背包 → p1.equipments.wing', () {
      final m = info(wingBag: {'w1': wingNode(entityId: 'w1', level: 1)});
      final ok = applyWingPutOn(m, <String, Object?>{
        'entityId': 'w1',
        'type': 'wing',
        'index': 0,
      }, <String, Object?>{'code': 200, 'equipEntityId': 'w1'});
      expect(ok, isTrue);
      final p1 = (((m['p1'] as Map)['equipments']) as Map)['wing'] as Map;
      expect(p1['entityId'], 'w1');
      expect((m['bag'] as Map)['wing'] as Map, isEmpty);
    });

    test('换穿：旧翅膀回背包（否则它会凭空消失）', () {
      final m = info(
        wingBag: {'w1': wingNode(entityId: 'w1', level: 1)},
        worn: wingNode(entityId: 'w0', level: 2),
      );
      applyWingPutOn(m, <String, Object?>{
        'entityId': 'w1',
        'type': 'wing',
        'index': 0,
      }, <String, Object?>{
        'code': 200,
        'equipEntityId': 'w1',
        'oldEntityId': 'w0',
      });
      final p1 = (((m['p1'] as Map)['equipments']) as Map)['wing'] as Map;
      expect(p1['entityId'], 'w1');
      final bag = (m['bag'] as Map)['wing'] as Map;
      expect((bag['w0'] as Map)['level'], 2);
      expect(bag.containsKey('w1'), isFalse);
    });

    test('不是翅膀的 putOnEquip 一律不接（交给装备那份）', () {
      final m = info(wingBag: {'w1': wingNode(entityId: 'w1', level: 1)});
      expect(
        applyWingPutOn(m, <String, Object?>{
          'entityId': 'w1',
          'type': 'equipment',
          'index': 0,
        }, <String, Object?>{'code': 200, 'equipEntityId': 'w1'}),
        isFalse,
      );
    });
  });

  group('give 带 data：条目字段以 data 为准（官方 ItemVo.buildFromObject）', () {
    test('解锁回包 give[0].data → 背包条目带 entityId + level', () {
      final m = info();
      applyBagDelta((m['bag'] as Map).cast<String, Object?>(), <String, Object?>{
        'code': 200,
        'give': <Object?>[
          <String, Object?>{
            'type': 'wing',
            'subType': '150010001',
            'count': 1,
            'data': <String, Object?>{'id': '150010001', 'entityId': 'w7', 'level': 1},
          },
        ],
      });
      final bag = (m['bag'] as Map)['wing'] as Map;
      expect(bag.containsKey('w7'), isTrue, reason: '键要用 data.entityId');
      expect((bag['w7'] as Map)['level'], 1);
      expect((bag['w7'] as Map)['entityId'], 'w7');
      expect(
        (bag['w7'] as Map).containsKey('data'),
        isFalse,
        reason: '信封里的 data 不要再嵌一层',
      );
    });
  });

  group('wingPreTaskBlock 前置任务（不发包闸）', () {
    const wingId = '150010001';
    final wingTable = <String, Object?>{
      '${wingId}_2': <String, Object?>{'taskId': 1307},
      '${wingId}_3': <String, Object?>{'taskId': 0},
    };
    final taskTypeTable = <String, Object?>{
      '1307': <String, Object?>{'name': '驱逐青鸾'},
    };

    test('前置任务未完成（status != 3）→ 点名任务', () {
      final r = wingPreTaskBlock(
        wingTable: wingTable,
        taskTypeTable: taskTypeTable,
        questMap: <int, Object?>{1307: <String, Object?>{'status': 2}},
        wingId: wingId,
        level: 1,
      );
      expect(r, '需先完成驱逐青鸾');
    });

    test('任务名查不到时兜底任务号', () {
      final r = wingPreTaskBlock(
        wingTable: wingTable,
        taskTypeTable: <String, Object?>{},
        questMap: <int, Object?>{1307: <String, Object?>{'status': 2}},
        wingId: wingId,
        level: 1,
      );
      expect(r, '需先完成任务1307');
    });

    test('前置任务已完成（status == 3）→ 放行', () {
      final r = wingPreTaskBlock(
        wingTable: wingTable,
        taskTypeTable: taskTypeTable,
        questMap: <int, Object?>{1307: <String, Object?>{'status': 3}},
        wingId: wingId,
        level: 1,
      );
      expect(r, isNull);
    });

    test('该行无前置任务（taskId=0）→ 放行', () {
      final r = wingPreTaskBlock(
        wingTable: wingTable,
        taskTypeTable: taskTypeTable,
        questMap: <int, Object?>{},
        wingId: wingId,
        level: 2,
      );
      expect(r, isNull);
    });

    test('查不到下一级表行 → 放行（不凭空拦）', () {
      final r = wingPreTaskBlock(
        wingTable: wingTable,
        taskTypeTable: taskTypeTable,
        questMap: <int, Object?>{},
        wingId: wingId,
        level: 9,
      );
      expect(r, isNull);
    });
  });
}
