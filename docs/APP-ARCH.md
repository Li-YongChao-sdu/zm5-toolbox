原 `DEV.md` §20–§24（2026-10-16 迁出）：外观/交互、任务参数 UI、全局工作区、三层模型、本地数据目录。

## 20. 外观与交互（UI）

- **双主题**：浅 / 深两套，由 `ui/tokens.dart` 的 token + `ui/theme.dart` 的
  `buildLightTheme()` / `buildDarkTheme()` 生成；`buildTheme()` 默认深色（兼容旧调用）。
- **主题模式**：`SettingsRepo.themeMode`（`system` / `light` / `dark`，默认跟随系统）→
  `themeModeProvider` → `MaterialApp.themeMode`；设置页「外观」组可切。
- **Windows 标题栏跟随应用主题**：runner 内 `MethodChannel("zm5/window")`
  → `Win32Window::SetTitleBarMode`（`DWMWA_USE_IMMERSIVE_DARK_MODE`，Win10 1809+）。
  Dart 收口在 `platform/window_chrome.dart`（A3）；非 Windows / 原生未实现 = no-op。
  **只做明暗**（immersive dark），不改标题栏颜色。
- **日志面板**：`ui/widgets/log_panel.dart` 三态 —— 收起（26 高细条）/ 可拖拽调高 / 全屏；
  **停靠在内容区底部**（用户 2026-10-30）：页面在上、日志在下，各占一块、谁也不盖谁
  （**不是浮层**，没有 Stack / Positioned / 阴影）。停靠条挂在**内容列**里，左边界 =
  导航栏右边（72 + 1 分隔线）、右边界 = 窗口右边、下边界 = 状态栏上沿
  （`kStatusBarHeight`）—— 以前它是 body 的一行、横跨整个宽度，连左侧那列顶级 tab
  的位置也一起吃掉了。高度上限 = `窗口高 − 状态栏 − 280`（保证页面不被挤没），
  且不超过落盘上限。`Ctrl+\`` 或顶栏按钮切换；状态落盘（`logOpen` / `logHeight` / `logFull`）。
  `LogView` 跟随主题（保留等宽控制台字体）。
- **响应式导航**：宽 ≥ 840 用**左侧带文字 rail**；窄屏用底部 `NavigationBar`
  （`ui/shell.dart` 的 `useNavRail` / `window_size.dart`）。八页：
  **账号 · 提醒 · 日常 · 批量 · 后台 · 背包 · 模板 · 设置**。
  窄屏底栏用 `alwaysShow`（8 个入口**文字常驻**，用户 2026-10-30：只给图标认不出来）；
  栏高与点击区域不变，411dp 下仍放得下。
  **底部只读状态栏**显示「账号 · 存档 · 在线」；**切换只在「账号」页做**。
- **紧凑控件**：原生 `DropdownButton` / `DropdownButtonFormField` 强制
  `itemHeight >= 48`（有断言），故下拉改用 `ui/widgets/zm5_dropdown.dart` 的
  `Zm5Select` / `Zm5SelectFormField`（基于 `PopupMenuButton`，行高 34、圆角、跟随主题）；
  全局 `VisualDensity(horizontal: -2, vertical: -1)` —— 横向更窄、纵向不夹手。
- **语义色**：`ui/tokens.dart` 的 `Zm5Colors`（`ThemeExtension`）随明暗各一套值
  （深色底用更亮的调，小字对比度 ≥ 4.5:1）；调用处 `context.zc.muted` 取用。
  背景 / 边框 / 文字走 `ColorScheme`。**注意**：`context.zc` 不能出现在 `const` 表达式里。
- **约束**：不引额外 UI 依赖。

---

## 21. 任务参数配置 UI

**信息架构（日常页）**：账号/存档来自「账号」页选择（§22）；日常页内 **左 = 方案**
（唯一持久清单）· **右 = 分类 tab**（临时态）。

**输入面 / 执行面分离**：

- **右栏**（分类 tab = 按任务 `category` 分组）只干两件事：**给左边添加任务**、**单步执行**。
  行上只有 `增加` / `运行`。**右侧所有配置都是临时的、不落盘**；只有 `增加` 才写进方案。
- **左栏方案**是唯一持久清单；步骤行内「参数配置」按钮改配置，**保存/取消** 写回该步骤。

**三种复杂度分流**：

