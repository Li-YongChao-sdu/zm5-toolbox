# 消耗口径：唯一的答案，而不是"更统一的答案"

> **已归档**（2026-11-07 已实施；`flutter analyze lib test` 干净，**3081 个测试全绿**）。
> 现行规则已收进 [`TASK-FACES.md`](../TASK-FACES.md) §10（声明 `spends` / 只走 `Stock` / 唯一预演实现）；
> 本文是实施记录，追溯用。
> 背景：2026-11-06 第一次收口建了 `Stock → planSpend → GateOutcome`，只统一了
> **判定侧**；执行侧仍可另算一遍。本方案消灭的不是"算得不一样"，而是
> **"还能算第二遍"这件事本身**。实施结果见 §8。

## 1. 病灶：抽象建好了，旧路没拆

三条证据，全部来自现在的代码：

| 现象 | 位置 | 说明 |
|---|---|---|
| 执行侧仍自己判"够不够" | `lib/tasks/equip_wash.dart:94` | 调 `equResetShortageOf`（内部 `bagItemCount`，只看背包）；gate 那边看背包+仓库 → 绿了也说不足 |
| 账本有两份，其中一份是死代码 | `lib/domain/run_ledger.dart`（0 调用）、`lib/tasks/bag_warehouse_helper.dart:166` | `RunLedger` 是通用实现，没人用；helper 里又内联写了一遍 `warehouseMoved` |
| 库存有 5 个构造口 | `daily_task.dart:508`、`bag_warehouse_helper.dart:41/51`、`consumption.dart:121`、`run_ledger.dart:27` | 每处自己决定 `warehouseEnabled` / 账本 / propTable，口径从这里就开始分叉 |

守卫 A26 拦不住，是因为它**只认符号名**：`equip_wash` 里没有 `bagItemCount` 字样，
`bagItemCount` 躲在 `domain/equ_reset.dart` 的函数体里 —— 守卫看到的那行完全合格。

一句话：**问题不在"写错了"，在"写第二遍是允许的"。**

## 2. 不变式（改造后必须永远成立的四条）

1. **I1 只有一个函数回答"够不够"**：`planSpend`。领域层不存在第二个。
2. **I2 只有一个对象代表"现在有多少"**：`Stock`，且只从一个工厂造。
3. **I3 判定与执行消费同一个 `SpendPlan` 实例**，不是各自求值。
4. **I4 "能做几次"也由 plan 回答**（`timesCovered`），循环上限和界面后缀是同一个数。

I3 是关键：现在 gate 里 `planSpend(...)` 算一次，run 里再算一次（还是另一套），
两次之间材料变了（前面步骤消耗）、镜像没刷（刚搬完）、口径不同（背包 vs 背包+仓库），
**任何一条都能让两句话打起来**。只要两次求值，就必然有一天对不上。

## 3. 四个动作

### A. 库存只从一个工厂造（I2）

```dart
// domain/stock.dart —— 全项目唯一构造口
Stock.of({
  Object? info,                                // 存档镜像（可空）
  int? Function(String)? bagCount,             // 外部注入时优先
  int? Function(String)? warehouseCount,
  bool warehouseEnabled = false,
  Object? propTable,                           // 8/9 位 id 互通
  RunLedger? ledger,                           // 本次 run 的搬运账本
});
```

删除 `daily_task.dart` / `bag_warehouse_helper.dart` / `consumption.dart` 里的 5 处
内联 `Stock(...)`，各自改成 `Stock.of(...)` + 不同入参。**入参不同是允许的，
"自己拼一个 Stock" 不允许。**

### B. 账本只留 `RunLedger`（I2 的延伸）

`RunLedger` 已经是正确实现（背包 +已搬入 / 仓库 − 已搬出），只是没人接。
把它挂到 `TaskContext` 上，替掉 `warehouseMoved`：

```dart
class TaskContext {
  final RunLedger ledger;                 // 唯一账本
  late final Stock stock = Stock.of(..., ledger: ledger);
}
```

搬成功 → `ledger.recordMove(id, n)`；之后任何判定读 `ctx.stock` 自动看到。

### C. 求值和搬料绑成一个对象（I3、I4）

