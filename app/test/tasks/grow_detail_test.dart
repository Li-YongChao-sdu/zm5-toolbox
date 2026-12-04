import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/stock.dart' show StockScope;
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart'
    show DailyContext, DailyTaskInfo, DetailTone;
import 'package:zm5/tasks/service/equip_detail.dart';
import 'package:zm5/tasks/task.dart' show TaskParam;

/// **养成任务五个 ⓘ 详情的数据生成纯函数**（`tasks/service/equip_detail.dart`）。
///
/// 钉住用户 2026-11-08 拍板的口径：只 p1、材料条数按配方实际解析逐条渲染、
/// 洗练 2 列无表头表格（奇数补空串）、丹药 10 行 6 列表格（表头名从 Heart 取、
/// 吃满染色）、没进档 / 表缺失给「数据未就绪」、开关开/关的 summary 口径。
void main() {
  const t1 = '101000010';
  const t2 = '101000020';
  const s1 = '101000011';
  const s2 = '101000021';

  /// 构造一个只读上下文：`tables` 为 null = 没进配置表，`rawInfo` 为 null = 没进档。
  DailyContext ctxOf(
    Object? info, {
    Map<String, Object?>? tables,
    bool warehouse = true,
  }) =>
      DailyContext(
        slot: SlotInfo(
          index: 0,
          slotSettings: SlotSettings(bagWarehouse: warehouse),
        ),
        serverTime: DateTime(2026, 11, 8, 12),
        catalog: FunctionOpenCatalog(),
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        tables: tables == null ? null : (name) => tables[name],
        rawInfo: info,
        bagWarehouseEnabled: warehouse,
        itemName: (id) {
          final prop = tables?['Prop'];
          final row = prop is Map ? prop[id] : null;
          return row is Map ? '${row['name']}' : null;
        },
      );

  final task = DailyTaskInfo(
    type: 'x',
    title: 'x',
    description: '',
    group: 'g',
    routes: const <String>[],
    params: const <TaskParam>[],
    executabilityRules: const <String>[],
    spendScope: StockScope.bagAndWarehouse,
  );

  // -------------------------------------------------------------------------
  // 装备强化
  // -------------------------------------------------------------------------
  Map<String, Object?> strengthenTables() => <String, Object?>{
        'Equipment': <String, Object?>{
          '2001': <String, Object?>{
            'id': '2001',
            'name': '神将裳',
            'part': 'armor',
            'type': 'equipment',
            'refineMax': 50,
            'series': 7,
          },
        },
        'EquRefine': <String, Object?>{
          '7001': <String, Object?>{
            'id': '7001',
            'consume_type': 'item;coin',
            'consume_subType': '101005005+101005001;spirit',
            'consume_count': '2;100',
          },
        },
        'Prop': <String, Object?>{
          '101005005': <String, Object?>{'id': '101005005', 'name': '绿魂石'},
          '101005001': <String, Object?>{'id': '101005001', 'name': '万能强化石'},
        },
      };

  Map<String, Object?> strengthenInfo() => <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'armor': <String, Object?>{
              'entityId': 'e1',
              'id': '2001',
              'level': 0,
            },
          },
        },
        'bag': <String, Object?>{
          'item': <String, Object?>{
            '101005005': <String, Object?>{'id': '101005005', 'count': 5},
          },
          'warehouseItem': <String, Object?>{},
        },
      };

  group('装备强化 equipStrengthenDetailOf', () {
    test('一件一行：装备名 → 强化 +N · 需 X / 现有 Y（不展示灵魂）', () {
      final d = equipStrengthenDetailOf(
        ctxOf(strengthenInfo(), tables: strengthenTables()),
        task,
      )!;
      expect(d.groups.length, 1);
      expect(d.groups.single.title, '装备强化');
      expect(d.groups.single.rows.length, 1, reason: '一件装备只占一行');
      expect(d.groups.single.rows[0].label, '神将裳');
      expect(d.groups.single.rows[0].value, '强化 +0 · 需 2 / 现有 5');
      expect(d.groups.single.rows[0].value, isNot(contains('灵魂')),
          reason: '强化详情不展示灵魂消耗（2026-11-09 用户要求）');
    });

    test('开关开 → summary 写「材料按背包+仓库」；关 → 「材料按背包」', () {
      final on = equipStrengthenDetailOf(
        ctxOf(strengthenInfo(), tables: strengthenTables()),
        task,
      )!;
      expect(on.summary, contains('材料按背包+仓库'));
      final off = equipStrengthenDetailOf(
        ctxOf(strengthenInfo(), tables: strengthenTables(), warehouse: false),
        task,
      )!;
      expect(off.summary, contains('材料按背包'));
      expect(off.summary, isNot(contains('+仓库')));
    });

    test('未进档 → 数据未就绪（不编 0）', () {
      final d = equipStrengthenDetailOf(
        ctxOf(null, tables: strengthenTables()),
        task,
      )!;
      expect(d.summary, contains('数据未就绪'));
      expect(d.groups.single.title, '数据未就绪');
    });

    test('表缺失 → 数据未就绪', () {
      final d = equipStrengthenDetailOf(
        ctxOf(strengthenInfo(), tables: <String, Object?>{}),
        task,
      )!;
      expect(d.summary, contains('数据未就绪'));
    });

    test('只看 p1：装备只在 p2 → 不挂详情（null）', () {
      final info = <String, Object?>{
        'p2': <String, Object?>{
          'equipments': <String, Object?>{
            'armor': <String, Object?>{
              'entityId': 'e2',
              'id': '2001',
              'level': 0,
            },
          },
        },
      };
      expect(
        equipStrengthenDetailOf(ctxOf(info, tables: strengthenTables()), task),
        isNull,
      );
    });
  });

  // -------------------------------------------------------------------------
  // 装备进阶
  // -------------------------------------------------------------------------
  Map<String, Object?> advanceTables() => <String, Object?>{
        'Equipment': <String, Object?>{
          '2001': <String, Object?>{
            'id': '2001',
            'name': '神将裳',
            'part': 'armor',
            'type': 'equipment',
            'isAdvance': 1,
          },
          '2002': <String, Object?>{
            'id': '2002',
            'name': '神将裳·贰',
            'part': 'armor',
            'type': 'equipment',
            'isAdvance': 1,
          },
        },
        'EquAdvance': <String, Object?>{
          '2001': <String, Object?>{
            'id': '2001',
            'targetId': '2002',
            'consume_type': 'item',
            'consume_subType': '$t1,$t2',
            'consume_count': '2,3',
          },
          '2002': <String, Object?>{
            'id': '2002',
            'targetId': '2003',
            'consume_type': 'item',
            'consume_subType': t1,
            'consume_count': '2',
          },
        },
        'PropExchange': <String, Object?>{
          t1: <String, Object?>{'type': 1, 'level': 2},
          s1: <String, Object?>{'type': 1, 'level': 3},
          t2: <String, Object?>{'type': 2, 'level': 2},
          s2: <String, Object?>{'type': 2, 'level': 3},
        },
        'Prop': <String, Object?>{
          t1: <String, Object?>{'id': t1, 'name': '天魂草'},
          t2: <String, Object?>{'id': t2, 'name': '天玄绫'},
          s1: <String, Object?>{'id': s1, 'name': '圣魂草'},
          s2: <String, Object?>{'id': s2, 'name': '圣玄绫'},
        },
      };

  Map<String, Object?> advanceInfo() => <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'armor': <String, Object?>{
              'entityId': 'e1',
              'id': '2001',
              'level': 0,
            },
          },
        },
        'bag': <String, Object?>{
          'item': <String, Object?>{
            t1: <String, Object?>{'id': t1, 'count': 1},
            s1: <String, Object?>{'id': s1, 'count': 4},
          },
          'warehouseItem': <String, Object?>{},
        },
      };

  group('装备进阶 equipAdvanceDetailOf', () {
    test('组标题 = 装备名 · 第N阶（不带「推算」说明），材料按配方实际条数逐条渲染', () {
      final d = equipAdvanceDetailOf(
        ctxOf(advanceInfo(), tables: advanceTables()),
        task,
      )!;
      expect(d.groups.length, 1);
      expect(d.groups.single.title, '神将裳 · 第1阶');
      // 配方解析出 2 条材料 → 就渲染 2 行，不写死 3/4。
      expect(d.groups.single.rows.length, 2);
      expect(d.groups.single.rows[0].label, '天魂草');
      expect(d.groups.single.rows[0].value, '需 2 / 背包 1 / 可换 4');
      expect(d.groups.single.rows[1].label, '天玄绫');
      expect(d.groups.single.rows[1].value, contains('可换'));
      expect(d.summary, isNull, reason: '2026-11-09 用户要求：不写推算说明');
    });

    test('阶数按 EquAdvance 链从链头数，不在链里推算不出（null）', () {
      final tables = advanceTables();
      Object? tableOf(String name) => tables[name];
      expect(equipAdvanceStageOf(tableOf, '2001'), 1);
      expect(equipAdvanceStageOf(tableOf, '2002'), 2);
      expect(equipAdvanceStageOf(tableOf, '9999'), isNull);
    });

    test('未进档 / 表缺失 → 数据未就绪', () {
      final a = equipAdvanceDetailOf(
        ctxOf(null, tables: advanceTables()),
        task,
      )!;
      expect(a.summary, contains('数据未就绪'));
      final b = equipAdvanceDetailOf(
        ctxOf(advanceInfo(), tables: <String, Object?>{}),
        task,
      )!;
      expect(b.summary, contains('数据未就绪'));
    });
  });

  // -------------------------------------------------------------------------
  // 装备洗练
  // -------------------------------------------------------------------------
  Map<String, Object?> washTables({int attrCount = 3}) {
    final row = <String, Object?>{
      'id': '2001',
      'name': '神将裳',
      'part': 'armor',
      'type': 'equipment',
    };
    const attrs = <String>['hpMax', 'mpMax', 'atk', 'phyDef', 'hit'];
    for (var i = 0; i < attrCount && i < attrs.length; i++) {
      row[attrs[i]] = '0;1000';
    }
    return <String, Object?>{
      'Equipment': <String, Object?>{'2001': row},
    };
  }

  Map<String, Object?> washInfo({bool missHp = false}) => <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'armor': <String, Object?>{
              'entityId': 'e1',
              'id': '2001',
              'level': 0,
              if (!missHp) 'hpMax': 820,
              'mpMax': 910,
              'atk': 210,
              'phyDef': 500,
              'hit': 300,
            },
          },
        },
        'bag': <String, Object?>{
          'item': <String, Object?>{},
          'warehouseItem': <String, Object?>{},
        },
      };

  group('装备洗练 equipWashDetailOf', () {
    test('2 列无表头、2 条属性并一行、奇数最后一格空字符串', () {
      final d = equipWashDetailOf(
        ctxOf(washInfo(), tables: washTables(attrCount: 3)),
        task,
      )!;
      final table = d.groups.single.table!;
      expect(table.columns, isEmpty, reason: '无表头');
      expect(table.rows.length, 2);
      expect(table.rows[0], <String>[
        '生命 82% 820/1000',
        '魔法 91% 910/1000',
      ]);
      expect(table.rows[1], <String>['攻击 21% 210/1000', '']);
      for (final row in table.rows) {
        expect(row.length, 2);
      }
    });

    test('1 条属性 / 5 条属性都按 2 列排版（覆盖 1~5 条）', () {
      final one = equipWashDetailOf(
        ctxOf(washInfo(), tables: washTables(attrCount: 1)),
        task,
      )!;
      expect(one.groups.single.table!.rows.length, 1);
      expect(one.groups.single.table!.rows.single[1], '');

      final five = equipWashDetailOf(
        ctxOf(washInfo(), tables: washTables(attrCount: 5)),
        task,
      )!;
      final rows = five.groups.single.table!.rows;
      expect(rows.length, 3);
      expect(rows.last[1], '');
    });

    test('当前值读不到写「—」，不许猜 0', () {
      final d = equipWashDetailOf(
        ctxOf(washInfo(missHp: true), tables: washTables(attrCount: 3)),
        task,
      )!;
      expect(d.groups.single.table!.rows[0][0], '—');
    });

    test('未进档 / 表缺失 → 数据未就绪；只看 p1', () {
      final a = equipWashDetailOf(
        ctxOf(null, tables: washTables()),
        task,
      )!;
      expect(a.summary, contains('数据未就绪'));
      final b = equipWashDetailOf(
        ctxOf(washInfo(), tables: <String, Object?>{}),
        task,
      )!;
      expect(b.summary, contains('数据未就绪'));
      final onlyP2 = <String, Object?>{
        'p2': <String, Object?>{
          'equipments': <String, Object?>{
            'armor': <String, Object?>{
              'entityId': 'e2',
              'id': '2001',
              'level': 0,
              'hpMax': 820,
            },
          },
        },
      };
      expect(
        equipWashDetailOf(ctxOf(onlyP2, tables: washTables()), task),
        isNull,
      );
    });
  });

  // -------------------------------------------------------------------------
  // 称号装备（只 p1）
  // -------------------------------------------------------------------------
  Map<String, Object?> titleTables() => <String, Object?>{
        'TitleOpen': <String, Object?>{
          '1400001': <String, Object?>{
            'id': 7000001,
            'series': 1,
            'name': '相思戒',
          },
          '1400002': <String, Object?>{
            'id': 7000002,
            'series': 1,
            'name': '相思戒',
          },
          '1400003': <String, Object?>{
            'id': 7000003,
            'series': 1,
            'name': '相思戒',
          },
          '1400004': <String, Object?>{
            'id': 7000004,
            'series': 1,
            'name': '相思戒',
          },
        },
      };

  Map<String, Object?> titleInfo({bool worn = true}) => <String, Object?>{
        'p1': <String, Object?>{
          'equipments': <String, Object?>{
            'title': worn
                ? <String, Object?>{'id': 1400004}
                : <String, Object?>{},
          },
        },
      };

  group('称号装备 titleWearDetailOf（只 p1）', () {
    test('穿戴 → 一行「角色1 → 相思戒·四阶」，不带 summary', () {
      final d = titleWearDetailOf(
        ctxOf(titleInfo(), tables: titleTables()),
        task,
      )!;
      expect(d.groups.single.rows.single.label, '角色1');
      expect(d.groups.single.rows.single.value, '相思戒·四阶');
      expect(d.summary, isNull, reason: '2026-11-09 用户要求：不写「只看角色1」');
      expect(d.groups.single.rows.single.value, isNot(contains('角色2')));
      expect(d.groups.single.rows.single.value, isNot(contains('2p')));
    });

    test('没穿 → 未穿戴', () {
      final d = titleWearDetailOf(
        ctxOf(titleInfo(worn: false), tables: titleTables()),
        task,
      )!;
      expect(d.groups.single.rows.single.value, '未穿戴');
    });

    test('未进档 / 表缺失 → 数据未就绪', () {
      final a = titleWearDetailOf(ctxOf(null, tables: titleTables()), task)!;
      expect(a.summary, contains('数据未就绪'));
      final b = titleWearDetailOf(
        ctxOf(titleInfo(), tables: <String, Object?>{}),
        task,
      )!;
      expect(b.summary, contains('数据未就绪'));
    });
  });

  // -------------------------------------------------------------------------
  // 服用丹药
  // -------------------------------------------------------------------------
  Map<String, Object?> medicalTables() {
    final medical = <String, Object?>{};
    var n = 0;
    for (var grade = 1; grade <= 10; grade++) {
      for (var h = 0; h < 6; h++) {
        n++;
        final id8 = '5050${grade.toString().padLeft(2, '0')}$h';
        final key9 = '101008${n.toString().padLeft(3, '0')}';
        medical[key9] = <String, Object?>{
          'id': id8,
          'name': '丹$grade-$h',
          'grade': grade,
          'numMax': 3,
          'heartId': 10001 + h,
          'heartLev': 1,
          'attributeT1': 'hpMax',
          'attributeV1': 1,
        };
      }
    }
    return <String, Object?>{
      'Medical': medical,
      'Heart': <String, Object?>{
        '10001': <String, Object?>{'name': '热血'},
        '10002': <String, Object?>{'name': '魔泉'},
        '10003': <String, Object?>{'name': '勇武'},
        '10004': <String, Object?>{'name': '铁骨'},
        '10005': <String, Object?>{'name': '永恒'},
        '10006': <String, Object?>{'name': '辉煌'},
      },
    };
  }

  Map<String, Object?> pillInfo({bool allFull = false}) {
    final medical = <String, Object?>{};
    var n = 0;
    for (var grade = 1; grade <= 10; grade++) {
      for (var h = 0; h < 6; h++) {
        n++;
        final key9 = '101008${n.toString().padLeft(3, '0')}';
        medical[key9] = allFull ? 3 : (grade == 1 ? 3 : 0);
      }
    }
    return <String, Object?>{
      'p1': <String, Object?>{'medical': medical},
      'bag': <String, Object?>{
        'item': <String, Object?>{},
        'warehouseItem': <String, Object?>{},
      },
    };
  }

  group('服用丹药 pillUseDetailOf', () {
    test('10 行 6 列表格（表头 7 列），行 = 1 品…10 品', () {
      final d = pillUseDetailOf(
        ctxOf(pillInfo(), tables: medicalTables()),
        task,
      )!;
      final table = d.groups.single.table!;
      expect(table.columns.length, 7);
      expect(table.columns[0], '品');
      expect(table.columns.sublist(1), <String>[
        '热血',
        '魔泉',
        '勇武',
        '铁骨',
        '永恒',
        '辉煌',
      ]);
      expect(table.rows.length, 10);
      expect(table.rows[0][0], '1 品');
      expect(table.rows[9][0], '10 品');
      for (final row in table.rows) {
        expect(row.length, 7);
      }
    });

    test('单元格「已吃/上限」，吃满用 DetailTone.done', () {
      final d = pillUseDetailOf(
        ctxOf(pillInfo(), tables: medicalTables()),
        task,
      )!;
      final table = d.groups.single.table!;
      expect(table.rows[0][1], '3/3');
      expect(table.rows[1][1], '0/3');
      final tones = table.tones!;
      expect(tones.length, 10);
      for (final row in tones) {
        expect(row.length, 7);
      }
      expect(tones[0][1], DetailTone.done, reason: '1 品热血已吃满');
      expect(tones[1][1], DetailTone.plain, reason: '2 品热血没吃满');
      expect(d.summary, '已吃满 6/60 种');
    });

    test('全部吃满 → 60/60 且全部染色', () {
      final d = pillUseDetailOf(
        ctxOf(pillInfo(allFull: true), tables: medicalTables()),
        task,
      )!;
      expect(d.summary, '已吃满 60/60 种');
      expect(d.groups.single.table!.tones![9][6], DetailTone.done);
    });

    test('6 个心法名从 Heart 表取（改表就改表头，不写死）', () {
      final tables = medicalTables();
      (tables['Heart'] as Map)['10001'] = <String, Object?>{
        'name': '自定义心法',
      };
      final d = pillUseDetailOf(ctxOf(pillInfo(), tables: tables), task)!;
      expect(d.groups.single.table!.columns[1], '自定义心法');
    });

    test('未进档 / 表缺失 → 数据未就绪', () {
      final a = pillUseDetailOf(
        ctxOf(null, tables: medicalTables()),
        task,
      )!;
      expect(a.summary, contains('数据未就绪'));
      final noMedical = pillUseDetailOf(
        ctxOf(pillInfo(), tables: <String, Object?>{}),
        task,
      )!;
      expect(noMedical.summary, contains('数据未就绪'));
      final tables = medicalTables()..remove('Heart');
      final noHeart = pillUseDetailOf(
        ctxOf(pillInfo(), tables: tables),
        task,
      )!;
      expect(noHeart.summary, contains('数据未就绪'));
    });
  });
}