| 任务 | 右栏 `增加` | 右栏 `运行` | 方案步骤「参数配置」 |
|---|---|---|---|
| 无配置项 | 直接加入 | 直接单跑 | 无该按钮 |
| 简单（标量） | 弹窗（加入方案） | 弹窗（本次运行，不落盘） | 弹窗（保存/取消） |
| 复杂（列表/多选） | 在其分类 tab 内配置 → 加入 | 同左 → 单跑 | 配置页（保存/取消） |

- 弹窗按用途取标题/按钮（`ParamDialogMode`：`add`→加入方案 / `run`→本次运行 / `edit`→参数·保存）。
- **无配置项不弹窗、也不显示「参数配置」按钮**（用户要求）。

**打图类任务的统一配置对话框（2026-10-18）**：

- 刷图、活动 boss、福禄寿、镇妖塔、藏宝洞、灵宠试炼共用 `showParamDialog` +
  `TaskParamForm`（`ui/widgets/param_form.dart`）；左右入口只差“确认后写到哪”。
- `TaskParam.visibleWhen` / `enabledWhen` / `disabledReason` / `consumableOptionsFor`
  **只按当前表单值**求值；同一任务换关卡、开关「挑战噩梦」时，字段、置灰、道具候选
  会当场重算，不再使用打开弹窗那一刻的 `ctx.stepParams`。
- 打图任务用 `DungeonConfigSpec`（`tasks/task.dart`）声明“选图键 / 当前 mid / 目标 mid /
  切图默认值”；`DungeonConfigDraft`（`ui/state/`）负责草稿、编辑记账与**只提交看得见的键**。
- 左栏刷图的「参数配置」只显示**关卡摘要 + 配置**，不再在对话框里放关卡表；
  换关卡在右栏刷图 tab 选。隐藏的 `mid` 仍原样写回步骤。

**方案步骤行**：`⠿ 序号 标题 [摘要 chip] ⚠ [⚙参数配置] [⊖移除]`

- **摘要 chip**（`默认` / `灵魂` / …）= 把参数渲染成一句短语，一眼可见配置（**必须保留**）。
- 行内**只有两个图标按钮**：`参数配置`（`Icons.tune`；无配置项的任务不显示）+ `移除`
  （`Icons.remove_circle_outline`，红色）；**不再有「⋮」菜单、不用文字按钮**。
- **排序靠左侧拖拽手柄**（`ReorderableDragStartListener`，且 `buildDefaultDragHandles: false`
  —— 关掉列表自带的桌面端「≡」trailing 把手，否则会压到「移除」上），不再有「上移/下移」菜单项。
- **不展示「路由说明」**（用户要求；`showRoutesDialog` 已删）。
- `移除`**不做二次确认**（可再加）；「清空日常」保留确认。
- 未登录 / 未选档时，「运行」禁用并提示。

**实现状态**：分类 tab + `增加/运行`（简单弹窗）+ 方案摘要 chip + 步骤行「参数配置/移除」+ 拖拽排序已落地（2026-10-11）；
复杂任务的「分类 tab 内配置页 + 列表行编辑」待出现第一个复杂任务时落地（不预先造抽象，P3）。

---

## 22. 全局工作区（当前在看哪个账号）

「进入档」是**重操作**（服务端换档 + 客户端整档重载，官方同构，§0.3）。

**两个概念分开、各归其位**（2026-10-18 收口）—— 这样「当前档」不再是全局单值，
切账号不会把它清掉，「切走再切回」天然不丢：

- **「看哪个账号」** = `bootstrap.dart` 的 `workspaceProvider`（**只存 `accountId`**，会话态、不落盘）。
  点账号只切这一件事，**不碰档**。
- **「该账号当前档」** = 这个账号**自己在会话里进入的档**（`SessionRegistry` 的 `SaveState.slot`，
  每账号一份、内存唯一）。`currentSlotProvider` 读它（`currentAccountProvider` + `SessionRegistry.enteredSlot`）；
  底部状态栏 / 日常页 / 提醒页等都从这两个 provider 读。
- **「去日常页配置」入口已删**（存档页 / 批量页）：它只为「不进入某档也能配方案」而存在，无实际用途。

- **底部只读状态栏**（`ui/widgets/workspace_status_bar.dart`）：一行显示
  `账号 · 档N · 在线`（未选档时显示 `未选档 —— 去「存档」点一个档进入`），
  **不含控件**，点击=去「账号」页。
  **账号/存档的切换只在「账号」页**（点账号=设为当前账号、点档=进入该档，档由会话镜像记着）。
