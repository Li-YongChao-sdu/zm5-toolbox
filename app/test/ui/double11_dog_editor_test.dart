import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/panel_facts.dart';
import 'package:zm5/services/double11_dog_ops.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/double11_dog/editor.dart';
import 'package:zm5/ui/widgets/zm5_button.dart';

/// 双十一神汪卡的操作面板（`editor: 'double11Dog'`）：
/// **纯运行态** —— 点按钮立刻发包、用回包刷新面板，不写回任何配置。
void main() {
  const common = <String, Object?>{
    '1': <String, Object?>{'dailyDrawNum': 1},
  };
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

  Map<String, Object?> dogData() => <String, Object?>{
        'data': <String, Object?>{
          'dog_1': 2,
          'dog_2': 5,
          'dog_3': 0,
          'dogPos': <String, Object?>{'1': 1},
          'codeLog': <Object?>[
            <Object?>[1, 1, 'CODE-A'],
          ],
        },
      };

  DailyContext ctxOf({Map<String, Object?>? double11}) => DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 11, 11),
        catalog: FunctionOpenCatalog(),
        questMap: const {},
        passedLevels: const {},
        monthCardData: null,
        liveness: 0,
        tables: (t) => switch (t) {
          'Double11Common' => common,
          'Double11Dog' => dogs,
          _ => null,
        },
        everyDay: const <String, dynamic>{},
        panel: double11 == null ? null : (PanelFacts()..double11 = double11),
      );

  Future<_FakeOps> pumpEditor(
    WidgetTester tester, {
    Map<String, Object?>? double11,
    bool withOps = true,
  }) async {
    final fake = _FakeOps(data: double11 ?? dogData());
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(900, 1200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 460,
              height: 900,
              child: Double11DogEditor(
                ctx: ctxOf(double11: withOps ? null : double11),
                ops: withOps ? fake.ops : null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return fake;
  }

  testWidgets('面板：卡状态 / 赠送码都可读，卡格里没有单个激活按钮', (tester) async {
    await pumpEditor(tester);

    expect(find.text('博美汪'), findsOneWidget, reason: '赠送码那行的卡名');
    expect(find.text('博美汪×2'), findsOneWidget);
    expect(find.text('柴犬汪×5'), findsOneWidget);
    expect(find.text('泡泡汪'), findsOneWidget, reason: '未获得只显示名字');
    expect(find.text('CODE-A'), findsOneWidget);
    expect(
      find.text('免费：1/1 · 赠送：1/1'),
      findsOneWidget,
      reason: '白送那次和赠送换来的那次都还没用',
    );
    expect(find.text('一键激活（1 张）'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('double11-activate-2')), findsNothing,
        reason: '单卡激活按钮已删，统一走一键激活');
    expect(tester.takeException(), isNull);
  });

  testWidgets('抽 1 次 → 发 double11Lottery {}，次数与卡量立刻刷新', (tester) async {
    final fake = await pumpEditor(tester);

    await tester.tap(find.byKey(const ValueKey<String>('double11-draw')));
    await tester.pumpAndSettle();

    expect(fake.sent.single.$1, kDouble11LotteryRoute);
    expect(fake.sent.single.$2, const <String, Object?>{});
    expect(find.text('免费：0/1 · 赠送：1/1'), findsOneWidget,
        reason: '白送那次抽掉了，赠送还能再换一次');
    final draw = tester.widget<Zm5Button>(
      find.byKey(const ValueKey<String>('double11-draw')),
    );
    expect(draw.onPressed, isNull, reason: '抽完就置灰');
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('赠送 → 发 dog2Code {id, type:1}，送过仍可继续送', (tester) async {
    final fake = await pumpEditor(tester);

    await tester.tap(find.byKey(const ValueKey<String>('double11-gift-1')));
    await tester.pumpAndSettle();

    expect(fake.sent.single.$1, kDouble11Dog2CodeRoute);
    expect(fake.sent.single.$2, <String, Object?>{'id': 1, 'type': 1});
    expect(find.text('CODE-NEW'), findsOneWidget);
    expect(find.text('已送'), findsNothing);
    expect(find.text('免费：1/1 · 赠送：0/1'), findsOneWidget,
        reason: '今天送过之后，按钮上的赠送次数归零');
    final gift = tester.widget<Zm5Button>(
      find.byKey(const ValueKey<String>('double11-gift-1')),
    );
    expect(gift.onPressed, isNotNull,
        reason: '今天送过之后又拿到卡，仍然可以继续赠送');

    await tester.tap(find.byKey(const ValueKey<String>('double11-gift-1')));
    await tester.pumpAndSettle();
    expect(fake.sent, hasLength(2), reason: '第二次点仍然发包');
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('一键激活 → 逐张发 activeDouble11Dog {id, type:0}', (tester) async {
    final fake = await pumpEditor(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('double11-activate-all')),
    );
    await tester.pumpAndSettle();

    expect(fake.sent.single.$1, kDouble11ActivateRoute);
    expect(fake.sent.single.$2, <String, Object?>{'id': 2, 'type': 0});
    expect(find.text('柴犬汪×5'), findsOneWidget);
    expect(find.text('一键激活'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('兑换激活码 → 发 code2Dog {cdkey}，成功后清空输入框', (tester) async {
    final fake = await pumpEditor(tester);

    await tester.enterText(
      find.byKey(const ValueKey<String>('double11-code')),
      ' GIFT99 ',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('double11-redeem')));
    await tester.pumpAndSettle();

    expect(fake.sent.single.$1, kDouble11Code2DogRoute);
    expect(fake.sent.single.$2, <String, Object?>{'cdkey': 'GIFT99'});
    expect(find.text('GIFT99'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('赠送码可复制', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add('${(call.arguments as Map)['text']}');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey<String>('double11-copy-0')));
    await tester.pump();
    expect(copied, <String>['CODE-A']);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('没读到卡数据 → 提示先进入存档', (tester) async {
    await pumpEditor(tester, double11: null, withOps: false);
    expect(find.textContaining('先进入存档'), findsOneWidget);
  });

  testWidgets('没有运行态 ops（只读预览）→ 按钮全部置灰', (tester) async {
    await pumpEditor(tester, double11: dogData(), withOps: false);

    for (final key in <String>[
      'double11-draw',
      'double11-activate-all',
      'double11-gift-1',
    ]) {
      final b = tester.widget<Zm5Button>(find.byKey(ValueKey<String>(key)));
      expect(b.onPressed, isNull, reason: key);
    }
  });
}

class _FakeOps {
  _FakeOps({required this.data});

  Map<String, Object?> data;
  final Map<String, Object?> everyDay = <String, Object?>{
    'double11LotteryCnt': 0,
    'addDouble11LotteryCnt': 0,
  };
  final List<(String, Object?)> sent = <(String, Object?)>[];

  late final Double11DogOps ops = Double11DogOps(
    send: (route, body) async {
      sent.add((route, body));
      final payload = (data['data'] as Map).cast<String, Object?>();
      switch (route) {
        case kDouble11LotteryRoute:
          payload['dog_1'] = asInt(payload['dog_1']) + 1;
          everyDay['double11LotteryCnt'] =
              asInt(everyDay['double11LotteryCnt']) + 1;
        case kDouble11ActivateRoute:
          (payload['dogPos'] as Map)['${(body as Map)['id']}'] = 1;
        case kDouble11Dog2CodeRoute:
          final id = asInt((body as Map)['id']);
          (payload['codeLog'] as List<Object?>).add(<Object?>[1, id, 'CODE-NEW']);
          everyDay['addDouble11LotteryCnt'] =
              asInt(everyDay['addDouble11LotteryCnt']) + 1;
      }
      return <String, Object?>{'code': 200};
    },
    snapshotData: () => data,
    snapshotEveryDay: () => everyDay,
  );
}
