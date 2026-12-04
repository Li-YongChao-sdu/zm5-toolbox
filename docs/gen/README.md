# 造梦西游5 · 功能清单

> [按场景跳转](#按场景跳转) · [全部功能](#全部功能) · [统计](#统计) · [三层结构](#三层结构) · **[路由总表](ROUTES.md)**（778 条）

从服务端 778 条路由反推出来的**这个游戏到底能做什么**，按 `功能分类 → 功能 → 路由` 三层组织。

## 按场景跳转

| 我想… | 入口 |
|---|---|
| **进游戏 / 建号选角** | [连接与鉴权](features/system.md#连接与鉴权) · [选角与用户信息](features/system.md#选角与用户信息) · [用户通用能力](features/system.md#用户通用能力) · [场景进出与移动](features/system.md#场景进出与移动) · [背包管理](features/system.md#背包管理) |
| **打副本 / 过主线** | [进入副本](features/battle.md#进入副本) · [副本通关与结算](features/battle.md#副本通关与结算) · [掉落与拾取](features/battle.md#掉落与拾取) · [战记挑战](features/battle.md#战记挑战) · [扫荡与速通](features/battle.md#扫荡与速通) · [副本内复活](features/battle.md#副本内复活) |
| **变强 / 装备技能** | [职业技能](features/role.md#职业技能) · [角色战力](features/role.md#角色战力) · [装备精炼](features/role.md#装备精炼) · [宝石镶嵌](features/role.md#宝石镶嵌) · [法宝升级与进阶](features/role.md#法宝升级与进阶) · [翅膀升级与进阶](features/role.md#翅膀升级与进阶) · [成长与变强](features/role.md#成长与变强) |
| **养宠物 / 坐骑** | [宠物捕捉与挑战](features/pet.md#宠物捕捉与挑战) · [宠物战力](features/pet.md#宠物战力) · [宠物出战编组](features/pet.md#宠物出战编组) · [坐骑获取与外形](features/pet.md#坐骑获取与外形) · [妖王卡·招募与升级](features/pet.md#妖王卡招募与升级) · [宠物繁殖](features/pet.md#宠物繁殖) |
| **打竞技场 / PVP** | [竞技场·挑战](features/pvp.md#竞技场挑战) · [PVP匹配（一代）](features/pvp.md#pvp匹配一代) · [PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) · [阵营对抗](features/pvp.md#阵营对抗) · [宠物竞技场·参赛与战斗](features/pet.md#宠物竞技场参赛与战斗) · [联盟战·攻防战斗](features/union.md#联盟战攻防战斗) |
| **加联盟 / 社交** | [联盟创建](features/union.md#联盟创建) · [联盟申请审批](features/union.md#联盟申请审批) · [联盟捐献](features/union.md#联盟捐献) · [好友与申请](features/system.md#好友与申请) · [频道聊天](features/system.md#频道聊天) · [师徒·拜师与推荐](features/system.md#师徒拜师与推荐) · [组队与房间匹配](features/battle.md#组队与房间匹配) |
| **日常任务 / 排行** | [任务接取与提交](features/system.md#任务接取与提交) · [每日任务](features/system.md#每日任务) · [成就](features/system.md#成就) · [排行榜](features/system.md#排行榜) · [白龙任务](features/system.md#白龙任务) · [邮件](features/system.md#邮件) |
| **活动 / 休闲玩法** | [每日日历签到](features/activity.md#每日日历签到) · [月度签到](features/activity.md#月度签到) · [登录奖励](features/activity.md#登录奖励) · [药园·种植与收获](features/activity.md#药园种植与收获) · [采集玩法](features/activity.md#采集玩法) · [丹方炼制](features/activity.md#丹方炼制) · [幻兽派遣](features/activity.md#幻兽派遣) |
| **买东西 / 充值** | [商城购买](features/shop.md#商城购买) · [神密商店](features/shop.md#神密商店) · [黑市](features/shop.md#黑市) · [月卡](features/shop.md#月卡) · [充值与返利](features/shop.md#充值与返利) |
| **运营 / 后台** | [GM·资产与道具发放](features/gm.md#gm资产与道具发放) · [GM·活动数据注入](features/gm.md#gm活动数据注入) · [GM·联盟管理](features/gm.md#gm联盟管理) · [GM·角色与场次控制](features/gm.md#gm角色与场次控制) |

## 全部功能

9 个主题 / 193 个功能，点功能名直接进到它的路由表。

### [联盟](features/union.md)（20 功能 / 72 路由）

[联盟创建](features/union.md#联盟创建) · [联盟浏览与搜索](features/union.md#联盟浏览与搜索) · [联盟申请审批](features/union.md#联盟申请审批) · [联盟成员管理](features/union.md#联盟成员管理)

[联盟捐献](features/union.md#联盟捐献) · [联盟福利](features/union.md#联盟福利) · [联盟仓库](features/union.md#联盟仓库) · [联盟留言板](features/union.md#联盟留言板)

[联盟日志](features/union.md#联盟日志) · [联盟设置](features/union.md#联盟设置) · [退出联盟](features/union.md#退出联盟) · [联盟排行](features/union.md#联盟排行)

[联盟战·报名与开战](features/union.md#联盟战报名与开战) · [联盟战·阵营与建筑](features/union.md#联盟战阵营与建筑) · [联盟战·攻防战斗](features/union.md#联盟战攻防战斗) · [联盟战·战报与排行](features/union.md#联盟战战报与排行)

[联盟战·聊天](features/union.md#联盟战聊天) · [联盟BOSS·挑战](features/union.md#联盟boss挑战) · [联盟BOSS·副本申请与设置](features/union.md#联盟boss副本申请与设置) · [联盟BOSS·排行与战报](features/union.md#联盟boss排行与战报)

---

### [副本与PVE](features/battle.md)（30 功能 / 140 路由）

[进入副本](features/battle.md#进入副本) · [副本内实时通道](features/battle.md#副本内实时通道) · [副本通关与结算](features/battle.md#副本通关与结算) · [掉落与拾取](features/battle.md#掉落与拾取)

[副本内复活](features/battle.md#副本内复活) · [天树王（翅膀副本）](features/battle.md#天树王翅膀副本) · [等待房间·进出](features/battle.md#等待房间进出) · [等待房间·准备与同步](features/battle.md#等待房间准备与同步)

[组队与房间匹配](features/battle.md#组队与房间匹配) · [战记挑战](features/battle.md#战记挑战) · [战记天赋与法宝](features/battle.md#战记天赋与法宝) · [战记技能](features/battle.md#战记技能)

[扫荡与速通](features/battle.md#扫荡与速通) · [迷宫闯关](features/battle.md#迷宫闯关) · [迷宫奖励与商店](features/battle.md#迷宫奖励与商店) · [迷宫·周宝箱](features/battle.md#迷宫周宝箱)

[自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) · [镇妖塔挑战](features/battle.md#镇妖塔挑战) · [轮回试炼·挑战与排行](features/battle.md#轮回试炼挑战与排行) · [轮回试炼·投票与奖励](features/battle.md#轮回试炼投票与奖励)

[通天河·护送与攻打](features/battle.md#通天河护送与攻打) · [通天河·雇佣与劫掠](features/battle.md#通天河雇佣与劫掠) · [世界BOSS](features/battle.md#世界boss) · [卡牌对战](features/battle.md#卡牌对战)

[卡牌对战排行](features/battle.md#卡牌对战排行) · [卡牌屋·自建关卡](features/battle.md#卡牌屋自建关卡) · [卡牌屋·日志与奖励](features/battle.md#卡牌屋日志与奖励) · [地形编辑器](features/battle.md#地形编辑器)

[光环](features/battle.md#光环) · [战斗结算领奖](features/battle.md#战斗结算领奖)

---

### [宠物与坐骑](features/pet.md)（23 功能 / 95 路由）

[坐骑获取与外形](features/pet.md#坐骑获取与外形) · [坐骑进化与培养](features/pet.md#坐骑进化与培养) · [坐骑技能](features/pet.md#坐骑技能) · [宠物捕捉与挑战](features/pet.md#宠物捕捉与挑战)

[宠物战力](features/pet.md#宠物战力) · [宠物装备](features/pet.md#宠物装备) · [宠物繁殖](features/pet.md#宠物繁殖) · [宠物转生](features/pet.md#宠物转生)

[真灵培养](features/pet.md#真灵培养) · [聚灵](features/pet.md#聚灵) · [幻兽培养](features/pet.md#幻兽培养) · [宠物魂魄](features/pet.md#宠物魂魄)

[宠物勋章](features/pet.md#宠物勋章) · [妖王卡·招募与升级](features/pet.md#妖王卡招募与升级) · [宠物塔](features/pet.md#宠物塔) · [宠物PVP匹配与排行](features/pet.md#宠物pvp匹配与排行)

[宠物出战编组](features/pet.md#宠物出战编组) · [宠物竞技场·参赛与战斗](features/pet.md#宠物竞技场参赛与战斗) · [宠物竞技场·排行与奖励](features/pet.md#宠物竞技场排行与奖励) · [宠物PVP房间](features/pet.md#宠物pvp房间)

[宠物PVP奖励](features/pet.md#宠物pvp奖励) · [宠物世界杯·赛程](features/pet.md#宠物世界杯赛程) · [宠物世界杯·数据与竞猜](features/pet.md#宠物世界杯数据与竞猜)

---

### [PVP与竞技](features/pvp.md)（6 功能 / 34 路由）

[竞技场·信息与排行](features/pvp.md#竞技场信息与排行) · [竞技场·挑战](features/pvp.md#竞技场挑战) · [竞技场·奖励与扫荡](features/pvp.md#竞技场奖励与扫荡) · [PVP匹配（一代）](features/pvp.md#pvp匹配一代)

[PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) · [阵营对抗](features/pvp.md#阵营对抗)

---

### [活动与休闲](features/activity.md)（47 功能 / 167 路由）

[活动通用奖励](features/activity.md#活动通用奖励) · [充值活动奖励](features/activity.md#充值活动奖励) · [贺卡BUFF](features/activity.md#贺卡buff) · [双11活动数据](features/activity.md#双11活动数据)

[好友种树数据](features/activity.md#好友种树数据) · [云梯](features/activity.md#云梯) · [红包](features/activity.md#红包) · [每日日历签到](features/activity.md#每日日历签到)

[月度签到](features/activity.md#月度签到) · [登录奖励](features/activity.md#登录奖励) · [夏日15天登录](features/activity.md#夏日15天登录) · [双11活动](features/activity.md#双11活动)

[双11抽奖(2018)](features/activity.md#双11抽奖2018) · [五一除害](features/activity.md#五一除害) · [情人节](features/activity.md#情人节) · [元宵灯谜](features/activity.md#元宵灯谜)

[端午赛龙舟](features/activity.md#端午赛龙舟) · [国庆签到](features/activity.md#国庆签到) · [愚人节](features/activity.md#愚人节) · [教师节答题](features/activity.md#教师节答题)

[七夕跳一跳](features/activity.md#七夕跳一跳) · [重阳登高](features/activity.md#重阳登高) · [中秋博饼](features/activity.md#中秋博饼) · [中秋拼图](features/activity.md#中秋拼图)

[三打白骨精](features/activity.md#三打白骨精) · [节日福利](features/activity.md#节日福利) · [做月饼](features/activity.md#做月饼) · [游戏45度](features/activity.md#游戏45度)

[贺卡](features/activity.md#贺卡) · [老玩家回归](features/activity.md#老玩家回归) · [回归积分与邀请](features/activity.md#回归积分与邀请) · [周年庆](features/activity.md#周年庆)

[新角色投票](features/activity.md#新角色投票) · [玩家投票](features/activity.md#玩家投票) · [许愿池](features/activity.md#许愿池) · [遗迹寻宝](features/activity.md#遗迹寻宝)

[成长挑战](features/activity.md#成长挑战) · [快速成长礼包](features/activity.md#快速成长礼包) · [助威GM](features/activity.md#助威gm) · [时光船](features/activity.md#时光船)

[药园·种植与收获](features/activity.md#药园种植与收获) · [药园·好友与防护](features/activity.md#药园好友与防护) · [采集玩法](features/activity.md#采集玩法) · [幻兽派遣](features/activity.md#幻兽派遣)

[植树节](features/activity.md#植树节) · [丹方炼制](features/activity.md#丹方炼制) · [炼丹炉合成](features/activity.md#炼丹炉合成)

---

### [角色养成](features/role.md)（28 功能 / 87 路由）

[职业技能](features/role.md#职业技能) · [角色战力](features/role.md#角色战力) · [装备锁定](features/role.md#装备锁定) · [衣橱（装备外观）](features/role.md#衣橱装备外观)

[装备精炼](features/role.md#装备精炼) · [装备洗练](features/role.md#装备洗练) · [宝石镶嵌](features/role.md#宝石镶嵌) · [宝石孔位](features/role.md#宝石孔位)

[装备重铸](features/role.md#装备重铸) · [宝石与道具分解](features/role.md#宝石与道具分解) · [强运洗炼](features/role.md#强运洗炼) · [法宝升级与进阶](features/role.md#法宝升级与进阶)

[法宝属性洗练](features/role.md#法宝属性洗练) · [法宝符文](features/role.md#法宝符文) · [翅膀升级与进阶](features/role.md#翅膀升级与进阶) · [翅膀羽毛培养](features/role.md#翅膀羽毛培养)

[翅膀宝石](features/role.md#翅膀宝石) · [翅膀技能](features/role.md#翅膀技能) · [翅膀外形](features/role.md#翅膀外形) · [光环获取与穿戴](features/role.md#光环获取与穿戴)

[光环培养](features/role.md#光环培养) · [时装进阶与传承](features/role.md#时装进阶与传承) · [称号](features/role.md#称号) · [武器之灵](features/role.md#武器之灵)

[心法](features/role.md#心法) · [阵法旗](features/role.md#阵法旗) · [秘技](features/role.md#秘技) · [成长与变强](features/role.md#成长与变强)

---

### [系统与社交](features/system.md)（27 功能 / 104 路由）

[连接与鉴权](features/system.md#连接与鉴权) · [选角与用户信息](features/system.md#选角与用户信息) · [场景进出与移动](features/system.md#场景进出与移动) · [主城发起PK](features/system.md#主城发起pk)

[用户通用能力](features/system.md#用户通用能力) · [背包管理](features/system.md#背包管理) · [仓库转移](features/system.md#仓库转移) · [道具使用与出售](features/system.md#道具使用与出售)

[邮件](features/system.md#邮件) · [频道聊天](features/system.md#频道聊天) · [私聊](features/system.md#私聊) · [好友与申请](features/system.md#好友与申请)

[社交信息与设置](features/system.md#社交信息与设置) · [任务接取与提交](features/system.md#任务接取与提交) · [任务进度](features/system.md#任务进度) · [白龙任务](features/system.md#白龙任务)

[每日任务](features/system.md#每日任务) · [成就](features/system.md#成就) · [排行榜](features/system.md#排行榜) · [职业排行](features/system.md#职业排行)

[师徒·拜师与推荐](features/system.md#师徒拜师与推荐) · [师徒·培养与出师](features/system.md#师徒培养与出师) · [师徒·留言与解约](features/system.md#师徒留言与解约) · [个人名片与互动](features/system.md#个人名片与互动)

[二级密码](features/system.md#二级密码) · [举报](features/system.md#举报) · [VIP礼包与新手增益](features/system.md#vip礼包与新手增益)

---

### [商店与充值](features/shop.md)（6 功能 / 21 路由）

[商城购买](features/shop.md#商城购买) · [神密商店](features/shop.md#神密商店) · [黑市](features/shop.md#黑市) · [黑市·活动商店](features/shop.md#黑市活动商店)

[月卡](features/shop.md#月卡) · [充值与返利](features/shop.md#充值与返利)

---

### [GM后台](features/gm.md)（6 功能 / 58 路由）

[GM·资产与道具发放](features/gm.md#gm资产与道具发放) · [GM·活动数据注入](features/gm.md#gm活动数据注入) · [GM·联盟管理](features/gm.md#gm联盟管理) · [GM·任务与成就](features/gm.md#gm任务与成就)

[GM·重置类](features/gm.md#gm重置类) · [GM·角色与场次控制](features/gm.md#gm角色与场次控制)

---

## 统计

| 项 | 值 |
|---|---|
| 服务端路由 | **778** |
| 客户端已实现 | **693**（89.1%） |
| 客户端未实现（†） | 85 |
| 功能数 | **193** |
| 主题文件 | 9 |

| 文件 | 说明 |
|---|---|
| [ROUTES.md](ROUTES.md) | 路由总表，778 条，每条一个中文名，反查它属于哪个功能 |
| [features/union.md](features/union.md) | 联盟 — 20 个功能 / 72 条路由 |
| [features/battle.md](features/battle.md) | 副本与PVE — 30 个功能 / 140 条路由 |
| [features/pet.md](features/pet.md) | 宠物与坐骑 — 23 个功能 / 95 条路由 |
| [features/pvp.md](features/pvp.md) | PVP与竞技 — 6 个功能 / 34 条路由 |
| [features/activity.md](features/activity.md) | 活动与休闲 — 47 个功能 / 167 条路由 |
| [features/role.md](features/role.md) | 角色养成 — 28 个功能 / 87 条路由 |
| [features/system.md](features/system.md) | 系统与社交 — 27 个功能 / 104 条路由 |
| [features/shop.md](features/shop.md) | 商店与充值 — 6 个功能 / 21 条路由 |
| [features/gm.md](features/gm.md) | GM后台 — 6 个功能 / 58 条路由 |

## 三层结构

```
功能分类  (features/*.md  —  9 个主题)
   └─ 功能      (## 标题  —  客户端界面上真正能点的一个能力)
        └─ 路由    (协议 code + 服务端路由 + 中文名)
```

举例：**联盟** 是分类，**联盟申请审批** 是功能，`478 提交入盟申请` / `492 拉取入盟申请列表` / `509 处理入盟申请` 是它的三条路由。

**副本** 反过来：`307 通关结算` / `317 拉取通关结算数据` / `323 结算翻牌` 三条路由合起来才是一个功能 = **副本通关与结算**。

## 怎么用

- 想知道**这个游戏能做什么** → 本页 [全部功能](#全部功能)，或逐个读 `features/*.md`。
- 想知道**某条协议干什么** → [ROUTES.md](ROUTES.md) 搜 code 或路由名，看「中文名」和「所属功能」。
- 想知道**哪些能力前端还没接** → 看带 `†` 的行。
- 改了数据 → 重跑 `python tools/docs/build_docs.py`。

> 生成时间 2026-10-16 16:58  ·  生成器 `tools/docs/build_docs.py`  ·  数据 `tools/docs/docs_data/*.py`  ·  客户端 v4740（`zm5.2026.09.28:01`）
