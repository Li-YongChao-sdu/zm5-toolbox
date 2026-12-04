# 代码 / 命名 / 提交约束

> 本文是「怎么写」的约束；「做什么」看 [DEV.md](DEV.md)。违反本文的代码不合并。

## 1. 目录与分层（硬约束）

- **依赖单向向下**，见 DEV.md §3.1。禁止反向 import。
- 架构约束由 `app/test/arch/arch_test.dart` 强制（清单以该测试为准，见 `DEV.md` §5）—— 改错立刻在 `flutter test` 里红。
- **UI 风格约束由 [UI-STYLE.md](UI-STYLE.md) 定义**，由 `app/test/arch/ui_style_test.dart` 强制
  （提示渠道 / 搜索入口 / 图标按钮 / 空状态 / 颜色令牌…）。写 UI 前先读它。
- **加日常任务只加文件**：在 `lib/tasks/` 放一个 `.dart` + 在 `lib/tasks/registry.dart` 注册一行
  （脚手架见 [`docs/skills/zm5-new-task.md`](skills/zm5-new-task.md)）。
- **每个日常任务必须给六面提示**：**四态**（专指）「可执行 / 已完成 / 待完成 / 不可执行」芯片 + 一句后缀
  （`{状态词} · {后缀}`）+ 任务提示（标题右侧问号 = `TaskInfo.description`，**只有需要补充说明的
  才写、否则留空**），复杂信息才做详情（结构化 `TaskDetail`，独立 ⓘ 按钮 → 小弹层），日志写清
  干了什么 / 领到什么。三种状态短语写在 `TaskInfo.statusCopy`（简单任务用 `TaskStatusCopy.plain`；
  每句 ≤14 字、面向用户、**不写操作步骤 / 内部说法**），详情挂
  `lib/tasks/service/rules/` 下**按领域分文件**的规则（**没必要就不做**）。**新增任务先出六面方案、
  用户同意再写**。**规则与全量对照表见 [TASK-FACES.md](TASK-FACES.md)**；`app/test/tasks/status_copy_test.dart` 守着。
- 平台差异只走 `lib/platform/`；业务代码不得出现 `Platform.isX`。

## 2. Dart 代码风格

- 以 `app/analysis_options.yaml` 为准（`flutter_lints` + 追加规则）。提交前必须：
  ```powershell
  cd app
  flutter analyze --no-pub   # 0 issue
  ```
- **单引号**（`prefer_single_quotes`）；import 排序（`directives_ordering`）。
- **显式返回类型**；局部变量能 `final` 就 `final`。
- **不用 `print`**，走 `core/logger.dart`（分级 + 脱敏）。
- **异常不外泄**：TASK 层内部 `try/catch` 转成 `TaskResult`（DEV.md §0.1）；UI 层不吞异常、统一走友好错误。
- 命名：文件 `snake_case.dart`；类 `UpperCamelCase`；常量 `lowerCamelCase`；私有成员前置 `_`。
- **UI 数值/语义色一律走 `ui/tokens.dart`**（圆角 / 间距 / 语义色）；不要在新代码里硬编码
  `Color(0xFF…)` 或魔数。背景 / 边框 / 文字用 `ColorScheme`，保证浅深两种主题都可读。
- 注释写「为什么」，不写「是什么」；引用官方源码时给出 `文件:行`（如 `EnterRecordCmd.as:88`）。

## 3. 数据 / 协议红线（P0）

- 登录 / 换 token / 协议帧 / 路由 / 存档状态的实现，动手前先对照 `swf/decompiled/`。
- 服务端字段一律经 `asInt` / 容错读取（4399 会把数字下发成字符串）。
- **不得伪造服务端状态、不得凭空多读服务端**；有意偏差必须先登记到 [DEVIATIONS.md](DEVIATIONS.md)。

## 4. 安全与隐私

- 凭据（token / 密码 / cookie）**只落本地数据目录**；日志与 UI 一律脱敏。
- 会话与存档产物统一落 `tools/out/`；**严禁入库**（根 `.gitignore` 忽略 `tools/out/`、`tmp/` 等目录）。
- 不得硬编码任何账号 / 密码 / token，走环境变量或本地存储。

