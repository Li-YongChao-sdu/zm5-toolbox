# 机制 · 活动

> 自 `GAME-REF.md` §6 迁出（2026-10-16）。

**等待型**（幻兽试炼 / 药园，均已落地）：见下文「幻兽派遣」「联盟药园」两节。

## 幻兽派遣（日常页叫「幻兽试炼」）

**幻兽派遣**（模块 `fairySend`；日常页里叫「幻兽试炼」。2026-10-27 挖通并落地）：
* **3 个槽**（`FairySendHelp.stallNum = 3`），每槽一条任务。**每天 2 次免费刷新**（`refreshDayNum = 2`，
  一次**整体重摇空闲槽**，body `{type: 0}` 不带槽位号，`FairySendProxy.as:42`；`FairySendMediator.as` 的
  `btn_refresh`）、**每天 2 次免费派遣**（`sendDayNum = 2`，上限 2 次/天；第 3 单只能
  `buyCollectCount` 花点券 —— **不做**）。
* **4 档任务**（`FairySend` 表 24 行，`probability` 列）：S 3% / 4h、A 5% / 2h、B 13% / 1h、C 79% / 0.5h
  （`cd` 单位分钟）。`numScale = 2` 是奖励数量倍率档。
* **奖励**（`Reward` 8001~8009）：S = 宝石盒×2~4 + 速通水晶×4；A = 妖元 **或** 幻之精华×2 + 速通水晶×4；
  B = 天青气×10 + 灵魂药水×2；C = 四灵参×10 + 灵魂药水×2。**B 与 C 只差「哪种材料」**，
  谁更值钱完全取决于用户 —— 所以偏好必须按**道具**配，不能死按等级排序。
* **存档** `info.fairyCollectData[pos] = {id, reward, fairy, expiredTime}`：`expiredTime == 0` = 空闲待派；
  `> now` = 进行中；`<= now` = **到点可领**。`reward` 在**派遣时**就写进去了（不是领奖时才摇）
  ⇒ **派遣前就能读到这一单给什么、给几个**，这是偏好评分的唯一依据。
* **领奖 = 免费重抽**：领完该槽**自动生成新任务**，不花刷新次数（2026-10-27 用户确认）。
* **刷新只重摇空闲槽**，已派遣的槽不清空（用户确认）⇒ 满槽刷 = 3 条，1 个槽在跑只能刷 2 条，
  2 个在跑只能刷 1 条。**因此刷新必须在「全槽空闲」时用**。
* **幻兽条件**：`condition_1` = 指定种类且阶数 ≥N（按配置顺序、**优先取刚够用的低阶**）；
  `condition_2` = 任意种类且阶数 ≥M，且**不能与第一只同种类**；**同一只幻兽不能同时用在两单**。
* 与「幻兽法宝养成」（`FairySend` 行挂的 activity 1965，2026-10-26 23:59 已结束）**互不影响**（用户确认）。
* **路由**：派遣 `scene.fairyHandler.collect {pos, ids}`、领奖 `getCollectReward {pos}`、
  刷新 `refreshCollectTask {type: 0}`。`complete` / `reset` / `buyCollectCount` 一律不发（后两者花点券）。
* 功能常驻：活动 96「幻兽派遣」（到 2115 年），不随 1965 结束。

**幻兽派遣 · 策略**（2026-10-27 DP 推导，复算脚本 `tools/fairy_trial_dp.py`）：

模型：棋盘 = 3 条 i.i.d. 任务；**派遣 = 拿到该条价值 + 领奖时那一槽免费换一条新任务**；
刷新 = 一次性重摇全部空闲槽（花 1 次）；派遣次数与刷新次数**都在每天 0 点清零、不能攒**。
默认等级价值 S=100 / A=45 / B=15 / C=12（只决定排序，实际按偏好权重重算）。

三条路线（都是「挑满 2 单」的前提下比）：

| 路线 | 做法 | 期望 | S | A | B | C |
|---|---|---:|---:|---:|---:|---:|
| A 并行 · 不刷 | 挑手上最好的两条，一次派掉 | 38.0 | 0.090 | 0.150 | 0.381 | 1.379 |
| B 并行 · 先刷后派 | 刷到没有 A+ 再并排派两条 | 55.6 | 0.208 | 0.340 | 0.300 | 0.804 |
| **C 串行** | 派一条 → 到点领奖（白拿一次单片重抽）→ 再定第二条 | **65.9** | **0.284** | **0.462** | **0.552** | **0.702** |

* 串行比 A 高 **+73%**、比 B 高 **+18%**；**S 的期望 0.09 → 0.28（3.2 倍）**。
* 最优策略平均用掉 **1.85 / 2** 次刷新、看到 **8.5** 条任务 —— 刷新天天都用得掉，不要攒。

**并行也能吃到免费重抽，只是按期望扔掉了**（2026-10-27 用户修订，之前写「吃不到」是错的）：
* 领奖换新任务是**服务端行为**，跟路线无关 —— 并行派完两条再领，也确实会各换一条新任务回来。
  差别只在**那时还有没有派遣次数去用**：并行两次派遣一次用光 → 换回来的两条只能看着；
  串行是「用掉 1 次 → 领回来换新 → 用手上第 2 次」。
* 所以两条路线的差距**不是「有没有」而是「用不用得上」**：并行每天按期望**浪费 2 次单片重抽**
  （有效抽数 3+3+3=9），串行把这 2 次吃掉（有效抽数 11）。这就是 A/B 与 C 之间那 22 分的来源。
* 推论（DP 里就是 `freeReroll` 这个开关）：
  - 还剩 2 次派遣 → 串行比并行多**一整次重抽**，值得等；
  - **只剩 1 次派遣 → 串行和并行完全等价**（换回来的新任务也没次数派），不必为它等；
  - 时间不够跑完两轮 → 只能并行，收益≈B，但**刷新照样用**（刷新与并行不冲突）。

最优接受阈值（同一套 DP 现场算，偏好改了阈值自动跟着变）：

| 剩余刷新 | 剩余派遣 = 2（可串行） | 剩余派遣 = 1（只能并行） |
|---|---|---|
| 2 | 只接 A+ | 只接 A+ |
| 1 | B+（默认权重；C 涨价或只认 S/A 时收紧成 A+） | 只接 A+ |
| 0 | 任何分 > 0 | 任何分 > 0 |

* 这张表**不要写死**：`tools/fairy_trial_dp.py` 全套状态只有 20 种棋盘 × 3 × 3，纯 Dart 现算
  microsecond 级，偏好权重一改阈值自动跟着变（含「某档奖励全被拉黑 → 该档价值 0 → 自动不再接受」）。
* **凑不齐幻兽的任务当没有**（2026-10-27 用户口径，S 级也一样）：它不进棋盘、不参与打分，
  只影响「这一槽有没有候选」，不影响刷新/派遣的决策 —— 所以棋盘长度可能是 1 或 2，不是固定 3。

