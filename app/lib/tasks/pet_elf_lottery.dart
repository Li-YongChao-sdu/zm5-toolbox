import '../core/util.dart';
import 'service/lottery_free.dart';
import 'task.dart';

/// 聚灵（**只抽每日免费次数，用尽即停**）。
///
/// 官方 `PELProxy.getReward` → `scene.petHandler.petElfLottery {id}`（池 id，
/// `PELLotteryMediator.as:49`）；免费判据 `PELLotteryView.updateNum`（`:108-113`）：
/// 免费额度 = `PetElfLottery[id].vipFreeNum[vipLevel]`，已用 =
/// `everyDaySetting.petElfLottery[id]`，剩余 = 额度 − 已用。
/// **不做道具聚灵**（`hasItem` 分支）。
const String _route = 'scene.petHandler.petElfLottery';
const List<String> _routes = <String>[_route];

class PetElfLotteryTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'pet_elf_lottery',
        title: '聚灵',
        description: '',
        group: '每日',
        sub: '每日玩法',
        routes: _routes,
        // 抽到什么由服务端定（单包原子）。
        bagRewards: BagRewards.deferred(),
        statusCopy: TaskStatusCopy(
          // 可执行后缀（`剩余免费 N 次`）由门槛规则给（lotteryFree）。
          blocked: '无免费次数',
        ),
        params: <TaskParam>[],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final table = ctx.tables?.call('PetElfLottery');
    if (table is! Map) return TaskResult.fail('缺 PetElfLottery 配置表');
    final vipLevel = ctx.daily?.vipLevel ?? 0;
    final used = ctx.daily?.everyDay['petElfLottery'];

    final draws = _freeDraws(
      table,
      vipLevel: vipLevel,
      usedOf: (id) => used is Map ? asInt(used['$id']) : 0,
    );
    if (draws.isEmpty) return const TaskResult.ok('无免费聚灵次数');
    var sent = 0;
    for (final id in draws) {
      if (ctx.aborted) break;
      final resp = await call(ctx, _route, <String, Object?>{'id': id});
      if (resp == null) break; // 异常（call 已记失败）→ 停手
      final err = serverError(resp);
      if (err != null) {
        // 服务端拒了（多半是免费已用尽）→ **立即停手**，不再按进档快照把剩下的
        // 当免费继续发（那会动到收费材料）。
        ctx.failures.add('$_route(id=$id) → $err');
        break;
      }
      sent++;
    }
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return ctx.failures.isEmpty
        ? TaskResult.ok('免费聚灵 $sent 次$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 要抽的池 id 序列（按池 id 升序，每个池重复 = 剩余免费次数）。
List<int> _freeDraws(
  Map<Object?, Object?> table, {
  required int vipLevel,
  required int Function(int id) usedOf,
}) {
  final rows = <Map<Object?, Object?>>[
    for (final v in table.values)
      if (v is Map) v.cast<Object?, Object?>(),
  ]..sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));

  final out = <int>[];
  for (final r in rows) {
    final id = asInt(r['id']);
    final remain = vipFreeAt(r['vipFreeNum'], vipLevel) - usedOf(id);
    for (var i = 0; i < remain; i++) {
      out.add(id);
    }
  }
  return out;
}