```dart
extension SpendOnTask on TaskContext {
  /// 唯一求值：库存 = ctx.stock（带账本）、范围 = ctx.spendScope（与 gate 同源）
  SpendPlan planFor(List<ItemNeed> needs, {int times = 1});

  /// 唯一执行：按 plan.moves 搬料 + 记账。返回 false = 搬不动（背包没格 / 仓库不足）
  Future<bool> applyPlan(SpendPlan plan);
}
```

任务的 `run` 从此只有一种写法：

```dart
final plan = ctx.planFor(needs, times: target);
if (!plan.affordable) { /* 与 gate 同一句结论 */ }
if (!await ctx.applyPlan(plan)) { /* 取料失败 */ }
```

**拿不到"只判不搬"的东西，也拿不到"只搬不判"的东西** —— 它们是一个对象。

`times` 维度加在 `planSpend` 里：给单次需求 + 总可用量，返回 `timesCovered`
（同一批料够几次）。gate 后缀写「3/10 次」，`run` 的循环上限就是 3。
**判定说几次，执行就几次，日志里不可能再出现"显示可洗却只洗 1 次"。**

`TaskContext.spendScope` 由 `pipeline.dart:308` 从 `taskInfo.spendScope` 传入
—— 和 gate 读的是**同一个字段**，仍然"是数据不是约定"。

### D. 删掉旧的判定函数（I1）

不是标 `@Deprecated`，是**删除**。删除是唯一可靠的守卫：调不到。

已知待删（迁完即删）：

- `domain/equ_reset.dart:66` `equResetShortageOf`
- `tasks/equip_ops.dart:173` `refineAffordable`、`:314` `advanceShortagesOf`
- `domain/magic_weapon_ops.dart:223` `magicWeaponOpsNeedsEnough`
- `infra/stove_catalog.dart:180` `hasEnoughMaterials`
- `battle/consumption.dart:110` `consumptionShortage`（改返回 `SpendPlan`）

删的时候**不要一次删光**：先给新接口 → 迁 1 个任务（`equip_wash` 当样板）→ 验证 →
批量迁 → 最后删。顺序反了会得到 200 个编译错误，虽然能定位但没法分小步验证。

## 4. 守卫：把"能不能写第二遍"变成编译/测试问题

| 编号 | 规则 | 为什么它拦得住 |
|---|---|---|
| A27 | `lib/domain/**` 除 `spend_plan.dart` 外，不得定义名字匹配 `Shortage\|Affordable\|Enough\|CanAfford` 的函数 | 从"禁具体符号"升级到"禁这一类问题的名字"，换个壳也叫不出来 |
| A28 | `lib/tasks/**` 的 `run(` 方法体里不得调用上述命名的函数 | 防回潮；函数删干净后天然满足 |
| A29 | `Stock(` 只许出现在 `lib/domain/stock.dart`；外部一律 `Stock.of(...)` | 掐掉"自己拼一份库存"的口子 |
| A30 | `warehouseMoved` 之类自建账本禁止出现在 `lib/tasks/**` | 只留 `RunLedger` |

## 5. 验收：一条契约测试，而不是 N 个单测

新增 `test/contract/spend_consistency_test.dart`，对**每个消耗型任务**参数化跑三场景：

| 场景 | 期望 |
|---|---|
| 背包够 | gate 绿 · run 成功 · 日志无「不足」 |
| 背包 0 / 仓库够 | gate 绿 · run 先搬后干 · 日志有「从仓库取」· **不得报不足** |
| 都 0 | gate 红 · run 前置拦截 · 文案一字不差 |

核心断言只有一句：

```dart
expect(gateVerdict, runVerdict);   // 判定说行，执行就得行
```

这条测试就是"两套口径"的**检测器**：以后谁再自己算一遍，第三个场景（仓库够、背包空）
立刻红。它比任何文档都可靠。

## 6. 落地顺序与影响面

