# 机制 · 精英日常任务

> 2026-10-30 挖通并落地（日常页：福利 ▸ 日常福利 ▸「精英日常任务」）。
> 依据：`swf/decompiled/scripts/com/ywxgame/models/manager/TaskManager.as`、
> `modules/task/view/TaskContentMediator.as`、`modules/task/model/TaskProxy.as`、
> `controllers/ServerPushMessageCmd.as`。

## 是什么

任务面板「日常」tab 里的「精英××」系列：**接一条 → 打通它指定的那张精英关 → 回来领奖**。

| 事实 | 数值 / 依据 |
|---|---|
| 条数 | **77 条**（`TaskType` 3001..3077），**只认 `label == 2`** |
| 绑定关卡 | 每条的 `perDungeonId` 固定一张精英关（3001→30040 护城弱水 … 3077→30800 七星殿） |
| 完成条件 | `targetNum = 1` —— 该关**通关一次**即可 |
| 每天可接 | `VIP[vipLevel].dailyTaskAccNum` − `everyDaySetting.dailyQuestCnt`（VIP0=3 / VIP1~2=4 / VIP3+=5） |
| 精英关次数 | `Dungeon.dailyCountMax = 2`（77 张全是 2），与「刷图」共用 |
| 重置 | `resetType = 1`（每日 0 点），`isReset/isRepeat = 0` |

⚠️ **不能按 `taskClass == 2` 抓**：另有 6 行 `taskClass==2 / label==4` 属于别的玩法。
官方 `extractTask(day, 2)` 比的是 `label`，我们同样只认 `label`。

## 路由

| 动作 | 路由 | body |
|---|---|---|
| 接取 | `scene.questHandler.acceptQuest` | `{qId}` |
| 领取 | `scene.questHandler.commitQuest` | `{qId}` |

通关那一步**不发包**（我们不打图）：靠刷图任务或手动打通，服务端推 `onQuestFinish`
（`ServerPushMessageCmd.as:211-229`），存档镜像里 `info.quest[qId].status` 变 2 → 可领。

## 存档状态

`info.quest[qId].status`

| 值 | 含义 | 我们做什么 |
|---|---|---|
| 0 / 无记录 | 未接取（放弃后也回到 0） | 够条件就接 |
| 1 | 已接、未完成 | 等通关（不打包） |
| 2 | 完成、可领 | `commitQuest` 领掉 |
| 3 | 已领 | 跳过 |

「今天已领几条」按 status==3 数，并以 `dailyQuestCnt` 封顶（防止跨天残留把数字撑大）。

## 能接哪些（客户端本地算，不读服务器）

照 `TaskManager.extractTask`（`:350-407`）+ `perDungeonDo`（`:409-418`）：

1. `status` 是 0 / 无记录（已接、可领、已领都不再接）；
2. 角色等级 `>= level`；
3. 前置任务 `preTaskId == -1` 或**已领**（`status == 3`）；
4. `perDungeonId` 那张精英关**通关过**（`passNum > 0`）；
5. 活动窗内（`activityId = -1` 是「常开」哨兵，`Activity` 表里没有这一行 → 按常开）；

再加一条**我们自己的取舍**：这张关**今天还有剩余次数**才接（剩余 0 的接了当天也完不成，
只会白占一个名额）。剩余次数认不出时不拦。

**接哪几条由用户勾选**（2026-10-30 拍板，替换掉早期的「按关号从高到低自动补满」）：

* 配置界面**只列上面这 5 条都满足、且本关今天还有次数的**（未解锁 / 次数用尽 / 已接 / 已领
  **一条都不显示**）；
* **一列、不排优先级**，勾哪条接哪条；执行时按任务 id **降序**（= 界面展示顺序，
  关号从高到低 —— 奖励随关号变大，与 1.70.0 的原始取舍一致）；
* **行内只有一个关卡名**（单行、复选框与文字同行）：括号里的关卡名（名字本来就重复）、
  奖励串、「本关剩 N 次」、「精英」前缀全部去掉 —— 列表本来就只列今天还剩次数的，
  "剩几次"是废话；清单里全是精英任务，"精英"两字没区分度
  （2026-10-30 用户口径，三次收紧）；弹窗宽度因此收到 **340~400**（`param_dialog.dart`
  的 `narrowCustom`），标题下那行说明也去掉了（`TaskInfo.description` 为空）；
  列表按内容高度自适应，条目少时不留空底；
