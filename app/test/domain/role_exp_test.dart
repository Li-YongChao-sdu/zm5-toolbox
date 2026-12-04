import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/mirror.dart';

/// 角色经验/等级合并（对齐官方 `UserVO.updateExp`）。
///
/// 用一张最小 EXP 表 + Common 等级上限，验证回包 give 里 coin/exp 的逐级升级。
void main() {
  // 最小升级阈值：level 1→2 需 100，2→3 需 200，3→4 需 300，4→5 需 400。
  final expTable = <String, Object?>{
    for (var lv = 1; lv <= 5; lv++)
      '$lv': {'upgradeEXP': lv * 100},
  };
  final commonTable = <String, Object?>{
    '1': {'levelMax': 5},
  };

  Map<String, Object?> tables = {};
  Object? tableReader(String name) => tables[name];

  Map<String, Object?> buildInfo(int level, [int exp = 0]) =>
      <String, Object?>{
        'p1': {'name': '悟空', 'level': level, 'exp': exp},
      };

  Object? resp(int expCount) => {
        'code': 200,
        'give': [
          {'type': 'coin', 'subType': 'exp', 'count': expCount},
        ],
      };

  setUp(() {
    tables = {'EXP': expTable, 'Common': commonTable};
  });

  test('经验不足阈值：只累加经验，等级不变', () {
    final info = buildInfo(1);
    expect(applyRoleExpDelta(info, resp(50), tableReader), isTrue);
    final p1 = info['p1'] as Map;
    expect(p1['level'], 1);
    expect(p1['exp'], 50);
    expect(info['level'], 1);
  });

  test('刚好够一级：升级并扣掉该级经验', () {
    final info = buildInfo(1);
    applyRoleExpDelta(info, resp(100), tableReader);
    final p1 = info['p1'] as Map;
    expect(p1['level'], 2);
    expect(p1['exp'], 0);
  });

  test('一次经验跨两级：逐级扣减，停在经验不足的等级', () {
    final info = buildInfo(1);
    applyRoleExpDelta(info, resp(250), tableReader);
    final p1 = info['p1'] as Map;
    // 250 -100(升2) =150，150 < 200，停在 2 级、余 150。
    expect(p1['level'], 2);
    expect(p1['exp'], 150);
  });

  test('经验足够连升多级', () {
    final info = buildInfo(1);
    applyRoleExpDelta(info, resp(600), tableReader);
    final p1 = info['p1'] as Map;
    // 600-100=500(2) -200=300(3) -300=0(4)，0<400 停在 4 级。
    expect(p1['level'], 4);
    expect(p1['exp'], 0);
  });

  test('超过上限：钳到等级上限，剩余经验保留', () {
    final info = buildInfo(3);
    applyRoleExpDelta(info, resp(999999), tableReader);
    final p1 = info['p1'] as Map;
    expect(p1['level'], 5);
    expect(asIntOf(p1['exp']) >= 0, isTrue);
  });

  test('已满级：不再加，返回 false', () {
    final info = buildInfo(5);
    expect(applyRoleExpDelta(info, resp(100), tableReader), isFalse);
  });

  test('无表读取器：不动', () {
    final info = buildInfo(1);
    expect(applyRoleExpDelta(info, resp(100), null), isFalse);
    expect((info['p1'] as Map)['level'], 1);
  });

  test('回包不含经验条目：返回 false', () {
    final info = buildInfo(1);
    expect(
      applyRoleExpDelta(info, {'code': 200, 'give': <Object?>[]}, tableReader),
      isFalse,
    );
  });

  test('EXP 表缺失：不动', () {
    tables = {'Common': commonTable};
    final info = buildInfo(1);
    expect(applyRoleExpDelta(info, resp(100), tableReader), isFalse);
  });
}

int asIntOf(Object? v) => v is int ? v : int.parse('$v');
