# 机制 · 背包

> 自 `GAME-REF.md` §6 迁出（2026-10-16）。

## 背包容量 / 「背包满」判定

**背包容量 / 「背包满」判定**（`BagModelManager.as` / `BagVO.as`）——**完全在客户端本地算，**
**拦截点在发包之前**（不是等服务端回错）：
* 存档 `info.bag` 里 `item` 是**合并桶**（材料 + 消耗品混装，key = 9 位 subType），
  另有 `itemBagMax`（材料袋容量）、`consumablesBagMax`（消耗品袋容量）等标量；
  客户端按 `PropVo.isConsume` 把它拆成两个背包（`BagModelManager.as:128/155-171`）：
  `isConsume=1` → `useItemsBag`（容量 `consumablesBagMax`）、`=0` → `commonItemsBag`（容量 `itemBagMax`）。
* **空格数** = `BagVO.hasEmptyNum = _itemMax − _itemVos.length`（`BagVO.as:402`）；
  **条数不能跟单个容量直接比大小**（合并桶 vs 单袋容量会得出「超格」的假结论）。
  每袋条数 = **不同 id 数**（`buildFromObject` 每个 key 一个 `ItemVo`：`BagVO.as:23-33`；
  `addItem` 同 id 合并 count：`:35-72`）。
* **哪个字段决定归类**：`initItemBag`（`BagModelManager.as:155-171`）读的是
  **进档回包条目自带的 `isConsume`**（`ItemVo.isConsume` ← `VoBasic.buildFromObject` 逐键拷贝），
  **不是**运行时查 `Prop` 表；`Prop.isConsume` 只在「道具不在包里」时用
  （`getConfigVoById(id) as PropVo`）。真服实测某账号 67 件**两边全一致**。
* **第三个袋子：`cardItem`（卡牌道具，`isConsume == 2`）** —— `addItemByObj`
  （`BagModelManager.as:401-426`）判 `type=="item"` 时是**三分**：`0 → item common`、
  `1 → item use`、**`2 → ITEM_CARD`**（`:416-419`），进独立袋 `param1.cardItem`
  （`:115`，`currentBag` 由 `type` setter 切过去）。它**没有容量**（`initItemBag`
  只给材料 / 消耗品设 `*BagMax`，`:155-171`）、**不占材料 / 消耗品格**，也
  **不在仓库可存清单里**（`WarehouseModule.as:144` 背包侧只有 `item common` /
  `item use`）→ 那条 `bagToWarehouse` 官方客户端根本发不出来。
  **我们 2026-11-09 对齐**：`BagClass.card` + 回包 `isConsume == 2` 写 `bag.cardItem`
  + 右键菜单不给「存入仓库」+ 不占格、不入掉落预留估算；**使用 / 出售照旧**
  （用户拍板：允许出售，误存进仓库的历史条目也不动手清）。
* **「已拥有」判定** = `getUseItemNumById(id)`（`:569-577`）：**两个袋都查**，
  有一个就算有 → 已在包里的会堆叠、**不占新格**。
* 发奖励前判定 = `getHasEmptyBag(ids)`（`RequestProxy.as:309`）→
  `BagModelManager.getHasEmptyByItemIds`（`:827`）：**已在包里的道具会堆叠、不占新格**，
  只为「包里没有的那些」要格子；不够 → **客户端弹提示、一条路由都不发**。
  提示原文在 `Tips` 表：**419 = 「消耗品背包需要预留num个空格子」**、
  **420 = 「材料背包需要预留num个空格子」**（`num` = 该类需要的总数，两类都缺时用空格连接）。
* 实例（登高采菊）：`GameHighJumpMediator.as:31` `if(proxy.getHasEmptyBag([GHJProxy.helpVo.itemId]))`
  —— 通过才 `proxy.start({})`；配置 `ClimbHigh.itemId=50511037` 只是**预留格子**用的 id，
  真发的是 `subType=101022013`（黄菊，`isConsume=0` → 材料袋）。
  ⚠️ **这道守卫在官方客户端里实际判不动**：`helpVo.itemId` 是 **8 位**（`50511037`），
  而客户端查配置只认 **9/11 位** id（`ItemVoManager.getPropConfigName` 的
  `length == 9 || 11` 门 + `getPropClass` 取**前两位**），`createVo` 拿不到行 →
  该 id 被 `if(_loc4_ && …)` 跳过 → 守卫返回「放得下」。也就是说**官方在这个活动上
  也是先扣次数、再由服务端在结算时拒**（读码推断，未真机复核；我们的实现把这个
  **意图**落实对了：用实际发放的 9 位 id + 归档 `isConsume`）。
