# 地图 / 传送门 / 隐藏关 · 参考（2026-10-12 实测挖出）

> 这份文件专门记「**地图里有什么、怎么进另一个关卡、隐藏关是怎么回事**」。
> 相关：`GAME-REF.md §6`（副本/星级/掉落）、`archive/DUNGEON-PLAN.md`（刷图功能）、[`skills/zm5-dungeon.md`](skills/zm5-dungeon.md)。
>
> **一句话**：客户端**没有「隐藏关」这个概念**——进另一个关卡只有一种方式：**地图里有一扇“门”，门上写着目标关卡的编号**。

---

## 1. 地图资源：`.tmx`（逻辑）+ `.swf`（美术）

`LoadBattleAssetCmd.as:112-119`（`WBattleLoading` / `LoadTeamBattleAssetCmd` / `LoadPvpBattleAssetCmd` 同款）：

```as
var _loc2_:String = ".tmx";
_loc6_ = AssetsURL.getMapURL(_loc3_.mapURL + _loc2_);                     // 对象/门/刷怪 都在这里
_loc5_ = AssetsURL.getMapURL((_loc3_.swfURL || _loc3_.mapURL) + ".swf");   // 美术
```

- `AssetsURL.getMapURL(name)` = `AssetsURL.PATH + "assets/map/" + name`；`PATH` 由页面在运行期注入（`zm5.as:357-364 showPlayGame(param1)`），入口页 `v4750m.htm` 里**没有 flashvars**，所以实际就是 SWF 所在目录。
- 关卡表 `Dungeon.mapURL` 给地图名（`swfURL` 可单独覆盖美术名）。例：`Dungeon[5].mapURL = "No_2-2_V26"`。

### 1.1 怎么把地图拉下来（**必须带 Referer**）

基址：`https://sda.4399.com/4399swf/upload_swf/ftp22/csya/20170622/1/`
请求头：`Referer: https://www.4399.com/flash/zmhj2.htm`（`gen_gameinfo.py` 的 `http_get` 同款）。

> ⚠️ **不带 Referer 时，服务器对任意路径都返回同一个 23832 字节的占位 SWF**（连 `cg1`、`font` 都一样）——会误判成“地图不存在”。这是踩过的坑。

```powershell
python -c "import urllib.request as u;h={'User-Agent':'Mozilla/5.0','Referer':'https://www.4399.com/flash/zmhj2.htm'};open('out.tmx','wb').write(u.urlopen(u.Request('https://sda.4399.com/4399swf/upload_swf/ftp22/csya/20170622/1/assets/map/No_2-2_V26.tmx',headers=h),timeout=60).read())"
```

### 1.2 TMX 结构（Tiled 格式）

| 节点 | 内容 |
|---|---|
| `<layer>` | 瓦片层（base64+zlib） |
| `<imagelayer>` | 背景/前景美术（`<image source="../02-…/xx.png">`） |
| `<objectgroup name="screenStart">` | 分屏范围（`type=ScreenRange`） |
| `<objectgroup name="revivePoint">` | 复活点 |
| `<objectgroup name="ground">` | 碰撞地形（地面/墙/天花板） |
| **`<objectgroup name="prefabs">`** | **机关/门/可打物件/出生点/音乐** ← 关键 |
| `<objectgroup name="triggers">` | 刷怪点（`manCreater`）、怪物触发区（`monsterTrigger`） |

`prefabs` 里的对象 `type`：`birth`(出生点) `Gateway`(**门**) `Trigger` `KeyTrigger` `BuffTrigger` `Transfer`(地图内瞬移) `BattleItem`/`BattleAttackItem`(可打物件) `Ground` `GoToNextScreen` `dead` `BgMusic`；`triggers` 层里是 `manCreater`(刷怪) `monsterTrigger`(刷怪触发区)。

---

## 2. 传送门（`type="Gateway"`）：**`bId` 决定去哪**

客户端 `prefabs/scripts/GatewayEntity.as:508-535`（进门的瞬间构造 `GateWayParam`）：

