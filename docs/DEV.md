# zm5日常助手（造梦西游5）—— 开发文档

> 版本 **v2.0**（2026-10-11 结构重构）｜ 状态：**现行开发依据**
>
> 本文件是《zm5日常助手（造梦西游5）》的**唯一开发依据**。一切实现以本文为准；
> 与本文冲突时，先改本文再改代码。
>
> **文档索引见根目录 [`AGENTS.md`](../AGENTS.md) 的「该读哪份文档」表**（唯一索引，本文不维护第二份）。
> 与本文直接相关的三份：机制 / 官方名 → [`GAME-REF.md`](GAME-REF.md)（+ `docs/mech/*`）；
> 有意偏差登记 → [`DEVIATIONS.md`](DEVIATIONS.md)；代码 / 提交约束 → [`STYLE.md`](STYLE.md)。

---

## 0. 六条核心设计原则（最高优先级）

**产品定义**：本项目 = **一个用协议通讯模拟的《造梦西游5》客户端**，**zm5日常助手**只是跑在这个客户端之上的上层应用。
底座先于功能：客户端本身（登录/握手/路由/存档状态机）必须与官方**同构**，功能里任何「绕开客户端模型」的捷径都是 bug 温床。

这六条是用户在需求讨论中明确提出的，**优先于本文任何其它技术决定**。

| # | 原则 | 落地方式 |
|---|---|---|
| **P0** | **用路由模拟官方客户端 —— 我们的操作不算偏差** | 我们的底座 = 用协议通讯**模拟官方客户端**：同一套动作序列、**同一份存档状态与同源的更新通道**。凡涉及登录 / 换 token / 协议帧 / 路由 / **存档状态**，动手前**先对照客户端源码**（`swf/decompiled/`、`ref/zmBox/`、`tools/refimpl/`），按官方实现。<br>**因为目标就是「模拟客户端」，凡是客户端会做的动作、客户端本地会算出来的结果，我们照做都算对齐，不算偏差**：替用户点按钮、自动登录 / 自动进档、按配置表算法算出结果再上报（刷图的星级与胜负、登高采菊的分数、多轮之间的间隔节奏…）。<br>**只剩两条红线**：① **不伪造服务端状态**（不回传客户端不会产生的字段、不篡改结果本身）；② **不凭空多读服务端**（不为了图方便多拉一个面板 —— 真要多读，先登记）。<br>判据：拿不准就问 ——「客户端真机上会不会也发这一条？」会 → 对齐，不算偏差；不会 → 才需要解释为什么。 |
| **P1** | **不做重试，只做日志** | 点击「一键日常」后，方案里的步骤**按顺序各跑一遍**。成功 → 日志 `✅`；失败 → 日志 `❌`。**不管结果，直接下一步。** 连接层同样只试一次，失败即跳过该账号。 |
| **P2** | **保留并改指** | 4 个方法型探针（`step_hs` / `step_req` / `probe_cmp` / `probe_iso`）保留，目标为正式服 gate，只做只读握手。 |
| **P3** | **不要过度设计** | 模块化与抽象的**唯一目的是简单易维护**。每个功能只有一个实现；不预留抽象；不用插件框架；不用通用规则引擎。**需要时再抽，不预先抽。** |
| **P4** | **通知收口，不另建感知** | **状态由谁改，通知就由谁发**：变更通知只从**权威源一处**发出（数据层写入、服务器回包 / `on*` 推送、框架事件），消费方**单点订阅**。禁止把「记得刷新」摊给每个写路径（逐处 `refreshXxx` 手动调用），也禁止为同一变化另建轮询 / `Timer` / 平行拉取；权威源**确无通知可用**时才允许自建，**注释里写明依据**。缓存（落盘快照）与官方同构的**一次性整档读取**（「进入档」→ `entry`，见 §0.3）是**直读权威源**，不在此列。 |
| **P5** | **登录 = 常驻在线（长连接）** | 点「登录」= 账号**像官方客户端一样真正上线**并**保持长连接**（心跳保活），按钮切换为「退出登录」，**只有点「退出登录」才断开**；**禁止做成「执行完即断」**。依据：累计在线时长类奖励必须保持在线才能领。断线 / 被顶号 = 状态**如实回落**（不自动重连）；**唯一例外 = 回到前台判活失败时恢复一次**（重连 + 回原档，§0.1）；**手机端**有账号在线时用前台服务保活（§1.2，2026-10-27）。**启动仍为「未登录」**（§17 #27）。 |

> **P3 判定标准**：写任何抽象前先问 ——「删掉它，代码会更难维护吗？」答案是「不会」，就不抽。
>
> **P4 判定标准**：新增一处手动刷新 / 一个 `Timer` / 一条平行读取路径之前先问 ——「这个变化权威源是不是已经把通道给我了？我是不是在给同一件事走第二条路？」答案是「有通道」，就改成单点订阅 / 就地消费。

> **P0 行为差异登记**（只登记「动作 / 时机」层面的差异）已迁 [DEVIATIONS.md](DEVIATIONS.md)（按需查阅）。

### 0.1 执行模型（P1 的完整描述）

```
点击「一键日常」
  → 载入方案 Plan
  → 逐步骤【按顺序各执行一遍】
      每一步 Task.run(ctx):
        ├─ ctx.request(route, body)      ← 走 RequestGate（限流/熔断/危险路由）
        │    ├─ 成功 → 解析响应 → 返回 TaskResult{ok:true,  message}
        │    └─ 失败 → 捕获 → 返回 TaskResult{ok:false, message: 原因}
        ├─ 成功 → 日志：✅ 步骤名 — message
        └─ 失败 → 日志：❌ 步骤名 — message
      → 直接下一步（不重试、不跳过、不中止）
  → 跑完 → 日志：执行完毕，成功 N / 失败 M
```

**因此：** Task **永不向上抛异常**；没有 `onFailure` 枚举 / `maxRetries` / 退避；连接失败记日志跳过该账号、**不重连**；**没有断点恢复**、**没有「已完成跳过」**。

**连接生命周期（P5 长连接）**：

- 连接由 `SessionRegistry`（`services/session_registry.dart`）**唯一持有**：点「登录」= 上线并保持（心跳保活），执行/刷新经 `registry.online()` 复用；离线账号执行 = **隐式自动上线**。同账号恒一条连接（同 token 双连接会顶号互踢）。
- **跑完不关连接**；断开只有三条路：用户「退出登录」、断线事件回落（连接层 `closed` 流一处发，P4；不自动重连）、应用退出 `AppRuntime.close() → registry.closeAll()`。
- **回到前台恢复（唯一的自动重连，2026-10-27）**：手机切后台时**暂停心跳看门狗**（进程被冻时计时器不走，
  解冻后会"欠账补爆"把活连接判死）；回到前台只看**最近一次收到服务端的包**（`_lastInboundAt`，
  窗口 `2×heartbeat`）—— 保活 5 小时和冻死 5 分钟靠它区分。判死则**恢复一次**：关旧连接 →
  `login(freshLogin: false)`（复用旧 token，真失效由 `AccountLoginFlow` 自己换）→ 重发
  `entry(原档)`（官方断线重连也发这一条，§0.3）。失败就如实回落「未登录」。见
  `session_registry.dart::onAppResumed`。
