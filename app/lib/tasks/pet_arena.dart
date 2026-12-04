import 'arena.dart';
import 'task.dart';

/// **斗宠大会**（`FunctionOpen name=arenaPet` / `Challenge id=2`）与**报名**。
///
/// 与竞技场同构（同一套免费场次算法、同一套报名时段算法、**但场与场之间的间隔是
/// 各自的常量** `kPetArenaGap`（斗宠）/ `kArenaGap`（竞技场），不共用兜底值，
/// 见 `service/rate_limit.dart`），区别只有四处：
/// handler 走 `petArenaHandler`；`beginArenaBattle` **不帶参数**（body 空 `{}`，
/// `daily_auto.py:486-489`）；存档字段是 `petArenaSetting.week` / `applyForPetArenaTime`；
/// **多一道「有没有上阵斗宠」门槛** —— 判据是存档 `info.petTeam`（斗宠上阵阵容，
/// `ArenaLayoutMediator.as:29` 落盘）**不足 3 只**（`ArenaFreeRule.check` +
/// `archive.dart` 的 `petArenaLineupOf`）：不足 → 「不可执行 · 斗宠阵容不足 3 只」
/// （服务端真正开打要求正好 3 只，拒绝文案「请前往布阵界面上阵3只宠物」）。
/// 「24 级才可上阵」是**能不能上阵**的条件，不由我们判。
const String _routeInfo = 'scene.petArenaHandler.getArenaInfo';
const String _routeTarget = 'scene.petArenaHandler.getArenaUserData';
const String _routeBegin = 'scene.petArenaHandler.beginArenaBattle';
const String _routeEnd = 'scene.petArenaHandler.endArenaBattle';
const String _routeApply = 'scene.petArenaHandler.applyFor';

const List<String> kPetArenaBattleRoutes = <String>[
  _routeInfo,
  _routeTarget,
  _routeBegin,
  _routeEnd,
];
const List<String> kPetArenaApplyRoutes = <String>[_routeApply];

/// 斗宠大会（打）。
class PetArenaTask implements Task {
  @override
  TaskInfo get info {
    return TaskInfo(
      type: 'pet_arena',
      title: '斗宠大会',
      description: '打今日剩余免费场次，不花点券',
      group: '宠物',
      routes: kPetArenaBattleRoutes,
      functionOpenName: 'arenaPet',
      bagRewards: BagRewards.deferred(),
      // 四态：🔴「斗宠阵容不足 3 只」（斗宠阵容 `info.petTeam` 不足 3 只，
      // 见 `ArenaFreeRule.check`）压在下面两条之上（引擎里「不可执行」压「可执行」）。
      statusCopy: const TaskStatusCopy(done: '今日次数已用尽', blocked: '阵容不足 3 只'),
      // 「刷图次数」（默认 = 今日剩余免费场次）+ 进图时长 / 抖动（**每个方案各存一份**，
      // 默认值见 [kArenaFightSec]）；参数要读存档算默认值 → 走 `paramsFor`。
      params: const <TaskParam>[],
      paramsFor: (ctx) => arenaBattleParams(ctx, pet: true),
      // 同竞技场：统一配置对话框；`petArenaHandler.endArenaBattle` 只有
      // `{targetId, win}`，没有道具/法宝/Boss卡/战绩字段。
      dungeonConfigFor: (_) =>
          DungeonConfigSpec(midOf: (_) => 0, targetMids: (_) => const <int>[]),
    );
  }

  @override
  Future<TaskResult> run(TaskContext ctx) =>
      runArenaBattles(ctx, pet: true, label: '斗宠大会');
}

/// 斗宠大会报名。
class PetArenaApplyTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
    type: 'pet_arena_apply',
    title: '斗宠大会报名',
    description: '报名参加下一届斗宠大会（报名时段：周五 16:00 至周日 22:00）',
    group: '宠物',
    routes: kPetArenaApplyRoutes,
    // 等级门槛（`FunctionOpen` 行 `arenaPet`：36 级，与斗宠大会本体同一道门）。
    functionOpenName: 'arenaPet',
    bagRewards: BagRewards.none(),
    statusCopy: TaskStatusCopy(ready: '可报名', done: '已报名', blocked: '不在报名时段'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) =>
      runArenaApply(ctx, pet: true, label: '斗宠大会报名');
}