| 门上的 `bId` | 变成 | 客户端行为 |
|---|---|---|
| **> 0** | `type=2` | **结算当前关 → 进 `bId` 那关**（`EnterGatewayCmd.as:173-180` → `CMD_EXIT_BATTLE_TO_OTHER_BATTLE_SERVER` → `ExitBattleToOtherBattleServerCmd.as:45-78` → `goToBattle(bId)`，且带一次本地 `getCanEnterLevel` 校验，不过就中止） |
| **== 0** | `type=1` | **结算门**（通关出口，**不去别的关**） |
| **== -1** | `type=-1` | 回城（`goToTown(2)`）；若 `countdownMode>0` 则 `type=6`（镇妖塔下一层） |
| `bId==0 且 tId>0` | `type=5` | 回城 `tId` |
| 另有 `randomBIds` + `randomCount` | — | 从候选池**随机**挑一个当目标（`GatewayEntity.as:536-549`） |

### 2.1 门什么时候开（`Gateway.as:41-93` → `GatewayEntity.checkMonsterDead`）

| 属性 | 编号 | 含义 |
|---|---|---|
| `opened="true"` | — | **初始就开** |
| `howOpen_AllClear="true"` | 1 | **清完小怪**才开 |
| `howOpen_BossDead="true"` | 2 | **打完 BOSS**才开 |
| （其它族用） | 3 / 5 / 6 | 指定怪死 / 时间到 / 指定波次全死 |
| **`howOpen_Trigger="true"`** | **4** | **被触发才开**（由别的物件/机关点名触发，见 §2.2） |

进门方式：`howEnter_key="w"`（按 W）/ `howEnter_auto="true"`（走到就进）。

### 2.2 「打掉某个东西 → 门开」= `BattleItem` + 触发链

`prefabs/scripts/BattleItemEntity.as`：

```
打它（普通攻击即可，受 limitRole/limitAttack/limitSkills/mid 等可选限制）
  → onHit(): hitNum--        (:373)
  → hitNum 归 0 → 播 "dead" 动画 → todestroy()   (:393-408, :521)
  → afterDeadTriggerNames 里的对象挨个 TriggerIn  (:600-617)
  → GatewayEntity.TriggerIn(): 从 howOpens 里剔掉 4 → 条件清空 → Open()  (:632-654)
```

---

## 3. 三档关卡在地图上的区别（**结论**）

| 档 | 地图里的门 |
|---|---|
| **普通（`difficult=0`）** | 地图里**有 `bId>0` 的门** → 通往「隐藏/续/BOSS」子关 |
| **精英（`difficult=1`）** | 地图里的门**几乎全是 `bId=0`**；全库**仅 1 条例外**：`30481 东极妙严宫-地宫 --清完小怪--> 30482 东极妙严宫-BOSS`（父子都是精英档） |
| **噩梦（`difficult=2`）** | 走组队/共享宝箱那套（见 `mech/dungeon.md`） |

**全库扫描结论（571 张地图，2026-10-12）**：指向 `difficult==1`（精英）的门**只有 1 条**（上表那条）。
精英关里还有 **65 条**「`fromId` 指向精英父关」的子关（`30121 瑶池阁宫殿`、`30721 琼芝星树-BOSS` 等），其中**只有 1 条（30482）有地图门**，
其余 **64 条在游戏里进不去**，它们只是配置行（`fromId=父关`、`finishBId=父关` = “打完它也算通关父关”）。

> ⚠️ **别用这些字段判「有没有隐藏关」**：`Dungeon.fromId` / `Dungeon.isShow` / 名字 —— **客户端一个都不读**（`fromId` 只有 getter 无调用者），它们只是编辑器/服务端字段。**唯一依据是地图 TMX 里 `Gateway.bId`**。

### 3.1 普通关全貌（2026-10-12 统计：571 张地图 × `Dungeon` 表）

`difficult==0` 的**普通档关卡行共 195 个**（`Dungeon` 表总共 979 行；档位分布：普通 `0`→195 / 精英 `1`→147 / 噩梦 `2`→27 / 其它 `3`→597…）。

> ⚠️ **195 ≠ 主线关数**。195 是"普通档的 `Dungeon` 行"，它 = **80 个主线关** + **95 个它们的子关**（BOSS 87 / 隐藏 3 / 续 2 / 其它 3）+ **20 个**测试关·新手引导·活动·玄机楼之类的普通档入口。
> **主线关 = 从 id `1` 顺 `nextId` 走到的 80 关**（刷图选择器里"普通"那一档用的就是这个集合）。