* **官方是"一个通用机制"**（查证 2026-10-13）：判据 `BagModelManager.getHasEmptyByItemIds(ids)`
  （:827，输入"将要发的道具 id"，输出**空串=放得下 / 非空=官方提示文案**）；
  门面 `getHasEmptyBag(ids)` 同时挂在 **`BasicView`（所有视图基类，:856）** 与
  **`RequestProxy`（所有代理基类，:309）** 上 —— 实现完全一样：**判 → 不通过就
  `alert(0, 文案)` 弹提示 → 返回 false**；调用惯例是一行守卫
  `if (…getHasEmptyBag([要发的 id])) { 才发请求 }`（**不通过就连包都不发** = 不领奖励）。
  全文约 12 个模块在用（登高采菊 / 国庆 / 师徒 / 跳一跳 / 扫荡 / 假日福利 / 炼丹 /
  装备 / 灵符…），各自只提供"我要发什么"。**文案是数据驱动的**（`Tips` 表 419/420）。
  它有三个固有局限：① **靠调用点自己记得调**（登高采菊那处还传了 8 位 id → 判不动，
  见上）；② **只有少数几个袋子有容量概念**（见下），其余袋子判不了；③ 服务端定的
  奖励（掉落/抽卡/邮件）事前不知道发什么。
* **哪些袋子会"满"**（2026-10-13 用户确认 + 源码/存档核对）：**道具（材料）、消耗品、
  时装、羽毛**这几类 —— 实践上会触发的就是它们（＋同源的仓库格）。
  源码 `BagModelManager.as:135-147` 另外还给 `equipBagMax`/`runeBagMax`/
  `formationFlagBagMax`/`petElfBagMax`/`itemWarehouseMax`/`consumablesWarehouseMax`/
  超仓 赋了容量；`magicweaponsBag` 写死 999。
  **大多数袋子根本没有容量的概念**：卡片 / 称号 / 仙灵 / 翅膀 / 宠物 / 器灵 / 表情 /
  宠物符箓·天赋 等在源码里**没有**赋 `itemMax`（`BagVO._itemMax` 默认 0），
  真服存档里也**没有**对应的 `*BagMax` 标量 —— 真服实测（2026-10-13 某账号）只有：
  `itemBagMax=48 consumablesBagMax=25 fashionBagMax=25 featherBagMax=12 equipBagMax=25
  runeBagMax=24 formationFlagBagMax=20 petElfBagMax=20 itemWarehouseMax=25
  consumablesWarehouseMax=25 superWareHouse*`（另有 `petMaxNum=18`，是宠物携带数，不是袋容量）。
  → **结论**：物品级判定只需覆盖「材料 / 消耗品」（我们已做，就是 `item` 合并桶里
  按 `isConsume` 拆的两类）；真要做时装/羽毛**奖励**，才需要加 `Fashion` 表与羽毛桶映射
  （`Feather` 表已为洗练加入，但奖励归类仍不需要）。
  **现在没有任务发这两类，不做**（`registry_test` 守着：声明了判不了的 id 会红，
  所以将来真需要时不会被糊弄过去）。
