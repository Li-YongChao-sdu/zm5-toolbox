import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/daily_registry.dart';
import 'package:zm5/tasks/service/executability_engine.dart';

/// **四态与任务配置无关**（用户 2026-11-07 拍板）—— 养成族回归护栏。
///
/// 四态本来就是「还没配置任务」时的显示：配置根本不存在，从何读起？
/// 四态 = **存档镜像 + 游戏配置表** 的纯函数。这条测试把养成族
/// （装备 / 法宝 / 翅膀 / 炼丹炉合成 / 服用丹药 / 初阶心法进阶 / 称号）
/// 全部过一遍：同一份存档下，给一份「胡乱勾满」的参数与不给参数，
/// 状态词与后缀必须**完全一致** —— 参数只能改变 run 做什么（日志是配置的回执），
/// 永远不能改变芯片。
///
/// 架构收口见 `test/arch/arch_test.dart` 的 **A31**（规则禁读 `stepParams`）
/// 与 `daily_page._listPane`（四态上下文不带参数）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  const growTypes = <String>[
    'equip_wear',
    'equip_strengthen',
    'equip_advance',
    'equip_wash',
    'magic_compose',
    'magic_wear',
    'magic_levelup',
    'magic_rune',
    'wing_unlock',
    'wing_wear',
    'wing_advance',
    'wing_feather_inlay',
    'stove_compose',
    'pill_use',
    'heart_advance',
    'title_advance',
    'title_wear',
  ];

  /// 一份「什么都勾满」的万能参数：所有键都给上，胡乱值。
  Map<String, Object?> junkParams() => <String, Object?>{
    'cfg': <String, Object?>{
      'scope': 'all',
      'steps': <String, Object?>{
        'wear': true,
        'strengthen': true,
        'advance': true,
        'wash': true,
        'compose': true,
        'level': true,
        'rune': true,
        'unlock': true,
        'featherCompose': true,
        'featherInlay': true,
      },
      'options': <String, Object?>{
        'exchangeDown': true,
        'cleanStones': true,
        'washTimes': 3,
        'purple': true,
        'gold': true,
      },
      'recipes': <String, Object?>{'15': 2, '32': 1},
      'lists': <String, Object?>{
        'series': <String>['130010001'],
        'wing': <String>['200010001'],
        'use': <String>['101009001'],
      },
    },
  };

  DailyContext ctxWith(Map<String, Map<String, Object?>> byType) =>
      DailyContext(
        slot: SlotInfo(index: 0),
        serverTime: DateTime(2026, 11, 7, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        stepParamsByType: byType,
      );

  test('养成族：带满配置与不带配置，四态完全一致', () {
    final problems = <String>[];
    for (final type in growTypes) {
      final builder = dailyTaskRegistry[type];
      if (builder == null) {
        problems.add('$type 不在注册表里');
        continue;
      }
      final info = builder();
      final bare = engine.evaluate(info, ctxWith(const {}));
      final junk = engine.evaluate(info, ctxWith({type: junkParams()}));
      if (bare.stateWord != junk.stateWord ||
          bare.suffix != junk.suffix) {
        problems.add(
          '$type：不带配置=「${bare.stateWord} · ${bare.suffix}」，'
          '带满配置=「${junk.stateWord} · ${junk.suffix}」',
        );
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
