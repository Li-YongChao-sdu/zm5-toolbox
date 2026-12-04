import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/gem_inlay.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/gem_inlay.dart';
import 'package:zm5/tasks/task.dart';

/// 宝石镶嵌任务（2026-11-10）：只镶 1p；高战力模式可精确从 2p 搬一颗。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const hp2 = '101201002';

  final tables = <String, Object?>{
    'Equipment': <String, Object?>{
      '110000001': <String, Object?>{
        'id': '110000001',
        'name': '头盔',
        'part': 'helmet',
        'type': 'equipment',
        'hole': '2;2',
      },
      '110000002': <String, Object?>{
        'id': '110000002',
        'name': '衣服',
        'part': 'armor',
        'type': 'equipment',
        'hole': '2;2',
      },
    },
    'Prop': <String, Object?>{
      hp2: <String, Object?>{
        'id': hp2,
        'name': '2级生命石',
        'nameType': '宝石',
        'propType': 1201,
        'quality': 2,
        'attributeV1': 'hpMax',
        'attributeV2': '20',
      },
    },
  };

  Object? tableOf(String name) => tables[name];

  Map<String, Object?> p1Node({Map<String, Object?>? inlay}) =>
      <String, Object?>{
        'entityId': 'e1',
        'id': '110000001',
        'inlay': inlay ?? <String, Object?>{},
      };

  Map<String, Object?> infoWith({
    Map<String, Object?>? p1Inlay,
    Map<String, Object?>? p2Inlay,
    int loose = 1,
  }) =>
      <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            if (loose > 0)
              hp2: <String, Object?>{'id': hp2, 'count': loose},
          },
        },
        'p1': <String, Object?>{
          'equipments': <String, Object?>{'helmet': p1Node(inlay: p1Inlay)},
        },
        if (p2Inlay != null)
          'p2': <String, Object?>{
            'equipments': <String, Object?>{
              'armor': <String, Object?>{
                'entityId': 'e2',
                'id': '110000002',
                'inlay': p2Inlay,
              },
            },
          },
      };

  DailyContext ctxOf(
    Map<String, Object?> info, {
    bool gemAlgo = false,
  }) =>
      DailyContext(
        slot: SlotInfo(
          index: 0,
          slotSettings: SlotSettings(gemAlgo: gemAlgo),
        ),
        serverTime: DateTime(2026, 11, 10, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: tableOf,
        rawInfo: info,
        gemAlgoEnabled: gemAlgo,
      );

  final taskInfo = DailyTaskInfo(
    type: 'gem_inlay',
    title: '宝石镶嵌',
    description: '',
    group: '操作',
    routes: const <String>[kGemInlayRoute, kGemInlayUninlayRoute],
    params: const <TaskParam>[],
    executabilityRules: const <String>['gemInlayGate'],
  );

  group('四态', () {
    test('没有在穿装备 → 不可执行', () {
      final o = GemInlayRule().gate(
        ctxOf(<String, Object?>{
          'bag': <String, Object?>{'item': <String, Object?>{}},
          'p1': <String, Object?>{'equipments': <String, Object?>{}},
        }),
        taskInfo,
      )!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, '没有可镶嵌的装备');
    });

    test('装备没有宝石孔 → 不可执行', () {
      final noHole = <String, Object?>{
        'Equipment': <String, Object?>{
          '110000001': <String, Object?>{
            'id': '110000001',
            'name': '头盔',
            'part': 'helmet',
            'type': 'equipment',
            'hole': '-1',
          },
        },
        'Prop': tables['Prop'],
      };
      final ctx = DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 11, 10, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: (t) => noHole[t],
        rawInfo: infoWith(),
      );
      final o = GemInlayRule().gate(ctx, taskInfo)!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, '没有对应宝石孔');
    });

    test('背包有能镶的宝石 → 可执行 · N 颗可镶', () {
      final o = GemInlayRule().gate(ctxOf(infoWith()), taskInfo)!;
      expect(o.verdict, Verdict.pass);
      expect(o.suffix, '1 颗可镶');
      expect(o.hasDetail, isTrue);
    });

    test('已经最优 → 已完成', () {
      final o = GemInlayRule().gate(
        ctxOf(infoWith(p1Inlay: <String, Object?>{'0': hp2}, loose: 0)),
        taskInfo,
      )!;
      expect(o.verdict, Verdict.done);
      expect(o.suffix, '已是最优');
    });
  });

  group('真跑', () {
    test('把背包宝石镶进 1p 空孔，日志写清颗数与战力', () async {
      final info = infoWith();
      final calls = <Map<String, Object?>>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          final b = body is Map
              ? body.cast<String, Object?>()
              : const <String, Object?>{};
          calls.add(<String, Object?>{'route': route, ...b});
          if (route == kGemInlayRoute) {
            final node = ((info['p1'] as Map)['equipments'] as Map)['helmet']
                as Map;
            final inlay = node['inlay'] as Map;
            inlay['${b['i']}'] = '${b['itemId']}';
            (info['bag'] as Map)['item'] = <String, Object?>{};
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tableOf,
        saveInfo: () => info,
        params: <String, Object?>{
          'cfg': <String, Object?>{'mode': kGemInlayModeHighPower},
        },
      );

      final r = await runGemInlay(ctx);
      expect(r.ok, isTrue, reason: r.message);
      expect(calls, hasLength(1));
      expect(calls.single['route'], kGemInlayRoute);
      expect(calls.single['entityId'], 'e1');
      expect(calls.single['i'], 0);
      expect(calls.single['itemId'], hp2);
      expect(r.message, contains('镶嵌 1 颗'));
      expect(r.message, contains('战力 +20'));
    });

    test('宝石算法开着：从 2p 精确卸下那一颗，再镶到 1p', () async {
      final info = infoWith(
        p2Inlay: <String, Object?>{'0': hp2},
        loose: 0,
      );
      final calls = <Map<String, Object?>>[];
      final ctx = TaskContext(
        onRequest: (route, body) async {
          final b = body is Map
              ? body.cast<String, Object?>()
              : const <String, Object?>{};
          calls.add(<String, Object?>{'route': route, ...b});
          if (route == kGemInlayUninlayRoute) {
            final equip = '${b['entityId']}' == 'e2'
                ? ((info['p2'] as Map)['equipments'] as Map)['armor'] as Map
                : ((info['p1'] as Map)['equipments'] as Map)['helmet'] as Map;
            (equip['inlay'] as Map)['${b['i']}'] = null;
          } else if (route == kGemInlayRoute) {
            final node = ((info['p1'] as Map)['equipments'] as Map)['helmet']
                as Map;
            (node['inlay'] as Map)['${b['i']}'] = '${b['itemId']}';
          }
          return <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        tables: tableOf,
        saveInfo: () => info,
        gemAlgoEnabled: true,
        bagWarehouseEnabled: false,
        params: <String, Object?>{
          'cfg': <String, Object?>{'mode': kGemInlayModeHighPower},
        },
      );

      final r = await runGemInlay(ctx);
      expect(r.ok, isTrue, reason: r.message);
      expect(
        calls.map((c) => c['route']).toList(),
        <String>[kGemInlayUninlayRoute, kGemInlayRoute],
      );
      expect(calls.first['entityId'], 'e2');
      expect(calls.first['i'], 0);
      expect(calls.last['entityId'], 'e1');
      expect(calls.last['itemId'], hp2);
      expect(r.message, contains('卸下 1 颗'));
    });
  });
}