| 步 | 内容 | 影响 |
|---|---|---|
| 1 | `Stock.of` + `RunLedger` 接线 + `TaskContext.spendScope` | 底座，不改行为 |
| 2 | `planFor` / `applyPlan` + `SpendPlan.timesCovered` | 新能力，旧调用不动 |
| 3 | `equip_wash` 当样板迁（含"够几次"后缀） | 修掉当前这个 bug |
| 4 | 按清单批量迁：强化 / 进阶 / 炼丹 / 羽毛 / 法宝 / 洗练系列 | 逐个可验证 |
| 5 | 删旧函数，开 A27–A30 | 从此写不出第二遍 |
| 6 | 契约测试铺满消耗型任务 | 长期防复发 |

## 7. 不做的事

- 不做"多套口径时自动对齐"—— 对齐器本身又是一套口径
- 不给旧函数留 deprecated 通道 —— 留一天就有人用一天
- 不把 `planSpend` 改成异步 / 发请求 —— 它是纯函数，搬料在 `applyPlan`

## 8. 实施结果（2026-11-07）

四条不变式全部落地，`flutter analyze lib test` 干净、**3081 测试全绿**。

| 不变式 | 落点 |
|---|---|
| I1 只有 `planSpend` | `planSpendTimes` 是带次数的唯一求值；`equResetShortageOf` / `refineAffordable` / `advanceShortagesOf` 的默认口径 / `magicWeaponOpsNeedsEnough` / `hasEnoughMaterials` / `advanceMaterialsEnough` / `advanceMaterialsStateOf` / `effectiveCount` **全部删除** |
| I2 只有 `Stock.of` | 工厂加 `bagCount` / `warehouseCount` / `ledger`；5 处内联 `Stock(...)` 全部收走（A29 守着） |
| I3 一次求值两处消费 | `TaskContext.planFor(...)` + `applyPlan(plan)`；`TaskContext.spendScope` 由 `pipeline` 从 `taskInfo.spendScope` 传入 |
| I4 次数同源 | `SpendPlan.timesAsked` / `timesCovered` / `canStart` / `executableTimes`，判定后缀与执行次数读同一个数 |

迁移的任务：装备洗练、装备强化、装备进阶（含高换低）、丹药合成、羽毛合成、升三级炼丹炉、法宝操作（合成/升级/进阶）。

`RunLedger` 接线：`TaskContext.ledger` 是唯一账本，`warehouseMoved` 已删（A30 守着）。

守卫：A26（计数与旧判定函数名）+ A27（domain 不许定义"够不够"）+ A29（`Stock(` 单点）+ A30（`RunLedger(` 单点）。

契约测试：`test/contract/spend_consistency_test.dart` —— 「背包 0 / 仓库够」这个场景就是本次 bug 的回归，任何人再自己算一遍立刻红。

用户报的「装备洗练显示可执行、执行说材料不足」有两个成因，都已修：

1. 执行侧用 `equResetShortageOf`（只看背包、不带搬运账本）另算一遍 → 删，改 `planFor`；
2. 判定问"能不能洗一次"、执行要洗 `times` 次 → `planSpendTimes` 给出"够洗几次"，后缀写「可洗 N 次」，日志也不再对已洗成的次数说"材料不足"（改成"材料用完"）。

## 9. 第二轮：执行侧"取料"也收进引擎（2026-11-08）

### 病灶：判定统一了，**取料**还靠"各任务自己记得"

用户报「存档 4 开了背包-仓库算法、仓库里有燕之翼，解锁却失败」。追下去发现
`wing_grow._unlock` 直接发 `scene.wingHandler.upgrade`，**没有任何材料处理**；
全项目没有一处读 `Wing.consume_subType/consume_count`；`WingUnlockRule` 只数
"还有几只翅膀没解锁"，于是芯片是绿的、服务端回「道具数量不足」（`zm5.log:23476`）。

这不是"某处写错了"，而是**"取料"这件事没有归属**：`ensureItemNeeds` 存在，但
要靠每个任务自己记得调。漏一个就是一个 bug，且判定侧看不出来 —— 因为判定侧
（`planSpend`）压根不知道"这一步花什么"。

### 三条动作

**A. 消耗是数据，不是代码（`assets/routes/spend.json`）**