- **手机保活（2026-10-27；2026-11-19 补 WifiLock / 权限自检 / 厂商后台启动引导）**：有账号在线 →
  安卓前台服务常驻（`OnlineKeepAliveService`，`specialUse` 类型；`dataSync` 在 Android 15+ 有
  「24h 累计 6h」上限）+ 通知栏一条提示；在线账号归零即停。判据只认 `registry.events`（P4，不建轮询）。
  服务内持两把锁：`PARTIAL_WAKE_LOCK`（`WAKE_LOCK` 权限；防 CPU 睡眠，灭屏后心跳照跑）+
  `WifiLock`（`WIFI_MODE_FULL_HIGH_PERF`；防 Wi-Fi 射频休眠 —— 屏幕熄灭后射频静默会造成
  「CPU 醒着也收不到包」，与 `errno=103` 类断线现象一致）。其余靠系统策略：Doze 会掐后台网络，
  故首次起服务时**自动**弹两项系统授权（通知权限、电池优化白名单），设置页「手机后台」可复查 / 重试；
  被省流量模式限制后台流量的，给一条直达设置的「去设置」。厂商的「自启动 / 后台启动 / 速冻」没有
  公开接口（App **查不到也改不了**），但真机实测（荣耀）开启后切应用 / 锁屏都不再掉线，是后台掉线
  的根因 → 只做**引导**（2026-11-19 拍板）：设置页常驻一行 + 首次手机登录成功后弹一次（每安装一次）；
  按钮逐条尝试厂商页面、失败退应用详情页，文案按厂商给菜单路径（`autostart_guide.dart`）。
  **不显示"已开启/未开启"**。`start()` 只代表请求发出，**真实状态**由 `status`（服务 / 两把锁 /
  三项限制 / 当前网络）回读并写 debug 日志；失败不标记已启动、下次状态变化重试。
  **与跑不跑任务无关** —— 保的是账号在线本身。
- **「退出登录」= 状态一并回落「未登录」**；**非自愿掉线**（被顶号 / 网络断）**不降级** ——
  但降不降级由 `SessionRegistry` 的 `closed` 处理（**不动 `loginState`**）。
- **`loginState` = 本次「登录尝试」的结果**（`loggingIn` → `ok` / `failed`），**不是凭据态**：
  - `loggingIn`：点「登录」后到连上为止（换 token 期间**也是** `loggingIn` —— 用户反馈：
    换 token 成功就显示「已登录」是错的，`refreshToken`/`_mintToken` 只换凭据、不置 `ok`）；
  - `ok`：**只有真正连上之后**由 `_markLoginOk` 收（顺带写 `lastLoginAt`）；
  - `failed`：连接失败 / 凭据被拒 —— `connect()` 对**所有**异常（含未包成 `SessionException`
    的传输层 `SocketException`，如 gate TLS 超时）收 `failed`。
  - 凭据是否可用看 `Account.canConnect`（token + uid），与 `loginState` 解耦：
    `failed` 之后凭据可能仍然有效，下次 `connect` 直接复用、不必重登 4399。
- 掉线判定：**心跳看门狗**（`2×heartbeatSeconds` 未收到 `type=3` → 判掉线，P4 豁免场景，`connection.dart` 注明依据）。**切后台时挂起、回前台按「最近收包」重新武装**（见上一条），否则冻结期间的计时器欠账会把活连接判死。断开原因、切后台 / 回前台时的在线条数（含 0 条）、恢复结果都写日志（2026-11-18 补）；原始异常（含 `errno`）与「距上次收包」只在 debug 记（info/warn 走脱敏），断线现场另注明当时在前台还是后台。
- 服务端推送（`pushes` 流，如 `onQuestFinish`/`onQuestNew`）由 `SessionRegistry` 在**上线时**订阅进该账号的**会话存档镜像**（`SaveState`），随会话生灭。

**自动执行（方案定时 / 任务候领·循环）仍然遵守 P1**：调度模型（一张 `BackgroundEntry` 表、
一个 `automation_scheduler` Timer、停的条件 = `TaskInfo.isFinished`）的唯一出处是
[APP-ARCH.md](APP-ARCH.md) §23.1；
这里只钉 P1 的边界 —— `services/background_service.dart` 只决定「什么时候再调用一次 `RunService`」，
不把等待塞进 `Task.run()`；每次继续仍是一次完整、独立的 run，失败只记日志并暂停，不在同一次 run 内重试。
在线时长任务只读 `SaveState.progressSnaps` + `online_progress.dart` 推导，不轮询服务器（P4 / 红线②）。

**唯一保留的执行状态**：`step_results` 仍**写入**（只用于 UI 展示「上次执行时间 / 上次结果」），**不参与任何执行决策**。

**停止（唯一由用户主动发起的中断，2026-10-30）**

- **信号只有一个**：`RunService.stopRequested`（`stop()` 置位、每次 `runMany` 开头清零）。它只覆盖**实时执行**；后台调度（候领 / 循环 / 定时）不联动 —— 要停请到「后台」页停用条目（那是持久状态，不是一次性信号）。
- **两种粒度**，判据是「这一关会不会亏」：
  1. **轮边界**（所有能刷多轮的关卡）：`ctx.stopBeforeNextRound(label, done:, total:)` —— 这一轮跑完、下一轮不再开。「一轮」**由任务自己定义**：刷图/扫荡/活动BOSS/福禄寿/藏宝洞/天树王/竞技场/登高 = **一次进本→结算**；**镇妖塔 = 5 座塔全部跑完**（内层那座循环不查停止）。
  2. **普通关立刻收手**（只对 `Dungeon.difficult == 0` 的刷图）：把 `stopRequested` 作为 `BattleSim.shouldAbort` 传进去，按 ≤1 秒的等待切片查；命中 → 跳过剩余时间线 → **排空在飞领取**（不排空会真丢包）→ 发一次 `win: 0` 的 `finishSingleCopy`（**官方「退出地图」，`BattleMapBase.as::onBackClick` 同款**）→ 返回 `exited`，后面的关卡不再进。
     判不了难度（缺 `Dungeon` 行）→ **按有惩罚处理**（跑完本轮），不猜。
- **停止不是失败**：`Run.stopped` 置位、结果行标记换成 `⏹`（而不是 `❌`）；已跑完的那一轮照常算成功；后续步骤不再开始。`stopped` 随 `accountFinish` 事件到 UI，方案头显示「已停止 · 完成 2/3」。
- **按钮只有一个判定源**：`domain/run.dart::RunControl`（`run / stop / stopping / disabled` 四态）。五处执行入口（日常页方案头 / 任务行 / 关卡行 / 档位任务行 / **一键页左栏每一行**）都问它；**后台自动跑的那一趟（`interactive: false`）只置灰、不给停止** —— 否则「点了停止、几秒后它又跑起来」。
  - **一键页**：原底部条的「一键日常 / 停止」两个大按钮（2026-10-30 删）挪到了**左栏每一份方案的行上**（那一行 ▶ 变红 ⏹）；底部条改回纯状态（触发摘要 + 进度）。行按钮的「是不是我在跑」按 `jobId` 对号（`RunOrigin.jobId`），不看 `planId`—— 一键执行横跨多账号多方案，拿 `planId` 认会在多目标里张冠李戴。
  - **关键修复（2026-10-30）**：左栏按钮是否置灰**只读全局 `RunControl`**（`run_service.dart::control`，由 `RunTrace` 在任意页面启动/结束/停止时 `notifyListeners` 驱动 `ListenableBuilder` 重建），**不读本页忙态**。否则别的页面（日常页单个任务 / 后台）在跑时，一键页的 ▶ 还能点 —— 一点就被引擎 `if (running)` 忽略，看着像「点了没反应」。
- **真服已验证退出包**（2026-10-30，`tool/probe_dungeon_stop.dart`，账号「测试-白龙号」· 关卡 5 `difficult==0`）：打到第 3 秒「点停止」→ `finishSingleCopy {win:0, star:0, …}` 回 `code 200`；这一轮**没结算**（没发 `win:1`）；紧接着**还能再进同一关**（说明人没被留在副本里）。三条判据全过，探针输出 `结果：PASS`。