* **今日名额勾满即禁止继续勾**（其余行置灰）—— 不让人配出一个必然接不完的清单；
* 空清单 = 一条都不接，只领已完成待领的；
* 打开配置时会把「已经接不了的旧条目」静默剔除（隔天 / 次数耗尽 / 已接过）。

## 本任务的做法（只接 + 领，不打图）

`run()` 两步，顺序固定：

1. **先领**：`status == 2` 的**全部**领掉（领奖不看清单 —— 漏领才是亏）；
2. **再按清单接**：勾选的 id 降序逐个接，**名额用完即停**；清单里已经接不了的跳过并记日志
   （不报失败）；清单外的**一律不接**（不再自动补满）。

之后挂后台等通关推送。

**名额记账**：`acceptQuest` 回包若带 `everyDaySetting.dailyQuestCnt`，镜像自动并回来；
**没带**就在本地 +1（官方 `TaskProxy.acceptBack` → `updateDayNum` 的镜像版，
`SaveState.addDailyQuestCnt`）。不补这一下，同一天第二趟会按旧名额继续接 → 服务端拒包。

## 六面

| 面 | 内容 |
|---|---|
| 🟢 可执行 | 后缀「可领 N 条」/「可接 N 条」/「可领 N · 可接 M」 |
| 🟡 待完成 | 「待通关 N 条」（接了还没打）/「精英次数已用尽」（条件够的关今天都打完了） |
| 🔵 已完成 | 可领的都领了、进行中的今天也打不动、名额也用不上 |
| 🔴 不可执行 | 「今日没有可接的精英任务」（一张精英关都没通关 / 缺任务配置） |
| ⓘ 详情 | **不做**（2026-11-09 用户要求删除；接取清单在配置弹窗里，芯片后缀已够说清） |
| 日志 | `领取 精英护城弱水：妖丹×2`、`接取 精英玉英宫（剩 1 个名额）`、`跳过 3005：已经接过了，等通关`、收尾 `领取 2 条 · 新接 1 条` |

**状态芯片不读方案配置**：右侧任务库是 `taskCatalog` 上下文（`ui/widgets/daily/content.dart:174`），
`stepParams` 恒空 —— 所以四态、详情一律只吃存档与配置表。清单只影响 `run()` 接谁、
`isFinished` 还等不等（后者按步骤传 params，合法）。

## 后台

- `background: waitClaim`（「后台等候领取」）；
- `isFinished`：还有可领 / 进行中的关今天还能打 / 还能接 → `false`；到底了 → `true`；认不出 → `null`；
- 触发声明**不排时刻**：`nextAt` 恒为 null，只等 `存档变化 / 任务结算 / 登录 / 回前台` 信号
  → 条目停在「等待条件」，通关推送一到就自动领。

## 未实测（不谎报）

- **`acceptQuest` 没在真服验证过**：官方客户端与第三方参考脚本都这么发，但我们自己没跑过。
  服务端若拒，任务**报失败并带原因**（`ctx.summarize()`），不会静默假装成功。
- **领取依赖通关推送**：万一服务端没推 `onQuestFinish`，这一趟只会报「待通关」，
  下次信号到了再领 —— 不会明知没就绪还硬发领取。

## 实现落点

- 纯逻辑：`app/lib/domain/elite_daily.dart`（配置解析 / 候选筛选 / 快照 / 清单解析；
  UI 不许 import 具体任务 —— 架构断言 A7，所以落 domain）；
- 任务与判定：`app/lib/tasks/elite_daily_quest.dart`
  （`EliteDailyQuestTask`、`eliteDailyState`、`eliteDailyFinished`、`EliteDailyQuestTrigger`）；
- 配置界面：`app/lib/ui/widgets/elite_daily/editor.dart`（`editor: 'eliteDaily'`，
  勾选列表 + 名额封顶；后台开关走框架 `autoContinue`，不在正文里另画）；
- 四态（不做详情）：`app/lib/tasks/service/rules/elite_daily_quest.dart`（`EliteDailyRule`）；
- 注册：`tasks/registry.dart`、`tasks/service/daily_registry.dart`、`tasks/trigger_registry.dart`；
- 名额本地记账：`services/save_state/core.dart` 的 `addDailyQuestCnt`
  ← `TaskContext.onDailyQuestAccepted`（`engine/pipeline.dart` / `services/run_service.dart`）。