三条硬规则：
1. **先派再刷，绝不先刷再派** —— 刷新会连好任务一起刷掉，派遣是唯一能「把好任务存下来」的动作。
2. **刷新只在全槽空闲时用** ⇒ 正确顺序是「派 → 等 → 领（顺手重抽）→ 此时 3 槽全空 → 不够好才刷」。
   串行路线天然满足（有单在跑就不决策，直接等）。并行路线（关了后台）已经不等了，若剩下的空槽
   都不够好，照样把那次刷新用掉 —— 只重摇空闲槽（少 1~2 条）也**比留到 0 点作废划算**。
3. **次数不许剩过夜**：刷新和派遣都在**每天 0 点**清零，剩下就是白扔；棋盘全是 C 也得派
   （除非 C 的奖励全在黑名单里）。唯一例外：距 0 点不足「任务时长 + 10 分钟」时按 0 次算
   （跨天可能作废）——这是**时钟护栏**，不是可配置的「最长等待」。

串行的两个额外好处 + 唯一代价：
* 幻兽占用减半：只需 1 对可用幻兽，不用同时凑 4 只不重样、2 组种类约束。
* 幻兽释放后才选第二单，天然避开「两只幻兽被占」的死锁。
* 代价是**要等**：首单 S 要等 4 小时。临近 0 点等不起时退回并行（收益≈B 行，但仍会用刷新）。

**幻兽派遣 · 我方落地（2026-10-27 已落地，v1.60.0）**：
* **参数只有两个**（「最长等待」用户砍掉，改成后台开关）：
  - `奖励偏好`（自定义编辑器 `fairyTrial`）= **一张优先级清单**，形态与「许愿池优先级」
    （`ordered_choice_editor.dart`）一致：**左栏优先级（拖拽排序）+ 右栏不要的**，两栏各自滚动、
    总高固定（桌面 300 / 窄屏两段各 170）—— 用户 2026-10-27 反馈「9 行竖排把弹窗顶穿、显示不全」
    后改的。每行带 **S/A/B/C 徽章**（等级按 `FairySend.level` 现查，配色走 `Zm5Colors.quality*`：
    S 金 / A 紫 / B 蓝 / C 灰）。
    默认顺序 **S-一级宝石盒 / A-妖元 / A-幻之精华 / B-天清气 / B-地浊气 / C-土灵参 / 火灵参 / 风灵参 / 水灵参**；
    点 × 挪到右栏 = 不参与打分（**一条任务按它给得最好的那件定分**）。
    排序变了阈值自动跟着变 —— 阈值不暴露给用户（用户只表达「想要什么、多想要」）。
  - `后台运行`（bool，默认**开**）= 关页面也继续跑：到点领奖 → 重算 → 派下一单 → 该刷就刷（串行 C 路线）。
    **关掉 = 这一趟把两次派遣一起用掉**（并行 A/B 路线）：领奖换新任务仍会发生，但那时没次数了，
    按期望白扔 2 次单片重抽（-18%）。想省事又不在乎这点损失时可以关。
* **日常页分组 = 福利 · 日常福利**（2026-10-27 用户二次调整；既不是「宠物」也不是「活动」）：
  它每天点一下拿材料，和幻兽喂养 / 聚灵 / 月卡同一格；宠物组只留真正吃宠物属性的
  （斗宠大会、灵宠试炼、灵宠采集）。
* **凑不齐幻兽的任务当没有**（S 也一样）：不评分、不进棋盘；「有没有能派的幻兽」比「奖励多好」优先。
* **池子配不出任何任务时一次都不刷**：`fairyTrialDraw` 已经只统计「这只号接得住 + 又要」的任务行，
  它为空 = 刷多少次都是这个结果（真实案例：某号 `bag.fairy` 只有 1 只青莲子，
  任何任务都凑不齐「两只不同种类」）。以前会白烧 2 次免费刷新还报 ✅，现在直接报原因。
* **日志口径（用户 2026-10-27：要简洁，别口语化）**：一行一件事，不带解释性从句。
  ```
  幻兽试炼：可派 2 次、可刷 2 次
  幻兽试炼：任务 ①S-一级宝石盒 ②C-土灵参 ③C-风灵参
  幻兽试炼：无可派（①S-一级宝石盒：缺幻兽（3阶莲子幻兽 + 任意4阶）；③C-风灵参：不要）→ 刷新（剩 1 次）
  幻兽试炼：派遣 ②C-土灵参（金莲圣子3阶 + 大力萌牛2阶，30 分）
  幻兽试炼：领取 ①S-一级宝石盒 → C-土灵参
  ```
  * 盘面**只在变化时**打（开局 / 每次刷新后），同一盘不刷屏；
  * 拦下来的原因逐条带位次：`不要` / `缺幻兽（3阶莲子幻兽 + 任意4阶，来自 FairySend.describe）` /
    `跑不完（240 分）` / `无配置`；
  * 一单没派也没领到东西 → **结果按失败返回并带原因**（不再「刷新 2 次 ✅」让人看不出问题）。
* **后台开关在按钮栏左侧**（2026-10-27 用户：「后台按钮太大了，放到取消左边，一个窄的开关+文案即可」）：
  外壳 `showTaskParamDialog(footerLeading:)` 统一承载，`_AutoContinueTile` 是「小字 + 24 高缩放的 Switch」，
  不再用 `SwitchListTile` 白占正文 40 多像素。
* **结算 0 点**：`fairyTrialDayEnd` = 服务器时间所在自然日次日零点；时钟护栏余量 10 分钟。
* **分档评分只认道具**：B 与 C 奖励结构完全平行（10 个材料 + 2 瓶药），死按等级排序会排错。
* 文件：`domain/fairy_trial.dart`（存档解析 / 可派性 / 幻兽配对 / 偏好打分 / DP + 抽奖分布）、
  `tasks/fairy_trial.dart`（领 → 判 → 派/刷，`background: cycle` + `isFinished`）、
  `tasks/service/rules/fairy_trial.dart`（四态）、`ui/widgets/fairy_trial/editor.dart`（清单编辑器）、
  镜像 `fairyCollectData` **按位合并**（`services/save_state/core.dart`）、
  热表 `FairySend` / `FairySendHelp`。

## 灵宠采集

**灵宠采集**（模块 `collect`，2026-10-23 落地）：
* **3 个采集位**（`CollectModule.as:17` `total=3`；VIP `collectSeat` 恒 3），时间档 **3/6/12 小时**。
  可见档由 `VIP[等级].collectGear` 决定：VIP0 只 3h、VIP1~2 为 3h+6h、VIP3+ 三档全开
  （`CollectSelectPetView.as:73-95`）。
* **材料表 `Collect`**：82 行、28 张主线图、3 类（`propType` 1002 木 / 1003 矿 / 1004 布）。
  只显示 `Dungeon[dungeonId].passNum > 0` 的材料，按 `order` 排序（`CollectSelectPropView.as:42-58`）。
  ⚠️ 服务端认 **`Collect` 表键**（如 `101004006`），**不认行内 `id`**（如 `50501990`，回 `500 采集id不存在`）——
  2026-10-23 真服探针实测，见 `tool/probe_pet_collect.dart`；配置里存表键。
