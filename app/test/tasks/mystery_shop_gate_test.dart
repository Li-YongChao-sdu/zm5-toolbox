import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/panel_facts.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 神秘商店的「六面」四态（`rules/shop.dart::MysteryShopGateRule`）。
void main() {
  final engine = ExecutabilityEngine(FunctionOpenCatalog());
  final task = getDailyTaskInfo('mystery_shop')!;

  Object? tables(String t) => switch (t) {
        'Common' => <String, Object?>{
            '1': <String, Object?>{
              'mysteryShopNum': '5;10;10;10;10;10;10;10;10',
            },
          },
        'MysteryShop' => <String, Object?>{
            '101': <String, Object?>{
              'id': 101,
              'stallNum': 1,
              'name': '格1',
              'consume_type': 'coin',
              'consume_subType': 'spirit',
              'consume_count': 500,
              'sell_count': 1,
            },
            '105': <String, Object?>{
              'id': 105,
              'stallNum': 5,
              'name': '格5',
              'consume_type': 'coin',
              'consume_subType': 'spirit',
              'consume_count': 3000,
              'sell_count': 1,
            },
          },
        _ => null,
      };

  DailyContext ctx({
    required Map<String, Object?> shop,
    int spirit = 0,
    int vipLevel = 0,
  }) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 22, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    vipLevel: vipLevel,
    spirit: spirit,
    tables: tables,
    panel: PanelFacts()
      ..mysteryShop = <String, Object?>{'code': 200, 'mysteryShop': shop},
  );

  test('可执行：两格都买得起 → 「2格可买 · 剩 4 次」', () {
    final r = engine.evaluate(
      task,
      ctx(
        shop: <String, Object?>{
          'count': 1,
          'stall': <String, Object?>{'1': 101, '5': 105},
        },
        spirit: 5000,
      ),
    );
    expect(r.stateWord, '可执行');
    expect(r.executable, isTrue);
    expect(r.suffix, '2格可买 · 剩 4 次');
    expect(r.chipText, '可执行 · 2格可买 · 剩 4 次');
  });

  test('已完成：count 达到上限 → 「今日已买完」', () {
    final r = engine.evaluate(
      task,
      ctx(
        shop: <String, Object?>{'count': 5, 'stall': <String, Object?>{}},
        spirit: 5000,
      ),
    );
    expect(r.completed, isTrue);
    expect(r.stateWord, '已完成');
    expect(r.suffix, '今日已买完');
  });

  test('待完成：有货但一档都买不起 → 「灵魂不足（需 3000）」', () {
    final r = engine.evaluate(
      task,
      ctx(
        shop: <String, Object?>{
          'count': 0,
          'stall': <String, Object?>{'5': 105},
        },
        spirit: 100,
      ),
    );
    expect(r.pending, isTrue);
    expect(r.stateWord, '待完成');
    expect(r.executable, isFalse);
    expect(r.reasons, isEmpty);
    expect(r.suffix, '灵魂不足（需 3000）');
  });

  test('不可执行：无货 → 「今日无货」', () {
    final r = engine.evaluate(
      task,
      ctx(
        shop: <String, Object?>{'count': 0, 'stall': <String, Object?>{}},
        spirit: 5000,
      ),
    );
    expect(r.stateWord, '不可执行');
    expect(r.executable, isFalse);
    expect(r.reasons, <String>['今日无货']);
    expect(r.suffix, '今日无货');
  });

  test('数据读不到（没进档）→ 不拦：判不了就别拦', () {
    final r = engine.evaluate(
      task,
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 10, 22, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: tables,
      ),
    );
    expect(r.reasons, isEmpty);
    expect(r.executable, isTrue);
  });
}
