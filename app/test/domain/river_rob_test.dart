import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/river_rob.dart';

RiverVoyage ship({
  String id = '2',
  int good = 1004,
  int start = 1000,
  int end = 2000000,
  int robbed = 0,
  int level = 50,
  num power = 1000,
}) => RiverVoyage(
  id: id,
  name: '船主',
  level: level,
  power: power,
  goodId: good,
  start: start,
  end: end,
  robbed: robbed,
);

void main() {
  bool allowed(
    RiverVoyage v, {
    RiverRobOptions options = const RiverRobOptions(),
    int now = 100000,
  }) => riverVoyageAllowed(
    v,
    ownUid: 1,
    level: 50,
    power: 1000,
    now: now,
    options: options,
    rates: {0: 1, -1: 1, 1: .5},
    cargoGoods: {1004},
  );
  test('海舰优先，其他船型补充', () {
    final pool = RiverCandidatePool()..merge([ship(good: 1001), ship(id: '3')]);
    expect(pool.select(100000)!.id, '3');
    pool.remove(pool.select(100000)!);
    expect(pool.select(100000)!.tier, 1);
  });
  test('只抢海舰与货物条件独立生效', () {
    expect(
      allowed(ship(good: 1001), options: const RiverRobOptions(seaOnly: true)),
      isFalse,
    );
    expect(
      allowed(
        ship(good: 2004),
        options: const RiverRobOptions(cargo: RiverCargo.heaven),
      ),
      isFalse,
    );
    expect(
      allowed(ship(), options: const RiverRobOptions(cargo: RiverCargo.heaven)),
      isTrue,
    );
  });
  test('满额奖励按配置最大比例判断', () {
    expect(allowed(ship(level: 49)), isFalse);
    expect(allowed(ship(level: 51)), isTrue);
    expect(
      allowed(
        ship(level: 49),
        options: const RiverRobOptions(fullRewardOnly: false),
      ),
      isTrue,
    );
  });
  test('排除自己、等级差、战力比和已满两抢', () {
    for (final v in [
      ship(id: '1_r3'),
      ship(level: 61),
      ship(power: 2000),
      ship(robbed: 2),
    ]) {
      expect(allowed(v), isFalse);
    }
    expect(allowed(ship(power: 600)), isTrue);
  });
  test('末段保护为本局等待留出时间', () {
    expect(allowed(ship(end: 365000)), isFalse);
    expect(allowed(ship(end: 365001)), isTrue);
  });
  test('首分钟保护中的船保留，但不立即入选', () {
    final pool = RiverCandidatePool()..merge([ship(start: 80000)]);
    expect(pool.select(100000), isNull);
    expect(pool.voyages.length, 1);
    expect(pool.select(140100), isNotNull);
  });
  test('海舰即将解保时暂缓普通船', () {
    final pool = RiverCandidatePool()
      ..merge([ship(good: 1001), ship(id: '3', start: 40000)]);
    expect(pool.select(100000), isNull);
    expect(pool.select(100100)!.id, '3');
  });
  test('新列表不出现旧船时仍保留旧航次', () {
    final pool = RiverCandidatePool()..merge([ship()]);
    pool.merge([]);
    expect(pool.voyages.length, 1);
  });
  test('同一船主的新航次替换旧航次，旧快照不能覆盖', () {
    final pool = RiverCandidatePool()..merge([ship()]);
    pool.merge([ship(start: 2000)]);
    pool.merge([ship()]);
    expect(pool.voyages.length, 1);
    expect(pool.voyages.values.single.start, 2000);
  });
  test('已拒绝航次不能被下一张列表重新加入', () {
    final pool = RiverCandidatePool()..merge([ship()]);
    pool.remove(pool.voyages.values.single);
    pool.merge([ship()]);
    expect(pool.voyages, isEmpty);
  });
  test('同航次保留连抢状态，更新被抢次数', () {
    final a = ship()
      ..chain = true
      ..successes = 1;
    final pool = RiverCandidatePool()..merge([a]);
    pool.merge([ship(robbed: 1)]);
    expect(pool.voyages.values.single.chain, isTrue);
    expect(pool.voyages.values.single.successes, 1);
    expect(pool.voyages.values.single.robbed, 1);
  });
  test('不同货物不能冒充同航次继续连抢', () {
    final pool = RiverCandidatePool()..merge([ship()]);
    pool.merge([ship(good: 2004)]);
    expect(pool.voyages, isEmpty);
  });
  test('货物配置只选择对应海舰', () {
    final table = {
      '1004': {'target_subType': '101042005;1'},
      '2004': {'target_subType': '101042006'},
      '1001': {'target_subType': '101042005'},
    };
    expect(riverCargoGoods(table, RiverCargo.heaven), {1004});
    expect(riverCargoGoods(table, RiverCargo.earth), {2004});
    expect(riverCargoGoods(table, RiverCargo.either), {1004, 2004});
    expect(() => riverCargoGoods({}, RiverCargo.heaven), throwsStateError);
  });
  test('坏奖励配置不降级成不限奖励', () {
    expect(() => riverRewardRates({}), throwsStateError);
    expect(
      () => riverRewardRates({
        '1': {'robLevelReward': '0,NaN'},
      }),
      throwsStateError,
    );
    expect(
      riverRewardRates({
        '1': {'robLevelReward': '0,1;1,0.5'},
      }),
      {0: 1, 1: .5},
    );
  });
  test('解析缺少战力或坏船只记录时跳过', () {
    expect(
      RiverVoyage.from({
        'uid': 2,
        'userdata': {'level': 50},
      }),
      isNull,
    );
    expect(RiverVoyage.from('bad'), isNull);
    expect(riverEvents('bad'), isNull);
  });
  test('自动参数限制最多4局，等待时间必须有界', () {
    expect(
      () => const RiverRobOptions(maxBattles: 5).validate(),
      throwsArgumentError,
    );
    expect(
      () => const RiverRobOptions(maxWaitSeconds: 0).validate(),
      throwsArgumentError,
    );
    expect(
      () => const RiverRobOptions(battleWaitSeconds: 301).validate(),
      throwsArgumentError,
    );
  });
}
