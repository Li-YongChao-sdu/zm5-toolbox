import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/title_max_power.dart';

/// 称号系列解析与解锁条件：每系列只暴露当前阶段，未解锁=0阶首档。
void main() {
  // 一个系列 2 档。行 key 用稳定的 1400xxxx（存档/服务端 id），行内 id 用 7000xxxx。
  const int k1 = 140001001;
  const int k2 = 140001002;
  final titleOpen = <String, Object?>{
    '$k1': <String, Object?>{
      'id': 7001, 'series': 32, 'originalId': 7001,
      'nextTitleId': 7002, 'name': '单身狗',
      'openType': 'itemId', 'openSubType': 101, 'openCount': 1,
    },
    '$k2': <String, Object?>{
      'id': 7002, 'series': 32, 'originalId': 7001,
      'nextTitleId': 268435455, 'name': '单身狗',
      'openType': 'itemId', 'openSubType': 101, 'openCount': 2,
    },
  };

  test('未拥有 → 0阶、currentId=首档行 key', () {
    final opts = titleSeriesOptions(titleOpen, const <String, Object?>{});
    expect(opts.length, 1);
    final o = opts.single;
    expect(o.step, 0);
    expect(o.owned, isFalse);
    expect(o.currentId, k1);
    expect(o.label, '单身狗 · 0阶');
  });

  test('拥有第2档 → 2阶、currentId=第2档行 key', () {
    final bag = <String, Object?>{
      't': <String, Object?>{'id': k2, 'entityId': 'e2'},
    };
    final opts = titleSeriesOptions(titleOpen, bag);
    final o = opts.single;
    expect(o.step, 2);
    expect(o.owned, isTrue);
    expect(o.currentId, k2);
  });

  test('拥有第1档 → 1阶', () {
    final bag = <String, Object?>{
      't': <String, Object?>{'id': k1, 'entityId': 'e1'},
    };
    final o = titleSeriesOptions(titleOpen, bag).single;
    expect(o.step, 1);
    expect(o.currentId, k1);
  });

  group('titleOpenConditionMet', () {
    final info = <String, Object?>{
      'bag': <String, Object?>{
        'item': <String, Object?>{
          'x': <String, Object?>{'id': 101, 'count': 5},
        },
      },
      'dungeon': <String, Object?>{
        '9001': <String, Object?>{'passNum': 1},
      },
    };

    test('itemId：背包数量达标', () {
      final row = <String, Object?>{
        'openType': 'itemId', 'openSubType': 101, 'openCount': 3,
      };
      expect(
        titleOpenConditionMet(info, row,
            vipLevel: 0, bagCount: (id) => id == '101' ? 5 : 0),
        isTrue,
      );
    });

    test('itemId：数量不足', () {
      final row = <String, Object?>{
        'openType': 'itemId', 'openSubType': 101, 'openCount': 9,
      };
      expect(
        titleOpenConditionMet(info, row,
            vipLevel: 0, bagCount: (id) => 5),
        isFalse,
      );
    });

    test('dungeonId：已通关', () {
      final row = <String, Object?>{
        'openType': 'dungeonId', 'openSubType': 9001,
      };
      expect(
        titleOpenConditionMet(info, row, vipLevel: 0, bagCount: null),
        isTrue,
      );
    });

    test('vip：等级达标', () {
      final row = <String, Object?>{
        'openType': 'vip', 'openSubType': 6,
      };
      expect(
        titleOpenConditionMet(info, row, vipLevel: 8, bagCount: null),
        isTrue,
      );
      expect(
        titleOpenConditionMet(info, row, vipLevel: 3, bagCount: null),
        isFalse,
      );
    });
  });

  group('titleAdvanceableOf 连续进阶', () {
    Map<String, Object?> info(Map<String, Object?> bagTitle) =>
        <String, Object?>{'bag': <String, Object?>{'title': bagTitle}};

    test('未拥有、材料充足 → 一次连升到 2 阶', () {
      final list = titleAdvanceableOf(
        info(const {}),
        titleOpen,
        vipLevel: 0,
        bagCount: (id) => id == '101' ? 5 : 0,
      );
      expect(list.length, 1);
      final a = list.single;
      expect(a.currentStep, 0);
      expect(a.targetStep, 2);
    });

    test('未拥有、只够首档 → 停在 1 阶', () {
      final list = titleAdvanceableOf(
        info(const {}),
        titleOpen,
        vipLevel: 0,
        bagCount: (id) => id == '101' ? 1 : 0,
      );
      expect(list.single.targetStep, 1);
    });

    test('未拥有、材料为 0 → 不在可进阶列表', () {
      final list = titleAdvanceableOf(
        info(const {}),
        titleOpen,
        vipLevel: 0,
        bagCount: (id) => 0,
      );
      expect(list, isEmpty);
    });

    test('已拥有 1 阶、材料够 → 能升到 2 阶', () {
      final list = titleAdvanceableOf(
        info(<String, Object?>{
          't': <String, Object?>{'id': k1, 'entityId': 'e1'},
        }),
        titleOpen,
        vipLevel: 0,
        bagCount: (id) => id == '101' ? 5 : 0,
      );
      final a = list.single;
      expect(a.currentStep, 1);
      expect(a.targetStep, 2);
    });
  });
}