* **宠物**：来自 `info.bag.pet`（Map，键是 entityId）**加上 1p / 2p 装备中的宠物**
  （`info.p1/p2.equipments.pet`；官方 `PetHorseManager.initData → initEquipmentPet`，
  `PetHorseManager.as:191-198`）。`Pet.collectGood` 与材料 `propType` 相同 → 该材料产量 +1。
  产量 = `(1 + 等级档 + 同系加成) × 小时数`：等级档来自 `Collect.levelBonus`（如 `1_48,0;49_54,1;55_999,2`），
  小时数来自 `basisCollect`（`3;6;12`）（`CollectSelectPetView.as:188-198`）。
* **宠物互斥**：`info.collectData[pos].petEntityId` 且 `reward == 0` = 该宠物正在采集，不能再开第二个位
  （`CollectManager.as:56-80`）。`reward` 非 0 = 已领取，位可重新使用。
* **路由**：开始 `scene.petHandler.collect {collectId, entityId, gear, pos}`；领奖
  `scene.petHandler.getCollectReward {pos, double:0, must:0}`（免费档；`double:1`/`must:1` 才花点券，日常不发）。
  取消 `scene.petHandler.resetCollect {pos}` —— **只在配置对话框里由用户手动点「召回」时发**；
  任务自动执行从不召回（`CollectMediator.as:67-69` 的 `btn_return`）。
* **存档**：`info.collectData` = `pos → {collectId, petEntityId, gear, finishTime, reward, outputCount}`
  （`CollectServerVo`）。回包只带**这次动到的位**（开位 `{"0":...}`、取消 `{"0":null}`），要**按位合并**，
  不能整块替换（否则会擦掉其他正在采集的位）。领取 / 召回回包偶尔是空表 `{}`，成功即补一次
  该位 `null` 的按位清空（`services/pet_collect_ops.dart`，与任务执行同一口径）。
* **功能解锁** `FunctionOpen` 行 `collect`：24 级 + 通关第 12 关。
* **我方落地**：`tasks/pet_collect.dart`（先领已结束的、再按配置开空位；配置行按 `pos`
  与三个位一一对应；**不召回**）、`tasks/service/rules/pet_collect.dart`（四态见下）、
  `services/pet_collect_ops.dart`（对话框里的手动操作：采集 / 领取 / 召回，成功回包写回会话镜像）、
  `ui/widgets/pet_collect/editor.dart`（横向 3 个采集位，每框内「宠物 / 时长 / 材料」竖向排列；
  标题直接写当前情况 `采集位1·采集9个·剩余90分钟`；位下方一个官方文案按钮 采集 / 召回 / 领取 / 再次采集；
  位上有历史记录时自动预填宠物 / 时长 / 材料，对应官方 `btn_reGo`；**选好宠物后默认带 VIP 允许的最长
  时长 + 已解锁材料里最新一张图的材料（同图优先宠物擅长类型）**；材料下拉 **每个大地图一行、
  布 / 矿 / 木三列**，按地图解锁过滤，宠物擅长的**类型列**标 ★），`domain/pet_collect.dart`（纯算法）。
  热表 `Collect` / `Pet` 已加入 `cg1.dart::hotTables`。
* **四态口径（用户 2026-10-23 修订）**：**可执行** = 有到点可领的位，**或**有空位且背包里有
  没在采集的宠物（**与配置填没填无关**）；**不可执行** = 一个位都没在采集、也没有可上的宠物；
  **待完成** = 没有可领、也没有可上宠物去填空位，但至少有一个位正在采集 —— 后缀给这些位的
  剩余分钟（`还剩 N/N/... 分钟`）。配置为空 / 半填 / 重复只影响运行时的跳过，不再把任务卡成不可执行。
  官方位状态依据 `CollectModule.as` 的 `Item.setData`（`btn_add` / `btn_reGo` / 倒计时 / 领取）。

## 联盟药园

**联盟药园**（模块 `garden`，2026-10-27 落地）：
* **只能从联盟面板进入**（`UnionInfoMediator.as:110` 的 `btn_garden`），所以它就是「联盟药园」；
  `getFriendGardenInfo` / `getGardenSimpleInfo` 是**盟友**的药园，我们一条都不发。
* **4 块地**（`Garden.landMaxNum = 4`；`GardenSoilView.as:33` 的 `total = 4`），**默认开 1 块**
  （`landFreeNum = 1`）；第 2~4 块要**联盟等级 4/6/8 + 个人贡献 90/180/360**
  （或点券 800/1500/2800，`GardenLand`）。**开垦我们不做**（要花钱）。
* 地块记录 `info.garden.soil[pos] = SoilVo{plantId, finishTime, needTime, pickNum, fertilizeNum,
  wateringNum}`，`plantId` 是 `GardenPlant` 表键；`pickNum == 0` = 保底没领、`> 0` = 已领
  （`Soil.isPick` / `isRemove`）。
* **果实总数 `fruiCount = 5` = 保底 1 + 琼浆 4**：`noRipeNum = fruiCount - fertilizeNum - 1`
  （`Soil.as:127-130`）。浇一次琼浆消耗 `fertilizePropNum` 个琼浆道具（`fertilizePropId`），换 1 个果实。
* **自己的地没有浇水**：右键菜单按归属分支 —— 自己的地只有 收获 / 浇琼浆 / 铲除；浇水（每天 5 次仙露、
  每次 −2 小时）是**盟友**给你浇的（`GardenSoilView.setMenuBtn:229-244`，`Garden.wateringReduceTime = 2`、
  `wateringFreeNum = 5`）。**同一个盟友可对同一块地连浇**（浇水按钮不看这块地浇过没、只看今天仙露剩几次，
  `GardenSoilMediator:140-147`；`waterUser` 记录浇过的人，`Unify.getSameArray` 按人头统计「浇灌 N 次」，
  `GardenTipsView:70-78`）—— 一个盟友一天最多把同一块地提前 10 小时，多个盟友叠加，**极端情况刚种下就熟**。
  盟友也能浇琼浆，所以「**等盟友浇满**」是一条真实策略（多开资源号互浇）。
* 路由：读 `scene.gardenHandler.getGardenInfo {}`（`GardenProxy.as:44-47`）；
  种 `sow {plantId, soilIndex, type:0}`（`GardenBagMediator:26-39`）；
  收 / 铲 / 浇琼浆 = `pick` / `uproot` / `fertilization`，同一个 body
  `{plantId, soilIndex, ticket:0, targetId:我的uid}`（`GardenSoilView.menuBackFunction:307-317`）。
  `activeSoil`（开垦）与 `matureWithTicket`（点券催熟，`guard.json` 里的点券路由）**一律不发**。
* **我方口径（用户 2026-10-27）**：顺序固定 **浇满琼浆 → 收保底 → 铲除 → 重种**
  （把 `pick` 放最后，绕开「收过保底还能不能浇琼浆」这个没有真服证据的未知）。
  收干净有两条路，**琼浆浇灌**开关选：**等盟友浇满**（默认，每 10 分钟回来看一眼，`kGardenRecheckMinutes`）
  或 **自己浇满**（花琼浆道具）；自己浇时**道具不够就停在原地、不铲**（卡着不动不吃亏），只提示。
  **成长中的地也每 10 分钟回来看一次**（v1.63.5）：盟友浇仙露会把成熟时间提前，不能按当前 `finishTime`
  一觉睡到点，否则会空出被提前的那几个小时；读到提前成熟就立刻收、铲、种。成长中的地永不铲；循环型任务（`isFinished` 恒 false）。
