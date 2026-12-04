# 机制 · 通用

> 自 `GAME-REF.md` §6 迁出（2026-10-16）。

## 二级密码

**二级密码**（`SecondPassword`，2026-10-14 从源码挖出，落地 `game/session.dart` + `domain/server_code.dart`）：
出售道具失败 `code=502` 的根因就是它。

* **注入点唯一**：`RequestProxy.as:97` —— 真正发包前 `rvo.param["password"] = SecondPasswordManager.getIns().password`，
  即**密码放在请求体的 `password` 字段**。我们照做，且**只在这一处**
  （`GameSession.request`：所有游戏请求都经它，上层只有 `RequestGate` 与 `BagOps._send` 两个入口）。
* **哪些路由要密码**：`SecondPassword` 配置表（`swf/out/gameinfo/SecondPassword.json`，**64 条**）里
  有没有 `MD5(路由名)` 这个 key —— `com/ywxgame/controller/SecondPasswordCmd.as:89-93` 的 `isNeedPassword`。
  重新核对：`Get-FileHash`/`[System.Security.Cryptography.MD5]::Create()` 算 UTF-8 小写十六进制后比对表 key。
  * **我们要发的受保护路由**：唯一清单 = `game/session.dart::kSecondPasswordRoutes`
    （出售 / 使用 / 开格 / 强化 / 进阶 / 洗练 / 删档等；2026-11-09 补
    `connector.roleHandler.deleteRecord`，漏了会让已解锁的删档回 502 并当场上锁）。
  * **不需要密码**（比对为 False，别给它们加）：仓库全部路由
    `bagToWarehouse`/`warehouseToBag`/`bagToSuperWarehouse`/`superWarehouseToBag`/`syncBagAndWarehouse`，
    以及 `scene.equipHandler.lock`。
* **`code == 502` 的官方行为**（`RequestProxy.as:100-112`）：**清空内存里的密码 + 取消输入 + 走失败回调**。
  → 我们同样清空会话内的解锁态；**没有「上锁」路由**（全库只有 `scene.userHandler.create2ndPwd /
  reset2ndPwd / change2ndPwd / forceReset2ndPwd / cancelReset2ndPwdCD`，`SPProxy.as`），
  「上锁」就是把内存清空，这正是官方 `:104` 干的事。
* **有没有二级密码** = **登录回包** `auth.user.secondPassword.havePwd`
  （`RecordUserManager.as:103` → `SecondPasswordManager.initData`，来源 `LoginInCmd.as:46`），
  **不是存档字段**、不需要额外请求（已在 `auth` 里）。
* **服务端错误码语义**（`domain/server_code.dart` 收口，每条有源码依据）：
  `501` = 服务端静默丢弃、客户端**不提示**（`RequestServerCmd.as:82-85` 直接 return）；
  `502` = 二级密码不对/没带；`503` = 该功能维护中（`:86-90`，文案取 `error` 或「此系统暂时关闭」）；
  `201` = 背包满、这件没领到；`500` = 通用失败。
  **官方错误文案字段是 `error`**（`RequestServerCmd.as:92-98` 的 `createAutoWarnBar(param1.error)`）——
  早先我们只读 `message`/`msg`，读不到就只吐「操作失败（code=502）」，这是用户「摸不着头脑」的根因。

## 存档槽封号

**存档槽封号（`status = 3`，2026-11-09 挖出并落地）**：

* `connector.entryHandler.auth` 的 `user.records[i].status`：`0` 空槽 / `1` 有存档 / **`3` 已封号**；
  `blockTime` 是封号到期时间（epoch 毫秒）。依据 `RecordUserVo.as`（status / blockTime 字段）
  与 `RecordView.as:198-213`（status=3 画封条、禁止进入、悬停显示到期时间）。
* **全区封停**：auth 回包 `user.status == 0` 时，官方 `RecordUserManager.init:73-77` 把**每个档位**
  强制记成 `status=3`、`blockTime=32503651200000`（3000-01-01，等价永久）。
* 我们照做：`game/archive.dart::AuthPayload.parse` 做同一映射，`SlotInfo.status=3` 在账号页显示红色
  「已封号」，Tooltip 显示「永久封号 / 封号至 yyyy-MM-dd」；封号档不显示「创建存档」入口。
  **注意**：以前 UI 把所有非 0/1 的状态都画成「未探测」——被封的档因此看起来像没探测过。

## 每日任务（用户拍板不做）

**每日任务**（用户拍板：**不做**）：`modules/dailyTask` 面板「任务(不可接)/领奖/已领」+
签到行(970001，活动窗口未开时不存在)+进度档位奖；另一套「日常任务」在通用任务面板，**要先 `acceptQuest`** 再完成（多需进玩法）再 `commitQuest`。判据 `info.dailyTaskSpecial{day,dailyTaskExp,dailyTaskMoney,lastSignInTime,reward{},startTime}`。

## 在线类任务：一个 60 秒心跳，不许各写一份

