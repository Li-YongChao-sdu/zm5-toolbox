import 'task.dart';

/// 联盟捐献。
///
/// 对齐官方 `UnionProxy.devote` → `scene.leagueHandler.leagueDevote`，
/// body = `{devoteId}`（`UnionDevoteView.environment`：`{"devoteId": vo.id}`）。
///
/// 只捐**灵魂档**（id 1，消耗灵魂 1000）：点券档会花点券，用户 2026-11-11
/// 拍板直接去掉，任务因此不再有配置界面。
///
/// `leaveLeague` / `kickoutLeague` 是危险操作，永远不进任务清单。
const List<String> _routes = <String>[
  'scene.leagueHandler.leagueDevote',
];

class UnionDevoteTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'union_devote',
        title: '联盟贡献',
        description: '',
        group: '每日',
        sub: '社交',
        routes: _routes,
        // 只捐献（消耗灵魂），不发背包道具。
        bagRewards: BagRewards.none(),
        functionOpenName: 'union',
        statusCopy: TaskStatusCopy(
          // 可执行/已完成的后缀由详情规则给（`本周已捐 N 次`）；这里只定性「不可执行」。
          blocked: '未加入联盟',
        ),
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    // 固定捐灵魂档（id 1）；旧配置里的点券档不再读取。
    for (final route in _routes) {
      await call(ctx, route, const <String, Object?>{'devoteId': 1});
    }
    // 文案带上「领到了什么」（捐献给的是联盟贡献，回包带不给看服务端，
    // 认不出就不说 —— `gainedSummary` 为 null 时不拼尾巴）。
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return ctx.failures.isEmpty
        ? TaskResult.ok('全部成功$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}