| | 数量 | 说明 |
|---|---|---|
| **直接通关**（地图里没有 `bId>0` 的门） | **119** | `create → finish` 就完事 |
| **有子关** | **76** | 共 105 条「父→子」门（同一目标可能有多扇门，如 `66 流星飞瀑→1080` 有 5 扇） |

76 个父关的 105 条门，按**子关名字**分：

| 子关类型 | 条数 |
|---|---|
| 名字带 `BOSS`（含 `-饰品BOSS`） | **97** |
| 名字带 `隐藏` | 5 |
| 名字带 `续` | 3 |

按**开门方式**分（对服务端**没有任何区别**，只影响 UI 说明）：

| 开门方式 | 条数 |
|---|---|
| 清完小怪（`howOpen_AllClear`） | 58 |
| 一开始就开（`opened`） | 21 |
| 打物件触发（`howOpen_Trigger`，如 5 的「狮子头」） | 12 |
| 其它/未识别 | 12 |
| 常开+清怪 | 1 |
| **打完 BOSS 才开**（`howOpen_BossDead`） | **1**（`1009 施雨台-隐藏关-b → 1010`） |

链最深 **4 层**（`14 施雨台`）；`5 天墉城墙` 是 3 层；绝大多数是 2 层。

> 🔴 **关键：普通关的"结尾"本来就是它的 BOSS 关。**
> **195 个普通关里有 75 个的地图根本没有结算门（`bId==0`）** —— 它们的**唯一出路就是子关**。
> 带 `-BOSS` 子关的 70 个父关里，**69 个没有任何结算门**（唯一例外 1 个）。
> 即：**"打完主线关" = "打完它的 BOSS 关"**（子关的 `finishBId` 指回父关，服务端据此给父关记通关）；
> **不是**"打完主线关、再额外顺带刷 BOSS 关"。所以 `-BOSS` 子关是**必经**，只有**多分支**（如 `5` 有"出口"和"隐藏入口"两扇门、`14` 有 `1008-BOSS` 和 `1009-隐藏`）时才谈得上"顺带"。

**`fromId` 与地图门的一致性**：195 个普通关里只有 **5 处**子关集合不同（`490`/`985`/`999`/`1010`/`1011`，全是**测试关/续关回环**）+ 1 处地图没下到（`1052`）。
即：**真实关卡上`fromId` 树 == 地图门**；但 `fromId` **表达不了链深**（谁能被谁进），地图门可以。

### 3.2 真服验证到哪一步（2026-10-12）

| 类别 | 是否真服 200 | 验证的链 |
|---|---|---|
| 直接通关（无子关） | ✅ | `5`/`6`/`14`/`16`；精英 `30090`/`30100`/`30110`；噩梦 `40010`/`40020`/`40030` |
| 清完小怪门（深 2） | ✅ | `9 → 1006`；`14 → 1009 → 1011` |
| 打物件门 | ✅ | `5 → 1002` |
| **深 4 + "绕回 BOSS 关"（全表最难的跳法）** | ✅ **2026-10-12 晚** | `14 → 1009 → 1010 → 1008`（`probe_dungeon --via-sim --path 14,1009,1010,1008`）：**4 次 `create` 全 200**，只在 1008 `finish`；落库 = `14` pass 3→4 / daily 9→10、`1008` pass 2→3、`1010` 新增一条（进过未通）、掉落 `101006011` 到手 |
| 深 3（`5→1002→1003`、`48→1057→1058`） | 未单独跑过（跳法同深 4，且每一跳都满足 `fromId == 上一关`，比深 4 更"规矩"） | |
| 其余 ~70 个子关 | 未逐个跑过（同一套走链逻辑，无特例） | |

**结论**：`1010 → 1008` 这一跳（目标 `fromId=14` ≠ 当前关 1010）**服务端接受** —— 说明它的规则不是"必须等于当前关"，而是**"目标的直接父关是当前关、或是当前关的祖先"**（与 §3.2 的推断一致，现在实测过了）。

反面验证（已做）：单独 `create` 子关（`1003`/`1006`/`1012`/`30721`/`1010`/`1011`）一律回 **`500 非法进入关卡`** —— 证明「**必须先有它直接父关的副本**」（父关不对也拒，如 `create 6` 后进 `1002`、`create 14` 后直接进 `1011` 都拒）。

