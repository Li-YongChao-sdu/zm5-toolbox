import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/template.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/defaults_catalog.dart';
import 'package:zm5/tasks/task.dart';

/// 默认值模板的 tasks 层：**某分类某一张图的参数 schema / 默认值 / 关卡 key**。
///
/// 这些函数是「模板弹窗」与「新增任务套默认值」的唯一出处，所以钉死两件事：
/// 1. 刷图弹窗里**不做默认值**的那几项（次数 / 扫荡 / 隐藏关 / 道具 / 关卡）不出现，
///    而**材料处理 / 换成**这类与关卡有关的项要在；
/// 2. 关卡 key 两种形态：刷图 = 关卡 id，其它玩法 = `single`。
void main() {
  Object? tables(String name) => switch (name) {
    'Dungeon' => <String, Object?>{
      '100': <String, Object?>{'id': 100, 'difficult': 0, 'name': '普通关'},
      '200': <String, Object?>{'id': 200, 'difficult': 1, 'name': '精英关'},
    },
    'DungeonRoute' => <String, Object?>{'levels': <String, Object?>{}},
    _ => null,
  };

  group('defaultParamsFor：某分类某张图的参数 schema', () {
    test('刷图：不含 mid/times/sweep/hidden/consumptions，含材料处理/换成', () {
      final ctx = DailyContext.tablesOnly(
        tables,
        stepParams: const <String, Object?>{'mid': 100},
      );
      final params = defaultParamsFor(ctx, 'dungeon_normal', '100', mid: 100);
      final keys = params.map((p) => p.key).toSet();
      for (final ex in kDefaultExcludedKeys) {
        expect(keys, isNot(contains(ex)), reason: '不做默认值：$ex');
      }
      expect(
        keys,
        containsAll(<String>[
          'clearSec',
          'intervalSec',
          'materialDeal',
          'exchangeStage',
          'jitterSec',
          'hpPct',
          'maxCombo',
          'useMagicWeaponCnt',
          'useBossCardCnt',
        ]),
        reason: '刷图字段与配置弹窗一致，只去掉排除清单',
      );
    });

    test('刷图默认值 = 这一关现算的那套（不依赖账号存档）', () {
      final ctx = DailyContext.tablesOnly(tables);
      final values = defaultValuesFor(ctx, 'dungeon_normal', '100', mid: 100);
      expect(values.containsKey('mid'), isFalse);
      expect(values['hpPct'], 90, reason: '缺表兜底档：生命 90');
      expect(values['maxCombo'], 200,
          reason: '缺表兜底档：clearSec=60 → 连击分档 ≥60 秒 = 200');
      expect(values['materialDeal'], 'keep');
      expect(values['exchangeStage'], 1);
      expect(values.keys.toSet(), isNot(contains('times')));
    });

    test('其它玩法：单关卡档，去掉次数 / 道具使用', () {
      final ctx = DailyContext.tablesOnly(null);
      final params = defaultParamsFor(ctx, 'arena', kSingleLevelKey);
      expect(params.map((p) => p.key).toList(), <String>[
        'opponent',
        'clearSec',
        'jitterSec',
      ]);
      final values = defaultValuesFor(ctx, 'arena', kSingleLevelKey);
      expect(values['clearSec'], 15);
      expect(values['jitterSec'], 3);
    });

    test('未知分类 → 空 schema（不崩、不编）', () {
      final ctx = DailyContext.tablesOnly(null);
      expect(defaultParamsFor(ctx, 'nope', kSingleLevelKey), isEmpty);
    });

    test('不走刷图编辑器的类在没有账号状态时也都能算出 schema（不会崩）', () {
      final ctx = DailyContext.tablesOnly(null);
      for (final c in kDefaultCategories.where(
        (c) => !kDungeonRunCategoryKeys.contains(c.key),
      )) {
        final keys = defaultParamsFor(ctx, c.key, kSingleLevelKey)
            .map((p) => p.key)
            .toSet();
        expect(keys, isNotEmpty, reason: c.key);
        expect(keys, isNot(contains('times')), reason: '${c.key}：次数不做默认值');
        expect(keys, isNot(contains('consumptions')),
            reason: '${c.key}：道具使用不做默认值');
      }
    });
  });

  group('levelKeyOf：任务参数 → 模板里的关卡 key', () {
    test('刷图 = 关卡 id', () {
      expect(levelKeyOf('dungeon_run', const <String, Object?>{'mid': 700101}),
          '700101');
      expect(levelKeyOf('dungeon_run', const <String, Object?>{'mid': '123'}),
          '123');
      final ctx = DailyContext.tablesOnly(
        null,
        stepParams: const <String, Object?>{'mid': 55},
      );
      expect(
        levelKeyOf('dungeon_run', const <String, Object?>{}, ctx: ctx),
        '55',
        reason: '弹窗按这一关现取 schema 时以 stepParams 的 mid 为准',
      );
    });

    test('其它玩法 = single', () {
      for (final type in <String>[
        'arena',
        'pet_arena',
        'fu_lu_shou_fu',
        'demon_tower',
        'card_house',
        'pet_trial',
        'star_maze',
        'climb_high',
      ]) {
        expect(levelKeyOf(type, const <String, Object?>{'times': 5}),
            kSingleLevelKey, reason: type);
      }
    });
  });

  group('分类判别', () {
    Object? t(String name) => switch (name) {
      'Dungeon' => <String, Object?>{
        '100': <String, Object?>{'id': 100, 'difficult': 0},
        '200': <String, Object?>{'id': 200, 'difficult': 1},
        '300': <String, Object?>{'id': 300, 'difficult': 2},
        '700601': <String, Object?>{'id': 700601, 'difficult': 0},
      },
      _ => null,
    };

    test('刷图按 difficult / 噩梦天树王按 id', () {
      expect(categoryKeyOfLevel(t, 100), 'dungeon_normal');
      expect(categoryKeyOfLevel(t, 200), 'dungeon_elite');
      expect(categoryKeyOfLevel(t, 300), 'dungeon_nightmare');
      expect(categoryKeyOfLevel(t, 700601), 'dungeon_tree_king_nightmare');
      expect(categoryKeyOfLevel(t, 999), isNull);
    });

    test('任务类型映射到分类；刷图返回 null（要靠 mid 判）', () {
      expect(categoryKeyOfTask('arena'), 'arena');
      expect(categoryKeyOfTask('pet_arena'), 'arena');
      expect(categoryKeyOfTask('fu_lu_shou_fu'), 'fu_lu_shou');
      expect(categoryKeyOfTask('demon_tower'), 'demon_tower');
      expect(categoryKeyOfTask('card_house'), 'card_house');
      expect(categoryKeyOfTask('pet_trial'), 'pet_trial');
      expect(categoryKeyOfTask('star_maze'), 'star_maze');
      expect(categoryKeyOfTask('climb_high'), 'climb_high');
      expect(categoryKeyOfTask('challenge_mo_long'), 'activity_boss');
      expect(categoryKeyOfTask('challenge_bull_king'), 'activity_boss');
      expect(categoryKeyOfTask('dungeon_run'), isNull);
    });

    test('categoryDefaultsOf：刷图取 mid，其它取任务类型', () {
      expect(
        categoryDefaultsOf('dungeon_run', const <String, Object?>{'mid': 200}, t),
        'dungeon_elite',
      );
      expect(
        categoryDefaultsOf('arena', const <String, Object?>{}, t),
        'arena',
      );
    });
  });
}
