# 机制 · 羽毛洗练

> 反编译源码 + 当前配置表核对（2026-10-21）。入口：翅膀面板 → 洗练。
> 相关路由：`scene.wingHandler.featherVIPRest` / `featherRest` / `featherTicketRest` / `featherSureRest`。

## 1. 洗的是哪些羽毛

- 洗练面板只列**当前选中翅膀上已经镶嵌的羽毛**：`WashFeatherView.updateView` 先取
  `WingManager.currWingItemVo`，再按 `WingVo.hole` 个孔遍历 `itemVo.inlayInfo`
  （`swf/decompiled/scripts/modules/wing/view/WashFeatherView.as:239-296`）。
- **背包里的散装羽毛不在洗练列表里**；要洗得先镶嵌进翅膀。
- 服务端下发的存档里**没有 `inlayInfo`**：原生字段是
  `p1/p2.equipments.wing.inlay` / `bag.wing[].inlay`，形状是 `{孔位: 条目}`——
  羽毛条目是 Map（带 `type: "feather"`），灵符等其它镶嵌是 int。客户端
  `ItemVo.buildFromObject` 才把它转成内存里的 `inlayInfo`
  （`swf/decompiled/scripts/models/vo/players/ItemVo.as:252-276`）。
  **本助手读原生 `inlay`**；旧镜像没有 `inlay` 时才回退 `inlayInfo`。
- 「选中的翅膀」可以是 p1/p2 装备中的，也可以是**背包里的翅膀**：
  `WingModule.onSelectWing` 用 `WingManager.getWingItemVo(id)` 取翅膀
  （`WingModule.as:226-244`），而 `getWingItemVo` 先找 p1/p2 装备、找不到再找
  `BagModelManager.wings`（`WingManager.as:260-292`）。所以**背包翅膀上镶嵌的羽毛
  官方也能洗**。
- 洗练请求只带羽毛的 `entityId`，不带翅膀 id；服务端按羽毛实例找位置。
- **唯一标识**：羽毛实例的 `entityId`（回包/请求体都用它）；`id` 是 `Feather`
  配置表 id，翅膀 + 孔位只用于显示。本助手的洗练配置也按 `entityId` 存，
  换翅膀/换槽位不影响配置。

> **本助手当前范围**：展示所有**已经镶嵌了羽毛的翅膀**（p1/p2 装备翅膀 +
> 背包翅膀）；背包里散装的羽毛不展示、不自动镶嵌。左栏按翅膀分 tab，每个 tab
> 只列该翅膀上的羽毛。

## 1.1 羽毛战斗力

官方 `FightPowerManager.getFightPowerByItemVo` 用 `PowerAttribute` 表 id=1 的系数
把羽毛 12 种词条加权求和再四舍五入
（`swf/decompiled/scripts/com/ywxgame/models/manager/FightPowerManager.as:189-195`）：

`战力 = hpMax×1 + mpMax×2 + atk×12 + phyDef×40 + hit×4 + dodge×6 + critical×6
+ toughness×4 + lucky×6 + guardian×4 + reHP×180 + reMP×360`

助手在每根羽毛词条后面显示 `战力 +N`；`PowerAttribute` 没加载时不显示，不猜。

## 2. 三档洗练

面板三个 tab（`WashFeatherView.as:61-79`），`BasicViewWash.param` 把 tab 下标放进
`index`（`:305-311`），`WingProxy.featherRest` 按 `index` 分三条路由
（`swf/decompiled/scripts/modules/wing/model/WingProxy.as:124-139`）：

| `index` | 档位 | 路由 | 消耗 | 洗出后 |
|---|---|---|---|---|
| 0 | 免费 | `scene.wingHandler.featherVIPRest` | 扣 1 次免费额度；**不受锁定条数影响** | `needReplace` 为真 → 弹保留/替换；为假 → 服务端**直接替换** |
| 1 | 羽枝 | `scene.wingHandler.featherRest` | `Feather.washNum × (1 + 锁定条数)` 个羽枝（`101026002`） | 一定弹保留/替换 |
| 2 | 凤绒（官方面板叫「点券洗炼」） | `scene.wingHandler.featherTicketRest` | `Feather.itemWash` 里的凤绒数 × (1 + 锁定条数)（`101026010`）；`washTicket == 0` 的羽毛不支持 | 一定弹保留/替换 |

