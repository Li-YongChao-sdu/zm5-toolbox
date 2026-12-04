import '../../daily_task.dart';
import '../gate.dart';

/// 洗练类规则共用的状态四元组。
///
/// [known] = 状态读到了没有（false 时 `check` / `inlineDetail` 一律返回 null，
/// 不拿「读不到」冒充「可执行」或「已完成」）；[completed] = 今天是否已经做完；
/// [blocked] = 不可执行的原因；[inline] = 芯片后缀那句有信息量的话。
typedef RuleStatus = ({bool known, bool completed, String? blocked, String? inline});

/// 一次判定内只算一遍状态的规则基类。
///
/// 引擎对同一个任务的一次判定会依次问 [isCompleted] / [check] / [inlineDetail]
/// （有的规则还会被 `pending` / `nextCheckAt` 间接再问一遍），每次都重算存档和配置
/// 显然是白做。这里把 [statusOf] 的结果按「同一个 ctx + 同一个 task」记下来，
/// 后续调用直接取缓存 —— 一次判定只算一遍。
///
/// **缓存的键与失效条件**：用 `identical` 比 [DailyContext] 和 [DailyTaskInfo]
/// 的实例身份。`DailyContext` 每次判定新建、任务对象来自注册表常量，实例身份稳定；
/// 任一换掉就重算。**前提约定：ctx / task 在一次判定内不会被原地修改** ——
/// 若调用方在两次调用之间改了 ctx 里的可变字段，缓存会旧（本项目没有这种用法）。
abstract class MemoStatusRule extends ExecutabilityRule {
  DailyContext? _memoCtx;
  DailyTaskInfo? _memoTask;
  RuleStatus? _memoStatus;

  /// 子类实现：算一次状态（规则原本的判定逻辑搬到这里）。
  RuleStatus statusOf(DailyContext ctx, DailyTaskInfo task);

  /// **一次求值**（2026-11-06 收口）：四元组 → [GateOutcome]。
  ///
  /// `known == false` 以前让 `check` 返回 null（**判不了当放行**，界面显示可执行）；
  /// 现在映射成 [Verdict.unknown] → 红色「数据未就绪」（用户 2026-11-06 拍板）。
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final s = status(ctx, task);
    if (!s.known) return GateOutcome.unknown('配置数据未就绪');
    if (s.blocked != null && s.blocked!.isNotEmpty) {
      return GateOutcome.block(s.blocked!);
    }
    if (s.completed) return GateOutcome.done(suffix: s.inline);
    return GateOutcome.pass(suffix: s.inline);
  }

  /// 同一个 ctx + 同一个 task 只算一次；换 ctx 或换 task 重新算。
  RuleStatus status(DailyContext ctx, DailyTaskInfo task) {
    final cached = _memoStatus;
    if (cached != null &&
        identical(_memoCtx, ctx) &&
        identical(_memoTask, task)) {
      return cached;
    }
    final s = statusOf(ctx, task);
    _memoCtx = ctx;
    _memoTask = task;
    _memoStatus = s;
    return s;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = status(ctx, task);
    return s.known && s.completed;
  }

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final s = status(ctx, task);
    return s.known ? s.blocked : null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = status(ctx, task);
    if (!s.known) return null;
    return s.inline;
  }
}