- **状态**：见上 —— `workspaceProvider` 只存**看的哪个账号**；「当前档」来自会话镜像（每账号一份）。
- **登录 = 只上线，不弹选档**（`ui/workspace_actions.dart`）：点「登录」→ 上线长连接（P5）。
  若该账号设了**默认存档**（`Account.defaultSlot`）且该档占用 → 自动进入；否则**不选档**，
  提示去「存档」Tab 点一个档进入。
- **默认存档**：`账号`页「存档」Tab 每档一个 ☆（`设为默认存档（登录后自动进入）`），
  再点一次取消；落盘在 `Account.defaultSlot`（用户配置）。
- **选存档 = 进入该档**：**「存档」Tab 是账号页默认 Tab**（点档 = 进入并设为当前），
  **不用复选框**（`DataTable(showCheckboxColumn: false)`；行内用 `默认`/`当前` 徽章标明状态）。
  **未读到存档（全是「未探测」）时整页只给一句提示**（`未登录 —— 点左侧账号上的「登录」读取存档`），
  不铺一堆「未探测」行。背包页只读当前存档，**不带槽位切换**。
- **账号操作在列表项上**：左列每个账号项右侧是「登录/退出登录」「编辑」「删除」图标按钮；
  右列**只有 `存档 / 账号信息` 两个 Tab**（顶部那条「账号名 + 4399 账号」信息条已删 —— 左列项里已有）。
- **页面职责**：账号页 = 账号管理 + 登录（不再放背包）；**背包/资产 = 独立页**
  （`ui/pages/bag_page.dart`，作用于当前存档）；**日常页**只展示**当前存档**的方案
  （读全局当前存档，表头不再重复账号/档 —— 底部状态栏已有）；**「批量」页已改造成「一键」页**
  （见 §23，Job 驱动，天生跨账号跨档，不跟全局当前走）。
- **分组：已删除**（账号不再有分组；旧 `store.json` 的 `groups`/`account.group` 读取时忽略，下次写入即清）。

---

## 23. 三层模型：日常方案 / 一键方案 / 触发

把「做什么」「在哪跑」「怎么触发」拆成三个正交概念（`docs/` 拍板 2026-10-11）：

| 层 | 名字 | 回答 | 落点 |
|---|---|---|---|
| 配置 | **日常方案**（`SlotPlan`） | 做什么（一串步骤 + 参数） | 账号 ▸ 存档 ▸ 方案，**绑定存档** |
| 编排 | **一键方案**（`Job`，`domain/job.dart`） | 在哪跑（一组目标） | `store` 的 `jobs` 列表 |
| 触发 | **启动方式**（`Job.trigger` / `Plan.schedule`） | 何时启动 | `manual` / `schedule`；日常方案也可单独定时 |

- **日常方案绑定存档**：不同档可以有不同方案；日常页只读**当前存档**的方案。
- **一键方案 = 一组目标**：`targets: [{accountId, slot, planId}]`。一期的 `targets` 就是
  扁平一组；二期「跨账号联动」把它当"一组 actor"用，**结构不返工**。
- **一键页 = 左栏列表 + 只读视图 + 配置对话框**：左栏是**一键方案列表**（选哪份，替代原下拉框）；
  每项右侧三个图标按钮 **配置… / 重命名 / 删除**（原来在左栏底部与右栏表头）；右侧**只读**展示该 Job
  选了哪些 `账号 · 档 · 日常方案`（按账号·档分组）+「一键日常」运行；编辑走**「配置…」对话框**
  —— **扁平勾选已有方案**（两层：`账号·档 ▸ 方案`）。页面上不放树状勾选，**也不放统计数字**。
- **选择状态只在 Job 上**：不再挂在 `SlotPlan.checked`（该字段已删除）；勾选写回 Job（用户配置，落盘）。
- **执行进度（任务框点亮）**：`RunService` 订阅 `EngineEvents`（`planStart / stepStart /
  stepFinish / accountFinish`，事件带 账号/档/方案/第几步/标题/成败）喂进 `services/run_trace.dart`
  的 `RunTrace`（`ChangeNotifier`）。两个页面用 `ListenableBuilder` 监听它：
  - **日常**方案步骤行：右侧亮 `运行中 / 已完成 / 失败 / 跳过`；表头显示 `运行中 2/5 · 当前任务`；
    另有与右栏同源的「已完成」小片（任务本身已做完，跑前就知道）。
  - **一键**目标列表：**扁平到「任务」一层**（`账号·档` 分组头 + 每步一行，方案名做 chip），
    逐行点亮状态；分组头显示 `运行中 x/y` / `已完成 x/y` / `连接失败`。
  - 共用 `ui/widgets/step_status.dart`（`StepStatusIcon` / `stepStatusLabel` / `stepStatusColor`）。
  - **按方案保留「最近一次」结果**：`runStart` **不整体清空**，只有参与本次的方案被重置 ——
    在「一键」跑完后再去「日常」单跑一个方案，不会把其它账号/方案的结果抹掉（用户反馈缺陷）；
    跑完的条目带 `· X:XX` 标时间，便于与「本次」区分（`RunTrace.reset()` 仅在应用退出时用）。
