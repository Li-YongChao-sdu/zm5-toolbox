import '../core/util.dart';
import 'task.dart';

/// VIP 每日礼包（**每日的那个**，不牵扯"一次性升级礼包"）。
///
/// 官方依据：
/// * `modules/vip/VipMediator.btn_get` → `scene.giftHandler.getGift {"giftId"}`；
/// * 每日礼包 id = `VIP[vipLevel].giftBagId`（`GiftBag` 表里 `timeType==1` 的那批；
///   `vipGiftBagId` 是 `timeType==0` 的**一次性升级礼包**，本任务**不做**）；
/// * 领过与否 = `everyDaySetting.gift` 里有没有该 id（官方 `GiftBagManager.hasGiftById`
///   的每日那一份；key 就是 giftId）。
const String _route = 'scene.giftHandler.getGift';
const List<String> _routes = <String>[_route];

class VipDailyGiftTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'vip_daily_gift',
        title: 'VIP每日礼包',
        description: '',
        group: '每日',
        sub: '每日领取',
        routes: _routes,
        // 礼包内容在领取回包里。
        bagRewards: BagRewards.deferred(),
        statusCopy: TaskStatusCopy(
          // 可执行后缀（`VIPn 每日礼包`）由门槛规则给（vipGift）。
          done: '今日已领',
        ),
        params: <TaskParam>[],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final vipLevel = ctx.daily?.vipLevel ?? 0;
    if (vipLevel <= 0) return const TaskResult.ok('未开通 VIP');
    final id = vipDailyGiftId(ctx.tables?.call('VIP'), vipLevel);
    if (id == null) return TaskResult.fail('缺 VIP 配置表 / 该等级无每日礼包');
    if (vipGiftClaimed(ctx.daily?.everyDay, id,
        everyWeek: ctx.daily?.everyWeek)) {
      return const TaskResult.ok('今日已领');
    }
    await call(ctx, _route, <String, Object?>{'giftId': id});
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return ctx.failures.isEmpty
        ? TaskResult.ok('已领取 VIP$vipLevel 每日礼包$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 当前 VIP 等级的**每日**礼包 id（`VIP[level].giftBagId`）；无/非法 → null。
int? vipDailyGiftId(Object? vipTable, int vipLevel) {
  if (vipTable is! Map || vipLevel <= 0) return null;
  final row = vipTable['$vipLevel'] ?? vipTable[vipLevel];
  if (row is! Map) return null;
  final id = asInt(row['giftBagId'], orElse: -1);
  return id > 0 ? id : null;
}

/// 今日/本周是否已领该礼包。
///
/// 官方 `GiftBagManager.initData` 把 **日 / 周 / 顶层** 三处 `gift` 合并后再判；
/// 这里查 `everyDaySetting.gift` 与 `everyWeekSetting.gift` 两处（key = giftId）。
bool vipGiftClaimed(Object? everyDay, int giftId, {Object? everyWeek}) {
  bool has(Object? ed) {
    final g = ed is Map ? ed['gift'] : null;
    return g is Map && g.containsKey('$giftId');
  }

  return has(everyDay) || has(everyWeek);
}