路由 → `{table, row, scope, note}`，`row` 是模板：`${arg.*}`（步骤参数）、
`${item.*}`（任务提供的运行时变量）、`${info.*}`（存档字段），支持 `+`/`-` 与拼接。
任务侧只写一行 `spends: SpendSpec.table()`；数量只有运行时才知道的写
`SpendSpec.runtime()`（任务自己算，但**取料仍走同一条通道**）；确实不花道具的
写 `SpendSpec.none()`。三者在类型上互斥，`null` 会被守卫判红。

**B. 引擎按声明调度，顺序固定：先取料、后腾位**

`pipeline._takeForStep` 在每步开始时按 `spends` 取料；`_storeForStep` 只在
"奖励放不下"时腾位。**两者绝不交错** —— 老 `makeRoom()` 在取料中途调一键入库，
会把刚取出来的材料又存回去（`keep` 白名单就是为此而生：本次要用的 + 本次已取过的
不往仓库搬）。

**C. 能力层唯一（`domain/inventory_ops.dart`）**

只有这一处能发 `bagToWarehouse` / `warehouseToBag` / `syncBagAndWarehouse`。
它实现的就是用户给的三句话：

1. 背包满 → 先一键入库 → 仍放不下就**逐条全量存**（整条搬，不拆半件），仓满即停；
2. 用物品时背包 + 仓库同查，在仓库就自动取出；
3. 白名单里的不搬。

**一键入库为什么不能单独用**：它只合并"仓库里已有同种"的道具（`Tips` 1282、
`WarehouseProxy.as:146-224` 的「无相同道具」）。背包被新种类塞满时它一件也搬不动 ——
老实现把这种失败报成「仓库已满」，用户看到的原因完全是错的。

### 运行时才知的消耗怎么不被写死

| 情况 | 处理 |
|---|---|
| 消耗在表里，行号/数量由步骤参数决定 | `table()` + 模板（`${arg.cfg.series}_${item.level + 1}`） |
| 消耗在表里，但数量要跑一次接口才知道 | `table()` + `spendVars` 回调提供 `${item.n}` |
| 消耗根本不在表里（如"把背包里某类道具全用掉"） | `runtime()`，任务内 `ctx.ensureInBag` / `ensureItemNeeds` |
| 一次任务要花**多行**消耗（多选目标，如翅膀解锁挑了好几只） | `runtime()` + 逐只 `ensureItemNeeds`（行模板只吃得下单个 `arg.cfg.series`，多选时它是 `List`，`table()` 会求值失败 → 整步被跳过） |
| 表里查不到、又必须表态 | `spend_guard_test.dart` 的路由白名单，一行一个依据，新增必须写理由 |

### 8 位 / 9 位 id：不许"取第一行"

`Prop` 表里 8 位真 id 会被多行复用（`50515057` = 燕之翼 `101030001` + 青雀凝华
`101030129`）。`resolveArchiveId` 按名字唯一化，不唯一判「数据未就绪」；
`bagItemIdAlternates` 把每一行都查一遍再求和 —— 两处都不再"取第一行"。

### 验收

| 项 | 结果 |
|---|---|
| `flutter analyze` | 0 issue |
| 单测 | `inventory_ops_test` 13 + `spend_decl_test` 11 + `bag_test` 新增 3 |
| 守卫 | `spend_guard_test`：路由白名单 / 声明必填 / 空声明 / `none` 不得发扣道具路由 |
| 用户报的那个 bug | 翅膀解锁现在会先把 `101030001` 从仓库取进背包，不够则跳过并写明缺口 |



## 10. 第三轮：高换低收成**一个接口**（2026-11-08）

### 问题

用户原话：「装备洗练已经应用上了背包-仓库算法，但是装备进阶还没有，我必须手动将
材料放入背包中，装备进阶才提示可执行」「炼丹炉也存在类似的问题？是高换低都存在
类似的问题吗，不能将高换低抽象成一个函数？」

答案：**4 份实现，只有 2 份口径对**。

| 高换低用在哪 | 数量从哪来 | 结论 |
|---|---|---|
| 装备进阶 `equip_ops.advanceExchangeSourcesOf` | 自己摊 `bag.item` ∪ 仓库条目 | ❌ 只数背包 |
| 法宝 `magic_weapon_ops.magicWeaponOpsExchangePlan` | `stock.count(..., kBagWarehouseScope)` | ✅ |
| 炼丹炉合成 `stove_compose.exchangeMaterial` | `stove.materialCount`（遍历 `bag.item`） | ❌ |
| 冲三级炉 `stove_level_three._exchange` | 同上 | ❌ |

