import 'package:zm5/domain/function_open.dart';

/// 执行链测试只验证目标与次数；功能解锁由独立规则测试覆盖。
class PresetTestCatalog implements FunctionOpenCatalogBase {
  @override
  Future<void> load() async {}

  @override
  ActivityEntry? getActivity(int activityId) => null;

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
  }) => UnlockResult.unlocked();
}