* **三个策略开关**（正文顶部一块卡，v1.61.3）：**琼浆浇灌**（默认关）+ **后台循环**
  （默认关，`TaskInfo.backgroundDefault`）同一行、各带 `HintIcon` 问号；**仅收菜**（默认开，
  `kGardenOnlyHarvestParam='onlyHarvest'`）单独一行 —— 开着时 `runGarden` 铲完**不重种**、
  规则也不把空地算「可种」，后台开关同步置灰；与后台**双向互斥**（开后台自动关仅收菜）。
  手动「种植」按钮不受仅收菜影响（只限制自动 / 方案执行）。
* 文件：`domain/garden.dart`（纯算法）、`tasks/garden.dart`（任务）、
  `tasks/service/rules/garden.dart`（四态）、`services/garden_ops.dart`（弹窗手动操作）、
  `ui/widgets/garden/editor.dart`（**2×2 四宫格**：每格浅底卡片 = 状态圆点 + `地块N` + 当前情况、
  `种子` 下拉、底部一枚操作按钮；种子只列已拥有的，一个都没有时写「无可选种子」而不是给空下拉；
  后台开关由弹窗的 `autoContinue` notifier 传入编辑器渲染，`param_dialog.dart` 对药园**不再画底部的后台开关**）、
  镜像 `garden` **整块换**
  （`services/save_state/core.dart`）、热表 `Garden` / `GardenLand` / `GardenPlant` 已加入
  `cg1.dart::hotTables`。进档多读一条的偏差见 `DEVIATIONS.md` #19。

## 时光能量 / 时光之舟

**时光能量 / 时光之舟**（模块 `timeBoat`）：货币 = 存档 `energy`（金币子类型 `coin/energy`，`UserModelManager.as:436`），
上限 = `Common.timeEnergyMax`（实测 12）；界面上那串字就叫「时光能量」（`TimeEnergyView.as:54,93`；早先我们误当「体力」）。
兑换按配置 `TimeEnergy` 表的 `type` 分流，**只有四条**（`ServerConst.as:444-452` + `TimeBoatProxy.as:34-65`）：
`type=0` → `scene.activityHandler.copyBuyCountByEnergy {energyId,dungeonId}`、`=1` → `buyLandformChallengeCnt {energyId}`、
`=2` → `buyDemonTowerCnt {energyId}`、`=4` → `buyDungeonTreasureCnt {energyId}`。周额度 = `info.everyWeekSetting.timeEnergy[id]`、
上限 = 该行 `weekChangeNum`、单次成本 = `consume_count`；`type=0` 要发的 `dungeonId` 取该行 `dungeonId` 串里
「今日 `dailyCount>0`」的那个 mid（`TimeEnergyView.Item.updateNum`）。落地 `services/time_energy.dart`：
兑换前守卫（能量不足 / 周额度用尽 / 目标当前无需兑换）**本地拦、一条包都不发**；回包 `consume` 出现非 `coin/energy`
消耗即停止后续（ref `ref/zm5-assistant/time_energy.py:12-17,64-105`）。

## 许愿池

**许愿池**（模块 `wishPool`）：**每天** 24 点结算、奖励只保留一天（`Tips[538]`），不是周常。

- **每天可选 3 个不同池**（`Tips[538]` / `Tips[540]`；`WishCommon.wishMax=3`）。一个池 = 一个
  `wishPos`；`Wish` 表一行一个候选道具，`unionType==0` 为世界池、`11..14` 为本阵营池
  （`WishServerVo.isWorld/isMyCamp`）。客户端世界页/阵营页各显示 4 个池（`WPWorldView.as:77-116`）。
- **单池次数** = `ceil(角色等级 / Wish.wishCount) - 2`，夹到 `1..WishCommon.maxLevel`
  （`WPItem.as:82-88`）。当前 `Wish.wishCount=10`、`maxLevel=10` → 100 级每池 8 次、111 级起封顶 10 次。
- **单次消耗** = `Wish.consume_count` 按「该池已许次数」取第 N 档，扣**灵魂**（`WPItem.as:95`）。
- **已许次数** = `info.everyWeekSetting.wish[curKey].pos{pos: 次数}`；`pos` 的**键数** = 已选池数，
  达到 `wishMax` 后只能继续许已选池、不能开新池（`WishPoolProxy.as:73-92`、`WPItem.as:103-106`）。
- 路由：
  - `scene.activityHandler.getWishPoolInfo {}` → `{curKey,lastKey,cur,last}`
    （`WishPoolProxy.as:266-276`）。官方是**打开许愿池面板**才拉（`WishPoolMediator.as:31`
    调 `proxy.getWishData({})`）；我们为了让日常页打开就能看到状态，
    **进档多读一次**（只读、会话内存、不落盘；偏差登记 `DEVIATIONS.md` #14）。
  - `scene.activityHandler.wish {wishId}` → `wishData`（最新池）+ `everyWeekSetting`，扣灵魂
    （`WishPoolProxy.as:278-290`）。
  - `scene.activityHandler.getWishReward {}` → 领昨日/上期奖励（`WishPoolProxy.as:292-302`）。
- **领奖**：`lastKey` 的 `pos` 非空、且节点还没有 `reward` 字段 → 可领
  （`WishPoolProxy.as:131-143`）。Tips 写明「每天 24 点公布、只保留一天」，所以本应用的许愿池日常
  **默认领昨日奖励**，不做开关。
- 存档桶名字叫 `everyWeekSetting`，但 `curKey` 是**每天换**的（不要按周常处理）。
  `WishCommon.wishDate` / `LastDate` / `openWishPos` 在客户端源码里**没有任何引用**（全库 grep 0 处），
  是服务端做每日池位轮换用的，客户端不要自己推算。
- **本应用的优先级清单**：按 `Wish.des`（大愿望道具名）匹配；当前配置 210 行、34 个不同道具名。
  只有清单命中的池才许愿，未命中的池即使 3 个池没用满也不碰。状态芯片**只读服务端快照**：
  有可许次数 → `可许愿 N 次`；昨日可领 → `可领昨日奖励`；都没有 → `已完成`；
  还没读到快照 → `许愿状态未读取`。任务还没加入方案（没有优先级参数）时，芯片按今日开放的全部池算次数；
  **任务运行时仍严格要求优先级清单**。
  落地 `tasks/wish_pool.dart` + `tasks/service/rules/wish_pool.dart`。
- ⚠️ 旧参考脚本 `ref/zm5-assistant/wish_pool_data.py` 的「单池 0~10 次」是误读：
  `maxLevel=10` 只是单池上限，真正上限按角色等级算。

## 福禄寿