- **执行语义**：`一键日常` = 跑该 Job 的全部目标；空清单方案不可选、不参与执行；
  **同账号串行、跨账号并发**（`RunService.Scheduler`），与真实客户端一致。
- **临时态原则不变**：执行面不产生持久副作用。

### 23.1 自动执行：一个调度模型（方案定时 + 任务候领/循环）（2026-10-25 合表）

**一句话：所有后台条目只回答一个问题 —— 「下次什么时候」。定时条目的答案来自你配的时间，
续跑条目的答案来自任务自己；有下次就排期，没下次就出队。**

- **一张表**：`BackgroundEntry`（`phase / nextAt / last* / message`）是唯一骨架，
  `ScheduleEntryState`（时间驱动）与 `TaskQueueItem`（任务驱动）都是它的子类；
  服务内部只有 `_entries` 一张表，「什么时候醒」只看 `nextAt`。
  对外仍按 `scheduleStates` / `queueItems` 两个视图暴露，页面与既有 API 不变。
- **两个出口**：「跑完去哪」只有两处 —— 定时 `nextScheduleFor(配置)`、续跑 `_nextRunAfter(任务)`。
- **停的条件**：只有任务自己说「今天做完了」（`TaskInfo.isFinished`）。**没有次数上限**
  （`repeatMaxPerDay` / `repeatEvery` 已删除）—— 循环的意义就是做那种没有上限的任务
  （灵宠采集采完还能再开：采多少轮由采集时长决定，不会自己结束）。

| 概念 | 落点 | 说明 |
|---|---|---|
| 方案定时 | `Plan.schedule`（日常方案）/ `Job.triggerConfig`（一键方案） | 到本机 `HH:mm` / `HH:mm:ss` 启动；直接执行始终可用 |
| 启动方式 | `Job.trigger=manual/schedule` | 旧的 `monitor` 读成 `manual`；任务继续不再挂在 Job 上 |
| 任务继续开关 | `PlanStep.autoContinue`（默认 `true`） | **只影响跑完后的后台继续**；关闭后首次执行照常 |
| 候领 / 循环 | `TaskBackgroundMode.waitClaim` / `.cycle` | **只影响界面字样**（队列标签、开关文案），不参与判定 |
| 停的条件 | `TaskInfo.isFinished`（纯函数，任务自报） | `true` = 今天做完了 → 出队；`false` = 接着来；`null` = 退回旧口径（引擎「已完成」） |
| 下一次时间 | `ExecutabilityRule.nextCheckAt` / `TaskTrigger.nextAt`（服务器时间） | 登记了触发声明就用它，否则用引擎聚合值；后台用差值换算成本机计时 |
| 去重 | 同一 `账号·档·方案` + 同一分钟 | 日常方案与一键方案同时触发只跑一次；不同分钟视为两次意图 |
| 触发调度 | `services/automation_scheduler.dart` | **一个 Timer 按最早到期时间唤醒**；外部信号立即补一次检查，30 秒仅作兜底 |
| 唯一执行入口 | `services/background_service.dart` | 单队列 + 单调度器；所有执行仍走 `RunService.runMany` |

- **方案定时**：日常方案表头的时钟图标、批量方案触发设置都可单独配置；不配 = 只手动运行。
  定时弹窗只有时间 / 星期，保存按钮叫「后台运行」；不再提供启停开关和危险步骤开关。
