import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/grow/stove_editor.dart';

/// 炼丹炉合成对话框的**性能与功能回归**（2026-11-08 卡顿修复）。
///
/// 钉住三件事：
/// * 切 tab 不重建目录 / 兑换索引（用 `tables('Compose')` 调用次数当代理）；
/// * 四个 tab 的配方条数与改之前一致（消耗品 50 / 宝石 71 / 丹药 60 / 魂魄 4，
///   材料全够时过滤结果不变）；
/// * 411×914 dp 窄屏无 `RenderFlex overflowed`。
void main() {
  const int noLimit = 268435455; // Compose 表「无此限制」的官方哨兵值。

  // 一张与线上同分布的 Compose 表：labelType 1/4/3/5 = 消耗品/宝石/丹药/魂魄。
  final Map<String, Object?> compose = <String, Object?>{};
  var id = 1;
  void add(int count, int labelType, String prefix) {
    for (var i = 0; i < count; i++) {
      final cid = id++;
      compose['r$cid'] = <String, Object?>{
        'id': cid,
        'labelType': labelType,
        'name': '$prefix$cid',
        'targetId': '$cid',
        'targetType': 'item',
        'composeLevel': 1,
        'dungeonId': noLimit,
        'mifangId': noLimit,
        'composeExp': 1,
        'consume_type': 'item',
        'consume_subType': '9000$cid',
        'consume_count': '1',
      };
    }
  }

  add(50, 1, '消耗品');
  add(71, 4, '宝石');
  add(60, 3, '丹药');
  add(4, 5, '魂魄');

  int composeCalls = 0;
  Object? tables(String name) {
    if (name == 'Compose') composeCalls++;
    return switch (name) {
      'Compose' => compose,
      _ => null,
    };
  }

  /// 材料全够：每条配方 1 个材料，背包里放 2 个。
  Map<String, Object?> infoWithMaterials({int stoveLevel = 5}) =>
      <String, Object?>{
        'compose': <String, Object?>{'level': stoveLevel},
        'bag': <String, Object?>{
          'item': <String, Object?>{
            for (var cid = 1; cid <= 185; cid++)
              '9000$cid': <String, Object?>{
                'id': int.parse('9000$cid'),
                'count': 2,
              },
          },
        },
      };

  Map<String, Object?> infoWithoutMaterials({int stoveLevel = 5}) =>
      <String, Object?>{
        'compose': <String, Object?>{'level': stoveLevel},
        'bag': <String, Object?>{'item': <String, Object?>{}},
      };

  DailyContext ctxOf(Map<String, Object?> info) => DailyContext(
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

  Future<void> pumpStove(
    WidgetTester tester, {
    required DailyContext ctx,
    Size size = const Size(800, 600),
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          // 编辑器内部是 Column + Flexible(ListView.builder) → 外层必须给有界高度。
          body: Center(
            child: SizedBox(
              width: 380,
              height: 520,
              child: _StoveHost(ctx: ctx),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const List<String> tabLabels = <String>['宝石', '丹药', '魂魄', '消耗品'];

  testWidgets('切 tab 不重建目录 / 索引：Compose 全表只读一次', (tester) async {
    composeCalls = 0;
    await pumpStove(tester, ctx: ctxOf(infoWithMaterials()));
    final afterOpen = composeCalls;
    expect(afterOpen, 1,
        reason: '打开时 StoveCatalog 只解析一次（兑换索引不读 Compose）');

    for (final label in tabLabels) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(composeCalls, afterOpen,
        reason: '切 tab 不该重新解析 Compose 全表 / 重建索引');
    expect(tester.takeException(), isNull,
        reason: '切 tab 后不许有 RenderFlex 溢出');
    // 懒加载列表内容正确：切回消耗品后仍能看到消耗品配方行。
    expect(find.textContaining('消耗品'), findsWidgets);
  });

  testWidgets('加入方案：四 tab 计数 50/71/60/4，切 tab 后不变', (tester) async {
    await pumpStove(tester, ctx: ctxOf(infoWithMaterials()));
    expect(find.text('50'), findsOneWidget);
    expect(find.text('71'), findsOneWidget);
    expect(find.text('60'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);

    for (final label in tabLabels) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(find.text('50'), findsOneWidget);
    expect(find.text('71'), findsOneWidget);
    expect(find.text('60'), findsOneWidget);
    expect(find.text('4'), findsOneWidget,
        reason: '切 tab 只复用缓存清单，条数不能变');
    expect(tester.takeException(), isNull);
  });

  testWidgets('配方行标签：材料够 2 次 → 「可合 2 个」', (tester) async {
    await pumpStove(tester, ctx: ctxOf(infoWithMaterials()));
    expect(find.text('可合 2 个'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('材料全无 → 各 tab 过滤为空，只提示「无可合成的材料」', (tester) async {
    await pumpStove(tester, ctx: ctxOf(infoWithoutMaterials()));
    expect(find.text('无可合成的材料'), findsOneWidget);
    for (final label in <String>['宝石', '丹药', '魂魄']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text('无可合成的材料'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('411×914：炼丹炉四 tab 切换不溢出', (tester) async {
    await pumpStove(
      tester,
      ctx: ctxOf(infoWithMaterials()),
      size: const Size(411, 914),
    );
    for (final label in tabLabels) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull,
        reason: '411dp 宽下不许 RenderFlex overflowed');
  });

  testWidgets('切 tab 高度固定：空 tab 与有配方 tab 一样高（不许忽高忽低）', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 914);
    addTearDown(tester.view.reset);

    // 外壳同款约束：Column(min) + Flexible，可用高度 = 弹窗上限（88% 屏高）。
    final key = GlobalKey();
    Future<double> pumpAndMeasure(DailyContext ctx) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 380,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: 914 * 0.88),
                  child: Column(
                    key: key,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const SizedBox(height: 60),
                      Flexible(
                        child: _StoveHost(ctx: ctx),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getSize(find.byKey(key)).height;
    }

    // 材料全无 → 四个 tab 都是空态（原先这里会把对话框压到 ~176）。
    final empty = await pumpAndMeasure(ctxOf(infoWithoutMaterials()));
    for (final label in tabLabels) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(key)).height, empty,
          reason: '空 tab 高度必须一致');
    }

    // 有配方时也必须是同一个高度。
    final filled = await pumpAndMeasure(ctxOf(infoWithMaterials()));
    expect(filled, empty, reason: '空 tab 与满列表的对话框高度必须相同');
    expect(tester.takeException(), isNull);
  });

  testWidgets('炉 ≥3 级隐藏「冲到三级炉」', (tester) async {
    await pumpStove(
      tester,
      ctx: ctxOf(infoWithMaterials(stoveLevel: 5)),
    );
    await tester.tap(find.byKey(const ValueKey<String>('stove-mode')));
    await tester.pumpAndSettle();
    expect(find.text('冲到三级炉'), findsNothing);
    expect(find.text('自定义'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('炉 2 级仍可选「冲到三级炉」', (tester) async {
    await pumpStove(
      tester,
      ctx: ctxOf(infoWithMaterials(stoveLevel: 2)),
    );
    await tester.tap(find.byKey(const ValueKey<String>('stove-mode')));
    await tester.pumpAndSettle();
    expect(find.text('冲到三级炉'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

/// 宿主：像 param_dialog 那样持有草稿，onChanged 写回后重建（每次造新 Map，
/// 正好复现「identical 永远失效」的场景 → 逼 `_configEquals` 按内容比较生效）。
class _StoveHost extends StatefulWidget {
  const _StoveHost({required this.ctx});

  final DailyContext ctx;

  @override
  State<_StoveHost> createState() => _StoveHostState();
}

class _StoveHostState extends State<_StoveHost> {
  Map<String, Object?> cfg = <String, Object?>{};

  @override
  Widget build(BuildContext context) => StoveComposeEditor(
    ctx: widget.ctx,
    config: cfg,
    onChanged: (v) => setState(() => cfg = <String, Object?>{...v}),
  );
}
