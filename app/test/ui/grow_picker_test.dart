import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/grow/list_picker.dart';

/// 养成族选择器的**显示名**（2026-11-08 用户拍板）：
/// * 法宝显示 `X阶<当前形态名>+<等级>`，一阶也带 `1阶`；
/// * 翅膀显示 `Wing` 表当前等级行的带阶名字（如「七阶龙之翼」）；
/// * 两者**只管显示**：点选后 `config['name']` 仍写基础名，不污染已存方案
///   （`ListPickerEditor._pick` 写 `title`，`displayTitle` 只参与渲染）；
/// * 单选写 `int`、多选写 `List<int>`（TASK-FACES §13）不破。
void main() {
  final Map<String, Object?> magicTable = <String, Object?>{
    '130010001': <String, Object?>{
      'id': '130010001',
      'name': '牛魔怒吼',
      'series': 1,
      'order': 1,
      'showOrder': 1,
      'isAdvance': 1,
    },
    '130010002': <String, Object?>{
      'id': '130010002',
      'name': '二阶牛魔怒吼',
      'series': 1,
      'order': 2,
      'showOrder': 1,
      'isAdvance': 0,
    },
    '130020001': <String, Object?>{
      'id': '130020001',
      'name': '桃木剑',
      'series': 2,
      'order': 1,
      'showOrder': 2,
      'isAdvance': 1,
    },
    '130030001': <String, Object?>{
      'id': '130030001',
      'name': '玉净瓶',
      'series': 3,
      'order': 1,
      'showOrder': 3,
      'isAdvance': 0,
    },
  };

  final Map<String, Object?> levelTable = <String, Object?>{
    '130010001_0': _recipe('101'),
    '130010002_3': _recipe('102'),
    '130020001_0': _recipe('103'),
    '130020001_2': _recipe('104'),
    '130030001_0': _recipe('105'),
  };

  final Map<String, Object?> wingTable = <String, Object?>{
    '150010001_1': <String, Object?>{
      'id': '150010001_1',
      'name': '龙之翼',
      'level': 1,
    },
    '150010001_7': <String, Object?>{
      'id': '150010001_7',
      'name': '七阶龙之翼',
      'level': 7,
    },
    '150020001_1': <String, Object?>{
      'id': '150020001_1',
      'name': '蝶之翼',
      'level': 1,
    },
    '150020001_6': <String, Object?>{
      'id': '150020001_6',
      'name': '六阶蝶之翼',
      'level': 6,
    },
  };

  // 存档：系列 1 穿着二阶形态 Lv3、系列 2 躺背包一阶 Lv2、系列 3 没有；
  // 龙之翼 Lv7 在背包 wing 桶、蝶之翼没有。
  final Map<String, Object?> info = <String, Object?>{
    'p1': <String, Object?>{
      'equipments': <String, Object?>{
        'amulet': <String, Object?>{
          'entityId': 'e1',
          'id': '130010002',
          'name': '二阶牛魔怒吼',
          'level': 3,
          'growthRate': 0,
          'fiveElements': <int>[],
          'quality': 1,
        },
      },
    },
    'bag': <String, Object?>{
      'magicWeapon': <String, Object?>{
        'e2': <String, Object?>{
          'entityId': 'e2',
          'id': '130020001',
          'name': '桃木剑',
          'level': 2,
          'growthRate': 0,
          'fiveElements': <int>[],
          'quality': 1,
        },
      },
      'wing': <String, Object?>{
        'w1': <String, Object?>{
          'entityId': 'w1',
          'id': '150010001',
          'name': '七阶龙之翼',
          'level': 7,
        },
      },
      'item': <String, Object?>{},
    },
    'compose': <String, Object?>{'level': 5},
  };

  Object? tables(String name) => switch (name) {
    'Magicweapon' => magicTable,
    'MagicweaponLev' => levelTable,
    'MagicweaponAdvance' => <String, Object?>{},
    'Wing' => wingTable,
    // WingId 不在运行时热表清单里（用户口径）：名字一律走 Wing 表 + 兜底。
    'WingId' => null,
    _ => null,
  };

  DailyContext ctx() => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 8),
    catalog: FunctionOpenCatalog(),
    questMap: const <int, dynamic>{},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
    tables: tables,
    rawInfo: info,
  );

  Future<_HostState> pump(
    WidgetTester tester, {
    required Widget Function(
      Map<String, Object?> cfg,
      ValueChanged<Map<String, Object?>> onChanged,
    ) builder,
    Size size = const Size(800, 600),
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.zero,
            child: _Host(builder: builder),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.state<_HostState>(find.byType(_Host));
  }

  testWidgets('法宝：显示带阶数与 +等级，点击后 config[name] 仍是基础名', (tester) async {
    final host = await pump(
      tester,
      builder: (cfg, onChanged) => MagicPickerEditor(
        ctx: ctx(),
        config: cfg,
        onChanged: onChanged,
        kind: MagicPickerKind.wear,
      ),
    );

    expect(find.text('二阶牛魔怒吼+3'), findsOneWidget);
    expect(find.text('1阶桃木剑+2'), findsOneWidget,
        reason: '一阶表行只有基础名，补 1阶');
    expect(find.text('玉净瓶'), findsOneWidget,
        reason: '未拥有不拼等级、只显示基础名');
    expect(find.text('牛魔怒吼'), findsNothing,
        reason: '基础名不再作为行单独显示');

    await tester.tap(find.text('二阶牛魔怒吼+3'));
    await tester.pumpAndSettle();
    expect(host.cfg['name'], '牛魔怒吼',
        reason: 'displayTitle 只管显示，写回方案仍是基础名');
    expect(host.cfg['series'], 1, reason: '单选写 int');
  });

  testWidgets('翅膀：显示带阶名字，wear 单选写 int 且 name 仍是基础名', (tester) async {
    final host = await pump(
      tester,
      builder: (cfg, onChanged) => WingPickerEditor(
        ctx: ctx(),
        config: cfg,
        onChanged: onChanged,
        kind: WingPickerKind.wear,
      ),
    );

    expect(find.text('七阶龙之翼'), findsOneWidget,
        reason: '按存档当前等级取 Wing 表 _7 行的名字');
    expect(find.text('蝶之翼'), findsOneWidget,
        reason: '未拥有显示基础名');
    expect(find.text('龙之翼'), findsNothing);

    await tester.tap(find.text('七阶龙之翼'));
    await tester.pumpAndSettle();
    expect(host.cfg['name'], '龙之翼');
    expect(host.cfg['series'], 150010001, reason: 'wear 单选写 int');
  });

  testWidgets('翅膀 unlock 多选写 List<int>，name 仍基础名（§13 口径不破）', (tester) async {
    final host = await pump(
      tester,
      builder: (cfg, onChanged) => WingPickerEditor(
        ctx: ctx(),
        config: cfg,
        onChanged: onChanged,
        kind: WingPickerKind.unlock,
      ),
    );

    await tester.tap(find.text('七阶龙之翼'));
    await tester.tap(find.text('蝶之翼'));
    await tester.pumpAndSettle();
    expect(host.cfg['series'], <int>[150010001, 150020001],
        reason: 'unlock 多选写 List<int>');
    expect(host.cfg['name'], '龙之翼');
  });

  testWidgets('411×914：法宝选择器窄屏不溢出', (tester) async {
    await pump(
      tester,
      size: const Size(411, 914),
      builder: (cfg, onChanged) => MagicPickerEditor(
        ctx: ctx(),
        config: cfg,
        onChanged: onChanged,
        kind: MagicPickerKind.wear,
      ),
    );
    expect(tester.takeException(), isNull,
        reason: '411dp 宽下不许 RenderFlex overflowed');
    expect(find.text('二阶牛魔怒吼+3'), findsOneWidget);
  });
}

Map<String, Object?> _recipe(String id) => <String, Object?>{
  'consume_type': 'item',
  'consume_subType': id,
  'consume_count': '1',
};

/// 宿主：像 param_dialog 那样持有草稿，onChanged 写回后重建（造新 Map）。
class _Host extends StatefulWidget {
  const _Host({required this.builder});

  final Widget Function(
    Map<String, Object?> cfg,
    ValueChanged<Map<String, Object?>> onChanged,
  ) builder;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  Map<String, Object?> cfg = <String, Object?>{};

  @override
  Widget build(BuildContext context) => widget.builder(
        cfg,
        (v) => setState(() => cfg = <String, Object?>{...v}),
      );
}