⚠️ **在线类任务的「每分钟自动刷新」不要各写一份**：全项目只有 **runtime 层一个 60 秒心跳**
（`services/run_service.dart`，仅「有账号在线且已进档」时运行；tick = 纯函数推导在线进度 → 从实时镜像重算六面 → 走**已有的**
`runs.trace` 通知页面）。**两条通道别混**：**执行进度**走 `runs.trace`；**存档变更**走 `mirrorRevisionProvider`
——回包 `applyResponse` 改了镜像 → `SessionRegistry.mirrorChanges` → 组合根 `MirrorRevisionNotifier` → 读侧 `ref.watch` 重算。
**`tasks/` 层零 Timer、零 flutter import**，推导是纯函数（锚点 + `serverTime`），**不写回镜像/不置 dirty/不落盘**（防客户端推算值污染存档）。

## 四个「次数已满」的上限

**四个「次数已满」的上限**（实测，供提醒页判「已满」）：蛮荒 `info.dungeonTreasure[1400100].remainCnt`（共享宝箱池，机制同「噩梦」条），
上限 10 / 每日 +2（`DungeonTreasureShare[1400100]`）；镇妖塔 `info.demonTower.count`，上限 `Common.demonTowerChallengeNumMax`(5) /
每日 `demonTowerChallengeNumDaily`(1)；十绝阵 `info.halo.haloRewardCnt`，上限 **5（实测）**（配置表查不到）；
世界 boss `info.worldBoss.count`，上限 `WorldBossHelper[1].challengeNumMax`(5) / 每日 1。落地 `services/reminders.dart`。

## 养成周四行轮换

**养成周四行轮换**（`SpeedDevelop` 表）：当周配置包里 `SpeedDevelop` **只有 1 行**，其 `develop_frame` 1~4 = 装备宝石养成(1) /
幻兽法宝养成(2) / 灵宠宝石养成(3) / 翅膀光环养成(4)；对应玩家口径的「**蛮荒周(1) / 镇妖塔周(2) / 空周(3) / 十绝+世界boss周(4)**」
（依据 = 各行的「本周提升项」：行 1 含「上古蛮荒材料掉落提升」、行 2 含「镇妖塔符魂」、行 3 无这四项、行 4 含「十绝阵光玉 + 世界BOSS」）；
**下周 = frame + 1（4 → 1）**；该表随**每周二更新的配置包**整表替换（两处快照印证：`frame=1`→装备宝石 / `frame=3`→灵宠宝石）。
落地 `services/growth_week.dart`。

## 幻兽喂养

**幻兽喂养**（`fairy` 模块的 `upgrade`，**不是** `fairySend` 派遣/幻兽试炼）：

- 路由 `scene.fairyHandler.upgrade {entityId, feedId: 幻兽当前等级, index}`（`FairyModule.as:107-126`、
  `FairyMediator.as:69-96`）。`feedId > 0` = 灵魂喂养，配表 `FairyFeed[feedId]`；`feedId = 99999` =
  妖元喂养（我们不走这条）。
- **每日上限** = `FairyFeed[当前等级].getFeedDayNum()` + `VIP[vip级].freeFairyFeedNum`
  （`FairyActivate.as:118`）。`getFeedDayNum()` 在 `activityId` 窗口内取 `feedDayNum_Activity`，
  否则取 `feedDayNum`（`FairyFeedVo.as:34-41`）。当前表：平时 **10**、活动期间 **20**；
  VIP 2 级以上再 **+10**。
- 玩家口径的「**幻兽周**」= `Activity 1965`「幻兽法宝养成」的**活动窗口**；`SpeedDevelop.develop_frame=2`
  只是养成周轮换标记，**次数上限看 `FairyFeed.activityId` 的时间窗**，不要自己按周几推算。
- **已用次数** = `info.everyDaySetting.feedDayNum_<角色槽位>`（`EveryDaySetting.as:20-22,163-164`）。
  槽位是官方 `ClickRoleHead.index`（0 = p1 / 1 = p2），**按角色计、不按幻兽计**；本应用只操作 p1 → 0。
- 单次消耗 = `FairyFeed[level].consume_count`，单次加经验 = `fairyExpAdd`（有暴击字段 `critRate`）；
  幻兽等级**不能超过角色等级**（`FairyActivate.as:168-175`）；升级所需经验在 `FairyExp[level].fairyExp`。
- 回包：`fairy`（新等级/经验）、`everyDaySetting`、`addExp`、`critRate`、`consume`（`FairyProxy.as:37-64`）。
  官方 `FairyManager.updateFairyItemVo(data.fairy)` 会按 `entityId` 写回背包/装备条目。
- **已拥有** = `info.bag.fairy` + `info.p1/p2.equipments.fairy`（官方 `FairyManager.getAllActiveFairy`
  会把身上那只补进来）；名字/阶查 `Fairy` 配置，键是 `<id>_<step>`。
- 落地 `tasks/fairy_feed.dart` + `tasks/service/rules/fairy_feed.dart` + `domain/fairy.dart`；
  状态按服务端 `everyDaySetting` 算剩余次数（**不做任何本地落盘状态**）。

## 通用坑：回包会「整条省略」0 / 空值

**⚠️ 通用坑：服务端回包会「整条省略」0 / 空值**（实测）：`climbFreeNum`、`featherResetNum`、`arenaSetting`、
`applyForArenaTime`、从没打过的 `dungeon` 记录都**不下发**（而 `timeEnergy` 空 map 会下发）→ 判据里「缺字段」必须**按 0 / 空处理**，
**不能当成「读不到就不判」**，否则永远显示不出「已满」。
