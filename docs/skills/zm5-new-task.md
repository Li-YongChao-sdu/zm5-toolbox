# zm5-new-task

> **用途**：新增一个日常任务的脚手架（一个 Dart 文件 + 一行注册）。要新增 / 移植 / 实现一个日常、任务或奖励时用。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-new-task/SKILL.md` 指向本文件）。

**加一个日常 = 一个文件 + 一行注册。** 引擎、UI、方案编辑器一行都不改（DEV.md §3.1）。

## 步骤

1. **照现有任务新建文件**：参考 `lib/tasks/union_devote.dart` → 新建 `lib/tasks/<name>.dart`。
2. **改细处**：
   - `TaskInfo` 的 `type`（**稳定 key，会进方案和 step_results，定了别改**）、`title`、`description`、
     `category`（文案**面向用户**：不写操作步骤、不出现「官方 / 客户端」这类内部说法）；
   - `TaskInfo.statusCopy`：**必须表态**「可执行 / 已完成 / 不可执行」三种状态短语（简单任务传
     `TaskStatusCopy.plain`）—— 见下「铁律 · 六面提示与详情」；
   - `TaskInfo.bagRewards`：**必须声明**（`items` / `none` / `deferred`）—— 漏了运行期没有背包保护；
   - `info.routes`：**这个任务会用到的全部路由**（`dangerousStepsOf` 靠它判危险步骤）；
   - `run()`：按顺序发路由，收尾把 `ctx.gainedSummary` 拼进 `TaskResult`（说清领到了什么）。
3. **注册**：`lib/tasks/registry.dart` 的 `taskRegistry` 加一行 `'name': XxxTask.new,`
   （import 按字母序插）。
4. **要进后台自动执行再加两处**（可选的第二处是触发器）：
   - `TaskInfo.background` 选 `waitClaim`（候领）/ `cycle`（循环）—— 只决定界面字样；
   - **`TaskInfo.isFinished`**：一个**顶层函数**（`const TaskInfo` 里只能放顶层/静态函数 tearoff），
     回答「今天这个任务做完了吗」。这是后台**唯一**的停/续判据：`true` → 出队、
     `false` → 按 `nextCheckAt` 再来（给不出时刻就等信号）、`null` → 不表态（退回引擎「已完成」）。
     **必须纯**：只读 `DailyContext`（会话镜像 + 进度快照），一个包都不发；认不出 → `null`。
     漏写会被 `test/tasks/background_is_finished_test.dart` 判红。
   - 按 `tasks/trigger.dart` 的契约写 `TaskTrigger`（`nextAt` = 下次检查时间、`wakeOn` = 哪些信号叫醒它），
     在 `tasks/trigger_registry.dart` 加一行。**不登记也能跑**，只是退回旧行为（引擎聚合的 `nextCheckAt`
     + 任何信号都唤醒）。
   - 只有「状态必须问服务器才知道」的任务才写 `TaskProbe`，并声明 `readRoutes` 白名单；
     路由必须**先登记 [`DEVIATIONS.md`](../DEVIATIONS.md)**（红线②）。
   - **没有「每日最多几轮」的上限**：循环靠 `isFinished` 自己说停；说不完的那种（如灵宠采集）
     就一直循环，直到外部条件真的不具备。
   - **领取失败按回包判**（`ClaimTally` / `responseGaveReward`，见 `tasks/gain_log.dart`）：
     发奖路由 `code==200` 却一条奖励都没回 = 领取没生效 → `TaskResult.fail`，后台条目
     会暂停标红。**不要拿存档反推**（存档可能还没刷新）。签到类回包本来就没 `give`，别套这条。
   接口说明见 [`APP-ARCH.md`](../APP-ARCH.md) §23.1「任务触发 / 读取接口」。
5. **路由先查表**：路由必须在 `tools/routes/routes_prod.json` 里，
   查不到就先走 `zm5-route-sync`，**不许猜路由名**。
6. **写路由常量**：照现有任务的做法，把路由列表放**文件级 `const List<String> _xxxRoutes`**，
   同时供 `info.routes` 与 `run()` 循环使用（单一事实源，防止两处不一致）。
7. **自检**：
   ```
   . .\scripts\env.ps1           # 仓库根执行；随后 cwd = app\
   flutter analyze --no-pub
   flutter test test/tasks/registry_test.dart
   ```
   测试会自动校验：路由存在于基线、默认方案不命中危险路由。

## 铁律（写任务前必读）

- **六面必须设计，且先经用户同意**：规则与写法见 [`docs/TASK-FACES.md`](../TASK-FACES.md)
  与 `docs/STYLE.md` §1。先把这个任务的六面（四态芯片短语 + 后缀 + 详情要不要 / 放什么 + 日志怎么报 +
  问号提示写什么）整理成方案，**交给用户确认，同意后再实现**。落地：`TaskInfo.statusCopy` 写三段后缀
  （简单任务传 `TaskStatusCopy.plain`）、动态后缀/详情挂在 `lib/tasks/service/rules/` 下对应领域的规则里；
  `status_copy_test.dart` 守着（`_statusCopyFallback` 那份**冻结清单**不许再加）。
- **P1 不做重试**：`ctx.request` 只调一次，成败都写日志，然后继续。
  用 `call(ctx, route)` 或 `await ctx.request(...)`，**失败要记进 `ctx.failures`**，最后 `ctx.summarize()`。
- **Task 永不向上抛**：整个 `run()` 内部自己兜底（引擎也会兜一层，但别指望它）。
- **不做重试/跳过/中止**：某一步失败 ≠ 提前 return，照常把后面的路由发完。
- **花点券的路由**必须在 `guard.json` 的 `spendTicket` 里（走 `zm5-route-sync` 重新生成）。
- **禁止 import flutter**（任务层是纯 Dart，A1 架构测试会拦）。

## 现有任务

当前注册在 `lib/tasks/registry.dart`（联盟 / 师徒 / 成长 / 邮件 / 妖王卡 / 真灵 /
福利 / 商店 / 刷图 / 重阳节…，数量以该文件为准）。加新任务照上面的步骤即可，**不要手抄元数据到
`service/daily_registry.dart`** —— 那里只补「可执行性规则键名」（`_rules`）+ 极少数还未自带
`statusCopy` 的任务的兜底文案（`_statusCopyFallback`，**冻结清单**）。
