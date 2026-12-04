import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/bag.dart' show kRouteBagToWarehouse;
import 'package:zm5/domain/dungeon_bag.dart';
import 'package:zm5/tasks/dungeon_run.dart';
import 'package:zm5/tasks/task.dart';

/// **刷图的背包-仓库腾位**（2026-11-09 用户报）。
///
/// 原话：「我在一键精英，但是中途提示材料背包剩 4 格，需 5 格，我开启了
/// 背包-仓库算法，但是仍然还提示这个。当前是不是背包-仓库算法没有接全？」
///
/// 根因：腾位（`makeRoom`）接在了引擎的 `_storeForStep`，但精英声明的是
/// `BagRewards.deferred()` → 引擎那层永远不触发；刷图自己的三处背包检查
/// （跑前预检 / 轮边界 / 翻牌挂起）也都不调腾位。本文件钉住修复后的行为：
///
/// 1. 跑前预检不够 → 先 `bagToWarehouse` 腾位 → 重判放行（白名单里的还魂丹不动）；
/// 2. 仓库也满 → 照旧跳过，文案说明「腾不出格子」，一个进本包不发；
/// 3. 开关关着 → 行为与修复前一致（直接跳过）；
/// 4. 轮边界实测放不下 → 腾位后接着跑，不挂起打扰用户；
/// 5. 翻牌被拒 → 腾位后不打扰用户（能开背包的关仓库路由走得通）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const mid = 30090; // 精英样例关：bagLimit 材料预留 5 格
  const mat1 = '50500001'; // 掉落占格材料（Prop 表无 isConsume → 材料）
  const mat2 = '50500002';
  const revive = '101001001'; // 还魂丹（腾位白名单）

  Object? tables(String t) => switch (t) {
        'Dungeon' => <String, Object?>{
            '$mid': <String, Object?>{
              'id': mid,
              'name': '腾位样例',
              'isShowList': 1,
              'difficult': 1,
              'needLevel': 1,
              'prevId': '-1',
              'sceneId': 5,
              'closeType': 1,
              'dailyCountMax': 2,
              // 官方 `getHasEnoughBag` 口径：进本前材料袋要预留 5 格。
              'bagLimit': '-1;5;-1;-1',
            },
          },
        'Scene' => <String, Object?>{
            '5': <String, Object?>{'id': 5, 'name': '天宫'},
          },
        'DungeonGrade' => <String, Object?>{
            '$mid': <String, Object?>{
              'id': mid,
              'star_complete': 1,
              'star_time': 180,
              'star_hpPercent': 0.8,
            },
          },
        'Prop' => <String, Object?>{
            // `isConsume` 必须是数字：`bagClassOf` 认不出归属就不猜、不存。
            mat1: <String, Object?>{'id': 50500001, 'name': '星尘砂', 'isConsume': 0},
            mat2: <String, Object?>{'id': 50500002, 'name': '月华砂', 'isConsume': 0},
            revive: <String, Object?>{'id': 101001001, 'name': '还魂丹', 'isConsume': 0},
          },
        _ => null,
      };

  /// 存档：背包里有 [mat1]/[mat2]（可腾）+ [revive]（白名单）。
  Map<String, Object?> mirror() => <String, Object?>{
        'bag': <String, Object?>{
          'item': <String, Object?>{
            mat1: <String, Object?>{'id': mat1, 'count': 7},
            mat2: <String, Object?>{'id': mat2, 'count': 8},
            revive: <String, Object?>{'id': revive, 'count': 3},
          },
          'warehouseItem': <String, Object?>{},
          'itemBagMax': 60,
          'itemWarehouseMax': 300,
        },
      };

  /// 假服务端：`bagToWarehouse` 按真实语义落账（整条搬、并进仓库同种堆），
  /// 并把 [materialFree] 加 1（背包少一条占格）；[refuse] = 回「仓库已满」。
  ({
    TaskContext ctx,
    List<String> sent,
    Map<String, Object?> info,
  }) harness({
    required int materialFree,
    bool warehouse = true,
    bool refuseStore = false,
    Future<bool> Function(String title, String detail)? onBagFull,
  }) {
    final info = mirror();
    final sent = <String>[];
    var free = materialFree;
    final c = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        final bag = info['bag'] as Map;
        final items = bag['item'] as Map;
        final wh = bag['warehouseItem'] as Map;
        if (route == kRouteBagToWarehouse) {
          if (refuseStore) {
            return <String, Object?>{'code': 500, 'error': '仓库已满'};
          }
          final b = body is Map ? body.cast<String, Object?>() : const {};
          final id = '${b['itemId']}';
          final e = items.remove(id);
          if (e != null) {
            final cur = (wh[id] as Map?)?['count'] as int? ?? 0;
            wh[id] = <String, Object?>{
              'id': id,
              'count': cur + ((e['count'] as int?) ?? 0),
            };
            free++;
          }
          return <String, Object?>{'code': 200};
        }
        if (route.endsWith('getCard')) {
          return <String, Object?>{
            'code': 200,
            'items': <Object?>['50500003'],
          };
        }
        if (route.endsWith('turnCard')) {
          // 免费牌照单全收（code 200 由兜底分支返回）。
        }
        return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      tables: tables,
      params: <String, Object?>{'mid': mid, 'times': 1, 'intervalSec': 0},
      saveInfo: () => info,
      bagFree: () => BagCells(material: free, consume: 9, equip: 9),
      bagWarehouseEnabled: warehouse,
      onBagFull: onBagFull,
    );
    return (ctx: c, sent: sent, info: info);
  }

  test('跑前预检不够 → 先腾位再重判，放行且还魂丹原地不动', () async {
    final h = harness(materialFree: 3); // 需 5 格，只剩 3 格
    final res = await DungeonRunTask().run(h.ctx);
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, isNot(contains('跳过')), reason: res.message);

    final storeAt = h.sent.indexOf(kRouteBagToWarehouse);
    final enterAt = h.sent.indexWhere((r) => r.endsWith('createSinglePlayerCopy'));
    expect(storeAt, greaterThanOrEqualTo(0));
    expect(enterAt, greaterThan(storeAt), reason: '先腾位、后进本：${h.sent}');

    final bag = (h.info['bag'] as Map)['item'] as Map;
    final wh = (h.info['bag'] as Map)['warehouseItem'] as Map;
    expect(bag.containsKey(mat1), isFalse, reason: '可腾的两条都进了仓库');
    expect(bag.containsKey(mat2), isFalse);
    expect(wh.containsKey(mat1), isTrue);
    expect(wh.containsKey(mat2), isTrue);
    expect(bag.containsKey(revive), isTrue,
        reason: '还魂丹在腾位白名单里，不许搬走');
    expect(wh.containsKey(revive), isFalse);
  });

  test('仓库也满 → 照旧跳过，文案说明腾不出，一个进本包不发', () async {
    final h = harness(materialFree: 3, refuseStore: true);
    final res = await DungeonRunTask().run(h.ctx);
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('需要预留【材料】背包 5 个格子'));
    expect(res.message, contains('腾不出格子'));
    expect(h.sent.where((r) => r.endsWith('createSinglePlayerCopy')), isEmpty,
        reason: '跳过就是什么都没干');
  });

  test('开关关着 → 不腾位，行为与修复前一致', () async {
    final h = harness(materialFree: 3, warehouse: false);
    final res = await DungeonRunTask().run(h.ctx);
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('需要预留【材料】背包 5 个格子'));
    expect(res.message, isNot(contains('腾不出格子')),
        reason: '没尝试腾位就没有这句');
    expect(h.sent.where((r) => r == kRouteBagToWarehouse), isEmpty);
  });

  test('轮边界实测放不下 → 腾位后接着跑，不挂起打扰用户', () async {
    // 第 1 轮结算掉 5 格（9→4）：下一轮按「实测最坏一次」判停 → 腾位救回。
    final info = mirror();
    final sent = <String>[];
    var free = 9;
    var round = 0;
    var paused = 0;
    final c = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        final bag = info['bag'] as Map;
        final items = bag['item'] as Map;
        final wh = bag['warehouseItem'] as Map;
        if (route == kRouteBagToWarehouse) {
          final b = body is Map ? body.cast<String, Object?>() : const {};
          final id = '${b['itemId']}';
          final e = items.remove(id);
          if (e != null) {
            final cur = (wh[id] as Map?)?['count'] as int? ?? 0;
            wh[id] = <String, Object?>{
              'id': id,
              'count': cur + ((e['count'] as int?) ?? 0),
            };
            free++;
          }
          return <String, Object?>{'code': 200};
        }
        if (route.endsWith('finishSingleCopy') && ++round == 1) {
          free = 4; // 本轮掉落吃掉 5 格
        }
        return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      tables: tables,
      params: <String, Object?>{'mid': mid, 'times': 2, 'intervalSec': 0},
      saveInfo: () => info,
      bagFree: () => BagCells(material: free, consume: 9, equip: 9),
      bagWarehouseEnabled: true,
      onBagFull: (title, detail) async {
        paused++;
        return true;
      },
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('2/2'), reason: res.message);
    expect(paused, 0, reason: '腾位成功就不该挂起');
    final storeAt = sent.indexOf(kRouteBagToWarehouse);
    final secondEnter = sent.lastIndexOf('scene.copyHandler.createSinglePlayerCopy');
    expect(storeAt, greaterThan(0));
    expect(secondEnter, greaterThan(storeAt), reason: '第二轮进本在腾位之后：$sent');
  });

  test('翻牌被拒 → 腾位后不打扰用户，剩余轮次照跑', () async {
    final info = mirror();
    final sent = <String>[];
    var free = 9;
    var turnCards = 0;
    var paused = 0;
    final c = TaskContext(
      onRequest: (route, body) async {
        sent.add(route);
        final bag = info['bag'] as Map;
        final items = bag['item'] as Map;
        final wh = bag['warehouseItem'] as Map;
        if (route == kRouteBagToWarehouse) {
          final b = body is Map ? body.cast<String, Object?>() : const {};
          final id = '${b['itemId']}';
          final e = items.remove(id);
          if (e != null) {
            final cur = (wh[id] as Map?)?['count'] as int? ?? 0;
            wh[id] = <String, Object?>{
              'id': id,
              'count': cur + ((e['count'] as int?) ?? 0),
            };
            free++;
          }
          return <String, Object?>{'code': 200};
        }
        if (route.endsWith('getCard')) {
          return <String, Object?>{
            'code': 200,
            'items': <Object?>['50500003'],
          };
        }
        if (route.endsWith('turnCard')) {
          turnCards++;
          if (turnCards == 1) {
            free = 0; // 翻牌那一刻背包满
            return <String, Object?>{
              'code': 500,
              'error': '请预留1个材料背包格子',
            };
          }
        }
        return <String, Object?>{'code': 200, 'rnd': 1, 'drops': <Object?>[]};
      },
      sleep: (d) async {},
      log: Logger()..minLevel = LogLevel.error,
      tables: tables,
      params: <String, Object?>{'mid': mid, 'times': 2, 'intervalSec': 0},
      saveInfo: () => info,
      bagFree: () => BagCells(material: free, consume: 9, equip: 9),
      bagWarehouseEnabled: true,
      onBagFull: (title, detail) async {
        paused++;
        return true;
      },
    );
    final res = await DungeonRunTask().run(c);
    expect(res.ok, isTrue, reason: res.message);
    expect(res.message, contains('2/2'), reason: res.message);
    expect(turnCards, 2, reason: '腾位后第二轮照常翻牌');
    expect(paused, 0, reason: '腾位成功就不该挂起');
    expect((info['bag'] as Map)['item'] as Map, contains(revive),
        reason: '还魂丹原地不动');
  });
}