**福禄寿**（福/禄/寿三关，`difficult==3` 的活动副本）：三关 mid 读 `Common.fulushou`（`"200101;200201;200301"`，不硬编码）；
免费次数 = `Dungeon[mid].dailyCountMax(1) + VipModelManager.getCountByLevel(Dungeon[mid].vipCountMax)`
（`vipCountMax = "0;0;0;1;1;1;1;1;1"` → VIP0-2 共 1 次、VIP3+ 共 2 次；`FuLuShouModule.as:139`）、已用 = `info.dungeon[mid].dailyCount`。
扫荡 `scene.copyHandler.sweepBuffCopy {mid,passNum}`（`FuLuShouProxy.as:17-25`，回包带 `buffs` / `dungeon{dailyCount}`），
**前置 `VIP[等级].flsSweep > 0`**（VIP0-2 为 0 → 官方连按钮都不给，`FuLuShouModule.as:134`）。
⚠️「**解锁扫荡**」的真实门槛是 **≥100 分**（游戏内提示「达到 100 分即可解锁扫荡」，且 100 分拿满奖励）——
**客户端配置查不到**（AS3 无常量、`Dungeon`/`VIP`/`Sweep` 表都没有，提示是 SWF 面板贴图文字），
故门槛依据 = **游戏内提示**；实现按 **110~130（=120±10）** 每轮随机上报战斗分稳过门槛（参考登高采菊的随机分写法，
`tasks/fu_lu_shou.dart` 的 `kFuLuShouScoreMin/Max` + `fuLuShouRollScore`）。
`info.everyWeekSetting.buffCopy` 字段存在但**客户端从不读**。
落地 `tasks/fu_lu_shou.dart`；点券那条（`againSure` 再挑战/扫荡）**不发**。

## 周末在线奖励

**周末在线奖励**（`Activity` **230**，`weekDay = "0;5;6"` = 周五/六/日）：档位 = `OnlineReward` 表 `960001..960006`，
筛选**按 `taskClass==96`**（`label` 是 getter、存档里恒为 `-1`）；`targetNum` 单位**秒**（120/300/600/1200 = 在线 2/5/10/20 分钟），
960006 是「累计领满前 5 档」的累计奖 —— ⚠️ **它会在前 5 档领完后当场变可领**，所以一键领必须
**循环重取 `status==2`**（每轮从最新存档取，直到没有新档位；否则就是用户报的「一次只能领一个」）。
档位状态在 `info.quest` 的 `status`（1 进行中 / 2 可领 / 3 已领），
领取 = `scene.questHandler.commitQuest {qId}`（`OnlineRewardMediator.as:24-33`），回包 `give`
（**末项常是 `type=="buff"`，其 `data` 里是 `BuffScene` 表键** → 日志/详情要查 `BuffScene.name`，别打裸 id，如 `101021`）。
**「进度本地推进」是对齐官方、不是自造**：`com/ywxgame/controller/OnlineTaskCmd.as:38-66` 用
`TimeFactory.createDownTime(targetNum − progress[targetId])` 起**本地倒计时**，每秒把 `progress` 往上推、到 0 置 `status=2`
（服务端不会主动推在线时长增长）。
落地 `tasks/weekend_online.dart`；我们的推导做成**纯函数**（锚点 + `serverTime` → 现在进度/还差几分钟），**不写回存档**。

## 永久时装

**永久时装**（`dailyTask` 面板，`Activity` 496）：签到 `scene.dailyTaskHandler.dailyTaskSignIn`，
在线奖励 = `info.quest[970002].status`（可领时=2），领取 `scene.questHandler.commitQuest {qId:970002}`；
进度/「还差 N 分钟」同上面那套本地推导（`daily_task_gift.dart`）。面板截止 = `startTime + DailyTaskHelper[Common.dailyTaskSpecial].continueTime 天`。

## 成长有礼（5 个页签）

**成长有礼（`growthChallenge`，`modules/growthChallenge/`）**：客户端一个入口聚合 **5 个页签**，
**各有各的路由，不能混**（`GrowthChallengeConst.as`：GC_BUFF / GC_LOGIN / GC_NEW_PLAYER / GC_NEW_FASHION / GC_TASK）：

| 页签 | 客户端领取 | 我们的日常 |
|---|---|---|
| 成长祝福 | `GCBuffMediator.as:25-26` → `commit({qId: GrowthHelper["1"].buffTaskId})` | **成长祝福**（`commitQuest {qId}`） |
| 登录奖励 | `GCLoginMediator.as:24-31` → `LoginRewardProxy.getReward({loginAct})` → `scene.activityHandler.getLandingReward` | **新成长登录有礼**（`growth_login_reward.dart`） |
| 新手有礼 | `GCNewPlayerMediator.as` → `NewPlayerTaskProxy(null,"GCNew")` → `commitQuest {qId}` | **新手有礼**（`new_player_gift.dart`） |
| 永久时装 | `GCNewFashionMediator.as:39-45` → `DailyTaskProxy` | **永久时装**（同「永久时装」条） |
| 成长挑战 | `GCTaskMediator.as:41-49` → `HWProxy`（`holidayWelfare` 视图，路由是 `getGrowthChallenge`） | **成长挑战**（`growth_challenge.dart`） |

- ⚠️ **成长祝福 ≠ 通天祝福**（这是踩过的坑）：**成长祝福** = `GrowthHelper["1"].buffTaskId`（实测 **839001**），
  任务行 `GrowthChallengeTask[839001]` = name「在线（领取每日祝福）」/ describe「登录领祝福」/ `resetType=1`（**每天可领**）；
  奖励 `Reward[12601]` = `type=buff`、`subType` 含 **`102051`** = `BuffScene` 的「**成长祝福灵魂加成**」。
  **通天祝福**是另一条、且**一次性**：`scene.giftHandler.getTongTianBuff`（`NewPlayerBuffMediator.as:27-31`）→
  `CommonConfig.tongtianBuffGiftId`（= `Common.tongtianBuffGiftId`，实测 `501`）+ `info.gift[id]` 记一笔；
  `Unify.as:797-803` 明确「领过就把 `newPlayerBuff` 从活动列表里隐藏」→ **天天发它必然回「buff已领取」**。
- **`GrowthHelper`** 其余字段：`growthBuffContinueTime`(180，天) / `growthNewPlayerTask`(6) + `growthNewPlayerTaskAdd`(8)
  （成长版新手任务天数）/ `levelMax` / `oneGrowthMoney` / `growthLandingReward` / `growthChallengeTime`。

**登录奖励（新成长登录有礼，活动 1840）**：8 档 = `LandingReward` 表 `landingType==100` 的行
（`GCLoginView.render:50` 的 `getDatas(100)`）；活动 id 取 `GrowthHelper[1].growthLandingReward`（**不硬编码**）。
点「领取」→ `scene.activityHandler.getLandingReward {loginAct: 活动id}`（`LoginRewardProxy.getReward:20-22`）；
存档 `info.landingReward = {day, lastGetTime, activeId}`：`day` = 已领到第几天，
「今天领没领」= `lastGetTime` 与服务器时间同月同日（`LoginRewardManager.todayIsGetReward:58-65`）；
可领 = 今天没领且 `day < 8`（`GCLoginView.update:120-156`）。

