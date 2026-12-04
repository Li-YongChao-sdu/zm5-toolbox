import '../core/util.dart';
import 'task.dart';

/// 通天祝福（官方 `NewPlayerBuffMediator.as:27-31`）。
///
/// 官方只发一包：`scene.giftHandler.getTongTianBuff`（空 body），服力端按
/// `CommonConfig.tongtianBuffGiftId`（= `Common.tongtianBuffGiftId`，实测 `501`）
/// 记一笔 `info.gift[id]`。领过之后 `Unify.as:797-803` 会把 `newPlayerBuff`
/// 从活动列表里隐藏，所以这是**一次性**奖励（与每日可领的「成长祝福」不是一回事）。
///
/// **已领判据**：官方 `GiftBagManager.initData` 把 `info.gift` /
/// `everyDaySetting.gift` / `everyWeekSetting.gift` 三处并起来，key 都是 giftId 字符串。
const String kTongtianBlessingRoute = 'scene.giftHandler.getTongTianBuff';
const List<String> _routes = <String>[kTongtianBlessingRoute];

class TongtianBlessingTask implements Task {
  const TongtianBlessingTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'tongtian_blessing',
    title: '通天祝福',
    description: '',
    group: '每日',
    sub: 'Buff祝福',
    functionOpenName: 'newPlayerBuff',
    routes: _routes,
    // 这是一条加 buff 的包，不发背包道具。
    bagRewards: BagRewards.none(),
    statusCopy: TaskStatusCopy(ready: '可领通天祝福', done: '已领取'),
    params: <TaskParam>[],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    // 官方按钮就是发空 body（`NewPlayerBuffMediator.as:27-31`）。
    final resp = await call(ctx, kTongtianBlessingRoute);
    if (serverError(resp) != null || ctx.aborted || ctx.stopped) {
      return TaskResult.fail(ctx.summarize());
    }
    return const TaskResult.ok('已领取通天祝福');
  }
}

/// 通天祝福的 giftId：`Common["1"].tongtianBuffGiftId`；缺表 / 读不到 → null（不猜）。
int? tongtianGiftId(Object? commonTable) {
  if (commonTable is! Map) return null;
  final row = commonTable['1'] ?? commonTable[1];
  if (row is! Map) return null;
  final id = asInt(row['tongtianBuffGiftId'], orElse: -1);
  return id > 0 ? id : null;
}

/// 通天祝福是否已领：`info.gift` / `everyDaySetting.gift` / `everyWeekSetting.gift`
/// 三处任一含该 giftId 字符串键（官方 `GiftBagManager.initData` 的口径）。
///
/// 注意 [DailyContext.gift] 放的就是 `info.gift` 那份 `{giftId: 时间}`，
/// 而 `everyDay/everyWeek` 是整块设置，里面还要再下一层 `gift`。
bool tongtianClaimed(DailyContext ctx, Object? Function(String)? tables) {
  final giftId = tongtianGiftId(tables?.call('Common'));
  if (giftId == null) return false;
  bool has(Object? bucket) {
    if (bucket is! Map) return false;
    return bucket.containsKey('$giftId') || bucket.containsKey(giftId);
  }

  return has(ctx.gift) ||
      has(ctx.everyDay['gift']) ||
      has(ctx.everyWeek['gift']);
}
