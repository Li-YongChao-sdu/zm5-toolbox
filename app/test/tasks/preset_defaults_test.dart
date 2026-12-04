import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/template.dart';
import 'package:zm5/tasks/defaults_catalog.dart';
import 'package:zm5/tasks/dungeon_run_params.dart';
import 'package:zm5/tasks/fight_preset.dart';
import 'package:zm5/tasks/task.dart';

/// 内置模板三档（稳如老狗 / 快的一批 / 开了）对**非刷图玩法**的取值。
///
/// 钉死两件事（用户 2026-11-02 拍板）：
/// 1. **稳如老狗 = 任务原来的默认值**（不缩放，等价于内置模板出现之前的行为）；
/// 2. 「快的一批」= 时间 ×0.3、抖动 ×0.5；「开了」= **1±0、间隔 0 秒**。
///    竞技场 / 斗宠是唯一例外：服务端要求两次开战 ≥ 10 秒，所以保底 12±2 / 11±0。
void main() {
  Object? tables(String name) => switch (name) {
    // 倒计时四类的分布照 `v4780` 真表取：机关 20~55、生存 30~55、
    // 守卫 30~52、环境 30；限时战固定 60（属「打死目标」那四类）。
    'DungeonTower' => <String, Object?>{
      '1': <String, Object?>{'id': 1, 'mode': '机关战', 'countdown': 20},
      '2': <String, Object?>{'id': 2, 'mode': '机关战', 'countdown': 55},
      '3': <String, Object?>{'id': 3, 'mode': '生存战', 'countdown': 30},
      '4': <String, Object?>{'id': 4, 'mode': '生存战', 'countdown': 55},
      '5': <String, Object?>{'id': 5, 'mode': '守卫战', 'countdown': 30},
      '6': <String, Object?>{'id': 6, 'mode': '守卫战', 'countdown': 52},
      '7': <String, Object?>{'id': 7, 'mode': '环境战', 'countdown': 30},
      '8': <String, Object?>{'id': 8, 'mode': '限时战', 'countdown': 60},
    },
    _ => null,
  };

  Map<String, Object?> values(String category, {FightPreset? preset}) =>
      defaultValuesFor(
        DailyContext.tablesOnly(tables, preset: preset),
        category,
        kSingleLevelKey,
      );

  group('稳如老狗：其它玩法保持任务原默认值', () {
    test('各分类时间 / 抖动', () {
      final arena = values('arena', preset: kFightPresetSteady);
      expect(arena['clearSec'], 15);
      expect(arena['jitterSec'], 3);

      final fu = values('fu_lu_shou', preset: kFightPresetSteady);
      expect(fu['clearSec'], 45);
      expect(fu['jitterSec'], 15);
      expect(fu['intervalSec'], 1, reason: '稳如老狗仍是 1 秒间隔');

      final star = values('star_maze', preset: kFightPresetSteady);
      expect(star['battleSec'], 20);
      expect(star['battleJitterSec'], 5);

      final tower = values('demon_tower', preset: kFightPresetSteady);
      expect(tower['limitedSec'], 10);
      expect(tower['finalBossSec'], 20);
      // 倒计时四类各自取「该模式在表里的最长倒计时」，不是一个笼统的全局最大。
      expect(tower['mechanismSec'], 55, reason: '机关战最长 55');
      expect(tower['survivalSec'], 55, reason: '生存战最长 55');
      expect(tower['guardSec'], 52, reason: '守卫战最长 52');
      expect(tower['envSec'], 30, reason: '环境战最长 30');

      final tree = values('dungeon_tree_king_nightmare', preset: kFightPresetSteady);
      expect(tree['stageSec'], 30);
      expect(tree['stageJitterSec'], 5);
    });
  });

  group('快的一批：时间 ×0.3、抖动 ×0.5', () {
    test('各分类', () {
      expect(values('fu_lu_shou', preset: kFightPresetFast)['clearSec'], 14);
      expect(values('fu_lu_shou', preset: kFightPresetFast)['jitterSec'], 8);
      expect(values('pet_trial', preset: kFightPresetFast)['clearSec'], 5);
      expect(values('pet_trial', preset: kFightPresetFast)['jitterSec'], 2);
      expect(values('card_house', preset: kFightPresetFast)['clearSec'], 18);
      expect(values('climb_high', preset: kFightPresetFast)['jitterSec'], 5);
      expect(values('star_maze', preset: kFightPresetFast)['battleSec'], 6);
      expect(values('star_maze', preset: kFightPresetFast)['battleJitterSec'], 3);
      expect(
        values('dungeon_tree_king_nightmare', preset: kFightPresetFast)['stageSec'],
        9,
      );
      final tower = values('demon_tower', preset: kFightPresetFast);
      expect(tower['limitedSec'], 3);
      expect(tower['finalBossSec'], 6);
      expect(tower['mechanismSec'], 17, reason: '55 × 0.3 四舍五入');
      expect(tower['survivalSec'], 17);
      expect(tower['guardSec'], 16, reason: '52 × 0.3 = 15.6 → 16');
      expect(tower['envSec'], 9, reason: '30 × 0.3');
    });

    test('竞技场受服务端限流：12±2，不会被缩到 5±2', () {
      final arena = values('arena', preset: kFightPresetFast);
      expect(arena['clearSec'], 12);
      expect(arena['jitterSec'], 2);
    });
  });

  group('开了：统一 1±0、间隔 0（竞技场保底 11±0）', () {
    test('各分类', () {
      for (final cat in <String>[
        'fu_lu_shou',
        'pet_trial',
        'card_house',
        'climb_high',
        'star_maze',
      ]) {
        final v = values(cat, preset: kFightPresetOn);
        final sec = v['clearSec'] ?? v['battleSec'];
        final jitter = v['jitterSec'] ?? v['battleJitterSec'];
        expect(sec, 1, reason: '$cat 的时长');
        expect(jitter, 0, reason: '$cat 的抖动');
        if (v.containsKey('intervalSec')) {
          expect(v['intervalSec'], 0, reason: '$cat 的间隔');
        }
      }
      final tower = values('demon_tower', preset: kFightPresetOn);
      expect(tower['limitedSec'], 1);
      expect(tower['chaseSec'], 1);
      expect(tower['mirrorSec'], 1);
      expect(tower['finalBossSec'], 1);
      expect(tower['mechanismSec'], 1);
      expect(tower['survivalSec'], 1);
      expect(tower['guardSec'], 1);
      expect(tower['envSec'], 1);
      expect(tower['intervalSec'], 0);
      expect(
        values('dungeon_tree_king_nightmare', preset: kFightPresetOn)['stageSec'],
        1,
      );
    });

    test('竞技场：11±0（11 秒仍过服务端的 10 秒）', () {
      final arena = values('arena', preset: kFightPresetOn);
      expect(arena['clearSec'], 11);
      expect(arena['jitterSec'], 0);
    });
  });

  group('运行时（没有模板档位）保持原值', () {
    test('preset 为 null → 与任务默认值一致', () {
      expect(values('arena')['clearSec'], 15);
      expect(values('fu_lu_shou')['clearSec'], 45);
      expect(values('demon_tower')['mechanismSec'], 55);
      expect(values('demon_tower')['guardSec'], 52);
      expect(values('demon_tower')['envSec'], 30);
      expect(values('star_maze')['battleSec'], 20);
    });
  });

  group('合并后只有一条路径：刷图 schema 就是 dungeon_run 的 paramsFor', () {
    test('defaultParamsFor 与 dungeonRunParams 同一份字段与值', () {
      final ctx = DailyContext.tablesOnly(
        tables,
        stepParams: const <String, Object?>{'mid': 100},
        preset: kFightPresetOn,
      );
      final merged = defaultParamsFor(ctx, 'dungeon_normal', '100', mid: 100);
      final direct = dungeonRunParams(ctx);
      expect(
        merged.map((p) => p.key).toList(),
        <String>[
          for (final p in direct)
            if (!kDefaultExcludedKeys.contains(p.key)) p.key,
        ],
      );
      expect(
        merged.firstWhere((p) => p.key == 'clearSec').def,
        direct.firstWhere((p) => p.key == 'clearSec').def,
      );
      expect(merged.firstWhere((p) => p.key == 'clearSec').def, 1);
    });
  });
}
