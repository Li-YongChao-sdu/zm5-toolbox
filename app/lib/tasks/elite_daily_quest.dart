/// 精英日常任务（任务面板 → 日常 tab 的「精英××」系列）。
///
/// **官方机制**（`swf/decompiled/scripts/com/ywxgame/models/manager/TaskManager.as`）：
/// * 配置在 `TaskType` 里 **`label == 2`** 的 77 条（3001..3077，每条一行）；
///   注意**不能按 `taskClass` 过滤**：另有 6 行 `taskClass==2 / label==4` 是别的玩法；
/// * 每条固定绑一张精英关（`perDungeonId`：30040 护城弱水 … 30800 七星殿），
///   `targetNum=1` —— **通关一次**就算完成；
/// * 每天能接几条 = `VIP[vipLevel].dailyTaskAccNum` − `everyDaySetting.dailyQuestCnt`
///   （`TaskManager.as:1396-1408`；VIP0=3 / VIP1~2=4 / VIP3+=5）；
/// * 三条路由：接取 `acceptQuest {qId}` → 打通那张关 → 领取 `commitQuest {qId}`
///   （`TaskContentMediator.as:42-85`、`TaskProxy.as:64-96`）；
/// * 「能接哪些」是**客户端按配置算的**（`TaskManager.extractTask`，`:350-407`）。
///
/// **本任务只做「接 + 领」**：不模拟战斗、不占副本次数（精英关每天 2 次留给
/// 刷图或手动）。接哪几条**由用户在配置界面勾选**（用户 2026-10-30 拍板：
/// 不排优先级、只显示现在真能接的、名额勾满即禁止继续勾）。
///
/// 纯逻辑（配置解析 / 候选筛选 / 快照）在 `domain/elite_daily.dart`，本文件
/// 只做「路由 + 任务外壳 + `DailyContext` 适配」。
library;

import '../domain/elite_daily.dart';
import 'gain_log.dart';
import 'task.dart';
import 'trigger.dart';

export '../domain/elite_daily.dart';

class EliteDailyQuestTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
    type: 'elite_daily_quest',
    title: '精英日常任务',
    // 不给副标题：弹窗正文就是清单本身，标题下面再压一句说明只是占地方
    // （2026-10-30 用户口径）。清单的规则放在 `hint` 里，鼠标悬停可看。
    description: '',
    group: '每日',
    sub: '任务',
    routes: _routes,
    // 奖励是任务配置里的 `Reward`（领取回包给），运行期由引擎按回包兜底。
    bagRewards: BagRewards.deferred(),
    statusCopy: TaskStatusCopy(ready: '可领', done: '今日已领', blocked: '没有可接的任务'),
    background: TaskBackgroundMode.waitClaim,
    params: <TaskParam>[
      TaskParam(
        key: kEliteConfigKey,
        label: '接取清单',
        shortLabel: '清单',
        kind: TaskParamKind.custom,
        // 专用编辑器（`ui/widgets/elite_daily/editor.dart`）：只列**现在真能接**的，
        // 名额勾满即禁止继续勾。
        editor: 'eliteDaily',
        // 空清单 = 一条都不接（只领已完成待领的）。
        def: <String, Object?>{'ids': <int>[]},
        wide: true,
        hint: '勾哪几条就接哪几条；没勾就只领不接',
      ),
    ],
    summarize: _eliteSummary,
    isFinished: eliteDailyFinished,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('没有存档上下文，判不了精英任务');
    final state = eliteDailyState(daily);
    if (state == null) return const TaskResult.fail('缺 TaskType 配置表，判不了精英任务');
    ctx.quietGains = true;

    // ① **先领**：已完成（`status==2`）的逐条领掉。
    //    领奖不看清单 —— 领这件事没有代价，漏领才是亏；清单只管「接哪几条」。
    var claimed = 0;
    for (final q in state.claimable) {
      final resp = await call(ctx, kEliteCommitRoute, <String, Object?>{'qId': q.id});
      if (serverError(resp) != null) continue;
      claimed++;
      final got = gainsOfResponse(resp, itemName: ctx.itemName);
      ctx.log.info('task', '领取 ${q.name}${got == null ? '' : '：$got'}');
    }

    // ② **再按清单接**：顺序 = 任务 id 降序（也就是配置界面展示的顺序，关号从高到低），
    //    **没有优先级概念**（用户 2026-10-30：不需要排优先级），接满名额就停。
    //    清单里已经接不了的（隔天 / 本关次数耗尽）→ 跳过 + 记一行日志，不报失败。
    final picked = elitePickedIds(ctx.params);
    var accepted = 0;
    final quotaLeft0 = state.quotaLeft;
    var left = quotaLeft0 ?? 0;
    if (picked.isEmpty) {
      if (claimed == 0) ctx.log.info('task', '未勾选接取清单，本次只领，不接取');
    } else if (quotaLeft0 == null || quotaLeft0 <= 0) {
      ctx.log.info(
        'task',
        quotaLeft0 == null ? '名额认不出（缺 VIP 配置），本次不接取' : '今日名额已用完，本次不接取',
      );
    } else {
      final byId = <int, EliteQuestConfig>{
        for (final q in state.acceptable) q.id: q,
      };
      for (final id in picked) {
        if (left <= 0) break;
        final q = byId[id];
        if (q == null) {
          ctx.log.info(
            'task',
            '跳过 $id：${eliteQuestSkipReason(eliteQuestStatus(daily.questMap, id))}',
          );
          continue;
        }
        final resp = await call(ctx, kEliteAcceptRoute, <String, Object?>{'qId': id});
        // 服务端拒了（名额记错 / 条件刚变）→ 这一趟不再接，按失败报，别硬灌。
        if (serverError(resp) != null) break;
        accepted++;
        left--;
        // 回包没带 `dailyQuestCnt` 时本地 +1（官方 `TaskProxy.updateDayNum` 的镜像版）：
        // 不然同一天第二趟还会按旧名额继续接，服务端拒包 → 标红。
        if (!_respCarriesDailyQuestCnt(resp)) ctx.onDailyQuestAccepted?.call();
        ctx.log.info(
          'task',
          '接取 ${q.name}（${eliteDungeonName(ctx.tables, q.dungeonId) ?? q.dungeonId}，'
          '剩 $left 个名额）',
        );
      }
    }

    final heads = <String>[
      if (claimed > 0) '领取 $claimed 条',
      if (accepted > 0) '新接 $accepted 条',
    ];
    if (heads.isEmpty) {
      final reason = state.claimable.isEmpty && state.ongoing.isNotEmpty
          ? '没有可领的（${state.ongoing.length} 条待通关）'
          : '没有可领可接的精英任务';
      return ctx.failures.isEmpty
          ? TaskResult.ok(reason)
          : TaskResult.fail(ctx.summarize());
    }
    final head = heads.join(' · ');
    return ctx.failures.isEmpty
        ? TaskResult.ok(head)
        : TaskResult.fail('${ctx.summarize()} · $head');
  }
}

