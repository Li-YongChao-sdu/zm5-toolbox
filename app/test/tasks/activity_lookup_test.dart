import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/function_open.dart';
import 'package:zm5/tasks/dragon_treasure.dart';
import 'package:zm5/tasks/service/rules/activity_lookup.dart';
import 'package:zm5/tasks/service/rules/dragon_treasure.dart';
import 'package:zm5/tasks/service/rules/generic.dart';
import 'package:zm5/tasks/task.dart';

/// 活动返场时，任务里的旧 `activityId` 不能盖住 `FunctionOpen` 的当期 id。
void main() {
  final closed = ActivityEntry(
    id: 2044,
    name: '龙宫寻宝（旧一期）',
    shelfTime: '2026/9/22-23:59:59',
    underTime: '2026/10/18-23:59:59',
    weekDay: '0;1;2;3;4;5;6',
    posName: '0;0;game45',
  );
  final returned = ActivityEntry(
    id: 2099,
    name: '龙宫寻宝（返场）',
    shelfTime: '2026/10/20-00:00:00',
    underTime: '2026/11/30-23:59:59',
    weekDay: '0;1;2;3;4;5;6',
    posName: '0;0;game45',
  );

  DailyTaskInfo task({String? functionOpenName = 'game45'}) => DailyTaskInfo(
        type: 'dragon_treasure',
        title: '龙宫寻宝',
        description: '',
        group: '活动',
        routes: const <String>[],
        params: const <TaskParam>[],
        functionOpenName: functionOpenName,
        activityId: 2044, // 任务文件里写死的上一期
        executabilityRules: const <String>['functionUnlock', 'dragonTreasure'],
      );

  DailyContext ctx(FunctionOpenCatalogBase catalog) => DailyContext(
        slot: SlotInfo(index: 0, roleLevel: 100),
        serverTime: DateTime(2026, 10, 21, 12),
        catalog: catalog,
        questMap: const <int, dynamic>{},
        passedLevels: const <int, int>{},
        monthCardData: null,
        liveness: 0,
        bagCount: (id) => id == '$kDragonDiceItemId' ? 5 : null,
      );

  test('FunctionOpen 的当期 id 优先于任务里写死的旧 id', () {
    final catalog = _ReturnCatalog(closed: closed, current: returned);
    expect(currentActivity(catalog, task())?.id, 2099);
    expect(currentActivity(catalog, task(functionOpenName: null))?.id, 2044);
  });

  test('活动返场：ActivityOpenRule 用新一期活动判，不再报「活动已结束」', () {
    final catalog = _ReturnCatalog(closed: closed, current: returned);
    expect(ActivityOpenRule(catalog).check(ctx(catalog), task()), isNull);
  });

  test('活动返场：龙宫规则用新一期活动判，可执行', () {
    final catalog = _ReturnCatalog(closed: closed, current: returned);
    final rule = DragonTreasureRule();
    expect(rule.check(ctx(catalog), task()), isNull);
    expect(rule.isCompleted(ctx(catalog), task()), isFalse);
  });
}

/// 只认 `game45` 的假 catalog：旧 id 2044 已结束，当期 id 2099 开放。
class _ReturnCatalog
    implements FunctionOpenCatalogBase, FunctionOpenActivityLookup {
  _ReturnCatalog({required this.closed, required this.current});

  final ActivityEntry closed;
  final ActivityEntry current;

  @override
  int? activityIdForFunctionOpen(String functionOpenName) =>
      functionOpenName == 'game45' ? current.id : null;

  @override
  ActivityEntry? getActivity(int id) =>
      id == closed.id ? closed : (id == current.id ? current : null);

  @override
  Future<void> load() async {}

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) =>
      UnlockResult.unlocked();
}