- **任务配置**：方案步骤、右侧加入、右侧运行、刷图共用同一个配置入口；字段和校验一致。
  方案配置用已保存的设定值；加入 / 直接运行用**当前启用的默认值模板**的初值——
  没启用自定义模板时就是系统内置的「稳如老狗模式」（见
  [mech/dungeon-run.md](mech/dungeon-run.md)「默认值的唯一出处」一节）。
  **默认值模板按「分类 + 每张图」各存一份**：刷图类关卡 key = 关卡 id、其它玩法 key = `'single'`；
  **模板是一份全量 JSON**：内置「稳如老狗模式」是随安装包发布的只读资产
  （`app/assets/templates/defaults_builtin.json`，由 `app/tool/gen_builtin_defaults.dart` 在**构建期**
  用当时的配置表离线生成，运行时**不做任何计算**）；用户模板落在数据目录
  `<数据目录>/templates/defaults/<名称>.json`（方案模板是另一个目录 `templates/plans/`），
  **一个模板一个文件、文件名就是模板名**（重名补 ` (2)`，改名会移动文件）。
  新建 = 复制那份资产；启用哪份就只从哪份读默认值，
  没有「模板没写 → 回落到任务现算值」那一层，也没有任何旧格式兼容 / 自动补齐。
  导出 = 把这些 JSON 文件拷出去（文件内容就是导出信封）。
  见 `tasks/defaults_catalog.dart`（分类目录 + 按关卡 schema）、
  `tasks/defaults_snapshot.dart`（离线快照构建，仅工具使用）、
  `services/template_service.dart`（`defaultsFor(category, levelKey)` / `putDefaultsLevel` /
  `createDefaultsTemplate`）与 `ui/widgets/templates/defaults_templates_pane.dart`
  （刷图类复用 `ui/widgets/dungeon_editor/`）。
  **右侧任务库的状态也按任务默认值判**（不读当前方案）；**左侧方案清单 / 方案编辑按这一步落盘的参数判**。
  `PlanStep.autoContinue` 只在支持候领/循环的任务上显示，开关按任务类型写「后台等候领取」/「后台循环领取」；
  没有可填参数时只显示这一行开关，不再铺空状态说明。
- **候领任务执行**：只要那颗 ▶ 按钮可点（状态 `可执行` 或 `待完成`），点「运行」就
  **先弹后台确认框**（里面只有「后台等候领取 / 后台循环领取」开关，默认打开）。
  不再按「此刻能不能领」决定弹不弹 —— 现在能领也未必领得完（周末在线后面还有档位
  要到时间、灵宠采集采完还能再开）。加入方案仍属于离线配置，始终走统一配置框。
- **加入即入队**：加入方案或把任务开关打开时，`BackgroundService.ensureQueueForStep`
  立即把这一步放进后台队列，后台页马上能看到；是否可领仍由下一次 tick 评估。
- **直接运行也要能入队**：`RunService` 会给直接运行生成临时的 `daily:账号:档` 方案 id；
  结算回调用 `direct` 标记，后台队列存空 `planId`。否则下一次 tick 会把它当成
  「找不到方案」的条目删掉，表现就是「能后台执行，但后台页看不到」。
- **统一触发**：`AutomationScheduler` 只保留一个 Timer，按方案定时 / 队列 `nextAt`
  的最早时间唤醒；任务结算、存档镜像变化、登录、活动配置刷新、整次执行结束都会
  立即补一次检查。30 秒 fallback 只兜底休眠、改系统时间和漏信号，不靠它做准点执行。
- **等待条件**：候领/循环遇到前置任务未完成、活动进度未同步等暂时阻塞时进入
  `waitingCondition`，**不再标成 `paused`**（paused 会被后续 tick 永久跳过）。
  前置任务结算、存档变化或活动配置刷新后重新评估；真正需要用户处理的断线、
  危险步骤、背包满等仍保持 `paused`。
- **后台行 = 日常行同一套「六面」**：标题（`titleOverride` 现算的变体名，如「斗战胜佛」）、
  问号提示（`TaskInfo.description`）、ⓘ 详情（`hasDetail` / `fullDetail`）都由服务的
  `queueFace(key)` 给出，页面只渲染 —— 后台与日常不会出现两个名字 / 一个有详情一个没有。
- **后台 tab**：第 5 个一级页，分「定时 / 后台队列」两段。定时行和队列行都只保留
  「配置 / 删除」；顶部保留「暂停全部」。**不再有旧「成员」视图**。
- **红点**：只在 `paused`（断线/背包满/二次密码/危险步骤/失败）或 `invalid`（目标/方案失效）时亮；
  进入后台页清掉。正常运行/等待/已完成不亮。
- **不在后台重试**：断线 → `等待登录`/`已暂停`，按 P5 等用户手动登录；**唯一例外**是手机
  「回到前台时判活失败 → 恢复一次」（重连 + 回原档，见 `DEV.md` §0.1），恢复成功后队列照常继续。
  `waitingLogin` 在登录成功或回到前台时立即恢复为 `waiting` 并重排一次，不等 30 秒兜底。
