import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/feather.dart' show qualityTierName;
import 'package:zm5/domain/wash.dart';

/// 通用洗练（羽毛 / 法宝 / 符魂共用）的纯函数：
/// 词条范围、品质档、免费额度、保留条件与自动锁状态机、配置 JSON。
///
/// 这些用例就是三个洗练任务共用的「口径」：范围怎么读、免费次数怎么算、
/// 什么配置算合法、达标后怎么转成锁定。
void main() {
  // `Feather` 表的一行：表键 160000002，行内 id 80000002 两套并存。
  final Map<String, Object?> featherTable = <String, Object?>{
    '160000002': <String, Object?>{
      'id': 80000002,
      'name': '蓝凫之羽',
      'quality': 2,
      'attributeNum': 2,
      'atk': '10;65',
      'atk_VIP': '24;65',
      'critical': '20;129',
      'critical_VIP': '49;129',
      'hpMax': '100;647',
      'hpMax_VIP': '-1', // 雪鸟类没有凤绒范围：回落普通列
      'mpMax': 30, // 数字列也认
    },
  };
  final Map<String, Object?> quality = <String, Object?>{
    'atk': <String, Object?>{
      'v1': 24,
      'v2': 60,
      'v3': 111,
      'v4': 180,
      'v5': 265,
      'v6': 403,
    },
  };
  final Map<String, Object?> vipTable = <String, Object?>{
    '1': <String, Object?>{'id': 1, 'featherResetNum': 0},
    '5': <String, Object?>{
      'id': 5,
      'featherResetNum': 1,
      'isFeatherResetKeep': 0,
    },
    '8': <String, Object?>{
      'id': 8,
      'featherResetNum': 3,
      'isFeatherResetKeep': 1,
    },
  };

  group('行 / 范围', () {
    test('washRowOf 先按表键、再按行内 id 回退', () {
      expect(washRowOf(featherTable, '160000002')?['name'], '蓝凫之羽');
      expect(washRowOf(featherTable, '80000002')?['name'], '蓝凫之羽');
      expect(washRowOf(featherTable, 'nope'), isNull);
      expect(washRowOf(featherTable, ''), isNull);
      expect(washRowOf(null, '160000002'), isNull);
    });

    test('washRangeOf：普通列 / _VIP 列 / -1 回落 / 数字 / 未知词条', () {
      final row = washRowOf(featherTable, '160000002');
      expect(washRangeOf(row, 'atk'), (min: 10, max: 65));
      expect(washRangeOf(row, 'atk', vip: true), (min: 24, max: 65));
      // `_VIP = -1` = 这根羽毛没有凤绒范围 → 回落普通列。
      expect(washRangeOf(row, 'hpMax', vip: true), (min: 100, max: 647));
      // 数字列 → 定值区间。
      expect(washRangeOf(row, 'mpMax'), (min: 30, max: 30));
      expect(washRangeOf(<String, Object?>{'atk': '  '}, 'atk'), isNull);
      expect(washRangeOf(<String, Object?>{'atk': '-1'}, 'atk'), isNull);
      expect(washRangeOf(<String, Object?>{'atk': 'abc'}, 'atk'), isNull);
      // 只认羽毛的 12 种词条。
      expect(washRangeOf(row, 'notAnAttr'), isNull);
      expect(washRangeOf(null, 'atk'), isNull);
    });

    test('washRangesOf 只收认得的列，顺序与 kFeatherAttrs 一致', () {
      final ranges = washRangesOf(<String, Object?>{
        'atk': '10;65',
        'critical': '20;129',
        'hpMax': '-1',
        'x': '1;2',
      });
      expect(ranges.keys.toList(), <String>['atk', 'critical']);
      expect(ranges['atk'], (min: 10, max: 65));
      expect(
        washRangesOf(<String, Object?>{
          'atk': '10;65',
          'atk_VIP': '24;65',
        }, vip: true)['atk'],
        (min: 24, max: 65),
      );
      expect(washRangesOf(null), isEmpty);
    });

    test('washAttrNumOf / washQualityOf', () {
      expect(
        washAttrNumOf(<String, Object?>{'attributeNum': 4, 'quality': 2}),
        4,
      );
      // attributeNum 缺省时用品质；品质夹在 0..6。
      expect(washAttrNumOf(<String, Object?>{'quality': 9}), 6);
      expect(washAttrNumOf(<String, Object?>{'quality': -1}), 0);
      expect(washAttrNumOf(<String, Object?>{'attributeNum': '3'}), 3);
      expect(washAttrNumOf(null), 0);
      expect(washQualityOf(<String, Object?>{'quality': '3'}), 3);
      expect(washQualityOf(<String, Object?>{'quality': 42}), 6);
      expect(washQualityOf(null), 0);
    });
  });

  group('品质档', () {
    test('按 QualityColor 门槛裁剪；_VIP 走凤绒范围', () {
      final row = washRowOf(featherTable, '160000002');
      final bands = washQualityBandsOf(row, 'atk', quality);
      expect(bands, <({int tier, int min, int max})>[
        (tier: 0, min: 10, max: 23),
        (tier: 1, min: 24, max: 59),
        (tier: 2, min: 60, max: 65),
      ]);
      // 档名口径与现有羽毛一致（0 普通 … 6 上古）。
      expect(
        <String>[for (final b in bands) qualityTierName(b.tier)],
        <String>['普通', '优秀', '精良'],
      );
      final vipBands = washQualityBandsOf(row, 'atk', quality, vip: true);
      expect(vipBands, <({int tier, int min, int max})>[
        (tier: 1, min: 24, max: 59),
        (tier: 2, min: 60, max: 65),
      ]);
      // 没有 _VIP 的羽毛，凤绒档与普通档一样。
      expect(
        washQualityBandsOf(row, 'hpMax', quality, vip: true),
        isEmpty, // 生命没有品质门槛行
      );
      expect(washQualityBandsOf(row, 'notAnAttr', quality), isEmpty);
      expect(washQualityBandsOf(row, 'atk', null), isEmpty);
    });

    test('range 反了 / 表认不出 → 空列表（不猜）', () {
      expect(
        washQualityBandsOf(<String, Object?>{'atk': '65;10'}, 'atk', quality),
        isEmpty,
      );
      expect(washQualityBandsOf(null, 'atk', quality), isEmpty);
    });

    test('washPowerOf 直接复用羽毛的战力公式', () {
      final powerTable = <String, Object?>{
        '1': <String, Object?>{'hpMax': 1, 'atk': 12},
      };
      expect(
        washPowerOf(<String, int>{'atk': 10, 'hpMax': 5}, powerTable),
        125,
      );
      expect(washPowerOf(<String, int>{'atk': 10}, null), isNull);
      expect(
        washPowerOf(<String, int>{'atk': 10}, <String, Object?>{}),
        isNull,
      );
    });
  });

  group('VIP 行 / 免费额度', () {
    test('washVipRowOf：字符串键 / 行内 id / 没有这一级', () {
      expect(washVipRowOf(vipTable, 8)?['featherResetNum'], 3);
      expect(
        washVipRowOf(<String, Object?>{
          'x': <String, Object?>{'id': 7, 'n': 1},
        }, 7)?['n'],
        1,
      );
      expect(washVipRowOf(vipTable, 99), isNull);
      expect(washVipRowOf(null, 8), isNull);
    });

    test('washMinVipLevelFor：该字段第一次 > 0 的等级', () {
      expect(washMinVipLevelFor(vipTable, 'featherResetNum'), 5);
      expect(washMinVipLevelFor(vipTable, 'isFeatherResetKeep'), 8);
      expect(washMinVipLevelFor(vipTable, 'noSuchField'), isNull);
      expect(washMinVipLevelFor(null, 'featherResetNum'), isNull);
      // 表键不是数字时用行内 id；等级乱序也取最小的那个。
      expect(
        washMinVipLevelFor(<String, Object?>{
          'a': <String, Object?>{'id': 9, 'n': 1},
          'b': <String, Object?>{'id': 3, 'n': 2},
        }, 'n'),
        3,
      );
      // 负数 / 读不出不算「有额度」。
      expect(
        washMinVipLevelFor(<String, Object?>{
          '1': <String, Object?>{'n': -1},
        }, 'n'),
        isNull,
      );
    });

    test('免费额度 = VIP 总数 − 今日已用；canKeep 看 VIP 字段', () {
      final s = washFreeStatusOf(
        vipLevel: 8,
        everyDay: <String, Object?>{'featherResetNum': 1},
        vipTable: vipTable,
        totalField: 'featherResetNum',
        usedField: 'featherResetNum',
        canKeepField: 'isFeatherResetKeep',
      );
      expect(s.total, 3);
      expect(s.used, 1);
      expect(s.left, 2);
      expect(s.canKeep, isTrue);
      expect(s.known, isTrue);
    });

    test('今日已用缺失按 0；给了 canKeepField 但值不是 1 → false', () {
      final none = washFreeStatusOf(
        vipLevel: 8,
        everyDay: const <String, Object?>{},
        vipTable: vipTable,
        totalField: 'featherResetNum',
        usedField: 'featherResetNum',
        canKeepField: 'isFeatherResetKeep',
      );
      expect(none.used, 0);
      expect(none.left, 3);

      final v5 = washFreeStatusOf(
        vipLevel: 5,
        everyDay: <String, Object?>{'featherResetNum': '1'},
        vipTable: vipTable,
        totalField: 'featherResetNum',
        usedField: 'featherResetNum',
        canKeepField: 'isFeatherResetKeep',
      );
      expect(v5.used, 1);
      expect(v5.left, 0);
      expect(v5.canKeep, isFalse);

      // 不传 canKeepField → 一律 false（没有该字段的系统）。
      final noKeep = washFreeStatusOf(
        vipLevel: 8,
        everyDay: const <String, Object?>{},
        vipTable: vipTable,
        totalField: 'featherResetNum',
        usedField: 'featherResetNum',
      );
      expect(noKeep.canKeep, isFalse);
    });

    test('用超了封底 0；everyDay 认不出按 0', () {
      final over = washFreeStatusOf(
        vipLevel: 5,
        everyDay: <String, Object?>{'featherResetNum': 9},
        vipTable: vipTable,
        totalField: 'featherResetNum',
        usedField: 'featherResetNum',
      );
      expect(over.used, 9);
      expect(over.left, 0);

      final noDay = washFreeStatusOf(
        vipLevel: 5,
        everyDay: null,
        vipTable: vipTable,
        totalField: 'featherResetNum',
        usedField: 'featherResetNum',
      );
      expect(noDay.used, 0);
      expect(noDay.left, 1);
    });

    test('VIP 表 / 这一级读不到 → unknown（不当成 0 次）', () {
      final missingLevel = washFreeStatusOf(
        vipLevel: 12,
        everyDay: const <String, Object?>{},
        vipTable: vipTable,
        totalField: 'featherResetNum',
        usedField: 'featherResetNum',
      );
      expect(missingLevel.known, isFalse);
      expect(missingLevel.left, 0);
      expect(missingLevel.canKeep, isFalse);

      final noTable = washFreeStatusOf(
        vipLevel: 8,
        everyDay: const <String, Object?>{},
        vipTable: null,
        totalField: 'featherResetNum',
        usedField: 'featherResetNum',
      );
      expect(noTable.known, isFalse);
      expect(WashFreeStatus.unknown.known, isFalse);
    });
  });

  group('保留条件 / 自动锁', () {
    final Map<String, int> attrs = <String, int>{'atk': 62, 'hpMax': 300};

    test('washKeepMeets / washMeets：全部满足才算达标', () {
      expect(
        washKeepMeets(attrs, const WashKeep(attr: 'atk', min: 60, max: 65)),
        isTrue,
      );
      expect(
        washKeepMeets(attrs, const WashKeep(attr: 'atk', min: 63, max: 65)),
        isFalse,
      );
      // 词条当前不存在（数值 0）也要算不满足。
      expect(
        washKeepMeets(attrs, const WashKeep(attr: 'mpMax', min: 0, max: 10)),
        isFalse,
      );
      const twoTargets = WashRule(
        id: 'e1',
        name: '',
        keep: <WashKeep>[
          WashKeep(attr: 'atk', min: 60, max: 65),
          WashKeep(attr: 'hpMax', min: 500, max: 600),
        ],
      );
      expect(washMeets(attrs, twoTargets), isFalse);
      expect(
        washMeets(
          attrs,
          const WashRule(
            id: 'e1',
            name: '',
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 60, max: 65)],
          ),
        ),
        isTrue,
      );
      // 没配目标 = 永远不达标（不是「无条件满足」）。
      expect(washMeets(attrs, const WashRule(id: 'e1', name: '')), isFalse);
    });

    test('washLockedAll：词条全在 lock 里才算锁满', () {
      expect(
        washLockedAll(
          attrs,
          const WashRule(id: 'e1', name: '', lock: <String>['atk', 'hpMax']),
        ),
        isTrue,
      );
      expect(
        washLockedAll(
          attrs,
          const WashRule(id: 'e1', name: '', lock: <String>['atk']),
        ),
        isFalse,
      );
      // 一个词条都没有 → 不算锁满（否则会误判成「洗好了」）。
      expect(
        washLockedAll(
          const <String, int>{},
          const WashRule(id: 'e1', name: '', lock: <String>['atk']),
        ),
        isFalse,
      );
    });

    test('absorbWashMet：命中的目标转 lock，并从目标里删掉', () {
      const rule = WashRule(
        id: 'e1',
        name: '',
        keep: <WashKeep>[
          WashKeep(attr: 'atk', min: 60, max: 65),
          WashKeep(attr: 'hpMax', min: 500, max: 600),
        ],
      );
      final next = absorbWashMet(attrs, rule);
      expect(next.lock, <String>['atk']);
      expect(next.keep.length, 1);
      expect(next.keep.single.attr, 'hpMax');
      // 原规则不被改写。
      expect(rule.lock, isEmpty);
      expect(rule.keep.length, 2);
    });

    test('absorbWashMet：目标吸收完 → 锁满全部词条并清空目标', () {
      const rule = WashRule(
        id: 'e1',
        name: '',
        keep: <WashKeep>[WashKeep(attr: 'atk', min: 60, max: 65)],
      );
      final next = absorbWashMet(attrs, rule);
      expect(next.keep, isEmpty);
      // 顺序沿用 kFeatherAttrs（生命在前）。
      expect(next.lock, <String>['hpMax', 'atk']);
    });

    test('absorbWashMet：一开始就没目标时不要误锁', () {
      final next = absorbWashMet(attrs, const WashRule(id: 'e1', name: ''));
      expect(next.lock, isEmpty);
      expect(next.keep, isEmpty);
    });

    test('absorbWashMet：词条已经全锁 → 清空目标', () {
      final next = absorbWashMet(
        <String, int>{'atk': 62},
        const WashRule(
          id: 'e1',
          name: '',
          lock: <String>['atk'],
          keep: <WashKeep>[WashKeep(attr: 'hpMax', min: 500, max: 600)],
        ),
      );
      expect(next.keep, isEmpty);
      expect(next.lock, <String>['atk']);
    });

    test('absorbWashMet：法宝的非羽毛词条也保留在 lock 里', () {
      const rule = WashRule(
        id: 'm1',
        name: '',
        lock: <String>['growth'],
        keep: <WashKeep>[WashKeep(attr: 'growth', min: 1, max: 9)],
      );
      final next = absorbWashMet(<String, int>{'growth': 5, 'atk': 10}, rule);
      expect(next.lock, <String>['atk', 'growth']);
    });
  });

  group('washRuleEquals', () {
    const base = WashRule(
      id: 'e1',
      name: '蓝凫之羽',
      lock: <String>['atk'],
      keep: <WashKeep>[WashKeep(attr: 'hpMax', min: 500, max: 600)],
    );

    test('同内容相等', () {
      expect(
        washRuleEquals(
          base,
          const WashRule(
            id: 'e1',
            name: '蓝凫之羽',
            lock: <String>['atk'],
            keep: <WashKeep>[WashKeep(attr: 'hpMax', min: 500, max: 600)],
          ),
        ),
        isTrue,
      );
    });

    test('id / 名称 / 锁定 / 目标任一不同就不相等', () {
      expect(washRuleEquals(base, base.copyWith(id: 'e2')), isFalse);
      expect(washRuleEquals(base, base.copyWith(name: '紫燕之羽')), isFalse);
      expect(
        washRuleEquals(base, base.copyWith(lock: const <String>[])),
        isFalse,
      );
      expect(
        washRuleEquals(
          base,
          base.copyWith(
            keep: const <WashKeep>[WashKeep(attr: 'hpMax', min: 500, max: 601)],
          ),
        ),
        isFalse,
      );
    });

    test('法宝字段也一并比较', () {
      expect(washRuleEquals(base, base.copyWith(checkGrowth: true)), isFalse);
      expect(washRuleEquals(base, base.copyWith(growthMin: 5)), isFalse);
      expect(washRuleEquals(base, base.copyWith(checkFive: true)), isFalse);
      expect(
        washRuleEquals(base, base.copyWith(fiveElements: const <int>[1, 3])),
        isFalse,
      );
      final magic = base.copyWith(
        checkGrowth: true,
        growthMin: 5,
        checkFive: true,
        fiveElements: const <int>[1, 3],
      );
      expect(washRuleEquals(magic, magic.copyWith()), isTrue);
    });
  });

  group('washRuleProblem', () {
    final Map<String, int> attrs = <String, int>{'atk': 62, 'hpMax': 300};
    final Map<String, ({int min, int max})> ranges =
        <String, ({int min, int max})>{
          'atk': (min: 10, max: 65),
          'hpMax': (min: 100, max: 647),
        };
    const ok = WashRule(
      id: 'e1',
      name: '',
      keep: <WashKeep>[WashKeep(attr: 'atk', min: 60, max: 65)],
    );

    test('合法配置 → null', () {
      expect(washRuleProblem(attrs: attrs, rule: ok, ranges: ranges), isNull);
    });

    test('没配目标：普通洗练要求至少一条，法宝（allowKeepEmpty）允许空', () {
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(id: 'e1', name: ''),
          ranges: ranges,
        ),
        '请添加至少一条保留条件',
      );
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(id: 'e1', name: ''),
          ranges: ranges,
          allowKeepEmpty: true,
        ),
        isNull,
      );
    });

    test('词条全锁 = 洗好了（目标已被吸收清空也不再报错）', () {
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(
            id: 'e1',
            name: '',
            lock: <String>['atk', 'hpMax'],
          ),
          ranges: ranges,
        ),
        isNull,
      );
    });

    test('未知词条 / 重复词条 / 最小值大于最大值', () {
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(
            id: 'e1',
            name: '',
            keep: <WashKeep>[WashKeep(attr: 'nope', min: 1, max: 2)],
          ),
          ranges: ranges,
        ),
        '有未知词条',
      );
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(
            id: 'e1',
            name: '',
            keep: <WashKeep>[
              WashKeep(attr: 'atk', min: 60, max: 65),
              WashKeep(attr: 'atk', min: 10, max: 20),
            ],
          ),
          ranges: ranges,
        ),
        '同一词条只能有一条保留条件',
      );
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(
            id: 'e1',
            name: '',
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 70, max: 60)],
          ),
          ranges: ranges,
        ),
        '「攻击」的最小值不能大于最大值',
      );
    });

    test('范围永远达不到 / 缺这根对象的范围', () {
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(
            id: 'e1',
            name: '',
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 70, max: 90)],
          ),
          ranges: ranges,
        ),
        '「攻击」的范围永远达不到',
      );
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: ok,
          ranges: <String, ({int min, int max})>{'hpMax': (min: 100, max: 647)},
        ),
        '缺少「攻击」的范围',
      );
    });

    test('锁定的词条当前值必须已经在保留范围内', () {
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(
            id: 'e1',
            name: '',
            lock: <String>['atk'],
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 10, max: 20)],
          ),
          ranges: ranges,
        ),
        '锁定的「攻击」当前值不在保留范围内',
      );
      // 当前值就在范围内 → 合法。
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(
            id: 'e1',
            name: '',
            lock: <String>['atk'],
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 60, max: 65)],
          ),
          ranges: ranges,
        ),
        isNull,
      );
    });

    test('allowLock:false（符魂）不看锁定条数 / 锁定值，但仍校验目标', () {
      const lockRule = WashRule(
        id: 'e1',
        name: '',
        lock: <String>['atk', 'hpMax'],
        keep: <WashKeep>[WashKeep(attr: 'atk', min: 10, max: 20)],
      );
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: lockRule,
          ranges: ranges,
          allowLock: false,
        ),
        isNull,
      );
      // 目标本身照样校验（这里范围不可能达成）。
      expect(
        washRuleProblem(
          attrs: attrs,
          rule: const WashRule(
            id: 'e1',
            name: '',
            lock: <String>['atk', 'hpMax'],
            keep: <WashKeep>[WashKeep(attr: 'atk', min: 70, max: 90)],
          ),
          ranges: ranges,
          allowLock: false,
        ),
        '「攻击」的范围永远达不到',
      );
    });
  });

  group('WashConfig / WashRule JSON', () {
    test('往返保留法宝三个字段（成长率门槛 / 五属性门槛 / 五行）', () {
      final raw = <String, Object?>{
        'v': 1,
        'priority': <Object?>['m1', 'e1'],
        'rules': <String, Object?>{
          'm1': <String, Object?>{
            'id': '65001001',
            'name': '法宝',
            'lock': <Object?>['atk'],
            'keep': <Object?>[
              <String, Object?>{'attr': 'atk', 'min': 10, 'max': 20},
            ],
            'checkGrowth': true,
            'growthMin': 5,
            'checkFive': true,
            'fiveElements': <Object?>[3, 1, 3, 9, 0, '2'],
          },
        },
      };
      final cfg = WashConfig.fromJson(raw);
      final rule = cfg.ruleOf('m1')!;
      expect(rule.id, '65001001');
      expect(rule.name, '法宝');
      expect(rule.lock, <String>['atk']);
      expect(rule.keep.single.max, 20);
      expect(rule.checkGrowth, isTrue);
      expect(rule.growthMin, 5);
      expect(rule.checkFive, isTrue);
      // 只收 1..5 的整数，去重并升序。
      expect(rule.fiveElements, <int>[1, 3]);
      expect(cfg.priority, <String>['m1', 'e1']);

      final json = cfg.toJson();
      // 与现有羽毛配置同一份格式，三个任务可共用。
      expect(json['v'], 1);
      expect(json['priority'], <String>['m1', 'e1']);
      expect((json['rules'] as Map<String, Object?>)['m1'], isA<Map>());
      final round = WashConfig.fromJson(json);
      expect(washRuleEquals(round.ruleOf('m1')!, rule), isTrue);
      expect(round.priority, cfg.priority);
    });

    test('符魂单条条件字段（runeAttr / runeMin）往返', () {
      final raw = <String, Object?>{
        'v': 1,
        'priority': <Object?>['r1'],
        'rules': <String, Object?>{
          'r1': <String, Object?>{
            'id': '2001',
            'name': '火符',
            'runeAttr': 'atk',
            'runeMin': 60,
          },
        },
      };
      final cfg = WashConfig.fromJson(raw);
      final rule = cfg.ruleOf('r1')!;
      expect(rule.runeAttr, 'atk');
      expect(rule.runeMin, 60);
      final round = WashConfig.fromJson(cfg.toJson());
      expect(washRuleEquals(round.ruleOf('r1')!, rule), isTrue);
      // 缺字段 → 未配置状态。
      final empty = WashConfig.fromJson(<String, Object?>{
        'rules': <String, Object?>{
          'r1': <String, Object?>{'id': '2001', 'name': '火符'},
        },
      });
      expect(empty.ruleOf('r1')!.runeAttr, '');
      expect(empty.ruleOf('r1')!.runeMin, 0);
      // 两个字段任一不同就不相等。
      expect(washRuleEquals(rule, rule.copyWith(runeMin: 61)), isFalse);
      expect(washRuleEquals(rule, rule.copyWith(runeAttr: 'hit')), isFalse);
    });

    test('fromJson 容忍缺字段 / 脏数据', () {
      final cfg = WashConfig.fromJson(<String, Object?>{
        'rules': <String, Object?>{
          'e1': <String, Object?>{
            'lock': <Object?>['atk', '', 3],
          },
        },
      });
      final rule = cfg.rules['e1']!;
      expect(rule.id, '');
      expect(rule.name, '');
      expect(rule.lock, <String>['atk']);
      expect(rule.keep, isEmpty);
      expect(rule.checkGrowth, isFalse);
      expect(rule.growthMin, 0);
      expect(rule.checkFive, isFalse);
      expect(rule.fiveElements, isEmpty);

      expect(WashConfig.fromJson(null).rules, isEmpty);
      expect(WashConfig.fromJson(null).priority, isEmpty);
      expect(
        WashConfig.fromJson(<String, Object?>{'rules': 5}).priority,
        isEmpty,
      );
      expect(WashRule.fromJson(null), isNull);
      expect(WashKeep.fromJson(null), isNull);
      expect(WashKeep.fromJson(<String, Object?>{'attr': ''}), isNull);
      expect(WashKeep.fromJson(<String, Object?>{'attr': 'atk'})?.min, 0);
    });

    test('copyWith / withRule / withoutRule / ruleOf', () {
      const a = WashRule(id: 'a', name: 'A');
      const b = WashRule(id: 'b', name: 'B');
      final cfg = WashConfig.empty
          .withRule('e1', a)
          .withRule('e2', b)
          .copyWith(priority: const <String>['e2', 'e1']);
      expect(cfg.ruleOf('e1')?.name, 'A');
      expect(cfg.rules.length, 2);
      expect(cfg.priority, <String>['e2', 'e1']);

      final cut = cfg.withoutRule('e1');
      expect(cut.ruleOf('e1'), isNull);
      expect(cut.ruleOf('e2'), isNotNull);
      // 删规则时同步从优先级里去掉。
      expect(cut.priority, <String>['e2']);
      // 原对象不变（不可变配置）。
      expect(cfg.ruleOf('e1'), isNotNull);

      expect(WashConfig.empty.toJson()['v'], 1);
      expect(WashConfig.empty.toJson()['priority'], isEmpty);
      expect(WashConfig.empty.ruleOf('e1'), isNull);
    });
  });
}