### 3.3 主线关（80）按"怎么打完"分四类（2026-10-12 核验）

| 类别 | 关数 | 判据（都能从数据直接判断） |
|---|---|---|
| **① 一张图就能打完 BOSS** | **12** | 本关地图里有 `Monster.boss == 1` 的怪，且有结算门、没有子关 |
| **①+③ 同上，但另有隐藏分支** | **2**（`5 天墉城墙`、`80 七星殿`） | 同上 + 地图里还有 `bId>0` 的门 |
| **②+③ 必须进 BOSS 房，另有隐藏分支** | **22** | 本关地图里**没有 BOSS**（只有小怪/可打物件）+ 有子关门 |
| **② 必须进 BOSS 房** | **44** | 本关地图里**没有 BOSS**，且唯一出路就是那扇子关门 |

* **② 合计 66 / 80（82.5%）"必须进 BOSS 房"**；**① 合计 14 / 80（17.5%）"一条路走到头"**。
* 判据干净互斥：**本关地图里有 `boss=1` 的怪 ⟺ 一张图就能打完**（②的 66 关里"本关自己有 BOSS"的 = **0**）。
* ②的 66 个终点，65 个名字带 `BOSS/饰品`（唯一例外 `12 瑶池宫 → 1004 瑶池宫-宫殿`，它也是 BOSS 关，`Drop[1004]` 描述就叫「隐藏关BOSS」，`finishBId=12`）。
* **③ 合计 24 关**有额外分支：**9 关** `-饰品BOSS`、**11 关** `X隐藏-BOSS`、**2 关** `隐藏-XX-BOSS`（`78`/`80`），都是"额外 BOSS 房"；只有 `5`/`14` 是**隐藏关链**（见 §5.1，`14` 是 4 层）。

### 3.4 进不了"精英档"的隐藏关

`difficult=1`（精英）在 3.1/3.3 里都**不参与**：精英关地图里的门几乎全是 `bId=0`，唯一例外 `30481 → 30482`。
精英档的子关（`30121`/`30721`…）65 条里 64 条**没有地图门**（游戏里进不去），所以刷图功能**不该给精英关显示"顺带刷"**。

2026-10-13 复核（与 `DungeonRoute.json` 联动）：精英共 **147 行**，其中 `isShowList==1`（选择器能选到的）
**80 行**、有 `fromId` 子关 **64 行**，而**进 `DungeonRoute` 的 0 行** —— 生成器只给普通档（`difficult==0`）建路由，
所以**精英的 `main`/`extra` 恒为空**，刷图链路只有本关（这与上面"没有地图门"是同一件事的两种说法）。
「小怪房 / boss 房」的判定（`Dungeon.monsterID` × `Monster.boss`）见 `docs/GAME-REF.md` §6。

---

## 4. 实例：天墉城墙（`Dungeon[5]`，地图 `No_2-2_V26`）

地图 37×80 格（32px/格，纵向 3 屏）。`prefabs` 里：

| 对象 | 位置(px) | 配置 | 作用 |
|---|---|---|---|
| `出口` | x520 y557 | `bId=0` `howOpen_BossDead=true` | 打完 BOSS 的**结算门** |
| **`狮子头`** | x224 y1453 | `BattleItem` `hitNum=5` `canDestroy=true` `afterDeadTriggerNames="隐藏入口"` | **打 5 下的机关物** |
| **`隐藏入口`** | x288 y1758 | `bId=1002` **`howOpen_Trigger=true`** | **通往 1002 的门** |

完整链路：

```
5 天墉城墙（原图）
   └─ 打掉「狮子头」(5 下) → 「隐藏入口」开 → 按 W
        ↓
1002 天墉城墙-隐藏a（地图 No_2-2_a_V224，美术「天墉城墙隐藏关卡.png」）
   ├─ 打「A2宝箱」(Monster 9000，血 10，不显示名字/血条，纯奖励，挂在关卡怪物表里)
   │     └─ Drop[1007]「天墉广场隐藏boss饰品」→ **100% 掉 1 件** Equipment 110100002
   │           = 「血玉扳指」（`part=ornament` **饰品类**，品质1，2孔，可洗练）
   └─ 清完小怪 → 「隐藏关出口」开（bId=1003, AllClear）→ 按 W
        ↓
1003 天墉城墙（续）（地图 No_2-2_b_V26）
   └─ 美术和 5 **完全同一套**（城墙01~05.png）→ 玩家**看着像“传回原地图”**，其实是另一关
   └─ 打完 BOSS(毕月鸟) → 结算；`finishBId=5` → **顺带把 5 标记通关**
        ↓
      回城
```

