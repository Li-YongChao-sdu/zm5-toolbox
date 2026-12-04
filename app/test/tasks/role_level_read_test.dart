import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/function_open.dart';
import 'package:zm5/tasks/service/rules/generic.dart';
import 'package:zm5/tasks/task.dart';

/// 等级门槛读哪一份数据（2026-11-09 修）。
///
/// 以前 `FunctionUnlockRule` 只读 `ctx.slot.roleLevel`（登录探测记的**账号栏位元数据**），
/// 那玩意儿会过期：同日日志里同一账号 10:21 记成 `Lv.1`、10:49 又记成 `Lv.93`。
/// 拿它判「需 55 级」→ 九十多级的号被判「等级不足」，通天祝福 / 福禄寿全被跳过。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('effectiveRoleLevel：存档等级优先，栏位兜底，两处都没有 = 0', () {
    DailyContext ctx({int save = 0, int slot = 0}) => DailyContext(
      slot: SlotInfo(index: 0, roleLevel: slot),
      serverTime: DateTime(2026, 11, 9, 12),
      catalog: _RecordingCatalog(),
      questMap: const {},
      passedLevels: const {},
      monthCardData: null,
      liveness: 0,
      roleLevel: save,
    );

    expect(ctx(save: 93, slot: 1).effectiveRoleLevel, 93, reason: '存档优先');
    expect(ctx(save: 0, slot: 42).effectiveRoleLevel, 42, reason: '存档读不到才兜底');
    expect(ctx().effectiveRoleLevel, 0, reason: '都读不到 = 判不了');
  });

  test('FunctionUnlockRule 把「存档等级」传给功能解锁判定', () {
    final catalog = _RecordingCatalog();
    final task = DailyTaskInfo.fromTaskInfo(
      kStubTaskInfo,
      rules: const <String>['functionUnlock'],
    );
    final ctx = DailyContext(
      slot: SlotInfo(index: 0, roleLevel: 1), // 过期元数据
      serverTime: DateTime(2026, 11, 9, 12),
      catalog: catalog,
      questMap: const {},
      passedLevels: const {},
      monthCardData: null,
      liveness: 0,
      roleLevel: 93, // 存档里的真实等级
    );
    final reason = FunctionUnlockRule(catalog).check(ctx, task);
    expect(catalog.seenLevel, 93, reason: '不能拿栏位那个 1 去判');
    expect(reason, isNull);
  });
}

/// 只记下最后一次传入的等级（其余返回解锁）。
class _RecordingCatalog implements FunctionOpenCatalogBase {
  int? seenLevel;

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
  }) {
    seenLevel = roleLevel;
    return UnlockResult.unlocked();
  }

  @override
  ActivityEntry? getActivity(int activityId) => null;
}

/// 只要带 `functionOpenName`，规则才会去查解锁（其余字段与本测试无关）。
const TaskInfo kStubTaskInfo = TaskInfo(
  type: 'stub',
  title: 'stub',
  description: '',
  group: '操作',
  functionOpenName: 'teacherStudent',
);