依据：

- 消耗公式：`BasicViewWash.updateText`（`swf/decompiled/scripts/modules/basic/BasicViewWash.as:97-133`）。
- 免费额度：`VIP.featherResetNum − everyDaySetting.featherResetNum`
  （`VipModelManager.as:157-160`）；VIP 表字段名 `featherResetNum`。
- 羽枝档提示：`Tips[564]`「消耗num个羽枝，可选择保留原属性」。
- 凤绒档提示：`Tips[565]`「消耗num个凤绒，可选择保留原属性，必出num属性及以上」。
- **`washTicket` 在客户端只用于判 0**（`WashFeatherView.as:113-120`），没有拿它当消耗；
  实际扣的是 `itemWash` 指定的凤绒。路由名和未使用的 `Tips[567]`（「花费num点券」）
  是历史命名/旧提示，客户端代码里看不到另扣点券的逻辑；服务端是否另扣，客户端不体现。

## 3. 锁定词条

- 请求体：`{entityId, lock: [属性名...], index}`；`lock` 是 `atk` / `critical`
  这种**属性名**，不是下标（`BasicViewWash.as:305-311`）。
- 最多锁 **当前词条数 − 1** 条，不能全锁；到上限再点锁定会被拦并提示
  `Tips[80]`「不能锁掉全部属性进行洗炼」（`BasicViewWash.as:141-145`）。
- 锁定不改变锁定词条的数值；每多锁 1 条，**材料消耗按 `基础 × (锁条数 + 1)` 增加**。
- 免费额度不因锁定增加（`updateText` 里 `index==0` 只算免费次数，不算锁条数）。
- **本助手的多目标策略**：用户预留在「达标条件」里的词条，洗出一条就自动进下一轮的
  `lock`，再洗其余词条；全部目标达成、免费次数用完、或所有词条都锁满即停。
  多条目标不按羽毛槽位数提前拦截（例如雪鸟之羽只有 1 个槽，也能预留 2 个目标，
  运行时锁满槽位就停）。

## 4. 洗出后的保留 / 替换

- 材质/凤绒档洗完一定进「保留 / 替换」弹窗（`WingProxy.as:155-161`）。
- 确认路由：`scene.wingHandler.featherSureRest`，body `{entityId, replace: bool}`
  （`FeatherSureMediator.as:22-43`）。`replace=false` = 保留原属性，`true` = 用新词条。
- 客户端按 `entityId` 把选中的羽毛写回翅膀（内存 `inlayInfo`；原始存档仍是
  `inlay` 的孔位键），**保留原孔位 `pos`**
  （`WingManager.updateWashFeather`，`WingManager.as:392-432`）。
- 免费档：`WingProxy.featherRestVipBack` 判 `needReplace`（`WingProxy.as:141-153`）：
  - 真 → 走保留/替换；
  - 假 → 直接 `UPDATE_FEATHER`（不弹窗），也就是**已经替换，无法回退**。
- **本助手的状态机**：达标条件命中后，运行期把该词条从条件移到 `lock`，
  并写回方案参数落盘；条件清空或所有词条都锁住 = 这根羽毛洗好了。
  手动锁和自动锁都只看 `lock`，不区分来源。
- VIP 限制（用户 2026-10-21 确认 + `Tips[1014]` / `VIP.isFeatherResetKeep`）：
  - **VIP8 起**免费洗练可以保留原属性（`isFeatherResetKeep == 1`）；
  - **VIP8 以下**不能保留，免费洗练直接替换。
  - 客户端只用 `isFeatherResetKeep` 选提示文案（`BasicViewWash.as:108-118`）；
    服务端什么时候回 `needReplace=true` 由服务端决定；低于 VIP8 客户端也照样处理
    `needReplace`，但按上面的 VIP 限制，结果就是替换。

> 本助手做法：VIP8+ 时，新词条不满足保留条件就发 `replace=false`；VIP8 以下一律
> 接受替换结果（`replace=true` 或服务端直接替换）。只走免费档。