> 另有 `Transfer 传送机关 (pos=480;464)`：`TransferEntity` 只是**地图内瞬移**（`setPosition`），**不跨地图**。

### 4.1 顺带：`Dungeon` 的掉落/怪物字段（分组对齐）

`Dungeon[5]`：`monsterID="20105;20205;20305;20605"`、`dropId="11,12,13,14;11,12,13,14;11,12,13,14;1006"`
→ **按顺序一一对应**：第 N 组是第 N 个怪的掉落表 id 列表（`Drop` 表）。
- `Drop[11]`「天墉广场小怪」→ `101014001..4`（概率 3;1;4;2）+ 经验/灵魂
- `Drop[1006]`「天墉广场BOSS」→ `101006002`（0.8585）+ 经验 364 / 灵魂 100
- `Dungeon[1002]`：`monsterID="20905;21005;21105;9000"`、`dropId="…;…;…;1007"` → 宝箱(9000) 用 `Drop[1007]`

---

### 4.2 「走门」的时候结算吗？（BOSS 子关的机制，2026-10-12 读源码确认）

三处代码定的：

| 行为 | 代码 | 说明 |
|---|---|---|
| **走 `bId>0` 的门 → 不结算当前关** | `controllers/ExitBattleServerCmd.as:56-60`：`if(gate && !result) { onC({"code":200}); return; }`；`EnterGatewayCmd.as:173-180` 里 `type==2` 直接 `CMD_EXIT_BATTLE_TO_OTHER_BATTLE_SERVER` | 走门时**不发 `finishSingleCopy`**，当前关的副本被直接丢弃（= 我们实测的"顶掉父关"），随后 `createSinglePlayerCopy(下一关)` |
| **结算只在踩"结算门"（`bId==0`）时**；`closeType==0` 连结算都不发 | `EnterGatewayCmd.as:76-79`：`if(closeType==0 && type==1) { exitBattle(); return; }` | `closeType==0`（如 `1002 隐藏关`）踩结算门就是直接退出，**不发结算**。⚠️ 2026-10-16 补：主线那 62 个 `closeType==0` 关（12..76）**地图里根本没有结算门**（tmx 实证：`22 暴风海` 只有一扇通往 `1021` 的门）→ 这条早退对它们**永不触发**；`closeType==2` 才是"本关有结算门"（`1 碧玉径` 有 `bId=0` 门、没别的门） |
| **只有 `closeType==1` 才翻牌** | `MissonCompleteCmd.as:397-414`：`if(l.closeType==1) route="scene.copyHandler.getCard"` | 精英(147)/噩梦(27) 全是 `1`；**普通档 `closeType` 只有 `0`(68)/`2`(110)**，**没有翻牌**；普通档被指到的 94 个子关全是 `closeType=2 或 0`、`getStar=0` |

**所以忠实走法是：一路 `create` 到底，只在叶子 `finish`**；父关的"通关"由叶子的 `finishBId` 在服务端补上。
一棵树有多条叶子（如 `14` → `1008-BOSS` / `1009-隐藏` → `1010`、`1011`）时，**每条叶子都要从头重放一遍父链**（游戏里也是重打一次）。

### 4.2.1 「入口关 → 结算关」两族实例（2026-10-16 源码 + 真服实测）

**天树王 tab0（`700101` / `700201` / `700301`）—— 不是翼链族**

`wing_*` 只是**美术名**：真正触发 `beginDungeonWing` / `endDungeonWing` 的是 `LevelConfigVO.isNewSkyTree()` = **`type==12`**，全族只有 `700601/700602/700603`（噩梦盘云根那族）是。tab0 这三个 `type=None` ⇒ 客户端走的是**普通 `createSinglePlayerCopy`**，它们就是"入口关 → BOSS 子关"：

| 入口关（无结算门） | 门 → | 结算关 | `finishBId` |
|---|---|---|---|
| `700101 天树王·青鸾` | | `700102 盘云根·BOSS` | `700101` |
| `700201 天树王·金曜孔雀王` | | `700202 擎天茎·BOSS` | `700201` |
| `700301 天树王·金翅大鹏雕` | | `700302 覆日梢·BOSS` | `700301` |

