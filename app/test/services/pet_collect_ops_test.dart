import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/pet_collect.dart';
import 'package:zm5/services/pet_collect_ops.dart';

/// 灵宠采集的手动操作服务：
/// * 采集 / 领取 / 召回各发**一条**官方路由，body 与官方客户端一致；
/// * 成功才写会话镜像；失败原样返回服务端原因、不动镜像；
/// * 领取 / 召回后回包没给这一位时，按位清空本地镜像（与任务执行同一口径）。
void main() {
  test('采集：collect {collectId, entityId, gear, pos}', () async {
    final sent = <(String, Object?)>[];
    final applied = <(String, Object?)>[];
    final ops = PetCollectOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
    );

    final r = await ops.collect(
      pos: 1,
      collectId: 101002001,
      entityId: 'e1',
      gear: 2,
    );

    expect(r.ok, isTrue);
    expect(r.message, '已开始采集');
    expect(sent.single.$1, kPetCollectRoute);
    expect(sent.single.$2, <String, Object?>{
      'collectId': 101002001,
      'entityId': 'e1',
      'gear': 2,
      'pos': 1,
    });
    expect(applied, hasLength(1));
  });

  test('领取：免费档 {pos, double:0, must:0}；回包没给这一位时本地清空', () async {
    final sent = <(String, Object?)>[];
    final applied = <(String, Object?)>[];
    final ops = PetCollectOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200, 'collectData': <String, Object?>{}};
      },
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
    );

    final r = await ops.claim(0);

    expect(r.ok, isTrue);
    expect(r.message, '已领取');
    expect(sent.single.$1, kPetCollectClaimRoute);
    expect(sent.single.$2, <String, Object?>{'pos': 0, 'double': 0, 'must': 0});
    // ① 真实回包；② 本地补一次 {pos: null}。
    expect(applied, hasLength(2));
    expect(applied.last.$1, kPetCollectClaimRoute);
    expect(applied.last.$2, <String, Object?>{
      'code': 200,
      'collectData': <String, Object?>{'0': null},
    });
  });

  test('领取：回包显式给了这一位就不补清空', () async {
    final applied = <(String, Object?)>[];
    final ops = PetCollectOps(
      send: (route, body) async => <String, Object?>{
        'code': 200,
        'collectData': <String, Object?>{
          '0': <String, Object?>{'collectId': 101002001, 'reward': 9},
        },
      },
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
    );

    final r = await ops.claim(0);

    expect(r.ok, isTrue);
    expect(applied, hasLength(1));
  });

  test('召回：resetCollect {pos}', () async {
    final sent = <(String, Object?)>[];
    final ops = PetCollectOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{
          'code': 200,
          'collectData': <String, Object?>{'2': null},
        };
      },
    );

    final r = await ops.recall(2);

    expect(r.ok, isTrue);
    expect(r.message, '已召回');
    expect(sent.single.$1, kPetCollectRecallRoute);
    expect(sent.single.$2, <String, Object?>{'pos': 2});
  });

  test('失败：不写镜像，把服务端原因给用户', () async {
    final applied = <(String, Object?)>[];
    final ops = PetCollectOps(
      send: (route, body) async =>
          <String, Object?>{'code': 500, 'error': '采集id不存在'},
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
    );

    final r = await ops.collect(
      pos: 0,
      collectId: 1,
      entityId: 'e1',
      gear: 0,
    );

    expect(r.ok, isFalse);
    expect(r.message, '采集id不存在');
    expect(applied, isEmpty);
  });

  test('未登录（send 抛错）：返回失败原因，不抛给界面', () async {
    final ops = PetCollectOps(
      send: (route, body) async => throw StateError('请先登录该账号'),
    );

    final r = await ops.recall(0);

    expect(r.ok, isFalse);
    expect(r.message, contains('请先登录该账号'));
  });
}