**唯一允许的「重试类」能力（2026-10-27 已实现，且只在这一处）**：**回到前台判活失败 → 恢复一次**（重连 + 回原档，见上）。**不做**退避、不做后台断线自动重连、不做「执行中失败重来」—— 其它任何失败仍按 P1 记日志继续。设置项 `onlineKeepAlive`（手机后台保持在线）只控制**保活服务**，与这条恢复无关（恢复恒定生效：保活被杀时它是唯一体面退路）。

### 0.2 客户端对齐清单（P0 的落地，登录/凭据）

源码依据：
- **官方游戏本体（权威）**：`swf/decompiled/scripts/platforms/PlatformModelManager.as`
  - `Auth()` → POST `user_auth` with `gameId/userId/userName`
  - `uid/uname` ← `ExternalInterface.call("UniLogin.getUid/getUname")`
  - 登录触发：`ExternalInterface.call("UniLogin.showPopupLogin","","",true)`
- **第三方启动器参考（错误码/重试/加密细节）**：`ref/zmBox/src/com/zmbox/model/LoginProxy.as`
  - 登录链路：`getUid` → `getAuth`（免密优先） → `login4399_V2`（OAuth2，密码兜底） → 再次 `getAuth`
  - 密码加密：`sec=1` + `AES.saltEncrypt(password, "lzYW5qaXVqa")`
  - 限流判定：HTTP **202** = 4399 限流（`LoginProxy.as:167`）
  - 错误码识别："密码错误"/"账号不存在"/"不正确"/"验证码错误"/`login_captcha`
- `tools/refimpl/auth.py`（Python 参考，与 LoginProxy 对齐）。

1. **游戏 token 的唯一来源是 `user_auth`**（`save.api.4399.com/?ac=user_auth`）。密码登录只换 4399 登录态 Cookie，不直接产生 token。
   **`uid` 取自登录会话的 `Pauth` cookie**（`uid|...` 第一段，官方 `UniLogin.getUid` 同源，2026-11-18）——
   与用户名无关，**不能拿「按用户名查 uid」当主路径**：有些账号（如「一夜」）在 `get_role_info.php?ac=cuid`
   查不到，但网页 / 官方客户端照常登录。`cuid` 只在登录会话里没有 `Pauth` 时兜底（该只读路由已在 `DEVIATIONS.md` 登记）。
   **`user_auth` 的 `userName` 也必须取 `Pauth` 第二段的登录账号名**，不是用户输入框里的那串：
   官方 `PlatformManager.resetToke()` 传的是登录事件给的 `_gameObj.name`（`swf/decompiled/scripts/models/managers/PlatformManager.as:115`）；
   两者可能不同（如用手机号登录），传输入值会回 `Error: auth error.`（2026-11-18 实测「一夜」；`Pauth` 取不到才退回输入值）。
2. **免密优先，密码登录兜底**：有 `Account.webCookies` → `_mintToken` 免密换新 token；Cookie 失效才降级密码登录。token 短命是服务端设计。
3. **HTTP 202 + 「请稍后再试」= 4399 限流语义**：**限流才询问**——对话框让用户选「用浏览器登录 / 稍后重试」，放弃即报错。**冷却只有秒级、不是分钟级**（`tmp/zm5.log` 2026-10-29：同一账号被拒后 9~11 秒内连刷 4 次就出验证码页并登录成功）→ 两次账密尝试之间至少隔 **6 秒**（`loginAttemptGap`），可见窗口命中限流后 **4 秒自动重开登录页、最多 1 次**；**不再**声称/等待「1~2 分钟」，也不再用「每次刷新续 2 分钟」（验证码页改为 `pauseTimeout`）。登记见 `DEVIATIONS.md` #20。
4. **游戏连接永远 `uid + token`**：gate → connector → `connector.entryHandler.auth`，auth 返回 `user.records`。
5. **服务器字段一律 `asInt` 容错**：4399 会把数字下发成字符串，Dart 静态类型必须收口（`core/util.dart`）。
6. **已知差异（保留但知悉）**：zmBox 密码登录只 POST 一次 `loginAndAuthorize.do`（OAuth2）；我们与 Python 参考一致为 frame + login 两连发。
7. **登录入口（gate）= 官方 8 台随机 + 失败换线（2026-11-01）**：`zm5.as:154-157` 明确用 `Math.random()` 从 8 台里选；我们以前固定第一台，2026-10-31 日志 **7 次 gate 超时全是 `82.157.236.253:3010`**（同时段 `save.api.4399.com` 也超时，说明网络本身在波动，不是密码/区服）。现在：上次成功的 gate 优先，失败自动换下一台，最多 3 台 / 总 15 秒，单台 6 秒；多账号同时上线时 gate 建连错开 350ms（`GatePacer`）。区服节点失败仍按 #21 的 9~13 秒节拍重连。
8. **密码登录三级链 = 静默优先**（`auth/login.dart` `LoginFlow`）：**隐身 WebView**（`HeadlessInAppWebView` 无窗口，零可见 UI）→ 不可用才 **HTTP ptlogin** → 限流走第 3 条询问。总开关：设置 `silentBrowserLogin`；状态 `SilentLoginResult{success, rateLimited, needsVerification, unavailable, failed}`。**验证码 / 滑块页 = `needsVerification`**（以前算 `failed` → 直接抛错、不弹窗，要验证码的账号永远登不进去）→ **先自动识别并提交**（HTTP 用同一 `HttpSession` 抓 `captcha.do`；WebView 用 canvas 取图），识别失败才转可见窗口；窗口里也先自动识别，仍失败才人工输入。识别器 = ddddocr `common_old.onnx`（离线、MIT，约 13MB）+ ONNX Runtime（Dart FFI，约 19MB）；识别器不可用只影响自动识别，不阻断登录。**HTTP 兜底看到验证码不再直接抛普通错误**（2026-10-31 白龙号实测：第 17 次账号密码直连触发，识别 `776c` 后登录成功）。
9. **登录语义对齐官方**：官方 `GameData.isLogin` 只在内存、不持久化 —— **启动一律「未登录、零校验」，点「登录」才登录**，会话内重复点击复用连接。落地：`Account.loginState/loginMessage` **不落盘**（仅 `lastLoginAt` 留作历史展示）；UI 刷新链分两条、各一处收：落盘数据 / 在线态走 `AccountsNotifier`（单点订阅 `repos.changes`/`registry.events`），存档内容走 `mirrorRevisionProvider`（单点订阅 `registry.mirrorChanges`，见 §0.3）；`JsonRepos` 加**内存 overlay** 保留运行时态（现在只保留**元数据**：账号槽的状态 / 角色名 / 等级 / 师徒 —— 存档内容在会话镜像里，见 §0.3）；`connect({freshLogin: true})` 必先 `_mintToken`（= 官方首次登录必 `Auth()`），执行/刷新走 `hadToken` 快路径（= 会话内复用）。

### 0.3 存档状态模型（P0 的落地，客户端同构）

> 底座 = **用协议通讯模拟的官方客户端**；官方不会做的存档读取动作，我们也不做。

**官方模型（`swf/decompiled/`，唯一权威）**

- **整档只有一个入口**：`EnterRecordCmd.as:88-104` 发 `connector.entryHandler.entry(index)`，且只在三个时刻触发：① 选档进入游戏 ② 新建角色成功 ③ 断线重连。**同档内切 p1/p2 不重读**。
- **没有手动刷新、没有周期重读**：唯一的 5 分钟定时器只同步服务器时间。
- **会话内新鲜度 = 回包字段增量**：`give`/`consume` 里的 `coin{subType,count}` 经 `RequestProxy.as:238-253` → `GiveItemCmd`/`ConsumeItemCmd` → `UserModelManager.updateMoney/addExp` **加减**体力/点券/元宝/灵魂/经验；道具走背包增删。
- **推送补齐事件**：`onQuestFinish`/`onQuestNew`/`onRecharge`/`onVIPUpgrade`…
- **按需拉取**：战力 = `FightPowerManager.getPower`（`scene.characterHandler.getPower`），相关 UI 打开时拉，不随回包附带。