实测（账号 `test` · 档 0）：`create 700101 → 200`、`create 700102 → 200`、`finish 700102 → 200`，之后 **700101 与 700102 都记为通关**（`finishBId` 起作用）。
每日次数 = `Dungeon[700101].dailyCountMax` = **2 次/日**（`DungeonHelper type=4` 的 `shareDailyDungeonId` 名单共享），用完再进扣 **300 点券**（`consume_type=coin`）。

**九宫玄塔各层（`100011 … 100091`）—— 「随机房间」**

入口层的出口门带 `randomBIds` + `randomCount` + `randomBIdsPush`（一层：`randomBIds=100012;100013`、`randomCount=1`、`push=100014`），房间图的门带 **`usePrevRandomBId=true`**。
客户端（`swf/decompiled/scripts/prefabs/scripts/GatewayEntity.as:536-566`）：`洗牌(randomBIds) → 截到 randomCount 个 → 末尾追加 push → 队首当出口、其余存进"房间队列"`；之后每间房的门再从队列 `shift()`（队列空时退化成自己的 `bId`，即结算门）。

⇒ 链 = **入口层 → 随机 `randomCount` 间房（顺随机）→ 结算关**。各层 `randomCount` **不同**（个数固定、抽到哪几间与顺序随机）：

| 层 | 入口 | `randomCount` | 房间池 | 结算关 |
|---|---|---|---|---|
| 一 | 100011 | 1 | 100012、100013 | 100014 |
| 二 | 100021 | 2 | 100022–100025 | 100029 |
| 三 | 100031 | 2 | 100032–100035 | 100039 |
| 四 | 100041 | 1 | 100042 | （`push=100048` 是**房间**，它的门才通向 100049） |
| 五 | 100051 | 2 | 100052–100058 | 100059 |
| 六 | 100061 | 2 | 100062–100066 | 100069 |
| 七 | 100071 | 2 | 100074、100075 | 100079 |
| 八 | 100081 | 2 | 100082、100083 | 100089 |
| 九 | 100091 | 2 | 100092、100093 | 100099 |

实测：
* `100011 → 100012 → 100014 → finish 100014` **全 200**（一层 1 间房）；
* `100021 → 100022 → 100023 → 100029 → finish 100029` **全 200**（二层 2 间房）；
* **跳过房间** `100011 → 100014` → **`500 非法进入关卡`** ⇒ 房间那一跳**不能省**。
"每日次数" = `Dungeon[100011].dailyCountMax` = **3 次/日**（四组共用一份 25 关名单 `shareDailyDungeonId`）→ 用完再进回 **`500 点券不足`**（买次数 100 点券/次）。

**一条不变量（73 个无 `DungeonGrade` 行的关全满足）**：单人副本族里 **「地图有结算门 ⟺ 有 `DungeonGrade` 行」**。
无分表行的关（`700201/700301`、`100011…100093`、`490`、`1002`、`1009~1011`、`300000`…）**地图里都没有结算门** ⇒ 客户端**永远不会在这些关结算**（它只在"踩结算门"和 `GameOverView.win()` 两处查分表，**缺行直接 `throw NullError`** —— `DungeonGradeProxy.as:29-32`）。唯一的"有结算门却无分表行"是渡口 / 联盟BOSS / 世界BOSS 这些城镇房，不走单人链。

### 4.3 实例：玉英宫（`9`）→ 飞诞鸟 BOSS 关（`1006`）

标准样板（70 个主关都是这个形状）：

| 关卡 | 地图 | 内容 |
|---|---|---|
| `9 玉英宫` | `No_3-3_V25` | 4 种小怪各 12 只；`BattleItem 玉石参水猿物件`（打 4 下，`itemId=1901`）→ 触发刷 `20509 玉石参水猿`；**出口门** `x=3880`：`bId=1006`、**`howOpen_AllClear=true`（清完小怪才开）**、**`howEnter_auto=true`（走进去就进，不用按 W）**、`itemId=2306` |
| `1006 玉英宫-BOSS` | `No_3-3_a_V07` | `manCreater 飞诞鸟` = **`Monster 30709`（`boss=1`，血 57736）**；`Ground BOSS房间可删除墙壁`（`DestoryAfterBossDeadEntity`，打完 BOSS 墙消失）；**结算门** `x=712`：`bId=0`、`howOpen_BossDead=true`、按 W |

