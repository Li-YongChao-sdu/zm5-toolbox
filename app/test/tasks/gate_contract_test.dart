import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/gate.dart';
import 'package:zm5/tasks/service/rules/bag_manage.dart';
import 'package:zm5/tasks/service/rules/dungeon.dart';
import 'package:zm5/tasks/service/rules/dungeon_item.dart';
import 'package:zm5/tasks/service/rules/grow.dart';
import 'package:zm5/tasks/service/rules/heart_advance.dart';
import 'package:zm5/tasks/task.dart';

/// **gate 契约**（2026-11-06 架构收口的回归护栏）。
///
/// 用户报过「四态和实际情况不一致」。根因是老的五个钩子各自求值，
/// 而且"判不了"被当成"够"或"不足"。这两条现在是**硬契约**：
///
/// 1. 走过 `gate` 的规则，**判不了必须是 `unknown`** —— 既不许 `pass`（假装够），
///    也不许 `block`（说成不足）；
/// 2. `unknown` 的 reason 必须写成「数据未就绪：…」（引擎负责补前缀），
///    `block` 的 reason 不许出现「数据未就绪」字样。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 没进档（读不到任何存档事实 / 配置表）—— 这是最常见的"判不了"场景。
  DailyContext noInfo({Map<String, Object?> step = const <String, Object?>{}}) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 11, 6),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: null,
        rawInfo: null,
        stepParams: step,
      );

  final task = DailyTaskInfo(
    type: 'x',
    title: 'x',
    description: '',
    group: 'g',
    routes: const <String>[],
    params: const <TaskParam>[],
    executabilityRules: const <String>['x'],
  );

  /// 只收"判不了 = unknown"的规则；键 = 便于报错的规则名。
  ///
  /// 2026-11-07 二次拆分后，养成族一步一条，各条各规则（全部只读存档）。
  final rules = <String, ExecutabilityRule>{
    '装备强化': EquipStrengthenRule(),
    '装备进阶': EquipAdvanceRule(),
    '装备洗练': EquipWashRule(),
    '法宝合成': MagicComposeRule(),
    '法宝穿戴': MagicWearRule(),
    '法宝升级进阶': MagicLevelupRule(),
    '法宝符魂': MagicRuneRule(),
    '翅膀解锁': WingUnlockRule(),
    '翅膀穿戴': WingWearRule(),
    '翅膀进阶': WingAdvanceRule(),
    '羽毛镶嵌': WingInlayRule(),
    '服用丹药': PillUseGateRule(),
    '初阶心法进阶': HeartAdvanceGateRule(),
    '背包扩容': BagExpandRule(),
  };

  group('判不了 ≠ 够 / 不足', () {
    for (final e in rules.entries) {
      test('${e.key}：没进档 → unknown（不是 pass，也不是 block）', () {
        final rule = e.value;
        expect(rule.usesGate, isTrue, reason: '${e.key} 还在用老五个钩子');
        final o = rule.gate(noInfo(), task);
        expect(o, isNotNull, reason: '${e.key} 没给 GateOutcome');
        expect(
          o!.verdict,
          Verdict.unknown,
          reason: '${e.key} 判不了却给了 ${o.verdict}（${o.reason}）',
        );
        expect(o.reason, isNotEmpty, reason: '${e.key} 的 unknown 必须说明为什么');
      });
    }
  });

  group('刷图喝药：范围只看背包', () {
    final step = <String, Object?>{
      'times': 1,
      'consumptions': <Object?>[
        <String, Object?>{'itemId': '101009006', 'count': 2},
      ],
    };

    test('读不到背包 → unknown（不拦成"道具不足"，也不放过）', () {
      final o = DungeonConsumableRule().gate(noInfo(step: step), task)!;
      expect(o.verdict, Verdict.unknown);
      expect(o.reason, isNot(contains('不足')));
    });

    test('仓库里有也不算 —— 刷图中打不开背包', () {
      // 背包 0 个、仓库 99 个、开关打开：需求只看背包 → 确实不足。
      final ctx = DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 11, 6),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: null,
        bagWarehouseEnabled: true,
        bagCount: (_) => 0,
        warehouseCount: (_) => 99,
        stepParams: step,
      );
      final o = DungeonConsumableRule().gate(ctx, task)!;
      expect(o.verdict, Verdict.block);
      expect(o.reason, contains('道具不足'));
    });
  });

  group('block 与 unknown 的 reason 不许互相冒充', () {
    test('unknown 的原因不带「不足」，block 的原因不带「数据未就绪」', () {
      final samples = <GateOutcome>[
        for (final r in rules.values) r.gate(noInfo(), task)!,
      ];
      for (final o in samples) {
        final why = o.reason ?? '';
        if (o.verdict == Verdict.unknown) {
          expect(why, isNot(contains('不足')), reason: '判不了被说成不足：$why');
        }
        if (o.verdict == Verdict.block) {
          expect(why, isNot(contains('数据未就绪')), reason: '不足被说成判不了：$why');
        }
      }
    });
  });

  group('刷图项（整条 item）的喝药门槛也走 gate', () {
    // 进本道具的「背包 + 仓库」范围在执行侧（`runDungeonLevel` 进本前 `ensureItemNeeds`），
    // 这里只守住"刷图中的消耗 = 只看背包"这一半。
    test('DungeonItemConsumableRule 仍是 gate', () {
      final rule = DungeonItemConsumableRule();
      expect(rule.usesGate, isTrue);
    });
  });
}
