import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/panel_facts.dart';
import 'package:zm5/services/double11_dog_ops.dart';

/// 神汪卡的手动操作服务（操作面板按钮的底层）：
/// * 抽 1 次 / 激活 / 赠送 / 兑换，各发**一条**官方路由，body 与官方客户端一致；
/// * 成功才写会话镜像；失败原样返回服务端原因、不动镜像；
/// * 一键激活按回包最新卡状态逐张推进，回包没带整包就停手。
void main() {
  const dogs = <String, Object?>{
    '1': <String, Object?>{
      'id': 1,
      'name': '博美汪',
      'consume_subType': 'dog_1',
    },
    '2': <String, Object?>{
      'id': 2,
      'name': '柴犬汪',
      'consume_subType': 'dog_2',
    },
    '3': <String, Object?>{
      'id': 3,
      'name': '泡泡汪',
      'consume_subType': 'dog_3',
    },
  };

  test('抽卡：double11Lottery {}，成功才写镜像', () async {
    final sent = <(String, Object?)>[];
    final applied = <(String, Object?)>[];
    final ops = Double11DogOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
      onResponse: (route, resp, {Object? request}) =>
          applied.add((route, request)),
    );

    final r = await ops.draw();

    expect(r.ok, isTrue);
    expect(r.message, '已抽 1 次');
    expect(sent.single.$1, kDouble11LotteryRoute);
    expect(sent.single.$2, const <String, Object?>{});
    expect(applied.single.$1, kDouble11LotteryRoute);
    expect(applied.single.$2, const <String, Object?>{});
  });

  test('激活：activeDouble11Dog {id, type:0}', () async {
    final sent = <(String, Object?)>[];
    final ops = Double11DogOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
    );

    final r = await ops.activate(2, '柴犬汪');

    expect(r.ok, isTrue);
    expect(r.message, '已激活「柴犬汪」');
    expect(sent.single.$1, kDouble11ActivateRoute);
    expect(sent.single.$2, <String, Object?>{'id': 2, 'type': 0});
  });

  test('赠送：dog2Code {id, type:1}，回包 cdkey 写进提示', () async {
    final sent = <(String, Object?)>[];
    final applied = <(String, Object?)>[];
    final ops = Double11DogOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200, 'cdkey': ' ABCD1234 '};
      },
      onResponse: (route, resp, {Object? request}) => applied.add((route, resp)),
    );

    final r = await ops.gift(1, '博美汪');

    expect(r.ok, isTrue);
    expect(r.message, '已赠送「博美汪」，兑换码 ABCD1234');
    expect(sent.single.$1, kDouble11Dog2CodeRoute);
    expect(sent.single.$2, <String, Object?>{'id': 1, 'type': 1});
    expect(applied, hasLength(1));
  });

  test('赠送：回包没带 cdkey 也照常提示已赠送', () async {
    final ops = Double11DogOps(
      send: (route, body) async => <String, Object?>{'code': 200},
    );

    final r = await ops.gift(1, '博美汪');

    expect(r.ok, isTrue);
    expect(r.message, '已赠送「博美汪」');
  });

  test('兑换：code2Dog {cdkey}', () async {
    final sent = <(String, Object?)>[];
    final ops = Double11DogOps(
      send: (route, body) async {
        sent.add((route, body));
        return <String, Object?>{'code': 200};
      },
    );

    final r = await ops.redeem('GIFT99');

    expect(r.ok, isTrue);
    expect(r.message, '已兑换激活码');
    expect(sent.single.$1, kDouble11Code2DogRoute);
    expect(sent.single.$2, <String, Object?>{'cdkey': 'GIFT99'});
  });

  test('失败：返回服务端文案，不写镜像', () async {
    final applied = <Object?>[];
    final ops = Double11DogOps(
      send: (route, body) async => <String, Object?>{
        'code': 500,
        'error': '今天已经送过了',
      },
      onResponse: (route, resp, {Object? request}) => applied.add(resp),
    );

    final r = await ops.draw();

    expect(r.ok, isFalse);
    expect(r.message, '今天已经送过了');
    expect(applied, isEmpty);
  });

  test('发包抛异常：把原因交给界面，不重试', () async {
    var calls = 0;
    final ops = Double11DogOps(
      send: (route, body) async {
        calls++;
        throw StateError('请先登录该账号');
      },
    );

    final r = await ops.draw();

    expect(r.ok, isFalse);
    expect(r.message, contains('请先登录该账号'));
    expect(calls, 1);
  });

  test('一键激活：按回包最新状态逐张推进', () async {
    final activated = <int>{};
    final sent = <Object?>[];
    final ops = Double11DogOps(
      send: (route, body) async {
        final id = (body as Map)['id'] as int;
        sent.add(id);
        activated.add(id);
        return <String, Object?>{
          'code': 200,
          'data': <String, Object?>{
            'dog_2': 5,
            'dog_3': 2,
            'dogPos': <String, Object?>{for (final i in activated) '$i': 1},
          },
        };
      },
      snapshotData: () => <String, Object?>{
        'data': <String, Object?>{
          'dog_2': 5,
          'dog_3': 2,
          'dogPos': <String, Object?>{},
        },
      },
    );

    final r = await ops.activateAll(dogs);

    expect(r.ok, isTrue);
    expect(r.message, '已激活 2 张');
    expect(sent, <Object?>[2, 3], reason: '存量多的先激活，id 小的优先');
  });

  test('一键激活：回包没带整包 → 停手，不拿旧状态猜', () async {
    final sent = <Object?>[];
    final ops = Double11DogOps(
      send: (route, body) async {
        sent.add((body as Map)['id']);
        return <String, Object?>{'code': 200};
      },
      snapshotData: () => <String, Object?>{
        'data': <String, Object?>{
          'dog_2': 5,
          'dog_3': 2,
          'dogPos': <String, Object?>{},
        },
      },
    );

    final r = await ops.activateAll(dogs);

    expect(r.ok, isTrue);
    expect(r.message, '已激活 1 张');
    expect(sent, <Object?>[2]);
  });

  test('一键激活：中途失败 → 保留已激活张数 + 服务端原因', () async {
    final ops = Double11DogOps(
      send: (route, body) async {
        final id = (body as Map)['id'] as int;
        if (id == 3) {
          return <String, Object?>{'code': 500, 'error': '次数用完'};
        }
        return <String, Object?>{
          'code': 200,
          'data': <String, Object?>{
            'dog_2': 5,
            'dog_3': 2,
            'dogPos': <String, Object?>{'2': 1},
          },
        };
      },
      snapshotData: () => <String, Object?>{
        'data': <String, Object?>{
          'dog_2': 5,
          'dog_3': 2,
          'dogPos': <String, Object?>{},
        },
      },
    );

    final r = await ops.activateAll(dogs);

    expect(r.ok, isFalse);
    expect(r.message, '已激活 1 张，次数用完');
  });

  test('一键激活：没有目标 → 0 张，不发包', () async {
    var calls = 0;
    final ops = Double11DogOps(
      send: (route, body) async {
        calls++;
        return <String, Object?>{'code': 200};
      },
      snapshotData: () => <String, Object?>{
        'data': <String, Object?>{
          'dog_1': 2,
          'dogPos': <String, Object?>{'1': 1},
        },
      },
    );

    final r = await ops.activateAll(dogs);

    expect(r.ok, isTrue);
    expect(r.message, '已激活 0 张');
    expect(calls, 0);
  });

  test('快照读取：没有镜像 → null / 空表', () {
    final ops = Double11DogOps(send: (route, body) async => null);
    expect(ops.double11, isNull);
    expect(ops.everyDay, isEmpty);
  });
}