**我们的落地（同构实现）**

- 会话级**存档镜像** = 在场档 + 整档：`进入档(index)` **幂等** —— 已在场直接复用，切换档才读一次 `entry`；进入时用 `auth.user` 的 `ticket/yuanbao/jingshu` 覆盖（官方 `StartGameCmd.as:40-47`）。退出登录 / 断线 → 镜像清空（下次进入重读）。
- 进入之后**只吃增量**：连接层回包一处消费（`coin` 增减 + 背包增删 + 任务/每日/时间）+ 推送；`DailyContext`（可执行性）与**资产快照**都由镜像产出。
- **不做官方没有的读取动作**（这类是**无意偏差**、不是便利）：手动「刷新存档」按钮、跑完重读 `entry` 做快照、登录预读**全部**存档槽 —— 官方都不存在，已删。
- **不作本地落盘**：会话存档镜像（整档 / 背包）与资产快照都是**会话内存态**，
  退出/重启即丢（对齐官方 `PlayerInfoVO`/`BagModelManager` 只存内存）；**只有用户配置
  落盘**（账号/分组/方案/勾选/设置）。重启后槽位是「未探测」，登录进入档再补 ——
  不再显示上次的过期数据。
- **存档内容只有一处（2026-10-17 收口）**：唯一权威源 = `SessionRegistry` 持有的
  **`SaveState`**（`registry.saveState(id)` 直读）；引擎与 UI 都读它，**没有**
  `slot.info` / `slot.bag` 副本、也没有「每步把镜像投影回账号」的同步路径。
  `SlotInfo` 只留**账号卡片元数据**（`status`/角色名/等级/师徒），`toJson` 只写
  `index`+`plans`；这些元数据由 `JsonRepos` 的内存 overlay 在会话内保留
  （同 `loginState` 的处理，§4.1 #16）。
- **变更通知从权威源发出（P4）**：镜像内容一变 → `SaveState` 的写入收口 `_bump()`
  → `registry.mirrorChanges` → 组合根**唯一**消费（`MirrorRevisionNotifier`）→
  版本号 `mirrorRevisionProvider` → 读侧（日常页 / 背包页 / 时光能量 / 提醒）
  `ref.watch` 它重算。原先是「把镜像抄进副本 → 落盘 → 借 `repos.changes` 通知」的
  手工同步链，已删。
- **改了一定通知，不判断"变了没"（2026-10-17）**：`applyResponse` / `applyPush` /
  `enter` / `leave` / `setPanelFacts` 一律经 `_bump()` 发通知并把**版本号 +1**，
  **没有**「写点各自汇报一个 `changed` 布尔」的账本 —— 那种账本漏报是**静默**的
  （用户报「刷新不及时」的根因：领邮件的回包只动了面板事实，而面板更新进不了那个账本，
  一条通知都不发）。代价是会产生少量"其实没变"的通知，由读侧的版本号比对吃掉。
- **两条通知通道分开**（同 P4 的「一条变化走一条路」）：**存档内容**（会话镜像）走
  `mirrorChanges` → `mirrorRevisionProvider`；**落盘数据 / 在线态**走
  `repos.changes` / `registry.events` → `accountsProvider`。存档内容变了**不**重建
  账号列表（过去每收一条回包就重读全部账号，跑图时纯属白费）。
- **派生状态统一看 `stateRevisionProvider`（2026-10-25）**：可执行性 / 状态芯片不只
  来自存档镜像，还可能来自本地记录（论坛签到）和配置。`stateRevisionProvider =
  mirrorRevision + catalogRevision + forumSigninRevision`，任务库缓存 / 日常页都
  只认这个总版本；任何本地状态源都必须接进这条链，不能只 watch `mirrorRevision`。
  点券准入的“当日已消耗 / 免费次数已用完”也放在 `SaveState`，同样走 `mirrorRevision`
  刷新可执行性。
- **任务结束用任务后的状态再评估**：`runPlan` 在任务执行后重新 `contextOf` +
  `evaluate`，把结果交给 `onStepSettled`；不能沿用任务前快照，否则后台会把已完成
  的任务继续留在队列（重复执行 / 重复扣费）。

---

## 1. 项目概述

### 1.1 目标

一个 **Windows 桌面为主、架构上跨三端** 的客户端工具，接入造梦西游5 官方服务器，完成用户自己账号的日常任务编排与执行。

### 1.2 形态边界（已拍板）

| 项 | 决定 |
|---|---|
| **iOS** | **架构上支持，但不编译、不打包、不测试**。只保证代码可移植。是**预留的未来功能**，非一期目标。 |
| **移动端后台** | **托盘 / 开机自启不开放**；但**安卓开放「后台保持在线」**（2026-10-27 拍板）：只要有账号在线，就用**前台服务 + 常驻通知**把进程留在前台，切后台 / 锁屏不断线、在线时长继续累计。设置页可关（默认开）。iOS 没有等价能力，只有「回前台恢复一次」。**关闭程序前的确认提示仍然保留**。 |
| **Windows 后台** | **开放**：托盘、关窗到托盘、开机自启；关闭窗口时弹确认，可选择最小化到托盘或退出。 |
| **游戏内嵌** | **不做**。zm5 是 Adobe AIR 游戏，Ruffle 对 AIR-only 类支持极有限。 |
| **外挂注入** | **不做**。只通过公开的 pomelo 网络协议交互。 |
| **最终形态** | **Flutter 三端原生 App**，功能一致；iOS 仅预留。 |

### 1.3 法律与合规红线

- 只操作**用户自己的账号**，不提供多开托管服务、不商业化分发。
- 不绕过官方反作弊；不注入、不改内存、不修改游戏客户端。
- 协议为**公开可观察**的 pomelo 帧格式，行为与官方客户端一致。
- 保护凭据：日志与落盘**必须脱敏**（token / password / cookie 一律不落明文）。
- **严禁自动化向正式服发包**；协议测试以黄金样本回放为主。

---

## 2. 技术栈

### 2.1 定案

| 层 | 选择 | 说明 |
|---|---|---|
| 框架 | **Flutter 3.x** | 三端一等公民 |
| 语言 | **Dart 3.x** | |
| 状态管理 | **Riverpod** | 放 `services/`，UI 只读 Provider |
| 本地存储 | **JSON 文件** | `data/store.json` + `logs/zm5.log`；无原生依赖、无 codegen（P3） |
| 设置 | **并入 JSON 存储** | `SettingsRepo` 一个 map，不引入 shared_preferences |
| 网络（游戏协议） | **纯 `dart:io` + `package:cryptography`** | **零第三方网络依赖** |
| 网络（HTTP 登录） | `dart:io` `HttpClient` + Cookie | |
| 打包 | `flutter build windows` / `apk` / `ipa` | Windows 见 `scripts/build.ps1`；安卓见 `scripts/build-android.ps1` |

### 2.2 协议层可行性（已查证）

Dart 标准库足以实现全部协议能力，**协议层不引入任何第三方网络库**：

| 需求 | Dart 方案 | 结论 |
|---|---|---|
| raw deflate 解压 | `dart:convert` → `ZLibCodec(raw: true)` | **内置** ✅ |
| 握手 flag bit4 = deflate | `zlib.decode()` on `sys` 字段 | **内置** ✅ |
| **SNI 与目标 IP 分离**（关键技术点） | `Socket.connect(ip, port)` → `SecureSocket.secure(raw, host: sni)` | **支持** ✅ |
| 自签名证书 | `onBadCertificate: (_) => true` | **支持** ✅ |
| AES-CBC（4399 登录） | `package:cryptography` | 唯一协议相关依赖 |
| HTTP + Cookie（4399 登录） | `HttpClient` + `Cookie` | **内置** ✅ |

