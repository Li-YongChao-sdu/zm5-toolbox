import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/feather.dart';

/// 羽毛解析 / 范围 / 品质 / 保留条件（官方 `WashFeatherView.as` /
/// `BasicViewWash.as` / `QualityColor` 表）。
void main() {
  final Map<String, Object?> featherTable = <String, Object?>{
    '160000002': <String, Object?>{
      'id': 80000002,
      'name': '蓝凫之羽',
      'quality': 2,
      'attributeNum': 2,
      'washNum': 6,
      'atk': '10;65',
      'atk_VIP': '24;65',
      'critical': '20;129',
      'critical_VIP': '49;129',
      'hpMax': '100;647',
      'hpMax_VIP': '242;647',
    },
    '160000003': <String, Object?>{
      'id': 80000003,
      'name': '紫燕之羽',
      'quality': 3,
      'attributeNum': 3,
      'washNum': 9,
      'atk': '26;120',
      'atk_VIP': '60;120',
      'critical': '53;240',
      'critical_VIP': '119;240',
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
    'critical': <String, Object?>{
      'v1': 49,
      'v2': 119,
      'v3': 222,
      'v4': 359,
      'v5': 531,
      'v6': 807,
    },
  };
  final Map<String, Object?> vip = <String, Object?>{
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

  OwnedFeather lanfu({Map<String, int>? attrs}) => OwnedFeather(
    entityId: 'e1',
    id: '160000002',
    name: '蓝凫之羽',
    quality: 2,
    attributeNum: 2,
    attrs: attrs ?? <String, int>{'atk': 65, 'critical': 88},
    role: 'p1',
    pos: 1,
  );

  group('ownedFeathersOf', () {
    test('只列已镶嵌（p1/p2 的 inlayInfo），背包羽毛不列', () {
      final info = <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{
              'inlayInfo': <Object?>[
                <String, Object?>{
                  'entityId': 'e1',
                  'id': '160000002',
                  'pos': 0,
                  'atk': 65,
                  'critical': 88,
                },
                <String, Object?>{
                  'entityId': 'e2',
                  'id': '160000003',
                  'pos': 1,
                  'atk': 120,
                },
              ],
            },
          },
        },
        'p2': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{
              'inlayInfo': <String, Object?>{
                '0': <String, Object?>{
                  'entityId': 'e3',
                  'id': '160000004',
                  'pos': 0,
                  'hpMax': 1000,
                },
              },
            },
          },
        },
        'bag': <String, Object?>{
          'feather': <String, Object?>{
            'b1': <String, Object?>{
              'entityId': 'bag1',
              'id': '160000006',
              'atk': 100,
            },
          },
        },
      };
      final r = ownedFeathersOf(info);
      expect(r.known, isTrue);
      expect(r.feathers.map((f) => f.entityId), <String>['e1', 'e2', 'e3']);
      expect(r.feathers.first.attrValue('atk'), 65);
      expect(r.feathers[1].role, 'p1');
      expect(r.feathers.last.role, 'p2');
      expect(r.feathers.last.pos, 0);
    });

    test('原生 inlay 是 {孔位: 条目}：读羽毛、跳过灵符 int', () {
      final info = <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{
              'inlay': <String, Object?>{
                '0': <String, Object?>{
                  'entityId': 'e1',
                  'id': '160000006',
                  'name': '赤乌之羽',
                  'type': 'feather',
                  'atk': 406,
                  'critical': 841,
                },
                '1': 101202007, // 灵符等其它镶嵌：不是羽毛，跳过
              },
            },
          },
        },
      };
      final r = ownedFeathersOf(info);
      expect(r.known, isTrue);
      expect(r.feathers.single.entityId, 'e1');
      expect(r.feathers.single.pos, 0);
      expect(r.feathers.single.role, 'p1');
      expect(r.feathers.single.attrValue('atk'), 406);
      expect(r.feathers.single.attrValue('critical'), 841);
    });

    test('原生 inlay 只镶了灵符 → known=true、空列表', () {
      final r = ownedFeathersOf(<String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{
              'inlay': <String, Object?>{'0': 101202007, '1': 101203007},
            },
          },
        },
      });
      expect(r.known, isTrue);
      expect(r.feathers, isEmpty);
    });

    test('p1 / p2 / 背包翅膀都列，标签和孔位正确', () {
      final info = <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{
              'entityId': 'w1',
              'name': '七阶龙之翼',
              'inlay': <String, Object?>{
                '0': <String, Object?>{
                  'entityId': 'e1',
                  'id': '160000002',
                  'type': 'feather',
                  'atk': 10,
                },
              },
            },
          },
        },
        'p2': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{
              'entityId': 'w2',
              'name': '蓝翼',
              'inlay': <String, Object?>{
                '1': <String, Object?>{
                  'entityId': 'e2',
                  'id': '160000003',
                  'type': 'feather',
                  'atk': 20,
                },
              },
            },
          },
        },
        'bag': <String, Object?>{
          'wing': <String, Object?>{
            'w3': <String, Object?>{
              'entityId': 'w3',
              'id': '150090003',
              'name': '背包之翼',
              'inlay': <String, Object?>{
                '2': <String, Object?>{
                  'entityId': 'e3',
                  'id': '160000006',
                  'type': 'feather',
                  'atk': 30,
                },
              },
            },
          },
        },
      };
      final r = ownedFeathersOf(info);
      expect(r.feathers.map((f) => f.entityId), <String>['e1', 'e2', 'e3']);
      // 背包翅膀的 tab 名也只写翅膀名，不加「背包」前缀（2026-10-22）。
      expect(r.feathers.map((f) => f.wingLabel), <String>[
        '七阶龙之翼',
        '蓝翼',
        '背包之翼',
      ]);
      expect(r.feathers.map((f) => f.pos), <int>[0, 1, 2]);
      expect(r.feathers.first.slotLabel, '第1孔');
      expect(r.feathers.last.positionLabel, '背包之翼 · 第3孔');
      final groups = featherWingGroupsOf(r.feathers);
      expect(groups.map((g) => g.key), <String>['p1:w1', 'p2:w2', 'bag:w3']);
      expect(groups.map((g) => g.feathers.length), <int>[1, 1, 1]);
    });

    test('镶嵌条目缺词条时用背包同 entityId 补全（但不把背包羽毛列出来）', () {
      final info = <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{
              'inlayInfo': <Object?>[
                <String, Object?>{
                  'entityId': 'e1',
                  'id': '160000002',
                  'pos': 0,
                },
              ],
            },
          },
        },
        'bag': <String, Object?>{
          'feather': <String, Object?>{
            'x': <String, Object?>{
              'entityId': 'e1',
              'id': '160000002',
              'name': '蓝凫之羽',
              'atk': 42,
            },
          },
        },
      };
      final r = ownedFeathersOf(info);
      expect(r.feathers.single.attrValue('atk'), 42);
      expect(r.feathers.single.name, '蓝凫之羽');
    });

    test('有 equipments 但没有翅膀 → known=true、空列表（应报没有镶嵌羽毛）', () {
      final r = ownedFeathersOf(<String, Object?>{
        'p1': <String, Object?>{'equipments': <String, Object?>{}},
      });
      expect(r.known, isTrue);
      expect(r.feathers, isEmpty);
    });

    test('翅膀形状认不出 → known=false（不要据此报没有羽毛）', () {
      final r = ownedFeathersOf(<String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{'inlayInfo': 3},
          },
        },
      });
      expect(r.feathers, isEmpty);
      expect(r.known, isFalse);
    });
  });

  group('featherNodeOf / applyFeatherUpdate（原生 inlay）', () {
    Map<String, Object?> info() => <String, Object?>{
      'p1': <String, Object?>{
        'equipments': <String, Object?>{
          'wing': <String, Object?>{
            'inlay': <String, Object?>{
              '3': <String, Object?>{
                'entityId': 'e1',
                'id': '160000006',
                'name': '赤乌之羽',
                'type': 'feather',
                'atk': 406,
              },
              '4': 101202007,
            },
          },
        },
      },
      'bag': <String, Object?>{
        'feather': <String, Object?>{
          'e1': <String, Object?>{
            'entityId': 'e1',
            'id': '160000006',
            'atk': 406,
          },
        },
      },
    };

    test('按 entityId 找到原生 inlay 节点', () {
      final node = featherNodeOf(info(), 'e1');
      expect(node, isNotNull);
      expect(node!['atk'], 406);
    });

    test('洗练写回是整条替换：旧词条不能残留（雪鸟命中→不再有韧性）', () {
      final i = <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'wing': <String, Object?>{
              'inlay': <String, Object?>{
                '0': <String, Object?>{
                  'entityId': 'e1',
                  'id': '160000001',
                  'type': 'feather',
                  'hit': 20,
                  'toughness': 30,
                },
              },
            },
          },
        },
      };
      expect(
        applyFeatherUpdate(i, <String, Object?>{
          'entityId': 'e1',
          'id': '160000001',
          'type': 'feather',
          'hit': 55,
        }),
        isTrue,
      );
      final wing = ((i['p1'] as Map)['equipments'] as Map)['wing'] as Map;
      final node = (wing['inlay'] as Map)['0'] as Map;
      expect(node['hit'], 55);
      expect(node.containsKey('toughness'), isFalse);
      expect(ownedFeathersOf(i).feathers.single.attrs.keys.toList(), <String>[
        'hit',
      ]);
    });

    test('写回背包翅膀的原生 inlay', () {
      final i = <String, Object?>{
        'bag': <String, Object?>{
          'wing': <String, Object?>{
            'w3': <String, Object?>{
              'entityId': 'w3',
              'id': '150090003',
              'name': '背包之翼',
              'inlay': <String, Object?>{
                '2': <String, Object?>{
                  'entityId': 'e3',
                  'id': '160000006',
                  'type': 'feather',
                  'atk': 30,
                },
              },
            },
          },
        },
      };
      expect(
        applyFeatherUpdate(i, <String, Object?>{'entityId': 'e3', 'atk': 66}),
        isTrue,
      );
      final wing = ((i['bag'] as Map)['wing'] as Map)['w3'] as Map;
      final node = (wing['inlay'] as Map)['2'] as Map;
      expect(node['atk'], 66);
      expect(ownedFeathersOf(i).feathers.single.wingLabel, '背包之翼');
    });

    test('写回原生 inlay：保留孔位键，不把内部 pos 写进服务端形状', () {
      final i = info();
      expect(
        applyFeatherUpdate(i, <String, Object?>{
          'entityId': 'e1',
          'atk': 500,
          'critical': 900,
        }),
        isTrue,
      );
      final wing = ((i['p1'] as Map)['equipments'] as Map)['wing'] as Map;
      final inlay = wing['inlay'] as Map;
      final node = inlay['3'] as Map;
      expect(node['atk'], 500);
      expect(node['critical'], 900);
      expect(node.containsKey('pos'), isFalse);
      expect(ownedFeathersOf(i).feathers.single.pos, 3);
      expect((((i['bag'] as Map)['feather'] as Map)['e1'] as Map)['atk'], 500);
    });
  });

  group('Feather 表 / 范围 / 品质', () {
    test('按表键或行内 id 查行', () {
      expect(featherRowOf(featherTable, '160000002')?['name'], '蓝凫之羽');
      expect(featherRowOf(featherTable, '80000002')?['name'], '蓝凫之羽');
    });

    test('普通范围 vs 凤绒范围（_VIP 是第三档，不是玩家 VIP）', () {
      final row = featherRowOf(featherTable, '160000002');
      expect(featherRangeOf(row, 'atk'), (min: 10, max: 65));
      expect(featherRangeOf(row, 'atk', phoenix: true), (min: 24, max: 65));
      // 没有 _VIP 的羽毛回落普通范围。
      expect(
        featherRangeOf(<String, Object?>{'atk': '5;26'}, 'atk', phoenix: true),
        (min: 5, max: 26),
      );
    });

    test('品质实际区间按羽毛范围裁剪（配置弹窗的小条）', () {
      final row = featherRowOf(featherTable, '160000002');
      final bands = featherQualityBandsOf(row, 'atk', quality);
      expect(bands, <FeatherQualityBand>[
        (tier: 0, min: 10, max: 23),
        (tier: 1, min: 24, max: 59),
        (tier: 2, min: 60, max: 65),
      ]);
      expect(
        featherQualityBandsOf(<String, Object?>{}, 'atk', quality),
        isEmpty,
      );
    });

    test('羽毛战斗力按 PowerAttribute 系数算', () {
      final powerTable = <String, Object?>{
        '1': <String, Object?>{
          'hpMax': 1,
          'mpMax': 2,
          'atk': 12,
          'critical': 6,
        },
      };
      expect(
        featherPowerOf(<String, int>{'atk': 10, 'critical': 20}, powerTable),
        240,
      );
      expect(featherPowerOf(<String, int>{'atk': 10}, null), isNull);
    });

    test('品质门槛 + 可达品质', () {
      expect(qualityTierOf(quality, 'atk', 65), 2); // 精良
      expect(qualityTierName(2), '精良');
      expect(qualityTierOf(quality, 'critical', 88), 1); // 优秀
      expect(qualityTierName(1), '优秀');
      expect(
        featherQualityNameOf(featherRowOf(featherTable, '160000002')),
        '优秀',
      );
    });
  });

  group('羽毛战力排序（洗练保留顺序）', () {
    // 雪鸟之羽：品质 1、1 个词条；回魔/回血都是 1~1。
    final snowRow = <String, Object?>{
      'id': 80000001,
      'name': '雪鸟之羽',
      'quality': 1,
      'attributeNum': 1,
      'atk': '10;26',
      'critical': '20;53',
      'lucky': '20;53',
      'dodge': '20;53',
      'reHP': '1;1',
      'reMP': '1;1',
    };
    final snowQuality = <String, Object?>{
      'atk': <String, Object?>{
        'v1': 24,
        'v2': 60,
        'v3': 111,
        'v4': 180,
        'v5': 265,
        'v6': 403,
      },
      'critical': <String, Object?>{
        'v1': 49,
        'v2': 119,
        'v3': 222,
        'v4': 359,
        'v5': 531,
        'v6': 807,
      },
      'lucky': <String, Object?>{
        'v1': 49,
        'v2': 119,
        'v3': 222,
        'v4': 359,
        'v5': 531,
        'v6': 807,
      },
      'dodge': <String, Object?>{
        'v1': 49,
        'v2': 119,
        'v3': 222,
        'v4': 359,
        'v5': 531,
        'v6': 807,
      },
      'reHP': <String, Object?>{
        'v1': 1,
        'v2': 2,
        'v3': 3,
        'v4': 4,
        'v5': 5,
        'v6': 6,
      },
      'reMP': <String, Object?>{
        'v1': 1,
        'v2': 2,
        'v3': 3,
        'v4': 4,
        'v5': 5,
        'v6': 6,
      },
      'hpMax': <String, Object?>{
        'v1': 10,
        'v2': 20,
        'v3': 30,
        'v4': 40,
        'v5': 50,
        'v6': 60,
      },
    };
    final power = <String, Object?>{
      '1': <String, Object?>{
        'hpMax': 1,
        'mpMax': 2,
        'atk': 12,
        'phyDef': 40,
        'hit': 4,
        'dodge': 6,
        'critical': 6,
        'toughness': 4,
        'lucky': 6,
        'guardian': 4,
        'reHP': 180,
        'reMP': 360,
      },
    };
    final coefficients = featherPowerCoefficientsOf(power);

    test('雪鸟按配置表实时算：回魔最高、攻/暴/幸/闪在前、回血最低', () {
      final rank = featherPowerRankingOf(
        row: snowRow,
        qualityColor: snowQuality,
        coefficients: coefficients,
      );
      expect(rank.map((e) => e.attr).take(6), <String>[
        'reMP',
        'critical',
        'lucky',
        'dodge',
        'atk',
        'reHP',
      ]);
      expect(rank.first.power, 360);
      final critical = rank.firstWhere((e) => e.attr == 'critical');
      expect(critical.power, 318);
      expect(critical.tier, 1);
      expect(critical.min, 49);
      expect(critical.max, 53);
      final atk = rank.firstWhere((e) => e.attr == 'atk');
      expect(atk.power, 312);
      expect(atk.tier, 1);
      expect(atk.min, 24);
      expect(atk.max, 26);
      expect(rank.last.attr, 'reHP');
      expect(rank.last.power, 180);
    });

    test('同战力按固定优先级；全自动目标按实算战力排，雪鸟回魔进前四', () {
      final rank = featherPowerRankingOf(
        row: snowRow,
        qualityColor: snowQuality,
        coefficients: coefficients,
      );
      expect(
        rank
            .where((e) => e.power == 318)
            .map((e) => e.attr)
            .toList(),
        <String>['critical', 'lucky', 'dodge'],
      );
      final targets = featherAutoTargetsOf(
        row: snowRow,
        qualityColor: snowQuality,
        coefficients: coefficients,
      );
      expect(targets.map((e) => e.attr), <String>[
        'reMP',
        'critical',
        'lucky',
        'dodge',
        'atk',
        'reHP',
      ]);
    });
  });

  group('FeatherWashConfig', () {
    test('mode 默认 custom、JSON 往返认 auto', () {
      expect(FeatherWashConfig.fromJson(const <String, Object?>{}).mode,
          FeatherWashMode.custom);
      final auto = FeatherWashConfig.fromJson(
        const <String, Object?>{'mode': 'auto'},
      );
      expect(auto.mode, FeatherWashMode.auto);
      expect(auto.toJson()['mode'], 'auto');
      expect(
        FeatherWashConfig.fromJson(auto.toJson()).mode,
        FeatherWashMode.auto,
      );
    });

    test('JSON 往返 + 只认 12 种词条', () {
      final raw = <String, Object?>{
        'priority': <Object?>['e1'],
        'rules': <String, Object?>{
          'e1': <String, Object?>{
            'id': '160000002',
            'name': '蓝凫之羽',
            'lock': <Object?>['atk', 'notAnAttr'],
            'keep': <Object?>[
              <String, Object?>{'attr': 'atk', 'min': 60, 'max': 65},
              <String, Object?>{'attr': 'nope', 'min': 1, 'max': 2},
            ],
          },
        },
      };
      final c = FeatherWashConfig.fromJson(raw);
      expect(c.priority, <String>['e1']);
      expect(c.rules['e1']!.lock, <String>['atk']);
      expect(c.rules['e1']!.keep.single.attr, 'atk');
      final round = FeatherWashConfig.fromJson(c.toJson());
      expect(round.rules['e1']!.keep.single.max, 65);
    });

    test('落盘形状不变：rule 只写 id / name / lock / keep', () {
      final cfg = FeatherWashConfig(
        priority: <String>['e1'],
        rules: <String, FeatherRule>{
          'e1': const FeatherRule(
            id: '160000002',
            name: '蓝凫之羽',
            lock: <String>['atk'],
            keep: <FeatherKeep>[FeatherKeep(attr: 'atk', min: 60, max: 65)],
          ),
        },
      );
      final json = cfg.toJson();
      final rule = (json['rules']! as Map)['e1']! as Map;
      expect(
        rule.keys.toSet(),
        <String>{'id', 'name', 'lock', 'keep'},
        reason: '羽毛配置不能把法宝 / 符魂的专用字段写进存档',
      );
      expect(FeatherWashConfig.fromJson(json).rules['e1']!.keep.single.max, 65);
    });

    test('全部满足才算达标', () {
      final rule = FeatherRule(
        id: '160000002',
        name: '蓝凫之羽',
        keep: const <FeatherKeep>[
          FeatherKeep(attr: 'atk', min: 60, max: 65),
          FeatherKeep(attr: 'critical', min: 119, max: 129),
        ],
      );
      expect(featherMeets(lanfu(), rule), isFalse);
      expect(
        featherMeets(
          lanfu(attrs: <String, int>{'atk': 62, 'critical': 120}),
          rule,
        ),
        isTrue,
      );
    });
  });

  group('featherRuleProblem', () {
    test('没有保留条件 / 范围不可能 / 锁定值不在范围内', () {
      final row = featherRowOf(featherTable, '160000002');
      expect(
        featherRuleProblem(
          lanfu(),
          const FeatherRule(id: '160000002', name: '蓝凫之羽'),
          featherTable,
        ),
        '请添加至少一条保留条件',
      );
      expect(
        featherRuleProblem(
          lanfu(),
          const FeatherRule(
            id: '160000002',
            name: '蓝凫之羽',
            keep: <FeatherKeep>[FeatherKeep(attr: 'atk', min: 100, max: 120)],
          ),
          featherTable,
        ),
        '「攻击」的范围永远达不到',
      );
      expect(
        featherRuleProblem(
          lanfu(),
          const FeatherRule(
            id: '160000002',
            name: '蓝凫之羽',
            lock: <String>['atk'],
            keep: <FeatherKeep>[FeatherKeep(attr: 'atk', min: 10, max: 20)],
          ),
          featherTable,
        ),
        '锁定的「攻击」当前值不在保留范围内',
      );
      expect(row, isNotNull);
    });

    test('全部锁住是完成态；多目标不按槽位数拦截（雪鸟 1 槽也能配 2 个目标）', () {
      expect(
        featherRuleProblem(
          lanfu(),
          const FeatherRule(
            id: '160000002',
            name: '蓝凫之羽',
            lock: <String>['atk', 'critical'],
            keep: <FeatherKeep>[FeatherKeep(attr: 'atk', min: 60, max: 65)],
          ),
          featherTable,
        ),
        isNull,
      );
      expect(
        featherRuleProblem(
          lanfu(),
          const FeatherRule(
            id: '160000002',
            name: '蓝凫之羽',
            lock: <String>['atk'],
            keep: <FeatherKeep>[
              FeatherKeep(attr: 'critical', min: 119, max: 129),
              FeatherKeep(attr: 'hpMax', min: 593, max: 647),
            ],
          ),
          featherTable,
        ),
        isNull,
      );

      final snowTable = <String, Object?>{
        '160000001': <String, Object?>{
          'id': 80000001,
          'name': '雪鸟之羽',
          'quality': 1,
          'attributeNum': 1,
          'atk': '10;65',
          'critical': '20;129',
        },
      };
      final snow = OwnedFeather(
        entityId: 'snow',
        id: '160000001',
        name: '雪鸟之羽',
        quality: 1,
        attributeNum: 1,
        attrs: <String, int>{'atk': 10, 'critical': 20},
        role: 'p1',
        pos: 0,
      );
      expect(
        featherRuleProblem(
          snow,
          const FeatherRule(
            id: '160000001',
            name: '雪鸟之羽',
            keep: <FeatherKeep>[
              FeatherKeep(attr: 'atk', min: 60, max: 65),
              FeatherKeep(attr: 'critical', min: 119, max: 129),
            ],
          ),
          snowTable,
        ),
        isNull,
      );
    });
  });

  group('featherFreeStatusOf', () {
    test('VIP8 可保留；VIP5 不可保留；已用次数会扣掉', () {
      final v8 = featherFreeStatusOf(
        vipLevel: 8,
        everyDay: <String, Object?>{'featherResetNum': 1},
        vipTable: vip,
      );
      expect(v8.known, isTrue);
      expect(v8.left, 2);
      expect(v8.canKeep, isTrue);

      final v5 = featherFreeStatusOf(
        vipLevel: 5,
        everyDay: const <String, Object?>{},
        vipTable: vip,
      );
      expect(v5.left, 1);
      expect(v5.canKeep, isFalse);

      expect(
        featherFreeStatusOf(
          vipLevel: 12,
          everyDay: const <String, Object?>{},
          vipTable: vip,
        ).known,
        isFalse,
      );
    });
  });
}
