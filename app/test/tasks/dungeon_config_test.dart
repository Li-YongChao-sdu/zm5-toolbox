import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_run_params.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/state/dungeon_config_draft.dart';

/// 打图配置的“纯逻辑”两层：
/// * 任务声明按当前关卡算道具候选 / 可见性；
/// * 草稿在切图时只改“用户没手动改过”的默认值。
void main() {
  DailyContext ctx({Object? Function(String)? tables}) => DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 18),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        dungeonDaily: const {},
        monthCardData: null,
        liveness: 0,
        tables: tables ??
            (t) => switch (t) {
                  'Dungeon' => <String, Object?>{
                      '1': <String, Object?>{
                        'id': 1,
                        'difficult': 0,
                        'fixedAttribute': 1,
                      },
                      '2': <String, Object?>{
                        'id': 2,
                        'difficult': 0,
                        'fixedAttribute': 0,
                      },
                    },
                  'DungeonRoute' =>
                    <String, Object?>{'levels': <String, Object?>{}},
                  _ => null,
                },
        // 只有回元露，没有还魂丹。
        bagCount: (id) => id == kRecoverConsumables.first ? 1 : 0,
      );

  test('刷图道具候选按当前 mid 现算：普通关没有道具栏 → 回元露不出现', () {
    final params = dungeonRunParams(ctx());
    final consumptions = params.firstWhere((p) => p.key == 'consumptions');
    expect(consumptions.consumableOptionsFor, isNotNull);
    expect(consumptions.consumableOptionsFor!(<String, Object?>{'mid': 1}),
        isEmpty);
    expect(consumptions.consumableOptionsFor!(<String, Object?>{'mid': 2}),
        contains(kRecoverConsumables.first));
  });

  test('使用位置按所选入口关的链顺序自动生成（随机房间只给序号）', () {
    Object? localTables(String t) => switch (t) {
          'Dungeon' => <String, Object?>{
              '100': <String, Object?>{'id': 100, 'difficult': 0, 'name': '入口'},
              '101': <String, Object?>{'id': 101, 'difficult': 0, 'name': '房间'},
              '102': <String, Object?>{'id': 102, 'difficult': 0, 'name': 'BOSS'},
            },
          'DungeonRoute' => <String, Object?>{
              'levels': <String, Object?>{
                '100': <String, Object?>{
                  'rooms': <String, Object?>{
                    'pool': <int>[101],
                    'count': 1,
                  },
                  'main': <int>[102],
                },
              },
            },
          _ => null,
        };
    final targets = dungeonConsumptionTargets(localTables, 100);
    expect(targets.map((t) => t.key), <String>['1', '2', '3']);
    expect(targets[0].label, contains('第 1 关'));
    expect(targets[1].label, contains('随机房间 1'));
    expect(targets[2].label, contains('第 3 关'));
    expect(targets[2].label, contains('结算'));
  });

  test('扫荡开启：只保留次数/间隔/扫荡；其余战斗项静默置灰', () {
    final params = dungeonRunParams(ctx());
    TaskParam p(String key) => params.firstWhere((e) => e.key == key);
    final on = <String, Object?>{'sweep': true};
    // 扫荡真正用得到的三个开关：次数 / 间隔 / 扫荡自己。
    expect(p('times').enabledWhen?.call(on), isNull);
    expect(p('intervalSec').enabledWhen?.call(on), isNull);
    expect(p('sweep').enabledWhen?.call(on), isNull);
    // 其它战斗模拟项都用不上。
    for (final key in <String>[
      'mid',
      'clearSec',
      'hidden',
      'jitterSec',
      'bossPct',
      'hpPct',
      'hpJitterPct',
      'maxCombo',
      'maxComboJitter',
      'useMagicWeaponCnt',
      'useMagicWeaponCntJitter',
      'useBossCardCnt',
      'useBossCardCntJitter',
      'consumptions',
    ]) {
      expect(p(key).enabledWhen?.call(on), isFalse, reason: '$key 扫荡时应该置灰');
    }
  });

  test('九宫/天树王（difficult=3）：链上小怪+boss → bossPct 显示', () {
    final c = ctx(
      tables: (t) => switch (t) {
        // 九宫一层：入口小怪 → 100014 boss（difficult=3 不是「普通档」）。
        'Dungeon' => <String, Object?>{
            '100011': <String, Object?>{'id': 100011, 'difficult': 3},
            '100014': <String, Object?>{'id': 100014, 'difficult': 3},
          },
        'DungeonRoute' => <String, Object?>{
            'levels': <String, Object?>{
              '100011': <String, Object?>{
                'main': <int>[100014],
              },
            },
            'mobOnly': <String, Object?>{'100011': true},
            'bossOnly': <String, Object?>{'100014': true},
          },
        _ => null,
      },
    );
    final p = dungeonRunParams(c).firstWhere((e) => e.key == 'bossPct');
    expect(p.visibleWhen!(<String, Object?>{'mid': 100011}), isTrue,
        reason: '九宫/天树王也有小怪房 + boss房，不能按 difficult==0 误藏');
  });

  test('精英九宫（单图 mixed）不显示 bossPct；普通单图混合房仍显示', () {
    final c = ctx(
      tables: (t) => switch (t) {
        'Dungeon' => <String, Object?>{
            '100101': <String, Object?>{'id': 100101, 'difficult': 3},
            '1004': <String, Object?>{'id': 1004, 'difficult': 0},
          },
        'DungeonRoute' => <String, Object?>{
            // 精英九宫没有 levels 行 → 单图（本关即结算），mixed 也不该显示。
            'mixed': <String, Object?>{'100101': true, '1004': true},
          },
        _ => null,
      },
    );
    final p = dungeonRunParams(c).firstWhere((e) => e.key == 'bossPct');
    expect(p.visibleWhen!(<String, Object?>{'mid': 100101}), isFalse,
        reason: '精英九宫只有一张 boss 图，没有小怪/boss 房之分');
    expect(p.visibleWhen!(<String, Object?>{'mid': 1004}), isTrue,
        reason: '普通档的单图混合房仍然有意义');
  });

  test('打开弹窗时不用现算默认值覆盖初值（模板设的 5 秒要保留）', () {
    // 初值来自「当前启用的默认值模板」：这一关设了 5 秒。
    // 用户 2026-10-29 报的 bug：草稿初始化又按三星时间现算成 144，把模板值冲掉。
    const params = <TaskParam>[
      TaskParam(key: 'clearSec', label: '刷图时间', kind: TaskParamKind.int),
      TaskParam(key: 'jitterSec', label: '时间抖动', kind: TaskParamKind.int),
    ];
    final spec = DungeonConfigSpec(
      selectionKey: 'mid',
      midOf: (v) => 1,
      targetMids: (v) => <int>[1],
      // 现算默认值故意给 144：初始化时**不该**用它。
      defaultsFor: (_) => (sec: 144, jitterSec: 7),
      combatDefaultsFor: (_) =>
          (magicBase: 2, magicJitter: 1, bossBase: 1, bossJitter: 1),
    );
    final values = <String, Object?>{'clearSec': 5, 'jitterSec': 0};
    DungeonConfigDraft(params: params, values: values, spec: spec);
    expect(values['clearSec'], 5, reason: '初值是模板值，不能被现算默认值覆盖');
    expect(values['jitterSec'], 0);
  });

  test('草稿切难度：没改过的时间/法宝/妖王卡跟着新关默认值；改过的不覆盖', () {
    const params = <TaskParam>[
      TaskParam(key: 'nightmare', label: '挑战噩梦', kind: TaskParamKind.bool),
      TaskParam(key: 'clearSec', label: '刷图时间', kind: TaskParamKind.int, def: 10),
      TaskParam(key: 'jitterSec', label: '时间抖动', kind: TaskParamKind.int, def: 2),
      TaskParam(key: 'useMagicWeaponCnt', label: '法宝使用次数', kind: TaskParamKind.int, def: 1),
      TaskParam(key: 'useMagicWeaponCntJitter', label: '法宝抖动', kind: TaskParamKind.int, def: 0),
      TaskParam(key: 'useBossCardCnt', label: 'Boss卡次数', kind: TaskParamKind.int, def: 0),
      TaskParam(key: 'useBossCardCntJitter', label: 'Boss卡抖动', kind: TaskParamKind.int, def: 1),
    ];
    final spec = DungeonConfigSpec(
      selectionKey: 'nightmare',
      midOf: (v) => v['nightmare'] == true ? 2 : 1,
      targetMids: (v) => <int>[v['nightmare'] == true ? 2 : 1],
      defaultsFor: (mid) => (sec: mid == 2 ? 20 : 10, jitterSec: 2),
      combatDefaultsFor: (mid) => mid == 2
          ? (magicBase: 2, magicJitter: 1, bossBase: 1, bossJitter: 1)
          : (magicBase: 1, magicJitter: 0, bossBase: 0, bossJitter: 1),
    );
    final values = <String, Object?>{
      'nightmare': false,
      'clearSec': 10,
      'jitterSec': 2,
      'useMagicWeaponCnt': 1,
      'useMagicWeaponCntJitter': 0,
      'useBossCardCnt': 0,
      'useBossCardCntJitter': 1,
    };
    final d = DungeonConfigDraft(
      params: params,
      values: values,
      spec: spec,
    );
    d.setValue('nightmare', true);
    expect(values['clearSec'], 20, reason: '没改过 → 用噩梦关默认值');
    expect(values['useMagicWeaponCnt'], 2, reason: '没改过 → 跟着新关的时长档');
    expect(values['useMagicWeaponCntJitter'], 1);
    expect(values['useBossCardCnt'], 1);
    expect(values['useBossCardCntJitter'], 1);

    d.setValue('clearSec', 33);
    d.setValue('useBossCardCnt', 9);
    d.setValue('nightmare', false);
    expect(values['clearSec'], 33, reason: '用户改过 → 切回普通也不覆盖');
    expect(values['useBossCardCnt'], 9, reason: '用户改过 → 切回普通也不覆盖');
    expect(values['useMagicWeaponCnt'], 1, reason: '没改过 → 跟着普通关默认档');
    expect(values['useMagicWeaponCntJitter'], 0);
    expect(values['useBossCardCntJitter'], 1);
  });
}
