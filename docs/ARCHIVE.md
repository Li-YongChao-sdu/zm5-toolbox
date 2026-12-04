# 造梦西游5 · 一键日常 —— 历史决议档案

> 本文收纳从 `docs/DEV.md` 迁出的**历史拍板、已完成的阶段、偏差回写与资产清单**。
> **当前实现依据一律看 [DEV.md](DEV.md)**；本文只作追溯，不必逐条遵守。
>
> 内容来源：DEV.md v1.1 的 §4.1 / §10 / §14 / §15 / §17 / §18 / §19 / 附录 A。

## 目录

- [A. 代码文件架构偏差回写（原 §4.1）](#a-代码文件架构偏差回写原-41)
- [B. 测试服清理决定（原 §10）](#b-测试服清理决定原-10)
- [C. 里程碑（原 §14）](#c-里程碑原-14)
- [D. 风险清单（原 §15）](#d-风险清单原-15)
- [E. 拍板记录（原 §17）](#e-拍板记录原-17)
- [F. 开工前置条件（原 §18）](#f-开工前置条件原-18)
- [G. 重构路线：账号 ▸ 存档 ▸ 方案（原 §19）](#g-重构路线账号--存档--方案原-19)
- [H. 资产清单与凭据处理（原 附录 A）](#h-资产清单与凭据处理原-附录-a)

---

## A. 代码文件架构偏差回写（原 §4.1）

实现后对 §4 文件树的实际偏差，**以实现为准**。原编号有两行 #17，此处第二个改记为 17B。

| # | 偏差 | 理由 |
|---|---|---|
| 1 | `data/` 由 **drift → JSON 文件存储** | 无原生依赖、无 codegen，符合 P3「不引入额外模块」 |
| 2 | 设置并入 `SettingsRepo`，**不引入 shared_preferences** | 同上，1 个 map 足够 |
| 3 | `platform/` **不做条件导入**，用 plain `dart:io`（2026-10-05 起只剩 `capability.dart`，tray/autostart/notify 三占位随大扫除删除） | A3 仍满足；按 P3 不引插件（早期记为「缺开发者模式」，2026-09-30 已装 VS 2026 且 Release 构建通过，理由已不成立，决定维持不变） |
| 4 | **`ui/router.dart` 未做** | NavigationRail + IndexedStack 已覆盖 7 页切换 |
| 5 | 路由基线 **778 → 772** | 按 §10 移除 6 条好友路由 |
| 6 | `tool/` 只有 `gen_routes.dart` + `gen_guard.dart` | `check_routes` / `gen_golden` 未实现，黄金样本由 Python 产出 |
| 7 | Windows 产物名 **`zm5一键日常.exe`**（非 ASCII 文件名） | CMake **禁止非 ASCII target 名**（报 "reserved or not valid"）→ 拆成 `APP_TARGET=zm5`（真正 target）与 `BINARY_NAME=zm5一键日常`（只作 `OUTPUT_NAME`）。连带约束：`main.cpp` 无 BOM 且 `/W4 /WX` → 标题写 `L"zm5\u4E00\u952E\u65E5\u5E38"`、注释必须纯 ASCII；`Runner.rc` 靠 `#pragma code_page(65001)` 直写 UTF-8 中文。**遗留耦合**：将来加插件时 flutter 生成的 `generated_plugins.cmake` 会拿 `BINARY_NAME` 当 target 名而报错（当前插件列表为空，P3 不加，故不预先处理） |
| 8 | 账号页细化：左列（分组筛选 + ⚙分组管理 + 列表 + 底部添加）· 右列顶账号操作 · 三 Tab = 账号信息 / 存档 / 背包 | 2026-10-02 拍板 4 点；右列 800px 标题溢出随重做收口 |
| 9 | 空槽过滤：日常页树 / 批量页勾选 / 复制对话框只显 `status != 0`；存档 Tab 保留空槽但**置底淡显** | 拍板「空槽全过滤（存档管理除外）」 |
| 10 | 新增 `assets/props/props.json`（9253 项，17 张表）+ `services/props_catalog.dart` + 提取脚本 | 背包条目无名字，官方 `ItemVoManager.getPropConfigName` 按 id 前 2 位查配置表。提取链：入口页 → `v4740z.htm` → `gameresources_*.xml` → `cg1_*.swf`（fz bundle）。**SWF 更新后重跑脚本**再拷入 assets（脚本现归档于 `tmp/archive/`） |
| 11 | **「上次失败」全家删除**（2026-10-05 大扫除） | 删 `AccountStatus`、`lastRunOk/lastMessage`、`runs` 执行历史与 `EngineEvent` 死载荷、`NotifyService`、`platform/` 三占位、M4 骗人开关、`ZM5_LOGIN_SPIKE`、`LoginState.stale`、8 个死 util、TaskContext 预留字段等。不兼容、不留扩展点 |
| 12 | **登录过渡态 + 按钮对齐官方**（2026-10-05） | `connect()` 全程 `loggingIn → ok/failed`；账号页按钮曾改「获取存档」（已于 #16 改回「登录」） |
| 13 | **存档管理**（2026-10-05）：删除=官方 WarnBar 文案 + 输入「确认删除」四字 → `deleteRecord` → 200 本地清槽；最后一个存档入口即禁 | 动作序列对齐 `RecordMediator.as`（P0）。`deleteRecord` 已在 guard.json irreversible |
| 14 | **创建存档**（2026-10-05）：空槽 → 选职业（`careers.json` 8 职业）→ `createRecord` → 200 回包建槽；createRecord **不入** guard irreversible | 对齐 `CreateRoleMediator.as` / `CreateRoleModule.data` |
| 15 | **背包叫法与查名收口**（2026-10-05）：分类 chips 官方化（fairy=幻兽、card=妖王帖、rune=灵符…）；`props.json` 9216→9253；`nameOf(id,{step})` 支持 `id_阶` 查名与本体回退 | 分类名对齐 `ItemPart.getPartName` 等；SWF 更新重跑提取脚本 |
| 16 | **登录语义重做**（2026-10-10，推翻 #12/#25 按钮文案）：① `loginState/loginMessage` 改**纯运行时态不落盘**；② 删 `SettingsRepo.autoLoginOnStart` 与启动自动登录；③ 按钮改回**「登录」**；④ `connect({freshLogin})`：登录传真、刷新/执行传真 false 走 hadToken 快路径；⑤ `JsonRepos` 加登录态内存 overlay | 对齐官方 `GameData.isLogin` 内存态 + `OnLogin → Auth()` 首登必换 token（§17 #27）。⑤ 是「不落盘」与「会话内刷新」的交集解 |
| 17 | **P5 长连接登录 + 回包驱动镜像落地**（2026-10-10，拍板 §17 #29/#30）：① 新增 `session_registry.dart`；② `connection.dart` 加 `closed` 广播 + 心跳看门狗；③ 账号页在线按钮切「退出登录」、UI 直读 registry；④ `RunService` 接 registry（离线隐式上线、跑完不关）；⑤ Q4B 回包驱动镜像（`mirror.dart`）；⑥ afterStep 不再每步 entry；⑦ `AppRuntime.close()` 先 `registry.closeAll()` | 依据官方 `ConsumeItemCmd.as`/`GiveItemCmd.as`/`RequestProxy.updateSaveData`；存档格式增量只映射高置信桶、宁少改不错改 |
| 17B | **并发只到账号层**（2026-10-10 修顶号 bug）：① `runMany` 按账号分组，组内档位串行、组间过 `Scheduler`（limit = 同时跑的账号数）；② `JsonStore.save` 加串行链（防并发抢写 `store.json.tmp`）；③ `_runOne` 收尾 `putAccount` 包 try | 并发语义本应是账号级；测试先行：`run_service_test`（同账号连接不重叠）+ `store_test`（save 顺序 = 调用顺序） |
| 18 | **F1 收口 + 任务状态增量驱动 + 删每步 entry**（2026-10-10，拍板 §17 #31/#32）：① `JsonRepos.changes` 广播 + `accountsProvider` 转 `StateNotifier`，删 `refreshAccounts` 与 26 处手动调用；② 新增 `services/task_state.dart`（run-start entry 基线 + 回包增量 + 推送）；③ `GameSession.pushes` 接线；④ `pipeline` 加必传 `contextOf`，删 `_refreshContext`/`_buildContext` | 依据官方「两根柱子」（回包自带状态 + `onQuestFinish/onQuestNew` 推送，零全量拉取）。测试：task_state 13 + pipeline +2 + run_service +1 + repos_changes 2 |
| 19 | **退出登录回退凭据态**（2026-10-10 缺陷修复）：`accounts_page._logout` 断连后调 `AccountService.logout(a)`（凭据态 → none、经 `put` 落盘 overlay + 广播刷新） | 显式退出 = 未登录；非自愿掉线不降级（被顶号/网络断凭据仍有效） |
| 20 | **会话存档镜像（官方同构）：整档只在「进入档」读一次**（2026-10-11，拍板 §17 #33、§0.3）：① 新增 `services/save_state.dart`；② `SessionRegistry` 持有镜像 + 推送单点消费；③ `AccountService` 拆 `login`/`enterSlot`，删 `recordLoginSnapshots`；④ `RunService` 执行前 `enterSlot`，快照由镜像产出，删跑后 entry；⑤ UI 删背包「刷新」按钮 | 依据官方整档只读三处（选档进入/新建角色/断线重连），无手动刷新、无周期重读。测试：save_state 18 + account_service + session_registry + run_service + accounts_page |

---

## B. 测试服清理决定（原 §10）

**删除所有测试服相关内容**（`42.62.87.236` / `TEST_HOST`）。

| 对象 | 处置 |
|---|---|
| `tools/refimpl/client.py` 的 `TEST_HOST` 分支 | **删除** |
| 6 个纯测试服探针：`probe_ab` `probe_diag` `probe_shotgun` `probe_conn` `hs_exact` `scan` | **删除** |
| **4 个方法型探针：`step_hs.py` `step_req.py` `probe_cmp.py` `probe_iso.py`** | **保留并改指** → 正式服 gate `82.157.236.253:3010`，**只做握手（只读）**，加 `--live` 显式开关，**不加不跑** |
| L2 测试层（引用测试服的用例） | **整体删除** |

> **执行状态（2026-09-30）：已全部完成。** 6 个探针已删除；`client.py` 的 `TEST_HOST` 已移除。
> 4 个保留探针默认打印用法不联网，必须 `--live`。L2 层本就未创建。
> 好友路由已在 `app/tool/gen_routes.dart` 过滤，应用内生效 **772 条**。
>
> **2026-10-11 复核**：其余一次性探针已归档到 `tmp/archive/probes/`，`tools/probe/` 只留这 4 个。

**好友相关一并移除**（用户要求）：删 `social.socialHandler.*` 的 772/774/775/776/777/778；**保留**联盟与师徒，好友入 P-Backlog。

---

## C. 里程碑（原 §14）

| 阶段 | 内容 | 预估 | 出口条件 |
|---|---|---|---|
| **M0 技术验证** | SNI spike → 协议黄金样本 → 端到端登录 | 3–5 天 | 连上正式服 gate，`code == 200` |
| **M1 单账号** | 4399 登录 → entry → 4 个 Task 跑通 + 日志窗口 | 2 周 | 一键跑完 4 个日常，日志逐条显示成败 |
| **M2 多账号** | 并发闸 · 限流 · 熔断 · 方案 · 代理 · 导入导出 | 1.5 周 | 多号顺序执行无冲突 |
| **M3 UI 全量** | 7 页 · 数据面板 · 通知 | 1.5 周 | 全流程可用 |
| **M4 Windows 打包** | 托盘 · 自启 · 关窗到托盘 · 安装包 | 3 天 | 可分发的 `.exe` |
| **M5 iOS 预留** | 只做代码审查保证可移植，不 build 不测 | 2 天 | A1/A3 通过，无平台泄漏 |
| **M6 灰度发布** | 小号 7 天 | 持续 | 无风控异常 |

**M0-1 是最高优先级，也是唯一悬而未决的技术风险。** → **已于 2026-09-30 通过**（R1 消除）。

---

## D. 风险清单（原 §15）

| # | 风险 | 影响 | 缓解 | Owner |
|---|---|---|---|---|
| R1 | SNI 分离 / SNI 与自签证书握手失败 | ~~高~~ **已消除** | 2026-09-30 M0-1 通过（`code == 200`，145ms）；域名 SNI 与裸 IP 均能握手，服务端未强校验 SNI。降级方案：本地 TCP 中继或 ~50 行 FFI | spike |
| R2 | `ZLibCodec(raw:true)` 与 Python 字节不一致 | 中 | 比对黄金样本；不一致换 `package:archive` | M0 |
| R3 | 4399 登录验证码 / 反爬 | 中 | Cookie 复用、UA 固定；人工辅助首次登录 | auth |
| R4 | 服务端主动掐线导致号跑不完 | 中 | **暂不处理**（P1 无重试）；实跑观察后按 §0.1 追加单次重连开关 | 运行期 |
| R5 | 存档 blob 格式未知 | 中 | 仅影响面板丰富度；按已知 key 提取 | 后期 |
| R6 | 协议混淆/加密变更 | 中 | 黄金字节回归测试快速发现 | M0 |
| R7 | 触发风控（封号） | **高** | 只跑小号；限流内置；熔断 800；灰度 7 天 | 全程 |
| R8 | 存档含 PII/token，可能入 git | 中 | 输出统一落 `tmp/`（根 `.gitignore` 整目录忽略） | 提交时 |
| R9 | 硬编码凭据入库 | **高** | 环境变量读取，见 `tools/refimpl/secrets.py` | 提交时 |

---

## E. 拍板记录（原 §17）

| # | 问题 | 决定 |
|---|---|---|
| 1 | 技术栈 | **Flutter 3.x + Dart 3.x** |
| 2 | 功能范围 | **全部 6 项** |
| 3 | 补充功能重点 | **先做多账号规模化**；限流风控不可选 |
| 4 | 熔断值 | **默认 800**，可配置 400/800/1600 |
| 5 | 4 个方法型探针 | **保留并改指**正式服，只读握手 |
| 6 | 6 个纯测试服探针 | **删除** |
| 7 | SWF 反编译 | **独立目录** `swf/`，路径收口 `swf/scripts/paths.py` |
| 8 | 好友 | **移除**（保留联盟与师徒），入 P-Backlog |
| 9 | 测试服 | **全部删除**（含 L2 测试层） |
| 10 | 正式服测试 | **保留接口**，`@Tags(['live'])` 默认跳过 |
| 11 | Python 定位 | **协议参考 + 校验工具**，不跑生产 |
| 12 | 测试分层 | L1 自动（≥90%）· L2 删 · L3 保留跳过 |
| 13 | **重试** | **不做**。任务层与连接层都只试一次，日志显示成败 |
| 14 | **过度设计** | **禁止**。砍掉洋葱链/规则引擎/账本/令牌/Result 等 13 项，见 §3.3 |
| 15 | 文档落盘 | `docs/DEV.md` |
| 16 | 工程目录 | `app/` |
| 17 | iOS | 架构支持，不编译不打包不测试，预留 |
| 18 | 移动端后台 | 不开放，只 Windows 开放 |
| 19 | 游戏内嵌 | 不做（Ruffle 不支持 AIR） |
| 20 | **客户端对齐** | **新增 P0 原则**（2026-10-01）：登录/协议/路由实现先对照客户端源码，见 §0 与 §0.2；持久提示词落仓库根 `AGENTS.md` |
| 21 | **token 刷新路径** | **免密优先**（`user_auth` + `webCookies` 落盘），密码登录仅兜底 |
| 22 | **登录静默化** | 三级链：免密 → **隐身 WebView**（`HeadlessInAppWebView`）→ HTTP ptlogin；限流 → 询问式可见窗口；设置 `silentBrowserLogin` |
| 23 | **UI 三层模型** | **账号 ▸ 存档槽 ▸ 方案** 为顶级概念；rail 改「账号/日常/批量/设置」；日常任务按六族拆 ~20 单功能 |
| 24 | **「上次失败」删干净**（2026-10-05） | 执行结果字段/执行历史/占位开关/预留 API 全删，不留扩展点 |
| 25 | **登录按钮 → 「获取存档」**（2026-10-05） | 对齐官方动作名；`connect()` 补过渡态。（**已被 #27 推翻，改回「登录」**） |
| 26 | **背包分类叫法对齐官方**（2026-10-05） | 幻兽/妖王帖/灵符/真灵/精魄/宝符/天赋按官方 UI 文案修正 |
| 27 | **登录语义重做（推翻 #25）**（2026-10-10） | ① `loginState/loginMessage` **不落盘**；② 删 `autoLoginOnStart`；③ 按钮改回**「登录」**；④ `connect({freshLogin})` 首登必换新 token；执行路径保留 hadToken 快路径 |
| 28 | **P4 原则**（2026-10-10） | **新增 P4「通知收口，不另建感知」**：状态由谁改，通知就由谁发；禁止另建轮询/定时器/逐处手动刷新；确无通知可用才自建（注释写明依据） |
| 29 | **P5 · 长连接登录模型**（2026-10-10） | **推翻「执行完即断」**：点「登录」= 真正上线并保持长连接，按钮变「退出登录」，显式退出才断开；断线/被顶号状态如实回落；启动仍「未登录」（#27 不变） |
| 30 | **P5 实施四点拍板**（2026-10-10） | Q1 **A** 未登录账号隐式自动上线；Q2 **A** 断线状态回落等手动重登；Q3 **做**心跳看门狗（`2×heartbeatSeconds` 未收 `type=3` 判掉线）；Q4 **B** 一期就做回包驱动镜像 |
| 31 | **F1 收口：单点订阅取代逐处手动刷新**（2026-10-10） | `repos.changes` 广播 + `accountsProvider` 转 `StateNotifier`；`refreshAccounts` 与 26 处调用全删 |
| 32 | **任务状态增量驱动 + 删每步 entry**（2026-10-10） | 对齐官方「零全量拉取」：run-start entry 基线 + `onQuestFinish/onQuestNew` 推送 + 回包增量；新增 `TaskStateStore`；pipeline 每步经 `contextOf` 取快照 |
| 33 | **底座 = 通讯模拟的官方客户端；存档只在「进入档」读一次**（2026-10-11） | ① P0 重述；② 全量对齐官方存档模型（§0.3）：在场档镜像 + 进入档幂等；会话内只吃增量 + 推送 + 战力按需。**删除**背包「刷新」按钮、跑后收尾 entry、登录预读全部存档槽 |
| 34 | **P0 细化：默认对齐，允许有意的便利偏差（须登记）**（2026-10-11） | 为「一键日常 / 无人值守 / 本地便利」而**有意**偏离官方**允许**，但必须**先登记理由再实现**（§0「P0 偏差登记」）；**无意**的不一致仍是 bug、必须消除。约束：有意偏差不得伪造服务端状态、不得凭空多读服务端 |
| 35 | **架构重整一期（2026-10-11）** | ① **删账号分组**（`AccountGroup`/`Account.group`/`Plan.group`，旧档忽略下次写入即清）；② **存档/背包/槽位元数据/资产快照改会话内存、不落盘**（对齐官方，只落用户配置）；③ 导航五页（账号·日常·背包·批量·设置）+ 底部只读状态栏（账号·档·角色 Lv·在线），左栏 72px 带文字，去顶部 AppBar；④ 修复卡死：Shell **只挂当前页**（勿 IndexedStack 预构建全页 → 隐藏页真实 IO 撞 `runAsync`） |
| 36 | **三层模型：日常方案 / 一键方案 / 触发**（2026-10-11） | **配置**＝日常方案 `SlotPlan`（绑定存档，日常页只读**当前存档**）；**编排**＝一键方案 `Job`（`store.jobs`，一组目标 `{accountId,slot,planId}`，一期扁平、二期当"一组 actor"）；**触发**＝`Job.trigger`（一期恒 `manual`）。一键页「账号▸档▸方案」勾选状态 = 当前 Job 目标，勾/取消直接写回 Job（**撤 `SlotPlan.checked`**）。执行同账号串行·跨账号并发。定时/监控/联动/模板应用=**二期**，结构不返工 |
| 37 | **深色对比度 + 图标字体 + 一键页左栏列表**（2026-10-11） | ① 语义色由「固定中灰」改为**随明暗的 `Zm5Colors`（ThemeExtension）**，`context.zc.*` 取用，深色底小字 ≥4.5:1（P3 的**例外**：原「一套中间调」在深色不够）；导航栏图标颜色显式跟随明暗。② 图标字体**不做树摇**（`--no-tree-shake-icons`）：增量构建会发布**残缺子集** → 图标静默空白（实测 `backpack`/`rocket_launch` 等缺失）；③ 一键页改**左栏方案列表 + 右侧只读 + 保留配置对话框**（原下拉框→左列表） |
| 38 | **登录不弹选档 + 默认存档；步骤行两按钮**（2026-10-11） | ① 登录只上线（P5），**删「选择存档」弹框**（`pickSaveDialog`）；② 每账号可设**默认存档**（`Account.defaultSlot`，落盘）：登录后自动进入该档，未设则只置为当前账号并提示去「存档」选；③ 「存档」**成为账号页默认 Tab**，点档即进入/切换，**不用复选框**（歧义），行内用 `默认`/`当前` 徽章；④ 日常步骤行删「⋮」，改为**两个按钮**「参数配置 / 移除」（无配置项不显示前者），排序用拖拽手柄，**删「路由说明」**（`showRoutesDialog`/`StatusText` 已删） |
| 39 | **存档 Tab 去复选框 / 未登录整页提示 / 账号操作进列表项 / 拖拽把手收口**（2026-10-11） | ① `DataTable(showCheckboxColumn: false)`（点整行 = 进入，不用勾选框）；② 存档**全是「未探测」时整页一句「未登录 —— 点左侧账号上的「登录」读取存档」**，不铺未探测行；③ **编辑/登录/删除移到左列账号项**（图标按钮），删右列顶按钮，左列 256→320；④ 日常步骤行 `buildDefaultDragHandles: false`（关掉桌面端自带的 ≡ 把手，它压住「移除」） |
| 40 | **登录失败不再显示「已登录」（缺陷修复）**（2026-10-11） | 现象：点「登录」时 gate TLS 超时（原始 `SocketException`），徽章仍显示「已登录」。根因：`_mintToken` 换到 token 就置 `loginState = ok`；`connect()` 只 `catch (SessionException)`，原始传输层异常穿透 → 不回落。修复：`connect()` 补 `on Object` 兜底 + `_settleLoginFailed(freshLogin)`（显式登录路径把 `ok` 也收成 `failed`；后台路径保持 P-A-3 不降级）。测试：`account_service_test` + `accounts_page_test` 各 1 例 |
| 41 | **日常/一键 执行进度（任务框点亮）+ 一键扁平到「任务」层**（2026-10-11） | ① `EngineEvent` 带定位与结果（账号/档/方案/第几步/标题/成败；新增 `planStart`/`stepStart`，删 `accountStart`）；② 新增 `services/run_trace.dart`（`RunTrace`，`RunService` 订阅事件喂养）；③ 日常步骤行 + 表头亮 `运行中/已完成/失败/跳过` 与同源「已完成」小片；④ **一键目标列表扁平到「任务」一层**（分组头 = 账号·档 + 进度，行 = `[状态] 任务名 [方案名]`）；⑤ 共用 `ui/widgets/step_status.dart`。测试：`run_trace_test`(3) + `pipeline_test`(事件载荷) |
| 42 | **进度不再被「另一处执行」抹掉**（2026-10-11 缺陷修复） | 现象：跑完「一键」→ 再去「日常」单跑一个方案 → 回「一键」只剩一个账号有结果，另一个空了。根因：`RunTrace` 每次 `runStart` **整体清空**（两页共用同一份进度）。修复：**按方案保留最近一次结果**（`runStart` 只标记开始 + 记「本次涉及」集合；`planStart` 只重置该方案；`runFinish` 只收尾本次涉及的），条目带 `at` → UI 显示 `· X:XX` |
| 43 | **data 目录整理：store.json 拆成一类一文件 + 日志轮换**（2026-10-11） | ① `data/store.json`（混装 accounts/settings/jobs + 旧垃圾键 `groups`/`plans`/`snapshots`）→ **`data/store/{accounts,settings,jobs}.json`**（`JsonStore(path, keys:)` 只写自己的键，读入即丢垃圾）；② `SettingsRepo.save()` 取代 UI 里的 `runtime.store.save()`（分文件后不能写错文件）；③ `Logger.attachFile` 加 **2MB 轮换**（`zm5.log` → `zm5.log.1`）；④ `build.ps1` 保留 `data\store\`。**不做旧布局兼容**（开发期拍板）：旧 `store.json` 直接废弃、无迁移分支，本机数据已手工拆分。测试：`store_test` 分文件过滤 + 坏文件只留一份 |
| 44 | **`loginState` = 登录尝试结果（不再是「凭据态」）**（2026-10-11 缺陷修复） | 现象：点「登录」后一直显示「已登录」，只在失败时才变「登录失败」。根因：`_mintToken`/`refreshToken` 一换到 token 就置 `ok`，而后面还要连 gate/connector。修复：换 token 只换凭据（token/uid/cookies）**不置 `ok`、不写 `lastLoginAt`**；`ok` 只在 `_markLoginOk`（真连上）收。凭据有效性改用 `Account.canConnect` 判断（`failed` 后凭据可能仍有效，下次直连）。测试：`account_service_test` 「freshLogin 期间 = loggingIn」+ refreshToken 不改登录态 + 换 token 后连接失败 = failed |
| 45 | **构建产物 / 临时文件 / 用户数据三层分离**（2026-10-12） | 现象：日志每次启动都刷「当前配置 V47.5（资源 20261008）」——正常只该在真更新时出现。根因：Flutter 运行时包（`flutter_assets`/`app.so`/`icudtl.dat`）与用户数据同在 `data\`，而 `build.ps1` 只 stash `data\store` + `data\logs`，**每次重建把 `data\gameinfo\` 快照删掉** → 启动读不到 `state.json` → 全量重下。修复：① Flutter 运行时目录 `data` → **`runtime`**（`main.cpp` `DartProject(L"runtime")` + `CMakeLists.txt` `INSTALL_BUNDLE_DATA_DIR`，两处硬编码同步改）；② `build.ps1` 删掉 stash 特技，规则简化为**「删 `dist\` 下除 `data\` 以外的全部」**（附带清一次旧布局残留在 `data\` 里的产物）；③ 写盘暂存统一进 **`data\tmp\`**（`JsonStore(tmpDir:)`/`GameInfoStore(tmpDir:)`，`bootstrap` 启动整目录清；`main.dart` 崩溃兜底文件改落 `data\logs\`）；④ **WebView2 用户数据钉死 `data\webview2\`**（新增 `platform/webview_env.dart` 单例，隐身页与可见页共用一个环境；**cookie 必须同环境读**，否则插件走默认环境、轮询永远读不到 `Pauth`）。**不采纳**：把 3 个 DLL 挪进 `runtime\`（load-time 静态导入，要 `/DELAYLOAD` + `SetDllDirectory`，又是一张易漏的白名单）、扁平化目录（分层 = 删除/备份/敏感度边界）、合并 `tmp`/`gameinfo`/`webview2`（三种删除代价）。验收：连构两次，第二次启动日志 = **「配置已是最新 V47.5」**；`data\` 下只剩 `store/logs/gameinfo/tmp/webview2`。测试：`store_test`(2) + `gameinfo/store_test`(2) + `platform/webview_env_test` |
| 46 | **刷图 = 照「主线地图流程表」走链；勾选框只给真有额外分支的关**（2026-10-12） | ① 新增生成物 `app/assets/gameinfo/DungeonRoute.json`（生成器 `swf/scripts/gen_dungeon_route.py`，依据 = 地图 `.tmx` 的 `Gateway.bId` + `Dungeon.finishBId`；机制/统计见 `MAP-REF.md §3.1/§3.3/§5.1`），登记在 `cg1.dart` 的 `generatedTables`（**只吃内置 baseline、不进线上快照**，`service.dart` 加载并在快照刷新时保留）；② 刷图每轮改成**按路径**跑：逐关 `createSinglePlayerCopy` + 领掉落，**只有最后一关** `finishSingleCopy`（官方走 `bId>0` 的门**不结算**当前关：`ExitBattleServerCmd.as:56-60`）→ 新增 `BattleSim.run(finish:false)`、`lib/battle/dungeon_route.dart`；③ 勾选框文案 = 「**刷隐藏关**」（动作 = 每轮再走一遍 `extra`），**只在流程表里有 `extra` 时显示** → **精英/噩梦不再显示**（推翻本文件 §17 早先按 `Dungeon.fromId` 判的老做法）；④ `extra` 只存一条 —— `14 施雨台` 取「BOSS 死」门那条 `[1009,1010,1008]`，另一条 `[1009,1011,1008]` 留档 `MAP-REF §5.1`。测试：`dungeon_route_test`（解析/拆路径 + 生成物不变量）+ `dungeon_run_test` 「额外分支（流程表驱动）」(5) |
| 47 | **掉落里的「地图内临时道具」不进背包**（2026-10-12 用户指出 + 修正） | 现象：背包里多出 `101014001~004`（萝卜/蟠桃/蓝瓶/蓝壶 = 回血/回蓝补给），真实游戏里没有。根因：官方捡到 `Prop.propType==1014` 的**在地图里本地吃掉**、`onSyncFinish({code:200})` 直接 return、**不发请求**（`PickUpDropItemCmd.as:83-117`），而我们对 `drops[]` **逐件全发** sync → 服务端当普通道具发了。修复：`claimDropsSync` 加 `claimable` 过滤，`BattleSim.run(claimable:)` 透传，刷图与探针都跳过 `isMapTempDrop`（**只普通/精英这条链**；噩梦共享宝箱百分百不出临时道具——用户确认，不加过滤）。判定**不查表**：`propType` 就嵌在 9 位 id 第 3~6 位（核对 `Prop` 表 2225 行 → 2221 吻合，4 个例外与 1014 无关；`Drop` 表 1003 个 id 里 1014 的只有 `101014001~004`，全吻合）。顺带查清：`DropIndex` = **条目在 `drops[]` 里的下标**（`LevelDropVo.as:54-62`，不是那个小写 `index`），服务端据此定位到具体一件；官方对**经验/灵力/宠物经验也发 sync**（`DropItemCmd.as:42-52` 自动捡），`getIsXP()` 是死的；`MissonCompleteCmd` 里那次 `syncDropInfo{res:true}` 是**死代码**（`delayCall` 无人调用）。真服验证（`--via-sim --mid 5`）：临时道具 `12/7/18/16` **一件不变**，真道具 +4/+2/+3/+1，经验 +1844、灵力 +500。测试：`drops_test`(4) |
| 48 | **掉落领取改成「按拨铺在战斗时长里」**（2026-10-12 用户要求） | 现象/诉求：原来 `create` 一回来就把整关 sync 全发完（`14 施雨台` 一次 160+ 请求），不像真实战斗；要求"按怪物出现的时机发、同一拨怪死亡时间接近（同一波 AOE 打死）"。做法：① 认清回包 `drops[]` **按怪连续排**、每条 `index` = **这只怪第几次死**（`14` 三个怪 `0..2/0..17/0..14` 正好 = `monsterNum = 3;18;15`）→ **「一拨」= 同一个 `index`**；② `groupDrops()` 按 `index` 分组（组内保持回包顺序、`dropIndex` 仍是数组下标），各拨按击杀顺序**均匀铺在整段战斗时长**：第 `i` 拨在 `(i+1)/N × 90%`（末拨 90%，留 10% 走门/结算）；③ `BattleSim.run(dropTiming:)` 默认 `spreadByWave`（掉落领取排进**与"到点用道具"同一条时间线**），`atOnce` 保留为诊断用；④ `claimDropGroup()` 抽出来，`claimDropsSync` = 当作一拨一次领完。测试：`drops_test` 按拨分组/`waveAtPct`/组内 `dropIndex`(3) + `battle_sim_test` 铺开时序与 `atOnce`(1) |
| 49 | **掉落领取：限并发 8 + 离开关卡前排空**（2026-10-13 用户要求验证） | 现象：日志里 `syncDropInfo → 500 无效的领取奖励` 97/561（**真丢**）。根因（日志实证）：**服务端在"进下一关"后不再认上一关的领取** —— 我们把一关压成 3 秒，171 件的串行领取要 ~23 秒，队列没发完就 `create` 下一关了。做法：① `claimConcurrency = 8`（**有意偏差**，登记 `DEV.md §0` #8：官方串行只是因为"不需要快"，每件 `index/key` 互不依赖）；② `run()` 在 `finishSingleCopy` **之前** `await _queue` 排空。**真服验证**：串行+排空 = 0 失败/~27s；**并发 8+排空 = 0 失败/~6s**，道具 +5/+4/+1、灵力 +500、经验 +1844、临时道具不变。测试：`battle_sim_test` 「限并发」+「finish 必须在排空之后」(2)。探针新增 `--claim-concurrency N`。 |
| 50 | **宝箱池按回包刷新 + 任务日志给"获得物"（规则）**（2026-10-13 用户反馈） | ① **宝箱数不刷新**（刷完噩梦仍显示 2，重开才 1）：根因 = 客户端 `E8998/E8992` 开箱后都调 `EveryDaySetting.initData(param1)` —— **`getDungeonTreasureDrop` 的回包自带顶层 `dungeonTreasure`**，官方整块并回本地；我们只读进档快照、从没并过 → `save_state.applyResponse` 补 `dungeonTreasure` 合并（官方 `setDataOther("dungeonTreasure")`）✓（测试 `save_state_test`）。② **任务日志给获得物**（**规则已写入 `AGENTS.md`，优先级不高**）：`TaskContext.request` 单点收口 → `gainsOfResponse`（认 `give`/`items`/`rewardItems`，**不认** `drops`/`drop`）补一行 `获得：…`；刷图例外，自己汇总报 `刷图获得：…`（`BattleRunResult.gained` 逐件累计），进度条标签也带上"已领 N 件"。工具 `lib/tasks/gain_log.dart`（单测 2）。 |
| 51 | **刷图：「刷图时间」= 一轮（整条链）的总时长 + 默认 5/0/1**（2026-10-13 用户要求） | 现象（真机日志）：设定 5 秒实际 12.5s/24.3s —— `clearSec` 被当成**每关**时长，两关链就 ×2，再叠加领取排空与进本/结算往返。做法：① `clearSplitFor(clearSec, 关数)` 把一轮摊到链上每一关（`5`+`13→1007` → `[3,2]`），实跑再按**已超支秒数**扣后面几关（网络往返也算进这一轮）；② 每轮日志给一行 `刷图第 i/N 轮 A→B：用时 X（设定 Ys），领 Z 件`（秒表实测，误差可核对）；③ 默认值 `clearSec 30→5`、`jitterSec 5→0`、`intervalSec 0→1`（用户指定）。刷图中途不逐件报掉落（`TaskContext.quietGains`），进度条 = **这一关**打到哪了（进本→打图→领奖→结算）。测试：`dungeon_run_test` `clearSplitFor` + 「整轮≈设定」（3 关链 3 秒，老行为是 9 秒）。文档：`archive/DUNGEON-PLAN.md §3/§16.0.4`。 |
| 52 | **领取慢的真因：队列"每拨串行"→ 改共享并发池**（2026-10-13 用户追问） | 用户问"领取不是异步的吗，为什么这么慢"。真机日志 08:47 那次：第 1 关 196 件、逐秒 8/33/40/26/32/20/20/17 ≈ **28–40 件/秒**、光发完 ~7s → 3 秒的关跑成 7 秒（整轮 8.7s / 设定 5s）。根因：`_enqueue` = `_queue.then(...)` **把"每拨"串成一根链** —— 一拨 11 件、并发 8 要 2 个批次，且拨与拨排队 → 同一时刻只有一拨在发（有效并发 ~3–4，不是 8）。修法：`_pending` FIFO + `_pumpClaims()` **共享并发池**（最多 `claimConcurrency` 件在飞、跨拨也并行、FIFO 保序）→ 理论 ≈ 196/8×100ms ≈ 2.5s，塞得进 3 秒窗口。另：`201 在线背包空间不足`（背包满）不再算"领到" → 新增 `claimsRejected`，日志 `刷图获得（共领 N 件，被拒 M 件）`（真机那次 6 件被拒＝真丢）。测试：`battle_sim_test` 新增「**跨拨**也并行」（4 拨 × 3 件、并发 8 → 峰值必须 > 3；老实现只能 3）。文档：`archive/DUNGEON-PLAN.md §16.0.5`。 |
| 53 | **领取并发做成设置项（默认 16）**（2026-10-13 用户要求） | ① 设置页「执行」组新增**「掉落领取并发」**（1–64，默认 **16**）→ `SettingsRepo.dropClaimConcurrency`（落 `settings.json`）；`kDropClaimConcurrency` 也改 16（单一事实来源，`store_test` 断言两处相等）；② 链路：设置页 → `RunService.runPlan(dropClaimConcurrency:)` → `TaskContext.dropClaimConcurrency` → `DungeonRunTask` 建 `BattleSim(claimConcurrency:)`；③ 探针不给 `--claim-concurrency` 时**读设置**（与 App 同口径）。**风险**：真服只验过 8（0 失败），16 待验（`probe_dungeon --via-sim`）。测试：`store_test`（默认值 + 与常量一致）、`pipeline_test`（注入到 ctx）、`dungeon_run_test`（在飞 ≤ 设定）、`shell_test`（设置页能改并落盘）。文档：`DEV.md §0` #8、`archive/DUNGEON-PLAN.md §16.0.3/§16.0.6`。 |
| 54 | **两个缺陷：设置开关弹回 + 游戏更新后配置表不再自动更新**（2026-10-13） | ① 开关弹回：`SettingsPage` 是 `ConsumerWidget`，改了值 Provider 通知的是**别的** widget，`checked` 永远读旧快照 → 改 `ConsumerStatefulWidget` + 每次改完 `_changed()`（数字框只在提交时 `commit`，否则重建丢焦点）；② 自动更新失效（游戏升到 v47.6 后）：入口页文件名带**不透明后缀**（`v4760x.htm`、`v4550d/z.htm`，21 个样本无规律，后缀有时干脆没有），老正则取不到版本 → `parseGamePage` 改 `v(\d+)[^./?#]*\.htm` 取**最大**版本号（后缀整段当尾巴，**当版本解释必错**）；③ 顺带查出**第二个隐形 bug**：`_HttpClientConnection` 的 keep-alive future 被闭包捕获 → 走真网络时 `Isolate.run` 报不可发送（假网络复现不出来）→ 隔离体入口提到顶层 `_parseTablesInIsolate`（只捕获 `bytes`），并加架构规则 **A4**。文档：`GAME-REF.md`（入口页后缀）、`swf/VERSION`。测试：`settings_page_test` + `version_test` + `arch_test`(A4) |
| 55 | **活动副本 = 通用 tab；首个任务「登高采菊」（重阳节）**（2026-10-13） | ① `Activity id=2066`「登高采菊」（2026/10/9–11/1，`FunctionOpen id=20 gameHighJump` 需 10 级；模块 2018 就有、每年复用）；② 任务 = `beginClimbHigh {}` → `endClimbHigh {score}`，**只跑免费次数**（`ClimbHigh.freeNum=3`），**不碰点券那条**（`beginClimbHighWithTicket` 在 guard 里标危险）；③ 日常页右栏**第三个 tab「活动副本」**（通用容器，`isActivity` 的任务按 `category` 分小标题，**不再一任务一 tab**）；④ 元数据**两个注册表都要写**：`tasks/registry.dart`（执行）+ `tasks/service/daily_registry.dart`（UI）；⑤ **真服验证**（`tool/probe_climb_high.dart --play`）：`beginClimbHigh` → code 200、`climbFreeNum` 0→1；`endClimbHigh {score:100}` → code 200、`give 101022013(黄菊)×10`（合 `perItem` 阶梯，**服务端不校验分数**）；⑥ `ClimbHigh` 进 `hotTables`（`cg1.dart` + `gen_gameinfo.py` 同步）并把该表打进 `assets/gameinfo/`（否则状态标签与任务都读不到表）。测试：`climb_high_test` + `daily_page_test` + `registry_test` |
| 56 | **参数弹窗：拖动条 → 输入框；状态标签必须写明「还剩几次」**（2026-10-13 用户反馈） | ① 数字参数**不用 Slider**（难点中、易手抖）：改 `TextFormField`（右对齐 + 数字键盘 + 超范围 clamp + 框下写「范围 a ~ b」）；② 弹窗重做：标题下加任务说明、参数装进圆角卡片（**必须用 `Material`**，否则里面的 `SwitchListTile` 触发 Flutter 断言）、按钮统一圆角与最小高度；③ 「可执行」太笼统 → 新增门槛规则 **`climbHighFree`**（`task_gate_rules.dart`），`detail()` 直接给 **「今日剩余 2/3 次」**；免费次数跑完 = **已完成**（不是「不可执行」），一条都没跑却没次数才报原因，且**不自动转点券**；④ 顺带修：`climbHighConfig` 不再要求 `perItem`（它只影响日志里的预计值，**不该让「算不出剩余次数」被文案字段连累**），任务与规则共用 `climbHighFreeState`。测试：`param_dialog_test`(4) + `executability_test`(4) + `baseline_assets_test`(2，热表必须都打进包) |
| 57 | **背包容量查询：底层同构实现 → 上层任务/状态都能用**（2026-10-13 用户追问日志 → 查源码 → 用户要求「做完整」） | 事故（真服 17:07，账号 test/档0）：`beginClimbHigh → 200`（**服务端在这一步就扣当日次数**）→ `endClimbHigh → 500 道具背包空间不足` → 我们**照样把 3 次全跑完**、0 收益。**查明官方是「客户端本地算 + 开局前拦」**（`GameHighJumpMediator.as:31` `if(proxy.getHasEmptyBag([itemId]))` 才 `start({})`；`RequestProxy.as:309` → `BagModelManager.getHasEmptyByItemIds(:827)` → 按 `PropVo.isConsume` 拆两袋比容量（:137-138）→ 不够就 `alert` 弹提示、**一条包都不发**）。分层落地：① **底层** `battle/bag.dart`：`BagClass`/`bagClassOf`（读 `Prop.isConsume`，剥 `<id>_<step>` 后缀）、`bagUsage`（拆合并桶 `info.bag.item`，比 `itemBagMax`/`consumablesBagMax`）、`bagRoomFor`（**官方同构**：已在包里的堆叠不算新格，不够则用**官方 Tips 原文** 419/420「消耗品/材料背包需要预留N个空格子」，顺序同官方）；**判断不了一律 null**（没 bag / 缺表 / 有 id 认不出）→ 上层照跑，不猜；② **配置**：`Prop` **升为热表**（`cg1.dart`+`gen_gameinfo.py`+打进 `assets/gameinfo/`，1393KB JSON / 62KB LZMA / 解码 ~19ms，用户批准）；③ **上下文**：`TaskContext.bagRoom`（引擎注入）+ `SlotInfoRef.bag`（状态规则能读）；④ **上层**：任务元数据新增 `TaskInfo/DailyTaskInfo.bagRewardIds` → 引擎逐步执行的**运行期检查**（`engine/pipeline.dart` `_bagSkipReason`，判定挂在**运行期存档镜像**上）→ 放不下就 `⏭ 跳过` 这一步并写明原因（`背包已满：材料背包需要预留1个空格子`）。**先做成可执行性规则，后按用户拍板改成运行期检查**：规则是给清单**预先标状态**的、且吃进档快照，而「背包满」是**运行那一刻**的环境条件（同一次运行里前面的刷图步骤可能把包装满）；⑤ **公共层收口**：`TaskContext.aborted`（`isBagFullError`，认 code=500 文案 / 刷图 201）→ 置位后 `request()` **不再发网络请求**、回中止哨兵，任务既有的「这一包被拒就收尾」自然停手（原来"该不该停"要每个任务自己判 —— 就是 17:07 事故的根因）。**它是否会被触发**：规则/运行期检查成立时**不会**；两种情况下会 —— (a) 判不了（没带 bag / 缺 `Prop` 表）→ 按"不猜"照跑；(b) 判定没覆盖到的服务端规则。所以它是**兜底**，不是重复。⑥ **奖励声明做成三态 + 测试强制**（用户要"尽量做到最好"）：`BagRewards.items/none/deferred`，**漏声明直接红**；`items` 的 id 必须 9 位且能在 `Prop` 表查到（声明了却判不了 = 伪装成有保护，比没有更糟）；`deferred` 清单冻结（8 个：掉落/抽卡/邮件/黑市/领取类），新增必须有意为之。**官方机制查证**：`BasicView`:856 + `RequestProxy`:309 的 `getHasEmptyBag(ids)` = 判（`BagModelManager.getHasEmptyByItemIds`:827）→ 弹 `Tips` 提示 → 拦；约 12 个模块在用，**弱点是靠调用点自己记得调**（登高采菊传 8 位 id → 判不动），我们补的正是这一环。**两次纠正**：(a) 一度用「`item` 合并条数 ≥ `itemBagMax`」判满，报出「67/48 超 19 格」—— 错比（合并桶 vs 单袋容量），会**误拦**；(b) 归类字段最初只查 `Prop` 表，对源码后发现官方 `initItemBag` 读的是**归档条目自带的 `isConsume`**（`VoBasic.buildFromObject` 逐键拷贝），改为**条目优先、Prop 兜底**（真服逐条比对 67 件 **0 处不一致**：材料 48 / 消耗品 19）。**真服验证**（探针走同一份底层代码）：`材料 48/48（余 0） · 消耗品 19/25（余 6） → 奖励 放不下 ❌ 材料背包需要预留1个空格子`，与当初服务端报错吻合。另查明：**官方这道守卫对登高采菊实际判不动**（`ClimbHigh.itemId` 是 8 位、客户端查表只认 9/11 位）→ 官方自己也会先扣次数再被服务端拒；我们把它的**意图**落实对了。测试：`bag_room_test`(15) + `task_context_test`(3，公共层中止/普通失败不中止/201) + `pipeline_test`「运行期背包检查」(4：跳过不发包 / 放得下照跑 / 判不了照跑 / 没声明奖励不问) + `climb_high_test`(公共层中止) + `baseline_assets_test`(2) |
| 58 | **删掉「干跑（dryRun）」**（2026-10-13 用户拍板） | 现象：用户报"任务提示执行成功、用时 0s，列表却还是绿色可执行" —— 真因是 `settings.json` 里 `dryRun:true`（当年那个"开关弹回原位"的老 bug 让它被打开后关不掉）。**为什么删**：① `RequestGate` 的干跑是**伪造 `{code:200}` 回包**（`gate.dart`）→ 每个任务都以为自己干成了、邮件报"无邮件"、状态永不变 → 直接违反 P0「不伪造服务端状态」；② 它当年的用途（新任务第一次跑，先看会发哪些包）已被 `tool/probe_*.dart`、协议 golden、路由表覆盖；③ 落盘设置 + 假成功 = 纯脚枪。**删掉范围**：设置页那一行、`RequestGate.dryRun` 分支、`run_service` 的「（干跑）」与传参、`SettingsRepo.dryRun`、以及相关测试（`gate_test` 两例改用"危险路由被拦截"覆盖 `onResponse` 不触发；`settings_page_test` 换样本开关；`store_test` 去掉断言）。文档：`DEV.md §1 流程图 / §6 请求管线` 去掉干跑那一档。**要"不发包"就别点执行**（UI 本就标着可执行/已完成）；真要预演，另做"只列路由不碰 gate"的诚实版本。 |
| 59 | **进度样式统一（D 风格，只进日志）+ 通用参数弹窗改紧凑横排**（2026-10-13 用户拍板） | 现象：合并后进度有**三套写法**（`textProgress` 的 `[███░░] 3/7`、`dungeon_run` 自拼 `…（42%）`、`BattleSim` 只给比例 → **时间型根本画不出来**）；通用参数弹窗全是**通栏输入框**（用户："太丑"）。做法：① 进度收成**一种** —— `core/progress_bar.dart` 重写为 D 风格：`barText`（`▰▱` 细条，默认 6 格）/ `clockText`（`m:ss`，≥1h 才带小时）/ `progressLine`，形状 `刷图 3/10 · 打图中 0:12/0:30 ▰▰▰▰▱▱`（**数字在前、条在最后** —— 复制/`grep` 时数字最好认）；**只在日志里显示**（不加固定行、不恢复图形条 —— 用户明确"不用考虑收起"）；`BattleSim.onProgress` 从 `(fraction, phase)` 改成 `(fraction, elapsedSec, totalSec?, phase)` —— **给得出总时长才画时间**（领奖按件数走 → `已用 0:35`，不编造比例）；`dungeon_run` 一行同时给"第几轮/共几轮 + 本轮 已用/总时长 + 阶段 + 细条"，节流仍是同阶段每 25%；`climb_high` 改用同一函数（`登高采菊 3/5 ▰▰▰▱▱`）。② 通用参数弹窗（`showParamDialog`；**不是刷图 tab 那个编辑器**，那个已被用户认可、不动）数字参数改**紧凑横排** `label [ 74px 框 ] 范围 a ~ b`（照主程序刷图编辑器配置区的语言），不再是通栏 `TextFormField`；choice/bool/consumptions 维持原样。测试：`progress_bar_test` 重写（8 例）、`dungeon_run_test` 改断言（含"不许再出现 `%` 老写法"）、两份 `param_dialog_test` 全绿。交付：analyze 0 + **650 测试** + Windows release + apk debug。 |

| 60 | **刷新链根治：存档变更「改了一定通知」+ 与账号表分道**（2026-10-17 用户报「UI 刷新不及时」，要求架构层根治） |现象：领完邮件后邮件任务仍显示「可执行」、黑市买空仍显示可买 —— 要等下一次别的动作才被"顺带"刷新。**根因**：通知发不发由**每个写点自己汇报**一个 `changed` 布尔决定，而面板事实更新（`_applyPanel` 返回 void）压根进不了那个账本 → **一条通知都不发**；而且漏报是**静默**的（编译 / 测试都不报，只能靠人记得写对）。**决定**：① **删掉 `changed` 自报账本** —— `applyResponse` / `applyPush` / `enter` / `leave` / `setPanelFacts` 一律经写入收口 `SaveState._bump()`（版本号 `revision` +1 + 无条件通知）；② 组合根新增 `mirrorRevisionProvider`（唯一消费 `registry.mirrorChanges`），读侧（日常页 / 背包页 / 时光能量 / 提醒）`ref.watch` 版本号；③ **存档内容不再借道账号表** —— `AccountsNotifier` 只管 `repos.changes` / `registry.events`（过去每收一条回包就重读全部账号）。**讨论过并否决**：按「每种数据一份模板 + 注册表分发」做合并的插件化方案 —— 治不了"通知"这一半，与 DEV §0 **P3**（不用插件框架 / 通用规则引擎）冲突，且回包形状本就不统一（背包一条回包四种形状、黑市按路由后缀分活动/普通），硬套必然开特例口子。**代价与实测**：会产生少量"其实没变"的通知（5 次/秒口径下 `sync_bench` 新段 **A2 = 2µs/次**，可忽略），换来的是**漏报在结构上不可能**。**防回潮**：架构断言 **A19**（`mirrorChanges` 只许「权威源 + 组合根」两处）。测试：`save_state_test`（面板事实回归 + 一律通知） + `repos_changes_test`（分道断言） + `arch_test` A19；基准 `sync_bench_test` 新增 A2 段。 |

| 61 | **精英日常任务 = 只接取 + 领取，不打副本**（2026-10-30 用户拍板） | 需求：日常 tab 的「精英××」系列要做成后台任务（类比活跃度）。**用户明确「不需要打，只需要领了然后后台等待完成的标志」**，所以本任务 `run()` 只做两件事：领 `status==2` 的、按名额接新的 —— **不模拟战斗、不占精英关每天 2 次**（通关交给刷图或手动）。机制依据：`TaskType` 里 `label==2` 共 77 条（**不能按 `taskClass` 抓**，另有 6 行 `taskClass==2/label==4`），每条绑一张精英关（`perDungeonId`）、`targetNum=1`；每天可接 `VIP.dailyTaskAccNum − everyDaySetting.dailyQuestCnt`；路由 `acceptQuest {qId}` / `commitQuest {qId}`；「能接哪些」是客户端按 `等级 + 前置已领 + 该关已通关 + 活动窗 + 未接过` 算的（`TaskManager.extractTask`）。**取舍**：① 只接「今天还剩次数」的关（接了当天也完不成）；② 接取顺序关号从高到低（奖励随关号变大）；③ 后台 `waitClaim` + `isFinished`，不排时刻、只等 `存档变化/结算/登录/回前台`（通关推送 `onQuestFinish` 一到就领）。**名额记账**：`acceptQuest` 回包不带 `dailyQuestCnt` 时本地 +1（官方 `TaskProxy.updateDayNum` 的镜像版），否则同一天第二趟会按旧名额重复接 → 服务端拒包。**未实测**：`acceptQuest` 没在真服跑过，被拒会按失败报原因，不静默。文档 `docs/mech/elite_daily.md`；测试 `elite_daily_quest_test`(17)。 **同日修正（1.70.1）**：用户否掉 ② 的「自动补满」——接哪几条改成**手动勾选清单**（一列、无优先级、只列现在真能接的、今日名额勾满即禁勾）；同时删掉 `isCompleted` 里读 `ctx.stepParams['accept']` 的写法（右侧 `taskCatalog` 上下文该字段恒空，等于拿一个读不到的值判态）。纯逻辑下移 `domain/elite_daily.dart`（UI 不许 import 具体任务，A7）；四态与详情改成只吃存档与配置表。测试 `elite_daily_quest_test`(24) + `ui/widgets/elite_daily_editor_test`(5)。 |

---

## F. 开工前置条件（原 §18）

- [x] 文档落盘（2026-09-29）
- [x] `.gitignore` 与初始基线提交完成
- [x] v1 产物（`CAPABILITIES.md` / `capabilities.json`）曾保留为历史参考（2026-10-11 重构后已移出 git，生成中间件落 `tools/out/`）
- [x] **正式开始**
- [x] **M0-1 SNI spike** 通过（2026-09-30，`dart run tool/spike_sni.dart --live` → `code == 200`，heartbeat=60s；`--no-sni` 同样成功）
- [x] **Windows Release 构建验证**通过（2026-09-30）：启动冒烟 9/9 PASS；命名实现见 §4.1 #7。**耗时实测**：冷构建 36.8s → 改原生 6.6s → 改 Dart 5.4s → 无改动 5.1s
- [ ] 轮换已泄露的 4399 密码（代码中已移除明文，但历史会话已知）

---

## G. 重构路线：账号 ▸ 存档 ▸ 方案（原 §19）

2026-10-02 拍板的三层模型与四页布局，按 P0 → P-A → P-B → P-C 分阶段，**每阶段门禁全绿再进下一阶段**（已全部完成）。

**核心模型**：`账号 → 存档槽（档0/档1，双角色 p1+p2） → 方案（可多个）`。运行单位 = **一个方案**。

| 阶段 | 内容 | 状态 |
|---|---|---|
| **P0 隐身登录** | Headless WebView 三级登录链（§0.2 第 7 条）+ 202 询问 + 设置开关 | ✅ 2026-10-02 实测通过 |
| **P-A 数据与登录基础** | `SaveSlot` 解析 p2 双角色；`SlotInfo.plans`；凭据态 `LoginState`（stale 后删）+ `lastLoginAt`；登录记 auth+entry 合并快照；`RunTarget.planId/planName` | ✅ 2026-10-02（153 测试 / analyze 0） |
| **P-B UI 重组** | rail 四页（账号/日常/批量/设置）；账号页三 Tab；日常页账号▸档树 + 方案选择；批量页三级勾选；删「主面板/记录」页 | ✅ 2026-10-02（155 测试 / analyze 0） |
| **P-C 任务细分** | 6 大任务（36 路由）拆成六族 18 个单功能任务；`category` = 真实族名；旧 6 type 存量清单迁移 | ✅ 2026-10-02（160 测试 / analyze 0） |
| **账号功能细化** | `SlotInfo.bag/bagAt` + `fillBagFromEntry`；空槽过滤；道具名表 `props.json` + `props_catalog.dart`；账号页重做 + 背包 Tab | ✅ 2026-10-02（176 测试 / analyze 0） |
| **存档管理与大扫除** | 存量数据一次性转换；全量死代码删除；背包 dict 修复；登录过渡态；删除存档四字确认；创建存档选职业 | ✅ 2026-10-05（186 测试 / analyze 0） |
| **背包叫法与查名收口** | 分类 chips 官方化 + `props.json` 扩表（9253 项）+ `nameOf(id,{step})` 后缀回退 | ✅ 2026-10-05（189 测试 / analyze 0 / build 19.8s / 冒烟 12/12） |

**已拍板的细节**：

- 单账号运行 = 日常页树上勾选本账号的档，按选中方案跑；跨账号勾选归批量页。
- 登录状态语义 = **凭据态**（新鲜 token+Cookie+槽位+资产）。
- WebView「用但隐藏」：隐身实现即答案；可见窗口只剩 202 询问一条路。
- 执行记录：两处 UI 都删（runs 数据仍落盘，无展示）。
- 账号功能细化四点：① 右区 3 Tab；② 背包 = 账号层 Tab；③ 背包第一期只读；④ 空槽全过滤（仅存档 Tab 显示 `status == 0`）。

---

## H. 资产清单与凭据处理（原 附录 A）

> 大原则：**提交「源」与「结论」，忽略「工具链」与「可再生中间产物」。**
> （2026-10-14 重构：脚本进 git、数据不进；工具链与参考资料在 `toolchain/` `ref/`。）

| 路径 | 内容 | git |
|---|---|---|
| `docs/` | 三层文档（README + ROUTES + features + DEV + ARCHIVE + STYLE + SETUP + SETUP-ANDROID + WORKSPACE） | ✅ 提交 |
| `app/` | Flutter 工程源码 + `assets/`（guard、props、gameinfo） | ✅ 提交 |
| `tools/` | Python 工具：probe / caps / docs / golden / parity / refimpl / routes | ✅ 提交 |
| `tools/routes/routes_prod.json` | 唯一路由表（服务端 dump 778 条） | ✅ 提交 |
| `tools/refimpl/` | Python 协议参考实现（原 `zm5_daily/`） | ✅ 提交 |
| `swf/scripts/` `swf/VERSION` `swf/README.md` | 工作台脚本 + 唯一路径源 | ✅ 提交 |
| `swf/{downloads,decompiled,decompiled_prev,work,out,tmx}/` | SWF 原始包 / 反编译源 / 地图缓存 | ❌ 忽略（可再生） |
| `tools/out/` | 生成中间件与运行产物（`capabilities.json` / `last_*.json`） | ❌ 忽略 |
| `ref/` | 参考资料：外部克隆（zmBox）+ 历史转存 | ❌ 忽略 |
| `tmp/` | 临时品（`scratch/`）与归档（`archive/`） | ❌ 忽略 |
| `toolchain/` | 全部第三方工具 / 依赖（Flutter / Android / ffdec…） | ❌ 忽略 |
| `worktrees/` | 并行工作区（git worktree） | ❌ 忽略 |
| `dist/` | 构建产物（`scripts/build.ps1` → `dist\windows\`；`scripts/build-android.ps1` → `dist\android\`） | ❌ 忽略 |
| `.opencode/{skills,agents}/` | 项目级 skill 与 agent | ✅ 提交 |

### 凭据处理（风险 R9）

以下脚本此前硬编码 4399 明文密码或游戏 token，**已全部改为环境变量读取**（设置方法见 `tools/refimpl/secrets.py` 头部）：

| 文件 | 现读取 |
|---|---|
| `tools/refimpl/runners/run_login.py` `run_create.py` `run_prod.py` · `tools/routes/scan_role.py` | `ZM5_TOKEN` |
| （归档探针 `probe_auth` / `probe_login2` / `probe_login3` / `probe_hs`，见 `tmp/archive/probes/`） | `ZM5_PW` / `ZM5_TOKEN` |

**遗留动作：4399 密码已泄露于历史会话，建议轮换。**