M0-1 spike 已验证 `ZLibCodec(raw:true)` 字节与 Python 一致（见 ARCHIVE §C）。

### 2.3 为什么不用其它方案（结论存档）

| 方案 | 结论 | 关键理由 |
|---|---|---|
| Go + Wails | **出局** | 移动端支持太薄 |
| Rust + Tauri | **出局** | 移动端非一等公民；维护成本高 |
| C# + Avalonia/MAUI | **出局** | MAUI 发行节奏慢 |
| **Flutter + Dart** | ✅ **选定** | UI 是大头（UI:协议 ≈ 7:3），三端一等公民，协议层零第三方网络依赖 |
| Python + Web | **出局** | 桌面打包与后台常驻体验差 |

---

## 3. 架构设计

### 3.1 分层与依赖方向（单向）

**单向依赖链**：`ui`（只认组合根 + `services/`）→ `services/` → `tasks/` · `engine/` · `data/`
→ `gameinfo/` · `battle/` · `game/` · `auth/` → `domain/` · `platform/` → `protocol/` → `transport/` → `core/`。
同级之间还有少量单向边（如 `game → domain`、`tasks → battle`），**精确白名单以
`app/test/arch/arch_test.dart` 的 A34 为准** —— 本表只解释方向，不复制白名单。

| 目录 | 职责 | 允许 import |
|---|---|---|
| `core/` | 基础工具，零业务 | 仅 Dart SDK 与第三方包（**不依赖任何 lib/ 目录**） |
| `transport/` | 端点、TLS 通道、SNI | `core/` |
| `protocol/` | 帧编解码、连接、心跳、并发请求 | `core/`, `transport/` |
| `domain/` | **纯 Dart 模型 + 纯算法**（无 IO、无 Flutter）；机制常量在 `domain/mechanics/` | `core/` |
| `gameinfo/` | 配置表读取（cg1 包解析 / 在线快照 / 版本） | `core/`, `domain/` |
| `battle/` | 刷图战斗模拟（时间轴 / 星级 / 掉落） | `core/`, `domain/` |
| `game/` | 会话状态机、存档解析 | `core/`, `protocol/`, `transport/`, `domain/` |
| `auth/` | 4399 登录（ptlogin → Pauth 取 uid → user_auth；cuid 仅兜底） | `core/`, `platform/` |
| `platform/` | 平台差异，唯一 `Platform.isX` 出口 | `core/` |
| `data/` | JSON 存储 + repository | `core/`, `domain/` |
| `tasks/` | 各日常任务实现 | `core/`, `domain/`, `battle/`, `game/` |
| `engine/` | 编排、请求门、并发闸、事件 | `core/`, `domain/`, `tasks/`（**仅 task.dart / registry.dart**） |
| `services/` | 业务编排，供 UI | 以上全部（**不含 `ui/`**） |
| `ui/` | 页面与组件 | `services/` · `domain/` · `core/` · `platform/`（只读平台能力门控） · `bootstrap.dart`（组合根） · `tasks/task.dart` / `tasks/registry.dart`（顶层契约）。<br>**禁止**其它 `tasks/` / `engine/` / `game/` / `battle/` / `gameinfo/` 文件 —— A7 与 A34 双重强制 |

> 组合根 = `lib/main.dart` / `lib/bootstrap.dart`（顶层装配点，不参与上述分层判定）。

### 3.2 保留的抽象（每个都必须有「非它不可」的理由）

| 抽象 | 理由（删掉会怎样） |
|---|---|
| `Clock` | 跨天检测无法用假时间测；不注入就没法单测 |
| `PlatformCapability` | 「后台功能只在 Windows 开放、iOS 预留」靠它门控 |
| `Task` 接口 + `registry` | 「加日常不改引擎」的唯一手段，也是 [`docs/skills/zm5-new-task.md`](skills/zm5-new-task.md) 的落点 |
| `*Repository` | UI 页要能用内存实现跑单测 |
| Riverpod `Provider` | UI 与业务解耦，也是换实现的接缝 |
| `Transport`（可换 `FakeTransport`） | 协议层无网络单测的唯一手段 |

**除此之外，一律不抽象。** 需要时再抽，不预留。

### 3.3 已砍掉的抽象（防止过度设计，记录在此避免回潮）

| 被砍掉的设计 | 为什么砍 | 简化为 |
|---|---|---|
| 5 层洋葱拦截链 | 为 1 个功能引入插件框架 | **一个 `engine/gate.dart` 类** |
| `GuardRule` 通用规则引擎 | 典型过度设计 | **一个 `assets/routes/guard.json`** + 一次查表 |
| `ledger_entries` 资源账本表 | 为点券保护单独建库表 | **不建表**，用 `SaveState` 会话内存字段 + 回包 gross consume |
| `TaskInfo.effects` + `RiskLevel` | 每 Task 都要填，维护负担 | **不声明**，危险操作靠 `guard.json` 路由名匹配 |
| `ConfirmToken` 一次性令牌 | 人在点确认，令牌无意义 | **UI 跑前弹一个总确认框** |
| `core/result.dart` `Result<T,Fail>` | 自造错误体系 | **Task 返回 `TaskResult{ok,message}`** |
| `TaskContext.get<R>(key)` 类型擦除 | 隐式全局状态 | **删掉**，步骤间不共享 |
| `retry_policy.dart` + `OnFailure` | P1 明令不做重试 | 行为写死：记日志 → 继续 |
| `day_rollover.dart` 独立模块 | 一个 `if (日期变了)` | 并入 `run_service` 一个函数 |
| 6 条架构铁律 | 扫描规则越多越难维护 | **3 条**（见 §5） |

---

## 4. 代码文件架构

> **示意，不逐文件维护**：目录职责见 §3.1，**文件清单以 `lib/` 实际目录为准**（本树只点出「加新代码该放哪」的几个落点）。
> 树里没列到的文件不代表不存在；新增文件时也不需要回写这里。

