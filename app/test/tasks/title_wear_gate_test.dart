import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/daily_task.dart';
import 'package:zm5/tasks/service/daily_registry.dart';
import 'package:zm5/tasks/service/executability_engine.dart';

/// 「称号装备」门槛（`titleWearGate`）：只看存档里**已拥有**的称号。
///
/// 回归的是 2026-11-09 用户截图那个假「已完成·已穿戴」：一个称号都没有时，
/// `titleSeriesOptions` 仍会列出全部系列（未拥有 → step 0），于是
/// `options.isEmpty` 永远不成立、`wearable == 0` → 判成 `done('已穿戴')`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  // 一个系列两档：行 key 稳定 1400xxxx，行内 id 7000xxxx（同 title_series_test）。
  const int k1 = 140001001;
  const int k2 = 140001002;
  final titleOpen = <String, Object?>{
    '$k1': <String, Object?>{
      'id': 7001,
      'series': 32,
      'originalId': 7001,
      'nextTitleId': 7002,
      'name': '单身狗',
      'openType': 'vip',
      'openSubType': 0,
      'openCount': 0,
    },
    '$k2': <String, Object?>{
      'id': 7002,
      'series': 32,
      'originalId': 7001,
      'nextTitleId': 268435455,
      'name': '单身狗',
      'openType': 'vip',
      'openSubType': 0,
      'openCount': 0,
    },
  };

  DailyContext ctx(Object? rawInfo, {bool withTable = true}) => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 11, 9, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const {},
    passedLevels: const {},
    monthCardData: null,
    liveness: 0,
    tables: (t) => withTable && t == 'TitleOpen' ? titleOpen : null,
    rawInfo: rawInfo,
  );

  Map<String, Object?> infoWith({
    Object? bagTitle,
    Object? wornTitle,
  }) => <String, Object?>{
    'p1': <String, Object?>{
      'equipments': <String, Object?>{'title': ?wornTitle},
    },
    'bag': <String, Object?>{'title': ?bagTitle},
  };

  test('一个称号都没有 → 不可执行「还没有称号」（不再假报已完成）', () {
    final info = infoWith(bagTitle: <String, Object?>{});
    final r = engine.evaluate(dailyTaskRegistry['title_wear']!(), ctx(info));
    expect(r.executable, isFalse);
    expect(r.completed, isFalse, reason: '没称号 ≠ 已穿戴');
    expect(r.reasons.single, '还没有称号');
  });

  test('有称号但没穿 → 可执行，后缀报可装备数量', () {
    final info = infoWith(
      bagTitle: <String, Object?>{
        't1': <String, Object?>{'id': k1, 'entityId': 'e1'},
      },
    );
    final r = engine.evaluate(dailyTaskRegistry['title_wear']!(), ctx(info));
    expect(r.executable, isTrue);
    expect(r.suffix, '1 个可装备');
  });

  test('唯一的称号已经穿在角色1身上 → 已完成·已穿戴', () {
    final info = infoWith(
      bagTitle: <String, Object?>{},
      wornTitle: <String, Object?>{'id': k1, 'entityId': 'e1'},
    );
    final r = engine.evaluate(dailyTaskRegistry['title_wear']!(), ctx(info));
    expect(r.completed, isTrue);
    expect(r.suffix, '已穿戴');
  });

  test('穿戴中的称号也算「已拥有」（不在 bag.title 里）', () {
    final info = infoWith(
      bagTitle: <String, Object?>{
        't2': <String, Object?>{'id': k2, 'entityId': 'e2'},
      },
      wornTitle: <String, Object?>{'id': k1, 'entityId': 'e1'},
    );
    final r = engine.evaluate(dailyTaskRegistry['title_wear']!(), ctx(info));
    expect(r.executable, isTrue, reason: '还有 2 阶没穿 → 可装备');
    expect(r.suffix, '1 个可装备');
  });

  test('TitleOpen 表没加载 → 「读不到称号配置」（判不了 ≠ 没有称号）', () {
    final info = infoWith(bagTitle: <String, Object?>{});
    final r = engine.evaluate(
      dailyTaskRegistry['title_wear']!(),
      ctx(info, withTable: false),
    );
    expect(r.executable, isFalse);
    expect(r.reasons.single, '数据未就绪：读不到称号配置');
  });
}
