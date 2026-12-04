import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/garden.dart';
import 'package:zm5/services/garden_ops.dart';

/// 联盟药园的手动操作服务：
/// * 每个按钮各发**一条**官方路由，body 与官方客户端一致
///   （`{plantId, soilIndex, ticket:0, targetId:我的uid}`）；
/// * 种地用 `{plantId, soilIndex, type:0}`；
/// * 成功才写会话镜像；失败原样返回服务端原因、不动镜像；
/// * 铲除成功后回包没把这一位移掉时，按官方 `REMOVE_PLANT` 口径在本地清掉它。
void main() {
  Map<String, Object?> gardenState({Object? soils}) => <String, Object?>{
    'garden': <String, Object?>{
      'uid': 4242,
      'soilCnt': 1,
      'serverTime': 1793000000000,
      'soil': soils ?? <String, Object?>{},
    },
  };

  test('刷新：getGardenInfo 空 body', () async {
    final sent = <(String, Object?)>[];
    final applied = <(String, Object?)>[];
    final ops = GardenOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
    );

    final r = await ops.refresh();

    expect(r.ok, isTrue);
    expect(sent.single.$1, kGardenInfoRoute);
    expect(sent.single.$2, const <String, Object?>{});
    expect(applied, hasLength(1));
  });

  test('种植：sow {plantId, soilIndex, type:0}', () async {
    final sent = <(String, Object?)>[];
    final ops = GardenOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
    );

    final r = await ops.sow(pos: 2, plantId: 180000001);

    expect(r.ok, isTrue);
    expect(r.message, '已种下');
    expect(sent.single.$1, kGardenSowRoute);
    expect(sent.single.$2, <String, Object?>{
      'plantId': 180000001,
      'soilIndex': 2,
      'type': 0,
    });
  });

  test('收获：pick 带 plantId / soilIndex / ticket:0 / targetId', () async {
    final sent = <(String, Object?)>[];
    final ops = GardenOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
      snapshot: gardenState,
    );

    final r = await ops.pick(pos: 0, plantId: 180000001);

    expect(r.ok, isTrue);
    expect(r.message, '已收获');
    expect(sent.single.$1, kGardenPickRoute);
    expect(sent.single.$2, <String, Object?>{
      'plantId': 180000001,
      'soilIndex': 0,
      'ticket': 0,
      'targetId': 4242,
    });
  });

  test('浇琼浆：fertilization 同一个 body', () async {
    final sent = <(String, Object?)>[];
    final ops = GardenOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
      snapshot: gardenState,
    );

    final r = await ops.pulp(pos: 1, plantId: 180000001);

    expect(r.ok, isTrue);
    expect(r.message, '已浇琼浆');
    expect(sent.single.$1, kGardenPulpRoute);
    expect((sent.single.$2! as Map)['targetId'], 4242);
  });

  test('铲除：回包没移掉这一位 → 本地按官方口径补一次清空', () async {
    final applied = <(String, Object?)>[];
    final ops = GardenOps(
      send: (route, body) async => <String, Object?>{
        'code': 200,
        // 回包只带了 serverTime（没有 soil）
        'garden': <String, Object?>{'serverTime': 1793000005000},
      },
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
      snapshot: () => gardenState(
        soils: <String, Object?>{
          '0': <String, Object?>{'plantId': 180000001},
          '1': <String, Object?>{'plantId': 180000002},
        },
      ),
    );

    final r = await ops.uproot(pos: 0, plantId: 180000001);

    expect(r.ok, isTrue);
    expect(r.message, '已铲除');
    // ① 真实回包；② 本地补一次「这一位没了」。
    expect(applied, hasLength(2));
    expect(applied.last.$1, kGardenUprootRoute);
    final patch = applied.last.$2! as Map;
    expect(patch['code'], 200);
    final soil = (patch['garden']! as Map)['soil']! as Map;
    expect(soil.keys, <String>['1']);
  });

  test('铲除：回包已经移掉这一位 → 不再补', () async {
    final applied = <(String, Object?)>[];
    final ops = GardenOps(
      send: (route, body) async => <String, Object?>{
        'code': 200,
        'garden': <String, Object?>{
          'soil': <String, Object?>{
            '1': <String, Object?>{'plantId': 180000002},
          },
        },
      },
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
      snapshot: () => gardenState(
        soils: <String, Object?>{
          '0': <String, Object?>{'plantId': 180000001},
          '1': <String, Object?>{'plantId': 180000002},
        },
      ),
    );

    await ops.uproot(pos: 0, plantId: 180000001);

    expect(applied, hasLength(1));
  });

  test('失败：原样返回服务端原因，不写镜像', () async {
    final applied = <(String, Object?)>[];
    final ops = GardenOps(
      send: (route, body) async => <String, Object?>{'code': 500, 'error': '种子数量不足'},
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
    );

    final r = await ops.sow(pos: 0, plantId: 180000001);

    expect(r.ok, isFalse);
    expect(r.message, contains('种子数量不足'));
    expect(applied, isEmpty);
  });

  test('抛异常（没登录）→ 失败结果，不崩', () async {
    final ops = GardenOps(
      send: (route, body) async => throw StateError('请先登录该账号'),
    );
    final r = await ops.refresh();
    expect(r.ok, isFalse);
    expect(r.message, contains('请先登录该账号'));
  });
}