```
app/
├─ pubspec.yaml · analysis_options.yaml · README.md · .metadata
├─ tool/                                开发期 Dart 工具（不进发布包；analyzer 已 exclude tool/）
│  ├─ gen_guard.dart                       按命名规律 + 白名单半生成 guard.json
│  ├─ diag_login.dart · probe_chain.dart   登录/接口链路诊断（接口级测试）
│  ├─ probe_ptlogin.dart · spike_sni.dart  ptlogin / SNI spike
├─ assets/                                ★ 只放「编译进程序」的运行时资产
│  ├─ routes/guard.json                    ★ 危险路由表（点券保护落点）
│  ├─ gameinfo/*.json                      配置表基线（生成物）
│  └─ props/{props,careers,activity,functionopen,monthcard}.json   道具/职业/活动配置表
├─ test/fixtures/golden.json              协议黄金字节（生成物，tools/golden/gen_golden.py）
│
├─ lib/
│  ├─ main.dart · bootstrap.dart           初始化日志/存储/设置/Provider（bootstrap.dart = **组合根 composition root**，UI 从中读 Provider）
│  ├─ core/                                ★ 基础工具，零业务
│  │  ├─ clock.dart                         Clock + SystemClock（唯一注入抽象）
│  │  ├─ logger.dart                        分级 + 脱敏 + 落盘 + Stream 供 UI
│  │  ├─ exit.dart · login_error.dart · login_constants.dart · captcha_code.dart
│  │  │                                    跨层共用的纯类型/常量（放这里才不会让 domain/platform 反向依赖 auth）
│  │  └─ util.dart                          ids / json / 时间格式 / asInt
│  ├─ protocol/                           ★★ 纯 Dart，禁止 import flutter
│  │  ├─ codec.dart                         包头 + varint + message + deflate
│  │  ├─ packet_buffer.dart                 增量解析（半包/粘包）
│  │  ├─ connection.dart                    收包 Stream + 心跳看门狗 + 并发请求 + closed 流
│  │  └─ errors.dart
│  ├─ transport/{endpoints,tls_channel}.dart   正式服 IP / GATE_PORT / sni_for / TLS 通道
│  ├─ auth/{http_session,login,crypto_aes,endpoints,captcha}.dart   Cookie+UA / 三级登录链 / AES / 端点常量
│  ├─ game/{session,archive}.dart           gate→connector→auth→entry 状态机 / 存档解析
│  ├─ domain/                              纯 data class + 纯算法（无 IO、无 Flutter）
│  │  └─ mechanics/                         机制常量（战力 / 丹药 / 灶台 …）；另有 exchange_index.dart 等纯索引
│  ├─ tasks/                               ★ 插件式，加日常只加文件
│  │  ├─ task.dart · registry.dart          Task 接口 + TaskContext + 字面量注册表
│  │  ├─ daily_task.dart · apprentice_*.dart · union_devote.dart
│  │  └─ service/{daily_registry,dangerous_routes,executability_engine}.dart
│  │     └─ rules/<按领域分文件>             六面/可执行性规则（arena·dungeon·activity·lottery·…）
│  ├─ engine/                              ★★ 编排（很短）
│  │  ├─ pipeline.dart · gate.dart · scheduler.dart · events.dart
│  ├─ battle/                              刷图战斗模拟（时间轴 / 星级 / 掉落 / 消耗）
│  ├─ gameinfo/                            配置表读取（cg1 包解析 / 在线快照 / 版本）
│  ├─ data/{store,repos}.dart               JsonStore（原子写+自愈） / repos 合一 + SettingsRepo
│  ├─ services/                            UI 的唯一入口
│  │  ├─ session_registry.dart              长连接唯一持有者（P5）
│  │  ├─ save_state.dart                    会话存档镜像（§0.3）
│  │  ├─ account_service.dart · run_service.dart · snapshot_service.dart
│  │  ├─ background_service.dart            自动总控（方案定时 + 候领/循环；自动执行调度只有一个 Timer + 单队列）
│  │  ├─ background_models.dart             后台条目的公共模型（UI / 服务共用；由 background_service 导出）
│  │  ├─ background_schedule.dart           定时时间纯计算（无 IO / 无 Timer）
│  │  ├─ background_targets.dart            Job → 账号·档·方案 解析（UI/后台共用）
│  │  ├─ exit_guard.dart                    关闭/退出前的后台任务检测（不评估方案任务）
│  │  └─ props_catalog.dart · careers_catalog.dart · function_open_catalog.dart
│  ├─ ui/
│  │  ├─ app.dart · theme.dart · shell.dart · nav.dart （无 router.dart：NavigationRail + 「只挂当前页」，勿用 IndexedStack 预构建全页）
│  │  ├─ pages/{accounts,daily,bag,batch,background,settings,login_browser}_page.dart
│  │  └─ widgets/{account_editor,bag_pane,dialogs,log_view,status_badge}.dart
│  │     ├─ widgets/batch/trigger_dialog.dart  直接执行 / 定时执行配置（一键页）
│  │     └─ widgets/exit_dialogs.dart          关闭/退出账号确认
│  └─ platform/{capability,login_browser,silent_login,open,paths,desktop_lifecycle}.dart  ★ 平台差异收口
│
└─ test/                                   L1 自动跑（无网络）
   ├─ arch/                                架构约束（清单见 `arch_test.dart`）
   ├─ protocol/ · engine/ · domain/ · data/ · tasks/ · services/ · ui/ · auth/ · game/ · battle/ · gameinfo/ · core/ · platform/
   └─ widget_test.dart
```

### 4.1 与上表的偏差（实现后回写）