**新手有礼（`newPlayerTask`，成长版 `growthNewPlayerTask`）**：`belongDay` 1..6，每天 **5 条任务 + 1 个「完成第N天任务」礼包**
（礼包 = `shopId != -1` 那行、`taskType=20`；如 `981001..981006`(class 98) / `832901..832906`(class 83)，
其 `targetId` 列出当天那 5 条任务 id）。任务格点一下：`status==2` → `commitQuest {qId}`，否则跳转玩法
（`NPContentMediator.onClick:26-39`）。领取同样走 `commitQuest {qId}`。存档里是哪套（普通 98 / 成长 83）就领哪套；
礼包购买行**不碰**（不花点券/元宝）。

**新手有礼的 15 天窗口**（官方口径）：
- 起点 = 存档 `info.newPlayerStartTime`（毫秒，每角色一个；进档时客户端直接从回包取，`EnterRecordCmd.as:119`）。
- 第几天 = `ceil((serverTime - newPlayerStartTime) / 一天)`，起点 0 算第 1 天（`TaskManager.as:1222-1236`）——
  **不是自然日**，是从起点起每满 24 小时翻一天。
- 总天数 = `Common.newPlayerTask + Common.newPlayerTaskAdd + 1` = 6 + 8 + 1 = **15**（`NewPlayerTaskProxy.as:35-38`）。
- 入口显示窗 = `[newPlayerStartTime, newPlayerStartTime + 15 天 - 1 秒]`，出窗即隐藏（`ToolProxy.as:369-379`）；
  `getOverMinScoend`（`NewPlayerTaskProxy.as:40-46`）只是界面倒计时用的近似值，**不是**判定依据。
- 落地：`serverTime > 起点 + 15 天` 判「活动已结束」（`growth_reward.dart` 的 `newPlayerGiftExpired`）；
  进档时据此把已结束的新手福利步骤从方案里移出（`slot_ops.dart` 的 `_pruneExpiredNewbieSteps`）。
  起点为 0 / 缺配置 → 判不了，**不动方案**。
- ⚠️ 服务端从哪一毫秒开始拒领**未实测**，这里用的是官方客户端窗口。判早了会误删用户配置，
  所以只删「活动已结束」，「未开放 / 仅周末开放 / 配置加载失败」一律不删。

**成长挑战（`growthChallenge` 页签 5）**：
- **任务页** = `GrowthChallengeTask` 里 **`tabLabel==1`** 的行（`HW2View.render:30-46`），`status==2` → `commitQuest {qId}`。
  它们和成长祝福、成长版新手任务同在 **label 83** 桶里 → **一律按表键/行内 id 匹配**，绝不能整桶领。
- **等级奖励** = `GrowthChallengeReward` 表，`id = levelType*1000 + level`（1 免费 / 2 付费），
  `level = id % 1000`（官方 `HolidayWelfareVo.level`：id 去掉首位）。可领 = `level <= currLevel`
  且 `info.growthChallenge.lv >= levelType`（`getHasMoreWelfare`）且 `rewards` 里没有该 id
  （`GetRewardCommand.setData:53-84`）。领奖 = `scene.activityHandler.getGrowthChallenge {id}`。
- **等级** = `info.growthChallenge.exp` 按 `GrowthHelper.oneGrowthMoney`（`;` 分隔阈值）用
  `Unify.getExpIndex` 落档、封顶 `levelMax`（`GrowthManager.updateLevel:97-106`）。
- **存档** `info.growthChallenge = {lv, exp, rewards, endTime}`：`lv` = 已购档位（2 = 付费档已解锁）、
  `rewards` 的键 = 已领档、`endTime` = 截止毫秒。任务给的 `coin/growthExp` 由客户端本地加账
  （`GiveItemCmd.as:53-56`）—— 我们同一轮里领完任务后用新 exp 算可领档位。
- **付费档：解锁了就领，没解锁不领，也绝不买**（购买走 `buyGrowthChallenge`，我们不发）。

**白龙活动的一次性奖励（默认名「九尾奖励」）**：`WhiteDragonTask` 里 **`resetType==0`** 的行；
`taskClass==84` 是普通列、`85` 是**高级列**（`WDTRewardView.initData:58-89`）。高级列要
`info.whiteDragon.openTaskType[85]` 有值才解锁（`WDTRewardView.updateBtn:228-238`）——
**解锁了就领、没解锁不领**。领取同样 `commitQuest {qId}`（`GetRewardCommand.as:91-94`，**不是**新路由）。
「奖励」页签名 = `WhiteDragonHelper` 行 `titleName` 按 `;` 切分的**第 3 段**
（九尾那行 = `九尾圣狐;九尾任务;九尾奖励;超值折扣` → 「九尾奖励」，其它职业不同）；
`WhiteDragonTaskModule.createBtnText:56-76` 就是拿它当页签文字。

**新手养成（`whiteDragonTask`，存档 `info.whiteDragon`）**：每日 vs 一次性**只看配置表 `WhiteDragonTask` 行的 `resetType`**（与 `tabLabel` 一致）：

| `resetType` | `tabLabel` | 含义 | 例 |
|---|---|---|---|
| **1** | 0 | **每日任务**（一键领**只该领这批**） | `8440001..8440008`：在线10分钟 / 福星挑战 / 使用关卡道具 / 炼丹炉炼制 / 九宫玄塔 / 速通 / 精英挑战 / 竞技场挑战 |
| 0 | 4 | 「登录即可领取buff」（`WhiteDragonHelper[].buffTaskId`，职业专属双倍 buff） | `8440091..8440097` = 行内 id `4220059..4220065` |
| 0 | 1 / 2 / 3 | 一次性成长任务（等级 / 主线星数 / 战力） | 40 余条；`status==2` 时由 `nine_tail_reward` 领（未下发/未解锁的停在 0/1） |

- ⚠️ **表键 ≠ 行内 `id`**（表键 `8440001`，行内 `id` `4219969`）→ 取行必须**先按键、再按行内 id** 双查找（`rules/activity_white_dragon.dart` `_wdtRow`）。
  而且 **存档 `info.quest` 里 class-84 的任务 id 用的是「表键」**（`8440001..8440008`），**不是**行内 `id` ——
  拿行内 `id` 去比对会**恒为空**（2026-10-16 踩过：每日集合空 → 一键领不到、没有详情、职业名也看不到）。
  依据：`ref/zm5-assistant/new_player_daily.py:6` `DAILY_IDS = range(8440001, 8440009)`，
  且它用 `remaining(8440004, 3)` 去 `scene.questHandler.getQuestList` 的 `quest[].id` 里查。
- ⚠️ **别拿全部 class-84 任务判「已完成」**：那 40 余条一次性任务多数停在 `status==1`，`every(status==3)` 恒为 false
  → 状态永远判不出「已完成」（2026-10-16 修）。**新手养成**的判据只该看**每日那 8 条**；
  一次性那批归 `nine_tail_reward`（只领 `status==2`，高级列 `taskClass==85` 要 `openTaskType[85]` 已解锁）。
