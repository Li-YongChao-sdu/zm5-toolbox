import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/feather.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/save_state.dart';
import 'package:zm5/tasks/daily_task.dart';

/// 羽毛洗练回包 → 存档镜像（官方 `WingProxy` + `FeatherSureMediator`）。
///
/// * 免费档 `needReplace == false`：服务端直接替换，镜像立刻写新的；
/// * 其余：先记待确认，`featherSureRest` 的 `replace` 决定写新的还是保留旧的；
/// * 写回时保留原孔位 `pos`。
void main() {
  final clock = FakeClock(DateTime(2026, 10, 21, 12));

  Map<String, Object?> baseInfo() => <String, Object?>{
    'serverTime': DateTime(2026, 10, 21, 12).millisecondsSinceEpoch,
    'p1': <String, Object?>{
      'name': '悟空',
      'level': 30,
      'equipments': <String, Object?>{
        'wing': <String, Object?>{
          // 服务端原生存档：孔位是 Map 的键，条目里没有 pos。
          'inlay': <String, Object?>{
            '2': <String, Object?>{
              'entityId': 'e1',
              'id': '160000002',
              'type': 'feather',
              'atk': 10,
              'critical': 20,
            },
          },
        },
      },
    },
    'bag': <String, Object?>{
      'feather': <String, Object?>{
        'e1': <String, Object?>{
          'entityId': 'e1',
          'id': '160000002',
          'atk': 10,
          'critical': 20,
        },
      },
    },
  };

  Object? entryBody([Map<String, Object?>? info]) => <String, Object?>{
    'code': 200,
    'info': info ?? baseInfo(),
  };

  const authBody = <String, Object?>{
    'code': 200,
    'user': <String, Object?>{'ticket': 0, 'yuanbao': 0, 'jingshu': 0},
  };

  SaveState entered() =>
      SaveState(clock)..enter(0, entryBody(), authBody: authBody);

  Map<String, Object?> inlay(SaveState s) =>
      (((((s.info!['p1'] as Map)['equipments'] as Map)['wing'] as Map)['inlay']
              as Map)['2'])
          as Map<String, Object?>;

  Map<String, Object?> bagEntry(SaveState s) =>
      (((s.info!['bag'] as Map)['feather'] as Map)['e1'])
          as Map<String, Object?>;

  Map<String, Object?> candidate({int atk = 62}) => <String, Object?>{
    'entityId': 'e1',
    'id': '160000002',
    'atk': atk,
    'critical': 20,
  };

  group('applyResponse 羽毛洗练', () {
    test('needReplace=true：确认前不写；replace=false 保留旧值', () {
      final s = entered();
      s.applyResponse(
        'scene.wingHandler.featherVIPRest',
        <String, Object?>{
          'code': 200,
          'needReplace': true,
          'feather': candidate(),
          'everyDaySetting': <String, Object?>{'featherResetNum': 1},
        },
        request: <String, Object?>{
          'entityId': 'e1',
          'lock': <String>[],
          'index': 0,
        },
      );
      expect(inlay(s)['atk'], 10, reason: '确认前不能提前改镜像');
      expect(bagEntry(s)['atk'], 10);
      expect(((s.info!['everyDaySetting'] as Map)['featherResetNum']), 1);

      s.applyResponse(
        'scene.wingHandler.featherSureRest',
        <String, Object?>{'code': 200},
        request: <String, Object?>{'entityId': 'e1', 'replace': false},
      );
      expect(inlay(s)['atk'], 10);
      expect(inlay(s).containsKey('pos'), isFalse, reason: '原生 inlay 不写内部 pos');
      expect(
        ownedFeathersOf(s.info!).feathers.single.pos,
        2,
        reason: '保留原孔位（Map 的键）',
      );
    });

    test('needReplace=true + replace=true：写新值，保留 pos', () {
      final s = entered();
      s.applyResponse(
        'scene.wingHandler.featherVIPRest',
        <String, Object?>{
          'code': 200,
          'needReplace': true,
          'feather': candidate(atk: 65),
        },
        request: <String, Object?>{'entityId': 'e1'},
      );
      s.applyResponse(
        'scene.wingHandler.featherSureRest',
        <String, Object?>{'code': 200},
        request: <String, Object?>{'entityId': 'e1', 'replace': true},
      );
      expect(inlay(s)['atk'], 65);
      expect(inlay(s).containsKey('pos'), isFalse);
      expect(bagEntry(s)['atk'], 65);
      final f = ownedFeathersOf(s.info!).feathers.single;
      expect(f.attrValue('atk'), 65);
      expect(f.pos, 2);
    });

    test('needReplace=false：服务端已直接替换，镜像立刻写', () {
      final s = entered();
      s.applyResponse(
        'scene.wingHandler.featherVIPRest',
        <String, Object?>{
          'code': 200,
          'needReplace': false,
          'feather': candidate(atk: 50),
        },
        request: <String, Object?>{'entityId': 'e1'},
      );
      expect(inlay(s)['atk'], 50);
      expect(bagEntry(s)['atk'], 50);
    });
  });

  group('已镶嵌羽毛解析缓存', () {
    test('镜像没变 → 两次 buildContext 复用同一份列表；洗完回包后重建并反映新值', () {
      final s = entered();
      DailyContext ctx() => s.buildContext(
            slotInfo: SlotInfo(index: 0),
            catalog: FunctionOpenCatalog(),
            hasStudent: false,
          );

      final before = ctx();
      expect(before.feathers.single.attrValue('atk'), 10);
      expect(identical(ctx().feathers, before.feathers), isTrue,
          reason: '同一份镜像 → 不再重新解析翅膀镶嵌');

      // 免费档 needReplace=false：服务端已直接替换 → 镜像立刻写新值。
      s.applyResponse(
        'scene.wingHandler.featherVIPRest',
        <String, Object?>{
          'code': 200,
          'needReplace': false,
          'feather': candidate(atk: 50),
        },
        request: <String, Object?>{'entityId': 'e1'},
      );

      final after = ctx();
      expect(after.feathers.single.attrValue('atk'), 50);
      expect(identical(after.feathers, before.feathers), isFalse,
          reason: '回包经 `_bump` 置空缓存 → 下一次读重新解析');
    });

    test('分解羽毛回包：featherEntityId 那根从背包删掉（官方本地 CMD_CONSUME_ITEM）',
        () {
      final s = entered();
      expect(((s.info!['bag'] as Map)['feather'] as Map).containsKey('e1'),
          isTrue);
      s.applyResponse(
        'scene.wingHandler.discard',
        <String, Object?>{'code': 200, 'featherEntityId': 'e1'},
        request: <String, Object?>{'entityId': 'e1'},
      );
      expect(((s.info!['bag'] as Map)['feather'] as Map).containsKey('e1'),
          isFalse,
          reason: '服务端不回整包，客户端必须自己扣，否则下次还会挑中它');
    });
  });
}