## 5. Python（tools / swf）

- 路径**禁止硬编码盘符绝对路径**（如 `E:\xxx\...`）；用 `swf/scripts/paths.py` 或 `Path(__file__).resolve().parents[n]`。
- 脚本头部写清 `usage`；破坏性动作前给 `--live` 之类显式开关。
- `tools/refimpl/` 是**只读参考**，不承载生产逻辑。

## 6. 测试纪律

- **测试先行**：先写能红的测试，再实现（`app/test/` 对应目录）。
- **`flutter analyze` 不覆盖 `tool/`** —— 改过 `app/tool/` 下任何文件要另跑 `dart analyze tool\<文件>`，
  否则编译错误只会在**真跑那一刻**才炸。
- **修 bug 必须评估能否测试化**（满足任一即「必须加测试」）：
  ① 线上已发生过（回归风险高）；② 涉及协议 / 登录 / token / 序列化等核心链路（P0）；
  ③ 修复含 `if/else` 分支或边界条件；④ 修复后需人工验证 ≥2 步。
  是 → 先写**红测试**再修，提交注明 `Test: <测试文件>::<用例名>`；否 → 在提交里简述理由。
  扩展点：登录链路 `tool/probe_chain.dart` / `auth/login_flow_test.dart`；协议 `protocol/golden_test.dart`；
  解析 / 数据 `domain/*_test.dart`、`services/*_test.dart`；调度 / 引擎 `engine/*_test.dart`。
- 登录 / 接口链路用接口级测试 `dart run tool/probe_chain.dart`，**不开 exe 手测**。

## 7. 提交信息

- 中文，一行主题 + 必要正文；主题格式 `类型: 简述`（`feat` / `fix` / `refactor` / `docs` / `test` / `chore`）。
- 修复类提交若带测试，标注 `Test: <测试文件>::<用例名>`；无测试则简述理由（见 `AGENTS.md`「Bug 修复即测试化」）。
- **默认提交并推送**：改动过了交付判据（§8）即**自动** `git commit` **并 `git push`**，**不用等用户发话**。
  提交 / 推送的口径**以本节为准**；其它文档（agents / skills）只引用本节，不再各自复述。

## 8. 交付判据

```
一个改动算完成，当且仅当：
  flutter analyze --no-pub   → No issues found
  flutter test               → 全绿
  scripts\build.ps1          → 通过（默认 Windows 构建并打包到 dist\windows\，涉及 app/ 时）
```