* 落地分层（我们）：**归档字段**拆包 → 底层 `bagUsage`/`bagRoomFor`（`app/lib/battle/bag.dart`）；
  **上层**任务元数据 `bagRewards`（四态：`items` 写死可判 / `itemsOf` **运行时现算**
  （白龙一次性奖励这类：可领行的 `rewardId` → `Reward.subType`）/ `none` 不发 /
  `deferred` 服务端才知道 —— **算得出来就别写 deferred**，否则包满不拦、白撞一次拒包）
  → 引擎逐步执行的**运行期检查**（`engine/pipeline.dart` `_bagSkipReason`，判定挂**运行期存档镜像**）
  → 放不下就 `⏭ 跳过` 这一步并写明原因（**不是**可执行性规则：这是"运行那一刻的环境条件"，
  不该预先在清单里标不可执行，也不该用进档快照判 —— 同一次运行里前面的步骤可能把包装满）；
  **公共层** `TaskContext.aborted`（`isBagFullError`）兜住没预料到的拒包 → 立刻中止、
  后续请求不再发。任务自己**一行背包代码都不写**；两段式任务（如登高采菊）另外
  「**任何结算失败就停手**」—— 这一轮的次数已白扣，再开局只是再白扣。
* **防"忘了调"**（官方机制的真正弱点）：`registry_test` 三条硬约束 —— 每个任务必须表态
  （三态）、`items` 的 id 必须是 9 位、且**必须能在 `Prop` 表里查到**（声明了却判不了 = 伪装成有保护，
  比没有更糟）；`deferred` 清单被冻结，新增必须有意为之。
* `Prop` 表：**key = 9 位 subType**（`101022013`），行内 `id` 才是 `50511037`；
  存档背包 key 与 Prop key 同一套（真服实测 67/67 命中）；`Fairy/Wing` 这类带等级后缀的写成 `<id>_<step>`。

## 背包道具操作

**背包道具操作**（`modules/backpack`，2026-10-14 从源码统一挖出，落地 `app/lib/services/bag_ops.dart`）：
触发链 = `BagView.menuBackFunction`（点道具弹右键菜单）→ `BagMediator.onSendMessage` 按菜单 type 分发 → `BackpackProxy` → 路由。

| 操作 | 路由 | body | 依据 |
|---|---|---|---|
| 出售（单件） | `scene.itemHandler.sellObject` | `{count, type, id}`；**`type=="item"` 时 `id` = 9 位 subType，其它类 `id` = entityId** | `SellItemCmd.as:28-54`、`BagMediator.as:82-84` |
| 使用 / 打开宝箱 | `scene.itemHandler.useItem` | `{index, count, id}` | `UseItemCmd.as:130-143`、`BagMediator.as:66-81` |
| 批量使用 / 一键使用 | `scene.itemHandler.batchUseItem` | `{id, count}` | `BackpackProxy.as:269-272`、`AllUseView.as:65-71` |
| 锁定 / 解锁 | `scene.equipHandler.lock` | `{entityId, type}`；回包 `equip{entityId, lock}` 更新本地 `lock` | `Unify.as:2230-2234`、`BagMediator.as:85-95` |
| 批量出售装备 | `scene.itemHandler.batchSellEquip` | ⚠️ **body 查不到**：唯一发送方 `BackpackProxy.sellItemMore:35-46` **当前构建无调用者**（死代码，与 `BackpackConstants` 的「一键出售」常量同样零引用）→ **我们改用循环逐件 `sellObject`**（客户端真会发的动作） | `BackpackProxy.as:35-46` |
| 批量出售符文 / 羽毛 / 精魄 | `batchSellRune` / `wingHandler.oneKeyDiscard` / `formationHandler.oneKeyDiscardFormationFlag` | `{qualitys: [int,…]}`（按**品质**批量，不是选件） | `SellItemMoreCmd.as:145-158` |
| **材料兑换（高换低）** | `scene.itemHandler.propExchange` | `{tId, sId, num}`：`tId` 目标、`sId` 源、`num` 数量（都是 9 位 subType） | `ServerConst.as:1242`、`PropExchProxy.as:15-17`、`PropExchView.as:171-177` |

* **道具出售接背包-仓库**（2026-11-09）：开启后先把仓库里选中的道具按 `warehouseToBag`
  取到背包，再逐种 `sellObject`；规则与配置界面的数量都按「背包 + 仓库」算。
* **服用丹药接背包-仓库**（2026-11-11）：与「道具出售 / 消耗品使用」同一套三步 ——
  数量按「背包 + 仓库」算、发包前 `warehouseToBag` 取料、每轮重读镜像。
  `useMedical` 回包只回显 `medicalId`，已吃颗数由客户端本地 +1
  （`HeartMedicalManager.setDataById` → `p1/p2.medical[9位表键]++`），
  机制与本项目镜像落地见 [`docs/mech/stove.md`](stove.md) §5。