- **不新增服务器读取**：只读 `SessionRegistry.saveState()` 的会话镜像；在线时长继续走
  `online_progress.dart` 的唯一模型；领取仍发原任务的 `commitQuest`。
- **任务内部循环**：刷图 `times=N` 等仍由任务自己控制；后台循环只管“两次任务执行之间”的再触发。
- **没有安全阀**：不设「每日最多跑几轮」。任务说没做完就一直续（用户 2026-10-25 拍板：
  循环就是给没有上限的任务用的）；真正让它停的是任务自己的 `isFinished` 和外部条件
  （采集材料是解锁条件、宠物采完就空出来，都不会「用光」；某一轮啥也没干 →
  任务失败 → 条目暂停标红；材料/宠物真的没有 → 门槛规则判不可执行 → 条目原地等信号）。
- **跨账号联动 / 整批周期任务**：仍留作后续扩展；`targets` 与队列条目结构不返工。

#### 定时精度：到秒（2026-10-24）

- 时间写法 `HH:mm` 或 `HH:mm:ss`；**旧数据 `08:00` 按 `08:00:00` 读，不用迁移**。
  弹窗保存一律补到秒；后台页的「下次 / 上次」显示 `HH:mm:ss`。
- **秒只影响启动时刻，不改去重语义**：去重键仍是 `yyyy-MM-dd@HH:mm`
  （同一账号·档·方案·同一分钟只跑一次），所以 `10:00` 与 `10:00:30` 算同一分钟；
  升级前记下的 `lastFired` 照样挡得住，**升级后不会重复触发**。
- 30 分钟宽限、单 Timer 按最早到期唤醒、30 秒兜底都**没变**；没有新增任何轮询层。

#### 任务触发 / 读取接口（2026-10-24）

调度器**不认识具体任务**：它只按 `taskType` 查一张注册表
（`tasks/trigger_registry.dart`），任务自己声明「什么时候再看一眼」和「哪些信号叫醒我」。
契约在 `tasks/trigger.dart`。

| 接口 | 写在哪 | 回答 |
|---|---|---|
| `TaskTrigger.nextAt(ctx)` | 任务文件（如 `tasks/white_dragon.dart`） | 下一次主动检查时间（服务器时间）；null = 不按时间检查 |
| `TaskTrigger.wakeOn(ctx)` | 同上 | 哪些信号可能让它变可执行；空集 = 只认时间 |
| `TaskProbe.read(ctx)` | 同上（**目前没有任务需要**） | 必须问服务器才知道状态时的**只读**读取；实现还要声明 `readRoutes` 白名单 |
| `triggerOf` / `probeOf` | `tasks/trigger_registry.dart` | 按 `taskType` 查；**没登记 = 旧行为** |

- **信号**（`TriggerSignal`）各有唯一发出点：任务结算 `taskSettled` · 存档镜像变化 `saveChanged` ·
  活动配置刷新 `activityChanged` · 登录 `loginChanged` · 回到前台 `appResumed`。
  调度器只叫醒**声明了这条信号**的任务；没登记触发声明的任务照旧全部唤醒（其它任务行为不变）。
- **任务不起 Timer、不订阅事件、不发请求** —— 唤醒与执行都归那一个调度器（P4）；
  「两者都为空」= 只能手动触发。
- **probe 是只读的**：请求走和任务执行同一套 `RequestGate`（共享每日上限 /
  最小间隔 / 危险路由保护），并且只能发 `TaskProbe.readRoutes` 里声明的路由；
  回包走 `SaveState.applyResponse` 这条既有收口。面板类数据（如神秘商店、天树王）
  由 `_applyPanel` 写回 `PanelFacts`，**不另建临时 snapshot、不伪造存档**。
  真要新增读取路由，先登记 [`DEVIATIONS.md`](DEVIATIONS.md)（红线②「不凭空多读服务端」）。
- **需要轮询的任务**用 `nextAt = 服务器时间 + 间隔` 表达：到点唤醒一次 → 自己读状态 →
  再给下一次；仍然只有一个 Timer，不在任务里维护 `Timer.periodic`。

#### 已接入的两个任务（2026-10-24）