> 20 条偏差回写已迁 [ARCHIVE.md](ARCHIVE.md#a-代码文件架构偏差回写原-41)（**以实现为准**）。

---

## 5. 架构约束测试

**唯一出处 = `app/test/arch/arch_test.dart`**（读 `lib/**/*.dart` 的 import 行 → 正则分组 → 断言）。
每条约束的名字、范围与白名单**都在那张测试里**，本文不再抄一份 —— 抄过的表会随测试增删而漂移
（旧表停在 A1–A25，测试已经到 A36）。看清单：

```bash
grep -n "test('A" app/test/arch/arch_test.dart
```

**新增约束只改测试**：一条 `test('A<n> …')`，标题一行说清「哪个目录不许做什么」+ 白名单注释。
本文、`STYLE.md`、`docs/skills/zm5-test.md` 都只留指向这个文件的指针，不列条目。

**已砍掉的一条候选约束**：禁 `DateTime.now()` 强制扫描 —— 规则越多越难维护，`Clock` 在需要的地方传参即可。（`Random()` 由 A8 在 `tasks/`·`battle/` 范围内收口。）

---

## 6. 请求管线（RequestGate）

**不引入拦截链框架。** 就是 `engine/gate.dart` 一个类，`ctx.request()` 入口先过它。

```dart
Future<Msg> request(String route, Map body) async {
  rollDay();                               // 0. 跨天：消息数 / 点券账本日期归零
  if (tripped) return fail('⛔ 已达今日消息上限…');  // 1. 熔断
  await _throttle();                        // 2. 节流：与**上一次发包**至少隔 minIntervalMs
  if (++_todayRequests > config.dailyLimit) // 3. 本次是否越限 → 置 tripped
    return fail('⛔ 已达今日消息上限，已停止该账号今日任务');

  if (_guardBlocks(route))                 // 4. 危险路由：不可逆硬拦；收费路由交给准入层
    return fail('⛔ 危险操作已拦截：' + route);

  final decision = await admission?.before(route, body); // 5. 发包前点券/免费次数准入
  if (decision != null && !decision.allowed)
    return fail(decision.reason);          //    被拦 → 一包都不发

  final m = await session.send(route, body); // 6. 真正发包
  admission?.after(route, body, decision?.reservation, m); // 7. 结算预扣 / 对账
  _audit(route, m, ok);
  return m;
}
```

> **实现口径（与上面伪码一致，2026-10-25）**：① 顺序是**熔断 → 节流 → 越限判定 →
> 危险路由 → 点券准入 → 真发包 → 回包结算**；② `_throttle` 用**全局**最小间隔；
> ③ 掉落领取并发池仍是例外（§0 #8），不会被节流压回串行；④ 有 `spendAdmission` 时
> `guard.json` 的 `spendTicket` 不再一刀切拦截，而由准入层按当前策略决定（freeOnly 仍全拦）；
> `irreversible` 永远硬拦；⑤ 没有准入层的探针 / 单测路径才使用旧的回包事后对账。

**熔断（config，默认 800）**：只统计业务消息（`TYPE_DATA` + `REQUEST`/`NOTIFY`），不含心跳/握手/推送。正常日常约 120–160 条/天，800 ≈ 5 倍余量。触发后**停该账号今日任务 + 告警**，可配置 400/800/1600。实现就是一个 `int` 计数 + 一个 `if`。

---

## 7. 点券准入（现行架构）

目标：**自动任务不许在用户不知情时花点券**。

**设置模型（2026-10-26 用户定稿）**：设置里只有「**禁止使用点券**」开关（默认开）+
一份数值「**点券使用上限**」（默认 0）—— 点券判断只有一种：**允许消耗多少**。
预算与熔断走**同一个数**，不再有第二套阈值：

| 开关 | `RunService` 注入 `RequestGate.ticketLimit` | 效果 |
|---|---|---|
| 禁止使用点券 = **开**（默认） | `0` | 任何点券扣费都当场**硬熔断**（`tripped`，停掉该账号后续步骤） |
| 禁止使用点券 = 关 | `settings.dailyTicketLimit` | 累计超过上限才熔断（`0` 时同开档） |

`ticketLimit < 0`（`RequestGate` 构造默认 -1）= 不限制，**只给探针 / 旧单测**（零额外开销），
生产注入恒 `>= 0`。

### 7.1 第一件：UI 提示（零风险）

`assets/routes/guard.json`：

```jsonc
{
  "spendTicket": ["scene.activityHandler.calendarReSignIn", "...WithTicket"],
  "irreversible": ["connector.roleHandler.deleteRecord"],
  "notes": {
    "scene.activityHandler.calendarReSignIn": "日历补签（花点券）"
  }
}
```

- **键是路由名**（可机器校验），**中文说明放 `notes`**（仅供 UI 提示）。
- `tool/gen_guard.dart` 按命名规律（`*Ticket` / `_ticket`）+ 人工白名单半生成 → **人工 review**。
- 方案编辑器按此**标红**危险步骤；跑前弹一个总确认框（可关，设置里有「危险步骤二次确认」开关）。
- 条目必须存在于路由表且每条有 `notes` —— `test/tasks/registry_test.dart` 校验。

### 7.2 第二件：发包前准入（唯一业务实现）

`services/spend_catalog.dart` 是**路由分类唯一处**：免费 / 条件收费 / 明确收费。
`services/spend_admission.dart` 实现 `engine/gate.dart` 的 `SpendAdmission`：

1. **明确收费路由**（`guard.json`、`copyBuyCount`、`buyDungeonTreasureCnt`、
   `*WithTicket` / `*_ticket`）：freeOnly 直接拦；预算模式按目录单价预扣。
2. **刷图 `createSinglePlayerCopy`（条件收费）**：只有 `Dungeon.dailyCountMax` 有限且
   `consume_type=coin`、`consume_subType=ticket` 的关卡才在发包前读
   `scene.copyHandler.canEnterCopy {mid}`（偏差见 [DEVIATIONS.md](DEVIATIONS.md) #17）：
   - `200` → 免费可用，放行；
   - `500` 且确为次数用完 → 标记该关“今日免费次数已用完”，freeOnly **不转发 create**；
   - 其它 `500`（活动结束 / 战力不足）→ 也不放行，但不误标次数耗尽。
3. **免费请求**不预扣、不走预算；但回包若意外出现 `consume ticket`，
   `TicketLedger` 会记 gross 消耗并熔断后续收费入口（**回包对账兜底**）。

真服依据：`canEnterCopy` 返回 `500 次数已用完` 后，`createSinglePlayerCopy` 仍可能
`200` 并 `consume ticket ×100`（`pd_s3_15.log`）。所以 freeOnly 必须**发包前**拦，
不能等回包再算。

### 7.3 预算账本（底层能力，入口未开放）

- `services/ticket_ledger.dart`：每个账号一份，按**服务器日期**跨天清零；
  当天已花 / “意外消耗”标记落 `settings.ticketLedgers[accountId]`，应用重开不重置；
  `reserve` 预扣 → 回包 `settle` 按 `ticketConsumeOf`（gross consume）记实际消耗；
  失败 / 超时只 `release`，不猜扣款。
- 成本表拿不到（例如只有 `...WithTicket` 命名、没有统一单价）→ **fail-closed**。
- `SettingsRepo.spendMode` 默认 `freeOnly`；`RunService` 目前写死
  `allowPaid: false`，即使本地配置被改成 `dailyBudget` 也不会真的花点券。
- `dailyTicketLimit` = 「点券使用上限」（默认 0）；「禁止使用点券」开着时这格置灰、
  注入的是 0。
- UI 是两行、不带说明文字：「禁止使用点券」SwitchListTile（一眼看出启没启用）+
  「点券使用上限」数值（禁止时置灰）。

### 7.4 改动面

`engine/gate.dart`（准入接口 + 调用） + `services/spend_catalog.dart` +
`services/spend_admission.dart` + `services/ticket_ledger.dart` +
`services/save_state/`（当日消耗 / 免费耗尽标记，走 `mirrorRevision`）；
任务层不各自写点券判断。

---

## 8. 协议要点（Dart 移植对照）

### 8.1 帧格式

```
[type:1][len:3 big-endian] + payload
  bit0    = 路由压缩（服务端→客户端的推送；请求/响应走全量路由名）
  bit1-3  = 消息类型（0=REQUEST 1=NOTIFY 2=RESPONSE 3=PUSH）
  bit4    = deflate 压缩（payload 用 raw deflate）
```

### 8.2 握手

- 连上 TLS → 发 `handshake(sys={version,type})` → 收 `handshakeAck` → 收响应
- 响应 `sys` 含：`heartbeat`（60s）、`dict`（路由字典）、`code`
- **`code == 200` 即连接成功**

### 8.3 连接流程

```
1. [4399 登录] ptlogin → 从 Pauth 取 uid + 登录账号名 → user_auth  → 获得 token
2. [gate]      TLS → handshake → request('gate.gateHandler.queryEntry', {uid})
3. [connector] 新建 TLS → handshake → request('connector.entryHandler.auth', {uid, token, ...})
4. [进入档]    request('connector.entryHandler.entry', {index, ...})
5. [正常业务]  后续全部 ROUTE
```

### 8.4 端点

```python
PROD_HOSTS = [8 台正式服 IP]
GATE_PORT  = 3010
def sni_for(host): return f"g{host.split('.')[2]}.zm5.3304399.net"
```

### 8.5 关键实现差异（Python → Dart）

| 项 | Python（`tools/refimpl/`） | Dart 版 |
|---|---|---|
| 收包 | `request()` 阻塞收包，**不能并发** | `Stream` + `Map<int, Completer>` 并发 |
| 服务端推送 | **被丢弃** | 独立 `Stream<Msg>` 暴露给业务 |
| 心跳 | 只在请求时应答 | 独立 `Timer`（60s）+ 看门狗 |
| 重连 | `retries=6, gap=75` 退避 | **无重试**（P1） |
| 状态 | 线程 | 显式状态机 |

---

## 9. 测试分级

| 层 | 内容 | 跑法 |
|---|---|---|
| **L1 无网络单测** | `test/arch/` `protocol/` `engine/` `domain/` `data/` `tasks/` `services/` `ui/` | `flutter test`，**自动** |
| ~~L2 本地集成~~ | ~~测试服验证~~ | **整体删除**（见 ARCHIVE §B） |
| **L3 正式服** | `integration_test/`（**当前未创建**） | 正式服只用手工 / 接口级 `tool/probe_chain.dart`；禁止自动化发包 |

**黄金样本**：由 `tools/golden/gen_golden.py`（Python）生成字节 → 存 `app/test/fixtures/golden.json` → Dart 解码回放比对。这是 **「Python 作为校验工具」定位的落地点**（§12）。

交付判据：`flutter analyze --no-pub` 0 issue + `flutter test` 全绿 + `flutter build windows --release`。

---

## 10. 测试服清理决定（已拍板）

> 全部已执行：测试服相关内容与一次性探针已删除 / 归档。详见
> [ARCHIVE.md §B](ARCHIVE.md#b-测试服清理决定原-10)。

---

## 11. SWF 工作台与 tools 重组

### 11.1 独立 SWF 目录

SWF 工作台：**脚本进 git、数据不进**。目录详表（`swf/` 与 `tools/` 的分工、`paths.py` 的 `ROOT`/`SHARED`）见 [`WORKSPACE.md`](WORKSPACE.md) §2。
反编译命令与流程见 `swf/README.md` 与 `zm5-swf-update` skill；配置表提取见 `gen_gameinfo.py` 与 `zm5-gameinfo` skill。

### 11.2 `tools/` 分组

见 [`WORKSPACE.md`](WORKSPACE.md) §2.2。

**公共模块 `packages/zm5_shared/`**（2026-11-03 新增）：`app/` 与 `tools/route-sniffer/` 共用同一份实现，
只收「同一份事实被写了两遍」的东西 —— Pomelo 字节（包头 / varint / msgType / deflate / 编解码 / 包缓冲）、
路由字典、副本名表、脱敏名单。依赖方向**单向**：`zm5_shared` ← `app/`、`zm5_shared` ← `tools/route-sniffer/`，
反向由 `packages/zm5_shared/test/architecture_test.dart` 与 app 的 **A25** 两条测试钉住；
该包 `lib/` 不许 import Flutter，`dependencies` 段为空（只有 `dev_dependencies` 用 `flutter_test`）。
正文见 [`packages/zm5_shared/README.md`](../packages/zm5_shared/README.md)。

### 11.3 Skill 流程（正文 `docs/skills/`，`.opencode/skills/`、`.trae/skills/` 只留指针）

**流程正文的唯一出处 = `docs/skills/<name>.md`**；各 agent 工具的 skill 目录只留指针。另一个工具（Trae）的指针在同名 `.trae/skills/<name>/SKILL.md`。

| Skill | 职责 | 正文 |
|---|---|---|
| `zm5-swf-update` | 拉新 SWF → 反编译 → 版本比对 → 报告路由差异 | [`docs/skills/zm5-swf-update.md`](skills/zm5-swf-update.md) |
| `zm5-gameinfo` | 取当前配置包（cg1）并解析成配置表 JSON / 查当前版本 | [`docs/skills/zm5-gameinfo.md`](skills/zm5-gameinfo.md) |
| `zm5-game-ref` | 官方玩法名 / 路由 / 配置表 / 存档字段的查询入口 | [`docs/skills/zm5-game-ref.md`](skills/zm5-game-ref.md) |
| `zm5-dungeon` | 单人副本 / 扫荡的机制与实现入口 | [`docs/skills/zm5-dungeon.md`](skills/zm5-dungeon.md) |
| `zm5-route-sync` | 同步路由到 `tools/routes/routes_prod.json` → 生成 guard.json | [`docs/skills/zm5-route-sync.md`](skills/zm5-route-sync.md) |
| `zm5-protocol` | 协议黄金样本生成/回放 + Python↔Dart 对拍 | [`docs/skills/zm5-protocol.md`](skills/zm5-protocol.md) |
| `zm5-new-task` | 新增一个日常任务的脚手架 | [`docs/skills/zm5-new-task.md`](skills/zm5-new-task.md) |
| `zm5-test` | 跑 L1 测试 + 架构约束 | [`docs/skills/zm5-test.md`](skills/zm5-test.md) |
| `zm5-workspace` | 并行工作区 / 子 agent 协作流程（分派 / 审计 / 合并） | [`docs/skills/zm5-workspace.md`](skills/zm5-workspace.md) |

**opencode 指针硬约束**：`.opencode/skills/<name>/SKILL.md` 保留原样 frontmatter（`name` + `description`，opencode 靠它自动加载）——`name` == 目录名、`^[a-z0-9]+(-[a-z0-9]+)*$`；文件名 `SKILL.md` **全大写**；**不热加载，改完必须完全重启 opencode。**（正文一律只搬进 `docs/skills/`，不改写。）

### 11.4 完整配置缓存

按用户 2026-11-25 的要求，运行时下载并解析配置包内的全部表。每张表通过统一的 GameInfoService.table 读取，保留字典、数组、标量及循环引用。

| 项目 | 当前实现 |
|---|---|
| 下载和解析 | 下载完整 cg1 包，解析所有条目并核对声明的表数量 |
| 缓存 | data/gameinfo/v<版本>.bundle.json 和 state.json，只保留当前版本 |
| 旧缓存升级 | 缺少全量数量标记或数量不匹配时，同版本也会重新下载 |
| 后台解析 | 下载后的解析和加载在 isolate 中执行 |
| 失败处理 | 解析、编码或替换文件失败时报告原因，保留已有配置 |
| 生成表 | DungeonArea、DungeonRoute、DemonTowerBoss 由安装包提供 |
| 读取入口 | runtime.gameInfo.table('表名') |
| 历史子集清单 | hotTables 只供离线导出和旧调用方使用，运行时全量缓存不使用它筛选 |

道具名称、职业及月卡使用同一份配置数据。配置更新后，活动门控重载并通知日常页面。配置集成测试使用相同快照存储和读取服务，离线原包可通过 app/tool/prepare_test_config.dart 准备。


### 一期（全部 6 项已拍板）

| # | 功能 | 说明 |
|---|---|---|
| 1 | **基础日常** | 签到（每日/月度）、任务、成就、邮件、登录奖励、通用奖励 |
| 2 | **战斗类日常** | 每日任务、扫荡、体力购买、活动奖励 |
| 3 | **多账号与调度** | 账号分组、并发闸、限流、熔断、方案模板、代理池 |
| 4 | **社交与联盟** | 联盟捐献/福利、师徒（**好友已移除**） |
| 5 | **数据面板** | 今日/本周完成率、资产快照、趋势 |
| 6 | **Windows 后台** | 托盘、关窗到托盘、开机自启 |

**补充功能重点（用户拍板）**：先做**多账号规模化** —— 代理池、方案模板、编排引擎、数据面板。**限流与风控是编排引擎的内置职责，不可选、不可关。**

### 二期

- 花园、采集、副本、结算
- iOS 预留 → 实装（不编译、不测试）
- 好友（P-Backlog，按需）

---

## 14. 里程碑

> M0–M6 规划与完成情况见 [ARCHIVE.md §C](ARCHIVE.md#c-里程碑原-14)。

---

## 15. 风险清单

> R1–R9 见 [ARCHIVE.md §D](ARCHIVE.md#d-风险清单原-15)。

---

## 16. 交付物

| 类别 | 内容 |
|---|---|
| **代码** | `app/` Flutter 工程 |
| **资产** | `guard.json` · 黄金字节（`app/test/fixtures/`）· `props.json`；路由表在 `tools/routes/` |
| **文档** | `docs/DEV.md`（本文）· `ARCHIVE.md` · `STYLE.md` · `gen/README.md`（生成）· `gen/ROUTES.md`（生成）· `gen/features/*.md`（生成） |
| **Skills** | 流程正文 `docs/skills/zm5-*.md`（`.opencode/skills/zm5-*/SKILL.md` 只留指针） |
| **工具** | `swf/` 工作台 · `tools/{probe,caps,docs,golden,parity,refimpl,routes}` · `scripts/build.ps1` |
| **测试** | `test/arch/arch_test.dart`（架构约束清单）+ L1 单测 |
| **参考** | `tools/refimpl/`（Python 协议参考） |
| **产物** | `dist/windows/` 下可分发的 Windows 运行包（安卓包在 `dist/android/`） |

---

## 17. 拍板记录（决议存档）

> 历史拍板 #1–#44 见 [ARCHIVE.md §E](ARCHIVE.md#e-拍板记录原-17)。

---

## 18. 待确认 / 开工前置条件

> 见 [ARCHIVE.md §F](ARCHIVE.md#f-开工前置条件原-18)。

---

## 19. 重构路线：账号 ▸ 存档 ▸ 方案

> 已全部完成，见 [ARCHIVE.md §G](ARCHIVE.md#g-重构路线账号--存档--方案原-19)。

---

## 20–24. 外观 / 交互 / 全局工作区 / 三层模型 / 数据目录

> 已迁 [APP-ARCH.md](APP-ARCH.md)。

---

## 附录 A：现有资产清单

> 见 [ARCHIVE.md §H](ARCHIVE.md#h-资产清单与凭据处理原-附录-a) 与根 `.gitignore`。
