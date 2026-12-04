import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/gameinfo/service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/dungeon_index.dart';

import '../gameinfo/local_config.dart';

/// 刷图编辑器目录：关区解析 + 大地图 + 分层搭表 + 生成物不变量。
void main() {
  group('dungeonBandOf（从 mapURL 取关区号）', () {
    test('主线 No_N-M → N；精英 EASY_N-M → N；噩梦 HARD_1-N → N', () {
      expect(dungeonBandOf('No_5-2_V23'), 5); // 施雨台
      expect(dungeonBandOf('No_1-1_V283'), 1);
      expect(dungeonBandOf('No_15-2V1'), 15);
      expect(dungeonBandOf('No_2-2_a_V224'), 2); // 隐藏关地图
      expect(dungeonBandOf('EASY_5-2'), 5);
      expect(dungeonBandOf('EASY_16-3_a_V449'), 16);
      // 噩梦是「难度_关区」：横杠后面那个数才是关区
      expect(dungeonBandOf('HARD_1-1_V223'), 1);
      expect(dungeonBandOf('HARD_1-24'), 24);
      expect(dungeonBandOf('HARD_1-27'), 27);
    });

    test('认不出 → null（不猜）', () {
      expect(dungeonBandOf(''), isNull);
      expect(dungeonBandOf('mz_0-1'), isNull);
      expect(dungeonBandOf('roleTower_11'), isNull);
      expect(dungeonBandOf('gala_04'), isNull);
    });
  });

  group('生成物 DungeonArea.json 的不变量（读仓库里的真文件）', () {
    final f = File('assets/gameinfo/DungeonArea.json');
    late GameInfoService config;
    setUpAll(() async {
      config = await loadLocalConfig();
    });

    test('6 张大地图、关区连续无缝、名字非空', () {
      expect(f.existsSync(), isTrue, reason: '缺生成物 ${f.path}');
      final doc = (jsonDecode(f.readAsStringSync()) as Map)
          .cast<String, Object?>();
      final areas = dungeonAreasOf((t) => t == 'DungeonArea' ? doc : null);
      expect(areas, hasLength(6), reason: '大地图应当有 6 张');
      expect(areas.first.bandFrom, 1); // 从第 1 关区开始
      for (var i = 0; i < areas.length; i++) {
        expect(areas[i].name.trim(), isNotEmpty);
        expect(areas[i].bandTo, greaterThanOrEqualTo(areas[i].bandFrom));
        if (i > 0) {
          expect(
            areas[i].bandFrom,
            areas[i - 1].bandTo + 1,
            reason: '关区必须首尾相接',
          );
        }
      }
      // 三档共用的名字（与实测一致）
      expect(areas.map((a) => a.name).toList(), <String>[
        '瑶池仙境',
        '神雷玉府',
        '北极天宫',
        '青华长乐界',
        '十洲三岛',
        '斗府星宫',
      ]);
    });

    test('每一关都能落进某张大地图（主线 id 1..80 全覆盖）', () {
      final doc = (jsonDecode(f.readAsStringSync()) as Map)
          .cast<String, Object?>();
      final areas = dungeonAreasOf((t) => t == 'DungeonArea' ? doc : null);
      final dun = config.table('Dungeon') as Map;
      var covered = 0;
      for (var id = 1; id <= 80; id++) {
        final row = (dun['$id'] as Map?)?.cast<String, Object?>();
        if (row == null) continue;
        final band = dungeonBandOf('${row['mapURL'] ?? ''}');
        expect(band, isNotNull, reason: '主线关 $id 的 mapURL 认不出关区');
        expect(
          areas.any((a) => a.covers(band!)),
          isTrue,
          reason: '主线关 $id（关区 $band）没有对应大地图',
        );
        covered++;
      }
      expect(covered, 80);
    });
  });

  group('buildDungeonCatalog（分层搭表）', () {
    Object? Function(String) tables(String mapUrl2, String mapUrl3) =>
        (t) => switch (t) {
          'Dungeon' => <String, Object?>{
            '1': <String, Object?>{
              'id': 1,
              'name': '碧玉径',
              'isShowList': 0,
              'difficult': 0,
              'needLevel': 1,
              'prevId': '-1',
              'nextId': 2,
              'mapURL': 'No_1-1_V283',
              'closeType': 2,
            },
            '2': <String, Object?>{
              'id': 2,
              'name': '邀月廊',
              'isShowList': 0,
              'difficult': 0,
              'needLevel': 5,
              'prevId': '1',
              'nextId': 3,
              'mapURL': mapUrl2,
              'closeType': 2,
            },
            '3': <String, Object?>{
              'id': 3,
              'name': '昆仑宫',
              'isShowList': 0,
              'difficult': 0,
              'needLevel': 1,
              'prevId': '-1',
              'nextId': 4,
              'mapURL': mapUrl3,
              'closeType': 2,
            },
            '40010': <String, Object?>{
              'id': 40010,
              'name': '昆仑宫',
              'isShowList': 1,
              'difficult': 2,
              'needLevel': 1,
              'prevId': '-1',
              'mapURL': 'HARD_1-1_V223',
              'closeType': 1,
            },
          },
          'DungeonArea' => <String, Object?>{
            'areas': <Object?>[
              <String, Object?>{'name': '瑶池仙境', 'bandFrom': 1, 'bandTo': 4},
              <String, Object?>{'name': '神雷玉府', 'bandFrom': 5, 'bandTo': 8},
            ],
          },
          'DungeonGrade' => <String, Object?>{
            '40010': <String, Object?>{'id': 40010, 'treasureShareId': 1400200},
          },
          _ => null,
        };

    DailyContext ctx(
      Object? Function(String) t, {
      int roleLevel = 10,
      Map<int, int> passed = const {},
      Map<int, int>? treasure,
      Map<int, int>? daily,
      Map<int, int>? stars,
    }) => DailyContext(
      slot: SlotInfo(index: 0, roleLevel: roleLevel),
      serverTime: DateTime(2026, 10, 13),
      catalog: FunctionOpenCatalog(),
      questMap: const {},
      passedLevels: passed,
      dungeonDaily: daily,
      dungeonStars: stars,
      dungeonTreasure: treasure,
      monthCardData: null,
      liveness: 0,
      tables: t,
    );

    test('档位 → 大地图 → 关区 → 行；前置/等级/宝箱都能对上', () {
      final t = tables('No_6-1', 'No_1-3_V93'); // 2 号关区 6（神雷玉府）；3 号关区 1
      final cat = buildDungeonCatalog(
        ctx(t, roleLevel: 10, passed: {1: 1}, treasure: {1400200: 2}),
      );

      final normal = cat.tiers.firstWhere((x) => x.name == '普通');
      expect(normal.areas.map((a) => a.name).toList(), <String>[
        '瑶池仙境',
        '神雷玉府',
      ]);
      final yaochi = normal.areas.first;
      expect(yaochi.bands.map((b) => b.band).toList(), <int>[1]);
      expect(yaochi.bands.single.levels.map((r) => r.id).toList(), <int>[1, 3]);

      final r1 = yaochi.bands.single.levels.first;
      expect(r1.name, '碧玉径');
      expect(r1.tierName, '普通');
      expect(r1.areaName, '瑶池仙境');
      expect(r1.prevText, '—');
      expect(r1.dailyText, '不限次'); // 普通关不限次（可刷时状态列会写「可刷 · 不限次」）
      expect(r1.selectable, isTrue);

      final r3 = yaochi.bands.single.levels.last; // 昆仑宫：等级够、无前置
      expect(r3.selectable, isTrue);

      final shenlei = normal.areas.last;
      final r2 = shenlei.bands.single.levels.single; // 邀月廊 → 神雷玉府（关区 6）
      expect(r2.areaName, '神雷玉府');
      expect(r2.prevText, '碧玉径');
      expect(r2.selectable, isTrue); // 10 级 ≥ 5、前置 1 已通

      final nightmare = cat.tiers.firstWhere((x) => x.name == '噩梦');
      expect(nightmare.areas.single.name, '瑶池仙境');
      expect(nightmare.difficult, 2);
      expect(
        nightmare.areas.single.bands.single.levels.single.dailyText,
        '剩余 2',
      );
    });

    test('置灰原因沿用旧选择器：等级不够 / 前置未通', () {
      final t = tables('No_6-1', 'No_1-3_V93');
      final low = buildDungeonCatalog(ctx(t, roleLevel: 4, passed: {1: 1}));
      expect(low.byId(2)!.disabledReason, '需要 5 级');

      final noPrev = buildDungeonCatalog(
        ctx(t, roleLevel: 10, passed: const {}),
      );
      expect(noPrev.byId(2)!.selectable, isFalse);
      expect(noPrev.byId(2)!.disabledReason, '需先通关「碧玉径」');
    });

    test('「前置」列同样带难度前缀（精英/噩梦的同名关要分得清）', () {
      // 真实反馈：精英与普通关**同名**，只写关卡名分不出是哪个难度。
      // 官方口径 `TeamHallView.as:196-205`：按**前置关自己**的 difficult 加前缀。
      // 下面每个 id 的 name/difficult/prevId 都按真表（`Dungeon.json`）抄。
      Object? tieredTables(String name) => switch (name) {
        'Dungeon' => <String, Object?>{
          '21': <String, Object?>{
            'id': 21,
            'name': '雷罚殿',
            'difficult': 0,
            'isShowList': 0,
            'needLevel': 1,
            'prevId': '20',
            'mapURL': 'No_7-3_V43',
            'closeType': 0,
            'nextId': 268435455,
          },
          '30200': <String, Object?>{
            'id': 30200,
            'name': '天雷门',
            'difficult': 1,
            'isShowList': 1,
            'needLevel': 1,
            'prevId': '30190;20',
            'mapURL': 'EASY_7-2_a',
            'closeType': 1,
          },
          '30210': <String, Object?>{
            'id': 30210,
            'name': '雷罚殿',
            'difficult': 1,
            'isShowList': 1,
            'needLevel': 1,
            'prevId': '30200;21',
            'mapURL': 'EASY_7-3_a',
            'closeType': 1,
          },
          '40060': <String, Object?>{
            'id': 40060,
            'name': '化世桥',
            'difficult': 2,
            'isShowList': 1,
            'needLevel': 1,
            'prevId': '40050;30180',
            'mapURL': 'HARD_1-6_V223',
            'closeType': 1,
          },
          '40070': <String, Object?>{
            'id': 40070,
            'name': '雷罚殿',
            'difficult': 2,
            'isShowList': 1,
            'needLevel': 1,
            'prevId': '40060;30210',
            'mapURL': 'HARD_1-7_V223',
            'closeType': 1,
          },
          // 40080 的第二个前置 `30240` 故意不放进表 → 验「读不到就退回『关卡 <id>』」。
          '40080': <String, Object?>{
            'id': 40080,
            'name': '神霄府',
            'difficult': 2,
            'isShowList': 1,
            'needLevel': 1,
            'prevId': '40070;30240',
            'mapURL': 'HARD_1-8_V223',
            'closeType': 1,
          },
        },
        'DungeonArea' => <String, Object?>{
          'areas': <Object?>[
            <String, Object?>{'name': '瑶池仙境', 'bandFrom': 1, 'bandTo': 40},
          ],
        },
        _ => null,
      };
      final cat = buildDungeonCatalog(ctx(tieredTables, roleLevel: 200));
      expect(cat.byId(30210)!.prevText, '精英天雷门、雷罚殿');
      expect(cat.byId(40070)!.prevText, '噩梦化世桥、精英雷罚殿');
      expect(cat.byId(40080)!.prevText, '噩梦雷罚殿、关卡 30240');
    });

    test('搜索用：allLevels 跨档位，byId 能回查', () {
      final t = tables('No_6-1', 'No_1-3_V93');
      final cat = buildDungeonCatalog(ctx(t));
      expect(cat.allLevels.map((r) => r.id).toList(), <int>[1, 3, 2, 40010]);
      expect(cat.byId(40010)!.tierName, '噩梦');
      expect(cat.byId(999), isNull);
    });

    test('byId 索引：反复查同一行、未知 id 为 null、与 allLevels 的 id 集合一致', () {
      final t = tables('No_6-1', 'No_1-3_V93');
      final cat = buildDungeonCatalog(ctx(t));
      final ids = cat.allLevels.map((r) => r.id).toSet();

      // 同一 catalog 反复 byId → 同一行（不是每次重建列表线性扫）。
      expect(cat.byId(1), same(cat.byId(1)));
      expect(cat.byId(40010), same(cat.byId(40010)));
      // 未知 id → null。
      expect(cat.byId(999), isNull);
      expect(cat.byId(-1), isNull);
      // 索引覆盖 allLevels 的全部 id，且没有多余行。
      expect(ids.every((id) => cat.byId(id) != null), isTrue);
      expect(cat.allLevels.length, ids.length);
    });

    test('认不出关区的关 → 归到「其它」，不丢行', () {
      final t = tables('怪地图_xx', 'No_1-3_V93');
      final cat = buildDungeonCatalog(ctx(t));
      final names = cat.tiers
          .firstWhere((x) => x.name == '普通')
          .areas
          .map((a) => a.name)
          .toList();
      expect(names, contains('其它'));
      expect(cat.byId(2)!.areaName, '其它');
    });

    test('没有 DungeonArea 表 → 不炸，全归「其它」', () {
      Object? t(String s) => s == 'Dungeon'
          ? <String, Object?>{
              '1': <String, Object?>{
                'id': 1,
                'name': '碧玉径',
                'isShowList': 0,
                'difficult': 0,
                'needLevel': 1,
                'prevId': '-1',
                'nextId': 2,
                'mapURL': 'No_1-1_V283',
                'closeType': 2,
              },
            }
          : null;
      final cat = buildDungeonCatalog(ctx(t));
      expect(cat.tiers.single.areas.single.name, '其它');
    });

    test('新玩法档（DungeonHelper 分组）也是一个档位；「今日」列显示**共享**剩余', () {
      Object? t(String s) => switch (s) {
        'Dungeon' => <String, Object?>{
          '300101': <String, Object?>{
            'id': 300101,
            'name': '火舌峡谷',
            'isShowList': 0,
            'difficult': 3,
            'needLevel': 1,
            'prevId': '-1',
            'closeType': 3,
            'dailyCountMax': 4,
            'mapURL': 'beast_01',
          },
        },
        'DungeonHelper' => <String, Object?>{
          '300101': <String, Object?>{
            'id': 300101,
            'type': 25,
            'order': 1,
            'shareDailyDungeonId': '300101;300102',
          },
        },
        _ => null,
      };

      final cat = buildDungeonCatalog(
        ctx(t, roleLevel: 10, daily: {300102: 3}),
      );
      final tier = cat.tiers.single;
      expect(tier.name, '神兽森林');
      expect(tier.difficult, 3, reason: '新玩法档不是「普通」→ 不该给 boss 比例设置');
      final row = tier.areas.single.bands.single.levels.single;
      expect(row.id, 300101);
      // 逐关看 300101 只刷了 0 次（上限 4）；共享名单里 300102 刷了 3 次 → 剩 1
      expect(row.dailyText, '剩余 1');
      expect(row.selectable, isTrue);

      // 共享次数刷满 → 置灰，且原因说的是共享次数
      final full = buildDungeonCatalog(
        ctx(t, roleLevel: 10, daily: {300101: 2, 300102: 2}),
      );
      final fullRow = full.byId(300101)!;
      expect(fullRow.selectable, isFalse);
      expect(fullRow.disabledReason, contains('今日次数已满'));
      expect(fullRow.dailyText, '剩余 0');
      // 「今日次数已满」只是**今天**跑不了；配置行为（+）不受它影响（用户 2026-10-30）。
      expect(fullRow.gateReason, isEmpty);
      expect(fullRow.addable, isTrue);
    });

    test('星级：getStar==1 且 DungeonGrade 有行的关才 hasStar；star 从存档读', () {
      Object? t(String s) => switch (s) {
        'Dungeon' => <String, Object?>{
          // 有星级概念：getStar==1 且 DungeonGrade 有行。
          '1': <String, Object?>{
            'id': 1,
            'name': '碧玉径',
            'isShowList': 0,
            'difficult': 0,
            'needLevel': 1,
            'prevId': '-1',
            'nextId': 2,
            'mapURL': 'No_1-1_V283',
            'closeType': 2,
            'getStar': 1,
          },
          // 没有 getStar → 无星级概念。
          '2': <String, Object?>{
            'id': 2,
            'name': '邀月廊',
            'isShowList': 0,
            'difficult': 0,
            'needLevel': 1,
            'prevId': '1',
            'nextId': 3,
            'mapURL': 'No_1-2_V283',
            'closeType': 2,
          },
          // 噩梦：getStar==0（有行但没星级概念）。
          '40010': <String, Object?>{
            'id': 40010,
            'name': '噩梦昆仑',
            'isShowList': 1,
            'difficult': 2,
            'needLevel': 1,
            'prevId': '-1',
            'mapURL': 'HARD_1-1_V223',
            'closeType': 1,
            'getStar': 0,
          },
        },
        'DungeonArea' => <String, Object?>{
          'areas': <Object?>[
            <String, Object?>{'name': '瑶池仙境', 'bandFrom': 1, 'bandTo': 4},
          ],
        },
        'DungeonGrade' => <String, Object?>{
          '1': <String, Object?>{'id': 1, 'star_complete': 1},
          '40010': <String, Object?>{'id': 40010, 'treasureShareId': 1400200},
        },
        _ => null,
      };
      final cat = buildDungeonCatalog(
        ctx(t, roleLevel: 200, passed: {1: 1}, stars: {1: 3}),
      );
      expect(cat.byId(1)!.hasStar, isTrue);
      expect(cat.byId(1)!.star, 3);
      expect(cat.byId(2)!.hasStar, isFalse, reason: '无 getStar → 无星级概念');
      expect(cat.byId(40010)!.hasStar, isFalse, reason: 'getStar==0 → 无星级');
      // 未进档（没传 stars）→ star 恒 0，不炸。
      final noStars = buildDungeonCatalog(
        ctx(t, roleLevel: 200, passed: {1: 1}),
      );
      expect(noStars.byId(1)!.star, 0);
      expect(noStars.byId(1)!.hasStar, isTrue);
    });
  });
}