/// 接取任务（官方 `TaskProxy.accept`）。
const String kEliteAcceptRoute = 'scene.questHandler.acceptQuest';

/// 领奖（官方 `TaskProxy.commit`）——与活跃度任务奖励同一条路由。
const String kEliteCommitRoute = 'scene.questHandler.commitQuest';

const List<String> _routes = <String>[kEliteAcceptRoute, kEliteCommitRoute];

/// 方案摘要 chip：勾了几条（空清单 → 「不接取」）。
String _eliteSummary(Map<String, Object?> params) {
  final ids = elitePickedIds(params);
  return ids.isEmpty ? '不接取' : '${ids.length} 条';
}

/// 回包是否带了 `everyDaySetting.dailyQuestCnt`（带了说明服务端已把新名额下发，
/// 镜像是最新的，本地再加就重复计数）。
bool _respCarriesDailyQuestCnt(Object? resp) {
  if (resp is! Map) return false;
  final ed = resp['everyDaySetting'];
  return ed is Map && ed.containsKey('dailyQuestCnt');
}

/// [eliteDailySnapshot] 的 `DailyContext` 适配（任务层与 UI 共用同一份纯函数）。
EliteDailyState? eliteDailyState(DailyContext ctx) => eliteDailySnapshot(
  tables: ctx.tables,
  questMap: ctx.questMap,
  passedLevels: ctx.passedLevels,
  dungeonDaily: ctx.dungeonDaily,
  roleLevel: ctx.roleLevel,
  vipLevel: ctx.vipLevel,
  everyDay: ctx.everyDay,
);

/// 后台续跑判据（`TaskInfo.isFinished`）：今天还有活 → false，到底了 → true，
/// 认不出 → null。**纯函数**，只读镜像，一个包都不发。
///
/// 这里**唯一允许读配置**的地方 —— 它是按步骤传入 params 的（后台要按「你勾了
/// 哪几条」决定还等不等），而状态芯片那侧永远不读配置。
///
/// 之所以「接了没打」也要挂着（false）：通关靠外部（刷图/手动），服务端会推
/// `onQuestFinish` 把状态变 2；挂着才能在那一下立刻领掉，不必等下一次定时。
bool? eliteDailyFinished(DailyContext ctx, Map<String, Object?> params) {
  final s = eliteDailyState(ctx);
  if (s == null) return null;
  // 有可领的 → 还有活（领不看清单）。
  if (s.claimable.isNotEmpty) return false;
  // 已接的：这张关今天还有次数 → 打通就能领，值得挂着等。
  if (s.ongoing.any((q) => (s.remainOf(q.dungeonId) ?? 1) > 0)) return false;
  // 清单里还有能接的 → 还有活。
  final picked = elitePickedIds(params).toSet();
  if (picked.isEmpty) return true;
  final openNow = s.acceptable.where((q) => picked.contains(q.id)).length;
  if (openNow == 0) return true;
  final left = s.quotaLeft;
  if (left == null) return null; // 名额认不出，但确实还有候选 → 不判完成
  return left <= 0;
}

/// 触发声明：**不排固定时刻**，只等信号。
///
/// 进度是外部推的（刷图/手动打通精英关 → 服务端推 `onQuestFinish` → 存档镜像变化），
/// 所以「有活就是现在，没活就等」：`nextAt` 恒为 null，`isFinished` 说没做完 →
/// 后台条目停在「等待条件」，任意一次存档变化 / 登录 / 回前台都会再看一眼。
class EliteDailyQuestTrigger implements TaskTrigger {
  const EliteDailyQuestTrigger();

  @override
  DateTime? nextAt(DailyContext ctx) => null;

  @override
  Set<TriggerSignal> wakeOn(DailyContext ctx) => const <TriggerSignal>{
    TriggerSignal.taskSettled,
    TriggerSignal.saveChanged,
    TriggerSignal.loginChanged,
    TriggerSignal.appResumed,
  };
}