配置：`Dungeon[1006]` = `fromId=9`、`finishBId=9`、`replayBId=9`、`comefromId="9"`、`getStar=0`、`closeType=2`、`dropId=1013`
（`Drop[1013]`「玉英宫BOSS」= 经验 1196 / 灵魂 174 / 物品 `101006006` 概率 50.81%）。
`9` 的地图**只有这一扇门**（没有结算门）→ **进玉英宫就必然要打飞诞鸟**。

> `1600109 飞诞鸟` 是**同一张地图**（`No_3-3_a_V07`）的另一个入口（`difficult=3`、`type=13`、`isShow=0`、`icon=1600109.png`），
> 那是"重打/战记"类入口，**不走主线链**。

---

## 5. 怎么自己复现/查证

1. 拉地图（§1.1，**带 Referer**）。
2. 看门：
   ```python
   import re,pathlib
   t=pathlib.Path('No_2-2_V26.tmx').read_text('utf-8','replace')
   for m in re.finditer(r'<object\b([^>]*)>(.*?)</object>', t, re.S):
       if 'type="Gateway"' in m.group(1):
           props=dict(re.findall(r'<property name="([^"]*)"[^>]*value="([^"]*)"', m.group(2)))
           print(props.get('bId'), props.get('opened'), props.get('howOpen_AllClear'), props.get('howOpen_BossDead'), props.get('howOpen_Trigger'))
   ```
3. 想查“某关有没有隐藏入口” → 看它地图里有没有 `Gateway.bId > 0`。

### 5.1 生成物：关卡流程表 `app/assets/gameinfo/DungeonRoute.json`（`ver 5`）

**应用侧怎么读**：`lib/battle/dungeon_route.dart`（`dungeonRouteOf` / `dungeonRuns`）；
表由 `lib/gameinfo/cg1.dart` 的 `generatedTables` 登记 —— 只吃内置 baseline、**不进线上快照**
（`gameinfo/service.dart` 的 `init()` 加载、快照刷新时保留）。刷图任务见 `docs/archive/DUNGEON-PLAN.md §17`。

**别手写**，用生成器（`Dungeon` 表 + 地图 `.tmx`；缺地图会带 Referer 自动下载）：

```powershell
python swf/scripts/gen_dungeon_route.py          # 生成/覆盖
python swf/scripts/gen_dungeon_route.py --check  # 漂移校验（不一致退出码 1）
python swf/scripts/gen_dungeon_route.py --stats  # 看统计 + 最长链
```

格式（**一条关卡一行**，只列"不是『进本关→结算本关』"的关卡）：

```json
"levels": {
  "5":  {"extra": [1002, 1003]},                                  // main 省略 = [本关]（本关有结算门）
  "9":  {"main": [1006]},                                         // 必经：进 9 → 进 1006 → 结算 1006
  "14": {"main": [1008], "extra": [1009, 1010, 1008]},
  "700101": {"main": [700102]},                                   // 天树王入口 → BOSS 子关
  "100021": {"rooms": {"pool": [100022,100023,100024,100025], "count": 2},
             "main": [100029]}                                    // 九宫塔二层：随机抽 2 间房再结算
}
```

* 键 = **入口关 id** —— 选择器能选到的那些（主线 80 关 / `isShowList==1` / `DungeonHelper` 的新玩法档），与 `dungeon_run.dart::dungeonStageParam` 同一条规则（生成器 `entry_roots`）。**不是**只有主线。
* `main` = **必经路径**（一条），`extra` = **额外分支**（**一条**，隐藏关/饰品BOSS 之类）。
* `rooms = {pool, count}` = **随机房间**（九宫塔各层）：`pool` 是候选房间，`count` = 客户端 `Gateway.randomCount`（"从池里抽几间"）。运行时**每次进本重新洗牌抽**。
* **路径里不写本关**（自动接在开头）：按序 `createSinglePlayerCopy` + 领掉落，**最后一关 `finishSingleCopy`**。
* 缺省：没列出的关 = 进本关 → 结算本关；`main` 省略 = 本关自己就能通关。
* **运行时怎么选路**（刷图）：不勾「刷隐藏关」→ 走 `main`；**勾了 → 走 `extra`、替换 `main`**
  —— 游戏里"一次只走一扇门"，而 `main` 与 `extra` 常常收在**同一个结算关**上
  （如 `14` 两条都到 `1008`），两条都跑会把同一关 `finish` 两遍、掉落双计。
  实现见 `lib/battle/dungeon_route.dart::dungeonRuns`。