* **消耗品使用多轮重新检测**（用户 2026-11-11）：有的消耗品用掉后会开出新的消耗品，
  所以每用掉一种就把清单重新盘一遍、现读背包；直到一整轮什么都没用掉为止，最多 20 轮。
  只处理用户清单里的 id，不会自动使用清单外的新道具。

## 材料兑换的「阶段」口径

**材料兑换的「阶段」口径**（`modules/propExchange`，2026-11-02 对着配置表逐条核对）：

* 能兑换的只有 `PropExchange` 表里的行（key = 9 位 subType，行带 `type` 与 `level`）。
  `type` **不是「材料种类」，而是互不相通的兑换链**：`2/3/4` = 部位材料（防具/头盔/武器，
  `101006xxx`），`5/6/7` = 草/矿/布（`101002/101003/101004xxx`）。
  表里另有 `101006101~144`、`101301xxx` 这些**各自独立 type** 的行 —— 它们跟上面两条链换不了。
* **阶段号 = 该 type 下按 `level` 升序的第 N 个**（目前 1..27）。每阶 3 个部位材料，
  序号就是 `101006(3N−2)/(3N−1)/(3N)`，`level` 每阶 +3（201..281）。
* 方向只有一个：**同 `type`、源 `level` ≥ 目标 `level`，1:1**
  （`PropExchView.as:96-108` 只把「同 type 且 level 不低于目标」的材料列进可选列表）。
  所以只能高阶段换低阶段；低换高换不了，同阶也没必要换。
* 界面上那个阶段名（化气凌云 / 流金 / … / **神将** / 摇光）取的是**该阶段能进阶成的防具名
  去掉部位后缀**（`EquAdvance` 防具行的 `targetId` → `Equipment.name`），与材料名
  （水猿鳞 / 羲和环…）**是两套叫法**：用户嘴里的「神将」= 第 20 阶，
  而 `101006028/029/030`（水渝甲 / 常仪发 / **羲和环**）是第 10 阶。
* 落地：`battle/material_deal.dart`（索引 / 阶段名 / 兑换）、`tasks/dungeon_run.dart`（执行）。
  **阶段号上限只准取 `PropExchangeIndex.maxStages`，不许在调用方写死**——
  2026-11-02 的「选神将换成羲和」就是执行层写死 `clamp(1, 10)` 造成的。

* **菜单可见性**（`MenuManager.as:339-473`）：`Prop.isSell==0` 禁「出售」、`isUse==0` 禁「使用」、`isBatch==1` 才出批量入口；
  装备 `level >= CommonConfig.equLevelSell`（真表值 100）禁售；`ItemVo.lock`（0/非 0）表示锁定。
  `Prop` 表是**热表**（随包，内置 `app/assets/gameinfo/Prop.json` 每行都带 `isSell/isUse/isBatch/isConsume`）。
* **货币不进背包**：点券 / 灵魂 / 元宝这些在 `Prop` 里 `isSell` 也是 1，但它们走存档 `coin`
  （`nameType == '货币'`、`propType == 1000`），背包里根本没有条目、也没有「出售」菜单 ——
  道具出售的候选 / 清单**显式排除** `propType == 1000`（`allSellablePropsOf`）。
* **菜单项按类型各不相同**（`MenuManager.as:339-392`，`local == "backpack"`）：
  `equipment` 穿戴(1)·出售(2)·锁定(22|23)；`fashion` 续费(5) 或 穿戴(1)+续费(5)；
  `item` 按 `propSubType==1` ? 使用(3)+分解(6) : 使用(3)+出售(2)（`isBatch==1` 时前面 `unshift` 全部使用(25)+批量使用(19)）；
  `amulet` 穿戴(1)+分解(6)；`rune` 穿戴(1)+出售(2)+锁定；`petElf` 只有穿戴(1)；
  `formationFlag` 穿戴(1)+分解(6)+锁定；**其余类型官方一个项都没有**。
  我们只画**有路由**的那些 —— 穿戴 / 分解 / 续费官方路由存在但我们没接，**一律不画**（P0：不发没验证过的包）。