四处都**各自发兑换包**，也各自决定「源够不够」。

### 接口

```dart
// domain/exchange_plan.dart —— 纯函数，只读 Stock + 兑换表
ExchangePlan planExchange({
  required List<ItemNeed> needs,
  required Stock stock,              // 数量口径唯一来源
  required PropExchangeIndex index,
  StockScope scope = kBagWarehouseScope,
  Map<int, int>? used,               // 跨多份计划共享「已占用的源」
});
// → { actions: [(tId, sId, num)], shortTargets: [...], unknown: bool }

// tasks/exchange_exec.dart —— 唯一发包处
Future<({bool ok, int count, String? reason})> runExchangePlan(
  TaskContext ctx, ExchangePlan plan, {required String route});
```

三条硬规则：

1. **数量只能来自 `Stock`** —— 接口签名里没有 `info`/桶，所以「只看背包」写不出来；
2. **四态和 run 调同一个 `planExchange`** —— 不会再有「芯片说可换、日志说换不了」；
3. **发包只有 `runExchangePlan`** —— 它先 `ensureItemNeeds(源)` 把仓库里的源取进
   背包（`propExchange` 只认背包），再逐笔兑换；取不到就整步按「材料不足」停，
   不裸发让服务端报「道具不足」。

`index.isEmpty`（兑换表没加载）**不算 unknown**：表是配置，缺了就是「换不了」，
四态说「材料不足」；只有**库存来源读不到**才是 `unknown`（说「数据未就绪」）。

### 谁接上了

| 模块 | 预演 | 执行 |
|---|---|---|
| 装备进阶 `equip_grow._advance` | `planExchange` | `runExchangePlan` |
| 装备洗练 `equip_grow._wash`（**新功能**） | `planExchange` | `runExchangePlan` |
| 法宝 `magic_weapon_ops` / `magic_weapon_grow` | 委托 `planExchange` | `runExchangePlan` |
| 炼丹炉合成 `stove_compose` | `planExchange` | `runExchangePlan` |
| 冲三级炉 `stove_level_three` | `planExchange` | `runExchangePlan` |
| 地下城掉落处理 | —— | 保留原实现（换的是本轮**掉落账**，不是缺口） |

`StoveCatalog.materialCount` 从「遍历 `bag.item`」改成 `stock.count(id, scope)`，
`affordableTimes` / `recipeReadyNow` / `recipeExchangeCovers` 一并改签名 —— 炉子
不再有第二条数量来源。

### 洗练补上「高换低」（用户要求）

* 四态两段后缀：`N 件可洗 · M 件可高换低`（与进阶同形）；
* run 新增参数 `高换低`（默认开），关着且能换时日志点名：
  `「神将裳」洗练材料不够，开启「高换低」可用高阶材料 1:1 兑换补齐`。

### 守卫

* **A32**：`lib/` 内除 `exchange_exec.dart` 外不许出现 `'tId':` + `'sId'` 的兑换包
  （白名单只有地下城掉落处理）；
* **A33**：`infra/stove_catalog.dart` 不许再出现 `bagEntriesOfBucket`；
* `test/domain/exchange_plan_test.dart`：13 条纯函数行为（升序用源、共享源不重复、
  仓库计数、开关关、表缺失、库存读不到、备选取最大）；
* `test/tasks/equip_wash_exchange_test.dart`：8 条（两段后缀、源在仓库、真跑顺序
  `warehouseToBag → propExchange → reset`、关开关不发包）；
* `test/tasks/stove_warehouse_test.dart`：6 条（`materialCount` 读仓库、四态三段、
  `planExchange` 同源）。

### 验收

| 项 | 结果 |
|---|---|
| `flutter analyze` | 0 issue |
| 全量单测 | **3181 条全绿** |
| 用户报的两个 bug | 进阶 / 炼丹炉的材料只要在背包或仓库都能算到；源在仓库会自动取 |
