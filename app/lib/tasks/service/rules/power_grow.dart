import '../../../core/util.dart' show asInt;
import '../../../domain/title.dart';
import '../../daily_task.dart';
import '../equip_detail.dart' show titleWearDetailOf;
import '../gate.dart';

/// 称号门槛（2026-11-07 拆分为进阶 / 装备两条，按领域归位，
/// 本目录 `lib/tasks/service/rules/`）。
///
/// 两条都**只读存档**（四态不读任务配置，用户 2026-11-07 拍板）。

/// 称号进阶门槛：有满足下一档进阶条件的称号 → 可执行（N 个可进阶）；
/// 一个都没有 → 不可执行「当前没有可进阶称号」（可能全到顶，也可能条件未达成，
/// ⓘ 详情里逐个列可进阶称号）。
class TitleAdvanceGateRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final info = ctx.rawInfo;
    final tables = ctx.tables;
    if (info is! Map || tables == null) {
      return GateOutcome.unknown('未进档或配置表未加载');
    }
    final list = titleAdvanceableOf(
      info.cast<String, Object?>(),
      tables('TitleOpen'),
      vipLevel: ctx.vipLevel,
      // 数量走**唯一口径**（`Stock` + 这一步的消耗范围），不再自己数背包桶。
      bagCount: ctx.counterOf(task.spendScope),
    );
    if (list.isEmpty) {
      return GateOutcome.block('当前没有可进阶称号');
    }
    return GateOutcome.pass(suffix: '${list.length} 个可进阶').withDetail(
      () => TaskDetail(
        <DetailGroup>[
          DetailGroup(
            '可进阶称号',
            <DetailRow>[
              for (final t in list)
                DetailRow(t.name, '${t.currentStep}阶 → ${t.targetStep}阶'),
            ],
          ),
        ],
        summary: '当前 ${list.length} 个称号可进阶',
      ),
    );
  }
}

/// 称号装备门槛：有**已拥有但没穿在身上**的称号 → 可执行（N 个可装备）；
/// 都穿了 → 已完成；一个称号都没有 → 不可执行「还没有称号」。
class TitleWearGateRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    // ⓘ 详情只读 p1（用户拍板：详情不要任何 2p / 角色2 内容）；
    // 四态判定口径不变，p1/p2 穿戴统计仍用于「已拥有」判断。
    final detail = titleWearDetailOf(ctx, task);
    final info = ctx.rawInfo;
    final tables = ctx.tables;
    if (info is! Map || tables == null) {
      return GateOutcome.unknown('未进档或配置表未加载')
          .withOptionalDetail(detail);
    }
    final infoMap = info.cast<String, Object?>();

    // 穿戴中的称号（p1/p2）不在 bag.title，拥有判断要并入。
    final wornTitleIds = <int>{};
    for (final pk in ['p1', 'p2']) {
      final t = titleMapOf(
        titleMapOf(titleMapOf(infoMap[pk])['equipments'])['title'],
      );
      if (t['id'] != null) wornTitleIds.add(asInt(t['id']));
    }
    final options = titleSeriesOptions(
      tables('TitleOpen'),
      titleMapOf(titleMapOf(infoMap['bag'])['title']),
      wornTitleIds: wornTitleIds,
    );
    if (options.isEmpty) {
      // 表缺 / 表空 = **判不了**，别说成「还没有称号」（那是两句完全不同的话）。
      return GateOutcome.unknown('读不到称号配置').withOptionalDetail(detail);
    }

    // 「有没有称号」按**已拥有**判，不是按 `options` 非空判 ——
    // `titleSeriesOptions` 会把**未拥有**的系列也列进 options（step=0），
    // 于是 `options.isEmpty` 永远不成立：一个称号都没有的号会走到下面的
    // `wearable == 0` → `done(已穿戴)`，界面上就成了「已完成·已穿戴」，
    // 而详情里明明写着「未穿戴」（2026-11-09 用户截图）。
    final owned = ownedTitleRowKeysOf(infoMap);
    if (owned.isEmpty) {
      return GateOutcome.block('还没有称号').withOptionalDetail(detail);
    }

    final wornP1 = titleMapOf(
      titleMapOf(titleMapOf(infoMap['p1'])['equipments'])['title'],
    );
    final wornId = asInt(wornP1['id'], orElse: -1);
    final wearable = options
        .where((o) => o.owned && o.currentId != wornId)
        .length;
    if (wearable > 0) {
      return GateOutcome.pass(suffix: '$wearable 个可装备')
          .withOptionalDetail(detail);
    }
    return GateOutcome.done(suffix: '已穿戴').withOptionalDetail(detail);
  }
}
