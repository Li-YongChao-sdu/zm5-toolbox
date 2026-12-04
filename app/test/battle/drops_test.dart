import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/drops.dart';

void main() {
  test('dropListOf：dropIndex 字段优先，否则用数组下标；支持 drops/drop', () {
    final a = dropListOf(<String, Object?>{
      'drops': <Object?>[
        {'type': 'coin', 'subType': 'spirit', 'count': 5},
        {'type': 'item', 'subType': '1', 'count': 1, 'dropIndex': 7},
      ],
    });
    expect(a.map((e) => e.dropIndex).toList(), <int>[0, 7]);

    final b = dropListOf(
      <String, Object?>{
        'drop': <Object?>[
          {'dropIndex': 2},
        ],
      },
      key: 'drop',
    );
    expect(b.single.dropIndex, 2);

    expect(dropListOf(null), isEmpty);
    expect(dropListOf(<String, Object?>{'drops': 'x'}), isEmpty);
  });

  test('claimDropsSync：index=(dropIndex+r)^(ServerRand^MyRand)，key=r^MyRand', () async {
    final calls = <(String, Object?)>[];
    final n = await claimDropsSync(
      (route, body) async {
        calls.add((route, body));
        return <String, Object?>{'code': 200};
      },
      <String, Object?>{
        'drops': <Object?>[
          {'type': 'coin'},
          {'type': 'item'},
        ],
      },
      serverRnd: 1234,
      myRand: 5001,
      rand01: () => 0.5, // r = ceil(5000) = 5000
    );
    expect(n, 2);
    expect(calls.map((c) => c.$1), everyElement('scene.copyHandler.syncDropInfo'));
    // xor = 1234 ^ 5001 = 5979；key = 5000 ^ 5001 = 1
    expect(calls[0].$2, <String, Object?>{'index': 5000 ^ 5979, 'key': 1});
    expect(calls[1].$2, <String, Object?>{'index': 5001 ^ 5979, 'key': 1});
  });

  test('claimDropsTreasure：取宝箱→逐件 {i:dropIndex}；返回是否有奖励', () async {
    final calls = <(String, Object?)>[];
    Future<Object?> req(String route, Object? body) async {
      calls.add((route, body));
      if (route.endsWith('getDungeonTreasureDrop')) {
        return <String, Object?>{
          'drop': <Object?>[
            {'dropIndex': 0},
            {'dropIndex': 3},
          ],
        };
      }
      return <String, Object?>{'code': 200};
    }

    expect(await claimDropsTreasure(req), isTrue);
    expect(calls.map((c) => c.$1).toList(), <String>[
      'scene.copyHandler.getDungeonTreasureDrop',
      'scene.copyHandler.getDungeonTreasureReward',
      'scene.copyHandler.getDungeonTreasureReward',
    ]);
    expect(calls[1].$2, <String, Object?>{'i': 0});
    expect(calls[2].$2, <String, Object?>{'i': 3});

    calls.clear();
    final empty = await claimDropsTreasure(
      (r, b) async => <String, Object?>{'drop': <Object?>[]},
    );
    expect(empty, isFalse);
  });

  test('claimDropsTreasure：onClaim 每领完一件回调一次（空箱 0 次；2 件 2 次、sent 递增）',
      () async {
    final seen = <(int, int)>[];
    void onClaim(int sent, int total) => seen.add((sent, total));

    // 空宝箱：没有可领的件 → 一次都不回调（别为「0/0」推一次进度）。
    final empty = await claimDropsTreasure(
      (r, b) async => <String, Object?>{'drop': <Object?>[]},
      onClaim: onClaim,
    );
    expect(empty, isFalse);
    expect(seen, isEmpty);

    final has = await claimDropsTreasure(
      (route, body) async => route.endsWith('getDungeonTreasureDrop')
          ? <String, Object?>{
              'drop': <Object?>[
                {'dropIndex': 0},
                {'dropIndex': 1},
              ],
            }
          : <String, Object?>{'code': 200},
      onClaim: onClaim,
    );
    expect(has, isTrue);
    // 「领完一件」才回调，不是"发出请求"就回调：total 恒为本箱件数。
    expect(seen, <(int, int)>[(1, 2), (2, 2)]);
  });

  group('地图内临时道具（`propType == 1014`）不进背包', () {
    // 官方 `PickUpDropItemCmd.as:83-117`：捡到 propType==1014 的（萝卜/蟠桃/蓝瓶/蓝壶）
    // 就在地图里**本地吃掉**（回血/回蓝），`onSyncFinish({code:200})` 直接 return、**不发请求**
    // → 所以它们**不会被服务端放进背包**。
    test('判定：只有 item 且 id 大类 ==1014 才算临时道具', () {
      expect(isMapTempDrop(<String, Object?>{'type': 'item', 'subType': '101014003'}), isTrue);
      expect(isMapTempDrop(<String, Object?>{'type': 'item', 'subType': '101014001'}), isTrue);
      // 真道具（血荆棘/水蚓尾/一品回元露）不是
      expect(isMapTempDrop(<String, Object?>{'type': 'item', 'subType': '101002004'}), isFalse);
      expect(isMapTempDrop(<String, Object?>{'type': 'item', 'subType': '101006011'}), isFalse);
      expect(isMapTempDrop(<String, Object?>{'type': 'item', 'subType': '101009001'}), isFalse);
      // 灵魂/经验/宠物经验不是道具，照领
      expect(isMapTempDrop(<String, Object?>{'type': 'coin', 'subType': 'exp'}), isFalse);
      expect(isMapTempDrop(<String, Object?>{'type': 'petAttr', 'subType': 'petEXP'}), isFalse);
      expect(isMapTempDrop(null), isFalse);
      expect(isMapTempDrop('x'), isFalse);
    });

    test('propTypeOfId：9 位 id 的第 3~6 位就是 propType；其它形状认不出返回 null', () {
      expect(propTypeOfId('101014003'), 1014);
      expect(propTypeOfId(101002004), 1002);
      expect(propTypeOfId('101006011'), 1006);
      expect(propTypeOfId('50506993'), isNull); // 8 位，认不出
      expect(propTypeOfId(''), isNull);
      expect(propTypeOfId(null), isNull);
    });

    test('claimDropsSync：临时道具不发 sync，其余照领（下标不变）', () async {
      final bodies = <Object?>[];
      final n = await claimDropsSync(
        (route, body) async {
          bodies.add(body);
          return <String, Object?>{'code': 200};
        },
        <String, Object?>{
          'drops': <Object?>[
            <String, Object?>{'type': 'coin', 'subType': 'exp', 'count': 282},
            <String, Object?>{'type': 'item', 'subType': '101014003', 'count': 1},
            <String, Object?>{'type': 'item', 'subType': '101002004', 'count': 1},
          ],
        },
        serverRnd: 1,
        myRand: 2,
        rand01: () => 0.5, // r = 5000
        claimable: (raw) => !isMapTempDrop(raw),
      );
      expect(n, 2); // 只领了 2 件
      expect(bodies, hasLength(2));
      const xor = 1 ^ 2;
      expect(bodies[0], <String, Object?>{'index': (0 + 5000) ^ xor, 'key': 5000 ^ 2});
      expect(bodies[1], <String, Object?>{'index': (2 + 5000) ^ xor, 'key': 5000 ^ 2});
    });

    test('claimable 传 null → 全部照领（旧行为）', () async {
      final n = await claimDropsSync(
        (r, b) async => <String, Object?>{'code': 200},
        <String, Object?>{
          'drops': <Object?>[
            <String, Object?>{'type': 'item', 'subType': '101014003'},
          ],
        },
        serverRnd: 1,
        myRand: 2,
        rand01: () => 0.5,
      );
      expect(n, 1);
    });
  });

  group('按「拨」铺在战斗时长里', () {
    test('groupDrops：同一个 index（同一拨）一组、按 index 升序、组内保序', () {
      final drops = dropListOf(<String, Object?>{
        'drops': <Object?>[
          <String, Object?>{'type': 'coin', 'subType': 'spirit', 'index': 1},
          <String, Object?>{'type': 'coin', 'subType': 'exp', 'index': 0},
          <String, Object?>{'type': 'item', 'subType': '101005001', 'index': 1},
        ],
      });
      final g = groupDrops(drops);
      expect(g, hasLength(2));
      // index=0 那拨只有 1 件；index=1 那拨 2 件（保持回包顺序）
      expect(g[0].map((e) => (e.raw! as Map)['subType']).toList(), <Object?>['exp']);
      expect(g[1].map((e) => (e.raw! as Map)['subType']).toList(),
          <Object?>['spirit', '101005001']);
      // dropIndex 仍是回包里的数组下标（不是组内位置）
      expect(g[1].map((e) => e.dropIndex).toList(), <int>[0, 2]);
      // 没有 index 字段 → 都算第 0 拨
      expect(
          groupDrops(dropListOf(<String, Object?>{
            'drops': <Object?>[
              <String, Object?>{'type': 'coin'},
              <String, Object?>{'type': 'coin'},
            ],
          })),
          hasLength(1));
    });

    test('waveAtPct：各拨均匀铺开、末拨 90%', () {
      expect(waveAtPct(0, 1), 90);
      expect(waveAtPct(0, 4), 22.5);
      expect(waveAtPct(1, 4), 45);
      expect(waveAtPct(3, 4), 90);
      expect(waveAtPct(0, 0), 90);
    });

    test('claimDropGroup：index 用条目自己的 dropIndex（不是组内位置）', () async {
      final bodies = <Object?>[];
      final drops = dropListOf(<String, Object?>{
        'drops': <Object?>[
          <String, Object?>{'type': 'coin', 'subType': 'spirit', 'index': 0},
          <String, Object?>{'type': 'coin', 'subType': 'exp', 'index': 0},
          <String, Object?>{'type': 'coin', 'subType': 'spirit', 'index': 1},
        ],
      });
      final n = await claimDropGroup(
        (r, b) async {
          bodies.add(b);
          return <String, Object?>{'code': 200};
        },
        <DropEntry>[drops[1]], // 组里只有"第 2 件"，它的 dropIndex = 1
        serverRnd: 1,
        myRand: 2,
        rand01: () => 0.5, // r = 5000
      );
      expect(n, 1);
      const xor = 1 ^ 2;
      expect(bodies.single, <String, Object?>{'index': (1 + 5000) ^ xor, 'key': 5000 ^ 2});
    });
  });
}