* **我们的二级分类**（用户 2026-10-14 要求：仓库不再单列 tab，改成「物品」下的二级分类）：
  装备 = `equip` 桶；材料/消耗品 = `item` 桶按 `isConsume` 拆；仓库·材料/仓库·消耗品 = `warehouseItem`
  桶同样按 `isConsume` 拆（官方内部就是 `warehouseCommons`/`warehouseUses`，`WarehouseProxy.as:66-72`）；
  **幻兽 = `info.bag.fairy` 桶单独一个 tab**（2026-10-20 用户要求）；已装备的幻兽不在这个桶里，
  UI 从 `info.p1/p2.equipments.fairy` 补进来并标「已装备」（官方 `FairyManager.getAllActiveFairy` 同源）。
  幻兽 tab 只读：显示名称/等级/阶/经验，不参与出售/使用/多选。
  卡牌道具（`isConsume == 2`，官方袋 `cardItem`）= 「卡牌」档；旧数据还留在 `item` 桶里时
  也按条目自带的 `isConsume` 归这里（不显示成材料）。仓库里若出现这类条目（误存），
  按材料显示（官方 `initItemBag` 是「非 1 就进 warehouseCommons」）。
  其他道具 = 其余所有桶 + **判不出来的** item/warehouseItem 条目（缺 `isConsume` 且查不到 `Prop` 行 → 归这里，**不猜**）。
  仓库里的道具**只能取出**（官方对仓库道具也没有出售/使用/锁定菜单）。

## 仓库操作

**仓库操作**（`modules/warehouse` / `modules/superWarehouse`，同上，落地 `bag_ops.dart`）：

| 操作 | 路由 | body | 依据 |
|---|---|---|---|
| 查看仓库 | **无独立路由** —— 内容随 entry 一次性下发 `info.bag.warehouseItem` / `superWareHouseItem` | — | `EnterRecordCmd.as:98-120` |
| 存入仓库 | `scene.recordHandler.bagToWarehouse` | `{itemId, count}` | `WarehouseProxy.as:57-61` |
| 取出仓库 | `scene.recordHandler.warehouseToBag` | `{itemId, count}` | `WarehouseProxy.as:77-81` |
| 存入 / 取出超级仓库 | `bagToSuperWarehouse` / `superWarehouseToBag` | `{itemId, count}` | `WarehouseProxy.as:97-123` |
| **一键入库 / 一键入包** | `scene.recordHandler.syncBagAndWarehouse` | `{operateType}`：**1 = 背包→仓库（一键入库）**、**2 = 仓库→背包（一键入包）** | `WarehouseProxy.as:141-224`、`WarehouseModule.as:76-92` |

* **仓库镜像按「本地发起参数」更新，不吃回包字段**（`bagToWarehouseBack` 等回调就是用请求体的 `itemId/count`）；
  一键同步才用回包的 `moved` + `operateType`。超级仓库容量 = `EXP.spacePoint(等级) × VIP.superWarehouseBate − everyWeekSetting.spacePoint`。
* 联盟仓库是**另一套**（`scene.leagueHandler.sellItem/buyItem/…`），不属于个人仓库。
* **⚠️ 超级仓库：官方有、我们不提供**（用户 2026-10-14 要求删除该功能）。删掉的是**我们的 UI 与
  那两条路由**，官方机制照旧存在（`WarehouseProxy.as:97-139`）；`domain/bag.dart` 的
  `kBucketSuperWarehouse` 只留着**把该桶从「其他道具」分类里排除**，别让后人误以为官方没这功能。

## 我们的算法：双向（背包 ⇄ 仓库），2026-11-06 收口

用户报过两类反复出现的 bug：「材料消耗算不准」、「背包-仓库算法有问题」，
以及「四态和实际情况对不上」。根因是**同一件事有五份实现**，每份的取数范围
（只看背包 / 背包 + 仓库）、备选语义（配置里 `a+b` = 二选一）、
**判不了时的默认值**（当 0 还是当够）都不一样。现在只有一份：

