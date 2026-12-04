/// 任务**触发声明**与**只读状态读取**的契约（2026-10-24）。
///
/// 背景：后台自动执行要回答两个问题 ——「这个任务什么时候该再看一眼」「现在到底能不能领」。
/// 以前这两件事都挤在可执行性规则里（`nextCheckAt`）和调度器里（信号一到就叫醒所有人）。
/// 这里把它们拆成任务自己声明的两个口子，**调度器只按 `taskType` 查注册表**，不写任何
/// 具体任务分支：
///
/// * [TaskTrigger]：下一次主动检查时间 + 哪些外部信号可能让任务变得可执行；
/// * [TaskProbe]：必须问服务器才知道状态时的**只读**读取。
///
/// **三条约定（任务侧）**
/// 1. 任务**不订阅事件、不创建 Timer、不直接发网络请求** —— 唤醒/执行一律由
///    `services/background_service.dart` 那一个调度器收口（DEV.md P4）；
/// 2. `nextAt` 与 `wakeOn` **都为空 = 只能手动触发**（后台不会替它排任何时间）；
/// 3. `probe` **只读**，不产生任务动作；回包统一走 `SaveState.applyResponse`，
///    面板数据由 `_applyPanel` 写进已有的 `PanelFacts`，**不另建临时状态仓库、
///    不得伪造存档**。新增读取路由必须先登记 `docs/DEVIATIONS.md`。
library;

import 'daily_task.dart';

/// 可能让任务「变得可执行」的外部信号。
///
/// 每个信号都有一个**唯一发出点**（P4：一条变化走一条路）：
///
/// | 信号 | 谁发 | 什么时候 |
/// |---|---|---|
/// | [taskSettled] | `RunService` 的 `onStepSettled` / `runFinish` | 某个任务步骤结算完 |
/// | [saveChanged] | 组合根订阅 `mirrorChanges` → `onSaveStateChanged` | 存档镜像变了（别人领了东西 / 进度同步了） |
/// | [activityChanged] | `GameInfoService.snapshot` 监听 | 线上配置表（活动开关）刷新 |
/// | [loginChanged] | `SessionRegistry.events` | 登录成功 / 断线 |
/// | [appResumed] | `main.dart` 的前后台切换 | 程序启动后回到前台（时间基准可能已跳） |
enum TriggerSignal {
  taskSettled,
  saveChanged,
  activityChanged,
  loginChanged,
  appResumed,
}

/// 任务的**触发声明**（可选：没登记 = 旧行为，任何信号都叫醒）。
abstract class TaskTrigger {
  const TaskTrigger();

  /// 下一次主动检查时间（**服务器时间**，由调度器换算成本机时刻）。
  ///
  /// `null` = 不按时间主动检查（只等 [wakeOn] 里的信号 / 手动触发）。
  /// 需要「轮询」的任务用 `serverTime + 间隔` 表达 —— 调度器到点叫醒它一次，
  /// 它自己读状态再决定下一次间隔；**任务自己不起 Timer**。
  DateTime? nextAt(DailyContext ctx);

  /// 这些信号可能让任务变成可执行（空集合 = 只认时间，不认信号）。
  Set<TriggerSignal> wakeOn(DailyContext ctx);
}

/// [TaskProbe] 的入参：给「只读读取」用的上下文 + 一条只读请求通道。
class ProbeContext {
  const ProbeContext({
    required this.daily,
    required this.accountId,
    required this.slot,
    required this.request,
  });

  /// 当前存档镜像推导出来的判定上下文（与可执行性规则同一份）。
  ///
  /// 注意：probe 跑完之后**判定要用新的上下文**（调度器会重建一次），这里给的是
  /// 读取之前的那一份，只用于「这次该不该读 / 怎么拼参数」。
  final DailyContext daily;

  final String accountId;
  final int slot;

  /// 走**同一个在线连接 + 同一套请求闸门**的只读请求；回包由调度器交给
  /// `SaveState.applyResponse` 单点消费，面板数据再由 `_applyPanel` 写入
  /// `PanelFacts`（与任务执行同一条通道，不另开读取路径）。
  final Future<Object?> Function(String route, [Object? body]) request;
}

/// [TaskProbe.read] 的结果。
class ProbeResult {
  const ProbeResult({this.nextAt});

  /// 读完之后的「下一次再看」时间（服务器时间）；`null` = 不排时间。
  final DateTime? nextAt;
}

/// 任务的**只读状态读取**（可选：没登记 = 判定只用存档镜像，不问服务器）。
///
/// 路由 / body / 解析全部封装在任务自己的实现里 —— 调度器只知道「按 `taskType`
/// 调一次 `read`」。能只用会话镜像判出来的任务**不要**登记 probe（红线②：不凭空
/// 多读服务端）。
abstract class TaskProbe {
  const TaskProbe();

  /// 这个 probe 允许发出的读取路由（白名单）。
  ///
  /// 调度器在发请求前逐条校验；不在集合里的路由**直接拒绝**，避免任务借 probe
  /// 绕过登记随便读服务端（红线②）。集合只放官方客户端本来就会发的读取路由。
  Set<String> get readRoutes;

  Future<ProbeResult> read(ProbeContext ctx);
}
