import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/spend_decl.dart';
import 'package:zm5/domain/stock.dart' show StockScope;

/// 假配置表：`Wing` 一行一级；`Prop` 的键是 9 位存档键、行内 `id` 是 8 位真 id。
Map<String, Object?> tables() => <String, Object?>{
  'Wing': <String, Object?>{
    '150010001_1': <String, Object?>{
      'id': '150010001_1',
      'name': '燕之翼',
      'level': 1,
      'consume_type': 'item',
      'consume_subType': '50515057',
      'consume_count': '1',
    },
    '150010001_2': <String, Object?>{
      'id': '150010001_2',
      'name': '燕之翼',
      'level': 2,
      'consume_type': 'item',
      'consume_subType': '50515057',
      'consume_count': '2',
    },
  },
  'Prop': <String, Object?>{
    '101030001': <String, Object?>{'id': '50515057', 'name': '燕之翼'},
    '101030129': <String, Object?>{'id': '50515057', 'name': '青雀凝华'},
    '101030002': <String, Object?>{'id': '50515058', 'name': '凤翎'},
  },
};

void main() {
  group('evalTemplate：行模板只认白名单变量', () {
    test('存档字段 + 加法', () {
      expect(
        evalTemplate(r'${2000 + info.bag.itemBagMax}', <String, Object?>{
          'info': <String, Object?>{
            'bag': <String, Object?>{'itemBagMax': 18},
          },
        }),
        '2018',
      );
    });

    test('步骤参数 + 运行时变量 + 拼接', () {
      expect(
        evalTemplate(r'${arg.cfg.series}_${item.level + 1}', <String, Object?>{
          'arg': <String, Object?>{
            'cfg': <String, Object?>{'series': 150010001},
          },
          'item': <String, Object?>{'level': 3},
        }),
        '150010001_4',
      );
    });

    test('变量取不到 → 抛错（调用方判「数据未就绪」，不许猜 0）', () {
      expect(
        () => evalTemplate(r'${arg.cfg.series}', const <String, Object?>{}),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('resolveArchiveId：8 位真 id → 9 位存档键', () {
    test('唯一命中', () {
      expect(
        resolveArchiveId(tables()['Prop'], '50515058'),
        '101030002',
      );
    });

    test('已是 9 位键 → 原样', () {
      expect(resolveArchiveId(tables()['Prop'], '101030001'), '101030001');
    });

    test('两行复用同一个 8 位 id → 靠名字唯一化', () {
      expect(
        resolveArchiveId(tables()['Prop'], '50515057', expectedName: '燕之翼'),
        '101030001',
      );
      expect(
        resolveArchiveId(tables()['Prop'], '50515057', expectedName: '青雀凝华'),
        '101030129',
      );
    });

    test('名字也对不上 → null（不猜第一个）', () {
      expect(resolveArchiveId(tables()['Prop'], '50515057'), isNull);
      expect(
        resolveArchiveId(tables()['Prop'], '50515057', expectedName: '无关的东西'),
        isNull,
      );
    });
  });

  group('resolveSpendRule：按声明表算出「要花什么」', () {
    final rule = SpendRule(
      table: 'Wing',
      row: r'${arg.cfg.series}_${item.level + 1}',
    );

    test('未拥有（0 级）→ 取 _1 行，1 个燕之翼', () {
      final res = resolveSpendRule(
        rule: rule,
        tables: (t) => tables()[t],
        args: <String, Object?>{
          'cfg': <String, Object?>{'series': 150010001},
        },
        itemVars: <String, Object?>{'level': 0, 'name': '燕之翼'},
        info: <String, Object?>{},
      );
      expect(res.ok, isTrue);
      expect(res.rowKey, '150010001_1');
      expect(res.needs, hasLength(1));
      expect(res.needs.single.alternatives, <String>['101030001']);
      expect(res.needs.single.count, 1);
      expect(res.scope, StockScope.bagAndWarehouse);
    });

    test('1 级 → 取 _2 行，2 个', () {
      final res = resolveSpendRule(
        rule: rule,
        tables: (t) => tables()[t],
        args: <String, Object?>{
          'cfg': <String, Object?>{'series': 150010001},
        },
        itemVars: <String, Object?>{'level': 1, 'name': '燕之翼'},
        info: <String, Object?>{},
      );
      expect(res.rowKey, '150010001_2');
      expect(res.needs.single.count, 2);
    });

    test('名字缺 → 双行复用判「数据未就绪」，不许随便挑一行', () {
      final res = resolveSpendRule(
        rule: rule,
        tables: (t) => tables()[t],
        args: <String, Object?>{
          'cfg': <String, Object?>{'series': 150010001},
        },
        itemVars: <String, Object?>{'level': 0},
        info: <String, Object?>{},
      );
      expect(res.ok, isFalse);
      expect(res.reason, contains('对应不上'));
    });

    test('配置行不存在 → 判不了（不是"不用花"）', () {
      final res = resolveSpendRule(
        rule: SpendRule(table: 'Wing', row: '999999_1'),
        tables: (t) => tables()[t],
        args: const <String, Object?>{},
        info: const <String, Object?>{},
      );
      expect(res.ok, isFalse);
      expect(res.reason, contains('缺 999999_1 行'));
    });

    test('该行没有消耗列 → 空需求（合法）', () {
      final res = resolveSpendRule(
        rule: SpendRule(table: 'Empty', row: '1'),
        tables: (t) => <String, Object?>{
          'Empty': <String, Object?>{
            '1': <String, Object?>{'name': 'x'},
          },
        }[t],
        args: const <String, Object?>{},
        info: const <String, Object?>{},
      );
      expect(res.ok, isTrue);
      expect(res.needs, isEmpty);
    });
  });
}