| 环节 | 唯一实现 | 说明 |
|---|---|---|
| 「某件道具有几个」 | `domain/stock.dart` 的 `Stock` + `StockCount` | 返回**已知量 + 完整性**；`null` 只表示"读不到"，**不许当 0** |
| 「够不够 / 要搬几件 / 为什么不够」 | `domain/spend_plan.dart` 的 `planSpend` | 三值结论 `affordable / short / unknown`；搬运量取**实际差额** |
| 「从哪扣」 | `StockScope`（`bag` / `bagAndWarehouse` / `wallet`） | 是**数据**，写在 `TaskInfo.spendScope` 上，判定与执行读同一个字段 |
| 四态 | `tasks/service/gate.dart` 的 `GateOutcome` | 一条规则**一次求值**给出状态 + 后缀 + 详情，不再各钩子各算一套 |
| 领物品前腾位（存） | `domain/inventory_ops.dart` 的 `storeAllToWarehouse` | 先一键入库，仍不够就逐条全量存，仓满即停（白名单不搬） |
| 用材料前取料（取） | `domain/inventory_ops.dart` 的 `takeNeeds` / `takeFromWarehouse` | 从仓库 + 背包检索，把还不够的材料搬回背包；搬运量来自 `planSpend().moves` |

### 范围（用户 2026-11-06 拍板）

* **刷图过程中**喝药 / 还魂丹 / 掉落放不放得下 → **只看背包**（界面里打不开背包，仓库取不出来）；
* **进本道具**（`Dungeon.consume_type == "item"`，全表只有天马苑 / 灵花圃 / 清风廊 / 幽竹谷 4 关）
  → 背包 + 仓库，**进本前补齐**；
* 强化 / 进阶 / 洗练 / 炼丹 / 开格 / 称号进阶 → 背包 + 仓库（主界面动作，可以先取）；
* 金币 / 票 / 灵魂 → `wallet`（不在背包桶里）。

开关 `SlotSettings.bagWarehouse` 关闭时，`bagAndWarehouse` **自动退化成 `bag`** ——
由 `Stock` 自己判，调用方不要再写 `if (enabled)`。

### 装备洗练的「保留 / 替换」（2026-11-09）

* 洗练 `scene.equipHandler.reset` 只产生**候选属性**（回包 `attr`），真正生效要走
  `scene.equipHandler.confirmReset {entityId, index, sure}`：
  **`sure=1` = 采用新属性（替换），`sure=0` = 保留原属性**。
  依据 `WashMediator.as:33-47`（`btn_bl` → 0、`btn_th` → 1）与 `WashView.as:256-267`
  （新属性 = 原装备克隆后 `buildFromObject(resetResp.attr)`）。
* 我们的策略（用户 2026-11-09 拍板）：**新属性战力严格更高才替换**，否则发 `sure=0` 保留原属性。
  战力唯一算法 = `domain/equipment.dart::equipmentPowerOf`（官方 `FightPowerManager`
  + `PowerAttribute` 行 1）。回包没有 `attr`（判不了）时按替换兜底并写 debug 日志。
* 替换成功后要把采用的属性写回会话镜像（`applyEquipUpdate`），否则下一轮比较用的还是旧属性。

### 判不了 = 红色「数据未就绪」，不许说成「不足」

`StockCount.complete == false`（仓库桶认不出 / 没进档）时，
`planSpend` 只会给 `unknown`，四态是**红色 + 「数据未就绪：…」**。
老的写法是 `counter(id) ?? 0`，于是「读不到」被说成「一个都没有」。

### 两个方向，两个动作（绝不混用）

算法只有两句话（用户 2026-11-06 拍板，**刻意保持简单**）：

| 方向 | 什么时候 | 动作 | 代码 |
|---|---|---|---|
| **存**（腾位） | 背包放不下时（引擎每步开始前判） | 一键入库（合并同种）→ 仍放不下就**全量存**（材料袋 + 消耗品袋），仓满即停 | `domain/inventory_ops.dart::storeAllToWarehouse` |
| **取**（取料） | 用材料之前（引擎按 `spends` 声明 / 任务按运行时数量） | 背包 + 仓库同查，仓库有就按 id 精确取差额 | `domain/inventory_ops.dart::takeNeeds` |

