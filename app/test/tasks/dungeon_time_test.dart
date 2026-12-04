import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/battle_sim.dart' show BattleSim;
import 'package:zm5/battle/drops.dart';
import 'package:zm5/battle/dungeon_route.dart';
import 'package:zm5/tasks/dungeon_run.dart';

/// 刷图的**时间计算**与**关内 boss 切分**。
///
/// 这一组刻意只测**纯函数**（不吃时钟、不吃网络、不吃异步，随机源由外部注入），
/// 所以断言可以精确到整数，**不需要任何容差** —— 不会再出现「机器一忙就偶发红」
/// 那种时序断言。
///
/// 要看执行层（`BattleSim` 真的怎么睡）的时序断言，用可注入的时钟喂固定值，
/// 见 `app/test/battle/battle_sim_test.dart`。
void main() {
  // ==================================================================
  // 抖动：**整张图只抽一次**
  // ==================================================================
  group('planRoundTime：整张图只抽一次抖动', () {
    /// 全长都是纯小怪关（老的「n 关」用法）；占比传 0 = 不切。
    List<LevelSide> mobs(int n) => List<LevelSide>.filled(n, LevelSide.mob);

    test('无论链上几关，抖动都只抽一次', () {
      for (final levels in <int>[1, 2, 3, 5]) {
        var calls = 0;
        final p = planRoundTime(
          clearSec: 30,
          jitterSec: 5,
          bossShare: 0,
          sides: mobs(levels),
          rand01: () {
            calls++;
            return 0.5;
          },
        );
        expect(calls, 1, reason: '链上 $levels 关也只能抽一次（这是本次改动的核心）');
        expect(p.totalSec, 30);
        expect(p.perLevelSec.length, levels);
        expect(p.perLevelSec.fold<int>(0, (a, b) => a + b), 30,
            reason: '摊平后各关之和 = 整图总时长');
      }
    });

    test('抖动落在 [总时长-jitter, 总时长+jitter]；中点不外移', () {
      int total(double r) => planRoundTime(
            clearSec: 30,
            jitterSec: 5,
            bossShare: 0,
            sides: mobs(2),
            rand01: () => r,
          ).totalSec;

      expect(total(0.0), 25, reason: '下界：2*0-1 = -1 → 30-5');
      expect(total(0.5), 30, reason: '中点：2*0.5-1 = 0');
      expect(total(1.0), 35, reason: '上界：2*1-1 = +1 → 30+5');
      expect(total(0.25), 28, reason: '30 - 2.5 → 27.5，.5 远离零 → 28');
      expect(total(0.75), 33, reason: '30 + 2.5 → 32.5，.5 远离零 → 33');
    });

    test('不设抖动（0 / 负数）→ 精确等于设定值', () {
      for (final j in <int>[0, -3]) {
        final p = planRoundTime(
            clearSec: 7,
            jitterSec: j,
            bossShare: 0,
            sides: mobs(3),
            rand01: () => 0.0);
        expect(p.totalSec, 7, reason: 'jitter=$j 时不该有任何浮动');
      }
    });

    test('总时长夹在 [1, 3600]（脏参数不炸）', () {
      expect(
          planRoundTime(
                  clearSec: 1,
                  jitterSec: 600,
                  bossShare: 0,
                  sides: mobs(1),
                  rand01: () => 0.0)
              .totalSec,
          1);
      expect(
          planRoundTime(
                  clearSec: 1,
                  jitterSec: 0,
                  bossShare: 0,
                  sides: mobs(1),
                  rand01: () => 0.0)
              .totalSec,
          1);
      expect(
          planRoundTime(
                  clearSec: 3600,
                  jitterSec: 600,
                  bossShare: 0,
                  sides: mobs(2),
                  rand01: () => 1.0)
              .totalSec,
          3600);
    });

    test('每关至少 1 秒（设定比关数还小时，总时长被下限顶上去）', () {
      final p = planRoundTime(
          clearSec: 1,
          jitterSec: 0,
          bossShare: 0,
          sides: mobs(5),
          rand01: () => 0.0);
      expect(p.perLevelSec.every((s) => s >= 1), isTrue);
      expect(p.perLevelSec, <int>[1, 1, 1, 1, 1]);
    });
  });

  // ==================================================================
  // 跨关：小怪关 / boss 关分两段（B）
  // ==================================================================
  group('planRoundTime 跨关划分：链上既有纯小怪关又有纯 boss 关', () {
    /// `14 → 1009 → 1010 → 1008`：前三关纯小怪、末关纯 boss。
    final chain = <LevelSide>[
      LevelSide.mob,
      LevelSide.mob,
      LevelSide.mob,
      LevelSide.boss,
    ];

    test('boss 占 1/3 → boss 池 10s 给末关、小怪池 20s 摊三关', () {
      final p = planRoundTime(
        clearSec: 30,
        jitterSec: 0,
        bossShare: 1 / 3,
        sides: chain,
        rand01: () => 0.5,
      );
      expect(p.byChain, isTrue);
      expect(p.totalSec, 30);
      // boss 池 = round(30 * 1/3) = 10 → 末关 10；小怪池 = 20 → 7/7/6
      expect(p.perLevelSec[3], 10, reason: 'boss 关拿 boss 池');
      expect(p.perLevelSec.take(3).fold<int>(0, (a, b) => a + b), 20,
          reason: '小怪关们合起来拿小怪池');
      expect(p.perLevelSec, <int>[7, 7, 6, 10]);
    });

    test('boss 占 2/3 → 反过来（boss 多、小怪少）', () {
      final p = planRoundTime(
        clearSec: 30,
        jitterSec: 0,
        bossShare: 2 / 3,
        sides: chain,
        rand01: () => 0.5,
      );
      expect(p.byChain, isTrue);
      expect(p.perLevelSec[3], 20, reason: 'boss 池 = 20');
      expect(p.perLevelSec.take(3).fold<int>(0, (a, b) => a + b), 10);
    });

    test('多关都是 boss → boss 池在它们之间均摊', () {
      final p = planRoundTime(
        clearSec: 30,
        jitterSec: 0,
        bossShare: 0.5,
        sides: <LevelSide>[
          LevelSide.mob,
          LevelSide.boss,
          LevelSide.boss,
        ],
        rand01: () => 0.5,
      );
      expect(p.perLevelSec[0], 15, reason: '小怪池 15 全给唯一的小怪关');
      expect(p.perLevelSec[1] + p.perLevelSec[2], 15, reason: 'boss 池 15 两关分');
    });

    test('混合房算进小怪池（它的关内 boss 段由 BattleSim 负责，不重复扣）', () {
      final p = planRoundTime(
        clearSec: 30,
        jitterSec: 0,
        bossShare: 0.5,
        sides: <LevelSide>[LevelSide.mixed, LevelSide.mob, LevelSide.boss],
        rand01: () => 0.5,
      );
      expect(p.byChain, isTrue);
      expect(p.perLevelSec[2], 15, reason: 'boss 池只给纯 boss 关');
      expect(p.perLevelSec[0] + p.perLevelSec[1], 15,
          reason: '混合房与纯小怪关一起分小怪池');
    });

    group('不该跨关划分（byChain=false，回退平均摊法）', () {
      test('链上只有小怪', () {
        final p = planRoundTime(
          clearSec: 6,
          jitterSec: 0,
          bossShare: 0.5,
          sides: List<LevelSide>.filled(3, LevelSide.mob),
          rand01: () => 0.5,
        );
        expect(p.byChain, isFalse);
        expect(p.perLevelSec, <int>[2, 2, 2]);
      });

      test('链上只有 boss', () {
        final p = planRoundTime(
          clearSec: 6,
          jitterSec: 0,
          bossShare: 0.5,
          sides: List<LevelSide>.filled(2, LevelSide.boss),
          rand01: () => 0.5,
        );
        expect(p.byChain, isFalse);
      });

      test('占比没设（0 / 极值）', () {
        for (final s in <double>[0, 1, -0.5]) {
          final p = planRoundTime(
            clearSec: 30,
            jitterSec: 0,
            bossShare: s,
            sides: chain,
            rand01: () => 0.5,
          );
          expect(p.byChain, isFalse, reason: 'share=$s 不该切');
        }
      });

      test('单关混合房 → 不跨关（占比交给关内切，见 wavePctsWithBossSplit）', () {
        final p = planRoundTime(
          clearSec: 30,
          jitterSec: 0,
          bossShare: 1 / 3,
          sides: <LevelSide>[LevelSide.mixed],
          rand01: () => 0.5,
        );
        expect(p.byChain, isFalse, reason: '只有一关时没有「跨关」可谈');
        expect(p.perLevelSec, <int>[30]);
      });

      test('认不出（unknown）不当小怪也不当 boss', () {
        final p = planRoundTime(
          clearSec: 30,
          jitterSec: 0,
          bossShare: 0.5,
          sides: <LevelSide>[LevelSide.unknown, LevelSide.boss],
          rand01: () => 0.5,
        );
        expect(p.byChain, isFalse, reason: 'unknown 不算「有小怪」');
      });
    });
  });

  // ==================================================================
  // 关内：小怪段 / boss 段
  // ==================================================================
  group('wavePctsWithBossSplit：混合房把关内时间切成两段', () {
    test('boss 占比 1/3、3 拨（1 boss）→ 小怪铺 0~60%、boss 铺 60~90%', () {
      final p = wavePctsWithBossSplit(<bool>[false, false, true], 1 / 3);
      expect(p, isNotNull);
      // 小怪 2 拨铺 [0, 60]：30 / 60；boss 1 拨铺 [60, 90]：90
      expect(p![0], closeTo(30, 1e-9));
      expect(p[1], closeTo(60, 1e-9));
      expect(p[2], closeTo(90, 1e-9));
      // 单调递增（拨按击杀先后铺，不能回头）
      for (var i = 1; i < p.length; i++) {
        expect(p[i], greaterThan(p[i - 1]));
      }
    });

    test('boss 占比 2/3、2 拨（1 boss）→ 分界 30%', () {
      final p = wavePctsWithBossSplit(<bool>[false, true], 2 / 3);
      expect(p![0], closeTo(30, 1e-9)); // 小怪铺 [0,30]
      expect(p[1], closeTo(90, 1e-9)); // boss 铺 [30,90]
    });

    test('boss 拨总在最后（按段内顺序铺，不按原下标）', () {
      // 拨顺序：boss、小怪、小怪 —— boss 那拨也要被排到后半段
      final p = wavePctsWithBossSplit(<bool>[true, false, false], 0.5);
      expect(p, isNotNull);
      final q = p!;
      expect(q[0], greaterThan(q[1]), reason: 'boss 拨（下标 0）要落在小怪拨之后');
      expect(q[0], greaterThan(q[2]));
      expect(q[0], lessThanOrEqualTo(90));
    });

    group('返回 null（= 不切分，回退老的均匀铺法）', () {
      test('占比 <=0 或 >=1', () {
        expect(wavePctsWithBossSplit(<bool>[false, true], 0), isNull);
        expect(wavePctsWithBossSplit(<bool>[false, true], -0.5), isNull);
        expect(wavePctsWithBossSplit(<bool>[false, true], 1), isNull);
      });

      test('纯小怪房（全是小怪拨）—— 切了也是 0%，没意义', () {
        expect(wavePctsWithBossSplit(<bool>[false, false], 0.5), isNull);
      });

      test('纯 boss 房（全是 boss 拨）—— 切了也是 100%，没意义', () {
        expect(wavePctsWithBossSplit(<bool>[true, true], 0.5), isNull);
      });

      test('没有拨', () {
        expect(wavePctsWithBossSplit(const <bool>[], 0.5), isNull);
      });
    });
  });

  group('isBossWave / waveAtPctIn', () {
    DropEntry e(Object? raw) => (dropIndex: 0, raw: raw);

    test('拨里有任意一件来自 boss 怪 → 算 boss 拨', () {
      const bosses = <int>{50614};
      expect(isBossWave(<DropEntry>[e(<String, Object?>{'monsterId': 50614})], bosses),
          isTrue);
      expect(
          isBossWave(<DropEntry>[
            e(<String, Object?>{'monsterId': 50214}),
            e(<String, Object?>{'monsterId': 50614}),
          ], bosses),
          isTrue,
          reason: '同一拨里混着 boss 和小怪（AOE 一起死）也算 boss 拨');
    });

    test('认不出就不当 boss（老数据 / 测试没填 monsterId）', () {
      const bosses = <int>{50614};
      expect(isBossWave(<DropEntry>[e(<String, Object?>{'monsterId': 50214})], bosses),
          isFalse);
      expect(isBossWave(<DropEntry>[e(<String, Object?>{})], bosses), isFalse);
      expect(isBossWave(<DropEntry>[e('脏数据')], bosses), isFalse);
      expect(isBossWave(<DropEntry>[e(<String, Object?>{'monsterId': 50614})],
          const <int>{}), isFalse,
          reason: 'bossMonsters 为空 = 认不出 → 全当小怪');
    });

    test('waveAtPctIn 在自定义区间内均匀铺，且 waveAtPct 仍是老行为', () {
      expect(waveAtPctIn(0, 2, 0, 60), closeTo(30, 1e-9));
      expect(waveAtPctIn(1, 2, 0, 60), closeTo(60, 1e-9));
      expect(waveAtPctIn(0, 1, 60, 90), closeTo(90, 1e-9));
      expect(waveAtPctIn(0, 0, 0, 90), 90, reason: '0 拨不炸');
      // 老函数语义不变（末拨 90%，留 10% 走门/结算）
      expect(waveAtPct(0, 1), closeTo(90, 1e-9));
      expect(waveAtPct(0, 3), closeTo(30, 1e-9));
      expect(waveAtPct(2, 3), closeTo(90, 1e-9));
    });
  });

  // ==================================================================
  // 执行层：用时序断言时**注入时钟**，不写容差
  // ==================================================================
  group('BattleSim 执行层：注入时钟 + 注入 sleep → 零容差', () {
    test('混合房切成两段后，各拨的落点就是算出来的那几点', () async {
      final sleeps = <double>[];
      // 固定时钟：每次读都返回同一个值 → 事件的真实耗时恒为 0 → elapsed 精确等于 atSec
      final sim = BattleSim(
        request: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{
              'code': 200,
              'rnd': 1,
              'drops': <Object?>[
                // 小怪拨（index 0）
                <String, Object?>{
                  'type': 'item',
                  'subType': '101005001',
                  'count': 1,
                  'index': 0,
                  'monsterId': 50214,
                },
                // boss 拨（index 1）
                <String, Object?>{
                  'type': 'item',
                  'subType': '101005001',
                  'count': 1,
                  'index': 1,
                  'monsterId': 50614,
                },
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async => sleeps.add(d.inMicroseconds / 1e6),
        clock: () => 0.0,
        rand: () => 0.5,
      );

      await sim.run(
        mid: 1,
        clearTime: const Duration(seconds: 100),
        bossShare: 0.5,
        bossMonsters: const <int>{50614},
      );

      // 2 拨 → 小怪铺 [0,45]、boss 铺 [45,90]（末拨默认 90%）
      // 小怪 1 拨在 45s、boss 1 拨在 90s、最后补到 100s
      expect(sleeps.length, greaterThanOrEqualTo(3));
      expect(sleeps[0], 45.0, reason: '小怪拨');
      expect(sleeps[1], 45.0, reason: 'boss 拨在 90s - 45s');
      expect(sleeps[2], 10.0, reason: '补满到 100s');
    });

    test('不设占比（bossShare=0）→ 还是老的均匀铺法', () async {
      final sleeps = <double>[];
      final sim = BattleSim(
        request: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{
              'code': 200,
              'rnd': 1,
              'drops': <Object?>[
                <String, Object?>{'type': 'item', 'subType': 'x', 'count': 1, 'index': 0, 'monsterId': 50214},
                <String, Object?>{'type': 'item', 'subType': 'x', 'count': 1, 'index': 1, 'monsterId': 50614},
              ],
            };
          }
          return <String, Object?>{'code': 200};
        },
        sleep: (d) async => sleeps.add(d.inMicroseconds / 1e6),
        clock: () => 0.0,
        rand: () => 0.5,
      );
      await sim.run(mid: 1, clearTime: const Duration(seconds: 100));
      // 2 拨 → 45 / 90（老行为：均匀铺到 90%）
      expect(sleeps[0], 45.0);
      expect(sleeps[1], 45.0);
    });
  });

  // 保证 `clearSplitFor` 的契约没被改坏（链上总和 = 总时长）
  test('clearSplitFor：总和 = 总时长，每关 ≥1', () {
    expect(clearSplitFor(5, 2), <int>[3, 2]);
    expect(clearSplitFor(30, 4), <int>[8, 8, 7, 7]);
    expect(clearSplitFor(0, 0), isEmpty);
  });
}
