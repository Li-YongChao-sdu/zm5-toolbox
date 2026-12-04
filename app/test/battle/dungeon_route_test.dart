import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/dungeon_route.dart';

import 'package:zm5/gameinfo/service.dart';

import '../gameinfo/local_config.dart';

/// 主线地图流程表（`assets/gameinfo/DungeonRoute.json`）—— 解析 + 路径拆解 + 生成物不变量。
///
/// 背景：主线关的"通关"往往不在本关地图里 —— 本关地图常常只有一扇门通向它的 **BOSS 关**
/// （打完 BOSS 关才算通关本关，服务端按 `finishBId` 记账）。官方靠"走地图上的门"表达这件事，
/// 详见 `docs/MAP-REF.md §4.2/§5.1`。
void main() {
  Object? Function(String) tablesOf(Object? route) =>
      (t) => t == 'DungeonRoute' ? route : null;

  group('dungeonRouteOf', () {
    test('main / extra 都解析；本关不重复（表里是相对路径）', () {
      final t = tablesOf(<String, Object?>{
        'levels': <String, Object?>{
          '14': <String, Object?>{
            'main': <Object?>[1008],
            'extra': <Object?>[1009, 1010, 1008],
          },
        },
      });
      expect(dungeonRouteOf(t, 14).main, <int>[1008]);
      expect(dungeonRouteOf(t, 14).extra, <int>[1009, 1010, 1008]);
      expect(dungeonRouteOf(t, 14).hasExtra, isTrue);
    });

    test('只写 extra（本关自己有结算门）→ main 为空', () {
      final t = tablesOf(<String, Object?>{
        'levels': <String, Object?>{
          '5': <String, Object?>{
            'extra': <Object?>[1002, 1003],
          },
        },
      });
      expect(dungeonRouteOf(t, 5).main, isEmpty);
      expect(dungeonRouteOf(t, 5).extra, <int>[1002, 1003]);
    });

    test('表里没有 / 表拿不到 / mid 非法 → none（= 进本关→结算本关）', () {
      final t = tablesOf(<String, Object?>{
        'levels': <String, Object?>{
          '9': <String, Object?>{
            'main': <Object?>[1006],
          },
        },
      });
      expect(dungeonRouteOf(t, 10), DungeonRoute.none);
      expect(dungeonRouteOf(t, 9).main, <int>[1006]);
      expect(dungeonRouteOf(null, 9), DungeonRoute.none);
      expect(dungeonRouteOf(tablesOf(null), 9), DungeonRoute.none);
      expect(dungeonRouteOf(t, 0), DungeonRoute.none);
      expect(dungeonRouteOf(t, -1), DungeonRoute.none);
      // 表结构不对（不是 map / 没有 levels）也不炸
      expect(dungeonRouteOf(tablesOf(<Object?>[1, 2]), 9), DungeonRoute.none);
      expect(dungeonRouteOf(tablesOf('x'), 9), DungeonRoute.none);
    });

    test('脏数据过滤：0 / 负数 / 非数字丢掉', () {
      final t = tablesOf(<String, Object?>{
        'levels': <String, Object?>{
          '1': <String, Object?>{
            'main': <Object?>[101, 0, -3, 'x', null, 102],
          },
        },
      });
      expect(dungeonRouteOf(t, 1).main, <int>[101, 102]);
    });

    test('键为 int 也认（jsonMap 可能被 normalize 过）', () {
      final t = tablesOf(<String, Object?>{
        'levels': <Object?, Object?>{
          9: <String, Object?>{
            'main': <Object?>[1006],
          },
        },
      });
      expect(dungeonRouteOf(t, 9).main, <int>[1006]);
    });
  });

  group('dungeonRuns', () {
    final Object? Function(String) t = tablesOf(<String, Object?>{
      'levels': <String, Object?>{
        '5': <String, Object?>{
          'extra': <Object?>[1002, 1003],
        },
        '9': <String, Object?>{
          'main': <Object?>[1006],
        },
      },
    });

    test('缺省：只跑本关', () {
      expect(dungeonRuns(tablesOf(null), 1), <List<int>>[
        <int>[1],
      ]);
      expect(dungeonRuns(t, 5), <List<int>>[
        <int>[5],
      ]);
    });

    test('有 main：路径 = 本关 + 必经（含本关 id，按序）', () {
      expect(dungeonRuns(t, 9), <List<int>>[
        <int>[9, 1006],
      ]);
    });

    test('withExtra：改走额外分支（**替换**必经）；没勾就不改', () {
      // 勾了 → 只跑支线（这里 extra = [1002, 1003]），**不再跑** [5] 那条必经
      expect(dungeonRuns(t, 5, withExtra: true), <List<int>>[
        <int>[5, 1002, 1003],
      ]);
      expect(dungeonRuns(t, 5), <List<int>>[
        <int>[5],
      ]);
      // 只有 main、没有 extra → 勾了也还是必经（没支线可走）
      expect(dungeonRuns(t, 9, withExtra: true), <List<int>>[
        <int>[9, 1006],
      ]);
    });

    test('extra 与 main 同末端（如 14 施雨台）→ 勾选只跑 extra，不重复结算', () {
      final t14 = tablesOf(<String, Object?>{
        'levels': <String, Object?>{
          '14': <String, Object?>{
            'main': <Object?>[1008],
            'extra': <Object?>[1009, 1010, 1008],
          },
        },
      });
      expect(dungeonRuns(t14, 14), <List<int>>[
        <int>[14, 1008],
      ]);
      expect(dungeonRuns(t14, 14, withExtra: true), <List<int>>[
        <int>[14, 1009, 1010, 1008],
      ]);
    });
  });

  group('dungeonRouteOf / dungeonRuns：随机房间（九宫塔各层）', () {
    final t = tablesOf(<String, Object?>{
      'levels': <String, Object?>{
        '100021': <String, Object?>{
          'rooms': <String, Object?>{
            'pool': <Object?>[100022, 100023, 100024, 100025],
            'count': 2,
          },
          'main': <Object?>[100029],
        },
      },
    });

    test('解析 rooms：池 + 抽几间；池空 / count 0 → 没有随机房', () {
      final r = dungeonRouteOf(t, 100021);
      expect(r.roomPool, <int>[100022, 100023, 100024, 100025]);
      expect(r.roomCount, 2);
      expect(r.hasRooms, isTrue);

      final none1 = dungeonRouteOf(
        tablesOf(<String, Object?>{
          'levels': <String, Object?>{
            '1': <String, Object?>{
              'rooms': <String, Object?>{'pool': <Object?>[], 'count': 2},
            },
          },
        }),
        1,
      );
      expect(none1.hasRooms, isFalse);
      final none2 = dungeonRouteOf(
        tablesOf(<String, Object?>{
          'levels': <String, Object?>{
            '1': <String, Object?>{
              'rooms': <String, Object?>{
                'pool': <Object?>[2, 3],
                'count': 0,
              },
            },
          },
        }),
        1,
      );
      expect(none2.hasRooms, isFalse);
      // count 超出池大小 → 夹到池大小
      expect(
        dungeonRouteOf(
          tablesOf(<String, Object?>{
            'levels': <String, Object?>{
              '1': <String, Object?>{
                'rooms': <String, Object?>{
                  'pool': <Object?>[2],
                  'count': 9,
                },
              },
            },
          }),
          1,
        ).roomCount,
        1,
      );
    });

    test('抽法可注入 / 默认抽法走注入的随机源 → 结果确定；形状恒为「本关 + count 间房 + main」', () {
      // ① 显式注入 pickRooms（旧接口保留）。
      expect(
        dungeonRuns(
          t,
          100021,
          pickRooms: (pool, count) => pool.take(count).toList(),
        ),
        <List<int>>[
          <int>[100021, 100022, 100023, 100029],
        ],
      );
      expect(
        dungeonRuns(
          t,
          100021,
          pickRooms: (pool, count) => pool.reversed.take(count).toList(),
        ),
        <List<int>>[
          <int>[100021, 100025, 100024, 100029],
        ],
      );
      // ② 默认抽法（`shufflePick`）：注入固定 `rng` → **同一种子两次结果相同**，
      //    且形状恒为「入口 + 池里 2 间不重复 + 结算关」。
      const pool = <int>[100022, 100023, 100024, 100025];
      final a = dungeonRuns(t, 100021, rng: Random(7)).single;
      final b = dungeonRuns(t, 100021, rng: Random(7)).single;
      expect(a, b, reason: '同一固定种子 → 结果可复现');
      expect(a.first, 100021);
      expect(a.last, 100029);
      final rooms = a.sublist(1, a.length - 1);
      expect(rooms, hasLength(2));
      expect(rooms.toSet(), hasLength(2));
      for (final m in rooms) {
        expect(pool, contains(m));
      }
      // ③ 完全不注入（走 `_defaultRng` 兜底）也不炸、形状不变。
      final c = dungeonRuns(t, 100021).single;
      expect(c.first, 100021);
      expect(c.last, 100029);
      expect(c.sublist(1, c.length - 1), hasLength(2));
    });
  });

  group('boss 判定：混合关 / boss 怪集合（不看关卡名）', () {
    final t = tablesOf(<String, Object?>{
      'levels': <String, Object?>{},
      'mixed': <String, Object?>{'5': true, '14': true},
      'bossMonsters': <Object?>[100, 200, 300],
    });

    test('mixed 表里有的关 = 混合关（同一张图既有小怪又有 boss）', () {
      expect(isMixedLevelOf(t, 5), isTrue);
      expect(isMixedLevelOf(t, 14), isTrue);
    });

    test('不在 mixed 表里的关 = 纯小怪房或纯 boss 房（占比设置不该显示）', () {
      expect(isMixedLevelOf(t, 1008), isFalse, reason: '纯 boss 房');
      expect(isMixedLevelOf(t, 1006), isFalse);
      expect(isMixedLevelOf(t, 0), isFalse);
    });

    test('bossMonsters 解析成 id 集合', () {
      expect(bossMonsterIdsOf(t), <int>{100, 200, 300});
    });

    test('表拿不到 / 结构不对 → 不炸，当"没有混合关、没有 boss 怪"', () {
      expect(isMixedLevelOf(null, 5), isFalse);
      expect(bossMonsterIdsOf(null), isEmpty);
      expect(isMixedLevelOf(tablesOf('x'), 5), isFalse);
      expect(isMixedLevelOf(tablesOf(<Object?>[1, 2]), 5), isFalse);
      expect(bossMonsterIdsOf(tablesOf('x')), isEmpty);
      expect(
        bossMonsterIdsOf(
          tablesOf(<String, Object?>{
            'bossMonsters': <Object?>['x', 'y'],
          }),
        ),
        isEmpty,
        reason: '认不出的直接丢，不猜',
      );
    });

    test('mixed 表写成 false / 0 也算"不是混合关"', () {
      final f = tablesOf(<String, Object?>{
        'mixed': <String, Object?>{'7': false, '8': 0, '9': 1},
      });
      expect(isMixedLevelOf(f, 7), isFalse);
      expect(isMixedLevelOf(f, 8), isFalse);
      expect(isMixedLevelOf(f, 9), isTrue);
    });
  });

  group('生成物 DungeonRoute.json 的不变量（读仓库里的真文件）', () {
    late GameInfoService config;
    setUpAll(() async {
      config = await loadLocalConfig();
    });
    Map<String, Object?> readTable(String name) =>
        (config.table(name) as Map).cast<String, Object?>();

    test('每个根都是**入口关**；每一跳都在表里；末关 finishBId 指回本关；随机房间池合法', () {
      final dun = <int, Map<String, Object?>>{
        for (final e in readTable('Dungeon').entries)
          int.parse(e.key): (e.value! as Map).cast<String, Object?>(),
      };
      final levels = (readTable('DungeonRoute')['levels']! as Map)
          .cast<String, Object?>();
      expect(levels, isNotEmpty);

      int iv(Object? v, [int d = 0]) {
        if (v is num) return v.toInt();
        return int.tryParse('$v') ?? d;
      }

      // 主线链（从 1 顺 nextId 走到底）—— 与关卡选择器同款
      final story = <int>{};
      var cur = 1;
      while (dun.containsKey(cur) && story.add(cur)) {
        final n = iv(dun[cur]!['nextId'], -1);
        if (n <= 0 || n == 268435455) break;
        cur = n;
      }

      // 新玩法档入口（与 `lib/tasks/dungeon_modes.dart::kDungeonModeNames` 同一批 type）
      const modeTypes = <int>{25, 27, 1, 8, 13, 21, 4};
      final modes = <int>{
        for (final e in readTable('DungeonHelper').values)
          if (e is Map && modeTypes.contains(iv(e['type'], -1))) iv(e['id']),
      };
      expect(modes, isNotEmpty, reason: '读不到新玩法档入口，测试本身有问题');
      bool entryOk(int id) =>
          iv(dun[id]?['isShowList']) == 1 ||
          (iv(dun[id]?['difficult']) == 0 && story.contains(id)) ||
          modes.contains(id);

      final bad = <String>[];
      final roomsRoots = <int>[];
      for (final e in levels.entries) {
        final root = int.parse(e.key);
        final row = (e.value! as Map).cast<String, Object?>();
        if (!dun.containsKey(root)) {
          bad.add('$root 不在 Dungeon 表');
          continue;
        }
        if (!entryOk(root)) bad.add('$root 不是选择器能选到的入口关');

        // 随机房间（九宫塔各层）：池/个数都要合法
        final rooms = row['rooms'];
        final pool = <int>[];
        if (rooms is Map) {
          roomsRoots.add(root);
          pool.addAll(
            (rooms['pool'] as List? ?? const <Object?>[])
                .map(iv)
                .where((x) => x > 0),
          );
          final count = iv(rooms['count']);
          if (pool.isEmpty) bad.add('$root.rooms.pool 为空');
          if (pool.toSet().length != pool.length)
            bad.add('$root.rooms.pool 有重复');
          if (count < 1 || count > pool.length) {
            bad.add('$root.rooms.count=$count 不在 1..${pool.length}');
          }
          for (final x in pool) {
            if (!dun.containsKey(x)) bad.add('$root.rooms.pool 含未知关卡 $x');
          }
        }
        // **确定性路径**（没有随机房间）才查 `fromId` 祖先规则 —— 主线 BOSS 子关 / 天树王都是这种；
        // 九宫塔那种"入口→房间"的首跳是房间、`fromId` 是哨兵，真服实测服务端照收
        // （`100011→100012→100014` 全 200；跳过房间的 `100011→100014` 被拒 **500 非法进入关卡**）。
        final strict = pool.isEmpty;

        for (final field in <String>['main', 'extra']) {
          final p = row[field];
          if (p == null) continue;
          if (p is! List || p.isEmpty) {
            bad.add('$root.$field 不是非空数组');
            continue;
          }
          final path = p.map(iv).toList();
          if (path.toSet().length != path.length) bad.add('$root.$field 有重复关卡');
          for (var i = 0; i < path.length; i++) {
            final x = path[i];
            final d = dun[x];
            if (d == null) {
              bad.add('$root.$field 含未知关卡 $x');
              continue;
            }
            // 主线档的所有跳都必须是普通档（其余新玩法档不适用）
            if (story.contains(root) && iv(d['difficult']) != 0) {
              bad.add('$root.$field 的 $x 不是普通档');
            }
            if (!strict) continue;
            if (i == 0) {
              if (iv(d['fromId']) != root) {
                bad.add('$root.$field 首跳 $x：fromId=${d['fromId']} != $root');
              }
            } else {
              // 服务端只要求「目标关的直接父关是当前关，或当前关的祖先」（实测见 MAP-REF §3.2）
              final prev = path[i - 1];
              final anc = <int>{};
              var c = prev;
              for (var n = 0; n < 20; n++) {
                final fi = iv(dun[c]?['fromId']);
                if (fi <= 0 || fi == 268435455 || !anc.add(fi)) break;
                c = fi;
              }
              final tf = iv(d['fromId']);
              if (tf != prev && !anc.contains(tf)) {
                bad.add('$root.$field $prev→$x：fromId=$tf 既不是 $prev 也不是它的祖先');
              }
            }
          }
          // 最后一关必须能把本关记账为通关（`finishBId == 本关`）
          final last = path.last;
          if (iv(dun[last]?['finishBId']) != root) {
            bad.add(
              '$root.$field 末关 $last：finishBId=${dun[last]?['finishBId']} != $root',
            );
          }
        }
      }
      expect(bad, isEmpty, reason: '流程表不合法：\n${bad.take(20).join('\n')}');
      // 回归钉子：带随机房间的**就该是九宫塔那 9 个入口层**（新玩法里只有它用 randomBIds）
      expect(roomsRoots, <int>[
        100011,
        100021,
        100031,
        100041,
        100051,
        100061,
        100071,
        100081,
        100091,
      ]);
    });

    test('extra 只存一条路径（1 层）；main 只存一条', () {
      final levels = (readTable('DungeonRoute')['levels']! as Map)
          .cast<String, Object?>();
      for (final e in levels.entries) {
        for (final field in <String>['main', 'extra']) {
          final p = e.value is Map ? (e.value! as Map)[field] : null;
          if (p == null) continue;
          expect(p, isA<List<Object?>>(), reason: '${e.key}.$field 应是数组');
          for (final x in p as List<Object?>) {
            expect(x, isA<num>(), reason: '${e.key}.$field 只装关卡 id（不套两层）');
          }
        }
      }
    });
    test('boss 段：mixed 的每一关都真的是"既有小怪又有 boss"，且反之亦然', () {
      int iv(Object? v, [int d = 0]) =>
          v is num ? v.toInt() : (int.tryParse('$v') ?? d);

      final route = readTable('DungeonRoute');
      final mixed = ((route['mixed'] as Map?) ?? <String, Object?>{})
          .cast<String, Object?>();
      final bossList = (route['bossMonsters'] as List?) ?? const <Object?>[];
      expect(bossList, isNotEmpty, reason: '缺 bossMonsters 段');
      final bosses = bossList.map(iv).toSet();
      expect(bosses, isNotEmpty);

      // 用 `id` **字段**建索引，而不是 JSON 的键：应用识别关卡用的就是 `id`
      // （选择器读 `r['id']`），生成器输出的三份名单也是按 `id` 归的。
      // 两者并非总是相等 —— 全表只有 1 行例外：键 `2100101` / id `1049989`
      // （`转职试玩`，不是刷图目标）。
      final dun = <int, Map<String, Object?>>{
        for (final e in readTable('Dungeon').entries)
          iv((e.value! as Map)['id']): (e.value! as Map)
              .cast<String, Object?>(),
      }..removeWhere((k, _) => k <= 0);

      // 复刻生成器（gen_dungeon_route.py::mixed_levels）的判据
      Set<int> monstersOf(Map<String, Object?> r) {
        final raw = r['monsterID'];
        if (raw == null) return const <int>{};
        return '$raw'
            .split(';')
            .map((e) => int.tryParse(e.trim()) ?? -1)
            .where((e) => e > 0)
            .toSet();
      }

      final bad = <String>[];
      final mobOnly = ((route['mobOnly'] as Map?) ?? <String, Object?>{})
          .cast<String, Object?>();
      final bossOnly = ((route['bossOnly'] as Map?) ?? <String, Object?>{})
          .cast<String, Object?>();
      expect(mobOnly, isNotEmpty, reason: '缺 mobOnly 段（三分区不完整）');
      expect(bossOnly, isNotEmpty, reason: '缺 bossOnly 段（三分区不完整）');

      /// 复刻生成器 `level_sides` 的判据（**不看关卡名**）。
      String expectSideOf(int id) {
        final ids = monstersOf(dun[id]!);
        if (ids.isEmpty) return 'none';
        final hasBoss = ids.any(bosses.contains);
        final hasMob = ids.any((i) => !bosses.contains(i));
        if (hasBoss && hasMob) return 'mixed';
        return hasBoss ? 'bossOnly' : 'mobOnly';
      }

      // 「刷图真正会碰到的关」= **入口**（选择器能选：主线 / isShowList / 新玩法档）
      // ∪ **链成员**（`levels` 里 main/extra/房间池出现过的子关 —— 选择器选不到，但路由会走进去）。
      // 名单**只收这些关**：活动/测试/新手引导等刷图够不到的，收进来是负担。
      const modeTypes = <int>{25, 27, 1, 8, 13, 21, 4};
      final modes = <int>{
        for (final e in readTable('DungeonHelper').values)
          if (e is Map && modeTypes.contains(iv(e['type'], -1))) iv(e['id']),
      };
      expect(modes, isNotEmpty, reason: '读不到新玩法档入口，测试本身有问题');
      final story = <int>{};
      var cur = 1;
      while (dun.containsKey(cur) && story.add(cur)) {
        final n = iv(dun[cur]?['nextId'], -1);
        if (n <= 0 || n == 268435455) break;
        cur = n;
      }
      bool entry(int id) =>
          iv(dun[id]?['isShowList']) == 1 ||
          (iv(dun[id]?['difficult']) == 0 && story.contains(id)) ||
          modes.contains(id);

      final chainMembers = <int>{};
      final lv = ((route['levels'] as Map?) ?? <String, Object?>{});
      for (final v in lv.values) {
        if (v is! Map) continue;
        for (final field in <String>['main', 'extra']) {
          final p = v[field];
          if (p is! List) continue;
          for (final x in p) {
            final n = iv(x);
            if (n > 0) chainMembers.add(n);
          }
        }
        // 随机房间池也算"链成员"：跑起来真的会进这些房间
        final rooms = v['rooms'];
        if (rooms is Map && rooms['pool'] is List) {
          for (final x in rooms['pool'] as List) {
            final n = iv(x);
            if (n > 0) chainMembers.add(n);
          }
        }
      }
      expect(chainMembers, isNotEmpty, reason: '读不到链成员，测试本身有问题');
      bool relevant(int id) => entry(id) || chainMembers.contains(id);

      // 三分区必须**恰好且互斥**地覆盖「相关且有怪的关」；
      // 不相关的关、以及没有怪列表的关，三个名单都不许进。
      for (final id in dun.keys) {
        final want = relevant(id) ? expectSideOf(id) : 'none';
        final inMob = mobOnly.containsKey('$id');
        final inBoss = bossOnly.containsKey('$id');
        final inMixed = mixed.containsKey('$id');
        final hits = <String>[
          if (inMob) 'mobOnly',
          if (inBoss) 'bossOnly',
          if (inMixed) 'mixed',
        ];
        if (want == 'none') {
          if (hits.isNotEmpty) {
            bad.add('$id 不该进名单（刷图碰不到 / 没怪列表），却在 ${hits.join('/')}');
          }
        } else if (hits.length != 1 || hits.single != want) {
          bad.add('$id 应在 $want，实际在 [${hits.join('/')}]');
        }
      }
      // 反向：名单里不许有 Dungeon 表里没有的关卡
      for (final seg in <String, Map<String, Object?>>{
        'mobOnly': mobOnly,
        'bossOnly': bossOnly,
        'mixed': mixed,
      }.entries) {
        for (final k in seg.value.keys) {
          final id = int.tryParse(k);
          if (id == null || !dun.containsKey(id)) {
            bad.add('${seg.key} 含未知关卡 $k');
          }
        }
      }
      expect(
        bad,
        isEmpty,
        reason:
            'mobOnly/bossOnly/mixed 三分区与 Dungeon×Monster 对不上：\n${bad.take(20).join('\n')}',
      );
    });

    test('levelSideOf / chainHasBothSides：读真文件', () {
      Object? tablesFor(String name) =>
          name == 'DungeonRoute' ? readTable('DungeonRoute') : null;
      // 14 → 1009 → 1010 → 1008：前三关纯小怪、末关纯 boss（跨关 B）
      expect(levelSideOf(tablesFor, 14), LevelSide.mob);
      expect(levelSideOf(tablesFor, 1009), LevelSide.mob);
      expect(levelSideOf(tablesFor, 1010), LevelSide.mob);
      expect(levelSideOf(tablesFor, 1008), LevelSide.boss);
      expect(chainHasBothSides(tablesFor, 14), isTrue, reason: '链两边都有 → B 适用');

      // 5 天墉城墙：本关自己就既有小怪又有 boss（关内 A）
      expect(levelSideOf(tablesFor, 5), LevelSide.mixed);
      expect(chainHasBothSides(tablesFor, 5), isTrue, reason: '混合房 → A 适用');

      // 不存在的关 → 认不出，且不算「两边都有」
      expect(levelSideOf(tablesFor, 999999), LevelSide.unknown);
      expect(chainHasBothSides(tablesFor, 999999), isFalse);
      expect(levelSideOf(null, 14), LevelSide.unknown);
      expect(chainHasBothSides(null, 14), isFalse);
    });

    test('九宫塔各层：跑出来是「入口 + count 间房 + 结算关」，房间取自池、末关 finishBId 指回入口', () {
      int iv(Object? v, [int d = 0]) =>
          v is num ? v.toInt() : (int.tryParse('$v') ?? d);
      final dun = <int, Map<String, Object?>>{
        for (final e in readTable('Dungeon').entries)
          iv((e.value! as Map)['id']): (e.value! as Map)
              .cast<String, Object?>(),
      }..removeWhere((k, _) => k <= 0);
      Object? tablesFor(String name) =>
          name == 'DungeonRoute' ? readTable('DungeonRoute') : null;
      final rnd = Random(7);
      for (final floor in <int>[
        100011,
        100021,
        100031,
        100041,
        100051,
        100061,
        100071,
        100081,
        100091,
      ]) {
        final r = dungeonRouteOf(tablesFor, floor);
        expect(r.hasRooms, isTrue, reason: '$floor 应该有随机房间');
        expect(r.main, isNotEmpty, reason: '$floor 该有一条"抽完房间之后"的尾巴');
        // 走**默认抽法**（`shufflePick`）并注入固定随机源 —— 生产同款路径，结果可复现。
        final run = dungeonRuns(tablesFor, floor, rng: rnd).single;
        expect(run.first, floor);
        expect(run.length, 1 + r.roomCount + r.main.length);
        final rooms = run.sublist(1, 1 + r.roomCount);
        for (final m in rooms) {
          expect(r.roomPool, contains(m));
        }
        expect(rooms.toSet(), hasLength(rooms.length), reason: '房间不重复');
        expect(run.sublist(1 + r.roomCount), r.main);
        final last = r.main.last;
        expect(
          iv(dun[last]?['finishBId']),
          floor,
          reason: '末关 $last 要能把入口层 $floor 记账为通关',
        );
      }
    });

    test('boss 怪集合非空、且都是正整数', () {
      final list =
          (readTable('DungeonRoute')['bossMonsters'] as List?) ??
          const <Object?>[];
      for (final x in list) {
        expect(
          x,
          isA<num>(),
          reason: 'bossMonsters 只装怪 id，实际含 ${x.runtimeType}',
        );
        expect((x! as num).toInt(), greaterThan(0));
      }
    });
  });
}