* 判据：本关地图**有结算门** → `main` 缺省、别的门全是 `extra`；**没有结算门** → 必经 = 顺着门走到"有结算门的关"；出口门带 `randomBIds` → 加 `rooms` 段 + `push` 及其后续作 `main`。
  * **0 处靠猜**：66 关的必经全都能从 `finishBId` 算出来（没有"实在推不出来"的关卡）。
  * **22 关是"等效双路径"**（`-BOSS` 与 `-饰品BOSS`/`隐藏-BOSS` 都能通关，游戏里一次走一扇）→ `main` 取"**不花东西、名字不含饰品/隐藏**、更短"的那条，另一条进 `extra`。
    例：`17 分界廊` → `main=[1014]`（免费 BOSS）、`extra=[1015]`（饰品BOSS，**要 2000 灵魂**，`consume_type=coin/spirit`）。
  * **`extra` 只存一条**：全表只有 `14 施雨台` 有两条可选（见下面的最长链），取"**要额外做事才开**"的那条 = `[1009,1010,1008]`（`1009→1010` 要"BOSS 死"；另一条 `1009→1011` 一开始就开）。
  * **地图拉不到的关不进表**（生成器打印 `地图缺失（不进表）`）—— "用 `fromId` 树兜底"是猜的，已废。
* 现行统计（2026-10-16 重生成）：入口关 228 个 → **80 关进表**（主线 66 关"必须走子关" + 2 关"只有额外分支" + 天树王入口 3 + 九宫塔 9 关带 `rooms`），文件 ~19 KB。

**最长链（4 层，只有 `14 施雨台`）**：

```
14 施雨台（清完小怪）
 ├─ 门→1008★（必走：14 没有结算门）        ← main
 └─ 门→1009（一开始就开的"隐藏关"入口）    ← extra
       ├─ 门→1011（一开始就开）
       └─ 门→1010（"BOSS 死"条件、按 W）
             └─ 两条都通回 → 1008 施雨台-BOSS（参水猿 50614，血 147798）→ 结算门（按 W）
                                                            ↑ finishBId=14 → 打完顺带把施雨台标记通关
```

* `1009 隐藏关-b` 里有两个**宝箱**（`9000 A2宝箱`/`8998 A1宝箱`）→ 掉 `Drop[1019]/[1020]` = 施雨台的**饰品**（`110300003` 概率 0.5 / `110300004` 概率 0.26）+ `Drop[1021]` 系列物。
* `1010/1011` 是两张"续"图（各 12 只小怪），门都通回 BOSS 关 —— 所以这条链是**环**，不是纯链。
  * 配置表里 `14` 的 `extra` **只留了 `[1009,1010,1008]`**（"BOSS 死"门那条）；`[1009,1011,1008]`（一开始就开那条）**没进表**，留档在这里。要恢复只需改生成器的取法（`build()` 里 `extra` 取 `sorted(...)` 那行）。
* ⚠️ `1010/1011 → 1008` 这两跳（目标 `fromId=14` ≠ 当前关）**已于 2026-10-12 晚真服验证通过**：
  `probe_dungeon --via-sim --path 14,1009,1010,1008` → 4 次 `create` 全 200、只在 1008 结算、
  `14` pass 3→4 + `1008` pass 2→3 + 掉落 `101006011` 到手（见 §3.2）。

---

## 6. 未决 / 边界

- **客户端代码里没有「隐藏关」这个词**（全仓库只有 2 处“隐藏”，与阵营/秘境弹窗无关）；所谓隐藏关完全是**地图数据**决定的。
- 本轮只扫了 `Dungeon.mapURL` 相关的 594 张地图（23 张 404 拉不到，多为活动/迷宫/联盟图）。
- 「有没有隐藏关」若要做进功能（刷图勾选框），**必须按 §5 建索引**，不能用 `fromId`。
