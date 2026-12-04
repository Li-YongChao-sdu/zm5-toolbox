import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/spend_catalog.dart';

void main() {
  Map<String, Object?> tables() => <String, Object?>{
        'Dungeon': <String, Object?>{
          '30060': <String, Object?>{
            'id': 30060,
            'dailyCountMax': 2,
            'consume_type': 'coin',
            'consume_subType': 'ticket',
            'consume_count': 100,
          },
          '1': <String, Object?>{
            'id': 1,
            'dailyCountMax': 268435455,
            'consume_type': '-1',
            'consume_subType': '-1',
            'consume_count': 268435455,
          },
          '40010': <String, Object?>{
            'id': 40010,
            'dailyCountMax': 268435455,
            'consume_type': '-1',
            'consume_subType': '-1',
            'consume_count': 268435455,
            'treasureShareId': 1400200,
          },
        },
        'DungeonGrade': <String, Object?>{
          '40010': <String, Object?>{'treasureShareId': 1400200},
        },
        'DungeonTreasureShare': <String, Object?>{
          '1400200': <String, Object?>{'purchaseTicket': 200},
        },
      };

  SpendRouteCatalog catalog({Set<String> guarded = const <String>{}}) =>
      SpendRouteCatalog(
        tables: (name) => tables()[name],
        guardedRoutes: guarded,
      );

  test('刷图：只有免费次数有限且 coin/ticket 的关卡需要预检', () {
    final c = catalog();
    expect(
      c.needsFreeAdmission(30060),
      isTrue,
      reason: '精英关每天 2 次，第 3 次会转 100 点券',
    );
    expect(c.needsFreeAdmission(1), isFalse, reason: '普通关无限次且不花点券');
    expect(c.needsFreeAdmission(999999), isFalse, reason: '配置表没有的关卡不猜');
    expect(c.createCost(30060), 100);
    expect(c.createCost(1), isNull);
  });

  test('明确收费：copyBuyCount 按单价 × 数量；宝箱次数按共享池单价', () {
    final c = catalog();
    expect(
      c.paidCost(
        'scene.copyHandler.copyBuyCount',
        <String, Object?>{'id': 30060, 'num': 2},
      ),
      200,
    );
    expect(
      c.paidCost('scene.copyHandler.copyBuyCount', <String, Object?>{'id': 1}),
      isNull,
    );
    expect(
      c.paidCost(
        'scene.copyHandler.buyDungeonTreasureCnt',
        <String, Object?>{'mid': 40010},
      ),
      200,
    );
  });

  test('分类：guard / WithTicket / _ticket 都算收费；create 是条件收费', () {
    final c = catalog(guarded: <String>{'scene.activityHandler.calendarReSignIn'});
    expect(
      c.kindOf('scene.activityHandler.calendarReSignIn'),
      SpendRouteKind.paid,
    );
    expect(
      c.kindOf('scene.arenaHandler.beginArenaBattleWithTicket'),
      SpendRouteKind.paid,
    );
    expect(
      c.kindOf('scene.activityHandler.stoveRefine_ticket'),
      SpendRouteKind.paid,
    );
    expect(
      c.kindOf('scene.copyHandler.createSinglePlayerCopy'),
      SpendRouteKind.conditional,
    );
    expect(c.kindOf('scene.copyHandler.finishSingleCopy'), SpendRouteKind.free);
  });
}