洗练前还有一个**客户端本地提示**：如果有未锁定词条已经达到这根羽毛的最高可达品质
（`checkIsShowTips` 比较词条品质档与 `Feather.quality`），先弹 `Tips[333]`
「属性已经接近满属性是否继续洗炼？」再发请求（`BasicViewWash.as:264-298`、
`WashFeatherView.as:121-131`）。这是 UI 确认框，不影响协议；本助手不弹这个框。

## 5. 词条数量、范围与品质

- 羽毛有 **12 种词条**（`Feather` 表字段）：生命 `hpMax`、魔法 `mpMax`、攻击 `atk`、
  防御 `phyDef`、命中 `hit`、闪避 `dodge`、暴击 `critical`、韧性 `toughness`、
  幸运 `lucky`、守护 `guardian`、回血 `reHP`、回魔 `reMP`。
- `Feather.attributeNum` = 这根羽毛的词条数（1~6），与 `Feather.quality` 对应：
  雪鸟 1 条、蓝凫 2 条、紫燕 3 条、金鹏 4 条、彤鹤 5 条、赤乌 6 条。
- 每次洗练从 12 种里**等概率**抽 `attributeNum` 条，数值在该羽毛该词条的
  最小~最大之间**均匀随机取整**：`Tips[1118]`「羽毛洗炼12个属性出现概率相同 /
  属性范围内每个整数值出现概率相同」。
- 范围字段写法是 `"最小;最大"`，例如 `Feather[160000002].atk = "10;65"`。
- **`_VIP` 字段是第三档（凤绒）的范围，不是玩家 VIP 等级范围**：
  `BasicViewWash.attrVips = ["","","_VIP"]`（`BasicViewWash.as:43`），
  `updateAttr` 按 `index` 取 `attr + attrVips[index]`（`:203-217`）。
  也就是：
  - 免费 / 羽枝（index 0/1）→ 普通范围；
  - 凤绒（index 2）→ `_VIP` 范围（保底更高）。
  - 雪鸟没有 `_VIP` 字段（值为 `-1`），回落普通范围。
- 品质只看**数值**，门槛在 `QualityColor` 表，按属性各一套阈值
  （`PropColor.getColorByQuality`，`PropColor.as:60-99`）；档名
  `普通/优秀/精良/史诗/传说/神器/上古`（`PropColor.as:32` 的前 7 档）。
  普通档从 0 开始，之后依次是 `v1..v6` 的起点。

### 当前配置表下的品质跨度

从 6 根羽毛 × 12 条词条的现有范围算出来：

| 羽毛 | 羽毛品质 | 词条数 | 羽枝/次 | 凤绒/次 | 普通/羽枝可达品质 | 凤绒可达品质 |
|---|---|---|---:|---:|---|---|
| 雪鸟之羽 | 普通 | 1 | 3 | 不支持 | 普通~优秀 | 同左 |
| 蓝凫之羽 | 优秀 | 2 | 6 | 3 | 普通~精良 | 优秀~精良 |
| 紫燕之羽 | 精良 | 3 | 9 | 4 | 优秀~史诗 | 精良~史诗 |
| 金鹏之羽 | 史诗 | 4 | 12 | 5 | 精良~传说 | 史诗~传说 |
| 彤鹤之羽 | 传说 | 5 | 12 | 5 | 史诗~神器 | 传说~神器 |
| 赤乌之羽 | 神器 | 6 | 15 | 6 | 传说~上古 | 神器~上古 |

一句话：**普通/羽枝大致是「羽毛品质的下一档 ~ 上一档」；凤绒保底从「羽毛品质这一档」
起，最高仍是上一档**。具体到某根羽毛的某条词条，以 `Feather` 表的数值范围为准
（回血/回魔的下限会更高，例如雪鸟回血 1~1 直接就是优秀）。

例：蓝凫之羽（优秀）攻击 `10~65`，攻击品质门槛 `24 / 60 / 111 / 180 / 265 / 403`：

- 普通/羽枝：10~23 普通、24~59 优秀、60~65 精良；
- 凤绒：`_VIP=24~65`，优秀~精良；
- 传说需要 180，这根羽毛永远洗不到。

## 6. 二级密码

`SecondPassword.json` 里三条洗练路由都受保护（键 = 路由名的 MD5）：