| 任务 | 后台方式 | 下一次检查 | 听哪些信号 |
|---|---|---|---|
| 盛典福利 `holiday_welfare` | 候领 `waitClaim` | 累计在线型任务的到期时刻；可领 = 现在；活动没开 / 已领完 = 不排 | 结算·存档·活动·登录·回前台 |
| 成长之路·活跃度 `liveness_reward` | 候领 `waitClaim` | 点数靠别的任务涨，所以不给时刻（等存档信号）；一趟 run = 先领 `Liveness` 任务奖励、再领日/周档位；`isFinished` = 没有可领任务 + 没有可领档位 + 日周档全领完 | 存档变化（其它任务结算后点数会涨） |
| 新手养成 `white_dragon` | 候领 `waitClaim` | 每日任务可领 = 现在；只剩进行中 = 不排（等信号，你打完立刻来领）；今天全领完 = `isFinished` 为 true → 条目出队 | 结算·存档·活动·登录 |

- 「下一次」与可执行性规则**同一个来源**（`holidayWelfareNextCheckAt` /
  `whiteDragonNextCheckAt`）—— 规则、后台、UI 不会各算一套。
- 新手养成只看存档 `info.quest`（`taskClass==84`，`resetType==1` 那 8 条），**不新增网络轮询**；
  认不出每日那批（缺 `WhiteDragonTask` 表）→ 不排时间（不猜）。
- **其它日常任务这次没有接入**，行为与之前完全一致（引擎聚合的 `nextCheckAt` + 任何信号都唤醒）。

### 23.2 桌面生命周期 / 关闭确认（2026-10-23）

| 能力 | Windows | 手机 |
|---|---|---|
| 托盘 / 关窗到托盘 | 有（`platform/desktop_lifecycle.dart`） | 无（系统边界，不伪造常驻） |
| 开机自启 | 有（设置页开关） | 无 |
| 关闭程序前确认 | 有（窗口关闭 / 托盘退出） | 有（Android 返回键） |
| 退出账号前确认 | 有 | 有 |

- **关闭提示永远弹**：标题「关闭程序」。没有后台任务时只问「确定关闭程序？」并给取消 /
  确定，不列任务摘要、不显示托盘；有后台任务时列摘要，桌面额外给「最小化到托盘」。
  选托盘 = 窗口隐藏、连接和后台队列继续；选退出 = 走 `AppRuntime.close()`。
- **退出账号只在有后台任务时弹**：`confirmLogout()` 只看当前档的后台任务（定时 / 候领 / 循环）；
  没有就直接退出。2026-11-09 起**不再评估方案里的未完成任务**（旧 `ExitGuard._unfinishedTasks`
  已删除）。
- **不新增服务器读取**：`ExitGuard` 只读 `BackgroundService` 的队列与定时状态（不读存档镜像、不评估任务）。
- **手机关闭**：`Shell` 的 `PopScope` 拦截返回键，弹同样的确认框；没有托盘选项。
- **设置项**：`closeToTray`（默认开，桌面） / `autoStart`（默认关，桌面）；手机不显示。
- **单点收口**：窗口关闭、托盘退出、手机返回键都走同一个 `requestAppExit()`；退出账号走
  `confirmLogout()`，避免三处各写一套文案。

---

## 24. 本地数据目录布局

**位置**：`<exe>/data/`（`platform/paths.dart`；portable，不写注册表/AppData）。
与它**同级**的 `<exe>/runtime/` 是 Flutter 运行时包 —— 两者严格分层：
`data/` 是用户的东西（重建永不删），`runtime/` 是构建产物（每次重建整删）。

```
dist/                            一个平台一个目录，各自的构建脚本只动自己那份
├─ windows/                      scripts/build.ps1 输出
│  ├─ zm5日常助手.exe · *.dll     顶层只留 exe + 3 个 DLL
│  ├─ runtime/                    Flutter 运行时包（构建产物，重建整删）
│  │  ├─ app.so                   AOT 快照
│  │  ├─ icudtl.dat               ICU 数据
│  │  └─ flutter_assets/          assets（含配置表基线）
│  └─ data/                       用户数据（build.ps1 永不碰）
│     ├─ store/                   用户配置（与 templates/ 一起构成需要备份/迁移的东西）
│     │  ├─ accounts.json         账号 + 存档槽 + 日常方案（含凭据 → 最敏感）
│     │  ├─ settings.json         设置项（执行/限流/外观/日志面板/启用的默认值模板）
│     │  └─ jobs.json             一键方案（Job）
│     ├─ templates/               模板（一类一目录、一个模板一个文件，文件名 = 模板名）
│     │  ├─ plans/<名称>.json     方案模板
│     │  └─ defaults/<名称>.json  默认值模板（用户自建；内置模板是随包的只读资产）
│     ├─ logs/
│     │  ├─ zm5.log               当前日志（追加）
│     │  ├─ zm5.log.1             ≥2MB 时轮换的上一份（只留一份）
│     │  └─ zm5_boot_fail.txt     bootstrap 失败兜底（日志还没起来时写）
│     ├─ gameinfo/                线上配置表快照（state.json + v<版本>/）
│     ├─ tmp/                     写盘暂存（启动整目录清掉）
│     └─ webview2/                WebView2 用户数据（登录态 Cookie）
└─ android/                      scripts/build-android.ps1 输出
   ├─ zm5日常助手-release.apk     release APK
   ├─ run.bat / run.ps1          启动脚本（拉模拟器 → 装包 → 运行）
   └─ README.txt
```