### 现行算法（2026-11-08 重写，只有三句）

1. **存**：背包满了 → 先一键入库（`syncBagAndWarehouse{operateType: 1}`）→ 仍放不下
   就把背包里的东西**逐条全量存**（`bagToWarehouse {itemId, count}`），直到仓库存满。
2. **取**：用物品时背包 + 仓库同查，发现它在仓库就自动取出（`warehouseToBag`）。
3. **白名单**：本次要用的 + 本次已经取过的，不主动往仓库里存。

**为什么"一键入库"不能单独用**：它只合并**仓库里已有同种**的道具
（`Tips` 表 1282：「确定将背包中相同的道具（包含材料和消耗品）合并至仓库中吗?」，
`startSyncBack` 里 `moved` 为空时提示「无相同道具」）。背包被"仓库里没有的新种类"
塞满时它一件也搬不动 —— 这就是老实现"背包满了却腾不出格子"的全部原因。所以第 2 步
（逐条全量存）是必需的，不是可选优化。

**反过来，白名单非空时跳过一键入库**：整批合并排不掉单品，刚取出来的材料会被它
原路搬回仓库。逐条存对同种也是并入已有堆，跳过合并不损失能力，只多一点包。

**顺序：先腾位、后取料**。反了就会互相抵消 —— 老 `makeRoom()` 在取料**中途**调
一键入库，把刚搬出来的材料又搬回去。那个函数已删除，别再写回来。

**能力层唯一**：只有 `inventory_ops.dart` 能发 `bagToWarehouse` /
`warehouseToBag` / `syncBagAndWarehouse`；任务与引擎都经它。

**取料声明化**：任务写 `spends: SpendSpec.table()`，引擎按
`assets/routes/spend.json`（表 + 行模板）算需求，跑之前统一取料；依赖运行时选中值的
写 `SpendSpec.runtime()`，在 run 里调 `ctx.ensureItemNeeds`（同一条通道）。
行模板只认 `${arg.*}`（步骤参数）/ `${item.*}`（任务给的变量）/ `${info.*}`（存档），
求值失败一律判「数据未就绪」，**绝不猜**。

**8 位 / 9 位编号**：配置里的 `consume_subType` 是 8 位真 id（`50515057`），存档键是
9 位（`101030001`）。换算在 `spend_decl.dart::resolveArchiveId`；同一 8 位 id 被多行
复用时**按名字唯一化**，不唯一判「数据未就绪」（`101030129`「青雀凝华」就复用了
`50515057`，不能"取第一个"）。通用查询侧（`bag.dart::bagItemIdAlternates`）改成
**把复用的每一行都查一遍再求和** —— 老实现遇到复用直接 `return` 第一行，站在
青雀凝华那行就永远数不到燕之翼。

### 高换低（材料 1:1 兑换）也走「背包 + 仓库」

`tasks/equip_ops.dart::advanceExchangeSourcesOf` 以前只摊 `bag.item` 一个桶 ——
**源材料在仓库就等于没有**。用户 2026-11-08 报「装备洗练已经用上背包-仓库算法，
装备进阶还没有，必须手动把材料放进背包才提示可执行」就是这一条：洗练吃直接材料
（`planSpend` 本来就 `bagAndWarehouse`），进阶在直接材料不够时要靠高换低，而
一键入库 / 腾位会把背包整个存进仓库 → 芯片判「进阶材料不足」，跑起来一笔都不换。

现在两条约束：

1. **数**：源材料的候选 id 取 `item` ∪ `warehouseItem`，数量走调用方给的 `count`
   （四态传 `ctx.counterOf(task.spendScope)`、run 传同一个），开关关着时 `Stock`
   自己退化成只看背包；
2. **取**：`propExchange` 只认背包 —— 兑换前先 `ctx.ensureItemNeeds` 把源从仓库取进
   背包（同一条取料通道 + 记账），取不动就整步按「材料不足」停，不裸发。

> 判据只此一处：`advanceExchangeCovers`（四态）/ `advanceExchangePlanOf`（run）
> 共用 `advanceExchangeSourcesOf`，别在外面再写一份「够不够换」。

