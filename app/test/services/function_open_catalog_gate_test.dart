import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/services/function_open_catalog.dart';

/// 活动门控的**配置解析 / 容错**（不依赖真实 assets，走 `loadFromJson` 注入）。
///
/// 三件事：
/// * 官方 `FunctionOpenManager.isOpenByVo` 的 `activityId` 分支（已结束 / 未开放 /
///   仅周末开放三种说法互斥）；
/// * `showShelfTime` / `showUnderTime` 优先于旧的 `shelfTime` / `underTime`；
/// * 单行坏数据只跳过该行；**整表**坏才 fail-closed（`活动配置加载失败`）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 2026-10-19 是周一（周一不在 0;5;6 里）。
  final now = DateTime(2026, 10, 19, 12);

  Map<String, Object?> actRow({
    int id = 2044,
    String shelf = '2026/9/22-23:59:59',
    String under = '2026/10/18-23:59:59',
    String? showShelf,
    String? showUnder,
    String weekDay = '0;1;2;3;4;5;6',
  }) =>
      <String, Object?>{
        'id': id,
        'name': '活动$id',
        'shelfTime': shelf,
        'underTime': under,
        'showShelfTime': ?showShelf,
        'showUnderTime': ?showUnder,
        'weekDay': weekDay,
        'posName': '0;0;game45',
      };

  Map<String, Object?> foRow({
    String name = 'game45',
    int activityId = 2044,
    int level = 1,
  }) =>
      <String, Object?>{
        'id': 78,
        'name': name,
        'content': '',
        'level': level,
        'dungeonId': '-1',
        'taskId': 268435455,
        'activityId': activityId,
        'hideAfterDungeonId': 0,
        'roleConditions': 0,
      };

  UnlockResult check(
    FunctionOpenCatalog cat, {
    String? functionOpenName,
    int? activityId,
    DateTime? at,
  }) =>
      cat.checkUnlocked(
        functionOpenName: functionOpenName,
        activityId: activityId,
        roleLevel: 100,
        monthCardData: null,
        serverTime: at ?? now,
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        inUnion: false,
      );

  setUp(FunctionOpenCatalog.resetForTest);

  group('FunctionOpen.activityId → 活动窗（官方 isOpenByVo 同构）', () {
    test('自带 activityId 已结束 → 活动已结束', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({'2044': actRow()}),
      );
      final r = check(cat, functionOpenName: 'game45');
      expect(r.unlocked, isFalse);
      expect(r.reason, '活动已结束');
    });

    test('还没到开始时间 → 活动未开放', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({
          '2044': actRow(shelf: '2026/12/1-10:00:00', under: '2026/12/8-23:59:59'),
        }),
      );
      expect(check(cat, functionOpenName: 'game45').reason, '活动未开放');
    });

    test('日期窗口内但今天不是开放日 → 仅周末开放', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({
          '2044': actRow(
            shelf: '2026/10/1-00:00:00',
            under: '2026/10/31-23:59:59',
            weekDay: '0;5;6',
          ),
        }),
      );
      expect(check(cat, functionOpenName: 'game45').reason, '仅周末开放');
    });

    test('表里没有这条活动（官方 _loc5_ 为 null）→ 不拦', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow(activityId: 9999)}),
        activityJson: jsonEncode({'2044': actRow()}),
      );
      expect(check(cat, functionOpenName: 'game45').unlocked, isTrue);
    });

    test('activityId 是哨兵 268435455 → 当作没有关联活动，不拦', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow(activityId: 268435455)}),
        // 即使表里有同名旧活动行（posName 兜底已按用户拍板不做），也不拦。
        activityJson: jsonEncode({'2044': actRow()}),
      );
      expect(check(cat, functionOpenName: 'game45').unlocked, isTrue);
    });

    test('FunctionOpen.activityId 优先于调用方显式 activityId（返场新一期）', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow(activityId: 2044)}), // 已结束
        activityJson: jsonEncode({
          '2044': actRow(),
          '2054': actRow(
            id: 2054,
            shelf: '2026/9/30-23:59:59',
            under: '2026/11/1-23:59:59',
          ),
        }),
      );
      // 任务里可能还写着上一期的 2054；以 FunctionOpen 行的当期 id（2044）为准。
      final r = check(cat, functionOpenName: 'game45', activityId: 2054);
      expect(r.unlocked, isFalse);
      expect(r.reason, '活动已结束');
    });

    test('FunctionOpen 没有关联活动（哨兵）→ 才退回调用方显式 activityId', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow(activityId: 268435455)}),
        activityJson: jsonEncode({
          '2054': actRow(
            id: 2054,
            shelf: '2026/9/30-23:59:59',
            under: '2026/11/1-23:59:59',
          ),
        }),
      );
      final r = check(cat, functionOpenName: 'game45', activityId: 2054);
      expect(r.unlocked, isTrue, reason: r.reason);
    });
  });

  group('showShelfTime / showUnderTime 优先', () {
    test('showUnderTime 已过、旧 underTime 还在未来 → 活动已结束', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({
          '2044': actRow(
            under: '2026/12/31-23:59:59',
            showUnder: '2026/10/18-23:59:59',
          ),
        }),
      );
      expect(check(cat, functionOpenName: 'game45').reason, '活动已结束');
    });

    test('showUnderTime 还在未来、旧 underTime 已过 → 不拦', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({
          '2044': actRow(
            under: '2026/10/18-23:59:59',
            showUnder: '2026/12/31-23:59:59',
          ),
        }),
      );
      expect(check(cat, functionOpenName: 'game45').unlocked, isTrue);
    });

    test('showShelfTime 用来判「还没开始」', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({
          '2044': actRow(
            shelf: '2026/1/1-00:00:00',
            showShelf: '2026/12/1-00:00:00',
            under: '2026/12/8-23:59:59',
          ),
        }),
      );
      expect(check(cat, functionOpenName: 'game45').reason, '活动未开放');
    });
  });

  group('运行时热表优先（活动返场自动跟上）', () {
    test('热表换成新一期 activityId / 名字 / 日期 → 从「已结束」变「可执行」', () async {
      final cat = FunctionOpenCatalog();
      // 旧一期：已结束。
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow(activityId: 2044)}),
        activityJson: jsonEncode({'2044': actRow()}),
      );
      expect(check(cat, functionOpenName: 'game45').reason, '活动已结束');

      // 线上配置更新到返场新一期：新 id、新名字、日期在未来。
      await cat.load(
        force: true,
        liveTables: (name) => switch (name) {
          'FunctionOpen' => <String, Object?>{
              '78': foRow(activityId: 2099),
            },
          'Activity' => <String, Object?>{
              '2099': actRow(
                id: 2099,
                shelf: '2026/10/20-00:00:00',
                under: '2026/11/30-23:59:59',
              ),
            },
          _ => null,
        },
      );
      expect(cat.activityIdForFunctionOpen('game45'), 2099);
      expect(cat.getActivity(2099)?.name, '活动2099');
      final r = check(
        cat,
        functionOpenName: 'game45',
        at: DateTime(2026, 10, 21, 12),
      );
      expect(r.unlocked, isTrue, reason: r.reason);
    });

    test('热表缺失 → 回退安装包内置表（当前真实配置能读出来）', () async {
      final cat = FunctionOpenCatalog();
      await cat.load(liveTables: (_) => null);
      expect(cat.loadFailed, isFalse);
      expect(cat.getActivity(2044), isNotNull);
      expect(cat.getFunctionOpen('game45'), isNotNull);
      expect(cat.activityIdForFunctionOpen('game45'), 2044);
    });

    test('重载后 revision +1（日常页据此重算）', () async {
      final cat = FunctionOpenCatalog();
      final before = cat.revision.value;
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({'2044': actRow()}),
      );
      expect(cat.revision.value, before + 1);
    });
  });

  group('加载容错', () {
    test('单行坏数据只跳过该行，其他行照用（不算整表失败）', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({
          'bad': {'id': '不是数字', 'name': '坏行'},
          '2044': actRow(),
          '2054': actRow(
            id: 2054,
            shelf: '2026/9/30-23:59:59',
            under: '2026/11/1-23:59:59',
          ),
        }),
      );
      expect(cat.loadFailed, isFalse);
      expect(cat.getActivity(2044), isNotNull);
      expect(cat.getActivity(2054), isNotNull);
      expect(check(cat, activityId: 2054).unlocked, isTrue);
    });

    test('functionopen 单行坏（缺 name）也只跳过该行', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({
          'bad': <String, Object?>{'id': 1},
          '78': foRow(),
        }),
        activityJson: jsonEncode({'2044': actRow()}),
      );
      expect(cat.loadFailed, isFalse);
      expect(cat.getFunctionOpen('game45'), isNotNull);
    });

    test('activity 整表 JSON 解不开 → fail-closed（活动配置加载失败）', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: 'not json',
      );
      expect(cat.loadFailed, isTrue);
      expect(cat.loadError, contains('activity'));
      final r = check(cat, functionOpenName: 'game45');
      expect(r.unlocked, isFalse);
      expect(r.reason, '活动配置加载失败');
      // 不查活动的调用（functionOpenName / activityId 都为空）不受影响。
      expect(check(cat).unlocked, isTrue);
    });

    test('functionopen 整表读不到 → 查功能时 fail-closed', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: null,
        activityJson: jsonEncode({'2044': actRow()}),
      );
      expect(cat.loadFailed, isTrue);
      expect(check(cat, functionOpenName: 'game45').reason, '活动配置加载失败');
    });

    test('整表失败后可以重试成功（失败不永久缓存）', () async {
      final cat = FunctionOpenCatalog();
      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: 'not json',
      );
      expect(cat.loadFailed, isTrue);

      await cat.loadFromJson(
        functionOpenJson: jsonEncode({'78': foRow()}),
        activityJson: jsonEncode({'2044': actRow()}),
      );
      expect(cat.loadFailed, isFalse);
      expect(check(cat, functionOpenName: 'game45').reason, '活动已结束');
    });
  });
}
