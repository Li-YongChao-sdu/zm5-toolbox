import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/widgets/adaptive_split.dart';
import 'package:zm5/ui/widgets/adaptive_stack.dart';

/// 把测试视口设成 [width] x 800，并挂上 [child]。
///
/// 踩过的坑（两条都记在这里）：
/// 1. 只改 `MediaQueryData.size` 没用 —— `LayoutBuilder` 读的是父级给的
///    `BoxConstraints`，不是 MediaQuery 的值。
/// 2. 在 `SizedBox(width: 1200)` 里也没用 —— 测试视口默认只有 800x600，
///    SizedBox 会被父约束压回 800，于是「1200 宽」实际按 800 跑，
///    而 800 < 840 被误判成窄屏。
/// 正解是改**视口本身**：`tester.view.physicalSize` + `devicePixelRatio = 1`。
Future<void> pumpAt(
  WidgetTester tester,
  Widget child, {
  double width = 1200,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  // AdaptiveSplit / AdaptiveStack 现在是 ConsumerWidget（要读「启用横屏」镜像 ——
  // window_size 的 forcedLandscape 判档）→ 必须包 ProviderScope；不 override 时
  // landscapeProvider 默认 false = 原行为。
  await tester.pumpWidget(
    ProviderScope(child: MaterialApp(home: Scaffold(body: child))),
  );
}

const _split = AdaptiveSplit(
  list: Text('LIST'),
  detail: Text('DETAIL'),
  showDetail: false,
  onBack: _noop,
  detailTitle: '详情',
);

void _noop() {}

void main() {
  // ==================================================================
  // AdaptiveSplit —— Material 3 list-detail
  // 宽屏：列表与详情并排；窄屏：一次只显示一个，详情顶栏带返回
  // ==================================================================
  group('AdaptiveSplit', () {
    testWidgets('宽屏：列表与详情并排，无返回按钮', (tester) async {
      await pumpAt(tester, _split);

      expect(find.text('LIST'), findsOneWidget);
      expect(find.text('DETAIL'), findsOneWidget);
      expect(find.text('详情'), findsNothing,
          reason: '宽屏不需要顶栏返回按钮');

      // 两栏左右并排（左边的 x 更小），不是上下
      final l = tester.getTopLeft(find.text('LIST'));
      final d = tester.getTopLeft(find.text('DETAIL'));
      expect(d.dx, greaterThan(l.dx));
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏：默认只显示列表，详情藏起来', (tester) async {
      await pumpAt(tester, _split, width: 411);

      expect(find.text('LIST'), findsOneWidget);
      expect(find.text('DETAIL'), findsNothing,
          reason: '窄屏一次只显示一个，否则 411dp 下两栏都挤爆');
    });

    testWidgets('窄屏：showDetail=true 时显示详情 + 顶栏标题 + 返回按钮', (tester) async {
      var backCount = 0;
      await pumpAt(
        tester,
        AdaptiveSplit(
          list: const Text('LIST'),
          detail: const Text('DETAIL'),
          showDetail: true,
          onBack: () => backCount++,
          detailTitle: '我的账号',
        ),
        width: 411,
      );

      expect(find.text('DETAIL'), findsOneWidget);
      expect(find.text('LIST'), findsNothing);
      expect(find.text('我的账号'), findsOneWidget, reason: '顶栏要显示当前在谁');

      await tester.tap(find.byIcon(Icons.arrow_back));
      expect(backCount, 1, reason: '点返回必须通知页面退回列表');
    });

    testWidgets('窄屏→宽屏：同一份数据在两栏下都要能渲染（旋转不用特殊处理）',
        (tester) async {
      await pumpAt(tester, _split, width: 411);
      expect(find.text('DETAIL'), findsNothing);

      await pumpAt(tester, _split, width: 914);
      expect(find.text('LIST'), findsOneWidget);
      expect(find.text('DETAIL'), findsOneWidget,
          reason: '宽屏必须两栏都在');
      expect(tester.takeException(), isNull);
    });
  });

  // ==================================================================
  // AdaptiveStack —— Material 3 supporting pane
  // 宽屏：支撑面板在左侧；窄屏：重排到内容**下方**（不是丢弃、不是覆盖）
  // ==================================================================
  group('AdaptiveStack', () {
    testWidgets('宽屏：两个面板左右并排', (tester) async {
      await pumpAt(tester,
          const AdaptiveStack(list: Text('LIST'), detail: Text('DETAIL')));

      final l = tester.getTopLeft(find.text('LIST'));
      final d = tester.getTopLeft(find.text('DETAIL'));
      expect(d.dx, greaterThan(l.dx), reason: '宽屏应左右并排');
      expect(l.dy, d.dy);
    });

    testWidgets('窄屏：重排为上下堆叠，两块都还在', (tester) async {
      await pumpAt(
          tester,
          const AdaptiveStack(list: Text('LIST'), detail: Text('DETAIL')),
          width: 411);

      expect(find.text('LIST'), findsOneWidget, reason: '窄屏也不能把支撑面板丢掉');
      expect(find.text('DETAIL'), findsOneWidget);

      final l = tester.getTopLeft(find.text('LIST'));
      final d = tester.getTopLeft(find.text('DETAIL'));
      expect(d.dy, greaterThan(l.dy), reason: '窄屏必须是上下，不是左右');
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏：listFlex 生效（下方面板按比例更大）', (tester) async {
      await pumpAt(
        tester,
        const AdaptiveStack(
          list: Text('LIST'),
          detail: Text('DETAIL'),
          listFlex: 2,
          detailFlex: 3,
        ),
        width: 411,
      );

      final l = tester.getSize(find.text('LIST'));
      final d = tester.getSize(find.text('DETAIL'));
      expect(d.height, greaterThan(l.height),
          reason: 'detailFlex 3 > listFlex 2，任务区应比清单区高');
    });
  });
}