- **职业变体自动判定**：`info.whiteDragon.activityId` 就是当前职业的活动 id，用它去 `WhiteDragonHelper` 按 **`activityId` 匹配行**
  （**不能按行序号**，九尾那行是 1858），显示名取 `Activity[activityId].name`：
  1546 斗战胜佛 / 1547 旃檀功德佛 / 1548 瞬影天龙 / 1549 显圣真君 / 1550 净坛使者 / 1551 金身罗汉 / 1552 八部天龙 / 1858 九尾圣狐。
  行里还有 `continueTime`(90) / `buffTaskId` / `buffIcon` / `open_count`；**第 8 行（九尾）`buffTaskId=-1`
  → 别假设每行都有 buff**。
- ⚠️ **待核实**：`tabLabel=4` 那条「登录即可领取buff」表里写 `resetType=0`、可 describe 却是「每日登录」 ——
  到底每天重置还是一次性，**尚未实测**（若其实每天可领，是否并入「新手养成」一键领需用户拍板）。
- 结束时间 = `info.whiteDragon.expiredTime`（毫秒）。落地 `tasks/white_dragon.dart`。

## 龙宫寻宝

**龙宫寻宝**（`Activity` **2044**，模块 `game45`）：存档 `info.dragonTreasure = {activeId, map(字符串), pos(数字)}`
（`Game45Manager.as:32-34`）；掷骰 `scene.dragonTreasureHandler.goNext {type: 0}` 需**背包有寻宝令 `101048051`**（无则客户端不发）；
答题 `…guessChoose {answer: N}`，**正确答案恒为选项下标 0**（三处印证：`ShowWinLoseCmd.as:78,83`、元宵 `ShowResultCmd.as:77,82`、
`RTGuessView.as:77`）—— 题目是**客户端本地随机抽**的、服务端只收下标，**不存在「按题校验」**；
**该不该答题 = 本地地图表 `DragonTreasureMap_<map>` 落点行的 `event == "2"`**（`0`=奖励格 / `2`=答题格 / `3`、`99`=换图；
实测 `map 11` 41 格里只有 3 格 `event=2`）；领奖 = 存档 `info.quest` 里 **`taskClass==91 && status==2`** 逐条 `commitQuest`
（ref `ref/zm5-assistant/daily_auto.py:1872-1922`）。

## 云梯

**云梯**（`Activity` **2067**，模块 `cloudLadder`）：棋盘走到 `CloudLadderHelp[1].maxCount`(实测 120) 格；
每日免费步数 = `dayFreeCount`(实测 1) − `info.everyDaySetting.cloudLadderCount`（已用）。
免费挑战 `scene.activityHandler.cloudLadder {}`（**花点券的 `cloudLadderWithTicket` 我们不发**）；回包带
`operate[]`（每项 `start` / `point`(骰面) / `endPos`(落到第几格) / `event` / `give`）+ `cloudLadder{pos,event,reward}`
+ `everyDaySetting.cloudLadderCount`。落点 `event==1`（「再来一次」格）→ 客户端 `isFree` 为真，可**再免费走一步**
（`CloudLadderMediator.as:48-52` 置 `isFree`；再走判据 `remain > 0 || isFree`，`:88-93`）。
领奖 `scene.activityHandler.getCloudLadderReward {i}`，`i` = 里程碑下标：阈值 `cloudLadder="6;40;80;120"`
↔ 奖励 `rewardId="4450;4451;4452;4453"`。可领判据 = `pos ≥ 阈值[i]` 且 `cloudLadder.reward` 里没有 `i`
（`CloudLadderProxy.as:59-88` 的 `isCanGetReward`）。存档 `info.cloudLadder = {pos, event, reward}`，
其中 `reward = {下标: {time, reward:"4450"}}` 是**累积**的已领记录；**`pos` 缺省 = 0**（服务端省略零值字段，
实测新号进档里就没有 `pos` 这条）。
✅ **真服实测**（2026-10-20，账号 `test`，`tool/probe_cloud_ladder.dart --play`）：`cloudLadder {}` → `200` +
`operate[1 条 {start:0,point:6,endPos:6,event:0}]` + `everyDaySetting.cloudLadderCount` **0→1** + `cloudLadder{pos:6,event:0}`；
`getCloudLadderReward {i:0}` → `200` + `give`（3 件道具）+ `cloudLadder.reward["0"]`。
落地 `tasks/cloud_ladder.dart` + `tasks/service/rules/cloud_ladder.dart`（一次 run = 走完今日免费步、含「再来一次」续走 → 领已到未领的里程碑）。

## 双十一神汪卡

**双十一神汪卡**（模块 `double11Dog`，2026-11-10 落地）：活动 = `FunctionOpen.double11Dog__0`
（2026 期 = `Activity` **2075**「2026买就送活动」，2026/11/2 ~ 11/29；元宝奖池 `rewardGetActivityId` = 2077）。
- **可抽次数** = `Double11Common.dailyDrawNum`(实测 1) + `everyDaySetting.addDouble11LotteryCnt`
  − `everyDaySetting.double11LotteryCnt`（`D11DProxy.as:58`、`D11DPoolsView.as:137`）。
  `addDouble11LotteryCnt` 只会因**赠送**而 +1（全库只有 `EveryDaySetting.as` 读写它），
  所以它 > 0 = 今天已经送过卡。抽卡 `scene.activityHandler.double11Lottery {}`（`D11DProxy.as:159-168`），
  **抽完即按钮置灰、没有上限**（用户 2026-11-10 确认：有几张抽几张）。
- **激活** = `scene.activityHandler.activeDouble11Dog {id, type:0}`（`D11DProxy.as:113-124`；
  `D11DPoolsMediator.as:59-69` 里 `type:0` = 激活、`type:1` = 赠送）。
  每激活一张**消耗 1 张同类卡**（`Double11Dog.consume_count` = 1），给奖池加 `pool_yuanbao`；
  未激活的卡既不能送、也拿不到奖池份额。**我们不花元宝**（激活本身不扣元宝）。
- **赠送** = 把**已激活**（`data.dogPos[id]` 非空）且有存量（`data.dog_N`）的卡送给好友：
  `scene.activityHandler.double11Dog2Code {id, type:1}`（`D11DProxy.as:147-157`）。
  只有已激活的卡按钮才是 `currentPage == 1`（`D11DPoolsView.as` 的 Item）。
  回包带 **`cdkey`**（要玩家自己转给好友）并让 `addDouble11LotteryCnt + 1`。
  **只要生成赠送码就加次数，不要求对方领取**（用户 2026-11-10 确认）→ 每天送一次就够。
- **我们的做法**（2026-11-11）：抽完 / 赠送前先把「未激活且还有存量」的卡逐张激活
  （不激活就永远没有可赠送的卡）；赠送成功后立刻用换来的次数再抽一次，当天的次数不浪费。
- **卡数据来源**：官方进档 `CMD_START_REQUEST_DATA` 本来就发 `getDouble11Data {}`；
  我们复用 `PanelFacts.double11`（`services/panel_facts.dart`），**不额外多读**。
  回包顶层 `data` 就是最新卡状态（11 种 `dog_N` + `dogPos` + `codeLog`），
  抽 / 送的同形回包会就地更新它（`services/save_state/merge.dart` 的 `_applyPanel`）。