**刷图三处背包检查都先腾位再放弃（2026-11-09）**：跑前预检（`dungeonBagPrecheck`
判不够）、轮边界实测（`BagWatch.afterRound`）、翻牌被拒，这三处以前都直接跳过 /
挂起 —— 用户开着背包-仓库算法照样报「材料背包剩 4 格，需 5 格」，因为引擎的
`_storeForStep` 只对声明 `BagRewards.items` 的步骤生效，精英声明的是
`BagRewards.deferred()`，`ctx.makeRoom` 更是一个调用点都没有（死代码）。
现在三处都是「**先 `makeRoom` 腾位 → 重判 → 腾不出来才跳过 / 挂起**」；
打不开背包的关（`canOpenBagIn == false`）维持直接停 —— 官方客户端在那些关里连
背包界面都没有，仓库路由无依据，不赌。腾位白名单 = 进本道具 + 关内消耗品 +
还魂丹（`dungeon_run.dart::dungeonKeepNeeds`），这三类是副本运行要用的，搬走
下一轮就没药可用。

### 文案口径（2026-11-08 用户复测后统一）

* **搬运日志**一律写成 `从仓库取 燕之翼（101030001）×1`：
  名字给用户读，编号留给排查 —— 这一整类 bug（8/9 位、同号不同名）全靠那串数字定位。
  名字查不到就只打编号，**不编名字**（`inventory_ops.dart::_itemLabel`）。
* **四态后缀点名对象**：`可执行 · 燕之翼 可解锁`，不是 `12 只可解锁`。
  后者答的是"表里还剩几只是没有的"，而这一步跑起来只解锁**一只**。
  多只材料都够 → `金鹏之翼 等 3 只可解锁`（表序第一只 + 只数，不排一串）。
* **拦的理由也点名**：`激活材料不足（如 金鹏之翼）`，用户一眼能对账。

### 守卫

* `test/arch/arch_test.dart` **A26**：`lib/tasks/**` 里不许再出现
  `bagItemCount` / `warehouseItemCount` / `effectiveCount`（未迁移清单**只许变短**）。
* `test/tasks/spend_guard_test.dart`：会扣道具的路由，所属任务必须表态 `spends`；
  声明 `table` 的任务必须在 `spend.json` 里查得到行；声明 `none` 的不许发扣道具路由。
* `test/engine/spend_take_test.dart`：拿**真的** `wing_unlock` + 真的 Wing/Prop 行，
  把「材料只在仓库」跑一遍整条链 —— 断言发包顺序是
  `warehouseToBag` 在 `wingHandler.upgrade` **之前**。这一条直接钉住用户报的那个 bug
  （任务没读 `consume_*` → 裸发 upgrade → 服务端「道具数量不足」）。
* `test/tasks/wing_unlock_gate_test.dart`：四态侧的几条 —— 仓库**参与**计数
  （开关打开时 `101030001` 在仓库就算够），判的是「**任意一只**解锁得了」而不是
  「表里第一只」，且后缀点名到翅膀（`燕之翼 可解锁` / `金鹏之翼 等 2 只可解锁`）。
  四态不读配置（A31），按第一只算就会拿金鹏之翼的激活道具去否决燕之翼的步骤，
  芯片写着「激活材料不足」而 run 其实跑得通。
* `test/tasks/equip_advance_test.dart`：高换低的源材料**只在仓库**时，四态仍是
  `可高换低`，真跑的发包顺序是 `warehouseToBag` → `propExchange` → `advance`
  （源在背包时一条搬运都不发；开关关着时判材料不足）。

## 排查：先看包新不新

**排查先看包新不新**：`dist/windows/runtime/app.so` 的时间戳必须晚于源码改动，
且 `runtime/flutter_assets/assets/routes/` 里要有 `spend.json`。2026-11-08 用户复测
仍失败，就是因为跑的还是旧包（`app.so` 停在改动之前、`assets/routes/` 只有
`guard.json`），日志里那句 `翅膀已到顶（解锁失败）` 是新代码**根本不会再输出**的旧文案。
启动时 `[boot]` 现在会打一行 `消耗声明 N 条：…`（空表则 WARN），一眼能认出跑的是哪版。
