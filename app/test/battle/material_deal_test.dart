import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/material_deal.dart';
import 'package:zm5/domain/exchange_index.dart' show PropExchangeIndex;

import 'package:zm5/gameinfo/service.dart';

import '../gameinfo/local_config.dart';

void main() {
  group('isUpgradeMaterialId', () {
    test('部位/草/矿/布都算进阶材料', () {
      expect(isUpgradeMaterialId('101006001'), isTrue); // 部位 1006
      expect(isUpgradeMaterialId('101002000'), isTrue); // 草 1002
      expect(isUpgradeMaterialId('101003011'), isTrue); // 矿 1003
      expect(isUpgradeMaterialId('101004001'), isTrue); // 布 1004
    });
    test('强化石与非材料不算', () {
      expect(isUpgradeMaterialId('101005001'), isFalse); // 强化石 1005
      expect(isUpgradeMaterialId('101009001'), isFalse); // 回元露 1009
      expect(isUpgradeMaterialId('abc'), isFalse);
    });
  });

  group('upgradeMaterialsFromGained', () {
    test('只挑 item| 下的进阶材料', () {
      final out = upgradeMaterialsFromGained(<String, int>{
        'item|101006001': 3, // 部位
        'item|101004001': 2, // 布
        'item|101005001': 9, // 强化石（排除）
        'coin|spirit': 100, // 非 item
        'item|101009001': 1, // 回元露（排除）
      });
      expect(out.keys, <String>['101006001', '101004001']);
      expect(out['101006001'], 3);
      expect(out['101004001'], 2);
    });
  });

  group('sellUpgradeMaterials', () {
    test('每种材料一条 sellObject、带 count', () async {
      final calls = <Map<String, Object?>>[];
      Future<Object?> req(String route, Object? body) async {
        expect(route, 'scene.itemHandler.sellObject');
        calls.add(body as Map<String, Object?>);
        return <String, Object?>{'code': 200};
      }

      final r = await sellUpgradeMaterials(req, <String, int>{
        '101006001': 3,
        '101004001': 2,
      });
      expect(r.soldKinds, 2);
      expect(r.soldCount, 5);
      expect(r.failedKinds, 0);
      expect(calls, <Map<String, Object?>>[
        <String, Object?>{'count': 3, 'type': 'item', 'id': '101006001'},
        <String, Object?>{'count': 2, 'type': 'item', 'id': '101004001'},
      ]);
    });

    test('失败的材料计数、不抛出', () async {
      Future<Object?> req(String route, Object? body) async {
        final id = (body as Map)['id'];
        return <String, Object?>{'code': id == '101006001' ? 500 : 200};
      }

      final r = await sellUpgradeMaterials(req, <String, int>{
        '101006001': 3,
        '101004001': 2,
      });
      expect(r.soldKinds, 1);
      expect(r.soldCount, 2);
      expect(r.failedKinds, 1);
    });
  });

  Object? fakeTables(String name) {
    if (name == 'PropExchange') {
      return <String, Object?>{
        '101006001': <String, Object?>{'id': 50502961, 'type': 2, 'level': 201},
        '101006004': <String, Object?>{'id': 50502964, 'type': 2, 'level': 204},
        '101002001': <String, Object?>{'id': 50501001, 'type': 5, 'level': 301},
        '101002002': <String, Object?>{'id': 50501002, 'type': 5, 'level': 304},
        '101002003': <String, Object?>{'id': 50501003, 'type': 5, 'level': 307},
        // 止血草：无 type/level，不参与兑换。
        '101002000': <String, Object?>{'id': 50501000},
      };
    }
    if (name == 'EquAdvance') {
      return <String, Object?>{
        '110107001': <String, Object?>{
          'id': 110107001,
          'name': '凌云袍',
          'targetId': 110107011,
          'consume_subType': '101006001',
        },
        '110107011': <String, Object?>{
          'id': 110107011,
          'name': '化气凌云袍',
          'targetId': 110207001,
          'consume_subType': '101006004',
        },
        '110707041': <String, Object?>{
          'id': 110707041,
          'name': '天玑锦衣',
          'targetId': 110707051,
          'consume_subType': '101006076',
        },
      };
    }
    if (name == 'Equipment') {
      return <String, Object?>{
        '110107011': <String, Object?>{'id': 110107011, 'name': '化气凌云袍'},
        '110207001': <String, Object?>{'id': 110207001, 'name': '破风流金袍'},
        '110707051': <String, Object?>{'id': 110707051, 'name': '天璇锦衣'},
      };
    }
    return null;
  }

  group('PropExchangeIndex', () {
    test('subType→type/level；type 下按 level 升序定位阶段', () {
      final idx = PropExchangeIndex.fromTables(fakeTables);
      expect(idx.isEmpty, isFalse);
      expect(idx.entryOf(101006004), (type: 2, level: 204));
      expect(idx.entryOf(101002000), isNull); // 止血草
      expect(idx.stageCount(5), 3); // 草有 3 个阶段
      expect(idx.targetAt(2, 1), (level: 201, sub: 101006001));
      expect(idx.targetAt(5, 2), (level: 304, sub: 101002002));
      expect(idx.targetAt(5, 9), isNull); // 阶段越界
    });

    test('无配置源时为空索引', () {
      final idx = PropExchangeIndex.fromTables((_) => null);
      expect(idx.isEmpty, isTrue);
    });
  });

  group('StageCatalog', () {
    test('防具材料阶段 → 套名（取目标装备名，去后缀，固定角色07）', () {
      final cat = StageCatalog.fromTables(fakeTables);
      expect(cat.nameOf(1), '化气'); // 001 把凌云做成化气凌云 → 显示「化气」
      expect(cat.nameOf(2), '破风'); // 004 把化气凌云做成破风流金 → 显示「破风」
      expect(cat.nameOf(26), '天璇'); // 076 把天玑做成天璇
    });
    test('无配置时为空', () {
      expect(StageCatalog.fromTables((_) => null).count, 0);
    });
  });

  group('exchangeUpgradeMaterials', () {
    test('高阶段换低阶段：body 正确、明细返回', () async {
      final idx = PropExchangeIndex.fromTables(fakeTables);
      final calls = <Map<String, Object?>>[];
      Future<Object?> req(String route, Object? body) async {
        expect(route, 'scene.itemHandler.propExchange');
        calls.add(body as Map<String, Object?>);
        return <String, Object?>{'code': 200};
      }

      final r = await exchangeUpgradeMaterials(
        req,
        <String, int>{'101002003': 4, '101006004': 1},
        idx,
        1,
      );
      expect(r.exchangedKinds, 2);
      expect(r.exchangedCount, 5);
      expect(r.failedKinds, 0);
      expect(r.skippedKinds, 0);
      expect(calls, <Map<String, Object?>>[
        <String, Object?>{'tId': 101002001, 'sId': 101002003, 'num': 4},
        <String, Object?>{'tId': 101006001, 'sId': 101006004, 'num': 1},
      ]);
      expect(r.exchanged.map((x) => x.tSub), [101002001, 101006001]);
    });

    test('低阶段/已是目标/不参与兑换 → 跳过', () async {
      final idx = PropExchangeIndex.fromTables(fakeTables);
      Future<Object?> req(String route, Object? body) async =>
          <String, Object?>{'code': 200};
      final r = await exchangeUpgradeMaterials(
        req,
        <String, int>{
          '101002001': 2, // 阶段1，目标阶段2 → 源比目标低，跳过
          '101002002': 3, // 目标阶段2 且本就是阶段2 → 跳过
          '101002000': 5, // 止血草不参与 → 跳过
        },
        idx,
        2,
      );
      expect(r.exchangedKinds, 0);
      expect(r.skippedKinds, 3);
    });

    test('失败计数、不抛出', () async {
      final idx = PropExchangeIndex.fromTables(fakeTables);
      Future<Object?> req(String route, Object? body) async =>
          <String, Object?>{'code': 500};
      final r = await exchangeUpgradeMaterials(
        req,
        <String, int>{'101002003': 4},
        idx,
        1,
      );
      expect(r.failedKinds, 1);
      expect(r.exchangedKinds, 0);
    });
  });

  // 2026-11-02 用户报的错位：选「神将」（第 20 阶），实际换成了羲和环（第 10 阶）。
  // 根因是执行层把阶段号写死 `clamp(1, 10)`。这两组测试各钉一头：
  // 上面钉「阶段号怎么归一化」，下面用真配置钉「第 20 阶到底是哪些材料」。
  group('阶段号归一化', () {
    test('上限只认配置：第 20 阶不会被压成第 10 阶', () {
      expect(clampExchangeStage(20, 27), 20, reason: '神将 = 第 20 阶，必须原样传下去');
      expect(clampExchangeStage(27, 27), 27);
      expect(clampExchangeStage(99, 27), 27, reason: '越界才压到配置最大阶段');
      expect(clampExchangeStage(0, 27), 1);
      expect(clampExchangeStage(-3, 27), 1);
      expect(clampExchangeStage(5, 0), 1, reason: '没配置时退化成第 1 阶');
    });

    test('maxStages = 各 type 里的最大阶段数；空索引 0', () {
      expect(PropExchangeIndex.fromTables(fakeTables).maxStages, 3); // 草 3 阶
      expect(PropExchangeIndex.fromTables((_) => null).maxStages, 0);
    });
  });

  group('真表回归：选「神将」= 第 20 阶材料，不是羲和', () {
    late GameInfoService config;
    setUpAll(() async {
      config = await loadLocalConfig();
    });
    Object? realTables(String name) => config.table(name);

    test('StageCatalog：第 20 阶的套名就是「神将」', () {
      final cat = StageCatalog.fromTables(realTables);
      expect(cat.count, 27);
      expect(cat.nameOf(20), '神将');
    });

    test('PropExchangeIndex：第 20 阶是 058/059/060；羲和环 030 是第 10 阶', () {
      final idx = PropExchangeIndex.fromTables(realTables);
      expect(idx.maxStages, 27, reason: '阶段上限必须来自配置，不是写死的 10');
      expect(idx.targetAt(2, 20)?.sub, 101006058);
      expect(idx.targetAt(3, 20)?.sub, 101006059);
      expect(idx.targetAt(4, 20)?.sub, 101006060);
      expect(idx.targetAt(4, 10)?.sub, 101006030, reason: '羲和环 = 第 10 阶');
    });
  });
}
