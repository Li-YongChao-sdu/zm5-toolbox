import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/nightmare_dynamic.dart';
import 'package:zm5/services/toolbox_extra_ops.dart';

void main() {
  test('动态翻牌免费首张和钥匙不足停止', () {
    expect(continueNightmareCards(2, [], 0, 1 / 3), isTrue);
    expect(continueNightmareCards(2, [false], 0, 1 / 3), isFalse);
    expect(continueNightmareCards(1, [true], 20, 1 / 3), isFalse);
    expect(
      continueNightmareCards(4, [true, true, true, true], 20, 1 / 3),
      isFalse,
    );
  });
  test('动态策略牌面收益阈值和余额影响', () {
    expect(continueNightmareCards(1, [false], 10, 1 / 3 + 1e-6), isFalse);
    expect(continueNightmareCards(4, [true], 10, 1 / 3 + 1e-6), isTrue);
  });
  test('翻牌消耗异常只提交一次', () async {
    final calls = <String>[];
    final ops = ToolboxExtraOps(
      send: (route, body) async {
        calls.add(route);
        if (route.endsWith('getCard'))
          return {
            'code': 200,
            'items': [101098002, 101098002, 101098002, 101098002],
          };
        return {
          'code': 200,
          'consume': [
            {'type': 'ticket', 'count': 1},
          ],
          'give': [],
        };
      },
      snapshot: () => {
        'bag': {'item': {}},
      },
      checkActor: () {},
      applyResponse: (_, _, _) {},
    );
    await expectLater(
      ops.dynamicNightmareCards(randomSample: .8),
      throwsStateError,
    );
    expect(calls.where((r) => r.endsWith('turnCard')), hasLength(1));
  });
  test('重复竞猜在提交前阻止', () async {
    final calls = <String>[];
    final ops = ToolboxExtraOps(
      send: (route, body) async {
        calls.add(route);
        return {
          'code': 200,
          'data': {'id': 3, 'area': 0, 'group': 0},
          'petWorldCupData': {
            'guess': {'0_0': '123_r0'},
          },
        };
      },
      snapshot: () => {},
      checkActor: () {},
      applyResponse: (_, _, _) {},
    );
    await expectLater(
      ops.guess(period: 3, group: 0, area: 1, finalRound: false, rid: '321_r0'),
      throwsStateError,
    );
    expect(calls, hasLength(1));
  });
  test('仓库捐献不够只读取库存，不发捐献', () async {
    final calls = <String>[];
    final ops = ToolboxExtraOps(
      send: (route, body) async {
        calls.add(route);
        return {'code': 200, 'warehouse': {}};
      },
      snapshot: () => {
        'league': {'leagueId': 1},
        'bag': {'item': {}},
      },
      checkActor: () {},
      applyResponse: (_, _, _) {},
    );
    await expectLater(
      ops.warehouseTransact(
        row: {'id': 123, 'sellMaxDayNum': 10},
        count: 1,
        donate: true,
      ),
      throwsStateError,
    );
    expect(calls, hasLength(1));
  });
  test('身份变化拒绝查询，不发任何包', () async {
    var sent = false;
    final ops = ToolboxExtraOps(
      send: (_, _) async {
        sent = true;
        return {};
      },
      snapshot: () => {},
      checkActor: () => throw StateError('切档'),
      applyResponse: (_, _, _) {},
    );
    await expectLater(ops.worldCupConfig(), throwsStateError);
    expect(sent, isFalse);
  });
}