- `羽毛洗炼-免费` = `scene.wingHandler.featherVIPRest`
- `羽毛洗炼-材料` = `scene.wingHandler.featherRest`
- `羽毛洗炼-点券` = `scene.wingHandler.featherTicketRest`

受保护路由在会话未解锁时不会发包，客户端/本助手会提示去解锁二级密码。
`featherSureRest` 不在保护表里。

## 7. 落地位置（本助手）

| 关注点 | 实现 |
|---|---|
| 羽毛列表 / 详情 / 范围 / 品质门槛 | `app/lib/domain/feather.dart`、`app/lib/ui/widgets/feather_wash/editor.dart` |
| 只走免费档、VIP8 保留逻辑 | `app/lib/tasks/feather_wash.dart` |
| 洗练回包 → 存档镜像（待确认 → replace） | `app/lib/services/save_state/core.dart` |
| 配置表 | `Feather` / `QualityColor`（`app/assets/gameinfo/` + `Cg1Bundle.hotTables`） |

## 8. 镶嵌（`wing_feather_inlay`，2026-11-08 修）

官方镶嵌面板只对**当前穿着的翅膀**操作（`WingModule.currWingItemVo`），请求体：

| 动作 | 路由 | body | 依据 |
|---|---|---|---|
| 镶嵌 | `scene.wingHandler.inlay` | `{entityId: 翅膀, featherEntityId, i: 孔位}` | `WingFeatherMediator.as:69-74` |
| 卸下 | `scene.wingHandler.uninlay` | `{entityId: 翅膀, i: 孔位}` | `WingModule.as:207-210` |

* **官方只往空孔镶**：`getInlayEmptyPos(wingItemVo)` 取第一个空孔，没有空孔就提示
  「羽毛镶嵌已满」（`WingFeatherMediator.as:66-77`）。本助手多做一步：孔满了但背包里有
  更强的羽毛时，**先 `uninlay` 该孔再 `inlay`**（脏活都在同一个 `domain/feather.dart` 口径里）。
* **候选池** = 背包散装羽毛（`bag.feather`，真存档是 **Map：entityId → 条目**，
  不是 List）+ 该翅膀上已镶的（用来比战力、判「这孔已经更好」）。空孔只从**背包**里挑，
  绝不把已镶的挪到另一个空孔（那样两个孔会来回搬）。
* **回包必须写回**（否则重登前后行为不一致、同一根羽毛反复镶）：
  `inlay`/`uninlay` 回包的 `wing` 是更新后的 vo → `domain/wing.dart::applyWingUpdate`；
  背包侧要**本地补**：镶进去的从 `bag.feather` 删（`dropBagFeathersInWing`）、
  卸下来的放回（`addFeatherToBag`）——官方在 `WingProxy` 里就是这么用
  `CMD_CONSUME_ITEM` / `CMD_GIVE_ITEM` 自己补的，服务端回包不带。
* 回归：`test/tasks/wing_ops_test.dart`（`bag.feather` 用 Map 形态，两个孔按战力从高到低镶）。

### 8.1 「有没有得镶」只有一个答案（2026-11-08 二次修）

* **判定与执行同一个函数**：`domain/feather.dart::nextFeatherInlayStep(hole, wing, 背包羽毛, powerOf)`
  返回「下一步动作（孔位 + 要镶的那根 + 要腾掉的那根）」，没有可做的返回 `null`。
  run 用它干活，四态规则（`WingInlayRule`）用它回答「能不能镶」——
  以前两边各写一套，于是芯片写「可镶嵌」、日志写「未镶嵌（0ms）」。
* **不做也要说原因**：`_inlayFeathers` 原来四个静默 `break`（孔数读不出 / 背包没羽毛 /
  每孔都更好 / 没做成）现在都 `log.stop(...)`，日志会明确写
  「背包里没有羽毛」/「羽毛孔已满，背包里没有更强的羽毛」/「翅膀配置没有羽毛孔」。
  另外每轮打一行 DEBUG：`羽毛镶嵌 · 燕之翼：3 孔 / 已镶 1 / 背包羽毛 2`，
  下次对不上账先看这一行。
* **孔数按「当前等级」那行取**（`Wing` 表 `id_level` 的 `hole`，随等级变：
  燕之翼 1 级 3 孔、2 级起 4 孔），口径收口在 `domain/wing.dart::wingHoleOf`。
