import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/battle_sim.dart';
import 'package:zm5/battle/timeline.dart';

void main() {
  /// 领取排空会补几次"轮询"小睡（0.15s），断言时允许尾部有这些小值。
  void expectSleeps(List<Duration> got, List<double> wantSec) {
    expect(got.length, greaterThanOrEqualTo(wantSec.length));
    for (var i = 0; i < wantSec.length; i++) {
      final diff = got[i].inMicroseconds / 1e6 - wantSec[i];
      expect(diff.abs(), lessThan(0.05), reason: '第 $i 段 sleep=${got[i]} vs ${wantSec[i]}s');
    }
    for (final extra in got.skip(wantSec.length)) {
      expect(extra.inMilliseconds, lessThanOrEqualTo(200), reason: '多出来的只能是排空轮询');
    }
  }

  /// **固定时钟**（返回恒 0）=「每个事件耗时 0 秒」。
  ///
  /// 断言 sleep 时长前**必须**注入它，否则时间线是按真实秒表推进的
  /// （`BattleSim.clock` 的说明）：机器被抢占或撞上 GC 时，同一条用例的
  /// 0.05ms 会量成 60ms，后面要睡的时间就被多扣掉 60ms，断言随即变红
  /// （实测约 1/8 概率偶发）。
  double fixedClock() => 0;

  test('create→领掉落→finish：rnd 异或、star/starInfo 一起上送、during 与掉落一起排进时间线、可注入 sleep', () async {
    final calls = <(String, Object?)>[];
    final sleeps = <Duration>[];
    final order = <String>[];
    final sim = BattleSim(
      request: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1234,
            'drops': <Object?>[
              {'type': 'item', 'subType': '101005001', 'count': 1},
              {'type': 'coin', 'subType': 'spirit', 'count': 5},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async => sleeps.add(d),
      clock: fixedClock,
      rand: () => 0.5, // myRand = ceil(0.5*10000) = 5000；r = ceil(0.5*10000) = 5000
    );

    final res = await sim.run(
      mid: 30060,
      clearTime: const Duration(seconds: 10),
      during: <TimelineEntry<Future<void> Function()>>[
        TimelineEntry<Future<void> Function()>(
          () async => order.add('item'),
          50,
        ),
      ],
    );

    // 官方正常副本不先发 canEnterCopy；掉落每件一次 syncDropInfo（都在 finish 之前）。
    expect(calls.map((c) => c.$1).toList(), <String>[
      'scene.copyHandler.createSinglePlayerCopy',
      'scene.copyHandler.syncDropInfo',
      'scene.copyHandler.syncDropInfo',
      'scene.copyHandler.finishSingleCopy',
    ]);
    expect(calls[0].$2, <String, Object?>{'mid': 30060, 'costGem': 0, 'rnd': 5000});
    // index = (dropIndex + r) ^ (ServerRand ^ MyRand)；key = r ^ MyRand
    // ServerRand=1234, MyRand=5000, r=5000 → xor=5978；key = 5000^5000 = 0
    expect(calls[1].$2, <String, Object?>{'index': 5000 ^ 5978, 'key': 0});
    expect(calls[2].$2, <String, Object?>{'index': 5001 ^ 5978, 'key': 0});
    final fin = calls[3].$2! as Map;
    expect(fin['rnd'], 1234 ^ 5000);
    expect(fin['win'], 1);
    // 星级：`star` = `starInfo` 的位数，**两个都上送**（官方 body 九字段）。
    // 本用例没给 `starInfo` → 用缺省 1（= 只声称「完成」，无分表时的真服实测口径）。
    expect(fin['starInfo'], 1);
    expect(fin['star'], 1);
    expect(order, <String>['item']);
    // 这两件都没有 index 字段 → 算同一拨 → 落在 90%（9s）；道具消耗在 50%（5s）
    expectSleeps(sleeps, <double>[5, 4, 1]);
    expect(res.serverRnd, 1234);
    expect(res.myRand, 5000);
    expect(res.dropsClaimed, 2);
  });

  test('注入时钟：事件耗时会从后面要睡的时间里扣掉（可确定复现）', () async {
    final sleeps = <Duration>[];
    var fakeNow = 0.0; // 假时钟：由事件体自己往前拨
    final sim = BattleSim(
      request: (route, body) async =>
          route.endsWith('createSinglePlayerCopy')
              ? <String, Object?>{
                  'code': 200,
                  'rnd': 1234,
                  'drops': <Object?>[
                    {'type': 'item', 'subType': '101005001', 'count': 1},
                  ],
                }
              : <String, Object?>{'code': 200},
      sleep: (d) async => sleeps.add(d),
      clock: () => fakeNow,
      rand: () => 0.5,
    );

    await sim.run(
      mid: 1,
      clearTime: const Duration(seconds: 10),
      // 5s 处的事件「花掉」0.3 秒（真实秒表下量到的就是这么大）。
      during: <TimelineEntry<Future<void> Function()>>[
        TimelineEntry<Future<void> Function()>(() async => fakeNow += 0.3, 50),
      ],
    );
    await sim.idle;

    // 5s 那个事件多花了 0.3s → 下一段只睡 9 - 5.3 = 3.7s，而不是 4s。
    // **这条断言只有注入时钟才可能稳定成立**，它守的就是「扣减」这个行为。
    expectSleeps(sleeps, <double>[5, 3.7, 1]);
  });

  test('掉落按「拨」铺开：同一拨同时领，各拨按击杀顺序分散；atOnce 才进本即领', () async {
    List<Object?> drops() => <Object?>[
          {'type': 'coin', 'subType': 'spirit', 'index': 0, 'count': 1},
          {'type': 'item', 'subType': '101005001', 'index': 0, 'count': 1},
          {'type': 'coin', 'subType': 'spirit', 'index': 1, 'count': 1},
        ];
    final syncs = <Object?>[];
    final sleeps = <Duration>[];
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 100, 'drops': drops()};
        }
        if (route.endsWith('syncDropInfo')) syncs.add(body);
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async => sleeps.add(d),
      clock: fixedClock,
      rand: () => 0.5,
    );

    // 2 拨 → 45% 与 90% → 4.5s / 9s
    final r = await sim.run(mid: 1, clearTime: const Duration(seconds: 10));
    await sim.idle; // 领取走后台队列（任务流程不等它），测试要等排空
    expect(syncs, hasLength(3));
    expect(r.dropsClaimed, 3);
    // 2 拨 → 45% 与 90% → 4.5s / 9s（后台队列不占关卡时长）
    expectSleeps(sleeps, <double>[4.5, 4.5, 1]);

    // atOnce：进本就把 3 件排进队列，时间线里没有掉落（只剩收尾那一次 sleep）
    syncs.clear();
    sleeps.clear();
    final r2 = await sim.run(
      mid: 1,
      clearTime: const Duration(seconds: 10),
      dropTiming: DropClaimTiming.atOnce,
    );
    await sim.idle;
    expect(syncs, hasLength(3));
    expect(r2.dropsClaimed, 3);
    expectSleeps(sleeps, <double>[10]);
  });

  test('领奖走后台队列：慢网络也不把关卡时长拖长（不阻塞任务）', () async {
    var sent = 0;
    final sleeps = <Duration>[];
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              for (var i = 0; i < 20; i++)
                <String, Object?>{'type': 'item', 'subType': '$i', 'index': 0},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          await Future<void>.delayed(const Duration(milliseconds: 20)); // 假网络：每件 20ms
          sent++;
        }
        return <String, Object?>{'code': 200};
      },
      // 记录每一段 sleep（而不是拿墙钟 `DateTime.now()` 量总时长 —— 多工作区并行跑
      // 测试、CPU 争用时那会把 200ms 的关量成 800ms，实测偶发红）。
      // 固定时钟让「该睡多久」只由时间线决定，与真实耗时无关 → 断言完全确定。
      sleep: (d) async {
        sleeps.add(d);
        await Future<void>.delayed(d);
      },
      clock: fixedClock,
      rand: () => 0.5,
    );

    final r = await sim.run(
      mid: 1,
      clearTime: const Duration(milliseconds: 200),
    );

    expect(r.dropsClaimed, 20); // 计数 = 已排进队列的件数
    // 关卡自身只按 clearTime 推进（90% 处的拨 + 尾部 10% = 0.18s + 0.02s），
    // 20 件各 20ms 的领取走后台并发池、不占关卡时长 —— 这就是「不阻塞」要证明的。
    expectSleeps(sleeps, <double>[0.18, 0.02]);
    await sim.idle; // 排空：后台把剩下的发完
    expect(sent, 20);
  });

  test('默认不发 canEnterCopy（precheck 打开才发）', () async {
    final calls = <String>[];
    final sim = BattleSim(
      request: (route, body) async {
        calls.add(route);
        return <String, Object?>{'code': 200, 'rnd': 1};
      },
      sleep: (d) async {},
      rand: () => 0,
    );
    await sim.run(mid: 1, clearTime: Duration.zero);
    expect(calls, <String>[
      'scene.copyHandler.createSinglePlayerCopy',
      'scene.copyHandler.finishSingleCopy',
    ]);

    calls.clear();
    await sim.run(mid: 1, clearTime: Duration.zero, precheck: true);
    expect(calls.first, 'scene.copyHandler.canEnterCopy');
  });

  test('噩梦（treasure）：getDungeonTreasureDrop → 逐件 getDungeonTreasureReward；空则不翻牌',
      () async {
    final calls = <(String, Object?)>[];
    final sim = BattleSim(
      request: (route, body) async {
        calls.add((route, body));
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 99};
        }
        if (route.endsWith('getDungeonTreasureDrop')) {
          return <String, Object?>{
            'code': 200,
            'drop': <Object?>[
              {'type': 'coin', 'subType': 'exp', 'count': 10, 'dropIndex': 0},
              {'type': 'item', 'subType': '101005001', 'count': 1, 'dropIndex': 1},
            ],
          };
        }
        if (route.endsWith('getCard')) {
          return <String, Object?>{
            'code': 200,
            'items': <Object?>['101005002', '101005003'],
          };
        }
        if (route.endsWith('turnCard')) {
          return <String, Object?>{
            'code': 200,
            'give': <Object?>[
              {'type': 'item', 'subType': '101005002', 'count': 1},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      rand: () => 0.5,
    );
    final res = await sim.run(
      mid: 40010,
      clearTime: Duration.zero,
      dropClaim: DropClaimMode.treasure,
      claimRoute: 'scene.copyHandler.getCard',
      turnCardRoute: kTurnCardRoute,
    );
    expect(calls.map((c) => c.$1).toList(), <String>[
      'scene.copyHandler.createSinglePlayerCopy',
      'scene.copyHandler.getDungeonTreasureDrop',
      'scene.copyHandler.getDungeonTreasureReward',
      'scene.copyHandler.getDungeonTreasureReward',
      'scene.copyHandler.finishSingleCopy',
      'scene.copyHandler.getCard',
      'scene.copyHandler.turnCard',
    ]);
    expect(calls[2].$2, <String, Object?>{'i': 0});
    expect(calls[3].$2, <String, Object?>{'i': 1});
    expect(res.hasReward, isTrue);
    // 牌面 `items` 不是到手；只有 turnCard 的 give 才算。
    expect(res.gained['item|101005002'], 1);
    expect(res.gained.containsKey('item|101005003'), isFalse);
  });

  test('不领宝箱（skipTreasureClaim）→ 不发 getCard / turnCard（噩梦一键通关）', () async {
    // 用户 2026-11-03 八轮实测：噩梦一键通关第一关就挂在这里 ——
    // 跳过了宝箱领取，却仍然发 `getCard`，服务端回
    // `500 未获得宝箱,无法翻牌`，整轮被判失败（结果句「0/18 轮」）。
    // 语义：不领宝箱 = 这关没有宝箱可翻 → 判「无奖励」，通关结算照常。
    final calls = <String>[];
    final sim = BattleSim(
      request: (route, body) async {
        calls.add(route);
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 5};
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      rand: () => 0.5,
    );
    final res = await sim.run(
      mid: 40010,
      clearTime: Duration.zero,
      dropClaim: DropClaimMode.treasure,
      claimRoute: 'scene.copyHandler.getCard',
      turnCardRoute: kTurnCardRoute,
      skipTreasureClaim: true,
    );
    expect(calls, isNot(contains('scene.copyHandler.getDungeonTreasureDrop')));
    expect(calls, isNot(contains('scene.copyHandler.getCard')));
    expect(calls, isNot(contains('scene.copyHandler.turnCard')));
    expect(calls, contains('scene.copyHandler.finishSingleCopy'), reason: '通关结算照常');
    expect(res.hasReward, isFalse);
    expect(res.finish, isNotNull);
  });

  test('第一张翻牌应免费：turnCard 出现 consume → 抛错，不静默花材料', () async {
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 1};
        }
        if (route.endsWith('getCard')) {
          return <String, Object?>{
            'code': 200,
            'items': <Object?>['101005002'],
          };
        }
        if (route.endsWith('turnCard')) {
          return <String, Object?>{
            'code': 200,
            'consume': <Object?>[
              {'type': 'item', 'subType': '101026001', 'count': 1},
            ],
            'give': <Object?>[
              {'type': 'item', 'subType': '101005002', 'count': 1},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      rand: () => 0.5,
    );
    expect(
      () => sim.run(
        mid: 40010,
        clearTime: Duration.zero,
        claimRoute: 'scene.copyHandler.getCard',
        turnCardRoute: kTurnCardRoute,
      ),
      throwsA(isA<BattleRejected>()),
    );
  });

  test('噩梦宝箱：getDungeonTreasureDrop 在战斗时长走完之后才发（不在进本时抢跑）', () async {
    // 逻辑时间：由注入的 sleep 累计（没有真实等待，时间只由时间线决定）。
    var elapsedMs = 0;
    final at = <String, int>{};
    final order = <String>[];
    final phases = <String>[];
    final sim = BattleSim(
      request: (route, body) async {
        at[route] = elapsedMs;
        order.add(route);
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{'code': 200, 'rnd': 7};
        }
        if (route.endsWith('getDungeonTreasureDrop')) {
          return <String, Object?>{
            'code': 200,
            'drop': <Object?>[
              {'type': 'coin', 'subType': 'exp', 'count': 10, 'dropIndex': 0},
              {'type': 'item', 'subType': '101005001', 'count': 1, 'dropIndex': 1},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async => elapsedMs += d.inMilliseconds,
      clock: fixedClock,
      rand: () => 0.5,
    );

    final res = await sim.run(
      mid: 40010,
      clearTime: const Duration(seconds: 3),
      dropClaim: DropClaimMode.treasure,
      onProgress: (f, e, t, phase) => phases.add(phase),
    );

    const dropRoute = 'scene.copyHandler.getDungeonTreasureDrop';
    const rewardRoute = 'scene.copyHandler.getDungeonTreasureReward';
    const finishRoute = 'scene.copyHandler.finishSingleCopy';
    // 官方 `E8998.as:151-186` 的 `ToPlayDead`：宝箱怪被打死那一刻才取宝箱 → 逐件拾取 → 才结算。
    // 所以这条路由必须出现在**战斗时长走完之后**（3 秒关 = ≥3000ms），且在 finish 之前。
    expect(at[dropRoute]!, greaterThanOrEqualTo(3000),
        reason: '进本（0ms）就取宝箱 = 抢跑，服务端那一箱还没生成');
    expect(at[rewardRoute]!, greaterThanOrEqualTo(3000));
    expect(order.indexOf(dropRoute), lessThan(order.indexOf(finishRoute)));
    expect(order.indexOf(rewardRoute), lessThan(order.indexOf(finishRoute)));
    // 逐件推进度：开宝箱 1/2 → 2/2（复用 claimsSent / claimsTotal）。
    expect(phases, containsAll(<String>['开宝箱 1/2', '开宝箱 2/2']));
    expect(res.hasReward, isTrue);
    expect(res.dropsClaimed, 2, reason: '宝箱件数也要算进「领到 N 件」');
  });

  test('噩梦宝箱为空 → 有奖励=false、不翻牌', () async {
    final calls = <String>[];
    final sim = BattleSim(
      request: (route, body) async {
        calls.add(route);
        if (route.endsWith('getDungeonTreasureDrop')) {
          return <String, Object?>{'code': 200, 'drop': <Object?>[]};
        }
        return <String, Object?>{'code': 200, 'rnd': 1};
      },
      sleep: (d) async {},
      rand: () => 0,
    );
    final res = await sim.run(
      mid: 40010,
      clearTime: Duration.zero,
      dropClaim: DropClaimMode.treasure,
      claimRoute: 'scene.copyHandler.getCard',
      turnCardRoute: kTurnCardRoute,
    );
    expect(res.hasReward, isFalse);
    expect(calls.contains('scene.copyHandler.getCard'), isFalse);
    expect(calls.contains('scene.copyHandler.turnCard'), isFalse);
  });

  group('petForest（神兽森林：补发 getSelectMonster + 只领选中怪的掉落）', () {
    test('默认不发（其它玩法官方也不发）', () async {
      final calls = <(String, Object?)>[];
      final sim = BattleSim(
        request: (route, body) async {
          calls.add((route, body));
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        rand: () => 0.5,
      );
      await sim.run(mid: 1, clearTime: Duration.zero);
      expect(calls.map((c) => c.$1).toList(), <String>[
        'scene.copyHandler.createSinglePlayerCopy',
        'scene.copyHandler.finishSingleCopy',
      ]);
    });

    test('petForest=true → create 之后**立刻**发一次空的 getSelectMonster', () async {
      final calls = <(String, Object?)>[];
      final sim = BattleSim(
        request: (route, body) async {
          calls.add((route, body));
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        rand: () => 0.5,
      );
      await sim.run(
        mid: 300101,
        clearTime: Duration.zero,
        petForest: true,
      );
      expect(calls.map((c) => c.$1).toList(), <String>[
        'scene.copyHandler.createSinglePlayerCopy',
        'scene.copyHandler.getSelectMonster',
        'scene.copyHandler.finishSingleCopy',
      ]);
      // 官方 `new RequestVO("scene.copyHandler.getSelectMonster",null,...)`：**空 body**
      expect(calls[1].$2, isEmpty);
    });

    test('只领**选中那只怪**的掉落（整关 5 只的 drops 都回来了）', () async {
      final synced = <Object?>[];
      final sim = BattleSim(
        request: (route, body) async {
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{
              'code': 200,
              'rnd': 1,
              // 整关三只怪各两件（真服实测就是「整关每只怪各一份」）。
              'drops': <Object?>[
                for (final id in <int>[701101, 701102, 701103])
                  for (var i = 0; i < 2; i++)
                    <String, Object?>{
                      'type': 'item',
                      'subType': '101001001',
                      'count': 1,
                      'monsterId': id,
                      'index': i,
                    },
              ],
            };
          }
          if (route.endsWith('getSelectMonster')) {
            // 实测形状：外层按关卡 id，内层 `{怪id: [出生点, 序号]}`。
            return <String, Object?>{
              'code': 200,
              'selectMonster': <String, Object?>{
                '300101': <String, Object?>{
                  '701102': <Object?>[100, 1],
                },
                'time': 123,
              },
            };
          }
          if (route.endsWith('syncDropInfo')) synced.add(body);
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        rand: () => 0.5,
        claimConcurrency: 1,
      );
      final r = await sim.run(
        mid: 300101,
        clearTime: Duration.zero,
        petForest: true,
      );
      // 只发选中那只（701102）的两件；另外四件**一件都不许发** ——
      // 发出去就是 `500 怪物数据异常` + 踢号（2026-10-28 事故）。
      expect(synced.length, 2);
      expect(r.dropsClaimed, 2);
      expect(sim.claimSkipReason, isNull);
      // 击杀数也只数选中那只：两件同 `index` 不同 → 2 次。
      expect(r.killMonsterCnt, 2);
    });

    test('拿不到选中怪 → **一件都不领**，但照常结算（不踩「怪物数据异常」）', () async {
      final calls = <String>[];
      final sim = BattleSim(
        request: (route, body) async {
          calls.add(route);
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{
              'code': 200,
              'rnd': 1,
              'drops': <Object?>[
                <String, Object?>{
                  'type': 'item',
                  'subType': '101001001',
                  'count': 1,
                  'monsterId': 701101,
                  'index': 0,
                },
              ],
            };
          }
          if (route.endsWith('getSelectMonster')) {
            return <String, Object?>{'code': 500, 'error': '换怪失败'};
          }
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        rand: () => 0.5,
      );
      final r = await sim.run(
        mid: 300101,
        clearTime: Duration.zero,
        petForest: true,
      );
      expect(r.dropsClaimed, 0);
      expect(calls, isNot(contains('scene.copyHandler.syncDropInfo')));
      expect(calls, contains('scene.copyHandler.finishSingleCopy'));
      expect(sim.claimSkipReason, isNotNull);
    });

    test('回包里没有本关这一行 → 同样一件都不领', () async {
      final calls = <String>[];
      final sim = BattleSim(
        request: (route, body) async {
          calls.add(route);
          if (route.endsWith('createSinglePlayerCopy')) {
            return <String, Object?>{
              'code': 200,
              'rnd': 1,
              'drops': <Object?>[
                <String, Object?>{
                  'type': 'item',
                  'subType': '101001001',
                  'count': 1,
                  'monsterId': 701101,
                  'index': 0,
                },
              ],
            };
          }
          if (route.endsWith('getSelectMonster')) {
            // 只给了别的关（服务端没排到本关时会这样）。
            return <String, Object?>{
              'code': 200,
              'selectMonster': <String, Object?>{
                '300102': <String, Object?>{
                  '700201': <Object?>[100, 1],
                },
              },
            };
          }
          return <String, Object?>{'code': 200, 'rnd': 1};
        },
        sleep: (d) async {},
        rand: () => 0.5,
      );
      await sim.run(
        mid: 300101,
        clearTime: Duration.zero,
        petForest: true,
      );
      expect(calls, isNot(contains('scene.copyHandler.syncDropInfo')));
      expect(sim.claimSkipReason, isNotNull);
    });
  });

  test('回包 code != 200 → 抛 BattleRejected（不把被拒当成功）', () async {
    final sim = BattleSim(
      request: (route, body) async => route.endsWith('createSinglePlayerCopy')
          ? <String, Object?>{'code': 500, 'error': '次数已用完'}
          : <String, Object?>{'code': 200, 'rnd': 1},
      sleep: (d) async {},
      rand: () => 0,
    );
    await expectLater(
      sim.run(mid: 1, clearTime: Duration.zero),
      throwsA(isA<BattleRejected>()),
    );
  });

  test('并发领取：限并发（在飞 ≤ N）、每件都发到、0 失败', () async {
    var inFlight = 0;
    var maxInFlight = 0;
    var sent = 0;
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              for (var i = 0; i < 40; i++)
                <String, Object?>{'type': 'item', 'subType': '', 'index': 0},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          inFlight++;
          if (inFlight > maxInFlight) maxInFlight = inFlight;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          inFlight--;
          sent++;
        }
        return <String, Object?>{'code': 200};
      },
      sleep: Future<void>.delayed,
      claimConcurrency: 8,
      rand: () => 0.5,
    );
    final r = await sim.run(mid: 1, clearTime: Duration.zero);
    expect(r.dropsClaimed, 40);
    expect(sent, 40, reason: '一件都不能少');
    expect(maxInFlight, greaterThan(1), reason: '确实并发了');
    expect(maxInFlight, lessThanOrEqualTo(8), reason: '并发要有上限');
    expect(sim.queueErrors, isEmpty);
  });

  test('累计口径：中途关卡的被拒件数不因下一关清零而丢（totalClaimsRejected）', () async {
    var claimNo = 0;
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              <String, Object?>{'type': 'item', 'subType': '', 'index': 0},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          claimNo++;
          // 第 1 件被拒（背包满 201），第 2 件成功。
          return claimNo == 1
              ? <String, Object?>{'code': 201, 'error': '背包满了'}
              : <String, Object?>{'code': 200};
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      claimConcurrency: 1, // 串行 → 第 1 件一定是「被拒」那件
      rand: () => 0.5,
    );
    await sim.run(mid: 1, clearTime: Duration.zero);
    expect(sim.claimsRejected, 1);
    expect(sim.totalClaimsRejected, 1);

    // 换下一关：`claimsRejected` / `queueErrors` 按关清零（本关口径），
    // 但**任务级累计**必须留着 —— 刷图一个任务里 `sim` 是复用的，
    // 收尾日志只读 `claimsRejected` 会把上一关的失败漏报成「全领到了」。
    await sim.run(mid: 2, clearTime: Duration.zero);
    expect(sim.claimsRejected, 0, reason: '这是「本关」的计数');
    expect(sim.queueErrors, isEmpty, reason: '同上，按关清零');
    expect(sim.totalClaimsRejected, 1, reason: '累计不能清零，否则收尾日志漏报上一关');
    expect(sim.totalQueueErrors, contains('背包满了'));
  });

  test('并发领取：**跨拨**也并行（老做法"每拨一个串行 job"会把关卡拖长）', () async {
    var inFlight = 0;
    var maxInFlight = 0;
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            // 4 拨、每拨只 3 件（< 并发数 8）→ 只有"跨拨并行"才可能同时 8 件在飞。
            // 老做法是每拨一个 job 串在一根链上 → 峰值只能是 3，一关 196 件就要发 ~7 秒。
            'drops': <Object?>[
              for (var w = 0; w < 4; w++)
                for (var i = 0; i < 3; i++)
                  <String, Object?>{'type': 'item', 'subType': '', 'index': w},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          inFlight++;
          if (inFlight > maxInFlight) maxInFlight = inFlight;
          await Future<void>.delayed(const Duration(milliseconds: 200));
          inFlight--;
        }
        return <String, Object?>{'code': 200};
      },
      // 每拨之间 ~50ms（clearTime 220ms → 4 拨落在 5%/10%/15%/20%*…），
      // 而每件要 200ms → 4 拨会同时挂在池子里 → 峰值必须能到 8。
      claimConcurrency: 8,
      rand: () => 0.5,
    );
    final r = await sim.run(mid: 1, clearTime: const Duration(milliseconds: 220));
    expect(r.dropsClaimed, 12);
    expect(maxInFlight, greaterThan(3), reason: '跨拨并行：4 拨 × 3 件，池子要能同时发 8 件（老做法只能 3）');
    expect(maxInFlight, lessThanOrEqualTo(8), reason: '并发上限 8');
  });

  test('离开关卡前排空：finish 一定在所有领取之后（否则服务端不认）', () async {    final order = <String>[];
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              for (var i = 0; i < 10; i++)
                <String, Object?>{'type': 'item', 'subType': '', 'index': 0},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          order.add('sync');
        }
        if (route.endsWith('finishSingleCopy')) order.add('finish');
        return <String, Object?>{'code': 200};
      },
      sleep: Future<void>.delayed,
      claimConcurrency: 4,
      rand: () => 0.5,
    );
    await sim.run(mid: 1, clearTime: Duration.zero);
    expect(order.where((e) => e == 'sync').length, 10);
    expect(order.last, 'finish', reason: 'finish 必须在排空之后');
  });

  test('并发数 0（存档里的非法值）→ 至少按 1 跑，不死循环', () async {
    var sent = 0;
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              for (var i = 0; i < 3; i++)
                <String, Object?>{'type': 'item', 'subType': '', 'index': 0},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) sent++;
        return <String, Object?>{'code': 200};
      },
      sleep: Future<void>.delayed,
      claimConcurrency: 0,
      rand: () => 0.5,
    );
    final r = await sim
        .run(mid: 1, clearTime: Duration.zero)
        .timeout(const Duration(seconds: 5));
    expect(r.dropsClaimed, 3);
    expect(sent, 3, reason: '一件都不能少');
  });

  test('totalClaimed：**跨轮不清零**（claimsSent 每关清零，它一直累加）', () async {
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              <String, Object?>{'type': 'item', 'subType': '101005001', 'index': 0},
              <String, Object?>{'type': 'item', 'subType': '101005002', 'index': 0},
            ],
          };
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      clock: fixedClock,
      rand: () => 0.5,
    );
    await sim.run(mid: 1, clearTime: Duration.zero);
    expect(sim.claimsSent, 2, reason: '本关已发 2 件');
    expect(sim.totalClaimed, 2);
    // 第二轮：`claimsSent` 归零重数，`totalClaimed` 接着上一轮加。
    await sim.run(mid: 1, clearTime: Duration.zero);
    expect(sim.claimsSent, 2, reason: '每关清零 → 只描述本关');
    expect(sim.totalClaimed, 4, reason: '任务级累计 → 2 + 2');
  });

  test('totalClaimed：**被拒的不算**（背包满 201 → 只累计真到手的）', () async {
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('createSinglePlayerCopy')) {
          return <String, Object?>{
            'code': 200,
            'rnd': 1,
            'drops': <Object?>[
              <String, Object?>{'type': 'item', 'subType': '101005001', 'index': 0},
              <String, Object?>{'type': 'item', 'subType': '101005002', 'index': 1},
            ],
          };
        }
        if (route.endsWith('syncDropInfo')) {
          return <String, Object?>{'code': 201, 'error': '背包已满'};
        }
        return <String, Object?>{'code': 200};
      },
      sleep: (d) async {},
      clock: fixedClock,
      rand: () => 0.5,
    );
    await sim.run(mid: 1, clearTime: Duration.zero);
    expect(sim.claimsSent, 2);
    expect(sim.totalClaimsRejected, 2);
    expect(sim.totalClaimed, 0, reason: '两件都没到手 → 累计不能虚报');
  });

  test('totalClaimed：宝箱（treasure）按箱内件数累计', () async {
    final sim = BattleSim(
      request: (route, body) async {
        if (route.endsWith('getDungeonTreasureDrop')) {
          return <String, Object?>{
            'code': 200,
            'drop': <Object?>[
              {'type': 'coin', 'subType': 'exp', 'count': 10, 'dropIndex': 0},
              {'type': 'item', 'subType': '101005001', 'count': 1, 'dropIndex': 1},
            ],
          };
        }
        return <String, Object?>{'code': 200, 'rnd': 1};
      },
      sleep: (d) async {},
      clock: fixedClock,
      rand: () => 0.5,
    );
    await sim.run(
      mid: 40010,
      clearTime: Duration.zero,
      dropClaim: DropClaimMode.treasure,
    );
    expect(sim.totalClaimed, 2);
  });
}