- **默认构建 Windows、打包 `dist\windows\`**：改完 `app/` 后跑 `scripts\build.ps1`
  （= `flutter build windows --release --no-tree-shake-icons`，再把整个可运行包拷到 `dist\windows\`，
  **保留 `dist\windows\data\` 用户数据**）。**这是默认交付动作。**
- **安卓按需**：需要时才跑 `scripts\build-android.ps1`（产物落 `dist\android\`）；只有当改动落在
  安卓分支 / 平台差异时，才把 `flutter build apk --debug` 纳入交付判据。
- 只跑 `flutter build windows --release`（产物留在 `app\build\...`）**不算发布**；发布一律走
  `scripts\build.ps1` 落到 `dist\`，用 `scripts\run.ps1` 启动。
- **发版打包**：`scripts\pack-release.ps1` 把 `dist\windows\` 打成 **Windows 安装包**
  （`-windows-x64-setup.exe`，不含 `data\`；按用户安装到 `%LOCALAPPDATA%\Programs\zm5日常助手`，
  升级保留 `data\`，卸载默认也保留），把 APK 复制到根目录 `release\`，文件名带产品名与版本号；
  加 `-Build` 会先跑两端的构建，`-SkipAndroid` / `-SkipWindows` 可只出其中一端。
  首次打包需先装一次 Inno Setup 6（`winget install --id JRSoftware.InnoSetup --exact`）。
- **面向用户的改动（修 bug / 加功能）自动更新版本号与更新日志 —— 不用等用户提醒**；
  纯内部重构 / 文档 / 测试不必。**版本号两处必须一致**（`app/test/core/app_version_test.dart` 钉死）：
  `app/pubspec.yaml` 的 `version: X.Y.Z+build` 与 `app/lib/core/app_version.dart` 的
  `const String kAppVersion = 'X.Y.Z';`。幅度：
  **major**（X）= 存档格式 / 协议底座不兼容，老数据必须迁移（很罕见）；
  **minor**（Y）= 一次**成批的用户可见新功能**发布（一个版本里集中上多个新玩法 / 新页签才抬）；
  **patch**（Z）= 日常修复、性能与体验优化、文案调整（绝大多数版本都是它）；
  当前版本还没发布时，改动**并入当前版本**，不额外抬号；已发布的版本号**不回改**。
  **更新日志**：`app/assets/changelog.json` 的 `releases` **最新版在最前**（`releases[0]`），
  加一条 `{ "version", "date"(yyyy-MM-dd，用提交日), "title"(一句话), "items":[…面向用户的话…] }`；
  `items` 写**用户能看懂**的描述，**不带 `feat:`/`fix:` 前缀**、不夹内部黑话。
  状态栏右下角显示的就是 `kAppVersion`，改完自动对齐。
  **写法底线（2026-10-31 收紧）**：每版 **1~3 条**、每条 **≤ 40 字**、只写用户能感知的变化。
  **一律不写**：内部标识符（`turnCard` / `Dungeon.dropId`）、文档路径（`docs/…` `§x.y`）、
  探针与脚本参数（`--sell` / `--bm`）、测试与构建过程、根因推导长句。同类改动合并成一条。

## 9. 任务日志（掉落 / 奖励）

跑任务不能只报「成功」——**用户可见的日志里要写清本次干了什么、买了什么、领到了什么道具**
（含买了几档、领到哪些东西）。做法已收口，新任务照用即可：

**分级口径（用户可见 = info/warn，其余走 debug）**：一条日志该不该出现在 info/warn，
就看「普通玩家在游戏里能不能亲眼看到这件事」——看得到（任务开始 / 成功 / 失败 / 跳过、
领到什么、账号登录、需要我处理的告警）→ info/warn；看不到（路由名、IP / 端口、握手、
存档槽状态码、实例 id、逐包 / 逐场明细）→ `debug`（仍写文件，UI 切到 DEBUG 可看）。
**info/warn 里不许出现**：裸路由名（`scene.xxx`）、IP / 端口、裸 id（道具 / 币种 / 关卡 /
对手 id）。

- **获得物进结果消息（用户看 `✅` 行）**：`TaskContext.request` 对每个回包调
  [gainsOfResponseEntries] 并累进 `TaskContext.gainedSummary` —— 任务收尾把它拼进
  `TaskResult`（`领取 3 个档位：血荆棘×2、灵魂+500`）。回包级那行 `获得：…` **降到 `debug`**
  （与结果消息重复，别在眼前刷；认 `give`/`items`/`rewardItems`，**不认** `drops`/`drop` = 还没领的清单）。
- **刷图例外**：它的掉落是**逐件领取**的，由任务自己汇总报一行 `刷图获得：…`（`formatGains`）。
- **名字一律不编**：道具名从 `Prop`/`BuffScene` 取，币种名从 `ObjectType` 表取
  （`rewardItemName`，官方 `ItemVoManager.getNameByCoinType` 同源）；都查不到 → 退回原样。
- 工具在 `app/lib/domain/gain_entries.dart`（含单测；`tasks/gain_log.dart` 保留 re-export）；
  背包页的「使用 / 一键入库 / 入包」也走它 —— 回包 `give` 翻成「获得 …」，回包 `moved` 翻成搬动的
  道具清单；**不要求**为每个任务手写。

### 9.1 统一句式（唯一出处：`app/lib/core/log_events.dart`）

**用户 2026-10-20**：日志要**行首对齐、状态标记后置、按执行层级加前缀**，且 info 级要清爽
（一行一件事）。句式一律走 `log_events.dart`，调用方只给「事实」（前缀 / 名称 / 结果 / 原因）。

**三条形态约定**：

1. **标记后置** —— `✅ ❌ ⏭ ⚠ ▶ ■` 一律在**行尾**；行首只留「层级前缀 + 名称 · 结果」，全行左对齐。
2. **层级前缀**（`layerPrefix`）—— 只有**总方案级**才有 `账号[X]`，只有**非单任务**才有 `[i/N]`：

   | 在哪一层点 | 前缀 | 层框 |
   |---|---|---|
   | 日常页单任务「运行」 | 无 | **不打**（看到的就是"任务内"的信息） |
   | 日常页「运行清单」（一个账号档） | `[3/7] ` | 打 `开始{方案}：N 个任务 ▶` / `{方案}结束：… ■` |
   | 一键页「一键日常」（全部目标） | `账号[X] [3/7] ` | 再打 `开始一键日常：N 个账号存档 ▶` / `一键日常结束：… ■` |

   前缀只挂**结果行 / 跳过行**；**瞬时进度行不加**（那行只报进度，见下面第 3 条）。

3. **获得与消耗只报一次** —— 物品清单的**定稿**只出现在**结果行**（引擎的 ✅/❌ 行，即
   `TaskResult.message`）；进度行**只报进度**（谁 / 第几关 / 第几轮 / 阶段 / 时间），
   **不掺掉落、不掺消耗**。运行中另有一条**结算行**（在进度行下面）实时显示到目前为止
   攒到的获得 / 消耗，跑完与进度行一起消失。
   消耗品由任务调 `ctx.noteUsed(id, n)` / `ctx.noteUnused(id, 原因)` 记账，引擎在结果行尾
   统一拼 `消耗 回元露×2、还魂丹×1` / `未用 还魂丹（本关无道具栏）`。

**行形状**：

| 类型 | 形状 | 出处 |
|---|---|---|
| 层框·开始 | `{前缀}开始{名称}：{N} 个{单位} ▶` | `planStartLine` / `runStartLine` |
| 层框·结束 | `{前缀}{名称}结束：{汇总} ■` | `planDoneLine` / `runDoneLine` |
| 任务结束 | `{前缀}{名称} · {结果} {✅/❌}`（结果里**不重复名称**） | `taskDoneLine` |
| 任务跳过 | `{前缀}{名称} 跳过：{原因} ⏭` | `taskSkipLine` |
| 进行中·进度行（瞬时，跑完删除） | `{名称} · {第 k/m 关/组} · {k}/{m} · {阶段} {已用}/{总长} {条}` | `core/progress_bar.dart` |
| 进行中·结算行（瞬时，在进度行**下面**、跑完删除） | `获得 {清单} · 消耗 {清单} · 失败 {N} 项`（有哪段写哪段） | `TaskContext._refreshSettle` |
| 告警 | `{内容} ⚠` | `alertLine` |

**任务开始行已删**（`▶ {名称}`）：快任务它和结果行同时出现、慢任务进度行已写明"正在跑谁"，没有增量信息。

**一个任务运行时有两条瞬时行：进度在上、结算在下**（用户 2026-11-12）。两条共用一个 id、
都只进 UI 流（`[RUN ]` / `[结算]` 标记）：
* 进度行由任务调 `progress` 刷新；结算行由公共层在获得 / 消耗 / 失败变化时自动刷新
  （`request` 累计获得、`noteUsed` 记账、失败计数），任务不用各写一套；
* 逐轮 / 逐座 / 逐关只 `progress`，跑完（含失败 / 中止）调**一次**
  `TaskContext.finishProgress()` —— 它把**两条**都删掉，历史 / 文件里都不留。这样一条任务
  结束后**只剩引擎写的那一条结果行**（定稿前那 60ms 合帧里结算行已被结果行接手，不会闪）。
* 引擎在每步后**无条件**调 `TaskContext.finishProgressFallback()` 兜底 —— 任务异常 / 提前
  `return` 时两条行也不会永远卡在"进行中"。

**倒计时只写 `已用/总时长`**（`0:12/0:30`），不再叠「剩余 0:18」这种冗余括号（用户 2026-11-12）。

**净化（`userText`，由 `Logger` 在写 info / warn / error 时统一调用）**：

- 裸路由名（`scene.xxx`，含后面的 `被拒：`）**一律剥掉**；
- 传输层异常（`SocketException` / `ConnectionClosed` / `HandshakeException` / `TimeoutException`）
  换成一句人话（`网络连接超时` / `网络连接中断`），**不把主机、端口、errno 摊给用户**；
- **debug 不净化** —— 那是内部排查要的原始事实。

**等待型任务**：一段等待一律走 `TaskContext.waitWithProgress`（按 ≤1 秒切片、每片刷新
那行进度），**不要**再用一次性的 `ctx.wait(总时长)`（那样等待期间进度条与秒数会冻住）。

### 9.2 登录 / 启动日志（2026-11-01）

**一次登录只打 2 条 INFO**：开始 + 结束；中间步骤全部 DEBUG。结束行由
`log_events.dart::loginDoneLine` 统一拼：

```text
测试-白龙号：正在登录
测试-白龙号：登录成功 · 方式=免密 · 角色=羊肉串aaaaaa · 1 个存档 · 1.2s
3905945250：登录成功 · 方式=隐身 · 验证码=776c（自动，第1张） · 角色=… · 1 个存档 · 3.4s
测试-莎莎号：登录失败 · 4399 登录入口连不上（已试 3 台） · 15.0s
```

- `方式` = `免密 / 隐身 / HTTP / 窗口 / 复用`（“自动登录”= 免密）。
- **验证码原文进 INFO**（一次性，不是密码/token）；没遇到就不写这个字段。
- `凭据已获取 / 游戏登录成功 / registry 已登录 / 存档槽 / 进入档` 一律 DEBUG 或删除，
  不再各打一条 INFO。

**启动只打 2 条**：`启动完成 · 4 个账号 · 568ms`（INFO）+ `启动明细：…`（DEBUG）。
`perf` 逐阶段、`boot` 路径/危险路由、托盘图标全部删除或并进明细。

**配置版本单独一条、且只在版本确定后打**（`log_events.dart::configLine`）：

```text
启动完成 · 4 个账号 · 568ms
配置 V47.8（已是最新）
```

- 不把版本写进启动行：版本要联网确认（正常几百毫秒，游戏更新要下载配置包，离线要等超时），
  等它会把「启动完成」拖到几秒后，而且写的是**还没确认**的本地版本（曾出现启动行写 V47.5、
  一秒后实际变成 V47.8）。
- 三种形态：`配置 V47.8（已是最新）` / `配置 V47.5 → V47.8（已更新）` /
  检查失败并入 WARN：`配置 V47.5（检查更新失败，用本地表）：原因`。

**网关成功请求不逐条打**：只记录慢（≥1s）或非 200；一次登录的连接四段合并成一条 DEBUG
`连接详情`。账号方案只有 1 个任务时不打层框（避免开始/结束两行和任务结果重复）。

**去冗余**：成功包的「路由级明细」只由 `engine/gate.dart` 的审计记（`{路由} → code=… 用时`），
`tasks/task.dart` 的 `request()` 不再补一行同名日志（失败仍记 —— 那行带人话原因）。

### 9.3 一条一句话（2026-10-31）

用户 2026-10-31：「界面的输出日志不够精简，存在很多口语化的内容」。八条硬规则，
新写的日志照此执行，存量按同一把尺子清理：

1. **一条一行、一行一句**。用户可见行正文 ≤ **40 字**（获得物清单按 §9 的限长另算）。
2. **不叠括号**。一行最多一组括号；「已停止」与耗时合成一组：`（已停止 · 13.8s）`
   （以前是 `…（已停止）（13835ms）`）。
3. **不叠冒号**。禁止 `跳过：背包已满：材料背包剩 0 格` 这种三段式；原因自带冒号时
   用括号包起来，或直接展开成一句话。
4. **不写解释性从句**。`一次都没进本，次数与道具都没动` / `这一趟最多要 N 格` /
   `剩余次数未使用` 这类能从数字推出的解释，一律不写 —— `0/2 轮` 已经说完了。
5. **不用口语**：白扣 / 白扔 / 收手 / 停手 / 死等 / 先不刷了 / 别再。用「已用」
   「未结算」「停止」。
6. **不把 markdown 写进日志**：`**加粗**`、`|` 在日志面板不渲染，是纯噪音。
7. **耗时用秒**：`842ms` / `13.8s` / `2m14s`，统一走 `log_events.tookText`。
8. **一件事只报一处**。已在中止/结果行说了「背包满」，就不要再单独 warn 一遍；
   逐轮明细进 `debug`，只有结果行进 info。

**获得物清单限长**：`formatGains` 默认道具**按数量降序最多列 4 项**、其余折成
`等 N 种`，币/经验类（灵魂 / 经验 / 宠物经验）全列 —— 30 种材料全拼出来要 100+ 字。

## 10. 可执行约束映射表（规则 → 强制来源）

> **只做映射**：规则正文见本文件 §1–§9、[UI-STYLE.md](UI-STYLE.md)、[TASK-FACES.md](TASK-FACES.md)，
> 本节不复制条文。
> 强制来源 = `app/analysis_options.yaml`（lint 名）· `app/test/arch/arch_test.dart`（**A***）·
> `app/test/arch/ui_style_test.dart`（**UI-***）· `app/test/tasks/status_copy_test.dart` ·
> `app/test/core/app_version_test.dart` · `app/test/tasks/gain_log_test.dart` · 「人工」（review 逐条核对）。

| 规则（条文位置） | 强制方式 | 说明 |
|---|---|---|
| 依赖只向下、禁反向 import（§1 · DEV.md §3.1） | arch_test **A34**（全目录白名单）+ **A1 · A2 · A5 · A6 · A13 · A14 · A15 · A16**（点禁令） | A34 = 整张「目录 → 允许 import」矩阵，新增目录必须同时加矩阵行；A13–A16 补的点禁令是它的补充说明 |
| 平台差异只走 `platform/`（§1） | arch_test **A3** | 业务代码不得出现 `Platform.isX` |
| isolate 派发只在顶层函数（§1） | arch_test **A4** | 类内闭包会捕获 `this`（持有 `HttpClient` 时拷不过去） |
| `ui/` 只依赖 `services/`·`domain/`·`platform/`·`bootstrap.dart`（§1） | arch_test **A7** | 禁 import `tasks/`·`engine/`·`game/`·`battle/`·`gameinfo/` 具体文件；放行顶层契约 `tasks/task.dart`·`tasks/registry.dart` |
| UI 风格约束（§1 → [UI-STYLE.md](UI-STYLE.md)） | ui_style_test **UI-1…UI-9**（UI-3 已扩拦 `Color(0x…)`） | 逐条「条目 ↔ 测试」见 [UI-STYLE.md](UI-STYLE.md) §11 |
| 加日常只加文件 + 注册（§1） | 人工（脚手架见 [`skills/zm5-new-task.md`](skills/zm5-new-task.md)） | 注册表结构见 `test/tasks/registry_test.dart` |
| 每任务必给六面文案（§1） | `test/tasks/status_copy_test.dart` | 后缀 ≤14 字 / 提示清单冻结 |
| 以 `app/analysis_options.yaml` 为准（§2） | `flutter analyze --no-pub`（0 issue）；追加 lint：`prefer_const_declarations`·`unawaited_futures`·`unnecessary_lambdas`·`sort_child_properties_last`·`use_super_parameters`·`unrelated_type_equality_checks`·`prefer_typing_uninitialized_variables`·`unnecessary_this`·`use_colored_box` | 末三条本轮逐条试跑过（0 新增 issue 才留） |
| 单引号（§2） | lint `prefer_single_quotes` | |
| import 排序（§2） | lint `directives_ordering` | |
| 显式返回类型（§2） | lint `always_declare_return_types` | |
| 局部变量能 `final` 就 `final`（§2） | lint `prefer_final_locals` · `prefer_final_fields` | |
| 不用 `print`（§2） | lint `avoid_print` | 走 `core/logger.dart` |
| 命名规范（§2） | 人工 | 文件 `snake_case` / 类 `UpperCamelCase` / 私有前置 `_` |
| TASK 异常不外泄（§2） | 人工 | 转 `TaskResult`（DEV.md §0.1） |
| UI 数值 / 语义色走 `tokens.dart`、不硬编码（§2） | ui_style_test **UI-3**（含 `Color(0x…)`）· arch_test **A9** | A9 守 `lib/` 全域 `Color(0x…)` 只准 `tokens.dart`·`theme.dart`；魔数靠人工 |
| 注释写「为什么」、引 `文件:行`（§2） | 人工 | |
| 数据 / 协议红线（§3） | 人工 | 对照 `swf/decompiled/`；偏差先登记 [DEVIATIONS.md](DEVIATIONS.md) |
| 路由名字面量必须真实存在（§3 · 红线 2） | arch_test **A35** | `lib/` 里形如 `xxxHandler` 的字符串必须在 `tools/routes/routes_prod.json` 里；拼错/凭猜的路由名直接红 |
| 洗练只有一套模型与叶子控件（§1） | arch_test **A36** | 模型只许 `domain/wash.dart` 定义、羽毛只许写 `typedef FeatherKeep = WashKeep`；下拉框 / 数值框只许 `ui/widgets/wash/fields.dart` 定义 |
| 安全与隐私、凭据脱敏（§4） | 人工 | 凭据只落本地数据目录 |
| Python 禁硬编码盘符路径（§5） | 人工 | 走 `swf/scripts/paths.py` |
| 测试先行 / `tool/` 另跑 analyze（§6） | 人工 | |
| 随机源可注入、不裸用 `Random()`（§6 · DEV.md §3.1） | arch_test **A8** | `tasks/` 除 `task.dart` 不得出现 `Random(`；`battle/` 只准 `_default*` 注入态 |
| `domain/` 纯数据、无 IO（§1 · DEV.md §3.1） | arch_test **A10** | `domain/` 不得 import `dart:io` |
| 测试默认不联网（§6 · CODE-QUALITY-PROMPT §2③） | arch_test **A11** | `test/` 公网调用（`HttpClient(` / `Socket.connect(` / 非回环 `HttpServer.bind`）拦截；回环与 `ZM5_LIVE` 门控放行 |
| `ui/` 不得用 `ignore_for_file` 关掉 protected member 检查（§1） | arch_test **A12** | 逻辑抽进 StateNotifier 控制器后不再需要 `setState` 的 `extension` 补丁 —— 关掉检查就没理由了 |
| 存档内容只有一处权威源、`SlotInfo` 只留元数据（§1 · DEV.md §0.3） | arch_test **A17 · A18** | 禁回潮「把 entry 抄进 SlotInfo」；`SlotInfo` 不得新增 `info` / `bag` / `bagAt` |
| 存档变更单点订阅 + 读镜像必订阅版本号（§1 · DEV.md §0.3） | arch_test **A19 · A20** | `mirrorChanges` 只许权威源 + 组合根；`ui/` 读镜像必须引 `mirrorRevisionProvider` |
| 累计在线进度数学只许一处（§1） | arch_test **A21** | 只许 `tasks/service/online_progress.dart` 定义 |
| UI 不持有会整份替换的会话态实例（§1） | arch_test **A22** | `ui/` 只经门面拿「值 + 动作」，不 import `game/session.dart` |
| 服务层门面不缓存 provider（§1） | arch_test **A23** | `services/` 禁 `Provider.family`，每次现查 |
| `ui/` 不起周期定时器（§1） | arch_test **A24** | 只拦 `Timer.periodic(`（一次性 `Timer(` 放行）；无白名单 |
| 提交信息格式（§7） | 人工 | |
| 交付判据（§8） | `flutter analyze --no-pub` · `flutter test` · `scripts\build.ps1` | 交付命令 |
| 版本号两处一致（§8） | `test/core/app_version_test.dart` | `pubspec.yaml` ↔ `app_version.dart` |
| 任务日志写清获得（§9） | `test/tasks/gain_log_test.dart` | 认 `give`/`items`/`rewardItems` |

> **本轮已落地**：`arch_test` 新增 **A7**（`ui/` 边界）· **A8**（确定性随机）· **A9**（颜色令牌 `Color(0x…)`）·
> **A10**（`domain/` 无 IO）· **A11**（默认不联网）· **A12**（`ui/` 不得关掉 protected member 检查）；
> 本轮再补 **A13**（`engine/` 不碰 `services/`）· **A14**（`tasks/` 不碰 `ui/`）· **A15**（`ui/state/` 不下沉）·
> **A16**（`services/` 只被 `ui/` 与组合根 import）；`ui_style_test` 的 **UI-3** 已扩为同时拦
> `Colors.<具名色>` 与 `Color(0x…)`。