- **落地**：`tasks/double11_dog.dart`（一个任务：先激活 → 每天赠送一次 → 抽完当天次数；
  服务端回「次数已用完」按正常收尾，不算失败）、`services/double11_dog_ops.dart`
  （操作面板的抽 1 次 / 激活 / 赠送 / 兑换，纯运行态、不落盘）、
  `tasks/service/rules/double11_dog.dart`（剩余次数 / 今日送没送）、
  热表 `Double11Common` / `Double11Dog`（`cg1.dart::hotTables` + `gen_gameinfo.py` 同步）。
- ⚠️ **每日计数按账号共享**：多个存档共用 `everyDaySetting`，另一个档抽过就会回「次数已用完」——
  按正常收尾处理，不报失败。

## 成长之路·活跃度（`Liveness` 任务 + `LivenessReward` 档位）

> 客户端入口：日常 → 福利 → 成长之路·活跃度（`GrowthActiveView`）。**一个任务管两条奖励链**，
> 两条都要领，顺序固定：**先任务、后档位**。

**① 任务奖励**（`Liveness` 表，32 行）——「每日登录」「神秘商店购买3次」「完成灵宠采集1次」…

- 表键 = 行内 `id` = **`info.quest` 的 id**（`taskClass == label == 99`，`resetType == 1` 每日重置）；
- 做完后存档 `info.quest[id].status == 2`（可领），领取走**通用任务领取**
  `scene.questHandler.commitQuest {qId}`；
- 奖励里**含活跃度点数**（`activePoint`）—— 所以任务必须先领：不领点数不涨，
  档位永远差那么几点（用户 2026-10-25 报的现象：任务亮着绿字「可领」，档位却一直「还差 30 点」）。
- ⚠️ **点数必须客户端本地累加**：`commitQuest` 的回包**不带** `everyDaySetting`
  （服务端只在自己那边记点数），官方客户端就是在领取成功后本地加的 ——
  `GrowthProxy.as:35-41`（`commitBack`）：
  `EveryDaySetting.activePoint += LivenessVo.activePoint`，`EveryWeekSetting` 同样加。
  我们照做（`SaveState.addLivenessPoint`，`TaskContext.onLivenessPointGained` 上报）：
  - 不本地加 → 领完任务点数还是旧值 → 档位继续提示「差 N 点」，要**重登**才对
    （用户 2026-10-25 报的就是这个 bug）；
  - 本地加之后同一趟 run 里「刚够门槛」的档位当场领掉，不用等下一趟。
  - 只在 `code == 200` 时加；失败不加。

| 字段 | 含义（我们用到的） |
|---|---|
| `id` | 任务 id（= 存档 quest id） |
| `name` / `describe` | 任务名 / 一句说明（详情里优先用 `describe`） |
| `activePoint` | 这条值多少活跃度点（10 / 15 / 30 / 100） |
| `order` | 界面排序 |
| `level` / `levelMax` | 显示所需角色等级区间 |
| `openModule` / `openModuleParam` | 所属功能（`starMaze` / `fuLuShou` / `petTower`…）；用于判断功能是否已开 |
| `showPreTaskId` | 前置任务 id（`-1` = 无）；有值时前置没做完就**不显示** |
| `taskType` / `targetNum` / `targetId` / `dungeonId` / `perDungeonId` | 任务本体的计数条件（`targetNum` 是字符串） |
| `rewardId` | 奖励 id（对应 reward 表；**领取仍走 `commitQuest`，不用它发包**） |
| `resetType` | `1` = 每日重置 |

**② 档位奖励**（`LivenessReward` 表，日档 0 / 周档 1）—— 点数累积到门槛领一次：

- 可领判据：`everyDaySetting.activePoint >= activePoint`（周用 `everyWeekSetting`）且
  `livenessReward` 里**没有**该 id；`count == 0`（灰）/ `livenessType == 2`（隐藏）跳过；
- 领取 `scene.livenessHandler.getReward {rewardId}`（== 表里 `id`）；
- 存档已领记录：`info.everyDaySetting.livenessReward` / `info.everyWeekSetting.livenessReward`
  （`{id: 次数/true}`，key 是 id）。

### 显示条件（照官方 `GrowthActiveView.createItem`）

```as
var keys = ["level","dungeonId","showPreTaskId","levelMax"];
if (Unify.checkOpen(vo, keys) || TaskManager.getIns().getLivenessData(vo.id))  // 显示
```

也就是 **四个条件全满足**，或 **存档里已经有这条任务的记录**（已经接了 / 有进度）。

| 条件 | 官方判据（`Unify.checkOpen`） |
|---|---|
| `level` | `角色等级 >= level`。**按字面**，所以 `level: 9999`（「联盟贡献」）永远不满足 → 客户端**不显示**它 |
| `levelMax` | `角色等级 < levelMax`（**严格小于**，等于上限也不显示） |
| `dungeonId` | `-1` 或 **已通关该副本**（`isPassLevel` → `LevelRecord.passNum > 0`）。32 条里 **22 条**带它 |
| `showPreTaskId` | `-1` 或那条前置任务**已完成**（`status == 3`） |
| `openModule` | **不参与隐藏** —— 官方只拿它决定按钮是「前往」还是「领取」 |
| `levelMax: 999` | 就是「无上限」（`等级 < 999` 恒真） |

⚠️ **两个易错点**（2026-10-25 我们踩过）：
1. **漏 `dungeonId`** → 会把「副本还没打到」的任务全列出来，而它们在存档里没有记录，
   界面上就是一堆「未开始」（用户看到的就是这个）；
2. **拿 `openModule` 当隐藏条件** → 方向相反，会把本来能做的任务藏掉。

**认不出不隐藏**：角色等级 0（未进档）、`passedLevels` 为 null（没读到档）、前置任务在存档里
没有记录 —— 这些情况按「条件满足」处理。

另外：**存档里没有记录的任务，我们的详情里不列**。官方 `Item.update` 把它当「完成」
（文案「完成」+ 打勾图标、不给按钮），等于没有可操作性；列成「未开始」只是噪音。

⚠️ **未实测**：`showPreTaskId` 的语义是按「前置完成后才显示」推的（第三方参考实现只做了领奖、
没有任务列表可对照）；`commitQuest` 对 `taskClass==99` 的任务是否直接可用也**没有真服回包验证**
（失败会以 `code != 200` 记 failure，任务整体报失败 → 后台标红，不会静默）。

### 实现落点

- 任务：`tasks/liveness_reward.dart`（`LivenessRewardTask` + `LivenessTask` / `livenessTasks` /
  `livenessTaskVisible` / `claimableLivenessQuestIds` / `livenessAllDone`）；
- 状态与详情：`tasks/service/rules/growth.dart` 的 `LivenessRewardRule`
  （详情三组：**今日任务 → 日档位 → 周档位**）；
- 后台：`waitClaim` + `isFinished = livenessAllDone`（点数靠别的任务涨 → 不给时刻，等存档信号）；
- 实测：`Liveness` 32 条，等级起点 1/6/7/10/12/20/24/28/30/32/34/36/48，4 条有等级上限
  （≤24 / ≤30 各两条，高级号看不到），1 条有前置任务（使用点券 ← 990008），
  23 种 `openModule`；按等级粗算可见 20 级 20 条 / 30 级 25 条 / 48 级以上 27 条。