> 安卓版的用户数据**不在 dist** —— 它落在手机上的应用私有目录
> （`/data/user/0/com.zm5.zm5/files/data`，见 `platform/paths.dart`）。
> 所以 `dist\android\` 只有产物，没有 `data\`。

**规则**：

- **一类内容一个文件**（`JsonStore(path, keys: {...})`）：一个文件只写它负责的顶层键，
  读入时**其余键直接丢弃** —— 旧版遗留的 `groups` / `plans` / `snapshots` 不再落盘
  （`snapshots` 是会话内存缓存，官方 §0.3 语义本来就不该持久化）。
- 好处：改设置不必重写账号；凭据集中在 `accounts.json`，好隔离/备份；出问题好定位。
  （整文件 `tmp + rename` 原子写；并发写自动排队 —— 见 `JsonStore` 注释。）
- **构建产物与用户数据不同层**（拍板 2026-10-12）：Flutter 运行时目录从 `data/` 改名
  `runtime/`（两处硬编码：`windows/runner/main.cpp` 的 `DartProject(L"runtime")`、
  `windows/CMakeLists.txt` 的 `INSTALL_BUNDLE_DATA_DIR`，**改一处必须同步另一处**）。
  改完 `build.ps1` 才能用「删掉 `dist\` 下除 `data\` 以外的全部」这一条规则，
  取代原来的 stash/restore 特技 —— 旧规则漏了 `data\gameinfo\`，每次重建都把配置表
  快照删掉，于是每次启动都重下一遍、日志里反复刷「当前配置 V47.5」。
- **写盘暂存统一进 `data/tmp/`**：`JsonStore(tmpDir:)` / `GameInfoStore(tmpDir:)` 由
  `bootstrap` 注入，启动时整目录清掉；`store/`、`gameinfo/` 旁边不再出现 `.tmp`。
  暂存与目标必须**同盘**（跨盘 rename 不原子），所以缺省仍是目标同目录（测试用）。
- **WebView2 用户数据钉死 `data/webview2/`**（`platform/webview_env.dart`：
  `WebViewEnvironment.create(userDataFolder:)`，隐身登录页与可见登录页共用一个实例）。
  官方默认位置是 `<exe 旁>\<exe 名>.WebView2` —— 那是构建产物区，会被重建删掉，
  登录态跟着一起没；**cookie 也必须用同一个环境读**，否则读的是另一份 cookie 库
  （插件 `cookie_manager.cpp` 没给环境就走默认环境）。
- **不做旧布局兼容**（开发期拍板）：旧单文件 `store.json` 直接废弃，代码里没有迁移分支。
- 设置改动走 `rt.settings.save()`（`SettingsRepo`）；账号/方案走 `JsonRepos`（`store`）；
  一键方案走 `JsonRepos(jobs: ...)`。
- 崩溃残渣自清：启动时清整个 `data\tmp\`（含半截 `<file>.tmp`）；
  损坏文件只留一份 `<file>.bad`。
- `dist\` **一个工具一个目录**：`build.ps1` 只碰 `dist\windows\`（清产物、保留 `data\`），
  `build-android.ps1` 只碰 `dist\android\`，`build-route-sniffer.ps1` 只碰
  `dist\route-sniffer\`（抓包程序的 `data\exports\` 同样保留），**互不删除对方产物**。用户数据在
  `dist\windows\data\`（贴着 exe，portable）；旧布局遗留在 `dist\data\` 的会被 `build.ps1`
  **自动搬过去**而不是删掉（里面是账号凭据）。程序在运行则**直接拒绝构建**，避免删一半。
